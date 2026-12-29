// RaceForecast.swift — point de forme avant l'épreuve (#168, C, décision du propriétaire du 28/12/2026).
// Fonctions pures, une règle = un test (RaceForecastTests).
//
// - Temps estimé : formule de Riegel, temps × (distance ÷ 3 km)^1,07, depuis le test de référence (le meilleur des 2
//   derniers). Exposant un peu plus prudent que le 1,06 d'origine.
// - Réglé sur les temps de Vickers et Vertosick (2016, 2 303 coureurs amateurs, CC BY / CC0) : du 5 au 10 km (500
//   coureurs) et du 5 km au semi (821), le milieu est juste à 1 % près ; au marathon (430), il faut ajouter 5 %, et 9 %
//   à ceux qui courent peu (3 h par semaine ou moins).
// - Fourchette : de − 5 à + 7 % jusqu'au semi, de − 5 à + 9 % au-delà. Environ 2 coureurs sur 3 y tombent. Leurs temps
//   partent d'un 5 km : aucun 3 km dans ces données.
// - Jour J : à partir de 3 tests sur 6 semaines ou plus (deux tests : trop de hasard), la moitié du progrès mesuré se
//   poursuit, 5 % au plus. Jamais de baisse prévue.
// - Verdict : « dans les temps » si le temps visé est entre le milieu et le bas de la fourchette. Seulement avec un temps
//   visé et un parcours plat : le relief change tout, le temps donné est alors
//   « l'équivalent sur le plat ».
// - Vitesse qui stagne : moins de 1 % gagné en deux intervalles de test (au moins 6 semaines). Le coach change alors un
//   levier : intervalles deux crans à la fois après une séance ressentie 8 ou moins, + 30 % d'effort au plus, avec les
//   mêmes freins que d'habitude (fatigue, douleur, charge).

import Foundation

struct RaceForecast: Equatable {
    enum Status: Equatable { case ahead, onTrack, behind }

    /// Temps prévu le jour J, en secondes : du plus rapide au plus lent.
    var seconds: ClosedRange<Double>
    var status: Status?
    /// Temps visé, en secondes (avec un verdict seulement).
    var target: Double?
    /// Parcours qui monte : le temps est l'équivalent sur le plat.
    var isFlatEquivalent: Bool
    /// Plus longue course récente et durée à atteindre avant l'épreuve, en minutes.
    var longestRun: Int?
    var longRunGoal: Int?
    var stalls: Bool

    static let exponent = 1.07
    static let keptTrend = 0.5
    static let maxGain = 0.05
    static let stallGain = 0.01
    static let stallDays = 42

    /// Temps équivalent sur `km` d'un 3 km couru en `seconds`.
    static func equivalent(_ seconds: Double, km: Double) -> Double {
        seconds * pow(km / (RunTest.meters / 1000), exponent)
    }

    /// Part à enlever (rapide) et à ajouter (lent) au temps estimé.
    static func margins(km: Double) -> (fast: Double, slow: Double) {
        switch km {
        case ..<22: return (0.05, 0.07)
        default: return (0.05, 0.09)
        }
    }

    /// Au-delà du semi, la formule est trop optimiste, plus encore avec peu de course par semaine : + 5 % au marathon à
    /// partir de 5 h par semaine, + 9 % à 3 h ou moins, progressif entre les deux et entre le semi et le marathon.
    static func enduranceFactor(km: Double, weeklyMinutes: Double?) -> Double {
        let far = min(1, max(0, (km - 21.1) / 21.1))
        let low = min(1, max(0, (300 - (weeklyMinutes ?? 0)) / 120))
        return 1 + far * (0.05 + 0.04 * low)
    }

    /// Course habituelle par semaine : moyenne des 4 plus grosses des 10 dernières semaines. L'affûtage ne la fait pas baisser.
    static func habitualMinutes(_ runs: [LoadItem], now: Date) -> Double {
        var weeks = [Double](repeating: 0, count: 10)
        for r in runs where r.date <= now {
            let w = Int(now.timeIntervalSince(r.date) / (7 * 86_400))
            if weeks.indices.contains(w) { weeks[w] += r.minutes }
        }
        return weeks.sorted(by: >).prefix(4).reduce(0, +) / 4
    }

