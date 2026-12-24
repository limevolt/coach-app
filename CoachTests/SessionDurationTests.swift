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

    /// Renfo fictif d'environ 40 min (6 séries de 4 exercices).
    private var strength: PlannedSession {
        session(.strength, "Renfo jambes", strength: StrengthWorkout(exercises: [
            Exercise(name: "Squat", sets: 6, reps: 10, restSec: 90),
            Exercise(name: "Fentes alternées", sets: 6, reps: 12, restSec: 60),
            Exercise(name: "Gainage planche", sets: 6, durationSec: 45, restSec: 45),
            Exercise(name: "Pompes", sets: 6, reps: 12, restSec: 60)
        ]))
    }

    private var martial: PlannedSession {
        session(.circuit, "Martial cross au sac", circuit: CircuitWorkout(
            rounds: 5, workSec: 120, restSec: 20, roundRestSec: 20, prepareSec: 10,
            exercises: [Exercise(name: "Jab-cross au sac"), Exercise(name: "Burpees"),
                        Exercise(name: "Gainage planche"), Exercise(name: "Crochets au sac")]))
    }

    private var easyRun: PlannedSession {
        session(.run, "Footing facile 40 min", run: RunWorkout(
            location: nil, warmup: nil, blocks: [RunBlock(iterations: 1, steps: [step(2400, zone: 2)])], cooldown: nil))
    }

    private func adapt(_ s: PlannedSession, _ minutes: Int, knee: Bool = false) throws -> DurationAdaptation {
        try XCTUnwrap(SessionDuration.adapt(s, to: minutes, kneeSpared: knee))
    }

    private func adapt(_ s: PlannedSession, _ minutes: Int, _ context: DurationContext) throws -> DurationAdaptation {
        try XCTUnwrap(SessionDuration.adapt(s, to: minutes, context: context))
    }

    private func highZoneSeconds(_ s: PlannedSession) -> Double {
        var total = 0.0
        for b in s.run?.blocks ?? [] {
            for step in b.steps where (step.alert?.zone ?? 0) >= 3 {
                total += SessionDuration.stepSeconds(step) * Double(max(1, b.iterations))
            }
        }
        return total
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
        for s in [intervals, recovery, easyRun, stairs, strength, martial] {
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
        XCTAssertNil(block.steps.first?.alert, "effort court à la sensation : le cœur n'a pas le temps de monter")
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

    // Règle : 45 min = la séance prévue, mêmes efforts, échauffement et retour au calme du plan (sans alerte de
    // zone FC, #178) ; moins de répétitions seulement si elle ne tient pas.
    func testFortyFiveMinutesKeepsThePlannedEfforts() throws {
        let a = try adapt(intervals, 45)
        XCTAssertEqual(a.level, .normal)
        XCTAssertEqual(a.session.run?.warmup?.goal, intervals.run?.warmup?.goal)
        XCTAssertEqual(a.session.run?.cooldown?.goal, intervals.run?.cooldown?.goal)
        XCTAssertNil(a.session.run?.warmup?.alert)
        XCTAssertNil(a.session.run?.cooldown?.alert)
        let block = try XCTUnwrap(a.session.run?.blocks.first)
        XCTAssertEqual(block.steps.map { $0.goal.seconds }, [180, 120])
        XCTAssertEqual(block.iterations, 5, "avec 18 min d'échauffement et de retour au calme, 5 × 5 min tiennent")
        let short = try XCTUnwrap(try adapt(intervals, 30).session.run?.blocks.first)
        XCTAssertLessThan(short.iterations * 210, 6 * 300)
        // Séance prévue bien plus longue (63 min) : 45 min, c'est raccourcir, donc intense (décision du 12/12).
        var long = intervals
        long.run?.blocks[0].iterations = 9
        XCTAssertEqual(try adapt(long, 45).level, .intense)
    }

    // Règle : 60 min = plus de volume, jamais plus de temps en zone haute que la séance prévue (endurance zone 2).
    func testSixtyMinutesAddsVolumeNotIntensity() throws {
        for s in [intervals, stairs] {
            let a = try adapt(s, 60)
            XCTAssertEqual(a.level, .volume)
            let blocks = try XCTUnwrap(a.session.run?.blocks)
            XCTAssertEqual(blocks[0].iterations, s.run!.blocks[0].iterations, "pas de répétition en plus")
            XCTAssertLessThanOrEqual(highZoneSeconds(a.session), highZoneSeconds(s))
            XCTAssertFalse(blocks.dropFirst().flatMap(\.steps).contains { ($0.alert?.zone ?? 0) > 2 },
                           "ce qu'on ajoute après les répétitions reste en endurance")
        }
        // Tempo continu en zone 3 : pas allongé, complété en zone 2.
        let tempo = session(.run, "Tempo 25 min", run: RunWorkout(
            location: nil, warmup: nil, blocks: [RunBlock(iterations: 1, steps: [step(1500, zone: 3)])], cooldown: nil))
        XCTAssertEqual(highZoneSeconds(try adapt(tempo, 60).session), 1500)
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

    // Décision du 12/12/2026 : raccourcir rend toujours la séance plus dure que prévu, même un jour facile ;
    // un jour facile, 15 et 30 min = intense (pas explosif).
    func testShortEasyDayIsHarderThanPlanned() throws {
        for s in [recovery, easyRun] {
            for minutes in [15, 30] {
                let a = try adapt(s, minutes)
                XCTAssertEqual(a.level, .intense, "\(s.title) à \(minutes) min")
                XCTAssertNotNil(a.guardNote)
                XCTAssertTrue(a.session.run!.blocks.flatMap(\.steps).contains { ($0.alert?.zone ?? 0) >= 4 },
                              "plus dur que la zone 2 prévue")
            }
            XCTAssertEqual(try adapt(s, 60).level, .volume)
        }
        XCTAssertFalse(SessionDuration.isRecovery(intervals))
        XCTAssertFalse(SessionDuration.isRecovery(stairs))
    }

    // Semaine plus légère du plan (récupération, affûtage) : intense au plus, jamais explosif.
    func testLighterWeekIsNeverExplosive() throws {
        let a = try adapt(intervals, 15, DurationContext(lighterWeek: true))
        XCTAssertEqual(a.level, .intense)
        XCTAssertEqual(try adapt(intervals, 30, DurationContext(lighterWeek: true)).level, .intense)
    }

    // Garde-fou : séance allégée par le coach, repos, douleur ou fatigue = version calme, 45 min au plus.
    func testCoachGuardKeepsItCalm() throws {
        var lightened = intervals
        lightened.coachNote = "Allégée par le coach (fatigue la veille)"
        for minutes in SessionDuration.choices {
            let a = try adapt(lightened, minutes)
            XCTAssertEqual(a.level, .calm)
            XCTAssertNotNil(a.guardNote)
            XCTAssertFalse(a.session.run!.blocks.flatMap(\.steps).contains { ($0.alert?.zone ?? 0) > 2 })
            XCTAssertLessThanOrEqual(a.estimatedMinutes, SessionDuration.calmCapMinutes + 1)
        }
        let pain = DurationContext(calmReason: "Douleur notée ces derniers jours : la séance reste calme (45 min au plus).")
        let a = try adapt(intervals, 15, pain)
        XCTAssertEqual(a.level, .calm)
        XCTAssertEqual(a.guardNote, pain.calmReason)
        // Footing de récupération en version calme : zone 1.
        let rec = try adapt(recovery, 30, pain)
        XCTAssertEqual(rec.session.run?.blocks.first?.steps.first?.alert?.zone, 1)
        // Circuit calme : jamais plus de tours que prévu.
        XCTAssertLessThanOrEqual(try adapt(martial, 60, pain).session.circuit!.rounds, martial.circuit!.rounds)
    }

    // L'écran et la montre disent ce qui a été fait : titre et première ligne des consignes.
    func testAdaptedSessionSaysWhatChanged() throws {
        let a = try adapt(intervals, 15)
        XCTAssertEqual(a.session.title, "Course · 15 min explosif")
        XCTAssertTrue(a.session.notes?.hasPrefix("**Adaptée à 15 min : explosif.**") == true)
        XCTAssertEqual(try adapt(stairs, 30).session.title, "Escaliers · 30 min intense")
        XCTAssertEqual(try adapt(martial, 15).session.title, "Martial cross · 15 min explosif")
        XCTAssertEqual(try adapt(intervals, 60).session.title, "Fractionné 6 × 3 min · 60 min")
        XCTAssertTrue(try adapt(intervals, 15, knee: true).guardNote?.contains("Genou") == true)
    }

    // Règle : escaliers à 15 min = montées rapides et descente au calme.
    func testStairsShortIsFastClimbs() throws {
        let block = try XCTUnwrap(try adapt(stairs, 15).session.run?.blocks.first)
        XCTAssertEqual(block.steps.map { $0.goal.seconds }, [45, 45])
        XCTAssertNil(block.steps.first?.alert)
        XCTAssertEqual(block.iterations, 5)
    }

    // Règle : renfo à 15 min = tabata (20 s / 10 s) sur 2 exercices, dont un explosif (burpees si la séance
    // n'en a pas) ; à 30 min = circuit 40 s / 20 s.
    func testShortStrengthBecomesACircuit() throws {
        let short = try adapt(strength, 15)
        XCTAssertEqual(short.session.type, .circuit)
        XCTAssertNil(short.session.strength)
        let c = try XCTUnwrap(short.session.circuit)
        XCTAssertEqual([c.workSec, c.restSec], [20, 10])
        XCTAssertEqual(c.exercises.map(\.name), ["Squat", "Burpees"])
        let mid = try XCTUnwrap(try adapt(strength, 30).session.circuit)
        XCTAssertEqual([mid.workSec, mid.restSec], [40, 20])
        XCTAssertEqual(mid.exercises.count, 4)
    }

    // Règle : renfo à 45 et 60 min = une série de plus au plus, mêmes exercices.
    func testLongStrengthAddsSets() throws {
        for minutes in [45, 60] {
            let ex = try XCTUnwrap(try adapt(strength, minutes).session.strength?.exercises)
            XCTAssertEqual(ex.map(\.name), strength.strength!.exercises.map(\.name))
            XCTAssertTrue(ex.allSatisfy { ($0.sets ?? 0) <= 7 }, "\(ex.map(\.sets))")
        }
        XCTAssertEqual(try adapt(strength, 60).session.strength?.exercises.map(\.sets), [7, 7, 7, 7])
    }

    // Formats courts (tabata, 40 s / 20 s) : ni charge lourde, ni plus d'un exercice explosif.
    func testShortFormatsHaveOneExplosiveAndNoLoad() throws {
        let heavy = session(.strength, "Renfo complet", strength: StrengthWorkout(exercises: [
            Exercise(name: "Soulevé de terre", sets: 6, reps: 8, weightKg: 60, restSec: 120),
            Exercise(name: "Squat sauté", sets: 6, reps: 10, restSec: 60),
            Exercise(name: "Burpees", sets: 6, reps: 10, restSec: 60),
            Exercise(name: "Pompes", sets: 6, reps: 12, restSec: 60)
        ]))
        for minutes in [15, 30] {
            let c = try XCTUnwrap(try adapt(heavy, minutes).session.circuit)
            XCTAssertLessThanOrEqual(c.exercises.filter { SessionBuilder.isExplosive($0.name) }.count, 1, "\(minutes) min")
            XCTAssertFalse(c.exercises.contains { $0.weightKg != nil || $0.name == "Soulevé de terre" })
        }
    }

    // Escaliers : les montées à la distance ou « libres » changent seulement par répétitions, jamais en temps.
    func testStairsDistanceStepsKeepTheirGoal() throws {
        let climb = RunStep(purpose: "work", goal: StepGoal(type: "distance", value: 400, unit: "m"),
                            alert: StepAlert(type: "hrZone", zone: 4))
        let open = RunStep(purpose: "recovery", goal: StepGoal(type: "open", value: nil, unit: nil), alert: nil)
        let long = session(.run, "Escaliers 12 montées", run: RunWorkout(
            location: nil, warmup: step(600, zone: 2, nil),
            blocks: [RunBlock(iterations: 12, steps: [climb, open])], cooldown: step(300, zone: 1, nil)))
        let a = try adapt(long, 45)
        let block = try XCTUnwrap(a.session.run?.blocks.first)
        XCTAssertLessThan(block.iterations, 12)
        XCTAssertEqual(block.steps, [climb, open])
    }

    // Règle : martial cross à 15 min = sac de frappe d'abord, en format explosif.
    func testMartialShortStartsAtTheBag() throws {
        let c = try XCTUnwrap(try adapt(martial, 15).session.circuit)
        XCTAssertTrue(c.exercises.allSatisfy(Bodyweight.isBagExercise))
        XCTAssertEqual(c.workSec, 20)
    }

    // Règle : martial cross à 30 et 45 min = le circuit prévu avec moins de tours ; 60 min = plus de tours.
    func testMartialRoundsFollowDuration() throws {
        let thirty = try XCTUnwrap(try adapt(martial, 30).session.circuit)
        XCTAssertEqual(thirty.workSec, 120, "le circuit prévu, pas un circuit générique")
        XCTAssertEqual(thirty.exercises.map(\.name), martial.circuit!.exercises.map(\.name))
        XCTAssertLessThan(thirty.rounds, martial.circuit!.rounds)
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

    // Décision du 12/12/2026 : allonger n'est jamais plus dur. Un footing de 20 min mis à 30 min = volume.
    func testLongerIsNeverHarder() throws {
        let short = session(.run, "Footing facile 20 min", run: RunWorkout(
            location: nil, warmup: nil, blocks: [RunBlock(iterations: 1, steps: [step(1200, zone: 2)])], cooldown: nil))
        let a = try adapt(short, 30)
        XCTAssertEqual(a.level, .volume)
        XCTAssertFalse(a.session.run!.blocks.flatMap(\.steps).contains { ($0.alert?.zone ?? 0) > 2 })
        XCTAssertEqual(try adapt(short, 15).level, .intense)
    }

    // Toutes les notes du coach qui allègent ou raccourcissent donnent la version calme.
    func testEveryLighteningNoteKeepsItCalm() throws {
        for note in ["Allégée par le coach (fatigue la veille)", LoadPlanner.riskVolumeNote,
                     LoadPlanner.progressionDownNote, LoadPlanner.progressionRestartNote, LoadPlanner.longestRunNote,
                     Recovery.easierNote, Recovery.veryLowNote, IntervalPlanner.downNote] {
            var s = intervals
            s.coachNote = note
            XCTAssertEqual(try adapt(s, 15).level, .calm, note)
        }
        var moved = intervals
        moved.coachNote = "\(ReplacementPlanner.movedPrefix) (tennis mercredi)"
        XCTAssertEqual(try adapt(moved, 15).level, .explosive, "déplacée n'est pas allégée")
    }

    // Version calme : jamais plus longue ni avec plus de séries que la séance prévue.
    func testCalmIsNeverLongerThanPlanned() throws {
        var short = session(.run, "Footing 20 min", run: RunWorkout(
            location: nil, warmup: nil, blocks: [RunBlock(iterations: 1, steps: [step(1200, zone: 2)])], cooldown: nil))
        short.coachNote = "Allégée par le coach (douleur signalée)"
        let a = try adapt(short, 45)
        XCTAssertEqual(a.session.targetMinutes, 20)
        XCTAssertLessThanOrEqual(a.estimatedMinutes, 21)
        let pain = DurationContext(calmReason: "Douleur")
        let sets = try XCTUnwrap(try adapt(strength, 60, pain).session.strength?.exercises.map(\.sets))
        XCTAssertTrue(sets.allSatisfy { ($0 ?? 0) <= 6 }, "\(sets)")
    }

    // Circuit à 45 et 60 min : un tour de plus que prévu au plus.
    func testCircuitAddsAtMostOneRound() throws {
        var three = martial
        three.circuit?.rounds = 3
        XCTAssertLessThanOrEqual(try adapt(three, 60).session.circuit!.rounds, 4)
    }

    // Course allongée : pas plus de +10 % de la plus longue sortie des 30 derniers jours (#179).
    func testLongerRunIsCappedByRecentLongest() throws {
        let a = try adapt(easyRun, 60, DurationContext(longestRecentRunMinutes: 40))
        XCTAssertEqual(a.session.targetMinutes, 44)
        XCTAssertTrue(a.guardNote?.contains("10 %") == true)
        XCTAssertEqual(try adapt(easyRun, 60).session.targetMinutes, 60, "sans sortie récente connue : pas de plafond")
    }

    // Format court : au plus 8 min d'effort en explosif, 20 min en intense ; le reste en zone 2.
    func testShortFormatsCapHardWork() throws {
        let long = session(.run, "Sortie longue 90 min", run: RunWorkout(
            location: nil, warmup: nil, blocks: [RunBlock(iterations: 1, steps: [step(5400, zone: 2)])], cooldown: nil))
        let a = try adapt(long, 60)
        XCTAssertEqual(a.level, .intense)
        XCTAssertLessThanOrEqual(highZoneSeconds(a.session), SessionDuration.intenseWorkCap)
    }

    // Une nouvelle adaptation n'empile pas les lignes « Adaptée à … ».
    func testHeaderIsNotStacked() throws {
        let once = try adapt(intervals, 15).session
        let twice = try adapt(once, 30).session
        XCTAssertEqual(twice.notes?.components(separatedBy: "**Adaptée à").count, 2)
    }

    // Une séance changée par le coach après le choix d'une durée : la version de départ ne vaut plus.
    func testCoachChangeForgetsTheBase() throws {
        let applied = try adapt(intervals, 15).session
        var saved = DurationBase(base: intervals, applied: applied)
        var moved = applied
        moved.date = "2030-01-10"
        XCTAssertTrue(saved.matches(moved), "déplacée : même séance")
        saved.setEquipment("home")
        moved.equipment = "home"
        XCTAssertTrue(saved.matches(moved), "matériel changé : même séance")
        var lightened = applied
        lightened.coachNote = "Allégée par le coach (fatigue la veille)"
        XCTAssertFalse(saved.matches(lightened))
    }
}

@MainActor
final class SessionDurationStoreTests: XCTestCase {
    private func plan(_ sessions: [PlannedSession]) -> TrainingPlan {
        TrainingPlan(schemaVersion: 1, planId: "demo-duree", version: 1, title: "Plan de démo",
                     notes: nil, goals: nil, sessions: sessions)
    }

    private var intervals: PlannedSession {
        func step(_ sec: Double, zone: Int, _ purpose: String? = "work") -> RunStep {
            RunStep(purpose: purpose, goal: StepGoal(type: "time", value: sec, unit: "s"),
                    alert: StepAlert(type: "hrZone", zone: zone))
        }
        return PlannedSession(id: "s", date: "2030-01-08", time: nil, type: .run, title: "Fractionné 6 × 3 min",
                              notes: nil, run: RunWorkout(
                                location: nil, warmup: step(600, zone: 2, nil),
                                blocks: [RunBlock(iterations: 6, steps: [step(180, zone: 5), step(120, zone: 1, "recovery")])],
                                cooldown: step(480, zone: 1, nil)),
                              strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
    }

    // 15 puis 60 min = directement 60 min depuis la séance prévue ; « Revenir » rend la séance prévue.
    func testFifteenThenSixtyEqualsSixty() async throws {
        let isolated = try IsolatedStore(self)
        let store = isolated.store
        store.runSync = { _ in "ok" }
        store.runRemoveAll = {}
        try await store.apply(plan([intervals]))
        let direct = try XCTUnwrap(store.durationPreview(for: intervals, minutes: 60)).session

        await store.adaptDuration(slotId: "s", minutes: 15)
        XCTAssertEqual(store.plan?.sessions.first?.targetMinutes, 15)
        await store.adaptDuration(slotId: "s", minutes: 60)
        let after = try XCTUnwrap(store.plan?.sessions.first)
        XCTAssertEqual(after.run, direct.run)
        XCTAssertEqual(after.title, direct.title)

        // « Revenir » : la séance prévue, et la version de départ oubliée.
        await store.revert("s")
        XCTAssertEqual(store.plan?.sessions.first?.run, intervals.run)
        XCTAssertNil(store.plan?.sessions.first?.targetMinutes)
        XCTAssertNil(store.durationBases["s"])
    }

    // Séance raccourcie puis déplacée : une nouvelle durée repart toujours de la séance prévue.
    func testMovedSessionKeepsItsBase() async throws {
        let isolated = try IsolatedStore(self)
        let store = isolated.store
        store.runSync = { _ in "ok" }
        store.runRemoveAll = {}
        try await store.apply(plan([intervals]))
        await store.adaptDuration(slotId: "s", minutes: 15)
        await store.move("s", to: "2030-01-10")
        let moved = try XCTUnwrap(store.plan?.sessions.first)
        XCTAssertEqual(store.durationBase(for: moved).run, intervals.run)
        XCTAssertEqual(store.durationBase(for: moved).date, "2030-01-10")
    }
}
