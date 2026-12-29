// PlanDraft.swift — assistant de création d'un plan (#45) : les choix en cours, avant de créer le plan.
// La validation vient du modèle du coach (PlanSettings.validationIssues), étape par étape.

import Foundation
import Observation

enum WizardStep: Int, CaseIterable, Hashable {
    case objective = 1, disciplines, availability, equipment, level, intensity, summary

    var title: String {
        switch self {
        case .objective: return "Ton objectif"
        case .disciplines: return "Tes disciplines"
        case .availability: return "Tes disponibilités"
        case .equipment: return "Ton matériel"
        case .level: return "Ton niveau"
        case .intensity: return "Ton intensité"
        case .summary: return "Ton plan"
        }
    }

    var subtitle: String? {
        switch self {
        case .objective: return "Une course à préparer, ou simplement être en forme ?"
        case .disciplines: return "Que veux-tu faire ? Le coach décide des séances."
        case .availability: return "Quand peux-tu t'entraîner ?"
        case .equipment: return "Le coach ne propose que des exercices faisables."
        case .level: return "D'où pars-tu ? Pour doser les premières semaines."
        case .intensity: return "Jusqu'où veux-tu pousser ? Séances dures : fractionné, côtes, escaliers, circuits intenses."
        case .summary: return nil
        }
    }

    /// Erreurs qui bloquent « Continuer » à cette étape.
    func blocks(_ issue: PlanSettingsIssue) -> Bool {
        self == .summary || self == Self.step(for: issue)
    }

    /// L'étape où chaque erreur se corrige (switch exhaustif : une nouvelle erreur doit choisir son étape).
    static func step(for issue: PlanSettingsIssue) -> WizardStep {
        switch issue {
        case .eventDateMissing, .eventTooClose, .invalidStartDate:
            return .objective
        case .noModule, .noVariant, .duplicateModule, .principalNotActive, .invalidClassSchedule:
            return .disciplines
        case .noTrainingDay, .invalidSessionMinutes, .invalidLongRunMinutes:
            return .availability
        case .gymNeededWithoutGymDay, .missingEquipment, .stairsWithoutStaircase:
            return .equipment
        }
    }
}

@Observable
@MainActor
final class PlanDraft {
    var hasEvent = true
    var eventName = ""
    var eventDate: Date
    var modules: [CoachModuleID: ModuleChoice] = [:]
    var principal: CoachModuleID?
    var trainingDays: Set<Int> = []
    var sessionMinutes = 60
    var longRunMinutes: Int?
    /// Profil d'objectif (#177) : gardé d'un plan à l'autre (sortie longue automatique, séances clés).
    var goal: GoalProfile?
    var gymDays: Set<Int> = []
    var allowTwoSessionsPerDay = false
    /// Mini-séances les jours de repos (#205) : gardées telles quelles quand on modifie le plan.
    var restDayMini = false
    /// Garde-fous allégés (#168) : gardés aussi.
    var lightGuardsFrom: String?
    var raceFocus: RaceFocus?
    /// Nouveau plan : oui. Plan ouvert pour être modifié : comme à sa création (#295).
    var liftsLowStart: Bool? = true
    /// Courses officielles en plus de l'objectif (#177).
    var races: [PlanRace] = []
    var profile: AthleteProfile
    var startLevel: StartLevelSource = .test
    /// Minutes de course par semaine lues dans Santé (niveau « Santé »).
    var healthRunMinutes: Double?
    /// Plus longue course des 30 derniers jours lue dans Santé.
    var healthLongestRun: Double?
    /// Séances par semaine lues dans Santé (toutes disciplines) : intensité conseillée (#57).
    var healthSessions: Double?
    /// Intensité choisie ; tant que l'utilisateur n'a rien touché, c'est celle conseillée (`intensity`).
    var chosenIntensity: PlanIntensity?
    var healthState: HealthState = .notAsked
    var name = ""
    var nameEdited = false
    var notes = ""

    enum HealthState: Equatable { case notAsked, reading, found, nothing }

    /// Le niveau de départ réellement utilisé : Santé seulement si une course plausible y a été trouvée.
    var usesHealthData: Bool { startLevel == .health && startingPoint.plausibleRunMinutes != nil }

    /// Quelque chose a-t-il été saisi ? (« Annuler » demande alors confirmation.)
    var hasChanges: Bool {
        !activeModules.isEmpty || !trainingDays.isEmpty || !eventName.isEmpty || !hasEvent
            || profile != initialProfile || !notes.isEmpty || nameEdited
    }
    /// Jours calmes et jours d'escalier du plan modifié (#292) : l'assistant ne les demande pas, il les garde.
    @ObservationIgnored private var previousDays: PlanSettings?
    @ObservationIgnored private var initialProfile = AthleteProfile()

