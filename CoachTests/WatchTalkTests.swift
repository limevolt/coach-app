// WatchTalkTests.swift — question du coach sur la montre (#290) et course menée par Coach en direct (#244). Données fictives.

import XCTest
@testable import Coach

@MainActor
final class WatchTalkTests: XCTestCase {
    // MARK: Zones

    // FC max 200, repos 50 : zones à 140, 155, 170 et 185.
    func testZonesUseTheRestingHeartRate() {
        XCTAssertEqual([90, 139, 141, 156, 171, 186, 210].map { HeartZone.of($0, max: 200, rest: 50) }, [1, 1, 2, 3, 4, 5, 5])
        XCTAssertNil(HeartZone.of(150, max: nil), "FC max inconnue : pas de zone, donc pas d'alerte")
        XCTAssertNil(HeartZone.of(0, max: 200))
    }

    // Repos inconnu : un footing facile n'est « trop haut » que vers 80 % de la FC max.
    func testEasyRunIsNotTooHighWithoutARestingRate() {
        XCTAssertEqual(HeartZone.of(0.78 * 190, max: 190), 2)
        XCTAssertEqual(HeartZone.of(0.81 * 190, max: 190), 3)
    }

    // « Rincé » compte comme trop dur pour le coach, « Costaud » comme prévu : jamais une séance plus dure ensuite.
    func testFeelingsOnTheScaleOfTheCoach() {
        XCTAssertEqual(Feeling.allCases.map { $0.effort(challenge: false) }, [2, 7, 10])
        XCTAssertEqual(Feeling.empty.effort(challenge: true), 9)
    }

    // MARK: Course en direct

    private func live(_ id: String, since: Date, ended: Bool = false) throws -> Data {
        try JSONEncoder().encode(RunLive(sessionId: id, label: "Fraction 3 sur 6", value: "240", unit: "mètres restants", line: "",
                                         meters: 3200, activeSince: since, ended: ended))
    }

    /// L'iPhone compte seul, à la seconde ; en pause et pour une distance, le chiffre de la montre.
    func testPhoneCountsTheStepByItself() {
        let t0 = Date.now
        func live(ends: Date? = nil, began: Date? = nil, paused: Date? = nil) -> RunLive {
            RunLive(sessionId: "a", label: "Échauffement", value: "9:59", unit: "restant", line: "", meters: 0, activeSince: t0,
                    pausedAt: paused, stepEnds: ends, stepBegan: began)
        }
        let ends = t0.addingTimeInterval(60)
        XCTAssertEqual(live(ends: ends).value(at: t0.addingTimeInterval(1)), "0:59")
        XCTAssertEqual(live(ends: ends).value(at: t0.addingTimeInterval(2)), "0:58")
        XCTAssertEqual(live(ends: ends).value(at: t0.addingTimeInterval(70)), "0:00", "l'étape suivante n'est pas encore arrivée")
        XCTAssertEqual(live(began: t0).value(at: t0.addingTimeInterval(5)), "0:05")
        XCTAssertEqual(live(ends: ends, paused: t0).value(at: t0.addingTimeInterval(5)), "9:59")
        XCTAssertEqual(live().value(at: t0), "9:59")
    }

    func testLiveRunOpensThePageThenFades() throws {
        let run = RunInProgress(defaults: nil), t0 = Date.now
        run.receiveLive(try live("a", since: t0), now: t0)
        XCTAssertEqual(run.sessionId(at: t0), "a", "iPhone ouvert en cours de route")
        XCTAssertEqual(run.liveRun("a", at: t0)?.value, "240")
        XCTAssertNil(run.liveRun("b", at: t0))
        XCTAssertNil(run.liveRun("a", at: t0.addingTimeInterval(RunInProgress.liveLifetime)), "sans nouvelle : plus de chiffres")
        XCTAssertEqual(run.sessionId(at: t0.addingTimeInterval(60)), "a", "la course, elle, continue")
    }

    func testEndOfALiveRunIsFinalEvenWithALateMessage() throws {
        let run = RunInProgress(defaults: nil), t0 = Date.now
        run.receiveLive(try live("a", since: t0), now: t0)
        run.receiveLive(try live("a", since: t0, ended: true), now: t0.addingTimeInterval(60))
        XCTAssertNil(run.sessionId(at: t0.addingTimeInterval(61)))
        run.receiveLive(try live("a", since: t0), now: t0.addingTimeInterval(62))
        XCTAssertNil(run.sessionId(at: t0.addingTimeInterval(62)))
    }

    /// Course écrite par Coach : relue comme une autre. Renfo écrit par Coach : son journal suffit.
    func testOnlyRunsWrittenByCoachAreReadBack() {
        func activity(_ kind: String) -> HealthActivity {
            HealthActivity(id: kind, start: .now, end: .now, kind: kind, durationSec: 60, distanceKm: nil, avgHR: nil,
                           sourceName: "Coach", sourceBundleId: "com.demo.coach.watch")
        }
        XCTAssertFalse(activity("running").isWrittenByCoach("com.demo.coach"))
        XCTAssertTrue(activity("strength").isWrittenByCoach("com.demo.coach"))
        XCTAssertFalse(activity("strength").isWrittenByCoach(nil))
    }

    // MARK: Question du coach

