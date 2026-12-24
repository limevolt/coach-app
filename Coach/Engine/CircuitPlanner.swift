// CircuitPlanner.swift — le martial cross s'adapte d'une séance à l'autre (#188). 100 % local, sans question en plus :
// le ressenti donné après la séance suffit.
//
// Règles (options recommandées, 24/12/2026) :
// - Le niveau change le partage entre effort et repos, jamais la durée : à chaque cran, 5 s passent du repos à l'effort,
//   à chaque atelier. Cinq crans : repos de 30, 25, 20 (le plan), 15, puis 10 s.
// - Circuit fini avec un ressenti de 8 ou moins, sans douleur : un cran de plus. 9 ou pas de ressenti : même cran.
//   10, circuit écourté ou douleur : un cran de moins.
// - Pas de hausse : douleur récente, fatigue au plafond, récupération en baisse, frein, semaine trop chargée, ou plus de
//   21 jours depuis le dernier circuit. Plus de 42 jours : un cran de moins.
// - Semaine légère du plan : le circuit du plan reste tel quel.
// - Au dernier cran, c'est la consigne qui fait progresser : plus de coups et de répétitions à chaque atelier.
// - Jamais touchés : cours collectif, circuit importé, séance générée à la demande, ou déjà changée par une autre règle.

import Foundation

/// Circuit fait : son niveau et le retour après séance.
struct CircuitResult: Equatable {
    var date: Date
    var level: Int
    var rpe: Int?
    var doneFraction: Double?
    var anyPain: Bool
}

enum CircuitPlanner {
    static let levels = -2...2
    static let stepSec = 5
    static let planRestSec = 20
    static let stationFormats: Set<Int> = [140, 200]   // effort + repos des circuits du coach : 2 min ou 3 min, 20 s de repos

    static let upNote = "Circuit monté par le coach (séance précédente réussie)"
    static let sameNote = "Circuit ajusté par le coach (à ton niveau)"
    static let downNote = "Circuit allégé par le coach (à ton niveau)"
    static let maxNote = "Circuit au niveau le plus haut"
    static let notes: Set<String> = [upNote, sameNote, downNote, maxNote]

    /// Niveau d'un circuit du coach (0 = celui du plan) ; nil pour un autre format (cours collectif, circuit importé).
    static func level(of s: PlannedSession) -> Int? {
        guard s.type == .circuit, let c = s.circuit, c.exercises.count > 1,
              stationFormats.contains(c.workSec + c.restSec) else { return nil }
        let gap = planRestSec - c.restSec
        guard gap % stepSec == 0, levels.contains(gap / stepSec) else { return nil }
        return gap / stepSec
    }

    /// Circuit fait qui dit quelque chose du niveau : celui du plan ou d'ici, pas une version allégée par une autre règle
    /// ni une séance dont l'utilisateur a changé la durée.
    static func result(_ s: PlannedSession, date: Date, log: SessionLog?) -> CircuitResult? {
        guard let level = level(of: s),
              s.coachNote == nil || notes.contains(s.coachNote ?? "") || s.coachNote == Recovery.harderNote,
              !(s.notes ?? "").contains(SessionDuration.adaptedPrefix) else { return nil }
        return CircuitResult(date: date, level: level, rpe: log?.rpe, doneFraction: log?.doneFraction, anyPain: log?.pain != nil)
    }

    static func outcome(_ r: CircuitResult) -> IntervalPlanner.Outcome {
        if (r.doneFraction ?? 1) < 1 || r.anyPain { return .failure }
        guard let rpe = r.rpe else { return .same }
        let expected = SessionRole.quality.expectedEffort
        return rpe <= expected ? .success : (rpe == expected + 1 ? .same : .failure)
    }

    /// Niveau du prochain circuit, et si le dernier l'a fait monter (nil : pas encore de circuit fait).
    static func next(_ history: [CircuitResult], noIncrease: Bool, now: Date) -> (level: Int, rises: Bool, atMax: Bool)? {
        guard let last = history.filter({ $0.date < now }).max(by: { $0.date < $1.date }) else { return nil }
        let age = now.timeIntervalSince(last.date) / 86_400
        func clamped(_ l: Int) -> Int { min(levels.upperBound, max(levels.lowerBound, l)) }
        if age > IntervalPlanner.veryStaleDays { return (clamped(last.level - 1), false, false) }
        switch outcome(last) {
        case .failure: return (clamped(last.level - 1), false, false)
        case .same: return (last.level, false, false)
        case .success:
            guard !noIncrease, age <= IntervalPlanner.staleDays else { return (last.level, false, false) }
            return (clamped(last.level + 1), last.level < levels.upperBound, last.level == levels.upperBound)
        }
    }

