// WatchPayload.swift — séances envoyées de l'iPhone à la montre (#190).
// Avant : tout le plan partait à chaque envoi. Avec les tours de martial cross (#157) et les fiches
// d'exercices, il dépassait la taille permise par WatchConnectivity (environ 65 Ko) : l'envoi échouait
// sans rien dire, la montre gardait un ancien plan (séance du jour introuvable) et « Démarrer » finissait
// en « Montre injoignable ». Les courses marchaient quand même : elles passent par l'app Exercice.
// Maintenant : seulement les jours utiles à la montre, compressés.
// ⚠️ Fichier partagé : appartient aux deux cibles (dossier Shared/).

import Foundation

enum WatchPayload {
    /// Clé du contexte pour les séances compressées (l'ancienne clé « sessions » reste lue par la montre).
    static let sessionsKey = "sessionsZ"
    /// Jours gardés avant et après aujourd'hui. La montre n'affiche que la séance du jour (#139) ;
    /// la marge couvre une séance déplacée ou lancée un autre jour, et quelques jours sans ouvrir l'iPhone.
    static let daysBefore = 2
    static let daysAfter = 7
    /// Au-delà, on n'envoie que le jour même (marge sous la limite de WatchConnectivity).
    static let maxBytes = 50_000

    /// Séances utiles à la montre, de `daysBefore` jours avant à `daysAfter` jours après `today`,
    /// plus la séance `keep` (celle que « Démarrer » demande), quelle que soit sa date.
    static func window(_ sessions: [PlannedSession], today: Date, keep: String? = nil,
                       daysBefore: Int = Self.daysBefore, daysAfter: Int = Self.daysAfter,
                       calendar: Calendar = .current) -> [PlannedSession] {
        let start = calendar.startOfDay(for: today)
        guard let from = calendar.date(byAdding: .day, value: -daysBefore, to: start),
              let to = calendar.date(byAdding: .day, value: daysAfter + 1, to: start) else { return sessions }
        return sessions.filter { s in
            if let keep, s.id == keep { return true }
            guard let day = s.dayStart else { return false }
            return day >= from && day < to
        }
    }

    static func pack(_ data: Data) -> Data? {
        try? (data as NSData).compressed(using: .lzfse) as Data
    }

    static func unpack(_ data: Data) -> Data? {
        try? (data as NSData).decompressed(using: .lzfse) as Data
    }
}