    /// Délai minimal avant l'événement, pour le choix de la date.
    let earliestEventDate: Date

    init(today: Date = .now, previous: PlanSettings? = nil, profile: AthleteProfile = CoachStorage.loadProfile()) {
        let cal = Calendar.current
        let start = cal.startOfDay(for: today)
        earliestEventDate = cal.date(byAdding: .day, value: PlanSettings.minimumDaysBeforeEvent, to: start) ?? start
        eventDate = cal.date(byAdding: .day, value: 7 * 16, to: start) ?? start
        self.profile = profile
        initialProfile = profile
        if let previous { load(previous) }
    }

    /// Modifier un plan en cours (#46) : l'assistant repart des réglages enregistrés.
    private func load(_ s: PlanSettings) {
        if case .event(let n, let date) = s.objective, let d = StrictDate.date(date) {
            hasEvent = true
            eventName = n
            eventDate = max(d, earliestEventDate)
        } else {
            hasEvent = false
        }
        for choice in s.modules { modules[choice.module] = choice }
        principal = s.principal
        trainingDays = s.trainingDays
        sessionMinutes = s.sessionMinutes
        longRunMinutes = s.longRunMinutes
        goal = s.goal
        gymDays = s.gymDays
        previousDays = s
        allowTwoSessionsPerDay = s.allowTwoSessionsPerDay
        restDayMini = s.restDayMini
        lightGuardsFrom = s.lightGuardsFrom
        raceFocus = s.raceFocus
        liftsLowStart = s.liftsLowStart
        races = s.races
        startLevel = s.startLevel
        chosenIntensity = s.currentIntensity
        name = s.name
        nameEdited = true
        notes = s.description ?? ""
    }

    // MARK: Disciplines

    func isActive(_ module: CoachModuleID) -> Bool { modules[module] != nil }

    /// Décocher garde les variantes en mémoire le temps de l'assistant.
    @ObservationIgnored private var remembered: [CoachModuleID: ModuleChoice] = [:]

    func toggle(_ module: CoachModuleID) {
        if let current = modules[module] {
            remembered[module] = current
            modules[module] = nil
            if principal == module { principal = activeModules.first }
        } else {
            modules[module] = remembered[module] ?? ModuleChoice(module: module)
            if principal == nil { principal = module }
        }
    }

    func toggle(_ variant: ModuleVariant) {
        guard var choice = modules[variant.module] else { return }
        if choice.variants.contains(variant) { choice.variants.remove(variant) } else { choice.variants.insert(variant) }
        // Cours collectif coché : jour et heure proposés par défaut (modifiables juste en dessous).
        if variant == .group && choice.variants.contains(.group) {
            if choice.classDay == nil { choice.classDay = 4 }
            if choice.classTime == nil { choice.classTime = "19:00" }
        }
        modules[variant.module] = choice
    }

    var activeModules: [CoachModuleID] { CoachModuleID.allCases.filter { modules[$0] != nil } }

    var needsGymDays: Bool {
        modules[.strength]?.variants.contains(.gym) == true || modules[.martialCross]?.hasSolo == true
    }

    /// Jours proposés pour la salle : les jours possibles, sans le jour d'un cours collectif, où le moteur ne place
    /// rien d'autre que le cours (#200).
    var gymDayChoices: [Int] {
        let classDays = Set(modules.values.compactMap { $0.hasClass ? $0.classDay : nil })
        return trainingDays.filter { (1...7).contains($0) }.subtracting(classDays).sorted()
    }

    /// Une séance demande la salle mais aucun jour à la salle n'est choisi (affiché aussi à l'étape Matériel).
    var missingGymDay: Bool {
        issues().contains { if case .gymNeededWithoutGymDay = $0 { return true } else { return false } }
    }

    var usesStairs: Bool { modules[.run]?.variants.contains(.stairs) == true }

    // MARK: Matériel du martial cross seul (#224, maquette validée le 23/12/2026)

    var martialSolo: Bool { modules[.martialCross]?.hasSolo == true }

    /// Un tapis de course ou un rameur, à la maison ou à la salle (si un jour à la salle est choisi).
    var hasCardioMachine: Bool {
        let machines: Set<Equipment> = [.treadmill, .rower]
        return !machines.isDisjoint(with: profile.homeEquipment)
            || (!gymDays.isEmpty && !machines.isDisjoint(with: profile.gymEquipment))
    }

