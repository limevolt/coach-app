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
                Text("Moins de 10 min de renfo au poids du corps, jamais obligatoire. Pas d'exercice de jambes.")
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
        case .ok: return "Juste"
        case .hard: return "Dur"
        }
    }
}

/// Sur la carte « Jour de repos » : la mini-séance proposée, ou celle qui est faite.
struct RestDayMiniTile: View {
    @Environment(PlanStore.self) private var store
    @State private var sheet: MiniProposal?
    @State private var rating = false

    var body: some View {
        Group {
            if let done = store.miniDone() {
                CoachTile(text: "Mini-séance faite", detail: Self.doneDetail(done), symbol: "checkmark",
                          action: .init(label: done.feeling == nil ? "Donner mon ressenti" : "Changer mon ressenti") {
                              rating = true
                          })
            } else if let proposal = store.miniProposal() {
                CoachTile(text: "Mini-séance si tu veux : \(proposal.minutes) min",
                          detail: proposal.exercises.map(\.name).joined(separator: " · "),
                          action: .init(label: "Voir la mini-séance") { sheet = proposal })
            }
        }
        .sheet(item: $sheet) { RestDayMiniSheet(proposal: $0) }
        .sheet(isPresented: $rating) { MiniFeelingSheet(date: Day.key(.now)) }
    }

    static func doneDetail(_ done: MiniDone) -> String {
        let minutes = "\(done.minutes) min"
        guard let feeling = done.feeling else { return minutes + " · ton ressenti règle la prochaine" }
        return minutes + " · " + feeling.label.lowercased()
    }
}

extension MiniProposal: Identifiable {
    var id: String { date }
}

/// Les deux exercices, puis « Commencer ». À la fin, le ressenti dans la même feuille.
struct RestDayMiniSheet: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let proposal: MiniProposal
    @State private var guide: Exercise?
    @State private var running = false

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
        .fullScreenCover(isPresented: $running) {
            StrengthGuidedView(session: RestDayMini.session(proposal),
                               onCompleted: { store.recordMini(proposal, doneFraction: RestDayMini.fraction(proposal, sets: $0)) })
        }
    }

    private var preview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                Text("\(proposal.minutes) min au poids du corps. Garde de la réserve : tu dois finir sans être fatigué.")
                    .font(.text).foregroundStyle(Theme.muted)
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
private struct MiniFeelingSheet: View {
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

    private var done: MiniDone? { store.miniMemory.history.first { $0.date == date } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("C'était comment ?").font(.screenTitle).foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    SegmentedChoice("Ressenti", selection: Binding(
                        get: { done?.feeling },
                        set: { if let feeling = $0 { store.rateMini(date, feeling: feeling) } }
                    ), options: MiniFeeling.choices.map { (value: MiniFeeling?.some($0), label: $0.label) })
                    if let done {
                        Text(Self.next(done)).font(.detail).foregroundStyle(Theme.muted)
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
                Button("Retirer cette mini-séance", role: .destructive) {
                    onClose()
                    store.removeMini(date)
                }
                .buttonStyle(.coachQuiet())
            }
            .padding(.horizontal, Theme.screenMargin)
            .padding(.vertical, Theme.blockSpacing)
        }
        .safeAreaInset(edge: .bottom) {
            BottomBar(fill: Theme.card) {
                Button("Terminer", action: onClose).buttonStyle(.coachPrimary())
            }
        }
    }

    /// Ce que le ressenti change à la prochaine mini-séance.
    static func next(_ done: MiniDone) -> String {
        if done.doneFraction != nil, done.feeling != .hard {
            return "Pas tout fait : la prochaine reste au même niveau."
        }
        switch done.feeling {
        case nil: return "Ton ressenti règle la prochaine mini-séance."
        case .easy: return "La prochaine fois, ces exercices seront nettement plus longs ou plus durs."
        case .ok: return "La prochaine fois, un petit peu plus."
        case .hard: return "La prochaine fois, pareil. Encore dur deux fois de suite : le coach allège."
        }
    }
}
