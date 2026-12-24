// CoachChat.swift — la conversation avec le coach (#233), étape 1 : ce qu'il dit, ce qu'on peut répondre et ce que ça
// déclenche. Sans IA, sans écran, sans texte libre : des réponses à toucher (maquette « le coach au cœur de l'app »).
// Fonctions pures, une règle = un test (CoachChatTests).
//
// - Le chat ne décide de rien : chaque réponse finit par une action qui existe déjà (« Adapter », « Pas dispo »…).
// - Au moment de toucher une réponse, tout est revérifié (`resolve`) : heure, séance encore à faire, effet réel.
// - Un changement qui touche d'autres séances, que le coach déconseille ou qui ne donne pas ce qu'on demande est annoncé et
//   confirmé avant d'être fait. L'annonce a changé entre-temps : il redemande.
// - Le coach dit ce qui a vraiment été fait (durée obtenue, séances déplacées), pas ce qu'on a demandé.
// - Séance faite, en cours ou disparue entre-temps, ou jour passé : le coach le dit, il ne change rien.
// - Une réponse sans intérêt n'est pas proposée (durée déjà choisie, sport déjà prévu, aucun jour libre).
// - Un même message automatique n'est jamais posté deux fois.

import Foundation

/// Ce qu'une réponse déclenche. Les actions passent par `PlanStore`, comme depuis les écrans.
enum ChatAction: Hashable {
    case duration(String, minutes: Int)
    case activity(String, ActivityChoice)
    case move(String, to: String)
    case dayOff(DayOff)
    case showProgress
}

/// Où en est la conversation.
enum ChatStep: Hashable {
    case start
    /// « Changer une séance » : laquelle ?
    case pickSession
    case session(String)
    case duration(String), sport(String), day(String)
    /// « Je ne suis pas dispo » : quel jour ?
    case unavailable
    /// « Autre sport » : quel jour, puis léger ou dur.
    case otherSport, sportEffort(String)
    /// Suite de la liste des séances.
    case later(Int)
}

struct ChatReply: Hashable {
    enum Effect: Hashable {
        case step(ChatStep)
        case action(ChatAction)
        /// « Oui » à cette annonce.
        case confirmed(ChatAction, announced: String)
    }
    var label: String
    var effect: Effect
}

/// Une phrase du coach et les réponses possibles.
struct ChatTurn: Hashable {
    var text: String
    var replies: [ChatReply]
}

/// Ce qu'une action ferait maintenant, calculé avec le moteur au moment du toucher.
struct ChatPreview: Hashable {
    /// À dire et à confirmer avant ; nil : rien à signaler.
    var announce: String?
    /// À dire une fois que c'est fait.
    var done: String
}

struct CoachChat {
    enum Resolution: Hashable {
        /// Faire l'action, puis dire cette phrase.
        case go(ChatAction, done: String)
        /// Ne rien changer, dire ceci.
        case say(ChatTurn)
    }

    var sessions: [PlannedSession]
    /// Jours d'entraînement (1 = lundi) ; vide : inconnus.
    var trainingDays: Set<Int> = []
    /// Jours libérés (« pas dispo », « autre sport », #232) : jamais proposés pour y mettre une séance.
    var freedDays: Set<String> = []
    var now: Date
    /// Séance faite ou en cours : elle ne change plus.
    var isLocked: (String) -> Bool = { _ in false }
    /// Aujourd'hui et les deux semaines suivantes, 7 réponses au plus à la fois.
    static let horizonDays = 15
    static let maxReplies = 7

    private var cal: Calendar { .current }
    private var days: [Date] {
        let today = cal.startOfDay(for: now)
        return (0..<Self.horizonDays).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
    }

