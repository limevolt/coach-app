// StartOnWatch.swift — « Démarrer » (#5, #40) : Coach s'ouvre sur la montre et la séance
// y démarre (5 s « Prêt ? »). Une course s'ouvre prête dans l'app Exercice, qui demande son départ.

import SwiftUI

/// Bouton de la séance ; puis « En cours sur ta montre », ou la raison de l'échec + « Réessayer ».
/// Pendant l'envoi, le bouton affiche un indicateur, sans que la mise en page bouge (#20).
struct StartOnWatchButton: View {
    /// Un seul libellé partout : « Démarrer » (#40).
    var title = "Démarrer"
    var minutes: Int?
    /// Séance d'un autre jour : bouton en contour.
    var quiet = false
    /// « En cours sur ta montre » touché : rouvre l'écran de suivi (#146). nil : simple état.
    var reopen: (() -> Void)?
    /// La séance tourne déjà sur la montre (écran rouvert plus tard) : « En cours sur ta montre ».
    var running = false
    /// Ouverte sur la montre, pas encore commencée.
    var waiting = false
    /// Course en cours (#152) : quand elle se termine, « Démarrer » revient tout de suite.
    /// (Pas le renfo : la montre peut se taire une minute sans que la séance soit finie.)
    var runActive = false
    /// Montre injoignable : l'iPhone mène la séance tout de suite, sans message ni question.
    var phoneTakesOver = false
    /// nil : finalement non, le bouton revient.
    let start: () async -> WatchStartResult?

    @Environment(\.onEffort) private var onEffort
    @State private var sending = false
    @State private var result: WatchStartResult?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            switch running ? WatchStartResult.sent : result {
            case .sent:
                Group {
                    if let reopen {
                        Button(action: reopen) { sentLabel }
                            .buttonStyle(.plain)
                            .accessibilityHint("Rouvre la séance en grand")
                    } else {
                        sentLabel
                    }
                }
                .transition(.opacity)
            case .failed(let reason), .unanswered(let reason):
                VStack(alignment: .leading, spacing: Space.m) {
                    Label("Montre injoignable", systemImage: "exclamationmark.circle")
                        .font(.text)
                        .foregroundStyle(Theme.text)
                    Text(reason)
                        .font(.detail)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    sendButton(title: "Réessayer", compact: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(fill: Theme.card2)
                .environment(\.onEffort, false)
            case nil:
                sendButton(title: title, compact: false)
            }
        }
        // « En cours sur ta montre » ne reste pas indéfiniment : une séance abandonnée sur la montre
        // n'envoie rien à l'iPhone (#118). Après la durée de vie d'un départ (10 min), le bouton revient.
        .task(id: result) {
            guard result == .sent else { return }
            try? await Task.sleep(for: .seconds(Self.sentLifetime))
            if !Task.isCancelled { withAnimation(.snappy) { result = nil } }
        }
        // Course faite ou « Course terminée » (#152) : « Démarrer » revient tout de suite.
        .onChange(of: runActive) { was, now in
            if was && !now { withAnimation(.snappy) { result = nil } }
        }
        .sensoryFeedback(.success, trigger: result) { _, new in new == .sent }
        .sensoryFeedback(.error, trigger: result) { _, new in new.map { !$0.isSent } ?? false }
    }

    /// Bouton principal : pendant l'envoi, un indicateur remplace l'icône, à taille identique.
    private func sendButton(title: String, compact: Bool) -> some View {
        Button(action: send) {
            HStack(spacing: Space.m) {
                if sending {
                    ProgressView().tint(onEffort ? Theme.text : Theme.onAccent)
                    Text("Envoi à la montre…")
                } else {
                    StartLabel(title: title, minutes: compact ? nil : minutes, quiet: quiet && !compact)
                }
            }
        }
        .startStyle(quiet: quiet && !compact, compact: compact)
        .disabled(sending)
        .accessibilityHint("La séance démarre sur ta montre")
    }

    static let sentLifetime: TimeInterval = 600

    private var sentLabel: some View {
        Label(waiting ? "Prête sur ta montre" : "En cours sur ta montre", systemImage: "applewatch")
            .font(.strong)
            .foregroundStyle(Theme.accent)
            .frame(maxWidth: .infinity, minHeight: Theme.primaryButtonHeight)
            .background(Theme.card2, in: Capsule())
    }

    private func send() {
        guard !sending else { return }
        sending = true
        Task {
            let outcome = await start()
            withAnimation(.snappy) {
                result = phoneTakesOver && outcome?.isSent != true ? nil : outcome
                sending = false
            }
        }
    }
}
