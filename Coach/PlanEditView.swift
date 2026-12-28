// PlanEditView.swift — page « Modifier le plan » (#46, maquette « Coach — modifier le plan (#46) », validée le
// 12/12/2026). Tous les réglages du plan au même endroit, une ligne par réglage, chacune avec sa feuille :
// l'effet, puis « Appliquer ». Ouverte depuis l'écran Plan et depuis Réglages › Mon plan.
// En haut, l'objectif du plan (#177, lot 1) : sa carte ouvre la feuille « Objectif ».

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
                // Objectif daté (#177) : ce que demande l'épreuve fixe les priorités du coach.
                if current.settings.objective.eventDate != nil && !isOver {
                    EventGoalCard(settings: current.settings) { sheet = .goal }
                }
                rows([
                    line("Disciplines", value: "", types: current.settings.modules.map(\.module.sessionType),
                         a11yValue: current.settings.modules.map(\.module.label).joined(separator: ", "),
                         kind: .disciplines, id: "reglage-disciplines"),
                    line("Intensité", value: current.intensityValue, kind: .intensity, id: "reglage-intensite"),
                    line("Garde-fous", value: current.settings.lightGuards ? "Allégés" : "Activés", kind: .guards, id: "reglage-garde-fous"),
                    line("Matériel", value: current.equipmentValue, kind: .equipment, id: "reglage-materiel"),
                ])
                rows([
                    line("Jours", value: current.daysValue, kind: .days, id: "reglage-jours"),
                    current.needsGymDays
                        ? line("Jours de salle", value: current.gymDaysValue, kind: .gymDays, id: "reglage-salle") : nil,
                    line("Durée des séances", value: current.durationValue, kind: .duration, id: "reglage-duree"),
                ])
                if !isOver {
                    RestDayMiniToggle(isOn: Binding(get: { store.restDayMiniOn }, set: { store.setRestDayMini($0) }))
                        .accessibilityIdentifier("reglage-mini-seances")
                }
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
        .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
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
        let days = settings.usableGymDays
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
/// Seul ce que la feuille change est appliqué, sur les réglages et le profil relus au moment d'appliquer.
struct DraftPlanSheet: View {
    enum Kind { case disciplines, equipment, duration, gymDays }

    let kind: Kind
    let planner: PlanChangePlanner
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PlanDraft
    @State private var working = false
    @State private var errorMessage: String?
    /// Grille des jours de salle ou escaliers apparus dans la feuille Disciplines : ils restent visibles.
    @State private var showsGymDays = false
    @State private var showsStairs = false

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

    /// Ce que la feuille change, à reporter sur des réglages et un profil relus.
    private struct Edit {
        var modules: [ModuleChoice]?
        var gymDays: Set<Int>?
        var sessionMinutes: Int?
        var longRunMinutes: Int??
        var home: Set<Equipment>?
        var gym: Set<Equipment>?
        var staircases: [Staircase]?
        var spared: Set<BodyZone>?
        var age: AgeBand??

        func settings(_ p: PlanChangePlanner) -> PlanSettings {
            var s = modules.map { p.settingsWith(modules: $0) } ?? p.settings
            if let sessionMinutes { s.sessionMinutes = sessionMinutes }
            if let longRunMinutes {
                s.longRunMinutes = s.choice(for: .run) == nil ? nil : longRunMinutes.map { max($0, s.sessionMinutes) }
            }
            if let gymDays { s.gymDays = gymDays }
            s.gymDays = s.gymDays.intersection(s.effectiveTrainingDays)
            return s
        }

        func profile(_ p: PlanChangePlanner) -> AthleteProfile? {
            guard home != nil || gym != nil || staircases != nil || spared != nil || age != nil else { return nil }
            var profile = p.profile
            if let home { profile.homeEquipment = home }
            if let gym { profile.gymEquipment = gym }
            if let staircases { profile.staircases = staircases }
            if let spared { profile.sparedZones = spared }
            if let age { profile.changeAge(to: age, today: Day.key(.now)) }
            return profile
        }
    }

    private var edit: Edit {
        let original = planner.profile
        var e = Edit()
        let p = draft.profile
        if p.homeEquipment != original.homeEquipment { e.home = p.homeEquipment }
        if p.gymEquipment != original.gymEquipment { e.gym = p.gymEquipment }
        if p.staircases != original.staircases { e.staircases = p.staircases }
        if p.sparedZones != original.sparedZones { e.spared = p.sparedZones }
        if p.ageBand != original.ageBand { e.age = .some(p.ageBand) }
        switch kind {
        case .disciplines:
            e.modules = draft.settings().modules
            if draft.gymDays != planner.settings.gymDays { e.gymDays = draft.gymDays }
        case .equipment, .gymDays:
            if draft.gymDays != planner.settings.gymDays { e.gymDays = draft.gymDays }
        case .duration:
            e.sessionMinutes = draft.sessionMinutes
            e.longRunMinutes = .some(draft.longRunMinutes)
        }
        return e
    }

