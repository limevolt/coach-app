// LiveRunDisplayTests.swift — l'écran d'une course menée par Coach (#244) : une règle = un test. Données fictives.

import XCTest
@testable import Coach

final class LiveRunDisplayTests: XCTestCase {
    private func zone(_ bpm: Double) -> Int? { bpm < 120 ? 1 : bpm < 140 ? 2 : bpm < 155 ? 3 : bpm < 170 ? 4 : 5 }

    private func go(_ run: inout LiveRun, seconds: Int, speed: Double, hr: Double? = nil) {
        let start = run.last
        for i in 1...seconds {
            _ = run.tick(start.time + Double(i))
            _ = run.update(LiveRunSample(time: start.time + Double(i), distance: start.distance + speed * Double(i), heartRate: hr),
                           zone: zone)
        }
    }

    private func show(_ run: LiveRun, gpsLost: Bool = false) throws -> LiveRunDisplay {
        try XCTUnwrap(LiveRunDisplay(run, gpsLost: gpsLost, zone: zone))
    }

    /// 4 m/s = 4:10 /km.
    private let paced = LiveRunStep(kind: .work, goal: .seconds(120), target: .speed(slow: 3.8, fast: 4.2),
                                    repetition: 3, repetitions: 6)

    func testNoTickWithoutAReliableMeasure() throws {
        var run = LiveRun(steps: [paced])
        XCTAssertEqual(try show(run).label, "Fraction 3 sur 6")
        XCTAssertEqual(try show(run).value, "2:00")
        go(&run, seconds: 4, speed: 4)
        XCTAssertEqual(try show(run).line, .plain("–:-- /km"), "allure pas encore fiable")
        go(&run, seconds: 20, speed: 4)
        XCTAssertEqual(try show(run).line, .inside("4:10 /km"))
        XCTAssertEqual(try show(run).spokenLine, "Dans la cible, 4:10 par kilomètre")
        XCTAssertEqual(try show(run).value, "1:36")
    }

