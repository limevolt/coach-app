// FictionalAthletes.swift — coach local (#165) : l'équipe de sportifs fictifs qui teste le coach en permanence.
//
// Chaque profil combine 7 critères qui changent vraiment un plan. L'équipe est choisie pour que **chaque paire
// de valeurs** soit présente au moins une fois (ex. « niveau inconnu » + « intense », « 2 jours » + « les trois
// disciplines ») : une vingtaine de profils couvrent ainsi l'essentiel des cas sans tester les milliers de
// combinaisons. `FictionalAthletesTests` vérifie cette couverture et les règles de sécurité pour chacun.
//
// Ajouter un profil : une ligne de plus dans `team`, par exemple quand le coach s'est trompé en vrai
// (décrire le cas de l'app, jamais la vie de quelqu'un). Tout est fictif : noms inventés, dates en 2030.

import Foundation
@testable import Coach

struct FictionalAthlete {
    /// Point de départ : inconnu (séance test) ou lu dans Santé.
    enum Start: String, CaseIterable { case unknown, low, mid, high }
    enum Objective: String, CaseIterable { case fitness, nearEvent, farEvent }
    enum Disciplines: String, CaseIterable { case run, runStrength, runMartial, all }
    enum Constraint: String, CaseIterable { case none, knee, noEquipment, stairs }

