// StartSession.swift — « C'est parti » (#288) : la séance part sur la montre si elle est là et l'iPhone suit ;
// sinon l'iPhone la mène seul. Un seul bouton : c'est l'app qui choisit. À la fin, le coach demande « C'était comment ? ».

import SwiftUI

struct StartSession: View {
    let session: PlannedSession
    /// Durée dite dans le bouton : « C'est parti · 30 min ».
    var minutes: Int?
    @Environment(PlanStore.self) private var store
    @Environment(CoachDesk.self) private var desk: CoachDesk?
    @Environment(\.startZoom) private var startZoom
    /// Montre jumelée avec Coach : relu quelques secondes à l'ouverture (la liaison peut encore démarrer).
    @State private var hasWatch = PhoneConnectivity.shared.hasWatch
    /// Séance d'un autre jour lancée au mauvais moment : le coach le dit une fois, sans bloquer.
    @State private var warning: String?
    @State private var decision: CheckedContinuation<Bool, Never>?

    /// Prévue un autre jour : le bouton le dit, en contour ; « C'est parti » reste celui de la séance du jour.
    private var isToday: Bool { session.date == Day.key(.now) }
    private var title: String { isToday ? "C'est parti" : "La faire aujourd'hui" }

    /// Rien à dire : elle part tout de suite.
    private func goesOn() async -> Bool {
        guard decision == nil else { return false }
        guard let said = store.launchWarning(for: session) else { return true }
        return await withCheckedContinuation { decision = $0; warning = said }
    }

    private func answer(_ go: Bool) {
        decision?.resume(returning: go)
        decision = nil
    }

    private var canGuide: Bool { GuidedRunView.canGuide(session) }

    var body: some View {
        let state = WatchRunningState(session, store: store)
        VStack(spacing: Space.m) {
            if !hasWatch, canGuide {
                Button { Task { if await goesOn() { desk?.guided = session } } } label: { StartLabel(title: title, minutes: minutes, quiet: !isToday) }
                    .startStyle(quiet: !isToday)
                    .zoomSource(session.id, radius: Theme.primaryButtonHeight / 2).environment(\.zoom, startZoom)
                    .accessibilityHint("La séance démarre sur cet iPhone")
            } else {
                // Rouvrir seulement une séance qui tourne encore sur la montre.
                StartOnWatchButton(title: title, minutes: minutes, quiet: !isToday, reopen: state.reopen, running: state.running,
                                   waiting: state.waiting, runActive: state.run,
                                   phoneTakesOver: canGuide) {
                    await goesOn() ? store.startOnWatch(session) : nil
                }
            }
        }
        .alert("Tu es sûr ?", isPresented: Binding(get: { warning != nil }, set: { if !$0 { warning = nil } }), presenting: warning) { _ in
            Button("Y aller quand même") { answer(true) }
            Button("Pas aujourd'hui", role: .cancel) { answer(false) }
        } message: { Text($0) }
        .onDisappear { answer(false) }
        .task {
            for _ in 0..<10 where !hasWatch {
                try? await Task.sleep(for: .milliseconds(500))
                hasWatch = PhoneConnectivity.shared.hasWatch
            }
        }
    }
}

/// « C'est parti · 30 min → » ; `quiet` : en contour, sans flèche.
struct StartLabel: View {
    let title: String
    var minutes: Int?
    var quiet = false
    @Environment(\.onEffort) private var onEffort

    var body: some View {
        HStack(spacing: Space.s) {
            Text(minutes.map { "\(title) · \($0) min" } ?? title).lineLimit(1).minimumScaleFactor(0.8)
            if !quiet { Image(systemName: "arrow.right").foregroundStyle(onEffort ? Theme.accent : Theme.onAccent) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(minutes.map { "\($0) minutes" } ?? "")
    }
}

extension View {
    /// Départ de la séance du jour : le bouton plein ; d'un autre jour : le contour.
    @ViewBuilder func startStyle(quiet: Bool, compact: Bool = false) -> some View {
        if quiet { buttonStyle(.coachQuiet()) } else { buttonStyle(.coachPrimary(compact: compact)) }
    }
}