    func testOutsideShowsTheValueThenTheBannerUntilBack() throws {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(600), target: .speed(slow: 3.8, fast: 4.2))])
        go(&run, seconds: 17, speed: 5)
        XCTAssertEqual(try show(run).line, .plain("3:20 /km"), "hors cible, sans coche ni alerte")
        go(&run, seconds: 20, speed: 5)
        XCTAssertEqual(try show(run).line, .warning(up: false, "Ralentis · 3:20"))
        go(&run, seconds: 25, speed: 5)
        XCTAssertEqual(try show(run).line, .warning(up: false, "Ralentis · 3:20"), "reste affiché sans revibrer")
        go(&run, seconds: 30, speed: 4)
        XCTAssertEqual(try show(run).line, .inside("4:10 /km"))
        XCTAssertNil(run.warning)
    }

    func testTooSlowAndHeart() throws {
        var slow = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(600), target: .speed(slow: 3.8, fast: 4.2))])
        go(&slow, seconds: 40, speed: 2.5)
        XCTAssertEqual(try show(slow).line, .warning(up: true, "Accélère · 6:40"))

        var heart = LiveRun(steps: [LiveRunStep(kind: .warmup, goal: .seconds(600), target: .zone(2))])
        XCTAssertEqual(try show(heart).line, .plain("– –"))
        go(&heart, seconds: 30, speed: 3, hr: 130)
        XCTAssertEqual(try show(heart).line, .inside("Zone 2 · 130"))
        go(&heart, seconds: 60, speed: 3, hr: 156)
        XCTAssertEqual(try show(heart).line, .warning(up: false, "Ralentis · 156"))
        go(&heart, seconds: 30, speed: 3, hr: 110)
        XCTAssertEqual(try show(heart).line, .plain("Zone 1 · 110"), "en zone facile, un pouls bas n'est pas un défaut")
        XCTAssertNil(try show(heart).notice)
        go(&heart, seconds: 200, speed: 3, hr: 110)
        XCTAssertEqual(try show(heart).line, .plain("Zone 1 · 110"))
        XCTAssertEqual(try show(heart).notice, "Tu peux accélérer", "dit sans alerte")
        XCTAssertTrue(try show(heart).isByHeart)
    }

    /// « 3, 2, 1 » : le chiffre et la suite.
    func testCountdownShowsWhatComesNext() throws {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(30)), LiveRunStep(kind: .cooldown, goal: .seconds(300))])
        go(&run, seconds: 26, speed: 3)
        XCTAssertFalse(try show(run).isCounting)
        go(&run, seconds: 2, speed: 3)
        let shown = try show(run)
        XCTAssertTrue(shown.isCounting)
        XCTAssertEqual(shown.value, "2")
        XCTAssertEqual(shown.upcoming, "Retour au calme")
    }

    /// Bref ralentissement : l'allure lissée reste hors cible, le bandeau reste avec elle.
    func testShortReturnKeepsTheBannerWhileThePaceIsOutside() throws {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(600), target: .speed(slow: 3.8, fast: 4.2))])
        go(&run, seconds: 25, speed: 5)
        XCTAssertNotNil(run.warning)
        for speed in Array(repeating: 4.1, count: 6) + Array(repeating: 5.0, count: 40) {
            go(&run, seconds: 1, speed: speed)
            guard case .warning = try show(run).line else {
                XCTAssertEqual(run.aim(zone: zone), .inside, "sans bandeau seulement dans la cible (\(run.time) s)")
                continue
            }
        }
        XCTAssertNotNil(run.warning)
    }

    /// Trop haut puis trop bas : le bandeau suit au bout de 15 s, sans attendre le silence de la vibration.
    func testBannerFollowsTheOtherSideWithoutWaiting() throws {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(600), target: .zone(4))])
        go(&run, seconds: 130, speed: 3, hr: 175)
        XCTAssertEqual(try show(run).line, .warning(up: false, "Ralentis · 175"))
        go(&run, seconds: 1, speed: 3, hr: 110)
        XCTAssertEqual(try show(run).line, .plain("Zone 1 · 110"))
        go(&run, seconds: 16, speed: 3, hr: 110)
        XCTAssertEqual(try show(run).line, .warning(up: true, "Accélère · 110"))
    }

    /// Plus aucune mesure (feu rouge, capteur muet) : ni coche ni bandeau sur du passé.
    func testNothingIsClaimedOnAnOldMeasure() throws {
        for speed in [4.0, 5.0] {
            var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(600), target: .speed(slow: 3.8, fast: 4.2))])
            go(&run, seconds: 40, speed: speed)
            _ = run.tick(run.time + 13)
            XCTAssertEqual(try show(run).line, .plain("–:-- /km"))
        }
        var heart = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(600), target: .zone(2))])
        go(&heart, seconds: 80, speed: 3, hr: 150)
        _ = heart.tick(heart.time + 11)
        XCTAssertEqual(try show(heart).line, .plain("– –"))
    }

    /// Un état enregistré avant le bandeau se relit.
    func testStateWithoutTheBannerIsStillRead() throws {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(600), target: .speed(slow: 3.8, fast: 4.2))])
        go(&run, seconds: 40, speed: 5)
        let data = try JSONEncoder().encode(run)
        XCTAssertEqual(try JSONDecoder().decode(LiveRun.self, from: data), run)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(json.removeValue(forKey: "warning"))
        XCTAssertNil(try JSONDecoder().decode(LiveRun.self, from: JSONSerialization.data(withJSONObject: json)).warning)
    }

    func testWarningStopsWithTheStepAndAtAStop() throws {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(40), target: .speed(slow: 3.8, fast: 4.2)), paced])
        go(&run, seconds: 35, speed: 5)
        XCTAssertNotNil(run.warning)
        go(&run, seconds: 6, speed: 5)
        XCTAssertNil(run.warning, "nouvelle étape")
        go(&run, seconds: 40, speed: 5)
        XCTAssertNotNil(run.warning)
        go(&run, seconds: 10, speed: 0)
        XCTAssertNil(run.warning, "à l'arrêt")
        XCTAssertEqual(try show(run).line, .plain("–:-- /km"))
    }

    func testOldHeartRateIsNotShown() throws {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(600), target: .zone(2))])
        go(&run, seconds: 5, speed: 3, hr: 130)
        go(&run, seconds: 20, speed: 3)
        XCTAssertEqual(try show(run).line, .plain("– –"))
    }

    func testGPSLost() throws {
        var meters = LiveRun(steps: [LiveRunStep(kind: .work, goal: .meters(400), target: .zone(2))])
        go(&meters, seconds: 40, speed: 4, hr: 130)
        XCTAssertEqual(try show(meters).value, "240")
        XCTAssertEqual(try show(meters).unit, "m")
        XCTAssertFalse(try show(meters).isFrozen)
        XCTAssertEqual(try show(meters, gpsLost: true).line, .gpsLost, "la distance n'avance plus")
        XCTAssertTrue(try show(meters, gpsLost: true).isFrozen)
        var high = LiveRun(steps: [LiveRunStep(kind: .work, goal: .meters(4000), target: .zone(2))])
        go(&high, seconds: 80, speed: 3, hr: 150)
        XCTAssertEqual(try show(high, gpsLost: true).line, .warning(up: false, "Ralentis · 150"), "le pouls reste sûr")

        var time = LiveRun(steps: [LiveRunStep(kind: .work, goal: .seconds(600), target: .zone(2)), paced])
        go(&time, seconds: 40, speed: 4, hr: 130)
        XCTAssertEqual(try show(time, gpsLost: true).line, .inside("Zone 2 · 130"), "ni la durée ni le pouls n'ont besoin du GPS")
        XCTAssertFalse(try show(time, gpsLost: true).isFrozen)
        _ = time.skip(at: 41)
        XCTAssertEqual(try show(time, gpsLost: true).line, .gpsLost)
    }

    func testOpenStepCountsUpAndOffersNext() throws {
        var run = LiveRun(steps: [LiveRunStep(kind: .work, goal: .open), LiveRunStep(kind: .cooldown, goal: .open)])
        go(&run, seconds: 65, speed: 3)
        let first = try show(run)
        XCTAssertEqual([first.label, first.value], ["Libre", "1:05"])
        XCTAssertTrue(first.isElapsed && first.showsNext)
        XCTAssertEqual(first.line, .plain("5:33 /km"), "sans cible : l'allure, sans coche")
        _ = run.skip(at: 66)
        XCTAssertFalse(try show(run).showsNext, "dernière étape")
        _ = run.skip(at: 70)
        XCTAssertNil(LiveRunDisplay(run, zone: zone), "course finie")
    }

    func testRecoveryAnnouncesWhatComes() throws {
        let rest = LiveRunStep(kind: .recovery, goal: .seconds(90), target: nil, repetition: 3, repetitions: 6)
        let run = LiveRun(steps: [rest, paced])
        XCTAssertEqual(try show(run).label, "Récup 3 sur 6")
        XCTAssertEqual(try show(run).upcoming, "2 min à 4:11", "milieu des allures, pas des vitesses")
        XCTAssertEqual(LiveRunDisplay.summary(LiveRunStep(kind: .work, goal: .meters(1200), target: .zone(4))), "1,2 km en zone 4")
        XCTAssertEqual(LiveRunDisplay.summary(LiveRunStep(kind: .cooldown, goal: .seconds(300), target: .zone(1))), "Retour au calme")
        XCTAssertNil(try show(LiveRun(steps: [paced, rest])).upcoming, "seulement en récupération")
        XCTAssertEqual(LiveRunDisplay.label(LiveRunStep(kind: .work, goal: .seconds(60))), "Course")
    }

    func testNumbers() {
        XCTAssertEqual(LiveRunDisplay.distance(1200).0, "1,2")
        XCTAssertEqual(LiveRunDisplay.distance(995).0, "1,0")
        XCTAssertEqual(LiveRunDisplay.distance(990).0, "990")
        XCTAssertEqual(LiveRunDisplay.distance(1).0, "10", "jamais 0 avant la fin")
        XCTAssertEqual([425, 1000, 1200, 1250, 1609].map { LiveRunDisplay.exactDistance($0) },
                       ["425 m", "1 km", "1,2 km", "1,25 km", "1,61 km"])
        XCTAssertEqual(LiveRunDisplay.clock(3920), "1:05:20")
        XCTAssertEqual(LiveRunDisplay.withoutSeconds("1:24"), "1:--")
        XCTAssertEqual(LiveRunDisplay.withoutSeconds("1:05:20"), "1:05:--")
        XCTAssertEqual(LiveRunDisplay.withoutSeconds("240"), "240")
        XCTAssertEqual(LiveRunDisplay.pace(0.5), "–:--")
    }
}
