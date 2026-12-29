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

    // Test attendu depuis plus de 5 semaines : il passe avant les escaliers en continu et les notes sans gravité.
    func testEnRetardIlPasseDevant() {
        let soft = [intervals("q", 2, note: LoadPlanner.softNote)], hurt = [intervals("q", 2, note: "Allégée par le coach (fatigue la veille)")]
        func late(_ s: [PlannedSession], blocked: Bool = false) -> PlannedSession? {
            RunTest.pick(sessions: s, week: week, firstDay: day(0), isDone: { _ in false }, declined: [], lastTest: nil,
                         goals: [], blocked: blocked, overdue: true, cal: cal)
        }
        XCTAssertNil(pick(soft))
        XCTAssertEqual(late(soft)?.id, "q")
        XCTAssertNil(late(hurt), "une fatigue ou une douleur reste prioritaire")
        XCTAssertNil(late([intervals("q", 2)], blocked: true))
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
        // Efforts de 4 min : allure du 3 km + 3 %, ± 3 % (au moins 8 s/km).
        let target = 266 * 1.03
        XCTAssertEqual(work?.alert?.type, "pace")
        XCTAssertEqual(work?.alert?.min, RunTest.label(target - target * 0.03))
        XCTAssertEqual(work?.alert?.max, RunTest.label(target + target * 0.03))
        XCTAssertNil(long?.run?.blocks.first?.steps.last?.alert, "récupération inchangée")
        XCTAssertEqual(long?.coachNote, RunTest.paceNote)
        XCTAssertTrue(long?.notes?.contains(RunTest.hillAdvice) ?? false)
        XCTAssertEqual(long?.role, .quality, "toujours une séance dure")
        XCTAssertTrue(Recovery.isEligible(long!, harder: true), "garde le droit au cran plus dur (bien récupéré)")
        let tempo = RunTest.withPace(intervals("t", 2, title: "Tempo"), paces: p)
        let t = 266 * 1.08
        XCTAssertEqual(tempo?.run?.blocks.first?.steps.first?.alert?.min, RunTest.label(t - t * 0.03))
        let note = RunTest.withPace(intervals("u", 2, note: IntervalPlanner.upNote), paces: p)
        XCTAssertEqual(note?.coachNote, IntervalPlanner.upNote, "la note des intervalles reste")
    }

    func testAllureDesEffortsCourtsEtToleranceMinimale() {
        let p = RunTest.paces(seconds: 720)  // 4:00 /km
        XCTAssertEqual(RunTest.target(.long, seconds: 120, paces: p), 240, "2 min : allure du 3 km")
        XCTAssertEqual(RunTest.target(.long, seconds: 300, paces: p) ?? 0, 240 * 1.03, accuracy: 0.01)
        XCTAssertNil(RunTest.target(.threshold, seconds: 600, paces: p), "seuil de 10 min : zone cardiaque")
        XCTAssertEqual(RunTest.tolerance(240), 8, "au moins 8 s/km")
        XCTAssertEqual(RunTest.tolerance(390), 11.7, accuracy: 0.01, "6:30 : ± 3 %")
    }

    func testPasDAllureSurLesIntervallesCourtsNiSurTapis() {
        let p = RunTest.paces(seconds: 798)
        XCTAssertNil(RunTest.withPace(intervals("c", 2, title: "Intervalles courts"), paces: p))
        XCTAssertNil(RunTest.withPace(intervals("q", 2, location: "indoor"), paces: p))
        let once = RunTest.withPace(intervals("q", 2), paces: p)!
        XCTAssertNil(RunTest.withPace(once, paces: p), "déjà la bonne allure")
    }

    // MARK: Garde-fous (relecture coach)

    func testLeTestDeNiveauDeLaSemaine1Compte() {
        let level = PlannedSession(id: "l", date: Day.key(day(1)), type: .run, title: RunTest.levelTitle,
                                   run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
                                       RunStep(purpose: "work", goal: StepGoal(type: "time", value: 6, unit: "min"), alert: nil)])]))
        XCTAssertTrue(level.isAnyTest)
        XCTAssertNil(pick([level, intervals("q", 3)]), "jamais deux tests la même semaine")
    }

    func testSeanceCourteEchauffementRaccourci() {
        let t = RunTest.testVersion(intervals("q", 2), sessionMinutes: 30)
        XCTAssertEqual(t.run?.warmup?.goal.value, 10)
        XCTAssertEqual(t.run?.cooldown?.goal.value, 5)
        XCTAssertEqual(RunTest.testVersion(intervals("q", 2), sessionMinutes: 45).run?.warmup?.goal.value, 15)
    }

    func testAlluresOublieesApresUnePause() {
        let now = day(0)
        let r = RunTestResult(date: Day.key(day(-50)), seconds: 798, sessionId: "a")
        let regular = stride(from: -49, through: -1, by: 3).map { day($0) }
        XCTAssertNotNil(RunTest.currentReference([r], runDays: regular, now: now))
        XCTAssertNil(RunTest.currentReference([r], runDays: [day(-45)], now: now), "pause de 45 jours")
        let old = RunTestResult(date: Day.key(day(-90)), seconds: 798, sessionId: "b")
        XCTAssertNil(RunTest.currentReference([old], runDays: stride(from: -89, through: -1, by: 3).map { day($0) }, now: now),
                     "test de plus de 84 jours")
    }

    func testTempsBienPlusRapideAConfirmer() {
        let a = RunTestResult(date: "2030-01-01", seconds: 822, sessionId: "a")
        XCTAssertTrue(RunTest.needsConfirmation(700, before: [a]), "−15 %")
        XCTAssertFalse(RunTest.needsConfirmation(798, before: [a]), "−3 %")
        XCTAssertFalse(RunTest.needsConfirmation(700, before: []), "premier test")
        let b = RunTestResult(date: "2030-01-29", seconds: 700, sessionId: "b", confirmed: false)
        XCTAssertEqual(RunTest.reference([a, b])?.seconds, 822, "pas confirmé : ne compte pas")
    }

    func testUnTestDeplaceResteUnTest() {
        var t = RunTest.testVersion(intervals("q", 2))
        t.coachNote = ReplacementPlanner.movedPrefix + " (squash le même jour)"
        XCTAssertTrue(t.isRunTest, "refait un autre jour : toujours un test")
        XCTAssertEqual(t.role, .quality)
    }

    func testFootingAvecAllureResteFacile() {
        let footing = PlannedSession(id: "f", date: Day.key(day(1)), type: .run, title: "Footing",
                                     run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
                                         RunStep(purpose: "work", goal: StepGoal(type: "time", value: 40, unit: "min"),
                                                 alert: StepAlert(type: "pace", zone: nil, min: "6:00", max: "6:30"))])]))
        XCTAssertEqual(footing.role, .easyRun, "plan importé avec une allure cible : pas une séance dure")
        XCTAssertEqual(IntervalPlanner.hardMinutes(of: footing), 0)
    }

    func testFormatDesAllures() {
        XCTAssertEqual(RunTest.label(271), "4:31")
        XCTAssertEqual(RunTest.timeLabel(798), "13:18")
        XCTAssertEqual(RunTest.label(299.6), "5:00")
    }

    // MARK: Banc d'essai (#165)

    func testVersionCourteQuandLaPlusLongueCourseEstCourte() throws {
        func minutes(longest: Double?) throws -> Double {
            let test = try XCTUnwrap(RunTest.pick(sessions: [intervals("q", 2)], week: week, firstDay: day(0), isDone: { _ in false },
                                                  declined: [], lastTest: nil, goals: [], blocked: false, longestRun: { _ in longest }))
            XCTAssertTrue(test.isRunTest)
            return LoadPlanner.minutes(of: test)
        }
        let full = try minutes(longest: nil)
        XCTAssertEqual(try minutes(longest: 60), full)
        XCTAssertLessThan(try minutes(longest: 30), full, "plus de 10 % au-dessus de la plus longue course : version courte")
    }

    func testTestRemisApresUnSportResteUnTest() throws {
        let test = try XCTUnwrap(pick([intervals("q", 2)]))
        var light = test
        light.test = nil
        light.coachNote = "Allégée par le coach (squash la veille)"
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Démo", sessions: [light])
        var adaptation = ActivityChoices.Adaptation()
        adaptation.originals = [test]
        adaptation.lightNotes["q"] = light.coachNote
        let restored = ReplacementPlanner.undo(adaptation, in: plan, isDone: { _ in false })
        XCTAssertEqual(restored.sessions.first?.isRunTest, true)
    }
}
