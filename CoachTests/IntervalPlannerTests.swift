// IntervalPlannerTests.swift — #168, lot 2 : intervalles dynamiques. Une règle = un test. Données fictives.

import XCTest
@testable import Coach

final class IntervalPlannerTests: XCTestCase {
    private let cal = Calendar.current
    private var monday: Date { cal.date(from: DateComponents(year: 2030, month: 3, day: 4))! }
    private var now: Date { cal.date(from: DateComponents(year: 2030, month: 3, day: 5, hour: 8))! }  // mardi
    private var week: DateInterval { DateInterval(start: monday, duration: 7 * 86_400) }

    private func step(_ sec: Double, _ purpose: String, zone: Int? = nil) -> RunStep {
        RunStep(purpose: purpose, goal: StepGoal(type: "time", value: sec, unit: "s"),
                alert: zone.map { StepAlert(type: "hrZone", zone: $0) })
    }

    /// Intervalles longs du plan : `reps` × 4 min, 2 min de trot, échauffement 15 min, retour au calme 10 min.
    private func long(_ id: String, _ day: Int, reps: Int = 4) -> PlannedSession {
        let d = cal.date(byAdding: .day, value: day, to: monday)!
        let warm = RunStep(purpose: nil, goal: StepGoal(type: "time", value: 15, unit: "min"), alert: StepAlert(type: "hrZone", zone: 2))
        let cool = RunStep(purpose: nil, goal: StepGoal(type: "time", value: 10, unit: "min"), alert: nil)
        return PlannedSession(id: id, date: Day.key(d), type: .run, title: "Intervalles longs",
                              run: RunWorkout(warmup: warm, blocks: [RunBlock(iterations: reps, steps: [
                                  step(240, "work", zone: 4), step(120, "recovery")])], cooldown: cool))
    }

