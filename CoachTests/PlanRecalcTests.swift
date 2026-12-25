// PlanRecalcTests.swift — « Recalculer le plan » (#191). Sportifs et plans fictifs uniquement.

import XCTest
@testable import Coach

@MainActor
final class PlanRecalcTests: XCTestCase {
    private let startDay = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!
    /// Mercredi 6 février 2030, 5e semaine.
    private let midPlan = Calendar.current.date(from: DateComponents(year: 2030, month: 2, day: 6, hour: 12))!
    private let nextMonday = "2030-02-11"

    private func settings() -> PlanSettings {
        var s = PlanSettings(id: "demo", name: "Plan de démo", objective: .event(name: "Course fictive", date: "2030-06-16"),
                             modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength),
                                       ModuleChoice(module: .martialCross)],
                             principal: .run, trainingDays: [1, 2, 4, 6, 7], sessionMinutes: 60, gymDays: [2, 4],
                             startLevel: .health, intensity: .moderate, startDate: "2030-01-07")
        s.startingPoint = StartingPoint(runMinutesPerWeek: 200, sessionsPerWeek: 5)
        return s
    }

    /// Sportif fictif avec une salle complète (le martial cross en a besoin).
    private var profile: AthleteProfile {
        var p = AthleteProfile()
        p.gymEquipment = Equipment.fullGym
        return p
    }

    private func planner(_ s: PlanSettings) -> PlanChangePlanner {
        PlanChangePlanner(settings: s, profile: profile, start: s.startingPoint ?? .unknown)
    }

    private func plan(_ s: PlanSettings) throws -> TrainingPlan {
        try PlanGenerator(settings: s, profile: profile, start: s.startingPoint ?? .unknown)
            .generate(today: startDay).plan
    }

    // Même version du moteur, mêmes réglages : rien ne change, quel que soit le jour (montée, semaine allégée,
    // lundi, dimanche). Sinon un recalcul « pour rien » ferait bouger le plan.
    func testSameEngineChangesNothing() throws {
        let s = settings()
        let old = try plan(s)
        let cal = Calendar.current
        for week in 0..<20 {
            for offset in [0, 2, 6] {
                let day = cal.date(byAdding: .day, value: week * 7 + offset, to: startDay)!
                let result: PlanChangeResult
                do {
                    result = try planner(s).recalculateAll(plan: old, today: day)
                } catch PlanChangeError.notAllowed(.planOver) {
                    continue  // dernière semaine : plus rien à recalculer (attendu)
                }
                let changes = PlanDiff.changes(from: old.sessions, to: result.plan.sessions, keptIds: result.keptIds)
                XCTAssertEqual(changes.map { "\($0.session.date) \($0.session.title) : \($0.detail)" }, [],
                               "semaine \(week + 1), jour +\(offset)")
            }
        }
    }

    // Une baisse passagère de la semaine en cours (frein, risque) ne devient pas permanente.
    func testTemporaryCutDoesNotLowerLaterWeeks() throws {
        let s = settings()
        let base = try plan(s)
        var adapted = base
        for i in adapted.sessions.indices where adapted.sessions[i].date >= "2030-02-04" && adapted.sessions[i].date < nextMonday {
            adapted.sessions[i].title += " (allégée)"
            if var run = adapted.sessions[i].run {
                run.blocks = Array(run.blocks.prefix(1))
                adapted.sessions[i].run = run
            }
        }
        let result = try planner(s).recalculateAll(plan: adapted, today: midPlan)
        let later = PlanDiff.changes(from: base.sessions, to: result.plan.sessions, keptIds: result.keptIds)
            .filter { $0.session.date >= nextMonday }
        XCTAssertEqual(later.map(\.detail), [], "semaines suivantes comme dans le plan d'origine")
    }

    // La semaine en cours ne bouge pas (séance du jour sur la montre, charge de la semaine décidée).
    func testKeepsThisWeek() throws {
        let s = settings()
        let old = try plan(s)
        let result = try planner(s).recalculateAll(plan: old, today: midPlan)
        for t in old.sessions where t.date < nextMonday {
            XCTAssertTrue(result.plan.sessions.contains(t), "\(t.date) \(t.title) gardée")
        }
        XCTAssertEqual(planner(s).recalcStart(today: midPlan), PlanDate.date(nextMonday))
    }

    // Le passé et les séances faites restent, avec leur identifiant.
    func testKeepsPastAndDone() throws {
        let s = settings()
        let old = try plan(s)
        let later = try XCTUnwrap(old.sessions.first { $0.date > "2030-02-20" })
        let result = try planner(s).recalculateAll(plan: old, done: [later.id], today: midPlan)
        for p in old.sessions where p.date < "2030-02-06" {
            XCTAssertTrue(result.plan.sessions.contains(p), "\(p.date) gardée")
        }
        XCTAssertTrue(result.plan.sessions.contains(later), "séance faite gardée")
        XCTAssertTrue(result.keptIds.contains(later.id))
        XCTAssertFalse(result.plan.sessions.contains { $0.id.hasPrefix(later.id + "-v") }, "pas recréée en double")
    }

    // Une séance générée un jour libre (#159) reste, même après lundi prochain.
    func testKeepsGeneratedSessions() throws {
        let s = settings()
        var old = try plan(s)
        var generated = try XCTUnwrap(old.sessions.first { $0.date > "2030-02-20" })
        generated.id = SessionGenerator.idPrefix + generated.date + "-abc123"
        old.sessions.append(generated)
        let result = try planner(s).recalculateAll(plan: old, today: midPlan)
        XCTAssertTrue(result.plan.sessions.contains(generated))
        XCTAssertTrue(result.keptIds.contains(generated.id))
    }

    // Une séance écrite par une ancienne version (tours identiques) est signalée, avec ce qui change.
    func testOldSessionIsReported() throws {
        let s = settings()
        var old = try plan(s)
        let i = try XCTUnwrap(old.sessions.firstIndex {
            $0.date >= nextMonday && $0.circuit?.exercises.contains { !($0.perRound ?? []).isEmpty } == true
        })
        for e in old.sessions[i].circuit!.exercises.indices { old.sessions[i].circuit!.exercises[e].perRound = nil }
        let result = try planner(s).recalculateAll(plan: old, today: midPlan)
        let changes = PlanDiff.changes(from: old.sessions, to: result.plan.sessions, keptIds: result.keptIds)
        let change = try XCTUnwrap(changes.first { $0.session.date == old.sessions[i].date && $0.session.type == .circuit })
        XCTAssertEqual(change.detail, "Exercices différents à chaque tour")
    }

    func testAddedAndRemoved() {
        let a = PlannedSession(id: "a", date: "2030-03-01", time: nil, type: .run, title: "Footing", notes: nil,
                               run: nil, strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
        var b = a
        b.id = "b"; b.date = "2030-03-02"
        let changes = PlanDiff.changes(from: [a], to: [b], keptIds: [])
        XCTAssertEqual(changes.map(\.detail), ["Retirée", "Nouvelle séance"])
        XCTAssertEqual(PlanDiff.changes(from: [a], to: [a], keptIds: []), [])
    }

    func testMinutesText() {
        XCTAssertEqual(PlanDiff.minutesText(45), "45 min")
        XCTAssertEqual(PlanDiff.minutesText(60), "1 h")
        XCTAssertEqual(PlanDiff.minutesText(65), "1 h 05")
    }

    func testPlanOverCannotBeRecalculated() throws {
        let s = settings()
        let after = Calendar.current.date(from: DateComponents(year: 2030, month: 6, day: 20, hour: 12))!
        XCTAssertThrowsError(try planner(s).recalculateAll(plan: try plan(s), today: after)) { error in
            XCTAssertEqual(error as? PlanChangeError, .notAllowed(.planOver))
        }
    }

    // MARK: Mise à jour automatique après une mise à jour de l'app

    /// Plan « ancienne version » : les séances de course à venir ont un autre titre.
    private func oldPlan(_ s: PlanSettings) throws -> TrainingPlan {
        var old = try plan(s)
        for i in old.sessions.indices where old.sessions[i].date >= nextMonday && old.sessions[i].type == .run {
            old.sessions[i].title += " (ancien)"
        }
        return old
    }

    private func store(with plan: TrainingPlan) async throws -> PlanStore {
        let store = try IsolatedStore(self).store
        store.runSync = { _ in "ok" }
        store.runRemoveAll = {}
        try await store.apply(plan)
        return store
    }

    func testPlanSuitLaMiseAJourUneSeuleFois() async throws {
        let s = settings()
        let store = try await store(with: try oldPlan(s))
        let before = try XCTUnwrap(store.plan)
        await store.updatePlan(with: planner(s), now: midPlan)
        let after = try XCTUnwrap(store.plan)
        XCTAssertFalse(after.sessions.contains { $0.title.hasSuffix("(ancien)") }, "séances à venir refaites")
        XCTAssertEqual(after.sessions.filter { $0.date < nextMonday }, before.sessions.filter { $0.date < nextMonday },
                       "passé et semaine en cours gardés")
        XCTAssertFalse(store.coachHasNews(planId: s.id))
        XCTAssertNotNil(store.alertMessage, "l'utilisateur est prévenu")
        store.alertMessage = nil
        await store.updatePlan(with: planner(s), now: midPlan)
        XCTAssertEqual(store.plan?.version, after.version, "une seule fois par version du coach")
        XCTAssertNil(store.alertMessage)
    }

    func testRienAChangerSansMessage() async throws {
        let s = settings()
        let store = try await store(with: try plan(s))
        let version = store.plan?.version
        await store.updatePlan(with: planner(s), now: midPlan)
        XCTAssertEqual(store.plan?.version, version)
        XCTAssertNil(store.alertMessage)
        XCTAssertFalse(store.coachHasNews(planId: s.id))
    }

    /// Un seul jour, déjà à la durée maximale : le plan ne peut pas monter, il ne change pas et ne dit rien.
    func testPlanAuMaximumNeBougePas() async throws {
        var s = settings()
        s.modules = [ModuleChoice(module: .run)]
        s.trainingDays = [7]
        s.longRunMinutes = 60
        s.startingPoint = StartingPoint(runMinutesPerWeek: 60, sessionsPerWeek: 1)
        let store = try await store(with: try plan(s))
        store.markEngineVersion(planId: s.id)
        let monday = PlanCalendar.monday(of: midPlan)
        store.setHealthActivitiesForTesting((1...4).flatMap { w in [0, 2, 5].map { d in
            let day = PlanCalendar.calendar.date(byAdding: .day, value: -7 * w + d, to: monday)!.addingTimeInterval(36_000)
            return HealthActivity(id: "a-\(w)-\(d)", start: day, end: day.addingTimeInterval(2400), kind: "running",
                                  durationSec: 2400, distanceKm: 6, avgHR: nil, sourceName: "Autre app",
                                  sourceBundleId: "com.example.autre")
        } })
        let version = store.plan?.version
        XCTAssertTrue(store.runsOutgrowPlan(now: midPlan))
        await store.updatePlan(with: planner(s), now: midPlan)
        XCTAssertEqual(store.plan?.version, version)
        XCTAssertNil(store.alertMessage)
        XCTAssertFalse(store.runsOutgrowPlan(now: midPlan), "pas recalculé à chaque lecture")
    }

    /// Peu de course avant le plan, puis trois courses par semaine : sans nouvelle version du coach, le plan monte de
    /// lui-même (#177), une seule fois. Rien après une douleur récente.
    func testLePlanMonteAvecLesCoursesFaites() async throws {
        for pain in [false, true] {
            var s = settings()
            s.modules = [ModuleChoice(module: .run)]
            s.startingPoint = StartingPoint(runMinutesPerWeek: 30, sessionsPerWeek: 2)
            let store = try await store(with: try plan(s))
            store.markEngineVersion(planId: s.id)
            let monday = PlanCalendar.monday(of: midPlan)
            func day(_ w: Int, _ d: Int) -> Date {
                PlanCalendar.calendar.date(byAdding: .day, value: -7 * w + d, to: monday)!.addingTimeInterval(36_000)
            }
            store.setHealthActivitiesForTesting((1...4).flatMap { w in [0, 2, 5].map { d in
                HealthActivity(id: "a-\(w)-\(d)", start: day(w, d), end: day(w, d).addingTimeInterval(2400), kind: "running",
                               durationSec: 2400, distanceKm: 6, avgHR: nil, sourceName: "Autre app",
                               sourceBundleId: "com.example.autre")
            } })
            if pain {
                var log = SessionLog(id: UUID(), sessionId: "ancienne", completedAt: day(1, 5))
                log.pain = SessionPain(zone: BodyZone.knee.rawValue, marked: false)
                store.logs = [log]
            }
            let before = try XCTUnwrap(store.plan)
            XCTAssertEqual(store.runsOutgrowPlan(now: midPlan), !pain, "douleur : \(pain)")
            await store.updatePlan(with: planner(s), now: midPlan)
            let after = try XCTUnwrap(store.plan)
            func minutes(_ p: TrainingPlan) -> Int {
                p.sessions.filter { $0.type == .run && $0.date >= nextMonday }.reduce(0) { $0 + ($1.plannedMinutes ?? 0) }
            }
            if pain {
                XCTAssertEqual(after.version, before.version)
            } else {
                XCTAssertGreaterThan(minutes(after), minutes(before))
                XCTAssertTrue(store.alertMessage?.contains("il monte avec toi") == true)
                XCTAssertFalse(store.runsOutgrowPlan(now: midPlan), "une fois par semaine")
            }
        }
    }

    func testLesSeancesModifieesRestent() async throws {
        let s = settings()
        let store = try await store(with: try oldPlan(s))
        let sessions = try XCTUnwrap(store.plan?.sessions)
        let moved = try XCTUnwrap(sessions.first { $0.date >= "2030-02-18" && $0.type == .run })
        let count = sessions.filter { $0.date >= "2030-02-18" && $0.date < "2030-02-25" }.count
        // Déplacée au vendredi 22 février, un jour sans entraînement.
        await store.move(moved.id, to: "2030-02-22")
        await store.updatePlan(with: planner(s), now: midPlan)
        let after = try XCTUnwrap(store.plan?.sessions)
        let kept = try XCTUnwrap(after.first { $0.id == moved.id })
        XCTAssertEqual(kept.date, "2030-02-22")
        XCTAssertEqual(kept.title, moved.title, "gardée telle quelle")
        XCTAssertEqual(after.filter { $0.date >= "2030-02-18" && $0.date < "2030-02-25" }.count, count, "pas de doublon")
        XCTAssertNotNil(store.original(for: moved.id), "« Revenir » reste possible")
    }

    /// Départ d'une nouvelle version (#177) : une séance changée par l'utilisateur y compte comme prévu, et la même
    /// version du coach n'a pas d'ancien plan à suivre.
    func testDepartSansLesChoixDeLUtilisateur() async throws {
        let s = settings()
        let store = try await store(with: try oldPlan(s))
        let moved = try XCTUnwrap(store.plan?.sessions.first { $0.date >= "2030-02-18" && $0.type == .run })
        await store.move(moved.id, to: "2030-02-22")
        XCTAssertEqual(store.plan?.sessions.first { $0.id == moved.id }?.date, "2030-02-22")
        XCTAssertEqual(store.planForCarry()?.sessions.first { $0.id == moved.id }?.date, moved.date)
        store.markEngineVersion(planId: s.id)
        XCTAssertNil(store.planForCarry())
    }

    func testPlanImporteTermineOuSansPointDeDepart() async throws {
        let s = settings()
        let old = try oldPlan(s)
        // Importé : pas le plan des réglages.
        var other = s
        other.id = "autre"
        let imported = try await store(with: old)
        await imported.updatePlan(with: planner(other), now: midPlan)
        XCTAssertEqual(imported.plan?.version, old.version)
        // Terminé.
        let over = try await store(with: old)
        await over.updatePlan(with: planner(s), now: Calendar.current.date(from: DateComponents(year: 2030, month: 6, day: 20, hour: 12))!)
        XCTAssertEqual(over.plan?.version, old.version)
        // Très ancien plan : point de départ jamais enregistré, « Recalculer » à la main.
        var noStart = s
        noStart.startingPoint = nil
        let ancient = try await store(with: old)
        await ancient.updatePlan(with: planner(noStart), now: midPlan)
        XCTAssertEqual(ancient.plan?.version, old.version)
        XCTAssertTrue(ancient.coachHasNews(planId: s.id), "« Nouveau » reste affiché")
    }

    // Autour d'une séance gardée : pas de doublon ni de jours durs collés qui n'existaient pas.
    func testConflitAutourDUneSeanceGardee() {
        func run(_ id: String, _ date: String, hard: Bool) -> PlannedSession {
            let step = RunStep(purpose: "work", goal: StepGoal(type: "time", value: 40, unit: "min"),
                               alert: StepAlert(type: "hrZone", zone: hard ? 4 : 2))
            return PlannedSession(id: id, date: date, type: .run, title: hard ? "Intervalles longs" : "Endurance fondamentale",
                                  run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step])]))
        }
        let kept = run("kept", "2030-02-22", hard: true)
        let easySaturday = run("a", "2030-02-23", hard: false), hardSaturday = run("b", "2030-02-23", hard: true)
        func clash(_ old: [PlannedSession], _ new: [PlannedSession]) -> Bool {
            PlanChangePlanner.clashes(around: ["kept"], from: old, to: new)
        }
        XCTAssertFalse(clash([kept, easySaturday], [kept, easySaturday]))
        XCTAssertTrue(clash([kept, easySaturday], [kept, hardSaturday]), "deux jours durs collés")
        XCTAssertFalse(clash([kept, hardSaturday], [kept, hardSaturday]), "déjà voulu ainsi")
        XCTAssertTrue(clash([kept], [kept, run("c", "2030-02-22", hard: false)]), "doublon")
    }

    func testUneSeanceEnCoursAttend() async throws {
        let s = settings()
        let store = try await store(with: try oldPlan(s))
        let version = store.plan?.version
        let run = try XCTUnwrap(store.plan?.sessions.first { $0.type == .run && !store.isDone($0.id) })
        RunInProgress.shared.start(run.id)
        defer { RunInProgress.shared.end() }
        await store.updatePlan(with: planner(s), now: midPlan)
        XCTAssertEqual(store.plan?.version, version, "rien pendant une course")
        XCTAssertTrue(store.coachHasNews(planId: s.id))
    }

    // Plan créé avant #191 : « Nouveau » ; une fois calculé par cette version, plus rien.
    func testEngineVersionMark() throws {
        let isolated = try IsolatedStore(self)
        XCTAssertTrue(isolated.store.coachHasNews(planId: "demo"))
        isolated.store.markEngineVersion(planId: "demo")
        XCTAssertFalse(isolated.store.coachHasNews(planId: "demo"))
        let reopened = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        XCTAssertFalse(reopened.coachHasNews(planId: "demo"), "gardé après relance")
    }
}
