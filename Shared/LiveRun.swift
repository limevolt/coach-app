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

/// Une mesure de la montre : où on en était à cet instant.
struct LiveRunSample: Codable, Equatable {
    /// Secondes de course depuis le départ, pauses exclues.
    var time: Double
    /// Mètres depuis le départ, pauses exclues.
    var distance: Double
    var heartRate: Double?
}

/// Où en est la course. Deux entrées : `tick` chaque seconde (les étapes en temps finissent à l'heure), `update` à
/// chaque distance reçue (toutes les 1 à 10 s). Valeur simple et `Codable` : reprise après une coupure, envoi à l'iPhone.
struct LiveRun: Codable, Equatable {
    enum Event: Equatable {
        case step(Int)
        case finished
        case tooFast, tooSlow, tooHigh, tooLow
    }

    /// Allure calculée sur les 20 dernières secondes : assez stable, assez réactive pour un 400 m.
    static let window = 20.0
    /// Pas d'allure affichée avant 8 s : elle serait fausse.
    static let minWindow = 8.0
    /// À l'arrêt : moins de 0,5 m/s pendant 5 s. On repart au-delà de 1 m/s pendant 3 s.
    static let stopSeconds = 5.0
    static let stopSpeed = 0.5
    static let restartSeconds = 3.0
    static let restartSpeed = 1.0
    /// Plus vite que ça (2:05 au km), c'est un saut du GPS : il ne compte pas dans l'allure.
    static let maxSpeed = 8.0
    /// Mise en route de l'étape, ou après un arrêt : l'allure se cale en 15 s, le pouls en 60 s.
    static let speedGrace = 15.0
    static let heartGrace = 60.0
    /// Temps hors de la cible avant une alerte (un écart bref ne vibre pas), et silence après une alerte.
    static let speedDelay = 8.0
    static let heartDelay = 15.0
    static let alertPause = 45.0

    let steps: [LiveRunStep]
    private(set) var index = 0
    private(set) var finished: Bool
    /// Temps de course à l'horloge ; continue après la dernière étape.
    private(set) var time = 0.0
    /// Dernière mesure reçue.
    private(set) var last = LiveRunSample(time: 0, distance: 0)
    private(set) var stopped = false

    private var stepStart = 0.0
    /// Distance au début de l'étape ; nil tant qu'aucune mesure ne l'encadre.
    private var stepStartDistance: Double? = 0
    /// Mesures de la fenêtre d'allure, sans les sauts du GPS.
    private var recent: [LiveRunSample] = [LiveRunSample(time: 0, distance: 0)]
    private var speedSince = 0.0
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
    var stepSeconds: Double { max(0, time - stepStart) }
    var stepMeters: Double { max(0, last.distance - (stepStartDistance ?? last.distance)) }

    /// Reste de l'étape, dans l'unité de son objectif ; nil pour une étape sans fin.
    var remaining: LiveRunStep.Goal? {
        switch step?.goal {
        case .seconds(let total): return .seconds(max(0, total - stepSeconds))
        case .meters(let total): return .meters(max(0, total - stepMeters))
        case .open, nil: return nil
        }
    }

    /// Vitesse lissée (m/s) dans l'étape en cours ; 0 à l'arrêt, nil tant qu'elle n'est pas fiable.
    var speed: Double? {
        if stopped { return 0 }
        guard let first = recent.first, let end = recent.last, end.time - first.time >= Self.minWindow else { return nil }
        return (end.distance - first.distance) / (end.time - first.time)
    }

    /// L'horloge avance.
    mutating func tick(_ now: Double) -> [Event] {
        time = max(time, now)
        return finishSteps(from: last, to: last)
    }

    /// Nouvelle distance (et pouls), à l'instant où elle a été mesurée. `zone` : la zone (1 à 5) d'un pouls.
    mutating func update(_ sample: LiveRunSample, zone: (Double) -> Int?) -> [Event] {
        // Mesure en retard sur la précédente : ignorée. Distance corrigée à la baisse : jamais de retour en arrière.
        guard sample.time >= last.time else { return [] }
        var sample = sample
        sample.distance = max(sample.distance, last.distance)
        time = max(time, sample.time)
        let previous = last
        last = sample
        var events = finishSteps(from: previous, to: sample)
        guard !finished else { return events }
        follow(sample, after: previous)
        if let alert = alert(sample, zone: zone) { events.append(alert) }
        return events
    }

    /// « Passer », à l'instant de l'appui : étape suivante tout de suite.
    mutating func skip(at now: Double) -> [Event] {
        guard !finished else { return [] }
        var events = tick(now)
        // L'étape venait de finir toute seule : l'appui voulait dire la même chose.
        guard events.isEmpty else { return events }
        begin(at: time, distance: time <= last.time ? last.distance : nil)
        events.append(finished ? .finished : .step(index))
        return events
    }

