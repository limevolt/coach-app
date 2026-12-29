// IntervalPlanner.swift — coach local, progression des intervalles (#168, lot 2, valeurs validées le 08/12/2026,
// précisées après relecture : voir #168). Fonctions pures, une règle = un test (IntervalPlannerTests).
//
// Le plan choisit la famille de la séance (selon la phase : blocs de plusieurs semaines) ; le coach en choisit
// le contenu, séance après séance, d'après la réussite de la précédente de la même famille :
// - Trois familles, chacune une échelle de crans d'environ +10 % d'effort (jusqu'à +25 % tout en bas), un seul
//   réglage à la fois : courts (30 s / 15 s en séries : une répétition de plus), longs (4 × 2 min à 5 × 5 min :
//   30 s d'effort de plus, récupération 2 min), seuil (4 × 4 min à 4 × 10 min, puis récupération plus courte).
//   Longs et seuil allongent l'effort avant d'ajouter une répétition : à 4 répétitions, une de plus ferait +25 %.
// - Dernière séance réussie (toute faite, ressenti ≤ prévu + 1, sans douleur) → un cran au-dessus ; deux crans si
//   la seconde chance de la semaine est active (2 footings au-dessus de la prévision, fatigue sous le plafond) ou si la
//   séance était trop facile (6 ou moins, + 30 % d'effort au plus). Risque à surveiller : un seul cran.
//   Juste (ressenti = prévu + 2, ou pas de retour) → même cran. Ratée (raccourcie, douleur, ressenti ≥ prévu + 3)
//   → un cran en dessous.
// - Hausse bloquée : frein, fatigue, risque élevé, semaine trop chargée, douleur notée sur n'importe quelle séance dans les
//   14 jours, très forte hausse de volume la même semaine (facteur ≥ 1,20 ; un seul cran dès 1,10), dernière
//   séance de la famille il y a plus de 28 jours (plus de 42 jours : un cran en dessous).
// - Sans réussite (juste, ratée, hausse bloquée) : jamais au-dessus de la séance du plan.
// - Semaine voulue légère par le plan (séance prévue sous 90 % de la précédente du plan, ou sous 75 % du dernier
//   cran fait) : la séance du plan reste.
// - Au moins 75 % du temps de course de la semaine en facile (étapes d'effort en zone 3 et plus, et répétitions
//   sans zone, comptées dures) et durée de séance des réglages respectée : le cran redescend, jamais sous le plan.
// - Escaliers et côtes (#230) : même principe, trois familles de plus (escalier long au temps, côtes, montées
//   libres d'un escalier court). Une montée de plus, puis des montées plus longues ; récupération toujours en
//   proportion (le temps de redescendre). Leur plan ne monte presque pas tout seul : « juste » garde le niveau
//   atteint, même au-dessus du plan ; semaine légère = volume de course de la semaine sous 90 % de la précédente.
// - Durée de séance au maximum (#243) : un escalier long réussi dont le cran suivant ne tient plus dans la durée
//   des réglages passe, à temps d'effort égal, à des montées plus longues (4 × 90 s → 3 × 120 s → 2 × 180 s), jamais
//   plus longues qu'une montée complète rapide de l'escalier (80 % de sa montée tranquille). Le niveau atteint reste
//   tant que la séance n'est pas ratée (plus longue montée réussie depuis le dernier échec, sur 28 jours, au même temps
//   d'effort ; escalier de la séance retrouvé par son nom). Plus rien possible : la consigne dit combien de minutes de plus feraient
//   progresser (« Tu es au maximum de tes séances de 30 min ; 15 min de plus te feraient progresser. »).
// - Escaliers en continu (#243) : même principe, une minute de plus par séance réussie (jamais deux, même en forme),
//   dans la durée des réglages, et au plus +25 % de la plus longue séance en continu tenue.
// - Seulement les séances à venir non faites, non touchées par une autre règle, entièrement au temps ; jamais une
//   séance test ni une sortie longue. Échauffement, retour au calme et consignes du plan gardés.

import Foundation

enum IntervalFamily: String, CaseIterable {
    case short, long, threshold
    /// Escalier long, montées au temps (récupération 1,5 × la montée).
    case climbs
    /// Côtes, au temps (récupération 2 × la montée).
    case hills
    /// Escalier court : montées complètes, sans durée fixée (bouton en haut).
    case freeClimbs
    /// Escaliers en continu (fin du plan) : un seul bloc au temps, zone 3 (#243).
    case continuousClimbs

    /// Escaliers ou côtes : zone cardiaque ou montée libre, jamais une allure à plat.
    var isClimb: Bool { self == .climbs || self == .hills || self == .freeClimbs || self == .continuousClimbs }

    /// Séance « Côtes ou escaliers » : la famille se lit dans son dernier bloc (montée puis récupération au temps ;
    /// une montée chronométrée peut le précéder).
    private static func climb(_ s: PlannedSession) -> IntervalFamily? {
        guard let core = s.run?.blocks.last, core.steps.count == 2, core.steps[0].purpose == "work",
              let rest = core.steps[1].goal.seconds, rest > 0 else { return nil }
        if core.steps[0].goal.type == "open" { return .freeClimbs }
        guard let work = core.steps[0].goal.seconds, work > 0 else { return nil }
        return rest / work >= 1.75 ? .hills : .climbs
    }

    /// Escaliers en continu : un bloc d'une seule étape d'effort, au temps.
    private static func continuous(_ s: PlannedSession) -> IntervalFamily? {
        guard let core = s.run?.blocks.last, core.iterations <= 1, core.steps.count == 1, core.steps[0].purpose == "work",
              let sec = core.steps[0].goal.seconds, sec > 0 else { return nil }
        return .continuousClimbs
    }