    /// nil : pas de distance, pas de test valable (`reference`), ou épreuve passée.
    static func make(goal: GoalProfile?, raceDay: Date, tests: [RunTestResult], reference: RunTestResult?,
                     longestRun: Double?, longRunGoal: Int? = nil, weeklyMinutes: Double? = nil, now: Date, cal: Calendar = .current) -> RaceForecast? {
        guard let goal, let km = goal.km, km >= 1, let reference,
              let left = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: raceDay)).day,
              left >= 0 else { return nil }
        let gain = expectedGain(tests, reference: reference, daysLeft: left, cal: cal)
        let time = equivalent(reference.seconds, km: km) * enduranceFactor(km: km, weeklyMinutes: weeklyMinutes) * (1 - gain)
        let m = margins(km: km)
        let range = time * (1 - m.fast)...time * (1 + m.slow)
        let climbs = goal.effectiveTerrain?.climbs ?? false
        var status: Status?
        var aimed: Double?
        if !climbs, goal.ambition == .targetTime, let target = goal.targetSeconds.map(Double.init) {
            aimed = target
            status = target > range.upperBound ? .ahead : (target < time ? .behind : .onTrack)
        }
        return RaceForecast(seconds: range, status: status, target: aimed, isFlatEquivalent: climbs,
                            longestRun: longestRun.map { Int($0.rounded(.down)) }, longRunGoal: longRunGoal ?? goal.longRunMinutes,
                            stalls: isStalling(tests, now: now, cal: cal))
    }

    /// Tests qui comptent, dans l'ordre, encore assez récents pour mesurer une tendance.
    private static func recent(_ tests: [RunTestResult], until end: Date, cal: Calendar) -> [(day: Date, seconds: Double)] {
        tests.filter { $0.confirmed != false }.compactMap { t in PlanDate.date(t.date).map { ($0, t.seconds) } }
            .filter { t in
                let age = cal.dateComponents([.day], from: cal.startOfDay(for: t.0), to: cal.startOfDay(for: end)).day ?? .max
                return age >= 0 && age <= RunTest.referenceMaxAgeDays + RunTest.intervalDays
            }
            .sorted { $0.0 < $1.0 }.map { (day: $0.0, seconds: $0.1) }
    }

    /// Progrès attendu d'ici l'épreuve (0 à 5 %).
    static func expectedGain(_ tests: [RunTestResult], reference: RunTestResult, daysLeft: Int, cal: Calendar = .current) -> Double {
        guard let end = PlanDate.date(reference.date) else { return 0 }
        let list = recent(tests, until: end, cal: cal)
        guard list.count >= 3, let first = list.first, first.seconds > 0,
              let span = cal.dateComponents([.day], from: first.day, to: end).day, span >= stallDays else { return 0 }
        let perDay = (1 - reference.seconds / first.seconds) / Double(span)
        return min(maxGain, max(0, perDay * Double(daysLeft) * keptTrend))
    }

    /// Les 2 derniers tests n'apportent pas 1 % de mieux que ceux d'avant, sur au moins 6 semaines.
    static func isStalling(_ tests: [RunTestResult], now: Date, cal: Calendar = .current) -> Bool {
        let list = recent(tests, until: now, cal: cal)
        guard list.count >= 3, let last = list.last,
              (cal.dateComponents([.day], from: last.day, to: now).day ?? .max) <= stallDays else { return false }
        let start = list[list.count - 3]
        guard (cal.dateComponents([.day], from: start.day, to: last.day).day ?? 0) >= stallDays else { return false }
        return min(list[list.count - 2].seconds, last.seconds) > start.seconds * (1 - stallGain)
    }

    // MARK: Textes

    /// « 48:30 à 51:30 », « 1 h 46 à 1 h 57 » : à la demi-minute, à la minute au-delà d'une heure.
    var timeLabel: String { "\(Self.label(seconds.lowerBound)) à \(Self.label(seconds.upperBound))" }

    static func label(_ seconds: Double) -> String {
        if seconds >= 3570 {
            let minutes = Int((seconds / 60).rounded())
            return String(format: "%d h %02d", minutes / 60, minutes % 60)
        }
        let s = Int((seconds / 30).rounded()) * 30
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    var statusLabel: String? {
        let aimed = target.map { " de \(Self.label($0))" } ?? ""
        switch status {
        case .ahead: return "En avance sur ton objectif" + aimed
        case .onTrack: return "Dans les temps pour ton objectif" + aimed
        case .behind: return "En retard sur ton objectif" + aimed
        case nil: return nil
        }
    }

    /// Endurance : la plus longue sortie récente face à celle qu'il faut avant l'épreuve.
    var enduranceLabel: String? {
        guard let longRunGoal else { return nil }
        guard let longestRun else { return "à construire" }
        return longestRun >= longRunGoal ? "\(longestRun) min, c'est bon" : "\(longestRun) min sur \(longRunGoal)"
    }

    /// Ce que le coach change.
    var advice: String? {
        if stalls { return "Ta vitesse stagne : le coach pousse un peu plus tes intervalles, tant que tu récupères bien." }
        return status == .behind ? "Il reste du chemin : les séances rapides d'abord, ce sont elles qui comptent le plus." : nil
    }
}