    // MARK: Étapes

    /// Finit toutes les étapes terminées entre deux mesures (plusieurs si l'écran était éteint), à leur vraie limite.
    private mutating func finishSteps(from a: LiveRunSample, to b: LiveRunSample) -> [Event] {
        var events: [Event] = []
        while !finished {
            if stepStartDistance == nil, b.time >= stepStart {
                let share = b.time > a.time ? max(0, (stepStart - a.time) / (b.time - a.time)) : 1
                let start = a.distance + (b.distance - a.distance) * share
                stepStartDistance = start
                recent = [LiveRunSample(time: stepStart, distance: start)]
            }
            switch steps[index].goal {
            case .open: return events
            case .seconds(let total):
                guard time >= stepStart + total else { return events }
                begin(at: stepStart + total, distance: nil)
            case .meters(let total):
                guard let start = stepStartDistance, b.distance >= start + total else { return events }
                let share = b.distance > a.distance ? max(0, (start + total - a.distance) / (b.distance - a.distance)) : 1
                begin(at: max(stepStart, a.time + (b.time - a.time) * share), distance: start + total)
            }
            events.append(finished ? .finished : .step(index))
        }
        return events
    }

    private mutating func begin(at start: Double, distance: Double?) {
        if index + 1 < steps.count { index += 1 } else { finished = true }
        stepStart = start
        stepStartDistance = distance
        // L'allure repart de zéro : celle de la récup ne compte pas dans l'effort suivant.
        recent = distance.map { [LiveRunSample(time: start, distance: $0)] } ?? []
        speedSince = start
        outside = nil
        lastAlert = nil
    }

    // MARK: Allure

    /// Ajoute une mesure à la fenêtre d'allure ; repère les arrêts, les coupures et les sauts du GPS.
    private mutating func follow(_ sample: LiveRunSample, after previous: LiveRunSample) {
        guard let end = recent.last else { recent = [sample]; return }
        let seconds = sample.time - end.time
        guard seconds > 0 else { return }
        // Long trou (app coupée) : la moyenne serait fausse, on repart.
        if seconds > Self.window { restart(at: sample); return }
        let total = max(0, sample.time - previous.time)
        var meters = total > 0 ? (sample.distance - previous.distance) * min(1, seconds / total) : 0
        if meters / seconds > Self.maxSpeed { meters = (stopped ? 0 : speed ?? 0) * seconds }
        recent.append(LiveRunSample(time: sample.time, distance: end.distance + meters))

        if stopped {
            guard let first = recent.first, let now = recent.last, now.time - first.time >= Self.restartSeconds else { return }
            if (now.distance - first.distance) / (now.time - first.time) >= Self.restartSpeed { stopped = false }
            restart(at: now)
            return
        }
        if let from = recent.last(where: { sample.time - $0.time >= Self.stopSeconds }), let now = recent.last,
           (now.distance - from.distance) / (now.time - from.time) < Self.stopSpeed {
            stopped = true
            restart(at: now)
            return
        }
        // On garde une mesure plus vieille que la fenêtre : la fenêtre reste pleine.
        while recent.count > 2, sample.time - recent[1].time >= Self.window { recent.removeFirst() }
    }

    private mutating func restart(at sample: LiveRunSample) {
        recent = [sample]
        speedSince = sample.time
        outside = nil
    }

    // MARK: Alertes

    private mutating func alert(_ sample: LiveRunSample, zone: (Double) -> Int?) -> Event? {
        /// Au-dessus (vrai) ou en dessous (faux) de la cible ; nil : dedans, ou inconnu.
        var side: Bool?
        let isPace: Bool
        switch steps[index].target {
        case nil: return nil
        case .speed(let slow, let fast):
            isPace = true
            if !stopped, sample.time - speedSince >= Self.speedGrace, let speed {
                side = speed > fast ? true : speed < slow ? false : nil
            }
        case .zone(let target):
            isPace = false
            if sample.time - stepStart >= Self.heartGrace, let bpm = sample.heartRate, let now = zone(bpm) {
                side = now > target ? true : now < target ? false : nil
            }
        }
        guard let high = side else { outside = nil; return nil }
        if outside?.high != high { outside = Outside(high: high, since: sample.time) }
        guard let since = outside?.since, sample.time - since >= (isPace ? Self.speedDelay : Self.heartDelay),
              lastAlert.map({ sample.time - $0 >= Self.alertPause }) ?? true else { return nil }
        lastAlert = sample.time
        return isPace ? (high ? .tooFast : .tooSlow) : (high ? .tooHigh : .tooLow)
    }
}
