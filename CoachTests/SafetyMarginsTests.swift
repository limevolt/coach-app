// SafetyMarginsTests.swift — réglage « Garde-fous » et test 3 km en retard (#168). Données fictives.

import XCTest
@testable import Coach

final class SafetyMarginsTests: XCTestCase {
    private let startDay = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!
    private let midPlan = Calendar.current.date(from: DateComponents(year: 2030, month: 2, day: 6, hour: 12))!

    private func settings(light: Bool = false, intensity: PlanIntensity = .firm) -> PlanSettings {
        var s = PlanSettings(id: "demo", name: "Plan de démo", objective: .event(name: "Course fictive", date: "2030-06-16"),
                             modules: [ModuleChoice(module: .run)], principal: .run, trainingDays: [1, 2, 4, 6, 7],
                             sessionMinutes: 60, gymDays: [], startLevel: .health, intensity: intensity, startDate: "2030-01-07")
        s.startingPoint = StartingPoint(runMinutesPerWeek: 200, sessionsPerWeek: 5, longestRunMinutes: 60)
        s.lightGuardsFrom = light ? s.startDate : nil
        return s
    }

    private func plan(_ s: PlanSettings) throws -> TrainingPlan {
        try PlanGenerator(settings: s, profile: AthleteProfile(), start: s.startingPoint ?? .unknown).generate(today: startDay).plan
    }

    private func hard(_ p: TrainingPlan, before day: String) -> Double {
        p.sessions.filter { $0.date < day }.reduce(0) { $0 + IntervalPlanner.hardMinutes(of: $1) }
    }

    func testActivesParDefautEtGardesDansLesReglages() throws {
        XCTAssertEqual(settings().margins, .normal)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(settings(light: true))) as? [String: Any])
        XCTAssertTrue(try JSONDecoder().decode(PlanSettings.self, from: JSONSerialization.data(withJSONObject: json)).lightGuards)
        json["lightGuardsFrom"] = nil
        XCTAssertFalse(try JSONDecoder().decode(PlanSettings.self, from: JSONSerialization.data(withJSONObject: json)).lightGuards,
                       "anciens réglages : garde-fous activés")
    }

    func testAllegesDonnentPlusDEffortDurSansDepasserLaPartPrevue() throws {
        let normal = try plan(settings()), light = try plan(settings(light: true))
        XCTAssertGreaterThan(hard(light, before: "2030-04-01"), hard(normal, before: "2030-04-01"))
        for monday in stride(from: 0, to: 84, by: 7) {
            let from = PlanCalendar.string(PlanCalendar.calendar.date(byAdding: .day, value: monday, to: startDay)!)
            let to = PlanCalendar.string(PlanCalendar.calendar.date(byAdding: .day, value: monday + 7, to: startDay)!)
            let week = light.sessions.filter { $0.date >= from && $0.date < to && $0.type == .run }
            let run = week.reduce(0) { $0 + LoadPlanner.minutes(of: $1) }
            XCTAssertLessThanOrEqual(week.reduce(0) { $0 + HardDose.minutes($1) }, run * SafetyMargins.light.hardShare + 3, "semaine du \(from)")
        }
    }

    func testDoseEtSortieLongue() {
        XCTAssertEqual(HardDose.budget(run: 400, recent: nil, intensity: .firm), 30)
        XCTAssertEqual(HardDose.budget(run: 400, recent: nil, intensity: .firm, margins: .light), 40)
        XCTAssertEqual(HardDose.budget(run: 100, recent: 60, intensity: .firm, margins: .light), 30)
        let start = StartingPoint(runMinutesPerWeek: 150, longestRunMinutes: 60)
        XCTAssertEqual(start.firstLongRunCap(), 65)
        XCTAssertEqual(start.firstLongRunCap(.light), 70)
    }

    func testChangerLeReglageRefaitLePlanEtSeRemet() throws {
        let s = settings(), current = try plan(s)
        let planner = PlanChangePlanner(settings: s, profile: AthleteProfile(), start: s.startingPoint ?? .unknown)
        let result = try planner.change(lightGuards: true, plan: current, today: midPlan)
        XCTAssertEqual(result.settings.lightGuardsFrom, "2030-02-04", "dès cette semaine, pas avant")
        XCTAssertEqual(result.settings.margins(forWeek: startDay), .normal)
        XCTAssertEqual(result.plan.sessions.filter { $0.date < "2030-02-06" }, current.sessions.filter { $0.date < "2030-02-06" })
    }

    // MARK: Le test 3 km

    func testPasDeTestAuRetourDUnArret() {
        let now = PlanDate.date("2030-03-04")!
        func days(_ ago: [Int]) -> [Date] { ago.map { Calendar.current.date(byAdding: .day, value: -$0, to: now)! } }
        func back(_ ago: [Int]) -> Bool { RunTest.isComingBack(runDays: days(ago), now: now) }
        XCTAssertFalse(back([]), "jamais couru : la règle habituelle")
        XCTAssertFalse(back([2, 5, 9, 12, 20, 35, 40]), "court régulièrement")
        XCTAssertTrue(back([40, 45, 50]), "arrêt en cours")
        XCTAssertTrue(back([2, 45, 50]), "une seule course depuis l'arrêt")
        XCTAssertFalse(back([2, 5, 8, 45, 50]), "la course a repris")
    }

    func testTestAttenduDepuisTropLongtemps() {
        let day = PlanDate.date("2030-02-11")!
        XCTAssertTrue(RunTest.isOverdue(lastTest: nil, planStart: PlanDate.date("2030-01-07"), on: day))
        XCTAssertFalse(RunTest.isOverdue(lastTest: nil, planStart: PlanDate.date("2030-01-14"), on: day))
        XCTAssertFalse(RunTest.isOverdue(lastTest: PlanDate.date("2030-01-21"), planStart: PlanDate.date("2030-01-07"), on: day))
        XCTAssertFalse(RunTest.isOverdue(lastTest: nil, planStart: nil, on: day))
    }
}
