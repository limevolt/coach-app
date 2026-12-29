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
    /// Plus longue course des 30 derniers jours, en minutes : la première sortie longue ne la dépasse pas de plus de
    /// 10 % (28/12/2026, #168). Nil : pas lue (plans d'avant), le coach raccourcit alors la semaine même.
    var longestRunMinutes: Double? = nil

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

    /// Plafond de la première sortie longue, par 5 min.
    func firstLongRunCap(_ margins: SafetyMargins = .normal) -> Int? {
        guard let v = longestRunMinutes, v > 0, v <= Self.maxPlausibleRunMinutes else { return nil }
        return max(PlanGenerator.minRunMinutes, Int(v * (1 + margins.longestRunSpike) / 5) * 5)
    }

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
    /// Renfo en version calme : ne compte pas comme dur (#168, A).
    var isCalm = false

    var countsAsHard: Bool { kind.countsAsHard && !isCalm }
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
}

extension DayLoad {
    /// Deux charges le même jour.
    func merged(_ other: DayLoad?) -> DayLoad {
        guard let other else { return self }
        return DayLoad(hard: hard || other.hard, legs: legs || other.legs, key: key || other.key)
    }
}

extension SessionKind {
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
    /// Durée minimale d'un footing cette semaine-là (#295) : voir `PlanIntensity.minEasyRunMinutes`.
    var easyFloor = PlanGenerator.minRunMinutes

    /// Niveau inconnu : départ prudent, au plus 90 min de course la première semaine (et pas plus d'une séance
    /// par course), sortie longue de la durée d'une séance ; ensuite +10 % au plus.
    static let unknownStartMinutes = 90.0
    /// Sous ce volume par course, la semaine compte moins de courses plutôt que des courses allongées.
    static let minVolumePerRun = 25.0
    static let minRunMinutes = 20
    static let minQualityMinutes = 30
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
        func capacity(_ runs: Int) -> Double { runs == 0 ? 0 : sessionCap * Double(runs - 1) + longCap }
        // Bloc course (#293) : une course de plus ces semaines-là.
        let countsByWeek = weeks.map { WeekComposer.counts(settings: settings, profile: profile, dayCount: days.count, week: $0) }
        let known = start.plausibleRunMinutes
        let prudent = min(Self.unknownStartMinutes, sessionCap * Double(runCount))
        // Soutenu et Intense (#295) : la moyenne de Santé compte les semaines vides (vacances). Avec une vraie course ce
        // mois-ci, elle ne fait pas partir plus bas que quelqu'un dont on ne sait rien. Jambes sans gêne, deux courses au moins.
        let legsAreFine = profile.sparedZones.isDisjoint(with: SessionDuration.legZones)
        let lifted = settings.liftsLowStart == true && legsAreFine && chosen >= .firm && runCount >= 2
            && !settings.resumesAfterRace && (start.longestRunMinutes ?? 0) >= Double(chosen.minEasyRunMinutes)
            && (known ?? prudent) < prudent
        if lifted { note("Départ à \(Int(prudent)) min de course par semaine : ta moyenne compte les semaines sans course.") }
        let startVolume = min(capacity(runCount), lifted ? prudent : known ?? prudent)
        let volumes = PlanCalendar.runMinutes(weeks: weeks, start: startVolume,
                                              weeklyIncrease: increase(chosen, firstDayStart), capacity: capacity(runCount),
                                              increaseByWeek: zip(chosenByWeek, weeks).map { increase($0, $1.monday) },
                                              capacityByWeek: countsByWeek.map { capacity($0[.run] ?? 0) })
        // Un petit volume ne tient pas une course de plus : cette semaine-là, rien n'est échangé.
        let splitByWeek = weeks.indices.map { w in
            let split = countsByWeek[w], runs = split[.run] ?? 0
            return runs > runCount && volumes[w] < chosenByWeek[w].minVolumePerRun * Double(runs) ? counts : split
        }
        // La course ajoutée reste un footing jusqu'à la première semaine de progression du bloc, comprise.
        var focusHasBuilt = false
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
        // Effort dur des semaines de progression déjà prévues, en minutes (`HardDose`).
        var hardDone: [Double] = []
        var afterDeload = false
        // A (#196) : semaines allégées, affûtage et entretien jamais au-dessus du dernier volume vraiment prévu.
        let taperWeeks = weeks.filter { $0.phase == .taper }.count
        var taperSeen = 0
        // Montée progressive (#196) : rang de la semaine depuis le changement, et mise en route faite ou non.
        // La montée enregistrée dans les réglages vaut aussi pour « Recalculer » (#196).
        let ramp = self.ramp ?? settings.ramp
        var rampWeek = -1
        var settledIn = false
        let classDay = settings.choice(for: .martialCross).flatMap { $0.hasClass ? $0.classDay : nil }

        let races = settings.stages
        func raceLoad(_ iso: Int, _ monday: Date) -> DayLoad? {
            races.first { $0.daysUntil(from: PlanCalendar.day(iso, of: monday)) == 0 }?.load
        }

