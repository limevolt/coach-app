// RateActivityTests.swift — ressenti noté sur la page d'une activité Santé reliée à une séance du plan :
// même effet que sur l'accueil, le coach adapte la suite (B2, #44, #154). Données fictives.

import XCTest
@testable import Coach

@MainActor
final class RateActivityTests: XCTestCase {
    fileprivate func day(_ d: Int, hour: Int = 10) -> Date {
        Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: d, hour: hour)) ?? .distantFuture
    }

    private func session(_ id: String, _ type: SessionType, _ title: String, _ date: String) -> PlannedSession {
        PlannedSession(id: id, date: date, time: nil, type: type, title: title, notes: nil,
                       run: nil, strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
    }

    /// Deux footings démo, puis une séance dure ; le 2e footing, lancé depuis Coach, est enregistré par l'app Exercice
    /// (relié d'office, #236).
    fileprivate func makeStore(launched: Bool = true) throws -> (PlanStore, HealthActivity) {
        let store = try IsolatedStore(self).store
        store.runSync = { _ in "ok" }
        addTeardownBlock { @MainActor in store.cancelScheduledRunSync() }
        store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-ressenti", version: 1, title: "Plan de démo",
                                  notes: nil, goals: nil,
                                  sessions: [session("easy-1", .run, "Footing démo", "2030-03-04"),
                                             session("easy-2", .run, "Footing démo", "2030-03-05"),
                                             session("hard", .circuit, "Circuit démo", "2030-03-07")])
        let activity = HealthActivity(id: "a-demo", start: day(5), end: day(5).addingTimeInterval(2400),
                                      kind: "running", durationSec: 2400, distanceKm: 6, avgHR: nil,
                                      sourceName: "Exercice", sourceBundleId: "demo.exercice")
        store.setHealthActivitiesForTesting([activity])
        if launched { store.recordLaunch("easy-2", at: day(5).addingTimeInterval(-60)) }
        return (store, activity)
    }

    fileprivate func firstHardFootingDone(_ store: PlanStore) async throws {
        let first = try XCTUnwrap(store.plan?.sessions.first { $0.id == "easy-1" })
        await store.saveFeedback(for: first, rpe: 9, note: "", completedAt: day(4))
    }

    func testRatingFromTheActivityPageAdaptsThePlan() async throws {
        let (store, activity) = try makeStore()
        try await firstHardFootingDone(store)
        XCTAssertEqual(store.healthLinks.bySession["easy-2"]?.kind, .auto, "footing lancé depuis Coach : relié d'office")

        await store.rateActivity(9, for: activity)

        XCTAssertEqual(store.log(for: "easy-2")?.rpe, 9, "un retour de séance, comme sur l'accueil")
        XCTAssertEqual(store.activityChoices.efforts[activity.id], 9, "affiché aussi sur la page de l'activité")
        XCTAssertEqual(store.plan?.sessions.first { $0.id == "hard" }?.coachNote,
                       "Allégée par le coach (deux séances trop dures)")
    }

    func testRatingFromHomeAdaptsThePlanTheSameWay() async throws {
        let (store, _) = try makeStore()
        try await firstHardFootingDone(store)
        let second = try XCTUnwrap(store.plan?.sessions.first { $0.id == "easy-2" })

        await store.rateDone(second, effort: 9)

        XCTAssertEqual(store.plan?.sessions.first { $0.id == "hard" }?.coachNote,
                       "Allégée par le coach (deux séances trop dures)")
    }

    func testRatingAnExtraActivityOnlyStoresItsEffort() async throws {
        let (store, _) = try makeStore()
        let extra = HealthActivity(id: "a-extra", start: day(6), end: day(6).addingTimeInterval(1800),
                                   kind: "squash", durationSec: 1800, distanceKm: nil, avgHR: nil,
                                   sourceName: "Exercice", sourceBundleId: "demo.exercice")
        store.setHealthActivitiesForTesting([extra])

        await store.rateActivity(6, for: extra)

        XCTAssertEqual(store.activityChoices.efforts[extra.id], 6)
        XCTAssertTrue(store.logs.isEmpty, "pas de retour de séance pour un sport en plus")
    }
}

