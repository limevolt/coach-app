// RunTracker.swift — la course menée par Coach (#244) : le GPS, l'horloge et les vibrations autour du calcul (`LiveRun`).
// La distance vient de Santé (la montre y mêle GPS et pas). Le tracé part dans l'entraînement Santé, jamais ailleurs.

import CoreLocation
import Foundation
import Observation
import WatchKit

@Observable
@MainActor
final class RunTracker: NSObject {
    enum GPS { case unknown, denied, searching, ready }

    private(set) var run: LiveRun
    private(set) var gps: GPS = .unknown
    /// Plus de position depuis `gpsTimeout`, alors qu'il y en a eu.
    private(set) var gpsLost = false
    private let maxHeartRate: Double?
    private let restingHeartRate: Double?
    /// Sur tapis : ni GPS, ni tracé.
    let indoor: Bool
    @ObservationIgnored private var hasBegun = false
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var lastFix: Date?
    /// Positions à ajouter au tracé (séance commencée, hors pause).
    @ObservationIgnored var onRoute: (([CLLocation]) -> Void)?

    private static let gpsTimeout: TimeInterval = 15
    /// Au-delà, la position est trop vague pour le tracé.
    private static let goodAccuracy = 50.0

    init(steps: [LiveRunStep], maxHeartRate: Double?, restingHeartRate: Double? = nil, indoor: Bool = false) {
        run = LiveRun(steps: steps)
        self.maxHeartRate = maxHeartRate
        self.restingHeartRate = restingHeartRate
        self.indoor = indoor
        super.init()
    }

    func zone(_ bpm: Double) -> Int? { HeartZone.of(bpm, max: maxHeartRate, rest: restingHeartRate) }

    var display: LiveRunDisplay? { LiveRunDisplay(run, gpsLost: gpsLost, zone: zone) }

    // MARK: GPS

    /// Dès l'écran de départ : le GPS a le temps de se caler.
    func warmUp() {
        guard !indoor else { return }
        if DemoMode.isOn { gps = .ready; return }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .fitness
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() } else { follow() }
    }

    private func follow() {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            // Écran éteint : la séance garde l'app en vie, et ce mode laisse arriver les positions. Jamais avant le départ.
            if hasBegun, (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("location") == true {
                manager.allowsBackgroundLocationUpdates = true
            }
            if gps == .unknown { gps = .searching }
            manager.startUpdatingLocation()
        case .notDetermined: break
        default: gps = .denied
        }
    }

    /// La séance est partie : les positions arrivent aussi écran éteint.
    func began() {
        hasBegun = true
        if !indoor, !DemoMode.isOn { follow() }
    }

    func stop() {
        manager.stopUpdatingLocation()
        if hasBegun, !indoor, !DemoMode.isOn { manager.allowsBackgroundLocationUpdates = false }
        onRoute = nil
    }

    private func received(_ locations: [CLLocation]) {
        let good = locations.filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= Self.goodAccuracy }
        guard let last = good.last else { return }
        gps = .ready
        lastFix = last.timestamp
        gpsLost = false
        onRoute?(good)
    }

    // MARK: Course

    /// Une seconde de plus. `time` : secondes de course, pauses exclues.
    func tick(_ time: Double, now: Date = .now) {
        if let lastFix, now.timeIntervalSince(lastFix) > Self.gpsTimeout { gpsLost = true }
        let events = run.tick(time)
        buzz(events)
        // « 3, 2, 1 » avant l'étape suivante : un petit coup par chiffre.
        if events.isEmpty, run.countdownBeat() != nil { Haptics.tick() }
    }

    func distance(_ meters: Double, heartRate: Double?, at time: Double) {
        buzz(run.update(LiveRunSample(time: time, distance: meters, heartRate: heartRate), zone: zone))
    }

    func heart(_ bpm: Double, at time: Double) { buzz(run.heart(bpm, at: time, zone: zone)) }

    func skip(at time: Double) { buzz(run.skip(at: time)) }

    private func buzz(_ events: [LiveRun.Event]) {
        // Plusieurs étapes finies d'un coup (écran éteint) : une seule vibration, la dernière.
        guard let event = events.last else { return }
        switch event {
        case .step: if run.step?.kind == .work { Haptics.go() } else { Haptics.rest() }
        case .finished: Haptics.done()
        case .tooFast, .tooHigh: Haptics.slowDown()
        case .tooSlow, .tooLow: Haptics.speedUp()
        }
    }
}

extension RunTracker: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in if self.gps == .unknown { self.follow() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.received(locations) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
