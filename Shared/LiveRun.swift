// LiveRun.swift — course menée par Coach sur la montre (#244), étape 1 : le calcul, sans écran.
// Étapes en temps ou en distance, allure lissée, alertes d'allure et de zone. La montre donnera le temps de course
// (pauses exclues), la distance et le pouls ; l'iPhone affichera le même état en direct.
// Utilisé quand le réglage « Course menée par Coach » est allumé ; sinon l'app Exercice mène les courses.
// ⚠️ Fichier partagé : appartient aux deux cibles (dossier Shared/).

import Foundation

/// Une étape de la course, répétitions déroulées.
struct LiveRunStep: Codable, Equatable {
    /// `ready` : échauffement fini, l'effort attend que l'on soit à sa place (bas des escaliers, piste). La course enregistre.
    enum Kind: String, Codable { case warmup, ready, work, recovery, cooldown }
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
        if let step = run.warmup {
            var live = try make(step, .warmup)
            live.target = live.target ?? .zone(LiveRun.warmupZone)
            out.append(live)
            if try waits(before: run.blocks.first?.steps.first) { out.append(LiveRunStep(kind: .ready, goal: .open)) }
        }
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

    /// Un effort attend ; une course facile s'enchaîne.
    private static func waits(before step: RunStep?) throws -> Bool {
        guard let step else { return false }
        if case .zone(let zone) = try step.alert.map(target) { return zone > 2 }
        return true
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

/// Où en est la course. Trois entrées : `tick` chaque seconde (les étapes en temps finissent à l'heure), `update` à
/// chaque distance reçue (toutes les 1 à 10 s), `heart` pour un pouls reçu seul. Valeur simple et `Codable` : reprise après une coupure, envoi à l'iPhone.
struct LiveRun: Codable, Equatable {
    enum Event: Codable, Equatable {
        case step(Int)
        case finished
        case tooFast, tooSlow, tooHigh, tooLow
    }

    /// L'allure se lit par tronçons de 5 s au moins (les distances arrivent par à-coups), sur les 20 dernières secondes et
    /// 3 tronçons au moins. Dès 3 tronçons, le plus rapide et le plus lent sont écartés : un saut du GPS ou deux pas de côté
    /// ne changent rien.
    static let stretch = 5.0
    static let window = 20.0
    static let minStretches = 3
    /// Pas d'allure affichée avant 8 s : elle serait fausse.
    static let minWindow = 8.0
    /// À l'arrêt : un tronçon à moins de 0,5 m/s. On repart dès 0,7 m/s pendant 3 s (une côte raide en marchant).
    static let stopSpeed = 0.5
    static let restartSeconds = 3.0
    static let restartSpeed = 0.7
    /// Le pouls monte pendant deux minutes : pas d'« Accélère » avant.
    static let heartRise = 120.0
    /// À l'échauffement, on monte en douceur : pas avant cinq minutes.
    static let warmupRise = 300.0
    /// Échauffement sans consigne : on reste facile.
    static let warmupZone = 2
    /// « Passer » juste après un changement d'étape : c'est le même appui, ou l'étape vient de finir toute seule.
    static let skipPause = 2.0
    /// Mise en route de l'étape, ou après un arrêt : l'allure se cale en 15 s, le pouls en 60 s. Rien à l'arrêt.
    static let speedGrace = 15.0
    static let heartGrace = 60.0
    /// Temps hors de la cible avant une alerte (un écart bref ne vibre pas), et silence après une alerte.
    static let speedDelay = 8.0
    static let heartDelay = 15.0
    static let alertPause = 45.0
    static let heartValidity = 10.0
    /// Les distances arrivent toutes les 1 à 10 s : sans nouvelle depuis 12 s, l'allure n'est plus sûre.
    static let speedValidity = 12.0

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
    /// Bornes des tronçons de la fenêtre d'allure.
    private var recent: [LiveRunSample] = [LiveRunSample(time: 0, distance: 0)]
    /// Début de l'étape, ou dernière reprise après un arrêt ou une coupure.
    private var steadySince = 0.0
    private var heartAt: Double?
    /// Dernier changement d'étape vu.
    private var changedAt: Double?
    private var outside: Outside?
    private var lastAlert: Double?
    /// « Accélère » a déjà vibré dans cette étape facile : ensuite, seulement le mot à l'écran.
    private var nudged = false
    /// Dernier chiffre du décompte déjà vibré dans cette étape.
    private var counted: Int?
    /// Alerte à l'écran : elle reste jusqu'au retour dans la cible, même quand la vibration se tait. À n'afficher que si
    /// `aim` est encore connu.
    private(set) var warning: Event?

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

    /// Vitesse lissée (m/s) dans l'étape en cours ; 0 à l'arrêt, nil tant qu'elle n'est pas fiable, ou plus de distance reçue.
    var speed: Double? {
        guard let first = recent.first, let end = recent.last, time - last.time <= Self.speedValidity else { return nil }
        if stopped { return 0 }
        guard end.time - first.time >= Self.minWindow else { return nil }
        var kept = stretches.sorted { $0.speed < $1.speed }
        if kept.count >= Self.minStretches { kept = Array(kept.dropFirst().dropLast()) }
        return kept.reduce(0) { $0 + $1.meters } / kept.reduce(0) { $0 + $1.seconds }
    }

    private struct Stretch {
        var seconds, meters: Double
        var speed: Double { meters / seconds }
    }

    private var stretches: [Stretch] {
        zip(recent, recent.dropFirst()).map { Stretch(seconds: $1.time - $0.time, meters: $1.distance - $0.distance) }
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
        // Distance reçue sans pouls : le dernier pouls vaut encore quelques secondes.
        if sample.heartRate != nil {
            heartAt = sample.time
        } else if let heartAt, sample.time - heartAt <= Self.heartValidity {
            sample.heartRate = last.heartRate
        }
        time = max(time, sample.time)
        let previous = last
        last = sample
        var events = finishSteps(from: previous, to: sample)
        guard !finished else { return events }
        follow(sample)
        if let alert = alert(sample, zone: zone) { events.append(alert) }
        return events
    }

    /// Pouls reçu seul, entre deux distances.
    mutating func heart(_ bpm: Double, at now: Double, zone: (Double) -> Int?) -> [Event] {
        var events = tick(now)
        guard !finished else { return events }
        last.heartRate = bpm
        heartAt = now
        if case .zone = steps[index].target, let alert = alert(LiveRunSample(time: now, distance: last.distance, heartRate: bpm), zone: zone) {
            events.append(alert)
        }
        return events
    }

    /// « Passer », à l'instant de l'appui : étape suivante tout de suite.
    mutating func skip(at now: Double) -> [Event] {
        guard !finished else { return [] }
        var events = tick(now)
        // L'étape venait de finir toute seule, ou double appui : l'appui voulait dire la même chose.
        guard events.isEmpty, changedAt.map({ time - $0 >= Self.skipPause }) ?? true else { return events }
        begin(at: time, distance: time <= last.time ? last.distance : nil)
        events.append(finished ? .finished : .step(index))
        return events
    }

    /// Où l'on est par rapport à la cible, sans attendre l'alerte ; nil : pas de cible, ou mesure pas encore fiable.
    enum Aim: Equatable { case below, inside, above }

    func aim(zone: (Double) -> Int?) -> Aim? {
        guard !stopped else { return nil }
        switch step?.target {
        case .speed(let slow, let fast):
            guard let speed else { return nil }
            // Comparé à la seconde par kilomètre, comme à l'écran : « 4:00 » est dans une cible qui commence à 4:00.
            func pace(_ v: Double) -> Double { (1000 / v).rounded() }
            return pace(speed) < pace(fast) ? .above : pace(speed) > pace(slow) ? .below : .inside
        case .zone(let target):
            guard let now = heartRate.flatMap(zone) else { return nil }
            return now > target ? .above : now < target ? .below : .inside
        case nil: return nil
        }
    }

    /// Dernier pouls reçu, tant qu'il vaut encore quelque chose.
    var heartRate: Double? {
        guard let heartAt, time - heartAt <= Self.heartValidity else { return nil }
        return last.heartRate
    }

    // MARK: Décompte

    /// 3, 2, 1 avant la fin de l'étape ; en distance, d'après l'allure du moment. Nil : plus tard, à l'arrêt, ou étape sans fin.
    var countdown: Int? {
        let left: Double
        switch remaining {
        case .seconds(let s): left = s
        case .meters(let m):
            guard let speed, speed > Self.restartSpeed else { return nil }
            left = m / speed - (time - last.time)
        case .open, nil: return nil
        }
        return left > 0 && left <= 3 ? Int(left.rounded(.up)) : nil
    }

    /// Le chiffre à faire vibrer maintenant, une seule fois chacun, en descendant.
    mutating func countdownBeat() -> Int? {
        guard let countdown, countdown < counted ?? 4 else { return nil }
        counted = countdown
        return countdown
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
        changedAt = time
        stepStartDistance = distance
        // L'allure repart de zéro : celle de la récup ne compte pas dans l'effort suivant.
        recent = distance.map { [LiveRunSample(time: start, distance: $0)] } ?? []
        steadySince = start
        outside = nil
        lastAlert = nil
        nudged = false
        counted = nil
        warning = nil
    }

    // MARK: Allure

    /// Ajoute un tronçon à la fenêtre d'allure ; repère les arrêts et les coupures.
    private mutating func follow(_ sample: LiveRunSample) {
        guard let end = recent.last else { recent = [sample]; return }
        let seconds = sample.time - end.time
        // Deuxième distance au même instant : elle complète la première.
        guard seconds > 0 else { recent[recent.count - 1].distance = max(end.distance, sample.distance); return }
        // Long trou (app coupée) : la moyenne serait fausse, on repart.
        if seconds > Self.window { restart(at: sample); return }
        guard seconds >= (stopped ? Self.restartSeconds : Self.stretch) else { return }
        let speed = (sample.distance - end.distance) / seconds
        if stopped || speed < Self.stopSpeed {
            stopped = speed < (stopped ? Self.restartSpeed : Self.stopSpeed)
            restart(at: sample)
            return
        }
        recent.append(sample)
        // On garde une borne plus vieille que la fenêtre : la fenêtre reste pleine.
        while recent.count > Self.minStretches + 1, sample.time - recent[1].time >= Self.window { recent.removeFirst() }
    }

    private mutating func restart(at sample: LiveRunSample) {
        recent = [sample]
        steadySince = sample.time
        outside = nil
        warning = nil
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
            // Les deux derniers tronçons aussi sont hors cible : un arrêt bref ou un saut du GPS n'en touche qu'un ou deux,
            // et le suivant est déjà bon.
            let latest = stretches.suffix(2)
            if !stopped, sample.time - steadySince >= Self.speedGrace, latest.count == 2 {
                if aim(zone: zone) == .above, latest.allSatisfy({ $0.speed > fast }) { side = true }
                if aim(zone: zone) == .below, latest.allSatisfy({ $0.speed < slow }) { side = false }
            }
        case .zone(let target):
            isPace = false
            if !stopped, sample.time - steadySince >= Self.heartGrace, let bpm = sample.heartRate, let now = zone(bpm) {
                // En récupération, le pouls redescend tout seul : rien à dire.
                if now > target, steps[index].kind != .recovery { side = true }
                // Trop bas se dit partout, sauf quand le pouls doit redescendre ; il met deux minutes à monter.
                // Zone 3 : escaliers et trail en continu, le pouls y tombe à chaque descente, à faire doucement.
                let warming = steps[index].kind == .warmup
                if now < target, target != 3, steps[index].kind == .work || warming,
                   sample.time - stepStart >= (warming ? Self.warmupRise : Self.heartRise) { side = false }
            }
        }
        guard let high = side else {
            outside = nil
            // Un seul tronçon revenu : pas encore de quoi effacer le bandeau, l'allure affichée est toujours hors cible.
            let warnedHigh = warning.map { $0 == .tooFast || $0 == .tooHigh }
            switch aim(zone: zone) {
            case .above where warnedHigh == true, .below where warnedHigh == false: break
            default: warning = nil
            }
            return nil
        }
        if outside?.high != high {
            outside = Outside(high: high, since: sample.time)
            if warning.map({ $0 == .tooFast || $0 == .tooHigh }) != high { warning = nil }
        }
        guard let since = outside?.since, sample.time - since >= (isPace ? Self.speedDelay : Self.heartDelay) else { return nil }
        // Le bandeau dit où l'on en est ; le silence ne vaut que pour la vibration.
        warning = isPace ? (high ? .tooFast : .tooSlow) : (high ? .tooHigh : .tooLow)
        guard lastAlert.map({ sample.time - $0 >= Self.alertPause }) ?? true else { return nil }
        // En facile, un pouls bas n'est pas grave : une seule vibration par étape, le mot reste à l'écran.
        if !high, case .zone(let target) = steps[index].target, target < 4 {
            guard !nudged else { return nil }
            nudged = true
        }
        lastAlert = sample.time
        return warning
    }
}
