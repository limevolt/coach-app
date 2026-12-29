// CoachBubble.swift — la bulle flottante du coach (#286), sa pastille, et le bandeau « Annuler ».
// Elle ne bouge que quand le coach a quelque chose à dire.

import SwiftUI

struct CoachBubble: View {
    @Environment(PlanStore.self) private var store
    @Environment(CoachDesk.self) private var desk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hop = false

    var body: some View {
        let word = store.wordOfDay()
        let unread = max(store.news.count, word.map { store.wordCalls($0) } == true ? 1 : 0)
        Button { desk.open(store) } label: {
            CoachMark(size: Theme.coachBubble)
                // Une carte mangue peut passer dessous : la bulle s'en détache par un liseré noir (invisible sur le fond).
                .background { BubbleShape(radius: Theme.coachBubble / 2 + Theme.bubbleHalo).fill(Theme.bg).padding(-Theme.bubbleHalo) }
                .overlay(alignment: .topTrailing) {
                    if unread > 0 {
                        Text("\(unread)").font(Theme.badgeTextFont).foregroundStyle(Theme.onAccent)
                            .frame(minWidth: Theme.coachBadge, minHeight: Theme.coachBadge)
                            .background(Theme.text, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.bg, lineWidth: Theme.controlStrokeWidth))
                            .offset(x: Space.xs, y: -Space.xs)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.coachPressable)
        .onGeometryChange(for: CGPoint.self) { CGPoint(x: $0.frame(in: .global).midX, y: $0.frame(in: .global).midY) } action: { desk.bubble = $0 }
        .offset(y: hop ? -Space.s : 0)
        .accessibilityLabel("Coach")
        .accessibilityValue(unread > 0 ? "\(unread) nouveau\(unread > 1 ? "x" : "") message\(unread > 1 ? "s" : "")" : "")
        .accessibilityHint("Ouvre la conversation")
        .accessibilityIdentifier("bulle-coach")
        .task(id: unread) {
            guard unread > 0, !reduceMotion else { return }
            // Elle appelle tant qu'un message attend : deux petits sauts, puis une pause.
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(900))
                for up in [true, false, true, false] {
                    withAnimation(.bouncy(duration: 0.25)) { hop = up }
                    try? await Task.sleep(for: .milliseconds(200))
                }
                hop = false
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

/// Après un changement : ce qui vient d'être fait, et « Annuler ». S'efface seul, sauf avec VoiceOver.
struct UndoBanner: View {
    @Environment(PlanStore.self) private var store
    @Environment(CoachDesk.self) private var desk
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var working = false
    private static let shown = Duration.seconds(8)

    var body: some View {
        if let point = store.undos.first(where: { $0.id == store.undoShown }), store.canUndo(point.id) || working {
            HStack(spacing: Space.m) {
                Label(point.label, systemImage: "checkmark").font(.strong).foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    working = true
                    Task { await store.undo(point.id); working = false }
                } label: {
                    Text("Annuler").font(.strong).foregroundStyle(Theme.onAccent).underline()
                        .frame(minHeight: Theme.minTap).contentShape(Rectangle())
                }
                .buttonStyle(.coachPressable)
                .disabled(working)
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.xs)
            .background(Theme.text, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            .padding(.horizontal, Theme.screenMargin)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            // Conversation ouverte : le bandeau est dessous, son temps ne court pas (« Annuler » reste dans le fil).
            .task(id: [point.id.hashValue, desk.isOpen ? 1 : 0]) {
                guard !desk.isOpen else { return }
                AccessibilityNotification.Announcement("\(point.label). Annuler possible.").post()
                guard !voiceOver else { return }
                try? await Task.sleep(for: Self.shown)
                if !Task.isCancelled { withAnimation { store.dismissUndo() } }
            }
        }
    }
}
