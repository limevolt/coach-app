// SessionDuration.swift — « Adapter » : faire tenir une séance dans 15, 30, 45 ou 60 min (#1).
// L'intensité suit la durée : 15 min = explosif, 30 = intense, 45 = normal (la séance prévue ajustée),
// 60 = volume (plus long, allure modérée). Valeurs de départ décidées dans l'issue #1 : toute autre valeur se
// discute d'abord dans l'issue. Garde-fous : genou à ménager = ni sprint ni saut ; séance de récupération = elle
// reste calme, seulement plus courte ou plus longue.

import Foundation

/// Niveau d'une séance adaptée à une durée.
enum DurationLevel: String, Codable, Hashable {
    case explosive, intense, normal, volume
    /// Séance de récupération : reste calme quelle que soit la durée.
    case calm

    var label: String {
        switch self {
        case .explosive: return "Explosif"
        case .intense: return "Intense"
        case .normal: return "Normal"
        case .volume: return "Volume"
        case .calm: return "Calme"
        }
    }
}

/// Séance adaptée à une durée, avec ce qu'il faut afficher avant de valider.
struct DurationAdaptation: Hashable {
    var session: PlannedSession
    var level: DurationLevel
    /// Genou à ménager : version sans sprint ni saut.
    var noImpact: Bool
    var warmupMinutes: Int
    var cooldownMinutes: Int
    /// Durée estimée de toute la séance (échauffement et retour au calme compris).
    var estimatedMinutes: Int
    /// Bloc principal en une ligne (« 8 × (30 s vite · 30 s trot) »).
    var mainSummary: String
}

enum SessionDuration {
    /// Durées proposées dans « Adapter » (minutes).
    static let choices = [15, 30, 45, 60]
    /// Écart toléré entre la durée choisie et la durée estimée.
    static let tolerance = 0.10
    /// Allure de repère pour estimer une étape à la distance (6:00/km).
    static let referencePaceSecPerKm = 360.0

    /// Échauffement et retour au calme (minutes) pour chaque durée.
    static func frame(_ minutes: Int) -> (warm: Int, cool: Int) {
        switch minutes {
        case ...15: return (4, 3)
        case ...30: return (6, 4)
        case ...45: return (8, 5)
        default: return (10, 6)
        }
    }

    /// Niveau d'une durée, avant les garde-fous.
    static func level(minutes: Int) -> DurationLevel {
        switch minutes {
        case ...15: return .explosive
        case ...30: return .intense
        case ...45: return .normal
        default: return .volume
        }
    }

    /// Durée choisie la plus proche de `minutes` (pour présélectionner la durée prévue).
    static func nearestChoice(_ minutes: Int) -> Int {
        choices.min { abs($0 - minutes) < abs($1 - minutes) } ?? 45
    }

    /// La durée a un sens : pas un cours collectif (son contenu est celui du cours) ni une séance vide.
    static func canAdapt(_ s: PlannedSession) -> Bool {
        if let circuit = s.circuit {
            return !(circuit.exercises.count == 1 && folded(circuit.exercises[0].name).hasPrefix("cours "))
                && !circuit.exercises.isEmpty
        }
        if let run = s.run { return !run.blocks.isEmpty }
        if let strength = s.strength { return !strength.exercises.isEmpty }
        return false
    }

    /// Séance de récupération : footing de récupération, ou course sans aucune étape au-dessus de la zone 2.
    static func isRecovery(_ s: PlannedSession) -> Bool {
        guard s.type == .run, let run = s.run, !s.isStairs, !s.isHillsOrStairs, !s.isHills else { return false }
        if folded(s.title).contains("recup") { return true }
        let steps = run.blocks.flatMap(\.steps)
        let hasIntervals = steps.contains { $0.purpose == "recovery" }
        let hard = steps.contains { step in
            guard let alert = step.alert else { return false }
            return alert.type == "pace" || (alert.zone ?? 0) >= 3
        }
        return !hasIntervals && !hard && folded(s.title).contains(anyOf: ["footing", "endurance", "facile", "easy"])
    }

    // MARK: Adapter

