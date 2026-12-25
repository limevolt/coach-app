// PlanGenerator.swift — coach local (#43) : crée un plan complet sur l'iPhone, sans IA, à partir des réglages.
// Sortie au format JSON actuel (`TrainingPlan`) : un plan du moteur, d'une IA ou importé se comporte pareil.
// Chaque décision importante est expliquée dans `GenerationReport` (affichable à l'utilisateur).

import Foundation

/// Point de départ connu (lu dans Santé par l'appelant), ou rien : départ prudent et séance test.
struct StartingPoint: Codable, Equatable {
    /// Minutes de course par semaine, en moyenne sur les dernières semaines.
    var runMinutesPerWeek: Double?
    /// Séances par semaine, toutes disciplines (sans marche ni étirements), en moyenne : règle l'intensité (#57).
    var sessionsPerWeek: Double? = nil

    static let unknown = StartingPoint(runMinutesPerWeek: nil)

    /// Au-delà de 3 séances par jour en moyenne, la donnée est ignorée.
    static let maxPlausibleSessions = 21.0

    var plausibleSessionsPerWeek: Double? {
        guard let v = sessionsPerWeek, v >= 0, v <= Self.maxPlausibleSessions else { return nil }
        return v
    }

    /// Au-delà, la donnée est ignorée (doublons, marche comptée comme course…).
    static let maxPlausibleRunMinutes = 600.0
    /// En dessous, on part quand même d'une petite base (une course courte).
    static let minStartRunMinutes = 30.0

    var plausibleRunMinutes: Double? {
        guard let v = runMinutesPerWeek, v >= 0, v <= Self.maxPlausibleRunMinutes else { return nil }
        return max(v, Self.minStartRunMinutes)
    }
}

struct GeneratedSession: Equatable {
    var date: Date
    var isoDay: Int
    var kind: SessionKind
    var minutes: Int
    var isTest: Bool
}

struct GeneratedWeek: Equatable {
    var week: PlanWeek
    var runMinutes: Int
    var sessions: [GeneratedSession]
    /// Semaine incomplète (début ou fin du plan) : moins de jours disponibles.
    var isPartial: Bool
}

struct GenerationReport: Equatable {
    var phases: [(phase: TrainingPhase, weeks: Int)]
    /// Ce que le moteur a dû changer pour respecter les règles (affiché à l'utilisateur).
    var adjustments: [String]
    var warnings: [PlanSettingsWarning]

    static func == (a: GenerationReport, b: GenerationReport) -> Bool {
        a.adjustments == b.adjustments && a.warnings == b.warnings
            && a.phases.map(\.phase) == b.phases.map(\.phase) && a.phases.map(\.weeks) == b.phases.map(\.weeks)
    }

    /// « Base 6 · Développement 6 · Spécifique 6 · Affûtage 2 »
    var phasesLabel: String {
        phases.map { "\($0.phase.label) \($0.weeks)" }.joined(separator: " · ")
    }
}

struct GeneratedPlan {
    var plan: TrainingPlan
    var weeks: [GeneratedWeek]
    var report: GenerationReport
}

enum PlanGeneratorError: Error, Equatable {
    case invalidSettings([PlanSettingsIssue])
}

/// Fin réelle de la semaine gardée quand on recalcule les semaines à venir (#46) : le placeur part du samedi
/// et du dimanche vraiment prévus (séance déplacée, allégée…), pas de ceux du plan recalculé.
struct WeekBoundary: Equatable {
    /// Lundi de la première semaine recalculée ("AAAA-MM-JJ").
    var monday: String
    var saturday: DayLoad
    var sunday: DayLoad
}

/// Semaine en cours quand on change le plan en cours de route (#122, #123) : le moteur ne compose que
/// le reste de la semaine, autour de ce qui est déjà passé ou fait.
struct CurrentWeek: Equatable {
    /// Lundi de la semaine ("AAAA-MM-JJ").
    var monday: String
    /// Jours (ISO) encore libres : à partir d'aujourd'hui, sans séance gardée.
    var openDays: Set<Int>
    /// Charge des jours déjà pris (passés ou faits), ISO → charge : les règles d'enchaînement en tiennent compte.
    var keptLoads: [Int: DayLoad]
    /// Séances déjà faites ou passées cette semaine : retirées de la semaine recomposée, la même séance
    /// d'abord (titre), sinon une du même rôle.
    var consumed: [Consumed]

    struct Consumed: Equatable {
        var role: SessionRole
        var title: String
    }
    /// Séances dures déjà faites ou passées : le plafond de l'intensité vaut pour toute la semaine.
    var keptHard: Int
    /// Minutes de course déjà faites ou passées.
    var keptRunMinutes: Int
    /// Minutes de course prévues cette semaine avant le changement : la semaine n'en prend pas plus en cours
    /// de route, et la semaine suivante part de là (+10 % au plus).
    var plannedRunMinutes: Int
    /// Courses qui restaient à faire avant le changement : préciser son objectif n'en retire pas (#177).
    var plannedRunsLeft: [PlannedRun] = []
    /// Zones déjà à ménager quand ces courses ont été prévues : leur durée en tient déjà compte.
    var sparedZonesBefore: Set<BodyZone> = []

    struct PlannedRun: Equatable {
        var role: SessionRole
        var minutes: Int
    }
    /// Courses déjà faites ou passées cette semaine.
    var keptRuns: Int = 0
}

extension DayLoad {
    /// Deux charges le même jour.
    func merged(_ other: DayLoad?) -> DayLoad {
        guard let other else { return self }
        return DayLoad(hard: hard || other.hard, legs: legs || other.legs, key: key || other.key)
    }
}

extension SessionKind {
    var isLongRun: Bool { self == .longRunEasy || self == .longRunProgressive }

    /// Rôle pour le coach, comme `PlannedSession.role`.
    var coachRole: SessionRole {
        switch self {
        case .longRunEasy, .longRunProgressive: return .longRun
        default:
            if module == .strength { return .strength }
            return countsAsHard ? .quality : .easyRun
        }
    }
}

/// Montée progressive après un changement de réglages en cours de plan (#196, valeurs décidées le 12/12/2026).
/// Calculée depuis l'ancien plan (`PlanChangePlanner.ramp`) ; sans elle, le plan se génère comme à sa création.
struct PlanRamp: Codable, Equatable {
    /// Lundi de la première semaine recalculée ("AAAA-MM-JJ").
    var monday: String
    /// Lundi du premier palier de durée : la première semaine complète (nil = `monday`). Le reste d'une semaine
    /// entamée garde l'ancienne durée, sinon un changement le dimanche ferait deux paliers d'un coup.
    var firstStepMonday: String? = nil
    /// Durée d'une séance avant le changement : une durée plus longue est atteinte par paliers.
    var sessionMinutesBefore: Int
    /// Volume de course d'où repartir (dernière semaine de progression prévue, × reprise après une pause), nil sans course.
    var runMinutesBefore: Int?
    /// Plus longue course prévue avant le changement (× reprise) : la sortie longue repart de là (+10 % ou +5 min).
    var longBefore: Int?
    /// La course reprend après une pause : on repart de `runMinutesBefore`, pas de la semaine en cours (vide).
    var runResumes = false
    /// Disciplines ajoutées (absentes des 4 dernières semaines) : 1re semaine en phase de base (mise en route).
    var newModules: Set<CoachModuleID> = []

    /// B. Hausse d'une durée de séance : +15 % par semaine, ou +10 min, le plus grand.
    static let sessionIncrease = 0.15
    static let sessionStepMinutes = 10.0

    /// Durée d'une séance la semaine `k` (0 = semaine du changement). Une baisse vaut tout de suite.
    func sessionMinutes(week k: Int, target: Int) -> Int {
        guard target > sessionMinutesBefore, k >= 0 else { return target }
        let before = Double(sessionMinutesBefore)
        let steps = Double(k + 1)
        let ramped = max(before * pow(1 + Self.sessionIncrease, steps), before + Self.sessionStepMinutes * steps)
        return min(target, Int((ramped / 5).rounded(.down)) * 5)
    }

