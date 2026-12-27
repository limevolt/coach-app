// StartSession.swift — « C'est parti » (#288) : la séance part sur la montre si elle est là et l'iPhone suit ;
// sinon l'iPhone la mène seul. À la fin, le coach demande « C'était comment ? ».

import SwiftUI

struct StartSession: View {
    let session: PlannedSession
    /// Avec une montre : proposer aussi de la faire sans elle (page de la séance).
    var offersPhone = false
    @Environment(PlanStore.self) private var store
    @Environment(CoachDesk.self) private var desk: CoachDesk?
    @State private var showGuided = false
    @State private var finished = false
    /// Montre jumelée avec Coach : relu quelques secondes à l'ouverture (la liaison peut encore démarrer).
    @State private var hasWatch = PhoneConnectivity.shared.hasWatch

    private var canGuide: Bool { GuidedRunView.canGuide(session) }

    var body: some View {
        let state = WatchRunningState(session, store: store)
        VStack(spacing: Space.m) {
            if !hasWatch, canGuide {
                Button { showGuided = true } label: { Label("C'est parti", systemImage: "play.fill") }
                    .buttonStyle(.coachPrimary())
                    .accessibilityHint("La séance démarre sur cet iPhone")
            } else {
                // Rouvrir seulement une séance qui tourne encore sur la montre.
                StartOnWatchButton(title: "C'est parti", reopen: state.reopen, running: state.running, runActive: state.run) {
                    await store.startOnWatch(session)
                }
                // Pendant la séance sur la montre : pas de 2e séance sur l'iPhone.
                if offersPhone, canGuide, GuidedMirror.shared.live?.sessionId != session.id, GuidedMirror.shared.expectedId != session.id {
                    Button { showGuided = true } label: { Label("Sans la montre", systemImage: "iphone") }
                        .buttonStyle(.coachQuiet())
                        // Départ d'une autre séance en cours : pas de 2e écran par-dessus.
                        .disabled(GuidedMirror.shared.expectedId != nil)
                }
            }
        }
        .task {
            for _ in 0..<10 where !hasWatch {
                try? await Task.sleep(for: .milliseconds(500))
                hasWatch = PhoneConnectivity.shared.hasWatch
            }
        }
        .fullScreenCover(isPresented: $showGuided, onDismiss: {
            guard finished else { return }
            finished = false
            store.postCoachNews()
            desk?.showHome()
        }) {
            GuidedRunView(session: session) { finished = true }
        }
    }
}
