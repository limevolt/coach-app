// WatchTalk.swift — ce que l'iPhone et la montre se disent en plus du plan (#290) : la question du coach, l'essai de la
// course menée par Coach (#244), et ses chiffres en direct.
// ⚠️ Fichier partagé : appartient aux deux cibles (dossier Shared/).

import Foundation

/// Une question du coach, posée aussi sur la montre : ses réponses se touchent, l'iPhone fait le reste.
struct CoachAsk: Codable, Equatable {
    static let answerKey = "coachAnswer"
    /// La question et son jour : « Demain » touché hier désigne toujours le même jour.
    var id: String
    /// Jour où les réponses ont été écrites  ; un autre jour, la montre ne la montre plus.
    var day: Date?
    var text: String
    var replies: [String]

    struct Answer: Codable, Equatable {
        var id: String
        var reply: String
        /// Jour de la question (`CoachAsk.day`).
        var day: Date?
    }
}

/// Envoyé avec chaque plan ; lisible par une montre pas encore à jour (elle l'ignore).
struct WatchExtras: Codable, Equatable {
    static let messageKey = "extras"
    /// « Course menée par Coach » : essai, éteint au départ. Sinon l'app Exercice mène les courses.
    var coachLeadsRuns = false
    /// FC max connue du coach : les zones de la course.
    var maxHeartRate: Double?
    /// Pouls au repos, lu dans Santé ; nil : une valeur courante (`HeartZone.usualRest`).
    var restingHeartRate: Double?
    var ask: CoachAsk?
    /// Durée des séances des jours envoyés, comme l'iPhone l'affiche (identifiant → minutes).
    var minutes: [String: Int]?
}

/// Zones de pouls de Coach : 60, 70, 80 et 90 % de l'écart entre le pouls au repos et la FC max (méthode de Karvonen).
/// En pourcentage de la seule FC max, un footing facile tomberait trop haut (#172).
enum HeartZone {
    static let usualRest = 60.0

    static func of(_ bpm: Double, max: Double?, rest: Double? = nil) -> Int? {
        let low = rest ?? usualRest
        guard let max, max > low + 40, bpm > 0 else { return nil }
        return min(5, Swift.max(1, Int(((bpm - low) / (max - low) * 10).rounded(.down)) - 4))
    }
}

/// « C'était comment ? » : les trois réponses, sur l'échelle de 10 du coach, les mêmes sur l'iPhone et la montre.
/// « Rincé » compte comme trop dur, sinon le coach durcirait la suite ; un défi se fait à fond, il en faut deux de suite.
enum Feeling: String, CaseIterable {
    case easy = "Facile", hard = "Costaud", empty = "Rincé"

    func effort(challenge: Bool) -> Int {
        switch self {
        case .easy: return 2
        case .hard: return 7
        case .empty: return challenge ? 9 : 10
        }
    }
}

extension PlannedSession {
    var hasChallenge: Bool { renfo?.wod != nil }
}

/// Une course menée par Coach, telle que la montre la vit : l'iPhone ouvert la montre en grand.
struct RunLive: Codable, Equatable {
    static let messageKey = "runLive"
    /// L'iPhone affiche la course : la montre envoie ses chiffres en continu.
    static let watchingKey = "runWatching"
    /// Sans demande de l'iPhone (perdue, poignet baissé), les chiffres partent quand même à ce rythme : une longue étape
    /// facile ne change pas d'étape, l'iPhone resterait sans nouvelles.
    static let heartbeat: TimeInterval = 8
    var sessionId: String
    var label: String
    var value: String
    var unit: String
    var line: String
    var upcoming: String?
    /// Allure du moment (« 4:08 »), nil tant qu'elle n'est pas fiable.
    var pace: String?
    var heartRate: Int?
    var meters: Double
    /// Départ décalé des pauses : le chrono de l'iPhone avance tout seul.
    var activeSince: Date
    var pausedAt: Date?
    var isEffort = false
    var ended = false
    /// Étape en temps : l'heure où elle finit. Sans fin : l'heure où elle a commencé. L'iPhone compte seul, à la seconde.
    var stepEnds: Date?
    var stepBegan: Date?
    /// Heure de l'envoi : un message gardé par le système et livré plus tard ne passe pas pour frais.
    var sentAt: Date?
    /// Finie sans être gardée (« Abandonner ») : la course suivante n'est pas cette séance.
    var abandoned: Bool?

    /// Faut-il envoyer maintenant ? `watching` : l'iPhone dit qu'il montre la course, à la seconde.
    static func isDue(sentAt: Date?, watching: Bool, now: Date) -> Bool {
        guard let sentAt else { return true }
        return now.timeIntervalSince(sentAt) >= (watching ? 0.9 : heartbeat)
    }

    /// Le grand chiffre à cet instant ; une distance reste celle que la montre a envoyée.
    func value(at now: Date) -> String {
        guard pausedAt == nil else { return value }
        // La montre passe à l'étape suivante et le dit : d'ici là, zéro.
        if let stepEnds { return LiveRunDisplay.clock(max(0, stepEnds.timeIntervalSince(now)).rounded(.up)) }
        if let stepBegan { return LiveRunDisplay.clock(max(0, now.timeIntervalSince(stepBegan))) }
        return value
    }
}

/// « Course terminée » touché sur l'iPhone : la montre arrête cette course. Sa réponse est la fin de la course
/// (`RunLive.ended`), pas la réception du message.
struct RunStop: Codable, Equatable {
    static let messageKey = "runStop"
    /// Une demande arrivée en retard ne coupe pas la course : l'iPhone a déjà dit que la montre ne répondait pas.
    static let lifetime: TimeInterval = 6
    var sessionId: String
    var askedAt: Date

    func applies(to running: String?, now: Date = .now) -> Bool {
        running == sessionId && now.timeIntervalSince(askedAt) <= Self.lifetime
    }
}
