// HealthActivities.swift — séances enregistrées dans Santé par une autre app (#54).
// Rien n'est relié tout seul (#221, #236) : toute activité arrive « en plus » (en gris), et c'est l'utilisateur
// qui la marque « Séance principale du jour » (plusieurs possibles, retirables à tout moment).
// Seule exception : une course lancée depuis Coach puis enregistrée par la montre est reliée d'office.
// Les règles de liaison sont des fonctions pures, testées dans CoachTests (HealthLinkingTests).

import Foundation
import HealthKit

// MARK: - Activité

/// Une séance lue dans Santé (rien n'est écrit dans Santé depuis l'iPhone).
struct HealthActivity: Codable, Hashable, Identifiable {
    /// Identifiant de l'entraînement dans Santé.
    var id: String
    var start: Date
    var end: Date
    /// Clé du catalogue (`ActivityCatalog`) : « running », « squash », « hiking »…
    var kind: String
    var durationSec: Double
    var distanceKm: Double?
    var avgHR: Double?
    /// App qui l'a enregistrée (« Exercice », « Strava »…).
    var sourceName: String
    var sourceBundleId: String
    /// Mètres de montée, quand la montre les a mesurés (#294).
    var ascentM: Double?

    var info: ActivityCatalog.Entry { ActivityCatalog.entry(kind) }

    /// Allure moyenne d'une course (« 5:42 » par km), si la distance est connue.
    var pace: String? {
        guard info.family == .run, let km = distanceKm, km > 0.2 else { return nil }
        let secPerKm = Int((durationSec / km).rounded())
        return "\(secPerKm / 60):" + String(format: "%02d", secPerKm % 60)
    }
    var minutes: Int { Int((durationSec / 60).rounded()) }
}

// MARK: - Catalogue des sports

enum ActivityCatalog {
    /// Famille d'un sport : sert à la liaison automatique (et plus tard à la charge, #44).
    enum Family: String {
        case run, strength, combat, intermittent, endurance, calm, other
    }

    struct Entry {
        let key: String
        let label: String
        /// SF Symbol (iOS 16+) : la silhouette du sport.
        let symbol: String
        let family: Family
    }

    /// Silhouette générique pour un sport rare (retour du propriétaire, #54).
    static let genericSymbol = "figure.arms.open"

    static let entries: [Entry] = [
        Entry(key: "running", label: "Course", symbol: "figure.run", family: .run),
        Entry(key: "strength", label: "Renfo", symbol: "figure.strengthtraining.traditional", family: .strength),
        Entry(key: "functional", label: "Renfo fonctionnel", symbol: "figure.strengthtraining.functional", family: .strength),
        Entry(key: "core", label: "Gainage", symbol: "figure.core.training", family: .strength),
        Entry(key: "hiit", label: "HIIT", symbol: "figure.highintensity.intervaltraining", family: .strength),
        Entry(key: "crossTraining", label: "Cross training", symbol: "figure.cross.training", family: .strength),
        Entry(key: "boxing", label: "Boxe", symbol: "figure.boxing", family: .combat),
        Entry(key: "kickboxing", label: "Kick-boxing", symbol: "figure.kickboxing", family: .combat),
        Entry(key: "martialArts", label: "Arts martiaux", symbol: "figure.martial.arts", family: .combat),
        Entry(key: "wrestling", label: "Lutte", symbol: "figure.wrestling", family: .combat),
        Entry(key: "squash", label: "Squash", symbol: "figure.squash", family: .intermittent),
        Entry(key: "tennis", label: "Tennis", symbol: "figure.tennis", family: .intermittent),
        Entry(key: "badminton", label: "Badminton", symbol: "figure.badminton", family: .intermittent),
        Entry(key: "tableTennis", label: "Tennis de table", symbol: "figure.table.tennis", family: .intermittent),
        Entry(key: "racquetball", label: "Racquetball", symbol: "figure.racquetball", family: .intermittent),
        Entry(key: "soccer", label: "Football", symbol: "figure.soccer", family: .intermittent),
        Entry(key: "basketball", label: "Basket", symbol: "figure.basketball", family: .intermittent),
        Entry(key: "handball", label: "Handball", symbol: "figure.handball", family: .intermittent),
        Entry(key: "volleyball", label: "Volley", symbol: "figure.volleyball", family: .intermittent),
        Entry(key: "hockey", label: "Hockey", symbol: "figure.hockey", family: .intermittent),
        Entry(key: "cycling", label: "Vélo", symbol: "figure.outdoor.cycle", family: .endurance),
        Entry(key: "swimming", label: "Natation", symbol: "figure.pool.swim", family: .endurance),
        Entry(key: "crossCountrySkiing", label: "Ski de fond", symbol: "figure.skiing.crosscountry", family: .endurance),
        Entry(key: "rowing", label: "Aviron", symbol: "figure.rower", family: .endurance),
        Entry(key: "elliptical", label: "Elliptique", symbol: "figure.elliptical", family: .endurance),
        Entry(key: "stairClimbing", label: "Escaliers", symbol: "figure.stair.stepper", family: .endurance),
        Entry(key: "climbing", label: "Escalade", symbol: "figure.climbing", family: .endurance),
        Entry(key: "hiking", label: "Randonnée", symbol: "figure.hiking", family: .endurance),
        Entry(key: "downhillSkiing", label: "Ski", symbol: "figure.skiing.downhill", family: .endurance),
        Entry(key: "snowboarding", label: "Snowboard", symbol: "figure.snowboarding", family: .endurance),
        Entry(key: "mixedCardio", label: "Cardio mixte", symbol: "figure.mixed.cardio", family: .endurance),
        Entry(key: "dance", label: "Danse", symbol: "figure.dance", family: .endurance),
        Entry(key: "walking", label: "Marche", symbol: "figure.walk", family: .calm),
        Entry(key: "yoga", label: "Yoga", symbol: "figure.yoga", family: .calm),
        Entry(key: "pilates", label: "Pilates", symbol: "figure.pilates", family: .calm),
        Entry(key: "mindAndBody", label: "Détente", symbol: "figure.mind.and.body", family: .calm),
        Entry(key: "flexibility", label: "Étirements", symbol: "figure.flexibility", family: .calm),
        Entry(key: "cooldown", label: "Retour au calme", symbol: "figure.cooldown", family: .calm),
        Entry(key: "taiChi", label: "Tai-chi", symbol: "figure.taichi", family: .calm),
    ]

