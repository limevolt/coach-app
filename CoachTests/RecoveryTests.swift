// RecoveryTests.swift — #186 : récupération du matin. Une règle = un test. Données fictives.

import XCTest
@testable import Coach

final class RecoveryTests: XCTestCase {
    private let cal = Calendar.current
    private var now: Date { cal.date(from: DateComponents(year: 2030, month: 3, day: 5, hour: 7))! }

    private func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now))!.addingTimeInterval(3 * 3600) }

    /// VFC sur `days` jours, valeur `base` en alternance ± 5 ms ; les 7 derniers jours à `recent`.
    private func hrv(days: Int = 40, base: Double = 60, recent: Double? = nil) -> [RecoveryMeasure] {
        (0..<days).map { i -> RecoveryMeasure in
            let offset = -(days - 1) + i
            let v = offset > -7 ? (recent ?? base) : base + (i.isMultiple(of: 2) ? 5 : -5)
            return RecoveryMeasure(date: day(offset), value: v)
        }
    }

    private func resting(days: Int = 40, base: Double = 50, lastTwo: Double? = nil) -> [RecoveryMeasure] {
        (0..<days).map { i -> RecoveryMeasure in
            let offset = -(days - 1) + i
            return RecoveryMeasure(date: day(offset), value: offset > -2 ? (lastTwo ?? base) : base)
        }
    }

    private func state(hrv h: [RecoveryMeasure], resting r: [RecoveryMeasure] = [], sleep: [RecoveryMeasure] = []) -> RecoveryState {
        Recovery.state(hrv: h, restingHR: r, sleep: sleep, now: now, cal: cal)
    }

    // MARK: État de la nuit

    func testDansLaNormale() {
        XCTAssertEqual(state(hrv: hrv(), resting: resting()), .normal)
    }

    func testFrais() {
        XCTAssertEqual(state(hrv: hrv(recent: 70), resting: resting()), .fresh)
    }

    func testFraisMaisCoeurAuReposHaut() {
        // VFC haute mais cœur au repos +6 deux jours : en baisse (le plus prudent l'emporte).
        XCTAssertEqual(state(hrv: hrv(recent: 70), resting: resting(lastTwo: 56)), .low)
    }

    func testEnBaisseParLaVFC() {
        XCTAssertEqual(state(hrv: hrv(recent: 50), resting: resting()), .low)
    }

    func testEnBaisseParLeCoeurAuRepos() {
        XCTAssertEqual(state(hrv: hrv(), resting: resting(lastTwo: 56)), .low)
        XCTAssertEqual(state(hrv: hrv(), resting: resting(lastTwo: 54)), .normal, "sous +5 : normal")
    }

    func testEnBaisseParLeSommeil() {
        let sleep = [RecoveryMeasure(date: cal.startOfDay(for: now), value: 5.5),
                     RecoveryMeasure(date: cal.startOfDay(for: day(-1)), value: 5)]
        XCTAssertEqual(state(hrv: hrv(), resting: resting(), sleep: sleep), .low)
        let oneNight = [RecoveryMeasure(date: cal.startOfDay(for: now), value: 5.5),
                        RecoveryMeasure(date: cal.startOfDay(for: day(-1)), value: 7.5)]
        XCTAssertEqual(state(hrv: hrv(), resting: resting(), sleep: oneNight), .normal, "une seule nuit courte")
    }

    func testNettementEnBaisse() {
        XCTAssertEqual(state(hrv: hrv(recent: 50), resting: resting(lastTwo: 56)), .veryLow)
    }

    func testPasAssezDeMesures() {
        XCTAssertEqual(state(hrv: hrv(days: 15, recent: 40)), .unknown)
        XCTAssertEqual(Recovery.readiness(hrv: hrv(days: 15), now: now, cal: cal), .nightsLeft(6))
        XCTAssertEqual(Recovery.readiness(hrv: hrv(), now: now, cal: cal), .ready)
    }

    func testValeursAberrantesIgnorees() {
        // Une VFC de 400 ms cette nuit ne fait pas passer « frais ».
        let h = hrv() + [RecoveryMeasure(date: now, value: 400)]
        XCTAssertEqual(state(hrv: h, resting: resting()), .normal)
    }

    // MARK: Séance du jour

    private func intervals(reps: Int = 4) -> PlannedSession {
        let warm = RunStep(purpose: nil, goal: StepGoal(type: "time", value: 15, unit: "min"), alert: StepAlert(type: "hrZone", zone: 2))
        return PlannedSession(id: "q", date: Day.key(now), type: .run, title: "Intervalles longs",
                              run: RunWorkout(warmup: warm, blocks: [RunBlock(iterations: reps, steps: [
                                  RunStep(purpose: "work", goal: StepGoal(type: "time", value: 240, unit: "s"), alert: StepAlert(type: "hrZone", zone: 4)),
                                  RunStep(purpose: "recovery", goal: StepGoal(type: "time", value: 120, unit: "s"), alert: nil)])]))
    }

    func testFraisUnCranDePlus() {
        let v = Recovery.todayVersion(intervals(), state: .fresh)
        XCTAssertEqual(v?.run?.blocks.first?.steps.first?.goal.value, 270)
        XCTAssertEqual(v?.coachNote, Recovery.harderNote)
        XCTAssertEqual(v.map { Recovery.changeSummary(from: intervals(), to: $0) }, "4 × 4 min 30 au lieu de 4 × 4 min")
    }

    func testEnBaisseUnCranDeMoins() {
        let v = Recovery.todayVersion(intervals(), state: .low)
        XCTAssertEqual(v?.run?.blocks.first?.steps.first?.goal.value, 210)
        XCTAssertEqual(v?.coachNote, Recovery.easierNote)
    }

    func testFraisRespecteLaDureeDeSeance() {
        // 15 min d'échauffement + 4 × (4 min 30 + 2 min) = 41 min : au-delà de 40, pas de version plus dure.
        XCTAssertNil(Recovery.todayVersion(intervals(), state: .fresh, sessionMinutes: 40))
    }

    func testNormalOuInconnuRienNeChange() {
        XCTAssertNil(Recovery.todayVersion(intervals(), state: .normal))
        XCTAssertNil(Recovery.todayVersion(intervals(), state: .unknown))
    }

    func testFootingEtSeanceDejaChangeeIntouches() {
        let footing = PlannedSession(id: "f", date: Day.key(now), type: .run, title: "Footing",
                                     run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
                                         RunStep(purpose: "work", goal: StepGoal(type: "time", value: 40, unit: "min"),
                                                 alert: StepAlert(type: "hrZone", zone: 2))])]))
        XCTAssertNil(Recovery.todayVersion(footing, state: .low))
        var changed = intervals()
        changed.coachNote = LoadPlanner.heartBrakeNote
        XCTAssertNil(Recovery.todayVersion(changed, state: .low))
    }

    func testCircuitUnTourDePlusSiFrais() {
        let circuit = PlannedSession(id: "c", date: Day.key(now), type: .circuit, title: "Circuit",
                                     circuit: CircuitWorkout(rounds: 3, workSec: 40, restSec: 20, exercises: []))
        guard circuit.countsAsHard else { return }
        let v = Recovery.todayVersion(circuit, state: .fresh)
        XCTAssertEqual(v?.circuit?.rounds, 4)
        XCTAssertEqual(v.map { Recovery.changeSummary(from: circuit, to: $0) }, "4 tours au lieu de 3")
    }

    func testTuileAppliqueeOuProposee() {
        XCTAssertEqual(RecoveryTile(harder: false, detail: "", applied: true).actionLabel, "Garder le plan prévu")
        XCTAssertEqual(RecoveryTile(harder: false, detail: "", applied: false).actionLabel, "Alléger")
        XCTAssertEqual(RecoveryTile(harder: true, detail: "", applied: false).actionLabel, "Corser")
        XCTAssertEqual(RecoveryTile(harder: true, detail: "", applied: true).title, "Bien récupéré cette nuit")
    }
}
