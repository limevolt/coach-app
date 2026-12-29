// InjuryRiskTests.swift — #166 : risque de blessure appris. Une règle = un test. Données fictives.
// « Maintenant » : jeudi 7 mars 2030 à 20 h ; semaine en cours du lundi 4 au dimanche 10.

import XCTest
@testable import Coach

final class InjuryRiskTests: XCTestCase {
    private let cal = Calendar.current

    private func day(_ d: Int, month: Int = 3, hour: Int = 12) -> Date {
        cal.date(from: DateComponents(year: 2030, month: month, day: d, hour: hour))!
    }

    private var monday: Date { cal.date(from: DateComponents(year: 2030, month: 3, day: 4))! }
    private var now: Date { day(7, hour: 20) }

    private func run(_ date: Date, km: Double, hard: Bool = false, intenseKm: Double = 0,
                     effort: Double? = nil) -> RiskItem {
        RiskItem(date: date, sport: .run, minutes: km * 6, km: km, intenseKm: intenseKm, hard: hard, effort: effort)
    }

    private func index(_ name: String) -> Int { InjuryRisk.inputNames.firstIndex(of: name)! }

    // MARK: Entrées brutes

    func testLesTrenteTroisEntreesDuModele() {
        XCTAssertEqual(InjuryRisk.inputNames.count, 33)
        XCTAssertEqual(InjuryRisk.inputNames.first, "seancesS0")
        XCTAssertEqual(InjuryRisk.inputNames.last, "rapportKmS0S2")
    }

    func testMesuresDUneSemaine() {
        let items = [run(day(4), km: 8, effort: 4), run(day(4, hour: 18), km: 4, hard: true, intenseKm: 2, effort: 8),
                     run(day(6), km: 10),
                     RiskItem(date: day(7), sport: .strength, minutes: 40, effort: 6),
                     RiskItem(date: day(8), sport: .other, minutes: 90)]
        let w = InjuryRisk.week(items, from: monday, cal: cal)
        XCTAssertEqual(w, [3, 3, 22, 12, 2, 1, 1, 1.5, 6, 8],
                       "séances, repos, km, km max sur un jour, km intenses, dures, renfo, heures autres, effort moyen et max")
    }

    func testSemaineVide() {
        XCTAssertEqual(InjuryRisk.week([], from: monday, cal: cal), [0, 7, 0, 0, 0, 0, 0, 0, 0, 0])
    }

    func testRapportDesKmCommeLeJeuDeDonnees() {
        XCTAssertEqual(InjuryRisk.kmRatio(30, over: 20), 1.5)
        XCTAssertEqual(InjuryRisk.kmRatio(6, over: 0), 6_000_000, accuracy: 0.001, "semaine de référence à 0 km")
        XCTAssertEqual(InjuryRisk.kmRatio(0, over: 0), 0)
    }

    func testSemaineZeroEstLaPlusRecenteEtLeJourExclu() {
        // Jour noté : lundi 18 mars. S0 = 11 → 17 mars, S1 = 4 → 10 mars, S2 = 25 fév. → 3 mars.
        let items = [run(day(12), km: 10), run(day(5), km: 20), run(day(26, month: 2), km: 40), run(day(18), km: 99)]
        let raw = InjuryRisk.rawInputs(items, day: day(18), cal: cal)
        XCTAssertEqual(raw[index("kmS0")], 10)
        XCTAssertEqual(raw[index("kmS1")], 20)
        XCTAssertEqual(raw[index("kmS2")], 40)
        XCTAssertEqual(raw[index("rapportKmS0S1")], 0.5)
        XCTAssertEqual(raw[index("rapportKmS1S2")], 0.5)
        XCTAssertEqual(raw[index("rapportKmS0S2")], 0.25)
    }

    // MARK: Comparaison aux habitudes

    func testTroisSemainesDeDemarragePuisHuitJoursDHistorique() {
        // Première séance le 1er mars : référence à partir du 22, premier score le 30 (8 jours précédents).
        let rows = InjuryRisk.standardizedInputs([run(day(1), km: 5)], through: day(29), cal: cal)
        XCTAssertEqual(rows.count, 0)
        let more = InjuryRisk.standardizedInputs([run(day(1), km: 5)], through: day(30), cal: cal)
        XCTAssertEqual(more.count, 1)
        XCTAssertTrue(cal.isDate(more[0].day, inSameDayAs: day(30)))
    }

