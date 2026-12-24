// CircuitPlannerTests.swift — #188 : le martial cross progresse d'une séance à l'autre. Données fictives uniquement.

import XCTest
@testable import Coach

final class CircuitPlannerTests: XCTestCase {
    private func d(_ s: String) -> Date { StrictDate.date(s)! }

    /// Circuit au format du coach : ateliers de 2 min et abdos de 40 s, 20 s de repos.
    private func circuit(_ date: String, id: String? = nil, note: String? = nil) -> PlannedSession {
        let moves = [Exercise(name: "Shadow boxing", sets: 1, durationSec: 120, restSec: 20),
                     Exercise(name: "Gainage planche", sets: 1, durationSec: 40, restSec: 20)]
        var first = moves[0]
        first.perRound = [moves[0], Exercise(name: "Rameur", sets: 1, durationSec: 120, restSec: 20)]
        var s = PlannedSession(id: id ?? date, date: date, time: nil, type: .circuit, title: "Martial cross", notes: "Base.", run: nil,
                               strength: nil, circuit: CircuitWorkout(rounds: 2, workSec: 120, restSec: 20, roundRestSec: 20,
                                                                      prepareSec: 10, exercises: [first, moves[1]]),
                               equipment: nil, originalDate: nil, replaces: nil)
        s.coachNote = note
        return s
    }

    private func result(_ date: String, level: Int = 0, rpe: Int? = 7, done: Double? = nil, pain: Bool = false) -> CircuitResult {
        CircuitResult(date: d(date), level: level, rpe: rpe, doneFraction: done, anyPain: pain)
    }

    private func adjusted(_ sessions: [PlannedSession], _ history: [CircuitResult], noIncrease: Bool = false,
                          declined: Set<String> = [], now: String = "2030-01-14") -> [String: PlannedSession] {
        let monday = PlanWeeks.start(of: d(now))
        return CircuitPlanner.adjusted(sessions: sessions, history: history, noIncrease: noIncrease, isDone: { _ in false },
                                       declined: declined, week: DateInterval(start: monday, duration: 7 * 86_400),
                                       firstDay: d(now), untouchable: [], now: d(now))
    }

    func testRessentiRegleLeNiveau() {
        let now = d("2030-01-14")
        func level(_ r: CircuitResult) -> Int? { CircuitPlanner.next([r], noIncrease: false, now: now)?.level }
        XCTAssertEqual(level(result("2030-01-09", rpe: 8)), 1)
        XCTAssertEqual(level(result("2030-01-09", rpe: 9)), 0)
        XCTAssertEqual(level(result("2030-01-09", rpe: nil)), 0)
        XCTAssertEqual(level(result("2030-01-09", rpe: 10)), -1)
        XCTAssertEqual(level(result("2030-01-09", rpe: 5, done: 0.5)), -1)
        XCTAssertEqual(level(result("2030-01-09", rpe: 5, pain: true)), -1)
        XCTAssertEqual(level(result("2030-01-09", level: 2)), 3)
        XCTAssertEqual(level(result("2030-01-09", level: -2, rpe: 10)), -2)
        XCTAssertEqual(level(result("2029-12-20")), 0, "plus de 21 jours : pas de hausse")
        XCTAssertEqual(level(result("2029-11-20", level: 1)), 0, "plus de 42 jours : un cran de moins")
        XCTAssertEqual(level(result("2029-12-20", level: 2)), 0, "plus de 21 jours : pas au-dessus du plan")
        XCTAssertNil(CircuitPlanner.next([], noIncrease: false, now: now))
        XCTAssertEqual(CircuitPlanner.next([result("2030-01-09")], noIncrease: true, now: now)?.level, 0)
        XCTAssertEqual(CircuitPlanner.next([result("2030-01-09", level: 2)], noIncrease: true, now: now)?.level, 0, "frein : retour au plan")
    }

    func testMemeDureeMoinsDeRepos() throws {
        let plan = circuit("2030-01-16")
        let s = try XCTUnwrap(adjusted([plan], [result("2030-01-09")])["2030-01-16"])
        let c = try XCTUnwrap(s.circuit)
        XCTAssertEqual(c.restSec, 15)
        XCTAssertEqual(c.roundRestSec, 15)
        XCTAssertEqual(c.workSec, 125)
        XCTAssertEqual(c.exercises(round: 2).map(\.durationSec), [125, 45], "le contenu de chaque tour aussi")
        XCTAssertEqual(c.exercises(round: 1).map(\.durationSec), [120, 40], "tour 1 : mise en route")
        XCTAssertEqual(c.totalSeconds, try XCTUnwrap(plan.circuit).totalSeconds, accuracy: 20)
        XCTAssertEqual(s.coachNote, CircuitPlanner.upNote)
        XCTAssertTrue(try XCTUnwrap(s.notes).hasPrefix("Repos de 15 s au lieu de 20 s, et 5 s d'effort en plus"))
        XCTAssertEqual(CircuitPlanner.level(of: s), 1, "relu après la séance")
        XCTAssertNotNil(CircuitPlanner.result(s, date: d("2030-01-16"), log: nil))
    }

