// YourDaysView.swift — page « Tes jours » (#292, maquette validée le 29/12/2026) : sept colonnes, un jour choisi, ses réglages
// dessous. Remplace « Jours d'entraînement » et « Jours de salle ». Très grand texte : une liste de jours.

import SwiftUI

struct YourDaysSheet: View {
    @State private var planner: PlanChangePlanner
    @State private var days: YourDays
    @State private var day: Int
    @State private var sheet: PlanChangeSheetKind?
    @State private var working = false
    @State private var errorMessage: String?
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(planner: PlanChangePlanner) {
        _planner = State(initialValue: planner)
        _days = State(initialValue: Self.days(planner))
        _day = State(initialValue: TrainingDays.isoWeekday(.now))
    }

    private static func days(_ p: PlanChangePlanner) -> YourDays {
        YourDays(settings: p.settings, profile: p.profile, usesGym: p.needsGymDays)
    }

    private var settings: PlanSettings { days.applied(to: planner.settings) }
    private var changed: Bool { days != Self.days(planner) }
    private var isOver: Bool { planner.effectWeek(today: .now) == nil }

    var body: some View {
        PlanChangeSheet(title: "Tes jours", canApply: changed && planner.issues(for: settings).isEmpty && !isOver, working: working,
                        errorMessage: errorMessage, apply: apply, hasCards: true) {
            Group {
                if typeSize.isAccessibilitySize { list } else {
                    VStack(spacing: Space.s) {
                        columns
                        VStack(spacing: 0) {
                            pointer
                            choices.card()
                        }
                    }
                }
            }
            .disabled(working)
            .sensoryFeedback(.selection, trigger: days)
            // Très grand texte : sous le jour choisi, sinon il faudrait défiler toute la semaine pour le lire.
            if !typeSize.isAccessibilitySize { verdict }
        }
        .planChangeSheet($sheet, planner: planner, store: store)
        .onChange(of: sheet) { old, new in
            // Le cours a peut-être changé de jour.
            guard old != nil, new == nil else { return }
            Task {
                guard let fresh = await store.planChangePlanner(), fresh.settings != planner.settings else { return }
                // Ce qui n'est pas encore appliqué reste choisi.
                let kept = days.applied(to: fresh.settings, after: planner.settings)
                planner = fresh
                days = YourDays(settings: kept, profile: fresh.profile, usesGym: fresh.needsGymDays)
            }
        }
    }

    /// Ce que ces jours donnent, ou ce qui manque au coach.
    @ViewBuilder private var verdict: some View {
        let settings = settings
        if isOver {
            InfoLine(text: "Le plan est terminé.")
        } else if changed, let issue = planner.issues(for: settings).first {
            InfoLine(text: issue.message, isAlert: true)
        } else if let said = YourDays.advice(settings, profile: planner.profile) ?? (changed ? count(settings) : nil) {
            Text(said).font(.text).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tes-jours-coach")
        }
    }

    // MARK: Les sept jours

    private var columns: some View {
        HStack(alignment: .bottom, spacing: Space.xs) {
            ForEach(1...7, id: \.self) { d in
                Button { choose(d) } label: { column(d) }
                    .buttonStyle(.coachPressable)
                    .accessibilityLabel(TrainingDays.names[d - 1].capitalizedFirst)
                    .accessibilityValue(spoken(d))
                    .accessibilityAddTraits(d == day ? .isSelected : [])
                    .accessibilityIdentifier("jour-\(d)")
            }
        }
        .frame(height: Theme.dayPerform, alignment: .bottom)
    }