    func testHabitudesSansLeFutur() {
        let past = [run(day(1, month: 1), km: 5), run(day(3, month: 1), km: 6), run(day(10, month: 1), km: 5)]
        let withFuture = past + [run(day(20, month: 3), km: 40)]
        let a = InjuryRisk.standardizedInputs(past, through: day(20, month: 2), cal: cal)
        let b = InjuryRisk.standardizedInputs(withFuture, through: day(20, month: 2), cal: cal)
        XCTAssertFalse(a.isEmpty)
        XCTAssertEqual(a.map(\.inputs), b.map(\.inputs), "une séance future ne change pas les jours passés")
    }

    func testMesureConstanteVautZero() {
        let rows = InjuryRisk.standardizedInputs([run(day(1, month: 1), km: 5)], through: day(20, month: 2), cal: cal)
        XCTAssertEqual(rows.last?.inputs["seancesRenfoS0"], 0, "aucun renfo, jamais : écart type nul")
    }

    func testSemaineInhabituelleRisqueEleveDeBoutEnBout() {
        // 19 semaines d'un footing le mardi (18 ou 22 km), puis 60 km la semaine dernière. Score factice : km S0.
        var items: [RiskItem] = []
        for w in 2...19 {
            items.append(run(cal.date(byAdding: .day, value: -7 * w + 1, to: monday)!, km: w % 2 == 0 ? 18 : 22))
        }
        items.append(run(cal.date(byAdding: .day, value: -6, to: monday)!, km: 60))
        let level = InjuryRisk.level(items: items, weekStart: monday, cal: cal, score: { $0["kmS0"] })
        XCTAssertEqual(level, .high)
        let calm = InjuryRisk.level(items: Array(items.dropLast()), weekStart: monday, cal: cal, score: { $0["kmS0"] })
        XCTAssertEqual(calm, .normal, "semaine dernière sans course : rien d'inhabituel vers le haut")
    }

    func testSemaineAuDessusDesHabitudesEstPositive() {
        var items = (0..<6).map { w in run(day(1 + 7 * w, month: 1), km: 20) }
        items.append(run(day(12, month: 2), km: 60))
        let rows = InjuryRisk.standardizedInputs(items, through: day(14, month: 2), cal: cal)
        XCTAssertGreaterThan(rows.last?.inputs["kmS0"] ?? 0, 0)
    }

    // MARK: Niveau de risque

    private func scores(_ values: [Double], today: Double) -> [(day: Date, score: Double)] {
        let start = cal.startOfDay(for: monday)
        var list = values.enumerated().map { (day: cal.date(byAdding: .day, value: -values.count + $0.offset, to: start)!,
                                              score: $0.element) }
        list.append((day: start, score: today))
        return list
    }

    func testRienAvantTroisSemaines() {
        let s = scores(Array(repeating: 0.1, count: 20), today: 0.9)
        XCTAssertEqual(InjuryRisk.level(scores: s, today: monday, cal: cal), .normal)
    }

    func testDixPourCentLesPlusHautsRisqueEleve() {
        let s = scores((0..<30).map { Double($0) / 100 }, today: 0.28)  // au-dessus de 28 scores sur 30
        XCTAssertEqual(InjuryRisk.level(scores: s, today: monday, cal: cal), .high)
    }

    func testVingtCinqPourCentLesPlusHautsASurveiller() {
        let s = scores((0..<30).map { Double($0) / 100 }, today: 0.24)  // au-dessus de 24 scores sur 30 (80 %)
        XCTAssertEqual(InjuryRisk.level(scores: s, today: monday, cal: cal), .elevated)
    }

    func testScoreHabituelNormal() {
        let s = scores((0..<30).map { Double($0) / 100 }, today: 0.15)
        XCTAssertEqual(InjuryRisk.level(scores: s, today: monday, cal: cal), .normal)
    }

    func testSeulesLesDouzeDernieresSemainesComptent() {
        // 30 scores très hauts il y a plus de 12 semaines, puis 30 scores bas : seuls les bas comptent.
        let start = cal.startOfDay(for: monday)
        var s = (0..<30).map { (day: cal.date(byAdding: .day, value: -120 + $0, to: start)!, score: 0.99) }
        s += (0..<30).map { (day: cal.date(byAdding: .day, value: -30 + $0, to: start)!, score: 0.1) }
        s.append((day: start, score: 0.5))
        XCTAssertEqual(InjuryRisk.level(scores: s, today: monday, cal: cal), .high)
    }

