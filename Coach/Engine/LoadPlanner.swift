// LoadPlanner.swift — coach adaptatif, lot C2 (#115) : charge d'entraînement, tous sports compris.
// Règles validées dans #115 (25/11), précisées après les relectures (voir l'issue).
// Fonctions pures, une règle = un test (LoadPlannerTests).
//
// - Charge d'une séance = durée (min) × ressenti (méthode « RPE de séance »).
//   Sans ressenti : effort prévu de la séance du plan (#44) ; autre sport : 8 dur, 6 modéré.
//   Sports calmes (marche, yoga, pilates, étirements…) : pas comptés (choix du propriétaire, #115).
// - Une fois par semaine, sur la dernière semaine terminée (lundi → dimanche) : sa charge comparée à la
//   moyenne des semaines couvertes parmi les 4 dernières. Données dans au moins 3 semaines, sinon rien.
//   Rapport > 1,3 : la course de cette semaine ne progresse pas (même rôle, même séance de qualité).
//   Rapport > 1,5 : en plus, la première séance dure ou clé à venir de la semaine est allégée.
// - Changement le plus faible : « Sans progression ». Une règle plus forte (douleur, fatigue, sport dur)
//   peut le remplacer. Une séance déjà changée, refusée ou faite n'est pas reprise (ni remplacée par une autre).
// - Niveau de course : footings et sorties longues d'au moins 20 min avec distance (Coach ou autre app),
//   6 dernières semaines, allures entre 2:30 et 15:00 au km : allure habituelle (médiane) et meilleure
//   allure sur 5 km ou plus.
// - Risque de blessure appris (#166, `InjuryRisk`) : risque à surveiller (25 % des scores les plus hauts
//   de la personne) → même effet qu'un rapport > 1,3 ; risque élevé (10 % les plus hauts) → en plus, la
//   première séance dure ou clé est allégée et les autres courses à venir perdent 15 % de leur durée.
//   Sans surcharge, risque élevé = à surveiller si la semaine est déjà légère ou si le risque a coupé dans les 3 semaines d'avant.
//   Les règles de sécurité gardent le dernier mot : le risque ne fait jamais augmenter la charge.
// - Progression apprise (#168, `ProgressionModel`) : si aucune règle ci-dessus ne change la semaine, les
//   footings et sorties longues à venir sont ajustés (−15 % à +30 % chacun) pour viser le volume de course
//   « semaine dernière × facteur ». Écart de moins de 5 % : rien. Au plus +30 % sur la semaine, et aucune
//   sortie au-delà de +10 % de la plus longue des 30 derniers jours.
// - Sécurité de la plus longue sortie (#179) : en dernier, toute course facile ou longue à venir de la semaine
//   est ramenée à +10 % de la plus longue course des 30 derniers jours (pic d'une seule sortie).
// Aucune règle ne dépend de l'app d'origine.

import Foundation

/// Une séance faite, pour le calcul de charge.
struct LoadItem: Equatable {
    let date: Date
    let minutes: Double
    let effort: Double
    /// Course ou escaliers : compte dans le volume de course de la progression (#168).
    var isRun: Bool = false
    /// Escaliers : dans le volume, mais pas une référence de « plus longue sortie ».
    var isStairs: Bool = false
    /// Activité « en plus » (en gris, #236), pas marquée séance du jour.
    var isExtra: Bool = false

    var load: Double { minutes * effort }
}

struct LoadDecision: Equatable {
    /// Charge de la dernière semaine terminée / moyenne des semaines couvertes (nil : pas assez de données).
    var ratio: Double?
    var risk: RiskLevel = .normal
    var changed: [String: PlannedSession] = [:]
}

struct RunLevel: Equatable {
    /// Allure habituelle (médiane), en secondes par km.
    var typicalPaceSecPerKm: Double?
    /// Meilleure allure sur une course de 5 km ou plus, en secondes par km.
    var bestPaceSecPerKm: Double?
}

extension PlannedSession {
    /// Changement du coach le plus faible (« Sans progression ») : une règle plus forte peut le remplacer.
    /// Les changements dus au risque appris (#166) sont faibles aussi : douleur et fatigue passent devant.
    var hasSoftCoachChange: Bool {
        guard let note = coachNote else { return false }
        return note == LoadPlanner.softNote || note == LoadPlanner.longestRunNote || LoadPlanner.brakeNotes.contains(note)
            || Recovery.notes.contains(note)
            || LoadPlanner.progressionNotes.contains(note) || LoadPlanner.riskNotes.contains(note)
            || IntervalPlanner.notes.contains(note) || CircuitPlanner.notes.contains(note) || note == RunTest.note || note == RunTest.paceNote || note == RunTest.speedNote
            || note == MartialCardio.note
    }

    /// Libre pour une règle du coach : pas de changement, ou seulement « Sans progression »,
    /// ou séance refaite par le coach. Jamais une séance générée à la demande (#235) : la règle passe
    /// à la séance suivante du plan, et la séance générée compte quand même dans la charge.
    var isFreeForCoach: Bool { !isGenerated && (coachNote == nil || hasSoftCoachChange || isCoachCopy) }
}

/// Bornes de la progression apprise (#168) : hausse hebdomadaire apprise (`CoachMemory.weeklyIncreaseLimit`)
/// et durées maximales des réglages du plan.
struct ProgressionLimits: Equatable {
    var weeklyIncrease: Double = CoachMemory.maxWeeklyIncrease
    /// Hausse au plus quand le modèle appris propose plus : dépend de la tranche d'âge (#210).
    var learnedIncrease: Double = LoadPlanner.progressionMaxIncrease
    var sessionMinutes: Double? = nil
    var longRunMinutes: Double? = nil
    /// Marges de prudence du réglage « Garde-fous » (#168).
    var margins = SafetyMargins.normal
    /// Courses supprimées un jour « pas dispo » (#232).
    var droppedRuns: [PlannedSession] { dropped.filter { $0.type == .run } }
    /// Toutes les séances supprimées un jour « pas dispo », à leur date d'origine.
    var dropped: [PlannedSession] = []
}

