// RenfoBuilder.swift — séance de renfo en trois parties (#219). Fonctions pures, une règle = un test
// (RenfoBuilderTests). Valeurs de départ décidées dans #219 (18 et 22/12/2026) :
//
// Structure (séance normale, 30–35 min) : échauffement 5 × 40 s, Force (2 exercices, 3 séries, récup 75 s,
// double progression : 8 → 12 répétitions sur le cycle de 4 semaines, variante plus dure à chaque phase),
// WOD (pyramide chrono 5 tours 10-8-6-8-10, ou max de tours en 8 min), Finisher (max de tours en 4 min, si le
// temps le permet), retour au calme 4 × 40 s.
// Longueurs : courte ~20–25 min (Force 1 exercice, pas de Finisher), longue ~40–45 min (Force 3 exercices,
// Finisher), calme (forme nettement en baisse : Force légère, sans WOD). Même WOD dans toutes les longueurs.
// Semaine : 1 séance → normale ; 2 → normale puis longue ; 3 → courte, normale, longue. Semaine allégée :
// jamais de longue. Autre séance dure le même jour : courte. Forme du jour : frais → un cran plus long,
// en baisse → un cran plus court, nettement en baisse → calme.
// Rotation : deux WOD par zone (A et B) en alternance d'une semaine à l'autre ; le même revient toutes les
// deux semaines. Record battu → +1 répétition par tour la fois suivante ; pas battu, séance très dure ou
// forme en baisse → même cible ; après 3 montées, un exercice passe à sa variante plus dure et on repart de
// la base (nouveau record).
// Trop long pour la longueur choisie : le Finisher saute d'abord, puis un tour de WOD.

import Foundation

/// Record d'un WOD, gardé sur l'appareil (clé = `RenfoBlock.recordKey`).
struct RenfoRecord: Codable, Hashable {
    /// Pyramide chrono : meilleur temps.
    var bestSec: Int?
    /// Max de tours : meilleur nombre de tours (une partie de tour compte en fraction).
    var bestRounds: Double?
    /// Répétitions ajoutées par tour depuis la base.
    var increase = 0
    /// Variante : 0 = base ; chaque niveau rend un exercice plus dur.
    var level = 0
}

/// Résultat d'un WOD fait (chrono ou tours).
struct RenfoResult: Hashable {
    var sec: Int?
    var rounds: Double?
    /// Séance ressentie très dure ou douleur signalée : pas de montée.
    var hard = false
}

enum RenfoZone: String, Codable, Hashable {
    case lower, upper, full, core

    init(_ kind: SessionKind) {
        switch kind {
        case .strengthLower: self = .lower
        case .strengthUpper: self = .upper
        case .runnerCore: self = .core
        default: self = .full
        }
    }
}

// MARK: Longueur

extension RenfoLength {
    static let maxIncreasesBeforeVariant = 3

    /// Durée visée (minutes) : au-delà, on retire d'abord le Finisher, puis un tour de WOD.
    var targetMinutes: Int {
        switch self {
        case .short: return 25
        case .normal: return 35
        case .long: return 45
        case .calm: return 25
        }
    }

    /// Longueur prévue par le plan pour la `index`-ième séance renfo (0…) d'une semaine qui en compte `count`.
    static func planned(index: Int, count: Int, lighterWeek: Bool, hardSameDay: Bool) -> RenfoLength {
        if hardSameDay { return .short }
        let l: RenfoLength
        switch count {
        case ...1: l = .normal
        case 2: l = index % 2 == 0 ? .normal : .long
        default: l = [.short, .normal, .long][index % 3]
        }
        return lighterWeek && l == .long ? .normal : l
    }

    /// Forme du jour (#186) : frais → un cran plus long, en baisse → un cran plus court, nettement en baisse → calme.
    func adjusted(for state: RecoveryState) -> RenfoLength {
        switch (state, self) {
        case (_, .calm): return .calm
        case (.veryLow, _): return .calm
        case (.fresh, .short): return .normal
        case (.fresh, .normal): return .long
        case (.low, .long): return .normal
        case (.low, .normal): return .short
        default: return self
        }
    }
}

