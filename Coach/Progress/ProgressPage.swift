// ProgressPage.swift — l'onglet Progrès (#285) : le calendrier de ce qui a été fait (#195), les semaines actives,
// les courbes par sport, les badges et les records (#220).
// Pas de message culpabilisant : on montre ce qui est fait et le prochain badge, jamais ce qui a été raté.

import SwiftUI

enum ProgressText {
    static func weeks(_ n: Int) -> String { "\(n) semaine\(n > 1 ? "s" : "")" }
    static func sessions(_ n: Int) -> String { "\(n) séance\(n > 1 ? "s" : "")" }
    static func km(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR"))) + " km"
    }
    static func longest(_ km: Double) -> String { "\(Self.km(km)), ta plus longue course dans Coach" }
    /// Lu par VoiceOver à la suite du mot du coach.
    static func spoken(_ news: PlanStore.ProgressNews) -> String {
        [news.longestRun.map { longest($0.km) }, news.badges.first.map { "Nouveau badge : \($0.name)" }]
            .compactMap { $0 }.joined(separator: ". ")
    }
    static func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated).year()) }
    /// « Mars », « Mars 2025 » une autre année.
    static func month(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let name = date.formatted(.dateTime.month(.wide)).capitalized
        return calendar.isDate(date, equalTo: now, toGranularity: .year) ? name
            : name + " " + date.formatted(.dateTime.year())
    }

    /// Carte des semaines : la série, ou la semaine parfaite en bonus (sans série à part).
    static func streak(_ streak: Achievements.Streak, perfectWeek: Bool) -> String {
        if perfectWeek { return "Semaine parfaite." }
        guard streak.current > 0 else { return "Ta série commence ici" }
        return "\(weeks(streak.current)) active\(streak.current > 1 ? "s" : "")"
    }

    /// Ligne sous la série : le total depuis le début.
    static func total(_ history: PlanHistory, streak: Achievements.Streak, perfectWeek: Bool) -> String {
        guard history.total > 0 else { return "Un sport dans la semaine, et c'est parti." }
        let total = "\(sessions(history.total)) depuis le début"
        return perfectWeek && streak.current > 0
            ? "\(weeks(streak.current)) active\(streak.current > 1 ? "s" : "") · \(total)" : total
    }
}

struct ProgressPage: View {
    enum Tab: Hashable { case calendar, curves }
    @Namespace private var zoom

    @Environment(PlanStore.self) private var store
    @Environment(\.tabReselect) private var reselect
    @Environment(\.tabVisible) private var tabVisible
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = Tab.calendar
    @State private var now = Date.now
    @State private var month = Date.now
    @State private var selected: Date?
    /// Jour touché dans le calendrier (pas choisi par l'app).
    @State private var touched = 0
    @State private var opened: DoneItem?
    /// Écran complet à ouvrir une fois la fiche fermée.
    @State private var pending: DoneItem.Destination?
    @State private var path = NavigationPath()