    // MARK: Séances

    private func activity(_ kind: String, km: Double?) -> HealthActivity {
        HealthActivity(id: "a-\(kind)", start: day(5), end: day(5).addingTimeInterval(3600), kind: kind,
                       durationSec: 3600, distanceKm: km, avgHR: nil, sourceName: "Autre app",
                       sourceBundleId: "com.example.autre")
    }

    func testHIITEtCrossTrainingDansLesAutresSports() {
        XCTAssertEqual(InjuryRisk.sport(of: activity("hiit", km: nil)), .other)
        XCTAssertEqual(InjuryRisk.sport(of: activity("crossTraining", km: nil)), .other)
        XCTAssertEqual(InjuryRisk.sport(of: activity("strength", km: nil)), .strength)
    }

    func testEscaliersComptentCommeCourse() {
        XCTAssertEqual(InjuryRisk.sport(of: activity("stairClimbing", km: nil)), .run)
        XCTAssertEqual(InjuryRisk.sport(of: activity("running", km: 10)), .run)
        XCTAssertEqual(InjuryRisk.sport(of: activity("cycling", km: 30)), .other)
    }

    func testCircuitCompteDansLesAutresSports() {
        let s = PlannedSession(id: "c", date: Day.key(day(5)), type: .circuit, title: "Martial cross")
        XCTAssertEqual(InjuryRisk.sport(of: s), .other)
    }

    func testCourseSantéAvecZones() {
        let zone = ZoneTime(measuredSec: 3600, intenseSec: 900, hardSec: 300)
        let item = InjuryRisk.item(activity: activity("running", km: 12), session: nil, rpe: 6, zoneTime: zone)
        XCTAssertEqual(item.km, 12)
        XCTAssertEqual(item.intenseKm, 3, accuracy: 0.001)
        XCTAssertTrue(item.hard)
        XCTAssertEqual(item.effort, 6)
    }

    func testAutreSportSansKm() {
        let item = InjuryRisk.item(activity: activity("cycling", km: 30), session: nil, rpe: nil, zoneTime: nil)
        XCTAssertEqual(item.sport, .other)
        XCTAssertEqual(item.km, 0)
        XCTAssertFalse(item.hard)
    }

    func testSeanceCoachDureParSonTypeOuLeRessenti() {
        let easy = easyRun("e", day(5))
        var stairs = easyRun("s", day(5))
        stairs.title = "Escaliers"
        func log(_ rpe: Int?) -> SessionLog {
            SessionLog(id: UUID(), sessionId: "x", completedAt: day(5), rpe: rpe, note: nil, sets: nil, title: nil, kind: nil)
        }
        XCTAssertFalse(InjuryRisk.item(session: easy, log: log(5)).hard)
        XCTAssertTrue(InjuryRisk.item(session: easy, log: log(8)).hard, "ressenti 8/10")
        XCTAssertTrue(InjuryRisk.item(session: stairs, log: log(nil)).hard, "escaliers : séance de qualité")
    }

    // MARK: Décision du coach

