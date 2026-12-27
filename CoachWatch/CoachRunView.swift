// CoachRunView.swift — une course menée par Coach (#244, #290, maquette M4) : essai, éteint au départ.
// Le nom de l'étape en haut, ce qui reste en géant au centre, l'allure en bas. Hors de la cible : une vibration et un
// bandeau. Fond mangue pendant l'effort, noir le reste du temps et en veille. Totaux : glisser vers le haut.

import SwiftUI

struct CoachRunView: View {
    let session: PlannedSession
    @Environment(WatchStore.self) private var store
    @Environment(WorkoutManager.self) private var workout
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    private enum Phase { case ready, running, feedback }

    @State private var tracker: RunTracker
    @State private var phase: Phase = .ready
    @State private var starting = false
    /// Santé a refusé de démarrer : dit sur l'écran de départ.
    @State private var failed = false
    /// Écran quitté : une séance qui finit de démarrer est jetée.
    @State private var gone = false
    /// Le journal de la course : noté à la fin, puis complété par le ressenti.
    @State private var logId = UUID()
    @State private var doneAt: Date?
    @State private var saving = false
    @State private var confirmStop = false
    @State private var abandoning = false
    @State private var totals = 0

    init(session: PlannedSession, steps: [LiveRunStep], maxHeartRate: Double?, restingHeartRate: Double?) {
        self.session = session
        _tracker = State(initialValue: RunTracker(steps: steps, maxHeartRate: maxHeartRate, restingHeartRate: restingHeartRate,
                                                      indoor: session.run?.location == "indoor"))
    }

    /// Secondes de course, pauses exclues.
    private var elapsed: Double { workout.activeDuration ?? 0 }
    private var isPaused: Bool { workout.pausedAt != nil }

    var body: some View {
        Group {
            switch phase {
            case .ready: ready
            case .running:
                WorkoutPager(step: tracker.run.index) { pages } controls: { controls }
            case .feedback:
                SessionDoneView(result: SessionResult(value: Self.kilometers(workout.distance),
                                                      caption: "km en \(LiveRunDisplay.clock(elapsed))"),
                                saving: saving, onDone: { await record(nil) }) { rpe in Task { await save(rpe) } }
            }
        }
        .navigationBarBackButtonHidden(phase != .ready || starting)
        .task {
            guard phase == .ready, !starting else { return }
            await workout.requestRunAuthorization()
            if phase == .ready, !gone { tracker.warmUp() }
        }
        .task(id: phase) { await beat() }
        // Pas commencé et poignet baissé : le GPS se coupe, il repart au retour.
        .onChange(of: scenePhase) { _, now in
            guard phase == .ready, !starting else { return }
            if now == .background { tracker.stop() } else if now == .active { tracker.warmUp() }
        }
        // Arrêtée par le système (une autre app de sport a démarré) : ce qui est couru est gardé.
        .onChange(of: workout.isActive) { _, active in if !active, phase == .running, !abandoning { finish() } }
        .onChange(of: tracker.run.index) { _, _ in sendLive() }
        .onDisappear {
            gone = true
            if phase == .ready { workout.sessionInProgress = false; tracker.stop() }
        }
        .confirmationDialog("Terminer la course ?", isPresented: $confirmStop) {
            Button("Terminer") { finish() }
            Button("Abandonner", role: .destructive) { abandon() }
            Button("Continuer", role: .cancel) {}
        } message: {
            Text("Abandonner n'enregistre rien.")
        }
        .onAppear { gone = false; if DemoMode.isOn, phase == .ready { workout.distance = 0 } }
    }

    // MARK: Écrans

    private var ready: some View {
        WorkoutReadyView(typeLabel: session.sportLabel, sport: session.sport, title: session.title, summary: failed ? "Santé refuse la séance. Regarde tes réglages." : gpsText) {
            StartButton(disabled: starting) { start() }
        }
    }

    private var gpsText: String {
        if tracker.indoor { return "Sur tapis" }
        switch tracker.gps {
        case .ready: return "GPS prêt"
        case .searching, .unknown: return "Je cherche le GPS…"
        case .denied: return "Sans GPS : distance approchée"
        }
    }