enum LoadPlanner {
    static let keyPrefix = "load:"
    /// Seule la note de la charge est « faible » (celles du retour après séance restent suivies par #44).
    static let softNote = "Sans progression (semaine chargée)"
    static let softRiskNote = "Sans progression (charge inhabituelle)"
    static let riskLightNote = "Allégée par le coach (charge inhabituelle)"
    static let heavyWeekNote = "Allégée par le coach (semaine très chargée)"
    static let riskVolumeNote = "Raccourcie par le coach (charge inhabituelle)"
    static let riskNotes: Set<String> = [softRiskNote, riskLightNote, riskVolumeNote]
    static let progressionUpNote = "Allongée par le coach (ta forme progresse)"
    static let progressionDownNote = "Raccourcie par le coach (fatigue à faire retomber)"
    static let progressionRestartNote = "Raccourcie par le coach (reprise en douceur)"
    static let progressionNotes: Set<String> = [progressionUpNote, progressionDownNote, progressionRestartNote]
    /// Progression : hausse de la semaine jusqu'à +30 % (décision du 07/12/2026, #168) ; chaque séance au plus
    /// +30 % ou −15 %, et rien pour moins de 5 %. Aucune sortie au-delà de +10 % de la plus longue sortie des
    /// 30 derniers jours (risque le mieux établi : pic d'une seule sortie, pas la hausse de la semaine).
    static let progressionMaxIncrease = 0.30
    static let progressionStep = 0.15
    static let progressionUpStep = 0.30
    static let longestRunSpike = 0.10
    static let longestRunDays = 30.0
    /// Pas de changement d'une séance pour moins de 3 min.
    static let minimumSessionChange = 3.0
    static let progressionMinimumChange = 0.05
    /// Risque élevé : les courses à venir gardent 85 % de leur durée.
    static let riskVolumeFactor = 0.85
    static let noProgressionRatio = 1.3
    static let lightenRatio = 1.5
    static let minWeeksWithData = 3
    static let weeks = 4
    static let levelDays = 42
    static let minRunMinutes = 20
    static let minBestRunKm = 5.0
    static let paceBounds = 150.0...900.0
    /// Durée par défaut d'une séance sans durée connue, et allure d'estimation d'une course à la distance.
    static let defaultMinutes = 45.0
    static let estimatePaceMinPerKm = 6.0

    // MARK: Charge d'une séance

    /// Un sport fait ailleurs compte dans la charge, sauf les sports calmes (marche, yoga…).
    /// (Une longue marche avec du dénivelé est lue comme une randonnée, #221.)
    static func countsForLoad(_ a: HealthActivity) -> Bool { a.info.family != .calm }

    /// Effort par défaut d'un sport fait ailleurs, selon son intensité (#115).
    static func defaultEffort(_ i: ReplacementPlanner.Intensity) -> Double {
        switch i {
        case .hard: return 8
        case .moderate: return 6
        case .easy: return 3
        }
    }

    /// Durée d'une séance du plan, en minutes : temps prévu ; course à la distance estimée à 6:00/km ;
    /// renfo estimé à partir des séries (3 s par répétition, repos prévu ou 60 s).
    static func minutes(of s: PlannedSession) -> Double {
        if let m = s.plannedMinutes { return Double(m) }
        if let r = s.renfo, !r.blocks.isEmpty { return Double(RenfoDuration.estimate(r)) / 60 }
        if let run = s.run {
            let steps = [run.warmup, run.cooldown].compactMap { $0 }.map { ($0, 1) }
                + run.blocks.flatMap { b in b.steps.map { ($0, max(1, b.iterations)) } }
            var total = 0.0
            for (step, times) in steps {
                let g = step.goal
                if let sec = g.seconds { total += sec / 60 * Double(times) }
                else if g.type == "distance", let v = g.value {
                    total += (g.unit == "m" ? v / 1000 : v) * estimatePaceMinPerKm * Double(times)
                }
            }
            return total > 0 ? total : defaultMinutes
        }
        if let w = s.strength, !w.exercises.isEmpty {
            let sec = w.exercises.reduce(0.0) { total, e in
                let sets = Double(max(1, e.sets ?? 1))
                let effort = Double(e.durationSec ?? (e.reps ?? 10) * 3)
                return total + sets * (effort + Double(e.restSec ?? 60))
            }
            return max(10, sec / 60)
        }
        return defaultMinutes
    }

    /// Durée d'une course telle que le plan la voulait : allégée à cause d'un autre sport → avant l'allègement ;
    /// allongée par la progression → sa durée d'origine au plus bas.
    static func plannedRunMinutes(of s: PlannedSession) -> Double {
        let m = minutes(of: s)
        guard let note = s.coachNote else { return m }
        if note == progressionUpNote { return m / (1 + progressionUpStep) }
        return ReplacementPlanner.isSportLightNote(note) ? m / ReplacementPlanner.lightFactor : m
    }

    /// Séance du plan faite dans Coach.
    static func item(session: PlannedSession, log: SessionLog) -> LoadItem {
        LoadItem(date: log.completedAt, minutes: minutes(of: session) * min(1, max(0, log.doneFraction ?? 1)),
                 effort: Double(log.rpe ?? session.role.expectedEffort), isRun: session.type == .run,
                 isStairs: session.isStairs)
    }

    /// Séance faite avec une autre app. `plannedAs` : séance du plan qu'elle a rendue faite d'elle-même
    /// (même type) ; un autre sport choisi comme séance du jour garde l'effort de sa famille.
    static func item(activity: HealthActivity, effort: Int?, plannedAs: PlannedSession?) -> LoadItem {
        let fallback = plannedAs.map { Double($0.role.expectedEffort) }
            ?? defaultEffort(ReplacementPlanner.intensity(of: activity, effort: nil))
        return LoadItem(date: activity.start, minutes: activity.durationSec / 60,
                        effort: effort.map(Double.init) ?? fallback,
                        isRun: plannedAs.map { $0.type == .run } ?? (activity.info.family == .run || activity.kind == "stairClimbing"),
                        isStairs: activity.kind == "stairClimbing"
                            || (plannedAs?.isStairs ?? false))
    }

    // MARK: Charge de la semaine

    /// Charge de la semaine qui précède `weekStart`, rapportée à la moyenne des semaines couvertes parmi
    /// les 4 qui précèdent `weekStart` (nil : données dans moins de 3 de ces semaines).
    static func ratio(_ items: [LoadItem], weekStart: Date) -> Double? {
        let week: Double = 7 * 86_400
        var byWeek = [Double](repeating: 0, count: weeks)
        var seen = Set<Int>()
        for i in items {
            let back = weekStart.timeIntervalSince(i.date)
            guard back > 0 else { continue }
            let w = Int(back / week)
            guard w < weeks else { continue }
            byWeek[w] += i.load
            seen.insert(w)
        }
        guard seen.count >= minWeeksWithData, let oldest = seen.max() else { return nil }
        let average = byWeek.reduce(0, +) / Double(oldest + 1)
        guard average > 0 else { return nil }
        return byWeek[0] / average
    }

