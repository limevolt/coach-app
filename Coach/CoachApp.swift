// CoachApp.swift — point d'entrée de l'app iPhone

import SwiftUI

@main
struct CoachApp: App {
    @State private var store: PlanStore
    @Environment(\.scenePhase) private var scenePhase

    init() {
        LegacySettings.clean()
        // Restauration interrompue (app fermée en route) : les données d'avant reviennent avant toute lecture (#238).
        try? Backup.recoverIfInterrupted(directory: .documentsDirectory)
        // Fichier chiffré préparé pour le partage, resté là si l'app a été fermée avant : supprimé.
        Backup.removeLeftoverFiles()
        _store = State(initialValue: PlanStore())
        TrainingDays.fillIfEmpty(from: CoachStorage.loadSettings())
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environment(\.reloadStore, reloadStore)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .font(.text)
                // « Ouvrir avec Coach » depuis Mail, Fichiers ou le partage
                .onOpenURL { url in
                    Task { await store.importFile(url) }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            // Une fois par jour : reprogramme les prochaines séances sur la montre
            if phase != .inactive { CoachNotifier.shared.refresh(store) }
            if phase == .active {
                store.reloadMiniIfNeeded()
                Task { await store.sync(force: false) }
            }
        }
    }

    /// Après une restauration (#238) : tout est relu depuis le disque (plan, journaux, réglages, mémoire du coach),
    /// puis le plan et les séances faites repartent vers la montre et l'app Exercice.
    @MainActor private func reloadStore() {
        store.reloadFromDisk()
        TrainingDays.fillIfEmpty(from: CoachStorage.loadSettings())
        Task { await store.sync(force: true, quiet: true) }
    }
}

