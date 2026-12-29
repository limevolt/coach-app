// RunInProgress.swift — course lancée depuis l'iPhone ou la montre (#152). Elle tourne dans l'app Exercice de la
// montre, qui ne renvoie rien à Coach pendant la séance. L'iPhone retient seulement qu'une course est
// en cours, pour se comporter comme pour le renfo et le circuit : page « Course en cours » qui s'ouvre
// au départ, bandeau en bas quand on la ferme, « En cours sur ta montre » à la place de « Démarrer ».
// Fin : course notée faite (Coach ou Santé), « Course terminée » sur la page, ou après `lifetime`.

import Foundation
import Observation

@MainActor
@Observable
final class RunInProgress {
    static let shared = RunInProgress()

    struct State: Codable, Equatable {
        var sessionId: String
        var startedAt: Date
        /// Envoyée à la montre, pas encore commencée là-bas.
        var waiting: Bool?
    }

    private(set) var state: State?
    /// Demande d'ouvrir la page (départ, bandeau, « En cours sur ta montre ») : la racine la présente.
    private(set) var openToken = 0

    /// Une course abandonnée sur la montre n'envoie rien : passé ce délai, elle n'est plus « en cours ».
    static let lifetime: TimeInterval = 3 * 3600
    /// Jamais commencée sur la montre : l'attente s'arrête, comme la recherche d'une activité dans Santé.
    static let waitingLifetime = HealthLinking.launchAfter
    static let key = "runInProgress"
    static let endedKey = "runInProgressEndedAt"
    /// Fin de la dernière course : un départ plus ancien, reçu en retard de la montre, ne la rouvre pas.
    private var endedAt: Date?

    @ObservationIgnored private let defaults: UserDefaults?

