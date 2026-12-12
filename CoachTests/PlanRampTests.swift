// PlanRampTests.swift — monter en charge sans à-coup après un changement de réglages (#196).
// Sportifs et plans fictifs uniquement.

import XCTest
@testable import Coach

@MainActor
final class PlanRampTests: XCTestCase {
    private let startDay = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!
    /// Mercredi 6 février 2030, 5e semaine.
    private let midPlan = Calendar.current.date(from: DateComponents(year: 2030, month: 2, day: 6, hour: 12))!

    private var profile: AthleteProfile {
        var p = AthleteProfile()
        p.gymEquipment = Equipment.fullGym
        return p
    }

    private func settings(minutes: Int = 45, long: Int? = 60, modules: [ModuleChoice]? = nil) -> PlanSettings {
        var s = PlanSettings(id: "demo", name: "Plan de démo", objective: .event(name: "Course fictive", date: "2030-06-16"),
                             modules: modules ?? [ModuleChoice(module: .run), ModuleChoice(module: .martialCross)],
                             principal: .run, trainingDays: [1, 2, 4, 6, 7], sessionMinutes: minutes, gymDays: [2, 4],
                             startLevel: .health, intensity: .moderate, startDate: "2030-01-07")
        s.longRunMinutes = long
        s.startingPoint = StartingPoint(runMinutesPerWeek: 200, sessionsPerWeek: 5)
        return s
    }

    private func planner(_ s: PlanSettings) -> PlanChangePlanner {
        PlanChangePlanner(settings: s, profile: profile, start: s.startingPoint ?? .unknown)
    }

    private func generate(_ s: PlanSettings) throws -> GeneratedPlan {
        try PlanGenerator(settings: s, profile: profile, start: s.startingPoint ?? .unknown).generate(today: startDay)
    }

    /// Minutes de course et plus longue course par lundi.
    private func runWeeks(_ plan: TrainingPlan) -> [String: (total: Int, longest: Int)] {
        var out: [String: (total: Int, longest: Int)] = [:]
        for s in plan.sessions where s.type == .run {
            guard let m = s.plannedMinutes, let d = s.dayStart else { continue }
            let w = PlanCalendar.string(PlanCalendar.monday(of: d))
            let cur = out[w] ?? (0, 0)
            out[w] = (cur.total + m, max(cur.longest, m))
        }
        return out
    }

    func testSessionMinutesRampValues() {
        let r = PlanRamp(monday: "2030-02-04", sessionMinutesBefore: 45)
        XCTAssertEqual(r.sessionMinutes(week: 0, target: 90), 55, "45 + 10 min")
        XCTAssertEqual(r.sessionMinutes(week: 1, target: 90), 65)
        XCTAssertEqual(r.sessionMinutes(week: 0, target: 30), 30, "une baisse vaut tout de suite")
        XCTAssertEqual(r.weeksToReach(90), 5)
        XCTAssertEqual(PlanRamp.resumeFactor(pauseWeeks: 1), 1)
        XCTAssertEqual(PlanRamp.resumeFactor(pauseWeeks: 3), 0.85)
        XCTAssertEqual(PlanRamp.resumeFactor(pauseWeeks: 6), 0.70)
    }

    // A : à la création aussi, une semaine allégée reste sous 0,65 × la dernière semaine de progression.
    func testDeloadWeeksStayBelowLastBuild() throws {
        let generated = try generate(settings(minutes: 60, long: 90))
        var lastBuild: Int?
        for w in generated.weeks {
            if w.week.isDeload, let last = lastBuild {
                XCTAssertLessThanOrEqual(Double(w.runMinutes), Double(last) * PlanCalendar.deloadFactor + 10,
                                         "semaine \(w.week.index + 1)")
            } else if w.week.phase != .taper && w.week.phase != .maintenance && !w.isPartial {
                lastBuild = w.runMinutes
            }
        }
    }