    /// Famille lue dans le titre de la séance (titres du plan généré, `SessionKind.label`).
    static func of(_ s: PlannedSession) -> IntervalFamily? {
        guard s.type == .run, s.role != .longRun else { return nil }
        let t = s.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        guard !t.contains("test"), !t.contains("longue") else { return nil }
        if s.isHillsOrStairs { return climb(s) }
        if s.isStairs && t.contains("continu") { return continuous(s) }
        if t.contains("intervalles courts") { return .short }
        if t.contains("intervalles longs") { return .long }
        if t.contains("tempo") || t.contains("seuil") { return .threshold }
        return nil
    }

    /// Consigne d'intensité ajoutée à la séance réécrite.
    var advice: String {
        switch self {
        case .short: return "Vite mais régulier sur les 30 s, trot très léger pendant les 15 s."
        case .long: return "Soutenu mais tenable jusqu'à la dernière, trot entre deux."
        case .threshold: return "Allure que tu tiendrais environ une heure : contrôlée, sans finir à bout."
        case .climbs, .hills, .freeClimbs: return "Montées régulières, redescends en marchant."
        case .continuousClimbs: return "Rythme régulier, que tu tiens jusqu'au bout."
        }
    }
}

/// Un cran : `sets` séries de `reps` × (`workSec` d'effort, `restSec` de récupération), `setRestSec` entre séries.
struct IntervalRung: Equatable {
    var sets = 1
    var reps: Int
    var workSec: Double
    var restSec: Double
    var setRestSec: Double = 0
    /// Zone cardiaque de l'effort ; nil pour les efforts trop courts pour que le cœur suive.
    var zone: Int?

    var workMinutes: Double { Double(sets * reps) * workSec / 60 }
    var totalMinutes: Double { (Double(sets * reps) * (workSec + restSec) + Double(sets - 1) * setRestSec) / 60 }

    var label: String {
        func d(_ s: Double) -> String { Durations.label(Int(s)) }
        let base = "\(reps) × \(d(workSec)), \(d(restSec)) de trot"
        return sets > 1 ? "\(sets) séries de \(base) ; \(d(setRestSec)) entre les séries." : base + "."
    }
}

/// Séance d'intervalles faite : son contenu et le retour après séance.
struct IntervalResult: Equatable {
    var date: Date
    var family: IntervalFamily
    var workMinutes: Double
    /// Cran exact de la séance faite, s'il est sur l'échelle.
    var rung: Int? = nil
    var rpe: Int?
    var doneFraction: Double?
    var anyPain: Bool
    /// Zone cardiaque des montées faites (escaliers, côtes) ; nil sinon.
    var zone: Int? = nil
    /// La séance commençait par une montée chronométrée : moins de répétitions, mais pas un niveau plus bas.
    var timedClimb = false
    /// Durée d'une montée (escalier long, au temps), en secondes : montées plus longues à effort égal (#243).
    var climbSec: Double? = nil
}

struct IntervalSignals: Equatable {
    /// Seconde chance active (2 footings au-dessus de la prévision, fatigue sous le plafond) : cran double.
    var formAhead = false
    /// Vitesse qui stagne sur les tests 3 km (#168, C) : cran double aussi, mais seulement après une séance ressentie 8
    /// ou moins et sans dépasser + 30 % de temps d'effort.
    var stalls = false
    /// Frein, fatigue, charge inhabituelle, douleur récente : pas de hausse.
    var noIncrease = false
    /// Un seul cran à la fois (risque à surveiller).
    var singleRung = false
    /// Facteur de volume de course de la semaine (progression) : forte hausse → intensité retenue.
    var volumeFactor: Double = 1
    /// Part du temps de course en effort dur, au plus (réglage « Garde-fous »).
    var hardShare = IntervalPlanner.maxHardShare
    /// Durée maximale d'une séance (réglages), en minutes.
    var sessionMinutes: Double? = nil
    /// Escaliers du profil : celui de la séance (retrouvé par son nom dans la consigne) borne les montées plus
    /// longues (#243). Escalier inconnu : pas de montées plus longues.
    var staircases: [Staircase] = []
}

enum IntervalPlanner {
    static var expectedEffort: Int { SessionRole.quality.expectedEffort }
    static let maxHardShare = 0.25           // ≥ 75 % du temps de course en facile
    static let painWindowDays = 14.0
    static let staleDays = 28.0              // plus de hausse (21 jusqu'au 28/12/2026 : un test et une semaine légère y suffisaient)
    static let veryStaleDays = 42.0          // un cran en dessous
    static let singleRungFactor = 1.10       // forte hausse de volume : un seul cran
    static let noRiseFactor = 1.20           // très forte hausse de volume : pas de hausse
    static let lightPlanRatio = 0.75         // sous 75 % du dernier cran fait : semaine légère
    static let lighterThanPreviousRatio = 0.90
    static let upNote = "Intervalles montés par le coach (séance précédente réussie)"
    static let sameNote = "Intervalles ajustés par le coach (à ton niveau)"
    static let downNote = "Intervalles allégés par le coach (à ton niveau)"
    /// Montées au maximum de la durée de séance des réglages : seule la consigne change (#243).
    static let maxNote = "Au maximum de ta durée de séance"
    static let notes: Set<String> = [upNote, sameNote, downNote, maxNote]

