// IntervalPlanner.swift — coach local, progression des intervalles (#168, lot 2, valeurs validées le 08/12/2026).
// Fonctions pures, une règle = un test (IntervalPlannerTests).
//
// Le plan choisit la famille de la séance (selon la phase : blocs de plusieurs semaines) ; le coach en choisit
// le contenu, séance après séance, d'après la réussite des précédentes de la même famille :
// - Trois familles, chacune une échelle de séances (« crans ») d'environ +10 % d'effort, un seul levier à la fois
//   (répétitions, puis durée d'effort ou séries, puis récupération plus courte) :
//   courts (30 s / 15 s en séries de 6 à 13, 3 min entre séries, zone 5), longs (4 × 2 min à 5 × 5 min, zone 4),
//   seuil (4 × 4 min à 4 × 10 min, zone 4, récupération 1 min à 1 min 30). Crans de +10 % environ (jusqu'à +25 %
//   tout en bas, où une répétition ou 30 s pèsent plus).
// - Dernière séance de la famille réussie (toute faite, ressenti ≤ prévu + 1, sans douleur) → un cran au-dessus ;
//   deux crans si la forme est au-dessus de la prévision (modèle de progression) ;
//   juste (ressenti = prévu + 2, ou pas de ressenti) → même cran ; ratée (raccourcie, douleur marquée,
//   ressenti ≥ prévu + 3) → un cran en dessous.
// - Jamais de hausse si frein, fatigue (facteur de la semaine < 1), douleur dans les 14 derniers jours, ou si le
//   temps d'effort des intervalles dépasserait 25 % du temps de course de la semaine (≥ 75 % en facile).
// - Plafonds d'effort : courts 24 min, longs 25 min, seuil 40 min (dernier cran de chaque échelle).
// - Semaine voulue légère par le plan (séance prévue nettement sous le dernier cran fait) : la séance du plan reste.
// - Seulement les séances à venir non faites, non touchées par une autre règle ; échauffement et retour au calme
//   du plan gardés.

import Foundation

enum IntervalFamily: String, CaseIterable {
    case short, long, threshold

    /// Famille lue dans le titre de la séance (titres du plan généré, `SessionKind.label`).
    static func of(_ s: PlannedSession) -> IntervalFamily? {
        guard s.type == .run else { return nil }
        let t = s.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        if t.contains("intervalles courts") { return .short }
        if t.contains("intervalles longs") { return .long }
        if t.contains("tempo") || t.contains("seuil") { return .threshold }
        return nil
    }
}

/// Un cran : `sets` séries de `reps` × (`workSec` d'effort, `restSec` de récupération), `setRestSec` entre séries.
struct IntervalRung: Equatable {
    var sets = 1
    var reps: Int
    var workSec: Double
    var restSec: Double
    var setRestSec: Double = 0
    var zone: Int

    var workMinutes: Double { Double(sets * reps) * workSec / 60 }

    var label: String {
        func d(_ s: Double) -> String {
            let m = Int(s) / 60, r = Int(s) % 60
            return m == 0 ? "\(r) s" : r == 0 ? "\(m) min" : "\(m) min \(r)"
        }
        let base = "\(reps) × \(d(workSec)) (récup \(d(restSec)))"
        return sets > 1 ? "\(sets) séries de \(base), \(d(setRestSec)) entre séries" : base
    }
}

/// Séance d'intervalles faite : son contenu et le retour après séance.
struct IntervalResult: Equatable {
    var date: Date
    var family: IntervalFamily
    var workMinutes: Double
    var rpe: Int?
    var doneFraction: Double?
    var markedPain: Bool
    var anyPain: Bool
}

struct IntervalSignals: Equatable {
    /// Forme au-dessus de la prévision (dernier indice ≥ 2 points) : cran double.
    var formAhead = false
    /// Frein, fatigue, semaine qui ne doit pas monter : pas de hausse.
    var noIncrease = false
}

enum IntervalPlanner {
    static let expectedEffort = 8           // SessionRole.quality.expectedEffort
    static let maxHardShare = 0.25           // ≥ 75 % du temps de course en facile
    static let painWindowDays = 14
    /// Semaine voulue légère : séance prévue sous 75 % du dernier cran fait.
    static let lightPlanRatio = 0.75
    static let upNote = "Intervalles montés par le coach (séance précédente réussie)"
    static let sameNote = "Intervalles ajustés par le coach (même niveau que la dernière)"
    static let downNote = "Intervalles allégés par le coach (séance précédente difficile)"
    static let notes: Set<String> = [upNote, sameNote, downNote]

    static func ladder(_ f: IntervalFamily) -> [IntervalRung] {
        switch f {
        case .short:
            return [(2, 6), (2, 7), (2, 8), (2, 9), (2, 10), (2, 11), (2, 12), (3, 9), (3, 10), (3, 11), (3, 12), (3, 13), (4, 11), (4, 12)]
                .map { IntervalRung(sets: $0.0, reps: $0.1, workSec: 30, restSec: 15, setRestSec: 180, zone: 5) }
        case .long:
            // Durée d'effort d'abord (+30 s), puis récupération plus courte, puis une répétition de plus.
            return [(4, 120, 120), (4, 150, 120), (4, 180, 120), (4, 210, 120), (4, 240, 120), (4, 270, 120), (4, 300, 120),
                    (4, 300, 90), (5, 270, 90), (5, 300, 90)]
                .map { IntervalRung(reps: $0.0, workSec: Double($0.1), restSec: Double($0.2), zone: 4) }
        case .threshold:
            // Seuil : récupération courte, effort allongé d'une minute (puis 30 s de récupération en moins).
            return [(4, 240, 60), (4, 270, 60), (4, 300, 60), (4, 360, 60), (4, 420, 60), (4, 480, 90), (4, 540, 90),
                    (4, 600, 90), (4, 600, 60)]
                .map { IntervalRung(reps: $0.0, workSec: Double($0.1), restSec: Double($0.2), zone: 4) }
        }
    }

