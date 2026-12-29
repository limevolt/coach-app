// DoneState.swift — quelles séances sont « faites ». L'iPhone est la seule référence :
// il calcule la liste et l'envoie à la montre, qui remplace la sienne (#13, #14).
// Fonctions pures, testées dans CoachTests.

import Foundation

enum DoneState {
    /// Durée pendant laquelle la montre garde une séance qu'elle vient de finir, même si l'iPhone
    /// ne l'a pas encore reçue (le journal voyage en file d'attente).
    static let pendingLifetime: TimeInterval = 24 * 3600

    /// Journal qui rend une séance du plan « faite » : ni minuteur libre, ni archivé.
    static func activeLog(for sessionId: String, in logs: [SessionLog]) -> SessionLog? {
        logs.last { $0.sessionId == sessionId && $0.kind == nil && $0.archivedAt == nil }
    }

    /// Séances du plan marquées faites (triées, pour un envoi stable à la montre).
    static func doneIds(plan: TrainingPlan?, logs: [SessionLog]) -> [String] {
        (plan?.sessions ?? [])
            .map(\.id)
            .filter { activeLog(for: $0, in: logs) != nil }
            .sorted()
    }

    /// Un autre plan (identifiant différent) remplace le plan actuel : ses séances ne doivent pas hériter des
    /// journaux de l'ancien, même avec les mêmes identifiants de séance (ex. « w01-1 » du coach local, #45).
    /// Une nouvelle version du même plan (même identifiant) garde ses séances faites.
    static func isDifferentPlan(current: TrainingPlan?, new: TrainingPlan) -> Bool {
        guard let current else { return true }
        return current.planId != new.planId
    }

    /// Plan réinitialisé : les journaux de séances restent dans l'historique (export)
    /// mais ne sont plus reliés à aucune séance, même si le nouveau plan reprend les mêmes identifiants.
    static func archiving(_ logs: [SessionLog], at date: Date) -> [SessionLog] {
        logs.map { log in
            guard log.kind == nil || log.kind == SessionLog.replacedKind, log.archivedAt == nil else { return log }
            var archived = log
            archived.archivedAt = date
            return archived
        }
    }

    /// Le journal connu, complété par un autre de la même séance : une valeur n'est jamais remplacée par du vide.
    static func completing(_ known: SessionLog, with other: SessionLog) -> SessionLog {
        var log = known
        if known.declared == true { log.completedAt = other.completedAt; log.declared = nil }
        log.rpe = other.rpe ?? known.rpe
        log.note = other.note ?? known.note
        log.sets = other.sets ?? known.sets
        log.chrono = other.chrono ?? known.chrono
        log.doneFraction = other.doneFraction ?? known.doneFraction
        return log
    }

    /// Journal reçu de la montre après une réinitialisation, mais fait avant : il appartient à l'ancien plan.
    static func receiving(_ log: SessionLog, lastReset: Date?) -> SessionLog {
        guard let lastReset, log.kind == nil, log.archivedAt == nil, log.completedAt < lastReset else { return log }
        var archived = log
        archived.archivedAt = lastReset
        return archived
    }

    /// « Marquer comme non faite » : retire les journaux qui rendent la séance faite.
    static func removingActive(_ sessionId: String, from logs: [SessionLog]) -> [SessionLog] {
        logs.filter { !($0.sessionId == sessionId && $0.kind == nil && $0.archivedAt == nil) }
    }

    /// Montre : liste reçue de l'iPhone + séances finies ici que l'iPhone n'a pas encore reçues.
    /// Une séance en attente disparaît dès que l'iPhone la confirme, après `pendingLifetime`,
    /// ou si elle a été finie avant une réinitialisation du plan (`resetAt`).
    static func watchMerge(received: Set<String>, pending: [String: Date], now: Date, resetAt: Date? = nil)
        -> (done: Set<String>, pending: [String: Date]) {
        let stillPending = pending.filter { id, finishedAt in
            !received.contains(id) && now.timeIntervalSince(finishedAt) < pendingLifetime
                && finishedAt > (resetAt ?? .distantPast)
        }
        return (received.union(stillPending.keys), stillPending)
    }
}

/// Demande de l'iPhone : « lance cette séance sur la montre » (#5).
struct StartRequest: Codable, Hashable {
    /// Identifiant d'une séance du plan, ou d'un ancien minuteur libre.
    var id: String
    /// Toujours faux depuis #285 ; gardé pour une montre pas encore à jour.
    var isTimer: Bool
    var sentAt: Date
    /// Vrai : la séance démarre aussitôt sur la montre, sans « Commencer » (choix du propriétaire).
    /// Absent : elle s'ouvre prête.
    var autoStart: Bool? = nil

    /// Une demande trop ancienne est ignorée (ex. montre restée éteinte).
    static let lifetime: TimeInterval = 10 * 60

    func isFresh(now: Date) -> Bool {
        now.timeIntervalSince(sentAt) < Self.lifetime && sentAt.timeIntervalSince(now) < 60
    }
}
