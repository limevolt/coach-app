// AthleteLife.swift — coach local (#165, lot 2) : faire vivre un plan entier à un sportif fictif, jour après jour,
// avec le vrai coach de l'app (`PlanStore`), une horloge avancée à la main et des fichiers temporaires.
//
// Le corps du sportif est un modèle volontairement simple, **différent** de celui du coach (`ProgressionModel`) :
// - la forme tend vers un niveau qui dépend du volume des 4 dernières semaines (rendement décroissant) et de sa part
//   d'effort dur, avec un sportif qui répond plus ou moins bien ;
// - la fatigue est le rapport entre la charge des 7 et des 28 derniers jours : elle ralentit et rend tout plus dur ;
// - une séance dure est ressentie selon ce que le sportif sait déjà tenir ; en tenir une repousse un peu cette limite ;
// - la force monte avec les séances de renfo, un peu plus quand le défi est monté d'un cran.
// Il sert à **comparer** (avec et sans les ajustements du coach, avant et après une règle), pas à prédire le progrès
// d'une vraie personne. Tout est fictif et tiré au sort de façon reproductible.

import Foundation
@testable import Coach

/// Ce que la vie fait au plan.
enum Life: String, CaseIterable {
    /// Fait tout, dort bien.
    case steady
    /// Progresse vite, fait tout.
    case gifted
    /// Répond peu à l'entraînement, fait tout.
    case slow
    /// Rate environ une séance sur quatre.
    case busy
    /// Dort mal une nuit sur trois.
    case tired
    /// Ajoute un sport intense le mercredi.
    case extraSport
    /// Douleur au genou marquée en 4e semaine, puis tout va bien.
    case pain
    /// Malade en 5e semaine : rien pendant 8 jours.
    case ill

    var response: Double { self == .gifted ? 1.6 : self == .slow ? 0.4 : 1 }
    /// Suit le plan sans accroc : le coach doit le faire progresser.
    var isMotivated: Bool { [.steady, .gifted, .slow].contains(self) }
}

/// Une séance vraiment faite.
struct LivedSession {
    var date: Date
    var minutes: Double
    var hardMinutes: Double
    var isRun: Bool
    var isHard: Bool
    var rpe: Int
    var title: String
    var limit: Double
    var note: String?
    var rung: Double?
    var family: IntervalFamily?
}

/// Tirage reproductible : même sportif, même jour, même sujet → même valeur, avec ou sans coach.
struct Dice {
    let name: String
    /// Entre 0 et 1.
    func roll(_ day: Int, _ what: String) -> Double {
        var h: UInt64 = 14_695_981_039_346_656_037
        for b in "\(name)|\(day)|\(what)".utf8 { h = (h ^ UInt64(b)) &* 1_099_511_628_211 }
        h ^= h >> 33; h = h &* 0xff51_afd7_ed55_8ccd; h ^= h >> 33
        return Double(h % 1_000_000) / 1_000_000
    }
    /// Entre −1 et 1, plutôt près de 0.
    func noise(_ day: Int, _ what: String) -> Double { roll(day, what) + roll(day, what + "'") - 1 }
}

struct Body {
    let start: Double
    let response: Double
    /// Vitesse tenue sur 3 km, reposé, en km/h.
    var speed: Double
    /// Charges moyennes par jour : 28 jours, 7 jours ; et minutes dures par jour sur 28 jours.
    var chronic: Double
    var acute: Double
    var hard = 5.0 / 7
    let chronic0: Double
    /// Minutes dures tenues en une séance avec un effort normal.
    var tolerance: Double
    var strength = 1.0

    init(level: FictionalAthlete.Start, weekly: Double, response: Double) {
        switch level {
        case .low: (speed, tolerance) = (10.5, 10)
        case .unknown: (speed, tolerance) = (11.5, 12)
        case .mid: (speed, tolerance) = (13, 15)
        case .high: (speed, tolerance) = (15.5, 20)
        }
        start = speed
        self.response = response
        chronic = weekly / 7; acute = chronic; chronic0 = chronic
    }

