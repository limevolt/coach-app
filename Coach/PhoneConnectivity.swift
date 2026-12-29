// PhoneConnectivity.swift — échanges iPhone ⇄ montre (local, via Bluetooth/Wi-Fi)

import Foundation
import HealthKit
import WatchConnectivity

/// Résultat de « Démarrer l'entraînement ».
enum WatchStartResult: Equatable {
    case sent                 // Coach est ouvert sur la montre, la séance y démarre
    case failed(String)       // la montre n'a rien reçu ; raison affichée à l'utilisateur
    case unanswered(String)   // jointe, mais sans réponse : elle démarre peut-être

    var isSent: Bool { self == .sent }
    var isImpossible: Bool { if case .failed = self { true } else { false } }
}

/// Reprend une attente une seule fois (réponse, erreur ou délai dépassé).
private final class Once: @unchecked Sendable {
    private var continuation: CheckedContinuation<Bool, Never>?
    private let lock = NSLock()
    init(_ continuation: CheckedContinuation<Bool, Never>) { self.continuation = continuation }
    func resume(_ value: Bool) {
        lock.lock(); defer { lock.unlock() }
        continuation?.resume(returning: value)
        continuation = nil
    }
}

@MainActor
final class PhoneConnectivity: NSObject, WCSessionDelegate {
    static let shared = PhoneConnectivity()

    /// Journal de séance envoyé par la montre (JSON d'un SessionLog).
    var onLog: ((Data) -> Void)?
    /// La montre a besoin du plan (app ouverte, réinstallée, de nouveau joignable) : l'iPhone le renvoie (#107).
    var onNeedsData: (() -> Void)?
    /// « Commencer » d'une course touché sur la montre (JSON d'un RunStart) : séance lancée depuis Coach (#236).
    var onRunStart: ((Data) -> Void)?
    /// Réponse touchée sur la montre à une question du coach (#290).
    var onAnswer: ((CoachAsk.Answer) -> Void)?

    /// Une montre avec Coach est jumelée : « Démarrer » lance la séance sur la montre ; sinon l'iPhone la
    /// mène seul (séance guidée, #130). Mode démo (captures) : comme avec une montre.
    var hasWatch: Bool {
        if DemoMode.isOn { return DemoMode.hasWatch }
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        return session.activationState == .activated && session.isPaired && session.isWatchAppInstalled
    }

    /// La montre répond tout de suite (sinon, elle reçoit le plan à sa prochaine connexion).
    var isWatchReachable: Bool { WCSession.isSupported() && WCSession.default.isReachable }

    private var pending: [String: Any]?
    /// Dernière demande « Démarrer sur la montre », gardée dans le contexte tant qu'elle est récente.
    private var startRequest: StartRequest?
    /// Le dernier envoi du plan à la montre a échoué.
    private(set) var lastSendFailed = false

    /// Séance du plan demandée par « Démarrer » il y a peu : elle reste dans chaque envoi à la montre (#190).
    var recentStartSessionId: String? {
        if let startingId { return startingId }
        guard let startRequest, !startRequest.isTimer, startRequest.isFresh(now: .now) else { return nil }
        return startRequest.id
    }
    /// Séance en cours de départ (pendant l'attente des autorisations Santé) : gardée dans les envois.
    private var startingId: String?
    private let healthStore = HKHealthStore()

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Envoie les séances et la liste des séances faites à la montre.
    /// Le contexte remplace entièrement le précédent : tout part à chaque fois.
    func sendWatchData(sessions: Data, doneIds: [String], resetAt: Date?, extras: WatchExtras = WatchExtras()) {
        pending = Self.context(sessions: sessions, doneIds: doneIds, resetAt: resetAt, extras: extras,
                               start: startRequest, now: .now)
        flush()
    }

    /// Contenu envoyé à la montre. `sentAt` : chaque envoi est nouveau, même si le plan n'a pas changé
    /// (montre réinstallée, #107). La demande « Démarrer » reste tant qu'elle est récente.
    static func context(sessions: Data, doneIds: [String], resetAt: Date?, extras: WatchExtras = WatchExtras(),
                        start: StartRequest?, now: Date) -> [String: Any] {
        // Séances compressées (#190) : `sessions` vient de `PlanStore.watchSessionsPayload`.
        var context: [String: Any] = [WatchPayload.sessionsKey: sessions, "done": doneIds,
                                      "sentAt": now.timeIntervalSince1970]
        context[WatchExtras.messageKey] = try? Coding.compactEncoder.encode(extras)
        if let resetAt { context["resetAt"] = resetAt.timeIntervalSince1970 }
        if let start, start.isFresh(now: now), let data = try? Coding.compactEncoder.encode(start) {
            context["start"] = data
        }
        return context
    }

