// PlanRaces.swift — courses officielles en plus de l'objectif principal (#177, règles validées le 27/12/2026).
// - Un seul objectif à la fois. Une course avant lui est une étape : elle remplace la séance dure de sa semaine, la
//   sortie longue est raccourcie de 25 %, et la charge ne monte jamais à cause d'elle.
// - Autour : quelques jours faciles avant, puis rien de dur ni de lourd pour les jambes après, selon sa durée.
// - Trop près d'une autre : le coach le dit et propose de la courir tranquille. Trois courses à venir au plus.

import Foundation

extension PlanRace {
    var terrain: GoalTerrain { relief.flatMap(GoalTerrain.init(rawValue:)) ?? .flat }
    var day: Date? { StrictDate.date(date) }

    /// Objectif repoussé après elle : elle n'est plus la suivante, mais une étape.
    func checkedNextGoal(goal: String) -> PlanRace {
        var race = self
        if race.date <= goal { race.isNextGoal = false }
        return race
    }

    /// Durée estimée, à l'allure d'un footing : une estimation prudente vaut mieux que trop peu de repos.
    var minutes: Int {
        let climb = switch terrain { case .flat: 1.0; case .hilly, .stairs: 1.1; case .mountain: 1.5 }
        return Int((km * LoadPlanner.estimatePaceMinPerKm * climb).rounded())
    }

    static let short = 75, long = 150

    /// Jours sans rien de dur ni de long avant la course.
    var easyDaysBefore: Int {
        if relaxed { return minutes > Self.long ? 2 : 1 }
        return minutes < Self.short ? 2 : minutes <= Self.long ? 3 : 7
    }

    /// Jours sans séance dure, sans sortie longue ni renfo jambes après la course.
    var recoveryDays: Int {
        // Une longue descente abîme les cuisses : deux jours de plus.
        let descent = terrain == .mountain ? 2 : 0
        if relaxed { return (minutes < Self.short ? 2 : minutes <= Self.long ? 4 : 7) + descent }
        return (minutes < Self.short ? 3 : minutes <= Self.long ? 7 : 14) + descent
    }

    /// Jours de `day` jusqu'à la course (négatif : elle est passée) ; nil : date illisible.
    func daysUntil(from day: Date) -> Int? {
        let cal = PlanCalendar.calendar
        return self.day.flatMap { cal.dateComponents([.day], from: cal.startOfDay(for: day), to: cal.startOfDay(for: $0)).day }
    }

    /// Ce jour compte-t-il autour de la course (jours faciles, course, récupération) ?
    func surrounds(_ day: Date) -> Bool {
        daysUntil(from: day).map { (-recoveryDays...easyDaysBefore).contains($0) } ?? false
    }

    private func blocks(on day: Date, hard: Bool, long: Bool, legs: Bool) -> Bool {
        guard let left = daysUntil(from: day), surrounds(day) else { return false }
        if left == 0 { return true }
        // Avant, et le lendemain : rien de dur. Ensuite, un renfo du haut du corps ne gêne pas la récupération.
        return left > 0 || left == -1 ? hard || long : long || legs
    }

    /// Séance que le moteur ne place pas ce jour-là.
    func blocks(_ kind: SessionKind, on day: Date) -> Bool {
        blocks(on: day, hard: kind.countsAsHard, long: kind.isKeySession, legs: kind.loadsLegs)
    }

    /// Pareil pour une séance déjà dans le plan (déplacée, refaite).
    func blocks(_ s: PlannedSession, on day: Date) -> Bool {
        blocks(on: day, hard: s.countsAsHard, long: s.isKey, legs: s.type != .run && s.loadsLegs)
    }

    /// Charge du jour de la course, pour les règles d'enchaînement.
    var load: DayLoad { DayLoad(hard: !relaxed, legs: true, key: true) }
}

extension PlanSettings {
    /// Courses qui comptent dans ce plan : avant l'objectif, ou toutes sans objectif daté.
    var stages: [PlanRace] {
        guard let event = objective.eventDate else { return races }
        let key = PlanCalendar.string(event)
        return races.filter { $0.date < key }
    }

    static let goalRaceId = "objectif"

    /// L'objectif vu comme une course ; nil : pas de date, ou pas une course.
    var goalRace: PlanRace? {
        guard case .event(_, let date) = objective, let km = goal?.km else { return nil }
        return PlanRace(id: Self.goalRaceId, date: date, km: km, relief: goal?.effectiveTerrain?.rawValue)
    }