    /// Durée d'une séance la semaine du lundi `mondayKey` : avant le premier palier, l'ancienne durée.
    func sessionMinutes(on mondayKey: String, target: Int) -> Int {
        guard let k = step(on: mondayKey) else { return target }
        return k < 0 ? min(target, sessionMinutesBefore) : sessionMinutes(week: k, target: target)
    }

    /// Numéro du palier la semaine du lundi `mondayKey` (négatif avant le premier palier).
    func step(on mondayKey: String) -> Int? {
        guard let first = StrictDate.date(firstStepMonday ?? monday), let day = StrictDate.date(mondayKey) else { return nil }
        let days = PlanCalendar.calendar.dateComponents([.day], from: first, to: day).day ?? 0
        return Int((Double(days) / 7).rounded(.down))
    }

    /// Semaines pour atteindre `target` (1 si tout de suite).
    func weeksToReach(_ target: Int) -> Int {
        var k = 0
        while sessionMinutes(week: k, target: target) < target && k < 52 { k += 1 }
        return k + 1
    }

    /// C. Reprise d'une discipline après une pause : moins de 2 semaines → 100 %, 2 à 4 → 85 %, plus → 70 %.
    static func resumeFactor(pauseWeeks: Int) -> Double {
        pauseWeeks < 2 ? 1 : (pauseWeeks <= 4 ? 0.85 : 0.70)
    }
}

struct PlanGenerator {
    var settings: PlanSettings
    var profile: AthleteProfile
    var memory: CoachMemory = CoachMemory()
    var start: StartingPoint = .unknown
    var boundary: WeekBoundary? = nil
    var currentWeek: CurrentWeek? = nil
    var ramp: PlanRamp? = nil

    /// Niveau inconnu : départ prudent, au plus 90 min de course la première semaine (et pas plus d'une séance
    /// par course), sortie longue de la durée d'une séance ; ensuite +10 % au plus.
    static let unknownStartMinutes = 90.0
    /// Sous ce volume par course, la semaine compte moins de courses plutôt que des courses allongées.
    static let minVolumePerRun = 25.0
    static let minRunMinutes = 20
    /// Footing d'une semaine normale (#177) : 30 min, 25 min la semaine où une course s'ajoute.
    static let usualRunMinutes = 30
    static let addedRunMinutes = 25
    static let minQualityMinutes = 30
    /// La séance de qualité s'allonge jusque-là avant les footings.
    static let wantedQualityMinutes = 45
    /// Volume d'une semaine où une course s'ajoute : au plus +30 % (comme la progression apprise, #168)…
    static let addedRunIncrease = 0.30
    /// … et au moins 4 semaines entre deux courses ajoutées.
    static let weeksBetweenAddedRuns = 4
    /// Pas de course ajoutée dans les 3 semaines avant l'affûtage : trop tard pour en profiter.
    static let weeksBeforeTaperWithoutAdding = 3
    /// Rien de dur dans les derniers jours avant l'événement ; la veille, repos.
    static let easyDaysBeforeEvent = 3