    /// Lance la séance sur la montre (#5) :
    /// 1. vérifie que Coach peut enregistrer des entraînements dans Santé (obligatoire pour réveiller la montre) ;
    /// 2. met la demande dans le contexte (reçu même si l'app montre se lance après) ;
    /// 3. si la montre est joignable, l'envoie aussi en message direct, avec accusé de réception ;
    /// 4. réveille Coach sur la montre (`startWatchApp`).
    /// Réussi si la montre s'est ouverte OU a accusé réception (Coach déjà ouvert).
    func startOnWatch(_ request: StartRequest, configuration: HKWorkoutConfiguration) async -> WatchStartResult {
        guard WCSession.isSupported() else { return .failed("Cet iPhone ne peut pas joindre de montre.") }
        let session = WCSession.default
        guard session.activationState == .activated else {
            return .failed("La liaison avec la montre démarre. Réessaie dans quelques secondes.")
        }
        guard session.isPaired else { return .failed("Aucune Apple Watch n'est jumelée à cet iPhone.") }
        guard session.isWatchAppInstalled else {
            return .failed("Coach n'est pas installé sur la montre. Relance « Mettre a jour Coach ».")
        }
        // Un envoi demandé par la montre pendant l'attente garde déjà la séance (#190).
        if !request.isTimer { startingId = request.id }
        defer { if startingId == request.id { startingId = nil } }
        if let problem = await ensureWorkoutSharing() { return .failed(problem) }

        startRequest = request
        guard let data = try? Coding.compactEncoder.encode(request) else { return .failed("Envoi impossible.") }
        var context = pending ?? session.applicationContext
        context["start"] = data
        pending = context
        flush()

        let reachable = session.isReachable
        let ack = Task { reachable ? await self.sendWithAck(context, through: session) : false }
        let opened: Result<Void, Error> = await withCheckedContinuation { continuation in
            healthStore.startWatchApp(with: configuration) { success, error in
                continuation.resume(returning: success ? .success(()) : .failure(error ?? CocoaError(.featureUnsupported)))
            }
        }
        if case .success = opened { return .sent }
        if await ack.value { return .sent }
        if case .failure(let error) = opened {
            print("Ouverture de Coach sur la montre impossible : \(error)")
        }
        if lastSendFailed {
            return .failed("Le plan n'a pas pu être envoyé à la montre. Ouvre Coach sur la montre, puis réessaie.")
        }
        let silent = "La montre ne répond pas. Vérifie qu'elle est au poignet, déverrouillée et près de l'iPhone, ou ouvre Coach dessus : la séance sera en haut."
        // Jointe sans réponse : elle a pu recevoir la demande.
        return reachable ? .unanswered(silent) : .failed(silent)
    }

    /// « Continuer sur l'iPhone seul » : la demande de départ est retirée du contexte de la montre,
    /// pour qu'elle ne lance pas la même séance plus tard (#142).
    func cancelStart() {
        startRequest = nil
        var context = pending ?? WCSession.default.applicationContext
        guard context["start"] != nil else { return }
        context["start"] = nil
        pending = context
        flush()
    }

    /// `startWatchApp` exige l'autorisation d'enregistrer des entraînements. Demandée une fois ;
    /// renvoie un message si elle est refusée.
    private func ensureWorkoutSharing() async -> String? {
        guard HKHealthStore.isHealthDataAvailable() else { return "Santé n'est pas disponible sur cet iPhone." }
        let workout = HKObjectType.workoutType()
        // Même demande que partout ailleurs (#108), y compris pour qui avait déjà autorisé les entraînements :
        // la montre n'aura plus rien à demander. Rien ne s'affiche si tout a déjà reçu une réponse.
        try? await HealthPermissions.request(healthStore)
        guard healthStore.authorizationStatus(for: workout) == .sharingAuthorized else {
            return "Autorise Coach à enregistrer tes entraînements : Réglages › Santé › Accès aux données et appareils › Coach."
        }
        return nil
    }

