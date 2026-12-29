// SessionRunningBanner.swift — bandeau « séance en cours sur la montre » au-dessus des onglets (#146,
// maquette validée, écrans 13 et 14). Tant qu'une séance de circuit ou de renfo tourne sur la montre et
// que son écran de suivi est fermé, il suit la montre ; tout le bandeau se touche et rouvre la séance.
// Course lancée depuis l'iPhone (#152) : même bandeau, « Course en cours » (l'app Exercice ne renvoie rien).

import SwiftUI

struct SessionRunningBanner: View {
    let session: PlannedSession
    /// nil : course dans l'app Exercice (#152), sans état reçu de la montre.
    let sync: GuidedSync?
    let onOpen: () -> Void

    private var mirror: GuidedMirror { GuidedMirror.shared }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let silent = sync != nil && mirror.isSilent(at: context.date)
            let status = silent ? "Montre injoignable"
                : sync.map { Self.status($0, session: session, at: context.date) } ?? (RunInProgress.shared.isWaiting(session.id) ? "Touche « Commencer » sur ta montre" : Self.runStatus)
            Button(action: onOpen) {
                HStack(spacing: Space.m) {
                    SportSymbol(session.sport)
                        .foregroundStyle(Theme.text)
                        .frame(width: Theme.minTap, height: Theme.minTap)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
                    VStack(alignment: .leading, spacing: Space.hairline) {
                        Text(session.title).font(.strong).foregroundStyle(Theme.text).lineLimit(1)
                        Label(status, systemImage: silent ? "applewatch.slash" : "applewatch")
                            .font(.detail).monospacedDigit()
                            .foregroundStyle(silent ? Theme.text : Theme.muted)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    RowChevron()
                }
                .padding(.horizontal, Theme.screenMargin)
                .padding(.vertical, Space.s)
                .background(Theme.card2)
                .overlay(alignment: .top) { Theme.line.frame(height: Theme.quietStroke) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(session.title), sur la montre")
            .accessibilityValue(status)
            .accessibilityHint("Rouvre la séance")
            .accessibilityAddTraits([.isButton, .updatesFrequently])
            .accessibilityIdentifier("bandeau-seance-en-cours")
        }
        // Très grand texte : le bandeau ne mange pas l'écran.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    /// Course dans l'app Exercice (#152).
    static let runStatus = "Course en cours"

    /// Bloc chronométré : « Défi · tour 3/5 · 5:12 » ou « Finisher · 4 tours · reste 7:48 ».
    static func chronoLine(_ clock: StrengthClock, now: Date) -> String? {
        guard let seg = clock.currentChrono(), clock.chronoStart != nil else { return nil }
        if seg.format == .amrap {
            let done = Int(clock.chronoRoundsDone ?? 0)
            let left = Durations.clock(Int((clock.chronoRemaining(at: now) ?? 0).rounded(.up)))
            return "\(seg.kind.title) · \(done) tour\(done > 1 ? "s" : "") · reste \(left)"
        }
        let elapsed = Durations.clock(Int((clock.chronoElapsed(at: now) ?? 0).rounded(.down)))
        return "\(seg.kind.title) · tour \(clock.chronoRound ?? 1)/\(seg.rounds) · \(elapsed)"
    }

    /// Où en est la séance sur la montre, en quelques mots.
    static func status(_ sync: GuidedSync, session: PlannedSession, at now: Date) -> String {
        if let clock = sync.strength {
            let exercises = session.strength?.exercises ?? []
            if clock.isPaused { return "En pause" }
            let ex = clock.current(exercises)
            let set = ex.map { "Série \(clock.setNumber) sur \($0.setCount)" } ?? ""
            let left = Durations.clock(Int(clock.remaining(at: now).rounded(.up)))
            switch clock.step {
            case .prepare, .ready: return "Prêt ? \(left)"
            case .work: return [ex?.name, Self.chronoLine(clock, now: now) ?? set].compactMap { $0 }.joined(separator: " · ")
            case .timed: return "\(set) · \(left)"
            case .rest: return "\(set) · repos \(left)"
            case .finished: return "Terminée"
            }
        }
        let clock = sync.clock
        guard let segments = IntervalRunConfig.circuit(session)?.segments,
              segments.indices.contains(clock.index) else { return "En cours" }
        if clock.isPaused { return "En pause" }
        let seg = segments[clock.index]
        let left = Durations.clock(Int(clock.remaining(at: now).rounded(.up)))
        let rounds = max(1, session.circuit?.rounds ?? 1)
        let round = rounds > 1 && seg.round > 0 ? "Tour \(seg.round) sur \(rounds) · " : ""
        switch seg.kind {
        case .prepare: return "Prêt ? \(left)"
        case .work: return "\(round)\(seg.title) \(left)"
        case .rest: return "\(round)repos \(left)"
        }
    }
}
