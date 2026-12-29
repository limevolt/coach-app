// SportSymbol.swift — les symboles des sports (refonte, #284) : un sport se reconnaît à son symbole
// et à son nom, plus à sa couleur. Le symbole a la couleur du texte voisin.
// Sports venus d'une autre app : SF Symbols `figure.*` (ActivityCatalog).

import SwiftUI

enum Sport: Hashable {
    case run, strength, cross, stairs

    init(_ type: SessionType) {
        switch type {
        case .run: self = .run
        case .strength: self = .strength
        case .circuit: self = .cross
        }
    }
}

extension PlannedSession {
    var sport: Sport { isStairs || isHillsOrStairs ? .stairs : Sport(type) }
}

/// Symbole d'un sport, à la taille du texte. Décoratif : le nom du sport est toujours écrit ou dit à côté.
struct SportSymbol: View {
    let sport: Sport
    /// Largeur ; `scales` : suit la taille du texte choisie dans les réglages.
    var size: CGFloat = 18
    var scales = true
    @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 1

    init(_ sport: Sport, size: CGFloat = 18, scales: Bool = true) {
        self.sport = sport
        self.size = size
        self.scales = scales
    }

    var body: some View {
        let width = size * (scales ? unit : 1)
        SportShape(sport: sport)
            .frame(width: width, height: width * 0.77)
            .accessibilityHidden(true)
    }
}

/// Petit titre précédé du symbole du sport (« Aujourd'hui · Course »).
struct SportEyebrow: View {
    let text: String
    var sport: Sport?
    var color: Color = Theme.text

    var body: some View {
        HStack(spacing: Space.s) {
            if let sport { SportSymbol(sport).foregroundStyle(color) }
            Eyebrow(text: text, color: color)
        }
    }
}

private struct SportShape: Shape {
    let sport: Sport

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, corner = w * 0.04
        var path = Path()
        func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, turn: Double = 0) {
            let box = CGRect(x: x * w, y: y * h, width: width * w, height: height * h)
            let shape = Path(roundedRect: box, cornerRadius: corner)
            path.addPath(turn == 0 ? shape : shape.applying(
                CGAffineTransform(translationX: box.midX, y: box.midY).rotated(by: turn * .pi / 180)
                    .translatedBy(x: -box.midX, y: -box.midY)))
        }
        func polygon(_ x: CGFloat, _ width: CGFloat, _ points: [(CGFloat, CGFloat)]) {
            var shape = Path()
            shape.addLines(points.map { CGPoint(x: (x + $0.0 * width) * w, y: $0.1 * h) })
            shape.closeSubpath()
            path.addPath(shape)
        }
        switch sport {
        case .run:   // trois chevrons
            for x in [-0.02, 0.27, 0.56] as [CGFloat] {
                polygon(x, 0.46, [(0, 0), (0.44, 0), (1, 0.5), (0.44, 1), (0, 1), (0.56, 0.5)])
            }
        case .strength:   // haltère
            bar(0.06, 0.06, 0.20, 0.88)
            bar(0.20, 0.38, 0.60, 0.24)
            bar(0.74, 0.06, 0.20, 0.88)
        case .cross:   // étoile
            for turn in [0.0, 60, -60] { bar(0.40, -0.08, 0.20, 1.16, turn: turn) }
        case .stairs:   // marches
            polygon(0.02, 0.96, [(0, 0.72), (0.30, 0.72), (0.30, 0.38), (0.62, 0.38), (0.62, 0), (1, 0), (1, 0.28),
                                 (0.80, 0.28), (0.80, 0.66), (0.48, 0.66), (0.48, 1), (0, 1)])
        }
        // Penché vers l'avant, comme les titres.
        let slant = CGFloat(tan(10 * Double.pi / 180))
        return path.applying(CGAffineTransform(a: 1, b: 0, c: -slant, d: 1, tx: slant * h / 2, ty: 0))
            .offsetBy(dx: rect.minX, dy: rect.minY)
    }
}
