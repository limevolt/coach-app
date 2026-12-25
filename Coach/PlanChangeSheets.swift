// PlanChangeSheets.swift — changer un plan en cours depuis Plan › « Réglages du plan » ou l'onglet Réglages (#46).
// Intensité (#123, maquette « Coach — intensité du plan (#57) ») et jours (#122, maquette « Coach — changer ses
// jours d'entraînement (#122) », validée le 26/11/2026). Effet dès aujourd'hui : le moteur recompose les séances
// qui restent ; le passé et les séances faites ne bougent pas.

import SwiftUI

// MARK: - Cadre commun

/// Feuille « Annuler / titre / Appliquer » : le contenu défile, « Appliquer » reste en bas à portée de pouce.
/// Pendant le calcul : chargement dans le bouton, fermeture bloquée.
struct PlanChangeSheet<Content: View>: View {
    let title: String
    let canApply: Bool
    let working: Bool
    let errorMessage: String?
    let apply: () -> Void
    /// Titre du bouton du bas, et texte à côté de l'indicateur pendant le travail (sinon l'indicateur seul).
    var actionTitle = "Appliquer"
    var workingTitle: String?
    /// Faux : pas de « Annuler » (restauration en cours ou terminée, #238).
    var canCancel = true
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                    content
                    if let errorMessage {
                        Text(errorMessage).font(.detail).foregroundStyle(Theme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, Theme.screenMargin)
                .padding(.top, Space.s)
                .padding(.bottom, Theme.blockSpacing)
            }
            // Feuille sur fond de carte (maquettes validées).
            .background(Theme.card.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                BottomBar(fill: Theme.card) {
                    Button(action: apply) {
                        if working {
                            HStack(spacing: Space.s) {
                                ProgressView().tint(Theme.accentDark)
                                if let workingTitle { Text(workingTitle) }
                            }
                        } else {
                            Text(actionTitle)
                        }
                    }
                    .buttonStyle(.coachPrimary(enabled: canApply && !working))
                    .disabled(!canApply || working)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if canCancel {
                        Button(action: { dismiss() }) {
                            Text("Annuler").font(.text).foregroundStyle(Theme.text)
                        }
                        .disabled(working)
                    }
                }
            }
            .interactiveDismissDisabled(working || !canCancel)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        // Toute la feuille sur le fond de carte, sans bande grise système sur les côtés (conformité #191).
        .presentationBackground(Theme.card)
    }
}

/// Une ligne d'information grise avec son icône (ou d'alerte, en orange).
struct InfoLine: View {
    let text: String
    var isAlert = false

    var body: some View {
        Label {
            Text(text).font(.detail).foregroundStyle(isAlert ? Theme.danger : Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: isAlert ? "exclamationmark.circle" : "info.circle").font(.detail)
                .foregroundStyle(isAlert ? Theme.danger : Theme.muted)
        }
    }
}

/// Calcule le changement en arrière-plan avec des réglages relus maintenant, puis l'enregistre.
@MainActor
func applyChange(store: PlanStore,
                 _ make: @escaping @Sendable (PlanChangePlanner, TrainingPlan, Set<String>, Date) throws -> PlanChangeResult)
    async -> String? {
    if case .failure(let failure) = await applyChangeResult(store: store, make) { return failure.message }
    return nil
}

/// Changement enregistré : le plan d'avant (celui passé au calcul) et le résultat du calcul, avec ses séances gardées.
struct AppliedPlanChange {
    var before: TrainingPlan
    var result: PlanChangeResult
}

/// Message à afficher quand le changement n'a pas pu être enregistré.
struct PlanChangeFailure: Error {
    var message: String
}

/// Comme `applyChange`, mais rend aussi le plan d'avant et le résultat (écran « Plan recalculé »).
@MainActor
func applyChangeResult(store: PlanStore,
                       _ make: @escaping @Sendable (PlanChangePlanner, TrainingPlan, Set<String>, Date) throws -> PlanChangeResult)
    async -> Result<AppliedPlanChange, PlanChangeFailure> {
    // Réglages, profil et mémoire relus maintenant (ils ont pu changer depuis l'ouverture de l'écran).
    guard store.plan != nil, let planner = await store.planChangePlanner() else {
        return .failure(PlanChangeFailure(message: planChangeMessage(for: PlanChangeError.notCoachPlan)))
    }
    return await applyChangeResult(store: store, planner: planner, make)
}

/// Séance faite arrivée pendant le calcul (journal de la montre, Santé) : nombre de calculs avant d'abandonner.
let planChangeAttempts = 3

