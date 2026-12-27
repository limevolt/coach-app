// PlanModels.swift
// ⚠️ Ce fichier doit appartenir AUX DEUX cibles (iPhone + montre).

import Foundation

// MARK: - Plan d'entraînement (JSON créé par le coach de l'app ou importé)

struct TrainingPlan: Codable, Equatable {
    var schemaVersion: Int
    var planId: String
    var version: Int
    var title: String
    var notes: String?
    var goals: [PlanGoal]?
    /// Courses officielles en plus de l'objectif (#177).
    var races: [PlanRace]? = nil
    var sessions: [PlannedSession]
}

/// Une course officielle en plus de l'objectif (#177) : elle a une date, mais le plan ne la vise pas.
struct PlanRace: Codable, Hashable, Identifiable {
    var id: String
    var date: String          // "AAAA-MM-JJ"
    var km: Double
    /// « flat », « hilly », « mountain ».
    var relief: String?
    /// Courue pour le plaisir, sans forcer.
    var relaxed = false
    /// Après l'objectif : le prochain à préparer.
    var isNextGoal = false

    static let halfKm = 21.0, marathonKm = 42.0

    /// « 10 km », « Semi », « Marathon »
    var title: String {
        if (21...21.2).contains(km) { return "Semi" }
        if (42...42.3).contains(km) { return "Marathon" }
        return km.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR"))) + " km"
    }
}

extension PlanRace {
    /// Lecture tolérante : un plan importé peut ne donner que l'essentiel ; une distance impossible est refusée.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date)
        km = try c.decode(Double.self, forKey: .km)
        guard km > 0, km <= 300 else {
            throw DecodingError.dataCorruptedError(forKey: .km, in: c, debugDescription: "Distance impossible")
        }
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? "course-\(date)"
        relief = try? c.decodeIfPresent(String.self, forKey: .relief)
        relaxed = (try? c.decodeIfPresent(Bool.self, forKey: .relaxed)) ?? false
        isNextGoal = (try? c.decodeIfPresent(Bool.self, forKey: .isNextGoal)) ?? false
    }

    /// Une course illisible est laissée de côté, pas les autres ni le plan.
    struct Lossy: Decodable {
        let race: PlanRace?
        init(from decoder: Decoder) throws { race = try? PlanRace(from: decoder) }
    }
}

extension TrainingPlan {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        planId = try c.decode(String.self, forKey: .planId)
        version = try c.decode(Int.self, forKey: .version)
        title = try c.decode(String.self, forKey: .title)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        goals = try c.decodeIfPresent([PlanGoal].self, forKey: .goals)
        races = (try? c.decodeIfPresent([PlanRace.Lossy].self, forKey: .races))?.compactMap(\.race)
        sessions = try c.decode([PlannedSession].self, forKey: .sessions)
    }
}

struct PlanGoal: Codable, Hashable, Identifiable {
    var id: String
    var title: String         // ex. "10 km en moins de 60 min"
    var date: String          // échéance "AAAA-MM-JJ"
    var baseline: String?     // point de départ, ex. "10 km en 66 min"
    var current: String?      // dernier niveau estimé
    var target: String?       // ex. "< 60:00"
    var progress: Double?     // 0...1
}

enum SessionType: String, Codable, Hashable {
    case run
    case strength
    case circuit
}

struct PlannedSession: Codable, Identifiable, Hashable {
    var id: String
    var date: String          // "AAAA-MM-JJ"
    var time: String?         // "HH:mm" (07:00 par défaut)
    var type: SessionType
    var title: String
    var notes: String?
    var run: RunWorkout?
    var strength: StrengthWorkout?
    var circuit: CircuitWorkout?
    /// "none" = séance faite sans matériel (à la maison). Réglable depuis l'app.
    var equipment: String?
    /// Rempli par l'app quand la séance est déplacée : date prévue à l'origine.
    var originalDate: String?
    /// Rempli par l'app quand la séance en remplace une autre : titre de la séance remplacée.
    var replaces: String?
    /// Rempli par le coach adaptatif (#44) : pourquoi la séance a changé (« Allégée par le coach (squash la veille) »).
    var coachNote: String?
    /// Rempli par l'app : durée choisie dans « Adapter » (15, 30, 45 ou 60 min, #1).
    var targetMinutes: Int?
    /// Séance test (#168, lot 3) : « run3k » = 3 km chronométré après l'échauffement. Absent : séance normale.
    var test: String?
    /// Renfo en trois parties (#219) : échauffement, blocs Force / WOD / Finisher, retour au calme.
    /// Absent : renfo classique (`strength`).
    var renfo: RenfoSession?
}

