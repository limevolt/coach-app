// RaceFocus.swift — le « bloc course » (#293) : quelques semaines, avant l'affûtage, où une séance de renfo ou de martial
// cross laisse sa place à une course. Le coach le propose une fois ; rien ne change sans un oui.
//
// - 4 à 6 semaines, à partir de lundi prochain, finies avant l'affûtage : au-delà de 6, il attend ; en dessous de 4, trop tard.
// - Une séance par semaine. Il reste toujours une séance de renfo : une par semaine suffit à garder sa force quand la charge
//   reste lourde (Rønnestad 2010, Bickel 2011). Le martial cross ne se propose qu'en second choix. Jamais un cours collectif.
// - La course ajoutée est un footing jusqu'à la première semaine de progression. Hausse du volume, effort dur et plus longue sortie gardent leurs limites.
// - Après le bloc, la répartition habituelle revient toute seule.

import Foundation

struct RaceFocus: Codable, Hashable {
    /// Premier lundi (« AAAA-MM-JJ »).
    var from: String
    var weeks: Int
    /// La discipline qui laisse une séance par semaine.
    var gives: CoachModuleID

    static let lengths = 4...6
    static let maxRuns = 5

    /// Aucune zone sollicitée par la course n'est à ménager.
    static func legsAreFine(_ profile: AthleteProfile) -> Bool {
        profile.sparedZones.isDisjoint(with: SessionKind.easyRun.stressedZones.union(SessionKind.longRunEasy.stressedZones))
    }

    /// La semaine la plus fournie de la période tient-elle `runs` courses, sans les rendre trop courtes ?
    static func fits(runs: Int, in plan: TrainingPlan, from: String, to end: String, intensity: PlanIntensity = .moderate) -> Bool {
        let sessions = plan.sessions.filter { $0.type == .run && $0.date >= from && $0.date < end }
        let byWeek = Dictionary(grouping: sessions) { $0.dayStart.map { PlanCalendar.string(PlanCalendar.monday(of: $0)) } ?? "" }
        let best = byWeek.values.map { $0.reduce(0) { $0 + SessionDuration.baseMinutes($1) } }.max() ?? 0
        return best >= intensity.minVolumePerRun * Double(runs)
    }

    /// Rang de la semaine du lundi `monday` dans le bloc ; nil : en dehors.
    func index(of monday: Date) -> Int? {
        guard let first = StrictDate.date(from) else { return nil }
        let days = PlanCalendar.calendar.dateComponents([.day], from: first, to: monday).day ?? -1
        return days >= 0 && days < weeks * 7 ? days / 7 : nil
    }

    /// Dernier jour du bloc, un dimanche.
    var lastDay: Date? {
        StrictDate.date(from).flatMap { PlanCalendar.calendar.date(byAdding: .day, value: weeks * 7 - 1, to: $0) }
    }

    /// Semaines qui restent, celle de `today` comprise ; 0 : fini.
    func weeksLeft(today: Date) -> Int {
        guard let first = StrictDate.date(from) else { return 0 }
        let monday = max(first, PlanCalendar.monday(of: today))
        return index(of: monday).map { weeks - $0 } ?? 0
    }
}

extension WeekComposer {
    /// La discipline peut-elle laisser une séance à la course ?
    static func canGive(_ module: CoachModuleID, settings: PlanSettings, counts: [CoachModuleID: Int]) -> Bool {
        guard let runs = counts[.run], runs > 0, runs < RaceFocus.maxRuns, let n = counts[module] else { return false }
        switch module {
        case .run: return false
        case .strength: return n >= 2
        case .martialCross: return n >= 1 && settings.choice(for: .martialCross)?.hasClass == false
        }
    }

    /// Rang de la semaine dans le bloc, s'il s'applique vraiment : la discipline peut encore laisser une séance, aucune zone
    /// des jambes n'est ménagée, et ce n'est pas l'affûtage (les réglages ont pu changer depuis le oui).
    static func focusIndex(settings: PlanSettings, profile: AthleteProfile, week: PlanWeek) -> Int? {
        guard let focus = settings.raceFocus, !week.tapers, RaceFocus.legsAreFine(profile),
              canGive(focus.gives, settings: settings, counts: counts(settings: settings, dayCount: usableDays(settings).count)) else { return nil }
        return focus.index(of: week.monday)
    }

    /// Répartition d'une semaine, bloc course compris.
    static func counts(settings: PlanSettings, profile: AthleteProfile, dayCount: Int, week: PlanWeek) -> [CoachModuleID: Int] {
        var counts = counts(settings: settings, dayCount: dayCount)
        guard let focus = settings.raceFocus, focusIndex(settings: settings, profile: profile, week: week) != nil else { return counts }
        counts[focus.gives, default: 0] -= 1
        counts[.run, default: 0] += 1
        return counts
    }
}

