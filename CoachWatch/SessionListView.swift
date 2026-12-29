// SessionListView.swift — écran d'accueil de la montre
// Seulement le sport du jour + « Commencer » (la séance démarre aussitôt, #16), pas la liste du plan.
// Séance du jour déjà faite : « Fait ». Pas de séance : « Repos ».
// Une séance lancée depuis l'iPhone (« Démarrer sur la montre », #5) s'ouvre ici, prête, quel que soit son jour.

import SwiftUI
import WorkoutKit

/// Séance à ouvrir : `autoStart` = elle démarre aussitôt (« Commencer » de l'accueil),
/// sinon elle s'ouvre prête, avec un seul « Commencer ».
/// On garde l'identifiant : la séance est relue dans le store à l'affichage (toujours la version à jour).
struct SessionRoute: Hashable {
    var sessionId: String
    var autoStart: Bool
}

struct SessionListView: View {
    @Environment(WatchStore.self) private var store
    @Environment(WorkoutManager.self) private var workout
    @State private var path = NavigationPath()
    private static let later = "Plus tard"

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if let ask = store.ask {
                        CoachQuestion(text: ask.text, replies: ask.replies, later: Self.later) {
                            $0 == Self.later ? store.askLater(ask) : store.answer(ask, $0)
                        }
                    } else if let today = store.todaySession {
                        TodaySessionCard(session: today)
                    } else if store.todayAllDone, let last = store.todaySessions.last {
                        doneState(last)
                    } else {
                        emptyState
                    }
                }
                .padding(.horizontal, Theme.watchMargin)
            }
            .navigationTitle(store.ask == nil ? "Coach" : "")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: SessionRoute.self) { route in
                if let session = store.session(id: route.sessionId) {
                    destination(session, autoStart: route.autoStart)
                        .onAppear { store.hold(session) }
                } else {
                    Text("Séance introuvable. Ouvre Coach sur l'iPhone pour synchroniser.")
                        .font(.small)
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        // Filet de sécurité : si une séance tourne encore en revenant à l'accueil, on l'arrête.
        .onAppear {
            if workout.isActive && !workout.sessionInProgress { Task { await workout.end() } }
        }
        // Demande de l'iPhone : ouverte dès que possible (séance reçue, aucune séance en cours).
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in store.refreshDay() }
        .onChange(of: store.startRequest) { _, _ in openRequestedSession() }
        .onChange(of: store.sessions) { _, _ in openRequestedSession() }
        .onChange(of: workout.sessionInProgress) { _, _ in openRequestedSession() }
        .onAppear { openRequestedSession() }
    }

    @ViewBuilder
    private func destination(_ session: PlannedSession, autoStart: Bool) -> some View {
                if session.type == .run {
                    if let steps = coachSteps(session) {
                        CoachRunView(session: session, steps: steps, maxHeartRate: store.extras.maxHeartRate,
                                     restingHeartRate: store.extras.restingHeartRate)
                    } else {
                        RunReadyView(session: session)
                    }
                } else if session.guidedKind == .circuit, let config = IntervalRunConfig.circuit(session) {
                    IntervalRunView(config: config, autoStart: autoStart)
                } else {
                    StrengthRunView(session: session, autoStart: autoStart)
                }
    }

    /// Essai allumé et déroulé lisible : Coach mène la course ; sinon, l'app Exercice.
    private func coachSteps(_ session: PlannedSession) -> [LiveRunStep]? {
        guard store.extras.coachLeadsRuns, let run = session.run, let steps = try? LiveRunStep.steps(of: run), !steps.isEmpty else { return nil }
        return steps
    }

    /// « Démarrer l'entraînement » sur l'iPhone : la séance s'ouvre par-dessus l'accueil et démarre
    /// aussitôt si l'iPhone le demande (une course s'ouvre prête : l'app Exercice demande son propre départ).
    /// Jamais pendant une séance (même à l'écran de ressenti) : la demande attend qu'elle soit finie.
    /// Séance pas encore reçue : la demande attend le prochain envoi de l'iPhone.
    private func openRequestedSession() {
        guard let request = store.startRequest else { return }
        guard request.isFresh(now: .now) else {
            store.startRequest = nil
            return
        }
        guard !workout.sessionInProgress else { return }
        // Ancien minuteur libre demandé par un iPhone pas encore à jour : plus d'écran pour lui (#285).
        if !request.isTimer {
            guard store.session(id: request.id) != nil else { return }
            path = NavigationPath()
            path.append(SessionRoute(sessionId: request.id, autoStart: request.autoStart ?? false))
        }
        store.markOpened(request)
    }

    /// Pas de séance aujourd'hui : « Repos » (ou synchroniser si la montre n'a encore rien reçu).
    @ViewBuilder
    private var emptyState: some View {
        if store.sessions.isEmpty {
            Text("Aucune séance. Synchronise depuis l'iPhone.")
                .font(.strong)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Label("Repos", systemImage: "moon.zzz")
                .font(.screenTitle)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Repos aujourd'hui")
        }
    }

    /// Séance du jour déjà faite : « Fait » + le sport, en petit.
    private func doneState(_ session: PlannedSession) -> some View {
        VStack(alignment: .leading, spacing: Space.hairline) {
            HStack(spacing: Space.s) {
                Image(systemName: "checkmark").font(Theme.watchDoneIcon)
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: Theme.watchDoneCircle, height: Theme.watchDoneCircle)
                    .background(Theme.accent, in: Circle())
                Text("Fait").font(.screenTitle).foregroundStyle(Theme.text)
            }
            Text(session.sportLabel)
                .font(.strong)
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Séance du jour faite : \(session.sportLabel)")
    }

}

