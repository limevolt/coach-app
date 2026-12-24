// InjuryRisk.swift — risque de blessure appris sur des données publiques (#166).
// Le modèle (5 modèles Core ML, `InjuryRiskModel`) a appris sur les carnets de coureurs de Lövdal et al.
// (2021, CC0) ; ce fichier construit ses 33 entrées exactement comme le script `ml/EntrainerRisqueBlessure.swift`
// et décide du niveau de risque. Fonctions pures, une règle = un test (InjuryRiskTests).
//
// Conventions du jeu de données, vérifiées (#166) :
// - une ligne par jour ; chaque ligne décrit les 3 semaines qui précèdent ce jour, S0 = la plus récente ;
// - rapport des km = km S0 ÷ km S1 (et S1 ÷ S2, S0 ÷ S2) ; semaine précédente à 0 km : division par 0,000001 ;
// - chaque entrée est comparée aux jours précédents de la personne (écart à leur moyenne ÷ leur écart type),
//   jamais au futur ; au moins 8 jours précédents.
// Règles du coach, validées par le propriétaire (#166, 07/12/2026) :
// - le score du jour est comparé aux scores des 12 semaines précédentes de la personne, pas à un seuil fixe ;
// - dans ses 10 % les plus hauts : risque élevé ; dans ses 25 % les plus hauts : risque à surveiller ;
// - rien avant 3 semaines de scores ; niveau décidé le lundi pour toute la semaine (gardé par PlanStore) ;
// - écart volontaire au script : les 3 premières semaines de données ne servent pas de référence (leurs
//   semaines S1 et S2 tombent avant le début de l'historique lu et vaudraient 0, d'où des rapports de km
//   énormes qui fausseraient les habitudes pour toujours).

import Foundation

enum RiskSport: Equatable {
    /// Course et escaliers : séances, km, km intenses, séances dures.
    case run
    /// Renfo : « séances de renfo ».
    case strength
    /// Autres sports (martial cross, vélo, squash…) : « heures d'autres sports ».
    case other
}

/// Une séance faite, vue par le modèle de risque.
struct RiskItem: Equatable {
    var date: Date
    var sport: RiskSport
    var minutes: Double
    var km: Double = 0
    /// Km en zone 3 et plus (`ZoneTime.intenseKm`).
    var intenseKm: Double = 0
    /// Séance dure (`HeartRateZones.isHardSession`).
    var hard: Bool = false
    /// Ressenti de 1 à 10, s'il est connu.
    var effort: Double? = nil
}

enum RiskLevel: Int, Comparable {
    case normal, elevated, high
    static func < (a: RiskLevel, b: RiskLevel) -> Bool { a.rawValue < b.rawValue }
}

enum InjuryRisk {
    /// Mesures d'une semaine, dans l'ordre des entrées du modèle.
    static let measures = ["seances", "joursRepos", "km", "kmMaxJour", "kmIntenses", "seancesDures",
                           "seancesRenfo", "heuresAutresSports", "effortMoyen", "effortMax"]
    static let ratioNames = ["rapportKmS0S1", "rapportKmS1S2", "rapportKmS0S2"]
    /// Les 33 entrées du modèle.
    static var inputNames: [String] { (0..<3).flatMap { w in measures.map { "\($0)S\(w)" } } + ratioNames }

    static let zeroKmDivisor = 1e-6
    /// Jours précédents nécessaires pour comparer une entrée aux habitudes (comme à l'entraînement).
    static let minimumHistoryDays = 8
    /// Rien n'est décidé avant 3 semaines de scores.
    static let warmupDays = 21
    /// Scores de référence : les 12 semaines précédentes.
    static let scoreWindowDays = 84
    static let highShare = 0.90
    static let elevatedShare = 0.75
    /// Données utilisées pour le risque : 20 semaines avant lundi (12 de scores, 3 de démarrage des
    /// habitudes, 3 de fenêtre, 8 jours d'historique minimum, marge).
    static let historyDays = 140

    // MARK: Séances