    var body: some View {
        let e = edit
        let settings = e.settings(planner)
        let profile = e.profile(planner)
        let changed = settings != planner.settings || profile != nil
        let issue = planner.issues(for: settings, profile: profile).first
        let isOver = planner.effectWeek(today: .now) == nil
        PlanChangeSheet(title: title, canApply: changed && issue == nil && !isOver, working: working,
                        errorMessage: errorMessage, apply: apply) {
            content.disabled(working)
            if isOver {
                InfoLine(text: "Le plan est terminé.")
            } else if let issue {
                InfoLine(text: issue.message, isAlert: true)
            } else {
                InfoLine(text: effectText(settings))
            }
        }
        .onChange(of: draft.missingGymDay, initial: true) { _, missing in if missing { showsGymDays = true } }
        .onChange(of: draft.usesStairs, initial: true) { _, stairs in
            if stairs && !draft.profile.staircases.contains(where: \.isValid) { showsStairs = true }
        }
    }

    @ViewBuilder private var content: some View {
        switch kind {
        case .disciplines:
            DisciplinesStep(draft: draft, showsPrincipal: false)
            // Ce qu'une discipline ajoutée demande, sans changer de feuille : jours de salle, escaliers.
            if showsGymDays && draft.needsGymDays && !draft.gymDayChoices.isEmpty {
                WizardSection(title: "Jours à la salle") {
                    DayGrid(selection: $draft.gymDays, days: draft.gymDayChoices)
                }
            }
            if showsStairs && draft.usesStairs { StaircasesSection(draft: draft) }
        case .equipment:
            EquipmentStep(draft: draft)
        case .duration:
            SessionDurationFields(draft: draft)
        case .gymDays:
            DayGrid(selection: $draft.gymDays, days: draft.gymDayChoices)
                .sensoryFeedback(.selection, trigger: draft.gymDays)
        }
    }

    /// Ce que le changement fait, en une phrase.
    private func effectText(_ s: PlanSettings) -> String {
        let start = planner.effectStart()
        switch kind {
        case .disciplines:
            let parts = planner.sessionsPerModule(s).map { "\($0.module.label.lowercased()) \($0.count)" }
            return "Par semaine : \(parts.joined(separator: ", ")). " + start.capitalizedFirst + " pour les séances qui restent."
        case .equipment:
            if draft.profile.ageBand != planner.profile.ageBand {
                return "Le coach recalcule les séances à venir avec ce matériel et ton âge, \(start)."
            }
            return "Le coach ne propose que des exercices faisables avec ce matériel, \(start)."
        case .duration:
            var text = "Séances d'environ \(PlanDiff.minutesText(s.sessionMinutes))"
            if s.choice(for: .run) != nil {
                text += ", sortie longue jusqu'à \(PlanDiff.minutesText(s.defaultLongRunMinutes))"
            }
            // Plus long : atteint par paliers (#196).
            let thisMonday = PlanCalendar.string(PlanCalendar.monday(of: .now))
            let before = planner.settings.ramp?.sessionMinutes(on: thisMonday, target: planner.settings.sessionMinutes)
                ?? planner.settings.sessionMinutes
            let weeks = PlanRamp(monday: thisMonday, sessionMinutesBefore: before).weeksToReach(s.sessionMinutes)
            // Plan pas encore commencé : la durée visée vaut dès sa première semaine, sans paliers.
            guard PlanCalendar.string(.now) >= planner.settings.startDate else {
                return text + ", dès la première semaine du plan."
            }
            let deferred = s.sessionMinutes > before && planner.firstStepDeferred(newSettings: s, plan: store.plan, today: .now)
            if weeks > 1 {
                let from = deferred ? "à partir de lundi" : "dès cette semaine"
                return text + ", atteint en \(weeks) semaines \(from) : le coach monte progressivement."
            }
            return text + ", \(deferred ? "dès lundi" : start). Les séances faites ne bougent pas."
        case .gymDays:
            let martial = s.choice(for: .martialCross)?.hasSolo == true
            let gymStrength = s.choice(for: .strength)?.variants.contains(.gym) == true
            guard !s.gymDays.isEmpty else {
                return martial ? "Pas de salle : martial cross et renfo à la maison, \(start)."
                               : "Pas de salle : le renfo se fait à la maison, \(start)."
            }
            let what = martial && gymStrength ? "Martial cross et renfo en salle" : (martial ? "Martial cross" : "Renfo en salle")
            return "\(what) ces jours-là, \(start). Les séances faites ne bougent pas."
        }
    }

    private func apply() {
        guard !working else { return }
        working = true
        errorMessage = nil
        let e = edit
        Task {
            errorMessage = await applyChange(store: store) { planner, plan, done, now in
                try planner.change(to: e.settings(planner), profile: e.profile(planner), plan: plan, done: done, today: now)
            }
            working = false
            if errorMessage == nil { dismiss() }
        }
    }
}

extension String {
    /// « dès aujourd'hui » → « Dès aujourd'hui ».
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
