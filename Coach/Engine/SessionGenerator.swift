// SessionGenerator.swift — coach local (#159) : générer une séance un jour sans séance, pour l'activité choisie.
// Fonctions pures, une règle = un test (SessionGeneratorTests). Règles de départ notées dans #159 :
//
// - Séance dure (ou modérée, comme dans le moteur) la veille ou le lendemain : version douce.
//   Course → footing de récupération ; renfo → gainage et mobilité (sans charge pour les jambes) ;
//   escaliers et martial cross restent durs par nature : version courte (−30 %, 30 min au plus).
// - Sinon : course → endurance fondamentale ; escaliers → « Côtes ou escaliers » (« Escaliers en continu »
//   en autre proposition si la variante est cochée) ; renfo → renfo complet ; martial cross → circuit.
// - Durée « Auto » : celle des séances du même genre dans le plan (moyenne), sinon une valeur de départ.
//   Une durée choisie est respectée (renfo : séries puis exercices retirés pour tenir dedans).
// - Plan du coach : contenu du moteur (`SessionBuilder`, phase de la semaine). Plan importé : séances par défaut.
// - « Autre proposition » : séance type suivante de la liste (renfo, course), ou ateliers différents (circuit).
//
// Avis du coach (retour du 12/12/2026) : une phrase en haut de la feuille, qui informe sans jamais bloquer.
// « Mieux vaut te reposer » quand, dans cet ordre :
//   1. le jour est aujourd'hui et la récupération du matin (#186) est en baisse ou nettement en baisse ;
//   2. une séance dure la veille ou le lendemain ;
//   3. une séance prévue chacun des 2 jours d'avant (ce serait le 3e jour d'affilée).
//   Dans ces cas, la séance proposée est la version douce (mêmes règles que ci-dessus).
// Sinon « C'est bon, tu peux t'entraîner ».

import Foundation

/// Avis du coach dans « Générer une séance » : il informe, il ne bloque jamais.
struct DayAdvice: Equatable {
    var restIsBetter: Bool
    /// Ligne grise : pourquoi (« Fractionné demain. Si tu t'entraînes, la séance sera douce. »).
    var detail: String

    var title: String { restIsBetter ? "Mieux vaut te reposer" : "C'est bon, tu peux t'entraîner" }
    var symbol: String { restIsBetter ? "bed.double" : "checkmark" }
}

/// Ce que l'app propose, avant que l'utilisateur ne l'ajoute au plan.
struct SessionProposal: Equatable {
    var session: PlannedSession
    /// Version douce ou courte : séance dure à côté, récupération en baisse ou 3e jour d'affilée.
    var isGentle: Bool
    /// Ligne grise : pourquoi la version douce (« Martial cross demain »).
    var reason: String?
    /// « facile », « modérée », « dure » : affichée avec le type.
    var intensityLabel: String
}

struct SessionGenerator {
    /// Réglages du coach (nil : plan importé).
    var settings: PlanSettings?
    var profile: AthleteProfile = AthleteProfile()
    /// Séances du plan (faites ou non).
    var sessions: [PlannedSession]
    /// Récupération de la nuit (#186), valable seulement pour `today`.
    var recovery: RecoveryState = .unknown
    var today: Date = .now

    static let idPrefix = "gen-"
    /// Durées de départ (min) quand le plan n'en donne pas.
    static let defaultRunMinutes = 40
    static let defaultStairsMinutes = 45
    static let defaultMartialMinutes = 45
    /// Version douce ou courte : 30 min au plus, −30 % pour les séances dures.
    static let gentleCapMinutes = 30
    static let gentleFactor = 0.7
    /// Durées proposées dans la feuille (nil = Auto).
    static let durationChoices: [Int?] = [nil, 30, 45]

    // MARK: Voisins

    private var calendar: Calendar { PlanCalendar.calendar }

    /// Séances dures la veille et le lendemain de `date`.
    func hardNeighbours(of date: Date) -> (before: PlannedSession?, after: PlannedSession?) {
        let cal = calendar
        let day = cal.startOfDay(for: date)
        func hard(_ offset: Int) -> PlannedSession? {
            guard let d = cal.date(byAdding: .day, value: offset, to: day) else { return nil }
            let key = PlanCalendar.string(d)
            return sessions.first { $0.date == key && $0.countsAsHard }
        }
        return (hard(-1), hard(1))
    }

    /// « Martial cross demain », « Renfo complet hier ».
    static func reason(before: PlannedSession?, after: PlannedSession?) -> String? {
        if let after { return "\(after.title) demain" }
        if let before { return "\(before.title) hier" }
        return nil
    }

    // MARK: Avis du coach