@MainActor
final class RateActivitySyncTests: XCTestCase {
    // Relecture CodeRabbit (#156) : le ressenti changé sur l'accueil suit aussi sur la page de l'activité.
    func testHomeRatingUpdatesTheActivityPage() async throws {
        let store = try IsolatedStore(self).store
        store.runSync = { _ in "ok" }
        addTeardownBlock { @MainActor in store.cancelScheduledRunSync() }
        let start = Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: 5, hour: 10)) ?? .distantFuture
        store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-sync", version: 1, title: "Plan de démo",
                                  notes: nil, goals: nil,
                                  sessions: [PlannedSession(id: "easy", date: "2030-03-05", time: nil, type: .run,
                                                            title: "Footing démo", notes: nil, run: nil, strength: nil,
                                                            circuit: nil, equipment: nil, originalDate: nil, replaces: nil)])
        let activity = HealthActivity(id: "a-demo", start: start, end: start.addingTimeInterval(2400),
                                      kind: "running", durationSec: 2400, distanceKm: 6, avgHR: nil,
                                      sourceName: "Exercice", sourceBundleId: "demo.exercice")
        store.setHealthActivitiesForTesting([activity])
        store.recordLaunch("easy", at: start)

        await store.rateActivity(4, for: activity)
        XCTAssertEqual(store.absorbedSession(for: activity.id)?.id, "easy", "toujours rattachée après la notation")
        let session = try XCTUnwrap(store.plan?.sessions.first)
        await store.rateDone(session, effort: 8)

        XCTAssertEqual(store.log(for: "easy")?.rpe, 8)
        XCTAssertEqual(store.activityChoices.efforts[activity.id], 8)
    }

    // Relecture CodeRabbit (#156) : échéances comptées depuis le départ, pas les unes après les autres.
    func testHealthRereadsAreCountedFromTheStart() {
        let start = ContinuousClock.now
        XCTAssertEqual(PlanView.healthRereads(from: start).map { start.duration(to: $0) },
                       [.seconds(15), .seconds(45), .seconds(120)])
    }
}

extension RateActivityTests {
    /// #221 : course lancée depuis Coach, notée très dure, qui était en fait des escaliers. Le ressenti n'est plus
    /// comparé au footing prévu, la séance prévue est remplacée, et la charge compte une séance dure.
    func testRunCorrectedToStairsIsJudgedAsStairs() async throws {
        let (store, activity) = try makeStore()
        try await firstHardFootingDone(store)
        await store.rateActivity(9, for: activity)
        XCTAssertNotNil(store.plan?.sessions.first { $0.id == "hard" }?.coachNote, "avant : deux footings trop durs")

        XCTAssertTrue(store.canCorrectKind(of: activity))
        await store.correctKind("stairClimbing", for: activity)

        XCTAssertNil(store.plan?.sessions.first { $0.id == "hard" }?.coachNote,
                     "des escaliers durs : normal, pas « une séance facile vécue comme dure »")
        XCTAssertTrue(store.isDone("easy-2"), "la journée reste faite")
        XCTAssertNil(store.log(for: "easy-2"), "mais la séance prévue n'a pas de retour")
        let link = try XCTUnwrap(store.healthLinks.bySession["easy-2"])
        let session = try XCTUnwrap(store.plan?.sessions.first { $0.id == "easy-2" })
        XCTAssertTrue(store.replaces(link, session))
        XCTAssertEqual(store.activityChoices.efforts[activity.id], 9, "le ressenti est gardé")
        let stairs = store.loadItems().filter { $0.isStairs }
        XCTAssertEqual(stairs.map(\.load), [40 * 9], "comptée une fois, comme des escaliers")
    }