    /// Sport d'une séance Santé : course et escaliers comptent comme course.
    static func sport(of a: HealthActivity) -> RiskSport {
        if a.info.family == .run || a.kind == "stairClimbing" { return .run }
        // HIIT et cross training (souvent le martial cross enregistré par la montre) : autres sports.
        if a.kind == "hiit" || a.kind == "crossTraining" { return .other }
        return a.info.family == .strength ? .strength : .other
    }

    /// Sport d'une séance du plan : un circuit (martial cross, HIIT) compte dans les autres sports.
    static func sport(of s: PlannedSession) -> RiskSport {
        switch s.type {
        case .run: return .run
        case .strength: return .strength
        case .circuit: return .other
        }
    }

    /// Séance enregistrée dans Santé (par la montre ou une autre app). `session` : séance du plan qu'elle
    /// représente, si elle est connue ; `zoneTime` : temps en zones (#172), si la FC est connue.
    static func item(activity a: HealthActivity, session: PlannedSession?, rpe: Int?, zoneTime: ZoneTime?) -> RiskItem {
        let kind = session.map { Self.sport(of: $0) } ?? Self.sport(of: a)
        let isRun = kind == .run
        return RiskItem(date: a.start, sport: kind, minutes: a.durationSec / 60,
                        km: isRun ? (a.distanceKm ?? 0) : 0,
                        intenseKm: isRun ? (zoneTime?.intenseKm(distanceKm: a.distanceKm) ?? 0) : 0,
                        hard: isRun && HeartRateZones.isHardSession(zoneTime: zoneTime,
                                                                    plannedIntense: session?.role == .quality
                                                                        || ReplacementPlanner.isHardStairs(a),
                                                                    rpe: rpe),
                        effort: rpe.map(Double.init))
    }

    /// Séance du plan faite dans Coach sans enregistrement Santé : pas de distance ni de FC connues.
    static func item(session s: PlannedSession, log: SessionLog) -> RiskItem {
        let kind = Self.sport(of: s)
        return RiskItem(date: log.completedAt, sport: kind,
                        minutes: LoadPlanner.minutes(of: s) * min(1, max(0, log.doneFraction ?? 1)),
                        hard: kind == .run && HeartRateZones.isHardSession(zoneTime: nil,
                                                                             plannedIntense: s.role == .quality,
                                                                             rpe: log.rpe),
                        effort: log.rpe.map(Double.init))
    }

    /// Niveau de risque de la semaine qui commence `weekStart` : score de ce jour (3 semaines précédentes)
    /// comparé aux scores des 12 semaines d'avant. Seules les séances des `historyDays` jours avant lundi
    /// comptent. `score` : le modèle (nil si une entrée manque).
    static func level(items: [RiskItem], weekStart: Date, cal: Calendar,
                      score: ([String: Double]) -> Double?) -> RiskLevel {
        let start = cal.startOfDay(for: weekStart)
        guard let from = cal.date(byAdding: .day, value: -scoreWindowDays, to: start),
              let oldest = cal.date(byAdding: .day, value: -historyDays, to: start) else { return .normal }
        let recent = items.filter { $0.date >= oldest && $0.date < start }
        let rows = standardizedInputs(recent, through: start, cal: cal).filter { $0.day >= from }
        let scores = rows.compactMap { row in score(row.inputs).map { (day: row.day, score: $0) } }
        return level(scores: scores, today: start, cal: cal)
    }

    // MARK: Entrées brutes

    /// Mesures de la semaine [start ; start + 7 jours).
    static func week(_ items: [RiskItem], from start: Date, cal: Calendar) -> [Double] {
        guard let end = cal.date(byAdding: .day, value: 7, to: start) else { return Array(repeating: 0, count: measures.count) }
        let inWeek = items.filter { $0.date >= start && $0.date < end }
        let runs = inWeek.filter { $0.sport == .run }
        var kmByDay: [Date: Double] = [:]
        for r in runs { kmByDay[cal.startOfDay(for: r.date), default: 0] += r.km }
        let activeDays = Set(inWeek.map { cal.startOfDay(for: $0.date) }).count
        let efforts = inWeek.compactMap(\.effort)
        return [
            Double(runs.count),
            Double(max(0, 7 - activeDays)),
            runs.reduce(0) { $0 + $1.km },
            kmByDay.values.max() ?? 0,
            runs.reduce(0) { $0 + $1.intenseKm },
            Double(runs.filter(\.hard).count),
            Double(inWeek.filter { $0.sport == .strength }.count),
            inWeek.filter { $0.sport == .other }.reduce(0) { $0 + $1.minutes } / 60,
            efforts.isEmpty ? 0 : efforts.reduce(0, +) / Double(efforts.count),
            efforts.max() ?? 0,
        ]
    }

