// BadgeView.swift — le dossard d'un badge (#220) et ses six finitions, de la plus courante à la plus rare.
// Dessiné dans un cadre de 97 × 92, puis penché de 6° comme les titres. En mangue quand il est gagné, en gris sinon :
// la forme annonce déjà la finition. Le talon (en bas) porte la date, ou le compteur.
// Les nombres de ce fichier sont des mesures du dessin, pas des marges.

import SwiftUI

struct BadgeView: View {
    let badge: Badge
    let width: CGFloat
    /// Gagné : en mangue.
    var earned = false
    /// Date, compteur ou « ×2 » ; rien pour un talon vide.
    var stub: String?
    /// Part faite (badge gris).
    var share = 0.0
    var showsUnit = false
    /// Secret pas encore trouvé.
    var hidden = false
    /// Œillets blancs visibles (fête d'un nouveau badge).
    var pins = 4
    /// Reflet de l'Éclat, de -1 à 1.
    var reflection = 0.0

    static let ratio: CGFloat = 92 / 97

    var body: some View {
        let k = width / 97
        ZStack(alignment: .top) {
            BadgeCard(finish: badge.finish, earned: earned, share: share, pins: pins, showsPins: badge.family != .trac,
                      lowPins: (number?.count ?? 0) <= 3 && (number?.count ?? 0) + (unit?.count ?? 0) <= 4,
                      fewSparkles: badge.family == .serie, reflection: reflection)
                .padding(-BadgeCard.bleed * k)
            content(k).frame(width: width, height: 66 * k).offset(y: (number == nil ? 1 : 2.5) * k)
            if let stub, !stub.isEmpty {
                HStack(spacing: 4 * k) {  // design-ok: mesure du dessin
                    if earned { Image(systemName: "checkmark").font(.system(size: 9.5 * k, weight: .bold)) }  // design-ok: mesure du dessin
                    Text(stub).font(.custom(CoachFont.bold, fixedSize: width < 140 ? max(13, 12.35 * k) : 12.5 * k))
                        .monospacedDigit()
                }
                .foregroundStyle(stubInk)
                .fixedSize()
                .frame(width: width, height: 25 * k)
                .offset(x: -2 * k, y: (badge.finish > .striped ? 64 : 66) * k)
            }
        }
        .frame(width: width, height: width * Self.ratio, alignment: .top)
        .accessibilityHidden(true)
    }

    private var unit: String? {
        showsUnit && !(badge.finish == .shine && (number?.count ?? 0) > 3) ? BadgeText.unit(badge) : nil
    }
    /// Vignette : tout est réduit avec le dossard.
    private var small: Bool { width < 80 }
    private var number: String? { hidden ? nil : BadgeText.onBadge(badge) }
    private var ink: Color { earned ? (badge.finish == .night ? Theme.accent : Theme.onAccent) : Theme.muted }
    private var stubInk: Color { earned ? (badge.finish == .notched ? Theme.accent : Theme.onAccent) : Theme.text }

    @ViewBuilder private func content(_ k: CGFloat) -> some View {
        if let number {
            let long = number.count > 2, wide = badge.family == .pompe || badge.family == .gainage
            let shine = badge.finish == .shine
            if badge.family == .trac {
                HStack(spacing: 3 * k) { symbol((shine ? 37 : 42) * k); text(number, (long ? 25 : 31) * k, k) }  // design-ok: mesure du dessin
            } else if badge.family == .serie {
                HStack(spacing: 4 * k) { symbol(30 * k); text(number, (long ? 28 : 36) * k, k) }  // design-ok: mesure du dessin
            } else if shine {
                // Tout tient dans la plaque : le symbole est limité en hauteur.
                VStack(spacing: 2 * k) { symbol((wide ? 38 : 26) * k, height: 17 * k); text(number, 25 * k, k) }  // design-ok: mesure du dessin
            } else {
                let size = max(small ? 0 : 24, 26 * k) * (wide ? (badge.finish < .double ? 1.5 : 1.38) : 1)
                VStack(spacing: (wide ? 5 : 3) * k) { symbol(size); text(number, (number.count < 4 ? 29 : 25) * k, k) }
            }
        } else {
            symbol(38 * k)
        }
    }

