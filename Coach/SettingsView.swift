// SettingsView.swift — les Réglages (#289, maquette v6) : « Ton coach » (ses rappels), « Ton entraînement » (une ligne par
// réglage, avec sa valeur), puis ce qui sert rarement. Ouverts depuis l'accueil.

import SwiftUI

struct SettingsView: View {
    /// Ouverts par-dessus l'accueil ou le plan : la flèche ferme.
    var close: (() -> Void)?
    @Environment(PlanStore.self) private var store
    @Environment(\.tabVisible) private var tabVisible
    @Environment(\.openPlanTab) private var openPlanTab
    @Environment(\.openURL) private var openURL
    @State private var confirmReset = false
    @State private var remindersRefused = false
    /// nil = pas encore vérifié ; true = l'accès à Santé a déjà été demandé (#36).
    @State private var healthRequested: Bool?
    /// Plan créé par le coach : ses réglages, avec leurs valeurs (#46).
    @State private var planner: PlanChangePlanner?
    @State private var sheet: PlanChangeSheetKind?
    @State private var lastSaved = Backup.lastSaved
    @AppStorage(TrainingDays.key) private var ownDays = ""

    private enum Page: Hashable { case plan, days, recovery, health, backup, library, rules }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    header
                    coach
                    training
                    more
                    if store.plan != nil { reset }
                    VStack(spacing: Space.xs) {
                        Text("Toutes les données (plan, journaux, santé) restent sur ton iPhone et ta montre.")
                            .font(.detail).foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        AppVersionLabel()
                    }
                }
                .padding(.horizontal, Theme.screenMargin)
                .padding(.top, Space.s)
                .padding(.bottom, Space.xl)
            }
            .background(Theme.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Page.self) { page in
                // La barre revient sur les pages : c'est elle qui porte le retour.
                destination(page).toolbar(.visible, for: .navigationBar)
            }
            .planChangeSheet($sheet, planner: planner, store: store)
            // « Voir mon plan » après une restauration : l'accueil est dessous.
            .environment(\.openPlanTab) { close?(); openPlanTab?() }
            // À chaque retour (#69) : l'assistant du plan a pu demander l'accès entre-temps.
            .task(id: tabVisible) { if tabVisible { healthRequested = await HealthReader().wasAuthorizationRequested() } }
            .task(id: store.plan?.key) { planner = await store.planChangePlanner() }
            .task { await store.refreshRecovery() }
        }
    }

    private var header: some View {
        HStack(spacing: Space.s) {
            if let close {
                Button(action: close) { BarIcon(systemName: "chevron.left") }
                    .accessibilityLabel("Fermer les réglages")
                    .accessibilityIdentifier("fermer-reglages")
            }
            Text("Réglages").font(.screenTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: Ton coach

    /// Rappels du coach (#286) : éteints au départ, un par jour au plus.
    private var coach: some View {
        SettingsBlock("Ton coach") {
            ForEach(CoachReminder.allCases, id: \.self) { reminder in
                SettingsRow { ReminderToggle(reminder: reminder, refused: $remindersRefused) }
            }
            if remindersRefused {
                Button {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                } label: { PlanLine(title: "Autoriser dans les réglages d'iOS", trailing: "") }
                    .buttonStyle(.plain)
            }
        } note: {
            Text(remindersRefused ? "Les notifications de Coach sont bloquées dans iOS."
                 : "Je t'écris une fois par jour au plus. Jamais quand tu as mal ou que tu es fatigué.")
        }
    }

    // MARK: Ton entraînement

    private var training: some View {
        SettingsBlock("Ton entraînement") {
            if let planner, planner.effectWeek(today: .now) != nil {
                change("Tes sports", "", .disciplines, id: "reglages-sports",
                       types: planner.settings.modules.map(\.module.sessionType),
                       spoken: planner.settings.modules.map(\.module.label).joined(separator: ", "))
                change("Ton matériel", planner.equipmentValue, .equipment, id: "reglages-materiel")
                change("Tes jours", planner.daysValue, .days, id: "reglages-jours")
            } else if !isCoachPlan {
                let days = TrainingDays.parse(ownDays)
                line("Tes jours", days.isEmpty ? "À choisir" : days.count == 7 ? "Tous les jours"
                     : days.sorted().map { DayGrid.short[$0 - 1] }.joined(separator: " "), .days)
            }
            if planner != nil { line("Tous les réglages du plan", "", .plan).accessibilityIdentifier("modifier-le-plan-reglages") }
            line("Récupération", recoveryValue, .recovery)
            line("Montre et Santé", healthValue, .health)
            line("Sauvegarde chiffrée", lastSaved.map { BackupSection.relative($0).capitalizedFirst } ?? "Jamais", .backup)
        }
    }

    private var more: some View {
        SettingsBlock("En savoir plus") {
            line("Comment le coach décide", "", .rules)
            line("Exercices animés", "", .library)
        }
    }

    private var reset: some View {
        // Bulle attachée au bouton : elle s'affiche juste à côté (#33).
        Button { confirmReset = true } label: {
            Label("Réinitialiser le plan", systemImage: "trash").font(.strong).foregroundStyle(Theme.danger)
                .frame(minHeight: Theme.minTap).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .resetPlanConfirmation(isPresented: $confirmReset, store: store)
    }

    private func line(_ title: String, _ value: String, _ page: Page) -> some View {
        NavigationLink(value: page) { PlanLine(title: title, trailing: value) }
            .buttonStyle(.plain)
            .accessibilityLabel(title).accessibilityValue(value)
    }

    private func change(_ title: String, _ value: String, _ kind: PlanChangeSheetKind, id: String,
                        types: [SessionType] = [], spoken: String? = nil) -> some View {
        Button { sheet = kind } label: { PlanLine(title: title, trailing: value, types: types) }
            .buttonStyle(.plain)
            .accessibilityLabel(title).accessibilityValue(spoken ?? value)
            .accessibilityIdentifier(id)
    }

    private var recoveryValue: String {
        switch store.recoveryReadiness {
        case .ready: return store.recoveryAuto ? "Suivie" : "Sur proposition"
        case .nightsLeft(let n): return n == 1 ? "Encore 1 nuit" : "Encore \(n) nuits"
        case .noData: return "Aucune mesure"
        case nil: return "À autoriser"
        }
    }

    private var healthValue: String {
        guard healthRequested == true else { return healthRequested == nil ? "" : "À connecter" }
        return PhoneConnectivity.shared.hasWatch ? "Connectées" : "Santé seule"
    }

    // MARK: Pages

    @ViewBuilder private func destination(_ page: Page) -> some View {
        switch page {
        case .plan: if let planner { PlanEditView(planner: planner) }
        case .days: DaysPage(imported: store.plan != nil)
        case .recovery: RecoveryPage()
        case .health: HealthPage(requested: $healthRequested)
        case .backup:
            Form { BackupSection() }.themedForm()
                .navigationTitle("Sauvegarde").navigationBarTitleDisplayMode(.inline)
                .onDisappear { lastSaved = Backup.lastSaved }
        case .library: ExerciseLibraryView()
        case .rules: CoachRulesView()
        }
    }

    /// Plan créé par le coach (lu tout de suite, sans attendre Santé) : jamais l'ancien sélecteur, qui ne recalcule pas.
    private var isCoachPlan: Bool {
        guard let plan = store.plan else { return false }
        return CoachStorage.loadSettings()?.id == plan.planId
    }
}

// MARK: - Briques

/// Un groupe de réglages : son titre en mangue, ses lignes, une note grise.
private struct SettingsBlock<Rows: View, Note: View>: View {
    let title: String
    @ViewBuilder let rows: () -> Rows
    @ViewBuilder let note: () -> Note

    init(_ title: String, @ViewBuilder rows: @escaping () -> Rows, @ViewBuilder note: @escaping () -> Note = { EmptyView() }) {
        self.title = title
        self.rows = rows
        self.note = note
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.cardTitle).foregroundStyle(Theme.accent).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: rows)
            note().font(.detail).foregroundStyle(Theme.muted).padding(.top, Space.xs)
        }
    }
}