    /// Le même circuit, `level` crans au-dessus (ou au-dessous) du plan : 5 s de repos en moins et d'effort en plus par cran.
    static func rewritten(_ s: PlannedSession, level: Int, note: String, atMax: Bool = false) -> PlannedSession {
        guard var c = s.circuit, let from = self.level(of: s) else { return s }
        let shift = (level - from) * stepSec
        func shifted(_ e: Exercise) -> Exercise {
            var e = e
            e.durationSec = e.durationSec.map { $0 + shift }
            e.restSec = e.restSec.map { max(0, $0 - shift) }
            e.noEquipment?.durationSec = e.noEquipment?.durationSec.map { $0 + shift }
            e.perRound = e.perRound?.map(shifted)
            return e
        }
        c.workSec += shift
        c.restSec -= shift
        c.roundRestSec = c.roundRestSec.map { max(0, $0 - shift) }
        c.exercises = c.exercises.map(shifted)
        var copy = s
        copy.circuit = c
        copy.coachNote = note
        copy.notes = [advice(level: level, atMax: atMax), s.notes].compactMap { $0 }.joined(separator: "\n")
        return copy
    }

    /// Consigne de la séance, avec les vrais chiffres.
    static func advice(level: Int, atMax: Bool) -> String {
        let rest = planRestSec - level * stepSec
        if atMax {
            return "Repos au plus court (\(rest) s) : vise plus de coups et de répétitions à chaque atelier, sans perdre la technique."
        }
        if level == 0 { return "Repos de \(rest) s entre les ateliers." }
        let gap = abs(level) * stepSec
        return level > 0
            ? "Repos de \(rest) s au lieu de \(planRestSec) s, et \(gap) s d'effort en plus à chaque atelier. Garde le même rythme jusqu'au dernier tour."
            : "Repos de \(rest) s au lieu de \(planRestSec) s, et \(gap) s d'effort en moins à chaque atelier. Finis tous les tours sans t'écrouler."
    }

    /// Semaine allégée ou affûtage : moins de 90 % du temps prévu la semaine d'avant, tous types compris.
    static func isLighterWeek(_ sessions: [PlannedSession], week: DateInterval) -> Bool {
        func total(from: Date, to: Date) -> Double {
            sessions.filter { s in s.dayStart.map { $0 >= from && $0 < to } ?? false }.reduce(0) { sum, s in
                sum + (s.type == .run ? LoadPlanner.plannedRunMinutes(of: s) : LoadPlanner.minutes(of: s))
            }
        }
        let previous = total(from: week.start.addingTimeInterval(-7 * 86_400), to: week.start)
        return previous > 0 && total(from: week.start, to: week.end) < previous * IntervalPlanner.lighterThanPreviousRatio
    }

    /// Circuits à venir de la semaine, réécrits (id → nouvelle version). `sessions` : le plan avec les changements déjà
    /// décidés par les autres règles.
    static func adjusted(sessions: [PlannedSession], history: [CircuitResult], noIncrease: Bool,
                         isDone: (String) -> Bool, declined: Set<String>, week: DateInterval, firstDay: Date,
                         untouchable: Set<String>, now: Date) -> [String: PlannedSession] {
        guard let wanted = next(history, noIncrease: noIncrease, now: now),
              wanted.level != 0 || wanted.atMax, !isLighterWeek(sessions, week: week) else { return [:] }
        var changed: [String: PlannedSession] = [:]
        for s in sessions {
            guard let day = s.dayStart, day >= firstDay, day >= week.start, day < week.end, !isDone(s.id),
                  !declined.contains(s.id), !untouchable.contains(s.id), !s.isGenerated, s.coachNote == nil,
                  level(of: s) == 0 else { continue }
            let note = wanted.atMax ? maxNote : wanted.rises ? (wanted.level > 0 ? upNote : sameNote)
                : wanted.level < 0 ? downNote : sameNote
            changed[s.id] = rewritten(s, level: wanted.level, note: note, atMax: wanted.atMax)
        }
        return changed
    }
}
