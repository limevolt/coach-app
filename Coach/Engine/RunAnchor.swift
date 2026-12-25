// RunAnchor.swift — le plan repart des courses vraiment faites (#177, décision du 25/12/2026).
// Le point de départ d'un plan est la moyenne des 8 semaines d'avant sa création : quelqu'un qui courait peu, puis
// court trois fois par semaine, gardait un plan minuscule jusqu'à l'épreuve. À chaque recalcul, le coach regarde les
// 4 dernières semaines terminées ; si elles dépassent ce que le plan prévoyait, les semaines suivantes repartent de là.

import Foundation

struct RunAnchor: Codable, Equatable {
    /// Lundi de la première semaine qui repart de ces courses ("AAAA-MM-JJ").
    var monday: String
    /// Minutes de course par semaine, en moyenne sur les 4 dernières semaines terminées.
    var runMinutes: Int
    /// Sortie longue d'où repartir (minutes) : la plus longue course récente, au plus la moitié du volume.
    var longest: Int

    static let weeks = 4
    /// Semaines avec au moins une course, sur les 4 : en dessous, trop peu pour changer le plan.
    static let minWeeksWithRuns = 3
    /// Douleur notée depuis moins de jours que ça : le plan ne monte pas tout seul.
    static let painDays = 14
    /// Le plan est refait en cours de route seulement si les courses faites dépassent le prévu d'au moins 10 %.
    static let minimumGain = 1.10

    /// Plus près de l'épreuve que ça : le plan ne monte plus (dernières semaines et affûtage).
    static let daysBeforeEvent = 28

    /// Courses des 4 semaines terminées avant la semaine de `now`, pour un plan refait à partir de `cut`.
    static func measured(items: [LoadItem], cut: Date, event: Date? = nil, now: Date) -> RunAnchor? {
        let cal = PlanCalendar.calendar
        let thisMonday = PlanCalendar.monday(of: now)
        if let event, (cal.dateComponents([.day], from: thisMonday, to: event).day ?? 0) < daysBeforeEvent { return nil }
        guard let start = cal.date(byAdding: .day, value: -7 * weeks, to: thisMonday) else { return nil }
        let runs = items.filter { $0.isRun && $0.date >= start && $0.date < thisMonday }
        guard Set(runs.map { PlanCalendar.string(PlanCalendar.monday(of: $0.date)) }).count >= minWeeksWithRuns else { return nil }
        let mean = runs.reduce(0) { $0 + $1.minutes } / Double(weeks)
        guard mean.isFinite, mean > 0, mean <= StartingPoint.maxPlausibleRunMinutes,
              let longest = LoadPlanner.longestRecentRun(items, now: now) else { return nil }
        return RunAnchor(monday: PlanCalendar.string(cut), runMinutes: Int(mean), longest: Int(min(longest, mean / 2)))
    }
}
