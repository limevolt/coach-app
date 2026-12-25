// PlanRecalc.swift — « Recalculer le plan » (#191, maquette « Coach — recalculer le plan (#191) », validée le
// 11/12/2026). Les séances qui restent sont refaites par la version actuelle du moteur, avec les mêmes réglages
// et tout ce que le coach sait (mémoire, point de départ). Le passé et les séances faites ne bougent pas ;
// la charge de la semaine (modèle de progression, risque de blessure, récupération) est réappliquée ensuite,
// comme après tout changement du plan. Depuis la ligne « Recalculer », rien ne change avant « Appliquer » : `PlanDiff` dit ce qui changerait.

import Foundation

/// Version du moteur qui écrit les séances. À augmenter dans chaque lot qui change la façon dont les
/// séances sont générées : un plan calculé par une version plus ancienne est refait tout seul à l'ouverture de l'app
/// (`PlanStore.updatePlanAfterAppUpdate`) ; tant que ce n'est pas fait, « Nouveau » sur la ligne « Recalculer ». Un plan sans version enregistrée (créé avant #191) compte comme la version 1.
/// Historique : 2 = tours de martial cross (#157) ; 3 = semaines allégées et affûtage plafonnés (#196) ;
/// 4 = test de niveau marqué comme test (#168, lot 3) ; 5 = sortie longue vraiment plus longue (#230).
/// 6 = allègements du risque sur les courses courtes et plafond recalculé (#175, #182).
/// 7 = mise en route composée en phase de base, affûtage gardé léger (#200).
/// 8 = petit volume qui monte par marches de 5 min au lieu de rester bloqué (#210).
/// 8 = objectif du plan, atelier cardio du martial cross (#177, #223, #224).
/// 9 = atelier renfo du martial cross en intervalles, repos propre à chaque exercice (#49).
/// 10 = tout ce qui précède réuni ; 11 = échauffement sans alerte des courses faciles (#178).
/// 12 = renfo en trois parties et records des WOD (#219).
/// 13 = renfo à la maison avec le matériel coché (#225).
/// 14 = affûtage du renfo et du circuit, séance clé 2 semaines sur 3, WOD du haut sans burpees (relecture d'ensemble).
/// 15 = footings de 30 min au moins, sortie longue qui ne recule pas, départ des courses vraiment faites (#177).
/// 16 = la course progresse aussi juste après une semaine allégée (#177).
enum CoachEngine {
    static let version = 16
}

/// Séance à venir que l'utilisateur a modifiée, ou que le coach a changée pour un autre sport : le recalcul
/// automatique la garde. `slot` : la séance du plan dont elle tient la place (nil : elle s'ajoute au plan).
struct ProtectedSession: Equatable {
    var id: String
    var slot: PlannedSession?
}

extension PlanChangePlanner {
    /// Le nouveau plan crée-t-il, autour d'une séance gardée, un doublon le même jour ou deux jours durs collés qui
    /// n'existaient pas ? Le moteur place ses séances sans connaître celles que l'utilisateur a déplacées.
    static func clashes(around ids: Set<String>, from old: [PlannedSession], to new: [PlannedSession],
                        cal: Calendar = .current) -> Bool {
        func others(_ list: [PlannedSession], _ s: PlannedSession, offset: Int, hardOnly: Bool) -> Int {
            guard let day = s.dayStart, let date = cal.date(byAdding: .day, value: offset, to: day) else { return 0 }
            return list.filter { $0.id != s.id && $0.dayStart == date && (!hardOnly || $0.countsAsHard) }.count
        }
        return new.contains { s in
            guard ids.contains(s.id) else { return false }
            if others(new, s, offset: 0, hardOnly: false) > others(old, s, offset: 0, hardOnly: false) { return true }
            guard s.countsAsHard else { return false }
            return [-1, 1].contains { others(new, s, offset: $0, hardOnly: true) > others(old, s, offset: $0, hardOnly: true) }
        }
    }

    /// Premier jour recalculé : lundi prochain (ou le début du plan s'il n'a pas commencé). La semaine en cours ne
    /// bouge pas : elle a sa charge, ses ajustements, et peut-être une séance déjà sur la montre.
    func recalcStart(today: Date) -> Date {
        let cal = PlanCalendar.calendar
        let nextMonday = cal.date(byAdding: .day, value: 7, to: PlanCalendar.monday(of: today)) ?? today
        guard let start = StrictDate.date(settings.startDate) else { return nextMonday }
        return max(nextMonday, cal.startOfDay(for: start))
    }

