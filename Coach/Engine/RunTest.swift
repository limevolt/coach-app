// RunTest.swift — séances test de course (#168, lot 3, décisions du propriétaire du 13/12/2026).
// Fonctions pures, une règle = un test (RunTestTests).
//
// - Test : 3 km le plus vite possible, après 15 min d'échauffement, puis 10 min de retour au calme. Lancé comme
//   les autres courses (app Exercice) : bloc de 3 km qui s'arrête seul. Le temps est relu dans Santé : les
//   3 km les plus rapides de la course (fenêtre glissante sur la distance), pour ne pas dépendre des étapes.
// - Quand : toutes les 4 semaines (28 jours depuis le dernier test fait). Il prend la place de la première séance
//   d'intervalles à venir de la semaine (le plan ne perd pas de séance dure, il en change le contenu).
//   Jamais : semaine voulue plus légère par le plan, dans les 10 jours avant un objectif, risque élevé, frein,
//   récupération nettement en baisse. Récupération en baisse le jour même : footing facile, test reporté.
// - Résultat : allure du 3 km → allure seuil (× 1,08) et VMA (vitesse du 3 km ÷ 0,95). Les allures suivent le
//   meilleur des 2 derniers tests : un seul test moins bon ne les fait jamais baisser.
// - Allures : les intervalles longs (3k + 2 %) et au seuil reçoivent une alerte d'allure (± 5 s/km) à la place
//   de la zone cardiaque, plus juste sur des efforts de 2 à 10 min (le cœur monte en retard). Dehors seulement.

import Foundation

/// Un test fait : sa date (« AAAA-MM-JJ »), le temps des 3 km (s) et la séance.
struct RunTestResult: Codable, Equatable {
    var date: String
    var seconds: Double
    var sessionId: String
}

/// Allures tirées du test de référence.
struct RunPaces: Equatable {
    /// Allure du 3 km (s/km).
    var testPace: Double
    /// Allure seuil (s/km).
    var threshold: Double
    /// VMA (km/h).
    var vmaKmh: Double
}

/// Distance cumulée à un instant de la course.
struct DistancePoint: Equatable {
    var date: Date
    var meters: Double
}

extension PlannedSession {
    /// Séance test de course : marquée dans le plan, et pas changée depuis par une autre règle (douleur, fatigue,
    /// charge…). Toute autre note du coach en fait une séance ordinaire : le test sera reproposé.
    var isRunTest: Bool { test == RunTest.kind && (coachNote == nil || coachNote == RunTest.note) }
}

enum RunTest {
    static let kind = "run3k"
    static let meters = 3000.0
    static let intervalDays = 28
    static let goalBufferDays = 10
    static let warmupMinutes = 15.0
    static let cooldownMinutes = 10.0
    static let title = "Test 3 km"
    static let note = "Séance test du coach (toutes les 4 semaines)"
    static let postponedNote = "Test 3 km reporté (récupération en baisse)"
    static let instructions = "Échauffe-toi 15 min, puis cours 3 km le plus vite possible, à une allure que tu tiens jusqu'au bout. La montre passe seule au retour au calme. Le coach recale tes allures avec ton temps."
    static let thresholdRatio = 1.08
    static let vmaShare = 0.95
    static let longRatio = 1.02
    static let paceTolerance = 5.0
    /// Temps plausible d'un 3 km (8 à 30 min) : en dehors, capteur ou séance mal reliée.
    static let plausibleSeconds: ClosedRange<Double> = 480...1800

    // MARK: Quand