    private func text(_ number: String, _ size: CGFloat, _ k: CGFloat) -> some View {
        let size = max(small ? 0 : 22, size)
        return HStack(alignment: .firstTextBaseline, spacing: 2 * k) {  // design-ok: mesure du dessin
            Text(number).font(.figure(size))
            if let unit { Text(unit).font(.figure(max(13, 15 * k))) }
        }
        .foregroundStyle(ink)
        .fixedSize()
        .frame(height: size * 0.86)
    }

    /// `size` : le plus grand côté ; `height` : hauteur à ne pas dépasser.
    @ViewBuilder private func symbol(_ size: CGFloat, height: CGFloat = .infinity) -> some View {
        if hidden {
            Self.system("questionmark", size).foregroundStyle(ink)
        } else if let figure = BadgeFigure.Kind(badge.family) {
            BadgeFigure(kind: figure, color: ink).frame(width: figure.size(size).width, height: figure.size(size).height)
        } else if badge.family == .serie {
            Flame(height: size).foregroundStyle(ink)
        } else {
            Self.system(badge.symbol, size, height: height).foregroundStyle(ink)
        }
    }

    private static func system(_ name: String, _ size: CGFloat, height: CGFloat = .infinity) -> some View {
        let natural = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(weight: .bold))?.size ?? CGSize(width: 1, height: 1)
        let scale = min(size / max(natural.width, natural.height, 1), height / max(natural.height, 1))
        return Image(systemName: name).resizable().fontWeight(.bold).scaledToFit()
            .frame(width: natural.width * scale, height: natural.height * scale)
    }
}