    func generate(today: Date = .now) throws -> GeneratedPlan {
        let issues = settings.validationIssues(profile: profile, today: today)
        guard issues.isEmpty else { throw PlanGeneratorError.invalidSettings(issues) }
        guard let firstDay = settings.firstDay(today: today) else { throw PlanGeneratorError.invalidSettings([.invalidStartDate]) }
        let cal = PlanCalendar.calendar
        let eventDate = settings.objective.eventDate.map { cal.startOfDay(for: $0) }
        let firstDayStart = cal.startOfDay(for: firstDay)

        // Intensité (#57) : celle choisie, atteinte progressivement si l'historique ne suffit pas encore.
        // Changée en cours de plan (#46) : le niveau de chaque semaine ; le calendrier (semaines allégées)
        // reste celui de la création, pour ne pas toucher aux semaines passées.
        let chosen = settings.intensity
        let history = settings.startLevel == .health ? start.plausibleSessionsPerWeek : nil
        let ceiling = PlanIntensity.startCeiling(sessionsPerWeek: history)
        // Âge donné en cours de plan (#210) : il compte à partir de là, le volume déjà atteint reste.
        func increase(_ level: PlanIntensity, _ monday: Date) -> Double {
            min(memory.weeklyIncreaseLimit, level.maxWeeklyIncrease, profile.maxWeeklyIncrease(week: PlanCalendar.string(monday)))
        }
        let weeks = PlanCalendar.weeks(firstDay: firstDay, eventDate: eventDate, deloadEvery: chosen.deloadEvery)
        let chosenByWeek = weeks.map { settings.intensity(forWeek: $0.monday) }
        let days = WeekComposer.usableDays(settings)
        let counts = WeekComposer.counts(settings: settings, dayCount: days.count)
        var adjustments: [String] = []
        func note(_ message: String) { if !adjustments.contains(message) { adjustments.append(message) } }
        if settings.effectiveTrainingDays.count == 7 { note("Un jour de repos complet est gardé chaque semaine.") }
        for module in settings.activeModules where (counts[module] ?? 0) == 0 {
            note("\(module.label) : pas assez de jours pour une séance par semaine.")
        }
        if let message = PlanIntensity.rampNote(chosen: chosen, history: history, weekCount: weeks.count) { note(message) }
        for zone in profile.sparedZones.sorted(by: { $0.rawValue < $1.rawValue }) {
            note("\(zone.label) à ménager : les séances qui sollicitent cette zone sont remplacées ou raccourcies. Si la gêne persiste, consulte.")
        }

        if let age = profile.ageBand, age != .under50 {
            note("\(age.label) : le volume de course monte un peu plus doucement. L'intensité reste.")
        }

        // Volume de course : départ prudent si le niveau est inconnu ou la donnée Santé invraisemblable.
        let runCount = counts[.run] ?? 0
        let sessionCap = Double(settings.sessionMinutes)
        let longCap = Double(settings.defaultLongRunMinutes)
        let capacity = runCount == 0 ? 0 : sessionCap * Double(runCount - 1) + longCap
        let known = start.plausibleRunMinutes
        let startVolume = min(capacity, known ?? min(Self.unknownStartMinutes, sessionCap * Double(runCount)))
        let volumes = PlanCalendar.runMinutes(weeks: weeks, start: startVolume,
                                              weeklyIncrease: increase(chosen, firstDayStart), capacity: capacity,
                                              increaseByWeek: zip(chosenByWeek, weeks).map { increase($0, $1.monday) })
        // Séance test : niveau choisi « séance test », ou Santé sans donnée utilisable. Reportée si impossible.
        let wantsTest = runCount > 0 && (settings.startLevel == .test || known == nil)
        // Une seule course par semaine : c'est la sortie longue, pas de séance test.
        var testPending = wantsTest && runCount >= 2
        if wantsTest && runCount < 2 { note("Une seule course par semaine : ton niveau sera estimé au fil des séances.") }

        var generated: [GeneratedWeek] = []
        var previousSunday = DayLoad.rest
        var previousSaturday = DayLoad.rest
        var sessions: [PlannedSession] = []
        var lastBuildRun: Int?
        // Volume voulu, sans l'arrondi des séances de 5 en 5 min : il avance à la hausse permise (#210).
        var wantedRun: Double?
        var lastBuildLong: Int?
        var lastRunCount = 0
        // Courses vraiment faites (#177) : le plan repart de là à partir de cette semaine.
        var anchored = false
        var carried = false
        // Le volume a dépassé celui calculé à la création (courses faites, course ajoutée) : ce calcul ne limite plus
        // rien, seules les hausses d'une semaine à l'autre comptent.
        var outgrown = false
        var lastAdded = -Self.weeksBetweenAddedRuns
        let firstTaper = weeks.firstIndex { $0.phase == .taper } ?? .max
        // Semaine qui suit une semaine allégée : elle progresse (#177), mais aucune course ne s'y ajoute.
        var afterDeload = false
        // Course reprise après une pause (#196) : la première semaine complète reste au niveau décidé, sans hausse.
        var resuming = false
        // A (#196) : semaines allégées, affûtage et entretien jamais au-dessus du dernier volume vraiment prévu.
        let taperWeeks = weeks.filter { $0.phase == .taper }.count
        var taperSeen = 0
        // Montée progressive (#196) : rang de la semaine depuis le changement, et mise en route faite ou non.
        // La montée enregistrée dans les réglages vaut aussi pour « Recalculer » (#196).
        let ramp = self.ramp ?? settings.ramp
        var rampWeek = -1
        var settledIn = false
        let classDay = settings.choice(for: .martialCross).flatMap { $0.hasClass ? $0.classDay : nil }

        for (i, week) in weeks.enumerated() {
            if let boundary, PlanCalendar.string(week.monday) == boundary.monday {
                previousSaturday = boundary.saturday
                previousSunday = boundary.sunday
            }
            let isEventWeek = eventDate != nil && i == weeks.count - 1
            // Sans historique, la montée s'arrête à « Soutenu » tant que les retours de séance ne sont pas lus (#44).
            let weekChosen = chosenByWeek[i]
            let target = PlanIntensity.target(chosen: weekChosen, history: history)
            // Semaine allégée et affûtage : au plus les règles de « Modéré » (aucune paire de jours durs).
            var intensity = PlanIntensity.effective(chosen: target, ceiling: ceiling, weekIndex: i)
            if week.isDeload || week.phase == .taper { intensity = min(intensity, .moderate) }
            let current = currentWeek.flatMap { $0.monday == PlanCalendar.string(week.monday) ? $0 : nil }
            if let ramp, PlanCalendar.string(week.monday) >= ramp.monday { rampWeek += 1 }
            // B : durée des séances atteinte par paliers (le premier à la première semaine complète) ;
            // la semaine se compose avec la durée du palier.
            var gen = self
            if let ramp, rampWeek >= 0 {
                gen.settings.sessionMinutes = ramp.sessionMinutes(on: PlanCalendar.string(week.monday),
                                                                  target: settings.sessionMinutes)
                if rampWeek == 0 {
                    // C et sortie longue : on repart de ce qui était vraiment prévu avant le changement.
                    if let long = ramp.longBefore { lastBuildLong = long }
                    if let run = ramp.runMinutesBefore, ramp.runResumes {
                        lastBuildRun = run
                        resuming = true
                    }
                }
            }
            if let carry = settings.runCarry, !carried, runCount > 0, PlanCalendar.string(week.monday) >= carry.monday {
                carried = true
                lastBuildRun = min(Int(capacity), carry.runMinutes)
                lastBuildLong = min(Int(longCap), carry.longest)
                lastRunCount = carry.runs
                wantedRun = nil
                lastAdded = carry.addedOn.flatMap(StrictDate.date)
                    .map { i - (PlanCalendar.calendar.dateComponents([.day], from: $0, to: week.monday).day ?? 0) / 7 }
                    ?? -Self.weeksBetweenAddedRuns
                outgrown = true
            }
            if let anchor = settings.runAnchor, !anchored, runCount > 0, PlanCalendar.string(week.monday) >= anchor.monday {
                anchored = true
                outgrown = true
                lastRunCount = 0   // le nombre de courses se choisit librement, d'après le volume réel
                lastBuildRun = max(lastBuildRun ?? 0, min(Int(capacity), anchor.runMinutes))
                lastBuildLong = max(lastBuildLong ?? 0, min(Int(longCap), anchor.longest))
            }
            var runVolume = outgrown ? capacity : volumes[i]
            if let lastBuildRun {
                if week.phase == .taper {
                    taperSeen += 1
                    let factor = (taperWeeks >= 2 && taperSeen == 1) ? PlanCalendar.taperFactors.beforeLast
                                                                     : PlanCalendar.taperFactors.last
                    runVolume = min(runVolume, Double(lastBuildRun) * factor)
                } else if week.phase == .maintenance {
                    runVolume = min(runVolume, Double(lastBuildRun))
                } else if week.isDeload {
                    runVolume = min(runVolume, Double(lastBuildRun) * PlanCalendar.deloadFactor)
                }
            }
            let weekDays = days.filter { iso in
                let date = PlanCalendar.day(iso, of: week.monday)
                if date < firstDayStart { return false }
                if let current, !current.openDays.contains(iso) { return false }
                // La veille de l'événement : repos.
                if let eventDate, date > PlanCalendar.lastTrainingDay(before: eventDate) { return false }
                return true
            }
            let isPartial = weekDays.count < days.count
            func weekNote(_ message: String) {
                note(isPartial ? message.prefix(1).uppercased() + message.dropFirst() : "Semaine \(week.index + 1) : \(message)")
            }

            // Sortie longue : la durée d'une séance au départ si le niveau est inconnu, puis +10 % (ou +5 min) au plus.
            var maxLong = Int(longCap)
            if let lastBuildLong {
                // Doux, ou 60 ans et plus (#210) : le plancher de +5 min une semaine sur deux, pour rester près de +5 %.
                let floorStep = ((weekChosen == .gentle || profile.ageBand(week: PlanCalendar.string(week.monday)) == .sixtyPlus) && week.index % 2 == 1) ? 0 : 5
                maxLong = min(maxLong, max(lastBuildLong + floorStep,
                                           Int(Double(lastBuildLong) * (1 + min(weekChosen.maxWeeklyIncrease, profile.maxWeeklyIncrease(week: PlanCalendar.string(week.monday)))) / 5) * 5))
            } else if known == nil {
                maxLong = min(maxLong, settings.sessionMinutes)
            }
            // Semaine allégée : la sortie longue ne dépasse pas celle de la dernière semaine de progression (#230).
            if week.isDeload, let lastBuildLong { maxLong = min(maxLong, lastBuildLong) }
            // D : une discipline ajoutée commence par une semaine de phase de base (mise en route) : ses séances
            // sont choisies (sortie longue facile, pas progressive…) et construites comme en phase de base.
            let settling = !settledIn && rampWeek >= 0 && !(ramp?.newModules.isEmpty ?? true)
            let settlingModules = settling ? (ramp?.newModules ?? []) : []
            // Hausse réelle : comparée à la dernière semaine complète de progression, ou au point de départ.
            let builds = !week.isDeload && week.phase != .taper && !isPartial
            var shape: RunShape? = nil
            let last = lastBuildRun ?? Int(startVolume.rounded())
            let allowed = increase(weekChosen, week.monday)
            // Une course vient de s'ajouter : la semaine suivante reste stable. Profil prudent (« Doux », 50 ans et plus,
            // hausse freinée) : stable jusqu'à 4 semaines après, pour garder la même hausse sur un mois.
            // Une semaine allégée entre les deux ne compte pas comme la semaine stable.
            let stableUntil = lastAdded + (allowed < CoachMemory.maxWeeklyIncrease ? Self.weeksBetweenAddedRuns : (afterDeload ? 3 : 2))
            let steady = resuming || i < stableUntil
            if builds {
                if !steady {
                    // Repart toujours du volume réel, avec au plus une marche de 5 min d'avance (reprise, plan modifié).
                    wantedRun = min(max(wantedRun ?? 0, Double(last)), Double(last) + 5) * (1 + allowed)
                }
            }
            // La semaine en cours garde ses courses (`rest`) : sa répartition n'est pas refaite de zéro.
            if current == nil && !week.isDeload && week.phase != .taper {
                let limit = gen.runLimit(last: last, noIncrease: steady || !builds, increase: allowed, wanted: wantedRun ?? 0)
                let s = gen.runShape(planned: runCount, volume: min(runVolume, Double(limit)), last: last,
                                     lastLong: lastBuildLong, lastCount: lastRunCount, maxLong: maxLong,
                                     mayAdd: builds && !afterDeload && !resuming && week.phase != .maintenance
                                         && i - lastAdded >= Self.weeksBetweenAddedRuns
                                         && i + Self.weeksBeforeTaperWithoutAdding < firstTaper,
                                     increase: allowed,
                                     hardRuns: { gen.hardRuns(count: $0, phase: week.phase, intensity: intensity) })
                if s.adds {
                    lastAdded = i
                    outgrown = true
                }
                shape = s
                runVolume = s.volume
            }
            // Plan changé pendant la semaine où une course s'ajoutait : la suivante reste stable quand même.
            if let current, builds, lastRunCount > 0, current.keptRuns + current.plannedRunsLeft.count > lastRunCount { lastAdded = i }
            var composed = gen.compose(week: week, counts: counts, runVolume: runVolume, withTest: testPending,
                                   isEventWeek: isEventWeek, maxLong: maxLong, intensity: intensity,
                                   settlingModules: settlingModules, shape: shape,
                                   minRuns: current.map { $0.keptRuns + $0.plannedRunsLeft.count } ?? 0)
            // Cours collectif dont le jour n'existe pas cette semaine (début ou fin du plan) : retiré.
            composed.removeAll { $0.fixedDay.map { !weekDays.contains($0) } ?? false }
            composed = capIntensity(composed, intensity: intensity)
            if let current { composed = gen.rest(of: composed, current: current, intensity: intensity, runVolume: runVolume) }
            composed = trim(composed, toDays: weekDays.count)
            // Semaine en cours : `rest` l'a déjà limitée à ce qui était prévu.
            if builds && current == nil {
                composed = capRunIncrease(composed, last: last, noIncrease: steady, increase: allowed,
                                          wanted: max(wantedRun ?? 0, shape?.adds == true ? runVolume : 0),
                                          adds: shape?.adds == true)
            }

            let nextMonday: DayLoad = (classDay == 1 && i + 1 < weeks.count) ? DayLoad([.martialCrossClass]) : .rest
            let monday = week.monday
            let placer = DayPlacer(usableDays: weekDays, gymDays: settings.gymDays.intersection(Set(weekDays)),
                                   allowTwoSessionsPerDay: settings.allowTwoSessionsPerDay,
                                   hardPairs: min(intensity.hardPairsPerWeek, profile.maxHardPairs(week: PlanCalendar.string(week.monday))),
                                   legsPairAllowed: intensity.legsPairAllowed,
                                   previousSunday: previousSunday, previousSaturday: previousSaturday,
                                   nextMonday: nextMonday, fixedLoads: current?.keptLoads ?? [:],
                                   allowed: { kind, iso in
                                       guard let eventDate else { return true }
                                       let date = PlanCalendar.day(iso, of: monday)
                                       let left = cal.dateComponents([.day], from: date, to: eventDate).day ?? 99
                                       return left > Self.easyDaysBeforeEvent || (!kind.countsAsHard && !kind.isKeySession)
                                   },
                                   needsGym: needsGym, prefersGym: prefersGym)
            var placement = placer.place(composed)
            var attempts = 0
            while placement == nil && attempts < 12 && !composed.isEmpty {
                let (next, message) = degrade(composed)
                if next == composed { break }
                composed = next
                if let message { weekNote(message) }
                placement = placer.place(composed)
                attempts += 1
            }
            if placement == nil {
                // Dernier recours : sans la séance fixe impossible, plutôt qu'une semaine vide.
                placement = placer.place(composed.filter { $0.fixedDay == nil })
                if placement != nil { weekNote("cours collectif impossible à caser avec les règles de récupération.") }
            }
            let placed = placement ?? [:]
            if placed.isEmpty && !weekDays.isEmpty { weekNote("aucune séance possible avec ces jours.") }

            var weekSessions: [GeneratedSession] = []
            let builder = SessionBuilder(settings: gen.settings, profile: profile, week: week, renfoRecords: gen.memory.renfoRecords)
            let starter = SessionBuilder(settings: gen.settings, profile: profile, week: week.asBase, renfoRecords: gen.memory.renfoRecords)
            var n = 0
            // Renfo (#219) : longueur selon le rang dans la semaine, la semaine allégée et une autre séance dure le
            // même jour.
            let renfoCount = placed.values.flatMap { $0 }.filter { $0.kind.module == .strength }.count
            let lighter = week.isDeload || week.phase == .taper
            var renfoIndex = 0
            for iso in placed.keys.sorted() {
                for var s in placed[iso] ?? [] {
                    n += 1
                    if s.kind.module == .strength {
                        let hardSameDay = (placed[iso] ?? []).contains { $0 != s && $0.kind.module != .strength && $0.kind.countsAsHard }
                        s.renfoLength = RenfoLength.planned(index: renfoIndex, count: renfoCount, lighterWeek: lighter,
                                                            hardSameDay: hardSameDay)
                        // Affûtage : renfo court ; la semaine de l'épreuve, version calme, sans WOD à fond.
                        if week.tapers { s.renfoLength = isEventWeek ? .calm : .short }
                        s.renfoIndex = renfoIndex
                        s.renfoLighterWeek = lighter
                        s.renfoHardSameDay = hardSameDay
                        renfoIndex += 1
                    }
                    let date = PlanCalendar.day(iso, of: week.monday)
                    let b = settlingModules.contains(s.kind.module) ? starter : builder
                    var planned = b.build(s, id: String(format: "w%02d-%d", week.index + 1, n),
                                                date: PlanCalendar.string(date))
                    if s.isTest {
                        planned = testSession(planned, minutes: s.minutes)
                        testPending = false
                    }
                    sessions.append(planned)
                    weekSessions.append(GeneratedSession(date: date, isoDay: iso, kind: s.kind, minutes: s.minutes,
                                                         isTest: s.isTest))
                }
            }
            if testPending && runCount > 0 && i == 0 { note("Séance test reportée à la semaine suivante.") }

            let weekRun = weekSessions.filter { $0.kind.module == .run }.reduce(0) { $0 + $1.minutes }
                + (current?.keptRunMinutes ?? 0)
            generated.append(GeneratedWeek(week: week, runMinutes: weekRun, sessions: weekSessions, isPartial: isPartial))
            // La semaine d'un changement fait en milieu de semaine compte comme entamée, même refaite en entier
            // par « Recalculer » : la semaine suivante garde sa reprise douce et sa mise en route (#196).
            let rampPartial = isPartial || (rampWeek == 0 && ramp?.firstStepMonday != nil)
                // Course reprise sans course possible cette semaine : la reprise commence la semaine suivante.
                || (rampWeek == 0 && ramp?.runResumes == true && weekRun == 0)
            if week.phase != .taper && week.phase != .maintenance {
                if week.isDeload {
                    afterDeload = true
                } else {
                    if !rampPartial {
                        // Zone à ménager : séances 20 % plus courtes, mais la semaine suivante ne part pas de la durée
                        // raccourcie. Avant, la sortie longue baissait de semaine en semaine (#177).
                        func spared(_ long: Bool) -> Int {
                            composed.filter { $0.kind.module == .run && (!long || $0.kind.coachRole == .longRun) }
                                .reduce(0) { $0 + $1.sparedMinutes }
                        }
                        lastBuildRun = weekRun + spared(false)
                        lastRunCount = weekSessions.filter { $0.kind.module == .run }.count
                        lastBuildLong = weekSessions.filter { $0.kind == .longRunEasy || $0.kind == .longRunProgressive }
                            .map(\.minutes).max().map { $0 + spared(true) } ?? lastBuildLong
                    }
                    afterDeload = false
                    resuming = false
                }
            }
            // Semaine changée en cours de route : la suivante progresse depuis ce qui était vraiment prévu.
            if let current, !week.isDeload, week.phase != .taper, week.phase != .maintenance, !(ramp?.runResumes ?? false) {
                lastBuildRun = min(lastBuildRun ?? current.plannedRunMinutes, max(weekRun, current.plannedRunMinutes))
            }
            // Changement fait pendant une semaine allégée (#196) : la suivante repart du dernier volume vraiment
            // prévu avant le changement, pas du volume théorique des nouveaux réglages.
            if let ramp, rampWeek == 0, !ramp.runResumes, let run = ramp.runMinutesBefore {
                lastBuildRun = min(lastBuildRun ?? run, run)
            }
            // Reprise commencée en milieu de semaine : la semaine complète suivante est encore sans hausse.
            if let ramp, rampWeek == 0, ramp.runResumes, rampPartial { resuming = true }
            // Plan changé pendant une semaine allégée : la suivante reprend le volume d'avant, sans hausse (une course
            // venait peut-être de s'ajouter dans l'ancien plan).
            if rampWeek == 0, week.isDeload { resuming = true }
            if rampWeek >= 0 && !rampPartial { settledIn = true }
            previousSunday = DayLoad((placed[7] ?? []).map(\.kind)).merged(current?.keptLoads[7])
            previousSaturday = DayLoad((placed[6] ?? []).map(\.kind)).merged(current?.keptLoads[6])
        }

        var phases: [(phase: TrainingPhase, weeks: Int)] = []
        for w in weeks {
            if let last = phases.last, last.phase == w.phase { phases[phases.count - 1].weeks += 1 }
            else { phases.append((w.phase, 1)) }
        }

        var goals: [PlanGoal]? = nil
        if case .event(let name, let date) = settings.objective {
            goals = [PlanGoal(id: "objectif", title: name, date: date, baseline: nil, current: nil, target: nil, progress: nil)]
        }
        let plan = TrainingPlan(schemaVersion: 1, planId: settings.id, version: 1, title: settings.name,
                                notes: settings.description, goals: goals, sessions: sessions)
        return GeneratedPlan(plan: plan, weeks: generated,
                             report: GenerationReport(phases: phases, adjustments: adjustments,
                                                      warnings: settings.warnings(today: today)))
    }

