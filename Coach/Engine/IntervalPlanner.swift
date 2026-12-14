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
//   la seconde chance de la semaine est active (2 footings au-dessus de la prévision, fatigue sous le plafond).
//   Juste (ressenti = prévu + 2, ou pas de retour) → même cran. Ratée (raccourcie, douleur, ressenti ≥ prévu + 3)
//   → un cran en dessous.
// - Hausse bloquée : frein, fatigue, charge inhabituelle, douleur notée sur n'importe quelle séance dans les
//   14 jours, très forte hausse de volume la même semaine (facteur ≥ 1,20 ; un seul cran dès 1,10), dernière
//   séance de la famille il y a plus de 21 jours (plus de 42 jours : un cran en dessous).
// - Sans réussite (juste, ratée, hausse bloquée) : jamais au-dessus de la séance du plan.
// - Semaine voulue légère par le plan (séance prévue sous 90 % de la précédente du plan, ou sous 75 % du dernier
//   cran fait) : la séance du plan reste.
// - Au moins 75 % du temps de course de la semaine en facile (étapes d'effort en zone 3 et plus, et répétitions
//   sans zone, comptées dures) et durée de séance des réglages respectée : le cran redescend, jamais sous le plan.
// - Seulement les séances à venir non faites, non touchées par une autre règle, entièrement au temps ; jamais une
//   séance test ni une sortie longue. Échauffement, retour au calme et consignes du plan gardés.

import Foundation

enum IntervalFamily: String, CaseIterable {
    case short, long, threshold

