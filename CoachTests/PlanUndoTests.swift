// PlanUndoTests.swift — revenir en arrière sur un changement demandé, et garder la conversation (#286).
// Données fictives uniquement.

import XCTest
@testable import Coach

@MainActor
final class PlanUndoTests: XCTestCase {
    private func key(_ offset: Int) -> String { Day.key(Calendar.current.date(byAdding: .day, value: offset, to: .now)!) }

    private func run(_ id: String, _ offset: Int, title: String = "Footing") -> PlannedSession {
        PlannedSession(id: id, date: key(offset), type: .run, title: title)
    }

    private func plan(_ sessions: [PlannedSession], version: Int = 1, title: String = "Plan de démo") -> TrainingPlan {
        TrainingPlan(schemaVersion: 1, planId: "demo", version: version, title: title, notes: nil, goals: nil, sessions: sessions)
    }

    private func isolated(_ sessions: [PlannedSession]) async throws -> IsolatedStore {
        let isolated = try IsolatedStore(self)
        isolated.store.runSync = { _ in "ok" }
        try await isolated.store.apply(plan(sessions))
        return isolated
    }

    /// L'un puis l'autre, dans n'importe quel ordre tant qu'ils ne se touchent pas.
    func testEachChangeIsUndoneOnItsOwn() async throws {
        let store = try await isolated([run("a", 1), run("b", 3)]).store
        await store.move("a", to: key(2))
        let first = try XCTUnwrap(store.undos.last?.id)
        await store.move("b", to: key(4))
        let second = try XCTUnwrap(store.undos.last?.id)
        store.dismissUndo()
        XCTAssertTrue(store.canUndo(first), "le bandeau effacé, le changement se retire encore")
        let done = await store.undo(first)
        XCTAssertTrue(done)
        XCTAssertEqual(store.plan?.sessions.first { $0.id == "a" }, run("a", 1))
        XCTAssertEqual(store.plan?.sessions.first { $0.id == "b" }?.date, key(4), "l'autre changement reste")
        XCTAssertNil(store.original(for: "a"))
        XCTAssertFalse(store.canUndo(first), "une seule fois")
        XCTAssertTrue(store.canUndo(second))
    }

    /// Deux changements sur la même séance : le plus récent d'abord.
    func testLatestChangeOfTheSameSessionComesOffFirst() async throws {
        let store = try await isolated([run("a", 1)]).store
        await store.move("a", to: key(2))
        await store.move("a", to: key(3))
        let ids = store.undos.map(\.id)
        XCTAssertFalse(store.canUndo(ids[0]))
        await store.undo(ids[1])
        XCTAssertEqual(store.plan?.sessions.first?.date, key(2))
        await store.undo(ids[0])
        XCTAssertEqual(store.plan?.sessions.first?.date, key(1))
    }

    /// L'app fermée puis rouverte : « Annuler » est toujours là.
    func testUndoSurvivesARestart() async throws {
        let isolated = try await isolated([run("a", 1)])
        await isolated.store.move("a", to: key(2))
        let again = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        again.runSync = { _ in "ok" }
        let id = try XCTUnwrap(again.undos.last?.id)
        await again.undo(id)
        XCTAssertEqual(again.plan?.sessions.first?.date, key(1))
    }

    func testUndoNeverTouchesDonePastOrOtherPlans() {
        let before = run("a", 1), after = run("a", 2)
        var undo = PlanUndo(label: "Séance déplacée", planId: "demo")
        undo.slots = [.init(id: "a", before: before, after: after)]
        XCTAssertTrue(undo.fits(plan([after]), today: key(0), isLocked: { _ in false }))
        XCTAssertFalse(undo.fits(plan([after]), today: key(0), isLocked: { $0 == "a" }), "faite ou en cours")
        XCTAssertFalse(undo.fits(plan([after]), today: key(2), isLocked: { _ in false }), "elle reviendrait dans le passé")
        XCTAssertFalse(undo.fits(plan([before]), today: key(0), isLocked: { _ in false }), "changée depuis")
        var other = plan([after]); other.planId = "autre"
        XCTAssertFalse(undo.fits(other, today: key(0), isLocked: { _ in false }))
    }

