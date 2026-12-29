// GoalCard.swift — un objectif du plan et ses chiffres : départ, actuel, cible, échéance.

import SwiftUI

struct GoalCard: View {
    let goal: PlanGoal
    /// Dans une carte repliable : sans cadre ni petit titre « Objectif ».
    var embedded = false

    var body: some View {
        let content = VStack(alignment: .leading, spacing: Space.m) {
            if !embedded {
                Eyebrow(text: "Objectif")
            }
            HStack(alignment: .firstTextBaseline) {
                Text(goal.title).font(.text).foregroundStyle(Theme.text)
                Spacer(minLength: Space.s)
                if let days = goal.daysLeft {
                    Text(days >= 0 ? "J-\(days)" : "Échu")
                        .font(.strong)
                        .foregroundStyle(Theme.text)
                }
            }
            if let progress = goal.progress {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.track)
                        Capsule()
                            .fill(Theme.text)
                            .frame(width: geo.size.width * CGFloat(min(max(progress, 0), 1)))
                    }
                }
                .frame(height: Theme.guidedProgressHeight)
                Text("Progression \(Int((progress * 100).rounded())) %")
                    .font(.small).foregroundStyle(Theme.muted)
            }
            HStack(spacing: Space.s) {
                if let baseline = goal.shownBaseline { stat("Départ", baseline) }
                if let current = goal.shownCurrent { stat("Actuel", current) }
                if let target = goal.shownTarget { stat("Cible", target) }
            }
            if let deadline = goal.deadline {
                Text("Échéance : \(deadline.formatted(date: .long, time: .omitted))")
                    .font(.small).foregroundStyle(Theme.muted)
            }
        }
        if embedded {
            content
        } else {
            content.card()
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Space.hairline) {
            Text(label).font(.label).foregroundStyle(Theme.muted)
            Text(value).font(.label).foregroundStyle(Theme.text).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(embedded ? 0 : Space.s)
        .background(embedded ? Color.clear : Theme.card2, in: RoundedRectangle(cornerRadius: Radius.xs, style: .continuous))
    }
}
