// RunProgressTests.swift — #230 : le plan de course progresse vraiment, semaine après semaine.
// Escaliers et côtes qui montent, sortie longue plus longue que les autres, autre sport qui ne bloque pas tout.
// Sportifs fictifs uniquement.

import XCTest
@testable import Coach

final class RunProgressTests: XCTestCase {
    private let cal = Calendar.current
    private var monday: Date { cal.date(from: DateComponents(year: 2030, month: 3, day: 4))! }
    private var now: Date { cal.date(from: DateComponents(year: 2030, month: 3, day: 5, hour: 8))! }  // mardi
    private var week: DateInterval { DateInterval(start: monday, duration: 7 * 86_400) }

    private func key(_ day: Int) -> String { Day.key(cal.date(byAdding: .day, value: day, to: monday)!) }

    private func step(_ sec: Double, _ purpose: String, zone: Int? = nil) -> RunStep {
        RunStep(purpose: purpose, goal: StepGoal(type: "time", value: sec, unit: "s"),
                alert: zone.map { StepAlert(type: "hrZone", zone: $0) })
    }

    private func warm(_ minutes: Double) -> RunStep {
        RunStep(purpose: nil, goal: StepGoal(type: "time", value: minutes, unit: "min"), alert: StepAlert(type: "hrZone", zone: 2))
    }