    func testFreedDayIsUndone() async throws {
        let store = try await isolated([run("a", 1), run("b", 3)]).store
        await store.setDayOff(DayOff(date: key(1), reason: .unavailable))
        XCTAssertNotEqual(store.plan?.sessions.first { $0.id == "a" }?.date, key(1))
        let id = try XCTUnwrap(store.undos.last?.id)
        await store.undo(id)
        XCTAssertEqual(store.plan?.sessions.first { $0.id == "a" }?.date, key(1))
        XCTAssertTrue(store.activityChoices.daysOff.isEmpty)
    }

    /// Plan recalculé : séances, titre et changements d'avant reviennent.
    func testRecalculatedPlanIsUndone() async throws {
        let store = try await isolated([run("a", 1), run("b", 3)]).store
        await store.move("a", to: key(2))
        let moved = try XCTUnwrap(store.undos.last?.id)
        let old = try XCTUnwrap(store.plan)
        let settings = PlanSettings(id: "demo", name: "Démo", objective: .event(name: "Course fictive", date: key(90)),
                                    modules: [ModuleChoice(module: .run)], principal: .run, trainingDays: [1, 3], sessionMinutes: 60,
                                    gymDays: [], startLevel: .health, intensity: .moderate, startDate: key(0))
        try await store.applyPlanChange(PlanChangeResult(plan: plan([run("b", 3, title: "Côtes"), run("c", 5)], version: 2, title: "Nouveau"),
                                                         settings: settings, keptIds: []))
        XCTAssertFalse(store.canUndo(moved))
        let id = try XCTUnwrap(store.undos.last?.id)
        await store.undo(id)
        let back = try XCTUnwrap(store.plan)
        XCTAssertEqual(Set(back.sessions), Set(old.sessions))
        XCTAssertEqual(back.title, old.title)
        XCTAssertEqual(back.version, 3, "toujours en avant")
        XCTAssertNotNil(store.original(for: "a"), "la version d'origine revient avec elle")
        XCTAssertTrue(store.canUndo(moved), "puis le changement d'avant se retire à son tour")
    }

    /// Douleur signalée entre le changement et l'annulation : la séance remise n'est jamais la version dure.
    func testRestoredSessionFollowsPainNotedSince() async throws {
        func step(_ minutes: Double, zone: Int) -> RunStep {
            RunStep(purpose: "work", goal: StepGoal(type: "time", value: minutes, unit: "min"),
                    alert: StepAlert(type: "hrZone", zone: zone))
        }
        var hard = run("dure", 2, title: "Fractionné")
        hard.run = RunWorkout(warmup: step(15, zone: 2), blocks: [RunBlock(iterations: 6, steps: [step(3, zone: 4)])],
                              cooldown: step(10, zone: 1))
        let store = try await isolated([run("faite", 0), hard]).store
        await store.move("dure", to: key(9))
        let id = try XCTUnwrap(store.undos.last?.id)
        let done = try XCTUnwrap(store.plan?.sessions.first { $0.id == "faite" })
        await store.saveFeedback(for: done, rpe: 5, note: "", pain: SessionPain(zone: "knee", marked: false))
        let said = await store.undoAndTell(id)
        let back = try XCTUnwrap(store.plan?.sessions.first { $0.id == "dure" })
        XCTAssertEqual(back.date, key(2))
        XCTAssertNotEqual(back, hard)
        XCTAssertNotNil(back.coachNote)
        XCTAssertTrue(said.contains("en plus doux"))
    }

    /// « Revenir à l'original » touché par erreur se retire aussi.
    func testRevertIsUndone() async throws {
        let store = try await isolated([run("a", 1)]).store
        await store.move("a", to: key(2))
        await store.revert("a")
        XCTAssertEqual(store.plan?.sessions.first?.date, key(1))
        let id = try XCTUnwrap(store.undos.last?.id)
        await store.undo(id)
        XCTAssertEqual(store.plan?.sessions.first?.date, key(2))
        XCTAssertNotNil(store.original(for: "a"))
    }