    /// Sans tapis ni rameur : par quoi l'atelier cardio est remplacé (corde si on en a une, sinon course dehors).
    var cardioFallbackNote: String? {
        guard martialSolo, !hasCardioMachine else { return nil }
        return profile.homeEquipment.contains(.jumpRope)
            ? "Sans tapis ni rameur, le cardio du martial cross se fera à la corde."
            : "Sans tapis ni rameur, le cardio du martial cross se fera en courant dehors."
    }

    // MARK: Réglages

    var suggestedName: String { settings(name: "").suggestedName }

    func settings(name override: String? = nil, today: Date = .now) -> PlanSettings {
        let objective: PlanObjective = hasEvent
            ? .event(name: eventName.trimmingCharacters(in: .whitespaces), date: PlanCalendar.string(eventDate))
            : .fitness
        var s = PlanSettings(id: "coach-\(PlanCalendar.string(today))-\(Int(today.timeIntervalSince1970))",
                             name: override ?? (nameEdited && !name.isEmpty ? name : ""),
                             description: notes.isEmpty ? nil : notes,
                             objective: objective,
                             // Repasse par ModuleChoice.init : jour/heure d'un cours décoché oubliés.
                             modules: activeModules.compactMap { modules[$0] }.map {
                                 ModuleChoice(module: $0.module, variants: $0.variants,
                                              classDay: $0.classDay, classTime: $0.classTime)
                             },
                             principal: principal ?? activeModules.first ?? .run,
                             trainingDays: trainingDays,
                             sessionMinutes: sessionMinutes,
                             gymDays: gymDays.intersection(gymDayChoices),
                             startLevel: startLevel,
                             intensity: intensity,
                             startDate: PlanCalendar.string(today))
        if let kept = previousDays?.choosingTrainingDays(s.effectiveTrainingDays) {
            s.calmDays = kept.calmDays.intersection(s.effectiveTrainingDays)
            s.stairDays = kept.stairDays?.intersection(s.effectiveTrainingDays)
        }
        s.longRunMinutes = modules[.run] == nil ? nil : longRunMinutes
        s.allowTwoSessionsPerDay = allowTwoSessionsPerDay
        s.restDayMini = restDayMini
        s.lightGuardsFrom = lightGuardsFrom
        s.raceFocus = raceFocus
        s.liftsLowStart = liftsLowStart
        s.races = hasEvent ? races : []
        s.goal = goal
        if s.name.isEmpty { s.name = s.suggestedName }
        // Gardé pour recalculer plus tard les semaines à venir à l'identique (#46).
        if startLevel == .health { s.startingPoint = startingPoint }
        return s
    }

    func issues(today: Date = .now) -> [PlanSettingsIssue] {
        settings(today: today).validationIssues(profile: profile, today: today)
    }

    /// Première erreur qui bloque cette étape (affichée sous « Continuer » grisé).
    func blockingIssue(at step: WizardStep, today: Date = .now) -> PlanSettingsIssue? {
        issues(today: today).first { step.blocks($0) }
    }

    var startingPoint: StartingPoint {
        startLevel == .health ? StartingPoint(runMinutesPerWeek: healthRunMinutes, sessionsPerWeek: healthSessions,
                                               longestRunMinutes: healthLongestRun) : .unknown
    }

    // MARK: Intensité (#57)

    /// Séances par semaine connues (niveau « Santé » seulement).
    var historySessions: Double? { startingPoint.plausibleSessionsPerWeek }

    /// Niveau marqué « Conseillé » : suit l'historique Santé.
    var recommendedIntensity: PlanIntensity { PlanIntensity.recommended(sessionsPerWeek: historySessions) }

    /// Intensité du plan : le choix de l'utilisateur, sinon celle conseillée.
    var intensity: PlanIntensity {
        get { chosenIntensity ?? recommendedIntensity }
        set { chosenIntensity = newValue }
    }

    /// Phrase sous le niveau choisi quand le coach doit commencer plus bas (garde-fou).
    func intensityNote(for level: PlanIntensity, today: Date = .now) -> String? {
        let s = settings(today: today)
        var weekCount = PlanCalendar.fitnessHorizonWeeks
        if let first = s.firstDay(today: today), let event = s.objective.eventDate, first < event {
            weekCount = PlanCalendar.weeks(firstDay: first, eventDate: event).count
        }
        guard let ramp = PlanIntensity.rampNote(chosen: level, history: historySessions, weekCount: weekCount) else { return nil }
        guard let sessions = historySessions else { return ramp }
        let n = sessions.formatted(.number.precision(.fractionLength(0...1)))
        return "Dans Santé : \(n) séances par semaine ces 8 dernières semaines. " + ramp
    }
}
