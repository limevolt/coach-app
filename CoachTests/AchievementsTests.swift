// AchievementsTests.swift — progrès (#220) : semaines tenues, jalons, records. Données fictives.

import XCTest
@testable import Coach

final class AchievementsTests: XCTestCase {
    private typealias W = Achievements.Week

    /// Lundis fictifs de janvier à mars 2030.
    private let mondays = ["2030-01-07", "2030-01-14", "2030-01-21", "2030-01-28", "2030-02-04", "2030-02-11"]

    private func week(_ i: Int, _ done: Int, _ planned: Int, extra: Bool = false, excused: Bool = false) -> W {
        W(start: mondays[i], planned: planned, done: done, extra: extra, excused: excused)
    }

    func testWeekState() {
        XCTAssertEqual(Achievements.state(week(0, 3, 3)), .held)
        XCTAssertEqual(Achievements.state(week(0, 2, 3)), .held, "une séance d'écart dès 3 prévues")
        XCTAssertEqual(Achievements.state(week(0, 1, 2)), .missed)
        XCTAssertEqual(Achievements.state(week(0, 1, 2, extra: true)), .held, "un autre sport compense une séance")
        XCTAssertEqual(Achievements.state(week(0, 3, 5)), .missed)
        XCTAssertEqual(Achievements.state(week(0, 3, 5, extra: true)), .held)
        XCTAssertEqual(Achievements.state(week(0, 1, 3, extra: true)), .missed, "au moins la moitié du plan")
        XCTAssertEqual(Achievements.state(week(0, 4, 4, excused: true)), .held, "séances adaptées faites malgré une douleur")
        XCTAssertEqual(Achievements.state(week(0, 0, 1, extra: true)), .missed, "jamais sans aucune séance faite")
        XCTAssertEqual(Achievements.state(week(0, 1, 4, excused: true)), .neutral, "douleur ou fatigue : ni pour ni contre")
        XCTAssertEqual(Achievements.state(week(0, 0, 0)), .neutral, "semaine de repos")
    }

    func testStreakIsPausedByHolidaysAndResetByThreeMissedWeeks() {
        let holidays = [week(0, 3, 3), week(1, 3, 3), week(2, 0, 3), week(3, 0, 3), week(4, 3, 3)]
        XCTAssertEqual(Achievements.streak(holidays, currentWeek: mondays[5]), .init(current: 3, best: 3))
        let long = [week(0, 3, 3), week(1, 0, 3), week(2, 0, 3), week(3, 0, 3), week(4, 3, 3)]
        XCTAssertEqual(Achievements.streak(long, currentWeek: mondays[5]), .init(current: 1, best: 1))
        // Une semaine neutre coupe la suite de semaines manquées.
        let mixed = [week(0, 3, 3), week(1, 0, 3), week(2, 0, 3), week(3, 0, 3, excused: true), week(4, 0, 3)]
        XCTAssertEqual(Achievements.streak(mixed, currentWeek: mondays[5]).current, 1)
    }

    func testExcusedWeeksCoverTheRestAfterPain() throws {
        let cal = PlanWeeks.calendar()
        func day(_ s: String) throws -> Date { try XCTUnwrap(PlanDate.date(s)).addingTimeInterval(12 * 3600) }
        // Douleur marquée un jeudi : cette semaine et les deux suivantes.
        XCTAssertEqual(Achievements.excusedWeeks([.init(date: try day("2030-01-10"), painZone: "knee", marked: true)], calendar: cal),
                       [mondays[0], mondays[1], mondays[2]])
        // Gêne légère : rien la première fois, pareil qu'une douleur marquée la deuxième.
        let light = Achievements.Signal(date: try day("2030-01-10"), painZone: "knee")
        XCTAssertEqual(Achievements.excusedWeeks([light], calendar: cal), [])
        XCTAssertEqual(Achievements.excusedWeeks([light, .init(date: try day("2030-01-17"), painZone: "knee")], calendar: cal),
                       [mondays[1], mondays[2], mondays[3]])
        XCTAssertEqual(Achievements.excusedWeeks([light, .init(date: try day("2030-01-17"), painZone: "ankle")], calendar: cal), [])
        // Fatigue en semaine, puis le week-end.
        XCTAssertEqual(Achievements.excusedWeeks([.init(date: try day("2030-01-09"), fatigued: true)], calendar: cal), [mondays[0]])
        XCTAssertEqual(Achievements.excusedWeeks([.init(date: try day("2030-01-13"), fatigued: true)], calendar: cal),
                       [mondays[0], mondays[1]])
    }

