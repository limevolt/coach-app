// PlanRecalc.swift — « Recalculer le plan » (#191, maquette « Coach — recalculer le plan (#191) », validée le
// 11/12/2026). Les séances qui restent sont refaites par la version actuelle du moteur, avec les mêmes réglages
// et tout ce que le coach sait (mémoire, point de départ). Le passé et les séances faites ne bougent pas ;
// la charge de la semaine (modèle de progression, risque de blessure, récupération) est réappliquée ensuite,
// comme après tout changement du plan. Rien ne change avant « Appliquer » : `PlanDiff` dit ce qui changerait.

import Foundation

/// Version du moteur qui écrit les séances. À augmenter dans chaque lot qui change la façon dont les
/// séances sont générées : un plan calculé par une version plus ancienne affiche « Nouveau » sur la ligne
/// « Recalculer ». Un plan sans version enregistrée (créé avant #191) compte comme la version 1.
enum CoachEngine {
    static let version = 2
}

extension PlanChangePlanner {
    /// Mêmes réglages, nouvelle version du moteur, dès demain : le passé, les séances faites et celles
    /// d'aujourd'hui (peut-être déjà sur la montre, allégées ou commencées) ne bougent pas.
    /// `base` : le plan sans les changements du coach (`PlanStore.planBeforeAdaptations`), qui seront réappliqués.
    func recalculateAll(plan: TrainingPlan, base: TrainingPlan? = nil, done: Set<String> = [],
                        today: Date = .now) throws -> PlanChangeResult {
        guard matches(plan) else { throw PlanChangeError.notCoachPlan }
        guard effectWeek(today: today) != nil else { throw PlanChangeError.notAllowed(.planOver) }
        let todayKey = PlanCalendar.string(PlanCalendar.calendar.startOfDay(for: today))
        let keep = done.union(plan.sessions.filter { $0.date == todayKey }.map(\.id))
        return try recalculate(with: settings, plan: plan, done: keep, today: today, base: base)
    }
}

/// Une séance à venir qui change avec le recalcul.
struct SessionChange: Equatable {
    enum Kind: Equatable {
        case changed(String)
        case added
        case removed
    }

    /// La nouvelle séance (l'ancienne quand elle est retirée).
    var session: PlannedSession
    var kind: Kind

    /// Ligne grise sous le titre.
    var detail: String {
        switch kind {
        case .changed(let text): return text
        case .added: return "Nouvelle séance"
        case .removed: return "Retirée"
        }
    }
}

enum PlanDiff {
    /// Ce qui change dans les séances à venir. Même jour et même type : c'est la même séance, modifiée ou
    /// non ; sinon elle est nouvelle ou retirée. `keptIds` : le passé et les séances faites (inchangés).
    static func changes(from old: [PlannedSession], to new: [PlannedSession], keptIds: Set<String>) -> [SessionChange] {
        let before = old.filter { !keptIds.contains($0.id) }
        let after = new.filter { !keptIds.contains($0.id) }
        var unmatched = before
        var result: [SessionChange] = []
        for s in after {
            // Même jour et même type d'abord ; sinon même identifiant et même type (séance déplacée).
            let i = unmatched.firstIndex { $0.date == s.date && $0.type == s.type }
                ?? unmatched.firstIndex { $0.id == s.id && $0.title == s.title }
            if let i {
                let o = unmatched.remove(at: i)
                if !sameContent(o, s) { result.append(SessionChange(session: s, kind: .changed(describe(from: o, to: s)))) }
            } else {
                result.append(SessionChange(session: s, kind: .added))
            }
        }
        result += unmatched.map { SessionChange(session: $0, kind: .removed) }
        return result.enumerated()
            .sorted { ($0.element.session.date, $0.offset) < ($1.element.session.date, $1.offset) }
            .map(\.element)
    }

    /// Même contenu, à l'identifiant et à la note du coach près.
    static func sameContent(_ a: PlannedSession, _ b: PlannedSession) -> Bool {
        var a = a
        a.id = b.id
        a.coachNote = b.coachNote
        a.originalDate = b.originalDate
        return a == b
    }

    /// Séances à venir, avant et après : le total affiché (« N séances sur M à venir »).
    static func upcomingCount(old: [PlannedSession], new: [PlannedSession], keptIds: Set<String>,
                              changes: [SessionChange]) -> Int {
        new.filter { !keptIds.contains($0.id) }.count + changes.filter { $0.kind == .removed }.count
    }

    /// Le changement le plus parlant, en quelques mots.
    static func describe(from old: PlannedSession, to new: PlannedSession) -> String {
        if old.date != new.date { return "Déplacée (avant : \(old.dateLabel))" }
        if let o = old.circuit, let n = new.circuit {
            let rotates: ([Exercise]) -> Bool = { list in list.contains { !($0.perRound ?? []).isEmpty } }
            if rotates(n.exercises) && !rotates(o.exercises) { return "Exercices différents à chaque tour" }
            if o.workSec != n.workSec || o.restSec != n.restSec {
                return "Intervalles \(n.workSec) s / \(n.restSec) s"
            }
            if o.rounds != n.rounds { return "\(o.rounds) → \(n.rounds) tours" }
        }
        if let a = old.plannedMinutes, let b = new.plannedMinutes, a != b {
            return "\(minutesText(a)) → \(minutesText(b))"
        }
        if old.title != new.title { return "Avant : \(old.title)" }
        return "Contenu ajusté"
    }

    /// « 45 min », « 1 h », « 1 h 05 ».
    static func minutesText(_ minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h " + String(format: "%02d", rest)
    }
}