    /// Séance `s` adaptée à `minutes`. nil si la durée n'a pas de sens pour cette séance (cours collectif).
    static func adapt(_ s: PlannedSession, to minutes: Int, kneeSpared: Bool) -> DurationAdaptation? {
        guard canAdapt(s) else { return nil }
        let calm = isRecovery(s)
        var level: DurationLevel = calm ? .calm : Self.level(minutes: minutes)
        if calm && minutes >= 60 { level = .volume }
        let (warm, cool) = frame(minutes)
        let mainSec = Double((minutes - warm - cool) * 60)
        var out = s
        out.targetMinutes = minutes
        let summary: String
        if let run = s.run {
            let main = runMain(s, run: run, level: level, mainSec: mainSec, knee: kneeSpared)
            out.run = RunWorkout(location: run.location,
                                 warmup: timeStep(Double(warm * 60), zone: 1, purpose: nil),
                                 blocks: main,
                                 cooldown: timeStep(Double(cool * 60), zone: 1, purpose: nil))
            summary = runSummary(main)
        } else if let circuit = s.circuit {
            out.circuit = circuitMain(circuit.exercises, base: circuit, level: level, mainSec: mainSec,
                                      knee: kneeSpared, martial: s.isMartial)
            out.notes = framedNotes(s.notes, warm: warm, cool: cool)
            summary = circuitSummary(out.circuit!)
        } else if let strength = s.strength {
            if level == .explosive || level == .intense {
                // Renfo court : en circuit (tabata ou 40 s / 20 s), plus de séries longues.
                out.type = .circuit
                out.strength = nil
                out.circuit = circuitMain(strength.exercises, base: nil, level: level, mainSec: mainSec,
                                          knee: kneeSpared, martial: false)
                summary = circuitSummary(out.circuit!)
            } else {
                out.strength = StrengthWorkout(exercises: fitSets(strength.exercises, mainSec: mainSec))
                summary = "\(out.strength!.exercises.count) exercices · \(out.strength!.exercises.map { $0.sets ?? 1 }.reduce(0, +)) séries"
            }
            out.notes = framedNotes(s.notes, warm: warm, cool: cool)
        } else {
            return nil
        }
        let total = Int((Double((warm + cool) * 60) + mainSeconds(out)) / 60 + 0.5)
        return DurationAdaptation(session: out, level: level,
                                  noImpact: kneeSpared && (level == .explosive || level == .intense),
                                  warmupMinutes: warm, cooldownMinutes: cool,
                                  estimatedMinutes: total, mainSummary: summary)
    }

    // MARK: Course et escaliers

    private static func runMain(_ s: PlannedSession, run: RunWorkout, level: DurationLevel, mainSec: Double,
                                knee: Bool) -> [RunBlock] {
        let stairs = s.isStairs || s.isHillsOrStairs || s.isHills
        switch level {
        case .calm:
            return [RunBlock(iterations: 1, steps: [timeStep(mainSec, zone: 2, purpose: "work")])]
        case .explosive:
            if stairs {
                // Montées rapides, descente au calme (en marchant si le genou est à ménager).
                return [interval(work: 45, zone: knee ? 4 : 5, recovery: 45, mainSec: mainSec)]
            }
            // Genou à ménager : pas de sprint, efforts un peu plus longs en zone 4.
            return [knee ? interval(work: 40, zone: 4, recovery: 40, mainSec: mainSec)
                         : interval(work: 30, zone: 5, recovery: 30, mainSec: mainSec)]
        case .intense:
            return [stairs ? interval(work: 75, zone: 4, recovery: 75, mainSec: mainSec)
                           : interval(work: 120, zone: 4, recovery: 90, mainSec: mainSec)]
        case .normal, .volume:
            return fitRun(run.blocks, mainSec: mainSec, volume: level == .volume)
        }
    }

    /// N × (effort · récupération) qui tient dans `mainSec`.
    private static func interval(work: Double, zone: Int, recovery: Double, mainSec: Double) -> RunBlock {
        let reps = max(1, Int(mainSec / (work + recovery)))
        return RunBlock(iterations: reps, steps: [timeStep(work, zone: zone, purpose: "work"),
                                                  timeStep(recovery, zone: 1, purpose: "recovery")])
    }

    /// Séance prévue ajustée : moins de répétitions si elle est trop longue, et de l'endurance (zone 2) pour
    /// remplir si elle est trop courte. « Volume » ajoute d'abord jusqu'à 2 répétitions par bloc.
    static func fitRun(_ blocks: [RunBlock], mainSec: Double, volume: Bool) -> [RunBlock] {
        var blocks = blocks.filter { !$0.steps.isEmpty }
        guard !blocks.isEmpty else {
            return [RunBlock(iterations: 1, steps: [timeStep(mainSec, zone: 2, purpose: "work")])]
        }
        // Une seule étape continue (footing, sortie longue) : même effort, à la durée voulue.
        if blocks.count == 1, blocks[0].iterations <= 1, blocks[0].steps.count == 1 {
            let step = blocks[0].steps[0]
            return [RunBlock(iterations: 1, steps: [RunStep(purpose: step.purpose ?? "work",
                                                            goal: timeGoal(mainSec), alert: step.alert)])]
        }
        func total(_ b: [RunBlock]) -> Double { b.reduce(0) { $0 + blockSeconds($1) } }
        // Trop long : on retire une répétition au bloc qui en a le plus, jusqu'à tenir.
        while total(blocks) > mainSec * (1 + tolerance),
              let i = blocks.indices.filter({ blocks[$0].iterations > 1 })
                  .max(by: { blocks[$0].iterations < blocks[$1].iterations }) {
            blocks[i].iterations -= 1
        }
        // Toujours trop long (une seule répétition partout) : chaque étape raccourcie d'autant.
        let long = total(blocks)
        if long > mainSec * (1 + tolerance) {
            let factor = mainSec / long
            blocks = blocks.map { b in
                var b = b
                b.steps = b.steps.map { step in
                    var step = step
                    step.goal = timeGoal(stepSeconds(step) * factor)
                    return step
                }
                return b
            }
        }
        if volume {
            for i in blocks.indices where blocks[i].iterations > 1 {
                for _ in 0..<2 where total(blocks) + blockSeconds(blocks[i]) / Double(blocks[i].iterations) <= mainSec {
                    blocks[i].iterations += 1
                }
            }
        }
        // Trop court : endurance (zone 2) pour remplir, à partir de 3 min.
        let missing = mainSec - total(blocks)
        if missing >= 180 {
            blocks.append(RunBlock(iterations: 1, steps: [timeStep(missing, zone: 2, purpose: "work")]))
        }
        return blocks
    }