/// Le carton du dossard, sans texte.
private struct BadgeCard: View, Animatable {
    let finish: BadgeFinish
    let earned: Bool
    var share: Double
    var pins: Int
    var showsPins: Bool
    var lowPins: Bool
    /// Flamme et nombre côte à côte : seulement les éclats du haut, les autres les toucheraient.
    var fewSparkles: Bool
    var reflection: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(share, reflection) }
        set { share = newValue.first; reflection = newValue.second }
    }

    /// Place des dents autour du cadre.
    static let bleed: CGFloat = 8

    var body: some View {
        Canvas { ctx, size in
            let k = size.width / (97 + 2 * Self.bleed)
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: Self.bleed, y: Self.bleed)
            ctx.concatenate(CGAffineTransform(a: 1, b: 0, c: -tan(6 * .pi / 180), d: 1, tx: 1.3, ty: 0))
            earned ? drawEarned(ctx) : drawGray(ctx)
        }
    }

    private var outline: Path {
        switch finish {
        case .notched: BadgeShape.notched
        case .shine: BadgeShape.teeth
        default: BadgeShape.plain
        }
    }

    private func drawEarned(_ ctx: GraphicsContext) {
        let accent = GraphicsContext.Shading.color(Theme.accent), dark = GraphicsContext.Shading.color(Theme.onAccent)
        ctx.fill(outline, with: accent)
        var clipped = ctx
        clipped.clip(to: outline)
        switch finish {
        case .mat: dash(ctx, 9, 95, dark)
        case .striped:
            var stripes = clipped
            stripes.opacity = 0.2
            stripes.fill(BadgeShape.stripes(to: 92), with: dark)
            dash(ctx, 9, 95, dark)
        case .double:
            ctx.stroke(BadgeShape.rect(12.5, 5.5, 79, 81, 8.5), with: dark, lineWidth: 2.6)
            dash(ctx, 13, 91, dark)
        case .notched:
            ctx.stroke(BadgeShape.rect(14, 7, 76, 78, 6), with: dark, lineWidth: 1.4)
            ctx.fill(BadgeShape.stub(14, 90, 85, 6), with: dark)
        case .night:
            ctx.fill(BadgeShape.rect(10.5, 3.5, 83, 85, 10), with: dark)
            ctx.stroke(BadgeShape.rect(13.5, 6.5, 77, 79, 7.5), with: accent, lineWidth: 1.6)
            ctx.fill(BadgeShape.stub(13.5, 90.5, 85.5, 7.5), with: accent)
            ctx.fill(BadgeShape.sparkles(2.2, few: fewSparkles), with: accent)
        case .shine:
            ctx.fill(BadgeShape.window(11, 5, 93, 65, 9), with: dark)
            var pane = ctx
            pane.clip(to: BadgeShape.window(14, 7.5, 90, 62.5, 7))
            pane.fill(BadgeShape.rays, with: accent)
            let plate = BadgeShape.rect(20.5, 11.5, 63, 47.5, 8)
            pane.fill(plate, with: accent)
            pane.stroke(plate, with: dark, lineWidth: 4)
            pane.opacity = 0.38
            pane.fill(BadgeShape.gleam.offsetBy(dx: reflection * 60, dy: 0), with: .color(Theme.text))
        }
        guard finish != .shine else { return }
        for p in pinPoints.prefix(pins) {
            let hole = Path(ellipseIn: CGRect(x: p.x - 3.7, y: p.y - 3.7, width: 7.4, height: 7.4))
            ctx.fill(hole, with: .color(Theme.text))
            ctx.stroke(hole, with: dark, lineWidth: 2)
        }
    }

    private func drawGray(_ ctx: GraphicsContext) {
        let edge = GraphicsContext.Shading.color(Theme.badgeEdge), dark = GraphicsContext.Shading.color(Theme.bg)
        ctx.fill(outline, with: .color(Theme.card))
        var clipped = ctx
        clipped.clip(to: outline)
        if finish == .striped { clipped.fill(BadgeShape.stripes(to: 65), with: .color(Theme.badgeStripe)) }
        clipped.fill(Path(CGRect(x: 7, y: 65, width: 90 * min(1, max(0, share)), height: 27)), with: .color(Theme.line))
        clipped.stroke(outline, with: edge, lineWidth: 4)
        if finish == .night {
            ctx.fill(BadgeShape.window(13.5, 6, 90.5, 64, 7), with: dark)
            ctx.fill(BadgeShape.sparkles(2.6, few: fewSparkles), with: .color(Theme.controlStroke))
        }
        if finish == .shine {
            ctx.fill(BadgeShape.window(11, 5, 93, 65, 9), with: dark)
            var pane = ctx
            pane.clip(to: BadgeShape.window(14, 7.5, 90, 62.5, 7))
            pane.fill(BadgeShape.rays, with: .color(Theme.line))
            let plate = BadgeShape.rect(20.5, 11.5, 63, 47.5, 8)
            pane.fill(plate, with: .color(Theme.card))
            pane.stroke(plate, with: dark, lineWidth: 4)
        }
        if finish == .double || finish == .night { ctx.stroke(BadgeShape.rect(12.5, 5.5, 79, 81, 8.5), with: edge, lineWidth: 1.3) }
        finish < .double ? dash(ctx, 9, 95, edge) : dash(ctx, 13, 91, edge)
        if finish < .double {
            for p in pinPoints { ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: dark) }
        }
    }

    private var pinPoints: [CGPoint] {
        guard showsPins else { return [] }
        let inset: CGFloat = finish < .double ? 0 : 4
        let top = [CGPoint(x: 18 + inset, y: 12 + inset), CGPoint(x: 86 - inset, y: 12 + inset)]
        return lowPins ? top + [CGPoint(x: 18 + inset, y: 56 - inset / 4), CGPoint(x: 86 - inset, y: 56 - inset / 4)] : top
    }

    private func dash(_ ctx: GraphicsContext, _ from: CGFloat, _ to: CGFloat, _ shading: GraphicsContext.Shading) {
        var line = Path()
        line.move(to: CGPoint(x: from, y: 65))
        line.addLine(to: CGPoint(x: to, y: 65))
        ctx.stroke(line, with: shading, style: StrokeStyle(lineWidth: 1.6, dash: [3.5, 3.5]))
    }
}