    /// Rapport des km comme dans le jeu de données : division par 0,000001 si la semaine de référence est à 0.
    static func kmRatio(_ km: Double, over reference: Double) -> Double {
        km / (reference == 0 ? zeroKmDivisor : reference)
    }

    /// Les 33 entrées brutes du jour `day` : les 3 semaines qui précèdent ce jour (le jour lui-même exclu).
    static func rawInputs(_ items: [RiskItem], day: Date, cal: Calendar) -> [Double] {
        let start = cal.startOfDay(for: day)
        let weeks = (0..<3).map { w -> [Double] in
            let from = cal.date(byAdding: .day, value: -7 * (w + 1), to: start) ?? start
            return week(items, from: from, cal: cal)
        }
        let km = weeks.map { $0[2] }
        return weeks.flatMap { $0 } + [kmRatio(km[0], over: km[1]), kmRatio(km[1], over: km[2]),
                                       kmRatio(km[0], over: km[2])]
    }

    // MARK: Entrées comparées aux habitudes

    /// Pour chaque jour, 3 semaines après la première séance et jusqu'à `lastDay` : entrées brutes comparées aux jours
    /// précédents (écart à leur moyenne ÷ leur écart type, méthode de Welford ; 0 si l'écart type est nul).
    /// Ne renvoie que les jours qui ont au moins `minimumHistoryDays` jours précédents.
    static func standardizedInputs(_ items: [RiskItem], through lastDay: Date,
                                   cal: Calendar) -> [(day: Date, inputs: [String: Double])] {
        guard let first = items.map(\.date).min(),
              var day = cal.date(byAdding: .day, value: 21, to: cal.startOfDay(for: first)) else { return [] }
        let names = inputNames
        let lastStart = cal.startOfDay(for: lastDay)
        var count = 0.0
        var means = Array(repeating: 0.0, count: names.count)
        var squares = Array(repeating: 0.0, count: names.count)
        var result: [(day: Date, inputs: [String: Double])] = []
        while day <= lastStart {
            let raw = rawInputs(items, day: day, cal: cal)
            if Int(count) >= minimumHistoryDays {
                var inputs: [String: Double] = [:]
                for k in names.indices {
                    let sd = count >= 2 ? (squares[k] / (count - 1)).squareRoot() : 0
                    inputs[names[k]] = sd > 1e-9 ? (raw[k] - means[k]) / sd : 0
                }
                result.append((day, inputs))
            }
            count += 1
            for k in names.indices {
                let delta = raw[k] - means[k]
                means[k] += delta / count
                squares[k] += delta * (raw[k] - means[k])
            }
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    // MARK: Niveau de risque

    /// Niveau du score du jour, comparé aux scores des 12 semaines précédentes (au moins 3 semaines).
    static func level(scores: [(day: Date, score: Double)], today: Date, cal: Calendar) -> RiskLevel {
        let todayStart = cal.startOfDay(for: today)
        guard let current = scores.first(where: { cal.isDate($0.day, inSameDayAs: todayStart) })?.score,
              let from = cal.date(byAdding: .day, value: -scoreWindowDays, to: todayStart) else { return .normal }
        let past = scores.filter { $0.day >= from && $0.day < todayStart }.map(\.score)
        guard past.count >= warmupDays else { return .normal }
        let share = Double(past.filter { $0 < current }.count) / Double(past.count)
        if share >= highShare { return .high }
        if share >= elevatedShare { return .elevated }
        return .normal
    }
}