    func testARunMuchLongerThanPlannedIsNotCelebrated() {
        XCTAssertTrue(Achievements.respectsPlan(minutes: 44, planned: 40))
        XCTAssertFalse(Achievements.respectsPlan(minutes: 60, planned: 40))
        XCTAssertFalse(Achievements.respectsPlan(minutes: 40, planned: nil))
    }

    func testCurrentWeekCountsOnlyOnceComplete() {
        let past = week(0, 3, 3)
        XCTAssertEqual(Achievements.streak([past, week(1, 0, 3)], currentWeek: mondays[1]).current, 1)
        XCTAssertEqual(Achievements.streak([past, week(1, 3, 4)], currentWeek: mondays[1]).current, 1, "encore une séance à faire")
        XCTAssertEqual(Achievements.streak([past, week(1, 3, 3)], currentWeek: mondays[1]).current, 2)
        XCTAssertEqual(Achievements.streak([past, week(1, 3, 3)], currentWeek: mondays[0]).current, 1, "pas les semaines à venir")
    }

    func testStreakEndsAfterALongBreak() {
        let weeks = [week(0, 3, 3), week(1, 3, 3)]
        XCTAssertEqual(Achievements.streak(weeks, currentWeek: "2030-02-11").current, 2, "4 semaines sans plan : en pause")
        XCTAssertEqual(Achievements.streak(weeks, currentWeek: "2030-04-08"), .init(current: 0, best: 2))
    }

    func testMilestones() {
        var totals = Achievements.Totals(days: 9, bestWeeks: 3, planned: 9, done: 4, pushups: 0)
        let next = Achievements.next(Achievements.milestones(totals))
        XCTAssertEqual(next.map(\.id), ["weeks-4", "halfway-5", "days-10"], "pas de pompes tant qu'il n'y en a pas")
        let before = totals
        totals.days = 10
        totals.done = 5
        XCTAssertEqual(Achievements.gained(from: before, to: totals).map(\.id), ["halfway-5", "days-10"])
        XCTAssertTrue(Achievements.gained(from: totals, to: totals).isEmpty)
        // Plusieurs jalons de la même famille d'un coup : seulement le plus haut.
        XCTAssertEqual(Achievements.gained(from: .init(), to: .init(pushups: 600)).map(\.id), ["pushups-500"])
    }

    func testPushups() {
        var log = SessionLog(id: UUID(), sessionId: "a", completedAt: .now)
        log.sets = [SetLog(exercise: "Pompes", setNumber: 1, reps: 12), SetLog(exercise: "Pompes inclinées", setNumber: 1, reps: 8),
                    SetLog(exercise: "Pompes piquées", setNumber: 1, reps: 10), SetLog(exercise: "Squat", setNumber: 1, reps: 20)]
        XCTAssertEqual(Achievements.pushups(in: log), 20)
    }

    private func run(_ id: String, day: Double, km: Double?, kind: String = "running") -> HealthActivity {
        let start = Date(timeIntervalSince1970: 1_893_456_000 + day * 86_400)
        return HealthActivity(id: id, start: start, end: start.addingTimeInterval(3600), kind: kind, durationSec: 3600,
                              distanceKm: km, avgHR: nil, sourceName: "Démo", sourceBundleId: "demo")
    }

    func testLongestRun() throws {
        XCTAssertNil(Achievements.longestRun([run("a", day: 0, km: nil), run("b", day: 1, km: 20, kind: "hiking")]))
        let best = try XCTUnwrap(Achievements.longestRun([run("c", day: 3, km: 7), run("a", day: 0, km: 8), run("b", day: 1, km: 9.5)]))
        XCTAssertEqual(best.activityId, "b")
        XCTAssertEqual(try XCTUnwrap(best.gainKm), 1.5, accuracy: 0.001)
    }

    func testMergedWeeksOfTwoPlans() {
        let kept = [W(start: mondays[0], planned: 3, done: 3), W(start: mondays[1], planned: 1, done: 1)]
        let merged = Achievements.merged(kept, [W(start: mondays[1], planned: 2, done: 2), W(start: mondays[2], planned: 3, done: 0)])
        XCTAssertEqual(merged.map(\.planned), [3, 3, 3])
        XCTAssertEqual(merged.map(\.done), [3, 3, 0])
    }

    // MARK: Dans l'app

    @MainActor
    private func plan(_ id: String, _ dates: [Date]) -> TrainingPlan {
        TrainingPlan(schemaVersion: 1, planId: id, version: 1, title: "Démo", notes: nil, goals: nil,
                     sessions: dates.enumerated().map { i, d in
                         PlannedSession(id: "s\(i)", date: Day.key(d), type: .run, title: "Footing démo")
                     })
    }

