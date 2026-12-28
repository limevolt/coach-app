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
        case planEnded, dayOff(DayOffChange), toDo(PlannedSession), missed(PlannedSession), done(PlannedSession), perfect, race(WeekOverview.RaceDay), rest
    }

    /// Une séance encore à faire passe avant tout ; la semaine parfaite attend que le ressenti du jour soit noté.
    static func kind(_ day: WeekOverview.Day, week: WeekOverview, isDone: (String) -> Bool, isRated: (String) -> Bool) -> Kind {
        if let off = day.dayOff, day.status != .done { return .dayOff(off) }
        if let session = day.sessions.first(where: { !isDone($0.id) }) { return day.isPast ? .missed(session) : .toDo(session) }
        // Le jour de la course passe avant la fête et la fin du plan ; une séance faite ce jour-là garde sa carte.
        if let race = day.race, day.sessions.isEmpty { return .race(race) }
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
                PerfectWeekCard(week: week, raceTomorrow: RaceTomorrow.race(day, store.plan))
                if let session = day.sessions.last { DoneExtras(stored: session, day: day) }
            case .race(let race): RaceCard(race: race, day: day)
            case .rest: RestCard(day: day, week: week, now: now, generate: generate, openMini: openMini)
            }
            // Un jour de repos montre ses activités dans sa carte.
            if kind != .rest { others(kind) }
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
    /// Séance ouverte par le chevron ; nil : pas de détail.
    var detail: PlannedSession?
    /// Grande flamme à côté du titre.
    var flame = false
    @ViewBuilder let content: () -> Content
    @ViewBuilder let buttons: () -> Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .center, spacing: Space.m) {
                Text(title).font(.dayTitle).dynamicTypeSize(...DynamicTypeSize.xxLarge).foregroundStyle(Theme.ink(filled))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(title.replacingOccurrences(of: "\n", with: " "))
                    .accessibilityAddTraits(.isHeader)
                if let detail {
                    NavigationLink(value: detail) {
                        Image(systemName: "chevron.down").font(Theme.iconFont).foregroundStyle(Theme.ink(filled))
                            .frame(width: Theme.minTap, height: Theme.minTap)
                            .overlay(Circle().strokeBorder(Theme.ink(filled), lineWidth: Theme.selectionStroke))
                    }
                    .buttonStyle(.coachPressable)
                    .accessibilityLabel("Détail de la séance")
                    .accessibilityIdentifier("detail-carte")
                }
                if flame { DancingFlame() }
            }
            // Le contenu s'étale sur la hauteur libre : la carte remplit l'écran, sans défiler.
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
            buttons()
        }
        // La police laisse un vide au-dessus des lettres : le haut du titre s'aligne sur les autres marges de la carte.
        .padding(.top, -Theme.dayTitleTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(fill: filled ? Theme.accent : Theme.card)
        // Avant la marge négative : l'agrandissement ne coupe pas les bords de la carte.
        .modifier(OpensDetail(id: detail?.id))
        // Un peu plus large que le reste de la page.
        .padding(.horizontal, -Space.s)
        .environment(\.onEffort, filled)
    }
}

/// La page de la séance grandit depuis la carte.
private struct OpensDetail: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id { content.zoomSource(id) } else { content }
    }
}

/// Lignes de la carte : durée dans une tuile noire, nom du bloc, puis ce qu'on y fait. Elles se partagent la hauteur.
struct OutlineRows: View {
    let outline: SessionOutline
    @Environment(\.dynamicTypeSize) private var typeSize
    private static let most = 6

