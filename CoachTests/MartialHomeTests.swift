// MartialHomeTests.swift — martial cross à la maison : « sans matériel » dans Adapter, shadow boxing
// à la place du sac, burpees plutôt que course sur place ou tapis, fiche « Comment faire ? » jamais vide.
// Données fictives uniquement.

import XCTest
@testable import Coach

final class MartialHomeTests: XCTestCase {
    private func martial(equipment: String? = nil) -> PlannedSession {
        PlannedSession(id: "m", date: "2030-01-08", time: nil, type: .circuit, title: "Martial cross",
                       notes: "- Il faut un **sac de frappe**.", run: nil, strength: nil,
                       circuit: CircuitWorkout(rounds: 4, workSec: 120, restSec: 20, roundRestSec: 20, prepareSec: 10,
                                               exercises: [
                                                   Exercise(name: "Course sur place ou tapis", durationSec: 120),
                                                   Exercise(name: "Jab-cross au sac", durationSec: 120),
                                                   Exercise(name: "Coups de pied bas au sac", durationSec: 120),
                                                   Exercise(name: "Crunch", durationSec: 40)
                                               ]),
                       equipment: equipment, originalDate: nil, replaces: nil)
    }

    // Avant : « Adapter » sur un martial cross ne proposait que « C'est déjà la séance prévue ».
    func testMartialOffersTheEquipmentChoice() {
        XCTAssertTrue(ActivityChoice.martial.hasEquipmentChoice)
        XCTAssertTrue(ActivityChoice.strength.hasEquipmentChoice)
        XCTAssertFalse(ActivityChoice.run.hasEquipmentChoice)
        XCTAssertFalse(ActivityChoice.stairs.hasEquipmentChoice)
        XCTAssertEqual(AdaptSessionView.buttonTitle(choice: .martial, isSame: true, unchanged: false, noEquipment: true),
                       "Faire sans matériel")
        XCTAssertEqual(AdaptSessionView.activityNotes(choice: .martial, isSame: true, noEquipment: true, madeTitle: nil),
                       "Les exercices au sac passent en shadow boxing, même durée.")
        XCTAssertEqual(AdaptSessionView.activityNotes(choice: .martial, isSame: false, noEquipment: true, madeTitle: nil),
                       "Les exercices au sac passent en shadow boxing, même durée.",
                       "pas de « Il faut un sac de frappe » quand on choisit sans matériel")
    }

    func testBagExercisesBecomeShadowBoxingWithTheSameDuration() {
        let home = martial(equipment: "none").effective
        let names = home.circuit?.exercises.map(\.name) ?? []
        XCTAssertFalse(names.contains { $0.localizedCaseInsensitiveContains("sac") }, "\(names)")
        XCTAssertTrue(names.contains("Jab-cross en shadow boxing"))
        XCTAssertTrue(names.contains("Coups de pied bas en shadow boxing"))
        XCTAssertEqual(home.circuit?.exercises[1].durationSec, 120)
        XCTAssertFalse(home.circuit?.exercises[1].instructions?.isEmpty ?? true)
        XCTAssertFalse(home.notes?.contains("sac de frappe") ?? true, home.notes ?? "")
    }

    func testTreadmillBecomesHomeCardioWithoutEquipment() {
        let home = martial(equipment: "none").effective
        let cardio = home.circuit?.exercises.first
        XCTAssertEqual(cardio?.name, Bodyweight.homeCardioName)
        XCTAssertEqual(cardio?.durationSec, 120)
        XCTAssertFalse(cardio?.instructions?.isEmpty ?? true)
        XCTAssertFalse(cardio?.instructions?.contains { $0.localizedCaseInsensitiveContains("sur place") } ?? true)
    }

    func testNoRunInPlaceSuggestedForCardioMachines() {
        XCTAssertFalse(Bodyweight.homeText("10 min de tapis de course").localizedCaseInsensitiveContains("sur place"))
        let rower = Bodyweight.convert(Exercise(name: "Rameur", durationSec: 300))
        XCTAssertEqual(rower.name, Bodyweight.homeCardioName)
        XCTAssertFalse(rower.instructions?.contains { $0.localizedCaseInsensitiveContains("sur place") } ?? true)
        XCTAssertFalse(rower.instructions?.contains { $0.localizedCaseInsensitiveContains("montées de genoux") } ?? true)
    }

    // Anciens plans enregistrés : plus de « course sur place » au chargement.
    func testOldPlansLoseRunInPlace() {
        var old = martial()
        old.circuit?.exercises.append(Exercise(name: "Course sur place", durationSec: 180))
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Plan de démo", sessions: [old])
        let names = Bodyweight.withoutRunInPlace(plan, kneeSpared: false).sessions[0].circuit?.exercises.map(\.name) ?? []
        XCTAssertEqual(names.first, "Tapis de course")
        XCTAssertTrue(names.contains(Bodyweight.homeCardioName))
        XCTAssertFalse(names.contains { $0.localizedCaseInsensitiveContains("sur place") }, "\(names)")
        let knee = Bodyweight.withoutRunInPlace(plan, kneeSpared: true).sessions[0]
        XCTAssertEqual(knee.circuit?.exercises.last?.name, Bodyweight.kneeCardioName)
        // Et « sans matériel » respecte le genou grâce à la variante enregistrée.
        var kneeHome = knee
        kneeHome.equipment = "none"
        XCTAssertEqual(kneeHome.effective.circuit?.exercises.first?.name, Bodyweight.kneeCardioName)
    }