// MARK: - Séance du jour

private struct TodaySessionCard: View {
    let session: PlannedSession
    @Environment(WatchStore.self) private var store

    var body: some View {
        // Accueil épuré (#27) : l'activité en grand + « Commencer ». Le titre et la date restent
        // lus par VoiceOver.
        VStack(spacing: Space.xs) {
            VStack(spacing: Space.xs) {
                SportSymbol(session.sport, size: Theme.watchStartSymbol).foregroundStyle(Theme.accent)
                Text(session.sportLabel).font(.screenTitle).foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let minutes = store.extras.minutes?[session.id] { Text("\(minutes) min").font(.detailStrong).foregroundStyle(Theme.muted) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Séance du jour : \(session.sportLabel), \(session.title)")
            Group {
                if session.type == .run, !store.extras.coachLeadsRuns {
                    RunLauncher(session: session) { Text("Commencer") }
                } else {
                    NavigationLink(value: SessionRoute(sessionId: session.id, autoStart: true)) { Text("Commencer") }
                }
            }
            .buttonStyle(.coachPrimary)
            .padding(.top, Theme.watchIsSmall ? 0 : Space.s)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Lancement

/// Course prête (ouverte depuis la liste ou l'iPhone) : « Commencer » ouvre l'app Exercice,
/// avec échauffement, blocs, alertes d'allure et de zone FC du plan.
private struct RunReadyView: View {
    let session: PlannedSession
    @Environment(WorkoutManager.self) private var workout

    var body: some View {
        WorkoutReadyView(typeLabel: session.sportLabel, sport: session.sport, title: session.title,
                         summary: session.shortDayLabel) {
            RunLauncher(session: session) {
                Text("Commencer")
            }
            .buttonStyle(.coachPrimary)
        }
        // La course est enregistrée par l'app Exercice : la séance préparée par l'iPhone ne sert pas.
        .onAppear { workout.discardPrepared() }
    }
}

/// Bouton qui ouvre la course dans l'app Exercice.
private struct RunLauncher<Content: View>: View {
    let session: PlannedSession
    let content: () -> Content
    @Environment(WatchStore.self) private var store
    @State private var showPreview = false

    private var plan: WorkoutPlan? {
        (try? RunWorkoutFactory.customWorkout(for: session)).map { WorkoutPlan(.custom($0)) }
    }

    @State private var showFallback = false

    var body: some View {
        if let plan {
            if #available(watchOS 11.0, *) {
                Button(action: {
                    showPreview = true
                    store.runStarted(session.id)
                }, label: content)
                    .workoutPreview(plan, isPresented: $showPreview)
            } else {
                // watchOS 10 : la séance est déjà programmée dans l'app Exercice par l'iPhone.
                Button(action: {
                    showFallback = true
                    store.runStarted(session.id)
                }, label: content)
                    .alert("Séance prête dans Exercice", isPresented: $showFallback) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text("Ouvre l'app Exercice : « \(session.title) » t'y attend en haut de la liste.")
                    }
            }
        } else {
            Button(action: {}, label: content)
                .disabled(true)
        }
    }
}

// MARK: - Libellés

extension PlannedSession {
    /// Nom du sport affiché sur les boutons (« Course », « Martial cross », « Renfo »…).
    var sportLabel: String {
        let t = title.lowercased()
        if t.contains("martial") { return "Martial cross" }
        if isStairs || isHillsOrStairs { return "Escaliers" }
        return typeLabel
    }
}
