// HomeDay.swift — la carte du jour choisi sur l'accueil (#286) : à faire (mangue), faite, semaine parfaite, repos (sombre),
// jour « pas dispo », séance pas faite, ou plan terminé. Une seule carte à la fois.

import SwiftUI

struct HomeDay: View {
    @Environment(PlanStore.self) private var store
    let day: WeekOverview.Day
    let week: WeekOverview
    let now: Date
    let generate: () -> Void
    let openMini: (MiniTarget) -> Void
    let newPlan: () -> Void

    enum Kind: Equatable {
        case planEnded, dayOff(DayOffChange), toDo(PlannedSession), missed(PlannedSession), done(PlannedSession), perfect, rest
    }

    /// Une séance encore à faire passe avant tout ; la semaine parfaite attend que le ressenti du jour soit noté.
    static func kind(_ day: WeekOverview.Day, week: WeekOverview, isDone: (String) -> Bool, isRated: (String) -> Bool) -> Kind {
        if let off = day.dayOff, day.status != .done { return .dayOff(off) }
        if let session = day.sessions.first(where: { !isDone($0.id) }) { return day.isPast ? .missed(session) : .toDo(session) }
        if day.isToday, week.plannedCount > 0, week.doneCount >= week.plannedCount, day.sessions.allSatisfy({ isRated($0.id) }) {
            return .perfect
        }
        if let session = day.sessions.last { return .done(session) }
        return day.isToday && week.planEnded ? .planEnded : .rest
    }

    var body: some View {
        let kind = Self.kind(day, week: week, isDone: { store.isDone($0) }, isRated: { id in
            // Le temps d'une course test se saisit avant la fête : sa carte est le seul endroit pour ça.
            store.doneEffort(for: id) != nil && !(day.sessions.first { $0.id == id }?.effective.isRunTest == true && store.runTestResult(for: id) == nil)
        })
        VStack(alignment: .leading, spacing: Space.l) {
            switch kind {
            case .planEnded: PlanEndedCard(newPlan: newPlan)
            case .dayOff(let change): DayOffCard(day: day, change: change)
            case .toDo(let session): ToDoCard(stored: session, day: day).id(session.id)
            case .missed(let session): MissedCard(session: session, day: day)
            case .done(let session): DoneCard(stored: session, day: day).id(session.id)
            case .perfect:
                PerfectWeekCard(week: week)
                if let session = day.sessions.last { DoneExtras(stored: session, day: day) }
            case .rest: RestCard(day: day, week: week, now: now, generate: generate, openMini: openMini)
            }
            others(kind)
        }
    }

    /// Le reste de la journée : autres séances du plan et sport en plus, en lignes.
    @ViewBuilder private func others(_ kind: Kind) -> some View {
        let shownId: String? = switch kind {
        case .toDo(let s), .missed(let s), .done(let s): s.id
        default: nil
        }
        let sessions = day.sessions.filter { $0.id != shownId }
        let activities = day.moreMains.map { ($0.activity, true) } + day.extras.map { ($0, false) }
        if !sessions.isEmpty || !activities.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(sessions.enumerated()), id: \.element.id) { i, session in
                    NavigationLink(value: session) {
                        PlanLine(session: session.effective, trailing: store.isDone(session.id) ? "faite" : (day.isPast ? "pas faite" : "prévue"),
                                 showsSeparator: i < sessions.count - 1 || !activities.isEmpty)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("seance-\(session.id)")
                }
                ForEach(Array(activities.enumerated()), id: \.element.0.id) { i, item in
                    NavigationLink(value: item.0) {
                        ExtraActivityLine(activity: item.0, showsSeparator: i < activities.count - 1, showsDay: false, isMain: item.1)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// « Aujourd'hui, » puis « on court. »
    static func title(_ date: Date, _ end: String, now: Date = .now) -> String {
        guard !Calendar.current.isDate(date, inSameDayAs: now) else { return "Aujourd'hui,\n\(end)" }
        let name = date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide))
        return name.prefix(1).uppercased() + name.dropFirst() + ",\n" + end
    }
}

/// Grande carte de l'accueil : mangue ou sombre, un titre, un contenu, et les boutons en bas.
private struct HomeCard<Content: View, Buttons: View>: View {
    let title: String
    var filled = true
    /// Le chevron du détail ; nil : pas de détail.
    var isOpen: Binding<Bool>?
    @ViewBuilder let content: () -> Content
    @ViewBuilder let buttons: () -> Buttons
    @Environment(\.coachSpeaks) private var coachSpeaks

