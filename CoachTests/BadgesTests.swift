// BadgesTests.swift — les badges (#220) : catalogue, calcul, séries, et ce qui reste d'un plan à l'autre. Données fictives.

import XCTest
@testable import Coach

final class BadgesTests: XCTestCase {
    private let cal = Calendar.current

    private func date(_ day: String, _ hour: Int = 10) -> Date { PlanDate.date(day)!.addingTimeInterval(Double(hour) * 3_600) }

    private func activity(_ day: String, _ hour: Int = 10, kind: String = "running", minutes: Double = 60, km: Double? = nil,
                          id: String? = nil) -> HealthActivity {
        let start = date(day, hour)
        return HealthActivity(id: id ?? "\(kind)-\(day)-\(hour)", start: start, end: start.addingTimeInterval(minutes * 60), kind: kind,
                              durationSec: minutes * 60, distanceKm: km, avgHR: nil, sourceName: "Démo", sourceBundleId: "demo.app")
    }

    private func reached(_ facts: BadgeFacts) -> [String: String] {
        BadgeEngine.reached(BadgeEngine.timeline(facts), facts: facts)
    }

    // MARK: Catalogue

    func testCatalogHas200UniqueBadgesWithASymbol() {
        XCTAssertEqual(BadgeCatalog.all.count, 200)
        XCTAssertEqual(BadgeCatalog.byId.count, 200)
        XCTAssertEqual(Set(BadgeCatalog.all.map(\.name)).count, 200, "deux badges ne portent pas le même nom")
        XCTAssertEqual(BadgeCatalog.families.count, BadgeFamily.ID.allCases.count)
        for badge in BadgeCatalog.all {
            XCTAssertFalse(badge.phrase.isEmpty)
            if !badge.symbol.hasPrefix("fig.") { XCTAssertNotNil(UIImage(systemName: badge.symbol), badge.symbol) }
        }
        for family in BadgeCatalog.families {
            XCTAssertEqual(family.badges.map(\.target), family.badges.map(\.target).sorted())
            XCTAssertEqual(family.badges.map(\.finish), family.badges.map(\.finish).sorted(), "\(family.name) : de plus en plus rare")
        }
    }

    // MARK: Dates et cumuls

    func testBadgeTakesTheDayTheTotalWasReached() {
        var facts = BadgeFacts(today: "2030-03-01", since: "2030-01-01")
        facts.activities = [activity("2029-12-30", km: 50), activity("2030-01-05", km: 3), activity("2030-01-09", km: 4), activity("2030-02-02", km: 5)]
        let earned = reached(facts)
        XCTAssertEqual(earned["km-5"], "2030-01-09", "3 + 4 km ; la sortie d'avant Coach ne compte pas")
        XCTAssertNil(earned["km-25"])
        XCTAssertEqual(earned["heure-1"], "2030-01-05")
    }

    func testTheSameOutingFromTwoAppsCountsOnce() {
        var facts = BadgeFacts(today: "2030-03-01")
        facts.activities = [activity("2030-01-05", km: 4, id: "a"), activity("2030-01-05", minutes: 62, km: 4.1, id: "b")]
        XCTAssertNil(reached(facts)["km-5"])
        XCTAssertEqual(BadgeEngine.distinct(facts.activities).map(\.id), ["b"])
    }

    func testSessionKeptInTwoPlansCountsOnce() {
        var facts = BadgeFacts(today: "2030-03-01")
        facts.sessions = Array(repeating: BadgeSession(id: "s", day: "2030-01-05", kind: .strength), count: 2)
        XCTAssertEqual(BadgeEngine.timeline(facts)[.renfo], [BadgePoint(day: "2030-01-05", value: 1)])
    }

    func testRunTestGainComparesWithTheFirst() {
        var facts = BadgeFacts(today: "2030-03-01")
        facts.tests = [RunTestResult(date: "2030-01-05", seconds: 900, sessionId: "a", confirmed: true),
                       RunTestResult(date: "2030-02-05", seconds: 880, sessionId: "b", confirmed: true)]
        XCTAssertEqual(BadgeEngine.timeline(facts)[.gain], [BadgePoint(day: "2030-02-05", value: 20)])
    }

    // MARK: Semaines actives et parfaites

    func testOneSportMakesTheWeekActiveAndPausesNeverReset() {
        var facts = BadgeFacts(today: "2030-02-06")   // mercredi
        // Lundis : 07/01, 14/01, (21/01 vide), 28/01, et cette semaine rien encore.
        facts.activities = ["2030-01-08", "2030-01-15", "2030-01-30"].map { activity($0) }
        XCTAssertEqual(BadgeEngine.streak(facts), .init(current: 3, best: 3), "une semaine vide met en pause")
        XCTAssertEqual(reached(facts)["serie-2"], "2030-01-15")
        facts.today = "2030-02-25"
        XCTAssertEqual(BadgeEngine.streak(facts).current, 0, "trois semaines vides")
        facts.excused = ["2030-02-04"]
        XCTAssertEqual(BadgeEngine.streak(facts).current, 3, "douleur ou fatigue : la semaine ne compte pas contre toi")
    }

