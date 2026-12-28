// RaceTalk.swift — les courses officielles en conversation (#177, maquette validée le 27/12/2026) : ce que le coach
// répond selon la date, et ce qu'il fera autour de la course. Fonctions pures, testées (RaceTalkTests).

import Foundation

enum RaceTalk {
    enum Choice: Equatable {
        case add, relax, nextGoal, justRace, otherDate, drop

        func title(isNew: Bool) -> String {
            switch self {
            case .add: isNew ? "Ajouter à mon plan" : "Valider"
            case .relax: "La courir tranquille"
            case .nextGoal: "Oui, mon prochain objectif"
            case .justRace: "Non, juste une course"
            case .otherDate: "Une autre date"
            case .drop: isNew ? "Ne pas l'ajouter" : "Laisser comme avant"
            }
        }
    }

    struct Answer: Equatable {
        /// Le fait, en titre à la création : « C'est 7 jours avant ton semi. » Vide s'il n'y en a pas.
        var fact = ""
        var text: String
        /// Tout, en une bulle.
        var spoken: String { fact.isEmpty ? text : fact + " " + text }
        var lines: [ChangeLine] = []
        var choices: [Choice]
    }

    /// `decided` : on sait déjà si une course d'après l'objectif devient le suivant.
    static func answer(_ race: PlanRace, in settings: PlanSettings, decided: Bool = false, today: Date = .now) -> Answer {
        let goal = goalName(settings)
        switch RaceVerdict.check(race, in: settings, today: today) {
        case .stage:
            return Answer(text: settings.objective.eventDate == nil ? "Elle rentre bien dans ton plan." : "Ça rentre. \(goal.capitalizedFirst) reste la priorité.",
                          lines: lines(race, goal: settings.objective.eventDate == nil ? nil : goal), choices: [.add, .otherDate, .drop])
        case .afterGoal(let canPrepare):
            if canPrepare, !decided {
                return Answer(fact: "C'est après \(goal).", text: "Tu veux en faire ton prochain objectif ?", choices: [.nextGoal, .justRace, .otherDate])
            }
            let next = race.isNextGoal
            return Answer(text: next ? "Noté. On s'en occupe dès que tu as récupéré." : "Noté. Ton plan ne change pas.",
                          lines: [title(race), ChangeLine(name: "D'ici là", before: "", after: "on prépare \(goal)")], choices: [.add, .otherDate, .drop])
        case .tooClose(let days, let other, let isBefore, let canRelax):
            let isGoal = other.id == PlanSettings.goalRaceId
            let name = isGoal ? goal : "ton autre course"
            let gap = "C'est \(days) jour\(days > 1 ? "s" : "") \(isBefore ? "avant" : "après") \(name)."
            let why = isBefore ? (isGoal ? "Tu manquerais de fraîcheur le jour J." : "Tu n'aurais pas récupéré entre les deux.")
                : "Ton corps n'aura pas fini de récupérer."
            return Answer(fact: gap, text: why, choices: (canRelax ? [.relax] : []) + [.otherDate, .drop])
        case .tooLong(let canRelax):
            return Answer(fact: race.km >= PlanRace.marathonKm ? "Un marathon, c'est beaucoup." : "\(race.title), c'est long pour toi.",
                          text: canRelax ? "Ton plan ne prépare pas ça à fond. Tranquille, oui." : "Ton plan ne te prépare pas à cette distance. Fais-en plutôt ton objectif.",
                          choices: canRelax ? [.relax, .drop] : [.drop])
        case .taken: return Answer(fact: "Ce jour est déjà pris.", text: "Tu as déjà une course ce jour-là.", choices: [.otherDate, .drop])
        case .past: return Answer(text: "Choisis un jour à venir.", choices: [.otherDate, .drop])
        case .full: return Answer(text: full, choices: [.drop])
        }
    }

    static let full = "Trois courses, c'est le maximum. Retires-en une d'abord."

    private static func title(_ race: PlanRace) -> ChangeLine { ChangeLine(name: race.title, before: "", after: day(race.date)) }

    /// Ce qui se passe avant, après, et ensuite.
    private static func lines(_ race: PlanRace, goal: String?) -> [ChangeLine] {
        func days(_ n: Int) -> String { "\(n) jour\(n > 1 ? "s" : "")" }
        return [title(race),
                ChangeLine(name: "\(days(race.easyDaysBefore)) avant", before: "", after: "court et facile"),
                ChangeLine(name: "\(days(race.recoveryDays)) après", before: "", after: "rien de dur"),
                ChangeLine(name: "Ensuite", before: "", after: goal.map { "on repart vers \($0)" } ?? "on reprend le plan")]
    }

    /// « ton semi », « ton 10 km », « ton objectif »
    static func goalName(_ settings: PlanSettings) -> String {
        settings.goalRace.map { "ton \($0.title.localizedLowercase)" } ?? "ton objectif"
    }

    /// « Ta course est dans 18 jours. Qu'est-ce qui change ? »
    static func question(_ race: PlanRace, today: Date = .now) -> String {
        let left = race.daysUntil(from: today) ?? 0
        return "Ton \(race.title.localizedLowercase) est \(left == 1 ? "demain" : "dans \(left) jours"). Qu'est-ce qui change ?"
    }