    private static let topAnchor = "haut"
    private static let dayAnchor = "jour"

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.l) {
                        header.id(Self.topAnchor)
                        switch tab {
                        case .calendar: calendar
                        case .curves: CurvesView()
                        }
                    }
                    .padding(.horizontal, Theme.screenMargin)
                    .padding(.vertical, Space.s)
                }
                .onChange(of: touched) { _, _ in
                    // Petit iPhone, grand texte : la carte du jour touché vient à l'écran.
                    withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(Self.dayAnchor) }
                }
                .onChange(of: reselect) {
                    path = NavigationPath()
                    showCurrentMonth()
                    withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(Self.topAnchor, anchor: .top) }
                }
            }
            .tabBarSpace()
            .background(Theme.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationTitle("Progrès")
            // Barre masquée : un fond sous l'heure, pour que la page ne défile pas sous le texte.
            .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(Theme.bg) }
            .navigationDestination(for: PlannedSession.self) { SessionDetailView(session: $0).fullPage().zoomed(from: $0.id, in: zoom) }
            .navigationDestination(for: HealthActivity.self) { ActivityDetailView(activity: $0).fullPage() }
            .navigationDestination(for: BadgesRoute.self) { BadgesPage(group: $0.group).fullPage() }
        }
        .fullScreenCover(item: $opened, onDismiss: openPending) { item in
            DoneItemView(item: item) { pending = item.destination; opened = nil }.zoomed(from: item.id, in: zoom)
        }
        .onAppear { if selected == nil { showCurrentMonth() } }
        .onChange(of: tabVisible) { _, visible in if visible { refreshDay() } }
        .onChange(of: scenePhase) { _, phase in if phase == .active { refreshDay() } }
    }

    // MARK: En-tête

    private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.m))
        return layout {
            Text("Progrès").font(.screenTitle).foregroundStyle(Theme.text)
                .fixedSize().accessibilityAddTraits(.isHeader)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            SegmentedChoice("Vue", selection: $tab, options: [(.calendar, "Calendrier"), (.curves, "Courbes")], fitsText: true)
        }
    }

    // MARK: Calendrier

    private var calendar: some View {
        let shown = store.month(month, now: now)
        let range = store.calendarRange(now: now)
        let today = store.month(now, now: now).weeks.first { $0.days.contains { $0?.isToday == true } }
        return VStack(alignment: .leading, spacing: Space.l) {
            VStack(spacing: Space.s) {
                HStack(spacing: Space.s) {
                    arrow("chevron.left", label: "Mois précédent", by: -1, enabled: shown.start > range.lowerBound)
                    monthTitle(shown)
                    arrow("chevron.right", label: "Mois suivant", by: 1, enabled: shown.start < range.upperBound)
                }
                MonthCalendar(month: shown, selected: Binding(get: { selected }, set: { selected = $0; touched += 1 }))
                    .id(shown.start)
                    .transition(.opacity)
                    // Glisser change de mois ; les flèches font la même chose.
                    .simultaneousGesture(DragGesture(minimumDistance: Space.xxl).onEnded { drag in
                        guard abs(drag.translation.width) > 2 * abs(drag.translation.height) else { return }
                        let step = drag.translation.width < 0 ? 1 : -1
                        if step < 0 ? shown.start > range.lowerBound : shown.start < range.upperBound { move(step) }
                    })
            }
            StreakCard(streak: store.progress(now: now).streak, history: store.history(now: now),
                       perfectWeek: today?.isPerfect == true)
            dayCards(shown).id(Self.dayAnchor)
        }
    }

    private func monthTitle(_ shown: MonthOverview) -> some View {
        // Deux couleurs dans la même ligne : le mois, et ce qui a été fait.
        (Text(ProgressText.month(shown.start, now: now)).foregroundStyle(Theme.text)
            + Text(shown.total > 0 ? "  \(ProgressText.sessions(shown.total))" : "").foregroundStyle(Theme.accent))
            .font(.cardTitle)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits([.isHeader, .updatesFrequently])
    }

    private func arrow(_ symbol: String, label: String, by step: Int, enabled: Bool) -> some View {
        Button { move(step) } label: {
            Image(systemName: symbol).font(Theme.iconFont)
                .foregroundStyle(enabled ? Theme.text : Theme.line)
                .frame(width: Theme.minTap, height: Theme.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.coachPressable)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    @ViewBuilder private func dayCards(_ shown: MonthOverview) -> some View {
        if let selected, let day = shown.days.first(where: { Calendar.current.isDate($0.date, inSameDayAs: selected) }) {
            let items = store.doneItems(on: day)
            VStack(spacing: Space.m) {
                ForEach(items) { item in
                    Button { opened = item } label: { DoneItemCard(item: item).zoomSource(item.id).environment(\.zoom, zoom) }
                        .buttonStyle(.coachPressable)
                        .accessibilityHint("Ouvre la séance")
                        .accessibilityIdentifier("seance-faite")
                }
                ForEach(day.sessions.filter { !store.isDone($0.id) }) { session in
                    NavigationLink(value: session) {
                        OpenDayCard(title: session.sport == .run ? session.effective.title : session.sport.name,
                                    detail: (day.isPast ? "Pas faite · " : "Prévue · ") + DoneItemCard.day(day.date), opens: true)
                    }
                    .buttonStyle(.coachPressable)
                }
                if let race = day.race {
                    OpenDayCard(title: race.title, detail: (race.isGoal ? "Jour J · " : "Course officielle · ") + DoneItemCard.day(day.date))
                } else if items.isEmpty, day.sessions.isEmpty {
                    OpenDayCard(title: "Repos", detail: DoneItemCard.day(day.date))
                }
            }
        }
    }

    // MARK: Actions

    private func move(_ step: Int) {
        guard let next = Calendar.current.date(byAdding: .month, value: step, to: store.month(month, now: now).start) else { return }
        withAnimation(reduceMotion ? nil : .snappy) {
            month = next
            selected = lastDone(in: next)
        }
        UIAccessibility.post(notification: .announcement, argument: ProgressText.month(next, now: now))
    }

    private func showCurrentMonth() {
        now = .now
        month = now
        selected = lastDone(in: now) ?? Calendar.current.startOfDay(for: now)
    }

    /// Nouveau jour : le calendrier suit, sans perdre le mois qu'on regarde.
    private func refreshDay() {
        guard !Calendar.current.isDate(now, inSameDayAs: .now) else { return }
        showCurrentMonth()
    }

    /// Dernier jour du mois où une séance a été faite.
    private func lastDone(in date: Date) -> Date? {
        store.month(date, now: now).days.last { !store.doneItems(on: $0).isEmpty }?.date
    }

    private func openPending() {
        guard let pending else { return }
        self.pending = nil
        switch pending {
        case .session(let session): path.append(session)
        case .activity(let activity): path.append(activity)
        }
    }
}

// MARK: - Cartes

/// Semaines actives et total depuis le début.
struct StreakCard: View {
    let streak: Achievements.Streak
    let history: PlanHistory
    let perfectWeek: Bool

    var body: some View {
        HStack(spacing: Space.l) {
            Flame(height: Theme.cardFlame)
                .foregroundStyle(streak.current > 0 || perfectWeek ? Theme.accent : Theme.controlStroke)
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(ProgressText.streak(streak, perfectWeek: perfectWeek)).font(.number).foregroundStyle(Theme.text)
                Text(ProgressText.total(history, streak: streak, perfectWeek: perfectWeek))
                    .font(.detail).foregroundStyle(Theme.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card(padding: Space.l)
        .accessibilityElement(children: .combine)
    }
}

/// Une séance faite, en mangue : son sport, son jour, son chiffre.
struct DoneItemCard: View {
    let item: DoneItem
    @Environment(\.dynamicTypeSize) private var typeSize

    static func day(_ date: Date) -> String { date.formatted(.dateTime.weekday(.wide).day().month(.wide)) }

    var body: some View {
        // Une activité calme n'est pas en mangue : elle ne compte pas dans le total.
        let ink = Theme.ink(item.counts)
        HStack(spacing: Space.l) {
            ItemSymbol(symbol: item.symbol, large: true).frame(width: Theme.itemSymbol)
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(item.title).font(.number)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.8)
                Text(Self.day(item.date)).font(.detailStrong)
                if typeSize.isAccessibilitySize, let short = item.short { Text(short).font(.cardTitle) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize, let short = item.short { Text(short).font(.cardTitle).fixedSize() }
            Image(systemName: "chevron.right").font(Theme.iconFont).accessibilityHidden(true)
        }
        .foregroundStyle(ink)
        .card(padding: Space.l, fill: item.counts ? Theme.accent : Theme.card2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Jour sans rien de fait : repos, séance à venir ou pas faite, échéance. Un contour, jamais de reproche.
struct OpenDayCard: View {
    let title: String
    let detail: String
    var opens = false

    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(title).font(.number).foregroundStyle(Theme.text)
                Text(detail).font(.detail).foregroundStyle(Theme.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if opens { RowChevron() }
        }
        .padding(Space.l)
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(Theme.line, lineWidth: Theme.controlStrokeWidth))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Courbes, badges, records

struct CurvesView: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sport: Sport?

    var body: some View {
        // Ce plan d'abord ; un meilleur chiffre d'avant est rappelé en petit.
        let summary = store.progress(inPlan: true)
        let curves = store.sportCurves()
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            if let curve = curves.first(where: { $0.sport == sport }) ?? curves.first {
                let story = CurveStory.make(curve, quiet: store.coachStaysQuiet(now: .now))
                VStack(alignment: .leading, spacing: Space.m) {
                    if curves.count > 1 {
                        ChipFlow(spacing: Space.s) { ForEach(curves) { chip($0, isOn: $0.sport == curve.sport) } }
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel("Sport")
                    }
                    CurveCard(curve: curve, story: story)
                    if let word = story.coach { MessageBubble(text: word, fromCoach: true) }
                }
                if let since = story.since, !story.rows.isEmpty {
                    section(since) { ForEach(story.rows, id: \.title) { CompareRow(row: $0) } }
                }
            } else {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Tes courbes arrivent").font(.cardTitle).foregroundStyle(Theme.text)
                    Text("Fais une première séance : ton chiffre s'affiche ici, et la courbe suit.")
                        .font(.detail).foregroundStyle(Theme.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
            BadgesSection()
            let records = records(summary)
            if !records.isEmpty {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("Records de ce plan").font(.cardTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.m, alignment: .top),
                                             count: typeSize.isAccessibilitySize ? 1 : 2), spacing: Space.m) {
                        ForEach(records) { RecordTile(record: $0) }
                    }
                }
            }
        }
    }

    private func chip(_ curve: SportCurve, isOn: Bool) -> some View {
        Button { sport = curve.sport } label: {
            Text(curve.sport.name).font(.strong)
                .foregroundStyle(isOn ? Theme.onAccent : Theme.text)
                .padding(.horizontal, Space.l)
                .frame(minHeight: Theme.minTap)
                .background(isOn ? Theme.text : Theme.card2, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.coachPressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("courbe-\(curve.sport.name)")
    }

    private func records(_ summary: ProgressSummary) -> [ProgressRecord] {
        var out: [ProgressRecord] = []
        let always = store.progress()
        if let run = summary.longestRun {
            let older = always.longestRun.flatMap { $0.km - run.km >= Achievements.minGainKm ? ProgressText.km($0.km) : nil }
            let gain = run.gainKm.flatMap { $0 >= Achievements.minGainKm ? "+\(ProgressText.km($0)) · " : nil } ?? ""
            out.append(ProgressRecord(symbol: .sport(.run), title: "Plus longue course", detail: gain + day(run.date),
                                      older: older, value: ProgressText.km(run.km)))
        }
        let tests = store.runTests().filter { $0.confirmed != false }
        if let start = store.planStart, let test = tests.filter({ $0.date >= start }).min(by: { $0.seconds < $1.seconds }) {
            let older = tests.map(\.seconds).min().flatMap { $0 < test.seconds ? RunTest.timeLabel($0) : nil }
            out.append(ProgressRecord(symbol: .system("stopwatch.fill"), title: "3 km", detail: PlanDate.date(test.date).map(day),
                                      older: older, value: RunTest.timeLabel(test.seconds)))
        }
        if let best = store.bestChallenge() {
            out.append(ProgressRecord(symbol: .sport(.strength), title: "Défi renfo", detail: day(best.date),
                                      value: Durations.clock(Int(best.value))))
        }
        if summary.streak.best > 1 {
            out.append(ProgressRecord(symbol: .system("flame.fill"), title: "Plus longue série", detail: "Semaines actives",
                                      value: "\(summary.streak.best) sem.", spoken: ProgressText.weeks(summary.streak.best)))
        }
        return out
    }

    private func day(_ date: Date) -> String { BadgeText.day(Day.key(date)) }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.number).foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, Space.xs)
            content()
        }
    }
}

struct ProgressRecord: Identifiable {
    var symbol: DoneItem.Symbol
    var title: String
    var detail: String?
    /// Meilleur chiffre d'avant ce plan.
    var older: String?
    /// « 13,1 km » : le nombre en grand, l'unité en petit.
    var value: String
    var spoken: String?
    var id: String { title }
}

/// Un record : son chiffre, ce que c'est, et quand.
private struct RecordTile: View {
    let record: ProgressRecord

    var body: some View {
        let parts = record.value.split(separator: " ", maxSplits: 1).map(String.init)
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(parts[0]).font(.cardTitle).monospacedDigit()
                if parts.count > 1 { Text(parts[1]).font(.number) }
                Spacer(minLength: 0)
                ItemSymbol(symbol: record.symbol).foregroundStyle(Theme.muted)
            }
            .foregroundStyle(Theme.text)
            Text(record.title).font(.detailStrong).foregroundStyle(Theme.text)
            if let detail = record.detail { Text(detail).font(.detail).foregroundStyle(Theme.muted) }
            if let older = record.older { Text("Ton record : \(older)").font(.detail).foregroundStyle(Theme.muted) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Space.m, radius: Radius.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([record.title, record.spoken ?? record.value, record.detail, record.older.map { "ton record : \($0)" }]
            .compactMap { $0 }.joined(separator: ", "))
    }
}

/// Sous la courbe : le prochain badge, les trois derniers, et l'entrée de la page (#220).
private struct BadgesSection: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var opened: Badge?

    var body: some View {
        let board = store.badges()
        let next = board.next(calm: store.badgesStayCalm())
        VStack(alignment: .leading, spacing: Space.m) {
            NavigationLink(value: BadgesRoute(group: next?.family.map { BadgeCatalog.family($0).group } ?? .run)) {
                HStack(spacing: Space.s) {
                    Text("Badges").font(.cardTitle).foregroundStyle(Theme.text)
                    Spacer(minLength: Space.s)
                    Text(board.count == 0 ? "Voir" : BadgeText.count(board.count)).font(.detailStrong).foregroundStyle(Theme.text)
                    RowChevron()
                }
                .frame(minHeight: Theme.minTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.coachPressable)
            .accessibilityIdentifier("tous-les-badges")
            if let next { nextCard(next, board) }
            let last = Array(board.recent.prefix(typeSize.isAccessibilitySize ? 2 : 3))
            if !last.isEmpty {
                HStack(alignment: .top, spacing: Space.s) {
                    ForEach(last) { BadgeCell(badge: $0, board: board) { opened = $0 } }
                }
            }
        }
        .fullScreenCover(item: $opened) { BadgeSheet(badge: $0) }
    }

    private func nextCard(_ badge: Badge, _ board: BadgeBoard) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.l)) : AnyLayout(HStackLayout(spacing: Space.l))
        return Button { opened = badge } label: {
            layout {
                BoardBadge(badge: badge, board: board, width: Theme.badgeTop, showsUnit: true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Prochain badge").font(.detail).foregroundStyle(Theme.muted)
                    Text(badge.name).font(.cardTitle).foregroundStyle(Theme.text)
                    if let left = badge.family.flatMap({ BadgeText.left(badge, value: board.value($0)) }) {
                        Text(left + ".").font(.detailStrong).foregroundStyle(Theme.text)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize { RowChevron() }
            }
            .card(padding: Space.l)
            .contentShape(Rectangle())
        }
        .buttonStyle(.coachPressable)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Prochain badge : \(BadgeText.spoken(badge, board))")
        .accessibilityIdentifier("prochain-badge")
    }
}

