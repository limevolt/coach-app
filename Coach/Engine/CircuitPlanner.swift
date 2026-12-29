// CircuitPlanner.swift — le martial cross s'adapte d'une séance à l'autre (#188). 100 % local, sans question en plus :
// le ressenti donné après la séance suffit.
//
// Règles (options recommandées, 24/12/2026, revues après la relecture entraîneur) :
// - Six crans, sans allonger la séance : repos de 30, 25, 20 s (le plan), 15 s, puis des accélérations (15 s vite, 15 s
//   normal) au cardio et au sac, aux derniers tours puis à tous les tours sauf le premier. Jamais moins de 15 s de repos :
//   il faut le temps de changer d'atelier.
// - Atelier renfo en intervalles (#49) : cardio et sac s'enchaînent avec les abdos ; ce sont les abdos et le renfo qui
//   changent (45 s / 15 s au-dessus du plan), et sous le plan on souffle aussi après le cardio et le sac.
// - Au-dessus du plan, 5 s d'effort en plus, sauf au tour 1 (mise en route) et à un atelier renfo
//   d'un seul exercice (ancien format, déjà long).
// - Circuit fini avec un ressenti de 8 ou moins, sans douleur : un cran de plus. 9 ou pas de ressenti : même cran.
//   10, circuit écourté ou douleur : un cran de moins.
// - Un circuit plus facile réussi (semaine légère, séance à la demande) ne fait pas perdre le niveau tenu depuis 28 jours.
// - Jamais au-dessus du plan : douleur récente, fatigue au plafond, récupération en baisse, frein, semaine trop chargée, ou
//   plus de 21 jours depuis le dernier circuit. Plus de 42 jours : aussi un cran de moins.
// - Semaine légère du plan : jamais au-dessus du plan ; plus facile si le dernier circuit était trop dur.
// - Au dernier cran, c'est la consigne qui fait progresser : plus de coups et de répétitions à chaque atelier.
// - Jamais touchés : cours collectif, circuit d'un autre format, séance générée à la demande, ou déjà changée par une autre règle.

import Foundation

/// Circuit fait : son niveau et le retour après séance.
struct CircuitResult: Equatable {
    var date: Date
    var level: Int
    var rpe: Int?
    var doneFraction: Double?
    var anyPain: Bool
    /// Circuit au format #49 (cardio et sac enchaînés avec les abdos) ; nil : inconnu.
    var chained: Bool? = nil
}

