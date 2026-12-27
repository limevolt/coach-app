// SportCurvesTests.swift — courbes par sport, cœur d'une séance et cases du calendrier (#285).
// Données fictives uniquement.

import SwiftUI
import XCTest
@testable import Coach

final class SportCurvesTests: XCTestCase {
    private static func day(_ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: day, hour: 18))!
    }

    private func session(_ id: String, _ type: SessionType = .run, title: String = "Footing facile") -> PlannedSession {
        PlannedSession(id: id, date: "2030-01-01", time: "18:00", type: type, title: title, notes: nil,
                       run: nil, strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
    }

    private func activity(_ day: Int, minutes: Double, km: Double? = nil, kind: String = "running") -> HealthActivity {
        HealthActivity(id: "a\(day)-\(kind)", start: Self.day(day), end: Self.day(day).addingTimeInterval(minutes * 60), kind: kind,
                       durationSec: minutes * 60, distanceKm: km, avgHR: nil, sourceName: "Démo", sourceBundleId: "demo.app")
    }

    private func log(sets: [Int]) -> SessionLog {
        SessionLog(id: UUID(), sessionId: "s", completedAt: Self.day(1), rpe: nil, note: nil,
                   sets: sets.enumerated().map { SetLog(exercise: "Squat", setNumber: $0 + 1, reps: $1) }, title: nil, kind: nil)
    }

    /// L'allure baisse : c'est mieux, la courbe monte et l'écart se dit.
    func testFasterPaceGoesUp() throws {
        let curves = SportCurve.make([
            .init(session: session("b"), date: Self.day(8), activity: activity(8, minutes: 30, km: 5)),
            .init(session: session("a"), date: Self.day(1), activity: activity(1, minutes: 31, km: 5))
        ])
        let curve = try XCTUnwrap(curves.first)
        XCTAssertEqual(curve.sport, .run)
        XCTAssertEqual(curve.values, [372, 360], "dans l'ordre des dates")
        XCTAssertEqual(curve.value, "6:00")
        XCTAssertTrue(curve.caption.hasSuffix(", 12 s de mieux"), curve.caption)
        XCTAssertEqual(curve.heights, [0, 1])
    }

    /// Un jour moins bon ne se commente pas.
    func testSlowerPaceSaysNothing() throws {
        let curve = try XCTUnwrap(SportCurve.make([], runs: [activity(1, minutes: 30, km: 5), activity(8, minutes: 31, km: 5)]).first)
        XCTAssertEqual(curve.measure, .pace(easy: false))
        XCTAssertEqual(curve.caption, "au km")
    }

    func testRunsWithoutUsableDistanceGiveNoCurve() {
        XCTAssertTrue(SportCurve.make([], runs: [activity(1, minutes: 30), activity(2, minutes: 5, km: 0.5),
                                                activity(3, minutes: 60, km: 5, kind: "hiking")]).isEmpty)
    }

    /// Sans WOD comparable, le renfo se mesure en répétitions.
    func testStrengthFallsBackToReps() throws {
        let curve = try XCTUnwrap(SportCurve.make([
            .init(session: session("a", .strength, title: "Renfo A"), date: Self.day(1), log: log(sets: [10, 10])),
            .init(session: session("b", .strength, title: "Renfo A"), date: Self.day(3), log: log(sets: [12, 12, 12]))
        ]).first)
        XCTAssertEqual(curve.measure, .reps)
        XCTAssertEqual(curve.value, "36")
        XCTAssertEqual(curve.caption, "répétitions dans ta séance, 16 de plus")
    }

    func testStairsUseTheirOwnCurve() throws {
        let curve = try XCTUnwrap(SportCurve.make([
            .init(session: session("e", title: "Escaliers"), date: Self.day(1), activity: activity(1, minutes: 36, kind: "stairClimbing"))
        ]).first)
        XCTAssertEqual(curve.sport, .stairs)
        XCTAssertEqual([curve.value, curve.caption], ["36", "minutes d'escaliers"])
        XCTAssertNil(curve.start, "une seule séance : pas encore de courbe")
    }

    func testCurveKeepsTheLatestSessionsAndFlatValues() {
        let runs = (1...20).map { activity($0, minutes: 30, km: 5) }
        let curve = SportCurve.make([], runs: runs).first
        XCTAssertEqual(curve?.values.count, SportCurve.maxPoints)
        XCTAssertEqual(curve?.dates.last, Self.day(20))
        XCTAssertEqual(Set(curve?.heights ?? []), [0.5], "toutes pareilles : une ligne au milieu")
    }

    // MARK: Cœur

    func testHeartCurveNeedsEnoughMeasures() {
        let interval = DateInterval(start: Self.day(1), duration: 600)
        func samples(_ n: Int) -> [HeartRateSample] {
            (0..<n).map { HeartRateSample(date: interval.start.addingTimeInterval(600 * Double($0) / Double(n)), bpm: 100 + Double($0)) }
        }
        XCTAssertTrue(HeartCurve.heights([], in: interval, points: 10).isEmpty)
        XCTAssertTrue(HeartCurve.heights(samples(3), in: interval, points: 10).isEmpty)
        let curve = HeartCurve.heights(samples(100), in: interval, points: 10)
        XCTAssertEqual(curve.count, 10)
        XCTAssertEqual([curve.first, curve.last], [0, 1])
        XCTAssertTrue(HeartCurve.heights(samples(100), in: DateInterval(start: Self.day(1), duration: 0), points: 10).isEmpty)
    }

    // MARK: Cases du calendrier

    private func dayCell(_ status: WeekOverview.Status, sessions: [PlannedSession] = [], extras: [HealthActivity] = [],
                         today: Bool = false, past: Bool = true) -> WeekOverview.Day {
        WeekOverview.Day(date: Self.day(1), sessions: sessions, isToday: today, main: sessions.first, status: status,
                         extras: extras, isPast: past)
    }

    func testCalendarDots() {
        let run = session("a"), squash = activity(1, minutes: 50, kind: "squash"), walk = activity(1, minutes: 40, kind: "walking")
        XCTAssertEqual(CalendarDot.State(dayCell(.done, sessions: [run])), .done(.sport(.run)))
        XCTAssertEqual(CalendarDot.State(dayCell(.missed, sessions: [run])), .empty, "pas faite : un rond vide, jamais un reproche")
        XCTAssertEqual(CalendarDot.State(dayCell(.missed, sessions: [run], extras: [squash])), .done(.system(squash.info.symbol)))
        XCTAssertEqual(CalendarDot.State(dayCell(.rest, extras: [walk])), .calm(walk.info.symbol), "montrée, pas comptée")
        XCTAssertEqual(CalendarDot.State(dayCell(.planned, sessions: [run], today: true, past: false)), .today(.run))
        XCTAssertEqual(CalendarDot.State(dayCell(.planned, sessions: [run], past: false)), .planned)
        XCTAssertEqual(CalendarDot.State(dayCell(.planned, sessions: [run], past: false), isGoal: true), .goal)
        XCTAssertEqual(CalendarDot.State(dayCell(.rest, past: false)), .ahead)
    }

    // MARK: Textes

    func testStreakCardTexts() {
        let none = Achievements.Streak(), three = Achievements.Streak(current: 3, best: 5)
        let history = PlanHistory(plannedDone: 10, extras: 2, free: 0, activeDays: 11)
        XCTAssertEqual(ProgressText.streak(none, perfectWeek: false), "Ta série commence ici")
        XCTAssertEqual(ProgressText.streak(three, perfectWeek: false), "3 semaines tenues")
        XCTAssertEqual(ProgressText.total(history, streak: three, perfectWeek: false), "12 séances depuis le début")
        XCTAssertEqual(ProgressText.streak(three, perfectWeek: true), "Semaine parfaite.")
        XCTAssertEqual(ProgressText.total(history, streak: three, perfectWeek: true), "3 semaines tenues · 12 séances depuis le début")
    }

    func testFigureOfADoneSession() {
        XCTAssertEqual(DoneItem.figure(session: session("a"), activity: activity(1, minutes: 43, km: 7.2), log: nil)?.short, "7,2 km")
        XCTAssertEqual(DoneItem.figure(session: nil, activity: activity(1, minutes: 50, kind: "squash"), log: nil)?.short, "50 min")
        XCTAssertEqual(DoneItem.figure(session: session("r", .strength), activity: nil, log: log(sets: [10, 12]))?.value, "22")
        XCTAssertNil(DoneItem.figure(session: session("a"), activity: nil, log: nil), "notée à la main : pas de chiffre inventé")
    }
}