    private static let byKey = Dictionary(uniqueKeysWithValues: entries.map { ($0.key, $0) })

    static func entry(_ key: String) -> Entry {
        byKey[key] ?? Entry(key: key, label: "Autre sport", symbol: genericSymbol, family: .other)
    }

    /// Une marche ne compte presque pas (#221). Longue et avec du dénivelé, c'est une randonnée.
    static let hikeMinutes = 60.0
    static let hikeAscentM = 300.0

    static func key(for type: HKWorkoutActivityType, minutes: Double, ascentM: Double?) -> String {
        if type == .walking, minutes >= hikeMinutes, (ascentM ?? 0) >= hikeAscentM { return "hiking" }
        return key(for: type)
    }

    /// Clé du catalogue pour un type d'entraînement Santé.
    static func key(for type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: return "running"
        case .traditionalStrengthTraining: return "strength"
        case .functionalStrengthTraining: return "functional"
        case .coreTraining: return "core"
        case .highIntensityIntervalTraining: return "hiit"
        case .crossTraining: return "crossTraining"
        case .boxing: return "boxing"
        case .kickboxing: return "kickboxing"
        case .martialArts: return "martialArts"
        case .wrestling: return "wrestling"
        case .squash: return "squash"
        case .tennis: return "tennis"
        case .badminton: return "badminton"
        case .tableTennis: return "tableTennis"
        case .racquetball: return "racquetball"
        case .soccer: return "soccer"
        case .basketball: return "basketball"
        case .handball: return "handball"
        case .volleyball: return "volleyball"
        case .hockey: return "hockey"
        case .cycling, .handCycling: return "cycling"
        case .swimming: return "swimming"
        case .crossCountrySkiing: return "crossCountrySkiing"
        case .rowing: return "rowing"
        case .elliptical: return "elliptical"
        case .stairClimbing, .stairs, .stepTraining: return "stairClimbing"
        case .climbing: return "climbing"
        case .hiking: return "hiking"
        case .downhillSkiing: return "downhillSkiing"
        case .snowboarding: return "snowboarding"
        case .mixedCardio: return "mixedCardio"
        case .socialDance, .cardioDance: return "dance"
        case .walking: return "walking"
        case .yoga: return "yoga"
        case .pilates: return "pilates"
        case .mindAndBody: return "mindAndBody"
        case .flexibility: return "flexibility"
        case .cooldown: return "cooldown"
        case .taiChi: return "taiChi"
        default: return "other"
        }
    }

    /// « C'était quoi ? » (#221) : d'abord les sports souvent mal enregistrés par la montre, puis les autres.
    static let frequentKeys = ["running", "stairClimbing", "hiking", "strength", "hiit", "walking"]
    static let frequent: [Entry] = frequentKeys.map(entry)
    static let others: [Entry] = entries.filter { !frequentKeys.contains($0.key) }
        .sorted { $0.label.localizedCompare($1.label) == .orderedAscending }

    /// L'activité peut être la séance prévue elle-même, faite ou enregistrée avec une autre app (#236). Plus strict que
    /// la famille : un HIIT n'est pas le renfo prévu (#221).
    static func isSameSport(_ kind: String, as session: PlannedSession) -> Bool {
        switch session.type {
        case .run: return entry(kind).family == .run || (session.acceptsStairs && kind == "stairClimbing")
        case .strength: return ["strength", "functional"].contains(kind)
        case .circuit: return ["hiit", "crossTraining", "functional", "mixedCardio"].contains(kind)
        }
    }

    /// L'enregistrement de cette séance : même famille, ou même sport (des escaliers corrigés, #221).
    static func canBe(_ kind: String, _ session: PlannedSession) -> Bool {
        isCompatible(entry(kind).family, with: session.type) || isSameSport(kind, as: session)
    }

    /// Sports du même type que la séance : une course lancée depuis Coach n'est reliée qu'à une course (#236).
    static func isCompatible(_ family: Family, with type: SessionType) -> Bool {
        switch type {
        case .run: return family == .run
        // Sports de combat : pas d'eux-mêmes (« un autre sport ne remplace jamais tout seul », #54).
        case .strength, .circuit: return family == .strength
        }
    }
}

