// GoalProfileTests.swift — #177, lot 1 : profil d'objectif et priorités du coach (règles validées le 23/12/2026).
// Sportifs et épreuves fictifs.

import XCTest
@testable import Coach

final class GoalProfileTests: XCTestCase {

    private let monday = Date(timeIntervalSince1970: 0)

    private func week(_ phase: TrainingPhase, index: Int = 4, deload: Bool = false) -> PlanWeek {
        PlanWeek(index: index, monday: monday, phase: phase, isDeload: deload)
    }

    private func kinds(_ goal: GoalProfile?, phase: TrainingPhase, count: Int = 4,
                       variants: Set<ModuleVariant> = [.urban], staircase: Bool = false) -> [SessionKind] {
        var profile = AthleteProfile()
        if staircase { profile.staircases = [Staircase(id: "s1", name: "Escalier fictif", steps: 300, climbSec: nil)] }
        return WeekComposer.runKinds(count: count, week: week(phase), choice: ModuleChoice(module: .run, variants: variants),
                                     profile: profile, intensity: .firm, goal: goal)
    }

    private func settings(goal: GoalProfile?, objective: PlanObjective = .event(name: "Course fictive", date: "2030-06-01"),
                          modules: [ModuleChoice] = [ModuleChoice(module: .run)]) -> PlanSettings {
        var s = PlanSettings(id: "demo", name: "Plan de démo", description: nil, objective: objective, modules: modules,
                             principal: .run, trainingDays: [1, 3, 5, 6], sessionMinutes: 45, gymDays: [],
                             startLevel: .health, startDate: "2030-01-07")
        s.goal = goal
        return s
    }

    // MARK: Séances clés selon le parcours

    func testPlatLaCleEstLesIntervallesLongsPuisLAllure() {
        let flat = GoalProfile(distance: .k10, terrain: .flat, ambition: .targetTime, targetSeconds: 2700)
        XCTAssertEqual(flat.runQuality(phase: .base, stairs: false), [.longIntervals])
        XCTAssertEqual(flat.runQuality(phase: .development, stairs: false), [.longIntervals, .tempo])
        XCTAssertEqual(flat.runQuality(phase: .specific, stairs: false), [.tempo, .shortIntervals])
    }

    func testVallonneLesCotesPassentEnPremier() {
        let hilly = GoalProfile(distance: .half, terrain: .hilly)
        XCTAssertEqual(hilly.runQuality(phase: .base, stairs: false), [.hillsOrStairs])
        XCTAssertEqual(hilly.runQuality(phase: .development, stairs: false), [.hillsOrStairs, .longIntervals])
        XCTAssertEqual(hilly.runQuality(phase: .specific, stairs: false), [.hillsOrStairs, .tempo])
    }

    func testEscaliersEnContinuSeulementAvecUnEscalierEncode() {
        let stairs = GoalProfile(distance: .other, otherKm: 6, terrain: .stairs)
        XCTAssertEqual(stairs.runQuality(phase: .specific, stairs: true), [.stairsEndurance, .hillsOrStairs])
        XCTAssertEqual(stairs.runQuality(phase: .specific, stairs: false), [.hillsOrStairs, .tempo],
                       "sans escalier encodé, jamais deux fois la même séance de côtes")
    }

    func testAffutageEtEntretienInchanges() {
        let flat = GoalProfile(distance: .k10, terrain: .flat)
        XCTAssertNil(flat.runQuality(phase: .taper, stairs: false))
        XCTAssertNil(flat.runQuality(phase: .maintenance, stairs: false))
    }

    func testSansParcoursLaRegleGeneraleSApplique() {
        XCTAssertNil(GoalProfile(distance: .k10).runQuality(phase: .development, stairs: false))
    }

    func testLaCleDuParcoursPasseEnPremierDansLaSemaine() {
        let hilly = GoalProfile(distance: .half, terrain: .hilly, ambition: .targetTime, targetSeconds: 6000)
        XCTAssertEqual(kinds(hilly, phase: .development).first, .hillsOrStairs)
    }

    // MARK: Ambition

