// SessionOutline.swift — une séance en quelques blocs (#286) : durée, nom, ce qu'on y fait, et son dessin (l'effort au
// fil des minutes). Fonctions pures, testées (SessionOutlineTests).

import SwiftUI

struct SessionOutline: Equatable {
    struct Block: Equatable, Identifiable {
        var id: Int
        var title: String
        var detail: String
        /// nil : durée inconnue (étape à la distance ou libre).
        var minutes: Int?
        /// 1 = très facile … 5 = à fond.
        var effort: Int
        /// Allers-retours effort / repos à dessiner.
        var repeats = 1
        /// Sous le titre : « 1 min 30 pour redescendre ».
        var note: String?
        /// Course dont la durée n'est pas connue : « 3 km », « libre ».
        var distance: String?
        /// Étapes de course du bloc, pour la page de la séance.
        var steps: [RunStep] = []

        /// Ce que dit la tuile : la durée, sinon la distance.
        var amount: String? { minutes.map { "\($0) min" } ?? distance }
    }

    var blocks: [Block]
    /// Durée de toute la séance, si elle est connue.
    var minutes: Int?
    /// Le chiffre qui la résume : « 6 × 400 m », « 3 tours ».
    var highlight: String?

    static func make(_ s: PlannedSession) -> SessionOutline {
        if let renfo = s.renfo { return make(renfo) }
        if let run = s.run { return make(run, session: s) }
        if let circuit = s.circuit { return make(circuit, minutes: s.plannedMinutes) }
        if let strength = s.strength {
            return SessionOutline(blocks: strength.exercises.enumerated().map {
                Block(id: $0.offset, title: $0.element.name, detail: $0.element.strengthDetail, minutes: nil, effort: 3, repeats: 2)
            },
                                  minutes: Int(SessionDuration.baseMinutes(s).rounded()),
                                  highlight: count(strength.exercises.count, "exercice"))
        }
        return SessionOutline(blocks: [], minutes: s.plannedMinutes, highlight: nil)
    }

    private static func count(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n > 1 ? "s" : "")" }
    private static func minutes(_ seconds: Int) -> Int { max(1, Int((Double(seconds) / 60).rounded())) }

    private static func make(_ renfo: RenfoSession) -> SessionOutline {
        var blocks: [Block] = []
        func add(_ title: String, _ detail: String, _ seconds: Int, effort: Int, repeats: Int = 1) {
            blocks.append(Block(id: blocks.count, title: title, detail: detail, minutes: minutes(seconds), effort: effort, repeats: repeats))
        }
        if !renfo.warmup.isEmpty {
            add("Échauffement", count(renfo.warmup.count, "exercice"), RenfoDuration.moves(renfo.warmup), effort: 1)
        }
        for b in renfo.blocks {
            let effort = switch b.kind { case .force: 3; case .wod: 5; case .finisher: 4 }
            add(b.kind.title, count(b.exercises.count, "exercice"), RenfoDuration.block(b), effort: effort, repeats: b.format == .sets ? 3 : 1)
        }
        if !renfo.cooldown.isEmpty {
            add("Étirements", count(renfo.cooldown.count, "exercice"), RenfoDuration.moves(renfo.cooldown), effort: 1)
        }
        return SessionOutline(blocks: blocks, minutes: RenfoDuration.minutes(renfo), highlight: count(renfo.blocks.count, "bloc"))
    }