    // MARK: Composition

    func compose(week: PlanWeek, counts: [CoachModuleID: Int], runVolume: Double, withTest: Bool,
                 isEventWeek: Bool, maxLong: Int? = nil, intensity: PlanIntensity = .moderate,
                 settlingModules: Set<CoachModuleID> = [], shape: RunShape? = nil, minRuns: Int = 0) -> [ComposedSession] {
        var slots: [ComposedSession] = []
        // Semaine de mise en route d'une discipline ajoutée (#196, D) : ses séances sont choisies en phase de base.
        func phaseWeek(for module: CoachModuleID) -> PlanWeek { settlingModules.contains(module) ? week.asBase : week }
        let zones = profile.sparedZones
        if let run = settings.choice(for: .run), let planned = counts[.run], planned > 0 {
            // Petit volume : moins de courses plutôt que des courses gonflées par les durées minimales.
            let n = shape?.count ?? max(1, min(planned, max(minRuns, Int(runVolume / Self.minVolumePerRun))))
            var kinds = WeekComposer.runKinds(count: n, week: phaseWeek(for: .run), choice: run, profile: profile,
                                              intensity: intensity, goal: settings.eventGoal)
            // Pas assez de temps pour toutes les séances dures : les dernières deviennent des footings (#177).
            if let most = shape?.maxHard {
                while kinds.filter({ $0.countsAsHard && !$0.isLongRun }).count > most, let i = kinds.lastIndex(where: { $0.countsAsHard && !$0.isLongRun }) {
                    kinds[i] = .easyRun
                }
            }
            // Semaine de l'événement : pas de sortie longue.
            if isEventWeek { kinds = kinds.map { ($0 == .longRunEasy || $0 == .longRunProgressive) ? .easyRun : $0 } }
            let spared = kinds.map { WeekComposer.spared($0, zones: zones) }
            let minutes = runMinutes(kinds: spared.map(\.kind), volume: runVolume, maxLong: maxLong,
                                     keepLong: shape?.keepLong, easyMinutes: shape?.easyMinutes ?? Self.minRunMinutes)
            var testDone = !withTest
            for (index, item) in spared.enumerated() {
                let kind = item.kind
                let m = minutes[index]
                var isTest = false
                if !testDone && kind != .longRunEasy && kind != .longRunProgressive {
                    isTest = true
                    testDone = true
                }
                var duration = item.reduced ? max(Self.minRunMinutes, Int(Double(m) * 0.8 / 5) * 5) : m
                if isTest { duration = max(duration, Self.minQualityMinutes) }
                // Une qualité raccourcie sous sa durée minimale devient un footing (effort réel trop court).
                let finalKind = (item.reduced && kind.countsAsHard && duration < Self.minQualityMinutes && !isTest) ? .easyRun : kind
                // La séance test est intense : elle compte comme une séance clé pour les règles.
                slots.append(ComposedSession(kind: isTest ? .tempo : finalKind, minutes: duration, isTest: isTest,
                                             sparedMinutes: item.reduced ? max(0, m - duration) : 0))
            }
        }
        if let n = counts[.strength], n > 0 {
            for kind in WeekComposer.strengthKinds(count: n, week: phaseWeek(for: .strength), settings: settings, profile: profile) {
                slots.append(ComposedSession(kind: WeekComposer.sparing(kind, zones: zones), minutes: settings.sessionMinutes))
            }
        }
        if let mc = settings.choice(for: .martialCross), let n = counts[.martialCross], n > 0 {
            if mc.hasClass {
                slots.append(ComposedSession(kind: .martialCrossClass, minutes: SessionBuilder.groupClassMinutes,
                                             fixedDay: mc.classDay, time: mc.classTime))
            }
            if mc.hasSolo {
                var solo = n - (mc.hasClass ? 1 : 0)
                // Semaine allégée ou affûtage : une séance seul au plus, aucune si le cours a lieu.
                // (Vrai pour une discipline ajoutée aussi : la mise en route n'ajoute rien en affûtage.)
                if week.isDeload || week.phase == .taper { solo = min(solo, mc.hasClass ? 0 : 1) }
                // Zone à ménager sollicitée par le martial cross : le cours suffit, pas de séance seule en plus.
                if mc.hasClass && !zones.isDisjoint(with: SessionKind.martialCrossSolo.stressedZones) { solo = 0 }
                // Affûtage : circuit réduit de 40 %, comme le volume de course ; l'intensité reste (Bosquet 2007).
                let minutes = week.tapers ? Self.taperMinutes(settings.sessionMinutes) : settings.sessionMinutes
                for _ in 0..<max(0, solo) {
                    slots.append(ComposedSession(kind: .martialCrossSolo, minutes: minutes))
                }
            }
        }
        return slots
    }

