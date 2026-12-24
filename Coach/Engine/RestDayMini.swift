// RestDayMini.swift — mini-séance de renfo facultative les jours de repos, qui progresse (#205).
// Fonctions pures, une règle = un test (RestDayMiniTests). Règles de départ de l'issue ; valeurs non décidées :
// l'option la plus prudente (consigne du propriétaire du 24/12/2026), notée ici et dans la doc.
//
// - Option du plan (`PlanSettings.restDayMini`), désactivée par défaut.
// - Facultative : jamais une séance du plan (`PlannedSession`), donc jamais comptée comme manquée. Seule une
//   mini-séance faite entre dans l'historique, la progression et la charge.
// - Proposée seulement un jour sans séance du plan ni autre sport. Jamais :
//   la veille ou le lendemain d'un renfo, d'un circuit ou d'un martial cross (mêmes muscles : haut du corps et
//   gainage ; une course ne charge pas ces muscles), ni le lendemain d'un autre sport dur ;
//   le lendemain d'une mini-séance ; plus de 3 par semaine ; si elle prendrait le dernier jour de repos complet
//   de la semaine (lundi → dimanche) ; 3 jours ou moins avant l'épreuve ; récupération du matin en baisse ;
//   douleur signalée ces 3 derniers jours ; fatigue au plafond (charge > 1,3 × l'habitude, ou risque appris
//   à surveiller ou élevé).
// - Contenu : 2 exercices au poids du corps, de deux familles différentes (poussée, tirage, gainage-abdos),
//   3 séries, 60 s de récupération, 2–3 répétitions en réserve. Aucun exercice de jambes. Tractions seulement
//   avec une barre à la maison. Zones à ménager : épaule = ni pompes, ni dips, ni tractions, ni gainage ;
//   poignet = ni pompes ni dips ; dos et hanche = pas de relevés de jambes.
// - Rotation : le couple utilisé il y a le plus longtemps, sans exercice commun avec la dernière fois si
//   possible, jamais le même couple deux fois d'affilée. Moins de 2 couples possibles : pas de mini-séance.
// - Progression (double progression) : facile → +2 répétitions (+10 s en gainage), bien → +1 (+5 s), dur →
//   on garde ; pas de réponse → on garde. Deux « facile » de suite → pas doublé. Deux « dur » de suite → −2
//   répétitions (−10 s), ou la variante d'avant si on est déjà à la base.
//   Faite au plafond (15 répétitions, 8 en tractions et en archer par côté, 45 s en gainage) sans « dur » → variante plus dure, et
//   on repart de la base. Dernière variante : on reste au plafond.
// - Charge : durée × ressenti (comme #115) ; facile 4, bien 5, dur 7, pas de réponse 5.

import Foundation

enum MiniFeeling: String, Codable, Hashable {
    case easy, ok, hard
}

enum MiniFamily: String, Codable, Hashable {
    case push, pull, core
}

/// Une version d'un exercice, avec ses propres consignes et son dosage.
struct MiniVariant: Hashable {
    var name: String
    /// Répétitions par série (ou secondes en gainage) au départ et au plafond.
    var base: Int
    var ceiling: Int
    /// Compté de chaque côté : le temps double.
    var perSide = false
    var animation: String?
    /// Affichées dans « Comment faire ? ».
    var steps: [String]
}

/// Une ligne de progression : un exercice et ses variantes, de la plus facile à la plus dure.
struct MiniTrack: Hashable {
    var id: String
    var family: MiniFamily
    var variants: [MiniVariant]
    /// Variante de la première fois ; les plus faciles servent si elle est trop dure.
    var startLevel = 0
    /// Gainage : la cible est une durée (secondes) ; sinon des répétitions.
    var timed: Bool
    var zones: Set<BodyZone>
    var needsBar: Bool = false

    var stepEasy: Int { timed ? 10 : 2 }
    var stepOk: Int { timed ? 5 : 1 }

