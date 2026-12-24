// DayOffPlanner.swift — « Pas dispo ce jour-là » ou « Autre sport » : le jour est libéré, la semaine s'arrange (#232).
// Fonctions pures, une règle = un test (DayOffPlannerTests). Règles et valeurs : issue #232 (décisions par défaut).
//
// - Ordre pour recaser : séance test, sortie longue, séance dure (fractionné, escaliers, circuit), renfo, footing.
// - Même semaine seulement, à partir d'aujourd'hui, un jour d'entraînement, jamais deux séances le même jour.
//   Le jour le plus proche d'abord ; à égalité, après plutôt qu'avant.
// - Une séance dure ou longue : pas de jour dur la veille ni le lendemain. Un renfo : jamais trois jours durs de
//   suite, pas la veille d'un circuit, ni (s'il charge les jambes) collé à une séance clé. (Règles de #44.)
// - Pas de place : une séance test, longue ou dure prend le jour d'un footing, sinon d'un renfo. Celui-ci va sur un
//   autre jour libre, sinon il est supprimé. Sinon, la séance elle-même est supprimée, et le coach le dit.
// - Cours collectif : son jour et son heure ne changent pas, il est supprimé.
// - Autre sport dur : ce jour compte comme un jour dur, et la séance dure ou longue du lendemain est allégée (−30 %).
//   Autre sport léger : rien de plus.
// - Sortie longue supprimée : les suivantes repartent de sa durée (+10 % par semaine au plus).
// - Jamais touchées : séances faites, en cours, générées à la demande. Tout s'annule en une fois.

import Foundation

/// Un jour où l'utilisateur ne suit pas le plan.
struct DayOff: Codable, Hashable {
    enum Reason: String, Codable, CaseIterable { case unavailable, easySport, hardSport }
    /// Jour (« 2030-01-08 »).
    var date: String
    var reason: Reason
}

/// Un jour libéré et ce qui a changé, pour l'afficher et l'annuler.
struct DayOffChange: Codable, Hashable {
    var dayOff: DayOff
    /// Séances touchées, telles qu'elles étaient.
    var before: [PlannedSession] = []
    /// Les mêmes après le changement ; une séance absente d'ici est supprimée.
    var after: [PlannedSession] = []

    private func version(_ id: String) -> PlannedSession? { after.first { $0.id == id } }

    var moved: [PlannedSession] {
        before.compactMap { b in version(b.id).flatMap { $0.date == b.date ? nil : $0 } }
    }
    var dropped: [PlannedSession] { before.filter { version($0.id) == nil } }
    var lightened: [PlannedSession] {
        before.compactMap { b in version(b.id).flatMap { $0.date == b.date ? $0 : nil } }
    }
}

struct DayOffPlanner {
    var trainingDays: Set<Int>
    var gymDays: Set<Int> = []
    /// Jour du cours collectif (1 = lundi) : le circuit de ce jour-là ne se déplace pas.
    var classDay: Int?
    var isDone: (String) -> Bool
    /// Autres jours déjà libérés : jamais choisis, un sport dur y compte comme un jour dur.
    var others: [DayOff] = []

    static let sportNote = "Allégée par le coach (autre sport la veille)"
    static let longRunNote = "Allégée par le coach (sortie longue supprimée)"

    private var cal: Calendar { PlanWeeks.calendar(timeZone: Calendar.current.timeZone) }

    /// Une séance que le coach peut bouger : à venir, pas faite, pas générée à la demande.
    func canMove(_ s: PlannedSession, today: Date) -> Bool {
        !isDone(s.id) && !s.isGenerated && (s.dayStart ?? .distantPast) >= today
    }

    private func isClass(_ s: PlannedSession) -> Bool {
        s.type == .circuit && classDay != nil && s.dayStart.map(TrainingDays.isoWeekday) == classDay
    }

    /// 0 = à recaser en premier.
    static func rank(_ s: PlannedSession) -> Int {
        if s.isAnyTest { return 0 }
        switch s.role {
        case .longRun: return 1
        case .quality: return 2
        case .strength: return 3
        case .easyRun: return 4
        }
    }