    static func ladder(_ f: IntervalFamily) -> [IntervalRung] {
        switch f {
        case .short:
            return [(2, 6), (2, 7), (2, 8), (2, 9), (2, 10), (2, 11), (2, 12), (3, 9), (3, 10), (3, 11), (3, 12), (3, 13), (4, 11), (4, 12)]
                .map { IntervalRung(sets: $0.0, reps: $0.1, workSec: 30, restSec: 15, setRestSec: 180, zone: nil) }
        case .long:
            return [(4, 120), (4, 150), (4, 180), (4, 210), (4, 240), (4, 270), (4, 300), (5, 270), (5, 300)]
                .map { IntervalRung(reps: $0.0, workSec: Double($0.1), restSec: 120, zone: 4) }
        case .threshold:
            return [(4, 240, 60), (4, 270, 60), (4, 300, 60), (4, 360, 60), (4, 420, 60), (4, 480, 90), (4, 540, 90),
                    (4, 600, 90), (4, 600, 60)]
                .map { IntervalRung(reps: $0.0, workSec: Double($0.1), restSec: Double($0.2), zone: 4) }
        case .climbs:
            // 6 × 60 s puis 4 × 90 s : même temps d'effort et même durée de séance, mais des montées plus longues.
            return [(4, 60), (5, 60), (6, 60), (4, 90), (5, 90), (6, 90), (7, 90), (8, 90), (9, 90), (10, 90)]
                .map { IntervalRung(reps: $0.0, workSec: Double($0.1), restSec: Double($0.1) * 1.5, zone: 4) }
        case .hills:
            return [(6, 30), (7, 30), (8, 30), (10, 30), (5, 60), (6, 60), (7, 60), (8, 60), (9, 60), (10, 60)]
                .map { IntervalRung(reps: $0.0, workSec: Double($0.1), restSec: Double($0.1) * 2, zone: 4) }
        case .freeClimbs:
            return freeLadder(restSec: 60)
        case .continuousClimbs:
            // Une minute de plus par cran (≤ +20 % dès 5 min, moins de 10 % au-delà de 10 min).
            return (5...60).map { IntervalRung(reps: 1, workSec: Double($0 * 60), restSec: 0, zone: 3) }
        }
    }

    /// Montées libres : une montée de plus par cran. La montée rapide dure environ 70 % de la descente (#47).
    static let freeClimbShare = 0.7
    static let freeClimbReps = 3...20
    private static func freeLadder(restSec: Double) -> [IntervalRung] {
        freeClimbReps.map { IntervalRung(reps: $0, workSec: restSec * freeClimbShare, restSec: restSec, zone: nil) }
    }

    /// Échelle de la séance : pour les montées libres, la durée d'une montée vient de l'escalier.
    static func ladder(_ f: IntervalFamily, for s: PlannedSession) -> [IntervalRung] {
        if f == .freeClimbs, let rest = s.run?.blocks.last?.steps.last?.goal.seconds { return freeLadder(restSec: rest) }
        // Côtes de 45 s (zone 5, après la phase de base) : une montée de plus, même durée d'effort.
        if f == .hills, s.run?.blocks.last?.steps.first?.goal.seconds == 45 {
            return (5...16).map { IntervalRung(reps: $0, workSec: 45, restSec: 90, zone: 5) }
        }
        return ladder(f)
    }

    /// Temps d'effort dur au plus sur des montées (#47) : 10 min en zone 4 (phase de base), 18 min ensuite. Jamais
    /// moins que la séance du plan.
    static let climbBaseMinutes = 10.5, climbMaxMinutes = 18.0
    static func climbCap(_ s: PlannedSession) -> Double {
        // Escaliers en continu (zone 3) : seulement la durée de séance des réglages et la part de temps facile.
        if IntervalFamily.of(s) == .continuousClimbs { return .infinity }
        return climbZone(of: s) == 5 ? climbMaxMinutes : max(climbBaseMinutes, workMinutes(of: s) ?? 0)
    }

    /// Zone cardiaque des montées (nil : montée libre, ou pas une séance de montées).
    static func climbZone(of s: PlannedSession) -> Int? {
        guard let f = IntervalFamily.of(s), f.isClimb else { return nil }
        return s.run?.blocks.last?.steps.first?.alert?.zone
    }

    /// Montées : volume de course prévu cette semaine sous 90 % de celui de la semaine d'avant (semaine allégée,
    /// affûtage). La semaine d'avant, une course allongée par la progression compte pour sa durée d'origine ; cette
    /// semaine, sa durée réelle (sinon une semaine allongée paraîtrait légère).
    private static func isLighterWeek(_ sessions: [PlannedSession], week: DateInterval) -> Bool {
        let before = DateInterval(start: week.start.addingTimeInterval(-7 * 86_400), end: week.start)
        func runs(_ w: DateInterval) -> [PlannedSession] {
            sessions.filter { s in s.type == .run && (s.dayStart.map { $0 >= w.start && $0 < w.end } ?? false) }
        }
        let previous = runs(before).reduce(0.0) { $0 + LoadPlanner.plannedRunMinutes(of: $1) }
        let current = runs(week).reduce(0.0) { $0 + max(LoadPlanner.minutes(of: $1), LoadPlanner.plannedRunMinutes(of: $1)) }
        return previous > 0 && current < previous * lighterThanPreviousRatio
    }

    /// Temps d'effort (étapes « work », répétitions comprises), en minutes ; nil si une étape d'effort n'est pas
    /// au temps (séance au km : le coach n'y touche pas).
    static func workMinutes(of s: PlannedSession) -> Double? {
        guard let run = s.run else { return nil }
        if let f = IntervalFamily.of(s), f.isClimb, let core = run.blocks.last {
            let sec = core.steps[0].goal.seconds
                ?? (core.steps.count > 1 ? core.steps[1].goal.seconds ?? 0 : 0) * freeClimbShare
            return Double(max(1, core.iterations)) * sec / 60
        }
        var total = 0.0
        for b in run.blocks {
            for step in b.steps where step.purpose == "work" {
                guard let sec = step.goal.seconds else { return nil }
                total += Double(max(1, b.iterations)) * sec / 60
            }
        }
        return total
    }

