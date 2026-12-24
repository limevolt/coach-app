// RenfoDetail.swift — détail d'une séance renfo en trois parties (#219, étape 2), d'après la maquette validée :
// la durée en héros (fourchette et heure de fin), le défi du WOD, le matériel, les muscles, la place dans le
// plan et « Démarrer » dans la seule carte pleine ; puis Échauffement, Blocs (ouverts) et Retour au calme.

import SwiftUI

/// Carte du haut : l'action du moment.
struct RenfoSummaryCard<Start: View>: View {
    let renfo: RenfoSession
    let session: PlannedSession
    /// « Séance 6 sur 18 » : rang de la séance parmi les renfo du plan.
    let position: (index: Int, count: Int)?
    /// Records des WOD, pour le défi ; nil tant qu'ils ne sont pas lus.
    var records: [String: RenfoRecord]?
    var done = false
    var log: SessionLog?

    private func challenge(_ wod: RenfoBlock) -> RenfoRecords.Challenge? {
        if done { return RenfoRecords.doneResult(for: wod, log: log) }
        return records.map { RenfoRecords.challenge(for: wod, in: $0) }
    }
    @ViewBuilder let start: () -> Start

    private var range: ClosedRange<Int> { RenfoDuration.range(renfo) }
    private var minutes: Int { RenfoDuration.minutes(renfo) }

    /// Heure de fin, seulement pour une séance d'aujourd'hui.
    private var endLabel: String? {
        guard let day = session.dayStart, Calendar.current.isDateInToday(day) else { return nil }
        let end = Date.now.addingTimeInterval(Double(RenfoDuration.estimate(renfo)))
        return "fin vers " + end.formatted(.dateTime.hour().minute())
    }

    private var muscles: [Muscle] {
        var seen: [Muscle] = []
        for b in renfo.blocks {
            for e in b.exercises {
                for m in ExerciseLibrary.animation(forName: e.name)?.muscles ?? [] where !seen.contains(m) { seen.append(m) }
            }
        }
        return seen
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text("\(minutes)").font(.hero).foregroundStyle(Theme.text)
                    Text("min").font(.number).foregroundStyle(Theme.muted)
                }
                Text(["\(range.lowerBound) à \(range.upperBound) min", endLabel].compactMap { $0 }.joined(separator: " · "))
                    .font(.detail).foregroundStyle(Theme.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Durée estimée \(minutes) minutes, de \(range.lowerBound) à \(range.upperBound)"
                                + (endLabel.map { ", \($0)" } ?? ""))

            VStack(alignment: .leading, spacing: Space.s) {
                if let wod = renfo.wod {
                    if let challenge = challenge(wod) {
                        Label {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text(challenge.text).font(.text).foregroundStyle(Theme.text)
                                if let note = challenge.note {
                                    Text(note).font(.detail).foregroundStyle(Theme.muted)
                                }
                            }
                        } icon: {
                            Image(systemName: "trophy.fill").foregroundStyle(Theme.accent)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(["WOD, \(wod.detail) : \(challenge.spoken)", challenge.note].compactMap { $0 }
                            .joined(separator: ". "))
                    }
                } else {
                    Label {
                        Text("Séance calme, sans WOD").font(.text).foregroundStyle(Theme.text)
                    } icon: {
                        Image(systemName: "leaf.fill").foregroundStyle(Theme.teal)
                    }
                }
                Label(session.withoutEquipment || (renfo.context?.equipment.isEmpty ?? true) ? "Sans matériel" : "Avec ton matériel",
                      systemImage: "house.fill")
                    .font(.detail).foregroundStyle(Theme.muted)
            }

            if !muscles.isEmpty {
                ChipFlow(spacing: Space.s) {
                    ForEach(muscles, id: \.self) { Chip(text: $0.label, hot: true) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Muscles travaillés : " + muscles.map(\.label).joined(separator: ", "))
            }

            if let position {
                HStack(spacing: Space.m) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.card2)
                            Capsule().fill(Theme.heroGradient)
                                .frame(width: geo.size.width * Double(position.index) / Double(max(1, position.count)))
                        }
                    }
                    .frame(height: Space.xs)
                    Text("\(position.index) / \(position.count)").font(.detail).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Séance \(position.index) sur \(position.count) du plan")
            }

            start()
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

