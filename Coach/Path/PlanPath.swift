// PlanPath.swift — le plan en un chemin (#287) : une étape par semaine, de la première (en bas) à l'objectif (en haut).
// Fonctions pures, testées (PlanPathTests).

import SwiftUI

struct PlanPath: Equatable {
    struct Step: Equatable, Identifiable {
        enum State: Equatable { case past, current, coming }
        var id: Date { start }
        var start: Date
        var number: Int
        var state: State
        var done: Int
        var planned: Int
        /// Semaine allégée par le coach : une étape plus petite.
        var isLight = false
        /// La semaine de l'objectif.
        var isGoal = false
        /// Une course officielle cette semaine-là.
        var hasRace = false
        /// Pendant le bloc course (#293).
        var inFocus = false

        var isPerfect: Bool { state == .past && planned > 0 && done >= planned }

        /// « Semaine 3, terminée, 4 séances sur 5 »
        var spoken: String {
            var parts = ["Semaine \(number)"]
            switch state {
            case .past: parts += [isPerfect ? "parfaite" : "terminée", "\(done) sur \(planned)"]
            case .current: parts += ["en cours", "\(done) sur \(planned)"]
            case .coming where planned == 0: break
            case .coming: parts.append("\(planned) séance\(planned > 1 ? "s" : "") prévue\(planned > 1 ? "s" : "")")
            }
            if isLight { parts.append("allégée") }
            if inFocus { parts.append("bloc course") }
            if isGoal { parts.append("semaine de l'objectif") }
            if hasRace { parts.append("course officielle") }
            return parts.joined(separator: ", ")
        }
    }

    var steps: [Step]

    /// `light` : lundis (« AAAA-MM-JJ ») des semaines allégées ; `goal` : date de l'objectif.
    static func make(plan: TrainingPlan, light: Set<String> = [], goal: Date? = nil, focus: RaceFocus? = nil, isDone: (String) -> Bool,
                     now: Date = .now, calendar: Calendar = .current) -> PlanPath {
        let cal = PlanWeeks.calendar(timeZone: calendar.timeZone)
        let byWeek = Dictionary(grouping: plan.sessions.filter { $0.dayStart != nil }) { PlanWeeks.start(of: $0.dayStart ?? now, calendar: cal) }
        guard let first = byWeek.keys.min(), var last = byWeek.keys.max() else { return PlanPath(steps: []) }
        let today = PlanWeeks.start(of: now, calendar: cal)
        let goalWeek = goal.map { PlanWeeks.start(of: $0, calendar: cal) }
        // L'épreuve tombe juste après la dernière séance : sa semaine finit quand même le chemin.
        if let goalWeek, goalWeek > last, cal.date(byAdding: .weekOfYear, value: 1, to: last) == goalWeek { last = goalWeek }
        let raceWeeks = Set((plan.races ?? []).compactMap { PlanDate.date($0.date) }.map { PlanWeeks.start(of: $0, calendar: cal) })
        let count = (cal.dateComponents([.weekOfYear], from: first, to: last).weekOfYear ?? 0) + 1
        return PlanPath(steps: (0..<count).compactMap { i in
            guard let start = cal.date(byAdding: .weekOfYear, value: i, to: first) else { return nil }
            let sessions = byWeek[start] ?? []
            return Step(start: start, number: i + 1, state: start < today ? .past : (start == today ? .current : .coming),
                        done: sessions.filter { isDone($0.id) }.count, planned: sessions.count,
                        isLight: light.contains(Day.key(start)), isGoal: start == goalWeek,
                        hasRace: raceWeeks.contains(start), inFocus: focus?.index(of: start) != nil)
        })
    }

    // MARK: Dessin

    static let perRow = 4

    /// Rangées de quatre, de bas en haut, une fois vers la droite, une fois vers la gauche.
    static func point(_ index: Int, count: Int, in size: CGSize) -> CGPoint {
        let row = index / perRow, column = index % perRow
        let rows = max(1, (count + perRow - 1) / perRow)
        let step = size.width / CGFloat(perRow - 1), height = rows > 1 ? size.height / CGFloat(rows - 1) : 0
        let x = CGFloat(row.isMultiple(of: 2) ? column : perRow - 1 - column) * step
        return CGPoint(x: x, y: rows > 1 ? size.height - CGFloat(row) * height : size.height / 2)
    }

    static func rows(_ count: Int) -> Int { max(1, (count + perRow - 1) / perRow) }
}

/// Le trait du chemin : tout droit dans une rangée, un demi-tour entre deux rangées.
struct PathShape: Shape {
    let count: Int
    /// Une partie du chemin seulement, d'une étape à l'autre.
    var part: ClosedRange<Int>?

    func path(in rect: CGRect) -> Path {
        Path { p in
            guard count > 0 else { return }
            func at(_ i: Int) -> CGPoint {
                let q = PlanPath.point(i, count: count, in: rect.size)
                return CGPoint(x: q.x + rect.minX, y: q.y + rect.minY)
            }
            let first = part?.lowerBound ?? 0, last = part?.upperBound ?? count - 1
            p.move(to: at(first))
            for i in first + 1..<max(last, first) + 1 {
                let from = at(i - 1), to = at(i)
                if i.isMultiple(of: PlanPath.perRow) {
                    // Demi-tour vers l'extérieur.
                    let out: CGFloat = from.x > rect.midX ? 1 : -1, bend = (from.y - to.y) * 0.5 * out
                    p.addCurve(to: to, control1: CGPoint(x: from.x + bend, y: from.y), control2: CGPoint(x: to.x + bend, y: to.y))
                } else {
                    p.addLine(to: to)
                }
            }
        }
    }
}

/// Le titre d'une semaine passée, jamais un reproche.
enum WeekWord {
    static func title(done: Int, planned: Int) -> String {
        if planned > 0, done >= planned { return "Semaine\nparfaite." }
        return done * 2 >= max(planned, 1) ? "Belle\nsemaine." : "Semaine\ncalme."
    }
}