/// Badge ou record du jour, sur la carte de la séance faite.
struct ProgressNewsTile: View {
    let news: PlanStore.ProgressNews
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var opened: Badge?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let run = news.longestRun, let gain = run.gainKm {
                line(symbol: "trophy", title: ProgressText.longest(run.km),
                     detail: "+\(ProgressText.km(gain))")
            }
            ForEach(news.badges.prefix(3)) { badge in
                Button { opened = badge } label: { HStack(spacing: Space.m) {
                    BadgeView(badge: badge, width: Theme.badgeMini, earned: true)
                    VStack(alignment: .leading, spacing: Space.hairline) {
                        Text(badge.name).font(.strong).foregroundStyle(Theme.text)
                        Text("Nouveau badge : \(BadgeText.amount(badge))")
                            .font(.detail).foregroundStyle(Theme.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Space.s)
                    RowChevron()
                }
                .contentShape(Rectangle()) }
                .buttonStyle(.coachPressable)
                .accessibilityIdentifier("badge-du-jour")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.tilePadding, radius: Radius.s, fill: Theme.card2)
        .onAppear { if !reduceMotion { shown = true } }
        .fullScreenCover(item: $opened) { BadgeSheet(badge: $0) }
    }

    private func line(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol)
                .font(Theme.smallIconFont)
                .foregroundStyle(Theme.text)
                .symbolEffect(.bounce, value: shown)
                .frame(width: Space.xl)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(title).font(.strong).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.detail).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
