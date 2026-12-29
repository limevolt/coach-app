// DemoCoach.swift — plan d'exemple créé par le coach, pour les captures (`-coachPlan`, Debug seulement).
// Personnage fictif : commencé il y a quatre semaines, une course dans 52 jours, une séance sautée.

import Foundation

enum DemoCoach {
    #if DEBUG
    static let isOn = ProcessInfo.processInfo.arguments.contains("-coachPlan")
    #else
    static let isOn = false
    #endif

    /// `-raceTarget` : parcours plat et temps visé, pour le point de forme (#168, C).
    private static let targetsTime = ProcessInfo.processInfo.arguments.contains("-raceTarget")

    static let settings: PlanSettings? = {
        guard isOn else { return nil }
        let cal = PlanCalendar.calendar, today = cal.startOfDay(for: .now)
        guard let start = cal.date(byAdding: .day, value: -28, to: PlanWeeks.start(of: today, calendar: cal)),
              let race = cal.date(byAdding: .day, value: 52, to: today) else { return nil }
        return PlanSettings(id: "demo-coach", name: "10 km",
                            objective: .event(name: "10 km", date: PlanCalendar.string(race)),
                            goal: targetsTime ? GoalProfile(distance: .k10, terrain: .flat, ambition: .targetTime, targetSeconds: 2700)
                                : GoalProfile(distance: .k10, terrain: .hilly),
                            modules: [ModuleChoice(module: .run), ModuleChoice(module: .strength)], principal: .run,
                            trainingDays: [1, 2, 4, 6, 7], sessionMinutes: 45, gymDays: [], startLevel: .test,
                            startDate: PlanCalendar.string(start))
    }()

    static let plan: TrainingPlan? = {
        guard let settings, let day = PlanDate.date(settings.startDate) else { return nil }
        return try? PlanGenerator(settings: settings, profile: AthleteProfile(), memory: CoachMemory(), start: .unknown)
            .generate(today: day).plan
    }()

    /// Tout est fait jusqu'à hier, sauf une séance de la deuxième semaine.
    static var doneIds: [String] {
        let past = (plan?.sessions ?? []).filter { $0.date < Day.key(.now) }.sorted { $0.date < $1.date }.map(\.id)
        return past.enumerated().filter { $0.offset != 7 }.map(\.element)
    }
}
