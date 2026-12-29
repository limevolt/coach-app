// PlanStore.swift — plan et journaux, stockés uniquement sur l'iPhone
// Les anciens minuteurs libres (timers.json) ne sont plus montrés (#285) : le fichier reste, et dans la sauvegarde.

import Foundation
import HealthKit
import Observation

@Observable
@MainActor
final class PlanStore {
    var plan: TrainingPlan? { didSet { linksCache = nil; miniCache = nil; forgetProgress() } }
    var logs: [SessionLog] = [] { didSet { linksCache = nil; miniCache = nil; forgetProgress() } }
    var status: String?
    /// Mises à jour de la montre en cours (création, resynchronisation, réinitialisation).
    private var activeSyncs = 0
    var isSyncing: Bool { activeSyncs > 0 }
    /// Annule l'opération WorkoutKit en cours : une seule à la fois (#67).
    @ObservationIgnored private var cancelWatchWork: (() -> Void)?
    /// Fin réelle de la dernière opération WorkoutKit (même annulée) : la suivante l'attend (#71).
    @ObservationIgnored private var watchChain: Task<Void, Never>?
    /// Message affiché en alerte (ex. après « Ouvrir avec Coach »).
    /// Fenêtre de Coach à montrer par-dessus l'app (`CoachNoticeHost`).
    var notice: CoachNotice?
    /// Séances adaptées dans l'app : leur version d'origine (pour pouvoir y revenir).
    private(set) var originals: [String: SessionOriginal] = [:]
    /// Séance telle qu'elle était avant le choix d'une durée (#1) : une nouvelle durée repart toujours d'elle.
    /// Avec la version adaptée enregistrée : si le coach change la séance ensuite, la version de départ est oubliée.
    private(set) var durationBases: [String: DurationBase] = [:]

    /// Conversation avec le coach (#286), et le dernier changement qu'on peut annuler.
    private(set) var thread = ChatThread()
    /// Bloc course (#293) : ce que le coach peut proposer, et le bloc en cours (`refreshRaceFocus`).
    var focusOffer: RaceFocusOffer?
    var raceFocus: RaceFocus?
    var focusRuns = 0
    /// Changements qu'on peut encore retirer (#286), et celui que le bandeau montre.
    private(set) var undos: [PlanUndo] = []
    private(set) var undoShown: UUID?
    /// Fichier des annulations présent mais pas encore lisible (iPhone verrouillé).
    @ObservationIgnored private var undosUnread = false
    /// « Plus tard » : aucune question du coach avant cette heure.
    @ObservationIgnored var questionsWaitUntil: Date?

    private var planURL: URL { directory.appending(path: "plan.json") }
    private var logsURL: URL { directory.appending(path: "logs.json") }
    private var originalsURL: URL { directory.appending(path: "originals.json") }
    private var activitiesURL: URL { directory.appending(path: "activities.json") }

    /// Séances Santé de la semaine affichée (#54), et les choix de l'utilisateur à leur sujet.
    /// Gardées sur l'iPhone (`activities.json`) : une séance faite avec une autre app reste faite,
    /// même quand elle sort de la période relue dans Santé.
    private(set) var healthActivities: [HealthActivity] = [] { didSet { linksCache = nil; miniCache = nil; forgetProgress() } }
    private(set) var activityChoices = ActivityChoices() { didSet { linksCache = nil; miniCache = nil; forgetProgress() } }

    /// Dossier des fichiers (plan, journaux…) et réglages : ceux de l'app, ou temporaires dans les tests (#80).
    let directory: URL
    private let defaults: UserDefaults
    /// Version du moteur qui a calculé chaque plan, par identifiant de plan (#191).
    private(set) var engineVersions: [String: Int] = [:]
    /// Faux dans les tests (#80) : ni montre, ni WorkoutKit, ni Santé, ni profil du coach.
    let connectsToWatch: Bool
    /// Réglages, profil et mémoire du coach : comme `connectsToWatch`, sauf pour l'équipe de sportifs fictifs (#165).
    let readsCoachFiles: Bool
    /// L'heure du coach ; avancée jour après jour par les sportifs fictifs (#165).
    @ObservationIgnored var clock: () -> Date = { .now }

    /// `directory`, `defaults`, `connectsToWatch` : seulement pour les tests, qui ne doivent jamais toucher
    /// au plan réel ni à la montre (#80).
    init(directory: URL = .documentsDirectory, defaults: UserDefaults = .standard, connectsToWatch: Bool = true,
         readsCoachFiles: Bool? = nil) {
        self.readsCoachFiles = readsCoachFiles ?? connectsToWatch
        self.directory = directory
        self.defaults = defaults
        self.connectsToWatch = connectsToWatch
        engineVersions = defaults.dictionary(forKey: Self.engineVersionsKey) as? [String: Int] ?? [:]
        if !connectsToWatch {
            // Tests : jamais WorkoutKit, même si un test oublie de remplacer ces deux fonctions.
            runSync = { _ in "" }
            runRemoveAll = {}
        }
        if DemoMode.isOn {
            // Captures automatiques : plan de démo en mémoire, rien d'autre.
            plan = DemoCoach.plan ?? DemoMode.plan
            logs = (DemoCoach.isOn ? DemoCoach.doneIds : DemoMode.doneIds).enumerated().map { i, id in
                var log = SessionLog(id: UUID(), sessionId: id, completedAt: .now.addingTimeInterval(Double(i)), rpe: DemoMode.coachTalks ? nil : 6)
                // Séance d'un jour passé : faite ce jour-là (progrès, #220).
                if DemoMode.painZone == nil, let day = plan?.sessions.first(where: { $0.id == id })?.startDate, day < Calendar.current.startOfDay(for: .now) {
                    log.completedAt = day
                }
                // Même douleur sur chaque séance faite : conseil « deuxième alerte » sur l'accueil (#44).
                log.pain = DemoMode.painZone.map { SessionPain(zone: $0, marked: false) }
                return log
            }
            healthActivities = Self.demoActivities()
            // « …:demo-s1 » : séance lancée depuis Coach, reliée d'office (#236).
            for (i, spec) in DemoMode.activitySpecs.enumerated() {
                let p = spec.split(separator: ":").map(String.init)
                if let id = p.dropFirst(4).first(where: { !$0.hasPrefix("km") }), let a = healthActivities.first(where: { $0.id == "demo-activity-\(i)" }) {
                    activityChoices.recordLaunch(id, at: a.start)
                }
            }
            return
        }
        loadFiles()
        guard connectsToWatch else { return }
        PhoneConnectivity.shared.onLog = { [weak self] data in
            guard let self, let log = try? Coding.decoder.decode(SessionLog.self, from: data) else { return }
            // Fait avant une réinitialisation mais arrivé après : il reste à l'ancien plan (#14).
            self.receiveWatchLog(log)
        }
        // « Commencer » d'une course touché sur la montre : séance lancée depuis Coach (#236).
        PhoneConnectivity.shared.onRunStart = { [weak self] data in
            guard let run = try? JSONDecoder().decode(RunStart.self, from: data) else { return }
            self?.recordLaunch(run.sessionId, at: run.startedAt)
        }
        RunInProgress.shared.onAbandoned = { [weak self] in self?.cancelLaunch($0) }
        PhoneConnectivity.shared.onAnswer = { [weak self] answer in Task { await self?.answerFromWatch(answer) } }
        // La montre redemande le plan (ouverture, réinstallation, de nouveau joignable) : renvoyé tout de suite (#107).
        PhoneConnectivity.shared.onNeedsData = { [weak self] in self?.answerWatchRequest() }
        PhoneConnectivity.shared.activate()
    }

    /// Plan, version d'origine, journaux, activités et chronos lus sur le disque.
    private func loadFiles() {
        if let data = try? Data(contentsOf: planURL) {
            plan = try? Coding.decoder.decode(TrainingPlan.self, from: data)
            plan = plan.map { Self.withoutRunInPlace($0, coachProfile: readsCoachFiles) }
        }
        if let data = try? Data(contentsOf: originalsURL),
           let file = try? Coding.decoder.decode(OriginalsFile.self, from: data),
           file.planKey == plan?.key {
            originals = file.items
            durationBases = file.durationBases ?? [:]
        }
        if let data = try? Data(contentsOf: logsURL) {
            logs = (try? Coding.decoder.decode([SessionLog].self, from: data)) ?? []
        }
        loadMini()
        loadThread()
        loadUndos()
        if let data = try? Data(contentsOf: activitiesURL),
           let decoded = try? Coding.decoder.decode(ActivityFile.self, from: data) {
            activityChoices = decoded.choices
            healthActivities = decoded.activities
            migrateAutoLinks()
        } else if !FileManager.default.fileExists(atPath: activitiesURL.path) {
            // Rien d'une version précédente : rien à migrer (#236).
            defaults.set(true, forKey: Self.autoLinksMigratedKey)
        }
        // Pas de plan (réinitialisé avant la mise à jour) : rien à garder, et le prochain plan ne migre rien.
        if plan == nil, !FileManager.default.fileExists(atPath: planURL.path) {
            defaults.set(true, forKey: Self.autoLinksMigratedKey)
        }
    }

    // MARK: Sauvegarde complète (#238)

    /// Un calcul ou une écriture du plan est en cours : pas de restauration maintenant (elle serait réécrite).
    var isBusyForRestore: Bool { activeSyncs > 0 || planUpdateRunning || adaptationsPending > 0 }

    /// Après une restauration : tout est relu depuis le disque, dans ce même store (jamais deux stores qui
    /// écrivent les mêmes fichiers) ; les lectures en cours ne publient plus rien ; plan renvoyé à la montre.
    func reloadFromDisk() {
        refreshGeneration += 1
        plan = nil
        originals = [:]
        durationBases = [:]
        logs = []
        undos = []
        undoShown = nil
        thread = ChatThread()
        activityChoices = ActivityChoices()
        healthActivities = []
        miniPending = []
        miniMemory = MiniMemory()
        keptProgressCache = nil
        badgeBook = nil
        forgetProgress()
        recoveryProposal = [:]
        recoveryState = .unknown
        recoveryStateDay = nil
        recoveryGeneration += 1
        startCache = [:]
        planUpdateFailed = false
        engineVersions = defaults.dictionary(forKey: Self.engineVersionsKey) as? [String: Int] ?? [:]
        loadFiles()
        recoveryAuto = readRecoveryAuto()
        runTestResults = CoachStorage.loadMemory().runTests
        if connectsToWatch { pushToWatch() }
    }

    // MARK: Import

    func importPlan(text: String) async throws {
        try await importPlan(data: Data(Self.extractJSON(text).utf8))
    }

    func importPlan(data: Data) async throws {
        try await apply(Self.decodePlan(data: data))
    }

    static func decodePlan(data: Data) throws -> TrainingPlan {
        let newPlan: TrainingPlan
        do {
            newPlan = try Coding.decoder.decode(TrainingPlan.self, from: data)
        } catch {
            throw PlanError.invalid(describe(error))
        }
        let problems = newPlan.validationErrors()
        guard problems.isEmpty else { throw PlanError.invalid(problems.joined(separator: "\n")) }
        return newPlan
    }

    /// Remplace le plan actuel (l'ancien est archivé) et synchronise la montre en arrière-plan :
    /// le plan est enregistré tout de suite, même si la montre met du temps à répondre (bug « Créer le plan » bloqué).
    func apply(_ newPlan: TrainingPlan) async throws {
        let different = DoneState.isDifferentPlan(current: plan, new: newPlan)
        // Progrès (#220) : les semaines que le nouveau plan ne contient plus sont rangées.
        keepProgress(now: clock(), stillIn: different ? [] : Set(newPlan.sessions.map(\.id)))
        if different {
            // Autre plan : les séances faites restent dans l'historique mais ne passent pas au nouveau (#45).
            let now = clock()
            logs = DoneState.archiving(logs, at: now)
            persistLogs()
            defaults.set(now.timeIntervalSince1970, forKey: "lastReset")
            forgetActivityChoices()
        }
        archiveCurrentPlan()
        let newPlan = withoutRunInPlace(newPlan)
        try Coding.encoder.encode(newPlan).write(to: planURL, options: .atomic)
        plan = newPlan
        // Nouveau plan (ou nouvelle version) : il tient déjà compte des séances du jour remplacées ;
        // le coach ne le réadapte pas et n'y remet pas d'anciennes séances en annulant (#44).
        if !activityChoices.adaptations.isEmpty || !activityChoices.mainFor.isEmpty
            || !activityChoices.byFeedback.isEmpty {
            activityChoices.frozen.formUnion(activityChoices.mainFor.keys)
            activityChoices.adaptations = [:]
            activityChoices.byFeedback = [:]
            persistActivityFile()
        }
        if !activityChoices.daysOff.isEmpty {
            activityChoices.daysOff = []
            persistActivityFile()
        }
        originals = [:]
        durationBases = [:]
        persistOriginals()
        // L'ancien message parlait de l'ancien plan ; le nouveau arrive à la fin de la mise à jour.
        status = nil
        cancelScheduledRunSync()
        Task { await sync(quiet: true) }
    }

