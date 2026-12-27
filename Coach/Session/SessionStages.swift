// SessionStages.swift — une séance guidée, bloc par bloc (#288) : où l'on en est, ce qui vient, et comment elle s'arrête.
// Fonctions pures, testées (SessionStagesTests). Le déroulé reste `StrengthClock` et `GuidedClock`, comme sur la montre.

import Foundation

struct SessionStages: Equatable {
    enum Kind: Equatable { case warmup, force, wod, finisher, cooldown, plain }

    struct Stage: Equatable, Identifiable {
        var id: Int
        var kind: Kind
        var title: String
        /// Exercices du bloc dans le déroulé.
        var range: Range<Int>
        var minutes: Int
        /// 1 à 5 : la hauteur du bloc dans la barre.
        var effort: Int
        /// « 40 secondes chacun », « 5 tours »
        var how = ""
        var items: [Item] = []
    }

    struct Item: Equatable, Identifiable {
        var id: Int
        var name: String
        var value: String
    }

    var stages: [Stage]

    static func make(_ session: PlannedSession) -> SessionStages {
        guard let renfo = session.renfo, !renfo.blocks.isEmpty else {
            let exercises = session.strength?.exercises ?? []
            return SessionStages(stages: exercises.enumerated().map { i, e in
                Stage(id: i, kind: .plain, title: e.name, range: i..<(i + 1), minutes: max(1, e.setCount), effort: 3,
                      items: [Item(id: 0, name: e.name, value: e.strengthDetail)])
            })
        }
        var out: [Stage] = [], index = 0
        func add(_ kind: Kind, _ title: String, count: Int, seconds: Int, effort: Int, how: String, items: [Item]) {
            guard count > 0 else { return }
            out.append(Stage(id: out.count, kind: kind, title: title, range: index..<(index + count), minutes: minutes(seconds),
                             effort: effort, how: how, items: items))
            index += count
        }
        func moves(_ list: [RenfoMove]) -> [Item] {
            list.enumerated().map { Item(id: $0.offset, name: $0.element.name, value: "\($0.element.durationSec) s") }
        }
        add(.warmup, "Échauffement", count: renfo.warmup.count, seconds: RenfoDuration.moves(renfo.warmup), effort: 1,
            how: each(renfo.warmup), items: moves(renfo.warmup))
        for b in renfo.blocks {
            let kind: Kind = switch b.kind { case .force: .force; case .wod: .wod; case .finisher: .finisher }
            let count = switch b.format {
            case .sets: b.exercises.count
            case .forTime: (b.roundReps?.count ?? 0) * b.exercises.count
            case .amrap: RenfoSession.amrapRounds(b) * b.exercises.count
            }
            add(kind, b.kind.title, count: count, seconds: RenfoDuration.block(b), effort: kind == .force ? 3 : kind == .wod ? 5 : 4,
                how: b.detail, items: b.exercises.enumerated().map { i, e in Item(id: i, name: e.name, value: value(e, i, in: b)) })
        }
        add(.cooldown, "Étirements", count: renfo.cooldown.count, seconds: RenfoDuration.moves(renfo.cooldown), effort: 1,
            how: each(renfo.cooldown), items: moves(renfo.cooldown))
        return SessionStages(stages: out)
    }

    private static func minutes(_ seconds: Int) -> Int { max(1, Int((Double(seconds) / 60).rounded())) }

    private static func each(_ list: [RenfoMove]) -> String {
        guard let first = list.first?.durationSec, list.allSatisfy({ $0.durationSec == first }) else { return "" }
        return "\(first) secondes chacun"
    }

    /// Séries (« 3 × 10 »), répétitions de chaque tour (« 10-8-6 ») ou d'un tour (« 10 »).
    static func value(_ e: Exercise, _ i: Int, in b: RenfoBlock) -> String {
        switch b.format {
        case .sets: return e.strengthDetail
        case .forTime:
            let reps = (b.roundReps ?? []).compactMap { $0.indices.contains(i) ? $0[i] : nil }
            return Set(reps).count == 1 ? "\(reps.count) × \(reps[0])" : reps.map(String.init).joined(separator: "-")
        case .amrap: return e.reps.map(String.init) ?? e.durationSec.map { "\($0) s" } ?? ""
        }
    }

    /// Ce que le coach dit au début d'un bloc.
    static func cue(_ kind: Kind) -> String {
        switch kind {
        case .warmup: "Finis chaud, pas fatigué."
        case .force: "Lent et propre. Garde 2 reps sous le pied."
        case .wod: "À fond, tant que c'est propre."
        case .finisher: "Vide ce qu'il reste."
        case .cooldown: "Souffle. Rien ne force."
        case .plain: "Lent et propre."
        }
    }