/// Échauffement (replié), Blocs (ouverts), Retour au calme (replié).
struct RenfoParts: View {
    let renfo: RenfoSession
    let onOpen: (Exercise) -> Void

    @State private var warmupOpen = false
    @State private var blocksOpen = true
    @State private var cooldownOpen = false

    private func minutes(_ moves: [RenfoMove]) -> String {
        "\(max(1, Int((Double(RenfoDuration.moves(moves)) / 60).rounded()))) min"
    }

    private var blocksMinutes: String {
        let sec = renfo.blocks.reduce(0) { $0 + RenfoDuration.block($1) }
        return "\(renfo.blocks.count) · \(max(1, Int((Double(sec) / 60).rounded()))) min"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !renfo.warmup.isEmpty {
                part("Échauffement", trailing: minutes(renfo.warmup), isOpen: $warmupOpen) {
                    ExerciseGrid(exercises: renfo.warmup.map(\.exercise), detail: { Durations.label($0.durationSec ?? 0) },
                                 onOpen: onOpen)
                }
            }
            part("Blocs", trailing: blocksMinutes, isOpen: $blocksOpen) {
                VStack(alignment: .leading, spacing: Space.xl) {
                    ForEach(Array(renfo.blocks.enumerated()), id: \.offset) { _, block in
                        RenfoBlockView(block: block, onOpen: onOpen)
                    }
                }
            }
            if !renfo.cooldown.isEmpty {
                part("Retour au calme", trailing: minutes(renfo.cooldown), isOpen: $cooldownOpen) {
                    ExerciseGrid(exercises: renfo.cooldown.map(\.exercise), detail: { Durations.label($0.durationSec ?? 0) },
                                 onOpen: onOpen)
                }
            }
        }
    }

    private func part<Content: View>(_ title: String, trailing: String, isOpen: Binding<Bool>,
                                     @ViewBuilder content: @escaping () -> Content) -> some View {
        DisclosureGroup(isExpanded: isOpen) {
            content().padding(.vertical, Space.m)
        } label: {
            HStack {
                Text(title).font(.text).foregroundStyle(Theme.text)
                Spacer()
                Text(trailing).font(.detail).foregroundStyle(Theme.muted)
            }
        }
        .disclosureGroupStyle(RowDisclosureStyle())
        .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: 1) }
    }
}

/// Un bloc : son nom, son format en clair, ses exercices en vignettes.
struct RenfoBlockView: View {
    let block: RenfoBlock
    let onOpen: (Exercise) -> Void

    /// Texte de la vignette : séries (« 3 × 10 »), total d'une pyramide (« 42 rép. »), répétitions par tour (« × 15 »).
    private func detail(_ e: Exercise) -> String {
        switch block.format {
        case .sets:
            return e.strengthDetail
        case .forTime:
            guard let i = block.exercises.firstIndex(of: e) else { return "" }
            let total = (block.roundReps ?? []).reduce(0) { $0 + ($1.indices.contains(i) ? $1[i] : 0) }
            return "\(total) rép."
        case .amrap:
            return e.reps.map { "× \($0)" } ?? e.durationSec.map { Durations.label($0) } ?? ""
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(block.kind.title).font(.number).foregroundStyle(Theme.text)
                    Spacer()
                    Text("\(max(1, Int((Double(RenfoDuration.block(block)) / 60).rounded()))) min")
                        .font(.detail).foregroundStyle(Theme.muted)
                }
                Text(block.detail).font(.detail).foregroundStyle(Theme.muted)
            }
            .accessibilityElement(children: .combine)
            ExerciseGrid(exercises: block.exercises, detail: detail, onOpen: onOpen)
        }
    }
}

extension RenfoMove {
    /// Exercice chronométré, pour une vignette et sa fiche.
    var exercise: Exercise {
        Exercise(name: name, sets: nil, reps: nil, durationSec: durationSec, weightKg: nil, restSec: nil, notes: nil,
                 instructions: nil, mistakes: nil, animation: animation, videoURL: nil, noEquipment: nil)
    }
}
