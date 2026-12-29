// SafetyMargins.swift — coach local (#168) : les marges de prudence, normales ou allégées (réglage « Garde-fous »).
//
// Normales par défaut. Allégées, à la demande de l'utilisateur : le plan monte plus vite et accepte plus d'effort dur,
// et l'estimation du risque de blessure ne freine plus rien. Ne changent jamais : douleur notée, grosse fatigue ou
// récupération très basse, semaine vraiment trop chargée, reprise après un arrêt, semaines légères et affûtage.

import Foundation

struct SafetyMargins: Equatable {
    /// Dépassement permis de la plus longue course des 30 derniers jours.
    var longestRunSpike = LoadPlanner.longestRunSpike
    /// Part du temps de course en effort dur.
    var hardShare = IntervalPlanner.maxHardShare
    /// Dose dure de la première semaine (« Soutenu » et « Intense » : `firstHardPushed`), puis hausse par étape.
    var firstHard = HardDose.firstWeek, firstHardPushed = HardDose.firstWeekPushed, hardStep = HardDose.weeklyStep
    /// L'estimation apprise du risque de blessure (#166) peut-elle alléger la semaine ?
    var usesInjuryRisk = true

    static let normal = SafetyMargins()
    static let light = SafetyMargins(longestRunSpike: 0.20, hardShare: 0.30, firstHard: 30, firstHardPushed: 40, hardStep: 15,
                                     usesInjuryRisk: false)
}

extension PlanSettings {
    var lightGuards: Bool { lightGuardsFrom != nil }
    /// Marges choisies aujourd'hui.
    var margins: SafetyMargins { lightGuards ? .light : .normal }

    /// Marges de la semaine qui commence le lundi `monday` : allégées à partir du changement seulement.
    func margins(forWeek monday: Date) -> SafetyMargins {
        lightGuardsFrom.map { $0 <= PlanCalendar.string(monday) } ?? false ? .light : .normal
    }
}
