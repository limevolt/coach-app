// GuidedSessionView.swift — séance guidée sur l'iPhone (#130, maquette validée « détail de séance et
// séance guidée ») : l'iPhone posé devant soi passe tout seul d'un exercice à l'autre, avec le visuel
// en grand. Étape 2 : l'iPhone mène la séance seul (sans montre, ou si on choisit de suivre sur l'iPhone).
// Le déroulé vient de `Shared/GuidedRun.swift` (`IntervalRunConfig`, `GuidedClock`), comme sur la montre.

import SwiftUI

struct GuidedSessionView: View {
    /// `.alone` : l'iPhone mène la séance (sans montre). `.mirror` : la montre mène, l'iPhone affiche
    /// la même séance et lui envoie ses boutons (#130, étape 3).
    enum Mode { case alone, mirror }

    let session: PlannedSession
    var mode: Mode = .alone
    /// Séance terminée et « Donner mon ressenti » : la feuille de retour s'ouvre derrière.
    var onFeedback: () -> Void = {}
    /// Miroir : la montre ne répond pas, on continue sur l'iPhone seul.
    var onAlone: () -> Void = {}

    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var config: IntervalRunConfig?
    @State private var clock = GuidedClock()
    @State private var startedAt = Date()
    @State private var endedAt: Date?
    @State private var lastBeep: Int?
    /// Temps en pause, retiré de la durée affichée à la fin.
    @State private var pausedSince: Date?
    @State private var pausedTotal: TimeInterval = 0
    /// Anti double appui sur « Passer » (un 2e appui sauterait aussi l'exercice suivant).
    @State private var lastSkip = Date.distantPast
    /// « Tu t'arrêtes là ? »
    @State private var stopping = false
    @State private var guide: Exercise?
    /// Miroir : la montre n'a pas le même plan (déroulé différent), l'iPhone ne suit pas.
    @State private var mismatch = false
    /// iPhone seul : la séance est enregistrée dans Santé à la fin (#190).
    @State private var recorder = PhoneWorkoutRecorder()
    private var mirror: GuidedMirror { GuidedMirror.shared }
    private var mirrored: Bool { mode == .mirror }

