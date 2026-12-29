// MonthOverviewTests.swift — calendrier (#195) : grille du mois, compteurs, total depuis le début du plan.
// Données fictives uniquement.

import XCTest
@testable import Coach

final class MonthOverviewTests: XCTestCase {
    /// Mercredi 9 janvier 2030, midi. Janvier 2030 commence un mardi et finit un jeudi.
    private let now = MonthOverviewTests.day(2030, 1, 9, hour: 12)

    private static func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func session(_ id: String, _ date: String, _ type: SessionType = .run) -> PlannedSession {
        PlannedSession(id: id, date: date, time: "18:00", type: type, title: "Séance \(id)", notes: nil,
                       run: nil, strength: nil, circuit: nil, equipment: nil, originalDate: nil, replaces: nil)
    }

    private func goal(_ id: String, _ date: String) -> PlanGoal {
        PlanGoal(id: id, title: "Objectif \(id)", date: date)
    }

    private func activity(_ id: String, _ start: Date, kind: String = "squash") -> HealthActivity {
        HealthActivity(id: id, start: start, end: start.addingTimeInterval(3000), kind: kind, durationSec: 3000,
                       distanceKm: nil, avgHR: nil, sourceName: "Démo", sourceBundleId: "demo.app")
    }

    private func log(_ id: String, _ date: Date) -> SessionLog {
        SessionLog(id: UUID(), sessionId: id, completedAt: date, rpe: nil, note: nil, sets: nil, title: nil, kind: nil)
    }

