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

    /// Footings du même genre, un par semaine de 4 jours : allure en secondes par km, cœur facultatif.
    private func easyRuns(_ paces: [Double], hearts: [Double]? = nil, from first: Int = 1) -> SportCurve? {
        SportCurve.make(paces.enumerated().map { i, pace in
            var a = activity(first + 4 * i, minutes: pace * 6 / 60, km: 6)
            a.avgHR = hearts?[i]
            return .init(session: session("r\(i)"), date: Self.day(first + 4 * i), activity: a)
        }).first
    }

    private func story(_ curve: SportCurve?, quiet: Bool = false) throws -> CurveStory {
        let curve = try XCTUnwrap(curve)
        return CurveStory.make(curve, quiet: quiet, now: curve.lastActive.addingTimeInterval(86_400))
    }

    private func strength(_ day: Int, reps: [Int], kg: Double? = nil, title: String = "Renfo A") -> SportCurve.Done {
        var l = log(sets: reps)
        l.sets = l.sets?.map { var s = $0; s.weightKg = kg; return s }
        return .init(session: session("f\(day)", .strength, title: title), date: Self.day(day), log: l)
    }

    func testFasterPaceGoesUp() throws {
        let curve = try XCTUnwrap(easyRuns([372, 360]))
        XCTAssertEqual(curve.measure, .easyPace)
        XCTAssertEqual(curve.points.map(\.value), [372, 360])
        XCTAssertEqual(curve.heights, [0, 1])
        XCTAssertEqual(curve.label(360), "6:00 /km")
    }

    /// Avant 6 séances, on compte seulement.
    func testFiveSessionsOnlyCount() throws {
        let story = try story(easyRuns([380, 375, 370, 365, 360]))
        XCTAssertEqual(story.verdict, .tooEarly)
        XCTAssertEqual(story.count, 5)
        XCTAssertNil(story.coach)
    }

    /// La valeur du milieu : une sortie ratée ne change pas la conclusion.
    func testComparesFirstAndLastThreeAndIgnoresOneBadDay() throws {
        let story = try story(easyRuns([380, 380, 380, 360, 500, 360]))
        XCTAssertEqual(story.verdict, .better)
        XCTAssertEqual(story.detail, "20 secondes de mieux par km, en footing.")
        XCTAssertEqual([story.before?.value, story.after?.value], ["6:20 /km", "6:00 /km"])
    }

    func testPaceNeedsTenSecondsToChange() throws {
        XCTAssertEqual(try story(easyRuns([370, 370, 370, 361, 361, 361])).verdict, .steady)
        XCTAssertEqual(try story(easyRuns([370, 370, 370, 360, 360, 360])).verdict, .better)
        XCTAssertEqual(try story(easyRuns([360, 360, 360, 370, 370, 370])).verdict, .worse)
    }

    func testHeartRateChangesWhatPaceMeans() throws {
        let slower: [Double] = [360, 360, 360, 375, 375, 375]
        XCTAssertEqual(try story(easyRuns(slower, hearts: [150, 150, 150, 147, 147, 147])).verdict, .easier, "plus lent et cœur plus bas : plus facile")
        XCTAssertEqual(try story(easyRuns(slower, hearts: [150, 150, 150, 148, 148, 148])).verdict, .worse, "2 battements ne comptent pas")
        let harder = try story(easyRuns([375, 375, 375, 360, 360, 360], hearts: [145, 145, 145, 150, 150, 150]))
        XCTAssertTrue(harder.coach?.contains("ton cœur travaille plus") == true)
        XCTAssertEqual(harder.rows, [.init(title: "Cœur en footing", before: "145", after: "150 bpm")])
    }

    /// Douleur, fatigue ou repos conseillé : le coach ne pousse pas.
    func testQuietDayDoesNotPush() throws {
        XCTAssertEqual(try story(easyRuns([380, 380, 380, 360, 360, 360]), quiet: true).coach, "Écoute ton corps d'abord. La courbe peut attendre.")
    }

    func testThreeWeeksBreakStartsAgain() throws {
        var runs = [activity(1, minutes: 30, km: 5)]
        runs += [23, 25].map { activity($0, minutes: 30, km: 5) }
        let curve = try XCTUnwrap(SportCurve.make([], runs: runs).first)
        XCTAssertTrue(curve.isComeback)
        XCTAssertEqual(curve.points.count, 2, "22 jours sans courir : l'avant n'est plus comparé")
        XCTAssertEqual(CurveStory.make(curve, now: Self.day(25).addingTimeInterval(21 * 86_400)).verdict, .waiting)
    }

    func testMixedRunsNeverConclude() throws {
        let curve = try XCTUnwrap(SportCurve.make([], runs: (1...8).map { activity($0, minutes: 40 - Double($0), km: 5) }).first)
        XCTAssertEqual(curve.measure, .anyPace)
        let story = try story(curve)
        XCTAssertEqual(story.verdict, .plain)
        XCTAssertNil(story.coach)
    }

    func testRunsWithoutUsableDistanceGiveNoCurve() {
        XCTAssertTrue(SportCurve.make([], runs: [activity(1, minutes: 30), activity(2, minutes: 5, km: 0.5),
                                                activity(3, minutes: 60, km: 5, kind: "hiking")]).isEmpty)
    }

    /// Répétitions : la même séance seulement, 5 % et 5 au moins.
    func testRepsCompareTheSameSession() throws {
        let more = (0..<6).map { strength(1 + 3 * $0, reps: $0 < 3 ? [30, 30] : [33, 33]) } + [strength(2, reps: [5], title: "Renfo B")]
        let story = try story(SportCurve.make(more).first)
        XCTAssertEqual(story.verdict, .better)
        XCTAssertEqual(story.detail, "6 de plus par séance.")
        let same = (0..<6).map { strength(1 + 3 * $0, reps: $0 < 3 ? [30, 30] : [32, 32]) }
        XCTAssertEqual(try self.story(SportCurve.make(same).first).verdict, .steady)
    }

    /// Plus lourd avec moins de répétitions : un progrès, pas un recul.
    func testHeavierIsNotWorse() throws {
        let story = try story(SportCurve.make((0..<6).map { strength(1 + 3 * $0, reps: $0 < 3 ? [30, 30] : [20, 20], kg: $0 < 3 ? 10 : 14) }).first)
        XCTAssertEqual(story.verdict, .heavier)
        XCTAssertEqual(story.detail, "Squat : 10 kg → 14 kg.")
    }

    /// Moins de poids et plus de répétitions : jamais annoncé comme un progrès.
    func testLighterWithMoreRepsIsNotBetter() throws {
        let story = try story(SportCurve.make((0..<6).map { strength(1 + 3 * $0, reps: $0 < 3 ? [12, 12] : [20, 20], kg: $0 < 3 ? 20 : 10) }).first)
        XCTAssertEqual(story.verdict, .steady)
        XCTAssertFalse(story.coach?.contains("plus de travail") ?? true)
    }

    /// Plus vite sans mesure du cœur : pas de félicitation, un footing couru trop fort va plus vite aussi.
    func testFasterWithoutHeartRateStaysCareful() throws {
        XCTAssertEqual(try story(easyRuns([380, 380, 380, 360, 360, 360])).coach,
                       "Si tu peux encore parler en courant, c'est bon signe. Sinon, ralentis.")
    }

    func testStairsShowMinutesWithoutConclusion() throws {
        let done = (0..<7).map { SportCurve.Done(session: session("e\($0)", title: "Escaliers"), date: Self.day(1 + $0),
                                                 activity: activity(1 + $0, minutes: 30 + Double($0), kind: "stairClimbing")) }
        let curve = try XCTUnwrap(SportCurve.make(done).first)
        XCTAssertEqual(curve.sport, .stairs)
        XCTAssertEqual(try story(curve).verdict, .plain)
    }

    func testCurveKeepsTheLatestSessionsAndFlatValues() {
        let curve = SportCurve.make([], runs: (1...20).map { activity($0, minutes: 30, km: 5) }).first
        XCTAssertEqual(curve?.points.count, SportCurve.maxPoints)
        XCTAssertEqual(curve?.points.last?.date, Self.day(20))
        XCTAssertEqual(Set(curve?.heights ?? []), [0.5], "toutes pareilles : une ligne au milieu")
    }

    /// Un point ouvre la séance du plan qu'il montre.
    func testPointOpensItsSession() throws {
        let curve = try XCTUnwrap(easyRuns([372, 360]))
        guard case .session(let opened)? = curve.points[1].opens else { return XCTFail("rien à ouvrir") }
        XCTAssertEqual(opened.id, "r1")
    }

    // MARK: Cœur

    func testHeartCurveNeedsEnoughMeasures() {
        let interval = DateInterval(start: Self.day(1), duration: 600)
        func samples(_ n: Int) -> [HeartRateSample] {
            (0..<n).map { HeartRateSample(date: interval.start.addingTimeInterval(600 * Double($0) / Double(n)), bpm: 100 + Double($0)) }
        }
        XCTAssertNil(HeartCurve([], in: interval, points: 10))
        XCTAssertNil(HeartCurve(samples(3), in: interval, points: 10))
        let curve = HeartCurve(samples(100), in: interval, points: 10)
        XCTAssertEqual(curve?.heights.count, 10)
        XCTAssertEqual([curve?.heights.first, curve?.heights.last], [0, 1])
        XCTAssertNil(HeartCurve(samples(100), in: DateInterval(start: Self.day(1), duration: 0), points: 10))
    }

    /// Les chiffres sur la courbe : le vrai plus haut, des repères ronds, et le bon moment même avec un trou de mesures.
    func testHeartCurveSaysItsFigures() throws {
        let interval = DateInterval(start: Self.day(1), duration: 1800)
        // Une mesure toutes les 30 s ; rien entre 10 et 15 min ; un pic bref à 25 min.
        let samples = (0..<60).filter { !(20..<30).contains($0) }.map { i in
            HeartRateSample(date: interval.start.addingTimeInterval(Double(i) * 30), bpm: i == 50 ? 158 : i < 4 ? 92 : 140)
        }
        let curve = try XCTUnwrap(HeartCurve(samples, in: interval, points: 31))
        XCTAssertEqual(curve.beats(curve.peak), 158, "le pic n'est pas gommé par la moyenne")
        XCTAssertEqual(curve.peak, 25)
        XCTAssertEqual(curve.caption(curve.peak), "battements au plus haut, à 25 min")
        XCTAssertEqual(curve.caption(0), "battements au départ")
        XCTAssertEqual(curve.beats(12), 140, "pas de mesure : entre les voisines")
        XCTAssertEqual(curve.ticks, [100, 120, 140])
        XCTAssertEqual(curve.minutes, 30)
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
        XCTAssertEqual(ProgressText.streak(three, perfectWeek: false), "3 semaines actives")
        XCTAssertEqual(ProgressText.total(history, streak: three, perfectWeek: false), "12 séances depuis le début")
        XCTAssertEqual(ProgressText.streak(three, perfectWeek: true), "Semaine parfaite.")
        XCTAssertEqual(ProgressText.total(history, streak: three, perfectWeek: true), "3 semaines actives · 12 séances depuis le début")
    }

    func testFigureOfADoneSession() {
        XCTAssertEqual(DoneItem.figure(session: session("a"), activity: activity(1, minutes: 43, km: 7.2), log: nil)?.short, "7,2 km")
        XCTAssertEqual(DoneItem.figure(session: nil, activity: activity(1, minutes: 50, kind: "squash"), log: nil)?.short, "50 min")
        XCTAssertEqual(DoneItem.figure(session: session("r", .strength), activity: nil, log: log(sets: [10, 12]))?.value, "22")
        XCTAssertNil(DoneItem.figure(session: session("a"), activity: nil, log: nil), "notée à la main : pas de chiffre inventé")
    }
}