/// Les formes du dossard, dans son cadre de 97 × 92 (le carton va de x = 7 à 97).
private enum BadgeShape {
    static let plain = rect(7, 0, 90, 92, 13)
    /// Petites encoches tout autour.
    static let notched: Path = {
        let p = edge(34, radius: 13)
        let chord = hypot(p[1].point.x - p[0].point.x, p[1].point.y - p[0].point.y), r = chord * 0.62
        var path = Path()
        path.move(to: p[0].point)
        for i in p.indices {
            let a = p[i].point, b = p[(i + 1) % p.count].point
            let half = hypot(b.x - a.x, b.y - a.y) / 2, mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let depth = r - sqrt(max(0, r * r - half * half))
            // Creusée vers l'intérieur : le point de contrôle à deux fois la profondeur.
            let inward = CGVector(dx: -(b.y - a.y) / (2 * half), dy: (b.x - a.x) / (2 * half))
            path.addQuadCurve(to: b, control: CGPoint(x: mid.x + inward.dx * depth * 2, y: mid.y + inward.dy * depth * 2))
        }
        path.closeSubpath()
        return path
    }()
    /// Dents de l'Éclat.
    static let teeth: Path = {
        var path = Path()
        path.addLines(edge(72, radius: 15).enumerated().map { i, e in
            let out: CGFloat = i.isMultiple(of: 2) ? 4 : 0
            return CGPoint(x: e.point.x - e.inward.dx * out, y: e.point.y - e.inward.dy * out)
        })
        path.closeSubpath()
        return path
    }()
    static let rays: Path = {
        var path = Path()
        for i in 0..<44 {
            func p(_ shift: Double) -> CGPoint {
                let a = ((Double(i) + shift) * 360 / 44 - 90) * .pi / 180
                return CGPoint(x: 52 + 70 * cos(a), y: 33 + 70 * sin(a))
            }
            path.addLines([CGPoint(x: 52, y: 33), p(-0.23), p(0.23)])
            path.closeSubpath()
        }
        return path
    }()
    static let gleam: Path = {
        var path = Path()
        for band in [[(69, 4), (79, 4), (60, 66), (50, 66)], [(83, 4), (86.5, 4), (67.5, 66), (64, 66)]] as [[(CGFloat, CGFloat)]] {
            path.addLines(band.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
        }
        return path
    }()

    static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
    }

