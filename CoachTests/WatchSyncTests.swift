// WatchSyncTests.swift — montre à jour sans bouton (#107). Données fictives uniquement.

import XCTest
@testable import Coach

@MainActor
final class WatchSyncTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_900_000_000)

    private func context(at date: Date, start: StartRequest? = nil) -> [String: Any] {
        PhoneConnectivity.context(sessions: Data("[]".utf8), timers: Data("[]".utf8), doneIds: ["demo"],
                                  resetAt: nil, start: start, now: date)
    }

    // Avant #107 : un plan inchangé redonnait exactement le même contenu, et une montre réinstallée
    // pouvait rester sans plan.
    func testEachSendIsNew() {
        let first = context(at: now)["sentAt"] as? Double
        let second = context(at: now.addingTimeInterval(1))["sentAt"] as? Double
        XCTAssertNotNil(first)
        XCTAssertNotEqual(first, second)
    }

    func testRecentStartRequestIsKept() {
        let request = StartRequest(id: "demo", isTimer: false, sentAt: now.addingTimeInterval(-60))
        XCTAssertNotNil(context(at: now, start: request)["start"], "« Démarrer » récent : toujours envoyé")
        let old = StartRequest(id: "demo", isTimer: false, sentAt: now.addingTimeInterval(-3600))
        XCTAssertNil(context(at: now, start: old)["start"], "ancienne demande : plus envoyée")
    }

    // Ouverture de la montre : plusieurs demandes rapprochées = un seul envoi.
    func testCloseRequestsAreAnsweredOnce() {
        XCTAssertTrue(PlanStore.shouldAnswerWatch(last: nil, now: now))
        XCTAssertFalse(PlanStore.shouldAnswerWatch(last: now, now: now.addingTimeInterval(3)))
        XCTAssertTrue(PlanStore.shouldAnswerWatch(last: now, now: now.addingTimeInterval(PlanStore.watchAnswerInterval)))
        XCTAssertTrue(PlanStore.shouldAnswerWatch(last: now, now: now.addingTimeInterval(-60)), "horloge reculée : on répond")
    }

    // #190 : tout le plan dépassait la taille permise par WatchConnectivity ; la montre gardait un vieux plan.
    private func bigPlan() throws -> [PlannedSession] {
        let today = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!
        var profile = AthleteProfile()
        profile.gymEquipment = Equipment.fullGym
        let s = PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive",
                             objective: .event(name: "Course fictive", date: "2030-06-30"),
                             modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength),
                                       ModuleChoice(module: .martialCross)],
                             principal: .run, trainingDays: [1, 2, 3, 4, 5, 6], sessionMinutes: 60,
                             gymDays: [2, 4], startLevel: .health, startDate: "2030-01-07")
        return try PlanGenerator(settings: s, profile: profile).generate(today: today).plan.sessions.map(\.effective)
    }

    func testWatchPayloadFitsWatchConnectivity() throws {
        let sessions = try bigPlan()
        let full = try Coding.compactEncoder.encode(sessions)
        // Un jour avec un martial cross, trois semaines après le début.
        let first = sessions.compactMap(\.dayStart).min()!
        let day = try XCTUnwrap(sessions.first { $0.type == .circuit && $0.dayStart! > first.addingTimeInterval(20 * 86_400) })
        let today = try XCTUnwrap(day.startDate)
        let packed = try XCTUnwrap(PlanStore.watchSessionsPayload(sessions, today: today, keeping: nil))
        print("Plan complet : \(full.count) octets ; envoyé à la montre : \(packed.count) octets")
        // Diagnostic de #190 : le plan complet ne passait pas dans WatchConnectivity (environ 65 Ko).
        XCTAssertGreaterThan(full.count, 65_000, "plan complet")
        XCTAssertLessThanOrEqual(packed.count, WatchPayload.maxBytes)
        let back = try Coding.decoder.decode([PlannedSession].self, from: XCTUnwrap(WatchPayload.unpack(packed)))
        XCTAssertTrue(back.contains { $0.id == day.id }, "la séance du jour part toujours")
    }

    func testTooBigFallsBackToToday() throws {
        let sessions = try bigPlan()
        let first = sessions.compactMap(\.dayStart).min()!
        let day = try XCTUnwrap(sessions.first { $0.dayStart! > first.addingTimeInterval(20 * 86_400) })
        let today = try XCTUnwrap(day.startDate)
        let packed = try XCTUnwrap(PlanStore.watchSessionsPayload(sessions, today: today, keeping: nil, maxBytes: 1))
        let back = try Coding.decoder.decode([PlannedSession].self, from: XCTUnwrap(WatchPayload.unpack(packed)))
        XCTAssertTrue(back.contains { $0.id == day.id })
        XCTAssertTrue(back.allSatisfy { $0.dayStart! <= day.dayStart! }, "rien après aujourd'hui")
    }

    func testWindowKeepsUsefulDaysAndRequestedSession() throws {
        let sessions = try bigPlan()
        let today = sessions.compactMap(\.startDate).min()!.addingTimeInterval(21 * 86_400)
        let far = try XCTUnwrap(sessions.last)
        let list = WatchPayload.window(sessions, today: today, keep: far.id)
        let start = Calendar.current.startOfDay(for: today)
        for s in list where s.id != far.id {
            let days = Calendar.current.dateComponents([.day], from: start, to: s.dayStart!).day!
            XCTAssertTrue((-WatchPayload.daysBefore...WatchPayload.daysAfter).contains(days), "\(days) jours")
        }
        XCTAssertTrue(list.contains { $0.id == far.id }, "la séance demandée par « Démarrer » part toujours")
        XCTAssertLessThan(list.count, sessions.count)
    }
}