// MARK: - Choix de l'utilisateur

/// Ce que l'utilisateur a décidé pour ses séances Santé (enregistré sur l'iPhone, `activities.json`).
struct ActivityChoices: Codable, Hashable {
    /// « Séance principale du jour » : activité → séance du plan qu'elle remplace.
    var mainFor: [String: String] = [:]
    /// « Retirer » : activités à ne plus relier d'office (lancées depuis Coach ou reliées avant #236).
    var detached: Set<String> = []
    /// Séances lancées depuis Coach (#236) : l'activité Santé du même type qui commence peu après est reliée d'office.
    var launches: [Launch] = []
    /// Activités reliées d'office avant #236 (migration) : elles restent la séance faite, retirables.
    var keptAuto: [String: String] = [:]
    /// Ordre dans lequel les séances du jour ont été marquées (#236) : la première marquée remplace la séance
    /// prévue, les suivantes comptent aussi, sans rien remplacer.
    var mainOrder: [String] = []
    /// Type corrigé par l'utilisateur (« C'était quoi ? », #221) : activité → clé du catalogue. Santé ne change pas.
    var kinds: [String: String] = [:]
    /// Activités qui comptaient pour une séance avant la correction de leur type : de quoi revenir en arrière (#221).
    var converted: [String: Converted] = [:]
    /// Ressenti noté (2, 4, 6, 8 ou 10).
    var efforts: [String: Int] = [:]
    /// Ce que le coach a changé pour une « Séance principale du jour » (#44, B1), pour pouvoir l'annuler.
    var adaptations: [String: Adaptation] = [:]
    /// Séances du jour dont le plan a été remplacé depuis (import) : plus réadaptées.
    var frozen: Set<String> = []
    /// Ce que le coach a changé après un retour de séance (#44, B2), par journal.
    var byFeedback: [String: Adaptation] = [:]
    /// Conseils déjà vus (« Pas maintenant ») : identifiant du journal qui les a déclenchés.
    var dismissedAdvice: Set<String> = []
    /// Changements annulés à la main (« journal|séance ») : le coach ne les refait pas.
    var feedbackDeclined: Set<String> = []
    /// Jours « pas dispo » ou « autre sport » et ce que le coach a changé (#232), pour pouvoir l'annuler.
    var daysOff: [DayOffChange] = []

    struct Converted: Codable, Hashable {
        var sessionId: String
        /// Retour mis de côté (`SessionLog.replacedKind`).
        var logId: UUID?
        /// Reliée d'office avant #236.
        var wasKept = false
    }

    /// Départ d'une séance envoyée à la montre par Coach (« Démarrer » sur l'iPhone, « Commencer » sur la montre).
    struct Launch: Codable, Hashable {
        var sessionId: String
        var at: Date
    }

