// ClimbCounterTests.swift — montées d'escaliers à l'altimètre (#10) : une règle = un test. Mesures fictives, une par seconde.

import XCTest
@testable import Coach

final class ClimbCounterTests: XCTestCase {
    /// Un trajet fictif : des morceaux (durée en secondes, mètres gagnés), avec un petit bruit de baromètre.
    private struct Walk {
        var counter: ClimbCounter
        var time = 0.0, altitude = 0.0
        var found: [ClimbCounter.Climb] = []

        init(steps: Int? = nil) { counter = ClimbCounter(steps: steps) }

        mutating func go(_ seconds: Int, _ meters: Double, heartRate: Int? = nil) {
            for _ in 0..<seconds {
                time += 1
                altitude += meters / Double(seconds)
                let noise = [0.0, 0.2, -0.15, 0.1, -0.2][Int(time) % 5]
                if let c = counter.add(time: time, altitude: altitude + noise, heartRate: heartRate) { found.append(c) }
            }
        }
    }

    func testCountsEachClimbWithItsTime() {
        var w = Walk()
        for _ in 0..<4 {
            w.go(40, 0)       // attente en bas
            w.go(60, 24)      // montée
            w.go(20, 0)       // souffle en haut
            w.go(70, -24)     // descente
        }
        XCTAssertEqual(w.counter.climbs.count, 4)
        XCTAssertEqual(w.found, w.counter.climbs, "chaque montée est annoncée une fois")
        for (i, c) in w.counter.climbs.enumerated() {
            XCTAssertEqual(c.start, Double(190 * i + 40), accuracy: 3, "l'attente en bas ne compte pas")
            XCTAssertEqual(c.seconds, 60, accuracy: 5, "l'attente en haut non plus")
            XCTAssertEqual(c.gain, 24, accuracy: 0.6)
        }
        XCTAssertEqual(w.counter.totalGain, 96, accuracy: 2)
    }

    func testLandingsDoNotCutAClimb() {
        var w = Walk()
        w.go(10, 0)
        for _ in 0..<5 { w.go(20, 6); w.go(8, 0); w.go(3, -0.5) }   // paliers, deux marches redescendues
        w.go(30, -20)
        XCTAssertEqual(w.counter.climbs.count, 1)
    }

    func testCurrentClimbIsLive() throws {
        var w = Walk()
        w.go(30, 0)
        XCTAssertNil(w.counter.current)
        w.go(30, 12)
        let live = try XCTUnwrap(w.counter.current)
        XCTAssertEqual(live.seconds, 30, accuracy: 3)
        XCTAssertEqual(live.gain, 12, accuracy: 0.6)
        w.go(20, -10)
        XCTAssertNil(w.counter.current)
        XCTAssertEqual(w.counter.phase, .descending)
    }

    func testSmallRisesAreIgnored() {
        var w = Walk()
        w.go(15, 4); w.go(15, -4)
        XCTAssertEqual(w.counter.climbs.count, 0, "moins de 5 m")
        var stairs = Walk(steps: 200)   // escalier de 34 m : une demi-montée de 15 m ne compte pas
        stairs.go(40, 15); stairs.go(40, -15); stairs.go(90, 34); stairs.go(60, -34)
        XCTAssertEqual(stairs.counter.climbs.count, 1)
    }

    func testLiftIsNotAClimb() {
        var w = Walk()
        w.go(10, 0); w.go(20, 40); w.go(20, -40)
        XCTAssertEqual(w.counter.climbs.count, 0)
    }

    // Le baromètre dérive avec la météo : attendre une demi-heure ne crée pas de montée et ne fausse pas la suivante.
    func testSlowDriftIsNotAClimb() {
        var w = Walk()
        w.go(1800, 15)
        XCTAssertEqual(w.counter.climbs.count, 0)
        XCTAssertNil(w.counter.current)
        w.go(60, 24); w.go(1200, 10); w.go(60, -24)
        XCTAssertEqual(w.counter.climbs.count, 1)
        XCTAssertEqual(w.counter.climbs[0].seconds, 60, accuracy: 6)
        XCTAssertEqual(w.counter.climbs[0].gain, 24, accuracy: 1.5)
    }

    func testGapOrPauseDropsTheClimb() {
        var w = Walk()
        w.go(30, 12)
        w.time += ClimbCounter.maxGap + 5
        w.go(5, 0); w.go(30, -12)
        XCTAssertEqual(w.counter.climbs.count, 0)
        w.go(30, 12)
        w.counter.pause()
        XCTAssertNil(w.counter.current)
        w.go(30, -12)
        XCTAssertEqual(w.counter.climbs.count, 0)
    }

    // Arrivé en haut, on met en pause pour souffler (ou la montre se tait) : la montée est faite.
    func testPauseOrGapAtTheTopKeepsTheClimb() {
        var w = Walk()
        w.go(10, 0); w.go(60, 24); w.go(10, 0)
        XCTAssertNotNil(w.counter.pause())
        w.go(60, -24); w.go(60, 24); w.go(10, 0)
        w.time += ClimbCounter.maxGap + 5
        w.go(60, -24)
        XCTAssertEqual(w.counter.climbs.count, 2)
        XCTAssertEqual(w.found.count, 1, "la montée coupée est annoncée à la mesure suivante")
    }

    func testIsolatedJumpIsIgnored() {
        for jump in [30.0, -5] {
            var w = Walk()
            w.go(10, 0); w.go(30, 12)
            w.counter.add(time: w.time + 0.5, altitude: w.altitude + jump)
            w.go(30, 12); w.go(40, -24)
            XCTAssertEqual(w.counter.climbs.count, 1)
            XCTAssertEqual(w.counter.totalGain, 24, accuracy: 0.6)
        }
    }

    func testBadMeasuresAreIgnored() {
        var c = ClimbCounter()
        c.add(time: 1, altitude: 0)
        c.add(time: 2, altitude: .nan)
        c.add(time: .infinity, altitude: 3)
        c.add(time: 3, altitude: 50_000)
        c.add(time: 0.5, altitude: 30)
        XCTAssertEqual(c.phase, .waiting)
        XCTAssertTrue(c.climbs.isEmpty)
    }

    func testHeartRateOfTheClimb() throws {
        var w = Walk()
        w.go(10, 0, heartRate: 100)
        w.go(30, 12, heartRate: 150); w.go(30, 12, heartRate: 170)
        w.go(1, 0, heartRate: 999)
        w.go(40, -24, heartRate: 120)
        let c = try XCTUnwrap(w.counter.climbs.first)
        XCTAssertEqual(Double(try XCTUnwrap(c.averageHeartRate)), 160, accuracy: 4)
        XCTAssertEqual(c.maxHeartRate, 170)
    }

    func testFinishKeepsTheLastClimb() {
        var w = Walk()
        w.go(5, 0); w.go(60, 24)
        XCTAssertNotNil(w.counter.finish())
        XCTAssertNil(w.counter.finish(), "une seule fois")
        XCTAssertEqual(w.counter.climbs.count, 1)
    }
}
