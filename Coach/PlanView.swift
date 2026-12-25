// PlanView.swift — le plan (objectifs, semaines, séances) + import d'une nouvelle version

import SwiftUI
import UniformTypeIdentifiers
import Combine

struct PlanView: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.tabVisible) private var tabVisible
    /// « Séance libre » (jour de repos) : ouvre l'onglet Libre.
    var openTimers: () -> Void = {}
    @State private var showImporter = false
    @State private var importError: String?
    @State private var busy = false
    /// Assistant de création d'un plan par le coach local (#45).
    @State private var showWizard = false
    @State private var showRestore = false
    @State private var confirmReset = false
    @State private var exporting = false
    @State private var exportFile: SharedFile?
    /// Appui long › « Marquer comme non faite » : séance à confirmer (#13).
    @State private var notDone: PlannedSession?
    /// « Aujourd'hui » de l'accueil : mis à jour au retour dans l'app et au changement de jour.
    @State private var now = Date.now
    /// Jour touché dans la semaine (#54) ; nil = aujourd'hui.
    @State private var selectedDay: Date?
    /// Semaine affichée dans le carrousel (#164) : 0 = cette semaine, puis les suivantes.
    @State private var page: Int? = 0
    /// Jour pour lequel on génère une séance (#159).
    @State private var generateFor: GenerateTarget?
    /// Mini-séance d'un jour de repos (#205) : ouverte d'ici, elle reste à l'écran même si la carte change (minuit).
    @State private var mini: MiniTarget?
    /// « Pas dispo un jour » (#232) : jour choisi au départ.
    @State private var dayOffFor: DayOffTarget?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// Ré-appui sur l'onglet Plan (#64) : retour à l'accueil, puis en haut de la page.
    @Environment(\.tabReselect) private var reselect
    @State private var path = NavigationPath()
    /// Réglages du plan créé par le coach (#46) : nil pour un plan importé.
    @State private var changePlanner: PlanChangePlanner?
    /// Ressenti noté sur la carte du jour : défiler jusqu'au mot du coach (#154).
    @State private var debriefToken = 0

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 0).id(Self.topAnchor)
                        if let plan = store.plan {
                            content(plan)
                        } else {
                            emptyState
                        }
                    }
                }
                // Actualiser en tirant vers le bas (#153).
                .refreshable { await store.refreshActivities(now: .now) }
                .onChange(of: debriefToken) {
                    Task {
                        try? await Task.sleep(for: .milliseconds(300))   // le mot du coach vient d'apparaître
                        withAnimation(reduceMotion ? nil : .default) {
                            proxy.scrollTo(TodayCard.debriefAnchor, anchor: .center)
                        }
                    }
                }
                .onChange(of: reselect) {
                    if path.isEmpty {
                        withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(Self.topAnchor, anchor: .top) }
                    } else {
                        path = NavigationPath()
                    }
                }
            }
            .tabBarSpace()
            .background(Theme.bg.ignoresSafeArea())
            .navigationDestination(for: PlannedSession.self) { SessionDetailView(session: $0).tabBarSpace() }
            .navigationDestination(for: HealthActivity.self) { ActivityDetailView(activity: $0).tabBarSpace() }
            .navigationDestination(for: ProgressRoute.self) { _ in ProgressPage().tabBarSpace() }
            // Au retour dans l'app ou sur l'onglet (#69 : l'onglet reste en mémoire, caché), puis encore
            // 15 s, 45 s et 2 min après : l'entraînement de la montre arrive dans Santé avec du retard,
            // la séance doit passer « faite » sans rien faire (#153).
            .task(id: [now.timeIntervalSince1970, tabVisible ? 1 : 0]) {
                guard tabVisible else { return }
                let start = ContinuousClock.now
                await store.refreshActivities(now: now)
                for deadline in Self.healthRereads(from: start) {
                    try? await Task.sleep(until: deadline, clock: .continuous)
                    if Task.isCancelled { return }
                    await store.refreshActivities(now: .now)
                }
            }
            .task(id: store.plan?.key) { changePlanner = await store.planChangePlanner() }
            // Nouveau jour ou autre semaine : la carte revient à aujourd'hui.
            .onChange(of: Calendar.current.startOfDay(for: now)) { selectedDay = nil; page = 0 }
            .sheet(item: $generateFor) { GenerateSessionSheet(date: $0.date) }
            .sheet(item: $dayOffFor) { DayOffSheet(day: $0.date) }
            .sheet(item: $mini) { target in
                switch target {
                case .start(let proposal): RestDayMiniSheet(proposal: proposal)
                case .rate(let date): MiniFeelingSheet(date: date)
                }
            }
            // Séance test (#168, lot 3) : le résultat s'ouvre seul quand le temps est lu.
            .sheet(item: Binding(get: { store.newRunTestResult }, set: { store.newRunTestResult = $0 })) {
                RunTestResultSheet(result: $0)
            }
            .toolbar(.hidden, for: .navigationBar)
            // Titre invisible ici : c'est le libellé du retour (« ‹ Plan ») sur les écrans ouverts depuis l'accueil.
            .navigationTitle("Plan")
            // Barre masquée : un fond sous l'heure, pour que la liste ne défile pas sous le texte.
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: 0).background(Theme.bg)
            }
            .onChange(of: scenePhase) { _, phase in if phase == .active { now = .now } }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
                now = .now
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json, .plainText]) { result in
                switch result {
                case .success(let url): importFile(url)
                case .failure(let error): importError = error.localizedDescription
                }
            }
            .fullScreenCover(isPresented: $showWizard) { PlanWizardView() }
            // Posée ici, pas sur l'écran vide : il disparaît dès que le plan revient, la feuille avec (#238).
            .sheet(isPresented: $showRestore) { BackupRestoreSheet() }
            .shareFileSheet($exportFile)
            .confirmationDialog("Marquer comme non faite ?",
                                isPresented: Binding(get: { notDone != nil }, set: { if !$0 { notDone = nil } }),
                                titleVisibility: .visible, presenting: notDone) { session in
                Button("Marquer comme non faite", role: .destructive) { store.markNotDone(session.id) }
                Button("Annuler", role: .cancel) {}
            } message: { _ in
                Text(SessionDetailView.notDoneMessage)
            }
            .alert("Import impossible",
                   isPresented: Binding(get: { importError != nil },
                                        set: { if !$0 { importError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importError ?? "")
            }
            .overlay {
                if exporting {
                    ProgressView("Préparation du fichier…")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.smallButtonRadius))
                } else if busy {
                    ProgressView("Envoi vers la montre…")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.m))
                }
            }
        }
    }

    // MARK: Contenu

    /// Semaines du carrousel (#164) : cette semaine et les 2 suivantes, sans dépasser la fin du plan.
    static let pageCount = 3

    private func pages(_ plan: TrainingPlan, links: HealthLinks) -> [WeekOverview] {
        let cal = PlanWeeks.calendar()
        let last = plan.sessions.compactMap(\.dayStart).max().map { PlanWeeks.start(of: $0, calendar: cal) }
        return (0..<Self.pageCount).compactMap { offset -> WeekOverview? in
            guard let day = cal.date(byAdding: .weekOfYear, value: offset, to: now) else { return nil }
            if offset > 0, let last, PlanWeeks.start(of: day, calendar: cal) > last { return nil }
            if offset > 0, last == nil { return nil }
            return WeekOverview.make(plan: plan, isDone: { store.isDone($0) }, now: now,
                                     weekOf: offset == 0 ? nil : day)
                .decorated(with: links, now: now)
                .marked(daysOff: store.activityChoices.daysOff)
        }
    }

    private func content(_ plan: TrainingPlan) -> some View {
        let links = store.healthLinks
        let pages = pages(plan, links: links)
        let current = min(page ?? 0, pages.count - 1)
        let week = pages[0]
        let shown = pages[current]
        return VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            carousel(pages)

            if current > 0 {
                // Semaine à venir : la carte du jour choisi (premier jour avec une séance au départ).
                if let day = shown.days.first(where: { Calendar.current.isDate($0.date, inSameDayAs: selectedDay ?? shown.start) }) {
                    SelectedDayCard(day: day, generate: { generateFor = GenerateTarget(date: day.date) },
                                    chooseDayOff: { dayOffFor = DayOffTarget(date: day.date) })
                        .id(day.date)
                        .transition(.opacity)
                }
            } else if let selectedDay, let day = week.days.first(where: { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }) {
                if let done = day.doneCard {
                    // Jour fait : la même carte que ce jour-là (#125).
                    TodayCard(today: .done(done), openTimers: openTimers, date: day.date,
                              onRated: { debriefToken += 1 })
                        .id(day.date)
                        .transition(.opacity)
                } else {
                    SelectedDayCard(day: day, generate: { generateFor = GenerateTarget(date: day.date) },
                                    chooseDayOff: { dayOffFor = DayOffTarget(date: day.date) })
                        .transition(.opacity)
                }
            } else if let day = week.days.first(where: \.isToday), day.dayOff != nil, day.status != .done {
                // Aujourd'hui « pas dispo » : la carte le dit, et permet de revenir au plan.
                SelectedDayCard(day: day, chooseDayOff: { dayOffFor = DayOffTarget(date: day.date) })
                    .transition(.opacity)
            } else {
                TodayCard(today: week.today, planEnded: week.planEnded,
                          openTimers: openTimers, newPlan: { showWizard = true },
                          generate: { generateFor = GenerateTarget(date: now) },
                          openMini: { mini = $0 },
                          onRated: { debriefToken += 1 })
                    .transition(.opacity)
            }

            // Autres séances du jour (#236), sous la carte : même ligne qu'une activité, coche et icône en couleur.
            // (La carte d'un autre jour, `SelectedDayCard`, les montre déjà.)
            let cardDay = current > 0 ? nil
                : selectedDay.map { d in week.days.first { Calendar.current.isDate($0.date, inSameDayAs: d) && $0.doneCard != nil } }
                    ?? week.days.first(where: \.isToday)
            if let mains = cardDay?.moreMains, !mains.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(mains.enumerated()), id: \.element.activity.id) { i, item in
                        NavigationLink(value: item.activity) {
                            ExtraActivityLine(activity: item.activity, showsSeparator: i < mains.count - 1,
                                              mainTint: Theme.color(for: item.type))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            PainAdviceCard()

            OffDaysBanner()

            if let status = store.status {
                Text(status)
                    .font(.detail)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if current == 0, !week.upcoming.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(text: "À venir")
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, Space.xs)
                    ForEach(Array(week.upcoming.enumerated()), id: \.element.id) { i, session in
                        NavigationLink(value: session) {
                            PlanLine(session: session.effective, trailing: session.upcomingLabel(),
                                     showsSeparator: i < week.upcoming.count - 1)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { sessionMenu(session) }
                        .accessibilityIdentifier("seance-\(session.id)")
                    }
                }
            }

            // Séances Santé hors plan (#54), en gris.
            if current == 0, !week.extras.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(text: "En plus cette semaine")
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, Space.xs)
                    ForEach(Array(week.extras.enumerated()), id: \.element.id) { i, activity in
                        NavigationLink(value: activity) {
                            ExtraActivityLine(activity: activity, showsSeparator: i < week.extras.count - 1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Progrès (#220) : série de semaines, jalons et records, sur leur page.
            if current == 0 { ProgressLine() }

            // Semaines passées, repliées (relecture du lot #164) : marquer non faite ou reprogrammer une séance
            // d'une semaine finie reste possible. Les semaines suivantes, elles, se voient en glissant.
            let earlier = weeks(plan).filter { $0.start < week.start }.reversed()
            if current == 0, !earlier.isEmpty {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(earlier), id: \.start) { weekSection($0) }
                    }
                } label: {
                    Eyebrow(text: "Semaines passées")
                        .accessibilityAddTraits(.isHeader)
                }
                .disclosureGroupStyle(RowDisclosureStyle())
            }

            // Objectifs et consignes, repliés
            if let goals = plan.goals, !goals.isEmpty {
                CollapsibleCard(
                    title: goals.count > 1 ? "Objectifs" : "Objectif",
                    plain: true,
                    expandable: goals.contains(where: \.hasDetails)
                ) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        ForEach(goals) { goal in
                            HStack {
                                Text(goal.title)
                                    .font(.text)
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(2)
                                Spacer()
                                if let days = goal.daysLeft {
                                    Text(days >= 0 ? "J-\(days)" : "Échu")
                                        .font(.detail)
                                        .foregroundStyle(Theme.muted)
                                }
                            }
                        }
                    }
                } content: {
                    VStack(alignment: .leading, spacing: Space.l) {
                        ForEach(Array(goals.enumerated()), id: \.element.id) { i, goal in
                            if i > 0 {
                                Rectangle().fill(Theme.separator).frame(height: 1)
                            }
                            GoalCard(goal: goal, embedded: true)
                        }
                    }
                }
            }

            if let notes = plan.notes, !notes.isEmpty {
                CollapsibleCard(title: "Consignes du coach", plain: true) {
                    Text(notes.firstSentence)
                        .font(.detail)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(2)
                } content: {
                    FormattedNotes(text: notes)
                }
            }

            // Modifier le plan (#46, maquette validée le 12/12/2026) : une seule ligne vers la page des réglages.
            if let changePlanner {
                NavigationLink {
                    PlanEditView(planner: changePlanner).tabBarSpace()
                } label: {
                    PlanLine(title: "Modifier le plan", trailing: "", showsSeparator: false,
                             subtitle: changePlanner.objectiveSummary())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
                .accessibilityIdentifier("modifier-le-plan")
            }

        }
        .padding(.horizontal, Theme.screenMargin)
        .padding(.top, Space.s)
        .padding(.bottom, Space.xl)
    }

    private static let topAnchor = "haut-de-page"

    /// Relectures de Santé après le retour dans l'app (#153) : 15 s, 45 s et 2 min après le départ,
    /// sans que la durée des lectures précédentes ne s'ajoute.
    static func healthRereads(from start: ContinuousClock.Instant) -> [ContinuousClock.Instant] {
        [15, 45, 120].map { start + .seconds($0) }
    }

    // MARK: Carrousel des semaines (#164)

    /// En-tête, héros et pastilles de chaque semaine, à faire glisser. Une page par semaine.
    @ViewBuilder private func carousel(_ pages: [WeekOverview]) -> some View {
        let current = min(page ?? 0, pages.count - 1)
        VStack(spacing: Space.m) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(pages.indices, id: \.self) { i in
                        weekPage(pages[i], index: i)
                            .padding(.horizontal, Theme.screenMargin)
                            .containerRelativeFrame(.horizontal)
                            // VoiceOver ne lit que la semaine affichée (pas les pastilles hors écran) ;
                            // on change de semaine avec les actions « Semaine suivante / précédente ».
                            .accessibilityHidden(i != current)
                            .id(i)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
            .scrollDisabled(pages.count < 2)
            .padding(.horizontal, -Theme.screenMargin)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Semaine suivante") { go(to: current + 1, pages) }
            .accessibilityAction(named: "Semaine précédente") { go(to: current - 1, pages) }

            if pages.count > 1 {
                PageDots(count: pages.count, current: current)
            }
        }
        .onChange(of: page) { _, new in
            let i = min(new ?? 0, pages.count - 1)
            // Autre semaine : la carte montre son premier jour avec une séance (aujourd'hui pour cette semaine).
            selectedDay = i == 0 ? nil : (pages[i].days.first { !$0.sessions.isEmpty } ?? pages[i].days.first)?.date
            AccessibilityNotification.Announcement(Self.pageAnnouncement(pages[i], index: i)).post()
        }
    }

    private func go(to index: Int, _ pages: [WeekOverview]) {
        guard pages.indices.contains(index) else { return }
        withAnimation(reduceMotion ? nil : .default) { page = index }
    }

    /// « Semaine 3 sur 22, 4 séances prévues »
    static func pageAnnouncement(_ week: WeekOverview, index: Int) -> String {
        let title = index == 0 ? "Cette semaine" : pageTitle(week)
        let n = week.plannedCount
        let count = index == 0 ? "\(week.doneCount) sur \(n) séances faites"
            : "\(n) séance\(n > 1 ? "s" : "") prévue\(n > 1 ? "s" : "")"
        return "\(title), \(count)"
    }

    private func weekPage(_ week: WeekOverview, index: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            header(week, index: index)

            if week.plannedCount > 0 {
                WeekHero(done: week.doneCount, planned: week.plannedCount, upcoming: index > 0)
            }

            WeekDots(days: week.days, selected: Binding(
                get: { selectedDay ?? (index == 0 ? now : week.start) },
                set: { selectedDay = index == 0 && Calendar.current.isDate($0, inSameDayAs: now) ? nil : $0 })) { sessionMenu($0) }
                // Place pour la petite pastille du sport, que le carrousel couperait (#221).
                .padding(.bottom, Space.xs)
        }
    }

    /// Cette semaine : « Semaine 3 sur 20 · 17–23 nov. », « Cette semaine » et le bouton •••.
    /// Semaine à venir (#164, maquette validée) : « Semaine prochaine · 24–30 nov. », « Semaine 4 sur 20 » et
    /// « Aujourd'hui » en texte, pour revenir.
    private func header(_ week: WeekOverview, index: Int) -> some View {
        HStack(alignment: .bottom, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(index == 0 ? Self.weekLine(week) : Self.upcomingLine(week, index: index))
                    .font(.detail)
                    .foregroundStyle(Theme.muted)
                Text(index == 0 ? "Cette semaine" : Self.pageTitle(week))
                    .font(.screenTitle)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            if index == 0 {
                planMenu
            } else {
                Button {
                    withAnimation(reduceMotion ? nil : .default) { page = 0 }
                } label: {
                    Text("Aujourd'hui").font(.text).foregroundStyle(Theme.text)
                        .frame(minHeight: Theme.minTap)
                }
                .accessibilityHint("Revient à cette semaine")
            }
        }
    }

    /// « Semaine 4 sur 20 », ou « Semaine du 24 nov. » hors du plan.
    static func pageTitle(_ week: WeekOverview) -> String {
        guard let number = week.weekNumber else {
            return "Semaine du \(week.start.formatted(.dateTime.day().month(.abbreviated)))"
        }
        return "Semaine \(number) sur \(week.totalWeeks)"
    }

    /// « Semaine prochaine · 24–30 nov. », « Dans 2 semaines · 1er–7 déc. »
    static func upcomingLine(_ week: WeekOverview, index: Int, calendar: Calendar = .current) -> String {
        let when = index == 1 ? "Semaine prochaine" : "Dans \(index) semaines"
        return "\(when) · \(dateRange(week, calendar: calendar))"
    }

    /// « Semaine 3 sur 20 · 17–23 nov. » ; « 29 déc.–4 janv. » quand le mois change.
    static func weekLine(_ week: WeekOverview, calendar: Calendar = .current) -> String {
        let range = dateRange(week, calendar: calendar)
        guard let number = week.weekNumber else { return range }
        return "Semaine \(number) sur \(week.totalWeeks) · \(range)"
    }

    /// « 17–23 nov. » ; « 29 déc.–4 janv. » quand le mois change. Insécable : en très grand texte, la plage
    /// passe entière à la ligne.
    static func dateRange(_ week: WeekOverview, calendar: Calendar = .current) -> String {
        let sameMonth = calendar.isDate(week.start, equalTo: week.end, toGranularity: .month)
        let first = sameMonth ? week.start.formatted(.dateTime.day())
                              : week.start.formatted(.dateTime.day().month(.abbreviated))
        return (first + "\u{2060}–\u{2060}" + week.end.formatted(.dateTime.day().month(.abbreviated)))
            .replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// Actions du plan, dans un menu ••• (cible de 44 pt).
    private var planMenu: some View {
        Menu {
            Button("Créer un nouveau plan", systemImage: "sparkles") { showWizard = true }
            if let plan = store.plan {
                Button("Pas dispo un jour", systemImage: "calendar.badge.minus") {
                    dayOffFor = DayOffTarget(date: selectedDay ?? now)
                }
                Divider()
                Button("Exporter le plan", systemImage: "square.and.arrow.up") { export(plan) }
                Divider()
                DestructiveButton("Réinitialiser le plan", systemImage: "trash") {
                    confirmReset = true
                }
            }
        } label: {
            // Sans bulle, comme les boutons du haut des autres écrans (#64).
            BarIcon(systemName: "ellipsis")
        }
        .accessibilityLabel("Actions du plan")
        .disabled(busy || exporting)
        // Bulle attachée au bouton ••• qui la déclenche, pas à tout l'écran (#33).
        .resetPlanConfirmation(isPresented: $confirmReset, store: store)
    }

    /// Appui long sur une séance : marquer non faite, reprogrammer (#13).
    @ViewBuilder private func sessionMenu(_ session: PlannedSession) -> some View {
        if store.canRemoveGenerated(session.id) {
            // Séance ajoutée avec « Générer » (#159) : on peut la retirer.
            DestructiveButton("Retirer du plan", systemImage: "minus.circle") {
                perform { await store.removeGenerated(session.id) }
            }
        }
        if store.isDone(session.id) {
            DestructiveButton("Marquer comme non faite", systemImage: "arrow.uturn.backward") {
                notDone = session
            }
        }
        if store.isMissed(session) {
            Button("Reprogrammer aujourd'hui", systemImage: "calendar") {
                perform { await store.move(session.id, to: Day.key(.now)) }
            }
            Button("Reprogrammer demain", systemImage: "calendar.badge.plus") {
                let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
                perform { await store.move(session.id, to: Day.key(tomorrow)) }
            }
        }
    }

    // MARK: Semaines passées

    private struct Week {
        let start: Date
        let title: String
        let sessions: [PlannedSession]
    }

    private func weeks(_ plan: TrainingPlan) -> [Week] {
        let cal = PlanWeeks.calendar()
        let sorted = plan.sessions.sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
        let groups = Dictionary(grouping: sorted) { s in
            PlanWeeks.start(of: s.startDate ?? .distantPast, calendar: cal)
        }
        return groups.keys.sorted().map { start in
            Week(start: start,
                 title: "Semaine du \(start.formatted(.dateTime.day().month(.wide)))",
                 sessions: groups[start] ?? [])
        }
    }

    @ViewBuilder private func weekSection(_ week: Week) -> some View {
        Text(week.title)
            .font(.detail)
            .foregroundStyle(Theme.muted)
            .padding(.top, Space.l)
            .padding(.bottom, Space.xs)
        ForEach(week.sessions) { session in
            NavigationLink(value: session) {
                SessionRow(session: session, done: store.isDone(session.id))
            }
            .buttonStyle(.plain)
            .contextMenu { sessionMenu(session) }
            .accessibilityIdentifier("seance-\(session.id)")
        }
    }

    /// Aucun plan (#45, maquette validée) : titre « Plan », message au centre, « Créer mon plan » (coach local)
    /// en bas, à portée de pouce. « Importer un plan » masqué pour le moment (ici et dans le menu •••).
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Plan")
                .font(.screenTitle)
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.blockSpacing)
            VStack(spacing: Space.m) {
                Image(systemName: "flag.fill")
                    .font(Theme.iconFont)
                    .foregroundStyle(Theme.accent)
                    .frame(width: Theme.dayDot + 32, height: Theme.dayDot + 32)
                    .background(Theme.card2, in: Circle())
                    .accessibilityHidden(true)
                Text("Aucun plan pour l'instant")
                    .font(.number)
                    .foregroundStyle(Theme.text)
                    .padding(.top, Space.s)
                Text("Le coach crée ton plan sur ton iPhone, à partir de ton objectif, de tes disciplines et de tes disponibilités.")
                    .font(.detail)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            Spacer(minLength: Theme.blockSpacing)
            VStack(spacing: Space.m) {
                Button { showWizard = true } label: {
                    Text("Créer mon plan")
                }
                .buttonStyle(.coachPrimary())
                // Sauvegarde complète (#238) : tout retrouver avant de créer un plan.
                Button("J'ai déjà une sauvegarde") { showRestore = true }
                    .buttonStyle(.coachQuiet())
                    .accessibilityIdentifier("deja-une-sauvegarde")
            }
        }
        .padding(.horizontal, Theme.screenMargin)
        .padding(.top, Space.s)
        .padding(.bottom, Theme.blockSpacing)
        .containerRelativeFrame(.vertical, alignment: .top)
    }

    // MARK: Import

    private func importFile(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            performThrowing { try await store.importPlan(data: data) }
        } catch {
            importError = error.localizedDescription
        }
    }

    /// Exporte le plan : fichier préparé en arrière-plan, indicateur pendant ce temps (#34).
    private func export(_ plan: TrainingPlan) {
        exporting = true
        Task {
            do {
                exportFile = try await PlanExport.file(for: plan)
            } catch {
                importError = "Export impossible : \(error.localizedDescription)"
            }
            exporting = false
        }
    }

    /// Plan refusé : le message d'erreur.
    private func showImportError(_ error: Error) {
        importError = error.localizedDescription
    }

    private func perform(_ operation: @escaping () async -> Void) {
        busy = true
        Task {
            await operation()
            busy = false
        }
    }

    private func performThrowing(_ operation: @escaping () async throws -> Void) {
        busy = true
        Task {
            do { try await operation() } catch { showImportError(error) }
            busy = false
        }
    }
}

