// CoachChat.swift — la conversation avec le coach (#233), étape 1 : ce qu'il dit, ce qu'on peut répondre et ce que ça
// déclenche. Sans IA, sans écran, sans texte libre : des réponses à toucher (maquette « le coach au cœur de l'app »).
// Fonctions pures, une règle = un test (CoachChatTests).
//
// - Le chat ne décide de rien : chaque réponse finit par une action qui existe déjà (« Adapter », « Pas dispo »…).
// - Un changement qui touche d'autres séances, ou que le coach déconseille, est annoncé et confirmé avant d'être fait.
// - Séance faite, en cours ou disparue entre-temps : le coach le dit, il ne change rien.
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
    case confirm(ChatAction)
}

struct ChatReply: Hashable {
    enum Effect: Hashable { case step(ChatStep), action(ChatAction) }
    var label: String
    var effect: Effect
}

/// Une phrase du coach et les réponses possibles.
struct ChatTurn: Hashable {
    var text: String
    var replies: [ChatReply]
}

struct CoachChat {
    var sessions: [PlannedSession]
    /// Jours d'entraînement (1 = lundi) ; vide : inconnus.
    var trainingDays: Set<Int> = []
    var now: Date
    /// Séance faite ou en cours : elle ne change plus.
    var isLocked: (String) -> Bool = { _ in false }
    /// Ce qu'il faut dire avant de faire (séances déplacées, activité déconseillée) ; nil : rien à signaler.
    var warning: (ChatAction) -> String? = { _ in nil }

    /// Séances et jours proposés : aujourd'hui et les 13 jours suivants, 7 réponses au plus.
    static let horizonDays = 14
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
            return ChatTurn(text: "Quelle séance ?", replies: upcoming.prefix(Self.maxReplies).map {
                reply("\(dayName($0.date)) : \($0.title)", .session($0.id))
            })
        case .session(let id):
            guard let s = editable(id) else { return gone }
            return ChatTurn(text: "\(dayName(s.date)), \(s.title). On change quoi ?", replies: changes(for: s))
        case .duration(let id):
            guard let s = editable(id), !durations(for: s).isEmpty else { return gone }
            return ChatTurn(text: "Tu as combien de temps ?", replies: durations(for: s).map {
                reply(AdaptSessionView.minutesLabel($0), doing: .duration(id, minutes: $0))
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
            guard !plannedDays.isEmpty else { return nothingPlanned }
            return ChatTurn(text: "Pas de souci. Quel jour ?", replies: plannedDays.map {
                reply(dayName($0), doing: .dayOff(DayOff(date: $0, reason: .unavailable)))
            })
        case .otherSport:
            guard !plannedDays.isEmpty else { return nothingPlanned }
            return ChatTurn(text: "Ça compte aussi. Quel jour ?", replies: plannedDays.map { reply(dayName($0), .sportEffort($0)) })
        case .sportEffort(let date):
            return ChatTurn(text: "Plutôt léger ou dur ?", replies: [
                reply("Léger", doing: .dayOff(DayOff(date: date, reason: .easySport))),
                reply("Dur", doing: .dayOff(DayOff(date: date, reason: .hardSport)))
            ])
        case .confirm(let action):
            guard isPossible(action) else { return gone }
            return ChatTurn(text: warning(action) ?? "On fait comme ça ?", replies: [
                ChatReply(label: "Oui", effect: .action(action)), reply("Non", .start)
            ])
        }
    }

    /// L'action a encore un sens au moment de la faire (la séance a pu être lancée, la journée finir).
    func isPossible(_ action: ChatAction) -> Bool {
        switch action {
        case .duration(let id, _), .activity(let id, _): return editable(id) != nil
        case .move(let id, let date):
            guard let s = editable(id) else { return false }
            return isFree(date, for: s) && date >= Day.key(now)
        case .dayOff(let off): return off.date >= Day.key(now)
        case .showProgress: return true
        }
    }

