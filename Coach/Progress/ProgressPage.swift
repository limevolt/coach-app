// ProgressPage.swift — l'onglet Progrès (#285) : le calendrier de ce qui a été fait (#195), les semaines tenues,
// les courbes par sport, les records et les jalons (#220).
// Pas de message culpabilisant : on montre ce qui est fait et le prochain jalon, jamais ce qui a été raté.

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
        [news.longestRun.map { longest($0.km) }, news.milestone.map { $0.title }]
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
        return "\(weeks(streak.current)) tenue\(streak.current > 1 ? "s" : "")"
    }

    /// Ligne sous la série : le total depuis le début.
    static func total(_ history: PlanHistory, streak: Achievements.Streak, perfectWeek: Bool) -> String {
        guard history.total > 0 else { return "Fais les séances prévues d'une semaine." }
        let total = "\(sessions(history.total)) depuis le début"
        return perfectWeek && streak.current > 0
            ? "\(weeks(streak.current)) tenue\(streak.current > 1 ? "s" : "") · \(total)" : total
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
            SegmentedChoice("Vue", selection: $tab, options: [(.calendar, "Calendrier"), (.curves, "Courbes")])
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
                ForEach(shown.goals.filter { $0.deadline.map { Calendar.current.isDate($0, inSameDayAs: day.date) } ?? false }) { goal in
                    OpenDayCard(title: goal.title, detail: "Jour J · " + DoneItemCard.day(day.date))
                }
                if items.isEmpty, day.sessions.isEmpty, shown.goals.allSatisfy({ $0.date != Day.key(day.date) }) {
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

/// Semaines tenues et total depuis le début.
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

// MARK: - Courbes, records, jalons

struct CurvesView: View {
    @Environment(PlanStore.self) private var store
    @State private var sport: Sport?

    var body: some View {
        let summary = store.progress()
        let curves = store.sportCurves()
        let next = Achievements.next(summary.milestones)
        let reached = Array(summary.milestones.filter(\.reached).reversed())
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            if let curve = curves.first(where: { $0.sport == sport }) ?? curves.first {
                CurveCard(curves: curves, curve: curve) { sport = $0 }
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
            let records = records(summary)
            if !records.isEmpty {
                section("Tes records") {
                    ForEach(Array(records.enumerated()), id: \.offset) { i, record in
                        ProgressRow(symbol: record.symbol, title: record.title, detail: record.detail, value: record.value,
                                    tint: Theme.onAccent, fill: Theme.accent, showsSeparator: i < records.count - 1)
                    }
                }
            }
            if !next.isEmpty {
                section("Prochains jalons") {
                    ForEach(Array(next.enumerated()), id: \.element.id) { i, m in
                        ProgressRow(symbol: .system(m.symbol), title: m.title, value: "\(m.value)/\(m.target)",
                                    spokenValue: "\(m.value) sur \(m.target)", showsSeparator: i < next.count - 1)
                    }
                }
            }
            if !reached.isEmpty {
                section("Atteints") {
                    ForEach(Array(reached.enumerated()), id: \.element.id) { i, m in
                        ProgressRow(symbol: .system(m.symbol), title: m.title, tint: Theme.onAccent, fill: Theme.accent,
                                    showsSeparator: i < reached.count - 1)
                    }
                }
            }
        }
    }

    private struct Record {
        var symbol: DoneItem.Symbol
        var title: String
        var detail: String?
        var value: String
    }

    private func records(_ summary: ProgressSummary) -> [Record] {
        var out: [Record] = []
        if let run = summary.longestRun {
            out.append(Record(symbol: .sport(.run), title: "Plus longue course", detail: ProgressText.day(run.date),
                              value: ProgressText.km(run.km)))
        }
        if let test = store.runTests().filter({ $0.confirmed != false }).min(by: { $0.seconds < $1.seconds }) {
            out.append(Record(symbol: .sport(.run), title: "3 km", detail: PlanDate.date(test.date).map(ProgressText.day),
                              value: RunTest.timeLabel(test.seconds)))
        }
        if let wod = store.sportCurves().first(where: { $0.measure == .wodTime }),
           let best = zip(wod.values, wod.dates).min(by: { $0.0 < $1.0 }) {
            out.append(Record(symbol: .sport(.strength), title: "Défi", detail: ProgressText.day(best.1),
                              value: Durations.clock(Int(best.0))))
        }
        if summary.streak.best > 1 {
            out.append(Record(symbol: .system("flame.fill"), title: "Semaines tenues de suite", detail: nil,
                              value: "\(summary.streak.best)"))
        }
        return out
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.number).foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, Space.xs)
            content()
        }
    }
}