    func testFinirALAiseUneQualiteDeMoins() {
        let comfortable = GoalProfile(distance: .k10, terrain: .flat, ambition: .comfortable)
        XCTAssertEqual(comfortable.qualityCount(2), 1)
        XCTAssertEqual(comfortable.qualityCount(1), 1, "une seule qualité : on la garde")
        let target = GoalProfile(distance: .k10, terrain: .flat, ambition: .targetTime, targetSeconds: 2700)
        XCTAssertEqual(target.qualityCount(2), 2)
    }

    // MARK: Montagne, renfo, sortie longue

    func testMontagneTrailChaqueSemaineSiTrailCoche() {
        let mountain = GoalProfile(distance: .half, terrain: .mountain)
        // Semaine impaire : sans objectif, pas de trail cette semaine-là.
        let odd = PlanWeek(index: 5, monday: monday, phase: .development, isDeload: false)
        let choice = ModuleChoice(module: .run, variants: [.urban, .trail])
        let without = WeekComposer.runKinds(count: 4, week: odd, choice: choice, profile: AthleteProfile(), intensity: .firm)
        let with = WeekComposer.runKinds(count: 4, week: odd, choice: choice, profile: AthleteProfile(), intensity: .firm,
                                         goal: mountain)
        XCTAssertFalse(without.contains(.trailRun))
        XCTAssertTrue(with.contains(.trailRun))
    }

    private func mountainPlan(_ intensity: PlanIntensity, twoPerDay: Bool) throws -> GeneratedPlan {
        var s = PlanSettings(id: "demo", name: "Plan de démo", objective: .event(name: "Trail fictif", date: "2030-06-16"),
                             modules: [ModuleChoice(module: .run, variants: [.urban, .trail]), ModuleChoice(module: .strength)],
                             principal: .run, trainingDays: [1, 2, 3, 4, 6, 7], sessionMinutes: 60, gymDays: [],
                             startLevel: .health, intensity: intensity, startDate: "2030-01-07")
        s.allowTwoSessionsPerDay = twoPerDay
        s.goal = GoalProfile(distance: .half, terrain: .mountain)
        let start = StartingPoint(runMinutesPerWeek: 200, sessionsPerWeek: 5)
        let today = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!
        return try PlanGenerator(settings: s, profile: AthleteProfile(), start: start).generate(today: today)
    }

    /// Montagne avec Renfo (décisions du 24/12/2026), 4 courses + 2 renfos en « Modéré » : le trail passe avant la
    /// 2e qualité (elle devient un footing) ; au plus 3 séances dures (1 qualité, trail, renfo jambes) : le socle
    /// coureur saute ces semaines-là, même avec deux séances par jour.
    @MainActor
    func testMontagneAvecRenfoLeTrailPasseAvantLaDeuxiemeQualite() throws {
        for twoPerDay in [true, false] {
            var checked = 0
            for w in try mountainPlan(.moderate, twoPerDay: twoPerDay).weeks
            where !w.isPartial && !w.week.isDeload && w.week.phase != .taper {
                let kinds = w.sessions.map(\.kind)
                let label = "semaine \(w.week.index + 1), 2 séances par jour : \(twoPerDay)"
                XCTAssertEqual(kinds.filter { $0.module == .run }.count, 4, label)
                XCTAssertTrue(kinds.contains(.trailRun), "trail chaque semaine (\(label))")
                XCTAssertEqual(kinds.filter { $0.module == .strength }, [.strengthLower], "renfo jambes seul (\(label))")
                let qualities = kinds.filter {
                    $0.module == .run && $0.countsAsHard && ![.trailRun, .longRunEasy, .longRunProgressive].contains($0)
                }
                XCTAssertEqual(qualities.count, 1, "une qualité gardée, la 2e devient un footing (\(label))")
                XCTAssertLessThanOrEqual(kinds.filter(\.countsAsHard).count, 3, label)
                checked += 1
            }
            XCTAssertGreaterThan(checked, 4)
        }
    }

