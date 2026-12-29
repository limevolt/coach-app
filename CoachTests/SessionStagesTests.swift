// SessionStagesTests.swift — #288 : la séance bloc par bloc, l'arrêt avant la fin, l'écran de fin. Données fictives.

import XCTest
@testable import Coach

final class SessionStagesTests: XCTestCase {
    private let move = RenfoMove(name: "Squat lent", durationSec: 40)

    private func block(_ kind: RenfoBlockKind, _ format: RenfoFormat, _ exercises: [Exercise], rounds: [[Int]]? = nil, cap: Int? = nil) -> RenfoBlock {
        RenfoBlock(kind: kind, format: format, detail: "", exercises: exercises, roundReps: rounds, capSec: cap, recordKey: "lower-A.L0.+0|démo", increase: nil)
    }

    private func session(_ blocks: [RenfoBlock]) -> PlannedSession {
        let renfo = RenfoSession(length: .normal, warmup: [move, move], blocks: blocks, cooldown: [move], context: nil)
        return PlannedSession(id: "s", date: "2026-01-05", type: .strength, title: "Renfo", strength: renfo.flattened, renfo: renfo)
    }

    private var full: PlannedSession {
        session([block(.force, .sets, [Exercise(name: "Fentes", sets: 3, reps: 10, restSec: 60)]),
                 block(.wod, .forTime, [Exercise(name: "Squat"), Exercise(name: "Pompes")], rounds: [[10, 8], [8, 6]])])
    }

    // Les blocs couvrent exactement le déroulé, dans l'ordre.
    func testStagesCoverTheWholeSession() {
        let s = full, stages = SessionStages.make(s).stages
        XCTAssertEqual(stages.map(\.kind), [.warmup, .force, .wod, .cooldown])
        XCTAssertEqual(stages.map(\.range), [0..<2, 2..<3, 3..<7, 7..<8])
        XCTAssertEqual(stages.last?.range.upperBound, s.strength?.exercises.count)
        XCTAssertEqual(stages[0].how, "40 secondes chacun")
        XCTAssertEqual(stages[2].items.map(\.value), ["10-8", "8-6"])
    }

    // La barre se remplit série après série ; un max de tours suit le temps.
    func testFillsFollowTheSession() {
        let s = full, stages = SessionStages.make(s), sets = s.strength!.exercises.map(\.setCount)
        XCTAssertEqual(stages.fills(exercise: 0, set: 1, sets: sets), [0, 0, 0, 0])
        XCTAssertEqual(stages.fills(exercise: 2, set: 3, sets: sets)[1], 2.0 / 3, accuracy: 0.001)
        XCTAssertEqual(stages.fills(exercise: 5, set: 1, sets: sets), [1, 1, 0.5, 0])
        XCTAssertEqual(stages.fills(exercise: 3, set: 1, sets: sets, cap: 1.4)[2], 1)
    }

    // « Tour fini » : tous les exercices du tour, jamais ceux du suivant.
    func testFinishRoundStopsAtTheRound() {
        let s = full, exercises = s.strength!.exercises
        var clock = StrengthClock(), now = Date(timeIntervalSince1970: 0)
        clock.begin(exercises, at: now, chrono: s.renfo!.chronoSegments)
        for _ in 0..<80 where clock.currentChrono() == nil || clock.step != .work {
            now += 1
            clock.skip(exercises, at: now)
        }
        XCTAssertEqual(clock.chronoRound, 1)
        StrengthGuidedView.finishRound(&clock, exercises, at: now)
        XCTAssertEqual(clock.chronoRound, 2)
        XCTAssertEqual(clock.exerciseIndex, 5)
        StrengthGuidedView.finishRound(&clock, exercises, at: now)
        XCTAssertNil(clock.currentChrono(), "le défi est fini : place au retour au calme")
        XCTAssertFalse(clock.finished)
    }

    func testStopChoices() {
        XCTAssertEqual(StopChoice.ordered(fraction: 0), [.apart, .erase], "rien de fait : elle ne compte pas")
        XCTAssertEqual(StopChoice.ordered(fraction: 0.3, isMini: true), [.counts, .erase], "jour de repos : rien à garder à part")
        XCTAssertEqual(StopChoice.ordered(fraction: 0.2).first, .apart)
        XCTAssertEqual(StopChoice.ordered(fraction: 0.5).first, .counts)
        XCTAssertEqual(StopChoice.ordered(fraction: 0.9).last, .erase)
        XCTAssertEqual(StopChoice.progress(minutes: 5, planned: 30), "Tu as fait 5 minutes sur 30.")
        XCTAssertEqual(StopChoice.progress(minutes: 1, planned: nil), "Tu as fait 1 minute.")
        XCTAssertEqual(StopChoice.progress(minutes: 0, planned: 30), "Tu viens de commencer.")
    }

    func testFinishTellsTheTruthAboutRecords() {
        let s = full, wod = s.renfo!.wod!
        let result = ChronoResult(kind: .wod, format: .forTime, sec: 500, rounds: nil, reps: nil, splits: [], complete: true)
        func finish(_ best: Int?, read: Bool = true) -> SessionFinish {
            let records = best.map { [RenfoRecords.templateId(wod.recordKey!): RenfoRecord(key: wod.recordKey, bestSec: $0)] } ?? [:]
            return .make(s, minutes: 28, doneAll: true, results: [result], records: records, recordsRead: read)
        }
        XCTAssertEqual(finish(522).title, "Nouveau record")
        XCTAssertEqual(finish(522).detail, "au défi, 22 secondes de mieux")
        XCTAssertEqual(finish(nil).title, "Premier record")
        XCTAssertFalse(finish(480).isRecord, "plus lent que le record : pas de fête inventée")
        XCTAssertFalse(finish(nil, read: false).isRecord, "records pas lus : on ne dit rien")
        XCTAssertEqual(SessionFinish.make(s, minutes: 5, doneAll: false).title, "C'est noté.")
    }

    // La course contre le record, à allure régulière.
    func testLeadOverTheRecord() {
        XCTAssertEqual(ChronoEffort.lead(share: 0.5, elapsed: 243, best: 500), 7)
        XCTAssertEqual(ChronoEffort.lead(share: 0, elapsed: 10, best: 500), -10)
        XCTAssertEqual(ChronoEffort.toBeat(rounds: 3, best: 5.5), "tours. 3 de plus et c'est battu")
        XCTAssertEqual(ChronoEffort.toBeat(rounds: 6, best: 5.5), "tours. Record battu, continue")
    }

    // Le détail : un panneau par bloc, chaque exercice ouvre sa fiche.
    func testBlocksOfTheDetail() {
        let blocks = SessionBlock.make(full, challenge: "8:42")
        XCTAssertEqual(blocks.map(\.title), ["Échauffement", "Force", "Défi", "Étirements"])
        XCTAssertEqual(blocks[2].cue, "8:42")
        XCTAssertTrue(blocks.flatMap(\.rows).allSatisfy { $0.exercise != nil })
    }
}
