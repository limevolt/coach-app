// SessionGenerator.swift — coach local (#159) : générer une séance un jour sans séance, pour l'activité choisie.
// Fonctions pures, une règle = un test (SessionGeneratorTests). Règles notées dans #159 :
//
// Avis du coach (retour du 12/12/2026, relu par coach-reviewer) : une phrase en haut de la feuille, qui informe
// sans jamais bloquer. Trois niveaux, la première raison qui s'applique gagne :
//   - « Mieux vaut te reposer » : récupération de la nuit nettement en baisse (#186, aujourd'hui seulement).
//   - « Plutôt une séance facile » : récupération en baisse (aujourd'hui), douleur marquée deux fois au même
//     endroit (#44), séance dure la veille ou le lendemain, séance clé le lendemain (sortie longue comprise,
//     comme DayPlacer : rien pour les jambes la veille), 3 jours ou moins avant l'épreuve, semaine allégée
//     ou affûtage. Une séance passée non faite ne compte pas.
//   Ajouts de #169 (décisions par défaut) :
//   - « Mieux vaut te reposer » aussi les 3 jours après une douleur marquée ; « plutôt facile » après une gêne.
//   - « Plutôt facile » le jour et le lendemain d'un autre sport dur, et cette semaine si la fatigue, le risque ou la
//     charge sont déjà hauts.
//   - « C'est bon, tu peux t'entraîner » sinon.
// La séance elle-même compte (#169) : version facile, avec la raison, si le plan a déjà ses séances dures de la semaine, ou
// si elle fait dépasser de plus de 30 % la charge habituelle (cette semaine seulement : ensuite, on ne sait pas encore).
// Séance proposée selon le niveau :
//   - Course : footing d'endurance fondamentale (un footing facile à côté d'une séance dure reste la norme) ;
//     footing de récupération si « repos ».
//   - Renfo : haut du corps si « facile » ; gainage et mobilité si « repos ».
//   - Escaliers et martial cross : version sans intensité (`lightened` : course en zone 2, circuit calme sans
//     sauts ni sprints), 30 min au plus, intensité « facile ».
//   - Zones à ménager (profil) et zone douloureuse deux fois : `WeekComposer.spared`, comme le moteur.
// Durée : « Auto » = moyenne des séances du même genre dans le plan, sinon une valeur de départ. Une durée
// choisie est respectée, sauf en version douce (30 min au plus) et pour la course : jamais plus de +10 % de la
// plus longue course faite sur les 30 jours d'avant (#179), ou prévue si on n'en connaît aucune de faite. Renfo : séries puis exercices retirés pour tenir.
// Plan du coach : contenu du moteur (`SessionBuilder`, phase de la semaine). Plan importé : séances par défaut.
// « Autre proposition » : séance type suivante de la liste (renfo, course), ou ateliers différents (circuit).

import Foundation

/// Niveau de l'avis du coach.
enum AdviceLevel: Equatable {
    case go, easyOnly, rest
}

/// Avis du coach dans « Générer une séance » : il informe, il ne bloque jamais.
struct DayAdvice: Equatable {
    var level: AdviceLevel
    /// Pourquoi (« Fractionné demain »), nil pour le feu vert sans remarque.
    var reason: String?
    /// Récupération de la nuit bonne (feu vert seulement).
    var fresh = false

    var restIsBetter: Bool { level == .rest }

    var title: String {
        switch level {
        case .go: return "C'est bon, tu peux t'entraîner"
        case .easyOnly: return "Plutôt une séance facile"
        case .rest: return "Mieux vaut te reposer"
        }
    }

    var detail: String {
        switch level {
        case .go:
            return fresh ? "Bien récupéré cette nuit, rien de dur autour." : "Rien de dur la veille ni le lendemain."
        case .easyOnly:
            return "\(reason ?? "Séance dure à côté"). La séance proposée reste facile."
        case .rest:
            return "\(reason ?? "Récupération en baisse"). Si tu t'entraînes quand même, la séance sera très douce."
        }
    }

    var symbol: String {
        switch level {
        case .go: return "checkmark"
        case .easyOnly: return "tortoise"
        case .rest: return "bed.double"
        }
    }
}

