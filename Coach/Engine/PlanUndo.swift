// PlanUndo.swift — revenir en arrière sur un changement demandé (#286) : ce qui a été touché, avant et après.
// Fonctions pures, une règle = un test (PlanUndoTests).
//
// - Chaque changement se retire à part, même plus tard et même après avoir fermé l'app.
// - Possible tant que les séances touchées sont encore comme le changement les a laissées, à venir, ni faites ni en cours.
//   Un changement plus récent sur la même séance se retire d'abord.
// - Le reste du plan n'est jamais réécrit, ni un réglage changé depuis.
// - Douleur, fatigue ou repos conseillé depuis : la séance remise est tout de suite adaptée, comme les autres. Une
//   séance dure ajoutée à la demande, que le coach n'allège jamais, ne revient pas ; un plan d'avant une zone à ménager non plus.

import Foundation

struct PlanUndo: Codable, Identifiable {
    struct Slot: Codable, Hashable {
        var id: String
        /// nil : la séance n'existait pas.
        var before: PlannedSession?
        /// nil : la séance a été retirée.
        var after: PlannedSession?
        /// Version d'origine et séance de départ, notées avant le changement.
        var original: SessionOriginal?
        var base: DurationBase?
    }

    /// « Pas dispo » ou « Autre sport » : ce qui était noté ce jour-là.
    struct DayOffSwitch: Codable, Hashable {
        var date: String
        var before: DayOff?
        var after: DayOff?
    }

    /// Séance du jour adaptée à la récupération, ou remise comme prévue.
    struct Recovery: Codable, Hashable {
        var sessionId: String
        var day: String
        var adapted: Bool
        /// La séance telle que ce changement l'a laissée : changée depuis, on ne la remet pas.
        var session: PlannedSession?
    }

    /// Plan recalculé : ce qu'il a changé en dehors des séances.
    struct Whole: Codable {
        /// Titre, objectif et consignes d'avant ; ses séances ne sont pas gardées ici.
        var header: TrainingPlan
        var settings: PlanSettings?
        var profile: AthleteProfile?
        var before: CoachNotes
        var after: CoachNotes
        /// Réglages et profil laissés par ce changement : d'autres choix faits depuis ne sont jamais effacés.
        var settingsAfter: PlanSettings?
        var profileAfter: AthleteProfile?

        /// Le changement a ajouté une zone à ménager : l'ancien plan ne la ménage pas.
        var addsSparedZone: Bool {
            guard let profile, let profileAfter else { return false }
            return !profileAfter.sparedZones.isSubset(of: profile.sparedZones)
        }
    }

    /// Ce que le coach a noté pour adapter le plan.
    struct CoachNotes: Codable, Hashable {
        var byFeedback: [String: ActivityChoices.Adaptation]
        var adaptations: [String: ActivityChoices.Adaptation]
        var daysOff: [DayOffChange]
        var declined: Set<String>

        /// Sans la décision du matin, qui change chaque jour sans que rien n'ait été demandé.
        func ignoring(_ prefix: String) -> CoachNotes {
            var copy = self
            copy.byFeedback = byFeedback.filter { !$0.key.hasPrefix(prefix) }
            return copy
        }
    }

    /// Ce que le coach avait changé ce matin-là sur une séance touchée.
    struct Morning: Codable, Hashable {
        var day: String
        var adaptation: ActivityChoices.Adaptation
    }

    var id = UUID()
    var label: String
    var planId: String
    var slots: [Slot] = []
    var dayOff: DayOffSwitch?
    var recovery: Recovery?
    var morning: Morning?
    var whole: Whole?

    /// Changements gardés, du plus ancien au plus récent.
    static let kept = 10

    var isEmpty: Bool { slots.isEmpty && dayOff == nil && recovery == nil && whole == nil }

    static func slots(before: [PlannedSession], after: [PlannedSession], originals: [String: SessionOriginal],
                      bases: [String: DurationBase]) -> [Slot] {
        let old = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let new = Dictionary(after.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return Set(old.keys).union(new.keys).sorted().filter { old[$0] != new[$0] }
            .map { Slot(id: $0, before: old[$0], after: new[$0], original: originals[$0], base: bases[$0]) }
    }

    /// Les séances touchées se remettent-elles comme avant ?
    func fits(_ plan: TrainingPlan, today: String, isLocked: (String) -> Bool) -> Bool {
        guard plan.planId == planId else { return false }
        let now = Dictionary(plan.sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return slots.allSatisfy { slot in
            now[slot.id] == slot.after && !isLocked(slot.id)
                && [slot.before, slot.after].compactMap { $0 }.allSatisfy { $0.date >= today }
        }
    }

    /// Une séance dure ajoutée à la demande reviendrait : le coach ne pourrait plus l'alléger.
    var bringsBackHardExtra: Bool {
        slots.contains { slot in slot.before.map { $0.isGenerated && ($0.countsAsHard || $0.loadsLegs) } ?? false }
    }

    /// Le plan sans ce changement.
    func removed(from plan: TrainingPlan) -> TrainingPlan {
        var result = plan
        if let header = whole?.header {
            result = header
            // Toujours en avant : un plan plus ancien ne reprend pas sa place ailleurs.
            result.version = plan.version + 1
            result.sessions = plan.sessions
        }
        let touched = Dictionary(slots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let present = Set(result.sessions.map(\.id))
        result.sessions = result.sessions.compactMap { s in touched[s.id].map(\.before) ?? s }
            + slots.filter { !present.contains($0.id) }.compactMap(\.before)
        return result
    }
}