    @MainActor
    func testProgressSurvivesANewPlan() async throws {
        let isolated = try IsolatedStore(self)
        let store = isolated.store
        store.runSync = { _ in "ok" }
        store.runRemoveAll = {}
        let cal = Calendar.current
        let monday = PlanWeeks.start(of: .now)
        let past = [-14, -13, -7, -6].map { cal.date(byAdding: .day, value: $0, to: monday)! }
        try await store.apply(plan("a", past))
        // Plan créé avant ces semaines : la date de création ne doit pas les écarter dans ce test.
        isolated.defaults.removeObject(forKey: "lastReset")
        store.logs = past.enumerated().map { SessionLog(id: UUID(), sessionId: "s\($0.offset)", completedAt: $0.element.addingTimeInterval(3600 * 9)) }
        XCTAssertEqual(store.progress().streak, .init(current: 2, best: 2))
        XCTAssertEqual(store.progress().totals.days, 4)

        try await store.apply(plan("b", [.now]))
        XCTAssertEqual(store.progress().streak, .init(current: 2, best: 2), "la série continue avec le nouveau plan")
        XCTAssertEqual(store.progress().totals.days, 4)
        XCTAssertEqual(store.progress().totals.done, 0)

        await store.resetPlan()
        XCTAssertEqual(store.progress().streak.current, 2)
        let reopened = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        XCTAssertEqual(reopened.progress().streak.current, 2, "gardé après redémarrage")
    }

    @MainActor
    func testNewsOfTheDayAndSilenceWhenItHurts() async throws {
        let isolated = try IsolatedStore(self)
        let store = isolated.store
        store.runSync = { _ in "ok" }
        store.runRemoveAll = {}
        let cal = Calendar.current
        let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!
        let demo = plan("a", [noon] + (1...8).map { cal.date(byAdding: .day, value: $0, to: noon)! })
        try await store.apply(demo)
        let today = demo.sessions[0]
        XCTAssertNil(store.progressNews(for: today), "pas encore faite")
        store.logs = [SessionLog(id: UUID(), sessionId: "s0", completedAt: noon)]
        XCTAssertEqual(store.progressNews(for: today, now: noon)?.milestone?.id, "days-1")
        store.logs[0].pain = SessionPain(zone: "knee", marked: false)
        XCTAssertNil(store.progressNews(for: today, now: noon), "rien n'est fêté avec une douleur")
        XCTAssertEqual(store.progress(now: noon).totals.days, 1, "mais la séance compte")
    }

    @MainActor
    func testAdvisedRestAndAddedSessionsNeverCostTheWeek() async throws {
        let isolated = try IsolatedStore(self)
        let store = isolated.store
        store.runSync = { _ in "ok" }
        store.runRemoveAll = {}
        let cal = Calendar.current
        let monday = cal.date(byAdding: .day, value: -7, to: PlanWeeks.start(of: .now))!
        let days = [0, 2].map { cal.date(byAdding: .day, value: $0, to: monday)! }
        try await store.apply(plan("a", days))
        isolated.defaults.removeObject(forKey: "lastReset")
        store.logs = [SessionLog(id: UUID(), sessionId: "s0", completedAt: days[0].addingTimeInterval(9 * 3600))]
        XCTAssertEqual(store.progress().streak.current, 0, "1 séance sur 2")
        store.rememberRestDay(days[1])
        XCTAssertEqual(store.progress().streak.current, 1, "repos conseillé et suivi")
    }

    /// Semaine passée fictive : lundi, mercredi, vendredi.
    @MainActor
    private func lastWeek(_ offsets: [Int] = [0, 2, 4]) -> [Date] {
        let monday = Calendar.current.date(byAdding: .day, value: -7, to: PlanWeeks.start(of: .now))!
        return offsets.map { Calendar.current.date(byAdding: .day, value: $0, to: monday)! }
    }

    @MainActor
    private func log(_ id: String, _ day: Date) -> SessionLog {
        SessionLog(id: UUID(), sessionId: id, completedAt: day.addingTimeInterval(9 * 3600))
    }

    @MainActor
    private func quietStore() throws -> IsolatedStore {
        let isolated = try IsolatedStore(self)
        isolated.store.runSync = { _ in "ok" }
        isolated.store.runRemoveAll = {}
        return isolated
    }