    func testPlusFacileApresUnCircuitTropDur() throws {
        let s = try XCTUnwrap(adjusted([circuit("2030-01-16")], [result("2030-01-09", rpe: 10)])["2030-01-16"])
        XCTAssertEqual(s.circuit?.restSec, 25)
        XCTAssertEqual(s.coachNote, CircuitPlanner.downNote)
    }

    /// Circuit du coach, 4 tours : cardio, renfo, sac.
    private func fullCircuit(_ date: String, rounds: Int = 4) -> PlannedSession {
        var s = circuit(date)
        s.circuit?.rounds = rounds
        s.circuit?.exercises = [Exercise(name: "Rameur", sets: 1, durationSec: 120, restSec: 20),
                                Exercise(name: "Pompes", sets: 1, durationSec: 120, restSec: 20),
                                Exercise(name: "Jab-cross au sac", sets: 1, durationSec: 120, restSec: 20)]
        return s
    }

    func testAccelerationsAuCardioEtAuSac() throws {
        let two = try XCTUnwrap(adjusted([fullCircuit("2030-01-16")], [result("2030-01-09", level: 1)])["2030-01-16"])
        let c = try XCTUnwrap(two.circuit)
        XCTAssertEqual(c.restSec, 15, "jamais moins de 15 s : il faut changer d'atelier")
        func surging(_ c: CircuitWorkout) -> [Int] {
            (1...c.rounds).map { r in c.exercises(round: r).filter { ($0.notes ?? "").contains(CircuitPlanner.surge) }.count }
        }
        XCTAssertEqual(surging(c), [0, 0, 2, 2])
        XCTAssertEqual(c.exercises(round: 4).map(\.durationSec), [125, 120, 125], "le renfo garde sa durée")
        XCTAssertEqual(CircuitPlanner.level(of: two), 2)
        let three = try XCTUnwrap(adjusted([fullCircuit("2030-01-16")], [result("2030-01-09", level: 2)])["2030-01-16"])
        XCTAssertEqual(surging(try XCTUnwrap(three.circuit)), [0, 2, 2, 2])
        XCTAssertEqual(CircuitPlanner.level(of: three), 3)
        XCTAssertEqual(three.coachNote, CircuitPlanner.upNote)
    }

    func testAuPlusHautCestLaConsigneQuiChange() throws {
        let s = try XCTUnwrap(adjusted([fullCircuit("2030-01-16")], [result("2030-01-09", level: 3)])["2030-01-16"])
        XCTAssertEqual(CircuitPlanner.level(of: s), 3)
        XCTAssertEqual(s.coachNote, CircuitPlanner.maxNote)
        XCTAssertTrue(try XCTUnwrap(s.notes).contains("vise plus de coups"))
        // Peu de tours : pas d'accélérations au tour 1, donc moins de crans.
        let short = try XCTUnwrap(adjusted([fullCircuit("2030-01-16", rounds: 1)], [result("2030-01-09", level: 1)])["2030-01-16"])
        XCTAssertEqual(CircuitPlanner.level(of: short), 1)
        XCTAssertEqual(short.coachNote, CircuitPlanner.maxNote)
    }

    func testSemaineLegereNeFaitPasPerdreLeNiveau() {
        let now = d("2030-01-28")
        func level(_ h: [CircuitResult]) -> Int? { CircuitPlanner.next(h, noIncrease: false, now: now)?.level }
        XCTAssertEqual(level([result("2030-01-16", level: 2), result("2030-01-23", level: 0)]), 2)
        XCTAssertEqual(level([result("2030-01-16", level: 2, rpe: 10), result("2030-01-23", level: 0)]), 1, "après un échec, on remonte cran par cran")
        XCTAssertEqual(level([result("2030-01-16", level: 2), result("2030-01-23", level: 0, rpe: 9)]), 0, "un circuit facile trouvé dur ne remonte pas")
        XCTAssertEqual(level([result("2029-12-20", level: 2), result("2030-01-23", level: 0)]), 1, "plus de 28 jours")
    }