    /// Message direct avec accusé de réception de la montre (4 s maximum).
    private func sendWithAck(_ message: [String: Any], through session: WCSession) async -> Bool {
        await withCheckedContinuation { continuation in
            let once = Once(continuation)
            session.sendMessage(message, replyHandler: { _ in once.resume(true) },
                                errorHandler: { _ in once.resume(false) })
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { once.resume(false) }
        }
    }

    private func flush() {
        guard let context = pending, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        do {
            try session.updateApplicationContext(context)
            pending = nil
            lastSendFailed = false
        } catch {
            // Plus silencieux (#190) : « Démarrer » dit que le plan n'est pas parti.
            lastSendFailed = true
            print("Envoi montre impossible : \(error)")
        }
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.flush() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    /// App installée (ou réinstallée) sur la montre : elle repart sans plan, on le renvoie (#107).
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        let installed = session.isWatchAppInstalled
        Task { @MainActor in
            if installed { self.onNeedsData?() } else { self.flush() }
        }
    }

    /// Derniers chiffres de la course, gardés par le système quand le message direct n'est pas passé.
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let live = applicationContext[RunLive.messageKey] as? Data else { return }
        Task { @MainActor in RunInProgress.shared.receiveLive(live) }
    }

    /// Demande « needData » de la montre (à son ouverture, #107), ou état de la séance guidée (#130).
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let guided = message[GuidedSync.messageKey] as? Data {
            Task { @MainActor in
                GuidedMirror.shared.receive(guided)
                // Renfo ou circuit lancé sur la montre : la course d'avant (annulée dans Exercice) n'est plus en cours.
                if GuidedMirror.shared.live != nil, RunInProgress.shared.state != nil { RunInProgress.shared.end() }
            }
            return
        }
        if let run = message[RunStart.messageKey] as? Data {
            Task { @MainActor in
                RunInProgress.shared.receive(run)
                self.onRunStart?(run)
            }
            return
        }
        if let live = message[RunLive.messageKey] as? Data {
            Task { @MainActor in RunInProgress.shared.receiveLive(live) }
            return
        }
        if let answer = Self.answer(message) {
            Task { @MainActor in self.onAnswer?(answer) }
            return
        }
        guard message["needData"] != nil else { return }
        Task { @MainActor in self.onNeedsData?() }
    }

    private nonisolated static func answer(_ info: [String: Any]) -> CoachAsk.Answer? {
        (info[CoachAsk.answerKey] as? Data).flatMap { try? JSONDecoder().decode(CoachAsk.Answer.self, from: $0) }
    }

    /// La page de la course est affichée : la montre envoie ses chiffres en continu (à répéter).
    func sendRunWatching() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage([RunLive.watchingKey: true], replyHandler: nil, errorHandler: nil)
    }

    /// Arrête la course menée par la montre. Vrai seulement quand elle a dit que la course est finie.
    func stopRun(_ sessionId: String) async -> Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable,
              let data = try? JSONEncoder().encode(RunStop(sessionId: sessionId, askedAt: .now)) else { return false }
        session.sendMessage([RunStop.messageKey: data], replyHandler: nil, errorHandler: nil)
        let limit = Date.now.addingTimeInterval(RunStop.lifetime + 2)
        while Date.now < limit {
            if RunInProgress.shared.sessionId() != sessionId { return true }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return false
    }

    /// Bouton de la séance guidée sur l'iPhone (pause, passer…) : envoyé à la montre, qui mène la séance.
    func sendGuided(_ command: GuidedCommand) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage([GuidedSync.commandKey: command.rawValue], replyHandler: nil, errorHandler: nil)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        replyHandler(["ok": true])
        guard message["needData"] != nil else { return }
        Task { @MainActor in self.onNeedsData?() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let log = userInfo["log"] as? Data
        let run = userInfo[RunStart.messageKey] as? Data
        let answer = Self.answer(userInfo)
        let live = userInfo[RunLive.messageKey] as? Data
        Task { @MainActor in
            if let log { self.onLog?(log) }
            if let answer { self.onAnswer?(answer) }
            if let run {
                RunInProgress.shared.receive(run)
                self.onRunStart?(run)
            }
            // La fin d'une course, reçue après son départ.
            if let live { RunInProgress.shared.receiveLive(live) }
        }
    }
}