    /// Arrondie en haut seulement.
    static func window(_ left: CGFloat, _ top: CGFloat, _ right: CGFloat, _ bottom: CGFloat, _ r: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: left, y: top, width: right - left, height: bottom - top),
             cornerRadii: RectangleCornerRadii(topLeading: r, topTrailing: r))
    }

    /// Talon plein, arrondi en bas seulement.
    static func stub(_ left: CGFloat, _ right: CGFloat, _ bottom: CGFloat, _ r: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: left, y: 65, width: right - left, height: bottom - 65),
             cornerRadii: RectangleCornerRadii(bottomLeading: r, bottomTrailing: r))
    }

    static func stripes(to bottom: CGFloat) -> Path {
        var path = Path()
        let slope: CGFloat = 26 / 67
        for x in stride(from: CGFloat(14), to: 140, by: 14) {
            path.addLines([CGPoint(x: x, y: -2), CGPoint(x: x + 7, y: -2),
                           CGPoint(x: x + 7 - slope * (bottom + 2), y: bottom), CGPoint(x: x - slope * (bottom + 2), y: bottom)])
            path.closeSubpath()
        }
        return path
    }

    static func sparkles(_ r: CGFloat, few: Bool) -> Path {
        var path = Path()
        let places: [(CGFloat, CGFloat)] = [(35, 12), (69, 12), (30, 24), (74, 24), (18, 33), (86, 33)]
        for (x, y) in places.prefix(few ? 2 : 6) {
            path.addLines([CGPoint(x: x, y: y - r), CGPoint(x: x + r, y: y), CGPoint(x: x, y: y + r), CGPoint(x: x - r, y: y)])
            path.closeSubpath()
        }
        return path
    }

    /// Le tour du carton en `n` points réguliers, dans le sens des aiguilles, avec la direction du centre.
    private static func edge(_ n: Int, radius r: CGFloat) -> [(point: CGPoint, inward: CGVector)] {
        let x0: CGFloat = 7, y0: CGFloat = 0, x1: CGFloat = 97, y1: CGFloat = 92
        let across = x1 - x0 - 2 * r, down = y1 - y0 - 2 * r, arc = CGFloat.pi * r / 2
        let lengths = [across, arc, down, arc, across, arc, down, arc], total = lengths.reduce(0, +)
        func corner(_ cx: CGFloat, _ cy: CGFloat, _ start: CGFloat, _ t: CGFloat) -> (point: CGPoint, inward: CGVector) {
            let a = (start + 90 * t) * .pi / 180
            return (CGPoint(x: cx + r * cos(a), y: cy + r * sin(a)), CGVector(dx: -cos(a), dy: -sin(a)))
        }
        return (0..<n).map { i in
            var d = (total * CGFloat(i) / CGFloat(n) + across / 2).truncatingRemainder(dividingBy: total)
            var side = 0
            while side < 7, d > lengths[side] { d -= lengths[side]; side += 1 }
            let t = d / lengths[side]
            switch side {
            case 0: return (CGPoint(x: x0 + r + d, y: y0), CGVector(dx: 0, dy: 1))
            case 1: return corner(x1 - r, y0 + r, -90, t)
            case 2: return (CGPoint(x: x1, y: y0 + r + d), CGVector(dx: -1, dy: 0))
            case 3: return corner(x1 - r, y1 - r, 0, t)
            case 4: return (CGPoint(x: x1 - r - d, y: y1), CGVector(dx: 0, dy: -1))
            case 5: return corner(x0 + r, y1 - r, 90, t)
            case 6: return (CGPoint(x: x0, y: y1 - r - d), CGVector(dx: 1, dy: 0))
            default: return corner(x0 + r, y0 + r, 180, t)
            }
        }
    }
}

/// Pompe, gainage, traction : la silhouette des exercices (`ExerciseAnimation`), en une couleur, sans pose animée.
private struct BadgeFigure: View {
    enum Kind {
        case pushUp, plank, pullUp

        init?(_ family: BadgeFamily.ID?) {
            switch family {
            case .pompe?: self = .pushUp
            case .gainage?: self = .plank
            case .trac?: self = .pullUp
            default: return nil
            }
        }

        var box: CGRect {
            switch self {
            case .pushUp: CGRect(x: -2, y: 241, width: 375, height: 169)
            case .plank: CGRect(x: 8, y: 300, width: 394, height: 112)
            case .pullUp: CGRect(x: 91, y: 24, width: 218, height: 273)
            }
        }

        func size(_ longest: CGFloat) -> CGSize {
            let scale = longest / max(box.width, box.height)
            return CGSize(width: box.width * scale, height: box.height * scale)
        }

        /// x, y → x, y, puis le rayon à chaque bout.
        typealias Limb = (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)