    struct Adaptation: Codable, Hashable {
        /// Séances ajoutées (séance refaite un autre jour).
        var created: [String] = []
        /// Jour où la séance est refaite.
        var redoneOn: String?
        /// Version d'avant des séances allégées.
        var originals: [PlannedSession] = []
        /// Note du coach posée sur chaque séance allégée : on ne remet comme avant que si elle y est encore.
        var lightNotes: [String: String] = [:]

        var isEmpty: Bool { created.isEmpty && originals.isEmpty }

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            created = try c.decodeIfPresent([String].self, forKey: .created) ?? []
            redoneOn = try c.decodeIfPresent(String.self, forKey: .redoneOn)
            originals = try c.decodeIfPresent([PlannedSession].self, forKey: .originals) ?? []
            lightNotes = try c.decodeIfPresent([String: String].self, forKey: .lightNotes) ?? [:]
        }
    }

    init() {}

    /// Champs absents (fichier d'une version précédente) : valeurs par défaut, rien n'est perdu.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mainFor = try c.decodeIfPresent([String: String].self, forKey: .mainFor) ?? [:]
        detached = try c.decodeIfPresent(Set<String>.self, forKey: .detached) ?? []
        efforts = try c.decodeIfPresent([String: Int].self, forKey: .efforts) ?? [:]
        adaptations = (try? c.decodeIfPresent([String: Adaptation].self, forKey: .adaptations)) ?? [:]
        frozen = try c.decodeIfPresent(Set<String>.self, forKey: .frozen) ?? []
        byFeedback = (try? c.decodeIfPresent([String: Adaptation].self, forKey: .byFeedback)) ?? [:]
        dismissedAdvice = try c.decodeIfPresent(Set<String>.self, forKey: .dismissedAdvice) ?? []
        feedbackDeclined = try c.decodeIfPresent(Set<String>.self, forKey: .feedbackDeclined) ?? []
        launches = (try? c.decodeIfPresent([Launch].self, forKey: .launches)) ?? []
        keptAuto = try c.decodeIfPresent([String: String].self, forKey: .keptAuto) ?? [:]
        mainOrder = try c.decodeIfPresent([String].self, forKey: .mainOrder) ?? []
        kinds = try c.decodeIfPresent([String: String].self, forKey: .kinds) ?? [:]
        daysOff = (try? c.decodeIfPresent([DayOffChange].self, forKey: .daysOff)) ?? []
        converted = (try? c.decodeIfPresent([String: Converted].self, forKey: .converted)) ?? [:]
    }

    /// Un allègement `a` vient d'être défait ou oublié alors qu'un retour (douleur marquée) avait recouvert sa version
    /// allégée : l'annulation de ce retour rendra la séance d'origine, pas une version allégée que plus rien n'annule.
    /// `key` : adaptation à ne pas toucher (celle de `a`).
    mutating func uncover(_ a: Adaptation, except key: String? = nil) {
        for original in a.originals {
            guard let note = a.lightNotes[original.id] else { continue }
            for k in byFeedback.keys where k != key {
                guard let i = byFeedback[k]?.originals.firstIndex(where: { $0.id == original.id && $0.coachNote == note }),
                      let covered = byFeedback[k]?.originals[i] else { continue }
                var full = original
                // Le jour ne change pas : seulement le contenu.
                full.date = covered.date
                full.originalDate = covered.originalDate
                byFeedback[k]?.originals[i] = full
            }
        }
    }

    /// Pareil pour la séance allégée par un jour « sport dur » (#232) annulé ou finalement facile.
    mutating func uncover(_ change: DayOffChange) {
        var a = Adaptation()
        for new in change.after where new.coachNote == DayOffPlanner.sportNote {
            guard let b = change.before.first(where: { $0.id == new.id }) else { continue }
            a.originals.append(b)
            a.lightNotes[b.id] = DayOffPlanner.sportNote
        }
        uncover(a)
    }

    /// Activités avec leur type corrigé (#221).
    func corrected(_ list: [HealthActivity]) -> [HealthActivity] {
        kinds.isEmpty ? list : list.map { a in
            var a = a
            if let kind = kinds[a.id] { a.kind = kind }
            return a
        }
    }

    /// Le lien « lancée depuis Coach » se recalcule à partir du départ : il est gardé aussi longtemps que le plan
    /// peut durer, sinon une séance faite redeviendrait « à faire ». (Autre plan : tous les choix sont oubliés.)
    static let launchMemory: TimeInterval = 400 * 86_400

    mutating func recordLaunch(_ sessionId: String, at date: Date) {
        launches.removeAll { date.timeIntervalSince($0.at) > Self.launchMemory }
        let launch = Launch(sessionId: sessionId, at: date)
        if !launches.contains(launch) { launches.append(launch) }
    }

    /// Départ annulé ou abandonné : la prochaine course n'est pas cette séance.
    mutating func cancelLaunch(_ sessionId: String, at now: Date) {
        launches.removeAll { $0.sessionId == sessionId && now.timeIntervalSince($0.at) < 6 * 3600 }
    }
}