    /// Durée d'un circuit seul en affûtage : 60 % de la durée réglée, par 5 min, 20 min au moins (jamais plus long).
    static func taperMinutes(_ minutes: Int) -> Int {
        min(minutes, max(20, Int((Double(minutes) * 0.6 / 5).rounded()) * 5))
    }

    /// Part d'intensité (#43, #57) : « Modéré » = au plus 2 séances dures (modérées comprises) ou 40 % des séances ;
    /// les autres niveaux : voir `PlanIntensity.hardCap`.
    static func intensityCap(sessions: Int, intensity: PlanIntensity = .moderate) -> Int {
        intensity.hardCap(sessions: sessions)
    }

    /// On retire d'abord la séance seule de martial cross ajoutée au cours (un bonus), puis on rend facile
    /// la sortie longue dynamique, puis les séances de qualité de course en trop (en gardant au moins une ; en
    /// montagne, le trail passe avant la 2e qualité, #177).
    /// Les séances de renfo et le cours de martial cross ne deviennent pas faciles.
    /// En « Doux », toutes les qualités peuvent devenir faciles si d'autres séances dures remplissent la semaine.
    func capIntensity(_ slots: [ComposedSession], intensity: PlanIntensity = .moderate) -> [ComposedSession] {
        var s = slots
        func hardCount() -> Int { s.filter { $0.kind.countsAsHard }.count }
        if s.contains(where: { $0.kind == .martialCrossClass }) {
            while hardCount() > Self.intensityCap(sessions: s.count, intensity: intensity),
                  let i = s.lastIndex(where: { $0.kind == .martialCrossSolo }) {
                s.remove(at: i)
            }
        }
        var cap = Self.intensityCap(sessions: s.count, intensity: intensity)
        // Soutenu / Intense : toujours au moins une séance facile dans la semaine.
        if intensity > .moderate { cap = min(cap, max(1, s.count - 1)) }
        // Doux : une qualité de course reste si la course est la discipline principale.
        let keep = intensity == .gentle && settings.principal != .run ? 0 : 1
        if hardCount() > cap, let i = s.firstIndex(where: { $0.kind == .longRunProgressive }) {
            s[i].kind = .longRunEasy
        }
        // Objectif en montagne (#177, décisions du 24/12/2026), en « Modéré » ou plus : le trail de la semaine passe
        // avant la 2e qualité, c'est elle qui devient un footing. Au plus 3 séances dures : 1 qualité, le trail et le
        // renfo jambes ; les autres renfos (socle coureur d'abord) sautent ces semaines-là. En « Doux » : règle générale.
        let trailFirst = mountainTrailFirst(intensity) && s.contains { $0.kind == .trailRun }
        let keepTrail = trailFirst ? 1 : 0
        while hardCount() > cap {
            var qualities = s.indices.filter { s[$0].kind.module == .run && s[$0].kind.countsAsHard && !s[$0].isTest }
            if trailFirst, let t = qualities.firstIndex(where: { s[$0].kind == .trailRun }), t > 1 {
                qualities.insert(qualities.remove(at: t), at: 1)
            }
            let tests = s.filter(\.isTest).count
            guard qualities.count + tests > keep + keepTrail, let i = qualities.last else { break }
            s[i].kind = .easyRun
        }
        if trailFirst {
            let limit = Self.mountainHardCap(cap)
            while hardCount() > limit, let i = Self.mountainSpare(s) { s.remove(at: i) }
        }
        return s
    }