// MARK: Course

struct RunWorkout: Codable, Hashable {
    var location: String?     // "outdoor" (défaut) | "indoor"
    var warmup: RunStep?
    var blocks: [RunBlock]
    var cooldown: RunStep?
}

struct RunBlock: Codable, Hashable {
    var iterations: Int
    var steps: [RunStep]
}

struct RunStep: Codable, Hashable {
    var purpose: String?      // "work" | "recovery" (dans les blocs)
    var goal: StepGoal
    var alert: StepAlert?
}

struct StepGoal: Codable, Hashable {
    var type: String          // "time" | "distance" | "open"
    var value: Double?
    var unit: String?         // "s" | "min" | "m" | "km"
}

struct StepAlert: Codable, Hashable {
    var type: String          // "hrZone" | "pace"
    var zone: Int?            // 1...5 pour hrZone
    var min: String?          // allure la plus rapide, ex. "4:50" (min/km)
    var max: String?          // allure la plus lente, ex. "5:10"
}

// MARK: Renfo classique (séries / répétitions)

struct StrengthWorkout: Codable, Hashable {
    var exercises: [Exercise]
}

struct Exercise: Codable, Hashable {
    var name: String
    var sets: Int?            // séries (renfo classique)
    var reps: Int?
    var durationSec: Int?     // exercice chronométré (ou durée d'effort spécifique en circuit)
    var weightKg: Double?
    var restSec: Int?
    var notes: String?
    var instructions: [String]?   // consignes pas à pas, affichées sur la montre
    var mistakes: [String]?       // erreurs à éviter
    var animation: String?        // animation intégrée (ex. "squat"), sinon devinée d'après le nom
    var videoURL: String?         // démo (YouTube, fichier iCloud, vidéo IA…)
    var noEquipment: ExerciseAlternative?  // variante sans matériel (à la maison)
    /// Rempli par l'app : cet exercice est la variante sans matériel d'un exercice avec matériel.
    /// Il ne reprend alors jamais l'animation ni les consignes de la version avec matériel.
    var homeVariant: Bool?
    /// Circuit (#157) : contenu de cet atelier tour après tour (le 1er au tour 1, le 2e au tour 2…), repris
    /// en boucle s'il y a plus de tours. Les champs absents (séries, durée, repos) reprennent ceux de l'exercice.
    /// Absent : le même exercice à chaque tour.
    var perRound: [Exercise]?
    /// Atelier cardio de course (#223) : vitesse à tenir, en km/h (tapis ou course dehors).
    var targetSpeedKmh: Double?
    /// Atelier cardio au rameur (#223) : puissance à tenir, en watts.
    var targetWatts: Int?
}

/// Variante d'un exercice sans matériel. Les champs absents reprennent ceux de l'exercice d'origine.
struct ExerciseAlternative: Codable, Hashable {
    var name: String
    var sets: Int?
    var reps: Int?
    var durationSec: Int?
    var restSec: Int?
    var notes: String?
    var instructions: [String]?
    var animation: String?
    /// Variante qui reste de la course (course dehors au lieu du tapis, #223) : vitesse à tenir, en km/h.
    var targetSpeedKmh: Double?
}

// MARK: Circuit / Tabata (enchaîné automatiquement)

struct CircuitWorkout: Codable, Hashable {
    var rounds: Int           // nombre de tours
    var workSec: Int          // effort par exercice
    var restSec: Int          // repos entre deux exercices
    var roundRestSec: Int?    // repos entre deux tours (défaut = restSec)
    var prepareSec: Int?      // compte à rebours de départ (5 s minimum, 5 s par défaut)
    var exercises: [Exercise]
}

// MARK: - Anciens minuteurs libres (#285) : plus d'écran, mais leur fichier reste dans la sauvegarde

struct TimerSegment: Codable, Hashable, Identifiable {
    var id: UUID
    var kind: String          // "work" | "rest"
    var seconds: Int
    var label: String?

    init(id: UUID = UUID(), kind: String, seconds: Int, label: String? = nil) {
        self.id = id
        self.kind = kind
        self.seconds = seconds
        self.label = label
    }
}

struct IntervalTemplate: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String
    var activity: String      // "hiit" | "run" | "strength" | "other"
    var repeats: Int          // la séquence est répétée N fois
    var segments: [TimerSegment]

    init(id: UUID = UUID(), name: String, activity: String, repeats: Int, segments: [TimerSegment]) {
        self.id = id
        self.name = name
        self.activity = activity
        self.repeats = repeats
        self.segments = segments
    }
}

// MARK: - Journal (ce que tu as réellement fait)

