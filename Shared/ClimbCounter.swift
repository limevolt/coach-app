// ClimbCounter.swift — compter les montées d'escaliers avec l'altimètre (#10), étape 1 : le calcul, sans écran ni capteur.
// L'appelant donne l'altitude relative (en mètres) et le temps écoulé ; tout le reste se déduit d'ici.
//
// - Une montée va d'un point bas à un point haut. Elle commence quand on quitte le bas (l'attente en bas ne compte pas)
//   et finit quand on arrive en haut (l'attente en haut non plus).
// - Arrêt d'une minute en chemin ou en haut : la montée est finie. Le baromètre dérive : attendre ne doit rien compter.
// - Un palier ou deux marches redescendues ne coupent pas une montée : il faut redescendre d'au moins 3 m.
// - Trop petite (moins de 5 m, ou moins de la moitié de l'escalier connu) : pas comptée.
// - Trop rapide pour des jambes (plus de 1 m par seconde de moyenne) : ascenseur ou erreur du capteur, pas comptée.
// - Mesure absurde, plus vieille que la précédente, ou saut impossible (plus de 3 m par seconde) : ignorée.
// - Plus rien pendant 30 s, ou une pause : déjà en haut depuis 5 s, la montée compte ; encore en train de monter, elle est
//   abandonnée. On repart de la mesure suivante.
// Pas encore réglé, à voir avant de brancher la montre : arrêt de plus d'une minute en chemin (coupe la montée en deux),
// ascenseur suivi d'escaliers (comptés ensemble), attente en bas après une descente (`phase` reste `.descending`).
// Valeurs de départ, à régler après un essai sur de vraies marches.

import Foundation

struct ClimbCounter {
    struct Climb: Codable, Hashable {
        /// Secondes depuis le début de la séance.
        var start: Double
        var end: Double
        var gain: Double
        var averageHeartRate: Int?
        var maxHeartRate: Int?
        var seconds: Double { end - start }
    }

    enum Phase: Equatable { case waiting, climbing, descending }

    static let turnMeters = 3.0
    static let minGainMeters = 5.0
    static let maxClimbSpeed = 1.0
    /// À moins de ça du point bas ou haut, on y est encore : le bruit du baromètre.
    static let levelMeters = 0.6
    static let maxGap = 30.0
    /// Un écart d'au moins 3 m à une vitesse pareille : erreur du capteur.
    static let maxJumpSpeed = 3.0
    /// En haut depuis ce temps : la montée est finie même si on met en pause.
    static let arrivedSeconds = 5.0
    /// Moins de 3 m gagnés en une minute : on ne monte pas.
    static let stillSeconds = 60.0
    /// Hauteur d'une marche courante, pour un escalier donné en nombre de marches.
    static let stepMeters = 0.17

    private struct Sample { var time, altitude: Double; var heartRate: Int? }

    /// Gain minimum d'une montée comptée.
    let minGain: Double
    private(set) var climbs: [Climb] = []
    private(set) var phase: Phase = .waiting
    /// Mesures depuis le dernier point bas (ou haut) confirmé.
    private var recent: [Sample] = []

    /// `steps` : nombre de marches de l'escalier de l'utilisateur, s'il l'a donné.
    init(steps: Int? = nil) {
        minGain = max(Self.minGainMeters, Double(steps ?? 0) * Self.stepMeters / 2)
    }

    var totalGain: Double { climbs.reduce(0) { $0 + $1.gain } }

    /// Montée en cours : temps et mètres depuis le bas ; nil si on ne monte pas.
    var current: (seconds: Double, gain: Double)? {
        guard phase == .climbing, let climb = climb(in: recent), let last = recent.last else { return nil }
        return (last.time - climb.start, climb.gain)
    }

