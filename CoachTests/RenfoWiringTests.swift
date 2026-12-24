// RenfoWiringTests.swift — #219, étape 2 : la séance renfo en trois parties dans le plan. Données fictives.

import XCTest
@testable import Coach

final class RenfoWiringTests: XCTestCase {

    private func builder(home: Set<Equipment> = [], index: Int = 0, phase: TrainingPhase = .base) -> SessionBuilder {
        var profile = AthleteProfile()
        profile.homeEquipment = home
        let settings = PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive", objective: .fitness,
                                    modules: [ModuleChoice(module: .strength)], principal: .strength,
                                    trainingDays: [1, 3, 5], sessionMinutes: 45, gymDays: [], startLevel: .health,
                                    startDate: "2030-01-07")
        return SessionBuilder(settings: settings, profile: profile,
                              week: PlanWeek(index: index, monday: Date(timeIntervalSince1970: 0), phase: phase, isDeload: false))
    }

    private func renfoSession(_ length: RenfoLength = .normal, lighter: Bool = false, hard: Bool = false) -> PlannedSession {
        var c = ComposedSession(kind: .strengthLower, minutes: 45)
        c.renfoLength = length
        c.renfoLighterWeek = lighter
        c.renfoHardSameDay = hard
        return builder().build(c, id: "w01-1", date: "2030-01-07")
    }

    func testLaSeanceRenfoEstEnTroisParties() {
        let s = renfoSession()
        let r = try! XCTUnwrap(s.renfo)
        XCTAssertFalse(r.warmup.isEmpty)
        XCTAssertNotNil(r.wod)
        XCTAssertFalse(r.cooldown.isEmpty)
        XCTAssertEqual(r.context?.zone, "lower")
        XCTAssertEqual(r.context?.plannedLength, .normal)
    }

    func testStrengthGardeUneVersionEnSeries() {
        let s = renfoSession()
        let names = s.strength?.exercises.map(\.name) ?? []
        XCTAssertEqual(names.first, s.renfo?.warmup.first?.name)
        XCTAssertTrue(names.contains(s.renfo!.wod!.exercises[0].name))
        XCTAssertEqual(names.last, s.renfo?.cooldown.last?.name)
    }

    func testPyramideTourParTourDansLaVersionEnSeries() {
        let r = renfoSession().renfo!
        let wod = r.wod!
        let flat = r.flattened.exercises.filter { $0.notes?.hasPrefix("WOD") == true }
        XCTAssertEqual(flat.count, wod.roundReps!.count * wod.exercises.count)
        XCTAssertEqual(flat.map { $0.reps ?? 0 }, wod.roundReps!.flatMap { $0 })
        XCTAssertTrue(flat.allSatisfy { $0.sets == 1 && $0.restSec == 0 })
        XCTAssertEqual(flat.first?.notes, "WOD · tour 1/5")
    }

    func testLaDureeDeLaSeanceEstLEstimation() {
        let s = renfoSession()
        XCTAssertEqual(LoadPlanner.minutes(of: s), Double(RenfoDuration.estimate(s.renfo!)) / 60, accuracy: 0.01)
    }

    func testLaSeanceSeRefaitDepuisSonContexte() {
        let s = renfoSession()
        let again = RenfoBuilder(context: s.renfo!.context!)!.build()
        XCTAssertEqual(again, s.renfo)
    }

    func testMaterielDeLaMaisonUtilise() {
        var c = ComposedSession(kind: .strengthUpper, minutes: 45)
        c.renfoLength = .normal
        let s = builder(home: [.pullUpBar]).build(c, id: "w01-1", date: "2030-01-07")
        XCTAssertTrue(s.renfo!.blocks[0].exercises.contains { $0.name == "Tractions" })
    }

    // MARK: Plan entier

    func testChaqueRenfoDuPlanALaNouvelleForme() throws {
        var settings = PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive", objective: .fitness,
                                    modules: [ModuleChoice(module: .strength)], principal: .strength,
                                    trainingDays: [1, 3, 5], sessionMinutes: 45, gymDays: [], startLevel: .health,
                                    startDate: "2030-01-07")
        settings.startingPoint = nil
        let plan = try PlanGenerator(settings: settings, profile: AthleteProfile(), start: .unknown)
            .generate(today: PlanDate.date("2030-01-07")!).plan
        let renfo = plan.sessions.filter { $0.type == .strength }
        XCTAssertFalse(renfo.isEmpty)
        XCTAssertTrue(renfo.allSatisfy { $0.renfo?.context != nil }, "\(renfo.map(\.title))")
        // Une semaine avec plusieurs renfo : pas toutes de la même longueur.
        let byWeek = Dictionary(grouping: renfo) { $0.id.prefix(3) }
        if let several = byWeek.values.first(where: { $0.count >= 2 }) {
            XCTAssertGreaterThan(Set(several.compactMap { $0.renfo?.length }).count, 1)
        }
    }

    // MARK: Forme du jour

    func testFraisUnCranPlusLong() throws {
        let v = try XCTUnwrap(Recovery.todayVersion(renfoSession(.normal), state: .fresh))
        XCTAssertEqual(v.renfo?.length, .long)
        XCTAssertEqual(v.coachNote, Recovery.harderNote)
        XCTAssertEqual(v.strength, v.renfo?.flattened)
        XCTAssertEqual(Recovery.changeSummary(from: renfoSession(.normal), to: v), "Séance longue au lieu de normale")
    }

    func testEnBaisseUnCranPlusCourt() {
        XCTAssertEqual(Recovery.todayVersion(renfoSession(.normal), state: .low)?.renfo?.length, .short)
    }

    func testNettementEnBaisseVersionCalme() {
        let v = Recovery.todayVersion(renfoSession(.long), state: .veryLow)
        XCTAssertEqual(v?.renfo?.length, .calm)
        XCTAssertNil(v?.renfo?.wod)
    }

    func testFraisMaisSemaineAllegeePasDeLongue() {
        XCTAssertNil(Recovery.todayVersion(renfoSession(.normal, lighter: true), state: .fresh))
    }

    func testFraisMaisHausseBloqueeRienNeChange() {
        XCTAssertNil(Recovery.todayVersion(renfoSession(.normal), state: .fresh, allowHarder: false))
    }

    // MARK: Durée choisie et allègement

    func testDureeChoisie() {
        XCTAssertEqual(RenfoLength.forMinutes(20), .short)
        XCTAssertEqual(RenfoLength.forMinutes(30), .normal)
        XCTAssertEqual(RenfoLength.forMinutes(45), .long)
    }

    func testAllegerDonneLaVersionCalme() {
        let light = renfoSession(.normal).lightened(note: "x")
        XCTAssertEqual(light.renfo?.length, .calm)
        XCTAssertEqual(light.strength, light.renfo?.flattened)
    }

    func testAncienPlanSansRenfoInchange() throws {
        let old = PlannedSession(id: "x", date: "2030-01-07", time: nil, type: .strength, title: "Renfo", notes: nil,
                                 run: nil, strength: StrengthWorkout(exercises: [RenfoBuilder.ex("Squat", sets: 3, reps: 10, rest: 60)]),
                                 circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
        let back = try JSONDecoder().decode(PlannedSession.self, from: JSONEncoder().encode(old))
        XCTAssertNil(back.renfo)
        XCTAssertEqual(back.strength, old.strength)
    }
}