    /// Décision de la semaine : règles de charge, risque et progression, puis la sécurité de la plus longue
    /// sortie (#179) sur toutes les courses à venir du plan. `declined` : séances dont un changement a été
    /// annulé à la main (la sécurité de la plus longue sortie s'applique quand même).
    /// `firstDay` : premier jour qu'une décision peut changer (le lendemain quand la semaine est déjà affichée :
    /// une séance ne change jamais le jour même) ; aujourd'hui par défaut.
    static func decide(items: [LoadItem], sessions: [PlannedSession], isDone: (String) -> Bool,
                       declined: Set<String> = [], risk: RiskLevel = .normal, progression: Double? = nil,
                       limits: ProgressionLimits = ProgressionLimits(), firstDay: Date? = nil, brake: Bool = false,
                       brakeNote: String = LoadPlanner.heartBrakeNote,
                       intervals: [IntervalResult]? = nil, intervalSignals: IntervalSignals = IntervalSignals(),
                       circuits: [CircuitResult] = [],
                       noVolumeIncrease: Bool = false, now: Date = .now) -> LoadDecision {
        // Frein (ou récupération en baisse, #186) : pas d'allongement, mais une baisse décidée lundi reste.
        let blocked = brake || noVolumeIncrease
        let factor = blocked ? progression.map { min($0, 1) } : progression
        var d = decideRules(items: items, sessions: sessions, isDone: isDone, declined: declined, risk: risk,
                            progression: factor, limits: limits, firstDay: firstDay, noIncrease: blocked, now: now)
        let cal = PlanWeeks.calendar(timeZone: Calendar.current.timeZone)
        guard let week = cal.dateInterval(of: .weekOfYear, for: now) else { return d }
        // Frein de la récupération du matin : la séance du jour passe par l'adaptation du jour (réglage,
        // « Garder le plan prévu ») ; le frein vise la prochaine séance dure, à partir de demain.
        var brakeFrom = cal.startOfDay(for: max(firstDay ?? now, now))
        if brakeNote == recoveryBrakeNote, let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) {
            brakeFrom = max(brakeFrom, tomorrow)
        }
        if brake, let hard = brakeTarget(sessions: sessions, changed: d.changed, isDone: isDone, declined: declined,
                                         week: week, today: brakeFrom) {
            d.changed[hard.id] = hard.lightened(note: brakeNote)
        }
        // Intervalles (#168, lot 2) : contenu choisi d'après la réussite des précédentes ; pas de hausse si frein,
        // fatigue, charge inhabituelle ou semaine trop chargée (en plus des signaux de `intervalSignals`).
        if let intervals {
            var signals = intervalSignals
            signals.noIncrease = signals.noIncrease || brake || (progression ?? 1) < 1 || d.risk == .high
                || (d.ratio ?? 0) > noProgressionRatio
            signals.volumeFactor = brake ? min(progression ?? 1, 1) : (progression ?? 1)
            // Risque à surveiller seul (28/12/2026, #168) : le volume est déjà retenu, l'intensité peut monter d'un seul cran.
            if d.risk == .elevated {
                signals.volumeFactor = 1
                signals.singleRung = true
            }
            if signals.sessionMinutes == nil { signals.sessionMinutes = limits.sessionMinutes }
            signals.hardShare = limits.margins.hardShare
            // Au moins 75 % de la course en facile (#169) : compté avec les footings tels qu'ils seront vraiment, après
            // le plafond de la plus longue sortie.
            let current = sessions.map { d.changed[$0.id] ?? $0 }
            let capped = cappedToLongestRun(items: items, sessions: current, isDone: isDone, declined: declined, week: week,
                                            now: now, cal: cal, ownChanges: Set(d.changed.keys), firstDay: firstDay, margins: limits.margins)
            for (id, s) in IntervalPlanner.adjusted(sessions: current, capped: capped, history: intervals,
                                                    signals: signals,
                                                    isDone: isDone, declined: declined, week: week,
                                                    firstDay: cal.startOfDay(for: max(firstDay ?? now, now)),
                                                    untouchable: Set(d.changed.keys), dropped: limits.dropped, now: now) {
                d.changed[id] = s
            }
        }
        // Martial cross (#188) : effort et repos des ateliers selon les circuits déjà faits, mêmes freins que les intervalles.
        let noCircuitIncrease = intervalSignals.noIncrease || blocked || (progression ?? 1) < 1 || d.risk != .normal
            || (d.ratio ?? 0) > noProgressionRatio
        for (id, s) in CircuitPlanner.adjusted(sessions: sessions.map { d.changed[$0.id] ?? $0 }, history: circuits,
                                               noIncrease: noCircuitIncrease, isDone: isDone, declined: declined, week: week,
                                               firstDay: cal.startOfDay(for: max(firstDay ?? now, now)),
                                               untouchable: Set(d.changed.keys), dropped: limits.dropped, now: now) {
            d.changed[id] = s
        }
        for (id, capped) in cappedToLongestRun(items: items, sessions: sessions.map { d.changed[$0.id] ?? $0 },
                                               isDone: isDone, declined: declined, week: week, now: now, cal: cal,
                                               ownChanges: Set(d.changed.keys), firstDay: firstDay, margins: limits.margins) {
            d.changed[id] = capped
        }
        return d
    }

    /// Frein (#168) : cœur plus haut que d'habitude au dernier footing → la prochaine séance dure de course ou de
    /// circuit de la semaine est allégée, une seule par semaine, sans re-alléger une séance déjà changée.
    private static func brakeTarget(sessions: [PlannedSession], changed: [String: PlannedSession],
                                    isDone: (String) -> Bool, declined: Set<String>, week: DateInterval,
                                    today: Date) -> PlannedSession? {
        let weekSessions = sessions.filter { s in s.dayStart.map { $0 >= week.start && $0 < week.end } ?? false }
        if weekSessions.contains(where: { brakeNotes.contains($0.coachNote ?? "") }) { return nil }
        func eligible(_ s: PlannedSession) -> Bool {
            guard let day = s.dayStart, day >= today, changed[s.id] == nil else { return false }
            guard !isDone(s.id), !declined.contains(s.id), !s.isGenerated, s.type != .strength, s.countsAsHard else { return false }
            return s.coachNote == nil || s.hasSoftCoachChange
        }
        let candidates: [PlannedSession] = weekSessions.filter(eligible)
        return candidates.min { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
    }

    /// Plus longue course des 30 jours qui précèdent `day` (escaliers exclus, courses futures ignorées), ou nil
    /// sans course dans cette fenêtre. Une course plus de 2 fois plus longue que toutes les autres (montre oubliée
    /// en marche) ne compte pas : la suivante sert de référence.
    static func longestRecentRun(_ items: [LoadItem], now: Date, day: Date? = nil, days: Double = longestRunDays) -> Double? {
        let end = min(day ?? now, now)
        let durations = items.filter { $0.isRun && !$0.isStairs && $0.date >= (day ?? now).addingTimeInterval(-days * 86_400)
                                       && $0.date < end }
            .map(\.minutes)
        return longest(durations)
    }

    /// La plus longue durée, sauf si elle dépasse 2 fois toutes les autres (montre oubliée en marche).
    static func longest(_ list: [Double]) -> Double? {
        let durations = list.sorted(by: >)
        guard let first = durations.first else { return nil }
        if durations.count >= 2, first > 2 * durations[1] { return durations[1] }
        return first
    }

    static let longestRunNote = "Raccourcie par le coach (plus longue que tes sorties récentes)"
    static let heartBrakeNote = "Allégée par le coach (cœur plus haut que d'habitude)"
    /// Frein venu de la récupération du matin (#186) : nettement en baisse.
    static let recoveryBrakeNote = "Allégée par le coach (récupération en baisse)"
    static let brakeNotes: Set<String> = [heartBrakeNote, recoveryBrakeNote]
    /// Reprise après plus de 30 jours sans course (décision du propriétaire du 07/12/2026, #179).
    static let restartCapMinutes = 30.0

    /// Sécurité (#179) : une course à venir de la semaine (toute course sauf escaliers et fractionné à répétitions)
    /// qui dépasse de plus de 10 % la plus longue course des 30 jours qui précèdent son jour est ramenée à ce
    /// plafond (15 min au moins), qu'elle vienne du plan ou d'une autre règle, même si une autre adaptation a été
    /// refusée. Sans course dans la fenêtre : rien. Une séance déjà changée par une règle forte (douleur,
    /// fatigue, sport la veille) ou refaite par le coach n'est pas touchée : ces règles ne font que raccourcir,
    /// et leur annulation doit retrouver leur propre version.
    static func cappedToLongestRun(items: [LoadItem], sessions: [PlannedSession], isDone: (String) -> Bool,
                                   declined: Set<String>, week: DateInterval, now: Date,
                                   cal: Calendar, ownChanges: Set<String> = [], firstDay: Date? = nil,
                                   margins: SafetyMargins = .normal) -> [String: PlannedSession] {
        let today = cal.startOfDay(for: max(firstDay ?? now, now))
        var changed: [String: PlannedSession] = [:]
        for s in sessions where s.type == .run && !s.isStairs
            && !(s.run?.blocks.contains { $0.iterations > 1 } ?? false)
            && (s.dayStart.map { $0 >= today && $0 >= week.start && $0 < week.end } ?? false) && !isDone(s.id)
            // Changée par la décision de cette semaine (charge, risque, progression : défaite et refaite ensemble)
            // ou faiblement : plafonnée aussi.
            && (s.coachNote == nil || s.hasSoftCoachChange || ownChanges.contains(s.id)) {
            let cap: Double
            if let longest = longestRecentRun(items, now: now, day: s.dayStart) {
                cap = max(15, (longest * (1 + margins.longestRunSpike)).rounded(.down))
            } else if items.contains(where: { $0.isRun && !$0.isStairs && $0.date < now }) {
                // A déjà couru, mais rien depuis plus de 30 jours : reprise limitée à 30 min par sortie ; ensuite,
                // la plus longue course récente reprend la main (+10 % par semaine).
                cap = restartCapMinutes
            } else { continue }  // n'a jamais couru : le plan tel quel
            let current = minutes(of: s)
            guard current > cap else { continue }
            // Séance déjà allégée (frein, semaine très chargée, charge inhabituelle) : sa note reste, pour qu'une
            // seule séance soit allégée par semaine (`brakeTarget`, `alreadyLight`).
            let kept: Set<String> = brakeNotes.union([heavyWeekNote, riskLightNote])
            let note = s.coachNote.flatMap { kept.contains($0) ? $0 : nil } ?? longestRunNote
            // Footing continu, avec ou sans l'échauffement d'une course facile en zone 2 au plus (#178) : seule la
            // durée change. Un tempo court encadré n'en est pas un : il devient la version facile ci-dessous.
            if let simple = s.run, simple.isContinuous {
                var copy = s
                copy.run = simple.retimedContinuous(to: cap)
                copy.coachNote = note
                changed[s.id] = copy
            } else {
                // Sortie au km, progressive ou en plusieurs parties : version continue et facile, sous le plafond
                // (arrondi aux 5 min inférieures, 15 min au moins).
                let target = max(15, (cap / 5).rounded(.down) * 5)
                let shorter = s.lightened(factor: target / Double(s.plannedMinutes ?? 40), note: note)
                if minutes(of: shorter) < current { changed[s.id] = shorter }
            }
        }
        return changed
    }

    /// Ce que le coach change cette semaine si la semaine dernière a été trop chargée, si le risque appris est
    /// élevé, ou selon la progression apprise. `risk` : niveau du risque de blessure appris (#166).
    private static func decideRules(items: [LoadItem], sessions: [PlannedSession], isDone: (String) -> Bool,
                       declined: Set<String> = [], risk: RiskLevel = .normal, progression: Double? = nil,
                       limits: ProgressionLimits = ProgressionLimits(), firstDay: Date? = nil, noIncrease: Bool = false,
                       now: Date = .now) -> LoadDecision {
        let cal = PlanWeeks.calendar(timeZone: Calendar.current.timeZone)
        guard let thisWeek = cal.dateInterval(of: .weekOfYear, for: now) else { return LoadDecision(risk: risk) }
        var d = LoadDecision(ratio: ratio(items, weekStart: thisWeek.start), risk: risk)
        let r = d.ratio ?? 0
        let loadTooHigh = r > noProgressionRatio
        // Le risque appris n'agit pas après une semaine plus légère que d'habitude (récupération, reprise).
        var activeRisk: RiskLevel = (d.ratio ?? 1) < 1 ? .normal : risk
        // Risque élevé sans vraie surcharge (28/12/2026, #168) : une semaine que le plan veut déjà légère n'est pas coupée
        // une 2e fois, et le risque coupe au plus une fois toutes les 4 semaines. Il empêche alors seulement la hausse.
        if activeRisk == .high, !loadTooHigh, isPlannedLighter(sessions, week: thisWeek)
            || wasCutForRisk(sessions, before: thisWeek.start, cal: cal) {
            activeRisk = .elevated
        }
        d.risk = activeRisk
        guard loadTooHigh || activeRisk >= .elevated else {
            // Sans modèle (`progression` nil), seule la reprise en douceur après une coupure peut agir.
            d.changed = progressed(items: items, sessions: sessions, factor: progression, isDone: isDone,
                                   declined: declined, limits: limits, week: thisWeek, firstDay: firstDay,
                                   noIncrease: noIncrease, now: now, cal: cal)
            return d
        }
        let softNoteNow = loadTooHigh ? softNote : softRiskNote
        let today = cal.startOfDay(for: max(firstDay ?? now, now))
        // Semaine [lundi ; lundi suivant[ : `DateInterval.contains` inclurait le lundi suivant.
        func inWeek(_ s: PlannedSession, _ w: DateInterval) -> Bool { s.dayStart.map { $0 >= w.start && $0 < w.end } ?? false }
        let upcoming = sessions
            .filter { s in inWeek(s, thisWeek) && (s.dayStart ?? .distantPast) >= today }
            .sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
        func free(_ s: PlannedSession) -> Bool { !isDone(s.id) && !declined.contains(s.id) && s.isFreeForCoach }

        // Très chargée : la première séance dure ou clé à venir, et seulement elle.
        // Risque seul : la première séance dure de course ou de circuit (pas le renfo).
        // Une séance déjà faite aujourd'hui ne bloque pas l'allègement de la suivante.
        let alreadyLight = sessions.contains { inWeek($0, thisWeek) && ($0.coachNote == heavyWeekNote || $0.coachNote == riskLightNote) }
        if r > lightenRatio || activeRisk == .high, !alreadyLight,
           // Séance générée sautée (#235) : l'allègement passe à la séance dure suivante du plan.
           let hard = upcoming.first(where: { !isDone($0.id) && !$0.isGenerated && ($0.countsAsHard || $0.isKey)
                                              && (r > lightenRatio || $0.type != .strength)
                                              // Risque seul, sans surcharge (28/12/2026) : les séances rapides restent, sans
                                              // hausse, et les autres courses perdent 15 % plus bas. Seul un circuit s'allège.
                                              && (loadTooHigh || $0.type != .run) }),
           free(hard) {
            if r > lightenRatio {
                d.changed[hard.id] = hard.lightened(note: heavyWeekNote)
            } else if hard.type != .run {
                d.changed[hard.id] = hard.lightened(note: riskLightNote)  // circuit : version calme
            } else if let light = shortened(hard, by: ReplacementPlanner.lightFactor, note: riskLightNote)
                        ?? withoutIntensity(hard, note: riskLightNote) {
                // Fractionné court (5 × 3 min, #175) : à durée égale, l'intensité part quand même.
                d.changed[hard.id] = light
            }
        }
        // La course de cette semaine ne dépasse pas celle de la semaine dernière (séances non changées).
        guard let lastStart = cal.date(byAdding: .day, value: -7, to: thisWeek.start) else { return d }
        let lastWeek = DateInterval(start: lastStart, end: thisWeek.start)
        let reference = sessions.filter { $0.type == .run && inWeek($0, lastWeek) && $0.coachNote == nil }
        for s in upcoming where s.type == .run && d.changed[s.id] == nil && free(s) && s.coachNote == nil {
            if s.role == .quality {
                // Risque à surveiller sans surcharge : l'intensité peut monter d'un cran (`IntervalPlanner`), le volume non.
                if !loadTooHigh, activeRisk == .elevated { continue }
                // Escaliers, intervalles : même contenu (et même consigne) que la même séance de la semaine
                // dernière, si celle-ci a plus de répétitions ou plus de temps d'effort (montées libres comprises).
                if let same = reference.first(where: { $0.role == .quality && $0.title == s.title }),
                   let run = s.run, let before = same.run, workAmount(run) > workAmount(before),
                   minutes(of: same) <= minutes(of: s) {
                    var copy = s
                    copy.run = same.run
                    copy.notes = same.notes
                    copy.coachNote = softNoteNow
                    d.changed[s.id] = copy
                }
            } else if let planned = s.plannedMinutes,
                      let before = reference.filter({ $0.role == s.role }).compactMap(\.plannedMinutes).max(),
                      planned > before {
                // Jamais plus longue : le minimum de 15 min de `lightened` ne s'applique pas à une course plus
                // courte (#175).
                if let shorter = shortened(s, by: Double(before) / Double(planned), note: softNoteNow) {
                    d.changed[s.id] = shorter
                }
            }
        }
        // Risque élevé : les courses faciles et longues à venir perdent 15 % de leur durée (durée estimée pour
        // une sortie écrite en km). Si la règle de charge les a déjà plafonnées, la plus courte des deux reste.
        if activeRisk == .high {
            // La sortie longue dynamique aussi : elle devient facile.
            for s in upcoming where s.type == .run && (s.role != .quality || s.title == SessionKind.longRunProgressive.label)
                && free(s) && s.coachNote == nil {
                guard let shorter = shortened(s, by: riskVolumeFactor, note: riskVolumeNote) else { continue }
                if let existing = d.changed[s.id], minutes(of: existing) <= minutes(of: shorter) { continue }
                d.changed[s.id] = shorter
            }
        }
        return d
    }

    /// Course prévue cette semaine sous 90 % de celle de la semaine d'avant : récupération ou affûtage voulus par le plan.
    /// Une semaine déjà coupée pour le risque n'est pas « voulue légère » : recalculée mercredi, la coupe de lundi reste.
    static func isPlannedLighter(_ sessions: [PlannedSession], week: DateInterval) -> Bool {
        guard !sessions.contains(where: { s in
            (s.coachNote == riskLightNote || s.coachNote == riskVolumeNote) && (s.dayStart.map { $0 >= week.start && $0 < week.end } ?? false)
        }) else { return false }
        func planned(_ start: Date, _ end: Date) -> Double {
            sessions.filter { s in s.type == .run && (s.dayStart.map { $0 >= start && $0 < end } ?? false) }
                .reduce(0) { $0 + plannedRunMinutes(of: $1) }
        }
        let before = planned(week.start.addingTimeInterval(-7 * 86_400), week.start)
        return before > 0 && planned(week.start, week.end) < before * 0.90
    }

    /// Une séance des 3 semaines d'avant a déjà été allégée ou raccourcie à cause du risque.
    static func wasCutForRisk(_ sessions: [PlannedSession], before start: Date, cal: Calendar) -> Bool {
        guard let from = cal.date(byAdding: .day, value: -21, to: start) else { return false }
        return sessions.contains { s in
            (s.coachNote == riskLightNote || s.coachNote == riskVolumeNote) && (s.dayStart.map { $0 >= from && $0 < start } ?? false)
        }
    }

    /// Progression apprise (#168) : footings et sorties longues à venir ajustés pour que le volume de course
    /// de la semaine vise « course de la semaine dernière × `factor` ». Rien si une autre règle a changé une
    /// séance de la semaine (douleur, fatigue, remplacement : pas de rattrapage), ni en semaine que le plan
    /// veut plus légère (récupération, affûtage). Semaine dernière sans course : reprise en douceur (−15 %).
    /// À la hausse (minute entière inférieure) : au plus +30 % sur la semaine (la hausse apprise, si la fatigue l'a
    /// fait descendre sous 10 %), +30 % par séance, +10 % de la plus longue sortie des 30 derniers jours, les durées
    /// maximales des réglages, et un footing reste sous le seuil d'une sortie longue.
    static func progressed(items: [LoadItem], sessions: [PlannedSession], factor: Double?, isDone: (String) -> Bool,
                           declined: Set<String>, limits: ProgressionLimits = ProgressionLimits(), week: DateInterval,
                           firstDay: Date? = nil, noIncrease: Bool = false, now: Date, cal: Calendar) -> [String: PlannedSession] {
        let lastWeekInterval = DateInterval(start: week.start.addingTimeInterval(-7 * 86_400), end: week.start)
        // Semaine [lundi ; lundi suivant[ : `DateInterval.contains` inclurait le lundi suivant.
        func inWeek(_ s: PlannedSession, _ w: DateInterval) -> Bool { s.dayStart.map { $0 >= w.start && $0 < w.end } ?? false }
        let thisWeek = sessions.filter { inWeek($0, week) }
        // Une autre règle a changé la semaine : la progression n'ajoute rien. Le frein n'empêche que les hausses
        // (`noIncrease`) : une baisse décidée lundi reste appliquée.
        guard !thisWeek.contains(where: { s in s.coachNote.map { !progressionNotes.contains($0) && !brakeNotes.contains($0)
            // Réglage d'allure ou de vitesse, renfo ou circuit plus dur un matin en forme : le temps de course ne bouge pas.
            && $0 != RunTest.paceNote && $0 != RunTest.speedNote && $0 != MartialCardio.note
            && !($0 == Recovery.harderNote && s.type != .run)
            && !IntervalPlanner.notes.contains($0) && !CircuitPlanner.notes.contains($0)
            // Autre sport (#230) : la séance allégée ou déplacée reste telle quelle, les autres courses progressent.
            && !ReplacementPlanner.isSportLightNote($0) && !$0.hasPrefix(ReplacementPlanner.movedPrefix)
            // Sortie longue ramenée après une sortie longue remplacée (#243) : elle reste, les footings progressent.
            && !ReplacementPlanner.isLongRunReplacedNote($0) } ?? false })
        else { return [:] }
        // Minutes retirées à cause d'un autre sport : comptées comme prévues, jamais données aux autres courses.
        let lightenedAway = thisWeek.filter { $0.type == .run && ReplacementPlanner.isSportLightNote($0.coachNote ?? "") }
            .reduce(0) { $0 + plannedRunMinutes(of: $1) - minutes(of: $1) }
        func runMinutes(_ list: [PlannedSession]) -> Double { list.filter { $0.type == .run }.reduce(0) { $0 + minutes(of: $1) } }
        // (Remise dans le plan pendant un recalcul : déjà comptée.)
        let present = Set(sessions.map(\.id))
        let droppedRuns = limits.droppedRuns.filter { !present.contains($0.id) }
        // Courses supprimées un jour « pas dispo » (#232) : comptées comme prévues cette semaine et la semaine dernière.
        // Rien n'est rattrapé, et la semaine suivante ne baisse pas parce que l'utilisateur a prévenu.
        func dropped(_ w: DateInterval) -> Double {
            droppedRuns.filter { inWeek($0, w) }.reduce(0) { $0 + plannedRunMinutes(of: $1) }
        }
        let plannedNow = runMinutes(thisWeek) + lightenedAway + dropped(week)
        // Semaine d'avant telle que prévue par le plan : une séance allongée par la progression compte pour sa
        // durée d'origine au plus bas (÷ 1,30), sinon la semaine suivante paraîtrait toujours plus légère.
        let plannedBefore = sessions.filter { $0.type == .run && inWeek($0, lastWeekInterval) }.reduce(0) { total, s in
            total + plannedRunMinutes(of: s)
        } + dropped(lastWeekInterval)
        // Semaine voulue nettement plus légère par le plan (récupération à 65 %, affûtage) : jamais d'allongement.
        // Sortie longue ramenée après un remplacement (#243) : comparaison sans les sorties longues des deux semaines
        // (la baisse vient du remplacement, pas d'une semaine voulue légère).
        let longRunCapped = thisWeek.contains { $0.role == .longRun && ReplacementPlanner.isLongRunReplacedNote($0.coachNote ?? "") }
        func longRuns(_ w: DateInterval) -> Double {
            (sessions + droppedRuns).filter { $0.type == .run && $0.role == .longRun && inWeek($0, w) }.reduce(0) { $0 + plannedRunMinutes(of: $1) }
        }
        let lighterWeek = longRunCapped
            ? plannedBefore - longRuns(lastWeekInterval) > 0
                && plannedNow - longRuns(week) < (plannedBefore - longRuns(lastWeekInterval)) * 0.90
            : plannedBefore > 0 && plannedNow < plannedBefore * 0.90
        func runDone(from start: Date, to end: Date) -> Double {
            items.filter { $0.isRun && $0.date >= start && $0.date < end }.reduce(0) { $0 + $1.minutes }
        }
        let doneBefore = runDone(from: lastWeekInterval.start, to: lastWeekInterval.end)
        // Reprise : semaine dernière sans course après des semaines avec course (vraie coupure, pas un début).
        let restart = doneBefore == 0
            && runDone(from: lastWeekInterval.start.addingTimeInterval(-21 * 86_400), to: lastWeekInterval.start) > 0
        guard restart || (factor != nil && doneBefore > 0) else { return [:] }
        // Hausse apprise descendue sous 10 % (fatigue signalée) : elle s'applique ; sinon +30 % (moins à partir de 50 ans, #210).
        let increase = limits.weeklyIncrease < CoachMemory.maxWeeklyIncrease ? limits.weeklyIncrease : limits.learnedIncrease
        let cap = doneBefore * (1 + increase)
        let target = restart ? 0 : doneBefore * min(factor ?? 1, 1 + increase)

        let today = cal.startOfDay(for: max(firstDay ?? now, now))
        let adjustable = thisWeek.filter { s in
            guard s.type == .run, s.role == .easyRun || s.role == .longRun, (s.dayStart ?? .distantPast) >= today,
                  !isDone(s.id), !declined.contains(s.id), s.coachNote == nil, let run = s.run else { return false }
            // Footing ou sortie longue d'un seul bloc continu, au temps (échauffement d'une course facile compris,
            // #178) : seule sa durée change.
            return run.isContinuous
        }.sorted { a, b in
            // La sortie longue d'abord : elle reçoit sa part avant les footings.
            if (a.role == .longRun) != (b.role == .longRun) { return a.role == .longRun }
            return (a.startDate ?? .distantPast) < (b.startDate ?? .distantPast)
        }
        let adjustableMinutes = adjustable.reduce(0) { $0 + minutes(of: $1) }
        // Volume de la semaine : courses déjà faites (durée réelle, hors plan comprises) + toutes les courses
        // prévues non faites, sautées ou refusées comprises (leur temps n'est jamais redistribué : pas de rattrapage).
        // Une course en gris le jour d'une course prévue non faite (#236) : sûrement elle, pas marquée « séance du
        // jour ». Ses minutes sont déjà dans `doneNow` : elles sont retirées du prévu de ce jour, jamais plus
        // (un échauffement coupé court laisse le reste de la course à faire).
        let notDoneByDay = Dictionary(grouping: thisWeek.filter { $0.type == .run && !isDone($0.id) }, by: \.dayStart)
        var greyForPlanned = 0.0
        let notDoneRun = notDoneByDay.reduce(0.0) { total, entry in
            let planned = entry.value.reduce(0) { $0 + minutes(of: $1) }
            let grey = items.filter { i in
                i.isRun && i.isExtra && (entry.key.map { cal.isDate(i.date, inSameDayAs: $0) } ?? false)
            }.reduce(0) { $0 + $1.minutes }
            greyForPlanned += min(planned, grey)
            return total + max(0, planned - grey)
        }
        let doneNow = runDone(from: week.start, to: week.end)
        let weekVolume = doneNow + notDoneRun + lightenedAway + dropped(week)
        guard plannedNow > 0, adjustableMinutes > 0 else { return [:] }
        let wanted = restart ? 1 - progressionStep : 1 + (target - weekVolume) / adjustableMinutes
        let scale = min(1 + progressionUpStep, max(1 - progressionStep, wanted))
        // Des courses manquées ou remplacées par un autre sport la semaine dernière ne font pas raccourcir celle-ci
        // quand le modèle veut pousser (#230) : le plan reste. Seulement si au moins la moitié a été courue et si la
        // semaine en cours ne dépasse pas ce qui était prévu, et si le plan ne s'éloigne pas de ce qui est vraiment
        // couru (au plus 1,3 × la moyenne des 4 dernières semaines).
        let missedSome = plannedBefore > 0 && doneBefore < plannedBefore && doneBefore >= plannedBefore * 0.5
            && plannedNow <= runDone(from: week.start.addingTimeInterval(-28 * 86_400), to: week.start) / 4 * noProgressionRatio
        // (Les minutes en gris d'une course prévue ne sont pas de l'avance, #236.)
        let aheadNow = doneNow - greyForPlanned > thisWeek.filter { $0.type == .run && isDone($0.id) }.reduce(0) { $0 + minutes(of: $1) } + 5
        if !restart, scale < 1, (factor ?? 0) >= 1, missedSome, !aheadNow { return [:] }
        // Semaine dernière plus légère, voulue par le plan ou raccourcie par le coach lui-même par prudence (#168, B) : son
        // petit volume ne sert pas de référence, une coupe n'en entraîne pas une autre. Seulement si l'essentiel a été
        // couru et si le plan ne dépasse pas 1,3 × la moyenne courue des 4 dernières semaines.
        let earlier = DateInterval(start: lastWeekInterval.start.addingTimeInterval(-7 * 86_400), end: lastWeekInterval.start)
        let plannedEarlier = sessions.filter { $0.type == .run && inWeek($0, earlier) }
            .reduce(0) { $0 + plannedRunMinutes(of: $1) } + dropped(earlier)
        let lighterByPlan = plannedBefore < plannedEarlier * 0.90
        let cutByCoach = sessions.contains { s in
            s.type == .run && inWeek(s, lastWeekInterval) && isDone(s.id) && [riskVolumeNote, riskLightNote, longestRunNote].contains(s.coachNote)
        }
        if !restart, scale < 1, (factor ?? 0) >= 1, !aheadNow, lighterByPlan || cutByCoach, doneBefore >= plannedBefore * 0.5,
           plannedNow <= runDone(from: week.start.addingTimeInterval(-28 * 86_400), to: week.start) / 4 * noProgressionRatio { return [:] }
        let longest = longestRecentRun(items, now: now)  // progression : référence d'aujourd'hui
        guard abs(scale - 1) >= progressionMinimumChange, !((lighterWeek || noIncrease) && scale > 1) else { return [:] }

        var changed: [String: PlannedSession] = [:]
        // Seule la durée change : zone, consignes et contenu restent ceux du plan.
        func resize(_ s: PlannedSession, to new: Double, note: String) -> PlannedSession? {
            guard let run = s.run else { return nil }
            var copy = s
            copy.run = run.retimedContinuous(to: new)
            copy.coachNote = note
            return minutes(of: copy) == new ? copy : nil
        }
        if scale > 1 {
            // Hausse : à la minute près, chaque séance au plus +30 %, tant que la semaine reste sous la cible.
            var budget = min(target, cap) - weekVolume
            // Un footing ne dépasse jamais la sortie longue de la semaine (après son propre allongement).
            var weekLongRun = thisWeek.filter { $0.type == .run && $0.role == .longRun }.map { minutes(of: $0) }.max()
            for s in adjustable where budget >= minimumSessionChange {
                let current = minutes(of: s)
                guard current > 0 else { continue }
                let maxForKind = s.role == .longRun ? (limits.longRunMinutes ?? .infinity)
                    : min(limits.sessionMinutes ?? .infinity, Double(ReplacementPlanner.longRunMinutes - 5),
                          weekLongRun ?? .infinity)
                // Aucune course de référence sur 30 jours (escaliers seuls, par exemple) : pas d'allongement.
                let spike = longest.map { $0 * (1 + limits.margins.longestRunSpike) } ?? current
                let step = min(current * progressionUpStep, budget)
                let new = min(current + step, maxForKind, spike).rounded(.down)
                guard new - current >= minimumSessionChange,
                      let resized = resize(s, to: new, note: progressionUpNote) else { continue }
                budget -= new - current
                changed[s.id] = resized
                if s.role == .longRun { weekLongRun = max(weekLongRun ?? 0, new) }
            }
        } else {
            // Baisse : chaque séance au plus −15 % (minute entière supérieure), jusqu'à la cible.
            var need = restart ? Double.infinity : weekVolume - target
            // À la baisse, les footings d'abord et la sortie longue en dernier : un footing ne la dépasse jamais.
            let downOrder = adjustable.filter { $0.role != .longRun } + adjustable.filter { $0.role == .longRun }
            for s in downOrder where need >= minimumSessionChange {
                let current = minutes(of: s)
                guard current > 0 else { continue }
                let new = max(15, (current - min(current * progressionStep, need)).rounded(.up))
                guard current - new >= minimumSessionChange,
                      let resized = resize(s, to: new, note: restart ? progressionRestartNote : progressionDownNote) else { continue }
                need -= current - new
                changed[s.id] = resized
            }
        }
        return changed
    }

    /// Séance raccourcie à `factor` de sa durée (estimée pour une sortie en km), ou nil si elle ne serait pas
    /// strictement plus courte (minimum de 15 min de `lightened`, durée nulle) : le risque n'allonge jamais.
    static func shortened(_ s: PlannedSession, by factor: Double, note: String) -> PlannedSession? {
        let current = minutes(of: s)
        let base = Double(s.plannedMinutes ?? 40)
        guard current > 0, base > 0 else { return nil }
        let shorter = s.lightened(factor: current * factor / base, note: note)
        return minutes(of: shorter) < current ? shorter : nil
    }

    /// Séance de qualité en version facile, sans intensité, à durée égale au plus (#175) : nil si la version facile
    /// serait plus longue (minimum de 15 min de `lightened`) ou si la séance n'est pas une séance de qualité
    /// (un footing de 15 min reste tel quel).
    static func withoutIntensity(_ s: PlannedSession, note: String) -> PlannedSession? {
        guard s.type == .run, s.role == .quality else { return nil }
        let current = minutes(of: s)
        let base = Double(s.plannedMinutes ?? 40)
        guard current > 0, base > 0 else { return nil }
        let easy = s.lightened(factor: current * ReplacementPlanner.lightFactor / base, note: note)
        return minutes(of: easy) <= current ? easy : nil
    }

    /// Travail d'une séance de qualité : répétitions d'effort, puis secondes d'effort au temps.
    /// Une montée « libre » (on appuie en haut) compte comme une répétition, sans durée.
    struct WorkAmount: Comparable {
        let reps: Int
        let seconds: Double
        static func < (a: WorkAmount, b: WorkAmount) -> Bool { (a.reps, a.seconds) < (b.reps, b.seconds) }
    }

    static func workAmount(_ run: RunWorkout) -> WorkAmount {
        var reps = 0
        var seconds = 0.0
        for b in run.blocks {
            for step in b.steps where step.purpose == "work" {
                let n = max(1, b.iterations)
                reps += n
                seconds += (step.goal.seconds ?? 0) * Double(n)
            }
        }
        return WorkAmount(reps: reps, seconds: seconds)
    }

    // MARK: Ressenti d'un sport fait ailleurs (« trop dur » / « trop facile », #44)

    /// Séance fictive qui porte l'effort par défaut de la famille du sport : dur 8, modéré 6.
    /// Un sport calme (marche, yoga…) ne compte pas : il ne dit rien de la course ni du renfo.
    static func feedbackEntry(activity a: HealthActivity, rpe: Int) -> FeedbackEntry? {
        let type: SessionType
        switch ReplacementPlanner.intensity(of: a, effort: nil) {
        case .hard: type = .circuit      // séance de qualité : effort prévu 8
        case .moderate: type = .strength // renfo : effort prévu 6
        case .easy: return nil
        }
        let session = PlannedSession(id: ExtraActivityPlanner.key(a.id), date: Day.key(a.start), type: type,
                                     title: a.info.label)
        let log = SessionLog(id: UUID(), sessionId: session.id, completedAt: a.start, rpe: rpe, note: nil,
                             sets: nil, title: a.info.label, kind: nil)
        return FeedbackEntry(session: session, log: log)
    }

    // MARK: Niveau de course

    /// `excluded` : courses reliées à une séance de qualité (escaliers, intervalles), pas représentatives.
    static func runLevel(_ activities: [HealthActivity], excluded: Set<String> = [], now: Date) -> RunLevel {
        let from = now.addingTimeInterval(-Double(levelDays) * 86_400)
        let runs = activities.compactMap { a -> (pace: Double, km: Double)? in
            guard a.info.family == .run, !excluded.contains(a.id), a.start >= from, a.start <= now,
                  a.minutes >= minRunMinutes, let km = a.distanceKm, km > 0 else { return nil }
            let pace = a.durationSec / km
            return paceBounds.contains(pace) ? (pace, km) : nil
        }
        let paces = runs.map(\.pace).sorted()
        guard !paces.isEmpty else { return RunLevel() }
        let mid = paces.count / 2
        let median = paces.count % 2 == 1 ? paces[mid] : (paces[mid - 1] + paces[mid]) / 2
        let best = runs.filter { $0.km >= minBestRunKm }.map(\.pace).min()
        return RunLevel(typicalPaceSecPerKm: median.rounded(), bestPaceSecPerKm: best?.rounded())
    }
}

