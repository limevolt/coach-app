// MonthCalendar.swift — le mois en pastilles (#195, #285) : pleine mangue = fait, grise = activité calme,
// pointillés = prévu, petit point = repos à venir, anneau mangue = aujourd'hui, anneau blanc = jour affiché dessous.
// Une séance pas faite reste un rond vide, comme un repos : le calendrier montre ce qui est fait.

import SwiftUI

struct MonthCalendar: View {
    let month: MonthOverview
    @Binding var selected: Date?
    @State private var taps = 0

    /// Lu une seule fois par VoiceOver, sur chaque jour : l'en-tête est décoratif.
    private static let weekdays = ["Lu", "Ma", "Me", "Je", "Ve", "Sa", "Di"]

    var body: some View {
        VStack(spacing: Space.s) {
            row {
                ForEach(Self.weekdays, id: \.self) { Text($0).font(.label).foregroundStyle(Theme.muted).frame(maxWidth: .infinity) }
            } week: { Color.clear.frame(height: 0) }
                .accessibilityHidden(true)
            ForEach(month.weeks) { week in
                row {
                    ForEach(week.days.indices, id: \.self) { i in
                        if let day = week.days[i] {
                            button(day)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                        }
                    }
                } week: { score(week) }
            }
        }
        // Sept colonnes : au-delà, les chiffres se toucheraient. Le détail du jour, dessous, grandit sans limite.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sensoryFeedback(.selection, trigger: taps)
    }

    private func row(@ViewBuilder _ days: () -> some View, @ViewBuilder week: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 0) {
            days()
            week().frame(width: Theme.calendarWeekWidth, alignment: .trailing)
        }
    }

    private func button(_ day: WeekOverview.Day) -> some View {
        let isSelected = selected.map { Calendar.current.isDate($0, inSameDayAs: day.date) } ?? false
        return Button {
            selected = day.date
            taps += 1
        } label: {
            VStack(spacing: Space.hairline) {
                CalendarDot(state: .init(day, isGoal: day.race != nil), isSelected: isSelected)
                Text(day.date.formatted(.dateTime.day()))
                    .font(.label).monospacedDigit()
                    .foregroundStyle(isSelected ? Theme.text : Theme.muted)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.coachPressable)
        .accessibilityLabel(Self.spoken(day))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(isSelected ? "" : "Affiche ce jour")
        .accessibilityIdentifier("calendrier-\(Day.key(day.date))")
    }

    /// Bout de la ligne : flamme d'une semaine parfaite, sinon « 4/5 ».
    @ViewBuilder private func score(_ week: MonthOverview.Week) -> some View {
        Group {
            if week.isPerfect {
                Flame(height: Theme.weekFlame).foregroundStyle(Theme.accent)
                    .accessibilityElement()
                    .accessibilityLabel("Semaine parfaite")
            } else if !week.isFuture, week.plannedCount > 0 {
                Text("\(week.doneCount)/\(week.plannedCount)")
                    .font(.number).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(Theme.muted)
                    .accessibilityLabel("Semaine : \(week.doneCount) sur \(week.plannedCount)")
            } else {
                Color.clear   // garde sa place : les colonnes restent alignées d'une semaine à l'autre
            }
        }
        .frame(height: Theme.calendarDot)
    }

    /// « mardi 8, course faite »
    static func spoken(_ day: WeekOverview.Day) -> String {
        var parts = [day.date.formatted(.dateTime.weekday(.wide).day().month(.wide))]
        if day.isToday { parts.append("aujourd'hui") }
        if let race = day.race { parts.append("\(race.isGoal ? "échéance" : "course officielle") : \(race.title)") }
        let names = day.sessions.map { $0.sport.name.localizedLowercase }.joined(separator: " et ")
        switch day.status {
        case .done: parts.append((day.replacement?.info.label.localizedLowercase ?? names) + ", fait")
        case .planned: parts.append(names + ", prévu")
        case .missed: parts.append(names + ", pas fait")
        case .rest: if day.extras.isEmpty { parts.append("repos") }
        }
        let others = day.moreMains.map(\.activity) + day.extras
        if !others.isEmpty { parts.append(others.map { $0.info.label.localizedLowercase }.joined(separator: ", ")) }
        return parts.joined(separator: ", ")
    }
}

/// Une pastille du calendrier.
struct CalendarDot: View {
    enum State: Equatable {
        /// Fait, et compté dans le total.
        case done(DoneItem.Symbol)
        /// Marche, yoga, étirements : montré, pas compté.
        case calm(String)
        case goal
        /// Aujourd'hui, rien de fait encore : la séance prévue, s'il y en a une.
        case today(Sport?)
        case planned
        /// Jour passé sans sport.
        case empty
        /// Repos à venir.
        case ahead

        init(_ day: WeekOverview.Day, isGoal: Bool = false) {
            if day.status == .done, let main = day.sessions.last {
                self = .done(day.replacement.map { .system($0.info.symbol) } ?? .sport(main.sport))
            } else if let extra = (day.moreMains.map(\.activity) + day.countedExtras).first {
                self = .done(.system(extra.info.symbol))
            } else if isGoal {
                self = .goal
            } else if day.isToday {
                self = .today(day.main?.sport)
            } else if let calm = day.extras.first {
                self = .calm(calm.info.symbol)
            } else if day.status == .planned {
                self = .planned
            } else {
                self = day.isPast ? .empty : .ahead
            }
        }
    }

    let state: State
    let isSelected: Bool

    var body: some View {
        content
            .frame(width: Theme.calendarDot, height: Theme.calendarDot)
            .overlay {
                if isSelected { Circle().strokeBorder(Theme.text, lineWidth: Theme.selectionStroke) }
            }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .done(let symbol):
            Circle().fill(Theme.accent).overlay(ItemSymbol(symbol: symbol).foregroundStyle(Theme.onAccent))
        case .calm(let name):
            Circle().fill(Theme.extraFill).overlay(ItemSymbol(symbol: .system(name)).foregroundStyle(Theme.text))
        case .goal:
            Circle().fill(Theme.text).overlay(ItemSymbol(symbol: .system("flag.fill")).foregroundStyle(Theme.onAccent))
        case .today(let sport):
            Circle().strokeBorder(Theme.accent, lineWidth: Theme.selectionStroke)
                .overlay { if let sport { ItemSymbol(symbol: .sport(sport)).foregroundStyle(Theme.text) } }
        case .planned:
            Circle().strokeBorder(Theme.controlStroke, style: StrokeStyle(lineWidth: Theme.controlStrokeWidth, lineCap: .round,
                                                                          dash: Theme.plannedDash))
        case .empty:
            Circle().strokeBorder(Theme.line, lineWidth: Theme.controlStrokeWidth)
        case .ahead:
            // Un repos à venir se voit aussi : un petit point, comme sur la semaine de l'accueil.
            Circle().fill(Theme.controlStroke).frame(width: Theme.restDot, height: Theme.restDot)
        }
    }
}

/// Symbole d'un sport de Coach ou d'une autre app, à la taille d'une pastille ou d'une carte.
struct ItemSymbol: View {
    let symbol: DoneItem.Symbol
    var large = false

    var body: some View {
        switch symbol {
        case .sport(let sport):
            SportSymbol(sport, size: large ? Theme.itemSymbol : Theme.calendarSymbol, scales: false)
        case .system(let name):
            Image(systemName: name).font(large ? Theme.itemSymbolFont : Theme.calendarSymbolFont).accessibilityHidden(true)
        }
    }
}