struct ContentView: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab = AppTab.home
    /// La conversation avec le coach (#286), ouverte par-dessus n'importe quel onglet.
    @State private var desk = CoachDesk()
    @State private var keyboardShown = false
    /// Appui sur l'onglet déjà choisi (#64) : compteur transmis à l'onglet (`tabReselect`).
    @Namespace private var startZoom
    @State private var reselects: [AppTab: Int] = [:]
    /// Onglets déjà ouverts : un onglet n'est créé qu'à sa première visite, puis gardé en mémoire.
    @State private var visited: Set<AppTab> = [.home]
    /// Séance de la montre suivie sur l'iPhone (#130, étape 3) ; `closedMirror` : fermée sur l'iPhone,
    /// on ne la rouvre pas tant qu'elle continue sur la montre.
    @State private var mirrorSession: PlannedSession?
    @State private var closedMirror: String?
    /// Écran de suivi vraiment affiché (une autre feuille ouverte peut l'empêcher de s'afficher).
    @State private var shownMirror: String?
    /// Séance finie sur l'iPhone seul depuis l'écran de suivi : « Donner mon ressenti » ouvre le retour ensuite.
    @State private var feedbackAfterMirror: PlannedSession?
    @State private var feedbackSession: PlannedSession?
    /// Hauteur du bandeau « séance en cours » : réservée sous chaque page (#146).
    @State private var bannerHeight: CGFloat = 0
    /// Page « Course en cours » (#152) ; `shownRun` : vraiment affichée (le bandeau s'efface).
    @State private var runPage: PlannedSession?
    @State private var shownRun: String?

    enum AppTab: Hashable { case home, plan, progress }

    private static let tabs: [CoachTab<AppTab>] = [
        CoachTab(id: .home, title: "Aujourd'hui", systemImage: "smallcircle.filled.circle"),
        CoachTab(id: .plan, title: "Plan", systemImage: "calendar"),
        CoachTab(id: .progress, title: "Progrès", systemImage: "chart.line.uptrend.xyaxis")
    ]

    init() {
        NavigationBarStyle.apply()
    }

    var body: some View {
        // #69 : plus de TabView native (sa barre, même masquée, réservait sa place un instant à chaque
        // changement d'onglet : le contenu sautait). Les trois onglets restent en mémoire (leur état est
        // gardé), un seul est visible ; la barre de Coach est posée une seule fois, au-dessus.
        ZStack {
            tabContent(.home) { HomeView() }
            tabContent(.plan) { PlanPathPage() }
            tabContent(.progress) { ProgressPage() }
        }
        .overlay(alignment: .bottom) { bar }
        .overlay(alignment: .bottomTrailing) { bubble }
        .overlay(alignment: .top) { UndoBanner().animation(reduceMotion ? nil : .snappy, value: store.undoShown) }
        .accessibilityHidden(desk.isOpen)
        // Par-dessus l'app, pas une page à part : les alertes et le suivi de la montre passent encore devant.
        .overlay {
            GeometryReader { geometry in
                if desk.isOpen {
                    let corner = geometry.frame(in: .global)
                    ChatView()
                        .accessibilityAddTraits(.isModal)
                        .transition(reduceMotion ? .opacity
                                    : .circle(from: CGPoint(x: desk.bubble.x - corner.minX, y: desk.bubble.y - corner.minY)))
                }
            }
        }
        .modifier(BadgePartyHost(isFree: !desk.isOpen && mirrorSession == nil && runPage == nil && desk.guided == nil && feedbackSession == nil))
        .animation(desk.isOpen ? Motion.open : Motion.close, value: desk.isOpen)
        .environment(desk)
        .task {
            desk.showProgress = { tab = .progress }
            desk.showHome = {
                // Même si l'accueil est déjà là : il revient à son premier écran, où le coach parle.
                reselects[.home, default: 0] += 1
                tab = .home
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardShown = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardShown = false }
        // « Voir mon plan » après une restauration (#238).
        .environment(\.openPlanTab) { tab = .plan }
        .onChange(of: tab) { _, new in visited.insert(new); desk.onHome = new == .home }
        // Une séance de circuit tourne sur la montre : l'iPhone ouvert l'affiche en grand.
        // Vérifié à chaque message (toutes les 5 s) : l'iPhone ouvert en pleine séance la rattrape.
        .onChange(of: GuidedMirror.shared.messages, initial: true) { _, _ in presentMirrorIfNeeded() }
        // Bandeau ou « En cours sur ta montre » (#146) : l'écran de suivi fermé se rouvre.
        .onChange(of: GuidedMirror.shared.reopenToken) { _, _ in
            // Seulement une séance qui tourne encore sur la montre (pas une séance finie entre-temps).
            guard let id = GuidedMirror.shared.reopenId, GuidedMirror.shared.live?.sessionId == id else { return }
            closedMirror = nil
            // Demandé plus tôt mais jamais affiché (une autre feuille était ouverte) : on redemande.
            if let pending = mirrorSession, shownMirror != pending.id { mirrorSession = nil }
            presentMirrorIfNeeded()
        }
        // Course lancée depuis l'iPhone ou la montre, bandeau ou « En cours sur ta montre » (#152) : la page s'ouvre.
        // `initial` : départ reçu de la montre avant que l'écran existe (app fermée, réveillée par le message).
        .onChange(of: RunInProgress.shared.openToken, initial: true) { _, token in
            if token > 0 { presentRun() }
        }
        // Hauteur mesurée du bandeau (0 quand il n'est pas affiché).
        .environment(\.tabAccessoryHeight, bannerHeight)
        // Captures (#146) : une séance de renfo « tourne sur la montre », en repos.
        .task { await simulateWatchForCaptures() }
        .fullScreenCover(item: $mirrorSession, onDismiss: {
            // Fermé (même en attente de la montre) : pas rouvert tant que cette séance continue sur la montre.
            closedMirror = GuidedMirror.shared.live?.sessionId ?? GuidedMirror.shared.expectedId
            GuidedMirror.shared.clearExpected()
            shownMirror = nil
            if let pending = feedbackAfterMirror {
                feedbackAfterMirror = nil
                feedbackSession = pending
            }
        }) { session in
            GuidedRunView(session: session, mode: .mirror) { feedbackAfterMirror = session }
                .onAppear { shownMirror = session.id }
        }
        .fullScreenCover(item: $desk.guided, onDismiss: {
            if desk.guidedDone {
                desk.guidedDone = false
                store.postCoachNews()
                desk.showHome()
                // « C'était comment ? » : le coach demande tout de suite.
                if !store.news.isEmpty { desk.open(store) }
            }
            presentMirrorIfNeeded()
        }) { session in
            GuidedRunView(session: session) { desk.guidedDone = true }.zoomed(from: session.id, in: startZoom)
        }
        .environment(\.startZoom, startZoom)
        .fullScreenCover(item: $runPage, onDismiss: {
            shownRun = nil
            presentMirrorIfNeeded()   // un renfo arrivé de la montre pendant la page (#152)
        }) { run in
            RunInProgressView(session: run)
                .onAppear { shownRun = run.id }
        }
        .sheet(item: $feedbackSession) { FeedbackSheet(session: $0) }
        .alert("Coach",
               isPresented: Binding(get: { store.alertMessage != nil },
                                    set: { if !$0 { store.alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.alertMessage ?? "")
        }
    }
}

extension ContentView {
    /// Mode démo seulement : faux état de la montre, envoyé comme elle le ferait (toutes les 5 s).
    private func simulateWatchForCaptures() async {
        guard DemoMode.isOn, let id = DemoMode.watchSessionId,
              let exercises = store.plan?.sessions.first(where: { $0.id == id })?.strength?.exercises else { return }
        var clock = StrengthClock()
        let start = Date.now.addingTimeInterval(-10)
        clock.begin(exercises, at: start)
        clock.tick(exercises, at: start.addingTimeInterval(TimeInterval(StartCountdown.seconds)))
        clock.setDone(exercises, at: .now)
        while !Task.isCancelled {
            let sync = GuidedSync(sessionId: id, segmentCount: exercises.count, clock: GuidedClock(), strength: clock)
            if let data = try? JSONEncoder().encode(sync) { GuidedMirror.shared.receive(data) }
            try? await Task.sleep(for: .seconds(5))
        }
    }

    /// Page « Course en cours » (#152). Demandée mais jamais affichée (autre présentation à l'écran) :
    /// on l'oublie et on la redemande, sinon le bandeau ne rouvrirait plus rien.
    private func presentRun() {
        if let pending = runPage, shownRun != pending.id {
            runPage = nil
            Task { @MainActor in presentRun() }
            return
        }
        guard runPage == nil, mirrorSession == nil, desk.guided == nil, let run = store.runInProgress() else { return }
        runPage = run
    }

    /// Séance de circuit ou de renfo (#142) en cours sur la montre : l'écran de suivi s'ouvre (une fois par séance si on le ferme).
    private func presentMirrorIfNeeded() {
        guard let showId = GuidedMirror.shared.sessionToShow else {
            closedMirror = nil
            // Demandé mais jamais affiché (une autre feuille était ouverte) : on oublie.
            if let pending = mirrorSession, shownMirror != pending.id { mirrorSession = nil }
            return
        }
        if let pending = mirrorSession, shownMirror != pending.id, pending.id != showId { mirrorSession = nil }
        // Séance déjà notée faite (finie sur l'iPhone seul) : un état tardif de la montre ne rouvre rien.
        if store.isDone(showId), GuidedMirror.shared.expectedId != showId { return }
        // Écran fermé, puis « C'est parti » de nouveau : c'est une nouvelle demande, il se rouvre.
        guard mirrorSession == nil, desk.guided == nil, closedMirror != showId || GuidedMirror.shared.expectedId == showId,
              let session = store.plan?.sessions.first(where: { $0.id == showId })?.effective,
              GuidedRunView.canGuide(session) else { return }
        // Page « Course en cours » ouverte (#152) : le renfo passe d'abord ; il s'ouvre une fois la page fermée.
        if runPage != nil {
            runPage = nil
            return
        }
        mirrorSession = session
    }

    /// Un onglet : toujours là (état gardé), visible et actif seulement s'il est choisi.
    @ViewBuilder
    private func tabContent(_ id: AppTab, @ViewBuilder _ content: () -> some View) -> some View {
        let shown = tab == id
        if shown || visited.contains(id) {
            content()
                .environment(\.tabReselect, reselects[id, default: 0])
                .environment(\.tabVisible, shown)
                .opacity(shown ? 1 : 0)
                .allowsHitTesting(shown)
                .accessibilityHidden(!shown)
                .zIndex(shown ? 1 : 0)
        }
    }

    /// La bulle du coach, sur tous les onglets ; elle s'efface devant une barre fixée en bas et le clavier.
    private var bubble: some View {
        ZStack { if showsBubble { placedBubble } }.animation(reduceMotion ? nil : Motion.bounce, value: showsBubble)
    }

    private var showsBubble: Bool { store.plan != nil && desk.coveredBy == 0 && !keyboardShown }

    private var placedBubble: some View {
        CoachBubble()
            .padding(.trailing, Theme.screenMargin)
            .padding(.bottom, Theme.tabBarHeight + Theme.tabBarBottomPadding + Theme.coachBubbleGap + bannerHeight)
            .transition(.scale.combined(with: .opacity))
    }

    private var bar: some View {
        ZStack {
            if desk.fullPages == 0 { tabBar.transition(.opacity) }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: desk.fullPages == 0)
    }

    private var tabBar: some View {
        CoachTabBar(tabs: Self.tabs, selection: $tab, accessory: banner) { reselected in
            reselects[reselected, default: 0] += 1
        }
    }

    /// Séance qui tourne sur la montre alors que son écran de suivi est fermé (#146).
    private func bannerSession(at now: Date) -> PlannedSession? {
        GuidedMirror.shared.bannerSessionId(at: now, mirrorShown: shownMirror != nil).flatMap(followable)
    }

    /// Séance qu'on peut suivre sur l'iPhone : dans le plan, circuit ou renfo, pas encore notée faite.
    private func followable(_ id: String) -> PlannedSession? {
        guard !store.isDone(id), let session = store.plan?.sessions.first(where: { $0.id == id })?.effective,
              GuidedRunView.canGuide(session) else { return nil }
        return session
    }

    private var banner: AnyView? {
        AnyView(
            // Revu chaque seconde : le bandeau s'efface aussi quand la montre se tait (séance plus en cours).
            TimelineView(.periodic(from: .now, by: 1)) { context in
                if let session = bannerSession(at: context.date), let sync = GuidedMirror.shared.live(at: context.date) {
                    SessionRunningBanner(session: session, sync: sync) { GuidedMirror.shared.reopen(session.id) }
                } else if shownRun == nil, shownMirror == nil, let run = store.runInProgress(at: context.date) {
                    // Course en cours dans l'app Exercice, page fermée (#152).
                    SessionRunningBanner(session: run, sync: nil) { RunInProgress.shared.open() }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bannerHeight = $0 }
        )
    }
}
