// EasyRunWarmupTests.swift — #178 : courses faciles avec 10 min d'échauffement sans alerte de zone FC (5 min sous
// 25 min), bloc principal avec son alerte, 5 min de retour au calme sans alerte, durée totale inchangée ;
// plus d'alerte pendant l'échauffement des séances de qualité. Une règle = un test. Données fictives uniquement.

import XCTest
import WorkoutKit
@testable import Coach

final class EasyRunWarmupTests: XCTestCase {
    private let easyKinds: [SessionKind] = [.easyRun, .longRunEasy, .recoveryRun, .longRunProgressive, .trailRun]
    private let qualityKinds: [SessionKind] = [.tempo, .longIntervals, .shortIntervals, .hillsOrStairs, .stairsEndurance]

    private func builder(phase: TrainingPhase = .development) -> SessionBuilder {
        var profile = AthleteProfile()
        profile.staircases = [Staircase(id: "s1", name: "Escalier fictif", steps: 120, climbSec: nil)]
        let settings = PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive", objective: .fitness,
                                    modules: [ModuleChoice(module: .run, variants: [.urban, .stairs])], principal: .run,
                                    trainingDays: [2, 4, 7], sessionMinutes: 45, gymDays: [], startLevel: .health,
                                    startDate: "2030-01-07")
        return SessionBuilder(settings: settings, profile: profile,
                              week: PlanWeek(index: 2, monday: Date(timeIntervalSince1970: 0), phase: phase, isDeload: false))
    }

    private func minutes(_ s: RunStep?) -> Double? { s?.goal.seconds.map { $0 / 60 } }

    private func total(_ run: RunWorkout) -> Double {
        let frame = [run.warmup, run.cooldown].compactMap { minutes($0) }.reduce(0, +)
        return frame + run.blocks.flatMap(\.steps).compactMap { minutes($0) }.reduce(0, +)
    }

    // Footing de 45 min : 10 min sans alerte, 30 min en zone 2 avec alerte, 5 min sans alerte.
    func testFootingEchauffementDixMinutesSansAlertePuisZoneDeux() {
        let run = builder().runWorkout(.easyRun, minutes: 45).0
        XCTAssertEqual(minutes(run.warmup), 10)
        XCTAssertNil(run.warmup?.alert, "pas d'alerte FC pendant l'échauffement")
        XCTAssertEqual(run.blocks.count, 1)
        XCTAssertEqual(minutes(run.blocks[0].steps.first), 30)
        XCTAssertEqual(run.blocks[0].steps.first?.alert?.zone, 2, "alerte de zone 2 sur le bloc principal")
        XCTAssertEqual(minutes(run.cooldown), 5)
        XCTAssertNil(run.cooldown?.alert)
    }

    // Les cinq courses faciles : même cadre, sans alerte, durée totale inchangée, alerte gardée sur le bloc principal.
    func testToutesLesCoursesFacilesEncadreesSansAllongerLaSeance() {
        for kind in easyKinds {
            for m in [30, 45, 60, 90] {
                let run = builder().runWorkout(kind, minutes: m).0
                XCTAssertEqual(minutes(run.warmup), 10, "\(kind) \(m) min")
                XCTAssertNil(run.warmup?.alert, "\(kind)")
                XCTAssertEqual(minutes(run.cooldown), 5, "\(kind)")
                XCTAssertNil(run.cooldown?.alert, "\(kind)")
                XCTAssertEqual(total(run), Double(m), "\(kind) : durée totale inchangée")
                XCTAssertTrue(run.blocks.flatMap(\.steps).allSatisfy { $0.alert?.type == "hrZone" }, "\(kind)")
            }
        }
    }

    // Les zones du bloc principal ne changent pas : récupération en zone 1, trail en zone 3.
    func testZoneDuBlocPrincipalGardee() {
        XCTAssertEqual(builder().runWorkout(.recoveryRun, minutes: 30).0.blocks[0].steps[0].alert?.zone, 1)
        XCTAssertEqual(builder().runWorkout(.trailRun, minutes: 60).0.blocks[0].steps[0].alert?.zone, 3)
        XCTAssertEqual(builder().runWorkout(.longRunEasy, minutes: 90).0.blocks[0].steps[0].alert?.zone, 2)
    }

    // Moins de 25 min : échauffement de 5 min (décision du 13/12/2026), retour au calme de 5 min.
    func testSeanceCourteEchauffementCinqMinutes() {
        let run = builder().runWorkout(.recoveryRun, minutes: 20).0
        XCTAssertEqual(minutes(run.warmup), 5)
        XCTAssertNil(run.warmup?.alert)
        XCTAssertEqual(minutes(run.blocks[0].steps[0]), 10)
        XCTAssertEqual(minutes(run.cooldown), 5)
        XCTAssertEqual(total(run), 20)
        XCTAssertEqual(minutes(builder().runWorkout(.easyRun, minutes: 25).0.warmup), 10, "25 min : 10 min d'échauffement")
    }

    // Moins de 15 min (valeur prudente) : pas de retour au calme, au moins 5 min de bloc principal.
    func testTresCourteSansRetourAuCalme() {
        let run = builder().runWorkout(.easyRun, minutes: 12).0
        XCTAssertEqual(minutes(run.warmup), 5)
        XCTAssertNil(run.cooldown)
        XCTAssertEqual(minutes(run.blocks[0].steps[0]), 7)
        let tiny = builder().runWorkout(.easyRun, minutes: 8).0
        XCTAssertNil(tiny.warmup)
        XCTAssertEqual(minutes(tiny.blocks[0].steps[0]), 8)
    }

    // Sortie progressive : la fin à allure objectif est prise sur le bloc principal (un tiers au plus, 20 min au plus).
    func testSortieProgressiveFinSurLeBlocPrincipal() {
        let run = builder().runWorkout(.longRunProgressive, minutes: 75).0
        let steps = run.blocks[0].steps
        XCTAssertEqual(steps.map { minutes($0) }, [40, 20])
        XCTAssertEqual(steps.map { $0.alert?.zone }, [2, 4])
        let short = builder().runWorkout(.longRunProgressive, minutes: 45).0.blocks[0].steps
        XCTAssertEqual(short.map { minutes($0) }, [20, 10], "45 min : 30 min de bloc principal → 10 min de fin")
        let veryShort = builder().runWorkout(.longRunProgressive, minutes: 20).0.blocks[0].steps
        XCTAssertEqual(veryShort.count, 1, "jamais d'étape de 0 min")
    }

    // Séances de qualité : échauffement gardé, sans alerte de zone.
    func testQualiteEchauffementSansAlerte() {
        for kind in qualityKinds {
            for phase in [TrainingPhase.base, .development] {
                let run = builder(phase: phase).runWorkout(kind, minutes: 45).0
                XCTAssertNotNil(run.warmup, "\(kind)")
                XCTAssertNil(run.warmup?.alert, "\(kind) : pas d'alerte pendant l'échauffement")
            }
        }
    }

    // Séance test (niveau inconnu, et test 3 km) : échauffement sans alerte.
    func testSeanceTestEchauffementSansAlerte() throws {
        let settings = PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive", objective: .fitness,
                                    modules: [ModuleChoice(module: .run)], principal: .run, trainingDays: [2, 4, 7],
                                    sessionMinutes: 45, gymDays: [], startLevel: .health, startDate: "2030-01-07")
        let today = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!
        let g = try PlanGenerator(settings: settings, profile: AthleteProfile(), start: .unknown).generate(today: today)
        let test = try XCTUnwrap(g.plan.sessions.first { $0.test == RunTest.levelKind })
        XCTAssertNotNil(test.run?.warmup)
        XCTAssertNil(test.run?.warmup?.alert)
        // Dans tout le plan : aucun échauffement avec alerte, et chaque course tient dans sa durée.
        let runs = g.plan.sessions.compactMap(\.run)
        XCTAssertFalse(runs.isEmpty)
        XCTAssertTrue(runs.allSatisfy { $0.warmup != nil && $0.warmup?.alert == nil })

        let tempo = PlannedSession(id: "t", date: "2030-01-08", type: .run, title: "Tempo",
                                   run: builder().runWorkout(.longIntervals, minutes: 45).0)
        XCTAssertNil(RunTest.testVersion(tempo).run?.warmup?.alert)
    }

    // Montre et app Exercice : la séance WorkoutKit a l'échauffement sans alerte et l'alerte de zone sur le bloc.
    func testWorkoutKitEchauffementSansAlerteBlocAvecAlerte() throws {
        let session = PlannedSession(id: "e", date: "2030-01-08", type: .run, title: "Footing",
                                     run: builder().runWorkout(.easyRun, minutes: 45).0)
        let workout = try RunWorkoutFactory.customWorkout(for: session)
        XCTAssertNotNil(workout.warmup)
        XCTAssertNil(workout.warmup?.alert)
        XCTAssertNotNil(workout.blocks.first?.steps.first?.step.alert)
        XCTAssertNotNil(workout.cooldown)
        XCTAssertNil(workout.cooldown?.alert)
    }

    // Le coach change la durée d'une course facile : le cadre suit (5 min d'échauffement sous 25 min).
    func testDureeChangeeLeCadreSuit() {
        let run = builder().runWorkout(.easyRun, minutes: 45).0
        XCTAssertTrue(run.isContinuous)
        let longer = run.retimedContinuous(to: 52)
        XCTAssertEqual([minutes(longer.warmup), minutes(longer.blocks[0].steps[0]), minutes(longer.cooldown)], [10, 37, 5])
        XCTAssertEqual(longer.blocks[0].steps[0].alert?.zone, 2)
        let shorter = run.retimedContinuous(to: 20)
        XCTAssertEqual([minutes(shorter.warmup), minutes(shorter.blocks[0].steps[0]), minutes(shorter.cooldown)], [5, 10, 5])
        XCTAssertTrue(shorter.isContinuous)
    }

    // Une course importée sans échauffement reste sans échauffement ; une course avec un autre cadre n'est pas
    // continue (le coach ne la redimensionne pas comme un footing).
    func testCourseImporteeInchangee() {
        let step = RunStep(purpose: "work", goal: StepGoal(type: "time", value: 40, unit: "min"),
                           alert: StepAlert(type: "hrZone", zone: 2))
        let plain = RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step])])
        let retimed = plain.retimedContinuous(to: 30)
        XCTAssertNil(retimed.warmup)
        XCTAssertNil(retimed.cooldown)
        XCTAssertEqual(minutes(retimed.blocks[0].steps[0]), 30)
        let warm = RunStep(purpose: nil, goal: StepGoal(type: "time", value: 15, unit: "min"),
                           alert: StepAlert(type: "hrZone", zone: 2))
        XCTAssertFalse(RunWorkout(warmup: warm, blocks: [RunBlock(iterations: 1, steps: [step])]).isContinuous)
    }

    // Plafond de la plus longue sortie (#179) sur une sortie longue encadrée : durée totale plafonnée, cadre gardé.
    func testPlafondPlusLongueSortieGardeLeCadre() {
        let cal = Calendar.current
        let monday = cal.date(from: DateComponents(year: 2030, month: 3, day: 4))!
        let now = cal.date(from: DateComponents(year: 2030, month: 3, day: 5, hour: 8))!
        func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: monday)! }
        let history = (1...4).flatMap { w in [0, 2, 4].map { d in
            LoadItem(date: day(-7 * w + d).addingTimeInterval(43_200), minutes: 45, effort: 4, isRun: true)
        } }
        let long = PlannedSession(id: "l", date: Day.key(day(6)), type: .run, title: "Sortie longue",
                                  run: builder().runWorkout(.longRunEasy, minutes: 90).0)
        let d = LoadPlanner.decide(items: history, sessions: [long], isDone: { _ in false }, now: now)
        let run = d.changed["l"]?.run
        XCTAssertEqual(d.changed["l"]?.plannedMinutes, 49, "45 min × 1,10 = 49,5 → 49")
        XCTAssertEqual(minutes(run?.warmup), 10)
        XCTAssertNil(run?.warmup?.alert)
        XCTAssertEqual(run?.blocks.first?.steps.first?.alert?.zone, 2)
    }
}
