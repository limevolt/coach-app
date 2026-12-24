// LongestRunSafetyTests.swift — #179 : aucune course à venir au-delà de +10 % de la plus longue course des
// 30 derniers jours. Une règle = un test. Données fictives ; « maintenant » : mardi 5 mars 2030, 8 h.

import XCTest
@testable import Coach

final class LongestRunSafetyTests: XCTestCase {
    private let cal = Calendar.current
    private var monday: Date { cal.date(from: DateComponents(year: 2030, month: 3, day: 4))! }
    private var now: Date { cal.date(from: DateComponents(year: 2030, month: 3, day: 5, hour: 8))! }

    private func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: monday)! }

    private func run(_ id: String, _ offset: Int, minutes: Double, title: String = "Footing") -> PlannedSession {
        let step = RunStep(purpose: "work", goal: StepGoal(type: "time", value: minutes, unit: "min"),
                           alert: StepAlert(type: "hrZone", zone: 2))
        return PlannedSession(id: id, date: Day.key(day(offset)), type: .run, title: title,
                              run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step])]))
    }

    /// Footings de 45 min les 4 semaines précédentes (plus longue course : 45 min → plafond 49).
    private var history: [LoadItem] {
        (1...4).flatMap { w in [0, 2, 4].map { d in
            LoadItem(date: day(-7 * w + d).addingTimeInterval(43_200), minutes: 45, effort: 4, isRun: true)
        } }
    }

    private func decide(_ sessions: [PlannedSession], items: [LoadItem]? = nil, isDone: @escaping (String) -> Bool = { _ in false },
                        declined: Set<String> = [], risk: RiskLevel = .normal) -> LoadDecision {
        LoadPlanner.decide(items: items ?? history, sessions: sessions, isDone: isDone, declined: declined, risk: risk, now: now)
    }

    func testSortieLongueDuPlanRameneeAuPlafond() {
        let d = decide([run("l", 6, minutes: 90, title: "Sortie longue")])
        XCTAssertEqual(d.changed["l"]?.plannedMinutes, 49, "45 min × 1,10 = 49,5 → 49")
        XCTAssertEqual(d.changed["l"]?.coachNote, LoadPlanner.longestRunNote)
        XCTAssertEqual(d.changed["l"]?.run?.blocks.first?.steps.first?.alert?.zone, 2, "seule la durée change")
    }

    func testSortieAuKmRendueContinueSousLePlafond() {
        let long = PlannedSession(id: "k", date: Day.key(day(6)), type: .run, title: "Sortie longue",
                                  run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
                                      RunStep(purpose: "work", goal: StepGoal(type: "distance", value: 15, unit: "km"))])]))
        let d = decide([long])
        let m = d.changed["k"].map { LoadPlanner.minutes(of: $0) } ?? 999
        XCTAssertLessThanOrEqual(m, 49, "plafond 49 : 45 min (multiple de 5 inférieur)")
    }

    func testNoteDAllegementGardeeApresLePlafond() {
        // Séance allégée (charge inhabituelle) encore au-delà du plafond : plafonnée, mais sa note reste, pour qu'une
        // seule séance soit allégée dans la semaine.
        var l = run("l", 6, minutes: 90, title: "Sortie longue")
        l.coachNote = LoadPlanner.riskLightNote
        let d = decide([l])
        XCTAssertEqual(d.changed["l"]?.plannedMinutes, 49)
        XCTAssertEqual(d.changed["l"]?.coachNote, LoadPlanner.riskLightNote)
    }

    func testCourseSousLePlafondPasTouchee() {
        XCTAssertNil(decide([run("a", 2, minutes: 49)]).changed["a"])
    }

    func testSansHistoriqueDeCoursePasDePlafond() {
        XCTAssertTrue(decide([run("l", 6, minutes: 90, title: "Sortie longue")], items: []).changed.isEmpty)
    }

    func testRepriseApresPlusDeTrenteJoursSansCourse() {
        // Footings il y a 6 à 9 semaines, rien depuis : chaque sortie est limitée à 30 min.
        let old = (6...9).flatMap { w in [0, 2, 4].map { d in
            LoadItem(date: day(-7 * w + d).addingTimeInterval(43_200), minutes: 45, effort: 4, isRun: true)
        } }
        let d = decide([run("e", 2, minutes: 45), run("l", 6, minutes: 80, title: "Sortie longue")], items: old)
        XCTAssertEqual(d.changed["e"]?.plannedMinutes, 30)
        XCTAssertEqual(d.changed["l"]?.plannedMinutes, 30)
    }

    func testEscaliersPasUneReference() {
        // Escaliers peu chargés (effort 2) pour ne pas déclencher la règle de charge.
        let stairs = [LoadItem(date: day(-3), minutes: 90, effort: 2, isRun: true, isStairs: true)]
        let d = decide([run("l", 6, minutes: 90, title: "Sortie longue")], items: history + stairs)
        XCTAssertEqual(d.changed["l"]?.plannedMinutes, 49)
    }

    func testSortieLongueProgressivePlafonnee() {
        let progressive = PlannedSession(id: "p", date: Day.key(day(6)), type: .run, title: "Sortie longue progressive",
                                         run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
                                             RunStep(purpose: "work", goal: StepGoal(type: "time", value: 70, unit: "min"),
                                                     alert: StepAlert(type: "hrZone", zone: 2)),
                                             RunStep(purpose: "work", goal: StepGoal(type: "time", value: 20, unit: "min"),
                                                     alert: StepAlert(type: "hrZone", zone: 4))])]))
        let d = decide([progressive])
        XCTAssertLessThanOrEqual(d.changed["p"].map { LoadPlanner.minutes(of: $0) } ?? 999, 49)
    }

    func testUnRefusDUneAutreRegleNAnnulePasLaSecurite() {
        let d = decide([run("l", 6, minutes: 90, title: "Sortie longue")], declined: ["l"])
        XCTAssertEqual(d.changed["l"]?.plannedMinutes, 49)
    }

    func testCourseAberranteIgnoree() {
        // 3 h enregistrées par erreur il y a 5 jours : la référence reste 45 min.
        let glitch = LoadItem(date: day(-5), minutes: 180, effort: 1, isRun: true)  // effort faible : pas de règle de charge
        XCTAssertEqual(decide([run("l", 6, minutes: 90, title: "Sortie longue")], items: history + [glitch])
            .changed["l"]?.plannedMinutes, 49)
    }

    func testReferenceDesTrenteJoursAvantLaSeance() {
        // 80 min il y a 28 jours (lundi) : plus dans la fenêtre de la sortie de dimanche.
        let old = LoadItem(date: day(-28).addingTimeInterval(43_200), minutes: 80, effort: 5, isRun: true)
        let d = decide([run("l", 6, minutes: 85, title: "Sortie longue")], items: history + [old])
        XCTAssertEqual(d.changed["l"]?.plannedMinutes, 49)
    }

    func testSeanceChangeeParUneRegleForteNonTouchee() {
        var hurt = run("h", 3, minutes: 60)
        hurt.coachNote = "Allégée par le coach (douleur signalée)"
        XCTAssertNil(decide([hurt]).changed["h"], "son annulation doit retrouver sa propre version")
        var copy = run("c", 4, minutes: 60)
        copy.coachNote = ReplacementPlanner.movedPrefix + " mardi"
        XCTAssertNil(decide([copy]).changed["c"], "séance refaite par le coach")
    }

    func testSemaineTresChargeePuisPlafond() {
        // Semaine dernière très chargée (rapport > 1,5) : la sortie de 90 min est allégée (63), puis plafonnée à 49.
        let heavy = (0..<3).map { d in LoadItem(date: day(-7 + 2 * d).addingTimeInterval(50_000), minutes: 45, effort: 8, isRun: true) }
        let d = decide([run("l", 6, minutes: 90, title: "Sortie longue")], items: history + heavy)
        XCTAssertEqual(d.changed["l"]?.plannedMinutes, 49)
    }

    func testDejaSousLePlafondApresUneAutreRegleNonTouchee() {
        var short = run("s", 3, minutes: 40)
        short.coachNote = LoadPlanner.riskVolumeNote
        XCTAssertNil(decide([short]).changed["s"])
    }

    func testSeancesFaitesOuDeQualiteNonTouchees() {
        let quality = PlannedSession(id: "q", date: Day.key(day(3)), type: .run, title: "Fractionné",
                                     run: RunWorkout(blocks: [RunBlock(iterations: 10, steps: [
                                         RunStep(purpose: "work", goal: StepGoal(type: "time", value: 6, unit: "min"),
                                                 alert: StepAlert(type: "hrZone", zone: 4))])]))
        let d = decide([run("f", 2, minutes: 80), quality], isDone: { $0 == "f" })
        XCTAssertTrue(d.changed.isEmpty)
    }

    func testSemaineSuivanteRecalculeeLundiProchain() {
        XCTAssertNil(decide([run("n", 7, minutes: 90, title: "Sortie longue")]).changed["n"])
    }

    func testAppliqueeApresLesAutresRegles() {
        // 80 min = sortie longue, donc séance clé : le risque élevé l'allège (56), puis la sécurité la ramène à 49.
        let d = decide([run("e", 3, minutes: 80)], risk: .high)
        XCTAssertEqual(d.changed["e"]?.plannedMinutes, 49)
        // La note d'allègement reste (une seule séance allégée par semaine) ; la durée est bien plafonnée.
        XCTAssertEqual(d.changed["e"]?.coachNote, LoadPlanner.riskLightNote)
    }

    // MARK: Recalcul quand une séance changée de la semaine est faite (#182)

    private func plan(_ sessions: [PlannedSession]) -> TrainingPlan {
        TrainingPlan(schemaVersion: 1, planId: "fictif", version: 1, title: "Fictif", sessions: sessions)
    }

    /// Recalcul complet comme `PlanStore.readaptLoad` : décision rouverte, décidée, puis appliquée.
    private func recalc(_ existing: ActivityChoices.Adaptation, _ sessions: [PlannedSession], items: [LoadItem]? = nil,
                        isDone: @escaping (String) -> Bool) -> (sessions: [PlannedSession], adaptation: ActivityChoices.Adaptation) {
        let (current, kept) = LoadPlanner.reopened(existing, in: plan(sessions), isDone: isDone,
                                                   today: cal.startOfDay(for: now))
        let d = LoadPlanner.decide(items: items ?? history, sessions: current.sessions, isDone: isDone,
                                   firstDay: day(2), now: now)
        return LoadPlanner.applying(d.changed, to: current.sessions, kept: kept, mayChange: { !$0.isGenerated })
    }

    func testPlafondRecalculeQuandUneSeanceChangeeEstFaite() throws {
        // Lundi : footing « sans progression » fait ; samedi : sortie longue plafonnée à 49 min (référence 45).
        let doneOriginal = run("f", 0, minutes: 50)
        var done = run("f", 0, minutes: 45)
        done.coachNote = LoadPlanner.softNote
        let longOriginal = run("l", 5, minutes: 90, title: "Sortie longue")
        let capped = try XCTUnwrap(decide([longOriginal]).changed["l"])
        XCTAssertEqual(capped.plannedMinutes, 49)
        var existing = ActivityChoices.Adaptation()
        existing.originals = [doneOriginal, longOriginal]
        existing.lightNotes = ["f": LoadPlanner.softNote, "l": LoadPlanner.longestRunNote]
        // La référence change : course de 60 min faite lundi → plafond à 66 min.
        let items = history + [LoadItem(date: day(0).addingTimeInterval(43_200), minutes: 60, effort: 4, isRun: true)]
        let r = recalc(existing, [done, capped], items: items, isDone: { $0 == "f" })
        XCTAssertEqual(r.sessions.first { $0.id == "f" }, done, "séance faite : son changement reste")
        XCTAssertEqual(r.sessions.first { $0.id == "l" }?.plannedMinutes, 66, "plafond recalculé malgré la séance faite")
        XCTAssertEqual(r.adaptation.originals.first { $0.id == "l" }, longOriginal, "version d'origine gardée")
        XCTAssertEqual(r.adaptation.lightNotes["f"], LoadPlanner.softNote)
    }

    func testMarqueurObsoleteNoteFaibleRemplaceeRecalculee() throws {
        // Sortie longue plafonnée, dont la note faible a été remplacée par une autre note faible avant le recalcul.
        let longOriginal = run("l", 5, minutes: 90, title: "Sortie longue")
        var other = run("l", 5, minutes: 80, title: "Sortie longue")
        other.coachNote = LoadPlanner.riskVolumeNote
        XCTAssertTrue(other.hasSoftCoachChange)
        var existing = ActivityChoices.Adaptation()
        existing.originals = [longOriginal]
        existing.lightNotes = ["l": LoadPlanner.longestRunNote]
        let r = recalc(existing, [other], isDone: { _ in false })
        let l = try XCTUnwrap(r.sessions.first { $0.id == "l" })
        XCTAssertEqual(l.plannedMinutes, 49, "plafond réappliqué malgré le marqueur obsolète")
        XCTAssertEqual(r.adaptation.lightNotes["l"], l.coachNote, "marqueur à jour")
        XCTAssertEqual(r.adaptation.originals.filter { $0.id == "l" }, [longOriginal], "version d'origine gardée, une fois")
        // Annulé : la sortie du plan revient.
        let undone = ReplacementPlanner.undo(r.adaptation, in: plan(r.sessions), isDone: { _ in false })
        XCTAssertEqual(undone.sessions.first?.plannedMinutes, 90)
    }

    func testMarqueurAJourNonRepris() {
        // Séance reprise depuis par une règle forte (douleur) : suivi gardé, pas recalculée.
        let longOriginal = run("l", 5, minutes: 90, title: "Sortie longue")
        var pain = run("l", 5, minutes: 60, title: "Sortie longue")
        pain.coachNote = "Allégée par le coach (douleur signalée)"
        var existing = ActivityChoices.Adaptation()
        existing.originals = [longOriginal]
        existing.lightNotes = ["l": LoadPlanner.longestRunNote]
        let r = recalc(existing, [pain], isDone: { _ in false })
        XCTAssertEqual(r.sessions.first, pain)
        XCTAssertEqual(r.adaptation.lightNotes["l"], LoadPlanner.longestRunNote)
    }

    func testLaDouleurPeutRemplacerUneSeancePlafonnee() {
        var capped = run("a", 5, minutes: 49, title: "Sortie longue")  // séance clé
        capped.coachNote = LoadPlanner.longestRunNote
        XCTAssertTrue(capped.hasSoftCoachChange)
        let done = run("d", 1, minutes: 40)
        let log = SessionLog(id: UUID(), sessionId: "d", completedAt: day(1), rpe: 6, note: nil, sets: nil,
                             title: nil, kind: nil, pain: SessionPain(zone: "other", marked: true))
        let fd = FeedbackPlanner.decide(session: done, log: log, history: [], sessions: [done, capped],
                                        isDone: { $0 == "d" }, now: now)
        XCTAssertEqual(fd.changed["a"]?.coachNote, "Allégée par le coach (douleur signalée)")
    }
}