    /// Une séance en décembre, quatre en janvier, une en février.
    private var plan: TrainingPlan {
        TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Plan de démo", notes: nil,
                     goals: [goal("g1", "2030-01-31"), goal("g2", "2030-02-01")],
                     sessions: [session("dec", "2029-12-31"), session("a", "2030-01-01"),
                                session("b", "2030-01-08", .strength), session("c", "2030-01-09"),
                                session("d", "2030-01-31", .circuit), session("fev", "2030-02-01")])
    }

    private func month(_ date: Date, done: Set<String> = [], extras: [HealthActivity] = []) -> MonthOverview {
        MonthOverview.make(plan: plan, month: date, links: HealthLinks(extras: extras),
                           isDone: { done.contains($0) }, now: now)
    }

    func testGridHasWholeWeeksFromMondayToSunday() {
        let january = month(now)
        XCTAssertEqual(january.start, Self.day(2030, 1, 1))
        XCTAssertEqual(january.weeks.count, 5)
        XCTAssertTrue(january.weeks.allSatisfy { $0.days.count == 7 })
        XCTAssertEqual(january.days.count, 31)
        XCTAssertNil(january.weeks[0].days[0], "lundi 31 décembre : autre mois")
        XCTAssertEqual(january.weeks[0].days[1]?.date, Self.day(2030, 1, 1))
        XCTAssertEqual(january.weeks[4].days[3]?.date, Self.day(2030, 1, 31))
        XCTAssertNil(january.weeks[4].days[4], "vendredi 1er février : autre mois")
    }

    func testMonthsOfFourAndSixWeeks() {
        XCTAssertEqual(month(Self.day(2027, 2, 10)).weeks.count, 4, "février 2027 commence un lundi")
        let september = month(Self.day(2030, 9, 30))
        XCTAssertEqual(september.weeks.count, 6, "septembre 2030 commence un dimanche")
        XCTAssertEqual(september.days.count, 30)
    }

    /// Changement d'heure : chaque jour apparaît une fois.
    func testDaylightSavingKeepsEveryDay() {
        var brussels = Calendar(identifier: .gregorian)
        brussels.timeZone = TimeZone(identifier: "Europe/Brussels")!
        for (number, count) in [(3, 31), (10, 31)] {
            let date = brussels.date(from: DateComponents(year: 2030, month: number, day: 15))!
            let days = MonthOverview.make(plan: plan, month: date, isDone: { _ in false }, now: now,
                                          calendar: brussels).days
            XCTAssertEqual(days.map { brussels.component(.day, from: $0.date) }, Array(1...count))
        }
    }

    func testStatusesAndCountsStayInTheMonth() {
        let january = month(now, done: ["dec", "a", "fev"])
        func status(_ day: Int) -> WeekOverview.Status { january.days[day - 1].status }
        XCTAssertEqual(status(1), .done)
        XCTAssertEqual(status(2), .rest)
        XCTAssertEqual(status(8), .missed)
        XCTAssertEqual(status(9), .planned)
        XCTAssertEqual(january.days.filter(\.isToday).map(\.date), [Self.day(2030, 1, 9)])
        XCTAssertEqual(january.doneCount, 1, "décembre et février ne comptent pas")
        XCTAssertEqual(january.plannedCount, 4)
    }

    func testExtrasAreCountedInTheirMonth() {
        let list = [activity("dec", Self.day(2029, 12, 31, hour: 18)), activity("jan", Self.day(2030, 1, 2, hour: 18))]
        let january = month(now, extras: list)
        XCTAssertEqual(january.extraCount, 1)
        XCTAssertEqual(january.days[1].extras.map(\.id), ["jan"])
        XCTAssertEqual(month(Self.day(2029, 12, 1), extras: list).extraCount, 1)
    }

    func testGoalIsShownInItsMonthOnly() {
        XCTAssertEqual(month(now).goals.map(\.id), ["g1"])
        XCTAssertEqual(month(Self.day(2030, 2, 1)).goals.map(\.id), ["g2"])
    }

    // MARK: Total depuis le début du plan

    func testHistoryCountsEverythingSinceThePlanStarted() {
        let extras = [activity("avant", Self.day(2029, 12, 30, hour: 8)),
                      activity("memeJour", Self.day(2030, 1, 1, hour: 8)),
                      activity("repos", Self.day(2030, 1, 2, hour: 18)),
                      activity("futur", Self.day(2030, 1, 10, hour: 18))]
        let logs = [log("dec", Self.day(2029, 12, 31, hour: 19)), log("a", Self.day(2030, 1, 1, hour: 19))]
        let history = PlanHistory.make(plan: plan, logs: logs, links: HealthLinks(extras: extras), now: now)
        XCTAssertEqual(history, PlanHistory(plannedDone: 2, extras: 2, free: 0, activeDays: 3))
        XCTAssertEqual(history.total, 4)
    }

    /// Mise à jour importée : le plan ne contient plus que la suite, les séances déjà faites restent comptées.
    func testHistorySurvivesAPlanUpdateWithoutPastSessions() {
        var updated = plan
        updated.sessions = [session("suite", "2030-01-10")]
        let logs = [log("dec", Self.day(2029, 12, 31, hour: 19)), log("a", Self.day(2030, 1, 1, hour: 19))]
        let extra = activity("squash", Self.day(2030, 1, 3, hour: 18))
        let history = PlanHistory.make(plan: updated, logs: logs, links: HealthLinks(extras: [extra]), now: now)
        XCTAssertEqual(history, PlanHistory(plannedDone: 2, extras: 1, free: 0, activeDays: 3))
    }

    func testHistoryIgnoresArchivedLogsAndRepeatsButCountsFreeOnes() {
        var archived = log("a", Self.day(2030, 1, 1, hour: 19))
        archived.archivedAt = Self.day(2030, 1, 2)
        var free = log("minuteur", Self.day(2030, 1, 3, hour: 19))
        free.kind = "libre"
        // Une séance libre compte (décision du 24/12/2026, #195).
        let twice = [log("b", Self.day(2030, 1, 8, hour: 18)), log("b", Self.day(2030, 1, 8, hour: 19))]
        let history = PlanHistory.make(plan: plan, logs: [archived, free] + twice, now: now)
        XCTAssertEqual(history, PlanHistory(plannedDone: 1, extras: 0, free: 1, activeDays: 2))
        XCTAssertEqual(MonthOverview.make(plan: plan, month: now, logs: [free], isDone: { _ in false }, now: now).total, 1)
    }

    /// Marche, yoga : montrés dans le calendrier, jamais comptés.
    func testCalmActivitiesAreShownButNotCounted() {
        let walk = activity("marche", Self.day(2030, 1, 2, hour: 18), kind: "walking")
        let january = month(now, extras: [walk])
        XCTAssertEqual(january.days[1].extras.map(\.id), ["marche"])
        XCTAssertEqual(january.total, 0)
        XCTAssertEqual(PlanHistory.make(plan: plan, logs: [], links: HealthLinks(extras: [walk]), now: now).total, 0)
    }

    /// Semaine à cheval sur deux mois : comptée en entier dans les deux.
    func testWeekCountsCoverTheWholeWeek() {
        let january = month(now, done: ["dec", "a"])
        XCTAssertEqual([january.weeks[0].doneCount, january.weeks[0].plannedCount], [2, 2])
        XCTAssertTrue(january.weeks[0].isPerfect)
        XCTAssertFalse(january.weeks[1].isPerfect)
        XCTAssertFalse(january.weeks[1].isFuture, "la semaine en cours se compte déjà")
        XCTAssertTrue(january.weeks[2].isFuture)
        XCTAssertFalse(january.weeks[2].isPerfect, "rien de prévu : pas de semaine parfaite")
    }

    /// Début du plan connu : le sport fait avant la première séance compte aussi.
    func testHistoryStartsAtTheKnownBeginning() {
        let extra = activity("avant", Self.day(2029, 12, 30, hour: 8))
        let links = HealthLinks(extras: [extra])
        XCTAssertEqual(PlanHistory.make(plan: plan, logs: [], links: links, now: now).extras, 0)
        XCTAssertEqual(PlanHistory.make(plan: plan, logs: [], links: links, since: Self.day(2029, 12, 29, hour: 15),
                                        now: now).extras, 1)
    }

    /// Séance de jeudi faite mardi et enregistrée aussi par une autre app : une séance, un jour.
    func testSessionDoneOnAnotherDayIsCountedOnce() {
        let start = Self.day(2030, 1, 7, hour: 18)
        let links = HealthLinks(extras: [activity("double", start, kind: "running")])
        let logs = [log("c", start.addingTimeInterval(3000))]
        XCTAssertEqual(PlanHistory.make(plan: plan, logs: logs, links: links, now: now),
                       PlanHistory(plannedDone: 1, extras: 0, free: 0, activeDays: 1))
        XCTAssertEqual(MonthOverview.make(plan: plan, month: now, links: links, logs: logs,
                                          isDone: { $0 == "c" }, now: now).extraCount, 0)
    }

    func testSameSportFromTwoAppsIsCountedOnce() {
        let start = Self.day(2030, 1, 2, hour: 18)
        let links = HealthLinks(extras: [activity("app1", start), activity("app2", start.addingTimeInterval(60)),
                                         activity("ensuite", start.addingTimeInterval(2900))])
        XCTAssertEqual(links.distinctExtras(logs: []).map(\.id), ["app1", "ensuite"],
                       "un léger chevauchement reste une autre activité")
    }

    /// Autre sport choisi comme séance du jour : compté une fois, et visible dans sa case.
    func testReplacedSessionIsCountedOnce() {
        let squash = activity("squash", Self.day(2030, 1, 8, hour: 18))
        let links = HealthLinks(bySession: ["b": .init(activity: squash, kind: .main)])
        XCTAssertEqual(PlanHistory.make(plan: plan, logs: [], links: links, now: now).total, 1)
        let january = MonthOverview.make(plan: plan, month: now, links: links, isDone: { $0 == "b" }, now: now)
        XCTAssertEqual(january.days[7].replacement?.id, "squash")
        XCTAssertEqual(january.extraCount, 0)
    }

    func testHistoryOfAnEmptyPlanIsZero() {
        var empty = plan
        empty.sessions = []
        let history = PlanHistory.make(plan: empty, logs: [], links: HealthLinks(extras: [activity("x", now)]), now: now)
        XCTAssertEqual(history.total, 0)
    }
}
