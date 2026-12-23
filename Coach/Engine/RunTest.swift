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
// - Allures : les intervalles longs (3 min ou moins : allure du 3 km ; plus longs : + 3 %) et au seuil (efforts de
//   moins de 8 min) reçoivent une alerte d'allure (± 3 %, au moins 8 s/km) à la place de la zone cardiaque, plus
//   juste sur des efforts courts (le cœur monte en retard). Dehors seulement. Allures oubliées après 84 jours sans
//   test ou une pause de course de plus de 42 jours. Un temps plus rapide de plus de 5 % se confirme d'abord.
// - Jamais deux tests à fond en moins de 4 semaines : le test de niveau de la semaine 1 (#43) compte aussi.
//   Douleur notée ces 14 jours ou fatigue au plafond : pas de test. Séances de moins de 40 min : 10′ + 3 km + 5′.

import Foundation

/// Un test fait : sa date (« AAAA-MM-JJ »), le temps des 3 km (s) et la séance.
struct RunTestResult: Codable, Equatable {
    var date: String
    var seconds: Double
    var sessionId: String
    /// false : temps nettement plus rapide que d'habitude, pas encore confirmé (ne compte pas). nil : compte.
    var confirmed: Bool? = nil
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
    var isRunTest: Bool {
        hasRunTestContent && (coachNote == nil || coachNote == RunTest.note || isCoachCopy)
    }

    /// Contenu d'un test 3 km (marqué dans le plan, bloc de 3 km à fond), quelle que soit la règle qui l'a déplacé :
    /// une séance dure pour la charge et la règle des 75 % en facile. Une version allégée perd le marqueur.
    var hasRunTestContent: Bool {
        test == RunTest.kind && (run?.blocks.contains { b in
            b.steps.contains { $0.purpose == "work" && $0.goal.type == "distance" }
        } ?? false)
    }

    /// Test de niveau de la semaine 1 (#43, 6 min à fond). Plans d'avant ce lot : reconnu à son titre.
    var isLevelTest: Bool { test == RunTest.levelKind || (test == nil && title == RunTest.levelTitle) }

    /// Un effort maximal de test, quel qu'il soit : jamais deux en moins de 4 semaines.
    var isAnyTest: Bool { isRunTest || isLevelTest }
}

enum RunTest {
    static let kind = "run3k"
    static let levelKind = "level"
    static let levelTitle = "Séance test"
    static let meters = 3000.0
    static let intervalDays = 28
    static let goalBufferDays = 10
    static let warmupMinutes = 15.0
    static let cooldownMinutes = 10.0
    /// Séance de moins de 40 min (réglages) : échauffement 10 min, retour au calme 5 min (comme le test de niveau).
    static let shortSessionMinutes = 40.0
    static let shortWarmupMinutes = 10.0
    static let shortCooldownMinutes = 5.0
    static let title = "Test 3 km"
    static let note = "Séance test du coach (toutes les 4 semaines)"
    static let postponedNote = "Test 3 km reporté (récupération en baisse)"
    static let paceNote = "Allure tirée de ton test 3 km"
    static let speedNote = "Vitesses du cardio tirées de ton test 3 km"
    static let hillAdvice = "En montée, garde l'effort, pas l'allure."
    static let thresholdRatio = 1.08
    static let vmaShare = 0.95
    /// Intervalles longs : efforts de 3 min ou moins à l'allure du 3 km, plus longs à l'allure du 3 km + 3 %.
    static let shortRepSeconds = 180.0
    static let shortRepRatio = 1.00
    static let longRepRatio = 1.03
    /// Seuil : efforts de 8 min et plus gardent la zone cardiaque (le cœur a le temps de se stabiliser).
    static let thresholdHeartRateSeconds = 480.0
    /// Tolérance de l'alerte : ± 3 % de l'allure cible, au moins 8 s/km (l'allure instantanée bouge).
    static let paceShare = 0.03
    static let minPaceTolerance = 8.0
    /// Allures oubliées (retour aux zones cardiaques) : test de référence de plus de 84 jours, ou pause de course
    /// de plus de 42 jours depuis.
    static let referenceMaxAgeDays = 84
    static let pauseDays = 42
    /// Temps plus rapide de plus de 5 % que le meilleur d'avant : à confirmer (GPS, saisie) avant de compter.
    static let confirmGain = 0.05
    /// Temps plausible d'un 3 km (8 à 40 min, course et marche comprises) : en dehors, capteur ou séance mal reliée.
    static let plausibleSeconds: ClosedRange<Double> = 480...2400

