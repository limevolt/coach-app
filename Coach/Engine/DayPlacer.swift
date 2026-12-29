// DayPlacer.swift — coach local (#43) : placer les séances d'une semaine dans les jours, en respectant les règles.
// Règles (#43, #47, #48, #49) :
// - jamais deux jours durs d'affilée, toutes disciplines confondues (une séance modérée compte comme dure),
//   sauf en intensité « Soutenu » ou « Intense » (#57) : une ou deux paires permises, jamais trois jours durs de suite ;
// - rien qui fatigue les jambes la veille d'une séance clé (qualité, escaliers, sortie longue) ;
// - séances qui demandent la salle seulement les jours à la salle ; cours collectif à son jour ;
// - jamais de séance rapide un jour calme ; les escaliers plutôt les jours où il y en a un (#292) ;
// - une séance par jour, sauf si « deux séances le même jour » est activé : un renfo peut alors suivre
//   une course dure le même jour (le jour reste dur et fatigue les jambes).

import Foundation

/// Charge d'un jour, pour vérifier les règles d'enchaînement.
struct DayLoad: Equatable {
    var hard = false
    var legs = false
    var key = false

    init(hard: Bool = false, legs: Bool = false, key: Bool = false) {
        self.hard = hard
        self.legs = legs
        self.key = key
    }

    init(_ kinds: [SessionKind]) {
        hard = kinds.contains(where: \.countsAsHard)
        legs = kinds.contains(where: \.loadsLegs)
        key = kinds.contains(where: \.isKeySession)
    }

    static let rest = DayLoad()
}

enum PlanRules {
    enum Violation: Equatable {
        case consecutiveHard(day: Int)
        case legsBeforeKey(day: Int)
    }

    /// Vérifie une suite de jours consécutifs (index 0 = premier jour). `loads[i]` = charge du jour i.
    /// `hardPairs` : paires de jours durs consécutifs permises (#57) ; jamais trois jours durs de suite,
    /// et deux jours « jambes » de suite seulement si `legsPairAllowed`.
    /// `countFrom` : les jours avant cet index ne servent qu'à repérer trois jours durs de suite
    /// (fin de la semaine d'avant, déjà vérifiée).
    static func violations(_ loads: [DayLoad], hardPairs: Int = 0, legsPairAllowed: Bool = false,
                           countFrom: Int = 0) -> [Violation] {
        var out: [Violation] = []
        guard loads.count > 1 else { return out }
        var pairsUsed = 0
        for i in countFrom..<(loads.count - 1) {
            if loads[i].hard && loads[i + 1].hard {
                let third = i > 0 && loads[i - 1].hard
                let bothLegs = loads[i].legs && loads[i + 1].legs
                if third || (bothLegs && !legsPairAllowed) || pairsUsed >= hardPairs {
                    out.append(.consecutiveHard(day: i + 1))
                } else {
                    pairsUsed += 1
                }
            }
            if loads[i].legs && loads[i + 1].key { out.append(.legsBeforeKey(day: i + 1)) }
        }
        return out
    }
}

struct DayPlacer {
    var usableDays: [Int]
    var gymDays: Set<Int>
    var allowTwoSessionsPerDay: Bool
    /// Paires de jours durs consécutifs permises (intensité du plan, #57).
    var hardPairs = 0
    var legsPairAllowed = false
    /// Charge du dimanche précédent (fin de la semaine d'avant).
    var previousSunday: DayLoad
    /// Charge du samedi précédent : jamais trois jours durs de suite d'une semaine à l'autre (#57).
    var previousSaturday: DayLoad = .rest
    /// Charge déjà connue du lundi suivant (cours collectif le lundi), sinon repos.
    var nextMonday: DayLoad = .rest
    /// Jours déjà pris dans la semaine (séances passées ou faites, #122), ISO → charge.
    var fixedLoads: [Int: DayLoad] = [:]
    /// Jours calmes (#292).
    var calmDays: Set<Int> = []
    /// Jours avec un escalier ; nil : pas de préférence.
    var stairDays: Set<Int>? = nil
    /// Le lundi suivant est un des rares jours pour performer (#292) : rien de dur ni pour les jambes le dimanche.
    var restsOnSunday = false
    /// Séance permise ce jour-là (ex. rien de dur dans les 3 derniers jours avant l'événement).
    var allowed: (SessionKind, Int) -> Bool = { _, _ in true }
    /// La séance doit-elle avoir lieu un jour à la salle ?
    var needsGym: (SessionKind) -> Bool
    /// Préférence (pas obligatoire) pour un jour à la salle.
    var prefersGym: (SessionKind) -> Bool

