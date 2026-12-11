// PhoneWorkoutRecorder.swift — séance guidée menée par l'iPhone seul (#190) : enregistrée dans Santé
// comme entraînement (type, début, fin, pauses), pour qu'elle compte comme avec la montre.
// La FC éventuelle de la montre portée pendant la séance reste visible dans Santé sur la même période.
// En miroir, c'est la montre qui enregistre : rien ici.

import Foundation
import HealthKit

@MainActor
final class PhoneWorkoutRecorder {
    private let store = HKHealthStore()
    private var pauseStart: Date?
    private(set) var pauses: [DateInterval] = []
    private var saved = false

    func pause(at date: Date = .now) {
        if pauseStart == nil { pauseStart = date }
    }

    func resume(at date: Date = .now) {
        guard let start = pauseStart else { return }
        pauseStart = nil
        if date > start { pauses.append(DateInterval(start: start, end: date)) }
    }

    /// Enregistre une seule fois la séance faite, de `start` à `end`.
    func save(_ session: PlannedSession, start: Date, end: Date) {
        guard !saved, !DemoMode.isOn, end > start, HKHealthStore.isHealthDataAvailable() else { return }
        saved = true
        resume(at: end)
        let events = Self.events(pauses: pauses, start: start, end: end)
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = session.workoutActivity
        configuration.locationType = session.workoutLocation
        let store = store
        Task {
            // Même demande que partout (#108) : rien ne s'affiche si l'utilisateur a déjà répondu.
            try? await HealthPermissions.request(store)
            guard store.authorizationStatus(for: .workoutType()) == .sharingAuthorized else { return }
            let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
            do {
                try await builder.beginCollection(at: start)
                if !events.isEmpty { try await builder.addWorkoutEvents(events) }
                try await builder.endCollection(at: end)
                _ = try await builder.finishWorkout()
            } catch {
                print("Séance non enregistrée dans Santé : \(error)")
            }
        }
    }

    /// Événements pause / reprise, bornés à la séance (Santé retire ces moments de la durée).
    nonisolated static func events(pauses: [DateInterval], start: Date, end: Date) -> [HKWorkoutEvent] {
        pauses.compactMap { p -> [HKWorkoutEvent]? in
            let from = max(p.start, start), to = min(p.end, end)
            guard to > from else { return nil }
            return [HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: from, duration: 0), metadata: nil),
                    HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: to, duration: 0), metadata: nil)]
        }
        .flatMap { $0 }
    }
}
