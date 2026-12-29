// RenfoModels.swift — séance de renfo en trois parties (#219) : échauffement, blocs, retour au calme.
// ⚠️ Ce fichier doit appartenir AUX DEUX cibles.
//
// Blocs (noms décidés le 13/12/2026) :
// - Force : séries classiques (séries × répétitions, récupération) ;
// - WOD : le bloc à record, en pyramide chrono (tours dont les répétitions varient, le plus vite possible)
//   ou en max de tours (le plus de tours possible d'un circuit en un temps donné) ;
// - Finisher : max de tours court, en fin de séance.
// Format JSON : docs/PLAN_FORMAT.md, « Renfo en trois parties (`renfo`) ».

import Foundation

/// Longueur de la séance (#219, décision du 22/12/2026) : même WOD dans les trois longueurs, pour que le
/// record reste comparable. `calm` = version calme (forme nettement en baisse) : sans WOD.
enum RenfoLength: String, Codable, Hashable, CaseIterable {
    case short, normal, long, calm

    var label: String {
        switch self {
        case .short: return "Courte"
        case .normal: return "Normale"
        case .long: return "Longue"
        case .calm: return "Calme"
        }
    }
}

enum RenfoBlockKind: String, Codable, Hashable {
    case force, wod, finisher

    var title: String {
        switch self {
        case .force: return "Force"
        case .wod: return "Défi"
        case .finisher: return "Finisher"
        }
    }
}

enum RenfoFormat: String, Codable, Hashable {
    /// Séries × répétitions avec récupération (champs `sets`, `reps` ou `durationSec`, `restSec` des exercices).
    case sets
    /// Pyramide chrono : `roundReps[t][e]` répétitions de l'exercice e au tour t, le plus vite possible.
    case forTime
    /// Max de tours : le plus de tours possible en `capSec`, `reps` de chaque exercice par tour.
    case amrap
}

/// Exercice enchaîné de l'échauffement ou du retour au calme.
struct RenfoMove: Codable, Hashable {
    var name: String
    var durationSec: Int
    var animation: String?
}

/// Décodage tolérant (#219) : un bloc ou un exercice illisible est ignoré au lieu de faire refuser tout le plan.
private struct Lossy<T: Decodable>: Decodable {
    var value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

private extension KeyedDecodingContainer {
    func lossyArray<T: Decodable>(_ type: T.Type, forKey key: Key) -> [T] {
        guard let items = try? decodeIfPresent([Lossy<T>].self, forKey: key) else { return [] }
        return items.compactMap(\.value)
    }
}

struct RenfoBlock: Codable, Hashable {
    var kind: RenfoBlockKind
    var format: RenfoFormat
    /// Format en clair, affiché sous le nom du bloc (« Circuit chrono · 5 tours · 10-8-6-8-10 »).
    var detail: String
    var exercises: [Exercise]
    /// Pyramide chrono : répétitions par tour et par exercice.
    var roundReps: [[Int]]?
    /// Max de tours : durée du bloc.
    var capSec: Int?
    /// WOD : identifie son contenu (mêmes exercices, même format) pour retrouver le record.
    var recordKey: String?
    /// WOD : répétitions ajoutées par tour depuis la base (montée après un record battu).
    var increase: Int?

    init(kind: RenfoBlockKind, format: RenfoFormat, detail: String, exercises: [Exercise], roundReps: [[Int]]?,
         capSec: Int?, recordKey: String?, increase: Int?) {
        self.kind = kind
        self.format = format
        self.detail = detail
        self.exercises = exercises
        self.roundReps = roundReps
        self.capSec = capSec
        self.recordKey = recordKey
        self.increase = increase
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(RenfoBlockKind.self, forKey: .kind)
        format = try c.decode(RenfoFormat.self, forKey: .format)
        detail = (try? c.decodeIfPresent(String.self, forKey: .detail)) ?? ""
        exercises = c.lossyArray(Exercise.self, forKey: .exercises)
        roundReps = try? c.decodeIfPresent([[Int]].self, forKey: .roundReps)
        capSec = try? c.decodeIfPresent(Int.self, forKey: .capSec)
        recordKey = try? c.decodeIfPresent(String.self, forKey: .recordKey)
        increase = try? c.decodeIfPresent(Int.self, forKey: .increase)
    }
}

/// De quoi refaire la séance à l'identique (autre longueur, forme du jour, record) sans relire les réglages.
/// Valeurs brutes : les types du moteur n'existent que sur l'iPhone.
struct RenfoContext: Codable, Hashable {
    var zone: String
    var weekIndex: Int
    var sessionIndex: Int
    var phase: String
    var equipment: [String]
    var sparedZones: [String]
    var goals: [String]
    /// Longueur prévue par le plan (avant la forme du jour).
    var plannedLength: RenfoLength
    /// Plafond de la semaine : semaine allégée (jamais de longue), autre séance dure le même jour (courte).
    var lighterWeek: Bool?
    var hardSameDay: Bool?
    /// Zones douloureuses ces derniers jours (#203) : ménagées plus largement que `sparedZones`.
    var acuteZones: [String]?
}

struct RenfoSession: Codable, Hashable {
    var length: RenfoLength
    var warmup: [RenfoMove]
    var blocks: [RenfoBlock]
    var cooldown: [RenfoMove]
    var context: RenfoContext?

