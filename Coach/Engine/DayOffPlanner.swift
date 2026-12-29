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
// - Une séance rapide ne va jamais un jour calme (#292).
// - Cours collectif : son jour et son heure ne changent pas, il est supprimé.
// - Autre sport dur : ce jour compte comme un jour dur, et la séance dure ou longue du lendemain est allégée (−30 %).
//   Autre sport léger : rien de plus.
// - Sortie longue supprimée : les suivantes repartent de sa durée (+10 % par semaine au plus).
//   ou de la plus longue course des 30 derniers jours, si elle est plus longue.
// - Avant une course : rien après l'avant-veille, rien de dur ou long dans les 3 derniers jours, pas de test 3 km dans
//   les 10 derniers. Aujourd'hui après midi : seulement une séance dont l'heure est encore à venir.
// - Un autre sport dur vraiment fait compte comme un jour dur. S'il a finalement été noté facile ou modéré, la séance du
//   lendemain retrouve son contenu.
// - Jamais touchées : séances faites, en cours, générées à la demande.
// - Annuler ou changer un jour : les jours libérés après lui sont défaits du dernier au premier, puis refaits.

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
    /// Cours collectifs supprimés : leur jour ne change jamais.
    var classes: Set<String> = []

    private func version(_ id: String) -> PlannedSession? { after.first { $0.id == id } }

    var moved: [PlannedSession] {
        before.compactMap { b in version(b.id).flatMap { $0.date == b.date ? nil : $0 } }
    }
    /// Où finit chaque séance touchée ("" : supprimée).
    var outcome: [String: String] {
        Dictionary(before.map { ($0.id, version($0.id)?.date ?? "") }, uniquingKeysWith: { a, _ in a })
    }
    var dropped: [PlannedSession] { before.filter { version($0.id) == nil } }
    var lightened: [PlannedSession] {
        before.compactMap { b in version(b.id).flatMap { $0.date == b.date ? $0 : nil } }
    }
}

struct DayOffPlanner {
    var trainingDays: Set<Int>
    var gymDays: Set<Int> = []
    /// Jours calmes (#292) : jamais de séance rapide.
    var calmDays: Set<Int> = []
    /// Jour du cours collectif (1 = lundi) : le circuit de ce jour-là ne se déplace pas.
    var classDay: Int?
    var isDone: (String) -> Bool
    /// Autres jours déjà libérés : jamais choisis, un sport dur y compte comme un jour dur.
    var others: [DayOff] = []
    /// Dates des objectifs (course, événement).
    var goals: [Date] = []
    /// Courses officielles à venir (#177).
    var races: [PlanRace] = []
    /// Jours où un autre sport dur a vraiment été fait (« 2030-01-08 »).
    var hardSportDone: Set<String> = []
    /// Séances déjà placées aujourd'hui : elles y restent après midi, quand la semaine est recalculée.
    var alreadyToday: Set<String> = []
    /// Plus longue course des 30 derniers jours, en minutes.
    var longestRun: Double?

    static let sportNote = "Allégée par le coach (autre sport la veille)"
    static let longRunNote = "Allégée par le coach (sortie longue supprimée)"

    private var cal: Calendar { PlanWeeks.calendar(timeZone: Calendar.current.timeZone) }

    /// Une séance que le coach peut bouger : à venir, pas faite, pas générée à la demande.
    func canMove(_ s: PlannedSession, today: Date) -> Bool {
        !isDone(s.id) && !s.isGenerated && (s.dayStart ?? .distantPast) >= today
    }

    func isClass(_ s: PlannedSession) -> Bool {
        s.type == .circuit && classDay != nil && s.dayStart.map(TrainingDays.isoWeekday) == classDay
    }

    /// Sortie longue, même avec un bloc plus rapide (lue comme une séance dure par `role`).
    static func isLongRun(_ s: PlannedSession) -> Bool {
        s.role == .longRun || (s.type == .run && SessionBuilder.folded(s.title).contains("sortie longue"))
    }

