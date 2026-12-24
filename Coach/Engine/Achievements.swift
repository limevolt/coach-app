// Achievements.swift — progrès (#220) : semaines tenues, jalons et records.
// Calcul pur, à partir de ce qui est déjà sur l'iPhone. Rien n'est envoyé ailleurs, aucun classement.
// Garde-fous : le repos ne casse jamais la série, une semaine de douleur ou de fatigue ne compte pas contre toi,
// une seule semaine manquée ne remet rien à zéro, et rien n'est fêté le jour où une douleur est signalée.

import Foundation

enum Achievements {

    // MARK: Semaines tenues

    /// Une semaine du plan. `start` : lundi « AAAA-MM-JJ ».
    struct Week: Codable, Equatable {
        var start: String
        var planned: Int
        var done: Int
        /// Au moins un jour de sport fait hors du plan (#221).
        var extra: Bool = false
        /// Douleur marquée ou fatigue signalée : la semaine ne compte ni pour ni contre.
        var excused: Bool = false
    }

    enum WeekState: Equatable { case held, neutral, missed }

    /// À partir de ce nombre de séances prévues, une séance manquée ne fait pas perdre la semaine.
    static let toleranceFrom = 4
    /// Semaines sans plan au-delà desquelles la série repart.
    static let maxGapWeeks = 4

    /// Semaine finie. Tenue : toutes les séances faites. Une séance d'écart est acceptée dès 4 séances prévues,
    /// ou s'il y a eu un jour de sport hors du plan (mais jamais sans aucune séance faite).
    static func state(_ week: Week) -> WeekState {
        guard week.planned > 0 else { return .neutral }
        let missing = week.planned - week.done
        if missing <= 0 { return .held }
        if missing == 1, week.done > 0, week.planned >= toleranceFrom || week.extra { return .held }
        return week.excused ? .neutral : .missed
    }

    struct Streak: Equatable {
        var current = 0
        var best = 0
    }

    /// Série de semaines tenues. La semaine en cours compte dès que tout est fait, jamais contre toi.
    /// Une semaine manquée met la série en pause ; deux de suite la font repartir de zéro.
    static func streak(_ weeks: [Week], currentWeek: String) -> Streak {
        var streak = Streak()
        var missedInARow = 0
        var last: String?
        for week in weeks.sorted(by: { $0.start < $1.start }) where week.start <= currentWeek {
            if let last, weeksBetween(last, week.start) > maxGapWeeks + 1 {
                streak.current = 0
                missedInARow = 0
            }
            last = week.start
            if week.start == currentWeek {
                if week.planned > 0, week.done >= week.planned { streak.current += 1 }
            } else {
                switch state(week) {
                case .held:
                    streak.current += 1
                    missedInARow = 0
                case .neutral: break
                case .missed:
                    missedInARow += 1
                    if missedInARow >= 2 { streak.current = 0 }
                }
            }
            streak.best = max(streak.best, streak.current)
        }
        // Dernière semaine connue trop ancienne (plan fini depuis longtemps) : la série n'est plus en cours.
        if let last, weeksBetween(last, currentWeek) > maxGapWeeks + 1 { streak.current = 0 }
        return streak
    }

    private static func weeksBetween(_ a: String, _ b: String) -> Int {
        guard let a = PlanDate.date(a), let b = PlanDate.date(b) else { return 0 }
        return Int((b.timeIntervalSince(a) / (7 * 86_400)).rounded())
    }

    // MARK: Jalons

    enum Family: String, CaseIterable { case days, weeks, halfway, pushups }

    struct Milestone: Identifiable, Equatable {
        let family: Family
        let target: Int
        /// Où on en est, jamais plus que la cible.
        let value: Int
        var id: String { "\(family.rawValue)-\(target)" }
        var reached: Bool { value >= target }

        /// « 10 jours de sport »
        var title: String {
            switch family {
            case .days: return target == 1 ? "Premier jour de sport" : "\(target) jours de sport"
            case .weeks: return "\(target) semaines tenues"
            case .halfway: return "Mi-parcours du plan"
            case .pushups: return "\(target.formatted(.number.locale(Locale(identifier: "fr_FR")))) pompes"
            }
        }

        var symbol: String {
            switch family {
            case .days: return "calendar"
            case .weeks: return "flame.fill"
            case .halfway: return "flag.fill"
            case .pushups: return "figure.strengthtraining.traditional"
            }
        }
    }