// MARK: Séance guidée : WOD et Finisher chronométrés (#219, étape 3)

final class RenfoChronoTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    private func session(_ block: RenfoBlock) -> RenfoSession {
        RenfoSession(length: .normal, warmup: [], blocks: [block], cooldown: [])
    }
    private let pyramid = RenfoBlock(kind: .wod, format: .forTime, detail: "", exercises: [RenfoBuilder.ex("Squat"), RenfoBuilder.ex("Pompes")],
                                     roundReps: [[2, 2], [1, 1]], capSec: nil, recordKey: "k", increase: 0)

    func testSegmentsDansLaVersionEnSeries() {
        let r = RenfoBuilder(zone: .lower, length: .normal, weekIndex: 0).build()
        let flat = r.flattened.exercises
        let wod = r.chronoSegments.first { $0.kind == .wod }!
        XCTAssertEqual(flat[wod.lower].notes, "WOD · tour 1/5")
        XCTAssertEqual(flat[wod.upper - 1].notes, "WOD · tour 5/5")
        XCTAssertEqual(wod.rounds, 5)
        let fin = r.chronoSegments.first { $0.kind == .finisher }!
        XCTAssertEqual(fin.lower, wod.upper)
        XCTAssertEqual(fin.capSec, 240)
    }

    func testPyramidePretPuisChronoEtTempsParTour() {
        let s = session(pyramid)
        let ex = s.flattened.exercises
        var c = StrengthClock()
        c.begin(ex, at: t0, chrono: s.chronoSegments)
        c.tick(ex, at: at(5))
        XCTAssertEqual(c.step, .ready)
        c.tick(ex, at: at(10))
        XCTAssertEqual(c.step, .work)
        XCTAssertEqual(c.chronoRound, 1)
        c.setDone(ex, at: at(20))
        c.setDone(ex, at: at(30))
        XCTAssertEqual(c.chronoRound, 2)
        c.setDone(ex, at: at(40))
        c.setDone(ex, at: at(50))
        XCTAssertTrue(c.finished)
        XCTAssertEqual(c.chronoResults?.first?.sec, 40)
        XCTAssertEqual(c.chronoResults?.first?.splits, [20, 40])
    }

    func testPauseArreteLeChrono() {
        let s = session(pyramid)
        let ex = s.flattened.exercises
        var c = StrengthClock()
        c.begin(ex, at: t0, chrono: s.chronoSegments)
        c.tick(ex, at: at(5))
        c.tick(ex, at: at(10))
        c.togglePause(at: at(15))
        XCTAssertEqual(c.chronoElapsed(at: at(100)), 5)
        c.togglePause(at: at(25))
        for t in [30.0, 35, 40, 45] { c.setDone(ex, at: at(t)) }
        XCTAssertEqual(c.chronoResults?.first?.sec, 25)
    }

    func testMaxDeToursSArreteALaFinDuTemps() {
        let amrap = RenfoBlock(kind: .wod, format: .amrap, detail: "", exercises: [RenfoBuilder.ex("Squat", reps: 10), RenfoBuilder.ex("Pompes", reps: 10)],
                               roundReps: nil, capSec: 60, recordKey: "k", increase: 0)
        let s = session(amrap)
        let ex = s.flattened.exercises
        XCTAssertEqual(ex.count, 8)
        var c = StrengthClock()
        c.begin(ex, at: t0, chrono: s.chronoSegments)
        c.tick(ex, at: at(5))
        c.tick(ex, at: at(10))
        c.setDone(ex, at: at(20))
        c.setDone(ex, at: at(30))
        c.setDone(ex, at: at(45))
        XCTAssertEqual(c.chronoRoundsDone, 1.5)
        XCTAssertEqual(c.chronoRemaining(at: at(50)), 20)
        c.tick(ex, at: at(71))
        XCTAssertTrue(c.finished)
        XCTAssertEqual(c.chronoResults?.first?.rounds, 1.5)
        XCTAssertEqual(c.chronoResults?.first?.sec, 60)
    }

    func testSansBlocChronometreRienNeChange() {
        let ex = [RenfoBuilder.ex("Squat", sets: 1, reps: 10, rest: 0)]
        var c = StrengthClock()
        c.begin(ex, at: t0)
        c.tick(ex, at: at(5))
        XCTAssertEqual(c.step, .work)
        XCTAssertNil(c.currentChrono())
    }
}
