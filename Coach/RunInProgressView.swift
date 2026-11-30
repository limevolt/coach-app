// RunInProgressView.swift — page « Course en cours » (#152), ouverte au départ d'une course comme
// l'écran de suivi du renfo. La course tourne dans l'app Exercice : pas de données en direct, juste
// le coureur, la séance et son déroulé. Fermée, le bandeau du bas la rouvre.

import SwiftUI

struct RunInProgressView: View {
    let session: PlannedSession
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            GuidedHeader(position: "", silent: false, closeLabel: "Fermer", onClose: { dismiss() })
                .padding(.horizontal, Theme.screenMargin)
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                    hero
                    if let run = session.run {
                        VStack(alignment: .leading, spacing: Space.s) {
                            Eyebrow(text: "Déroulé", color: Theme.muted)
                            RunStepsList(run: run)
                        }
                    }
                }
                .padding(.horizontal, Theme.screenMargin)
                .padding(.vertical, Space.l)
            }
            // Seule action de la page : fixée en bas, à portée de pouce, comme les boutons du suivi du renfo.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button("Course terminée") {
                    RunInProgress.shared.end()
                    dismiss()
                }
                .buttonStyle(.coachQuiet())
                .accessibilityHint("Retire la course en cours de l'iPhone")
                .padding(.horizontal, Theme.screenMargin)
                .padding(.vertical, Space.m)
                .background(Theme.bg)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        // Course notée faite (Santé, « Je l'ai faite ») ou trop ancienne : la page se ferme.
        .task {
            while !Task.isCancelled {
                if store.runInProgress()?.id != session.id { dismiss(); return }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private var hero: some View {
        VStack(spacing: Space.m) {
            Image(systemName: Theme.icon(for: .run))
                .font(Theme.runningIcon)
                .foregroundStyle(Theme.color(for: .run))
                .symbolEffect(.pulse, options: .repeating)
                .frame(width: Theme.runningIconCircle, height: Theme.runningIconCircle)
                .background(Theme.effortBackground(for: .run), in: Circle())
                .accessibilityHidden(true)
            Text("Course en cours").font(.screenTitle).foregroundStyle(Theme.text)
            Text(session.title).font(.text).foregroundStyle(Theme.text)
            Label("Sur ta montre, dans l'app Exercice", systemImage: "applewatch")
                .font(.detail).foregroundStyle(Theme.muted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
