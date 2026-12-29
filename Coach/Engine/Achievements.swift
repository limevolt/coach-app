// Achievements.swift — progrès (#220) : séries de semaines et records (les badges sont dans BadgeEngine.swift).
// Calcul pur, à partir de ce qui est déjà sur l'iPhone. Rien n'est envoyé ailleurs, aucun classement.
// Garde-fous : le repos ne casse jamais la série, une douleur, la fatigue ou un repos conseillé ne comptent
// jamais contre toi, deux semaines de vacances ne remettent rien à zéro, et rien n'est fêté un jour de douleur.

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
        /// Douleur ou fatigue signalée : la semaine ne compte jamais contre toi.
        var excused: Bool = false
        /// Plan changé cette semaine-là alors qu'il restait des séances : elle ne peut plus être « parfaite ».
        var cut: Bool? = nil
    }

    enum WeekState: Equatable { case held, neutral, missed }

    /// À partir de ce nombre de séances prévues, une séance manquée ne fait pas perdre la semaine.
    static let toleranceFrom = 3
    /// Semaines manquées de suite qui font repartir la série de zéro.
    static let missedToReset = 3
    /// Semaines sans plan au-delà desquelles la série repart.
    static let maxGapWeeks = 4

    /// Semaine finie. Tenue : toutes les séances faites, à une près dès 3 séances prévues, et à une de plus près
    /// s'il y a eu un autre sport ; toujours au moins la moitié des séances du plan.
    static func state(_ week: Week) -> WeekState {
        guard week.planned > 0 else { return .neutral }
        let allowed = (week.planned >= toleranceFrom ? 1 : 0) + (week.extra ? 1 : 0)
        let missing = week.planned - week.done
        if missing <= 0 || (missing <= allowed && week.done * 2 >= week.planned) { return .held }
        return week.excused ? .neutral : .missed
    }

    /// Ce que l'utilisateur a signalé après une séance.
    struct Signal {
        var date: Date
        var painZone: String?
        var marked = false
        var fatigued = false
    }

    /// Semaines (lundis) excusées. Douleur marquée, ou même gêne deux fois en 14 jours : la semaine et les deux
    /// suivantes, car on se repose sans rien noter. Fatigue : la semaine, et la suivante si elle est notée le week-end.
    /// `onlyNoted` : seulement la semaine où c'est noté.
    static func excusedWeeks(_ signals: [Signal], onlyNoted: Bool = false, calendar cal: Calendar = PlanWeeks.calendar()) -> Set<String> {
        var out: Set<String> = []
        func add(_ date: Date, weeks: Int) {
            for i in 0..<weeks {
                if let day = cal.date(byAdding: .weekOfYear, value: i, to: PlanWeeks.start(of: date, calendar: cal)) {
                    out.insert(Day.key(day))
                }
            }
        }
        for s in signals {
            let again = s.painZone != nil && signals.contains {
                $0.painZone == s.painZone && $0.date < s.date
                    && s.date.timeIntervalSince($0.date) <= Double(FeedbackPlanner.windowDays) * 86_400
            }
            if s.marked || again { add(s.date, weeks: onlyNoted ? 1 : 3) }
            if s.fatigued { add(s.date, weeks: cal.isDateInWeekend(s.date) && !onlyNoted ? 2 : 1) }
        }
        return out
    }

    struct Streak: Equatable {
        var current = 0
        var best = 0
    }

    /// Série de semaines tenues. La semaine en cours compte dès que tout est fait, jamais contre toi.
    /// Une semaine manquée met la série en pause ; trois de suite la font repartir de zéro.
    static func streak(_ weeks: [Week], currentWeek: String) -> Streak {
        walk(weeks, currentWeek: currentWeek) { _, _ in }
    }

    /// La même, en disant la série après chaque semaine (dates des badges).
    @discardableResult
    static func walk(_ weeks: [Week], currentWeek: String, each: (Week, Int) -> Void) -> Streak {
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
                case .neutral: missedInARow = 0
                case .missed:
                    missedInARow += 1
                    if missedInARow >= missedToReset { streak.current = 0 }
                }
            }
            streak.best = max(streak.best, streak.current)
            each(week, streak.current)
        }
        // Dernière semaine connue trop ancienne (plan fini depuis longtemps) : la série n'est plus en cours.
        if let last, weeksBetween(last, currentWeek) > maxGapWeeks + 1 { streak.current = 0 }
        return streak
    }

    private static func weeksBetween(_ a: String, _ b: String) -> Int {
        guard let a = PlanDate.date(a), let b = PlanDate.date(b) else { return 0 }
        return Int((b.timeIntervalSince(a) / (7 * 86_400)).rounded())
    }

    // MARK: Pompes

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

    /// Une course bien plus longue que prévu ne se fête pas : même marge que le plafond du coach.
    static func respectsPlan(minutes: Int, planned: Int?) -> Bool {
        guard let planned, planned > 0 else { return false }
        return Double(minutes) <= Double(planned) * (1 + LoadPlanner.longestRunSpike)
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
        /// Jours où le coach a conseillé le repos (nuit nettement en baisse) : « AAAA-MM-JJ ».
        var restDays: Set<String>?

        init() {}

        /// Un champ absent (ancienne version de l'app) ne rend pas le fichier illisible.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            weeks = try c.decodeIfPresent([Week].self, forKey: .weeks) ?? []
            since = try c.decodeIfPresent(String.self, forKey: .since)
            restDays = try c.decodeIfPresent(Set<String>.self, forKey: .restDays)
        }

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
                                       excused: other.excused || week.excused, cut: other.cut ?? week.cut)
        }
        return byStart.values.sorted { $0.start < $1.start }
    }
}

/// Séries et record de distance de l'onglet Progrès.
struct ProgressSummary: Equatable {
    /// Semaines actives : au moins un sport.
    var streak = Achievements.Streak()
    /// Semaines du plan, pour le mot du lundi et les semaines parfaites.
    var weeks: [Achievements.Week] = []
    var longestRun: Achievements.LongestRun?
}