    private var pages: some View {
        TabView(selection: $totals) {
            main.tag(0)
            totalsPage.tag(1)
        }
        .tabViewStyle(.verticalPage)
        .onChange(of: tracker.run.index) { _, _ in withAnimation { totals = 0 } }
    }

    @ViewBuilder private var main: some View {
        if let shown = tracker.display {
            let working = tracker.run.step?.kind == .work
            WorkoutStage(title: shown.label, effort: working && !isPaused) {
                VStack(spacing: 0) {
                    Text(isLuminanceReduced ? LiveRunDisplay.withoutSeconds(shown.value) : shown.value)
                        .font(Theme.watchCountdown(long: shown.value.count > 4))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(isPaused || shown.isFrozen ? Theme.muted : working && isLuminanceReduced ? Theme.accent
                                         : Theme.ink(working && !isLuminanceReduced))
                    Text(shown.caption).font(.detailStrong)
                }
                .accessibilityElement(children: .combine)
            } bottom: {
                VStack(spacing: Space.xs) {
                    if isPaused {
                        Button { resume() } label: { Label("Reprendre", systemImage: "play.fill") }.buttonStyle(.coachPrimary)
                    } else {
                        if let upcoming = shown.upcoming { UpcomingLabel(title: upcoming) }
                        else if !shown.showsNext { TargetPill(line: shown.line, spoken: shown.spokenLine) }
                        if shown.showsNext {
                            Button { tracker.skip(at: elapsed) } label: { Label("Suivant", systemImage: "arrow.right") }
                                .buttonStyle(.coachPrimary)
                        }
                    }
                }
            }
        } else {
            // Dernière étape finie : la course continue de compter jusqu'à « Terminer ».
            WorkoutStage(title: "C'est bouclé", effort: !isPaused) {
                VStack(spacing: 0) {
                    Text(Self.kilometers(workout.distance)).font(Theme.watchCountdown(long: true)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    Text("km").font(.strong)
                }
                .accessibilityElement(children: .combine)
            } bottom: {
                Button("Terminer") { finish() }.buttonStyle(.coachPrimary)
            }
        }
    }

    private var totalsPage: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            total(Self.kilometers(workout.distance), "km")
            total(LiveRunDisplay.clock(elapsed), "temps")
            total(LiveRunDisplay.pace(elapsed > 0 ? workout.distance / elapsed : nil), "par km")
            total(tracker.run.heartRate.map { "\(Int($0.rounded()))" } ?? "–", "battements")
        }
        .padding(.horizontal, Theme.watchMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.bg.ignoresSafeArea())
    }

    private func total(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(value).font(Theme.watchTotal).monospacedDigit().foregroundStyle(Theme.text)
            Text(label).font(.detail).foregroundStyle(Theme.muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }

    private var controls: some View {
        WorkoutControlsPage(isPaused: isPaused, canPause: true, canSkip: !tracker.run.finished, canAddRest: false, showsRest: false,
                            heartRate: workout.heartRate, activeSince: workout.activeSince, pausedAt: workout.pausedAt,
                            onPause: { if isPaused { resume() } else { workout.pause(); sendLive() } },
                            onSkip: { tracker.skip(at: elapsed) }, onAddRest: {}, onStop: { confirmStop = true })
    }

    // MARK: Logique

    private func start() {
        guard phase == .ready, !starting else { return }
        starting = true
        failed = false
        workout.sessionInProgress = true
        workout.resetTimes()
        Task {
            await workout.start(activity: .running, location: tracker.indoor ? .indoor : .outdoor)
            starting = false
            guard workout.isActive else { workout.sessionInProgress = false; failed = true; return }
            guard !gone else { tracker.stop(); await workout.discard(); workout.sessionInProgress = false; return }
            // Les mesures vont droit au calcul, sans passer par l'écran : elles comptent aussi poignet baissé.
            let tracker = tracker
            tracker.began()
            tracker.onRoute = { [weak workout] in workout?.addRoute($0) }
            workout.onRunDistance = { [weak workout] meters, date in
                guard let workout else { return }
                tracker.distance(meters, heartRate: workout.heartRate > 0 ? workout.heartRate : nil, at: workout.activeTime(at: date))
            }
            workout.onRunHeart = { [weak workout] bpm in
                guard let workout, workout.pausedAt == nil, bpm > 0 else { return }
                tracker.heart(bpm, at: workout.activeDuration ?? 0)
            }
            store.runStarted(session.id)
            phase = .running
            Haptics.go()
        }
    }

    private func resume() {
        workout.resume()
        sendLive()
    }

    /// Chaque seconde : l'horloge avance (les étapes en temps finissent à l'heure), l'iPhone ouvert suit.
    private func beat() async {
        var count = 0
        while phase == .running, !Task.isCancelled {
            if !isPaused {
                if DemoMode.isOn {
                    workout.distance = elapsed * 3.4
                    tracker.distance(workout.distance, heartRate: workout.heartRate, at: elapsed)
                }
                tracker.tick(elapsed)
            }
            // En continu seulement si l'iPhone montre la course : sinon, aux changements d'étape.
            if count.isMultiple(of: 3), store.phoneIsWatching { sendLive() }
            count += 1
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func sendLive(ended: Bool = false) {
        guard let since = workout.activeSince else { return }
        let shown = tracker.display
        store.sendRunLive(RunLive(
            sessionId: session.id, label: shown?.label ?? "C'est bouclé", value: shown?.value ?? Self.kilometers(workout.distance),
            unit: shown?.caption ?? "km", line: shown.map { $0.spokenLine.capitalizedFirstLetter } ?? "", upcoming: shown?.upcoming,
            pace: tracker.run.speed.map { LiveRunDisplay.pace($0) }, heartRate: tracker.run.heartRate.map { Int($0.rounded()) },
            meters: workout.distance, activeSince: since, pausedAt: workout.pausedAt,
            isEffort: tracker.run.step?.kind == .work, ended: ended))
    }

    private func finish() {
        guard phase == .running else { return }
        if isPaused { workout.resume() }
        sendLive(ended: true)
        tracker.stop()
        doneAt = .now
        phase = .feedback
    }

    private func abandon() {
        guard !abandoning else { return }
        abandoning = true
        sendLive(ended: true)
        tracker.stop()
        Task {
            await workout.discard()
            workout.sessionInProgress = false
            dismiss()
        }
    }

    private func save(_ rpe: Int?) async {
        guard !saving else { return }
        saving = true
        await record(rpe)
        workout.sessionInProgress = false
        dismiss()
    }

    private func record(_ rpe: Int?) async {
        await workout.end()
        store.record(SessionLog(id: logId, sessionId: session.id, completedAt: doneAt ?? .now, rpe: rpe, note: nil, sets: nil,
                                title: session.title, kind: nil))
    }

    /// « 7,24 »
    static func kilometers(_ meters: Double) -> String {
        (meters / 1000).formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "fr_FR")))
    }
}