    func testStreakWaitsForAnInjuryToHeal() {
        var facts = BadgeFacts(today: "2030-04-10")
        facts.activities = ["2030-01-08", "2030-01-15"].map { activity($0) }
        facts.injured = ["2030-01-14"]
        XCTAssertEqual(BadgeEngine.streak(facts).current, 2, "douze semaines au plus")
        facts.today = "2030-05-15"
        XCTAssertEqual(BadgeEngine.streak(facts).current, 0)
    }

    func testLightWeekIgnoresFatigueButNotExtraSport() {
        XCTAssertTrue(BadgeEngine.isWellRested(.init(start: "2030-01-07", planned: 2, done: 2, excused: true)))
        XCTAssertFalse(BadgeEngine.isWellRested(.init(start: "2030-01-07", planned: 2, done: 2, extra: true)))
    }

    func testWalkingAloneIsNotAnActiveWeek() {
        var facts = BadgeFacts(today: "2030-02-06")
        facts.activities = [activity("2030-01-08", kind: "walking")]
        XCTAssertEqual(BadgeEngine.streak(facts).best, 0)
    }

    func testPerfectWeekNeedsEverySession() {
        var facts = BadgeFacts(today: "2030-02-06")
        facts.weeks = [.init(start: "2030-01-07", planned: 3, done: 3), .init(start: "2030-01-14", planned: 3, done: 2),
                       .init(start: "2030-01-21", planned: 3, done: 3, excused: true), .init(start: "2030-01-28", planned: 2, done: 2, cut: true)]
        facts.noted = ["2030-01-21"]
        XCTAssertEqual(BadgeEngine.timeline(facts)[.parfaite]?.last?.value, 1, "ni la semaine de la douleur, ni un plan changé en route")
        XCTAssertEqual(BadgeEngine.timeline(facts)[.seance]?.last?.value, 10)
        facts.noted = ["2030-01-14"]
        XCTAssertEqual(BadgeEngine.timeline(facts)[.parfaite]?.last?.value, 2, "plan adapté suivi la semaine d'après : elle compte")
    }

    func testRealRestNeedsAFinishedWeekWithADayOff() {
        var facts = BadgeFacts(today: "2030-01-23")
        facts.activities = (7...13).map { activity("2030-01-\(String(format: "%02d", $0))") } + [activity("2030-01-15"), activity("2030-01-22")]
        XCTAssertEqual(BadgeEngine.timeline(facts)[.repos], [BadgePoint(day: "2030-01-20", value: 1)],
                       "7 jours sur 7 : pas de repos ; la semaine en cours attend")
    }

    // MARK: Secrets

    func testSecrets() {
        var facts = BadgeFacts(today: "2030-12-31", since: "2028-12-01")
        facts.activities = [activity("2029-01-01", 6, km: 8), activity("2029-04-13", 22, km: 6.4), activity("2029-07-01", kind: "hiking"),
                            activity("2029-10-07", 8, km: 7.3), activity("2029-12-01")]
        let s = reached(facts)
        XCTAssertEqual(s["secret-avant-le-jour"], "2029-01-01")
        XCTAssertEqual(s["secret-bonne-annee"], "2029-01-01")
        XCTAssertEqual(s["secret-compte-rond"], "2029-01-01")
        XCTAssertEqual(s["secret-oiseau-de-nuit"], "2029-04-13")
        XCTAssertEqual(s["secret-vendredi-13"], "2029-04-13")
        XCTAssertEqual(s["secret-retour-gagnant"], "2029-04-13")
        XCTAssertEqual(s["secret-grand-air"], "2029-07-01")
        XCTAssertEqual(s["secret-croissants"], "2029-10-07")
        XCTAssertEqual(s["secret-quatre-saisons"], "2029-10-07")
        XCTAssertEqual(s["secret-bougie"], "2029-12-01")
        XCTAssertNil(s["secret-jour-en-plus"])
        XCTAssertNil(s["secret-fine-oreille"])
        facts.restDays = ["2029-01-01", "2029-05-02"]
        XCTAssertEqual(reached(facts)["secret-fine-oreille"], "2029-05-02", "seulement un jour vraiment sans sport")
    }

    // MARK: Ce qui se montre

