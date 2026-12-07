// HealthHeartRate.swift — lecture locale des mesures de fréquence cardiaque dans Santé (#172).
// Sert au temps par zone (`HeartRateZones`) pour le modèle de risque de blessure (#166).
// Lecture seule ; rien n'est envoyé ailleurs. L'accès à la FC est déjà demandé (HealthPermissions).

import Foundation
import HealthKit

extension HealthReader {
    /// Mesures de FC entre `start` et `end` (en général pendant une séance), dans l'ordre.
    func heartRateSamples(from start: Date, to end: Date) async -> [HeartRateSample] {
        guard HKHealthStore.isHealthDataAvailable(), end > start else { return [] }
        // Toutes les mesures qui croisent la période, même commencées avant : `HeartRateZones` les borne.
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        guard let samples = try? await query.result(for: healthStore) else { return [] }
        // Une mesure qui regroupe plusieurs valeurs (`count > 1`, certaines apps) vaut toute sa durée,
        // à sa valeur moyenne. À vérifier sur appareil réel (#172).
        return samples.map {
            HeartRateSample(date: $0.startDate, bpm: $0.quantity.doubleValue(for: Self.bpm),
                            end: $0.count > 1 ? $0.endDate : nil)
        }
    }

    /// FC max de chaque séance enregistrée sur les `months` derniers mois (pour estimer la FC max).
    func workoutMaxHeartRates(months: Int = 12, ending end: Date = .now) async -> [Double] {
        guard HKHealthStore.isHealthDataAvailable(),
              let start = Calendar.current.date(byAdding: .month, value: -months, to: end) else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [])
        guard let workouts = try? await query.result(for: healthStore) else { return [] }
        return workouts.compactMap {
            $0.statistics(for: HKQuantityType(.heartRate))?.maximumQuantity()?.doubleValue(for: Self.bpm)
        }
    }

    /// Zones de l'utilisateur, d'après ses séances des 12 derniers mois ; nil si aucune FC max plausible.
    func heartRateZones(ending end: Date = .now) async -> HeartRateZones? {
        HeartRateZones.estimated(fromWorkoutMaxima: await workoutMaxHeartRates(ending: end))
    }

    /// Temps en zones pendant une séance Santé ; nil si les zones ou les mesures manquent.
    func zoneTime(for activity: HealthActivity, zones: HeartRateZones) async -> ZoneTime? {
        let samples = await heartRateSamples(from: activity.start, to: activity.end)
        guard !samples.isEmpty else { return nil }
        return zones.time(in: samples, from: activity.start, to: activity.end)
    }
}