    var wod: RenfoBlock? { blocks.first { $0.kind == .wod } }

    init(length: RenfoLength, warmup: [RenfoMove], blocks: [RenfoBlock], cooldown: [RenfoMove],
         context: RenfoContext? = nil) {
        self.length = length
        self.warmup = warmup
        self.blocks = blocks
        self.cooldown = cooldown
        self.context = context
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        length = (try? c.decodeIfPresent(RenfoLength.self, forKey: .length)) ?? .normal
        warmup = c.lossyArray(RenfoMove.self, forKey: .warmup)
        blocks = c.lossyArray(RenfoBlock.self, forKey: .blocks)
        cooldown = c.lossyArray(RenfoMove.self, forKey: .cooldown)
        context = try? c.decodeIfPresent(RenfoContext.self, forKey: .context)
    }

    /// Version « séries » pour la séance guidée et une montre pas encore à jour : Force telle quelle, pyramide
    /// tour par tour (répétitions exactes, sans repos), max de tours en tours successifs (arrêtés à la fin du
    /// temps par la séance guidée), échauffement et étirements en exercices chronométrés.
    var flattened: StrengthWorkout {
        var list: [Exercise] = warmup.map { Self.timed($0) }
        for b in blocks {
            switch b.format {
            case .sets:
                list += b.exercises
            case .forTime:
                // Pyramide : tour par tour, chaque exercice avec ses répétitions exactes, sans repos.
                let rounds = b.roundReps ?? []
                for (t, round) in rounds.enumerated() {
                    for (i, e) in b.exercises.enumerated() where round.indices.contains(i) {
                        var x = e
                        x.sets = 1
                        x.reps = round[i]
                        x.durationSec = nil
                        x.restSec = 0
                        x.notes = "\(b.kind.title) · tour \(t + 1)/\(rounds.count)"
                        list.append(x)
                    }
                }
            case .amrap:
                // Max de tours : assez de tours pour ne jamais en manquer ; la séance guidée arrête le bloc
                // à la fin du temps (#219, étape 3).
                for t in 0..<Self.amrapRounds(b) {
                    for e in b.exercises {
                        var x = e
                        x.sets = 1
                        x.restSec = 0
                        x.notes = "\(b.kind.title) · tour \(t + 1)"
                        list.append(x)
                    }
                }
            }
        }
        list += cooldown.map { Self.timed($0) }
        return StrengthWorkout(exercises: list)
    }

    /// Max de tours : un tour par tranche de 30 s du temps du bloc (au moins 4).
    static func amrapRounds(_ b: RenfoBlock) -> Int { max(4, (b.capSec ?? 240) / 30) }

    /// Blocs chronométrés (WOD, Finisher) dans la version en séries : où ils commencent et finissent, pour
    /// que la séance guidée lance le chrono, compte les tours et arrête un max de tours à la fin du temps.
    var chronoSegments: [ChronoSegment] {
        var index = warmup.count
        var out: [ChronoSegment] = []
        for b in blocks {
            let n = b.exercises.count
            let count: Int
            switch b.format {
            case .sets: count = n
            case .forTime: count = (b.roundReps?.count ?? 0) * n
            case .amrap: count = Self.amrapRounds(b) * n
            }
            if b.format != .sets, n > 0 {
                out.append(ChronoSegment(kind: b.kind, format: b.format, lower: index, upper: index + count,
                                         perRound: n, capSec: b.format == .amrap ? b.capSec : nil))
            }
            index += count
        }
        return out
    }