    /// Montagne (#177) : le trail passe en premier en « Modéré » ou plus (en « Doux », règle générale).
    func mountainTrailFirst(_ intensity: PlanIntensity) -> Bool {
        settings.eventGoal?.weeklyTrail == true && intensity >= .moderate
    }

    /// Montagne (#177) : 3 séances dures (1 qualité, le trail, le renfo jambes) ; la règle ne baisse jamais le plafond
    /// de l'intensité (« Intense » garde 4).
    static func mountainHardCap(_ cap: Int) -> Int { max(3, cap) }

    /// Montagne (#177) : séance dure à retirer d'abord (renfo autre que jambes, socle coureur en premier, puis martial
    /// cross seul) ; jamais le trail ni le renfo jambes.
    static func mountainSpare(_ s: [ComposedSession]) -> Int? {
        s.lastIndex { $0.kind == .runnerCore && $0.fixedDay == nil }
            ?? s.lastIndex { $0.kind.module == .strength && $0.kind != .strengthLower && $0.fixedDay == nil }
            ?? s.lastIndex { $0.kind == .martialCrossSolo && $0.fixedDay == nil }
    }

    /// Hausse de volume réelle (#47) : au plus +10 % par rapport à la dernière semaine de progression complète,
    /// et aucune hausse la première semaine d'une reprise ni juste après une course ajoutée. On raccourcit d'abord les footings, puis le reste.
    func capRunIncrease(_ slots: [ComposedSession], last: Int, noIncrease: Bool,
                        increase allowed: Double? = nil, wanted: Double = 0, adds: Bool = false) -> [ComposedSession] {
        let limit = adds ? Int(wanted) : runLimit(last: last, noIncrease: noIncrease, increase: allowed, wanted: wanted)
        var s = slots
        func total() -> Int { s.filter { $0.kind.module == .run }.reduce(0) { $0 + $1.minutes } }
        func rank(_ k: SessionKind) -> Int { k.countsAsHard ? 1 : (k.isKeySession ? 2 : 0) }
        let order = s.indices.filter { s[$0].kind.module == .run }
            .sorted { (rank(s[$0].kind), $0) < (rank(s[$1].kind), $1) }
        var progressed = true
        while total() > limit && progressed {
            progressed = false
            for i in order where total() > limit {
                let minimum = s[i].kind.countsAsHard ? Self.minQualityMinutes : Self.minRunMinutes
                if s[i].minutes - 5 >= minimum {
                    s[i].minutes -= 5
                    progressed = true
                }
            }
        }
        return s
    }

    /// Minutes de course permises cette semaine, d'après la dernière semaine de progression.
    func runLimit(last: Int, noIncrease: Bool, increase allowed: Double?, wanted: Double) -> Int {
        let increase = noIncrease ? 0 : min(CoachMemory.maxWeeklyIncrease, allowed ?? memory.weeklyIncreaseLimit)
        var limit = Int((Double(last) * (1 + increase)).rounded(.down))
        // Les séances vont de 5 en 5 min : un petit volume ne monterait jamais (+5 % de 90 min = 94). Une marche de 5 min
        // quand le volume voulu (`wanted`, à la hausse permise) l'a rejointe : la moyenne reste la même (#210).
        if !noIncrease { limit = max(limit, min(last + 5, Int(wanted.rounded(.down)))) }
        return limit
    }

    /// Courses d'une semaine normale (#177) : combien, et la sortie longue à garder.
    struct RunShape: Equatable {
        var count: Int
        var easyMinutes: Int
        /// Durée sous laquelle la sortie longue ne descend pas (nil : première semaine).
        var keepLong: Int?
        var volume: Double
        /// Courses dures au plus : les autres deviennent des footings.
        var maxHard: Int = .max
        /// Une course s'ajoute cette semaine.
        var adds = false
    }

    /// Courses dures à prévoir au plus avec `n` courses : elles durent 30 min au moins, comme le trail.
    func hardRuns(count n: Int, phase: TrainingPhase, intensity: PlanIntensity) -> Int {
        intensity.qualityRuns(count: n, phase: phase) + (settings.choice(for: .run)?.variants.contains(.trail) == true ? 1 : 0)
    }

