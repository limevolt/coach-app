// ChatView.swift — la conversation avec le coach (#286) : le fil, et des réponses à toucher. Pas de texte libre, pas d'IA.

import SwiftUI

struct ChatView: View {
    @Environment(PlanStore.self) private var store
    @Environment(CoachDesk.self) private var desk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let bottom = "bas"

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.s) {
                        ForEach(Array(store.thread.messages.enumerated()), id: \.element.id) { i, message in
                            if i == 0 || !Calendar.current.isDate(message.date, inSameDayAs: store.thread.messages[i - 1].date) {
                                Text(Self.day(message.date)).font(.label).foregroundStyle(Theme.muted)
                                    .padding(.top, Space.s)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            MessageBubble(text: message.text, fromCoach: message.fromCoach)
                                .transition(reduceMotion ? .opacity : .pop(message.fromCoach ? .bottomLeading : .bottomTrailing))
                        }
                        if desk.isTyping { TypingBubble().transition(reduceMotion ? .opacity : .pop(.bottomLeading)) }
                        Color.clear.frame(height: 0).id(Self.bottom)
                    }
                    .animation(Motion.bounce, value: store.thread.messages.count)
                    .animation(Motion.bounce, value: desk.isTyping)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.screenMargin)
                    .padding(.vertical, Space.m)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: store.thread.messages.count) { scroll(proxy) }
                .onChange(of: desk.isTyping) { scroll(proxy) }
            }
            ReplyChips(replies: desk.replies(store)) { reply in Task { await desk.reply(reply, store) } }
                .padding(.horizontal, Theme.screenMargin)
                .padding(.vertical, Space.m)
                .frame(maxWidth: .infinity, minHeight: Theme.primaryButtonHeight * 2, alignment: .topLeading)
                .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: Theme.quietStroke) }
        }
        .background(Theme.bg.ignoresSafeArea())
        .accessibilityAction(.escape) { desk.close(store) }
        .onChange(of: store.thread.messages.last) { _, message in
            guard let message, message.fromCoach else { return }
            AccessibilityNotification.Announcement("Coach. \(message.text)").post()
        }
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(Self.bottom, anchor: .bottom) }
    }

    private var header: some View {
        ZStack {
            HStack(spacing: Space.m) {
                CoachMark()
                Text("Coach").font(.cardTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            }
            Button { desk.close(store) } label: {
                Image(systemName: "chevron.down").font(Theme.iconFont).foregroundStyle(Theme.text)
                    .frame(width: Theme.quietButtonHeight, height: Theme.quietButtonHeight)
                    .background(Theme.card2, in: Circle())
            }
            .buttonStyle(.coachPressable)
            .accessibilityLabel("Fermer la conversation")
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, Theme.screenMargin)
        .padding(.vertical, Space.s)
    }

    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) { return "Aujourd'hui" }
        if calendar.isDateInYesterday(date) { return "Hier" }
        let text = date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

struct MessageBubble: View {
    let text: String
    let fromCoach: Bool

    var body: some View {
        Text(text).font(.strong)
            .foregroundStyle(fromCoach ? Theme.text : Theme.onAccent)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.l).padding(.vertical, Space.m)
            .background(fromCoach ? Theme.card2 : Theme.accent, in: BubbleShape(trailingTip: !fromCoach))
            .frame(maxWidth: Theme.messageMaxWidth, alignment: fromCoach ? .leading : .trailing)
            .frame(maxWidth: .infinity, alignment: fromCoach ? .leading : .trailing)
            .accessibilityLabel((fromCoach ? "Coach. " : "Toi. ") + text)
    }
}

/// Le coach écrit : ses trois traits qui respirent.
struct TypingBubble: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = false

    var body: some View {
        CoachLines().fill(Theme.onAccent)
            .frame(width: Space.xxl, height: Space.xl)
            .opacity(on ? 1 : Theme.unavailableOpacity)
            .padding(.horizontal, Space.l).padding(.vertical, Space.m)
            .background(Theme.accent, in: BubbleShape(trailingTip: false))
            .onAppear {
                guard !reduceMotion else { on = true; return }
                withAnimation(.easeInOut(duration: 0.4).repeatForever()) { on = true }
            }
            .accessibilityElement()
            .accessibilityLabel("Le coach écrit")
    }
}

/// Réponses à toucher : pastilles blanches, à la ligne quand il n'y a plus de place.
struct ReplyChips: View {
    let replies: [ChatReply]
    let choose: (ChatReply) -> Void

    var body: some View {
        ChipFlow(spacing: Space.s) {
            ForEach(Array(replies.enumerated()), id: \.element) { i, reply in
                Button { choose(reply) } label: { ReplyLabel(text: reply.label) }
                .buttonStyle(.coachPressable)
                .accessibilityIdentifier("reponse-\(reply.label)")
                .popIn(i)
            }
        }
    }
}

/// Une réponse : pastille blanche, texte noir.
struct ReplyLabel: View {
    let text: String

    var body: some View {
        Text(text).font(.strong).foregroundStyle(Theme.onAccent)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Space.l).padding(.vertical, Space.s)
            .frame(minHeight: Theme.minTap)
            .background(Theme.text, in: RoundedRectangle(cornerRadius: Theme.minTap / 2, style: .continuous))
    }
}