// MARK: - Liaison

struct HealthLinks: Equatable {
    enum Kind: Equatable {
        /// La séance prévue elle-même : lancée depuis Coach (#236), ou reliée d'office avant #236 (migration).
        case auto
        /// Marquée « Séance principale du jour » par l'utilisateur.
        case main
    }

    struct Link: Equatable {
        let activity: HealthActivity
        let kind: Kind
    }

    /// Séance du plan → activité Santé qui la rend faite (la première séance principale).
    var bySession: [String: Link] = [:]
    /// Autres séances principales de la même séance (#236 : plusieurs le même jour), ou celles d'une séance déjà
    /// faite dans Coach : elles ne sont plus des activités en plus.
    var others: [String: [Link]] = [:]
    /// Séance faite dans Coach et aussi enregistrée par la montre : l'activité, pour en montrer les chiffres (#154).
    var absorbedBySession: [String: HealthActivity] = [:]
    /// Activités en plus (affichées en gris), par ordre chronologique.
    var extras: [HealthActivity] = []
    /// Activités qui doublent une séance déjà faite dans Coach (jamais comptées deux fois).
    var absorbed: Set<String> = []

    /// Séances du jour après la première (#236) : elles ne remplacent rien, mais comptent comme un sport en plus
    /// (fatigue du lendemain, charge).
    var secondary: [HealthActivity] {
        others.values.flatMap { $0 }.map(\.activity).sorted { $0.start < $1.start }
    }

    func session(for activityId: String) -> String? {
        bySession.first { $0.value.activity.id == activityId }?.key
            ?? others.first { $0.value.contains { $0.activity.id == activityId } }?.key
    }

    /// Lien de cette activité (séance principale, ou séance lancée depuis Coach).
    func link(for activityId: String) -> Link? {
        bySession.values.first { $0.activity.id == activityId }
            ?? others.values.lazy.flatMap { $0 }.first { $0.activity.id == activityId }
    }

    /// Toutes les séances principales d'une séance du plan, la première d'abord.
    func links(for sessionId: String) -> [Link] {
        (bySession[sessionId].map { [$0] } ?? []) + (others[sessionId] ?? [])
    }

    /// Toutes les séances principales, chacune une fois (charge de la semaine).
    var allLinks: [(sessionId: String, link: Link)] {
        bySession.map { ($0.key, $0.value) } + others.flatMap { id, list in list.map { (id, $0) } }
    }
}

enum HealthLinking {
    /// Les marches de moins de 30 min ne s'affichent pas sur l'accueil.
    static let shortWalkMinutes = 30
    /// Course lancée depuis Coach (#236) : l'activité commence au plus 5 min avant le départ noté et au plus 30 min
    /// après (aperçu de l'app Exercice, attente du GPS).
    static let launchBefore: TimeInterval = 5 * 60
    static let launchAfter: TimeInterval = 30 * 60
    /// Doublon d'une séance faite dans Coach : l'activité a commencé avant la fin du journal et ne s'est pas
    /// arrêtée plus de 15 min avant.
    static let duplicateMargin: TimeInterval = 15 * 60

