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
        let generated = PlannedSession(id: SessionGenerator.idPrefix + "2030-02-23-abc123", date: "2030-02-23",
                                       type: .strength, title: "Gainage et mobilité")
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