    /// Minutes d'effort dures (zone 3 et plus, ou répétitions sans zone) : pour la règle des 75 % en facile. Une
    /// étape au km compte pour sa durée estimée, comme dans `LoadPlanner.minutes`.
    static func hardMinutes(of session: PlannedSession) -> Double {
        let s = SessionDuration.isAdapted(session) ? SessionDuration.withoutFiller(session) : session
        // Version tonique (#203) : 1 à 2 min d'accélérations, un footing facile pour tout le coach.
        guard s.type == .run, let run = s.run, !SessionDuration.isTonic(s) else { return 0 }
        func minutes(_ g: StepGoal) -> Double {
            if let sec = g.seconds { return sec / 60 }
            if g.type == "distance", let v = g.value { return (g.unit == "m" ? v / 1000 : v) * LoadPlanner.estimatePaceMinPerKm }
            return 0
        }
        // Montées : la montée chronométrée d'avant (libre) compte aussi.
        if let f = IntervalFamily.of(s), f.isClimb {
            return (workMinutes(of: s) ?? 0) + run.blocks.dropLast().reduce(0) { $0 + timedClimbMinutes($1).work }
        }
        return run.blocks.reduce(0) { total, b in
            total + Double(max(1, b.iterations)) * b.steps.filter { step in
                // Allure cible : dure en répétitions (intervalles recalés par le test, #168), pas sur un footing.
                step.purpose == "work" && ((step.alert?.zone ?? 0) >= 3
                    || ((step.alert == nil || step.alert?.type == "pace") && b.iterations > 1)
                    || (step.alert == nil && s.hasRunTestContent))
            }.reduce(0) { $0 + minutes($1.goal) }
        }
    }

    /// Montée complète chronométrée placée avant les répétitions : ≈ 80 % du temps de la descente (#47).
    private static func timedClimbMinutes(_ b: RunBlock) -> (work: Double, total: Double) {
        let rest = b.steps.compactMap(\.goal.seconds).reduce(0, +) / 60
        let work = b.steps.contains { $0.goal.type == "open" } ? rest * 0.8 : 0
        return (work, work + rest)
    }

    /// Le coach peut-il réécrire la séance ? Tout au temps ; pour des montées, échauffement et retour au calme.
    static func canRewrite(_ s: PlannedSession, family f: IntervalFamily) -> Bool {
        guard f.isClimb else { return isFullyTimed(s) }
        return [s.run?.warmup, s.run?.cooldown].compactMap { $0 }.allSatisfy { $0.goal.seconds != nil }
    }

    /// Toutes les étapes au temps (échauffement, récupérations, retour au calme compris).
    static func isFullyTimed(_ s: PlannedSession) -> Bool {
        guard let run = s.run else { return false }
        let steps = [run.warmup, run.cooldown].compactMap { $0 } + run.blocks.flatMap(\.steps)
        return steps.allSatisfy { $0.goal.seconds != nil }
    }

    /// Minutes hors répétitions (échauffement et retour au calme).
    static func overheadMinutes(of s: PlannedSession) -> Double {
        let base = [s.run?.warmup, s.run?.cooldown].compactMap { $0?.goal.seconds }.reduce(0, +) / 60
        guard let f = IntervalFamily.of(s), f.isClimb, let run = s.run else { return base }
        return base + run.blocks.dropLast().reduce(0) { $0 + timedClimbMinutes($1).total }
    }

    /// Cran exact du contenu de la séance (mêmes séries, répétitions, durées et récupération), s'il est sur l'échelle.
    static func exactRung(_ f: IntervalFamily, of s: PlannedSession) -> Int? {
        guard let run = s.run else { return nil }
        if f == .continuousClimbs {
            guard let core = run.blocks.last, core.steps.count == 1 else { return nil }
            return ladder(f).firstIndex { $0.workSec == core.steps[0].goal.seconds }
        }
        if f.isClimb {
            guard let core = run.blocks.last, core.steps.count == 2 else { return nil }
            return ladder(f, for: s).firstIndex { r in
                r.reps == core.iterations && (f == .freeClimbs || r.workSec == core.steps[0].goal.seconds)
            }
        }
        let repeated = run.blocks.filter { $0.steps.contains { $0.purpose == "work" } }
        guard let first = repeated.first, first.steps.count == 2, first.steps[0].purpose == "work",
              let work = first.steps[0].goal.seconds, let rest = first.steps[1].goal.seconds,
              repeated.allSatisfy({ $0.iterations == first.iterations && $0.steps.map(\.goal.seconds) == first.steps.map(\.goal.seconds) })
        else { return nil }
        return ladder(f).firstIndex { r in
            r.sets == repeated.count && r.reps == first.iterations && r.workSec == work && r.restSec == rest
        }
    }

    /// Cran le plus haut dont l'effort ne dépasse pas `workMinutes` (de plus de 5 %).
    static func rungIndex(_ f: IntervalFamily, workMinutes: Double) -> Int {
        let l = ladder(f)
        return l.indices.last { l[$0].workMinutes <= workMinutes * 1.05 } ?? 0
    }

    /// Séance faite lue par les intervalles : seules comptent les séances au contenu du plan ou des intervalles (une
    /// séance allégée par une autre règle n'est pas un niveau atteint). Une séance raccourcie par l'utilisateur
    /// (« Adapter », #1) n'est ni un niveau atteint ni un échec (#203) : elle ne compte pas.
    static func historyResult(_ done: PlannedSession, date: Date, log: SessionLog?) -> IntervalResult? {
        // Adaptée à une durée plus longue : le footing ajouté n'est pas un effort d'intervalles (#203).
        let s = SessionDuration.isAdapted(done) ? SessionDuration.withoutFiller(done) : done
        guard s.coachNote == nil || notes.contains(s.coachNote ?? "") || Recovery.notes.contains(s.coachNote ?? "")
                || s.coachNote == RunTest.paceNote,
              !SessionDuration.isShortened(s),
              let f = IntervalFamily.of(s),
              let work = workMinutes(of: s), work > 0 else { return nil }
        return IntervalResult(date: date, family: f, workMinutes: work, rung: exactRung(f, of: s),
                              rpe: log?.rpe, doneFraction: log?.doneFraction, anyPain: log?.pain != nil,
                              zone: climbZone(of: s),
                              timedClimb: f.isClimb && (s.run?.blocks.count ?? 1) > 1,
                              climbSec: f == .climbs ? s.run?.blocks.last?.steps.first?.goal.seconds : nil)
    }

    enum Outcome { case success, same, failure }

    static func outcome(_ r: IntervalResult) -> Outcome {
        if (r.doneFraction ?? 1) < 1 || r.anyPain { return .failure }
        guard let rpe = r.rpe else { return .same }
        if rpe >= expectedEffort + 3 { return .failure }
        if rpe >= expectedEffort + 2 { return .same }
        return .success
    }

