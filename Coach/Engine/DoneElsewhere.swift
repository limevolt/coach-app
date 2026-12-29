// DoneElsewhere.swift — une séance lancée un autre jour que prévu (#286) : elle compte pour le jour où elle est faite, et le
// coach s'occupe du reste. Fonctions pures, une règle = un test (DoneElsewhereTests).
//
// - Rien ne bouge avant la fin : lancée puis abandonnée, elle garde son jour.
// - La séance qui était prévue ce jour-là prend le jour libéré si les règles de placement le permettent ; sinon un autre jour
//   (libre, ou celui d'un footing) de sa semaine ou de celle du jour libéré ; sinon le jour libéré, allégée. Un cours garde son
//   jour. Une grosse séance n'entre pas entière dans une semaine allégée. Rien n'est jamais supprimé.
// - Grosse séance faite : si le lendemain est gros aussi, il change de jour, sinon il est allégé.
// - Rien n'était prévu aujourd'hui : le jour libéré devient un repos, ou une séance du sport le moins présent autour, si tout
//   est au vert (`SessionGenerator.refill`). Une seule par semaine, et toujours un jour de repos.

import Foundation

enum DoneElsewhere {
    /// Une séance relue plus tard dans Santé change encore de jour ; au-delà, l'historique ne bouge plus.
    static let lookBackDays = 2
    /// Finie dans la nuit : c'est la séance de la veille.
    static let nightEnds = 4

    /// Le jour où une séance faite doit être rangée ; nil : elle est déjà au bon endroit.
    /// `declared` : « Je l'ai faite », noté après coup. Pour une séance passée, l'heure ne dit alors rien du vrai jour.
    static func day(of s: PlannedSession, doneAt: Date, declared: Bool, now: Date, cal: Calendar = .current) -> String? {
        guard let planned = s.dayStart else { return nil }
        let done = cal.startOfDay(for: doneAt), today = cal.startOfDay(for: now)
        guard done != planned, done <= today, days(done, today, cal) <= lookBackDays else { return nil }
        if planned < done {
            if declared || (days(planned, done, cal) == 1 && cal.component(.hour, from: doneAt) < nightEnds) { return nil }
        }
        return Day.key(done)
    }

    private static func days(_ a: Date, _ b: Date, _ cal: Calendar) -> Int { cal.dateComponents([.day], from: a, to: b).day ?? .max }
}

extension DayOffPlanner {
    static let swappedNote = "Allégée par le coach (séances échangées)"

    /// Une séance qui compte dans les jambes ou dans la tête : jamais deux jours de suite.
    static func isBig(_ s: PlannedSession) -> Bool { s.countsAsHard || s.isKey || isLongRun(s) }

    /// Rangement sur tes jours : jamais une séance rapide un jour calme (#292), ni deux grosses séances le même jour.
    static func fits(_ s: PlannedSession, on day: Date, calmDays: Set<Int>, in sessions: [PlannedSession]) -> Bool {
        if s.needsPerformDay, calmDays.contains(TrainingDays.isoWeekday(day)) { return false }
        let key = Day.key(day)
        return !isBig(s) || !sessions.contains { $0.id != s.id && $0.date == key && isBig($0) }
    }