    static let dayChoices = [2, 3, 5, 6]
    static let minuteChoices = [30, 45, 60, 90]
    /// Lundi 7 janvier 2030, midi : début de tous les plans.
    static let today = Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 7, hour: 12))!
    static let nearEventDate = "2030-02-18"  // 6 semaines
    static let farEventDate = "2030-05-26"   // 20 semaines

    let name: String
    let summary: String
    let start: Start
    let days: Int
    let minutes: Int
    let objective: Objective
    let intensity: PlanIntensity
    let disciplines: Disciplines
    let constraint: Constraint
    /// Tranche d'âge (#210) ; nil : jamais réglée.
    var age: AgeBand? = nil
    /// Réglage « Garde-fous » allégé (#168).
    var lightGuards = false
    /// Bloc course (#293) avant l'épreuve lointaine.
    var raceFocus: RaceFocus? = nil

    /// Critères sous forme de texte, pour la couverture par paires.
    var criteria: [String] {
        [start.rawValue, "\(days)", "\(minutes)", objective.rawValue, intensity.rawValue,
         disciplines.rawValue, constraint.rawValue]
    }

    var trainingDays: Set<Int> {
        switch days {
        case 2: return [2, 6]
        case 3: return [2, 4, 7]
        case 5: return [1, 2, 4, 6, 7]
        default: return [1, 2, 3, 4, 6, 7]
        }
    }

    private var hasGym: Bool { constraint != .noEquipment }

    var settings: PlanSettings {
        let sortedDays = trainingDays.sorted()
        var modules = [ModuleChoice(module: .run, variants: constraint == .stairs ? [.urban, .stairs] : [.urban])]
        if disciplines == .runStrength || disciplines == .all {
            modules.append(ModuleChoice(module: .strength, variants: hasGym ? [.gym, .home] : [.home]))
        }
        if disciplines == .runMartial || disciplines == .all {
            // Sans salle ni sac de frappe : le martial cross se fait en cours collectif.
            modules.append(hasGym ? ModuleChoice(module: .martialCross, variants: [.solo])
                                  : ModuleChoice(module: .martialCross, variants: [.group],
                                                 classDay: sortedDays[1], classTime: "19:00"))
        }
        let goal: PlanObjective
        switch objective {
        case .fitness: goal = .fitness
        case .nearEvent: goal = .event(name: "Course fictive", date: Self.nearEventDate)
        case .farEvent: goal = .event(name: "Course fictive", date: Self.farEventDate)
        }
        var s = PlanSettings(id: "fictif-\(name)", name: "Plan de \(name)", description: nil, objective: goal,
                             modules: modules, principal: .run, trainingDays: trainingDays, sessionMinutes: minutes,
                             gymDays: hasGym ? Set(sortedDays.prefix(2)) : [],
                             startLevel: start == .unknown ? .test : .health, startDate: "2030-01-07")
        s.intensity = intensity
        s.lightGuardsFrom = lightGuards ? s.startDate : nil
        s.raceFocus = raceFocus
        s.liftsLowStart = true
        return s
    }

    var profile: AthleteProfile {
        var p = AthleteProfile()
        p.ageBand = age
        p.homeEquipment = hasGym ? [.mat, .bands] : []
        if constraint == .stairs {
            p.staircases = [Staircase(id: "s1", name: "Escalier fictif", steps: 300, climbSec: nil)]
        }
        if constraint == .knee { p.sparedZones = [.knee] }
        return p
    }

    var startingPoint: StartingPoint {
        switch start {
        case .unknown: return .unknown
        case .low: return StartingPoint(runMinutesPerWeek: 60, sessionsPerWeek: 2, longestRunMinutes: 72)
        case .mid: return StartingPoint(runMinutesPerWeek: 150, sessionsPerWeek: 4, longestRunMinutes: 60)
        case .high: return StartingPoint(runMinutesPerWeek: 260, sessionsPerWeek: 6, longestRunMinutes: 78)
        }
    }

    // MARK: - L'équipe

    private static func a(_ name: String, _ summary: String, _ start: Start, _ days: Int, _ minutes: Int,
                          _ objective: Objective, _ intensity: PlanIntensity, _ disciplines: Disciplines,
                          _ constraint: Constraint, age: AgeBand? = nil) -> FictionalAthlete {
        FictionalAthlete(name: name, summary: summary, start: start, days: days, minutes: minutes, objective: objective,
                         intensity: intensity, disciplines: disciplines, constraint: constraint, age: age)
    }

    static let team: [FictionalAthlete] = [
        a("Ines", "reprend la course, vise un semi dans 5 mois", .low, 5, 90, .farEvent, .gentle, .run, .none),
        a("Marc", "parent pressé, deux créneaux courts, fait de tout", .mid, 2, 30, .fitness, .moderate, .all, .stairs),
        a("Sofia", "combattante, course proche", .mid, 6, 60, .nearEvent, .firm, .runMartial, .none),
        a("Tom", "très motivé mais sans historique, genou fragile", .unknown, 6, 45, .fitness, .intense, .runStrength, .knee),
        a("Claire", "marathonienne en déplacement, sans matériel", .high, 3, 90, .nearEvent, .moderate, .runStrength, .noEquipment),
        a("Henri", "débute pour une course d'escaliers", .unknown, 3, 60, .farEvent, .gentle, .all, .stairs),
        a("Nadia", "confirmée, séances courtes, cours collectif", .high, 5, 30, .farEvent, .intense, .runMartial, .noEquipment),
        a("Lucas", "débutant trop ambitieux, genou fragile", .low, 2, 60, .nearEvent, .intense, .run, .knee),
        a("Julie", "confirmée, deux jours, escaliers", .high, 2, 45, .farEvent, .firm, .run, .stairs),
        a("Omar", "débutant, cours collectif, rien à la maison", .low, 3, 45, .fitness, .gentle, .runMartial, .noEquipment),
        a("Emma", "sans historique, course proche, fait de tout", .unknown, 5, 90, .nearEvent, .firm, .all, .knee),
        a("Paul", "régulier, séances courtes, genou fragile", .mid, 3, 30, .nearEvent, .gentle, .run, .knee),
        a("Lea", "débutante, renfo, escaliers", .low, 5, 60, .fitness, .moderate, .runStrength, .stairs),
        a("Hugo", "sans historique, deux jours, martial cross", .unknown, 2, 45, .nearEvent, .moderate, .runMartial, .none),
        a("Sarah", "confirmée, séances de 30 min", .high, 3, 30, .fitness, .firm, .runStrength, .none),
        a("Victor", "confirmé, gros volume, genou fragile", .high, 6, 90, .farEvent, .moderate, .run, .knee),
        a("Chloe", "débutante qui veut tout, intense", .low, 6, 90, .fitness, .intense, .all, .stairs),
        a("Karim", "régulier, deux longues séances, sans matériel", .mid, 2, 90, .farEvent, .gentle, .runStrength, .noEquipment),
        a("Anna", "régulière, intense, fait de tout", .mid, 5, 45, .farEvent, .intense, .all, .none),
        a("Leo", "sans historique, courses courtes, rien à la maison", .unknown, 6, 30, .fitness, .firm, .run, .noEquipment),
        a("Elise", "confirmée, en douceur, sans matériel", .high, 6, 60, .nearEvent, .gentle, .all, .noEquipment),
        a("Yann", "débutant, escaliers et martial cross", .low, 6, 90, .nearEvent, .firm, .runMartial, .stairs),
        a("Rose", "débutante intense, genou fragile", .low, 3, 30, .farEvent, .intense, .runMartial, .knee),
        a("Denise", "la cinquantaine, régulière, fait de tout", .mid, 5, 60, .farEvent, .firm, .all, .none, age: .fifties),
        a("Gerard", "plus de 60 ans, confirmé, renfo", .high, 5, 60, .fitness, .moderate, .runStrength, .none, age: .sixtyPlus),
        a("Alex", "régulier et motivé, course, renfo et martial cross", .mid, 5, 60, .farEvent, .firm, .all, .none),
    ]
}
