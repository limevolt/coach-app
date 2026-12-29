// WeekComposer.swift — coach local (#43) : combien de séances de chaque module, et lesquelles, pour une semaine.
// Le placement dans les jours (règles d'enchaînement) est dans `DayPlacer`.

import Foundation

/// Une séance choisie pour la semaine, pas encore placée.
struct ComposedSession: Equatable {
    var kind: SessionKind
    var minutes: Int
    /// Jour imposé (cours collectif), sinon nil.
    var fixedDay: Int? = nil
    var time: String? = nil
    /// Semaine 1 sans niveau connu : séance test (#43).
    var isTest: Bool = false
    /// Effort dur au plus, en minutes (dose de la semaine, `HardDose`).
    var hardLimit: Double? = nil
    /// Renfo (#219) : longueur prévue et rang de la séance renfo dans la semaine.
    var renfoLength: RenfoLength? = nil
    var renfoIndex: Int = 0
    var renfoLighterWeek = false
    var renfoHardSameDay = false
    /// Renfo en version calme, sans défi (#168, A) : fait la place d'une 2e séance rapide ; ne compte pas comme dur.
    var isCalm = false
    /// Séance d'origine, quand le renfo calme est passé au haut du corps.
    var calmFrom: SessionKind? = nil

    var countsAsHard: Bool { kind.countsAsHard && !isCalm }
}

extension DayLoad {
    init(_ sessions: [ComposedSession]) {
        self.init(sessions.map(\.kind))
        hard = sessions.contains(where: \.countsAsHard)
    }
}

enum WeekComposer {
    /// Nombre maximal de séances par semaine, par module.
    static func maxSessions(_ module: CoachModuleID) -> Int {
        switch module {
        case .run: return 5
        case .strength: return 3
        case .martialCross: return 2
        }
    }

    /// Jours utilisables : jours possibles, avec toujours au moins un jour de repos complet.
    static func usableDays(_ settings: PlanSettings) -> [Int] {
        var days = settings.effectiveTrainingDays.sorted()
        if days.count == 7 {
            // On retire un jour qui n'est ni un cours, ni un jour à la salle si possible (lundi d'abord).
            let fixed = Set(settings.modules.compactMap { $0.hasClass ? $0.classDay : nil })
            // Un jour calme d'abord (#292) : les jours pour performer sont ceux qui font progresser.
            let removable = days.first { settings.calmDays.contains($0) && !fixed.contains($0) && !settings.gymDays.contains($0) }
                ?? days.first { !fixed.contains($0) && !settings.gymDays.contains($0) }
                ?? days.first { !fixed.contains($0) } ?? days[0]
            days.removeAll { $0 == removable }
        }
        return days
    }

    /// Répartition des séances entre modules : 1 chacun (la principale d'abord), puis la principale
    /// jusqu'à son maximum, puis les compléments à tour de rôle. Un cours collectif compte toujours.
    static func counts(settings: PlanSettings, dayCount: Int) -> [CoachModuleID: Int] {
        var counts: [CoachModuleID: Int] = [:]
        let order = [settings.principal] + settings.activeModules.filter { $0 != settings.principal }
        var left = dayCount
        let mc = settings.choice(for: .martialCross)
        let hasClass = mc?.hasClass == true
        let hasSolo = mc?.hasSolo == true
        if hasClass, left > 0 {
            counts[.martialCross] = 1
            left -= 1
        }
        // Une séance par discipline (le cours compte comme celle du martial cross).
        for module in order where left > 0 && counts[module] == nil {
            counts[module] = 1
            left -= 1
        }
        func canAdd(_ m: CoachModuleID) -> Bool {
            guard let c = counts[m] else { return false }
            if m == .martialCross {
                // Seul + cours : la séance seule est un bonus, 2 séances au total, cours compris (#45).
                return hasSolo && c < (hasClass ? 2 : maxSessions(m))
            }
            return c < maxSessions(m)
        }
        // La principale prend environ la moitié des jours.
        let principalTarget = max(1, Int((Double(dayCount) / 2).rounded(.up)))
        while left > 0, canAdd(settings.principal), (counts[settings.principal] ?? 0) < principalTarget {
            counts[settings.principal, default: 0] += 1
            left -= 1
        }
        var progressed = true
        while left > 0 && progressed {
            progressed = false
            for module in order where left > 0 && canAdd(module) {
                counts[module, default: 0] += 1
                left -= 1
                progressed = true
            }
        }
        return counts
    }