    var body: some View {
        VStack(alignment: .leading, spacing: coachSpeaks ? Space.m : Space.l) {
            HStack(alignment: .center, spacing: Space.m) {
                Text(title).font(.screenTitle).foregroundStyle(Theme.ink(filled))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(title.replacingOccurrences(of: "\n", with: " "))
                    .accessibilityAddTraits(.isHeader)
                if let isOpen {
                    Button { withAnimation(.snappy) { isOpen.wrappedValue.toggle() } } label: {
                        Image(systemName: "chevron.down").font(Theme.iconFont).foregroundStyle(Theme.ink(filled))
                            .rotationEffect(.degrees(isOpen.wrappedValue ? 180 : 0))
                            .frame(width: Theme.minTap, height: Theme.minTap)
                            .overlay(Circle().strokeBorder(Theme.ink(filled), lineWidth: Theme.selectionStroke))
                    }
                    .buttonStyle(.coachPressable)
                    .accessibilityLabel("Détail de la séance")
                    .accessibilityValue(isOpen.wrappedValue ? "ouvert" : "fermé")
                    .accessibilityIdentifier("detail-carte")
                }
            }
            Spacer(minLength: 0)
            content()
            Spacer(minLength: 0)
            buttons()
        }
        .frame(maxWidth: .infinity, minHeight: coachSpeaks ? Theme.dayCardTightHeight : Theme.dayCardMinHeight, alignment: .topLeading)
        .card(fill: filled ? Theme.accent : Theme.card)
        .environment(\.onEffort, filled)
        // Détail ouvert : la bulle laisse la place aux boutons.
        .background { if isOpen?.wrappedValue == true { Color.clear.coversCoachBubble() } }
    }
}

/// Lignes de la carte : durée dans une tuile noire, nom du bloc, puis ce qu'on y fait.
struct OutlineRows: View {
    let outline: SessionOutline
    /// Beaucoup de blocs : une ligne chacun, pour que la carte tienne au-dessus de la bulle du coach.
    var compact = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? Space.s : Space.m) {
            ForEach(outline.blocks) { block in
                HStack(spacing: Space.m) {
                    if let minutes = block.minutes, !typeSize.isAccessibilitySize {
                        Text("\(minutes) min").font(.number).foregroundStyle(Theme.text)
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .padding(.horizontal, Space.xs)
                            .frame(width: Theme.blockTimeSize.width, height: compact ? Theme.blockTimeCompact : Theme.blockTimeSize.height)
                            .background(Theme.onAccent, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: Space.hairline) {
                        Text(block.title).font(.strong)
                        Text(typeSize.isAccessibilitySize ? [block.minutes.map { "\($0) min" }, block.detail].compactMap { $0 }.joined(separator: " · ")
                             : block.detail)
                            .font(.detail)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : compact ? 1 : 2)
                    }
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([block.title, block.minutes.map { "\($0) minutes" }, block.detail].compactMap { $0 }.joined(separator: ", "))
            }
        }
    }
}

// MARK: - À faire

private struct ToDoCard: View {
    @Environment(PlanStore.self) private var store
    @Environment(CoachDesk.self) private var desk
    let stored: PlannedSession
    let day: WeekOverview.Day
    @State private var isOpen = false

    private var session: PlannedSession { stored.effective }