    /// Temps d'effort d'une séance (blocs « work » répétés), en minutes.
    static func workMinutes(of s: PlannedSession) -> Double {
        guard let run = s.run else { return 0 }
        return run.blocks.reduce(0) { total, b in
            total + Double(max(1, b.iterations)) * b.steps.filter { $0.purpose == "work" }.reduce(0) { $0 + ($1.goal.seconds ?? 0) / 60 }
        }
    }

    /// Cran le plus proche d'un temps d'effort (le plus haut à égalité de distance, sans dépasser de plus de 5 %).
    static func rungIndex(_ f: IntervalFamily, workMinutes: Double) -> Int {
        let l = ladder(f)
        let fitting = l.indices.filter { l[$0].workMinutes <= workMinutes * 1.05 }
        return fitting.last ?? 0
    }

    enum Outcome { case success, same, failure }

    static func outcome(_ r: IntervalResult) -> Outcome {
        if (r.doneFraction ?? 1) < 1 || r.markedPain { return .failure }
        guard let rpe = r.rpe else { return .same }
        if rpe >= expectedEffort + 3 { return .failure }
        if rpe >= expectedEffort + 2 || r.anyPain { return .same }
        return .success
    }

    /// Cran voulu pour la prochaine séance d'une famille (nil : pas encore de séance faite de cette famille).
    static func nextRung(_ f: IntervalFamily, history: [IntervalResult], signals: IntervalSignals, now: Date) -> (index: Int, outcome: Outcome)? {
        guard let last = history.filter({ $0.family == f && $0.date < now }).max(by: { $0.date < $1.date }) else { return nil }
        let current = rungIndex(f, workMinutes: last.workMinutes)
        let recentPain = history.contains { $0.anyPain && now.timeIntervalSince($0.date) < Double(painWindowDays) * 86_400 }
        var o = outcome(last)
        if o == .success && (signals.noIncrease || recentPain) { o = .same }
        let step = o == .success ? (signals.formAhead ? 2 : 1) : o == .failure ? -1 : 0
        return (min(ladder(f).count - 1, max(0, current + step)), o)
    }

    /// La séance réécrite au cran donné : échauffement et retour au calme du plan gardés.
    static func rewritten(_ s: PlannedSession, rung r: IntervalRung, note: String) -> PlannedSession {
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
        copy.notes = r.label
        copy.coachNote = note
        return copy
    }

    /// Séances d'intervalles à venir de la semaine, réécrites (id → nouvelle version).
    static func adjusted(sessions: [PlannedSession], history: [IntervalResult], signals: IntervalSignals,
                         isDone: (String) -> Bool, declined: Set<String>, week: DateInterval, firstDay: Date,
                         untouchable: Set<String>, now: Date) -> [String: PlannedSession] {
        let weekSessions = sessions.filter { s in s.dayStart.map { $0 >= week.start && $0 < week.end } ?? false }
        let runMinutes = weekSessions.filter { $0.type == .run }.reduce(0) { $0 + LoadPlanner.minutes(of: $1) }
        var hardMinutes = weekSessions.filter { IntervalFamily.of($0) != nil }.reduce(0) { $0 + workMinutes(of: $1) }
        var changed: [String: PlannedSession] = [:]
        let upcoming = weekSessions.filter { s in
            guard let day = s.dayStart, day >= firstDay, !isDone(s.id), !declined.contains(s.id),
                  !untouchable.contains(s.id), s.coachNote == nil, IntervalFamily.of(s) != nil else { return false }
            return true
        }.sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
        for s in upcoming {
            guard let f = IntervalFamily.of(s), let next = nextRung(f, history: history, signals: signals, now: now) else { continue }
            let planned = workMinutes(of: s)
            let lastDone = history.filter { $0.family == f }.max { $0.date < $1.date }?.workMinutes ?? 0
            // Semaine voulue légère par le plan (récupération, affûtage) : la séance du plan reste.
            guard planned >= lastDone * lightPlanRatio else { continue }
            var index = next.index
            // Au moins 75 % du temps de course en facile : pas de hausse au-delà.
            while index > rungIndex(f, workMinutes: lastDone), runMinutes > 0,
                  hardMinutes - planned + ladder(f)[index].workMinutes > runMinutes * maxHardShare {
                index -= 1
            }
            let rung = ladder(f)[index]
            let new = rewritten(s, rung: rung, note: "")
            guard new.run != s.run else { continue }  // déjà ce contenu-là
            let note = rung.workMinutes > lastDone + 0.01 ? upNote : rung.workMinutes < lastDone - 0.01 ? downNote : sameNote
            changed[s.id] = rewritten(s, rung: rung, note: note)
            hardMinutes += rung.workMinutes - planned
        }
        return changed
    }
}
