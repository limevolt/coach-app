// CoachDebriefTests.swift — le mot du coach après le ressenti (#44, #154). Une règle = un test. Données fictives.

import XCTest
@testable import Coach

final class CoachDebriefTests: XCTestCase {
    private func step(_ minutes: Double, zone: Int) -> RunStep {
        RunStep(purpose: "work", goal: StepGoal(type: "time", value: minutes, unit: "min"),
                alert: StepAlert(type: "hrZone", zone: zone))
    }

    /// Footing de 40 min : effort prévu 4.
    private var easy: PlannedSession {
        PlannedSession(id: "demo-footing", date: "2030-03-05", type: .run, title: "Footing",
                       run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step(40, zone: 2)])]))
    }

    private func measures(minutes: Int? = 40, km: Double? = 6.5, hr: Int? = 140) -> CoachDebrief.Measures {
        .init(minutes: minutes, distanceKm: km, avgHR: hr, setsDone: nil)
    }

    func testEffortTwoAboveExpectedIsHard() {
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 6, measures: measures()), .hard)
    }

    func testEffortTwoBelowExpectedIsEasy() {
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 2, measures: measures()), .easy)
    }

    func testEffortNearExpectedIsRight() {
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 4, measures: measures()), .right)
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 5, measures: measures()), .right)
    }

    func testUnderThreeQuartersOfPlannedTimeIsShort() {
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 8, measures: measures(minutes: 29)), .short)
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 4, measures: measures(minutes: 30)), .right)
    }

    func testSessionLineQuotesTheMeasures() {
        let line = CoachDebrief.sessionLine(session: easy, effort: 4, measures: measures())
        XCTAssertTrue(line.contains("6,5 km en 40 min"), line)
        XCTAssertTrue(line.contains("pouls moyen 140"), line)
        XCTAssertTrue(line.contains("4/10"), line)
    }

    func testSessionLineWithoutMeasuresStillReads() {
        let line = CoachDebrief.sessionLine(session: easy, effort: 4, measures: .init())
        XCTAssertFalse(line.isEmpty)
        XCTAssertFalse(line.contains("pouls"), line)
    }

    func testSetsReplaceDistanceForStrength() {
        let facts = CoachDebrief.factsLine(.init(minutes: 34, distanceKm: nil, avgHR: nil, setsDone: 12))
        XCTAssertEqual(facts, "12 séries en 34 min")
    }

    func testSameSessionAlwaysGetsTheSameWording() {
        let a = CoachDebrief.sessionLine(session: easy, effort: 4, measures: measures())
        let b = CoachDebrief.sessionLine(session: easy, effort: 4, measures: measures())
        XCTAssertEqual(a, b)
    }

    func testPlanLineNamesTheLightenedSession() {
        var next = easy
        next.id = "demo-fractionne"
        next.title = "Fractionné 4 × 400 m"
        next.coachNote = "Allégée par le coach (séances dures)"
        let line = CoachDebrief.planLine(changes: [next], next: nil)
        XCTAssertTrue(line.hasPrefix("J'allège"), line)
        XCTAssertTrue(line.contains("Fractionné 4 × 400 m"), line)
    }

    func testPlanLineWithoutChangeAnnouncesNextSession() {
        var next = easy
        next.title = "Fractionné 6 × 400 m"
        let line = CoachDebrief.planLine(changes: [], next: next)
        XCTAssertTrue(line.hasPrefix("Rien ne change."), line)
        XCTAssertTrue(line.contains("Fractionné 6 × 400 m"), line)
    }

    func testPlanLineWithNothingAhead() {
        XCTAssertEqual(CoachDebrief.planLine(changes: [], next: nil), "Rien ne change pour la suite.")
    }
}
