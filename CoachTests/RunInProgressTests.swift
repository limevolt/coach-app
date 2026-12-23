// RunInProgressTests.swift — course lancée depuis l'iPhone ou la montre (#152) : en cours jusqu'à « Course terminée »
// ou au délai maximal, gardée si l'app est relancée, page rouverte à la demande. Données fictives.

import XCTest
@testable import Coach

@MainActor
final class RunInProgressTests: XCTestCase {
    private func defaults() throws -> UserDefaults {
        let name = "RunInProgressTests-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    func testStartMarksTheRunAndOpensThePage() {
        let run = RunInProgress(defaults: nil)
        let before = run.openToken
        run.start("demo-run")
        XCTAssertEqual(run.sessionId(), "demo-run")
        XCTAssertGreaterThan(run.openToken, before)
    }

    func testOpenWithoutRunDoesNothing() {
        let run = RunInProgress(defaults: nil)
        let before = run.openToken
        run.open()
        XCTAssertEqual(run.openToken, before)
    }

    func testEndRemovesTheRun() {
        let run = RunInProgress(defaults: nil)
        run.start("demo-run")
        run.end()
        XCTAssertNil(run.sessionId())
    }

    func testRunExpiresAfterItsLifetime() {
        let run = RunInProgress(defaults: nil)
        let t0 = Date.now
        run.start("demo-run", at: t0)
        XCTAssertEqual(run.sessionId(at: t0.addingTimeInterval(RunInProgress.lifetime - 1)), "demo-run")
        XCTAssertNil(run.sessionId(at: t0.addingTimeInterval(RunInProgress.lifetime + 1)))
    }

    func testRunSurvivesARelaunch() throws {
        let store = try defaults()
        RunInProgress(defaults: store).start("demo-run")
        XCTAssertEqual(RunInProgress(defaults: store).sessionId(), "demo-run")
        RunInProgress(defaults: store).end()
        XCTAssertNil(RunInProgress(defaults: store).sessionId())
    }

    // Course lancée sur la montre : l'iPhone reçoit son départ.

    private func message(_ id: String, _ date: Date) throws -> Data {
        try JSONEncoder().encode(RunStart(sessionId: id, startedAt: date))
    }

    func testDepartDepuisLaMontre() throws {
        let run = RunInProgress(defaults: nil)
        let now = Date(timeIntervalSinceReferenceDate: 900_000_000)
        try run.receive(message("demo-run", now), now: now.addingTimeInterval(60))
        XCTAssertEqual(run.sessionId(at: now.addingTimeInterval(60)), "demo-run")
        XCTAssertEqual(run.state?.startedAt, now, "l'heure du départ, pas celle de la réception")
        XCTAssertEqual(run.openToken, 1)
        // Reçu une deuxième fois par la file d'attente : la page ne se rouvre pas.
        try run.receive(message("demo-run", now), now: now.addingTimeInterval(90))
        XCTAssertEqual(run.openToken, 1)
    }

    func testDepartDeLaMontreRecuTropTard() throws {
        let now = Date(timeIntervalSinceReferenceDate: 900_000_000)
        let old = RunInProgress(defaults: nil)
        try old.receive(message("demo-run", now), now: now.addingTimeInterval(RunInProgress.lifetime + 1))
        XCTAssertNil(old.state, "trop ancien")
        let ended = RunInProgress(defaults: nil)
        ended.end(at: now.addingTimeInterval(1800))
        try ended.receive(message("demo-run", now), now: now.addingTimeInterval(1900))
        XCTAssertNil(ended.state, "course déjà terminée")
        try ended.receive(message("demo-run-2", now.addingTimeInterval(3600)), now: now.addingTimeInterval(3600))
        XCTAssertEqual(ended.state?.sessionId, "demo-run-2", "la suivante compte")
    }

    func testMemeCourseRelanceeSurLaMontre() throws {
        let run = RunInProgress(defaults: nil)
        let now = Date(timeIntervalSinceReferenceDate: 900_000_000), later = now.addingTimeInterval(600)
        try run.receive(message("demo-run", now), now: now)
        try run.receive(message("demo-run", later), now: later)
        XCTAssertEqual(run.state?.startedAt, later)
        XCTAssertEqual(run.openToken, 1, "la page ne se rouvre pas")
        try run.receive(message("demo-old", now), now: later)
        run.receive(Data("illisible".utf8), now: later)
        XCTAssertEqual(run.state?.sessionId, "demo-run", "un message plus ancien ou illisible ne change rien")
    }

    func testFinRetenueApresRelance() throws {
        let store = try defaults()
        let now = Date(timeIntervalSinceReferenceDate: 900_000_000)
        RunInProgress(defaults: store).end(at: now.addingTimeInterval(60))
        let relaunched = RunInProgress(defaults: store)
        try relaunched.receive(message("demo-run", now), now: now.addingTimeInterval(120))
        XCTAssertNil(relaunched.state)
    }

    // PlanStore.runInProgress : seulement une course du plan, pas encore faite.
    private func session(_ id: String, _ type: SessionType) -> PlannedSession {
        PlannedSession(id: id, date: "2030-01-07", time: nil, type: type, title: "Séance démo", notes: nil,
                       run: nil, strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
    }

    private func store(with sessions: [PlannedSession]) async throws -> PlanStore {
        let isolated = try IsolatedStore(self)
        isolated.store.runSync = { _ in "ok" }
        isolated.store.runRemoveAll = {}
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo-course", version: 1, title: "Plan de démo",
                                notes: nil, goals: nil, sessions: sessions)
        try await isolated.store.apply(plan)
        return isolated.store
    }

    func testStoreShowsOnlyARunOfThePlanNotYetDone() async throws {
        let store = try await store(with: [session("course", .run), session("renfo", .strength)])
        let tracker = RunInProgress(defaults: nil)

        tracker.start("course")
        XCTAssertEqual(store.runInProgress(at: .now, tracker: tracker)?.id, "course")

        tracker.start("renfo")
        XCTAssertNil(store.runInProgress(at: .now, tracker: tracker), "pas une course")

        tracker.start("absente")
        XCTAssertNil(store.runInProgress(at: .now, tracker: tracker), "plus dans le plan")

        tracker.start("course")
        await store.saveFeedback(for: session("course", .run), rpe: nil, note: "")
        XCTAssertNil(store.runInProgress(at: .now, tracker: tracker), "course notée faite")
    }
}