    func testSemaineLegereGardeLeCircuitPlusFacile() throws {
        let week = [circuit("2030-01-08"), circuit("2030-01-10"), circuit("2030-01-16")]
        let s = try XCTUnwrap(adjusted(week, [result("2030-01-10", rpe: 10)])["2030-01-16"])
        XCTAssertEqual(s.circuit?.restSec, 25)
    }

    // #49 : cardio et sac enchaînés avec les abdos ; le renfo est en intervalles.
    func testAtelierEnIntervalles() throws {
        var plan = circuit("2030-01-16")
        plan.notes = SessionBuilder.martialNote
        plan.circuit = CircuitWorkout(rounds: 3, workSec: 120, restSec: 20, roundRestSec: 20, prepareSec: 10, exercises: [
            Exercise(name: "Tapis de course", durationSec: 120, restSec: 0), Exercise(name: "Crunch", durationSec: 40, restSec: 20),
            Exercise(name: "Squat", durationSec: 40, restSec: 20), Exercise(name: "Pompes", durationSec: 40, restSec: 20)])
        let planned = plan.circuit!
        func check(_ last: CircuitResult, _ work: [Int], _ rests: [Int]) throws {
            let s = try XCTUnwrap(adjusted([plan], [last])["2030-01-16"])
            let c = try XCTUnwrap(s.circuit), list = c.exercises(round: 3)
            XCTAssertEqual(list.map(\.durationSec), work)
            XCTAssertEqual(list.map { c.rest(after: $0) }, rests)
            XCTAssertLessThanOrEqual(c.totalSeconds, planned.totalSeconds)
            XCTAssertFalse(try XCTUnwrap(s.notes).contains("20 s de repos"))
        }
        try check(result("2030-01-09"), [120, 45, 45, 45], [0, 15, 15, 15])
        try check(result("2030-01-09", rpe: 10), [110, 35, 35, 35], [10, 25, 25, 25])
        let fast = try XCTUnwrap(adjusted([plan], [result("2030-01-09", level: 2)])["2030-01-16"]?.circuit)
        XCTAssertTrue(fast.exercises(round: 3)[0].notes?.hasPrefix(CircuitPlanner.surge) ?? false)
        XCTAssertNil(fast.exercises(round: 1)[0].notes)
    }

    // #49 : premier circuit au nouveau format, déjà plus dense : pas de niveau de plus en même temps.
    func testPremierCircuitAuNouveauFormat() {
        var plan = circuit("2030-01-16")
        plan.circuit?.exercises[0].restSec = 0
        plan.circuit?.exercises[0].perRound = nil
        var last = result("2030-01-09")
        last.chained = false
        XCTAssertTrue(adjusted([plan], [last]).isEmpty)
        last.level = 1
        XCTAssertEqual(adjusted([plan], [last])["2030-01-16"]?.coachNote, CircuitPlanner.sameNote)
        last.chained = true
        XCTAssertEqual(adjusted([plan], [last])["2030-01-16"]?.coachNote, CircuitPlanner.upNote)
    }

    // Repos propre d'un plan importé gardé (#49).
    func testReposPropreGarde() throws {
        var plan = circuit("2030-01-16")
        plan.circuit?.exercises[1].restSec = 60
        plan.circuit?.exercises.append(Exercise(name: "Squat", durationSec: 40))
        let c = try XCTUnwrap(adjusted([plan], [result("2030-01-09")])["2030-01-16"]?.circuit)
        XCTAssertEqual(c.rest(after: c.exercises(round: 2)[1]), 55)
    }

    func testAutreRegleRetireLesConsignes() throws {
        var plan = fullCircuit("2030-01-16")
        plan.notes = SessionBuilder.martialNote
        let s = try XCTUnwrap(adjusted([plan], [result("2030-01-09", level: 2)])["2030-01-16"])
        XCTAssertFalse(try XCTUnwrap(s.notes).contains("20 s de repos"), "pas deux repos différents")
        let light = s.lightened(note: "Allégée")
        XCTAssertEqual(light.notes, SessionBuilder.adjustedMartialNote)
        for r in 1...4 {
            XCTAssertFalse(light.circuit?.exercises(round: r).contains { ($0.notes ?? "").contains(CircuitPlanner.surge) } ?? true)
        }
    }

