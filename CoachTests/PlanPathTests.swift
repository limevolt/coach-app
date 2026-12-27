// PlanPathTests.swift — le chemin du plan, le mot d'une semaine, « Ton plan » et « Ça grimpe comment ? » (#287).
// Données fictives, semaine du lundi 4 mars 2030.

import XCTest
@testable import Coach

final class PlanPathTests: XCTestCase {
    private func at(_ day: Int) -> Date { Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: day, hour: 9))! }
    private func session(_ id: String, _ day: Int) -> PlannedSession {
        PlannedSession(id: id, date: String(format: "2030-03-%02d", day), type: .run, title: "Course")
    }
    private func plan(_ sessions: [PlannedSession]) -> TrainingPlan {
        TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Démo", notes: nil, goals: nil, sessions: sessions)
    }

    func testOneStepPerWeekEvenEmptyOnes() {
        let path = PlanPath.make(plan: plan([session("a", 5), session("b", 7), session("c", 12), session("d", 26)]),
                                 light: ["2030-03-18"], goal: at(26), isDone: { ["a", "b"].contains($0) }, now: at(13))
        XCTAssertEqual(path.steps.map(\.number), [1, 2, 3, 4])
        XCTAssertEqual(path.steps.map(\.state), [.past, .current, .coming, .coming])
        XCTAssertEqual(path.steps.map(\.planned), [2, 1, 0, 1])
        XCTAssertTrue(path.steps[0].isPerfect)
        XCTAssertTrue(path.steps[2].isLight)
        XCTAssertTrue(path.steps[3].isGoal)
        XCTAssertEqual(path.steps[0].spoken, "Semaine 1, parfaite, 2 sur 2")
        XCTAssertTrue(PlanPath.make(plan: plan([]), isDone: { _ in false }, now: at(5)).steps.isEmpty)
    }

    // Les étapes ne se recouvrent jamais, et le chemin monte.
    func testPathLayout() {
        for count in [1, 4, 5, 12, 22] {
            let points = (0..<count).map { PlanPath.point($0, count: count, in: CGSize(width: 300, height: 88 * CGFloat(PlanPath.rows(count) - 1))) }
            for (i, a) in points.enumerated() {
                XCTAssertTrue((0...300).contains(a.x))
                for b in points.dropFirst(i + 1) { XCTAssertGreaterThan(hypot(a.x - b.x, a.y - b.y), 60, "\(count) semaines") }
            }
            XCTAssertGreaterThanOrEqual(points.first!.y, points.last!.y)
        }
    }

    func testPastWeekIsNeverAReproach() {
        for word in [WeekWord.past(done: 0, planned: 4, extras: 0), WeekWord.past(done: 1, planned: 4, extras: 2)] {
            XCTAssertFalse(word.lowercased().contains("manqu"))
            XCTAssertFalse(word.contains("0"))
        }
        XCTAssertEqual(WeekWord.title(done: 4, planned: 4), "Semaine\nparfaite.")
    }

    // MARK: « Ton plan »

    private var planner: PlanChangePlanner {
        let settings = PlanSettings(id: "demo", name: "Démo", objective: .event(name: "10 km", date: "2030-06-16"),
                                    modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength)], principal: .run,
                                    trainingDays: [1, 3, 5], sessionMinutes: 45, gymDays: [], startLevel: .test,
                                    startDate: "2030-03-04")
        return PlanChangePlanner(settings: settings, profile: AthleteProfile())
    }

    func testDaysRecap() {
        let same = PlanTalk.days(planner.settings.effectiveTrainingDays, planner, today: at(5))
        XCTAssertNil(same.change)
        let more = PlanTalk.days([1, 3, 5, 6], planner, today: at(5))
        XCTAssertEqual(more.change, .days([1, 3, 5, 6]))
        XCTAssertEqual(more.lines.first, .init(name: "Tes jours", before: "Lu Me Ve", after: "Lu Me Ve Sa"))
        XCTAssertNil(PlanTalk.days([], planner, today: at(5)).change, "aucun jour : rien à valider")
    }

    func testIntensityRecapFollowsTheRules() {
        for harder in [true, false] {
            let recap = PlanTalk.intensity(harder: harder, planner, today: at(5))
            guard let level = PlanTalk.level(planner, harder: harder) else { XCTAssertNil(recap.change); continue }
            XCTAssertEqual(recap.change != nil, planner.option(for: level, today: at(5)) == .allowed)
        }
    }

    // MARK: Relief et marches

    func testStepsChangeTheKeySessions() {
        XCTAssertEqual(GoalProfile(terrain: .hilly).effectiveTerrain, .hilly)
        XCTAssertEqual(GoalProfile(terrain: .hilly, steps: 100).effectiveTerrain, .hilly)
        XCTAssertEqual(GoalProfile(terrain: .hilly, steps: 300).effectiveTerrain, .stairs)
        let steep = GoalProfile(terrain: .mountain, steps: 600)
        XCTAssertEqual(steep.effectiveTerrain, .stairs)
        XCTAssertTrue(steep.weeklyTrail, "les marches ne retirent pas le trail")
    }

    func testStepsAreReadSafely() throws {
        let kept = GoalProfile(terrain: .flat, steps: 600)
        XCTAssertEqual(try JSONDecoder().decode(GoalProfile.self, from: JSONEncoder().encode(kept)), kept)
        XCTAssertNil(try JSONDecoder().decode(GoalProfile.self, from: Data(#"{"steps":-5}"#.utf8)).steps)
        XCTAssertNil(try JSONDecoder().decode(GoalProfile.self, from: Data("{}".utf8)).steps, "ancien plan")
    }

    func testWeekStepListsItsSessions() {
        let chat = CoachChat(sessions: [session("a", 5), session("b", 12)], now: at(4))
        XCTAssertEqual(chat.turn(.week("2030-03-11")).replies.map(\.effect), [.step(.session("b"))])
    }
}