    /// Une course de plus seulement si la sortie longue garde sa durée. Avant, le coach ajoutait des courses courtes en
    /// raccourcissant la sortie longue. Parti d'une seule course, puis dès que la sortie longue atteint 40 min (45 à
    /// partir de 3 courses), un footing de 25 min s'ajoute : +25 min, ou +30 % au plus.
    func runShape(planned: Int, volume: Double, last: Int, lastLong: Int?, lastCount: Int, maxLong: Int,
                  mayAdd: Bool, increase: Double = CoachMemory.maxWeeklyIncrease,
                  hardRuns: (Int) -> Int = { _ in 1 }) -> RunShape {
        let cap = settings.sessionMinutes
        let usual = min(Self.usualRunMinutes, cap), quality = min(Self.minQualityMinutes, cap)
        let added = min(Self.addedRunMinutes, cap)
        let keep = min(maxLong, max(usual, lastLong ?? usual))
        func need(_ n: Int, easy: Int, hard: Int) -> Int { quality * hard + easy * (n - 1 - hard) + keep }
        /// `n` courses dans `minutes`, avec le plus de courses dures possible (nil : n'entrent pas).
        func fit(_ n: Int, easy: Int, in minutes: Double) -> RunShape? {
            let wanted = max(1, min(n - 1, hardRuns(n)))
            // Deux courses peuvent être deux footings (petit départ) ; à partir de trois, une séance dure au moins.
            guard let hard = stride(from: wanted, through: n == 2 ? 0 : 1, by: -1)
                .first(where: { Double(need(n, easy: easy, hard: $0)) <= minutes }) else { return nil }
            return RunShape(count: n, easyMinutes: easy, keepLong: lastLong == nil ? nil : keep, volume: volume, maxHard: hard)
        }
        var found = RunShape(count: 1, easyMinutes: usual, keepLong: nil, volume: volume)
        guard planned > 1 else { return found }
        // Une course de plus à la fois ; de une à deux, toujours par l'ajout d'un footing (plus bas).
        let most = lastCount == 0 ? planned : (lastCount == 1 ? 1 : min(planned, lastCount + 1))
        for n in stride(from: most, through: 2, by: -1) {
            if let s = fit(n, easy: usual, in: volume) ?? (n <= max(2, lastCount) ? fit(n, easy: added, in: volume) : nil) {
                found = s
                break
            }
        }
        // Tout petit départ : deux footings de 25 min plutôt qu'une seule course.
        if found.count == 1, lastCount == 0, lastLong == nil, volume >= Double(2 * added) {
            found = RunShape(count: 2, easyMinutes: added, keepLong: nil, volume: volume, maxHard: 0)
        }
        let n = found.count
        guard mayAdd, n < planned, let lastLong, lastCount == n else { return found }
        let ready = n == 1 || lastLong >= (n == 2 ? 40 : Self.wantedQualityMinutes) || volume > Double(cap * (n - 1) + maxLong)
        // Profil prudent : pas plus que sa hausse habituelle sur les 4 semaines stables qui suivent.
        let usualIncrease = max(Double(last) * (1 + Self.addedRunIncrease), Double(last + added))
        let allowed = n == 1 || increase >= CoachMemory.maxWeeklyIncrease ? usualIncrease
            : min(usualIncrease, Double(last) * pow(1 + increase, Double(Self.weeksBetweenAddedRuns)))
        let least = Double(need(n + 1, easy: added, hard: n == 1 ? 0 : 1))
        guard ready, least <= allowed, var more = fit(n + 1, easy: added, in: max(volume, least)) else { return found }
        more.volume = max(volume, least)
        more.adds = true
        return more
    }

    /// Part du volume de la semaine donnée à la sortie longue (#230) : 60 % avec 2 courses, 45 % avec 3, 1/3 à partir
    /// de 4. À parts égales (1/2 ou 1/3), elle durait autant que les autres courses.
    static func longShare(runs n: Int) -> Double { n >= 4 ? 1.0 / 3 : (n == 3 ? 0.45 : (n == 2 ? 0.6 : 1)) }

    /// Durées des séances de course, par 5 min : la sortie longue prend sa part du volume (au moins `keepLong`, #177),
    /// sans prendre le minimum des autres. Le reste va à la séance de qualité jusqu'à 45 min, puis aux footings, puis à
    /// la sortie longue. Aucune course ne dépasse la sortie longue de la semaine.
    func runMinutes(kinds: [SessionKind], volume: Double, maxLong: Int? = nil, keepLong: Int? = nil,
                    easyMinutes: Int = PlanGenerator.minRunMinutes) -> [Int] {
        let n = kinds.count
        guard n > 0 else { return [] }
        func round5(_ x: Double) -> Int { Int((x / 5).rounded(.down)) * 5 }
        let sessionCap = settings.sessionMinutes
        let longCap = min(settings.defaultLongRunMinutes, maxLong ?? .max)
        func isLong(_ k: SessionKind) -> Bool { k == .longRunEasy || k == .longRunProgressive }
        var minutes = kinds.map { min(sessionCap, $0.countsAsHard ? Self.minQualityMinutes : easyMinutes) }
        let l = kinds.firstIndex(where: isLong)
        if let l {
            let others = minutes.indices.filter { $0 != l }.reduce(0) { $0 + minutes[$1] }
            let wanted = max(volume * Self.longShare(runs: n), Double(keepLong ?? 0))
            minutes[l] = min(longCap, max(min(easyMinutes, longCap), round5(min(wanted, volume - Double(others)))))
            minutes[l] = max(minutes[l], min(longCap, minutes.max() ?? 0))
        }
        let qualities = kinds.indices.filter { $0 != l && kinds[$0].countsAsHard }
        func ceiling(_ i: Int) -> Int { min(sessionCap, l.map { minutes[$0] } ?? sessionCap) }
        while minutes.reduce(0, +) + 5 <= Int(volume) {
            // La séance de qualité d'abord ; ensuite la course la plus courte, puis la sortie longue.
            let next = qualities.first { minutes[$0] + 5 <= min(Self.wantedQualityMinutes, ceiling($0)) }
                ?? kinds.indices.filter { $0 != l && minutes[$0] + 5 <= ceiling($0) }.min { minutes[$0] < minutes[$1] }
                ?? l.flatMap { minutes[$0] + 5 <= longCap ? $0 : nil }
            guard let next else { break }
            minutes[next] += 5
        }
        return minutes
    }

    /// Reste de la semaine en cours (#122, #123) : sans ce qui est déjà fait ou passé (même rôle), sous le plafond
    /// de séances dures de l'intensité et sans dépasser le volume de course prévu pour la semaine.
    func rest(of slots: [ComposedSession], current: CurrentWeek, intensity: PlanIntensity,
              runVolume: Double) -> [ComposedSession] {
        var s = slots
        for done in current.consumed {
            if let i = s.firstIndex(where: { $0.fixedDay == nil && $0.kind.label == done.title })
                ?? s.firstIndex(where: { $0.fixedDay == nil && $0.kind.coachRole == done.role }) {
                s.remove(at: i)
            }
        }
        // Plafond de la semaine entière : on retire d'abord les séances dures qui ne sont pas clés.
        // Montagne (#177) : même plafond que `capIntensity` ; socle coureur et martial cross seul partent d'abord, le
        // trail et le renfo jambes en tout dernier (jamais de dépassement du plafond).
        var cap = intensity.hardCap(sessions: s.count + current.consumed.count)
        let trailFirst = mountainTrailFirst(intensity) && (s.contains { $0.kind == .trailRun }
            || current.consumed.contains { $0.title == SessionKind.trailRun.label })
        if trailFirst { cap = Self.mountainHardCap(cap) }
        let protected: Set<SessionKind> = trailFirst ? [.trailRun, .strengthLower] : []
        while s.filter({ $0.kind.countsAsHard }).count + current.keptHard > cap,
              let i = (trailFirst ? Self.mountainSpare(s) : nil)
                ?? s.lastIndex(where: { $0.kind.countsAsHard && $0.fixedDay == nil && !$0.kind.isKeySession
                                        && !protected.contains($0.kind) })
                ?? s.lastIndex(where: { $0.kind.countsAsHard && $0.fixedDay == nil && !protected.contains($0.kind) })
                // Dernier recours (semaine déjà chargée) : le renfo jambes, puis le trail, plutôt que dépasser le plafond.
                ?? s.lastIndex(where: { $0.kind == .strengthLower && $0.fixedDay == nil })
                ?? s.lastIndex(where: { $0.kind == .trailRun && $0.fixedDay == nil }) {
            s.remove(at: i)
        }
        // Volume : ce qui reste de la semaine prévue ; footings raccourcis, puis retirés.
        let left = max(0, min(Int(runVolume.rounded()), current.plannedRunMinutes) - current.keptRunMinutes)
        func run() -> Int { s.filter { $0.kind.module == .run }.reduce(0) { $0 + $1.minutes } }
        // Les courses qui restaient gardent leur durée prévue (#177) : préciser son objectif change le contenu, pas la
        // longueur. Avant, la sortie longue raccourcissait et une course pouvait disparaître.
        // Plus de courses qu'il n'en restait, sans la place pour des durées utiles : les footings en trop partent d'abord.
        let plannedLong = current.plannedRunsLeft.filter { $0.role == .longRun }.map(\.minutes).max() ?? Self.minRunMinutes
        func least() -> Int {
            s.filter { $0.kind.module == .run }.reduce(0) {
                $0 + ($1.kind.isLongRun ? plannedLong : ($1.kind.countsAsHard ? Self.minQualityMinutes : Self.addedRunMinutes))
            }
        }
        while s.filter({ $0.kind.module == .run }).count > current.plannedRunsLeft.count, least() > left,
              let i = s.lastIndex(where: { $0.kind.module == .run && $0.kind.coachRole == .easyRun })
                ?? s.lastIndex(where: { $0.kind.module == .run && !$0.kind.isLongRun }) {
            s.remove(at: i)
        }
        let slots = s.indices.filter { s[$0].kind.module == .run }
        if slots.count <= current.plannedRunsLeft.count {
            var pool = current.plannedRunsLeft
            let newZones = profile.sparedZones.subtracting(current.sparedZonesBefore)
            var waiting: [Int] = []
            func give(_ i: Int, _ p: Int) {
                let k = s[i].kind
                let cap = k.isLongRun ? max(settings.sessionMinutes, settings.defaultLongRunMinutes) : settings.sessionMinutes
                var m = pool.remove(at: p).minutes
                // Zone à ménager ajoutée cette semaine : la baisse de 20 % compte dès maintenant.
                if !newZones.isEmpty && (s[i].sparedMinutes > 0 || !k.stressedZones.isDisjoint(with: newZones)) {
                    s[i].minutes = min(cap, max(Self.minRunMinutes, Int(Double(m) * 0.8 / 5) * 5))
                    return
                }
                m = max(k.countsAsHard ? Self.minQualityMinutes : Self.minRunMinutes, m)
                s[i].minutes = min(cap, m)
            }
            for i in slots {
                if let p = pool.firstIndex(where: { $0.role == s[i].kind.coachRole }) { give(i, p) } else { waiting.append(i) }
            }
            // Autre type de séance qu'avant : la sortie longue prend la plus longue des durées qui restent, les autres la plus courte.
            for i in waiting.sorted(by: { s[$0].kind.isLongRun && !s[$1].kind.isLongRun }) {
                let order = pool.indices.sorted { pool[$0].minutes < pool[$1].minutes }
                if let p = s[i].kind.isLongRun ? order.last : order.first { give(i, p) }
            }
            // Une séance dure fait 30 min au moins : 10 min de plus que prévu, au plus.
            if run() <= max(0, current.plannedRunMinutes - current.keptRunMinutes) + 10 { return s }
        }
        // Footings d'abord, puis la sortie longue, puis la qualité ; sous la durée minimale, la séance est retirée.
        for role in [SessionRole.easyRun, .longRun, .quality] {
            let minimum = role == .quality ? Self.minQualityMinutes : Self.minRunMinutes
            while run() > left, let i = s.indices.filter({ s[$0].kind.module == .run && s[$0].kind.coachRole == role })
                    .max(by: { s[$0].minutes < s[$1].minutes }) {
                let excess = run() - left
                if s[i].minutes - excess >= minimum {
                    s[i].minutes -= excess
                } else {
                    s.remove(at: i)
                }
            }
        }
        return s
    }