    private func store(offset: Int) throws -> (IsolatedStore, PlannedSession) {
        let isolated = try IsolatedStore(self)
        let day = Calendar.current.date(byAdding: .day, value: offset, to: .now) ?? .now
        let session = PlannedSession(id: "a", date: Day.key(day), time: nil, type: .run, title: "Footing démo", notes: nil, run: nil,
                                     strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
        isolated.store.runSync = { _ in "ok" }
        isolated.store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-montre", version: 1, title: "Démo", notes: nil, goals: nil, sessions: [session])
        addTeardownBlock { @MainActor in isolated.store.cancelScheduledRunSync() }
        return (isolated, session)
    }

    func testMissedSessionIsAskedOnTheWatchAndSkippedFromIt() async throws {
        let (isolated, _) = try store(offset: -1)
        let store = isolated.store
        XCTAssertNil(store.watchAsk(), "rien à demander")
        store.editThread { $0.post("Course hier : pas faite.", event: "manquee-a", step: .missed("a"), at: .now) }
        let ask = try XCTUnwrap(store.watchAsk())
        XCTAssertLessThanOrEqual(ask.replies.count, 3)
        XCTAssertEqual(ask.replies.last, "On la saute")
        XCTAssertEqual(store.watchExtras().ask, ask)

        await store.answerFromWatch(.init(id: "autre", reply: "On la saute"))
        XCTAssertNotNil(store.watchAsk(), "réponse à une ancienne question : ignorée")
        await store.answerFromWatch(.init(id: ask.id, reply: "On la saute"))
        XCTAssertNil(store.watchAsk())
        let count = store.thread.messages.count
        await store.answerFromWatch(.init(id: ask.id, reply: "On la saute"))
        XCTAssertEqual(store.thread.messages.count, count, "reçue deux fois : une seule réponse")
    }

    func testMovingFromTheWatchChangesThePlan() async throws {
        let (isolated, session) = try store(offset: -1)
        let store = isolated.store
        store.editThread { $0.post("Course hier : pas faite.", event: "manquee-a", step: .missed("a"), at: .now) }
        let ask = try XCTUnwrap(store.watchAsk())
        guard ask.replies.count > 1 else { return XCTFail("aucun jour proposé") }
        await store.answerFromWatch(.init(id: ask.id, reply: ask.replies[0]))
        XCTAssertNotEqual(store.plan?.sessions.first?.date, session.date)
    }

    // « Demain » touché hier soir reste le même jour quand la réponse arrive le lendemain.
    func testAnswerKeepsTheDayOfTheQuestion() async throws {
        let (isolated, _) = try store(offset: -2)
        let store = isolated.store, cal = Calendar.current
        let asked = try XCTUnwrap(cal.date(byAdding: .day, value: -1, to: .now))
        store.editThread { $0.post("Course : pas faite.", event: "manquee-a", step: .missed("a"), at: asked) }
        let ask = try XCTUnwrap(store.watchAsk(now: asked))
        XCTAssertEqual(ask.day, cal.startOfDay(for: asked))
        let label = store.chat(now: asked).dayName(Day.key(.now))
        guard ask.replies.contains(label) else { return XCTFail("aujourd'hui n'est pas proposé") }
        await store.answerFromWatch(.init(id: ask.id, reply: label, day: ask.day))
        XCTAssertEqual(store.plan?.sessions.first?.date, Day.key(.now))
    }

    // Journal de la montre : noté à la fin, puis complété ; rien n'est effacé.
    func testWatchLogCompletesTheKnownOne() async throws {
        let (isolated, _) = try store(offset: 0)
        let store = isolated.store, id = UUID()
        func log(_ id: UUID, rpe: Int?, note: String? = nil) -> SessionLog {
            SessionLog(id: id, sessionId: "a", completedAt: .now, rpe: rpe, note: note, sets: nil, title: "Démo", kind: nil)
        }
        store.receiveWatchLog(log(id, rpe: nil))
        XCTAssertTrue(store.isDone("a"))
        XCTAssertNil(store.log(for: "a")?.rpe)
        store.receiveWatchLog(log(id, rpe: 7, note: "démo"))
        store.receiveWatchLog(log(id, rpe: nil))
        store.receiveWatchLog(log(UUID(), rpe: nil))
        XCTAssertEqual(store.logs.count, 1)
        XCTAssertEqual(store.log(for: "a")?.rpe, 7)
        XCTAssertEqual(store.log(for: "a")?.note, "démo")
    }

    func testExtrasTravelWithThePlanAndTheTrialIsOffAtFirst() throws {
        let (isolated, _) = try store(offset: 0)
        XCTAssertFalse(isolated.store.watchExtras().coachLeadsRuns)
        let sent = PhoneConnectivity.context(sessions: Data(), doneIds: [], resetAt: nil,
                                             extras: WatchExtras(coachLeadsRuns: true, minutes: ["a": 30]), start: nil, now: .now)
        let data = try XCTUnwrap(sent[WatchExtras.messageKey] as? Data)
        XCTAssertEqual(try JSONDecoder().decode(WatchExtras.self, from: data), WatchExtras(coachLeadsRuns: true, minutes: ["a": 30]))
    }

    /// Une longue étape facile : l'iPhone a des nouvelles même si sa demande s'est perdue, avant de cacher les chiffres.
    @MainActor
    func testRunFiguresKeepComingWithoutARequest() {
        let t0 = Date(timeIntervalSince1970: 1_900_000_000)
        XCTAssertTrue(RunLive.isDue(sentAt: nil, watching: false, now: t0))
        XCTAssertFalse(RunLive.isDue(sentAt: t0, watching: false, now: t0.addingTimeInterval(1)))
        XCTAssertTrue(RunLive.isDue(sentAt: t0, watching: true, now: t0.addingTimeInterval(1)))
        XCTAssertTrue(RunLive.isDue(sentAt: t0, watching: false, now: t0.addingTimeInterval(RunLive.heartbeat)))
        XCTAssertLessThan(RunLive.heartbeat * 2, RunInProgress.liveLifetime, "un envoi perdu ne cache rien")
    }
}