    func testMigrationCoversEveryRound() throws {
        var old = martial()
        var station = Exercise(name: "Course sur place", durationSec: 120)
        station.perRound = [Exercise(name: "Course sur place", durationSec: 120), Exercise(name: "Rameur", durationSec: 120),
                            Exercise(name: "Course sur place ou tapis", durationSec: 120)]
        old.circuit?.exercises = [station]
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Plan de démo", sessions: [old])
        let c = try XCTUnwrap(Bodyweight.withoutRunInPlace(plan, kneeSpared: false).sessions[0].circuit)
        XCTAssertEqual(c.exercises[0].perRound?.map(\.name), [Bodyweight.homeCardioName, "Rameur", "Tapis de course"])
        XCTAssertFalse((1...3).flatMap { c.exercises(round: $0).map(\.name) }.contains { $0.localizedCaseInsensitiveContains("sur place") })
    }

    func testMigrationKeepsTheCircuitDurationAndCoversOldMachines() {
        var old = martial()
        old.circuit?.exercises = [Exercise(name: "Course sur place"), Exercise(name: "Rameur", durationSec: 120)]
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Plan de démo", sessions: [old])
        let migrated = Bodyweight.withoutRunInPlace(plan, kneeSpared: true).sessions[0]
        XCTAssertNil(migrated.circuit?.exercises[0].durationSec, "pas de durée = durée du circuit")
        XCTAssertEqual(migrated.circuit?.exercises[1].name, "Rameur")
        var home = migrated
        home.equipment = "none"
        XCTAssertEqual(home.effective.circuit?.exercises[1].name, Bodyweight.kneeCardioName)
    }

    func testMigrationKeepsDurationsForOldTreadmillAndMachinesInReps() {
        var old = martial(equipment: "none")
        old.circuit?.exercises = [Exercise(name: "Course sur place ou tapis"), Exercise(name: "Rameur", reps: 500)]
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Plan de démo", sessions: [old])
        let home = Bodyweight.withoutRunInPlace(plan, kneeSpared: false).sessions[0].effective
        XCTAssertEqual(home.circuit?.exercises[0].name, Bodyweight.homeCardioName)
        XCTAssertNil(home.circuit?.exercises[0].durationSec, "durée du circuit, pas 5 min")
        let knee = Bodyweight.withoutRunInPlace(plan, kneeSpared: true).sessions[0].effective
        XCTAssertEqual(knee.circuit?.exercises[1].name, Bodyweight.kneeCardioName)
        XCTAssertNil(knee.circuit?.exercises[1].reps, "pas 500 répétitions de shadow boxing")
        XCTAssertEqual(knee.circuit?.exercises[1].durationSec, 300)
    }

    // Séance allégée : le shadow boxing reste, « Box jump » part, et le sans matériel n'a pas de sauts.
    func testLightenedCircuitStaysCalmWithoutEquipment() {
        var treadmill = Exercise(name: "Tapis de course", durationSec: 120)
        treadmill.noEquipment = Bodyweight.homeCardioAlternative(kneeSpared: false)
        let session = PlannedSession(id: "l", date: "2030-01-08", type: .circuit, title: "Martial cross",
                                     circuit: CircuitWorkout(rounds: 5, workSec: 120, restSec: 20, exercises: [
                                         treadmill, Exercise(name: Bodyweight.kneeCardioName), Exercise(name: "Box jump")]))
        var light = session.lightened(note: "test")
        XCTAssertEqual(light.circuit?.exercises.map(\.name), ["Tapis de course", Bodyweight.kneeCardioName])
        light.equipment = "none"
        let names = light.effective.circuit?.exercises.map(\.name) ?? []
        XCTAssertFalse(names.contains { $0.localizedCaseInsensitiveContains("burpee") || $0.localizedCaseInsensitiveContains("jumping") },
                       "\(names)")
    }

    func testGroupClassHasNoHomeVariant() {
        let lesson = PlannedSession(id: "c", date: "2030-01-09", time: nil, type: .circuit, title: "Cours de martial cross",
                                    notes: nil, run: nil, strength: nil,
                                    circuit: CircuitWorkout(rounds: 1, workSec: 3600, restSec: 0, roundRestSec: nil, prepareSec: 5,
                                                            exercises: [Exercise(name: "Cours de martial cross", durationSec: 3600)]),
                                    equipment: nil, originalDate: nil, replaces: nil)
        XCTAssertTrue(lesson.isMartial)
        XCTAssertFalse(lesson.hasHomeVariant)
        XCTAssertTrue(martial().hasHomeVariant)
    }