    private func easy(_ id: String, _ day: Int, minutes: Double) -> PlannedSession {
        let d = cal.date(byAdding: .day, value: day, to: monday)!
        return PlannedSession(id: id, date: Day.key(d), type: .run, title: "Footing",
                              run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
                                  RunStep(purpose: "work", goal: StepGoal(type: "time", value: minutes, unit: "min"), alert: nil)])]))
    }

    /// Dernière séance d'intervalles longs faite il y a 5 jours : 4 × 4 min (16 min d'effort).
    private func done(rpe: Int?, fraction: Double? = nil, pain: SessionPain? = nil, work: Double = 16,
                      family: IntervalFamily = .long, rung: Int? = nil, daysAgo: Double = 5) -> IntervalResult {
        IntervalResult(date: now.addingTimeInterval(-daysAgo * 86_400), family: family, workMinutes: work, rung: rung,
                       rpe: rpe, doneFraction: fraction, anyPain: pain != nil)
    }

    private var week4: [PlannedSession] {
        [long("q", 3), easy("a", 1, minutes: 50), easy("b", 4, minutes: 50), easy("c", 6, minutes: 90)]
    }

    private func adjust(_ sessions: [PlannedSession], _ history: [IntervalResult],
                        _ signals: IntervalSignals = IntervalSignals()) -> [String: PlannedSession] {
        IntervalPlanner.adjusted(sessions: sessions, history: history, signals: signals, isDone: { _ in false },
                                 declined: [], week: week, firstDay: cal.startOfDay(for: now), untouchable: [], now: now)
    }

    private func work(_ s: PlannedSession?) -> Double { s.flatMap { IntervalPlanner.workMinutes(of: $0) } ?? 0 }

    // MARK: Règles

    func testChaqueEchelleMonteParPetitsCransJusquAuPlafond() {
        let caps: [IntervalFamily: Double] = [.short: 24, .long: 25, .threshold: 40, .climbs: 15, .hills: 10, .freeClimbs: 14, .continuousClimbs: 60]
        for f in IntervalFamily.allCases {
            let l = IntervalPlanner.ladder(f)
            XCTAssertEqual(l.last?.workMinutes ?? 0, caps[f]!, accuracy: 0.01, "\(f)")
            for (a, b) in zip(l, l.dropFirst()) {
                XCTAssertGreaterThanOrEqual(b.workMinutes, a.workMinutes, "\(f) : jamais moins d'effort au cran suivant")
                XCTAssertLessThanOrEqual(b.workMinutes, a.workMinutes * (f == .freeClimbs ? 1.34 : 1.30), "\(f) : cran trop grand")
            }
        }
    }

    func testReussieUnCranAuDessus() {
        let c = adjust(week4, [done(rpe: 8)])
        XCTAssertEqual(work(c["q"]), 18, accuracy: 0.01)  // 4 × 4 min → 4 × 4 min 30 : un seul levier
        XCTAssertEqual(c["q"]?.run?.blocks.first?.iterations, 4)
        XCTAssertEqual(c["q"]?.coachNote, IntervalPlanner.upNote)
    }

    // #169 : un footing raccourci par le plafond de la plus longue sortie ne peut plus justifier une hausse.
    func testPartFacileCompteeApresLePlafondDeSortie() {
        let sessions = [long("q", 3), easy("a", 5, minutes: 60)]
        func decide(longest: Double) -> LoadDecision {
            LoadPlanner.decide(items: [LoadItem(date: now.addingTimeInterval(-6 * 86_400), minutes: longest, effort: 3, isRun: true)],
                               sessions: sessions, isDone: { _ in false }, intervals: [done(rpe: 8)], now: now)
        }
        XCTAssertEqual(work(decide(longest: 60).changed["q"]), 18, accuracy: 0.01, "footing entier : hausse")
        let short = decide(longest: 15)
        XCTAssertEqual(short.changed["a"]?.plannedMinutes, 16)
        XCTAssertNil(short.changed["q"], "49 + 16 min de course : 18 min dures dépasseraient 25 %")
    }

    func testEnFormeDeuxCrans() {
        let c = adjust(week4, [done(rpe: 7)], IntervalSignals(formAhead: true))
        XCTAssertEqual(work(c["q"]), 20, accuracy: 0.01)  // 4 × 4 min → 4 × 5 min : deux crans
        XCTAssertEqual(c["q"]?.run?.blocks.first?.steps.first?.goal.value, 300)
    }

    func testTropFacileDeuxCrans() {
        XCTAssertEqual(work(adjust(week4, [done(rpe: 6)])["q"]), 20, accuracy: 0.01, "6 ou moins : deux crans")
        XCTAssertEqual(work(adjust(week4, [done(rpe: 7)])["q"]), 18, accuracy: 0.01)
        var signals = IntervalSignals()
        signals.singleRung = true
        XCTAssertEqual(work(adjust(week4, [done(rpe: 6)], signals)["q"]), 18, accuracy: 0.01, "à surveiller : un seul cran")
    }

    func testRisqueASurveillerLaisseMonterLIntensite() {
        func decide(_ risk: RiskLevel) -> LoadDecision {
            LoadPlanner.decide(items: [], sessions: week4, isDone: { _ in false }, risk: risk, intervals: [done(rpe: 6)], now: now)
        }
        XCTAssertEqual(work(decide(.elevated).changed["q"]), 18, accuracy: 0.01, "le volume est retenu, l'intensité monte d'un cran")
        XCTAssertNil(decide(.high).changed["q"], "risque élevé : la séance du plan, sans hausse")
    }

    func testUneSemaineLegereNEffacePasLeNiveau() {
        // 4 × 4 min 30 réussi, puis 2 × 4 min en semaine légère : on retrouve 4 × 4 min 30, sans cran de plus.
        let light = done(rpe: 5, work: 8), before = done(rpe: 8, work: 18, daysAgo: 12)
        XCTAssertEqual(work(adjust(week4, [before, light])["q"]), 18, accuracy: 0.01)
        // Un seul cran permis : jamais au-dessus de la séance du plan (16 min).
        var signals = IntervalSignals()
        signals.singleRung = true
        XCTAssertNil(adjust(week4, [before, light], signals)["q"])
        // Tenu à fond (10) : pas un niveau acquis.
        XCTAssertLessThan(work(adjust(week4, [done(rpe: 10, work: 18, daysAgo: 12), light])["q"]), 18)
        // Raté entre-temps : l'ancien niveau ne revient pas d'un coup.
        let failed = done(rpe: 11, work: 18, daysAgo: 9)
        XCTAssertLessThan(work(adjust(week4, [before, failed, light])["q"]), 18)
    }

    func testAffutageJamaisDeRetourAPleineCharge() {
        // 2e semaine d'affûtage : 115 min de course après 190, la séance légère d'avant réussie. Celle du plan reste.
        let before = [easy("x", -6, minutes: 95), easy("y", -2, minutes: 95)]
        let taper = before + [long("q", 3, reps: 2), easy("a", 1, minutes: 40), easy("b", 5, minutes: 38)]
        XCTAssertNil(adjust(taper, [done(rpe: 7, work: 24, daysAgo: 20), done(rpe: 6, work: 8)])["q"])
    }

    func testRetrouverSonNiveauSansBondDePlusDeTrentePourCent() {
        // 4 × 4 min réussis, 25 min tenues avant : au plus 16 × 1,3 = 20,8 min.
        XCTAssertEqual(work(adjust(week4, [done(rpe: 8, work: 25, daysAgo: 20), done(rpe: 7)])["q"]), 20, accuracy: 0.01)
    }

    func testVingtHuitJoursEntreDeuxSeances() {
        XCTAssertEqual(work(adjust(week4, [done(rpe: 8, daysAgo: 26)])["q"]), 18, accuracy: 0.01)
        XCTAssertNil(adjust(week4, [done(rpe: 8, daysAgo: 30)])["q"], "trop ancien : la séance du plan")
    }

    func testJusteMemeNiveau() {
        XCTAssertNil(adjust(week4, [done(rpe: 10)])["q"], "même contenu que le plan : rien ne change")
        XCTAssertNil(adjust(week4, [done(rpe: nil)])["q"], "sans ressenti : même niveau")
    }

    func testRateeUnCranEnDessous() {
        XCTAssertEqual(work(adjust(week4, [done(rpe: 9, fraction: 0.75)])["q"]), 14, accuracy: 0.01)
        XCTAssertEqual(work(adjust(week4, [done(rpe: 11)])["q"]), 14, accuracy: 0.01)
        let c = adjust(week4, [done(rpe: 7, pain: SessionPain(zone: "calf", marked: true))])
        XCTAssertEqual(c["q"]?.coachNote, IntervalPlanner.downNote)
    }

    func testPasDeHausseSiFreinOuFatigue() {
        XCTAssertNil(adjust(week4, [done(rpe: 7)], IntervalSignals(formAhead: true, noIncrease: true))["q"])
    }

    func testGeneLegereCompteCommeRatee() {
        let c = adjust(week4, [done(rpe: 7, pain: SessionPain(zone: "calf", marked: false))])
        XCTAssertEqual(work(c["q"]), 14, accuracy: 0.01)
    }

    func testSeanceDuPlanEnMinutesPasReecrite() {
        // Format du plan généré (4 min, unité « min ») : même niveau → la séance ne change pas.
        var q = long("q", 3)
        q.run?.blocks[0].steps[0].goal = StepGoal(type: "time", value: 4, unit: "min")
        q.run?.blocks[0].steps[1].goal = StepGoal(type: "time", value: 2, unit: "min")
        XCTAssertEqual(IntervalPlanner.exactRung(.long, of: q), 4)
        XCTAssertNil(adjust([q] + week4.dropFirst(), [done(rpe: 10)])["q"])
    }

    func testSeanceAuKmJamaisTouchee() {
        var q = long("q", 3)
        q.run?.blocks[0].steps[0].goal = StepGoal(type: "distance", value: 1000, unit: "m")
        XCTAssertNil(adjust([q] + week4.dropFirst(), [done(rpe: 7)])["q"])
    }

    func testEchauffementAuKmJamaisTouche() {
        var q = long("q", 3)
        q.run?.warmup = RunStep(purpose: nil, goal: StepGoal(type: "distance", value: 3, unit: "km"), alert: nil)
        XCTAssertNil(adjust([q] + week4.dropFirst(), [done(rpe: 7)])["q"])
    }

    func testEffortAuKmCompteDansLaPartDure() {
        // 4 × 1 000 m en zone 4 (≈ 24 min estimées) : la part dure est déjà haute, les longs ne montent pas.
        var k = long("k", 5)
        k.title = "Fractionné"
        k.run?.blocks[0].steps[0].goal = StepGoal(type: "distance", value: 1000, unit: "m")
        XCTAssertEqual(IntervalPlanner.hardMinutes(of: k), 24, accuracy: 0.01)
        XCTAssertNil(adjust([long("q", 3), k, easy("a", 1, minutes: 60)], [done(rpe: 7)])["q"])
    }

    func testDureeDeSeanceDesReglagesRespectee() {
        // 15 + 10 min d'échauffement et retour au calme : 4 × 4 min 30 / 2 min (26 min) dépasse 50 min.
        XCTAssertNil(adjust(week4, [done(rpe: 7)], IntervalSignals(sessionMinutes: 50))["q"])
        XCTAssertNotNil(adjust(week4, [done(rpe: 7)], IntervalSignals(sessionMinutes: 60))["q"])
    }

    func testHistoriqueAncien() {
        XCTAssertNil(adjust(week4, [done(rpe: 7, daysAgo: 30)])["q"], "plus de 21 jours : pas de hausse")
        XCTAssertEqual(work(adjust(week4, [done(rpe: 7, daysAgo: 60)])["q"]), 14, accuracy: 0.01, "plus de 42 jours : un cran en dessous")
    }

    func testForteHausseDeVolumeRetientLIntensite() {
        XCTAssertNil(adjust(week4, [done(rpe: 7)], IntervalSignals(formAhead: true, volumeFactor: 1.25))["q"])
        XCTAssertEqual(work(adjust(week4, [done(rpe: 7)], IntervalSignals(formAhead: true, volumeFactor: 1.15))["q"]), 18,
                       accuracy: 0.01, "un seul cran")
    }

    func testSansReussiteJamaisAuDessusDuPlan() {
        // Dernière faite à 4 × 5 min, ressentie dure : le plan (4 × 4 min) reste.
        XCTAssertNil(adjust(week4, [done(rpe: 10, work: 20)])["q"])
    }

    func testSemaineLegereParRapportAuPlanPrecedent() {
        let before = long("p", -4)  // semaine d'avant : 4 × 4 min
        XCTAssertNil(adjust([before, long("q", 3, reps: 3)] + week4.dropFirst(), [done(rpe: 7)])["q"])
    }

    func testCransDeMemeEffortReconnusParLeContenu() {
        // Tempo continu de 40 min (cran le plus haut au seuil) raté : 4 × 10 min, récupération 1 min 30.
        var t = easy("q", 3, minutes: 40)
        t.title = "Tempo"
        t.run?.blocks[0].steps[0].alert = StepAlert(type: "hrZone", zone: 4)
        let c = adjust([t] + week4.dropFirst(), [done(rpe: 11, work: 40, family: .threshold, rung: 8)])
        XCTAssertEqual(c["q"]?.run?.blocks.first?.steps.last?.goal.value, 90)
        XCTAssertEqual(c["q"]?.coachNote, IntervalPlanner.downNote)
    }

    func testConsignesDuPlanGardees() {
        var q = long("q", 3)
        q.notes = "Sur piste."
        let c = adjust([q] + week4.dropFirst(), [done(rpe: 7)])
        XCTAssertTrue(c["q"]?.notes?.contains("Sur piste.") ?? false)
        XCTAssertTrue(c["q"]?.notes?.contains("4 × 4 min 30") ?? false)
    }

    func testAuMoinsTroisQuartsEnFacile() {
        // Semaine courte (49 + 20 min de course) : 4 × 4 min 30 dépasserait 25 % du temps en effort.
        let sessions = [long("q", 3), easy("a", 1, minutes: 20)]
        XCTAssertNil(adjust(sessions, [done(rpe: 7)])["q"])
    }

    func testSemaineLegereDuPlanGardee() {
        // Le plan prévoit 2 × 4 min (semaine de récupération) alors que la dernière en faisait 4 : rien ne change.
        XCTAssertNil(adjust([long("q", 3, reps: 2)] + week4.dropFirst(), [done(rpe: 7)])["q"])
    }

    func testPremiereSeanceDeLaFamilleTelleQueLePlan() {
        XCTAssertNil(adjust(week4, [done(rpe: 7, family: .short)])["q"])
    }

    func testEchauffementEtRetourAuCalmeGardes() {
        let q = adjust(week4, [done(rpe: 7)])["q"]
        XCTAssertEqual(q?.run?.warmup, long("q", 3).run?.warmup)
        XCTAssertEqual(q?.run?.cooldown, long("q", 3).run?.cooldown)
    }

    func testSeriesDIntervallesCourts() {
        var s = long("q", 3)
        s.title = "Intervalles courts"
        let c = adjust([s] + week4.dropFirst(), [done(rpe: 7, work: 8, family: .short)])
        // 2 × 8 × 30 s → 2 × 9 × 30 s : deux blocs de répétitions séparés par 3 min.
        XCTAssertEqual(c["q"]?.run?.blocks.map(\.iterations), [9, 1, 9])
        XCTAssertEqual(work(c["q"]), 9, accuracy: 0.01)
    }

    func testJamaisLeJourMemeNiUneSeanceDejaChangee() {
        var today = long("q", 1)
        today.id = "t"
        let first = IntervalPlanner.adjusted(sessions: [today] + week4, history: [done(rpe: 7)], signals: IntervalSignals(),
                                             isDone: { _ in false }, declined: [], week: week,
                                             firstDay: cal.date(byAdding: .day, value: 2, to: monday)!,
                                             untouchable: ["q"], now: now)
        XCTAssertTrue(first.isEmpty)
    }

    func testSeanceTestEtFootingJamaisTouches() {
        var t = long("q", 3)
        t.title = "Séance test"
        XCTAssertNil(IntervalFamily.of(t))
        XCTAssertNil(IntervalFamily.of(easy("a", 1, minutes: 40)))
    }

    func testBrancheDansLeMoteurDeCharge() {
        let d = LoadPlanner.decide(items: [], sessions: week4, isDone: { _ in false }, intervals: [done(rpe: 7)], now: now)
        XCTAssertEqual(d.changed["q"]?.coachNote, IntervalPlanner.upNote)
        let braked = LoadPlanner.decide(items: [], sessions: week4, isDone: { _ in false }, brake: true,
                                        intervals: [done(rpe: 7)], now: now)
        XCTAssertNotEqual(braked.changed["q"]?.coachNote, IntervalPlanner.upNote)
    }

    func testVitesseQuiStagneCranDoubleSousGardeFous() {
        func next(work: Double, rpe: Int?, _ s: IntervalSignals = IntervalSignals(stalls: true)) -> Int? {
            let now = Date(timeIntervalSince1970: 1_900_000_000)
            let r = IntervalResult(date: now.addingTimeInterval(-7 * 86_400), family: .long, workMinutes: work, rpe: rpe, doneFraction: 1, anyPain: false)
            return IntervalPlanner.nextRung(.long, history: [r], signals: s, now: now)?.index
        }
        XCTAssertEqual(next(work: 14, rpe: 8), 5, "14 → 18 min : + 29 %, deux crans")
        XCTAssertEqual(next(work: 14, rpe: 9), 4, "séance dure : un cran")
        XCTAssertEqual(next(work: 8, rpe: 7), 1, "8 → 12 min : + 50 %, un seul cran")
        XCTAssertEqual(next(work: 14, rpe: 8, IntervalSignals(stalls: true, noIncrease: true)), 3, "frein : pas de hausse")
    }
}
