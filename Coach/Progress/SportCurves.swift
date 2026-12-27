// SportCurves.swift — « Courbes » de l'onglet Progrès (#285) : un chiffre par sport qui se mesure vraiment.
// - Course : allure des footings, sans les sorties longues. Sans footing du plan : toutes les courses, sans conclusion.
// - Renfo : répétitions de la même séance (même titre, même zone, même longueur), ou temps du défi refait assez souvent.
// - Escaliers, martial cross : durée de la séance, le seul chiffre connu.
// Ce que la courbe raconte est dans `CurveStory`. Fonctions pures, testées dans SportCurvesTests.

import Foundation

struct SportCurve: Equatable, Identifiable {
    enum Measure: Equatable { case easyPace, anyPace, wodTime, reps, minutes }

    /// Une séance de la courbe.
    struct Point: Equatable {
        var date: Date
        var value: Double
        var heart: Double?
        var sets: [SetLog] = []
        /// La séance à ouvrir en touchant le point.
        var opens: DoneItem.Destination?
    }

    let sport: Sport
    let measure: Measure
    /// Du plus ancien au plus récent.
    let points: [Point]
    /// Reprise après une pause : la courbe ne garde que la suite.
    let isComeback: Bool
    /// Dernière séance de ce sport, quelle qu'elle soit.
    let lastActive: Date
    var id: Sport { sport }

    /// Nombre de séances montrées au plus : la courbe reste lisible.
    static let maxPoints = 12
    /// Sans ce sport pendant 3 semaines, la forme change : on ne compare plus avec avant.
    static let breakDays = 21

    /// Une séance faite, avec ce qu'on en sait.
    struct Done {
        var session: PlannedSession
        var date: Date
        /// Enregistrement de la montre, s'il s'agit bien de cette séance (pas d'un autre sport à la place).
        var activity: HealthActivity?
        var log: SessionLog?
        /// La séance du plan, pour l'ouvrir (`session` : le contenu réellement fait).
        var planned: PlannedSession?
    }

    static func make(_ done: [Done], runs: [HealthActivity] = []) -> [SportCurve] {
        let sorted = done.sorted { $0.date < $1.date }
        return [Sport.run, .stairs, .strength, .cross].compactMap { sport in
            let mine = sorted.filter { $0.session.sport == sport }
            var active = mine.map(\.date)
            switch sport {
            case .run:
                active = (active + runs.filter { $0.kind == "running" }.map(\.start)).sorted()
                return pace(mine, runs: runs, active: active)
            case .strength:
                let challenge = wod(mine, active: active)
                if let challenge, challenge.points.count >= CurveStory.minimum { return challenge }
                return reps(mine, active: active) ?? challenge ?? minutes(mine, sport, active: active)
            case .stairs, .cross: return minutes(mine, sport, active: active)
            }
        }
    }

    private init?(_ sport: Sport, _ measure: Measure, _ points: [Point], active: [Date]) {
        guard !points.isEmpty, let lastActive = active.last else { return nil }
        let pause = TimeInterval(Self.breakDays) * 86_400
        let resume: Date? = Array(zip(active, active.dropFirst())).last { pair in pair.1.timeIntervalSince(pair.0) >= pause }?.1
        let since = resume.map { date in points.filter { $0.date >= date } } ?? points
        self.sport = sport
        self.measure = measure
        self.points = Array(since.suffix(Self.maxPoints))
        self.lastActive = lastActive
        isComeback = resume != nil
    }

    /// Secondes par kilomètre ; nil si la distance est inconnue ou trop courte pour une allure juste.
    static func secondsPerKm(_ a: HealthActivity) -> Double? {
        guard a.kind == "running", let km = a.distanceKm, km >= 1, a.durationSec > 0 else { return nil }
        return (a.durationSec / km).rounded()
    }

    private static func pace(_ done: [Done], runs: [HealthActivity], active: [Date]) -> SportCurve? {
        let easy = done.compactMap { d -> Point? in
            // (La version tonique a des accélérations : ce n'est plus un footing.)
            guard d.session.role == .easyRun, !SessionDuration.isTonic(d.session), let a = d.activity, let pace = secondsPerKm(a) else { return nil }
            return point(d, pace)
        }
        if !easy.isEmpty { return SportCurve(.run, .easyPace, easy, active: active) }
        return SportCurve(.run, .anyPace, runs.sorted { $0.start < $1.start }.compactMap { a in
            secondsPerKm(a).map { Point(date: a.start, value: $0, heart: a.avgHR, opens: .activity(a)) }
        }, active: active)
    }

