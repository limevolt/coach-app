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

    func testSeanceDEscaliersAllegeeDevientUnFooting() {
        var stairs = intervals()
        stairs.title = "Escaliers"
        stairs.run?.blocks[0].steps[0].goal = StepGoal(type: "distance", value: 200, unit: "m")
        let v = Recovery.todayVersion(stairs, state: .low)
        XCTAssertEqual(v?.title, "Footing facile")
        XCTAssertEqual(v.map { $0.countsAsHard }, false)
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

    private func circuit(rounds: Int) -> PlannedSession {
        PlannedSession(id: "c", date: Day.key(now), type: .circuit, title: "Circuit",
                       circuit: CircuitWorkout(rounds: rounds, workSec: 40, restSec: 20, exercises: []))
    }

    func testCircuitUnTourDePlusSiFraisAPartirDe4Tours() {
        XCTAssertTrue(circuit(rounds: 4).countsAsHard)
        let v = Recovery.todayVersion(circuit(rounds: 4), state: .fresh)
        XCTAssertEqual(v?.circuit?.rounds, 5)
        XCTAssertEqual(v.map { Recovery.changeSummary(from: circuit(rounds: 4), to: $0) }, "5 tours au lieu de 4")
        XCTAssertNil(Recovery.todayVersion(circuit(rounds: 3), state: .fresh), "3 tours : +33 %, trop")
    }

    func testPlusDureBloqueeParLesAutresSignaux() {
        XCTAssertNil(Recovery.todayVersion(intervals(), state: .fresh, allowHarder: false))
        XCTAssertNotNil(Recovery.todayVersion(intervals(), state: .low, allowHarder: false), "plus facile reste possible")
    }

    func testPasDeCranDuMatinApresLeCranDouble() {
        // Déjà montée par les intervalles (le même signal « frais » a pu donner le cran double) : pas un cran de plus.
        var up = intervals()
        up.coachNote = IntervalPlanner.upNote
        XCTAssertNil(Recovery.todayVersion(up, state: .fresh))
        XCTAssertNotNil(Recovery.todayVersion(up, state: .low), "mais elle peut redescendre")
    }

    func testNettementEnBaisseSeanceFacile() {
        let v = Recovery.todayVersion(intervals(), state: .veryLow)
        XCTAssertEqual(v?.coachNote, Recovery.veryLowNote)
        XCTAssertEqual(v.map { $0.countsAsHard }, false)
    }

    func testFraisDemandeUneNuitMesuree() {
        // Tendance haute mais aucune mesure cette nuit : pas « frais ».
        let h = hrv(recent: 70).filter { cal.startOfDay(for: $0.date) != cal.startOfDay(for: now) }
        XCTAssertEqual(state(hrv: h, resting: resting()), .normal)
    }

    func testFraisMaisNuitCourte() {
        let sleep = [RecoveryMeasure(date: cal.startOfDay(for: now), value: 4.5)]
        XCTAssertEqual(state(hrv: hrv(recent: 70), resting: resting(), sleep: sleep), .normal)
    }

    func testBaisseDeTendanceMaisBonneNuit() {
        // Moyenne de la semaine basse, mais la nuit passée est revenue dans la plage : pas « en baisse ».
        var h = hrv(recent: 50)
        h[h.count - 1].value = 62
        XCTAssertEqual(state(hrv: h, resting: resting()), .normal)
    }

    func testCoeurAuReposDuJourPasEncoreCalcule() {
        // Pas encore de valeur aujourd'hui : hier et avant-hier comptent.
        let r = resting(days: 40).enumerated().map { i, m -> RecoveryMeasure in
            var m = m
            if i >= 37 { m.value = 57 }
            return m
        }.dropLast()
        XCTAssertEqual(state(hrv: hrv(), resting: Array(r)), .low)
    }

    func testSommeilParNuitFusionne() {
        let eve = cal.date(byAdding: .hour, value: 22 - 24, to: cal.startOfDay(for: now))!   // 22 h la veille
        let wake = cal.date(byAdding: .minute, value: 5 * 60 + 45, to: cal.startOfDay(for: now))!  // 5 h 45
        // Deux sources qui se recouvrent, découpées en phases avant et après minuit.
        let segments = [(start: eve, end: cal.startOfDay(for: now)), (start: cal.startOfDay(for: now), end: wake),
                        (start: eve.addingTimeInterval(1800), end: wake.addingTimeInterval(-1800))]
        let nights = Recovery.sleepByNight(segments, cal: cal)
        XCTAssertEqual(nights.count, 1)
        XCTAssertEqual(nights.first?.date, cal.startOfDay(for: now))
        XCTAssertEqual(nights.first?.value ?? 0, 7.75, accuracy: 0.01)
    }

    func testTuileAppliqueeOuProposee() {
        XCTAssertEqual(RecoveryTile(harder: false, detail: "", applied: true).actionLabel, "Garder le plan prévu")
        XCTAssertEqual(RecoveryTile(harder: false, detail: "", applied: false).actionLabel, "Alléger")
        XCTAssertEqual(RecoveryTile(harder: true, detail: "", applied: false).actionLabel, "Corser")
        XCTAssertEqual(RecoveryTile(harder: true, detail: "", applied: true).title, "Bien récupéré cette nuit")
    }
}