    /// « dimanche 14 février » ; l'année en plus si ce n'est pas celle-ci.
    static func day(_ key: String, today: Date = .now) -> String {
        guard let date = StrictDate.date(key) else { return key }
        let french = Date.FormatStyle(locale: Locale(identifier: "fr_FR"))
        let year = PlanCalendar.calendar.isDate(date, equalTo: today, toGranularity: .year) ? "" : " \(PlanCalendar.calendar.component(.year, from: date))"
        return "\(date.formatted(french.weekday(.wide))) \(short(date))\(year)"
    }

    /// « 14 février », « 1er mars »
    static func short(_ date: Date) -> String {
        let number = PlanCalendar.calendar.component(.day, from: date)
        return (number == 1 ? "1er" : "\(number)") + " " + date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).month(.wide))
    }

    /// La date de l'objectif change : une course à venir qui n'a plus sa place.
    static func conflict(in settings: PlanSettings, inPlan: Bool = true, today: Date = .now) -> String? {
        for race in settings.races where (race.daysUntil(from: today) ?? -1) > 0 {
            switch RaceVerdict.check(race, in: settings, today: today) {
            case .tooClose, .taken:
                return "Ton \(race.title.localizedLowercase) du \(race.day.map(short) ?? race.date) sera trop près. " + (inPlan ? "Pense à le déplacer dans « Modifier »." : "Change sa date ou retire-le.")
            default: continue
            }
        }
        return nil
    }
}

extension PlanSettings {
    /// Courses à venir, dans l'ordre.
    func comingRaces(today: Date = .now) -> [PlanRace] {
        races.filter { ($0.daysUntil(from: today) ?? -1) > 0 }.sorted { $0.date < $1.date }
    }

    mutating func put(_ race: PlanRace) {
        races.removeAll { $0.id == race.id }
        // Un seul prochain objectif.
        if race.isNextGoal { for i in races.indices { races[i].isNextGoal = false } }
        races = (races + [race]).sorted { $0.date < $1.date }
    }

    /// Le plan suivant, après l'objectif : mêmes habitudes, nouvelle course, reprise en douceur une fois la récupération finie.
    func following(_ race: PlanRace, runMinutesPerWeek: Double?, sessionsPerWeek: Double?, today: Date = .now) -> PlanSettings {
        let cal = PlanCalendar.calendar
        var s = self
        s.id = "coach-\(PlanCalendar.string(today))-\(Int(today.timeIntervalSince1970))"
        s.objective = .event(name: race.title, date: race.date)
        let distance = GoalDistance.nearest(race.km)
        s.goal = GoalProfile(distance: distance, otherKm: distance == .other ? race.km : nil, terrain: race.terrain)
        s.description = nil
        // Un nouvel objectif : le bloc course se reproposera (#293).
        s.raceFocus = nil
        s.name = s.suggestedName
        let rested = objective.eventDate.flatMap { cal.date(byAdding: .day, value: (goalRace?.recoveryDays ?? 0) + 1, to: $0) } ?? today
        s.startDate = PlanCalendar.string(max(rested, today))
        // L'intensité d'aujourd'hui, pas celle du premier jour.
        s.intensity = currentIntensity
        s.intensityChanges = []
        s.ramp = nil
        s.races = races.filter { $0.id != race.id }
        s.startLevel = .health
        // Reprise à 65 puis 85 % : pas de plus longue course ici, le coach plafonne chaque sortie la semaine même.
        s.startingPoint = StartingPoint(runMinutesPerWeek: runMinutesPerWeek, sessionsPerWeek: sessionsPerWeek)
        // Un objectif court ne demande pas deux semaines réduites.
        s.resumesAfterRace = (goalRace?.minutes ?? 0) >= PlanRace.short
        return s
    }
}

/// Une semaine ordinaire du plan qui se termine : la moyenne des trois plus remplies des huit avant l'affûtage.
struct PlanHabits: Equatable {
    var runMinutes: Double?
    var sessions: Double?

    /// Seulement ce qui a été fait : un mois manqué ne compte pas comme un mois couru.
    static func make(_ plan: TrainingPlan, before event: Date, isDone: (String) -> Bool) -> PlanHabits {
        let cal = PlanCalendar.calendar
        let taper = cal.date(byAdding: .weekOfYear, value: -2, to: PlanCalendar.monday(of: event)) ?? event
        let from = cal.date(byAdding: .weekOfYear, value: -8, to: taper) ?? event
        let weeks = Dictionary(grouping: plan.sessions.filter { s in isDone(s.id) && s.dayStart.map { $0 >= from && $0 < taper } ?? false }) {
            PlanCalendar.monday(of: $0.dayStart ?? event)
        }.values
        func top(_ value: ([PlannedSession]) -> Double) -> Double? {
            let best = weeks.map(value).sorted(by: >).prefix(3)
            return best.isEmpty ? nil : best.reduce(0, +) / 3
        }
        return PlanHabits(runMinutes: top { $0.filter { $0.type == .run }.reduce(0) { $0 + SessionDuration.baseMinutes($1) } }, sessions: top { Double($0.count) })
    }
}
