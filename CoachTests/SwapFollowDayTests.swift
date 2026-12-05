// SwapFollowDayTests.swift — #160 : après un échange dans « Adapter », la fiche montre la séance qui occupe
// maintenant ce jour. Avant, elle restait sur la séance partie à un autre jour, et « Démarrer » lançait
// celle-là sur la montre (des côtes au lieu de la course classique). Données fictives uniquement.

import XCTest
@testable import Coach

@MainActor
final class SwapFollowDayTests: XCTestCase {
    private func session(_ id: String, _ title: String, _ date: String, _ type: SessionType = .run) -> PlannedSession {
        PlannedSession(id: id, date: date, time: nil, type: type, title: title, notes: nil,
                       run: nil, strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
    }

    private func makeStore(_ sessions: [PlannedSession]) throws -> PlanStore {
        let store = try IsolatedStore(self).store
        store.runSync = { _ in "ok" }
        addTeardownBlock { @MainActor in store.cancelScheduledRunSync() }
        store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-swap", version: 1, title: "Plan de démo",
                                  notes: nil, goals: nil, sessions: sessions)
        return store
    }

    private func date(_ store: PlanStore, _ id: String) -> String? {
        store.plan?.sessions.first { $0.id == id }?.date
    }

    // Le bug : « Course classique » avec « Échanger les jours » sur la séance de côtes. Un renfo le même jour,
    // placé avant dans le plan, ne doit pas prendre la fiche (relecture).
    func testAfterASwapTheSheetShowsTheClassicRun() async throws {
        let store = try makeStore([session("strength", "Renfo", "2030-01-07", .strength),
                                   session("hills", "Côtes ou escaliers", "2030-01-07"),
                                   session("easy", "Footing 45 min", "2030-01-09")])
        let shown = await store.adapt(slotId: "hills", to: .run, withoutEquipment: false, swap: true)
        XCTAssertEqual(shown, "easy", "la fiche (et « Démarrer ») passe à la course classique")
        XCTAssertEqual(date(store, "easy"), "2030-01-07")
        XCTAssertEqual(date(store, "hills"), "2030-01-09")
    }

    func testAfterACopyTheSameSessionStays() async throws {
        let store = try makeStore([session("hills", "Côtes ou escaliers", "2030-01-07"),
                                   session("easy", "Footing 45 min", "2030-01-09")])
        let shown = await store.adapt(slotId: "hills", to: .run, withoutEquipment: false, swap: false)
        XCTAssertEqual(shown, "hills")
        XCTAssertEqual(store.plan?.sessions.first { $0.id == "hills" }?.title, "Footing 45 min")
    }

    // « Revenir » après un échange : la fiche montre la séance qui retrouve ce jour.
    func testRevertAfterASwapShowsTheSessionBackOnThatDay() async throws {
        let store = try makeStore([session("hills", "Côtes ou escaliers", "2030-01-07"),
                                   session("easy", "Footing 45 min", "2030-01-09")])
        await store.adapt(slotId: "hills", to: .run, withoutEquipment: false, swap: true)
        XCTAssertEqual(store.shownAfterRevert("easy", date: "2030-01-07"), "hills")
        await store.revert("easy")
        XCTAssertEqual(date(store, "hills"), "2030-01-07")
    }

    // « Revenir » sur une séance déplacée : elle repart à son jour, la fiche la suit (pas d'autre séance du jour).
    func testRevertAfterAMoveKeepsTheSameSession() async throws {
        let store = try makeStore([session("easy", "Footing 45 min", "2030-01-09"),
                                   session("strength", "Renfo", "2030-01-08", .strength)])
        await store.move("easy", to: "2030-01-08")
        XCTAssertEqual(store.shownAfterRevert("easy", date: "2030-01-08"), "easy")
    }

    // Plan importé : « Côtes 8 × 1 min » (sans « escaliers ») n'est pas une course classique ; « Course classique »
    // la remplace vraiment au lieu de garder ses intervalles.
    func testHillsOnlyTitleIsNotAClassicRun() async throws {
        let store = try makeStore([session("hills", "Côtes 8 × 1 min", "2030-01-07"),
                                   session("easy", "Footing 45 min", "2030-01-09")])
        guard let slot = store.plan?.sessions.first(where: { $0.id == "hills" }) else { return XCTFail() }
        XCTAssertTrue(slot.isHills)
        XCTAssertEqual(store.contentSource(for: slot, choice: .run)?.id, "easy")
        let shown = await store.adapt(slotId: "hills", to: .run, withoutEquipment: false, swap: true)
        XCTAssertEqual(shown, "easy")
        XCTAssertFalse(session("x", "Footing à côté du parc", "2030-01-07").isHills)
        XCTAssertTrue(session("x", "La côte — 8 × 1 min", "2030-01-07").isHills, "« La côte » est une côte")
        XCTAssertFalse(session("x", "Footing 45 min", "2030-01-07").isHills)
    }
}
