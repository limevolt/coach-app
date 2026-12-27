// FirstHello.swift — le tout premier écran (#289) : les sports qui s'enchaînent, puis « Moi, c'est Coach. »

import SwiftUI

struct FirstHello: View {
    let start: () -> Void
    /// « J'ai déjà une sauvegarde » (#238) ; nil quand un plan existe déjà.
    var restore: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var beat = 0

    private static let beats: [(sport: Sport, word: String)] = [(.stairs, "On grimpe."), (.run, "On court."), (.cross, "On cogne."), (.strength, "On pousse.")]
    private var isLast: Bool { beat >= Self.beats.count }
    private var onEffort: Bool { isLast || beat.isMultiple(of: 2) }

    var body: some View {
        VStack(spacing: Space.xl) {
            HStack {
                Spacer()
                Button("Passer") { withAnimation { beat = Self.beats.count } }
                    .font(.strong).frame(minHeight: Theme.minTap)
                    .opacity(isLast ? 0 : 1).disabled(isLast)
            }
            Spacer(minLength: 0)
            Group {
                if isLast {
                    CoachMark(size: Theme.breathCircle)
                } else {
                    SportSymbol(Self.beats[beat].sport, size: Theme.helloSymbol, scales: false)
                }
            }
            .id(beat)
            .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
            Text(isLast ? "Bienvenue." : Self.beats[beat].word).font(.hero).lineLimit(1).minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)
            if isLast {
                Text("Moi, c'est Coach.\nSix questions,\net ton plan est prêt.").font(.strong).multilineTextAlignment(.center)
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
            VStack(spacing: Space.s) {
                Button("On y va", action: start).buttonStyle(GiantButtonStyle())
                    .accessibilityIdentifier("on-y-va")
                if let restore {
                    Button("J'ai déjà une sauvegarde", action: restore)
                        .font(.strong).frame(maxWidth: .infinity, minHeight: Theme.minTap)
                        .accessibilityIdentifier("deja-une-sauvegarde")
                }
            }
            .opacity(isLast ? 1 : 0).disabled(!isLast).accessibilityHidden(!isLast)
        }
        .buttonStyle(.coachPressable)
        .foregroundStyle(Theme.ink(onEffort))
        .padding(.horizontal, Theme.screenMargin).padding(.vertical, Space.s)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background((onEffort ? Theme.accent : Theme.bg).ignoresSafeArea())
        .environment(\.onEffort, onEffort)
        .task {
            guard !reduceMotion, !voiceOver else { beat = Self.beats.count; return }
            while !isLast {
                try? await Task.sleep(for: .milliseconds(900))
                if Task.isCancelled { return }
                withAnimation(.snappy(duration: 0.3)) { beat = min(beat + 1, Self.beats.count) }
            }
        }
    }
}