/// Ce que le coach peut proposer.
struct RaceFocusOffer: Equatable {
    struct Line: Equatable {
        var module: CoachModuleID
        var before: Int
        var after: Int
    }

    var from: String
    var weeks: Int
    /// Disciplines qui peuvent laisser une séance : le renfo d'abord.
    var choices: [CoachModuleID]
    var counts: [CoachModuleID: Int]
    var eventDate: Date
    /// « ton 10 km »
    var goal = "ton objectif"

    func weeksToEvent(today: Date) -> Int {
        let days = PlanCalendar.calendar.dateComponents([.day], from: PlanCalendar.calendar.startOfDay(for: today), to: eventDate).day ?? 0
        return Int((Double(days) / 7).rounded())
    }

    func focus(_ gives: CoachModuleID) -> RaceFocus { RaceFocus(from: from, weeks: weeks, gives: gives) }

    /// Avant → après, par semaine.
    func lines(_ gives: CoachModuleID) -> [Line] {
        let run = counts[.run] ?? 0, given = counts[gives] ?? 0
        return [Line(module: .run, before: run, after: run + 1), Line(module: gives, before: given, after: given - 1)]
    }
}

#if DEBUG
extension DemoMode {
    /// Captures : proposition fictive à partir de lundi prochain, puis le bloc accepté.
    static func demoFocus(now: Date, accepted: RaceFocus?) -> (RaceFocusOffer?, RaceFocus?, Int) {
        let cal = PlanCalendar.calendar
        guard let monday = cal.date(byAdding: .day, value: 7, to: PlanCalendar.monday(of: now)),
              let event = cal.date(byAdding: .day, value: 48, to: monday) else { return (nil, nil, 0) }
        let offer = RaceFocusOffer(from: PlanCalendar.string(monday), weeks: 5, choices: [.strength, .martialCross],
                                   counts: [.run: 2, .strength: 2, .martialCross: 1], eventDate: event, goal: "ton 10 km")
        return accepted == nil ? (offer, nil, 0) : (nil, accepted, 3)
    }
}
#endif

extension PlanChangePlanner {
    /// Le bloc qu'on peut commencer lundi prochain ; nil : trop tôt, trop tard, rien à échanger, ou trop peu de volume pour
    /// une course de plus. Le renfo d'abord : sur les sportifs fictifs, échanger seulement le martial cross ne fait pas
    /// gagner à coup sûr, il n'est donc proposé qu'en second choix.
    func raceFocusOffer(today: Date, plan: TrainingPlan) -> RaceFocusOffer? {
        guard settings.raceFocus == nil, let event = settings.objective.eventDate,
              RaceFocus.legsAreFine(profile),
              let start = StrictDate.date(settings.startDate), start <= today else { return nil }
        let from = recalcStart(today: today)
        let weeks = calendarWeeks.dropLast().filter { $0.monday >= from && !$0.tapers }.count
        guard RaceFocus.lengths.contains(weeks) else { return nil }
        let counts = WeekComposer.counts(settings: settings, dayCount: WeekComposer.usableDays(settings).count)
        let choices = [CoachModuleID.strength, .martialCross].filter { WeekComposer.canGive($0, settings: settings, counts: counts) }
        guard choices.first == .strength, let end = PlanCalendar.calendar.date(byAdding: .day, value: weeks * 7, to: from),
              RaceFocus.fits(runs: (counts[.run] ?? 0) + 1, in: plan, from: PlanCalendar.string(from), to: PlanCalendar.string(end),
                             intensity: settings.intensity(forWeek: from)) else { return nil }
        return RaceFocusOffer(from: PlanCalendar.string(from), weeks: weeks, choices: choices, counts: counts, eventDate: event,
                              goal: RaceTalk.goalName(settings))
    }

    /// Le bloc commence lundi : la semaine en cours ne bouge pas.
    func start(_ focus: RaceFocus, plan: TrainingPlan, done: Set<String> = [], today: Date = .now) throws -> PlanChangeResult {
        guard let offer = raceFocusOffer(today: today, plan: plan), offer.choices.contains(focus.gives), offer.focus(focus.gives) == focus else {
            throw PlanChangeError.notAllowed(.endOfPlan)
        }
        var next = self
        next.settings.raceFocus = focus
        return try next.recalculateAll(plan: plan, done: done, today: today)
    }

    /// Le bloc s'arrête dimanche. Les semaines déjà vécues restent dans le bloc : la suite repart de ce qui a été fait.
    func stopRaceFocus(plan: TrainingPlan, done: Set<String> = [], today: Date = .now) throws -> PlanChangeResult {
        guard var focus = settings.raceFocus, focus.weeksLeft(today: today) > 0 else { throw PlanChangeError.notAllowed(.planOver) }
        focus.weeks = focus.index(of: PlanCalendar.monday(of: today)).map { $0 + 1 } ?? 0
        var next = self
        next.settings.raceFocus = focus
        return try next.recalculateAll(plan: plan, done: done, today: today)
    }
}