    private var shown: [SessionOutline.Block] {
        outline.blocks.count > Self.most ? Array(outline.blocks.prefix(Self.most - 1)) : outline.blocks
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(shown) { row($0).frame(maxHeight: .infinity) }
            if shown.count < outline.blocks.count {
                Text("et \(outline.blocks.count - shown.count) autres").font(.strong).foregroundStyle(Theme.onAccent)
            }
        }
    }

    private func row(_ block: SessionOutline.Block) -> some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.hairline)) : AnyLayout(HStackLayout(spacing: Space.m))
        return layout {
            if let amount = block.amount { time(amount, large: large) }
            VStack(alignment: .leading, spacing: 0) {
                Text(block.title).font(.strong)
                if let note = block.note { Text(note).font(.detail) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
            Text(block.detail).font(.detailStrong)
                .lineLimit(large ? nil : 1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: large ? .leading : .trailing)
        }
        .foregroundStyle(Theme.onAccent)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([block.title, block.amount, block.note, block.detail].compactMap { $0 }.joined(separator: ", "))
    }

    private func time(_ minutes: String, large: Bool) -> some View {
        Text(minutes).font(.number).foregroundStyle(Theme.text)
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, Space.xs)
            .frame(width: large ? nil : Theme.blockTimeWidth)
            .frame(minHeight: Theme.blockTimeHeight.lowerBound, maxHeight: large ? nil : Theme.blockTimeHeight.upperBound)
            .background(Theme.onAccent, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
    }
}

// MARK: - À faire

private struct ToDoCard: View {
    @Environment(PlanStore.self) private var store
    @Environment(CoachDesk.self) private var desk
    let stored: PlannedSession
    let day: WeekOverview.Day

    private var session: PlannedSession { stored.effective }

    var body: some View {
        let outline = SessionOutline.make(session)
        // Un footing d'une traite : sa courbe. Tout le reste se lit en lignes.
        let drawn = session.sport == .run && !outline.hasParts
        HomeCard(title: HomeDay.title(day.date, session.isRunTest ? "c'est le test." : session.sport.verb), detail: stored) {
            VStack(alignment: .leading, spacing: Space.m) {
                if drawn {
                    EffortDrawing(profile: outline.profile).frame(maxHeight: .infinity)
                } else {
                    OutlineRows(outline: outline)
                }
                if session.isRunTest, day.isToday, let record = store.runTests().min(by: { $0.seconds < $1.seconds }) {
                    RunTestRecordTile(record: record).environment(\.onEffort, false)
                }
                // En lignes, la durée est dans « C'est parti ».
                if drawn || !day.isToday { figures(outline) }
            }
        } buttons: {
            if day.isToday { today(minutes: drawn ? nil : outline.minutes) } else { otherDay }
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

    private func today(minutes: Int?) -> some View {
        let state = WatchRunningState(session, store: store)
        return HStack(alignment: .bottom, spacing: Space.s) {
            StartSession(session: session, minutes: minutes).id(stored.id)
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
            VStack(alignment: .leading, spacing: Space.xs) {
                if waiting {
                    Label("En attente de la montre…", systemImage: "applewatch").font(.detailStrong)
                } else if let item {
                    Text(item.title).font(.strong)
                    if let figure = item.figure {
                        Text(figure).font(.hero).lineLimit(1).minimumScaleFactor(0.5)
                        if let label = item.figureLabel { Text(label).font(.strong) }
                    }
                    if !item.facts.isEmpty {
                        Text(item.facts.map(\.text).joined(separator: " · ")).font(.detailStrong)
                            .accessibilityLabel(item.facts.map(\.spoken).joined(separator: ", "))
                    }
                }
            }
            .foregroundStyle(Theme.onAccent)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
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
        // Badge ou record du jour (#220).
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
    let week: WeekOverview
    let raceTomorrow: WeekOverview.RaceDay?

    var body: some View {
        let minutes = week.days.flatMap(\.sessions).reduce(0) { $0 + (store.doneActivity(for: $1.id)?.minutes ?? 0) }
        HomeCard(title: "Semaine\nparfaite.", flame: true) {
            VStack(spacing: Space.s) {
                Text("\(week.doneCount)/\(week.plannedCount)").font(.hero)
                    .accessibilityLabel("\(week.doneCount) sur \(week.plannedCount)")
                if minutes > 0 { Text(Self.duration(minutes)).font(.cardTitle) }
            }
            .foregroundStyle(Theme.onAccent)
        } buttons: {
            if let raceTomorrow { RaceTomorrow(race: raceTomorrow) }
        }
    }

    /// « 2 h 25 », « 45 min »
    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h" + (minutes % 60 == 0 ? "" : String(format: " %02d", minutes % 60))
    }
}

/// La flamme de la semaine parfaite, qui danse.
private struct DancingFlame: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false

    var body: some View {
        Flame(height: Theme.bigFlame).foregroundStyle(Theme.onAccent)
            .scaleEffect(x: 1, y: up ? 1.05 : 1, anchor: .bottom)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever()) { up = true }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Repos, pas dispo, pas faite, plan terminé

/// Veille de course : « Demain  ⚑ 10 km   Jour J ».
private struct RaceTomorrow: View {
    let race: WeekOverview.RaceDay

    static func race(_ day: WeekOverview.Day, _ plan: TrainingPlan?) -> WeekOverview.RaceDay? {
        guard day.isToday, let plan, let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: day.date) else { return nil }
        return WeekOverview.RaceDay.on(Day.key(tomorrow), in: plan)
    }

    var body: some View {
        RestRow(when: "Demain", symbol: .system("flag.fill"), name: race.title, value: race.relaxed ? "Tranquille" : "Jour J")
    }
}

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

    /// Bouger un jour de repos : du bonus, jamais du travail en retard.
    private var activities: [HealthActivity] { day.moreMains.map(\.activity) + day.extras }

    var body: some View {
        let activities = activities
        HomeCard(title: HomeDay.title(day.date, "on souffle.", now: now), filled: false) {
            // Aujourd'hui le cercle respire ; un autre jour il ne bouge pas, et porte ce qu'on a fait.
            if day.isToday {
                BreathingCircle()
            } else if activities.count == 1, let one = activities.first {
                NavigationLink(value: one) { RestCircle(activities: activities) }.buttonStyle(.coachPressable)
            } else {
                RestCircle(activities: activities)
            }
        } buttons: {
            if day.isToday || activities.count > 1 {
                ForEach(activities) { activity in
                    NavigationLink(value: activity) {
                        RestRow(symbol: .system(activity.info.symbol), name: activity.info.label, value: PerfectWeekCard.duration(activity.minutes))
                    }
                    .buttonStyle(.coachPressable)
                }
            }
            // Posées en bas de la carte : le cercle respire au milieu de la place qui reste.
            if day.isToday { RestDayMiniTile(open: openMini) }
            if let race = RaceTomorrow.race(day, store.plan) {
                RaceTomorrow(race: race)
            } else if let next {
                NavigationLink(value: next) { SessionLine(session: next.effective) }.buttonStyle(.coachPressable)
                    .accessibilityIdentifier("prochaine-seance")
            }
            if !day.isPast, !day.isToday {
                Button("Ajouter une séance", action: generate).buttonStyle(.coachQuiet())
                    .accessibilityIdentifier("ajouter-seance")
            }
        }
    }
}

/// « Demain  » Course  40 min » : une séance à venir, à toucher pour l'ouvrir.
struct SessionLine: View {
    let session: PlannedSession
    var opens = false

