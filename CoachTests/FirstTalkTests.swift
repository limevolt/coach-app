// FirstTalkTests.swift — #289 : les questions du premier lancement, et ce qu'elles changent. Données fictives.

import XCTest
@testable import Coach

@MainActor
final class FirstTalkTests: XCTestCase {
    private let today = StrictDate.date("2030-01-07")!

    private func talk() -> FirstTalk { FirstTalk(draft: PlanDraft(today: today, profile: AthleteProfile())) }

    /// Va jusqu'au bout avec les réponses déjà posées ; renvoie les questions vues.
    private func run(_ t: FirstTalk) -> [FirstTalk.Question] {
        var seen: [FirstTalk.Question] = []
        while !t.isFinished, seen.count < 20 {
            seen.append(t.question)
            let before = t.question
            t.answer(today: today)
            if !t.isFinished, t.question == before { break }
        }
        return seen
    }

    private func finish(_ t: FirstTalk) {
        t.days = [1, 3, 6]
        t.nothingAtHome = t.equipment.isEmpty && !t.hasGym
        t.effort = .right
    }

    // Sans course : cinq questions et les zones, rien de plus.
    func testShortPath() {
        let t = talk()
        t.goals = [.fit]; t.sports = [.strength]; finish(t)
        XCTAssertEqual(run(t), [.goals, .sports, .days, .equipment, .zones, .effort])
        XCTAssertTrue(t.isFinished)
        XCTAssertEqual(t.draft.issues(today: today), [])
        XCTAssertEqual(t.draft.modules[.strength]?.variants, [.home])
        XCTAssertFalse(t.draft.hasEvent)
        XCTAssertNil(t.draft.goal)
    }

    // Une course : distance, relief et date, puis des réglages complets.
    func testRacePath() {
        let t = talk()
        t.goals = [.race]; t.km = 21.1; t.terrain = .mountain; t.raceSteps = 300
        t.date = StrictDate.date("2030-04-14"); finish(t)
        XCTAssertEqual(run(t), [.goals, .distance, .relief, .date, .races, .sports, .days, .equipment, .zones, .effort])
        let s = t.draft.settings(today: today)
        XCTAssertEqual(t.draft.issues(today: today), [])
        XCTAssertEqual(s.objective, .event(name: "Semi", date: "2030-04-14"))
        XCTAssertEqual(s.goal?.distance, .half)
        XCTAssertEqual(s.goal?.steps, 300)
        XCTAssertEqual(s.principal, .run)
        XCTAssertEqual(s.choice(for: .run)?.variants, [.urban, .trail])
    }

    func testOtherDistanceKeepsItsKilometres() {
        let t = talk()
        t.goals = [.race]; t.km = 13; t.terrain = .flat; t.date = StrictDate.date("2030-04-14"); finish(t)
        _ = run(t)
        XCTAssertEqual(t.draft.goal?.distance, .other)
        XCTAssertEqual(t.draft.goal?.km, 13)
        XCTAssertEqual(t.draft.eventName, "Course de 13 km")
    }

    // On ne peut pas préparer une course sans courir : le coach le dit.
    func testRaceKeepsRunning() {
        let t = talk()
        t.goals = [.race]; t.sports = [.run]
        t.toggle(.run)
        XCTAssertEqual(t.sports, [.run])
        XCTAssertEqual(t.says, "Pour ta course, il faut courir un peu.")
    }

    // Martial cross seul : un sac ou une salle. En cours : jour et heure.
    func testMartialCross() {
        let t = talk()
        t.goals = [.fit]; t.sports = [.cross]; t.martial = [.solo]; finish(t)
        XCTAssertEqual(run(t).last, .equipment, "sans sac ni salle, on reste sur la question")
        XCTAssertEqual(t.says, "Seul, il te faut un sac, ou une salle.")
        t.toggle(Equipment.punchingBag)
        _ = run(t)
        XCTAssertEqual(t.draft.issues(today: today), [])

        let c = talk()
        c.goals = [.fit]; c.sports = [.cross]; c.martial = [.group]; c.classDay = 4; finish(c)
        XCTAssertEqual(run(c), [.goals, .sports, .martial, .classDay, .days, .equipment, .zones, .effort])
        XCTAssertEqual(c.draft.issues(today: today), [])
        XCTAssertEqual(c.draft.modules[.martialCross]?.classDay, 4)
    }

    func testStairsAskForAStaircase() {
        let t = talk()
        t.goals = [.fit]; t.sports = [.stairs]; t.staircase = 200; finish(t)
        XCTAssertTrue(run(t).contains(.stairs))
        XCTAssertEqual(t.draft.profile.staircases.first?.steps, 200)
        XCTAssertEqual(t.draft.issues(today: today), [])
    }