    /// Sans ressenti, le type corrigé suffit : effort 8 par défaut, et le choix survit à une relecture de Santé.
    func testCorrectedKindIsKept() async throws {
        let (store, activity) = try makeStore()
        await store.correctKind("stairClimbing", for: activity)
        XCTAssertEqual(store.loadItems().first { $0.isStairs }?.effort, 8)
        XCTAssertEqual(store.activityChoices.corrected([activity]).first?.kind, "stairClimbing")
        let data = try JSONEncoder().encode(store.activityChoices)
        XCTAssertEqual(try JSONDecoder().decode(ActivityChoices.self, from: data).kinds[activity.id], "stairClimbing")
    }

    /// Rien n'est effacé : la douleur notée compte toujours, et revenir à « Course » remet le retour.
    func testCorrectionKeepsPainAndCanBeReverted() async throws {
        let (store, activity) = try makeStore()
        await store.rateActivity(8, for: activity)
        let second = try XCTUnwrap(store.plan?.sessions.first { $0.id == "easy-2" })
        await store.saveFeedback(for: second, rpe: 8, note: "note démo", pain: SessionPain(zone: "knee", marked: false))
        let before = store.plan?.sessions.first { $0.id == "hard" }
        XCTAssertNotNil(before?.coachNote, "douleur : séance suivante allégée")

        await store.correctKind("cycling", for: activity)
        XCTAssertNil(store.log(for: "easy-2"))
        XCTAssertTrue(store.isDone("easy-2"))
        XCTAssertEqual(store.plan?.sessions.first { $0.id == "hard" }?.coachNote, before?.coachNote, "la douleur reste")
        XCTAssertEqual(store.loadItems().count, 1)

        let changed = try XCTUnwrap(store.healthActivities.first)
        await store.correctKind("running", for: changed)
        XCTAssertEqual(store.log(for: "easy-2")?.pain?.zone, "knee")
        XCTAssertEqual(store.log(for: "easy-2")?.note, "note démo")
        XCTAssertNil(store.activityChoices.mainFor[activity.id])
        XCTAssertEqual(store.loadItems().count, 1)
    }

    /// Retour saisi depuis la page de la séance (« Je l'ai faite ») : même résultat, compté une seule fois.
    func testCorrectionAfterDeclaredFeedbackCountsOnce() async throws {
        let (store, activity) = try makeStore()
        let second = try XCTUnwrap(store.plan?.sessions.first { $0.id == "easy-2" })
        await store.saveFeedback(for: second, rpe: 9, note: "")
        await store.correctKind("stairClimbing", for: activity)
        XCTAssertEqual(store.loadItems().map(\.load), [40 * 9])
        XCTAssertTrue(store.loadItems().allSatisfy(\.isStairs))
    }

    /// Même chose pour une activité démarrée sans passer par Coach.
    func testCorrectionAfterDeclaredFeedbackWithoutLaunchCountsOnce() async throws {
        let (store, activity) = try makeStore(launched: false)
        let second = try XCTUnwrap(store.plan?.sessions.first { $0.id == "easy-2" })
        await store.saveFeedback(for: second, rpe: 9, note: "")
        await store.correctKind("stairClimbing", for: activity)
        XCTAssertEqual(store.loadItems().map(\.load), [40 * 9])
        XCTAssertTrue(store.loadItems().allSatisfy(\.isStairs))
    }

    /// « Retirer » après la correction : revenir au bon type remet quand même la séance et son retour.
    func testBackToTheRightKindAfterUnlinkRestoresTheFeedback() async throws {
        let (store, activity) = try makeStore()
        await store.rateActivity(8, for: activity)
        await store.correctKind("cycling", for: activity)
        XCTAssertNil(store.log(for: "easy-2"))
        let cycling = try XCTUnwrap(store.healthActivities.first { $0.id == activity.id })
        await store.unlink(cycling)
        await store.correctKind("running", for: cycling)
        XCTAssertEqual(store.log(for: "easy-2")?.rpe, 8)
        XCTAssertEqual(store.loadItems().count, 1)
    }