    func variant(_ level: Int) -> MiniVariant { variants[min(max(0, level), variants.count - 1)] }
    var start: MiniProgress { MiniProgress(level: startLevel, target: variant(startLevel).base) }

    static let all: [MiniTrack] = [
        MiniTrack(id: "pushup", family: .push, variants: [
            MiniVariant(name: "Pompes inclinées, mains sur un support stable", base: 6, ceiling: 15,
                        steps: ["Mains sur un plan de travail ou une table lourde, plus larges que les épaules.",
                                "Corps droit de la tête aux talons, descends la poitrine vers le bord.",
                                "Pousse jusqu'aux bras tendus, ventre serré."]),
            MiniVariant(name: "Pompes", base: 6, ceiling: 15, animation: "pushup",
                        steps: ["Mains un peu plus larges que les épaules, corps droit.",
                                "Descends la poitrine près du sol, coudes à 45° du corps.",
                                "Pousse jusqu'aux bras tendus, ventre serré."]),
            MiniVariant(name: "Pompes pieds surélevés", base: 6, ceiling: 15,
                        steps: ["Pieds sur une marche ou une chaise calée, mains au sol, corps droit.",
                                "Descends la poitrine près du sol, sans creuser le dos.",
                                "Pousse jusqu'aux bras tendus, ventre serré."]),
            MiniVariant(name: "Pompes archer (par côté)", base: 3, ceiling: 8, perSide: true,
                        steps: ["Mains très écartées, corps droit.",
                                "Descends vers une main, l'autre bras presque tendu.",
                                "Remonte au centre, puis change de côté."]),
        ], startLevel: 1, timed: false, zones: [.shoulder, .wrist]),
        MiniTrack(id: "pullup", family: .pull, variants: [
            MiniVariant(name: "Tractions négatives (descente en 3 s)", base: 3, ceiling: 8,
                        steps: ["Monte menton au-dessus de la barre en t'aidant d'une chaise stable.",
                                "Quitte la chaise et descends en 3 secondes, épaules basses.",
                                "Remonte avec la chaise, sans tirer."]),
            MiniVariant(name: "Tractions", base: 3, ceiling: 8,
                        steps: ["Mains à la largeur des épaules, épaules basses.",
                                "Tire les coudes vers les hanches, menton au-dessus de la barre.",
                                "Contrôle la descente jusqu'aux bras tendus."]),
            MiniVariant(name: "Tractions lentes (descente en 3 s)", base: 3, ceiling: 8,
                        steps: ["Monte menton au-dessus de la barre, sans élan.",
                                "Descends en 3 secondes jusqu'aux bras tendus.",
                                "Garde le ventre serré et les épaules basses."]),
        ], timed: false, zones: [.shoulder], needsBar: true),
        MiniTrack(id: "plank", family: .core, variants: [
            MiniVariant(name: "Gainage planche sur les avant-bras", base: 20, ceiling: 45, animation: "plank",
                        steps: ["Avant-bras au sol, coudes sous les épaules.",
                                "Corps aligné de la tête aux talons, ventre et fessiers serrés.",
                                "Respire calmement sans bouger le bassin."]),
            MiniVariant(name: "Gainage planche, bras levé en alternance", base: 20, ceiling: 45,
                        steps: ["En planche sur les avant-bras, pieds un peu écartés.",
                                "Tends un bras devant toi 2 ou 3 secondes, puis l'autre.",
                                "Ne laisse pas le bassin tourner."]),
            MiniVariant(name: "Gainage planche, bras et jambe opposés levés", base: 20, ceiling: 45,
                        steps: ["En planche sur les avant-bras, pieds un peu écartés.",
                                "Lève un bras et la jambe opposée 2 ou 3 secondes, puis change.",
                                "Le bassin tourne ou le dos se creuse : repose la jambe."]),
        ], timed: true, zones: [.shoulder]),
        MiniTrack(id: "chairDips", family: .push, variants: [
            MiniVariant(name: "Dips sur chaise, jambes fléchies", base: 6, ceiling: 15,
                        steps: ["Chaise stable, calée contre un mur. Mains au bord, doigts vers l'avant, genoux pliés.",
                                "Descends le bassin près de la chaise, sans dépasser l'angle droit aux coudes.",
                                "Pousse jusqu'aux bras tendus. L'avant de l'épaule tire : arrête l'exercice."]),
            MiniVariant(name: "Dips sur chaise, jambes tendues", base: 6, ceiling: 15,
                        steps: ["Chaise stable, calée contre un mur. Mains au bord, jambes tendues, talons au sol.",
                                "Descends le bassin près de la chaise, sans dépasser l'angle droit aux coudes.",
                                "Pousse jusqu'aux bras tendus. L'avant de l'épaule tire : arrête l'exercice."]),
            MiniVariant(name: "Dips sur chaise, jambes tendues, descente en 3 s", base: 6, ceiling: 15,
                        steps: ["Chaise stable, calée contre un mur. Mains au bord, jambes tendues, talons au sol.",
                                "Descends en 3 secondes, sans dépasser l'angle droit aux coudes.",
                                "Pousse jusqu'aux bras tendus. L'avant de l'épaule tire : arrête l'exercice."]),
        ], timed: false, zones: [.shoulder, .wrist]),
        MiniTrack(id: "legRaise", family: .core, variants: [
            MiniVariant(name: "Relevés de genoux, allongé", base: 6, ceiling: 15,
                        steps: ["Allongé sur le dos, bras le long du corps, genoux pliés.",
                                "Ramène les genoux vers la poitrine, bas du dos collé au sol.",
                                "Repose les pieds lentement."]),
            MiniVariant(name: "Relevés de jambes tendues", base: 6, ceiling: 15,
                        steps: ["Allongé sur le dos, bras le long du corps, jambes tendues.",
                                "Monte les jambes à la verticale, bas du dos collé au sol.",
                                "Redescends sans creuser le dos : arrête plus haut s'il le faut."]),
            MiniVariant(name: "Relevés de jambes tendues, descente en 3 s", base: 6, ceiling: 15,
                        steps: ["Allongé sur le dos, bras le long du corps, jambes tendues.",
                                "Monte les jambes à la verticale, bas du dos collé au sol.",
                                "Descends en 3 secondes, sans creuser le dos."]),
        ], timed: false, zones: [.back, .hip]),
    ]

