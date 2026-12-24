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
        XCTAssertEqual(Achievements.state(week(0, 2, 3)), .missed)
        XCTAssertEqual(Achievements.state(week(0, 2, 3, extra: true)), .held, "un jour de sport hors plan compense une séance")
        XCTAssertEqual(Achievements.state(week(0, 3, 4)), .held, "une séance d'écart dès 4 prévues")
        XCTAssertEqual(Achievements.state(week(0, 2, 4, extra: true)), .missed)
        XCTAssertEqual(Achievements.state(week(0, 0, 1, extra: true)), .missed, "jamais sans aucune séance faite")
        XCTAssertEqual(Achievements.state(week(0, 1, 4, excused: true)), .neutral, "douleur ou fatigue : ni pour ni contre")
        XCTAssertEqual(Achievements.state(week(0, 0, 0)), .neutral, "semaine de repos")
    }

    func testStreakIsPausedByOneMissedWeekAndResetByTwo() {
        let one = [week(0, 3, 3), week(1, 3, 3), week(2, 0, 3), week(3, 3, 3)]
        XCTAssertEqual(Achievements.streak(one, currentWeek: mondays[4]), .init(current: 3, best: 3))
        let two = [week(0, 3, 3), week(1, 3, 3), week(2, 0, 3), week(3, 1, 3), week(4, 3, 3)]
        XCTAssertEqual(Achievements.streak(two, currentWeek: mondays[5]), .init(current: 1, best: 2))
        let excused = [week(0, 3, 3), week(1, 0, 3, excused: true), week(2, 0, 3, excused: true), week(3, 3, 3)]
        XCTAssertEqual(Achievements.streak(excused, currentWeek: mondays[4]).current, 2)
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
        XCTAssertEqual(next.map(\.id), ["days-10", "weeks-4", "halfway-5"], "pas de pompes tant qu'il n'y en a pas")
        let before = totals
        totals.days = 10
        totals.done = 5
        XCTAssertEqual(Achievements.gained(from: before, to: totals).map(\.id), ["days-10", "halfway-5"])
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
}