    /// `defaults == nil` : rien n'est lu ni écrit (mode démo, tests).
    init(defaults: UserDefaults? = DemoMode.isOn ? nil : .standard) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: Self.key) {
            state = try? JSONDecoder().decode(State.self, from: data)
        }
        endedAt = defaults?.object(forKey: Self.endedKey) as? Date
    }

    /// Course envoyée à la montre : elle est en cours, et sa page s'ouvre.
    /// `waiting` : la course s'ouvre prête sur la montre, il reste à toucher « Commencer ».
    func start(_ sessionId: String, at now: Date = .now, waiting: Bool = false) {
        // « Commencer » déjà touché sur la montre pendant l'envoi : elle est partie, on n'attend plus rien.
        if waiting, let state, state.sessionId == sessionId, state.waiting != true, state.startedAt >= now { return }
        state = State(sessionId: sessionId, startedAt: now, waiting: waiting ? true : nil)
        save()
        openToken += 1
    }

    /// « Commencer » touché sur la montre (`RunStart`) : même effet que « Démarrer » sur l'iPhone. Ignoré si le
    /// message arrive deux fois, si la course est finie depuis, ou si elle est trop ancienne.
    func receive(_ data: Data, now: Date = .now) {
        guard let run = try? JSONDecoder().decode(RunStart.self, from: data),
              now.timeIntervalSince(run.startedAt) < Self.lifetime,
              endedAt.map({ run.startedAt > $0 }) ?? true,
              state.map({ run.startedAt > $0.startedAt }) ?? true else { return }
        // Même course relancée (départ annulé, puis « Commencer » de nouveau) : nouvelle heure, sans rouvrir la page.
        if sessionId(at: now) == run.sessionId {
            state = State(sessionId: run.sessionId, startedAt: run.startedAt)
            return save()
        }
        start(run.sessionId, at: run.startedAt)
    }

    /// Course menée par Coach (#244) : ses chiffres, tant que la montre les envoie.
    private(set) var live: RunLive?
    private(set) var liveAt: Date?
    /// Course abandonnée sur la montre.
    @ObservationIgnored var onAbandoned: ((String) -> Void)?
    /// Sans nouvelle depuis ce délai, les chiffres ne sont plus montrés : ils seraient faux.
    static let liveLifetime: TimeInterval = 20

    func receiveLive(_ data: Data, now: Date = .now) {
        guard let run = try? JSONDecoder().decode(RunLive.self, from: data) else { return }
        if run.ended {
            if run.abandoned == true { onAbandoned?(run.sessionId) }
            // La fin d'un premier essai, arrivée après un nouveau départ : elle ne le concerne pas.
            guard state.map({ run.activeSince >= $0.startedAt.addingTimeInterval(-60) }) ?? true else { return }
            live = nil
            liveAt = nil
            if state?.sessionId == run.sessionId { end(at: now) }
            return
        }
        // Gardée par le système et reçue en retard : ses chiffres sont faux, mais la course a bien commencé.
        let age = now.timeIntervalSince(run.sentAt ?? now)
        guard age < Self.liveLifetime || sessionId(at: now) == run.sessionId else { return }
        // Deux chemins, deux vitesses : un état plus ancien que celui affiché ne le remplace pas.
        if let shown = live?.sentAt, live?.sessionId == run.sessionId, let sent = run.sentAt, sent < shown { return }
        if age < Self.liveLifetime {
            live = run
            liveAt = min(now, run.sentAt ?? now)
        }
        if let state, state.waiting == true, state.sessionId == run.sessionId, run.activeSince >= state.startedAt.addingTimeInterval(-60) {
            self.state = State(sessionId: run.sessionId, startedAt: run.activeSince)
            save()
        }
        // iPhone ouvert en cours de route : la page se rattrape.
        if sessionId(at: now) != run.sessionId, endedAt.map({ run.activeSince > $0 }) ?? true { start(run.sessionId, at: run.activeSince) }
    }

    func liveRun(_ sessionId: String, at now: Date = .now) -> RunLive? {
        guard let live, live.sessionId == sessionId, let liveAt, now.timeIntervalSince(liveAt) < Self.liveLifetime else { return nil }
        return live
    }

    /// Rouvre la page d'une course en cours.
    func open() {
        guard state != nil else { return }
        openToken += 1
    }

    /// « Course terminée » : plus de page ni de bandeau, « Démarrer » revient.
    func end(at now: Date = .now) {
        state = nil
        endedAt = now
        defaults?.set(now, forKey: Self.endedKey)
        save()
    }

    /// Course en cours à `now` (nil après `lifetime`).
    func sessionId(at now: Date = .now) -> String? {
        // Plus de 3 h de course : tant que ses chiffres arrivent, elle est en cours.
        if let state, liveRun(state.sessionId, at: now) != nil { return state.sessionId }
        guard let state, now.timeIntervalSince(state.startedAt) < (state.waiting == true ? Self.waitingLifetime : Self.lifetime) else { return nil }
        return state.sessionId
    }

    /// Envoyée à la montre, pas encore commencée.
    func isWaiting(_ sessionId: String) -> Bool { state?.sessionId == sessionId && state?.waiting == true }

    private func save() {
        guard let defaults else { return }
        if let state, let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }
}

extension PlanStore {
    /// Course lancée depuis l'iPhone ou la montre, encore dans le plan et pas encore notée faite (#152).
    func runInProgress(at now: Date = .now) -> PlannedSession? {
        runInProgress(at: now, tracker: RunInProgress.shared)
    }

    func runInProgress(at now: Date, tracker: RunInProgress) -> PlannedSession? {
        guard let id = tracker.sessionId(at: now), !isDone(id),
              let session = plan?.sessions.first(where: { $0.id == id })?.effective,
              session.type == .run else { return nil }
        return session
    }
}

/// « Démarrer » d'une séance : en cours sur la montre (renfo, circuit #146 ou course #152), et quoi rouvrir.
@MainActor
struct WatchRunningState {
    /// Renfo ou circuit qui tourne sur la montre (suivi par l'iPhone).
    let guided: Bool
    /// Course lancée depuis l'iPhone ou la montre, en cours dans l'app Exercice.
    let run: Bool
    /// La montre attend « Commencer ».
    let waiting: Bool
    let reopen: (() -> Void)?

    var running: Bool { guided || run }

    init(_ session: PlannedSession, store: PlanStore) {
        let id = session.id
        guided = GuidedMirror.shared.live?.sessionId == id
        run = store.runInProgress()?.id == id
        waiting = run && RunInProgress.shared.isWaiting(id)
        if guided && GuidedRunView.canGuide(session) {
            reopen = { GuidedMirror.shared.reopen(id) }
        } else if run {
            reopen = { RunInProgress.shared.open() }
        } else {
            reopen = nil
        }
    }
}
