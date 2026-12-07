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
        ProgressionParams(base: 100, k1: k1, k2: k2, tau1: tau1, tau2: tau2, stage: 2, samples: 0, reference: 1)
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
        XCTAssertNil(ProgressionModel.rawIndex(run(0, minutes: 30, km: 9, hr: 170)), "allure sous 4:00/km (fractionné)")
        var bike = run(0, minutes: 60, km: 25, hr: 130)
        bike.kind = "cycling"
        XCTAssertNil(ProgressionModel.rawIndex(bike), "pas une course")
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
        let p = ProgressionParams(base: 100, k1: -0.004, k2: 0, tau1: 42, tau2: 7, stage: 2, samples: 0, reference: 1)
        XCTAssertNil(ProgressionModel.fit(loads: l, start: start, samples: samples(p, l), reference: 1, now: date(120), cal: cal))
    }

    // MARK: Décision de la semaine

    private func steady(days: Int, daily: Double) -> [Double] { Array(repeating: daily, count: days) }

    func testSportifFraisEstPousseAuMaximum() {
        // Charge régulière depuis 12 semaines : de la marge sous le plafond de fatigue → +10 %.
        XCTAssertEqual(ProgressionModel.weeklyFactor(truth(0.004, 0.008), loads: steady(days: 84, daily: 50)), 1.10)
    }

    func testJamaisPlusDeDixPourCent() {
        let f = ProgressionModel.weeklyFactor(truth(), loads: steady(days: 84, daily: 50)) ?? 0
        XCTAssertLessThanOrEqual(f, 1.10)
    }

    func testPlafondDeFatigueApresUneGrosseSemaine() {
        // 11 semaines faciles puis une semaine très chargée : la fatigue est au plus haut, le coach ne monte pas.
        let l = steady(days: 77, daily: 30) + steady(days: 7, daily: 90)
        let f = ProgressionModel.weeklyFactor(truth(0.004, 0.008), loads: l) ?? 2
        XCTAssertLessThan(f, 1.0)
    }

    func testAEgaliteLeChoixLePlusAmbitieux() {
        // Fatigue sans effet (k2 = 0) et gain minuscule : toutes les charges se valent → la plus haute.
        let p = ProgressionParams(base: 100, k1: 1e-9, k2: 0, tau1: 42, tau2: 7, stage: 1, samples: 6, reference: 1)
        XCTAssertEqual(ProgressionModel.weeklyFactor(p, loads: steady(days: 84, daily: 50)), 1.10)
    }

    func testSansCourseLaSemaineDernierePasDeDecision() {
        XCTAssertNil(ProgressionModel.weeklyFactor(truth(), loads: steady(days: 77, daily: 50) + steady(days: 7, daily: 0)))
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

    /// Semaine dernière : 3 footings de 40 min à 4 (charge 480), et 3 semaines d'avant identiques.
    private var history: [LoadItem] {
        (1...4).flatMap { w in [0, 2, 4].map { d in
            LoadItem(date: cal.date(byAdding: .day, value: -7 * w + d, to: monday)!.addingTimeInterval(43_200),
                     minutes: 40, effort: 4)
        } }
    }

    func testProgressionAllongeLesFootingsAVenir() {
        let sessions = [easy("a", 1, minutes: 40), easy("b", 3, minutes: 40), easy("c", 5, minutes: 40)]
        let d = LoadPlanner.decide(items: history, sessions: sessions, isDone: { _ in false }, progression: 1.10, now: now)
        // Charge prévue 480, visée 528 : +10 % sur chaque footing → 44 min, arrondi à 45.
        XCTAssertEqual(d.changed["a"]?.plannedMinutes, 45)
        XCTAssertEqual(d.changed["a"]?.coachNote, LoadPlanner.progressionNote)
    }

    func testProgressionRaccourcitSiLeModeleLeDemande() {
        let sessions = [easy("a", 1, minutes: 50), easy("b", 3, minutes: 50), easy("c", 5, minutes: 50)]
        let d = LoadPlanner.decide(items: history, sessions: sessions, isDone: { _ in false }, progression: 0.85, now: now)
        // Prévu 600, visé 408 : −15 % au plus par séance → 42,5, arrondi à 45.
        XCTAssertEqual(d.changed["a"]?.plannedMinutes, 45)
    }

    func testPetitEcartRienNeChange() {
        let sessions = [easy("a", 1, minutes: 40), easy("b", 3, minutes: 40), easy("c", 5, minutes: 40)]
        let d = LoadPlanner.decide(items: history, sessions: sessions, isDone: { _ in false }, progression: 1.02, now: now)
        XCTAssertTrue(d.changed.isEmpty)
    }

    func testAutreRegleDabordPasDeProgression() {
        let sessions = [easy("a", 1, minutes: 40), easy("b", 3, minutes: 40)]
        let d = LoadPlanner.decide(items: history, sessions: sessions, isDone: { _ in false }, risk: .elevated,
                                   progression: 1.10, now: now)
        XCTAssertNotEqual(d.changed["a"]?.coachNote, LoadPlanner.progressionNote, "risque à surveiller : la progression n'ajoute rien")
    }

    func testSeanceFaiteOuRefuseeNonAjustee() {
        let sessions = [easy("a", 1, minutes: 40), easy("b", 3, minutes: 40), easy("c", 5, minutes: 40)]
        let d = LoadPlanner.decide(items: history, sessions: sessions, isDone: { $0 == "a" }, declined: ["b"],
                                   progression: 1.10, now: now)
        XCTAssertNil(d.changed["a"])
        XCTAssertNil(d.changed["b"])
        XCTAssertNotNil(d.changed["c"])
    }

    func testProgressionEstUnChangementFaible() {
        var s = easy("a", 1, minutes: 40)
        s.coachNote = LoadPlanner.progressionNote
        XCTAssertTrue(s.hasSoftCoachChange, "douleur, fatigue et charge passent devant")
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
}
