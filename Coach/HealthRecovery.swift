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
        let hrv = await quantities(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli))
        let resting = await quantities(.restingHeartRate, unit: Self.bpm)
        // Sommeil : durées « endormi » (toutes phases) additionnées par jour de réveil.
        let sleepQuery = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
                                                 sortDescriptors: [SortDescriptor(\.startDate)])
        let sleepSamples = (try? await sleepQuery.result(for: healthStore)) ?? []
        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        var hours: [Date: Double] = [:]
        for s in sleepSamples where asleep.contains(s.value) {
            let day = Calendar.current.startOfDay(for: s.endDate)
            hours[day, default: 0] += s.endDate.timeIntervalSince(s.startDate) / 3600
        }
        let sleep = hours.map { RecoveryMeasure(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
        return (hrv, resting, sleep)
    }
}
