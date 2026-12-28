// ProgressionModelTests.swift — #168 : modèle de progression appris. Une règle = un test. Données fictives.
// Sportifs fictifs : charges et indices de forme générés à partir de réglages connus, que le modèle doit retrouver.

import XCTest
@testable import Coach

final class ProgressionModelTests: XCTestCase {
    private let cal = Calendar.current
    private var start: Date { cal.date(from: DateComponents(year: 2030, month: 1, day: 7))! }  // un lundi

    private func date(_ day: Int, hour: Int = 12) -> Date {
        cal.date(byAdding: .hour, value: day * 24 + hour, to: start)!
    }

    private func run(_ day: Int, minutes: Double, km: Double?, hr: Double?) -> HealthActivity {
        HealthActivity(id: "r\(day)", start: date(day), end: date(day).addingTimeInterval(minutes * 60), kind: "running",
                       durationSec: minutes * 60, distanceKm: km, avgHR: hr, sourceName: "Autre app",
                       sourceBundleId: "com.example.autre")
    }

    /// Charges par jour d'un sportif fictif : 3 séances par semaine, charge qui monte puis se stabilise.
    private func loads(days: Int) -> [Double] {
        (0..<days).map { d in
            guard [0, 2, 5].contains(d % 7) else { return 0 }
            let week = Double(d / 7)
            return 200 + 15 * min(week, 10) + (d % 7 == 5 ? 100 : 0)
        }
    }

    private func truth(_ k1: Double = 0.004, _ k2: Double = 0.012, tau1: Double = 42, tau2: Double = 7) -> ProgressionParams {
        ProgressionParams(base: 100, k1: k1, k2: k2, tau1: tau1, tau2: tau2, stage: 2, samples: 0, reference: 1, quality: 1)
    }

    /// Indices de forme exacts tous les 3 jours à partir du jour 14.
    private func samples(_ p: ProgressionParams, _ loads: [Double]) -> [FormSample] {
        let f = ProgressionModel.component(loads, tau: p.tau1), g = ProgressionModel.component(loads, tau: p.tau2)
        return stride(from: 14, to: loads.count, by: 3).map { d in
            FormSample(date: date(d), index: ProgressionModel.predict(p, fitness: f[d], fatigue: g[d]))
        }
    }

    // MARK: Indice de forme

    func testIndiceDeForme() {
        // 10 km en 50 min (200 m/min) à 150 bpm.
        XCTAssertEqual(ProgressionModel.rawIndex(run(0, minutes: 50, km: 10, hr: 150)) ?? 0, 200.0 / 150, accuracy: 1e-9)
    }

    func testIndiceSeulementPourLesFootingsUtilisables() {
        XCTAssertNil(ProgressionModel.rawIndex(run(0, minutes: 15, km: 3, hr: 140)), "moins de 20 min")
        XCTAssertNil(ProgressionModel.rawIndex(run(0, minutes: 50, km: 10, hr: nil)), "sans FC")
        XCTAssertNil(ProgressionModel.rawIndex(run(0, minutes: 50, km: nil, hr: 140)), "sans distance")
        XCTAssertNil(ProgressionModel.rawIndex(run(0, minutes: 60, km: 4, hr: 140)), "allure au-delà de 9:00/km (marche)")
        XCTAssertNil(ProgressionModel.rawIndex(run(0, minutes: 90, km: 15, hr: 150)), "plus de 75 min : dérive cardiaque")
        XCTAssertNil(ProgressionModel.rawIndex(run(0, minutes: 50, km: 10, hr: 80)), "FC impossible (capteur)")
        XCTAssertNil(ProgressionModel.rawIndex(run(0, minutes: 30, km: 9, hr: 170)), "allure sous 4:00/km (fractionné)")
        var bike = run(0, minutes: 60, km: 25, hr: 130)
        bike.kind = "cycling"
        XCTAssertNil(ProgressionModel.rawIndex(bike), "pas une course")
    }

    func testIndiceAberrantEcarte() {
        let values = [1.30, 1.32, 1.31, 1.29, 1.33, 1.30, 2.10]
        let list = values.enumerated().map { i, v in run(i, minutes: 50, km: 10, hr: 200 / v) }
        let kept = ProgressionModel.rawSamples(list, excluded: [])
        XCTAssertEqual(kept.count, 6, "2,10 est à plus de 3 écarts médians")
    }

    func testPicEcarteMemeSiLesAutresIndicesSontEgaux() {
        let values = [1.30, 1.30, 1.30, 1.30, 1.30, 2.10]
        let list = values.enumerated().map { i, v in run(i, minutes: 50, km: 10, hr: 200 / v) }
        XCTAssertEqual(ProgressionModel.rawSamples(list, excluded: []).count, 5)
    }

    func testCoursesDeQualiteExclues() {
        let list = [run(0, minutes: 40, km: 8, hr: 150), run(2, minutes: 40, km: 8, hr: 160)]
        XCTAssertEqual(ProgressionModel.rawSamples(list, excluded: ["r2"]).count, 1)
    }

    func testNiveauDeDepartEstLaMedianeDesPremiersFootings() {
        let raw = [1.0, 1.4, 1.2, 1.1, 1.3, 2.0].enumerated().map { FormSample(date: date($0.offset), index: $0.element) }
        XCTAssertEqual(ProgressionModel.reference(raw), 1.2, "médiane des 5 premiers, le 6e ne compte pas")
    }

    // MARK: Forme et fatigue

    func testFormeEtFatigueSEffacent() {
        let c = ProgressionModel.component([100, 0, 0], tau: 7)
        XCTAssertEqual(c.count, 4)
        XCTAssertEqual(c[0], 0, "rien avant la première séance")
        XCTAssertEqual(c[1], 100 * exp(-1.0 / 7), accuracy: 1e-9)
        XCTAssertEqual(c[3], 100 * exp(-3.0 / 7), accuracy: 1e-9)
    }

