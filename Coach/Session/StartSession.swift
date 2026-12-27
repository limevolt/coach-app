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

    private var canGuide: Bool { GuidedRunView.canGuide(session) }

    var body: some View {
        let state = WatchRunningState(session, store: store)
        VStack(spacing: Space.m) {
            if !hasWatch, canGuide {
                Button { desk?.guided = session } label: { StartLabel(title: "C'est parti", minutes: minutes) }
                    .buttonStyle(.coachPrimary())
                    .zoomSource(session.id, radius: Theme.primaryButtonHeight / 2).environment(\.zoom, startZoom)
                    .accessibilityHint("La séance démarre sur cet iPhone")
            } else {
                // Rouvrir seulement une séance qui tourne encore sur la montre.
                StartOnWatchButton(title: "C'est parti", minutes: minutes, reopen: state.reopen, running: state.running, runActive: state.run,
                                   phoneTakesOver: canGuide) {
                    await store.startOnWatch(session)
                }
            }
        }
        .task {
            for _ in 0..<10 where !hasWatch {
                try? await Task.sleep(for: .milliseconds(500))
                hasWatch = PhoneConnectivity.shared.hasWatch
            }
        }
    }
}

/// « C'est parti · 30 min → »
struct StartLabel: View {
    let title: String
    var minutes: Int?
    @Environment(\.onEffort) private var onEffort

    var body: some View {
        HStack(spacing: Space.s) {
            Text(minutes.map { "\(title) · \($0) min" } ?? title).lineLimit(1).minimumScaleFactor(0.8)
            Image(systemName: "arrow.right").foregroundStyle(onEffort ? Theme.accent : Theme.onAccent)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(minutes.map { "\($0) minutes" } ?? "")
    }
}
