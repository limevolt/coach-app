// RaceForecastTests.swift — point de forme avant l'épreuve (#168, C) : données fictives.

import XCTest
@testable import Coach

final class RaceForecastTests: XCTestCase {
    private let now = PlanDate.date("2030-04-01")!
    private let race = PlanDate.date("2030-05-27")!

    private func test(_ date: String, _ seconds: Double, confirmed: Bool? = nil) -> RunTestResult {
        RunTestResult(date: date, seconds: seconds, sessionId: date, confirmed: confirmed)
    }

    private func forecast(_ goal: GoalProfile, _ tests: [RunTestResult], longest: Double? = 60) -> RaceForecast? {
        RaceForecast.make(goal: goal, raceDay: race, tests: tests, reference: RunTest.reference(tests), longestRun: longest, now: now)
    }

    func testTempsEstimeSurDixKilometres() throws {
        // 3 km en 14:00 → 10 km : 840 × (10 ÷ 3)^1,07 = 3046 s, de − 5 à + 7 %.
        let f = try XCTUnwrap(forecast(GoalProfile(distance: .k10), [test("2030-03-30", 840)]))
        XCTAssertEqual(f.seconds.lowerBound, 3046 * 0.95, accuracy: 3)
        XCTAssertEqual(f.seconds.upperBound, 3046 * 1.07, accuracy: 3)
        XCTAssertNil(f.status, "sans temps visé, pas de verdict")
        XCTAssertFalse(f.isFlatEquivalent)
        XCTAssertEqual(f.enduranceLabel, "60 min sur 75")
    }

    func testVerdictFaceAuTempsVise() throws {
        func status(_ target: Int, terrain: GoalTerrain? = .flat) throws -> RaceForecast.Status? {
            try XCTUnwrap(forecast(GoalProfile(distance: .k10, terrain: terrain, ambition: .targetTime, targetSeconds: target),
                                   [test("2030-03-30", 840)])).status
        }
        XCTAssertEqual(try status(3400), .ahead)
        XCTAssertEqual(try status(3050), .onTrack)
        XCTAssertEqual(try status(3000), .behind, "plus rapide que le milieu de la fourchette")
        XCTAssertEqual(try status(2700), .behind)
        XCTAssertEqual(forecast(GoalProfile(distance: .k10, terrain: .flat, ambition: .targetTime, targetSeconds: 2700),
                                [test("2030-03-30", 840)])?.statusLabel, "En retard sur ton objectif de 45:00")
        XCTAssertNil(try status(2700, terrain: .hilly), "parcours qui monte : pas de verdict")
    }

    func testParcoursQuiMonteEquivalentSurLePlat() throws {
        XCTAssertTrue(try XCTUnwrap(forecast(GoalProfile(distance: .k10, terrain: .stairs), [test("2030-03-30", 840)])).isFlatEquivalent)
    }

    func testLeProgresSePoursuitAMoitieEtPlafonne() {
        // 2 % gagnés en 56 jours, 56 jours restants : 2 % ÷ 2 = 1 %.
        let tests = [test("2030-02-02", 900), test("2030-03-02", 891), test("2030-03-30", 882)]
        XCTAssertEqual(RaceForecast.expectedGain(tests, reference: tests[2], daysLeft: 56), 0.01, accuracy: 0.001)
        XCTAssertEqual(RaceForecast.expectedGain(tests, reference: tests[2], daysLeft: 600), 0.05, "5 % au plus")
        XCTAssertEqual(RaceForecast.expectedGain(Array(tests.suffix(2)), reference: tests[2], daysLeft: 56), 0, "deux tests : trop tôt")
        let slower = [test("2030-02-02", 880), test("2030-03-02", 890), test("2030-03-30", 900)]
        XCTAssertEqual(RaceForecast.expectedGain(slower, reference: slower[2], daysLeft: 56), 0, "jamais de baisse prévue")
    }

    func testVitesseQuiStagne() {
        XCTAssertTrue(RaceForecast.isStalling([test("2030-02-02", 850), test("2030-03-02", 846), test("2030-03-30", 848)], now: now))
        XCTAssertFalse(RaceForecast.isStalling([test("2030-02-02", 850), test("2030-03-02", 846), test("2030-03-30", 835)], now: now))
        XCTAssertFalse(RaceForecast.isStalling([test("2030-03-02", 850), test("2030-03-30", 850)], now: now), "deux tests : trop tôt")
        XCTAssertFalse(RaceForecast.isStalling([test("2030-02-02", 850), test("2030-03-02", 846), test("2030-03-30", 700, confirmed: false)], now: now),
                       "un temps pas confirmé ne compte pas")
    }

    func testPasDEstimationSansTestNiDistance() {
        XCTAssertNil(forecast(GoalProfile(distance: .k10), []))
        XCTAssertNil(forecast(GoalProfile(disciplines: [.strength]), [test("2030-03-30", 840)]))
        XCTAssertNil(RaceForecast.make(goal: GoalProfile(distance: .k10), raceDay: PlanDate.date("2030-03-01")!,
                                       tests: [test("2030-02-28", 840)], reference: test("2030-02-28", 840), longestRun: nil, now: now))
    }

    func testMarathonFourchettePlusLargeDuCoteLent() throws {
        let f = try XCTUnwrap(forecast(GoalProfile(distance: .marathon), [test("2030-03-30", 840)]))
        let time = RaceForecast.equivalent(840, km: 42.2) * 1.09
        XCTAssertGreaterThan(f.seconds.upperBound - time, time - f.seconds.lowerBound)
    }

    func testMarathonPlusLentAvecPeuDeCourse() {
        XCTAssertEqual(RaceForecast.enduranceFactor(km: 21.1, weeklyMinutes: 60), 1, "jusqu'au semi, la formule est juste")
        XCTAssertEqual(RaceForecast.enduranceFactor(km: 42.2, weeklyMinutes: 300), 1.05, accuracy: 0.0001)
        XCTAssertEqual(RaceForecast.enduranceFactor(km: 42.2, weeklyMinutes: 120), 1.09, accuracy: 0.0001)
        XCTAssertEqual(RaceForecast.enduranceFactor(km: 42.2, weeklyMinutes: nil), 1.09, accuracy: 0.0001, "volume inconnu : prudent")
        XCTAssertLessThan(RaceForecast.enduranceFactor(km: 25, weeklyMinutes: 120), 1.02, "progressif après le semi")
    }

    func testLAffutageNeFaitPasBaisserLeVolumeHabituel() {
        let runs = (0..<8).map { w in
            LoadItem(date: now.addingTimeInterval(-Double(w) * 7 * 86_400 - 86_400), minutes: w < 2 ? 100 : 280, effort: 4, isRun: true)
        }
        XCTAssertEqual(RaceForecast.habitualMinutes(runs, now: now), 280)
    }

    func testAffichageDesTemps() {
        XCTAssertEqual(RaceForecast.label(3046), "51:00")
        XCTAssertEqual(RaceForecast.label(3590), "1 h 00")
        XCTAssertEqual(RaceForecast.label(6420), "1 h 47")
    }
}
