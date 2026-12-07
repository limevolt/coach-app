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
        XCTAssertLessThanOrEqual(m, 50, "plafond 49, à 5 min près pour une sortie au km")
    }

    func testCourseSousLePlafondPasTouchee() {
        XCTAssertNil(decide([run("a", 2, minutes: 49)]).changed["a"])
    }

    func testSansHistoriqueDeCoursePasDePlafond() {
        XCTAssertTrue(decide([run("l", 6, minutes: 90, title: "Sortie longue")], items: []).changed.isEmpty)
    }

    func testEscaliersPasUneReference() {
        let stairs = [LoadItem(date: day(-3), minutes: 90, effort: 7, isRun: true, isStairs: true)]
        let d = decide([run("l", 6, minutes: 90, title: "Sortie longue")], items: history + stairs)
        XCTAssertEqual(d.changed["l"]?.plannedMinutes, 49)
    }

    func testSeancesFaitesRefuseesOuDeQualiteNonTouchees() {
        let quality = PlannedSession(id: "q", date: Day.key(day(3)), type: .run, title: "Fractionné",
                                     run: RunWorkout(blocks: [RunBlock(iterations: 10, steps: [
                                         RunStep(purpose: "work", goal: StepGoal(type: "time", value: 6, unit: "min"),
                                                 alert: StepAlert(type: "hrZone", zone: 4))])]))
        let d = decide([run("f", 2, minutes: 80), run("r", 4, minutes: 80), quality],
                       isDone: { $0 == "f" }, declined: ["r"])
        XCTAssertTrue(d.changed.isEmpty)
    }

    func testSemaineSuivanteRecalculeeLundiProchain() {
        XCTAssertNil(decide([run("n", 7, minutes: 90, title: "Sortie longue")]).changed["n"])
    }

    func testAppliqueeApresLesAutresRegles() {
        // Risque élevé : le footing de 80 min perd 15 % (68), puis la sécurité le ramène à 49.
        let d = decide([run("e", 3, minutes: 80)], risk: .high)
        XCTAssertEqual(d.changed["e"]?.plannedMinutes, 49)
        XCTAssertEqual(d.changed["e"]?.coachNote, LoadPlanner.longestRunNote)
    }

    func testDouleurEtFatiguePassentDevant() {
        var s = run("a", 2, minutes: 49)
        s.coachNote = LoadPlanner.longestRunNote
        XCTAssertTrue(s.hasSoftCoachChange)
    }
}