    /// Escalier long du plan : 10 min d'échauffement, montées au temps, 5 min de retour au calme.
    private func stairs(_ id: String, _ day: Int, reps: Int = 6, sec: Double = 60, zone: Int = 4) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .run, title: SessionKind.hillsOrStairs.label,
                       notes: "Grand escalier : \(reps) × \(Int(sec)) s de montée rapide, puis redescends en marchant.",
                       run: RunWorkout(warmup: warm(10), blocks: [RunBlock(iterations: reps, steps: [
                           step(sec, "work", zone: zone), step(sec * 1.5, "recovery")])], cooldown: warm(5)))
    }

    /// Escalier court : montées complètes, sans durée.
    private func freeStairs(_ id: String, _ day: Int, reps: Int) -> PlannedSession {
        var s = stairs(id, day)
        s.notes = "Petit escalier : \(reps) montées rapides, redescends en marchant."
        s.run?.blocks = [RunBlock(iterations: reps, steps: [
            RunStep(purpose: "work", goal: StepGoal(type: "open", value: nil, unit: nil), alert: nil), step(60, "recovery")])]
        return s
    }

    private func easy(_ id: String, _ day: Int, minutes: Double, title: String = "Endurance fondamentale",
                      note: String? = nil) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .run, title: title,
                       run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
                           RunStep(purpose: "work", goal: StepGoal(type: "time", value: minutes, unit: "min"),
                                   alert: StepAlert(type: "hrZone", zone: 2))])]), coachNote: note)
    }

    private func result(of s: PlannedSession, rpe: Int? = 8, daysAgo: Double = 6, pain: Bool = false) -> IntervalResult {
        let f = IntervalFamily.of(s)!
        return IntervalResult(date: now.addingTimeInterval(-daysAgo * 86_400), family: f,
                              workMinutes: IntervalPlanner.workMinutes(of: s)!, rung: IntervalPlanner.exactRung(f, of: s),
                              rpe: rpe, doneFraction: nil, anyPain: pain, zone: IntervalPlanner.climbZone(of: s),
                              timedClimb: (s.run?.blocks.count ?? 1) > 1,
                              climbSec: f == .climbs ? s.run?.blocks.last?.steps.first?.goal.seconds : nil)
    }

    private func adjust(_ s: PlannedSession, after done: IntervalResult..., others: [PlannedSession]? = nil,
                        signals: IntervalSignals = IntervalSignals(sessionMinutes: 45)) -> PlannedSession? {
        let sessions = [s] + (others ?? [easy("a", 4, minutes: 40), easy("b", 6, minutes: 60)])
        return IntervalPlanner.adjusted(sessions: sessions, history: done, signals: signals, isDone: { _ in false },
                                        declined: [], week: week, firstDay: cal.startOfDay(for: now), untouchable: [],
                                        now: now)[s.id]
    }

    // #169 : des footings raccourcis par le plafond de sortie ne font pas passer la semaine pour une semaine légère.
    func testFootingsPlafonnesNeBloquentPasLesMontees() {
        let q = stairs("q", 3)
        let sessions = [q, easy("a", 4, minutes: 50), easy("b", 6, minutes: 60), stairs("p", -4), easy("c", -3, minutes: 50),
                        easy("d", -1, minutes: 60)]
        func climb(_ capped: [String: PlannedSession]) -> PlannedSession? {
            IntervalPlanner.adjusted(sessions: sessions, capped: capped, history: [result(of: q)],
                                     signals: IntervalSignals(sessionMinutes: 60), isDone: { _ in false }, declined: [], week: week,
                                     firstDay: cal.startOfDay(for: now), untouchable: [], now: now)["q"]
        }
        XCTAssertNotNil(climb([:]))
        XCTAssertEqual(climb(["b": easy("b", 6, minutes: 40, note: LoadPlanner.longestRunNote)]), climb([:]))
    }

    // MARK: Escaliers et côtes

    func testFamillesDesMontees() {
        XCTAssertEqual(IntervalFamily.of(stairs("q", 3)), .climbs)
        XCTAssertEqual(IntervalFamily.of(freeStairs("q", 3, reps: 6)), .freeClimbs)
        var hills = stairs("q", 3)
        hills.run?.blocks = [RunBlock(iterations: 8, steps: [step(30, "work", zone: 4), step(60, "recovery")])]
        XCTAssertEqual(IntervalFamily.of(hills), .hills)
        XCTAssertEqual(IntervalFamily.of(continuous("a", 1, minutes: 15)), .continuousClimbs)
        XCTAssertNil(IntervalFamily.of(easy("a", 1, minutes: 40)))
    }

    func testEscaliersReussisMontentEtLaConsigneSuit() {
        let next = adjust(stairs("q", 3, reps: 4), after: result(of: stairs("p", -4, reps: 4)))
        XCTAssertEqual(next?.run?.blocks.last?.iterations, 5)
        XCTAssertEqual(next?.notes, "Grand escalier : 5 × 60 s de montée rapide, puis redescends en marchant.")
        XCTAssertEqual(next?.coachNote, IntervalPlanner.upNote)
        XCTAssertEqual(next?.run?.warmup, warm(10), "échauffement gardé")
    }

    func testEscaliersProgressentChaqueSemaineAvecUnPlanPlat() {
        // Le plan demande 6 × 60 s chaque semaine : chaque réussite doit quand même mener plus haut.
        var last = stairs("p", -4)
        var levels: [Double] = []
        for _ in 0..<3 {
            guard let next = adjust(stairs("q", 3), after: result(of: last)) else { return XCTFail("pas de progression après \(levels)") }
            let core = next.run!.blocks.last!
            levels.append(Double(core.iterations) * core.steps[0].goal.value! * core.steps[0].goal.value!)
            last = next
        }
        XCTAssertEqual(levels, levels.sorted())
        XCTAssertEqual(Set(levels).count, 3, "trois semaines, trois niveaux différents")
        XCTAssertEqual(last.run?.blocks.last?.steps.first?.goal.value, 90, "des montées plus longues")
    }

    func testEscaliersDansUneSeanceDeTrenteMinutes() {
        // 6 × 60 s remplissent déjà 30 min : 4 × 90 s tiennent dans la même durée.
        let next = adjust(stairs("q", 3), after: result(of: stairs("p", -4)), signals: IntervalSignals(sessionMinutes: 30))
        XCTAssertEqual(next?.run?.blocks.last?.iterations, 4)
        XCTAssertEqual(next?.run?.blocks.last?.steps.map(\.goal.value), [90, 135])
    }

    func testEscaliersJusteGardentLeNiveauAtteint() {
        let done = stairs("p", -4, reps: 5, sec: 90)
        XCTAssertEqual(adjust(stairs("q", 3), after: result(of: done, rpe: 10))?.run?.blocks.last?.iterations, 5)
        XCTAssertNil(adjust(stairs("q", 3), after: result(of: done, rpe: 10),
                            signals: IntervalSignals(noIncrease: true, sessionMinutes: 45)), "frein : la séance du plan")
    }

    func testEscaliersRatesOuDouloureuxRedescendent() {
        let next = adjust(stairs("q", 3), after: result(of: stairs("p", -4), pain: true))
        XCTAssertEqual(next?.run?.blocks.last?.iterations, 5)
        XCTAssertEqual(next?.coachNote, IntervalPlanner.downNote)
    }

    private func withTimedClimb(_ s: PlannedSession) -> PlannedSession {
        var s = s
        s.run?.blocks.insert(freeStairs("t", 0, reps: 1).run!.blocks[0], at: 0)
        return s
    }

    func testLaMonteeChronometreeNeFaitPasRedescendre() {
        // 4 × 90 s réussi, puis chrono + 3 × 60 s réussi (moins de place) : au moins 4 × 90 s ensuite.
        let next = adjust(stairs("q", 3), after: result(of: stairs("o", -11, reps: 4, sec: 90), daysAgo: 13),
                          result(of: withTimedClimb(stairs("p", -4, reps: 3))), signals: IntervalSignals(sessionMinutes: 30))
        XCTAssertEqual(next?.run?.blocks.last?.iterations, 4)
        XCTAssertEqual(next?.run?.blocks.last?.steps.first?.goal.value, 90)
        XCTAssertEqual(next?.coachNote, IntervalPlanner.sameNote, "pas « montés » : même niveau")
    }

    func testUneSemaineRetenueNEffacePasLeNiveau() {
        let before = result(of: stairs("o", -11, reps: 6, sec: 90), daysAgo: 13)
        let next = adjust(stairs("q", 3), after: before, result(of: stairs("p", -4)))
        XCTAssertEqual(next?.run?.blocks.last?.iterations, 6, "le niveau d'avant, sans cran de plus")
        XCTAssertEqual(next?.run?.blocks.last?.steps.first?.goal.value, 90)
        // Après une douleur, l'ancien niveau ne revient pas d'un coup.
        let after = adjust(stairs("q", 3), after: before, result(of: stairs("p", -4), pain: true))
        XCTAssertEqual(after?.run?.blocks.last?.iterations, 5)
        XCTAssertEqual(after?.run?.blocks.last?.steps.first?.goal.value, 60)
    }

    func testSeanceAuMaximumNeRemontePasAuNiveauDAvant() {
        // 6 × 90 s réussi, puis 6 × 60 s ressenti au maximum : pas de retour à 6 × 90 s.
        let before = result(of: stairs("o", -11, reps: 6, sec: 90), daysAgo: 13)
        XCTAssertNil(adjust(stairs("q", 3), after: before, result(of: stairs("p", -4), rpe: 10)))
    }

    func testDeuxSeancesDuresGardentIntervallesLongsEtEscaliers() {
        // La première est celle qui reste quand la semaine a trop de séances dures : elle change d'une semaine à l'autre.
        var profile = AthleteProfile()
        profile.staircases = [Staircase(id: "s1", name: "Grand escalier", steps: 300, climbSec: nil)]
        let choice = ModuleChoice(module: .run, variants: [.urban, .stairs])
        let first = [8, 9].map { i -> SessionKind? in
            let w = PlanWeek(index: i, monday: monday, phase: .development, isDeload: false)
            let kinds = WeekComposer.runKinds(count: 3, week: w, choice: choice, profile: profile, intensity: .firm)
            XCTAssertTrue(kinds.contains(.hillsOrStairs), "escaliers chaque semaine")
            return kinds.first
        }
        XCTAssertEqual(first, [.longIntervals, .hillsOrStairs])
    }

    // #168 : une séance au seuil dès la phase de base, en « Soutenu » et « Intense » seulement.
    func testSeuilDesLaPhaseDeBase() {
        func kinds(_ intensity: PlanIntensity, runs: Int, index: Int) -> [SessionKind] {
            WeekComposer.runKinds(count: runs, week: PlanWeek(index: index, monday: monday, phase: .base, isDeload: false),
                                  choice: ModuleChoice(module: .run, variants: [.urban]), profile: AthleteProfile(), intensity: intensity)
        }
        XCTAssertTrue(kinds(.firm, runs: 4, index: 0).contains(.tempo))
        XCTAssertTrue(kinds(.firm, runs: 4, index: 0).contains(.hillsOrStairs))
        let alone = (0..<2).map { i in kinds(.firm, runs: 3, index: i).filter(\.countsAsHard) }
        XCTAssertEqual(alone, [[.hillsOrStairs], [.tempo]], "trois courses : une semaine sur deux")
        XCTAssertEqual(kinds(.intense, runs: 3, index: 0).filter(\.countsAsHard).count, 1)
        // Trail la même semaine : il reste un footing facile, donc une seule séance rapide. Mollet à ménager : pas de seuil.
        func with(_ variants: Set<ModuleVariant>, spared: Set<BodyZone> = []) -> [SessionKind] {
            var profile = AthleteProfile()
            profile.sparedZones = spared
            return WeekComposer.runKinds(count: 4, week: PlanWeek(index: 0, monday: monday, phase: .base, isDeload: false),
                                         choice: ModuleChoice(module: .run, variants: variants), profile: profile, intensity: .firm)
        }
        XCTAssertTrue(with([.trail]).contains(.easyRun))
        XCTAssertFalse(with([.urban], spared: [.calf]).contains(.tempo))
        for i in 0..<3 { XCTAssertFalse(kinds(.moderate, runs: 4, index: i).contains(.tempo)) }
    }

    // #168 (28/12/2026) : plus d'effort dur, repris de Nuuttila 2022 et Esfarjani 2007.
    func testUneSeanceRapideCourteEnSemaineAllegee() {
        func hard(_ intensity: PlanIntensity, runs: Int = 4) -> Int {
            WeekComposer.runKinds(count: runs, week: PlanWeek(index: 7, monday: monday, phase: .development, isDeload: true),
                                  choice: ModuleChoice(module: .run, variants: [.urban]), profile: AthleteProfile(), intensity: intensity)
                .filter(\.countsAsHard).count
        }
        XCTAssertEqual(hard(.moderate), 1)
        XCTAssertEqual(hard(.moderate, runs: 2), 1)
        XCTAssertEqual(hard(.firm, runs: 3), 1)
        XCTAssertEqual(hard(.gentle), 0)
    }

    func testUneSeancePlusLongueNAJamaisMoinsDEffort() {
        let settings = PlanSettings(id: "demo", name: "Démo", description: nil, objective: .fitness, modules: [ModuleChoice(module: .run)],
                                    principal: .run, trainingDays: [2, 4, 7], sessionMinutes: 60, gymDays: [], startLevel: .health,
                                    startDate: "2030-01-07")
        for phase in [TrainingPhase.base, .development, .specific] {
            let builder = SessionBuilder(settings: settings, profile: AthleteProfile(),
                                         week: PlanWeek(index: 1, monday: monday, phase: phase, isDeload: false), renfoRecords: [:])
            for kind in [SessionKind.tempo, .longIntervals, .shortIntervals, .hillsOrStairs] {
                let work = stride(from: 30, through: 90, by: 5).map { m -> Double in
                    builder.runWorkout(kind, minutes: m).0.blocks.reduce(0) { sum, b in
                        sum + Double(b.iterations) * b.steps.filter { $0.purpose == "work" }.reduce(0) { $0 + ($1.goal.seconds ?? 0) }
                    }
                }
                XCTAssertEqual(work, work.sorted(), "\(phase) \(kind)")
                for m in stride(from: 30, through: 90, by: 5) {
                    let s = PlannedSession(id: "s", date: "2030-01-08", type: .run, title: kind.label, run: builder.runWorkout(kind, minutes: m).0)
                    XCTAssertLessThanOrEqual(LoadPlanner.minutes(of: s), Double(m), "\(phase) \(kind) \(m) min")
                }
            }
        }
    }

    func testSeuilDeBaseCourtLeResteAuxFootings() {
        let week = PlanWeek(index: 1, monday: monday, phase: .base, isDeload: false)
        XCTAssertEqual(PlanGenerator.shortTempo([60, 80, 50], kinds: [.tempo, .longRunEasy, .easyRun], week: week, cap: 60), [35, 80, 60])
        let later = PlanWeek(index: 8, monday: monday, phase: .development, isDeload: false)
        XCTAssertEqual(PlanGenerator.shortTempo([60, 80, 50], kinds: [.tempo, .longRunEasy, .easyRun], week: later, cap: 60), [50, 80, 60])
    }

    func testDoseDEffortDurParEtapes() {
        XCTAssertEqual(HardDose.budget(run: 200, recent: nil, intensity: .moderate), 20)
        XCTAssertEqual(HardDose.budget(run: 200, recent: nil, intensity: .firm), 30)
        XCTAssertEqual(HardDose.budget(run: 200, recent: 28, intensity: .firm), 38)
        XCTAssertEqual(HardDose.budget(run: 160, recent: 40, intensity: .firm), 40, "un quart de la course")
        XCTAssertEqual(HardDose.limits(kinds: [.tempo, .longIntervals], hard: [30, 20], budget: 38), [18, nil])
        XCTAssertEqual(HardDose.limits(kinds: [.tempo, .longIntervals], hard: [30, 20], budget: 30), [12, 18])
        XCTAssertEqual(HardDose.limits(kinds: [.tempo], hard: [20], budget: 30), [nil])
    }

    /// Sur des plans entiers : ni bond d'effort dur, ni plus du quart de la course (à une répétition près).
    func testAucunPlanNeBonditEnEffortDur() throws {
        for days in 2...5 { for minutes in [30, 45, 60, 90] { for intensity in PlanIntensity.allCases {
            var s = PlanSettings(id: "demo", name: "Démo", description: nil, objective: .event(name: "Course de démo", date: "2030-05-26"),
                                 modules: [ModuleChoice(module: .run)], principal: .run, trainingDays: Set(1...days),
                                 sessionMinutes: minutes, gymDays: [], startLevel: .health, startDate: "2030-01-07")
            s.trainingDays = Set([2, 4, 7, 5, 1].prefix(days))
            s.intensity = intensity
            let start = StartingPoint(runMinutesPerWeek: Double(days) * 45, sessionsPerWeek: Double(days))
            let g = try PlanGenerator(settings: s, profile: AthleteProfile(), start: start).generate(today: PlanDate.date("2030-01-07")!)
            var best = 0.0
            for w in g.weeks where w.week.phase != .taper {
                let end = PlanCalendar.day(7, of: w.week.monday)
                let runs = g.plan.sessions.filter { $0.type == .run && $0.date >= PlanCalendar.string(w.week.monday) && $0.date <= PlanCalendar.string(end) }
                let hard = runs.reduce(0) { $0 + HardDose.minutes($1) }
                let who = "\(days) j, \(minutes) min, \(intensity.rawValue), semaine \(w.week.index + 1)"
                if best > 0 { XCTAssertLessThanOrEqual(hard, max(best + 10, intensity > .moderate ? 30 : 20) + 4, who) }
                if hard > 15 { XCTAssertLessThanOrEqual(hard, Double(w.runMinutes) * 0.25 + 4, who) }
                best = max(best, hard)
            }
        } } }
    }

    func testSeuilSansFootingDansLaSemaine() {
        let base = PlanWeek(index: 1, monday: monday, phase: .base, isDeload: false)
        let later = PlanWeek(index: 8, monday: monday, phase: .development, isDeload: false)
        XCTAssertEqual(PlanGenerator.shortTempo([60, 90], kinds: [.tempo, .longRunEasy], week: base, cap: 60, maxLong: 95), [45, 95])
        // Deux séances rapides et une sortie longue : seuil court, pour garder environ trois quarts de course facile.
        XCTAssertEqual(PlanGenerator.shortTempo([45, 45, 75], kinds: [.longIntervals, .tempo, .longRunEasy], week: later, cap: 60, maxLong: 80),
                       [45, 35, 80])
    }

    func testLePlanRespecteLaPlusLongueCourseRecente() throws {
        // 200 min en 5 courses de 40 min, puis un plan à 3 courses : ni sortie longue ni footing à 60 min la première semaine.
        let s = PlanSettings(id: "demo", name: "Démo", description: nil, objective: .fitness, modules: [ModuleChoice(module: .run)],
                             principal: .run, trainingDays: [2, 4, 7], sessionMinutes: 60, gymDays: [], startLevel: .health,
                             startDate: "2030-01-07")
        func firstWeek(_ longest: Double?) throws -> [GeneratedSession] {
            let start = StartingPoint(runMinutesPerWeek: 200, sessionsPerWeek: 5, longestRunMinutes: longest)
            return try XCTUnwrap(PlanGenerator(settings: s, profile: AthleteProfile(), start: start)
                .generate(today: PlanDate.date("2030-01-07")!).weeks.first).sessions
        }
        let capped = try firstWeek(40)
        let long = try XCTUnwrap(capped.first { $0.kind == .longRunEasy }).minutes
        XCTAssertEqual(long, 40)
        XCTAssertLessThanOrEqual(capped.map(\.minutes).max() ?? 0, long, "la sortie longue reste la plus longue")
        XCTAssertGreaterThan(try firstWeek(nil).map(\.minutes).max() ?? 0, 60, "sans la mesure : comme avant")
    }

    func testAncienPointDeDepartRelu() throws {
        let old = try JSONDecoder().decode(StartingPoint.self, from: Data(#"{"runMinutesPerWeek":120,"sessionsPerWeek":3}"#.utf8))
        XCTAssertEqual(old, StartingPoint(runMinutesPerWeek: 120, sessionsPerWeek: 3))
    }

    func testPremiereSortieLongueCaleeSurLaPlusLongueRecente() {
        XCTAssertEqual(StartingPoint(runMinutesPerWeek: 150, longestRunMinutes: 60).firstLongRunCap(), 65)
        XCTAssertNil(StartingPoint(runMinutesPerWeek: 150).firstLongRunCap(), "plan d'avant : inchangé")
        XCTAssertEqual(LoadPlanner.longest([200, 60, 50]), 60, "montre oubliée en marche")
    }

    func testEnFormeJamaisPlusDeTrentePourCentDEffort() {
        let done = result(of: stairs("p", -4, reps: 4, sec: 90))
        let next = adjust(stairs("q", 3), after: done, signals: IntervalSignals(formAhead: true, sessionMinutes: 60))
        XCTAssertEqual(next?.run?.blocks.last?.iterations, 5, "4 → 6 × 90 s ferait +50 %")
    }

    func testCotesDeQuaranteCinqSecondes() {
        var hills = stairs("q", 3)
        hills.run?.blocks = [RunBlock(iterations: 6, steps: [step(45, "work", zone: 5), step(90, "recovery")])]
        let next = adjust(hills, after: result(of: hills))
        XCTAssertEqual(next?.run?.blocks.last?.iterations, 7)
        XCTAssertEqual(next?.run?.blocks.last?.steps.first?.goal.value, 45)
    }

    func testEscaliersMontentAussiQuandLesCoursesSAllongent() {
        // Même semaine : footing et sortie longue allongés par la progression, escaliers au cran suivant.
        let last = [stairs("l1", -6), easy("l2", -4, minutes: 40), easy("l3", -2, minutes: 40)]
        let next = [stairs("q", 2), easy("b", 4, minutes: 40), easy("c", 6, minutes: 40)]
        let d = LoadPlanner.decide(items: history(), sessions: last + next, isDone: { $0.hasPrefix("l") }, progression: 1.10,
                                   intervals: [result(of: last[0])], now: now)
        XCTAssertEqual(d.changed["b"]?.coachNote, LoadPlanner.progressionUpNote)
        XCTAssertEqual(d.changed["q"]?.coachNote, IntervalPlanner.upNote)
    }

    func testEscaliersPlafonnesEnPhaseDeBase() {
        // Zone 4 : jamais plus d'environ 10 min de montée ; zone 5 : davantage.
        let done = stairs("p", -4, reps: 7, sec: 90)
        XCTAssertEqual(adjust(stairs("q", 3), after: result(of: done), signals: IntervalSignals(sessionMinutes: 90))?
            .run?.blocks.last?.iterations, 7)
        let hard = stairs("p", -4, reps: 7, sec: 90, zone: 5)
        let long = [easy("a", 4, minutes: 60), easy("b", 6, minutes: 90)]
        XCTAssertEqual(adjust(stairs("q", 3, reps: 4, sec: 90, zone: 5), after: result(of: hard), others: long,
                              signals: IntervalSignals(sessionMinutes: 90))?.run?.blocks.last?.iterations, 8)
    }

    func testZonePlusHauteSansMonteeEnPlus() {
        XCTAssertNil(adjust(stairs("q", 3, reps: 4, sec: 90, zone: 5), after: result(of: stairs("p", -4, reps: 6, sec: 90))))
    }

    func testSemaineAllegeeGardeLesEscaliersDuPlan() {
        let before = [easy("x", -5, minutes: 60), easy("y", -2, minutes: 90)]
        let light = [easy("a", 4, minutes: 25), easy("b", 6, minutes: 40)]
        XCTAssertNil(adjust(stairs("q", 3), after: result(of: stairs("p", -4)), others: before + light))
    }

    func testEscalierCourtUneMonteeDePlus() {
        let next = adjust(freeStairs("q", 3, reps: 6), after: result(of: freeStairs("p", -4, reps: 6)))
        XCTAssertEqual(next?.run?.blocks.last?.iterations, 7)
        XCTAssertEqual(next?.run?.blocks.last?.steps.first?.goal.type, "open")
        XCTAssertEqual(next?.notes, "Petit escalier : 7 montées rapides, redescends en marchant.")
    }

    func testMonteeChronometreeGardee() {
        var s = stairs("q", 3, reps: 4)
        let timed = freeStairs("t", 3, reps: 1).run!.blocks[0]
        s.run?.blocks.insert(timed, at: 0)
        let next = adjust(s, after: result(of: stairs("p", -4, reps: 4)))
        XCTAssertEqual(next?.run?.blocks.first, timed)
        XCTAssertEqual(next?.run?.blocks.last?.iterations, 5)
    }

    func testEscaliersJamaisAUneAllureAPlat() {
        XCTAssertNil(RunTest.withPace(stairs("q", 3), paces: RunTest.paces(seconds: 900)))
    }

    // MARK: Durée de séance au maximum (#243)

    /// Séances de 30 min, escalier fictif dont la montée tranquille dure `full` secondes.
    private func at30(full: Double? = 300) -> IntervalSignals {
        IntervalSignals(sessionMinutes: 30, staircases: full.map { [grand($0)] } ?? [])
    }

    private func grand(_ climbSec: Double, name: String = "Grand escalier") -> Staircase {
        Staircase(id: name, name: name, steps: nil, climbSec: Int(climbSec))
    }

    private func core(_ s: PlannedSession?) -> [Double?] {
        guard let b = s?.run?.blocks.last else { return [] }
        return [Double(b.iterations)] + b.steps.map(\.goal.seconds)
    }

    func testAuMaximumDesMonteesPlusLonguesAEffortEgal() {
        // 4 × 90 s remplissent 30 min : 3 × 120 s, même temps d'effort et même durée de séance.
        let next = adjust(stairs("q", 3, reps: 4, sec: 90), after: result(of: stairs("p", -4, reps: 4, sec: 90)), signals: at30())
        XCTAssertEqual(core(next), [3, 120, 180])
        XCTAssertEqual(next?.coachNote, IntervalPlanner.upNote)
        XCTAssertEqual(next?.notes, "Grand escalier : 3 × 120 s de montée rapide, puis redescends en marchant.")
        XCTAssertEqual(LoadPlanner.minutes(of: next!), 30, accuracy: 0.01)
        // Puis 2 × 180 s.
        let after = adjust(stairs("q", 3, reps: 4, sec: 90), after: result(of: next!), signals: at30())
        XCTAssertEqual(core(after), [2, 180, 270])
        XCTAssertEqual(after?.coachNote, IntervalPlanner.upNote)
    }

    func testMonteeJamaisPlusLongueQueLEscalier() {
        // Montée tranquille de 200 s : 160 s en montant vite. 120 s possibles, 180 s non.
        let at120 = stairs("p", -4, reps: 3, sec: 120)
        let next = adjust(stairs("q", 3, reps: 4, sec: 90), after: result(of: at120), signals: at30(full: 200))
        XCTAssertEqual(core(next), [3, 120, 180], "le niveau atteint reste")
        XCTAssertEqual(next?.notes?.components(separatedBy: "\n").last,
                       "Tu es au maximum de tes séances de 30 min ; 15 min de plus te feraient progresser.")
        // Escalier trop court (140 s) ou inconnu : pas de montées plus longues, seulement la consigne.
        for full in [140.0, nil] {
            let same = adjust(stairs("q", 3, reps: 4, sec: 90), after: result(of: stairs("p", -4, reps: 4, sec: 90)),
                              signals: at30(full: full))
            XCTAssertEqual(core(same), [4, 90, 135])
            XCTAssertEqual(same?.coachNote, IntervalPlanner.maxNote)
        }
    }

    func testMonteesPlusLonguesRepartentApresUneMonteeChronometree() {
        // 2 × 180 s il y a deux semaines, puis semaine de montée chronométrée (chrono + 3 × 90 s) réussie :
        // les montées de 180 s restent (pas de retour à 3 × 120 s).
        let at180 = result(of: stairs("o", -11, reps: 2, sec: 180), daysAgo: 13)
        let timed = result(of: withTimedClimb(stairs("p", -4, reps: 3, sec: 90)))
        let next = adjust(stairs("q", 3, reps: 4, sec: 90), after: at180, timed, signals: at30())
        XCTAssertEqual(core(next), [2, 180, 270])
        XCTAssertTrue(next?.notes?.hasSuffix("15 min de plus te feraient progresser.") ?? false)
    }

    func testMonteesPlusLonguesRepartentApresUneSemaineAllegee() {
        // 2 × 180 s, puis semaine allégée (3 × 90 s) réussie : on retrouve 2 × 180 s.
        let at180 = result(of: stairs("o", -11, reps: 2, sec: 180), daysAgo: 13)
        let light = result(of: stairs("p", -4, reps: 3, sec: 90))
        let next = adjust(stairs("q", 3, reps: 4, sec: 90), after: at180, light, signals: at30())
        XCTAssertEqual(core(next), [2, 180, 270])
        XCTAssertEqual(next?.coachNote, IntervalPlanner.sameNote)
        // Ratée depuis : plus de montées longues gardées.
        let failed = result(of: stairs("p", -4, reps: 4, sec: 90), pain: true)
        XCTAssertNotEqual(core(adjust(stairs("q", 3, reps: 4, sec: 90), after: at180, failed, signals: at30())), [2, 180, 270])
    }

    func testMonteesPlusLonguesBorneesParLEscalierDeLaSeance() {
        let done = result(of: stairs("p", -4, reps: 4, sec: 90))
        // Le profil a un escalier bien plus long, mais la séance se fait sur le Grand escalier (140 s) : pas de 120 s.
        let other = IntervalSignals(sessionMinutes: 30, staircases: [grand(140), grand(600, name: "Tour")])
        let same = adjust(stairs("q", 3, reps: 4, sec: 90), after: done, signals: other)
        XCTAssertEqual(core(same), [4, 90, 135])
        XCTAssertEqual(same?.coachNote, IntervalPlanner.maxNote)
        // Escalier de la séance inconnu du profil : pas de montées plus longues.
        let unknown = adjust(stairs("q", 3, reps: 4, sec: 90), after: done,
                             signals: IntervalSignals(sessionMinutes: 30, staircases: [grand(600, name: "Tour")]))
        XCTAssertEqual(core(unknown), [4, 90, 135])
        // Retrouvé par son nom, aussi dans la consigne des escaliers en continu.
        let all = [grand(300), grand(600, name: "Grand")]
        XCTAssertEqual(IntervalPlanner.staircase(of: stairs("q", 3), in: all)?.name, "Grand escalier")
        XCTAssertEqual(IntervalPlanner.staircase(of: continuous("c", 3, minutes: 15), in: all)?.name, "Grand escalier")
        XCTAssertNil(IntervalPlanner.staircase(of: stairs("q", 3), in: [grand(600, name: "Tour")]))
        // Deux escaliers du même nom : le plus court, par prudence.
        XCTAssertEqual(IntervalPlanner.staircase(of: stairs("q", 3), in: [grand(600), grand(140)])?.estimatedClimbSec, 140)
    }

    func testMonteesPlusLonguesSeulementAEffortEgal() {
        // 5 × 90 s (7 min 30) ne se partage pas en montées de 120 ou 180 s : pas de forme plus longue.
        let r = IntervalRung(reps: 5, workSec: 90, restSec: 135, zone: 4)
        XCTAssertNil(IntervalPlanner.longerClimbs(r, sec: 120))
        XCTAssertNil(IntervalPlanner.longerClimbs(r, sec: 180))
        XCTAssertEqual(IntervalPlanner.longerClimbs(IntervalRung(reps: 6, workSec: 90, restSec: 135, zone: 4), sec: 180)?.reps, 3)
    }

    func testMonteesLonguesJustesGardeesRateesRedescendent() {
        let at120 = stairs("p", -4, reps: 3, sec: 120)
        let kept = adjust(stairs("q", 3, reps: 4, sec: 90), after: result(of: at120, rpe: 10), signals: at30())
        XCTAssertEqual(core(kept), [3, 120, 180], "juste : même niveau, mêmes montées")
        XCTAssertEqual(kept?.coachNote, IntervalPlanner.sameNote)
        let failed = adjust(stairs("q", 3, reps: 6, sec: 60), after: result(of: at120, pain: true), signals: at30())
        XCTAssertNil(failed, "ratée : un cran plus bas, la séance du plan (6 × 60 s)")
    }

    func testAuMaximumLaConsigneLeDit() {
        let at180 = stairs("p", -4, reps: 2, sec: 180)
        let next = adjust(stairs("q", 3, reps: 4, sec: 90), after: result(of: at180), signals: at30())
        XCTAssertEqual(core(next), [2, 180, 270])
        XCTAssertTrue(next?.notes?.hasSuffix("Tu es au maximum de tes séances de 30 min ; 15 min de plus te feraient progresser.") ?? false)
        // Pas de réussite : pas de phrase.
        XCTAssertFalse(adjust(stairs("q", 3, reps: 4, sec: 90), after: result(of: at180, rpe: 10), signals: at30())?
            .notes?.contains("maximum") ?? false)
    }

    func testMinutesDePlusPourProgresser() {
        let s = stairs("q", 3, reps: 4, sec: 90)
        let next = IntervalRung(reps: 5, workSec: 90, restSec: 135, zone: 4)  // 18 min 45
        XCTAssertEqual(IntervalPlanner.extraMinutes(for: next, session: s, limit: 30), 15)  // 25 + 18 min 45 ≤ 45
        XCTAssertNil(IntervalPlanner.extraMinutes(for: IntervalRung(reps: 50, workSec: 90, restSec: 135), session: s, limit: 90))
        XCTAssertEqual(IntervalPlanner.maxMessage(limit: 90, extra: nil), "Tu es au maximum de tes séances de 90 min.")
    }

    /// Escaliers en continu du plan : 10 min d'échauffement, `minutes` en continu en zone 3, 5 min de retour au calme.
    private func continuous(_ id: String, _ day: Int, minutes: Double) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .run, title: SessionKind.stairsEndurance.label,
                       notes: "Escaliers en continu (Grand escalier) : montées et descentes enchaînées, à ton rythme.",
                       run: RunWorkout(warmup: warm(10), blocks: [RunBlock(iterations: 1, steps: [
                           RunStep(purpose: "work", goal: StepGoal(type: "time", value: minutes, unit: "min"),
                                   alert: StepAlert(type: "hrZone", zone: 3))])], cooldown: warm(5)))
    }

    func testEscaliersEnContinuProgressentDUneSeanceALAutre() {
        let next = adjust(continuous("q", 3, minutes: 10), after: result(of: continuous("p", -4, minutes: 12)))
        XCTAssertEqual(next?.run?.blocks.last?.steps.first?.goal.seconds, 13 * 60, "une minute de plus que la dernière")
        XCTAssertEqual(next?.coachNote, IntervalPlanner.upNote)
        XCTAssertEqual(next?.notes, "13 min d'escaliers en continu. Escaliers en continu (Grand escalier) : montées et descentes enchaînées, à ton rythme.")
        XCTAssertEqual(next?.run?.warmup, warm(10))
        // Ratée : une minute de moins.
        let failed = adjust(continuous("q", 3, minutes: 10), after: result(of: continuous("p", -4, minutes: 10), pain: true))
        XCTAssertEqual(failed?.run?.blocks.last?.steps.first?.goal.seconds, 9 * 60)
        XCTAssertEqual(failed?.coachNote, IntervalPlanner.downNote)
    }

    func testEscaliersEnContinuAuMaximumDeLaDuree() {
        let next = adjust(continuous("q", 3, minutes: 15), after: result(of: continuous("p", -4, minutes: 15)),
                          signals: IntervalSignals(sessionMinutes: 30))
        XCTAssertEqual(next?.run?.blocks.last?.steps.first?.goal.seconds, 15 * 60)
        XCTAssertEqual(next?.coachNote, IntervalPlanner.maxNote)
        XCTAssertTrue(next?.notes?.hasSuffix("Tu es au maximum de tes séances de 30 min ; 15 min de plus te feraient progresser.") ?? false)
    }

    func testEscaliersEnContinuUneMinuteAuPlusMemeEnForme() {
        let next = adjust(continuous("q", 3, minutes: 10), after: result(of: continuous("p", -4, minutes: 12)),
                          signals: IntervalSignals(formAhead: true, sessionMinutes: 45))
        XCTAssertEqual(next?.run?.blocks.last?.steps.first?.goal.seconds, 13 * 60, "pas de deux minutes d'un coup")
    }

    func testEscaliersEnContinuJamaisPlusDe25PourcentAuDelaDuTenu() {
        // Le plan prévoit 20 min, la plus longue séance tenue en fait 12 : 15 min au plus.
        let next = adjust(continuous("q", 3, minutes: 20), after: result(of: continuous("p", -4, minutes: 12)))
        XCTAssertEqual(next?.run?.blocks.last?.steps.first?.goal.seconds, 15 * 60)
        XCTAssertEqual(next?.coachNote, IntervalPlanner.downNote)
        // Une séance ratée ne compte pas comme tenue.
        let failed = result(of: continuous("o", -2, minutes: 16), daysAgo: 1, pain: true)
        XCTAssertEqual(adjust(continuous("q", 3, minutes: 20), after: result(of: continuous("p", -4, minutes: 12), daysAgo: 6),
                              failed)?.run?.blocks.last?.steps.first?.goal.seconds, 15 * 60)
        // Durée déjà tenue : une minute de plus, comme d'habitude.
        XCTAssertEqual(adjust(continuous("q", 3, minutes: 20), after: result(of: continuous("p", -4, minutes: 20)))?
            .run?.blocks.last?.steps.first?.goal.seconds, 21 * 60)
    }

    func testEscaliersEnContinuNiTestNiVersionDuJour() {
        let s = continuous("q", 1, minutes: 15)
        XCTAssertNil(RunTest.pick(sessions: [s], week: week, firstDay: monday, isDone: { _ in false }, declined: [],
                                  lastTest: nil, goals: [], blocked: false, cal: cal))
        XCTAssertNil(Recovery.todayVersion(s, state: .fresh, sessionMinutes: 60), "pas de minute de plus le jour même")
    }

    // MARK: Test 3 km en phase de base

    func testLeTestPeutPrendreLaPlaceDesEscaliers() {
        func pick(_ sessions: [PlannedSession]) -> PlannedSession? {
            RunTest.pick(sessions: sessions, week: week, firstDay: monday, isDone: { _ in false }, declined: [],
                         lastTest: nil, goals: [], blocked: false, cal: cal)
        }
        XCTAssertEqual(pick([stairs("q", 1), easy("a", 3, minutes: 40)])?.id, "q")
        var flat = stairs("r", 4)
        flat.title = "Intervalles longs"
        XCTAssertEqual(pick([stairs("q", 1), flat])?.id, "r", "les intervalles à plat d'abord")
        var timed = stairs("q", 1)
        timed.run?.blocks.insert(freeStairs("t", 1, reps: 1).run!.blocks[0], at: 0)
        XCTAssertNil(pick([timed]), "une montée chronométrée est déjà un test")
    }

    // MARK: Le plan entier

    private func plan(minutes: Int, stairs: Bool = false, days: Set<Int> = [2, 4, 7]) throws -> GeneratedPlan {
        var profile = AthleteProfile()
        if stairs { profile.staircases = [Staircase(id: "s1", name: "Grand escalier", steps: 300, climbSec: nil)] }
        let s = PlanSettings(id: "demo", name: "Plan de démo", description: "Note fictive",
                             objective: .event(name: "Course fictive", date: "2030-06-09"),
                             modules: [ModuleChoice(module: .run, variants: stairs ? [.urban, .stairs] : [.urban])],
                             principal: .run, trainingDays: days, sessionMinutes: minutes, gymDays: [],
                             startLevel: .test, startDate: "2030-01-07")
        let today = cal.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!
        return try PlanGenerator(settings: s, profile: profile, start: .unknown).generate(today: today)
    }

    private func isLong(_ s: GeneratedSession) -> Bool { s.kind == .longRunEasy || s.kind == .longRunProgressive }

    /// Le défaut signalé dans #230 : 30 min partout, semaine après semaine.
    func testLaSortieLongueDevientVraimentLongue() throws {
        for minutes in [30, 45] {
            let g = try plan(minutes: minutes)
            let build = g.weeks.filter { !$0.week.isDeload && $0.week.phase != .taper && !$0.isPartial }
            let longs = build.map { w in w.sessions.filter(isLong).map(\.minutes).max() ?? 0 }
            XCTAssertGreaterThanOrEqual(longs[5], longs[0] + 15, "\(minutes) min : après six semaines de progression \(longs)")
            for (a, b) in zip(longs, longs.dropFirst()) {
                XCTAssertLessThanOrEqual(b, max(a + 5, Int(Double(a) * 1.10)), "jamais de saut")
            }
            for w in build.dropFirst(3) {
                let other = w.sessions.filter { !isLong($0) }.map(\.minutes).max() ?? 0
                let long = w.sessions.filter(isLong).map(\.minutes).max() ?? 0
                XCTAssertGreaterThanOrEqual(long, other + 10, "semaine \(w.week.index + 1) : plus longue que les autres")
            }
        }
    }

    func testSemaineAllegeeSansSortieLongueRecord() throws {
        for days in [Set([2, 7]), Set([2, 4, 7])] {
            var last = 0
            for w in try plan(minutes: 30, days: days).weeks where w.week.phase != .taper {
                let long = w.sessions.filter(isLong).map(\.minutes).max() ?? 0
                if w.week.isDeload { XCTAssertLessThanOrEqual(long, last) } else { last = long }
            }
        }
    }

    func testEscaliersPresentsDansChaquePhase() throws {
        let g = try plan(minutes: 45, stairs: true)
        for phase in [TrainingPhase.base, .development, .specific] {
            XCTAssertTrue(g.weeks.filter { $0.week.phase == phase }.flatMap(\.sessions)
                .contains { $0.kind == .hillsOrStairs || $0.kind == .stairsEndurance }, phase.label)
        }
        let early = g.weeks.filter { $0.week.phase == .base || $0.week.phase == .development }
        let climbs = early.flatMap(\.sessions).filter { $0.kind == .hillsOrStairs }
        let days: [Date] = climbs.map(\.date).sorted()
        for (a, b) in zip(days, days.dropFirst()) {
            XCTAssertLessThanOrEqual(cal.dateComponents([.day], from: a, to: b).day ?? 99, 21, "assez rapprochés pour progresser")
        }
        XCTAssertFalse(try plan(minutes: 45).weeks.filter { $0.week.phase == .development }.flatMap(\.sessions)
            .contains { $0.kind == .hillsOrStairs }, "sans escalier : programme inchangé")
    }

    // MARK: Autre sport

    /// Trois semaines à 3 × 40 min, plus la semaine dernière selon `last`.
    private func history(last: [Double] = [40, 40, 40]) -> [LoadItem] {
        var items: [LoadItem] = []
        for w in 2...4 {
            for d in [0, 2, 4] { items.append(item(-7 * w + d, 40)) }
        }
        for (i, minutes) in last.enumerated() { items.append(item(-7 + 2 * i, minutes)) }
        return items
    }

    private func item(_ day: Int, _ minutes: Double) -> LoadItem {
        LoadItem(date: cal.date(byAdding: .day, value: day, to: monday)!.addingTimeInterval(43_200),
                 minutes: minutes, effort: 4, isRun: true)
    }

    private let sportNote = "Allégée par le coach (squash la veille)"

    func testNoteDUnAutreSport() {
        XCTAssertTrue(ReplacementPlanner.isSportLightNote(sportNote))
        XCTAssertTrue(ReplacementPlanner.isSportLightNote("Allégée par le coach (vélo plus tôt)"))
        XCTAssertFalse(ReplacementPlanner.isSportLightNote(FeedbackPlanner.tiredNote), "la fatigue bloque toujours")
        XCTAssertFalse(ReplacementPlanner.isSportLightNote(LoadPlanner.heavyWeekNote))
    }

    func testUnAutreSportNeBloquePlusLesAutresCourses() {
        // 40 min ramenées à 28 par le squash : les 12 min perdues ne sont pas rattrapées, mais la hausse reste.
        let sessions = [easy("a", 1, minutes: 28, note: sportNote), easy("b", 3, minutes: 40), easy("c", 5, minutes: 40)]
        let d = LoadPlanner.decide(items: history(), sessions: sessions, isDone: { _ in false }, progression: 1.10, now: now)
        XCTAssertNil(d.changed["a"], "la séance allégée ne bouge pas")
        XCTAssertGreaterThan(d.changed["b"]?.plannedMinutes ?? 0, 40)
        let total: Int = 40 + (d.changed["b"]?.plannedMinutes ?? 40) + (d.changed["c"]?.plannedMinutes ?? 40)
        XCTAssertLessThanOrEqual(total, 132, "+10 % au plus, sans rattrapage")
    }

    func testSortieLongueRemplaceeNeBloquePlusLesFootings() {
        // Semaine dernière : sortie longue de 75 min remplacée par du squash, pas refaite ; cette semaine, la sortie
        // longue est ramenée à 60 min. Les footings peuvent quand même s'allonger.
        let note = ReplacementPlanner.longRunReplacedNote("squash")
        XCTAssertTrue(ReplacementPlanner.isLongRunReplacedNote(note))
        let last = [easy("l1", -7, minutes: 30), easy("l2", -5, minutes: 30), easy("l3", -2, minutes: 75, title: "Sortie longue calme")]
        let next = [easy("a", 1, minutes: 30), easy("b", 3, minutes: 30),
                    easy("c", 6, minutes: 60, title: "Sortie longue calme", note: note)]
        let d = LoadPlanner.decide(items: history(last: [30, 30, 60]), sessions: last + next, isDone: { $0.hasPrefix("l") },
                                   progression: 1.10, now: now)
        XCTAssertNil(d.changed["c"], "la sortie longue ramenée ne bouge pas")
        XCTAssertEqual(d.changed["a"]?.coachNote, LoadPlanner.progressionUpNote)
        let total = [d.changed["a"], d.changed["b"]].map { $0?.plannedMinutes ?? 30 }.reduce(60, +)
        XCTAssertLessThanOrEqual(total, 132, "+10 % au plus")
    }

    /// #236 : footing de lundi pas marqué « séance du jour », mais une course en gris ce jour-là : elle n'est pas
    /// comptée deux fois (faite + prévue non faite), la semaine peut encore progresser.
    func testCourseEnGrisPasCompteeDeuxFois() {
        let sessions = [easy("a", 0, minutes: 40), easy("b", 3, minutes: 40), easy("c", 5, minutes: 40)]
        var grey = item(0, 40)
        grey.isExtra = true
        let d = LoadPlanner.decide(items: history() + [grey], sessions: sessions, isDone: { _ in false },
                                   progression: 1.10, now: now)
        XCTAssertGreaterThan(d.changed["b"]?.plannedMinutes ?? 40, 40, "40 faites + 80 prévues : la hausse reste")
        // Témoin (avant #236) : comptée deux fois, la semaine paraissait déjà trop chargée.
        let twice = LoadPlanner.decide(items: history() + [item(0, 40)], sessions: sessions, isDone: { _ in false },
                                       progression: 1.10, now: now)
        XCTAssertLessThanOrEqual(twice.changed["b"]?.plannedMinutes ?? 40, 40)
    }

    /// #236 : un échauffement coupé court (en gris) ne fait pas oublier le reste de la course prévue ce jour-là.
    func testCourseEnGrisCourteLaisseLeResteDuPrevu() {
        let sessions = [easy("a", 0, minutes: 40), easy("b", 3, minutes: 40), easy("c", 5, minutes: 40)]
        func week(grey minutes: Double) -> Double {
            var grey = item(0, minutes)
            grey.isExtra = true
            let d = LoadPlanner.decide(items: history() + [grey], sessions: sessions, isDone: { _ in false },
                                       progression: 1.10, now: now)
            return Double(d.changed["b"]?.plannedMinutes ?? 40)
        }
        XCTAssertEqual(week(grey: 8), week(grey: 40), accuracy: 0.01, "8 faites + 32 à faire = 40 faites : même suite")
    }

    /// Relecture : les minutes en gris d'une course prévue ne sont pas « de l'avance » : une semaine dernière
    /// incomplète ne fait pas raccourcir celle-ci.
    func testCourseEnGrisNestPasDeLAvance() {
        let sessions = [easy("p1", -7, minutes: 40), easy("p2", -5, minutes: 40), easy("p3", -3, minutes: 40),
                        easy("a", 0, minutes: 40), easy("b", 3, minutes: 40), easy("c", 5, minutes: 40)]
        var grey = item(0, 40)
        grey.isExtra = true
        let d = LoadPlanner.decide(items: history(last: [40, 35]) + [grey], sessions: sessions,
                                   isDone: { $0 == "p1" || $0 == "p2" }, progression: 1.0, now: now)
        XCTAssertGreaterThanOrEqual(d.changed["b"]?.plannedMinutes ?? 40, 40)
        XCTAssertGreaterThanOrEqual(d.changed["c"]?.plannedMinutes ?? 40, 40)
    }

    func testFatigueBloqueToujours() {
        let sessions = [easy("a", 1, minutes: 28, note: FeedbackPlanner.tiredNote), easy("b", 3, minutes: 40), easy("c", 5, minutes: 40)]
        XCTAssertTrue(LoadPlanner.decide(items: history(), sessions: sessions, isDone: { _ in false }, progression: 1.10, now: now)
            .changed.isEmpty)
    }

    func testCourseRemplaceeNeFaitPasRaccourcirLaSemaineSuivante() {
        let last = [easy("l1", -7, minutes: 40), easy("l2", -5, minutes: 40), easy("l3", -3, minutes: 40)]
        let next = [easy("a", 1, minutes: 40), easy("b", 3, minutes: 40), easy("c", 5, minutes: 40)]
        func changed(_ done: [Double], _ factor: Double) -> [String: PlannedSession] {
            LoadPlanner.decide(items: history(last: done), sessions: last + next, isDone: { $0.hasPrefix("l") },
                               progression: factor, now: now).changed
        }
        XCTAssertTrue(changed([40, 40], 1.10).isEmpty, "une course en moins la semaine dernière : le plan reste")
        XCTAssertFalse(changed([40], 1.10).isEmpty, "moins de la moitié courue : reprise plus douce")
        XCTAssertFalse(changed([40, 40], 0.90).isEmpty, "fatigue : la baisse reste")
    }
}