    private static func make(_ run: RunWorkout, session: PlannedSession) -> SessionOutline {
        var blocks: [Block] = []
        func add(_ title: String, _ steps: [RunStep], effort: Int, word: String? = nil, repeats: Int = 1, note: String? = nil) {
            let times = steps.map(\.goal.seconds)
            let total = times.contains { $0 == nil } ? nil : times.compactMap { $0 }.reduce(0, +) * Double(repeats)
            blocks.append(Block(id: blocks.count, title: title, detail: word ?? RunWords.effort(effort), minutes: total.map { minutes(Int($0)) },
                                effort: effort, repeats: repeats, note: note,
                                distance: total == nil ? (repeats == 1 ? steps[0].goal.shortLabel : "libre") : nil, steps: steps))
        }
        let climb = RunWords.climb(session)
        if let w = run.warmup { add("Échauffement", [w], effort: 1) }
        var highlight: String?
        for b in run.blocks {
            if b.iterations > 1, let work = b.steps.first(where: { $0.purpose != "recovery" }) ?? b.steps.first {
                let level = effort(work, repeated: true)
                add(RunWords.repeats(b.iterations, of: work, in: session), b.steps, effort: level,
                    word: RunWords.repeatedEffort(level, of: work, climbs: climb != nil), repeats: b.iterations,
                    note: b.steps.first { $0.purpose == "recovery" }.flatMap { RunWords.rest($0, climbs: climb != nil) })
                if highlight == nil {
                    highlight = work.goal.isOpen ? RunWords.repeats(b.iterations, of: work, in: session) : "\(b.iterations) × \(work.goal.shortLabel)"
                }
            } else {
                for step in b.steps {
                    let rests = step.purpose == "recovery"
                    // Une montée complète au chrono, avant les autres.
                    let timed = climb != nil && step.goal.isOpen && !rests
                    add(timed ? "Montée chronométrée" : rests ? "Récup" : session.hasRunTestContent ? "Le test" : "Course", [step],
                        effort: timed ? 4 : session.hasRunTestContent && !rests ? 5 : effort(step, repeated: false))
                }
            }
        }
        if let c = run.cooldown { add("Retour au calme", [c], effort: 1) }
        // Un seul bloc répété sans durée connue : ce qui reste de la séance.
        let unknown = blocks.indices.filter { blocks[$0].minutes == nil }
        if unknown.count == 1, let i = unknown.first, blocks[i].repeats > 1 {
            let left = Int(SessionDuration.baseMinutes(session).rounded()) - blocks.compactMap(\.minutes).reduce(0, +)
            if left > 0 { blocks[i].minutes = left }
        }
        if highlight == nil, let km = distance(run) { highlight = km }
        return SessionOutline(blocks: blocks, minutes: session.plannedMinutes ?? Int(SessionDuration.baseMinutes(session).rounded()),
                              highlight: highlight)
    }

    /// Une course en plusieurs morceaux se lit en lignes ; un footing d'une traite, en courbe.
    var hasParts: Bool {
        blocks.contains { $0.repeats > 1 } || blocks.filter { !["Échauffement", "Retour au calme"].contains($0.title) }.count > 1
    }

    /// Distance d'une course continue donnée en kilomètres.
    private static func distance(_ run: RunWorkout) -> String? {
        let steps = run.blocks.flatMap(\.steps)
        guard steps.count == 1, let step = steps.first, step.goal.type == "distance" else { return nil }
        return step.goal.shortLabel
    }

    private static func effort(_ step: RunStep, repeated: Bool) -> Int {
        if step.purpose == "recovery" { return 1 }
        if let zone = step.alert?.zone { return min(max(zone, 1), 5) }
        return repeated ? 4 : (step.alert?.type == "pace" ? 3 : 2)
    }

    private static func make(_ circuit: CircuitWorkout, minutes total: Int?) -> SessionOutline {
        let rounds = max(1, circuit.rounds)
        let blocks = (1...rounds).map { r in
            let list = circuit.exercises(round: r)
            return Block(id: r, title: rounds > 1 ? "Tour \(r)" : "Le tour", detail: count(list.count, "exercice"),
                         minutes: minutes(circuit.roundSeconds(round: r)), effort: min(5, 3 + r * 2 / rounds), repeats: min(4, list.count))
        }
        return SessionOutline(blocks: blocks, minutes: total, highlight: count(rounds, "tour"))
    }

    // MARK: Dessin

    /// Hauteurs de la courbe, de 0 à 1 : chaque bloc prend une place proche de sa durée, chaque répétition fait un aller-retour.
    var profile: [Double] {
        guard !blocks.isEmpty else { return [] }
        let known = blocks.compactMap(\.minutes)
        let usual = known.isEmpty ? 10 : max(1, known.reduce(0, +) / known.count)
        var out: [Double] = [0]
        for b in blocks {
            let height = Double(b.effort) / 5
            if b.repeats > 1 {
                for _ in 0..<min(b.repeats, 10) { out += [height, height * 0.3] }
            } else {
                out += Array(repeating: height, count: min(4, max(1, (b.minutes ?? usual) * 2 / max(usual, 1))))
            }
        }
        return out + [0]
    }
}

