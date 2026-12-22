// RenfoBuilderTests.swift — #219 : séance de renfo en trois parties. Une règle = un test. Données fictives.

import XCTest
@testable import Coach

final class RenfoBuilderTests: XCTestCase {

    private func build(_ zone: RenfoZone = .lower, _ length: RenfoLength = .normal, week: Int = 0,
                       phase: TrainingPhase = .base, equipment: Set<Equipment> = [], spared: Set<BodyZone> = [],
                       records: [String: RenfoRecord] = [:]) -> RenfoSession {
        RenfoBuilder(zone: zone, length: length, equipment: equipment, sparedZones: spared, weekIndex: week,
                     phase: phase, records: records).build()
    }

    private func names(_ s: RenfoSession) -> [String] {
        s.warmup.map(\.name) + s.blocks.flatMap { $0.exercises.map(\.name) } + s.cooldown.map(\.name)
    }

    // MARK: Structure

    func testSeanceNormaleEnTroisParties() {
        let s = build()
        XCTAssertEqual(s.warmup.count, 5)
        XCTAssertTrue(s.warmup.allSatisfy { $0.durationSec == 40 })
        XCTAssertEqual(s.blocks.first?.kind, .force)
        XCTAssertEqual(s.blocks.first?.exercises.count, 2)
        XCTAssertNotNil(s.wod)
        XCTAssertEqual(s.cooldown.count, 4)
    }

    func testForceTroisSeriesRecup75() {
        let f = build().blocks[0]
        XCTAssertEqual(f.format, .sets)
        XCTAssertTrue(f.exercises.allSatisfy { $0.sets == 3 && $0.restSec == 75 })
    }

    func testForceDoubleProgressionSurLeCycle() {
        let reps = (0..<4).map { build(week: $0).blocks[0].exercises[0].reps }
        XCTAssertEqual(reps, [8, 10, 12, 8])
    }

    func testForceVariantePlusDureEnDeveloppement() {
        XCTAssertEqual(build(phase: .base).blocks[0].exercises[0].name, "Squat")
        XCTAssertEqual(build(phase: .development).blocks[0].exercises[0].name, "Squat bulgare")
    }

    func testCourteSansFinisherEtUnSeulExerciceDeForce() {
        let s = build(.lower, .short)
        XCTAssertEqual(s.blocks[0].exercises.count, 1)
        XCTAssertFalse(s.blocks.contains { $0.kind == .finisher })
        XCTAssertNotNil(s.wod)
    }

    func testLongueAvecFinisherEtTroisExercicesDeForce() {
        let s = build(.lower, .long)
        XCTAssertEqual(s.blocks[0].exercises.count, 3)
        XCTAssertTrue(s.blocks.contains { $0.kind == .finisher })
    }

    func testCalmeSansWod() {
        let s = build(.lower, .calm)
        XCTAssertNil(s.wod)
        XCTAssertFalse(s.blocks.contains { $0.kind == .finisher })
        XCTAssertTrue(s.blocks[0].exercises.allSatisfy { $0.sets == 2 })
    }

    func testMemeWodDansToutesLesLongueurs() {
        let keys = [RenfoLength.short, .normal, .long].map { build(.lower, $0).wod?.recordKey }
        XCTAssertEqual(Set(keys).count, 1)
    }

    // MARK: Rotation et record

    func testDeuxWodEnAlternance() {
        XCTAssertEqual(build(week: 0).wod?.recordKey, "lower-A")
        XCTAssertEqual(build(week: 1).wod?.recordKey, "lower-B")
        XCTAssertEqual(build(week: 2).wod?.recordKey, "lower-A")
    }

    func testPyramideChrono() {
        let w = build(week: 0).wod!
        XCTAssertEqual(w.format, .forTime)
        XCTAssertEqual(w.roundReps?.map { $0[0] }, [10, 8, 6, 8, 10])
        XCTAssertEqual(w.detail, "Circuit chrono · 5 tours · 10-8-6-8-10")
    }

    func testMaxDeToursEn8Min() {
        let w = build(week: 1).wod!
        XCTAssertEqual(w.format, .amrap)
        XCTAssertEqual(w.capSec, 480)
    }

