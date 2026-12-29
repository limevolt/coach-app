// PlanRacesTests.swift — courses officielles en plus de l'objectif (#177). Données fictives.

import XCTest
@testable import Coach

final class PlanRacesTests: XCTestCase {
    /// Début du plan : lundi 7 janvier 2030 ; semi fictif le dimanche 16 juin 2030.
    private let start = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!
    private let cal = PlanCalendar.calendar

    private func race(_ date: String, km: Double = 10, relief: String? = "flat", relaxed: Bool = false) -> PlanRace {
        PlanRace(id: date, date: date, km: km, relief: relief, relaxed: relaxed)
    }

    private func settings(_ races: [PlanRace] = [], days: Set<Int> = [1, 2, 4, 6, 7], modules: [ModuleChoice] = [ModuleChoice(module: .run)]) -> PlanSettings {
        var s = PlanSettings(id: "demo", name: "Plan de démo", objective: .event(name: "Semi fictif", date: "2030-06-16"),
                             modules: modules, principal: .run, trainingDays: days, sessionMinutes: 60, gymDays: [],
                             startLevel: .health, intensity: .firm, startDate: "2030-01-07")
        s.goal = GoalProfile(distance: .half, terrain: .flat, ambition: .targetTime, targetSeconds: 6000)
        s.startingPoint = StartingPoint(runMinutesPerWeek: 200, sessionsPerWeek: 5)
        s.races = races
        return s
    }

    private func generate(_ s: PlanSettings) throws -> GeneratedPlan {
        try PlanGenerator(settings: s, profile: AthleteProfile(), start: s.startingPoint ?? .unknown).generate(today: start)
    }

    private func date(_ key: String) -> Date { StrictDate.date(key)! }

    // MARK: Autour de la course

    func testRestDependsOnTheRace() {
        XCTAssertEqual([race("2030-03-10").easyDaysBefore, race("2030-03-10").recoveryDays], [2, 3])
        XCTAssertEqual([race("2030-03-10", km: 21.1).easyDaysBefore, race("2030-03-10", km: 21.1).recoveryDays], [3, 7])
        XCTAssertEqual(race("2030-03-10", km: 42.2).recoveryDays, 14)
        XCTAssertEqual(race("2030-03-10", relief: "mountain").recoveryDays, 9, "90 min, et deux jours de plus pour la descente")
        XCTAssertEqual([race("2030-03-10", relaxed: true).easyDaysBefore, race("2030-03-10", relaxed: true).recoveryDays], [1, 2])
    }

    /// Aucune séance le jour de la course ; rien de dur, de long ni de lourd pour les jambes autour.
    func testNothingHardAroundTheRace() throws {
        let modules = [ModuleChoice(module: .run), ModuleChoice(module: .strength, variants: [.home])]
        for (day, km) in [("2030-03-10", 10.0), ("2030-03-13", 10), ("2030-03-11", 21.1), ("2030-03-16", 21.1), ("2030-02-03", 5)] {
            let r = race(day, km: km)
            for days: Set<Int> in [[1, 2, 4, 6, 7], [2, 4, 6], [1, 3, 5, 7], [6, 7]] {
                let plan = try generate(settings([r], days: days, modules: modules)).plan
                for s in plan.sessions {
                    XCTAssertFalse(r.blocks(s, on: s.dayStart!), "\(s.title) le \(s.date), course \(km) km le \(day), jours \(days.sorted())")
                }
                XCTAssertEqual(plan.races, [r])
                XCTAssertEqual(plan.goals?.count, 1, "la course n'est pas un objectif")
            }
        }
    }

    /// Une course ne fait monter la charge ni sa semaine, ni la suivante.
    func testRaceNeverAddsLoad() throws {
        let r = race("2030-03-10")
        let without = try generate(settings()), with = try generate(settings([r]))
        for (a, b) in zip(without.weeks, with.weeks) {
            let extra = b.week.monday <= date(r.date) && cal.date(byAdding: .day, value: 7, to: b.week.monday)! > date(r.date) ? r.minutes : 0
            XCTAssertLessThanOrEqual(b.runMinutes + extra, a.runMinutes + 15, "semaine \(b.week.index + 1)")
        }
        let before = with.weeks.filter { $0.week.monday < date("2030-02-25") }
        XCTAssertEqual(before, Array(without.weeks.prefix(before.count)), "avant la course, rien ne change")
        XCTAssertTrue(with.report.adjustments.contains { $0.contains("ta course (10 km) remplace la séance dure") }, "\(with.report.adjustments)")
    }

