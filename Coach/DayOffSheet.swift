// DayOffSheet.swift — « Pas dispo » ou « Autre sport » un jour donné (#232) : le jour, la raison, et ce que le
// coach change dans la semaine avant de l'appliquer.

import SwiftUI

struct DayOffTarget: Identifiable {
    let date: Date
    var id: Date { date }
}

extension DayOff.Reason {
    var label: String {
        switch self {
        case .unavailable: return "Pas dispo"
        case .easySport: return "Sport léger"
        case .hardSport: return "Sport dur"
        }
    }

    /// Sur la carte du jour : « jeudi 7 mars · pas dispo ».
    var dayLabel: String { self == .unavailable ? "pas dispo" : "autre sport" }
}

struct DayOffSheet: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let days: [Date]
    @State private var day: Date
    @State private var reason: DayOff.Reason = .unavailable
    @State private var working = false
    @State private var applied = false
    @State private var preview: DayOffPlanner.Edited?

    init(day: Date, now: Date = .now) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        // Jusqu'à la fin de la troisième semaine, comme le carrousel de l'accueil.
        let end = cal.date(byAdding: .day, value: 21, to: PlanWeeks.start(of: today)) ?? today
        days = (0..<21).compactMap { cal.date(byAdding: .day, value: $0, to: today) }.filter { $0 < end }
        _day = State(initialValue: max(today, cal.startOfDay(for: day)))
    }

    private var dayOff: DayOff { DayOff(date: Day.key(day), reason: reason) }

    var body: some View {
        PlanChangeSheet(title: "Pas dispo un jour", canApply: preview != nil, working: working, errorMessage: nil, apply: apply) {
            VStack(alignment: .leading, spacing: Space.m) {
                Eyebrow(text: "Quel jour ?").accessibilityAddTraits(.isHeader)
                DayTiles(days: days, selection: $day, marked: store.plannedDays)
            }
            VStack(alignment: .leading, spacing: Space.m) {
                Eyebrow(text: "Pourquoi ?").accessibilityAddTraits(.isHeader)
                SegmentedChoice("Raison", selection: $reason,
                                options: DayOff.Reason.allCases.map { (value: $0, label: $0.label) })
            }
            VStack(alignment: .leading, spacing: Space.m) {
                Eyebrow(text: "Ce que le coach change").accessibilityAddTraits(.isHeader)
                if let preview {
                    DayOffLines(change: preview.change)
                    if preview.rearrangesOthers {
                        InfoLine(text: "Tes autres jours libérés sont arrangés autrement.")
                    }
                }
            }
        }
        .onAppear(perform: showDay)
        .onChange(of: day, showDay)
        .onChange(of: reason, refresh)
        .onChange(of: store.plan) { if !working { refresh() } }
        .sensoryFeedback(.success, trigger: applied)
    }

    private func showDay() {
        if let known = store.dayOff(on: day) { reason = known.dayOff.reason }
        refresh()
    }

    private func refresh() { preview = store.dayOffPreview(dayOff) }

    private func apply() {
        guard !working else { return }
        working = true
        let chosen = dayOff
        Task {
            await store.setDayOff(chosen)
            working = false
            applied = true
            dismiss()
        }
    }
}

/// Une ligne par séance qui change ; une phrase quand rien ne bouge.
struct DayOffLines: View {
    let change: DayOffChange
    /// Même largeur pour tous les symboles : les textes restent alignés.
    @ScaledMetric private var iconWidth = Space.xl

    var body: some View {
        if change.before.isEmpty {
            Text("Aucune séance à bouger.").font(.text).foregroundStyle(Theme.muted)
        } else {
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(change.before.sorted { $0.date < $1.date }) { session in
                    Label {
                        Text(DayOffPlanner.line(session, in: change)).font(.text).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: Theme.icon(for: session.type)).font(.text)
                            .foregroundStyle(Theme.color(for: session.type))
                            .frame(width: iconWidth)
                    }
                }
            }
        }
    }
}

/// Une tuile de jour : jour court, numéro, point (séance prévue, ou jour d'entraînement dans « Déplacer »).
/// Même tuile dans « Pas dispo un jour » et « Déplacer à un jour libre ».
struct DayTile: View {
    let day: Date
    var isOn = false
    let hasDot: Bool

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.smallButtonRadius, style: .continuous) }

    var body: some View {
        VStack(spacing: Space.hairline) {
            Text(day.formatted(.dateTime.weekday(.abbreviated)))
                .font(.label).foregroundStyle(isOn ? Theme.text : Theme.muted)
            Text(day.formatted(.dateTime.day()))
                .font(.number).foregroundStyle(Theme.text)
            Circle()
                .fill(hasDot ? Theme.accent : Color.clear)
                .frame(width: Theme.trainingDayDot, height: Theme.trainingDayDot)
        }
        .padding(.horizontal, Theme.segmentSpacing)
        .padding(.vertical, Space.s)
        .frame(minWidth: Theme.dayTileWidth, minHeight: Theme.dayTileHeight)
        .background(isOn ? Theme.card2 : Color.clear, in: shape)
        .overlay(shape.strokeBorder(isOn ? Theme.accent : Theme.line, lineWidth: isOn ? Theme.selectionStroke : Theme.quietStroke))
        .contentShape(Rectangle())
    }
}

/// Jours côte à côte, à faire glisser ; un point sous les jours avec une séance.
struct DayTiles: View {
    let days: [Date]
    @Binding var selection: Date
    let marked: Set<String>

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.dayTileSpacing) {
                    ForEach(days, id: \.self) { day in
                        let on = Calendar.current.isDate(day, inSameDayAs: selection)
                        let planned = marked.contains(Day.key(day))
                        Button { selection = day } label: {
                            DayTile(day: day, isOn: on, hasDot: planned)
                        }
                        .buttonStyle(.plain)
                        .id(day)
                        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month(.wide))
                                            + (planned ? ", séance prévue" : ", pas de séance"))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.vertical, Space.xs)
            }
            // Les jours glissent jusqu'au bord de la feuille, au lieu d'être coupés à la marge.
            .contentMargins(.horizontal, Theme.screenMargin, for: .scrollContent)
            .padding(.horizontal, -Theme.screenMargin)
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
            .sensoryFeedback(.selection, trigger: selection)
        }
    }
}
