// WorkoutManager.swift — enregistre la séance dans Santé (durée, FC, calories)
// La séance apparaît dans l'app Forme, compte dans l'anneau Bouger,
// et les calories actives sont lisibles par les apps de nutrition.

import Foundation
import CoreLocation
import HealthKit
import Observation

@Observable
@MainActor
final class WorkoutManager {
    var heartRate: Double = 0
    var activeCalories: Double = 0
    /// Mètres de la course (#244), et quand la dernière mesure est arrivée.
    var distance: Double = 0
    /// Course menée par Coach : chaque mesure va droit au calcul (`RunTracker`), écran allumé ou non.
    @ObservationIgnored var onRunDistance: ((Double, Date) -> Void)?
    @ObservationIgnored var onRunHeart: ((Double) -> Void)?
    var isActive = false
    /// Séance Santé préparée (Coach ouvert depuis l'iPhone) : capteurs prêts, chrono arrêté.
    var isPrepared = false
    /// Une séance est affichée et commencée (du « Commencer » jusqu'à « Enregistrer » ou la sortie) :
    /// une demande de l'iPhone ne doit pas l'interrompre.
    var sessionInProgress = false
    /// « Commencer » en cours de traitement : bloque un second appel et une préparation concurrente.
    private var isStarting = false
    /// « Abandonner » demandé pendant `start()` : appliqué dès la fin du démarrage (#118).
    private var discardRequested = false
    /// Début et fin de la séance Santé (pour la durée affichée en fin de séance).
    var startedAt: Date?
    /// Pauses de la séance (#187) : total des pauses finies, et début de celle en cours.
    private(set) var pausedTotal: TimeInterval = 0
    private(set) var pausedAt: Date?
    var endedAt: Date?
    var lastError: String?

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private let delegate: LiveDataDelegate
    /// Tracé d'une course menée par Coach : ajouté à l'entraînement Santé à la fin, gardé nulle part ailleurs.
    private var route: HKWorkoutRouteBuilder?
    private var hasRoute = false
    /// Montée et descente de la course en cours (#294).
    private(set) var climb = ClimbMeter()

    init() {
        delegate = LiveDataDelegate()
    }

