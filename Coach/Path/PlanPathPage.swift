// PlanPathPage.swift — l'onglet Plan (#287) : « Ce qui t'attend ». Le chemin des semaines, l'objectif, et « Modifier ».

import SwiftUI

struct PlanPathPage: View {
    @Environment(PlanStore.self) private var store
    @Environment(CoachDesk.self) private var desk
    @Environment(\.tabReselect) private var reselect
    @Environment(\.tabVisible) private var tabVisible
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var path = NavigationPath()
    @State private var now = Date.now
    @State private var planner: PlanChangePlanner?
    @State private var plannerRead = false
    @State private var wantsNewPlan = false
    @State private var asksChange = false
    @State private var talks = false
    @State private var talksAbout: PlanRace?
    @State private var showWizard = false
    @State private var showRestore = false
    @State private var goalFor: PlanGoal?
    @State private var forecast: RaceForecast?
    @State private var editsGoal = false
    @State private var showNotes = false
    @State private var drawn = false
    @Namespace private var zoom

    /// Une semaine ouverte depuis le chemin.
    struct WeekRoute: Hashable { let start: Date }
    private static let current = "semaine-en-cours"
    private struct ForecastKey: Equatable { let plan: String?; let tests: [RunTestResult]; let now: Date }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    if let plan = store.plan {
                        content(plan)
                    } else {
                        NoPlanView(create: { showWizard = true }, restore: { showRestore = true }, settings: { path.append(SettingsRoute()) })
                    }
                }
                .onChange(of: reselect) { path = NavigationPath(); withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(Self.current, anchor: .center) } }
            }
            .tabBarSpace()
            .environment(\.zoom, zoom)
            .background(Theme.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationTitle("Plan")
            .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(Theme.bg) }
            .navigationDestination(for: WeekRoute.self) { WeekPage(start: $0.start, light: planner?.lightWeeks ?? []).fullPage()
                .environment(\.zoom, zoom).zoomed(from: $0.start, in: zoom) }
            .navigationDestination(for: PlannedSession.self) {
                SessionDetailView(session: $0).fullPage().zoomed(from: $0.id, in: zoom)
            }
            .navigationDestination(for: HealthActivity.self) { ActivityDetailView(activity: $0).fullPage() }
            .navigationDestination(for: SettingsRoute.self) { _ in SettingsView(close: { path = NavigationPath() }) }
        }
        .onChange(of: tabVisible, initial: true) { _, visible in if visible { now = .now } }
        .task(id: store.plan?.key) {
            plannerRead = false
            planner = await store.planChangePlanner()
            await store.refreshRaceFocus()
            plannerRead = true
        }
        // Relu après un nouveau test, un objectif changé et à chaque retour sur l'onglet.
        .task(id: ForecastKey(plan: store.plan?.key, tests: store.runTests(), now: now)) {
            forecast = store.raceForecast(now: now)
        }
        .fullScreenCover(isPresented: $talks, onDismiss: {
            // Une page plein écran s'ouvre quand l'autre est vraiment fermée.
            talksAbout = nil
            if wantsNewPlan { wantsNewPlan = false; showWizard = true }
        }) { if let planner { PlanTalkView(planner: planner, raceId: talksAbout?.id, newPlan: { wantsNewPlan = true }) } }
        .fullScreenCover(isPresented: $showWizard) { PlanWizardView() }
        .sheet(isPresented: $showRestore) { BackupRestoreSheet() }
        .sheet(isPresented: $editsGoal) { if let planner { GoalSheet(planner: planner) } }
        .sheet(item: $goalFor) { goal in
            ReadingSheet(title: "Objectif") { GoalCard(goal: goal, embedded: true) }
        }
        .sheet(isPresented: $showNotes) {
            ReadingSheet(title: "Consignes") { FormattedNotes(text: store.plan?.notes ?? "") }
        }
    }

    private func content(_ plan: TrainingPlan) -> some View {
        let goals = (plan.goals ?? []).filter { ($0.daysLeft ?? 0) >= 0 }
        let steps = PlanPath.make(plan: plan, light: planner?.lightWeeks ?? [], goal: goals.compactMap(\.deadline).min(), focus: store.raceFocus,
                                  isDone: { store.isDone($0) }, now: now).steps
        return VStack(alignment: .leading, spacing: Space.l) {
            header
            card(steps)
            VStack(spacing: 0) {
                ForEach(goals) { goal in goalRow(goal) }
                if let focus = store.raceFocus { focusRow(focus) }
                ForEach(races(plan)) { race in raceRow(race) }
                if let notes = plan.notes, !notes.isEmpty {
                    row(lead: nil, title: "Consignes du coach") { showNotes = true }
                }
            }
            if let status = store.syncTrouble {
                Text(status).font(.detail).foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, Theme.screenMargin)
        .padding(.top, Space.xs)
        .padding(.bottom, Theme.coachBubble + Space.xl)
    }

    private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.m))
        return layout {
            Text("Ce qui t'attend").font(.screenTitle).foregroundStyle(Theme.text)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            Button { if planner == nil { asksChange = true } else { talks = true } } label: {
                Text("Modifier").font(.strong).foregroundStyle(Theme.text)
                    .padding(.horizontal, Space.l)
                    .frame(minHeight: Theme.minTap)
                    .overlay(Capsule().strokeBorder(Theme.accent, lineWidth: Theme.selectionStroke))
                    .contentShape(Capsule())
            }
            .buttonStyle(.coachPressable)
            .disabled(!plannerRead)
            // Plan importé : le coach ne connaît pas ses réglages, il change une séance ou en crée un nouveau.
            .confirmationDialog("Modifier le plan", isPresented: $asksChange) {
                Button("Changer une séance") { desk.ask(.pickSession, saying: "Modifier le plan", store) }
                Button("Créer un nouveau plan") { showWizard = true }
                Button("Annuler", role: .cancel) {}
            }
            .accessibilityLabel("Modifier le plan")
            .accessibilityIdentifier("modifier-le-plan")
        }
    }

    // MARK: Le chemin

    private func card(_ steps: [PlanPath.Step]) -> some View {
        let here = steps.first { $0.state == .current }
        let focused = steps.indices.filter { steps[$0].inFocus }
        let rows = CGFloat(PlanPath.rows(steps.count) - 1)
        return VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(here.map { "Semaine \($0.number)" } ?? (steps.first?.state == .coming ? "Ça commence bientôt" : "Plan bouclé"))
                    .font(.cardTitle)
                if let focus = store.raceFocus {
                    HStack(spacing: Space.s) {
                        Capsule().fill(Theme.onAccent).frame(width: Theme.pathLegend.width, height: Theme.pathLegend.height).accessibilityHidden(true)
                        Text(focusLegend(focus)).font(.strong)
                    }
                } else {
                    Text("Touche une semaine pour l'ouvrir").font(.strong)
                }
            }
            .foregroundStyle(Theme.onAccent)
            .fixedSize(horizontal: false, vertical: true)
            GeometryReader { geometry in
                PathShape(count: steps.count)
                    .trim(from: 0, to: drawn || reduceMotion ? 1 : 0)
                    .stroke(Theme.accentShade, style: StrokeStyle(lineWidth: Theme.pathStroke, lineCap: .round, lineJoin: .round))
                if let first = focused.first, let last = focused.last {
                    PathShape(count: steps.count, part: first...last)
                        .stroke(Theme.onAccent, style: StrokeStyle(lineWidth: Theme.pathStroke, lineCap: .round, lineJoin: .round))
                        .opacity(drawn || reduceMotion ? 1 : 0)
                }
                ForEach(Array(steps.enumerated()), id: \.element.id) { i, step in
                    NavigationLink(value: WeekRoute(start: step.start)) { PathDot(step: step) }
                        .buttonStyle(.coachPressable)
                        .accessibilityLabel(step.spoken)
                        .accessibilityHint("Ouvre la semaine")
                        .accessibilityIdentifier("semaine-\(step.number)")
                        .id(step.state == .current ? Self.current : "semaine-\(step.number)")
                        .position(PlanPath.point(i, count: steps.count, in: geometry.size))
                }
            }
            .frame(height: max(Theme.pathRow * rows, Theme.minTap))
            .padding(.horizontal, Theme.pathMargin)
            .padding(.vertical, Space.l)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: Theme.accent)
        .onAppear { withAnimation(.easeOut(duration: 1.2)) { drawn = true } }
    }

    // MARK: Objectifs

    /// Objectif du coach : sa page de choix ; objectif d'un plan importé : ses chiffres.
    private func goalRow(_ goal: PlanGoal) -> some View {
        row(lead: goal.daysLeft.map { "J-\($0)" }, title: goal.title, detail: "Ton objectif · " + RaceTalk.day(goal.date) + forecastLine(goal)) {
            if planner?.settings.objective.eventDate != nil { editsGoal = true } else { goalFor = goal }
        }
        .accessibilityIdentifier("objectif-du-plan")
    }

    /// Temps estimé le jour J (#168, C), sous la date de l'objectif du plan.
    private func forecastLine(_ goal: PlanGoal) -> String {
        guard let forecast, planner?.settings.objective.eventDate == goal.deadline else { return "" }
        return "\n" + (forecast.isFlatEquivalent ? "Estimé sur le plat : " : "Estimé : ") + forecast.timeLabel
            + (forecast.statusLabel.map { "\n\($0)" } ?? "")
    }

    // MARK: Bloc course (#293)

    private func focusLegend(_ focus: RaceFocus) -> String {
        let left = focus.weeksLeft(today: now)
        if focus.from > Day.key(now) { return "Bloc course dès lundi" }
        return left > 1 ? "Bloc course : encore \(left) semaines" : "Bloc course : dernière semaine"
    }

    private func focusRow(_ focus: RaceFocus) -> some View {
        row(lead: nil, symbol: .run, title: "Bloc course", detail: focus.lastDay.map { "Jusqu'au " + RaceTalk.short($0) }) {
            desk.ask(.currentFocus, saying: "Mon bloc course", store)
        }
        .accessibilityIdentifier("bloc-course")
    }

    private func races(_ plan: TrainingPlan) -> [PlanRace] {
        (plan.races ?? []).filter { ($0.daysUntil(from: now) ?? -1) >= 0 }.sorted { $0.date < $1.date }
    }

    /// Une course officielle : en blanc, l'objectif garde la mangue.
    private func raceRow(_ race: PlanRace) -> some View {
        row(lead: "J-\(race.daysUntil(from: now) ?? 0)", leadColor: Theme.text, title: race.title,
            detail: (race.isNextGoal ? "Prochain objectif · " : race.relaxed ? "Course tranquille · " : "Course officielle · ") + RaceTalk.day(race.date)) {
            guard planner != nil, race.daysUntil(from: now) != 0 else { return }
            talksAbout = race
            talks = true
        }
        .accessibilityIdentifier("course-officielle")
    }

    private func row(lead: String?, leadColor: Color = Theme.accent, symbol: Sport? = nil, title: String, detail: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                // Mêmes colonnes d'une ligne à l'autre.
                if let lead { Text(lead).font(.number).monospacedDigit().foregroundStyle(leadColor).frame(minWidth: Theme.countdownWidth, alignment: .leading) }
                if let symbol {
                    SportSymbol(symbol, size: Theme.pathFlame).foregroundStyle(Theme.text)
                        .frame(minWidth: Theme.countdownWidth, alignment: .leading).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: Space.hairline) {
                    Text(title).font(.strong).foregroundStyle(Theme.text)
                    if let detail { Text(detail).font(.detail).foregroundStyle(Theme.muted) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                RowChevron()
            }
            .padding(.vertical, Space.s)
            .frame(minHeight: Theme.rowHeight)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Une étape : flamme (semaine parfaite), numéro (plus petit pour une semaine allégée), ou l'objectif.
private struct PathDot: View {
    let step: PlanPath.Step
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var size: CGFloat {
        step.isGoal || step.state == .current ? Theme.pathBigDot : (step.isLight && step.state == .coming ? Theme.pathSmallDot : Theme.pathDot)
    }

    var body: some View {
        let past = step.state == .past, white = step.state == .current || step.isGoal
        ZStack {
            Circle().fill(past ? Theme.onAccent : (white ? Theme.text : Theme.accent))
            Circle().strokeBorder(Theme.onAccent, lineWidth: Theme.pathDotStroke)
            if step.isGoal, !step.isPerfect {
                Image(systemName: "flag.fill").font(Theme.smallIconFont).foregroundStyle(past ? Theme.text : Theme.onAccent)
            } else {
                Text("\(step.number)").font(size == Theme.pathSmallDot ? Theme.pathSmallDotFont : Theme.pathDotFont).foregroundStyle(past ? Theme.text : Theme.onAccent)
            }
        }
        .frame(width: size, height: size)
        .zoomSource(step.start, radius: size / 2)
        .overlay(alignment: .topTrailing) {
            // Le numéro reste toujours lisible : la flamme se pose sur le bord.
            if step.isPerfect {
                Flame(height: Theme.dotBadge).foregroundStyle(Theme.onAccent)
                    .offset(x: Theme.dotBadge / 2, y: -Theme.dotBadge / 2)
            } else if step.hasRace, !step.isGoal {
                Image(systemName: "flag.fill").font(Theme.badgeFont).foregroundStyle(Theme.onAccent)
                    .offset(x: Theme.dotBadge / 2, y: -Theme.dotBadge / 2)
            }
        }
        .scaleEffect(pulse ? 1.08 : 1)
        .frame(width: Theme.minTap, height: Theme.minTap)
        .contentShape(Circle())
        .onAppear {
            guard step.state == .current, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever()) { pulse = true }
        }
    }
}

/// Texte à lire dans une feuille : un titre, « Fermer ».
struct ReadingSheet<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView { content().frame(maxWidth: .infinity, alignment: .leading).padding(Theme.screenMargin) }
                .background(Theme.card.ignoresSafeArea())
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } } }
        }
    }
}

extension PlanChangePlanner {
    /// Lundis des semaines allégées et de l'affûtage.
    var lightWeeks: Set<String> { Set(calendarWeeks.filter { $0.isDeload || $0.tapers }.map { PlanCalendar.string($0.monday) }) }
}
