// SessionDurationTests.swift — « Adapter » : choisir la durée de la séance, intensité adaptée (#1).
// Une règle = un test. Données fictives uniquement.

import XCTest
@testable import Coach

final class SessionDurationTests: XCTestCase {
    // MARK: Séances fictives

    private func step(_ sec: Double, zone: Int, _ purpose: String? = "work") -> RunStep {
        RunStep(purpose: purpose, goal: StepGoal(type: "time", value: sec, unit: "s"),
                alert: StepAlert(type: "hrZone", zone: zone))
    }

    private func session(_ type: SessionType, _ title: String, run: RunWorkout? = nil,
                         strength: StrengthWorkout? = nil, circuit: CircuitWorkout? = nil) -> PlannedSession {
        PlannedSession(id: "s", date: "2030-01-08", time: nil, type: type, title: title, notes: nil,
                       run: run, strength: strength, circuit: circuit, equipment: nil, originalDate: nil, replaces: nil)
    }

    /// Fractionné fictif de 48 min : 10 min · 6 × (3 min · 2 min) · 8 min.
    private var intervals: PlannedSession {
        session(.run, "Fractionné 6 × 3 min", run: RunWorkout(
            location: nil, warmup: step(600, zone: 2, nil),
            blocks: [RunBlock(iterations: 6, steps: [step(180, zone: 5), step(120, zone: 1, "recovery")])],
            cooldown: step(480, zone: 1, nil)))
    }

    private var recovery: PlannedSession {
        session(.run, "Footing récupération 40 min", run: RunWorkout(
            location: nil, warmup: nil, blocks: [RunBlock(iterations: 1, steps: [step(2400, zone: 2)])], cooldown: nil))
    }

    private var stairs: PlannedSession {
        session(.run, "Escaliers 10 montées", run: RunWorkout(
            location: nil, warmup: step(600, zone: 2, nil),
            blocks: [RunBlock(iterations: 10, steps: [step(90, zone: 4), step(90, zone: 1, "recovery")])],
            cooldown: step(300, zone: 1, nil)))
    }

    private var strength: PlannedSession {
        session(.strength, "Renfo jambes", strength: StrengthWorkout(exercises: [
            Exercise(name: "Squat", sets: 3, reps: 10, restSec: 90),
            Exercise(name: "Fentes alternées", sets: 3, reps: 12, restSec: 60),
            Exercise(name: "Gainage planche", sets: 3, durationSec: 45, restSec: 45),
            Exercise(name: "Pompes", sets: 3, reps: 12, restSec: 60)
        ]))
    }

    private var martial: PlannedSession {
        session(.circuit, "Martial cross au sac", circuit: CircuitWorkout(
            rounds: 5, workSec: 120, restSec: 20, roundRestSec: 20, prepareSec: 10,
            exercises: [Exercise(name: "Jab-cross au sac"), Exercise(name: "Burpees"),
                        Exercise(name: "Gainage planche"), Exercise(name: "Crochets au sac")]))
    }

    private func adapt(_ s: PlannedSession, _ minutes: Int, knee: Bool = false) throws -> DurationAdaptation {
        try XCTUnwrap(SessionDuration.adapt(s, to: minutes, kneeSpared: knee))
    }

    // MARK: Règles

    // Règle : 15 = explosif, 30 = intense, 45 = normal, 60 = volume.
    func testLevelFollowsDuration() {
        XCTAssertEqual(SessionDuration.choices, [15, 30, 45, 60])
        XCTAssertEqual(SessionDuration.level(minutes: 15), .explosive)
        XCTAssertEqual(SessionDuration.level(minutes: 30), .intense)
        XCTAssertEqual(SessionDuration.level(minutes: 45), .normal)
        XCTAssertEqual(SessionDuration.level(minutes: 60), .volume)
    }

    // Règle : échauffement et retour au calme 4/3, 6/4, 8/5, 10/6 min.
    func testWarmupAndCooldownByDuration() {
        XCTAssertTrue(SessionDuration.frame(15) == (4, 3))
        XCTAssertTrue(SessionDuration.frame(30) == (6, 4))
        XCTAssertTrue(SessionDuration.frame(45) == (8, 5))
        XCTAssertTrue(SessionDuration.frame(60) == (10, 6))
    }

