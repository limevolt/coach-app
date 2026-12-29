// YourDays.swift — « Tes jours » (#292) : chaque jour, performer, calme ou repos, et ce qu'il y a à portée (salle, escalier).
// Logique pure (YourDaysTests) : la page l'affiche, `PlanSettings` la garde.

import Foundation

struct YourDays: Equatable {
    enum Level: String, CaseIterable, Hashable {
        case perform, calm, rest

        var label: String {
            switch self {
            case .perform: return "Performer"
            case .calm: return "Calme"
            case .rest: return "Repos"
            }
        }
    }

    enum Place: Hashable { case gym, stairs }

    private var training: Set<Int>
    private var calm: Set<Int>
    private var gym: Set<Int>
    private var stairs: Set<Int>
    let classDays: Set<Int>
    /// Le programme demande-t-il la salle, l'escalier ?
    let usesGym: Bool
    let usesStairs: Bool

    init(settings: PlanSettings, profile: AthleteProfile, usesGym: Bool) {
        training = settings.effectiveTrainingDays
        calm = settings.calmDays.intersection(training).subtracting(settings.classDays)
        gym = settings.gymDays.intersection(training)
        stairs = settings.stairDays ?? Set(1...7)
        classDays = settings.classDays
        self.usesGym = usesGym
        usesStairs = settings.usesStairs(profile)
    }

    func level(_ day: Int) -> Level {
        if classDays.contains(day) { return .perform }
        guard training.contains(day) else { return .rest }
        return calm.contains(day) ? .calm : .perform
    }

    /// Ce que ce jour propose : pas d'escalier un jour calme, rien un jour de repos ni le jour du cours.
    func places(_ day: Int) -> [Place] {
        guard !classDays.contains(day), level(day) != .rest else { return [] }
        return (usesGym ? [.gym] : []) + (usesStairs && level(day) == .perform ? [.stairs] : [])
    }

    func has(_ place: Place, on day: Int) -> Bool {
        places(day).contains(place) && (place == .gym ? gym : stairs).contains(day)
    }

    mutating func set(_ level: Level, on day: Int) {
        guard !classDays.contains(day), level != self.level(day) else { return }
        if level == .rest {
            training.remove(day)
            // Remis plus tard, il ne redevient pas un jour de salle tout seul (#194).
            gym.remove(day)
        } else {
            training.insert(day)
        }
        if level == .calm { calm.insert(day) } else { calm.remove(day) }
    }

    mutating func toggle(_ place: Place, on day: Int) {
        guard places(day).contains(place) else { return }
        switch place {
        case .gym: gym.formSymmetricDifference([day])
        case .stairs: stairs.formSymmetricDifference([day])
        }
    }

    /// Les réglages avec ces jours.
    func applied(to settings: PlanSettings) -> PlanSettings {
        var s = settings.choosingTrainingDays(training)
        s.gymDays = gym
        s.calmDays = calm
        // Partout : pas de préférence, comme avant ce réglage.
        if usesStairs { s.stairDays = s.performDays.isSubset(of: stairs) ? nil : stairs.intersection(s.effectiveTrainingDays) }
        return s
    }

    /// Les mêmes choix sur des réglages relus : le cours a pu changer de jour pendant ce temps (`old` : avant).
    func applied(to fresh: PlanSettings, after old: PlanSettings) -> PlanSettings {
        var copy = self
        // L'ancien jour du cours n'était à l'entraînement que pour lui.
        copy.training.subtract(old.effectiveTrainingDays.subtracting(old.trainingDays))
        return copy.applied(to: fresh)
    }

    // MARK: Assez de jours pour performer ?

    /// Jours pour performer qu'il faut au coach chaque semaine, hors cours.
    static func needed(_ s: PlanSettings) -> Int {
        let counts = WeekComposer.counts(settings: s, dayCount: WeekComposer.usableDays(s).count)
        let runs = counts[.run] ?? 0
        return (runs > 0 ? s.currentIntensity.qualityRuns(count: runs, phase: .development) : 0) + soloCircuits(s)
    }