    private func column(_ d: Int) -> some View {
        let level = days.level(d)
        let shape = RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
        return VStack(spacing: Space.s) {
            ForEach(symbols(d), id: \.self) { SportSymbol($0, size: Theme.tileSymbol, scales: false) }
            Text(DayGrid.short[d - 1]).font(.cardTitle).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(level == .perform ? Theme.onAccent : level == .calm ? Theme.text : Theme.muted)
        .padding(.bottom, Space.m)
        .frame(maxWidth: .infinity, alignment: .bottom)
        .frame(height: height(level), alignment: .bottom)
        .background(level == .perform ? Theme.accent : level == .calm ? Theme.card2 : Color.clear, in: shape)
        .overlay {
            if d == day { shape.strokeBorder(Theme.text, lineWidth: Theme.selectionStroke) }
            else if level != .perform { shape.strokeBorder(Theme.controlStroke, lineWidth: Theme.controlStrokeWidth) }
        }
        .contentShape(Rectangle())
    }

    private func height(_ level: YourDays.Level) -> CGFloat {
        switch level {
        case .perform: return Theme.dayPerform
        case .calm: return Theme.dayCalm
        case .rest: return Theme.dayRest
        }
    }

    private func symbols(_ d: Int) -> [Sport] {
        if days.classDays.contains(d) { return [.cross] }
        return (days.has(.gym, on: d) ? [.strength] : []) + (days.has(.stairs, on: d) ? [.stairs] : [])
    }

    private func spoken(_ d: Int) -> String {
        if days.classDays.contains(d) { return "Cours de martial cross" }
        return ([days.level(d).label] + (days.has(.gym, on: d) ? ["Salle"] : []) + (days.has(.stairs, on: d) ? ["Escaliers"] : []))
            .joined(separator: ", ")
    }

    private var pointer: some View {
        HStack(spacing: Space.xs) {
            ForEach(1...7, id: \.self) { d in
                DayPointer().fill(d == day ? Theme.card : Color.clear)
                    .frame(width: Theme.dayPointer.width, height: Theme.dayPointer.height)
                    // Lundi et dimanche : pas sur le coin arrondi de la carte.
                    .offset(x: d == 1 ? Space.s : d == 7 ? -Space.s : 0)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Très grand texte

    private var list: some View {
        VStack(spacing: Space.s) {
            ForEach(1...7, id: \.self) { d in
                VStack(alignment: .leading, spacing: Space.m) {
                    if d == day { choices } else {
                        Button { choose(d) } label: {
                            VStack(alignment: .leading, spacing: Space.hairline) {
                                Text(TrainingDays.names[d - 1].capitalizedFirst).font(.cardTitle).foregroundStyle(Theme.text)
                                Text(spoken(d)).font(.detail).foregroundStyle(Theme.muted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.coachPressable)
                    }
                }
                .card()
                if d == day { verdict.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, Space.s) }
            }
        }
    }

    // MARK: Le jour choisi

    private var choices: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(TrainingDays.names[day - 1].capitalizedFirst).font(.cardTitle).foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            if days.classDays.contains(day) {
                Text(classText).font(.text).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Changer le cours") { sheet = .disciplines }.buttonStyle(.coachQuiet())
            } else {
                SegmentedChoice("Ce jour-là", selection: Binding(get: { days.level(day) }, set: { level in
                    withAnimation(motion) { days.set(level, on: day) }
                }), options: YourDays.Level.allCases.map { ($0, $0.label) })
                let places = days.places(day)
                if !places.isEmpty {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.s))
                    layout { ForEach(places, id: \.self) { place($0) } }
                }
                if days.level(day) == .calm {
                    Text("Jamais de séance rapide ce jour-là.").font(.detail).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? nil : Theme.dayCardHeight, alignment: .topLeading)
    }

    private func place(_ place: YourDays.Place) -> some View {
        let on = days.has(place, on: day)
        return Button { withAnimation(motion) { days.toggle(place, on: day) } } label: {
            HStack(spacing: Space.s) {
                SportSymbol(place == .gym ? .strength : .stairs)
                Text(place == .gym ? "Salle" : "Escaliers").font(on ? .detailStrong : .detail)
                if on {
                    Image(systemName: "checkmark").font(Theme.controlMarkFont).foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, minHeight: Theme.quietButtonHeight)
            .selectableStyle(isOn: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var classText: String {
        guard let time = planner.settings.choice(for: .martialCross)?.classTime else { return "Ton cours de martial cross." }
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return "Ton cours de martial cross." }
        return "Ton cours de martial cross, à \(parts[0]) h\(parts[1] == 0 ? "" : String(format: " %02d", parts[1]))."
    }

    private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.2) }

    private func choose(_ d: Int) { withAnimation(motion) { day = d } }

    /// « 5 séances par semaine, dès aujourd'hui. »
    private func count(_ s: PlanSettings) -> String {
        let n = planner.sessionsPerWeek(s)
        return "\(n) séance\(n > 1 ? "s" : "") par semaine, \(planner.effectStart())."
            + (s.effectiveTrainingDays.count == 7 ? " Je garde un jour de repos." : "")
    }

    private func apply() {
        guard !working else { return }
        working = true
        errorMessage = nil
        let chosen = days
        Task {
            errorMessage = await applyChange(store: store) { planner, plan, done, now in
                try planner.change(to: chosen.applied(to: planner.settings), plan: plan, done: done, today: now)
            }
            working = false
            if errorMessage == nil { dismiss() }
        }
    }
}

/// Pointe entre la carte et le jour choisi.
private struct DayPointer: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.closeSubpath()
        }
    }
}
