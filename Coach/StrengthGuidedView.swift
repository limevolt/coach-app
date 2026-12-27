// StrengthGuidedView.swift — séance de renfo en séries guidée sur l'iPhone (#142, maquette validée,
// écrans 10 et 11 du canevas « détail de séance et séance guidée »).
// `.alone` : l'iPhone mène la séance (sans montre). `.mirror` : la montre mène, l'iPhone affiche la même
// séance et lui envoie ses boutons. Le déroulé est `StrengthClock` (Shared/StrengthRun.swift), comme sur la montre.

import SwiftUI

struct StrengthGuidedView: View {
    let session: PlannedSession
    var mode: GuidedSessionView.Mode = .alone
    /// Séance terminée et « Donner mon ressenti » : la feuille de retour s'ouvre derrière.
    var onFeedback: () -> Void = {}
    /// Miroir : la montre ne répond pas, on continue sur l'iPhone seul.
    var onAlone: () -> Void = {}
    /// Séance hors du plan (mini-séance, #205) : notée par l'appelant (séries faites), pas dans le journal.
    var onCompleted: (([SetLog]) -> Void)?

    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var clock = StrengthClock()
    @State private var startedAt = Date()
    @State private var endedAt: Date?
    @State private var lastBeep: Int?
    /// Temps en pause, retiré de la durée affichée à la fin.
    @State private var pausedSince: Date?
    @State private var pausedTotal: TimeInterval = 0
    /// Anti double appui (un 2e appui sauterait aussi la série suivante).
    @State private var lastTap = Date.distantPast
    /// « Tu t'arrêtes là ? »
    @State private var stopping = false
    @State private var stages = SessionStages(stages: [])
    /// Records lus au départ, avant que cette séance ne les change.
    @State private var records: [String: RenfoRecord]?
    @State private var guide: Exercise?
    /// Miroir : la montre n'a pas le même plan, l'iPhone ne suit pas.
    @State private var mismatch = false
    /// Miroir : premier état reçu de la montre.
    @State private var following = false
    /// La séance a démarré (la tâche d'ouverture ne la relance pas si l'écran réapparaît).
    @State private var didStart = false
    /// iPhone seul : la séance est enregistrée dans Santé à la fin (#190).
    @State private var recorder = PhoneWorkoutRecorder()
    private var mirror: GuidedMirror { GuidedMirror.shared }
    private var mirrored: Bool { mode == .mirror }