// MARK: - Cartes

struct SessionRow: View {
    let session: PlannedSession
    let done: Bool
    /// Autre sport choisi comme séance du jour (#54).
    var replacedBy: String? = nil

    /// Passée et pas faite.
    private var missed: Bool {
        !done && (session.dayStart ?? .distantFuture) < Calendar.current.startOfDay(for: .now)
    }

    private var subtitle: String {
        var parts = [session.typeLabel, session.dateLabel]
        if let replacedBy { parts.append("remplacée par : \(replacedBy.localizedLowercase)") }
        else if done { parts.append("faite") }
        if missed { parts.append("pas faite") }
        if session.withoutEquipment { parts.append("sans matériel") }
        if session.changeLabel != nil { parts.append("modifiée") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: Theme.icon(for: session.type))
                .font(Theme.smallIconFont)
                .foregroundStyle(Theme.color(for: session.type))
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(session.title)
                    .font(.text)
                    .foregroundStyle(Theme.text)
                    .lineLimit(3)
                Text(subtitle)
                    .font(.coach(.footnote))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(2)
            }
            Spacer(minLength: Space.xs)
            if done || missed {
                Image(systemName: done ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .font(Theme.iconFont)
                    .foregroundStyle(done ? Theme.accent : Theme.warm)
                    .accessibilityHidden(true)
            } else {
                RowChevron()
            }
        }
        .padding(.vertical, Space.m)
        .frame(minHeight: Theme.rowHeight)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: 1) }
        .contentShape(Rectangle())
    }
}