    // Règle : la durée estimée reste à ±10 % de la durée choisie, pour chaque type de séance.
    func testEveryDurationFitsForEveryKind() throws {
        for s in [intervals, recovery, stairs, strength, martial] {
            for minutes in SessionDuration.choices {
                let a = try adapt(s, minutes)
                XCTAssertEqual(a.session.targetMinutes, minutes)
                XCTAssertLessThanOrEqual(abs(Double(a.estimatedMinutes - minutes)), Double(minutes) * 0.1 + 0.5,
                                         "\(s.title) à \(minutes) min : \(a.estimatedMinutes) min estimées")
            }
        }
    }

    // Règle : 15 min de course = 8 × (30 s zone 5 · 30 s trot), pas la séance longue coupée.
    func testFifteenMinutesRunIsExplosive() throws {
        let a = try adapt(intervals, 15)
        XCTAssertEqual(a.level, .explosive)
        let block = try XCTUnwrap(a.session.run?.blocks.first)
        XCTAssertEqual(block.iterations, 8)
        XCTAssertEqual(block.steps.first?.goal.seconds, 30)
        XCTAssertEqual(block.steps.first?.alert?.zone, 5)
        XCTAssertEqual(a.session.run?.warmup?.goal.seconds, 240)
        XCTAssertEqual(a.session.run?.cooldown?.goal.seconds, 180)
    }

    // Règle : 30 min de course = 5 × (2 min zone 4 · 1 min 30 trot).
    func testThirtyMinutesRunIsIntense() throws {
        let block = try XCTUnwrap(try adapt(intervals, 30).session.run?.blocks.first)
        XCTAssertEqual(block.iterations, 5)
        XCTAssertEqual(block.steps.map { $0.goal.seconds }, [120, 90])
        XCTAssertEqual(block.steps.first?.alert?.zone, 4)
    }

    // Règle : 45 min = la séance prévue, mêmes efforts ; moins de répétitions seulement si elle ne tient pas.
    func testFortyFiveMinutesKeepsThePlannedEfforts() throws {
        let a = try adapt(intervals, 45)
        XCTAssertEqual(a.level, .normal)
        let block = try XCTUnwrap(a.session.run?.blocks.first)
        XCTAssertEqual(block.steps.map { $0.goal.seconds }, [180, 120])
        XCTAssertEqual(block.iterations, 6, "6 × 5 min tiennent dans 45 min")
        let short = try XCTUnwrap(try adapt(intervals, 30).session.run?.blocks.first)
        XCTAssertLessThan(short.iterations * 210, 6 * 300)
        // Trop long pour 45 min : une répétition de moins jusqu'à tenir.
        var long = intervals
        long.run?.blocks[0].iterations = 9
        let fitted = try XCTUnwrap(try adapt(long, 45).session.run?.blocks.first)
        XCTAssertLessThan(fitted.iterations, 9)
        XCTAssertEqual(fitted.steps.map { $0.goal.seconds }, [180, 120])
    }

    // Règle : 60 min = plus de volume à allure modérée (répétitions en plus, puis endurance zone 2).
    func testSixtyMinutesAddsVolumeNotIntensity() throws {
        let a = try adapt(intervals, 60)
        XCTAssertEqual(a.level, .volume)
        let blocks = try XCTUnwrap(a.session.run?.blocks)
        XCTAssertGreaterThanOrEqual(blocks[0].iterations, 6)
        XCTAssertLessThanOrEqual(blocks[0].iterations, 8, "2 répétitions de plus au plus")
        XCTAssertFalse(blocks.dropFirst().flatMap(\.steps).contains { ($0.alert?.zone ?? 0) > 2 },
                       "ce qu'on ajoute après les répétitions reste en endurance")
    }

    // Garde-fou : genou à ménager = pas de sprint (zone 5) dans la version courte.
    func testKneeSparedHasNoSprint() throws {
        let a = try adapt(intervals, 15, knee: true)
        XCTAssertTrue(a.noImpact)
        XCTAssertFalse(a.session.run!.blocks.flatMap(\.steps).contains { ($0.alert?.zone ?? 0) >= 5 })
        XCTAssertEqual(a.session.run?.blocks.first?.iterations, 6)
    }

    // Garde-fou : genou à ménager = ni saut ni fente dans un circuit court.
    func testKneeSparedCircuitHasNoJump() throws {
        for s in [martial, strength] {
            let a = try adapt(s, 15, knee: true)
            let names = a.session.circuit!.exercises.map(\.name)
            XCTAssertFalse(names.contains { SessionBuilder.isKneeLoading($0) }, "\(names)")
        }
    }

