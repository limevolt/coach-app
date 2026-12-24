// GenerateSessionSheet.swift — « Générer une séance » un jour sans séance (#159, maquette « Coach — maquette
// semaines suivantes et générer une séance », validée le 05/12/2026) : choix de l'activité et de la durée,
// puis la séance proposée par le coach local, « Ajouter » ou « Autre proposition ».

import SwiftUI

/// Jour pour lequel on génère une séance.
struct GenerateTarget: Identifiable {
    let date: Date
    var id: Date { date }
}

struct GenerateSessionSheet: View {
    let date: Date
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var choice: ActivityChoice?
    @State private var minutes: Int?
    @State private var proposal: SessionProposal?
    @State private var showProposal = false
    @State private var variant = 0
    @State private var adding = false
    @State private var guide: Exercise?
    /// Coach local lu une fois à l'ouverture (réglages, profil, mémoire sur le disque).
    @State private var cached: SessionGenerator?

    private var generator: SessionGenerator { cached ?? SessionGenerator(sessions: []) }

    /// Ordre des tuiles : course, escaliers, renfo, martial cross.
    static let choices: [ActivityChoice] = [.run, .stairs, .strength, .martial]

    /// « samedi 5 déc. »
    private var dayLabel: String { date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)) }

    var body: some View {
        NavigationStack {
            // Rien avant la lecture du coach (réglages, charge) : elle ne se fait qu'une fois, dans `onAppear`.
            Group { if cached == nil { Color.clear } else { chooser } }
                .navigationTitle("Nouvelle séance")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { cancelButton }
                }
                .navigationDestination(isPresented: $showProposal) {
                    proposalView
                        .navigationTitle("Séance proposée")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { cancelButton } }
                }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(adding)
        .sheet(item: $guide) { ExerciseGuideView(exercise: $0) }
        .onAppear { if cached == nil { cached = store.sessionGenerator() } }
    }

    private var cancelButton: some View {
        Button(action: { dismiss() }) {
            Text("Annuler").font(.text).foregroundStyle(Theme.text)
        }
        .disabled(adding)
    }

    // MARK: Choix

    private var chooser: some View {
        let advice = generator.advice(on: date)
        // Petit iPhone : tuiles compactes, pour que la durée reste visible au-dessus de « Proposer une séance ».
        return GeometryReader { proxy in
            chooserContent(advice: advice, compact: proxy.size.height < Theme.compactSheetHeight)
        }
    }

    private func chooserContent(advice: DayAdvice, compact: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                Text(dayLabel.prefix(1).uppercased() + dayLabel.dropFirst())
                    .font(.detail)
                    .foregroundStyle(Theme.muted)
                // Avis du coach (retour du 12/12/2026) : il informe, « Proposer une séance » reste toujours possible.
                CoachTile(text: advice.title, detail: advice.detail, symbol: advice.symbol)
                    .accessibilityIdentifier("generate.advice")
                VStack(alignment: .leading, spacing: Space.m) {
                    Eyebrow(text: "Activité").accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.m), GridItem(.flexible())], spacing: Space.m) {
                        ForEach(Self.choices) { c in
                            ActivityTile(choice: c, isOn: choice == c, compact: compact) { choice = c }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: Space.m) {
                    Eyebrow(text: "Durée").accessibilityAddTraits(.isHeader)
                    SegmentedChoice("Durée", selection: $minutes,
                                    options: SessionGenerator.durationChoices.map { (value: $0, label: $0.map { "\($0) min" } ?? "Auto") })
                }
            }
            .padding(.horizontal, Theme.screenMargin)
            .padding(.top, Space.s)
            .padding(.bottom, Theme.blockSpacing)
        }
        .background(Theme.card.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            BottomBar(fill: Theme.card) {
                Button {
                    variant = 0
                    propose()
                    showProposal = true
                } label: {
                    Text("Proposer une séance")
                }
                .buttonStyle(.coachPrimary(enabled: choice != nil))
                .disabled(choice == nil)
            }
        }
    }

    private func propose() {
        guard let choice else { return }
        proposal = generator.propose(choice, on: date, minutes: minutes, variant: variant)
    }

    // MARK: Proposition

    @ViewBuilder private var proposalView: some View {
        if let proposal, let choice {
            let session = proposal.session.effective
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Eyebrow(text: "\(choice.label) · \(proposal.intensityLabel)", color: Theme.color(for: session.type))
                        Text(session.title)
                            .font(.screenTitle)
                            .foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        if let minutes = session.plannedMinutes {
                            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                                Text("\(minutes)").font(.number).foregroundStyle(Theme.text)
                                Text("min").font(.unit).foregroundStyle(Theme.muted)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        if let reason = proposal.reason {
                            InfoLine(text: reason)
                        }
                    }
                    content(session)
                }
                .padding(.horizontal, Theme.screenMargin)
                .padding(.top, Space.s)
                .padding(.bottom, Theme.blockSpacing)
            }
            .background(Theme.card.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                BottomBar(fill: Theme.card) {
                    Button {
                        adding = true
                        Task {
                            await store.addGenerated(proposal.session)
                            adding = false
                            dismiss()
                        }
                    } label: {
                        if adding {
                            ProgressView().tint(Theme.accentDark)
                        } else {
                            Text("Ajouter au \(dayLabel)")
                        }
                    }
                    .buttonStyle(.coachPrimary(enabled: !adding))
                    .disabled(adding)
                    if generator.hasAlternatives(choice, level: proposal.level) {
                        Button {
                            variant += 1
                            propose()
                        } label: {
                            Text("Autre proposition")
                        }
                        .buttonStyle(.coachQuiet())
                        .disabled(adding)
                    }
                }
            }
        }
    }

    @ViewBuilder private func content(_ session: PlannedSession) -> some View {
        if let run = session.run {
            RunStepsList(run: run)
        } else if let strength = session.strength {
            ExerciseGrid(exercises: strength.exercises, detail: \.strengthDetail, onOpen: { guide = $0 })
        } else if let circuit = session.circuit {
            VStack(alignment: .leading, spacing: Space.m) {
                Text(circuit.rounds > 1 ? "\(circuit.rounds) tours" : "1 tour")
                    .font(.number)
                    .foregroundStyle(Theme.text)
                if let grid = CircuitRounds.singleGrid(circuit) {
                    ExerciseGrid(exercises: grid, detail: { $0.circuitDetail(workSec: circuit.workSec) },
                                 onOpen: { guide = $0 })
                } else {
                    CircuitRounds(circuit: circuit, onOpen: { guide = $0 })
                        .id(session.id)
                }
            }
        }
    }
}

