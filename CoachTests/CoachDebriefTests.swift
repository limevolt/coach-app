// CoachDebriefTests.swift — le mot du coach après le ressenti (#44, #154). Une règle = un test. Données fictives.

import XCTest
@testable import Coach

final class CoachDebriefTests: XCTestCase {
    private func step(_ minutes: Double, zone: Int, purpose: String = "work") -> RunStep {
        RunStep(purpose: purpose, goal: StepGoal(type: "time", value: minutes, unit: "min"),
                alert: StepAlert(type: "hrZone", zone: zone))
    }

    /// Footing de 40 min : effort prévu 4.
    private var easy: PlannedSession {
        PlannedSession(id: "demo-footing", date: "2030-03-05", type: .run, title: "Footing",
                       run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step(40, zone: 2)])]))
    }

    /// Fractionné : effort prévu 8.
    private var quality: PlannedSession {
        PlannedSession(id: "demo-fractionne", date: "2030-03-07", type: .run, title: "Fractionné 6 × 400 m",
                       run: RunWorkout(blocks: [RunBlock(iterations: 6, steps: [step(2, zone: 4),
                                                                                step(1, zone: 1, purpose: "recovery")])]))
    }

    private var strength: PlannedSession {
        PlannedSession(id: "demo-renfo", date: "2030-03-06", type: .strength, title: "Renfo démo")
    }

    private func measures(minutes: Int? = 40, km: Double? = 6.5, hr: Int? = 140) -> CoachDebrief.Measures {
        .init(minutes: minutes, distanceKm: km, avgHR: hr)
    }

    // MARK: Ressenti

    func testEffortTwoAboveExpectedIsHard() {
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 6, measures: measures()), .hard)
    }

    func testEffortTwoBelowExpectedIsEasy() {
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 2, measures: measures()), .easy)
    }

    func testEffortNearExpectedIsRight() {
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 4, measures: measures()), .right)
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 5, measures: measures()), .right)
        XCTAssertEqual(CoachDebrief.feel(session: quality, effort: 9, measures: measures()), .right)
        XCTAssertEqual(CoachDebrief.feel(session: quality, effort: 10, measures: measures()), .hard)
    }

    // MARK: Écourtée

    func testUnderThreeQuartersOfPlannedTimeIsShort() {
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 4, measures: measures(minutes: 29)), .short)
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 4, measures: measures(minutes: 30)), .right)
    }

    func testShortAndHardKeepsTheHardSignal() {
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 8, measures: measures(minutes: 29)), .shortHard)
        let line = CoachDebrief.sessionLine(session: easy, effort: 8, measures: measures(minutes: 29))
        XCTAssertTrue(line.contains("bien fait de t'arrêter"), line)
    }

    func testDoneFractionCountsWithoutPlannedDuration() {
        var m = CoachDebrief.Measures()
        m.doneFraction = 0.5
        XCTAssertEqual(CoachDebrief.feel(session: strength, effort: 6, measures: m), .short)
    }

    // MARK: Signaux du retour

    func testPainComesFirstAndNamesTheZone() {
        var m = measures()
        m.pain = SessionPain(zone: "knee", marked: true)
        XCTAssertEqual(CoachDebrief.feel(session: easy, effort: 4, measures: m), .pain)
        let line = CoachDebrief.sessionLine(session: easy, effort: 4, measures: m)
        XCTAssertTrue(line.hasPrefix("Douleur signalée (genou)"), line)
        XCTAssertFalse(line.contains("cible"), line)
    }

    func testFatigueMeansNothingHardTomorrow() {
        var m = measures()
        m.fatigued = true
        XCTAssertTrue(CoachDebrief.sessionLine(session: easy, effort: 4, measures: m).contains("rien de dur demain"))
    }

    func testOtherSportIsNotComparedToTheReplacedSession() {
        var m = measures(minutes: 30, km: nil, hr: 150)
        m.replacedBy = "Squash"
        let line = CoachDebrief.sessionLine(session: easy, effort: 8, measures: m)
        XCTAssertTrue(line.hasPrefix("Squash à la place, 30 min à 8/10"), line)
        XCTAssertTrue(line.contains("prudent demain"), line)
        XCTAssertFalse(line.contains("écourtée"), line)
    }

    // MARK: Tournures

    func testEasyRunEasyIsTheGoalNotAMargin() {
        let line = CoachDebrief.sessionLine(session: easy, effort: 2, measures: measures())
        XCTAssertTrue(line.contains("c'est le but"), line)
        XCTAssertFalse(line.contains("marge"), line)
    }

    func testEasyQualityLeavesAMargin() {
        XCTAssertTrue(CoachDebrief.sessionLine(session: quality, effort: 6, measures: measures()).contains("marge"))
    }

    func testHardEasyRunAdvisesToSlowDown() {
        XCTAssertTrue(CoachDebrief.sessionLine(session: easy, effort: 6, measures: measures()).contains("pouvoir parler"))
    }

    func testSessionLineQuotesTheMeasures() {
        let line = CoachDebrief.sessionLine(session: easy, effort: 4, measures: measures())
        XCTAssertTrue(line.contains("6,5 km en 40 min"), line)
        XCTAssertTrue(line.contains("pouls moyen 140 bpm"), line)
        XCTAssertTrue(line.contains("4/10"), line)
    }

    func testSessionLineWithoutMeasuresStillReads() {
        let line = CoachDebrief.sessionLine(session: easy, effort: 4, measures: .init())
        XCTAssertFalse(line.isEmpty)
        XCTAssertFalse(line.contains("pouls"), line)
    }

    func testSetsForStrengthExercisesForCircuit() {
        XCTAssertEqual(CoachDebrief.factsLine(.init(minutes: 34, setsDone: 12), type: .strength), "12 séries en 34 min")
        XCTAssertEqual(CoachDebrief.factsLine(.init(minutes: 30, setsDone: 20), type: .circuit), "20 exercices en 30 min")
    }

    func testSameSessionAlwaysGetsTheSameWording() {
        let a = CoachDebrief.sessionLine(session: easy, effort: 4, measures: measures())
        let b = CoachDebrief.sessionLine(session: easy, effort: 4, measures: measures())
        XCTAssertEqual(a, b)
    }

    // MARK: Le plan

    func testPlanLineGivesTheRealReason() {
        var next = quality
        next.coachNote = "Allégée par le coach (deux séances trop dures)"
        let line = CoachDebrief.planLine(changes: [next], next: nil)
        XCTAssertTrue(line.hasPrefix("J'ajuste"), line)
        XCTAssertTrue(line.contains("version légère (deux séances trop dures)"), line)
    }

    func testPlanLineCountsOtherChanges() {
        var a = quality
        a.coachNote = "Allégée par le coach (douleur)"
        var b = easy
        b.coachNote = "Allégée par le coach (douleur)"
        XCTAssertTrue(CoachDebrief.planLine(changes: [a, b], next: nil).contains("Et 1 autre séance ajustée."))
    }

    func testHardWithoutChangeWarnsBeforeLightening() {
        let line = CoachDebrief.planLine(changes: [], next: quality, feel: .hard)
        XCTAssertTrue(line.contains("si c'est encore dur"), line)
    }

    func testPlanLineWithoutChangeAnnouncesNextSession() {
        let line = CoachDebrief.planLine(changes: [], next: quality)
        XCTAssertTrue(line.hasPrefix("Rien ne change."), line)
        XCTAssertTrue(line.contains("Fractionné 6 × 400 m"), line)
    }

    func testPlanLineWithNothingAhead() {
        XCTAssertEqual(CoachDebrief.planLine(changes: [], next: nil), "Rien ne change pour la suite.")
    }
}