    func testChargesParJour() {
        let items = [LoadItem(date: date(0), minutes: 40, effort: 5), LoadItem(date: date(0, hour: 18), minutes: 10, effort: 5),
                     LoadItem(date: date(2), minutes: 30, effort: 8)]
        XCTAssertEqual(ProgressionModel.dailyLoads(items, from: start, through: date(3), cal: cal), [250, 0, 240, 0])
    }

    // MARK: Apprentissage

    func testRetrouveLesReglagesDUnSportifFictif() throws {
        let l = loads(days: 120)
        let p = try XCTUnwrap(ProgressionModel.fit(loads: l, start: start, samples: samples(truth(), l), reference: 1,
                                                   now: date(120), cal: cal))
        XCTAssertEqual(p.stage, 2)
        XCTAssertEqual(p.tau1, 42)
        XCTAssertEqual(p.tau2, 7)
        XCTAssertEqual(p.k1, 0.004, accuracy: 1e-6)
        XCTAssertEqual(p.k2, 0.012, accuracy: 1e-6)
        XCTAssertEqual(p.base, 100, accuracy: 1e-3)
        XCTAssertEqual(p.quality, 1, accuracy: 1e-6, "données exactes : tout est expliqué")
        XCTAssertTrue(ProgressionModel.isReliable(p))
    }

    func testPasDeModeleSurMoinsDeTroisSemaines() {
        let l = loads(days: 40)
        let close = (0..<8).map { d in FormSample(date: date(14 + 2 * d), index: 100) }  // 14 jours d'écart
        XCTAssertNil(ProgressionModel.fit(loads: l, start: start, samples: close, reference: 1, now: date(40), cal: cal))
    }

    func testIndicesDesDeuxPremieresSemainesIgnores() {
        let l = loads(days: 60)
        let early = (0..<7).map { d in FormSample(date: date(2 * d), index: 100) }  // jours 0 à 12
        XCTAssertNil(ProgressionModel.fit(loads: l, start: start, samples: early, reference: 1, now: date(60), cal: cal))
    }

    func testRetrouveDAutresDureesDeFormeEtDeFatigue() throws {
        let l = loads(days: 150)
        let p = try XCTUnwrap(ProgressionModel.fit(loads: l, start: start, samples: samples(truth(0.003, 0.006, tau1: 60, tau2: 10), l),
                                                   reference: 1, now: date(150), cal: cal))
        XCTAssertEqual(p.tau1, 60)
        XCTAssertEqual(p.tau2, 10)
    }

    func testEtapeUnAvecPeuDIndices() throws {
        let l = loads(days: 40)
        let few = Array(samples(truth(0.004, 0.008), l).prefix(8))
        let p = try XCTUnwrap(ProgressionModel.fit(loads: l, start: start, samples: few, reference: 1, now: date(40), cal: cal))
        XCTAssertEqual(p.stage, 1, "moins de 15 indices : τ et rapport fixés")
        XCTAssertEqual(p.k2, 2 * p.k1, accuracy: 1e-12)
        XCTAssertEqual(p.k1, 0.004, accuracy: 1e-6, "données générées avec les valeurs de départ")
    }

    func testPasDeModeleAvecMoinsDeSixIndices() {
        let l = loads(days: 40)
        XCTAssertNil(ProgressionModel.fit(loads: l, start: start, samples: Array(samples(truth(), l).prefix(5)),
                                          reference: 1, now: date(40), cal: cal))
    }

    func testPasDeModeleSiLaFormeBaisseAvecLEntrainement() {
        // Indice qui baisse quand la charge monte : k1 négatif, rien n'est appris.
        let l = loads(days: 120)
        let p = ProgressionParams(base: 100, k1: -0.004, k2: 0, tau1: 42, tau2: 7, stage: 2, samples: 0, reference: 1, quality: 1)
        XCTAssertNil(ProgressionModel.fit(loads: l, start: start, samples: samples(p, l), reference: 1, now: date(120), cal: cal))
    }

    // MARK: Décision de la semaine

    private func steady(days: Int, daily: Double) -> [Double] { Array(repeating: daily, count: days) }

    func testSportifFraisEstPousseAuMaximum() {
        // Charge régulière depuis 12 semaines : de la marge sous le plafond de fatigue → +10 %.
        XCTAssertEqual(ProgressionModel.weeklyFactor(truth(0.004, 0.008), loads: steady(days: 84, daily: 50)), 1.10)
    }

    func testPasDeBaisseSansVraieFatigue() {
        // Fatigue qui pèse plus que la forme à 3 semaines (k2 = 3 × k1) : s'alléger paraît meilleur, mais la charge
        // habituelle reste sous le plafond → le coach garde la charge (#168, B).
        XCTAssertEqual(ProgressionModel.weeklyFactor(truth(), loads: steady(days: 84, daily: 50)), 1.0)
    }

    func testAucunChoixSousLePlafondDeFatigueRepliAuMinimum() {
        // 11 semaines faciles puis une semaine très chargée : la fatigue est au plus haut, le coach ne monte pas.
        let l = steady(days: 77, daily: 30) + steady(days: 7, daily: 90)
        let f = ProgressionModel.weeklyFactor(truth(0.004, 0.008), loads: l) ?? 2
        XCTAssertLessThan(f, 1.0)
    }

    func testAuDelaDeDixPourCentQuandLaFatigueLaissDeLaMarge() {
        // 11 semaines chargées puis une semaine légère : de la marge sous le plafond → plus de +10 %.
        let l = steady(days: 77, daily: 80) + steady(days: 7, daily: 40)
        XCTAssertGreaterThan(ProgressionModel.weeklyFactor(truth(0.004, 0.008), loads: l) ?? 0, 1.10)
    }

    func testAEgaliteLeChoixLePlusAmbitieux() {
        // Fatigue sans effet (k2 = 0) et gain minuscule : toutes les charges se valent → la plus haute.
        let p = ProgressionParams(base: 100, k1: 1e-9, k2: 0, tau1: 42, tau2: 7, stage: 1, samples: 6, reference: 1, quality: 1)
        XCTAssertEqual(ProgressionModel.weeklyFactor(p, loads: steady(days: 84, daily: 50)), 1.10)
    }

