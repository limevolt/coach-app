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
//   - Douleur au même endroit deux fois en 14 jours : conseil de consulter, avant toute autre raison.
//   - Douleur marquée dans les 3 jours d'avant : « repos » (« facile » pour l'épaule ou le poignet) ; gêne : « facile ».
//   - « Plutôt facile » aussi : très fatigué, autre sport dur ou qui charge les jambes le jour même ou la veille, sortie
//     longue la veille ; fatigue au plafond ou frein (cette semaine, et au moins les 2 jours qui viennent) ; risque ou
//     semaine dernière très chargée (cette semaine).
//   - « C'est bon, tu peux t'entraîner » sinon.
// La séance elle-même compte (#169) : version facile, avec la raison, si la semaine a déjà ses jours durs, ou si elle
// dépasse le seuil de charge du lundi (1,3, `LoadPlanner.ratio`, cette semaine seulement) ; une course passe à 20-30 min.
// Zone douloureuse sollicitée : séance sans impact (douleur marquée) ou allégée (gêne), comme `FeedbackPlanner` : une
// séance générée n'est plus jamais changée ensuite (#235), elle doit être juste tout de suite.
// Séance proposée selon le niveau :
//   - Course : footing d'endurance fondamentale (un footing facile à côté d'une séance dure reste la norme) ;
//     footing de récupération si « repos ».
//   - Renfo : haut du corps si « facile » ; gainage et mobilité si « repos ».
//   - Escaliers et martial cross : version sans intensité (`lightened` : course en zone 2, circuit calme sans
//     sauts ni sprints), 30 min au plus, intensité « facile ».
//   - Zones à ménager (profil) et zone douloureuse deux fois : `WeekComposer.spared`, comme le moteur.
// Durée : « Auto » = moyenne des séances du même genre dans le plan, sinon une valeur de départ. Une durée
// choisie est respectée, sauf en version douce (30 min au plus) et pour la course : jamais plus de +10 % de la
// plus longue course faite sur les 30 jours d'avant (#179) ; 30 min après plus de 30 jours sans courir ; la plus longue
// prévue si l'app n'a jamais vu de course. Renfo : séries puis exercices retirés pour tenir.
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
    /// Douleurs notées après une séance (#169), avec leur jour.
    var pains: [RecentPain] = []
    /// Jours où l'utilisateur s'est noté très fatigué (« 2030-03-05 »).
    var tiredDays: Set<String> = []
    /// Autres sports déjà faits, durs ou qui chargent les jambes : jour → nom.
    var hardSports: [String: String] = [:]
    var legSports: [String: String] = [:]
    /// Séances du plan remplacées par un autre sport : leur contenu n'a pas été fait.
    var replacedIds: Set<String> = []
    /// Fatigue au plafond ou frein : vaut cette semaine, et au moins les 2 jours qui viennent.
    var fatigue: String?
    /// Raison de rester prudent cette semaine seulement (risque de blessure, semaine d'avant trop chargée).
    var caution: String?
    /// Séances faites, pour la charge de la semaine et la plus longue course.
    var loads: [LoadItem] = []

    struct RecentPain: Equatable {
        var date: Date
        /// Nil : endroit hors de la liste (« Autre »).
        var zone: BodyZone?
        var marked: Bool
    }
    /// Records des WOD (#219).
    var renfoRecords: [String: RenfoRecord] = [:]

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
    /// Après plus de 30 jours sans courir, et quand la semaine est déjà bien remplie.
    static let shortRunMinutes = 30
    static let minRunMinutes = 20
    /// Une douleur marquée ménage encore la zone ce nombre de jours (l'avis, lui, change après `FeedbackPlanner.painDays`).
    static let markedPainDays = 7
    /// Zones qui n'empêchent pas de courir.
    static let armZones: Set<BodyZone> = [.shoulder, .wrist]
    /// Effort prévu d'une version facile.
    static let easyEffort = 4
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
        (onDay(date, offset: -1).first(where: isHard), onDay(date, offset: 1).first(where: isHard))
    }

    /// Séance vraiment dure : ni une version facile déjà générée, ni une séance remplacée par un autre sport.
    private func isHard(_ s: PlannedSession) -> Bool { s.countsAsHard && !Self.isEasyVersion(s) && !replacedIds.contains(s.id) }

    /// Version douce : elle garde le type de la séance d'origine, mais pas sa dureté.
    static func isEasyVersion(_ s: PlannedSession) -> Bool {
        s.title == gentleTitle || [easyNote, noImpactNote].contains { s.coachNote?.hasPrefix($0) == true }
    }

    static let easyNote = "Version facile"
    static let noImpactNote = "Sans impact"
    static let gentleTitle = "Gainage et mobilité"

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
        let recent = pains(on: date, days: FeedbackPlanner.painDays)
        let painLevel: AdviceLevel? = recent.contains { p in p.marked && !(p.zone.map(Self.armZones.contains) ?? false) }
            ? .rest : recent.isEmpty ? nil : .easyOnly
        if let zone = repeatedPain(on: date) {
            return DayAdvice(level: isToday && recovery == .veryLow ? .rest : painLevel ?? .easyOnly,
                             reason: "Douleur (\(zone.label.localizedLowercase)) notée deux fois, consulte si ça persiste")
        }
        if isToday && recovery == .veryLow {
            return DayAdvice(level: .rest, reason: "Récupération nettement en baisse cette nuit")
        }
        if let painLevel, let pain = recent.first(where: \.marked) ?? recent.first, painLevel == .rest || !(isToday && recovery == .low) {
            return DayAdvice(level: painLevel, reason: Self.reason(pain))
        }
        if isToday && recovery == .low {
            return DayAdvice(level: .easyOnly, reason: "Récupération en baisse cette nuit")
        }
        let eve = cal.date(byAdding: .day, value: -1, to: date).map(PlanCalendar.string) ?? ""
        let day = PlanCalendar.string(date)
        if tiredDays.contains(day) || tiredDays.contains(eve) {
            return DayAdvice(level: .easyOnly, reason: tiredDays.contains(day) ? "Très fatigué ce jour-là" : "Très fatigué la veille")
        }
        if let sport = hardSports[day] ?? legSports[day] { return DayAdvice(level: .easyOnly, reason: "\(sport) le même jour") }
        let (before, after) = hardNeighbours(of: date)
        if let reason = Self.reason(before: before, after: after) { return DayAdvice(level: .easyOnly, reason: reason) }
        if let sport = hardSports[eve] ?? legSports[eve] { return DayAdvice(level: .easyOnly, reason: "\(sport) la veille") }
        // Sortie longue la veille : comme le moteur, il faut récupérer.
        if let long = onDay(date, offset: -1).first(where: { $0.role == .longRun && !replacedIds.contains($0.id) }) {
            return DayAdvice(level: .easyOnly, reason: "\(long.title) hier")
        }
        if let key = onDay(date, offset: 1).first(where: { $0.isKey && !Self.isEasyVersion($0) && !replacedIds.contains($0.id) }) {
            return DayAdvice(level: .easyOnly, reason: "\(key.title) demain")
        }
        if let event = settings?.objective.eventDate,
           let left = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: event)).day,
           (0...PlanGenerator.easyDaysBeforeEvent).contains(left) {
            return DayAdvice(level: .easyOnly, reason: left == 0 ? "Jour de l'épreuve" : "Épreuve dans \(left) j")
        }
        // Course officielle (#177) : comme dans le plan, rien de dur juste avant ni pendant la récupération.
        if let race = settings?.stages.first(where: { $0.surrounds(date) }), let left = race.daysUntil(from: date) {
            return DayAdvice(level: left == 0 ? .rest : .easyOnly,
                             reason: left == 0 ? "Jour de ta course" : left > 0 ? "Ta course est dans \(left) j" : "Tu récupères de ta course")
        }
        if settings != nil {
            let w = week(of: date)
            if w.phase == .taper { return DayAdvice(level: .easyOnly, reason: "Affûtage : garde des forces") }
            if w.isDeload { return DayAdvice(level: .easyOnly, reason: "Semaine allégée : garde des forces") }
        }
        if let fatigue, isThisWeek(date) || daysFromToday(date) <= 2 { return DayAdvice(level: .easyOnly, reason: fatigue) }
        if let caution, isThisWeek(date) { return DayAdvice(level: .easyOnly, reason: caution) }
        return DayAdvice(level: .go, reason: nil, fresh: isToday && recovery == .fresh)
    }

    /// « Douleur notée il y a peu (genou) », « Gêne notée il y a peu ».
    private static func reason(_ pain: RecentPain) -> String {
        let what = pain.marked ? "Douleur notée il y a peu" : "Gêne notée il y a peu"
        return pain.zone.map { "\(what) (\($0.label.localizedLowercase))" } ?? what
    }

    private func days(from a: Date, to b: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day ?? .max
    }

    private func daysFromToday(_ date: Date) -> Int { days(from: today, to: date) }

    /// Douleurs notées dans les `days` jours avant `date` (ce jour compris).
    private func pains(on date: Date, days: Int) -> [RecentPain] {
        pains.filter { (0...days).contains(self.days(from: $0.date, to: date)) }
    }

    /// Même zone douloureuse deux fois en 14 jours, comme après une séance (`FeedbackPlanner`).
    private func repeatedPain(on date: Date) -> BodyZone? {
        let zones = pains(on: date, days: FeedbackPlanner.windowDays).compactMap(\.zone)
        return BodyZone.allCases.first { z in zones.filter { $0 == z }.count >= 2 }
    }

    /// Zones à ménager dans la séance : gêne récente, douleur marquée de la semaine, douleur répétée.
    private func painfulZones(on date: Date) -> Set<BodyZone> {
        let marked = pains(on: date, days: Self.markedPainDays).filter(\.marked)
        return Set((pains(on: date, days: FeedbackPlanner.painDays) + marked).compactMap(\.zone) + [repeatedPain(on: date)].compactMap { $0 })
    }

    private func isThisWeek(_ date: Date) -> Bool {
        calendar.isDate(PlanCalendar.monday(of: date), inSameDayAs: PlanCalendar.monday(of: today))
    }

    // MARK: La séance dans sa semaine (#169)

    private func week(around date: Date) -> [PlannedSession] {
        let monday = PlanCalendar.monday(of: date)
        return sessions.filter { s in
            guard counts(s), let day = s.dayStart else { return false }
            return calendar.isDate(PlanCalendar.monday(of: day), inSameDayAs: monday)
        }
    }

    /// Jours durs déjà faits ou prévus : une séance dure de trop dans la semaine de `date` ?
    func hardDaysReached(by session: PlannedSession, on date: Date) -> String? {
        guard let settings, isHard(session) else { return nil }
        let week = week(around: date), monday = PlanCalendar.monday(of: date)
        let sports = hardSports.keys.filter { key in
            StrictDate.date(key).map { calendar.isDate(PlanCalendar.monday(of: $0), inSameDayAs: monday) } ?? false
        }
        let hard = Set(week.filter(isHard).map(\.date) + sports).count
        guard hard > 0, hard >= settings.intensity.hardCap(sessions: week.count + 1) else { return nil }
        return (hard == 1 ? "Déjà un jour exigeant" : "Déjà \(hard) jours exigeants") + (isThisWeek(date) ? " cette semaine" : " cette semaine-là")
    }

    /// La semaine en cours dépasserait-elle le seuil de charge du lundi avec cette séance ?
    func overloads(_ session: PlannedSession, on date: Date) -> Bool {
        let monday = PlanCalendar.monday(of: date)
        guard isThisWeek(date), let next = calendar.date(byAdding: .day, value: 7, to: monday) else { return false }
        var planned = week(around: date).filter { !doneIds.contains($0.id) }
        planned.append(session)
        // À midi : minuit pile, le lundi, tomberait dans la semaine d'avant.
        let items = planned.map { s in
            LoadItem(date: calendar.startOfDay(for: s.dayStart ?? date).addingTimeInterval(12 * 3_600), minutes: LoadPlanner.minutes(of: s),
                     effort: Double(Self.isEasyVersion(s) ? Self.easyEffort : s.role.expectedEffort))
        }
        return (LoadPlanner.ratio(loads.filter { $0.date <= today } + items, weekStart: next) ?? 0) > LoadPlanner.noProgressionRatio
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

    /// Plafond d'une course (#179) : +10 % de la plus longue course faite dans les 30 jours d'avant ; du plan, arrondi
    /// aux 5 min en dessous, si l'app n'a jamais vu de course (nil : aucune non plus).
    func runCap(on date: Date) -> Int? {
        let day = calendar.startOfDay(for: date)
        if let done = LoadPlanner.longestRecentRun(loads, now: today, day: date) {
            return max(15, Int(done * Self.runCapFactor))
        }
        // A déjà couru, mais rien depuis plus de 30 jours : reprise en douceur, comme dans le plan.
        if loads.contains(where: { $0.isRun && !$0.isStairs && $0.date < today }) { return Self.shortRunMinutes }
        guard let from = calendar.date(byAdding: .day, value: -Self.runCapDays, to: day) else { return nil }
        let longest = sessions.filter { s in
            guard s.type == .run, !s.isStairs, let d = s.dayStart else { return false }
            return d >= from && d < day
        }.compactMap(\.plannedMinutes).max()
        return longest.map { max(15, Int(Double($0) * Self.runCapFactor) / 5 * 5) }
    }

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
        guard advice.level == .go else { return first }
        func easier(_ reason: String, minutes: Int?) -> SessionProposal {
            propose(choice, on: date, minutes: minutes, variant: variant, id: first.session.id,
                    advice: DayAdvice(level: .easyOnly, reason: reason), coreOnly: true)
        }
        if let reason = hardDaysReached(by: first.session, on: date) { return easier(reason, minutes: chosen) }
        guard overloads(first.session, on: date) else { return first }
        let full = "Semaine déjà bien remplie"
        guard choice == .run else { return easier(full, minutes: chosen) }
        // Un footing est déjà facile : il devient plus court.
        let length = first.session.plannedMinutes ?? Self.shortRunMinutes
        let short = easier(full, minutes: min(length, Self.shortRunMinutes))
        return overloads(short.session, on: date) ? easier(full, minutes: min(length, Self.minRunMinutes)) : short
    }

    /// `coreOnly` : renfo sans charge (semaine déjà pleine), le haut du corps compterait encore comme une séance dure.
    private func propose(_ choice: ActivityChoice, on date: Date, minutes chosen: Int?, variant: Int,
                         id: String?, advice: DayAdvice, coreOnly: Bool = false) -> SessionProposal {
        let level = advice.level
        let gentle = level != .go
        let key = PlanCalendar.string(date)
        let sessionId = id ?? Self.idPrefix + key + "-" + String(UUID().uuidString.prefix(6)).lowercased()
        let length = self.minutes(for: choice, chosen: chosen, level: level, on: date)
        let painful = painfulZones(on: date)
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
        if choice == .strength && (level == .rest || coreOnly || (settings == nil && gentle)) {
            session = Self.gentleStrength(id: sessionId, date: key)
            intensity = .easy
        } else if let settings {
            var kind = list[variant % list.count]
            // Zones à ménager et zone douloureuse : même remplacement que le moteur (#47, #44).
            kind = WeekComposer.spared(kind, zones: zones).kind
            if !painful.isSubset(of: Self.armZones) && kind.countsAsHard && kind.module == .run { kind = .easyRun }
            var planWeek = self.week(of: date)
            // Autre circuit : ateliers tirés d'un autre départ (rotation par semaine du moteur).
            if kind.module == .martialCross { planWeek.index += variant }
            let builder = SessionBuilder(settings: settings, profile: effectiveProfile, week: planWeek, renfoRecords: renfoRecords)
            var composed = ComposedSession(kind: kind, minutes: length)
            // Renfo (#219) : longueur selon la durée ; avis « doux » : version calme (sans WOD ni sauts).
            if kind.module == .strength { composed.renfoLength = gentle ? .calm : RenfoLength.forMinutes(chosen ?? length) }
            session = builder.build(composed, id: sessionId, date: key)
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
        if session.type == .strength, session.renfo == nil, let chosen, let strength = session.strength {
            session.strength = Self.fitted(strength, minutes: chosen)
        }
        if calm {
            let original = session.title
            session = session.lightened(factor: 1, note: "\(Self.easyNote) : \(advice.reason ?? "séance dure à côté")")
            session.title = original + " (facile)"
            intensity = .easy
            // Escaliers : une course facile en zone 2 à la durée voulue, cadre compris (#178).
            if let run = session.run, run.isContinuous {
                session.run = run.retimedContinuous(to: Double(length))
            }
            // Circuit calme : repos plus longs, donc des tours en moins pour tenir dans la durée.
            while var circuit = session.circuit, circuit.rounds > 1,
                  (session.plannedMinutes ?? 0) > Self.gentleCapMinutes {
                circuit.rounds -= 1
                session.circuit = circuit
            }
        }
        let recent = pains(on: date, days: FeedbackPlanner.painDays).compactMap { p in p.zone.map { (zone: $0, marked: p.marked) } }
            .filter { Self.stresses(session, $0.zone) }
        if !recent.isEmpty {
            let marked = recent.filter(\.marked), hurt = Set((marked.isEmpty ? recent : marked).map(\.zone))
            let names = hurt.map { $0.label.localizedLowercase }.sorted().joined(separator: ", ")
            if !marked.isEmpty {
                session = session.noImpact(note: "\(Self.noImpactNote) (douleur : \(names))", sparing: Set(recent.map(\.zone.rawValue)))
                session.notes = nil
            } else if !calm {
                session = session.painLight(note: "\(Self.easyNote) (gêne : \(names))",
                                            zone: hurt.contains(.knee) ? BodyZone.knee.rawValue : nil)
            }
            intensity = .easy
        }
        var reason = gentle ? advice.reason : nil
        // Quatre à sept jours après une douleur marquée, l'avis est de nouveau bon, mais la zone n'a pas été retestée.
        let healing = Set(pains(on: date, days: Self.markedPainDays).filter(\.marked).compactMap(\.zone))
            .filter { Self.stresses(session, $0) }
        if recent.isEmpty, !healing.isEmpty {
            let names = healing.map { $0.label.localizedLowercase }.sorted().joined(separator: ", ")
            if session.type == .strength {
                session = session.noImpact(note: "\(Self.noImpactNote) (douleur récente : \(names))", sparing: Set(healing.map(\.rawValue)))
                session.notes = nil
            } else if !calm {
                // Déjà sans intensité ni sauts : pas raccourcie une seconde fois.
                session = session.painLight(note: "\(Self.easyNote) (douleur récente : \(names))",
                                            zone: healing.contains(.knee) ? BodyZone.knee.rawValue : nil)
            }
            intensity = .easy
            reason = reason ?? "Douleur récente (\(names))"
        }
        return SessionProposal(session: session, isGentle: gentle || !healing.isEmpty, reason: reason,
                               intensityLabel: Self.label(intensity), level: level)
    }

    /// La séance fait-elle travailler cette zone ? Le pont fessier compte aussi pour les ischios et la hanche.
    static func stresses(_ session: PlannedSession, _ zone: BodyZone) -> Bool {
        session.stressedZones.contains(zone.rawValue)
            || ([.hamstring, .hip].contains(zone) && (session.strength?.exercises ?? []).contains { $0.name.contains("Pont fessier") })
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
        return PlannedSession(id: id, date: date, time: nil, type: .strength, title: gentleTitle,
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
        guard let run = s.run, run.isContinuous else { return s }
        // Cadre d'une course facile (#178) recalculé pour la nouvelle durée totale.
        s.run = run.retimedContinuous(to: Double(minutes))
        s.title = "Footing facile \(minutes) min"
        return s
    }
}

extension PlannedSession {
    /// Séance ajoutée depuis « Générer une séance » (#159) : elle peut être retirée du plan.
    var isGenerated: Bool { id.hasPrefix(SessionGenerator.idPrefix) }
}