struct SetLog: Codable, Hashable {
    var exercise: String
    var setNumber: Int
    var reps: Int?
    var durationSec: Int?
    var weightKg: Double?
}

struct SessionLog: Codable, Identifiable, Hashable {
    var id: UUID
    var sessionId: String
    var completedAt: Date
    var rpe: Int?
    var note: String?
    var sets: [SetLog]?
    var title: String?
    var kind: String?         // nil = séance du plan, "libre" = ancien minuteur libre, `replacedKind` = voir ci-dessous
    /// Retour d'une séance dont l'activité était en fait un autre sport (« C'était quoi ? », #221) : il ne rend plus
    /// la séance faite, mais il est gardé (la douleur notée compte toujours, et on peut revenir en arrière).
    static let replacedKind = "remplacee"
    /// Plan réinitialisé : le journal reste dans l'historique mais n'est plus relié à une séance.
    var archivedAt: Date? = nil
    /// Retour rapide après séance (#44, B2).
    var pain: SessionPain? = nil
    /// Séance raccourcie : part faite (0,25 / 0,5 / 0,75).
    var doneFraction: Double? = nil
    var fatigued: Bool? = nil
    /// « Je l'ai faite » : noté après coup, `completedAt` n'est pas l'heure réelle (#236). nil = heure réelle.
    var declared: Bool? = nil
    /// Renfo (#219) : résultats chronométrés du WOD et du finisher, pour les records.
    var chrono: [ChronoResult]? = nil
}

/// Douleur signalée après une séance : zone (`BodyZone`, ou « other ») et gêne légère ou douleur marquée.
struct SessionPain: Codable, Hashable {
    var zone: String
    var marked: Bool
}

// MARK: - Encodage

enum Coding {
    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }
    static var compactEncoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }
}

// MARK: - Dates

enum PlanDate {
    /// "AAAA-MM-JJ" (+ "HH:mm" facultatif) -> composants
    static func components(_ date: String, time: String? = nil) -> DateComponents? {
        let d = date.split(separator: "-").compactMap { Int($0) }
        guard d.count == 3 else { return nil }
        let t = (time ?? "07:00").split(separator: ":").compactMap { Int($0) }
        var c = DateComponents()
        c.year = d[0]; c.month = d[1]; c.day = d[2]
        c.hour = t.first ?? 7
        c.minute = t.count > 1 ? t[1] : 0
        return c
    }

    static func date(_ date: String) -> Date? {
        components(date, time: "00:00").flatMap { Calendar.current.date(from: $0) }
    }

    /// "2026-11-17" -> "mardi 17 nov."
    static func label(_ date: String) -> String {
        self.date(date)?.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)) ?? date
    }
}

extension PlannedSession {
    /// Titre sans accents ni majuscules, pour reconnaître un genre de séance.
    private var foldedTitle: String {
        title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
    }

    /// Escaliers = course dont le titre parle d'escaliers (#73), mais pas « Côtes ou escaliers ».
    var isStairs: Bool {
        type == .run && foldedTitle.contains(anyOf: ["escalier", "stair"]) && !isHillsOrStairs
    }

    /// Des escaliers faits avec une autre app peuvent être cette séance (#221).
    var acceptsStairs: Bool { isStairs || isHillsOrStairs }

    /// « Côtes ou escaliers » du coach : des côtes quand on n'a pas d'escalier (CoachModules).
    var isHillsOrStairs: Bool {
        type == .run && foldedTitle.contains(anyOf: ["escalier", "stair"]) && foldedTitle.contains(anyOf: ["cote", "hill"])
    }

    /// Séance de côtes (« Côtes 8 × 1 min », plan importé) sans escaliers dans le titre : pas une course
    /// classique, même si l'app la range sous « Course » (#160). Mots entiers.
    var isHills: Bool {
        // « à côté » n'est pas une côte, mais « La côte » en est une (relecture).
        type == .run && foldedTitle.lowercased()
            .range(of: "(?<!\\ba )\\b(cotes?|hills?)\\b", options: .regularExpression) != nil
    }
}

extension String {
    func contains(anyOf words: [String]) -> Bool { words.contains { self.contains($0) } }

    /// Termine une phrase par un point, sans doubler celui d'une abréviation (« 25 nov. »).
    var endingSentence: String { hasSuffix(".") ? self : self + "." }
}

extension PlannedSession {
    var dateComponents: DateComponents? { PlanDate.components(date, time: time) }

    var startDate: Date? {
        dateComponents.flatMap { Calendar.current.date(from: $0) }
    }

    var dayStart: Date? {
        startDate.map { Calendar.current.startOfDay(for: $0) }
    }

