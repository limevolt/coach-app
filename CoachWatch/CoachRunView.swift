// CoachRunView.swift — une course menée par Coach (#244, #290, maquette M4) : essai, éteint au départ.
// Le nom de l'étape en haut, ce qui reste en géant au centre, la zone du cœur en bas quand l'étape en vise une, rien d'autre. Hors de la cible : une vibration,
// un mot et une flèche. Fond mangue pendant l'effort, noir le reste du temps et en veille. Totaux : glisser vers le haut.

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
        .stopQuestion("Terminer la course ?", isPresented: $confirmStop, onFinish: { finish() }, onAbandon: { abandon() })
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
                        // Le blanc au-dessus et au-dessous des chiffres leur rend la place : sinon ils rétrécissent.
                        .padding(.vertical, -Space.m)
                        .foregroundStyle(isPaused || shown.isFrozen ? Theme.muted : working && isLuminanceReduced ? Theme.accent
                                         : Theme.ink(working && !isLuminanceReduced))
                    if !isPaused, !shown.isCounting, let notice = shown.notice {
                        Text(notice).font(Theme.watchExercise).lineLimit(1).minimumScaleFactor(0.6)
                    } else if !isPaused, let upcoming = shown.upcoming {
                        Text("Ensuite : \(upcoming)").font(.detailStrong).multilineTextAlignment(.center)
                            .lineLimit(2).minimumScaleFactor(0.7).foregroundStyle(working && !isLuminanceReduced ? Theme.onAccent : Theme.accent)
                    } else if !shown.showsNext {
                        Text(isPaused ? "En pause" : shown.caption).font(.detailStrong)
                    }
                }
                .accessibilityElement(children: .combine)
            } bottom: {
                VStack(spacing: Space.xs) {
                    if isPaused {
                        Button { resume() } label: { Label("Reprendre", systemImage: "play.fill") }.buttonStyle(.coachPrimary)
                    } else {
                        if shown.isByHeart { measures(shown) }
                        if shown.showsNext {
                            Button { tracker.skip(at: elapsed) } label: { Label(tracker.run.step?.kind == .ready ? "C'est parti" : "Suivant",
                                                                                       systemImage: tracker.run.step?.kind == .ready ? "play.fill" : "arrow.right") }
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

    private func measures(_ shown: LiveRunDisplay?) -> some View {
        RunMeasures(heart: tracker.run.heartRate.map { "\(Int($0.rounded()))" }, zone: tracker.run.heartRate.flatMap(tracker.zone),
                    shown: shown, compact: shown?.showsNext == true)
    }

    /// Sur toute la course, pauses exclues.
    private var averagePace: String { LiveRunDisplay.pace(elapsed > 0 ? workout.distance / elapsed : nil) }

    private var totalsPage: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            total(Self.kilometers(workout.distance), workout.climb.up >= 5 ? "km · \(Int(workout.climb.up.rounded())) m de montée" : "km")
            total(LiveRunDisplay.clock(elapsed), "temps")
            total(averagePace, "moyenne")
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
            store.ledRun = session.id
            store.stopLedRun = { Task { await stopFromPhone() } }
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
        while phase == .running, !Task.isCancelled {
            if !isPaused {
                if DemoMode.isOn {
                    workout.distance = elapsed * 3.4
                    tracker.distance(workout.distance, heartRate: workout.heartRate, at: elapsed)
                }
                tracker.tick(elapsed)
            }
            // Chaque seconde si l'iPhone montre la course ; sinon de temps en temps, et aux changements d'étape.
            if store.runLiveIsDue { sendLive() }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func sendLive(ended: Bool = false, abandoned: Bool = false) {
        guard let since = workout.activeSince else { return }
        let shown = tracker.display
        let now = Date.now
        var ends: Date?, began: Date?
        switch tracker.run.remaining {
        case .seconds(let left): ends = now.addingTimeInterval(left)
        case .open, nil: if shown != nil { began = now.addingTimeInterval(-tracker.run.stepSeconds) }
        case .meters: break
        }
        store.sendRunLive(RunLive(
            sessionId: session.id, label: shown?.label ?? "C'est bouclé", value: shown?.value ?? Self.kilometers(workout.distance),
            unit: shown?.caption ?? "km", line: shown.map { $0.spokenLine.capitalizedFirstLetter } ?? "", upcoming: shown?.upcoming,
            pace: tracker.run.speed.map { LiveRunDisplay.pace($0) }, heartRate: tracker.run.heartRate.map { Int($0.rounded()) },
            meters: workout.distance, activeSince: since, pausedAt: workout.pausedAt,
            isEffort: tracker.run.step?.kind == .work, ended: ended, stepEnds: ends, stepBegan: began, sentAt: now,
            abandoned: abandoned ? true : nil))
    }

    /// « Course terminée » touché sur l'iPhone : l'entraînement s'arrête tout de suite, sans attendre l'écran de fin.
    private func stopFromPhone() async {
        // La question de la montre se ferme d'abord, sinon watchOS la laisse par-dessus.
        if confirmStop {
            confirmStop = false
            try? await Task.sleep(for: .milliseconds(450))
        }
        guard phase == .running, !abandoning else { return }
        finish()
        await workout.end()
    }

    private func letGo() {
        store.ledRun = nil
        store.stopLedRun = nil
    }

    private func finish() {
        guard phase == .running, !abandoning else { return }
        letGo()
        if isPaused { workout.resume() }
        sendLive(ended: true)
        tracker.stop()
        doneAt = .now
        phase = .feedback
    }

    private func abandon() {
        guard phase == .running, !abandoning else { return }
        abandoning = true
        letGo()
        sendLive(ended: true, abandoned: true)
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

/// En bas de la course : la zone du cœur, seule, et seulement quand l'étape en vise une (demande du propriétaire). Sans fréquence maximale connue, les battements.
/// Coche dans la cible ; hors de la cible, une flèche, et la pastille passe au blanc. Le reste est sur la page des totaux.
private struct RunMeasures: View {
    let heart: String?
    /// Zone du pouls (1 à 5) ; nil sans fréquence maximale connue.
    let zone: Int?
    let shown: LiveRunDisplay?
    /// « Suivant » est dessous : plus petite, pour que tout tienne.
    var compact = false
    @Environment(\.onEffort) private var onEffort

    var body: some View {
        HStack(spacing: Space.s) {
            if let icon { Image(systemName: icon).font(Theme.watchMeasureIcon) }
            Text(zone.map { "Zone \($0)" } ?? heart.map { "\($0) bpm" } ?? "– –").font(compact ? .cardTitle : Theme.watchTotal).monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(isWarning ? Theme.onAccent : Theme.text)
        .padding(.horizontal, Space.l)
        .frame(height: compact ? Theme.watchZoneCompact : Theme.watchZoneHeight)
        .background(isWarning ? Theme.text : onEffort ? Theme.onAccent : Theme.card2, in: Capsule())
        // Juste la largeur des mots, et un peu plus haut : l'arrondi de l'écran ne la coupe pas.
        .padding(.bottom, compact ? 0 : Space.s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var icon: String? {
        switch shown?.line {
        case .inside: "checkmark"
        case .warning(let up, _): up ? "arrow.up" : "arrow.down"
        case .gpsLost, .plain, nil: nil
        }
    }

    private var isWarning: Bool { if case .warning = shown?.line { true } else { false } }

    private var spoken: String {
        [shown?.spokenLine, zone.map { "zone \($0)" }, heart.map { "\($0) battements" }].compactMap { $0 }.joined(separator: ", ")
    }
}

private extension String {
    var capitalizedFirstLetter: String { prefix(1).uppercased() + dropFirst() }
}