    // MARK: - Séances types de la semaine

    static func runKinds(count n: Int, week: PlanWeek, choice: ModuleChoice, profile: AthleteProfile,
                         intensity: PlanIntensity = .moderate, goal: GoalProfile? = nil) -> [SessionKind] {
        guard n > 0 else { return [] }
        let stairs = choice.variants.contains(.stairs) && profile.staircases.contains { $0.isValid && !$0.isVeryShort }
        let trail = choice.variants.contains(.trail)
        let long: SessionKind = (week.phase == .specific && week.index % 2 == 0 && !week.isDeload)
            ? .longRunProgressive : .longRunEasy
        if n == 1 { return [long] }

        // Rang compté sans les semaines allégées : elles tombaient toujours sur la même séance (#230).
        let rank = week.index - week.index / intensity.deloadEvery
        var quality: [SessionKind]
        switch week.phase {
        case .base: quality = [.hillsOrStairs]
        // Escaliers cochés (et un escalier encodé) : ils restent au programme en développement (#230), une semaine de
        // progression sur deux quand il n'y a qu'une séance dure. Avant, ils disparaissaient jusqu'à la fin du plan.
        case .development: quality = [.longIntervals, stairs ? .hillsOrStairs : .tempo]
        // Intervalles longs une semaine sur deux (28/12/2026) : sans eux, l'effort dur tombait de moitié avant l'épreuve.
        case .specific: quality = [.shortIntervals, stairs ? .stairsEndurance : (rank % 2 == 0 ? .longIntervals : .hillsOrStairs)]
        case .taper: quality = [.shortIntervals]
        case .maintenance: quality = [.tempo]
        }
        // Objectif (#177) : la séance clé tirée du parcours passe en premier (2 semaines sur 3 s'il n'y a qu'une séance de qualité).
        let preferred = goal?.runQuality(phase: week.phase, stairs: stairs)
        if let preferred {
            quality = preferred
        }
        // « Soutenu » et « Intense » (28/12/2026, #168) : le seuil dès la phase de base, en plus des côtes ou en alternance.
        // Sinon, les premières semaines n'avaient qu'environ 5 min d'effort dur.
        // Jamais avec une zone à ménager que le seuil sollicite.
        if week.phase == .base, intensity > .moderate, quality.count == 1, quality != [.tempo],
           SessionKind.tempo.stressedZones.isDisjoint(with: profile.sparedZones) { quality.append(.tempo) }
        if preferred == nil, quality.count == 2, rank % 2 == 1 {
            // Alternance d'une semaine à l'autre pour la deuxième séance de qualité.
            quality.reverse()
        }
        // #47 : 2 séances = 1 qualité + sortie longue ; 3 = 1 qualité + footing + sortie longue ; 4 et plus = 2 qualités
        // (plafonné ensuite par la part d'intensité, voir PlanGenerator.capIntensity) ; en base, une seule qualité en « Doux » et « Modéré ».
        // Prudence (relecture entraîneur, à valider dans #47) : 2 qualités seulement à partir de 4 courses.
        // #57 : le nombre de qualités dépend de l'intensité du plan (« Modéré » = règle ci-dessus).
        var qualityCount = intensity.qualityRuns(count: n, phase: week.phase)
        if week.tapers || week.phase == .maintenance { qualityCount = 1 }
        // En base, le seuil ne s'ajoute aux côtes que s'il reste un footing facile (le trail prend une place).
        let trailWeek = trail && !week.isDeload && (week.index % 2 == 0 || goal?.weeklyTrail == true)
        if week.phase == .base, qualityCount == 2, n - 3 - (trailWeek ? 1 : 0) < 1 { qualityCount = 1 }
        // Semaine allégée : moins de volume, mais une séance rapide courte reste (Bosquet 2007 : garder l'intensité ; Nuuttila
        // 2022 : une séance d'intervalles en semaine de récupération). « Doux » : aucune, comme avant.
        // Zone à ménager que cette séance sollicite : aucune non plus.
        if week.isDeload {
            let tender = quality.first.map { !$0.stressedZones.isDisjoint(with: profile.sparedZones) } ?? false
            qualityCount = intensity == .gentle || tender ? qualityCount - 1 : 1
        }
        if let goal { qualityCount = goal.qualityCount(qualityCount) }
        qualityCount = max(0, min(qualityCount, quality.count, n - 1))

        // Deux séances dures : escaliers chaque semaine, intervalles longs et tempo en alternance. La seconde devient un
        // footing si la semaine a trop de séances dures (`capIntensity`) : les escaliers ne sont donc pas toujours premiers.
        // Un objectif daté (#177) a déjà fixé ses séances clés : il garde la main.
        if preferred == nil, week.phase == .development, stairs, qualityCount == 2 {
            quality = rank % 2 == 0 ? [.longIntervals, .hillsOrStairs] : [.hillsOrStairs, .tempo]
        }

        // Objectif avec une seule séance de qualité : la séance clé 2 semaines sur 3, la suivante de la liste la 3e.
        // Toujours une seule séance dure ; sans cela, un parcours vallonné ne donnerait que des côtes jusqu'à l'épreuve.
        if preferred != nil, qualityCount == 1, quality.count > 1, rank % 3 == 2 {
            quality.swapAt(0, 1)
        }

        var kinds = Array(quality.prefix(qualityCount)) + [long]
        var easy = n - kinds.count
        if trailWeek && easy > 0 {
            kinds.append(.trailRun)
            easy -= 1
        }
        kinds += Array(repeating: .easyRun, count: max(0, easy))
        return kinds
    }

