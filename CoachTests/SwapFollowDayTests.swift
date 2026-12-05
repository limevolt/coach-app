// SwapFollowDayTests.swift — #160 : après un échange dans « Adapter », la fiche montre la séance qui occupe
// maintenant ce jour. Avant, elle restait sur la séance partie à un autre jour, et « Démarrer » lançait
// celle-là sur la montre (des côtes au lieu de la course classique). Données fictives uniquement.

import XCTest
@testable import Coach

@MainActor
final class SwapFollowDayTests: XCTestCase {
    private func run(_ id: String, _ title: String, _ date: String) -> PlannedSession {
        PlannedSession(id: id, date: date, time: nil, type: .run, title: title, notes: nil,
                       run: nil, strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
    }

    private func makeStore() throws -> PlanStore {
        let store = try IsolatedStore(self).store
        store.runSync = { _ in "ok" }
        addTeardownBlock { @MainActor in store.cancelScheduledRunSync() }
        store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-swap", version: 1, title: "Plan de démo",
                                  notes: nil, goals: nil,
                                  sessions: [run("hills", "Côtes ou escaliers", "2030-01-07"),
                                             run("easy", "Footing 45 min", "2030-01-09")])
        return store
    }

    // Le bug : « Course classique » avec « Échanger les jours » sur la séance de côtes.
    func testAfterASwapTheDayShowsTheClassicRun() async throws {
        let store = try makeStore()
        await store.adapt(slotId: "hills", to: .run, withoutEquipment: false, swap: true)
        let sessions = store.plan?.sessions ?? []
        XCTAssertEqual(sessions.first { $0.id == "easy" }?.date, "2030-01-07", "la course classique prend le jour")
        XCTAssertEqual(sessions.first { $0.id == "hills" }?.date, "2030-01-09", "les côtes partent à l'autre jour")
        // La fiche (et « Démarrer ») suit le jour : la course classique, pas les côtes.
        XCTAssertEqual(PlanStore.session(on: "2030-01-07", time: nil, preferring: "hills", in: sessions), "easy")
    }

    func testAfterACopyTheSameSessionStays() async throws {
        let store = try makeStore()
        await store.adapt(slotId: "hills", to: .run, withoutEquipment: false, swap: false)
        let sessions = store.plan?.sessions ?? []
        XCTAssertEqual(PlanStore.session(on: "2030-01-07", time: nil, preferring: "hills", in: sessions), "hills")
        XCTAssertEqual(sessions.first { $0.id == "hills" }?.title, "Footing 45 min")
    }

    func testSwapButtonAlsoFollowsTheDay() async throws {
        let store = try makeStore()
        await store.swap("hills", with: "easy")
        XCTAssertEqual(PlanStore.session(on: "2030-01-07", time: nil, preferring: "hills",
                                         in: store.plan?.sessions ?? []), "easy")
    }

    func testNothingLeftOnThatDay() {
        XCTAssertNil(PlanStore.session(on: "2030-01-08", time: nil, preferring: "hills",
                                       in: [run("hills", "Côtes", "2030-01-07")]))
    }

    func testPreferredSessionWinsWhenStillThere() {
        let both = [run("a", "Renfo", "2030-01-07"), run("hills", "Côtes", "2030-01-07")]
        XCTAssertEqual(PlanStore.session(on: "2030-01-07", time: nil, preferring: "hills", in: both), "hills")
    }
}