    /// Petite semaine : la course prend la place des footings au lieu de s'y ajouter.
    func testSmallWeekStaysSmall() throws {
        for (minutes, km) in [(60.0, 10.0), (90, 10), (90, 5)] {
            var s = settings(days: [2, 4, 7])
            s.sessionMinutes = 30
            s.startingPoint = StartingPoint(runMinutesPerWeek: minutes, sessionsPerWeek: 3)
            let without = try generate(s).weeks
            let r = race("2030-02-10", km: km)
            s.races = [r]
            let with = try generate(s).weeks
            let i = try XCTUnwrap(with.firstIndex { $0.week.monday == date("2030-02-04") })
            XCTAssertLessThanOrEqual(with[i].runMinutes + r.minutes, max(r.minutes, without[i].runMinutes) + 15, "\(minutes) min par semaine, \(km) km")
        }
    }

    /// Les jours faciles avant la course, et le lendemain : court.
    func testRunsAroundTheRaceAreShort() throws {
        let r = race("2030-03-10", km: 21.1)
        for s in try generate(settings([r])).weeks.flatMap(\.sessions) where s.kind.module == .run {
            if let left = r.daysUntil(from: s.date), left == -1 || (1...3).contains(left) { XCTAssertLessThanOrEqual(s.minutes, 30) }
        }
    }

    /// Trois 10 km espacés : le plan continue de monter, un peu moins haut (semaines de course et de récupération sans hausse).
    func testShortRacesKeepTheClimb() throws {
        let peak = { (p: GeneratedPlan) in p.weeks.map(\.runMinutes).max() ?? 0 }
        let without = try generate(settings()), with = try generate(settings([race("2030-02-17"), race("2030-03-17"), race("2030-04-14")]))
        XCTAssertGreaterThanOrEqual(Double(peak(with)), Double(peak(without)) * 0.8)
    }

    /// Après une longue étape, le plan remonte : il ne reste pas au niveau de la semaine de repos.
    func testPlanClimbsBackAfterALongStage() throws {
        let without = try generate(settings()), with = try generate(settings([race("2030-03-10", km: 21.1)]))
        let peak = { (p: GeneratedPlan) in p.weeks.map(\.runMinutes).max() ?? 0 }
        XCTAssertGreaterThanOrEqual(Double(peak(with)), Double(peak(without)) * 0.9)
        for pair in zip(with.weeks, with.weeks.dropFirst()) where pair.0.runMinutes > 0 && !pair.1.isPartial && !pair.0.isPartial {
            XCTAssertLessThanOrEqual(pair.1.runMinutes, with.weeks.prefix(pair.1.week.index).map(\.runMinutes).max()! + 25, "jamais de bond")
        }
    }

    func testRaceAfterTheGoalChangesNothing() throws {
        XCTAssertEqual(try generate(settings([race("2030-08-18")])).plan.sessions, try generate(settings()).plan.sessions)
    }

    func testPlanWithoutDateTakesTheRaceIn() throws {
        var s = settings([race("2030-02-10")])
        s.objective = .fitness
        let plan = try generate(s).plan
        XCTAssertFalse(plan.sessions.contains { race("2030-02-10").blocks($0, on: $0.dayStart!) })
        XCTAssertFalse(plan.sessions.isEmpty)
    }

    // MARK: Ce que répond le coach

    private func check(_ r: PlanRace, _ others: [PlanRace] = []) -> RaceVerdict { RaceVerdict.check(r, in: settings(others), today: start) }