    private static func timed(_ m: RenfoMove) -> Exercise {
        Exercise(name: m.name, sets: 1, reps: nil, durationSec: m.durationSec, weightKg: nil, restSec: 0, notes: nil,
                 instructions: nil, mistakes: nil, animation: m.animation, videoURL: nil, noEquipment: nil)
    }
}

// MARK: Durée estimée (#219)

/// Somme des temps d'effort, des récupérations, de 10 s de transition par exercice et d'un temps par
/// répétition (3 s, 5 s pour un exercice explosif). Affichée en fourchette ± 10 % avec l'heure de fin.
enum RenfoDuration {
    static let transitionSec = 10
    static let defaultSecPerRep = 3
    static let secPerExplosiveRep = 5
    static let margin = 0.10
    /// Notes d'un exercice fait d'un côté puis de l'autre (temps compté deux fois).
    static let perSideNotes = ["Par jambe", "Par côté"]

    /// Mots qui désignent un exercice explosif (plus long par répétition).
    static let explosiveWords = ["burpee", "saut", "sprawl", "wall ball", "skater"]

    static func secPerRep(_ name: String) -> Int {
        let n = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .lowercased()
        // Corde à sauter : un saut par seconde.
        if n.contains("corde a sauter") { return 1 }
        return explosiveWords.contains { n.contains($0) } ? secPerExplosiveRep : defaultSecPerRep
    }

    static func moves(_ m: [RenfoMove]) -> Int { m.reduce(0) { $0 + $1.durationSec } }

    static func block(_ b: RenfoBlock) -> Int {
        switch b.format {
        case .sets:
            return b.exercises.reduce(0) { total, e in
                let sets = max(1, e.sets ?? 1)
                // « Par jambe », « Par côté » : fait d'un côté puis de l'autre.
                let sides = e.notes.map(perSideNotes.contains) == true ? 2 : 1
                let work = e.durationSec ?? (e.reps ?? 10) * secPerRep(e.name) * sides
                return total + sets * work + (sets - 1) * (e.restSec ?? 60) + transitionSec
            }
        case .forTime:
            let rounds = b.roundReps ?? []
            let work = rounds.reduce(0) { sum, round in
                sum + zip(b.exercises, round).reduce(0) { $0 + $1.1 * secPerRep($1.0.name) + transitionSec }
            }
            return work
        case .amrap:
            return b.capSec ?? 0
        }
    }

    /// Durée estimée de toute la séance, en secondes.
    static func estimate(_ s: RenfoSession) -> Int {
        moves(s.warmup) + s.blocks.reduce(0) { $0 + block($1) + transitionSec } + moves(s.cooldown)
    }

    /// Fourchette affichée, en minutes arrondies (« 28 à 34 min »).
    static func range(_ s: RenfoSession) -> ClosedRange<Int> {
        let sec = Double(estimate(s))
        let low = Int((sec * (1 - margin) / 60).rounded())
        let high = Int((sec * (1 + margin) / 60).rounded())
        return max(1, low)...max(1, high, low)
    }

    /// Durée affichée en grand : le milieu de la fourchette.
    static func minutes(_ s: RenfoSession) -> Int { max(1, Int((Double(estimate(s)) / 60).rounded())) }
}

// MARK: Bloc chronométré dans la séance guidée (#219, étape 3)

/// Partie de la liste d'exercices de la séance guidée qui forme un WOD ou un Finisher.
struct ChronoSegment: Codable, Equatable {
    var kind: RenfoBlockKind
    var format: RenfoFormat
    /// Indices [lower, upper) dans la liste d'exercices.
    var lower: Int
    var upper: Int
    /// Exercices par tour.
    var perRound: Int
    /// Max de tours : durée du bloc.
    var capSec: Int?

    var rounds: Int { perRound > 0 ? (upper - lower) / perRound : 0 }
    func contains(_ index: Int) -> Bool { index >= lower && index < upper }
}

/// Résultat d'un bloc chronométré : temps (pyramide) ou tours et répétitions (max de tours).
struct ChronoResult: Codable, Hashable {
    var kind: RenfoBlockKind
    var format: RenfoFormat
    var sec: Int?
    var rounds: Double?
    var reps: Int?
    /// Temps à la fin de chaque tour (pyramide), pour comparer au record en cours de route.
    var splits: [Int]
    /// Faux : bloc incomplet (séries passées, ou max de tours arrêté avant la fin) ; il ne compte pas pour le record.
    var complete: Bool? = nil
}