    private static func runSummary(_ blocks: [RunBlock]) -> String {
        blocks.map { b in
            let steps = b.steps.map { step in
                let label = step.goal.seconds.map(durationLabel) ?? step.goal.label
                return step.purpose == "recovery" ? "\(label) trot" : label + zoneLabel(step.alert)
            }.joined(separator: " · ")
            return b.iterations > 1 ? "\(b.iterations) × (\(steps))" : steps
        }.joined(separator: " + ")
    }

    private static func zoneLabel(_ alert: StepAlert?) -> String {
        guard let alert, alert.type == "hrZone", let zone = alert.zone else { return "" }
        return zone >= 5 ? " vite" : " zone \(zone)"
    }

    // MARK: Circuit et renfo

    /// Explosif : 8 tours de 20 s / 10 s sur 2 exercices (deux tabatas mêlés, ~8 min).
    /// Intense : tous les exercices en 40 s / 20 s, autant de tours que le temps le permet.
    /// Normal, volume : le circuit prévu, avec plus ou moins de tours.
    private static func circuitMain(_ exercises: [Exercise], base: CircuitWorkout?, level: DurationLevel,
                                    mainSec: Double, knee: Bool, martial: Bool) -> CircuitWorkout {
        switch level {
        case .explosive:
            let picks = explosivePicks(exercises, knee: knee, martial: martial)
            var c = CircuitWorkout(rounds: 8, workSec: 20, restSec: 10, roundRestSec: 10, prepareSec: 10,
                                   exercises: picks)
            fitRounds(&c, mainSec: mainSec, range: 4...8)
            return c
        case .intense:
            let list = (knee ? exercises.filter { !SessionBuilder.isKneeLoading($0.name) } : exercises)
            var c = CircuitWorkout(rounds: 1, workSec: 40, restSec: 20, roundRestSec: 30, prepareSec: 10,
                                   exercises: (list.isEmpty ? noImpactMoves(martial: martial) : list).map(timed))
            fitRounds(&c, mainSec: mainSec, range: 1...8)
            return c
        case .normal, .volume, .calm:
            var c = base ?? CircuitWorkout(rounds: 1, workSec: 40, restSec: 20, roundRestSec: 30, prepareSec: 10,
                                           exercises: exercises.map(timed))
            fitRounds(&c, mainSec: mainSec, range: 1...12)
            return c
        }
    }

    /// Le plus de tours possible dans `mainSec` (au moins le bas de `range`).
    private static func fitRounds(_ c: inout CircuitWorkout, mainSec: Double, range: ClosedRange<Int>) {
        c.rounds = range.lowerBound
        for rounds in range.reversed() {
            c.rounds = rounds
            if Double(c.workoutSeconds) <= mainSec * (1 + tolerance) { break }
        }
    }

    /// Deux exercices pour le format explosif : sac de frappe d'abord en martial cross, puis exercices explosifs.
    /// Genou à ménager : rien qui charge le genou (ni saut, ni fente, ni coup de genou ou de pied).
    private static func explosivePicks(_ exercises: [Exercise], knee: Bool, martial: Bool) -> [Exercise] {
        var seen = Set<String>()
        let all = exercises.flatMap { [$0] + ($0.perRound ?? []) }
            .filter { seen.insert($0.name).inserted }
            .filter { !knee || !SessionBuilder.isKneeLoading($0.name) }
        func score(_ e: Exercise) -> Int {
            if martial && Bodyweight.isBagExercise(e) { return 0 }
            if SessionBuilder.isExplosive(e.name) { return 1 }
            return 2
        }
        let picks = all.sorted { score($0) < score($1) }.prefix(2).map(timed)
        return picks.count == 2 ? picks : Array((picks + noImpactMoves(martial: martial)).prefix(2))
    }

