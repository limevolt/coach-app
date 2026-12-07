// HeartRateZonesTests.swift — #172 : temps par zone de fréquence cardiaque. Une règle = un test.
// Données fictives : FC max 200, donc zone 3 et plus ≥ 160 bpm et zone 5 ≥ 180 bpm.

import XCTest
@testable import Coach

final class HeartRateZonesTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_900_000_000)
    private let zones = HeartRateZones(maxHR: 200)

    /// Une mesure toutes les `every` secondes, avec les FC données.
    private func samples(_ bpms: [Double], every: Double = 10) -> [HeartRateSample] {
        bpms.enumerated().map { HeartRateSample(date: start.addingTimeInterval(Double($0.offset) * every), bpm: $0.element) }
    }

    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    // MARK: FC max

    func testFCMaxEstLaDeuxiemePlusHauteValeurPlausible() {
        XCTAssertEqual(HeartRateZones.estimated(fromWorkoutMaxima: [172, 188, 185])?.maxHR, 185)
    }

    func testUnPicIsoleNeFixePasLaFCMax() {
        XCTAssertEqual(HeartRateZones.estimated(fromWorkoutMaxima: [184, 185, 212])?.maxHR, 185)
    }

    func testFCMaxIgnoreLesErreursDeCapteur() {
        XCTAssertEqual(HeartRateZones.estimated(fromWorkoutMaxima: [176, 245, 90, 170])?.maxHR, 170)
    }

    func testBornesPlausiblesIncluses() {
        XCTAssertEqual(HeartRateZones.estimated(fromWorkoutMaxima: [130, 130])?.maxHR, 130)
        XCTAssertEqual(HeartRateZones.estimated(fromWorkoutMaxima: [220, 220])?.maxHR, 220)
    }

    func testMoinsDeDeuxSeancesPlausiblesPasDeZones() {
        XCTAssertNil(HeartRateZones.estimated(fromWorkoutMaxima: []))
        XCTAssertNil(HeartRateZones.estimated(fromWorkoutMaxima: [185]))
        XCTAssertNil(HeartRateZones.estimated(fromWorkoutMaxima: [120, 240, 185]))
    }

    // MARK: Temps en zone

    func testFootingFacileNestPasIntense() {
        // 75 % de la FC max pendant 30 min : aucun km intense.
        let s = samples(Array(repeating: 150, count: 180))
        let t = zones.time(in: s, from: start, to: at(1800))
        XCTAssertEqual(t.intenseSec, 0)
        XCTAssertEqual(t.intenseKm(distanceKm: 6), 0)
    }

    func testChaqueMesureVautJusquALaSuivante() {
        // 150 (facile), 165 (zone 3), 185 (zone 5), puis fin 10 s après la dernière mesure.
        let t = zones.time(in: samples([150, 165, 185]), from: start, to: at(30))
        XCTAssertEqual(t.measuredSec, 30, accuracy: 0.001)
        XCTAssertEqual(t.intenseSec, 20, accuracy: 0.001)
        XCTAssertEqual(t.hardSec, 10, accuracy: 0.001)
    }

    func testLesSeuilsSontInclus() {
        let t = zones.time(in: samples([160, 180]), from: start, to: at(20))
        XCTAssertEqual(t.intenseSec, 20, accuracy: 0.001)
        XCTAssertEqual(t.hardSec, 10, accuracy: 0.001)
    }

    func testAucuneMesureDonneZero() {
        XCTAssertEqual(zones.time(in: [], from: start, to: at(600)), .zero)
    }

    func testFCMaxNulleDonneZero() {
        XCTAssertEqual(HeartRateZones(maxHR: 0).time(in: samples([150, 185]), from: start, to: at(20)), .zero)
    }

    func testUnTrouLongNeCompteQueSoixanteSecondes() {
        let s = [HeartRateSample(date: start, bpm: 170), HeartRateSample(date: at(600), bpm: 120)]
        let t = zones.time(in: s, from: start, to: at(610))
        XCTAssertEqual(t.intenseSec, 60, accuracy: 0.001)
    }

    func testUnTrouDeSoixanteSecondesCompteEntierement() {
        let s = [HeartRateSample(date: start, bpm: 170), HeartRateSample(date: at(60), bpm: 120)]
        XCTAssertEqual(zones.time(in: s, from: start, to: at(70)).intenseSec, 60, accuracy: 0.001)
    }

    func testDeuxMesuresEspaceesNeFontPasDeuxMinutesEnZoneCinq() {
        // Une mesure par minute (économie d'énergie) : chaque mesure en zone 5 compte au plus 15 s.
        let s = samples([185, 185], every: 60)
        let t = zones.time(in: s, from: start, to: at(120))
        XCTAssertEqual(t.hardSec, 30, accuracy: 0.001)
        XCTAssertFalse(t.reachesHardZone)
    }

    func testMesureApresLaFinNeCompteRien() {
        let s = [HeartRateSample(date: at(100), bpm: 185)]
        XCTAssertEqual(zones.time(in: s, from: start, to: at(50)), .zero)
    }

    func testMesureSuivanteApresLaFinBorneeALaFin() {
        let s = [HeartRateSample(date: start, bpm: 170), HeartRateSample(date: at(100), bpm: 170)]
        let t = zones.time(in: s, from: start, to: at(50))
        XCTAssertEqual(t.measuredSec, 50, accuracy: 0.001)
        XCTAssertEqual(t.intenseSec, 50, accuracy: 0.001)
    }

    func testDoublonsDeSourcesComptesUneSeuleFois() {
        // Deux apps enregistrent la même minute à 185 : 60 s en zone 5, pas 120.
        let s = [HeartRateSample(date: start, bpm: 185, end: at(60)),
                 HeartRateSample(date: start, bpm: 185, end: at(60))]
        let t = zones.time(in: s, from: start, to: at(60))
        XCTAssertEqual(t.measuredSec, 60, accuracy: 0.001)
        XCTAssertEqual(t.hardSec, 60, accuracy: 0.001)
        XCTAssertFalse(t.reachesHardZone)
    }

    func testLaPremiereMesureLEmportePourLaZoneCinq() {
        // 150 bpm sur [0 ; 180 s], puis 185 bpm sur [10 ; 180 s] : les secondes sont déjà couvertes.
        let s = [HeartRateSample(date: start, bpm: 150, end: at(180)),
                 HeartRateSample(date: at(10), bpm: 185, end: at(180))]
        let t = zones.time(in: s, from: start, to: at(180))
        XCTAssertEqual(t.measuredSec, 180, accuracy: 0.001)
        XCTAssertEqual(t.intenseSec, 0)
        XCTAssertEqual(t.hardSec, 0)
    }

    func testMesureRegroupeeCommenceeAvantLaSeanceEstBornee() {
        // Mesure de -30 s à 300 s, séance de 0 à 600 s : 300 s comptées.
        let s = [HeartRateSample(date: at(-30), bpm: 170, end: at(300))]
        let t = zones.time(in: s, from: start, to: at(600))
        XCTAssertEqual(t.measuredSec, 300, accuracy: 0.001)
        XCTAssertEqual(t.intenseSec, 300, accuracy: 0.001)
    }

    func testMesureRegroupeeVautSaDuree() {
        // Une autre app range 30 min de course en une seule mesure (moyenne 170).
        let s = [HeartRateSample(date: start, bpm: 170, end: at(1800))]
        let t = zones.time(in: s, from: start, to: at(1800))
        XCTAssertEqual(t.measuredSec, 1800, accuracy: 0.001)
        XCTAssertEqual(t.intenseSec, 1800, accuracy: 0.001)
    }

    func testOrdreDesMesuresSansImportance() {
        let s = samples([150, 165, 185])
        XCTAssertEqual(zones.time(in: s.reversed(), from: start, to: at(30)), zones.time(in: s, from: start, to: at(30)))
    }

    // MARK: Km intenses

    func testKmIntensesProportionnelsAuTempsMesure() {
        let t = ZoneTime(measuredSec: 2400, intenseSec: 600, hardSec: 0)
        XCTAssertEqual(t.intenseKm(distanceKm: 10), 2.5, accuracy: 0.001)
    }

    func testKmIntensesSansDistanceOuMesureValentZero() {
        XCTAssertEqual(ZoneTime(measuredSec: 3600, intenseSec: 900, hardSec: 0).intenseKm(distanceKm: nil), 0)
        XCTAssertEqual(ZoneTime(measuredSec: 3600, intenseSec: 900, hardSec: 0).intenseKm(distanceKm: 0), 0)
        XCTAssertEqual(ZoneTime.zero.intenseKm(distanceKm: 10), 0)
    }

    // MARK: Séance dure

    func testZoneCinqDeuxMinutes() {
        XCTAssertFalse(ZoneTime(measuredSec: 600, intenseSec: 600, hardSec: 119).reachesHardZone)
        XCTAssertTrue(ZoneTime(measuredSec: 600, intenseSec: 600, hardSec: 120).reachesHardZone)
    }

    func testSprintsCourtsDursGraceAuTypePrevu() {
        // 10 × 15 s de sprint : la FC n'atteint pas la zone 5, mais la séance prévue est un fractionné.
        let peu = ZoneTime(measuredSec: 1800, intenseSec: 300, hardSec: 0)
        XCTAssertTrue(HeartRateZones.isHardSession(zoneTime: peu, plannedIntense: true, rpe: nil))
    }

    func testSeanceDureGraceAuRessenti() {
        XCTAssertTrue(HeartRateZones.isHardSession(zoneTime: nil, plannedIntense: false, rpe: 8))
        XCTAssertFalse(HeartRateZones.isHardSession(zoneTime: nil, plannedIntense: false, rpe: 7))
    }

    func testSeanceDureGraceALaFC() {
        let dur = ZoneTime(measuredSec: 1800, intenseSec: 900, hardSec: 300)
        XCTAssertTrue(HeartRateZones.isHardSession(zoneTime: dur, plannedIntense: false, rpe: nil))
    }

    func testSeanceFacileNestPasDure() {
        let facile = ZoneTime(measuredSec: 1800, intenseSec: 0, hardSec: 0)
        XCTAssertFalse(HeartRateZones.isHardSession(zoneTime: facile, plannedIntense: false, rpe: 4))
    }
}
