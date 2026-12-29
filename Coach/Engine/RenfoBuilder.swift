// RenfoBuilder.swift — séance de renfo en trois parties (#219). Fonctions pures, une règle = un test
// (RenfoBuilderTests). Valeurs de départ décidées dans #219 (18 et 22/12/2026) :
//
// Structure (séance normale, 30–35 min) : échauffement 5 × 40 s, Force (2 exercices, 3 séries, récup 75 s,
// double progression : 8 → 12 répétitions sur le cycle de 4 semaines, variante plus dure à chaque phase),
// WOD (pyramide chrono 5 tours 10-8-6-8-10, ou max de tours en 12 min), Finisher (max de tours en 4 min,
// 6 min en longue, si le temps le permet), retour au calme 4 × 40 s.
// Longueurs : courte ~20–25 min (Force 1 exercice, pas de Finisher), longue ~40–45 min (Force 3 exercices,
// Finisher), calme (forme nettement en baisse : Force légère, sans WOD). Même WOD dans toutes les longueurs.
// Semaine : 1 séance → normale ; 2 → normale puis longue ; 3 → courte, normale, longue. Semaine allégée :
// jamais de longue. Autre séance dure le même jour : courte. Forme du jour : frais → un cran plus long,
// en baisse → un cran plus court, nettement en baisse → calme.
// Rotation : deux WOD par zone (A et B) en alternance d'une semaine et d'une séance à l'autre. Record battu
// (ou, après une montée, ancien temps + 5 % tenu) → +1 répétition par tour la fois suivante ; pas réussi,
// séance très dure ou forme en baisse → même cible ; après 3 montées, un exercice passe à sa variante plus
// dure et on repart de la base (nouveau record). Le record ne compare que des WOD identiques.
// Trop long pour la longueur choisie : le Finisher saute d'abord, puis une série de Force, puis un exercice de
// Force ; jamais le WOD.
// Relecture entraîneur du 22/12/2026 : WOD de 12 min en max de tours, au plus un exercice explosif par WOD,
// socle coureur sans saut, Force sur une jambe sans charge, zones à ménager étendues (mollet, cheville, dos…).

import Foundation

/// Suivi d'un WOD, gardé sur l'appareil par modèle de WOD (`RenfoBuilder.WodTemplate.id`, ex. « lower-A »).
/// Le meilleur résultat ne vaut que pour le contenu exact (`key` = `RenfoBlock.recordKey`) : dès que les
/// répétitions montent ou qu'un exercice change, un nouveau record commence.
struct RenfoRecord: Codable, Hashable {
    /// Contenu auquel se rapporte le meilleur résultat.
    var key: String?
    /// Pyramide chrono : meilleur temps.
    var bestSec: Int?
    /// Max de tours : meilleur nombre de tours (une partie de tour compte en fraction) et répétitions totales.
    var bestRounds: Double?
    var bestReps: Int?
    /// Après une montée : temps à ne pas dépasser (ancien record + 5 %) ou répétitions à atteindre (ancien total).
    var targetSec: Int?
    var targetReps: Int?
    /// Répétitions ajoutées par tour depuis la base.
    var increase = 0
    /// Variante : 0 = base ; chaque niveau rend un exercice plus dur.
    var level = 0
    /// Dernière fois : réussi, mais les répétitions n'ont pas monté, pour cette raison (#169).
    var held: RenfoHold?

    init(key: String? = nil, bestSec: Int? = nil, bestRounds: Double? = nil, bestReps: Int? = nil,
         targetSec: Int? = nil, targetReps: Int? = nil, increase: Int = 0, level: Int = 0, held: RenfoHold? = nil) {
        self.key = key
        self.bestSec = bestSec
        self.bestRounds = bestRounds
        self.bestReps = bestReps
        self.targetSec = targetSec
        self.targetReps = targetReps
        self.increase = increase
        self.level = level
        self.held = held
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decodeIfPresent(String.self, forKey: .key)
        bestSec = try c.decodeIfPresent(Int.self, forKey: .bestSec)
        bestRounds = try c.decodeIfPresent(Double.self, forKey: .bestRounds)
        bestReps = try c.decodeIfPresent(Int.self, forKey: .bestReps)
        targetSec = try c.decodeIfPresent(Int.self, forKey: .targetSec)
        targetReps = try c.decodeIfPresent(Int.self, forKey: .targetReps)
        increase = try c.decode(Int.self, forKey: .increase)
        level = try c.decode(Int.self, forKey: .level)
        // Raison d'une version plus récente : ignorée, jamais au prix du record.
        held = try? c.decodeIfPresent(RenfoHold.self, forKey: .held)
    }
}