    private static func soloCircuits(_ s: PlanSettings) -> Int {
        let counts = WeekComposer.counts(settings: s, dayCount: WeekComposer.usableDays(s).count)
        return max(0, (counts[.martialCross] ?? 0) - s.classDays.count)
    }

    /// Le plus de jours pris dans `days` sans qu'aucun ne touche l'autre (dimanche touche lundi).
    static func apart(_ days: Set<Int>) -> Int {
        (0..<128).filter { mask in
            (0..<7).allSatisfy { d in
                mask & (1 << d) == 0 || (days.contains(d + 1) && mask & (1 << ((d + 1) % 7)) == 0)
            }
        }.map(\.nonzeroBitCount).max() ?? 0
    }

    /// Jours pour performer qui ne touchent pas un cours : lui aussi fatigue.
    private static func free(_ s: PlanSettings) -> Set<Int> {
        s.performDays.filter { day in !s.classDays.contains { next(day, to: $0) } }
    }

    private static func next(_ a: Int, to b: Int) -> Bool { [1, 6].contains(abs(a - b)) }

    /// Sans le lundi, il manquerait un jour pour performer : la sortie longue ne va pas la veille.
    static func mondayMatters(_ s: PlanSettings) -> Bool {
        let days = free(s)
        guard !s.calmDays.isEmpty, days.contains(1) else { return false }
        let solo = soloCircuits(s)
        return apart(days.subtracting([1])) < min(3, needed(s))
            || (solo > 0 && s.gymDays.contains(1) && s.performDays.intersection(s.gymDays).count <= solo)
    }

    /// « Il me faut deux jours pour performer, pas collés. Samedi irait bien. » Un conseil, jamais un refus. nil : tout va bien.
    static func advice(_ s: PlanSettings, profile: AthleteProfile) -> String? {
        let need = min(3, needed(s)), open = free(s)
        func words(_ n: Int) -> String { ["un jour", "deux jours", "trois jours"][min(n, 3) - 1] }
        guard need > 0 else { return nil }
        guard apart(open) < need else {
            // Le martial cross seul se fait à la salle quand il n'y a pas de sac à la maison.
            let solo = soloCircuits(s)
            guard !s.calmDays.isEmpty, solo > 0, !SessionKind.martialCrossSolo.requiredEquipment.isSubset(of: profile.homeEquipment),
                  s.performDays.intersection(s.gymDays).count < solo else { return nil }
            return "Pour le martial cross, il me faut \(words(solo)) pour performer à la salle."
        }
        let text = "Il me faut \(words(need)) pour performer\(need > 1 ? ", pas collés" : "")."
        func room(_ day: Int) -> Int {
            open.union(s.classDays).map { min(abs($0 - day), 7 - abs($0 - day)) }.min() ?? 7
        }
        // Un jour calme d'abord : il est déjà à l'entraînement.
        let better = Set(1...7).subtracting(open).subtracting(s.classDays)
            .filter { day in !s.classDays.contains { next(day, to: $0) } && apart(open.union([day])) > apart(open) }
            .sorted { a, b in
                (s.calmDays.contains(a) ? 0 : 1, -room(a), -a) < (s.calmDays.contains(b) ? 0 : 1, -room(b), -b)
            }
        guard let day = better.first else { return text }
        return "\(text) \(TrainingDays.names[day - 1].capitalizedFirst) irait bien."
    }
}

extension PlannedSession {
    /// Demande un jour pour performer (#292), comme `SessionKind.needsPerformDay` : séance rapide, test de course, circuit. Ni une
    /// sortie longue, ni un trail.
    var needsPerformDay: Bool {
        guard type != .strength, title != SessionKind.trailRun.label else { return false }
        return !DayOffPlanner.isLongRun(self) && role == .quality
    }
}