/// Une course dite avec des mots simples (#286) : « 6 montées de 1 min », « 1 min 30 pour redescendre ».
enum RunWords {
    /// « tranquille » … « à fond »
    static func effort(_ level: Int) -> String {
        switch level {
        case ...1: "tranquille"
        case 2: "facile"
        case 3: "soutenu"
        case 4: "fort"
        default: "à fond"
        }
    }

    /// Répété et court : on court vite. Une montée se fait « fort ».
    static func repeatedEffort(_ level: Int, of work: RunStep, climbs: Bool) -> String {
        guard !climbs else { return level >= 5 ? "très fort" : effort(level) }
        let short = work.goal.seconds.map { $0 < 120 } ?? (work.goal.meters.map { $0 <= 600 } ?? false)
        return level >= 5 || (level >= 4 && short) ? "vite" : effort(level)
    }

    /// « montée » ou « côte » ; nil : on court à plat.
    static func climb(_ s: PlannedSession) -> String? {
        if s.isStairs || s.isHillsOrStairs { return "montée" }
        return s.isHills ? "côte" : nil
    }

    /// « 6 montées de 1 min », « 6 fois 400 m », « 6 montées »
    static func repeats(_ n: Int, of work: RunStep, in session: PlannedSession, short: Bool = false) -> String {
        let goal = work.goal.isOpen ? nil : work.goal.shortLabel
        // Escalier très court : chaque répétition enchaîne trois montées (SessionBuilder).
        if goal == nil, session.notes?.contains("répétitions de 3 montées") == true { return "\(n) fois 3 montées" }
        if let word = climb(session) { return "\(n) \(word)s" + (short ? "" : goal.map { " de \($0)" } ?? "") }
        return "\(n) fois" + (goal.map { " \($0)" } ?? "")
    }

    /// « 1 min 30 pour redescendre », « 1 min 30 de récup » ; nil : on repart quand on veut.
    static func rest(_ step: RunStep, climbs: Bool) -> String? {
        step.goal.isOpen ? nil : "\(step.goal.shortLabel) \(climbs ? "pour redescendre" : "de récup")"
    }

    /// « Zone cardio 4 : tu ne dis plus que quelques mots. », « Allure 4:50 à 5:10 au kilomètre. »
    static func target(_ step: RunStep) -> String? {
        guard let alert = step.alert else { return nil }
        if alert.type == "pace" {
            let limits = [alert.min, alert.max].compactMap { $0 }
            return limits.isEmpty ? nil : "Allure \(limits.joined(separator: " à ")) au kilomètre."
        }
        guard let zone = alert.zone else { return nil }
        let feel = switch zone {
        case ...1: "tu parles sans effort"
        case 2: "tu peux parler"
        case 3: "tu parles par phrases courtes"
        case 4: "tu ne dis plus que quelques mots"
        default: "tu ne peux plus parler"
        }
        return "Zone cardio \(zone) : \(feel)."
    }
}

extension StepGoal {
    var isOpen: Bool { value == nil || type == "open" }

    /// Distance en mètres, si l'étape en donne une.
    var meters: Double? {
        guard type == "distance", let value else { return nil }
        return unit == "m" ? value : value * 1000
    }

    /// « 400 m », « 3 min », « 8 km » : la valeur seule, sans l'allure.
    var shortLabel: String {
        guard let value, !isOpen else { return "libre" }
        if let seconds { return Durations.label(Int(seconds.rounded())) }
        let number = value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR")))
        return "\(number) \(unit == "m" ? "m" : "km")"
    }
}

/// Le dessin de la séance : un trait épais, plus sombre que la carte, avec un point blanc au départ.
struct EffortDrawing: View {
    let profile: [Double]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    var body: some View {
        GeometryReader { geometry in
            let rect = CGRect(origin: .zero, size: geometry.size).insetBy(dx: Theme.effortEnd / 2, dy: Theme.effortEnd / 2)
            ZStack {
                TrendShape(heights: profile).path(in: rect)
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(Theme.accentShade, style: StrokeStyle(lineWidth: Theme.effortStroke, lineCap: .round, lineJoin: .round))
                if let start = TrendShape.points(profile, in: rect).first {
                    Circle().fill(Theme.text).frame(width: Theme.effortEnd, height: Theme.effortEnd).position(start)
                }
            }
        }
        .frame(minHeight: Theme.effortTightHeight, maxHeight: Theme.effortHeight)
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) { drawn = true } }
        .accessibilityHidden(true)
    }
}