    /// Une mesure de l'altimètre. Rend la montée qui vient de se finir : on redescend, on s'est arrêté, ou les mesures
    /// ont été coupées une fois en haut. `time` : temps écoulé, qui ne recule jamais.
    @discardableResult
    mutating func add(time: Double, altitude: Double, heartRate: Int? = nil) -> Climb? {
        guard time.isFinite, altitude.isFinite, abs(altitude) < 10_000 else { return nil }
        var ended: Climb?
        if let last = recent.last {
            guard time > last.time else { return nil }
            if time - last.time > Self.maxGap {
                ended = pause()
            } else if abs(altitude - last.altitude) >= Self.turnMeters,
                      abs(altitude - last.altitude) / (time - last.time) > Self.maxJumpSpeed {
                return nil
            }
        }
        recent.append(Sample(time: time, altitude: altitude, heartRate: heartRate.flatMap { (30...240).contains($0) ? $0 : nil }))
        switch phase {
        case .waiting, .descending:
            let bottom = lowest(recent)
            if altitude - recent[bottom].altitude >= Self.turnMeters {
                recent.removeFirst(leaving(bottom))
                phase = .climbing
            } else {
                // Rien avant le point bas ne sert plus, ni de plus vieux qu'une minute (dérive du baromètre).
                recent.removeFirst(bottom)
                recent.removeAll { time - $0.time > Self.stillSeconds }
            }
            return ended
        case .climbing:
            let top = highest(recent)
            let done = climb(in: recent)
            guard recent[top].altitude - altitude >= Self.turnMeters else {
                guard isStill(at: time, altitude: recent[top].altitude) else { return nil }
                recent.removeFirst(recent.count - 1)
                phase = .waiting
                return keep(done)
            }
            recent.removeFirst(top)
            phase = .descending
            return keep(done)
        }
    }

    /// Pause : une montée déjà arrivée en haut compte, une montée en cours n'a plus de sens.
    @discardableResult
    mutating func pause() -> Climb? {
        defer { restart() }
        guard phase == .climbing, let last = recent.last, let done = climb(in: recent),
              last.time - done.end >= Self.arrivedSeconds else { return nil }
        return keep(done)
    }

    /// Fin de séance : la dernière montée compte, même sans redescendre.
    @discardableResult
    mutating func finish() -> Climb? {
        defer { restart() }
        return phase == .climbing ? keep(climb(in: recent)) : nil
    }

    private mutating func restart() {
        recent = []
        phase = .waiting
    }

    private mutating func keep(_ climb: Climb?) -> Climb? {
        guard let climb, climb.gain >= minGain, climb.seconds > 0, climb.gain / climb.seconds <= Self.maxClimbSpeed else { return nil }
        climbs.append(climb)
        return climb
    }

    /// Du départ du bas à l'arrivée en haut.
    private func climb(in samples: [Sample]) -> Climb? {
        guard let first = samples.first else { return nil }
        let high = samples[highest(samples)].altitude
        guard let end = samples.firstIndex(where: { $0.altitude >= high - Self.levelMeters }) else { return nil }
        let low = samples[...end].map(\.altitude).min() ?? first.altitude
        let rates = samples[...end].compactMap(\.heartRate)
        return Climb(start: first.time, end: samples[end].time, gain: high - low,
                     averageHeartRate: rates.isEmpty ? nil : Int((Double(rates.reduce(0, +)) / Double(rates.count)).rounded()),
                     maxHeartRate: rates.max())
    }

    private func lowest(_ s: [Sample]) -> Int { s.indices.min { s[$0].altitude < s[$1].altitude } ?? 0 }
    private func highest(_ s: [Sample]) -> Int { s.indices.max { s[$0].altitude < s[$1].altitude } ?? 0 }

    /// Dernière mesure encore au niveau du bas : c'est là qu'on part.
    private func leaving(_ bottom: Int) -> Int {
        recent.lastIndex { $0.altitude <= recent[bottom].altitude + Self.levelMeters } ?? bottom
    }

    /// Rien gagné de sérieux depuis une minute.
    private func isStill(at time: Double, altitude high: Double) -> Bool {
        guard let old = recent.last(where: { time - $0.time >= Self.stillSeconds }) else { return false }
        return high - old.altitude < Self.turnMeters
    }
}