    private var exercises: [Exercise] { session.strength?.exercises ?? [] }
    private var current: Exercise? { clock.current(exercises) }
    private var totalSets: Int { exercises.reduce(0) { $0 + $1.setCount } }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            screen(now: context.date)
        }
        .task {
            guard !didStart else { return }
            didStart = true
            startedAt = .now
            stages = SessionStages.make(session)
            records = session.renfo?.wod.map { DemoMode.isOn ? RenfoRecords.demo(for: $0) : CoachStorage.loadMemory().renfoRecords }
            if mirrored {
                if let sync = mirror.live, sync.sessionId == session.id { follow(sync) }
            } else {
                clock.begin(exercises, at: .now, chrono: session.renfo?.chronoSegments ?? [])
            }
            UIApplication.shared.isIdleTimerDisabled = true   // l'écran reste allumé pendant la séance
            await run()
        }
        // Miroir : chaque état reçu de la montre remplace celui de l'iPhone.
        .onChange(of: mirror.sync) { _, sync in
            if mirrored, let sync, sync.sessionId == session.id { follow(sync) }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        // Appel, mémo vocal, autre app : la séance continue (#189). Seul l'utilisateur la met en pause.
        .sheet(item: $guide) { ExerciseGuideView(exercise: $0) }
        .statusBarHidden()
    }

    // MARK: Déroulé

    /// Fait avancer les minuteurs (« Prêt ? », série chronométrée, repos), bips 3-2-1 avant la fin.
    /// En miroir, l'iPhone avance au même rythme que la montre entre deux messages ; la fin vient de la montre.
    private func run() async {
        while !Task.isCancelled {
            if clock.finished && !mirrored { break }
            let now = Date.now
            var next = clock
            if next.tick(exercises, at: now), !(mirrored && next.finished) {
                clock = next
                GuidedSound.go.play()
                lastBeep = nil
                if clock.finished { completed(at: clock.finishedAt ?? now) }
            } else if clock.end != nil {
                let left = Int(clock.remaining(at: now).rounded(.up))
                if (1...3).contains(left), lastBeep != left {
                    lastBeep = left
                    GuidedSound.tick.play()
                }
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    /// État reçu de la montre.
    private func follow(_ sync: GuidedSync) {
        if sync.abandoned { dismiss(); return }
        guard let strength = sync.strength, sync.matches(exercises) else { mismatch = true; return }
        mismatch = false
        following = true
        if strength.step != clock.step || strength.setNumber != clock.setNumber { lastBeep = nil }
        clock = strength
        if strength.finished, endedAt == nil { endedAt = .now }
    }

    /// Bouton de l'écran : en miroir, envoyé à la montre (qui renvoie le nouvel état) ; sinon appliqué ici.
    private func act(_ command: GuidedCommand, local: () -> Void) {
        if mirrored { mirror.send(command); return }
        if command != .repsDown && command != .repsUp {
            let now = Date.now
            guard now.timeIntervalSince(lastTap) > 0.5 else { return }
            lastTap = now
        }
        local()
        lastBeep = nil
        if clock.finished { completed(at: .now) }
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

    /// « Passer » depuis la pause : la séance reprend sur l'étape suivante.
    private func skipFromPause() {
        if let since = pausedSince {
            pausedTotal += Date.now.timeIntervalSince(since)
            pausedSince = nil
        }
        clock.skip(exercises, at: .now)
        recorder.resume()   // « Passer » relance la séance : la pause s'arrête aussi pour Santé
    }

    /// « Terminer » : on garde ce qui est fait. Aucune série notée : rien n'est enregistré (comme « Abandonner »).
    private func finish() {
        guard !clock.done.isEmpty else { dismiss(); return }
        if clock.isPaused { togglePause() }
        clock.finish()
        completed(at: .now)
    }

    /// Séance finie : notée faite avec la part des séries notées (en miroir, c'est la montre qui l'enregistre).
    private func completed(at date: Date) {
        endedAt = date
        guard !mirrored, !clock.done.isEmpty else { return }
        let fraction = Self.doneFraction(done: clock.done.count, total: totalSets)
        if let onCompleted {
            onCompleted(clock.done)
        } else {
            store.recordGuided(session, doneFraction: fraction, sets: clock.done, chrono: clock.chronoResults,
                               at: date)
        }
        recorder.save(session, start: clock.launchedAt ?? startedAt, end: date)
    }

    /// Part faite : nil si toutes les séries sont notées.
    static func doneFraction(done: Int, total: Int) -> Double? {
        total > 0 && done < total ? Double(done) / Double(total) : nil
    }

    // MARK: Écrans

    private var stage: SessionStages.Stage? { stages.stage(at: clock.exerciseIndex) }
    private var minutes: Int { Int((clock.elapsed(at: .now) ?? 0) / 60) }
    private var progressLine: String { StopChoice.progress(minutes: minutes, planned: session.plannedMinutes) }
    private var fraction: Double { totalSets > 0 ? Double(clock.done.count) / Double(countedSets) : 0 }
    /// Séries de la séance, sans les tours en trop d'un max de tours.
    private var countedSets: Int {
        let spare = (clock.chrono ?? []).filter { $0.format == .amrap }.reduce(0) { $0 + $1.upper - $1.lower - $1.perRound * 3 }
        return max(1, totalSets - max(0, spare))
    }

    private func bars(now: Date) -> [StageBars.Bar] {
        var cap: Double?
        if let seg = clock.currentChrono(), let total = seg.capSec, let elapsed = clock.chronoElapsed(at: now) { cap = elapsed / Double(max(1, total)) }
        let fills = stages.fills(exercise: clock.exerciseIndex, set: clock.setNumber, sets: exercises.map(\.setCount), cap: cap)
        return zip(stages.stages, fills).map { .init(weight: Double($0.minutes), effort: $0.effort, fill: $1) }
    }

    @ViewBuilder private func screen(now: Date) -> some View {
        if clock.finished {
            FinishScreen(finish: finishLine) {
                if !mirrored { onFeedback() }
                dismiss()
            }
        } else if mirrored && (!following || mismatch) {
            GuidedWaitingScreen(mismatch: mismatch, onClose: { dismiss() }, onAlone: onAlone)
        } else if stopping {
            StopScreen(line: progressLine, fraction: fraction, isMini: onCompleted != nil, choose: stop, resume: { stopping = false; if clock.isPaused { togglePause() } })
        } else if clock.isPaused {
            PauseScreen(line: progressLine, resume: { act(.pause) { togglePause() } },
                        stop: mirrored ? nil : { stopping = true },
                        previous: clock.exerciseIndex == 0 && clock.setNumber == 1 ? nil : { act(.previous) { back() } },
                        skip: { act(.skip) { skipFromPause() } })
        } else {
            GuidedFrame(bars: bars(now: now), spoken: "\(stage?.title ?? ""), exercice \(min(clock.exerciseIndex + 1, exercises.count))",
                        onEffort: onEffort, silent: mirrored && mirror.isSilent(at: .now),
                        onReduce: mirrored ? { dismiss() } : nil, help: helpAction, main: mainButton,
                        pause: { act(.pause) { togglePause() } }) {
                body(now: now)
            }
            // Balayer vers la gauche passe au suivant, comme le bouton (#219).
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: Space.xl).onEnded { value in
                guard clock.step == .work, value.translation.width < -Space.xxl,
                      abs(value.translation.width) > abs(value.translation.height) else { return }
                act(.setDone) { clock.setDone(exercises, at: .now) }
            })
        }
    }

    /// Effort en cours : fond mangue. Entrée d'un bloc, souffle, étirements et pause : fond noir (DESIGN.md).
    private var onEffort: Bool { !clock.isPaused && stage?.kind != .cooldown && (clock.step == .work || clock.step == .timed) }

    /// « Comment faire ? » pendant une série seulement.
    private var helpAction: (() -> Void)? {
        guard clock.step == .work || clock.step == .timed, let ex = current else { return nil }
        return {
            // La fiche met la séance en pause (seule sur l'iPhone ; en miroir, la montre continue).
            if !mirrored, !clock.isPaused { togglePause() }
            guide = ex
        }
    }

    private var mainButton: (title: String, action: () -> Void) {
        let done: () -> Void = { act(.setDone) { clock.setDone(exercises, at: .now) } }
        switch clock.step {
        case .prepare, .ready: return ("C'est parti", { act(.skip) { clock.skip(exercises, at: .now) } })
        case .rest: return ("Je suis prêt", { act(.skip) { clock.skip(exercises, at: .now) } })
        default:
            if let seg = clock.currentChrono() {
                // Sur l'iPhone seul : un appui par tour. Avec la montre : un appui par exercice, comme sur elle.
                if mirrored { return ("Suivant", done) }
                return (seg.format == .amrap ? "+ 1 tour" : "Tour fini", { act(.setDone) { Self.finishRound(&clock, exercises, at: .now) } })
            }
            return (stage?.kind == .warmup || stage?.kind == .cooldown ? "Passer" : "Fait", done)
        }
    }

    /// Tous les exercices qui restent dans le tour sont faits.
    static func finishRound(_ clock: inout StrengthClock, _ exercises: [Exercise], at now: Date) {
        guard let seg = clock.currentChrono(), let round = clock.chronoRound else { return }
        var left = max(1, seg.perRound)
        while left > 0, clock.currentChrono() == seg, clock.chronoRound == round, !clock.finished {
            clock.setDone(exercises, at: now)
            left -= 1
        }
    }

    @ViewBuilder private func body(now: Date) -> some View {
        let seconds = Int(clock.remaining(at: now).rounded(.up))
        switch clock.step {
        case .prepare, .ready:
            StageIntro(title: stage?.title ?? "Prêt ?", cue: stage.map { SessionStages.cue($0.kind) } ?? "", seconds: seconds,
                       how: stage?.how ?? "", items: stage?.items ?? [])
        case .rest:
            RestScreen(seconds: seconds, next: current.map { ($0.name, Self.setSummary($0, set: clock.setNumber, reps: clock.reps, weight: clock.weight)) },
                       addTime: { act(.addRest) { clock.addRest() } }) {
                if let last = clock.correctable, let reps = last.reps { correction(last, reps: reps) }
            }
        case .timed where stage?.kind == .cooldown:
            StretchScreen(name: current?.name ?? "", seconds: seconds, next: nextName)
        case .timed where clock.currentChrono() == nil:
            TimedEffort(name: current?.name ?? "", exercise: current, seconds: seconds, next: nextName)
        default:
            if let seg = clock.currentChrono(), clock.chronoStart != nil { ChronoEffort(clock: clock, segment: seg, exercises: exercises, record: record, now: now, highlights: mirrored) }
            else { setBody }
        }
    }

    private var nextName: String? {
        let i = clock.exerciseIndex + 1
        return exercises.indices.contains(i) ? exercises[i].name : nil
    }

    /// Une série : le nombre de répétitions en géant.
    private var setBody: some View {
        let count = current?.setCount ?? 1
        return VStack(spacing: Space.m) {
            HStack(spacing: Space.m) {
                Text("Série \(clock.setNumber) sur \(count)").font(.number).frame(maxWidth: .infinity, alignment: .leading)
                if count <= 6 {
                    HStack(spacing: Space.xs) {
                        ForEach(1...max(1, count), id: \.self) { i in
                            Capsule().fill(i < clock.setNumber ? Theme.onAccent : i == clock.setNumber ? Theme.text : Theme.accentShade)
                                .frame(width: Space.xl, height: Space.s)
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
            Spacer(minLength: 0)
            Text(current?.name ?? "").font(.screenTitle).multilineTextAlignment(.center).minimumScaleFactor(0.7)
            GiantNumber(value: "\(clock.reps)")
                .accessibilityLabel("\(clock.reps) répétitions")
            Text([clock.weight > 0 ? "\(clock.weight.clean) kg" : nil, current?.notes, SessionStages.cue(stage?.kind ?? .plain)]
                .compactMap { $0 }.joined(separator: ". ").replacingOccurrences(of: "..", with: "."))
                .font(.strong).multilineTextAlignment(.center)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.onAccent)
    }

    private func back() {
        if let since = pausedSince { pausedTotal += Date.now.timeIntervalSince(since); pausedSince = nil }
        clock.previous(exercises, at: .now)
        recorder.resume()
    }

    /// − / + : les répétitions vraiment faites à la série qu'on vient de finir (noté dans le journal).
    private func correction(_ last: SetLog, reps: Int) -> some View {
        HStack(spacing: Space.m) {
            (Text("Série \(last.setNumber) : ") + Text("\(reps) reps").bold())
                .font(.text).foregroundStyle(Theme.text).monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Série \(last.setNumber) : \(reps) répétitions faites")
            stepButton("minus", label: "Une répétition de moins", disabled: reps == 0) {
                act(.repsDown) { clock.adjustLastReps(by: -1) }
            }
            stepButton("plus", label: "Une répétition de plus", disabled: false) {
                act(.repsUp) { clock.adjustLastReps(by: 1) }
            }
        }
        .padding(.leading, Space.l)
        .padding(.trailing, Space.m)
        .padding(.vertical, Space.s)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
    }

    private func stepButton(_ icon: String, label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(Theme.guidedControlIcon)
                .foregroundStyle(Theme.text)
                .frame(width: Theme.primaryButtonHeight, height: Theme.primaryButtonHeight)
                .overlay { if !disabled { Circle().strokeBorder(Theme.controlStroke, lineWidth: Theme.controlStrokeWidth) } }
        }
        .disabled(disabled)
        .accessibilityLabel(label)
    }

    /// « Série 3 sur 3 · 10 reps · 8 kg » (ou la durée pour un exercice chronométré).
    static func setSummary(_ ex: Exercise, set: Int, reps: Int, weight: Double) -> String {
        var parts = ["Série \(set) sur \(ex.setCount)"]
        if let duration = ex.durationSec { parts.append(Durations.label(duration)) }
        else if reps > 0 { parts.append("\(reps) reps") }
        if weight > 0 { parts.append("\(weight.clean) kg") }
        return parts.joined(separator: " · ")
    }

    // MARK: Fin

    /// « Tu t'arrêtes là ? » : la réponse.
    private func stop(_ choice: StopChoice) {
        switch choice {
        case .counts: finish()
        case .apart:
            // Gardée dans Santé seulement : la séance du jour reste à faire.
            recorder.save(session, start: clock.launchedAt ?? startedAt, end: pausedSince ?? .now)
            dismiss()
        case .erase: dismiss()
        }
    }

    private var finishLine: SessionFinish {
        let active = (endedAt ?? .now).timeIntervalSince(startedAt) - pausedTotal - TimeInterval(StartCountdown.seconds)
        return .make(session, minutes: max(1, Int((active / 60).rounded())), doneAll: fraction >= 0.9,
                     results: clock.chronoResults ?? [], records: records ?? [:], recordsRead: records != nil)
    }

    /// Record du défi, pour la course contre soi-même.
    private var record: RenfoRecord? { session.renfo?.wod.flatMap { RenfoRecords.record(for: $0, in: records ?? [:]) } }
}
