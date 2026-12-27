// RenfoRecordsTests.swift — #219, étape 3b : records des WOD après une séance guidée. Données fictives.

import XCTest
@testable import Coach

final class RenfoRecordsTests: XCTestCase {

    private let original = RenfoRecords.stored

    override func setUp() {
        RenfoRecords.stored = { [:] }
    }

    override func tearDown() {
        RenfoRecords.stored = original
    }

    func testBlocIncompletNeComptePas() {
        let s = session()
        var l = log(for: s)
        l.chrono = l.chrono?.map { var r = $0; r.complete = false; return r }
        XCTAssertTrue(RenfoRecords.after(l, session: s, memory: CoachMemory(), blocksIncrease: false).renfoRecords.isEmpty)
    }

    private func session(id: String = "w01-1", date: String = "2030-01-07", records: [String: RenfoRecord] = [:]) -> PlannedSession {
        let settings = PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive", objective: .fitness,
                                    modules: [ModuleChoice(module: .strength)], principal: .strength,
                                    trainingDays: [1, 3, 5], sessionMinutes: 45, gymDays: [], startLevel: .health,
                                    startDate: "2030-01-07")
        let builder = SessionBuilder(settings: settings, profile: AthleteProfile(),
                                     week: PlanWeek(index: 0, monday: Date(timeIntervalSince1970: 0), phase: .base,
                                                    isDeload: false),
                                     renfoRecords: records)
        return builder.build(ComposedSession(kind: .strengthLower, minutes: 45), id: id, date: date)
    }

    private func log(for s: PlannedSession, sec: Int? = nil, rounds: Double? = nil, rpe: Int? = 6) -> SessionLog {
        let wod = s.renfo!.wod!
        var l = SessionLog(id: UUID(), sessionId: s.id, completedAt: Date(timeIntervalSince1970: 1000), rpe: rpe,
                           note: nil, sets: nil, title: s.title, kind: nil)
        l.chrono = [ChronoResult(kind: wod.kind, format: wod.format, sec: sec ?? (wod.format == .amrap ? 720 : 600),
                                 rounds: rounds ?? (wod.format == .amrap ? 5 : nil), reps: nil, splits: [])]
        return l
    }

    func testTemplateIdDeLaCle() {
        XCTAssertEqual(RenfoRecords.templateId("lower-A.L0.+1|Squat,Fentes"), "lower-A")
        XCTAssertEqual(RenfoRecords.templateId("lower-A"), "lower-A")
    }

    func testPremiereSeancePoseLeRecordUneSeuleFois() throws {
        let s = session()
        let wod = try XCTUnwrap(s.renfo?.wod)
        let l = log(for: s)
        let once = RenfoRecords.after(l, session: s, memory: CoachMemory(), blocksIncrease: false)
        let id = RenfoRecords.templateId(try XCTUnwrap(wod.recordKey))
        let record = try XCTUnwrap(once.renfoRecords[id])
        XCTAssertEqual(record.key, wod.recordKey)
        XCTAssertEqual(record.increase, 0)
        XCTAssertNotNil(RenfoRecords.record(for: wod, in: once.renfoRecords))
        // Même séance reçue deux fois (montre puis iPhone) : rien ne change.
        XCTAssertEqual(RenfoRecords.after(l, session: s, memory: once, blocksIncrease: false), once)
    }

    func testRecordBattuFaitMonterEtLesSeancesAVenirSuivent() throws {
        let s = session()
        let wod = try XCTUnwrap(s.renfo?.wod)
        let amrap = wod.format == .amrap
        var memory = RenfoRecords.after(log(for: s, sec: 600, rounds: 5), session: s, memory: CoachMemory(),
                                        blocksIncrease: false)
        memory = RenfoRecords.after(log(for: s, sec: amrap ? nil : 560, rounds: amrap ? 6 : nil), session: s,
                                    memory: memory, blocksIncrease: false)
        let id = RenfoRecords.templateId(try XCTUnwrap(wod.recordKey))
        XCTAssertEqual(memory.renfoRecords[id]?.increase, 1)

        let later = session(id: "w02-1", date: "2030-01-14")
        let done = session(id: "w01-3", date: "2030-01-09")
        let refreshed = RenfoRecords.refreshed([s, done, later], records: memory.renfoRecords, today: "2030-01-08",
                                               done: ["w01-3"])
        XCTAssertEqual(refreshed[0], s, "séance passée : inchangée")
        XCTAssertEqual(refreshed[1], done, "séance déjà faite : inchangée")
        XCTAssertNotEqual(refreshed[2].renfo?.wod?.recordKey, later.renfo?.wod?.recordKey)
        XCTAssertEqual(refreshed[2].strength, refreshed[2].renfo?.flattened)
        XCTAssertEqual(refreshed[2].renfo?.wod, session(id: "w02-1", date: "2030-01-14", records: memory.renfoRecords).renfo?.wod)
        // Nouveau contenu : l'ancien record ne s'affiche plus, l'objectif oui.
        let newWod = try XCTUnwrap(refreshed[2].renfo?.wod)
        XCTAssertNil(RenfoRecords.record(for: newWod, in: memory.renfoRecords))
        XCTAssertNotNil(RenfoRecords.target(for: newWod, in: memory.renfoRecords))
    }

    /// Record battu à l'effort `rpe`, après une première séance notée `firstRPE` : montées obtenues.
    private func increaseAfterRecord(firstRPE: Int, rpe: Int) throws -> Int? {
        let s = session()
        let wod = try XCTUnwrap(s.renfo?.wod)
        let amrap = wod.format == .amrap
        var memory = RenfoRecords.after(log(for: s, sec: 600, rounds: 5, rpe: firstRPE), session: s,
                                        memory: CoachMemory(), blocksIncrease: false)
        memory = RenfoRecords.after(log(for: s, sec: amrap ? nil : 560, rounds: amrap ? 6 : nil, rpe: rpe), session: s,
                                    memory: memory, blocksIncrease: false)
        return memory.renfoRecords[RenfoRecords.templateId(try XCTUnwrap(wod.recordKey))]?.increase
    }

    func testEffort10PasDeMontee() throws {
        XCTAssertEqual(try increaseAfterRecord(firstRPE: 6, rpe: 10), 0)
    }

    func testEffort9UneFoisMonteQuandMeme() throws {
        XCTAssertEqual(try increaseAfterRecord(firstRPE: 6, rpe: 9), 1)
    }

    func testEffort9DeuxSeancesDeSuitePasDeMontee() throws {
        XCTAssertEqual(try increaseAfterRecord(firstRPE: 9, rpe: 9), 0)
    }

    /// 9, puis une autre séance de WOD (`middle`), puis record battu à 9 : montées obtenues.
    private func increaseAfter9(then middle: SessionLog?) throws -> Int? {
        let s = session()
        let wod = try XCTUnwrap(s.renfo?.wod)
        let amrap = wod.format == .amrap
        var memory = RenfoRecords.after(log(for: s, sec: 600, rounds: 5, rpe: 9), session: s, memory: CoachMemory(),
                                        blocksIncrease: false)
        if let middle { memory = RenfoRecords.after(middle, session: s, memory: memory, blocksIncrease: false) }
        memory = RenfoRecords.after(log(for: s, sec: amrap ? nil : 560, rounds: amrap ? 6 : nil, rpe: 9), session: s,
                                    memory: memory, blocksIncrease: false)
        return memory.renfoRecords[RenfoRecords.templateId(try XCTUnwrap(wod.recordKey))]?.increase
    }

    func testEffort9Puis8Puis9Monte() throws {
        XCTAssertEqual(try increaseAfter9(then: log(for: session(), sec: 600, rounds: 5, rpe: 8)), 1)
    }

    func testEffortNonNoteNeCassePasLaSerieDe9() throws {
        XCTAssertEqual(try increaseAfter9(then: log(for: session(), sec: 600, rounds: 5, rpe: nil)), 0)
    }

    func testSeanceSansChronoNeCassePasLaSerieDe9() throws {
        var noChrono = log(for: session(), rpe: 4)
        noChrono.chrono = nil
        XCTAssertEqual(try increaseAfter9(then: noChrono), 0)
    }

    func testSansResultatChronoRienNeChange() {
        let s = session()
        var l = log(for: s)
        l.chrono = nil
        XCTAssertEqual(RenfoRecords.after(l, session: s, memory: CoachMemory(), blocksIncrease: false), CoachMemory())
    }

    func testRefaireLaSeanceGardeLeNiveauEnregistre() throws {
        let s = session()
        let wod = try XCTUnwrap(s.renfo?.wod)
        let id = RenfoRecords.templateId(try XCTUnwrap(wod.recordKey))
        let records = [id: RenfoRecord(increase: 1)]
        RenfoRecords.stored = { records }
        let again = try XCTUnwrap(RenfoBuilder(context: try XCTUnwrap(s.renfo?.context), length: .short)?.build())
        XCTAssertTrue(again.wod?.recordKey?.contains(".+1") ?? false)
    }

    func testAncienneMemoireSansRecordsSeRelit() throws {
        let data = Data(#"{"schemaVersion":1}"#.utf8)
        let memory = try Coding.decoder.decode(CoachMemory.self, from: data)
        XCTAssertTrue(memory.renfoRecords.isEmpty)
        XCTAssertTrue(memory.renfoCountedLogs.isEmpty)
    }

    // MARK: Défi affiché

    private func wod(_ format: RenfoFormat) -> RenfoBlock {
        RenfoBlock(kind: .wod, format: format, detail: "", exercises: [RenfoBuilder.ex("Squat", reps: 10)],
                   roundReps: nil, capSec: nil, recordKey: "lower-A.L0.+1|x", increase: 1)
    }

    func testDefiDuWod() {
        let k = "lower-A.L0.+1|x"
        func text(_ f: RenfoFormat, _ r: RenfoRecord?) -> String {
            RenfoRecords.challenge(for: wod(f), in: r.map { ["lower-A": $0] } ?? [:]).text
        }
        XCTAssertEqual(text(.forTime, nil), "Pose ton premier record")
        XCTAssertEqual(text(.forTime, RenfoRecord(key: k, bestSec: 522)), "8:42 · record du défi")
        XCTAssertEqual(text(.amrap, RenfoRecord(key: k, bestRounds: 5.5)), "5 tours + 5 rép. · record du défi")
        XCTAssertEqual(text(.amrap, RenfoRecord(key: k, bestRounds: 1)), "1 tour · record du défi")
        XCTAssertEqual(text(.forTime, RenfoRecord(key: "autre", bestSec: 520, targetSec: 546)), "Objectif : 9:06 ou moins")
        XCTAssertEqual(text(.amrap, RenfoRecord(key: "autre", bestRounds: 5, targetReps: 120)), "Objectif : 12 tours")
        XCTAssertEqual(text(.forTime, RenfoRecord(level: 1)), "Pose ton premier record", "variante plus dure : on repart")
    }

    /// Séance faite : son résultat, jamais « Objectif » ni « Pose ton premier record ».
    func testSeanceFaiteMontreSonResultat() throws {
        let s = session()
        var l = log(for: s)
        l.chrono = [ChronoResult(kind: .wod, format: .forTime, sec: 522, rounds: nil, reps: nil, splits: [])]
        XCTAssertEqual(RenfoRecords.doneResult(for: wod(.forTime), log: l)?.text, "8:42 au défi")
        XCTAssertEqual(RenfoRecords.doneResult(for: wod(.forTime), log: l)?.spoken, "fait, 8 minutes 42")
        XCTAssertNil(RenfoRecords.doneResult(for: wod(.amrap), log: l))
        XCTAssertNil(RenfoRecords.doneResult(for: wod(.forTime), log: nil))
        l.chrono?[0].complete = false
        XCTAssertNil(RenfoRecords.doneResult(for: wod(.forTime), log: l), "WOD incomplet : rien d'affirmé")
    }

    /// Record battu sans montée : la raison est gardée et affichée ; elle s'efface à la séance suivante.
    func testRaisonQuandLeWodNeMontePas() throws {
        let s = session()
        let block = try XCTUnwrap(s.renfo?.wod)
        let amrap = block.format == .amrap
        func beat(_ memory: CoachMemory, step: Int, rpe: Int? = 6, tired: Bool = false, low: Bool = false) -> CoachMemory {
            var l = log(for: s, sec: amrap ? nil : 600 - step * 20, rounds: amrap ? 5 + Double(step) : nil, rpe: rpe)
            if tired { l.fatigued = true }
            return RenfoRecords.after(l, session: s, memory: memory, blocksIncrease: low)
        }
        func held(_ m: CoachMemory) -> RenfoHold? { m.renfoRecords.values.first?.held }
        let first = beat(CoachMemory(), step: 0)
        XCTAssertNil(held(first), "premier record : rien à expliquer")
        XCTAssertEqual(held(beat(first, step: 1, rpe: 10)), .effortMax)
        XCTAssertEqual(held(beat(beat(CoachMemory(), step: 0, rpe: 9), step: 1, rpe: 9)), .effortTwice)
        XCTAssertEqual(held(beat(beat(CoachMemory(), step: 0, rpe: 10), step: 1, rpe: 9)), .effortTwice, "10 puis 9 aussi")
        XCTAssertEqual(held(beat(first, step: 1, rpe: 10, tired: true)), .tired, "la fatigue passe avant l'effort")
        XCTAssertEqual(held(beat(first, step: 1, low: true)), .recovery)
        let blocked = beat(first, step: 1, rpe: 10)
        XCTAssertEqual(RenfoRecords.challenge(for: block, in: blocked.renfoRecords).note, "Mêmes répétitions : effort 10.")
        XCTAssertNil(held(beat(blocked, step: 2)), "la fois d'après, ça monte")
        XCTAssertNil(held(beat(first, step: 0, rpe: 10)), "record pas battu : pas de raison à donner")
    }

    func testAncienRecordSansRaisonSeRelit() throws {
        let old = try JSONDecoder().decode(RenfoRecord.self, from: Data(#"{"key":"k","bestSec":500,"increase":2,"level":0}"#.utf8))
        XCTAssertEqual(old, RenfoRecord(key: "k", bestSec: 500, increase: 2))
        let newer = try JSONDecoder().decode(RenfoRecord.self, from: Data(#"{"key":"k","increase":2,"level":0,"held":"futur"}"#.utf8))
        XCTAssertEqual(newer.increase, 2)
        XCTAssertNil(newer.held)
    }

    func testFatigueOuDouleurMarqueePasDeMontee() throws {
        for tweak in [{ (l: inout SessionLog) in l.fatigued = true },
                      { (l: inout SessionLog) in l.pain = SessionPain(zone: "knee", marked: true) }] {
            let s = session()
            let wod = try XCTUnwrap(s.renfo?.wod)
            let amrap = wod.format == .amrap
            var memory = RenfoRecords.after(log(for: s, sec: 600, rounds: 5), session: s, memory: CoachMemory(),
                                            blocksIncrease: false)
            var second = log(for: s, sec: amrap ? nil : 560, rounds: amrap ? 6 : nil)
            tweak(&second)
            memory = RenfoRecords.after(second, session: s, memory: memory, blocksIncrease: false)
            XCTAssertEqual(memory.renfoRecords[RenfoRecords.templateId(wod.recordKey!)]?.increase, 0)
        }
    }

    func testFormeQuiBloqueLaHaussePasDeMontee() throws {
        let s = session()
        let wod = try XCTUnwrap(s.renfo?.wod)
        let amrap = wod.format == .amrap
        var memory = RenfoRecords.after(log(for: s, sec: 600, rounds: 5), session: s, memory: CoachMemory(),
                                        blocksIncrease: false)
        memory = RenfoRecords.after(log(for: s, sec: amrap ? nil : 560, rounds: amrap ? 6 : nil), session: s,
                                    memory: memory, blocksIncrease: true)
        XCTAssertEqual(memory.renfoRecords[RenfoRecords.templateId(wod.recordKey!)]?.increase, 0)
    }

    func testSeancesGenereesOuChangeesParLeCoachPasRefaites() throws {
        let s = session()
        let id = RenfoRecords.templateId(try XCTUnwrap(s.renfo?.wod?.recordKey))
        let records = [id: RenfoRecord(increase: 1)]
        let generated = session(id: SessionGenerator.idPrefix + "1", date: "2030-01-14")
        var changed = session(id: "w02-1", date: "2030-01-14")
        changed.coachNote = "Gêne signalée : version douce."
        var chosen = session(id: "w02-2", date: "2030-01-15")
        chosen.notes = SessionDuration.adaptedPrefix + "30 min : normal.**"
        let all = [generated, changed, chosen]
        XCTAssertEqual(RenfoRecords.refreshed(all, records: records, today: "2030-01-08", done: []), all)
    }

    func testSeanceSansImpactPerdLeRenfo() {
        let s = session(date: "2030-01-14")
        let calm = s.noImpact(note: "Douleur marquée", sparing: "shoulder")
        XCTAssertNil(calm.renfo)
        XCTAssertEqual(RenfoRecords.refreshed([calm], records: ["lower-A": RenfoRecord(increase: 2)], today: "2030-01-08",
                                              done: []), [calm])
    }

    func testSansVariantePossibleLesRepetitionsNeRedescendentPas() throws {
        let base = RenfoBuilder(zone: .lower, length: .normal, weekIndex: 0).build().wod!
        let id = RenfoRecords.templateId(try XCTUnwrap(base.recordKey))
        // Toutes les variantes déjà faites : les montées comptées s'ajoutent aux répétitions, plafonnées.
        let exhausted = RenfoBuilder(zone: .lower, length: .normal, weekIndex: 0,
                                     records: [id: RenfoRecord(increase: 1, level: 9)]).build().wod!
        XCTAssertEqual(exhausted.increase, RenfoBuilder.maxWodIncrease)
        let first = RenfoBuilder(zone: .lower, length: .normal, weekIndex: 0,
                                 records: [id: RenfoRecord(increase: 2, level: 0)]).build().wod!
        XCTAssertEqual(first.increase, 2)
    }

    func testTractionsEtRowingOntChacunLeurRecord() {
        let bar = RenfoBuilder(zone: .upper, length: .normal, equipment: [.pullUpBar], weekIndex: 0).build().wod!
        let home = RenfoBuilder(zone: .upper, length: .normal, weekIndex: 0).build().wod!
        XCTAssertNotEqual(RenfoRecords.templateId(bar.recordKey!), RenfoRecords.templateId(home.recordKey!))
    }

    /// Frein du plan (douleur récente, charge, semaine allégée) : le record est gardé, la montée attend, avec sa raison.
    func testFreinDuPlanGardeLeRecordSansMonter() throws {
        let s = session()
        let first = RenfoRecords.after(log(for: s), session: s, memory: CoachMemory(), blocksIncrease: false)
        let better = log(for: s, sec: 500, rounds: 6)
        let id = RenfoRecords.templateId(try XCTUnwrap(s.renfo?.wod?.recordKey))
        let held = try XCTUnwrap(RenfoRecords.after(better, session: s, memory: first, blocksIncrease: true,
                                                    blockedBy: .lighterWeek).renfoRecords[id])
        XCTAssertEqual(held.increase, 0)
        XCTAssertEqual(held.held, .lighterWeek)
        XCTAssertTrue(held.bestSec == 500 || held.bestRounds == 6)
    }

    /// Renfo du haut : aucun WOD ne charge les jambes (permis la veille d'une séance clé).
    func testWodDuHautSansBurpees() {
        for week in 0..<2 {
            let wod = RenfoBuilder(zone: .upper, length: .normal, weekIndex: week).build().wod
            XCTAssertFalse(wod?.exercises.contains { $0.name.contains("Burpees") } ?? true)
        }
    }
}
