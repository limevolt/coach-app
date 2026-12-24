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

/// Règle du moteur (#49, #132) : tapis de course seulement s'il est disponible, sinon burpees (jamais de course sur place).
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

    func testHomeCardioWithoutTreadmill() {
        for week in 0..<8 {
            let c = builder(home: [], week: week).martialCircuit(minutes: 60, atGym: false)
            let rounds = allRounds(c).map { $0.map(\.name) }
            XCTAssertEqual(rounds[0][0], Bodyweight.kneeCardioName, "tour 1 : mise en route sans saut")
            XCTAssertTrue(rounds.map { $0[0] }.contains(Bodyweight.homeCardioName), "semaine \(week) : \(rounds)")
            XCTAssertFalse(rounds.joined().contains("Burpees"), "les burpees sont déjà dans l'atelier cardio")
            XCTAssertFalse(rounds.joined().contains { $0.localizedCaseInsensitiveContains("sur place") || $0.localizedCaseInsensitiveContains("tapis") })
        }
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

    // Tapis à la salle + genou à ménager → « sans matériel » ne donne pas de burpees.
    func testGymTreadmillWithoutEquipmentRespectsTheKnee() {
        let circuit = builder(home: [], knee: true).martialCircuit(minutes: 60, atGym: true)
        let converted = allRounds(circuit).joined().map(Bodyweight.convert)
        XCTAssertEqual(converted.first?.name, Bodyweight.kneeCardioName)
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
