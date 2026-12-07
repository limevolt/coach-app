// HeartRateZonesTests.swift — #172 : temps par zone de fréquence cardiaque. Une règle = un test.
// Données fictives : FC max 200, donc zone 3 et plus ≥ 140 bpm et zone 5 ≥ 180 bpm.

import XCTest
@testable import Coach

final class HeartRateZonesTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_900_000_000)
    private let zones = HeartRateZones(maxHR: 200)

    /// Une mesure toutes les `every` secondes, avec les FC données.
    private func samples(_ bpms: [Double], every: Double = 10) -> [HeartRateSample] {
        bpms.enumerated().map { HeartRateSample(date: start.addingTimeInterval(Double($0.offset) * every), bpm: $0.element) }
    }

    func testFCMaxEstimeeEstLaPlusHauteValeurPlausible() {
        XCTAssertEqual(HeartRateZones.estimated(fromWorkoutMaxima: [172, 188, 185])?.maxHR, 188)
    }

    func testFCMaxIgnoreLesErreursDeCapteur() {
        XCTAssertEqual(HeartRateZones.estimated(fromWorkoutMaxima: [176, 245, 90])?.maxHR, 176)
    }

    func testSansFCMaxPlausiblePasDeZones() {
        XCTAssertNil(HeartRateZones.estimated(fromWorkoutMaxima: []))
        XCTAssertNil(HeartRateZones.estimated(fromWorkoutMaxima: [120, 240]))
    }

    func testChaqueMesureValentJusquALaSuivante() {
        // 130 (sous la zone 3), 150 (zone 3), 185 (zone 5), puis fin 10 s après la dernière mesure.
        let s = samples([130, 150, 185])
        let t = zones.time(in: s, end: start.addingTimeInterval(30))
        XCTAssertEqual(t.intenseSec, 20, accuracy: 0.001)
        XCTAssertEqual(t.hardSec, 10, accuracy: 0.001)
    }

    func testLesSeuilsSontInclus() {
        let t = zones.time(in: samples([140, 180]), end: start.addingTimeInterval(20))
        XCTAssertEqual(t.intenseSec, 20, accuracy: 0.001)
        XCTAssertEqual(t.hardSec, 10, accuracy: 0.001)
    }

    func testUnTrouLongNeCompteQueSoixanteSecondes() {
        let s = [HeartRateSample(date: start, bpm: 160),
                 HeartRateSample(date: start.addingTimeInterval(600), bpm: 120)]
        let t = zones.time(in: s, end: start.addingTimeInterval(610))
        XCTAssertEqual(t.intenseSec, 60, accuracy: 0.001)
    }

    func testOrdreDesMesuresSansImportance() {
        let s = samples([130, 150, 185])
        let end = start.addingTimeInterval(30)
        XCTAssertEqual(zones.time(in: s.reversed(), end: end), zones.time(in: s, end: end))
    }

    func testSeanceDureAPartirDeDeuxMinutesEnZoneCinq() {
        XCTAssertFalse(ZoneTime(intenseSec: 600, hardSec: 119).isHard)
        XCTAssertTrue(ZoneTime(intenseSec: 600, hardSec: 120).isHard)
    }

    func testKmIntensesProportionnelsAuTempsEnZone() {
        let t = ZoneTime(intenseSec: 900, hardSec: 0)
        XCTAssertEqual(t.intenseKm(distanceKm: 10, durationSec: 3600), 2.5, accuracy: 0.001)
    }

    func testKmIntensesSansDistanceOuDureeValentZero() {
        let t = ZoneTime(intenseSec: 900, hardSec: 0)
        XCTAssertEqual(t.intenseKm(distanceKm: nil, durationSec: 3600), 0)
        XCTAssertEqual(t.intenseKm(distanceKm: 10, durationSec: 0), 0)
    }

    func testKmIntensesNeDepassentPasLaDistance() {
        let t = ZoneTime(intenseSec: 4000, hardSec: 0)
        XCTAssertEqual(t.intenseKm(distanceKm: 10, durationSec: 3600), 10, accuracy: 0.001)
    }
}