    func turn(_ step: ChatStep) -> ChatTurn {
        switch step {
        case .start:
            return ChatTurn(text: "Qu'est-ce qu'on change ?", replies: startReplies)
        case .pickSession:
            guard !upcoming.isEmpty else { return nothingPlanned }
            return sessionList(from: 0)
        case .later(let first):
            return sessionList(from: first < upcoming.count ? first : 0)
        case .session(let id):
            guard let s = editable(id) else { return gone }
            return ChatTurn(text: "\(dayName(s.date)), \(s.title). On change quoi ?", replies: changes(for: s))
        case .duration(let id):
            guard let s = editable(id), !durations(for: s).isEmpty else { return gone }
            return ChatTurn(text: "Tu as combien de temps ?", replies: durations(for: s).map {
                reply(SessionDuration.label($0), doing: .duration(id, minutes: $0))
            })
        case .sport(let id):
            guard let s = editable(id) else { return gone }
            return ChatTurn(text: "Tu préfères quoi ?", replies: sports(for: s).map {
                reply($0.label, doing: .activity(id, $0))
            })
        case .day(let id):
            guard let s = editable(id) else { return gone }
            let free = freeDays(for: s)
            guard !free.isEmpty else { return ChatTurn(text: "Aucun jour libre dans les deux semaines à venir.", replies: startReplies) }
            return ChatTurn(text: "Quel jour t'arrange ?", replies: free.map { reply(dayName($0), doing: .move(id, to: $0)) })
        case .unavailable:
            guard !daysToFree.isEmpty else {
                return ChatTurn(text: "Rien à libérer dans les deux semaines à venir.", replies: startReplies)
            }
            return ChatTurn(text: "Pas de souci. Quel jour ?", replies: daysToFree.map {
                reply(dayName($0), doing: .dayOff(DayOff(date: $0, reason: .unavailable)))
            })
        case .otherSport:
            // Tous les jours, même sans séance : un sport dur la veille d'une sortie longue compte aussi.
            return ChatTurn(text: "Ça compte aussi. Quel jour ?", replies: days.prefix(Self.maxReplies).map {
                reply(dayName(Day.key($0)), .sportEffort(Day.key($0)))
            })
        case .sportEffort(let date):
            return ChatTurn(text: "Plutôt léger ou dur ?", replies: [
                reply("Léger", doing: .dayOff(DayOff(date: date, reason: .easySport))),
                reply("Dur", doing: .dayOff(DayOff(date: date, reason: .hardSport)))
            ])
        }
    }

    /// Une réponse vient d'être touchée. `shownAt` : quand la question a été posée ; `preview` : l'effet réel, calculé
    /// maintenant (nil : rien ne changerait). À appeler sur un `CoachChat` neuf, avec l'heure et le plan du moment.
    func resolve(_ effect: ChatReply.Effect, shownAt: Date, preview: (ChatAction) -> ChatPreview?) -> Resolution {
        let action: ChatAction, accepted: String?
        switch effect {
        case .step(let step): return .say(turn(step))
        case .action(let a): (action, accepted) = (a, nil)
        case .confirmed(let a, let announced): (action, accepted) = (a, announced)
        }
        // Rien ne change dans le plan : toujours possible.
        if action == .showProgress { return .go(action, done: preview(action)?.done ?? "") }
        // « Demain » touché après minuit : ce n'est plus le même jour.
        guard cal.isDate(shownAt, inSameDayAs: now) else {
            return .say(ChatTurn(text: "On a changé de jour, je repose la question.", replies: startReplies))
        }
        guard isPossible(action) else { return .say(refused(action)) }
        guard let effect = preview(action) else {
            return .say(ChatTurn(text: "Rien à changer.", replies: startReplies))
        }
        if let announce = effect.announce, announce != accepted {
            return .say(ChatTurn(text: announce + " On y va ?", replies: [
                ChatReply(label: "Oui", effect: .confirmed(action, announced: announce)), reply("Non", .start)
            ]))
        }
        return .go(action, done: effect.done)
    }

    /// L'action a encore un sens (la séance a pu être lancée, la journée finir).
    func isPossible(_ action: ChatAction) -> Bool {
        switch action {
        case .duration(let id, _): return editable(id).map(SessionDuration.canAdapt) ?? false
        case .activity(let id, _): return editable(id) != nil
        case .move(let id, let date):
            guard let s = editable(id) else { return false }
            return isFree(date, for: s) && date >= Day.key(now)
        case .dayOff(let off):
            guard off.date >= Day.key(now) else { return false }
            return off.reason != .unavailable || sessions.contains { $0.date == off.date && canFree($0) }
        case .showProgress: return true
        }
    }

    // MARK: Effet réel, dit simplement

    func preview(_ a: DurationAdaptation, asked minutes: Int) -> ChatPreview {
        let real = "environ \(SessionDuration.label(a.estimatedMinutes))"
        let gap = abs(a.estimatedMinutes - minutes) > Int((Double(minutes) * SessionDuration.tolerance).rounded(.up))
        let announce = a.guardNote.map { "\($0) Ça fera \(real)." } ?? (gap ? "Ça fera plutôt \(real)." : nil)
        return ChatPreview(announce: announce, done: "C'est fait : \(real).")
    }

