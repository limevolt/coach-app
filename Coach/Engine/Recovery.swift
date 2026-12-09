// Recovery.swift — récupération du matin (#186, valeurs de l'issue, maquette validée le 09/12/2026).
// Fonctions pures, une règle = un test (RecoveryTests).
//
// Mesures de la nuit lues dans Santé (lecture seule) : variabilité cardiaque (VFC, SDNN de l'Apple Watch),
// fréquence cardiaque de repos, durée de sommeil. Chacune est comparée à la normale de la personne :
// - Référence : 60 derniers jours (moyenne et écart-type du logarithme de la VFC, moyenne de la FC de repos).
//   Il faut au moins 21 jours de VFC, dont 4 dans les 7 derniers ; sinon la VFC ne compte pas.
// - Frais : VFC moyenne des 7 derniers jours ≥ référence + 0,5 écart-type, FC de repos normale.
// - En baisse : VFC 7 jours ≤ référence − 0,5 écart-type, ou FC de repos ≥ +5 battements 2 jours de suite,
//   ou moins de 6 h de sommeil 2 nuits de suite.
// - Nettement en baisse : VFC sous la plage et FC de repos haute.
// Valeurs aberrantes ignorées (VFC hors 5–250 ms, FC de repos hors 30–120, sommeil hors 1–16 h).
// Séance du jour (réglage « Adapter à ma récupération ») : séance dure de course ou circuit, pas commencée :
// frais → un cran d'intervalles de plus, ou un tour de circuit de plus ; en baisse → un cran de moins, sinon
// la version allégée habituelle.

import Foundation

enum RecoveryState: String, Codable, Equatable {
    case fresh, normal, low, veryLow, unknown

    var allowsPush: Bool { self == .fresh }
    var blocksIncrease: Bool { self == .low || self == .veryLow }
}

/// Une mesure datée (VFC en ms, FC de repos en bpm, sommeil en heures pour la nuit qui finit ce jour-là).
struct RecoveryMeasure: Equatable {
    var date: Date
    var value: Double
}

/// Où en sont les mesures de la nuit (ligne des réglages).
enum RecoveryReadiness: Equatable {
    case ready
    /// Nuits de VFC encore nécessaires.
    case nightsLeft(Int)
}

/// Encadré de la carte du jour : version déjà appliquée, ou proposée (réglage désactivé).
struct RecoveryTile: Equatable {
    var harder: Bool
    /// « 4 × 5 min au lieu de 4 × 4 min », ou « Version plus dure possible ».
    var detail: String
    var applied: Bool

    var title: String { harder ? "Bien récupéré cette nuit" : "Récupération en baisse" }
    var actionLabel: String { applied ? "Garder le plan prévu" : (harder ? "Corser" : "Alléger") }
}

enum Recovery {
    static let baselineDays = 60
    static let minDays = 21
    static let recentDays = 7
    static let minRecent = 4
    static let swcFactor = 0.5
    static let restingHRRise = 5.0
    static let shortSleepHours = 6.0
    static let hrvRange = 5.0...250.0
    static let restingRange = 30.0...120.0
    static let sleepRange = 1.0...16.0

    static let easierNote = "Plus facile (récupération en baisse)"
    static let harderNote = "Plus dure (bien récupéré)"
    static let notes: Set<String> = [easierNote, harderNote]

    /// Une valeur par jour (moyenne des mesures du jour), sur les `days` jours qui finissent à `now`.
    static func daily(_ m: [RecoveryMeasure], range: ClosedRange<Double>, days: Int, now: Date,
                      cal: Calendar) -> [Date: Double] {
        let today = cal.startOfDay(for: now)
        guard let start = cal.date(byAdding: .day, value: -(days - 1), to: today) else { return [:] }
        var sums: [Date: (Double, Int)] = [:]
        for x in m where range.contains(x.value) && x.date <= now {
            let d = cal.startOfDay(for: x.date)
            guard d >= start else { continue }
            let s = sums[d] ?? (0, 0)
            sums[d] = (s.0 + x.value, s.1 + 1)
        }
        return sums.mapValues { $0.0 / Double($0.1) }
    }

    static func readiness(hrv: [RecoveryMeasure], now: Date, cal: Calendar = .current) -> RecoveryReadiness {
        let d = daily(hrv, range: hrvRange, days: baselineDays, now: now, cal: cal)
        return d.count >= minDays ? .ready : .nightsLeft(minDays - d.count)
    }

