// GoalViews.swift — objectif du plan (#177, lot 1) : carte de l'objectif en haut de « Modifier le plan »,
// feuille « Objectif » (uniquement des choix) avec « Ce que le coach en déduit », puis « Plan recalculé ».
// Maquette « Coach — maquette objectifs du plan », validée le 11/12/2026. Lot 1 (décision du 17/12/2026) : un seul
// objectif ; plusieurs objectifs, rôle principal / secondaire, niveau et garde-fou du temps viennent au lot 2.

import SwiftUI

// MARK: - Carte de l'objectif

struct EventGoalCard: View {
    let settings: PlanSettings
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.s) {
                    if let goal = settings.goal {
                        Text(title).font(.number).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(subtitle(goal)).font(.detail).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        if let tag = goal.terrainTag { Chip(text: tag) }
                    } else {
                        Text("Ajoute ton objectif").font(.number).foregroundStyle(Theme.text)
                        Text("Le coach en tire tes séances clés.")
                            .font(.detail).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(Theme.chevronFont)
                    .foregroundStyle(Theme.chevron)
                    .accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.coachPressable)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Modifier l'objectif")
        .accessibilityIdentifier("objectif-du-plan")
    }

    private var title: String { Self.title(settings) }

    /// Nom de l'épreuve s'il est renseigné (et n'est pas le nom par défaut), sinon un titre tiré de l'objectif.
    static func title(_ settings: PlanSettings) -> String {
        if case .event(let name, _) = settings.objective {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty, trimmed != PlanSettings.defaultName { return trimmed }
        }
        return settings.goal?.title ?? settings.name
    }

    /// « 10 avril · dans 18 sem. · finir à l'aise ».
    private func subtitle(_ goal: GoalProfile) -> String {
        var parts: [String] = []
        if let date = settings.objective.eventDate {
            parts.append(date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "fr_FR"))))
            if let weeks = GoalSheet.weeksLine(to: date) { parts.append(weeks) }
        }
        parts.append(goal.ambitionText)
        return parts.joined(separator: " · ")
    }
}

// MARK: - Feuille « Objectif »

struct GoalSheet: View {
    let planner: PlanChangePlanner
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var goal: GoalProfile
    @State private var date: Date
    @State private var showCalendar = false
    @State private var otherKmText: String
    @State private var timeText: String
    @State private var working = false
    @State private var errorMessage: String?
    /// Séances à venir ajustées, une fois l'objectif enregistré (écran « Plan recalculé »).
    @State private var changes: [SessionChange]?

    init(planner: PlanChangePlanner) {
        self.planner = planner
        let goal = planner.settings.goal ?? GoalProfile()
        _goal = State(initialValue: goal)
        _date = State(initialValue: planner.settings.objective.eventDate ?? .now)
        _otherKmText = State(initialValue: goal.otherKm.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "")
        _timeText = State(initialValue: goal.targetSeconds.map(GoalProfile.timeLabel) ?? "")
    }

    private var earliestDate: Date {
        Calendar.current.date(byAdding: .day, value: PlanSettings.minimumDaysBeforeEvent,
                              to: Calendar.current.startOfDay(for: .now)) ?? .now
    }

    /// Borne basse du calendrier : une épreuve déjà à moins de 14 jours garde sa date sélectionnable.
    private var pickerStart: Date {
        min(planner.settings.objective.eventDate.map { Calendar.current.startOfDay(for: $0) } ?? earliestDate, earliestDate)
    }

    /// Objectif tel que saisi (km et temps lus dans les champs).
    private var edited: GoalProfile {
        var g = goal
        g.otherKm = g.distance == .other ? Double(otherKmText.replacingOccurrences(of: ",", with: ".")) : nil
        g.targetSeconds = g.ambition == .targetTime ? GoalProfile.parseTime(timeText) : nil
        if !g.isRace { g.distance = nil; g.otherKm = nil; g.steps = nil }
        if g.effectiveTerrain == nil { g.terrain = nil }
        return g
    }

    /// L'objectif et la date reportés sur des réglages (relus au moment d'appliquer).
    nonisolated private static func settings(_ base: PlanSettings, goal: GoalProfile, date: Date) -> PlanSettings {
        var s = base
        s.goal = goal
        if case .event(let name, _) = s.objective { s.objective = .event(name: name, date: PlanCalendar.string(date)) }
        s.races = s.races.map { $0.checkedNextGoal(goal: PlanCalendar.string(date)) }
        return s
    }