// MARK: Recalcul de la semaine (#182)

extension LoadPlanner {
    /// Décision précédente de la semaine rouverte avant un recalcul : les séances à venir (après `today`) sont remises
    /// comme avant pour être recalculées (frein, seconde chance, plafond de la plus longue sortie à jour), même quand
    /// une séance changée de la semaine est déjà faite. Séances faites ou du jour : leur changement reste (jamais
    /// changé le jour même). Séance générée : remise comme avant même le jour même (#235), sauf en cours.
    /// Une séance reprise depuis par une autre règle garde son suivi, pour pouvoir revenir si elle disparaît.
    /// `kept` : suivi à garder dans la nouvelle décision.
    static func reopened(_ existing: ActivityChoices.Adaptation, in plan: TrainingPlan, isDone: (String) -> Bool,
                         today: Date, isRunning: (String) -> Bool = { _ in false })
        -> (plan: TrainingPlan, kept: ActivityChoices.Adaptation) {
        var later = existing
        var kept = ActivityChoices.Adaptation()
        // Date actuelle de la séance (elle a pu être déplacée depuis le changement).
        func day(_ id: String, _ fallback: Date?) -> Date {
            plan.sessions.first { $0.id == id }?.dayStart ?? fallback ?? .distantPast
        }
        later.originals = existing.originals.filter { o in
            !isDone(o.id) && (day(o.id, o.dayStart) > today || (o.isGenerated && !isRunning(o.id)))
        }
        later.created = existing.created.filter { id in
            !isDone(id) && (plan.sessions.first { $0.id == id }?.dayStart ?? .distantPast) > today
        }
        let current = ReplacementPlanner.undo(later, in: plan, isDone: isDone)
        for o in existing.originals where !later.originals.contains(where: { $0.id == o.id }) {
            kept.originals.append(o)
            kept.lightNotes[o.id] = existing.lightNotes[o.id]
        }
        kept.created = existing.created.filter { !later.created.contains($0) }
        for o in later.originals {
            if let s = current.sessions.first(where: { $0.id == o.id }), s.coachNote != o.coachNote {
                kept.originals.append(o)
                kept.lightNotes[o.id] = existing.lightNotes[o.id]
            }
        }
        return (current, kept)
    }

