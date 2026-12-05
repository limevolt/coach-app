// MartialRoundsTests.swift — #157 : en martial cross, mêmes ateliers à chaque tour, mais leur contenu change
// (autre cardio, autre renfo, autres coups au sac, autres abdos). Données fictives uniquement.

import XCTest
@testable import Coach

final class MartialRoundsTests: XCTestCase {
    private func builder(home: Set<Equipment> = [], gym: Set<Equipment>? = nil, week: Int = 0,
                         spared: Set<BodyZone> = []) -> SessionBuilder {
        var profile = AthleteProfile()
        profile.homeEquipment = home
        if let gym { profile.gymEquipment = gym }
        profile.sparedZones = spared
        let settings = PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive", objective: .fitness,
                                    modules: [ModuleChoice(module: .martialCross)], principal: .martialCross,
                                    trainingDays: [2, 4, 7], sessionMinutes: 60, gymDays: [], startLevel: .health,
                                    startDate: "2030-01-07")
        return SessionBuilder(settings: settings, profile: profile,
                              week: PlanWeek(index: week, monday: Date(timeIntervalSince1970: 0), phase: .base,
                                             isDeload: false))
    }

    // Le retour : un seul tour répété 4 ou 5 fois à l'identique.
    func testEachRoundHasDifferentContent() {
        let c = builder(gym: Equipment.fullGym).martialCircuit(minutes: 60, atGym: true)
        XCTAssertGreaterThan(c.rounds, 1)
        XCTAssertTrue(c.variesByRound)
        let rounds = (1...c.rounds).map { c.exercises(round: $0).map(\.name) }
        // Atelier par atelier : renfo (2) et sac (4) changent à chaque tour.
        for station in [2, 4] {
            let names = rounds.map { $0[station] }
            XCTAssertEqual(Set(names).count, names.count, "atelier \(station) : \(names)")
        }
        // Cardio : rameur, course et montées de genoux alternent.
        XCTAssertGreaterThan(Set(rounds.map { $0[0] }).count, 1)
        XCTAssertTrue(rounds.map { $0[0] }.contains("Rameur"))
        // Même structure à chaque tour : 6 ateliers, sac toujours au 5e.
        XCTAssertTrue(rounds.allSatisfy { $0.count == 6 && $0[4].hasSuffix("au sac") })
    }

    func testNoExerciseTwiceInTheSameRound() {
        for week in 0..<7 {
            let c = builder(week: week).martialCircuit(minutes: 60, atGym: false)
            for r in 1...c.rounds {
                let names = c.exercises(round: r).map(\.name)
                XCTAssertEqual(Set(names).count, names.count, "semaine \(week), tour \(r) : \(names)")
            }
        }
    }

    func testDurationAndRoundsUnchanged() {
        let c = builder().martialCircuit(minutes: 60, atGym: false)
        XCTAssertLessThanOrEqual(c.totalSeconds, 60 * 60)
        XCTAssertTrue((1...c.rounds).allSatisfy { c.roundSeconds(round: $0) == c.roundSeconds })
    }

    func testSparedKneeKeepsJumpsOut() {
        let c = builder(spared: [.knee]).martialCircuit(minutes: 60, atGym: false)
        let all = (1...c.rounds).flatMap { c.exercises(round: $0).map(\.name) }
        XCTAssertFalse(all.contains { ["Squat sauté", "Burpees", "Montées de genoux"].contains($0) }, "\(all)")
    }

    // Le déroulé guidé (montre et iPhone) suit le contenu de chaque tour.
    func testGuidedTimelineFollowsEachRound() throws {
        let c = builder(gym: Equipment.fullGym).martialCircuit(minutes: 60, atGym: true)
        let session = PlannedSession(id: "m", date: "2030-01-08", time: nil, type: .circuit, title: "Martial cross",
                                     notes: nil, run: nil, strength: nil, circuit: c, equipment: nil,
                                     originalDate: nil, replaces: nil)
        let config = try XCTUnwrap(IntervalRunConfig.circuit(session))
        for r in 1...c.rounds {
            let work = config.segments.filter { $0.kind == .work && $0.round == r }.map(\.title)
            XCTAssertEqual(work, c.exercises(round: r).map(\.name), "tour \(r)")
        }
    }

    // Plan importé : un atelier peut donner son contenu tour par tour ; repris en boucle s'il y a plus de tours.
    func testPerRoundCyclesAndKeepsTheStationDuration() {
        var bag = Exercise(name: "Jab-cross au sac", durationSec: 180, restSec: 20)
        bag.perRound = [Exercise(name: "Jab-cross au sac"), Exercise(name: "Crochets au sac")]
        let c = CircuitWorkout(rounds: 3, workSec: 180, restSec: 20, roundRestSec: 20, prepareSec: 10, exercises: [bag])
        XCTAssertEqual((1...3).map { c.exercises(round: $0)[0].name },
                       ["Jab-cross au sac", "Crochets au sac", "Jab-cross au sac"])
        XCTAssertEqual(c.exercises(round: 2)[0].durationSec, 180)
        XCTAssertEqual(c.exercises(round: 2)[0].restSec, 20)
        XCTAssertNil(c.exercises(round: 2)[0].perRound)
        XCTAssertTrue(c.variesByRound)
        XCTAssertFalse(CircuitWorkout(rounds: 3, workSec: 60, restSec: 0, roundRestSec: nil, prepareSec: nil,
                                      exercises: [Exercise(name: "Squat")]).variesByRound)
    }

    // À la maison : chaque tour passe en shadow boxing, pas seulement le premier.
    func testHomeVersionConvertsEveryRound() {
        let c = builder(gym: Equipment.fullGym).martialCircuit(minutes: 60, atGym: true)
        let session = PlannedSession(id: "m", date: "2030-01-08", time: nil, type: .circuit, title: "Martial cross",
                                     notes: nil, run: nil, strength: nil, circuit: c, equipment: "none",
                                     originalDate: nil, replaces: nil)
        XCTAssertTrue(session.hasHomeVariant)
        let home = try? XCTUnwrap(session.effective.circuit)
        for r in 1...(home?.rounds ?? 0) {
            let names = home?.exercises(round: r).map(\.name) ?? []
            XCTAssertFalse(names.contains { $0.hasSuffix("au sac") || $0 == "Rameur" }, "tour \(r) : \(names)")
            XCTAssertTrue(names.contains { $0.hasSuffix("en shadow boxing") }, "tour \(r) : \(names)")
        }
    }

    // Version allégée : les sauts sortent de chaque tour, pas seulement du premier.
    func testLightVersionDropsJumpsInEveryRound() {
        var squat = Exercise(name: "Pompes", durationSec: 120)
        squat.perRound = [Exercise(name: "Pompes"), Exercise(name: "Squat sauté"), Exercise(name: "Fentes alternées")]
        let session = PlannedSession(id: "m", date: "2030-01-08", time: nil, type: .circuit, title: "Martial cross",
                                     notes: nil, run: nil, strength: nil,
                                     circuit: CircuitWorkout(rounds: 3, workSec: 120, restSec: 20, roundRestSec: 20,
                                                             prepareSec: 10, exercises: [squat]),
                                     equipment: nil, originalDate: nil, replaces: nil)
        let light = session.lightened(note: "Allégée (test)").circuit
        let names = (1...3).compactMap { light?.exercises(round: $0).first?.name }
        XCTAssertFalse(names.contains("Squat sauté"), "\(names)")
    }
}
