// DoneElsewhereTests.swift — lancer aujourd'hui la séance d'un autre jour (#286) : une règle = un test. Données fictives.

import XCTest
@testable import Coach

@MainActor
final class DoneElsewhereTests: XCTestCase {
    /// Semaine du lundi 4 au dimanche 10 mars 2030.
    private func at(_ day: Int, _ hour: Int = 12) -> Date {
        Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: day, hour: hour))!
    }
    private func key(_ day: Int) -> String { String(format: "2030-03-%02d", day) }

    private func step(_ minutes: Double, zone: Int, purpose: String = "work") -> RunStep {
        RunStep(purpose: purpose, goal: StepGoal(type: "time", value: minutes, unit: "min"), alert: StepAlert(type: "hrZone", zone: zone))
    }
    private func easy(_ id: String, _ day: Int) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .run, title: "Footing", run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step(40, zone: 2)])]))
    }
    private func fast(_ id: String, _ day: Int) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .run, title: "Fractionné",
                       run: RunWorkout(warmup: step(15, zone: 2),
                                       blocks: [RunBlock(iterations: 6, steps: [step(3, zone: 4), step(2, zone: 1, purpose: "recovery")])],
                                       cooldown: step(10, zone: 1)))
    }
    private func circuit(_ id: String, _ day: Int) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .circuit, title: "Martial cross")
    }
    private func planner(classDay: Int? = nil, done: Set<String> = []) -> DayOffPlanner {
        DayOffPlanner(trainingDays: [], classDay: classDay, isDone: { done.contains($0) })
    }
    private func settings(_ days: Set<Int> = [1, 2, 3, 4, 5, 6, 7]) -> PlanSettings {
        PlanSettings(id: "demo", name: "Plan de démo", objective: .fitness,
                     modules: [ModuleChoice(module: .run, variants: [.urban]), ModuleChoice(module: .strength, variants: [.home])],
                     principal: .run, trainingDays: days, sessionMinutes: 60, gymDays: [], startLevel: .health, startDate: "2030-03-04")
    }
    private func generator(_ sessions: [PlannedSession], today: Int = 5, settings s: PlanSettings? = nil) -> SessionGenerator {
        SessionGenerator(settings: s ?? settings(), sessions: sessions, today: at(today), doneIds: ["a"])
    }

    // MARK: Le jour où elle compte

    func testTomorrowsSessionDoneTodayCountsToday() {
        XCTAssertEqual(DoneElsewhere.day(of: easy("a", 6), doneAt: at(5), declared: false, now: at(5)), key(5))
        XCTAssertEqual(DoneElsewhere.day(of: easy("a", 6), doneAt: at(5), declared: true, now: at(5)), key(5))
        XCTAssertNil(DoneElsewhere.day(of: easy("a", 5), doneAt: at(5), declared: false, now: at(5)), "déjà au bon jour")
    }

    func testMissedSessionDoneTodayCountsToday() {
        XCTAssertEqual(DoneElsewhere.day(of: easy("a", 4), doneAt: at(6), declared: false, now: at(6)), key(6))
        XCTAssertNil(DoneElsewhere.day(of: easy("a", 4), doneAt: at(6), declared: true, now: at(6)), "« Je l'ai faite » : le jour prévu")
        XCTAssertNil(DoneElsewhere.day(of: easy("a", 5), doneAt: at(6, 1), declared: false, now: at(6)), "finie après minuit")
    }

    func testOldHistoryNeverMoves() {
        XCTAssertNil(DoneElsewhere.day(of: easy("a", 9), doneAt: at(4), declared: false, now: at(8)))
    }

    // MARK: La séance qui était prévue aujourd'hui

    func testTodaysSessionTakesTheFreedDay() {
        var done = fast("a", 6); done.date = key(5)
        let after = planner(done: ["a"]).makingRoom(for: "a", on: key(5), freed: key(6), in: [done, easy("b", 5)], now: at(5))
        XCTAssertEqual(after.first { $0.id == "b" }?.date, key(6))
        XCTAssertEqual(after.first { $0.id == "b" }?.originalDate, key(5))
    }

    /// Un fractionné ne va pas le lendemain d'une séance dure : un autre jour libre de la semaine.
    func testHardSessionGoesElsewhereInTheWeek() {
        var done = fast("a", 6); done.date = key(5)
        let after = planner(done: ["a"]).makingRoom(for: "a", on: key(5), freed: key(6), in: [done, fast("b", 5)], now: at(5))
        let b = after.first { $0.id == "b" }
        XCTAssertEqual(b?.date, key(7))
        XCTAssertNil(b?.coachNote)
        XCTAssertEqual(after.count, 2, "rien n'est supprimé")
    }

    /// Dimanche et lundi rapides : l'autre reste une vraie séance, plus loin dans la semaine libérée.
    func testAcrossTwoWeeksItStaysFull() {
        var done = fast("a", 11); done.date = key(10)
        let after = planner(done: ["a"]).makingRoom(for: "a", on: key(10), freed: key(11), in: [done, fast("b", 10)], now: at(10))
        let b = after.first { $0.id == "b" }
        XCTAssertEqual(b?.date, key(12))
        XCTAssertNil(b?.coachNote)
    }

    /// Un seul jour possible, collé à la séance faite : elle y va, allégée.
    func testWithoutRoomItIsLightened() {
        var done = fast("a", 6); done.date = key(5)
        var p = planner(done: ["a"])
        p.trainingDays = [2, 3]
        let b = p.makingRoom(for: "a", on: key(5), freed: key(6), in: [done, fast("b", 5)], now: at(5)).first { $0.id == "b" }
        XCTAssertEqual(b?.date, key(6))
        XCTAssertEqual(b?.coachNote, DayOffPlanner.swappedNote)
    }

    /// Mardi footing, mercredi rapide, jeudi rapide fait mardi : mercredi ne reste pas dur.
    func testHardTomorrowMovesAway() {
        var done = fast("a", 7); done.date = key(5)
        let after = planner(done: ["a"]).makingRoom(for: "a", on: key(5), freed: key(7), in: [done, easy("b", 5), fast("c", 6)], now: at(5))
        XCTAssertEqual(after.first { $0.id == "b" }?.date, key(7))
        let c = after.first { $0.id == "c" }
        XCTAssertEqual(c?.date, key(8))
        XCTAssertNil(c?.coachNote, "déplacée, pas allégée")
    }

    func testHardTomorrowSwapsWithAnEasyRunOrGetsLighter() {
        var done = fast("a", 7); done.date = key(5)
        var p = planner(done: ["a"])
        p.trainingDays = [2, 3, 4]
        var after = p.makingRoom(for: "a", on: key(5), freed: key(7), in: [done, easy("b", 5), fast("c", 6)], now: at(5))
        XCTAssertEqual(after.first { $0.id == "c" }?.date, key(7), "échangée avec le footing")
        XCTAssertEqual(after.first { $0.id == "b" }?.date, key(6))
        p.trainingDays = [2, 3]
        after = p.makingRoom(for: "a", on: key(5), freed: key(4), in: [done, fast("c", 6)], now: at(5))
        XCTAssertEqual(after.first { $0.id == "c" }?.date, key(6))
        XCTAssertEqual(after.first { $0.id == "c" }?.coachNote, DayOffPlanner.swappedNote)
    }

    /// Le jour libéré est dans une semaine allégée : une grosse séance n'y entre pas entière.
    func testLighterWeekStaysLight() {
        var done = easy("a", 11); done.date = key(10)
        let b = planner(done: ["a"]).makingRoom(for: "a", on: key(10), freed: key(11), in: [done, fast("b", 10)], now: at(10),
                                                isLighter: { $0 >= self.at(11, 0) }).first { $0.id == "b" }
        XCTAssertEqual(b?.date, key(11))
        XCTAssertEqual(b?.coachNote, DayOffPlanner.swappedNote)
    }

    /// Déjà dans la semaine allégée, elle peut y changer de jour, entière.
    func testInsideALighterWeekItStillMoves() {
        var done = fast("a", 8); done.date = key(5)
        let c = planner(done: ["a"]).makingRoom(for: "a", on: key(5), freed: key(8), in: [done, easy("b", 5), fast("c", 6)], now: at(5),
                                                isLighter: { _ in true }).first { $0.id == "c" }
        XCTAssertNotEqual(c?.date, key(6))
        XCTAssertNil(c?.coachNote)
    }

    /// App rouverte le lendemain : la séance d'hier prend quand même la place d'aujourd'hui.
    func testArrangedEvenTheDayAfter() {
        var done = fast("a", 6); done.date = key(5)
        let after = planner(done: ["a"]).makingRoom(for: "a", on: key(5), freed: key(6), in: [done, easy("b", 5)], now: at(6))
        XCTAssertEqual(after.first { $0.id == "b" }?.date, key(6))
    }

    // MARK: Un mot avant de partir

    func testWarnsBeforeLaunching() {
        let s = fast("x", 8)
        XCTAssertNil(planner().warning(launching: s, in: [s, easy("b", 4)], now: at(5)))
        XCTAssertNotNil(planner(done: ["b"]).warning(launching: s, in: [s, fast("b", 4)], now: at(5)), "dur hier")
        XCTAssertNil(planner().warning(launching: s, in: [s, fast("b", 4)], now: at(5)), "hier pas fait")
        XCTAssertNil(planner().warning(launching: s, in: [s, fast("b", 6)], now: at(5)), "demain, le coach s'en occupe")
        XCTAssertNotNil(planner(done: ["b"]).warning(launching: s, in: [s, fast("b", 5)], now: at(5)), "déjà une grosse séance aujourd'hui")
        XCTAssertNil(planner(done: ["b"]).warning(launching: easy("y", 8), in: [fast("b", 5)], now: at(5)), "un footing en plus, ça va")
        var g = generator([easy("a", 4), s])
        XCTAssertNil(g.warning(launching: easy("y", 8)))
        g.recovery = .veryLow
        XCTAssertEqual(g.warning(launching: s), "Récupération nettement en baisse cette nuit.")
        g.recovery = .unknown
        g.pains = [.init(date: at(4), zone: .knee, marked: true)]
        XCTAssertNotNil(g.warning(launching: s))
    }

    func testClassKeepsItsDay() {
        var done = easy("a", 6); done.date = key(5)
        let sessions = [done, circuit("b", 5)]
        XCTAssertEqual(planner(classDay: 2, done: ["a"]).makingRoom(for: "a", on: key(5), freed: key(6), in: sessions, now: at(5)), sessions)
    }

    // MARK: Le jour libéré

    func testFreedDayGetsTheRarestSport() throws {
        let s = try XCTUnwrap(generator([easy("a", 5)]).refill(key(6)))
        XCTAssertEqual(s.type, .strength)
        XCTAssertEqual(s.date, key(6))
        XCTAssertFalse(s.isGenerated, "le coach doit pouvoir l'alléger ensuite")
    }

    func testRestAfterAHardSession() {
        XCTAssertNil(generator([fast("a", 5)]).refill(key(6)), "séance dure la veille")
        XCTAssertNil(generator([easy("a", 5), fast("b", 7)]).refill(key(6)), "séance dure le lendemain")
    }

    func testRestWhenTheNightWasBadOrThePlanIsNotOurs() {
        var g = generator([easy("a", 5)])
        g.recovery = .low
        XCTAssertNil(g.refill(key(6)))
        g = generator([easy("a", 5)])
        g.settings = nil
        XCTAssertNil(g.refill(key(6)))
        XCTAssertNil(generator([easy("a", 5)], settings: settings([1, 2, 4])).refill(key(6)), "pas un jour d'entraînement")
    }

    func testAlwaysARestDayAndOneExtraAWeek() {
        let full = [4, 5, 7, 8, 9, 10].map { easy($0 == 5 ? "a" : "s\($0)", $0) }
        XCTAssertNil(generator(full).refill(key(6)))
        var bonus = easy("bonus-x", 9); bonus.title = "Footing"
        XCTAssertNil(generator([easy("a", 5), bonus]).refill(key(6)))
        let row = [8, 9, 10, 11, 12].map { easy("s\($0)", $0) }
        XCTAssertNil(generator([easy("a", 5)] + row).refill(key(7)), "six jours de suite")
        // Lundi pas fait : on s'est reposé.
        XCTAssertNotNil(generator([easy("s4", 4), easy("a", 5)] + [8, 9, 10].map { easy("s\($0)", $0) }).refill(key(6)))
    }

    // MARK: Dans le plan

    private func day(_ offset: Int) -> String { Day.key(Calendar.current.date(byAdding: .day, value: offset, to: .now)!) }

    private func store(_ sessions: [PlannedSession]) async throws -> PlanStore {
        let store = try IsolatedStore(self).store
        store.runSync = { _ in "ok" }
        try await store.apply(TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Plan de démo", notes: nil, goals: nil, sessions: sessions))
        return store
    }

    private func activity() -> HealthActivity {
        let start = Date.now.addingTimeInterval(1)
        return HealthActivity(id: "h", start: start, end: start.addingTimeInterval(2400), kind: "running", durationSec: 2400,
                              sourceName: "Exercice", sourceBundleId: "com.apple.health")
    }

    private func run(_ id: String, _ offset: Int) -> PlannedSession {
        var s = easy(id, 5); s.date = day(offset); return s
    }

    func testLaunchedButNotDoneChangesNothing() async throws {
        let store = try await store([run("a", 1)])
        store.recordLaunch("a")
        await store.settleDoneElsewhere()
        XCTAssertEqual(store.plan?.sessions, [run("a", 1)])
        XCTAssertTrue(store.thread.messages.isEmpty)
    }

    /// Lancée puis annulée : la course libre d'après n'est pas cette séance.
    func testCancelledLaunchIsForgotten() async throws {
        let store = try await store([run("a", 1)])
        store.recordLaunch("a")
        store.cancelLaunch("a")
        store.setHealthActivitiesForTesting([activity()])
        await store.settleDoneElsewhere()
        XCTAssertFalse(store.isDone("a"))
        XCTAssertEqual(store.plan?.sessions, [run("a", 1)])
    }

    func testDoneTodayMovesAndTheCoachSaysIt() async throws {
        let store = try await store([run("a", 1), run("b", 0)])
        store.recordLaunch("a")
        let activity = activity()
        store.setHealthActivitiesForTesting([activity])
        await store.settleDoneElsewhere()
        XCTAssertEqual(store.plan?.sessions.first { $0.id == "a" }?.date, day(0))
        XCTAssertEqual(store.plan?.sessions.first { $0.id == "b" }?.date, day(1))
        XCTAssertTrue(store.isDone("a"))
        let said = try XCTUnwrap(store.thread.messages.last)
        XCTAssertEqual(said.text, "« Footing » compte pour aujourd'hui. « Footing » passe demain.")
        await store.settleDoneElsewhere()
        XCTAssertEqual(store.thread.messages.count, 1, "une seule fois")
        // « Annuler » : la séance déplacée revient, la séance faite reste à aujourd'hui.
        let undo = try XCTUnwrap(said.undo)
        await store.undo(undo)
        XCTAssertEqual(store.plan?.sessions.first { $0.id == "b" }?.date, day(0))
        XCTAssertEqual(store.plan?.sessions.first { $0.id == "a" }?.date, day(0))
    }

    func testNothingElsePlannedMeansRest() async throws {
        let store = try await store([run("a", 1)])
        store.recordLaunch("a")
        store.setHealthActivitiesForTesting([activity()])
        await store.settleDoneElsewhere()
        XCTAssertEqual(store.thread.messages.last?.text, "« Footing » compte pour aujourd'hui. Demain, tu te reposes.")
        XCTAssertNil(store.thread.messages.last?.undo)
    }
}
