// MonthOverview.swift — calcul du calendrier (#195) : un mois en semaines entières, et le total des
// séances faites depuis le début du plan. Les jours viennent de `WeekOverview` : un jour a le même état
// dans le calendrier et sur l'accueil. Fonctions pures, testées dans CoachTests (MonthOverviewTests).

import Foundation

struct MonthOverview {
    /// Une ligne du calendrier : 7 cases du lundi au dimanche, nil pour un jour d'un autre mois.
    struct Week: Identifiable {
        /// Lundi de la semaine, même s'il tombe dans le mois d'avant.
        let id: Date
        let days: [WeekOverview.Day?]
        /// Séances du plan de la semaine entière, même à cheval sur deux mois.
        let doneCount: Int
        let plannedCount: Int
        /// Semaine à venir : rien à compter encore.
        let isFuture: Bool
        /// Toutes les séances prévues sont faites.
        var isPerfect: Bool { plannedCount > 0 && doneCount == plannedCount }
    }

    /// Premier jour du mois.
    let start: Date
    let weeks: [Week]
    /// Séances du plan faites, sur les séances du plan prévues ce mois-ci.
    let doneCount: Int
    let plannedCount: Int
    /// Sport fait hors du plan (Santé, #54), jusqu'à aujourd'hui. Marche, yoga et étirements sont montrés,
    /// mais pas comptés (décision du 24/12/2026, #195).
    let extraCount: Int
    /// Séances libres faites avec Coach (minuteurs d'avant #285) : elles comptent.
    let freeCount: Int
    /// Échéances du plan qui tombent dans le mois.
    let goals: [PlanGoal]

    /// Tout ce qui a été fait ce mois-ci.
    var total: Int { doneCount + extraCount + freeCount }

    var days: [WeekOverview.Day] { weeks.flatMap { $0.days.compactMap { $0 } } }

    /// `month` : n'importe quel jour du mois à montrer. `logs` : journaux, pour ne pas compter deux fois une séance.
    /// Relit tout le plan à chaque semaine : à garder en mémoire dans la vue, pas à appeler pendant un glissement.
    static func make(plan: TrainingPlan, month: Date, links: HealthLinks = HealthLinks(), logs: [SessionLog] = [],
                     isDone: (String) -> Bool, now: Date = .now, calendar: Calendar = .current) -> MonthOverview {
        let cal = PlanWeeks.calendar(timeZone: calendar.timeZone)
        let interval = cal.dateInterval(of: .month, for: month)
        let start = interval?.start ?? cal.startOfDay(for: month)
        let next = interval?.end ?? start
        var links = links
        links.extras = links.distinctExtras(logs: logs)
        func inMonth(_ date: Date) -> Bool { date >= start && date < next }

        var weeks: [Week] = []
        var monday = PlanWeeks.start(of: start, calendar: cal)
        while monday < next {
            let week = WeekOverview.make(plan: plan, isDone: isDone, now: now, weekOf: monday, calendar: calendar)
                .decorated(with: links, now: now, calendar: calendar)
            weeks.append(Week(id: monday, days: week.days.map { inMonth($0.date) ? $0 : nil },
                              doneCount: week.doneCount, plannedCount: week.plannedCount, isFuture: monday > now))
            guard let following = cal.date(byAdding: .weekOfYear, value: 1, to: monday) else { break }
            monday = following
        }

        let days = weeks.flatMap { $0.days.compactMap { $0 } }
        let sessions = days.flatMap(\.sessions)
        return MonthOverview(start: start, weeks: weeks,
                             doneCount: sessions.filter { isDone($0.id) }.count,
                             plannedCount: sessions.count,
                             extraCount: days.reduce(0) { $0 + $1.countedExtras.count },
                             freeCount: logs.filter { $0.isFree && inMonth($0.completedAt) }.count,
                             goals: (plan.goals ?? []).filter { $0.deadline.map(inMonth) ?? false })
    }
}