    /// Pourquoi mieux vaut se reposer ce jour-là (nil : rien ne s'y oppose). Voir l'ordre en tête du fichier.
    func restReason(on date: Date) -> String? {
        let cal = calendar
        let day = cal.startOfDay(for: date)
        if cal.isDate(day, inSameDayAs: today) {
            switch recovery {
            case .veryLow: return "Récupération nettement en baisse cette nuit"
            case .low: return "Récupération en baisse cette nuit"
            default: break
            }
        }
        let (before, after) = hardNeighbours(of: date)
        if let reason = Self.reason(before: before, after: after) { return reason }
        let busy = [-1, -2].allSatisfy { offset in
            guard let d = cal.date(byAdding: .day, value: offset, to: day) else { return false }
            let key = PlanCalendar.string(d)
            return sessions.contains { $0.date == key }
        }
        return busy ? "Déjà 2 jours d'entraînement d'affilée" : nil
    }

    /// L'avis affiché en haut de « Générer une séance ».
    func advice(on date: Date) -> DayAdvice {
        if let reason = restReason(on: date) {
            return DayAdvice(restIsBetter: true, detail: "\(reason). Si tu t'entraînes, la séance sera douce.")
        }
        let fresh = recovery == .fresh && calendar.isDate(date, inSameDayAs: today)
        return DayAdvice(restIsBetter: false,
                         detail: fresh ? "Bien récupéré cette nuit, rien de dur la veille ni le lendemain."
                                       : "Rien de dur la veille ni le lendemain.")
    }

    // MARK: Proposition

    /// Séances types possibles, dans l'ordre des propositions.
    func kinds(for choice: ActivityChoice, gentle: Bool) -> [SessionKind] {
        switch choice {
        case .run: return gentle ? [.recoveryRun] : [.easyRun, .recoveryRun]
        case .stairs:
            let stairs = settings?.choice(for: .run)?.variants.contains(.stairs) == true
            return stairs ? [.hillsOrStairs, .stairsEndurance] : [.hillsOrStairs]
        case .strength: return gentle ? [] : [.strengthFull, .strengthUpper, .strengthLower, .runnerCore]
        case .martial: return [.martialCrossSolo]
        }
    }

    /// « Autre proposition » change quelque chose : plan du coach, et plusieurs séances types (ou un circuit,
    /// dont les ateliers changent).
    func hasAlternatives(_ choice: ActivityChoice, gentle: Bool) -> Bool {
        guard settings != nil, !(choice == .strength && gentle) else { return false }
        return choice == .martial || kinds(for: choice, gentle: gentle).count > 1
    }

    /// Durée « Auto » : moyenne des séances du même genre dans le plan, sinon la valeur de départ.
    func autoMinutes(for choice: ActivityChoice) -> Int {
        let same = sessions.filter { choice.rank($0) == 0 && (choice != .run || $0.role == .easyRun) }
        let minutes = same.compactMap(\.plannedMinutes).filter { $0 > 0 }
        if !minutes.isEmpty {
            return Self.rounded5(Double(minutes.reduce(0, +)) / Double(minutes.count))
        }
        switch choice {
        case .run: return Self.defaultRunMinutes
        case .stairs: return Self.defaultStairsMinutes
        case .martial: return Self.defaultMartialMinutes
        case .strength: return 0
        }
    }

    static func rounded5(_ m: Double) -> Int { max(5, Int((m / 5).rounded()) * 5) }

    /// Durée de la séance : celle choisie, sinon Auto (raccourcie en version douce).
    func minutes(for choice: ActivityChoice, chosen: Int?, gentle: Bool) -> Int {
        if let chosen { return chosen }
        let auto = autoMinutes(for: choice)
        guard gentle else { return auto }
        switch choice {
        case .run: return min(auto, Self.gentleCapMinutes)
        default: return min(Self.rounded5(Double(auto) * Self.gentleFactor), Self.gentleCapMinutes)
        }
    }

    /// Semaine du plan du coach qui contient `date` (phase, semaine allégée).
    func week(of date: Date) -> PlanWeek {
        let monday = PlanCalendar.monday(of: date)
        let fallback = PlanWeek(index: 0, monday: monday, phase: .base, isDeload: false)
        guard let settings, let first = StrictDate.date(settings.startDate) else { return fallback }
        let event = settings.objective.eventDate.map { calendar.startOfDay(for: $0) }
        let weeks = PlanCalendar.weeks(firstDay: first, eventDate: event, deloadEvery: settings.intensity.deloadEvery)
        return weeks.first { calendar.isDate($0.monday, inSameDayAs: monday) } ?? fallback
    }

