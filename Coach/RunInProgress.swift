// RunInProgress.swift — course lancée depuis l'iPhone (#152). Elle tourne dans l'app Exercice de la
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
    }

    private(set) var state: State?
    /// Demande d'ouvrir la page (départ, bandeau, « En cours sur ta montre ») : la racine la présente.
    private(set) var openToken = 0

    /// Une course abandonnée sur la montre n'envoie rien : passé ce délai, elle n'est plus « en cours ».
    static let lifetime: TimeInterval = 3 * 3600
    private static let key = "runInProgress"

    @ObservationIgnored private let defaults: UserDefaults?

    /// `defaults == nil` : rien n'est lu ni écrit (mode démo, tests).
    init(defaults: UserDefaults? = DemoMode.isOn ? nil : .standard) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: Self.key) {
            state = try? JSONDecoder().decode(State.self, from: data)
        }
    }

    /// Course envoyée à la montre : elle est en cours, et sa page s'ouvre.
    func start(_ sessionId: String, at now: Date = .now) {
        state = State(sessionId: sessionId, startedAt: now)
        save()
        openToken += 1
    }

    /// Rouvre la page d'une course en cours.
    func open() {
        guard state != nil else { return }
        openToken += 1
    }

    /// « Course terminée » : plus de page ni de bandeau, « Démarrer » revient.
    func end() {
        state = nil
        save()
    }

    /// Course en cours à `now` (nil après `lifetime`).
    func sessionId(at now: Date = .now) -> String? {
        guard let state, now.timeIntervalSince(state.startedAt) < Self.lifetime else { return nil }
        return state.sessionId
    }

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
    /// Course lancée depuis l'iPhone, encore dans le plan et pas encore notée faite (#152).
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
    /// Course lancée depuis l'iPhone, en cours dans l'app Exercice.
    let run: Bool
    let reopen: (() -> Void)?

    var running: Bool { guided || run }

    init(_ session: PlannedSession, store: PlanStore) {
        let id = session.id
        guided = GuidedMirror.shared.live?.sessionId == id
        run = store.runInProgress()?.id == id
        if guided && GuidedRunView.canGuide(session) {
            reopen = { GuidedMirror.shared.reopen(id) }
        } else if run {
            reopen = { RunInProgress.shared.open() }
        } else {
            reopen = nil
        }
    }
}