/// Comme `applyChangeResult(store:planner:_:)`, avec seulement le message d'erreur.
@MainActor
func applyChange(store: PlanStore, planner: PlanChangePlanner,
                 _ make: @escaping @Sendable (PlanChangePlanner, TrainingPlan, Set<String>, Date) throws -> PlanChangeResult)
    async -> String? {
    if case .failure(let failure) = await applyChangeResult(store: store, planner: planner, make) {
        return failure.message
    }
    return nil
}

/// Le calcul, puis l'enregistrement si rien n'a bougé entre-temps. Les séances faites sont relues au moment
/// d'appliquer : une séance qui vient d'être faite n'est jamais régénérée, le calcul est refait avec elle (#200).
@MainActor
func applyChangeResult(store: PlanStore, planner: PlanChangePlanner,
                       _ make: @escaping @Sendable (PlanChangePlanner, TrainingPlan, Set<String>, Date) throws -> PlanChangeResult)
    async -> Result<AppliedPlanChange, PlanChangeFailure> {
    let updated = PlanChangeFailure(message: "Le plan vient d'être mis à jour. Réessaie.")
    guard let plan = store.plan else {
        return .failure(PlanChangeFailure(message: planChangeMessage(for: PlanChangeError.notCoachPlan)))
    }
    for _ in 0..<planChangeAttempts {
        let done = store.doneSessionIds
        let now = Date.now
        let computed = await Task.detached(priority: .userInitiated) {
            Result { try make(planner, plan, done, now) }
        }.value
        // Le plan a changé pendant le calcul (adaptation du coach, synchro) : on ne l'écrase pas.
        guard store.plan == plan else { return .failure(updated) }
        // Une séance vient d'être faite : on recalcule avec elle plutôt que d'écrire.
        guard store.doneSessionIds == done else { continue }
        do {
            let result = try computed.get()
            try await store.applyPlanChange(result)
            return .success(AppliedPlanChange(before: plan, result: result))
        } catch {
            return .failure(PlanChangeFailure(message: planChangeMessage(for: error)))
        }
    }
    return .failure(updated)
}

func planChangeMessage(for error: Error) -> String {
    let generic = "Le coach n'a pas réussi à recalculer le plan. Réessaie."
    guard let error = error as? PlanChangeError else { return generic }
    switch error {
    case .notCoachPlan: return "Ce plan n'a pas été créé par le coach de l'app : il ne se change pas ici."
    case .notAllowed: return "Ce changement n'est plus possible. Ferme et rouvre cette page."
    case .invalidSettings(let issues): return issues.first?.message ?? "Réglages du plan incomplets."
    case .invalidPlan: return generic
    case .profileUnreadable: return "Ton profil n'a pas pu être lu : réessaie après avoir déverrouillé l'iPhone."
    }
}

// MARK: - Intensité

struct IntensitySheet: View {
    let planner: PlanChangePlanner
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var choice: PlanIntensity
    @State private var working = false
    @State private var errorMessage: String?
    /// Aujourd'hui, figé à l'ouverture : les choix ne bougent pas sous les yeux.
    private let today = Date.now

    init(planner: PlanChangePlanner) {
        self.planner = planner
        _choice = State(initialValue: planner.settings.currentIntensity)
    }

    private var current: PlanIntensity { planner.settings.currentIntensity }

