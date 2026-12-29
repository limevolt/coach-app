// ClimbMeter.swift — montée et descente d'une course (#294), d'après les altitudes reçues.
// ⚠️ Fichier partagé : appartient aux deux cibles (dossier Shared/).

import Foundation

/// L'altitude tremble de quelques mètres même à plat : seul un écart de `step` mètres compte.
struct ClimbMeter: Equatable {
    static let step = 5.0
    /// Mesure trop vague : ignorée.
    static let goodAccuracy = 10.0

    private(set) var up = 0.0
    private(set) var down = 0.0
    private var reference: Double?

    mutating func add(altitude: Double, accuracy: Double) {
        guard accuracy > 0, accuracy <= Self.goodAccuracy else { return }
        guard let last = reference else { reference = altitude; return }
        let change = altitude - last
        guard abs(change) >= Self.step else { return }
        if change > 0 { up += change } else { down -= change }
        reference = altitude
    }

    /// Après une pause : ce qui a été monté entre-temps ne compte pas.
    mutating func rest() { reference = nil }
}