    /// Séance d'escaliers lancée depuis Coach, enregistrée comme une course : corriger le type la garde faite.
    func testLaunchedStairsSessionStaysDoneWhenCorrected() async throws {
        for rated in [false, true] {
            let (store, activity) = try makeStore()
            store.plan?.sessions[1].title = "Escaliers"
            if rated { await store.rateActivity(8, for: activity) }
            await store.correctKind("stairClimbing", for: activity)
            XCTAssertTrue(store.isDone("easy-2"))
            XCTAssertTrue(store.healthLinks.extras.isEmpty)
            XCTAssertEqual(store.loadItems().count, 1)
            XCTAssertEqual(store.log(for: "easy-2")?.rpe, rated ? 8 : nil)
        }
    }

    /// Une séance suivie dans Coach (retour à une autre heure) garde son type.
    func testGuidedSessionKindIsNotCorrected() async throws {
        let (store, activity) = try makeStore()
        let second = try XCTUnwrap(store.plan?.sessions.first { $0.id == "easy-2" })
        await store.saveFeedback(for: second, rpe: 4, note: "", completedAt: activity.end.addingTimeInterval(60))
        XCTAssertFalse(store.canCorrectKind(of: activity))
        await store.correctKind("stairClimbing", for: activity)
        XCTAssertEqual(store.log(for: "easy-2")?.rpe, 4)
        XCTAssertNil(store.activityChoices.kinds[activity.id])
    }
}

