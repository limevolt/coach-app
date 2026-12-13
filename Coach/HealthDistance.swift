// HealthDistance.swift — lecture locale des distances d'une course dans Santé, pour le temps d'une séance test
// (#168, lot 3). Lecture seule ; rien n'est envoyé ailleurs. L'accès à la distance est déjà demandé.

import Foundation
import HealthKit

extension HealthReader {
    /// Distances (début, fin, mètres) enregistrées par la séance Santé `activityId` elle-même : pas celles d'un
    /// autre appareil au même moment (iPhone et montre se compteraient deux fois). Vide si rien n'est relié.
    func workoutDistanceSamples(activityId: String) async -> [(start: Date, end: Date, meters: Double)] {
        guard HKHealthStore.isHealthDataAvailable(), let uuid = UUID(uuidString: activityId) else { return [] }
        let find = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: uuid))],
                                           sortDescriptors: [])
        guard let workout = try? await find.result(for: healthStore).first else { return [] }
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.distanceWalkingRunning),
                                         predicate: HKQuery.predicateForObjects(from: workout))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await query.result(for: healthStore) else { return [] }
        return samples.map { (start: $0.startDate, end: $0.endDate, meters: $0.quantity.doubleValue(for: .meter())) }
    }
}
