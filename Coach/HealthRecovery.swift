// HealthRecovery.swift — lecture locale des mesures de la nuit dans Santé (#186) : variabilité cardiaque,
// FC de repos, sommeil. Lecture seule ; rien n'est envoyé ailleurs.

import Foundation
import HealthKit

extension HealthReader {
    /// Demande la lecture des mesures de la nuit (bouton « Autoriser Santé » des réglages).
    func requestRecoveryAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try await healthStore.requestAuthorization(toShare: [], read: HealthPermissions.recoveryRead)
    }

    /// La lecture des mesures de la nuit a-t-elle déjà été demandée ?
    func wasRecoveryReadRequested() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let status = try? await healthStore.statusForAuthorizationRequest(toShare: [], read: HealthPermissions.recoveryRead)
        return status == .unnecessary
    }

    /// VFC (ms), FC de repos (bpm) et sommeil (heures, comptées le jour du réveil) des `days` derniers jours.
    func recoveryMeasures(days: Int = Recovery.baselineDays, ending end: Date = .now)
        async -> (hrv: [RecoveryMeasure], resting: [RecoveryMeasure], sleep: [RecoveryMeasure]) {
        guard HKHealthStore.isHealthDataAvailable(),
              let start = Calendar.current.date(byAdding: .day, value: -days, to: end) else { return ([], [], []) }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        func quantities(_ id: HKQuantityTypeIdentifier, unit: HKUnit) async -> [RecoveryMeasure] {
            let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: predicate)],
                                                sortDescriptors: [SortDescriptor(\.startDate)])
            let samples = (try? await query.result(for: healthStore)) ?? []
            return samples.map { RecoveryMeasure(date: $0.startDate, value: $0.quantity.doubleValue(for: unit)) }
        }
        // VFC de la nuit seulement (minuit–8 h) : les mesures de la journée ne sont pas comparables.
        let hrv = await quantities(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli))
            .filter { (0..<8).contains(Calendar.current.component(.hour, from: $0.date)) }
        let resting = await quantities(.restingHeartRate, unit: Self.bpm)
        // Sommeil : durées « endormi » (toutes phases, toutes sources) fusionnées par nuit.
        let sleepQuery = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
                                                 sortDescriptors: [SortDescriptor(\.startDate)])
        let sleepSamples = (try? await sleepQuery.result(for: healthStore)) ?? []
        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let segments = sleepSamples.filter { asleep.contains($0.value) }.map { (start: $0.startDate, end: $0.endDate) }
        return (hrv, resting, Recovery.sleepByNight(segments))
    }
}