    var body: some View {
        let outline = SessionOutline.make(session)
        HomeCard(title: HomeDay.title(day.date, session.isRunTest ? "c'est le test." : session.sport.verb), isOpen: $isOpen) {
            VStack(alignment: .leading, spacing: Space.l) {
                if isOpen {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(session.title).font(.cardTitle)
                        if let change = stored.changeLabel { Text(change).font(.detailStrong) }
                        if session.withoutEquipment { Text("Sans matériel").font(.detailStrong) }
                    }
                    .foregroundStyle(Theme.onAccent)
                    .fixedSize(horizontal: false, vertical: true)
                }
                if session.sport == .run && !isOpen {
                    EffortDrawing(profile: outline.profile)
                } else {
                    OutlineRows(outline: outline, compact: !isOpen && outline.blocks.count > 3)
                }
                if isOpen {
                    NavigationLink(value: stored) {
                        HStack(spacing: Space.s) {
                            Text("Toute la séance").font(.strong)
                            Image(systemName: "chevron.right").font(Theme.smallIconFont)
                        }
                        .foregroundStyle(Theme.onAccent)
                        .frame(minHeight: Theme.minTap).contentShape(Rectangle())
                    }
                    .buttonStyle(.coachPressable)
                    .accessibilityIdentifier("seance-\(stored.id)")
                }
                if session.isRunTest, day.isToday, let record = store.runTests().min(by: { $0.seconds < $1.seconds }) {
                    RunTestRecordTile(record: record).environment(\.onEffort, false)
                }
                figures(outline)
            }
        } buttons: {
            if day.isToday { today(outline) } else { otherDay }
        }
    }

    /// « 40 min   6 × 400 m »
    @ViewBuilder private func figures(_ outline: SessionOutline) -> some View {
        let parts = [outline.minutes.map { "\($0) min" }, outline.highlight].compactMap { $0 }
        if !parts.isEmpty {
            HStack(spacing: Space.l) { ForEach(parts, id: \.self) { Text($0) } }
                .font(.number).foregroundStyle(Theme.onAccent)
                .accessibilityElement(children: .combine)
        }
    }

    private func today(_ outline: SessionOutline) -> some View {
        let state = WatchRunningState(session, store: store)
        // Le crayon à gauche : la bulle du coach, en bas à droite, ne le couvre jamais.
        return HStack(alignment: .bottom, spacing: Space.s) {
            if !state.running {
                Button { edit() } label: {
                    Image(systemName: "pencil").font(Theme.iconFont).foregroundStyle(Theme.onAccent)
                        .frame(width: Theme.primaryButtonHeight, height: Theme.primaryButtonHeight)
                        .overlay(Circle().strokeBorder(Theme.onAccent, lineWidth: Theme.selectionStroke))
                }
                .buttonStyle(.coachPressable)
                .accessibilityLabel("Modifier la séance")
                .accessibilityIdentifier("modifier-seance")
            }
            StartSession(session: session).id(stored.id)
        }
    }

    private var otherDay: some View {
        let today = Day.key(.now)
        let free = !(store.plan?.sessions.contains { $0.date == today } ?? true)
        return AdaptiveButtons {
            Button { edit() } label: { Label("Modifier", systemImage: "pencil") }
                .buttonStyle(.coachPrimary())
                .accessibilityIdentifier("modifier-seance")
            if free {
                Button("Aujourd'hui") { desk.propose(.move(stored.id, to: today), saying: "Je la fais aujourd'hui", store) }
                    .buttonStyle(.coachQuiet(color: Theme.onAccent))
                    .accessibilityLabel("La faire aujourd'hui")
            }
        }
    }

    private func edit() {
        let name = day.date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide))
        desk.ask(.session(stored.id), saying: day.isToday ? "Modifier la séance d'aujourd'hui" : "Modifier \(name)", store)
    }
}

/// Deux boutons côte à côte, l'un sous l'autre en très grand texte.
struct AdaptiveButtons<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: () -> Content

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.s))
        layout { content() }
    }
}

// MARK: - Faite

private struct DoneCard: View {
    @Environment(PlanStore.self) private var store
    let stored: PlannedSession
    let day: WeekOverview.Day
    @State private var showing: DoneItem?
    @State private var testEntry: PlannedSession?
    @State private var opened: DoneItem.Destination?

    var body: some View {
        let session = stored.effective
        let log = store.log(for: stored.id)
        let activity = store.doneActivity(for: stored.id)
        let waiting = session.waitsForWatch(activity: activity, log: log, healthOn: !store.healthActivities.isEmpty)
        let item = store.doneItems(on: day).first { $0.id == stored.id } ?? store.doneItems(on: day).first
        HomeCard(title: "C'est dans\nla poche.") {
            VStack(alignment: .leading, spacing: Space.m) {
                if waiting {
                    Label("En attente de la montre…", systemImage: "applewatch").font(.detailStrong)
                } else if let item {
                    Text(item.title).font(.strong)
                    if let figure = item.figure {
                        Text(figure).font(.hero).lineLimit(1).minimumScaleFactor(0.5)
                        if let label = item.figureLabel { Text(label).font(.strong) }
                    }
                    if !item.facts.isEmpty {
                        Text(item.facts.map { "\($0.value) \($0.label)" }.joined(separator: " · ")).font(.detailStrong)
                            .accessibilityLabel(item.facts.map(\.spoken).joined(separator: ", "))
                    }
                }
            }
            .foregroundStyle(Theme.onAccent)
            .fixedSize(horizontal: false, vertical: true)
        } buttons: {
            AdaptiveButtons {
                if session.isRunTest, !waiting {
                    if let result = store.runTestResult(for: stored.id) {
                        Button("Ton résultat") { store.newRunTestResult = result }.buttonStyle(.coachPrimary())
                    } else {
                        Button("Saisir ton temps") { testEntry = session }.buttonStyle(.coachPrimary())
                    }
                } else if let item, !waiting {
                    Button("Revoir") { showing = item }.buttonStyle(.coachPrimary())
                        .accessibilityLabel("Revoir la séance")
                }
                Group {
                    if let link = store.healthLink(for: stored.id), link.kind == .main {
                        NavigationLink(value: link.activity) { Text("Corriger") }
                    } else {
                        NavigationLink(value: stored) { Text("Corriger") }
                    }
                }
                .buttonStyle(.coachQuiet(color: Theme.onAccent))
                .accessibilityIdentifier("seance-\(stored.id)")
            }
        }
        .sheet(item: $showing) { item in
            NavigationStack {
                DoneItemView(item: item) { opened = item.destination }
                    .navigationDestination(item: $opened) { destination in
                        switch destination {
                        case .session(let s): SessionDetailView(session: s)
                        case .activity(let a): ActivityDetailView(activity: a)
                        }
                    }
            }
        }
        .sheet(item: $testEntry) { RunTestEntrySheet(session: $0) }

        DoneExtras(stored: stored, day: day)
    }
}