    /// Cran voulu pour la prochaine séance d'une famille, et s'il monte (nil : pas encore de séance de la famille).
    static func nextRung(_ f: IntervalFamily, history: [IntervalResult], signals: IntervalSignals,
                         now: Date) -> (index: Int, rises: Bool)? {
        guard let last = history.filter({ $0.family == f && $0.date < now }).max(by: { $0.date < $1.date }) else { return nil }
        func level(_ r: IntervalResult) -> Int { r.rung ?? rungIndex(f, workMinutes: r.workMinutes) }
        let current = level(last)
        let age = now.timeIntervalSince(last.date) / 86_400
        if age > veryStaleDays { return (max(0, current - 1), false) }
        let blocked = signals.noIncrease || age > staleDays || signals.volumeFactor >= noRiseFactor
        let rungs = ladder(f)
        // Séance réussie sous le niveau déjà tenu depuis le dernier échec, sur 28 jours (semaine légère, 28/12/2026) : on
        // retrouve ce niveau, sans cran de plus. Avant, une semaine de récupération effaçait la progression.
        if outcome(last) == .success, !blocked {
            let past = history.filter { $0.family == f && $0.date < now && now.timeIntervalSince($0.date) / 86_400 <= staleDays }
            let failure = past.filter { outcome($0) == .failure }.map(\.date).max()
            let held = past.filter { r in outcome(r) == .success && (failure.map { r.date > $0 } ?? true) }.map(level).max() ?? current
            // Un seul cran permis (risque, volume en hausse) : ce niveau, mais jamais au-dessus de la séance du plan.
            if held > current + 1 { return (held, !signals.singleRung && signals.volumeFactor < singleRungFactor) }
        }
        // Séance trop facile (ressentie 6 ou moins, 28/12/2026) ou vitesse qui stagne : deux crans, + 30 % d'effort au plus.
        let effort = last.rpe ?? 10
        let pushes = signals.formAhead || ((effort <= easyMaxEffort || (signals.stalls && effort <= stallMaxEffort))
            && current + 2 < rungs.count && rungs[current + 2].workMinutes <= rungs[current].workMinutes * climbDoubleRise)
        let step: Int
        switch outcome(last) {
        case .failure: step = -1
        case .same: step = 0
        case .success: step = blocked ? 0 : (pushes && !signals.singleRung && signals.volumeFactor < singleRungFactor ? 2 : 1)
        }
        return (min(rungs.count - 1, max(0, current + step)), step > 0)
    }

    /// Montées : 28 jours au lieu de 21. En développement, les escaliers reviennent toutes les 2 à 3 semaines.
    static let climbStaleDays = 28.0
    /// Deux crans d'un coup seulement si l'effort total ne monte pas de plus de 30 % (les descentes chargent les jambes).
    static let climbDoubleRise = 1.30
    /// Vitesse qui stagne : ressenti au plus pour un cran double.
    static let stallMaxEffort = 8
    /// Séance d'intervalles trop facile : cran double.
    static let easyMaxEffort = 6

    struct ClimbLevel: Equatable {
        var index: Int
        /// Meilleur niveau tenu récemment.
        var best: Int
        /// Hausse interdite : la séance du plan au plus.
        var held: Bool
        /// Dernière séance réussie : jamais sous la séance du plan.
        var succeeded: Bool
    }

    /// Niveau voulu pour les prochaines montées (nil : pas encore de séance de la même famille et de la même zone ;
    /// quand le plan passe à une zone plus haute, l'intensité monte donc seule, au contenu du plan).
    /// Le niveau est le meilleur tenu depuis le dernier échec, sur 28 jours : une semaine retenue ou une séance
    /// raccourcie par une montée chronométrée ne l'efface pas.
    static func climbLevel(_ f: IntervalFamily, for s: PlannedSession, history: [IntervalResult], signals: IntervalSignals,
                           now: Date) -> ClimbLevel? {
        let zone = climbZone(of: s)
        let results = history.filter { $0.family == f && $0.zone == zone && $0.date < now }.sorted { $0.date < $1.date }
        guard let last = results.last else { return nil }
        let rungs = ladder(f, for: s)
        func level(_ r: IntervalResult) -> Int {
            let i = r.rung ?? rungs.indices.last(where: { rungs[$0].workMinutes <= r.workMinutes * 1.05 }) ?? 0
            return min(i, rungs.count - 1)
        }
        func age(_ r: IntervalResult) -> Double { now.timeIntervalSince(r.date) / 86_400 }
        let held = signals.noIncrease || signals.volumeFactor >= noRiseFactor || age(last) > climbStaleDays
        if age(last) > veryStaleDays {
            let i = max(0, level(last) - 1)
            return ClimbLevel(index: i, best: i, held: true, succeeded: false)
        }
        let failure = results.last(where: { outcome($0) == .failure })
        // Séances tenues dans les 28 derniers jours.
        func bestHeld(_ list: [IntervalResult]) -> Int? {
            list.filter { age($0) <= climbStaleDays }.map(level).max()
        }
        if outcome(last) == .failure {
            // Séance avec montée chronométrée : l'échec se compte depuis le niveau d'avant, pas depuis son contenu.
            let from = last.timedClimb ? max(level(last), bestHeld(results.dropLast()) ?? 0) : level(last)
            let i = max(0, from - 1)
            return ClimbLevel(index: i, best: i, held: held, succeeded: false)
        }
        let best = bestHeld(results.filter { r in failure.map { r.date > $0.date } ?? true }) ?? level(last)
        // Ressentie très dure (« Max ») : on reste à son contenu, pas au meilleur niveau d'avant.
        if outcome(last) == .same, last.rpe != nil, !last.timedClimb {
            return ClimbLevel(index: level(last), best: level(last), held: held, succeeded: false)
        }
        guard outcome(last) == .success, !held else {
            return ClimbLevel(index: best, best: best, held: held, succeeded: outcome(last) == .success)
        }
        // Séance faite sous le niveau (semaine retenue) : on retrouve d'abord le niveau, sans cran de plus.
        guard last.timedClimb || level(last) >= best else {
            return ClimbLevel(index: best, best: best, held: false, succeeded: true)
        }
        var target = min(rungs.count - 1, best + 1)
        // Escaliers en continu : une minute de plus au plus, même en forme (#243).
        let effort = last.rpe ?? 10
        let pushes = signals.formAhead || effort <= easyMaxEffort || (signals.stalls && effort <= stallMaxEffort)
        if f != .continuousClimbs, pushes, !signals.singleRung && signals.volumeFactor < singleRungFactor, best + 2 < rungs.count,
           rungs[best + 2].workMinutes <= rungs[best].workMinutes * climbDoubleRise { target = best + 2 }
        return ClimbLevel(index: target, best: best, held: false, succeeded: true)
    }