    /// Prochain objectif choisi, une fois l'objectif actuel passé.
    func nextGoal(after today: Date) -> PlanRace? {
        guard let event = objective.eventDate, event < PlanCalendar.calendar.startOfDay(for: today) else { return nil }
        let key = PlanCalendar.string(today)
        return races.filter { $0.isNextGoal && $0.date > key }.min { $0.date < $1.date }
    }
}

/// Ce que le coach répond à une course qu'on veut ajouter.
enum RaceVerdict: Equatable {
    /// Une étape avant l'objectif (ou un plan sans date).
    case stage
    /// Après l'objectif : elle peut devenir le suivant, ou rester une simple course.
    case afterGoal(canPrepare: Bool)
    /// Trop près ; `canRelax` : possible en la courant tranquille.
    case tooClose(days: Int, to: PlanRace, isBefore: Bool, canRelax: Bool)
    /// Bien plus long que ce que le plan prépare, ou un marathon à fond ; `canRelax` : possible en la courant tranquille.
    case tooLong(canRelax: Bool)
    case taken, past, full

    static let most = 3

    static func check(_ race: PlanRace, in settings: PlanSettings, today: Date = .now) -> RaceVerdict {
        guard let left = race.daysUntil(from: today), left > 0 else { return .past }
        let others = settings.races.filter { $0.id != race.id && ($0.daysUntil(from: today) ?? -1) > 0 }
        let eventKey = settings.objective.eventDate.map(PlanCalendar.string)
        if race.date == eventKey || others.contains(where: { $0.date == race.date }) { return .taken }
        if others.count >= most { return .full }
        var relaxed = race
        relaxed.relaxed = true
        func gap(_ other: PlanRace) -> Int { race.day.flatMap { other.daysUntil(from: $0) } ?? 0 }
        func close(_ other: PlanRace, _ needed: (PlanRace) -> Int) -> RaceVerdict? {
            let days = gap(other)
            guard abs(days) < needed(race) else { return nil }
            return .tooClose(days: abs(days), to: other, isBefore: days > 0, canRelax: !race.relaxed && abs(days) >= needed(relaxed))
        }
        for other in others.sorted(by: { abs(gap($0)) < abs(gap($1)) }) {
            if let verdict = close(other, { gap(other) > 0 ? between($0, other) : between(other, $0) }) { return verdict }
        }
        let long = tooLong(race, settings)
        guard let eventKey else { return long ?? .stage }
        // Une épreuve qui n'est pas une course (combat, renfo) demande la même fraîcheur qu'une course courte.
        let goal = settings.goalRace ?? PlanRace(id: PlanSettings.goalRaceId, date: eventKey, km: 5, relief: nil)
        if race.date < eventKey {
            if let verdict = close(goal, { beforeGoal($0) }) { return verdict }
            return long ?? .stage
        }
        if let verdict = close(goal, { _ in goal.recoveryDays + 1 }) { return verdict }
        return .afterGoal(canPrepare: -gap(goal) >= goal.recoveryDays + preparationWeeks(race, after: goal) * 7)
    }

    /// Plus d'une fois et demie la plus longue sortie que le plan peut donner : le corps n'y est pas préparé.
    static let beyondLongRun = 1.5

    private static func tooLong(_ race: PlanRace, _ settings: PlanSettings) -> RaceVerdict? {
        let beyond = Double(race.minutes) > Double(settings.defaultLongRunMinutes) * beyondLongRun
        let marathon = race.km >= PlanRace.marathonKm
        if race.relaxed { return marathon && beyond ? .tooLong(canRelax: false) : nil }
        return marathon || beyond ? .tooLong(canRelax: !(marathon && beyond)) : nil
    }

    /// Jours au moins entre une étape et l'objectif : récupérer, refaire une vraie semaine, s'affûter.
    static func beforeGoal(_ race: PlanRace) -> Int {
        if race.relaxed { return race.minutes > PlanRace.long ? 21 : race.recoveryDays + PlanGenerator.easyDaysBeforeEvent }
        return max(race.km >= PlanRace.halfKm ? 21 : 14, race.recoveryDays >= 7 ? race.recoveryDays + 14 : 0)
    }

    /// Jours au moins entre deux courses.
    static func between(_ first: PlanRace, _ second: PlanRace) -> Int {
        let rest = first.recoveryDays + second.easyDaysBefore
        return first.relaxed || second.relaxed ? rest : max(14, rest)
    }

    /// Semaines pour préparer l'objectif suivant, sans compter la récupération.
    static func preparationWeeks(_ race: PlanRace, after goal: PlanRace) -> Int {
        if race.km >= PlanRace.marathonKm { return goal.km >= PlanRace.marathonKm ? 12 : 8 }
        return race.km >= PlanRace.halfKm ? 6 : 4
    }
}