/// Ce que l'app propose, avant que l'utilisateur ne l'ajoute au plan.
struct SessionProposal: Equatable {
    var session: PlannedSession
    /// Version douce ou facile (avis « facile » ou « repos »).
    var isGentle: Bool
    /// Ligne grise : pourquoi la version douce (« Martial cross demain »).
    var reason: String?
    /// « facile », « modérée », « dure » : affichée avec le type.
    var intensityLabel: String
    /// Niveau suivi pour cette séance : peut être plus prudent que l'avis du jour (charge, séances dures de la semaine).
    var level: AdviceLevel = .go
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
    /// Séances faites : une séance passée non faite ne compte pas comme voisine.
    var doneIds: Set<String> = []
    /// Zones avec une douleur marquée deux fois de suite (#44).
    var painZones: Set<BodyZone> = []
    /// Douleurs notées récemment (#169), avec leur jour.
    var recentPains: [RecentPain] = []
    /// Autres sports durs déjà faits : jour (« 2030-03-05 ») → nom.
    var hardSports: [String: String] = [:]
    /// Raison de rester prudent cette semaine (fatigue, risque de blessure, semaine d'avant trop chargée).
    var caution: String?
    /// Séances faites, pour la charge de la semaine et la plus longue course.
    var loads: [LoadItem] = []

    struct RecentPain: Equatable {
        var date: Date
        /// Nil : endroit hors de la liste (« Autre »).
        var zone: BodyZone?
        var marked: Bool
    }

    static let idPrefix = "gen-"
    /// Durées de départ (min) quand le plan n'en donne pas.
    static let defaultRunMinutes = 40
    static let defaultStairsMinutes = 45
    static let defaultMartialMinutes = 45
    /// Version douce : 30 min au plus, −30 % pour les séances d'habitude dures.
    static let gentleCapMinutes = 30
    static let gentleFactor = 0.7
    /// Course : pas plus de +10 % de la plus longue course des 30 jours d'avant (#179).
    static let runCapFactor = 1.1
    static let runCapDays = 30
    /// Une douleur compte encore ce nombre de jours après (comme le retour de séance, #44).
    static let painDays = 3
    /// Durées proposées dans la feuille (nil = Auto).
    static let durationChoices: [Int?] = [nil, 30, 45]

    // MARK: Voisins

    private var calendar: Calendar { PlanCalendar.calendar }

    /// Une séance compte : à venir ou aujourd'hui, ou passée et faite.
    private func counts(_ s: PlannedSession) -> Bool {
        guard let day = s.dayStart else { return false }
        return day >= calendar.startOfDay(for: today) || doneIds.contains(s.id)
    }

