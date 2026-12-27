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
    /// Séance menée par l'iPhone : affichée tout en haut de l'app, car la page d'où elle part change dès qu'elle est comptée.
    var guided: PlannedSession?
    var guidedDone = false
    /// L'accueil est affiché : la bulle ouvre sur le mot du jour.
    @ObservationIgnored var onHome = true
    /// Réponses propres au mot du jour, avant les changements habituels.
    private var quick: [CoachWord.Quick] = []
    /// Pages ouvertes en plein écran, par-dessus la barre d'onglets.
    var fullPages = 0
    /// Écrans dont la barre du bas prend la place de la bulle.
    var coveredBy = 0
    /// Centre de la bulle à l'écran : la conversation s'ouvre depuis elle et s'y replie.
    @ObservationIgnored var bubble = CGPoint.zero
    /// « Où j'en suis ? » : ouvre l'onglet Progrès.
    @ObservationIgnored var showProgress: () -> Void = {}
    /// Fin d'une séance : retour à l'accueil, où le coach parle.
    @ObservationIgnored var showHome: () -> Void = {}

    /// Le temps d'une phrase : on voit que le coach répond, sans attendre.
    private static let typing = Duration.milliseconds(600)

    /// Réponses à montrer maintenant.
    func replies(_ store: PlanStore) -> [ChatReply] {
        if isTyping { return [] }
        if let live { return quick.map { ChatReply(label: $0.label, effect: .step(.start)) } + live.replies }
        if let step = store.thread.pending, store.isOpen(step) { return store.chat().turn(step).replies }
        return start(store)
    }

    private func start(_ store: PlanStore) -> [ChatReply] {
        let base = store.chat().turn(.start).replies
        return store.canUndo ? [ChatReply(label: "Annuler", effect: .action(.undo))] + base : base
    }

    func open(_ store: PlanStore) {
        if store.news.isEmpty, store.thread.pending.map({ store.isOpen($0) }) != true, let word = store.wordOfDay(),
           onHome || store.wordCalls(word) {
            begin(word, store)
        } else if store.thread.messages.isEmpty { store.editThread { $0.say(Self.hello, at: .now) } }
        shownAt = .now
        store.editThread { $0.markRead(at: .now) }
        isOpen = true
    }

    /// Le mot du jour, dit une seule fois ; ses réponses restent tant que rien d'autre n'a été dit.
    private func begin(_ word: CoachWord, _ store: PlanStore) {
        let said = store.hasSaid(word)
        let isLast = store.thread.messages.last?.text == word.text
        let open = word.isChoice && !store.answeredWordToday
        guard !said || isLast || open else { return }
        if !isLast { store.editThread { $0.say(word.text, at: .now) } }
        // Un choix à faire : lui d'abord, seul ; le reste derrière « Autre chose ».
        let chat = store.chat()
        let main = word.sessionId.map { word.calls ? [] : chat.turn(.session($0)).replies }
            ?? chat.turn(.start).replies.filter { $0.label == CoachChat.wantsMore }
        live = ChatTurn(text: word.text, replies: main + [ChatReply(label: "Autre chose", effect: .step(.start))])
        quick = word.quick
    }

    /// Réponse au mot du jour ; false : une réponse habituelle.
    private func answerQuick(_ label: String, _ store: PlanStore) async -> Bool {
        guard let chosen = quick.first(where: { $0.label == label }) else { quick = []; return false }
        quick = []
        store.editThread { $0.answer(label, at: .now); $0.markRead(at: .now) }
        let after = live?.replies ?? []
        switch chosen.act {
        case .why(let text):
            await say(ChatTurn(text: text, replies: after), step: nil, store)
        case .keep, .adapt:
            // La journée a pu changer depuis la question (séance lancée, nouveau jour) : rien n'est promis à tort.
            let isValid = store.wordOfDay()?.quick.contains(chosen) == true
            if isValid {
                isTyping = true
                store.markWordAnswered()
                if case .adapt(let id) = chosen.act { await store.adaptTodayToRecovery(id) } else { await store.keepPlannedToday() }
            }
            let done = isValid && store.wordOfDay()?.quick.contains(chosen) != true
            await say(ChatTurn(text: done ? "C'est fait." : "Je n'ai rien changé. Regarde ta séance du jour.", replies: []), step: nil, store)
            live = nil
        }
        return true
    }

    static let hello = "Salut. Dis-moi ce que tu veux changer, je m'occupe du reste."

    /// Ouvre la conversation sur une question précise (« Modifier samedi »).
    func ask(_ step: ChatStep, saying text: String, _ store: PlanStore) {
        guard !isTyping else { return }
        store.editThread { $0.setAside(); $0.answer(text, at: .now) }
        live = ChatTurn(text: "", replies: [])
        quick = []
        shownAt = .now
        isOpen = true
        store.editThread { $0.markRead(at: .now) }
        Task { await say(store.chat().turn(step), step: step, store) }
    }

    func reply(_ reply: ChatReply, _ store: PlanStore) async {
        guard !isTyping else { return }
        if await answerQuick(reply.label, store) { return }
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
            showProgress()
        case .go(let action, let done):
            isTyping = true
            let better = await store.perform(action)
            try? await Task.sleep(for: Self.typing)
            isTyping = false
            live = nil
            shownAt = .now
            store.editThread { $0.say(better ?? done, at: .now); $0.markRead(at: .now) }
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
        quick = []
        if !isTyping { store.postCoachNews() }
    }
}

extension View {
    /// Écran avec sa propre barre en bas : la bulle s'efface.
    func coversCoachBubble() -> some View { modifier(CoversCoachBubble(full: false)) }

    /// Page en plein écran, comme dans la maquette : ni barre d'onglets, ni bulle.
    func fullPage() -> some View { modifier(CoversCoachBubble(full: true)) }
}

private struct CoversCoachBubble: ViewModifier {
    let full: Bool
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
        if full { desk?.fullPages += covers ? 1 : -1 }
    }
}