// MARK: Progression du WOD

enum RenfoProgress {
    /// Record après un WOD fait : meilleur résultat gardé ; record battu (ou première fois) → +1 répétition par
    /// tour la fois suivante, sauf séance très dure ou forme en baisse ; après 3 montées, variante plus dure et
    /// retour à la base (le record repart de zéro, le contenu a changé).
    static func after(_ record: RenfoRecord?, result: RenfoResult, format: RenfoFormat,
                      blocksIncrease: Bool = false) -> RenfoRecord {
        var r = record ?? RenfoRecord()
        let first = record == nil || (r.bestSec == nil && r.bestRounds == nil)
        let beaten: Bool
        switch format {
        case .amrap:
            let got = result.rounds ?? 0
            beaten = got > (r.bestRounds ?? -1)
            if beaten { r.bestRounds = got }
        default:
            let got = result.sec ?? Int.max
            beaten = result.sec != nil && got < (r.bestSec ?? Int.max)
            if beaten { r.bestSec = got }
        }
        // Première fois : le record est posé, on ne monte pas encore.
        guard beaten, !first, !result.hard, !blocksIncrease else { return r }
        r.increase += 1
        if r.increase >= RenfoLength.maxIncreasesBeforeVariant {
            r = RenfoRecord(bestSec: nil, bestRounds: nil, increase: 0, level: r.level + 1)
        }
        return r
    }
}

// MARK: Construction

struct RenfoBuilder {
    var zone: RenfoZone
    var length: RenfoLength
    /// Matériel disponible là où se fait la séance.
    var equipment: Set<Equipment> = []
    var sparedZones: Set<BodyZone> = []
    var goals: Set<StrengthGoal> = [.supportRunning]
    var weekIndex = 0
    var phase: TrainingPhase = .base
    /// Records des WOD, par clé.
    var records: [String: RenfoRecord] = [:]

    static let warmupSec = 40
    static let cooldownSec = 40
    static let forceRest = 75
    static let pyramid = [10, 8, 6, 8, 10]
    static let amrapSec = 8 * 60
    static let finisherSec = 4 * 60

    func build() -> RenfoSession {
        var blocks = [forceBlock()]
        if length != .calm {
            blocks.append(wodBlock())
            if length != .short { blocks.append(finisherBlock()) }
        }
        var s = RenfoSession(length: length, warmup: warmup(), blocks: blocks, cooldown: cooldown())
        trim(&s)
        return s
    }

    /// Trop long : le Finisher saute d'abord (sauf en longue, où il fait partie de la séance), puis un tour de WOD.
    private func trim(_ s: inout RenfoSession) {
        let limit = length.targetMinutes * 60
        if RenfoDuration.estimate(s) > limit, length != .long, let i = s.blocks.firstIndex(where: { $0.kind == .finisher }) {
            s.blocks.remove(at: i)
        }
        guard RenfoDuration.estimate(s) > limit, let w = s.blocks.firstIndex(where: { $0.kind == .wod }) else { return }
        var wod = s.blocks[w]
        switch wod.format {
        case .forTime:
            if var rr = wod.roundReps, rr.count > 3 {
                rr.removeLast()
                wod.roundReps = rr
                wod.detail = Self.forTimeDetail(rr)
            }
        case .amrap:
            if let cap = wod.capSec, cap > 6 * 60 {
                wod.capSec = cap - 2 * 60
                wod.detail = Self.amrapDetail(cap - 2 * 60)
            }
        case .sets:
            break
        }
        s.blocks[w] = wod
    }

    // MARK: Filtres

    private var kneeSpared: Bool { sparedZones.contains(.knee) }