    private func onDay(_ date: Date, offset: Int) -> [PlannedSession] {
        guard let d = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)) else { return [] }
        let key = PlanCalendar.string(d)
        return sessions.filter { $0.date == key && counts($0) }
    }

    /// Séances dures la veille et le lendemain de `date`.
    func hardNeighbours(of date: Date) -> (before: PlannedSession?, after: PlannedSession?) {
        (onDay(date, offset: -1).first { $0.countsAsHard }, onDay(date, offset: 1).first { $0.countsAsHard })
    }

    /// « Martial cross demain », « Renfo complet hier ».
    static func reason(before: PlannedSession?, after: PlannedSession?) -> String? {
        if let after { return "\(after.title) demain" }
        if let before { return "\(before.title) hier" }
        return nil
    }

    // MARK: Avis du coach

    /// L'avis affiché en haut de « Générer une séance ». Voir l'ordre en tête du fichier.
    func advice(on date: Date) -> DayAdvice {
        let cal = calendar
        let isToday = cal.isDate(date, inSameDayAs: today)
        if isToday && recovery == .veryLow {
            return DayAdvice(level: .rest, reason: "Récupération nettement en baisse cette nuit")
        }
        let pains = pains(on: date)
        if let pain = pains.first(where: \.marked) { return DayAdvice(level: .rest, reason: Self.reason(pain)) }
        if isToday && recovery == .low {
            return DayAdvice(level: .easyOnly, reason: "Récupération en baisse cette nuit")
        }
        if let zone = painZones.sorted(by: { $0.rawValue < $1.rawValue }).first {
            return DayAdvice(level: .easyOnly,
                             reason: "Douleur (\(zone.label.localizedLowercase)) signalée deux fois, consulte si ça persiste")
        }
        if let pain = pains.first { return DayAdvice(level: .easyOnly, reason: Self.reason(pain)) }
        if let sport = hardSports[PlanCalendar.string(date)] { return DayAdvice(level: .easyOnly, reason: "\(sport) le même jour") }
        let (before, after) = hardNeighbours(of: date)
        if let reason = Self.reason(before: before, after: after) { return DayAdvice(level: .easyOnly, reason: reason) }
        if let eve = cal.date(byAdding: .day, value: -1, to: date), let sport = hardSports[PlanCalendar.string(eve)] {
            return DayAdvice(level: .easyOnly, reason: "\(sport) hier")
        }
        if let key = onDay(date, offset: 1).first(where: \.isKey) {
            return DayAdvice(level: .easyOnly, reason: "\(key.title) demain")
        }
        if let event = settings?.objective.eventDate,
           let left = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: event)).day,
           (0...PlanGenerator.easyDaysBeforeEvent).contains(left) {
            return DayAdvice(level: .easyOnly, reason: left == 0 ? "Jour de l'épreuve" : "Épreuve dans \(left) j")
        }
        if settings != nil {
            let w = week(of: date)
            if w.phase == .taper { return DayAdvice(level: .easyOnly, reason: "Affûtage : garde des forces") }
            if w.isDeload { return DayAdvice(level: .easyOnly, reason: "Semaine allégée : garde des forces") }
        }
        if let caution, isThisWeek(date) { return DayAdvice(level: .easyOnly, reason: caution) }
        return DayAdvice(level: .go, reason: nil, fresh: isToday && recovery == .fresh)
    }

    /// « Douleur notée il y a peu (genou) », « Gêne notée il y a peu ».
    private static func reason(_ pain: RecentPain) -> String {
        let what = pain.marked ? "Douleur notée il y a peu" : "Gêne notée il y a peu"
        return pain.zone.map { "\(what) (\($0.label.localizedLowercase))" } ?? what
    }

    /// Douleurs qui comptent encore le jour `date`.
    private func pains(on date: Date) -> [RecentPain] {
        recentPains.filter { p in
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: p.date), to: calendar.startOfDay(for: date)).day ?? 99
            return (0...Self.painDays).contains(days)
        }
    }

    private func isThisWeek(_ date: Date) -> Bool {
        calendar.isDate(PlanCalendar.monday(of: date), inSameDayAs: PlanCalendar.monday(of: today))
    }

    // MARK: La séance dans sa semaine (#169)

    /// Pourquoi cette séance serait de trop dans sa semaine ; nil : elle y a sa place.
    func overload(_ session: PlannedSession, on date: Date) -> String? {
        let monday = PlanCalendar.monday(of: date)
        let week = sessions.filter { s in
            guard counts(s), let day = s.dayStart else { return false }
            return calendar.isDate(PlanCalendar.monday(of: day), inSameDayAs: monday)
        }
        if let settings, session.countsAsHard {
            let hard = week.filter(\.countsAsHard).count
            if hard >= settings.intensity.hardCap(sessions: week.count + 1) {
                return hard == 1 ? "Déjà une séance dure cette semaine-là" : "Déjà \(hard) séances dures cette semaine-là"
            }
        }
        guard isThisWeek(date), let usual = LoadPlanner.recentWeeks(loads, before: monday)?.average else { return nil }
        let planned = (week + [session]).filter { !doneIds.contains($0.id) }.reduce(0) { sum, s in
            sum + LoadPlanner.minutes(of: s) * Double(s.role.expectedEffort)
        }
        let done = loads.filter { $0.date >= monday && $0.date <= today }.reduce(0) { $0 + $1.load }
        let ratio = (done + planned) / usual
        guard ratio > LoadPlanner.noProgressionRatio else { return nil }
        return "Avec elle, ta semaine serait à +\(Int(((ratio - 1) * 100).rounded())) %"
    }

    // MARK: Proposition

    /// Séances types possibles, dans l'ordre des propositions.
    func kinds(for choice: ActivityChoice, level: AdviceLevel) -> [SessionKind] {
        switch choice {
        case .run: return level == .rest ? [.recoveryRun] : [.easyRun, .recoveryRun]
        case .stairs:
            let stairs = settings?.choice(for: .run)?.variants.contains(.stairs) == true
            return stairs && level == .go ? [.hillsOrStairs, .stairsEndurance] : [.hillsOrStairs]
        case .strength:
            switch level {
            case .go: return [.strengthFull, .strengthUpper, .strengthLower, .runnerCore]
            case .easyOnly: return [.strengthUpper]
            case .rest: return []
            }
        case .martial: return [.martialCrossSolo]
        }
    }

    /// « Autre proposition » change quelque chose : plan du coach, et plusieurs séances types (ou un circuit,
    /// dont les ateliers changent).
    func hasAlternatives(_ choice: ActivityChoice, level: AdviceLevel) -> Bool {
        guard settings != nil else { return false }
        return choice == .martial || kinds(for: choice, level: level).count > 1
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

    /// Plafond d'une course (#179) : +10 % de la plus longue course du plan dans les 30 jours d'avant, arrondi
    /// aux 5 min en dessous (nil : aucune course).
    func runCap(on date: Date) -> Int? {
        let day = calendar.startOfDay(for: date)
        if let done = LoadPlanner.longestRecentRun(loads, now: today, day: min(date, today)) { return Self.capped(done) }
        guard let from = calendar.date(byAdding: .day, value: -Self.runCapDays, to: day) else { return nil }
        let longest = sessions.filter { s in
            guard s.type == .run, !s.isStairs, let d = s.dayStart else { return false }
            return d >= from && d < day
        }.compactMap(\.plannedMinutes).max()
        return longest.map { Self.capped(Double($0)) }
    }

    private static func capped(_ longest: Double) -> Int { max(15, Int(longest * runCapFactor) / 5 * 5) }

    /// Durée de la séance : celle choisie, sinon Auto ; plafonnée en version douce et pour la course.
    func minutes(for choice: ActivityChoice, chosen: Int?, level: AdviceLevel, on date: Date? = nil) -> Int {
        let auto = autoMinutes(for: choice)
        var length = chosen ?? auto
        if level != .go {
            switch choice {
            case .run:
                if level == .rest { length = min(length, Self.gentleCapMinutes) }
            case .strength:
                break
            case .stairs, .martial:
                if chosen == nil { length = Self.rounded5(Double(auto) * Self.gentleFactor) }
                length = min(length, Self.gentleCapMinutes)
            }
        }
        if choice == .run, let date, let cap = runCap(on: date) { length = min(length, cap) }
        return length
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
        let advice = self.advice(on: date)
        let first = propose(choice, on: date, minutes: chosen, variant: variant, id: id, advice: advice)
        guard advice.level == .go, let reason = overload(first.session, on: date) else { return first }
        return propose(choice, on: date, minutes: chosen, variant: variant, id: first.session.id,
                       advice: DayAdvice(level: .easyOnly, reason: reason))
    }

    private func propose(_ choice: ActivityChoice, on date: Date, minutes chosen: Int?, variant: Int,
                         id: String?, advice: DayAdvice) -> SessionProposal {
        let level = advice.level
        let gentle = level != .go
        let key = PlanCalendar.string(date)
        let sessionId = id ?? Self.idPrefix + key + "-" + String(UUID().uuidString.prefix(6)).lowercased()
        let length = self.minutes(for: choice, chosen: chosen, level: level, on: date)
        let painful = painZones.union(pains(on: date).compactMap(\.zone))
        let zones = profile.sparedZones.union(painful)
        // Zone douloureuse : ménagée comme une zone du profil, aussi dans le choix des exercices (SessionBuilder).
        var effectiveProfile = profile
        effectiveProfile.sparedZones = zones
        // Escaliers et martial cross : d'habitude durs, version sans intensité quand l'avis n'est pas au vert.
        let calm = gentle && (choice == .stairs || choice == .martial)

        var session: PlannedSession
        var intensity: SessionIntensity
        let list = kinds(for: choice, level: level)
        // Renfo : gainage si « repos » ; plan importé (pas de moteur) : gainage aussi dès que l'avis n'est pas au vert.
        if choice == .strength && (level == .rest || (settings == nil && gentle)) {
            session = Self.gentleStrength(id: sessionId, date: key)
            intensity = .easy
        } else if let settings {
            var kind = list[variant % list.count]
            // Zones à ménager et zone douloureuse : même remplacement que le moteur (#47, #44).
            kind = WeekComposer.spared(kind, zones: zones).kind
            if !painful.isEmpty && kind.countsAsHard && kind.module == .run { kind = .easyRun }
            var planWeek = self.week(of: date)
            // Autre circuit : ateliers tirés d'un autre départ (rotation par semaine du moteur).
            if kind.module == .martialCross { planWeek.index += variant }
            let builder = SessionBuilder(settings: settings, profile: effectiveProfile, week: planWeek)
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
        if calm {
            let original = session.title
            session = session.lightened(factor: 1, note: "Version facile : \(advice.reason ?? "séance dure à côté")")
            session.title = original + " (facile)"
            intensity = .easy
            // Escaliers : une seule étape en zone 2, à la durée voulue (une étape « libre » n'en a pas).
            if var run = session.run, !run.blocks.isEmpty, !run.blocks[0].steps.isEmpty {
                run.blocks[0].steps[0].goal = StepGoal(type: "time", value: Double(length), unit: "min")
                session.run = run
            }
            // Circuit calme : repos plus longs, donc des tours en moins pour tenir dans la durée.
            while var circuit = session.circuit, circuit.rounds > 1,
                  (session.plannedMinutes ?? 0) > Self.gentleCapMinutes {
                circuit.rounds -= 1
                session.circuit = circuit
            }
        }
        return SessionProposal(session: session, isGentle: gentle, reason: gentle ? advice.reason : nil,
                               intensityLabel: Self.label(intensity), level: level)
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
