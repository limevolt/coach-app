// HeartCurveView.swift — le cœur pendant une séance, avec ses chiffres (#285) : le plus haut, l'échelle à droite, le temps
// dessous. Toucher ou glisser sur la courbe lit un autre moment.

import SwiftUI

struct HeartCurveView: View {
    let curve: HeartCurve
    /// Moment touché ; nil : le plus haut.
    @State private var selected: Int?

    private var shown: Int { selected ?? curve.peak }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Ton cœur pendant la séance").font(.detailStrong)
                (Text("\(curve.beats(shown))").font(.number) + Text(" " + curve.caption(shown)).font(.detailStrong))
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: Space.s) {
                VStack(spacing: Space.xs) {
                    TrendLine(heights: curve.heights, marksSelected: true, selected: shown, onSelect: { selected = $0 })
                        .background { scale { _ in Rectangle().fill(Theme.onAccent).frame(height: Theme.curveGridStroke).opacity(Theme.curveGridOpacity) } }
                    times
                }
                // La colonne prend la largeur du plus long repère.
                Text("000").font(.detailStrong).monospacedDigit().hidden()
                    .frame(height: Theme.curveHeight)
                    .overlay { scale { Text("\($0)").font(.detailStrong).monospacedDigit() } }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ton cœur pendant la séance")
        .accessibilityValue("\(curve.beats(shown)) \(curve.caption(shown))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: selected = min(curve.bpm.count - 1, shown + 1)
            case .decrement: selected = max(0, shown - 1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("courbe-coeur")
        .sensoryFeedback(.selection, trigger: selected)
    }

    /// Un repère par valeur ronde, à sa hauteur sur la courbe.
    private func scale(@ViewBuilder _ mark: @escaping (Int) -> some View) -> some View {
        GeometryReader { geometry in
            let inset = Theme.curveDot / 2
            ForEach(curve.ticks, id: \.self) { tick in
                mark(tick).position(x: geometry.size.width / 2,
                                    y: geometry.size.height - inset - curve.height(Double(tick)) * (geometry.size.height - 2 * inset))
            }
        }
        .accessibilityHidden(true)
    }

    private var times: some View {
        HStack(spacing: 0) {
            Text("0").frame(maxWidth: .infinity, alignment: .leading)
            Text("\(curve.minutes / 2)")
            Text("\(curve.minutes) min").frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.detailStrong).monospacedDigit().lineLimit(1)
    }
}
