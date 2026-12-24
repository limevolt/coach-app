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
        XCTAssertEqual(level(result("2030-01-09", level: 2)), 2, "jamais plus de 2 crans au-dessus")
        XCTAssertEqual(level(result("2030-01-09", level: -2, rpe: 10)), -2)
        XCTAssertEqual(level(result("2029-12-20")), 0, "plus de 21 jours : pas de hausse")
        XCTAssertEqual(level(result("2029-11-20", level: 1)), 0, "plus de 42 jours : un cran de moins")
        XCTAssertNil(CircuitPlanner.next([], noIncrease: false, now: now))
        XCTAssertEqual(CircuitPlanner.next([result("2030-01-09")], noIncrease: true, now: now)?.level, 0)
    }

    func testMemeDureeMoinsDeRepos() throws {
        let plan = circuit("2030-01-16")
        let s = try XCTUnwrap(adjusted([plan], [result("2030-01-09")])["2030-01-16"])
        let c = try XCTUnwrap(s.circuit)
        XCTAssertEqual(c.restSec, 15)
        XCTAssertEqual(c.roundRestSec, 15)
        XCTAssertEqual(c.workSec, 125)
        XCTAssertEqual(c.exercises(round: 2).map(\.durationSec), [125, 45], "le contenu de chaque tour aussi")
        XCTAssertEqual(c.totalSeconds, try XCTUnwrap(plan.circuit).totalSeconds, accuracy: 5)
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

    func testAuPlusHautCestLaConsigneQuiChange() throws {
        let s = try XCTUnwrap(adjusted([circuit("2030-01-16")], [result("2030-01-09", level: 2)])["2030-01-16"])
        XCTAssertEqual(s.circuit?.restSec, 10)
        XCTAssertEqual(s.coachNote, CircuitPlanner.maxNote)
        XCTAssertTrue(try XCTUnwrap(s.notes).contains("vise plus de coups"))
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
}
