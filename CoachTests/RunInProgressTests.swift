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

    /// Envoyée à la montre : rien ne court tant que « Commencer » n'y est pas touché.
    func testLaunchedFromThePhoneWaitsForTheWatch() throws {
        let run = RunInProgress(defaults: nil)
        let t0 = Date(timeIntervalSinceReferenceDate: 900_000_000)
        run.start("demo-run", at: t0, waiting: true)
        XCTAssertTrue(run.isWaiting("demo-run"))
        XCTAssertNil(run.sessionId(at: t0.addingTimeInterval(RunInProgress.waitingLifetime + 1)), "jamais commencée")
        let token = run.openToken
        try run.receive(message("demo-run", t0.addingTimeInterval(40)), now: t0.addingTimeInterval(41))
        XCTAssertFalse(run.isWaiting("demo-run"))
        XCTAssertEqual(run.state?.startedAt, t0.addingTimeInterval(40))
        XCTAssertEqual(run.openToken, token, "la page passe toute seule à la course")
    }

    private func live(_ since: Date, sentAt: Date?) throws -> Data {
        try JSONEncoder().encode(RunLive(sessionId: "demo-run", label: "Footing", value: "30:00", unit: "restant", line: "", meters: 500,
                                         activeSince: since, sentAt: sentAt))
    }

    /// Le départ s'est perdu : les chiffres disent aussi que la course a commencé. Livrés en retard, ils ne sont pas montrés.
    func testFiguresStartTheRunAndStaleOnesAreNotShown() throws {
        let run = RunInProgress(defaults: nil)
        let t0 = Date(timeIntervalSinceReferenceDate: 900_000_000), now = t0.addingTimeInterval(300)
        run.start("demo-run", at: t0, waiting: true)
        try run.receiveLive(live(t0.addingTimeInterval(30), sentAt: now.addingTimeInterval(-60)), now: now)
        XCTAssertFalse(run.isWaiting("demo-run"))
        XCTAssertNil(run.liveRun("demo-run", at: now))
        try run.receiveLive(live(t0.addingTimeInterval(30), sentAt: now.addingTimeInterval(-2)), now: now)
        XCTAssertNotNil(run.liveRun("demo-run", at: now))
        let other = RunInProgress(defaults: nil)
        try other.receiveLive(live(t0, sentAt: now.addingTimeInterval(-600)), now: now)
        XCTAssertNil(other.state, "de vieux chiffres n'ouvrent rien")
        // Le chemin lent livre après le chemin rapide.
        try run.receiveLive(live(t0.addingTimeInterval(30), sentAt: now.addingTimeInterval(-9)), now: now)
        XCTAssertEqual(run.liveAt, now.addingTimeInterval(-2), "les chiffres ne reculent pas")
    }

    /// « Commencer » touché sur la montre avant que l'envoi de l'iPhone soit fini.
    func testAlreadyStartedOnTheWatchIsNotWaiting() throws {
        let run = RunInProgress(defaults: nil)
        let t0 = Date(timeIntervalSinceReferenceDate: 900_000_000)
        try run.receive(message("demo-run", t0.addingTimeInterval(3)), now: t0.addingTimeInterval(4))
        run.start("demo-run", at: t0, waiting: true)
        XCTAssertFalse(run.isWaiting("demo-run"))
    }

    func testAbandonedRunIsTold() throws {
        let run = RunInProgress(defaults: nil)
        var told: String?
        run.onAbandoned = { told = $0 }
        var last = RunLive(sessionId: "demo-run", label: "", value: "", unit: "", line: "", meters: 0, activeSince: .now, ended: true)
        try run.receiveLive(JSONEncoder().encode(last))
        XCTAssertNil(told)
        last.abandoned = true
        try run.receiveLive(JSONEncoder().encode(last))
        XCTAssertEqual(told, "demo-run")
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
