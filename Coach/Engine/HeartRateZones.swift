// HeartRateZones.swift — temps passé par zone de fréquence cardiaque pendant une séance (#172).
// Sert aux entrées « km intenses » et « séances dures » du modèle de risque de blessure (#166).
// Fonctions pures, testées dans CoachTests (HeartRateZonesTests). Valeurs décidées dans #172.

import Foundation

/// Une mesure de fréquence cardiaque (montre), en battements par minute.
/// `end` est renseigné quand Santé regroupe plusieurs valeurs en une seule mesure (moyenne sur la période).
struct HeartRateSample: Equatable {
    var date: Date
    var bpm: Double
    var end: Date? = nil
}

/// Temps passé au-dessus des deux seuils pendant une séance.
struct ZoneTime: Equatable {
    /// Secondes couvertes par des mesures de FC.
    var measuredSec: Double
    /// Secondes en zone 3 et plus (tempo et au-dessus).
    var intenseSec: Double
    /// Secondes en zone 5.
    var hardSec: Double

    static let zero = ZoneTime(measuredSec: 0, intenseSec: 0, hardSec: 0)

    /// Au moins 2 min cumulées en zone 5.
    var reachesHardZone: Bool { hardSec >= HeartRateZones.hardMinimumSec }

    /// Km en zone 3 et plus : distance × part du temps mesuré passé en zone intense.
    func intenseKm(distanceKm: Double?) -> Double {
        guard let km = distanceKm, km > 0, measuredSec > 0 else { return 0 }
        return km * min(intenseSec / measuredSec, 1)
    }
}

struct HeartRateZones: Equatable {
    var maxHR: Double

    /// Zone 3 et plus (tempo, seuil, fractionné) : un footing facile reste en dessous.
    static let intenseFraction = 0.80
    /// Zone 5.
    static let hardFraction = 0.90
    static let hardMinimumSec: Double = 120
    /// Une mesure vaut jusqu'à la suivante, au plus ce temps (montre retirée, pause…).
    static let maximumGapSec: Double = 60
    /// En zone 5, une mesure isolée compte au plus ce temps : deux mesures espacées ne font pas 2 min.
    static let maximumHardGapSec: Double = 15
    /// FC max de séance plausibles ; au-delà, erreur de capteur.
    static let plausibleMax: ClosedRange<Double> = 130...220

    /// FC max de l'utilisateur : la 2e plus haute FC max de séance plausible (un pic isolé du capteur
    /// ne compte pas). Nil s'il y a moins de 2 séances avec une FC max plausible.
    static func estimated(fromWorkoutMaxima maxima: [Double]) -> HeartRateZones? {
        let plausible = maxima.filter { plausibleMax.contains($0) }.sorted(by: >)
        guard plausible.count >= 2 else { return nil }
        return HeartRateZones(maxHR: plausible[1])
    }

    /// Temps passé au-dessus des seuils. Une mesure ponctuelle vaut jusqu'à la suivante (ou jusqu'à
    /// `end`), au plus `maximumGapSec` (`maximumHardGapSec` pour la zone 5) ; une mesure regroupée
    /// vaut sa propre durée.
    func time(in samples: [HeartRateSample], end: Date) -> ZoneTime {
        guard maxHR > 0 else { return .zero }
        let sorted = samples.sorted { $0.date < $1.date }
        var result = ZoneTime.zero
        for (i, s) in sorted.enumerated() {
            let fraction = s.bpm / maxHR
            let seconds: Double
            let hardSeconds: Double
            if let sampleEnd = s.end, sampleEnd > s.date {
                seconds = min(sampleEnd, end).timeIntervalSince(s.date)
                hardSeconds = seconds
            } else {
                let next = i + 1 < sorted.count ? sorted[i + 1].date : end
                let gap = max(next.timeIntervalSince(s.date), 0)
                seconds = min(gap, Self.maximumGapSec)
                hardSeconds = min(gap, Self.maximumHardGapSec)
            }
            guard seconds > 0 else { continue }
            result.measuredSec += seconds
            if fraction >= Self.intenseFraction { result.intenseSec += seconds }
            if fraction >= Self.hardFraction { result.hardSec += hardSeconds }
        }
        return result
    }

    /// Séance dure (entrée « séances dures ») : 2 min en zone 5, ou séance prévue intense
    /// (fractionné, seuil, escaliers…), ou effort ressenti d'au moins 8/10. La FC monte en retard
    /// sur les efforts courts : le type prévu et le ressenti rattrapent les sprints et les escaliers.
    static func isHardSession(zoneTime: ZoneTime?, plannedIntense: Bool, rpe: Int?) -> Bool {
        plannedIntense || (rpe ?? 0) >= hardRPE || (zoneTime?.reachesHardZone ?? false)
    }

    static let hardRPE = 8
}