/// #236 : séance principale du jour, de bout en bout dans le PlanStore. Données fictives.
@MainActor
final class MainSessionStoreTests: XCTestCase {
    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: 5, hour: hour, minute: minute)) ?? .distantFuture
    }

    private func activity(_ id: String, _ kind: String, from start: Date, minutes: Double) -> HealthActivity {
        HealthActivity(id: id, start: start, end: start.addingTimeInterval(minutes * 60), kind: kind,
                       durationSec: minutes * 60, distanceKm: nil, avgHR: nil,
                       sourceName: "Exercice", sourceBundleId: "demo.exercice")
    }

    private func makeStore(_ type: SessionType) throws -> PlanStore {
        let store = try IsolatedStore(self).store
        store.runSync = { _ in "ok" }
        addTeardownBlock { @MainActor in store.cancelScheduledRunSync() }
        store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-principale", version: 1, title: "Plan de démo",
                                  notes: nil, goals: nil,
                                  sessions: [PlannedSession(id: "s", date: "2030-03-05", time: nil, type: type,
                                                            title: "Séance démo", notes: nil, run: nil, strength: nil,
                                                            circuit: nil, equipment: nil, originalDate: nil,
                                                            replaces: nil)])
        return store
    }

    /// Course lancée depuis Coach, arrêtée tôt : faite d'office, retirable, puis relancée.
    func testLaunchedRunCanBeRemovedAndRelaunched() async throws {
        let store = try makeStore(.run)
        let short = activity("short", "running", from: at(10, 2), minutes: 6)
        let full = activity("full", "running", from: at(11, 1), minutes: 40)
        store.setHealthActivitiesForTesting([short])
        store.recordLaunch("s", at: at(10))
        XCTAssertTrue(store.isDone("s"), "lancée depuis Coach : validée d'office, sans seuil de durée")

        await store.unlink(short)
        XCTAssertFalse(store.isDone("s"), "retirée : la séance redevient à faire")
        XCTAssertEqual(store.healthLinks.extras.map(\.id), ["short"], "l'activité reste, en gris")

        store.recordLaunch("s", at: at(11))
        store.setHealthActivitiesForTesting([short, full])
        XCTAssertEqual(store.healthLinks.bySession["s"]?.activity.id, "full", "relancée : la nouvelle course compte")
    }

    /// Une activité d'une autre app reste en gris ; marquée deux fois « Séance principale du jour », puis retirée.
    func testSeveralMainsThenRemoved() async throws {
        let store = try makeStore(.strength)
        let warmup = activity("warmup", "strength", from: at(9), minutes: 8)
        let free = activity("free", "hiit", from: at(9, 30), minutes: 45)
        store.setHealthActivitiesForTesting([warmup, free])
        XCTAssertFalse(store.isDone("s"), "rien n'est relié tout seul (#221)")

        await store.markMain(warmup, replacing: "s")
        let again = try XCTUnwrap(store.replaceable(for: free), "séance déjà faite : encore proposée")
        await store.markMain(free, replacing: again.id)
        XCTAssertEqual(store.healthLinks.links(for: "s").count, 2)
        XCTAssertTrue(store.staysDone("s", without: "free"))

        await store.unlink(free)
        XCTAssertTrue(store.isDone("s"), "l'autre séance principale reste")
        XCTAssertFalse(store.staysDone("s", without: "warmup"))
        await store.unlink(warmup)
        XCTAssertFalse(store.isDone("s"))
        XCTAssertEqual(Set(store.healthLinks.extras.map(\.id)), ["warmup", "free"])
    }

    /// Relecture : une 2e séance du jour plus longue, marquée après, ne remplace pas la séance une 2e fois.
    func testLaterLongerMainDoesNotReplaceAgain() async throws {
        let store = try makeStore(.strength)
        let first = activity("first", "boxing", from: at(9), minutes: 20)
        let longer = activity("longer", "boxing", from: at(11), minutes: 70)
        store.setHealthActivitiesForTesting([first, longer])
        await store.markMain(first, replacing: "s")
        await store.markMain(longer, replacing: "s")
        XCTAssertEqual(store.healthLinks.bySession["s"]?.activity.id, "first", "la première marquée reste la première")
        XCTAssertNil(store.activityChoices.adaptations["longer"], "la suivante ne change rien au plan")
        XCTAssertEqual(store.healthLinks.others["s"]?.map(\.activity.id), ["longer"])
    }

    /// Relecture : footing fait avec une autre app puis « Je l'ai faite » : compté une seule fois, à sa vraie durée.
    func testDeclaredRunIsCountedOnce() async throws {
        let store = try makeStore(.run)
        store.setHealthActivitiesForTesting([activity("evening", "running", from: at(18, 30), minutes: 40)])
        let session = try XCTUnwrap(store.plan?.sessions.first)
        await store.saveFeedback(for: session, rpe: 4, note: "")
        XCTAssertEqual(store.log(for: "s")?.declared, true)
        XCTAssertEqual(store.loadItems().map(\.minutes), [40])
        XCTAssertEqual(store.loadItems().map(\.effort), [4])
    }

    /// Relecture : fractionné fait avec une autre app, marqué et noté : son ressenti compte pour les intervalles.
    func testMarkedIntervalsKeepTheirEffort() async throws {
        let store = try makeStore(.run)
        func step(_ minutes: Double, _ zone: Int, _ purpose: String) -> RunStep {
            RunStep(purpose: purpose, goal: StepGoal(type: "time", value: minutes, unit: "min"),
                    alert: StepAlert(type: "hrZone", zone: zone))
        }
        var session = try XCTUnwrap(store.plan?.sessions.first)
        session.title = "Intervalles longs"
        session.run = RunWorkout(warmup: step(10, 2, "warmup"),
                                 blocks: [RunBlock(iterations: 5, steps: [step(3, 4, "work"), step(2, 1, "recovery")])],
                                 cooldown: step(5, 1, "cooldown"))
        store.plan?.sessions = [session]
        let done = activity("i", "running", from: at(18), minutes: 40)
        store.setHealthActivitiesForTesting([done])
        await store.markMain(done, replacing: "s")
        XCTAssertEqual(store.intervalHistory(sessions: [session], now: at(23)).map(\.rpe), [nil], "pas de note : même niveau")
        await store.setEffort(7, for: done).value
        XCTAssertEqual(store.intervalHistory(sessions: [session], now: at(23)).map(\.rpe), [7])
    }

    /// Relecture : boxe commencée juste après l'arrêt d'un renfo guidé : elle compte dans la charge.
    func testActivityRightAfterAGuidedSessionCounts() throws {
        let store = try makeStore(.strength)
        let session = try XCTUnwrap(store.plan?.sessions.first)
        store.recordGuided(session, doneFraction: 0.25, at: at(10, 8))
        store.setHealthActivitiesForTesting([activity("box", "boxing", from: at(10, 12), minutes: 50)])
        XCTAssertEqual(store.healthLinks.extras.map(\.id), ["box"])
        XCTAssertTrue(store.loadItems().contains { $0.minutes == 50 })
    }

    /// Relecture : séance dure marquée après un échauffement : la séance dure du lendemain reste allégée, une fois.
    func testSecondMainStillLightensTomorrow() async throws {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: .now))!
        let next = cal.date(byAdding: .day, value: 1, to: day)!
        let store = try makeStore(.run)
        func planned(_ id: String, _ date: Date, _ type: SessionType) -> PlannedSession {
            PlannedSession(id: id, date: Day.key(date), time: nil, type: type, title: "Séance démo", notes: nil,
                           run: nil, strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
        }
        store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-lendemain", version: 1, title: "Plan de démo",
                                  notes: nil, goals: nil,
                                  sessions: [planned("s", day, .run), planned("key", next, .circuit)])
        let warmup = activity("warmup", "running", from: day.addingTimeInterval(9 * 3600), minutes: 8)
        let hard = activity("hard", "hiit", from: day.addingTimeInterval(10 * 3600), minutes: 60)
        store.setHealthActivitiesForTesting([warmup, hard])
        store.recordLaunch("s", at: warmup.start)
        await store.setEffort(9, for: hard).value
        func note() -> String? { store.plan?.sessions.first { $0.id == "key" }?.coachNote }
        XCTAssertEqual(note(), "Allégée par le coach (HIIT la veille)", "en gris")
        await store.markMain(hard, replacing: "s")
        XCTAssertEqual(store.healthLinks.others["s"]?.map(\.activity.id), ["hard"])
        XCTAssertEqual(note(), "Allégée par le coach (HIIT la veille)", "marquée : toujours allégée")
        XCTAssertEqual(store.plan?.sessions.count, 2)
        await store.unlink(hard)
        XCTAssertEqual(note(), "Allégée par le coach (HIIT la veille)", "de nouveau en gris : toujours, une seule fois")
    }

    /// Relecture : course lancée depuis Coach, notée, puis coupée en deux : la 2e partie compte dans la charge.
    func testSecondHalfOfASplitRunCountsForLoad() async throws {
        let store = try makeStore(.run)
        let first = activity("p1", "running", from: at(10, 1), minutes: 30)
        let second = activity("p2", "running", from: at(10, 35), minutes: 15)
        store.setHealthActivitiesForTesting([first, second])
        store.recordLaunch("s", at: at(10))
        await store.rateActivity(6, for: first)
        XCTAssertEqual(store.absorbedSession(for: "p1")?.id, "s")
        XCTAssertEqual(store.healthLinks.extras.map(\.id), ["p2"])
        let minutes = store.loadItems().map(\.minutes).sorted()
        XCTAssertEqual(minutes, [15, 30], "les deux parties comptent, une fois chacune")
    }

    /// Course lancée depuis Coach et notée (journal) : « Retirer » la rend à faire, l'activité repasse en gris.
    func testRatedLaunchedRunCanBeRemoved() async throws {
        let store = try makeStore(.run)
        let run = activity("run", "running", from: at(10, 1), minutes: 30)
        store.setHealthActivitiesForTesting([run])
        store.recordLaunch("s", at: at(10))
        await store.rateActivity(6, for: run)
        XCTAssertNotNil(store.log(for: "s"))
        XCTAssertEqual(store.absorbedSession(for: "run")?.id, "s")

        store.markNotDone("s")
        for _ in 0..<50 where !store.healthLinks.extras.contains(where: { $0.id == "run" }) {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(store.isDone("s"))
        XCTAssertEqual(store.healthLinks.extras.map(\.id), ["run"])
    }
}

