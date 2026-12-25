// PlanGeneratorTests.swift — coach local (#43) : création du plan sur des sportifs fictifs.
// Chaque scénario vérifie les règles décidées (#43, #47, #48, #49) sur tout le plan.

import XCTest
@testable import Coach

final class PlanGeneratorTests: XCTestCase {
    /// Lundi 7 janvier 2030, midi.
    private let today = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!

    private func settings(objective: PlanObjective = .fitness,
                          modules: [ModuleChoice] = [ModuleChoice(module: .run)],
                          principal: CoachModuleID = .run,
                          days: Set<Int> = [2, 4, 7],
                          gymDays: Set<Int> = [],
                          minutes: Int = 60,
                          startLevel: StartLevelSource = .health,
                          twoPerDay: Bool = false) -> PlanSettings {
        var s = PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive", objective: objective,
                             modules: modules, principal: principal, trainingDays: days, sessionMinutes: minutes,
                             gymDays: gymDays, startLevel: startLevel, startDate: "2030-01-07")
        s.allowTwoSessionsPerDay = twoPerDay
        return s
    }

    private func generate(_ s: PlanSettings, profile: AthleteProfile = AthleteProfile(),
                          start: StartingPoint = .unknown, file: StaticString = #filePath, line: UInt = #line) throws -> GeneratedPlan {
        let plan = try PlanGenerator(settings: s, profile: profile, start: start).generate(today: today)
        checkRules(plan, settings: s, profile: profile, file: file, line: line)
        return plan
    }

    /// Règles valables pour tout plan généré.
    private func checkRules(_ g: GeneratedPlan, settings s: PlanSettings, profile: AthleteProfile,
                            file: StaticString, line: UInt) {
        XCTAssertEqual(g.plan.validationErrors(), [], "plan au format valide", file: file, line: line)
        XCTAssertFalse(g.plan.sessions.isEmpty, file: file, line: line)

        // Jours à la suite, du premier lundi au dernier dimanche : règles d'enchaînement.
        var loads: [DayLoad] = []
        for week in g.weeks {
            for iso in 1...7 {
                let kinds = week.sessions.filter { $0.isoDay == iso }.map(\.kind)
                loads.append(DayLoad(kinds))
                if !s.allowTwoSessionsPerDay {
                    XCTAssertLessThanOrEqual(kinds.count, 1, "une séance par jour", file: file, line: line)
                } else if kinds.count == 2 {
                    XCTAssertEqual(kinds[0].module, .run, file: file, line: line)
                    XCTAssertTrue(kinds[0].countsAsHard, "le renfo suit une course dure", file: file, line: line)
                    XCTAssertEqual(kinds[1].module, .strength, file: file, line: line)
                }
            }
            let used = Set(week.sessions.map(\.isoDay))
            XCTAssertLessThan(used.count, 7, "au moins un jour de repos complet", file: file, line: line)
            XCTAssertTrue(used.isSubset(of: s.effectiveTrainingDays), "seulement les jours possibles", file: file, line: line)

            for session in week.sessions {
                if session.kind == .longRunEasy || session.kind == .longRunProgressive {
                    XCTAssertLessThanOrEqual(session.minutes, s.defaultLongRunMinutes, file: file, line: line)
                } else if session.kind != .martialCrossClass {
                    XCTAssertLessThanOrEqual(session.minutes, s.sessionMinutes, "durée d'une séance respectée", file: file, line: line)
                }
                if session.kind == .martialCrossSolo && !profile.homeEquipment.contains(.punchingBag) {
                    XCTAssertTrue(s.gymDays.contains(session.isoDay), "martial cross seul à la salle", file: file, line: line)
                }
                if let event = s.objective.eventDate {
                    XCTAssertLessThan(session.date, event, "avant l'événement", file: file, line: line)
                }
            }
        }
        let intensity = s.intensity
        if intensity.hardPairsPerWeek == 0 {
            XCTAssertEqual(PlanRules.violations(loads), [], "jamais deux jours durs d'affilée, rien pour les jambes la veille d'une séance clé",
                           file: file, line: line)
        } else {
            // Soutenu / Intense (#57) : paires de jours durs comptées semaine par semaine (avec le dimanche d'avant).
            for w in 0..<g.weeks.count {
                let window = (w == 0 ? [DayLoad.rest] : [loads[w * 7 - 1]]) + Array(loads[(w * 7)..<(w * 7 + 7)])
                XCTAssertEqual(PlanRules.violations(window, hardPairs: intensity.hardPairsPerWeek,
                                                    legsPairAllowed: intensity.legsPairAllowed), [],
                               "semaine \(w + 1) : paires de jours durs permises seulement", file: file, line: line)
            }
        }
        for i in 0..<max(0, loads.count - 2) {
            XCTAssertFalse(loads[i].hard && loads[i + 1].hard && loads[i + 2].hard, "jamais trois jours durs de suite",
                           file: file, line: line)
        }

        // Le contenu tient dans la durée prévue (parties chronométrées).
        let minutesById = Dictionary(uniqueKeysWithValues: zip(g.plan.sessions.map(\.id),
                                                               g.weeks.flatMap(\.sessions).map(\.minutes)))
        for session in g.plan.sessions {
            let limit = (minutesById[session.id] ?? 0) * 60
            if let run = session.run {
                XCTAssertLessThanOrEqual(Self.timedSeconds(run), limit, "\(session.title) tient dans sa durée", file: file, line: line)
            }
            if let circuit = session.circuit, session.title != SessionKind.martialCrossClass.label {
                XCTAssertLessThanOrEqual(circuit.totalSeconds, limit, "martial cross dans sa durée", file: file, line: line)
            }
        }
    }

    static func timedSeconds(_ run: RunWorkout) -> Int {
        func sec(_ step: RunStep?) -> Double {
            guard let step, step.goal.type == "time", let v = step.goal.value else { return 0 }
            return step.goal.unit == "s" ? v : v * 60
        }
        let blocks = run.blocks.reduce(0.0) { $0 + Double($1.iterations) * $1.steps.reduce(0.0) { $0 + sec($1) } }
        return Int((sec(run.warmup) + blocks + sec(run.cooldown)).rounded())
    }

    // MARK: Calendrier

    func testPhasesOfAnEventPlan() {
        XCTAssertEqual(PlanCalendar.eventPhases(20).filter { $0 == .base }.count, 6)
        XCTAssertEqual(PlanCalendar.eventPhases(20).filter { $0 == .taper }.count, 2)
        XCTAssertEqual(PlanCalendar.eventPhases(20).last, .taper)
        XCTAssertFalse(PlanCalendar.eventPhases(6).contains(.base), "plan court : pas de phase de base")
        XCTAssertEqual(PlanCalendar.eventPhases(3), [.maintenance, .maintenance, .taper])
    }

    func testEventOnEveryDayOfTheWeek() {
        // Lundi 7 janvier 2030 : événement du lundi 18 mars au dimanche 24 mars.
        for day in 18...24 {
            let event = StrictDate.date(String(format: "2030-03-%02d", day))!
            let weeks = PlanCalendar.weeks(firstDay: today, eventDate: event)
            let lastDay = PlanCalendar.lastTrainingDay(before: event)
            XCTAssertEqual(PlanCalendar.monday(of: lastDay), weeks.last!.monday, "dernière semaine = celle du dernier jour d'entraînement (\(day))")
            let tapers = weeks.filter { $0.phase == .taper }.count
            XCTAssertTrue((1...2).contains(tapers), "\(day) : \(tapers) semaines d'affûtage")
        }
    }

    func testDeloadWeeks() {
        let event = StrictDate.date("2030-05-26")!
        let weeks = PlanCalendar.weeks(firstDay: today, eventDate: event)
        XCTAssertEqual(weeks.count, 20)
        XCTAssertEqual(weeks.filter(\.isDeload).map(\.index), [3, 7, 11, 15])
        XCTAssertFalse(weeks.contains { $0.isDeload && $0.phase == .taper })
    }

    func testRunVolumeRules() {
        let weeks = PlanCalendar.weeks(firstDay: today, eventDate: StrictDate.date("2030-05-26")!)
        let v = PlanCalendar.runMinutes(weeks: weeks, start: 100, weeklyIncrease: 0.25, capacity: 10_000)
        var lastBuild: Double?
        var peak = 0.0
        for (week, minutes) in zip(weeks, v) {
            switch week.phase {
            case .taper:
                XCTAssertLessThanOrEqual(minutes, peak * 0.6 + 0.001, "affûtage : volume réduit de 40 % au moins")
            default:
                if week.isDeload {
                    XCTAssertEqual(minutes, (lastBuild ?? 0) * PlanCalendar.deloadFactor, accuracy: 0.001)
                } else {
                    if let lastBuild {
                        XCTAssertLessThanOrEqual(minutes, lastBuild * 1.10 + 0.001, "jamais plus de +10 %, semaine allégée entre deux ou non")
                    }
                    lastBuild = minutes
                    peak = max(peak, minutes)
                }
            }
        }
        XCTAssertEqual(v.last!, peak * 0.5, accuracy: 0.001)
        let capped = PlanCalendar.runMinutes(weeks: weeks, start: 100, weeklyIncrease: 0.10, capacity: 120)
        XCTAssertLessThanOrEqual(capped.max()!, 120)
    }

    // MARK: Âge (#210) : la même équipe fictive, avec des âges différents

    private func athlete(_ age: AgeBand?) -> AthleteProfile {
        var p = AthleteProfile()
        p.ageBand = age
        return p
    }

    func testAgeIsOptionalAndChangesNothingBefore50() throws {
        let old = Data(#"{"schemaVersion":1}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(AthleteProfile.self, from: old).ageBand)
        let unknown = Data(#"{"schemaVersion":1,"ageBand":"autre"}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(AthleteProfile.self, from: unknown).ageBand)
        var s = settings(objective: .event(name: "Course de démo", date: "2030-05-26"), days: [2, 3, 4, 6, 7])
        s.intensity = .intense
        let start = StartingPoint(runMinutesPerWeek: 150)
        XCTAssertEqual(try generate(s, profile: athlete(nil), start: start).plan,
                       try generate(s, profile: athlete(.under50), start: start).plan)
    }

    private func runTotals(_ g: GeneratedPlan) -> [Int] {
        g.weeks.map { $0.sessions.filter { $0.kind.module == .run }.reduce(0) { $0 + $1.minutes } }
    }

    func testOlderAthletesProgressMoreGently() throws {
        var s = settings(objective: .event(name: "Course de démo", date: "2030-05-26"),
                         modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength)],
                         days: [1, 2, 3, 4, 6, 7], minutes: 90)
        s.intensity = .intense
        let start = StartingPoint(runMinutesPerWeek: 120)
        let young = try generate(s, profile: athlete(.under50), start: start)
        let older = try generate(s, profile: athlete(.sixtyPlus), start: start)
        XCTAssertLessThan(runTotals(older).reduce(0, +), runTotals(young).reduce(0, +))
        // L'intensité reste : autant de séances dures de course dans le plan.
        // (à nombre de courses égal : moins de volume peut donner une course de moins, #177).
        func hardRuns(_ w: GeneratedWeek) -> Int { w.sessions.filter { $0.kind.module == .run && $0.kind.countsAsHard }.count }
        func runs(_ w: GeneratedWeek) -> Int { w.sessions.filter { $0.kind.module == .run }.count }
        let same = zip(older.weeks, young.weeks).filter { runs($0) == runs($1) }
        XCTAssertGreaterThan(same.count, older.weeks.count / 2)
        for (o, y) in same { XCTAssertEqual(hardRuns(o), hardRuns(y), "S\(o.week.index + 1)") }
        for w in older.weeks {
            let hard = (1...7).map { d in w.sessions.contains { $0.isoDay == d && $0.kind.countsAsHard } }
            XCTAssertLessThanOrEqual(zip(hard, hard.dropFirst()).filter { $0 && $1 }.count, 1)
        }
    }

    // Relecture : avec des séances de 5 en 5 min, +5 ou +8 % d'un petit volume ne montait jamais et la sortie longue raccourcissait.
    func testSmallVolumeStillProgresses() throws {
        for (age, level) in [(AgeBand.sixtyPlus, PlanIntensity.moderate), (.fifties, .moderate), (.under50, .gentle)] {
            var s = settings(objective: .event(name: "Course de démo", date: "2030-05-26"), days: [2, 4, 7], minutes: 60)
            s.intensity = level
            let g = try generate(s, profile: athlete(age))
            let build = g.weeks.filter { !$0.week.isDeload && $0.week.phase != .taper }
            func total(_ w: GeneratedWeek) -> Int { w.sessions.filter { $0.kind.module == .run }.reduce(0) { $0 + $1.minutes } }
            func long(_ w: GeneratedWeek) -> Int { w.sessions.filter { $0.kind.isKeySession && $0.kind.module == .run && !$0.kind.countsAsHard }.map(\.minutes).max() ?? 0 }
            let first = try XCTUnwrap(build.dropFirst().first), peak = build.dropFirst().map(total).max() ?? 0
            XCTAssertGreaterThan(peak, total(first), "\(age), \(level)")
            XCTAssertGreaterThanOrEqual(build.dropFirst().map(long).max() ?? 0, long(first), "\(age), \(level)")
        }
    }

    // Même calcul qu'à la génération : le volume réel (de 5 en 5 min) ne s'éloigne jamais de plus d'une marche de la hausse permise.
    func testRepriseAPetitVolumeResteDouce() throws {
        for (level, rate) in [(PlanIntensity.gentle, 0.05), (.moderate, 0.10)] {
            var s = settings(objective: .event(name: "Course de démo", date: "2030-05-26"), days: [2, 4, 7], minutes: 60)
            s.intensity = level
            let g = try generate(s, profile: athlete(nil), start: StartingPoint(runMinutesPerWeek: 60))
            let builds = zip(g.weeks, runTotals(g)).filter { !$0.0.week.isDeload && $0.0.week.phase != .taper }
            let totals = builds.map(\.1), counts = builds.map { $0.0.sessions.filter { $0.kind.module == .run }.count }
            for i in totals.indices.dropFirst(2) where i + 3 < totals.count {
                // Une course ajoutée (#177) remplace une des 3 hausses : +25 min ou +30 % au plus.
                let two = Double(totals[i]) * pow(1 + rate, 2)
                let ceiling = counts[i + 3] > counts[i]
                    ? (level == .gentle && counts[i] > 1 ? two * pow(1 + rate, 4) + 5 : max(two * 1.3, two + 25)) : Double(totals[i]) * pow(1 + rate, 3) + 10
                XCTAssertLessThanOrEqual(Double(totals[i + 3]), ceiling, "\(level), semaine \(i + 1)")
            }
        }
    }

    func testChangerDAgeGardeLePasse() {
        var p = athlete(.fifties)
        p.ageBandFrom = "2030-01-15"
        p.changeAge(to: .sixtyPlus, today: "2030-03-04")
        XCTAssertEqual(p.ageBandFrom, "2030-01-15", "même hausse permise : rien à recalculer")
        XCTAssertNil(p.ageBand(week: "2030-01-07"))
        XCTAssertEqual(p.ageBand(week: "2030-01-21"), .sixtyPlus)
        p.changeAge(to: .under50, today: "2030-03-04")
        XCTAssertEqual(p.ageBandFrom, "2030-03-04")
        p.changeAge(to: nil, today: "2030-03-04")
        XCTAssertNil(p.ageBandFrom)
    }

    // Âge donné en cours de plan : les semaines d'avant gardent leur volume, la hausse ralentit ensuite.
    func testAgeGivenMidPlanCountsFromThatDay() throws {
        let s = settings(objective: .event(name: "Course de démo", date: "2030-05-26"), days: [2, 3, 4, 6, 7], minutes: 90)
        let start = StartingPoint(runMinutesPerWeek: 150)
        let before = runTotals(try generate(s, profile: athlete(nil), start: start))
        var p = athlete(.sixtyPlus)
        p.ageBandFrom = "2030-03-04"
        let g = try generate(s, profile: p, start: start)
        let after = runTotals(g)
        for (i, w) in g.weeks.enumerated() where PlanCalendar.string(w.week.monday) < "2030-03-04" {
            XCTAssertEqual(after[i], before[i], "semaine \(i + 1)")
        }
        XCTAssertLessThan(after.reduce(0, +), before.reduce(0, +))
    }

    func testAgeIsKeptAndCanBeRemoved() throws {
        var p = athlete(.fifties)
        p.ageBandFrom = "2030-01-07"
        let read = try JSONDecoder().decode(AthleteProfile.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(read, p)
        XCTAssertEqual(read.maxLearnedIncrease, 0.20)
        XCTAssertEqual(athlete(nil).maxLearnedIncrease, 0.30)
        XCTAssertEqual(athlete(.sixtyPlus).maxLearnedIncrease, 0.15)
    }

    // MARK: Scénarios fictifs

    func testBeginnerTwoDaysFitness() throws {
        let s = settings(days: [2, 6], minutes: 30, startLevel: .test)
        let g = try generate(s)
        XCTAssertEqual(g.weeks.count, PlanCalendar.fitnessHorizonWeeks)
        for week in g.weeks {
            XCTAssertLessThanOrEqual(week.sessions.count, 2)
            let hard = week.sessions.filter { $0.kind.countsAsHard && !$0.isTest }
            XCTAssertLessThanOrEqual(hard.count, 1, "au plus une séance d'intensité par semaine")
        }
        XCTAssertTrue(g.weeks[0].sessions.contains(where: \.isTest), "séance test la première semaine")
        XCTAssertTrue(g.weeks[0].sessions.allSatisfy { $0.minutes <= 30 }, "niveau inconnu : rien de plus long qu'une séance au départ")
        XCTAssertEqual(g.weeks.flatMap(\.sessions).filter(\.isTest).count, 1)
        XCTAssertNil(g.plan.goals)
    }

    func testConfirmedRunnerTwentyWeeks() throws {
        var profile = AthleteProfile()
        profile.staircases = [Staircase(id: "s1", name: "Escalier du parc", steps: 300, climbSec: nil)]
        profile.homeEquipment = [.dumbbells, .bands]
        let s = settings(objective: .event(name: "Trail des Crêtes", date: "2030-05-26"),
                         modules: [ModuleChoice(module: .run, variants: [.urban, .stairs]),
                                   ModuleChoice(module: .strength, variants: [.gym, .home])],
                         days: [1, 2, 4, 6, 7], gymDays: [2, 4], minutes: 60)
        let g = try generate(s, profile: profile, start: StartingPoint(runMinutesPerWeek: 150))
        XCTAssertEqual(g.weeks.count, 20)
        XCTAssertEqual(g.report.phasesLabel, "Base 6 · Développement 6 · Spécifique 6 · Affûtage 2")
        XCTAssertEqual(g.plan.goals?.first?.date, "2030-05-26")

        let kinds = g.weeks.flatMap(\.sessions).map(\.kind)
        XCTAssertTrue(kinds.contains(.stairsEndurance), "escaliers en phase spécifique")
        XCTAssertTrue(kinds.contains(.runnerCore), "socle coureur dès que la course est active")
        XCTAssertTrue(g.weeks.allSatisfy { $0.sessions.contains { $0.kind == .longRunEasy || $0.kind == .longRunProgressive } || $0.week.phase == .taper },
                      "une sortie longue chaque semaine")

        // Environ 80 % facile : au plus 2 séances de course dures par semaine.
        for week in g.weeks {
            XCTAssertLessThanOrEqual(week.sessions.filter { $0.kind.module == .run && $0.kind.countsAsHard }.count, 2)
        }
        // Semaine allégée : moins de course que la semaine d'avant.
        for (i, week) in g.weeks.enumerated() where week.week.isDeload && i > 0 {
            XCTAssertLessThan(week.runMinutes, g.weeks[i - 1].runMinutes)
        }
        // Hausse réelle : +10 % au plus d'une semaine de progression à l'autre, semaine allégée entre deux ou non.
        var lastBuild: Int?
        for week in g.weeks where week.week.phase != .taper && !week.isPartial {
            if week.week.isDeload { continue }
            if let lastBuild {
                XCTAssertLessThanOrEqual(week.runMinutes, Int(Double(lastBuild) * 1.10),
                                         "semaine \(week.week.index + 1)")
            }
            lastBuild = week.runMinutes
        }
        // Semaine de l'événement : pas de sortie longue, rien de dur dans les 3 derniers jours, repos la veille.
        let event = StrictDate.date("2030-05-26")!
        let last = g.weeks.last!
        XCTAssertFalse(last.sessions.contains { $0.kind == .longRunEasy || $0.kind == .longRunProgressive })
        for session in last.sessions {
            let left = Calendar.current.dateComponents([.day], from: session.date, to: event).day!
            XCTAssertGreaterThan(left, 1, "repos la veille")
            if left <= PlanGenerator.easyDaysBeforeEvent { XCTAssertFalse(session.kind.countsAsHard) }
        }
        XCTAssertFalse(g.weeks.flatMap(\.sessions).contains(where: \.isTest), "niveau connu : pas de séance test")
    }

    func testVeryShortPlanIsMaintenanceOnly() throws {
        let s = settings(objective: .event(name: "Course des collines", date: "2030-01-27"))
        let g = try generate(s)
        XCTAssertEqual(g.weeks.map(\.week.phase), [.maintenance, .maintenance, .taper])
        XCTAssertEqual(g.report.warnings, [.maintenanceOnly])
        let runs = g.weeks.map(\.runMinutes)
        XCTAssertLessThanOrEqual(runs[1], runs[0], "entretien : pas de hausse de volume")
    }

    func testMartialCrossSoloOnlyOnGymDay() throws {
        let s = settings(modules: [ModuleChoice(module: .run), ModuleChoice(module: .martialCross)],
                         days: [1, 3, 6], gymDays: [3], minutes: 45)
        let g = try generate(s)
        let mc = g.weeks.flatMap(\.sessions).filter { $0.kind == .martialCrossSolo }
        XCTAssertFalse(mc.isEmpty)
        XCTAssertTrue(mc.allSatisfy { $0.isoDay == 3 })
        let circuit = g.plan.sessions.first { $0.type == .circuit }?.circuit
        XCTAssertEqual(circuit?.workSec, 120, "45 min : ateliers de 2 min")
        XCTAssertEqual(circuit?.rounds, 5, "5 tours en 45 min (#49)")
        XCTAssertLessThanOrEqual(circuit?.totalSeconds ?? .max, 45 * 60)
    }

    func testGroupClassIsKeptAndProtected() throws {
        let s = settings(modules: [ModuleChoice(module: .run),
                                   ModuleChoice(module: .martialCross, martialCrossMode: .group, classDay: 4, classTime: "19:00")],
                         days: [1, 3, 6])
        let g = try generate(s)
        for week in g.weeks {
            XCTAssertTrue(week.sessions.contains { $0.kind == .martialCrossClass && $0.isoDay == 4 }, "le cours chaque jeudi")
        }
        XCTAssertTrue(g.plan.sessions.filter { $0.type == .circuit }.allSatisfy { $0.time == "19:00" })
    }

    /// #200 : renfo en salle seulement, avec le jour du cours pour seul jour de salle. Le moteur ne place rien d'autre
    /// que le cours ce jour-là : le plan est refusé (un jour de salle à choisir) au lieu de perdre le renfo chaque
    /// semaine. Avec un vrai jour de salle, aucune semaine sans renfo.
    func testGroupClassDayAloneIsNotAGymDay() throws {
        let modules = [ModuleChoice(module: .run), ModuleChoice(module: .strength, variants: [.gym]),
                       ModuleChoice(module: .martialCross, variants: [.group], classDay: 4, classTime: "19:00")]
        var profile = AthleteProfile()
        profile.gymEquipment = Equipment.fullGym
        let classOnly = settings(modules: modules, days: [1, 3, 6], gymDays: [4])
        XCTAssertEqual(classOnly.usableGymDays, [])
        XCTAssertTrue(classOnly.validationIssues(profile: profile, today: today).contains(.gymNeededWithoutGymDay(.strength)))
        XCTAssertThrowsError(try PlanGenerator(settings: classOnly, profile: profile, start: .unknown).generate(today: today))

        let s = settings(modules: modules, days: [1, 3, 6], gymDays: [1, 3, 4])
        let g = try generate(s, profile: profile)
        for week in g.weeks {
            let strength = week.sessions.filter { $0.kind.module == .strength }
            XCTAssertFalse(strength.isEmpty, "renfo chaque semaine (semaine \(week.week.index + 1))")
            XCTAssertTrue(strength.allSatisfy { [1, 3].contains($0.isoDay) }, "renfo un jour de salle, jamais le jour du cours")
        }
    }

    /// Seul + en cours, martial cross principal : 1 cours + 1 séance seule au plus, jamais plus de 2 séances dures.
    func testMartialCrossSoloAndClassTogether() throws {
        let s = settings(modules: [ModuleChoice(module: .martialCross, variants: [.solo, .group], classDay: 4, classTime: "19:00"),
                                   ModuleChoice(module: .run)],
                         principal: .martialCross, days: [1, 6], gymDays: [1])
        let g = try generate(s)
        XCTAssertTrue(g.weeks.contains { $0.week.isDeload || $0.week.phase == .taper }, "le plan contient une semaine allégée")
        for week in g.weeks {
            XCTAssertTrue(week.sessions.contains { $0.kind == .martialCrossClass && $0.isoDay == 4 }, "le cours chaque jeudi")
            XCTAssertLessThanOrEqual(week.sessions.filter { $0.kind.module == .martialCross }.count, 2,
                                     "cours + une séance seule au plus")
            XCTAssertLessThanOrEqual(week.sessions.filter { $0.kind.countsAsHard }.count, 2, "au plus 2 séances dures")
            if week.week.isDeload || week.week.phase == .taper {
                XCTAssertFalse(week.sessions.contains { $0.kind == .martialCrossSolo }, "semaine allégée : le cours suffit")
            }
        }
        let solos = g.weeks.flatMap(\.sessions).filter { $0.kind == .martialCrossSolo }
        XCTAssertFalse(solos.isEmpty, "seul + en cours : une séance seule en plus du cours")
        XCTAssertTrue(solos.allSatisfy { $0.isoDay == 1 }, "séance seule : jour de salle (sac de frappe)")
    }

    /// Course principale avec qualité : la séance seule (bonus) saute avant de dépasser 2 séances dures.
    func testMartialCrossSoloIsDroppedBeforeHardCap() throws {
        let s = settings(modules: [ModuleChoice(module: .run),
                                   ModuleChoice(module: .martialCross, variants: [.solo, .group], classDay: 4, classTime: "19:00")],
                         days: [1, 3, 6], gymDays: [1])
        let g = try generate(s)
        for week in g.weeks {
            XCTAssertLessThanOrEqual(week.sessions.filter { $0.kind.countsAsHard }.count, 2, "au plus 2 séances dures")
            XCTAssertTrue(week.sessions.contains { $0.kind == .martialCrossClass }, "le cours reste")
        }
    }

    /// Genou à ménager : le cours reste, pas de séance seule en plus.
    func testMartialCrossSoloSkippedForSparedZone() throws {
        var profile = AthleteProfile()
        profile.sparedZones = [.knee]
        let s = settings(modules: [ModuleChoice(module: .martialCross, variants: [.solo, .group], classDay: 4, classTime: "19:00"),
                                   ModuleChoice(module: .run)],
                         principal: .martialCross, days: [1, 6], gymDays: [1])
        let g = try generate(s, profile: profile)
        XCTAssertFalse(g.weeks.flatMap(\.sessions).contains { $0.kind == .martialCrossSolo })
        XCTAssertTrue(g.weeks.allSatisfy { $0.sessions.contains { $0.kind == .martialCrossClass } })
    }

    /// Soutenu et Intense (#57) passent aussi par toutes les règles (paires de jours durs, jambes, séances clés).
    func testFirmAndIntensePlansFollowAllRules() throws {
        let event = PlanObjective.event(name: "Course fictive", date: "2030-05-26")
        let regular = StartingPoint(runMinutesPerWeek: 200, sessionsPerWeek: 5)
        for level in [PlanIntensity.firm, .intense] {
            var runOnly = settings(objective: event, days: [6, 7, 1, 2])
            runOnly.intensity = level
            _ = try generate(runOnly, start: regular)
            var mixed = settings(objective: event,
                                 modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength, variants: [.home]),
                                           ModuleChoice(module: .martialCross, variants: [.group], classDay: 4, classTime: "19:00")],
                                 days: [1, 2, 3, 5, 6, 7])
            mixed.intensity = level
            _ = try generate(mixed, start: regular)
        }
    }

    func testSevenDaysKeepsARestDay() throws {
        let s = settings(modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength, variants: [.home])],
                         days: Set(1...7))
        let g = try generate(s)
        XCTAssertTrue(g.report.adjustments.contains("Un jour de repos complet est gardé chaque semaine."))
        XCTAssertTrue(g.weeks.allSatisfy { $0.sessions.count <= 6 })
    }

    func testSparedKneeAvoidsStairsAndHills() throws {
        var profile = AthleteProfile()
        profile.staircases = [Staircase(id: "s1", name: "Escalier du parc", steps: 300, climbSec: nil)]
        profile.sparedZones = [.knee]
        let s = settings(objective: .event(name: "Trail des Crêtes", date: "2030-05-26"),
                         modules: [ModuleChoice(module: .run, variants: [.urban, .stairs])],
                         days: [2, 4, 7])
        let g = try generate(s, profile: profile)
        let kinds = Set(g.weeks.flatMap(\.sessions).map(\.kind))
        XCTAssertFalse(kinds.contains(.stairsEndurance))
        XCTAssertFalse(kinds.contains(.hillsOrStairs))
    }

    func testTwoSessionsPerDayOnlyWhenAllowed() throws {
        let modules = [ModuleChoice(module: .run), ModuleChoice(module: .strength, variants: [.home])]
        let off = try generate(settings(modules: modules, days: [2, 4, 6, 7]))
        XCTAssertTrue(off.weeks.allSatisfy { w in Set(w.sessions.map(\.isoDay)).count == w.sessions.count })
        _ = try generate(settings(modules: modules, days: [2, 4, 6, 7], twoPerDay: true))
    }

    func testUnknownLevelStartsCarefully() throws {
        let s = settings(days: [1, 2, 4, 6, 7], minutes: 90)
        let g = try generate(s, start: StartingPoint(runMinutesPerWeek: 5000))
        XCTAssertLessThanOrEqual(g.weeks[0].runMinutes, 99, "départ prudent : 90 min + 10 % au plus")
        XCTAssertTrue(g.weeks[0].sessions.contains(where: \.isTest), "séance test si Santé ne donne rien d'utilisable")
    }

    func testKnownSmallVolumeDoesNotJump() throws {
        let g = try generate(settings(days: [1, 2, 4, 6, 7]), start: StartingPoint(runMinutesPerWeek: 60))
        XCTAssertLessThanOrEqual(g.weeks[0].runMinutes, 66, "+10 % au plus par rapport au départ connu")
        XCTAssertFalse(g.weeks.flatMap(\.sessions).contains(where: \.isTest))
    }

    func testStairsSessionsAreSizedToTheStaircase() throws {
        var profile = AthleteProfile()
        profile.staircases = [Staircase(id: "s1", name: "Grand escalier", steps: 0, climbSec: 140)]
        let s = settings(objective: .event(name: "Trail des Crêtes", date: "2030-05-26"),
                         modules: [ModuleChoice(module: .run, variants: [.urban, .stairs])], days: [2, 4, 7])
        let g = try generate(s, profile: profile, start: StartingPoint(runMinutesPerWeek: 120))
        let stairs = g.plan.sessions.filter { ($0.notes ?? "").contains("Grand escalier") }
        XCTAssertFalse(stairs.isEmpty)
        for session in stairs {
            let blocks = session.run?.blocks ?? []
            XCTAssertLessThanOrEqual(blocks.map(\.iterations).max() ?? 0, 10)
        }
        XCTAssertTrue(g.plan.sessions.contains { ($0.notes ?? "").contains("chronométrée") }, "montée chronométrée de temps en temps")
    }

    func testGroupClassOnMondayWithAMidWeekStart() throws {
        var s = settings(modules: [ModuleChoice(module: .run),
                                   ModuleChoice(module: .martialCross, martialCrossMode: .group, classDay: 1, classTime: "19:00")],
                         days: [3, 5, 7])
        s.startDate = "2030-01-09"
        let g = try generate(s)
        XCTAssertFalse(g.weeks[0].sessions.isEmpty, "la première semaine n'est pas vide")
        XCTAssertTrue(g.weeks.dropFirst().allSatisfy { $0.sessions.contains { $0.kind == .martialCrossClass && $0.isoDay == 1 } })
    }

    func testSparedZonesAdaptExercises() throws {
        var profile = AthleteProfile()
        profile.sparedZones = [.hamstring]
        let s = settings(modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength, variants: [.home])],
                         days: [1, 3, 5, 7])
        let g = try generate(s, profile: profile)
        let names = g.plan.sessions.compactMap(\.strength).flatMap(\.exercises).map(\.name)
        XCTAssertFalse(names.isEmpty)
        XCTAssertFalse(names.contains("Nordic curl"), "ischios à ménager : pas de Nordic curl")
        XCTAssertFalse(names.contains("Rowing haltères"), "sans haltères à la maison")
        XCTAssertTrue(g.report.adjustments.contains { $0.hasPrefix("Ischios à ménager") })
    }

    func testEventMidWeek() throws {
        let s = settings(objective: .event(name: "Course du mardi", date: "2030-03-19"), days: [2, 4, 6, 7])
        let g = try generate(s, start: StartingPoint(runMinutesPerWeek: 100))
        XCTAssertFalse(g.weeks.last!.sessions.isEmpty, "la dernière semaine du plan a des séances")
        XCTAssertFalse(g.weeks.last!.sessions.contains { $0.kind == .longRunEasy || $0.kind == .longRunProgressive })
    }

    func testShortSessionsWithSparedZoneStayWithinTheirDuration() throws {
        var profile = AthleteProfile()
        profile.sparedZones = [.calf, .hamstring]
        _ = try generate(settings(days: [2, 4, 7], minutes: 30, startLevel: .test), profile: profile)
    }

    func testSingleRunPerWeekExplainsTheLevel() throws {
        let s = settings(modules: [ModuleChoice(module: .strength, variants: [.home]), ModuleChoice(module: .run)],
                         principal: .strength, days: [2, 6])
        let g = try generate(s)
        XCTAssertFalse(g.weeks.flatMap(\.sessions).contains(where: \.isTest))
        XCTAssertTrue(g.report.adjustments.contains("Une seule course par semaine : ton niveau sera estimé au fil des séances."))
        XCTAssertFalse(g.report.adjustments.contains("Séance test reportée à la semaine suivante."))
    }

    func testInvalidSettingsAreRefused() {
        let s = settings(modules: [])
        XCTAssertThrowsError(try PlanGenerator(settings: s, profile: AthleteProfile()).generate(today: today)) { error in
            XCTAssertEqual(error as? PlanGeneratorError, .invalidSettings([.noModule]))
        }
    }

    func testGenerationIsDeterministic() throws {
        let s = settings(modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength)], days: [1, 3, 5, 7], gymDays: [3])
        let a = try PlanGenerator(settings: s, profile: AthleteProfile()).generate(today: today)
        let b = try PlanGenerator(settings: s, profile: AthleteProfile()).generate(today: today)
        XCTAssertEqual(a.plan, b.plan)
    }

    func testPlanStartsOnTheStartDateAndCarriesTheNote() throws {
        var s = settings()
        s.startDate = "2030-01-09"
        let g = try generate(s)
        let first = g.plan.sessions.compactMap { PlanDate.date($0.date) }.min()!
        XCTAssertGreaterThanOrEqual(first, StrictDate.date("2030-01-09")!)
        XCTAssertEqual(g.plan.notes, "Note fictive")
        XCTAssertEqual(g.plan.title, "Plan de démo")
    }
}
