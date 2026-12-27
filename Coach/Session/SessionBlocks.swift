// SessionBlocks.swift — le détail d'une séance, bloc par bloc (#288) : des panneaux noirs dans la carte mangue, avec
// l'effort, la durée, la consigne, et chaque exercice qui ouvre sa fiche.

import SwiftUI

struct SessionBlock: Equatable, Identifiable {
    struct Row: Equatable, Identifiable {
        var id: Int
        var name: String
        var value: String
        /// nil : rien à ouvrir (une étape de course).
        var exercise: Exercise?
    }

    var id: Int
    var title: String
    var minutes: Int?
    var effort: Int
    var how = ""
    var cue = ""
    var rows: [Row] = []

    static func make(_ s: PlannedSession, challenge: String? = nil) -> [SessionBlock] {
        if let renfo = s.renfo, !renfo.blocks.isEmpty {
            // Les blocs du déroulé, dans le même ordre : échauffement, blocs, étirements.
            let lists = (renfo.warmup.isEmpty ? [] : [renfo.warmup.map(\.exercise)]) + renfo.blocks.map(\.exercises)
                + (renfo.cooldown.isEmpty ? [] : [renfo.cooldown.map(\.exercise)])
            return zip(SessionStages.make(s).stages, lists).map { stage, exercises in
                SessionBlock(id: stage.id, title: stage.title, minutes: stage.minutes, effort: stage.effort, how: stage.how,
                             cue: stage.kind == .wod ? challenge ?? SessionStages.cue(.wod) : SessionStages.cue(stage.kind),
                             rows: zip(stage.items, exercises).map { Row(id: $0.id, name: $0.name, value: $0.value, exercise: $1) })
            }
        }
        if let run = s.run {
            var out: [SessionBlock] = []
            func add(_ title: String, _ seconds: Double?, effort: Int, rows: [Row]) {
                let minutes = seconds.map { max(1, Int(($0 / 60).rounded())) }
                // Une seule étape : une ligne sous le titre suffit, la durée est déjà à côté.
                let only = rows.count == 1 ? rows[0] : nil
                let how = only.map { minutes == nil ? "\($0.name), \($0.value)" : $0.name } ?? ""
                out.append(SessionBlock(id: out.count, title: title, minutes: minutes, effort: effort,
                                        how: (how.hasPrefix(title) ? String(how.dropFirst(title.count + 2)) : how).capitalizedFirst, rows: only == nil ? rows : []))
            }
            let outline = SessionOutline.make(s).blocks.map(\.effort)
            func effort() -> Int { outline.indices.contains(out.count) ? outline[out.count] : 2 }
            func row(_ i: Int, _ step: RunStep, name: String) -> Row {
                let detail = step.label.hasPrefix(step.goal.shortLabel) ? step.label.dropFirst(step.goal.shortLabel.count).drop { " ·,".contains($0) } : Substring(step.label)
                return Row(id: i, name: detail.isEmpty ? name : "\(name), \(detail)", value: step.goal.shortLabel)
            }
            if let w = run.warmup { add("Échauffement", w.goal.seconds, effort: 1, rows: [row(0, w, name: "Tranquille")]) }
            for b in run.blocks {
                let times = b.steps.map(\.goal.seconds)
                let total = times.contains { $0 == nil } ? nil : times.compactMap { $0 }.reduce(0, +) * Double(max(1, b.iterations))
                let title = b.iterations > 1 ? "\(b.iterations) fois" : b.steps.first?.purpose == "recovery" ? "Récup" : "Course"
                add(title, total, effort: effort(), rows: b.steps.enumerated().map { i, step in
                    row(i, step, name: step.purpose == "recovery" ? "Récup" : b.iterations > 1 ? "Effort" : "Course")
                })
            }
            if let c = run.cooldown { add("Retour au calme", c.goal.seconds, effort: 1, rows: [row(0, c, name: "Tranquille")]) }
            return out
        }
        if let circuit = s.circuit {
            let rounds = max(1, circuit.rounds)
            func block(_ round: Int, title: String, seconds: Int, effort: Int) -> SessionBlock {
                SessionBlock(id: round, title: title, minutes: max(1, Int((Double(seconds) / 60).rounded())), effort: effort,
                             how: circuit.restSec > 0 && !circuit.hasOwnRests ? "\(Durations.label(circuit.restSec)) de souffle entre deux exercices" : "",
                             rows: circuit.exercises(round: round).enumerated().map { i, e in
                                 Row(id: i, name: e.name, value: e.circuitDetail(workSec: circuit.workSec), exercise: e)
                             })
            }
            // Même tour répété : un seul panneau.
            if CircuitRounds.singleGrid(circuit) != nil {
                return [block(1, title: rounds > 1 ? "\(rounds) tours" : "Le tour", seconds: circuit.workoutSeconds, effort: 4)]
            }
            return (1...rounds).map { block($0, title: "Tour \($0)", seconds: circuit.roundSeconds(round: $0), effort: min(5, 3 + $0 * 2 / rounds)) }
        }
        if let strength = s.strength, !strength.exercises.isEmpty {
            return [SessionBlock(id: 0, title: "Exercices", minutes: Int(SessionDuration.baseMinutes(s).rounded()), effort: 3,
                                 cue: SessionStages.cue(.plain),
                                 rows: strength.exercises.enumerated().map { Row(id: $0.offset, name: $0.element.name, value: $0.element.strengthDetail, exercise: $0.element) })]
        }
        return []
    }
}