    /// Exercice permis : genou ménagé = ni sauts ni fentes ; ischios = pas de Nordic ; épaule = pas de poussée
    /// au-dessus de la tête ni de dips ; poignet = pas de pompes ni de planche sur les mains.
    func allowed(_ name: String) -> Bool {
        let n = SessionBuilder.folded(name)
        if kneeSpared && SessionBuilder.isKneeLoading(name) { return false }
        if kneeSpared && (n.contains("bulgare") || n.contains("wall ball") || n.contains("skater")) { return false }
        if sparedZones.contains(.hamstring) && n.contains("nordic") { return false }
        if sparedZones.contains(.shoulder) && (n.contains("piquee") || n.contains("dessus de la tete") || n.contains("dips")) { return false }
        if sparedZones.contains(.wrist) && (n.contains("pompe") || n.contains("burpee") || n.contains("mountain")) { return false }
        return true
    }

    private func has(_ e: Equipment) -> Bool { equipment.contains(e) }
    private var weights: Bool { has(.dumbbells) || has(.kettlebell) }

    // MARK: Échauffement et retour au calme

    private func moves(_ names: [String], count: Int, sec: Int) -> [RenfoMove] {
        names.filter(allowed).prefix(count).map { RenfoMove(name: $0, durationSec: sec, animation: nil) }
    }

    func warmup() -> [RenfoMove] {
        let names: [String]
        switch zone {
        case .upper:
            names = ["Jumping jacks", "Rotations de bras", "Chat-vache", "Marche des mains", "Pompes inclinées",
                     "Rotations des épaules", "Montées de genoux"]
        case .full:
            names = ["Jumping jacks", "Squat lent avec pause", "Rotations de bras", "Marche des mains",
                     "Fente avec rotation du buste", "Rotations de hanches", "Chat-vache"]
        case .lower, .core:
            names = ["Montées de genoux", "Squat lent avec pause", "Fente avec rotation du buste", "Rotations de hanches",
                     "Pont fessier", "Talons-fesses", "Chat-vache", "Rotations de bras"]
        }
        switch length {
        case .short: return moves(names, count: 4, sec: Self.warmupSec)
        case .long: return moves(names, count: 6, sec: 45)
        default: return moves(names, count: 5, sec: Self.warmupSec)
        }
    }

    func cooldown() -> [RenfoMove] {
        let names: [String]
        switch zone {
        case .upper:
            names = ["Étirement des pectoraux au mur", "Étirement des épaules", "Posture de l'enfant", "Cobra",
                     "Étirement des triceps", "Chat-vache"]
        case .full:
            names = ["Étirement des quadriceps debout", "Étirement des ischios", "Étirement des pectoraux au mur",
                     "Posture de l'enfant", "Étirement du fessier", "Cobra"]
        case .lower, .core:
            names = ["Étirement des quadriceps debout", "Étirement des ischios", "Étirement du fessier",
                     "Étirement des fléchisseurs de hanche", "Étirement des mollets au mur", "Posture de l'enfant"]
        }
        switch length {
        case .short: return moves(names, count: 3, sec: Self.cooldownSec)
        case .long, .calm: return moves(names, count: 5, sec: 45)
        case .normal: return moves(names, count: 4, sec: Self.cooldownSec)
        }
    }

    // MARK: Force

    /// Exercices de Force par zone, de la base vers le plus dur ; chaque phase du plan décale d'un cran.
    func forcePool() -> [String] {
        let rdl = weights ? "Soulevé de terre roumain" : "Soulevé de terre roumain sur une jambe"
        let pull = has(.pullUpBar) ? "Tractions" : (has(.dumbbells) ? "Rowing haltères" : "Rowing inversé sous une table")
        let squat = weights ? "Squat goblet" : "Squat"
        let hardPhase = phase == .development || phase == .specific
        switch zone {
        case .lower:
            return hardPhase
                ? ["Squat bulgare", rdl, "Pont fessier sur une jambe", "Fentes arrière", squat]
                : [squat, rdl, "Pont fessier", "Fentes arrière", "Mollets debout"]
        case .upper:
            return hardPhase
                ? [phase == .specific ? "Pompes diamant" : "Pompes", pull, "Dips sur chaise", "Pompes piquées"]
                : ["Pompes", pull, "Pompes piquées", "Pompes inclinées"]
        case .full:
            return hardPhase ? ["Squat bulgare", "Pompes", pull, rdl] : [squat, "Pompes", pull, rdl]
        case .core:
            return [rdl, "Pont fessier", "Mollets debout", "Nordic curl", "Gainage planche"]
        }
    }

