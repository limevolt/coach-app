// RunInProgressView.swift — page « Course en cours » (#152), ouverte au départ d'une course comme
// l'écran de suivi du renfo. La course tourne dans l'app Exercice : pas de données en direct, juste
// le coureur, la séance et son déroulé. Fermée, le bandeau du bas la rouvre.

import SwiftUI

struct RunInProgressView: View {
    let session: PlannedSession
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var asksEnd = false
    @State private var noAnswer = false
    @State private var stopping = false

    /// Ouverte sur la montre, pas encore commencée : rien ne court, il n'y a rien à terminer.
    private var isWaiting: Bool { RunInProgress.shared.isWaiting(session.id) }

    /// Menée par Coach : la montre peut être arrêtée d'ici, même si ses chiffres se font attendre.
    private var isLed: Bool { store.coachLeadsRuns || RunInProgress.shared.liveRun(session.id) != nil }

    var body: some View {
        VStack(spacing: 0) {
            GuidedHeader(position: "", silent: false, closeLabel: "Fermer", onClose: { dismiss() })
                .padding(.horizontal, Theme.screenMargin)
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                    // Menée par Coach (#244) : les chiffres de la montre ; sinon, la course est dans l'app Exercice.
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        if let live = RunInProgress.shared.liveRun(session.id, at: context.date) {
                            RunLivePanel(live: live, now: context.date)
                        } else {
                            hero
                        }
                    }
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
                Button(isWaiting ? "Annuler" : stopping ? "J'arrête la montre…" : "Course terminée") {
                    if isWaiting {
                        PhoneConnectivity.shared.cancelStart()
                        store.cancelLaunch(session.id)
                        return close()
                    }
                    // Un appui de trop en courant ne doit pas couper la montre.
                    if isLed { asksEnd = true } else { close() }
                }
                .buttonStyle(.coachQuiet())
                .disabled(stopping)
                .accessibilityHint(isWaiting ? "La course ne part pas" : isLed ? "Arrête aussi la course sur la montre" : "Retire la course en cours de l'iPhone")
                .confirmationDialog("Terminer la course ?", isPresented: $asksEnd, titleVisibility: .visible) {
                    Button("Terminer") {
                        Task {
                            stopping = true
                            let stopped = await PhoneConnectivity.shared.stopRun(session.id)
                            stopping = false
                            if stopped { dismiss() } else { noAnswer = true }
                        }
                    }
                    Button("Continuer", role: .cancel) {}
                }
                .alert("La montre ne répond pas", isPresented: $noAnswer) {
                    Button("Ok", role: .cancel) {}
                    Button("Retirer de l'iPhone") { close() }
                } message: {
                    Text("Termine la course sur ta montre.")
                }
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
                PhoneConnectivity.shared.sendRunWatching()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func close() {
        RunInProgress.shared.end()
        dismiss()
    }

    private var hero: some View {
        VStack(spacing: Space.m) {
            SportSymbol(session.sport, size: Theme.runningSymbol, scales: false)
                .foregroundStyle(Theme.onAccent)
                .frame(width: Theme.runningIconCircle, height: Theme.runningIconCircle)
                .background(Theme.accent, in: Circle())
                .accessibilityHidden(true)
            Text(isWaiting ? "Prête sur ta montre" : "Course en cours").font(.screenTitle).foregroundStyle(Theme.text)
            Text(session.title).font(.text).foregroundStyle(Theme.text)
            if isWaiting {
                Label("Touche « Commencer » sur ta montre.", systemImage: "applewatch").font(.strong).foregroundStyle(Theme.text)
            } else {
                Label(store.coachLeadsRuns ? "Sur ta montre, dans Coach" : "Sur ta montre, dans l'app Exercice", systemImage: "applewatch")
                    .font(.detail).foregroundStyle(Theme.muted)
                if isLed { Text("J'attends les chiffres de ta montre.").font(.detail).foregroundStyle(Theme.muted) }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Les chiffres de la montre, en grand : ce qui reste de l'étape, puis temps, distance, allure et pouls.
private struct RunLivePanel: View {
    let live: RunLive
    let now: Date
    private let columns = [GridItem(.flexible(), spacing: Space.m), GridItem(.flexible())]

    var body: some View {
        let ink = live.isEffort && live.pausedAt == nil ? Theme.onAccent : Theme.text
        VStack(spacing: Space.m) {
            VStack(spacing: Space.xs) {
                Text(live.pausedAt == nil ? live.label : "En pause").font(.cardTitle)
                Text(live.value(at: now)).font(.guidedCountdown).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
                Text(live.unit).font(.strong)
                Text(live.upcoming.map { "Ensuite : " + $0 } ?? live.line).font(.number)
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity)
            .card(fill: live.isEffort && live.pausedAt == nil ? Theme.accent : Theme.card)
            .accessibilityElement(children: .combine)
            LazyVGrid(columns: columns, spacing: Space.m) {
                tile(LiveRunDisplay.clock((live.pausedAt ?? now).timeIntervalSince(live.activeSince)), "temps")
                tile((live.meters / 1000).formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "fr_FR"))), "km")
                tile(live.pace ?? "–:--", "au km")
                tile(live.heartRate.map(String.init) ?? "–", "battements")
            }
        }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.screenTitle).monospacedDigit().foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.detail).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity)
        .card(fill: Theme.card2)
        .accessibilityElement(children: .combine)
    }
}
