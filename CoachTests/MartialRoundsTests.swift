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
        // Atelier par atelier : le sac (6) change à chaque tour, et le renfo (2 à 4) ne se répète pas deux tours de suite.
        XCTAssertEqual(Set(rounds.map { $0[6] }).count, rounds.count)
        for (a, b) in zip(rounds, rounds.dropFirst()) { XCTAssertNotEqual(Array(a[2...4]), Array(b[2...4])) }
        // Cardio (#223) : toujours le tapis de course, à une vitesse qui change d'un tour à l'autre.
        XCTAssertEqual(Set(rounds.map { $0[0] }), ["Tapis de course"])
        let speeds = (1...c.rounds).compactMap { c.exercises(round: $0)[0].targetSpeedKmh }
        XCTAssertEqual(speeds.count, c.rounds)
        XCTAssertGreaterThan(Set(speeds).count, 1)
        // Même structure à chaque tour : 8 exercices, dont 3 de renfo, sac toujours au 7e.
        XCTAssertTrue(rounds.allSatisfy { $0.count == 8 && $0[6].hasSuffix("au sac") })
    }

    // #49 : atelier renfo en 40 s / 20 s (2 ou 3 exercices), cardio et sac enchaînés avec les abdos, 5 tours en 45 min ou 1 h.
    func testStrengthStationIsIntervals() {
        for (minutes, station, count, round) in [(45, 120, 2, 540), (60, 180, 3, 720)] {
            let c = builder(gym: Equipment.fullGym).martialCircuit(minutes: minutes, atGym: true)
            XCTAssertEqual(c.rounds, 5)
            XCTAssertLessThanOrEqual(c.totalSeconds, minutes * 60)
            for r in 1...c.rounds {
                let list = c.exercises(round: r)
                XCTAssertEqual(c.roundSeconds(round: r) + (c.roundRestSec ?? 0), round)
                XCTAssertEqual(list[0].durationSec, station)
                XCTAssertEqual(list.map { c.rest(after: $0) }, [0, 20] + Array(repeating: 20, count: count) + [20, 0, 20])
                let moves = list[2..<(2 + count)]
                XCTAssertTrue(moves.allSatisfy { $0.durationSec == 40 && SessionBuilder.strengthMoves.contains($0.name) })
                XCTAssertTrue(SessionBuilder.upperMoves.contains(list[3].name), "jambes, haut du corps, jambes")
            }
        }
    }

    // #49 : jambes différentes d'une semaine à l'autre, et à deux semaines d'écart ; genou ménagé compris.
    func testLegsChangeFromWeekToWeek() {
        for spared: Set<BodyZone> in [[], [.knee]] {
            let weeks = (0..<6).map { w -> [String] in
                let c = builder(gym: Equipment.fullGym, week: w, spared: spared).martialCircuit(minutes: 45, atGym: true)
                return (1...c.rounds).map { c.exercises(round: $0)[2].name }
            }
            for w in 0..<4 {
                XCTAssertNotEqual(weeks[w], weeks[w + 1], "\(spared) : \(weeks)")
                XCTAssertNotEqual(weeks[w], weeks[w + 2], "\(spared) : \(weeks)")
            }
        }
    }

    // #49 : épaule ou poignet à ménager : pas d'appui sur les mains à l'atelier renfo.
    func testSparedShoulderGetsGentleCore() {
        for zone in [BodyZone.shoulder, .wrist] {
            let c = builder(gym: Equipment.fullGym, spared: [zone]).martialCircuit(minutes: 60, atGym: true)
            for r in 1...c.rounds { XCTAssertTrue(SessionBuilder.gentleUpperMoves.contains(c.exercises(round: r)[3].name)) }
        }
    }

    // #49 : une seule chose monte à la fois : circuit monté (même déjà fait) ou plus de circuit à venir → vitesse gardée.
    func testCardioWaitsWhenTheCircuitRises() {
        let monday = PlanWeeks.start(of: StrictDate.date("2030-01-07")!)
        let week = DateInterval(start: monday, duration: 7 * 86_400)
        let circuit = builder(gym: Equipment.fullGym).martialCircuit(minutes: 45, atGym: true)
        func session(_ date: String, _ note: String?) -> PlannedSession {
            var s = martial([]).with(circuit: circuit)
            s.id = date
            s.date = date
            s.coachNote = note
            return s
        }
        func holds(_ list: [PlannedSession], done: Set<String> = []) -> Bool {
            MartialCardio.holdsRise(list, week: week, firstDay: monday, isDone: done.contains)
        }
        let a = session("2030-01-08", CircuitPlanner.upNote), b = session("2030-01-10", nil)
        XCTAssertTrue(holds([a, b]))
        XCTAssertTrue(holds([a, b], done: [a.id]), "circuit monté déjà fait")
        XCTAssertFalse(holds([b]))
        XCTAssertTrue(holds([b], done: [b.id]), "plus de circuit cette semaine")
    }

    // #49 : circuit allégé avant la mise à jour : son long repos reste.
    func testOldLightCircuitKeepsItsRest() {
        var s = martial([Exercise(name: "Rameur", durationSec: 120, restSec: 20), Exercise(name: "Crunch", durationSec: 40, restSec: 20)])
        s.circuit?.restSec = 120
        s.coachNote = "Allégée par le coach (semaine très chargée)"
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Plan de démo", notes: nil, goals: nil, sessions: [s])
        let c = Bodyweight.withoutRunInPlace(plan, kneeSpared: false).sessions[0].circuit
        XCTAssertEqual(c.map { c in c.exercises.map { c.rest(after: $0) } }, [120, 120])
    }

    // #49 : la séance guidée suit le repos de chaque exercice ; 0 = pas d'écran de repos.
    func testGuidedTimelineUsesOwnRests() throws {
        let c = CircuitWorkout(rounds: 1, workSec: 60, restSec: 20, roundRestSec: nil, prepareSec: 5, exercises: [
            Exercise(name: "Rameur", restSec: 0), Exercise(name: "Crunch", restSec: 30), Exercise(name: "Squat"), Exercise(name: "Pompes")])
        XCTAssertTrue(c.hasOwnRests)
        XCTAssertEqual(c.roundSeconds, 4 * 60 + 30 + 20)
        let config = try XCTUnwrap(IntervalRunConfig.circuit(martial([]).with(circuit: c)))
        XCTAssertEqual(config.segments.filter { $0.kind == .rest }.map(\.seconds), [30, 20])
        XCTAssertEqual(config.segments.reduce(0) { $0 + $1.seconds }, c.totalSeconds)
    }

    // Allégée : jamais plus longue que prévue (les ateliers de 2 ou 3 min ne donnent plus 2 ou 3 min de repos partout).
    func testLightVersionIsNeverLonger() {
        for minutes in [30, 45, 60] {
            let c = builder(gym: Equipment.fullGym).martialCircuit(minutes: minutes, atGym: true)
            let light = martial([]).with(circuit: c).lightened(note: "Allégée (test)").circuit
            XCTAssertLessThan(light?.totalSeconds ?? .max, c.totalSeconds)
            XCTAssertGreaterThanOrEqual(light?.rounds ?? 0, 2)
            XCTAssertEqual(light?.restSec, 40)
            XCTAssertFalse(light?.hasOwnRests ?? true)
        }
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

    // Relecture entraîneur : genou ménagé = ni sauts, ni fentes, ni coups de genou ou de pied, chaque semaine.
    func testSparedKneeKeepsKneeLoadingOut() {
        for atGym in [false, true] {
            for week in 0..<7 {
                let c = builder(gym: Equipment.fullGym, week: week, spared: [.knee]).martialCircuit(minutes: 60, atGym: atGym)
                let all = (1...c.rounds).flatMap { c.exercises(round: $0).map(\.name) }
                let banned = ["Squat sauté", "Burpees", "Jumping jacks", "Fentes alternées", "Genoux au sac",
                              "Coups de pied bas au sac", "Montées de genoux"]
                XCTAssertFalse(all.contains(where: banned.contains), "semaine \(week), salle \(atGym) : \(all)")
            }
        }
    }

    // Tour 1 = mise en route : tapis ou course dehors (#223), et rien d'explosif en renfo ou en cardio.
    func testFirstRoundIsAWarmUp() {
        for atGym in [false, true] {
            for week in 0..<7 {
                let r1 = builder(gym: Equipment.fullGym, week: week).martialCircuit(minutes: 60, atGym: atGym).exercises(round: 1)
                XCTAssertTrue([SessionBuilder.treadmillName, SessionBuilder.outdoorRunName].contains(r1[0].name), "semaine \(week) : \(r1[0].name)")
                XCTAssertFalse(r1.contains { SessionBuilder.isExplosive($0.name) }, "semaine \(week) : \(r1.map(\.name))")
            }
        }
    }

    // Dans un tour : au plus un exercice explosif et un seul atelier qui lève la cuisse.
    func testAtMostOneJumpAndOneHipFlexorPerRound() {
        for atGym in [false, true] {
            for week in 0..<7 {
                let c = builder(gym: Equipment.fullGym, week: week).martialCircuit(minutes: 60, atGym: atGym)
                for r in 1...c.rounds {
                    let names = c.exercises(round: r).map(\.name)
                    XCTAssertLessThanOrEqual(names.filter(SessionBuilder.isExplosive).count, 1, "semaine \(week), tour \(r) : \(names)")
                    XCTAssertLessThanOrEqual(names.filter(SessionBuilder.isHipFlexor).count, 1, "semaine \(week), tour \(r) : \(names)")
                }
            }
        }
    }

    // Deux semaines de suite ne donnent pas le même cycle décalé d'un tour.
    func testNextWeekIsNotTheSameCycle() {
        let a = builder(gym: Equipment.fullGym, week: 2).martialCircuit(minutes: 60, atGym: true)
        let b = builder(gym: Equipment.fullGym, week: 3).martialCircuit(minutes: 60, atGym: true)
        let movesA = (1...a.rounds).map { a.exercises(round: $0)[2...4].map(\.name) }
        let movesB = (1...b.rounds).map { b.exercises(round: $0)[2...4].map(\.name) }
        XCTAssertNotEqual(Array(movesA.dropFirst()), Array(movesB.dropLast()))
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
            XCTAssertEqual(work, c.exercises(round: r).map(\.guidedTitle), "tour \(r)")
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

    private func martial(_ exercises: [Exercise], rounds: Int = 3) -> PlannedSession {
        PlannedSession(id: "m", date: "2030-01-08", time: nil, type: .circuit, title: "Martial cross",
                       notes: nil, run: nil, strength: nil,
                       circuit: CircuitWorkout(rounds: rounds, workSec: 120, restSec: 20, roundRestSec: 20,
                                               prepareSec: 10, exercises: exercises),
                       equipment: nil, originalDate: nil, replaces: nil)
    }

    // Version allégée : les sauts sortent de chaque tour, pas seulement du premier.
    func testLightVersionDropsJumpsInEveryRound() {
        var move = Exercise(name: "Pompes", durationSec: 120)
        move.perRound = [Exercise(name: "Pompes"), Exercise(name: "Squat sauté"), Exercise(name: "Fentes alternées")]
        let light = martial([move]).lightened(note: "Allégée (test)").circuit
        let names = (1...3).compactMap { light?.exercises(round: $0).first?.name }
        XCTAssertFalse(names.contains("Squat sauté"), "\(names)")
    }

    // Relecture entraîneur : un tour 1 explosif ne fait plus disparaître tout l'atelier.
    func testLightVersionKeepsAStationWhoseFirstRoundJumps() {
        var move = Exercise(name: "Squat sauté", durationSec: 120)
        move.perRound = [Exercise(name: "Squat sauté"), Exercise(name: "Pompes"), Exercise(name: "Fentes alternées")]
        let light = martial([move, Exercise(name: "Crunch", durationSec: 40)]).lightened(note: "Allégée (test)").circuit
        XCTAssertEqual(light?.exercises.count, 2, "l'atelier de renfo reste")
        let names = (1...3).compactMap { light?.exercises(round: $0).first?.name }
        XCTAssertEqual(Set(names), ["Pompes", "Fentes alternées"])
        XCTAssertNotNil(light?.exercises.first?.perRound)
    }

    // Gêne au genou : la version allégée retire aussi fentes, coups de genou et coups de pied.
    func testKneePainRemovesKneeLoadingFromTheCircuit() {
        var bag = Exercise(name: "Genoux au sac", durationSec: 120)
        bag.perRound = [Exercise(name: "Genoux au sac"), Exercise(name: "Jab-cross au sac"),
                        Exercise(name: "Coups de pied bas au sac")]
        let session = martial([bag, Exercise(name: "Fentes alternées", durationSec: 120)])
        let knee = session.painLight(note: "Allégée (test)", zone: BodyZone.knee.rawValue).circuit
        let all = (1...3).flatMap { knee?.exercises(round: $0).map(\.name) ?? [] }
        XCTAssertEqual(Set(all), ["Jab-cross au sac"], "\(all)")
        let back = session.painLight(note: "Allégée (test)", zone: BodyZone.back.rawValue).circuit
        XCTAssertEqual(back?.exercises.count, 2, "autre zone : rien de plus retiré")
    }

    // Relecture CodeRabbit : la version allégée garde les règles du tour (pas de doublon, un seul atelier
    // qui lève la cuisse), au lieu de recoller des tours différents.
    func testLightVersionKeepsTheRulesOfEachRound() {
        for atGym in [false, true] {
            for week in 0..<7 {
                let c = builder(gym: Equipment.fullGym, week: week).martialCircuit(minutes: 60, atGym: atGym)
                let light = martial(c.exercises, rounds: c.rounds).lightened(note: "Allégée (test)").circuit
                guard let light else { return XCTFail() }
                for r in 1...c.rounds {
                    let names = light.exercises(round: r).map(\.name)
                    XCTAssertEqual(Set(names).count, names.count, "semaine \(week), tour \(r) : \(names)")
                    XCTAssertLessThanOrEqual(names.filter(SessionBuilder.isHipFlexor).count, 1,
                                             "semaine \(week), tour \(r) : \(names)")
                    XCTAssertFalse(names.contains(where: SessionBuilder.isExplosive), "semaine \(week), tour \(r) : \(names)")
                }
            }
        }
    }

    // Relecture CodeRabbit : la variante maison de la base (durée propre) ne passe pas aux autres tours.
    func testHomeVariantOfTheBaseDoesNotChangeOtherRounds() {
        var bag = Exercise(name: "Jab-cross au sac")
        bag.noEquipment = ExerciseAlternative(name: "Shadow boxing libre", durationSec: 30)
        bag.perRound = [Exercise(name: "Jab-cross au sac"), Exercise(name: "Crochets au sac")]
        var session = martial([bag])
        session.equipment = "none"
        let home = session.effective.circuit
        XCTAssertNil(home?.exercises(round: 2).first?.durationSec, "le tour 2 garde la durée de l'atelier (workSec)")
        XCTAssertEqual(home?.exercises(round: 2).first?.name, "Crochets en shadow boxing")
    }

    // Relecture CodeRabbit : des cycles de longueurs différentes (2 et 3) gardent chacun leur rythme.
    func testLightVersionKeepsCyclesOfDifferentLengths() {
        var a = Exercise(name: "Pompes", durationSec: 120)
        a.perRound = [Exercise(name: "Pompes"), Exercise(name: "Crunch")]
        var b = Exercise(name: "Squat sauté", durationSec: 120)
        b.perRound = [Exercise(name: "Squat sauté"), Exercise(name: "Gainage planche"), Exercise(name: "Russian twist")]
        let light = martial([a, b], rounds: 6).lightened(note: "Allégée (test)").circuit
        XCTAssertEqual((1...6).compactMap { light?.exercises(round: $0).first?.name },
                       ["Pompes", "Crunch", "Pompes", "Crunch", "Pompes", "Crunch"], "atelier sans refus : cycle intact")
        let second = (1...6).compactMap { light?.exercises(round: $0).last?.name }
        XCTAssertFalse(second.contains("Squat sauté"), "\(second)")
        XCTAssertEqual(second[1], "Gainage planche")
        XCTAssertEqual(second[2], "Russian twist")
    }

    // Relecture CodeRabbit : `perRound` vide = pas de variantes ; la variante maison garde sa durée.
    func testEmptyPerRoundKeepsTheHomeVariantDuration() {
        var e = Exercise(name: "Jab-cross au sac", durationSec: 120)
        e.noEquipment = ExerciseAlternative(name: "Shadow boxing libre", durationSec: 30)
        e.perRound = []
        var session = martial([e])
        session.equipment = "none"
        XCTAssertEqual(session.effective.circuit?.exercises(round: 1).first?.durationSec, 30)
    }
}

private extension PlannedSession {
    func with(circuit: CircuitWorkout) -> PlannedSession {
        var s = self
        s.circuit = circuit
        return s
    }
}