    /// Famille lue dans le titre de la séance (titres du plan généré, `SessionKind.label`).
    static func of(_ s: PlannedSession) -> IntervalFamily? {
        guard s.type == .run, s.role != .longRun else { return nil }
        let t = s.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        guard !t.contains("test"), !t.contains("longue") else { return nil }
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
}

struct IntervalSignals: Equatable {
    /// Seconde chance active (2 footings au-dessus de la prévision, fatigue sous le plafond) : cran double.
    var formAhead = false
    /// Frein, fatigue, charge inhabituelle, douleur récente : pas de hausse.
    var noIncrease = false
    /// Facteur de volume de course de la semaine (progression) : forte hausse → intensité retenue.
    var volumeFactor: Double = 1
    /// Durée maximale d'une séance (réglages), en minutes.
    var sessionMinutes: Double? = nil
}

enum IntervalPlanner {
    static var expectedEffort: Int { SessionRole.quality.expectedEffort }
    static let maxHardShare = 0.25           // ≥ 75 % du temps de course en facile
    static let painWindowDays = 14.0
    static let staleDays = 21.0              // plus de hausse
    static let veryStaleDays = 42.0          // un cran en dessous
    static let singleRungFactor = 1.10       // forte hausse de volume : un seul cran
    static let noRiseFactor = 1.20           // très forte hausse de volume : pas de hausse
    static let lightPlanRatio = 0.75         // sous 75 % du dernier cran fait : semaine légère
    static let lighterThanPreviousRatio = 0.90
    static let upNote = "Intervalles montés par le coach (séance précédente réussie)"
    static let sameNote = "Intervalles ajustés par le coach (à ton niveau)"
    static let downNote = "Intervalles allégés par le coach (à ton niveau)"
    static let notes: Set<String> = [upNote, sameNote, downNote]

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
        }
    }

    /// Temps d'effort (étapes « work », répétitions comprises), en minutes ; nil si une étape d'effort n'est pas
    /// au temps (séance au km : le coach n'y touche pas).
    static func workMinutes(of s: PlannedSession) -> Double? {
        guard let run = s.run else { return nil }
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
    static func hardMinutes(of s: PlannedSession) -> Double {
        guard s.type == .run, let run = s.run else { return 0 }
        func minutes(_ g: StepGoal) -> Double {
            if let sec = g.seconds { return sec / 60 }
            if g.type == "distance", let v = g.value { return (g.unit == "m" ? v / 1000 : v) * LoadPlanner.estimatePaceMinPerKm }
            return 0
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

    /// Toutes les étapes au temps (échauffement, récupérations, retour au calme compris).
    static func isFullyTimed(_ s: PlannedSession) -> Bool {
        guard let run = s.run else { return false }
        let steps = [run.warmup, run.cooldown].compactMap { $0 } + run.blocks.flatMap(\.steps)
        return steps.allSatisfy { $0.goal.seconds != nil }
    }

    /// Minutes hors répétitions (échauffement et retour au calme).
    private static func overheadMinutes(of s: PlannedSession) -> Double {
        [s.run?.warmup, s.run?.cooldown].compactMap { $0?.goal.seconds }.reduce(0, +) / 60
    }

    /// Cran exact du contenu de la séance (mêmes séries, répétitions, durées et récupération), s'il est sur l'échelle.
    static func exactRung(_ f: IntervalFamily, of s: PlannedSession) -> Int? {
        guard let run = s.run else { return nil }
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
        let current = last.rung ?? rungIndex(f, workMinutes: last.workMinutes)
        let age = now.timeIntervalSince(last.date) / 86_400
        if age > veryStaleDays { return (max(0, current - 1), false) }
        let blocked = signals.noIncrease || age > staleDays || signals.volumeFactor >= noRiseFactor
        let step: Int
        switch outcome(last) {
        case .failure: step = -1
        case .same: step = 0
        case .success: step = blocked ? 0 : (signals.formAhead && signals.volumeFactor < singleRungFactor ? 2 : 1)
        }
        return (min(ladder(f).count - 1, max(0, current + step)), step > 0)
    }

    /// La séance réécrite au cran donné : échauffement, retour au calme et consignes du plan gardés.
    static func rewritten(_ s: PlannedSession, family f: IntervalFamily, rung r: IntervalRung, note: String) -> PlannedSession {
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
    static func adjusted(sessions: [PlannedSession], history: [IntervalResult], signals: IntervalSignals,
                         isDone: (String) -> Bool, declined: Set<String>, week: DateInterval, firstDay: Date,
                         untouchable: Set<String>, now: Date) -> [String: PlannedSession] {
        func inWeek(_ s: PlannedSession) -> Bool { s.dayStart.map { $0 >= week.start && $0 < week.end } ?? false }
        func start(_ s: PlannedSession) -> Date { s.startDate ?? .distantPast }
        let weekSessions = sessions.filter(inWeek)
        var runMinutes = weekSessions.filter { $0.type == .run }.reduce(0) { $0 + LoadPlanner.minutes(of: $1) }
        var hard = weekSessions.reduce(0) { $0 + hardMinutes(of: $1) }
        var changed: [String: PlannedSession] = [:]
        let upcoming = weekSessions.filter { s in
            guard let day = s.dayStart, day >= firstDay, !isDone(s.id), !declined.contains(s.id),
                  !untouchable.contains(s.id), s.coachNote == nil else { return false }
            return IntervalFamily.of(s) != nil
        }.sorted { start($0) < start($1) }
        for s in upcoming {
            guard let f = IntervalFamily.of(s), isFullyTimed(s), let planned = workMinutes(of: s), planned > 0,
                  let next = nextRung(f, history: history, signals: signals, now: now) else { continue }
            // Semaine voulue légère par le plan (récupération, affûtage) : la séance du plan reste.
            let lastDone = history.filter { $0.family == f }.max { $0.date < $1.date }?.workMinutes ?? 0
            if planned < lastDone * lightPlanRatio { continue }
            let previousPlanned = sessions.filter { p in IntervalFamily.of(p) == f && p.coachNote == nil && start(p) < start(s) }
                .max { start($0) < start($1) }.flatMap { workMinutes(of: $0) }
            if let previousPlanned, planned < previousPlanned * lighterThanPreviousRatio { continue }

            let plannedIndex = exactRung(f, of: s) ?? rungIndex(f, workMinutes: planned)
            var index = next.index
            // Sans réussite (ou hausse bloquée) : jamais au-dessus de la séance du plan.
            if !next.rises { index = min(index, plannedIndex) }
            // ≥ 75 % du temps de course en facile, durée de séance des réglages : le cran redescend (pas sous le plan).
            let planHard = hardMinutes(of: s), overhead = overheadMinutes(of: s)
            func fits(_ i: Int) -> Bool {
                let r = ladder(f)[i]
                let shareOK = runMinutes <= 0 || hard - planHard + r.workMinutes <= runMinutes * maxHardShare
                let lengthOK = signals.sessionMinutes.map { overhead + r.totalMinutes <= $0 } ?? true
                return shareOK && lengthOK
            }
            while index > plannedIndex, !fits(index) { index -= 1 }
            // Même niveau que le plan : la séance du plan reste telle quelle (même sous une autre forme).
            guard index != plannedIndex else { continue }
            let rung = ladder(f)[index]
            // Plus bas que le plan mais plus long (récupérations ajoutées à un effort continu) au-delà de la durée
            // des réglages : la séance du plan reste.
            let total = overhead + rung.totalMinutes, plannedTotal = LoadPlanner.minutes(of: s)
            if index < plannedIndex, let limit = signals.sessionMinutes, total > limit, total > plannedTotal { continue }
            let note = index > plannedIndex ? upNote : downNote
            changed[s.id] = rewritten(s, family: f, rung: rung, note: note)
            hard += rung.workMinutes - planHard
            runMinutes += total - plannedTotal
        }
        return changed
    }
}