    /// Même défi seulement (même contenu) : deux temps ne se comparent pas sinon.
    static func wod(_ done: [Done], active: [Date]? = nil) -> SportCurve? {
        guard let best = challenges(done), best.count > 1 else { return nil }
        return SportCurve(.strength, .wodTime, best, active: active ?? done.map(\.date).sorted())
    }

    /// Meilleur temps du défi le plus refait, sur tout le plan : une pause n'efface pas un record.
    static func bestChallenge(_ done: [Done]) -> Point? {
        guard let all = challenges(done), all.count > 1 else { return nil }
        return all.min { $0.value < $1.value }
    }

    private static func challenges(_ done: [Done]) -> [Point]? {
        var byKey: [String: [Point]] = [:]
        for d in done.sorted(by: { $0.date < $1.date }) {
            guard let block = d.session.renfo?.wod, block.format != .amrap, let key = block.recordKey,
                  let r = d.log?.chrono?.first(where: { $0.kind == block.kind && $0.format == block.format }),
                  r.complete != false, let sec = r.sec else { continue }
            byKey[key, default: []].append(point(d, Double(sec)))
        }
        return largest(byKey)
    }

    /// Même séance seulement ; une séance raccourcie ne se compare pas.
    private static func reps(_ done: [Done], active: [Date]) -> SportCurve? {
        var byKey: [String: [Point]] = [:]
        for d in done where d.log?.doneFraction == nil {
            let sets = d.log?.sets ?? []
            let total = sets.reduce(0) { $0 + max(0, $1.reps ?? 0) }
            guard total > 0 else { continue }
            let context = d.session.renfo?.context
            let key = [d.session.title, context.map { "\($0.zone)" }, context.map { "\($0.plannedLength)" }].compactMap { $0 }.joined(separator: "|")
            byKey[key, default: []].append(point(d, Double(total), sets: sets))
        }
        return largest(byKey).flatMap { SportCurve(.strength, .reps, $0, active: active) }
    }

    /// Le groupe qui a le plus de séances ; à égalité, le plus récent.
    private static func largest(_ groups: [String: [Point]]) -> [Point]? {
        groups.values.max { ($0.count, $0.last?.date ?? .distantPast) < ($1.count, $1.last?.date ?? .distantPast) }
    }

    private static func minutes(_ done: [Done], _ sport: Sport, active: [Date]) -> SportCurve? {
        SportCurve(sport, .minutes, done.compactMap { d in d.activity.map { point(d, Double($0.minutes)) } }, active: active)
    }

    private static func point(_ d: Done, _ value: Double, sets: [SetLog] = []) -> Point {
        Point(date: d.date, value: value, heart: d.activity?.avgHR, sets: sets, opens: .session(d.planned ?? d.session))
    }

    // MARK: Dessin et textes

    var lowerIsBetter: Bool {
        switch measure {
        case .easyPace, .anyPace, .wodTime: return true
        case .reps, .minutes: return false
        }
    }

    /// « 6:05 /km », « 8:42 », « 96 reps », « 36 min »
    func label(_ value: Double) -> String {
        switch measure {
        case .easyPace, .anyPace: return Durations.clock(Int(value.rounded())) + " /km"
        case .wodTime: return Durations.clock(Int(value.rounded()))
        case .reps: return "\(Int(value.rounded())) reps"
        case .minutes: return "\(Int(value.rounded())) min"
        }
    }

    /// Hauteurs de 0 à 1 : la courbe monte quand ça va mieux.
    var heights: [Double] {
        let values = points.map(\.value)
        guard let low = values.min(), let high = values.max() else { return [] }
        guard high > low else { return values.map { _ in 0.5 } }
        return values.map { v in
            let h = (v - low) / (high - low)
            return lowerIsBetter ? 1 - h : h
        }
    }

    /// « mardi 8 déc. · 141 bpm »
    func caption(_ point: Point) -> String {
        [point.date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)),
         point.heart.map { "\(Int($0.rounded())) bpm" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// Lu par VoiceOver à la place du dessin.
    func spoken(_ index: Int?) -> String {
        if let index, points.indices.contains(index) { return "\(label(points[index].value)), \(caption(points[index]))" }
        return "Courbe de \(points.count) séances. Balaie vers le haut ou le bas pour les passer en revue."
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