    func forceBlock() -> RenfoBlock {
        let count: Int
        switch length {
        case .short: count = 1
        case .long: count = 3
        default: count = 2
        }
        // Double progression (#48) sur le cycle de 4 semaines : 8, 10, 12 répétitions, puis semaine allégée à 8.
        let strength = goals.contains(.strength)
        let sets = strength ? 4 : 3
        let rest = strength ? 150 : Self.forceRest
        var reps = strength ? 5 : [8, 10, 12, 8][weekIndex % 4]
        if length == .calm { reps = max(5, reps - 2) }
        let names = forcePool().filter(allowed).prefix(count)
        let exercises = names.map { name -> Exercise in
            let timed = SessionBuilder.folded(name).contains("gainage")
            let r = SessionBuilder.folded(name).contains("nordic") ? 4 : reps
            return Self.ex(name, sets: length == .calm ? 2 : sets, reps: timed ? nil : r, sec: timed ? 40 : nil, rest: rest)
        }
        let s = length == .calm ? 2 : sets
        return RenfoBlock(kind: .force, format: .sets, detail: "Séries lourdes · \(s) séries · récup \(rest) s",
                          exercises: Array(exercises), roundReps: nil, capSec: nil, recordKey: nil, increase: nil)
    }

    // MARK: WOD

    struct WodTemplate {
        var id: String
        var format: RenfoFormat
        /// Exercice et facteur de répétitions (2 = compté par jambe ou très court, ex. mountain climbers).
        var moves: [(name: String, factor: Int)]
    }

    func wodTemplates() -> [WodTemplate] {
        let pull = has(.pullUpBar) ? "Tractions" : "Rowing inversé sous une table"
        switch zone {
        case .lower:
            return [WodTemplate(id: "lower-A", format: .forTime, moves: [("Squat sauté", 1), ("Fentes alternées", 1), ("Mountain climbers", 2)]),
                    WodTemplate(id: "lower-B", format: .amrap, moves: [("Squat", 15), ("Pont fessier", 15), ("Burpees", 6), ("Mountain climbers", 20)])]
        case .upper:
            return [WodTemplate(id: "upper-A", format: .forTime, moves: [("Pompes", 1), ("Burpees", 1), ("Mountain climbers", 2)]),
                    WodTemplate(id: "upper-B", format: .amrap, moves: [("Pompes", 10), (pull, 8), ("Mountain climbers", 20)])]
        case .full:
            return [WodTemplate(id: "full-A", format: .forTime, moves: [("Burpees", 1), ("Squat", 2), ("Pompes", 1)]),
                    WodTemplate(id: "full-B", format: .amrap, moves: [("Squat sauté", 10), ("Pompes", 10), ("Fentes alternées", 10), ("Mountain climbers", 20)])]
        case .core:
            return [WodTemplate(id: "core-A", format: .forTime, moves: [("Squat sauté", 1), ("Fentes alternées", 1), ("Jumping jacks", 2)]),
                    WodTemplate(id: "core-B", format: .amrap, moves: [("Pont fessier", 15), ("Mountain climbers", 20), ("Squat", 15)])]
        }
    }

    /// Variante plus dure d'un exercice de WOD (un niveau de plus = le premier exercice qui en a une).
    static let harder: [String: String] = [
        "Squat": "Squat sauté", "Squat sauté": "Fentes sautées", "Fentes alternées": "Fentes sautées",
        "Pompes": "Pompes diamant", "Burpees": "Burpees avec pompe", "Pont fessier": "Pont fessier sur une jambe",
        "Mountain climbers": "Mountain climbers croisés", "Jumping jacks": "Skater jumps",
        "Rowing inversé sous une table": "Rowing inversé pieds surélevés", "Tractions": "Tractions lestées"
    ]