    /// Mêmes types que l'iPhone (#108) : si l'accès a déjà été donné sur l'iPhone, rien n'est redemandé ici.
    func requestAuthorization() async {
        if DemoMode.isOn { return }
        do {
            try await HealthPermissions.request(store)
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Course menée par Coach (#244) : en plus, le tracé dans l'entraînement. Demandé à part, seulement quand elle sert.
    func requestRunAuthorization() async {
        if DemoMode.isOn { return }
        await requestAuthorization()
        try? await store.requestAuthorization(toShare: HealthPermissions.share.union([HKSeriesType.workoutRoute()]), read: HealthPermissions.read)
    }

    func addRoute(_ locations: [CLLocation]) {
        guard let route, isActive, pausedAt == nil else { return }
        hasRoute = true
        for l in locations { climb.add(altitude: l.altitude, accuracy: l.verticalAccuracy) }
        route.insertRouteData(locations) { _, _ in }
    }

    /// Secondes de course à cette date, pauses exclues ; jamais dans le futur.
    func activeTime(at date: Date) -> Double {
        guard let activeSince else { return 0 }
        return max(0, min(date, pausedAt ?? .now).timeIntervalSince(activeSince))
    }

    /// L'iPhone a ouvert Coach (« Démarrer sur la montre ») : on prépare la séance Santé pour que l'app
    /// reste au premier plan et que les capteurs chauffent, SANS lancer le chrono (#15).
    /// Une séance préparée et jamais commencée est abandonnée au bout de 10 minutes.
    func prepare(_ config: HKWorkoutConfiguration) {
        // La course est enregistrée par l'app Exercice : rien à préparer dans Coach.
        guard !isActive, !isStarting, !sessionInProgress, !DemoMode.isOn,
              config.activityType != .running else { return }
        discardPrepared()
        do {
            let newSession = try HKWorkoutSession(healthStore: store, configuration: config)
            session = newSession
            builder = nil
            newSession.prepare()
            isPrepared = true
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(600))
                guard let self, self.isPrepared, !self.isActive, self.session === newSession else { return }
                self.discardPrepared()
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Abandonne une séance préparée qui n'a pas commencé (rien n'est enregistré dans Santé).
    func discardPrepared() {
        guard isPrepared, !isActive, !isStarting else { return }
        session?.end()
        session = nil
        builder = nil
        isPrepared = false
    }

    /// « Commencer » : le chrono et la séance Santé partent maintenant (jamais avant).
    func start(activity: HKWorkoutActivityType, location: HKWorkoutSessionLocationType) async {
        guard !isActive, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        if DemoMode.isOn {
            // Captures automatiques : séance simulée, avec des valeurs plausibles.
            isActive = true
            startedAt = Date()
            distance = 0
            clearPauses()
            endedAt = nil
            heartRate = 128
            activeCalories = 42
            return
        }
        let config = HKWorkoutConfiguration()
        config.activityType = activity
        config.locationType = location
        // Séance préparée par l'iPhone pour le même type : on la reprend, sinon on repart de zéro.
        // Seulement si le système ne l'a pas arrêtée entre-temps (autre app de sport ouverte…).
        let reusable = isPrepared && session?.state == .prepared && session?.workoutConfiguration.activityType == activity
        let prepared = reusable ? session : nil
        if prepared == nil {
            session?.end()
            session = nil
        }
        isPrepared = false
        do {
            let newSession = try prepared ?? HKWorkoutSession(healthStore: store, configuration: config)
            let newBuilder = newSession.associatedWorkoutBuilder()
            newBuilder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            delegate.onHeartRate = { [weak self] bpm in
                self?.heartRate = bpm
                self?.onRunHeart?(bpm)
            }
            delegate.onDistance = { [weak self] meters, date in
                self?.distance = meters
                self?.onRunDistance?(meters, date)
            }
            delegate.onCalories = { [weak self] kcal in self?.activeCalories = kcal }
            newBuilder.delegate = delegate
            delegate.onEnded = { [weak self] ended in
                // Arrêtée par le système, pas par nous : on garde ce qui est fait.
                guard let self, self.isActive, self.session === ended else { return }
                Task { await self.end() }
            }
            newSession.delegate = delegate
            session = newSession
            builder = newBuilder
            distance = 0
            hasRoute = false
            climb = ClimbMeter()
            route = activity == .running ? HKWorkoutRouteBuilder(healthStore: store, device: nil) : nil

            let startDate = Date()
            newSession.startActivity(with: startDate)
            try await newBuilder.beginCollection(at: startDate)
            // Abandon validé pendant le démarrage : on jette tout au lieu de passer « actif ».
            if discardRequested || session !== newSession {
                discardRequested = false
                if session === newSession { session = nil; builder = nil }
                newSession.end()
                try? await newBuilder.endCollection(at: Date())
                newBuilder.discardWorkout()
                return
            }
            isActive = true
            activeCalories = 0
            startedAt = startDate
            clearPauses()
            endedAt = nil
        } catch {
            lastError = error.localizedDescription
            // Rien n'a démarré : la séance du système ne doit pas rester ouverte.
            let failed = builder
            session?.end()
            session = nil
            builder = nil
            route = nil
            failed?.discardWorkout()
        }
    }

    /// L'app a été coupée en pleine séance : ce qui est mesuré est enregistré dans Santé, rien n'est perdu.
    func recover() async {
        guard !DemoMode.isOn, session == nil, !isStarting, let found = try? await store.recoverActiveWorkoutSession() else { return }
        let builder = found.associatedWorkoutBuilder()
        found.end()
        try? await builder.endCollection(at: .now)
        _ = try? await builder.finishWorkout()
    }

    /// « Abandonner » (#118) : la séance s'arrête et rien n'est enregistré, ni dans Santé ni dans le suivi.
    func discard() async {
        if isStarting { discardRequested = true }
        activeCalories = 0
        if DemoMode.isOn {
            isActive = false
            startedAt = nil
            endedAt = nil
            heartRate = 0
            return
        }
        let session = self.session
        let builder = self.builder
        self.session = nil
        self.builder = nil
        onRunDistance = nil
        onRunHeart = nil
        route?.discard()
        route = nil
        isActive = false
        isPrepared = false
        startedAt = nil
        endedAt = nil
        heartRate = 0
        session?.end()
        if let builder {
            try? await builder.endCollection(at: Date())
            builder.discardWorkout()
        }
    }

    func pause() {
        session?.pause()
        if startedAt != nil, pausedAt == nil { pausedAt = .now }
        climb.rest()
    }

    func resume() {
        session?.resume()
        guard let since = pausedAt else { return }
        pausedTotal += max(0, Date.now.timeIntervalSince(since))
        pausedAt = nil
    }

    /// « Commencer » : les heures de la séance d'avant ne doivent pas s'afficher pendant le « Prêt ? » (#187).
    func resetTimes() {
        guard !isActive, !isStarting else { return }
        startedAt = nil
        endedAt = nil
        clearPauses()
    }

    private func clearPauses() {
        pausedTotal = 0
        pausedAt = nil
    }

    /// Début décalé des pauses : « maintenant − ce début » donne le temps écoulé sans les pauses.
    var activeSince: Date? { startedAt?.addingTimeInterval(pausedTotal) }

    /// Temps de séance sans les pauses, à la fin ou maintenant ; nil avant le départ.
    var activeDuration: TimeInterval? {
        activeSince.map { max(0, (pausedAt ?? endedAt ?? .now).timeIntervalSince($0)) }
    }

    func end() async {
        if DemoMode.isOn, isActive {
            isActive = false
            endedAt = Date()
            return
        }
        guard let session, let builder else { return }
        // On libère tout de suite : un second appel (fin + « Enregistrer ») ne fait rien.
        self.session = nil
        self.builder = nil
        onRunDistance = nil
        onRunHeart = nil
        let route = hasRoute ? self.route : nil
        let climb = self.climb
        self.route = nil
        isActive = false
        endedAt = Date()
        session.end()
        do {
            try await builder.endCollection(at: Date())
            if route != nil {
                try? await builder.addMetadata([HKMetadataKeyElevationAscended: HKQuantity(unit: .meter(), doubleValue: climb.up),
                                                HKMetadataKeyElevationDescended: HKQuantity(unit: .meter(), doubleValue: climb.down)])
            }
            let workout = try await builder.finishWorkout()
            // Tracé refusé ou vide : la course est gardée quand même.
            if let workout, let route { _ = try? await route.finishRoute(with: workout, metadata: nil) }
        } catch {
            lastError = error.localizedDescription
        }
        heartRate = 0
    }
}

@MainActor
final class LiveDataDelegate: NSObject, HKLiveWorkoutBuilderDelegate, HKWorkoutSessionDelegate {
    var onEnded: ((HKWorkoutSession) -> Void)?

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended || toState == .stopped else { return }
        Task { @MainActor in self.onEnded?(workoutSession) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.onEnded?(workoutSession) }
    }

    var onHeartRate: ((Double) -> Void)?
    var onCalories: ((Double) -> Void)?
    var onDistance: ((Double, Date) -> Void)?

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let hrType = HKQuantityType(.heartRate)
        let kcalType = HKQuantityType(.activeEnergyBurned)
        let bpm = collectedTypes.contains(hrType)
            ? workoutBuilder.statistics(for: hrType)?.mostRecentQuantity()?
                .doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
            : nil
        let kcal = collectedTypes.contains(kcalType)
            ? workoutBuilder.statistics(for: kcalType)?.sumQuantity()?.doubleValue(for: .kilocalorie())
            : nil
        let distanceType = HKQuantityType(.distanceWalkingRunning)
        let run = collectedTypes.contains(distanceType) ? workoutBuilder.statistics(for: distanceType) : nil
        let meters = run?.sumQuantity()?.doubleValue(for: .meter())
        let measuredAt = run?.mostRecentQuantityDateInterval()?.end ?? .now
        Task { @MainActor in
            if let meters { self.onDistance?(meters, measuredAt) }
            if let bpm { self.onHeartRate?(bpm) }
            if let kcal { self.onCalories?(kcal) }
        }
    }
}