    /// Applique les changements de la semaine sur `sessions`, en partant du suivi gardé (`reopened`). Une séance
    /// déjà suivie n'est pas reprise, sauf si sa note du coach n'est plus celle du suivi mais une autre note faible
    /// (#182) : elle est recalculée (plafond de la plus longue sortie compris), et garde sa version d'origine pour
    /// l'annulation. `mayChange` : jamais une séance générée à la demande (#235).
    static func applying(_ changes: [String: PlannedSession], to sessions: [PlannedSession],
                         kept: ActivityChoices.Adaptation, mayChange: (PlannedSession) -> Bool)
        -> (sessions: [PlannedSession], adaptation: ActivityChoices.Adaptation) {
        var sessions = sessions
        var adaptation = kept
        for (id, new) in changes.sorted(by: { $0.key < $1.key }) {
            guard let i = sessions.firstIndex(where: { $0.id == id }), mayChange(sessions[i]) else { continue }
            if let marker = adaptation.lightNotes[id] {
                // Marqueur obsolète : une autre note faible a remplacé celle du coach avant le recalcul.
                let s = sessions[i]
                guard s.coachNote != marker, s.hasSoftCoachChange,
                      adaptation.originals.contains(where: { $0.id == id }) else { continue }
            } else {
                adaptation.originals.append(sessions[i])
            }
            adaptation.lightNotes[id] = new.coachNote
            sessions[i] = new
        }
        return (sessions, adaptation)
    }
}