    var body: some View {
        let g = edited
        let settings = Self.settings(planner.settings, goal: g, date: date)
        let issue = planner.issues(for: settings, profile: nil).first
        let changed = settings != planner.settings
        // Nouvelle identité après l'enregistrement : « Plan recalculé » repart du haut de la feuille.
        PlanChangeSheet(title: changes == nil ? "Objectif" : "", canApply: changes != nil || (changed && g.isComplete && issue == nil),
                        working: working, errorMessage: nil, apply: changes == nil ? save : { dismiss() },
                        actionTitle: changes == nil ? "Enregistrer" : "OK", canCancel: changes == nil) {
            if let changes {
                recalculated(changes)
            } else {
                form(g)
                    .disabled(working)
                if let errorMessage {
                    InfoLine(text: errorMessage, isAlert: true)
                } else if let issue {
                    InfoLine(text: issue.message, isAlert: true)
                } else if changed, let conflict = RaceTalk.conflict(in: settings) {
                    InfoLine(text: conflict)
                }
            }
        }
        .id(changes == nil)
    }

    // MARK: Formulaire

    @ViewBuilder private func form(_ g: GoalProfile) -> some View {
        if planner.settings.objective.eventDate != nil {
            WizardSection(title: "Quand") {
                Button { withAnimation(.snappy(duration: 0.25)) { showCalendar.toggle() } } label: {
                    HStack(spacing: Space.m) {
                        Image(systemName: "calendar").foregroundStyle(Theme.muted).accessibilityHidden(true)
                        Text(date.formatted(.dateTime.weekday(.abbreviated).day().month(.wide).year()
                            .locale(Locale(identifier: "fr_FR"))).capitalizedFirst)
                            .foregroundStyle(Theme.text)
                        Spacer(minLength: Space.s)
                        if let weeks = Self.weeksLine(to: date) { Text(weeks).font(.detail).foregroundStyle(Theme.muted) }
                    }
                    .fieldStyle()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(showCalendar ? "Masquer le calendrier" : "Choisir la date")
                if showCalendar {
                    DatePicker("Date de l'épreuve", selection: $date, in: pickerStart..., displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .tint(Theme.accent)
                }
            }
        }
        WizardSection(title: "Disciplines", footer: "Plusieurs choix pour une épreuve mixte.") {
            ChipFlow {
                ForEach(GoalDiscipline.allCases, id: \.self) { d in
                    SelectChip(title: d.label, isOn: goal.disciplines.contains(d)) {
                        if goal.disciplines.contains(d) { goal.disciplines.remove(d) } else { goal.disciplines.insert(d) }
                    }
                }
            }
        }
        if g.isRace {
            WizardSection(title: "Distance") {
                ChipFlow {
                    ForEach(GoalDistance.allCases, id: \.self) { d in
                        SelectChip(title: distanceLabel(d, g), isOn: goal.distance == d) {
                            goal.distance = goal.distance == d ? nil : d
                        }
                    }
                }
                if goal.distance == .other {
                    TextField("Distance en km", text: $otherKmText)
                        .keyboardType(.decimalPad)
                        .fieldStyle()
                        .accessibilityLabel("Distance en kilomètres")
                }
            }
        }
        if g.isRace {
            ReliefQuestion(terrain: $goal.terrain, steps: $goal.steps)
        }
        WizardSection(title: "Ambition") {
            VStack(spacing: Space.m) {
                RadioRow(title: GoalAmbition.comfortable.label, detail: "Le coach garde de la marge.",
                         isOn: goal.ambition == .comfortable) {
                    goal.ambition = .comfortable
                }
                RadioRow(title: GoalAmbition.targetTime.label, detail: "Les séances visent ton temps.",
                         isOn: goal.ambition == .targetTime) {
                    goal.ambition = .targetTime
                }
                if goal.ambition == .targetTime {
                    TextField("Temps visé, par ex. 42:00", text: $timeText)
                        .keyboardType(.numbersAndPunctuation)
                        .fieldStyle()
                        .accessibilityLabel("Temps visé")
                    if !timeText.isEmpty && GoalProfile.parseTime(timeText) == nil {
                        InfoLine(text: "Écris le temps en minutes (42) ou en heures (1:30:00).", isAlert: true)
                            .padding(.top, Space.s)
                    }
                }
            }
        }
        deduction(g)
    }

    private func distanceLabel(_ d: GoalDistance, _ g: GoalProfile) -> String {
        guard d == .other, goal.distance == .other, let km = g.otherKm.flatMap(GoalProfile.validKm) else { return d.label }
        return "Autre · " + km.formatted(.number.precision(.fractionLength(0...1))) + " km"
    }

    /// Encadré « Ce que le coach en déduit », mis à jour à chaque choix.
    private func deduction(_ g: GoalProfile) -> some View {
        let d = g.deduction(modules: planner.settings.modules, hasEventDate: planner.settings.objective.eventDate != nil)
        return VStack(alignment: .leading, spacing: Space.m) {
            Eyebrow(text: "Ce que le coach en déduit")
            if !d.keys.isEmpty { deductionLine("Clés :", d.keys.joined(separator: ", ")) }
            if !d.only.isEmpty { deductionLine("Seulement :", GoalProfile.joined(d.only)) }
            if let advice = d.advice { InfoLine(text: advice) }
            if let end = d.end { deductionLine("Fin du plan :", end) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: Theme.card2)
    }

    private func deductionLine(_ label: String, _ value: String) -> some View {
        (Text(label + " ").foregroundStyle(Theme.muted) + Text(value).foregroundStyle(Theme.text))
            .font(.text)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Plan recalculé

    @ViewBuilder private func recalculated(_ changes: [SessionChange]) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Image(systemName: "checkmark.circle")
                .font(Theme.guidedDoneIcon)
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            Text("Plan recalculé").font(.screenTitle).foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Text(changes.isEmpty ? "Aucune séance à venir ne change."
                 : changes.count == 1 ? "1 séance à venir ajustée" : "\(changes.count) séances à venir ajustées")
                .font(.detail).foregroundStyle(Theme.muted)
        }
        if !changes.isEmpty { SessionChangeList(changes: changes) }
        InfoLine(text: "Les séances faites ne bougent jamais.")
    }

    // MARK: Enregistrer

    private func save() {
        guard !working else { return }
        working = true
        errorMessage = nil
        let goal = edited, date = date
        Task {
            let outcome = await applyChangeResult(store: store) { planner, plan, done, now in
                try planner.change(to: Self.settings(planner.settings, goal: goal, date: date), plan: plan, done: done,
                                   today: now)
            }
            working = false
            switch outcome {
            case .success(let applied):
                // Le plan passé au calcul contre celui qu'il a produit (pas le plan relu, déjà réadapté peut-être).
                let today = PlanCalendar.string(.now)
                changes = PlanDiff.changes(from: applied.before.sessions, to: applied.result.plan.sessions,
                                           keptIds: applied.result.keptIds)
                    .filter { $0.session.date >= today }
            case .failure(let failure):
                errorMessage = failure.message
            }
        }
    }

    /// « dans 18 sem. », « dans 5 j », ou nil une fois la date passée.
    static func weeksLine(to date: Date, today: Date = .now) -> String? {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: today),
                                                   to: Calendar.current.startOfDay(for: date)).day ?? 0
        guard days > 0 else { return nil }
        return days >= 7 ? "dans \(days / 7) sem." : "dans \(days) j"
    }
}

