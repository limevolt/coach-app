// CoachMark.swift — la bulle du coach (#285) : la même que sur l'icône de l'app, pointe en bas à droite.

import SwiftUI

/// Les trois traits penchés du coach, dans un cadre de 346 × 280.
struct CoachLines: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 346, rect.height / 280)
        let bars = [CGRect(x: 108, y: 0, width: 238, height: 62), CGRect(x: 0, y: 109, width: 331, height: 62),
                    CGRect(x: 79, y: 218, width: 202, height: 62)]
        var path = Path()
        for bar in bars { path.addRoundedRect(in: bar, cornerSize: CGSize(width: 14, height: 14)) }
        let slant = CGFloat(tan(10 * Double.pi / 180))
        return path
            .applying(CGAffineTransform(a: 1, b: 0, c: -slant, d: 1, tx: 140 * slant, ty: 0))
            .applying(CGAffineTransform(translationX: -173, y: -140))
            .applying(CGAffineTransform(scaleX: scale, y: scale))
            .applying(CGAffineTransform(translationX: rect.midX, y: rect.midY))
    }
}

/// Forme d'une bulle : arrondie partout sauf à sa pointe.
struct BubbleShape: InsettableShape {
    var radius: CGFloat = 24
    /// Pointe en bas à droite (le coach) ou en bas à gauche.
    var trailingTip = true
    private var inset: CGFloat = 0

    init(radius: CGFloat = 24, trailingTip: Bool = true) {
        self.radius = radius
        self.trailingTip = trailingTip
    }

    func path(in rect: CGRect) -> Path {
        let r = max(0, radius - inset), tip = max(0, radius * 0.29 - inset)
        return UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: trailingTip ? r : tip,
                                      bottomTrailingRadius: trailingTip ? tip : r, topTrailingRadius: r, style: .continuous)
            .path(in: rect.insetBy(dx: inset, dy: inset))
    }

    func inset(by amount: CGFloat) -> BubbleShape {
        var copy = self
        copy.inset += amount
        return copy
    }
}

/// La bulle du coach : mangue sur le noir, contour noir sur la mangue. Décorative : le texte est à côté.
struct CoachMark: View {
    /// La même que la bulle qui ouvre la conversation, partout.
    var size: CGFloat = Theme.coachBubble
    var onAccent = false

    var body: some View {
        CoachLines()
            .fill(Theme.onAccent)
            .frame(width: size * 0.55, height: size * 0.45)
            .frame(width: size, height: size)
            .background { if !onAccent { BubbleShape(radius: size / 2).fill(Theme.accent) } }
            .overlay { if onAccent { BubbleShape(radius: size / 2).strokeBorder(Theme.onAccent, lineWidth: Theme.selectionStroke) } }
            .accessibilityHidden(true)
    }
}