    func testVerdicts() {
        XCTAssertEqual(check(race("2030-03-10")), .stage)
        XCTAssertEqual(check(race("2030-06-02")), .stage, "14 jours avant le semi")
        guard case .tooClose(7, _, true, true) = check(race("2030-06-09")) else { return XCTFail("7 jours avant : tranquille seulement") }
        XCTAssertEqual(check(race("2030-06-09", relaxed: true)), .stage)
        guard case .tooClose(_, _, true, false) = check(race("2030-06-14")) else { return XCTFail("2 jours avant : même tranquille, non") }
        XCTAssertEqual(check(race("2030-06-16")), .taken)
        XCTAssertEqual(check(race("2030-01-07")), .past)
        XCTAssertEqual(check(race("2030-03-10", km: 42.2)), .tooLong(canRelax: false))
        XCTAssertEqual(check(race("2030-08-18")), .afterGoal(canPrepare: true))
        XCTAssertEqual(check(race("2030-07-07")), .afterGoal(canPrepare: false), "récupération, puis 4 semaines au moins")
        guard case .tooClose(3, _, false, false) = check(race("2030-06-19")) else { return XCTFail("on récupère du semi") }
        XCTAssertEqual(check(race("2030-05-05"), [race("2030-02-10"), race("2030-03-10"), race("2030-04-07")]), .full)
        guard case .tooClose(7, _, false, _) = check(race("2030-03-17"), [race("2030-03-10")]) else { return XCTFail("une semaine après une autre") }
    }

    /// Changer la date d'une course ne la compare pas à elle-même.
    func testMovingARaceIgnoresItself() {
        var moved = race("2030-03-10")
        moved.date = "2030-03-12"
        XCTAssertEqual(check(moved, [race("2030-03-10"), race("2030-04-07"), race("2030-05-05")]), .stage)
    }

    func testNextGoalWaitsForTheFirstOne() {
        var next = race("2030-08-18")
        next.isNextGoal = true
        let s = settings([next, race("2030-09-22")])
        XCTAssertNil(s.nextGoal(after: date("2030-06-16")))
        XCTAssertEqual(s.nextGoal(after: date("2030-06-17")), next)
    }

    /// Reprise après une grosse course : 65 %, 85 %, puis le volume d'avant.
    func testResumeAfterARace() throws {
        var s = settings()
        s.resumesAfterRace = true
        let weeks = try generate(s).weeks.map(\.runMinutes)
        XCTAssertLessThanOrEqual(weeks[0], 140)
        XCTAssertLessThanOrEqual(weeks[1], 175)
        XCTAssertLessThanOrEqual(weeks[2], 205)
        XCTAssertGreaterThan(weeks[2], weeks[0])
    }

    // MARK: Réglages et déplacements

    func testOldSettingsAndPlansStillRead() throws {
        let s = settings([race("2030-03-10")])
        XCTAssertEqual(try JSONDecoder().decode(PlanSettings.self, from: JSONEncoder().encode(s)), s)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings())) as! [String: Any]
        json["races"] = nil; json["resumesAfterRace"] = nil
        XCTAssertEqual(try JSONDecoder().decode(PlanSettings.self, from: JSONSerialization.data(withJSONObject: json)), settings())
    }

    func testMovedSessionKeepsAwayFromTheRace() throws {
        let plan = try generate(settings()).plan
        let hard = try XCTUnwrap(plan.sessions.first { $0.role == .quality })
        let off = DayOffPlanner(trainingDays: [1, 2, 4, 6, 7], isDone: { _ in false }, races: [race("2030-03-10")])
        XCTAssertFalse(off.allowedBeforeGoal(hard, on: date("2030-03-09")))
        XCTAssertFalse(off.allowedBeforeGoal(hard, on: date("2030-03-12")))
        XCTAssertTrue(off.allowedBeforeGoal(hard, on: date("2030-03-14")))
        XCTAssertEqual(off.advice(moving: hard, to: "2030-03-09", in: []), "C'est trop près de ta course officielle.")
    }

    func testAddingARaceMidPlanKeepsThePast() throws {
        let s = settings()
        let plan = try generate(s).plan
        var changed = s
        changed.races = [race("2030-03-10")]
        let planner = PlanChangePlanner(settings: s, profile: AthleteProfile(), start: s.startingPoint!)
        let result = try planner.change(to: changed, plan: plan, today: date("2030-02-06"))
        XCTAssertEqual(result.plan.sessions.filter { $0.date < "2030-02-06" }, plan.sessions.filter { $0.date < "2030-02-06" })
        XCTAssertEqual(result.plan.races, changed.races)
        XCTAssertFalse(result.plan.sessions.contains { $0.date == "2030-03-10" })
    }
}