    @MainActor
    func testUpdateOfTheSamePlanKeepsTheStreak() async throws {
        let isolated = try quietStore()
        let store = isolated.store
        let days = lastWeek()
        let first = plan("a", days)
        try await store.apply(first)
        isolated.defaults.removeObject(forKey: "lastReset")
        store.logs = days.enumerated().map { log("s\($0.offset)", $0.element) }
        XCTAssertEqual(store.progress().streak.current, 1)
        // Même version réimportée : rien n'est compté deux fois.
        try await store.apply(first)
        XCTAssertEqual(store.progress().streak, .init(current: 1, best: 1))
        // Mise à jour sans le passé, comme le format le demande.
        var next = first
        next.version = 2
        next.sessions = [PlannedSession(id: "n0", date: Day.key(.now), type: .run, title: "Footing démo")]
        try await store.apply(next)
        XCTAssertEqual(store.progress().streak, .init(current: 1, best: 1))
    }

    @MainActor
    func testChangingThePlanNeverHidesMissedSessions() async throws {
        let isolated = try quietStore()
        let store = isolated.store
        // Une seule séance faite sur trois la semaine passée, puis un nouveau plan.
        let days = lastWeek()
        try await store.apply(plan("a", days))
        isolated.defaults.removeObject(forKey: "lastReset")
        store.logs = [log("s0", days[0])]
        try await store.apply(plan("b", [.now]))
        XCTAssertEqual(store.progress().streak, .init(current: 0, best: 0))
    }

    @MainActor
    func testCoachWorkoutIsNotAnotherSport() async throws {
        let isolated = try quietStore()
        let store = isolated.store
        let days = lastWeek([0, 2])
        try await store.apply(plan("a", days))
        isolated.defaults.removeObject(forKey: "lastReset")
        store.logs = [log("s0", days[0])]
        func activity(_ source: String, _ day: Date) -> HealthActivity {
            let start = day.addingTimeInterval(8.5 * 3600)
            return HealthActivity(id: source + Day.key(day), start: start, end: start.addingTimeInterval(1800), kind: "squash",
                                  durationSec: 1800, distanceKm: nil, avgHR: nil, sourceName: "Démo", sourceBundleId: source)
        }
        store.setHealthActivitiesForTesting([activity((Bundle.main.bundleIdentifier ?? "") + ".watchkitapp", days[0])])
        XCTAssertEqual(store.progress().streak.current, 0, "la séance de Coach elle-même n'est pas un autre sport")
        store.setHealthActivitiesForTesting([activity("demo.autre", Calendar.current.date(byAdding: .day, value: 3, to: days[0])!)])
        XCTAssertEqual(store.progress().streak.current, 1, "un vrai autre sport compense")
    }

    @MainActor
    func testDamagedFileIsSetAside() async throws {
        let isolated = try quietStore()
        let url = isolated.directory.appending(path: "progress.json")
        try Data("pas du json".utf8).write(to: url)
        let days = lastWeek()
        try await isolated.store.apply(plan("a", days))
        isolated.defaults.removeObject(forKey: "lastReset")
        isolated.store.logs = days.enumerated().map { log("s\($0.offset)", $0.element) }
        try await isolated.store.apply(plan("b", [.now]))
        XCTAssertEqual(isolated.store.progress().streak.current, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: isolated.directory.appending(path: "progress-illisible.json").path))
        XCTAssertNoThrow(try Coding.decoder.decode(Achievements.Kept.self, from: Data("{}".utf8)))
    }

    /// Records et jalons de l'onglet Progrès : ceux de ce plan ; l'ancien record reste connu à part.
    @MainActor
    func testPlanProgressIgnoresWhatCameBefore() async throws {
        struct File: Codable { var choices: ActivityChoices, activities: [HealthActivity] }
        func run(_ offset: Int, km: Double) -> HealthActivity {
            let start = Calendar.current.date(byAdding: .day, value: offset, to: .now)!
            return HealthActivity(id: "r\(offset)", start: start, end: start.addingTimeInterval(3_600), kind: "running",
                                  durationSec: 3_600, distanceKm: km, avgHR: nil, sourceName: "Démo", sourceBundleId: "demo.app")
        }
        let isolated = try IsolatedStore(self)
        let day = Day.key(Calendar.current.date(byAdding: .day, value: -7, to: .now)!)
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Démo", notes: nil, goals: nil,
                                sessions: [PlannedSession(id: "a", date: day, type: .run, title: "Footing")])
        try Coding.encoder.encode(plan).write(to: isolated.directory.appending(path: "plan.json"))
        try Coding.encoder.encode(File(choices: ActivityChoices(), activities: [run(-60, km: 13), run(-3, km: 8)]))
            .write(to: isolated.directory.appending(path: "activities.json"))
        let store = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        XCTAssertEqual(store.progress(inPlan: true).longestRun?.km, 8)
        XCTAssertEqual(store.progress().longestRun?.km, 13)
        XCTAssertEqual(store.progress(inPlan: true).totals.days, 1)
    }
}
