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
            let names = strength.exercises.prefix(3).map(\.name).joined(separator: ", ")
            return SessionOutline(blocks: [Block(id: 0, title: "Exercices", detail: names, minutes: nil, effort: 3, repeats: 4)],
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
            let names = b.exercises.prefix(2).map(\.name).joined(separator: ", ")
            let effort = switch b.kind { case .force: 3; case .wod: 5; case .finisher: 4 }
            add(b.kind.title, names, RenfoDuration.block(b), effort: effort, repeats: b.format == .sets ? 3 : 1)
        }
        if !renfo.cooldown.isEmpty {
            add("Étirements", count(renfo.cooldown.count, "exercice"), RenfoDuration.moves(renfo.cooldown), effort: 1)
        }
        return SessionOutline(blocks: blocks, minutes: RenfoDuration.minutes(renfo), highlight: count(renfo.blocks.count, "bloc"))
    }

    private static func make(_ run: RunWorkout, session: PlannedSession) -> SessionOutline {
        var blocks: [Block] = []
        func add(_ title: String, _ detail: String, _ seconds: Double?, effort: Int, repeats: Int = 1) {
            blocks.append(Block(id: blocks.count, title: title, detail: detail, minutes: seconds.map { minutes(Int($0)) },
                                effort: effort, repeats: repeats))
        }
        if let w = run.warmup { add("Échauffement", w.label, w.goal.seconds, effort: 1) }
        var highlight: String?
        for b in run.blocks {
            let work = b.steps.first { $0.purpose != "recovery" } ?? b.steps.first
            let times = b.steps.map(\.goal.seconds)
            let total = times.contains { $0 == nil } ? nil : times.compactMap { $0 }.reduce(0, +) * Double(max(1, b.iterations))
            if b.iterations > 1, let work {
                let rest = b.steps.first { $0.purpose == "recovery" }
                add("\(b.iterations) fois", [work.label, rest.map { "récup \($0.label)" }].compactMap { $0 }.joined(separator: ", "),
                    total, effort: effort(work, repeated: true), repeats: b.iterations)
                if highlight == nil { highlight = "\(b.iterations) × \(work.goal.shortLabel)" }
            } else {
                for step in b.steps {
                    add(step.purpose == "recovery" ? "Récup" : "Course", step.label, step.goal.seconds, effort: effort(step, repeated: false))
                }
            }
        }
        if let c = run.cooldown { add("Retour au calme", c.label, c.goal.seconds, effort: 1) }
        if highlight == nil, let km = distance(run) { highlight = km }
        return SessionOutline(blocks: blocks, minutes: session.plannedMinutes ?? Int(SessionDuration.baseMinutes(session).rounded()),
                              highlight: highlight)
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
            return Block(id: r, title: rounds > 1 ? "Tour \(r)" : "Le tour", detail: list.prefix(3).map(\.name).joined(separator: ", "),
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

extension StepGoal {
    /// « 400 m », « 3 min », « 8 km » : la valeur seule, sans l'allure.
    var shortLabel: String {
        guard let value, type != "open" else { return "libre" }
        let number = value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR")))
        return "\(number) \(unit ?? (type == "time" ? "min" : "km"))"
    }
}

/// Le dessin de la séance : un trait épais, plus sombre que la carte, avec un point blanc au départ.
struct EffortDrawing: View {
    @Environment(\.coachSpeaks) private var coachSpeaks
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
        .frame(height: coachSpeaks ? Theme.effortTightHeight : Theme.effortHeight)
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) { drawn = true } }
        .accessibilityHidden(true)
    }
}