    // Relecture : « au sac » d'un renfo (sac à dos, sac lesté) n'est pas un sac de frappe.
    func testBackpackIsNotAPunchingBag() {
        let strength = PlannedSession(id: "s", date: "2030-01-10", time: nil, type: .strength, title: "Renfo",
                                      notes: nil, run: nil,
                                      strength: StrengthWorkout(exercises: [Exercise(name: "Squat au sac lesté", sets: 3, reps: 10)]),
                                      circuit: nil, equipment: "none", originalDate: nil, replaces: nil)
        XCTAssertFalse(strength.effective.strength?.exercises.first?.name.contains("shadow") ?? true)
        XCTAssertFalse(Bodyweight.isBagExercise(Exercise(name: "Rowing au sac à dos")))
        XCTAssertTrue(Bodyweight.isBagExercise(Exercise(name: "Crochets au sac")))
    }

    func testCrunchIsUnchangedAtHome() {
        XCTAssertEqual(martial(equipment: "none").effective.circuit?.exercises.last?.name, "Crunch")
    }

    func testCoachVariantWinsOverShadowBoxing() {
        let e = Exercise(name: "Jab-cross au sac", durationSec: 60,
                         noEquipment: ExerciseAlternative(name: "Burpees"))
        XCTAssertEqual(Bodyweight.convert(e).name, "Burpees")
    }

    // Fiche « Comment faire ? » : les exercices du moteur sans animation ont des consignes écrites.
    func testEveryEngineExerciseWithoutAnimationHasSteps() {
        let names = SessionBuilder.boxing + SessionBuilder.strengthMoves + SessionBuilder.abs
            + ["Course sur place", "Rameur", "Nordic curl", "Tractions", "Pompes piquées",
               "Développé au-dessus de la tête", "Dead bug", "Jab-cross en shadow boxing"]
        for name in names where ExerciseLibrary.animation(forName: name)?.steps.isEmpty ?? true {
            XCTAssertNotNil(ExerciseSteps.steps(forName: name), "pas de consignes pour « \(name) »")
        }
    }

    func testMostPreciseStepsWin() {
        XCTAssertEqual(ExerciseSteps.steps(forName: "Jab-cross-crochet au sac")?.contains { $0.hasPrefix("Crochet") }, true)
        XCTAssertEqual(ExerciseSteps.steps(forName: "Montées de genoux")?.first?.contains("Cours sur place"), true)
        XCTAssertNil(ExerciseSteps.steps(forName: "Rétractions scapulaires"), "« traction » seulement en début de mot")
        XCTAssertNil(ExerciseSteps.steps(forName: "Exercice inconnu"))
    }
}

