// ExerciseSheetTests.swift — #222 : chaque exercice proposé par le moteur a une fiche complète « Comment faire ? »
// (animation qui est la sienne, ou fiche écrite avec étapes, erreurs et muscles), sauf la liste des exercices
// prévus pour les lots suivants. Données fictives uniquement.

import XCTest
@testable import Coach

final class ExerciseSheetTests: XCTestCase {

    // MARK: Exercices proposés par le moteur

    private func renfoNames() -> Set<String> {
        let equipments: [Set<Equipment>] = [[], [.dumbbells], [.pullUpBar], [.kettlebell], [.dumbbells, .pullUpBar]]
        let zones: [RenfoZone] = [.lower, .upper, .full, .core]
        let phases: [TrainingPhase] = [.base, .development, .specific]
        let spared: [Set<BodyZone>] = [[]] + BodyZone.allCases.map { [$0] }
        let templates = ["lower-A", "lower-B", "upper-C", "upper-B", "full-A", "full-B", "core-A", "core-B"]
        var names: Set<String> = []
        for zone in zones {
            for length in RenfoLength.allCases {
                for equipment in equipments {
                    for phase in phases {
                        for zones in spared {
                            for level in 0...4 {
                                let records = Dictionary(uniqueKeysWithValues: templates.map { ($0, RenfoRecord(level: level)) })
                                for week in 0...1 {
                                    let s = RenfoBuilder(zone: zone, length: length, equipment: equipment, sparedZones: zones,
                                                         weekIndex: week, phase: phase, records: records).build()
                                    names.formUnion(s.warmup.map(\.name))
                                    names.formUnion(s.blocks.flatMap { $0.exercises.map(\.name) })
                                    names.formUnion(s.cooldown.map(\.name))
                                }
                            }
                        }
                    }
                }
            }
        }
        return names
    }