    private func mountainGenerator(_ intensity: PlanIntensity) -> PlanGenerator {
        var s = PlanSettings(id: "demo", name: "Plan de démo", objective: .event(name: "Trail fictif", date: "2030-06-16"),
                             modules: [ModuleChoice(module: .run, variants: [.urban, .trail]), ModuleChoice(module: .strength)],
                             principal: .run, trainingDays: [1, 2, 3, 4, 6, 7], sessionMinutes: 60, gymDays: [],
                             startLevel: .health, intensity: intensity, startDate: "2030-01-07")
        s.goal = GoalProfile(distance: .half, terrain: .mountain)
        return PlanGenerator(settings: s, profile: AthleteProfile())
    }

    /// Réglages changés en milieu de semaine (recalcul de la semaine en cours), montagne en « Modéré » : même plafond
    /// que pour le plan entier ; le socle coureur part, jamais le trail ni le renfo jambes.
    func testMontagneMilieuDeSemaineTrailEtRenfoJambesGardes() {
        let week = [ComposedSession(kind: .hillsOrStairs, minutes: 50), ComposedSession(kind: .trailRun, minutes: 50),
                    ComposedSession(kind: .easyRun, minutes: 40),
                    ComposedSession(kind: .longRunEasy, minutes: 90), ComposedSession(kind: .runnerCore, minutes: 60),
                    ComposedSession(kind: .strengthLower, minutes: 60)]
        // Côtes faites lundi (séance dure gardée).
        let current = CurrentWeek(monday: "2030-03-04", openDays: [3, 4, 6, 7], keptLoads: [1: DayLoad(hard: true, legs: true)],
                                  consumed: [.init(role: .quality, title: SessionKind.hillsOrStairs.label)],
                                  keptHard: 1, keptRunMinutes: 50, plannedRunMinutes: 240)
        let rest = mountainGenerator(.moderate).rest(of: week, current: current, intensity: .moderate, runVolume: 240)
        XCTAssertTrue(rest.contains { $0.kind == .trailRun }, "\(rest.map(\.kind))")
        XCTAssertTrue(rest.contains { $0.kind == .strengthLower }, "\(rest.map(\.kind))")
        XCTAssertFalse(rest.contains { $0.kind == .runnerCore }, "le socle coureur part d'abord")
        XCTAssertLessThanOrEqual(rest.filter(\.kind.countsAsHard).count + current.keptHard, 3)
    }

    /// Semaine déjà chargée (3 séances dures faites) puis objectif montagne en « Modéré » : jamais plus de 3 séances
    /// dures ; en dernier recours, le renfo jambes puis le trail partent.
    func testMontagneMilieuDeSemaineDejaChargeeNeDepassePasLePlafond() {
        let week = [ComposedSession(kind: .hillsOrStairs, minutes: 50), ComposedSession(kind: .longIntervals, minutes: 50),
                    ComposedSession(kind: .tempo, minutes: 50), ComposedSession(kind: .trailRun, minutes: 50),
                    ComposedSession(kind: .longRunEasy, minutes: 90), ComposedSession(kind: .runnerCore, minutes: 60),
                    ComposedSession(kind: .strengthLower, minutes: 60)]
        let current = CurrentWeek(monday: "2030-03-04", openDays: [5, 6, 7],
                                  keptLoads: [1: DayLoad(hard: true, legs: true), 2: DayLoad(hard: true, legs: true),
                                              4: DayLoad(hard: true, legs: true)],
                                  consumed: [.init(role: .quality, title: SessionKind.hillsOrStairs.label),
                                             .init(role: .quality, title: SessionKind.longIntervals.label),
                                             .init(role: .quality, title: SessionKind.tempo.label)],
                                  keptHard: 3, keptRunMinutes: 150, plannedRunMinutes: 290)
        let rest = mountainGenerator(.moderate).rest(of: week, current: current, intensity: .moderate, runVolume: 290)
        XCTAssertLessThanOrEqual(rest.filter(\.kind.countsAsHard).count + current.keptHard, 3, "\(rest.map(\.kind))")
        XCTAssertFalse(rest.contains { $0.kind.countsAsHard }, "\(rest.map(\.kind))")
        XCTAssertTrue(rest.contains { $0.kind == .longRunEasy })
    }