    // B + sortie longue : 45 → 90 min et longue 60 → 150 min en milieu de plan, sans saut.
    func testLongerSessionsRampUp() throws {
        let s = settings()
        let old = try generate(s).plan
        let p = planner(s)
        var new = p.settingsWith(sessionMinutes: 90, longRunMinutes: 150)
        new.gymDays = s.gymDays
        let result = try p.change(to: new, plan: old, today: midPlan)
        let before = runWeeks(old)
        let after = runWeeks(result.plan)
        let prevLongest = [before["2030-01-28"]?.longest ?? 0, before["2030-02-04"]?.longest ?? 0].max()!
        let nextWeek = try XCTUnwrap(after["2030-02-11"])
        XCTAssertLessThanOrEqual(nextWeek.longest, max(prevLongest + 5, Int(Double(prevLongest) * 1.1) + 5),
                                 "sortie longue +10 % ou +5 min au plus")
        let prevTotal = [before["2030-01-28"]?.total ?? 0, before["2030-02-04"]?.total ?? 0].max()!
        XCTAssertLessThanOrEqual(Double(nextWeek.total), Double(prevTotal) * 1.1 + 5, "volume : +10 % au plus")
        // Martial cross de la semaine suivante : pas encore 90 min.
        let isNextWeek: (PlannedSession) -> Bool = { $0.date >= "2030-02-11" && $0.date < "2030-02-18" && $0.type == .circuit }
        let circuit = try XCTUnwrap(result.plan.sessions.first(where: isNextWeek))
        let old = try XCTUnwrap(generated.plan.sessions.first(where: isNextWeek))
        let m = try XCTUnwrap(circuit.plannedMinutes), o = try XCTUnwrap(old.plannedMinutes)
        XCTAssertLessThanOrEqual(m, o + 10, "un seul palier (+10 min) par rapport aux 45 min")
        XCTAssertEqual(result.settings.ramp?.sessionMinutes(on: "2030-02-11", target: 90), 55)
    }

    // C : course ajoutée en cours de plan : pas de départ au niveau Santé d'avant le plan.
    func testAddedRunStartsBelowOldHealthLevel() throws {
        var s = settings(modules: [ModuleChoice(module: .martialCross)])
        s.principal = .martialCross
        let old = try generate(s).plan
        let p = planner(s)
        let new = p.settingsWith(modules: [ModuleChoice(module: .run), ModuleChoice(module: .martialCross)])
        let ramp = p.ramp(from: old, newSettings: new, today: midPlan)
        XCTAssertTrue(ramp.runResumes)
        XCTAssertEqual(ramp.runMinutesBefore, Int(200 * 0.85), "4 semaines depuis le début du plan : 85 %")
    }

    // B : deux changements de suite (durée lundi, puis jours le lendemain) : on repart du palier en cours.
    func testSecondChangeKeepsTheRamp() throws {
        let s = settings()
        let generated = try generate(s)
        let monday = Calendar.current.date(from: DateComponents(year: 2030, month: 2, day: 4, hour: 7))!
        let tuesday = Calendar.current.date(from: DateComponents(year: 2030, month: 2, day: 5, hour: 12))!
        let first = try planner(s).change(to: planner(s).settingsWith(sessionMinutes: 90, longRunMinutes: 90),
                                          plan: generated.plan, today: monday)
        XCTAssertEqual(first.settings.ramp?.sessionMinutes(on: "2030-02-04", target: 90), 55, "lundi : semaine complète")
        let p2 = planner(first.settings)
        let second = try p2.change(days: [1, 2, 4, 6], plan: first.plan, today: tuesday)
        let ramp = try XCTUnwrap(second.settings.ramp)
        XCTAssertEqual(ramp.sessionMinutesBefore, 55, "le palier en cours, pas les 90 min visées")
        XCTAssertEqual(ramp.sessionMinutes(on: "2030-02-04", target: 90), 55)
        XCTAssertEqual(ramp.sessionMinutes(on: "2030-02-11", target: 90), 65, "un palier par semaine")
    }

    // B et C : « Recalculer » garde la montée enregistrée.
    func testRecalculateKeepsTheRamp() throws {
        let s = settings()
        let generated = try generate(s)
        let changed = try planner(s).change(to: planner(s).settingsWith(sessionMinutes: 90, longRunMinutes: 90),
                                            plan: generated.plan, today: midPlan)
        let recalc = try planner(changed.settings).recalculateAll(plan: changed.plan, today: midPlan)
        XCTAssertEqual(recalc.settings.ramp, changed.settings.ramp)
        let firstStep = recalc.plan.sessions.filter { $0.date >= "2030-02-11" && $0.date < "2030-02-18" && $0.type == .circuit }
        let before = changed.plan.sessions.filter { $0.date >= "2030-02-11" && $0.date < "2030-02-18" && $0.type == .circuit }
        XCTAssertEqual(firstStep.compactMap(\.plannedMinutes), before.compactMap(\.plannedMinutes),
                       "pas de saut à 90 min après Recalculer")
    }
}