    /// Exercices sans impact quand la séance n'en a pas assez.
    private static func noImpactMoves(martial: Bool) -> [Exercise] {
        [Exercise(name: martial ? "Shadow boxing rapide" : "Squat au poids du corps"),
         Exercise(name: "Gainage planche")].map(timed)
    }

    /// Exercice de circuit : la durée vient du circuit (ni séries, ni répétitions, ni contenu par tour).
    private static func timed(_ e: Exercise) -> Exercise {
        var e = e
        e.sets = 1
        e.reps = nil
        e.durationSec = nil
        e.restSec = nil
        e.perRound = nil
        return e
    }

    /// Renfo en séries : chaque exercice garde sa part, avec plus ou moins de séries pour tenir (1 à 6).
    static func fitSets(_ exercises: [Exercise], mainSec: Double) -> [Exercise] {
        var list = exercises
        let base = setsSeconds(list)
        guard base > 0 else { return list }
        let factor = mainSec / base
        list = list.map { e in
            var e = e
            e.sets = min(6, max(1, Int((Double(e.sets ?? 1) * factor).rounded())))
            return e
        }
        // Encore trop long : une série de moins à l'exercice qui en a le plus.
        while setsSeconds(list) > mainSec * (1 + tolerance),
              let i = list.indices.filter({ (list[$0].sets ?? 1) > 1 })
                  .max(by: { (list[$0].sets ?? 1) < (list[$1].sets ?? 1) }) {
            list[i].sets = (list[i].sets ?? 1) - 1
        }
        return list
    }

    private static func circuitSummary(_ c: CircuitWorkout) -> String {
        "\(c.rounds) tours · \(c.workSec) s effort / \(c.restSec) s repos · \(c.exercises.count) exercices"
    }

    private static func framedNotes(_ notes: String?, warm: Int, cool: Int) -> String {
        let frame = "- **Échauffement \(warm) min** : mobilité articulaire puis cardio léger.\n"
            + "- **Retour au calme \(cool) min** : marche et étirements."
        return [frame, notes].compactMap { $0 }.joined(separator: "\n")
    }

    // MARK: Durées

    /// Durée du bloc principal (sans échauffement ni retour au calme ajoutés par l'adaptation).
    static func mainSeconds(_ s: PlannedSession) -> Double {
        if let circuit = s.circuit { return Double(circuit.workoutSeconds) }
        if let run = s.run { return run.blocks.reduce(0) { $0 + blockSeconds($1) } }
        if let strength = s.strength { return setsSeconds(strength.exercises) }
        return 0
    }

    /// Une série = effort (durée, ou 3 s par répétition) + repos (60 s par défaut).
    static func setsSeconds(_ exercises: [Exercise]) -> Double {
        exercises.reduce(0) { total, e in
            let work = Double(e.durationSec ?? (e.reps.map { $0 * 3 } ?? 30))
            return total + Double(e.sets ?? 1) * (work + Double(e.restSec ?? 60))
        }
    }

    static func blockSeconds(_ b: RunBlock) -> Double {
        b.steps.reduce(0) { $0 + stepSeconds($1) } * Double(max(1, b.iterations))
    }

    /// Durée d'une étape : au temps, ou estimée à 6:00/km à la distance (libre : 5 min).
    static func stepSeconds(_ step: RunStep) -> Double {
        if let s = step.goal.seconds { return s }
        if step.goal.type == "distance", let v = step.goal.value {
            let km = step.goal.unit == "km" ? v : v / 1000
            return km * referencePaceSecPerKm
        }
        return 300
    }

    private static func timeGoal(_ seconds: Double) -> StepGoal {
        let s = max(10, (seconds / 5).rounded() * 5)
        return s.truncatingRemainder(dividingBy: 60) == 0
            ? StepGoal(type: "time", value: s / 60, unit: "min")
            : StepGoal(type: "time", value: s, unit: "s")
    }

    private static func timeStep(_ seconds: Double, zone: Int?, purpose: String?) -> RunStep {
        RunStep(purpose: purpose, goal: timeGoal(seconds),
                alert: zone.map { StepAlert(type: "hrZone", zone: $0) })
    }

    private static func durationLabel(_ seconds: Double) -> String {
        seconds >= 60 && seconds.truncatingRemainder(dividingBy: 60) == 0
            ? "\(Int(seconds / 60)) min"
            : seconds > 60 ? "\(Int(seconds) / 60) min \(Int(seconds) % 60)" : "\(Int(seconds)) s"
    }

    private static func folded(_ s: String) -> String { SessionBuilder.folded(s) }
}
