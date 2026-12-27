// WeekPage.swift — une semaine du chemin, en grand (#287). À venir ou en cours : ses séances et « Modifier avec le coach ».
// Passée : le bilan, sans reproche, et « Tout revoir dans Progrès ».

import SwiftUI

struct WeekPage: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(CoachDesk.self) private var desk
    @Environment(\.dismiss) private var dismiss
    let start: Date
    let light: Set<String>

    var body: some View {
        if let plan = store.plan {
            let now = Date.now
            let week = WeekOverview.make(plan: plan, isDone: { store.isDone($0) }, now: now, weekOf: start)
                .decorated(with: store.healthLinks, now: now)
                .marked(daysOff: store.activityChoices.daysOff)
            let isPast = PlanWeeks.start(of: now, calendar: PlanWeeks.calendar()) > start
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    header(week, isPast: isPast)
                    if isPast { past(week) } else { coming(week) }
                    // Très grand texte : le mot du coach défile, seul le bouton reste fixe.
                    if typeSize.isAccessibilitySize { coachWord(week, plan, isPast: isPast) }
                }
                .padding(.horizontal, Theme.screenMargin)
                .padding(.vertical, Space.l)
            }
            .background((isPast ? Theme.bg : Theme.accent).ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { bottom(week, plan, isPast: isPast) }
            .toolbar(.hidden, for: .navigationBar)
            .environment(\.onEffort, !isPast)
            .coversCoachBubble()
            .statusBarHidden(!isPast)
            .accessibilityAction(.escape) { dismiss() }
        }
    }

    private func header(_ week: WeekOverview, isPast: Bool) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(week.weekNumber.map { "Semaine \($0)" } ?? "Semaine").font(.screenTitle).foregroundStyle(Theme.ink(!isPast))
                    .accessibilityAddTraits(.isHeader)
                Text(WeekText.dateRange(week)).font(.strong).foregroundStyle(Theme.mutedInk(!isPast))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(Theme.iconFont).foregroundStyle(Theme.text)
                    .frame(width: Theme.quietButtonHeight, height: Theme.quietButtonHeight)
                    .background(isPast ? Theme.card2 : Theme.onAccent, in: Circle())
            }
            .buttonStyle(.coachPressable)
            .accessibilityLabel("Revenir au chemin")
        }
    }

    // MARK: À venir

    private func coming(_ week: WeekOverview) -> some View {
        VStack(spacing: Space.s) {
            ForEach(week.days) { day in
                ForEach(day.sessions) { session in
                    NavigationLink(value: session) { tile(session, day: day) }
                        .buttonStyle(.coachPressable)
                        .accessibilityIdentifier("seance-\(session.id)")
                }
                if let off = day.dayOff, day.sessions.isEmpty {
                    HStack(spacing: Space.m) {
                        Text(DayDot.shortName(day.date)).frame(minWidth: Theme.dayLabelWidth, alignment: .leading)
                        Text(off.dayOff.reason.dayLabel.capitalizedFirst)
                    }
                    .font(.strong).foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: Theme.minTap, alignment: .leading)
                    .padding(.horizontal, Space.l)
                    .accessibilityElement(children: .combine)
                }
            }
            if week.plannedCount == 0 {
                Text("Semaine\nlibre.").font(.hero).foregroundStyle(Theme.onAccent).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: Theme.dayCardMinHeight)
            }
        }
    }

    /// « Lu  » Course   40 min »
    private func tile(_ session: PlannedSession, day: WeekOverview.Day) -> some View {
        let effective = session.effective
        let state = store.isDone(session.id) ? "fait" : (day.isPast ? "pas fait" : SessionOutline.make(effective).minutes.map { "\($0) min" } ?? "")
        // Très grand texte : le titre passe dessous, sur toute la largeur (aucun mot coupé).
        let large = typeSize.isAccessibilitySize
        let title = Text(effective.title).font(.strong).foregroundStyle(Theme.text)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.m) {
                Text(DayDot.shortName(day.date)).font(.strong).foregroundStyle(Theme.muted)
                    .frame(minWidth: Theme.dayLabelWidth, alignment: .leading)
                SportSymbol(session.sport).foregroundStyle(Theme.accent)
                if large { Spacer(minLength: 0) } else { title }
                Text(state).font(.number).foregroundStyle(Theme.text).fixedSize()
            }
            if large { title }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m)
        .frame(minHeight: Theme.primaryButtonHeight)
        .background(Theme.onAccent, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Ouvre la séance")
    }

    // MARK: Passée

    private func past(_ week: WeekOverview) -> some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(spacing: Space.l) {
                Text("\(week.doneCount)/\(week.plannedCount)").font(.hero).lineLimit(1).minimumScaleFactor(0.5)
                Text(WeekWord.title(done: week.doneCount, planned: week.plannedCount)).font(.cardTitle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .minimumScaleFactor(0.7)
                if week.plannedCount > 0, week.doneCount >= week.plannedCount { Flame(height: Theme.breathCircle / 2) }
            }
            .foregroundStyle(Theme.onAccent)
            .card(fill: Theme.accent)
            .accessibilityElement(children: .combine)
            VStack(spacing: 0) {
                ForEach(week.days) { day in
                    ForEach(store.doneItems(on: day)) { item in
                        link(item) { line(day, symbol: item.symbol, title: item.title, value: item.short ?? "", done: true) }
                    }
                    ForEach(day.sessions.filter { !store.isDone($0.id) }) { session in
                        NavigationLink(value: session) {
                            line(day, symbol: .sport(session.sport), title: session.effective.title, value: "sautée", done: false)
                        }
                        .accessibilityIdentifier("seance-\(session.id)")
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private func link(_ item: DoneItem, @ViewBuilder label: () -> some View) -> some View {
        switch item.destination {
        case .session(let s): NavigationLink(value: s, label: label).accessibilityIdentifier("seance-\(s.id)")
        case .activity(let a): NavigationLink(value: a, label: label)
        }
    }

    private func line(_ day: WeekOverview.Day, symbol: DoneItem.Symbol, title: String, value: String, done: Bool) -> some View {
        HStack(spacing: Space.m) {
            Text(DayDot.shortName(day.date)).font(.strong).foregroundStyle(Theme.muted)
                .frame(minWidth: Theme.dayLabelWidth, alignment: .leading)
            Group {
                switch symbol {
                case .sport(let sport): SportSymbol(sport)
                case .system(let name): Image(systemName: name).font(Theme.smallIconFont)
                }
            }
            .foregroundStyle(done ? Theme.onAccent : Theme.muted)
            .frame(width: Theme.dayDot, height: Theme.dayDot)
            .background(done ? Theme.accent : Theme.extraFill, in: Circle())
            Text(title).font(.strong).foregroundStyle(done ? Theme.text : Theme.muted)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value).font(done ? .number : .detail).foregroundStyle(done ? Theme.text : Theme.muted).fixedSize()
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: Theme.rowHeight)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: 1) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: Le coach

    private func coachWord(_ week: WeekOverview, _ plan: TrainingPlan, isPast: Bool) -> some View {
        let sessions = week.days.flatMap(\.sessions)
        let goal = plan.goals?.compactMap(\.deadline).min()
        let isGoal = goal.map { $0 >= week.start && $0 < (Calendar.current.date(byAdding: .day, value: 7, to: week.start) ?? $0) } ?? false
        let big = sessions.filter { $0.isKey || $0.countsAsHard }.min { DayOffPlanner.rank($0) < DayOffPlanner.rank($1) }
        let word = isPast ? WeekWord.past(done: week.doneCount, planned: week.plannedCount, extras: week.extras.count)
            : WeekWord.coming(isLight: light.contains(Day.key(week.start)), isGoal: isGoal, count: sessions.count, biggest: big)
        return HStack(alignment: .bottom, spacing: Space.s) {
            Text(word).font(.strong).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.l).padding(.vertical, Space.m)
                .background(isPast ? Theme.card2 : Theme.onAccent, in: BubbleShape(trailingTip: true))
                .accessibilityLabel("Coach. \(word)")
            CoachMark(onAccent: !isPast)
        }
    }

    private func bottom(_ week: WeekOverview, _ plan: TrainingPlan, isPast: Bool) -> some View {
        let editable = week.days.flatMap(\.sessions).contains { !store.isLocked($0.id) }
        return VStack(spacing: Space.m) {
            if !typeSize.isAccessibilitySize { coachWord(week, plan, isPast: isPast) }
            if isPast {
                Button("Tout revoir dans Progrès") { desk.showProgress() }.buttonStyle(.coachPrimary())
            } else if editable {
                Button("Modifier avec le coach") {
                    desk.ask(.week(Day.key(week.start)), saying: "Modifier la semaine \(week.weekNumber.map(String.init) ?? "")", store)
                }
                .buttonStyle(.coachPrimary())
            }
        }
        .padding(.horizontal, Theme.screenMargin)
        .padding(.vertical, Space.m)
        .background(isPast ? Theme.bg : Theme.accent)
    }
}