    /// La règle montagne n'abaisse jamais le plafond de l'intensité : « Intense » garde 4 séances dures.
    func testMontagneNAbaissePasLePlafondEnIntense() {
        XCTAssertEqual(PlanGenerator.mountainHardCap(2), 3)
        XCTAssertEqual(PlanGenerator.mountainHardCap(4), 4)
        let week = [ComposedSession(kind: .hillsOrStairs, minutes: 50), ComposedSession(kind: .longIntervals, minutes: 50),
                    ComposedSession(kind: .trailRun, minutes: 50), ComposedSession(kind: .easyRun, minutes: 40),
                    ComposedSession(kind: .longRunEasy, minutes: 90), ComposedSession(kind: .runnerCore, minutes: 60),
                    ComposedSession(kind: .strengthLower, minutes: 60)]
        XCTAssertEqual(PlanIntensity.intense.hardCap(sessions: week.count), 4)
        let capped = mountainGenerator(.intense).capIntensity(week, intensity: .intense)
        XCTAssertEqual(capped.filter(\.kind.countsAsHard).count, 4, "\(capped.map(\.kind))")
        XCTAssertTrue(capped.contains { $0.kind == .trailRun })
        XCTAssertTrue(capped.contains { $0.kind == .strengthLower })
        let moderate = mountainGenerator(.moderate).capIntensity(week, intensity: .moderate)
        XCTAssertEqual(moderate.filter(\.kind.countsAsHard).count, 3, "\(moderate.map(\.kind))")
    }

    /// En « Doux », le trail suit la règle générale : il devient un footing quand le renfo remplit la semaine.
    @MainActor
    func testMontagneEnDouxLeTrailSuitLaRegleGenerale() throws {
        var checked = 0
        for w in try mountainPlan(.gentle, twoPerDay: false).weeks
        where !w.isPartial && !w.week.isDeload && w.week.phase != .taper {
            let kinds = w.sessions.map(\.kind)
            XCTAssertFalse(kinds.contains(.trailRun), "semaine \(w.week.index + 1) : \(kinds)")
            checked += 1
        }
        XCTAssertGreaterThan(checked, 4)
    }