/// Règle du moteur (#49, #132, #223) : atelier cardio = course ou rameur, jamais de frappe ni de poids du corps.
final class MartialCardioEngineTests: XCTestCase {
    private func builder(home: Set<Equipment>, knee: Bool = false, week: Int = 0) -> SessionBuilder {
        var profile = AthleteProfile()
        profile.homeEquipment = home
        if knee { profile.sparedZones = [.knee] }
        let settings = PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive", objective: .fitness,
                                    modules: [ModuleChoice(module: .martialCross)], principal: .martialCross,
                                    trainingDays: [2, 4, 7], sessionMinutes: 60, gymDays: [], startLevel: .health,
                                    startDate: "2030-01-07")
        // Semaine paire : pas de rameur.
        return SessionBuilder(settings: settings, profile: profile,
                              week: PlanWeek(index: week, monday: Date(timeIntervalSince1970: 0), phase: .base, isDeload: false))
    }

    private func allRounds(_ c: CircuitWorkout) -> [[Exercise]] { (1...c.rounds).map { c.exercises(round: $0) } }

    // Sans tapis, rameur ni corde à sauter : course dehors à chaque tour, avec une vitesse à tenir.
    func testOutdoorRunWithoutMachine() {
        for week in 0..<8 {
            let c = builder(home: [], week: week).martialCircuit(minutes: 60, atGym: false)
            let cardio = allRounds(c).map { $0[0] }
            XCTAssertTrue(cardio.allSatisfy { $0.name == SessionBuilder.outdoorRunName }, "semaine \(week) : \(cardio.map(\.name))")
            XCTAssertTrue(cardio.allSatisfy { ($0.targetSpeedKmh ?? 0) > 0 })
            XCTAssertFalse(allRounds(c).joined().map(\.name).contains { $0.localizedCaseInsensitiveContains("sur place") })
        }
    }

    // Le retour (#223) : l'atelier cardio proposait du shadow boxing, des burpees, des montées de genoux.
    func testCardioStationNeverPunchesNorBodyweight() {
        let banned = [Bodyweight.kneeCardioName, Bodyweight.homeCardioName, "Montées de genoux", "Burpees", "Jumping jacks"]
        for home: Set<Equipment> in [[], [.treadmill], [.rower], [.jumpRope], [.punchingBag, .kettlebell]] {
            for knee in [false, true] {
                for week in 0..<8 {
                    let c = builder(home: home, knee: knee, week: week).martialCircuit(minutes: 60, atGym: false)
                    for station in allRounds(c).map({ $0[0] }) {
                        let names = [station.name, Bodyweight.convert(station).name]
                        XCTAssertFalse(names.contains(where: banned.contains), "\(home), genou \(knee) : \(names)")
                        XCTAssertFalse(names.contains { $0.localizedCaseInsensitiveContains("au sac") || $0.localizedCaseInsensitiveContains("shadow") })
                        XCTAssertTrue([SessionBuilder.treadmillName, SessionBuilder.rowerName, SessionBuilder.jumpRopeName,
                                       SessionBuilder.outdoorRunName].contains(station.name), station.name)
                    }
                }
            }
        }
    }

    // Ordre de préférence : tapis, puis rameur, puis corde à sauter (pas avec le genou ménagé), puis course dehors.
    func testCardioPreferenceOrder() {
        func first(_ home: Set<Equipment>, knee: Bool = false) -> String? {
            builder(home: home, knee: knee).martialCircuit(minutes: 60, atGym: false).exercises.first?.name
        }
        XCTAssertEqual(first([.treadmill, .rower, .jumpRope]), SessionBuilder.treadmillName)
        XCTAssertEqual(first([.rower, .jumpRope]), SessionBuilder.rowerName)
        XCTAssertEqual(first([.jumpRope]), SessionBuilder.jumpRopeName)
        XCTAssertEqual(first([.jumpRope], knee: true), SessionBuilder.outdoorRunName)
        XCTAssertEqual(first([]), SessionBuilder.outdoorRunName)
    }

    // Vitesse (décision du 13/12/2026) : endurance au tour 1, +0,5 à 1 km/h par tour, on redescend au dernier.
    func testSpeedRisesThenComesBackDown() throws {
        let c = builder(home: [.treadmill]).martialCircuit(minutes: 60, atGym: false)
        XCTAssertGreaterThanOrEqual(c.rounds, 3)
        let speeds = try (1...c.rounds).map { try XCTUnwrap(c.exercises(round: $0)[0].targetSpeedKmh) }
        let peak = SessionBuilder.peakRound(of: c.rounds)
        XCTAssertEqual(speeds[0], SessionBuilder.cardioBaseSpeedKmh)
        for r in 1...peak { XCTAssertTrue((0.5...1).contains(speeds[r] - speeds[r - 1]), "\(speeds)") }
        XCTAssertLessThan(speeds[c.rounds - 1], speeds[peak], "dernier tour : on redescend")
        XCTAssertEqual(speeds.max(), speeds[peak])
        XCTAssertLessThanOrEqual(speeds[peak] - speeds[0], SessionBuilder.cardioMaxRiseKmh)
        XCTAssertEqual(SessionBuilder.cardioRise(round: 1, of: 3), 1)
        XCTAssertEqual(SessionBuilder.cardioRise(round: 2, of: 3), 0)
        XCTAssertEqual(SessionBuilder.cardioRise(round: 0, of: 1), 0)
    }

    // Rameur : une puissance en watts, sur le même principe ; pas de vitesse.
    func testRowerHasWattsThatRiseThenDrop() throws {
        let c = builder(home: [.rower]).martialCircuit(minutes: 60, atGym: false)
        let watts = try (1...c.rounds).map { try XCTUnwrap(c.exercises(round: $0)[0].targetWatts) }
        XCTAssertEqual(watts[0], SessionBuilder.cardioBaseWatts)
        let peak = SessionBuilder.peakRound(of: c.rounds)
        XCTAssertGreaterThan(watts[peak], watts[0])
        XCTAssertLessThan(watts[c.rounds - 1], watts[peak])
        XCTAssertNil(c.exercises(round: 1)[0].targetSpeedKmh)
        XCTAssertEqual(c.exercises(round: 1)[0].cardioTarget, "\(watts[0]) W")
    }

    // Sans matériel (Adapter) : le tapis devient de la course dehors à la même vitesse, ou la corde à sauter.
    func testTreadmillWithoutEquipmentStaysARun() throws {
        let c = builder(home: [.treadmill]).martialCircuit(minutes: 60, atGym: false)
        let second = c.exercises(round: 2)[0]
        let home = Bodyweight.convert(second)
        XCTAssertEqual(home.name, SessionBuilder.outdoorRunName)
        XCTAssertEqual(home.targetSpeedKmh, second.targetSpeedKmh)
        let rope = Bodyweight.convert(builder(home: [.treadmill, .jumpRope]).martialCircuit(minutes: 60, atGym: false).exercises[0])
        XCTAssertEqual(rope.name, SessionBuilder.jumpRopeName)
        XCTAssertNil(rope.targetSpeedKmh)
    }

    // Recalage sur le test 3 km : tour 1 à l'allure d'endurance, la même montée ensuite ; une seule fois.
    func testSpeedsFollowTheRunTest() throws {
        let c = builder(home: [.treadmill]).martialCircuit(minutes: 60, atGym: false)
        let session = PlannedSession(id: "m", date: "2030-01-08", type: .circuit, title: "Martial cross", circuit: c)
        let paces = RunTest.paces(seconds: 810)   // 3 km en 13:30 → 4:30/km (fictif)
        let paced = try XCTUnwrap(RunTest.withCardioSpeed(session, paces: paces))
        let base = RunTest.enduranceSpeedKmh(paces)
        let speeds = try (1...c.rounds).map { try XCTUnwrap(paced.circuit?.exercises(round: $0)[0].targetSpeedKmh) }
        XCTAssertEqual(speeds[0], (base * 2).rounded() / 2)
        let peak = SessionBuilder.peakRound(of: c.rounds)
        XCTAssertEqual(speeds[peak], ((base + SessionBuilder.cardioRise(round: peak, of: c.rounds)) * 2).rounded() / 2)
        XCTAssertEqual(paced.coachNote, RunTest.speedNote)
        XCTAssertNil(RunTest.withCardioSpeed(paced, paces: paces), "déjà recalée")
        XCTAssertEqual(paced.circuit?.exercises(round: 2)[0].noEquipment?.targetSpeedKmh, speeds[1])
    }

    // Séance allégée : vitesse du tour 1 à chaque tour, corde à sauter → course dehors.
    func testCalmCardioKeepsTheFirstRoundSpeed() {
        let c = builder(home: [.treadmill]).martialCircuit(minutes: 60, atGym: false)
        let calm = SessionBuilder.calmCardio(c.exercises[0])
        XCTAssertEqual(Set((1...c.rounds).compactMap { calm.forRound($0).targetSpeedKmh }), [SessionBuilder.cardioBaseSpeedKmh])
        let rope = builder(home: [.jumpRope]).martialCircuit(minutes: 60, atGym: false)
        let calmRope = SessionBuilder.calmCardio(rope.exercises[0])
        XCTAssertTrue((1...rope.rounds).allSatisfy { calmRope.forRound($0).name == SessionBuilder.outdoorRunName })
        let ropeSpeed = rope.exercises[0].forRound(1).noEquipment?.targetSpeedKmh
        XCTAssertNotNil(ropeSpeed)
        XCTAssertEqual(Set((1...rope.rounds).compactMap { calmRope.forRound($0).targetSpeedKmh }), [ropeSpeed])
        XCTAssertEqual(Set((1...rope.rounds).compactMap { calmRope.forRound($0).noEquipment?.targetSpeedKmh }), [ropeSpeed])
        // Rameur : la puissance du tour 1, et la variante « Course dehors » garde la vitesse du tour 1.
        let rower = builder(home: [.rower]).martialCircuit(minutes: 60, atGym: false)
        XCTAssertEqual(rower.exercises[0].name, SessionBuilder.rowerName)
        let firstRower = rower.exercises[0].forRound(1)
        let calmRower = SessionBuilder.calmCardio(rower.exercises[0])
        XCTAssertNotNil(firstRower.noEquipment?.targetSpeedKmh)
        XCTAssertEqual(Set((1...rower.rounds).map { calmRower.forRound($0).noEquipment?.targetSpeedKmh }),
                       [firstRower.noEquipment?.targetSpeedKmh])
        XCTAssertEqual(Set((1...rower.rounds).map { calmRower.forRound($0).targetWatts }), [firstRower.targetWatts])
    }

    // Affichage : « Tapis de course · 10,5 km/h » pendant la séance guidée.
    func testGuidedTitleShowsTheTarget() {
        var e = Exercise(name: "Tapis de course", durationSec: 180)
        e.targetSpeedKmh = 10.5
        XCTAssertEqual(e.guidedTitle, "Tapis de course · 10,5 km/h")
        e.targetSpeedKmh = 11
        XCTAssertEqual(e.cardioTarget, "11 km/h")
        XCTAssertEqual(Exercise(name: "Crunch").guidedTitle, "Crunch")
    }

    // Relecture de sécurité : une vitesse ou une puissance absurde d'un plan importé est ignorée, sans plantage.
    func testCibleCardioAbsurdeIgnoree() {
        for speed in [1e300, .infinity, -.infinity, .nan, 0, -4, 100, 150] {
            var e = Exercise(name: "Tapis de course", durationSec: 180)
            e.targetSpeedKmh = speed
            XCTAssertNil(e.cardioTarget, "\(speed)")
            XCTAssertEqual(e.guidedTitle, "Tapis de course", "\(speed)")
            XCTAssertNil(Exercise.speedLabel(speed), "\(speed)")
        }
        for watts in [0, -10, 2000, Int.max, Int.min] {
            var e = Exercise(name: "Rameur", durationSec: 180)
            e.targetWatts = watts
            XCTAssertNil(e.cardioTarget, "\(watts)")
        }
        var e = Exercise(name: "Rameur", durationSec: 180)
        e.targetWatts = 1999
        XCTAssertEqual(e.cardioTarget, "1999 W")
        e.targetSpeedKmh = 99.9
        XCTAssertEqual(e.cardioTarget, "99,9 km/h")
    }


    func testNoJumpsWhenKneeIsSpared() {
        for week in 0..<8 {
            let names = allRounds(builder(home: [], knee: true, week: week).martialCircuit(minutes: 60, atGym: false))
                .joined().map(\.name)
            XCTAssertFalse(names.contains { $0.localizedCaseInsensitiveContains("burpee") || $0 == "Squat sauté" || $0 == "Jumping jacks" },
                           "semaine \(week) : \(names)")
        }
    }

    func testTreadmillOnlyWhenAvailable() {
        XCTAssertEqual(builder(home: []).martialCircuit(minutes: 60, atGym: true).exercises.first?.name,
                       "Tapis de course")
        XCTAssertEqual(builder(home: [.treadmill]).martialCircuit(minutes: 60, atGym: false).exercises.first?.name,
                       "Tapis de course")
    }

    // Tapis à la salle + genou à ménager → « sans matériel » : course dehors, pas de burpees (#223).
    func testGymTreadmillWithoutEquipmentRespectsTheKnee() {
        let circuit = builder(home: [], knee: true).martialCircuit(minutes: 60, atGym: true)
        let converted = allRounds(circuit).joined().map(Bodyweight.convert)
        XCTAssertEqual(converted.first?.name, SessionBuilder.outdoorRunName)
        XCTAssertFalse(converted.contains { $0.name.localizedCaseInsensitiveContains("burpee") })
    }

    // Aucun tour n'a deux fois des burpees, même après passage en sans matériel ; tour 1 sans saut.
    func testNeverBurpeesTwiceAfterConversion() {
        for week in 0..<8 {
            let c = builder(home: [.treadmill, .rower, .kettlebell], week: week).martialCircuit(minutes: 60, atGym: false)
            for (r, round) in allRounds(c).enumerated() {
                let burpees = round.map(Bodyweight.convert).filter { $0.name.localizedCaseInsensitiveContains("burpee") }
                XCTAssertLessThanOrEqual(burpees.count, r == 0 ? 0 : 1, "semaine \(week), tour \(r + 1)")
            }
        }
    }
}

