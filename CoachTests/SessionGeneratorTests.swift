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

    // MARK: Version facile (avis « Plutôt une séance facile »)

    func testHardSessionTomorrowKeepsEasyRun() {
        // Un footing facile à côté d'une séance dure reste la norme (principe dur / facile du moteur).
        let p = generator([quality("q", 7)]).propose(.run, on: at(6))
        XCTAssertTrue(p.isGentle)
        XCTAssertEqual(p.session.title, SessionKind.easyRun.label)
        XCTAssertEqual(p.reason, "Fractionné demain")
        XCTAssertEqual(p.intensityLabel, "facile")
    }

    func testHardSessionYesterdayIsSeen() {
        let p = generator([quality("q", 5)]).propose(.run, on: at(6))
        XCTAssertTrue(p.isGentle)
        XCTAssertEqual(p.reason, "Fractionné hier")
    }

    func testSkippedHardSessionYesterdayDoesNotCount() {
        // Fractionné d'hier pas fait : on est reposé.
        var g = generator([quality("q", 5)])
        g.today = at(6)
        XCTAssertEqual(g.advice(on: at(6)).level, .go)
        g.doneIds = ["q"]
        XCTAssertEqual(g.advice(on: at(6)).level, .easyOnly)
    }

    func testEasyNeighboursKeepNormalRun() {
        let p = generator([easy("a", 5), easy("b", 7)]).propose(.run, on: at(6))
        XCTAssertFalse(p.isGentle)
        XCTAssertNil(p.reason)
        XCTAssertEqual(p.session.title, SessionKind.easyRun.label)
    }

    func testLongRunTomorrowMeansNoLegs() {
        // Sortie longue = séance clé : rien pour les jambes la veille (règle de DayPlacer).
        let long = PlannedSession(id: "l", date: key(7), type: .run, title: "Sortie longue",
                                  run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step(90, zone: 2)])]))
        XCTAssertTrue(long.isKey)
        let g = generator([long])
        XCTAssertEqual(g.advice(on: at(6)).level, .easyOnly)
        XCTAssertFalse(g.propose(.strength, on: at(6)).session.loadsLegs)
        XCTAssertEqual(g.propose(.stairs, on: at(6)).intensityLabel, "facile")
    }

    func testEasyStrengthIsUpperBody() {
        let p = generator([quality("q", 7)]).propose(.strength, on: at(6))
        XCTAssertTrue(p.isGentle)
        XCTAssertEqual(p.session.type, .strength)
        XCTAssertFalse(p.session.loadsLegs, "rien de lourd pour les jambes à côté d'une séance dure")
        XCTAssertFalse(generator([quality("q", 7)]).hasAlternatives(.strength, level: .easyOnly))
    }

    func testStairsNextToHardSessionHaveNoIntensity() {
        let p = generator([quality("q", 7)]).propose(.stairs, on: at(6))
        XCTAssertEqual(p.intensityLabel, "facile")
        XCTAssertTrue(p.session.title.hasSuffix("(facile)"))
        let zones = p.session.run?.blocks.flatMap(\.steps).compactMap(\.alert?.zone) ?? []
        XCTAssertTrue(zones.allSatisfy { $0 <= 2 }, "zone 2 au plus")
        XCTAssertLessThanOrEqual(p.session.plannedMinutes ?? 99, SessionGenerator.gentleCapMinutes)
    }

    func testMartialNextToHardSessionIsCalm() {
        let p = generator([quality("q", 7)]).propose(.martial, on: at(6))
        XCTAssertTrue(p.isGentle)
        XCTAssertEqual(p.intensityLabel, "facile")
        XCTAssertTrue(p.session.title.hasSuffix("(facile)"))
        XCTAssertLessThanOrEqual(p.session.plannedMinutes ?? 99, SessionGenerator.gentleCapMinutes + 5)
    }

    func testChosenMinutesCappedWhenGentle() {
        let p = generator([quality("q", 7)]).propose(.stairs, on: at(6), minutes: 45)
        XCTAssertLessThanOrEqual(p.session.plannedMinutes ?? 99, SessionGenerator.gentleCapMinutes)
    }

    func testDaysBeforeEventAreEasy() {
        var s = settings()
        s.objective = .event(name: "Course fictive", date: "2030-03-08")
        let g = SessionGenerator(settings: s, profile: AthleteProfile(), sessions: [])
        XCTAssertEqual(g.advice(on: at(6)).level, .easyOnly)
        XCTAssertEqual(g.advice(on: at(6)).reason, "Épreuve dans 2 j")
        XCTAssertEqual(g.propose(.stairs, on: at(6)).intensityLabel, "facile")
    }

    func testSparedKneeGetsNoStairs() {
        var profile = AthleteProfile()
        profile.sparedZones = [.knee]
        let g = SessionGenerator(settings: settings(), profile: profile, sessions: [])
        XCTAssertNotEqual(g.propose(.stairs, on: at(6)).session.activity, .stairs)
    }

    func testRepeatedPainMeansEasyAndNoStairs() {
        var g = generator([])
        g.painZones = [.knee]
        let a = g.advice(on: at(6))
        XCTAssertEqual(a.level, .easyOnly)
        XCTAssertTrue(a.reason?.contains("consulte") == true)
        XCTAssertNotEqual(g.propose(.stairs, on: at(6)).session.activity, .stairs)
    }

    func testRunCappedAtTenPercentOverLongestRecentRun() {
        // Footings de 20 min dans le plan : 45 min choisies → 20 min (+10 % arrondi aux 5 min en dessous).
        let g = generator([easy("a", 2, minutes: 20), easy("b", 4, minutes: 20)])
        XCTAssertEqual(g.runCap(on: at(6)), 20)
        XCTAssertEqual(g.propose(.run, on: at(6), minutes: 45).session.plannedMinutes, 20)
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
        XCTAssertTrue(g.hasAlternatives(.strength, level: .go))
        XCTAssertFalse(generator([], coach: false).hasAlternatives(.strength, level: .go))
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
        XCTAssertEqual(a.level, .go)
        XCTAssertEqual(a.title, "C'est bon, tu peux t'entraîner")
        XCTAssertFalse(generator([easy("e", 4)]).propose(.run, on: at(6)).isGentle)
    }

    func testHardSessionNextDayAdvisesEasyWithoutBlocking() {
        let g = generator([quality("q", 7)])
        let a = g.advice(on: at(6))
        XCTAssertEqual(a.level, .easyOnly)
        XCTAssertEqual(a.title, "Plutôt une séance facile")
        XCTAssertEqual(a.detail, "Fractionné demain. La séance proposée reste facile.")
        // Ne bloque jamais : une séance est toujours proposée, pour chaque activité.
        for choice in ActivityChoice.allCases {
            XCTAssertEqual(g.propose(choice, on: at(6)).session.date, key(6))
        }
    }

    func testEasyDaysInARowAreFine() {
        // Séances faciles mardi et jeudi : le mercredi reste au vert (3 jours faciles d'affilée, c'est courant).
        XCTAssertEqual(generator([easy("a", 4), easy("b", 5), easy("c", 7)]).advice(on: at(6)).level, .go)
    }

    func testVeryLowRecoveryTodaySuggestsRest() {
        let g = generator([], recovery: .veryLow)
        let a = g.advice(on: at(6))
        XCTAssertTrue(a.restIsBetter)
        XCTAssertEqual(a.title, "Mieux vaut te reposer")
        let run = g.propose(.run, on: at(6), minutes: 45)
        XCTAssertEqual(run.session.title, SessionKind.recoveryRun.label)
        XCTAssertLessThanOrEqual(run.session.plannedMinutes ?? 99, SessionGenerator.gentleCapMinutes)
        XCTAssertEqual(g.propose(.strength, on: at(6)).session.title, "Gainage et mobilité")
    }

    func testLowRecoveryTodayAdvisesEasy() {
        let a = generator([], recovery: .low).advice(on: at(6))
        XCTAssertEqual(a.level, .easyOnly)
        XCTAssertEqual(a.reason, "Récupération en baisse cette nuit")
    }

    func testRecoveryOnlyCountsForToday() {
        // Récupération de cette nuit : elle ne dit rien du jeudi ni de la semaine suivante.
        XCTAssertEqual(generator([], recovery: .veryLow, today: 6).advice(on: at(7)).level, .go)
        XCTAssertEqual(generator([], recovery: .low, today: 6).advice(on: at(13)).level, .go)
    }

    func testFreshRecoveryTodaySaysSo() {
        let a = generator([], recovery: .fresh).advice(on: at(6))
        XCTAssertEqual(a.level, .go)
        XCTAssertEqual(a.detail, "Bien récupéré cette nuit, rien de dur autour.")
    }

    func testImportedPlanStrengthIsEasyWhenAdviceIsNotGreen() {
        let p = generator([quality("q", 7)], coach: false).propose(.strength, on: at(6))
        XCTAssertEqual(p.session.title, "Gainage et mobilité")
        XCTAssertEqual(p.intensityLabel, "facile")
    }

    func testEasyStairsKeepTheChosenLength() {
        let p = generator([quality("q", 7)]).propose(.stairs, on: at(6), minutes: 30)
        XCTAssertEqual(p.session.plannedMinutes, 30)
    }

    // MARK: Ce qui entoure la séance (#169)

    /// Quatre semaines d'avant avec chacune `load` de charge (minutes × effort), le mercredi.
    private func usualWeeks(minutes: Double, effort: Double) -> [LoadItem] {
        [7, 14, 21, 28].map { back in
            LoadItem(date: cal.date(byAdding: .day, value: -back, to: at(6))!, minutes: minutes, effort: effort)
        }
    }

    func testRecentMarkedPainAdvisesRest() {
        var g = generator([])
        g.today = at(6)
        g.recentPains = [.init(date: at(5), zone: .knee, marked: true)]
        XCTAssertEqual(g.advice(on: at(6)).level, .rest)
        XCTAssertEqual(g.advice(on: at(6)).reason, "Douleur notée il y a peu (genou)")
        // Trois jours après, elle compte encore ; quatre jours après, non.
        XCTAssertEqual(g.advice(on: at(8)).level, .rest)
        XCTAssertEqual(g.advice(on: at(9)).level, .go)
    }

    func testMarkedPainWinsOverLowRecovery() {
        var g = generator([])
        g.today = at(6)
        g.recovery = .low
        g.recentPains = [.init(date: at(5), zone: nil, marked: true)]
        XCTAssertEqual(g.advice(on: at(6)).level, .rest)
        XCTAssertEqual(g.advice(on: at(6)).reason, "Douleur notée il y a peu")
    }

    func testRecentDiscomfortAdvisesEasy() {
        var g = generator([])
        g.today = at(6)
        g.recentPains = [.init(date: at(5), zone: .calf, marked: false)]
        XCTAssertEqual(g.advice(on: at(6)).level, .easyOnly)
        XCTAssertEqual(g.advice(on: at(6)).reason, "Gêne notée il y a peu (mollet, achille)")
    }

    func testHardSportYesterdayOrSameDayAdvisesEasy() {
        var g = generator([])
        g.today = at(6)
        g.hardSports = [key(5): "Squash"]
        XCTAssertEqual(g.advice(on: at(5)).reason, "Squash le même jour")
        XCTAssertEqual(g.advice(on: at(6)).reason, "Squash hier")
        XCTAssertEqual(g.advice(on: at(6)).level, .easyOnly)
        XCTAssertEqual(g.advice(on: at(7)).level, .go)
    }

    func testCautionOnlyCountsThisWeek() {
        var g = generator([])
        g.today = at(6)
        g.caution = "Fatigue élevée en ce moment"
        XCTAssertEqual(g.advice(on: at(6)).reason, "Fatigue élevée en ce moment")
        XCTAssertEqual(g.advice(on: at(13)).level, .go)
    }

    func testHardQuotaReachedMakesTheSessionEasy() {
        // Deux séances dures loin du dimanche : l'avis du jour est bon, mais la semaine a son compte.
        var g = generator([quality("a", 4), quality("b", 7)])
        g.today = at(4)
        XCTAssertEqual(g.advice(on: at(10)).level, .go)
        let martial = g.propose(.martial, on: at(10))
        XCTAssertTrue(martial.isGentle)
        XCTAssertEqual(martial.level, .easyOnly)
        XCTAssertEqual(martial.reason, "Déjà 2 séances dures cette semaine-là")
        // Un footing facile garde sa place.
        XCTAssertNil(g.propose(.run, on: at(10)).reason)
    }

    func testOneHardSessionLeavesRoomForAnother() {
        var g = generator([quality("a", 4)])
        g.today = at(4)
        XCTAssertFalse(g.propose(.martial, on: at(10)).isGentle)
    }

    func testWeekLoadAboveUsualMakesTheSessionEasy() {
        var g = generator([])
        g.today = at(6)
        // Semaines à 300 ; déjà 300 cette semaine : la séance fait dépasser 1,3.
        g.loads = usualWeeks(minutes: 60, effort: 5) + [LoadItem(date: at(5), minutes: 60, effort: 5)]
        let p = g.propose(.martial, on: at(6))
        XCTAssertEqual(p.level, .easyOnly)
        XCTAssertTrue(p.reason?.hasPrefix("Avec elle, ta semaine serait à +") == true, p.reason ?? "nil")
        // Rien de fait cette semaine : elle a sa place.
        g.loads = usualWeeks(minutes: 120, effort: 5)
        XCTAssertEqual(g.propose(.martial, on: at(6)).level, .go)
    }

    func testWeekLoadIsIgnoredForLaterWeeksOrShortHistory() {
        var g = generator([])
        g.today = at(6)
        g.loads = usualWeeks(minutes: 60, effort: 5) + [LoadItem(date: at(5), minutes: 90, effort: 5)]
        XCTAssertEqual(g.propose(.martial, on: at(13)).level, .go)
        g.loads = [LoadItem(date: at(5), minutes: 90, effort: 5)]
        XCTAssertEqual(g.propose(.martial, on: at(6)).level, .go)
    }

    func testRunCapFollowsRunsReallyDone() {
        // 60 min prévues mais 30 faites : la référence est ce qui a été fait.
        var g = generator([easy("e", 2, minutes: 60)])
        g.today = at(6)
        XCTAssertEqual(g.runCap(on: at(6)), 65)
        g.loads = [LoadItem(date: at(3), minutes: 30, effort: 3, isRun: true)]
        XCTAssertEqual(g.runCap(on: at(6)), 30)
    }
}