/// Sous la carte d'une séance faite : le record du jour, et ce que le ressenti a changé dans la suite.
private struct DoneExtras: View {
    @Environment(PlanStore.self) private var store
    let stored: PlannedSession
    let day: WeekOverview.Day

    var body: some View {
        let log = store.log(for: stored.id)
        // Jalon ou record du jour (#220).
        if day.isToday, let news = store.progressNews(for: stored.effective) { ProgressNewsTile(news: news) }
        // Le coach a changé la suite après ce ressenti (#154). Une douleur ne se retire pas d'un geste.
        let changes = log.map { store.feedbackChanges(of: $0) } ?? []
        if !changes.isEmpty, log?.pain == nil {
            Button("Garder le plan prévu") { Task { for change in changes { await store.undoFeedbackChange(change.session.id) } } }
                .buttonStyle(.coachQuiet())
        }
    }
}

// MARK: - Semaine parfaite

private struct PerfectWeekCard: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.coachSpeaks) private var coachSpeaks
    @State private var up = false
    let week: WeekOverview

    var body: some View {
        let seconds = week.days.flatMap(\.sessions).reduce(0) { $0 + (store.doneActivity(for: $1.id)?.minutes ?? 0) }
        HomeCard(title: "Semaine\nparfaite.") {
            VStack(spacing: Space.l) {
                Flame(height: coachSpeaks ? Theme.effortTightHeight : Theme.breathCircle).foregroundStyle(Theme.onAccent)
                    .scaleEffect(x: 1, y: up ? 1.05 : 1, anchor: .bottom)
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.easeInOut(duration: 0.9).repeatForever()) { up = true }
                    }
                Text("\(week.doneCount) sur \(week.plannedCount)" + (seconds > 0 ? " · \(Self.duration(seconds))" : ""))
                    .font(.number).foregroundStyle(Theme.onAccent)
            }
            .frame(maxWidth: .infinity)
        } buttons: { EmptyView() }
    }

    /// « 2 h 25 », « 45 min »
    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h" + (minutes % 60 == 0 ? "" : String(format: " %02d", minutes % 60))
    }
}

// MARK: - Repos, pas dispo, pas faite, plan terminé

private struct RestCard: View {
    @Environment(PlanStore.self) private var store
    let day: WeekOverview.Day
    let week: WeekOverview
    let now: Date
    let generate: () -> Void
    let openMini: (MiniTarget) -> Void

    private var next: PlannedSession? {
        guard day.isToday, case .rest(let next) = week.today else { return nil }
        return next
    }

    var body: some View {
        HomeCard(title: HomeDay.title(day.date, "on souffle.", now: now), filled: false) {
            VStack(spacing: Space.l) {
                if day.isToday { BreathingCircle() }
                if let next {
                    NavigationLink(value: next) { row(next.effective) }.buttonStyle(.coachPressable)
                }
                if day.isToday { RestDayMiniTile(open: openMini) }
            }
            .frame(maxWidth: .infinity)
        } buttons: {
            if !day.isPast, !day.isToday {
                Button("Ajouter une séance", action: generate).buttonStyle(.coachQuiet())
                    .accessibilityIdentifier("ajouter-seance")
            }
        }
    }