    /// Mêmes réglages, version actuelle du moteur : les semaines à partir de lundi prochain sont refaites comme à la
    /// création du plan. Le passé, la semaine en cours et les séances faites ne bougent pas. Avec la même version du
    /// moteur et les mêmes réglages, rien ne change (le calcul repart du plan prévu, pas de la semaine allégée).
    /// `protected` : séances à garder telles quelles après une mise à jour de l'app (vide pour « Recalculer »).
    /// `base` : seulement si le coach a changé de version, l'ancien plan d'avant les ajustements du coach et les choix de
    /// l'utilisateur (`PlanStore.planForCarry`). La nouvelle version repart de ses minutes de course
    /// (#177, `RunCarry`), au lieu de rattraper d'un coup les hausses des semaines passées.
    /// `recentRuns` : courses faites (#177) ; le plan repart d'elles si elles le font monter, jamais pour le baisser.
    func recalculateAll(plan: TrainingPlan, done: Set<String> = [], protected: [ProtectedSession] = [],
                        recentRuns: [LoadItem] = [], base: TrainingPlan? = nil, today: Date = .now) throws -> PlanChangeResult {
        guard matches(plan) else { throw PlanChangeError.notCoachPlan }
        try checkProfile()
        guard let startDay = StrictDate.date(settings.startDate) else { throw PlanChangeError.invalidPlan }
        let cut = recalcStart(today: today)
        guard effectWeek(today: cut) != nil else { throw PlanChangeError.notAllowed(.planOver) }
        var newSettings = settings
        // Ancien plan : le point de départ relu dans Santé est gardé, pour que les prochains calculs soient identiques.
        if newSettings.startingPoint == nil && settings.startLevel == .health { newSettings.startingPoint = start }

        var generated: GeneratedPlan
        do {
            // Le week-end gardé (séances déplacées comprises) compte pour les enchaînements du lundi.
            func generate(_ s: PlanSettings) throws -> GeneratedPlan {
                try PlanGenerator(settings: s, profile: profile, memory: memory, start: start,
                                  boundary: Self.boundary(of: plan.sessions, before: cut)).generate(today: startDay)
            }
            generated = try generate(newSettings)
            if let base, let carry = RunCarry.measured(old: base.sessions, generated: generated, cut: cut, settings: newSettings,
                                                       increase: min(memory.weeklyIncreaseLimit, settings.intensity.maxWeeklyIncrease,
                                                                     profile.maxWeeklyIncrease(week: PlanCalendar.string(cut))),
                                                       sparedZones: profile.sparedZones) {
                newSettings.runCarry = carry
                generated = try generate(newSettings)
            }
            if let anchor = RunAnchor.measured(items: recentRuns, cut: cut, event: settings.objective.eventDate, now: today) {
                func volume(_ g: GeneratedPlan) -> Int { g.weeks.filter { $0.week.monday >= cut }.reduce(0) { $0 + $1.runMinutes } }
                var real = newSettings
                real.runAnchor = anchor
                let fromRuns = try generate(real)
                if volume(fromRuns) > volume(generated) {
                    generated = fromRuns
                    newSettings = real
                }
            }
        } catch PlanGeneratorError.invalidSettings(let issues) {
            throw PlanChangeError.invalidSettings(issues)
        }

        let cutKey = PlanCalendar.string(cut)
        // Une séance ajoutée avec « Générer une séance » (#159) est un choix de l'utilisateur : elle reste.
        let protectedIds = Set(protected.map(\.id))
        let kept = plan.sessions.filter {
            $0.date < cutKey || done.contains($0.id) || $0.isGenerated || protectedIds.contains($0.id)
        }
        let keptIds = Set(kept.map(\.id))
        // Un identifiant déjà pris (séance faite en avance) est renommé.
        var used = keptIds
        var renewed = generated.plan.sessions.filter { $0.date >= cutKey }
        // Une séance gardée tient sa place : celle que le moteur a refaite pour le même créneau ne s'ajoute pas.
        for p in protected {
            guard let slot = p.slot, slot.date >= cutKey, kept.contains(where: { $0.id == p.id }) else { continue }
            if let i = renewed.firstIndex(where: { $0.date == slot.date && $0.type == slot.type })
                ?? renewed.firstIndex(where: { $0.date == slot.date }) {
                renewed.remove(at: i)
            }
        }
        let upcoming: [PlannedSession] = renewed
            // Séance faite en avance : gardée telle quelle, pas recréée sous un autre identifiant.
            .filter { s in !kept.contains { $0.id == s.id && $0.date == s.date } }
            .map { s in
                var s = s
                if used.contains(s.id) {
                    var n = 2
                    while used.contains("\(s.id)-v\(n)") { n += 1 }
                    s.id = "\(s.id)-v\(n)"
                }
                used.insert(s.id)
                return s
            }

        var newPlan = plan
        newPlan.version = plan.version + 1
        newPlan.sessions = (kept + upcoming).enumerated()
            .sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }
            .map(\.element)
        guard newPlan.validationErrors().isEmpty,
              Set(newPlan.sessions.map(\.id)).count == newPlan.sessions.count else { throw PlanChangeError.invalidPlan }
        return PlanChangeResult(plan: newPlan, settings: newSettings, keptIds: keptIds)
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
            if o.exercises.count != n.exercises.count {
                return "\(o.exercises.count) → \(n.exercises.count) exercices par tour"
            }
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