    /// Ce jour est-il permis si près d'une course ?
    func allowedBeforeGoal(_ s: PlannedSession, on day: Date) -> Bool {
        if s.type == .run && s.isAnyTest && RunTest.nearGoal(day, goals: goals + races.compactMap(\.day), cal: cal) { return false }
        if nearRace(s, on: day) { return false }
        return goals.map { cal.startOfDay(for: $0) }.filter { $0 >= day }.allSatisfy { goal in
            guard day <= PlanCalendar.lastTrainingDay(before: goal) else { return false }
            let left = cal.dateComponents([.day], from: day, to: goal).day ?? 99
            return left > PlanGenerator.easyDaysBeforeEvent || !(s.countsAsHard || s.isKey || s.isAnyTest)
        }
    }

    private func nearRace(_ s: PlannedSession, on day: Date) -> Bool { races.contains { $0.blocks(s, on: day) } }

    /// Pourquoi une séance serait mal placée un jour (règles de #44) : les mêmes pour « Pas dispo » et pour un
    /// déplacement choisi dans la conversation (#233).
    enum Conflict: Equatable {
        /// Un autre sport dur déjà fait ce jour-là.
        case hardSport
        /// Un jour calme choisi dans « Tes jours » (#292).
        case calmDay
        case hardBefore, hardAfter, threeHardDays, beforeCircuit, legsNearKey, nearGoal, nearRace
        /// Seulement un conseil avant un déplacement choisi à la main.
        case secondLongRun, noRestDay
        /// Cours à jour fixe (1 = lundi) : il n'a pas lieu un autre jour.
        case classElsewhere(Int)

        var advice: String {
            switch self {
            case .hardSport: return "Tu as déjà fait un sport dur ce jour-là."
            case .calmDay: return "C'est un de tes jours calmes."
            case .hardBefore: return "La veille est déjà dure."
            case .hardAfter: return "Le lendemain est déjà dur."
            case .threeHardDays: return "Ça ferait trois jours durs de suite."
            case .beforeCircuit: return "Le lendemain, tu as déjà un circuit."
            case .legsNearKey: return "Tes jambes travaillent déjà dur juste à côté."
            case .nearGoal: return "C'est trop près de ton objectif."
            case .nearRace: return "C'est trop près de ta course officielle."
            case .secondLongRun: return "Tu as déjà une sortie longue cette semaine-là."
            case .noRestDay: return "Il ne te resterait plus de jour de repos cette semaine-là."
            case .classElsewhere(let day): return "Ton cours a lieu le \(TrainingDays.names[day - 1])."
            }
        }
    }

    /// nil : la séance va bien ce jour-là. `sessions` : le plan, la séance elle-même est ignorée.
    func conflict(_ s: PlannedSession, on day: Date, in sessions: [PlannedSession], hardSportDays: Set<String>) -> Conflict? {
        // La récupération d'abord : c'est elle qu'il faut dire quand les deux clochent.
        recoveryConflict(s, on: day, in: sessions, hardSportDays: hardSportDays)
            ?? (s.needsPerformDay && !isClass(s) && calmDays.contains(TrainingDays.isoWeekday(day)) ? .calmDay : nil)
    }

