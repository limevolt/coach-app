// YourDaysTests.swift — « Tes jours » (#292) : performer, calme, repos, salle et escaliers. Données fictives.

import XCTest
@testable import Coach

final class YourDaysTests: XCTestCase {
    private func athlete(_ name: String) -> FictionalAthlete { FictionalAthlete.team.first { $0.name == name }! }

    private func generate(_ a: FictionalAthlete, _ change: (inout PlanSettings) -> Void = { _ in }) throws -> GeneratedPlan {
        var s = a.settings
        change(&s)
        return try PlanGenerator(settings: s, profile: a.profile, start: a.startingPoint).generate(today: FictionalAthlete.today)
    }

    private func days(_ s: PlanSettings, _ p: AthleteProfile = AthleteProfile()) -> YourDays { YourDays(settings: s, profile: p, usesGym: true) }

    // MARK: La page

    func testOpeningThePageChangesNothing() {
        for a in FictionalAthlete.team {
            XCTAssertEqual(days(a.settings, a.profile).applied(to: a.settings), a.settings, a.name)
        }
    }

    func testLevelsAndPlaces() {
        let a = athlete("Lea")
        var d = days(a.settings, a.profile)
        XCTAssertEqual((1...7).map(d.level), [.perform, .perform, .rest, .perform, .rest, .perform, .perform])
        XCTAssertEqual(d.places(1), [.gym, .stairs])
        d.set(.calm, on: 1)
        XCTAssertEqual(d.places(1), [.gym], "pas d'escalier un jour calme")
        d.set(.rest, on: 2)
        XCTAssertEqual(d.places(2), [])
        d.set(.perform, on: 3)
        d.toggle(.stairs, on: 4)
        let s = d.applied(to: a.settings)
        XCTAssertEqual(s.effectiveTrainingDays, [1, 3, 4, 6, 7])
        XCTAssertEqual(s.calmDays, [1])
        XCTAssertEqual(s.gymDays, [1], "un jour de repos n'est plus un jour de salle")
        XCTAssertEqual(s.stairDays, [1, 3, 6, 7])
        d.toggle(.stairs, on: 4)
        XCTAssertNil(d.applied(to: a.settings).stairDays, "partout : pas de préférence")
    }

    func testTheClassKeepsItsDay() {
        let a = athlete("Omar")
        var d = days(a.settings, a.profile)
        let day = a.settings.classDays.first!
        XCTAssertEqual(d.places(day), [])
        d.set(.rest, on: day)
        XCTAssertEqual(d.level(day), .perform)
    }

    func testAdviceAsksForDaysApart() {
        XCTAssertEqual(YourDays.apart([2, 3]), 1)
        XCTAssertEqual(YourDays.apart([1, 7]), 1, "dimanche touche lundi")
        XCTAssertEqual(YourDays.apart([2, 4, 6]), 3)
        XCTAssertEqual(YourDays.apart(Set(1...7)), 3)
        var s = athlete("Victor").settings
        XCTAssertNil(YourDays.advice(s, profile: AthleteProfile()))
        s.calmDays = [1, 4, 6, 7]
        let said = YourDays.advice(s, profile: AthleteProfile())
        XCTAssertEqual(said?.hasPrefix("Il me faut deux jours pour performer, pas collés. "), true, said ?? "rien")
        XCTAssertEqual(said?.hasSuffix(" irait bien."), true)
    }

    // MARK: Le plan

    func testNothingFastOnACalmDayAndClimbsWhereThereAreStairs() throws {
        for a in FictionalAthlete.team {
            let calm = Set(a.trainingDays.sorted().enumerated().filter { $0.offset % 2 == 1 }.map(\.element))
            let stairs = a.trainingDays.subtracting(calm).sorted().first.map { Set([$0]) } ?? []
            let plan = try generate(a) { $0.calmDays = calm; $0.stairDays = stairs }
            for s in plan.weeks.flatMap(\.sessions) {
                if calm.contains(s.isoDay), s.kind != .martialCrossClass {
                    XCTAssertFalse(s.kind.needsPerformDay, "\(a.name) \(s.date) \(s.kind)")
                    XCTAssertNotEqual(s.kind, .longRunProgressive, a.name)
                }
                XCTAssertNotEqual(s.kind == .stairsEndurance && !stairs.contains(s.isoDay), true, "\(a.name) \(s.date)")
            }
            XCTAssertEqual(plan.weeks.count, try generate(a).weeks.count)
        }
    }