    func stage(at exercise: Int) -> Stage? { stages.first { $0.range.contains(exercise) } ?? stages.last }

    /// Remplissage de la barre, de 0 à 1 par bloc. `cap` : part du temps passée dans un max de tours.
    func fills(exercise: Int, set: Int, sets: [Int], cap: Double? = nil) -> [Double] {
        stages.map { s in
            if exercise >= s.range.upperBound { return 1 }
            guard s.range.contains(exercise) else { return 0 }
            if s.kind == .finisher || cap != nil, let cap { return min(max(cap, 0), 1) }
            let total = s.range.reduce(0) { $0 + (sets.indices.contains($1) ? max(1, sets[$1]) : 1) }
            let done = (s.range.lowerBound..<exercise).reduce(0) { $0 + (sets.indices.contains($1) ? max(1, sets[$1]) : 1) } + set - 1
            return total > 0 ? Double(done) / Double(total) : 0
        }
    }
}

/// « Tu t'arrêtes là ? » : ce qu'on fait d'une séance arrêtée avant la fin.
enum StopChoice: CaseIterable, Identifiable {
    /// Gardée dans Santé, la séance du jour reste à faire.
    case apart
    /// Notée faite, avec la part vraiment faite.
    case counts
    case erase

    var id: Self { self }

    var title: String {
        switch self {
        case .apart: "Non, garde-la à part"
        case .counts: "Oui, elle compte"
        case .erase: "Efface-la"
        }
    }
    var detail: String {
        switch self {
        case .apart: "Ta séance du jour reste à faire"
        case .counts: "Ta séance du jour est faite"
        case .erase: "C'était juste un test"
        }
    }

    /// Le choix conseillé d'abord : à partir de la moitié, la séance compte.
    static func ordered(fraction: Double, isMini: Bool = false) -> [StopChoice] {
        if isMini { return fraction > 0 ? [.counts, .erase] : [.erase] }
        // Rien de fait : elle ne peut pas compter.
        return fraction <= 0 ? [.apart, .erase] : fraction >= 0.5 ? [.counts, .apart, .erase] : [.apart, .counts, .erase]
    }

    /// « Tu as fait 5 minutes sur 30. »
    static func progress(minutes: Int, planned: Int?) -> String {
        let done = minutes < 1 ? "Tu viens de commencer" : "Tu as fait \(minutes) minute\(minutes > 1 ? "s" : "")"
        guard minutes >= 1, let planned, planned > minutes else { return done + "." }
        return done + " sur \(planned)."
    }
}

/// L'écran de fin : un record battu, sinon le temps passé.
struct SessionFinish: Equatable {
    var title: String
    var value: String
    var unit = ""
    var detail: String
    var isRecord = false

    static func make(_ session: PlannedSession, minutes: Int, doneAll: Bool, results: [ChronoResult] = [],
                     records: [String: RenfoRecord] = [:], recordsRead: Bool = true) -> SessionFinish {
        let plain = SessionFinish(title: doneAll ? "C'est dans\nla poche." : "C'est noté.", value: "\(minutes)",
                                  unit: "min", detail: session.title)
        guard recordsRead, let wod = session.renfo?.wod,
              let r = results.first(where: { $0.kind == wod.kind && $0.format == wod.format }), r.complete != false else { return plain }
        let best = RenfoRecords.record(for: wod, in: records)
        if wod.format == .amrap {
            guard let rounds = r.rounds else { return plain }
            let value = rounds.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR")))
            guard let old = best?.bestRounds else {
                return SessionFinish(title: "Premier record", value: value, unit: "tours", detail: "au défi. Tu sais quoi battre.", isRecord: true)
            }
            return rounds > old ? SessionFinish(title: "Nouveau record", value: value, unit: "tours", detail: "au défi", isRecord: true) : plain
        }
        guard let sec = r.sec else { return plain }
        guard let old = best?.bestSec else {
            return SessionFinish(title: "Premier record", value: Durations.clock(sec), detail: "au défi. Tu sais quoi battre.", isRecord: true)
        }
        guard sec < old else { return plain }
        let gain = old - sec
        return SessionFinish(title: "Nouveau record", value: Durations.clock(sec),
                             detail: "au défi, " + (gain < 60 ? "\(gain) seconde\(gain > 1 ? "s" : "")" : Durations.clock(gain)) + " de mieux", isRecord: true)
    }
}