    /// La séance proposée pour `choice` le jour `date`. `variant` : n-ième « Autre proposition ».
    func propose(_ choice: ActivityChoice, on date: Date, minutes chosen: Int? = nil, variant: Int = 0,
                 id: String? = nil) -> SessionProposal {
        let reason = restReason(on: date)
        let gentle = reason != nil
        let key = PlanCalendar.string(date)
        let sessionId = id ?? Self.idPrefix + key + "-" + String(UUID().uuidString.prefix(6)).lowercased()
        let length = self.minutes(for: choice, chosen: chosen, gentle: gentle)

        var session: PlannedSession
        var intensity: SessionIntensity
        let list = kinds(for: choice, gentle: gentle)
        if choice == .strength && gentle {
            session = Self.gentleStrength(id: sessionId, date: key)
            intensity = .easy
        } else if let settings {
            let kind = list[variant % list.count]
            var planWeek = self.week(of: date)
            // Autre circuit : ateliers tirés d'un autre départ (rotation par semaine du moteur).
            if kind.module == .martialCross { planWeek.index += variant }
            let builder = SessionBuilder(settings: settings, profile: profile, week: planWeek)
            session = builder.build(ComposedSession(kind: kind, minutes: length), id: sessionId, date: key)
            if kind == .martialCrossSolo && !profile.homeEquipment.contains(.punchingBag)
                && !settings.gymDays.contains(TrainingDays.isoWeekday(date)) {
                session.equipment = "none"
            }
            intensity = kind.intensity
        } else {
            session = DefaultSessions.make(choice, id: sessionId, date: key, time: nil)
            intensity = choice == .run ? .easy : .hard
            if choice == .run { session = Self.retimed(session, minutes: length) }
        }
        if session.type == .strength, let chosen, let strength = session.strength {
            session.strength = Self.fitted(strength, minutes: chosen)
        }
        if gentle && choice != .strength && choice != .run {
            session.title += " (courte)"
        }
        return SessionProposal(session: session, isGentle: gentle, reason: reason,
                               intensityLabel: Self.label(gentle && choice == .strength ? .easy : intensity))
    }

    static func label(_ intensity: SessionIntensity) -> String {
        switch intensity {
        case .easy: return "facile"
        case .moderate: return "modérée"
        case .hard: return "dure"
        }
    }

    // MARK: Contenus

    /// Renfo doux : gainage et mobilité, rien qui charge les jambes la veille ou le lendemain d'une séance dure.
    static func gentleStrength(id: String, date: String) -> PlannedSession {
        func ex(_ name: String, sets: Int, reps: Int? = nil, sec: Int? = nil, rest: Int, notes: String? = nil) -> Exercise {
            Exercise(name: name, sets: sets, reps: reps, durationSec: sec, weightKg: nil, restSec: rest, notes: notes,
                     instructions: nil, mistakes: nil, animation: nil, videoURL: nil, noEquipment: nil)
        }
        let workout = StrengthWorkout(exercises: [
            ex("Gainage planche", sets: 3, sec: 30, rest: 30),
            ex("Dead bug", sets: 2, reps: 10, rest: 30, notes: "Par côté, lentement"),
            ex("Gainage latéral", sets: 2, sec: 20, rest: 30, notes: "Chaque côté"),
            ex("Pont fessier", sets: 2, reps: 12, rest: 30)
        ])
        return PlannedSession(id: id, date: date, time: nil, type: .strength, title: "Gainage et mobilité",
                              notes: "Version douce : rien de lourd pour les jambes aujourd'hui.",
                              run: nil, strength: workout, circuit: nil, equipment: nil, originalDate: nil,
                              replaces: nil)
    }

    /// Durée estimée d'un renfo, en secondes (3 s par répétition, repos compris).
    static func seconds(_ strength: StrengthWorkout) -> Int {
        strength.exercises.reduce(0) { total, e in
            let work = e.durationSec ?? (e.reps ?? 10) * 3
            return total + max(1, e.sets ?? 1) * (work + (e.restSec ?? 60))
        }
    }

    /// Renfo raccourci pour tenir dans `minutes` : 2 séries au moins, puis exercices retirés en partant de la fin
    /// (3 au moins).
    static func fitted(_ strength: StrengthWorkout, minutes: Int) -> StrengthWorkout {
        var w = strength
        let limit = minutes * 60
        var i = w.exercises.count - 1
        while seconds(w) > limit, i >= 0 {
            if let sets = w.exercises[i].sets, sets > 2 { w.exercises[i].sets = sets - 1 } else { i -= 1 }
            if i < 0 { break }
        }
        while seconds(w) > limit, w.exercises.count > 3 { w.exercises.removeLast() }
        return w
    }

    /// Footing par défaut (plan importé) à la durée voulue.
    static func retimed(_ session: PlannedSession, minutes: Int) -> PlannedSession {
        var s = session
        guard var run = s.run, !run.blocks.isEmpty, !run.blocks[0].steps.isEmpty else { return s }
        run.blocks[0].steps[0].goal = StepGoal(type: "time", value: Double(minutes), unit: "min")
        s.run = run
        s.title = "Footing facile \(minutes) min"
        return s
    }
}

extension PlannedSession {
    /// Séance ajoutée depuis « Générer une séance » (#159) : elle peut être retirée du plan.
    var isGenerated: Bool { id.hasPrefix(SessionGenerator.idPrefix) }
}