    /// Ce qui change dans le plan ; rien n'est encore enregistré.
    func plan(_ off: DayOff, sessions: [PlannedSession], now: Date = .now) -> DayOffChange {
        var change = DayOffChange(dayOff: off)
        let today = cal.startOfDay(for: now)
        guard let offDay = PlanDate.date(off.date).map({ cal.startOfDay(for: $0) }), offDay >= today,
              let week = cal.dateInterval(of: .weekOfYear, for: offDay) else { return change }
        let offs = others.filter { $0.date != off.date } + [off]
        let offKeys = Set(offs.map(\.date))
        let hardSportDays = Set(offs.filter { $0.reason == .hardSport }.map(\.date))
        var current = sessions
        var dropped: [PlannedSession] = []

        func shift(_ d: Date, _ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: d) ?? d }
        func onDay(_ d: Date, without id: String) -> [PlannedSession] {
            let key = Day.key(d)
            return current.filter { $0.date == key && $0.id != id }
        }
        func isHardDay(_ d: Date, without id: String) -> Bool {
            hardSportDays.contains(Day.key(d)) || onDay(d, without: id).contains { $0.countsAsHard || $0.isKey }
        }
        /// La séance peut-elle aller ce jour-là (sans compter la séance elle-même) ?
        func fits(_ s: PlannedSession, on day: Date) -> Bool {
            let before = shift(day, -1), after = shift(day, 1)
            switch s.role {
            case .easyRun: return true
            case .quality, .longRun: return !isHardDay(before, without: s.id) && !isHardDay(after, without: s.id)
            case .strength:
                let h = (-2...2).map { $0 == 0 || isHardDay(shift(day, $0), without: s.id) }
                if (h[0] && h[1]) || (h[1] && h[3]) || (h[3] && h[4]) { return false }
                if onDay(after, without: s.id).contains(where: { $0.type == .circuit }) { return false }
                return !(s.loadsLegs && (onDay(before, without: s.id) + onDay(after, without: s.id)).contains(where: \.isKey))
            }
        }
        /// Jours possibles de la semaine, du meilleur au moins bon.
        func candidates(for s: PlannedSession) -> [Date] {
            let origin = s.dayStart ?? offDay
            // À la salle : un autre jour de salle d'abord.
            let atGym = s.type != .run && gymDays.contains(TrainingDays.isoWeekday(origin))
            func key(_ d: Date) -> (Int, Double, Int) {
                (atGym && !gymDays.contains(TrainingDays.isoWeekday(d)) ? 1 : 0, abs(d.timeIntervalSince(origin)), d < origin ? 1 : 0)
            }
            return (0..<7).map { shift(week.start, $0) }
                .filter { d in
                    d >= today && !offKeys.contains(Day.key(d))
                        && (trainingDays.isEmpty || trainingDays.contains(TrainingDays.isoWeekday(d)))
                }
                .sorted { key($0) < key($1) }
        }
        func move(_ s: PlannedSession, to day: Date) {
            guard let i = current.firstIndex(where: { $0.id == s.id }) else { return }
            current[i].date = Day.key(day)
            if current[i].originalDate == nil { current[i].originalDate = s.date }
            if current[i].originalDate == current[i].date { current[i].originalDate = nil }
        }
        func drop(_ s: PlannedSession) {
            current.removeAll { $0.id == s.id }
            dropped.append(s)
        }
        func freeDay(for s: PlannedSession) -> Date? {
            candidates(for: s).first { onDay($0, without: s.id).isEmpty && fits(s, on: $0) }
        }
        /// Prend le jour d'une séance moins importante, qui va ailleurs ou disparaît.
        func takeAPlace(_ s: PlannedSession) -> Bool {
            for victimRank in [4, 3] {
                for day in candidates(for: s) {
                    let there = onDay(day, without: s.id)
                    guard there.count == 1, let victim = there.first, Self.rank(victim) == victimRank,
                          canMove(victim, today: today), victim.coachNote == nil || victim.isFreeForCoach else { continue }
                    let saved = current
                    current.removeAll { $0.id == victim.id }
                    guard fits(s, on: day) else { current = saved; continue }
                    current = saved
                    move(s, to: day)
                    if let other = freeDay(for: victim) { move(victim, to: other) } else { drop(victim) }
                    return true
                }
            }
            return false
        }