    static func named(_ id: String) -> MiniTrack? { all.first { $0.id == id } }
}

/// Où en est une ligne de progression.
struct MiniProgress: Codable, Hashable {
    /// Variante : 0 = la plus facile.
    var level = 0
    /// Répétitions par série (ou secondes en gainage).
    var target: Int
    /// « Dur » d'affilée.
    var hardStreak = 0
    /// « Facile » d'affilée.
    var easyStreak = 0
}

/// Une mini-séance faite (les mini-séances proposées et pas faites ne sont pas gardées).
struct MiniDone: Codable, Hashable {
    /// "AAAA-MM-JJ".
    var date: String
    /// Lignes de progression faites (`MiniTrack.id`).
    var tracks: [String]
    var minutes: Int
    var feeling: MiniFeeling?
    /// Part des séries faite si elle a été arrêtée avant la fin (nil : tout est fait).
    var doneFraction: Double?
    /// Gêne signalée après (`BodyZone`) : la zone est ménagée `RestDayMini.sparedPainDays` jours.
    var painZone: BodyZone?
    /// Fin réelle, pour reconnaître la même séance enregistrée aussi par une autre app.
    var endedAt: Date?
}

/// Ce que le coach garde des mini-séances, sur l'appareil.
struct MiniMemory: Codable, Hashable {
    var progress: [String: MiniProgress] = [:]
    var history: [MiniDone] = []
}

/// Signaux de fatigue et de douleur du jour.
struct MiniGuards: Equatable {
    var recovery: RecoveryState = .unknown
    /// Douleur ou gêne signalée ces `RestDayMini.painDays` derniers jours.
    var recentPain = false
    /// Charge de la dernière semaine / habitude (`LoadDecision.ratio`).
    var loadRatio: Double?
    var risk: RiskLevel = .normal
}

