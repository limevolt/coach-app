// AdaptRunKindTests.swift — « Adapter » : remplacer des escaliers par une course classique et l'inverse (#73).
// Données fictives uniquement.

import XCTest
@testable import Coach

final class AdaptRunKindTests: XCTestCase {
    private func run(_ id: String, _ title: String, _ date: String) -> PlannedSession {
        PlannedSession(id: id, date: date, time: nil, type: .run, title: title, notes: nil,
                       run: nil, strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
    }

    func testStairsAreRecognisedFromTheTitle() {
        XCTAssertTrue(run("a", "Escaliers en continu (parc)", "2030-01-07").isStairs)
        XCTAssertTrue(run("a", "Stair repeats", "2030-01-07").isStairs)
        XCTAssertTrue(run("a", "ESCALIER 10 montées", "2030-01-07").isStairs)
        XCTAssertFalse(run("a", "Footing 45 min", "2030-01-07").isStairs)
        XCTAssertEqual(run("a", "Escaliers en continu", "2030-01-07").activity, .stairs)
        XCTAssertEqual(run("a", "Footing 45 min", "2030-01-07").activity, .run)
    }

    // Revue #73 : « Côtes ou escaliers » (des côtes chez qui n'a pas d'escalier) n'est pas une vraie séance
    // d'escaliers : 2e choix pour « Escaliers », et remplaçable par une course classique.
    func testHillsOrStairsIsASecondChoiceForStairs() {
        let hills = run("h", "Côtes ou escaliers", "2030-01-07")
        XCTAssertFalse(hills.isStairs)
        XCTAssertTrue(hills.isHillsOrStairs)
        XCTAssertEqual(ActivityChoice.stairs.rank(hills), 1)
        XCTAssertEqual(ActivityChoice.stairs.rank(run("s", "Escaliers en continu", "2030-01-07")), 0)
        XCTAssertNil(ActivityChoice.run.rank(hills))
    }

    // Avant #73 : « Course » sur des escaliers = « rien ne change ».
    func testClassicRunAndStairsAreDifferentChoices() {
        let stairs = run("a", "Escaliers en continu", "2030-01-07")
        let easy = run("b", "Footing 45 min", "2030-01-09")
        XCTAssertNil(ActivityChoice.run.rank(stairs))
        XCTAssertNotNil(ActivityChoice.run.rank(easy))
        XCTAssertNotNil(ActivityChoice.stairs.rank(stairs))
        XCTAssertNil(ActivityChoice.stairs.rank(easy))
    }

    func testStairsLiveUnderTheRunTab() {
        XCTAssertEqual(ActivityChoice.tabs, [.run, .strength, .martial])
        XCTAssertEqual(ActivityChoice.stairs.tab, .run)
        XCTAssertEqual(ActivityChoice.runKinds.map(\.value), [.stairs, .run])
    }

    func testDefaultStairsSessionIsAStairsRun() {
        let made = DefaultSessions.make(.stairs, id: "x", date: "2030-01-07", time: nil)
        XCTAssertEqual(made.type, .run)
        XCTAssertTrue(made.isStairs)
        XCTAssertNotNil(made.run)
        XCTAssertFalse(DefaultSessions.make(.run, id: "x", date: "2030-01-07", time: nil).isStairs)
    }

    func testAdaptButtonForAnotherRun() {
        XCTAssertEqual(AdaptSessionView.buttonTitle(choice: .run, isSame: false, unchanged: false, noEquipment: false),
                       "Remplacer")
    }

    func testNotesUnderTheBlock() {
        XCTAssertEqual(AdaptSessionView.activityNotes(choice: .stairs, isSame: false, noEquipment: false, madeTitle: nil),
                       "Il faut un escalier.")
        XCTAssertEqual(AdaptSessionView.activityNotes(choice: .stairs, isSame: true, noEquipment: false, madeTitle: nil), "",
                       "pas de « il faut un escalier » quand la séance prévue reste")
        XCTAssertTrue(AdaptSessionView.activityNotes(choice: .stairs, isSame: false, noEquipment: false,
                                                     madeTitle: "Escaliers 30 min").contains("séance type (Escaliers 30 min)"))
    }

    // #82 : escaliers choisis pendant une alerte douleur : possible, mais le coach le déconseille.
    func testStairsWarningDuringAPainAlert() throws {
        let until = try XCTUnwrap(StrictDate.date("2030-01-20"))
        let alert = (zone: "knee", logId: "x", until: Date?.some(until))
        let text = AdaptSessionView.stairsWarning(choice: .stairs, date: StrictDate.date("2030-01-15"), alert: alert)
        XCTAssertTrue(try XCTUnwrap(text).hasPrefix("Genou : deuxième alerte en 14 jours. Le coach déconseille les escaliers jusqu'au"))
        XCTAssertNotNil(AdaptSessionView.stairsWarning(choice: .stairs, date: until, alert: alert), "dernier jour compris")
        XCTAssertNil(AdaptSessionView.stairsWarning(choice: .stairs, date: StrictDate.date("2030-01-21"), alert: alert))
        XCTAssertNil(AdaptSessionView.stairsWarning(choice: .run, date: StrictDate.date("2030-01-15"), alert: alert))
        XCTAssertNil(AdaptSessionView.stairsWarning(choice: .stairs, date: until, alert: nil))
    }

    // #82 : même fenêtre que le moteur, 14 jours entiers : l'heure des retours ne compte pas.
    @MainActor func testPainAlertCountsWholeDays() throws {
        let store = try IsolatedStore(self).store
        func log(_ date: String, hour: Double) throws -> SessionLog {
            let day = try XCTUnwrap(StrictDate.date(date))
            var l = SessionLog(id: UUID(), sessionId: date, completedAt: day.addingTimeInterval(hour * 3_600), rpe: 6)
            l.pain = SessionPain(zone: "knee", marked: false)
            return l
        }
        store.logs = [try log("2030-01-02", hour: 10), try log("2030-01-16", hour: 18)]
        XCTAssertEqual(store.painAlert(now: try XCTUnwrap(StrictDate.date("2030-01-17")))?.zone, "knee")
        store.logs = [try log("2030-01-01", hour: 23), try log("2030-01-16", hour: 1)]
        XCTAssertNil(store.painAlert(now: try XCTUnwrap(StrictDate.date("2030-01-17"))), "15 jours avant")
    }

    // #82 : l'alerte dure jusqu'à la date annoncée, même après une autre douleur.
    @MainActor func testPainAlertLastsUntilTheAnnouncedDay() throws {
        let store = try IsolatedStore(self).store
        func log(_ date: String, _ zone: String) throws -> SessionLog {
            var l = SessionLog(id: UUID(), sessionId: date, completedAt: try XCTUnwrap(StrictDate.date(date)), rpe: 6)
            l.pain = SessionPain(zone: zone, marked: false)
            return l
        }
        func zone(_ now: String) throws -> String? { store.painAlert(now: try XCTUnwrap(StrictDate.date(now)))?.zone }
        // Lundi 7 janvier 2030 : deuxième alerte au genou ; fin annoncée le dimanche 20.
        store.logs = [try log("2030-01-02", "knee"), try log("2030-01-07", "knee")]
        XCTAssertEqual(try zone("2030-01-07"), "knee")
        XCTAssertEqual(try zone("2030-01-15"), "knee", "plus de 7 jours après")
        XCTAssertEqual(try zone("2030-01-20"), "knee", "dernier dimanche")
        XCTAssertNil(try zone("2030-01-21"))
        store.logs.append(try log("2030-01-09", "shoulder"))
        XCTAssertEqual(try zone("2030-01-10"), "knee", "une autre douleur n'efface pas l'alerte")
        store.logs = [try log("2030-01-07", "knee"), try log("2030-01-08", "shoulder")]
        XCTAssertNil(try zone("2030-01-09"))
    }

    func testNoDoublePeriodAfterAnAbbreviatedMonth() {
        XCTAssertEqual("mercredi 25 nov.".endingSentence, "mercredi 25 nov.")
        XCTAssertEqual("mercredi 25 mai".endingSentence, "mercredi 25 mai.")
    }
}

@MainActor
final class AdaptRunKindStoreTests: XCTestCase {
    private func makeStore() throws -> PlanStore {
        let store = try IsolatedStore(self).store
        store.runSync = { _ in "ok" }
        addTeardownBlock { @MainActor in store.cancelScheduledRunSync() }
        func run(_ id: String, _ title: String, _ date: String) -> PlannedSession {
            PlannedSession(id: id, date: date, time: nil, type: .run, title: title, notes: nil,
                           run: nil, strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
        }
        store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-kind", version: 1, title: "Plan de démo",
                                  notes: nil, goals: nil,
                                  sessions: [run("stairs", "Escaliers en continu", "2030-01-07"),
                                             run("easy", "Footing 45 min", "2030-01-09")])
        return store
    }

