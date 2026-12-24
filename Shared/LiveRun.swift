// LiveRun.swift — course menée par Coach sur la montre (#244), étape 1 : le calcul, sans écran.
// Étapes en temps ou en distance, allure lissée, alertes d'allure et de zone. La montre donnera le temps de course
// (pauses exclues), la distance et le pouls ; l'iPhone affichera le même état en direct.
// Rien ne l'utilise encore : l'app Exercice mène toujours les courses.
// ⚠️ Fichier partagé : appartient aux deux cibles (dossier Shared/).

import Foundation

/// Une étape de la course, répétitions déroulées.
struct LiveRunStep: Codable, Equatable {
    enum Kind: String, Codable { case warmup, work, recovery, cooldown }
    enum Goal: Codable, Equatable {
        case seconds(Double)
        case meters(Double)
        /// Sans fin : on passe à la suite à la main.
        case open
    }
    enum Target: Codable, Equatable {
        case zone(Int)
        /// Mètres par seconde, du plus lent au plus rapide.
        case speed(slow: Double, fast: Double)
    }

    var kind: Kind
    var goal: Goal
    var target: Target?
    /// Répétition en cours et nombre de répétitions du bloc (1 / 1 hors bloc).
    var repetition = 1
    var repetitions = 1

    /// Le déroulé d'une course du plan ; mêmes refus que l'envoi vers l'app Exercice.
    static func steps(of run: RunWorkout) throws -> [LiveRunStep] {
        var out: [LiveRunStep] = []
        if let step = run.warmup { out.append(try make(step, .warmup)) }
        for block in run.blocks {
            let count = max(1, block.iterations)
            for repetition in 1...count {
                for step in block.steps {
                    var live = try make(step, step.purpose == "recovery" ? .recovery : .work)
                    live.repetition = repetition
                    live.repetitions = count
                    out.append(live)
                }
            }
        }
        if let step = run.cooldown { out.append(try make(step, .cooldown)) }
        return out
    }

    private static func make(_ step: RunStep, _ kind: Kind) throws -> LiveRunStep {
        LiveRunStep(kind: kind, goal: try goal(step.goal), target: try step.alert.map(target))
    }

    private static func goal(_ g: StepGoal) throws -> Goal {
        if g.type == "open" { return .open }
        guard let value = g.value, value > 0 else { throw PlanError.invalid("Durée ou distance manquante dans une étape") }
        switch g.type {
        case "time": return .seconds(g.unit == "s" ? value : value * 60)
        case "distance": return .meters(g.unit == "km" ? value * 1000 : value)
        default: throw PlanError.invalid("Objectif inconnu : \(g.type)")
        }
    }

    private static func target(_ a: StepAlert) throws -> Target {
        switch a.type {
        case "hrZone":
            guard let zone = a.zone, (1...5).contains(zone) else { throw PlanError.invalid("Zone FC invalide (1 à 5)") }
            return .zone(zone)
        case "pace":
            guard let fast = a.min.flatMap(Pace.metersPerSecond), let slow = a.max.flatMap(Pace.metersPerSecond),
                  slow <= fast else { throw PlanError.invalid("Allure invalide (format « 4:50 », min = la plus rapide)") }
            return .speed(slow: slow, fast: fast)
        default: throw PlanError.invalid("Alerte inconnue : \(a.type)")
        }
    }
}

/// Ce que la montre mesure à un instant.
struct LiveRunSample: Codable, Equatable {
    /// Secondes de course depuis le départ, pauses exclues.
    var time: Double
    /// Mètres depuis le départ.
    var distance: Double
    var heartRate: Double?
}

/// Où en est la course. Valeur simple et `Codable` : reprise après une coupure, envoi à l'iPhone.
struct LiveRun: Codable, Equatable {
    enum Event: Equatable {
        case step(Int)
        case finished
        case tooFast, tooSlow, tooHigh, tooLow
    }

    /// Allure calculée sur les 20 dernières secondes : assez stable, assez réactive pour un 400 m.
    static let window = 20.0
    /// Pas d'allure affichée avant 8 s et 10 m : elle serait fausse.
    static let minWindow = 8.0
    static let minWindowMeters = 10.0
    /// Mise en route de l'étape : l'allure se cale en 15 s, le pouls en 60 s.
    static let speedGrace = 15.0
    static let heartGrace = 60.0
    /// Temps hors de la cible avant une alerte (un écart bref ne vibre pas), et silence après une alerte.
    static let speedDelay = 8.0
    static let heartDelay = 15.0
    static let alertPause = 45.0

    let steps: [LiveRunStep]
    private(set) var index = 0
    private(set) var finished: Bool
    private(set) var last = LiveRunSample(time: 0, distance: 0)
    private var stepStart = LiveRunSample(time: 0, distance: 0)
    private var recent: [LiveRunSample] = [LiveRunSample(time: 0, distance: 0)]
    private var outside: Outside?
    private var lastAlert: Double?