    func testGymFillsTheGymDays() {
        let t = talk()
        t.goals = [.muscle]; t.hasGym = true; t.zones = [.knee]; finish(t)
        _ = run(t)
        XCTAssertEqual(t.draft.gymDays, [1, 3, 6])
        XCTAssertEqual(t.draft.profile.strengthGoals, [.supportRunning, .muscle])
        XCTAssertEqual(t.draft.profile.sparedZones, [.knee])
        XCTAssertEqual(t.draft.principal, .strength)
        XCTAssertEqual(t.draft.issues(today: today), [])
    }

    func testTwoDaysAtLeast() {
        let t = talk()
        t.goals = [.fit]; t.sports = [.run]; finish(t); t.days = [2]
        XCTAssertEqual(run(t).last, .days)
        XCTAssertEqual(t.says, "Il m'en faut au moins deux.")
    }

    // Revenir : la question et la phrase d'avant, les réponses gardées.
    func testBack() {
        let t = talk()
        t.goals = [.fit]
        t.answer(today: today)
        XCTAssertEqual(t.question, .sports)
        t.back()
        XCTAssertEqual(t.question, .goals)
        XCTAssertEqual(t.says, "Un seul, ou plusieurs.")
        XCTAssertEqual(t.goals, [.fit])
        XCTAssertFalse(t.canGoBack)
    }

    // Corriger dans le résumé, revenir à la dernière question, répondre : les corrections restent.
    func testGoingBackKeepsTheCorrections() {
        let t = talk()
        t.goals = [.race]; t.km = 10; t.terrain = .flat; t.date = StrictDate.date("2030-04-14")
        t.sports = [.run, .cross, .stairs]; t.martial = [.group]; t.classDay = 4; t.staircase = 100; finish(t)
        _ = run(t)
        XCTAssertEqual(t.draft.eventName, "10 km")
        t.draft.modules[.martialCross]?.classTime = "20:15"
        t.draft.trainingDays = [1, 2, 3, 6]
        t.back()
        t.effort = .easy
        t.answer(today: today)
        XCTAssertTrue(t.isFinished)
        XCTAssertEqual(t.draft.modules[.martialCross]?.classTime, "20:15")
        XCTAssertEqual(t.draft.trainingDays, [1, 2, 3, 6])
        XCTAssertEqual(t.draft.chosenIntensity, .gentle)
        // Une réponse changée, elle, corrige ce que les questions avaient écrit.
        t.km = 42.2; t.staircase = 400
        t.apply()
        XCTAssertEqual(t.draft.eventName, "Marathon")
        XCTAssertEqual(t.draft.profile.staircases.map(\.steps), [400])
        t.draft.eventName = "Ma course"
        t.km = 10
        t.apply()
        XCTAssertEqual(t.draft.eventName, "Ma course")
    }

    // Un nouveau plan connaît déjà le matériel et les zones à ménager.
    func testAnotherPlanKeepsTheProfile() {
        var profile = AthleteProfile()
        profile.homeEquipment = [.dumbbells, .treadmill]
        profile.sparedZones = [.knee]
        profile.strengthGoals = [.muscle]
        let t = FirstTalk(draft: PlanDraft(today: today, profile: profile))
        XCTAssertEqual(t.equipment, [.dumbbells])
        XCTAssertEqual(t.zones, [.knee])
        t.goals = [.fit]; t.sports = [.strength]; t.days = [1, 3]; t.effort = .right
        t.toggle(Equipment.kettlebell)
        _ = run(t)
        XCTAssertEqual(t.draft.profile.homeEquipment, [.dumbbells, .kettlebell, .treadmill])
        XCTAssertEqual(t.draft.profile.sparedZones, [.knee])
        XCTAssertEqual(t.draft.profile.strengthGoals, [.muscle])
    }

    func testTypedDistanceIsBounded() {
        XCTAssertEqual(["12,5", "-50", "99999999999999999999999", "", "nan"].map(FirstTalk.typedKm), [12.5, 0, 300, 0, 0])
    }

    // Chaque question passe la même étape au moteur : un vrai plan sort de chaque parcours.
    func testAnswersMakeARealPlan() throws {
        let t = talk()
        t.goals = [.race, .muscle]; t.km = 10; t.terrain = .hilly; t.date = StrictDate.date("2030-04-14")
        t.sports = [.run, .strength]; finish(t)
        _ = run(t)
        let plan = try PlanGenerator(settings: t.draft.settings(today: today), profile: t.draft.profile, memory: CoachMemory(), start: .unknown).generate().plan
        XCTAssertGreaterThan(plan.sessions.count, 20)
    }
}