    private func builder(home: Set<Equipment>, spared: Set<BodyZone> = [], week: Int = 0) -> SessionBuilder {
        var profile = AthleteProfile()
        profile.homeEquipment = home
        profile.sparedZones = spared
        let settings = PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive", objective: .fitness,
                                    modules: [ModuleChoice(module: .martialCross)], principal: .martialCross,
                                    trainingDays: [2, 4, 7], sessionMinutes: 60, gymDays: [], startLevel: .health,
                                    startDate: "2030-01-07")
        return SessionBuilder(settings: settings, profile: profile,
                              week: PlanWeek(index: week, monday: Date(timeIntervalSince1970: 0), phase: .base, isDeload: false))
    }

    private func sessionBuilderNames() -> Set<String> {
        var names: Set<String> = []
        let homes: [Set<Equipment>] = [[], [.dumbbells, .pullUpBar], [.kettlebell], Equipment.fullGym]
        for home in homes {
            for spared in [[], [BodyZone.knee]] as [Set<BodyZone>] {
                for week in 0..<8 {
                    let b = builder(home: home, spared: spared, week: week)
                    for kind in [SessionKind.strengthLower, .strengthUpper, .strengthFull, .runnerCore] {
                        for atHome in [true, false] {
                            names.formUnion(b.strengthWorkout(kind, atHome: atHome).exercises.map(\.name))
                        }
                    }
                    for minutes in [45, 60] {
                        for atGym in [true, false] {
                            let c = b.martialCircuit(minutes: minutes, atGym: atGym)
                            for r in 1...c.rounds { names.formUnion(c.exercises(round: r).map(\.name)) }
                        }
                    }
                }
            }
        }
        return names
    }

    private func engineNames() -> Set<String> {
        renfoNames().union(sessionBuilderNames())
    }

    // MARK: Fiche complète

    /// L'animation devinée d'après le nom montre bien cet exercice (autre nom du même mouvement).
    private static let sameMovement: [String: String] = [
        "Squat lent avec pause": "squat",
        "Gainage sur les avant-bras": "plank",
        "Squat au poids du corps": "squat",
        // Vus de profil, le même mouvement ; la fiche écrite dit ce qui change (mains, genou croisé).
        "Pompes diamant": "pushup",
        "Mountain climbers croisés": "mountainClimber"
    ]

    private func hasCompleteSheet(_ name: String) -> Bool {
        let animation = ExerciseLibrary.animation(forName: name)
        if let animation {
            if ExerciseSteps.ownsAnimation(Exercise(name: name), animation) { return true }
            // Animation d'un exercice voisin : trompeuse, sauf si c'est le même mouvement (la fiche écrite dit la différence).
            guard Self.sameMovement[name] == animation.id else { return false }
            if name == "Gainage sur les avant-bras" || name == "Squat au poids du corps" { return true }   // simple autre nom
        }
        guard let sheet = ExerciseSteps.sheet(forName: name) else { return false }
        return !sheet.steps.isEmpty && !sheet.mistakes.isEmpty && !sheet.muscles.isEmpty
    }

    /// Exercices encore sans fiche complète : plus aucun depuis le lot 2. Un nouvel exercice du moteur a sa fiche
    /// dès son ajout.
    private static let remaining: Set<String> = []

    /// Chaque exercice du moteur a sa fiche, ou il est dans la liste des lots suivants ; et la liste ne garde que des
    /// exercices proposés par le moteur et encore sans fiche (une fiche faite = un nom à retirer).
    func testEveryEngineExerciseHasACompleteSheetOrIsListed() {
        let missing = engineNames().filter { !hasCompleteSheet($0) }
        XCTAssertEqual(missing.subtracting(Self.remaining).sorted(), [],
                       "exercices du moteur sans fiche complète, ni dans la liste des lots suivants")
        XCTAssertEqual(Self.remaining.subtracting(missing).sorted(), [],
                       "fiche faite ou exercice plus proposé : retirer ces noms de la liste")
    }

    /// Chaque fiche complète propose une version plus facile.
    func testEveryCompleteSheetHasAnEasierVersion() {
        for sheet in ExerciseSteps.catalogue where !sheet.mistakes.isEmpty && !sheet.muscles.isEmpty {
            XCTAssertTrue(sheet.steps.contains { $0.contains("Plus facile") }, "pas de « Plus facile » : \(sheet.keys[0])")
        }
    }

    /// Une fiche qui masque l'animation devinée ne masque jamais celle d'un exercice dessiné.
    func testHidingKeysNeverMatchAnAnimatedExercise() {
        for animation in ExerciseLibrary.all {
            XCTAssertFalse(ExerciseSteps.sheet(forName: animation.name)?.hidesNameAnimation ?? false, animation.name)
            XCTAssertEqual(ExerciseLibrary.animation(forName: animation.name)?.id, animation.id, animation.name)
        }
    }

    /// Étirements : marqués comme tels (muscles étirés en puces neutres) ; échauffement : non.
    func testCooldownSheetsAreStretches() {
        for zone in [RenfoZone.lower, .upper, .full, .core] {
            let b = RenfoBuilder(zone: zone, length: .long)
            for name in b.cooldown().map(\.name) {
                let e = Exercise(name: name)
                XCTAssertTrue(ExerciseSteps.isStretch(e, animation: ExerciseLibrary.animation(for: e)), name)
            }
            for name in b.warmup().map(\.name) {
                let e = Exercise(name: name)
                XCTAssertFalse(ExerciseSteps.isStretch(e, animation: ExerciseLibrary.animation(for: e)), name)
            }
        }
    }

    func testWarmupAndCooldownAllHaveSheets() {
        var names: Set<String> = []
        for zone in [RenfoZone.lower, .upper, .full, .core] {
            let b = RenfoBuilder(zone: zone, length: .long)
            names.formUnion(b.warmup().map(\.name))
            names.formUnion(b.cooldown().map(\.name))
        }
        XCTAssertGreaterThan(names.count, 15)
        for name in names {
            XCTAssertTrue(hasCompleteSheet(name), "pas de fiche complète pour « \(name) »")
        }
    }

    // MARK: Règles de la fiche

    /// Une fiche qui montre un autre exercice que celui dessiné n'a pas d'animation (« Étirement des mollets au mur »
    /// n'est pas « Mollets debout »).
    func testMisleadingAnimationIsHidden() {
        XCTAssertNil(ExerciseLibrary.animation(forName: "Étirement des mollets au mur"))
        XCTAssertNil(ExerciseLibrary.animation(forName: "Pompes piquées"))
        XCTAssertNil(ExerciseLibrary.animation(forName: "Burpees avec pompe"))
        XCTAssertNil(ExerciseLibrary.animation(forName: "Fente avec rotation du buste"))
        XCTAssertNil(ExerciseLibrary.animation(forName: "Pompes inclinées"))
        XCTAssertNil(ExerciseLibrary.animation(forName: "Cardio maison : burpees et jumping jacks"))
        XCTAssertEqual(ExerciseLibrary.animation(forName: "Jumping jacks")?.id, "jumpingJack")
        XCTAssertEqual(ExerciseLibrary.animation(forName: "Mollets debout")?.id, "calfRaise")
        XCTAssertEqual(ExerciseLibrary.animation(forName: "Pompes")?.id, "pushup")
        XCTAssertEqual(ExerciseLibrary.animation(forName: "Squat lent avec pause")?.id, "squat")
    }

    /// Une variante qui reprend une animation voisine affiche ses propres consignes, erreurs et muscles.
    func testVariantUsesItsOwnSheet() {
        let e = Exercise(name: "Squat lent avec pause")
        let a = ExerciseLibrary.animation(for: e)
        XCTAssertEqual(a?.id, "squat")
        XCTAssertEqual(ExerciseSteps.steps(for: e, animation: a), ExerciseSteps.steps(forName: e.name))
        XCTAssertEqual(ExerciseSteps.mistakes(for: e, animation: a).first?.contains("Talons"), true)
        XCTAssertNotEqual(ExerciseSteps.mistakes(for: e, animation: a), a?.mistakes)
    }

    /// Lot 2 : la fiche la plus précise l'emporte sur l'exercice général.
    func testPreciseSheetsWinOverGeneralOnes() {
        for (name, word) in [("Crunch bicyclette", "genou plié"), ("Rowing inversé pieds surélevés", "chaise calée"),
                             ("Jab-cross-crochet au sac", "trois coups"), ("Shadow boxing en déplacement", "petits pas"),
                             ("Squat goblet", "contre la poitrine"), ("Pompes diamant", "mains rapprochées"),
                             ("Mountain climbers croisés", "coude gauche"), ("Mollets sur une jambe", "Debout sur un pied")] {
            let e = Exercise(name: name)
            let steps = ExerciseSteps.steps(for: e, animation: ExerciseLibrary.animation(for: e)).joined(separator: " ")
            XCTAssertTrue(steps.contains(word), "\(name) : \(steps)")
        }
        XCTAssertNil(ExerciseLibrary.animation(forName: "Squat bulgare"))
        XCTAssertNil(ExerciseLibrary.animation(forName: "Squat goblet"), "le personnage est bras tendus, sans charge")
        XCTAssertNil(ExerciseLibrary.animation(forName: "Fentes arrière"))
        XCTAssertNil(ExerciseLibrary.animation(forName: "Mollets sur une jambe"))
    }

    /// Nouveaux exercices demandés dans #222 : fiche complète, sans animation d'un autre exercice.
    func testNewExercisesHaveACompleteSheet() {
        for name in ["Corde à sauter", "Wall ball", "Sprawl", "Fentes sautées", "Montée sur chaise", "Chaise au mur",
                     "Bird dog", "Skater jumps"] {
            XCTAssertTrue(hasCompleteSheet(name), name)
            XCTAssertNil(ExerciseLibrary.animation(forName: name), name)
        }
        // Le plus précis garde sa fiche.
        XCTAssertNotNil(ExerciseSteps.sheet(forName: "Dips sur chaise")?.steps.first { $0.contains("coudes") })
        XCTAssertNotNil(ExerciseSteps.sheet(forName: "Fentes arrière")?.steps.first { $0.contains("en arrière") })
    }

    /// Un exercice « sur les genoux » n'est pas un coup de genou, des dips aux barres ne sont pas les dips sur chaise.
    func testWideNamesDoNotFindAnotherExercise() {
        for name in ["Pompes sur les genoux", "Gainage sur les genoux", "Dips aux barres parallèles", "Fentes goblet"] {
            XCTAssertNil(ExerciseSteps.sheet(forName: name), name)
        }
        XCTAssertNotNil(ExerciseSteps.sheet(forName: "Genoux au sac"))
    }

    /// Genou à ménager : l'enchaînement libre reste proposé, donc sans coup de genou ni coup de pied.
    func testFreeSequenceHasNoKneeStrike() {
        let steps = ExerciseSteps.steps(forName: "Enchaînement libre au sac")?.joined(separator: " ") ?? ""
        XCTAssertFalse(steps.isEmpty)
        XCTAssertFalse(steps.contains("genou") || steps.contains("pied bas"))
    }

    /// L'exercice qui a sa propre animation garde les consignes de l'animation.
    func testOwnAnimationKeepsItsSteps() {
        let e = Exercise(name: "Jumping jacks")
        let a = ExerciseLibrary.animation(for: e)
        XCTAssertEqual(ExerciseSteps.steps(for: e, animation: a), a?.steps)
        XCTAssertEqual(ExerciseSteps.muscles(for: e, animation: a), a?.muscles)
    }

    /// Sans animation : étapes, erreurs et muscles de la fiche écrite.
    func testSheetWithoutAnimation() {
        let e = Exercise(name: "Posture de l’enfant")   // apostrophe typographique
        XCTAssertNil(ExerciseLibrary.animation(for: e))
        XCTAssertEqual(ExerciseSteps.steps(for: e, animation: nil).count, 4)
        XCTAssertFalse(ExerciseSteps.mistakes(for: e, animation: nil).isEmpty)
        XCTAssertEqual(ExerciseSteps.muscles(for: e, animation: nil), [.back, .shoulders])
    }

    /// Les consignes du plan restent prioritaires.
    func testPlanInstructionsWin() {
        var e = Exercise(name: "Cobra")
        e.instructions = ["Consigne du plan."]
        e.mistakes = ["Erreur du plan."]
        XCTAssertEqual(ExerciseSteps.steps(for: e, animation: nil), ["Consigne du plan."])
        XCTAssertEqual(ExerciseSteps.mistakes(for: e, animation: nil), ["Erreur du plan."])
    }

    /// Échauffement et retour au calme se font sans matériel : aucune consigne n'en parle.
    func testWarmupSheetsNeedNoEquipment() {
        for zone in [RenfoZone.lower, .upper, .full, .core] {
            let b = RenfoBuilder(zone: zone, length: .long)
            for name in (b.warmup() + b.cooldown()).map(\.name) {
                let steps = ExerciseSteps.steps(for: Exercise(name: name), animation: ExerciseLibrary.animation(forName: name))
                XCTAssertFalse(steps.contains(where: EquipmentText.mentions), name)
            }
        }
    }

    /// #284 : bras en haut, les bras passent à côté de la tête, jamais devant.
    func testJumpingJackArmsStayBesideTheHead() throws {
        let open = try XCTUnwrap(ExerciseLibrary.jumpingJack.phases.first { $0.label == "Bras en haut" }).pose
        let k = FigureRenderer.FrontSkeleton(open)
        for arm in 0...1 {
            for t in stride(from: 0.0, through: 1, by: 0.1) {
                for p in [k.shoulders[arm].lerp(k.arms[arm].joint, t), k.arms[arm].joint.lerp(k.arms[arm].end, t)]
                where p.y < k.head.y {
                    XCTAssertGreaterThan((p - k.head).length, FigureRenderer.headRadius + 10)
                }
            }
        }
    }
}
