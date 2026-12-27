// HomeView.swift — « Aujourd'hui » (#286) : la semaine, la séance du jour en grand, et le coach qui parle quand il a
// quelque chose à dire. Toucher un autre jour change la carte ; toucher l'onglet revient à aujourd'hui.

import SwiftUI

struct HomeView: View {
    @Environment(PlanStore.self) private var store
    @Environment(CoachDesk.self) private var desk
    @Environment(\.tabVisible) private var tabVisible
    @Environment(\.tabReselect) private var reselect
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var now = Date.now
    /// Semaine affichée : 0 = cette semaine, jusqu'à 2.
    @State private var week = 0
    @State private var selectedDay: Date?
    @State private var path = NavigationPath()
    @State private var showWizard = false
    @AppStorage("firstHelloSeen") private var helloSeen = false
    @State private var showRestore = false
    @State private var showSettings = false
    @State private var generateFor: GenerateTarget?
    @State private var mini: MiniTarget?
    @State private var why: WhyTarget?

    static let lastWeek = 2
    private static let topAnchor = "haut"
    struct WhyTarget: Identifiable { let id: String }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.l) {
                        if let plan = store.plan {
                            content(plan).id(Self.topAnchor)
                        } else {
                            NoPlanView(create: { showWizard = true }, restore: { showRestore = true },
                                       settings: { showSettings = true })
                        }
                    }
                }
                .refreshable { await refresh() }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    // Très grand texte : la phrase du coach défile avec la page, sinon elle cacherait tout.
                    if !typeSize.isAccessibilitySize { speech }
                }
                .onChange(of: reselect) {
                    path = NavigationPath()
                    selectedDay = nil
                    week = 0
                    withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(Self.topAnchor, anchor: .top) }
                }
            }
            .tabBarSpace()
            .background(Theme.bg.ignoresSafeArea())
            .navigationDestination(for: PlannedSession.self) { SessionDetailView(session: $0).tabBarSpace().coversCoachBubble() }
            .navigationDestination(for: HealthActivity.self) { ActivityDetailView(activity: $0).tabBarSpace().coversCoachBubble() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationTitle("Aujourd'hui")
            .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(Theme.bg) }
        }
        // Au retour dans l'app ou sur l'onglet, puis 15 s, 45 s et 2 min après : l'entraînement de la montre arrive
        // dans Santé avec du retard (#153).
        .task(id: [now.timeIntervalSince1970, tabVisible ? 1 : 0]) {
            guard tabVisible else { return }
            let start = ContinuousClock.now
            await refresh()
            for deadline in WeekText.healthRereads(from: start) {
                try? await Task.sleep(until: deadline, clock: .continuous)
                if Task.isCancelled { return }
                await refresh()
            }
        }
        .onChange(of: Calendar.current.startOfDay(for: now)) { selectedDay = nil; week = 0 }
        .onChange(of: scenePhase) { _, phase in if phase == .active { now = .now } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in now = .now }
        .sheet(item: $generateFor) { GenerateSessionSheet(date: $0.date) }
        .sheet(item: $why) { CoachWhySheet(sessionId: $0.id) }
        .sheet(item: $mini) { target in
            switch target {
            case .start(let proposal): RestDayMiniSheet(proposal: proposal)
            case .rate(let date): MiniFeelingSheet(date: date)
            }
        }
        .sheet(item: Binding(get: { store.newRunTestResult }, set: { store.newRunTestResult = $0 })) { RunTestResultSheet(result: $0) }
        .fullScreenCover(isPresented: $showWizard) { PlanWizardView(hello: !helloSeen).onDisappear { helloSeen = true } }
        // Tout premier lancement : le coach se présente sans attendre.
        .onAppear { if store.plan == nil, !helloSeen { showWizard = true } }
        .sheet(isPresented: $showRestore) { BackupRestoreSheet() }
        .fullScreenCover(isPresented: $showSettings) { SettingsView(close: { showSettings = false }) }
    }

    private func refresh() async {
        await store.refreshActivities(now: .now)
        // Une conversation en cours n'est pas coupée : la suite arrive quand elle se ferme.
        if !desk.isOpen, !desk.isTalkingHere { store.postCoachNews() }
    }

    // MARK: Page

    private func overview(_ plan: TrainingPlan, _ offset: Int) -> WeekOverview {
        let day = PlanWeeks.calendar().date(byAdding: .weekOfYear, value: offset, to: now) ?? now
        return WeekOverview.make(plan: plan, isDone: { store.isDone($0) }, now: now, weekOf: offset == 0 ? nil : day)
            .decorated(with: store.healthLinks, now: now)
            .marked(daysOff: store.activityChoices.daysOff)
    }

    /// Semaines qu'on peut regarder d'ici : jusqu'à la dernière du plan.
    private func weekCount(_ plan: TrainingPlan) -> Int {
        let cal = PlanWeeks.calendar()
        guard let last = plan.sessions.compactMap(\.dayStart).max() else { return 0 }
        let weeks = cal.dateComponents([.weekOfYear], from: PlanWeeks.start(of: now, calendar: cal),
                                       to: PlanWeeks.start(of: last, calendar: cal)).weekOfYear ?? 0
        return max(0, min(Self.lastWeek, weeks))
    }

    private func content(_ plan: TrainingPlan) -> some View {
        let shown = overview(plan, week)
        let day = shown.days.first { Calendar.current.isDate($0.date, inSameDayAs: selectedDay ?? (week == 0 ? now : shown.start)) }
        return VStack(alignment: .leading, spacing: Space.l) {
            header(plan, shown)
            WeekDots(days: shown.days, selected: Binding(get: { day?.date ?? now }, set: { selectedDay = $0 })) { (_: PlannedSession) in EmptyView() }
            // Une douleur passe avant la séance.
            PainAdviceCard()
            if let day {
                HomeDay(day: day, week: shown, now: now, generate: { generateFor = GenerateTarget(date: day.date) },
                        openMini: { mini = $0 }, newPlan: { showWizard = true })
                    .environment(\.coachSpeaks, typeSize.isAccessibilitySize || speechLine != nil)
                    .id(day.date)
                    .transition(.opacity)
            }
            OffDaysBanner()
            if let status = store.status {
                Text(status).font(.detail).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading)
            }
            if typeSize.isAccessibilitySize { speech }
        }
        .padding(.horizontal, Theme.screenMargin)
        .padding(.top, Space.xs)
        .padding(.bottom, Theme.coachBubble + Space.xl)
    }

    /// « Semaine 5 › · flamme 1/5 · J-52 · réglages »
    private func header(_ plan: TrainingPlan, _ shown: WeekOverview) -> some View {
        let count = weekCount(plan)
        let goal = plan.goals?.compactMap(\.daysLeft).filter { $0 >= 0 }.min()
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs)) : AnyLayout(HStackLayout(spacing: Space.m))
        return layout {
            HStack(spacing: 0) {
                if week > 0 { arrow("chevron.left", "Semaine précédente", to: week - 1) }
                Text(shown.weekNumber.map { "Semaine \($0)" } ?? "Hors plan")
                    .foregroundStyle(Theme.text).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if week < count { arrow("chevron.right", "Semaine suivante", to: week + 1) }
            }
            .layoutPriority(1)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            HStack(spacing: Space.m) {
                if shown.plannedCount > 0 {
                    HStack(spacing: Space.xs) {
                        Flame(height: Theme.headerFlame)
                        Text("\(shown.doneCount)/\(shown.plannedCount)").monospacedDigit()
                    }
                    .foregroundStyle(shown.doneCount >= shown.plannedCount ? Theme.accent : Theme.muted)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(shown.doneCount) séance\(shown.doneCount > 1 ? "s" : "") sur \(shown.plannedCount)")
                }
                if let goal {
                    Text("J-\(goal)").foregroundStyle(Theme.accent)
                        .accessibilityLabel("Ton objectif dans \(goal) jour\(goal > 1 ? "s" : "")")
                }
                Button { showSettings = true } label: { BarIcon(systemName: "slider.horizontal.3") }
                    .accessibilityLabel("Réglages")
                    .accessibilityIdentifier("reglages")
            }
            .fixedSize()
        }
        .font(.number)
        .minimumScaleFactor(0.8)
    }

    private func arrow(_ symbol: String, _ label: String, to index: Int) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy) { week = index }
            guard let plan = store.plan else { return }
            let next = overview(plan, index)
            selectedDay = index == 0 ? nil : (next.days.first { !$0.sessions.isEmpty } ?? next.days.first)?.date
            AccessibilityNotification.Announcement(WeekText.pageAnnouncement(next, index: index)).post()
        } label: {
            Image(systemName: symbol).font(Theme.iconFont).foregroundStyle(Theme.text)
                .frame(width: Theme.minTap, height: Theme.minTap).contentShape(Rectangle())
        }
        .buttonStyle(.coachPressable)
        .accessibilityLabel(label)
    }

    // MARK: Le coach parle

    @ViewBuilder private var speech: some View {
        if let line = speechLine {
            CoachSpeech(line: line)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// Une seule phrase à la fois : la conversation en cours, une nouvelle, la nuit, un changement, puis le repos.
    private var speechLine: CoachSpeech.Line? {
        guard let plan = store.plan else { return nil }
        if desk.isTalkingHere, let last = store.thread.messages.last {
            let replies = desk.repliesHere.map { r in CoachSpeech.Reply(r.label) { Task { await desk.replyHere(r, store) } } }
            return .init(text: last.fromCoach ? last.text : nil,
                         replies: replies.isEmpty && !desk.isTyping ? [.init("Ok") { withAnimation { desk.stopTalkingHere(store) } }] : replies)
        }
        if let news = store.news.first {
            // Une question se relit avec le jour d'aujourd'hui : « hier » ne vieillit pas.
            if let step = news.step, step == store.thread.pending {
                return .init(text: store.chat(now: now).turn(step).text,
                             replies: desk.replies(store).map { r in CoachSpeech.Reply(r.label) { Task { await desk.replyHere(r, store) } } })
            }
            return .init(text: news.text, replies: [.init("Ok") { withAnimation { store.editThread { $0.markRead(news) } } }])
        }
        guard selectedDay.map({ Calendar.current.isDate($0, inSameDayAs: now) }) ?? (week == 0) else { return nil }
        let today = overview(plan, 0)
        switch today.today {
        case .toDo(let session):
            let later = CoachSpeech.Reply("Pas aujourd'hui") { desk.ask(.postpone(session.id), saying: "Pas aujourd'hui", store) }
            if let tile = store.recoveryTile(for: session.effective) {
                return .init(text: "\(tile.title). \(tile.detail).", replies: [.init(tile.actionLabel) {
                    Task { if tile.applied { await store.keepPlannedToday() } else { await store.adaptTodayToRecovery(session.id) } }
                }, later])
            }
            guard let note = session.coachNote else { return nil }
            let explains = CoachWhy.explain(note: note) != nil
            return .init(text: CoachWhy.short(note, note: note) + ".",
                         replies: (explains ? [.init("Pourquoi ?") { why = WhyTarget(id: session.id) }] : []) + [later])
        case .rest(let next) where !today.planEnded:
            let cal = Calendar.current
            let yesterday = cal.date(byAdding: .day, value: -1, to: now).flatMap { d in
                plan.sessions.last { $0.date == Day.key(d) && store.isDone($0.id) }?.sport
            }
            let tomorrow = next.flatMap { s in
                cal.date(byAdding: .day, value: 1, to: now).map { Day.key($0) } == s.date ? s.sport : nil
            }
            return .init(text: CoachNews.restDay(yesterday: yesterday, tomorrow: tomorrow), replies: [
                .init("Pourquoi ?") { desk.explain(CoachNews.whyRest, store) },
                .init("Je veux bouger") { generateFor = GenerateTarget(date: now) }
            ])
        default: return nil
        }
    }
}

/// Aucun plan : le premier pas, avec le coach.
struct NoPlanView: View {
    let create: () -> Void
    let restore: () -> Void
    let settings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            HStack {
                Spacer()
                Button(action: settings) { BarIcon(systemName: "slider.horizontal.3") }.accessibilityLabel("Réglages")
            }
            Spacer(minLength: 0)
            CoachMark(size: Theme.breathCircle / 1.5)
            Text("Salut. On fait ton plan ?").font(.screenTitle).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("Dis-moi ton objectif, tes sports et tes jours. Je m'occupe du reste, et tout reste sur ton iPhone.")
                .font(.text).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            VStack(spacing: Space.m) {
                Button("Créer mon plan", action: create).buttonStyle(.coachPrimary())
                Button("J'ai déjà une sauvegarde", action: restore).buttonStyle(.coachQuiet())
                    .accessibilityIdentifier("deja-une-sauvegarde")
            }
        }
        .padding(.horizontal, Theme.screenMargin)
        .padding(.bottom, Theme.blockSpacing)
        .containerRelativeFrame(.vertical, alignment: .top)
    }
}