/// Un autre sport fait (Santé), pour la règle du jour de repos et du lendemain d'un sport dur.
struct MiniOtherSport: Equatable {
    var day: Date
    var hard: Bool
    /// Renfo ou escalade : mêmes muscles que la mini-séance, même sans ressenti.
    var upperBody = false
}

struct MiniProposal: Equatable {
    var date: String
    var exercises: [Exercise]
    var tracks: [String]
    var minutes: Int
    /// Toujours facultative : ne figure pas dans le plan.
    let optional = true
}

enum MiniSkipReason: Equatable {
    case disabled, dayOff, alreadyDone, sessionPlanned, otherSport, hardNeighbour, afterMini, weeklyMax, lastRestDay,
         nearEvent, recovery, pain, fatigue, notEnoughExercises
}

enum MiniDecision: Equatable {
    case proposed(MiniProposal)
    case none(MiniSkipReason)

    var proposal: MiniProposal? {
        if case .proposed(let p) = self { return p }
        return nil
    }
}

enum RestDayMini {
    static let sets = 3
    static let restSec = 60
    static let maxPerWeek = 3
    static let daysBeforeEvent = 3
    static let painDays = FeedbackPlanner.painDays
    /// Zone douloureuse ménagée aussi longtemps que pour les autres séances (#203).
    static let sparedPainDays = Int(IntervalPlanner.painWindowDays)
    static let upperBodyKinds = ExtraActivityPlanner.strengthKinds.union(["climbing"])
    static let fatigueRatio = 1.3

    private static var cal: Calendar { PlanCalendar.calendar }

    private static func sameDay(_ a: Date, _ b: Date) -> Bool { cal.isDate(a, inSameDayAs: b) }

    private static func day(_ string: String) -> Date? { StrictDate.date(string).map { cal.startOfDay(for: $0) } }

    // MARK: Proposition