    var dateLabel: String {
        guard let d = startDate else { return date }
        return d.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    /// « Aujourd'hui », « Demain » ou « jeu. 19 nov. »
    var shortDayLabel: String {
        guard let d = startDate else { return date }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Aujourd'hui" }
        if cal.isDateInTomorrow(d) { return "Demain" }
        if cal.isDateInYesterday(d) { return "Hier" }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    var typeLabel: String {
        switch type {
        case .run: return "Course"
        case .strength: return "Renfo"
        case .circuit: return "Circuit"
        }
    }

    var withoutEquipment: Bool { equipment == "none" }

    /// Ce qui a été modifié dans l'app (déplacement, remplacement), sinon nil.
    var changeLabel: String? {
        var parts: [String] = coachNote.map { [$0] } ?? []
        if let replaces { parts.append("Remplace « \(replaces) »") }
        if let originalDate, originalDate != date { parts.append("Déplacée (prévue \(PlanDate.label(originalDate)))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension PlanGoal {
    var deadline: Date? { PlanDate.date(date) }

    var daysLeft: Int? {
        guard let deadline else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: deadline).day
    }

    /// Départ, actuel et cible à afficher : une valeur vide ou faite d'espaces ne compte pas.
    var shownBaseline: String? { Self.filled(baseline) }
    var shownCurrent: String? { Self.filled(current) }
    var shownTarget: String? { Self.filled(target) }

    /// Quelque chose à montrer en plus du nom et de l'échéance (progression, départ, actuel, cible) :
    /// sinon la ligne « Objectif » de l'accueil ne se déplie pas (#109).
    var hasDetails: Bool {
        progress != nil || shownBaseline != nil || shownCurrent != nil || shownTarget != nil
    }

    private static func filled(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

enum Pace {
    /// "4:50" (min/km) -> mètres par seconde
    static func metersPerSecond(_ s: String) -> Double? {
        let p = s.split(separator: ":").compactMap { Double($0) }
        guard p.count == 2 else { return nil }
        let secPerKm = p[0] * 60 + p[1]
        guard secPerKm > 0 else { return nil }
        return 1000 / secPerKm
    }
}

enum Durations {
    /// 45 -> "45 s", 120 -> "2 min", 90 -> "1 min 30"
    static func label(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) s" }
        let m = seconds / 60, s = seconds % 60
        return s == 0 ? "\(m) min" : String(format: "%d min %02d", m, s)
    }
}

// MARK: - Validation

extension TrainingPlan {
    func validationErrors() -> [String] {
        var errors: [String] = []
        if schemaVersion != 1 { errors.append("schemaVersion \(schemaVersion) non supporté (attendu : 1).") }
        if sessions.isEmpty { errors.append("Le plan ne contient aucune séance.") }
        var seen = Set<String>()
        for s in sessions {
            if !seen.insert(s.id).inserted { errors.append("Identifiant en double : \(s.id)") }
            if s.dateComponents == nil { errors.append("\(s.id) : date invalide « \(s.date) »") }
            switch s.type {
            case .run where s.run == nil:
                errors.append("\(s.id) : séance de course sans bloc « run »")
            case .strength where s.strength == nil:
                errors.append("\(s.id) : séance de renfo sans bloc « strength »")
            case .circuit where s.circuit == nil:
                errors.append("\(s.id) : circuit sans bloc « circuit »")
            default:
                break
            }
            if let c = s.circuit, (c.rounds < 1 || c.workSec < 1 || c.exercises.isEmpty) {
                errors.append("\(s.id) : circuit incomplet (tours, effort et exercices requis)")
            }
        }
        for g in goals ?? [] where g.deadline == nil {
            errors.append("Objectif \(g.id) : date invalide « \(g.date) »")
        }
        return errors
    }
}

// MARK: - Libellés

extension Double {
    var clean: String { formatted(.number.precision(.fractionLength(0...2))) }
}

extension StepGoal {
    var label: String {
        let v = (value ?? 0).clean
        switch type {
        case "time": return unit == "s" ? "\(v) s" : "\(v) min"
        case "distance": return unit == "km" ? "\(v) km" : "\(v) m"
        default: return "libre"
        }
    }
}

extension StepAlert {
    var label: String {
        switch type {
        case "hrZone": return "zone FC \(zone ?? 0)"
        case "pace": return "allure \(min ?? "?")–\(max ?? "?")/km"
        default: return type
        }
    }
}

extension RunStep {
    var label: String {
        var parts = [goal.label]
        if let alert { parts.append(alert.label) }
        return parts.joined(separator: " · ")
    }
}

extension Exercise {
    var setCount: Int { Swift.max(1, sets ?? 1) }

    var targetLabel: String {
        var s = "\(setCount) × "
        if let reps { s += "\(reps) reps" }
        else if let durationSec { s += "\(durationSec) s" }
        else { s += "?" }
        if let weightKg, weightKg > 0 { s += " à \(weightKg.clean) kg" }
        if let restSec { s += " · repos \(restSec) s" }
        return s
    }

    /// Vitesse plausible (km/h) : une valeur non finie, nulle ou énorme d'un plan importé est ignorée.
    static let speedRange: Range<Double> = 0.1..<100
    /// Puissance plausible (W), même règle.
    static let wattsRange: Range<Int> = 1..<2000

    /// Cible de l'atelier cardio (#223) : « 10,5 km/h » (course) ou « 140 W » (rameur), sinon nil.
    var cardioTarget: String? {
        if let targetSpeedKmh, let label = Self.speedLabel(targetSpeedKmh) { return label }
        if let targetWatts, Self.wattsRange.contains(targetWatts) { return "\(targetWatts) W" }
        return nil
    }

    /// 10.5 → « 10,5 km/h », 11 → « 11 km/h » ; nil hors de `speedRange` (jamais de plantage à l'arrondi).
    static func speedLabel(_ kmh: Double) -> String? {
        guard kmh.isFinite, speedRange.contains(kmh) else { return nil }
        let tenths = Int((kmh * 10).rounded())
        let text = tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10),\(tenths % 10)"
        return text + " km/h"
    }

    /// Nom affiché pendant la séance guidée : « Tapis de course · 11 km/h ».
    var guidedTitle: String { cardioTarget.map { "\(name) · \($0)" } ?? name }

    var video: URL? {
        guard let videoURL, let url = URL(string: videoURL), url.scheme != nil else { return nil }
        return url
    }
}

extension Exercise {
    /// Ce qu'il faut faire à ce tour du circuit (1 = premier tour), d'après `perRound` (#157).
    func forRound(_ round: Int) -> Exercise {
        guard let list = perRound, !list.isEmpty else { return self }
        var e = list[(Swift.max(1, round) - 1) % list.count]
        e.sets = e.sets ?? sets
        if e.reps == nil && e.durationSec == nil {
            e.reps = reps
            e.durationSec = durationSec
        }
        e.restSec = e.restSec ?? restSec
        e.perRound = nil
        return e
    }
}

extension CircuitWorkout {
    /// Repos après cet exercice, dans le tour (#49) : le sien, sinon le repos commun. 0 : on enchaîne.
    func rest(after e: Exercise) -> Int { Swift.max(0, e.restSec ?? restSec) }

    /// Des exercices ont leur propre repos (#49) : le repos commun ne dit pas tout.
    var hasOwnRests: Bool {
        guard rounds > 0, exercises.count > 1 else { return false }
        return (1...rounds).contains { r in exercises(round: r).dropLast().contains { rest(after: $0) != restSec } }
    }

    /// Exercices de ce tour (1 = premier tour) : le contenu peut changer d'un tour à l'autre (#157).
    func exercises(round: Int) -> [Exercise] {
        exercises.map { $0.forRound(round) }
    }

    /// Au moins un atelier change de contenu d'un tour à l'autre.
    var variesByRound: Bool {
        rounds > 1 && (2...rounds).contains { r in exercises(round: r).map(\.name) != exercises(round: 1).map(\.name) }
    }

    var summary: String {
        let roundRest = roundRestSec.map { " · \($0) s entre les tours" } ?? ""
        if hasOwnRests { return "\(rounds) tours de \(Durations.label(roundSeconds))\(roundRest)" }
        return "\(rounds) tours · \(workSec) s effort / \(restSec) s repos\(roundRest)"
    }

    /// Durée d'un tour : efforts + repos entre les exercices.
    func roundSeconds(round: Int) -> Int {
        let list = exercises(round: round)
        return list.reduce(0) { $0 + ($1.durationSec ?? workSec) } + list.dropLast().reduce(0) { $0 + rest(after: $1) }
    }

    /// Durée du premier tour.
    var roundSeconds: Int { roundSeconds(round: 1) }

    /// Durée de l'effort, sans le compte à rebours de départ (affichée en minutes rondes).
    var workoutSeconds: Int {
        guard rounds > 0 else { return 0 }
        return (1...rounds).reduce(0) { $0 + roundSeconds(round: $1) } + (roundRestSec ?? restSec) * (rounds - 1)
    }

    var totalSeconds: Int {
        Swift.max(prepareSec ?? 5, 5) + workoutSeconds
    }
}