/// #236 : migration des choix d'une version précédente, au lancement. Fichiers fictifs dans un dossier temporaire.
@MainActor
final class AutoLinksMigrationTests: XCTestCase {
    /// `activities.json` tel que l'écrivait une version précédente (sans les champs de #236).
    private struct OldFile: Encodable {
        struct Choices: Encodable { var mainFor: [String: String] = [:]; var detached: [String] = [] }
        var choices = Choices()
        var activities: [HealthActivity]
    }

    private let run: HealthActivity = {
        let start = Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: 5, hour: 10)) ?? .distantFuture
        return HealthActivity(id: "a-old", start: start, end: start.addingTimeInterval(2400), kind: "running",
                              durationSec: 2400, distanceKm: nil, avgHR: nil,
                              sourceName: "Exercice", sourceBundleId: "demo.exercice")
    }()

    private func folder() throws -> (URL, UserDefaults) {
        let name = "CoachTests-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appending(path: name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults().removePersistentDomain(forName: name)
        }
        return (directory, defaults)
    }

    private func writePlan(in directory: URL) throws {
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo-migration", version: 1, title: "Plan de démo",
                                notes: nil, goals: nil,
                                sessions: [PlannedSession(id: "s", date: "2030-03-05", time: nil, type: .run,
                                                          title: "Footing démo", notes: nil, run: nil, strength: nil,
                                                          circuit: nil, equipment: nil, originalDate: nil, replaces: nil)])
        try Coding.encoder.encode(plan).write(to: directory.appending(path: "plan.json"))
    }

    private func writeOldActivities(in directory: URL) throws {
        try Coding.encoder.encode(OldFile(activities: [run])).write(to: directory.appending(path: "activities.json"))
    }

    func testMigratedOnceEvenIfAnOldVersionRewritesTheFile() throws {
        let (directory, defaults) = try folder()
        try writePlan(in: directory)
        try writeOldActivities(in: directory)
        let first = PlanStore(directory: directory, defaults: defaults, connectsToWatch: false)
        XCTAssertTrue(first.isDone("s"), "reliée d'office avant : elle le reste")
        XCTAssertTrue(defaults.bool(forKey: PlanStore.autoLinksMigratedKey))

        // Une ancienne version réécrit le fichier sans les nouveaux champs : pas de 2e migration.
        try writeOldActivities(in: directory)
        let second = PlanStore(directory: directory, defaults: defaults, connectsToWatch: false)
        XCTAssertFalse(second.isDone("s"), "la course reste en gris")
    }

    func testNotMarkedWhenThePlanCannotBeRead() throws {
        let (directory, defaults) = try folder()
        try Data("pas un plan".utf8).write(to: directory.appending(path: "plan.json"))
        try writeOldActivities(in: directory)
        _ = PlanStore(directory: directory, defaults: defaults, connectsToWatch: false)
        XCTAssertFalse(defaults.bool(forKey: PlanStore.autoLinksMigratedKey), "migration remise au lancement suivant")
    }

    /// Relecture : mise à jour sans plan, puis nouveau plan : une course d'une autre app reste en gris au relancement.
    func testNoLateMigrationOnANewPlan() throws {
        let (directory, defaults) = try folder()
        try writeOldActivities(in: directory)
        _ = PlanStore(directory: directory, defaults: defaults, connectsToWatch: false)
        XCTAssertTrue(defaults.bool(forKey: PlanStore.autoLinksMigratedKey))
        try writePlan(in: directory)
        let store = PlanStore(directory: directory, defaults: defaults, connectsToWatch: false)
        XCTAssertFalse(store.isDone("s"))
    }

    func testNewInstallHasNothingToMigrate() throws {
        let (directory, defaults) = try folder()
        _ = PlanStore(directory: directory, defaults: defaults, connectsToWatch: false)
        XCTAssertTrue(defaults.bool(forKey: PlanStore.autoLinksMigratedKey))
    }
}