    /// Montées réécrites : seul le bloc de répétitions change (la zone et la montée chronométrée restent), et le
    /// nombre de montées de la consigne suit.
    private static func rewrittenClimbs(_ s: PlannedSession, family f: IntervalFamily, rung r: IntervalRung,
                                        note: String) -> PlannedSession {
        if f == .continuousClimbs { return rewrittenContinuous(s, rung: r, note: note) }
        guard var run = s.run, var core = run.blocks.last, core.steps.count == 2 else { return s }
        var copy = s
        core.iterations = r.reps
        if f != .freeClimbs {
            core.steps[0].goal = StepGoal(type: "time", value: r.workSec, unit: "s")
            core.steps[1].goal = StepGoal(type: "time", value: r.restSec, unit: "s")
        }
        run.blocks[run.blocks.count - 1] = core
        copy.run = run
        let (pattern, text) = f == .freeClimbs
            ? ("\\d+ (?=montées rapides|répétitions)", "\(r.reps) ")
            : ("\\d+ × \\d+ s", "\(r.reps) × \(Int(r.workSec)) s")
        if let notes = s.notes, let range = notes.range(of: pattern, options: .regularExpression) {
            copy.notes = notes.replacingCharacters(in: range, with: text)
        } else {
            let label = f == .freeClimbs ? "\(r.reps) montées." : text + " de montée."
            copy.notes = [label + " " + f.advice, s.notes].compactMap { $0 }.joined(separator: "\n")
        }
        copy.coachNote = note
        return copy
    }

    /// Escaliers en continu réécrits : seule la durée du bloc continu change ; la consigne commence par cette durée.
    private static func rewrittenContinuous(_ s: PlannedSession, rung r: IntervalRung, note: String) -> PlannedSession {
        guard var run = s.run, var core = run.blocks.last, core.steps.count == 1 else { return s }
        var copy = s
        core.steps[0].goal = StepGoal(type: "time", value: r.workSec / 60, unit: "min")
        run.blocks[run.blocks.count - 1] = core
        copy.run = run
        let label = "\(Int(r.workMinutes)) min d'escaliers en continu."
        let pattern = "^\\d+ min d'escaliers en continu\\."
        if let notes = s.notes, let range = notes.range(of: pattern, options: .regularExpression) {
            copy.notes = notes.replacingCharacters(in: range, with: label)
        } else {
            copy.notes = [label, s.notes].compactMap { $0 }.joined(separator: " ")
        }
        copy.coachNote = note
        return copy
    }

    // MARK: Durée de séance au maximum (#243)

    /// Escaliers en continu : au plus +25 % de la plus longue séance tenue tant qu'une durée n'a pas été tenue.
    static let continuousSafeRise = 1.25

    /// Durée maximale des prochains escaliers en continu, en minutes : +25 % de la plus longue séance en continu
    /// tenue (faite jusqu'au bout, sans douleur ni effort trop dur). Aucune : pas de limite ici.
    static func continuousSafeMax(_ history: [IntervalResult], now: Date) -> Double {
        history.filter { $0.family == .continuousClimbs && $0.date < now && outcome($0) != .failure }
            .map(\.workMinutes).max().map { $0 * continuousSafeRise } ?? .infinity
    }

    /// Escalier de la séance : son nom ouvre une ligne de la consigne (« Grand escalier : … ») ou suit « Escaliers en continu »
    /// (« Escaliers en continu (Grand escalier) »). Le nom le plus long l'emporte si plusieurs correspondent ; deux escaliers
    /// du même nom : le plus court, par prudence (montées jamais plus longues que l'escalier).
    static func staircase(of s: PlannedSession, in staircases: [Staircase]) -> Staircase? {
        guard let notes = s.notes else { return nil }
        let lines = notes.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        let matches = staircases.filter { st in
            // Nom tel qu'écrit dans la consigne, ou sans ses espaces autour.
            let names = Set([st.name, st.name.trimmingCharacters(in: .whitespaces)]).filter { !$0.isEmpty }
            return st.isValid && names.contains { name in
                lines.contains { $0.hasPrefix(name + " :") } || notes.contains("(\(name))")
            }
        }
        let longest = matches.map { $0.name.trimmingCharacters(in: .whitespaces).count }.max()
        return matches.filter { $0.name.trimmingCharacters(in: .whitespaces).count == longest }
            .min { ($0.estimatedClimbSec ?? .max) < ($1.estimatedClimbSec ?? .max) }
    }

    /// Montée tranquille complète de l'escalier de la séance, en secondes (nil : escalier inconnu).
    static func fullClimbSec(of s: PlannedSession, signals: IntervalSignals) -> Double? {
        staircase(of: s, in: signals.staircases)?.estimatedClimbSec.map(Double.init)
    }

    /// Montées plus longues, à temps d'effort égal (valeurs de #243).
    static let longerClimbSecs: [Double] = [120, 180]
    /// Montée complète rapide ≈ 80 % de la montée tranquille (comme la montée chronométrée, #47).
    static let fastClimbShare = 0.8