    static func targets(_ family: Family) -> [Int] {
        switch family {
        case .days: return [1, 10, 25, 50, 100, 200, 365]
        case .weeks: return [4, 8, 12, 26, 52]
        case .halfway: return []   // dépend du plan
        case .pushups: return [100, 500, 1000, 5000]
        }
    }

    /// Ce qu'il faut pour les jalons, à un moment donné.
    struct Totals: Equatable {
        var days = 0
        var bestWeeks = 0
        var planned = 0
        var done = 0
        var pushups = 0
    }

    static func milestones(_ totals: Totals) -> [Milestone] {
        Family.allCases.flatMap { family -> [Milestone] in
            let value: Int
            var targets = targets(family)
            switch family {
            case .days: value = totals.days
            case .weeks: value = totals.bestWeeks
            case .pushups: value = totals.pushups
            case .halfway:
                value = totals.done
                targets = totals.planned >= 2 ? [(totals.planned + 1) / 2] : []
            }
            return targets.map { Milestone(family: family, target: $0, value: min(value, $0)) }
        }
    }

    /// Le prochain jalon de chaque famille. Les pompes n'apparaissent qu'une fois commencées.
    static func next(_ all: [Milestone]) -> [Milestone] {
        Family.allCases.compactMap { family in
            all.first { $0.family == family && !$0.reached && (family != .pushups || $0.value > 0) }
        }
    }

    /// Jalons atteints entre deux moments : ceux du jour. Le plus haut de chaque famille.
    static func gained(from before: Totals, to after: Totals) -> [Milestone] {
        let old = Set(milestones(before).filter(\.reached).map(\.id))
        let new = milestones(after).filter { $0.reached && !old.contains($0.id) }
        return Family.allCases.compactMap { family in new.last { $0.family == family } }
    }

    /// Pompes d'une séance, toutes variantes (inclinées, diamant…), sauf les pompes piquées (épaules).
    static func pushups(in log: SessionLog) -> Int {
        (log.sets ?? []).reduce(0) { sum, set in
            let name = set.exercise.lowercased()
            return name.hasPrefix("pompe") && !name.contains("piqué") ? sum + max(0, set.reps ?? 0) : sum
        }
    }

    // MARK: Records

    struct LongestRun: Equatable {
        var km: Double
        var date: Date
        /// Écart avec la précédente plus longue course ; nil s'il n'y en a pas.
        var gainKm: Double?
        var activityId: String
    }

    /// Écart minimal pour parler d'un nouveau record de distance (précision du GPS).
    static let minGainKm = 0.2

    static func longestRun(_ activities: [HealthActivity]) -> LongestRun? {
        var best: LongestRun?
        for a in activities.sorted(by: { $0.start < $1.start }) where a.kind == "running" {
            guard let km = a.distanceKm, km >= 1, km > (best?.km ?? 0) else { continue }
            best = LongestRun(km: km, date: a.start, gainKm: best.map { km - $0.km }, activityId: a.id)
        }
        return best
    }

    // MARK: Gardé d'un plan à l'autre

    /// Ce que l'app ne peut plus recalculer une fois le plan remplacé.
    struct Kept: Codable, Equatable {
        var weeks: [Week] = []
        /// Premier jour de sport compté (« AAAA-MM-JJ ») : l'historique Santé d'avant l'app ne compte pas.
        var since: String?

        /// Range les semaines d'un plan qui se termine. Même semaine déjà rangée (nouveau plan créé en milieu de
        /// semaine) : la meilleure des deux est gardée.
        mutating func add(_ closing: [Week]) {
            weeks = Achievements.merged(weeks, closing)
        }
    }

    static func merged(_ old: [Week], _ new: [Week]) -> [Week] {
        var byStart = Dictionary(old.map { ($0.start, $0) }, uniquingKeysWith: { $1 })
        for week in new {
            guard let other = byStart[week.start] else { byStart[week.start] = week; continue }
            // Deux plans la même semaine : ce qui restait à faire dans l'ancien ne compte plus.
            byStart[week.start] = Week(start: week.start, planned: other.done + week.planned,
                                       done: other.done + week.done, extra: other.extra || week.extra,
                                       excused: other.excused || week.excused)
        }
        return byStart.values.sorted { $0.start < $1.start }
    }
}

/// Tout ce que montre la page « Mes progrès ».
struct ProgressSummary: Equatable {
    var streak = Achievements.Streak()
    var totals = Achievements.Totals()
    var longestRun: Achievements.LongestRun?
    var milestones: [Achievements.Milestone] { Achievements.milestones(totals) }
}