    /// Le plan s'arrange autour d'une séance faite `day` au lieu de `freed`. `isLighter` : semaine allégée ou d'affûtage.
    /// Renvoie toutes les séances du plan ; aucune n'est supprimée.
    func makingRoom(for doneId: String, on day: String, freed: String, in sessions: [PlannedSession], now: Date = .now,
                    isLighter: (Date) -> Bool = { _ in false }) -> [PlannedSession] {
        let cal = PlanWeeks.calendar(timeZone: Calendar.current.timeZone)
        let today = Day.key(now)
        guard let done = sessions.first(where: { $0.id == doneId }), let doneDay = StrictDate.date(day),
              let freedDay = StrictDate.date(freed) else { return sessions }
        var current = sessions

        func onDay(_ key: String, but ids: Set<String> = []) -> [PlannedSession] { current.filter { $0.date == key && !ids.contains($0.id) } }
        func movable(on key: String) -> [PlannedSession] {
            onDay(key, but: [doneId]).filter { !isDone($0.id) && !$0.isGenerated && !isClass($0) }.sorted { Self.rank($0) < Self.rank($1) }
        }
        func isFreedOpen() -> Bool {
            freed >= today && freed != day && !others.contains { $0.date == freed } && onDay(freed).isEmpty
        }
        func move(_ s: PlannedSession, to key: String, lighter: Bool = false) {
            guard let i = current.firstIndex(where: { $0.id == s.id }) else { return }
            if lighter { current[i] = s.lightened(note: Self.swappedNote) }
            current[i].date = key
            if current[i].originalDate == nil { current[i].originalDate = s.date }
            if current[i].originalDate == key { current[i].originalDate = nil }
            if s.type != .run, let from = s.dayStart, let to = StrictDate.date(key),
               gymDays.contains(TrainingDays.isoWeekday(from)), !gymDays.contains(TrainingDays.isoWeekday(to)) {
                current[i].equipment = "none"
            }
        }
        /// Un autre jour, à pleine intensité : un jour libre d'abord, sinon à la place d'un footing. `place` : où va ce footing.
        func relocate(_ s: PlannedSession, place: () -> String?) -> Bool {
            var days: [String] = []
            let from = s.dayStart ?? doneDay
            for start in [doneDay, freedDay].compactMap({ cal.dateInterval(of: .weekOfYear, for: $0)?.start }) {
                for n in 0..<7 {
                    guard let d = cal.date(byAdding: .day, value: n, to: start) else { continue }
                    let key = Day.key(d)
                    guard key > max(day, today), key != s.date, !days.contains(key), !others.contains(where: { $0.date == key }),
                          trainingDays.isEmpty || trainingDays.contains(TrainingDays.isoWeekday(d)),
                          !(Self.isBig(s) && isLighter(d) && !isLighter(from)) else { continue }
                    days.append(key)
                }
            }
            func distance(_ key: String) -> Double { abs(StrictDate.date(key)?.timeIntervalSince(from) ?? .infinity) }
            days.sort { (distance($0), $0) < (distance($1), $1) }
            if let free = days.first(where: { onDay($0).isEmpty && concern(moving: s, to: $0, in: current) == nil }) {
                move(s, to: free)
                return true
            }
            for key in days {
                let there = onDay(key)
                guard there.count == 1, let easy = there.first, Self.rank(easy) == 4, movable(on: key).contains(easy), let away = place() else { continue }
                let saved = current
                move(easy, to: away)
                // Un échange n'occupe aucun jour de plus.
                let problem = concern(moving: s, to: key, in: current)
                if problem == nil || problem == .noRestDay { move(s, to: key); return true }
                current = saved
            }
            return false
        }

        // 1. Ce qui était prévu ce jour-là lui laisse la place.
        for s in movable(on: day) where day >= today || freed >= today {
            let heavyInLighter = Self.isBig(s) && isLighter(freedDay) && !isLighter(doneDay)
            if isFreedOpen(), !heavyInLighter {
                let problem = concern(moving: s, to: freed, in: current)
                if problem == nil || problem == .noRestDay { move(s, to: freed); continue }
            }
            if relocate(s, place: { isFreedOpen() ? freed : nil }) { continue }
            // Trop près d'une course ou d'un objectif : même allégée, elle n'y va pas.
            guard isFreedOpen(), s.isFreeForCoach, !s.isAnyTest else { continue }
            let problem = concern(moving: s, to: freed, in: current)
            if problem != .nearRace, problem != .nearGoal, s.type == .run || !calmDays.contains(TrainingDays.isoWeekday(freedDay)) { move(s, to: freed, lighter: true) }
        }

        // 2. Grosse séance avancée ou rattrapée : le lendemain ne peut pas être gros aussi.
        guard Self.isBig(done), let next = cal.date(byAdding: .day, value: 1, to: doneDay).map({ Day.key($0) }), next >= today else { return current }
        for s in movable(on: next) where Self.isBig(s) {
            guard concern(moving: s, to: next, in: current) != nil || Self.isLongRun(s) else { continue }
            if relocate(s, place: { next }) { continue }
            if s.isFreeForCoach, !s.isAnyTest, let i = current.firstIndex(where: { $0.id == s.id }) {
                current[i] = s.lightened(note: Self.swappedNote)
            }
        }
        return current
    }