    var body: some View {
        let isToday = session.dayStart.map { Calendar.current.isDateInToday($0) } ?? false
        let when = isToday ? "aujourd'hui" : session.upcomingLabel()
        RestRow(when: when.prefix(1).uppercased() + when.dropFirst(), symbol: .sport(session.sport), name: session.sport.name,
                value: SessionOutline.make(session).minutes.map { "\($0) min" }, opens: opens)
            .accessibilityHint("Ouvre la séance")
    }
}

/// Une ligne du jour de repos : la prochaine séance, la mini-séance. Même forme, mêmes marges.
struct RestRow: View {
    var when: String?
    let symbol: DoneItem.Symbol
    let name: String
    let value: String?
    var opens = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.m) { day; sport; Spacer(minLength: 0); end }
            VStack(alignment: .leading, spacing: Space.xs) {
                day
                HStack(spacing: Space.m) { sport }
                end
            }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m)
        .frame(maxWidth: .infinity, minHeight: Theme.primaryButtonHeight, alignment: .leading)
        .background(Theme.card2, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var day: some View {
        if let when { Text(when).font(.strong).foregroundStyle(Theme.muted) }
    }

    @ViewBuilder private var sport: some View {
        switch symbol {
        case .sport(let sport): SportSymbol(sport).foregroundStyle(Theme.accent)
        case .system(let name): Image(systemName: name).font(Theme.iconFont).foregroundStyle(Theme.accent)
        }
        Text(name).font(.strong).foregroundStyle(Theme.text)
    }

    @ViewBuilder private var end: some View {
        if value != nil || opens {
            HStack(spacing: Space.m) {
                if let value { Text(value).font(.number).foregroundStyle(Theme.text) }
                if opens { RowChevron() }
            }
        }
    }
}