/// Une ligne qui n'ouvre rien (un interrupteur), avec le même séparateur que `PlanLine`.
private struct SettingsRow<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .font(.strong)
            .foregroundStyle(Theme.text)
            .padding(.vertical, Space.xs)
            .frame(minHeight: Theme.rowHeight)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
    }
}

// MARK: - Pages

/// Sans plan du coach : les jours servent seulement à ranger les séances d'un plan importé.
private struct DaysPage: View {
    let imported: Bool

    var body: some View {
        Form {
            Section { TrainingDaysPicker() } footer: {
                if imported { Text("L'app propose de ranger les séances qui tombent un autre jour.") }
            }
        }
        .themedForm()
        .navigationTitle("Tes jours").navigationBarTitleDisplayMode(.inline)
    }
}

/// Récupération du matin (#186, maquette validée le 09/12).
private struct RecoveryPage: View {
    @Environment(PlanStore.self) private var store

    var body: some View {
        Form {
            Section {
                Toggle("Adapter à ma récupération", isOn: Binding(
                    get: { store.recoveryAuto },
                    set: { on in Task { await store.setRecoveryAuto(on) } }))
                    .toggleStyle(.coach)
                LabeledContent("Mesures de la nuit") {
                    switch store.recoveryReadiness {
                    case .ready: Text("Prêtes")
                    case .nightsLeft(let n): Text(n == 1 ? "Encore 1 nuit" : "Encore \(n) nuits")
                    case .noData: Text("Aucune mesure")
                    case nil:
                        Button { Task { await store.authorizeRecovery() } } label: {
                            HStack(spacing: Space.xs) {
                                Text("Autoriser Santé").foregroundStyle(Theme.muted)
                                RowChevron()
                            }
                        }
                    }
                }
            } footer: {
                Text(store.recoveryReadiness == .noData
                     ? "Aucune mesure de la nuit : vérifie l'accès dans Santé et porte la montre la nuit."
                     : store.recoveryAuto ? "La séance du jour s'adapte à ta nuit." : "La carte du jour te le propose, sans rien changer.")
            }
        }
        .themedForm()
        .navigationTitle("Récupération").navigationBarTitleDisplayMode(.inline)
        .task { await store.refreshRecovery() }
    }
}

