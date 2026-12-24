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

    func testForceSurUneJambeSansChargeEtPlusDureEnDeveloppement() {
        XCTAssertEqual(build(phase: .base).blocks[0].exercises[0].name, "Fentes arrière")
        XCTAssertEqual(build(phase: .base).blocks[0].exercises[0].notes, "Par jambe")
        XCTAssertEqual(build(phase: .base, equipment: [.dumbbells]).blocks[0].exercises[0].name, "Squat goblet")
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
        XCTAssertTrue(build(week: 0).wod!.recordKey!.hasPrefix("lower-A."))
        XCTAssertTrue(build(week: 1).wod!.recordKey!.hasPrefix("lower-B."))
        XCTAssertTrue(build(week: 2).wod!.recordKey!.hasPrefix("lower-A."))
    }

    func testDeuxSeancesDeLaSemaineNOntPasLeMemeWod() {
        let a = RenfoBuilder(zone: .lower, length: .normal, weekIndex: 0, sessionIndex: 0).build().wod!.recordKey!
        let b = RenfoBuilder(zone: .lower, length: .normal, weekIndex: 0, sessionIndex: 1).build().wod!.recordKey!
        XCTAssertNotEqual(a, b)
    }

    func testPyramideChrono() {
        let w = build(week: 0).wod!
        XCTAssertEqual(w.format, .forTime)
        XCTAssertEqual(w.roundReps?.map { $0[0] }, [10, 8, 6, 8, 10])
        XCTAssertEqual(w.detail, "Circuit chrono · 5 tours · 10-8-6-8-10")
    }

    func testMaxDeToursEn12Min() {
        let w = build(week: 1).wod!
        XCTAssertEqual(w.format, .amrap)
        XCTAssertEqual(w.capSec, 720)
    }

    func testRepetitionsMontentApresUneReussite() {
        let w = build(week: 0, records: ["lower-A": RenfoRecord(increase: 1)]).wod!
        XCTAssertEqual(w.roundReps?.map { $0[0] }, [11, 9, 7, 9, 11])
    }

    private func wod(_ records: [String: RenfoRecord] = [:], week: Int = 0) -> RenfoBlock {
        build(week: week, records: records).wod!
    }

    func testPremiereFoisPoseLeRecordSansMonter() {
        let r = RenfoProgress.after(nil, block: wod(), result: RenfoResult(sec: 540))
        XCTAssertEqual(r.bestSec, 540)
        XCTAssertEqual(r.increase, 0)
        XCTAssertEqual(r.key, wod().recordKey)
    }

    func testRecordBattuPlusUneRepetition() {
        let w = wod()
        let r = RenfoProgress.after(RenfoRecord(key: w.recordKey, bestSec: 540), block: w, result: RenfoResult(sec: 520))
        XCTAssertEqual(r.increase, 1)
        XCTAssertEqual(r.targetSec, 546) // 520 + 5 %
    }

    func testRecordPasBattuMemeCible() {
        let w = wod()
        let r = RenfoProgress.after(RenfoRecord(key: w.recordKey, bestSec: 540), block: w, result: RenfoResult(sec: 560))
        XCTAssertEqual(r.bestSec, 540)
        XCTAssertEqual(r.increase, 0)
    }

    func testSeanceTresDurePasDeMontee() {
        let w = wod()
        let r = RenfoProgress.after(RenfoRecord(key: w.recordKey, bestSec: 540), block: w, result: RenfoResult(sec: 520, hard: true))
        XCTAssertEqual(r.bestSec, 520)
        XCTAssertEqual(r.increase, 0)
    }

    func testFormeEnBaissePasDeMontee() {
        let w = wod()
        let r = RenfoProgress.after(RenfoRecord(key: w.recordKey, bestSec: 540), block: w, result: RenfoResult(sec: 520),
                                    blocksIncrease: true)
        XCTAssertEqual(r.increase, 0)
    }

    func testApresUneMonteeLeTempsCibleSuffit() {
        // 11-9-7-9-11 en 9:00, cible 9:05 (ancien record 8:40 + 5 %) : réussi.
        let w = wod(["lower-A": RenfoRecord(key: "autre", bestSec: 520, targetSec: 546, increase: 1)])
        let r = RenfoProgress.after(RenfoRecord(key: "autre", bestSec: 520, targetSec: 546, increase: 1), block: w,
                                    result: RenfoResult(sec: 540))
        XCTAssertEqual(r.increase, 2)
        XCTAssertEqual(r.key, w.recordKey)
        XCTAssertEqual(r.bestSec, 540)
    }

    func testMaxDeToursRecordEnTours() {
        let w = wod(week: 1)
        let r = RenfoProgress.after(RenfoRecord(key: w.recordKey, bestRounds: 5), block: w, result: RenfoResult(rounds: 5.5))
        XCTAssertEqual(r.bestRounds, 5.5)
        XCTAssertEqual(r.increase, 1)
    }

    func testMaxDeToursSansNombreDeToursIgnore() {
        let w = wod(week: 1)
        XCTAssertEqual(RenfoProgress.after(nil, block: w, result: RenfoResult()), RenfoRecord())
    }

    /// Quatre WOD réussis à la suite : 3 montées, puis la variante plus dure et un nouveau record.
    func testProgressionEnchaineeJusquALaVariante() {
        var records: [String: RenfoRecord] = [:]
        var sec = 600
        for _ in 0..<4 {
            let w = wod(records)
            records["lower-A"] = RenfoProgress.after(records["lower-A"], block: w, result: RenfoResult(sec: sec))
            sec -= 10
        }
        XCTAssertEqual(records["lower-A"]?.level, 1)
        XCTAssertEqual(records["lower-A"]?.increase, 0)
        let w = wod(records)
        XCTAssertTrue(w.recordKey!.hasPrefix("lower-A.L1.+0|"))
        XCTAssertEqual(w.exercises.map(\.name), ["Squat sauté", "Fentes alternées", "Mountain climbers croisés"])
        XCTAssertEqual(w.roundReps?.map { $0[0] }, [10, 8, 6, 8, 10])
    }

    func testAuPlusUnExerciceExplosifEtSansDoublonAChaqueNiveau() {
        for zone in [RenfoZone.lower, .upper, .full, .core] {
            for week in 0..<2 {
                for level in 0..<6 {
                    let w = RenfoBuilder(zone: zone, length: .normal, weekIndex: week,
                                         records: ["\(zone.rawValue)-\(week == 0 ? "A" : "B")": RenfoRecord(level: level)]).build().wod!
                    let names = w.exercises.map(\.name)
                    XCTAssertEqual(Set(names).count, names.count, "\(zone) \(week) \(level) : \(names)")
                    XCTAssertLessThanOrEqual(names.filter(RenfoBuilder.isExplosive).count, 1, "\(zone) \(week) \(level) : \(names)")
                }
            }
        }
    }

    func testSocleCoureurSansSaut() {
        for week in 0..<2 {
            XCTAssertFalse(build(.core, .long, week: week).wod!.exercises.contains { RenfoBuilder.isExplosive($0.name) })
        }
    }

    // MARK: Zones à ménager et matériel

    func testGenouMenageNiSautNiFente() {
        let all = names(build(.lower, .long, spared: [.knee])) + names(build(.lower, .long, week: 1, spared: [.knee]))
        XCTAssertFalse(all.contains { SessionBuilder.isKneeLoading($0) }, all.joined(separator: ", "))
        XCTAssertFalse(all.contains { $0.contains("bulgare") })
    }

    func testMolletOuChevilleMenagesAucunSaut() {
        for zone in [BodyZone.calf, .ankle, .shin, .foot] {
            let all = names(build(.lower, .long, spared: [zone])) + names(build(.full, .long, week: 1, spared: [zone]))
            XCTAssertFalse(all.contains { RenfoBuilder.isExplosive($0) || $0.contains("Jumping") }, "\(zone) : \(all)")
        }
    }

    func testDosMenagePasDeSouleveDeTerreNiSuperman() {
        let all = names(build(.core, .long, spared: [.back])) + names(build(.full, .long, spared: [.back]))
        XCTAssertFalse(all.contains { $0.contains("Soulevé de terre") || $0 == "Superman" }, all.joined(separator: ", "))
    }

    func testPoignetMenageAucunAppuiSurLesMains() {
        let all = names(build(.upper, .long, spared: [.wrist])) + names(build(.upper, .long, week: 1, spared: [.wrist]))
        XCTAssertFalse(all.contains { $0.contains("Pompes") || $0.contains("Burpees") || $0 == "Cobra" }, all.joined(separator: ", "))
    }

    func testWodSansDoublonApresRemplacement() {
        for week in 0..<2 {
            let w = build(.lower, .normal, week: week, spared: [.knee]).wod!
            XCTAssertEqual(Set(w.exercises.map(\.name)).count, w.exercises.count)
        }
    }

    func testBarreDeTractionUtilisee() {
        XCTAssertTrue(build(.upper, equipment: [.pullUpBar]).blocks[0].exercises.contains { $0.name == "Tractions" })
        XCTAssertFalse(build(.upper).blocks[0].exercises.contains { $0.name == "Tractions" })
    }

    func testFinisherSansExerciceDuWod() {
        for spared in [Set<BodyZone>(), [.knee]] {
            for week in 0..<2 {
                let s = build(.lower, .long, week: week, spared: spared)
                let wod = Set(s.wod!.exercises.map(\.name))
                guard let fin = s.blocks.first(where: { $0.kind == .finisher }) else { continue }
                XCTAssertTrue(fin.exercises.allSatisfy { !wod.contains($0.name) }, "\(spared) \(week)")
                XCTAssertEqual(fin.capSec, 360)
            }
        }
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

    func testFormeDuJourRespecteLePlafondDeLaSemaine() {
        XCTAssertEqual(RenfoLength.normal.adjusted(for: .fresh, lighterWeek: true), .normal)
        XCTAssertEqual(RenfoLength.short.adjusted(for: .fresh, hardSameDay: true), .short)
        XCTAssertEqual(RenfoLength.short.adjusted(for: .veryLow, hardSameDay: true), .calm)
    }

    // MARK: Durée estimée

    func testDureesParLongueur() {
        for zone in [RenfoZone.lower, .upper, .full, .core] {
            for week in 0..<4 {
                for equipment in [Set<Equipment>(), [.dumbbells]] {
                    for goals in [Set<StrengthGoal>([.supportRunning]), [.strength], [.muscle]] {
                        func m(_ l: RenfoLength) -> Int {
                            RenfoDuration.minutes(RenfoBuilder(zone: zone, length: l, equipment: equipment, goals: goals,
                                                               weekIndex: week).build())
                        }
                        let c = "\(zone) \(week) \(equipment) \(goals)"
                        XCTAssertTrue((18...27).contains(m(.short)), "\(c) courte \(m(.short))")
                        XCTAssertTrue((27...35).contains(m(.normal)), "\(c) normale \(m(.normal))")
                        XCTAssertTrue((37...45).contains(m(.long)), "\(c) longue \(m(.long))")
                        XCTAssertLessThanOrEqual(m(.calm), 20, "\(c) calme")
                    }
                }
            }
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

    func testImportTolerant() throws {
        let json = """
        { "length": "inconnue", "warmup": [ { "name": "Montées de genoux", "durationSec": 40 }, { "name": "sans durée" } ],
          "blocks": [ { "kind": "emom", "format": "emom", "exercises": [] },
                      { "kind": "force", "format": "sets", "exercises": [ { "name": "Squat", "sets": 3, "reps": 10 } ] } ],
          "cooldown": [] }
        """
        let r = try JSONDecoder().decode(RenfoSession.self, from: Data(json.utf8))
        XCTAssertEqual(r.length, .normal)
        XCTAssertEqual(r.warmup.count, 1)
        XCTAssertEqual(r.blocks.map(\.kind), [.force])
        XCTAssertEqual(r.blocks[0].detail, "")
    }
}

// MARK: Matériel de la maison (#225)

final class RenfoEquipmentTests: XCTestCase {
    private func names(_ zone: RenfoZone, _ equipment: Set<Equipment>, week: Int = 0, length: RenfoLength = .long) -> [String] {
        let s = RenfoBuilder(zone: zone, length: length, equipment: equipment, weekIndex: week).build()
        return s.blocks.flatMap { $0.exercises.map(\.name) }
    }

    func testElastiquesUtilises() {
        XCTAssertTrue(names(.upper, [.bands]).contains("Rowing élastique"))
        XCTAssertTrue(names(.upper, [.bands]).contains("Tirage vers le visage à l'élastique"))
        XCTAssertTrue(names(.lower, [.bands]).contains("Pont fessier avec élastique"))
        XCTAssertTrue(names(.core, [.bands]).contains("Pallof press à l'élastique"))
        XCTAssertFalse(names(.upper, []).contains { $0.contains("élastique") })
    }

    func testBarreDeTractionUtilisee() {
        XCTAssertTrue(names(.upper, [.pullUpBar]).contains("Tractions"))
        XCTAssertTrue(names(.upper, [.pullUpBar]).contains("Relevés de genoux suspendu"))
    }

    func testKettlebellMedecineBallEtCorde() {
        XCTAssertTrue(names(.lower, [.kettlebell], week: 1).contains("Kettlebell swing"))
        XCTAssertTrue(names(.full, [.medicineBall], week: 1).contains("Wall ball"))
        XCTAssertTrue(names(.full, [.jumpRope], week: 1).contains("Corde à sauter"))
        // WOD du bas sans exercice explosif (swing) : la corde entre dans le Finisher.
        XCTAssertTrue(names(.lower, [.jumpRope, .kettlebell], week: 1).contains("Corde à sauter"))
    }

    /// Au plus un exercice explosif par WOD (corde à sauter comprise), même avec tout le matériel coché.
    func testUnSeulExplosifParWodAvecToutLeMateriel() {
        let all: Set<Equipment> = [.bands, .pullUpBar, .kettlebell, .dumbbells, .jumpRope, .medicineBall]
        for zone in [RenfoZone.lower, .upper, .full, .core] {
            for week in 0..<4 {
                let wod = RenfoBuilder(zone: zone, length: .long, equipment: all, weekIndex: week).build().wod!
                let explosive = wod.exercises.filter { RenfoBuilder.isExplosive($0.name) }
                XCTAssertLessThanOrEqual(explosive.count, 1, "\(zone) semaine \(week) : \(explosive.map(\.name))")
            }
        }
        // Médecine-ball et corde cochés : le wall ball passe en premier, la corde ne s'ajoute pas au WOD.
        let full = RenfoBuilder(zone: .full, length: .normal, equipment: [.medicineBall, .jumpRope], weekIndex: 1).build()
        XCTAssertEqual(full.wod!.exercises.map(\.name), ["Wall ball", "Pompes", "Fentes alternées", "Mountain climbers"])
    }

    /// Un WOD dont le contenu change avec le matériel a son propre record (maison et salle ne se mélangent pas).
    func testRecordAPartQuandLeMaterielChangeLeWod() {
        func id(_ zone: RenfoZone, _ e: Set<Equipment>) -> String {
            let key = RenfoBuilder(zone: zone, length: .normal, equipment: e, weekIndex: 1).build().wod!.recordKey!
            return String(key.prefix { $0 != "." })
        }
        XCTAssertEqual(id(.lower, []), "lower-B")
        XCTAssertEqual(id(.lower, [.kettlebell]), "lower-B-kettlebell")
        XCTAssertEqual(id(.full, []), "full-B")
        XCTAssertEqual(id(.full, [.medicineBall]), "full-B-medecine-ball")
        XCTAssertEqual(id(.full, [.jumpRope]), "full-B-corde")
        XCTAssertEqual(id(.upper, []), "upper-B")
        XCTAssertEqual(id(.upper, [.bands]), "upper-B-elastique")
        XCTAssertEqual(id(.upper, [.bands, .pullUpBar]), "upper-B-barre")
    }

    /// Corde à sauter cochée : elle remplace les jumping jacks de l'échauffement, sauf zone à ménager du bas de jambe.
    func testCordeALEchauffement() {
        let w = RenfoBuilder(zone: .full, length: .normal, equipment: [.jumpRope]).warmup().map(\.name)
        XCTAssertTrue(w.contains("Corde à sauter"))
        XCTAssertFalse(w.contains("Jumping jacks"))
        XCTAssertFalse(RenfoBuilder(zone: .full, length: .normal).warmup().map(\.name).contains("Corde à sauter"))
        let spared = RenfoBuilder(zone: .upper, length: .normal, equipment: [.jumpRope], sparedZones: [.ankle]).warmup()
        XCTAssertFalse(spared.map(\.name).contains("Corde à sauter"))
    }

    /// Socle coureur, séance longue : barre et élastiques cochés entrent dans la séance (Finisher).
    func testSocleCoureurAvecBarreEtElastiques() {
        XCTAssertTrue(names(.core, [.pullUpBar]).contains("Relevés de genoux suspendu"))
        XCTAssertTrue(names(.core, [.bands]).contains("Pallof press à l'élastique"))
        // Épaule à ménager : pas de suspension à la barre.
        let shoulder = RenfoBuilder(zone: .core, length: .long, equipment: [.pullUpBar], sparedZones: [.shoulder]).build()
        XCTAssertFalse(shoulder.blocks.flatMap { $0.exercises.map(\.name) }.contains("Relevés de genoux suspendu"))
    }

    /// Kettlebell swing retiré quand le dos est à ménager.
    func testSwingRetireDosAMenager() {
        let s = RenfoBuilder(zone: .lower, length: .normal, equipment: [.kettlebell], sparedZones: [.back], weekIndex: 1).build()
        XCTAssertFalse(s.blocks.flatMap { $0.exercises.map(\.name) }.contains("Kettlebell swing"))
    }

    /// Corde à sauter : un saut par seconde dans l'estimation de durée.
    func testCordeUnSautParSeconde() {
        XCTAssertEqual(RenfoDuration.secPerRep("Corde à sauter"), 1)
    }

    func testCordeEtWallBallRespectentLesZonesAMenager() {
        let s = RenfoBuilder(zone: .full, length: .long, equipment: [.jumpRope, .medicineBall], sparedZones: [.calf],
                             weekIndex: 1).build()
        let all = s.blocks.flatMap { $0.exercises.map(\.name) }
        XCTAssertFalse(all.contains("Corde à sauter"))
        XCTAssertFalse(all.contains("Wall ball"))
    }

    func testDureesAvecMateriel() {
        let all: Set<Equipment> = [.bands, .pullUpBar, .kettlebell, .jumpRope, .medicineBall]
        for zone in [RenfoZone.lower, .upper, .full, .core] {
            for week in 0..<2 {
                func m(_ l: RenfoLength) -> Int {
                    RenfoDuration.minutes(RenfoBuilder(zone: zone, length: l, equipment: all, weekIndex: week).build())
                }
                XCTAssertTrue((18...27).contains(m(.short)), "\(zone) \(week) courte \(m(.short))")
                XCTAssertTrue((27...35).contains(m(.normal)), "\(zone) \(week) normale \(m(.normal))")
                XCTAssertTrue((37...45).contains(m(.long)), "\(zone) \(week) longue \(m(.long))")
            }
        }
    }

    func testListeDuMaterielMaison() {
        XCTAssertEqual(Equipment.jumpRope.label, "Corde à sauter")
        XCTAssertEqual(Equipment.medicineBall.label, "Médecine-ball")
    }
}

// MARK: Relecture du matériel (#225)

final class RenfoEquipmentReviewTests: XCTestCase {
    /// Socle coureur avec barre et élastiques : mollets en 3e, Nordic curl en 4e ; le gainage avec matériel vient après.
    func testSocleCoureurGardeMolletsEtNordicAvantLeGainageAvecMateriel() {
        let pool = RenfoBuilder(zone: .core, length: .long, equipment: [.pullUpBar, .bands]).forcePool()
        XCTAssertEqual(pool[2], "Mollets debout")
        XCTAssertEqual(pool[3], "Nordic curl")
        XCTAssertGreaterThanOrEqual(pool.firstIndex(of: "Pallof press à l'élastique")!, 4)
        XCTAssertGreaterThanOrEqual(pool.firstIndex(of: "Relevés de genoux suspendu")!, 4)
        let force = RenfoBuilder(zone: .core, length: .long, equipment: [.pullUpBar, .bands]).forceBlock()
        XCTAssertEqual(force.exercises.map(\.name)[2], "Mollets debout")
    }

    /// Hanche à ménager : pas de relevés de genoux ; ils comptent comme un exercice qui lève la cuisse.
    func testHancheMenagePasDeRelevesDeGenoux() {
        let b = RenfoBuilder(zone: .core, length: .long, equipment: [.pullUpBar], sparedZones: [.hip])
        XCTAssertFalse(b.allowed("Relevés de genoux suspendu"))
        XCTAssertFalse(b.build().blocks.flatMap { $0.exercises.map(\.name) }.contains("Relevés de genoux suspendu"))
        XCTAssertTrue(SessionBuilder.isHipFlexor("Relevés de genoux suspendu"))
    }

    /// Finisher : un seul exercice qui lève la cuisse (relevés de genoux ou mountain climbers).
    func testFinisherUnSeulExerciceQuiLeveLaCuisse() {
        for zone in [RenfoZone.upper, .core] {
            let s = RenfoBuilder(zone: zone, length: .long, equipment: [.pullUpBar]).build()
            let fin = s.blocks.first { $0.kind == .finisher }!.exercises.map(\.name)
            XCTAssertTrue(fin.contains("Relevés de genoux suspendu"), "\(zone) : \(fin)")
            XCTAssertEqual(fin.filter(SessionBuilder.isHipFlexor).count, 1, "\(zone) : \(fin)")
        }
    }

    /// Pallof press : « par côté », temps compté deux fois.
    func testPallofPressParCote() {
        XCTAssertTrue(RenfoBuilder.perSide("Pallof press à l'élastique"))
        XCTAssertEqual(RenfoBuilder.perSideNote("Pallof press à l'élastique"), "Par côté")
        XCTAssertEqual(RenfoBuilder.perSideNote("Fentes arrière"), "Par jambe")
        let s = RenfoBuilder(zone: .core, length: .long, equipment: [.bands]).build()
        let pallof = s.blocks.flatMap(\.exercises).first { $0.name == "Pallof press à l'élastique" }
        XCTAssertEqual(pallof?.notes, "Par côté")
        func force(_ notes: String?) -> RenfoBlock {
            var e = RenfoBuilder.ex("Pallof press à l'élastique", sets: 3, reps: 10, rest: 60)
            e.notes = notes
            return RenfoBlock(kind: .force, format: .sets, detail: "", exercises: [e], roundReps: nil, capSec: nil,
                              recordKey: nil, increase: nil)
        }
        XCTAssertEqual(RenfoDuration.block(force("Par côté")) - RenfoDuration.block(force(nil)), 3 * 10 * 3)
    }

    /// Le wall ball est explosif aussi pour les allègements : une séance allégée après une gêne le retire.
    func testWallBallRetireDUneSeanceAllegee() {
        XCTAssertTrue(SessionBuilder.isExplosive("Wall ball"))
        let s = PlannedSession(id: "r", date: "2030-01-08", type: .strength, title: "Renfo de démo",
                               strength: StrengthWorkout(exercises: [Exercise(name: "Wall ball", sets: 3, reps: 10),
                                                                     Exercise(name: "Pompes", sets: 3, reps: 10)]))
        XCTAssertEqual(s.painLight(note: "Allégée (test)").strength?.exercises.map(\.name), ["Pompes"])
    }

    /// Corde à sauter dans un WOD : +10 sauts par palier (50 par tour au départ), +1 pour les autres exercices.
    func testCordeDixSautsParPalier() {
        func wod(_ increase: Int) -> RenfoBlock {
            let rec = ["full-B-corde": RenfoRecord(increase: increase)]
            return RenfoBuilder(zone: .full, length: .normal, equipment: [.jumpRope], weekIndex: 1, records: rec).build().wod!
        }
        XCTAssertEqual(wod(0).exercises.first?.reps, 50)
        XCTAssertEqual(wod(2).exercises.first?.name, "Corde à sauter")
        XCTAssertEqual(wod(2).exercises.first?.reps, 70)
        XCTAssertEqual(wod(2).exercises[1].reps, 12)
    }

    /// Corde à sauter et médecine-ball : matériel de la maison, absent de la salle complète.
    func testSalleSansCordeNiMedecineBall() {
        XCTAssertFalse(Equipment.fullGym.contains(.jumpRope))
        XCTAssertFalse(Equipment.fullGym.contains(.medicineBall))
        XCTAssertEqual(Equipment.fullGym, Set(EquipmentStep.gym + [.dumbbells, .kettlebell, .bands, .pullUpBar, .bench, .mat]))
    }
}