    /// Assez de jours pour performer : des jours calmes ne coûtent ni séances rapides ni volume.
    func testCalmDaysCostNothingWhenEnoughDaysRemain() throws {
        var report = ["sportif | calmes | rapides | min dures | course | séances"]
        var fastBefore = 0, fastAfter = 0
        for a in FictionalAthlete.team {
            var s = a.settings
            // Autant de jours calmes que possible sans que le coach manque de place.
            for d in a.trainingDays.sorted(by: >) where !s.classDays.contains(d) {
                var t = s
                t.calmDays.insert(d)
                if YourDays.advice(t, profile: a.profile) == nil { s = t }
            }
            guard YourDays.advice(s, profile: a.profile) == nil, !s.calmDays.isEmpty else { report.append("\(a.name) | aucun jour calme possible"); continue }
            func measure(_ p: GeneratedPlan) -> (fast: Int, hard: Int, run: Int, count: Int) {
                let all = p.weeks.flatMap(\.sessions)
                return (all.filter(\.kind.needsPerformDay).count, Int(p.plan.sessions.map(HardDose.minutes).reduce(0, +)),
                        all.filter { $0.kind.module == .run }.map(\.minutes).reduce(0, +), all.count)
            }
            let b = measure(try generate(a)), c = measure(try generate(a) { $0.calmDays = s.calmDays })
            report.append("\(a.name) | \(s.calmDays.sorted()) | \(b.fast)→\(c.fast) | \(b.hard)→\(c.hard) | \(b.run)→\(c.run) | \(b.count)→\(c.count)")
            fastBefore += b.fast; fastAfter += c.fast
            XCTAssertGreaterThanOrEqual(c.fast, b.fast - 1, "\(a.name) : séances rapides")
            XCTAssertGreaterThanOrEqual(Double(c.hard), Double(b.hard) * 0.85, "\(a.name) : minutes dures")
            XCTAssertGreaterThanOrEqual(Double(c.run), Double(b.run) * 0.95, "\(a.name) : volume")
            XCTAssertGreaterThanOrEqual(c.count, b.count - 1, "\(a.name) : séances")
        }
        XCTAssertGreaterThanOrEqual(fastAfter, fastBefore, "toute l'équipe")
        report.append("total rapides \(fastBefore)→\(fastAfter)")
        print("JOURS " + report.joined(separator: "\nJOURS "))
    }

    // MARK: Les changements de tous les jours

    func testMovedSessionsRespectCalmDays() {
        let fast = PlannedSession(id: "f", date: "2030-01-08", type: .circuit, title: "Circuit")
        var off = DayOffPlanner(trainingDays: [], isDone: { _ in false })
        off.calmDays = [4]
        XCTAssertEqual(off.concern(moving: fast, to: "2030-01-10", in: [fast]), .calmDay)
        XCTAssertNil(off.concern(moving: fast, to: "2030-01-11", in: [fast]))
        let hard = PlannedSession(id: "h", date: "2030-01-09", type: .circuit, title: "Circuit")
        let tired = DayOffPlanner(trainingDays: [], calmDays: [4], isDone: { $0 == "h" })
        XCTAssertEqual(tired.warning(launching: fast, in: [hard, fast], now: StrictDate.date("2030-01-10")!), "La veille est déjà dure.")
        XCTAssertNil(off.warning(launching: fast, in: [fast], now: StrictDate.date("2030-01-10")!), "la lancer soi-même reste permis")
    }