    /// Escalier long au cran `base` : la même chose en montées de `sec` secondes (même temps d'effort, même durée),
    /// ou nil si le temps d'effort ne se partage pas en au moins 2 montées de cette durée.
    static func longerClimbs(_ base: IntervalRung, sec: Double) -> IntervalRung? {
        let work = Double(base.reps) * base.workSec
        let reps = (work / sec).rounded()
        guard sec > base.workSec, reps >= 2, abs(reps * sec - work) < 1 else { return nil }
        return IntervalRung(reps: Int(reps), workSec: sec, restSec: sec * 1.5, zone: base.zone)
    }

    /// Plus longue montée réussie au temps d'effort de `rung` (escalier long, même zone), depuis le dernier échec et
    /// sur 28 jours, comme le niveau des montées (`climbLevel`) : une semaine de montée chronométrée ou une semaine
    /// allégée ne l'efface pas. 0 : aucune à ce temps d'effort. nil : dernière séance ratée (pas de montées plus
    /// longues).
    static func longestClimbSec(_ history: [IntervalResult], for s: PlannedSession, rung: IntervalRung, now: Date) -> Double? {
        let results = history.filter { $0.family == .climbs && $0.zone == climbZone(of: s) && $0.date < now }
            .sorted { $0.date < $1.date }
        guard let last = results.last, outcome(last) != .failure else { return nil }
        let failure = results.last { outcome($0) == .failure }
        return results.filter { r in
            (failure.map { r.date > $0.date } ?? true) && now.timeIntervalSince(r.date) / 86_400 <= climbStaleDays
                && abs(r.workMinutes - rung.workMinutes) < 0.05
        }.compactMap(\.climbSec).max() ?? 0
    }

    /// Minutes à ajouter à la durée de séance des réglages pour que `next` y tienne (prochaine durée proposée par
    /// les réglages), nil si aucune ne suffit. Échauffement et retour au calme comme le plan généré.
    static func extraMinutes(for next: IntervalRung, session s: PlannedSession, limit: Double) -> Int? {
        let warmCool = [s.run?.warmup, s.run?.cooldown].compactMap { $0?.goal.seconds }.reduce(0, +) / 60
        let fixed = overheadMinutes(of: s) - warmCool
        for c in PlanSettings.sessionMinuteChoices where Double(c) > limit {
            let (w, cool) = SessionBuilder.warmCool(minutes: c)
            if fixed + w + cool + next.totalMinutes <= Double(c) { return c - Int(limit) }
        }
        return nil
    }

    /// Phrase de la consigne quand la durée de séance empêche de progresser.
    static func maxMessage(limit: Double, extra: Int?) -> String {
        let base = "Tu es au maximum de tes séances de \(Int(limit)) min"
        return extra.map { base + " ; \($0) min de plus te feraient progresser." } ?? base + "."
    }

    /// La séance réécrite au cran donné : échauffement, retour au calme et consignes du plan gardés.
    static func rewritten(_ s: PlannedSession, family f: IntervalFamily, rung r: IntervalRung, note: String) -> PlannedSession {
        if f.isClimb { return rewrittenClimbs(s, family: f, rung: r, note: note) }
        var copy = s
        func step(_ sec: Double, _ purpose: String, zone: Int?) -> RunStep {
            RunStep(purpose: purpose, goal: StepGoal(type: "time", value: sec, unit: "s"),
                    alert: zone.map { StepAlert(type: "hrZone", zone: $0, min: nil, max: nil) })
        }
        var blocks: [RunBlock] = []
        for set in 0..<r.sets {
            blocks.append(RunBlock(iterations: r.reps, steps: [step(r.workSec, "work", zone: r.zone), step(r.restSec, "recovery", zone: nil)]))
            if set < r.sets - 1 { blocks.append(RunBlock(iterations: 1, steps: [step(r.setRestSec, "recovery", zone: nil)])) }
        }
        copy.run = RunWorkout(location: s.run?.location, warmup: s.run?.warmup, blocks: blocks, cooldown: s.run?.cooldown)
        copy.notes = [r.label + " " + f.advice, s.notes].compactMap { $0 }.joined(separator: "\n")
        copy.coachNote = note
        return copy
    }

