// SessionGeneratorTests.swift — « Générer une séance » (#159) : une règle = un test. Données fictives.
// Semaine du lundi 4 au dimanche 10 mars 2030 ; on génère pour le mercredi 6.

import XCTest
@testable import Coach

final class SessionGeneratorTests: XCTestCase {
    private let cal = Calendar.current

    private func at(_ day: Int) -> Date {
        cal.date(from: DateComponents(year: 2030, month: 3, day: day, hour: 12))!
    }

    private func key(_ day: Int) -> String { String(format: "2030-03-%02d", day) }

    private func step(_ minutes: Double, zone: Int, purpose: String = "work") -> RunStep {
        RunStep(purpose: purpose, goal: StepGoal(type: "time", value: minutes, unit: "min"),
                alert: StepAlert(type: "hrZone", zone: zone))
    }

    private func easy(_ id: String, _ day: Int, minutes: Double = 40) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .run, title: "Footing",
                       run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step(minutes, zone: 2)])]))
    }

    private func quality(_ id: String, _ day: Int) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .run, title: "Fractionné",
                       run: RunWorkout(warmup: step(15, zone: 2),
                                       blocks: [RunBlock(iterations: 6, steps: [step(3, zone: 4),
                                                                                step(2, zone: 1, purpose: "recovery")])],
                                       cooldown: step(10, zone: 1)))
    }

    private func settings(stairs: Bool = false) -> PlanSettings {
        PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive", objective: .fitness,
                     modules: [ModuleChoice(module: .run, variants: stairs ? [.urban, .stairs] : [.urban]),
                               ModuleChoice(module: .strength, variants: [.home]),
                               ModuleChoice(module: .martialCross, variants: [.solo])],
                     principal: .run, trainingDays: [1, 3, 5, 7], sessionMinutes: 60,
                     gymDays: [], startLevel: .health, startDate: "2030-03-04")
    }

    private func generator(_ sessions: [PlannedSession], coach: Bool = true) -> SessionGenerator {
        SessionGenerator(settings: coach ? settings() : nil, profile: AthleteProfile(), sessions: sessions)
    }

    // MARK: Version douce

    func testHardSessionTomorrowMakesRunGentle() {
        let p = generator([quality("q", 7)]).propose(.run, on: at(6))
        XCTAssertTrue(p.isGentle)
        XCTAssertEqual(p.session.title, SessionKind.recoveryRun.label)
        XCTAssertEqual(p.reason, "Fractionné demain")
        XCTAssertEqual(p.intensityLabel, "facile")
    }

    func testHardSessionYesterdayMakesRunGentle() {
        let p = generator([quality("q", 5)]).propose(.run, on: at(6))
        XCTAssertTrue(p.isGentle)
        XCTAssertEqual(p.reason, "Fractionné hier")
    }

    func testEasyNeighboursKeepNormalRun() {
        let p = generator([easy("a", 5), easy("b", 7)]).propose(.run, on: at(6))
        XCTAssertFalse(p.isGentle)
        XCTAssertNil(p.reason)
        XCTAssertEqual(p.session.title, SessionKind.easyRun.label)
    }

    func testGentleRunCappedAt30Minutes() {
        let p = generator([quality("q", 7), easy("e", 2, minutes: 50)]).propose(.run, on: at(6))
        XCTAssertEqual(p.session.plannedMinutes, 30)
    }

    func testGentleStrengthDoesNotLoadLegs() {
        let p = generator([quality("q", 7)]).propose(.strength, on: at(6))
        XCTAssertTrue(p.isGentle)
        XCTAssertEqual(p.session.type, .strength)
        XCTAssertFalse(p.session.loadsLegs, "rien de lourd pour les jambes à côté d'une séance dure")
        XCTAssertEqual(p.intensityLabel, "facile")
    }

    func testGentleMartialIsShortened() {
        let p = generator([quality("q", 7)]).propose(.martial, on: at(6))
        XCTAssertTrue(p.isGentle)
        XCTAssertLessThanOrEqual(p.session.plannedMinutes ?? 99, SessionGenerator.gentleCapMinutes + 5)
        XCTAssertTrue(p.session.title.hasSuffix("(courte)"))
    }

    // MARK: Durée

    func testAutoRunMinutesFollowPlanEasyRuns() {
        let g = generator([easy("a", 2, minutes: 50), easy("b", 4, minutes: 50), quality("q", 1)])
        XCTAssertEqual(g.autoMinutes(for: .run), 50)
        XCTAssertEqual(g.propose(.run, on: at(6)).session.plannedMinutes, 50)
    }

    func testAutoRunMinutesDefaultWithoutPlanRuns() {
        XCTAssertEqual(generator([]).autoMinutes(for: .run), SessionGenerator.defaultRunMinutes)
    }

    func testChosenMinutesAreKept() {
        let p = generator([]).propose(.run, on: at(6), minutes: 30)
        XCTAssertEqual(p.session.plannedMinutes, 30)
    }

    func testStrengthFitsChosenMinutes() {
        let long = StrengthWorkout(exercises: (1...6).map {
            Exercise(name: "Exercice \($0)", sets: 4, reps: 10, restSec: 90)
        })
        let short = SessionGenerator.fitted(long, minutes: 20)
        XCTAssertLessThanOrEqual(SessionGenerator.seconds(short), 20 * 60)
        XCTAssertGreaterThanOrEqual(short.exercises.count, 3)
        XCTAssertTrue(short.exercises.allSatisfy { ($0.sets ?? 0) >= 2 })
    }

    // MARK: Contenu

    func testImportedPlanUsesDefaultSessions() {
        let p = generator([], coach: false).propose(.run, on: at(6), minutes: 45)
        XCTAssertEqual(p.session.plannedMinutes, 45)
        XCTAssertEqual(p.session.type, .run)
    }

    func testGeneratedSessionIsOnTheDayAndMarked() {
        let p = generator([]).propose(.martial, on: at(6))
        XCTAssertEqual(p.session.date, key(6))
        XCTAssertTrue(p.session.isGenerated)
        XCTAssertTrue(p.session.isMartial)
    }

    func testStairsProposalIsStairsOrHills() {
        let p = generator([]).propose(.stairs, on: at(6))
        XCTAssertEqual(p.session.activity, .stairs)
    }

    func testOtherProposalChangesStrength() {
        let g = generator([])
        let first = g.propose(.strength, on: at(6), variant: 0).session.title
        let second = g.propose(.strength, on: at(6), variant: 1).session.title
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(g.hasAlternatives(.strength, gentle: false))
        XCTAssertFalse(generator([], coach: false).hasAlternatives(.strength, gentle: false))
    }

    func testGeneratedPlanStaysValid() {
        var plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Plan fictif", sessions: [easy("a", 4)])
        for choice in ActivityChoice.allCases {
            plan.sessions.append(generator(plan.sessions).propose(choice, on: at(6)).session)
        }
        XCTAssertEqual(plan.validationErrors(), [])
    }

    // MARK: Avis du coach (retour du 12/12/2026)

    private func generator(_ sessions: [PlannedSession], recovery: RecoveryState, today: Int = 6) -> SessionGenerator {
        SessionGenerator(settings: settings(), profile: AthleteProfile(), sessions: sessions,
                         recovery: recovery, today: at(today))
    }

    func testNothingAroundSaysYouCanTrain() {
        let a = generator([easy("e", 4)]).advice(on: at(6))
        XCTAssertFalse(a.restIsBetter)
        XCTAssertEqual(a.title, "C'est bon, tu peux t'entraîner")
        XCTAssertFalse(generator([easy("e", 4)]).propose(.run, on: at(6)).isGentle)
    }

    func testHardSessionNextDaySuggestsRestWithoutBlocking() {
        let g = generator([quality("q", 7)])
        let a = g.advice(on: at(6))
        XCTAssertTrue(a.restIsBetter)
        XCTAssertEqual(a.detail, "Fractionné demain. Si tu t'entraînes, la séance sera douce.")
        // Ne bloque jamais : une séance est toujours proposée, en version douce.
        XCTAssertTrue(g.propose(.run, on: at(6)).isGentle)
    }

    func testThirdDayInARowSuggestsRestAndGentleSession() {
        let g = generator([easy("a", 4), easy("b", 5)])
        XCTAssertEqual(g.restReason(on: at(6)), "Déjà 2 jours d'entraînement d'affilée")
        XCTAssertTrue(g.advice(on: at(6)).restIsBetter)
        let p = g.propose(.run, on: at(6))
        XCTAssertTrue(p.isGentle)
        XCTAssertEqual(p.session.title, SessionKind.recoveryRun.label)
    }

    func testOnlyOneDayBeforeIsNotThreeInARow() {
        XCTAssertNil(generator([easy("b", 5)]).restReason(on: at(6)))
    }

    func testLowRecoveryTodaySuggestsRest() {
        let g = generator([], recovery: .low)
        XCTAssertEqual(g.restReason(on: at(6)), "Récupération en baisse cette nuit")
        XCTAssertTrue(g.propose(.run, on: at(6)).isGentle)
        XCTAssertEqual(generator([], recovery: .veryLow).restReason(on: at(6)),
                       "Récupération nettement en baisse cette nuit")
    }

    func testRecoveryOnlyCountsForToday() {
        // Récupération de cette nuit : elle ne dit rien du jeudi ni de la semaine suivante.
        XCTAssertNil(generator([], recovery: .veryLow, today: 6).restReason(on: at(7)))
        XCTAssertFalse(generator([], recovery: .low, today: 6).advice(on: at(13)).restIsBetter)
    }

    func testFreshRecoveryTodaySaysSo() {
        let a = generator([], recovery: .fresh).advice(on: at(6))
        XCTAssertFalse(a.restIsBetter)
        XCTAssertEqual(a.detail, "Bien récupéré cette nuit, rien de dur la veille ni le lendemain.")
    }
}