    func testSansCourseLaSemaineDernierePasDeDecision() {
        XCTAssertNil(ProgressionModel.weeklyFactor(truth(), loads: steady(days: 77, daily: 50) + steady(days: 7, daily: 0)))
    }

    // MARK: Entre deux lundis

    /// Indices exacts du sportif fictif, puis les derniers décalés de `shift` points.
    private func shifted(_ p: ProgressionParams, _ l: [Double], last: Int, by shift: Double) -> [FormSample] {
        var list = samples(p, l)
        for i in (list.count - last)..<list.count { list[i].index += shift }
        return list
    }

    func testSecondeChanceSiLesDeuxDerniersFootingsSontAuDessus() {
        let l = steady(days: 84, daily: 50)
        XCTAssertTrue(ProgressionModel.deservesMidweekPush(truth(), loads: l, start: start,
                                                           samples: shifted(truth(), l, last: 2, by: 3), cal: cal))
    }

    func testPasDeSecondeChanceSurUnSeulBonFooting() {
        let l = steady(days: 84, daily: 50)
        XCTAssertFalse(ProgressionModel.deservesMidweekPush(truth(), loads: l, start: start,
                                                            samples: shifted(truth(), l, last: 1, by: 3), cal: cal))
    }

    func testPasDeSecondeChanceSiLaFatigueEstAuPlusHaut() {
        // Semaine très chargée juste avant : fatigue des 7 derniers jours au-delà du plafond.
        let l = steady(days: 77, daily: 30) + steady(days: 7, daily: 120)
        XCTAssertFalse(ProgressionModel.deservesMidweekPush(truth(), loads: l, start: start,
                                                            samples: shifted(truth(), l, last: 2, by: 3), cal: cal))
    }

    func testFreinSiLeDernierFootingEstNettementSousLaPrevision() {
        let l = steady(days: 84, daily: 50)
        let list = shifted(truth(), l, last: 1, by: -4)
        let lastDay = list.last!.date
        XCTAssertTrue(ProgressionModel.needsBrake(truth(), loads: l, start: start, samples: list, now: lastDay, cal: cal))
        XCTAssertFalse(ProgressionModel.needsBrake(truth(), loads: l, start: start, samples: list,
                                                   now: lastDay.addingTimeInterval(5 * 86_400), cal: cal), "trop ancien")
        XCTAssertFalse(ProgressionModel.needsBrake(truth(), loads: l, start: start,
                                                   samples: shifted(truth(), l, last: 1, by: -2), now: lastDay, cal: cal))
    }

    func testFreinAllegeLaProchaineSeanceDure() {
        var q = easy("q", 3, minutes: 3)
        q.title = "Fractionné"
        q.run?.blocks[0].iterations = 6
        q.run?.blocks[0].steps[0].alert = StepAlert(type: "hrZone", zone: 4)
        let d = LoadPlanner.decide(items: history(), sessions: three40 + [q], isDone: { _ in false },
                                   progression: 1.10, brake: true, now: now)
        XCTAssertEqual(d.changed["q"]?.coachNote, LoadPlanner.heartBrakeNote)
        XCTAssertFalse(d.changed.values.contains { $0.coachNote == LoadPlanner.progressionUpNote }, "pas d'allongement")
    }

    private func interval(_ id: String, _ day: Int) -> PlannedSession {
        var q = easy(id, day, minutes: 3)
        q.title = "Fractionné"
        q.run?.blocks[0].iterations = 6
        q.run?.blocks[0].steps[0].alert = StepAlert(type: "hrZone", zone: 4)
        return q
    }

    func testFreinUneSeuleSeanceParSemaine() {
        // Le fractionné de mercredi, gardé (fait ou du jour), porte déjà la note du frein : vendredi ne bouge pas.
        var kept = interval("q1", 2)
        kept.coachNote = LoadPlanner.heartBrakeNote
        let d = LoadPlanner.decide(items: history(), sessions: three40 + [kept, interval("q2", 4)], isDone: { _ in false },
                                   progression: 1.10, brake: true, now: now)
        XCTAssertNil(d.changed["q2"])
    }

