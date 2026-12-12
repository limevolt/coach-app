// PlanEdit.swift — page « Modifier le plan » (#46, maquette « Coach — modifier le plan (#46) », validée le
// 12/12/2026). Disciplines, matériel, durée des séances et jours de salle se changent comme les jours et
// l'intensité : dès aujourd'hui pour les séances qui restent, le passé et les séances faites ne bougent pas.

import Foundation

extension PlanChangePlanner {
    /// Ce qui empêche ces réglages (aucune discipline, martial cross sans salle…), vide si tout va bien.
    /// Vérifié à la date de début du plan, comme à sa création (sinon l'épreuve paraîtrait trop proche).
    func issues(for newSettings: PlanSettings, profile newProfile: AthleteProfile? = nil) -> [PlanSettingsIssue] {
        let day = StrictDate.date(settings.startDate) ?? .now
        return newSettings.validationIssues(profile: newProfile ?? profile, today: day)
    }

    /// Nouveaux réglages (et matériel), dès aujourd'hui.
    func change(to newSettings: PlanSettings, profile newProfile: AthleteProfile? = nil, plan: TrainingPlan,
                done: Set<String> = [], today: Date = .now) throws -> PlanChangeResult {
        guard matches(plan) else { throw PlanChangeError.notCoachPlan }
        guard effectWeek(today: today) != nil else { throw PlanChangeError.notAllowed(.planOver) }
        if let issue = issues(for: newSettings, profile: newProfile).first { throw PlanChangeError.invalidSettings([issue]) }
        var planner = self
        if let newProfile { planner.profile = newProfile }
        var result = try planner.recalculate(with: newSettings, plan: plan, done: done, today: today)
        result.profile = newProfile
        return result
    }

    /// Disciplines choisies. Plus de « discipline principale » à choisir (décision du 12/12/2026) : l'ancienne reste
    /// si elle est encore cochée, sinon la première (course, renfo, martial cross).
    func settingsWith(modules: [ModuleChoice]) -> PlanSettings {
        var s = settings
        s.modules = CoachModuleID.allCases.compactMap { id in modules.first { $0.module == id } }
        if !s.modules.contains(where: { $0.module == s.principal }), let first = s.modules.first {
            s.principal = first.module
        }
        if s.choice(for: .run) == nil { s.longRunMinutes = nil }
        return s
    }

    func settingsWith(gymDays: Set<Int>) -> PlanSettings {
        var s = settings
        s.gymDays = gymDays.intersection(s.effectiveTrainingDays)
        return s
    }

    func settingsWith(sessionMinutes: Int, longRunMinutes: Int?) -> PlanSettings {
        var s = settings
        s.sessionMinutes = sessionMinutes
        s.longRunMinutes = s.choice(for: .run) == nil ? nil : longRunMinutes.map { max($0, sessionMinutes) }
        return s
    }

    /// Séances par semaine et par discipline avec ces réglages (« course 3, renfo 1… »).
    func sessionsPerModule(_ s: PlanSettings) -> [(module: CoachModuleID, count: Int)] {
        let counts = WeekComposer.counts(settings: s, dayCount: WeekComposer.usableDays(s).count)
        return CoachModuleID.allCases.compactMap { id in counts[id].flatMap { $0 > 0 ? (id, $0) : nil } }
    }

    /// Le plan a-t-il besoin de jours à la salle (renfo en salle, martial cross au sac) ?
    var needsGymDays: Bool {
        settings.choice(for: .strength)?.variants.contains(.gym) == true || settings.choice(for: .martialCross)?.hasSolo == true
    }
}