    // Garde-fou : une séance de récupération reste calme, même à 15 min.
    func testRecoveryStaysCalm() throws {
        let a = try adapt(recovery, 15)
        XCTAssertEqual(a.level, .calm)
        XCTAssertFalse(a.session.run!.blocks.flatMap(\.steps).contains { ($0.alert?.zone ?? 0) > 2 })
        XCTAssertEqual(try adapt(recovery, 60).level, .volume)
        XCTAssertFalse(SessionDuration.isRecovery(intervals))
        XCTAssertFalse(SessionDuration.isRecovery(stairs))
    }

    // Règle : escaliers à 15 min = montées rapides et descente au calme.
    func testStairsShortIsFastClimbs() throws {
        let block = try XCTUnwrap(try adapt(stairs, 15).session.run?.blocks.first)
        XCTAssertEqual(block.steps.map { $0.goal.seconds }, [45, 45])
        XCTAssertEqual(block.steps.first?.alert?.zone, 5)
        XCTAssertEqual(block.iterations, 5)
    }

    // Règle : renfo à 15 min = tabata (20 s / 10 s) sur 2 exercices ; à 30 min = circuit 40 s / 20 s.
    func testShortStrengthBecomesACircuit() throws {
        let short = try adapt(strength, 15)
        XCTAssertEqual(short.session.type, .circuit)
        XCTAssertNil(short.session.strength)
        let c = try XCTUnwrap(short.session.circuit)
        XCTAssertEqual([c.workSec, c.restSec], [20, 10])
        XCTAssertEqual(c.exercises.count, 2)
        let mid = try XCTUnwrap(try adapt(strength, 30).session.circuit)
        XCTAssertEqual([mid.workSec, mid.restSec], [40, 20])
        XCTAssertEqual(mid.exercises.count, 4)
    }

    // Règle : renfo à 60 min = plus de séries (6 au plus), mêmes exercices.
    func testLongStrengthAddsSets() throws {
        let a = try adapt(strength, 60)
        let ex = try XCTUnwrap(a.session.strength?.exercises)
        XCTAssertEqual(ex.map(\.name), strength.strength!.exercises.map(\.name))
        XCTAssertTrue(ex.allSatisfy { ($0.sets ?? 0) >= 4 && ($0.sets ?? 0) <= 6 }, "\(ex.map(\.sets))")
    }

    // Règle : martial cross à 15 min = sac de frappe d'abord, en format explosif.
    func testMartialShortStartsAtTheBag() throws {
        let c = try XCTUnwrap(try adapt(martial, 15).session.circuit)
        XCTAssertTrue(c.exercises.allSatisfy(Bodyweight.isBagExercise))
        XCTAssertEqual(c.workSec, 20)
    }

    // Règle : martial cross à 30 et 45 min = le circuit prévu avec moins de tours ; 60 min = plus de tours.
    func testMartialRoundsFollowDuration() throws {
        XCTAssertEqual(try adapt(martial, 45).session.circuit?.workSec, 120)
        XCTAssertLessThan(try adapt(martial, 45).session.circuit!.rounds, try adapt(martial, 60).session.circuit!.rounds)
    }

    // Un cours collectif garde la durée du cours.
    func testGroupClassCannotBeAdapted() {
        let groupClass = session(.circuit, "Martial cross (cours)", circuit: CircuitWorkout(
            rounds: 1, workSec: 3600, restSec: 0, roundRestSec: nil, prepareSec: 5,
            exercises: [Exercise(name: "Cours de martial cross", sets: 1, durationSec: 3600, restSec: 0)]))
        XCTAssertFalse(SessionDuration.canAdapt(groupClass))
        XCTAssertNil(SessionDuration.adapt(groupClass, to: 15, kneeSpared: false))
        XCTAssertTrue(SessionDuration.canAdapt(martial))
    }

    // La durée prévue présélectionne le choix le plus proche (48 min → 45).
    func testNearestChoice() {
        XCTAssertEqual(SessionDuration.nearestChoice(48), 45)
        XCTAssertEqual(SessionDuration.nearestChoice(20), 15)
        XCTAssertEqual(SessionDuration.nearestChoice(90), 60)
    }

    // Une nouvelle durée repart de la séance prévue, pas de la version déjà raccourcie.
    func testDurationIsAlwaysComputedFromTheBase() throws {
        let short = try adapt(intervals, 15).session
        let fromShort = try adapt(short, 60)
        let fromBase = try adapt(intervals, 60)
        XCTAssertNotEqual(fromShort.session.run, fromBase.session.run,
                          "repartir de la version courte perdrait la séance prévue : PlanStore garde la version de départ")
    }
}