struct GoalCard: View {
    let goal: PlanGoal
    /// Dans une carte repliable : sans cadre ni petit titre « Objectif ».
    var embedded = false

    var body: some View {
        let content = VStack(alignment: .leading, spacing: Space.m) {
            if !embedded {
                Eyebrow(text: "Objectif", color: Theme.warm)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(goal.title).font(.text).foregroundStyle(Theme.text)
                Spacer(minLength: Space.s)
                if let days = goal.daysLeft {
                    Text(days >= 0 ? "J-\(days)" : "Échu")
                        .font(.coach(.body, weight: .semibold))
                        .foregroundStyle(Theme.text)
                }
            }
            if let progress = goal.progress {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule()
                            .fill(LinearGradient(colors: [Theme.warm, Theme.accent], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * CGFloat(min(max(progress, 0), 1)))
                    }
                }
                .frame(height: 8)
                Text("Progression \(Int((progress * 100).rounded())) %")
                    .font(.coach(.caption)).foregroundStyle(Theme.muted)
            }
            HStack(spacing: Space.s) {
                if let baseline = goal.shownBaseline { stat("Départ", baseline) }
                if let current = goal.shownCurrent { stat("Actuel", current) }
                if let target = goal.shownTarget { stat("Cible", target) }
            }
            if let deadline = goal.deadline {
                Text("Échéance : \(deadline.formatted(date: .long, time: .omitted))")
                    .font(.coach(.caption)).foregroundStyle(Theme.muted)
            }
        }
        if embedded {
            content
        } else {
            content.card()
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Space.hairline) {
            Text(label.uppercased()).font(.coach(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
            Text(value).font(.coach(size: 13, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(embedded ? 0 : 8)
        .background(embedded ? Color.clear : Theme.card2, in: RoundedRectangle(cornerRadius: Radius.xs, style: .continuous))
    }
}
