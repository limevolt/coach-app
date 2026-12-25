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
        try checkProfile()
        if let issue = issues(for: newSettings, profile: newProfile).first { throw PlanChangeError.invalidSettings([issue]) }
        var planner = self
        if let newProfile {
            planner.profile = newProfile
            planner.sparedZonesBefore = profile.sparedZones
        }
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

    /// Le premier palier de durée attend-il lundi prochain ? Oui si un jour d'entraînement (cours compris)
    /// est déjà passé cette semaine, ou si la montée en cours a déjà monté d'un palier cette semaine.
    func firstStepDeferred(newSettings: PlanSettings, plan: TrainingPlan?, today: Date) -> Bool {
        let thisMonday = PlanCalendar.string(PlanCalendar.monday(of: today))
        // Une séance de l'ancien plan déjà passée cette semaine (un jour retiré depuis, par exemple) l'entame aussi.
        let todayKey = PlanCalendar.string(today)
        if plan?.sessions.contains(where: { $0.date >= thisMonday && $0.date < todayKey }) == true { return true }
        if let r = settings.ramp, let k = r.step(on: thisMonday), k >= 0 {
            let target = settings.sessionMinutes
            let previous = k == 0 ? min(target, r.sessionMinutesBefore) : r.sessionMinutes(week: k - 1, target: target)
            if r.sessionMinutes(week: k, target: target) > previous { return true }
        }
        return (newSettings.effectiveTrainingDays.min() ?? 1) < TrainingDays.isoWeekday(today)
    }

    /// Montée progressive (#196) : d'où repartir, d'après l'ancien plan (semaine en cours et 8 précédentes).
    func ramp(from plan: TrainingPlan, newSettings: PlanSettings, today: Date) -> PlanRamp {
        let cal = PlanCalendar.calendar
        let monday = PlanCalendar.monday(of: today)
        let weeks: [String] = (0...8).compactMap { cal.date(byAdding: .day, value: -7 * $0, to: monday) }.map(PlanCalendar.string)
        guard let nextMonday = cal.date(byAdding: .day, value: 7, to: monday) else {
            return PlanRamp(monday: weeks[0], sessionMinutesBefore: settings.sessionMinutes)
        }
        // Durée vraiment prévue cette semaine : celle du palier en cours si une montée était déjà en route.
        let before = settings.ramp?.sessionMinutes(on: weeks[0], target: settings.sessionMinutes) ?? settings.sessionMinutes
        let fullWeek = !firstStepDeferred(newSettings: newSettings, plan: plan, today: today)
        let todayKey = PlanCalendar.string(today)
        let nextKey = PlanCalendar.string(nextMonday)
        var runByWeek: [String: Int] = [:]
        var longestByWeek: [String: Int] = [:]
        var typesByWeek: [String: Set<SessionType>] = [:]
        for s in plan.sessions where s.date < nextKey {
            guard let day = s.dayStart else { continue }
            let w = PlanCalendar.string(PlanCalendar.monday(of: day))
            // D : seules les séances déjà passées comptent (une séance de mise en route à venir ne suffit pas).
            if s.date < todayKey { typesByWeek[w, default: []].insert(s.type) }
            if s.type == .run, var m = s.plannedMinutes {
                // Zone à ménager : la durée prévue est déjà 20 % plus courte ; on repart de celle d'avant cette baisse
                // (sinon chaque changement du plan la ferait reculer encore, #177).
                let role = Self.slot(s)
                let kind: SessionKind? = role == .longRun ? .longRunEasy : (role == .easyRun ? .easyRun : nil)
                if let kind, !kind.stressedZones.isDisjoint(with: sparedZonesBefore ?? profile.sparedZones) {
                    m = Int((Double(m) / 0.8 / 5).rounded(.up)) * 5
                }
                runByWeek[w, default: 0] += m
                longestByWeek[w] = max(longestByWeek[w] ?? 0, m)
            }
        }
        var ramp = PlanRamp(monday: weeks[0], firstStepMonday: fullWeek ? nil : nextKey, sessionMinutesBefore: before)
        if newSettings.choice(for: .run) != nil {
            // Semaines avec de la course dans tout le plan gardé, de la plus récente à la plus ancienne,
            // avec leur écart en semaines (0 = semaine en cours) : une longue pause repart de la dernière course.
            let runWeeks: [(offset: Int, element: String)] = runByWeek.filter { $0.value > 0 }.keys.sorted(by: >).compactMap { key in
                guard let d = StrictDate.date(key) else { return nil }
                return ((cal.dateComponents([.day], from: d, to: monday).day ?? 0) / 7, key)
            }
            if let last = runWeeks.first {
                // Pause = semaines sans course jusqu'à aujourd'hui. On repart du plus haut des 2 dernières semaines
                // avec de la course (une semaine allégée ne fait pas baisser tout le reste).
                let factor = PlanRamp.resumeFactor(pauseWeeks: last.offset)
                let base = runWeeks.prefix(2).compactMap { runByWeek[$0.element] }.max() ?? 0
                ramp.runMinutesBefore = Int(Double(base) * factor)
                ramp.longBefore = runWeeks.prefix(4).compactMap { longestByWeek[$0.element] }.max()
                    .map { Int(Double($0) * factor) }
                ramp.runResumes = (runByWeek[weeks[0]] ?? 0) == 0
            } else {
                // Course ajoutée : le niveau Santé date de la création du plan. On le traite comme une reprise
                // après une pause depuis ce jour-là (C) ; sans niveau Santé, départ prudent comme à la création.
                let since = StrictDate.date(settings.startDate).map {
                    max(0, cal.dateComponents([.day], from: PlanCalendar.monday(of: $0), to: monday).day ?? 0) / 7
                } ?? 0
                let known = start.plausibleRunMinutes.map { $0 * PlanRamp.resumeFactor(pauseWeeks: since) }
                let prudent = min(PlanGenerator.unknownStartMinutes, Double(newSettings.sessionMinutes * 2))
                ramp.runMinutesBefore = Int(known ?? prudent)
                ramp.longBefore = newSettings.sessionMinutes
                ramp.runResumes = true
            }
        }
        // D : disciplines absentes des 4 dernières semaines.
        let recent = weeks.prefix(4).reduce(into: Set<SessionType>()) { $0.formUnion(typesByWeek[$1] ?? []) }
        ramp.newModules = Set(newSettings.activeModules.filter { !recent.contains($0.sessionType) })
        return ramp
    }
}
