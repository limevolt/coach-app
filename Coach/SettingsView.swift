// SettingsView.swift — exercices, jours d'entraînement, autorisations, plan actuel

import SwiftUI

struct SettingsView: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.tabVisible) private var tabVisible
    @State private var healthMessage: String?
    @State private var confirmReset = false
    /// nil = pas encore vérifié ; true = l'accès à Santé a déjà été demandé (#36).
    @State private var healthRequested: Bool?
    @State private var exporting = false
    @State private var exportFile: SharedFile?
    @Environment(\.openURL) private var openURL
    /// Plan créé par le coach : « Modifier le plan » ouvre la page de ses réglages (#46).
    @State private var changePlanner: PlanChangePlanner?

    var body: some View {
        NavigationStack {
            Form {
                // Une seule section pour le plan (#122, #119) : ses réglages, puis ce qu'on fait du plan.
                if let plan = store.plan {
                    Section {
                        if isCoachPlan {
                            if let changePlanner {
                                // Tous les réglages du plan sur une page (#46, maquette validée le 12/12/2026).
                                NavigationLink {
                                    PlanEditView(planner: changePlanner).tabBarSpace()
                                } label: {
                                    VStack(alignment: .leading, spacing: Space.hairline) {
                                        Text("Modifier le plan").font(.text).foregroundStyle(Theme.text)
                                        Text(changePlanner.objectiveSummary()).font(.detail).foregroundStyle(Theme.muted)
                                    }
                                }
                                .accessibilityIdentifier("modifier-le-plan-reglages")
                            } else {
                                ProgressView().frame(maxWidth: .infinity)
                            }
                        } else {
                            // Plan importé : les jours servent seulement à ranger ses séances.
                            TrainingDaysPicker()
                        }
                        if !isCoachPlan {
                            LabeledContent("Titre", value: plan.title)
                            LabeledContent("Séances", value: "\(plan.sessions.count)")
                        }
                        BusyButton("Exporter le plan", systemImage: "square.and.arrow.up",
                                   busyTitle: "Préparation du fichier…", isRunning: $exporting) {
                            do {
                                exportFile = try await PlanExport.file(for: plan)
                            } catch {
                                healthMessage = "Export impossible : \(error.localizedDescription)"
                            }
                        }
                        // Bulle attachée au bouton : elle s'affiche juste à côté (#33).
                        Button("Réinitialiser le plan", role: .destructive) { confirmReset = true }
                            .resetPlanConfirmation(isPresented: $confirmReset, store: store)
                    } header: {
                        Text("Mon plan")
                    } footer: {
                        if !isCoachPlan {
                            Text("Jours : sur l'écran Plan, l'app propose de ranger les séances qui tombent un autre jour.")
                        }
                    }
                } else {
                    Section {
                        TrainingDaysPicker()
                    } header: {
                        Text("Mes jours d'entraînement")
                    }
                }

                // Récupération du matin (#186, maquette validée le 09/12).
                Section {
                    Toggle("Adapter à ma récupération", isOn: Binding(
                        get: { store.recoveryAuto },
                        set: { on in Task { await store.setRecoveryAuto(on) } }))
                        .toggleStyle(.coach)
                    LabeledContent("Mesures de la nuit") {
                        switch store.recoveryReadiness {
                        case .ready:
                            Text("Prêtes")
                        case .nightsLeft(let n):
                            Text(n == 1 ? "Encore 1 nuit" : "Encore \(n) nuits")
                        case .noData:
                            Text("Aucune mesure")
                        case nil:
                            Button("Autoriser Santé") { Task { await store.authorizeRecovery() } }
                        }
                    }
                    .task { await store.refreshRecovery() }
                } header: {
                    Text("Récupération")
                } footer: {
                    Text(store.recoveryReadiness == .noData
                         ? "Aucune mesure de la nuit : vérifie l'accès dans Santé et porte la montre la nuit."
                         : store.recoveryAuto ? "La séance du jour s'adapte à ta nuit." : "La carte du jour te le propose, sans rien changer.")
                }

                Section {
                    if healthRequested == true {
                        Button("Gérer les autorisations Santé", systemImage: "heart.text.square") {
                            openHealthSettings()
                        }
                    } else {
                        Button("Autoriser l'accès à Santé", systemImage: "heart") {
                            Task {
                                do {
                                    try await HealthReader().requestAuthorization()
                                    healthMessage = nil
                                } catch {
                                    healthMessage = error.localizedDescription
                                }
                                healthRequested = await HealthReader().wasAuthorizationRequested()
                            }
                        }
                    }
                    if let healthMessage {
                        Text(healthMessage).font(.coach(.footnote)).foregroundStyle(.secondary)
                    }
                    if let status = store.status {
                        Text(status).font(.coach(.footnote)).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Autorisations et synchronisation")
                } footer: {
                    if healthRequested == true {
                        Text("Ce que Coach peut lire se règle dans Santé : ton profil › Apps › Coach.")
                    }
                }

                // Pas la priorité : en bas, avant la note sur les données.
                Section {
                    NavigationLink {
                        ExerciseLibraryView().tabBarSpace()
                    } label: {
                        Label("Bibliothèque d'exercices animés", systemImage: "figure.strengthtraining.functional")
                    }
                    NavigationLink {
                        CoachRulesView().tabBarSpace()
                    } label: {
                        Label("Comment le coach décide", systemImage: "bubble.left")
                    }
                }

                Section {
                    Text("Toutes les données (plan, journaux, santé) restent sur ton iPhone et ta montre.")
                        .font(.coach(.footnote))
                        .foregroundStyle(.secondary)
                } footer: {
                    AppVersionLabel()
                }
            }
            .themedForm()
            .tabBarSpace()
            .navigationTitle("Réglages")
            .shareFileSheet($exportFile)
            // À chaque retour sur l'onglet (#69) : l'assistant du plan a pu demander l'accès entre-temps.
            .task(id: tabVisible) {
                if tabVisible { healthRequested = await HealthReader().wasAuthorizationRequested() }
            }
            .task(id: store.plan?.key) { changePlanner = await store.planChangePlanner() }
        }
    }

    /// Plan créé par le coach (lu tout de suite, sans attendre Santé) : jamais l'ancien sélecteur, qui ne recalcule pas.
    private var isCoachPlan: Bool {
        guard let plan = store.plan else { return false }
        return CoachStorage.loadSettings()?.id == plan.planId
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