    /// Un test est-il dû à `day` ? Aucun test fait depuis 28 jours.
    static func isDue(lastTest: Date?, on day: Date, cal: Calendar = .current) -> Bool {
        guard let lastTest else { return true }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: lastTest), to: cal.startOfDay(for: day)).day ?? 0
        return days >= intervalDays
    }

    /// Objectif dans les 10 jours qui suivent `day` (inclus) : pas de test (affûtage, course).
    static func nearGoal(_ day: Date, goals: [Date], cal: Calendar = .current) -> Bool {
        let start = cal.startOfDay(for: day)
        return goals.contains { g in
            let d = cal.dateComponents([.day], from: start, to: cal.startOfDay(for: g)).day ?? -1
            return d >= 0 && d <= goalBufferDays
        }
    }

    /// Séance de la semaine qui devient le test (id → version test), ou nil. `sessions` : le plan avec les
    /// changements déjà décidés. Première séance d'intervalles à venir, libre (aucune autre règle sauf les
    /// intervalles), pas faite.
    static func pick(sessions: [PlannedSession], week: DateInterval, firstDay: Date, isDone: (String) -> Bool,
                     declined: Set<String>, lastTest: Date?, goals: [Date], blocked: Bool,
                     cal: Calendar = .current) -> PlannedSession? {
        guard !blocked else { return nil }
        // Un test déjà prévu cette semaine : rien de plus.
        if sessions.contains(where: { s in s.isRunTest && (s.dayStart.map { week.contains($0) } ?? false) }) { return nil }
        let candidates = sessions.filter { s in
            guard let day = s.dayStart, day >= firstDay, day >= week.start, day < week.end,
                  !isDone(s.id), !declined.contains(s.id), IntervalFamily.of(s) != nil,
                  s.coachNote == nil || IntervalPlanner.notes.contains(s.coachNote ?? "") else { return false }
            return isDue(lastTest: lastTest, on: day, cal: cal) && !nearGoal(day, goals: goals, cal: cal)
        }.sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
        return candidates.first.map(testVersion)
    }

    /// La séance devenue test : même jour, même heure, même lieu.
    static func testVersion(_ s: PlannedSession) -> PlannedSession {
        var t = s
        t.title = title
        t.test = kind
        t.notes = instructions
        t.coachNote = note
        t.run = RunWorkout(
            location: s.run?.location,
            warmup: RunStep(purpose: nil, goal: StepGoal(type: "time", value: warmupMinutes, unit: "min"),
                            alert: StepAlert(type: "hrZone", zone: 2, min: nil, max: nil)),
            blocks: [RunBlock(iterations: 1, steps: [
                RunStep(purpose: "work", goal: StepGoal(type: "distance", value: meters, unit: "m"), alert: nil)])],
            cooldown: RunStep(purpose: nil, goal: StepGoal(type: "time", value: cooldownMinutes, unit: "min"), alert: nil))
        return t
    }

    // MARK: Résultat

    /// Points de distance cumulée à partir des mesures de Santé (distance de chaque mesure, comptée à sa fin).
    static func points(_ samples: [(start: Date, end: Date, meters: Double)]) -> [DistancePoint] {
        let sorted = samples.filter { $0.meters >= 0 && $0.end >= $0.start }.sorted { $0.start < $1.start }
        guard let first = sorted.first else { return [] }
        var total = 0.0
        return [DistancePoint(date: first.start, meters: 0)] + sorted.map { s in
            total += s.meters
            return DistancePoint(date: s.end, meters: total)
        }
    }

    /// Temps le plus court pour couvrir `meters` (s), distance interpolée entre deux mesures ; nil si la course est
    /// plus courte.
    static func fastestWindow(_ points: [DistancePoint], meters: Double = meters) -> Double? {
        let p = points.sorted { $0.date < $1.date }
        guard let last = p.last, let first = p.first, last.meters - first.meters >= meters else { return nil }
        var best: Double?
        var k = 0
        for j in p.indices {
            let target = p[j].meters - meters
            guard target >= p[0].meters else { continue }
            while k + 1 < p.count, p[k + 1].meters <= target { k += 1 }
            guard k + 1 < p.count else { continue }
            let a = p[k], b = p[k + 1]
            let span = b.meters - a.meters
            let startTime = span > 0
                ? a.date.timeIntervalSinceReferenceDate + (target - a.meters) / span * b.date.timeIntervalSince(a.date)
                : a.date.timeIntervalSinceReferenceDate
            let window = p[j].date.timeIntervalSinceReferenceDate - startTime
            if window > 0, window < (best ?? .infinity) { best = window }
        }
        return best
    }

    /// Test de référence : le meilleur des 2 derniers (un seul test moins bon ne fait pas baisser les allures).
    static func reference(_ results: [RunTestResult]) -> RunTestResult? {
        results.sorted { $0.date < $1.date }.suffix(2).min { $0.seconds < $1.seconds }
    }

    static func paces(seconds: Double) -> RunPaces {
        let pace = seconds / (meters / 1000)
        return RunPaces(testPace: pace, threshold: pace * thresholdRatio, vmaKmh: meters / seconds * 3.6 / vmaShare)
    }

    enum Outcome: Equatable {
        /// Premier test : repère de départ.
        case first
        /// Plus rapide que le meilleur des tests d'avant (secondes gagnées).
        case record(Double)
        /// Pas plus rapide (secondes de plus que le meilleur d'avant).
        case slower(Double)
    }

    /// Résultat d'un test comparé au meilleur des tests d'avant.
    static func outcome(of r: RunTestResult, in results: [RunTestResult]) -> Outcome {
        let before = results.filter { $0.date < r.date || ($0.date == r.date && $0.sessionId != r.sessionId) }
        guard let best = before.map(\.seconds).min() else { return .first }
        return r.seconds < best ? .record(best - r.seconds) : .slower(r.seconds - best)
    }

    // MARK: Allures

    /// Séance d'intervalles longs ou au seuil avec une alerte d'allure sur chaque effort ; nil si rien ne change
    /// (intervalles courts, tapis, effort au km, déjà la bonne alerte).
    static func withPace(_ s: PlannedSession, paces: RunPaces) -> PlannedSession? {
        guard let f = IntervalFamily.of(s), f != .short, var run = s.run, run.location != "indoor" else { return nil }
        let target = f == .threshold ? paces.threshold : paces.testPace * longRatio
        let alert = StepAlert(type: "pace", zone: nil, min: label(target - paceTolerance), max: label(target + paceTolerance))
        var changed = false
        run.blocks = run.blocks.map { b in
            var b = b
            b.steps = b.steps.map { step in
                guard step.purpose == "work", step.goal.seconds != nil, step.alert != alert else { return step }
                var step = step
                step.alert = alert
                changed = true
                return step
            }
            return b
        }
        guard changed else { return nil }
        var copy = s
        copy.run = run
        copy.coachNote = s.coachNote ?? IntervalPlanner.sameNote
        return copy
    }

    /// 271 → « 4:31 ».
    static func label(_ secPerKm: Double) -> String {
        let total = Int(secPerKm.rounded())
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }

    /// 798 → « 13:18 ».
    static func timeLabel(_ seconds: Double) -> String { label(seconds) }
}