    private var segments: [TimedSegment] { config?.segments ?? [] }
    private var current: TimedSegment? { segments.indices.contains(clock.index) ? segments[clock.index] : nil }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            screen(now: context.date)
        }
        .task {
            guard config == nil else { return }
            config = IntervalRunConfig.circuit(session)
            startedAt = .now
            if mirrored {
                if let sync = mirror.live, sync.sessionId == session.id { follow(sync) }
            } else {
                clock.start(segments, at: .now)
            }
            UIApplication.shared.isIdleTimerDisabled = true   // l'écran reste allumé pendant la séance
            await run()
        }
        // Miroir : chaque état reçu de la montre remplace l'horloge de l'iPhone.
        .onChange(of: mirror.sync) { _, sync in
            if mirrored, let sync, sync.sessionId == session.id { follow(sync) }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        // Appel, mémo vocal, autre app : la séance continue (#189). Seul l'utilisateur la met en pause ;
        // au retour, l'horloge rattrape les étapes passées.
        .sheet(item: $guide) { ExerciseGuideView(exercise: $0) }
        .statusBarHidden()
    }

    // MARK: Horloge

    /// Fait avancer la séance, bips 3-2-1 avant chaque changement (un iPhone posé au sol ne vibre pas assez).
    /// En miroir, l'iPhone avance au même rythme que la montre entre deux messages ; la fin vient de la montre.
    private func run() async {
        while !Task.isCancelled {
            if clock.finished && !mirrored { break }
            let now = Date.now
            var next = clock
            if next.tick(segments, at: now), !(mirrored && next.finished) {
                clock = next
                GuidedSound.go.play()
                lastBeep = nil
                if clock.finished { completed(at: clock.finishedAt ?? now) }
            } else if clock.started, !clock.isPaused, !clock.finished {
                let left = Int(clock.remaining(at: now).rounded(.up))
                if (1...3).contains(left), lastBeep != left {
                    lastBeep = left
                    GuidedSound.tick.play()
                }
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    /// « Terminer » : on garde ce qui est fait (part des exercices faits).
    private func finish(early: Bool) {
        if clock.isPaused { togglePause() }
        let total = segments.filter { $0.kind == .work }.count
        let done = workDone
        clock.finish()
        endedAt = .now
        store.recordGuided(session, doneFraction: early && total > 0 && done < total ? Double(done) / Double(total) : nil)
        if !mirrored, done > 0 { recorder.save(session, start: clock.firstWorkAt ?? startedAt, end: .now) }
    }

    /// Séance allée jusqu'au bout : notée faite (en miroir, c'est la montre qui l'enregistre).
    private func completed(at date: Date) {
        endedAt = date
        guard !mirrored else { return }
        store.recordGuided(session, doneFraction: nil, at: date)
        recorder.save(session, start: clock.firstWorkAt ?? startedAt, end: date)
    }

    /// État reçu de la montre.
    private func follow(_ sync: GuidedSync) {
        if sync.abandoned { dismiss(); return }
        guard sync.matches(segments) else { mismatch = true; return }
        mismatch = false
        let wasIndex = clock.index
        clock = sync.clock
        if sync.clock.finished, endedAt == nil { endedAt = .now }
        if clock.index != wasIndex { lastBeep = nil }
    }

    /// Bouton de l'écran : en miroir, envoyé à la montre (qui renvoie le nouvel état) ; sinon appliqué ici.
    private func act(_ command: GuidedCommand, local: () -> Void) {
        if mirrored { mirror.send(command) } else { local() }
    }

    private func togglePause() {
        let now = Date.now
        if clock.isPaused, let since = pausedSince {
            pausedTotal += now.timeIntervalSince(since)
            pausedSince = nil
        } else if !clock.isPaused {
            pausedSince = now
        }
        if clock.isPaused { recorder.resume(at: now) } else { recorder.pause(at: now) }
        clock.togglePause(at: now)
    }

    /// Exercices faits (étapes d'effort passées).
    private var workDone: Int {
        segments.prefix(clock.finished ? segments.count : clock.index).filter { $0.kind == .work }.count
    }

    // MARK: Écrans

    private var minutes: Int { Int((clock.elapsed(at: .now) ?? 0) / 60) }
    private var progressLine: String { StopChoice.progress(minutes: minutes, planned: session.plannedMinutes) }
    private var fraction: Double {
        let total = segments.filter { $0.kind == .work }.count
        return total > 0 ? Double(workDone) / Double(total) : 0
    }

    /// Une marche par tour, de plus en plus haute.
    private func bars(now: Date) -> [StageBars.Bar] {
        let rounds = max(1, session.circuit?.rounds ?? 1)
        return (1...rounds).map { r in
            let mine = segments.enumerated().filter { $0.element.kind == .work && max($0.element.round, 1) == r }
            let total = mine.reduce(0) { $0 + $1.element.seconds }
            var done = mine.filter { $0.offset < clock.index }.reduce(0.0) { $0 + Double($1.element.seconds) }
            if let seg = current, seg.kind == .work, max(seg.round, 1) == r { done += Double(seg.seconds) - clock.remaining(at: now) }
            return .init(weight: Double(max(1, total)), effort: min(5, 2 + r * 3 / rounds), fill: total > 0 ? done / Double(total) : 0)
        }
    }

    @ViewBuilder private func screen(now: Date) -> some View {
        if clock.finished {
            FinishScreen(finish: finishLine) {
                if !mirrored { onFeedback() }
                dismiss()
            }
        } else if mirrored && (!clock.started || mismatch) {
            GuidedWaitingScreen(mismatch: mismatch, onClose: { dismiss() }, onAlone: onAlone)
        } else if stopping {
            StopScreen(line: progressLine, fraction: fraction, choose: stop, resume: { stopping = false; if clock.isPaused { togglePause() } })
        } else if clock.isPaused {
            PauseScreen(line: progressLine, resume: { act(.pause) { togglePause() } }, stop: mirrored ? nil : { stopping = true },
                        previous: clock.index == 0 ? nil : { act(.previous) { togglePause(); clock.previous(segments, at: .now); lastBeep = nil } },
                        skip: { if !mirrored { togglePause() }; skip() })
        } else if let seg = current {
            GuidedFrame(bars: bars(now: now), spoken: roundLabel(seg), onEffort: seg.kind == .work,
                        silent: mirrored && mirror.isSilent(at: .now), onReduce: mirrored ? { dismiss() } : nil,
                        help: seg.kind == .work ? exercise(for: seg).map { ex in {
                            // La fiche met la séance en pause (seule sur l'iPhone ; en miroir, la montre continue).
                            if !mirrored, !clock.isPaused { togglePause() }
                            guide = ex
                        } } : nil,
                        main: (seg.kind == .work ? "Passer" : seg.kind == .rest ? "Je suis prêt" : "C'est parti", { skip() }),
                        pause: { act(.pause) { togglePause() } }) {
                body(seg, seconds: Int(clock.remaining(at: now).rounded(.up)))
            }
        } else {
            Theme.bg.ignoresSafeArea()
        }
    }

    @ViewBuilder private func body(_ seg: TimedSegment, seconds: Int) -> some View {
        let next = nextWork(after: clock.index)
        switch seg.kind {
        case .prepare:
            let list = session.circuit?.exercises(round: 1) ?? []
            StageIntro(title: session.title, cue: "Lent et propre au premier tour.", seconds: seconds, how: roundsText,
                       items: list.enumerated().map { .init(id: $0.offset, name: $0.element.name, value: $0.element.durationSec.map { "\($0) s" } ?? "") })
        case .rest:
            RestScreen(seconds: seconds, next: next.map { ($0.title, Durations.label($0.seconds)) },
                       addTime: { act(.addRest) { clock.add(30) } }) { EmptyView() }
        default:
            VStack(spacing: Space.xs) {
                if !roundLabel(seg).isEmpty {
                    Text(roundLabel(seg)).font(.number).foregroundStyle(Theme.onAccent).frame(maxWidth: .infinity, alignment: .leading)
                }
                TimedEffort(name: seg.title, exercise: exercise(for: seg), seconds: seconds, next: next?.title)
            }
        }
    }

    private var roundsText: String {
        let n = max(1, session.circuit?.rounds ?? 1)
        return n > 1 ? "\(n) tours" : "Un tour"
    }

    private func skip() {
        if mirrored { mirror.send(.skip); return }
        let now = Date.now
        guard now.timeIntervalSince(lastSkip) > 0.5 else { return }
        lastSkip = now
        clock.skip(segments, at: now)
        lastBeep = nil
        if clock.finished { completed(at: clock.finishedAt ?? now) }
    }

    /// « Tu t'arrêtes là ? » : la réponse.
    private func stop(_ choice: StopChoice) {
        switch choice {
        case .counts: finish(early: true)
        case .apart:
            // Gardée dans Santé seulement : la séance du jour reste à faire.
            recorder.save(session, start: clock.firstWorkAt ?? startedAt, end: pausedSince ?? .now)
            dismiss()
        case .erase: dismiss()
        }
    }

    private var finishLine: SessionFinish {
        // Temps actif : sans le départ ni les pauses.
        let prepare = TimeInterval(segments.first(where: { $0.kind == .prepare })?.seconds ?? 0)
        let active = (endedAt ?? .now).timeIntervalSince(startedAt) - pausedTotal - prepare
        return .make(session, minutes: max(1, Int((active / 60).rounded())), doneAll: fraction >= 0.9)
    }

    // MARK: Utilitaires

    private func exercise(for seg: TimedSegment) -> Exercise? {
        seg.exercise ?? (seg.kind == .rest ? nil : nextWork(after: clock.index)?.exercise)
    }

    private func nextWork(after index: Int) -> TimedSegment? {
        segments.dropFirst(index + 1).first { $0.kind == .work }
    }

    private func roundLabel(_ seg: TimedSegment) -> String {
        let rounds = max(1, session.circuit?.rounds ?? 1)
        return rounds > 1 ? "Tour \(max(seg.round, 1)) sur \(rounds)" : ""
    }
}