// MARK: - Tuile d'activité

/// Choix d'une activité : contour gris, ou fond `card2` + contour citron vert + coche quand elle est choisie.
/// L'icône et la couleur du type, toujours avec le nom.
struct ActivityTile: View {
    let choice: ActivityChoice
    let isOn: Bool
    /// Petit écran : icône et nom sur une seule ligne, tuile moins haute.
    var compact = false
    let action: () -> Void

    private var type: SessionType {
        switch choice {
        case .run, .stairs: return .run
        case .strength: return .strength
        case .martial: return .circuit
        }
    }

    private var symbol: String { choice == .stairs ? "figure.stairs" : Theme.icon(for: type) }

    var body: some View {
        Button(action: action) {
            if compact { compactLabel } else { label }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("activite-\(choice.rawValue)")
    }

    private var compactLabel: some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol)
                .font(Theme.iconFont)
                .foregroundStyle(Theme.color(for: type))
                .accessibilityHidden(true)
            Text(choice.label)
                .font(.text)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if isOn {
                Image(systemName: "checkmark")
                    .font(Theme.chevronFont)
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
        }
        .padding(Theme.tilePadding)
        .frame(maxWidth: .infinity, minHeight: Theme.activityTileCompactHeight, alignment: .leading)
        .selectableStyle(isOn: isOn)
    }

    private var label: some View {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack {
                    Image(systemName: symbol)
                        .font(Theme.iconFont)
                        .foregroundStyle(Theme.color(for: type))
                    Spacer(minLength: 0)
                    if isOn {
                        Image(systemName: "checkmark")
                            .font(Theme.chevronFont)
                            .foregroundStyle(Theme.accent)
                    }
                }
                .accessibilityHidden(true)
                Spacer(minLength: 0)
                Text(choice.label)
                    .font(.text)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Theme.tilePadding)
            .frame(maxWidth: .infinity, minHeight: Theme.activityTileHeight, alignment: .leading)
            .selectableStyle(isOn: isOn)
    }
}
