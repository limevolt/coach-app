// RunSteps.swift — déroulé d'une course (échauffement, blocs, retour au calme), avec la durée ou la
// distance et la zone ou l'allure visée. Partagé par le détail de séance et la page « Course en cours » (#152).

import SwiftUI

struct RunStepsList: View {
    let run: RunWorkout

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let warmup = run.warmup {
                stepCard(title: "Échauffement", detail: warmup.label)
            }
            ForEach(Array(run.blocks.enumerated()), id: \.offset) { _, block in
                VStack(alignment: .leading, spacing: Space.s) {
                    // « 6 répétitions » plutôt que « 6 × » (retour du propriétaire) ; pas de titre pour un bloc unique.
                    if block.iterations > 1 {
                        Text("\(block.iterations) répétitions")
                            .font(.number)
                            .foregroundStyle(Theme.text)
                    }
                    ForEach(Array(block.steps.enumerated()), id: \.offset) { _, step in
                        HStack(spacing: Space.s) {
                            // Plein = effort, vide = récup (jamais la couleur seule).
                            Circle()
                                .fill(step.purpose == "recovery" ? Color.clear : Theme.text)
                                .overlay(Circle().strokeBorder(Theme.text, lineWidth: Theme.controlStrokeWidth))
                                .frame(width: Theme.stepDot, height: Theme.stepDot)
                            Text("\(step.purpose == "recovery" ? "Récup" : "Effort") · \(step.label)")
                                .font(.detail)
                                .foregroundStyle(Theme.text)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .block()
            }
            if let cooldown = run.cooldown {
                stepCard(title: "Retour au calme", detail: cooldown.label)
            }
        }
    }

    private func stepCard(title: String, detail: String) -> some View {
        HStack {
            Text(title).font(.detailStrong).foregroundStyle(Theme.text)
            Spacer()
            Text(detail).font(.detail).foregroundStyle(Theme.muted)
        }
        .block()
    }
}
