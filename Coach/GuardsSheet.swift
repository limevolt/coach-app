// GuardsSheet.swift — le réglage « Garde-fous » (#168) : activés par défaut, ou allégés pour progresser plus vite.

import SwiftUI

struct GuardsSheet: View {
    let planner: PlanChangePlanner
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var light: Bool
    @State private var working = false
    @State private var errorMessage: String?

    init(planner: PlanChangePlanner) {
        self.planner = planner
        _light = State(initialValue: planner.settings.lightGuards)
    }

    private var current: Bool { planner.settings.lightGuards }

    var body: some View {
        PlanChangeSheet(title: "Garde-fous", canApply: light != current, working: working,
                        errorMessage: errorMessage, apply: apply) {
            VStack(spacing: Space.m) {
                RadioRow(title: "Activés", detail: "Je monte pas à pas, et je freine dans le doute.", isOn: !light,
                         tag: current ? nil : "Actuel", enabled: !working) { light = false }
                RadioRow(title: "Allégés", detail: "Plus d'effort dur, et moins de freins quand tu es en forme.", isOn: light,
                         tag: current ? "Actuel" : nil, note: light ? "Le risque de te blesser augmente." : nil,
                         enabled: !working) { light = true }
            }
            .sensoryFeedback(.selection, trigger: light)
            InfoLine(text: "Douleur, grosse fatigue ou reprise : je freine toujours.")
        }
    }

    private func apply() {
        guard !working else { return }
        working = true
        errorMessage = nil
        let choice = light
        Task {
            errorMessage = await applyChange(store: store) { planner, plan, done, now in
                try planner.change(lightGuards: choice, plan: plan, done: done, today: now)
            }
            working = false
            if errorMessage == nil { dismiss() }
        }
    }
}