/// Le même cercle, immobile : « Repos », ou ce qu'on a fait ce jour-là.
private struct RestCircle: View {
    let activities: [HealthActivity]
    private let size = Theme.breathCircle

    var body: some View {
        let minutes = activities.reduce(0) { $0 + $1.minutes }
        VStack(spacing: Space.hairline) {
            if let only = activities.first, activities.count == 1 {
                Image(systemName: only.info.symbol).font(Theme.guidedDoneIcon).accessibilityHidden(true)
                Text(PerfectWeekCard.duration(minutes)).font(.number)
                Text(only.info.label).font(.detailStrong).lineLimit(2).multilineTextAlignment(.center)
            } else if activities.isEmpty {
                Text("Repos").font(.number)
            } else {
                Text(PerfectWeekCard.duration(minutes)).font(.number)
                Text("de bonus").font(.detailStrong)
            }
        }
        .foregroundStyle(Theme.onAccent)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(Space.m)
        .frame(width: size, height: size)
        .background(Theme.accent, in: Circle())
        .padding(Theme.breathRing)
        .background(Theme.accentShade.opacity(0.5), in: Circle())
        .accessibilityElement(children: .combine)
    }
}

/// « Inspire », « Expire » : quatre secondes chacun, au rythme du cercle.
private struct BreathingCircle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabVisible) private var tabVisible
    @State private var inhale = true
    private static let breath = 4.0
    private let size = Theme.breathCircle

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

/// Jour de course (#177) : un drapeau, la distance, un mot. Rien à lancer : la montre ou la puce s'en charge.
private struct RaceCard: View {
    let race: WeekOverview.RaceDay
    let day: WeekOverview.Day

    var body: some View {
        HomeCard(title: HomeDay.title(day.date, day.isPast ? "jour de course." : day.isToday ? "c'est à toi." : "jour J.")) {
            VStack(spacing: Space.m) {
                Image(systemName: "flag.fill").font(Theme.guidedDoneIcon).accessibilityHidden(true)
                Text(race.title).font(.hero).multilineTextAlignment(.center).minimumScaleFactor(0.5)
                Text(race.isGoal ? "Ton objectif" : race.relaxed ? "Course officielle, pour le plaisir" : "Course officielle").font(.strong)
            }
            .foregroundStyle(Theme.onAccent)
            .accessibilityElement(children: .combine)
        } buttons: {
            if !day.isPast {
                Text(!race.isRun ? "Tu as fait le travail. Profite." : race.relaxed ? "Pars doucement et profite." : "Pars un peu moins vite que prévu. Tu finiras plus fort.")
                    .font(.strong).foregroundStyle(Theme.onAccent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct PlanEndedCard: View {
    @Environment(PlanStore.self) private var store
    @State private var next: PlanRace?
    @State private var working = false
    @State private var errorMessage: String?
    let newPlan: () -> Void
    var body: some View {
        HomeCard(title: "Plan bouclé.\nBravo.") {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(next.map { "On prépare ton \($0.title.localizedLowercase) ? On reprend en douceur, puis on monte." } ?? "On prépare la suite ?")
                if let errorMessage { Text(errorMessage) }
            }
            .font(.strong).foregroundStyle(Theme.onAccent)
        } buttons: {
            if let next {
                Button("C'est parti") {
                    working = true
                    Task { errorMessage = await store.startNextGoal(next); working = false }
                }
                .buttonStyle(.coachPrimary()).disabled(working)
                Button("Créer un autre plan", action: newPlan).buttonStyle(.coachQuiet()).disabled(working)
            } else {
                Button("Créer un nouveau plan", action: newPlan).buttonStyle(.coachPrimary())
            }
        }
        .task(id: store.plan?.key) { next = store.nextGoal() }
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
