// LiveRunTests.swift — course menée par Coach (#244), étape 1 : étapes, allure lissée, alertes. Données fictives.

import XCTest
@testable import Coach

final class LiveRunTests: XCTestCase {
    private func zone(_ bpm: Double) -> Int? { bpm < 120 ? 1 : bpm < 140 ? 2 : bpm < 155 ? 3 : bpm < 170 ? 4 : 5 }

    /// Court `seconds` secondes à `speed` m/s : l'horloge chaque seconde, une distance toutes les `every` secondes.
    private func go(_ run: inout LiveRun, seconds: Int, speed: Double, hr: Double? = nil, every: Int = 1) -> [LiveRun.Event] {
        var events: [LiveRun.Event] = []
        let start = run.last
        for i in 1...seconds {
            events += run.tick(start.time + Double(i))
            if i % every == 0 {
                events += run.update(LiveRunSample(time: start.time + Double(i), distance: start.distance + speed * Double(i),
                                                   heartRate: hr), zone: zone)
            }
        }
        return events
    }

    func testStepsOfAPlannedRun() throws {
        let run = RunWorkout(location: nil,
                             warmup: RunStep(purpose: nil, goal: StepGoal(type: "time", value: 15, unit: "min"),
                                             alert: StepAlert(type: "hrZone", zone: 2)),
                             blocks: [RunBlock(iterations: 2, steps: [
                                RunStep(purpose: "work", goal: StepGoal(type: "distance", value: 0.4, unit: "km"),
                                        alert: StepAlert(type: "pace", min: "4:00", max: "5:00")),
                                RunStep(purpose: "recovery", goal: StepGoal(type: "time", value: 90, unit: "s"))])],
                             cooldown: RunStep(goal: StepGoal(type: "open")))
        let steps = try LiveRunStep.steps(of: run)
        XCTAssertEqual(steps.map(\.kind), [.warmup, .work, .recovery, .work, .recovery, .cooldown])
        XCTAssertEqual(steps[0].goal, .seconds(900))
        XCTAssertEqual(steps[0].target, .zone(2))
        XCTAssertEqual(steps[3].goal, .meters(400))
        XCTAssertEqual(steps[3].repetition, 2)
        XCTAssertEqual(steps[4].goal, .seconds(90))
        XCTAssertEqual(steps[5].goal, .open)
        guard case .speed(let slow, let fast) = steps[1].target else { return XCTFail("allure attendue") }
        XCTAssertEqual(slow, 1000.0 / 300, accuracy: 0.001)
        XCTAssertEqual(fast, 1000.0 / 240, accuracy: 0.001)
        XCTAssertThrowsError(try LiveRunStep.steps(of: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
            RunStep(goal: StepGoal(type: "time"))])])))
    }

    func testTimeThenDistanceSteps() {
        var run = LiveRun(steps: [LiveRunStep(kind: .warmup, goal: .seconds(60)), LiveRunStep(kind: .work, goal: .meters(400))])
        XCTAssertEqual(go(&run, seconds: 60, speed: 3), [.step(1)])
        XCTAssertEqual(run.stepMeters, 0, accuracy: 0.001)
        XCTAssertEqual(go(&run, seconds: 50, speed: 4), [])
        XCTAssertEqual(run.remaining, .meters(200))
        XCTAssertEqual(go(&run, seconds: 50, speed: 4), [.finished])
        XCTAssertTrue(run.finished)
        XCTAssertNil(run.step)
        XCTAssertEqual(go(&run, seconds: 5, speed: 4), [], "plus rien après la fin")
        XCTAssertEqual(run.last.distance, 600, accuracy: 0.001, "mais la distance continue")
    }

    /// Mesures rares (écran éteint) : les étapes passées s'enchaînent, chacune à sa vraie limite.
    func testLateSampleCrossesSeveralSteps() {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(30)), LiveRunStep(kind: .recovery, goal: .seconds(30)),
                                  LiveRunStep(kind: .work, goal: .meters(1000))])
        XCTAssertEqual(run.update(LiveRunSample(time: 100, distance: 300), zone: zone), [.step(1), .step(2)])
        XCTAssertEqual(run.stepSeconds, 40, accuracy: 0.001)
        XCTAssertEqual(run.stepMeters, 120, accuracy: 0.001)
    }

    func testSmoothedSpeed() {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .open)])
        _ = go(&run, seconds: 5, speed: 3)
        XCTAssertNil(run.speed, "trop tôt pour être fiable")
        _ = go(&run, seconds: 30, speed: 3)
        XCTAssertEqual(run.speed ?? 0, 3, accuracy: 0.01)
        // Un saut du GPS d'une seconde ne fait pas bondir l'allure.
        _ = go(&run, seconds: 1, speed: 10)
        XCTAssertLessThan(run.speed ?? 9, 3.5)
        _ = go(&run, seconds: 30, speed: 0)
        XCTAssertEqual(run.speed, 0, "à l'arrêt")
    }

    func testPaceAlerts() {
        let step = LiveRunStep(kind: .work, goal: .open, target: .speed(slow: 3, fast: 3.5))
        var run = LiveRun(steps: [step])
        XCTAssertEqual(go(&run, seconds: 20, speed: 4), [], "mise en route")
        XCTAssertEqual(go(&run, seconds: 10, speed: 4), [.tooFast])
        XCTAssertEqual(go(&run, seconds: 35, speed: 4), [], "pas d'alerte à chaque seconde")
        XCTAssertEqual(go(&run, seconds: 10, speed: 4), [.tooFast], "rappel après la pause")
        var slow = LiveRun(steps: [step])
        XCTAssertEqual(go(&slow, seconds: 30, speed: 2), [.tooSlow])
    }

    /// Un feu rouge n'est pas une allure trop lente, ni pendant l'arrêt ni à la reprise.
    func testStopAndRestartAreSilent() {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .open, target: .speed(slow: 3, fast: 3.5))])
        XCTAssertEqual(go(&run, seconds: 40, speed: 3.2), [])
        XCTAssertEqual(go(&run, seconds: 60, speed: 0), [])
        XCTAssertTrue(run.stopped)
        XCTAssertEqual(run.speed, 0)
        XCTAssertEqual(go(&run, seconds: 60, speed: 3.2), [])
        XCTAssertFalse(run.stopped)
        XCTAssertEqual(run.speed ?? 0, 3.2, accuracy: 0.01)
    }

    func testGPSJumpIsNotTooFast() {
        for jump in [7.0, 15, 30] {
            var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .open, target: .speed(slow: 3, fast: 3.5))])
            _ = go(&run, seconds: 60, speed: 3.25)
            XCTAssertEqual(run.update(LiveRunSample(time: 61, distance: 60 * 3.25 + 3.25 + jump), zone: zone), [])
            XCTAssertEqual(go(&run, seconds: 60, speed: 3.25), [], "saut de \(jump) m")
            XCTAssertEqual(run.last.distance, 121 * 3.25 + jump, accuracy: 0.01, "la distance totale n'est pas touchée")
        }
    }

    /// Distances rares : allure stable, étapes en temps finies à l'heure, mètres rendus à la bonne étape.
    func testSparseDistances() {
        for every in [3, 7, 10] {
            var run = LiveRun(steps: [LiveRunStep(kind: .recovery, goal: .seconds(65)), LiveRunStep(kind: .work, goal: .meters(400))])
            XCTAssertEqual(go(&run, seconds: 64, speed: 3.25, every: every), [])
            XCTAssertEqual(run.tick(65), [.step(1)], "à l'heure, même sans distance")
            XCTAssertEqual(run.update(LiveRunSample(time: 70, distance: 70 * 3.25), zone: zone), [])
            XCTAssertEqual(run.stepMeters, 5 * 3.25, accuracy: 0.01)
            _ = go(&run, seconds: 40, speed: 3.25, every: every)
            XCTAssertEqual(run.speed ?? 0, 3.25, accuracy: 0.01)
        }
    }

    func testLongGapStartsTheSpeedAgain() {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .open, target: .speed(slow: 3, fast: 3.5))])
        _ = go(&run, seconds: 40, speed: 3.25)
        XCTAssertEqual(run.update(LiveRunSample(time: 340, distance: 140), zone: zone), [])
        XCTAssertNil(run.speed)
        XCTAssertEqual(go(&run, seconds: 60, speed: 3.25), [])
    }

    func testZoneAlertsWaitForTheHeart() {
        var run = LiveRun(steps: [LiveRunStep(kind: .warmup, goal: .open, target: .zone(2))])
        XCTAssertEqual(go(&run, seconds: 59, speed: 3, hr: 100), [], "le pouls monte lentement")
        XCTAssertEqual(go(&run, seconds: 5, speed: 3, hr: 130), [])
        XCTAssertEqual(go(&run, seconds: 14, speed: 3, hr: 160), [])
        XCTAssertEqual(go(&run, seconds: 3, speed: 3, hr: 160), [.tooHigh])
        XCTAssertEqual(go(&run, seconds: 60, speed: 3), [], "pouls perdu : aucune alerte")
        XCTAssertEqual(go(&run, seconds: 10, speed: 3, hr: 160), [], "retrouvé : le délai repart de zéro")
        XCTAssertEqual(go(&run, seconds: 10, speed: 3, hr: 160), [.tooHigh])
    }

    func testLateOrLowerMeasuresNeverGoBack() {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .meters(500))])
        _ = go(&run, seconds: 50, speed: 4)
        XCTAssertEqual(run.update(LiveRunSample(time: 40, distance: 160), zone: zone), [])
        XCTAssertEqual(run.last.time, 50)
        _ = run.update(LiveRunSample(time: 51, distance: 190), zone: zone)
        XCTAssertEqual(run.stepMeters, 200, accuracy: 0.001)
    }

    func testSkipAndResumeFromDisk() throws {
        var run = LiveRun(steps: [LiveRunStep(kind: .warmup, goal: .open), LiveRunStep(kind: .work, goal: .seconds(10))])
        _ = go(&run, seconds: 20, speed: 3)
        XCTAssertEqual(run.skip(at: 25), [.step(1)], "à l'instant de l'appui")
        XCTAssertEqual(run.stepSeconds, 0)
        XCTAssertEqual(run.update(LiveRunSample(time: 26, distance: 78), zone: zone), [])
        XCTAssertEqual(run.stepMeters, 3, accuracy: 0.001)
        var copy = try JSONDecoder().decode(LiveRun.self, from: JSONEncoder().encode(run))
        XCTAssertEqual(copy, run)
        XCTAssertEqual(go(&copy, seconds: 10, speed: 3), [.finished])
        XCTAssertEqual(copy.skip(at: 40), [])
        XCTAssertTrue(LiveRun(steps: []).finished)
    }
}