        let mondayMatters = YourDays.mondayMatters(settings)
        for (i, week) in weeks.enumerated() {
            if let boundary, PlanCalendar.string(week.monday) == boundary.monday {
                previousSaturday = boundary.saturday
                previousSunday = boundary.sunday
            }
            previousSaturday = previousSaturday.merged(raceLoad(-1, week.monday))
            previousSunday = previousSunday.merged(raceLoad(0, week.monday))
            // Course officielle autour de cette semaine, ou reprise après une grosse course : ni hausse, ni repère.
            let nearby = races.filter { race in (1...7).contains { race.surrounds(PlanCalendar.day($0, of: week.monday)) } }
            // Les paliers comptent à partir de la première semaine complète.
            let resumeStep = max(0, i - ((weeks.first?.monday ?? firstDayStart) < firstDayStart ? 1 : 0))
            let resumes = settings.resumesAfterRace && Self.resumeFactors.indices.contains(resumeStep)
            let eased = !nearby.isEmpty || resumes
            let isEventWeek = eventDate != nil && i == weeks.count - 1
            // Sans historique, la montée s'arrête à « Soutenu » tant que les retours de séance ne sont pas lus (#44).
            let weekChosen = chosenByWeek[i]
            let target = PlanIntensity.target(chosen: weekChosen, history: history)
            // Semaine allégée et affûtage : au plus les règles de « Modéré » (aucune paire de jours durs).
            var intensity = PlanIntensity.effective(chosen: target, ceiling: ceiling, weekIndex: i)
            if week.isDeload || week.phase == .taper || resumes { intensity = min(intensity, .moderate) }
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
                        // Reprise : la première semaine complète reste au niveau décidé, sans hausse.
                        afterDeload = true
                    }
                }
            }
            var runVolume = volumes[i]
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
            if resumes { runVolume = min(runVolume, volumes[0]) * Self.resumeFactors[resumeStep] }
            let planDays = days.filter { iso in
                let date = PlanCalendar.day(iso, of: week.monday)
                if date < firstDayStart { return false }
                if let current, !current.openDays.contains(iso) { return false }
                // La veille de l'événement : repos.
                if let eventDate, date > PlanCalendar.lastTrainingDay(before: eventDate) { return false }
                return true
            }
            // Le jour d'une course officielle est pris.
            let weekDays = planDays.filter { raceLoad($0, week.monday) == nil }
            let isPartial = planDays.count < days.count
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
            } else if runCount >= 2, let cap = start.firstLongRunCap(settings.margins(forWeek: week.monday)) {
                // Une seule course par semaine : le coach la fait monter de 10 % par semaine, plus vite que le plan.
                // Sinon, le reste du volume va aux autres courses, au lieu d'une sortie longue raccourcie chaque semaine.
                maxLong = min(maxLong, cap)
            }
            // Semaine allégée : la sortie longue ne dépasse pas celle de la dernière semaine de progression (#230).
            if week.isDeload, let lastBuildLong { maxLong = min(maxLong, lastBuildLong) }
            // D : une discipline ajoutée commence par une semaine de phase de base (mise en route) : ses séances
            // sont choisies (sortie longue facile, pas progressive…) et construites comme en phase de base.
            let settling = !settledIn && rampWeek >= 0 && !(ramp?.newModules.isEmpty ?? true)
            let settlingModules = settling ? (ramp?.newModules ?? []) : []
            // Hausse réelle : comparée à la dernière semaine complète de progression, ou au point de départ.
            let progresses = !week.isDeload && week.phase != .taper && !isPartial
            let lastRun = lastBuildRun ?? Int(startVolume.rounded())
            let allowed = increase(weekChosen, week.monday)
            if progresses && !afterDeload {
                // Repart toujours du volume réel, avec au plus une marche de 5 min d'avance (reprise, plan modifié).
                wantedRun = min(max(wantedRun ?? 0, Double(lastRun)), Double(lastRun) + 5) * (1 + allowed)
            }
            // De vrais footings (#295), sauf quand la semaine doit rester légère ou reprend après une pause.
            let comesBack = rampWeek == 0 && ramp?.runResumes == true
            if legsAreFine && !week.isDeload && week.phase != .taper && !eased && !comesBack {
                // Jamais plus long que la sortie longue (#230).
                gen.easyFloor = max(Self.minRunMinutes, min(weekChosen.minEasyRunMinutes, gen.settings.sessionMinutes, maxLong))
            }
            // Le nombre de courses se décide sur le volume vraiment permis, sinon la hausse serait dépassée.
            if progresses && gen.easyFloor > Self.minRunMinutes {
                runVolume = min(runVolume, Double(runLimit(last: lastRun, noIncrease: afterDeload, increase: allowed,
                                                           wanted: wantedRun ?? 0)))
            }
            // Trop peu pour deux vrais footings : deux courses plus courtes valent mieux qu'une seule.
            if runVolume < Double(2 * gen.easyFloor) { gen.easyFloor = Self.minRunMinutes }
            // Moins de courses ne doit pas faire perdre du volume : le temps que la sortie longue monte, footings de 25 min.
            var weekCounts = splitByWeek[i]
            if gen.easyFloor > Self.minRunMinutes {
                func runs(_ each: Double) -> Int { min(weekCounts[.run] ?? 0, Int(runVolume / each)) }
                let fewer = runs(Double(gen.easyFloor)), short = Self.minVolumePerRun
                let room = min(gen.settings.sessionMinutes, maxLong) * (fewer - 1) + maxLong
                if runs(short) > fewer && Double(room) < runVolume - 5 { gen.easyFloor = Int(short) }
                // Bloc course : la course en plus ne tient pas cette semaine, le renfo reste.
                if (weekCounts[.run] ?? 0) > runCount && runs(Double(gen.easyFloor)) < (weekCounts[.run] ?? 0) { weekCounts = counts }
            }
            let hasAddedRun = (weekCounts[.run] ?? 0) > runCount
            var composed = gen.compose(week: week, counts: weekCounts, runVolume: runVolume, withTest: testPending && !eased,
                                   isEventWeek: isEventWeek, maxLong: maxLong, intensity: intensity,
                                   settlingModules: settlingModules,
                                   easyAddedRun: hasAddedRun && !focusHasBuilt)
            if hasAddedRun && !week.isDeload { focusHasBuilt = true }
            // Cours collectif dont le jour n'existe pas cette semaine (début ou fin du plan) : retiré.
            composed.removeAll { $0.fixedDay.map { !weekDays.contains($0) } ?? false }
            composed = capIntensity(composed, intensity: intensity)
            if let current { composed = gen.rest(of: composed, current: current, intensity: intensity, runVolume: runVolume) }
            if !nearby.isEmpty { composed = gen.soften(composed, monday: week.monday, days: weekDays, races: nearby, note: weekNote) }
            composed = trim(composed, toDays: weekDays.count)
            if progresses {
                composed = gen.capRunIncrease(composed, last: lastRun, noIncrease: afterDeload, increase: allowed,
                                              wanted: wantedRun ?? 0)
            }

            // Reprise : les paliers de la progression ne repassent pas au-dessus du volume réduit.
            if resumes { composed = capRunIncrease(composed, last: Int(runVolume), noIncrease: true) }
            if !nearby.isEmpty {
                let volume = Int(raceVolume(runVolume, monday: week.monday, races: nearby, isDeload: week.isDeload))
                composed = capRunIncrease(composed, last: volume, noIncrease: true)
                if nearby.contains(where: { race in (1...7).contains { race.daysUntil(from: PlanCalendar.day($0, of: week.monday)) == 0 } }) {
                    composed = makeRoom(composed, volume: volume, note: weekNote)
                }
            }

            let nextMonday: DayLoad = (classDay == 1 && i + 1 < weeks.count) ? DayLoad([.martialCrossClass]) : .rest
            let monday = week.monday
            let placer = DayPlacer(usableDays: weekDays, gymDays: settings.gymDays.intersection(Set(weekDays)),
                                   allowTwoSessionsPerDay: settings.allowTwoSessionsPerDay,
                                   hardPairs: min(intensity.hardPairsPerWeek, profile.maxHardPairs(week: PlanCalendar.string(week.monday))),
                                   legsPairAllowed: intensity.legsPairAllowed,
                                   previousSunday: previousSunday, previousSaturday: previousSaturday,
                                   nextMonday: nextMonday,
                                   fixedLoads: (1...7).reduce(into: current?.keptLoads ?? [:]) { loads, iso in
                                       if let race = raceLoad(iso, monday) { loads[iso] = race.merged(loads[iso]) }
                                   },
                                   calmDays: settings.calmDays, stairDays: settings.usesStairs(profile) ? settings.stairDays : nil,
                                   allowed: { kind, iso in
                                       guard !nearby.contains(where: { $0.blocks(kind, on: PlanCalendar.day(iso, of: monday)) }) else { return false }
                                       guard let eventDate else { return true }
                                       let date = PlanCalendar.day(iso, of: monday)
                                       let left = cal.dateComponents([.day], from: date, to: eventDate).day ?? 99
                                       return left > Self.easyDaysBeforeEvent || (!kind.countsAsHard && !kind.isKeySession)
                                   },
                                   needsGym: needsGym, prefersGym: prefersGym)
            composed = fitPerformDays(composed, days: weekDays, note: weekNote)
            var placement: [Int: [ComposedSession]]?
            if mondayMatters {
                var freeSunday = placer
                freeSunday.restsOnSunday = true
                // Mesuré sur l'équipe fictive : même avant une semaine allégée, ce lundi perdu coûte plus cher (circuit et renfo).
                for tried in mondayOptions(composed, canDrop: i + 1 < weeks.count) {
                    guard let found = freeSunday.place(tried) else { continue }
                    if tried.contains(where: \.isCalm), !composed.contains(where: \.isCalm) {
                        weekNote("renfo plus calme, pour garder ton lundi pour performer.")
                    }
                    if tried.filter(\.kind.needsPerformDay).count < composed.filter(\.kind.needsPerformDay).count {
                        weekNote("une séance de qualité devient un footing, pour bien récupérer.")
                    }
                    (placement, composed) = (found, tried)
                    break
                }
            }
            placement = placement ?? placer.place(composed)
            var attempts = 0
            var changes: [String] = []
            while placement == nil && attempts < 12 && !composed.isEmpty {
                let (next, message) = degrade(composed, intensity: intensity)
                if next == composed { break }
                composed = next
                if let message { changes.append(message) }
                placement = placer.place(composed)
                attempts += 1
            }
            // Le renfo a repris sa version normale : sa note ne vaut plus.
            if !composed.contains(where: \.isCalm) { changes.removeAll { $0 == Self.calmUpperNote } }
            changes.forEach(weekNote)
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
            var built: [(index: Int, rank: Int, slot: ComposedSession, builder: SessionBuilder)] = []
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
                        if s.isCalm { s.renfoLength = .calm }
                        s.renfoIndex = renfoIndex
                        s.renfoLighterWeek = lighter
                        s.renfoHardSameDay = hardSameDay
                        renfoIndex += 1
                    }
                    let date = PlanCalendar.day(iso, of: week.monday)
                    if s.kind.module == .run, let short = Self.shortRun(on: date, races: nearby) { s.minutes = min(s.minutes, short) }
                    var b = settlingModules.contains(s.kind.module) ? starter : builder
                    // Jour calme (#292) : la sortie longue y reste facile jusqu'au bout.
                    if s.kind == .longRunProgressive, settings.calmDays.contains(iso) { s.kind = .longRunEasy }
                    // Pas d'escalier ce jour-là : la même séance, en côte.
                    if s.kind.climbs, !settings.canClimb(on: iso) {
                        s.kind = .hillsOrStairs
                        b.settings = b.settings.withoutStairs
                    }
                    var planned = b.build(s, id: String(format: "w%02d-%d", week.index + 1, n),
                                                date: PlanCalendar.string(date))
                    if s.isTest {
                        planned = testSession(planned, minutes: s.minutes)
                        testPending = false
                    }
                    if s.kind.module == .run, !s.isTest { built.append((sessions.count, weekSessions.count, s, b)) }
                    sessions.append(planned)
                    weekSessions.append(GeneratedSession(date: date, isoDay: iso, kind: s.kind, minutes: s.minutes,
                                                         isTest: s.isTest, isCalm: s.isCalm))
                }
            }
            if testPending && runCount > 0 && i == 0 { note("Séance test reportée à la semaine suivante.") }

            func runTotal() -> Int {
                weekSessions.filter { $0.kind.module == .run }.reduce(0) { $0 + $1.minutes } + (current?.keptRunMinutes ?? 0)
            }
            // Effort dur de la semaine (#168) : il monte par étapes et reste sous le quart de la course.
            if week.phase != .taper {
                let recent = hardDone.suffix(PlanCalendar.cycleLength).max()
                func limitHard() {
                    let budget = HardDose.budget(run: Double(runTotal()), recent: recent, intensity: intensity,
                                                 margins: settings.margins(forWeek: week.monday))
                    let limits = HardDose.limits(kinds: built.map(\.slot.kind), hard: built.map { HardDose.minutes(sessions[$0.index]) },
                                                 budget: budget)
                    for (item, limit) in zip(built, limits) {
                        guard let limit else { continue }
                        var slot = item.slot
                        slot.hardLimit = limit
                        sessions[item.index] = item.builder.build(slot, id: sessions[item.index].id, date: sessions[item.index].date)
                    }
                }
                limitHard()
                // Minutes que les séances rapides n'utilisent pas : aux footings, sans dépasser la sortie longue. Jamais avec
                // une zone des jambes à ménager : ces footings sont raccourcis exprès.
                var spare = 0
                for item in built where item.slot.kind.countsAsHard && item.slot.kind != .longRunProgressive && item.slot.kind != .trailRun {
                    let real = Int((LoadPlanner.minutes(of: sessions[item.index]) / 5).rounded(.up)) * 5
                    guard real < item.slot.minutes else { continue }
                    spare += item.slot.minutes - real
                    weekSessions[item.rank].minutes = real
                }
                let long = weekSessions.filter { $0.kind == .longRunEasy || $0.kind == .longRunProgressive }.map(\.minutes).max() ?? 0
                for item in built where item.slot.kind == .easyRun && spare > 0
                    && !WeekComposer.spared(.easyRun, zones: profile.sparedZones).reduced {
                    var slot = item.slot
                    slot.minutes += max(0, min(spare, min(gen.settings.sessionMinutes, long) - slot.minutes))
                    guard slot.minutes > item.slot.minutes, Self.shortRun(on: weekSessions[item.rank].date, races: nearby) == nil else { continue }
                    spare -= slot.minutes - item.slot.minutes
                    weekSessions[item.rank].minutes = slot.minutes
                    sessions[item.index] = item.builder.build(slot, id: sessions[item.index].id, date: sessions[item.index].date)
                }
                // Des minutes n'ont pas trouvé de place : la part d'effort dur se compte sur ce qui reste vraiment.
                if spare > 0 { limitHard() }
                if !week.isDeload, !isPartial { hardDone.append(built.reduce(0) { $0 + HardDose.minutes(sessions[$1.index]) }) }
            }
            let weekRun = runTotal()
            generated.append(GeneratedWeek(week: week, runMinutes: weekRun, sessions: weekSessions, isPartial: isPartial))
            // La semaine d'un changement fait en milieu de semaine compte comme entamée, même refaite en entier
            // par « Recalculer » : la semaine suivante garde sa reprise douce et sa mise en route (#196).
            let rampPartial = isPartial || eased || (rampWeek == 0 && ramp?.firstStepMonday != nil)
                // Course reprise sans course possible cette semaine : la reprise commence la semaine suivante.
                || (rampWeek == 0 && ramp?.runResumes == true && weekRun == 0)
            if week.phase != .taper && week.phase != .maintenance {
                if week.isDeload {
                    afterDeload = true
                } else {
                    if !rampPartial {
                        lastBuildRun = weekRun
                        lastBuildLong = weekSessions.filter { $0.kind == .longRunEasy || $0.kind == .longRunProgressive }
                            .map(\.minutes).max() ?? lastBuildLong
                    }
                    // Après une course ou une reprise : la semaine complète suivante est au volume d'avant, pas au-dessus.
                    // Une course courte ne retarde pas la montée : elle reprend dès la semaine complète suivante.
                    afterDeload = resumes || nearby.contains { $0.minutes >= PlanRace.short }
                }
            }
            // Semaine changée en cours de route : la suivante progresse depuis ce qui était vraiment prévu.
            if let current, !eased, !week.isDeload, week.phase != .taper, week.phase != .maintenance, !(ramp?.runResumes ?? false) {
                lastBuildRun = min(lastBuildRun ?? current.plannedRunMinutes, max(weekRun, current.plannedRunMinutes))
            }
            // Changement fait pendant une semaine allégée (#196) : la suivante repart du dernier volume vraiment
            // prévu avant le changement, pas du volume théorique des nouveaux réglages.
            if let ramp, rampWeek == 0, !ramp.runResumes, let run = ramp.runMinutesBefore {
                lastBuildRun = min(lastBuildRun ?? run, run)
            }
            // Reprise commencée en milieu de semaine : la semaine complète suivante est encore sans hausse.
            if let ramp, rampWeek == 0, ramp.runResumes, rampPartial { afterDeload = true }
            if rampWeek >= 0 && !rampPartial { settledIn = true }
            previousSunday = DayLoad(placed[7] ?? []).merged(current?.keptLoads[7])
            previousSaturday = DayLoad(placed[6] ?? []).merged(current?.keptLoads[6])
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
                                notes: settings.description, goals: goals, races: settings.races.isEmpty ? nil : settings.races, sessions: sessions)
        return GeneratedPlan(plan: plan, weeks: generated,
                             report: GenerationReport(phases: phases, adjustments: adjustments,
                                                      warnings: settings.warnings(today: today)))
    }

    // MARK: Composition

    func compose(week: PlanWeek, counts: [CoachModuleID: Int], runVolume: Double, withTest: Bool,
                 isEventWeek: Bool, maxLong: Int? = nil, intensity: PlanIntensity = .moderate,
                 settlingModules: Set<CoachModuleID> = [], easyAddedRun: Bool = false) -> [ComposedSession] {
        var slots: [ComposedSession] = []
        // Semaine de mise en route d'une discipline ajoutée (#196, D) : ses séances sont choisies en phase de base.
        func phaseWeek(for module: CoachModuleID) -> PlanWeek { settlingModules.contains(module) ? week.asBase : week }
        let zones = profile.sparedZones
        if let run = settings.choice(for: .run), let planned = counts[.run], planned > 0 {
            // Petit volume : moins de courses plutôt que des courses gonflées par les durées minimales.
            let n = max(1, min(planned, Int(runVolume / max(Self.minVolumePerRun, Double(easyFloor)))))
            // Début du bloc course (#293) : la course ajoutée est un footing.
            let added = easyAddedRun && n > 1 && n == planned
            var kinds = WeekComposer.runKinds(count: added ? n - 1 : n, week: phaseWeek(for: .run), choice: run, profile: profile,
                                              intensity: intensity, goal: settings.eventGoal)
            if added { kinds.append(.easyRun) }
            // Semaine de l'événement : pas de sortie longue.
            if isEventWeek { kinds = kinds.map { ($0 == .longRunEasy || $0 == .longRunProgressive) ? .easyRun : $0 } }
            let spared = kinds.map { WeekComposer.spared($0, zones: zones) }
            var minutes = runMinutes(kinds: spared.map(\.kind), volume: runVolume, maxLong: maxLong)
            minutes = Self.shortTempo(minutes, kinds: spared.map(\.kind), week: phaseWeek(for: .run), cap: settings.sessionMinutes,
                                      maxLong: min(settings.defaultLongRunMinutes, maxLong ?? .max))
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
                slots.append(ComposedSession(kind: isTest ? .tempo : finalKind, minutes: duration, isTest: isTest))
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
        func hardCount() -> Int { s.filter(\.countsAsHard).count }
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
        // « Soutenu » et « Intense », course principale (#168, A) : un renfo passe en version calme plutôt que de perdre
        // la 2e séance rapide. Un seul par semaine, et seulement si cela suffit à la garder.
        if intensity > .moderate, settings.principal == .run, !trailFirst, hardCount() > cap {
            let fast = s.filter { $0.kind.module == .run && $0.countsAsHard }.count
            if fast >= 2, fast - (hardCount() - 1 - cap) >= 2, let i = Self.calmable(s) { s[i].isCalm = true }
        }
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

    static let calmUpperNote = "renfo du haut du corps, plus calme, pour garder deux séances rapides."

    /// La 2e séance rapide part : le renfo passé en version calme pour elle reprend sa version normale.
    static func withoutCalm(_ slots: [ComposedSession]) -> [ComposedSession] {
        slots.map { s in
            var s = s
            if let original = s.calmFrom { s.kind = original }
            s.calmFrom = nil
            s.isCalm = false
            return s
        }
    }

    /// Renfo à passer en version calme : le socle coureur d'abord, puis le dernier de la semaine.
    static func calmable(_ s: [ComposedSession]) -> Int? {
        s.lastIndex { $0.kind == .runnerCore } ?? s.lastIndex { $0.kind.module == .strength }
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
    /// et aucune hausse juste après une semaine allégée. On raccourcit d'abord les footings, puis le reste.
    func runLimit(last: Int, noIncrease: Bool, increase allowed: Double? = nil, wanted: Double = 0) -> Int {
        let increase = noIncrease ? 0 : min(CoachMemory.maxWeeklyIncrease, allowed ?? memory.weeklyIncreaseLimit)
        let limit = Int((Double(last) * (1 + increase)).rounded(.down))
        // Les séances vont de 5 en 5 min : un petit volume ne monterait jamais (+5 % de 90 min = 94). Une marche de 5 min
        // quand le volume voulu (`wanted`, à la hausse permise) l'a rejointe : la moyenne reste la même (#210).
        return noIncrease ? limit : max(limit, min(last + 5, Int(wanted.rounded(.down))))
    }

    /// Raccourcit la semaine jusqu'à `runLimit`.
    func capRunIncrease(_ slots: [ComposedSession], last: Int, noIncrease: Bool,
                        increase allowed: Double? = nil, wanted: Double = 0) -> [ComposedSession] {
        let limit = runLimit(last: last, noIncrease: noIncrease, increase: allowed, wanted: wanted)
        var s = slots
        func total() -> Int { s.filter { $0.kind.module == .run }.reduce(0) { $0 + $1.minutes } }
        func rank(_ k: SessionKind) -> Int { k.countsAsHard ? 1 : (k.isKeySession ? 2 : 0) }
        let order = s.indices.filter { s[$0].kind.module == .run }
            .sorted { (rank(s[$0].kind), $0) < (rank(s[$1].kind), $1) }
        var progressed = true
        while total() > limit && progressed {
            progressed = false
            for i in order where total() > limit {
                let minimum = s[i].kind.countsAsHard ? Self.minQualityMinutes : easyFloor
                if s[i].minutes - 5 >= minimum {
                    s[i].minutes -= 5
                    progressed = true
                }
            }
        }
        // Petit volume : la 2e séance rapide a une durée minimale et ferait dépasser la hausse permise (#168, A).
        if total() > limit, s.contains(where: \.isCalm),
           let i = s.lastIndex(where: { $0.kind.module == .run && $0.countsAsHard && !$0.isTest }) {
            s[i].kind = .easyRun
            return capRunIncrease(Self.withoutCalm(s), last: last, noIncrease: noIncrease, increase: allowed, wanted: wanted)
        }
        return s
    }

    /// Part du volume de la semaine donnée à la sortie longue (#230) : 60 % avec 2 courses, 45 % avec 3, 1/3 à partir
    /// de 4. À parts égales (1/2 ou 1/3), elle durait autant que les autres courses.
    static func longShare(runs n: Int) -> Double { n >= 4 ? 1.0 / 3 : (n == 3 ? 0.45 : (n == 2 ? 0.6 : 1)) }

    /// Séance au seuil du plan (#168) : 35 min au plus en phase de base (20 de seuil), 50 ensuite (31 de seuil) ; le reste
    /// va aux footings, sans dépasser la sortie longue. Au-delà, c'est le coach qui monte, séance réussie après séance réussie.
    static let baseTempoMinutes = 35, maxTempoMinutes = 50
    static func shortTempo(_ minutes: [Int], kinds: [SessionKind], week: PlanWeek, cap: Int, maxLong: Int = 0) -> [Int] {
        // Sans footing dans la semaine : 35 min avec une autre séance rapide (part dure), sinon 45 en base, pour ne pas
        // faire baisser tout le volume.
        let hasEasy = kinds.contains(.easyRun), others = kinds.filter(\.countsAsHard).count > 1
        let most = hasEasy ? (week.phase == .base ? baseTempoMinutes : maxTempoMinutes)
            : (others ? baseTempoMinutes : (week.phase == .base ? 45 : maxTempoMinutes))
        guard let t = kinds.firstIndex(of: .tempo), minutes[t] > most else { return minutes }
        var m = minutes
        var left = m[t] - most
        m[t] = most
        let long = kinds.firstIndex { $0 == .longRunEasy || $0 == .longRunProgressive }.map { m[$0] } ?? cap
        for i in kinds.indices where kinds[i] == .easyRun {
            let add = max(0, min(left, min(cap, long) - m[i]))
            m[i] += add
            left -= add
        }
        if !hasEasy, let l = kinds.firstIndex(where: { $0 == .longRunEasy || $0 == .longRunProgressive }) {
            m[l] += max(0, min(left, maxLong - m[l]))
        }
        return m
    }

    /// Durées des séances de course : la sortie longue prend sa part du volume, jamais plus courte qu'une autre
    /// course de la semaine ni au-dessus du plafond ; les autres se partagent le reste. Les minutes perdues par
    /// l'arrondi aux 5 min vont à la sortie longue, puis aux autres, sans dépasser le volume.
    func runMinutes(kinds: [SessionKind], volume: Double, maxLong: Int? = nil) -> [Int] {
        let n = kinds.count
        guard n > 0 else { return [] }
        func round5(_ x: Double) -> Int { Int((x / 5).rounded(.down)) * 5 }
        let sessionCap = Double(settings.sessionMinutes)
        let longCap = Double(min(settings.defaultLongRunMinutes, maxLong ?? .max))
        let hasLong = kinds.contains { $0 == .longRunEasy || $0 == .longRunProgressive }
        // Semaine sans sortie longue (épreuve) : partage égal, comme avant.
        let share = hasLong ? Self.longShare(runs: n) : (n >= 3 ? 1.0 / 3 : (n == 2 ? 0.5 : 1))
        var long = min(longCap, max(Double(easyFloor), volume * share))
        let other = n > 1 ? min(sessionCap, max(Double(easyFloor), (volume - long) / Double(n - 1))) : 0
        long = max(long, min(longCap, other))
        // La sortie longue reste la plus longue (#230), même limitée par la plus longue course récente.
        let otherCap = hasLong ? min(sessionCap, longCap) : sessionCap
        var minutes = kinds.map { kind in
            if kind == .longRunEasy || kind == .longRunProgressive { return round5(long) }
            let minimum = kind.countsAsHard ? Double(Self.minQualityMinutes) : Double(easyFloor)
            return round5(min(sessionCap, max(minimum, min(otherCap, other))))
        }
        guard let l = kinds.firstIndex(where: { $0 == .longRunEasy || $0 == .longRunProgressive }) else { return minutes }
        let order = [l] + kinds.indices.filter { $0 != l }
        while minutes.reduce(0, +) + 5 <= Int(volume),
              let i = order.first(where: { minutes[$0] + 5 <= ($0 == l ? Int(longCap) : min(Int(sessionCap), minutes[l])) }) {
            minutes[i] += 5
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
        while s.filter(\.countsAsHard).count + current.keptHard > cap,
              let i = (trailFirst ? Self.mountainSpare(s) : nil)
                ?? s.lastIndex(where: { $0.countsAsHard && $0.fixedDay == nil && !$0.kind.isKeySession
                                        && !protected.contains($0.kind) })
                ?? s.lastIndex(where: { $0.countsAsHard && $0.fixedDay == nil && !protected.contains($0.kind) })
                // Dernier recours (semaine déjà chargée) : le renfo jambes, puis le trail, plutôt que dépasser le plafond.
                ?? s.lastIndex(where: { $0.kind == .strengthLower && $0.countsAsHard && $0.fixedDay == nil })
                ?? s.lastIndex(where: { $0.kind == .trailRun && $0.fixedDay == nil }) {
            s.remove(at: i)
        }
        // Volume : ce qui reste de la semaine prévue ; footings raccourcis, puis retirés.
        let left = max(0, min(Int(runVolume.rounded()), current.plannedRunMinutes) - current.keptRunMinutes)
        func run() -> Int { s.filter { $0.kind.module == .run }.reduce(0) { $0 + $1.minutes } }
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

    /// Le dimanche doit rester léger (#292) : la semaine telle quelle, sinon avec un renfo calme, sinon calme et du haut du corps ;
    /// puis pareil avec une séance rapide de moins, comme `degrade`.
    func mondayOptions(_ slots: [ComposedSession], canDrop: Bool) -> [[ComposedSession]] {
        func softer(_ slots: [ComposedSession]) -> [[ComposedSession]] {
            guard !slots.contains(where: \.isCalm), let i = Self.calmable(slots) else { return [slots] }
            var calm = slots
            calm[i].isCalm = true
            var upper = calm
            upper[i].calmFrom = slots[i].kind
            upper[i].kind = WeekComposer.sparing(.strengthUpper, zones: profile.sparedZones)
            return [slots, calm, upper]
        }
        let fast = slots.indices.filter { slots[$0].kind.module == .run && slots[$0].kind.needsPerformDay && !slots[$0].isTest }
        guard canDrop, fast.count >= 2, let last = fast.last else { return softer(slots) }
        var fewer = slots
        fewer[last].kind = .easyRun
        return softer(slots) + softer(Self.withoutCalm(fewer))
    }

    /// Plus de séances dures que de jours pour performer (#292) : la dernière séance rapide devient un footing. Sans cela,
    /// `degrade` retirerait d'abord des renfos qui, eux, vont très bien un jour calme.
    func fitPerformDays(_ slots: [ComposedSession], days: [Int], note: (String) -> Void) -> [ComposedSession] {
        guard !settings.calmDays.isEmpty else { return slots }
        let open = Set(days).intersection(settings.performDays)
        let gym = open.intersection(settings.gymDays)
        var s = slots
        func demanding() -> [Int] { s.indices.filter { s[$0].kind.needsPerformDay && s[$0].fixedDay == nil } }
        func drop(_ i: Int) {
            if s[i].kind.module == .run { s[i].kind = .easyRun; s[i].isTest = false }
            // Le renfo prend la place du circuit : il va très bien un jour calme.
            else if settings.choice(for: .strength) != nil, s.filter({ $0.kind.module == .strength }).count < 3 { s[i] = ComposedSession(kind: WeekComposer.sparing(.strengthFull, zones: profile.sparedZones), minutes: settings.sessionMinutes) }
            else { s.remove(at: i) }
        }
        var dropped = false
        while true {
            let solo = demanding().filter { s[$0].kind.module == .martialCross }
            if let i = solo.last, solo.filter({ needsGym(s[$0].kind) }).count > gym.count { drop(i); dropped = true; continue }
            guard demanding().count > open.count else { break }
            // La discipline principale garde sa séance en dernier ; le test de niveau, avant les autres séances rapides.
            let order = demanding().sorted { a, b in
                func rank(_ i: Int) -> Int { s[i].kind.module == settings.principal ? (s[i].isTest ? 0 : 1) : 2 }
                return (rank(a), a) < (rank(b), b)
            }
            guard let i = order.last else { break }
            drop(i)
            dropped = true
        }
        if dropped {
            if !s.contains(where: { $0.kind.needsPerformDay && $0.kind.module == .run }) || s.filter({ $0.kind.needsPerformDay && $0.kind.module == .run }).count < 2 {
                s = Self.withoutCalm(s)
            }
            note("moins de séances rapides, faute de jours pour performer.")
        }
        return s
    }

    /// Quand aucun placement ne respecte les règles : on allège, du moins important au plus important.
    /// La séance test n'est jamais transformée : elle est retirée (et reportée) avant de toucher au reste.
    func degrade(_ slots: [ComposedSession], intensity: PlanIntensity = .moderate) -> ([ComposedSession], String?) {
        var s = slots
        let qualityKinds: Set<SessionKind> = [.tempo, .shortIntervals, .longIntervals, .hillsOrStairs, .stairsEndurance]
        let qualities = s.indices.filter { qualityKinds.contains(s[$0].kind) && !s[$0].isTest }
        // 0. Renfo calme qui charge les jambes (#168, A) : haut du corps, il peut alors précéder une séance clé.
        if qualities.count >= 2, intensity > .moderate, settings.principal == .run, !mountainTrailFirst(intensity),
           !s.contains(where: \.isCalm), let i = Self.calmable(s) {
            s[i].isCalm = true
            return (s, nil)
        }
        if qualities.count >= 2, let i = s.firstIndex(where: { $0.isCalm && $0.kind.loadsLegs }) {
            let upper = WeekComposer.sparing(.strengthUpper, zones: profile.sparedZones)
            if !upper.loadsLegs {
                s[i].calmFrom = s[i].kind
                s[i].kind = upper
                return (s, Self.calmUpperNote)
            }
        }
        // 1. Deuxième séance de qualité → footing.
        if qualities.count >= 2, let i = qualities.last {
            s[i].kind = .easyRun
            s = Self.withoutCalm(s)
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
