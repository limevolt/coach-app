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
        g.today = at(6)
        g.pains = [.init(date: at(1), zone: .knee, marked: false), .init(date: at(5), zone: .knee, marked: false)]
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

    private func pained(_ zone: BodyZone?, marked: Bool, day: Int = 5) -> SessionGenerator {
        var g = generator([])
        g.today = at(6)
        g.pains = [.init(date: at(day), zone: zone, marked: marked)]
        return g
    }

    func testRecentMarkedPainAdvisesRest() {
        let g = pained(.knee, marked: true)
        XCTAssertEqual(g.advice(on: at(6)).level, .rest)
        XCTAssertEqual(g.advice(on: at(6)).reason, "Douleur notée il y a peu (genou)")
        // Trois jours après, elle compte encore ; quatre jours après, non.
        XCTAssertEqual(g.advice(on: at(8)).level, .rest)
        XCTAssertEqual(g.advice(on: at(9)).level, .go)
        XCTAssertEqual(pained(nil, marked: true).advice(on: at(6)).reason, "Douleur notée il y a peu")
    }

    // Une séance générée n'est plus jamais changée ensuite : aucune ne doit solliciter la zone.
    func testMarkedKneePainIsNeverLoaded() {
        let g = pained(.knee, marked: true)
        for choice in [ActivityChoice.run, .stairs, .martial, .strength] {
            let p = g.propose(choice, on: at(6))
            XCTAssertNil(p.session.run, choice.label)
            XCTAssertNil(p.session.circuit, choice.label)
            XCTAssertEqual(p.intensityLabel, "facile")
            XCTAssertFalse((p.session.strength?.exercises ?? []).contains { $0.name == "Mobilité des hanches" })
        }
    }

    func testMarkedShoulderPainSparesTheShoulderButAllowsRunning() {
        let g = pained(.shoulder, marked: true)
        XCTAssertEqual(g.advice(on: at(6)).level, .easyOnly, "une épaule n'empêche pas de courir")
        XCTAssertNotNil(g.propose(.run, on: at(6)).session.run)
        let names = (g.propose(.strength, on: at(6)).session.strength?.exercises ?? []).map(\.name)
        XCTAssertFalse(names.isEmpty)
        XCTAssertFalse(names.contains { $0.contains("Gainage") || $0.contains("Pompes") }, "\(names)")
    }

    // Une gêne : footing raccourci, comme après une séance. Le quatrième jour, il reprend sa durée.
    func testDiscomfortShortensTheRun() {
        let g = pained(.calf, marked: false)
        XCTAssertEqual(g.advice(on: at(6)).level, .easyOnly)
        XCTAssertEqual(g.advice(on: at(6)).reason, "Gêne notée il y a peu (mollet, achille)")
        XCTAssertEqual(g.propose(.run, on: at(6), minutes: 40).session.plannedMinutes, 30, "−30 %, arrondi aux 5 min")
        XCTAssertEqual(g.propose(.run, on: at(9), minutes: 40).session.plannedMinutes, 40)
    }

    // L'avis repasse au vert après 3 jours, mais la zone reste ménagée une semaine : pas d'escaliers sur ce genou.
    func testMarkedPainSparesTheZoneForAWeek() {
        let g = pained(.knee, marked: true)
        XCTAssertEqual(g.advice(on: at(11)).level, .go)
        XCTAssertEqual(g.propose(.stairs, on: at(11)).session.title, SessionKind.easyRun.label)
        XCTAssertEqual(g.propose(.stairs, on: at(11)).reason, "Douleur récente (genou)")
        XCTAssertNotEqual(g.propose(.stairs, on: at(13)).session.title, SessionKind.easyRun.label)
    }

    // Chaque zone × chaque activité : le lendemain, rien ne sollicite la zone ; cinq jours après, rien de dur dessus.
    func testMarkedPainNeverLoadsItsZone() {
        for zone in BodyZone.allCases {
            let g = pained(zone, marked: true)
            for choice in [ActivityChoice.run, .stairs, .martial, .strength] {
                let next = g.propose(choice, on: at(6)), later = g.propose(choice, on: at(10))
                XCTAssertTrue(!SessionGenerator.stresses(next.session, zone) || next.session.coachNote?.hasPrefix("Sans impact") == true,
                              "\(zone) \(choice.label)")
                XCTAssertTrue(!SessionGenerator.stresses(later.session, zone) || SessionGenerator.isEasyVersion(later.session),
                              "\(zone) \(choice.label), 5 jours après")
                let names = (next.session.strength?.exercises ?? []).map(\.name)
                if zone == .hamstring || zone == .hip { XCTAssertFalse(names.contains("Pont fessier"), "\(zone) \(choice.label)") }
            }
        }
    }

    // Déjà version facile : la douleur récente ne la raccourcit pas une seconde fois.
    func testHealingZoneDoesNotShortenTwice() {
        var g = pained(.ankle, marked: true)
        g.sessions = [quality("q", 11)]
        let hurt = g.propose(.martial, on: at(10))
        g.pains = []
        XCTAssertEqual(hurt.session.plannedMinutes, g.propose(.martial, on: at(10)).session.plannedMinutes)
        XCTAssertTrue(hurt.isGentle)
    }

    func testEasyVersionTomorrowIsNotAKeySession() {
        var circuit = quality("q", 7)
        circuit.coachNote = "Version facile : Squash la veille"
        XCTAssertEqual(generator([circuit]).advice(on: at(6)).level, .go)
    }

    // Lundi : la séance du jour compte dans cette semaine, pas dans celle d'avant.
    func testMondaySessionCountsInItsOwnWeek() {
        var g = generator([])
        g.today = at(4)
        g.loads = usualWeeks(minutes: 20, effort: 5)
        XCTAssertEqual(g.propose(.martial, on: at(4)).reason, "Semaine déjà bien remplie")
        g.loads = usualWeeks(minutes: 90, effort: 5)
        XCTAssertNil(g.propose(.martial, on: at(4)).reason)
    }

    func testFullWeekGivesCoreOnlyStrength() {
        var g = generator([quality("a", 4), quality("b", 7)])
        g.today = at(4)
        XCTAssertEqual(g.propose(.strength, on: at(10)).session.title, SessionGenerator.gentleTitle)
    }

    func testRepeatedPainAlwaysSaysToConsult() {
        var g = pained(.knee, marked: true)
        g.pains.append(.init(date: at(2), zone: .knee, marked: false))
        g.recovery = .veryLow
        XCTAssertEqual(g.advice(on: at(6)).level, .rest)
        XCTAssertEqual(g.advice(on: at(6)).reason, "Douleur (genou) notée deux fois, consulte si ça persiste")
        XCTAssertEqual(g.advice(on: at(10)).level, .easyOnly)
        XCTAssertEqual(g.advice(on: at(20)).level, .go, "la première date de plus de 14 jours")
    }

    func testMarkedPainWinsOverLowRecovery() {
        var g = pained(.knee, marked: true)
        g.recovery = .low
        XCTAssertEqual(g.advice(on: at(6)).level, .rest)
    }

    func testOtherSportYesterdayOrSameDayAdvisesEasy() {
        var g = generator([])
        g.today = at(6)
        g.hardSports = [key(5): "Squash"]
        XCTAssertEqual(g.advice(on: at(5)).reason, "Squash le même jour")
        XCTAssertEqual(g.advice(on: at(6)).reason, "Squash la veille")
        XCTAssertEqual(g.advice(on: at(6)).level, .easyOnly)
        XCTAssertEqual(g.advice(on: at(7)).level, .go)
        g.hardSports = [:]
        g.legSports = [key(5): "Vélo"]
        XCTAssertEqual(g.advice(on: at(6)).reason, "Vélo la veille")
    }

    func testVeryTiredAdvisesEasyThatDayAndTheNext() {
        var g = generator([])
        g.today = at(6)
        g.tiredDays = [key(5)]
        XCTAssertEqual(g.advice(on: at(6)).reason, "Très fatigué la veille")
        XCTAssertEqual(g.advice(on: at(7)).level, .go)
    }

    func testLongRunYesterdayAdvisesEasy() {
        var long = easy("l", 5, minutes: 80)
        long.title = "Sortie longue"
        var g = generator([long])
        g.today = at(6)
        XCTAssertEqual(g.advice(on: at(6)).level, .go, "pas faite")
        g.doneIds = ["l"]
        XCTAssertEqual(g.advice(on: at(6)).reason, "Sortie longue hier")
        g.replacedIds = ["l"]
        XCTAssertEqual(g.advice(on: at(6)).level, .go, "un autre sport à la place")
    }

    // Risque et charge : cette semaine. Fatigue : aussi les deux jours qui viennent, même après dimanche.
    func testCautionThisWeekAndFatigueTheNextDays() {
        var g = generator([])
        g.today = at(10)
        g.caution = "Semaine dernière très chargée"
        XCTAssertEqual(g.advice(on: at(10)).reason, "Semaine dernière très chargée")
        XCTAssertEqual(g.advice(on: at(11)).level, .go)
        g.fatigue = "Fatigue élevée en ce moment"
        XCTAssertEqual(g.advice(on: at(12)).reason, "Fatigue élevée en ce moment")
        XCTAssertEqual(g.advice(on: at(13)).level, .go)
    }

    func testHardDaysReachedMakeTheSessionEasy() {
        // Deux jours durs loin du dimanche : l'avis du jour est bon, mais la semaine a son compte.
        var g = generator([quality("a", 4), quality("b", 7)])
        g.today = at(4)
        XCTAssertEqual(g.advice(on: at(10)).level, .go)
        let martial = g.propose(.martial, on: at(10))
        XCTAssertTrue(martial.isGentle)
        XCTAssertEqual(martial.level, .easyOnly)
        XCTAssertEqual(martial.reason, "Déjà 2 jours exigeants cette semaine")
        // Un footing facile garde sa place.
        XCTAssertNil(g.propose(.run, on: at(10)).reason)
        g.sessions.removeLast()
        XCTAssertFalse(g.propose(.martial, on: at(10)).isGentle, "il reste une place")
    }

    // Le squash compte comme un jour dur ; une séance remplacée ou une version facile, non.
    func testHardDaysCountWhatWasReallyDone() {
        var g = generator([quality("a", 7)])
        g.today = at(7)
        g.hardSports = [key(4): "Squash"]
        XCTAssertEqual(g.propose(.martial, on: at(10)).reason, "Déjà 2 jours exigeants cette semaine")
        g.replacedIds = ["a"]
        XCTAssertFalse(g.propose(.martial, on: at(10)).isGentle)
        var calm = generator([quality("a", 4), quality("b", 7)])
        calm.today = at(4)
        calm.sessions[1].coachNote = "Version facile : Squash la veille"
        XCTAssertFalse(calm.propose(.martial, on: at(10)).isGentle)
        XCTAssertEqual(calm.advice(on: at(8)).level, .go, "pas dure non plus la veille")
    }

    func testFullWeekMakesTheSessionEasyAndTheRunShorter() {
        var g = generator([])
        g.today = at(6)
        // Semaines à 300, déjà 300 cette semaine : un circuit dur dépasse le seuil du lundi (1,3).
        g.loads = usualWeeks(minutes: 60, effort: 5) + [LoadItem(date: at(5), minutes: 60, effort: 5)]
        let p = g.propose(.martial, on: at(6))
        XCTAssertEqual(p.level, .easyOnly)
        XCTAssertEqual(p.reason, "Semaine déjà bien remplie")
        // Déjà 480 : même un footing se raccourcit, jamais sous 20 min.
        g.loads[4] = LoadItem(date: at(5), minutes: 96, effort: 5)
        XCTAssertEqual(g.propose(.run, on: at(6), minutes: 45).session.plannedMinutes, 20)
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
        XCTAssertEqual(g.runCap(on: at(6)), 65, "aucune course connue : le plan")
        g.loads = [LoadItem(date: at(3), minutes: 30, effort: 3, isRun: true)]
        XCTAssertEqual(g.runCap(on: at(6)), 33)
        // Cinq semaines sans courir : reprise en douceur, pas les 60 min prévues.
        g.loads = [LoadItem(date: cal.date(byAdding: .day, value: -36, to: at(6))!, minutes: 60, effort: 3, isRun: true)]
        XCTAssertEqual(g.runCap(on: at(6)), 30)
    }

    // Ce que l'app sait vraiment : douleur et fatigue notées, autres sports lus dans Santé.
    @MainActor
    func testStoreGivesWhatItKnows() throws {
        let store = try IsolatedStore(self).store
        let start = Date.now.addingTimeInterval(-3 * 3_600)
        store.setHealthActivitiesForTesting([
            HealthActivity(id: "s", start: start, end: start.addingTimeInterval(3_600), kind: "squash", durationSec: 3_600,
                           distanceKm: nil, avgHR: nil, sourceName: "Autre app", sourceBundleId: "com.example.autre")
        ])
        let g = store.sessionGenerator()
        XCTAssertEqual(Array(g.hardSports.values), ["Squash"])
        XCTAssertEqual(g.loads.count, 1)
        XCTAssertNil(g.fatigue)
        XCTAssertNil(g.caution)
    }
}
