// PlanIntensityTests.swift — intensité du plan (#57) : règles avec des sportifs fictifs.

import XCTest
@testable import Coach

@MainActor
final class PlanIntensityTests: XCTestCase {
    private let today = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!

    private func settings(_ intensity: PlanIntensity, days: Set<Int> = [1, 2, 4, 6, 7],
                          modules: [ModuleChoice] = [ModuleChoice(module: .run)],
                          objective: PlanObjective = .event(name: "Course fictive", date: "2030-06-16"),
                          startLevel: StartLevelSource = .health) -> PlanSettings {
        PlanSettings(id: "demo", name: "Plan de démo", objective: objective, modules: modules, principal: .run,
                     trainingDays: days, sessionMinutes: 60, gymDays: [], startLevel: startLevel,
                     intensity: intensity, startDate: "2030-01-07")
    }

    /// Sportif fictif régulier : 5 séances et 200 min de course par semaine (plafond de départ « Intense »).
    private let regular = StartingPoint(runMinutesPerWeek: 200, sessionsPerWeek: 5)

    private func generate(_ s: PlanSettings, start: StartingPoint) throws -> GeneratedPlan {
        try PlanGenerator(settings: s, profile: AthleteProfile(), start: start).generate(today: today)
    }

    private func hardCount(_ w: GeneratedWeek) -> Int { w.sessions.filter { $0.countsAsHard }.count }

    private func loads(_ g: GeneratedPlan) -> [DayLoad] {
        g.weeks.flatMap { w in (1...7).map { iso in DayLoad(w.sessions.filter { $0.isoDay == iso }) } }
    }

    private func hardPairs(_ l: [DayLoad]) -> Int {
        (0..<max(0, l.count - 1)).filter { l[$0].hard && l[$0 + 1].hard }.count
    }

    // MARK: Historique

    func testRecommendedFollowsHistory() {
        XCTAssertEqual(PlanIntensity.recommended(sessionsPerWeek: nil), .moderate)
        XCTAssertEqual(PlanIntensity.recommended(sessionsPerWeek: 1), .gentle)
        XCTAssertEqual(PlanIntensity.recommended(sessionsPerWeek: 3), .moderate)
        XCTAssertEqual(PlanIntensity.recommended(sessionsPerWeek: 5), .firm)
        XCTAssertEqual(PlanIntensity.startCeiling(sessionsPerWeek: nil), .moderate)
        XCTAssertEqual(PlanIntensity.startCeiling(sessionsPerWeek: 1), .moderate)
        XCTAssertEqual(PlanIntensity.startCeiling(sessionsPerWeek: 3), .firm)
        XCTAssertEqual(PlanIntensity.startCeiling(sessionsPerWeek: 5), .intense)
    }

    func testRampOneStepEveryThreeWeeks() {
        XCTAssertEqual(PlanIntensity.effective(chosen: .intense, ceiling: .moderate, weekIndex: 0), .moderate)
        XCTAssertEqual(PlanIntensity.effective(chosen: .intense, ceiling: .moderate, weekIndex: 3), .firm)
        XCTAssertEqual(PlanIntensity.effective(chosen: .intense, ceiling: .moderate, weekIndex: 6), .intense)
        XCTAssertEqual(PlanIntensity.effective(chosen: .gentle, ceiling: .intense, weekIndex: 0), .gentle, "baisser : tout de suite")
        XCTAssertEqual(PlanIntensity.weekReached(chosen: .intense, ceiling: .moderate), 6)
    }

    // MARK: De vrais footings (#295)

    /// Semaines où un footing doit être un vrai footing : ni allégée, ni affûtage, ni incomplète.
    private func fullWeeks(_ g: GeneratedPlan) -> [GeneratedWeek] {
        g.weeks.filter { !$0.week.isDeload && $0.week.phase != .taper && !$0.isPartial }
    }

    private func low(_ minutes: Double = 35, longest: Double? = 45) -> StartingPoint {
        StartingPoint(runMinutesPerWeek: minutes, sessionsPerWeek: 4, longestRunMinutes: longest)
    }
    private func newPlan(_ level: PlanIntensity, days: Set<Int> = [1, 2, 4, 6, 7],
                         modules: [ModuleChoice] = [ModuleChoice(module: .run)]) -> PlanSettings {
        var s = settings(level, days: days, modules: modules)
        s.liftsLowStart = true
        return s
    }
    private func firstVolume(_ s: PlanSettings, _ start: StartingPoint, _ profile: AthleteProfile = AthleteProfile()) throws -> Int {
        let g = try PlanGenerator(settings: s, profile: profile, start: start).generate(today: today)
        return try XCTUnwrap(fullWeeks(g).first).runMinutes
    }

