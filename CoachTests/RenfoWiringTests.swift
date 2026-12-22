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