    /// Nouvelle version du même plan dont seules les séances à venir changent (jours, intensité, #46).
    /// Le passé et les séances faites sont gardés tels quels, avec leurs séances adaptées et la possibilité
    /// de revenir à l'original ; les séances recalculées repartent du moteur.
    /// `save` : enregistre le plan (avec d'autres fichiers, d'un seul bloc) ; par défaut, le plan seul.
    func applyUpcoming(_ newPlan: TrainingPlan, keeping keptIds: Set<String>,
                       save: (FileWrite) throws -> Void = { try FileTransaction.write([$0]) }) async throws {
        guard let current = plan, current.planId == newPlan.planId else { throw PlanError.invalid("Autre plan.") }
        // Jours libérés à venir (#232) : défaits ici, refaits après les autres adaptations.
        let newPlan = DayOffPlanner.unwound(withoutRunInPlace(newPlan), changes: activityChoices.daysOff,
                                            keptIds: keptIds, isLocked: lockedCheck)
        try save(FileWrite(url: planURL, data: try Coding.encoder.encode(newPlan),
                           options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]))
        archiveCurrentPlan()
        plan = newPlan
        originals = originals.filter { keptIds.contains($0.key) }
        durationBases = durationBases.filter { keptIds.contains($0.key) }
        persistOriginals()
        // Les séances refaites peuvent réutiliser un identifiant pour une autre séance (#191) :
        // un « ne pas changer » enregistré sur l'ancienne ne doit pas passer sur la nouvelle.
        let declined = activityChoices.feedbackDeclined.filter { pair in
            guard let id = pair.split(separator: "|", maxSplits: 1).last.map(String.init) else { return true }
            return keptIds.contains(id) || !current.sessions.contains { $0.id == id }
        }
        if declined != activityChoices.feedbackDeclined {
            activityChoices.feedbackDeclined = declined
            persistActivityFile()
        }
        status = nil
        cancelScheduledRunSync()
        // Ce que le coach a changé après un retour (douleur, trop dur, #44) ou un sport en plus (#115) vaut
        // aussi pour les séances recalculées : il est réappliqué avant d'envoyer le plan à la montre.
        let feedbackLogs = activityChoices.byFeedback.keys.compactMap(UUID.init(uuidString:))
        await enqueueAdaptation {
            for logId in feedbackLogs { await self.readaptFeedback(logId) }
            for mini in self.miniMemory.history
            where self.activityChoices.byFeedback[RestDayMini.painKey(mini.date)] != nil { await self.readaptMiniPain(mini.date) }
            await self.readaptExtras()
            await self.reapplyDaysOff()
        }
        Task { await sync(quiet: true) }
    }

    // MARK: Mini-séance des jours de repos (#205)

    /// Mini-séances faites et progression, gardées d'un plan à l'autre.
    private(set) var miniMemory = MiniMemory() { didSet { miniCache = nil; forgetProgress() } }
    /// Fichier présent mais illisible (iPhone pas encore déverrouillé) : rien n'est écrit par-dessus ni proposé.
    private var miniUnreadable = false
    /// Changements faits pendant ce temps, rejoués sur le fichier dès qu'il se lit.
    @ObservationIgnored private var miniPending: [(MiniMemory) -> MiniMemory] = []
    /// Dernière proposition calculée : charge, fatigue et risque ne sont pas relus à chaque affichage.
    @ObservationIgnored private var miniCache: (at: Date, proposal: MiniProposal?)?
    private static let miniCacheSec: TimeInterval = 300
    /// L'option vit dans les réglages du plan, que SwiftUI n'observe pas : change à chaque modification.
    private var miniOptionChanges = 0
    private var miniURL: URL { directory.appending(path: "mini-seances.json") }

    private func loadMini() {
        guard FileManager.default.fileExists(atPath: miniURL.path) else { miniUnreadable = false; return }
        guard let data = try? Data(contentsOf: miniURL) else { miniUnreadable = true; return }
        if let memory = try? Coding.decoder.decode(MiniMemory.self, from: data) {
            miniMemory = memory
        } else {
            // Lu mais abîmé : mis de côté (jamais effacé), et on repart de zéro au lieu de ne plus rien garder.
            let aside = directory.appending(path: "mini-seances-illisible.json")
            try? FileManager.default.removeItem(at: aside)
            guard (try? FileManager.default.moveItem(at: miniURL, to: aside)) != nil else { miniUnreadable = true; return }
            miniMemory = MiniMemory()
        }
        miniUnreadable = false
        guard !miniPending.isEmpty else { return }
        for change in miniPending { miniMemory = change(miniMemory) }
        miniPending = []
        saveMini()
    }

    /// Retour au premier plan : le fichier illisible au lancement est relu.
    func reloadMiniIfNeeded() {
        if miniUnreadable { loadMini() }
    }

    private func saveMini() {
        guard !DemoMode.isOn, let data = try? Coding.encoder.encode(miniMemory) else { return }
        try? data.write(to: miniURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func updateMini(_ change: @escaping (MiniMemory) -> MiniMemory) {
        reloadMiniIfNeeded()
        miniMemory = change(miniMemory)
        if miniUnreadable { miniPending.append(change) } else { saveMini() }
    }

    /// Option « Mini-séances les jours de repos » du plan en cours.
    var restDayMiniOn: Bool {
        _ = miniOptionChanges
        if DemoMode.isOn, DemoMode.restDayMini, miniOptionChanges == 0 { return true }
        guard connectsToWatch, let s = CoachStorage.loadSettings(), s.id == plan?.planId else { return false }
        return s.restDayMini
    }

    /// Sans recalcul : la mini-séance ne change jamais le plan.
    func setRestDayMini(_ on: Bool) {
        guard var s = CoachStorage.loadSettings(), s.id == plan?.planId else { return }
        s.restDayMini = on
        try? CoachStorage.save(settings: s)
        miniOptionChanges += 1
        miniCache = nil
        forgetProgress()
    }

    /// Mini-séance d'aujourd'hui, si le coach en propose une.
    func miniProposal(now: Date = .now) -> MiniProposal? {
        guard restDayMiniOn, !miniUnreadable else { return nil }
        // Lus même quand le mémo sert : la carte se redessine s'ils changent (chacun vide le mémo).
        _ = (plan?.version, logs.count, healthActivities.count, activityChoices, miniMemory, recoveryState)
        if let cache = miniCache, Calendar.current.isDate(cache.at, inSameDayAs: now),
           (0..<Self.miniCacheSec).contains(now.timeIntervalSince(cache.at)) { return cache.proposal }
        guard let profile = CoachStorage.loadProfileForPlanChange() else { return nil }
        let proposal = miniDecision(enabled: true, profile: profile, now: now).proposal
        miniCache = (now, proposal)
        return proposal
    }

    func miniDecision(enabled: Bool, profile: AthleteProfile, now: Date) -> MiniDecision {
        guard enabled else { return .none(.disabled) }
        let today = Calendar.current.startOfDay(for: now)
        let monday = PlanWeeks.start(of: now)
        var guards = MiniGuards()
        guards.recovery = currentRecovery(now: now)
        guards.recentPain = logs.contains { $0.pain != nil && $0.completedAt <= now
            && now.timeIntervalSince($0.completedAt) < Double(RestDayMini.painDays) * 86_400 }
        guards.loadRatio = LoadPlanner.ratio(loadItems(), weekStart: monday)
        guards.risk = fatigueAboveCeiling(now: now) ? max(.elevated, injuryRiskLevel(now: now)) : injuryRiskLevel(now: now)
        // Douleur des 14 derniers jours : la zone est ménagée ; zone inconnue (« Autre »), pas de mini-séance.
        let hurt = logs.filter { $0.archivedAt == nil && $0.completedAt <= now
            && now.timeIntervalSince($0.completedAt) < Double(RestDayMini.sparedPainDays) * 86_400 }.compactMap { $0.pain?.zone }
        var profile = profile
        for zone in hurt {
            if let known = BodyZone(rawValue: zone) { profile.sparedZones.insert(known) } else { guards.recentPain = true }
        }
        profile.sparedZones.formUnion(RestDayMini.painZones(miniMemory, now: now))
        // Demain annoncé « sport dur » (#232) : comme un jour dur.
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today).map { Day.key($0) }
        if activityChoices.daysOff.contains(where: { $0.dayOff.date == tomorrow && $0.dayOff.reason == .hardSport }) {
            return .none(.hardNeighbour)
        }
        let goals = (plan?.goals ?? []).compactMap { PlanDate.date($0.date) }.filter { $0 >= today }
            + (plan?.races ?? []).compactMap(\.day).filter { $0 >= today }
        // Une séance passée jamais faite n'a fatigué personne.
        let sessions = (plan?.sessions ?? []).filter { ($0.dayStart ?? today) >= today || isDone($0.id) }.map(\.effective)
        return RestDayMini.propose(on: now, enabled: true, sessions: sessions, profile: profile,
                                   guards: guards, memory: miniMemory,
                                   otherSports: otherSports.map {
                                       MiniOtherSport(day: $0.start, hard: sportIntensity($0) == .hard,
                                                      upperBody: RestDayMini.upperBodyKinds.contains($0.kind))
                                   },
                                   eventDate: goals.min(),
                                   isDayOff: activityChoices.daysOff.contains { $0.dayOff.date == Day.key(now) })
    }

    /// Mini-séance faite ce jour-là.
    func miniDone(on date: Date = .now) -> MiniDone? {
        let key = Day.key(date)
        return miniMemory.history.first { $0.date == key }
    }

    /// Une seule par jour : refaite, elle remplace la première.
    func recordMini(_ p: MiniProposal, doneFraction: Double?, endedAt: Date? = nil) {
        let minutes = max(1, Int((Double(p.minutes) * (doneFraction ?? 1)).rounded()))
        let done = MiniDone(date: p.date, tracks: p.tracks, minutes: minutes, feeling: nil, doneFraction: doneFraction, endedAt: endedAt)
        updateMini { RestDayMini.record(done, in: RestDayMini.removing(p.date, from: $0)) }
    }

    func rateMini(_ date: String, feeling: MiniFeeling) {
        updateMini { RestDayMini.rated(date, feeling: feeling, in: $0) }
    }

    @discardableResult
    func hurtMini(_ date: String, zone: BodyZone?) -> Task<Void, Never> {
        updateMini { RestDayMini.hurting(date, zone: zone, in: $0) }
        return Task { await enqueueAdaptation { await self.readaptMiniPain(date) } }
    }

    @discardableResult
    func removeMini(_ date: String) -> Task<Void, Never> {
        updateMini { RestDayMini.removing(date, from: $0) }
        return Task { await enqueueAdaptation { await self.readaptMiniPain(date) } }
    }

    // MARK: Pas dispo un jour (#232)

    /// Jours libérés gardés : au-delà, plus aucune règle ne les lit.
    private static let dayOffKeptDays = 56

    /// Réglages du plan en cours. Magasins de test : jamais ceux de l'app.
    private var coachSettings: PlanSettings? {
        connectsToWatch && !DemoMode.isOn ? CoachStorage.loadSettings().flatMap { $0.id == plan?.planId ? $0 : nil } : nil
    }

    private func dayOffPlanner(now: Date) -> DayOffPlanner {
        let settings = coachSettings
        return DayOffPlanner(trainingDays: connectsToWatch ? TrainingDays.current : [],
                             gymDays: settings?.gymDays ?? [],
                             calmDays: settings?.calmDays ?? [],
                             classDay: settings?.choice(for: .martialCross).flatMap { $0.hasClass ? $0.classDay : nil },
                             isDone: lockedCheck,
                             goals: (plan?.goals ?? []).compactMap { PlanDate.date($0.date) },
                             races: plan?.races ?? [],
                             hardSportDone: Set(otherSports.filter { sportIntensity($0) == .hard }.map { Day.key($0.start) }),
                             alreadyToday: Set(((plan?.sessions ?? []) + activityChoices.daysOff.flatMap(\.after))
                                 .filter { $0.date == Day.key(now) }.map(\.id)),
                             longestRun: LoadPlanner.longestRecentRun(loadItems(), now: now))
    }

    /// Séance faite ou en cours : elle ne bouge plus.
    private var lockedCheck: (String) -> Bool {
        let running = runningIds
        return { [weak self] id in running.contains(id) || self?.isDone(id) == true }
    }

    /// Activités de Santé autres que la séance prévue elle-même.
    private var otherSports: [HealthActivity] {
        let links = healthLinks
        return links.extras + links.secondary + links.bySession.values.filter { $0.kind == .main }.map(\.activity)
    }

    private func sportIntensity(_ a: HealthActivity) -> ReplacementPlanner.Intensity {
        ReplacementPlanner.intensity(of: a, effort: activityChoices.efforts[a.id])
    }

    /// Jour déjà libéré, et ce que le coach a changé.
    func dayOff(on day: Date) -> DayOffChange? { activityChoices.daysOff.first { $0.dayOff.date == Day.key(day) } }

    /// « Reprendre le plan prévu » : tant que le jour ou une séance touchée est à venir.
    func canCancel(_ change: DayOffChange) -> Bool { DayOffPlanner.canUndo(change, isLocked: lockedCheck) }

    /// Ce que le coach changerait, sans rien enregistrer.
    func dayOffPreview(_ off: DayOff, now: Date = .now) -> DayOffPlanner.Edited? {
        guard let plan else { return nil }
        return dayOffPlanner(now: now).edit(off.date, to: off, in: plan, changes: activityChoices.daysOff, now: now)
    }

    /// Libère le jour et arrange la semaine. Un jour passé (feuille restée ouverte à minuit) est refusé.
    func setDayOff(_ off: DayOff, now: Date = .now) async {
        guard off.date >= Day.key(now) else { return }
        let start = undoStart(off.reason == .unavailable ? "Jour libéré" : "Autre sport noté", dayOff: off.date)
        defer { offerUndo(start) }
        await editDayOff(off.date, to: off, now: now)
    }

    /// « Reprendre le plan prévu » : tout revient comme avant, sauf les séances faites entre-temps.
    func cancelDayOff(_ date: String, now: Date = .now) async {
        guard activityChoices.daysOff.contains(where: { $0.dayOff.date == date }) else { return }
        let start = undoStart("Plan prévu repris", dayOff: date)
        defer { offerUndo(start) }
        await editDayOff(date, to: nil, now: now)
    }

    private func editDayOff(_ date: String, to new: DayOff?, now: Date) async {
        await enqueueAdaptation {
            guard let plan = self.plan else { return }
            let oldest = Calendar.current.date(byAdding: .day, value: -Self.dayOffKeptDays, to: now).map { Day.key($0) } ?? ""
            let known = self.activityChoices.daysOff.filter { $0.dayOff.date >= oldest }
            let edited = self.dayOffPlanner(now: now).edit(date, to: new, in: plan, changes: known, now: now)
            for old in known where !edited.changes.contains(old) { self.activityChoices.uncover(old) }
            self.activityChoices.daysOff = edited.changes
            await self.saveDaysOff(edited.plan)
            // Un autre sport de la veille, la charge de la semaine : relus avec les nouveaux jours.
            await self.readaptExtras(now: now)
        }
    }

    private func saveDaysOff(_ newPlan: TrainingPlan) async {
        if !DemoMode.isOn { persistActivityFile() }
        guard let old = plan, newPlan != old else { return }
        // La version d'origine suit la séance : « Revenir » ne la remet pas sur un jour libéré (#232).
        let before = Dictionary(old.sessions.map { ($0.id, $0.date) }, uniquingKeysWith: { a, _ in a })
        var changedOriginals = false
        for s in newPlan.sessions {
            guard let was = before[s.id], was != s.date, originals[s.id]?.session.date == was else { continue }
            originals[s.id]?.session.date = s.date
            originals[s.id]?.session.originalDate = s.originalDate
            changedOriginals = true
        }
        if changedOriginals && !DemoMode.isOn { persistOriginals() }
        if DemoMode.isOn { plan = newPlan } else { await saveEdits(newPlan) }
    }

    /// Plan recalculé : les jours libérés à venir le restent, avec les nouvelles séances. Appelé à l'intérieur
    /// d'une adaptation, après `DayOffPlanner.unwound`.
    private func reapplyDaysOff(now: Date = .now) async {
        let today = Day.key(now)
        let upcoming = activityChoices.daysOff.filter { $0.dayOff.date >= today }
        guard let current = plan, !upcoming.isEmpty else { return }
        let past = activityChoices.daysOff.filter { $0.dayOff.date < today }
        let replayed = dayOffPlanner(now: now).replay(upcoming.map(\.dayOff), on: current, after: past, now: now)
        activityChoices.daysOff = past + replayed.changes
        await saveDaysOff(replayed.plan)
    }

    /// Sport annoncé dur mais noté facile ou modéré : la séance allégée du lendemain retrouve son contenu.
    /// Une fois le jour terminé : un yoga du matin ne dit rien du match du soir.
    private func settleHardSports(now: Date) async {
        guard let current = plan, activityChoices.daysOff.contains(where: { $0.dayOff.reason == .hardSport }) else { return }
        let byDay = Dictionary(grouping: otherSports) { Day.key($0.start) }
        let today = Day.key(now)
        let easy = byDay.filter { day, sports in
            day < today && sports.contains { activityChoices.efforts[$0.id] != nil } && !sports.contains { sportIntensity($0) == .hard }
        }
        let settled = DayOffPlanner.settled(activityChoices.daysOff, in: current, easyDays: Set(easy.keys), isLocked: lockedCheck)
        guard settled.changes != activityChoices.daysOff else { return }
        for old in activityChoices.daysOff where !settled.changes.contains(old) { activityChoices.uncover(old) }
        activityChoices.daysOff = settled.changes
        await saveDaysOff(settled.plan)
    }

    /// Archive le plan actuel (historique local).
    private func archiveCurrentPlan() {
        guard let old = plan, let oldData = try? Coding.encoder.encode(old) else { return }
        let archive = directory.appending(path: "archive-\(old.planId)-v\(old.version).json")
        try? oldData.write(to: archive, options: .atomic)
    }

    // MARK: Réinitialiser

    /// Supprime le plan (archivé) et les courses programmées sur la montre.
    /// Les journaux restent dans l'historique (export) mais sont détachés : un plan
    /// réimporté avec les mêmes identifiants de séance démarre sans aucune séance faite (#14).
    func resetPlan() async {
        archiveCurrentPlan()
        let now = Date.now
        keepProgress(now: now)
        logs = DoneState.archiving(logs, at: now)
        persistLogs()
        defaults.set(now.timeIntervalSince1970, forKey: "lastReset")
        forgetActivityChoices()
        try? FileManager.default.removeItem(at: planURL)
        plan = nil
        originals = [:]
        durationBases = [:]
        persistOriginals()
        status = nil
        defaults.removeObject(forKey: "lastSyncDay")
        cancelScheduledRunSync()
        let removeAll = runRemoveAll
        _ = await onWatch { await removeAll() }
        pushToWatch()
    }

    // MARK: Adapter une séance

    /// Séance du plan dont on reprend le contenu pour l'activité choisie (la séance elle-même si elle correspond).
    func contentSource(for slot: PlannedSession, choice: ActivityChoice) -> PlannedSession? {
        if choice.rank(slot) != nil { return slot }
        let today = Calendar.current.startOfDay(for: .now)
        let slotDay = slot.dayStart ?? today
        return (plan?.sessions ?? [])
            .filter { $0.id != slot.id && choice.rank($0) != nil }
            .min { a, b in
                // 1. séance pas encore faite et à venir, 2. bon type, 3. la plus proche
                let ka = (isAvailable(a) ? 0 : 1, choice.rank(a) ?? 9, abs((a.dayStart ?? today).timeIntervalSince(slotDay)))
                let kb = (isAvailable(b) ? 0 : 1, choice.rank(b) ?? 9, abs((b.dayStart ?? today).timeIntervalSince(slotDay)))
                return ka < kb
            }
    }

    /// Séance à venir et pas encore faite : peut changer de date.
    func isAvailable(_ s: PlannedSession) -> Bool {
        let today = Calendar.current.startOfDay(for: .now)
        return (s.dayStart ?? .distantPast) >= today && !isDone(s.id)
    }

    /// Fait une autre activité à la place de `slotId`.
    /// - swap : la séance d'origine du contenu prend la date de `slotId` (échange), au lieu d'être copiée.
    /// Retourne la séance qui occupe maintenant ce jour, à afficher sur la fiche : l'autre séance après un
    /// échange, sinon la même (#160).
    @discardableResult
    func adapt(slotId: String, to choice: ActivityChoice, withoutEquipment: Bool, swap: Bool) async -> String {
        var released: Set<String> = []
        if swap, let slot = plan?.sessions.first(where: { $0.id == slotId }), let source = contentSource(for: slot, choice: choice) {
            released = [slotId, source.id]
        }
        let start = undoStart("Séance changée")
        await releaseRecovery(of: released)
        defer { offerUndo(start) }
        guard var newPlan = plan, let i = newPlan.sessions.firstIndex(where: { $0.id == slotId }) else { return slotId }
        var shown = slotId
        let slot = newPlan.sessions[i]
        let source = contentSource(for: slot, choice: choice)
        let homeVariant = choice == .strength || (choice == .martial && (source?.hasHomeVariant ?? true))
        let equipment = (homeVariant && withoutEquipment) ? "none" : nil

        if let source {
            if source.id == slot.id {
                remember(slot)
                newPlan.sessions[i].equipment = equipment
                // Séance raccourcie ou allongée (#1) : la version de départ suit le choix du matériel.
                durationBases[slotId]?.setEquipment(equipment)
            } else if swap, let j = newPlan.sessions.firstIndex(where: { $0.id == source.id }) {
                remember(slot, linked: source.id)
                remember(newPlan.sessions[j], linked: slot.id)
                // Le contenu change de jour : la durée choisie part avec chaque séance (#1).
                durationBases[source.id]?.setEquipment(equipment)
                Self.swapDates(&newPlan, i, j)
                newPlan.sessions[j].equipment = equipment
                shown = source.id
            } else {
                remember(slot)
                durationBases[slotId] = nil
                var copy = source
                copy.id = slot.id
                copy.date = slot.date
                copy.time = slot.time
                copy.originalDate = nil
                copy.replaces = slot.replaces ?? slot.title
                copy.equipment = equipment
                copy.targetMinutes = nil
                newPlan.sessions[i] = copy
            }
        } else {
            remember(slot)
            durationBases[slotId] = nil
            var made = DefaultSessions.make(choice, id: slot.id, date: slot.date, time: slot.time)
            made.replaces = slot.replaces ?? slot.title
            made.equipment = equipment
            newPlan.sessions[i] = made
        }
        await saveEdits(newPlan)
        if shown != slotId { await adaptIfToday(newPlan.sessions.filter { [shown, slotId].contains($0.id) }) }
        return shown
    }

    // MARK: Durée de la séance (#1)

    /// Version de départ pour choisir une durée : celle d'avant la première durée choisie.
    /// Oubliée si la séance a changé depuis (le coach l'a allégée, recalculée…) : on repart de la séance actuelle.
    func durationBase(for slot: PlannedSession) -> PlannedSession {
        guard let saved = durationBases[slot.id], saved.matches(slot) else { return slot }
        var base = saved.base
        // La séance a pu changer de jour depuis (déplacée, échangée) : la version de départ la suit.
        base.date = slot.date
        base.time = slot.time
        base.originalDate = slot.originalDate
        return base
    }

    /// Genou à ménager (profil du coach) : versions courtes sans sprint ni saut. Les tests (`connectsToWatch`
    /// faux) ne lisent pas le profil de l'app.
    var kneeSpared: Bool { readsCoachFiles && CoachStorage.loadProfile().sparedZones.contains(.knee) }

    /// Ce que le coach sait du jour pour choisir l'intensité d'une séance raccourcie (#1) : douleur récente (par zone,
    /// #203), fatigue au plafond, risque de blessure, frein demandé, charge en forte hausse, récupération du matin en
    /// baisse, semaine plus légère du plan, plus longue sortie récente, séance dure ou clé la veille ou le lendemain et
    /// part de facile de la semaine (#203). Calculé une fois à l'ouverture d'« Adapter ».
    func durationContext(for slot: PlannedSession, now: Date = .now) -> DurationContext {
        var context = DurationContext(kneeSpared: kneeSpared)
        context.hardShare = margins.hardShare
        let monday = PlanWeeks.start(of: now)
        let items = loadItems()
        let pain = SessionDuration.painContext(recentPainZones(now: now))
        context.painZones = pain.zones
        if let reason = pain.calmReason {
            context.calmReason = reason
        } else if currentRecovery(now: now).blocksIncrease {
            context.calmReason = "Récupération en baisse ce matin : la séance reste calme, jamais plus longue que prévu."
        } else if fatigueAboveCeiling(now: now) || injuryRiskLevel(now: now) != .normal
                    || defaults.bool(forKey: Self.brakeKeyPrefix + Day.key(monday))
                    || (LoadPlanner.ratio(items, weekStart: monday) ?? 0) > LoadPlanner.noProgressionRatio {
            context.calmReason = "Fatigue ou risque de blessure en hausse : la séance reste calme, jamais plus longue que prévu."
        }
        context.lighterWeek = plannedLighterWeek(for: slot, now: slot.dayStart ?? now)
        context.longestRecentRunMinutes = LoadPlanner.longestRecentRun(items, now: now, day: slot.dayStart)
        // Les autres séances dans leur version actuelle (une voisine déjà raccourcie en intense compte dure) ;
        // la séance elle-même dans sa version de départ.
        if let day = slot.dayStart {
            let goals = (plan?.goals ?? []).compactMap { PlanDate.date($0.date) }.map(Calendar.current.startOfDay(for:))
            context.nearGoal = goals.contains { goal in
                (0...PlanGenerator.easyDaysBeforeEvent)
                    .contains(Calendar.current.dateComponents([.day], from: day, to: goal).day ?? -1)
            } || (plan?.races ?? []).contains { $0.surrounds(day) }
        }
        if let plan {
            // Une séance passée jamais faite n'a fatigué personne.
            let sessions = plan.sessions.filter { !isMissed($0) }
            let week = SessionDuration.weekContext(for: durationBase(for: slot), sessions: sessions,
                                                   calendar: PlanWeeks.calendar(timeZone: Calendar.current.timeZone))
            context.hardNeighbor = week.hardNeighbor || hardSportAround(slot)
            context.weekRunMinutes = week.runMinutes
            context.weekHardMinutes = week.hardMinutes
        }
        return context
    }

    /// Autre sport dur, ou qui charge les jambes, fait la veille ou le jour même (Santé, #203).
    private func hardSportAround(_ slot: PlannedSession) -> Bool {
        guard let day = slot.dayStart, let before = Calendar.current.date(byAdding: .day, value: -1, to: day) else { return false }
        let own = Bundle.main.bundleIdentifier ?? ""
        return healthActivities.contains { a in
            let d = Calendar.current.startOfDay(for: a.start)
            guard d == before || d == day, !a.isWrittenByCoach(own) else { return false }
            return ExtraActivityPlanner.loadsLegs(a)
                || ReplacementPlanner.intensity(of: a, effort: activityChoices.efforts[a.id]) == .hard
        }
    }

    /// Semaine voulue plus légère par le plan, comptée sur les séances telles que prévues : une séance que
    /// l'utilisateur a raccourcie (#1) compte pour sa durée de départ, sinon raccourcir rendrait la semaine « légère ».
    private func plannedLighterWeek(for slot: PlannedSession, now: Date) -> Bool {
        let monday = PlanWeeks.start(of: now)
        guard let planned = plan?.sessions,
              let previous = Calendar.current.date(byAdding: .day, value: -7, to: monday) else { return false }
        let sessions = CircuitPlanner.counting(droppedDaysOff, in: planned.map(durationBase(for:)))
        let type = durationBase(for: slot).type
        func minutes(from start: Date) -> Double {
            let end = start.addingTimeInterval(7 * 86_400)
            return sessions.filter { s in s.type == type && (s.dayStart.map { $0 >= start && $0 < end } ?? false) }
                .reduce(0) { $0 + LoadPlanner.minutes(of: $1) }
        }
        let before = minutes(from: previous)
        return before > 0 && minutes(from: monday) < before * 0.9
    }

    /// Aperçu de la séance adaptée à `minutes`, sans rien enregistrer. `context` : celui calculé à l'ouverture.
    func durationPreview(for slot: PlannedSession, minutes: Int, context: DurationContext? = nil) -> DurationAdaptation? {
        let base = durationBase(for: slot)
        return SessionDuration.adapt(base, to: minutes, context: context ?? durationContext(for: base))
    }

    /// Raccourcit ou allonge la séance pour tenir en `minutes` (15, 30, 45 ou 60), intensité adaptée.
    func adaptDuration(slotId: String, minutes: Int) async {
        let start = undoStart("Durée changée")
        defer { offerUndo(start) }
        guard var newPlan = plan, let i = newPlan.sessions.firstIndex(where: { $0.id == slotId }) else { return }
        let slot = newPlan.sessions[i]
        let base = durationBase(for: slot)
        guard let adapted = SessionDuration.adapt(base, to: minutes, context: durationContext(for: base)) else { return }
        remember(slot)
        durationBases[slotId] = DurationBase(base: base, applied: adapted.session)
        newPlan.sessions[i] = adapted.session
        persistOriginals()
        await saveEdits(newPlan)
    }

    /// Échange les dates de deux séances.
    func swap(_ a: String, with b: String) async {
        let start = undoStart("Séances échangées")
        await releaseRecovery(of: [a, b])
        defer { offerUndo(start) }
        guard var newPlan = plan,
              let i = newPlan.sessions.firstIndex(where: { $0.id == a }),
              let j = newPlan.sessions.firstIndex(where: { $0.id == b }) else { return }
        remember(newPlan.sessions[i], linked: b)
        remember(newPlan.sessions[j], linked: a)
        Self.swapDates(&newPlan, i, j)
        await saveEdits(newPlan)
        await adaptIfToday([newPlan.sessions[i], newPlan.sessions[j]])
    }

    /// Échange deux jours : toutes leurs séances encore à faire. Une séance contre une, chacune prend aussi l'heure de
    /// l'autre ; à plusieurs, chacune garde la sienne.
    func swapDays(_ a: String, with b: String) async {
        let onA = (plan?.sessions ?? []).filter { $0.date == a && !isLocked($0.id) }
        let onB = (plan?.sessions ?? []).filter { $0.date == b && !isLocked($0.id) }
        guard a != b, !onA.isEmpty, !onB.isEmpty, var newPlan = plan else { return }
        if onA.count == 1, onB.count == 1 { return await swap(onA[0].id, with: onB[0].id) }
        let start = undoStart("Jours échangés")
        await releaseRecovery(of: Set((onA + onB).map(\.id)))
        newPlan = plan ?? newPlan
        defer { offerUndo(start) }
        let ids = Set((onA + onB).map(\.id)), moved = newPlan.sessions.filter { ids.contains($0.id) }
        for s in moved {
            // « Revenir à la séance d'origine » ramène les deux jours ensemble.
            for other in moved where other.id != s.id { remember(s, linked: other.id) }
            guard let i = newPlan.sessions.firstIndex(where: { $0.id == s.id }) else { continue }
            Self.move(&newPlan.sessions[i], to: s.date == a ? b : a, time: s.time)
        }
        await saveEdits(newPlan)
        await adaptIfToday(newPlan.sessions.filter { ids.contains($0.id) })
    }

    /// La séance qui arrive aujourd'hui suit elle aussi la récupération du matin.
    private func adaptIfToday(_ moved: [PlannedSession]) async {
        guard moved.contains(where: { $0.date == Day.key(.now) }) else { return }
        await enqueueAdaptation { await self.adaptToday() }
    }

    /// La séance du jour, allégée ou corsée pour ce matin, part un autre jour : elle repart comme prévue.
    private func releaseRecovery(of ids: Set<String>, now: Date = .now) async {
        await enqueueAdaptation {
            guard let id = self.activityChoices.byFeedback[self.recoveryKey(now)]?.originals.first?.id, ids.contains(id),
                  !self.lockedCheck(id) else { return }
            await self.takeBackRecovery(now: now)
        }
    }

    private static func swapDates(_ plan: inout TrainingPlan, _ i: Int, _ j: Int) {
        let a = plan.sessions[i], b = plan.sessions[j]
        move(&plan.sessions[i], to: b.date, time: time(of: b, for: a))
        move(&plan.sessions[j], to: a.date, time: time(of: a, for: b))
    }

    /// L'heure de la place reprise ; déjà passée aujourd'hui, la séance garde la sienne.
    static func time(of slot: PlannedSession, for s: PlannedSession, now: Date = .now) -> String? {
        guard slot.date == Day.key(now), let start = slot.startDate, slot.time != nil, start < now else { return slot.time }
        return s.time
    }

    private static func move(_ s: inout PlannedSession, to date: String, time: String?) {
        if s.originalDate == nil { s.originalDate = s.date }
        s.date = date
        s.time = time
        if s.originalDate == date { s.originalDate = nil }
    }

    // MARK: Lancer la séance d'un autre jour (#286)

    /// Séances faites un autre jour que prévu, et le jour où les ranger.
    private func doneElsewhere(now: Date) -> [(id: String, day: String)] {
        (plan?.sessions ?? []).compactMap { s in
            if let log = log(for: s.id) {
                // « Je l'ai faite » et la montre l'a enregistrée : c'est la montre qui a la vraie heure.
                let recorded = log.declared == true ? healthLinks.absorbedBySession[s.id]?.start : nil
                return DoneElsewhere.day(of: s, doneAt: recorded ?? log.completedAt, declared: log.declared == true && recorded == nil,
                                         now: now).map { (s.id, $0) }
            }
            // Remplacée par un autre sport (« séance du jour ») : elle garde son jour.
            guard let link = healthLinks.bySession[s.id], link.kind == .auto else { return nil }
            return DoneElsewhere.day(of: s, doneAt: link.activity.start, declared: false, now: now).map { (s.id, $0) }
        }
    }

    /// La séance faite se range au jour où elle a été faite ; le coach arrange le jour qu'elle quitte, et le dit.
    func settleDoneElsewhere(now: Date = .now) async {
        guard !doneElsewhere(now: now).isEmpty else { return }
        await enqueueAdaptation {
            for (id, day) in self.doneElsewhere(now: now) { await self.settle(id, on: day, now: now) }
        }
    }

    /// À l'intérieur d'une adaptation.
    private func settle(_ id: String, on day: String, now: Date) async {
        guard var moved = plan, let i = moved.sessions.firstIndex(where: { $0.id == id }) else { return }
        let freed = moved.sessions[i].date, title = moved.sessions[i].title
        Self.move(&moved.sessions[i], to: day, time: moved.sessions[i].time)
        await keep(moved)
        // Plus rien à arranger : seul l'historique change.
        let today = Day.key(now)
        let next = StrictDate.date(day).flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) }.map { Day.key($0) } ?? day
        guard next >= today || freed >= today else { return }

        // « Annuler » ne défait que la suite : la séance faite reste où elle est.
        let start = undoStart("Plan arrangé"), before = plan?.sessions ?? []
        var planner = dayOffPlanner(now: now)
        planner.others = activityChoices.daysOff.map(\.dayOff)
        let generator = sessionGenerator()
        func arrange(_ list: [PlannedSession]) -> [PlannedSession] {
            planner.makingRoom(for: id, on: day, freed: freed, in: list, now: now) {
                let week = generator.week(of: $0)
                return week.isDeload || week.phase == .taper
            }
        }
        // La séance du jour adaptée ce matin part un autre jour : elle repart comme prévue.
        if let morning = activityChoices.byFeedback[recoveryKey(now)]?.originals.first?.id, morning != id, !lockedCheck(morning),
           arrange(before).first(where: { $0.id == morning })?.date != before.first(where: { $0.id == morning })?.date {
            await takeBackRecovery(now: now)
        }
        guard var arranged = plan else { return }
        let hadOther = arranged.sessions.contains { $0.id != id && $0.date == day }
        arranged.sessions = arrange(arranged.sessions)
        for s in before where arranged.sessions.first(where: { $0.id == s.id }) != s { remember(s) }
        if arranged != plan { await keep(arranged) }
        var added: PlannedSession?
        if !hadOther, !coachStaysQuiet(now: now), !planner.others.contains(where: { $0.date == freed }),
           let extra = sessionGenerator().refill(freed) {
            arranged.sessions.append(extra)
            added = extra
            await keep(arranged)
        }
        let last = undos.last?.id
        offerUndo(start)
        let talk = chat(now: now)
        var parts = ["« \(title) » compte pour \(talk.onDay(day))."]
        for s in arranged.sessions where s.id != id {
            guard let old = before.first(where: { $0.id == s.id }), old != s else { continue }
            let lighter = s.coachNote == DayOffPlanner.swappedNote
            if old.date != s.date {
                parts.append("« \(s.title) » passe \(talk.onDay(s.date))\(lighter ? ", allégée" : "").")
            } else if lighter {
                parts.append("« \(s.title) » \(talk.onDay(s.date)) est allégée.")
            }
        }
        // Toujours prévue le même jour : le coach n'encourage pas à enchaîner les deux.
        for s in arranged.sessions where s.id != id && s.date == day && day == today && !lockedCheck(s.id) {
            parts.append(planner.isClass(s) ? "Ton cours reste aujourd'hui : vas-y tranquille."
                         : "« \(s.title) » était aussi prévue aujourd'hui : pas les deux. Laisse-la passer, ou change-lui de jour.")
        }
        // Un test ne s'allège pas : trop près d'une grosse séance, il serait faussé.
        if let done = arranged.sessions.first(where: { $0.id == id }), DayOffPlanner.isBig(done),
           let test = arranged.sessions.first(where: { $0.date == next && $0.isAnyTest && !lockedCheck($0.id) }) {
            parts.append("« \(test.title) » arrive juste après : change-le de jour si tu peux.")
        }
        if freed > day, freed >= today {
            let name = talk.onDay(freed).capitalizedFirst
            if let added {
                let minutes = SessionOutline.make(added.effective).minutes.map { ", \($0) min" } ?? ""
                parts.append("\(name), je te mets « \(added.title) »\(minutes).")
            } else if !arranged.sessions.contains(where: { $0.date == freed }) {
                parts.append("\(name), tu te reposes.")
            }
        }
        // Relu le lendemain sans rien à changer : rien à dire.
        guard parts.count > 1 || day == today else { return }
        let undo = undos.last.flatMap { $0.id == last ? nil : $0.id }
        editThread {
            $0.setAside()
            $0.post(parts.joined(separator: " "), event: "autre-jour-\(id)-\(freed)-\(day)", undo: undo, sessionId: added?.id, at: now)
        }
    }

    /// Un mot avant de lancer aujourd'hui la séance d'un autre jour ; nil : elle part tout de suite.
    func launchWarning(for s: PlannedSession, now: Date = .now) -> String? {
        guard s.date != Day.key(now) else { return nil }
        return dayOffPlanner(now: now).warning(launching: s, in: sessionsOnRealDays(), now: now)
            ?? sessionGenerator().warning(launching: s)
    }

    private func keep(_ newPlan: TrainingPlan) async {
        if DemoMode.isOn { plan = newPlan } else { await saveEdits(newPlan) }
    }

    // MARK: Jours d'entraînement

    /// Séances à venir, pas encore faites, qui tombent un jour où je ne m'entraîne pas.
    func sessionsOffTrainingDays(_ days: Set<Int>) -> [PlannedSession] {
        guard !days.isEmpty, days.count < 7 else { return [] }
        return (plan?.sessions ?? [])
            .filter { isAvailable($0) && !(TrainingDays.isoWeekday(of: $0).map(days.contains) ?? true) }
            .sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
    }

    /// Déplace chaque séance hors de mes jours vers le jour disponible le plus proche de la même semaine
    /// (un jour libre de préférence, jamais dans le passé). Retourne un message pour l'utilisateur.
    func arrangeOnTrainingDays(_ days: Set<Int>) async -> String {
        guard var newPlan = plan else { return "" }
        let off = sessionsOffTrainingDays(days)
        guard !off.isEmpty else { return "Toutes tes séances sont déjà sur tes jours." }
        let start = undoStart("Séances déplacées")

        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = .current
        let today = Calendar.current.startOfDay(for: .now)
        var moved: [String] = []
        var stuck: [String] = []

        let calmDays = coachSettings?.calmDays ?? []
        for session in off {
            guard let i = newPlan.sessions.firstIndex(where: { $0.id == session.id }),
                  let day = session.dayStart,
                  let week = iso.dateInterval(of: .weekOfYear, for: day) else { continue }
            // Jours candidats : mes jours, dans la même semaine, à partir d'aujourd'hui
            let candidates: [Date] = (0..<7).compactMap { offset in
                guard let d = iso.date(byAdding: .day, value: offset, to: week.start) else { return nil }
                let start = Calendar.current.startOfDay(for: d)
                // (Jamais un jour libéré, #232.)
                return start >= today && days.contains(TrainingDays.isoWeekday(start)) && dayOff(on: start) == nil
                    && DayOffPlanner.fits(session, on: start, calmDays: calmDays, in: newPlan.sessions) ? start : nil
            }
            let occupied = Set(newPlan.sessions.filter { $0.id != session.id }.map(\.date))
            let best = candidates.min { a, b in
                // 1. jour libre, 2. le plus proche, 3. plutôt après qu'avant
                let ka = (occupied.contains(Day.key(a)) ? 1 : 0, abs(a.timeIntervalSince(day)), a < day ? 1 : 0)
                let kb = (occupied.contains(Day.key(b)) ? 1 : 0, abs(b.timeIntervalSince(day)), b < day ? 1 : 0)
                return ka < kb
            }
            guard let best else {
                stuck.append(session.title)
                continue
            }
            remember(newPlan.sessions[i])
            Self.move(&newPlan.sessions[i], to: Day.key(best), time: newPlan.sessions[i].time)
            moved.append("\(session.title) → \(PlanDate.label(Day.key(best)))")
        }

        if !moved.isEmpty {
            await saveEdits(newPlan)
            offerUndo(start)
        }
        var lines: [String] = []
        if !moved.isEmpty {
            lines.append(moved.count == 1 ? "1 séance déplacée :" : "\(moved.count) séances déplacées :")
            lines += moved
        }
        if !stuck.isEmpty {
            lines.append("")
            lines.append("Pas de jour disponible cette semaine pour : \(stuck.joined(separator: ", ")). Ajoute un jour ou déplace-la avec « Adapter ».")
        }
        lines.append("")
        lines.append("Touche la pastille « Déplacée » d'une séance pour revenir en arrière.")
        return lines.joined(separator: "\n")
    }

    /// Déplace une séance vers un jour (libre ou non), sans échange.
    func move(_ id: String, to date: String) async {
        let start = undoStart("Séance déplacée")
        await releaseRecovery(of: [id])
        defer { offerUndo(start) }
        guard var newPlan = plan, let i = newPlan.sessions.firstIndex(where: { $0.id == id }) else { return }
        remember(newPlan.sessions[i])
        Self.move(&newPlan.sessions[i], to: date, time: newPlan.sessions[i].time)
        await saveEdits(newPlan)
        await adaptIfToday([newPlan.sessions[i]])
    }

    // MARK: Annuler le dernier changement (#286)

    private var undoURL: URL { directory.appending(path: "undo.json") }

    /// Ce qui valait juste avant un changement demandé par l'utilisateur.
    private struct UndoStart {
        var label: String
        var plan: TrainingPlan?
        var originals: [String: SessionOriginal]
        var bases: [String: DurationBase]
        var dayOff: String?
        var previousDayOff: DayOff?
        var notes: PlanUndo.CoachNotes
        var morning: PlanUndo.Morning?
    }

    private var coachNotes: PlanUndo.CoachNotes {
        .init(byFeedback: activityChoices.byFeedback, adaptations: activityChoices.adaptations,
              daysOff: activityChoices.daysOff, declined: activityChoices.feedbackDeclined)
    }

    private func dayOff(on date: String) -> DayOff? { activityChoices.daysOff.first { $0.dayOff.date == date }?.dayOff }

    private func undoStart(_ label: String, dayOff date: String? = nil) -> UndoStart {
        UndoStart(label: label, plan: plan, originals: originals, bases: durationBases, dayOff: date,
                  previousDayOff: date.flatMap { dayOff(on: $0) }, notes: coachNotes,
                  morning: activityChoices.byFeedback[recoveryKey(.now)].map { .init(day: Day.key(.now), adaptation: $0) })
    }

    /// `settings`, `profile` : ceux d'avant un plan recalculé.
    private func offerUndo(_ start: UndoStart, isWhole: Bool = false, settings: PlanSettings? = nil, profile: AthleteProfile? = nil) {
        guard let plan, let before = start.plan, plan.planId == before.planId else { return }
        var undo = PlanUndo(label: start.label, planId: plan.planId)
        undo.slots = PlanUndo.slots(before: before.sessions, after: plan.sessions, originals: start.originals, bases: start.bases)
        if !isWhole, let morning = start.morning, undo.slots.contains(where: { $0.id == morning.adaptation.originals.first?.id }) {
            undo.morning = morning
        }
        if let date = start.dayOff, dayOff(on: date) != start.previousDayOff {
            undo.dayOff = .init(date: date, before: start.previousDayOff, after: dayOff(on: date))
        }
        if isWhole {
            var header = before
            header.sessions = []
            undo.whole = .init(header: header, settings: settings, profile: profile, before: start.notes, after: coachNotes,
                               settingsAfter: settings == nil ? nil : CoachStorage.loadSettings(),
                               profileAfter: profile == nil ? nil : CoachStorage.loadProfileForPlanChange())
        }
        keepUndo(undo)
    }

    private func keepUndo(_ undo: PlanUndo) {
        guard !undo.isEmpty else { return }
        undos = Array((undos + [undo]).suffix(PlanUndo.kept))
        undoShown = undo.id
        persistUndos()
    }

    private func persistUndos() {
        if undosUnread { let new = undos; loadUndos(); undos = Array((undos + new).suffix(PlanUndo.kept)) }
        guard !DemoMode.isOn, !undosUnread, let data = try? Coding.encoder.encode(undos) else { return }
        try? data.write(to: undoURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Une annulation illisible n'emporte pas les autres ; un fichier encore verrouillé n'est jamais écrasé.
    private func loadUndos() {
        struct Lossy: Decodable {
            var undo: PlanUndo?
            init(from decoder: Decoder) throws { undo = try? PlanUndo(from: decoder) }
        }
        let data = try? Data(contentsOf: undoURL)
        undosUnread = data == nil && FileManager.default.fileExists(atPath: undoURL.path)
        undos = data.flatMap { try? Coding.decoder.decode([Lossy].self, from: $0) }?.compactMap(\.undo) ?? []
    }

    func canUndo(_ id: UUID, now: Date = .now) -> Bool {
        guard let undo = undos.first(where: { $0.id == id }), let plan,
              undo.fits(plan, today: Day.key(now), isLocked: lockedCheck) else { return false }
        if let off = undo.dayOff { guard off.date >= Day.key(now), dayOff(on: off.date) == off.after else { return false } }
        if let whole = undo.whole {
            let prefix = Self.recoveryKeyPrefix
            guard whole.after.ignoring(prefix) == coachNotes.ignoring(prefix), !whole.addsSparedZone, isUnchanged(whole) else { return false }
        }
        if undo.bringsBackHardExtra, coachStaysQuiet(now: now) { return false }
        if let r = undo.recovery {
            guard r.day == Day.key(now), !lockedCheck(r.sessionId),
                  r.session == nil || plan.sessions.first(where: { $0.id == r.sessionId }) == r.session,
                  (activityChoices.byFeedback[recoveryKey(now)] != nil) == r.adapted else { return false }
        }
        return true
    }

    /// Réglages et profil toujours comme ce changement les a laissés.
    private func isUnchanged(_ whole: PlanUndo.Whole) -> Bool {
        guard connectsToWatch else { return true }
        if let settings = whole.settingsAfter, CoachStorage.loadSettings() != settings { return false }
        if let profile = whole.profileAfter, CoachStorage.loadProfileForPlanChange() != profile { return false }
        return true
    }

    /// Le dernier changement qu'on peut encore retirer.
    func lastUndo(now: Date = .now) -> PlanUndo? { undos.last { canUndo($0.id, now: now) } }

    /// Remet comme avant ; faux : ce n'est plus possible, rien n'a bougé.
    @discardableResult
    func undo(_ id: UUID, now: Date = .now) async -> Bool {
        guard canUndo(id, now: now), let undo = undos.first(where: { $0.id == id }) else { return false }
        if let r = undo.recovery {
            let known = Set(undos.map(\.id))
            if r.adapted { await keepPlannedToday(now: now) } else { await adaptTodayToRecovery(r.sessionId, now: now) }
            // La récupération a pu changer entre-temps : rien n'est annoncé à tort.
            guard (activityChoices.byFeedback[recoveryKey(now)] != nil) != r.adapted else { return false }
            // L'inverse qu'elle vient de noter elle-même n'est pas à annuler.
            undos.removeAll { !known.contains($0.id) }
            forgetUndo(id)
            return true
        }
        if let off = undo.dayOff {
            await editDayOff(off.date, to: off.before, now: now)
            forgetUndo(id)
            return true
        }
        var done = false
        // Après les adaptations déjà en route : jamais deux écritures du plan en même temps.
        await enqueueAdaptation {
            guard self.canUndo(id, now: now), let plan = self.plan else { return }
            let restored = undo.removed(from: plan)
            if let whole = undo.whole {
                guard self.write(restored, settings: whole.settings, profile: whole.profile) else { return }
                let morning = self.activityChoices.byFeedback.filter { $0.key.hasPrefix(Self.recoveryKeyPrefix) }
                self.activityChoices.byFeedback = whole.before.byFeedback.merging(morning) { _, now in now }
                self.activityChoices.adaptations = whole.before.adaptations
                self.activityChoices.daysOff = whole.before.daysOff
                self.activityChoices.feedbackDeclined = whole.before.declined
                if !DemoMode.isOn { self.persistActivityFile() }
            }
            for slot in undo.slots {
                self.originals[slot.id] = slot.original
                self.durationBases[slot.id] = slot.base
            }
            // La séance revient allégée ou corsée comme ce matin : le coach sait toujours pourquoi.
            if let morning = undo.morning, morning.day == Day.key(now) {
                self.activityChoices.byFeedback[self.recoveryKey(now)] = morning.adaptation
                if !DemoMode.isOn { self.persistActivityFile() }
            }
            if DemoMode.isOn { self.plan = restored } else { await self.saveEdits(restored) }
            if !DemoMode.isOn {
                self.persistOriginals()
                await self.readaptRestored(now: now)
            }
            done = true
        }
        if done { forgetUndo(id) }
        return done
    }

    /// Les séances remises suivent ce que le corps a dit depuis : douleur, fatigue, matin de repos.
    private func readaptRestored(now: Date) async {
        let recent = logs.filter { $0.archivedAt == nil && $0.completedAt > now.addingTimeInterval(-7 * 86_400) }
        for log in recent { await readaptFeedback(log.id) }
        for mini in miniMemory.history where activityChoices.byFeedback[RestDayMini.painKey(mini.date)] != nil {
            await readaptMiniPain(mini.date)
        }
        await readaptExtras(now: now)
        await adaptToday(now: now)
    }

    /// Remet comme avant, et ce que le coach en dit : allégée depuis une douleur, ou deux jours durs qui se suivent.
    func undoAndTell(_ id: UUID, now: Date = .now) async -> String {
        let slots = undos.first { $0.id == id }?.slots ?? []
        guard await undo(id, now: now), let plan else { return "Je ne peux plus revenir en arrière." }
        let back = slots.compactMap(\.before)
        if back.contains(where: { old in plan.sessions.first { $0.id == old.id }.map { $0 != old } ?? false }) {
            let told = logs.contains { $0.archivedAt == nil && $0.completedAt > now.addingTimeInterval(-7 * 86_400) && ($0.pain != nil || $0.fatigued == true) }
            return "C'est remis, en plus doux : " + (told ? "tu as signalé une gêne ou de la fatigue." : "tu n'as pas encore bien récupéré.")
        }
        let advice = slots.count > 2 ? nil : slots.lazy.compactMap { slot -> String? in
            guard let old = slot.before, old.date != slot.after?.date, let day = old.dayStart,
                  // Sa place d'origine, entre des séances qui n'ont pas bougé : rien à redire.
                  plan.sessions.contains(where: { other in
                      other.id != old.id && self.originals[other.id] != nil
                          && other.dayStart.map { abs($0.timeIntervalSince(day)) < 1.5 * 86_400 } ?? false
                  }) else { return nil }
            return self.placementPlanner(now: now).advice(moving: old, to: old.date, in: plan.sessions)
        }.first
        return ["C'est remis comme avant.", advice].compactMap { $0 }.joined(separator: " ")
    }

    /// Réglages, profil et plan d'avant, d'un seul bloc (#200).
    private func write(_ plan: TrainingPlan, settings: PlanSettings?, profile: AthleteProfile?) -> Bool {
        guard connectsToWatch, let settings, let data = try? Coding.encoder.encode(plan) else { return true }
        let file = FileWrite(url: planURL, data: data, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        guard (try? CoachStorage.save(settings: settings, profile: profile, with: DemoMode.isOn ? [] : [file])) != nil else { return false }
        if !DemoMode.isOn { TrainingDays.adopt(settings) }
        return true
    }

    /// Retiré : ce changement n'est plus à annuler.
    private func forgetUndo(_ id: UUID) {
        undos.removeAll { $0.id == id }
        undoShown = nil
        persistUndos()
    }

    /// Bandeau effacé ; le changement se retire encore depuis la conversation.
    func dismissUndo() { undoShown = nil }

    // MARK: Conversation avec le coach (#233, #286)

    private var chatURL: URL { directory.appending(path: "chat.json") }

    func loadThread() {
        thread = ChatThread()
        guard let data = try? Data(contentsOf: chatURL) else { return }
        if let read = try? Coding.decoder.decode(ChatThread.self, from: data) { thread = read; return }
        // Fichier abîmé : mis de côté au lieu d'être écrasé par le prochain message.
        let aside = chatURL.deletingPathExtension().appendingPathExtension("illisible.json")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: chatURL, to: aside)
    }

    func editThread(_ change: (inout ChatThread) -> Void) {
        var copy = thread
        change(&copy)
        guard copy != thread else { return }
        let asked = thread.pending
        thread = copy
        if !DemoMode.isOn, let data = try? Coding.encoder.encode(copy) { try? data.write(to: chatURL, options: .atomic) }
        // Nouvelle question, ou question répondue : la montre suit (#290).
        if thread.pending != asked { pushToWatch() }
    }

    /// Conseils de placement de la conversation : mêmes règles que « Pas dispo ».
    func placementPlanner(now: Date) -> DayOffPlanner {
        var planner = dayOffPlanner(now: now)
        planner.others = activityChoices.daysOff.map(\.dayOff)
        return planner
    }

    func isLocked(_ id: String) -> Bool { lockedCheck(id) }

    /// Jours où le coach conseillait le repos.
    func advisedRest(on date: String) -> Bool { keptProgress()?.restDays?.contains(date) ?? false }

    // MARK: Revenir à la version d'origine

    /// Version d'origine d'une séance adaptée (nil si elle n'a pas été modifiée).
    func original(for id: String) -> PlannedSession? { originals[id]?.session }

    /// Séances qui reviendront aussi à leur version d'origine (ex. l'autre séance d'un échange).
    func linkedOriginals(for id: String) -> [PlannedSession] {
        var result: [PlannedSession] = []
        var queue = originals[id]?.linked ?? []
        var seen: Set<String> = [id]
        while let next = queue.popLast() {
            guard seen.insert(next).inserted, let o = originals[next] else { continue }
            result.append(o.session)
            queue += o.linked
        }
        return result
    }

    /// Séance à afficher sur la fiche après « Revenir » sur `id`, qui occupe le jour `date` : celle qui retrouve ce
    /// jour (l'autre séance d'un échange, #160), sinon la même (déplacée, elle repart avec la fiche).
    func shownAfterRevert(_ id: String, date: String) -> String {
        ([original(for: id)].compactMap { $0 } + linkedOriginals(for: id)).first { $0.date == date }?.id ?? id
    }

    /// Annule toutes les adaptations de la séance (et de celles échangées avec elle).
    func revert(_ id: String) async {
        let start = undoStart("Version d'origine")
        defer { offerUndo(start) }
        guard var newPlan = plan else { return }
        var queue = [id]
        var seen = Set<String>()
        while let next = queue.popLast() {
            guard seen.insert(next).inserted, let o = originals[next] else { continue }
            if let i = newPlan.sessions.firstIndex(where: { $0.id == next }) {
                newPlan.sessions[i] = o.session
            }
            originals[next] = nil
            durationBases[next] = nil
            queue += o.linked
        }
        persistOriginals()
        await saveEdits(newPlan)
        await adaptIfToday(newPlan.sessions.filter { seen.contains($0.id) })
    }

    /// Garde la version d'origine (seulement la première fois) et le lien avec l'autre séance d'un échange.
    private func remember(_ session: PlannedSession, linked: String? = nil) {
        var entry = originals[session.id] ?? SessionOriginal(session: session, linked: [])
        if let linked, !entry.linked.contains(linked) { entry.linked.append(linked) }
        originals[session.id] = entry
        persistOriginals()
    }

    private func persistOriginals() {
        guard let plan, !originals.isEmpty || !durationBases.isEmpty else {
            try? FileManager.default.removeItem(at: originalsURL)
            return
        }
        let file = OriginalsFile(planKey: plan.key, items: originals,
                                 durationBases: durationBases.isEmpty ? nil : durationBases)
        if let data = try? Coding.encoder.encode(file) {
            try? data.write(to: originalsURL, options: .atomic)
        }
    }

    /// Enregistre un plan modifié dans l'app (même version) et met la montre à jour.
    /// N'attend pas la montre (#71) : l'app Coach de la montre reçoit le plan tout de suite,
    /// les courses de l'app Exercice suivent en arrière-plan.
    /// Anciens plans, plans importés, séances restaurées : plus de « course sur place » (#132).
    /// Magasins de test : jamais le profil du coach, donc pas de genou à ménager.
    private func withoutRunInPlace(_ p: TrainingPlan) -> TrainingPlan {
        Self.withoutRunInPlace(p, coachProfile: readsCoachFiles)
    }

    private static func withoutRunInPlace(_ p: TrainingPlan, coachProfile: Bool) -> TrainingPlan {
        let kneeSpared = coachProfile && CoachStorage.loadProfile().sparedZones.contains(.knee)
        return Bodyweight.withoutRunInPlace(p, kneeSpared: kneeSpared)
    }

    private func saveEdits(_ newPlan: TrainingPlan) async {
        let newPlan = withoutRunInPlace(newPlan)
        try? Coding.encoder.encode(newPlan).write(to: planURL, options: .atomic)
        plan = newPlan
        // Courses à refaire tant que la mise à jour n'a pas abouti : si l'app est fermée avant,
        // la synchro du retour au premier plan la relance (#71, revue).
        defaults.removeObject(forKey: "lastSyncDay")
        pushToWatch()
        scheduleRunSync()
    }

    /// Fichier ouvert depuis Mail, Fichiers ou le partage (« Ouvrir avec Coach »).
    func importFile(_ url: URL) async {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let text = String(decoding: data, as: UTF8.self)
            try await importPlan(text: text)
            notice = CoachNotice(title: "Plan importé.", text: "« \(plan?.title ?? "") »\n\(status ?? "")", opensPlan: true)
        } catch {
            notice = CoachNotice(title: "Import impossible.", text: error.localizedDescription, isError: true)
        }
    }

    // MARK: Synchronisation montre

    /// Attente maximale de la programmation des courses sur la montre (WorkoutKit).
    static let syncTimeout: Duration = .seconds(45)

    enum WatchOutcome<T> {
        case done(T)
        /// La montre n'a pas répondu à temps.
        case timedOut
        /// Une mise à jour plus récente a pris la place de celle-ci.
        case replaced
    }

    /// Une seule opération WorkoutKit à la fois (#67) : la précédente est annulée, pour ne jamais programmer
    /// les courses en double ni laisser celles d'un ancien plan ; et jamais plus de `syncTimeout` d'attente.
    /// La suivante ne démarre qu'une fois la précédente vraiment arrêtée (#71, revue) : un appel WorkoutKit
    /// déjà parti va jusqu'au bout, et la comparaison des courses doit se faire après lui.
    /// `counted: false` = en arrière-plan : `isSyncing` ne bouge pas, rien n'est grisé à l'écran (#71).
    private func onWatch<T>(counted: Bool = true,
                            _ operation: @escaping @Sendable () async -> T) async -> WatchOutcome<T> {
        cancelWatchWork?()
        let previous = watchChain
        let limit = Self.syncTimeout
        let real = Task<T?, Never> {
            // Une précédente qui ne revient jamais (montre muette) ne bloque pas la file au-delà de `limit`.
            if let previous { _ = await Deadline.value(within: limit) { await previous.value } }
            if Task.isCancelled { return nil }
            return await operation()
        }
        watchChain = Task { _ = await real.value }
        let work = Task { await Deadline.value(within: Self.syncTimeout) { await real.value } }
        var replaced = false
        cancelWatchWork = {
            replaced = true
            work.cancel()
            real.cancel()
        }
        if counted { activeSyncs += 1 }
        defer { if counted { activeSyncs -= 1 } }
        let value = await work.value ?? nil
        if replaced { return .replaced }
        cancelWatchWork = nil
        guard let value else {
            real.cancel()   // délai dépassé : elle s'arrête au prochain appel à la montre
            return .timedOut
        }
        return .done(value)
    }

    /// Le détail de l'envoi reste dans les réglages : l'accueil et le plan ne parlent que d'un problème.
    var syncTrouble: String? {
        status.flatMap { $0.contains("⚠️") || $0.hasPrefix("La montre n'a pas répondu") ? $0 : nil }
    }

    /// `force: false` = une seule fois par jour (au lancement de l'app), en arrière-plan.
    /// `quiet: true` = en arrière-plan, sans griser l'écran (#71).
    func sync(force: Bool = true, quiet: Bool = false) async {
        if DemoMode.isOn { return }
        pushToWatch()
        guard let plan else { return }
        let today = Day.key(.now)
        if !force, defaults.string(forKey: "lastSyncDay") == today { return }
        let runSync = self.runSync, runRemoveAll = self.runRemoveAll
        // Une seule app peut suivre une course à la fois (#244) : menée par Coach, elle n'est plus proposée dans Exercice.
        let coachLeads = coachLeadsRuns
        switch await onWatch(counted: force && !quiet, {
            guard coachLeads else { return await runSync(plan) }
            await runRemoveAll()
            return "Tes séances sont dans Coach, sur la montre."
        }) {
        case .done(let message):
            status = message
        case .timedOut:
            status = "La montre n'a pas répondu : les courses ne sont pas encore programmées. Coach réessaiera à la prochaine ouverture."
            return
        case .replaced:
            return
        }
        defaults.set(today, forKey: "lastSyncDay")
    }

    /// Ce qui programme les courses dans l'app Exercice ; remplaçable dans les tests.
    @ObservationIgnored var runSync: @Sendable (TrainingPlan) async -> String = { await RunScheduler.sync(plan: $0) }
    @ObservationIgnored var runRemoveAll: @Sendable () async -> Void = { await RunScheduler.removeAll() }
    /// Mise à jour des courses en attente après une modification (une seule pour des changements rapprochés).
    @ObservationIgnored private var pendingRunSync: Task<Void, Never>?
    @ObservationIgnored private var runSyncRequest = 0

    /// Met les courses à jour en arrière-plan, 1 s après la dernière modification (#71) :
    /// plusieurs changements rapprochés = une seule mise à jour ; une plus récente remplace celle en cours (#67).
    func scheduleRunSync(after delay: Duration = .seconds(1)) {
        if DemoMode.isOn { return }
        runSyncRequest += 1
        let request = runSyncRequest
        pendingRunSync = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, request == self.runSyncRequest else { return }
            await self.sync(quiet: true)
        }
    }

    /// Oublie la mise à jour en attente (plan remplacé ou réinitialisé : sa propre synchro suit).
    func cancelScheduledRunSync() {
        runSyncRequest += 1
        pendingRunSync?.cancel()
        pendingRunSync = nil
    }

    /// Pour les tests : attend la dernière mise à jour en arrière-plan.
    func waitForScheduledRunSync() async {
        await pendingRunSync?.value
    }

    /// Toutes les séances (course comprise, lancée via l'app Exercice) → app Coach de la montre.
    /// Avec la liste des séances faites : la montre remplace la sienne (l'iPhone est la référence).
    /// Seulement les jours utiles à la montre, compressés (#190) : tout le plan dépassait la taille permise.
    /// `keeping` : séance que « Démarrer » va demander, envoyée même hors de ces jours.
    func pushToWatch(keeping: String? = nil, now: Date = .now) {
        if DemoMode.isOn || !connectsToWatch { return }
        // Variante sans matériel déjà appliquée : la montre affiche ce qu'il faut vraiment faire.
        let all = (plan?.sessions ?? []).map(\.effective)
        // Séance qui démarre ou tourne sur la montre : toujours envoyée, même hors des jours gardés.
        let keep = keeping ?? PhoneConnectivity.shared.recentStartSessionId
            ?? GuidedMirror.shared.live?.sessionId ?? GuidedMirror.shared.expectedId
            ?? RunInProgress.shared.sessionId(at: now)
        guard let sessions = Self.watchSessionsPayload(all, today: now, keeping: keep) else { return }
        PhoneConnectivity.shared.sendWatchData(sessions: sessions, doneIds: doneIdsForWatch,
                                               resetAt: lastReset, extras: watchExtras(now: now))
    }

    /// Avec le plan : la question du coach (#290), et l'essai de la course menée par Coach (#244).
    func watchExtras(now: Date = .now) -> WatchExtras {
        WatchExtras(coachLeadsRuns: coachLeadsRuns,
                    maxHeartRate: zoneMaxHR ?? (defaults.object(forKey: Self.maxHeartRateKey) as? Double),
                    restingHeartRate: restingHeartRate,
                    ask: watchAsk(now: now),
                    minutes: Dictionary(WatchPayload.window((plan?.sessions ?? []).map(\.effective), today: now)
                        .compactMap { s in SessionOutline.make(s).minutes.map { (s.id, $0) } }, uniquingKeysWith: { a, _ in a }))
    }
    static let coachLeadsRunsKey = "coachLeadsRuns"
    var coachLeadsRuns: Bool { defaults.bool(forKey: Self.coachLeadsRunsKey) }
    static let maxHeartRateKey = "coachMaxHeartRate"
    /// Pouls au repos : la moyenne des dernières mesures de Santé.
    private var restingHeartRate: Double? { defaults.object(forKey: Self.restingHeartRateKey) as? Double }
    static let restingHeartRateKey = "coachRestingHeartRate"

    /// Séances de la montre, encodées et compressées (#190). Trop gros malgré tout : le jour même seulement.
    static func watchSessionsPayload(_ sessions: [PlannedSession], today: Date, keeping: String?,
                                     maxBytes: Int = WatchPayload.maxBytes) -> Data? {
        // D'abord J-2 à J+7 ; trop gros : aujourd'hui seulement (+ la séance gardée).
        for daysAfter in [WatchPayload.daysAfter, 0] {
            let list = WatchPayload.window(sessions, today: today, keep: keeping,
                                           daysBefore: daysAfter == 0 ? 0 : WatchPayload.daysBefore, daysAfter: daysAfter)
            guard let json = try? Coding.compactEncoder.encode(list), let packed = WatchPayload.pack(json) else { return nil }
            if packed.count <= maxBytes || daysAfter == 0 { return packed }
        }
        return nil
    }

    /// Dernier envoi demandé par la montre : plusieurs demandes rapprochées (ouverture, retour au premier
    /// plan, de nouveau joignable) = un seul envoi (#107).
    @ObservationIgnored private var lastWatchAnswer: Date?

    func answerWatchRequest(now: Date = .now) {
        guard Self.shouldAnswerWatch(last: lastWatchAnswer, now: now) else { return }
        lastWatchAnswer = now
        pushToWatch()
    }

    static let watchAnswerInterval: TimeInterval = 10

    static func shouldAnswerWatch(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= watchAnswerInterval || now < last
    }

    // MARK: Démarrer sur la montre (#5)

    /// Faites dans Coach ou avec une autre app (Santé, #54), triées pour un envoi stable.
    private var doneIdsForWatch: [String] {
        Array(Set(DoneState.doneIds(plan: plan, logs: logs)).union(healthLinks.bySession.keys)).sorted()
    }

    /// Lance la séance sur la montre : Coach s'y ouvre et la séance démarre aussitôt
    /// (sauf la course, qui s'ouvre prête dans l'app Exercice).
    func startOnWatch(_ session: PlannedSession) async -> WatchStartResult {
        // Circuit ou renfo : l'iPhone ouvre tout de suite l'écran de suivi, qui attend la montre (#142).
        let guided = session.guidedKind != nil
        if guided { GuidedMirror.shared.expect(session.id) }
        // Course (#152) : l'app Exercice ne renvoie rien ; l'iPhone retient qu'elle est en cours.
        let isRun = session.type == .run
        // Captures automatiques : pas de montre, on montre l'état « en cours ».
        if DemoMode.isOn {
            if isRun { RunInProgress.shared.start(session.id, waiting: true)
                // Captures : « Commencer » touché sur la montre un peu plus tard.
                Task {
                    try? await Task.sleep(for: .seconds(12))
                    if let run = try? JSONEncoder().encode(RunStart(sessionId: session.id, startedAt: .now)) { RunInProgress.shared.receive(run) }
                }
            }
            return .sent
        }
        if !connectsToWatch { return .sent }
        pushToWatch(keeping: session.id)
        let tapped = Date.now
        let request = StartRequest(id: session.id, isTimer: false, sentAt: tapped, autoStart: true)
        let result = await PhoneConnectivity.shared.startOnWatch(request, configuration: session.workoutConfiguration)
        if guided, !result.isSent { GuidedMirror.shared.markStartFailed(certain: result.isImpossible) }
        if result.isSent {
            // Une autre séance part : la course d'avant (annulée dans l'app Exercice) n'est plus en cours.
            if isRun { RunInProgress.shared.start(session.id, at: tapped, waiting: true) } else { RunInProgress.shared.end() }
            // Course lancée depuis Coach (#236) : l'activité enregistrée juste après est la séance faite.
            if isRun { recordLaunch(session.id) }
        }
        return result
    }

    // MARK: Journaux

    /// Dernière réinitialisation du plan.
    var lastReset: Date? {
        // Captures : un réglage laissé par d'autres tests ne masque pas les activités de démo.
        if DemoMode.isOn { return nil }
        return (defaults.object(forKey: "lastReset") as? Double).map(Date.init(timeIntervalSince1970:))
    }

    /// Journal qui rend la séance « faite » (les journaux archivés et les anciens minuteurs libres ne comptent pas).
    func log(for sessionId: String) -> SessionLog? {
        DoneState.activeLog(for: sessionId, in: logs)
    }

    /// « Marquer comme non faite » (#13) : le ressenti et les séries sont retirés, la séance
    /// redevient disponible, et la montre reçoit la liste à jour. Une séance Santé éventuelle n'est pas touchée.
    func markNotDone(_ sessionId: String) {
        // Faite avec une autre app (#54) : ses séances principales (#236 : une ou plusieurs) redeviennent en plus.
        let linked = healthLinks.links(for: sessionId).map(\.activity)
        if log(for: sessionId) == nil, !linked.isEmpty {
            Task { for a in linked { await unlink(a) } }
            return
        }
        // Ressenti noté sur une séance enregistrée par la montre (#154) : l'entraînement est détaché aussi,
        // sinon il rendrait aussitôt la séance « faite ».
        let detach = linked + (healthLinks.absorbedBySession[sessionId].map { [$0] } ?? [])
        if !detach.isEmpty {
            Task { for a in detach { await unlink(a) } }
        }
        let removed = logs.filter { $0.sessionId == sessionId && $0.archivedAt == nil }.map(\.id)
        logs = DoneState.removingActive(sessionId, from: logs)
        persistLogs()
        pushToWatch()
        // Le retour disparaît : ce que le coach avait changé à cause de lui est annulé (#44, B2).
        for id in removed where activityChoices.byFeedback[id.uuidString] != nil {
            Task { await enqueueAdaptation { await self.readaptFeedback(id) } }
        }
    }

    /// Séance passée et pas faite.
    func isMissed(_ s: PlannedSession) -> Bool {
        (s.dayStart ?? .distantFuture) < Calendar.current.startOfDay(for: .now) && !isDone(s.id)
    }

    // MARK: Séances Santé (#54)

    /// Liaison des séances Santé aux séances du plan (recalculée à chaque lecture : rien n'est figé).
    var healthLinks: HealthLinks {
        // Mémo, vidé à chaque changement du plan, des journaux ou des séances Santé (`didSet`).
        if let linksCache { return linksCache }
        let sessions = plan?.sessions ?? []
        let doneByLog = Set(DoneState.doneIds(plan: plan, logs: logs))
        let logTimes = Dictionary(doneByLog.compactMap { id in log(for: id).map { (id, $0.completedAt) } },
                                  uniquingKeysWith: { a, _ in a })
        let declared = Dictionary(doneByLog.compactMap { id in
            log(for: id).flatMap { $0.declared == true ? (id, $0.doneFraction ?? 1) : nil }
        }, uniquingKeysWith: { a, _ in a })
        let links = HealthLinking.resolve(sessions: sessions, activities: recentActivities, doneByLog: doneByLog,
                                          logTimes: logTimes, declared: declared, choices: activityChoices,
                                          ownBundlePrefix: Bundle.main.bundleIdentifier)
        linksCache = links
        return links
    }
    @ObservationIgnored private var linksCache: HealthLinks?

    /// Rien d'avant la dernière réinitialisation : un nouveau plan n'hérite pas des anciennes séances.
    private var recentActivities: [HealthActivity] {
        healthActivities.filter { a in lastReset.map { a.start >= $0 } ?? true }
    }

    /// Migration #236 faite. Dans les réglages, pas dans `activities.json` : une ancienne version qui réécrit le
    /// fichier ne la fait pas refaire (elle transformerait des activités en gris en séances faites).
    static let autoLinksMigratedKey = "autoLinksMigrated"

    /// Migration #236, une fois : les activités reliées d'office par une version précédente le restent.
    /// Seulement avec le plan lu : sans lui, rien ne peut être relié, et la migration attend le lancement suivant.
    private func migrateAutoLinks() {
        guard !defaults.bool(forKey: Self.autoLinksMigratedKey), let plan else { return }
        activityChoices = HealthLinking.migrated(activityChoices, sessions: plan.sessions,
                                                 activities: recentActivities,
                                                 doneByLog: Set(DoneState.doneIds(plan: plan, logs: logs)),
                                                 ownBundlePrefix: Bundle.main.bundleIdentifier)
        // Écriture ratée : la migration est refaite au prochain lancement.
        guard persistActivityFile() else { return }
        defaults.set(true, forKey: Self.autoLinksMigratedKey)
    }

    /// Course envoyée à la montre par Coach (#236) : l'activité du même type enregistrée juste après est reliée
    /// d'office à cette séance (retirable).
    func recordLaunch(_ sessionId: String, at date: Date = .now) {
        activityChoices.recordLaunch(sessionId, at: date)
        persistActivityFile()
        // Départ de la montre reçu en retard : une activité déjà comptée passe peut-être en second.
        if !healthLinks.secondary.isEmpty { Task { await enqueueAdaptation { await self.undoOutrankedMains() } } }
    }

    /// « Annuler » avant le départ, ou course abandonnée.
    func cancelLaunch(_ sessionId: String, at now: Date = .now) {
        activityChoices.cancelLaunch(sessionId, at: now)
        persistActivityFile()
    }

    #if DEBUG
    /// Tests : séances Santé fictives, sans lire Santé.
    func setHealthActivitiesForTesting(_ list: [HealthActivity]) { healthActivities = list }
    #endif

    /// La montée des courses récentes, relue sans faire attendre le reste (#294).
    private func fillClimbs(now: Date) {
        let ids = healthActivities.filter { Self.missesClimb($0, own: Bundle.main.bundleIdentifier, now: now) }.map(\.id)
        guard !ids.isEmpty, !DemoMode.isOn else { return }
        Task {
            for id in ids {
                guard let up = await HealthReader().climb(of: id),
                      let i = healthActivities.firstIndex(where: { $0.id == id }), healthActivities[i].ascentM == nil else { continue }
                healthActivities[i].ascentM = up
                persistActivityFile()
            }
        }
    }

    /// Faite dans Coach (journal) ou avec une autre app (Santé).
    func isDone(_ sessionId: String) -> Bool {
        log(for: sessionId) != nil || healthLinks.bySession[sessionId] != nil
    }

    func healthLink(for sessionId: String) -> HealthLinks.Link? {
        log(for: sessionId) == nil ? healthLinks.bySession[sessionId] : nil
    }

    // MARK: Ressenti sur l'accueil (#154)

    /// Marquée « séance du jour » à la place de la séance prévue (et pas la séance elle-même faite ailleurs, #236).
    func replaces(_ link: HealthLinks.Link, _ session: PlannedSession) -> Bool {
        link.kind == .main && !ReplacementPlanner.isSameSession(link.activity, as: session)
    }

    /// Activité enregistrée par la montre pour une séance faite (reliée, ou faite aussi dans Coach).
    func doneActivity(for sessionId: String) -> HealthActivity? {
        healthLinks.bySession[sessionId]?.activity ?? healthLinks.absorbedBySession[sessionId]
    }

    /// Ressenti noté pour une séance faite (retour Coach, sinon celui noté sur l'activité).
    func doneEffort(for sessionId: String) -> Int? {
        if let rpe = log(for: sessionId)?.rpe { return rpe }
        return healthLinks.bySession[sessionId].flatMap { activityChoices.efforts[$0.activity.id] }
    }

    /// Ressenti d'un appui sur l'accueil. Séance du plan : un retour de séance (le coach adapte la suite, B2),
    /// en gardant ce qui a déjà été noté. Autre sport choisi comme séance du jour : le ressenti de l'activité.
    func rateDone(_ session: PlannedSession, effort: Int) async {
        if let link = healthLinks.bySession[session.id], link.kind == .main {
            // Attendre l'adaptation (B1) : le mot du coach et son annonce VoiceOver décrivent le plan adapté.
            await setEffort(effort, for: link.activity).value
            return
        }
        // Activité Santé de cette séance : même ressenti sur sa page (la charge et le coach lisent le retour).
        if let activity = doneActivity(for: session.id) {
            activityChoices.efforts[activity.id] = effort
            persistActivityFile()
        }
        let existing = log(for: session.id)
        await saveFeedback(for: session, rpe: effort, note: existing?.note ?? "", pain: existing?.pain,
                           doneFraction: existing?.doneFraction, fatigued: existing?.fatigued == true,
                           completedAt: healthLinks.bySession[session.id]?.activity.end)
    }

    /// Ressenti noté sur la page d'une activité Santé. Si elle rend faite une séance du plan (reliée d'elle-même,
    /// ou aussi notée dans Coach), même chemin que l'accueil : un retour de séance, le coach adapte la suite (B2).
    func rateActivity(_ effort: Int, for activity: HealthActivity) async {
        let sessionId = healthLinks.bySession.first { $0.value.activity.id == activity.id && $0.value.kind == .auto }?.key
            ?? absorbedSession(for: activity.id)?.id
        guard let sessionId, let session = plan?.sessions.first(where: { $0.id == sessionId }) else {
            await setEffort(effort, for: activity).value
            return
        }
        await rateDone(session, effort: effort)
    }

    /// Séance faite dans Coach que cette activité double (aussi enregistrée par la montre, #154).
    func absorbedSession(for activityId: String) -> PlannedSession? {
        guard let id = healthLinks.absorbedBySession.first(where: { $0.value.id == activityId })?.key else { return nil }
        return plan?.sessions.first { $0.id == id }
    }

    /// Le mot du coach après le ressenti (#44, #154) ; nil tant que le ressenti n'est pas noté.
    func debrief(for session: PlannedSession, now: Date = .now) -> CoachDebrief? {
        guard let effort = doneEffort(for: session.id) else { return nil }
        let activity = doneActivity(for: session.id)
        let log = log(for: session.id)
        let measures = CoachDebrief.Measures(
            minutes: activity?.minutes,
            distanceKm: activity?.distanceKm,
            avgHR: activity?.avgHR.map { Int($0.rounded()) },
            setsDone: session.type == .run ? nil : log?.sets.map(\.count),
            doneFraction: log?.doneFraction,
            pain: log?.pain,
            fatigued: log?.fatigued == true,
            replacedBy: healthLinks.bySession[session.id].flatMap { replaces($0, session) ? $0.activity.info.label : nil })
        var changes = log.map { feedbackChanges(of: $0).map(\.session) } ?? []
        // Autre sport choisi comme séance du jour : ce que le coach a changé pour lui (B1).
        if let link = healthLinks.bySession[session.id], link.kind == .main,
           let a = activityChoices.adaptations[link.activity.id], let plan {
            changes += a.originals.compactMap { o in
                plan.sessions.first { $0.id == o.id && $0.coachNote != nil && $0.coachNote == a.lightNotes[o.id] }
            }
        }
        let next = plan?.sessions
            .filter { s in !isDone(s.id) && s.id != session.id && (s.startDate ?? .distantPast) > now }
            .min { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) }
        return .make(session: session, effort: effort, measures: measures, changes: changes,
                     next: next?.effective, now: now)
    }

    /// Relit les séances Santé de la semaine (depuis le lundi précédent), sans jamais demander l'accès ici.
    func refreshActivities(now: Date = .now) async {
        if DemoMode.isOn {
            // Captures : écran du résultat d'un test (#168, lot 3).
            if DemoMode.showsRunTestResult, !demoRunTestShown, let last = runTests().last {
                demoRunTestShown = true
                newRunTestResult = last
            }
            // Captures : état de la nuit fictif, séance du jour adaptée comme sur un vrai iPhone (#186).
            if let demo = DemoMode.recovery.flatMap(RecoveryState.init(rawValue:)) {
                defaults.removeObject(forKey: Self.recoveryKeptPrefix + Day.key(now))
                recoveryState = demo
                recoveryStateDay = Calendar.current.startOfDay(for: now)
                recoveryReadiness = .ready
                await enqueueAdaptation { await self.adaptToday(now: now) }
            }
            return
        }
        // WOD pas encore comptés (effort ressenti jamais noté) : comptés après le délai d'attente (#219).
        for log in logs where log.chrono?.isEmpty == false && log.archivedAt == nil { countRenfoRecords(log, now: now) }
        // Tirer pour actualiser et relectures différées peuvent se croiser (#153) : seule la plus récente compte.
        refreshGeneration += 1
        let generation = refreshGeneration
        if connectsToWatch, await HealthReader().wasReadRequested() {
            // Le niveau de risque de la semaine n'est gardé qu'une fois cette lecture et ses zones terminées.
            zonesRead = false
            // 20 semaines : risque de blessure (#166) ; charge des 4 dernières semaines et niveau de course (#115).
            let from = Calendar.current.date(byAdding: .day, value: -max(LoadPlanner.levelDays, InjuryRisk.historyDays),
                                             to: Calendar.current.startOfDay(for: now)) ?? now
            let list = await HealthReader().activities(from: from, to: now)
            // Une lecture lancée après celle-ci écrira un résultat plus frais : ne pas l'écraser.
            guard generation == refreshGeneration else { return }
            // Lecture en échec : le cache est gardé tel quel, et le risque de la semaine reste à calculer.
            if let list {
                // La période relue remplace ce qu'on avait (séances supprimées de Santé comprises) ; le reste est gardé.
                let merged = (healthActivities.filter { $0.start < from } + Self.keepingClimbs(activityChoices.corrected(list), from: healthActivities)).sorted { $0.start < $1.start }
                if merged != healthActivities {
                    healthActivities = merged
                    persistActivityFile()
                    pushToWatch()
                }
                fillClimbs(now: now)
                updateRunLevel(now: now)
                await refreshRunTests(generation: generation)
                guard generation == refreshGeneration else { return }
                await refreshZoneTimes(now: now, generation: generation)
                guard generation == refreshGeneration else { return }
            }
        } else {
            zonesRead = true  // pas d'accès à Santé : le risque se calcule avec les séances Coach seules
        }
        // Mesures de la nuit (#186) : autorisation à part, relues même sans accès aux séances Santé.
        await refreshRecovery(now: now)
        guard generation == refreshGeneration else { return }
        await settleDoneElsewhere(now: now)
        // Sports faits ailleurs et charge de la semaine : le plan s'ajuste (#115), même sans accès à Santé
        // (la charge compte aussi les séances Coach). Sans effet si rien n'a changé.
        await enqueueAdaptation {
            await self.undoOutrankedMains()
            await self.readaptExtras(now: now)
        }
        // App mise à jour avec un coach qui a changé : le plan suit, une fois Santé lue et la semaine décidée.
        await updatePlanAfterAppUpdate(now: now)
    }

    @ObservationIgnored private var refreshGeneration = 0
    @ObservationIgnored private var demoRunTestShown = false

    /// Niveau de course appris des footings et sorties longues, faits dans Coach ou ailleurs (#115).
    private func updateRunLevel(now: Date) {
        let level = LoadPlanner.runLevel(healthActivities, excluded: qualityActivityIds(), now: now)
        var memory = CoachStorage.loadMemory()
        guard memory.runTypicalPaceSecPerKm != level.typicalPaceSecPerKm
                || memory.runBestPaceSecPerKm != level.bestPaceSecPerKm else { return }
        // Plus aucune course récente : le niveau n'est plus connu (pas de vieille valeur gardée).
        memory.runTypicalPaceSecPerKm = level.typicalPaceSecPerKm
        memory.runBestPaceSecPerKm = level.bestPaceSecPerKm
        try? CoachStorage.save(memory: memory)
    }

    /// Courses Santé reliées à une séance de qualité (escaliers, fractionné) : pas représentatives du niveau.
    private func qualityActivityIds() -> Set<String> {
        let sessions = Dictionary((plan?.sessions ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var quality = Set(healthLinks.bySession.compactMap { id, link in
            sessions[id]?.role == .quality ? link.activity.id : nil
        })
        // Séance de qualité enregistrée par la montre puis notée dans Coach (#154) : exclue aussi.
        quality.formUnion(healthLinks.absorbedBySession.compactMap { id, a in
            sessions[id]?.role == .quality ? a.id : nil
        })
        // Autres séances du jour d'une séance de qualité, et activité en gris le jour d'une séance de qualité non
        // faite (#236) : sûrement un fractionné ou des escaliers, pas une allure de footing.
        let missedQualityDays = Set((plan?.sessions ?? []).filter { $0.role == .quality && !isDone($0.id) }.compactMap(\.dayStart))
        for (id, list) in healthLinks.others where sessions[id]?.role == .quality {
            quality.formUnion(list.map(\.activity.id))
        }
        quality.formUnion(healthLinks.extras.filter { a in
            missedQualityDays.contains { Calendar.current.isDate($0, inSameDayAs: a.start) }
        }.map(\.id))
        // Escaliers et fractionné faits avec Coach (enregistrés par la montre, jamais reliés) : exclus aussi.
        let qualityLogs = logs.filter { l in l.archivedAt == nil && l.kind == nil && sessions[l.sessionId]?.role == .quality }
        for a in healthActivities where qualityLogs.contains(where: { HealthLinks.isSameSession(a, completedAt: $0.completedAt) }) {
            quality.insert(a.id)
        }
        return quality
    }

    /// Autre plan ou plan réinitialisé : les choix (« Séance principale du jour »…) ne passent pas au suivant.
    private func forgetActivityChoices() {
        let efforts = activityChoices.efforts
        let kinds = activityChoices.kinds
        activityChoices = ActivityChoices()
        activityChoices.efforts = efforts
        activityChoices.kinds = kinds
        persistActivityFile()
        // Rien de l'ancien plan ne passe au suivant : plus rien à migrer (#236).
        defaults.set(true, forKey: Self.autoLinksMigratedKey)
    }

    /// Le type d'une activité se corrige, sauf quand c'est l'enregistrement d'une séance suivie dans Coach (#221).
    func canCorrectKind(of activity: HealthActivity) -> Bool {
        guard let session = absorbedSession(for: activity.id), let log = log(for: session.id) else { return true }
        return log.declared == true || Self.isRating(log, of: activity)
    }

    /// Le journal vient du ressenti noté sur cette activité (`rateDone`), pas d'une séance suivie dans Coach.
    private static func isRating(_ log: SessionLog, of activity: HealthActivity) -> Bool {
        log.declared != true && log.sets == nil && abs(log.completedAt.timeIntervalSince(activity.end)) < 1.5
    }

    /// Séance que cette activité représente d'office, avec ou sans retour noté depuis : lancée depuis Coach, reliée
    /// avant #236, ou prise pour la séance par un retour noté.
    private func ownSession(of activity: HealthActivity) -> PlannedSession? {
        if healthLinks.link(for: activity.id)?.kind == .auto, let id = healthLinks.session(for: activity.id) {
            return plan?.sessions.first { $0.id == id }
        }
        // Retour noté sur elle, ou « Je l'ai faite » qui l'a prise pour la séance prévue.
        guard let absorbed = absorbedSession(for: activity.id), let log = log(for: absorbed.id),
              log.declared == true || Self.isRating(log, of: activity) else { return nil }
        return absorbed
    }

    /// « C'était quoi ? » (#221) : le coach traite l'activité comme ce sport-là. Santé n'est pas modifié.
    /// Elle comptait d'office pour une séance d'un autre type : elle la remplace (la journée reste faite), et le
    /// ressenti est jugé pour le sport fait. Rien n'est effacé : revenir au bon type remet tout comme avant.
    func correctKind(_ kind: String, for activity: HealthActivity) async {
        guard kind != activity.kind, canCorrectKind(of: activity) else { return }
        let id = activity.id
        var changedLog: UUID?
        let before = healthLinks.session(for: id)

        func setLogKind(_ logId: UUID?, _ kind: String?, effort: Int?) {
            guard let i = logs.firstIndex(where: { $0.id == logId }) else { return }
            logs[i].kind = kind
            if let effort { logs[i].rpe = effort }
            changedLog = logId
            persistLogs()
        }

        if let old = activityChoices.converted[id],
           let session = plan?.sessions.first(where: { $0.id == old.sessionId }), ActivityCatalog.canBe(kind, session) {
            // Retour au bon type : la séance prévue elle-même, avec son retour (même après « Retirer » ou « Plutôt pour »).
            activityChoices.mainFor[id] = nil
            activityChoices.detached.remove(id)
            activityChoices.mainOrder.removeAll { $0 == id }
            if old.wasKept { activityChoices.keptAuto[id] = old.sessionId }
            activityChoices.converted[id] = nil
            if log(for: old.sessionId) == nil {
                setLogKind(old.logId, nil, effort: activityChoices.efforts[id])
            }
        } else if let session = ownSession(of: activity), !ActivityCatalog.canBe(kind, session) {
            let log = log(for: session.id)
            activityChoices.converted[id] = .init(sessionId: session.id, logId: log?.id,
                                                  wasKept: activityChoices.keptAuto[id] != nil)
            if let log {
                activityChoices.efforts[id] = log.rpe ?? activityChoices.efforts[id]
                setLogKind(log.id, SessionLog.replacedKind, effort: nil)
            }
            activityChoices.keptAuto[id] = nil
            activityChoices.mainFor[id] = session.id
            // Elle était la première (reliée d'office) : elle le reste.
            activityChoices.mainOrder.removeAll { $0 == id }
            activityChoices.mainOrder.insert(id, at: 0)
        }
        activityChoices.kinds[id] = kind
        healthActivities = activityChoices.corrected(healthActivities)
        persistActivityChoices()
        updateRunLevel(now: clock())
        var corrected = activity
        corrected.kind = kind
        await enqueueAdaptation {
            if let changedLog { await self.readaptFeedback(changedLog) }
            await self.readaptExtras()
            await self.readapt(corrected)
            // Plus la première séance du jour : la suivante change le plan à sa place, comme après « Retirer ».
            if let before, let next = self.healthLinks.bySession[before], next.kind == .main, next.activity.id != id {
                await self.readapt(next.activity)
            }
        }
    }

    /// Séances que cette activité peut faire ou remplacer, la plus probable d'abord (#221).
    /// Déjà comptée pour une séance (type corrigé) : la séance d'escaliers de la semaine reste proposée.
    func replaceables(for activity: HealthActivity) -> [PlannedSession] {
        HealthLinking.replaceables(for: activity, sessions: plan?.sessions ?? [], isDone: isDone)
    }

    /// Séance du plan que cette activité peut remplacer (« Séance principale du jour »).
    func replaceable(for activity: HealthActivity) -> PlannedSession? {
        HealthLinking.replaceable(for: activity, sessions: plan?.sessions ?? [], isDone: isDone)
    }

    func markMain(_ activity: HealthActivity, replacing sessionId: String) async {
        let before = healthLinks.session(for: activity.id)
        activityChoices.mainFor[activity.id] = sessionId
        activityChoices.mainOrder.removeAll { $0 == activity.id }
        activityChoices.mainOrder.append(activity.id)
        activityChoices.detached.remove(activity.id)
        activityChoices.frozen.remove(activity.id)
        persistActivityChoices()
        // D'abord retirer ce que ce sport faisait « en plus », puis appliquer la séance du jour :
        // sinon le lendemain serait allégé deux fois, puis remis complet (relecture coach, #115).
        await enqueueAdaptation {
            await self.readaptExtras()
            await self.readapt(activity)
            // « Plutôt pour » (#221) : la séance qu'elle quitte passe à l'activité suivante, comme après « Retirer ».
            if let before, before != sessionId, let next = self.healthLinks.bySession[before], next.kind == .main {
                await self.readapt(next.activity)
            }
        }
    }

    /// « Retirer » (#236) : la séance principale redevient une activité en plus, et ce que le coach avait changé
    /// revient comme avant. Si une autre séance principale reste pour cette séance, c'est elle qui compte.
    func unlink(_ activity: HealthActivity) async {
        let sessionId = healthLinks.session(for: activity.id)
        activityChoices.mainFor[activity.id] = nil
        activityChoices.keptAuto[activity.id] = nil
        activityChoices.mainOrder.removeAll { $0 == activity.id }
        activityChoices.detached.insert(activity.id)
        persistActivityChoices()
        await enqueueAdaptation {
            await self.readapt(activity)
            // L'autre séance principale devient la première : le coach applique ce qu'elle change.
            if let sessionId, let next = self.healthLinks.bySession[sessionId], next.kind == .main {
                await self.readapt(next.activity)
            }
        }
    }

    /// Après « Retirer », la séance reste faite (journal Coach ou autre séance principale).
    /// (Retirer la séance faite dans Coach elle-même, `absorbed`, la rend à faire : « Marquer comme non faite ».)
    func staysDone(_ sessionId: String, without activityId: String) -> Bool {
        if healthLinks.absorbedBySession[sessionId]?.id == activityId { return false }
        return log(for: sessionId) != nil || healthLinks.links(for: sessionId).contains { $0.activity.id != activityId }
    }

    /// Enregistre le ressenti d'une activité ; la tâche rendue se termine quand le plan est adapté.
    @discardableResult
    func setEffort(_ rpe: Int, for activity: HealthActivity) -> Task<Void, Never> {
        activityChoices.efforts[activity.id] = rpe
        persistActivityFile()
        // Séance du jour : le plan s'ajuste au ressenti noté (#44).
        if activityChoices.mainFor[activity.id] != nil {
            return Task { await enqueueAdaptation { await self.readapt(activity) } }
        } else if let later = logs.filter({ $0.archivedAt == nil && $0.kind == nil && $0.completedAt >= activity.start })
                    .min(by: { $0.completedAt < $1.completedAt }) {
            // Retour Coach déjà saisi après ce sport : le premier est réévalué avec ce ressenti (#115).
            // (readaptFeedback recalcule aussi les sports en plus et la charge.)
            let id = later.id
            return Task { await enqueueAdaptation { await self.readaptFeedback(id) } }
        } else {
            // Sport en plus : l'allègement suit le ressenti (#115).
            return Task { await enqueueAdaptation { await self.readaptExtras() } }
        }
    }

    // MARK: Sport fait avec une autre app, lot C1 (#115)

    /// Recalcule ce que les sports en plus changent au plan, en une seule écriture.
    /// Appelé à l'intérieur d'une adaptation (jamais via `enqueueAdaptation` depuis une autre).
    private func readaptExtras(now: Date? = nil) async {
        let now = now ?? clock()
        await settleHardSports(now: now)
        guard let before = plan else { return }
        // Les séances du jour après la première (#236) fatiguent autant qu'un sport en plus : même allègement.
        let links = healthLinks
        let (current, choices) = ExtraActivityPlanner.reconcile(plan: before, choices: activityChoices,
                                                                extras: links.extras + links.secondary,
                                                                isDone: isDone, now: now)
        if choices != activityChoices || current != before {
            activityChoices = choices
            persistActivityFile()
            if current != before { await saveEdits(current) }
        }
        await readaptLoad(now: now)
        await adaptToday(now: now)
    }

    // MARK: Récupération du matin (#186)

    /// État de la nuit (VFC, FC de repos, sommeil comparés à la normale) ; `.unknown` sans mesures.
    private(set) var recoveryState: RecoveryState = .unknown
    /// Mesures de la nuit : prêtes, nuits encore nécessaires, ou aucune ; nil tant que la lecture n'est pas
    /// autorisée.
    private(set) var recoveryReadiness: RecoveryReadiness?
    /// Version proposée de la séance du jour quand le réglage est désactivé (id → version).
    private(set) var recoveryProposal: [String: PlannedSession] = [:]
    /// Réglage « Adapter à ma récupération » (activé par défaut) : la séance du jour change toute seule.
    private(set) var recoveryAuto = true

    static let recoveryAutoKey = "recoveryAuto"
    private static let recoveryKeyPrefix = "recovery:"
    static let recoveryKeptPrefix = "recovery-kept:"
    static let recoveryStatePrefix = "recoveryState:"

    /// Réglage enregistré (activé si jamais réglé). `bool(forKey:)` lit aussi « NO » passé au lancement.
    private func readRecoveryAuto() -> Bool {
        defaults.object(forKey: Self.recoveryAutoKey) == nil ? true : defaults.bool(forKey: Self.recoveryAutoKey)
    }
    /// Jour de `recoveryState` : un état d'hier n'est jamais utilisé aujourd'hui.
    private var recoveryStateDay: Date?
    /// Lectures de récupération qui se croisent : seule la plus récente publie son résultat.
    private var recoveryGeneration = 0

    /// État de la nuit d'aujourd'hui : celui lu dans Santé, sinon celui enregistré plus tôt dans la journée
    /// (au lancement, avant que Santé soit relu).
    func currentRecovery(now: Date) -> RecoveryState {
        if recoveryState != .unknown, recoveryStateDay == Calendar.current.startOfDay(for: now) { return recoveryState }
        return (defaults.string(forKey: Self.recoveryStatePrefix + Day.key(now))).flatMap(RecoveryState.init(rawValue:)) ?? .unknown
    }

    /// Relit les mesures de la nuit, si leur lecture a été autorisée.
    func refreshRecovery(now: Date = .now) async {
        recoveryAuto = readRecoveryAuto()
        guard !DemoMode.isOn else { updateRecoveryProposal(now: now); return }
        recoveryGeneration += 1
        let generation = recoveryGeneration
        let reader = HealthReader()
        let requested = await reader.wasRecoveryReadRequested()
        guard generation == recoveryGeneration else { return }
        guard requested else {
            recoveryReadiness = nil
            recoveryState = .unknown
            return
        }
        let m = await reader.recoveryMeasures(ending: now)
        guard generation == recoveryGeneration else { return }
        recoveryReadiness = Recovery.readiness(hrv: m.hrv, now: now)
        let resting = m.resting.map(\.value).filter { Recovery.restingRange.contains($0) }.suffix(14)
        if !resting.isEmpty { defaults.set(resting.reduce(0, +) / Double(resting.count), forKey: Self.restingHeartRateKey) }
        recoveryState = Recovery.state(hrv: m.hrv, restingHR: m.resting, sleep: m.sleep, now: now)
        recoveryStateDay = Calendar.current.startOfDay(for: now)
        if recoveryState == .veryLow { rememberRestDay(now) }
        defaults.set(recoveryState.rawValue, forKey: Self.recoveryStatePrefix + Day.key(now))
        for k in defaults.dictionaryRepresentation().keys
        where (k.hasPrefix(Self.recoveryStatePrefix) || k.hasPrefix(Self.recoveryKeptPrefix)) && !k.hasSuffix(Day.key(now)) {
            defaults.removeObject(forKey: k)
        }
        updateRecoveryProposal(now: now)
    }

    /// « Autoriser Santé » des réglages : demande la lecture des mesures de la nuit, puis les relit.
    func authorizeRecovery() async {
        try? await HealthReader().requestRecoveryAuthorization()
        await refreshRecovery()
        await enqueueAdaptation { await self.adaptToday(now: .now) }
    }

    private func recoveryKey(_ now: Date) -> String { Self.recoveryKeyPrefix + Day.key(Calendar.current.startOfDay(for: now)) }
    private func recoveryKept(_ now: Date) -> Bool { defaults.bool(forKey: Self.recoveryKeptPrefix + Day.key(now)) }

    /// Séances en cours (montre, séance guidée) : jamais changées.
    private var runningIds: Set<String> {
        Set([runInProgress()?.id, GuidedMirror.shared.live?.sessionId].compactMap { $0 })
    }

    /// Une hausse est-elle permise aujourd'hui ? Mêmes signaux que pour les intervalles : douleur récente,
    /// fatigue au plafond, risque de blessure, frein, très forte hausse de volume, semaine plus légère dans le plan.
    private func recoveryAllowsHarder(now: Date) -> Bool {
        let monday = PlanWeeks.start(of: now)
        guard !recentPain(now: now), !fatigueAboveCeiling(now: now), injuryRiskLevel(now: now) == .normal,
              !defaults.bool(forKey: Self.brakeKeyPrefix + Day.key(monday)),
              (LoadPlanner.ratio(loadItems(), weekStart: monday) ?? 0) <= LoadPlanner.noProgressionRatio,
              (progressionFactor(now: now) ?? 1) < IntervalPlanner.noRiseFactor else { return false }
        return true
    }

    /// Semaine d'une course officielle ou de sa récupération (#177) : rien ne monte.
    private func raceWeek(_ monday: Date) -> Bool {
        (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: monday) }
            .contains { day in plan?.races?.contains { $0.surrounds(day) } ?? false }
    }

    /// Semaine voulue plus légère par le plan pour ce type de séance (récupération, affûtage) : pas de hausse.
    private func lighterWeek(for type: SessionType, now: Date) -> Bool {
        let monday = PlanWeeks.start(of: now)
        if raceWeek(monday) { return true }
        guard let planned = plan?.sessions, let previous = Calendar.current.date(byAdding: .day, value: -7, to: monday)
        else { return false }
        let sessions = CircuitPlanner.counting(droppedDaysOff, in: planned)
        func minutes(from start: Date) -> Double {
            let end = start.addingTimeInterval(7 * 86_400)
            return sessions.filter { s in s.type == type && (s.dayStart.map { $0 >= start && $0 < end } ?? false) }
                .reduce(0) { $0 + LoadPlanner.minutes(of: $1) }
        }
        let before = minutes(from: previous)
        return before > 0 && minutes(from: monday) < before * 0.9
    }

    /// Plus dure, la semaine garde au moins 75 % de son temps de course en facile.
    private func keepsEasyShare(_ new: PlannedSession, replacing old: PlannedSession, now: Date) -> Bool {
        guard new.type == .run, let sessions = plan?.sessions,
              let week = PlanWeeks.calendar(timeZone: Calendar.current.timeZone).dateInterval(of: .weekOfYear, for: now)
        else { return true }
        let inWeek = sessions.filter { s in s.dayStart.map { $0 >= week.start && $0 < week.end } ?? false }
            .map { $0.id == old.id ? new : $0 }
        let run = inWeek.filter { $0.type == .run }.reduce(0) { $0 + LoadPlanner.minutes(of: $1) }
        let hard = inWeek.reduce(0) { $0 + IntervalPlanner.hardMinutes(of: $1) }
        return run <= 0 || hard <= run * margins.hardShare
    }

    /// Version adaptée de la séance du jour, ou nil.
    private func recoveryVersion(of s: PlannedSession, now: Date) -> PlannedSession? {
        let state = currentRecovery(now: now)
        let allowHarder = state.allowsPush && recoveryAllowsHarder(now: now) && !lighterWeek(for: s.type, now: now)
        guard let v = Recovery.todayVersion(s, state: state, allowHarder: allowHarder,
                                            sessionMinutes: progressionLimits().sessionMinutes) else { return nil }
        if v.coachNote == Recovery.harderNote, !keepsEasyShare(v, replacing: s, now: now) { return nil }
        return v
    }

    /// Séance du jour, pas faite ni en cours (la première adaptable, ou celle demandée).
    private func todaySession(now: Date, id: String? = nil) -> PlannedSession? {
        let today = Calendar.current.startOfDay(for: now)
        let running = runningIds
        return plan?.sessions.first { s in
            // Séance générée à la demande : le coach n'y touche jamais (#235).
            (id == nil || s.id == id) && s.dayStart == today && !isDone(s.id) && !running.contains(s.id)
                && Self.coachMayChange(s)
        }
    }

    /// Réglage activé : la séance du jour devient plus dure ou plus facile selon la nuit. Réévaluée jusqu'au
    /// début de la séance (une mesure arrivée plus tard peut passer de « plus dure » à « plus facile ») ;
    /// « Garder le plan prévu » est respecté toute la journée. Seule exception à « jamais le jour même » (#186).
    private func adaptToday(now: Date = .now) async {
        recoveryAuto = readRecoveryAuto()
        defer { updateRecoveryProposal(now: now) }
        // Séance générée allégée avant #235 : remise comme avant, sans attendre la décision du matin.
        if let applied = activityChoices.byFeedback[recoveryKey(now)]?.originals.first, applied.isGenerated, !isDone(applied.id),
           !runningIds.contains(applied.id) {
            await takeBackRecovery(now: now)
        }
        // Partie un autre jour depuis (échange retiré, plan recalculé) : elle ne bloque plus la séance du jour.
        if let applied = activityChoices.byFeedback[recoveryKey(now)]?.originals.first, !lockedCheck(applied.id),
           plan?.sessions.contains(where: { $0.id == applied.id && $0.date != Day.key(now) }) == true {
            await takeBackRecovery(now: now)
        }
        guard recoveryAuto, !recoveryKept(now) else { return }
        if let applied = activityChoices.byFeedback[recoveryKey(now)]?.originals.first, let s = todaySession(now: now, id: applied.id) {
            // Déjà adaptée : rien si la décision tient encore.
            if recoveryVersion(of: applied, now: now)?.coachNote == s.coachNote { return }
            await takeBackRecovery(now: now)
        }
        guard activityChoices.byFeedback[recoveryKey(now)] == nil,
              let s = plan?.sessions.first(where: { candidate in
                  todaySession(now: now, id: candidate.id) != nil && recoveryVersion(of: candidate, now: now) != nil
              }) else { return }
        await applyRecovery(to: s.id, now: now)
    }

    /// Le plan sans l'adaptation du matin. Une durée choisie depuis est gardée, refaite à partir de la séance prévue.
    private func withoutRecovery(_ existing: ActivityChoices.Adaptation, in before: TrainingPlan) -> TrainingPlan {
        var restored = ReplacementPlanner.undo(existing, in: before, isDone: isDone)
        for original in existing.originals {
            guard let i = restored.sessions.firstIndex(where: { $0.id == original.id }),
                  let was = before.sessions.first(where: { $0.id == original.id }), was != restored.sessions[i],
                  was.targetMinutes != original.targetMinutes else { continue }
            restored.sessions[i].targetMinutes = original.targetMinutes
            durationBases[original.id] = nil
            let base = restored.sessions[i]
            if let minutes = was.targetMinutes,
               let adapted = SessionDuration.adapt(base, to: minutes, context: durationContext(for: base)) {
                durationBases[original.id] = DurationBase(base: base, applied: adapted.session)
                restored.sessions[i] = adapted.session
            }
            persistOriginals()
        }
        return restored
    }

    /// La séance adaptée ce matin redevient celle du plan.
    private func takeBackRecovery(now: Date) async {
        guard let before = plan, let existing = activityChoices.byFeedback[recoveryKey(now)] else { return }
        let restored = withoutRecovery(existing, in: before)
        var choices = activityChoices
        choices.byFeedback[recoveryKey(now)] = nil
        activityChoices = choices
        persistActivityFile()
        if restored != before { if DemoMode.isOn { plan = restored } else { await saveEdits(restored) } }
    }

    /// Applique la version adaptée d'une séance du jour (automatique, ou bouton « Alléger » / « Corser »).
    private func applyRecovery(to id: String, now: Date) async {
        guard var current = plan, let s = todaySession(now: now, id: id), let new = recoveryVersion(of: s, now: now),
              let i = current.sessions.firstIndex(where: { $0.id == s.id }) else { return }
        var adaptation = ActivityChoices.Adaptation()
        adaptation.originals = [s]
        adaptation.lightNotes[s.id] = new.coachNote
        current.sessions[i] = new
        var choices = activityChoices
        for k in choices.byFeedback.keys where k.hasPrefix(Self.recoveryKeyPrefix) && k < recoveryKey(now) {
            choices.byFeedback[k] = nil
        }
        choices.byFeedback[recoveryKey(now)] = adaptation
        activityChoices = choices
        persistActivityFile()
        // Mode démo : plan d'exemple en mémoire seulement, jamais enregistré.
        if DemoMode.isOn { plan = current } else { await saveEdits(current) }
    }

    /// Réglage changé : activé, la séance du jour s'adapte tout de suite ; désactivé, la carte propose.
    func setRecoveryAuto(_ on: Bool) async {
        defaults.set(on, forKey: Self.recoveryAutoKey)
        recoveryAuto = on
        await enqueueAdaptation { await self.adaptToday(now: .now) }
        updateRecoveryProposal(now: .now)
    }

    /// Bouton « Alléger » ou « Corser » (réglage désactivé), pour la séance affichée.
    func adaptTodayToRecovery(_ id: String, now: Date = .now) async {
        let was = activityChoices.byFeedback[recoveryKey(now)] != nil
        defaults.removeObject(forKey: Self.recoveryKeptPrefix + Day.key(now))
        await enqueueAdaptation { await self.applyRecovery(to: id, now: now) }
        updateRecoveryProposal(now: now)
        noteRecovery(id, was: was, now: now)
    }

    /// Adaptée ou remise comme prévue : l'un annule l'autre.
    private func noteRecovery(_ id: String?, was: Bool, now: Date) {
        let adapted = activityChoices.byFeedback[recoveryKey(now)] != nil
        guard let id, let plan, adapted != was else { return }
        var undo = PlanUndo(label: adapted ? "Séance adaptée" : "Séance gardée", planId: plan.planId)
        undo.recovery = .init(sessionId: id, day: Day.key(now), adapted: adapted, session: plan.sessions.first { $0.id == id })
        keepUndo(undo)
    }

    /// « Garder le plan prévu » : la séance du jour redevient celle du plan, et le reste aujourd'hui.
    func keepPlannedToday(now: Date = .now) async {
        let adapted = activityChoices.byFeedback[recoveryKey(now)]?.originals.first?.id
        await enqueueAdaptation {
            guard let before = self.plan, let existing = self.activityChoices.byFeedback[self.recoveryKey(now)],
                  let applied = existing.originals.first, !self.runningIds.contains(applied.id),
                  !self.isDone(applied.id) else { return }
            self.defaults.set(true, forKey: Self.recoveryKeptPrefix + Day.key(now))
            let current = self.withoutRecovery(existing, in: before)
            var choices = self.activityChoices
            choices.byFeedback[self.recoveryKey(now)] = nil
            self.activityChoices = choices
            self.persistActivityFile()
            if current != before {
                if DemoMode.isOn { self.plan = current } else { await self.saveEdits(current) }
            }
        }
        updateRecoveryProposal(now: now)
        noteRecovery(adapted, was: adapted != nil, now: now)
    }

    /// Réglage désactivé, ou plan gardé : versions proposées pour les séances du jour (calculées ici, pas à
    /// l'affichage).
    private func updateRecoveryProposal(now: Date) {
        // Réglage désactivé, ou plan gardé : l'encadré propose encore « Alléger » / « Corser ».
        guard !recoveryAuto || recoveryKept(now), activityChoices.byFeedback[recoveryKey(now)] == nil, let plan else {
            if !recoveryProposal.isEmpty { recoveryProposal = [:] }
            return
        }
        var proposal: [String: PlannedSession] = [:]
        for s in plan.sessions where todaySession(now: now, id: s.id) != nil {
            if let v = recoveryVersion(of: s, now: now) { proposal[s.id] = v }
        }
        if proposal != recoveryProposal { recoveryProposal = proposal }
    }

    /// Ce que l'encadré de la carte du jour affiche (#186, maquette validée le 09/12) ; nil : pas d'encadré.
    func recoveryTile(for session: PlannedSession, now: Date = .now) -> RecoveryTile? {
        let today = Calendar.current.startOfDay(for: now)
        guard session.dayStart == today, !isDone(session.id), !runningIds.contains(session.id),
              Self.coachMayChange(session) else { return nil }
        if let a = activityChoices.byFeedback[recoveryKey(now)], let original = a.originals.first(where: { $0.id == session.id }),
           session.coachNote == a.lightNotes[session.id] {
            return RecoveryTile(harder: session.coachNote == Recovery.harderNote,
                                detail: Recovery.changeSummary(from: original, to: session), applied: true)
        }
        guard let v = recoveryProposal[session.id] else { return nil }
        let harder = v.coachNote == Recovery.harderNote
        return RecoveryTile(harder: harder,
                            detail: harder ? "Version plus dure possible" : "Version plus facile possible", applied: false)
    }

    // MARK: Charge de la semaine, lot C2 (#115)

    /// Séances faites (Coach et autres apps), une fois chacune : pour la charge (#115) et le risque (#166).
    /// `health` : séance Santé, avec la séance du plan qu'elle représente si elle est connue, et le ressenti ;
    /// `coach` : séance faite dans Coach sans enregistrement Santé.
    private func doneItems<T>(health: (HealthActivity, PlannedSession?, Int?) -> T,
                              coach: (PlannedSession, SessionLog) -> T) -> [T] {
        let sessions = Dictionary((plan?.sessions ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let efforts = activityChoices.efforts
        // Un seul journal par séance (le dernier), comme pour « faite ».
        let active = activeLogs
        var items: [T] = active.compactMap { l in
            guard let session = sessions[l.sessionId] else { return nil }
            // Aussi enregistrée par la montre (#154) : sa vraie durée, avec le ressenti noté dans Coach.
            if let a = healthLinks.absorbedBySession[l.sessionId], LoadPlanner.countsForLoad(a) {
                return health(a, session, l.rpe)
            }
            return coach(session, l)
        }
        let links = healthLinks
        // Toutes les séances principales, plusieurs le même jour comprises (#236) : chacune compte.
        for (sessionId, link) in links.allLinks where LoadPlanner.countsForLoad(link.activity) {
            // La séance prévue elle-même, faite avec une autre app (#236) : même effort par défaut que lancée d'ici.
            let session = sessions[sessionId].flatMap {
                link.kind == .auto || ReplacementPlanner.isSameSession(link.activity, as: $0) ? $0 : nil
            }
            items.append(health(link.activity, session, efforts[link.activity.id]))
        }
        for a in separateExtras(active) {
            items.append(health(a, nil, efforts[a.id]))
        }
        // Avant un nouveau plan : toutes les séances Santé, celles écrites par Coach sur la montre comprises
        // (les journaux archivés ne comptent pas : pas de doublon).
        if let reset = lastReset {
            for a in healthActivities where a.start < reset && LoadPlanner.countsForLoad(a) && !isMini(a) {
                items.append(health(a, nil, efforts[a.id]))
            }
        }
        return items
    }

    /// Enregistrement Santé d'une mini-séance (#205), par Coach ou par une autre app lancée en même temps : elle compte
    /// déjà avec son ressenti, pas deux fois.
    private func isMini(_ a: HealthActivity) -> Bool {
        RestDayMini.recordedAs(a, history: miniMemory.history, own: Bundle.main.bundleIdentifier)
    }

    /// Un seul journal par séance du plan faite (le dernier), comme pour « faite ».
    private var activeLogs: [SessionLog] {
        Set(logs.filter { $0.archivedAt == nil && $0.kind == nil }.map(\.sessionId))
            .compactMap { DoneState.activeLog(for: $0, in: logs) }
    }

    /// Sports en plus, sans ceux qui recouvrent une séance faite dans Coach un autre jour que prévu : la même séance.
    /// (Séance Coach qui a déjà son enregistrement, autre sport après « Je l'ai faite », activité commencée après
    /// la fin de la séance Coach : ce n'est pas elle, et ça compte, #236.)
    private func separateExtras(_ active: [SessionLog]) -> [HealthActivity] {
        let links = healthLinks
        let sessions = Dictionary((plan?.sessions ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return links.extras.filter { a in
            LoadPlanner.countsForLoad(a) && !isMini(a) && !active.contains { l in
                guard links.absorbedBySession[l.sessionId] == nil, HealthLinking.covers(a, end: l.completedAt) else { return false }
                guard l.declared == true else { return true }
                return sessions[l.sessionId].map { ActivityCatalog.isSameSport(a.kind, as: $0) } ?? false
            }
        }
    }

    /// Séances du plan, celles déjà faites au jour où elles l'ont vraiment été.
    private func sessionsOnRealDays() -> [PlannedSession] {
        var days = healthLinks.bySession.mapValues { PlanCalendar.string($0.activity.start) }
        for log in activeLogs { days[log.sessionId] = PlanCalendar.string(log.completedAt) }
        return (plan?.sessions ?? []).map { s in
            guard let day = days[s.id], isDone(s.id) else { return s }
            var s = s
            s.date = day
            return s
        }
    }

    /// Séances faites pour le calcul de charge.
    func loadItems() -> [LoadItem] {
        // Activités en gris (#236) : la progression ne les compte pas deux fois avec la course prévue du même jour.
        let extras = Set(healthLinks.extras.map(\.id))
        return doneItems(health: { a, plannedAs, effort in
            var item = LoadPlanner.item(activity: a, effort: effort, plannedAs: plannedAs)
            item.isExtra = extras.contains(a.id)
            return item
        }, coach: { LoadPlanner.item(session: $0, log: $1) })
            + miniMemory.history.compactMap(RestDayMini.loadItem)   // mini-séances faites (#205)
    }

    // MARK: Risque de blessure appris (#166)

    /// Temps en zones de FC des courses Santé (#172), recalculé quand la FC max change.
    @ObservationIgnored private var zoneTimes: [String: ZoneTime] = [:]
    @ObservationIgnored private var zoneMaxHR: Double?
    /// Les zones ont été relues depuis le lancement (même sans FC max connue).
    @ObservationIgnored private var zonesRead = false
    private static let injuryRiskModel = InjuryRiskModel()
    static let riskKeyPrefix = "injuryRisk:"

    /// `generation` : la lecture en cours ; une lecture plus récente l'emporte (rien n'est écrit après elle).
    private func refreshZoneTimes(now: Date, generation: Int) async {
        let reader = HealthReader()
        let zones = await reader.heartRateZones(ending: now)
        guard generation == refreshGeneration else { return }
        guard let zones else { zonesRead = true; return }  // pas de FC max connue : pas de zones
        if zones.maxHR != zoneMaxHR {
            // Nouvelle FC max : tout l'historique est recalculé avec la même valeur (#172).
            zoneTimes = [:]
            zoneMaxHR = zones.maxHR
            defaults.set(zones.maxHR, forKey: Self.maxHeartRateKey)
        }
        // Seulement les courses qui peuvent compter dans le score (20 semaines avant lundi).
        let oldest = Calendar.current.date(byAdding: .day, value: -InjuryRisk.historyDays - 7, to: now) ?? now
        for a in healthActivities where a.start >= oldest && InjuryRisk.sport(of: a) == .run && zoneTimes[a.id] == nil {
            let t = await reader.zoneTime(for: a, zones: zones)
            guard generation == refreshGeneration else { return }
            if let t { zoneTimes[a.id] = t }
        }
        zonesRead = true
    }

    /// Séances faites pour le risque de blessure : les mêmes que pour la charge, sans les mini-séances
    /// des jours de repos (#205) : trop courtes et sans impact pour ce modèle.
    func riskItems() -> [RiskItem] {
        doneItems(health: { InjuryRisk.item(activity: $0, session: $1, rpe: $2, zoneTime: self.zoneTimes[$0.id]) },
                  coach: { InjuryRisk.item(session: $0, log: $1) })
    }

    /// Marges du plan en cours ; normales pour un plan importé.
    private var margins: SafetyMargins {
        guard let s = CoachStorage.loadSettings(), s.id == plan?.planId else { return .normal }
        return s.margins
    }

    /// Niveau de risque de la semaine en cours, calculé une seule fois (sur les 3 semaines avant lundi) et
    /// gardé : le plan ne bouge pas en cours de semaine. Pas encore calculé tant que les zones de FC n'ont
    /// pas été relues (l'accès à Santé, s'il est donné, doit d'abord être lu).
    func injuryRiskLevel(now: Date = .now) -> RiskLevel {
        // Garde-fous allégés : l'estimation ne freine plus ; surcharge, douleur et fatigue ont leurs propres règles.
        guard margins.usesInjuryRisk else { return .normal }
        let monday = PlanWeeks.start(of: now)
        let key = Self.riskKeyPrefix + Day.key(monday)
        if let saved = defaults.object(forKey: key) as? Int, let level = RiskLevel(rawValue: saved) { return level }
        guard let model = Self.injuryRiskModel, zonesRead || !connectsToWatch || DemoMode.isOn else { return .normal }
        let level = InjuryRisk.level(items: riskItems(), weekStart: monday, cal: Calendar.current, score: model.score)
        defaults.set(level.rawValue, forKey: key)
        return level
    }

    // MARK: Progression apprise (#168)

    static let progressionKeyPrefix = "progression:"

    /// Facteur de charge de la semaine en cours, appris sur l'utilisateur ; calculé une fois le lundi et
    /// gardé (le plan ne bouge pas en cours de semaine). Nil : pas de modèle valide, le plan reste tel quel.
    func progressionFactor(now: Date = .now) -> Double? {
        let monday = PlanWeeks.start(of: now)
        let key = Self.progressionKeyPrefix + Day.key(monday)
        if let saved = defaults.object(forKey: key) as? Double { return saved > 0 ? saved : nil }
        // Pas avant la fin de la lecture Santé de cette session (indices et zones à jour).
        guard zonesRead || !connectsToWatch || DemoMode.isOn else { return nil }
        let cal = Calendar.current
        let raw = ProgressionModel.rawSamples(healthActivities.filter { $0.start < monday }, excluded: qualityActivityIds())
        let items = loadItems().filter { $0.date < monday }
        var factor: Double?
        if let reference = ProgressionModel.reference(raw), let start = items.map(\.date).min(),
           let sunday = cal.date(byAdding: .day, value: -1, to: monday) {
            let loads = ProgressionModel.dailyLoads(items, from: start, through: sunday, cal: cal)
            let samples = raw.map { FormSample(date: $0.date, index: $0.index / reference * 100) }
            var memory = CoachStorage.loadMemory()
            // Un calcul qui échoue (données manquantes) n'efface jamais ce qui a été appris.
            if let params = ProgressionModel.fit(loads: loads, start: start, samples: samples, reference: reference,
                                                 now: monday, cal: cal), params != memory.runProgression {
                memory.runProgression = params
                try? CoachStorage.save(memory: memory)
            }
            if let params = memory.runProgression, ProgressionModel.isReliable(params) {
                factor = ProgressionModel.weeklyFactor(params, loads: loads)
            }
        }
        defaults.set(factor ?? 0, forKey: key)
        return factor
    }

    static let midweekKeyPrefix = "progression-mid:"
    static let brakeKeyPrefix = "brake:"
    static let decidedKeyPrefix = "load-decided:"

    /// Entre deux lundis (#168) : facteur de la semaine, avec la seconde chance de pousser (à partir du mercredi,
    /// décidée une fois et gardée), et le frein si le dernier footing montre un cœur plus haut que d'habitude.
    /// Le frein, une fois déclenché, reste jusqu'au lundi suivant (pas de rattrapage juste après une alerte).
    /// Les décisions enregistrées sont relues même avant la lecture de Santé (pas d'allers-retours).
    private func betweenMondays(now: Date) -> (factor: Double?, brake: Bool, formAhead: Bool) {
        let monday = PlanWeeks.start(of: now)
        var factor = progressionFactor(now: now)
        let cal = Calendar.current
        let key = Self.midweekKeyPrefix + Day.key(monday)
        let brakeKey = Self.brakeKeyPrefix + Day.key(monday)
        var brake = defaults.bool(forKey: brakeKey)
        let saved = defaults.object(forKey: key) as? Double
        if let saved, saved > 0, !brake { factor = saved }
        guard let params = CoachStorage.loadMemory().runProgression, ProgressionModel.isReliable(params),
              zonesRead || !connectsToWatch || DemoMode.isOn else { return (factor, brake, false) }
        let items = loadItems().filter { $0.date < now }
        guard let start = items.map(\.date).min() else { return (factor, brake, false) }
        let loads = ProgressionModel.dailyLoads(items, from: start, through: now, cal: cal)
        let past = healthActivities.filter { $0.start < now }
        func scaled(_ raw: [FormSample]) -> [FormSample] {
            raw.map { FormSample(date: $0.date, index: $0.index / params.reference * 100) }
        }
        let samples = scaled(ProgressionModel.rawSamples(past, excluded: qualityActivityIds()))
        let brakeSamples = scaled(ProgressionModel.rawSamples(past, excluded: qualityActivityIds(), keepLow: true))
        if !brake, ProgressionModel.needsBrake(params, loads: loads, start: start, samples: brakeSamples, now: now, cal: cal) {
            brake = true
            defaults.set(true, forKey: brakeKey)
        }
        // Frein après une seconde chance : retour au facteur du lundi (et, dans le moteur, jamais au-dessus de 1).
        if brake { return (progressionFactor(now: now), true, false) }
        let daysIn = cal.dateComponents([.day], from: monday, to: cal.startOfDay(for: now)).day ?? 0
        if saved == nil, daysIn >= 2, let base = factor, !brake {
            let push = ProgressionModel.deservesMidweekPush(params, loads: loads, start: start, samples: samples,
                                                            since: monday, cal: cal)
            let pushed = push ? min(base + ProgressionModel.midweekBonus, ProgressionModel.factors.last ?? base) : base
            defaults.set(push ? pushed : 0, forKey: key)
            factor = pushed
        }
        // Seconde chance accordée cette semaine : cran double pour les intervalles.
        let granted = (defaults.object(forKey: key) as? Double).map { $0 > 0 } ?? false
        return (factor, brake, granted)
    }

    /// Séances d'intervalles faites (#168, lot 2) : contenu fait et retour après séance. Seules comptent les séances
    /// au contenu du plan ou des intervalles (une séance allégée par une autre règle n'est pas un niveau atteint).
    /// Une séance rendue faite par Santé (même type, même jour) sans retour compte sans ressenti (même niveau ensuite).
    func intervalHistory(sessions: [PlannedSession], now: Date) -> [IntervalResult] {
        doneResults(sessions: sessions, now: now) { s, date, log, effort in
            var r = IntervalPlanner.historyResult(s, date: date, log: log)
            if let effort { r?.rpe = effort }
            return r
        }
    }

    /// Une lecture par séance faite : retour le plus récent, sinon séance rendue faite par Santé (sans retour).
    private func doneResults<R>(sessions: [PlannedSession], now: Date,
                                _ result: (PlannedSession, Date, SessionLog?, _ effort: Int?) -> R?) -> [R] {
        let byId = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var results: [String: R] = [:]
        for l in logs.sorted(by: { $0.completedAt < $1.completedAt })
        where l.archivedAt == nil && l.kind == nil && l.completedAt < now {
            if let s = byId[l.sessionId], let r = result(s, l.completedAt, l, nil) { results[s.id] = r }
        }
        // (Faite avec une autre app et marquée « séance du jour » : pareil, si c'est bien cette séance, #236.)
        for (id, link) in healthLinks.bySession where results[id] == nil {
            guard let s = byId[id], link.kind == .auto || ReplacementPlanner.isSameSession(link.activity, as: s),
                  ReplacementPlanner.showsIntervals(link, for: s),
                  let date = s.startDate, date < now,
                  // Ressenti noté sur l'activité : lu comme un retour de séance.
                  let r = result(s, date, nil, activityChoices.efforts[link.activity.id]) else { continue }
            results[id] = r
        }
        return Array(results.values)
    }

    /// Fatigue actuelle au-dessus du plafond (modèle de progression fiable) : les intervalles ne montent pas.
    func fatigueAboveCeiling(_ known: [LoadItem]? = nil, now: Date) -> Bool {
        guard let params = CoachStorage.loadMemory().runProgression, ProgressionModel.isReliable(params) else { return false }
        let items = (known ?? loadItems()).filter { $0.date < now }
        guard let start = items.map(\.date).min() else { return false }
        let loads = ProgressionModel.dailyLoads(items, from: start, through: now, cal: Calendar.current)
        return !ProgressionModel.fatigueUnderCeiling(params, loads: loads)
    }

    /// Zones des douleurs notées dans les 14 derniers jours (« other » compris).
    private func recentPainZones(now: Date) -> [String] {
        logs.filter { $0.archivedAt == nil && $0.completedAt <= now
            && now.timeIntervalSince($0.completedAt) < IntervalPlanner.painWindowDays * 86_400 }
            .compactMap { $0.pain?.zone }
            // Gêne notée après une mini-séance (#205) : elle compte partout, pas seulement pour les mini-séances.
            + RestDayMini.painZones(miniMemory, now: now).map(\.rawValue).sorted()
    }

    /// Douleur notée sur n'importe quelle séance dans les 14 derniers jours : les intervalles ne montent pas.
    func recentPain(now: Date) -> Bool { !recentPainZones(now: now).isEmpty }

    /// Bornes de la progression : hausse hebdomadaire apprise et durées maximales des réglages.
    private func progressionLimits() -> ProgressionLimits {
        let settings = CoachStorage.loadSettings()
        return ProgressionLimits(weeklyIncrease: CoachStorage.loadMemory().weeklyIncreaseLimit,
                                 learnedIncrease: readsCoachFiles ? CoachStorage.loadProfile().maxLearnedIncrease : LoadPlanner.progressionMaxIncrease,
                                 sessionMinutes: settings.map { Double($0.sessionMinutes) },
                                 longRunMinutes: settings.map { Double($0.defaultLongRunMinutes) },
                                 margins: margins, dropped: droppedDaysOff)
    }

    /// Séances supprimées un jour « pas dispo » (#232), à leur date d'origine.
    private var droppedDaysOff: [PlannedSession] { activityChoices.daysOff.flatMap(\.dropped) }

    /// Semaine dernière trop chargée : course sans progression cette semaine, première séance dure allégée.
    /// Décidé pour la semaine en cours ; les changements des semaines passées restent.
    private func readaptLoad(now: Date? = nil) async {
        let now = now ?? clock()
        guard let before = plan else { return }
        let monday = PlanWeeks.start(of: now)
        let key = LoadPlanner.keyPrefix + Day.key(monday)
        let existing = activityChoices.byFeedback[key]
        var current = before
        var adaptation = ActivityChoices.Adaptation()
        let today = Calendar.current.startOfDay(for: now)
        do {
            if let existing {
                // Séances faites ou du jour : leur changement reste ; les suivantes sont recalculées (#182).
                let running = runningIds
                (current, adaptation) = LoadPlanner.reopened(existing, in: current, isDone: isDone, today: today,
                                                             isRunning: { running.contains($0) })
            }
            let declined = Set(activityChoices.feedbackDeclined.compactMap { pair -> String? in
                let parts = pair.split(separator: "|", maxSplits: 1)
                return parts.count == 2 ? String(parts[1]) : nil
            })
            let signals = betweenMondays(now: now)
            // Semaine déjà décidée une fois (même sans changement) : plus rien ne change le jour même.
            let decidedKey = Self.decidedKeyPrefix + Day.key(monday)
            let decided = existing != nil || defaults.bool(forKey: decidedKey)
            defaults.set(true, forKey: decidedKey)
            // Récupération du matin (#186) : nettement en baisse → frein ; en baisse → pas de hausse ;
            // frais → cran double possible pour les intervalles.
            let sportLightened = current.sessions.contains { s in
                (s.dayStart.map { PlanWeeks.start(of: $0) == monday } ?? false)
                    && (s.isCoachCopy || ReplacementPlanner.isSportLightNote(s.coachNote ?? "")
                        || ReplacementPlanner.isLongRunReplacedNote(s.coachNote ?? ""))
            }
            let d = LoadPlanner.decide(items: loadItems(), sessions: current.sessions, isDone: isDone,
                                       declined: declined, risk: injuryRiskLevel(now: now),
                                       // Récupération en baisse : pas de hausse de volume non plus (#186).
                                       progression: signals.factor,
                                       limits: progressionLimits(),
                                       firstDay: decided ? Calendar.current.date(byAdding: .day, value: 1, to: today) : today,
                                       brake: signals.brake || currentRecovery(now: now) == .veryLow,
                                       brakeNote: signals.brake ? LoadPlanner.heartBrakeNote : LoadPlanner.recoveryBrakeNote,
                                       intervals: intervalHistory(sessions: current.sessions, now: now),
                                       intervalSignals: IntervalSignals(
                                           formAhead: signals.formAhead || currentRecovery(now: now).allowsPush,
                                           stalls: RaceForecast.isStalling(CoachStorage.loadMemory().runTests, now: now),
                                           noIncrease: recentPain(now: now) || fatigueAboveCeiling(now: now)
                                               || currentRecovery(now: now).blocksIncrease,
                                           // Escalier de chaque séance retrouvé par son nom : montées plus longues (#243).
                                           staircases: CoachStorage.loadProfile().staircases),
                                       circuits: doneResults(sessions: current.sessions, now: now) {
                                           var r = CircuitPlanner.result($0, date: $1, log: $2)
                                           if let effort = $3 { r?.rpe = effort }
                                           return r
                                       },
                                       // Autre sport dur cette semaine : hausse permise, mais sous le plafond de fatigue (#230).
                                       noVolumeIncrease: currentRecovery(now: now).blocksIncrease
                                           || (sportLightened && fatigueAboveCeiling(now: now)),
                                       now: now)
            // Séance test de course toutes les 4 semaines, puis allures recalées sur les intervalles (#168, lot 3).
            let changes = runTestChanges(d.changed, in: current.sessions, declined: declined, risk: d.risk,
                                         brake: signals.brake,
                                         firstDay: decided ? Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today : today,
                                         now: now)
            (current.sessions, adaptation) = LoadPlanner.applying(changes, to: current.sessions, kept: adaptation,
                                                                  mayChange: Self.coachMayChange)
        }
        var choices = activityChoices
        // Semaines de plus de 8 semaines : plus rien à annuler.
        let oldest = LoadPlanner.keyPrefix + Day.key(Calendar.current.date(byAdding: .day, value: -56, to: monday) ?? monday)
        for k in choices.byFeedback.keys where k.hasPrefix(LoadPlanner.keyPrefix) && k < oldest {
            choices.byFeedback[k] = nil
        }
        choices.byFeedback[key] = adaptation.isEmpty ? nil : adaptation
        guard choices != activityChoices || current != before else { return }
        activityChoices = choices
        persistActivityFile()
        if current != before { await saveEdits(current) }
    }

    // MARK: Séances test (#168, lot 3)

    static let runTestShownPrefix = "runTestShown:"

    /// Date du dernier test de course fait (résultat lu, ou séance test faite dont le temps manque encore).
    private func lastRunTest(sessions: [PlannedSession]) -> Date? {
        let results = CoachStorage.loadMemory().runTests.compactMap { PlanDate.date($0.date) }
        // Le test de niveau de la semaine 1 (#43) compte aussi : jamais deux efforts à fond en moins de 4 semaines.
        let done = sessions.filter { $0.isAnyTest && isDone($0.id) }.compactMap(\.dayStart)
        return (results + done).max()
    }

    /// Allures du test de référence (le meilleur des 2 derniers), s'il est encore valable (moins de 84 jours, pas de
    /// pause de course de plus de 42 jours depuis).
    func runPaces(now: Date = .now) -> RunPaces? {
        let runDays = loadItems().filter { $0.isRun && !$0.isStairs }.map(\.date)
        return RunTest.currentReference(CoachStorage.loadMemory().runTests, runDays: runDays, now: now)
            .map { RunTest.paces(seconds: $0.seconds) }
    }

    /// Changements de la semaine avec la séance test (si elle est due) et les allures des intervalles.
    private func runTestChanges(_ changed: [String: PlannedSession], in sessions: [PlannedSession], declined: Set<String>,
                                risk: RiskLevel, brake: Bool, firstDay: Date, now: Date) -> [String: PlannedSession] {
        var changes = changed
        let monday = PlanWeeks.start(of: now)
        guard let sunday = Calendar.current.date(byAdding: .day, value: 7, to: monday) else { return changes }
        let week = DateInterval(start: monday, end: sunday)
        let after = sessions.map { changes[$0.id] ?? $0 }
        let goals = (plan?.goals ?? []).compactMap { PlanDate.date($0.date) } + (plan?.races ?? []).compactMap(\.day)
        // Un effort à fond n'a pas sa place après une douleur récente ou avec une fatigue au plafond.
        let lastTest = lastRunTest(sessions: after)
        let items = loadItems()
        let overdue = RunTest.isOverdue(lastTest: lastTest, planStart: sessions.compactMap(\.dayStart).min(), on: now)
        let blocked = brake || currentRecovery(now: now) == .veryLow || raceWeek(monday)
            || RunTest.isComingBack(runDays: items.filter { $0.isRun && !$0.isStairs }.map(\.date), now: now)
            || (LoadPlanner.ratio(items, weekStart: monday) ?? 0) > LoadPlanner.lightenRatio
            || !overdue && (risk == .high || lighterWeek(for: .run, now: now))
            || recentPain(now: now) || fatigueAboveCeiling(now: now)
        if let test = RunTest.pick(sessions: after, week: week, firstDay: firstDay, isDone: isDone, declined: declined,
                                   lastTest: lastTest, goals: goals, blocked: blocked,
                                   sessionMinutes: progressionLimits().sessionMinutes,
                                   longestRun: { LoadPlanner.longestRecentRun(items, now: now, day: $0) }, margins: margins,
                                   overdue: overdue) {
            changes[test.id] = test
        }
        let paces = runPaces(now: now)
        // Cardio du martial cross (#223) : le test 3 km garde la priorité pour la vitesse ; sinon le niveau appris
        // sur le ressenti (puissance du rameur dans tous les cas).
        // Un seul réglage à la fois : la vitesse ne monte pas la semaine où le circuit monte déjà d'un cran (#188).
        let holds = MartialCardio.holdsRise(sessions.map { changes[$0.id] ?? $0 }, week: week, firstDay: firstDay, isDone: isDone)
        let cardio = martialCardioLevel(sessions: sessions, monday: monday, now: now, noIncrease: holds)
        guard paces != nil || cardio != nil else { return changes }
        for s in sessions.map({ changes[$0.id] ?? $0 }) {
            guard let day = s.dayStart, day >= firstDay, day >= week.start, day < week.end, !isDone(s.id),
                  !declined.contains(s.id), s.coachNote == nil || IntervalPlanner.notes.contains(s.coachNote ?? "")
                    || CircuitPlanner.notes.contains(s.coachNote ?? "") else { continue }
            if let paces, let paced = RunTest.withPace(s, paces: paces) {
                changes[s.id] = paced
                continue
            }
            if let out = MartialCardio.apply(s, paces: paces, level: cardio) { changes[s.id] = out }
        }
        return changes
    }

    /// Niveau du cardio du martial cross (#223) : recalé d'un cran au plus par semaine (n'importe quel jour, à la mise
    /// à jour du plan), sur l'effort ressenti des 2 derniers martial cross seuls faits, puis gardé dans la mémoire du
    /// coach (lue et écrite d'un coup, sans attente entre les deux). nil : valeurs de départ.
    private func martialCardioLevel(sessions: [PlannedSession], monday: Date, now: Date, noIncrease: Bool) -> MartialCardioLevel? {
        var memory = CoachStorage.loadMemory()
        let done = sessions.filter { $0.isMartial && SessionBuilder.hasCardioTargets($0) && isDone($0.id) }
            .compactMap { s -> MartialCardio.Done? in
                guard let effort = doneEffort(for: s.id),
                      let date = log(for: s.id)?.completedAt ?? doneActivity(for: s.id)?.start ?? s.startDate else { return nil }
                return MartialCardio.Done(date: date, effort: effort, pain: log(for: s.id)?.pain != nil)
            }
        let fatigue = noIncrease || recentPain(now: now) || fatigueAboveCeiling(now: now) || currentRecovery(now: now).blocksIncrease
        if let next = MartialCardio.next(memory.martialCardio, done: done, monday: Day.key(monday), now: now,
                                         fatigue: fatigue) {
            memory.martialCardio = next
            try? CoachStorage.save(memory: memory)
        }
        return memory.martialCardio.map { level in
            var l = level
            l.speedKmh = min(MartialCardio.speedRange.upperBound, max(MartialCardio.speedRange.lowerBound, l.speedKmh))
            l.watts = min(MartialCardio.wattsRange.upperBound, max(MartialCardio.wattsRange.lowerBound, l.watts))
            return l
        }
    }

    /// Test dont le résultat vient d'être lu : l'écran du résultat s'ouvre seul (une fois).
    var newRunTestResult: RunTestResult?
    /// Tests de course faits (copie observée de la mémoire du coach) : la carte du jour suit sans relire le disque.
    private(set) var runTestResults: [RunTestResult] = CoachStorage.loadMemory().runTests { didSet { forgetProgress() } }

    /// Temps des séances test faites, lus dans Santé : les 3 km les plus rapides de la course reliée.
    private func refreshRunTests(generation: Int) async {
        guard let sessions = plan?.sessions else { return }
        let known = Set(CoachStorage.loadMemory().runTests.map(\.sessionId))
        // Lectures Santé d'abord ; la mémoire est relue juste avant d'écrire (une saisie à la main pendant
        // l'attente n'est pas écrasée).
        var read: [RunTestResult] = []
        for s in sessions where s.isRunTest && !known.contains(s.id) {
            guard let activity = doneActivity(for: s.id), (activity.distanceKm ?? 0) * 1000 >= RunTest.meters else { continue }
            let samples = await HealthReader().workoutDistanceSamples(activityId: activity.id)
            guard generation == refreshGeneration else { return }
            guard let seconds = RunTest.fastestWindow(RunTest.points(samples)),
                  RunTest.plausibleSeconds.contains(seconds) else { continue }
            read.append(RunTestResult(date: Day.key(activity.start), seconds: seconds.rounded(), sessionId: s.id))
        }
        guard !read.isEmpty else { return }
        var memory = CoachStorage.loadMemory()
        var added: RunTestResult?
        for result in read where !memory.runTests.contains(where: { $0.sessionId == result.sessionId }) {
            recordRunTest(result, in: &memory)
            added = memory.runTests.first { $0.sessionId == result.sessionId }
        }
        guard let added else { return }
        try? CoachStorage.save(memory: memory)
        runTestResults = memory.runTests
        showRunTestResult(added)
    }

    /// Temps saisi à la main (Santé sans distance, autre montre) : même suite qu'un temps lu.
    @discardableResult
    func saveRunTest(seconds: Double, sessionId: String, now: Date = .now) async -> RunTestResult? {
        guard RunTest.plausibleSeconds.contains(seconds) else { return nil }
        var memory = CoachStorage.loadMemory()
        // Correction : même jour que le temps lu ; sinon le jour de la course reliée, ou de la séance.
        let session = plan?.sessions.first { $0.id == sessionId }
        let date = memory.runTests.first { $0.sessionId == sessionId }?.date
            ?? Day.key(doneActivity(for: sessionId)?.start ?? session?.startDate ?? now)
        // Temps tapé (ou corrigé) par l'utilisateur : il compte tel quel.
        let result = RunTestResult(date: date, seconds: seconds.rounded(), sessionId: sessionId, confirmed: true)
        memory.runTests.removeAll { $0.sessionId == sessionId }
        recordRunTest(result, in: &memory)
        try? CoachStorage.save(memory: memory)
        runTestResults = memory.runTests
        defaults.set(true, forKey: Self.runTestShownPrefix + sessionId)
        await enqueueAdaptation { await self.readaptLoad(now: now) }
        return result
    }

    private func recordRunTest(_ result: RunTestResult, in memory: inout CoachMemory) {
        var result = result
        // Nettement plus rapide que d'habitude (GPS, faute de saisie) : à confirmer sur l'écran du résultat.
        if result.confirmed == nil, RunTest.needsConfirmation(result.seconds, before: memory.runTests) {
            result.confirmed = false
        }
        memory.runTests.append(result)
        memory.runTests.sort { $0.date < $1.date }
        if let reference = RunTest.reference(memory.runTests) {
            let paces = RunTest.paces(seconds: reference.seconds)
            memory.runThresholdPaceSecPerKm = paces.threshold
            memory.runVMAKmh = paces.vmaKmh
        }
    }

    private func showRunTestResult(_ result: RunTestResult) {
        let key = Self.runTestShownPrefix + result.sessionId
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        newRunTestResult = result
    }

    /// « Garder ce temps » : un temps nettement plus rapide que d'habitude compte désormais.
    @discardableResult
    func confirmRunTest(_ sessionId: String, now: Date = .now) async -> RunTestResult? {
        var memory = CoachStorage.loadMemory()
        guard let i = memory.runTests.firstIndex(where: { $0.sessionId == sessionId }) else { return nil }
        memory.runTests[i].confirmed = true
        if let reference = RunTest.reference(memory.runTests) {
            let paces = RunTest.paces(seconds: reference.seconds)
            memory.runThresholdPaceSecPerKm = paces.threshold
            memory.runVMAKmh = paces.vmaKmh
        }
        try? CoachStorage.save(memory: memory)
        runTestResults = memory.runTests
        await enqueueAdaptation { await self.readaptLoad(now: now) }
        return memory.runTests[i]
    }

    /// Résultat d'une séance test faite, s'il est connu.
    func runTestResult(for sessionId: String) -> RunTestResult? {
        runTestResults.first { $0.sessionId == sessionId }
    }

    /// Point de forme avant l'épreuve (#168, C) : temps estimé le jour J, endurance, vitesse qui stagne.
    /// Seulement si les réglages sont ceux du plan affiché (pas un plan importé).
    func raceForecast(settings: PlanSettings? = CoachStorage.loadSettings(), now: Date = .now) -> RaceForecast? {
        guard let settings, plan?.planId == settings.id, let day = settings.objective.eventDate else { return nil }
        let runs = loadItems().filter { $0.isRun && !$0.isStairs && $0.date <= now }
        return RaceForecast.make(goal: settings.eventGoal, raceDay: day, tests: runTestResults,
                                 reference: RunTest.currentReference(runTestResults, runDays: runs.map(\.date), now: now),
                                 longestRun: LoadPlanner.longestRecentRun(runs, now: now, days: Double(RaceForecast.stallDays)), longRunGoal: settings.defaultLongRunMinutes,
                                 weeklyMinutes: RaceForecast.habitualMinutes(runs, now: now),
                                 now: now)
    }

    /// Tous les tests de course faits, dans l'ordre.
    func runTests() -> [RunTestResult] { runTestResults }

    // MARK: Progrès (#220)

    private var progressURL: URL { directory.appending(path: "progress.json") }
    @ObservationIgnored private var keptProgressCache: Achievements.Kept?
    /// Résumés déjà calculés, par jour et par limite ; vidés dès que le plan, un journal ou Santé change.
    @ObservationIgnored private var progressCache: [String: ProgressSummary] = [:]
    @ObservationIgnored private var monthCache: [String: MonthOverview] = [:]
    @ObservationIgnored private var historyCache: [String: PlanHistory] = [:]

    /// Badges gagnés et compteurs des plans d'avant (`badges.json`) ; nil : pas encore lu (PlanStoreBadges.swift).
    var badgeBook: BadgeBook?
    /// Réglages lus pour les badges, relus quand quelque chose change.
    @ObservationIgnored var badgeSettingsCache: (stamp: Int, settings: PlanSettings?)?
    @ObservationIgnored var badgeCache: (key: String, board: BadgeBoard)?
    /// Change dès que quelque chose de fait change : les badges se recomptent.
    private(set) var progressStamp = 0

    private func forgetProgress() {
        progressStamp += 1
        badgeCache = nil
        progressCache = [:]
        monthCache = [:]
        historyCache = [:]
    }

    /// Un mois du calendrier (#195), gardé tant que rien ne change.
    func month(_ date: Date, now: Date = .now) -> MonthOverview {
        _ = (plan?.version, logs.count, healthActivities.count, activityChoices.mainFor.count)
        let key = Day.key(now) + "|" + String(Day.key(date).prefix(7))
        if let ready = monthCache[key] { return ready }
        let empty = TrainingPlan(schemaVersion: 1, planId: "", version: 0, title: "", notes: nil, goals: nil, sessions: [])
        let month = MonthOverview.make(plan: plan ?? empty, month: date, links: healthLinks, logs: logs,
                                       isDone: isDone, now: now)
        monthCache[key] = month
        return month
    }

    /// Tout ce qui a été fait depuis le début du plan (#195).
    func history(now: Date = .now) -> PlanHistory {
        _ = (plan?.version, logs.count, healthActivities.count, activityChoices.mainFor.count)
        let key = Day.key(now)
        if let ready = historyCache[key] { return ready }
        let empty = TrainingPlan(schemaVersion: 1, planId: "", version: 0, title: "", notes: nil, goals: nil, sessions: [])
        let history = PlanHistory.make(plan: plan ?? empty, logs: logs, links: healthLinks, since: lastReset, now: now)
        historyCache[key] = history
        return history
    }

    /// Mois que le calendrier peut montrer : de la première séance (prévue ou faite) à la dernière prévue.
    func calendarRange(now: Date = .now) -> ClosedRange<Date> {
        let cal = PlanWeeks.calendar()
        let planned = (plan?.sessions ?? []).compactMap(\.startDate)
        let all = planned + logs.map(\.completedAt) + healthLinks.extras.map(\.start) + [now]
        func month(_ date: Date) -> Date { cal.dateInterval(of: .month, for: date)?.start ?? date }
        return month(all.min() ?? now)...month((planned + [now]).max() ?? now)
    }

    /// Semaines des anciens plans ; nil si le fichier existe mais ne se lit pas (iPhone pas encore déverrouillé) :
    /// on ne l'écrase alors pas. Fichier abîmé : mis de côté, et on repart.
    func keptProgress() -> Achievements.Kept? {
        if let keptProgressCache { return keptProgressCache }
        var kept = Achievements.Kept()
        if !DemoMode.isOn, FileManager.default.fileExists(atPath: progressURL.path) {
            guard let data = try? Data(contentsOf: progressURL) else { return nil }
            if let decoded = try? Coding.decoder.decode(Achievements.Kept.self, from: data) {
                kept = decoded
            } else {
                let aside = directory.appending(path: "progress-illisible.json")
                try? FileManager.default.removeItem(at: aside)
                try? FileManager.default.moveItem(at: progressURL, to: aside)
            }
        }
        keptProgressCache = kept
        return kept
    }

    /// Plan remplacé, mis à jour ou supprimé : les semaines des séances qui disparaissent sont rangées, la série
    /// continue. `stillIn` : séances gardées par la nouvelle version, à ne pas compter deux fois.
    private func keepProgress(now: Date, stillIn ids: Set<String> = []) {
        guard let plan, !DemoMode.isOn else { return }
        keepBadges(now: now, stillIn: ids)
        guard var kept = keptProgress() else { return }
        let today = Day.key(now)
        // Pas les séances à venir : elles ne seront jamais à faire. Celles déjà manquées comptent.
        let leaving = plan.sessions.filter { !ids.contains($0.id) && ($0.date < today || isDone($0.id)) }
        kept.since = progressSince(kept)
        kept.add(progressWeeks(of: leaving, until: .distantFuture))
        // Des séances de cette semaine disparaissent sans être faites : elle ne sera pas « parfaite » pour autant.
        // Même plan, séances à venir refaites : rien à dire.
        let monday = PlanWeeks.start(of: now)
        let dropped = plan.sessions.contains { s in
            !ids.contains(s.id) && !s.isGenerated && !isDone(s.id) && (ids.isEmpty || s.date < today)
                && s.startDate.map { PlanWeeks.start(of: $0) == monday } == true
        }
        if dropped { kept.add([.init(start: Day.key(monday), planned: 0, done: 0, cut: true)]) }
        save(progress: kept)
    }

    private func save(progress kept: Achievements.Kept) {
        guard let data = try? Coding.encoder.encode(kept),
              (try? data.write(to: progressURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
        else { return }
        keptProgressCache = kept
        forgetProgress()
    }

    /// Repos conseillé ce matin : la séance de ce jour, pas faite, ne sera pas comptée comme manquée.
    func rememberRestDay(_ day: Date) {
        guard !DemoMode.isOn, var kept = keptProgress() else { return }
        guard kept.restDays?.contains(Day.key(day)) != true else { return }
        kept.restDays = (kept.restDays ?? []).union([Day.key(day)])
        save(progress: kept)
    }

    /// Jour où l'on commence à compter : première séance notée dans Coach, ou arrivée du premier plan.
    /// Pas le début écrit dans un plan importé : il peut être bien avant l'app.
    /// Premier jour de ce plan (« AAAA-MM-JJ »).
    var planStart: String? { plan?.sessions.map(\.date).min() }

    func progressSince(_ kept: Achievements.Kept) -> String? {
        let firstLog = logs.map(\.completedAt).min().map { Day.key($0) }
        let firstPlan = lastReset.map { Day.key($0) } ?? plan?.sessions.map(\.date).min()
        return [kept.since, firstLog, firstPlan].compactMap { $0 }.min()
    }

    /// Jour où une séance du plan a été faite ; nil si elle ne l'est pas.
    func doneDate(_ session: PlannedSession) -> Date? {
        log(for: session.id)?.completedAt ?? healthLinks.bySession[session.id]?.activity.start
    }

    /// Autres sports faits depuis le début du plan (marche et yoga exceptés). Jamais une séance de Coach
    /// enregistrée par la montre, ni une activité qui recouvre une séance faite un autre jour que prévu.
    private func progressExtras() -> [HealthActivity] {
        let done = logs.filter { $0.archivedAt == nil && $0.kind == nil }.map(\.completedAt)
        return healthLinks.extras.filter { a in
            LoadPlanner.countsForLoad(a) && !done.contains { HealthLinks.isSameSession(a, completedAt: $0) }
        }
    }

    /// Semaines de ces séances du plan actuel, avec ce qui était fait avant `end`.
    /// `raceDays` : une course officielle n'est pas un sport « en plus ».
    func progressWeeks(of planSessions: [PlannedSession], until end: Date, raceDays: Set<String> = []) -> [Achievements.Week] {
        let extras = progressExtras().filter { $0.start < end && !raceDays.contains(Day.key($0.start)) }
        // Plan créé ou remis en cours de semaine : les séances d'avant, et celle du jour même, ne sont pas « manquées ».
        let resetDay = lastReset.map { Day.key($0) } ?? ""
        let restDays = keptProgress()?.restDays ?? []
        let all = planSessions.filter {
            $0.startDate != nil && (isDone($0.id) || ($0.date > resetDay && !restDays.contains($0.date)))
        }
        // Une séance ajoutée par l'utilisateur n'est jamais « à faire » : faite, elle vaut un autre sport.
        let sessions = all.filter { !$0.isGenerated }
        let added = all.filter(\.isGenerated).compactMap(doneDate).filter { $0 < end }
        let byWeek = Dictionary(grouping: sessions) {
            PlanWeeks.start(of: $0.startDate ?? .distantPast)
        }
        let excused = excusedWeeks(until: end)
        return byWeek.map { start, sessions in
            let next = PlanWeeks.calendar().date(byAdding: .weekOfYear, value: 1, to: start) ?? start
            return Achievements.Week(start: Day.key(start), planned: sessions.count,
                                     done: sessions.filter { s in doneDate(s).map { $0 < end } ?? false }.count,
                                     extra: (extras.map(\.start) + added).contains { $0 >= start && $0 < next },
                                     excused: excused.contains(Day.key(start)))
        }
    }

    /// Semaines (lundis) avec une douleur ou de la fatigue.
    func excusedWeeks(until end: Date = .distantFuture, onlyNoted: Bool = false, onlyPain: Bool = false) -> Set<String> {
        Achievements.excusedWeeks(notedLogs.filter { $0.completedAt < end }.map {
            .init(date: $0.completedAt, painZone: $0.pain?.zone, marked: $0.pain?.marked == true,
                  fatigued: $0.fatigued == true && !onlyPain)
        }, onlyNoted: onlyNoted)
    }

    /// Retours de séance, et gênes notées après une mini-séance.
    private var notedLogs: [SessionLog] { logs + miniMemory.history.compactMap { RestDayMini.painEntry($0)?.log } }

    /// Progrès avec ce qui était fait avant `end`.
    /// `inPlan` : ce plan seulement (records de l'onglet Progrès) ; sinon depuis le début.
    func progress(now: Date = .now, until end: Date = .distantFuture, inPlan: Bool = false) -> ProgressSummary {
        // Lus même quand le résumé est déjà prêt : l'écran se met à jour dès que l'un d'eux change.
        _ = (plan?.version, logs.count, healthActivities.count, activityChoices.mainFor.count)
        let key = "\(Day.key(now))|\(end.timeIntervalSince1970)|\(inPlan)"
        if let ready = progressCache[key] { return ready }
        let kept = keptProgress() ?? Achievements.Kept()
        var out = ProgressSummary()
        out.weeks = Achievements.merged(inPlan ? [] : kept.weeks, progressWeeks(of: plan?.sessions ?? [], until: end))
        let start = inPlan ? planStart : nil
        out.streak = BadgeEngine.streak(activityFacts(now: now, until: end, since: start ?? progressSince(kept)))
        out.longestRun = Achievements.longestRun(healthActivities.filter { $0.start < end && Day.key($0.start) >= start ?? "" })
        progressCache[key] = out
        return out
    }

    /// Ce qui mérite d'être dit sur la séance du jour. Rien si une douleur ou de la fatigue a été signalée,
    /// ni un jour où le coach conseillait le repos.
    struct ProgressNews: Equatable {
        var badges: [Badge] = []
        var longestRun: Achievements.LongestRun?
    }

    /// Douleur, fatigue ou nuit nettement en baisse aujourd'hui : rien ne se fête.
    /// `onlyPain` : une course officielle se fête même fatigué ou après une mauvaise nuit.
    func isQuietDay(now: Date = .now, onlyPain: Bool = false) -> Bool {
        (!onlyPain && currentRecovery(now: now) == .veryLow) || notedLogs.contains {
            Calendar.current.isDate($0.completedAt, inSameDayAs: now) && ($0.pain != nil || ($0.fatigued == true && !onlyPain))
        }
    }

    /// Douleur ou fatigue, aujourd'hui ou cette semaine : aucun badge de sport n'est mis en avant.
    func badgesStayCalm(now: Date = .now) -> Bool {
        isQuietDay(now: now) || excusedWeeks().contains(Day.key(PlanWeeks.start(of: now)))
    }

    func progressNews(for session: PlannedSession, now: Date = .now) -> ProgressNews? {
        guard let done = doneDate(session), Calendar.current.isDate(done, inSameDayAs: now), !isQuietDay(now: now) else { return nil }
        var news = ProgressNews()
        let board = badges(now: now), today = Day.key(now)
        news.badges = board.recent.filter { board.day($0) == today }
        // Seulement la course prévue par le coach, et à peu près comme prévu.
        if let run = progress(now: now).longestRun, let gain = run.gainKm, gain >= Achievements.minGainKm,
           let activity = doneActivity(for: session.id), activity.id == run.activityId, session.type == .run,
           Achievements.respectsPlan(minutes: activity.minutes, planned: session.plannedMinutes) {
            news.longestRun = run
        }
        return news.badges.isEmpty && news.longestRun == nil ? nil : news
    }

    // MARK: Coach adaptatif, lot B1 (#44)

    /// Une adaptation à la fois : chaque demande attend la précédente (pas de séances en double).
    @ObservationIgnored private var adaptationChain: Task<Void, Never>?
    /// Mise à jour automatique du plan en cours de calcul (observée : la restauration attend la fin, #238).
    private var planUpdateRunning = false
    /// Adaptations en attente ou en cours (#238 : pas de restauration pendant ce temps ; observées).
    private var adaptationsPending = 0
    /// Calcul impossible (réglages devenus invalides) : un seul essai par lancement, « Nouveau » reste affiché.
    @ObservationIgnored private var planUpdateFailed = false
    /// Point de départ relu dans Santé pour un ancien plan (#46), par plan.
    @ObservationIgnored private var startCache: [String: StartingPoint] = [:]

    private func enqueueAdaptation(_ work: @escaping @MainActor () async -> Void) async {
        adaptationsPending += 1
        defer { adaptationsPending -= 1 }
        let previous = adaptationChain
        let task = Task { @MainActor in
            await previous?.value
            await work()
        }
        adaptationChain = task
        await task.value
    }

    /// Ce que le coach fera si `activity` devient la séance du jour (phrase au-dessus du bouton).
    func replacementSentence(for activity: HealthActivity, replacing session: PlannedSession) -> String {
        // Déjà faite (#236) : une séance principale de plus, sans rien changer au plan.
        if isDone(session.id) { return "Déjà faite : celle-ci compte aussi." }
        let d = ReplacementPlanner.decide(activity: activity, effort: activityChoices.efforts[activity.id],
                                          replaced: session, sessions: plan?.sessions ?? [], isDone: isDone,
                                          trainingDays: TrainingDays.current, calmDays: coachSettings?.calmDays ?? [],
                                          daysOff: activityChoices.daysOff.map(\.dayOff), races: plan?.races ?? [])
        return ReplacementPlanner.sentence(d, replaced: session, sessions: plan?.sessions ?? [])
    }

    /// Séance refaite par le coach et déjà faite (elle reste, même si on annule).
    func doneCoachCopy(for activity: HealthActivity) -> PlannedSession? {
        guard let a = activityChoices.adaptations[activity.id] else { return nil }
        return plan?.sessions.first { a.created.contains($0.id) && isDone($0.id) }
    }

    /// Recalcule ce que le coach change pour cette activité (après « Séance principale du jour »,
    /// un nouveau ressenti ou une annulation), en une seule écriture du plan.
    private func readapt(_ activity: HealthActivity) async {
        guard let before = plan else { return }
        let existing = activityChoices.adaptations[activity.id]
        let keptCopy = existing.flatMap { e in e.created.first(where: isDone) }
        var current = existing.map { ReplacementPlanner.undo($0, in: before, isDone: isDone) } ?? before
        var adaptation = ActivityChoices.Adaptation()

        // Seule la première séance principale change le plan : les suivantes (#236) comptent dans la charge,
        // mais la séance prévue n'est pas remplacée deux fois.
        if let sessionId = activityChoices.mainFor[activity.id], !activityChoices.frozen.contains(activity.id),
           healthLinks.bySession[sessionId]?.activity.id == activity.id,
           let replaced = current.sessions.first(where: { $0.id == sessionId }) {
            var d = ReplacementPlanner.decide(activity: activity, effort: activityChoices.efforts[activity.id],
                                              replaced: replaced, sessions: current.sessions, isDone: isDone,
                                              trainingDays: TrainingDays.current, calmDays: coachSettings?.calmDays ?? [],
                                              daysOff: activityChoices.daysOff.map(\.dayOff), races: plan?.races ?? [])
            if keptCopy != nil {
                // Déjà refaite : son jour ne change plus, seuls les allègements suivent le ressenti.
                d = ReplacementDecision(sessionId: d.sessionId, fate: .countedDone, lightened: d.lightened,
                                        sportIsHard: d.sportIsHard)
            }
            let base = current
            (current, adaptation) = ReplacementPlanner.apply(d, to: current, replaced: replaced, activity: activity)
            // La séance remplacée suit le choix de l'utilisateur ; les autres séances générées ne bougent pas (#235).
            current = Self.keepingGenerated(current, from: base, except: replaced.id)
            for id in adaptation.originals.filter({ $0.isGenerated && $0.id != replaced.id }).map(\.id) {
                adaptation.originals.removeAll { $0.id == id }
                adaptation.lightNotes[id] = nil
            }
        }
        if let keptCopy {
            adaptation.created.append(keptCopy)
            adaptation.redoneOn = existing?.redoneOn
        }
        let stored: ActivityChoices.Adaptation? = adaptation.isEmpty ? nil : adaptation
        if stored != existing || current != before {
            activityChoices.adaptations[activity.id] = stored
            if let existing { activityChoices.uncover(existing) }
            persistActivityFile()
            if current != before { await saveEdits(current) }
        }
        // Une séance remise comme avant peut de nouveau être allégée par un sport en plus (#115).
        await readaptExtras()
    }

    /// Une séance du jour passée après une autre (course lancée depuis Coach reliée ensuite, #236) ne change plus le
    /// plan : ce qu'elle avait changé revient comme avant. Une séance déjà refaite reste.
    private func undoOutrankedMains() async {
        for a in healthLinks.secondary {
            guard let adaptation = activityChoices.adaptations[a.id], !adaptation.created.contains(where: isDone) else { continue }
            await readapt(a)
        }
    }

    /// Les séances faites ont peut-être changé : fichier et montre à jour.
    private func persistActivityChoices() {
        persistActivityFile()
        pushToWatch()
    }

    private struct ActivityFile: Codable {
        var choices: ActivityChoices
        var activities: [HealthActivity]
    }

    /// Faux si le fichier n'a pas pu être écrit.
    @discardableResult
    private func persistActivityFile() -> Bool {
        if DemoMode.isOn { return true }
        let file = ActivityFile(choices: activityChoices, activities: healthActivities)
        do {
            try Coding.encoder.encode(file)
                .write(to: activitiesURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }

    /// Captures : séances Santé fictives, datées par rapport à aujourd'hui.
    private static func demoActivities(now: Date = .now) -> [HealthActivity] {
        let cal = Calendar.current
        return DemoMode.activitySpecs.enumerated().compactMap { i, spec in
            let p = spec.split(separator: ":").map(String.init)
            guard p.count >= 3, let offset = Int(p[0]), let minutes = Double(p[2]),
                  let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)),
                  let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: day) else { return nil }
            // Aujourd'hui : déjà terminée au moment de la capture, quelle que soit l'heure.
            let start = offset == 0 ? max(cal.startOfDay(for: now), now.addingTimeInterval(-(minutes + 10) * 60)) : noon
            return HealthActivity(id: "demo-activity-\(i)", start: start, end: start.addingTimeInterval(minutes * 60),
                                  kind: p[1], durationSec: minutes * 60,
                                  distanceKm: p.first { $0.hasPrefix("km") }.flatMap { Double($0.dropFirst(2)) },
                                  avgHR: p.count > 3 ? Double(p[3]) : nil,
                                  sourceName: "Exercice", sourceBundleId: "demo.exercice")
        }
    }

    func saveFeedback(for session: PlannedSession, rpe: Int?, note: String, pain: SessionPain? = nil,
                      doneFraction: Double? = nil, fatigued: Bool = false, completedAt: Date? = nil) async {
        // « Je l'ai faite » (#152) : la course n'est plus en cours, même remise « non faite » ensuite.
        if RunInProgress.shared.sessionId() == session.id { RunInProgress.shared.end() }
        var log: SessionLog
        if let existing = self.log(for: session.id) {
            log = existing
        } else {
            // Séance passée marquée « faite » : on la date du jour prévu, pas d'aujourd'hui.
            // Ressenti d'une séance enregistrée par la montre (#154) : l'heure réelle de l'entraînement.
            let when = completedAt ?? min(session.startDate ?? .now, .now)
            log = SessionLog(id: UUID(), sessionId: session.id, completedAt: when, rpe: nil,
                             note: nil, sets: nil, title: session.title, kind: nil)
            // Heure devinée : l'activité enregistrée ce jour-là sera reconnue sans elle (#236).
            if completedAt == nil { log.declared = true }
        }
        log.rpe = rpe
        log.note = note
        log.pain = pain
        log.doneFraction = doneFraction
        log.fatigued = fatigued ? true : nil
        upsert(log)
        // Le coach adapte les jours suivants (#44, B2).
        let logId = log.id
        await enqueueAdaptation { await self.readaptFeedback(logId) }
    }

    // MARK: Retour après séance, lot B2 (#44)

    /// Retour mis de côté (« C'était quoi ? », #221) : la douleur et la fatigue restent, pas le ressenti ni la part faite.
    private static func withoutReplacedEffort(_ log: SessionLog) -> SessionLog {
        guard log.kind == SessionLog.replacedKind else { return log }
        var log = log
        log.rpe = nil
        log.doneFraction = nil
        return log
    }

    /// Séances faites avec un retour, dans l'ordre (sans `exceptLog`).
    private func feedbackHistory(excluding exceptLog: UUID, before date: Date) -> [FeedbackEntry] {
        let sessions = Dictionary((plan?.sessions ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let past = logs.filter { $0.id != exceptLog && $0.archivedAt == nil && $0.completedAt <= date }
        let kept: [SessionLog] = past
            .filter { $0.kind == nil || ($0.kind == SessionLog.replacedKind && $0.pain != nil) }
            .map { Self.withoutReplacedEffort($0) }
        let rated = kept.filter { $0.rpe != nil || $0.pain != nil || $0.doneFraction != nil }
        let entries: [FeedbackEntry] = rated.compactMap { l in sessions[l.sessionId].map { FeedbackEntry(session: $0, log: l) } }
        let others: [FeedbackEntry] = (healthLinks.extras + healthLinks.secondary).compactMap { a -> FeedbackEntry? in
                // Sport fait ailleurs avec un ressenti noté : compte pour « trop dur » / « trop facile » (#115).
                guard let rpe = activityChoices.efforts[a.id], a.start <= date else { return nil }
                return LoadPlanner.feedbackEntry(activity: a, rpe: rpe)
            }
        // Séance du plan faite avec une autre app, marquée et notée (#236) : comme un retour de séance.
        let same: [FeedbackEntry] = healthLinks.bySession.compactMap { id, link -> FeedbackEntry? in
            guard link.kind == .main, link.activity.start <= date, let rpe = activityChoices.efforts[link.activity.id],
                  let s = sessions[id], ReplacementPlanner.isSameSession(link.activity, as: s) else { return nil }
            return FeedbackEntry(session: s, log: SessionLog(id: UUID(), sessionId: id, completedAt: link.activity.end,
                                                             rpe: rpe, note: nil, sets: nil, title: s.title, kind: nil))
        }
        let minis = miniMemory.history.compactMap(RestDayMini.painEntry).filter { $0.log.completedAt <= date }
        return (entries + others + same + minis).sorted { $0.log.completedAt < $1.log.completedAt }
    }

    /// Ce que le coach changera avec ce retour (bloc « Ce que le coach va changer », avant d'enregistrer).
    func feedbackPreview(for session: PlannedSession, draft: SessionLog) -> FeedbackDecision {
        guard var current = plan else { return FeedbackDecision() }
        if let existing = log(for: session.id), let a = activityChoices.byFeedback[existing.id.uuidString] {
            current = ReplacementPlanner.undo(a, in: current, isDone: isDone)
        }
        let declined = Set(activityChoices.feedbackDeclined.compactMap { pair -> String? in
            let parts = pair.split(separator: "|", maxSplits: 1)
            return parts.count == 2 && parts[0] == draft.id.uuidString ? String(parts[1]) : nil
        })
        return FeedbackPlanner.decide(session: session, log: draft,
                                      history: feedbackHistory(excluding: draft.id, before: draft.completedAt),
                                      sessions: current.sessions, isDone: isDone, declined: declined)
    }

    private func readaptFeedback(_ logId: UUID) async {
        let log = logs.first { $0.id == logId && $0.archivedAt == nil }
        // Autre sport fait à la place (#221) : le ressenti ne juge plus la séance prévue, la douleur compte.
        await readapt(key: logId.uuidString, log: log.map(Self.withoutReplacedEffort)) { sessions in
            sessions.first { $0.id == log?.sessionId }
        }
    }

    /// Gêne notée (ou retirée) après une mini-séance (#205) : les jours suivants s'adaptent comme après une séance.
    private func readaptMiniPain(_ date: String) async {
        let entry = miniMemory.history.first { $0.date == date }.flatMap(RestDayMini.painEntry)
        await readapt(key: RestDayMini.painKey(date), log: entry?.log) { _ in entry?.session }
    }

    private func readapt(key: String, log: SessionLog?, session find: ([PlannedSession]) -> PlannedSession?) async {
        guard let before = plan else { return }
        let existing = activityChoices.byFeedback[key]
        var current = existing.map { ReplacementPlanner.undo($0, in: before, isDone: isDone) } ?? before
        var adaptation = ActivityChoices.Adaptation()
        if let log, let session = find(current.sessions) {
            let d = FeedbackPlanner.decide(session: session, log: log,
                                           history: feedbackHistory(excluding: log.id, before: log.completedAt)
                                               .filter { $0.session.id != session.id || !RestDayMini.isPainEntry(session) },
                                           sessions: current.sessions, isDone: isDone)
            for (id, new) in d.changed.sorted(by: { $0.key < $1.key })
            where !activityChoices.feedbackDeclined.contains("\(key)|\(id)") {
                guard let i = current.sessions.firstIndex(where: { $0.id == id }),
                      Self.coachMayChange(current.sessions[i]) else { continue }
                adaptation.originals.append(current.sessions[i])
                adaptation.lightNotes[id] = new.coachNote
                current.sessions[i] = new
            }
        }
        let stored: ActivityChoices.Adaptation? = adaptation.isEmpty ? nil : adaptation
        if stored != existing || current != before {
            activityChoices.byFeedback[key] = stored
            if let existing { activityChoices.uncover(existing, except: key) }
            persistActivityFile()
            if current != before { await saveEdits(current) }
        }
        await readaptExtras()
    }

    /// Retour qui a changé cette séance, et la version d'avant.
    func feedbackChange(for sessionId: String) -> (logKey: String, original: PlannedSession)? {
        guard let current = plan?.sessions.first(where: { $0.id == sessionId }) else { return nil }
        for (key, a) in activityChoices.byFeedback where !key.hasPrefix(Self.recoveryKeyPrefix) {
            if let original = a.originals.first(where: { $0.id == sessionId }),
               current.coachNote == a.lightNotes[sessionId] { return (key, original) }
        }
        return nil
    }

    /// « Pourquoi ? » (#170) : raison du changement, règle et chiffres regardés, et ce qui a changé. nil : rien à expliquer.
    func why(for sessionId: String, now: Date = .now) -> (why: CoachWhy, change: String?)? {
        guard let session = plan?.sessions.first(where: { $0.id == sessionId }), let note = session.coachNote,
              let day = session.dayStart else { return nil }
        var facts = CoachFacts()
        let items = loadItems()
        facts.loadRatio = LoadPlanner.ratio(items, weekStart: min(PlanWeeks.start(of: day), PlanWeeks.start(of: now)))
        facts.longestRunSpike = margins.longestRunSpike
        facts.longestRunMinutes = LoadPlanner.longestRecentRun(items, now: now, day: day)
        // Semaine de course comparée par la progression : celle d'avant la semaine de la séance.
        let weekStart = min(PlanWeeks.start(of: day), PlanWeeks.start(of: now))
        if let before = Calendar.current.date(byAdding: .day, value: -7, to: weekStart) {
            let minutes = items.filter { $0.isRun && $0.date >= before && $0.date < weekStart }.reduce(0) { $0 + $1.minutes }
            facts.lastWeekRunMinutes = minutes > 0 ? minutes : nil
        }
        // Le test de cette séance-ci n'explique pas la séance : seulement ceux d'avant.
        let runDays = items.filter { $0.isRun && !$0.isStairs }.map(\.date)
        facts.testSeconds = RunTest.currentReference(
            runTests().filter { $0.sessionId != sessionId && $0.date < session.date },
            runDays: runDays, now: min(now, day))?.seconds
        if let family = IntervalFamily.of(session) {
            let zone = IntervalPlanner.climbZone(of: session)
            let last = intervalHistory(sessions: plan?.sessions ?? [], now: min(now, day))
                .filter { $0.family == family && (!family.isClimb || $0.zone == zone) }
                .max { $0.date < $1.date }
            facts.lastSame = last.map { .init(rpe: $0.rpe, shortened: ($0.doneFraction ?? 1) < 1, pain: $0.anyPain) }
        }
        guard let why = CoachWhy.explain(note: note, facts: facts) else { return nil }
        let original = (Array(activityChoices.byFeedback.values) + Array(activityChoices.adaptations.values))
            .filter { $0.lightNotes[sessionId] == note }
            .compactMap { $0.originals.first { $0.id == sessionId } }.first
        // Rien à dire quand la durée et le contenu n'ont pas bougé (allure tirée du test, consigne seule).
        let change = original.flatMap { o -> String? in
            let summary = Recovery.changeSummary(from: o, to: session)
            return summary == Recovery.changeSummary(from: o, to: o) ? nil : summary
        }
        return (why, change)
    }

    /// Séances changées après le retour `log`, avec leur version d'origine (détail « Ce que le coach a changé »).
    func feedbackChanges(of log: SessionLog) -> [(session: PlannedSession, original: PlannedSession)] {
        guard let a = activityChoices.byFeedback[log.id.uuidString], let plan else { return [] }
        return a.originals.compactMap { o in
            plan.sessions.first { $0.id == o.id && $0.coachNote == a.lightNotes[o.id] }.map { ($0, o) }
        }
        .sorted { ($0.session.startDate ?? .distantPast) < ($1.session.startDate ?? .distantPast) }
    }

    /// « Annuler ce changement » : cette séance seule revient comme avant, et le coach ne la rechange pas.
    func undoFeedbackChange(_ sessionId: String) async {
        await enqueueAdaptation {
            guard let plan = self.plan, let key = self.feedbackChange(for: sessionId)?.logKey,
                  var a = self.activityChoices.byFeedback[key] else { return }
            var single = ActivityChoices.Adaptation()
            single.originals = a.originals.filter { $0.id == sessionId }
            single.lightNotes = a.lightNotes.filter { $0.key == sessionId }
            let restored = ReplacementPlanner.undo(single, in: plan, isDone: self.isDone)
            a.originals.removeAll { $0.id == sessionId }
            a.lightNotes[sessionId] = nil
            self.activityChoices.byFeedback[key] = a.isEmpty ? nil : a
            self.activityChoices.feedbackDeclined.insert("\(key)|\(sessionId)")
            self.persistActivityFile()
            await self.saveEdits(restored)
            await self.readaptExtras()
        }
    }

    typealias PainAlert = (zone: String, logId: String, until: Date?)

    /// Deuxième douleur au même endroit en 14 jours (conseil sur l'accueil), pendant 7 jours, tant qu'il n'a pas été écarté.
    var painAdvice: PainAlert? {
        let recent = painLogs
        guard let last = recent.last, last.completedAt > Date.now.addingTimeInterval(-7 * 86_400),
              !activityChoices.dismissedAdvice.contains(Self.adviceId(last)) else { return nil }
        return repeatedPain(last, among: recent.dropLast())
    }

    /// Alerte encore en cours pour « Adapter » (#82), même si le conseil de l'accueil est fermé ou qu'une autre douleur
    /// est venue après : jusqu'au dernier jour où le moteur retire les escaliers.
    func painAlert(now: Date = .now) -> PainAlert? {
        let recent = painLogs.filter { $0.completedAt <= now }
        let today = Calendar.current.startOfDay(for: now)
        // Deux zones en alerte : celle qui dure le plus longtemps.
        return recent.indices.reversed().compactMap { repeatedPain(recent[$0], among: recent[..<$0]) }
            .filter { ($0.until ?? .distantPast) >= today }
            .max { ($0.until ?? .distantPast) < ($1.until ?? .distantPast) }
    }

    /// `log` signale-t-il la même zone qu'un retour des 14 jours d'avant ? Même fin que le moteur : dernier jour de la
    /// semaine suivante.
    private func repeatedPain(_ log: SessionLog, among before: ArraySlice<SessionLog>) -> PainAlert? {
        guard let pain = log.pain, pain.zone != "other" else { return nil }
        let cal = PlanWeeks.calendar(timeZone: Calendar.current.timeZone)
        let session = plan?.sessions.first { $0.id == log.sessionId }
        // Même fenêtre que le moteur : 14 jours entiers avant le jour de la séance.
        let sessionDay = cal.startOfDay(for: session?.startDate ?? log.completedAt)
        guard let window = cal.date(byAdding: .day, value: -FeedbackPlanner.windowDays, to: sessionDay),
              before.contains(where: { $0.pain?.zone == pain.zone && $0.completedAt >= window }) else { return nil }
        let day = cal.startOfDay(for: max(session?.startDate ?? log.completedAt, log.completedAt))
        let until = cal.dateInterval(of: .weekOfYear, for: day).flatMap { cal.date(byAdding: .day, value: 6, to: $0.end) }
        return (pain.zone, Self.adviceId(log), until)
    }

    /// Retours avec une douleur, gênes de mini-séance comprises (#205), dans l'ordre.
    private var painLogs: [SessionLog] {
        (logs.filter { $0.archivedAt == nil && $0.pain != nil } + miniMemory.history.compactMap { RestDayMini.painEntry($0)?.log })
            .sorted { $0.completedAt < $1.completedAt }
    }

    /// Une gêne de mini-séance n'a pas de journal enregistré : son conseil est retenu par sa clé.
    private static func adviceId(_ log: SessionLog) -> String {
        RestDayMini.isPainId(log.sessionId) ? log.sessionId : log.id.uuidString
    }

    func dismissAdvice(_ logId: String) {
        activityChoices.dismissedAdvice.insert(logId)
        persistActivityFile()
    }

    /// « Ménager le genou » : la zone est ménagée dans les prochains plans créés par le coach.
    func spareZone(_ zone: String, advice logId: String) {
        dismissAdvice(logId)
        guard connectsToWatch, let z = BodyZone(rawValue: zone) else { return }
        var profile = CoachStorage.loadProfile()
        profile.sparedZones.insert(z)
        try? CoachStorage.save(profile: profile)
    }

    /// Séance guidée faite sur l'iPhone (#130) : notée faite maintenant, avec la part faite si elle
    /// a été terminée tôt. Le ressenti s'ajoute ensuite avec `saveFeedback`.
    /// `at` : vraie fin de la séance (finie pendant un appel, #189), sinon maintenant.
    func recordGuided(_ session: PlannedSession, doneFraction: Double?, sets: [SetLog]? = nil,
                      chrono: [ChronoResult]? = nil, at date: Date = .now) {
        var log = self.log(for: session.id)
            ?? SessionLog(id: UUID(), sessionId: session.id, completedAt: date, rpe: nil, note: nil,
                          sets: nil, title: session.title, kind: nil)
        log.completedAt = date
        log.declared = nil   // vraie heure de fin
        log.doneFraction = doneFraction
        if let sets { log.sets = sets }   // renfo guidé (#142) : les séries notées
        if let chrono, !chrono.isEmpty { log.chrono = chrono }   // WOD chronométré (#219)
        upsert(log)
    }

    /// Journal de la montre : envoyé à la fin de la séance, puis avec le ressenti. Il complète ce qui est déjà noté ici,
    /// sans jamais rien effacer ; un ressenti adapte les jours suivants, comme s'il était donné sur l'iPhone.
    func receiveWatchLog(_ received: SessionLog) {
        // Fait avant une réinitialisation mais arrivé après : il reste à l'ancien plan (#14).
        let log = DoneState.receiving(received, lastReset: lastReset)
        let known = logs.first { $0.id == log.id } ?? (log.kind == nil && log.archivedAt == nil ? self.log(for: log.sessionId) : nil)
        let merged = known.map { DoneState.completing($0, with: log) } ?? log
        if merged != known { upsert(merged) }
        CoachNotifier.shared.sessionReceived(self, rated: merged.rpe != nil)
        if merged.rpe != nil, known?.rpe == nil, merged.archivedAt == nil {
            Task { await enqueueAdaptation { await self.readaptFeedback(merged.id) } }
        }
    }

    func upsert(_ log: SessionLog) {
        if let i = logs.firstIndex(where: { $0.id == log.id }) {
            logs[i] = log
        } else {
            logs.append(log)
        }
        persistLogs()
        if !doneElsewhere(now: clock()).isEmpty { Task { await settleDoneElsewhere(now: clock()) } }
        // La liste des séances faites a peut-être changé : la montre se met à jour.
        pushToWatch()
        countRenfoRecords(log, now: clock())
    }

    /// WOD chronométré (#219) : record mis à jour une seule fois par séance, puis séances de renfo à venir
    /// refaites avec le nouveau niveau. L'effort ressenti, noté plus tard, ne change plus rien à ce compte.
    /// Sans effort ressenti, on attend le retour après séance (2 h au plus) : une séance très dure ne fait pas monter.
    private func countRenfoRecords(_ log: SessionLog, now: Date) {
        guard readsCoachFiles, !DemoMode.isOn, log.chrono?.isEmpty == false,
              log.rpe != nil || now.timeIntervalSince(log.completedAt) >= RenfoRecords.waitForFeedback,
              now.timeIntervalSince(log.completedAt) < RenfoRecords.maxAge,
              // La séance réellement faite : « Sans matériel » a un autre WOD.
              let session = plan?.sessions.first(where: { $0.id == log.sessionId })?.effective else { return }
        let memory = CoachStorage.loadMemory()
        guard !memory.renfoCountedLogs.contains(log.id.uuidString) else { return }
        // Mêmes freins que les intervalles et le circuit : le record est gardé, seule la montée attend.
        let hold = renfoHold(session, now: now)
        let updated = RenfoRecords.after(log, session: session, memory: memory,
                                         blocksIncrease: hold != nil, blockedBy: hold ?? .recovery)
        guard updated != memory else { return }
        try? CoachStorage.save(memory: updated)
        // Même file que l'adaptation après retour : aucune des deux n'écrase l'autre.
        Task { await enqueueAdaptation { await self.refreshRenfoSessions(records: updated.renfoRecords) } }
    }

    /// Ce qui empêche un WOD de monter, hors effort de la séance elle-même.
    private func renfoHold(_ session: PlannedSession, now: Date) -> RenfoHold? {
        if recentPain(now: now) { return .recentPain }
        if currentRecovery(now: now).blocksIncrease { return .recovery }
        let monday = PlanWeeks.start(of: now)
        if fatigueAboveCeiling(now: now) || injuryRiskLevel(now: now) != .normal
            || defaults.bool(forKey: Self.brakeKeyPrefix + Day.key(monday))
            || (LoadPlanner.ratio(loadItems(), weekStart: monday) ?? 0) > LoadPlanner.noProgressionRatio { return .load }
        // Semaine de la séance, telle que le plan l'a voulue (le retour peut être noté la semaine d'après).
        return session.renfo?.context?.lighterWeek == true ? .lighterWeek : nil
    }

    private func refreshRenfoSessions(records: [String: RenfoRecord]) async {
        guard var newPlan = plan else { return }
        let sessions = RenfoRecords.refreshed(newPlan.sessions, records: records, today: Day.key(clock()),
                                              done: doneSessionIds)
        guard sessions != newPlan.sessions else { return }
        newPlan.sessions = sessions
        await saveEdits(newPlan)
    }

    private func persistLogs() {
        if DemoMode.isOn { return }
        if let data = try? Coding.encoder.encode(logs) {
            try? data.write(to: logsURL, options: .atomic)
        }
    }

    // MARK: Utilitaires

    /// Accepte un JSON entouré de texte ou de ```json … ```
    static func extractJSON(_ text: String) -> String {
        let cleaned = text
            // Certains modèles locaux (Qwen 3, DeepSeek R1…) « réfléchissent » à voix haute avant de répondre.
            .replacingOccurrences(of: "<think>[\\s\\S]*?</think>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
        guard let a = cleaned.firstIndex(of: "{"), let b = cleaned.lastIndex(of: "}"), a < b else { return cleaned }
        return String(cleaned[a...b])
    }

    static func describe(_ error: Error) -> String {
        guard let e = error as? DecodingError else { return error.localizedDescription }
        func path(_ c: DecodingError.Context) -> String {
            c.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
        }
        switch e {
        case .keyNotFound(let key, let ctx):
            let place = path(ctx)
            return "Champ manquant « \(key.stringValue) » " + (place.isEmpty ? "(plan)" : "(\(place))")
        case .typeMismatch(_, let ctx), .valueNotFound(_, let ctx):
            return "Valeur incorrecte à \(path(ctx)) : \(ctx.debugDescription)"
        case .dataCorrupted(let ctx):
            return "JSON illisible : \(ctx.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }
}

enum Day {
    static func key(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

// MARK: - Plan en cours : jours et intensité (#46, #122, #123)

extension PlanStore {
    /// Le coach du plan affiché, s'il a été créé dans l'app (nil pour un plan importé).
    /// Ancien plan sans point de départ enregistré : relu dans Santé, sur les 8 semaines avant son début
    /// (une fois par plan, gardé ensuite dans les réglages au premier changement).
    func planChangePlanner() async -> PlanChangePlanner? {
        guard let settings = CoachStorage.loadSettings(), let plan, plan.planId == settings.id else { return nil }
        var start = settings.startingPoint ?? startCache[settings.id] ?? .unknown
        if settings.startingPoint == nil, startCache[settings.id] == nil, settings.startLevel == .health,
           !DemoMode.isOn, let day = StrictDate.date(settings.startDate) {
            let reader = HealthReader()
            async let runMinutes = reader.averageRunMinutesPerWeek(ending: day)
            async let sessions = reader.averageSessionsPerWeek(ending: day)
            async let longest = reader.longestRunMinutes(ending: day)
            let (minutes, perWeek, longestRun) = await (runMinutes, sessions, longest)
            start = StartingPoint(runMinutesPerWeek: minutes, sessionsPerWeek: perWeek, longestRunMinutes: longestRun)
            startCache[settings.id] = start
        }
        // Profil présent mais illisible : le planificateur refuse tout calcul plutôt que d'utiliser le profil par défaut.
        let profile = CoachStorage.loadProfileForPlanChange()
        var planner = PlanChangePlanner(settings: settings, profile: profile ?? AthleteProfile(),
                                        memory: CoachStorage.loadMemory(), start: start)
        planner.profileUnreadable = profile == nil
        return planner
    }

    // MARK: Prochain objectif (#177)

    /// L'objectif est passé et une course a été choisie comme suivante.
    func nextGoal(now: Date = .now) -> PlanRace? {
        guard let settings = CoachStorage.loadSettings(), settings.id == plan?.planId else { return nil }
        return settings.nextGoal(after: now)
    }

    /// Crée le plan du prochain objectif, d'après celui qui se termine. Renvoie le message d'erreur.
    func startNextGoal(_ race: PlanRace, now: Date = .now) async -> String? {
        guard let old = plan, let settings = CoachStorage.loadSettings(), settings.id == old.planId,
              let profile = CoachStorage.loadProfileForPlanChange() else { return "Je n'ai pas pu lire tes réglages. Réessaie." }
        // Plus d'un mois après la course : ces habitudes sont trop vieilles, on repart comme un nouveau.
        let event = settings.objective.eventDate ?? now
        let old4Weeks = now.timeIntervalSince(event) > 28 * 86_400
        let habits = old4Weeks ? PlanHabits() : PlanHabits.make(old, before: event, isDone: { isDone($0) })
        let next = settings.following(race, runMinutesPerWeek: habits.runMinutes, sessionsPerWeek: habits.sessions, today: now)
        let memory = CoachStorage.loadMemory()
        do {
            let made = try await Task.detached(priority: .userInitiated) {
                try PlanGenerator(settings: next, profile: profile, memory: memory, start: next.startingPoint ?? .unknown).generate(today: now)
            }.value
            guard plan == old else { return "Le plan vient d'être mis à jour. Réessaie." }
            try CoachStorage.save(settings: next, profile: profile)
            try await apply(made.plan)
            markEngineVersion(planId: made.plan.planId)
            return nil
        } catch PlanGeneratorError.invalidSettings(let issues) {
            return issues.first?.message ?? "Il manque un réglage. Crée plutôt un autre plan."
        } catch {
            return "Je n'ai pas réussi à créer le plan. Réessaie."
        }
    }

    // MARK: Générer une séance (#159)

    /// Le générateur de séances du plan affiché : contenu du moteur pour un plan du coach, séances par défaut sinon.
    func sessionGenerator() -> SessionGenerator {
        // Magasins de test : jamais les réglages ni le profil du coach de l'appareil.
        let settings = connectsToWatch ? CoachStorage.loadSettings().flatMap { $0.id == plan?.planId ? $0 : nil } : nil
        let items = loadItems()
        return SessionGenerator(settings: settings,
                                profile: connectsToWatch ? CoachStorage.loadProfile() : AthleteProfile(),
                                sessions: sessionsOnRealDays(),
                                recovery: connectsToWatch ? currentRecovery(now: .now) : .unknown,
                                doneIds: doneSessionIds,
                                pains: notedPains(),
                                tiredDays: Set(logs.filter { $0.fatigued == true }.map { PlanCalendar.string($0.completedAt) }),
                                hardSports: otherSports { a, effort in ReplacementPlanner.intensity(of: a, effort: effort) == .hard },
                                legSports: otherSports { a, _ in ExtraActivityPlanner.loadsLegs(a) },
                                replacedIds: Set(healthLinks.bySession.filter { $0.value.kind == .main }.keys),
                                fatigue: connectsToWatch ? currentFatigue(items, now: .now) : nil,
                                caution: connectsToWatch ? weekCaution(items, now: .now) : nil,
                                loads: items,
                                renfoRecords: connectsToWatch ? CoachStorage.loadMemory().renfoRecords : [:])
    }

    /// Douleurs notées après une séance (#169), d'un ancien plan comprises : le corps, lui, n'a pas changé.
    private func notedPains() -> [SessionGenerator.RecentPain] {
        logs.compactMap { log in
            log.pain.map { .init(date: log.completedAt, zone: BodyZone(rawValue: $0.zone), marked: $0.marked) }
        } + miniMemory.history.compactMap(RestDayMini.painEntry).map {   // gêne après une mini-séance (#205)
            .init(date: $0.log.completedAt, zone: $0.log.pain.flatMap { BodyZone(rawValue: $0.zone) }, marked: false)
        }
    }

    /// Autres sports déjà faits qui répondent à `matches` (#169) : jour → nom (« Squash »).
    private func otherSports(_ matches: (HealthActivity, Int?) -> Bool) -> [String: String] {
        let main = healthLinks.bySession.values.filter { $0.kind == .main }.map(\.activity)
        let found = (separateExtras(activeLogs) + main.filter(LoadPlanner.countsForLoad)).filter {
            matches($0, activityChoices.efforts[$0.id])
        }
        return Dictionary(found.map { (PlanCalendar.string($0.start), $0.info.label) }, uniquingKeysWith: { a, _ in a })
    }

    /// Fatigue au plafond ou frein (#168) : mêmes signaux que pour une séance raccourcie (#1).
    private func currentFatigue(_ items: [LoadItem], now: Date) -> String? {
        if fatigueAboveCeiling(items, now: now) { return "Fatigue élevée en ce moment" }
        return defaults.bool(forKey: Self.brakeKeyPrefix + Day.key(PlanWeeks.start(of: now))) ? "Cœur ou récupération à surveiller" : nil
    }

    /// Raison de rester prudent cette semaine (#169).
    private func weekCaution(_ items: [LoadItem], now: Date) -> String? {
        let ratio = LoadPlanner.ratio(items, weekStart: PlanWeeks.start(of: now)) ?? 1
        if ratio > LoadPlanner.noProgressionRatio { return "Semaine dernière très chargée" }
        // Semaine dernière plus légère que d'habitude : le risque appris ne freine pas (comme pour le plan).
        return ratio >= 1 && injuryRiskLevel(now: now) != .normal ? "Risque de blessure en hausse cette semaine" : nil
    }

    /// Ajoute une séance générée au plan (même version du plan), puis met la montre à jour.
    func addGenerated(_ session: PlannedSession) async {
        let start = undoStart("Séance ajoutée")
        defer { offerUndo(start) }
        guard var newPlan = plan, !newPlan.sessions.contains(where: { $0.id == session.id }) else { return }
        newPlan.sessions.append(session)
        // Mode démo (captures) : plan fictif en mémoire, jamais écrit dans plan.json.
        if DemoMode.isOn { plan = newPlan } else { await saveEdits(newPlan) }
    }

    /// Une séance générée à la demande de l'utilisateur n'est jamais changée par une règle du coach
    /// (allègement, raccourcissement, déplacement) : s'il a demandé des escaliers, il fait des escaliers (#235).
    /// Sa charge compte quand même pour la suite.
    static func coachMayChange(_ session: PlannedSession) -> Bool { !session.isGenerated }

    /// Remet telles qu'elles étaient dans `before` les séances générées qu'une décision du coach a changées
    /// ou retirées dans `after` (#235). `except` : séance que l'utilisateur a lui-même choisi de remplacer.
    static func keepingGenerated(_ after: TrainingPlan, from before: TrainingPlan, except: String? = nil) -> TrainingPlan {
        var result = after
        for original in before.sessions where original.isGenerated && original.id != except {
            if let i = result.sessions.firstIndex(where: { $0.id == original.id }) {
                if result.sessions[i] != original { result.sessions[i] = original }
            } else {
                result.sessions.append(original)
            }
        }
        return result
    }

    /// Une séance générée se retire tant qu'elle n'est ni faite ni en cours (#159).
    func canRemoveGenerated(_ id: String) -> Bool { id.hasPrefix(SessionGenerator.idPrefix) && !isDone(id) && !runningIds.contains(id) }

    /// Retire une séance générée pas encore faite ni en cours (#159).
    func removeGenerated(_ id: String) async {
        let start = undoStart("Séance retirée")
        defer { offerUndo(start) }
        guard var newPlan = plan, canRemoveGenerated(id),
              let i = newPlan.sessions.firstIndex(where: { $0.id == id && $0.isGenerated }) else { return }
        newPlan.sessions.remove(at: i)
        if DemoMode.isOn { plan = newPlan } else { await saveEdits(newPlan) }
    }

    /// Séances déjà faites : elles restent quand le plan est recalculé.
    var doneSessionIds: Set<String> {
        Set((plan?.sessions ?? []).map(\.id).filter(isDone))
    }

    /// Enregistre le changement (réglages d'abord, comme à la création), puis le plan recalculé.
    /// Les jours de l'app (Réglages, « Déplacer à un jour libre ») suivent les réglages du plan (#106).
    /// `savingSettings` : faux quand seuls le plan et le coach changent (mise à jour de l'app).
    func applyPlanChange(_ result: PlanChangeResult, savingSettings: Bool = true) async throws {
        // Magasins de test : jamais les réglages de l'app (#80).
        // Réglages, profil et plan sont enregistrés d'un seul bloc (#200) : jamais un profil nouveau avec l'ancien plan.
        let saveSettings = savingSettings && connectsToWatch
        let start = undoStart("Plan modifié")
        let oldSettings = saveSettings ? CoachStorage.loadSettings() : nil
        let oldProfile = saveSettings && result.profile != nil ? CoachStorage.loadProfileForPlanChange() : nil
        try await applyUpcoming(result.plan, keeping: result.keptIds) { planWrite in
            if saveSettings {
                try CoachStorage.save(settings: result.settings, profile: result.profile, with: [planWrite])
                if !DemoMode.isOn { TrainingDays.adopt(result.settings) }
            } else {
                try FileTransaction.write([planWrite])
            }
        }
        // Les séances qui restent viennent maintenant de cette version du moteur (#191).
        markEngineVersion(planId: result.plan.planId)
        // Une mise à jour de l'app n'est pas un changement demandé ; sans les réglages d'avant, rien à remettre.
        if savingSettings, !saveSettings || oldSettings != nil {
            offerUndo(start, isWhole: true, settings: oldSettings, profile: oldProfile)
        }
    }

    // MARK: Recalculer le plan (#191)

    static let engineVersionsKey = "engineVersions"

    /// Une mise à jour de l'app a changé le coach depuis le dernier calcul de ce plan : « Nouveau ».
    func coachHasNews(planId: String) -> Bool {
        (engineVersions[planId] ?? 1) < CoachEngine.version
    }

    /// Le plan vient d'être calculé par la version actuelle du moteur (création ou recalcul).
    func markEngineVersion(planId: String) {
        engineVersions[planId] = CoachEngine.version
        defaults.set(engineVersions, forKey: Self.engineVersionsKey)
    }

    // MARK: Plan mis à jour tout seul après une mise à jour de l'app

    /// Après chaque lecture de Santé : si le coach a changé depuis le dernier calcul, le plan est refait une fois, avec
    /// les règles de « Recalculer » (dès lundi prochain). Rien pour un plan importé, terminé, ou pendant une séance.
    func updatePlanAfterAppUpdate(now: Date = .now) async {
        guard connectsToWatch, !DemoMode.isOn, !planUpdateRunning, !planUpdateFailed, let plan,
              coachHasNews(planId: plan.planId), runningIds.isEmpty,
              // Très ancien plan : resté manuel (voir `updatePlan`), inutile de relire Santé.
              let settings = CoachStorage.loadSettings(), settings.id == plan.planId,
              settings.startingPoint != nil || settings.startLevel != .health,
              let planner = await planChangePlanner() else { return }
        await updatePlan(with: planner, now: now)
    }

    /// Le calcul, puis l'écriture seulement si rien n'a bougé entre-temps (sinon : à la prochaine ouverture).
    func updatePlan(with planner: PlanChangePlanner, now: Date = .now) async {
        // Profil illisible (iPhone pas encore déverrouillé) : réessayé à la prochaine lecture, sans marquer d'échec.
        guard !planUpdateRunning, !planner.profileUnreadable, let plan, planner.matches(plan), coachHasNews(planId: plan.planId),
              runningIds.isEmpty, planner.effectWeek(today: planner.recalcStart(today: now)) != nil else { return }
        // Très ancien plan : son point de départ serait relu dans Santé. Si la lecture échouait, tout le plan
        // baisserait en silence : « Recalculer » reste à faire à la main, avec son aperçu.
        if planner.settings.startingPoint == nil && planner.settings.startLevel == .health { return }
        // Sorties longues plafonnées après un autre sport : le plafond se calcule sur l'ancien plan. Le refaire en
        // silence ferait sauter la durée d'une semaine à l'autre : « Recalculer » reste proposé, avec son aperçu.
        guard !hasCappedLongRuns(in: plan, from: PlanCalendar.string(planner.recalcStart(today: now)), now: now) else { return }
        planUpdateRunning = true
        defer { planUpdateRunning = false }
        let base = planBeforeAdaptations() ?? plan
        let done = doneSessionIds
        let protected = protectedSessions(in: plan)
        let outcome = await Task.detached(priority: .utility) {
            Result { try planner.recalculateAll(plan: plan, done: done, protected: protected, today: now) }
        }.value
        if case .failure = outcome { planUpdateFailed = true }
        guard case .success(let result) = outcome, self.plan == plan, doneSessionIds == done, runningIds.isEmpty,
              protectedSessions(in: plan) == protected,
              // Deux séances le même jour ou deux jours durs collés autour d'une séance gardée : à l'utilisateur de voir.
              !PlanChangePlanner.clashes(around: Set(protected.map(\.id)), from: plan.sessions, to: result.plan.sessions)
        else { return }
        let changes = PlanDiff.changes(from: base.sessions, to: withoutDaysOff(result).sessions, keptIds: result.keptIds)
        guard !changes.isEmpty else { return markEngineVersion(planId: plan.planId) }
        do { try await applyPlanChange(result, savingSettings: false) } catch { return }
        let day = PlanDate.label(PlanCalendar.string(planner.recalcStart(today: now)))
        // Un message déjà affiché (import…) n'est pas remplacé.
        if notice == nil {
            notice = .planUpdated(changes: changes.count, from: day)
        }
    }

    /// Des sorties longues à venir (dès `cutKey`) sont-elles raccourcies parce qu'une précédente a été remplacée ?
    private func hasCappedLongRuns(in plan: TrainingPlan, from cutKey: String, now: Date = .now) -> Bool {
        // Sortie longue supprimée un jour libéré déjà passé (#232) ; à venir, le jour est refait après le calcul.
        let afterDayOff = activityChoices.daysOff.contains { c in
            c.dayOff.date < Day.key(now) && c.after.contains { a in
                a.coachNote == DayOffPlanner.longRunNote
                    && plan.sessions.contains { $0.id == a.id && $0.date >= cutKey && $0.coachNote == a.coachNote }
            }
        }
        return afterDayOff || activityChoices.adaptations.values.contains { a in
            a.originals.contains { o in
                o.role == .longRun && plan.sessions.contains { s in
                    s.id == o.id && s.date >= cutKey && s.coachNote != nil && s.coachNote == a.lightNotes[o.id]
                }
            }
        }
    }

    /// Séances que le recalcul automatique ne touche pas : modifiées par l'utilisateur (« Adapter », échange,
    /// déplacement), refaites un autre jour ou allégées à cause d'un autre sport. Personne n'a vu d'aperçu :
    /// ces choix ne doivent pas disparaître sans prévenir.
    func protectedSessions(in plan: TrainingPlan) -> [ProtectedSession] {
        let ids = Set(plan.sessions.map(\.id))
        var result: [String: ProtectedSession] = [:]
        for a in activityChoices.adaptations.values {
            for id in a.created where ids.contains(id) { result[id] = ProtectedSession(id: id, slot: nil) }
            for o in a.originals {
                guard let s = plan.sessions.first(where: { $0.id == o.id }), s.coachNote == a.lightNotes[o.id] else { continue }
                result[o.id] = ProtectedSession(id: o.id, slot: o)
            }
        }
        // « Annuler ce changement » : l'utilisateur a refusé un allègement, la séance reste comme il l'a voulue.
        for pair in activityChoices.feedbackDeclined {
            guard let id = pair.split(separator: "|", maxSplits: 1).last.map(String.init), result[id] == nil,
                  let s = plan.sessions.first(where: { $0.id == id }) else { continue }
            result[id] = ProtectedSession(id: id, slot: s)
        }
        // (Refaite un autre jour puis modifiée : elle ne prend toujours la place de personne.)
        for (id, o) in originals where ids.contains(id) && result[id] == nil {
            result[id] = ProtectedSession(id: id, slot: o.session)
        }
        // Séance déplacée par un jour libéré (#232) : sa place dans le plan recalculé est celle d'avant.
        return result.values.sorted { $0.id < $1.id }.map { p in
            guard var slot = p.slot else { return p }
            slot.date = DayOffPlanner.plannedDate(slot.id, date: slot.date, changes: activityChoices.daysOff)
            return ProtectedSession(id: p.id, slot: slot)
        }
    }

    /// Le plan tel que le moteur l'avait écrit : sans les changements du coach (retours, charge de la
    /// semaine, sports en plus), qui seront réappliqués après le recalcul. C'est la base de « ce qui change ».
    func planBeforeAdaptations() -> TrainingPlan? {
        guard var current = plan else { return nil }
        // Les jours libérés d'abord (#232), du dernier au premier.
        for c in activityChoices.daysOff.reversed() { current = DayOffPlanner.undo(c, in: current, isLocked: lockedCheck) }
        let all = activityChoices.byFeedback.sorted { $0.key < $1.key }.map(\.value)
            + activityChoices.adaptations.sorted { $0.key < $1.key }.map(\.value)
        // Deux changements sur la même séance : chacun ne se défait que si sa note est encore là.
        // On repasse jusqu'à ce que plus rien ne bouge (quelques passes au plus).
        for _ in 0..<4 {
            let before = current
            for a in all { current = ReplacementPlanner.undo(a, in: current, isDone: isDone) }
            if current == before { break }
        }
        return current
    }

    /// Le plan recalculé, comparable à `planBeforeAdaptations` : les jours libérés y sont défaits aussi (#232).
    func withoutDaysOff(_ result: PlanChangeResult) -> TrainingPlan {
        DayOffPlanner.unwound(result.plan, changes: activityChoices.daysOff, keptIds: result.keptIds, isLocked: lockedCheck)
    }

    /// Le coach a-t-il des changements en cours (retours, charge, sport en plus) ? Ils seront remis après un recalcul.
    var hasAdaptations: Bool {
        !activityChoices.byFeedback.isEmpty || !activityChoices.adaptations.isEmpty
            || activityChoices.daysOff.contains(where: canCancel)
    }
}