    func testTidyingNeverStacksNorBreaksACalmDay() {
        let a = PlannedSession(id: "a", date: "2030-01-08", type: .circuit, title: "Circuit")
        let b = PlannedSession(id: "b", date: "2030-01-09", type: .circuit, title: "Circuit")
        func fits(_ day: String) -> Bool { DayOffPlanner.fits(b, on: StrictDate.date(day)!, calmDays: [4], in: [a, b]) }
        XCTAssertFalse(fits("2030-01-08"), "déjà une grosse séance")
        XCTAssertFalse(fits("2030-01-10"), "jour calme")
        XCTAssertTrue(fits("2030-01-11"))
    }

    /// Le jour libéré est calme : le circuit n'y va pas, même allégé.
    func testAFreedCalmDayTakesNoCircuit() {
        let long = PlannedSession(id: "l", date: "2030-01-10", type: .run, title: "Sortie longue")
        let circuit = PlannedSession(id: "c", date: "2030-01-10", type: .circuit, title: "Circuit")
        let off = DayOffPlanner(trainingDays: [4, 7], calmDays: [7], isDone: { $0 == "l" })
        let c = off.makingRoom(for: "l", on: "2030-01-10", freed: "2030-01-13", in: [long, circuit], now: StrictDate.date("2030-01-10")!)
            .first { $0.id == "c" }
        XCTAssertNotEqual(c?.date, "2030-01-13")
    }

    /// Le cours passe du jeudi au vendredi pendant que lundi vient d'être mis au calme.
    func testChoicesSurviveAClassMove() {
        let a = athlete("Omar")
        var old = a.settings
        let day = old.classDays.first!
        old.trainingDays.remove(day)
        var d = days(old, a.profile)
        d.set(.calm, on: 7)
        var fresh = old
        fresh.modules = old.modules.map { m in var m = m; if m.module == .martialCross { m.classDay = 5 }; return m }
        let s = d.applied(to: fresh, after: old)
        XCTAssertEqual(s.calmDays, [7])
        XCTAssertEqual(s.classDays, [5])
        XCTAssertFalse(s.effectiveTrainingDays.contains(day))
    }

    func testOldSettingsReadWithoutTheseFields() throws {
        var s = athlete("Lea").settings
        let data = try JSONEncoder().encode(s)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["calmDays"] = nil
        json["stairDays"] = nil
        XCTAssertEqual(try JSONDecoder().decode(PlanSettings.self, from: JSONSerialization.data(withJSONObject: json)), s)
        s.calmDays = [1]
        s.stairDays = [2, 6]
        XCTAssertEqual(try JSONDecoder().decode(PlanSettings.self, from: JSONEncoder().encode(s)), s)
    }

    /// Appliqué en cours de plan : les séances qui restent suivent, le passé ne bouge pas.
    func testAppliedInTheMiddleOfThePlan() throws {
        let a = athlete("Victor")
        let plan = try generate(a).plan
        let planner = PlanChangePlanner(settings: a.settings, profile: a.profile)
        var new = a.settings
        new.calmDays = [4]
        let today = Calendar.current.date(byAdding: .day, value: 21, to: FictionalAthlete.today)!, key = Day.key(today)
        let after = try planner.change(to: new, plan: plan, today: today).plan
        XCTAssertEqual(after.sessions.filter { $0.date < key }, plan.sessions.filter { $0.date < key })
        XCTAssertFalse(after.sessions.contains { $0.date >= key && $0.needsPerformDay && TrainingDays.isoWeekday($0.dayStart!) == 4 })
        XCTAssertTrue(after.sessions.contains { $0.date >= key && $0.needsPerformDay })
    }

    @MainActor func testTheWizardKeepsCalmDays() {
        var s = athlete("Lea").settings
        s.calmDays = [1, 7]
        s.stairDays = [2]
        let again = PlanDraft(today: FictionalAthlete.today, previous: s, profile: athlete("Lea").profile).settings(today: FictionalAthlete.today)
        XCTAssertEqual(again.calmDays, [1, 7])
        XCTAssertEqual(again.stairDays, [2])
    }
}