    /// Une zone à ménager ajoutée : l'ancien plan, qui ne la ménage pas, ne revient pas.
    func testNewSparedZoneIsNeverUndone() {
        let notes = PlanUndo.CoachNotes(byFeedback: [:], adaptations: [:], daysOff: [], declined: [])
        var after = AthleteProfile()
        var whole = PlanUndo.Whole(header: plan([]), settings: nil, profile: AthleteProfile(), before: notes, after: notes,
                                   settingsAfter: nil, profileAfter: after)
        XCTAssertFalse(whole.addsSparedZone)
        after.sparedZones = [.knee]
        whole.profileAfter = after
        XCTAssertTrue(whole.addsSparedZone)
    }

    /// Une annulation illisible n'emporte pas les autres.
    func testOneBrokenUndoKeepsTheOthers() async throws {
        let isolated = try await isolated([run("a", 1)])
        await isolated.store.move("a", to: key(2))
        let url = isolated.directory.appending(path: "undo.json")
        let text = try String(contentsOf: url, encoding: .utf8)
        try ("[{\"label\":1}," + text.dropFirst()).write(to: url, atomically: true, encoding: .utf8)
        let again = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        XCTAssertEqual(again.undos.count, 1)
    }

    /// « Plus tard » : la question reste écrite et pourra se reposer.
    func testPostponedQuestionCanBeAskedAgain() {
        var thread = ChatThread()
        thread.post("C'était comment ?", event: "q", step: .howWasIt("a"), at: .now)
        thread.postpone()
        XCTAssertEqual(thread.messages.count, 1)
        XCTAssertNil(thread.pending)
        XCTAssertTrue(thread.post("C'était comment ?", event: "q", step: .howWasIt("a"), at: .now))
    }

    /// La conversation propose « Annuler » sous ce qu'elle vient de faire, jamais sous une annulation.
    func testMessageCarriesItsUndo() async throws {
        let store = try await isolated([run("a", 1)]).store
        await store.performAndSay(.move("a", to: key(2)), done: "C'est fait.")
        let id = try XCTUnwrap(store.thread.messages.last?.undo)
        await store.performAndSay(.undo(id), done: "C'est remis comme avant.")
        XCTAssertEqual(store.thread.messages.last?.text, "C'est remis comme avant.")
        XCTAssertNil(store.thread.messages.last?.undo)
        XCTAssertEqual(store.plan?.sessions.first?.date, key(1))
    }

    /// La séance ajoutée se montre sous la phrase du coach ; un autre changement, non.
    func testMessageShowsTheAddedSession() async throws {
        let store = try await isolated([run("a", 1)]).store
        let added = run("b", 2)
        await store.performAndSay(.add(added), done: "C'est ajouté.")
        XCTAssertEqual(store.thread.messages.last?.sessionId, "b")
        XCTAssertTrue(store.plan?.sessions.contains { $0.id == "b" } ?? false)
        await store.performAndSay(.move("b", to: key(3)), done: "C'est fait.")
        XCTAssertNil(store.thread.messages.last?.sessionId)
    }

    /// Le fil est relu avec ses changements, et « Retour » remonte d'une question.
    func testThreadKeepsChangesAndStepsBack() throws {
        var thread = ChatThread()
        let id = UUID()
        thread.say("C'est fait.", undo: id, at: .now)
        thread.say("", lines: [ChangeLine(name: "Tes jours", before: "Lu", after: "Ma")], at: .now)
        let read = try Coding.decoder.decode(ChatThread.self, from: Coding.encoder.encode(thread))
        XCTAssertEqual(read.messages.first?.undo, id)
        XCTAssertEqual(read.messages.last?.lines?.first?.after, "Ma")
        XCTAssertEqual(CoachChat.parent(of: .day("a")), .session("a"))
        XCTAssertEqual(CoachChat.parent(of: .session("a")), .pickSession)
        XCTAssertEqual(CoachChat.parent(of: .sportEffort(key(1))), .otherSport)
        XCTAssertNil(CoachChat.parent(of: .start))
    }
}