    func testFreinNeRallongePasUneSemaineQuiDevaitBaisser() {
        // Facteur du lundi à 0,85 (fatigue) : le frein garde la baisse.
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { _ in false },
                                   progression: 0.85, brake: true, now: now)
        XCTAssertFalse(d.changed.values.contains { $0.coachNote == LoadPlanner.progressionUpNote })
        XCTAssertTrue(d.changed.values.contains { $0.coachNote == LoadPlanner.progressionDownNote })
    }

    func testFreinNAllongeRienMemeSiLaSemaineEstPlusCourte() {
        // 120 min faites la semaine dernière, 90 min prévues : sans frein la progression allongerait.
        let short = ["a", "b", "c"].enumerated().map { easy($1, 1 + 2 * $0, minutes: 30) }
        let d = LoadPlanner.decide(items: history(), sessions: short, isDone: { _ in false },
                                   progression: 1.0, brake: true, now: now)
        XCTAssertFalse(d.changed.values.contains { $0.coachNote == LoadPlanner.progressionUpNote })
    }

    func testBaisseGardeeApresLaSeanceFreinee() {
        // Le fractionné freiné est fait : la baisse du lundi (0,85) s'applique toujours aux footings suivants.
        var done = interval("q", 1)
        done.coachNote = LoadPlanner.heartBrakeNote
        let d = LoadPlanner.decide(items: history(), sessions: three40 + [done], isDone: { $0 == "q" },
                                   progression: 0.85, brake: true, now: now)
        XCTAssertTrue(d.changed.values.contains { $0.coachNote == LoadPlanner.progressionDownNote })
    }

    func testRecuperationEnBaisseAucuneHausseDeVolume() {
        // #186 : récupération en baisse → pas d'allongement, même sous le volume de la semaine passée.
        let short = ["a", "b", "c"].enumerated().map { easy($1, 1 + 2 * $0, minutes: 30) }
        let d = LoadPlanner.decide(items: history(), sessions: short, isDone: { _ in false },
                                   progression: 1.0, noVolumeIncrease: true, now: now)
        XCTAssertFalse(d.changed.values.contains { $0.coachNote == LoadPlanner.progressionUpNote })
    }

    func testFreinDeRecuperationJamaisLeJourMeme() {
        // Nettement en baisse : la séance du jour passe par l'adaptation du jour, le frein vise la suivante.
        let d = LoadPlanner.decide(items: history(), sessions: three40 + [interval("q1", 1), interval("q2", 4)],
                                   isDone: { _ in false }, brake: true, brakeNote: LoadPlanner.recoveryBrakeNote, now: now)
        XCTAssertNil(d.changed["q1"])
        XCTAssertEqual(d.changed["q2"]?.coachNote, LoadPlanner.recoveryBrakeNote)
    }

    func testFreinIgnoreLeRenfoEtLaSortieFacile() {
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { _ in false }, brake: true, now: now)
        XCTAssertFalse(d.changed.values.contains { $0.coachNote == LoadPlanner.heartBrakeNote })
    }

    func testFreinVoitUnFootingTresMauvais() {
        // Dernier footing à −10 % : écarté des indices du modèle, mais gardé pour le frein.
        let acts = (0..<10).map { i -> HealthActivity in
            HealthActivity(id: "r\(i)", start: date(2 * i), end: date(2 * i).addingTimeInterval(2400), kind: "running",
                           durationSec: 2400, distanceKm: i == 9 ? 6.75 : 7.5, avgHR: 140,
                           sourceName: "Autre app", sourceBundleId: "com.example")
        }
        XCTAssertEqual(ProgressionModel.rawSamples(acts, excluded: []).count, 9)
        XCTAssertEqual(ProgressionModel.rawSamples(acts, excluded: [], keepLow: true).count, 10)
    }

    func testSecondeChanceIgnoreLesFootingsDejaConnusLundi() {
        let l = steady(days: 84, daily: 50)
        let list = shifted(truth(), l, last: 2, by: 3)
        XCTAssertFalse(ProgressionModel.deservesMidweekPush(truth(), loads: l, start: start, samples: list,
                                                            since: list.last!.date.addingTimeInterval(86_400), cal: cal))
    }

    func testFatigueAuDessusDuPlafond() {
        // Charge régulière : fatigue sous le plafond. Charge doublée les 7 derniers jours : au-dessus (les
        // intervalles ne montent plus).
        let l = steady(days: 84, daily: 50)
        XCTAssertTrue(ProgressionModel.fatigueUnderCeiling(truth(), loads: l))
        XCTAssertFalse(ProgressionModel.fatigueUnderCeiling(truth(), loads: Array(l.dropLast(7)) + Array(repeating: 100, count: 7)))
    }

    /// #232 : les minutes d'une course supprimée un jour « pas dispo » ne sont pas données aux autres courses.
    func testCourseSupprimeeJamaisRattrapee() {
        let week = [easy("a", 1, minutes: 40), easy("b", 3, minutes: 40), easy("c", 5, minutes: 30)]
        func decided(_ dropped: [PlannedSession]) -> LoadDecision {
            LoadPlanner.decide(items: history(), sessions: week, isDone: { _ in false }, progression: 1.10,
                               limits: ProgressionLimits(dropped: dropped), now: now)
        }
        XCTAssertGreaterThan(runMinutes(decided([]), week), 120, "110 min prévues, cible de 132")
        XCTAssertLessThan(runMinutes(decided([easy("d", 4, minutes: 20)]), week), 115)
        // Remise dans le plan pendant un recalcul : comptée une seule fois.
        XCTAssertEqual(decided([easy("a", 1, minutes: 40)]).changed, decided([]).changed)
    }

    func testJamaisLeJourMeme() {
        // Semaine déjà affichée : changements à partir de demain (mercredi).
        let tomorrow = cal.date(byAdding: .day, value: 2, to: monday)!
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { _ in false }, progression: 1.10,
                                   firstDay: tomorrow, now: now)
        XCTAssertNil(d.changed["a"], "footing du jour (mardi) non touché")
        XCTAssertNotNil(d.changed["b"])
    }

    // MARK: Application au plan

    private var now: Date { cal.date(from: DateComponents(year: 2030, month: 3, day: 5, hour: 8))! }  // mardi
    private var monday: Date { cal.date(from: DateComponents(year: 2030, month: 3, day: 4))! }

    private func easy(_ id: String, _ day: Int, minutes: Double) -> PlannedSession {
        let d = cal.date(byAdding: .day, value: day, to: monday)!
        let step = RunStep(purpose: "work", goal: StepGoal(type: "time", value: minutes, unit: "min"),
                           alert: StepAlert(type: "hrZone", zone: 2))
        return PlannedSession(id: id, date: Day.key(d), type: .run, title: "Footing",
                              run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step])]))
    }

    /// Semaines `weeks` avant celle-ci : 3 footings de 40 min (120 min de course par semaine).
    private func history(_ weeks: ClosedRange<Int> = 1...4) -> [LoadItem] {
        weeks.flatMap { w in [0, 2, 4].map { d in
            LoadItem(date: cal.date(byAdding: .day, value: -7 * w + d, to: monday)!.addingTimeInterval(43_200),
                     minutes: 40, effort: 4, isRun: true)
        } }
    }

    private var three40: [PlannedSession] { [easy("a", 1, minutes: 40), easy("b", 3, minutes: 40), easy("c", 5, minutes: 40)] }

    private func runMinutes(_ d: LoadDecision, _ sessions: [PlannedSession]) -> Double {
        sessions.reduce(0) { $0 + LoadPlanner.minutes(of: d.changed[$1.id] ?? $1) }
    }

    func testProgressionAllongeJusquALaCible() {
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { _ in false }, progression: 1.10, now: now)
        XCTAssertEqual(d.changed["a"]?.plannedMinutes, 44)
        XCTAssertEqual(d.changed["b"]?.plannedMinutes, 44)
        XCTAssertEqual(d.changed["c"]?.plannedMinutes, 44)
        XCTAssertEqual(d.changed["a"]?.coachNote, LoadPlanner.progressionUpNote)
        XCTAssertLessThanOrEqual(runMinutes(d, three40), 132)
    }

    func testJusquATrentePourCentQuandLaPlusLongueSortieLePermet() {
        // Une sortie de 60 min il y a 2 semaines : chaque footing peut monter jusqu'à 66 min.
        let long = LoadItem(date: cal.date(byAdding: .day, value: -12, to: monday)!, minutes: 60, effort: 5, isRun: true)
        let d = LoadPlanner.decide(items: history() + [long], sessions: three40, isDone: { _ in false },
                                   progression: 1.30, now: now)
        XCTAssertEqual(d.changed["a"]?.plannedMinutes, 52, "+30 % par séance")
        XCTAssertLessThanOrEqual(runMinutes(d, three40), 156, "+30 % sur la semaine au plus")
    }

    func testAucuneSortieAuDelaDeDixPourCentDeLaPlusLongue() {
        // Plus longue sortie des 30 derniers jours : 40 min → 44 au plus, même si le modèle veut +30 %.
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { _ in false }, progression: 1.30, now: now)
        XCTAssertEqual(d.changed["a"]?.plannedMinutes, 44)
        XCTAssertEqual(d.changed["c"]?.plannedMinutes, 44)
    }

    // #210 : à partir de 50 ans, la hausse apprise est plafonnée plus bas (120 min la semaine d'avant).
    func testHausseAprisePlafonneeSelonLAge() {
        for (age, cap) in [(AgeBand.fifties, 144.0), (.sixtyPlus, 138.0)] {
            // Une sortie de 60 min il y a 2 semaines : la plus longue sortie ne bloque pas.
            let long = LoadItem(date: cal.date(byAdding: .day, value: -12, to: monday)!, minutes: 60, effort: 5, isRun: true)
            let d = LoadPlanner.decide(items: history() + [long], sessions: three40, isDone: { _ in false }, progression: 1.30,
                                       limits: ProgressionLimits(learnedIncrease: age.maxLearnedIncrease), now: now)
            XCTAssertLessThanOrEqual(runMinutes(d, three40), cap, "\(age)")
            XCTAssertGreaterThan(runMinutes(d, three40), 120, "\(age)")
        }
    }

    func testHausseApriseDescendueSApplique() {
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { _ in false }, progression: 1.30,
                                   limits: ProgressionLimits(weeklyIncrease: 0.05), now: now)
        XCTAssertLessThanOrEqual(runMinutes(d, three40), 126, "fatigue signalée : +5 % au plus")
    }

    func testProgressionRaccourcitSiLeModeleLeDemande() {
        let sessions = [easy("a", 1, minutes: 50), easy("b", 3, minutes: 50), easy("c", 5, minutes: 50)]
        let d = LoadPlanner.decide(items: history(), sessions: sessions, isDone: { _ in false }, progression: 0.85, now: now)
        // Visé 102 min : chaque footing au plus −15 % (42,5 → 43).
        XCTAssertEqual(d.changed["a"]?.plannedMinutes, 43)
        XCTAssertEqual(d.changed["a"]?.coachNote, LoadPlanner.progressionDownNote)
    }

    func testPetitEcartRienNeChange() {
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { _ in false }, progression: 1.02, now: now)
        XCTAssertTrue(d.changed.isEmpty)
    }

    func testAutresSportsNeGonflentPasLaCourse() {
        let bike = LoadItem(date: cal.date(byAdding: .day, value: -2, to: monday)!, minutes: 120, effort: 6)
        let d = LoadPlanner.decide(items: history() + [bike], sessions: three40, isDone: { _ in false },
                                   progression: 1.10, now: now)
        XCTAssertLessThanOrEqual(runMinutes(d, three40), 132, "+10 % de la course, pas de tous les sports")
    }

    func testRepriseEnDouceurApresUneSemaineSansCourse() {
        // Même sans modèle : la reprise après une coupure est une règle de sécurité.
        let d = LoadPlanner.decide(items: history(2...4), sessions: three40, isDone: { _ in false }, progression: nil, now: now)
        XCTAssertEqual(d.changed["a"]?.plannedMinutes, 34)
        XCTAssertEqual(d.changed["a"]?.coachNote, LoadPlanner.progressionRestartNote)
    }

    func testApresUneSemaineAllegeeLePlanNestPasRaccourci() {
        // 3 × 40 il y a 2 semaines, 3 × 25 la semaine dernière (allégée par le plan) : retour à 3 × 40, sans coupe.
        let earlier = [easy("e1", -13, minutes: 40), easy("e2", -11, minutes: 40), easy("e3", -9, minutes: 40)]
        let light = [easy("l1", -6, minutes: 25), easy("l2", -4, minutes: 25), easy("l3", -2, minutes: 25)]
        let done = history(2...4) + [-6, -4, -2].map {
            LoadItem(date: cal.date(byAdding: .day, value: $0, to: monday)!.addingTimeInterval(43_200), minutes: 25, effort: 4, isRun: true)
        }
        let d = LoadPlanner.decide(items: done, sessions: earlier + light + three40, isDone: { _ in false }, progression: 1.0, now: now)
        XCTAssertFalse(d.changed.values.contains { $0.coachNote == LoadPlanner.progressionDownNote })
        // Sans semaine allégée voulue par le plan, la règle ne change pas.
        let same = LoadPlanner.decide(items: done, sessions: three40, isDone: { _ in false }, progression: 1.0, now: now)
        XCTAssertTrue(same.changed.values.contains { $0.coachNote == LoadPlanner.progressionDownNote })
    }

    func testSemaineAllegeePasCourueGardeLaRepriseDouce() {
        // Il y a 2 semaines : rien de couru (3 × 40 prévues) ; semaine allégée 3 × 25 dont une seule faite : pas de retour
        // direct à 3 × 40.
        let earlier = [easy("e1", -13, minutes: 40), easy("e2", -11, minutes: 40), easy("e3", -9, minutes: 40)]
        let light = [easy("l1", -6, minutes: 25), easy("l2", -4, minutes: 25), easy("l3", -2, minutes: 25)]
        let done = history(3...4) + [LoadItem(date: cal.date(byAdding: .day, value: -6, to: monday)!.addingTimeInterval(43_200),
                                              minutes: 25, effort: 4, isRun: true)]
        let d = LoadPlanner.decide(items: done, sessions: earlier + light + three40, isDone: { _ in false }, progression: 1.0, now: now)
        XCTAssertTrue(d.changed.values.contains { $0.coachNote == LoadPlanner.progressionDownNote })
    }

    func testUneCoupeDuCoachNenEntrainePasUneAutre() {
        // 3 × 40 pendant 3 semaines, puis 3 × 34 raccourcies par le coach : retour au plan, 3 × 40.
        let cut = [easy("x1", -6, minutes: 34), easy("x2", -4, minutes: 34), easy("x3", -2, minutes: 34)]
        let done = history(2...4) + [-6, -4, -2].map {
            LoadItem(date: cal.date(byAdding: .day, value: $0, to: monday)!.addingTimeInterval(43_200), minutes: 34, effort: 4, isRun: true)
        }
        func shortened(note: String?) -> Bool {
            let last = cut.map { s in var s = s; s.coachNote = note; return s }
            return LoadPlanner.decide(items: done, sessions: last + three40, isDone: { $0.hasPrefix("x") }, progression: 1.0, now: now)
                .changed.values.contains { $0.coachNote == LoadPlanner.progressionDownNote }
        }
        XCTAssertFalse(shortened(note: LoadPlanner.riskVolumeNote))
        XCTAssertTrue(shortened(note: nil), "sans coupe du coach, la règle ne change pas")
    }

    func testPremiereSemaineDUnNouvelUtilisateurPasRaccourcie() {
        let d = LoadPlanner.decide(items: [], sessions: three40, isDone: { _ in false }, progression: nil, now: now)
        XCTAssertTrue(d.changed.isEmpty, "pas de course avant : un début, pas une reprise")
    }

    func testSansModeleRienNeChange() {
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { _ in false }, progression: nil, now: now)
        XCTAssertTrue(d.changed.isEmpty)
    }

    func testSeuleLaDureeChangeLaZoneReste() {
        var z1 = easy("a", 1, minutes: 40)
        z1.run?.blocks[0].steps[0].alert = StepAlert(type: "hrZone", zone: 1)
        let d = LoadPlanner.decide(items: history(), sessions: [z1, easy("b", 3, minutes: 40), easy("c", 5, minutes: 40)],
                                   isDone: { _ in false }, progression: 1.10, now: now)
        XCTAssertEqual(d.changed["a"]?.run?.blocks.first?.steps.first?.alert?.zone, 1, "footing de récupération : zone 1 gardée")
        XCTAssertEqual(d.changed["a"]?.plannedMinutes, 44)
    }

    func testLeLundiSuivantNestPasDansLaSemaine() {
        let sessions = three40 + [easy("next", 7, minutes: 40)]
        let d = LoadPlanner.decide(items: history(), sessions: sessions, isDone: { _ in false }, progression: 1.10, now: now)
        XCTAssertNil(d.changed["next"])
        XCTAssertEqual(d.changed["a"]?.plannedMinutes, 44, "le lundi suivant ne compte pas dans le volume")
    }

    func testCourseFaitePlusLongueDeduiteDuBudget() {
        // Lundi : footing prévu 40 min, fait en 60. Il reste 2 × 40 : la semaine est déjà à 140 pour 132 visés.
        let sessions = [easy("a", 0, minutes: 40), easy("b", 2, minutes: 40), easy("c", 4, minutes: 40)]
        let done = LoadItem(date: monday.addingTimeInterval(43_200), minutes: 60, effort: 4, isRun: true)
        let d = LoadPlanner.decide(items: history() + [done], sessions: sessions, isDone: { $0 == "a" },
                                   progression: 1.10, now: now)
        XCTAssertFalse(d.changed.values.contains { $0.coachNote == LoadPlanner.progressionUpNote })
        XCTAssertEqual(d.changed["b"]?.plannedMinutes, 34)
    }

    func testSemaineApresUneProgressionPasBloquee() {
        // Semaine dernière allongée à 3 × 45 par le coach ; cette semaine 3 × 40 prévus, et le modèle veut baisser.
        let last = [easy("l1", -6, minutes: 45), easy("l2", -4, minutes: 45), easy("l3", -2, minutes: 45)]
        let d = LoadPlanner.decide(items: history(), sessions: last + three40, isDone: { _ in false },
                                   progression: 0.85, now: now)
        XCTAssertEqual(d.changed["a"]?.coachNote, LoadPlanner.progressionDownNote)
    }

    func testSeanceSauteeNonRattrapee() {
        // Lundi sauté. Plus longue sortie récente 60 min : sans la règle, jeudi et samedi prendraient le temps perdu.
        let long = LoadItem(date: cal.date(byAdding: .day, value: -12, to: monday)!, minutes: 60, effort: 5, isRun: true)
        let sessions = [easy("a", 0, minutes: 40), easy("b", 3, minutes: 40), easy("c", 5, minutes: 40)]
        let d = LoadPlanner.decide(items: history() + [long], sessions: sessions, isDone: { _ in false },
                                   progression: 1.10, now: now)
        XCTAssertEqual(d.changed["b"]?.plannedMinutes, 52)
        XCTAssertNil(d.changed["c"], "budget de +12 min épuisé : le lundi sauté n'est pas redistribué")
    }

    func testFootingJamaisPlusLongQueLaSortieLongue() {
        var long = easy("l", 6, minutes: 50)
        long.title = "Sortie longue"
        let sessions = [easy("a", 1, minutes: 45), easy("b", 3, minutes: 45), long]
        let items = (1...4).flatMap { w in [(0, 45.0), (2, 45.0), (6, 50.0)].map { d, m in
            LoadItem(date: cal.date(byAdding: .day, value: -7 * w + d, to: monday)!.addingTimeInterval(43_200),
                     minutes: m, effort: 4, isRun: true)
        } }
        let d = LoadPlanner.decide(items: items, sessions: sessions, isDone: { _ in false }, progression: 1.30, now: now)
        let longMinutes = LoadPlanner.minutes(of: d.changed["l"] ?? long)
        XCTAssertEqual(longMinutes, 55, "sortie longue servie en premier, +10 % de la plus longue sortie")
        XCTAssertLessThanOrEqual(LoadPlanner.minutes(of: d.changed["a"] ?? sessions[0]), longMinutes)
    }

    func testSemaineApresUnAllongementPeutEncoreMonter() {
        var last = [easy("l1", -6, minutes: 52), easy("l2", -4, minutes: 52), easy("l3", -2, minutes: 52)]
        for i in last.indices { last[i].coachNote = LoadPlanner.progressionUpNote }
        let d = LoadPlanner.decide(items: history(), sessions: last + three40, isDone: { _ in false },
                                   progression: 1.10, now: now)
        XCTAssertEqual(d.changed["a"]?.plannedMinutes, 44, "156 ÷ 1,30 = 120 prévus : pas une semaine allégée")
    }

    func testPasDeChangementDeMoinsDeTroisMinutes() {
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { _ in false }, progression: 1.30,
                                   limits: ProgressionLimits(weeklyIncrease: 0.05), now: now)
        XCTAssertEqual(d.changed["a"]?.plannedMinutes, 44)
        XCTAssertNil(d.changed["b"], "+2 min restantes : rien")
    }

    func testBaisseLesFootingsDAbordPasPlusLongsQueLaSortieLongue() {
        var long = easy("l", 6, minutes: 50)
        long.title = "Sortie longue"
        let sessions = [easy("a", 1, minutes: 45), easy("b", 3, minutes: 45), long]
        let items = (1...4).flatMap { w in [(0, 45.0), (2, 45.0), (6, 50.0)].map { d, m in
            LoadItem(date: cal.date(byAdding: .day, value: -7 * w + d, to: monday)!.addingTimeInterval(43_200),
                     minutes: m, effort: 4, isRun: true)
        } }
        let d = LoadPlanner.decide(items: items, sessions: sessions, isDone: { _ in false }, progression: 0.95, now: now)
        let longMinutes = LoadPlanner.minutes(of: d.changed["l"] ?? long)
        for s in sessions.prefix(2) { XCTAssertLessThanOrEqual(LoadPlanner.minutes(of: d.changed[s.id] ?? s), longMinutes) }
        XCTAssertNotNil(d.changed["a"], "baisse prise sur un footing d'abord")
    }

    func testEscaliersPasUneReferenceDePlusLongueSortie() {
        // 60 min d'escaliers il y a 12 jours : la plus longue course reste 40 min → 44 au plus.
        let stairs = LoadItem(date: cal.date(byAdding: .day, value: -12, to: monday)!, minutes: 60, effort: 7,
                              isRun: true, isStairs: true)
        let d = LoadPlanner.decide(items: history() + [stairs], sessions: three40, isDone: { _ in false },
                                   progression: 1.30, now: now)
        XCTAssertEqual(d.changed["a"]?.plannedMinutes, 44)
    }

    func testSansCourseDeReferencePasDAllongement() {
        // 30 derniers jours : uniquement des escaliers (volume de course compté, mais aucune course de référence).
        let stairsOnly = (1...4).flatMap { w in [0, 2, 4].map { d in
            LoadItem(date: cal.date(byAdding: .day, value: -7 * w + d, to: monday)!.addingTimeInterval(43_200),
                     minutes: 40, effort: 7, isRun: true, isStairs: true)
        } }
        let d = LoadPlanner.decide(items: stairsOnly, sessions: three40, isDone: { _ in false }, progression: 1.30, now: now)
        XCTAssertFalse(d.changed.values.contains { $0.coachNote == LoadPlanner.progressionUpNote })
    }

    func testSemaineAllegeeDuPlanPasAllongee() {
        let last = [easy("l1", -6, minutes: 40), easy("l2", -4, minutes: 40), easy("l3", -2, minutes: 40)]
        let light = [easy("a", 1, minutes: 25), easy("b", 3, minutes: 25), easy("c", 5, minutes: 25)]
        let d = LoadPlanner.decide(items: history(), sessions: last + light, isDone: { _ in false }, progression: 1.10, now: now)
        XCTAssertTrue(d.changed.isEmpty, "récupération ou affûtage voulus par le plan")
    }

    func testDouleurDansLaSemainePasDeRattrapage() {
        var hurt = easy("p", 2, minutes: 40)
        hurt.coachNote = "Allégée par le coach (douleur signalée)"
        let d = LoadPlanner.decide(items: history(), sessions: three40 + [hurt], isDone: { _ in false },
                                   progression: 1.10, now: now)
        XCTAssertTrue(d.changed.isEmpty)
    }

    func testDureesMaximalesRespectees() {
        let limits = ProgressionLimits(sessionMinutes: 40, longRunMinutes: 90)
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { _ in false }, progression: 1.10,
                                   limits: limits, now: now)
        XCTAssertTrue(d.changed.isEmpty, "séances réglées à 40 min")
    }

    func testUnFootingNeDevientPasUneSortieLongue() {
        let long70 = [easy("a", 1, minutes: 70)]
        let items = (1...4).map { w in
            LoadItem(date: cal.date(byAdding: .day, value: -7 * w + 1, to: monday)!, minutes: 70, effort: 4, isRun: true)
        }
        let d = LoadPlanner.decide(items: items, sessions: long70, isDone: { _ in false }, progression: 1.10, now: now)
        XCTAssertNil(d.changed["a"], "70 min est le maximum d'un footing (sortie longue dès 75)")
    }

    func testLimiteDeHausseApprise() {
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { _ in false }, progression: 1.10,
                                   limits: ProgressionLimits(weeklyIncrease: 0.03), now: now)
        XCTAssertTrue(d.changed.isEmpty, "+3 % appris : écart de moins de 5 %, rien")
    }

    func testAutreRegleDabordPasDeProgression() {
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { _ in false }, risk: .elevated,
                                   progression: 1.10, now: now)
        XCTAssertFalse(d.changed.values.contains { LoadPlanner.progressionNotes.contains($0.coachNote ?? "") })
    }

    func testSeanceFaiteOuRefuseeNonAjustee() {
        let d = LoadPlanner.decide(items: history(), sessions: three40, isDone: { $0 == "a" }, declined: ["b"],
                                   progression: 1.10, now: now)
        XCTAssertNil(d.changed["a"])
        XCTAssertNil(d.changed["b"])
        XCTAssertEqual(d.changed["c"]?.plannedMinutes, 44)
    }

    func testProgressionEstUnChangementFaible() {
        for note in LoadPlanner.progressionNotes {
            var s = easy("a", 1, minutes: 40)
            s.coachNote = note
            XCTAssertTrue(s.hasSoftCoachChange, "douleur, fatigue et charge passent devant")
        }
    }

    // MARK: Mémoire

    func testReglagesRelusDepuisLaMemoire() throws {
        var m = CoachMemory()
        m.runProgression = truth()
        let data = try JSONEncoder().encode(m)
        XCTAssertEqual(try JSONDecoder().decode(CoachMemory.self, from: data).runProgression, truth())
        let old = try JSONDecoder().decode(CoachMemory.self, from: Data("{}".utf8))
        XCTAssertNil(old.runProgression, "ancienne mémoire sans modèle : lue sans erreur")
    }

    // MARK: Bout en bout (#169)

    /// Courses Santé fictives d'un sportif qui suit exactement le modèle `p` : 3 par semaine, le cœur en découle.
    @MainActor
    private func history(_ p: ProgressionParams, days: Int, in store: PlanStore) -> [HealthActivity] {
        let runs = loads(days: days).enumerated().filter { $0.element > 0 }
            .map { run($0.offset, minutes: $0.element / 7, km: $0.element / 7 * 0.17, hr: 140) }
        store.setHealthActivitiesForTesting(runs)
        let daily = ProgressionModel.dailyLoads(store.loadItems(), from: runs[0].start, through: date(days), cal: cal)
        let f = ProgressionModel.component(daily, tau: p.tau1), g = ProgressionModel.component(daily, tau: p.tau2)
        return runs.enumerated().map { i, r in
            var r = r
            let day = cal.dateComponents([.day], from: start, to: r.start).day ?? 0
            r.avgHR = 170 / (ProgressionModel.predict(p, fitness: f[day], fatigue: g[day]) / 100 * 1.2)
            return r
        }
    }

    // Le facteur appris est gardé toute la semaine, même si Santé change, puis recalculé le lundi suivant.
    @MainActor
    func testFacteurDeLaSemaineGardePuisRecalcule() throws {
        let memory = CoachStorage.loadMemory()
        defer { try? CoachStorage.save(memory: memory) }
        let store = try IsolatedStore(self).store
        let runs = history(truth(), days: 84, in: store)
        store.setHealthActivitiesForTesting(runs)

        let monday = date(84)
        let first = try XCTUnwrap(store.progressionFactor(now: monday), "le modèle est appris et fiable")
        XCTAssertTrue(ProgressionModel.factors.contains(first))
        XCTAssertTrue(ProgressionModel.isReliable(try XCTUnwrap(CoachStorage.loadMemory().runProgression)))

        store.setHealthActivitiesForTesting([])
        XCTAssertEqual(store.progressionFactor(now: date(87)), first, "décidé une fois pour la semaine")
        XCTAssertNil(store.progressionFactor(now: date(91)), "lundi suivant : recalculé, sans course il n'y a rien à décider")
        // « Rien à décider » est gardé aussi : pas de calcul différent en milieu de semaine.
        store.setHealthActivitiesForTesting(runs)
        XCTAssertNil(store.progressionFactor(now: date(93)))
    }

    /// Vitesse du circuit recalée, allure tirée du test ou renfo plus dur : les courses gardent leur progression.
    func testUnReglageDAllureNAnnulePasLaProgression() {
        func runs(_ note: String?, type: SessionType = .circuit) -> Double {
            var other = PlannedSession(id: "c", date: easy("x", 2, minutes: 30).date, type: type, title: "Autre séance")
            other.coachNote = note
            let week = [easy("a", 1, minutes: 40), other, easy("b", 3, minutes: 40), easy("c2", 5, minutes: 30)]
            let d = LoadPlanner.decide(items: history(), sessions: week, isDone: { $0 == "c" }, progression: 1.10, now: now)
            return runMinutes(d, week.filter { $0.type == .run })
        }
        let expected = runs(nil)
        XCTAssertGreaterThan(expected, 110)
        for note in [MartialCardio.note, RunTest.speedNote, RunTest.paceNote] { XCTAssertEqual(runs(note), expected, note) }
        XCTAssertEqual(runs(Recovery.harderNote, type: .strength), expected)
        XCTAssertEqual(runs("Changée par une autre règle"), 110)
    }
}