    func testNextBadgeNeverPushesTooFar() {
        var board = BadgeBoard()
        board.offered = Set(BadgeFamily.ID.allCases)
        board.values = [.longue: 7.9, .parfaite: 0.9, .round: 4.9, .km: 1]
        XCTAssertEqual(board.next()?.id, "km-5")
        XCTAssertEqual(board.next(calm: true)?.family.map { [.repos, .leger].contains($0) }, true, "douleur ou fatigue : le repos")
        for id in BadgeEngine.quiet {
            let badge = BadgeCatalog.family(id).badges[0]
            XCTAssertNil(board.share(badge), "pas de jauge")
            XCTAssertFalse(BadgeText.left(badge, value: 0)?.hasPrefix("Encore") ?? false)
        }
    }

    func testTexts() {
        let km = BadgeCatalog.byId["km-750"]!
        XCTAssertEqual(BadgeText.left(km, value: 620), "Encore 130 km")
        XCTAssertEqual(BadgeText.left(BadgeCatalog.byId["foot-75"]!, value: 74), "Encore 1 footing")
        XCTAssertEqual(BadgeText.onBadge(BadgeCatalog.byId["pompe-10000"]!), "10k")
        XCTAssertNil(BadgeText.onBadge(BadgeCatalog.byId["seance-1"]!))
        // Toutes les phrases d'objectif existent et se terminent par un point.
        for badge in BadgeCatalog.all { XCTAssertTrue(".?".contains(BadgeText.goal(badge).text.last ?? " "), badge.id) }
    }

    // MARK: Dans l'app

    @MainActor
    private func plan(_ id: String, _ days: [Date], type: SessionType = .run) -> TrainingPlan {
        TrainingPlan(schemaVersion: 1, planId: id, version: 1, title: "Démo", notes: nil, goals: nil, sessions: days.enumerated().map {
            PlannedSession(id: "\(id)-\($0.offset)", date: Day.key($0.element), type: type, title: "Séance démo")
        })
    }