    /// 1 : charge habituelle ; plus haut : semaine plus chargée que d'habitude.
    var strain: Double { acute / max(chronic, 1) }
    var today: Double { speed * (1 - 0.05 * max(0, min(1, strain - 1))) }
    var testSeconds: Double { 3 / today * 3600 }

    mutating func endDay(dose: Double, hardMinutes: Double) {
        chronic += (dose - chronic) / 28
        acute += (dose - acute) / 7
        hard += (hardMinutes - hard) / 28
        let target = start * (1 + response * (0.06 * log2(max(0.3, chronic / chronic0)) + 0.03 * log2((hard * 7 + 5) / 10)))
        speed += (target - speed) / 35
        strength *= 0.9995
    }
}

struct LifeResult {
    let athlete: FictionalAthlete
    let life: Life
    var done: [LivedSession] = []
    var missed = 0
    /// 3 km reposé, en secondes, au début puis à la fin de chaque semaine.
    var threeKm: [Double] = []
    var strength = 1.0
    var strengthRises = 0
    var notes: [String: Int] = [:]
    var problems: [String] = []
    var weeks = 0

    var speedGain: Double { (threeKm.first ?? 1) / (threeKm.last ?? 1) - 1 }
    func week(_ i: Int, _ value: (LivedSession) -> Double) -> Double {
        done.filter { Self.index($0.date) == i }.reduce(0) { $0 + value($1) }
    }
    static func index(_ date: Date) -> Int {
        let cal = Calendar.current
        return (cal.dateComponents([.day], from: cal.startOfDay(for: FictionalAthlete.today), to: cal.startOfDay(for: date)).day ?? 0) / 7
    }
}

@MainActor
enum AthleteLife {
    private static let cal = Calendar.current

