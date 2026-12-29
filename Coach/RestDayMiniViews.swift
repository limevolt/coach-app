// RestDayMiniViews.swift — mini-séance de renfo facultative d'un jour de repos (#205) : l'option du plan, la tuile
// de la carte « Jour de repos » et la feuille (exercices, départ, ressenti).

import SwiftUI

/// Option « Mini-séances les jours de repos » : assistant et Modifier le plan.
struct RestDayMiniToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text("Mini-séances les jours de repos").font(.text).foregroundStyle(Theme.text)
                Text("Moins de 10 min, sans les jambes")
                    .font(.detail).foregroundStyle(Theme.muted)
            }
        }
        .toggleStyle(.coach)
    }
}

extension MiniFeeling {
    static let choices: [MiniFeeling] = [.easy, .ok, .hard]

    var label: String {
        switch self {
        case .easy: return "Facile"
        case .ok: return "Bien"
        case .hard: return "Dur"
        }
    }
}

/// Feuille ouverte depuis la carte « Jour de repos ».
enum MiniTarget: Identifiable {
    case start(MiniProposal)
    /// Ressenti d'une mini-séance faite ce jour-là.
    case rate(String)

    var id: String {
        switch self {
        case .start(let p): return p.date
        case .rate(let date): return "ressenti-" + date
        }
    }
}

/// Sur la carte « Jour de repos » : la mini-séance proposée, ou celle qui est faite.
struct RestDayMiniTile: View {
    @Environment(PlanStore.self) private var store
    let open: (MiniTarget) -> Void

    var body: some View {
        Group {
            if let done = store.miniDone() {
                Button { open(.rate(done.date)) } label: {
                    RestRow(symbol: .system("checkmark"), name: "Mini-séance", value: done.feeling?.label ?? "Ton ressenti ?")
                }
                .buttonStyle(.coachPressable)
                .accessibilityLabel("Mini-séance faite, " + Self.doneDetail(done))
                .accessibilityIdentifier(done.feeling == nil ? "Donner mon ressenti" : "Changer mon ressenti")
            } else if let proposal = store.miniProposal() {
                Button { open(.start(proposal)) } label: {
                    RestRow(when: "En option", symbol: .sport(.strength), name: "Mini-séance", value: "\(proposal.minutes) min")
                }
                .buttonStyle(.coachPressable)
                .accessibilityIdentifier("Voir la mini-séance")
            }
        }
    }

    static func doneDetail(_ done: MiniDone) -> String {
        let minutes = "\(done.minutes) min"
        guard let feeling = done.feeling else { return minutes + " · ton ressenti règle la prochaine" }
        return minutes + " · " + feeling.label.lowercased()
    }
}

/// Les deux exercices, puis « Commencer ». À la fin, le ressenti dans la même feuille.
struct RestDayMiniSheet: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let proposal: MiniProposal
    @State private var guide: Exercise?
    @State private var running = false
    /// « Donner mon ressenti » touché à la fin ; « Plus tard » : la feuille se ferme, l'accueil le propose.
    @State private var wantsFeeling = false

    private var isDone: Bool { store.miniMemory.history.contains { $0.date == proposal.date } }

    var body: some View {
        NavigationStack {
            Group {
                if isDone && !running {
                    MiniFeelingContent(date: proposal.date, onClose: { dismiss() })
                } else {
                    preview
                }
            }
            .background(Theme.card.ignoresSafeArea())
            .navigationTitle("Mini-séance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text("Fermer").font(.text).foregroundStyle(Theme.text) }
                }
            }
        }
        .presentationDetents([.large])
        .sheet(item: $guide) { ExerciseGuideView(exercise: $0) }
        .fullScreenCover(isPresented: $running, onDismiss: { if isDone && !wantsFeeling { dismiss() } }) {
            StrengthGuidedView(session: RestDayMini.session(proposal), onFeedback: { wantsFeeling = true },
                               onCompleted: { store.recordMini(proposal, doneFraction: RestDayMini.fraction(proposal, sets: $0),
                                                                endedAt: .now) })
        }
    }

    private var preview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                Text("\(proposal.minutes) min · finis sans être fatigué")
                    .font(.detail).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                ExerciseGrid(exercises: proposal.exercises, detail: \.strengthDetail, onOpen: { guide = $0 })
            }
            .padding(.horizontal, Theme.screenMargin)
            .padding(.top, Space.s)
            .padding(.bottom, Theme.blockSpacing)
        }
        .safeAreaInset(edge: .bottom) {
            BottomBar(fill: Theme.card) {
                Button("Commencer") { running = true }.buttonStyle(.coachPrimary())
            }
        }
    }
}