    @MainActor
    func testBadgesStayWhenThePlanChanges() async throws {
        let isolated = try IsolatedStore(self), store = isolated.store
        store.runSync = { _ in "ok" }
        store.runRemoveAll = {}
        let days = [-9, -7, -5].map { cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: .now))! }
        try await store.apply(plan("a", days, type: .strength))
        isolated.defaults.removeObject(forKey: "lastReset")
        store.logs = days.enumerated().map { SessionLog(id: UUID(), sessionId: "a-\($0.offset)", completedAt: $0.element.addingTimeInterval(36_000)) }
        store.refreshBadges()
        let before = store.badges()
        XCTAssertTrue(before.has(BadgeCatalog.byId["seance-1"]!))
        XCTAssertEqual(before.value(.renfo), 3)
        try await store.apply(plan("b", [cal.date(byAdding: .day, value: 2, to: .now)!]))
        XCTAssertEqual(store.badges().value(.renfo), 3, "les renfos du plan remplacé comptent toujours")
        XCTAssertTrue(Set(before.earned.keys).isSubset(of: store.badges().earned.keys))
        let reopened = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        XCTAssertEqual(reopened.badges().earned["seance-1"], before.earned["seance-1"], "gardé après redémarrage")
    }

    @MainActor
    func testPartyOnceAfterTheFeelingAndNeverWhenItHurts() async throws {
        let isolated = try IsolatedStore(self), store = isolated.store
        store.runSync = { _ in "ok" }
        store.runRemoveAll = {}
        let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!
        try await store.apply(plan("a", [noon] + (1...4).map { cal.date(byAdding: .day, value: $0, to: noon)! }))
        store.refreshBadges(now: noon)
        store.logs = [SessionLog(id: UUID(), sessionId: "a-0", completedAt: noon)]
        store.refreshBadges(now: noon)
        XCTAssertTrue(store.badgeParty(now: noon).isEmpty, "le ressenti d'abord")
        store.logs[0].rpe = 5
        store.logs[0].pain = SessionPain(zone: "knee", marked: false)
        store.refreshBadges(now: noon)
        XCTAssertTrue(store.badgeParty(now: noon).isEmpty, "rien ne se fête avec une douleur")
        XCTAssertTrue(store.badges(now: noon).has(BadgeCatalog.byId["seance-1"]!), "mais le badge est là")
        store.logs[0].pain = nil
        store.refreshBadges(now: noon)
        XCTAssertFalse(store.badgeParty(now: noon).isEmpty)
        store.endBadgeParty(store.badgeParty(now: noon))
        store.refreshBadges(now: noon)
        XCTAssertTrue(store.badgeParty(now: noon).isEmpty, "une seule fois")
        // Séance annulée le jour même : le badge s'en va, et la fête ne recommence pas.
        let logs = store.logs
        store.logs = []
        store.refreshBadges(now: noon)
        XCTAssertFalse(store.badges(now: noon).has(BadgeCatalog.byId["seance-1"]!))
        store.logs = logs
        store.refreshBadges(now: noon)
        XCTAssertTrue(store.badgeParty(now: noon).isEmpty)
    }

    @MainActor
    func testFirstCountIsSilentAndDamagedFileIsSetAside() async throws {
        let isolated = try IsolatedStore(self), store = isolated.store
        store.runSync = { _ in "ok" }
        store.runRemoveAll = {}
        try Data("pas du json".utf8).write(to: isolated.directory.appending(path: "badges.json"))
        store.setHealthActivitiesForTesting([activity(Day.key(.now), 0, km: 6)])
        store.refreshBadges()
        XCTAssertTrue(store.badges().has(BadgeCatalog.byId["km-5"]!))
        XCTAssertTrue(store.badgeParty().isEmpty, "les badges d'avant arrivent sans fête")
        XCTAssertTrue(FileManager.default.fileExists(atPath: isolated.directory.appending(path: "badges-illisible.json").path))
        XCTAssertNoThrow(try Coding.decoder.decode(BadgeBook.self, from: Data("{}".utf8)))
    }

    /// Plan déjà en cours, sans date de création dans ces tests.
    @MainActor
    private func quietStore(_ plan: TrainingPlan) async throws -> IsolatedStore {
        let isolated = try IsolatedStore(self)
        isolated.store.runSync = { _ in "ok" }
        isolated.store.runRemoveAll = {}
        try await isolated.store.apply(plan)
        isolated.defaults.removeObject(forKey: "lastReset")
        return isolated
    }

    private func ago(_ days: Int) -> Date { cal.date(byAdding: .day, value: -days, to: cal.startOfDay(for: .now))! }

    @MainActor
    func testRaceCountsItsOfficialDistanceAndAFinishedPlanIsKept() async throws {
        var demo = plan("a", [ago(6), ago(4)])
        demo.races = [PlanRace(id: "r", date: Day.key(ago(2)), km: 10)]
        let isolated = try await quietStore(demo), store = isolated.store
        store.logs = [SessionLog(id: UUID(), sessionId: "a-0", completedAt: ago(6).addingTimeInterval(36_000))]
        store.setHealthActivitiesForTesting([activity(Day.key(ago(2)), km: 8)])
        XCTAssertEqual(store.badges().value(.course), 0, "8 km sur 10")
        store.setHealthActivitiesForTesting([activity(Day.key(ago(2)), km: 21)])
        XCTAssertEqual(store.badges().value(.course), 1)
        XCTAssertEqual(store.badges().value(.longue), 10, "la distance de la course, pas plus")
        XCTAssertEqual(store.badges().value(.plan), 1, "dernier jour passé, la moitié faite")
        await store.resetPlan()
        XCTAssertEqual(store.badges().value(.plan), 1)
        XCTAssertEqual(store.badges().value(.course), 1)
    }

    @MainActor
    func testCancelledSessionTakesItsMomentBack() async throws {
        let isolated = try await quietStore(plan("a", (0..<8).map { ago($0) })), store = isolated.store
        store.refreshBadges()
        let half = (0..<4).map { SessionLog(id: UUID(), sessionId: "a-\($0)", completedAt: .now) }
        store.logs = half
        store.refreshBadges()
        XCTAssertTrue(store.badges().has(BadgeCatalog.byId["moment-50"]!))
        store.logs = Array(half.prefix(1))
        store.refreshBadges()
        XCTAssertFalse(store.badges().has(BadgeCatalog.byId["moment-50"]!), "marquée faite par erreur")
    }

    @MainActor
    func testReplacingThePlanNeverMakesAPerfectWeek() async throws {
        let monday = PlanWeeks.start(of: .now), days = (0..<7).map { cal.date(byAdding: .day, value: $0, to: monday)! }
        let isolated = try await quietStore(plan("a", days)), store = isolated.store
        store.logs = [SessionLog(id: UUID(), sessionId: "a-0", completedAt: monday.addingTimeInterval(3_600))]
        await store.resetPlan()
        XCTAssertEqual(store.badges().value(.parfaite), 0)
        XCTAssertEqual(store.badges().value(.seance), 1)
    }

    @MainActor
    func testFeelingInBothPlacesCountsOnceAndPainKeepsBadgesCalm() async throws {
        let isolated = try await quietStore(plan("a", [ago(0), ago(-2)])), store = isolated.store
        let run = activity(Day.key(.now), 1, km: 5, id: "montre")
        store.setHealthActivitiesForTesting([run])
        store.logs = [SessionLog(id: UUID(), sessionId: "a-0", completedAt: run.end)]
        await store.rateDone(store.plan!.sessions[0], effort: 5)
        XCTAssertEqual(store.badges().value(.retour), 1)
        XCTAssertFalse(store.badgesStayCalm())
        store.logs[0].pain = SessionPain(zone: "knee", marked: false)
        XCTAssertTrue(store.badgesStayCalm())
    }
}
