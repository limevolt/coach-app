// WeekText.swift — titres et dates des semaines du plan, et relectures de Santé après le retour dans l'app (#153).

import Foundation

enum WeekText {
    /// « Semaine 3 sur 22, 4 séances prévues »
    static func pageAnnouncement(_ week: WeekOverview, index: Int) -> String {
        let title = index == 0 ? "Cette semaine" : pageTitle(week)
        let n = week.plannedCount
        let count = index == 0 ? "\(week.doneCount) sur \(n) séances faites"
            : "\(n) séance\(n > 1 ? "s" : "") prévue\(n > 1 ? "s" : "")"
        return "\(title), \(count)"
    }

    /// « Semaine 4 sur 20 », ou « Semaine du 24 nov. » hors du plan.
    static func pageTitle(_ week: WeekOverview) -> String {
        guard let number = week.weekNumber else {
            return "Semaine du \(week.start.formatted(.dateTime.day().month(.abbreviated)))"
        }
        return "Semaine \(number) sur \(week.totalWeeks)"
    }

    /// « 17–23 nov. » ; « 29 déc.–4 janv. » quand le mois change. Insécable : en très grand texte, la plage
    /// passe entière à la ligne.
    static func dateRange(_ week: WeekOverview, calendar: Calendar = .current) -> String {
        let sameMonth = calendar.isDate(week.start, equalTo: week.end, toGranularity: .month)
        let first = sameMonth ? week.start.formatted(.dateTime.day())
                              : week.start.formatted(.dateTime.day().month(.abbreviated))
        return (first + "\u{2060}–\u{2060}" + week.end.formatted(.dateTime.day().month(.abbreviated)))
            .replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// Relectures de Santé après le retour dans l'app (#153) : 15 s, 45 s et 2 min après le départ,
    /// sans que la durée des lectures précédentes ne s'ajoute.
    static func healthRereads(from start: ContinuousClock.Instant) -> [ContinuousClock.Instant] {
        [15, 45, 120].map { start + .seconds($0) }
    }
}