    /// Garde les séances les plus importantes quand la semaine a moins de jours (début ou fin du plan).
    func trim(_ slots: [ComposedSession], toDays count: Int) -> [ComposedSession] {
        // Deux séances le même jour : seul un renfo peut suivre une course dure.
        let stackable = settings.allowTwoSessionsPerDay
            ? min(slots.filter { $0.kind.module == .strength }.count,
                  slots.filter { $0.kind.module == .run && $0.kind.countsAsHard }.count)
            : 0
        let capacity = count + stackable
        guard slots.count > capacity else { return slots }
        func priority(_ s: ComposedSession) -> Int {
            if s.fixedDay != nil { return 0 }
            if s.isTest { return 1 }
            if s.kind.module == settings.principal { return s.kind.isKeySession ? 1 : 3 }
            return s.kind.isKeySession ? 2 : 4
        }
        let kept = slots.enumerated().sorted { (priority($0.element), $0.offset) < (priority($1.element), $1.offset) }
            .prefix(max(0, capacity)).map(\.offset)
        return slots.enumerated().filter { kept.contains($0.offset) }.map(\.element)
    }

    /// Quand aucun placement ne respecte les règles : on allège, du moins important au plus important.
    /// La séance test n'est jamais transformée : elle est retirée (et reportée) avant de toucher au reste.
    func degrade(_ slots: [ComposedSession]) -> ([ComposedSession], String?) {
        var s = slots
        let qualityKinds: Set<SessionKind> = [.tempo, .shortIntervals, .longIntervals, .hillsOrStairs, .stairsEndurance]
        let qualities = s.indices.filter { qualityKinds.contains(s[$0].kind) && !s[$0].isTest }
        // 1. Deuxième séance de qualité → footing.
        if qualities.count >= 2, let i = qualities.last {
            s[i].kind = .easyRun
            return (s, "une séance de qualité devient un footing, pour bien récupérer.")
        }
        // 2. Un complément en moins (renfo, puis martial cross), jamais la discipline principale ni un cours.
        // Parcours qui monte (#177) : le renfo jambes reste, un autre renfo part d'abord.
        let legsFirst = settings.eventGoal?.strengthLegsFirst == true
        for module in [CoachModuleID.strength, .martialCross] where module != settings.principal {
            let candidates = s.indices.filter { s[$0].kind.module == module && s[$0].fixedDay == nil }
            let pick = legsFirst ? (candidates.last { s[$0].kind != .strengthLower } ?? candidates.last) : candidates.last
            if let i = pick {
                s.remove(at: i)
                return (s, "\(module.label) : une séance en moins, pour éviter deux jours durs d'affilée.")
            }
        }
        // 3. La séance test : reportée à la semaine suivante.
        if let i = s.firstIndex(where: \.isTest) {
            s.remove(at: i)
            return (s, nil)
        }
        // 4. La dernière séance de qualité → footing.
        if let i = qualities.last {
            s[i].kind = .easyRun
            return (s, "une séance de qualité devient un footing, pour bien récupérer.")
        }
        // 5. Une séance en moins (jamais un cours collectif).
        if let i = s.lastIndex(where: { $0.fixedDay == nil }) {
            s.remove(at: i)
            return (s, "une séance en moins, pour respecter la récupération.")
        }
        return (s, nil)
    }

    // MARK: Salle

    func needsGym(_ kind: SessionKind) -> Bool {
        switch kind {
        case .martialCrossSolo:
            return !kind.requiredEquipment.isSubset(of: profile.homeEquipment)
        case .strengthLower, .strengthUpper, .strengthFull, .runnerCore:
            return settings.choice(for: .strength)?.variants == [.gym]
        default:
            return false
        }
    }

    func prefersGym(_ kind: SessionKind) -> Bool {
        kind.module == .strength && settings.choice(for: .strength)?.variants.contains(.gym) == true
    }

    // MARK: Séance test

    /// Niveau inconnu : la première séance de qualité devient un test (#43), dans la durée de la séance.
    func testSession(_ s: PlannedSession, minutes: Int) -> PlannedSession {
        var t = s
        let (warm, cool): (Double, Double) = minutes < 40 ? (10, 5) : (15, 10)
        t.title = RunTest.levelTitle
        t.test = RunTest.levelKind
        t.notes = "Après l'échauffement, cours 6 minutes le plus vite possible en tenant jusqu'au bout. Le coach en déduit ton niveau."
        t.run = RunWorkout(location: nil,
                           // Échauffement sans alerte de zone FC, comme toutes les séances de qualité (#178).
                           warmup: RunStep(purpose: nil, goal: StepGoal(type: "time", value: warm, unit: "min"), alert: nil),
                           blocks: [RunBlock(iterations: 1, steps: [
                               RunStep(purpose: "work", goal: StepGoal(type: "time", value: 6, unit: "min"), alert: nil)])],
                           cooldown: RunStep(purpose: nil, goal: StepGoal(type: "time", value: cool, unit: "min"), alert: nil))
        return t
    }
}