@MainActor
final class MartialHomeStoreTests: XCTestCase {
    func testAdaptMartialWithoutEquipmentIsSaved() async throws {
        let store = try IsolatedStore(self).store
        store.runSync = { _ in "ok" }
        addTeardownBlock { @MainActor in store.cancelScheduledRunSync() }
        store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-martial", version: 1, title: "Plan de démo",
                                  notes: nil, goals: nil,
                                  sessions: [PlannedSession(id: "m", date: "2030-01-08", time: nil, type: .circuit,
                                                            title: "Martial cross", notes: nil, run: nil, strength: nil,
                                                            circuit: CircuitWorkout(rounds: 4, workSec: 120, restSec: 20,
                                                                                    roundRestSec: 20, prepareSec: 10,
                                                                                    exercises: [Exercise(name: "Jab-cross au sac", durationSec: 120)]),
                                                            equipment: nil, originalDate: nil, replaces: nil)])
        await store.adapt(slotId: "m", to: .martial, withoutEquipment: true, swap: false)
        XCTAssertTrue(store.plan?.sessions.first?.withoutEquipment ?? false)
        XCTAssertEqual(store.plan?.sessions.first?.effective.circuit?.exercises.first?.name, "Jab-cross en shadow boxing")
    }
}

/// #223, décision du 24/12/2026 : consigne « une phrase » et cardio du martial cross recalé sur le ressenti.
/// Séances et ressentis fictifs.
final class MartialCardioFeltTests: XCTestCase {
    private let now = PlanDate.date("2030-03-11")!.addingTimeInterval(8 * 3600)   // lundi fictif
    private func day(_ d: String) -> Date { PlanDate.date(d)!.addingTimeInterval(18 * 3600) }
    private func done(_ efforts: [Int], pain: Bool = false) -> [MartialCardio.Done] {
        let days = ["2030-03-05", "2030-03-08", "2030-03-09"]
        return efforts.enumerated().map { MartialCardio.Done(date: day(days[$0]), effort: $1, pain: pain) }
    }

