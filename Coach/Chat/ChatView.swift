// ChatView.swift — la conversation avec le coach (#286) : le fil, et des réponses à toucher. Pas de texte libre, pas d'IA.

import SwiftUI

struct ChatView: View {
    @Environment(PlanStore.self) private var store
    @Environment(CoachDesk.self) private var desk

    var body: some View {
        VStack(spacing: 0) {
            header
            ThreadScroll(isTyping: desk.isTyping, undo: { desk.undo($0, store) }, open: { desk.show($0, store) },
                         redo: { desk.redo($0, store) })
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
            AccessibilityNotification.Announcement("Coach. \(message.spoken)").post()
        }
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
}

/// Le fil gardé, le même partout : jours, phrases, changements qu'on peut encore retirer.
struct ThreadScroll: View {
    let isTyping: Bool
    let undo: (UUID) -> Void
    /// Le détail de la séance ajoutée.
    let open: (PlannedSession) -> Void
    /// nil : la question ne se repose pas depuis cet écran.
    var redo: ((ChatStep) -> Void)?
    @Environment(PlanStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let bottom = "bas"
    /// Le fil s'ouvre sur les derniers messages ; les autres se demandent.
    private static let page = 60
    @State private var shown = Self.page
    @State private var scrolling: Task<Void, Never>?

    var body: some View {
        let all = store.thread.messages
        let messages = Array(all.suffix(shown))
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s) {
                    if all.count > messages.count {
                        Button("Messages plus anciens") {
                            // On reste où on lisait.
                            let first = messages.first?.id
                            shown += Self.page
                            Task { proxy.scrollTo(first, anchor: .top) }
                        }
                            .buttonStyle(.coachQuiet())
                            .padding(.bottom, Space.s)
                    }
                    ForEach(Array(messages.enumerated()), id: \.element.id) { i, message in
                        if i == 0 || !Calendar.current.isDate(message.date, inSameDayAs: messages[i - 1].date) {
                            Text(Self.day(message.date)).font(.label).foregroundStyle(Theme.muted)
                                .padding(.top, Space.s)
                                .accessibilityAddTraits(.isHeader)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            if let lines = message.lines { ChangeCard(lines: lines) } else {
                                MessageBubble(text: message.text, fromCoach: message.fromCoach)
                                if let session = added(message) {
                                    Button { open(session) } label: { SessionLine(session: session.effective, opens: true) }
                                        .buttonStyle(.coachPressable)
                                        .accessibilityIdentifier("seance-ajoutee")
                                        .padding(.top, Space.s)
                                }
                                if let card = message.card {
                                    ProposalCard(card: card).padding(.top, Space.s)
                                    if let after = card.after { MessageBubble(text: after, fromCoach: true).padding(.top, Space.s) }
                                }
                            }
                            if !isTyping { takeBack(message) }
                        }
                        .transition(reduceMotion ? .opacity : .pop(message.fromCoach ? .bottomLeading : .bottomTrailing))
                    }
                    if isTyping { TypingBubble().transition(reduceMotion ? .opacity : .pop(.bottomLeading)) }
                }
                .animation(reduceMotion ? nil : Motion.bounce, value: all.last?.id)
                .animation(reduceMotion ? nil : Motion.bounce, value: isTyping)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.screenMargin)
                .padding(.vertical, Space.m)
                // Tout le fil, marge du bas comprise.
                .id(Self.bottom)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: all.last?.id) { scroll(proxy) }
            // La barre de réponses change de hauteur : la dernière phrase reste visible.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in scroll(proxy) }
            .onChange(of: isTyping) { scroll(proxy) }
        }
    }

    /// Telle qu'elle est maintenant dans le plan ; retirée depuis, sa ligne disparaît.
    private func added(_ message: ChatMessage) -> PlannedSession? {
        message.sessionId.flatMap { id in store.plan?.sessions.first { $0.id == id } }
    }

    /// « Annuler » sous ce qui a été fait, « Changer ma réponse » sous un ressenti.
    @ViewBuilder private func takeBack(_ message: ChatMessage) -> some View {
        if let id = message.undo, store.canUndo(id) {
            link("Annuler", id: "annuler-message") { undo(id) }
        } else if let redo, let step = message.redo, store.canRedo(step), isLatest(message) {
            link("Changer ma réponse", id: "changer-reponse") { redo(step) }
        }
    }

    /// Une seule fois par question : sous la dernière réponse donnée.
    private func isLatest(_ message: ChatMessage) -> Bool { store.thread.messages.last { $0.redo == message.redo }?.id == message.id }

    private func link(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "arrow.uturn.backward").font(.strong).foregroundStyle(Theme.muted)
                .padding(.horizontal, Space.s)
                .frame(minHeight: Theme.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.coachPressable)
        .accessibilityIdentifier(id)
    }

    /// Une fois la phrase et la barre du bas en place : plus tôt, le fil s'arrêterait avant la dernière ligne.
    private func scroll(_ proxy: ScrollViewProxy) {
        scrolling?.cancel()
        scrolling = Task {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(Self.bottom, anchor: .bottom) }
        }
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

/// Une proposition du coach en chiffres : avant → après, sur une carte sombre.
struct ProposalCard: View {
    let card: ChatCard

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(card.title).font(.strong).foregroundStyle(Theme.text)
            ForEach(card.lines) { line in
                CompareRow(row: .init(title: line.name, before: line.before, after: line.after), showsLine: false, spokenArrow: "puis")
            }
            Text(card.caption).font(.detail).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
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
        VStack(alignment: .leading, spacing: Space.m) {
            if let main = replies.first(where: \.isMain) {
                Button(main.label) { choose(main) }
                    .buttonStyle(.coachPrimary())
                    .accessibilityIdentifier("reponse-\(main.label)")
            }
            chips(replies.filter { !$0.isMain })
        }
    }

    private func chips(_ replies: [ChatReply]) -> some View {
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
