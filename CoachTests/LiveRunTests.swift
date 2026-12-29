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
        XCTAssertEqual(steps.map(\.kind), [.warmup, .ready, .work, .recovery, .work, .recovery, .cooldown])
        XCTAssertEqual(steps[0].goal, .seconds(900))
        XCTAssertEqual(steps[0].target, .zone(2))
        XCTAssertEqual(steps[4].goal, .meters(400))
        XCTAssertEqual(steps[4].repetition, 2)
        XCTAssertEqual(steps[5].goal, .seconds(90))
        XCTAssertEqual(steps[6].goal, .open)
        guard case .speed(let slow, let fast) = steps[2].target else { return XCTFail("allure attendue") }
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
        _ = go(&run, seconds: 1, speed: 30)
        _ = go(&run, seconds: 9, speed: 3)
        XCTAssertEqual(run.speed ?? 9, 3, accuracy: 0.01)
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

    /// Une distance toutes les `every` secondes (décalées de `phase`), à 3,25 m/s sauf pendant l'arrêt ou au saut du GPS.
    private func bumpy(every: Int, phase: Int = 0, stop: Range<Int> = 0..<0, jumpAt: Int = 0, jump: Double = 0)
        -> (run: LiveRun, events: [LiveRun.Event]) {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .open, target: .speed(slow: 3, fast: 3.5))])
        var events: [LiveRun.Event] = [], meters = 0.0
        for t in 1...160 {
            meters += (stop.contains(t) ? 0 : 3.25) + (t == jumpAt ? jump : 0)
            events += run.tick(Double(t))
            if (t + phase) % every == 0 { events += run.update(LiveRunSample(time: Double(t), distance: meters), zone: zone) }
        }
        return (run, events)
    }

    func testGPSJumpIsNotTooFast() {
        for every in [1, 3, 5, 7, 10] {
            for jump in [7.0, 15, 30, 80] {
                for phase in 0..<every {
                    let r = bumpy(every: every, phase: phase, jumpAt: 61, jump: jump)
                    XCTAssertEqual(r.events, [], "saut de \(jump) m, une distance toutes les \(every) s")
                    XCTAssertGreaterThan(r.run.last.distance, 150 * 3.25 + jump, "la distance totale n'est pas touchée")
                }
            }
        }
    }

    /// Lacet refait, passage piéton : l'arrêt bref ne donne pas « trop lent » une fois reparti.
    func testShortStopsAreSilent() {
        for every in [1, 3, 5, 10] {
            for seconds in 3...20 {
                for phase in 0..<every {
                    let r = bumpy(every: every, phase: phase, stop: 61..<(61 + seconds))
                    XCTAssertEqual(r.events, [], "arrêt de \(seconds) s, une distance toutes les \(every) s, décalage \(phase)")
                }
            }
        }
    }

    /// Après un feu rouge, le pouls redescendu a le temps de remonter.
    func testHeartWaitsAfterAStop() {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .open, target: .zone(2))])
        XCTAssertEqual(go(&run, seconds: 120, speed: 3, hr: 130), [])
        XCTAssertEqual(go(&run, seconds: 90, speed: 0, hr: 110), [], "à l'arrêt")
        XCTAssertEqual(go(&run, seconds: 45, speed: 3, hr: 110), [], "reprise")
        XCTAssertEqual(go(&run, seconds: 60, speed: 3, hr: 130), [])
        XCTAssertEqual(go(&run, seconds: 20, speed: 3, hr: 160), [.tooHigh], "ensuite, l'alerte revient")
    }

    /// Le pouls chaque seconde et la distance toutes les 10 s, ou deux distances au même instant : l'allure reste juste.
    func testHeartAndDistanceComeSeparately() {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .open, target: .zone(2))])
        var events: [LiveRun.Event] = []
        for t in 1...120 {
            events += run.heart(t < 90 ? 130 : 160, at: Double(t), zone: zone)
            if t % 10 == 0 {
                events += run.update(LiveRunSample(time: Double(t), distance: 3.25 * Double(t - 1)), zone: zone)
                events += run.update(LiveRunSample(time: Double(t), distance: 3.25 * Double(t)), zone: zone)
            }
        }
        XCTAssertEqual(run.speed ?? 0, 3.25, accuracy: 0.1)
        XCTAssertFalse(run.stopped)
        XCTAssertEqual(events, [.tooHigh])
    }

    func testNoDistanceMeansNoSpeed() {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .open)])
        _ = go(&run, seconds: 40, speed: 3.25)
        for t in 41...75 { _ = run.tick(Double(t)) }
        XCTAssertNil(run.speed, "GPS perdu : pas d'allure figée")
    }

    func testRealSprintKeepsItsSpeed() {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .meters(400))])
        _ = go(&run, seconds: 20, speed: 8.3)
        XCTAssertEqual(run.speed ?? 0, 8.3, accuracy: 0.01)
        XCTAssertFalse(run.stopped)
    }

    func testSkipIgnoresADoublePress() {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(30)), LiveRunStep(kind: .recovery, goal: .seconds(30)),
                                  LiveRunStep(kind: .work, goal: .seconds(30))])
        XCTAssertEqual(run.tick(30), [.step(1)])
        XCTAssertEqual(run.skip(at: 30.4), [], "l'étape vient de finir")
        XCTAssertEqual(run.skip(at: 33), [.step(2)])
        XCTAssertEqual(run.skip(at: 33.5), [], "double appui")
        XCTAssertEqual(run.index, 2)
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

    // Pouls trop bas : dit après deux minutes ; en facile, une seule vibration ; jamais au retour au calme.
    func testLowHeartRateIsToldAfterTwoMinutes() {
        var easy = LiveRun(steps: [LiveRunStep(kind: .work, goal: .open, target: .zone(2))])
        XCTAssertEqual(go(&easy, seconds: 118, speed: 3, hr: 100), [], "le pouls monte encore")
        XCTAssertEqual(go(&easy, seconds: 300, speed: 3, hr: 100), [.tooLow], "en facile, une seule vibration")
        XCTAssertEqual(easy.warning, .tooLow, "le mot reste à l'écran")
        var warm = LiveRun(steps: [LiveRunStep(kind: .warmup, goal: .open, target: .zone(2))])
        XCTAssertEqual(go(&warm, seconds: 298, speed: 3, hr: 100), [], "l'échauffement monte en douceur")
        XCTAssertEqual(go(&warm, seconds: 60, speed: 3, hr: 100), [.tooLow])
        var stairs = LiveRun(steps: [LiveRunStep(kind: .work, goal: .open, target: .zone(3))])
        XCTAssertEqual(go(&stairs, seconds: 300, speed: 3, hr: 100), [], "descente d'escaliers ou de trail : jamais « Accélère »")
        var cool = LiveRun(steps: [LiveRunStep(kind: .cooldown, goal: .open, target: .zone(2))])
        XCTAssertEqual(go(&cool, seconds: 300, speed: 3, hr: 100), [], "au retour au calme, le pouls doit redescendre")
        var hard = LiveRun(steps: [LiveRunStep(kind: .work, goal: .open, target: .zone(4))])
        XCTAssertEqual(go(&hard, seconds: 118, speed: 3, hr: 130), [], "le pouls monte encore")
        XCTAssertEqual(go(&hard, seconds: 40, speed: 3, hr: 130), [.tooLow])
    }

    // « 3, 2, 1 » : un petit coup par chiffre, une seule fois, en temps comme en distance ; jamais dans une étape sans fin.
    func testCountdownBeforeTheNextStep() {
        var run = LiveRun(steps: [LiveRunStep(kind: .warmup, goal: .seconds(30)), LiveRunStep(kind: .work, goal: .meters(200)),
                                  LiveRunStep(kind: .cooldown, goal: .open)])
        var beats: [Int] = []
        for second in 1...120 {
            _ = go(&run, seconds: 1, speed: 4)
            _ = second
            if let beat = run.countdownBeat() { beats.append(beat) }
            XCTAssertNil(run.countdownBeat(), "jamais deux fois")
        }
        XCTAssertEqual(beats, [3, 2, 1, 3, 2, 1])
    }

    // En récupération, le pouls redescend tout seul.
    func testNoHeartAlertInRecovery() {
        var run = LiveRun(steps: [LiveRunStep(kind: .recovery, goal: .open, target: .zone(1))])
        XCTAssertEqual(go(&run, seconds: 200, speed: 2, hr: 165), [])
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

    /// Échauffement fini loin de l'escalier : l'effort attend, la course continue de compter.
    func testEffortWaitsAfterTheWarmup() throws {
        func plan(_ zone: Int?) -> RunWorkout {
            RunWorkout(warmup: RunStep(purpose: nil, goal: StepGoal(type: "time", value: 1, unit: "min"), alert: nil),
                       blocks: [RunBlock(iterations: 1, steps: [
                           RunStep(purpose: "work", goal: StepGoal(type: "time", value: 5, unit: "min"),
                                   alert: zone.map { StepAlert(type: "hrZone", zone: $0, min: nil, max: nil) })])], cooldown: nil)
        }
        XCTAssertEqual(try LiveRunStep.steps(of: plan(2)).map(\.kind), [.warmup, .work], "facile : ça s'enchaîne")
        XCTAssertEqual(try LiveRunStep.steps(of: plan(nil)).map(\.kind), [.warmup, .ready, .work])

        var run = LiveRun(steps: try LiveRunStep.steps(of: plan(4)))
        _ = run.tick(60)
        XCTAssertEqual(run.step?.kind, .ready)
        _ = run.tick(400)
        XCTAssertEqual(run.step?.kind, .ready, "attend aussi longtemps qu'il faut")
        XCTAssertEqual(run.time, 400, "le temps continue")
        _ = run.skip(at: 400)
        XCTAssertEqual(run.step?.kind, .work)
        XCTAssertEqual(run.stepSeconds, 0, accuracy: 0.01, "l'effort part de zéro")
    }
}