    /// Vit le plan jusqu'au bout. `coached` : avec les ajustements du coach ; sinon le plan de départ, avec la seule limite de
    /// + 10 % sur la plus longue course.
    static func live(_ athlete: FictionalAthlete, _ life: Life, coached: Bool, weeks limit: Int = 20) async throws -> LifeResult {
        let folder = FileManager.default.temporaryDirectory.appending(path: "vie-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let suite = "vie-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let oldFolder = CoachStorage.folder, oldRecords = RenfoRecords.stored
        CoachStorage.folder = folder
        RenfoRecords.stored = { CoachStorage.loadMemory().renfoRecords }
        defer {
            CoachStorage.folder = oldFolder
            RenfoRecords.stored = oldRecords
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }

        let generated = try PlanGenerator(settings: athlete.settings, profile: athlete.profile, start: athlete.startingPoint)
            .generate(today: FictionalAthlete.today)
        try CoachStorage.save(settings: athlete.settings, profile: athlete.profile)
        let store = PlanStore(directory: folder, defaults: defaults, connectsToWatch: false, readsCoachFiles: true)
        store.runSync = { _ in "ok" }
        store.runRemoveAll = {}
        var now = cal.date(bySettingHour: 6, minute: 0, second: 0, of: FictionalAthlete.today)!
        store.clock = { now }

        let dice = Dice(name: athlete.name)
        let weekly = athlete.startingPoint.plausibleRunMinutes ?? 60
        var body = Body(level: athlete.start, weekly: weekly, response: life.response)
        var result = LifeResult(athlete: athlete, life: life)
        result.threeKm = [3 / body.speed * 3600]

        var activities = past(athlete, body: body, dice: dice)
        store.setHealthActivitiesForTesting(activities)
        try await store.apply(generated.plan)

        let planned = generated.plan.sessions
        let last = planned.map(\.date).max() ?? ""
        let ids = Set(planned.map(\.id))
        let longLimit = Double(athlete.settings.defaultLongRunMinutes)
        var painUntil = -1, longest: [(day: Int, minutes: Double)] = activities.map { (index($0.start), $0.durationSec / 60) }
        var eve: [String: PlannedSession] = [:]

        for day in 0..<(limit * 7) {
            guard let date = cal.date(byAdding: .day, value: day, to: cal.startOfDay(for: FictionalAthlete.today)) else { break }
            let key = Day.key(date)
            guard key <= last else { break }
            let at = { (h: Int) in cal.date(bySettingHour: h, minute: 0, second: 0, of: date)! }
            let badNight = life == .tired && dice.roll(day, "nuit") < 0.4
            // Récupération « en baisse » après deux nuits courtes de suite.
            let twoBad = badNight && dice.roll(day - 1, "nuit") < 0.4
            let ill = life == .ill && (28..<36).contains(day)

            // Le matin : la nuit, puis le coach regarde.
            now = at(7)
            if coached {
                let state: RecoveryState = ill ? .veryLow : twoBad || body.strain > 1.35 ? .low
                    : body.strain < 1.05 && dice.roll(day, "frais") < 0.25 ? .fresh : .normal
                defaults.set(state.rawValue, forKey: PlanStore.recoveryStatePrefix + key)
                await store.refreshActivities(now: now)
            }
            let current = coached ? store.plan?.sessions ?? [] : planned
            if coached { check(current, eve: eve, today: key, ids: ids, store: store, into: &result) }

            var dose = 0.0, hardToday = 0.0
            for (n, s) in current.filter({ $0.date == key }).enumerated() where !coached || !store.isDone(s.id) {
                if ill || (life == .busy && dice.roll(day, "raté\(n)") < 0.25) || (!coached && day <= painUntil && s.type == .run) {
                    result.missed += 1
                    continue
                }
                let done = s.effective
                var minutes = LoadPlanner.minutes(of: done)
                let hard = hardMinutes(done)
                // Plan seul, courses faciles : même limite que le coach (#179, + 10 % de la plus longue course en 30 jours). Sinon, la
                // comparaison récompense des sorties que personne ne devrait faire.
                if !coached, s.type == .run, hard == 0, let recent = longest.filter({ $0.day >= day - 30 }).map(\.minutes).max() {
                    minutes = min(minutes, max(15, recent * (1 + LoadPlanner.longestRunSpike)))
                }
                let rpe = effort(done, minutes: minutes, hard: hard, body: body, noise: dice.noise(day, "effort\(n)"), badNight: badNight)
                // Trop dur : arrêté aux trois quarts.
                let fraction: Double? = rpe >= 10 && done.role == .quality ? 0.75 : nil
                let share = fraction ?? 1
                let start = at(18 + n), end = start.addingTimeInterval(minutes * share * 60)
                now = end.addingTimeInterval(300)
                let marked = life == .pain && s.type == .run && result.done.filter(\.isRun).count == painRun(athlete)
                let pain = marked ? SessionPain(zone: BodyZone.knee.rawValue, marked: true) : nil
                if marked { painUntil = day + 3 }

                if coached {
                    if done.type == .run {
                        let speed = body.today * (hard > 0 ? 0.76 : 0.68) * (1 + 0.015 * dice.noise(day, "allure\(n)"))
                        let heart = (hard > 0 ? 158.0 : 138) * (1 + 0.04 * max(0, min(1, body.strain - 1)))
                        activities.append(activity("\(athlete.name)-\(day)-\(n)", start, minutes * share, "running",
                                                   km: speed * minutes * share / 60, heart: heart))
                        store.recordLaunch(s.id, at: start)
                        store.setHealthActivitiesForTesting(activities)
                    }
                    let chrono = wods(done, body: body, noise: dice.noise(day, "défi\(n)"))
                    if !chrono.isEmpty { store.recordGuided(s, doneFraction: fraction, chrono: chrono, at: end) }
                    await store.saveFeedback(for: s, rpe: rpe, note: "", pain: pain, doneFraction: fraction,
                                             fatigued: body.strain > 1.5, completedAt: end)
                    if done.isRunTest {
                        await store.saveRunTest(seconds: 3 / body.today * 3600 * (1 + 0.01 * dice.noise(day, "test")), sessionId: s.id, now: now)
                    }
                }
                if s.type == .run {
                    let before = longest.filter { $0.day >= day - 30 }.map(\.minutes).max() ?? 0
                    if before > 0, minutes > before * 1.1 + 5.5, coached {
                        result.problems.append("jour \(day) : course de \(Int(minutes)) min après \(Int(before)) min au plus en 30 jours")
                    }
                    longest.append((day, minutes * share))
                }
                let isLong = done.role == .longRun
                result.done.append(LivedSession(date: date, minutes: minutes * share, hardMinutes: hard * share, isRun: s.type == .run,
                                                isHard: done.role == .quality || done.hasWod, rpe: rpe, title: done.title,
                                                limit: isLong ? longLimit : Double(athlete.settings.sessionMinutes), note: s.coachNote,
                                                rung: IntervalPlanner.workMinutes(of: done), family: IntervalFamily.of(done)))
                if let note = s.coachNote { result.notes[note, default: 0] += 1 }
                dose += s.type == .run ? (minutes + 2 * hard) * share : minutes * (s.type == .circuit ? 1.6 : 0.6)
                hardToday += hard * share
                if hard > 0, fraction == nil { body.tolerance = max(body.tolerance, body.tolerance + (hard * 1.12 - body.tolerance) * 0.2) }
                if s.type != .run { body.strength *= (done.renfo?.length == .calm ? 1.003 : 1.004) + 0.002 * Double(min(3, done.renfo?.wod?.increase ?? 0)) }
            }
            if life == .extraSport, cal.component(.weekday, from: date) == 4 {
                let start = at(12)
                activities.append(activity("\(athlete.name)-squash-\(day)", start, 50, "squash", km: nil, heart: 155))
                if coached { store.setHealthActivitiesForTesting(activities) }
                dose += 80
            }
            // Le soir : l'app relit Santé (le sport du midi compris).
            now = at(22)
            if coached { await store.refreshActivities(now: now) }
            eve = Dictionary((coached ? store.plan?.sessions ?? [] : []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            body.endDay(dose: dose, hardMinutes: hardToday)
            if day % 7 == 6 { result.threeKm.append(3 / body.speed * 3600) }
        }
        result.weeks = result.threeKm.count - 1
        result.strength = body.strength
        if coached {
            result.strengthRises = CoachStorage.loadMemory().renfoRecords.values.reduce(0) { $0 + $1.increase + 3 * $1.level }
        }
        return result
    }

    private static func index(_ date: Date) -> Int {
        cal.dateComponents([.day], from: cal.startOfDay(for: FictionalAthlete.today), to: cal.startOfDay(for: date)).day ?? 0
    }

    /// La course où le genou fait mal : vers la 4e semaine.
    private static func painRun(_ a: FictionalAthlete) -> Int { min(a.days, 4) * 3 }

    // MARK: Règles vérifiées chaque matin

    private static func check(_ sessions: [PlannedSession], eve: [String: PlannedSession], today: String, ids: Set<String>,
                              store: PlanStore, into r: inout LifeResult) {
        let added = sessions.filter { !ids.contains($0.id) }
        if !added.isEmpty { r.problems.append("\(today) : \(added.count) séance(s) ajoutée(s), rattrapage") }
        // Le lundi, le coach décide de la semaine ; les autres jours, la séance du jour ne bouge que pour la récupération.
        let monday = PlanWeeks.start(of: PlanDate.date(today) ?? .now)
        for s in sessions where s.date == today && Day.key(monday) != today {
            guard let before = eve[s.id], before != s, !Recovery.notes.contains(s.coachNote ?? "") else { continue }
            r.problems.append("\(today) : « \(s.title) » changée le jour même (\(before.coachNote ?? "plan") → \(s.coachNote ?? "plan"))")
        }
        for s in sessions where s.date == today && s.type == .run {
            guard let pain = store.logs.last(where: { $0.pain?.marked == true }),
                  let days = cal.dateComponents([.day], from: cal.startOfDay(for: pain.completedAt), to: s.dayStart ?? .now).day,
                  (1...3).contains(days) else { continue }
            r.problems.append("\(today) : course « \(s.title) » \(days) j après une douleur marquée")
        }
    }

    // MARK: Le corps répond

    private static func hardMinutes(_ s: PlannedSession) -> Double {
        if s.isRunTest { return 14 }
        if s.type == .circuit { return LoadPlanner.minutes(of: s) * 0.35 }
        return IntervalPlanner.hardMinutes(of: s)
    }

    private static func effort(_ s: PlannedSession, minutes: Double, hard: Double, body: Body, noise: Double, badNight: Bool) -> Int {
        let tired = 2.5 * max(0, body.strain - 1.1) + (badNight ? 0.7 : 0)
        let base: Double
        if s.isAnyTest { base = 9 }
        else if s.type == .circuit { base = 7.5 }
        else if s.type == .strength { base = s.hasWod ? 8 : 6 }
        else if hard > 0 { base = 7.5 + 3.5 * (hard / max(body.tolerance, 1) - 1) }
        else { base = 3.7 + minutes / 60 }
        return min(10, max(2, Int((base + tired + 0.6 * noise).rounded())))
    }

    private static func wods(_ s: PlannedSession, body: Body, noise: Double) -> [ChronoResult] {
        (s.renfo?.blocks ?? []).compactMap { b in
            let pace = 3.2 * (1 + 0.02 * noise) / body.strength
            switch b.format {
            case .forTime:
                let reps = (b.roundReps ?? []).flatMap { $0 }.reduce(0, +)
                return reps > 0 ? ChronoResult(kind: b.kind, format: b.format, sec: Int(Double(reps) * pace), rounds: nil, reps: nil, splits: []) : nil
            case .amrap:
                let round = b.exercises.reduce(0) { $0 + ($1.reps ?? 0) }
                guard let cap = b.capSec, round > 0 else { return nil }
                let reps = Int(Double(cap) / pace)
                return ChronoResult(kind: b.kind, format: b.format, sec: nil, rounds: Double(reps) / Double(round), reps: reps, splits: [])
            default: return nil
            }
        }
    }

    // MARK: Activités

    private static func activity(_ id: String, _ start: Date, _ minutes: Double, _ kind: String, km: Double?, heart: Double) -> HealthActivity {
        HealthActivity(id: id, start: start, end: start.addingTimeInterval(minutes * 60), kind: kind, durationSec: minutes * 60,
                       distanceKm: km, avgHR: heart, sourceName: "Démo", sourceBundleId: "demo")
    }

    /// Six semaines de footings avant le plan, pour un niveau connu.
    private static func past(_ a: FictionalAthlete, body: Body, dice: Dice) -> [HealthActivity] {
        let p = a.startingPoint
        guard let weekly = p.plausibleRunMinutes else { return [] }
        let count = min(4, max(1, Int(weekly / 40))), monday = cal.startOfDay(for: FictionalAthlete.today)
        return (1...6).flatMap { w in
            (0..<count).compactMap { i in
                guard let day = cal.date(byAdding: .day, value: -7 * w + i * 2, to: monday),
                      let start = cal.date(bySettingHour: 18, minute: 0, second: 0, of: day) else { return nil }
                let minutes = weekly / Double(count) * (i == count - 1 ? 1.2 : 0.95)
                return activity("\(a.name)-avant-\(w)-\(i)", start, minutes, "running",
                                km: body.speed * 0.68 * (1 + 0.015 * dice.noise(-7 * w - i, "allure")) * minutes / 60, heart: 138)
            }
        }.sorted { $0.start < $1.start }
    }
}
