// RunTestTests.swift — #168, lot 3 : séances test de course. Une règle = un test. Données fictives.

import XCTest
@testable import Coach

final class RunTestTests: XCTestCase {
    private let cal = Calendar.current
    private var monday: Date { cal.date(from: DateComponents(year: 2030, month: 3, day: 4))! }
    private var week: DateInterval { DateInterval(start: monday, duration: 7 * 86_400) }

    private func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: monday)! }

    private func step(_ sec: Double, _ purpose: String, zone: Int? = nil) -> RunStep {
        RunStep(purpose: purpose, goal: StepGoal(type: "time", value: sec, unit: "s"),
                alert: zone.map { StepAlert(type: "hrZone", zone: $0) })
    }

    private func intervals(_ id: String, _ offset: Int, title: String = "Intervalles longs", location: String? = nil,
                           note: String? = nil) -> PlannedSession {
        let warm = RunStep(purpose: nil, goal: StepGoal(type: "time", value: 15, unit: "min"), alert: StepAlert(type: "hrZone", zone: 2))
        return PlannedSession(id: id, date: Day.key(day(offset)), type: .run, title: title,
                              run: RunWorkout(location: location, warmup: warm, blocks: [RunBlock(iterations: 4, steps: [
                                  step(240, "work", zone: 4), step(120, "recovery")])], cooldown: nil),
                              coachNote: note)
    }

    private func easy(_ id: String, _ offset: Int) -> PlannedSession {
        PlannedSession(id: id, date: Day.key(day(offset)), type: .run, title: "Footing",
                       run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
                           RunStep(purpose: "work", goal: StepGoal(type: "time", value: 40, unit: "min"), alert: nil)])]))
    }

    private func pick(_ sessions: [PlannedSession], lastTest: Date? = nil, goals: [Date] = [], blocked: Bool = false,
                      firstDay: Int = 0, done: Set<String> = []) -> PlannedSession? {
        RunTest.pick(sessions: sessions, week: week, firstDay: day(firstDay), isDone: { done.contains($0) },
                     declined: [], lastTest: lastTest, goals: goals, blocked: blocked, cal: cal)
    }

    // MARK: Quand

    func testPremierTestSurLaPremiereSeanceDIntervalles() {
        let t = pick([easy("a", 0), intervals("q", 2), intervals("r", 4, title: "Tempo")])
        XCTAssertEqual(t?.id, "q")
        XCTAssertTrue(t?.isRunTest ?? false)
        XCTAssertEqual(t?.title, RunTest.title)
        XCTAssertEqual(t?.date, Day.key(day(2)), "même jour")
    }

    func testToutesLes4Semaines() {
        let sessions = [intervals("q", 2)]
        XCTAssertNil(pick(sessions, lastTest: day(-20)), "20 jours : trop tôt")
        XCTAssertEqual(pick(sessions, lastTest: day(-26))?.id, "q", "28 jours le jour de la séance")
    }

    func testPasDansLes10JoursAvantUnObjectif() {
        XCTAssertNil(pick([intervals("q", 2)], goals: [day(12)]))
        XCTAssertEqual(pick([intervals("q", 2)], goals: [day(13)])?.id, "q")
    }

    func testPasQuandLaSemaineEstBloquee() {
        XCTAssertNil(pick([intervals("q", 2)], blocked: true), "risque élevé, frein, semaine légère, récupération très basse")
    }

    func testPasSurUneSeanceDejaChangeeParUneAutreRegle() {
        XCTAssertNil(pick([intervals("q", 2, note: "Allégée par le coach (fatigue la veille)")]))
        XCTAssertEqual(pick([intervals("q", 2, note: IntervalPlanner.upNote)])?.id, "q", "les intervalles du coach, oui")
    }

    func testPasDeSecondTestLaMemeSemaine() {
        let already = RunTest.testVersion(intervals("q", 1))
        XCTAssertNil(pick([already, intervals("r", 4)]))
    }

    func testPasLeJourMemeQuandLaSemaineEstDecidee() {
        XCTAssertEqual(pick([intervals("q", 1), intervals("r", 4)], firstDay: 2)?.id, "r")
    }

    func testJamaisSurUnFootingNiUneSortieLongue() {
        XCTAssertNil(pick([easy("a", 1), easy("b", 3)]))
    }

    // MARK: Contenu

    func testContenuDuTest() {
        let t = RunTest.testVersion(intervals("q", 2, location: "outdoor"))
        XCTAssertEqual(t.run?.warmup?.goal.value, 15)
        XCTAssertEqual(t.run?.cooldown?.goal.value, 10)
        XCTAssertEqual(t.run?.blocks.first?.steps.first?.goal, StepGoal(type: "distance", value: 3000, unit: "m"))
        XCTAssertEqual(t.run?.location, "outdoor")
        XCTAssertEqual(t.role, .quality, "séance dure")
        XCTAssertGreaterThan(IntervalPlanner.hardMinutes(of: t), 0, "compte dans les 25 % durs")
    }

    func testUneAutreRegleEnFaitUneSeanceOrdinaire() {
        var t = RunTest.testVersion(intervals("q", 2))
        t.coachNote = "Allégée par le coach (douleur signalée)"
        XCTAssertFalse(t.isRunTest)
        let light = RunTest.testVersion(intervals("q", 2)).lightened(note: "Allégée par le coach (semaine très chargée)")
        XCTAssertNil(light.test)
        XCTAssertEqual(light.title, "Footing facile")
    }

    func testRecuperationEnBaisseReporteLeTest() {
        let t = RunTest.testVersion(intervals("q", 2))
        let v = Recovery.todayVersion(t, state: .low)
        XCTAssertEqual(v?.coachNote, RunTest.postponedNote)
        XCTAssertFalse(v?.isRunTest ?? true)
        XCTAssertNil(Recovery.todayVersion(t, state: .fresh), "jamais plus dur")
    }

    // MARK: Résultat

    /// Course à vitesse constante `speed` (m/s) pendant `seconds`, une mesure toutes les 10 s.
    private func samples(speed: Double, seconds: Int, from start: Date = Date(timeIntervalSince1970: 0))
        -> [(start: Date, end: Date, meters: Double)] {
        stride(from: 0, to: seconds, by: 10).map { t in
            (start: start.addingTimeInterval(Double(t)), end: start.addingTimeInterval(Double(t + 10)), meters: speed * 10)
        }
    }

    func testLes3KmLesPlusRapides() {
        // 15 min à 2,5 m/s, 3 km à 4 m/s (750 s), 10 min à 2,5 m/s.
        let start = Date(timeIntervalSince1970: 0)
        let warm = samples(speed: 2.5, seconds: 900, from: start)
        let fast = samples(speed: 4, seconds: 750, from: start.addingTimeInterval(900))
        let cool = samples(speed: 2.5, seconds: 600, from: start.addingTimeInterval(1650))
        let time = RunTest.fastestWindow(RunTest.points(warm + fast + cool))
        XCTAssertEqual(time ?? 0, 750, accuracy: 1)
    }

    func testCourseTropCourte() {
        XCTAssertNil(RunTest.fastestWindow(RunTest.points(samples(speed: 3, seconds: 900))), "2,7 km")
    }

    func testAllures() {
        let p = RunTest.paces(seconds: 798)  // 13:18 → 4:26 /km
        XCTAssertEqual(p.testPace, 266, accuracy: 0.1)
        XCTAssertEqual(p.threshold, 266 * 1.08, accuracy: 0.1)
        XCTAssertEqual(p.vmaKmh, 3000 / 798.0 * 3.6 / 0.95, accuracy: 0.01)
    }

    func testUnSeulTestMoinsBonNeFaitPasBaisserLesAllures() {
        let a = RunTestResult(date: "2030-01-01", seconds: 822, sessionId: "a")
        let b = RunTestResult(date: "2030-01-29", seconds: 798, sessionId: "b")
        let c = RunTestResult(date: "2030-02-26", seconds: 811, sessionId: "c")
        XCTAssertEqual(RunTest.reference([a, b, c])?.seconds, 798)
        let d = RunTestResult(date: "2030-03-26", seconds: 815, sessionId: "d")
        XCTAssertEqual(RunTest.reference([a, b, c, d])?.seconds, 811, "deux tests moins bons de suite : le meilleur des deux")
    }

    func testRecordEtTestMoinsBon() {
        let a = RunTestResult(date: "2030-01-01", seconds: 822, sessionId: "a")
        let b = RunTestResult(date: "2030-01-29", seconds: 798, sessionId: "b")
        XCTAssertEqual(RunTest.outcome(of: a, in: [a]), .first)
        XCTAssertEqual(RunTest.outcome(of: b, in: [a, b]), .record(24))
        let c = RunTestResult(date: "2030-02-26", seconds: 807, sessionId: "c")
        XCTAssertEqual(RunTest.outcome(of: c, in: [a, b, c]), .slower(9))
    }

    // MARK: Allures des intervalles

    func testAllureSurLesIntervallesLongsEtAuSeuil() {
        let p = RunTest.paces(seconds: 798)
        let long = RunTest.withPace(intervals("q", 2), paces: p)
        let work = long?.run?.blocks.first?.steps.first
        XCTAssertEqual(work?.alert?.type, "pace")
        XCTAssertEqual(work?.alert?.min, RunTest.label(266 * 1.02 - 5))
        XCTAssertEqual(work?.alert?.max, RunTest.label(266 * 1.02 + 5))
        XCTAssertNil(long?.run?.blocks.first?.steps.last?.alert, "récupération inchangée")
        XCTAssertEqual(long?.coachNote, IntervalPlanner.sameNote)
        XCTAssertEqual(long?.role, .quality, "toujours une séance dure")
        let tempo = RunTest.withPace(intervals("t", 2, title: "Tempo"), paces: p)
        XCTAssertEqual(tempo?.run?.blocks.first?.steps.first?.alert?.min, RunTest.label(266 * 1.08 - 5))
    }

    func testPasDAllureSurLesIntervallesCourtsNiSurTapis() {
        let p = RunTest.paces(seconds: 798)
        XCTAssertNil(RunTest.withPace(intervals("c", 2, title: "Intervalles courts"), paces: p))
        XCTAssertNil(RunTest.withPace(intervals("q", 2, location: "indoor"), paces: p))
        let once = RunTest.withPace(intervals("q", 2), paces: p)!
        XCTAssertNil(RunTest.withPace(once, paces: p), "déjà la bonne allure")
    }

    func testFormatDesAllures() {
        XCTAssertEqual(RunTest.label(271), "4:31")
        XCTAssertEqual(RunTest.timeLabel(798), "13:18")
        XCTAssertEqual(RunTest.label(299.6), "5:00")
    }
}