// MARK: - « Ça grimpe comment ? » (page « Objectif de course », validée avec la refonte)

/// Une question, trois reliefs ; les marches sont facultatives.
struct ReliefQuestion: View {
    @Binding var terrain: GoalTerrain?
    @Binding var steps: Int?

    /// Ancien choix « Escaliers » : des côtes, avec des marches.
    private var relief: GoalTerrain? { terrain == .stairs ? .hilly : terrain }
    private var hasSteps: Bool { steps != nil || terrain == .stairs }

    static let choices: [(terrain: GoalTerrain, title: String, symbol: String)] = [
        (.flat, "Plat", "minus"), (.hilly, "Des côtes", "water.waves"), (.mountain, "Ça monte fort", "mountain.2.fill")]

    var body: some View {
        WizardSection(title: "Ça grimpe comment ?") {
            VStack(spacing: Space.s) {
                ForEach(Self.choices, id: \.terrain) { choice in
                    let isOn = relief == choice.terrain
                    Button { choose(choice.terrain) } label: {
                        HStack(spacing: Space.m) {
                            Text(choice.title).font(.number).frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: isOn ? "checkmark" : choice.symbol).font(Theme.iconFont)
                        }
                        .foregroundStyle(isOn ? Theme.onAccent : Theme.text)
                        .padding(.horizontal, Space.l)
                        .frame(minHeight: Theme.primaryButtonHeight)
                        .background(isOn ? Theme.accent : Theme.card2, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.coachPressable)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
                Toggle("Il y a des marches", isOn: Binding(get: { hasSteps }, set: { on in
                    if terrain == .stairs { terrain = .hilly }
                    steps = on ? GoalProfile.stairsFromSteps : nil
                }))
                .toggleStyle(.coach)
                .padding(.top, Space.s)
                if hasSteps {
                    ChipFlow {
                        ForEach(GoalProfile.stepChoices, id: \.self) { n in
                            SelectChip(title: Self.label(n), isOn: (steps ?? GoalProfile.stairsFromSteps) == n) {
                                if terrain == .stairs { terrain = .hilly }
                                steps = n
                            }
                        }
                    }
                }
            }
        }
    }

    private func choose(_ new: GoalTerrain) {
        if terrain == .stairs, steps == nil { steps = GoalProfile.stairsFromSteps }
        terrain = terrain == new ? nil : new
    }

    /// « 300 », « 1 000 et plus »
    static func label(_ n: Int) -> String { n >= 1000 ? "1 000 et plus" : "\(n)" }
}
