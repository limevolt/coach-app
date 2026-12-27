// SportCurves.swift — « Courbes » de l'onglet Progrès (#285) : un chiffre par sport qui se mesure vraiment.
// - Course : allure moyenne des footings (à défaut, de toutes les courses). Plus bas = mieux.
// - Renfo : temps du WOD refait le plus souvent ; à défaut, répétitions de la séance.
// - Escaliers, martial cross : durée de la séance, le seul chiffre connu.
// Jamais de reproche : un progrès se dit, le reste se tait. Fonctions pures, testées dans SportCurvesTests.

import Foundation

struct SportCurve: Equatable, Identifiable {
    enum Measure: Equatable { case pace(easy: Bool), wodTime, reps, minutes }

    let sport: Sport
    let measure: Measure
    /// Du plus ancien au plus récent.
    let values: [Double]
    let dates: [Date]
    var id: Sport { sport }

    /// Nombre de séances montrées au plus : la courbe reste lisible.
    static let maxPoints = 12

    /// Une séance faite, avec ce qu'on en sait.
    struct Done {
        var session: PlannedSession
        var date: Date
        /// Enregistrement de la montre, s'il s'agit bien de cette séance (pas d'un autre sport à la place).
        var activity: HealthActivity?
        var log: SessionLog?
    }

    static func make(_ done: [Done], runs: [HealthActivity] = []) -> [SportCurve] {
        let sorted = done.sorted { $0.date < $1.date }
        return [Sport.run, .stairs, .strength, .cross].compactMap { sport in
            let mine = sorted.filter { $0.session.sport == sport }
            switch sport {
            case .run: return pace(mine, runs: runs)
            case .strength: return wod(mine) ?? reps(mine) ?? minutes(mine, sport)
            case .stairs, .cross: return minutes(mine, sport)
            }
        }
    }

    private init?(_ sport: Sport, _ measure: Measure, _ points: [(Date, Double)]) {
        guard !points.isEmpty else { return nil }
        let kept = points.suffix(Self.maxPoints)
        self.sport = sport
        self.measure = measure
        dates = kept.map(\.0)
        values = kept.map(\.1)
    }

    /// Secondes par kilomètre ; nil si la distance est inconnue ou trop courte pour une allure juste.
    static func secondsPerKm(_ a: HealthActivity) -> Double? {
        guard a.kind == "running", let km = a.distanceKm, km >= 1, a.durationSec > 0 else { return nil }
        return (a.durationSec / km).rounded()
    }

    private static func pace(_ done: [Done], runs: [HealthActivity]) -> SportCurve? {
        let easy = done.compactMap { d -> (Date, Double)? in
            guard [.easyRun, .longRun].contains(d.session.role), let a = d.activity else { return nil }
            return secondsPerKm(a).map { (d.date, $0) }
        }
        if !easy.isEmpty { return SportCurve(.run, .pace(easy: true), easy) }
        return SportCurve(.run, .pace(easy: false), runs.sorted { $0.start < $1.start }
            .compactMap { a in secondsPerKm(a).map { (a.start, $0) } })
    }

    /// Même WOD seulement (même contenu) : deux temps ne se comparent pas sinon.
    private static func wod(_ done: [Done]) -> SportCurve? {
        var byKey: [String: [(Date, Double)]] = [:]
        for d in done {
            guard let block = d.session.renfo?.wod, block.format != .amrap, let key = block.recordKey,
                  let r = d.log?.chrono?.first(where: { $0.kind == block.kind && $0.format == block.format }),
                  r.complete != false, let sec = r.sec else { continue }
            byKey[key, default: []].append((d.date, Double(sec)))
        }
        let best = byKey.values.max { ($0.count, $0.last!.0) < ($1.count, $1.last!.0) }
        return best.flatMap { $0.count > 1 ? SportCurve(.strength, .wodTime, $0) : nil }
    }

    private static func reps(_ done: [Done]) -> SportCurve? {
        SportCurve(.strength, .reps, done.compactMap { d in
            let total = (d.log?.sets ?? []).reduce(0) { $0 + max(0, $1.reps ?? 0) }
            return total > 0 ? (d.date, Double(total)) : nil
        })
    }

    private static func minutes(_ done: [Done], _ sport: Sport) -> SportCurve? {
        SportCurve(sport, .minutes, done.compactMap { d in
            d.activity.map { (d.date, Double($0.minutes)) }
        })
    }

    // MARK: Textes

    private var lowerIsBetter: Bool {
        switch measure {
        case .pace, .wodTime: return true
        case .reps, .minutes: return false
        }
    }

    private func label(_ value: Double) -> String {
        switch measure {
        case .pace, .wodTime: return Durations.clock(Int(value))
        case .reps, .minutes: return "\(Int(value))"
        }
    }

    /// « 6:05 »
    var value: String { label(values.last ?? 0) }

    /// « au km en footing, 20 s de mieux » : l'écart seulement s'il est bon.
    var caption: String {
        let what: String
        switch measure {
        case .pace(let easy): what = easy ? "au km en footing" : "au km"
        case .wodTime: what = "à ton défi"
        case .reps: what = "répétitions dans ta séance"
        case .minutes: what = sport == .stairs ? "minutes d'escaliers" : "minutes d'effort"
        }
        guard values.count > 1, let first = values.first, let last = values.last else { return what }
        let gain = Int(lowerIsBetter ? first - last : last - first)
        guard gain > 0 else { return what }
        switch measure {
        case .pace, .wodTime: return "\(what), \(gain) s de mieux"
        case .reps, .minutes: return "\(what), \(gain) de plus"
        }
    }

    /// « 6:25 le 3 nov. »
    var start: String? {
        guard values.count > 1, let first = values.first, let date = dates.first else { return nil }
        return "\(label(first)) le \(date.formatted(.dateTime.day().month(.abbreviated)))"
    }

    /// Hauteurs de 0 à 1 : la courbe monte quand ça va mieux.
    var heights: [Double] {
        guard let low = values.min(), let high = values.max() else { return [] }
        guard high > low else { return values.map { _ in 0.5 } }
        return values.map { v in
            let h = (v - low) / (high - low)
            return lowerIsBetter ? 1 - h : h
        }
    }

    /// Lu par VoiceOver à la place du dessin.
    var spoken: String {
        guard let start else { return "Une seule séance pour l'instant." }
        return "Courbe de \(values.count) séances, de \(start) à \(value) la dernière fois."
    }
}

extension Sport {
    /// Nom du sport, toujours écrit ou dit à côté de son symbole.
    var name: String {
        switch self {
        case .run: return "Course"
        case .strength: return "Renfo"
        case .cross: return "Martial cross"
        case .stairs: return "Escaliers"
        }
    }
}