    private struct Outside: Codable, Equatable {
        var high: Bool
        var since: Double
    }

    init(steps: [LiveRunStep]) {
        self.steps = steps
        finished = steps.isEmpty
    }

    var step: LiveRunStep? { finished ? nil : steps[index] }
    var next: LiveRunStep? { !finished && index + 1 < steps.count ? steps[index + 1] : nil }

    /// Fait dans l'étape en cours.
    var stepSeconds: Double { max(0, last.time - stepStart.time) }
    var stepMeters: Double { max(0, last.distance - stepStart.distance) }

    /// Reste de l'étape, dans l'unité de son objectif ; nil pour une étape sans fin.
    var remaining: LiveRunStep.Goal? {
        switch step?.goal {
        case .seconds(let total): return .seconds(max(0, total - stepSeconds))
        case .meters(let total): return .meters(max(0, total - stepMeters))
        case .open, nil: return nil
        }
    }

    /// Vitesse lissée (m/s) dans l'étape en cours ; nil tant qu'elle n'est pas fiable. 0 à l'arrêt.
    var speed: Double? {
        guard let first = recent.first, last.time - first.time >= Self.minWindow else { return nil }
        let meters = last.distance - first.distance
        return meters < Self.minWindowMeters ? 0 : meters / (last.time - first.time)
    }

    /// Nouvelle mesure. `zone` : la zone (1 à 5) d'un pouls.
    mutating func update(_ sample: LiveRunSample, zone: (Double) -> Int?) -> [Event] {
        // Mesure en retard ou distance corrigée à la baisse : jamais de retour en arrière.
        guard !finished, sample.time >= last.time else { return [] }
        var sample = sample
        sample.distance = max(sample.distance, last.distance)
        var events: [Event] = []
        // Plusieurs étapes peuvent finir entre deux mesures (app en arrière-plan).
        while let end = endOfStep(before: sample) {
            last = end
            advance(at: end)
            events.append(finished ? .finished : .step(index))
            if finished { return events }
        }
        last = sample
        recent.append(sample)
        // On garde une mesure plus vieille que la fenêtre : la fenêtre reste pleine.
        while recent.count > 2, sample.time - recent[1].time >= Self.window { recent.removeFirst() }
        if let alert = alert(zone: zone) { events.append(alert) }
        return events
    }

    /// « Passer » : étape suivante tout de suite.
    mutating func skip() -> Event? {
        guard !finished else { return nil }
        advance(at: last)
        return finished ? .finished : .step(index)
    }

    /// Instant où l'étape en cours s'est terminée, entre la dernière mesure et celle-ci.
    private func endOfStep(before sample: LiveRunSample) -> LiveRunSample? {
        let seconds = sample.time - last.time, meters = sample.distance - last.distance
        let share: Double
        switch steps[index].goal {
        case .open: return nil
        case .seconds(let total):
            let end = stepStart.time + total
            guard sample.time >= end else { return nil }
            share = seconds > 0 ? (end - last.time) / seconds : 0
        case .meters(let total):
            let end = stepStart.distance + total
            guard sample.distance >= end else { return nil }
            share = meters > 0 ? (end - last.distance) / meters : 0
        }
        let part = min(1, max(0, share))
        return LiveRunSample(time: last.time + seconds * part, distance: last.distance + meters * part,
                             heartRate: sample.heartRate)
    }

    private mutating func advance(at sample: LiveRunSample) {
        if index + 1 < steps.count { index += 1 } else { finished = true }
        stepStart = sample
        // L'allure repart de zéro : celle de la récup ne compte pas dans l'effort suivant.
        recent = [sample]
        outside = nil
        lastAlert = nil
    }

    private mutating func alert(zone: (Double) -> Int?) -> Event? {
        let high: Bool?
        let delay: Double, pace: Bool
        switch steps[index].target {
        case nil: return nil
        case .speed(let slow, let fast):
            guard stepSeconds >= Self.speedGrace, let speed else { return nil }
            // Arrêt complet (feu rouge, lacet) : ce n'est pas « trop lent ».
            high = speed == 0 ? nil : speed > fast ? true : speed < slow ? false : nil
            (delay, pace) = (Self.speedDelay, true)
        case .zone(let target):
            guard stepSeconds >= Self.heartGrace, let bpm = last.heartRate, let now = zone(bpm) else { return nil }
            high = now > target ? true : now < target ? false : nil
            (delay, pace) = (Self.heartDelay, false)
        }
        guard let high else { outside = nil; return nil }
        if outside?.high != high { outside = Outside(high: high, since: last.time) }
        guard let since = outside?.since, last.time - since >= delay,
              last.time - (lastAlert ?? -.infinity) >= Self.alertPause else { return nil }
        lastAlert = last.time
        return pace ? (high ? .tooFast : .tooSlow) : (high ? .tooHigh : .tooLow)
    }
}
