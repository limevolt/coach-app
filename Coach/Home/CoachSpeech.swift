// CoachSpeech.swift — le coach parle sur l'accueil (#286) : une phrase, sa pointe vers la bulle, et des réponses à toucher.

import SwiftUI

struct CoachSpeech: View {
    struct Reply: Identifiable {
        var id: String { label }
        var label: String
        var run: () -> Void
        init(_ label: String, run: @escaping () -> Void) {
            self.label = label
            self.run = run
        }
    }
    struct Line {
        /// nil : le coach écrit.
        var text: String?
        var replies: [Reply]
    }

    let line: Line

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(line.text ?? "Le coach écrit…")
                .font(.strong)
                .foregroundStyle(line.text == nil ? Theme.muted : Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.l).padding(.vertical, Space.m)
                .background(Theme.card2, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    SpeechTip().fill(Theme.card2)
                        .frame(width: Theme.speechTip.width, height: Theme.speechTip.height)
                        .padding(.trailing, (Theme.coachBubble - Theme.speechTip.width) / 2)
                        .offset(y: Theme.speechTip.height - 1)
                }
                .accessibilityLabel(line.text.map { "Coach. \($0)" } ?? "Le coach écrit")
                .accessibilityIdentifier("mot-du-coach")
            ChipFlow(spacing: Space.s) {
                ForEach(line.replies) { reply in
                    Button(action: reply.run) { ReplyLabel(text: reply.label) }
                    .buttonStyle(.coachPressable)
                    .accessibilityIdentifier("reponse-\(reply.label)")
                }
            }
            // Place de la bulle flottante, à droite des réponses.
            .frame(minHeight: Theme.coachBubble, alignment: .leading)
            .padding(.trailing, Theme.coachBubble + Space.m)
        }
        .padding(.horizontal, Theme.screenMargin)
        .padding(.top, Space.m)
        .background(alignment: .top) {
            VStack(spacing: 0) {
                LinearGradient(colors: [Theme.bg.opacity(0), Theme.bg], startPoint: .top, endPoint: .bottom).frame(height: Space.m)
                Theme.bg
            }
            // Jusqu'en bas : la page ne dépasse pas sous les réponses.
            .ignoresSafeArea(edges: .bottom)
        }
    }
}

/// Petite pointe sous la phrase, vers la bulle du coach.
private struct SpeechTip: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.midX + rect.width * 0.15, y: rect.maxY))
            p.closeSubpath()
        }
    }
}

extension EnvironmentValues {
    /// Le coach parle au bas de l'accueil : la carte du jour se resserre.
    @Entry var coachSpeaks = false
}