extension SessionBlock {
    /// « À la salle », dit à côté de la durée.
    static func place(_ s: PlannedSession) -> String? {
        noteLines(s).compactMap { places[$0] }.first
    }

    private static let places = ["À la salle.": "À la salle", "À la maison, avec ton matériel.": "À la maison"]
    /// Déjà dit sur la page : la durée adaptée, et les lignes que l'app écrit pour un bloc affiché. Une consigne
    /// d'échauffement écrite par quelqu'un, ou sans bloc pour la porter, reste.
    private static func isKnown(_ line: String, titles: Set<String>) -> Bool {
        let adapted = SessionDuration.adaptedPrefix.replacingOccurrences(of: "**", with: "")
        if line.hasPrefix(adapted) || line == "Séance proposée par l'app." { return true }
        return [("Échauffement", "min : mobilité articulaire puis cardio léger."), ("Retour au calme", "min : marche et étirements.")]
            .contains { titles.contains($0.0) && line.hasPrefix($0.0 + " ") && line.hasSuffix($0.1) }
    }

    private static func noteLines(_ s: PlannedSession) -> [String] {
        (s.notes ?? "").components(separatedBy: .newlines).map {
            $0.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "-–•*# ").union(.whitespaces))
        }.filter { !$0.isEmpty }
    }

    /// Ce que la page ne dit pas déjà : la première ligne sous le titre, le reste en bas. Rien n'est répété, rien n'est caché.
    static func usefulNotes(_ s: PlannedSession) -> [String] {
        let titles = Set(make(s).map(\.title))
        return noteLines(s).filter { places[$0] == nil && !isKnown($0, titles: titles) }
    }
}

/// Ce qu'il reste à savoir : du texte simple, toujours visible.
struct SessionNotesCard: View {
    let lines: [String]
    var onAccent = true

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(lines, id: \.self) { Text($0).font(.text).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.l)
        .background(onAccent ? Theme.onAccent : Theme.card, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
    }
}

/// Un panneau noir : « Force ▂▄▆ 10 min », la consigne, les exercices.
struct SessionBlockCard: View {
    let block: SessionBlock
    /// Posé sur la page mangue ; sinon, un panneau gris sur fond noir.
    var onAccent = true
    let open: (Exercise) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs)) : AnyLayout(HStackLayout(spacing: Space.m))
                layout {
                    Text(block.title).font(.cardTitle).foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: Space.s) {
                        EffortGauge(level: block.effort)
                        if let minutes = block.minutes { Text("\(minutes) min").font(.number).foregroundStyle(Theme.text) }
                    }
                    .fixedSize()
                }
                if !block.how.isEmpty { Text(block.how).font(.detail).foregroundStyle(Theme.muted) }
                if !block.cue.isEmpty { Text(block.cue).font(.detailStrong).foregroundStyle(Theme.text) }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !block.rows.isEmpty { VStack(spacing: 0) {
                ForEach(block.rows) { row in
                    if let exercise = row.exercise {
                        Button { open(exercise) } label: { line(row, opens: true) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Comment faire ?")
                    } else {
                        line(row, opens: false)
                    }
                }
            } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.l)
        .background(onAccent ? Theme.onAccent : Theme.card, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        .environment(\.onEffort, false)
    }

    private func line(_ row: SessionBlock.Row, opens: Bool) -> some View {
        HStack(spacing: Space.m) {
            Text(row.name).font(.strong).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.value).font(.number).foregroundStyle(Theme.text).multilineTextAlignment(.trailing)
            if opens { RowChevron() }
        }
        .frame(minHeight: opens ? Theme.minTap : Space.xxl)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Cinq barres, remplies selon l'effort.
struct EffortGauge: View {
    let level: Int

    var body: some View {
        HStack(alignment: .bottom, spacing: Space.hairline) {
            ForEach(1...5, id: \.self) { i in
                Capsule().fill(i <= level ? Theme.accent : Theme.controlStroke)
                    .frame(width: Theme.gaugeBar, height: Theme.gaugeBar + Theme.gaugeStep * CGFloat(i))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Effort \(level) sur 5")
    }
}

extension RenfoMove {
    /// Exercice chronométré, pour sa fiche.
    var exercise: Exercise {
        Exercise(name: name, sets: nil, reps: nil, durationSec: durationSec, weightKg: nil, restSec: nil, notes: nil,
                 instructions: nil, mistakes: nil, animation: animation, videoURL: nil, noEquipment: nil)
    }
}
