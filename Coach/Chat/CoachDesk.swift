// CoachDesk.swift — où en est la conversation à l'écran (#286) : ouverte ou non, la question en cours, « Le coach écrit ».
// Le fil lui-même (messages gardés) appartient à `PlanStore`.

import SwiftUI

@MainActor @Observable
final class CoachDesk {
    var isOpen = false
    private(set) var isTyping = false
    /// « Oui / Non » ou suite de la question en cours ; nil : la question en attente du fil, sinon l'accueil du coach.
    private var live: ChatTurn?
    private var shownAt = Date.now
    /// Écrans dont la barre du bas prend la place de la bulle.
    var coveredBy = 0
    /// « Où j'en suis ? » : ouvre l'onglet Progrès.
    @ObservationIgnored var showProgress: () -> Void = {}
    /// Fin d'une séance : retour à l'accueil, où le coach parle.
    @ObservationIgnored var showHome: () -> Void = {}

    /// Le temps d'une phrase : on voit que le coach répond, sans attendre.
    private static let typing = Duration.milliseconds(600)

    /// Réponses à montrer maintenant.
    func replies(_ store: PlanStore) -> [ChatReply] {
        if isTyping { return [] }
        if let live { return live.replies }
        if let step = store.thread.pending, store.isOpen(step) { return store.chat().turn(step).replies }
        return start(store)
    }

    private func start(_ store: PlanStore) -> [ChatReply] {
        let base = store.chat().turn(.start).replies
        return store.canUndo ? [ChatReply(label: "Annuler", effect: .action(.undo))] + base : base
    }

    func open(_ store: PlanStore) {
        if store.thread.messages.isEmpty { store.editThread { $0.say(Self.hello, at: .now) } }
        shownAt = .now
        store.editThread { $0.markRead(at: .now) }
        isOpen = true
    }

    static let hello = "Salut. Dis-moi ce que tu veux changer, je m'occupe du reste."

    /// Ouvre la conversation sur une question précise (« Modifier samedi »).
    func ask(_ step: ChatStep, saying text: String, _ store: PlanStore) {
        guard !isTyping else { return }
        store.editThread { $0.setAside(); $0.answer(text, at: .now) }
        live = ChatTurn(text: "", replies: [])
        shownAt = .now
        isOpen = true
        store.editThread { $0.markRead(at: .now) }
        Task { await say(store.chat().turn(step), step: step, store) }
    }

    func reply(_ reply: ChatReply, _ store: PlanStore) async {
        guard !isTyping else { return }
        let asked = live == nil ? min(shownAt, store.thread.messages.last?.date ?? shownAt) : shownAt
        store.editThread { $0.answer(reply.label, at: .now); $0.markRead(at: .now) }
        let now = Date.now
        switch store.chat(now: now).resolve(reply.effect, shownAt: max(asked, Calendar.current.startOfDay(for: shownAt)),
                                            preview: { store.chatPreview($0, now: now) }) {
        case .say(let turn):
            var step: ChatStep?
            if case .step(let s) = reply.effect { step = s }
            await say(turn, step: step, store)
        case .go(.showProgress, _):
            live = nil
            isOpen = false
            isTalkingHere = false
            showProgress()
        case .go(let action, let done):
            isTyping = true
            let better = await store.perform(action)
            try? await Task.sleep(for: Self.typing)
            isTyping = false
            live = nil
            shownAt = .now
            store.editThread { $0.say(better ?? done, at: .now); $0.markRead(at: .now) }
            // Sur l'accueil, la suite attend « Ok » : elle cacherait cette réponse.
            if isOpen { store.postCoachNews(); store.editThread { $0.markRead(at: .now) } }
        }
    }

    private func say(_ turn: ChatTurn, step: ChatStep?, _ store: PlanStore) async {
        isTyping = true
        try? await Task.sleep(for: Self.typing)
        isTyping = false
        live = turn
        shownAt = .now
        store.editThread { $0.say(turn.text, step: step, at: .now); $0.markRead(at: .now) }
    }

    /// Réponse touchée sur l'accueil : la suite reste sur place, sans ouvrir la conversation.
    private(set) var isTalkingHere = false

    func replyHere(_ reply: ChatReply, _ store: PlanStore) async {
        isTalkingHere = true
        await self.reply(reply, store)
    }

    /// « Pourquoi ? » : une explication, sans rien changer.
    func explain(_ text: String, _ store: PlanStore) {
        store.editThread { $0.setAside(); $0.answer("Pourquoi ?", at: .now); $0.say(text, at: .now); $0.markRead(at: .now) }
        live = ChatTurn(text: text, replies: [])
        isTalkingHere = true
    }

    func stopTalkingHere(_ store: PlanStore) {
        isTalkingHere = false
        live = nil
        store.postCoachNews()
    }

    /// Suite de la question touchée sur l'accueil ; vide : le coach a fini.
    var repliesHere: [ChatReply] { isTyping ? [] : live?.replies ?? [] }

    /// Demande précise depuis un écran (« Je la fais aujourd'hui ») : même chemin qu'une réponse touchée.
    func propose(_ action: ChatAction, saying text: String, _ store: PlanStore) {
        guard !isTyping else { return }
        shownAt = .now
        isOpen = true
        store.editThread { $0.setAside() }
        Task { await reply(ChatReply(label: text, effect: .action(action)), store) }
    }

    func close(_ store: PlanStore) {
        isOpen = false
        // Une question laissée en suspens se repose à neuf, avec le plan du moment.
        live = nil
        if !isTyping { store.postCoachNews() }
    }
}

extension View {
    /// Écran avec sa propre barre en bas : la bulle s'efface.
    func coversCoachBubble() -> some View { modifier(CoversCoachBubble()) }
}

private struct CoversCoachBubble: ViewModifier {
    @Environment(CoachDesk.self) private var desk: CoachDesk?
    @Environment(\.tabVisible) private var tabVisible
    @State private var counted = false

    func body(content: Content) -> some View {
        content
            .onAppear { count(tabVisible) }
            .onDisappear { count(false) }
            // Les onglets restent en mémoire : seul celui qu'on voit compte.
            .onChange(of: tabVisible) { _, visible in count(visible) }
    }

    private func count(_ covers: Bool) {
        guard covers != counted else { return }
        counted = covers
        desk?.coveredBy += covers ? 1 : -1
    }
}
