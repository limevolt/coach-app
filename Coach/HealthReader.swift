// HealthReader.swift — lecture locale d'Apple Santé (rien n'est envoyé ailleurs)

import Foundation
import HealthKit

struct WorkoutSummary {
    var start: Date
    var activity: HKWorkoutActivityType
    var duration: TimeInterval
}

@MainActor
final class HealthReader {
    private let store = HKHealthStore()
    var healthStore: HKHealthStore { store }

    static var bpm: HKUnit { HKUnit.count().unitDivided(by: .minute()) }

    /// Demande l'accès à Santé une seule fois, avec les types de la montre (#108) : lecture pour le
    /// coach, écriture pour les séances enregistrées par la montre.
    func requestAuthorization() async throws {
        try await HealthPermissions.request(store)
    }

    /// L'accès à Santé a-t-il déjà été demandé ? HealthKit ne dit pas ce qui a été autorisé en
    /// lecture (vie privée), seulement si la demande a été faite (#36).
    func wasAuthorizationRequested() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        return await !HealthPermissions.needsRequest(store)
    }

    /// Lecture seule déjà demandée : suffit pour relire les séances (#54), même si les écritures
    /// ajoutées pour la montre (#108) n'ont pas encore été demandées.
    func wasReadRequested() async -> Bool {
        await HealthPermissions.readWasRequested(store)
    }

    /// Coach local (#45) : minutes de course par semaine, en moyenne sur les `weeks` semaines avant `end`
    /// (aujourd'hui, ou le début du plan pour recalculer un ancien plan, #46).
    /// nil si Santé n'est pas disponible, refusé ou sans aucune course (le plan part alors d'une séance test).
    func averageRunMinutesPerWeek(weeks: Int = 8, ending end: Date = .now) async -> Double? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        guard let start = Calendar.current.date(byAdding: .day, value: -7 * weeks, to: end),
              let list = try? await workouts(from: start, to: end) else { return nil }
        let runs = list.filter { $0.activity == .running }
        guard !runs.isEmpty else { return nil }
        return runs.reduce(0) { $0 + $1.duration } / 60 / Double(weeks)
    }

    /// Plus longue course des `days` jours avant `end`, en minutes : la première sortie longue du plan part de là (#168).
    func longestRunMinutes(days: Int = Int(LoadPlanner.longestRunDays), ending end: Date = .now) async -> Double? {
        guard HKHealthStore.isHealthDataAvailable(),
              let start = Calendar.current.date(byAdding: .day, value: -days, to: end),
              let list = try? await workouts(from: start, to: end) else { return nil }
        return LoadPlanner.longest(list.filter { $0.activity == .running }.map { $0.duration / 60 })
    }

    /// Séances par semaine, toutes disciplines sauf la marche et les activités calmes (yoga, étirements…),
    /// en moyenne sur `weeks` semaines : sert à conseiller l'intensité du plan (#57). Nil si rien n'est trouvé.
    func averageSessionsPerWeek(weeks: Int = 8, ending end: Date = .now) async -> Double? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        guard let start = Calendar.current.date(byAdding: .day, value: -7 * weeks, to: end),
              let list = try? await workouts(from: start, to: end) else { return nil }
        let calm: Set<HKWorkoutActivityType> = [.walking, .yoga, .mindAndBody, .flexibility, .cooldown,
                                                 .preparationAndRecovery, .taiChi]
        let sessions = list.filter { !calm.contains($0.activity) }
        guard !sessions.isEmpty else { return nil }
        return Double(sessions.count) / Double(weeks)
    }

    func workouts(from start: Date, to end: Date) async throws -> [WorkoutSummary] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let query = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let workouts = try await query.result(for: store)
        return workouts.map { w in
            WorkoutSummary(start: w.startDate, activity: w.workoutActivityType, duration: w.duration)
        }
    }
}
