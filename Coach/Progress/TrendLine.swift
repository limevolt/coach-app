// TrendLine.swift — une courbe épaisse, dessinée d'un trait (#285) : progrès par sport, cœur d'une séance.

import SwiftUI

struct TrendShape: Shape {
    /// Hauteurs de 0 (bas) à 1 (haut).
    let heights: [Double]

    func path(in rect: CGRect) -> Path {
        let points = Self.points(heights, in: rect)
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for (a, b) in zip(points, points.dropFirst()) {
            // Arrondi doux, sans jamais dépasser la valeur mesurée.
            let middle = (a.x + b.x) / 2
            path.addCurve(to: b, control1: CGPoint(x: middle, y: a.y), control2: CGPoint(x: middle, y: b.y))
        }
        return path
    }

    static func points(_ heights: [Double], in rect: CGRect) -> [CGPoint] {
        guard heights.count > 1 else { return heights.map { CGPoint(x: rect.maxX, y: rect.maxY - $0 * rect.height) } }
        return heights.enumerated().map { i, h in
            CGPoint(x: rect.minX + rect.width * CGFloat(i) / CGFloat(heights.count - 1), y: rect.maxY - h * rect.height)
        }
    }
}

struct TrendLine: View {
    let heights: [Double]
    /// Un point par valeur ; blanc sur celle qu'on regarde, la dernière sinon.
    var showsPoints = false
    /// Sans un point par valeur : seulement celui qu'on regarde.
    var marksSelected = false
    var selected: Int?
    /// Le point le plus proche du doigt.
    var onSelect: ((Int) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    var body: some View {
        GeometryReader { geometry in
            let inset = showsPoints || marksSelected ? Theme.curveDot / 2 : Theme.curveStroke / 2
            let rect = CGRect(origin: .zero, size: geometry.size).insetBy(dx: inset, dy: inset)
            let points = TrendShape.points(heights, in: rect)
            ZStack {
                TrendShape(heights: heights).path(in: rect)
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(Theme.onAccent, style: StrokeStyle(lineWidth: Theme.curveStroke, lineCap: .round, lineJoin: .round))
                if showsPoints {
                    ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                        Circle().fill(Theme.onAccent).frame(width: Theme.curvePoint, height: Theme.curvePoint).position(point)
                    }
                    .opacity(drawn ? 1 : 0)
                }
                if showsPoints || marksSelected {
                    if let shown = selected.flatMap({ points.indices.contains($0) ? points[$0] : nil }) ?? points.last {
                        Circle().fill(Theme.text)
                            .overlay(Circle().strokeBorder(Theme.onAccent, lineWidth: Theme.curveDotStroke))
                            .frame(width: Theme.curveDot, height: Theme.curveDot)
                            .position(shown)
                            .animation(reduceMotion ? nil : .snappy, value: selected)
                    }
                }
            }
            .contentShape(Rectangle())
            .modifier(TrendTouch(points: points, onSelect: onSelect))
        }
        .frame(height: Theme.curveHeight)
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 1.1)) { drawn = true } }
    }
}

/// Toucher ou glisser de côté choisit un point ; de haut en bas, la page défile comme partout.
private struct TrendTouch: ViewModifier {
    let points: [CGPoint]
    let onSelect: ((Int) -> Void)?

    func body(content: Content) -> some View {
        if let onSelect {
            content
                .onTapGesture { pick($0.x, onSelect) }
                .simultaneousGesture(DragGesture(minimumDistance: Space.m).onChanged { drag in
                    guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                    pick(drag.location.x, onSelect)
                })
        } else { content }
    }

    private func pick(_ x: CGFloat, _ select: (Int) -> Void) {
        guard let nearest = points.indices.min(by: { abs(points[$0].x - x) < abs(points[$1].x - x) }) else { return }
        select(nearest)
    }
}