    var body: some View {
        PlanChangeSheet(title: "Intensité du plan", canApply: choice != current, working: working,
                        errorMessage: errorMessage, apply: apply) {
            VStack(spacing: 0) {
                ForEach(PlanIntensity.allCases, id: \.self) { level in
                    if level != PlanIntensity.allCases.first { Divider().overlay(Theme.separator) }
                    let option = planner.option(for: level, today: today)
                    let available = option == .allowed || option == .current
                    RadioRow(title: level.label, detail: reason(option) ?? level.summary, isOn: choice == level,
                             tag: level == current ? "Actuel" : nil, bars: level.level,
                             note: choice == level ? planner.note(for: level, today: today) : nil,
                             enabled: available && !working) {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { choice = level }
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: choice)
            InfoLine(text: planner.effectText(today: today))
        }
    }

    /// Pourquoi un niveau est grisé (à la place de sa description).
    private func reason(_ option: IntensityOption) -> String? {
        switch option {
        case .tooHigh: return "Un cran à la fois depuis le niveau de la semaine dernière."
        case .endOfPlan: return "Pas de hausse pendant l'affûtage : les dernières semaines préparent la course."
        case .planOver: return "Le plan est terminé."
        case .tooSoon(let weeks):
            return weeks > 1 ? "Un cran à la fois : encore \(weeks) semaines en \(current.label) avant de monter."
                             : "Un cran à la fois : encore une semaine en \(current.label) avant de monter."
        case .current, .allowed: return nil
        }
    }

    private func apply() {
        guard !working else { return }
        working = true
        errorMessage = nil
        let level = choice
        Task {
            errorMessage = await applyChange(store: store) { planner, plan, done, now in
                try planner.change(to: level, plan: plan, done: done, today: now)
            }
            working = false
            if errorMessage == nil { dismiss() }
        }
    }
}

// MARK: - Jours d'entraînement

struct TrainingDaysSheet: View {
    let planner: PlanChangePlanner
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var days: Set<Int>
    @State private var working = false
    @State private var errorMessage: String?

    init(planner: PlanChangePlanner) {
        self.planner = planner
        _days = State(initialValue: planner.settings.effectiveTrainingDays)
    }

    private var issue: PlanSettingsIssue? { planner.issues(forDays: days).first }
    private var isOver: Bool { planner.effectWeek(today: .now) == nil }
    private var changed: Bool { planner.settingsWith(days: days).effectiveTrainingDays != planner.settings.effectiveTrainingDays }

    var body: some View {
        PlanChangeSheet(title: "Jours d'entraînement", canApply: changed && issue == nil && !isOver, working: working,
                        errorMessage: errorMessage, apply: apply) {
            DayGrid(selection: $days)
                .disabled(working)
                .sensoryFeedback(.selection, trigger: days)
            if isOver {
                InfoLine(text: "Le plan est terminé.")
            } else if let issue {
                InfoLine(text: issue.message, isAlert: true)
            } else {
                InfoLine(text: summary)
            }
        }
    }

    /// « 5 séances par semaine, dès aujourd'hui. Les séances faites ne bougent pas. »
    private var summary: String {
        let n = planner.sessionsPerWeek(days: days)
        let count = n == 1 ? "1 séance par semaine" : "\(n) séances par semaine"
        let rest = days.count == 7 ? " Un jour de repos complet est gardé." : ""
        // Un jour de salle retiré des jours d'entraînement n'est plus un jour de salle (#194).
        let lostGym = planner.settings.gymDays.intersection(planner.settings.effectiveTrainingDays)
            .subtracting(planner.settingsWith(days: days).effectiveTrainingDays).sorted()
        let gym = lostGym.isEmpty ? "" : (lostGym.count == 1
            ? " Le \(TrainingDays.names[lostGym[0] - 1]) n'est plus un jour de salle."
            : " " + lostGym.map { TrainingDays.names[$0 - 1] }.joined(separator: " et ").capitalizedFirst
                + " ne sont plus des jours de salle.")
        return planner.hasStarted(today: .now)
            ? "\(count), dès aujourd'hui. Les séances faites ne bougent pas.\(rest)\(gym)"
            : "\(count), dès le début du plan.\(rest)\(gym)"
    }

    private func apply() {
        guard !working else { return }
        working = true
        errorMessage = nil
        let chosen = days
        Task {
            errorMessage = await applyChange(store: store) { planner, plan, done, now in
                try planner.change(days: chosen, plan: plan, done: done, today: now)
            }
            working = false
            if errorMessage == nil { dismiss() }
        }
    }
}

// MARK: - Valeurs des lignes « Jours » et « Intensité »

extension PlanChangePlanner {
    /// « Lu Ma Je Sa », ou « Tous les jours ».
    var daysValue: String {
        let days = settings.effectiveTrainingDays
        if days.count == 7 { return "Tous les jours" }
        return days.sorted().map { DayGrid.short[$0 - 1] }.joined(separator: " ")
    }

    var intensityValue: String { settings.currentIntensity.label }

    /// Le plan a-t-il commencé ?
    func hasStarted(today: Date) -> Bool {
        guard let start = StrictDate.date(settings.startDate) else { return true }
        return PlanCalendar.calendar.startOfDay(for: today) >= start
    }

    /// Phrase sous les niveaux d'intensité.
    func effectText(today: Date) -> String {
        if effectWeek(today: today) == nil { return "Le plan est terminé." }
        return hasStarted(today: today)
            ? "Dès aujourd'hui pour les séances qui restent. Les séances faites ne bougent pas."
            : "Dès le début du plan."
    }
}

/// Feuilles de « Modifier le plan » (#46).
enum PlanChangeSheetKind: String, Identifiable {
    case days, intensity, recalc, disciplines, equipment, duration, gymDays, goal
    var id: String { rawValue }
}

extension View {
    /// Ouvre la feuille choisie sur la page « Modifier le plan » (#46).
    func planChangeSheet(_ kind: Binding<PlanChangeSheetKind?>, planner: PlanChangePlanner?, store: PlanStore) -> some View {
        sheet(item: kind) { kind in
            if let planner {
                switch kind {
                case .days: TrainingDaysSheet(planner: planner).environment(store)
                case .intensity: IntensitySheet(planner: planner).environment(store)
                case .recalc: RecalcPlanSheet(planner: planner).environment(store)
                case .disciplines: DraftPlanSheet(kind: .disciplines, planner: planner).environment(store)
                case .equipment: DraftPlanSheet(kind: .equipment, planner: planner).environment(store)
                case .duration: DraftPlanSheet(kind: .duration, planner: planner).environment(store)
                case .gymDays: DraftPlanSheet(kind: .gymDays, planner: planner).environment(store)
                case .goal: GoalSheet(planner: planner).environment(store)
                }
            }
        }
    }
}

// MARK: - Recalculer le plan (#191)

/// Ligne « Recalculer » : étiquette « Nouveau » si le coach a changé depuis le dernier calcul, grisée quand le plan est fini.
struct RecalcLine {
    var value: String
    var tag: String?
    var enabled: Bool
    var accessibilityLabel: String
}

extension PlanChangePlanner {
    @MainActor func recalcLine(store: PlanStore, today: Date = .now) -> RecalcLine {
        if effectWeek(today: recalcStart(today: today)) == nil {
            return RecalcLine(value: "Plan terminé", tag: nil, enabled: false,
                              accessibilityLabel: "Recalculer le plan, indisponible : plan terminé")
        }
        let news = store.coachHasNews(planId: settings.id)
        return RecalcLine(value: "", tag: news ? "Nouveau" : nil, enabled: true,
                          accessibilityLabel: news ? "Recalculer le plan, nouveautés du coach disponibles"
                                                   : "Recalculer le plan")
    }
}

/// Feuille « Recalculer le plan » (maquette validée le 11/12/2026) : le coach calcule, montre ce qui changerait,
/// et rien ne change avant « Appliquer ». « Annuler » ferme sans rien toucher.
struct RecalcPlanSheet: View {
    let planner: PlanChangePlanner
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var preview: Preview?
    @State private var showStatus = false
    @State private var working = false
    @State private var errorMessage: String?
    @State private var applied = 0

    /// Calcul prêt à appliquer.
    struct Preview {
        var result: PlanChangeResult
        var changes: [SessionChange]
        var upcoming: Int
        /// Le coach a des changements en cours : ils seront remis après le recalcul.
        var readapts: Bool
        /// Séances faites prises en compte par le calcul.
        var done: Set<String>
    }

    /// Le chargement ne s'affiche que si le calcul dure : pas de clignotement.
    private static let statusDelay: Duration = .milliseconds(400)

    var body: some View {
        PlanChangeSheet(title: "Recalculer le plan", canApply: !(preview?.changes.isEmpty ?? true),
                        working: working, errorMessage: nil, apply: apply) {
            if let preview {
                summary(preview)
            } else if showStatus {
                HStack(spacing: Space.m) {
                    ProgressView().tint(Theme.accent)
                    Text("Calcul en cours…").font(.text).foregroundStyle(Theme.muted)
                }
                .frame(minHeight: Theme.rowHeight)
                .accessibilityElement(children: .combine)
            }
            if let errorMessage {
                InfoLine(text: errorMessage, isAlert: true)
            } else if preview?.changes.isEmpty == true {
                InfoLine(text: "Ton plan est déjà à jour avec la dernière version du coach.")
            } else {
                InfoLine(text: "À partir de lundi prochain. Cette semaine et les séances faites ne bougent pas.")
                if preview?.readapts == true {
                    InfoLine(text: "Les ajustements du coach (charge de la semaine, retours) sont remis ensuite.")
                }
            }
        }
        .task {
            switch await makePreview() {
            case .success(let p):
                preview = p
                // Rien à changer : le plan est à jour, l'étiquette « Nouveau » disparaît.
                if p.changes.isEmpty, let id = store.plan?.planId {
                    if let saved = CoachStorage.loadSettings(), p.result.movesStart(from: saved) {
                        // Le nouveau départ (#177) est enregistré : sinon le prochain calcul rattraperait les hausses passées.
                        try? await store.applyPlanChange(p.result)
                    } else {
                        store.markEngineVersion(planId: id)
                    }
                }
            case .failure(let message):
                errorMessage = message
            }
        }
        .task {
            try? await Task.sleep(for: Self.statusDelay)
            showStatus = true
        }
        .sensoryFeedback(.success, trigger: applied)
    }

    @ViewBuilder private func summary(_ preview: Preview) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Eyebrow(text: "Ce qui change").accessibilityAddTraits(.isHeader)
            Text(preview.changes.isEmpty ? "Rien à changer"
                 : "\(preview.changes.count) séance\(preview.changes.count > 1 ? "s" : "") sur \(preview.upcoming) à venir")
                .font(.number)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !preview.changes.isEmpty { SessionChangeList(changes: preview.changes) }
    }

    enum Outcome { case success(Preview), failure(String) }

    /// Calcule en arrière-plan avec le plan, les réglages et les séances faites relus maintenant ; rien n'est enregistré.
    private func makePreview() async -> Outcome {
        guard let plan = store.plan, let fresh = await store.planChangePlanner() else {
            return .failure(planChangeMessage(for: PlanChangeError.notCoachPlan))
        }
        let base = store.planBeforeAdaptations() ?? plan
        let carryFrom = store.planForCarry()
        let done = store.doneSessionIds
        let readapts = store.hasAdaptations
        let now = Date.now
        let runs = store.runsForPlan(now: now)
        let outcome = await Task.detached(priority: .userInitiated) {
            Result { try fresh.recalculateAll(plan: plan, done: done, recentRuns: runs, base: carryFrom, today: now) }
        }.value
        switch outcome {
        case .success(let result):
            let new = store.withoutDaysOff(result).sessions
            let changes = PlanDiff.changes(from: base.sessions, to: new, keptIds: result.keptIds)
            let upcoming = PlanDiff.upcomingCount(old: base.sessions, new: new,
                                                  keptIds: result.keptIds, changes: changes)
            return .success(Preview(result: result, changes: changes, upcoming: upcoming, readapts: readapts, done: done))
        case .failure(let error):
            return .failure(planChangeMessage(for: error))
        }
    }

    private func apply() {
        guard !working, let preview else { return }
        working = true
        errorMessage = nil
        Task {
            // Recalculé au moment d'appliquer (séance faite entre-temps, adaptation du coach) :
            // si le résultat n'est plus celui affiché, on le montre au lieu d'écraser.
            switch await makePreview() {
            // Une séance faite arrivée pendant le calcul : on recalcule plutôt que d'écrire.
            case .success(let fresh) where fresh.changes == preview.changes && fresh.done == store.doneSessionIds:
                do {
                    try await store.applyPlanChange(fresh.result)
                    applied += 1
                    working = false
                    dismiss()
                } catch {
                    errorMessage = planChangeMessage(for: error)
                    working = false
                }
            case .success(let fresh):
                self.preview = fresh
                errorMessage = "Le plan vient d'être mis à jour. Vérifie, puis réessaie."
                working = false
            case .failure(let message):
                errorMessage = message
                working = false
            }
        }
    }
}

/// Séances qui changent : les 3 premières, puis « N autres séances » à déplier (« Recalculer le plan »,
/// « Plan recalculé » de l'objectif).
struct SessionChangeList: View {
    let changes: [SessionChange]