    func testRepetitionsMontentApresUnRecordBattu() {
        let w = build(week: 0, records: ["lower-A": RenfoRecord(bestSec: 500, increase: 1)]).wod!
        XCTAssertEqual(w.roundReps?.map { $0[0] }, [11, 9, 7, 9, 11])
    }

    func testPremiereFoisPoseLeRecordSansMonter() {
        let r = RenfoProgress.after(nil, result: RenfoResult(sec: 540), format: .forTime)
        XCTAssertEqual(r.bestSec, 540)
        XCTAssertEqual(r.increase, 0)
    }

    func testRecordBattuPlusUneRepetition() {
        let r = RenfoProgress.after(RenfoRecord(bestSec: 540), result: RenfoResult(sec: 520), format: .forTime)
        XCTAssertEqual(r.bestSec, 520)
        XCTAssertEqual(r.increase, 1)
    }

    func testRecordPasBattuMemeCible() {
        let r = RenfoProgress.after(RenfoRecord(bestSec: 540), result: RenfoResult(sec: 560), format: .forTime)
        XCTAssertEqual(r.bestSec, 540)
        XCTAssertEqual(r.increase, 0)
    }

    func testSeanceTresDurePasDeMontee() {
        let r = RenfoProgress.after(RenfoRecord(bestSec: 540), result: RenfoResult(sec: 520, hard: true), format: .forTime)
        XCTAssertEqual(r.bestSec, 520)
        XCTAssertEqual(r.increase, 0)
    }

    func testFormeEnBaissePasDeMontee() {
        let r = RenfoProgress.after(RenfoRecord(bestSec: 540), result: RenfoResult(sec: 520), format: .forTime,
                                    blocksIncrease: true)
        XCTAssertEqual(r.increase, 0)
    }

    func testMaxDeToursRecordEnTours() {
        let r = RenfoProgress.after(RenfoRecord(bestRounds: 5), result: RenfoResult(rounds: 5.5), format: .amrap)
        XCTAssertEqual(r.bestRounds, 5.5)
        XCTAssertEqual(r.increase, 1)
    }

    func testApresTroisMonteesVarianteEtRetourALaBase() {
        let r = RenfoProgress.after(RenfoRecord(bestSec: 540, increase: 2), result: RenfoResult(sec: 500), format: .forTime)
        XCTAssertEqual(r.level, 1)
        XCTAssertEqual(r.increase, 0)
        XCTAssertNil(r.bestSec)
        let w = build(week: 0, records: ["lower-A": r]).wod!
        XCTAssertEqual(w.recordKey, "lower-A-L1")
        XCTAssertEqual(w.exercises[0].name, "Fentes sautées")
        XCTAssertEqual(w.roundReps?.map { $0[0] }, [10, 8, 6, 8, 10])
    }

    // MARK: Zones à ménager et matériel

    func testGenouMenageNiSautNiFente() {
        let all = names(build(.lower, .long, spared: [.knee])) + names(build(.lower, .long, week: 1, spared: [.knee]))
        XCTAssertFalse(all.contains { SessionBuilder.isKneeLoading($0) }, all.joined(separator: ", "))
        XCTAssertFalse(all.contains { $0.contains("bulgare") })
    }

    func testWodSansDoublonApresRemplacement() {
        let w = build(.lower, .normal, spared: [.knee]).wod!
        XCTAssertEqual(Set(w.exercises.map(\.name)).count, w.exercises.count)
    }

    func testBarreDeTractionUtilisee() {
        XCTAssertTrue(build(.upper, equipment: [.pullUpBar]).blocks[0].exercises.contains { $0.name == "Tractions" })
        XCTAssertFalse(build(.upper).blocks[0].exercises.contains { $0.name == "Tractions" })
    }

    func testFinisherSansExerciceDuWod() {
        let s = build(.lower, .long)
        let wod = Set(s.wod!.exercises.map(\.name))
        let fin = s.blocks.first { $0.kind == .finisher }!
        XCTAssertTrue(fin.exercises.allSatisfy { !wod.contains($0.name) })
        XCTAssertEqual(fin.capSec, 240)
    }

