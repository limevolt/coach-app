// PlanEditView.swift — page « Modifier le plan » (#46, maquette « Coach — modifier le plan (#46) », validée le
// 12/12/2026). Tous les réglages du plan au même endroit, une ligne par réglage, chacune avec sa feuille :
// l'effet, puis « Appliquer ». Ouverte depuis l'écran Plan et depuis Réglages › Mon plan.
// « Mes objectifs » arrivera avec #177.

import SwiftUI

struct PlanEditView: View {
    let planner: PlanChangePlanner
    @Environment(PlanStore.self) private var store
    @State private var sheet: PlanChangeSheetKind?
    /// Réglages relus après chaque changement (la page reste ouverte).
    @State private var fresh: PlanChangePlanner?

    private var current: PlanChangePlanner { fresh ?? planner }
    private var isOver: Bool { current.effectWeek(today: .now) == nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                Text("Modifier le plan")
                    .font(.screenTitle)
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                rows([
                    line("Disciplines", value: "", types: current.settings.modules.map(\.module.sessionType),
                         a11yValue: current.settings.modules.map(\.module.label).joined(separator: ", "),
                         kind: .disciplines, id: "reglage-disciplines"),
                    line("Intensité", value: current.intensityValue, kind: .intensity, id: "reglage-intensite"),
                    line("Matériel", value: current.equipmentValue, kind: .equipment, id: "reglage-materiel"),
                ])
                rows([
                    line("Jours", value: current.daysValue, kind: .days, id: "reglage-jours"),
                    current.needsGymDays
                        ? line("Jours de salle", value: current.gymDaysValue, kind: .gymDays, id: "reglage-salle") : nil,
                    line("Durée des séances", value: current.durationValue, kind: .duration, id: "reglage-duree"),
                ])
                rows([recalcLine])
            }
            .padding(.horizontal, Theme.screenMargin)
            .padding(.top, Space.s)
            .padding(.bottom, Space.xl)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.plan?.key) { fresh = await store.planChangePlanner() }
        .planChangeSheet($sheet, planner: current, store: store)
    }

    /// Un bloc de lignes, séparateur au-dessus ; la dernière ligne sans séparateur.
    private func rows(_ lines: [Line?]) -> some View {
        let shown = lines.compactMap { $0 }
        return VStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, l in
                Button { sheet = l.kind } label: {
                    PlanLine(title: l.title, trailing: isOver ? "Plan terminé" : l.value,
                             showsSeparator: index < shown.count - 1, tag: isOver ? nil : l.tag,
                             enabled: !isOver && l.enabled, types: isOver ? [] : l.types)
                }
                .buttonStyle(.plain)
                .disabled(isOver || !l.enabled)
                .accessibilityLabel(l.a11yLabel ?? l.title)
                .accessibilityValue(isOver ? "Plan terminé" : (l.a11yValue ?? l.value))
                .accessibilityIdentifier(l.id)
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: 1) }
    }

    private struct Line {
        var title: String
        var value: String
        var types: [SessionType] = []
        var tag: String?
        var enabled = true
        var a11yLabel: String?
        var a11yValue: String?
        var kind: PlanChangeSheetKind
        var id: String
    }

    private func line(_ title: String, value: String, types: [SessionType] = [], a11yValue: String? = nil,
                      kind: PlanChangeSheetKind, id: String) -> Line {
        Line(title: title, value: value, types: types, a11yValue: a11yValue, kind: kind, id: id)
    }

    private var recalcLine: Line {
        let r = current.recalcLine(store: store)
        return Line(title: "Recalculer le plan", value: r.value, tag: r.tag, enabled: r.enabled,
                    a11yLabel: r.accessibilityLabel, a11yValue: "", kind: .recalc, id: "reglage-recalculer")
    }
}

// MARK: - Valeurs des lignes

extension PlanChangePlanner {
    /// « Maison 2 · Salle 5 » : nombre d'équipements cochés.
    var equipmentValue: String {
        "Maison \(profile.homeEquipment.count) · Salle \(profile.gymEquipment.count)"
    }

    /// « Ma Je », ou « Aucun ».
    var gymDaysValue: String {
        let days = settings.gymDays.intersection(settings.effectiveTrainingDays)
        return days.isEmpty ? "Aucun" : days.sorted().map { DayGrid.short[$0 - 1] }.joined(separator: " ")
    }

    /// « 1 h », ou « 1 h · longue 1 h 30 » avec la course.
    var durationValue: String {
        let base = PlanDiff.minutesText(settings.sessionMinutes)
        guard settings.choice(for: .run) != nil else { return base }
        return base + " · longue " + PlanDiff.minutesText(settings.defaultLongRunMinutes)
    }

    /// Résumé du plan sous « Modifier le plan » : l'objectif et le temps qui reste, sinon le nom du plan.
    func objectiveSummary(today: Date = .now) -> String {
        guard case .event(let name, _) = settings.objective, let event = settings.objective.eventDate else {
            return settings.name
        }
        let title = name.trimmingCharacters(in: .whitespaces).isEmpty ? settings.name : name
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: today), to: event).day ?? 0
        guard days > 0 else { return title }
        let weeks = days / 7
        return title + " · " + (weeks >= 1 ? "dans \(weeks) sem." : "dans \(days) j")
    }

    /// « dès aujourd'hui », ou « dès le début du plan » s'il n'a pas commencé.
    func effectStart(today: Date = .now) -> String {
        hasStarted(today: today) ? "dès aujourd'hui" : "dès le début du plan"
    }
}

