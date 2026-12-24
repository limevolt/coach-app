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
// Frais demande aussi une nuit passée mesurée dans la plage et ≥ 6 h de sommeil ; « en baisse » par la VFC
// demande que la nuit passée, si elle est mesurée, soit basse aussi. FC de repos : les 2 derniers jours mesurés.
// Séance du jour (réglage « Adapter à ma récupération ») : séance dure de course ou circuit, pas commencée :
// frais (et aucun signal qui bloque une hausse) → un cran d'intervalles de plus, ou un tour de circuit de plus
// à partir de 4 tours ; en baisse → un cran de moins, sinon la version allégée habituelle ; nettement en
// baisse → version facile. Séance test en baisse : footing facile, test reporté (#168, lot 3).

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
    /// Lecture demandée mais aucune mesure : Santé refusé ou pas de montre la nuit.
    case noData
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
    static let veryLowNote = "Séance facile (récupération nettement en baisse ; si tu te sens malade, préfère le repos)"
    static let harderNote = "Plus dure (bien récupéré)"
    static let notes: Set<String> = [easierNote, veryLowNote, harderNote, RunTest.postponedNote]
    static let minRoundsToAdd = 4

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
        if d.isEmpty { return .noData }
        return d.count >= minDays ? .ready : .nightsLeft(minDays - d.count)
    }

    static func state(hrv: [RecoveryMeasure], restingHR: [RecoveryMeasure], sleep: [RecoveryMeasure],
                      now: Date, cal: Calendar = .current) -> RecoveryState {
        let today = cal.startOfDay(for: now)
        func isRecent(_ d: Date) -> Bool {
            (cal.dateComponents([.day], from: d, to: today).day ?? .max) < recentDays
        }
        // Sommeil : les 2 dernières nuits sous 6 h ; la nuit passée seule sert aussi à « frais ».
        let s = daily(sleep, range: sleepRange, days: 2, now: now, cal: cal)
        let yesterday = cal.date(byAdding: .day, value: -1, to: today) ?? today
        let shortSleep = (s[today].map { $0 < shortSleepHours } ?? false) && (s[yesterday].map { $0 < shortSleepHours } ?? false)
        let lastNightShort = s[today].map { $0 < shortSleepHours } ?? false
        // VFC : moyenne des 7 derniers jours du logarithme, comparée à la plage normale des 60 jours (tendance),
        // confirmée par la nuit passée quand elle est mesurée (décision du jour, Kiviniemi 2007).
        var hrvLow = false, hrvHigh = false, hrvKnown = false
        let h = daily(hrv, range: hrvRange, days: baselineDays, now: now, cal: cal).mapValues { log($0) }
        let recent = h.filter { isRecent($0.key) }.map(\.value)
        if h.count >= minDays, recent.count >= minRecent {
            let all = Array(h.values)
            let mean = all.reduce(0, +) / Double(all.count)
            let sd = (all.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(max(1, all.count - 1))).squareRoot()
            let m7 = recent.reduce(0, +) / Double(recent.count)
            let low = mean - swcFactor * sd, high = mean + swcFactor * sd
            let tonight = h[today]
            hrvKnown = true
            hrvLow = m7 <= low && (tonight.map { $0 <= low } ?? true)
            // Frais : tendance haute ET nuit passée mesurée, dans la plage ou au-dessus.
            hrvHigh = m7 >= high && (tonight.map { $0 > low } ?? false)
        }
        // FC de repos : les 2 derniers jours mesurés (aujourd'hui manque souvent le matin) au-dessus de la
        // moyenne + 5.
        var restingHigh = false, restingKnown = false
        let r = daily(restingHR, range: restingRange, days: baselineDays, now: now, cal: cal)
        if r.count >= minDays {
            let mean = r.values.reduce(0, +) / Double(r.count)
            let lastDays = (0..<3).compactMap { cal.date(byAdding: .day, value: -$0, to: today) }.compactMap { r[$0] }.prefix(2)
            restingKnown = true
            restingHigh = lastDays.count == 2 && lastDays.allSatisfy { $0 >= mean + restingHRRise }
        }
        if hrvLow && restingHigh { return .veryLow }
        if hrvLow || restingHigh || shortSleep { return .low }
        if hrvHigh && !lastNightShort { return .fresh }
        return hrvKnown || restingKnown ? .normal : .unknown
    }

    /// Heures de sommeil par nuit (de midi la veille à midi, rangées au jour du réveil), tranches qui se
    /// recouvrent (plusieurs sources, phases) fusionnées.
    static func sleepByNight(_ segments: [(start: Date, end: Date)], cal: Calendar = .current) -> [RecoveryMeasure] {
        func night(_ d: Date) -> Date {
            let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: d) ?? d
            let day = cal.startOfDay(for: d)
            return d >= noon ? (cal.date(byAdding: .day, value: 1, to: day) ?? day) : day
        }
        var byNight: [Date: [(Date, Date)]] = [:]
        for seg in segments where seg.end > seg.start { byNight[night(seg.end), default: []].append((seg.start, seg.end)) }
        return byNight.map { key, list in
            var total = 0.0
            var current: (Date, Date)?
            for seg in list.sorted(by: { $0.0 < $1.0 }) {
                if let c = current, seg.0 <= c.1 {
                    current = (c.0, max(c.1, seg.1))
                } else {
                    if let c = current { total += c.1.timeIntervalSince(c.0) }
                    current = seg
                }
            }
            if let c = current { total += c.1.timeIntervalSince(c.0) }
            return RecoveryMeasure(date: key, value: total / 3600)
        }.sorted { $0.date < $1.date }
    }

    // MARK: Séance du jour

    /// La séance peut-elle être adaptée à la récupération ? Séance dure de course ou circuit ; plus facile :
    /// aussi après une hausse des intervalles ; plus dure : seulement sans aucun autre changement du coach (le
    /// même signal « frais » a pu donner déjà le cran double des intervalles).
    static func isEligible(_ s: PlannedSession, harder: Bool = false) -> Bool {
        guard s.type == .run || s.type == .circuit, s.countsAsHard else { return false }
        // Séance test (#168, lot 3) : jamais plus dure ; récupération en baisse → test reporté.
        if s.isRunTest { return !harder }
        // Allure tirée du test : une note d'information, la séance reste celle du plan.
        if harder {
            return s.coachNote == nil || s.coachNote == RunTest.paceNote || s.coachNote == RunTest.speedNote
                || s.coachNote == MartialCardio.note
        }
        return s.coachNote == nil || IntervalPlanner.notes.contains(s.coachNote ?? "")
            || CircuitPlanner.notes.contains(s.coachNote ?? "") || s.coachNote == RunTest.paceNote
            || s.coachNote == RunTest.speedNote || s.coachNote == MartialCardio.note
    }

    /// Version plus dure ou plus facile de la séance du jour ; nil si rien à proposer. `allowHarder` : aucun
    /// signal ne bloque une hausse (douleur, fatigue, risque, frein, semaine légère ou forte hausse de volume).
    static func todayVersion(_ session: PlannedSession, state: RecoveryState, allowHarder: Bool = true,
                             sessionMinutes: Double? = nil) -> PlannedSession? {
        // Séance allongée : le footing ajouté n'est pas un effort d'intervalles, sinon « un cran de moins » serait plus dur
        // que la séance prévue (#203).
        let s = SessionDuration.isAdapted(session) ? SessionDuration.withoutFiller(session) : session
        // Durée choisie par l'utilisateur (« Adapter », #203) : jamais rallongée, mais toujours allégée si besoin.
        let harder = state.allowsPush && allowHarder && !SessionDuration.isAdapted(s)
        if s.renfo?.context != nil { return renfoVersion(s, state: state, harder: harder) }
        guard harder || state.blocksIncrease, isEligible(s, harder: harder) else { return nil }
        let note = harder ? harderNote : easierNote
        // Nettement en baisse : version facile (zone 2), comme les études (séance facile si la VFC est basse).
        if state == .veryLow { return easy(s, note: veryLowNote) }
        if s.isRunTest { return easy(s, note: RunTest.postponedNote) }
        // Escaliers en continu : version du jour comme avant leur progression (#243), pas une minute de plus ou de moins.
        if let f = IntervalFamily.of(s), f != .continuousClimbs, IntervalPlanner.canRewrite(s, family: f),
           let work = IntervalPlanner.workMinutes(of: s), work > 0 {
            let current = IntervalPlanner.exactRung(f, of: s) ?? IntervalPlanner.rungIndex(f, workMinutes: work)
            let target = current + (harder ? 1 : -1)
            let ladder = IntervalPlanner.ladder(f, for: s)
            guard ladder.indices.contains(target) else { return harder ? nil : easy(s, note: note) }
            let rung = ladder[target]
            if harder, f.isClimb, rung.workMinutes > IntervalPlanner.climbCap(s) { return nil }
            if harder, let limit = sessionMinutes {
                guard IntervalPlanner.overheadMinutes(of: s) + rung.totalMinutes <= limit else { return nil }
            }
            return IntervalPlanner.rewritten(s, family: f, rung: rung, note: note)
        }
        if harder {
            // Circuit : un tour de plus seulement à partir de 4 tours (≤ +25 %), dans la durée des réglages.
            guard s.type == .circuit, var c = s.circuit, c.rounds >= minRoundsToAdd else { return nil }
            let minutes = LoadPlanner.minutes(of: s)
            if let limit = sessionMinutes, minutes * Double(c.rounds + 1) / Double(c.rounds) > limit { return nil }
            c.rounds += 1
            var copy = s
            copy.circuit = c
            copy.coachNote = note
            return copy
        }
        return easy(s, note: note)
    }

    /// Renfo en trois parties (#219) : frais → un cran plus long, en baisse → un cran plus court, nettement en
    /// baisse → version calme (sans WOD) ; plafond de la semaine respecté. Même séance refaite, autre longueur.
    static func renfoVersion(_ s: PlannedSession, state: RecoveryState, harder: Bool) -> PlannedSession? {
        guard let r = s.renfo, let ctx = r.context, harder || state.blocksIncrease else { return nil }
        // Séance déjà changée par le coach (gêne, allègement…) : jamais rallongée.
        if harder, s.coachNote != nil { return nil }
        let target = r.length.adjusted(for: harder ? .fresh : state, lighterWeek: ctx.lighterWeek ?? false,
                                       hardSameDay: ctx.hardSameDay ?? false)
        guard target != r.length, let builder = RenfoBuilder(context: ctx, length: target) else { return nil }
        var copy = s
        let renfo = builder.build()
        copy.renfo = renfo
        copy.strength = renfo.flattened
        copy.coachNote = harder ? harderNote : (state == .veryLow ? veryLowNote : easierNote)
        return copy
    }

    /// Version allégée ; une course devenue facile le dit dans son titre (« au lieu de … » garde l'ancien).
    private static func easy(_ s: PlannedSession, note: String) -> PlannedSession {
        var copy = s.lightened(note: note)
        if copy.type == .run { copy.title = "Footing facile" }
        return copy
    }

    /// « 4 × 5 min au lieu de 4 × 4 min », « 4 tours au lieu de 3 », « 30 min au lieu de 45 min ».
    static func changeSummary(from original: PlannedSession, to new: PlannedSession) -> String {
        func intervals(_ s: PlannedSession) -> String? {
            guard let f = IntervalFamily.of(s) else { return nil }
            guard let i = IntervalPlanner.exactRung(f, of: s) else {
                // Montées plus longues à effort égal (#243) : hors de l'échelle, lues dans la séance.
                guard f == .climbs, let core = s.run?.blocks.last, let sec = core.steps.first?.goal.seconds else { return nil }
                return "\(core.iterations) × \(Durations.label(Int(sec)))"
            }
            let r = IntervalPlanner.ladder(f, for: s)[i]
            if f == .freeClimbs { return "\(r.reps) montées" }
            if f == .continuousClimbs { return "\(Int(r.workMinutes)) min en continu" }
            let reps = r.sets > 1 ? "\(r.sets) × \(r.reps)" : "\(r.reps)"
            return "\(reps) × \(Durations.label(Int(r.workSec)))"
        }
        if let a = intervals(new), let b = intervals(original) { return "\(a) au lieu de \(b)" }
        if let a = new.renfo?.length, let b = original.renfo?.length, a != b {
            return "Séance \(a.label.lowercased()) au lieu de \(b.label.lowercased())"
        }
        if original.countsAsHard && !new.countsAsHard {
            return "\(Int(LoadPlanner.minutes(of: new).rounded())) min faciles au lieu de « \(original.title) »"
        }
        if let a = new.circuit?.rounds, let b = original.circuit?.rounds, a != b {
            return "\(a) tours au lieu de \(b)"
        }
        let a = Int(LoadPlanner.minutes(of: new).rounded()), b = Int(LoadPlanner.minutes(of: original).rounded())
        return "\(a) min au lieu de \(b) min"
    }
}
