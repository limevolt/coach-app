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

    /// La sortie longue ne raccourcit jamais d'une semaine normale à l'autre.
    func testSortieLongueNeReculePas() throws {
        for (terrain, distance) in cases { for start in [30.0, 60, 75, 90, 120] { for minutes in [30, 45, 60] {
            for days in [Set([2, 4, 7]), Set([2, 3, 5, 6, 7])] {
                let g = try generate(settings(terrain: terrain, distance: distance, days: days, minutes: minutes), start: start)
                for (a, b) in zip(builds(g), builds(g).dropFirst()) {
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
                let limit = max(Double(a.runMinutes) * (adds ? 1.30 : 1.10), Double(a.runMinutes + (adds ? 25 : 5)))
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
                func week(_ p: TrainingPlan) -> [PlannedSession] { p.sessions.filter { $0.date >= from && $0.date < to } }
                func left(_ p: TrainingPlan) -> [String] { week(p).map { "\($0.date) \($0.title) \($0.plannedMinutes ?? 0)" } }
                func minutes(_ p: TrainingPlan, _ role: SessionRole) -> Int {
                    week(p).filter { $0.type == .run && PlanChangePlanner.slot($0) == role }.compactMap(\.plannedMinutes).max() ?? 0
                }
                let context = "départ \(start), jour \(day) : \(left(g.plan)) → \(left(r.plan))"
                if minutes(r.plan, .longRun) > 0 {
                    XCTAssertGreaterThanOrEqual(minutes(r.plan, .longRun), minutes(g.plan, .longRun), context)
                }
                if minutes(g.plan, .quality) > 0 {
                    XCTAssertLessThanOrEqual(minutes(r.plan, .quality), max(30, minutes(g.plan, .quality)) + 5, context)
                }
                XCTAssertGreaterThanOrEqual(left(r.plan).count, left(g.plan).count,
                                            "départ \(start), jour \(day) : \(left(g.plan)) → \(left(r.plan))")
            }
        } } }
    }

    /// Même chose pour une semaine écrite par une ancienne version (3 courses courtes, 75 min), changée le lundi.
    func testSemaineCourteDUneAncienneVersionGardeSesCourses() throws {
        var s = settings()
        s.goal = nil
        let sp = StartingPoint(runMinutesPerWeek: 75, sessionsPerWeek: 3)
        var plan = try PlanGenerator(settings: s, profile: profile, start: sp).generate(today: today).plan
        plan.sessions.removeAll { $0.date >= "2030-02-11" && $0.date < "2030-02-18" }
        for (i, day) in ["2030-02-12", "2030-02-14", "2030-02-17"].enumerated() {
            plan.sessions.append(PlannedSession(id: "ancienne-\(i)", date: day, type: .run, title: i == 2 ? "Sortie longue calme" : "Endurance fondamentale",
                                                run: RunWorkout.easy(totalMinutes: 25) { [RunStep(goal: StepGoal(type: "time", value: $0, unit: "min"))] }))
        }
        plan.sessions.sort { $0.date < $1.date }
        for offset in 35...36 {   // lundi, puis mardi avant la première séance
            let now = PlanCalendar.calendar.date(byAdding: .day, value: offset, to: today)!
            var goal = s
            goal.goal = GoalProfile(distance: .k10, terrain: .hilly)
            let r = try PlanChangePlanner(settings: s, profile: profile, start: sp).recalculate(with: goal, plan: plan, done: [], today: now)
            let week = r.plan.sessions.filter { $0.date >= "2030-02-11" && $0.date < "2030-02-18" && $0.type == .run }
            XCTAssertEqual(week.count, 3, "\(week.map { "\($0.date) \($0.title) \($0.plannedMinutes ?? 0)" })")
            XCTAssertLessThanOrEqual(week.reduce(0) { $0 + ($1.plannedMinutes ?? 0) }, 85)
        }
    }

    /// Zone à ménager : séances plus courtes, mais la sortie longue ne baisse pas de semaine en semaine.
    func testZoneAMenagerSortieLongueProgresse() throws {
        for zone in [BodyZone.knee, .calf] {
            var p = profile
            p.sparedZones = [zone]
            let g = try PlanGenerator(settings: settings(terrain: .hilly), profile: p,
                                      start: StartingPoint(runMinutesPerWeek: 90, sessionsPerWeek: 3)).generate(today: today)
            for (a, b) in zip(builds(g), builds(g).dropFirst()) {
                XCTAssertGreaterThanOrEqual(long(b), long(a), "\(zone) S\(b.week.index + 1)\n\(dump(g))")
            }
        }
    }

    /// Zone à ménager cochée en cours de semaine : les courses qui restent raccourcissent tout de suite. Déjà cochée :
    /// préciser son objectif ne les raccourcit pas une deuxième fois, ni la semaine d'après.
    func testZoneAMenagerEnCoursDeSemaine() throws {
        let s = settings(), start = StartingPoint(runMinutesPerWeek: 110, sessionsPerWeek: 3)
        var knee = profile
        knee.sparedZones = [.knee]
        let now = PlanCalendar.calendar.date(byAdding: .day, value: 44, to: today)!   // mercredi
        func long(_ p: TrainingPlan, _ from: String, _ to: String) -> Int {
            p.sessions.filter { $0.date >= from && $0.date < to && $0.type == .run && PlanChangePlanner.slot($0) == .longRun }
                .compactMap(\.plannedMinutes).max() ?? 0
        }
        let plain = try PlanGenerator(settings: s, profile: profile, start: start).generate(today: today).plan
        let added = try PlanChangePlanner(settings: s, profile: profile, start: start)
            .change(to: s, profile: knee, plan: plain, today: now)
        let before = long(plain, "2030-02-18", "2030-02-25")
        XCTAssertEqual(long(added.plan, "2030-02-18", "2030-02-25"), Int(Double(before) * 0.8 / 5) * 5)
        let spared = try PlanGenerator(settings: s, profile: knee, start: start).generate(today: today).plan
        var goal = s
        goal.goal = GoalProfile(distance: .k10, terrain: .hilly)
        let changed = try PlanChangePlanner(settings: s, profile: knee, start: start).change(to: goal, plan: spared, today: now)
        XCTAssertEqual(long(changed.plan, "2030-02-18", "2030-02-25"), long(spared, "2030-02-18", "2030-02-25"))
        XCTAssertGreaterThanOrEqual(long(changed.plan, "2030-03-04", "2030-03-11"), long(spared, "2030-02-18", "2030-02-25"))
    }

    /// Petit départ, 3 jours cochés : le plan arrive à 3 courses, sans jamais raccourcir la sortie longue.
    func testPetitDepartArriveATroisCourses() throws {
        for start in [30.0, 45, 60, 75] {
            let g = try generate(settings(terrain: .hilly), start: start)
            let weeks = builds(g)
            XCTAssertEqual(weeks.last?.sessions.count, 3, "départ \(start)\n\(dump(g))")
            XCTAssertGreaterThanOrEqual(weeks.map(long).max() ?? 0, start == 30 ? 40 : 45, "départ \(start)\n\(dump(g))")
        }
    }

    /// Une course s'ajoute : +25 min ou +30 % au plus, semaine suivante stable, 4 semaines entre deux ajouts, aucun ajout
    /// juste avant l'affûtage. En « Doux » : aucune hausse pendant 4 semaines.
    func testCourseAjouteePuisSemaineStable() throws {
        for level in [PlanIntensity.gentle, .moderate, .firm] { for start in [30.0, 60, 85, 120] { for minutes in [30, 60] {
            var s = settings(terrain: .hilly, days: [1, 2, 4, 6, 7], minutes: minutes)
            s.intensity = level
            let g = try generate(s, start: start)
            let weeks = builds(g)
            let taper = g.weeks.first { $0.week.phase == .taper }?.week.index ?? 99
            var lastAdd = -9
            for (a, b) in zip(weeks, weeks.dropFirst()) {
                let i = b.week.index
                let context = "\(level) départ \(start) S\(i + 1)\n\(dump(g))"
                if b.runMinutes > max(a.runMinutes + 5, Int(Double(a.runMinutes) * 1.10)) {
                    XCTAssertGreaterThan(b.sessions.count, a.sessions.count, context)
                    XCTAssertLessThanOrEqual(Double(b.runMinutes), max(Double(a.runMinutes) * 1.3, Double(a.runMinutes + 25)), context)
                    XCTAssertGreaterThanOrEqual(i - lastAdd, 4, context)
                    XCTAssertLessThan(i + 3, taper, context)
                    lastAdd = i
                } else if i - lastAdd < (level == .gentle ? 4 : 2) {
                    XCTAssertLessThanOrEqual(b.runMinutes, a.runMinutes, context)
                }
            }
        } } }
    }

    /// Après une semaine allégée, la course repart au-dessus du niveau d'avant : +10 % (ou +5 min) au plus, sans course en
    /// plus. Si une course venait de s'ajouter avant la semaine allégée, la semaine suivante reste stable.
    func testHausseApresSemaineAllegee() throws {
        var raised = 0, held = 0
        for level in [PlanIntensity.gentle, .moderate, .firm] { for start in [30.0, 45, 55, 60, 65, 70, 75, 80, 90, 105, 120] { for (terrain, distance) in cases {
            var s = settings(terrain: terrain, distance: distance, days: start < 90 && start > 45 ? [1, 2, 4, 6, 7] : [2, 4, 7])
            s.intensity = level
            let g = try generate(s, start: start)
            for (i, w) in g.weeks.enumerated() where w.week.isDeload && i >= 2 && i + 1 < g.weeks.count {
                let before = g.weeks[i - 1], after = g.weeks[i + 1]
                guard after.week.phase != .taper, !before.week.isDeload, !g.weeks[i - 2].isPartial else { continue }
                let context = "\(level) départ \(start) S\(i + 2)\n\(dump(g))"
                func runs(_ w: GeneratedWeek) -> Int { w.sessions.filter { $0.kind.module == .run }.count }
                let rate = level == .gentle ? 1.05 : 1.10
                XCTAssertLessThanOrEqual(after.runMinutes, max(before.runMinutes + 5, Int(Double(before.runMinutes) * rate)), context)
                XCTAssertLessThanOrEqual(runs(after), runs(before), context)
                XCTAssertLessThan(w.runMinutes, before.runMinutes, context)
                if !g.weeks[i - 2].week.isDeload, runs(before) > runs(g.weeks[i - 2]) {
                    XCTAssertLessThanOrEqual(after.runMinutes, before.runMinutes, context)
                    if level != .gentle { held += 1 }
                } else if after.runMinutes > before.runMinutes { raised += 1 }
            }
        } } }
        XCTAssertGreaterThan(raised, 60, "la course monte bien après les semaines allégées")
        XCTAssertGreaterThan(held, 0, "le cas « course ajoutée puis semaine allégée » est bien couvert")
    }

    /// Mise à jour du coach sur un plan commencé : lundi prochain ne rattrape pas les hausses des semaines passées. On
    /// raccourcit les courses d'un plan pour imiter une version plus prudente.
    func testMiseAJourNeFaitPasBondirLePlan() throws {
        var strict = 0, carried = 0
        for start in [60.0, 90, 120] { for week in 3...11 { for factor in [0.6, 0.75] {
            let s = settings(terrain: .hilly, distance: .half)
            let g = try generate(s, start: start)
            var old = g.plan
            for i in old.sessions.indices where old.sessions[i].type == .run {
                guard var run = old.sessions[i].run, run.isContinuous, let m = old.sessions[i].plannedMinutes else { continue }
                let goal = max(20, Double(Int(Double(m) * factor / 5) * 5))
                run.warmup = nil; run.cooldown = nil
                run.blocks = [RunBlock(iterations: 1, steps: [RunStep(purpose: "work", goal: StepGoal(type: "time", value: goal, unit: "min"))])]
                old.sessions[i].run = run
            }
            let now = Calendar.current.date(byAdding: .day, value: 7 * week + 2, to: today)!
            let planner = PlanChangePlanner(settings: s, profile: profile,
                                            start: StartingPoint(runMinutesPerWeek: start, sessionsPerWeek: 3))
            let r = try planner.recalculateAll(plan: old, base: old, today: now)
            func minutes(_ p: TrainingPlan, _ w: GeneratedWeek) -> (Int, Int) {
                let from = PlanCalendar.string(w.week.monday)
                let to = PlanCalendar.string(Calendar.current.date(byAdding: .day, value: 7, to: w.week.monday)!)
                let runs = p.sessions.filter { $0.type == .run && $0.date >= from && $0.date < to }
                return (runs.reduce(0) { $0 + ($1.plannedMinutes ?? 0) }, runs.count)
            }
            let cut = planner.recalcStart(today: now)
            let normal = g.weeks.filter { !$0.week.isDeload && $0.week.phase != .taper && !$0.isPartial }
            guard let before = normal.last(where: { $0.week.monday < cut }), let after = normal.first(where: { $0.week.monday >= cut }) else { continue }
            let (was, count) = minutes(old, before), (new, newCount) = minutes(r.plan, after)
            let context = "départ \(start), semaine \(week + 1), × \(factor) : \(was) (\(count)) → \(new) (\(newCount))"
            XCTAssertLessThanOrEqual(new, max(was + 25, Int(Double(was) * 1.3)), context)
            // Courses déjà assez longues, ou aucun départ noté : la hausse normale, pas plus.
            // (+3 min : la durée écrite d'une séance d'intervalles s'écarte un peu de celle du calcul.)
            let from = PlanCalendar.string(before.week.monday)
            let to = PlanCalendar.string(Calendar.current.date(byAdding: .day, value: 7, to: before.week.monday)!)
            let short = old.sessions.contains { $0.type == .run && $0.date >= from && $0.date < to && ($0.plannedMinutes ?? 0) < 30 }
            if r.settings.runCarry == nil || (!short && newCount <= count) {
                XCTAssertLessThanOrEqual(Double(new), max(Double(was + 5), Double(was) * 1.10) + 3, context)
                strict += 1
            }
            if r.settings.runCarry != nil { carried += 1 }
            XCTAssertGreaterThanOrEqual(new, was - 5, context)
            // Refait encore avec la même version : rien ne bouge.
            let again = try PlanChangePlanner(settings: r.settings, profile: profile, start: planner.start)
                .recalculateAll(plan: r.plan, base: r.plan, today: now)
            XCTAssertEqual(again.plan.sessions, r.plan.sessions, context)
        } } }
        XCTAssertGreaterThan(strict, 10, "le cas des courses déjà assez longues est bien couvert")
        XCTAssertGreaterThan(carried, 20, "le départ noté sert vraiment")
        // Même version, plan intact : aucun départ à noter.
        let s = settings(terrain: .hilly, distance: .half), g = try generate(s, start: 90)
        let p = PlanChangePlanner(settings: s, profile: profile, start: StartingPoint(runMinutesPerWeek: 90, sessionsPerWeek: 3))
        for week in 0...12 {
            let now = Calendar.current.date(byAdding: .day, value: 7 * week + 2, to: today)!
            XCTAssertNil(try p.recalculateAll(plan: g.plan, base: g.plan, today: now).settings.runCarry, "semaine \(week + 1)")
        }
    }

    /// Une course ajoutée 2 ou 3 semaines avant la mise à jour compte encore : 4 semaines entre deux ajouts.
    func testMiseAJourSeSouvientDeLaCourseAjoutee() throws {
        let s = settings(terrain: .hilly, distance: .half, days: [1, 2, 4, 6, 7])
        let g = try generate(s, start: 60)
        let weeks = builds(g)
        let add = try XCTUnwrap(zip(weeks, weeks.dropFirst()).first { $1.sessions.count > $0.sessions.count }?.1)
        for later in 1...3 {
            let cut = Calendar.current.date(byAdding: .day, value: 7 * later, to: add.week.monday)!
            var fast = g
            for i in fast.weeks.indices where fast.weeks[i].week.monday >= cut {
                for j in fast.weeks[i].sessions.indices { fast.weeks[i].sessions[j].minutes *= 2 }
            }
            fast.plan.sessions = g.plan.sessions.map { s in
                var s = s
                guard var run = s.run, run.isContinuous, let m = s.plannedMinutes else { return s }
                run.warmup = nil; run.cooldown = nil
                run.blocks = [RunBlock(iterations: 1, steps: [RunStep(purpose: "work", goal: StepGoal(type: "time", value: Double(m) * 1.5, unit: "min"))])]
                s.run = run
                return s
            }
            let carry = try XCTUnwrap(RunCarry.measured(old: g.plan.sessions, generated: fast, cut: cut, settings: s, sparedZones: []))
            let short = carry.addedOn == PlanCalendar.string(cut)
            XCTAssertTrue(short || carry.addedOn == PlanCalendar.string(add.week.monday), "\(later) : \(carry)")
        }
    }

    /// Le nouveau départ est enregistré avec les réglages, sinon le prochain calcul repartirait d'ailleurs.
    func testNouveauDepartAEnregistrer() throws {
        let s = settings(terrain: .hilly)
        let g = try generate(s, start: 60)
        var result = PlanChangeResult(plan: g.plan, settings: s, keptIds: [])
        XCTAssertFalse(result.movesStart(from: s))
        result.settings.runCarry = RunCarry(monday: "2030-02-04", runMinutes: 90, longest: 40, runs: 3, addedOn: nil)
        XCTAssertTrue(result.movesStart(from: s))
        let read = try JSONDecoder().decode(PlanSettings.self, from: JSONEncoder().encode(result.settings))
        XCTAssertEqual(read.runCarry, result.settings.runCarry)
    }

    /// Plan changé le lundi de la semaine où une course s'ajoute : la semaine suivante ne monte pas pour autant.
    func testChangementPendantLaSemaineDAjout() throws {
        let s = settings(terrain: .flat, days: [2, 4, 5, 7]), start = StartingPoint(runMinutesPerWeek: 75, sessionsPerWeek: 3)
        let g = try PlanGenerator(settings: s, profile: profile, start: start).generate(today: today)
        let weeks = builds(g)
        let add = try XCTUnwrap(zip(weeks, weeks.dropFirst()).first { $1.runMinutes > $0.runMinutes + 10 }?.1)
        var goal = s
        goal.goal = GoalProfile(distance: .k10, terrain: .hilly)
        let r = try PlanChangePlanner(settings: s, profile: profile, start: start)
            .change(to: goal, plan: g.plan, today: add.week.monday.addingTimeInterval(28_800))
        func total(_ n: Int) -> Int {
            let a = PlanCalendar.string(PlanCalendar.calendar.date(byAdding: .day, value: 7 * n, to: add.week.monday)!)
            let b = PlanCalendar.string(PlanCalendar.calendar.date(byAdding: .day, value: 7 * n + 7, to: add.week.monday)!)
            // Séances écrites en intervalles : leur durée estimée dépend du contenu, on compte les courses faciles et le nombre.
            return r.plan.sessions.filter { $0.type == .run && $0.date >= a && $0.date < b && PlanChangePlanner.slot($0) != .quality }
                .reduce(0) { $0 + ($1.plannedMinutes ?? 0) }
        }
        XCTAssertGreaterThan(total(0), 0)
        XCTAssertLessThanOrEqual(total(1), total(0), "semaine \(add.week.index + 2) stable")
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

    /// Moins de 4 semaines avant l'épreuve : le plan ne monte plus, même avec beaucoup de courses faites.
    func testPasDeHausseJusteAvantLEpreuve() throws {
        let s = settings(terrain: .hilly)
        let start = StartingPoint(runMinutesPerWeek: 30, sessionsPerWeek: 2)
        let g = try PlanGenerator(settings: s, profile: profile, start: start).generate(today: today)
        let planner = PlanChangePlanner(settings: s, profile: profile, start: start)
        for (offset, raised) in [(7 * 11, true), (7 * 12 + 1, false), (7 * 13 + 1, false)] {
            let now = PlanCalendar.calendar.date(byAdding: .day, value: offset, to: today)!
            let r = try planner.recalculateAll(plan: g.plan, recentRuns: runs(before: now, weeks: 5, minutes: [45, 45, 60]), today: now)
            XCTAssertEqual(r.settings.runAnchor != nil, raised, "jour \(offset)")
        }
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