    func testParcoursQuiMonteRenfoJambesDAbord() {
        let s = settings(goal: GoalProfile(distance: .k10, terrain: .hilly),
                         modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength)])
        let kinds = WeekComposer.strengthKinds(count: 2, week: week(.development), settings: s, profile: AthleteProfile())
        XCTAssertEqual(kinds, [.runnerCore, .strengthLower])
    }

    func testSortieLongueTireeDeLaDistance() {
        XCTAssertEqual(settings(goal: GoalProfile(distance: .k5)).defaultLongRunMinutes, 60)
        XCTAssertEqual(settings(goal: GoalProfile(distance: .k10)).defaultLongRunMinutes, 75)
        XCTAssertEqual(settings(goal: GoalProfile(distance: .half)).defaultLongRunMinutes, 105)
        XCTAssertEqual(settings(goal: GoalProfile(distance: .marathon)).defaultLongRunMinutes, 150)
    }

    func testSansDateLeProfilNeChangeRien() {
        let s = settings(goal: GoalProfile(distance: .marathon, terrain: .flat), objective: .fitness)
        XCTAssertNil(s.eventGoal)
        XCTAssertEqual(s.defaultLongRunMinutes, min(120, max(60, s.sessionMinutes * 2)))
    }

    // MARK: Ce que le coach en déduit

    func testDeductionNeProposeQueLesDisciplinesCocheesEtConseilleSansAjouter() {
        let stairs = GoalProfile(disciplines: [.run, .stairs], distance: .other, otherKm: 6, terrain: .stairs)
        let d = stairs.deduction(modules: [ModuleChoice(module: .run, variants: [.urban])], hasEventDate: true)
        XCTAssertEqual(d.keys, ["escaliers", "côtes"])
        XCTAssertEqual(d.only, ["course à pied"])
        XCTAssertEqual(d.advice, "Conseil : cocher Escaliers dans Course et cocher Renfo aiderait pour les marches. Rien n'est ajouté sans toi.")
        XCTAssertEqual(d.end, "séances proches de l'épreuve")
    }

    // MARK: Lecture

    func testProfilAvecValeursInconnuesSeRelit() throws {
        let json = Data(#"{"disciplines":["run","inconnue"],"terrain":"plage"}"#.utf8)
        let goal = try Coding.decoder.decode(GoalProfile.self, from: json)
        XCTAssertEqual(goal.disciplines, [.run])
        XCTAssertNil(goal.terrain)
        XCTAssertEqual(goal.ambition, .comfortable)
    }

    func testReglagesAvecObjectifAllerRetourJSON() throws {
        let s = settings(goal: GoalProfile(disciplines: [.run, .stairs], distance: .other, otherKm: 6.5, terrain: .stairs,
                                           ambition: .targetTime, targetSeconds: 2520))
        let decoded = try Coding.decoder.decode(PlanSettings.self, from: try Coding.encoder.encode(s))
        XCTAssertEqual(decoded.goal, s.goal)
        XCTAssertEqual(decoded, s)
    }

    func testAnciensReglagesSansObjectifOuAvecObjectifIllisibleSeRelisent() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: try Coding.encoder.encode(settings(goal: nil)))
                                 as? [String: Any])
        json["goal"] = nil
        let old = try Coding.decoder.decode(PlanSettings.self, from: try JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.goal)
        XCTAssertEqual(old.name, "Plan de démo")
        for broken: Any in ["plat", 42, ["disciplines", "run"]] {
            json["goal"] = broken
            let read = try Coding.decoder.decode(PlanSettings.self, from: try JSONSerialization.data(withJSONObject: json))
            XCTAssertNil(read.goal, "\(broken)")
            XCTAssertEqual(read.objective, .event(name: "Course fictive", date: "2030-06-01"), "le reste se relit")
            XCTAssertEqual(read.modules.map(\.module), [.run])
        }
    }

    // MARK: Non-régression #230

    /// Un profil sans parcours (ou en affûtage) ne touche pas à l'alternance des escaliers (#230).
    func testSansParcoursEtEnAffutageLAlternanceDesEscaliersResteLaMeme() {
        var profile = AthleteProfile()
        profile.staircases = [Staircase(id: "s1", name: "Escalier fictif", steps: 300, climbSec: nil)]
        let choice = ModuleChoice(module: .run, variants: [.urban, .stairs])
        func kinds(_ goal: GoalProfile?, _ phase: TrainingPhase, index: Int) -> [SessionKind] {
            WeekComposer.runKinds(count: 4, week: PlanWeek(index: index, monday: monday, phase: phase, isDeload: false),
                                  choice: choice, profile: profile, intensity: .firm, goal: goal)
        }
        let noTerrain = GoalProfile(distance: .k10, ambition: .targetTime, targetSeconds: 2700)
        let flat = GoalProfile(distance: .k10, terrain: .flat, ambition: .targetTime, targetSeconds: 2700)
        for index in 1...6 {
            XCTAssertEqual(kinds(noTerrain, .development, index: index), kinds(nil, .development, index: index),
                           "semaine \(index)")
            XCTAssertTrue(kinds(noTerrain, .development, index: index).contains(.hillsOrStairs), "escaliers chaque semaine")
            XCTAssertEqual(kinds(flat, .taper, index: index), kinds(nil, .taper, index: index), "affûtage, semaine \(index)")
        }
        XCTAssertNotEqual(kinds(noTerrain, .development, index: 1), kinds(noTerrain, .development, index: 2),
                          "intervalles longs et tempo en alternance")
    }

    func testTemps() {
        XCTAssertEqual(GoalProfile.parseTime("42:00"), 2520)
        XCTAssertEqual(GoalProfile.parseTime("42"), 2520)
        XCTAssertEqual(GoalProfile.parseTime("1:30:00"), 5400)
        XCTAssertNil(GoalProfile.parseTime("1:75"))
        XCTAssertEqual(GoalProfile.timeLabel(5400), "1:30:00")
    }

    // MARK: Relecture de sécurité : saisies et fichiers hors bornes

    func testTempsTresGrandOuAuDelaDe48HeuresEstRefuseSansPlanter() {
        for text in ["999999999999999999", "9999999999999999:0:0", "9999999999999999:00", "99999999999999999999",
                     "48:00:01", "2881", "172801:00", "-5", "0", "1:-1"] {
            XCTAssertNil(GoalProfile.parseTime(text), text)
        }
        XCTAssertEqual(GoalProfile.parseTime("48:00:00"), GoalProfile.maxTargetSeconds)
        XCTAssertEqual(GoalProfile.parseTime("2880"), GoalProfile.maxTargetSeconds)
    }

    func testDistanceEtTempsHorsBornesDuFichierSontIgnores() throws {
        for (km, seconds) in [("-3", "-60"), ("0", "0"), ("1e300", "172801"), ("0.05", "9223372036854775807")] {
            let json = Data(#"{"disciplines":["run"],"distance":"other","otherKm":\#(km),"ambition":"targetTime","targetSeconds":\#(seconds)}"#.utf8)
            let goal = try Coding.decoder.decode(GoalProfile.self, from: json)
            XCTAssertNil(goal.otherKm, km)
            XCTAssertNil(goal.targetSeconds, seconds)
            XCTAssertFalse(goal.isComplete)
        }
        let ok = try Coding.decoder.decode(GoalProfile.self, from: Data(
            #"{"disciplines":["run"],"distance":"other","otherKm":6.5,"ambition":"targetTime","targetSeconds":2520}"#.utf8))
        XCTAssertEqual(ok.otherKm, 6.5)
        XCTAssertEqual(ok.targetSeconds, 2520)
        XCTAssertTrue(ok.isComplete)
    }

    func testDistanceAutreNonFinieOuHorsBornesRendLeProfilIncomplet() {
        for km in [Double.infinity, -.infinity, .nan, 0, 0.05, 1000.5, 1e300] {
            let goal = GoalProfile(distance: .other, otherKm: km)
            XCTAssertFalse(goal.isComplete, "\(km)")
            XCTAssertNil(goal.km, "\(km)")
        }
        XCTAssertTrue(GoalProfile(distance: .other, otherKm: 0.1).isComplete)
        XCTAssertTrue(GoalProfile(distance: .other, otherKm: 1000).isComplete)
        XCTAssertFalse(GoalProfile(ambition: .targetTime, targetSeconds: GoalProfile.maxTargetSeconds + 1).isComplete)
    }

    func testEtiquetteDuTempsJamaisNegative() {
        XCTAssertEqual(GoalProfile.timeLabel(-60), "0:00")
        XCTAssertEqual(GoalProfile.timeLabel(Int.max), "48:00:00")
    }

    // MARK: Titre de la carte de l'objectif

    func testTitreTireDeLObjectif() {
        XCTAssertEqual(GoalProfile(distance: .k10, terrain: .hilly).title, "10 km vallonné")
        XCTAssertEqual(GoalProfile(distance: .half, terrain: .flat).title, "Semi plat")
        XCTAssertEqual(GoalProfile(distance: .marathon, terrain: .mountain).title, "Marathon en montagne")
        XCTAssertEqual(GoalProfile(distance: .k10).title, "Course 10 km")
        XCTAssertEqual(GoalProfile(distance: .half).title, "Semi")
        XCTAssertEqual(GoalProfile(distance: .other, otherKm: 6.5).title, "Course 6,5 km")
        XCTAssertEqual(GoalProfile(disciplines: [.run, .stairs], distance: .k5).title, "5 km en escaliers")
        XCTAssertEqual(GoalProfile(terrain: .hilly).title, "Course vallonnée")
        XCTAssertEqual(GoalProfile().title, "Course")
        XCTAssertEqual(GoalProfile(disciplines: [.stairs]).title, "Escaliers")
        XCTAssertEqual(GoalProfile(disciplines: [.strength]).title, "Renfo")
        XCTAssertEqual(GoalProfile(disciplines: [.combat]).title, "Combat")
        XCTAssertEqual(GoalProfile(disciplines: [.strength, .combat]).title, "Renfo et combat")
    }

    func testCarteGardeLeNomDeLEpreuveSinonLeTitreDeLObjectif() {
        let goal = GoalProfile(distance: .k10, terrain: .hilly)
        XCTAssertEqual(EventGoalCard.title(settings(goal: goal)), "Course fictive")
        for name in ["", "  ", PlanSettings.defaultName] {
            var s = settings(goal: goal, objective: .event(name: name, date: "2030-06-01"))
            s.name = PlanSettings.defaultName
            XCTAssertEqual(EventGoalCard.title(s), "10 km vallonné", "« \(name) »")
        }
    }

    /// Une seule qualité par semaine : la séance clé 2 semaines sur 3, l'autre la 3e ; jamais deux séances dures.
    func testUneSeuleQualiteVarieUneSemaineSurTrois() {
        let hilly = GoalProfile(distance: .half, terrain: .hilly, ambition: .comfortable)
        let kinds = (0..<12).map { i in
            WeekComposer.runKinds(count: 3, week: PlanWeek(index: i, monday: monday, phase: .development, isDeload: false),
                                  choice: ModuleChoice(module: .run), profile: AthleteProfile(), intensity: .moderate, goal: hilly)
        }
        let hills = kinds.filter { $0.contains(.hillsOrStairs) }.count, long = kinds.filter { $0.contains(.longIntervals) }.count
        XCTAssertEqual(hills + long, 12, "une seule qualité par semaine")
        XCTAssertGreaterThan(long, 2)
        XCTAssertGreaterThan(hills, long)
    }

    /// Affûtage : renfo court, sans WOD la semaine de l'épreuve, et circuit seul réduit de 40 %.
    func testAffutageAllegeRenfoEtCircuit() throws {
        let today = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!
        var lengths: [Bool: Set<RenfoLength>] = [:]
        var s = PlanSettings(id: "demo", name: "Plan de démo", objective: .event(name: "Course fictive", date: "2030-05-26"),
                             modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength)],
                             principal: .run, trainingDays: [1, 2, 4, 6, 7], sessionMinutes: 60, gymDays: [],
                             startLevel: .health, startDate: "2030-01-07")
        s.goal = GoalProfile(distance: .half, terrain: .hilly)
        // Course d'abord, puis renfo d'abord (il en reste un la semaine de l'épreuve).
        for principal in [CoachModuleID.run, .strength] {
            s.principal = principal
            s.trainingDays = principal == .run ? [1, 2, 4, 6, 7] : [1, 2, 3, 4, 5, 6, 7]
            let g = try PlanGenerator(settings: s, profile: AthleteProfile(),
                                      start: StartingPoint(runMinutesPerWeek: 150, sessionsPerWeek: 4)).generate(today: today)
            let last = try XCTUnwrap(g.weeks.last)
            for w in g.weeks where w.week.phase == .taper {
                let from = PlanCalendar.string(w.week.monday)
                let end = PlanCalendar.string(w.week.monday.addingTimeInterval(7 * 86_400 + 7200))
                let isLast = w.week.index == last.week.index
                for r in g.plan.sessions.filter({ $0.date >= from && $0.date < end }).compactMap(\.renfo) {
                    lengths[isLast, default: []].insert(r.length)
                    if isLast { XCTAssertNil(r.wod) }
                }
            }
        }
        XCTAssertEqual(lengths[false], [.short])
        XCTAssertEqual(lengths[true], [.calm], "semaine de l'épreuve")
        // Circuit seul : environ 40 % de moins, en tours entiers.
        for minutes in [45, 60] {
            func seconds(_ phase: TrainingPhase, _ length: Int) -> Double {
                Double(SessionBuilder(settings: s, profile: AthleteProfile(),
                                      week: PlanWeek(index: 4, monday: monday, phase: phase, isDeload: false))
                    .martialCircuit(minutes: length, atGym: true).totalSeconds)
            }
            let share = seconds(.taper, PlanGenerator.taperMinutes(minutes)) / seconds(.development, minutes)
            XCTAssertEqual(share, 0.6, accuracy: 0.06, "\(minutes) min")
        }
        XCTAssertEqual(PlanGenerator.taperMinutes(60), 35)
        XCTAssertEqual(PlanGenerator.taperMinutes(45), 25)
        XCTAssertEqual(PlanGenerator.taperMinutes(15), 15, "jamais plus long que la durée réglée")
    }
}
