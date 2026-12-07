// HeartRateZones.swift — temps passé par zone de fréquence cardiaque pendant une séance (#172).
// Sert aux entrées « km intenses » et « séances dures » du modèle de risque de blessure (#166).
// Fonctions pures, testées dans CoachTests (HeartRateZonesTests). Valeurs décidées dans #172.

import Foundation

/// Une mesure de fréquence cardiaque (montre), en battements par minute.
struct HeartRateSample: Equatable {
    var date: Date
    var bpm: Double
}

/// Temps passé au-dessus des deux seuils pendant une séance.
struct ZoneTime: Equatable {
    /// Secondes en zone 3 et plus (≥ 70 % de la FC max).
    var intenseSec: Double
    /// Secondes en zone 5 (≥ 90 % de la FC max).
    var hardSec: Double

    static let zero = ZoneTime(intenseSec: 0, hardSec: 0)

    /// Séance dure : au moins 2 min cumulées en zone 5.
    var isHard: Bool { hardSec >= HeartRateZones.hardMinimumSec }

    /// Km en zone 3 et plus : distance × part du temps passé en zone intense.
    func intenseKm(distanceKm: Double?, durationSec: Double) -> Double {
        guard let km = distanceKm, km > 0, durationSec > 0 else { return 0 }
        return km * min(intenseSec / durationSec, 1)
    }
}

struct HeartRateZones: Equatable {
    var maxHR: Double

    /// Zone 3 et plus.
    static let intenseFraction = 0.70
    /// Zone 5.
    static let hardFraction = 0.90
    static let hardMinimumSec: Double = 120
    /// Une mesure vaut jusqu'à la suivante, au plus ce temps (montre retirée, pause…).
    static let maximumGapSec: Double = 60
    /// FC max de séance plausibles ; au-delà, erreur de capteur.
    static let plausibleMax: ClosedRange<Double> = 150...220

    /// FC max de l'utilisateur : la plus haute FC max de séance plausible, ou nil si aucune.
    static func estimated(fromWorkoutMaxima maxima: [Double]) -> HeartRateZones? {
        guard let best = maxima.filter({ plausibleMax.contains($0) }).max() else { return nil }
        return HeartRateZones(maxHR: best)
    }

    /// Temps passé au-dessus des seuils. Chaque mesure vaut jusqu'à la suivante (ou jusqu'à `end`),
    /// au plus `maximumGapSec`.
    func time(in samples: [HeartRateSample], end: Date) -> ZoneTime {
        guard maxHR > 0 else { return .zero }
        let sorted = samples.sorted { $0.date < $1.date }
        var result = ZoneTime.zero
        for (i, s) in sorted.enumerated() {
            let next = i + 1 < sorted.count ? sorted[i + 1].date : end
            let seconds = min(max(next.timeIntervalSince(s.date), 0), Self.maximumGapSec)
            let fraction = s.bpm / maxHR
            if fraction >= Self.intenseFraction { result.intenseSec += seconds }
            if fraction >= Self.hardFraction { result.hardSec += seconds }
        }
        return result
    }
}