    /// « Demain  » Course  40 min »
    private func row(_ session: PlannedSession) -> some View {
        let when = session.upcomingLabel()
        let minutes = SessionOutline.make(session).minutes
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.m) { rowParts(session, when: when); Spacer(minLength: 0); if let minutes { time(minutes) } }
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.m) { rowParts(session, when: when) }
                if let minutes { time(minutes) }
            }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m)
        .frame(maxWidth: .infinity, minHeight: Theme.primaryButtonHeight, alignment: .leading)
        .background(Theme.card2, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Ouvre la séance")
        .accessibilityIdentifier("prochaine-seance")
    }

    @ViewBuilder private func rowParts(_ session: PlannedSession, when: String) -> some View {
        Text(when.prefix(1).uppercased() + when.dropFirst()).font(.strong).foregroundStyle(Theme.muted)
        SportSymbol(session.sport).foregroundStyle(Theme.accent)
        Text(session.sport.name).font(.strong).foregroundStyle(Theme.text)
    }

    private func time(_ minutes: Int) -> some View {
        Text("\(minutes) min").font(.number).foregroundStyle(Theme.text)
    }
}

/// « Inspire », « Expire » : quatre secondes chacun, au rythme du cercle.
private struct BreathingCircle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabVisible) private var tabVisible
    @Environment(\.coachSpeaks) private var coachSpeaks
    @State private var inhale = true
    private static let breath = 4.0
    private var size: CGFloat { coachSpeaks ? Theme.breathTight : Theme.breathCircle }

    var body: some View {
        ZStack {
            Circle().fill(Theme.accentShade.opacity(0.5))
                .frame(width: size + Theme.breathRing * 2, height: size + Theme.breathRing * 2)
                .scaleEffect(reduceMotion || inhale ? 1 : 0.8)
            Circle().fill(Theme.accent)
                .frame(width: size, height: size)
                .scaleEffect(reduceMotion || inhale ? 1 : 0.85)
            Text(reduceMotion ? "Respire" : (inhale ? "Inspire" : "Expire")).font(.number).foregroundStyle(Theme.onAccent)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .task(id: tabVisible) {
            guard !reduceMotion, tabVisible else { return }
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: Self.breath)) { inhale.toggle() }
                try? await Task.sleep(for: .seconds(Self.breath))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct DayOffCard: View {
    @Environment(PlanStore.self) private var store
    let day: WeekOverview.Day
    let change: DayOffChange
    @State private var working = false

    var body: some View {
        HomeCard(title: HomeDay.title(day.date, change.dayOff.reason == .unavailable ? "pas dispo." : "autre sport."), filled: false) {
            DayOffLines(change: change)
        } buttons: {
            if store.canCancel(change) {
                Button("Reprendre le plan prévu") {
                    working = true
                    Task { await store.cancelDayOff(change.dayOff.date); working = false }
                }
                .buttonStyle(.coachQuiet())
                .disabled(working)
            }
        }
    }
}

private struct MissedCard: View {
    @Environment(CoachDesk.self) private var desk
    @Environment(PlanStore.self) private var store
    let session: PlannedSession
    let day: WeekOverview.Day

    var body: some View {
        // Ni alerte ni reproche : ce qui était prévu, et la question.
        HomeCard(title: HomeDay.title(day.date, "ça n'a pas pu se faire."), filled: false) {
            Label { Text(session.effective.title) } icon: { SportSymbol(session.sport) }
                .font(.strong).foregroundStyle(Theme.text)
        } buttons: {
            AdaptiveButtons {
                Button("On la remet ?") { desk.ask(.missed(session.id), saying: "On la remet ?", store) }.buttonStyle(.coachPrimary())
                NavigationLink(value: session) { Text("Voir") }.buttonStyle(.coachQuiet())
                    .accessibilityLabel("Voir la séance")
                    .accessibilityIdentifier("seance-\(session.id)")
            }
            .environment(\.onEffort, false)
        }
    }
}

private struct PlanEndedCard: View {
    let newPlan: () -> Void
    var body: some View {
        HomeCard(title: "Plan bouclé.\nBravo.") {
            Text("On prépare la suite ?").font(.strong).foregroundStyle(Theme.onAccent)
        } buttons: {
            Button("Créer un nouveau plan", action: newPlan).buttonStyle(.coachPrimary())
        }
    }
}

extension PlannedSession {
    /// Course notée faite il y a moins de 3 h, sans encore l'entraînement de la montre (#154).
    /// Seulement quand Santé donne des séances (`healthOn`) : sans montre ni accès, rien n'arrivera.
    func waitsForWatch(activity: HealthActivity?, log: SessionLog?,
                              healthOn: Bool, now: Date = .now) -> Bool {
        guard healthOn, activity == nil, type == .run, let log, log.sets?.isEmpty ?? true else { return false }
        return now.timeIntervalSince(log.completedAt) < 3 * 3600
    }
}
