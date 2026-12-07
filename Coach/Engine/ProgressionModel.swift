// ProgressionModel.swift — modèle de progression appris sur l'utilisateur (#168, lot 1 : course).
// Décisions et valeurs : commentaire de #168 du 07/12/2026. Fonctions pures, testées dans ProgressionModelTests.
//
// - Indice de forme : vitesse ÷ FC moyenne d'un footing continu et facile (même vitesse pour un cœur plus
//   calme = forme en hausse), en % de la médiane des premiers footings.
// - Modèle forme–fatigue (Banister) : performance = base + k1 × forme − k2 × fatigue, où forme et fatigue
//   sont les charges des jours précédents (durée × ressenti, comme #115) qui s'effacent avec τ1 et τ2.
// - Étape 1 : τ1 = 42 j, τ2 = 7 j, k2 = 2 × k1 fixés ; base et k1 appris. Étape 2 : τ1, τ2, k1, k2 appris.
//   Moindres carrés, les indices récents comptant plus. Pas de modèle valide → le coach suit le plan.
// - Décision du lundi : charge de la semaine = semaine dernière × f (0,85 à 1,10) ; le f qui donne la
//   meilleure performance prévue dans 3 semaines, le plus haut à égalité (ambitieux), sans que la fatigue
//   dépasse 110 % de la plus haute des 12 dernières semaines.

import Foundation

/// Un indice de forme, en % du niveau de départ.
struct FormSample: Equatable {
    var date: Date
    var index: Double
}

/// Ce que le coach a appris de la progression de l'utilisateur. Gardé dans `CoachMemory` (chiffré, sur l'appareil).
struct ProgressionParams: Codable, Equatable {
    var base: Double
    var k1: Double
    var k2: Double
    var tau1: Double
    var tau2: Double
    /// 1 : τ1, τ2 et k2/k1 fixés ; 2 : tout appris.
    var stage: Int
    /// Nombre d'indices utilisés.
    var samples: Int
    /// Vitesse ÷ FC du niveau de départ (100 %).
    var reference: Double
}

enum ProgressionModel {
    static let defaultTau1 = 42.0
    static let defaultTau2 = 7.0
    static let defaultRatio = 2.0
    static let tau1Grid: [Double] = [28, 35, 42, 50, 60]
    static let tau2Grid: [Double] = [4, 7, 10, 14]
    static let stage1Minimum = 6
    static let stage2Minimum = 15
    static let stage2SpanDays = 42.0
    static let halfLifeDays = 90.0
    static let factors: [Double] = [0.85, 0.90, 0.95, 1.00, 1.05, 1.10]
    static let horizonDays = 21
    static let fatigueCeiling = 1.10
    static let fatigueWindowDays = 84
    /// Écart de performance prévue (en points d'indice) en dessous duquel deux choix sont à égalité.
    static let tieTolerance = 0.1
    static let minRunMinutes = 20.0
    /// Allures retenues : 4:00 à 9:00 par km.
    static let paceBounds: ClosedRange<Double> = 240...540
    static let referenceCount = 5

    // MARK: Indice de forme

    /// Vitesse (m/min) ÷ FC moyenne d'une course continue d'au moins 20 min, ou nil si elle ne convient pas.
    static func rawIndex(_ a: HealthActivity) -> Double? {
        guard a.info.family == .run, a.durationSec >= minRunMinutes * 60, let km = a.distanceKm, km > 0,
              let hr = a.avgHR, hr > 0, paceBounds.contains(a.durationSec / km) else { return nil }
        return km * 1000 / (a.durationSec / 60) / hr
    }

    /// Niveau de départ : médiane des premiers indices (au plus 5), dans l'ordre chronologique.
    static func reference(_ raw: [FormSample]) -> Double? {
        let first = raw.sorted { $0.date < $1.date }.prefix(referenceCount).map(\.index).sorted()
        guard !first.isEmpty else { return nil }
        let mid = first.count / 2
        return first.count % 2 == 1 ? first[mid] : (first[mid - 1] + first[mid]) / 2
    }

    /// Indices bruts des courses faciles (`excluded` : courses reliées à une séance de qualité).
    static func rawSamples(_ activities: [HealthActivity], excluded: Set<String>) -> [FormSample] {
        activities.filter { !excluded.contains($0.id) }
            .compactMap { a in rawIndex(a).map { FormSample(date: a.start, index: $0) } }
            .sorted { $0.date < $1.date }
    }

    // MARK: Charges et composantes

    /// Charge de chaque jour de `start` à `end` (inclus), index 0 = `start`.
    static func dailyLoads(_ items: [LoadItem], from start: Date, through end: Date, cal: Calendar) -> [Double] {
        let first = cal.startOfDay(for: start)
        let days = (cal.dateComponents([.day], from: first, to: cal.startOfDay(for: end)).day ?? -1) + 1
        guard days > 0 else { return [] }
        var loads = Array(repeating: 0.0, count: days)
        for i in items {
            guard let d = cal.dateComponents([.day], from: first, to: cal.startOfDay(for: i.date)).day,
                  d >= 0, d < days else { continue }
            loads[d] += i.load
        }
        return loads
    }

    /// Forme ou fatigue au début de chaque jour : charges des jours précédents, effacées avec `tau`.
    /// Une valeur de plus que `loads` : la dernière est le lendemain du dernier jour.
    static func component(_ loads: [Double], tau: Double) -> [Double] {
        let decay = exp(-1 / tau)
        var values = [0.0]
        for w in loads { values.append((values[values.count - 1] + w) * decay) }
        return values
    }

    static func predict(_ p: ProgressionParams, fitness: Double, fatigue: Double) -> Double {
        p.base + p.k1 * fitness - p.k2 * fatigue
    }

