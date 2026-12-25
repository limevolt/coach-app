// EasyRunWarmupTests.swift — #178 puis #177 : courses faciles avec 10 min d'échauffement sans alerte de zone FC et 5 min de
// retour au calme ; sous 40 min, 5 min d'échauffement et pas de retour au calme. Durée totale inchangée ;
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
            for m in [30, 35, 40, 45, 60, 90] {
                let run = builder().runWorkout(kind, minutes: m).0
                XCTAssertEqual(minutes(run.warmup), m < 40 ? 5 : 10, "\(kind) \(m) min")
                XCTAssertNil(run.warmup?.alert, "\(kind)")
                XCTAssertEqual(minutes(run.cooldown), m < 40 ? nil : 5, "\(kind)")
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

    // Moins de 40 min : échauffement de 5 min, pas de retour au calme imposé (décision du 25/12/2026).
    func testSeanceCourteEchauffementCinqMinutes() {
        let run = builder().runWorkout(.recoveryRun, minutes: 20).0
        XCTAssertEqual(minutes(run.warmup), 5)
        XCTAssertNil(run.warmup?.alert)
        XCTAssertEqual(minutes(run.blocks[0].steps[0]), 15)
        XCTAssertNil(run.cooldown)
        XCTAssertEqual(total(run), 20)
        XCTAssertEqual(minutes(builder().runWorkout(.easyRun, minutes: 30).0.blocks[0].steps[0]), 25, "30 min : 25 en zone 2")
    }

    // Séances écrites avant le 25/12/2026 (10 · 15 · 5) : toujours des footings, avec le nouveau cadre une fois ajustés.
    func testAncienCadreResteAjustable() {
        func frame(_ m: Double) -> RunStep { RunStep(purpose: nil, goal: StepGoal(type: "time", value: m, unit: "min"), alert: nil) }
        let old = RunWorkout(location: nil, warmup: frame(10), blocks: [RunBlock(iterations: 1, steps: [zoneStep(15, zone: 2)])],
                             cooldown: frame(5))
        XCTAssertTrue(old.isContinuous)
        assertEasyFrame(old.retimedContinuous(to: 35), warm: 5, cool: 0, total: 35, "ancien footing ajusté")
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
        let veryShort = builder().runWorkout(.longRunProgressive, minutes: 12).0.blocks[0].steps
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

    // Le coach change la durée d'une course facile : le cadre suit (5 min d'échauffement sous 40 min).
    func testDureeChangeeLeCadreSuit() {
        let run = builder().runWorkout(.easyRun, minutes: 45).0
        XCTAssertTrue(run.isContinuous)
        let longer = run.retimedContinuous(to: 52)
        XCTAssertEqual([minutes(longer.warmup), minutes(longer.blocks[0].steps[0]), minutes(longer.cooldown)], [10, 37, 5])
        XCTAssertEqual(longer.blocks[0].steps[0].alert?.zone, 2)
        let shorter = run.retimedContinuous(to: 20)
        XCTAssertEqual([minutes(shorter.warmup), minutes(shorter.blocks[0].steps[0]), minutes(shorter.cooldown)], [5, 15, nil])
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

    // MARK: Séances allégées par le coach et « Adapter » (#178, décision du 24/12/2026)

    private func zoneStep(_ minutes: Double, zone: Int, purpose: String? = "work") -> RunStep {
        RunStep(purpose: purpose, goal: StepGoal(type: "time", value: minutes, unit: "min"),
                alert: StepAlert(type: "hrZone", zone: zone))
    }

    /// Fractionné fictif de 48 min : 10 min · 6 × (3 min · 2 min) · 8 min, échauffement avec alerte (ancien plan).
    private func fictiveIntervals(date: String = "2030-03-06") -> PlannedSession {
        PlannedSession(id: "q", date: date, type: .run, title: "Fractionné",
                       run: RunWorkout(warmup: zoneStep(10, zone: 2, purpose: nil),
                                       blocks: [RunBlock(iterations: 6, steps: [zoneStep(3, zone: 4),
                                                                                zoneStep(2, zone: 1, purpose: "recovery")])],
                                       cooldown: zoneStep(8, zone: 1, purpose: nil)))
    }

    private func fictiveFooting(_ m: Double) -> PlannedSession {
        PlannedSession(id: "f", date: "2030-03-06", type: .run, title: "Footing",
                       run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [zoneStep(m, zone: 2)])]))
    }

    /// Course facile encadrée : `warm` min sans alerte, bloc principal avec alerte, `cool` min sans alerte, `total` min.
    private func assertEasyFrame(_ run: RunWorkout?, warm: Double, cool: Double, total expected: Double,
                                 zone: Int = 2, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let run else { return XCTFail("\(label) : pas de course", file: file, line: line) }
        XCTAssertEqual(minutes(run.warmup) ?? 0, warm, "\(label) : échauffement", file: file, line: line)
        XCTAssertNil(run.warmup?.alert, "\(label) : pas d'alerte FC à l'échauffement", file: file, line: line)
        XCTAssertEqual(minutes(run.cooldown) ?? 0, cool, "\(label) : retour au calme", file: file, line: line)
        XCTAssertNil(run.cooldown?.alert, "\(label) : pas d'alerte FC au retour au calme", file: file, line: line)
        XCTAssertEqual(run.blocks.first?.steps.first?.alert?.zone, zone, "\(label) : alerte du bloc principal",
                       file: file, line: line)
        XCTAssertEqual(total(run), expected, "\(label) : durée totale", file: file, line: line)
    }

    // Version facile (`lightened`) : footing de 40 min allégé à 30 min → 5 · 25 ; reste ajustable (continu).
    func testSeanceAllegeeEncadree() {
        let light = fictiveFooting(40).lightened(note: "Allégée par le coach (démo)")
        assertEasyFrame(light.run, warm: 5, cool: 0, total: 30, "footing allégé")
        XCTAssertEqual(light.plannedMinutes, 30)
        XCTAssertTrue(light.run?.isContinuous ?? false, "le coach peut encore ajuster sa durée")
        // Fractionné de 48 min : version facile de 35 min (48 × 0,7 ≈ 33,6 → 35), zone 2, plus d'intervalles.
        let easy = fictiveIntervals().lightened(note: "Allégée par le coach (démo)")
        assertEasyFrame(easy.run, warm: 5, cool: 0, total: 35, "fractionné allégé")
        XCTAssertEqual(easy.run?.blocks.count, 1)
    }

    // Version allégée courte : 15 min au moins → 5 min d'échauffement, 10 de bloc.
    func testSeanceAllegeeCourte() {
        let light = fictiveFooting(20).lightened(note: "Allégée par le coach (démo)")
        assertEasyFrame(light.run, warm: 5, cool: 0, total: 15, "footing court allégé")
    }

    // Gêne ou deuxième alerte (FeedbackPlanner) : la version facile garde le même cadre.
    func testFeedbackPlannerVersionsFacilesEncadrees() {
        assertEasyFrame(fictiveIntervals().painLight(note: "Gêne (démo)").run, warm: 5, cool: 0, total: 35, "gêne")
        let flat = fictiveIntervals().flatEasy(note: "Sans escaliers (démo)")
        XCTAssertEqual(flat.title, "Footing facile sur le plat")
        assertEasyFrame(flat.run, warm: 5, cool: 0, total: 35, "footing sur le plat")
    }

    // Récupération nettement en baisse (Recovery) : footing facile encadré.
    func testRecuperationEnBaisseVersionFacileEncadree() {
        let v = Recovery.todayVersion(fictiveIntervals(), state: .veryLow)
        XCTAssertEqual(v?.title, "Footing facile")
        assertEasyFrame(v?.run, warm: 5, cool: 0, total: 35, "récupération en baisse")
    }

    // Sport dur la veille (ExtraActivityPlanner, ReplacementPlanner) : la séance du lendemain allégée est encadrée.
    func testSportLaVeilleVersionFacileEncadree() {
        let cal = Calendar.current
        let start = cal.date(from: DateComponents(year: 2030, month: 3, day: 5, hour: 12))!
        let hiit = HealthActivity(id: "a-hiit", start: start, end: start.addingTimeInterval(2700), kind: "hiit",
                                  durationSec: 2700, distanceKm: nil, avgHR: nil, sourceName: "Autre app",
                                  sourceBundleId: "com.example.autre")
        let changed = ExtraActivityPlanner.decide(activity: hiit, effort: nil, sessions: [fictiveIntervals()],
                                                  isDone: { _ in false }, now: start.addingTimeInterval(28_800))
        assertEasyFrame(changed["q"]?.run, warm: 5, cool: 0, total: 35, "sport la veille")
    }

    // « Adapter » en version calme (séance allégée par le coach) : cadre d'une course facile, sans alerte.
    func testAdapterVersionCalmeEncadree() {
        var s = fictiveIntervals()
        s.coachNote = "Allégée par le coach (démo)"
        let a = SessionDuration.adapt(s, to: 30, kneeSpared: false)
        XCTAssertEqual(a?.level, .calm)
        XCTAssertEqual(a?.warmupMinutes, 5)
        XCTAssertEqual(a?.cooldownMinutes, 0)
        XCTAssertEqual(a?.estimatedMinutes, 30)
        assertEasyFrame(a?.session.run, warm: 5, cool: 0, total: 30, "Adapter calme")
    }

    // « Adapter » d'un footing à une durée proche ou plus longue : cadre d'une course facile de la nouvelle durée.
    func testAdapterFootingEncadre() {
        let normal = SessionDuration.adapt(fictiveFooting(40), to: 45, kneeSpared: false)
        XCTAssertEqual(normal?.level, .normal)
        assertEasyFrame(normal?.session.run, warm: 10, cool: 5, total: 45, "Adapter footing 40 → 45 min")
        let volume = SessionDuration.adapt(fictiveFooting(40), to: 60, kneeSpared: false)
        XCTAssertEqual(volume?.level, .volume)
        assertEasyFrame(volume?.session.run, warm: 10, cool: 5, total: 60, "Adapter footing 40 → 60 min")
        // Footing de 20 min à 15 min : 25 % plus court, donc intense ; cadre de l'adaptation, sans alerte.
        let short = SessionDuration.adapt(fictiveFooting(20), to: 15, kneeSpared: false)
        XCTAssertEqual(short?.level, .intense, "un footing raccourci de 25 % devient plus intense")
        XCTAssertEqual(short?.warmupMinutes, 4)
        XCTAssertNil(short?.session.run?.warmup?.alert, "version intense : échauffement sans alerte")
        XCTAssertNil(short?.session.run?.cooldown?.alert)
    }

    // Tempo de 35 min plafonné par la plus longue sortie (#179) : pas un footing encadré, il devient la version
    // facile en zone 2 (`lightened`) au lieu d'être raccourci en gardant la zone 4.
    func testTempoPlafonneDevientVersionFacile() {
        let tempo = builder().runWorkout(.tempo, minutes: 35).0
        XCTAssertEqual(tempo.blocks.first?.steps.first?.alert?.zone, 4)
        XCTAssertNil(tempo.warmup?.alert)
        XCTAssertFalse(tempo.isContinuous, "tempo encadré : pas un footing continu")
        let cal = Calendar.current
        let monday = cal.date(from: DateComponents(year: 2030, month: 3, day: 4))!
        let now = cal.date(from: DateComponents(year: 2030, month: 3, day: 5, hour: 8))!
        func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: monday)! }
        let history = (1...4).flatMap { w in [0, 2, 4].map { d in
            LoadItem(date: day(-7 * w + d).addingTimeInterval(43_200), minutes: 25, effort: 4, isRun: true)
        } }
        let s = PlannedSession(id: "t", date: Day.key(day(3)), type: .run, title: "Tempo", run: tempo)
        let d = LoadPlanner.decide(items: history, sessions: [s], isDone: { _ in false }, now: now)
        let run = d.changed["t"]?.run
        XCTAssertNotNil(run, "plafond de la plus longue sortie appliqué")
        XCTAssertTrue(run?.blocks.flatMap(\.steps).allSatisfy { ($0.alert?.zone ?? 0) <= 2 } ?? false,
                      "plus de zone 4 : version facile")
        XCTAssertNil(run?.warmup?.alert)
        XCTAssertLessThan(d.changed["t"]?.plannedMinutes ?? 99, 35)
    }

    // « Adapter » plus court et plus dur (explosif, intense) : échauffement et retour au calme sans alerte FC.
    func testAdapterVersionIntenseSansAlerteAuCadre() {
        for m in [15, 30] {
            let run = SessionDuration.adapt(fictiveIntervals(), to: m, kneeSpared: false)?.session.run
            XCTAssertNotNil(run?.warmup, "\(m) min")
            XCTAssertNil(run?.warmup?.alert, "\(m) min : pas d'alerte à l'échauffement")
            XCTAssertNil(run?.cooldown?.alert, "\(m) min : pas d'alerte au retour au calme")
        }
        // 45 min : séance prévue ajustée, son échauffement ne déclenche plus d'alerte.
        let normal = SessionDuration.adapt(fictiveIntervals(), to: 45, kneeSpared: false)
        XCTAssertEqual(normal?.level, .normal)
        XCTAssertNil(normal?.session.run?.warmup?.alert)
        XCTAssertNil(normal?.session.run?.cooldown?.alert)
    }

    // « Adapter » › autre activité : le footing proposé par l'app est une course facile encadrée.
    func testFootingParDefautEncadre() {
        let s = DefaultSessions.make(.run, id: "d", date: "2030-03-06", time: nil)
        assertEasyFrame(s.run, warm: 5, cool: 0, total: 30, "footing par défaut")
        XCTAssertEqual(s.run?.location, "outdoor")
        XCTAssertNil(DefaultSessions.make(.stairs, id: "e", date: "2030-03-06", time: nil).run?.warmup?.alert)
    }
}