    /// Meilleur placement trouvé, ou nil si aucun ne respecte les règles.
    func place(_ sessions: [ComposedSession]) -> [Int: [ComposedSession]]? {
        let ordered = sessions.enumerated().sorted { a, b in
            func rank(_ s: ComposedSession) -> Int {
                if s.fixedDay != nil { return 0 }
                if s.kind.isKeySession { return 1 }
                if s.countsAsHard { return 2 }
                return 3
            }
            return (rank(a.element), a.offset) < (rank(b.element), b.offset)
        }.map(\.element)

        var best: (score: Int, plan: [Int: [ComposedSession]])?
        var current: [Int: [ComposedSession]] = [:]

        func search(_ i: Int) {
            if i == ordered.count {
                guard isValid(current) else { return }
                let s = score(current)
                if best == nil || s > best!.score { best = (s, current) }
                return
            }
            let session = ordered[i]
            let candidates = session.fixedDay.map { [$0] } ?? usableDays
            for day in candidates where usableDays.contains(day) {
                let existing = current[day] ?? []
                if !existing.isEmpty && !canStack(session, on: existing) { continue }
                if needsGym(session.kind) && !gymDays.contains(day) { continue }
                if session.kind.needsPerformDay && calmDays.contains(day) { continue }
                if !allowed(session.kind, day) { continue }
                current[day] = existing + [session]
                if partialOK(current) { search(i + 1) }
                current[day] = existing.isEmpty ? nil : existing
            }
        }
        search(0)
        return best?.plan
    }

    /// Deux séances le même jour : seulement si activé, un renfo après une course dure.
    private func canStack(_ session: ComposedSession, on existing: [ComposedSession]) -> Bool {
        guard allowTwoSessionsPerDay, existing.count == 1, session.kind.module == .strength,
              session.fixedDay == nil else { return false }
        let first = existing[0].kind
        return first.module == .run && first.countsAsHard
    }

    private func loads(_ plan: [Int: [ComposedSession]]) -> [DayLoad] {
        [previousSaturday, previousSunday]
            + (1...7).map { DayLoad(plan[$0] ?? []).merged(fixedLoads[$0]) } + [nextMonday]
    }

    private func partialOK(_ plan: [Int: [ComposedSession]]) -> Bool {
        // Ajouter une séance ne retire jamais une erreur : on coupe dès qu'il y en a une.
        isValid(plan)
    }

    func isValid(_ plan: [Int: [ComposedSession]]) -> Bool {
        let l = loads(plan)
        if restsOnSunday, l[8].hard || l[8].legs { return false }
        return PlanRules.violations(l, hardPairs: hardPairs, legsPairAllowed: legsPairAllowed, countFrom: 1).isEmpty
    }

    /// Préférences : sortie longue le week-end, renfo en salle les jours à la salle, séances dures espacées.
    private func score(_ plan: [Int: [ComposedSession]]) -> Int {
        var s = 0
        for (day, sessions) in plan {
            for session in sessions {
                if session.kind == .longRunEasy || session.kind == .longRunProgressive {
                    s += day == 7 ? 4 : (day == 6 ? 3 : 0)
                }
                if prefersGym(session.kind) && gymDays.contains(day) { s += 1 }
                if session.kind.climbs, stairDays?.contains(day) == true { s += 5 }
                // Un jour calme, elle perdrait sa fin rapide.
                if session.kind == .longRunProgressive, calmDays.contains(day) { s -= 5 }
            }
            if sessions.count > 1 { s -= 1 }
        }
        // Deux jours durs séparés d'un seul jour : un peu moins bien que mieux espacés.
        // (l[0] = samedi d'avant : seulement pour la règle des trois jours, hors score.)
        let l = loads(plan)
        for i in 1..<(l.count - 2) where l[i].hard && l[i + 2].hard { s -= 1 }
        // Deux jours durs de suite (permis en Soutenu / Intense) : seulement si rien de mieux n'existe.
        for i in 1..<(l.count - 1) where l[i].hard && l[i + 1].hard { s -= 10 }
        return s
    }
}