    /// Remplaçants d'un exercice interdit par une zone à ménager, dans cet ordre.
    static let safeFallbacks = ["Pont fessier", "Superman", "Pompes inclinées", "Mountain climbers", "Crunch"]

    func wodBlock() -> RenfoBlock {
        let templates = wodTemplates()
        let t = templates[weekIndex % templates.count]
        let record = records[t.id]
        let level = record?.level ?? 0
        let increase = record?.increase ?? 0
        // Variante : à chaque niveau, un exercice de plus passe à sa version plus dure (s'il en a une permise).
        var names = t.moves.map(\.name)
        var upgraded = 0
        for i in names.indices where upgraded < level {
            if let h = Self.harder[names[i]], allowed(h) { names[i] = h; upgraded += 1 }
        }
        // Zones à ménager : remplaçants sûrs, sans doublon.
        for i in names.indices where !allowed(names[i]) {
            let current = names
            if let safe = Self.safeFallbacks.first(where: { allowed($0) && !current.contains($0) }) { names[i] = safe }
        }
        let key = level > 0 ? "\(t.id)-L\(level)" : t.id
        switch t.format {
        case .forTime:
            let scheme = Self.pyramid.map { $0 + increase }
            let rr = scheme.map { base in t.moves.indices.map { base * t.moves[$0].factor } }
            let exercises = names.map { Self.ex($0) }
            return RenfoBlock(kind: .wod, format: .forTime, detail: Self.forTimeDetail(rr), exercises: exercises,
                              roundReps: rr, capSec: nil, recordKey: key, increase: increase)
        default:
            let exercises = names.indices.map { i in Self.ex(names[i], reps: t.moves[i].factor + increase * (t.moves[i].factor >= 15 ? 2 : 1)) }
            return RenfoBlock(kind: .wod, format: .amrap, detail: Self.amrapDetail(Self.amrapSec), exercises: exercises,
                              roundReps: nil, capSec: Self.amrapSec, recordKey: key, increase: increase)
        }
    }

    static func forTimeDetail(_ rr: [[Int]]) -> String {
        let firsts = rr.compactMap(\.first).map(String.init).joined(separator: "-")
        return "Circuit chrono · \(rr.count) tours · \(firsts)"
    }

    static func amrapDetail(_ sec: Int) -> String { "Le plus de tours possible en \(sec / 60) min" }

    // MARK: Finisher

    func finisherBlock() -> RenfoBlock {
        let pool: [(String, Int)]
        switch zone {
        case .lower: pool = [("Squat", 15), ("Mountain climbers", 20), ("Pont fessier", 15), ("Superman", 12)]
        case .upper: pool = [("Pompes", 8), ("Mountain climbers", 20), ("Superman", 12), ("Crunch", 15)]
        case .full: pool = [("Burpees", 5), ("Squat", 10), ("Mountain climbers", 20), ("Crunch", 15)]
        case .core: pool = [("Mountain climbers", 20), ("Pont fessier", 15), ("Crunch", 15), ("Superman", 12)]
        }
        let inWod = Set(wodBlock().exercises.map(\.name))
        let picked = pool.filter { allowed($0.0) && !inWod.contains($0.0) }.prefix(2)
        let chosen = picked.count == 2 ? Array(picked) : Array(pool.filter { allowed($0.0) }.prefix(2))
        return RenfoBlock(kind: .finisher, format: .amrap, detail: Self.amrapDetail(Self.finisherSec),
                          exercises: chosen.map { Self.ex($0.0, reps: $0.1) }, roundReps: nil,
                          capSec: Self.finisherSec, recordKey: nil, increase: nil)
    }

    // MARK: Aide

    static func ex(_ name: String, sets: Int? = nil, reps: Int? = nil, sec: Int? = nil, rest: Int? = nil) -> Exercise {
        Exercise(name: name, sets: sets, reps: reps, durationSec: sec, weightKg: nil, restSec: rest, notes: nil,
                 instructions: nil, mistakes: nil, animation: nil, videoURL: nil, noEquipment: nil)
    }
}