    // MARK: Apprentissage

    /// Moindres carrés pondérés : coefficients de `rows` (une ligne par indice) qui expliquent `y`.
    static func solve(_ rows: [[Double]], _ y: [Double], weights: [Double]) -> [Double]? {
        guard let n = rows.first?.count, rows.count >= n else { return nil }
        var a = Array(repeating: Array(repeating: 0.0, count: n + 1), count: n)
        for (r, row) in rows.enumerated() {
            for i in 0..<n {
                for j in 0..<n { a[i][j] += weights[r] * row[i] * row[j] }
                a[i][n] += weights[r] * row[i] * y[r]
            }
        }
        // Élimination de Gauss avec pivot partiel.
        for col in 0..<n {
            guard let pivot = (col..<n).max(by: { abs(a[$0][col]) < abs(a[$1][col]) }),
                  abs(a[pivot][col]) > 1e-12 else { return nil }
            a.swapAt(col, pivot)
            for r in 0..<n where r != col {
                let f = a[r][col] / a[col][col]
                for c in col...n { a[r][c] -= f * a[col][c] }
            }
        }
        return (0..<n).map { a[$0][n] / a[$0][$0] }
    }

    /// Réglages appris. `loads` : charges par jour depuis `start` ; `samples` : indices en % (dates dans la période).
    static func fit(loads: [Double], start: Date, samples: [FormSample], reference: Double, now: Date,
                    cal: Calendar) -> ProgressionParams? {
        let first = cal.startOfDay(for: start)
        let points: [(day: Int, y: Double, weight: Double)] = samples.compactMap { s in
            guard let d = cal.dateComponents([.day], from: first, to: cal.startOfDay(for: s.date)).day,
                  d >= 0, d <= loads.count else { return nil }
            let age = max(0, now.timeIntervalSince(s.date) / 86_400)
            return (d, s.index, pow(0.5, age / halfLifeDays))
        }
        guard points.count >= stage1Minimum else { return nil }
        let y = points.map(\.y), w = points.map(\.weight)

        func sse(_ p: ProgressionParams, _ f: [Double], _ g: [Double]) -> Double {
            points.enumerated().reduce(0) { total, e in
                let err = predict(p, fitness: f[e.element.day], fatigue: g[e.element.day]) - e.element.y
                return total + e.element.weight * err * err
            }
        }

        // Étape 1 : τ et rapport fixés.
        let f0 = component(loads, tau: defaultTau1), g0 = component(loads, tau: defaultTau2)
        var best: (params: ProgressionParams, error: Double)?
        if let c = solve(points.map { [1, f0[$0.day] - defaultRatio * g0[$0.day]] }, y, weights: w), c[1] > 0 {
            let p = ProgressionParams(base: c[0], k1: c[1], k2: defaultRatio * c[1], tau1: defaultTau1,
                                      tau2: defaultTau2, stage: 1, samples: points.count, reference: reference)
            best = (p, sse(p, f0, g0))
        }

        // Étape 2 : tout appris, si assez d'indices sur assez longtemps.
        let span = Double((points.map(\.day).max() ?? 0) - (points.map(\.day).min() ?? 0))
        if points.count >= stage2Minimum, span >= stage2SpanDays {
            var stage2: (params: ProgressionParams, error: Double)?
            for t1 in tau1Grid {
                for t2 in tau2Grid where t2 < t1 {
                    let f = component(loads, tau: t1), g = component(loads, tau: t2)
                    // Valide : k1 > 0, k2 > 0, et l'entraînement régulier fait progresser à terme (k1 τ1 > k2 τ2).
                    guard let c = solve(points.map { [1, f[$0.day], -g[$0.day]] }, y, weights: w),
                          c[1] > 0, c[2] > 0, c[1] * t1 > c[2] * t2 else { continue }
                    let p = ProgressionParams(base: c[0], k1: c[1], k2: c[2], tau1: t1, tau2: t2, stage: 2,
                                              samples: points.count, reference: reference)
                    let e = sse(p, f, g)
                    if e < (stage2?.error ?? .infinity) { stage2 = (p, e) }
                }
            }
            if let stage2 { best = stage2 }
        }
        return best?.params
    }

    // MARK: Décision de la semaine

    /// Facteur de charge de la semaine qui commence le lendemain du dernier jour de `loads` (charges par
    /// jour jusqu'à dimanche). Nil si la semaine dernière est vide ou si aucune fatigue n'est connue.
    static func weeklyFactor(_ p: ProgressionParams, loads: [Double]) -> Double? {
        let lastWeek = loads.suffix(7).reduce(0, +)
        guard lastWeek > 0 else { return nil }
        let f = component(loads, tau: p.tau1), g = component(loads, tau: p.tau2)
        let ceiling = g.suffix(fatigueWindowDays).max().map { $0 * fatigueCeiling } ?? 0
        guard ceiling > 0, let fNow = f.last, let gNow = g.last else { return nil }

        var choices: [(factor: Double, performance: Double)] = []
        for factor in factors {
            let daily = lastWeek * factor / 7
            let fDecay = exp(-1 / p.tau1), gDecay = exp(-1 / p.tau2)
            var fit = fNow, fat = gNow, tooTired = false
            for _ in 0..<horizonDays {
                fit = (fit + daily) * fDecay
                fat = (fat + daily) * gDecay
                if fat > ceiling { tooTired = true }
            }
            if !tooTired { choices.append((factor, predict(p, fitness: fit, fatigue: fat))) }
        }
        guard let top = choices.map(\.performance).max() else { return factors.first }
        return choices.filter { $0.performance >= top - tieTolerance }.map(\.factor).max()
    }
}