    static func instructions(warmup: Double) -> String {
        "Échauffe-toi \(Int(warmup)) min, puis cours 3 km le plus vite possible, à une allure que tu tiens jusqu'au bout. La montre passe seule au retour au calme. Le coach recale tes allures avec ton temps."
    }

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
                     sessionMinutes: Double? = nil, cal: Calendar = .current) -> PlannedSession? {
        guard !blocked else { return nil }
        // Un test (3 km ou test de niveau) déjà prévu cette semaine : rien de plus.
        if sessions.contains(where: { s in s.isAnyTest && (s.dayStart.map { $0 >= week.start && $0 < week.end } ?? false) }) {
            return nil
        }
        let candidates = sessions.filter { s in
            guard let day = s.dayStart, day >= firstDay, day >= week.start, day < week.end,
                  !isDone(s.id), !declined.contains(s.id), !s.isGenerated, IntervalFamily.of(s) != nil,
                  s.coachNote == nil || IntervalPlanner.notes.contains(s.coachNote ?? "") || s.coachNote == paceNote
            else { return false }
            return isDue(lastTest: lastTest, on: day, cal: cal) && !nearGoal(day, goals: goals, cal: cal)
        }.sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
        // Intervalles à plat d'abord. En phase de base, la seule séance dure est « Côtes ou escaliers » : elle laisse
        // sa place au test (#230), sauf si elle contient déjà une montée chronométrée.
        let flat = candidates.first { !(IntervalFamily.of($0)?.isClimb ?? false) }
        let climb = candidates.first { s in (IntervalFamily.of(s)?.isClimb ?? false) && s.run?.blocks.count == 1 }
        return (flat ?? climb).map { testVersion($0, sessionMinutes: sessionMinutes) }
    }

    /// La séance devenue test : même jour, même heure, même lieu. Séances courtes (réglages sous 40 min) :
    /// échauffement et retour au calme raccourcis, les 3 km restent (tests comparables entre eux).
    static func testVersion(_ s: PlannedSession, sessionMinutes: Double? = nil) -> PlannedSession {
        let short = (sessionMinutes ?? .infinity) < shortSessionMinutes
        let warm = short ? shortWarmupMinutes : warmupMinutes, cool = short ? shortCooldownMinutes : cooldownMinutes
        var t = s
        t.title = title
        t.test = kind
        t.notes = instructions(warmup: warm)
        t.coachNote = note
        t.targetMinutes = nil
        t.run = RunWorkout(
            location: s.run?.location,
            warmup: RunStep(purpose: nil, goal: StepGoal(type: "time", value: warm, unit: "min"),
                            alert: StepAlert(type: "hrZone", zone: 2, min: nil, max: nil)),
            blocks: [RunBlock(iterations: 1, steps: [
                RunStep(purpose: "work", goal: StepGoal(type: "distance", value: meters, unit: "m"), alert: nil)])],
            cooldown: RunStep(purpose: nil, goal: StepGoal(type: "time", value: cool, unit: "min"), alert: nil))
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
    /// Un temps pas encore confirmé ne compte pas.
    static func reference(_ results: [RunTestResult]) -> RunTestResult? {
        results.filter { $0.confirmed != false }.sorted { $0.date < $1.date }.suffix(2).min { $0.seconds < $1.seconds }
    }

    /// Référence encore valable à `now` : de moins de 84 jours, sans pause de course de plus de 42 jours depuis
    /// (`runDays` : jours où l'utilisateur a couru). Sinon nil : retour aux zones cardiaques jusqu'au prochain test.
    static func currentReference(_ results: [RunTestResult], runDays: [Date], now: Date,
                                 cal: Calendar = .current) -> RunTestResult? {
        guard let ref = reference(results), let refDay = PlanDate.date(ref.date) else { return nil }
        func days(_ a: Date, _ b: Date) -> Int {
            cal.dateComponents([.day], from: cal.startOfDay(for: a), to: cal.startOfDay(for: b)).day ?? 0
        }
        guard days(refDay, now) <= referenceMaxAgeDays else { return nil }
        var previous = refDay
        for d in runDays.filter({ $0 > refDay && $0 <= now }).sorted() + [now] {
            if days(previous, d) > pauseDays { return nil }
            previous = d
        }
        return ref
    }

    /// Temps nettement plus rapide (plus de 5 %) que le meilleur test confirmé d'avant : à confirmer.
    static func needsConfirmation(_ seconds: Double, before: [RunTestResult]) -> Bool {
        guard let best = before.filter({ $0.confirmed != false }).map(\.seconds).min() else { return false }
        return seconds < best * (1 - confirmGain)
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

    /// Allure cible d'un effort de `seconds` dans une famille d'intervalles ; nil : la zone cardiaque reste.
    static func target(_ f: IntervalFamily, seconds: Double, paces: RunPaces) -> Double? {
        switch f {
        case .short, .climbs, .hills, .freeClimbs: return nil
        case .long: return paces.testPace * (seconds <= shortRepSeconds ? shortRepRatio : longRepRatio)
        case .threshold: return seconds >= thresholdHeartRateSeconds ? nil : paces.threshold
        }
    }

    /// Tolérance de l'alerte (s/km) autour d'une allure cible.
    static func tolerance(_ target: Double) -> Double { max(minPaceTolerance, target * paceShare) }

    static func alert(_ target: Double) -> StepAlert {
        let t = tolerance(target)
        return StepAlert(type: "pace", zone: nil, min: label(target - t), max: label(target + t))
    }

    /// Séance d'intervalles longs ou au seuil avec une alerte d'allure sur chaque effort ; nil si rien ne change
    /// (intervalles courts, tapis, effort au km, seuil de 8 min et plus, déjà la bonne alerte).
    static func withPace(_ s: PlannedSession, paces: RunPaces) -> PlannedSession? {
        guard let f = IntervalFamily.of(s), f != .short, !f.isClimb, var run = s.run, run.location != "indoor" else { return nil }
        var changed = false
        run.blocks = run.blocks.map { b in
            var b = b
            // Répétitions seulement : un effort continu garde sa zone (il reste une séance dure à coup sûr).
            guard b.iterations > 1 else { return b }
            b.steps = b.steps.map { step in
                guard step.purpose == "work", let sec = step.goal.seconds,
                      let target = target(f, seconds: sec, paces: paces) else { return step }
                let a = alert(target)
                guard step.alert != a else { return step }
                var step = step
                step.alert = a
                changed = true
                return step
            }
            return b
        }
        guard changed else { return nil }
        var copy = s
        copy.run = run
        // Une note du coach sur les intervalles (cran monté ou baissé) reste : elle dit davantage.
        copy.coachNote = s.coachNote ?? paceNote
        if !(s.notes ?? "").contains(hillAdvice) {
            copy.notes = [s.notes, hillAdvice].compactMap { $0 }.joined(separator: "\n")
        }
        return copy
    }

    /// Allure d'endurance tirée du test : allure du 3 km + 25 % (ex. 4:30/km au test → environ 5:38/km).
    static let enduranceRatio = 1.25

    /// Vitesse d'endurance (km/h) tirée du test : vitesse du tour 1 de l'atelier cardio du martial cross (#223).
    static func enduranceSpeedKmh(_ paces: RunPaces) -> Double { 3600 / (paces.testPace * enduranceRatio) }

    /// Martial cross (#223) : vitesses de l'atelier cardio recalées sur le test 3 km (tour 1 = allure d'endurance,
    /// puis la même montée de tour en tour). nil si rien ne change (pas de vitesse à tenir, déjà recalée).
    static func withCardioSpeed(_ s: PlannedSession, paces: RunPaces) -> PlannedSession? {
        guard var c = s.circuit else { return nil }
        let base = enduranceSpeedKmh(paces)
        func paced(_ e: Exercise, round r: Int, of count: Int) -> Exercise {
            var e = e
            guard e.targetSpeedKmh != nil || e.noEquipment?.targetSpeedKmh != nil else { return e }
            let speed = SessionBuilder.cardioSpeed(round: r, of: count, base: base)
            if e.targetSpeedKmh != nil { e.targetSpeedKmh = speed }
            if e.noEquipment?.targetSpeedKmh != nil { e.noEquipment?.targetSpeedKmh = speed }
            return e
        }
        let exercises = c.exercises.map { e -> Exercise in
            let rounds = e.perRound ?? []
            var out = paced(e, round: 0, of: max(1, rounds.count))
            if !rounds.isEmpty {
                out.perRound = rounds.enumerated().map { paced($1, round: $0, of: rounds.count) }
            }
            return out
        }
        guard exercises != c.exercises else { return nil }
        c.exercises = exercises
        var copy = s
        copy.circuit = c
        copy.coachNote = s.coachNote ?? speedNote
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