    /// `source` : la séance d'où vient le contenu ; `swap` : les deux séances échangent leur jour.
    func preview(_ choice: ActivityChoice, for slot: PlannedSession, source: PlannedSession?, swap: Bool,
                 advice: String? = nil) -> ChatPreview {
        var parts = advice.map { [$0] } ?? []
        if let source, swap {
            parts.append("Je mets « \(source.title) » \(onDay(slot.date)), et « \(slot.title) » passe \(onDay(source.date)).")
        }
        return ChatPreview(announce: parts.isEmpty ? nil : parts.joined(separator: " "), done: "C'est fait : \(choice.label).")
    }

    /// nil : la journée n'a rien à libérer. `rearrangesOthers` : un autre jour déjà libéré est arrangé autrement.
    func preview(_ change: DayOffChange, rearrangesOthers: Bool) -> ChatPreview? {
        let off = change.dayOff
        if off.reason == .unavailable && change.before.isEmpty && !rearrangesOthers { return nil }
        var parts = change.moved.map { new in
            let old = change.before.first { $0.id == new.id }
            let lighter = new.coachNote != nil && new.coachNote != old?.coachNote
            return "« \(new.title) » passe \(onDay(new.date))\(lighter ? ", allégée" : "")."
        }
        parts += change.dropped.map { "« \($0.title) » saute." }
        parts += change.lightened.map { "« \($0.title) » est allégée." }
        if rearrangesOthers { parts.append("Tes autres jours libérés sont arrangés autrement.") }
        return ChatPreview(announce: parts.isEmpty ? nil : parts.joined(separator: " "),
                           done: off.reason == .unavailable ? freed(off.date) : "Noté : autre sport \(onDay(off.date)).")
    }

    /// Une séance faite, en cours ou générée soi-même reste ce jour-là : le jour n'est pas annoncé libéré.
    private func freed(_ date: String) -> String {
        let staying = sessions.filter { $0.date == date && !canFree($0) }
        guard !staying.isEmpty else { return "\(dayName(date)) libéré." }
        return "C'est fait. " + staying.map { "« \($0.title) » reste\(isLocked($0.id) ? "" : ", c'est toi qui l'as ajoutée")." }.joined(separator: " ")
    }

    func previewMove(to date: String, advice: String? = nil) -> ChatPreview {
        ChatPreview(announce: advice, done: "C'est fait : \(onDay(date)).")
    }

    private func onDay(_ key: String) -> String { dayName(key).lowercased() }

    // MARK: Réponses

    private var startReplies: [ChatReply] {
        (upcoming.isEmpty ? [] : [reply("Changer une séance", .pickSession), reply("Je ne suis pas dispo", .unavailable)])
            + [reply("Autre sport", .otherSport), ChatReply(label: "Où j'en suis ?", effect: .action(.showProgress))]
    }

    private var gone: ChatTurn { ChatTurn(text: "Je ne peux plus changer cette séance.", replies: startReplies) }
    private func refused(_ action: ChatAction) -> ChatTurn {
        switch action {
        case .move(let id, _) where editable(id) != nil: return ChatTurn(text: "Ce jour n'est plus libre.", replies: startReplies)
        case .dayOff: return ChatTurn(text: "Il n'y a plus rien à changer ce jour-là.", replies: startReplies)
        default: return gone
        }
    }
    private var nothingPlanned: ChatTurn { ChatTurn(text: "Rien de prévu dans les deux semaines à venir.", replies: startReplies) }

    private func sessionList(from first: Int) -> ChatTurn {
        let list = upcoming.dropFirst(first).prefix(Self.maxReplies)
        let next = first + list.count
        return ChatTurn(text: "Quelle séance ?", replies: list.map { reply("\(dayName($0.date)) : \($0.title)", .session($0.id)) }
            + (next < upcoming.count ? [reply("Plus tard…", .later(next))] : []))
    }

    private func changes(for s: PlannedSession) -> [ChatReply] {
        var list: [ChatReply] = []
        if !durations(for: s).isEmpty { list.append(reply("La durée", .duration(s.id))) }
        list.append(reply("Le sport", .sport(s.id)))
        if !freeDays(for: s).isEmpty { list.append(reply("Le jour", .day(s.id))) }
        if canFree(s) { list.append(reply("Pas dispo ce jour-là", doing: .dayOff(DayOff(date: s.date, reason: .unavailable)))) }
        return list
    }

    private func reply(_ label: String, _ step: ChatStep) -> ChatReply { ChatReply(label: label, effect: .step(step)) }

    private func reply(_ label: String, doing action: ChatAction) -> ChatReply { ChatReply(label: label, effect: .action(action)) }

    // MARK: Séances et jours

