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
    /// Répétitions à dessiner : une pastille par effort, un trait par récup.
    var repeats = 1
    /// Durée inconnue : « 3 km », « libre ».
    var distance: String?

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
        if s.run != nil { return SessionOutline.make(s).blocks.map { block($0, in: s) } }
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
    /// Une partie de la course : ce qu'on ressent, et pour un bloc répété, l'effort puis la récup.
    private static func block(_ b: SessionOutline.Block, in s: PlannedSession) -> SessionBlock {
        var out = SessionBlock(id: b.id, title: b.title, minutes: b.minutes, effort: b.effort, repeats: b.repeats, distance: b.distance)
        let work = b.steps.first { $0.purpose != "recovery" } ?? b.steps.first
        let target = work.flatMap(RunWords.target)
        switch b.title {
        case "Échauffement": out.how = target ?? "Tranquille. Tu peux parler."
        case "Retour au calme": out.how = target ?? "Tranquille, pour finir en douceur."
        case "Récup": out.how = RunWords.climb(s) == nil ? "Reprends ton souffle." : "Redescends en marchant."
        case "Montée chronométrée": out.how = "Vite, mais régulier. C'est ton repère."
        default: out.how = target ?? ""
        }
        guard b.repeats > 1, let work else { return out }
        let climbs = RunWords.climb(s) != nil
        out.title = RunWords.repeats(b.repeats, of: work, in: s, short: true)
        out.rows = b.steps.enumerated().map { i, step in
            let name = step.purpose == "recovery" ? (climbs ? "Redescends en marchant" : "Récupère")
                : climbs ? "Monte \(b.detail)" : "Cours \(b.detail)"
            return Row(id: i, name: name, value: step.goal.isOpen ? (climbs && step.purpose != "recovery" ? "jusqu'en haut" : "libre") : step.goal.shortLabel)
        }
        return out
    }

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
                        if let amount = block.minutes.map({ "\($0) min" }) ?? block.distance { Text(amount).font(.number).foregroundStyle(Theme.text) }
                    }
                    .fixedSize()
                }
                if !block.how.isEmpty { Text(block.how).font(.detail).foregroundStyle(Theme.muted) }
                if !block.cue.isEmpty { Text(block.cue).font(.detailStrong).foregroundStyle(Theme.text) }
            }
            .fixedSize(horizontal: false, vertical: true)
            if block.repeats > 1 { RepeatStrip(count: block.repeats) }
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

/// Une pastille par effort, un trait par récup : on voit combien de fois on recommence.
private struct RepeatStrip: View {
    let count: Int

    var body: some View {
        HStack(spacing: Space.xs) {
            ForEach(0..<min(count, 12), id: \.self) { _ in
                Capsule().fill(Theme.accent).frame(width: Theme.repeatDot.width, height: Theme.repeatDot.height)
                Capsule().fill(Theme.controlStroke).frame(maxWidth: .infinity).frame(height: Theme.gaugeBar)
            }
        }
        .accessibilityHidden(true)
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
