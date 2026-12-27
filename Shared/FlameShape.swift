// FlameShape.swift — la flamme de Coach (#285) : semaines actives et semaine parfaite.
// Dessinée dans un cadre de 38 × 46 ; le cœur est un trou (`eoFill`), il prend la couleur du fond.

import SwiftUI

struct FlameShape: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 38, rect.height / 46)
        let origin = CGPoint(x: rect.midX - 19 * scale, y: rect.midY - 23 * scale)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin.x + x * scale, y: origin.y + y * scale) }
        var path = Path()
        path.move(to: p(20, 2))
        path.addCurve(to: p(35, 29), control1: p(23, 11), control2: p(35, 16))
        path.addArc(center: p(19, 29), radius: 16 * scale, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        path.addCurve(to: p(10, 14), control1: p(3, 22), control2: p(7, 18))
        path.addCurve(to: p(15, 20), control1: p(11, 18), control2: p(13, 19))
        path.addCurve(to: p(20, 2), control1: p(17, 14), control2: p(16, 8))
        path.closeSubpath()
        path.move(to: p(20, 22))
        path.addCurve(to: p(27, 34), control1: p(22, 27), control2: p(27, 29))
        path.addArc(center: p(19, 34), radius: 8 * scale, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        path.addCurve(to: p(15, 26), control1: p(11, 30), control2: p(14, 28))
        path.addCurve(to: p(18, 28), control1: p(16, 28), control2: p(17, 28))
        path.addCurve(to: p(20, 22), control1: p(19, 26), control2: p(19, 24))
        path.closeSubpath()
        return path
    }
}

/// Flamme à taille fixe, décorative : le texte à côté dit toujours la même chose.
struct Flame: View {
    var height: CGFloat = 46

    var body: some View {
        FlameShape()
            .fill(style: FillStyle(eoFill: true))
            .frame(width: height * 38 / 46, height: height)
            .accessibilityHidden(true)
    }
}
