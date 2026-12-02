// HomeDoneCardTests.swift — carte du jour faite (#154) : chiffres de la montre et « En attente de la montre ».
// Données fictives.

import XCTest
@testable import Coach

final class HomeDoneCardTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_900_000_000)

    private func session(_ type: SessionType) -> PlannedSession {
        PlannedSession(id: "demo-\(type)", date: "2030-03-05", type: type, title: "Séance démo")
    }

    private var run: HealthActivity {
        HealthActivity(id: "a-run", start: t0, end: t0.addingTimeInterval(3120), kind: "running",
                       durationSec: 3120, distanceKm: 8.4, avgHR: 141.4, sourceName: "Exercice", sourceBundleId: "demo")
    }

    private func log(sets: Int = 0, at date: Date) -> SessionLog {
        SessionLog(id: UUID(), sessionId: "demo", completedAt: date, rpe: nil, note: nil,
                   sets: sets == 0 ? nil : Array(repeating: SetLog(exercise: "demo", setNumber: 1, reps: 10), count: sets),
                   title: nil, kind: nil)
    }

    func testRunShowsDurationDistanceAndHeartRate() {
        let stats = TodayCard.doneStats(session(.run), activity: run, log: nil, waiting: false)
        XCTAssertEqual(stats.map(\.label), ["Durée", "Distance", "FC moy."])
        XCTAssertEqual(stats.map(\.value), ["52", 8.4.formatted(.number.precision(.fractionLength(1))), "141"])
    }

    func testRunNeverShowsWatchBlocksAsSets() {
        let stats = TodayCard.doneStats(session(.run), activity: nil, log: log(sets: 3, at: t0), waiting: false)
        XCTAssertFalse(stats.map(\.label).contains("Séries"))
    }

    func testStrengthShowsSets() {
        let stats = TodayCard.doneStats(session(.strength), activity: nil, log: log(sets: 12, at: t0), waiting: false)
        XCTAssertEqual(stats.map(\.label), ["Séries"])
    }

    func testWaitingShowsDashes() {
        let stats = TodayCard.doneStats(session(.run), activity: nil, log: nil, waiting: true)
        XCTAssertEqual(stats.map(\.value), ["—", "—", "—"])
    }

    func testWaitsForWatchOnlyForARecentRunWithHealth() {
        let recent = log(at: t0)
        let now = t0.addingTimeInterval(3600)
        XCTAssertTrue(TodayCard.waitsForWatch(session(.run), activity: nil, log: recent, healthOn: true, now: now))
        XCTAssertFalse(TodayCard.waitsForWatch(session(.run), activity: nil, log: recent, healthOn: false, now: now),
                       "sans Santé, rien n'arrivera")
        XCTAssertFalse(TodayCard.waitsForWatch(session(.run), activity: run, log: recent, healthOn: true, now: now))
        XCTAssertFalse(TodayCard.waitsForWatch(session(.strength), activity: nil, log: recent, healthOn: true, now: now))
        XCTAssertFalse(TodayCard.waitsForWatch(session(.run), activity: nil, log: recent, healthOn: true,
                                               now: t0.addingTimeInterval(4 * 3600)))
    }
}
