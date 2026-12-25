// GoalPreparationTests.swift — #177 : le plan prépare-t-il vraiment une épreuve ? Préparations complètes de sportifs
// fictifs : vrais footings, sortie longue qui ne recule pas, semaines qui changent, départ des courses faites.

import XCTest
@testable import Coach

final class GoalPreparationTests: XCTestCase {
    /// Lundi 7 janvier 2030, midi.
    private let today = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!

    private func settings(terrain: GoalTerrain? = nil, distance: GoalDistance = .k10, days: Set<Int> = [2, 4, 7],
                          minutes: Int = 60, strength: Bool = false) -> PlanSettings {
        var modules = [ModuleChoice(module: .run, variants: terrain == .stairs ? [.stairs] : [.urban])]
        if strength { modules.append(ModuleChoice(module: .strength, variants: [.home])) }
        var s = PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive",
                             objective: .event(name: "Épreuve fictive", date: "2030-04-28"),
                             modules: modules, principal: .run, trainingDays: days, sessionMinutes: minutes,
                             gymDays: [], startLevel: .health, startDate: "2030-01-07")
        if let terrain { s.goal = GoalProfile(distance: distance, terrain: terrain) }
        return s
    }

    private var profile: AthleteProfile {
        var p = AthleteProfile()
        p.staircases = [Staircase(id: "e", name: "Escalier fictif", steps: 150, climbSec: nil)]
        return p
    }

    private func generate(_ s: PlanSettings, start: Double) throws -> GeneratedPlan {
        try PlanGenerator(settings: s, profile: profile,
                          start: StartingPoint(runMinutesPerWeek: start, sessionsPerWeek: 3)).generate(today: today)
    }

    private func builds(_ g: GeneratedPlan) -> [GeneratedWeek] {
        g.weeks.filter { !$0.week.isDeload && $0.week.phase != .taper && !$0.isPartial }
    }

    private func long(_ w: GeneratedWeek) -> Int {
        w.sessions.filter { $0.kind == .longRunEasy || $0.kind == .longRunProgressive }.map(\.minutes).max() ?? 0
    }

    private func dump(_ g: GeneratedPlan) -> String {
        g.weeks.map { w in "S\(w.week.index + 1)\(w.week.isDeload ? "*" : "") \(w.runMinutes) : "
            + w.sessions.filter { $0.kind.module == .run }.map { "\($0.kind.rawValue) \($0.minutes)" }.joined(separator: ", ") }
            .joined(separator: "\n")
    }

    private let cases: [(GoalTerrain?, GoalDistance)] = [(nil, .k10), (.flat, .k10), (.hilly, .half), (.mountain, .half), (.stairs, .k10)]

    /// Semaine normale : footing de 30 min au moins (25 la semaine où une course s'ajoute), presque tout en zone 2.
    func testFootingsUtiles() throws {
        for (terrain, distance) in cases { for start in [60.0, 90, 120] { for minutes in [30, 60] {
            let g = try generate(settings(terrain: terrain, distance: distance, minutes: minutes), start: start)
            for w in builds(g) {
                for s in w.sessions where s.kind == .easyRun {
                    XCTAssertGreaterThanOrEqual(s.minutes, 25, "\(start) S\(w.week.index + 1)\n\(dump(g))")
                }
            }
        } } }
        for m in [20, 25, 30, 35] {
            let run = RunWorkout.easy(totalMinutes: Double(m)) { [RunStep(goal: StepGoal(type: "time", value: $0, unit: "min"))] }
            XCTAssertEqual(run.blocks[0].steps[0].goal.value, Double(m - 5), "\(m) min : 5 min d'échauffement, le reste utile")
        }
    }

    /// La sortie longue ne raccourcit jamais d'une semaine normale à l'autre (sauf passage d'une à deux courses).
    func testSortieLongueNeReculePas() throws {
        for (terrain, distance) in cases { for start in [60.0, 75, 90, 120] { for minutes in [30, 45, 60] {
            for days in [Set([2, 4, 7]), Set([2, 3, 5, 6, 7])] {
                let g = try generate(settings(terrain: terrain, distance: distance, days: days, minutes: minutes), start: start)
                for (a, b) in zip(builds(g), builds(g).dropFirst()) where a.sessions.count >= 2 {
                    XCTAssertGreaterThanOrEqual(long(b), long(a), "départ \(start), S\(b.week.index + 1)\n\(dump(g))")
                }
            }
        } } }
    }

    /// 16 semaines avec 3 jours de course, départ à 90 min : le volume et la sortie longue montent vers l'épreuve.
    func testPreparationCompleteParTypeDEpreuve() throws {
        for (terrain, distance) in cases {
            let g = try generate(settings(terrain: terrain, distance: distance), start: 90)
            let weeks = builds(g)
            let peak = weeks.map(\.runMinutes).max() ?? 0
            XCTAssertGreaterThanOrEqual(peak, 150, "\(String(describing: terrain))\n\(dump(g))")
            XCTAssertGreaterThanOrEqual(weeks.map(long).max() ?? 0, 60, dump(g))
            XCTAssertEqual(weeks.last?.sessions.filter { $0.kind.module == .run }.count, 3, dump(g))
            // Jamais trois semaines normales de suite avec le même contenu.
            let content = weeks.map { $0.sessions.map { "\($0.kind.rawValue) \($0.minutes)" }.sorted() }
            for i in content.indices.dropFirst(2) {
                XCTAssertFalse(content[i] == content[i - 1] && content[i] == content[i - 2], "S\(weeks[i].week.index + 1)\n\(dump(g))")
            }
            // Hausse d'une semaine normale à l'autre : +10 % (ou 5 min), +30 % une fois quand une course s'ajoute.
            for (a, b) in zip(weeks, weeks.dropFirst()) {
                let adds = b.sessions.count > a.sessions.count
                let limit = max(Double(a.runMinutes) * (adds ? 1.30 : 1.10), Double(a.runMinutes + 5))
                XCTAssertLessThanOrEqual(Double(b.runMinutes), limit + 0.01, "S\(b.week.index + 1)\n\(dump(g))")
            }
        }
    }

    /// Préciser son objectif en cours de semaine ne retire aucune des séances qui restaient cette semaine.
    func testAjouterUnObjectifNeRetireAucuneSeance() throws {
        let cal = PlanCalendar.calendar
        for start in [40.0, 60, 90, 120] { for strength in [false, true] { for day in 28...48 {
            var s = settings(distance: .k10, days: [1, 2, 4, 6, 7], minutes: 45, strength: strength)
            s.goal = nil
            let sp = StartingPoint(runMinutesPerWeek: start, sessionsPerWeek: 3)
            let g = try PlanGenerator(settings: s, profile: profile, start: sp).generate(today: today)
            let now = cal.date(byAdding: .day, value: day, to: today)!
            let from = PlanCalendar.string(now)
            let to = PlanCalendar.string(cal.date(byAdding: .day, value: 7, to: PlanCalendar.monday(of: now))!)
            for terrain in [GoalTerrain.flat, .hilly] {
                var goal = s
                goal.goal = GoalProfile(distance: .k10, terrain: terrain)
                let r = try PlanChangePlanner(settings: s, profile: profile, start: sp)
                    .recalculate(with: goal, plan: g.plan, done: [], today: now)
                func left(_ p: TrainingPlan) -> [String] {
                    p.sessions.filter { $0.date >= from && $0.date < to }.map { "\($0.date) \($0.title) \($0.plannedMinutes ?? 0)" }
                }
                XCTAssertGreaterThanOrEqual(left(r.plan).count, left(g.plan).count,
                                            "départ \(start), jour \(day) : \(left(g.plan)) → \(left(r.plan))")
            }
        } } }
    }

    // MARK: Départ des courses faites

    /// `perWeek` courses de `minutes` min pendant `weeks` semaines avant la semaine de `now`.
    private func runs(before now: Date, weeks: Int, minutes: [Double]) -> [LoadItem] {
        let monday = PlanCalendar.monday(of: now)
        return (1...weeks).flatMap { w in
            minutes.enumerated().map { i, m in
                LoadItem(date: PlanCalendar.calendar.date(byAdding: .day, value: -7 * w + 2 * i, to: monday)!.addingTimeInterval(36_000),
                         minutes: m, effort: 4, isRun: true)
            }
        }
    }

    /// Peu de course avant le plan, puis trois courses par semaine : après « Recalculer », le plan repart d'elles.
    func testPlanRepartDesCoursesFaites() throws {
        let s = settings(terrain: .stairs)
        let start = StartingPoint(runMinutesPerWeek: 15, sessionsPerWeek: 1)
        let g = try PlanGenerator(settings: s, profile: profile, start: start).generate(today: today)
        let now = PlanCalendar.calendar.date(byAdding: .day, value: 36, to: today)!   // 6e semaine
        let planner = PlanChangePlanner(settings: s, profile: profile, start: start)
        let without = try planner.recalculateAll(plan: g.plan, today: now)
        let with = try planner.recalculateAll(plan: g.plan, recentRuns: runs(before: now, weeks: 5, minutes: [30, 35, 45]), today: now)
        let cut = PlanCalendar.string(planner.recalcStart(today: now))
        func week(_ p: TrainingPlan, _ n: Int) -> [PlannedSession] {
            let a = PlanCalendar.calendar.date(byAdding: .day, value: 7 * n, to: StrictDate.date(cut)!)!
            let b = PlanCalendar.calendar.date(byAdding: .day, value: 7, to: a)!
            return p.sessions.filter { $0.type == .run && $0.date >= PlanCalendar.string(a) && $0.date < PlanCalendar.string(b) }
        }
        func total(_ list: [PlannedSession]) -> Int { list.reduce(0) { $0 + ($1.plannedMinutes ?? 0) } }
        XCTAssertNil(without.settings.runAnchor)
        XCTAssertEqual(with.settings.runAnchor, RunAnchor(monday: cut, runMinutes: 110, longest: 45))
        XCTAssertEqual(week(with.plan, 0).count, 3, "trois courses, comme en vrai")
        XCTAssertGreaterThanOrEqual(total(week(with.plan, 0)), 105)
        XCTAssertLessThanOrEqual(total(week(with.plan, 0)), 121, "+10 % au plus sur les courses faites")
        XCTAssertGreaterThan(total(week(with.plan, 0)), total(week(without.plan, 0)) + 30)
        XCTAssertEqual(with.plan.sessions.filter { $0.date < cut }, g.plan.sessions.filter { $0.date < cut }, "le passé ne bouge pas")
        // Même calcul ensuite, sans relire les courses : le départ est gardé avec les réglages.
        let again = try PlanChangePlanner(settings: with.settings, profile: profile, start: start).recalculateAll(plan: with.plan, today: now)
        XCTAssertEqual(again.plan.sessions, with.plan.sessions)
        let data = try JSONEncoder().encode(with.settings)
        XCTAssertEqual(try JSONDecoder().decode(PlanSettings.self, from: data).runAnchor, with.settings.runAnchor)
    }

    /// Moins de courses que prévu, trop peu de semaines ou rien : le plan reste comme il était.
    func testCoursesFaitesNeBaissentPasLePlan() throws {
        let s = settings(terrain: .hilly, distance: .half)
        let start = StartingPoint(runMinutesPerWeek: 120, sessionsPerWeek: 3)
        let g = try PlanGenerator(settings: s, profile: profile, start: start).generate(today: today)
        let now = PlanCalendar.calendar.date(byAdding: .day, value: 36, to: today)!
        let planner = PlanChangePlanner(settings: s, profile: profile, start: start)
        let plain = try planner.recalculateAll(plan: g.plan, today: now)
        for items in [runs(before: now, weeks: 5, minutes: [20]), runs(before: now, weeks: 2, minutes: [60, 60, 60]), []] {
            let r = try planner.recalculateAll(plan: g.plan, recentRuns: items, today: now)
            XCTAssertEqual(r.plan.sessions, plain.plan.sessions)
            XCTAssertNil(r.settings.runAnchor)
        }
    }
}
