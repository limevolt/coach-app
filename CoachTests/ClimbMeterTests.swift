// ClimbMeterTests.swift — montée et descente d'une course (#294). Altitudes fictives.

import XCTest
@testable import Coach

final class ClimbMeterTests: XCTestCase {
    private func meter(_ altitudes: [Double], accuracy: Double = 4) -> ClimbMeter {
        var m = ClimbMeter()
        for a in altitudes { m.add(altitude: a, accuracy: accuracy) }
        return m
    }

    func testFlatGroundThatShakesIsNotAClimb() {
        XCTAssertEqual(meter((0..<200).map { $0.isMultiple(of: 2) ? 50 : 54 }), meter([50]))
    }

    func testUpAndDown() {
        let m = meter(Array(stride(from: 20.0, through: 80, by: 1)) + Array(stride(from: 80.0, through: 50, by: -1)))
        XCTAssertEqual(m.up, 60, accuracy: ClimbMeter.step)
        XCTAssertEqual(m.down, 30, accuracy: ClimbMeter.step)
    }

    func testVagueMeasuresAndPauses() {
        XCTAssertEqual(meter([20, 80], accuracy: 30).up, 0)
        XCTAssertEqual(meter([20, 80], accuracy: -1).up, 0)
        var m = meter([20])
        m.rest()
        m.add(altitude: 80, accuracy: 4)
        XCTAssertEqual(m.up, 0, "monté pendant la pause")
    }

    private func run(minutes: Double, climb: Double? = nil, from bundle: String = "com.exemple.coach.watch") -> HealthActivity {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        return HealthActivity(id: "a", start: start, end: start.addingTimeInterval(minutes * 60), kind: "running",
                              durationSec: minutes * 60, distanceKm: 4, avgHR: 140, sourceName: "Coach",
                              sourceBundleId: bundle, ascentM: climb)
    }

    func testDoneRunTellsItsClimb() {
        let facts = DoneItem.facts(activity: run(minutes: 35, climb: 62.4), effort: 6, minutesShown: false)
        XCTAssertEqual(facts.map(\.text), ["35 minutes", "62 m de montée", "140 cœur moyen", "effort soutenu"])
        XCTAssertEqual(DoneItem.facts(activity: run(minutes: 35, climb: 2), effort: nil, minutesShown: false).count, 2, "à plat : rien")
    }

    func testFalseStartIsNotShown() {
        func extras(_ minutes: Double) -> Int {
            HealthLinking.resolve(sessions: [], activities: [run(minutes: minutes)], doneByLog: [], choices: ActivityChoices(),
                                 ownBundlePrefix: "com.exemple.coach").extras.count
        }
        XCTAssertEqual(extras(1), 0)
        XCTAssertEqual(extras(12), 1)
    }

    func testRunLedByCoachIsKnownAndStillRead() {
        XCTAssertTrue(run(minutes: 30).comes(from: "com.exemple.coach"))
        XCTAssertFalse(run(minutes: 30).isWrittenByCoach("com.exemple.coach"))
        XCTAssertFalse(run(minutes: 30, from: "com.autre").comes(from: "com.exemple.coach"))
    }

    func testClimbIsKeptAndOnlyRecentOwnRunsAreRead() {
        let now = Date(timeIntervalSince1970: 1_700_000_000 + 86_400)
        XCTAssertTrue(PlanStore.missesClimb(run(minutes: 30), own: "com.exemple.coach", now: now))
        XCTAssertFalse(PlanStore.missesClimb(run(minutes: 30, climb: 0), own: "com.exemple.coach", now: now), "déjà mesurée : à plat")
        XCTAssertFalse(PlanStore.missesClimb(run(minutes: 30, from: "com.autre"), own: "com.exemple.coach", now: now))
        XCTAssertFalse(PlanStore.missesClimb(run(minutes: 30), own: "com.exemple.coach", now: now.addingTimeInterval(20 * 86_400)))
        XCTAssertEqual(PlanStore.keepingClimbs([run(minutes: 30)], from: [run(minutes: 30, climb: 62)]).first?.ascentM, 62)
    }

    func testPhoneStopsOnlyTheRunInProgressAndNeverLate() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let stop = RunStop(sessionId: "s1", askedAt: now)
        XCTAssertTrue(stop.applies(to: "s1", now: now.addingTimeInterval(2)))
        XCTAssertFalse(stop.applies(to: "s2", now: now))
        XCTAssertFalse(stop.applies(to: nil, now: now), "déjà finie ou abandonnée")
        XCTAssertFalse(stop.applies(to: "s1", now: now.addingTimeInterval(60)), "arrivée trop tard")
    }
}
