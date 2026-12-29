// CircuitRounds.swift — détail de séance d'un circuit dont le contenu change d'un tour à l'autre (#157).
// Maquette validée « Coach — détail de séance : chaque tour (#157) » : une ligne dépliable par tour, toutes
// fermées par défaut ; fermée, « Tour 2 », les premiers exercices + « +N » sur une ligne, la durée du tour ;
// ouverte, la grille de vignettes habituelle (toucher = « Comment faire ? »).

import SwiftUI

struct CircuitRounds: View {
    let circuit: CircuitWorkout
    let onOpen: (Exercise) -> Void

    @State private var open: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(1...Swift.max(1, circuit.rounds), id: \.self) { round in
                let exercises = circuit.exercises(round: round)
                Divider().overlay(Theme.separator)
                DisclosureGroup(isExpanded: binding(round)) {
                    ExerciseGrid(exercises: exercises,
                                 detail: { $0.circuitDetail(workSec: circuit.workSec) }, fill: Theme.card2,
                                 onOpen: onOpen)
                        .padding(.top, Space.xs)
                        .padding(.bottom, Space.l)
                } label: {
                    RoundRowLabel(round: round, exercises: exercises, seconds: circuit.roundSeconds(round: round))
                }
                .disclosureGroupStyle(RowDisclosureStyle())
            }
            Divider().overlay(Theme.separator)   // sépare le dernier tour du repos (maquette)
        }
    }

    private func binding(_ round: Int) -> Binding<Bool> {
        Binding(get: { open.contains(round) },
                set: { if $0 { open.insert(round) } else { open.remove(round) } })
    }
}

/// Ligne d'un tour : « Tour 2 », dessous les premiers exercices + « +N » sur une ligne, la durée à droite
/// (sous le titre en très grand texte).
private struct RoundRowLabel: View {
    let round: Int
    let exercises: [Exercise]
    let seconds: Int

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let duration = Text(Durations.label(seconds))
            .font(.detail)
            .foregroundStyle(Theme.muted)
            .monospacedDigit()
        HStack(alignment: .center, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text("Tour \(round)")
                    .font(.strong)
                    .foregroundStyle(Theme.text)
                if typeSize.isAccessibilitySize { duration }
                // Autant de noms entiers que la ligne en tient (3, 2 puis 1), puis « +N » : jamais « +1 » collé
                // à un nom coupé en plein mot. En dernier recours, un seul nom tronqué.
                ViewThatFits(in: .horizontal) {
                    ForEach([3, 2, 1], id: \.self) { shown in
                        summaryLine(CircuitRounds.summary(exercises, shown: shown), truncate: false)
                    }
                    summaryLine(CircuitRounds.summary(exercises, shown: 1), truncate: true)
                }
                .font(.detail)
                .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: Space.s)
            if !typeSize.isAccessibilitySize { duration }
        }
        .padding(.vertical, Space.s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CircuitRounds.spoken(round: round, exercises: exercises, seconds: seconds))
    }

    private func summaryLine(_ summary: (names: String, more: Int), truncate: Bool) -> some View {
        HStack(spacing: Space.xs) {
            Text(summary.names)
                .lineLimit(1)
                .fixedSize(horizontal: !truncate, vertical: false)
            if summary.more > 0 {
                Text("+\(summary.more)")
                    .fixedSize()
            }
        }
    }
}

extension CircuitRounds {
    /// Exercices de la grille unique quand les tours sont identiques (ceux du tour 1, `perRound` appliqué) ;
    /// nil quand le contenu change d'un tour à l'autre : une ligne par tour (#157).
    nonisolated static func singleGrid(_ circuit: CircuitWorkout) -> [Exercise]? {
        circuit.variesByRound || roundDurationsDiffer(circuit) ? nil : circuit.exercises(round: 1)
    }

    /// Les tours n'ont pas tous la même durée (mêmes noms, autres durées) : chacun a sa ligne et sa durée.
    nonisolated static func roundDurationsDiffer(_ circuit: CircuitWorkout) -> Bool {
        Set((1...Swift.max(1, circuit.rounds)).map { circuit.roundSeconds(round: $0) }).count > 1
    }

    /// Résumé d'une ligne fermée : les 3 premiers exercices, et combien il en reste.
    nonisolated static func summary(_ exercises: [Exercise], shown: Int = 3) -> (names: String, more: Int) {
        (exercises.prefix(shown).map(\.name).joined(separator: " · "), Swift.max(0, exercises.count - shown))
    }

    /// VoiceOver : « Tour 2, 10 min : Rameur, Relevés de jambes, … » (tous les exercices).
    nonisolated static func spoken(round: Int, exercises: [Exercise], seconds: Int) -> String {
        "Tour \(round), \(Durations.label(seconds)) : "
            + exercises.map(\.name).joined(separator: ", ")
    }
}