/// Tout ce qui a été fait depuis le début du plan (#195) : séances du plan, sport hors du plan et séances libres.
struct PlanHistory: Equatable {
    /// Séances du plan faites, y compris celles d'une version précédente du même plan.
    let plannedDone: Int
    /// Sport hors du plan, sans les activités calmes.
    let extras: Int
    let free: Int
    /// Jours où au moins une séance a vraiment été faite (pas le jour prévu).
    let activeDays: Int

    var total: Int { plannedDone + extras + free }

    /// Part des journaux et de Santé, pas des séances du plan : une mise à jour importée du plan ne contient
    /// que les séances à venir, et le total ne doit pas repartir de zéro.
    /// `since` : début connu du plan (dernière réinitialisation) ; sinon, sa première séance prévue ou faite.
    static func make(plan: TrainingPlan, logs: [SessionLog], links: HealthLinks = HealthLinks(), since: Date? = nil,
                     now: Date = .now, calendar: Calendar = .current) -> PlanHistory {
        let cal = PlanWeeks.calendar(timeZone: calendar.timeZone)
        // Une date par séance : le journal de Coach d'abord, sinon l'activité Santé qui la rend faite.
        var done = links.bySession.mapValues(\.activity.start)
        for id in Set(logs.map(\.sessionId)) {
            if let log = DoneState.activeLog(for: id, in: logs) { done[id] = log.completedAt }
        }
        // Le sport d'avant le plan n'en fait pas partie.
        let first = (since ?? (plan.sessions.compactMap(\.startDate) + done.values).min()).map { cal.startOfDay(for: $0) }
        let extras = links.distinctExtras(logs: logs).filter { activity in
            guard let first else { return false }
            return LoadPlanner.countsForLoad(activity) && activity.start >= first && activity.start <= now
        }
        // Faites dans Coach : toujours depuis le début, même avant ce plan.
        let free = logs.filter(\.isFree)
        let days = Set((Array(done.values) + extras.map(\.start) + free.map(\.completedAt)).map { cal.startOfDay(for: $0) })
        return PlanHistory(plannedDone: done.count, extras: extras.count, free: free.count, activeDays: days.count)
    }
}

extension HealthLinks {
    /// Écart accepté entre la fin d'une séance dans Coach et son enregistrement par une autre app.
    static let sameSessionMargin: TimeInterval = 15 * 60

    /// Séance terminée dans Coach pendant cette activité : la même séance, même faite un autre jour que prévu.
    static func isSameSession(_ activity: HealthActivity, completedAt: Date) -> Bool {
        completedAt >= activity.start.addingTimeInterval(-sameSessionMargin)
            && completedAt <= activity.end.addingTimeInterval(sameSessionMargin)
    }

    /// Activités en plus, une fois chacune : sans celles qui doublent une séance faite dans Coach,
    /// ni le même effort enregistré par deux apps (plus de la moitié du temps en commun).
    func distinctExtras(logs: [SessionLog]) -> [HealthActivity] {
        let completed = logs.filter { ($0.kind == nil && $0.archivedAt == nil) || $0.isFree }.map(\.completedAt)
        var known = bySession.values.map(\.activity) + absorbedBySession.values
        return extras.filter { a in
            if completed.contains(where: { Self.isSameSession(a, completedAt: $0) }) { return false }
            let double = known.contains { b in
                let shared = min(a.end, b.end).timeIntervalSince(max(a.start, b.start))
                return shared > min(a.end.timeIntervalSince(a.start), b.end.timeIntervalSince(b.start)) / 2
            }
            if !double { known.append(a) }
            return !double
        }
    }
}

extension WeekOverview.Day {
    /// Sport en plus qui compte dans les totaux (ni marche, ni yoga, ni étirements).
    var countedExtras: [HealthActivity] { extras.filter(LoadPlanner.countsForLoad) }
}

extension SessionLog {
    /// Séance libre faite avec Coach (minuteurs d'avant #285).
    var isFree: Bool { kind == "libre" }
}