    func testStairsReplacedByTheClosestClassicRun() async throws {
        let store = try makeStore()
        guard let slot = store.plan?.sessions.first(where: { $0.id == "stairs" }) else { return XCTFail() }
        XCTAssertEqual(store.contentSource(for: slot, choice: .run)?.id, "easy")
        await store.adapt(slotId: "stairs", to: .run, withoutEquipment: true, swap: false)
        let replaced = store.plan?.sessions.first { $0.id == "stairs" }
        XCTAssertEqual(replaced?.title, "Footing 45 min")
        XCTAssertEqual(replaced?.date, "2030-01-07")
        XCTAssertNil(replaced?.equipment, "« sans matériel » ne concerne que le renfo")
    }

    // Revue #73 : escaliers choisis sur une séance d'escaliers = rien ne change.
    func testStairsOnAStairsSessionIsTheSameSession() throws {
        let store = try makeStore()
        guard let slot = store.plan?.sessions.first(where: { $0.id == "stairs" }) else { return XCTFail() }
        XCTAssertEqual(store.contentSource(for: slot, choice: .stairs)?.id, "stairs")
    }

    func testClassicRunReplacedByStairs() async throws {
        let store = try makeStore()
        await store.adapt(slotId: "easy", to: .stairs, withoutEquipment: false, swap: false)
        let replaced = store.plan?.sessions.first { $0.id == "easy" }
        XCTAssertTrue(replaced?.isStairs ?? false)
        XCTAssertEqual(replaced?.date, "2030-01-09")
    }
}