    // MARK: Longueur dans la semaine et forme du jour

    func testLongueurDansLaSemaine() {
        XCTAssertEqual(RenfoLength.planned(index: 0, count: 1, lighterWeek: false, hardSameDay: false), .normal)
        XCTAssertEqual((0..<2).map { RenfoLength.planned(index: $0, count: 2, lighterWeek: false, hardSameDay: false) },
                       [.normal, .long])
        XCTAssertEqual((0..<3).map { RenfoLength.planned(index: $0, count: 3, lighterWeek: false, hardSameDay: false) },
                       [.short, .normal, .long])
    }

    func testSemaineAllegeeJamaisDeLongue() {
        XCTAssertEqual(RenfoLength.planned(index: 1, count: 2, lighterWeek: true, hardSameDay: false), .normal)
    }

    func testAutreSeanceDureLeMemeJourCourte() {
        XCTAssertEqual(RenfoLength.planned(index: 1, count: 2, lighterWeek: false, hardSameDay: true), .short)
    }

    func testFormeDuJour() {
        XCTAssertEqual(RenfoLength.normal.adjusted(for: .fresh), .long)
        XCTAssertEqual(RenfoLength.short.adjusted(for: .fresh), .normal)
        XCTAssertEqual(RenfoLength.long.adjusted(for: .fresh), .long)
        XCTAssertEqual(RenfoLength.normal.adjusted(for: .low), .short)
        XCTAssertEqual(RenfoLength.long.adjusted(for: .low), .normal)
        XCTAssertEqual(RenfoLength.long.adjusted(for: .veryLow), .calm)
        XCTAssertEqual(RenfoLength.normal.adjusted(for: .normal), .normal)
        XCTAssertEqual(RenfoLength.normal.adjusted(for: .unknown), .normal)
    }

    // MARK: Durée estimée

    func testDureesParLongueur() {
        for (zone, week) in [(RenfoZone.lower, 0), (.lower, 1), (.upper, 0), (.full, 1), (.core, 0)] {
            let short = RenfoDuration.minutes(build(zone, .short, week: week))
            let normal = RenfoDuration.minutes(build(zone, .normal, week: week))
            let long = RenfoDuration.minutes(build(zone, .long, week: week))
            XCTAssertTrue(short < normal && normal <= long, "\(zone) \(week) : \(short) / \(normal) / \(long)")
            XCTAssertLessThanOrEqual(short, 25, "\(zone) \(week) courte")
            XCTAssertLessThanOrEqual(normal, 35, "\(zone) \(week) normale")
            XCTAssertLessThanOrEqual(long, 47, "\(zone) \(week) longue")
            XCTAssertGreaterThanOrEqual(long, 30, "\(zone) \(week) longue")
        }
    }

    func testFourchetteDixPourcent() {
        let s = build()
        let r = RenfoDuration.range(s)
        let m = Double(RenfoDuration.estimate(s)) / 60
        XCTAssertEqual(Double(r.lowerBound), (m * 0.9).rounded())
        XCTAssertEqual(Double(r.upperBound), (m * 1.1).rounded())
    }

    func testEstimationPyramide() {
        let b = RenfoBlock(kind: .wod, format: .forTime, detail: "", exercises: [RenfoBuilder.ex("Squat"), RenfoBuilder.ex("Burpees")],
                           roundReps: [[10, 10]], capSec: nil, recordKey: nil, increase: nil)
        // 10 × 3 s + 10 s, puis 10 × 5 s + 10 s.
        XCTAssertEqual(RenfoDuration.block(b), 100)
    }

    // MARK: Format JSON

    func testAllerRetourJSON() throws {
        var p = PlannedSession(id: "x", date: "2030-03-04", time: nil, type: .strength, title: "Bas du corps",
                               notes: nil, run: nil, strength: nil, circuit: nil, equipment: nil, originalDate: nil,
                               replaces: nil)
        p.renfo = build()
        let back = try JSONDecoder().decode(PlannedSession.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(back.renfo, p.renfo)
    }
}