    // Un circuit réussi par semaine : on monte cran par cran jusqu'au dernier, sans jamais redescendre.
    func testHuitSemainesReussies() {
        var history: [CircuitResult] = []
        var levels: [Int] = []
        for w in 0..<8 {
            let day = d("2030-01-09").addingTimeInterval(Double(w) * 7 * 86_400)
            let next = CircuitPlanner.next(history, noIncrease: false, now: day)?.level ?? 0
            let level = w == 3 || w == 7 ? 0 : min(next, 3)   // semaines légères
            levels.append(level)
            history.append(CircuitResult(date: day, level: level, rpe: 7, doneFraction: nil, anyPain: false))
        }
        XCTAssertEqual(levels, [0, 1, 2, 0, 2, 3, 3, 0])
    }

    func testCeQueLeCoachNeToucheJamais() {
        let history = [result("2030-01-09")]
        XCTAssertTrue(adjusted([circuit("2030-01-16")], [result("2030-01-09", rpe: 9)]).isEmpty, "au niveau du plan : rien")
        XCTAssertTrue(adjusted([circuit("2030-01-16")], history, declined: ["2030-01-16"]).isEmpty)
        XCTAssertTrue(adjusted([circuit("2030-01-16", note: "Allégée")], history).isEmpty)
        XCTAssertTrue(adjusted([circuit("2030-01-23")], history).isEmpty, "semaine suivante")
        var course = circuit("2030-01-16")
        course.circuit = CircuitWorkout(rounds: 1, workSec: 3600, restSec: 0, roundRestSec: nil, prepareSec: 5,
                                        exercises: [Exercise(name: "Cours", sets: 1, durationSec: 3600)])
        XCTAssertNil(CircuitPlanner.level(of: course))
        XCTAssertTrue(adjusted([course], history).isEmpty, "cours collectif")
        // Semaine légère : deux circuits la semaine d'avant, un seul cette semaine.
        XCTAssertTrue(adjusted([circuit("2030-01-08"), circuit("2030-01-10"), circuit("2030-01-16")], history).isEmpty)
    }

    func testVersionAllegeeOuAdapteeNeDitRienDuNiveau() {
        let day = d("2030-01-09")
        XCTAssertNil(CircuitPlanner.result(circuit("2030-01-09", note: "Allégée par le coach"), date: day, log: nil))
        var adapted = circuit("2030-01-09")
        adapted.notes = SessionDuration.adaptedPrefix + "30 min : calme.**"
        XCTAssertNil(CircuitPlanner.result(adapted, date: day, log: nil))
        XCTAssertNotNil(CircuitPlanner.result(circuit("2030-01-09"), date: day, log: nil))
    }

    // Branché sur la décision de la semaine, avec les mêmes freins que les intervalles.
    func testDecisionDeLaSemaine() {
        let now = d("2030-01-14")
        func rest(_ brake: Bool) -> Int? {
            let decision = LoadPlanner.decide(items: [], sessions: [circuit("2030-01-16")], isDone: { _ in false }, brake: brake,
                                              circuits: [result("2030-01-09")], now: now)
            return (decision.changed["2030-01-16"] ?? circuit("2030-01-16")).circuit?.restSec
        }
        XCTAssertEqual(rest(false), 15)
        XCTAssertNotEqual(rest(true), 15)
    }

    /// Séance supprimée un jour « pas dispo » la semaine d'avant : la semaine légère qui suit reste reconnue.
    func testJourPasDispoNeCachePasLaSemaineLegere() {
        func run(_ date: String, _ minutes: Double) -> PlannedSession {
            PlannedSession(id: "r" + date, date: date, type: .run, title: "Footing", run: RunWorkout(blocks: [
                RunBlock(iterations: 1, steps: [RunStep(purpose: "work", goal: StepGoal(type: "time", value: minutes, unit: "min"), alert: nil)])]))
        }
        let sessions = [run("2030-01-08", 60), circuit("2030-01-10"), run("2030-01-15", 55), circuit("2030-01-17")]
        let week = DateInterval(start: PlanWeeks.start(of: d("2030-01-14")), duration: 7 * 86_400)
        func changed(_ dropped: [PlannedSession]) -> [String: PlannedSession] {
            CircuitPlanner.adjusted(sessions: sessions, history: [result("2030-01-10")], noIncrease: false, isDone: { _ in false },
                                    declined: [], week: week, firstDay: d("2030-01-14"), untouchable: [], dropped: dropped,
                                    now: d("2030-01-14"))
        }
        XCTAssertFalse(changed([]).isEmpty)
        XCTAssertTrue(changed([run("2030-01-13", 75)]).isEmpty)
        XCTAssertEqual(CircuitPlanner.counting([sessions[0]], in: sessions).count, 4, "revenue dans le plan : comptée une fois")
    }
}