/// La courbe d'un sport, sur la mangue, avec un bouton par sport au-dessus.
struct CurveCard: View {
    let curves: [SportCurve]
    let curve: SportCurve
    let choose: (Sport) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if curves.count > 1 {
                HStack(spacing: Space.s) {
                    ForEach(curves) { chip($0) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Sport")
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(curve.sport.name).font(.number)
                Text(curve.value).font(.hero).lineLimit(1).minimumScaleFactor(0.6)
                Text(curve.caption).font(.strong).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if curve.values.count > 1 {
                TrendLine(heights: curve.heights, showsEnd: true)
                    .id(curve.sport)
                    .accessibilityElement()
                    .accessibilityLabel(curve.spoken)
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    if let start = curve.start { Text(start) }
                    if !typeSize.isAccessibilitySize { Spacer(minLength: Space.s) }
                    if let last = curve.dates.last { Text(ProgressText.day(last)) }
                }
                .font(.detailStrong)
                .accessibilityHidden(true)
            } else {
                Text("Encore une séance, et ta courbe démarre.").font(.detailStrong)
            }
        }
        .foregroundStyle(Theme.onAccent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: Theme.accent)
    }

    private func chip(_ other: SportCurve) -> some View {
        let on = other.sport == curve.sport
        return Button { choose(other.sport) } label: {
            SportSymbol(other.sport, size: Theme.sportChipSymbol, scales: false)
                .foregroundStyle(on ? Theme.accent : Theme.onAccent)
                .frame(maxWidth: .infinity, minHeight: Theme.quietButtonHeight)
                .background(on ? Theme.onAccent : Color.clear, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.onAccent, lineWidth: Theme.selectionStroke))
                .contentShape(Capsule())
        }
        .buttonStyle(.coachPressable)
        .accessibilityLabel(other.sport.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Ligne sans action : pastille, titre, valeur. En très grand texte, la valeur passe sous le titre.
struct ProgressRow: View {
    let symbol: DoneItem.Symbol
    let title: String
    var detail: String?
    var value: String?
    var spokenValue: String?
    var tint: Color = Theme.text
    var fill: Color = Theme.card2
    var showsSeparator = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Space.m) {
            ItemSymbol(symbol: symbol)
                .foregroundStyle(tint)
                .frame(width: Theme.recordDot, height: Theme.recordDot)
                .background(fill, in: Circle())
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(title).font(.strong).foregroundStyle(Theme.text)
                if let detail { Text(detail).font(.detail).foregroundStyle(Theme.muted) }
                if typeSize.isAccessibilitySize { valueText }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize { valueText }
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: Theme.rowHeight)
        .overlay(alignment: .bottom) {
            if showsSeparator { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var valueText: some View {
        if let value {
            Text(value).font(.number).monospacedDigit().foregroundStyle(Theme.text)
                .accessibilityLabel(spokenValue ?? value)
        }
    }
}

/// Jalon ou record du jour, sur la carte de la séance faite.
struct ProgressNewsTile: View {
    let news: PlanStore.ProgressNews
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let run = news.longestRun, let gain = run.gainKm {
                line(symbol: "trophy", title: ProgressText.longest(run.km),
                     detail: "+\(ProgressText.km(gain))")
            }
            if let milestone = news.milestone {
                line(symbol: milestone.symbol, title: milestone.title, detail: "Jalon atteint")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.tilePadding, radius: Radius.s, fill: Theme.card2)
        .onAppear { if !reduceMotion { shown = true } }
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
