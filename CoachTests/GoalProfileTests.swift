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
        XCTAssertEqual(stairs.runQuality(phase: .specific, stairs: false), [.hillsOrStairs, .hillsOrStairs])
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

    func testAncienPlanSansProfilSeRelit() throws {
        let json = Data(#"{"disciplines":["run","inconnue"],"terrain":"plage"}"#.utf8)
        let goal = try Coding.decoder.decode(GoalProfile.self, from: json)
        XCTAssertEqual(goal.disciplines, [.run])
        XCTAssertNil(goal.terrain)
        XCTAssertEqual(goal.ambition, .comfortable)
    }

    func testTemps() {
        XCTAssertEqual(GoalProfile.parseTime("42:00"), 2520)
        XCTAssertEqual(GoalProfile.parseTime("42"), 2520)
        XCTAssertEqual(GoalProfile.parseTime("1:30:00"), 5400)
        XCTAssertNil(GoalProfile.parseTime("1:75"))
        XCTAssertEqual(GoalProfile.timeLabel(5400), "1:30:00")
    }
}