    /// Relie les activités Santé aux séances du plan.
    /// - `doneByLog` : séances déjà faites dans Coach (journal), et `logTimes` l'heure de fin de ce journal.
    /// - `declared` : parmi elles, celles notées après coup (« Je l'ai faite »), avec la part faite (1 : entière) :
    ///   leur heure n'est pas l'heure réelle.
    /// - `ownBundlePrefix` : séances écrites par Coach lui-même (montre), jamais reprises, sauf les courses (#244).
    static func resolve(sessions: [PlannedSession], activities: [HealthActivity], doneByLog: Set<String>,
                        logTimes: [String: Date] = [:], declared: [String: Double] = [:],
                        choices: ActivityChoices, ownBundlePrefix: String?,
                        calendar: Calendar = .current) -> HealthLinks {
        var links = HealthLinks()
        let list = activities
            .filter { !$0.isWrittenByCoach(ownBundlePrefix) }
            .sorted { $0.start < $1.start }
        var used: Set<String> = []
        let byId = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var found: [String: [HealthLinks.Link]] = [:]

        /// Ni déjà reliée, ni retirée, ni marquée à la main.
        func free(_ a: HealthActivity) -> Bool {
            !used.contains(a.id) && !choices.detached.contains(a.id) && choices.mainFor[a.id] == nil
                && choices.keptAuto[a.id] == nil
        }
        func sameDay(_ a: HealthActivity, _ s: PlannedSession) -> Bool {
            s.startDate.map { calendar.isDate(a.start, inSameDayAs: $0) } ?? false
        }
        /// La séance prévue elle-même : déjà faite dans Coach, c'est un doublon (un seul : une 2e activité, par
        /// exemple une course coupée en deux, reste en plus et compte dans la charge) ; sinon elle la rend faite.
        @discardableResult
        func attach(_ a: HealthActivity, to s: PlannedSession) -> Bool {
            if doneByLog.contains(s.id) {
                guard links.absorbedBySession[s.id] == nil else { return false }
                links.absorbed.insert(a.id)
                links.absorbedBySession[s.id] = a
            } else {
                found[s.id, default: []].append(.init(activity: a, kind: .auto))
            }
            used.insert(a.id)
            return true
        }

        // 1. Séance lancée depuis Coach (#236) : chaque activité va au départ le plus récent qui la précède
        // (une course lancée puis abandonnée, puis une autre lancée : c'est la dernière qui compte).
        // (Tolérance de 5 min avant le départ noté : seulement si aucun départ ne la précède.)
        // Une activité retirée ou marquée à la main garde son départ : il ne sert pas à relier la course suivante.
        var usedLaunches: Set<Int> = []
        for a in list {
            let near = choices.launches.indices
                .filter { i in
                    let l = choices.launches[i]
                    guard let s = byId[l.sessionId] else { return false }
                    return ActivityCatalog.canBe(a.kind, s)
                        && a.start >= l.at.addingTimeInterval(-launchBefore)
                        && a.start <= l.at.addingTimeInterval(launchAfter)
                }
            func at(_ i: Int) -> Date { choices.launches[i].at }
            let before = near.filter { at($0) <= a.start }.max { at($0) < at($1) }
            // Le dernier départ a déjà servi (course coupée en deux) : on ne revient pas à un départ plus ancien, abandonné.
            if let before, usedLaunches.contains(before) { continue }
            let launch = before ?? near.filter { !usedLaunches.contains($0) }.min { at($0) < at($1) }
            guard let launch, let s = byId[choices.launches[launch].sessionId] else { continue }
            // « Démarrer » sur l'iPhone puis « Commencer » sur la montre : deux départs notés pour une seule course.
            // (Un départ noté après la fin de l'activité est une vraie relance : il reste libre.)
            usedLaunches.insert(launch)
            for (i, l) in choices.launches.enumerated() where l.sessionId == s.id
                && l.at <= a.end && a.start <= l.at.addingTimeInterval(launchAfter) {
                usedLaunches.insert(i)
            }
            if free(a) { attach(a, to: s) }
        }

        // 2. Reliées d'office avant #236 (migration) : elles le restent, tant qu'elles ne sont pas retirées.
        for a in list where !used.contains(a.id) && !choices.detached.contains(a.id) && choices.mainFor[a.id] == nil {
            guard let id = choices.keptAuto[a.id], let s = byId[id] else { continue }
            attach(a, to: s)
        }

        // 3. Choix de l'utilisateur : « Séance principale du jour », plusieurs possibles pour une même séance.
        for a in list where !used.contains(a.id) {
            guard let id = choices.mainFor[a.id], let s = byId[id],
                  sameDay(a, s) || isWeekStairs(a, s, calendar: calendar) else { continue }
            used.insert(a.id)
            found[id, default: []].append(.init(activity: a, kind: .main))
        }

        // 4. Séance faite dans Coach et enregistrée aussi par une autre app au même moment : la même séance.
        // (Une activité commencée après la fin de la séance Coach reste une activité en plus, #236.)
        // « Je l'ai faite » : l'heure du journal ne dit rien ; l'activité du même type et du même jour dont la durée
        // est la plus proche du prévu, ou de la part dite faite (au moins la moitié), est cette séance.
        for s in sessions where doneByLog.contains(s.id) && links.absorbedBySession[s.id] == nil {
            let sameDayList = list.filter { free($0) && sameDay($0, s) }
            let candidates = sameDayList.filter { ActivityCatalog.canBe($0.kind, s) }
            if let fraction = declared[s.id] {
                let planned = LoadPlanner.minutes(of: s) * min(1, max(0, fraction))
                func gap(_ a: HealthActivity) -> Double { abs(a.durationSec / 60 - planned) }
                if let best = sameDayList.filter({
                    ActivityCatalog.isSameSport($0.kind, as: s) && $0.durationSec / 60 >= planned / 2
                }).min(by: { gap($0) < gap($1) }) {
                    attach(best, to: s)
                }
                continue
            }
            guard let end = logTimes[s.id] else { continue }
            guard let best = candidates.filter({ covers($0, end: end) }).max(by: { $0.durationSec < $1.durationSec })
            else { continue }
            attach(best, to: s)
        }

        // Séance faite dans Coach : elle reste faite par son journal, ses séances principales viennent en plus.
        // Sinon, la première est celle lancée depuis Coach, puis la première marquée : elle seule remplace la séance.
        // (Marquée avant #236, sans rang : avant celles marquées depuis.)
        for (id, list) in found {
            func rank(_ l: HealthLinks.Link) -> Int {
                l.kind == .auto ? -2 : choices.mainOrder.firstIndex(of: l.activity.id) ?? -1
            }
            let ordered = list.sorted { a, b in
                rank(a) != rank(b) ? rank(a) < rank(b) : a.activity.start < b.activity.start
            }
            if doneByLog.contains(id) {
                links.others[id] = ordered
            } else {
                links.bySession[id] = ordered[0]
                if ordered.count > 1 { links.others[id] = Array(ordered.dropFirst()) }
            }
        }

        // 5. Le reste : activités en plus (sans les petites marches).
        links.extras = list.filter { !$0.isFalseStart }.filter { a in
            !used.contains(a.id) && !(a.kind == "walking" && a.minutes < shortWalkMinutes && choices.kinds[a.id] == nil)
        }
        return links
    }