        var body: [Limb] {
            switch self {
            case .pushUp: [(115, 337, 24, 348, 16, 11), (208, 306, 115, 337, 22, 16), (313, 281, 325, 277, 11, 11),
                           (345, 270, 345, 270, 27, 27), (208, 306, 313, 281, 25, 25)]
            case .plank: [(126, 353, 34, 348, 16, 11), (223, 339, 126, 353, 22, 16), (331, 333, 343, 332, 11, 11),
                          (364, 329, 364, 329, 27, 27), (223, 339, 331, 333, 25, 25)]
            case .pullUp: [(214, 205, 226, 277, 24, 18), (186, 205, 174, 277, 24, 18), (200, 97, 200, 79, 11, 11),
                           (200, 56, 200, 56, 27, 27), (200, 205, 200, 105, 28, 32), (170, 97, 230, 97, 16, 16)]
            }
        }

        /// Bras : dessinés avec un liseré, pour se détacher du corps.
        var arms: [Limb] {
            switch self {
            case .pushUp: [(313, 281, 304, 340, 15, 12), (304, 340, 315, 393, 12, 11)]
            case .plank: [(331, 333, 331, 393, 15, 12), (331, 393, 385, 393, 12, 11)]
            case .pullUp: [(230, 97, 290, 93, 15, 12), (290, 93, 272, 42, 12, 11), (170, 97, 110, 93, 15, 12), (110, 93, 128, 42, 12, 11)]
            }
        }

        var foot: CGPoint? {
            switch self {
            case .pushUp: CGPoint(x: 24, y: 348)
            case .plank: CGPoint(x: 34, y: 348)
            case .pullUp: nil
            }
        }
    }

    let kind: Kind
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let scale = size.width / kind.box.width, ink = GraphicsContext.Shading.color(color)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -kind.box.minX, y: -kind.box.minY)
            ctx.drawLayer { layer in
                for limb in kind.body { Self.draw(limb, in: layer, ink) }
                if let foot = kind.foot {
                    layer.fill(Self.shoe.applying(CGAffineTransform(translationX: foot.x, y: foot.y).rotated(by: 62 * .pi / 180)), with: ink)
                }
                layer.blendMode = .destinationOut
                for limb in kind.arms { Self.draw((limb.0, limb.1, limb.2, limb.3, limb.4 + 5, limb.5 + 4), in: layer, ink) }
            }
            for limb in kind.arms { Self.draw(limb, in: ctx, ink) }
            if kind == .pullUp { Self.draw((104, 36, 296, 36, 10, 10), in: ctx, ink) }
        }
    }

    private static let shoe: Path = {
        var path = Path()
        path.move(to: CGPoint(x: -22, y: 20))
        path.addLine(to: CGPoint(x: 52, y: 20))
        path.addQuadCurve(to: CGPoint(x: 26, y: -4), control: CGPoint(x: 54, y: 6))
        path.addLine(to: CGPoint(x: 8, y: -12))
        path.addQuadCurve(to: CGPoint(x: -22, y: 20), control: CGPoint(x: -26, y: -14))
        path.closeSubpath()
        return path
    }()

    private static func draw(_ l: Kind.Limb, in ctx: GraphicsContext, _ ink: GraphicsContext.Shading) {
        let dx = l.2 - l.0, dy = l.3 - l.1, length = hypot(dx, dy)
        for (x, y, r) in [(l.0, l.1, l.4), (l.2, l.3, l.5)] {
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: ink)
        }
        guard length > 0 else { return }
        let nx = -dy / length, ny = dx / length
        var side = Path()
        side.addLines([CGPoint(x: l.0 + nx * l.4, y: l.1 + ny * l.4), CGPoint(x: l.2 + nx * l.5, y: l.3 + ny * l.5),
                       CGPoint(x: l.2 - nx * l.5, y: l.3 - ny * l.5), CGPoint(x: l.0 - nx * l.4, y: l.1 - ny * l.4)])
        side.closeSubpath()
        ctx.fill(side, with: ink)
    }
}