    static func strengthKinds(count n: Int, week: PlanWeek, settings: PlanSettings, profile: AthleteProfile) -> [SessionKind] {
        guard n > 0 else { return [] }
        let light = week.isDeload || week.tapers
        let runActive = settings.choice(for: .run) != nil
        let heavy = !profile.strengthGoals.isDisjoint(with: [.strength, .muscle])
        var kinds: [SessionKind] = []
        // Bloc course (#293) : le renfo qui reste travaille tout le corps, pour garder la force.
        let keepsStrength = !light && settings.raceFocus?.gives == .strength
            && focusIndex(settings: settings, profile: profile, week: week) != nil
        if runActive, !keepsStrength { kinds.append(.runnerCore) }
        // Objectif qui monte (#177) : renfo de soutien ciblé, jambes et gainage d'abord.
        let legsFirst = settings.eventGoal?.strengthLegsFirst == true
        let rotation: [SessionKind] = legsFirst ? [.strengthLower, .strengthFull, .strengthUpper]
            : heavy
            ? (week.index % 2 == 0 ? [.strengthLower, .strengthUpper, .strengthFull] : [.strengthUpper, .strengthLower, .strengthFull])
            : [.strengthUpper, .strengthFull, .strengthLower]
        if keepsStrength { kinds.append(legsFirst ? .strengthLower : .strengthFull) }
        var i = 0
        while kinds.count < n {
            kinds.append(rotation[i % rotation.count])
            i += 1
        }
        if light { kinds = Array(kinds.prefix(1)) }
        return kinds
    }

    /// Zone à ménager (#47) : une variante plus douce si elle existe ; sinon, une séance dure non clé devient
    /// un footing, et les autres sont raccourcies (`reduced`).
    static func spared(_ kind: SessionKind, zones: Set<BodyZone>) -> (kind: SessionKind, reduced: Bool) {
        let gentler = sparing(kind, zones: zones)
        guard !gentler.stressedZones.isDisjoint(with: zones) else { return (gentler, false) }
        if gentler.module == .run && gentler.countsAsHard && !gentler.isKeySession { return (.easyRun, true) }
        return (gentler, true)
    }

    /// Remplace une séance qui sollicite une zone à ménager, quand une variante plus douce existe (#47).
    static func sparing(_ kind: SessionKind, zones: Set<BodyZone>) -> SessionKind {
        guard !kind.stressedZones.isDisjoint(with: zones) else { return kind }
        let alternatives: [SessionKind]
        switch kind {
        case .stairsEndurance, .hillsOrStairs: alternatives = [.longIntervals, .tempo]
        case .trailRun: alternatives = [.easyRun]
        case .shortIntervals: alternatives = [.longIntervals, .tempo]
        case .strengthLower: alternatives = [.strengthUpper]
        case .strengthFull: alternatives = [.strengthUpper]
        default: alternatives = []
        }
        let current = kind.stressedZones.intersection(zones).count
        return alternatives.first { $0.stressedZones.intersection(zones).count < current } ?? kind
    }
}