/// Pourquoi un WOD réussi ne fait pas monter les répétitions.
enum RenfoHold: String, Codable, Hashable {
    case effortMax, effortTwice, tired, pain, recovery
    /// Mêmes freins que les intervalles et le circuit : douleur des 14 derniers jours, charge ou fatigue, semaine légère.
    case recentPain, load, lighterWeek

    var label: String {
        switch self {
        case .effortMax: return "effort 10"
        case .effortTwice: return "effort 9 ou plus deux fois de suite"
        case .tired: return "fatigue notée"
        case .pain: return "douleur notée"
        case .recovery: return "récupération en baisse"
        case .recentPain: return "douleur récente"
        case .load: return "fatigue ou charge élevée"
        case .lighterWeek: return "semaine allégée"
        }
    }
}

/// Résultat d'un WOD fait (chrono, ou tours et répétitions).
struct RenfoResult: Hashable {
    var sec: Int?
    var rounds: Double?
    /// Max de tours : répétitions faites en tout (sinon déduites des tours).
    var reps: Int?
    /// Séance ressentie très dure ou douleur signalée : pas de montée.
    var hard = false
    /// Ce qui empêche la montée quand `hard` est vrai.
    var hold: RenfoHold?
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
    /// Durée visée (minutes) : au-delà, on retire d'abord le Finisher, puis un tour de WOD.
    var targetMinutes: Int {
        switch self {
        case .short: return 25
        case .normal: return 35
        case .long: return 45
        case .calm: return 20
        }
    }

    /// Longueur prévue par le plan pour la `index`-ième séance renfo (0…) d'une semaine qui en compte `count`.
    static func planned(index: Int, count: Int, lighterWeek: Bool, hardSameDay: Bool) -> RenfoLength {
        let i = abs(index)
        let l: RenfoLength
        switch count {
        case ...1: l = .normal
        case 2: l = i % 2 == 0 ? .normal : .long
        default: l = [.short, .normal, .long][i % 3]
        }
        return l.capped(lighterWeek: lighterWeek, hardSameDay: hardSameDay)
    }

    /// Longueur pour une durée choisie (« Adapter › durée », séance ajoutée) : jusqu'à 25 min courte, jusqu'à
    /// 35 min normale, au-delà longue.
    static func forMinutes(_ minutes: Int) -> RenfoLength {
        minutes <= 25 ? .short : (minutes <= 35 ? .normal : .long)
    }

    /// Plafond de la semaine : semaine allégée = jamais de longue ; autre séance dure le même jour = courte.
    func capped(lighterWeek: Bool, hardSameDay: Bool) -> RenfoLength {
        if self == .calm { return .calm }
        if hardSameDay { return .short }
        return lighterWeek && self == .long ? .normal : self
    }

    /// Forme du jour (#186) : frais → un cran plus long, en baisse → un cran plus court, nettement en baisse
    /// → calme. Le plafond de la semaine reste respecté.
    func adjusted(for state: RecoveryState, lighterWeek: Bool = false, hardSameDay: Bool = false) -> RenfoLength {
        let l: RenfoLength
        switch (state, self) {
        case (_, .calm), (.veryLow, _): l = .calm
        case (.fresh, .short): l = .normal
        case (.fresh, .normal): l = .long
        case (.low, .long): l = .normal
        case (.low, .normal): l = .short
        default: l = self
        }
        return l.capped(lighterWeek: lighterWeek, hardSameDay: hardSameDay)
    }
}

// MARK: Progression du WOD

enum RenfoProgress {
    static let maxIncreasesBeforeVariant = 3
    /// À répétitions augmentées, finir à moins de 5 % de l'ancien record compte comme réussi.
    static let targetSlack = 1.05

