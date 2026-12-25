// RunCarry.swift — un plan en cours refait par une nouvelle version du coach repart de ce qu'il prévoyait (#177).
// Le recalcul refait tout le plan depuis son début : si la nouvelle version monte plus vite, toutes les hausses des
// semaines déjà passées, jamais courues, arriveraient d'un coup lundi prochain.

import Foundation

struct RunCarry: Codable, Equatable {
    /// Lundi de la première semaine refaite ("AAAA-MM-JJ").
    var monday: String
    /// Volume et sortie longue d'où repartir : la dernière semaine normale de l'ancien plan.
    var runMinutes: Int
    var longest: Int
    /// Courses de cette semaine-là.
    var runs: Int
    /// Lundi de la dernière semaine où une course s'est ajoutée (4 semaines au plus avant), ou de la première semaine
    /// refaite si des courses trop courtes y passent à 30 min : semaines stables et prochain ajout se comptent de là.
    var addedOn: String?

    /// `old` : le plan d'avant les ajustements du coach et les choix de l'utilisateur. `increase` : hausse permise par semaine. Rien si le plan refait ne monte pas trop vite, ou si un
    /// changement de réglages plus récent fixe déjà le départ (`PlanRamp`).
    static func measured(old: [PlannedSession], generated: GeneratedPlan, cut: Date, settings: PlanSettings,
                         increase: Double = CoachMemory.maxWeeklyIncrease, sparedZones: Set<BodyZone>) -> RunCarry? {
        func normal(_ w: GeneratedWeek) -> Bool {
            !w.week.isDeload && w.week.phase != .taper && w.week.phase != .maintenance && !w.isPartial
        }
        let before = generated.weeks.filter { normal($0) && $0.week.monday < cut }
        guard let last = before.last, let next = generated.weeks.first(where: { normal($0) && $0.week.monday >= cut }) else { return nil }
        let lastKey = PlanCalendar.string(last.week.monday)
        if let ramp = settings.ramp, ramp.monday >= lastKey { return nil }
        if let carry = settings.runCarry, carry.monday > lastKey { return nil }
        func runs(_ w: GeneratedWeek, in list: [PlannedSession]) -> [PlannedSession] {
            let from = PlanCalendar.string(w.week.monday)
            guard let end = PlanCalendar.calendar.date(byAdding: .day, value: 7, to: w.week.monday) else { return [] }
            let to = PlanCalendar.string(end)
            return list.filter { $0.type == .run && !$0.isGenerated && $0.date >= from && $0.date < to }
        }
        func total(_ list: [PlannedSession]) -> Int { list.reduce(0) { $0 + ($1.plannedMinutes ?? 0) } }
        func longest(_ list: [PlannedSession]) -> Int { list.compactMap(\.plannedMinutes).max() ?? 0 }
        // La plus grosse des 2 dernières semaines normales : une séance supprimée ne fait pas baisser tout le plan.
        let planned = before.suffix(2).map { runs($0, in: old) }.max { total($0) < total($1) } ?? []
        let redone = runs(last, in: generated.plan.sessions)
        let raw = total(planned), rawLong = longest(planned), redoneRaw = total(redone)
        // L'ancien plan n'est pas en retard sur le nouveau calcul (même version du coach, par exemple) : rien à faire.
        guard raw > 0, redoneRaw > raw || longest(redone) > rawLong else { return nil }
        // Courses trop courtes : elles passent à une durée utile (30 min, 25 au moins à côté de la sortie longue), dans la
        // limite d'une course ajoutée (+25 min ou +30 %).
        let usual = min(PlanGenerator.usualRunMinutes, settings.sessionMinutes)
        let extra = min(PlanGenerator.addedRunMinutes, settings.sessionMinutes)
        let useful = planned.count < 2 ? usual : usual + extra * (planned.count - 2) + max(usual, rawLong)
        let most = max(Double(raw) * (1 + PlanGenerator.addedRunIncrease), Double(raw + PlanGenerator.addedRunMinutes))
        // « Doux », 50 ans et plus : pas plus que 4 semaines de hausse, comme pour une course ajoutée.
        let gentle = Double(raw) * pow(1 + increase, Double(PlanGenerator.weeksBetweenAddedRuns))
        let raised = min(max(planned.count * usual, useful),
                         Int(planned.count == 1 || increase >= CoachMemory.maxWeeklyIncrease ? most : min(most, gentle)))
        let after = runs(next, in: generated.plan.sessions)
        guard total(after) > max(raised, raw + 5, Int(Double(raw) * (1 + CoachMemory.maxWeeklyIncrease)))
                || longest(after) > max(usual, rawLong + 5, Int(Double(rawLong) * (1 + CoachMemory.maxWeeklyIncrease))) else { return nil }
        // Zone à ménager : la durée d'avant la baisse de 20 % (le moteur la refait).
        let full = planned.map { s -> Int in
            let minutes = s.plannedMinutes ?? 0
            let kind: SessionKind? = PlanChangePlanner.slot(s) == .longRun ? .longRunEasy : (PlanChangePlanner.slot(s) == .easyRun ? .easyRun : nil)
            guard let kind, !kind.stressedZones.isDisjoint(with: sparedZones) else { return minutes }
            return Int((Double(minutes) / 0.8 / 5).rounded(.up)) * 5
        }
        let since = PlanCalendar.calendar.date(byAdding: .day, value: -7 * PlanGenerator.weeksBetweenAddedRuns, to: cut) ?? cut
        var added: Date?
        for (a, b) in zip(before, before.dropFirst()) where b.week.monday >= since {
            let count = runs(a, in: old).count
            if count > 0, runs(b, in: old).count > count { added = b.week.monday }
        }
        if raised > raw { added = cut }
        return RunCarry(monday: PlanCalendar.string(cut),
                        runMinutes: max(full.reduce(0, +), raised), longest: full.max() ?? rawLong,
                        runs: planned.count, addedOn: added.map { PlanCalendar.string($0) })
    }
}