    private var upcoming: [PlannedSession] {
        let keys = Set(days.map { Day.key($0) })
        return sessions.filter { keys.contains($0.date) && !isLocked($0.id) }.sorted { ($0.date, $0.time ?? "") < ($1.date, $1.time ?? "") }
    }

    /// Comme « Adapter » : aussi une séance manquée, ou au-delà de la liste.
    private func editable(_ id: String) -> PlannedSession? { sessions.first { $0.id == id && !isLocked(id) } }

    /// Une séance que « Pas dispo » peut enlever du jour : pas celle qu'on a générée soi-même.
    private func canFree(_ s: PlannedSession) -> Bool { s.date >= Day.key(now) && !isLocked(s.id) && !s.isGenerated }

    private var daysToFree: [String] {
        Array(Set(upcoming.filter(canFree).map(\.date)).sorted().prefix(Self.maxReplies))
    }

    private func durations(for s: PlannedSession) -> [Int] {
        guard SessionDuration.canAdapt(s) else { return [] }
        let current = s.targetMinutes ?? Int(SessionDuration.baseMinutes(s).rounded())
        return SessionDuration.choices.filter { $0 != SessionDuration.nearestChoice(current) }
    }

    /// Autres activités que celle prévue, avec la règle d'« Adapter » : des côtes peuvent devenir une course classique.
    private func sports(for s: PlannedSession) -> [ActivityChoice] {
        (ActivityChoice.tabs + [.stairs]).filter { $0.rank(s) == nil }
    }

    private func isFree(_ date: String, for s: PlannedSession) -> Bool {
        date != s.date && !freedDays.contains(date) && !sessions.contains { $0.date == date }
    }

    /// Jours sans séance : les jours d'entraînement d'abord s'il y en a trop, puis dans l'ordre du calendrier.
    private func freeDays(for s: PlannedSession) -> [String] {
        let free = days.filter { isFree(Day.key($0), for: s) }
        let mine = free.filter { trainingDays.contains(TrainingDays.isoWeekday($0)) }
        let rest = free.filter { !mine.contains($0) }
        return (mine + rest).prefix(Self.maxReplies).map { Day.key($0) }.sorted()
    }

    /// « Hier », « Aujourd'hui », « Demain », « Samedi », puis « Samedi 16 » au-delà de 6 jours ou avant hier.
    func dayName(_ key: String) -> String {
        guard let day = StrictDate.date(key) else { return key }
        let left = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: day)).day ?? 0
        if left == -1 { return "Hier" }
        if left == 0 { return "Aujourd'hui" }
        if left == 1 { return "Demain" }
        let style = Date.FormatStyle(locale: Locale(identifier: "fr_FR"))
        let name = (2..<7).contains(left) ? day.formatted(style.weekday(.wide)) : day.formatted(style.weekday(.wide).day())
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}

// MARK: - Le fil

struct ChatMessage: Codable, Hashable, Identifiable {
    var id = UUID()
    var date: Date
    var fromCoach: Bool
    var text: String
    /// Événement qui a déclenché le message (« effort-<séance> ») : jamais posté deux fois.
    var event: String?
}

/// Messages gardés sur l'iPhone. La pastille de la bulle compte ceux du coach arrivés depuis la dernière ouverture.
struct ChatThread: Codable, Hashable {
    private(set) var messages: [ChatMessage] = []
    private(set) var readUntil: Date?
    /// Événements déjà postés, gardés même quand leur message est effacé.
    private(set) var events: [String] = []

    static let keptMessages = 100
    static let keptEvents = 300

    var unread: Int { messages.filter { $0.fromCoach && $0.event != nil && $0.date > (readUntil ?? .distantPast) }.count }

    /// Message automatique du coach ; faux s'il a déjà été posté.
    @discardableResult
    mutating func post(_ text: String, event: String, at date: Date) -> Bool {
        guard !events.contains(event) else { return false }
        events = Array((events + [event]).suffix(Self.keptEvents))
        add(ChatMessage(date: date, fromCoach: true, text: text, event: event))
        return true
    }

    /// Une réponse touchée, puis ce que le coach répond.
    mutating func exchange(_ reply: String, answer: String, at date: Date) {
        add(ChatMessage(date: date, fromCoach: false, text: reply))
        add(ChatMessage(date: date, fromCoach: true, text: answer))
    }

    mutating func markRead(at date: Date) { readUntil = max(readUntil ?? date, date) }

    private mutating func add(_ message: ChatMessage) { messages = Array((messages + [message]).suffix(Self.keptMessages)) }
}