extension PlanGenerator {
    /// Première et deuxième semaine d'un plan qui suit une grosse course : 65 puis 85 % du volume d'avant.
    static let resumeFactors = [0.65, 0.85]
    /// Semaine d'une course : sortie longue raccourcie d'un quart.
    static let raceLongRunFactor = 0.75

    /// La semaine d'une course ou de sa récupération : ce qui ne peut être placé nulle part devient facile ou saute.
    func soften(_ slots: [ComposedSession], monday: Date, days: [Int], races: [PlanRace], note: (String) -> Void) -> [ComposedSession] {
        var s = slots
        func blocked(_ kind: SessionKind, _ iso: Int) -> Bool { races.contains { $0.blocks(kind, on: PlanCalendar.day(iso, of: monday)) } }
        let count = s.count
        s.removeAll { item in item.fixedDay.map { blocked(item.kind, $0) } ?? false }
        if s.count < count { note("pas de cours collectif, trop près de ta course.") }

        let sunday = PlanCalendar.day(7, of: monday)
        let inWeek = races.filter { race in race.day.map { $0 >= monday && $0 <= sunday } ?? false }
        func isLong(_ k: SessionKind) -> Bool { k == .longRunEasy || k == .longRunProgressive }
        for race in inWeek {
            let quality = s.firstIndex { $0.kind.module == .run && $0.kind.countsAsHard && !isLong($0.kind) }
            let long = s.firstIndex { isLong($0.kind) }, easy = s.lastIndex { $0.kind.module == .run && !isLong($0.kind) && !$0.kind.countsAsHard }
            if let i = race.relaxed ? long ?? easy : quality ?? long ?? easy {
                note("ta course (\(race.title)) remplace \(isLong(s[i].kind) ? "la sortie longue" : s[i].kind.countsAsHard ? "la séance dure" : "un footing").")
                s.remove(at: i)
            }
        }
        for i in s.indices where isLong(s[i].kind) && !inWeek.isEmpty {
            s[i].minutes = max(Self.minRunMinutes, Int(Double(s[i].minutes) * Self.raceLongRunFactor / 5) * 5)
        }
        // Aucun jour possible : une course devient un footing, le reste saute.
        for i in s.indices.reversed() where s[i].fixedDay == nil && !days.contains(where: { !blocked(s[i].kind, $0) }) {
            if s[i].kind.module == .run, !days.isEmpty {
                s[i].kind = .easyRun
                s[i].isTest = false
                s[i].minutes = min(s[i].minutes, settings.sessionMinutes)
            } else {
                s.remove(at: i)
            }
        }
        return s
    }

    /// Autour d'une course : « court et facile ». nil : la durée ne change pas.
    static func shortRun(on day: Date, races: [PlanRace]) -> Int? {
        races.compactMap { race -> Int? in
            guard let left = race.daysUntil(from: day), left == -1 || (1...race.easyDaysBefore).contains(left) else { return nil }
            return left <= 3 ? 30 : 45
        }.min()
    }

    /// Une petite semaine : la course prend la place des footings qui la feraient monter.
    func makeRoom(_ slots: [ComposedSession], volume: Int, note: (String) -> Void) -> [ComposedSession] {
        var s = slots
        func total() -> Int { s.filter { $0.kind.module == .run }.reduce(0) { $0 + $1.minutes } }
        let before = s.count
        while total() > volume, let i = s.lastIndex(where: { $0.kind.module == .run && !$0.kind.isKeySession }) ?? s.lastIndex(where: { $0.kind.module == .run }) {
            s.remove(at: i)
        }
        if s.count < before { note("la course compte dans ta semaine : \(before - s.count) footing\(before - s.count > 1 ? "s" : "") en moins.") }
        return s
    }

    /// Volume de course permis en plus de la course : elle compte dans la semaine, et une longue récupération l'allège.
    func raceVolume(_ volume: Double, monday: Date, races: [PlanRace], isDeload: Bool = false) -> Double {
        let days = (1...7).map { PlanCalendar.day($0, of: monday) }
        let raced = races.filter { race in days.contains { race.daysUntil(from: $0) == 0 } }.reduce(0) { $0 + $1.minutes }
        let recovering = days.filter { day in races.contains { race in race.daysUntil(from: day).map { $0 < 0 && race.surrounds(day) } ?? false } }.count
        return max(0, volume * (recovering >= 4 && !isDeload ? PlanCalendar.deloadFactor : 1) - Double(raced))
    }
}