    /// Ce qui cloche si on lance `s` aujourd'hui, avant de partir : un mot, jamais un refus. Ce que le coach arrange après (le
    /// lendemain, le jour de repos) ne se dit pas.
    func warning(launching s: PlannedSession, in sessions: [PlannedSession], now: Date) -> String? {
        let today = Day.key(now)
        let past = sessions.filter { $0.date <= today && ($0.date == today || isDone($0.id)) }
        if Self.isBig(s), past.contains(where: { $0.id != s.id && $0.date == today && isDone($0.id) && Self.isBig($0) }) {
            return "Tu as déjà fait une grosse séance aujourd'hui."
        }
        switch concern(moving: s, to: today, in: past) {
        case .hardSport, .hardBefore, .threeHardDays, .legsNearKey, .nearGoal, .nearRace: return concern(moving: s, to: today, in: past)?.advice
        case .calmDay, .hardAfter, .beforeCircuit, .secondLongRun, .noRestDay, .classElsewhere, nil: return nil
        }
    }
}

extension SessionGenerator {
    static let refillPrefix = "bonus-"
    /// Jours d'entraînement de suite au plus, celui-ci compris.
    static let refillMaxStreak = 5

    /// Séance à mettre le jour libéré ; nil : on se repose. Jamais dans un plan importé.
    func refill(_ freed: String) -> PlannedSession? {
        // Une séance passée pas faite n'a fatigué personne.
        let sessions = sessions.filter(counts)
        guard let settings, let date = StrictDate.date(freed), freed > PlanCalendar.string(today),
              recovery != .low, recovery != .veryLow,
              settings.trainingDays.contains(TrainingDays.isoWeekday(date)),
              !sessions.contains(where: { $0.date == freed }), advice(on: date).level == .go else { return nil }
        let cal = PlanCalendar.calendar, monday = PlanCalendar.monday(of: date)
        let week = sessions.filter { s in s.dayStart.map { cal.isDate(PlanCalendar.monday(of: $0), inSameDayAs: monday) } ?? false }
        guard !week.contains(where: { $0.id.hasPrefix(Self.refillPrefix) }), Set(week.map(\.date) + [freed]).count <= 6 else { return nil }
        let busy = Set(sessions.map(\.date))
        func streak(_ step: Int) -> Int {
            var n = 0
            while let d = cal.date(byAdding: .day, value: step * (n + 1), to: date), busy.contains(PlanCalendar.string(d)), n < 7 { n += 1 }
            return n
        }
        guard streak(-1) + 1 + streak(1) <= Self.refillMaxStreak else { return nil }

        /// Jours jusqu'à la séance la plus proche du même sport.
        func gap(_ choice: ActivityChoice) -> Int {
            sessions.filter { choice.rank($0) != nil }.compactMap(\.dayStart)
                .map { abs(cal.dateComponents([.day], from: $0, to: date).day ?? 99) }.min() ?? 99
        }
        let choices = settings.modules.map { m -> ActivityChoice in
            switch m.module {
            case .run: .run
            case .strength: .strength
            case .martialCross: .martial
            }
        }
        let ordered = choices.enumerated().sorted { (-gap($0.element), $0.offset) < (-gap($1.element), $1.offset) }.map(\.element)
        for choice in ordered {
            // 48 h entre deux séances de force ou deux circuits.
            guard choice == .run || gap(choice) >= 2 else { continue }
            let id = Self.refillPrefix + freed + "-" + String(UUID().uuidString.prefix(6)).lowercased()
            let p = propose(choice, on: date, id: id)
            if p.level == .go, !p.isGentle, !(p.session.needsPerformDay && settings.calmDays.contains(TrainingDays.isoWeekday(date))), !overloads(p.session, on: date) { return p.session }
        }
        return nil
    }

    /// Lancer aujourd'hui la séance d'un autre jour : ce que le corps dit (nuit, douleur, fatigue, semaine allégée), et une sortie
    /// bien plus longue que celles du mois. nil : rien à dire.
    func warning(launching s: PlannedSession) -> String? {
        var g = self
        let key = PlanCalendar.string(today)
        // Les séances à venir, le coach les arrange après.
        g.sessions = sessions.filter { $0.id != s.id && $0.date < key }
        let advice = g.advice(on: today)
        if advice.level == .rest || (advice.level == .easyOnly && DayOffPlanner.isBig(s)), let reason = advice.reason { return reason + "." }
        if s.type == .run, let minutes = s.plannedMinutes, let cap = g.runCap(on: today), minutes > cap {
            return "C'est nettement plus long que tes dernières courses."
        }
        return nil
    }
}