enum CircuitPlanner {
    static let levels = -2...3
    static let stepSec = 5
    static let planRestSec = 20
    static let minRestSec = 15
    /// Niveau tenu : le plus haut fini sans échec sur cette période.
    static let heldDays = 28.0
    /// Plus de hausse au-delà.
    static let staleDays = 21.0
    static let surge = "15 s vite, 15 s normal"
    /// Débuts de phrase qui disent le cran (relus après la séance) : accélérations aux derniers tours, ou à tous sauf le premier.
    static let lateSurgePrefix = "Pour finir, "
    static let surgePrefix = "À partir du tour 2, "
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
        guard gap % stepSec == 0, (levels.lowerBound...1).contains(gap / stepSec) else { return nil }
        guard gap == stepSec, let notes = s.notes else { return gap / stepSec }
        return notes.contains(surgePrefix) ? 3 : notes.contains(lateSurgePrefix) ? 2 : 1
    }

    /// Format #49 : cardio et sac enchaînés avec les abdos.
    static func isChained(_ c: CircuitWorkout) -> Bool { c.exercises.count > 1 && c.exercises.contains { c.rest(after: $0) == 0 } }

    /// Cran le plus haut possible : pas d'accélérations au tour 1, donc moins de crans quand il y a peu de tours.
    static func maxLevel(rounds: Int) -> Int { min(levels.upperBound, max(1, rounds)) }

    /// Premier tour avec accélérations ; nil : aucun.
    static func firstSurgeRound(level: Int, rounds: Int) -> Int? {
        switch level {
        case ..<2: nil
        case 2: rounds - max(1, rounds / 2) + 1
        default: 2
        }
    }

    /// Circuit fait qui dit quelque chose du niveau : celui du plan ou d'ici, pas une version allégée par une autre règle
    /// ni une séance dont l'utilisateur a changé la durée.
    static func result(_ s: PlannedSession, date: Date, log: SessionLog?) -> CircuitResult? {
        guard let level = level(of: s),
              s.coachNote == nil || notes.contains(s.coachNote ?? "") || s.coachNote == Recovery.harderNote
                || s.coachNote == MartialCardio.note || s.coachNote == RunTest.speedNote,
              !(s.notes ?? "").contains(SessionDuration.adaptedPrefix) else { return nil }
        return CircuitResult(date: date, level: level, rpe: log?.rpe, doneFraction: log?.doneFraction, anyPain: log?.pain != nil,
                             chained: s.circuit.map(isChained))
    }

    static func outcome(_ r: CircuitResult) -> IntervalPlanner.Outcome {
        if (r.doneFraction ?? 1) < 1 || r.anyPain { return .failure }
        guard let rpe = r.rpe else { return .same }
        let expected = SessionRole.quality.expectedEffort
        return rpe <= expected ? .success : (rpe == expected + 1 ? .same : .failure)
    }

    /// Niveau visé par le prochain circuit, et s'il monte (nil : pas encore de circuit fait). Un cran au-dessus du maximum
    /// veut dire que le plus haut niveau est réussi : la consigne prend le relais.
    static func next(_ history: [CircuitResult], noIncrease: Bool, now: Date) -> (level: Int, rises: Bool)? {
        let past = history.filter { $0.date < now }.sorted { $0.date < $1.date }
        guard let last = past.last else { return nil }
        let lower = max(levels.lowerBound, last.level - 1)
        let age = now.timeIntervalSince(last.date) / 86_400
        if age > IntervalPlanner.veryStaleDays { return (min(lower, 0), false) }
        switch outcome(last) {
        case .failure: return (noIncrease || age > staleDays ? min(lower, 0) : lower, false)
        // Frein ou longue coupure : jamais au-dessus du plan, comme les intervalles. Le niveau tenu revient ensuite.
        case _ where noIncrease || age > staleDays: return (min(last.level, 0), false)
        case .same: return (last.level, false)
        case .success:
            // Niveau tenu : le plus haut réussi depuis le dernier échec. Un circuit plus facile réussi le retrouve d'abord.
            let recent = past.filter { last.date.timeIntervalSince($0.date) <= heldDays * 86_400 }
            let sinceFailure = recent.suffix(from: (recent.lastIndex { outcome($0) == .failure } ?? -1) + 1)
            let held = sinceFailure.map(\.level).max() ?? last.level
            return (held > last.level ? held : last.level + 1, true)
        }
    }

    /// Atelier renfo du coach (aussi long que le cardio et le sac) : jamais allongé, jamais accéléré.
    private static func isStrength(_ e: Exercise, plan: Int) -> Bool {
        SessionBuilder.strengthMoves.contains(e.name) && (e.durationSec ?? plan) == plan
    }

    /// Accélérations au sac, au rameur, au tapis et au shadow boxing : jamais sur les sauts, le renfo ou les abdos.
    private static func canSurge(_ e: Exercise, plan: Int) -> Bool {
        let name = SessionBuilder.folded(e.name)
        return (e.durationSec ?? plan) == plan && !SessionBuilder.isExplosive(e.name)
            && ["au sac", "tapis de course", "course dehors", "rameur", "shadow"].contains { name.contains($0) }
    }

    /// Le circuit du plan, `level` crans au-dessus (ou au-dessous). Les chiffres écrits remplacent ceux de la consigne du plan.
    static func rewritten(_ s: PlannedSession, level: Int, note: String, atMax: Bool = false) -> PlannedSession {
        guard var c = s.circuit, self.level(of: s) == 0 else { return s }
        let plan = c.workSec
        let chained = Self.isChained(c)
        let rounds = max(1, c.rounds)
        let shift = min(level, 1) * stepSec
        let surgeFrom = firstSurgeRound(level: level, rounds: rounds)
        func shifted(_ e: Exercise, round: Int) -> Exercise {
            var e = e
            // Atelier enchaîné avec les abdos (#49) : jamais allongé, seulement des accélérations ; au-dessous du plan,
            // un peu de repos est pris sur son effort.
            if c.rest(after: e) == 0 {
                if shift < 0 {
                    e.durationSec = max(-2 * shift, (e.durationSec ?? plan) + 2 * shift)
                    e.restSec = -2 * shift
                } else if let from = surgeFrom, round >= from, canSurge(e, plan: plan) {
                    e.notes = [surge, e.notes].compactMap { $0 }.joined(separator: ". ")
                }
                return e
            }
            // Repos propre d'un plan importé gardé, jamais moins de 15 s (sauf s'il était déjà plus court).
            func shiftedRest(_ rest: Int) -> Int { max(min(rest, minRestSec), rest - shift) }
            e.restSec = shiftedRest(c.rest(after: e))
            // Tour 1 = mise en route : ses efforts restent ceux du plan (sauf s'il n'y en a qu'un).
            if shift < 0 || ((round > 1 || rounds == 1) && !isStrength(e, plan: plan)) {
                if let from = surgeFrom, round >= from, canSurge(e, plan: plan) {
                    e.notes = [surge, e.notes].compactMap { $0 }.joined(separator: ". ")
                }
                e.durationSec = (e.durationSec ?? plan) + shift
                if let d = e.noEquipment?.durationSec { e.noEquipment?.durationSec = d + shift }
            }
            if let r = e.noEquipment?.restSec { e.noEquipment?.restSec = shiftedRest(r) }
            return e
        }
        c.exercises = c.exercises.map { e in
            let list = (1...rounds).map { shifted(e.forRound($0), round: $0) }
            var first = list[0]
            if rounds > 1 { first.perRound = list }
            return first
        }
        c.workSec += shift
        c.restSec -= shift
        c.roundRestSec = c.roundRestSec.map { max(0, $0 - shift) }
        var copy = s
        copy.circuit = c
        copy.coachNote = note
        copy.notes = [advice(level: level, rounds: rounds, atMax: atMax, chained: chained),
                      s.notes?.replacingOccurrences(of: SessionBuilder.martialNote, with: SessionBuilder.adjustedMartialNote)
                        .replacingOccurrences(of: SessionBuilder.oldMartialNote, with: SessionBuilder.oldAdjustedMartialNote)]
            .compactMap { $0 }.joined(separator: "\n")
        return copy
    }

    private static let advicePrefix = "Repos de "

    /// Consignes de cran retirées : une autre règle (récupération, durée du jour) réécrit le circuit, elles seraient fausses.
    static func withoutAdvice(_ s: PlannedSession) -> PlannedSession {
        guard s.type == .circuit, var c = s.circuit, notes.contains(s.coachNote ?? "") else { return s }
        func cleaned(_ e: Exercise) -> Exercise {
            var e = e
            if let n = e.notes, n.hasPrefix(surge) {
                let rest = n.dropFirst(surge.count).drop { $0 == "." || $0 == " " }
                e.notes = rest.isEmpty ? nil : String(rest)
            }
            e.perRound = e.perRound?.map(cleaned)
            return e
        }
        c.exercises = c.exercises.map(cleaned)
        var copy = s
        copy.circuit = c
        let kept = (s.notes ?? "").components(separatedBy: "\n").filter { !$0.hasPrefix(advicePrefix) }.joined(separator: "\n")
        copy.notes = kept.isEmpty ? nil : kept
        return copy
    }

    /// Consigne de la séance, avec les vrais chiffres.
    static func advice(level: Int, rounds: Int, atMax: Bool, chained: Bool = false) -> String {
        let rest = planRestSec - min(level, 1) * stepSec
        var parts = [level < 0
            ? advicePrefix + "\(rest) s au lieu de \(planRestSec) s, et \(-level * stepSec) s d'effort en moins \(chained ? "aux abdos et au renfo, avec \(-2 * level * stepSec) s pour souffler après le cardio et le sac" : "à chaque atelier"). Finis tous les tours sans t'écrouler."
            : advicePrefix + "\(rest) s au lieu de \(planRestSec) s, et \(stepSec) s d'effort en plus \(chained ? "aux abdos et au renfo" : "au cardio, au sac et aux abdos")"
                + (rounds > 1 ? " après un tour 1 tranquille." : ".")]
        if let from = firstSurgeRound(level: level, rounds: rounds) {
            let late = rounds - from + 1
            let when = level > 2 ? surgePrefix : lateSurgePrefix + (late > 1 ? "aux \(late) derniers tours, " : "au dernier tour, ")
            parts.append(when + "au cardio et au sac : \(surge) (pas sur les sauts ; sur tapis, seulement si tu peux changer d'allure sans risque).")
        }
        if atMax { parts.append("Dernier niveau réussi : vise plus de coups et de répétitions, sans perdre la technique.") }
        return parts.joined(separator: " ")
    }

    /// Semaine allégée ou affûtage : moins de 90 % du temps prévu la semaine d'avant, tous types compris.
    /// `sessions` : avec les séances supprimées un jour « pas dispo » (`counting`), sinon une semaine amputée cacherait
    /// la semaine légère qui suit.
    static func isLighterWeek(_ sessions: [PlannedSession], week: DateInterval) -> Bool {
        func total(from: Date, to: Date) -> Double {
            sessions.filter { s in s.dayStart.map { $0 >= from && $0 < to } ?? false }.reduce(0) { sum, s in
                sum + (s.type == .run ? LoadPlanner.plannedRunMinutes(of: s) : LoadPlanner.minutes(of: s))
            }
        }
        let before = Calendar.current.date(byAdding: .day, value: -7, to: week.start) ?? week.start
        let previous = total(from: before, to: week.start)
        return previous > 0 && total(from: week.start, to: week.end) < previous * IntervalPlanner.lighterThanPreviousRatio
    }

    /// Séances du plan et celles supprimées un jour « pas dispo » (#232), sans doublon si l'une est revenue.
    static func counting(_ dropped: [PlannedSession], in sessions: [PlannedSession]) -> [PlannedSession] {
        let present = Set(sessions.map(\.id))
        return sessions + dropped.filter { !present.contains($0.id) }
    }

    /// Circuits à venir de la semaine, réécrits (id → nouvelle version). `sessions` : le plan avec les changements déjà
    /// décidés par les autres règles.
    static func adjusted(sessions: [PlannedSession], history: [CircuitResult], noIncrease: Bool,
                         isDone: (String) -> Bool, declined: Set<String>, week: DateInterval, firstDay: Date,
                         untouchable: Set<String>, dropped: [PlannedSession] = [],
                         now: Date) -> [String: PlannedSession] {
        guard let wanted = next(history, noIncrease: noIncrease, now: now), wanted.level != 0,
              wanted.level < 0 || !isLighterWeek(counting(dropped, in: sessions), week: week) else { return [:] }
        let last = history.filter { $0.date < now }.max { $0.date < $1.date }
        var changed: [String: PlannedSession] = [:]
        for s in sessions {
            guard let day = s.dayStart, day >= firstDay, day >= week.start, day < week.end, !isDone(s.id),
                  !declined.contains(s.id), !untouchable.contains(s.id), !s.isGenerated, s.coachNote == nil,
                  level(of: s) == 0 else { continue }
            let top = maxLevel(rounds: s.circuit?.rounds ?? 1)
            // Premier circuit au nouveau format (#49), déjà plus dense : le niveau ne monte pas en même temps.
            let firstChained = last?.chained == false && s.circuit.map(isChained) ?? false
            let target = firstChained ? min(wanted.level, last?.level ?? 0) : wanted.level
            guard target != 0 else { continue }
            let rises = wanted.rises && target == wanted.level
            let atMax = rises && target > top
            let note = atMax ? maxNote : target < 0 ? (rises ? sameNote : downNote) : rises ? upNote : sameNote
            changed[s.id] = rewritten(s, level: min(target, top), note: note, atMax: atMax)
        }
        return changed
    }
}