// MARK: - Feuilles Disciplines, Matériel, Durée, Jours de salle

/// Les feuilles reprennent les étapes de l'assistant (`DisciplinesStep`, `EquipmentStep`, `SessionDurationFields`,
/// `DayGrid`) sur un brouillon rempli avec le plan en cours ; « Appliquer » recalcule dès aujourd'hui.
struct DraftPlanSheet: View {
    enum Kind { case disciplines, equipment, duration, gymDays }

    let kind: Kind
    let planner: PlanChangePlanner
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PlanDraft
    @State private var working = false
    @State private var errorMessage: String?

    init(kind: Kind, planner: PlanChangePlanner) {
        self.kind = kind
        self.planner = planner
        _draft = State(initialValue: PlanDraft(previous: planner.settings, profile: planner.profile))
    }

    private var title: String {
        switch kind {
        case .disciplines: return "Disciplines"
        case .equipment: return "Matériel"
        case .duration: return "Durée des séances"
        case .gymDays: return "Jours de salle"
        }
    }

    private var newSettings: PlanSettings {
        let gym = draft.gymDays
        switch kind {
        case .disciplines:
            var s = planner.settingsWith(modules: draft.settings().modules)
            s.gymDays = gym.intersection(s.effectiveTrainingDays)
            return s
        case .equipment, .gymDays:
            return planner.settingsWith(gymDays: gym)
        case .duration:
            return planner.settingsWith(sessionMinutes: draft.sessionMinutes, longRunMinutes: draft.longRunMinutes)
        }
    }

    private var newProfile: AthleteProfile? { kind == .equipment ? draft.profile : nil }
    private var changed: Bool { newSettings != planner.settings || (newProfile.map { $0 != planner.profile } ?? false) }
    private var issue: PlanSettingsIssue? { planner.issues(for: newSettings, profile: newProfile).first }
    private var isOver: Bool { planner.effectWeek(today: .now) == nil }

    var body: some View {
        PlanChangeSheet(title: title, canApply: changed && issue == nil && !isOver, working: working,
                        errorMessage: errorMessage, apply: apply) {
            content.disabled(working)
            if isOver {
                InfoLine(text: "Le plan est terminé.")
            } else if let issue {
                InfoLine(text: issue.message, isAlert: true)
            } else {
                InfoLine(text: effectText)
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch kind {
        case .disciplines:
            DisciplinesStep(draft: draft, showsPrincipal: false)
            // Une discipline qui demande la salle sans jour de salle : on le choisit ici, sans changer de feuille.
            if draft.missingGymDay && !draft.trainingDays.isEmpty {
                WizardSection(title: "Jours à la salle") {
                    DayGrid(selection: $draft.gymDays, days: draft.trainingDays.sorted())
                }
            }
        case .equipment:
            EquipmentStep(draft: draft)
        case .duration:
            SessionDurationFields(draft: draft)
        case .gymDays:
            DayGrid(selection: $draft.gymDays, days: draft.trainingDays.sorted())
                .sensoryFeedback(.selection, trigger: draft.gymDays)
        }
    }

    /// Ce que le changement fait, en une phrase.
    private var effectText: String {
        let start = planner.effectStart()
        switch kind {
        case .disciplines:
            let parts = planner.sessionsPerModule(newSettings).map { "\($0.module.label.lowercased()) \($0.count)" }
            return "Par semaine : \(parts.joined(separator: ", ")). " + start.capitalizedFirst + " pour les séances qui restent."
        case .equipment:
            return "Le coach ne propose que des exercices faisables avec ce matériel, \(start)."
        case .duration:
            let s = newSettings
            var text = "Séances d'environ \(PlanDiff.minutesText(s.sessionMinutes))"
            if s.choice(for: .run) != nil {
                text += ", sortie longue jusqu'à \(PlanDiff.minutesText(s.defaultLongRunMinutes))"
            }
            return text + ", \(start). Les séances faites ne bougent pas."
        case .gymDays:
            let s = newSettings
            guard !s.gymDays.isEmpty else { return "Pas de salle : le renfo se fait à la maison, \(start)." }
            let martial = s.choice(for: .martialCross)?.hasSolo == true
            let gymStrength = s.choice(for: .strength)?.variants.contains(.gym) == true
            let what = martial && gymStrength ? "Martial cross et renfo en salle" : (martial ? "Martial cross" : "Renfo en salle")
            return "\(what) ces jours-là, \(start). Les séances faites ne bougent pas."
        }
    }

    private func apply() {
        guard !working else { return }
        working = true
        errorMessage = nil
        let settings = newSettings
        let profile = newProfile
        Task {
            errorMessage = await applyChange(store: store) { planner, plan, done, now in
                try planner.change(to: settings, profile: profile, plan: plan, done: done, today: now)
            }
            working = false
            if errorMessage == nil { dismiss() }
        }
    }
}

private extension String {
    /// « dès aujourd'hui » → « Dès aujourd'hui ».
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