    /// Mini-séance proposée pour `date`, ou la raison pour laquelle il n'y en a pas.
    static func propose(on date: Date, enabled: Bool, sessions: [PlannedSession], profile: AthleteProfile,
                        guards: MiniGuards, memory: MiniMemory, otherSports: [MiniOtherSport] = [],
                        eventDate: Date? = nil, isDayOff: Bool = false) -> MiniDecision {
        guard enabled else { return .none(.disabled) }
        // Jour libéré par l'utilisateur (« Pas dispo », #232) : rien à proposer.
        if isDayOff { return .none(.dayOff) }
        let today = cal.startOfDay(for: date)
        func plannedOn(_ d: Date) -> [PlannedSession] { sessions.filter { $0.dayStart.map { sameDay($0, d) } ?? false } }
        let miniDays = memory.history.compactMap { day($0.date) }
        guard let yesterday = cal.date(byAdding: .day, value: -1, to: today),
              let tomorrow = cal.date(byAdding: .day, value: 1, to: today) else { return .none(.disabled) }

        if miniDays.contains(where: { sameDay($0, today) }) { return .none(.alreadyDone) }
        if !plannedOn(today).isEmpty { return .none(.sessionPlanned) }
        if otherSports.contains(where: { sameDay($0.day, today) }) { return .none(.otherSport) }
        // Mêmes muscles : tout renfo, circuit ou martial cross (dur par nature) la veille ou le lendemain.
        let neighbours = plannedOn(yesterday) + plannedOn(tomorrow)
        if neighbours.contains(where: { $0.type != .run && $0.countsAsHard }) { return .none(.hardNeighbour) }
        if otherSports.contains(where: { ($0.hard || $0.upperBody) && sameDay($0.day, yesterday) }) { return .none(.hardNeighbour) }
        if miniDays.contains(where: { sameDay($0, yesterday) }) { return .none(.afterMini) }

        let monday = PlanCalendar.monday(of: today)
        let week = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: monday) }
        if miniDays.filter({ d in week.contains { sameDay($0, d) } }).count >= maxPerWeek { return .none(.weeklyMax) }
        let restDays = week.filter { d in
            !sameDay(d, today) && plannedOn(d).isEmpty && !otherSports.contains { sameDay($0.day, d) }
                && !miniDays.contains { sameDay($0, d) }
        }
        if restDays.isEmpty { return .none(.lastRestDay) }

        if let eventDate, let left = cal.dateComponents([.day], from: today, to: cal.startOfDay(for: eventDate)).day,
           left <= daysBeforeEvent { return .none(.nearEvent) }
        if guards.recovery == .low || guards.recovery == .veryLow { return .none(.recovery) }
        if guards.recentPain { return .none(.pain) }
        if (guards.loadRatio ?? 0) > fatigueRatio || guards.risk >= .elevated { return .none(.fatigue) }

        let tracks = available(profile: profile)
        // Un seul couple possible : il reviendrait à chaque fois (jamais deux fois d'affilée) → pas de mini-séance.
        guard couples(tracks).count >= 2 else { return .none(.notEnoughExercises) }
        guard let couple = nextCouple(tracks: tracks, history: memory.history) else { return .none(.notEnoughExercises) }
        let exercises = couple.map { exercise($0, progress: memory.progress[$0.id]) }
        return .proposed(MiniProposal(date: PlanCalendar.string(today), exercises: exercises,
                                      tracks: couple.map(\.id), minutes: minutes(exercises)))
    }

    /// Lignes possibles avec le matériel de la maison et les zones à ménager.
    static func available(profile: AthleteProfile) -> [MiniTrack] {
        MiniTrack.all.filter { t in
            (!t.needsBar || profile.homeEquipment.contains(.pullUpBar)) && t.zones.isDisjoint(with: profile.sparedZones)
        }
    }

    /// Couples de deux familles différentes, dans l'ordre de `MiniTrack.all`.
    static func couples(_ tracks: [MiniTrack]) -> [[MiniTrack]] {
        var out: [[MiniTrack]] = []
        for (i, a) in tracks.enumerated() {
            for b in tracks[(i + 1)...] where a.family != b.family { out.append([a, b]) }
        }
        return out
    }

    /// Le couple suivant : jamais le dernier ; sans exercice commun avec lui si possible ; puis le moins récent.
    static func nextCouple(tracks: [MiniTrack], history: [MiniDone]) -> [MiniTrack]? {
        let all = couples(tracks)
        let done = history.sorted { $0.date < $1.date }
        let last = Set(done.last?.tracks ?? [])
        func lastUse(_ c: [MiniTrack]) -> Int { done.lastIndex { Set($0.tracks) == Set(c.map(\.id)) } ?? -1 }
        let candidates = all.filter { Set($0.map(\.id)) != last }
        return candidates.min { a, b in
            let sa = a.filter { last.contains($0.id) }.count, sb = b.filter { last.contains($0.id) }.count
            if sa != sb { return sa < sb }
            return lastUse(a) < lastUse(b)
        }
    }

    static func exercise(_ track: MiniTrack, progress: MiniProgress?) -> Exercise {
        let p = progress ?? track.start
        let v = track.variant(p.level)
        let target = min(max(v.base, p.target), v.ceiling)
        var e = Exercise(name: v.name, sets: sets, reps: track.timed ? nil : target,
                         durationSec: track.timed ? target : nil, restSec: restSec,
                         notes: track.timed ? "Arrête-toi avant de perdre la position."
                             : "Garde 2 à 3 répétitions en réserve : jamais jusqu'à l'échec.",
                         instructions: v.steps, animation: v.animation)
        // Variante sans animation à elle : pas celle d'une autre version, devinée d'après le nom.
        if v.animation == nil { e.homeVariant = true }
        return e
    }

    /// Durée estimée (minutes) : effort (3 s par répétition) + récupérations + 30 s de passage par exercice.
    static func minutes(_ exercises: [Exercise]) -> Int {
        let sec = exercises.reduce(0) { total, e in
            let n = e.sets ?? sets
            let sides = e.name.contains("par côté") ? 2 : 1
            let work = e.durationSec ?? (e.reps ?? 0) * 3 * sides
            return total + n * work + (n - 1) * (e.restSec ?? restSec) + 30
        }
        return Int((Double(sec) / 60).rounded(.up))
    }

    // MARK: Après la mini-séance

    /// Progression d'une ligne après une mini-séance faite.
    static func after(_ progress: MiniProgress?, track: MiniTrack, feeling: MiniFeeling?) -> MiniProgress {
        var p = progress ?? track.start
        p.level = min(max(0, p.level), track.variants.count - 1)
        let v = track.variant(p.level)
        p.target = min(max(v.base, p.target), v.ceiling)
        switch feeling {
        case .hard:
            p.easyStreak = 0
            p.hardStreak += 1
            guard p.hardStreak >= 2 else { return p }
            p.hardStreak = 0
            if p.target > v.base {
                p.target = max(v.base, p.target - 2 * track.stepOk)
            } else if p.level > 0 {
                // Trop dur même au départ : la variante d'avant, un peu sous son plafond.
                p.level -= 1
                let easier = track.variant(p.level)
                p.target = max(easier.base, easier.ceiling - 4 * track.stepOk)
            }
            return p
        case nil:
            return p
        case .easy, .ok:
            p.hardStreak = 0
            p.easyStreak = feeling == .easy ? p.easyStreak + 1 : 0
            if p.target >= v.ceiling {
                if p.level < track.variants.count - 1 {
                    p.level += 1
                    p.target = track.variant(p.level).base
                    p.easyStreak = 0
                }
                return p
            }
            // Deux « facile » de suite : pas doublé, pour rejoindre vite le vrai niveau.
            let step = feeling == .easy ? track.stepEasy * (p.easyStreak >= 2 ? 2 : 1) : track.stepOk
            p.target = min(v.ceiling, p.target + step)
            return p
        }
    }

    /// Enregistre une mini-séance faite : historique et progression de ses deux lignes.
    static func record(_ done: MiniDone, in memory: MiniMemory) -> MiniMemory {
        var m = memory
        m.history.append(done)
        for id in done.tracks {
            guard let t = MiniTrack.named(id) else { continue }
            // Arrêtée avant la fin : jamais de hausse, seul « dur » compte.
            let feeling = done.doneFraction == nil || done.feeling == .hard ? done.feeling : nil
            m.progress[id] = after(m.progress[id], track: t, feeling: feeling)
        }
        return m
    }

    /// L'activité Santé est-elle une de ces mini-séances ? Écrite par Coach : le renfo du même jour. Par une autre app :
    /// elle recouvre la fin de la mini-séance et reste courte (une longue sortie qui l'engloberait compte à part).
    static func recordedAs(_ a: HealthActivity, history: [MiniDone], own: String?) -> Bool {
        let ours = own.map { !$0.isEmpty && a.sourceBundleId.hasPrefix($0) } ?? false
        return history.contains { d in
            if ours, ExtraActivityPlanner.strengthKinds.contains(a.kind), d.date == Day.key(a.start) { return true }
            guard let end = d.endedAt else { return false }
            return HealthLinking.covers(a, end: end) && a.minutes <= d.minutes + 15
        }
    }

    /// Gêne donnée ou retirée après coup.
    static func hurting(_ date: String, zone: BodyZone?, in memory: MiniMemory) -> MiniMemory {
        rebuilt(memory.history.map { d in
            guard d.date == date else { return d }
            var d = d
            d.painZone = zone
            return d
        })
    }

    private static let painEntryPrefix = "mini-"

    /// Clé (et identifiant) du retour « gêne » d'une mini-séance dans les adaptations du coach.
    static func painKey(_ date: String) -> String { painEntryPrefix + date }
    static func isPainId(_ id: String) -> Bool { id.hasPrefix(painEntryPrefix) }
    static func isPainEntry(_ s: PlannedSession) -> Bool { isPainId(s.id) }

    /// Gêne notée après une mini-séance, comme un retour de séance (#44) : les jours suivants sont allégés pareil.
    static func painEntry(_ m: MiniDone) -> FeedbackEntry? {
        guard let zone = m.painZone, let start = day(m.date) else { return nil }
        let session = PlannedSession(id: painKey(m.date), date: m.date, type: .strength, title: "Mini-séance")
        var log = SessionLog(id: UUID(), sessionId: session.id, completedAt: m.endedAt ?? start, rpe: nil, note: nil,
                             sets: nil, title: session.title, kind: nil)
        log.pain = SessionPain(zone: zone.rawValue, marked: false)
        return FeedbackEntry(session: session, log: log)
    }

    /// Zones gênées signalées après une mini-séance ces `sparedPainDays` derniers jours.
    static func painZones(_ memory: MiniMemory, now: Date) -> Set<BodyZone> {
        Set(memory.history.compactMap { d in
            guard let zone = d.painZone, let date = day(d.date),
                  let days = cal.dateComponents([.day], from: date, to: cal.startOfDay(for: now)).day,
                  (0..<sparedPainDays).contains(days) else { return nil }
            return zone
        })
    }

    /// Part vraiment faite : séries et répétitions (ou secondes) notées, sur celles prévues. nil = tout est fait.
    static func fraction(_ p: MiniProposal, sets done: [SetLog]) -> Double? {
        func amount(_ e: Exercise) -> Int { e.durationSec ?? e.reps ?? 0 }
        let planned = p.exercises.reduce(0.0) { $0 + Double($1.sets ?? sets) }
        guard planned > 0 else { return nil }
        let made = p.exercises.reduce(0.0) { total, e in
            total + done.filter { $0.exercise == e.name }.reduce(0.0) { sum, log in
                let value = log.durationSec ?? log.reps ?? amount(e)
                return sum + min(1, Double(value) / Double(max(1, amount(e))))
            }
        }
        return made < planned - 0.001 ? made / planned : nil
    }

    /// Ressenti donné ou changé après coup : la progression est refaite depuis l'historique.
    static func rated(_ date: String, feeling: MiniFeeling, in memory: MiniMemory) -> MiniMemory {
        rebuilt(memory.history.map { d in
            guard d.date == date else { return d }
            var d = d
            d.feeling = feeling
            return d
        })
    }

    /// Mini-séance retirée (lancée par erreur).
    static func removing(_ date: String, from memory: MiniMemory) -> MiniMemory {
        rebuilt(memory.history.filter { $0.date != date })
    }

    private static func rebuilt(_ history: [MiniDone]) -> MiniMemory {
        history.sorted { $0.date < $1.date }.reduce(MiniMemory()) { record($1, in: $0) }
    }

    /// Séance à suivre sur l'iPhone : jamais ajoutée au plan.
    static let sessionPrefix = "mini-"
    static func session(_ p: MiniProposal) -> PlannedSession {
        PlannedSession(id: sessionPrefix + p.date, date: p.date, time: nil, type: .strength, title: "Mini-séance",
                       notes: nil, run: nil, strength: StrengthWorkout(exercises: p.exercises), circuit: nil,
                       equipment: nil, originalDate: nil, replaces: nil)
    }

    // MARK: Charge

    static func effort(_ feeling: MiniFeeling?) -> Double {
        switch feeling {
        case .easy: return 4
        case .ok, nil: return 5
        case .hard: return 7
        }
    }

    /// Charge d'une mini-séance faite (durée × ressenti, #115), à ajouter aux autres séances.
    static func loadItem(_ done: MiniDone) -> LoadItem? {
        guard let d = day(done.date) else { return nil }
        return LoadItem(date: d, minutes: Double(done.minutes), effort: effort(done.feeling))
    }
}