    private func circuit(_ home: Set<Equipment>) -> CircuitWorkout {
        var profile = AthleteProfile()
        profile.homeEquipment = home
        let settings = PlanSettings(id: "demo", name: "Plan de démo", objective: .fitness,
                                    modules: [ModuleChoice(module: .martialCross)], principal: .martialCross,
                                    trainingDays: [2, 4, 7], sessionMinutes: 60, gymDays: [], startLevel: .health,
                                    startDate: "2030-01-07")
        return SessionBuilder(settings: settings, profile: profile,
                              week: PlanWeek(index: 0, monday: Date(timeIntervalSince1970: 0), phase: .base, isDeload: false))
            .martialCircuit(minutes: 60, atGym: false)
    }

    private func session(_ home: Set<Equipment>) -> PlannedSession {
        PlannedSession(id: "m", date: "2030-03-12", type: .circuit, title: "Martial cross", circuit: circuit(home))
    }

    // Consigne ajoutée à l'atelier cardio : course et tapis en km/h, rameur en watts.
    func testConsigneUnePhrase() {
        let treadmill = circuit([.treadmill]).exercises[0]
        XCTAssertEqual(treadmill.name, SessionBuilder.treadmillName)
        XCTAssertTrue(treadmill.forRound(2).instructions?.contains("Baisse de 0,5 km/h si tu ne peux plus dire une phrase.") == true)
        XCTAssertTrue(treadmill.noEquipment?.instructions?.contains(ExerciseSteps.talkSpeed) == true, "course dehors")
        let outdoor = circuit([]).exercises[0]
        XCTAssertTrue(outdoor.instructions?.contains(ExerciseSteps.talkSpeed) == true)
        let rower = circuit([.rower]).exercises[0]
        XCTAssertTrue(rower.instructions?.contains("Baisse de 10 W si tu ne peux plus dire une phrase.") == true)
        XCTAssertFalse(rower.instructions?.contains(ExerciseSteps.talkSpeed) == true)
    }