    /// Suivi après un WOD fait.
    /// - Même contenu que le record : réussi si le record est battu.
    /// - Contenu nouveau après une montée : réussi si la cible est tenue (ancien temps + 5 %, ou autant de
    ///   répétitions qu'avant) ; le résultat devient le record de ce contenu.
    /// - Première fois : le record est posé, sans montée.
    /// Réussi, sans séance très dure ni forme en baisse → +1 répétition par tour la fois suivante ; après 3
    /// montées, variante plus dure et retour à la base (nouveau record).
    static func after(_ record: RenfoRecord?, block: RenfoBlock, result: RenfoResult,
                      blocksIncrease: Bool = false, blockedBy: RenfoHold = .recovery) -> RenfoRecord {
        var r = record ?? RenfoRecord()
        guard let key = block.recordKey else { return r }
        let same = r.key == key
        let success: Bool
        switch block.format {
        case .amrap:
            guard let rounds = result.rounds else { return r }
            let perRound = block.exercises.reduce(0) { $0 + ($1.reps ?? 0) }
            let reps = result.reps ?? Int((rounds * Double(perRound)).rounded())
            let better = rounds > (same ? (r.bestRounds ?? -1) : -1)
            success = same ? (r.bestRounds != nil && better) : (r.targetReps.map { reps >= $0 } ?? false)
            if !same || better { r.bestRounds = rounds; r.bestReps = reps }
        default:
            guard let sec = result.sec else { return r }
            let better = sec < (same ? (r.bestSec ?? Int.max) : Int.max)
            success = same ? (r.bestSec != nil && better) : (r.targetSec.map { sec <= $0 } ?? false)
            if !same || better { r.bestSec = sec }
        }
        if !same { r.key = key }
        r.held = nil
        guard success else { return r }
        guard !result.hard, !blocksIncrease else {
            r.held = result.hard ? result.hold : blockedBy
            return r
        }
        r.targetSec = r.bestSec.map { Int((Double($0) * targetSlack).rounded()) }
        r.targetReps = r.bestReps
        r.increase += 1
        if r.increase >= maxIncreasesBeforeVariant {
            r = RenfoRecord(level: r.level + 1)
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
    /// Rang de la séance renfo dans la semaine (0…) : deux séances de la même zone n'ont pas le même WOD.
    var sessionIndex = 0
    var phase: TrainingPhase = .base
    /// Suivi des WOD, par modèle (`WodTemplate.id`).
    var records: [String: RenfoRecord] = [:]
    /// Longueur prévue par le plan, quand `length` a été changée (forme du jour, durée choisie).
    var plannedLength: RenfoLength? = nil
    /// Plafond de la semaine, gardé pour la forme du jour.
    var lighterWeek = false
    var hardSameDay = false
    /// Douleur récente (#203) : aussi sans les exercices de `SessionDuration.painExtraWords`.
    var acuteZones: Set<BodyZone> = []
    /// Version calme voulue par le plan pour laisser la place à deux séances rapides (#168, A) : la Force reste entière
    /// (3 séries, charge normale), seuls le WOD et le Finisher partent. Forme en baisse ou douleur : Force réduite aussi.
    var keepsForce = false

    static let pyramid = [10, 8, 6, 8, 10]
    static let amrapSec = 12 * 60

    func build() -> RenfoSession {
        var blocks = [forceBlock()]
        if length != .calm {
            let wod = wodBlock()
            blocks.append(wod)
            if length != .short, let f = finisherBlock(excluding: Set(wod.exercises.map(\.name))) { blocks.append(f) }
        }
        var s = RenfoSession(length: length, warmup: warmup(), blocks: blocks, cooldown: cooldown(), context: context)
        trim(&s)
        return s
    }

    /// De quoi refaire cette séance (autre longueur, forme du jour, record) sans relire les réglages.
    var context: RenfoContext {
        RenfoContext(zone: zone.rawValue, weekIndex: weekIndex, sessionIndex: sessionIndex, phase: phase.rawValue,
                     equipment: equipment.map(\.rawValue).sorted(), sparedZones: sparedZones.map(\.rawValue).sorted(),
                     goals: goals.map(\.rawValue).sorted(), plannedLength: plannedLength ?? length,
                     lighterWeek: lighterWeek, hardSameDay: hardSameDay,
                     acuteZones: acuteZones.isEmpty ? nil : acuteZones.map(\.rawValue).sorted())
    }


    /// Trop long : le Finisher saute d'abord, puis une série de Force (jusqu'à 2), puis un exercice de Force (il en
    /// reste au moins un). Le WOD n'est jamais raccourci : son record doit rester comparable.
    private func trim(_ s: inout RenfoSession) {
        let limit = (keepsForce ? RenfoLength.short : length).targetMinutes * 60
        if RenfoDuration.estimate(s) > limit, let i = s.blocks.firstIndex(where: { $0.kind == .finisher }) {
            s.blocks.remove(at: i)
        }
        guard let f = s.blocks.firstIndex(where: { $0.kind == .force }) else { return }
        while RenfoDuration.estimate(s) > limit, let sets = s.blocks[f].exercises.first?.sets, sets > 2 {
            for i in s.blocks[f].exercises.indices { s.blocks[f].exercises[i].sets = sets - 1 }
            s.blocks[f].detail = s.blocks[f].detail.replacingOccurrences(of: "\(sets) séries", with: "\(sets - 1) séries")
        }
        while RenfoDuration.estimate(s) > limit, s.blocks[f].exercises.count > 1 {
            s.blocks[f].exercises.removeLast()
        }
    }

    // MARK: Filtres

    static func isExplosive(_ name: String) -> Bool {
        let n = SessionBuilder.folded(name)
        return RenfoDuration.explosiveWords.contains { n.contains($0) }
    }

    /// Exercice permis selon les zones à ménager :
    /// genou = ni sauts ni fentes ; mollet, cheville, tibia, pied = aucun saut ; hanche = ni montées de genoux ni
    /// mountain climbers ni relevés de genoux ; dos = ni soulevé de terre ni Superman ; ischios = pas de Nordic ; épaule = ni poussée
    /// au-dessus de la tête ni dips ; poignet = aucun appui sur les mains.
    func allowed(_ name: String) -> Bool {
        Self.allowed(name, sparing: sparedZones) && SessionDuration.spares(name, zones: acuteZones)
    }

    /// Même filtre, pour des zones données (douleur récente dans « Adapter », #203).
    static func allowed(_ name: String, sparing sparedZones: Set<BodyZone>) -> Bool {
        let n = SessionBuilder.folded(name)
        func any(_ words: [String]) -> Bool { words.contains { n.contains($0) } }
        let jumps = Self.isExplosive(name) || any(["jumping", "skater", "talons-fesses", "corde a sauter"])
        if sparedZones.contains(.knee) && (SessionBuilder.isKneeLoading(name) || any(["bulgare", "wall ball", "skater"])) { return false }
        if !sparedZones.isDisjoint(with: [.calf, .ankle, .shin, .foot]) && (jumps || any(["montees de genoux"])) { return false }
        if sparedZones.contains(.hip) && any(["montees de genoux", "mountain", "releves de genoux"]) { return false }
        if sparedZones.contains(.back) && any(["souleve de terre", "superman", "good morning", "swing", "wall ball"]) { return false }
        if sparedZones.contains(.hamstring) && any(["nordic"]) { return false }
        if sparedZones.contains(.shoulder) && any(["piquee", "dessus de la tete", "dips", "wall ball", "suspendu"]) { return false }
        if sparedZones.contains(.wrist) && any(["pompe", "burpee", "mountain", "planche", "marche des mains", "chat-vache",
                                                "cobra", "dips", "sprawl"]) { return false }
        return true
    }

    private func has(_ e: Equipment) -> Bool { equipment.contains(e) }
    private var weights: Bool { has(.dumbbells) || has(.kettlebell) }
    /// Le tirage change avec le matériel : chaque version du WOD du haut a son propre record.
    private var pullTag: String {
        if has(.pullUpBar) { return "-barre" }
        if has(.dumbbells) { return "-halteres" }
        return has(.bands) ? "-elastique" : ""
    }
    private var pull: String {
        if has(.pullUpBar) { return "Tractions" }
        if has(.dumbbells) { return "Rowing haltères" }
        return has(.bands) ? "Rowing élastique" : "Rowing inversé sous une table"
    }

    /// Exercice fait d'un côté puis de l'autre (temps compté deux fois).
    static func perSide(_ name: String) -> Bool {
        let n = SessionBuilder.folded(name)
        return ["une jambe", "bulgare", "fentes arriere", "pallof"].contains { n.contains($0) }
    }

    /// Note d'un exercice fait d'un côté puis de l'autre : « Par côté » pour le Pallof press, sinon « Par jambe ».
    static func perSideNote(_ name: String) -> String? {
        guard perSide(name) else { return nil }
        return SessionBuilder.folded(name).contains("pallof") ? RenfoDuration.perSideNotes[1] : RenfoDuration.perSideNotes[0]
    }

    // MARK: Échauffement et retour au calme

    private func moves(_ names: [String], count: Int, sec: Int) -> [RenfoMove] {
        names.filter(allowed).prefix(count).map { RenfoMove(name: $0, durationSec: sec, animation: nil) }
    }

    func warmup() -> [RenfoMove] {
        let names: [String]
        switch zone {
        case .upper:
            names = ["Jumping jacks", "Rotations de bras", "Chat-vache", "Marche des mains", "Pompes inclinées",
                     "Rotations des épaules", "Montées de genoux", "Squat lent avec pause"]
        case .full:
            names = ["Jumping jacks", "Squat lent avec pause", "Rotations de bras", "Marche des mains",
                     "Fente avec rotation du buste", "Rotations de hanches", "Chat-vache", "Rotations des épaules"]
        case .lower, .core:
            names = ["Montées de genoux", "Squat lent avec pause", "Fente avec rotation du buste", "Rotations de hanches",
                     "Pont fessier", "Talons-fesses", "Chat-vache", "Rotations de bras", "Rotations des chevilles"]
        }
        // Corde à sauter cochée : elle remplace les jumping jacks (#225).
        let warm = has(.jumpRope) ? names.map { $0 == "Jumping jacks" ? "Corde à sauter" : $0 } : names
        switch length {
        case .short: return moves(warm, count: 4, sec: 40)
        case .long: return moves(warm, count: 6, sec: 45)
        default: return moves(warm, count: 5, sec: 40)
        }
    }

    func cooldown() -> [RenfoMove] {
        let names: [String]
        switch zone {
        case .upper:
            names = ["Étirement des pectoraux au mur", "Étirement des épaules", "Posture de l'enfant", "Cobra",
                     "Étirement des triceps", "Étirement du dos en boule"]
        case .full:
            names = ["Étirement des quadriceps debout", "Étirement des ischios", "Étirement des pectoraux au mur",
                     "Posture de l'enfant", "Étirement du fessier", "Étirement des épaules"]
        case .lower, .core:
            names = ["Étirement des quadriceps debout", "Étirement des ischios", "Étirement du fessier",
                     "Étirement des fléchisseurs de hanche", "Étirement des mollets au mur", "Posture de l'enfant"]
        }
        switch length {
        case .short: return moves(names, count: 3, sec: 40)
        case .long, .calm: return moves(names, count: 5, sec: 45)
        case .normal: return moves(names, count: 4, sec: 40)
        }
    }

    // MARK: Force

    /// Exercices de Force par zone. Sans charge, des exercices sur une jambe dès la base (au poids du corps sur
    /// deux jambes, 8 à 12 répétitions sont trop faciles pour progresser) ; plus avancé dans le plan, plus dur.
    func forcePool() -> [String] {
        let rdl = weights ? "Soulevé de terre roumain" : "Soulevé de terre roumain sur une jambe"
        let squat = weights ? "Squat goblet" : "Fentes arrière"
        let late = phase == .development || phase == .specific
        switch zone {
        case .lower:
            // Élastiques sans charge : le pont fessier se fait avec l'élastique (#225).
            let bridge = weights ? "Pont fessier" : (has(.bands) ? "Pont fessier avec élastique" : "Pont fessier sur une jambe")
            return late
                ? ["Squat bulgare", rdl, "Pont fessier sur une jambe", squat, "Squat", "Pont fessier"]
                : [squat, rdl, bridge, "Squat", "Pont fessier", "Mollets debout"]
        case .upper:
            let push = phase == .specific ? "Pompes diamant" : "Pompes"
            // Élastiques : le tirage vers le visage équilibre les poussées (épaules) (#225).
            let face = has(.bands) ? ["Tirage vers le visage à l'élastique"] : []
            return late ? [push, pull] + face + ["Dips sur chaise", "Pompes piquées", "Superman"]
                        : ["Pompes", pull] + face + ["Pompes piquées", "Pompes inclinées", "Superman"]
        case .full:
            return late ? ["Squat bulgare", "Pompes", pull, rdl, "Pont fessier"]
                        : [squat, "Pompes", pull, rdl, "Pont fessier"]
        case .core:
            // Barre de traction : relevés de genoux suspendu ; élastiques : Pallof press (gainage anti-rotation) (#225).
            let hang = has(.pullUpBar) ? ["Relevés de genoux suspendu"] : []
            let pallof = has(.bands) ? ["Pallof press à l'élastique"] : []
            // Après les mollets et le Nordic curl (le cœur du socle coureur) ; ils servent surtout au Finisher (#225).
            return [rdl, "Pont fessier", "Mollets debout", "Nordic curl"] + pallof + hang + ["Gainage planche", "Gainage latéral"]
        }
    }

    func forceBlock() -> RenfoBlock {
        let count: Int
        switch length {
        case .short: count = 1
        case .long: count = 3
        default: count = 2
        }
        // Objectif force : 4 séries de 6 (avec charge 5), 2 min de récupération. Muscle : 3 × 10, 90 s.
        // Sinon double progression (#48) sur le cycle de 4 semaines : 8, 10, 12 répétitions, semaine allégée à 8.
        var sets = 3, rest = 75
        var reps = [8, 10, 12, 8][abs(weekIndex) % 4]
        if goals.contains(.strength) { (sets, rest, reps) = (4, 120, weights ? 5 : 6) }
        else if goals.contains(.muscle) { (sets, rest, reps) = (3, 90, 10) }
        if length == .calm, !keepsForce { sets = 2; reps = max(5, reps - 2) }
        let exercises = forcePool().filter(allowed).prefix(count).map { name -> Exercise in
            let n = SessionBuilder.folded(name)
            if n.contains("gainage") { return Self.ex(name, sets: sets, sec: 40, rest: rest) }
            var e = Self.ex(name, sets: sets, reps: n.contains("nordic") ? 4 : reps, rest: rest)
            e.notes = Self.perSideNote(name)
            return e
        }
        return RenfoBlock(kind: .force, format: .sets,
                          detail: "\(sets) séries · récup \(rest) s · garde 2 répétitions en réserve",
                          exercises: Array(exercises), roundReps: nil, capSec: nil, recordKey: nil, increase: nil)
    }

    // MARK: WOD

    struct WodTemplate {
        var id: String
        var format: RenfoFormat
        /// Pyramide chrono : facteur de répétitions (2 = compté par jambe, ex. mountain climbers).
        /// Max de tours : répétitions par tour.
        var moves: [(name: String, n: Int)]
    }

    /// Deux WOD par zone, au plus un exercice explosif chacun, poussées et tirages équilibrés en haut du corps.
    /// Le socle coureur reste sans saut.
    func wodTemplates() -> [WodTemplate] {
        let pullReps = pull == "Tractions" ? 5 : 10
        switch zone {
        case .lower:
            // Kettlebell : le swing remplace les burpees (#225). Contenu différent = record à part.
            let kb = has(.kettlebell)
            let b: (name: String, n: Int) = kb ? ("Kettlebell swing", 12) : ("Burpees", 6)
            return [WodTemplate(id: "lower-A", format: .forTime, moves: [("Squat sauté", 1), ("Fentes alternées", 1), ("Mountain climbers", 2)]),
                    WodTemplate(id: "lower-B" + (kb ? "-kettlebell" : ""), format: .amrap,
                                moves: [("Squat", 15), ("Pont fessier", 15), b, ("Mountain climbers", 20)])]
        case .upper:
            // Sans burpees : ce renfo est permis la veille d'une séance clé, il ne doit pas fatiguer les jambes.
            // Contenu différent de l'ancien « upper-A » = record à part.
            return [WodTemplate(id: "upper-C" + pullTag, format: .forTime, moves: [("Pompes", 1), (pull, 1), ("Superman", 1), ("Crunch", 1)]),
                    WodTemplate(id: "upper-B" + pullTag, format: .amrap, moves: [("Pompes", 10), (pull, pullReps), ("Crunch", 15), ("Superman", 12)])]
        case .full:
            // L'exercice explosif du WOD change avec le matériel (#225) : wall ball (médecine-ball), sinon corde à
            // sauter, sinon squat sauté. Un seul à la fois : au plus un exercice explosif par WOD.
            let jump: (name: String, n: Int, tag: String) = has(.medicineBall) ? ("Wall ball", 10, "-medecine-ball")
                : (has(.jumpRope) ? ("Corde à sauter", 50, "-corde") : ("Squat sauté", 10, ""))
            return [WodTemplate(id: "full-A", format: .forTime, moves: [("Burpees", 1), ("Squat", 1), ("Pompes", 1), ("Superman", 1)]),
                    WodTemplate(id: "full-B" + jump.tag, format: .amrap,
                                moves: [(jump.name, jump.n), ("Pompes", 10), ("Fentes alternées", 10), ("Mountain climbers", 20)])]
        case .core:
            return [WodTemplate(id: "core-A", format: .forTime, moves: [("Pont fessier", 1), ("Mollets debout", 2), ("Superman", 1), ("Crunch", 1)]),
                    WodTemplate(id: "core-B", format: .amrap, moves: [("Pont fessier", 15), ("Crunch", 15), ("Superman", 12), ("Mollets debout", 20)])]
        }
    }

    /// Variante plus dure d'un exercice de WOD.
    static let harder: [String: String] = [
        "Squat": "Squat sauté", "Fentes alternées": "Fentes sautées", "Pompes": "Pompes diamant",
        "Burpees": "Burpees avec pompe", "Pont fessier": "Pont fessier sur une jambe",
        "Mountain climbers": "Mountain climbers croisés", "Mollets debout": "Mollets sur une jambe",
        "Rowing inversé sous une table": "Rowing inversé pieds surélevés", "Crunch": "Crunch bicyclette"
    ]

    /// Remplaçants d'un exercice interdit par une zone à ménager, dans cet ordre.
    /// Répétitions ajoutées par tour, au plus.
    static let maxWodIncrease = 5

    /// Répétitions ajoutées à chaque palier : 10 sauts pour la corde à sauter (50 par tour), 1 pour le reste (#225).
    static func repStep(_ name: String) -> Int { SessionBuilder.folded(name).contains("corde a sauter") ? 10 : 1 }

    static let safeFallbacks = ["Pont fessier", "Superman", "Crunch", "Pompes inclinées", "Mollets debout", "Squat"]

    func wodBlock() -> RenfoBlock {
        let templates = wodTemplates()
        let t = templates[abs(weekIndex + sessionIndex) % templates.count]
        let record = records[t.id]
        var moves = t.moves
        // Zones à ménager : remplaçants sûrs, sans doublon (un remplaçant n'est jamais explosif).
        for i in moves.indices where !allowed(moves[i].name) {
            let current = moves.map { $0.name }
            if let safe = Self.safeFallbacks.first(where: { allowed($0) && !current.contains($0) }) {
                moves[i].name = safe
                moves[i].n = t.format == .forTime ? 1 : 12
            }
        }
        // Variante : à chaque niveau, un exercice de plus passe à sa version plus dure, si elle est permise, pas
        // déjà dans le WOD, et sans faire deux exercices explosifs. Plus de variante possible : le contenu reste.
        var applied = 0
        for i in moves.indices where applied < (record?.level ?? 0) {
            guard let h = Self.harder[moves[i].name], allowed(h), !moves.contains(where: { $0.name == h }) else { continue }
            let otherExplosive = moves.indices.contains { $0 != i && Self.isExplosive(moves[$0].name) }
            if Self.isExplosive(h) && otherExplosive { continue }
            if Self.isExplosive(h) && !Self.isExplosive(moves[i].name) {
                // Devenu explosif : moins de répétitions (budget de sauts).
                moves[i].n = t.format == .forTime ? 1 : max(5, moves[i].n / 2)
            }
            moves[i].name = h
            applied += 1
        }
        // Plus de variante possible (déjà toutes faites, ou interdites par une zone à ménager) : les répétitions
        // continuent de monter au lieu de retomber, jusqu'au plafond.
        let missing = max(0, (record?.level ?? 0) - applied)
        let increase = min(Self.maxWodIncrease, (record?.increase ?? 0) + missing * RenfoProgress.maxIncreasesBeforeVariant)
        let names = moves.map { $0.name }
        switch t.format {
        case .forTime:
            let rr = Self.pyramid.map { base in moves.map { (base + increase) * $0.n } }
            let key = "\(t.id).L\(applied).+\(increase)|" + names.joined(separator: ",")
            return RenfoBlock(kind: .wod, format: .forTime, detail: Self.forTimeDetail(rr),
                              exercises: names.map { Self.ex($0) }, roundReps: rr, capSec: nil, recordKey: key, increase: increase)
        default:
            let exercises = moves.map { Self.ex($0.name, reps: $0.n + increase * Self.repStep($0.name)) }
            let key = "\(t.id).L\(applied).+\(increase).\(Self.amrapSec)|" + names.joined(separator: ",")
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

    /// Finisher (4 min, 6 min en longue) : deux exercices qui ne sont pas dans le WOD. Aucun possible : pas de Finisher.
    func finisherBlock(excluding inWod: Set<String>) -> RenfoBlock? {
        let pool: [(String, Int)]
        switch zone {
        case .lower:
            let rope: [(String, Int)] = has(.jumpRope) ? [("Corde à sauter", 50)] : []
            pool = rope + [("Squat", 15), ("Mountain climbers", 20), ("Pont fessier", 15), ("Superman", 12), ("Crunch", 15)]
        case .upper:
            let bar: [(String, Int)] = has(.pullUpBar) ? [("Relevés de genoux suspendu", 8)] : []
            let band: [(String, Int)] = has(.bands) ? [("Tirage vers le visage à l'élastique", 15)] : []
            pool = bar + band + [("Pompes", 8), ("Mountain climbers", 20), ("Superman", 12), ("Crunch", 15), ("Pompes inclinées", 10)]
        case .full: pool = [("Burpees", 5), ("Squat", 10), ("Mountain climbers", 20), ("Crunch", 15), ("Superman", 12)]
        case .core:
            // Gainage avec le matériel coché (#225) : relevés de genoux suspendu, Pallof press.
            let bar: [(String, Int)] = has(.pullUpBar) ? [("Relevés de genoux suspendu", 8)] : []
            let band: [(String, Int)] = has(.bands) ? [("Pallof press à l'élastique", 10)] : []
            pool = bar + band + [("Mountain climbers", 20), ("Pont fessier", 15), ("Crunch", 15), ("Superman", 12), ("Mollets debout", 20)]
        }
        let fallbacks = Self.safeFallbacks.map { ($0, 12) }
        var picked: [(String, Int)] = []
        for m in pool + fallbacks where picked.count < 2 && allowed(m.0) && !inWod.contains(m.0) && !picked.contains(where: { $0.0 == m.0 }) {
            if Self.isExplosive(m.0) && inWod.contains(where: Self.isExplosive) { continue }
            // Un seul exercice qui lève la cuisse (relevés de genoux, mountain climbers…).
            if SessionBuilder.isHipFlexor(m.0) && picked.contains(where: { SessionBuilder.isHipFlexor($0.0) }) { continue }
            picked.append(m)
        }
        guard !picked.isEmpty else { return nil }
        let sec = length == .long ? 6 * 60 : 4 * 60
        return RenfoBlock(kind: .finisher, format: .amrap, detail: Self.amrapDetail(sec),
                          exercises: picked.map { m in
                              var e = Self.ex(m.0, reps: m.1)
                              e.notes = Self.perSideNote(m.0)
                              return e
                          }, roundReps: nil,
                          capSec: sec, recordKey: nil, increase: nil)
    }

    // MARK: Aide

    static func ex(_ name: String, sets: Int? = nil, reps: Int? = nil, sec: Int? = nil, rest: Int? = nil) -> Exercise {
        Exercise(name: name, sets: sets, reps: reps, durationSec: sec, weightKg: nil, restSec: rest, notes: nil,
                 instructions: nil, mistakes: nil, animation: nil, videoURL: nil, noEquipment: nil)
    }
}

// Hors du corps de la structure : l'initialiseur par membre reste disponible.
extension RenfoBuilder {
    /// Refait la séance décrite par `context`, à la longueur voulue (par défaut celle du plan). Sans records
    /// donnés : ceux enregistrés, pour que le WOD garde son niveau (répétitions ajoutées, variante).
    init?(context c: RenfoContext, length: RenfoLength? = nil, records given: [String: RenfoRecord]? = nil) {
        let records = given ?? RenfoRecords.stored()
        guard let zone = RenfoZone(rawValue: c.zone) else { return nil }
        let goals = Set(c.goals.compactMap(StrengthGoal.init(rawValue:)))
        self.init(zone: zone, length: length ?? c.plannedLength,
                  equipment: Set(c.equipment.compactMap(Equipment.init(rawValue:))),
                  sparedZones: Set(c.sparedZones.compactMap(BodyZone.init(rawValue:))),
                  goals: goals.isEmpty ? [.supportRunning] : goals,
                  weekIndex: c.weekIndex, sessionIndex: c.sessionIndex,
                  phase: TrainingPhase(rawValue: c.phase) ?? .base, records: records)
        plannedLength = c.plannedLength
        lighterWeek = c.lighterWeek ?? false
        hardSameDay = c.hardSameDay ?? false
        acuteZones = Set((c.acuteZones ?? []).compactMap(BodyZone.init(rawValue:)))
    }
}

extension RenfoContext {
    /// Même séance, en ménageant aussi les zones douloureuses du moment (#203, #219).
    func sparing(_ zones: Set<BodyZone>) -> RenfoContext {
        var copy = self
        copy.sparedZones = Set(sparedZones).union(zones.map(\.rawValue)).sorted()
        let acute = Set(acuteZones ?? []).union(zones.map(\.rawValue)).sorted()
        copy.acuteZones = acute.isEmpty ? nil : acute
        return copy
    }
}
