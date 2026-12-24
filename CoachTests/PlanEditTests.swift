// PlanEditTests.swift — page « Modifier le plan » (#46) : disciplines, matériel, durée, jours de salle.
// Sportifs et plans fictifs uniquement.

import XCTest
@testable import Coach

@MainActor
final class PlanEditTests: XCTestCase {
    private let startDay = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!
    /// Mercredi 6 février 2030, 5e semaine.
    private let midPlan = Calendar.current.date(from: DateComponents(year: 2030, month: 2, day: 6, hour: 12))!

    private var profile: AthleteProfile {
        var p = AthleteProfile()
        p.gymEquipment = Equipment.fullGym
        return p
    }

    private func settings() -> PlanSettings {
        var s = PlanSettings(id: "demo", name: "Plan de démo", objective: .event(name: "Course fictive", date: "2030-06-16"),
                             modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength)],
                             principal: .run, trainingDays: [1, 2, 4, 6, 7], sessionMinutes: 60, gymDays: [2],
                             startLevel: .health, intensity: .moderate, startDate: "2030-01-07")
        s.startingPoint = StartingPoint(runMinutesPerWeek: 200, sessionsPerWeek: 5)
        return s
    }

    private func planner(_ s: PlanSettings) -> PlanChangePlanner {
        PlanChangePlanner(settings: s, profile: profile, start: s.startingPoint ?? .unknown)
    }

    private func plan(_ s: PlanSettings) throws -> TrainingPlan {
        try PlanGenerator(settings: s, profile: profile, start: s.startingPoint ?? .unknown).generate(today: startDay).plan
    }

    // Plus de « discipline principale » à choisir : l'ancienne reste si elle est cochée, sinon la première.
    func testPrincipalFollowsTheModules() {
        let p = planner(settings())
        XCTAssertEqual(p.settingsWith(modules: [ModuleChoice(module: .strength), ModuleChoice(module: .run)]).principal, .run)
        let noRun = p.settingsWith(modules: [ModuleChoice(module: .martialCross), ModuleChoice(module: .strength)])
        XCTAssertEqual(noRun.principal, .strength, "ordre course, renfo, martial cross")
        XCTAssertNil(noRun.longRunMinutes, "pas de sortie longue sans course")
        XCTAssertEqual(noRun.modules.map(\.module), [.strength, .martialCross])
    }

    // Ajouter le martial cross : dès aujourd'hui, le passé ne bouge pas, et la semaine compte un martial cross.
    func testAddingADisciplineRecalculatesFromToday() throws {
        let s = settings()
        let old = try plan(s)
        let p = planner(s)
        let new = p.settingsWith(modules: s.modules + [ModuleChoice(module: .martialCross)])
        let result = try p.change(to: new, plan: old, today: midPlan)
        for x in old.sessions where x.date < "2030-02-06" { XCTAssertTrue(result.plan.sessions.contains(x)) }
        XCTAssertTrue(result.plan.sessions.contains { $0.date >= "2030-02-11" && $0.type == .circuit }, "martial cross au programme")
        XCTAssertTrue(p.sessionsPerModule(new).contains { $0.module == .martialCross && $0.count > 0 })
        XCTAssertNil(result.profile)
    }

    // Aucune discipline, ou martial cross sans jour de salle ni sac à la maison : refusé avec la raison.
    func testBlockingSettingsAreRefused() throws {
        let s = settings()
        let p = planner(s)
        XCTAssertEqual(p.issues(for: p.settingsWith(modules: [])).first, .noModule)
        var noGym = p.settingsWith(modules: s.modules + [ModuleChoice(module: .martialCross)])
        noGym.gymDays = []
        XCTAssertTrue(p.issues(for: noGym).contains { if case .gymNeededWithoutGymDay = $0 { return true } else { return false } })
        XCTAssertThrowsError(try p.change(to: noGym, plan: try plan(s), today: midPlan))
        // Un sac de frappe à la maison suffit.
        var home = profile
        home.homeEquipment.insert(.punchingBag)
        XCTAssertFalse(p.issues(for: noGym, profile: home).contains { if case .gymNeededWithoutGymDay = $0 { return true } else { return false } })
    }

    // Nouvelle date de l'épreuve (#177) : l'objectif du plan suit (J-N, test de course) ; passé et séances faites intacts.
    func testNewEventDateUpdatesThePlanGoal() throws {
        let s = settings()
        let old = try plan(s)
        XCTAssertEqual(old.goals?.first?.date, "2030-06-16")
        let doneAhead = try XCTUnwrap(old.sessions.first { $0.date > "2030-02-06" })
        var later = s
        later.objective = .event(name: "Course fictive", date: "2030-06-30")
        let result = try planner(s).change(to: later, plan: old, done: [doneAhead.id], today: midPlan)
        XCTAssertEqual(result.plan.goals?.first?.date, "2030-06-30")
        XCTAssertEqual(result.plan.goals?.first?.title, "Course fictive")
        XCTAssertEqual(result.plan.title, later.name)
        for x in old.sessions where x.date < "2030-02-06" { XCTAssertTrue(result.plan.sessions.contains(x)) }
        XCTAssertTrue(result.plan.sessions.contains(doneAhead), "séance faite en avance gardée telle quelle")
        XCTAssertTrue(result.keptIds.contains(doneAhead.id))
    }

    // Le matériel changé part avec le résultat, pour être enregistré.
    func testEquipmentIsKeptInTheResult() throws {
        let s = settings()
        var home = profile
        home.homeEquipment = [.dumbbells, .mat]
        let result = try planner(s).change(to: s, profile: home, plan: try plan(s), today: midPlan)
        XCTAssertEqual(result.profile, home)
    }

    // Durée : la sortie longue ne descend jamais sous la durée d'une séance.
    func testDurationKeepsLongRunAboveSession() {
        let p = planner(settings())
        let s = p.settingsWith(sessionMinutes: 90, longRunMinutes: 60)
        XCTAssertEqual(s.sessionMinutes, 90)
        XCTAssertEqual(s.longRunMinutes, 90)
        XCTAssertEqual(p.durationValue, "1 h · longue 2 h")
    }

    // Jours de salle : seulement parmi les jours d'entraînement.
    func testGymDaysStayWithinTrainingDays() {
        let p = planner(settings())
        XCTAssertEqual(p.settingsWith(gymDays: [2, 3, 4]).gymDays, [2, 4], "le mercredi n'est pas un jour d'entraînement")
        XCTAssertEqual(p.gymDaysValue, "Ma")
    }

    // #194 : un jour retiré des jours d'entraînement n'est plus un jour de salle, et ne revient pas tout seul.
    func testRemovedTrainingDayLeavesTheGymDays() {
        let s = settings()
        let without = s.choosingTrainingDays([1, 4, 6, 7])
        XCTAssertEqual(without.gymDays, [])
        XCTAssertEqual(without.choosingTrainingDays([1, 2, 4, 6, 7]).gymDays, [], "le mardi revenu n'est pas un jour de salle")
    }

    // Escaliers cochés sans escalier enregistré : bloqué, puis possible une fois un escalier ajouté dans la feuille.
    func testStairsNeedAStaircase() {
        let p = planner(settings())
        var run = ModuleChoice(module: .run)
        run.variants.insert(.stairs)
        let s = p.settingsWith(modules: [run, ModuleChoice(module: .strength)])
        XCTAssertTrue(p.issues(for: s).contains(.stairsWithoutStaircase))
        var withStairs = profile
        withStairs.staircases = [Staircase(id: "demo", name: "Escalier fictif", steps: 120)]
        XCTAssertFalse(p.issues(for: s, profile: withStairs).contains(.stairsWithoutStaircase))
    }

    func testObjectiveSummary() {
        let p = planner(settings())
        let today = Calendar.current.date(from: DateComponents(year: 2030, month: 2, day: 17, hour: 12))!
        XCTAssertEqual(p.objectiveSummary(today: today), "Course fictive · dans 17 sem.")
    }
}
