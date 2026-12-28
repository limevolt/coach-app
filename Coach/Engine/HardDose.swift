// HardDose.swift — coach local (#168) : dose d'effort dur de la semaine dans le plan généré.
//
// Les études qui font le plus progresser (Nuuttila 2022, Esfarjani et Laursen 2007) donnent 30 à 47 min d'effort soutenu ou
// dur par semaine. Le plan y va par étapes (valeurs de départ, relecture entraîneur du 28/12/2026) :
// - première semaine : 20 min au plus, 30 en « Soutenu » et « Intense » ;
// - ensuite 10 min de plus au plus que la meilleure des dernières semaines de progression ;
// - jamais plus du quart du temps de course.
// On raccourcit d'abord le seuil, puis les intervalles longs, puis les courts. Côtes, escaliers et trail ne changent pas.

import Foundation

enum HardDose {
    static let firstWeek = 20.0, firstWeekPushed = 30.0
    static let weeklyStep = 10.0

    /// Effort dur d'une course du plan, en minutes ; le trail et les escaliers en continu (zone 3) ont leurs propres règles.
    static func minutes(_ s: PlannedSession) -> Double {
        if s.title == SessionKind.trailRun.label || s.title == SessionKind.stairsEndurance.label { return 0 }
        return IntervalPlanner.hardMinutes(of: s)
    }

    static func budget(run: Double, recent: Double?, intensity: PlanIntensity, margins: SafetyMargins = .normal) -> Double {
        let step = recent.map { $0 + margins.hardStep } ?? 0
        return min(run * margins.hardShare, max(step, intensity > .moderate ? margins.firstHardPushed : margins.firstHard))
    }

    /// Limite de chaque séance pour tenir dans la dose, nil si elle ne change pas.
    static func limits(kinds: [SessionKind], hard: [Double], budget: Double) -> [Double?] {
        var result = [Double?](repeating: nil, count: kinds.count)
        var excess = hard.reduce(0, +) - budget
        for (kind, least) in [(SessionKind.tempo, 12.0), (.longIntervals, 8), (.shortIntervals, 8)] {
            for i in kinds.indices where kinds[i] == kind && excess > 0.5 && hard[i] > least {
                let limit = max(least, (hard[i] - excess).rounded(.down))
                result[i] = limit
                excess -= hard[i] - limit
            }
        }
        return result
    }
}