/// Montre et Santé : l'accès, et où le changer.
private struct HealthPage: View {
    @Binding var requested: Bool?
    @Environment(PlanStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var message: String?
    @AppStorage(PlanStore.coachLeadsRunsKey) private var coachLeadsRuns = false

    var body: some View {
        Form {
            Section {
                Toggle("Course menée par Coach (essai)", isOn: $coachLeadsRuns)
                    .toggleStyle(.coach)
                    .onChange(of: coachLeadsRuns) { _, _ in store.pushToWatch() }
                    .accessibilityIdentifier("essai-course")
            } footer: {
                Text(coachLeadsRuns ? "Tes courses se lancent dans Coach, sur la montre. Compare avec l'app Exercice avant de t'y fier."
                     : "L'app Exercice mène tes courses.")
            }
            Section {
                LabeledContent("Apple Watch", value: PhoneConnectivity.shared.hasWatch ? "Connectée" : "Pas de montre avec Coach")
                if requested == true {
                    Button("Gérer les autorisations Santé", systemImage: "heart.text.square") { openHealthSettings() }
                } else {
                    Button("Autoriser l'accès à Santé", systemImage: "heart") {
                        Task {
                            do {
                                try await HealthReader().requestAuthorization()
                                message = nil
                            } catch {
                                message = error.localizedDescription
                            }
                            requested = await HealthReader().wasAuthorizationRequested()
                        }
                    }
                }
                if let message { Text(message).font(.small).foregroundStyle(Theme.muted) }
                if let status = store.status { Text(status).font(.small).foregroundStyle(Theme.muted) }
            } footer: {
                if requested == true { Text("Ce que Coach peut lire se règle dans Santé : ton profil › Apps › Coach.") }
            }
        }
        .themedForm()
        .navigationTitle("Montre et Santé").navigationBarTitleDisplayMode(.inline)
    }

    /// App Santé (où l'on règle ce que Coach peut lire) ; à défaut, la page de Coach dans Réglages.
    private func openHealthSettings() {
        guard let health = URL(string: "x-apple-health://"),
              let settings = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(health) { accepted in
            if !accepted { openURL(settings) }
        }
    }
}

/// « Coach 1.0 (20) » : version et numéro de build (celui de TestFlight), pour savoir si on est à jour (#143).
/// Appui long : copier.
struct AppVersionLabel: View {
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }
    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?" }
    private var text: String { "Coach \(version) (\(build))" }

    var body: some View {
        Text(text)
            .font(.detail)
            .monospacedDigit()
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity)
            .padding(.top, Space.m)
            .contextMenu {
                Button { UIPasteboard.general.string = text } label: { Label("Copier", systemImage: "doc.on.doc") }
            }
            .accessibilityLabel("Version \(version), build \(build)")
    }
}

/// Un rappel du coach : iOS demande l'accord au premier activé ; refusé, l'interrupteur revient.
private struct ReminderToggle: View {
    @Environment(PlanStore.self) private var store
    let reminder: CoachReminder
    @Binding var refused: Bool
    @AppStorage private var isOn: Bool

    init(reminder: CoachReminder, refused: Binding<Bool>) {
        self.reminder = reminder
        _refused = refused
        _isOn = AppStorage(wrappedValue: false, reminder.rawValue)
    }

    var body: some View {
        Toggle(reminder.label, isOn: Binding(get: { isOn }, set: { on in
            isOn = on
            Task {
                if on {
                    refused = await !CoachNotifier.shared.authorize()
                    if refused { isOn = false }
                }
                CoachNotifier.shared.refresh(store)
            }
        }))
        .toggleStyle(.coach)
    }
}