    func testFirmAndIntenseNeverPlanTinyEasyRuns() throws {
        for level in [PlanIntensity.firm, .intense] {
            for minutes in [35.0, 90, 120, 200] {
                for days in [Set([1, 3, 6]), [1, 2, 4, 6, 7]] {
                    let g = try generate(newPlan(level, days: days), start: low(minutes, longest: 60))
                    let easy = fullWeeks(g).flatMap(\.sessions).filter { $0.kind == .easyRun }
                    XCTAssertTrue(easy.allSatisfy { $0.minutes >= 30 }, "\(level) \(minutes) : \(easy.map(\.minutes))")
                }
            }
        }
    }

    // La moyenne de Santé compte les vacances : avec une vraie course ce mois-ci, le départ ne tombe pas trop bas.
    func testLowStartIsLiftedOnlyWhenItIsSafe() throws {
        let lifted = try firstVolume(newPlan(.firm), low())
        XCTAssertTrue((85...99).contains(lifted), "\(lifted)")
        XCTAssertLessThan(try firstVolume(newPlan(.moderate), low()), 60, "Modéré repart du volume réel")
        XCTAssertLessThan(try firstVolume(newPlan(.firm), low(longest: 25)), 60, "pas de vraie course ce mois-ci")
        XCTAssertLessThan(try firstVolume(newPlan(.firm), low(longest: nil)), 60, "rien couru ce mois-ci")
        XCTAssertLessThan(try firstVolume(settings(.firm), low()), 60, "plan créé avant : il garde son départ")
        for zone in SessionDuration.legZones {
            var profile = AthleteProfile()
            profile.sparedZones = [zone]
            XCTAssertLessThan(try firstVolume(newPlan(.firm), low(), profile), 60, zone.label)
        }
        let single = newPlan(.firm, days: [1, 4], modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength)])
        XCTAssertEqual(WeekComposer.counts(settings: single, dayCount: 2)[.run], 1)
        XCTAssertLessThanOrEqual(try firstVolume(single, low()), 45, "une seule course : jamais tout le volume d'un coup")
    }

    // Une mise à jour de l'app ne fait pas bondir un plan commencé.
    func testOldPlanDoesNotJumpWhenRecalculated() throws {
        for longest in [20.0, 45] {
            let s = settings(.firm), start = low(55, longest: longest)
            let old = try PlanGenerator(settings: s, profile: AthleteProfile(), start: start).generate(today: today).plan
            let day = Calendar.current.date(byAdding: .day, value: 9, to: today)!
            let new = try PlanChangePlanner(settings: s, profile: AthleteProfile(), start: start).recalculateAll(plan: old, today: day).plan
            func volume(_ from: String, _ to: String) -> Int {
                new.sessions.filter { $0.type == .run && $0.date >= from && $0.date < to }.compactMap(\.plannedMinutes).reduce(0, +)
            }
            let before = volume("2030-01-14", "2030-01-21"), after = volume("2030-01-21", "2030-01-28")
            XCTAssertLessThanOrEqual(after, before + 10, "\(longest)")
        }
    }

    // Moins de courses, mais jamais moins de volume qu'avant : sinon un sportif régulier serait freiné.
    func testFewerRunsNeverCostVolume() throws {
        for minutes in stride(from: 90.0, through: 150, by: 5) {
            for longest in [25.0, 35, 45] {
                let first = try firstVolume(newPlan(.firm), low(minutes, longest: longest))
                XCTAssertGreaterThanOrEqual(Double(first), minutes * 0.8, "\(minutes), longue \(longest)")
            }
        }
    }

    // Zone des jambes à ménager : le volume ne fond pas semaine après semaine.
    func testSparedLegsKeepTheirSmallRuns() throws {
        var profile = AthleteProfile()
        profile.sparedZones = [.knee]
        let g = try PlanGenerator(settings: newPlan(.intense, days: [1, 3, 6]), profile: profile, start: low(60)).generate(today: today)
        XCTAssertTrue(fullWeeks(g).allSatisfy { $0.runMinutes >= 40 }, "\(fullWeeks(g).map(\.runMinutes))")
    }

    func testRealEasyRunsKeepTheWeeklyIncrease() throws {
        for minutes in [35.0, 70, 100, 115, 150] {
            for longest in [20.0, 45] {
                let weeks = fullWeeks(try generate(newPlan(.firm), start: low(minutes, longest: longest)))
                for (a, b) in zip(weeks, weeks.dropFirst()) {
                    XCTAssertLessThanOrEqual(b.runMinutes, max(a.runMinutes + 5, Int(max(Double(a.runMinutes), minutes) * 1.1)), "départ \(minutes)")
                    XCTAssertTrue(b.sessions.filter { $0.kind == .easyRun }.allSatisfy { e in
                        b.sessions.filter { $0.kind == .longRunEasy || $0.kind == .longRunProgressive }.allSatisfy { $0.minutes >= e.minutes }
                    }, "la sortie longue reste la plus longue")
                }
            }
        }
    }

    // MARK: Règles d'enchaînement

    func testHardPairsByLevel() {
        let hard = DayLoad(hard: true), legs = DayLoad(hard: true, legs: true), rest = DayLoad.rest
        XCTAssertFalse(PlanRules.violations([hard, hard]).isEmpty, "Modéré : jamais deux jours durs de suite")
        XCTAssertTrue(PlanRules.violations([hard, hard, rest], hardPairs: 1).isEmpty, "Soutenu : une paire")
        XCTAssertFalse(PlanRules.violations([hard, hard, rest, hard, hard], hardPairs: 1).isEmpty, "Soutenu : pas deux paires")
        XCTAssertFalse(PlanRules.violations([legs, legs], hardPairs: 1).isEmpty, "Soutenu : jamais deux jours jambes")
        XCTAssertTrue(PlanRules.violations([legs, legs], hardPairs: 2, legsPairAllowed: true).isEmpty, "Intense : permis")
        XCTAssertFalse(PlanRules.violations([hard, hard, hard], hardPairs: 2, legsPairAllowed: true).isEmpty,
                       "jamais trois jours durs de suite")
        // Samedi et dimanche d'avant durs (déjà vérifiés), lundi dur : trois jours de suite d'une semaine à l'autre.
        XCTAssertFalse(PlanRules.violations([hard, hard, hard, rest], hardPairs: 2, countFrom: 1).isEmpty,
                       "jamais trois jours durs de suite, même à cheval sur deux semaines")
        XCTAssertTrue(PlanRules.violations([hard, hard, rest, hard], hardPairs: 1, countFrom: 1).isEmpty,
                      "la paire de la semaine d'avant ne compte pas dans celle-ci")
    }

    // MARK: Plans générés

    func testHardSessionsStayUnderEachCap() throws {
        for level in PlanIntensity.allCases {
            let g = try generate(settings(level), start: regular)
            for week in g.weeks {
                XCTAssertLessThanOrEqual(hardCount(week), level.hardCap(sessions: week.sessions.count),
                                         "\(level.label), semaine \(week.week.index + 1)")
            }
            XCTAssertEqual((0..<max(0, loads(g).count - 2)).filter { i in
                let l = loads(g); return l[i].hard && l[i + 1].hard && l[i + 2].hard }, [], "\(level.label) : jamais 3 jours durs")
            if level.hardPairsPerWeek == 0 {
                XCTAssertEqual(hardPairs(loads(g)), 0, "\(level.label) : jamais deux jours durs de suite")
            } else {
                for week in g.weeks where week.sessions.count >= 2 {
                    XCTAssertTrue(week.sessions.contains { !$0.countsAsHard },
                                  "\(level.label), semaine \(week.week.index + 1) : au moins une séance facile")
                }
            }
        }
    }

    func testHigherLevelsPushMore() throws {
        func total(_ level: PlanIntensity) throws -> Int {
            try generate(settings(level), start: regular).weeks.reduce(0) { $0 + hardCount($1) }
        }
        let gentle = try total(.gentle), moderate = try total(.moderate), firm = try total(.firm)
        XCTAssertLessThan(gentle, moderate, "Doux : moins de séances dures")
        XCTAssertLessThan(moderate, firm, "Soutenu : plus de séances dures")
    }

    func testGentleDeloadsEveryThreeWeeksAndGrowsSlowly() throws {
        let g = try generate(settings(.gentle, objective: .fitness), start: StartingPoint(runMinutesPerWeek: 120, sessionsPerWeek: 5))
        XCTAssertTrue(g.weeks[2].week.isDeload, "Doux : 3e semaine allégée")
        XCTAssertFalse(g.weeks[3].week.isDeload)
        // Volume de course du plan généré : au plus +5 %, ou une marche de 5 min (#210), d'une semaine de progression complète à la suivante.
        for i in 1..<g.weeks.count {
            let a = g.weeks[i - 1], b = g.weeks[i]
            guard !a.week.isDeload, !b.week.isDeload, !a.isPartial, !b.isPartial else { continue }
            XCTAssertLessThanOrEqual(b.runMinutes, max(a.runMinutes + 5, Int(Double(a.runMinutes) * 1.05)), "Doux : semaine \(i + 1) à +5 % au plus")
        }
        let moderate = try generate(settings(.moderate, objective: .fitness), start: regular)
        XCTAssertTrue(moderate.weeks[3].week.isDeload, "Modéré : 4e semaine allégée (règle inchangée)")
    }

    func testWithoutHistoryStartsModerateThenClimbs() throws {
        let g = try generate(settings(.intense, startLevel: .test), start: .unknown)
        XCTAssertTrue(g.report.adjustments.contains {
            $0.contains("commence en Modéré") && $0.contains("Soutenu à partir de la semaine 4")
                && $0.contains("Intense viendra")
        }, "sans historique : montée jusqu'à Soutenu seulement \(g.report.adjustments)")
        let pairsPerWeek = g.weeks.map { w in hardPairs((1...7).map { iso in DayLoad(w.sessions.filter { $0.isoDay == iso }) }) }
        XCTAssertTrue(pairsPerWeek.allSatisfy { $0 <= PlanIntensity.firm.hardPairsPerWeek }, "jamais les règles d'Intense")
        let firstWeeks = g.weeks.prefix(3)
        XCTAssertEqual(hardPairs(firstWeeks.flatMap { w in (1...7).map { iso in DayLoad(w.sessions.filter { $0.isoDay == iso }) } }),
                       0, "semaines 1 à 3 en Modéré : pas de jours durs de suite")
    }

    func testGentleWithStrengthKeepsOneRunQuality() throws {
        let s = settings(.gentle, days: [2, 4, 6],
                         modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength, variants: [.home])])
        let g = try generate(s, start: regular)
        for week in g.weeks {
            let runHard = week.sessions.filter { $0.kind.module == .run && $0.kind.countsAsHard }.count
            XCTAssertLessThanOrEqual(runHard, 1, "Doux : 1 séance de course dure au plus")
        }
        XCTAssertTrue(g.weeks.contains { w in w.sessions.contains { $0.kind.module == .run && $0.kind.countsAsHard } },
                      "Doux avec une course à préparer : une qualité de course reste")
    }

    func testDeloadAndTaperUseModerateRules() throws {
        let g = try generate(settings(.intense, days: [1, 2, 3, 5, 6, 7]), start: regular)
        for w in g.weeks where w.week.isDeload || w.week.phase == .taper {
            let l = (1...7).map { iso in DayLoad(w.sessions.filter { $0.isoDay == iso }) }
            XCTAssertEqual(hardPairs(l), 0, "semaine \(w.week.index + 1) allégée ou d'affûtage : aucune paire de jours durs")
        }
    }

    func testEventRulesUnchangedAtIntense() throws {
        let s = settings(.intense)
        let g = try generate(s, start: regular)
        let event = s.objective.eventDate!
        let lastDays = g.weeks.flatMap(\.sessions).filter {
            (Calendar.current.dateComponents([.day], from: $0.date, to: event).day ?? 99) <= PlanGenerator.easyDaysBeforeEvent
        }
        XCTAssertFalse(lastDays.contains { $0.kind.countsAsHard }, "rien de dur dans les 3 derniers jours")
    }

    // MARK: Réglages

    func testOldSettingsDecodeAsModerate() throws {
        let json = #"{"id":"old","modules":[{"module":"run"}],"trainingDays":[1,3]}"#
        let s = try Coding.decoder.decode(PlanSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.intensity, .moderate)
        let again = try Coding.decoder.decode(PlanSettings.self, from: Coding.encoder.encode(settings(.firm)))
        XCTAssertEqual(again.intensity, .firm)
    }

    func testDraftRecommendsFromHealthUntilChosen() {
        let d = PlanDraft(today: today, profile: AthleteProfile())
        XCTAssertEqual(d.intensity, .moderate, "sans historique : Modéré")
        d.startLevel = .health
        d.healthRunMinutes = 200
        d.healthSessions = 5
        XCTAssertEqual(d.recommendedIntensity, .firm)
        XCTAssertEqual(d.intensity, .firm, "tant que rien n'est choisi, l'intensité suit le conseil")
        d.intensity = .gentle
        d.healthSessions = 1
        XCTAssertEqual(d.intensity, .gentle, "le choix de l'utilisateur reste")
        XCTAssertNil(d.intensityNote(for: .moderate))
        XCTAssertNotNil(d.intensityNote(for: .intense), "Intense avec 1 séance par semaine : garde-fou expliqué")
        XCTAssertEqual(d.settings(today: today).intensity, .gentle)
    }

    // MARK: Deux séances rapides (#168, A)

    /// Course, renfo et martial cross : en « Soutenu » et « Intense », deux séances rapides par semaine de progression.
    func testDeuxSeancesRapidesAvecTroisDisciplines() throws {
        func fast(_ level: PlanIntensity, days: Set<Int>) throws -> [Int] {
            var a = settings(level)
            a.modules = [ModuleChoice(module: .run, variants: [.urban]), ModuleChoice(module: .strength, variants: [.home]),
                         ModuleChoice(module: .martialCross, variants: [.solo])]
            a.principal = .run
            a.trainingDays = days
            var p = AthleteProfile()
            p.homeEquipment = Set(Equipment.allCases)
            let g = try PlanGenerator(settings: a, profile: p, start: StartingPoint(runMinutesPerWeek: 150, sessionsPerWeek: 4))
                .generate(today: FictionalAthlete.today)
            PlanChecks.rules(g, settings: a, profile: p)
            return g.weeks.filter { !$0.week.isDeload && !$0.isPartial && [.development, .specific].contains($0.week.phase) }.map { w in
                w.sessions.filter { $0.kind.module == .run && $0.countsAsHard }.count
            }
        }
        for days in [Set([1, 2, 3, 4, 6]), Set([1, 2, 3, 4, 6, 7])] {
            for level in [PlanIntensity.firm, .intense] {
                let weeks = try fast(level, days: days)
                XCTAssertFalse(weeks.isEmpty)
                XCTAssertTrue(weeks.allSatisfy { $0 == 2 }, "\(level.label), jours \(days.sorted()) : \(weeks)")
            }
            XCTAssertTrue(try fast(.moderate, days: days).allSatisfy { $0 == 1 }, "Modéré : inchangé")
        }
    }

    func testRenfoCalmeDuPlanGardeLaForce() throws {
        func sets(_ keepsForce: Bool) -> Int? {
            RenfoBuilder(zone: .upper, length: .calm, equipment: Set(Equipment.allCases), keepsForce: keepsForce).build()
                .blocks.first { $0.kind == .force }?.exercises.first?.sets
        }
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(sets(true)), 3, "place laissée à la course : la Force reste entière")
        XCTAssertEqual(sets(false), 2, "forme en baisse : Force réduite")
    }

    /// Un renfo de jambes, même calme, compte pour les jambes : rien de rapide le lendemain, aussi quand le plan change.
    func testRenfoCalmeDeJambesFatigueLesJambes() {
        var s = PlannedSession(id: "r", date: "2030-01-13", type: .strength, title: SessionKind.strengthLower.label)
        s.renfo = RenfoBuilder(zone: .lower, length: .calm, equipment: Set(Equipment.allCases)).build()
        XCTAssertFalse(s.countsAsHard)
        let sunday = PlanChangePlanner.boundary(of: [s], before: PlanDate.date("2030-01-14")!).sunday
        XCTAssertTrue(sunday.legs)
        XCTAssertFalse(sunday.hard)
    }
}