        let toMove = current.filter { $0.date == off.date && canMove($0, today: today) }
            .enumerated().sorted { (Self.rank($0.element), $0.offset) < (Self.rank($1.element), $1.offset) }.map(\.element)
        for s in toMove {
            if isClass(s) {
                drop(s)
            } else if let day = freeDay(for: s) {
                move(s, to: day)
            } else if Self.rank(s) > 2 || !takeAPlace(s) {
                drop(s)
            }
        }

        // Lendemain d'un autre sport dur : séance dure ou longue allégée.
        if off.reason == .hardSport {
            let next = Day.key(shift(offDay, 1))
            for i in current.indices where current[i].date == next && canMove(current[i], today: today)
                && (current[i].countsAsHard || current[i].isKey) && current[i].isFreeForCoach {
                current[i] = current[i].lightened(note: Self.sportNote)
            }
        }
        // Sortie longue supprimée : les suivantes ne font pas de bond.
        for s in dropped where s.role == .longRun {
            guard let minutes = s.plannedMinutes, let day = s.dayStart else { continue }
            let capped = ReplacementPlanner.capLongRuns(after: day, startingAt: minutes, sessions: current,
                                                        isDone: isDone, note: Self.longRunNote)
            for i in current.indices {
                if let new = capped[current[i].id], current[i].isFreeForCoach { current[i] = new }
            }
        }

        let result = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for s in sessions where result[s.id] != s {
            change.before.append(s)
            if let new = result[s.id] { change.after.append(new) }
        }
        return change
    }

    // MARK: Appliquer / annuler

    static func apply(_ change: DayOffChange, to plan: TrainingPlan) -> TrainingPlan {
        var copy = plan
        let after = Dictionary(change.after.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let gone = Set(change.dropped.map(\.id))
        copy.sessions = copy.sessions.filter { !gone.contains($0.id) }.map { after[$0.id] ?? $0 }
        copy.sessions.sort { ($0.date, $0.time ?? "") < ($1.date, $1.time ?? "") }
        return copy
    }

    /// Remet comme avant ce qui n'a pas été changé ensuite : une séance faite ou modifiée depuis reste telle quelle.
    static func undo(_ change: DayOffChange, in plan: TrainingPlan, isDone: (String) -> Bool) -> TrainingPlan {
        var copy = plan
        for b in change.before where !isDone(b.id) {
            let i = copy.sessions.firstIndex { $0.id == b.id }
            if let new = change.after.first(where: { $0.id == b.id }) {
                guard let i else { continue }
                if copy.sessions[i] == new {
                    copy.sessions[i] = b
                } else if new.date != b.date, copy.sessions[i].date == new.date {
                    // Contenu changé depuis (charge du lundi…) : elle retrouve seulement son jour.
                    copy.sessions[i].date = b.date
                    copy.sessions[i].originalDate = b.originalDate
                }
            } else if i == nil {
                copy.sessions.append(b)
            }
        }
        copy.sessions.sort { ($0.date, $0.time ?? "") < ($1.date, $1.time ?? "") }
        return copy
    }

    // MARK: Phrases

    /// Ce qui arrive à une séance : « Fractionné 6×400 m : samedi au lieu de jeudi ».
    static func line(_ b: PlannedSession, in change: DayOffChange) -> String {
        guard let new = change.after.first(where: { $0.id == b.id }) else {
            return "\(b.title) : supprimée, pas de jour qui convient cette semaine"
        }
        if new.date != b.date {
            return "\(b.title) : \(ReplacementPlanner.dayLabel(new.date)) au lieu de \(ReplacementPlanner.dayLabel(b.date))"
        }
        return "\(b.title), \(ReplacementPlanner.dayLabel(b.date)) : allégée"
    }
}
