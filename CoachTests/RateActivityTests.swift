// RateActivityTests.swift — ressenti noté sur la page d'une activité Santé reliée à une séance du plan :
// même effet que sur l'accueil, le coach adapte la suite (B2, #44, #154). Données fictives.

import XCTest
@testable import Coach

@MainActor
final class RateActivityTests: XCTestCase {
    private func day(_ d: Int, hour: Int = 10) -> Date {
        Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: d, hour: hour)) ?? .distantFuture
    }

    private func session(_ id: String, _ type: SessionType, _ title: String, _ date: String) -> PlannedSession {
        PlannedSession(id: id, date: date, time: nil, type: type, title: title, notes: nil,
                       run: nil, strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
    }

    /// Deux footings démo, puis une séance dure ; le 2e footing est enregistré par une autre app (reliée seule).
    private func makeStore() throws -> (PlanStore, HealthActivity) {
        let store = try IsolatedStore(self).store
        store.runSync = { _ in "ok" }
        addTeardownBlock { @MainActor in store.cancelScheduledRunSync() }
        store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-ressenti", version: 1, title: "Plan de démo",
                                  notes: nil, goals: nil,
                                  sessions: [session("easy-1", .run, "Footing démo", "2030-03-04"),
                                             session("easy-2", .run, "Footing démo", "2030-03-05"),
                                             session("hard", .circuit, "Circuit démo", "2030-03-07")])
        let activity = HealthActivity(id: "a-demo", start: day(5), end: day(5).addingTimeInterval(2400),
                                      kind: "running", durationSec: 2400, distanceKm: 6, avgHR: nil,
                                      sourceName: "Exercice", sourceBundleId: "demo.exercice")
        store.setHealthActivitiesForTesting([activity])
        return (store, activity)
    }

    private func firstHardFootingDone(_ store: PlanStore) async throws {
        let first = try XCTUnwrap(store.plan?.sessions.first { $0.id == "easy-1" })
        await store.saveFeedback(for: first, rpe: 9, note: "", completedAt: day(4))
    }

    func testRatingFromTheActivityPageAdaptsThePlan() async throws {
        let (store, activity) = try makeStore()
        try await firstHardFootingDone(store)
        XCTAssertEqual(store.healthLinks.bySession["easy-2"]?.kind, .auto, "footing relié tout seul")

        await store.rateActivity(9, for: activity)

        XCTAssertEqual(store.log(for: "easy-2")?.rpe, 9, "un retour de séance, comme sur l'accueil")
        XCTAssertEqual(store.activityChoices.efforts[activity.id], 9, "affiché aussi sur la page de l'activité")
        XCTAssertEqual(store.plan?.sessions.first { $0.id == "hard" }?.coachNote,
                       "Allégée par le coach (deux séances trop dures)")
    }

    func testRatingFromHomeAdaptsThePlanTheSameWay() async throws {
        let (store, _) = try makeStore()
        try await firstHardFootingDone(store)
        let second = try XCTUnwrap(store.plan?.sessions.first { $0.id == "easy-2" })

        await store.rateDone(second, effort: 9)

        XCTAssertEqual(store.plan?.sessions.first { $0.id == "hard" }?.coachNote,
                       "Allégée par le coach (deux séances trop dures)")
    }

    func testRatingAnExtraActivityOnlyStoresItsEffort() async throws {
        let (store, _) = try makeStore()
        let extra = HealthActivity(id: "a-extra", start: day(6), end: day(6).addingTimeInterval(1800),
                                   kind: "squash", durationSec: 1800, distanceKm: nil, avgHR: nil,
                                   sourceName: "Exercice", sourceBundleId: "demo.exercice")
        store.setHealthActivitiesForTesting([extra])

        await store.rateActivity(6, for: extra)

        XCTAssertEqual(store.activityChoices.efforts[extra.id], 6)
        XCTAssertTrue(store.logs.isEmpty, "pas de retour de séance pour un sport en plus")
    }
}

@MainActor
final class RateActivitySyncTests: XCTestCase {
    // Relecture CodeRabbit (#156) : le ressenti changé sur l'accueil suit aussi sur la page de l'activité.
    func testHomeRatingUpdatesTheActivityPage() async throws {
        let store = try IsolatedStore(self).store
        store.runSync = { _ in "ok" }
        addTeardownBlock { @MainActor in store.cancelScheduledRunSync() }
        let start = Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: 5, hour: 10)) ?? .distantFuture
        store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-sync", version: 1, title: "Plan de démo",
                                  notes: nil, goals: nil,
                                  sessions: [PlannedSession(id: "easy", date: "2030-03-05", time: nil, type: .run,
                                                            title: "Footing démo", notes: nil, run: nil, strength: nil,
                                                            circuit: nil, equipment: nil, originalDate: nil, replaces: nil)])
        let activity = HealthActivity(id: "a-demo", start: start, end: start.addingTimeInterval(2400),
                                      kind: "running", durationSec: 2400, distanceKm: 6, avgHR: nil,
                                      sourceName: "Exercice", sourceBundleId: "demo.exercice")
        store.setHealthActivitiesForTesting([activity])

        await store.rateActivity(4, for: activity)
        XCTAssertEqual(store.absorbedSession(for: activity.id)?.id, "easy", "toujours rattachée après la notation")
        let session = try XCTUnwrap(store.plan?.sessions.first)
        await store.rateDone(session, effort: 8)

        XCTAssertEqual(store.log(for: "easy")?.rpe, 8)
        XCTAssertEqual(store.activityChoices.efforts[activity.id], 8)
    }

    // Relecture CodeRabbit (#156) : échéances comptées depuis le départ, pas les unes après les autres.
    func testHealthRereadsAreCountedFromTheStart() {
        let start = ContinuousClock.now
        XCTAssertEqual(PlanView.healthRereads(from: start).map { start.duration(to: $0) },
                       [.seconds(15), .seconds(45), .seconds(120)])
    }
}