    /// Ce que le coach répond une fois que c'est fait.
    func done(_ action: ChatAction) -> String {
        switch action {
        case .duration(_, let minutes): return "C'est fait : \(AdaptSessionView.minutesLabel(minutes))."
        case .activity(_, let choice): return "C'est fait : \(choice.label)."
        case .move(_, let date): return "C'est fait : \(dayName(date).lowercased())."
        case .dayOff(let off):
            return off.reason == .unavailable ? "\(dayName(off.date)) libéré." : "Noté. \(dayName(off.date)), c'est ton autre sport."
        case .showProgress: return "Voilà où tu en es."
        }
    }

    // MARK: Réponses

    private var startReplies: [ChatReply] {
        (upcoming.isEmpty ? [] : [reply("Changer une séance", .pickSession), reply("Je ne suis pas dispo", .unavailable),
                                  reply("Autre sport", .otherSport)])
            + [ChatReply(label: "Où j'en suis ?", effect: .action(.showProgress))]
    }

    private var gone: ChatTurn { ChatTurn(text: "Je ne peux plus changer cette séance.", replies: startReplies) }
    private var nothingPlanned: ChatTurn { ChatTurn(text: "Rien de prévu dans les deux semaines à venir.", replies: startReplies) }

    private func changes(for s: PlannedSession) -> [ChatReply] {
        var list: [ChatReply] = []
        if !durations(for: s).isEmpty { list.append(reply("La durée", .duration(s.id))) }
        list.append(reply("Le sport", .sport(s.id)))
        if !freeDays(for: s).isEmpty { list.append(reply("Le jour", .day(s.id))) }
        list.append(reply("Pas dispo ce jour-là", doing: .dayOff(DayOff(date: s.date, reason: .unavailable))))
        return list
    }

    private func reply(_ label: String, _ step: ChatStep) -> ChatReply { ChatReply(label: label, effect: .step(step)) }

    /// Une action signalée passe par une confirmation ; les autres se font tout de suite, avec « Annuler ».
    private func reply(_ label: String, doing action: ChatAction) -> ChatReply {
        ChatReply(label: label, effect: warning(action) == nil ? .action(action) : .step(.confirm(action)))
    }

    // MARK: Séances et jours

    private var upcoming: [PlannedSession] {
        let keys = Set(days.map { Day.key($0) })
        return sessions.filter { keys.contains($0.date) && !isLocked($0.id) }.sorted { ($0.date, $0.time ?? "") < ($1.date, $1.time ?? "") }
    }

    private func editable(_ id: String) -> PlannedSession? { upcoming.first { $0.id == id } }

    private var plannedDays: [String] {
        Array(Set(upcoming.map(\.date)).sorted().prefix(Self.maxReplies))
    }

    private func durations(for s: PlannedSession) -> [Int] {
        guard SessionDuration.canAdapt(s) else { return [] }
        let current = s.targetMinutes ?? Int(SessionDuration.baseMinutes(s).rounded())
        return SessionDuration.choices.filter { $0 != SessionDuration.nearestChoice(current) }
    }

    /// Autres activités que celle prévue. « Escaliers » reste à part : il faut un escalier.
    private func sports(for s: PlannedSession) -> [ActivityChoice] {
        (ActivityChoice.tabs + [.stairs]).filter { $0 != s.activity }
    }

    private func isFree(_ date: String, for s: PlannedSession) -> Bool {
        date != s.date && !sessions.contains { $0.date == date }
    }

    /// Jours sans séance : les jours d'entraînement d'abord s'il y en a trop, puis dans l'ordre du calendrier.
    private func freeDays(for s: PlannedSession) -> [String] {
        let free = days.filter { isFree(Day.key($0), for: s) }
        let mine = free.filter { trainingDays.contains(TrainingDays.isoWeekday($0)) }
        let rest = free.filter { !mine.contains($0) }
        return (mine + rest).prefix(Self.maxReplies).map { Day.key($0) }.sorted()
    }

    /// « Aujourd'hui », « Demain », « Samedi », puis « Samedi 16 » au-delà de 6 jours.
    func dayName(_ key: String) -> String {
        guard let day = StrictDate.date(key) else { return key }
        let left = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: day)).day ?? 0
        if left == 0 { return "Aujourd'hui" }
        if left == 1 { return "Demain" }
        let style = Date.FormatStyle(locale: Locale(identifier: "fr_FR"))
        let name = left < 7 ? day.formatted(style.weekday(.wide)) : day.formatted(style.weekday(.wide).day())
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
