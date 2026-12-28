// ProgressionModel.swift — modèle de progression appris sur l'utilisateur (#168, lot 1 : course).
// Décisions et valeurs : commentaire de #168 du 07/12/2026. Fonctions pures, testées dans ProgressionModelTests.
//
// - Indice de forme : vitesse ÷ FC moyenne d'un footing continu et facile (même vitesse pour un cœur plus
//   calme = forme en hausse), en % de la médiane des premiers footings.
// - Modèle forme–fatigue (Banister) : performance = base + k1 × forme − k2 × fatigue, où forme et fatigue
//   sont les charges des jours précédents (durée × ressenti, comme #115) qui s'effacent avec τ1 et τ2.
// - Étape 1 : τ1 = 42 j, τ2 = 7 j, k2 = 2 × k1 fixés ; base et k1 appris. Étape 2 : τ1, τ2, k1, k2 appris.
//   Moindres carrés, les indices récents comptant plus. Pas de modèle valide → le coach suit le plan.
// - Décision du lundi : charge de la semaine = semaine dernière × f (0,85 à 1,30) ; le f qui donne la
//   meilleure performance prévue dans 3 semaines, le plus haut à égalité (ambitieux), sans que la fatigue
//   dépasse 110 % de la plus haute des 12 dernières semaines. Sous 1 : seulement si garder la charge dépasse ce
//   plafond (28/12/2026, banc de sportifs fictifs #165).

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
    /// Part des écarts d'indice expliquée par le modèle (R² pondéré, 0 à 1).
    var quality: Double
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
    /// Choix de la semaine : de −15 % à +30 % (décision du propriétaire du 07/12/2026, #168).
    static let factors: [Double] = [0.85, 0.90, 0.95, 1.00, 1.05, 1.10, 1.15, 1.20, 1.25, 1.30]
    static let horizonDays = 21
    static let fatigueCeiling = 1.10
    static let fatigueWindowDays = 84
    /// Écart de performance prévue (en points d'indice) en dessous duquel deux choix sont à égalité.
    static let tieTolerance = 0.01
    /// Le modèle ne décide que s'il explique au moins 20 % des écarts d'indice, sur au moins 3 semaines.
    static let minimumQuality = 0.2
    static let minimumSpanDays = 21.0
    /// Les indices des 14 premiers jours de charge connus ne servent pas (forme et fatigue partent de 0).
    static let warmupDays = 14
    static let minRunMinutes = 20.0
    static let maxRunMinutes = 75.0
    static let plausibleHR: ClosedRange<Double> = 90...200
    /// Indice écarté s'il s'éloigne de la médiane de plus de 3 écarts médians (capteur, chaleur, côtes).
    static let outlierMADs = 3.0
    /// Allures retenues : 4:00 à 9:00 par km.
    static let paceBounds: ClosedRange<Double> = 240...540
    static let referenceCount = 5

    // MARK: Indice de forme

    /// Vitesse (m/min) ÷ FC moyenne d'une course de 20 à 75 min (sorties longues exclues : dérive cardiaque),
    /// ou nil si elle ne convient pas.
    static func rawIndex(_ a: HealthActivity) -> Double? {
        guard a.info.family == .run, a.durationSec >= minRunMinutes * 60, a.durationSec <= maxRunMinutes * 60,
              let km = a.distanceKm, km > 0, let hr = a.avgHR, plausibleHR.contains(hr),
              paceBounds.contains(a.durationSec / km) else { return nil }
        return km * 1000 / (a.durationSec / 60) / hr
    }

    /// Niveau de départ : médiane des premiers indices (au plus 5), dans l'ordre chronologique.
    static func reference(_ raw: [FormSample]) -> Double? {
        median(raw.sorted { $0.date < $1.date }.prefix(referenceCount).map(\.index))
    }

    /// Indices bruts des courses faciles (`excluded` : courses reliées à une séance de qualité).
    /// `keepLow` : garde les indices très bas (cœur très haut : maladie, chaleur), utile au frein.
    static func rawSamples(_ activities: [HealthActivity], excluded: Set<String>, keepLow: Bool = false) -> [FormSample] {
        let all = activities.filter { !excluded.contains($0.id) }
            .compactMap { a in rawIndex(a).map { FormSample(date: a.start, index: $0) } }
            .sorted { $0.date < $1.date }
        let values = all.map(\.index)
        guard let m = median(values) else { return all }
        // Écart médian nul (indices presque tous égaux) : 1 % de la médiane, pour écarter quand même un pic.
        let mad = median(values.map { abs($0 - m) }) ?? 0
        let spread = mad > 0 ? mad : abs(m) * 0.01
        guard spread > 0 else { return all }
        return all.filter { $0.index - m <= outlierMADs * spread && (keepLow || m - $0.index <= outlierMADs * spread) }
    }

    static func median(_ values: [Double]) -> Double? {
        let v = values.sorted()
        guard !v.isEmpty else { return nil }
        return v.count % 2 == 1 ? v[v.count / 2] : (v[v.count / 2 - 1] + v[v.count / 2]) / 2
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
                  d >= warmupDays, d <= loads.count else { return nil }
            let age = max(0, now.timeIntervalSince(s.date) / 86_400)
            return (d, s.index, pow(0.5, age / halfLifeDays))
        }
        guard points.count >= stage1Minimum,
              Double((points.map(\.day).max() ?? 0) - (points.map(\.day).min() ?? 0)) >= minimumSpanDays else { return nil }
        let y = points.map(\.y), w = points.map(\.weight)
        let totalWeight = w.reduce(0, +)
        let meanY = zip(y, w).reduce(0) { $0 + $1.0 * $1.1 } / totalWeight
        let variance = zip(y, w).reduce(0) { $0 + $1.1 * ($1.0 - meanY) * ($1.0 - meanY) }
        func quality(_ error: Double) -> Double { variance > 0 ? max(0, 1 - error / variance) : 0 }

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
            var p = ProgressionParams(base: c[0], k1: c[1], k2: defaultRatio * c[1], tau1: defaultTau1,
                                      tau2: defaultTau2, stage: 1, samples: points.count, reference: reference, quality: 0)
            let e = sse(p, f0, g0)
            p.quality = quality(e)
            best = (p, e)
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
                    var p = ProgressionParams(base: c[0], k1: c[1], k2: c[2], tau1: t1, tau2: t2, stage: 2,
                                              samples: points.count, reference: reference, quality: 0)
                    let e = sse(p, f, g)
                    p.quality = quality(e)
                    if e < (stage2?.error ?? .infinity) { stage2 = (p, e) }
                }
            }
            if let stage2 { best = stage2 }
        }
        return best?.params
    }

    // MARK: Décision de la semaine

    // MARK: Entre deux lundis (#168, décision du 07/12/2026)

    /// Seconde chance de pousser en milieu de semaine : les 2 derniers indices au-dessus de la prévision d'au
    /// moins 2 points, et la fatigue des 7 derniers jours sous le plafond.
    static let midweekMargin = 2.0
    /// Hausse de plus accordée par la seconde chance (dans la limite de +30 %).
    static let midweekBonus = 0.10
    /// Frein : dernier footing au moins 3 points sous la prévision (cœur plus haut que d'habitude pour l'allure).
    static let brakeMargin = 3.0
    /// Le dernier footing doit dater de 3 jours au plus pour freiner.
    static let brakeRecentDays = 3

    /// Écart (indice mesuré − indice prévu) de chaque indice. `loads` : charges par jour depuis `start`.
    static func residuals(_ p: ProgressionParams, loads: [Double], start: Date, samples: [FormSample],
                          cal: Calendar) -> [(date: Date, value: Double)] {
        let f = component(loads, tau: p.tau1), g = component(loads, tau: p.tau2)
        let first = cal.startOfDay(for: start)
        return samples.compactMap { s in
            guard let d = cal.dateComponents([.day], from: first, to: cal.startOfDay(for: s.date)).day,
                  d >= 0, d < f.count else { return nil }
            return (s.date, s.index - predict(p, fitness: f[d], fatigue: g[d]))
        }.sorted { $0.date < $1.date }
    }

    /// Seconde chance : les 2 derniers indices nettement au-dessus de la prévision, fatigue sous le plafond.
    /// `since` : le dernier indice doit être plus récent (lundi de la semaine : des indices déjà connus lundi
    /// ont déjà compté dans le facteur de la semaine).
    static func deservesMidweekPush(_ p: ProgressionParams, loads: [Double], start: Date, samples: [FormSample],
                                    since: Date? = nil, cal: Calendar) -> Bool {
        let last = residuals(p, loads: loads, start: start, samples: samples, cal: cal).suffix(2)
        guard last.count == 2, last.allSatisfy({ $0.value >= midweekMargin }) else { return false }
        if let since, let newest = last.last, newest.date < since { return false }
        return fatigueUnderCeiling(p, loads: loads)
    }

    /// Fatigue des 7 derniers jours sous 110 % de la plus haute des 12 semaines d'avant.
    static func fatigueUnderCeiling(_ p: ProgressionParams, loads: [Double]) -> Bool {
        let g = component(loads, tau: p.tau2)
        let means = weeklyMeans(Array(g.suffix(fatigueWindowDays)))
        guard let now = means.last, let top = means.dropLast(7).max() else { return false }
        return now <= top * fatigueCeiling
    }

    /// Frein : le dernier footing (3 jours au plus) est nettement sous la prévision.
    static func needsBrake(_ p: ProgressionParams, loads: [Double], start: Date, samples: [FormSample],
                           now: Date, cal: Calendar) -> Bool {
        guard let last = residuals(p, loads: loads, start: start, samples: samples, cal: cal).last,
              let days = cal.dateComponents([.day], from: cal.startOfDay(for: last.date), to: cal.startOfDay(for: now)).day,
              days <= brakeRecentDays else { return false }
        return last.value <= -brakeMargin
    }

    /// Le modèle est-il assez fiable pour décider ? (au moins 20 % des écarts expliqués)
    static func isReliable(_ p: ProgressionParams) -> Bool { p.quality >= minimumQuality }

    /// Moyennes glissantes sur 7 jours (la fatigue réelle a des pics les jours de séance ; la simulation,
    /// elle, étale la charge : on compare des moyennes sur 7 jours des deux côtés).
    static func weeklyMeans(_ values: [Double]) -> [Double] {
        guard values.count >= 7 else { return [] }
        return (6..<values.count).map { i in values[(i - 6)...i].reduce(0, +) / 7 }
    }

    /// Facteur de charge de la semaine qui commence le lendemain du dernier jour de `loads` (charges par
    /// jour jusqu'à dimanche). Le plus haut à égalité de performance prévue (ambitieux). 0,85 si aucun choix
    /// ne reste sous le plafond de fatigue. Nil si la semaine dernière est vide ou si aucune fatigue n'est connue.
    static func weeklyFactor(_ p: ProgressionParams, loads: [Double]) -> Double? {
        let lastWeek = loads.suffix(7).reduce(0, +)
        guard lastWeek > 0 else { return nil }
        let f = component(loads, tau: p.tau1), g = component(loads, tau: p.tau2)
        let ceiling = weeklyMeans(Array(g.suffix(fatigueWindowDays))).max().map { $0 * fatigueCeiling } ?? 0
        guard ceiling > 0, let fNow = f.last, let gNow = g.last else { return nil }

        var choices: [(factor: Double, performance: Double)] = []
        let fDecay = exp(-1 / p.tau1), gDecay = exp(-1 / p.tau2)
        for factor in factors {
            let daily = lastWeek * factor / 7
            var fit = fNow, fat = gNow
            var fatigue: [Double] = []
            for _ in 0..<horizonDays {
                fit = (fit + daily) * fDecay
                fat = (fat + daily) * gDecay
                fatigue.append(fat)
            }
            // Toutes les fenêtres de 7 jours qui touchent la semaine à venir, y compris les 6 jours passés.
            if (weeklyMeans(Array(g.suffix(6)) + fatigue).max() ?? 0) <= ceiling {
                choices.append((factor, predict(p, fitness: fit, fatigue: fat)))
            }
        }
        // Pas de baisse sans vraie fatigue (#168, B) : à 3 semaines, s'alléger paraît souvent meilleur (effet d'un
        // affûtage), et le coach baissait alors chaque lundi. Il ne baisse que si garder la charge dépasse le plafond.
        if choices.contains(where: { $0.factor >= 1 }) { choices.removeAll { $0.factor < 1 } }
        guard let top = choices.map(\.performance).max() else { return factors.first }
        return choices.filter { $0.performance >= top - tieTolerance }.map(\.factor).max()
    }
}