    private func easyRun(_ id: String, _ date: Date, minutes: Double = 40) -> PlannedSession {
        let step = RunStep(purpose: "work", goal: StepGoal(type: "time", value: minutes, unit: "min"),
                           alert: StepAlert(type: "hrZone", zone: 2))
        return PlannedSession(id: id, date: Day.key(date), type: .run, title: "Footing",
                              run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step])]))
    }

    private func qualityRun(_ id: String, _ date: Date) -> PlannedSession {
        let work = RunStep(purpose: "work", goal: StepGoal(type: "time", value: 3, unit: "min"),
                           alert: StepAlert(type: "hrZone", zone: 4))
        return PlannedSession(id: id, date: Day.key(date), type: .run, title: "Fractionné",
                              run: RunWorkout(blocks: [RunBlock(iterations: 6, steps: [work])]))
    }

    func testRisqueNormalNeChangeRien() {
        let d = LoadPlanner.decide(items: [], sessions: [easyRun("e", day(8)), qualityRun("q", day(9))],
                                   isDone: { _ in false }, risk: .normal, now: now)
        XCTAssertTrue(d.changed.isEmpty)
    }

    func testRisqueASurveillerBloqueLaProgression() {
        let sessions = [easyRun("e0", day(26, month: 2), minutes: 40), easyRun("e", day(8), minutes: 50)]
        let d = LoadPlanner.decide(items: [], sessions: sessions, isDone: { _ in false }, risk: .elevated, now: now)
        XCTAssertEqual(d.changed["e"]?.plannedMinutes, 40, "footing ramené à celui de la semaine dernière")
        XCTAssertEqual(d.changed["e"]?.coachNote, LoadPlanner.softRiskNote)
        XCTAssertTrue(d.changed["e"]?.hasSoftCoachChange ?? false, "une règle plus forte peut le remplacer")
    }

    /// Semaine dernière trop chargée : rapport 1150 / 850 ≈ 1,35, sous le seuil « très chargée » (1,5).
    private var overload: [LoadItem] {
        let start = cal.startOfDay(for: monday)
        func ago(_ w: Int, _ d: Int) -> Date { start.addingTimeInterval(Double(-(w + 1) * 7 + d) * 86_400 + 43_200) }
        return (0...3).flatMap { w in [0, 2, 4].map { LoadItem(date: ago(w, $0), minutes: 50, effort: 5) } }
            + [LoadItem(date: ago(0, 5), minutes: 50, effort: 8)]
    }

    func testRisqueSansSurchargeGardeLaSeanceRapide() {
        // #168 (28/12/2026) : le volume baisse, l'intensité reste.
        let sessions = [qualityRun("q", day(8)), easyRun("e", day(9), minutes: 60)]
        let d = LoadPlanner.decide(items: [], sessions: sessions, isDone: { _ in false }, risk: .high, now: now)
        XCTAssertNil(d.changed["q"])
        XCTAssertEqual(d.changed["e"]?.coachNote, LoadPlanner.riskVolumeNote)
    }

    func testRisqueSansSurchargeSortieLongueJamaisCoupeeDeuxFois() {
        // Séance rapide déjà faite : la sortie longue perd 15 %, pas 30. Le circuit, lui, passe en version calme.
        let long = PlannedSession(id: "l", date: Day.key(day(9)), type: .run, title: "Sortie longue",
                                  run: easyRun("l", day(9), minutes: 100).run)
        let d = LoadPlanner.decide(items: [], sessions: [qualityRun("q", day(6)), long], isDone: { $0 == "q" }, risk: .high, now: now)
        XCTAssertEqual(d.changed["l"]?.plannedMinutes, 85)
        XCTAssertEqual(d.changed["l"]?.coachNote, LoadPlanner.riskVolumeNote)
    }

    func testRisqueEleveAllegeLaSeanceDureEtRaccourcitLesCourses() {
        let sessions = [qualityRun("q", day(8)), easyRun("e", day(9), minutes: 60), qualityRun("q2", day(10))]
        let d = LoadPlanner.decide(items: overload, sessions: sessions, isDone: { _ in false }, risk: .high, now: now)
        XCTAssertEqual(d.changed["q"]?.coachNote, LoadPlanner.riskLightNote)
        XCTAssertEqual(d.changed["e"]?.plannedMinutes, 50, "60 min × 0,85 = 51, arrondi à 5 min")
        XCTAssertEqual(d.changed["e"]?.coachNote, LoadPlanner.riskVolumeNote)
        XCTAssertNil(d.changed["q2"], "une seule séance dure allégée")
    }

    func testUneSemaineVoulueLegereNEstPasCoupeeDeuxFois() {
        // Récupération prévue par le plan (100 min après 200) : le risque n'enlève rien de plus.
        let sessions = [easyRun("a", day(26, month: 2), minutes: 100), easyRun("b", day(28, month: 2), minutes: 100),
                        easyRun("e", day(9), minutes: 82), qualityRun("q", day(8))]
        let d = LoadPlanner.decide(items: [], sessions: sessions, isDone: { _ in false }, risk: .high, now: now)
        XCTAssertTrue(d.changed.isEmpty)
        XCTAssertEqual(d.risk, .elevated, "il empêche seulement la hausse")
    }

    func testLaCoupeDeLundiResteQuandLaSemaineEstRecalculee() {
        let last = [easyRun("a", day(26, month: 2), minutes: 140), easyRun("b", day(28, month: 2), minutes: 60)]
        // Une course déjà faite, raccourcie lundi ; les autres sont relues à leur durée d'origine : 175 min sur 200.
        var done = easyRun("d", day(5), minutes: 85)
        done.coachNote = LoadPlanner.riskVolumeNote
        let d = LoadPlanner.decide(items: [], sessions: last + [done, easyRun("e", day(9), minutes: 90)],
                                   isDone: { $0 == "d" }, risk: .high, now: now)
        XCTAssertEqual(d.risk, .high)
        XCTAssertLessThan(d.changed["e"]?.plannedMinutes ?? 90, 90, "elle ne remonte pas à sa durée d'origine")
    }

    func testLeRisqueCoupeAuPlusUneFoisToutesLesQuatreSemaines() {
        func decide(cut: Date) -> LoadDecision {
            var before = easyRun("a", cut, minutes: 60)
            before.coachNote = LoadPlanner.riskVolumeNote
            return LoadPlanner.decide(items: [], sessions: [before, easyRun("e", day(9), minutes: 60), qualityRun("q", day(8))],
                                      isDone: { _ in false }, risk: .high, now: now)
        }
        XCTAssertTrue(decide(cut: day(20, month: 2)).changed.isEmpty, "déjà coupé il y a deux semaines")
        XCTAssertEqual(decide(cut: day(5, month: 2)).changed["e"]?.coachNote, LoadPlanner.riskVolumeNote)
    }

    func testRisqueSeulNAllegePasLeRenfo() {
        let renfo = PlannedSession(id: "r", date: Day.key(day(8)), type: .strength, title: "Renfo")
        let d = LoadPlanner.decide(items: overload, sessions: [renfo, qualityRun("q", day(9))],
                                   isDone: { _ in false }, risk: .high, now: now)
        XCTAssertNil(d.changed["r"])
        XCTAssertEqual(d.changed["q"]?.coachNote, LoadPlanner.riskLightNote, "la première séance dure de course")
    }

    func testRisqueEleveRaccourcitUneSortieLongueEnKm() {
        let long = PlannedSession(id: "l", date: Day.key(day(9)), type: .run, title: "Sortie longue",
                                  run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
                                      RunStep(purpose: "work", goal: StepGoal(type: "distance", value: 15, unit: "km"))])]))
        // Le fractionné du vendredi est la séance dure allégée ; la sortie longue perd 15 %.
        let d = LoadPlanner.decide(items: [], sessions: [qualityRun("q", day(8)), long], isDone: { _ in false },
                                   risk: .high, now: now)
        XCTAssertEqual(d.changed["l"]?.plannedMinutes, 75, "15 km estimés à 90 min, × 0,85 = 76,5, arrondi à 75")
    }

    func testRisqueNAllongeJamaisUneCourse() {
        let d = LoadPlanner.decide(items: [], sessions: [easyRun("e", day(9), minutes: 15)],
                                   isDone: { _ in false }, risk: .high, now: now)
        XCTAssertNil(d.changed["e"], "15 min × 0,85 serait remonté au minimum de 15 min : rien")
    }

    /// #175 : fractionné court (5 × 3 min en zone 4, 15 min) en risque élevé. La version facile fait aussi 15 min
    /// (minimum) : à durée égale, l'intensité part quand même.
    func testRisqueEleveFractionneCourtPerdSonIntensiteADureeEgale() throws {
        let work = RunStep(purpose: "work", goal: StepGoal(type: "time", value: 3, unit: "min"),
                           alert: StepAlert(type: "hrZone", zone: 4))
        let short = PlannedSession(id: "q", date: Day.key(day(8)), type: .run, title: "Fractionné",
                                   run: RunWorkout(blocks: [RunBlock(iterations: 5, steps: [work])]))
        XCTAssertEqual(LoadPlanner.minutes(of: short), 15)
        let d = LoadPlanner.decide(items: overload, sessions: [short], isDone: { _ in false }, risk: .high, now: now)
        let light = try XCTUnwrap(d.changed["q"])
        XCTAssertEqual(light.coachNote, LoadPlanner.riskLightNote)
        XCTAssertEqual(LoadPlanner.minutes(of: light), 15, "jamais plus longue")
        XCTAssertEqual(light.role, .easyRun, "plus d'intensité")
        XCTAssertEqual(light.run?.blocks.first?.steps.first?.alert?.zone, 2)
    }

    /// #175 : une course de 10 min dont la référence de la semaine dernière fait 5 min n'est pas portée à 15 min.
    func testRisqueASurveillerNAllongePasUneCourseCourte() {
        let sessions = [easyRun("e0", day(26, month: 2), minutes: 5), easyRun("e", day(8), minutes: 10)]
        let d = LoadPlanner.decide(items: [], sessions: sessions, isDone: { _ in false }, risk: .elevated, now: now)
        XCTAssertNil(d.changed["e"], "5 min de référence : la course reste à 10 min, pas au minimum de 15 min")
    }

    func testRisqueIgnoreApresUneSemainePlusLegere() {
        // Semaine dernière : 1 séance ; les 3 d'avant : 3 séances chacune → rapport < 1.
        let start = cal.startOfDay(for: monday)
        func ago(_ w: Int, _ d: Int) -> Date { start.addingTimeInterval(Double(-(w + 1) * 7 + d) * 86_400 + 43_200) }
        let items = (1...3).flatMap { w in [0, 2, 4].map { LoadItem(date: ago(w, $0), minutes: 50, effort: 5) } }
            + [LoadItem(date: ago(0, 2), minutes: 50, effort: 5)]
        let d = LoadPlanner.decide(items: items, sessions: [qualityRun("q", day(9)), easyRun("e", day(10), minutes: 60)],
                                   isDone: { _ in false }, risk: .high, now: now)
        XCTAssertTrue(d.changed.isEmpty)
        XCTAssertEqual(d.risk, .normal)
    }

    func testDouleurEtFatiguePassentDevantLeRisque() {
        for note in [LoadPlanner.softRiskNote, LoadPlanner.riskLightNote, LoadPlanner.riskVolumeNote] {
            var s = easyRun("e", day(9))
            s.coachNote = note
            XCTAssertTrue(s.hasSoftCoachChange, note)
        }
    }

    func testDouleurRemplaceUnChangementDuRisque() {
        var q = qualityRun("q", day(9))
        q.coachNote = LoadPlanner.riskLightNote
        let done = easyRun("d", day(7))
        let log = SessionLog(id: UUID(), sessionId: "d", completedAt: day(7), rpe: 6, note: nil, sets: nil,
                             title: nil, kind: nil, pain: SessionPain(zone: "other", marked: true))
        let fd = FeedbackPlanner.decide(session: done, log: log, history: [], sessions: [done, q],
                                        isDone: { $0 == "d" }, now: now)
        XCTAssertEqual(fd.changed["q"]?.coachNote, "Allégée par le coach (douleur signalée)")
    }

    func testSeanceFaiteNeBloquePasLAllegementDeLaSuivante() {
        let d = LoadPlanner.decide(items: overload, sessions: [qualityRun("q1", day(7, hour: 21)), qualityRun("q2", day(9))],
                                   isDone: { $0 == "q1" }, risk: .high, now: now)
        XCTAssertEqual(d.changed["q2"]?.coachNote, LoadPlanner.riskLightNote)
    }

    func testPlafondDeChargeEtRisqueLaPlusCourteDureeReste() {
        // Rapport de charge > 1,3 (plafond à 40 min) et risque élevé (−15 % → 50 min) : 40 min.
        let start = cal.startOfDay(for: monday)
        func ago(_ w: Int, _ d: Int) -> Date { start.addingTimeInterval(Double(-(w + 1) * 7 + d) * 86_400 + 43_200) }
        let items = (0...3).flatMap { w in [0, 2, 4].map { LoadItem(date: ago(w, $0), minutes: 50, effort: 5) } }
            + [LoadItem(date: ago(0, 5), minutes: 50, effort: 8)]  // 1150 / 850 ≈ 1,35
        let sessions = [easyRun("e0", day(26, month: 2), minutes: 40), easyRun("e", day(9), minutes: 60)]
        let d = LoadPlanner.decide(items: items, sessions: sessions, isDone: { _ in false }, risk: .high, now: now)
        XCTAssertEqual(d.changed["e"]?.plannedMinutes, 40)
    }

    func testRisqueEleveNeTouchePasUneSeanceFaite() {
        let d = LoadPlanner.decide(items: [], sessions: [qualityRun("q", day(8)), easyRun("e", day(9))],
                                   isDone: { _ in true }, risk: .high, now: now)
        XCTAssertTrue(d.changed.isEmpty)
    }

    // MARK: Modèles embarqués

    func testLesCinqModelesSeChargentEtDonnentUnScore() throws {
        let model = try XCTUnwrap(InjuryRiskModel(), "les 5 modèles doivent être compilés dans l'app")
        let zeros = Dictionary(uniqueKeysWithValues: InjuryRisk.inputNames.map { ($0, 0.0) })
        let score = try XCTUnwrap(model.score(zeros))
        XCTAssertTrue((0...1).contains(score))
        XCTAssertNil(model.score([:]), "entrées manquantes : pas de score")
    }
}