    /// Séances d'intervalles à venir de la semaine, réécrites (id → nouvelle version). `sessions` : le plan avec les
    /// changements déjà décidés par les autres règles.
    /// `capped` : courses raccourcies par le plafond de la plus longue sortie, pour la part de course facile seulement.
    static func adjusted(sessions: [PlannedSession], capped: [String: PlannedSession] = [:], history: [IntervalResult], signals: IntervalSignals,
                         isDone: (String) -> Bool, declined: Set<String>, week: DateInterval, firstDay: Date,
                         untouchable: Set<String>, dropped: [PlannedSession] = [],
                         now: Date) -> [String: PlannedSession] {
        func inWeek(_ s: PlannedSession) -> Bool { s.dayStart.map { $0 >= week.start && $0 < week.end } ?? false }
        func start(_ s: PlannedSession) -> Date { s.startDate ?? .distantPast }
        let weekSessions = sessions.filter(inWeek)
        let real = weekSessions.map { IntervalFamily.of($0) == nil ? capped[$0.id] ?? $0 : $0 }
        var runMinutes = real.filter { $0.type == .run }.reduce(0) { $0 + LoadPlanner.minutes(of: $1) }
        var hard = real.reduce(0) { $0 + hardMinutes(of: $1) }
        var changed: [String: PlannedSession] = [:]
        let upcoming = weekSessions.filter { s in
            guard let day = s.dayStart, day >= firstDay, !isDone(s.id), !declined.contains(s.id),
                  !untouchable.contains(s.id), !s.isGenerated, s.coachNote == nil,
                  !SessionDuration.isAdapted(s) else { return false }  // durée choisie par l'utilisateur (#203)
            return IntervalFamily.of(s) != nil
        }.sorted { start($0) < start($1) }
        for s in upcoming {
            guard let f = IntervalFamily.of(s), canRewrite(s, family: f), let planned = workMinutes(of: s), planned > 0 else { continue }
            let climb = f.isClimb ? climbLevel(f, for: s, history: history, signals: signals, now: now) : nil
            let interval = f.isClimb ? nil : nextRung(f, history: history, signals: signals, now: now)
            guard let wanted = climb?.index ?? interval?.index else { continue }
            // Semaine voulue légère par le plan (récupération, affûtage) : la séance du plan reste.
            let lastDone = history.filter { $0.family == f }.max { $0.date < $1.date }?.workMinutes ?? 0
            // Toutes les familles (28/12/2026) : à la 2e semaine d'affûtage, la séance d'avant est déjà légère et ne suffit
            // pas à reconnaître une semaine légère.
            if isLighterWeek(CircuitPlanner.counting(dropped, in: sessions), week: week) { continue }
            if !f.isClimb, planned < lastDone * lightPlanRatio { continue }
            let previousPlanned = sessions.filter { p in IntervalFamily.of(p) == f && p.coachNote == nil && start(p) < start(s) }
                .max { start($0) < start($1) }.flatMap { workMinutes(of: $0) }
            if !f.isClimb, let previousPlanned, planned < previousPlanned * lighterThanPreviousRatio { continue }

            let plannedIndex = exactRung(f, of: s) ?? rungIndex(f, workMinutes: planned)
            var index = wanted
            // Sans réussite (ou hausse bloquée) : jamais au-dessus de la séance du plan. Montées : le plan ne monte
            // presque pas tout seul, le niveau atteint reste tant que rien n'interdit la hausse.
            if let climb {
                if climb.held { index = min(index, plannedIndex) }
                if climb.succeeded { index = max(index, plannedIndex) }
            } else if !(interval?.rises ?? false) {
                index = min(index, plannedIndex)
            }
            // Escaliers en continu (#243) : tant qu'une durée n'a pas été tenue, au plus 25 % de plus que la plus
            // longue séance en continu tenue (même sous le plan).
            let safeMax = f == .continuousClimbs ? continuousSafeMax(history, now: now) : .infinity
            let rungs = ladder(f, for: s)
            while index > 0, rungs[index].workMinutes > safeMax + 0.001 { index -= 1 }
            // ≥ 75 % du temps de course en facile, durée de séance des réglages : le cran redescend (pas sous le plan).
            let planHard = f.isClimb ? planned : hardMinutes(of: s), overhead = overheadMinutes(of: s)
            let cap = f.isClimb ? climbCap(s) : .infinity
            func shareOK(_ i: Int) -> Bool { runMinutes <= 0 || hard - planHard + rungs[i].workMinutes <= runMinutes * signals.hardShare }
            func lengthOK(_ i: Int) -> Bool { signals.sessionMinutes.map { overhead + rungs[i].totalMinutes <= $0 } ?? true }
            func fits(_ i: Int) -> Bool { shareOK(i) && lengthOK(i) && rungs[i].workMinutes <= cap }
            // Jamais plus de + 30 % d'effort d'un coup, face à la dernière séance ou à celle du plan.
            let jump = f.isClimb ? .infinity : max(lastDone, planned) * climbDoubleRise + 0.001
            while index > plannedIndex, !fits(index) || rungs[index].workMinutes > jump { index -= 1 }
            // Durée de séance au maximum (#243) : la montée voulue ne tient plus seulement à cause de la durée.
            let atLengthMax = climb.map { $0.succeeded && !$0.held && $0.index > index } ?? false
                && rungs.indices.contains(index + 1) && !lengthOK(index + 1) && shareOK(index + 1)
                && rungs[index + 1].workMinutes <= cap && rungs[index + 1].workMinutes <= safeMax + 0.001
            var longer: IntervalRung?
            var progressedLonger = false
            if f == .climbs, let full = fullClimbSec(of: s, signals: signals), (s.run?.blocks.count ?? 0) == 1,
               let best = longestClimbSec(history, for: s, rung: rungs[index], now: now) {
                let options = longerClimbSecs.compactMap { sec in
                    sec <= full * fastClimbShare ? longerClimbs(rungs[index], sec: sec) : nil
                }
                // Niveau déjà atteint en montées plus longues (même temps d'effort) : il reste, même après une semaine
                // de montée chronométrée ou une semaine allégée.
                let reached = options.last { $0.workSec <= best }
                if atLengthMax, let next = options.first(where: { $0.workSec > best }), reached != nil || best <= rungs[index].workSec {
                    longer = next
                    progressedLonger = true
                } else {
                    longer = reached
                }
            }
            let maxed = atLengthMax && !progressedLonger
            // Même niveau que le plan : la séance du plan reste telle quelle (même sous une autre forme), sauf montées
            // plus longues ou consigne de durée au maximum.
            guard index != plannedIndex || longer != nil || maxed else { continue }
            let rung = longer ?? rungs[index]
            // Plus bas que le plan mais plus long (récupérations ajoutées à un effort continu) au-delà de la durée
            // des réglages : la séance du plan reste.
            let total = overhead + rung.totalMinutes, plannedTotal = LoadPlanner.minutes(of: s)
            if index < plannedIndex, let limit = signals.sessionMinutes, total > limit, total > plannedTotal { continue }
            // Montées : « montés » seulement au-dessus du niveau déjà tenu.
            let rises = progressedLonger || (climb.map { index > $0.best } ?? true)
            let note: String
            if index < plannedIndex { note = downNote }
            else if rises && (index > plannedIndex || longer != nil) { note = upNote }
            else { note = index == plannedIndex && longer == nil ? maxNote : sameNote }  // maxNote : seulement la consigne
            var new = rewritten(s, family: f, rung: rung, note: note)
            if maxed, let limit = signals.sessionMinutes {
                let message = maxMessage(limit: limit, extra: extraMinutes(for: rungs[index + 1], session: s, limit: limit))
                new.notes = [new.notes, message].compactMap { $0 }.joined(separator: "\n")
            }
            changed[s.id] = new
            hard += rung.workMinutes - planHard
            runMinutes += total - plannedTotal
        }
        return changed
    }
}