    // Effort moyen des 2 derniers ≥ 9 : un cran plus bas ; ≤ 6 sans douleur ni fatigue : un cran plus haut ; sinon rien.
    func testCranSelonLeRessenti() {
        XCTAssertEqual(MartialCardio.step(done([9, 9]), after: nil, now: now, fatigue: false), -1)
        XCTAssertEqual(MartialCardio.step(done([8, 10]), after: nil, now: now, fatigue: false), -1)
        XCTAssertEqual(MartialCardio.step(done([6, 5]), after: nil, now: now, fatigue: false), 1)
        XCTAssertEqual(MartialCardio.step(done([7, 8]), after: nil, now: now, fatigue: false), 0)
        XCTAssertEqual(MartialCardio.step(done([6, 7]), after: nil, now: now, fatigue: false), 0, "6,5 : rien")
        XCTAssertEqual(MartialCardio.step(done([5, 5], pain: true), after: nil, now: now, fatigue: false), 0, "douleur")
        XCTAssertEqual(MartialCardio.step(done([5, 5]), after: nil, now: now, fatigue: true), 0, "fatigue")
        XCTAssertEqual(MartialCardio.step(done([9, 9], pain: true), after: nil, now: now, fatigue: true), -1,
                       "trop dur : on baisse quand même")
        XCTAssertEqual(MartialCardio.step(done([10, 5, 5]), after: nil, now: now, fatigue: false), 1, "les 2 derniers")
        XCTAssertEqual(MartialCardio.step(done([5]), after: nil, now: now, fatigue: false), 0, "une seule séance")
        let old = [MartialCardio.Done(date: day("2030-01-10"), effort: 5, pain: false)] + done([5])
        XCTAssertEqual(MartialCardio.step(old, after: nil, now: now, fatigue: false), 0, "séance trop ancienne")
        XCTAssertEqual(MartialCardio.step(done([5, 5]), after: day("2030-03-09"), now: now, fatigue: false), 0,
                       "aucune séance depuis le dernier cran")
    }

    // Départ inchangé (10 km/h, 110 W), un cran de 0,5 km/h ou 10 W, jamais plus d'un cran par semaine, bornes.
    func testUnCranParSemaineEtBornes() throws {
        XCTAssertEqual(SessionBuilder.cardioBaseSpeedKmh, 10)
        XCTAssertEqual(SessionBuilder.cardioBaseWatts, 110)
        let up = try XCTUnwrap(MartialCardio.next(nil, done: done([5, 6]), monday: "2030-03-11", now: now, fatigue: false))
        XCTAssertEqual(up, MartialCardioLevel(speedKmh: 10.5, watts: 120, week: "2030-03-11", lastSession: day("2030-03-08")))
        let newer = done([5, 6]) + [MartialCardio.Done(date: day("2030-03-12"), effort: 4, pain: false)]
        XCTAssertNil(MartialCardio.next(up, done: newer, monday: "2030-03-11", now: now.addingTimeInterval(2 * 86_400),
                                        fatigue: false), "déjà un cran cette semaine")
        let later = now.addingTimeInterval(7 * 86_400)
        let more = [MartialCardio.Done(date: day("2030-03-14"), effort: 9, pain: false),
                    MartialCardio.Done(date: day("2030-03-16"), effort: 10, pain: false)]
        XCTAssertEqual(MartialCardio.next(up, done: more, monday: "2030-03-18", now: later, fatigue: false),
                       MartialCardioLevel(speedKmh: 10, watts: 110, week: "2030-03-18", lastSession: day("2030-03-16")))
        XCTAssertNil(MartialCardio.next(nil, done: done([7, 7]), monday: "2030-03-11", now: now, fatigue: false))
        let top = MartialCardioLevel(speedKmh: 14, watts: 200, week: "2030-03-04")
        XCTAssertNil(MartialCardio.next(top, done: done([5, 5]), monday: "2030-03-11", now: now, fatigue: false))
        let bottom = MartialCardioLevel(speedKmh: 7, watts: 75, week: "2030-03-04")
        XCTAssertEqual(MartialCardio.next(bottom, done: done([9, 9]), monday: "2030-03-11", now: now, fatigue: false)?.watts, 70)
        XCTAssertEqual(MartialCardio.next(bottom, done: done([9, 9]), monday: "2030-03-11", now: now, fatigue: false)?.speedKmh, 7)
    }