    static func state(hrv: [RecoveryMeasure], restingHR: [RecoveryMeasure], sleep: [RecoveryMeasure],
                      now: Date, cal: Calendar = .current) -> RecoveryState {
        let today = cal.startOfDay(for: now)
        func isRecent(_ d: Date) -> Bool {
            (cal.dateComponents([.day], from: d, to: today).day ?? .max) < recentDays
        }
        // VFC : moyenne des 7 derniers jours du logarithme, comparée à la plage normale des 60 jours.
        var hrvLow = false, hrvHigh = false, hrvKnown = false
        let h = daily(hrv, range: hrvRange, days: baselineDays, now: now, cal: cal).mapValues { log($0) }
        let recent = h.filter { isRecent($0.key) }.map(\.value)
        if h.count >= minDays, recent.count >= minRecent {
            let all = Array(h.values)
            let mean = all.reduce(0, +) / Double(all.count)
            let sd = (all.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(max(1, all.count - 1))).squareRoot()
            let m7 = recent.reduce(0, +) / Double(recent.count)
            hrvKnown = true
            hrvLow = m7 <= mean - swcFactor * sd
            hrvHigh = m7 >= mean + swcFactor * sd
        }
        // FC de repos : 2 jours de suite (aujourd'hui et hier) au-dessus de la moyenne + 5.
        var restingHigh = false, restingKnown = false
        let r = daily(restingHR, range: restingRange, days: baselineDays, now: now, cal: cal)
        if r.count >= minDays, let yesterday = cal.date(byAdding: .day, value: -1, to: today),
           let a = r[today], let b = r[yesterday] {
            let mean = r.values.reduce(0, +) / Double(r.count)
            restingKnown = true
            restingHigh = a >= mean + restingHRRise && b >= mean + restingHRRise
        }
        // Sommeil : les 2 dernières nuits sous 6 h.
        var shortSleep = false
        let s = daily(sleep, range: sleepRange, days: 2, now: now, cal: cal)
        if let yesterday = cal.date(byAdding: .day, value: -1, to: today), let a = s[today], let b = s[yesterday] {
            shortSleep = a < shortSleepHours && b < shortSleepHours
        }
        if hrvLow && restingHigh { return .veryLow }
        if hrvLow || restingHigh || shortSleep { return .low }
        if hrvHigh && !restingHigh { return .fresh }
        return hrvKnown || restingKnown ? .normal : .unknown
    }

    // MARK: Séance du jour

    /// La séance peut-elle être adaptée à la récupération ? Séance dure de course ou circuit, sans autre
    /// changement du coach que la progression des intervalles.
    static func isEligible(_ s: PlannedSession) -> Bool {
        guard s.type == .run || s.type == .circuit, s.countsAsHard else { return false }
        return s.coachNote == nil || IntervalPlanner.notes.contains(s.coachNote ?? "")
    }

    /// Version plus dure ou plus facile de la séance du jour ; nil si rien à proposer.
    static func todayVersion(_ s: PlannedSession, state: RecoveryState,
                             sessionMinutes: Double? = nil) -> PlannedSession? {
        guard isEligible(s) else { return nil }
        let harder = state.allowsPush
        guard harder || state.blocksIncrease else { return nil }
        let note = harder ? harderNote : easierNote
        if let f = IntervalFamily.of(s), IntervalPlanner.isFullyTimed(s), let work = IntervalPlanner.workMinutes(of: s), work > 0 {
            let current = IntervalPlanner.exactRung(f, of: s) ?? IntervalPlanner.rungIndex(f, workMinutes: work)
            let target = current + (harder ? 1 : -1)
            let ladder = IntervalPlanner.ladder(f)
            guard ladder.indices.contains(target) else { return harder ? nil : s.lightened(note: note) }
            let rung = ladder[target]
            if harder, let limit = sessionMinutes {
                let overhead = [s.run?.warmup, s.run?.cooldown].compactMap { $0?.goal.seconds }.reduce(0, +) / 60
                guard overhead + rung.totalMinutes <= limit else { return nil }
            }
            return IntervalPlanner.rewritten(s, family: f, rung: rung, note: note)
        }
        if harder {
            guard s.type == .circuit, var c = s.circuit else { return nil }
            c.rounds += 1
            var copy = s
            copy.circuit = c
            copy.coachNote = note
            return copy
        }
        return s.lightened(note: note)
    }

    /// « 4 × 5 min au lieu de 4 × 4 min », « 4 tours au lieu de 3 », « 30 min au lieu de 45 min ».
    static func changeSummary(from original: PlannedSession, to new: PlannedSession) -> String {
        func intervals(_ s: PlannedSession) -> String? {
            guard let f = IntervalFamily.of(s), let i = IntervalPlanner.exactRung(f, of: s) else { return nil }
            let r = IntervalPlanner.ladder(f)[i]
            let reps = r.sets > 1 ? "\(r.sets) × \(r.reps)" : "\(r.reps)"
            return "\(reps) × \(Durations.label(Int(r.workSec)))"
        }
        if let a = intervals(new), let b = intervals(original) { return "\(a) au lieu de \(b)" }
        if let a = new.circuit?.rounds, let b = original.circuit?.rounds, a != b {
            return "\(a) tours au lieu de \(b)"
        }
        let a = Int(LoadPlanner.minutes(of: new).rounded()), b = Int(LoadPlanner.minutes(of: original).rounded())
        return "\(a) min au lieu de \(b) min"
    }
}