    /// Changements visibles avant « N autres séances ».
    static let firstChanges = 3

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(changes.prefix(Self.firstChanges).enumerated()), id: \.offset) { _, change in
                SessionChangeRow(change: change)
            }
            let rest = Array(changes.dropFirst(Self.firstChanges))
            if !rest.isEmpty {
                DisclosureGroup {
                    VStack(spacing: 0) {
                        ForEach(Array(rest.enumerated()), id: \.offset) { _, change in SessionChangeRow(change: change) }
                    }
                } label: {
                    Text(rest.count > 1 ? "\(rest.count) autres séances" : "1 autre séance")
                        .font(.text).foregroundStyle(Theme.text)
                }
                .disclosureGroupStyle(RowDisclosureStyle())
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
    }
}

/// Une séance qui change : icône et couleur du type, titre, date, et le changement en gris.
struct SessionChangeRow: View {
    let change: SessionChange

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Image(systemName: Theme.icon(for: change.session.type))
                .font(Theme.smallIconFont)
                .foregroundStyle(Theme.color(for: change.session.type))
                .frame(width: Theme.rowIconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.hairline) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) { title; Spacer(minLength: Space.xs); date }
                    VStack(alignment: .leading, spacing: Space.hairline) { title; date }
                }
                Text(change.detail)
                    .font(.detail)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Space.m)
        .frame(minHeight: Theme.rowHeight)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Text(change.session.title).font(.text).foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var date: some View {
        Text(change.session.upcomingLabel()).font(.detail).foregroundStyle(Theme.muted)
    }
}