    /// L'activité est l'enregistrement d'une séance Coach finie à `end` : commencée avant, finie au plus 15 min plus tôt.
    static func covers(_ a: HealthActivity, end: Date) -> Bool {
        end >= a.start && end <= a.end.addingTimeInterval(duplicateMargin)
    }

    /// Séance du plan dont cette activité peut devenir la séance principale : le même jour, d'abord une séance
    /// pas encore faite, sinon une séance déjà faite (plusieurs séances principales le même jour, #236).
    static func replaceable(for activity: HealthActivity, sessions: [PlannedSession], isDone: (String) -> Bool,
                            calendar: Calendar = .current) -> PlannedSession? {
        replaceables(for: activity, sessions: sessions, isDone: isDone, calendar: calendar).first
    }

    /// Escaliers : la séance d'escaliers de la semaine d'abord, puis la séance du jour (au choix, #221).
    static func replaceables(for activity: HealthActivity, sessions: [PlannedSession], isDone: (String) -> Bool,
                             calendar: Calendar = .current) -> [PlannedSession] {
        let sameDay = sessions
            .filter { s in
                // Une séance refaite par le coach ne se remplace pas à son tour.
                guard let d = s.startDate, !s.isCoachCopy else { return false }
                return calendar.isDate(activity.start, inSameDayAs: d)
            }
            .sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
        let today = sameDay.first { !isDone($0.id) } ?? sameDay.first
        // Escaliers faits le jour prévu, ou un autre jour de la semaine (#221) : cette séance, plutôt que de la refaire.
        let stairs = activity.kind == "stairClimbing" ? sameDay.first { !isDone($0.id) && $0.acceptsStairs }
            ?? sessions
                .filter { !isDone($0.id) && !$0.isCoachCopy && isWeekStairs(activity, $0, calendar: calendar) }
                .min { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) } : nil
        guard let stairs else { return today.map { [$0] } ?? [] }
        guard let today, today.id != stairs.id, !isDone(today.id) else { return [stairs] }
        return [stairs, today]
    }

    /// Escaliers faits la même semaine que la séance d'escaliers prévue, un autre jour (#221). Au moins 70 % de sa
    /// durée : plus courts, la séance reste à faire le jour prévu.
    static func isWeekStairs(_ a: HealthActivity, _ s: PlannedSession, calendar: Calendar = .current) -> Bool {
        guard a.kind == "stairClimbing", s.acceptsStairs, let d = s.startDate,
              ReplacementPlanner.isSameSession(a, as: s) else { return false }
        let cal = PlanWeeks.calendar(timeZone: calendar.timeZone)
        return PlanWeeks.start(of: a.start, calendar: cal) == PlanWeeks.start(of: d, calendar: cal)
    }

    // MARK: Migration #236

    /// Ancienne règle (#54, avant #236) : activité d'une autre app, même jour, type compatible, la plus longue,
    /// reliée d'office (ou doublon d'une séance faite dans Coach). Activité → séance.
    static func legacyAutoLinks(sessions: [PlannedSession], activities: [HealthActivity], doneByLog: Set<String>,
                                choices: ActivityChoices, ownBundlePrefix: String?,
                                calendar: Calendar = .current) -> [String: String] {
        let list = activities
            .filter { !$0.isWrittenByCoach(ownBundlePrefix) }
            .sorted { $0.start < $1.start }
        let byId = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var used: Set<String> = []
        var taken: Set<String> = []
        // Séances déjà remplacées par un choix de l'utilisateur : pas de liaison d'office en plus.
        for a in list {
            guard let id = choices.mainFor[a.id], let s = byId[id], !doneByLog.contains(id), !taken.contains(id),
                  let day = s.startDate, calendar.isDate(a.start, inSameDayAs: day) else { continue }
            taken.insert(id)
            used.insert(a.id)
        }
        var result: [String: String] = [:]
        for s in sessions.sorted(by: { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }) {
            guard !taken.contains(s.id), let day = s.startDate else { continue }
            let candidates = list.filter { a in
                !used.contains(a.id) && !choices.detached.contains(a.id) && choices.mainFor[a.id] == nil
                    && calendar.isDate(a.start, inSameDayAs: day)
                    && ActivityCatalog.isCompatible(a.info.family, with: s.type)
            }
            guard let best = candidates.max(by: { $0.durationSec < $1.durationSec }) else { continue }
            used.insert(best.id)
            result[best.id] = s.id
        }
        return result
    }

    /// Choix d'une version précédente (#236) : ce qui était relié d'office le reste, pour qu'aucune séance faite ne
    /// redevienne « à faire » d'elle-même. Retirable ensuite comme les autres. Une seule fois : le marqueur est dans
    /// les réglages (`PlanStore.migrateAutoLinks`), pas dans le fichier qu'une ancienne version peut réécrire.
    static func migrated(_ choices: ActivityChoices, sessions: [PlannedSession], activities: [HealthActivity],
                         doneByLog: Set<String>, ownBundlePrefix: String?,
                         calendar: Calendar = .current) -> ActivityChoices {
        var out = choices
        let legacy = legacyAutoLinks(sessions: sessions, activities: activities, doneByLog: doneByLog,
                                     choices: choices, ownBundlePrefix: ownBundlePrefix, calendar: calendar)
        out.keptAuto.merge(legacy, uniquingKeysWith: { old, _ in old })
        return out
    }
}