    // Relecture du 24/12 : le calcul tourne à chaque mise à jour, n'importe quel jour. Séances mardi et mercredi notées
    // 5 et 6 → +0,5 le mercredi ; le lundi suivant, sans nouvelle séance, les mêmes séances ne refont rien.
    func testUneMemeSeanceNeFaitPasBougerDeuxFois() throws {
        let tuesday = day("2030-03-12"), wednesday = day("2030-03-13")
        let sessions = [MartialCardio.Done(date: tuesday, effort: 5, pain: false),
                        MartialCardio.Done(date: wednesday, effort: 6, pain: false)]
        let up = try XCTUnwrap(MartialCardio.next(nil, done: sessions, monday: "2030-03-11",
                                                  now: wednesday.addingTimeInterval(3600), fatigue: false))
        XCTAssertEqual(up.speedKmh, 10.5)
        XCTAssertEqual(up.lastSession, wednesday)
        let nextMonday = PlanDate.date("2030-03-18")!.addingTimeInterval(8 * 3600)
        XCTAssertNil(MartialCardio.next(up, done: sessions, monday: "2030-03-18", now: nextMonday, fatigue: false))
        // Une nouvelle séance facile ensuite : un cran de plus.
        let newSession = MartialCardio.Done(date: day("2030-03-19"), effort: 5, pain: false)
        XCTAssertEqual(MartialCardio.next(up, done: sessions + [newSession], monday: "2030-03-18",
                                          now: nextMonday.addingTimeInterval(2 * 86_400), fatigue: false)?.speedKmh, 11)
    }

    // Niveau appris appliqué au tour 1 (même montée ensuite) ; le test 3 km garde la priorité pour la vitesse.
    func testNiveauAppliqueEtTest3kmPrioritaire() throws {
        let level = MartialCardioLevel(speedKmh: 9.5, watts: 100, week: "2030-03-11")
        let run = try XCTUnwrap(MartialCardio.apply(session([.treadmill]), paces: nil, level: level))
        let c = try XCTUnwrap(run.circuit)
        XCTAssertEqual(c.exercises(round: 1)[0].targetSpeedKmh, 9.5)
        XCTAssertEqual(c.exercises(round: 2)[0].targetSpeedKmh, SessionBuilder.cardioSpeed(round: 1, of: c.rounds, base: 9.5))
        XCTAssertEqual(run.coachNote, MartialCardio.note)
        XCTAssertNil(MartialCardio.apply(run, paces: nil, level: level), "déjà recalé")

        let rower = try XCTUnwrap(MartialCardio.apply(session([.rower]), paces: nil, level: level))
        XCTAssertEqual(rower.circuit?.exercises(round: 1)[0].targetWatts, 100)

        let paces = RunTest.paces(seconds: 810)   // fictif
        let tested = try XCTUnwrap(MartialCardio.apply(session([.treadmill]), paces: paces, level: level))
        XCTAssertEqual(tested.circuit?.exercises(round: 1)[0].targetSpeedKmh,
                       (RunTest.enduranceSpeedKmh(paces) * 2).rounded() / 2)
        XCTAssertEqual(tested.coachNote, RunTest.speedNote)
        XCTAssertNil(MartialCardio.apply(session([.treadmill]), paces: nil, level: nil), "valeurs de départ")
    }

    func testMemoireRelueAvecLeNiveauDuCardio() throws {
        var memory = CoachMemory()
        memory.martialCardio = MartialCardioLevel(speedKmh: 10.5, watts: 120, week: "2030-03-11",
                                                  lastSession: Date(timeIntervalSince1970: 1_900_000_000))
        let read = try Coding.decoder.decode(CoachMemory.self, from: try Coding.encoder.encode(memory))
        XCTAssertEqual(read.martialCardio, memory.martialCardio)
        let old = try Coding.decoder.decode(CoachMemory.self, from: Data(#"{"martialCardio":"illisible"}"#.utf8))
        XCTAssertNil(old.martialCardio)
    }
}