    private func recoveryConflict(_ s: PlannedSession, on day: Date, in sessions: [PlannedSession], hardSportDays: Set<String>) -> Conflict? {
        func shift(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: day) ?? day }
        func onDay(_ d: Date) -> [PlannedSession] {
            let key = Day.key(d)
            return sessions.filter { $0.date == key && $0.id != s.id }
        }
        func isHardDay(_ d: Date) -> Bool {
            hardSportDays.contains(Day.key(d)) || onDay(d).contains { $0.countsAsHard || $0.isKey }
        }
        // Un autre sport dur a déjà été fait ce jour-là : rien de dur ni de long par-dessus.
        if s.role != .easyRun && hardSportDone.contains(Day.key(day)) { return .hardSport }
        switch s.role {
        case .easyRun: return nil
        case .quality, .longRun:
            if isHardDay(shift(-1)) { return .hardBefore }
            return isHardDay(shift(1)) ? .hardAfter : nil
        case .strength:
            let h = (-2...2).map { $0 == 0 || isHardDay(shift($0)) }
            if (h[0] && h[1]) || (h[1] && h[3]) || (h[3] && h[4]) { return .threeHardDays }
            if onDay(shift(1)).contains(where: { $0.type == .circuit }) { return .beforeCircuit }
            return s.loadsLegs && (onDay(shift(-1)) + onDay(shift(1))).contains(where: \.isKey) ? .legsNearKey : nil
        }
    }

    /// Conseil avant de mettre une séance un jour choisi à la main : jamais un refus. nil : rien à dire.
    func advice(moving s: PlannedSession, to date: String, in sessions: [PlannedSession]) -> String? {
        concern(moving: s, to: date, in: sessions)?.advice
    }

    /// Deux jours échangés (`first` contre `second`) : ce qui cloche à l'arrivée. Une gêne que ce jour avait déjà avant
    /// (lendemain dur) n'est pas de son fait.
    func advice(swapping first: [PlannedSession], with second: [PlannedSession], in before: [PlannedSession]) -> [String] {
        guard let a = first.first?.date, let b = second.first?.date else { return [] }
        let toB = Set(first.map(\.id)), toA = Set(second.map(\.id))
        let after = before.map { s in
            var s = s
            if toB.contains(s.id) { s.date = b } else if toA.contains(s.id) { s.date = a }
            return s
        }
        var said: [String] = []
        for (arriving, leaving, day) in [(second, first, a), (first, second, b)] {
            let known = leaving.compactMap { concern(moving: $0, to: day, in: before) }
            for s in arriving {
                guard let new = concern(moving: s, to: day, in: after), !known.contains(new), !said.contains(new.advice),
                      // Un échange n'occupe aucun jour de plus ; dans la même semaine, elle avait déjà ses deux sorties longues.
                      new != .noRestDay,
                      new != .secondLongRun || !isSameWeek(a, b) else { continue }
                said.append(new.advice)
            }
        }
        return said
    }

    private func isSameWeek(_ a: String, _ b: String) -> Bool {
        guard let a = PlanDate.date(a), let b = PlanDate.date(b) else { return false }
        return cal.isDate(a, equalTo: b, toGranularity: .weekOfYear)
    }

    func concern(moving s: PlannedSession, to date: String, in sessions: [PlannedSession]) -> Conflict? {
        guard let day = PlanDate.date(date).map({ cal.startOfDay(for: $0) }) else { return nil }
        if isClass(s), let classDay, TrainingDays.isoWeekday(day) != classDay { return .classElsewhere(classDay) }
        if nearRace(s, on: day) { return .nearRace }
        if !allowedBeforeGoal(s, on: day) { return .nearGoal }
        let hard = hardSportDone.union(others.filter { $0.reason == .hardSport }.map(\.date))
        return conflict(s, on: day, in: sessions, hardSportDays: hard) ?? weekConflict(s, on: day, in: sessions)
    }

    /// La semaine d'arrivée : pas deux sorties longues, et toujours un jour de repos.
    private func weekConflict(_ s: PlannedSession, on day: Date, in sessions: [PlannedSession]) -> Conflict? {
        guard let week = cal.dateInterval(of: .weekOfYear, for: day) else { return nil }
        let others = sessions.filter { o in o.id != s.id && (o.dayStart.map { $0 >= week.start && $0 < week.end } ?? false) }
        if Self.isLongRun(s), others.contains(where: Self.isLongRun) { return .secondLongRun }
        return Set(others.map(\.date) + [Day.key(day)]).count >= 7 ? .noRestDay : nil
    }

    /// 0 = à recaser en premier.
    static func rank(_ s: PlannedSession) -> Int {
        if s.isAnyTest { return 0 }
        if isLongRun(s) { return 1 }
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
        let hardSportDays = hardSportDone.union(offs.filter { $0.reason == .hardSport }.map(\.date))
        var current = sessions
        var dropped: [PlannedSession] = []
        // Séances du jour libéré pas encore recasées : elles vont partir, elles ne comptent pas comme voisines.
        var waiting: Set<String> = []

        func shift(_ d: Date, _ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: d) ?? d }
        func onDay(_ d: Date, without id: String) -> [PlannedSession] {
            let key = Day.key(d)
            return current.filter { $0.date == key && $0.id != id && !waiting.contains($0.id) }
        }
        /// La séance peut-elle aller ce jour-là (sans compter la séance elle-même) ?
        func fits(_ s: PlannedSession, on day: Date) -> Bool {
            conflict(s, on: day, in: current.filter { !waiting.contains($0.id) }, hardSportDays: hardSportDays) == nil
        }
        /// Jours possibles de la semaine, du meilleur au moins bon.
        func candidates(for s: PlannedSession) -> [Date] {
            let origin = s.dayStart ?? offDay
            // Aujourd'hui après midi : seulement si l'heure prévue de la séance est encore à venir.
            let afternoon = cal.component(.hour, from: now) >= 12
            func stillPossible(_ d: Date) -> Bool {
                guard d == today, afternoon, !alreadyToday.contains(s.id) else { return true }
                var moved = s
                moved.date = Day.key(d)
                return s.time != nil && (moved.startDate ?? .distantPast) > now
            }
            // À la salle : un autre jour de salle d'abord.
            let atGym = s.type != .run && gymDays.contains(TrainingDays.isoWeekday(origin))
            func key(_ d: Date) -> (Int, Double, Int) {
                (atGym && !gymDays.contains(TrainingDays.isoWeekday(d)) ? 1 : 0, abs(d.timeIntervalSince(origin)), d < origin ? 1 : 0)
            }
            return (0..<7).map { shift(week.start, $0) }
                .filter { d in
                    d >= today && !offKeys.contains(Day.key(d)) && stillPossible(d) && allowedBeforeGoal(s, on: d)
                        && (trainingDays.isEmpty || trainingDays.contains(TrainingDays.isoWeekday(d)))
                }
                .sorted { key($0) < key($1) }
        }
        func move(_ s: PlannedSession, to day: Date) {
            guard let i = current.firstIndex(where: { $0.id == s.id }) else { return }
            current[i].date = Day.key(day)
            // Séance de salle un jour sans salle : sa version sans matériel, comme « Adapter ».
            if s.type != .run, let origin = s.dayStart, gymDays.contains(TrainingDays.isoWeekday(origin)),
               !gymDays.contains(TrainingDays.isoWeekday(day)) {
                current[i].equipment = "none"
            }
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
        waiting = Set(toMove.map(\.id))
        for s in toMove {
            waiting.remove(s.id)
            if isClass(s) {
                drop(s)
                change.classes.insert(s.id)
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
        for s in dropped where Self.isLongRun(s) {
            guard let minutes = s.plannedMinutes, let day = s.dayStart else { continue }
            let capped = ReplacementPlanner.capLongRuns(after: day, startingAt: max(minutes, Int(longestRun ?? 0)), sessions: current,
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

    /// Remet comme avant ce qui n'a pas été changé ensuite : une séance faite, en cours (`isLocked`) ou modifiée depuis
    /// reste telle quelle. Rien ne revient à une date passée, ni sur le jour d'une séance faite qui avait pris sa place.
    /// `allows` : après un recalcul, seulement les séances gardées telles quelles.
    static func undo(_ change: DayOffChange, in plan: TrainingPlan, isLocked: (String) -> Bool, now: Date = .now,
                     allows: (PlannedSession) -> Bool = { _ in true }) -> TrainingPlan {
        var copy = plan
        let today = Day.key(now)
        let staying = Self.staying(change, isLocked: isLocked, today: today)
        let taken = Set(copy.sessions.filter { staying.contains($0.id) }.map(\.date))
        for b in change.before where !isLocked(b.id) && b.date >= today && !taken.contains(b.date) && allows(b) {
            let i = copy.sessions.firstIndex { $0.id == b.id }
            if let new = change.after.first(where: { $0.id == b.id }) {
                guard let i else { continue }
                if copy.sessions[i] == new {
                    copy.sessions[i] = b
                } else if new.date != b.date, copy.sessions[i].date == new.date {
                    // Contenu changé depuis (charge du lundi…) : elle retrouve seulement son jour.
                    copy.sessions[i].date = b.date
                    copy.sessions[i].originalDate = b.originalDate
                    if copy.sessions[i].equipment == new.equipment { copy.sessions[i].equipment = b.equipment }
                }
            } else if i == nil {
                copy.sessions.append(b)
            }
        }
        copy.sessions.sort { ($0.date, $0.time ?? "") < ($1.date, $1.time ?? "") }
        return copy
    }

    /// Séances déplacées qui gardent leur nouveau jour : faites, en cours, ou prévues au départ un jour déjà passé.
    private static func staying(_ change: DayOffChange, isLocked: (String) -> Bool, today: String) -> Set<String> {
        let past = Set(change.before.filter { $0.date < today }.map(\.id))
        return Set(change.moved.map(\.id).filter { isLocked($0) || past.contains($0) })
    }

    /// Reste-t-il quelque chose à annuler ? Le jour lui-même, ou une séance touchée encore à venir.
    static func canUndo(_ change: DayOffChange, isLocked: (String) -> Bool, now: Date = .now) -> Bool {
        let today = Day.key(now)
        let staying = staying(change, isLocked: isLocked, today: today)
        let taken = Set(change.after.filter { staying.contains($0.id) }.map(\.date))
        return change.dayOff.date >= today
            || change.before.contains { !isLocked($0.id) && $0.date >= today && !taken.contains($0.date) }
    }

    // MARK: Plusieurs jours libérés

    struct Edited {
        var plan: TrainingPlan
        /// Jours libérés, dans l'ordre où ils ont été appliqués.
        var changes: [DayOffChange]
        /// Ce que change le jour demandé.
        var change: DayOffChange
        /// Un autre jour déjà libéré est arrangé autrement.
        var rearrangesOthers = false
    }

    /// Libère un jour, change sa raison, ou l'annule (`new` nil). Chaque changement est posé sur le précédent : les jours
    /// libérés après lui sont défaits du dernier au premier, puis refaits dans le même ordre.
    func edit(_ date: String, to new: DayOff?, in plan: TrainingPlan, changes: [DayOffChange], now: Date = .now) -> Edited {
        let today = Day.key(now)
        var current = plan
        var kept = changes
        var queue: [DayOff] = []
        if let index = changes.firstIndex(where: { $0.dayOff.date == date }) {
            // Un jour déjà passé n'est pas refait.
            let later = changes[(index + 1)...].filter { $0.dayOff.date >= today }
            for c in later.reversed() + [changes[index]] { current = Self.undo(c, in: current, isLocked: isDone, now: now) }
            let undone = Set(later.map(\.dayOff.date) + [date])
            kept.removeAll { undone.contains($0.dayOff.date) }
            queue = later.map(\.dayOff)
        }
        if let new { queue.insert(new, at: 0) }
        let replayed = replay(queue, on: current, after: kept, now: now)
        return Edited(plan: replayed.plan, changes: kept + replayed.changes,
                      change: replayed.changes.first { $0.dayOff.date == date } ?? DayOffChange(dayOff: new ?? DayOff(date: date, reason: .unavailable)),
                      rearrangesOthers: replayed.changes.contains { c in
                          // Seulement ce qui se voit : une séance sur un autre jour, ou supprimée.
                          c.dayOff.date != date && changes.first { $0.dayOff.date == c.dayOff.date }?.outcome != c.outcome
                      })
    }

    /// Applique des jours libérés l'un après l'autre ; aucun n'envoie une séance sur le jour d'un autre.
    func replay(_ offs: [DayOff], on plan: TrainingPlan, after kept: [DayOffChange], now: Date = .now)
        -> (plan: TrainingPlan, changes: [DayOffChange]) {
        var planner = self
        planner.others = kept.map(\.dayOff) + offs
        var current = plan
        let changes = offs.map { off -> DayOffChange in
            let c = planner.plan(off, sessions: current.sessions, now: now)
            current = Self.apply(c, to: current)
            return c
        }
        return (current, changes)
    }

    /// Plan recalculé : les séances gardées telles quelles reprennent leur place d'avant les jours libérés à venir, qui
    /// seront refaits ensuite. Une semaine refaite par le moteur a déjà toutes ses séances : rien n'y revient.
    static func unwound(_ plan: TrainingPlan, changes: [DayOffChange], keptIds: Set<String>, isLocked: (String) -> Bool,
                        now: Date = .now) -> TrainingPlan {
        let cal = PlanWeeks.calendar(timeZone: Calendar.current.timeZone)
        func week(_ s: PlannedSession) -> Date? { s.dayStart.flatMap { cal.dateInterval(of: .weekOfYear, for: $0)?.start } }
        let remade = Set(plan.sessions.filter { !keptIds.contains($0.id) }.compactMap(week))
        let today = Day.key(now)
        // Avancée puis pas faite : gardée parce que passée, le moteur a déjà refait sa semaine.
        let missed = Set(plan.sessions.filter { $0.date < today }.map(\.id))
        var current = plan
        for c in changes.reversed() where c.dayOff.date >= today {
            current = undo(c, in: current, isLocked: isLocked, now: now) { b in
                let isRemade = week(b).map { remade.contains($0) } ?? true
                return isRemade ? keptIds.contains(b.id) && !missed.contains(b.id)
                    : keptIds.contains(b.id) || c.dropped.contains { $0.id == b.id }
            }
        }
        return current
    }

    /// Date d'une séance avant les jours libérés à venir : la place que le moteur lui redonnera.
    static func plannedDate(_ id: String, date: String, changes: [DayOffChange], now: Date = .now) -> String {
        changes.reversed().filter { $0.dayOff.date >= Day.key(now) }.reduce(date) { current, c in
            guard c.moved.contains(where: { $0.id == id && $0.date == current }) else { return current }
            return c.before.first { $0.id == id }?.date ?? current
        }
    }

    /// Sport annoncé dur, finalement noté facile ou modéré : la séance du lendemain retrouve son contenu.
    static func settled(_ changes: [DayOffChange], in plan: TrainingPlan, easyDays: Set<String>,
                        isLocked: (String) -> Bool) -> (plan: TrainingPlan, changes: [DayOffChange]) {
        var current = plan
        let updated = changes.map { change -> DayOffChange in
            guard change.dayOff.reason == .hardSport, easyDays.contains(change.dayOff.date) else { return change }
            var c = change
            c.dayOff.reason = .easySport
            for (j, new) in change.after.enumerated() where new.coachNote == sportNote && !isLocked(new.id) {
                guard let b = change.before.first(where: { $0.id == new.id }),
                      let i = current.sessions.firstIndex(where: { $0.id == new.id && $0.coachNote == sportNote }) else { continue }
                // Le jour ne change pas : seulement le contenu.
                var full = b
                full.date = current.sessions[i].date
                full.originalDate = current.sessions[i].originalDate
                current.sessions[i] = full
                c.after[j] = full
            }
            // Redevenue comme prévue : plus rien à dire ni à annuler pour elle.
            let same = Set(c.after.filter { c.before.contains($0) }.map(\.id))
            c.before.removeAll { same.contains($0.id) }
            c.after.removeAll { same.contains($0.id) }
            return c
        }
        return (current, updated)
    }

    // MARK: Phrases

    /// Ce qui arrive à une séance : « Fractionné 6×400 m : samedi au lieu de jeudi ».
    static func line(_ b: PlannedSession, in change: DayOffChange) -> String {
        guard let new = change.after.first(where: { $0.id == b.id }) else {
            if change.classes.contains(b.id) { return "\(b.title) : supprimé cette semaine, le cours garde son jour" }
            return "\(b.title) : supprimée, aucun jour possible"
        }
        if new.date != b.date {
            return "\(b.title) : \(ReplacementPlanner.dayLabel(new.date)) au lieu de \(ReplacementPlanner.dayLabel(b.date))"
                + (new.coachNote != nil && new.coachNote != b.coachNote ? ", allégée" : "")
        }
        return "\(b.title), \(ReplacementPlanner.dayLabel(b.date)) : allégée"
    }
}