// MARK: - Lecture

extension HealthReader {
    /// Séances Santé de la période, avec l'app qui les a enregistrées. Nil si la lecture a échoué
    /// (à distinguer d'une période sans séance : le cache doit alors être gardé).
    func activities(from start: Date, to end: Date) async -> [HealthActivity]? {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let workouts = try? await query.result(for: healthStore) else { return nil }
        return workouts.map { w in
            let distance = w.statistics(for: HKQuantityType(.distanceWalkingRunning))?
                .sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo))
            let hr = w.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: Self.bpm)
            let ascent = (w.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter())
            return HealthActivity(id: w.uuid.uuidString, start: w.startDate, end: w.endDate,
                                  kind: ActivityCatalog.key(for: w.workoutActivityType, minutes: w.duration / 60, ascentM: ascent),
                                  durationSec: w.duration, distanceKm: distance, avgHR: hr,
                                  sourceName: w.sourceRevision.source.name,
                                  sourceBundleId: w.sourceRevision.source.bundleIdentifier, ascentM: ascent)
        }
    }
}

extension HealthActivity {
    /// Renfo ou circuit écrit par Coach : son journal dit déjà tout. Une course menée par Coach (#244) est relue comme
    /// une autre : distance, allure et zones viennent de Santé.
    func isWrittenByCoach(_ prefix: String?) -> Bool {
        kind != "running" && comes(from: prefix)
    }

    func comes(from prefix: String?) -> Bool {
        guard let prefix, !prefix.isEmpty else { return false }
        return sourceBundleId.hasPrefix(prefix)
    }

    /// Course lancée puis coupée tout de suite : pas montrée en plus. Elle reste dans Santé, et reliée
    /// à sa séance si elle en vient (#236).
    var isFalseStart: Bool { kind == "running" && durationSec < 120 }
}