/// Ressenti donné ou changé depuis l'accueil.
struct MiniFeelingSheet: View {
    @Environment(\.dismiss) private var dismiss
    let date: String

    var body: some View {
        NavigationStack {
            MiniFeelingContent(date: date, onClose: { dismiss() })
                .background(Theme.card.ignoresSafeArea())
                .navigationTitle("Mini-séance")
                .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

private struct MiniFeelingContent: View {
    @Environment(PlanStore.self) private var store
    let date: String
    let onClose: () -> Void
    @State private var feeling: MiniFeeling?
    @State private var confirmRemove = false

    private var done: MiniDone? { store.miniMemory.history.first { $0.date == date } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("C'était comment ?").font(.screenTitle).foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    SegmentedChoice("Ressenti", selection: $feeling, options: MiniFeeling.choices.map { (value: MiniFeeling?.some($0), label: $0.label) })
                    if let done {
                        Text(Self.next(done, progress: store.miniMemory.progress)).font(.detail).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(alignment: .leading, spacing: Space.m) {
                    Eyebrow(text: "Une gêne ?").accessibilityAddTraits(.isHeader)
                    ChipFlow {
                        ForEach([BodyZone.shoulder, .wrist, .back, .hip], id: \.self) { zone in
                            SelectChip(title: zone.label, isOn: done?.painZone == zone) {
                                store.hurtMini(date, zone: done?.painZone == zone ? nil : zone)
                            }
                        }
                    }
                    if done?.painZone != nil {
                        Text("Le coach laisse cette zone tranquille pendant 14 jours. Si ça dure, consulte.")
                            .font(.detail).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button(role: .destructive) { confirmRemove = true } label: {
                    Label("Retirer cette mini-séance", systemImage: "trash")
                }
                .buttonStyle(.coachQuiet(color: Theme.danger))
            }
            .padding(.horizontal, Theme.screenMargin)
            .padding(.vertical, Theme.blockSpacing)
        }
        .onAppear { feeling = done?.feeling }
        .onChange(of: feeling) { _, new in
            if let new, new != done?.feeling { store.rateMini(date, feeling: new) }
        }
        .confirmationDialog("Retirer cette mini-séance ?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Retirer", role: .destructive) {
                onClose()
                store.removeMini(date)
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Si elle est aussi dans Santé, elle y reste.")
        }
        .safeAreaInset(edge: .bottom) {
            BottomBar(fill: Theme.card) {
                Button("Terminer", action: onClose).buttonStyle(.coachPrimary())
            }
        }
    }

    /// Ce que le ressenti change à la prochaine mini-séance.
    static func next(_ done: MiniDone, progress: [String: MiniProgress]) -> String {
        if done.doneFraction != nil, done.feeling != .hard {
            return "Pas tout fait : la prochaine reste au même niveau."
        }
        guard let feeling = done.feeling else { return "Ton ressenti règle la prochaine mini-séance." }
        if feeling == .hard {
            // Deuxième « dur » de suite : déjà pris en compte (`hardStreak` est revenu à 0).
            let states = done.tracks.compactMap { progress[$0] }
            return !states.isEmpty && states.allSatisfy { $0.hardStreak == 0 }
                ? "Dur deux fois de suite : la prochaine sera plus légère."
                : "La prochaine fois, pareil. Encore dur : le coach allège."
        }
        // Dernière variante, au plafond : plus rien à ajouter.
        let top = done.tracks.compactMap(MiniTrack.named).allSatisfy { t in
            guard let p = progress[t.id], p.level >= t.variants.count - 1 else { return false }
            return p.target >= t.variant(p.level).ceiling
        }
        if top { return "Tu es au niveau le plus haut : on le garde." }
        return feeling == .easy ? "La prochaine sera plus dure."
            : "La prochaine sera un peu plus dure."
    }
}