/// L'allure ou le pouls, en bas : coche dans la cible, flèche et mot hors de la cible.
private struct TargetPill: View {
    let line: LiveRunDisplay.Line
    let spoken: String
    @Environment(\.onEffort) private var onEffort

    var body: some View {
        HStack(spacing: Space.s) {
            switch line {
            case .inside(let text):
                // Petite montre : la coche remplace « pile bien », la mesure reste entière.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.s) {
                        Text(text).font(.number)
                        Text("pile bien").font(.detailStrong)
                    }
                    HStack(spacing: Space.s) {
                        Text(text).font(.number)
                        Image(systemName: "checkmark").font(Theme.watchStepIcon)
                    }
                }
            case .plain(let text):
                Text(text).font(.number)
            case .warning(let up, let text):
                Image(systemName: up ? "arrow.up" : "arrow.down").font(Theme.watchStepIcon)
                Text(text).font(.number)
            case .gpsLost:
                Image(systemName: "location.slash").font(Theme.watchStepIcon)
                Text("GPS perdu").font(.strong)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(isWarning ? Theme.onAccent : Theme.text)
        .padding(.horizontal, Space.m)
        .frame(maxWidth: .infinity, minHeight: Theme.watchPrimaryHeight)
        // Alerte : la pastille passe au blanc, en plus du mot et de la flèche.
        .background(isWarning ? Theme.text : onEffort ? Theme.onAccent : Theme.card2, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var isWarning: Bool { if case .warning = line { return true } else { return false } }
}

private extension String {
    var capitalizedFirstLetter: String { prefix(1).uppercased() + dropFirst() }
}
