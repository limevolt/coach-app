// ExerciseAnimation.swift — moteur d'animation des exercices (iPhone + montre, hors connexion)
// Silhouette (refonte, #284) vue de profil, ou de face quand le mouvement l'exige, squelette à 2 segments par membre (cinématique inverse),
// poses clés interpolées en douceur. Repère de dessin : 400 × 440, sol à y = 402.
// ⚠️ Ce fichier doit appartenir AUX DEUX cibles.

import SwiftUI

// MARK: - Géométrie

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
    var length: CGFloat { (x * x + y * y).squareRoot() }

    func lerp(_ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: x + (b.x - x) * t, y: y + (b.y - y) * t)
    }
}

enum BodyGeo {
    static let shin: CGFloat = 92
    static let thigh: CGFloat = 98
    static let torso: CGFloat = 108
    static let neck: CGFloat = 12
    static let head: CGFloat = 25
    static let upper: CGFloat = 60
    static let fore: CGFloat = 54
    static let ground: CGFloat = 402
    static let flat: CGFloat = ground - 20          // cheville, pied à plat
    static let far = CGPoint(x: -8, y: 0)          // décalage des membres arrière

    static func rad(_ d: Double) -> CGFloat { CGFloat(d * .pi / 180) }

    /// Direction d'un angle mesuré depuis la verticale (haut), + = vers l'avant (droite).
    static func dir(_ a: Double) -> CGPoint { CGPoint(x: sin(rad(a)), y: -cos(rad(a))) }

    static func angle(of v: CGPoint) -> Double { Double(atan2(v.x, -v.y)) * 180 / .pi }

    static func shoulder(hip: CGPoint, torso: Double) -> CGPoint { hip + dir(torso) * self.torso }

    /// Position de la cheville quand la pointe du pied touche le sol en `toeX`, pied tourné de `a`°.
    static func ankleForToe(_ toeX: CGFloat, _ a: Double) -> CGPoint {
        let r = rad(a), lx: CGFloat = 50, ly: CGFloat = 20
        return CGPoint(x: toeX - (lx * cos(r) - ly * sin(r)), y: ground - (lx * sin(r) + ly * cos(r)))
    }

    /// Cinématique inverse à 2 segments. `s` = sens de pliage (-1 genoux vers l'avant, +1 coudes vers l'arrière).
    static func ik(_ a: CGPoint, _ t: CGPoint, _ l1: CGFloat, _ l2: CGFloat, _ s: CGFloat) -> (joint: CGPoint, end: CGPoint) {
        let dx = t.x - a.x, dy = t.y - a.y
        let d = min(max((dx * dx + dy * dy).squareRoot(), abs(l1 - l2) + 0.5), l1 + l2 - 0.5)
        let base = atan2(dy, dx)
        let cosA = min(max((l1 * l1 + d * d - l2 * l2) / (2 * l1 * d), -1), 1)
        let ang = base + s * acos(cosA)
        let j = CGPoint(x: a.x + cos(ang) * l1, y: a.y + sin(ang) * l1)
        let e = t - j
        let el = max(e.length, 0.0001)
        return (j, j + e * (l2 / el))
    }
}

// MARK: - Pose

struct BodyPose {
    var hip: CGPoint
    var torso: Double
    var head: Double = 0
    var footN: CGPoint
    var footF: CGPoint
    var footAngN: Double = 0
    var footAngF: Double = 0
    var handN: CGPoint
    var handF: CGPoint
    var effort: Double = 0.3
    /// Avant-bras arrière vu de face, donc dessiné plus court (gainage latéral sur le coude) : 1 = normal.
    var foreScaleF: CGFloat = 1

    static func lerp(_ a: BodyPose, _ b: BodyPose, _ t: Double) -> BodyPose {
        let k = CGFloat(t)
        func l(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        return BodyPose(
            hip: a.hip.lerp(b.hip, k), torso: l(a.torso, b.torso), head: l(a.head, b.head),
            footN: a.footN.lerp(b.footN, k), footF: a.footF.lerp(b.footF, k),
            footAngN: l(a.footAngN, b.footAngN), footAngF: l(a.footAngF, b.footAngF),
            handN: a.handN.lerp(b.handN, k), handF: a.handF.lerp(b.handF, k),
            effort: l(a.effort, b.effort),
            foreScaleF: a.foreScaleF + (b.foreScaleF - a.foreScaleF) * k
        )
    }
}

struct Skeleton {
    let pose: BodyPose
    let hip, shoulder, neckTop, head: CGPoint
    let kneeN, ankleN, kneeF, ankleF, hipF: CGPoint
    let elbowN, wristN, elbowF, wristF, shoulderF: CGPoint

    init(_ p: BodyPose) {
        let sh = BodyGeo.shoulder(hip: p.hip, torso: p.torso)
        let ha = p.torso + p.head
        let nt = sh + BodyGeo.dir(ha) * BodyGeo.neck
        let hF = p.hip + BodyGeo.far
        let shF = sh + BodyGeo.far
        pose = p
        hip = p.hip
        shoulder = sh
        neckTop = nt
        head = nt + BodyGeo.dir(ha) * (BodyGeo.head - 4)
        hipF = hF
        shoulderF = shF
        let legN = BodyGeo.ik(p.hip, p.footN, BodyGeo.thigh, BodyGeo.shin, -1)
        let legF = BodyGeo.ik(hF, p.footF, BodyGeo.thigh, BodyGeo.shin, -1)
        let armN = BodyGeo.ik(sh, p.handN, BodyGeo.upper, BodyGeo.fore, 1)
        let armF = BodyGeo.ik(shF, p.handF, BodyGeo.upper, BodyGeo.fore * p.foreScaleF, 1)
        kneeN = legN.joint; ankleN = legN.end
        kneeF = legF.joint; ankleF = legF.end
        elbowN = armN.joint; wristN = armN.end
        elbowF = armF.joint; wristF = armF.end
    }
}

// MARK: - Animation

enum Muscle: String, CaseIterable {
    case quads, hamstrings, glutes, calves, chest, core, back, shoulders, triceps, biceps

    var label: String {
        switch self {
        case .quads: return "Quadriceps"
        case .hamstrings: return "Ischios"
        case .glutes: return "Fessiers"
        case .calves: return "Mollets"
        case .chest: return "Pectoraux"
        case .core: return "Abdos / gainage"
        case .back: return "Dos"
        case .shoulders: return "Épaules"
        case .triceps: return "Triceps"
        case .biceps: return "Biceps"
        }
    }
}

struct AnimPhase {
    var duration: Double
    var label: String
    var cue: String
    var pose: BodyPose
    var step: Int? = nil       // étape des consignes par défaut mise en avant
}

struct ExerciseAnimation: Identifiable {
    let id: String
    let name: String
    var muscles: [Muscle]
    var dumbbells = false
    /// Sur une jambe : la seule animation acceptée pour un exercice « … sur une jambe ».
    var singleLeg = false
    /// Vu de face (jumping jacks) : N = côté droit de l'image, F = côté gauche.
    var front = false
    var scale: CGFloat = 1
    var raise: CGFloat = 0          // remonte les exercices au sol pour les centrer
    var level = "Débutant"
    var phases: [AnimPhase]
    var steps: [String]
    var mistakes: [String]

    var cycle: Double { phases.reduce(0) { $0 + $1.duration } }

    struct Sample {
        var pose: BodyPose
        var index: Int
        var phase: AnimPhase
        var progress: Double
    }

    func sample(at t: Double) -> Sample {
        let total = max(cycle, 0.01)
        var x = t.truncatingRemainder(dividingBy: total)
        if x < 0 { x += total }
        let progress = x / total
        var i = 0
        while i < phases.count - 1 && x > phases[i].duration {
            x -= phases[i].duration
            i += 1
        }
        let prev = phases[(i - 1 + phases.count) % phases.count].pose
        let cur = phases[i]
        let f = min(max(x / cur.duration, 0), 1)
        let eased = (1 - cos(Double.pi * f)) / 2
        return Sample(pose: BodyPose.lerp(prev, cur.pose, eased), index: i, phase: cur, progress: progress)
    }
}

// MARK: - Dessin

/// Couleurs de la silhouette. Muscles affichés : la tenue passe en gris, la mangue ne montre plus que les muscles.
struct FigurePalette {
    var body = Theme.text
    var farLimbs = Theme.controlStroke
    var ground = Theme.line
    let shirt, shorts, shoes: Color

    static let normal = FigurePalette(shirt: Theme.accent, shorts: Theme.track, shoes: Theme.accent)
    static let muscles = FigurePalette(shirt: Theme.track, shorts: Theme.line, shoes: Theme.track)
    /// Directement sur la mangue : silhouette noire, haut blanc.
    static let onAccent = FigurePalette(body: Theme.onAccent, farLimbs: Theme.accentShade, ground: Theme.onAccent,
                                        shirt: Theme.text, shorts: Theme.onAccent, shoes: Theme.onAccent)
}

enum FigureRenderer {
    static func draw(_ ctx: inout GraphicsContext, size: CGSize, animation: ExerciseAnimation,
                     pose: BodyPose, muscles: Bool, onAccent: Bool = false) {
        let s = min(size.width / 400, size.height / 440)
        ctx.translateBy(x: (size.width - 400 * s) / 2, y: (size.height - 440 * s) / 2)
        ctx.scaleBy(x: s, y: s)
        if animation.scale != 1 || animation.raise != 0 {
            ctx.translateBy(x: 0, y: -animation.raise)
            ctx.translateBy(x: 200, y: BodyGeo.ground)
            ctx.scaleBy(x: animation.scale, y: animation.scale)
            ctx.translateBy(x: -200, y: -BodyGeo.ground)
        }
        // Ligne de sol.
        ctx.fill(Path(roundedRect: CGRect(x: 10, y: BodyGeo.ground + 2, width: 380, height: 5), cornerRadius: 2.5),
                 with: .color(onAccent ? FigurePalette.onAccent.ground : Theme.line))
        let palette: FigurePalette = onAccent ? .onAccent : muscles ? .muscles : .normal
        if animation.front {
            drawFront(&ctx, FrontSkeleton(pose), palette, muscles: muscles ? animation.muscles : [], effort: pose.effort)
        } else {
            drawSide(&ctx, animation, Skeleton(pose), palette, muscles: muscles)
        }
    }

    private static func drawSide(_ ctx: inout GraphicsContext, _ animation: ExerciseAnimation, _ k: Skeleton,
                                 _ pal: FigurePalette, muscles: Bool) {
        let pose = k.pose
        // Membres du côté éloigné : gris.
        capsule(&ctx, k.shoulderF, k.elbowF, 12, 10, pal.farLimbs)
        capsule(&ctx, k.elbowF, k.wristF, 10, 9, pal.farLimbs)
        if animation.dumbbells { dumbbell(&ctx, k.wristF) }
        shoe(&ctx, k.ankleF, pose.footAngF, pal.farLimbs)
        capsule(&ctx, k.kneeF, k.ankleF, 15, 10, pal.farLimbs)
        capsule(&ctx, k.hipF, k.kneeF, 22, 16, pal.farLimbs)

        // Jambe, cou et tête.
        capsule(&ctx, k.kneeN, k.ankleN, 16, 11, pal.body)
        capsule(&ctx, k.hip, k.kneeN, 22, 16, pal.body)
        capsule(&ctx, k.shoulder, k.neckTop, 11, 11, pal.body)
        circle(&ctx, k.head, headRadius, pal.body)
        shoe(&ctx, k.ankleN, pose.footAngN, pal.shoes)

        // Tenue.
        capsule(&ctx, k.hip, k.shoulder, 25, 25, pal.shirt)
        capsule(&ctx, k.hip, k.hip.lerp(k.shoulder, 0.1), 26, 26, pal.shorts)
        capsule(&ctx, k.hip, k.hip.lerp(k.kneeN, 0.55), 25, 21, pal.shorts)

        // Bras proche, détaché du corps par un filet vide.
        cutOut(&ctx, k.shoulder, k.elbowN, k.wristN)
        capsule(&ctx, k.shoulder, k.elbowN, 13, 11, pal.body)
        capsule(&ctx, k.elbowN, k.wristN, 11, 10, pal.body)
        if animation.dumbbells { dumbbell(&ctx, k.wristN) }
        capsule(&ctx, k.shoulder, k.shoulder.lerp(k.elbowN, 0.42), 17, 14, pal.shirt)

        if muscles {
            drawMuscles(&ctx, k, animation.muscles, 0.35 + 0.65 * pose.effort)
        }
    }

    // MARK: De face

    /// Squelette vu de face : épaules et hanches écartées, membres symétriques.
    struct FrontSkeleton {
        let hip, shoulder, neckTop, head: CGPoint
        let hips, shoulders: [CGPoint]
        let legs, arms: [(joint: CGPoint, end: CGPoint)]

        init(_ p: BodyPose) {
            let up = BodyGeo.dir(p.torso), side = CGPoint(x: -up.y, y: up.x)
            let headDir = BodyGeo.dir(p.torso + p.head)
            hip = p.hip
            shoulder = p.hip + up * BodyGeo.torso
            neckTop = shoulder + headDir * (BodyGeo.neck + 6)
            head = neckTop + headDir * (BodyGeo.head - 2)
            hips = [p.hip + side * 14, p.hip + side * -14]
            shoulders = [shoulder + side * 30, shoulder + side * -30]
            legs = [BodyGeo.ik(hips[0], p.footN, BodyGeo.thigh, BodyGeo.shin, -1),
                    BodyGeo.ik(hips[1], p.footF, BodyGeo.thigh, BodyGeo.shin, 1)]
            // Coudes toujours vers l'extérieur, bras en bas comme en haut (sinon ils passent devant la tête) ;
            // bras à l'horizontale : tendu, pour que le coude change de sens sans à-coup.
            func bend(_ hand: CGPoint, _ shoulder: CGPoint) -> CGFloat { min(max((hand.y - shoulder.y) / 40, -1), 1) }
            arms = [BodyGeo.ik(shoulders[0], p.handN, BodyGeo.upper, BodyGeo.fore, -bend(p.handN, shoulders[0])),
                    BodyGeo.ik(shoulders[1], p.handF, BodyGeo.upper, BodyGeo.fore, bend(p.handF, shoulders[1]))]
        }
    }

    private static func drawFront(_ ctx: inout GraphicsContext, _ k: FrontSkeleton, _ pal: FigurePalette,
                                  muscles: [Muscle], effort: Double) {
        for i in 0...1 {
            capsule(&ctx, k.legs[i].joint, k.legs[i].end, 16, 11, pal.body)
            capsule(&ctx, k.hips[i], k.legs[i].joint, 21, 16, pal.body)
        }
        capsule(&ctx, k.shoulder, k.neckTop, 11, 11, pal.body)
        circle(&ctx, k.head, headRadius, pal.body)
        for i in 0...1 {
            let ankle = k.legs[i].end
            capsule(&ctx, ankle + CGPoint(x: 0, y: 6), ankle + CGPoint(x: i == 0 ? 7 : -7, y: 12), 13, 10, pal.shoes)
        }
        capsule(&ctx, k.hip, k.shoulder + CGPoint(x: 0, y: 8), 28, 32, pal.shirt)
        capsule(&ctx, k.shoulders[0], k.shoulders[1], 16, 16, pal.shirt)
        capsule(&ctx, k.hips[0], k.hips[1], 24, 24, pal.shorts)
        for i in 0...1 { capsule(&ctx, k.hips[i], k.hips[i].lerp(k.legs[i].joint, 0.5), 24, 21, pal.shorts) }
        for i in 0...1 {
            cutOut(&ctx, k.shoulders[i], k.arms[i].joint, k.arms[i].end)
            capsule(&ctx, k.shoulders[i], k.arms[i].joint, 13, 11, pal.body)
            capsule(&ctx, k.arms[i].joint, k.arms[i].end, 11, 10, pal.body)
            capsule(&ctx, k.shoulders[i], k.shoulders[i].lerp(k.arms[i].joint, 0.42), 17, 14, pal.shirt)
        }
        let a = 0.35 + 0.65 * effort
        for m in muscles {
            for i in 0...1 {
                switch m {
                case .shoulders: glow(&ctx, k.shoulders[i], 18, a)
                case .calves: glow(&ctx, k.legs[i].joint.lerp(k.legs[i].end, 0.4), 15, a)
                case .quads: glow(&ctx, k.hips[i].lerp(k.legs[i].joint, 0.6), 18, a)
                case .core where i == 0: glow(&ctx, k.hip.lerp(k.shoulder, 0.4), 22, a)
                case .chest where i == 0: glow(&ctx, k.hip.lerp(k.shoulder, 0.8), 24, a)
                default: break   // muscles du dos : cachés de face
                }
            }
        }
    }

    // MARK: Primitives

    static let headRadius: CGFloat = 27

    /// Efface le contour d'un bras sur ce qui est déjà dessiné : le filet prend la couleur du fond, quel qu'il soit.
    private static func cutOut(_ ctx: inout GraphicsContext, _ shoulder: CGPoint, _ elbow: CGPoint, _ wrist: CGPoint) {
        ctx.blendMode = .destinationOut
        capsule(&ctx, shoulder, elbow, 21, 17, .black)
        capsule(&ctx, elbow, wrist, 16, 15, .black)
        ctx.blendMode = .normal
    }

    private static func circle(_ ctx: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(color))
    }

    /// Membre effilé : trapèze + deux disques (remplis séparément pour éviter les trous).
    private static func capsule(_ ctx: inout GraphicsContext, _ p1: CGPoint, _ p2: CGPoint,
                                _ r1: CGFloat, _ r2: CGFloat, _ color: Color) {
        let d = p2 - p1
        let l = max(d.length, 0.0001)
        let n = CGPoint(x: -d.y / l, y: d.x / l)
        var body = Path()
        body.move(to: p1 + n * r1)
        body.addLine(to: p2 + n * r2)
        body.addLine(to: p2 - n * r2)
        body.addLine(to: p1 - n * r1)
        body.closeSubpath()
        ctx.fill(body, with: .color(color))
        circle(&ctx, p1, r1, color)
        circle(&ctx, p2, r2, color)
    }

    private static func shoe(_ ctx: inout GraphicsContext, _ a: CGPoint, _ angle: Double, _ color: Color) {
        var p = Path()
        p.move(to: CGPoint(x: -22, y: 20))
        p.addLine(to: CGPoint(x: 52, y: 20))
        p.addQuadCurve(to: CGPoint(x: 26, y: -4), control: CGPoint(x: 54, y: 6))
        p.addLine(to: CGPoint(x: 8, y: -12))
        p.addQuadCurve(to: CGPoint(x: -22, y: 20), control: CGPoint(x: -26, y: -14))
        p.closeSubpath()
        let t = CGAffineTransform(translationX: a.x, y: a.y).rotated(by: BodyGeo.rad(angle))
        ctx.fill(p.applying(t), with: .color(color))
    }

    /// Haltère vu par le bout : disque gris cerclé de blanc.
    private static func dumbbell(_ ctx: inout GraphicsContext, _ w: CGPoint) {
        circle(&ctx, w, 17, Theme.text)
        circle(&ctx, w, 14, Theme.line)
    }

    // MARK: Muscles

    private static func glow(_ ctx: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ a: Double) {
        let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        ctx.fill(Path(ellipseIn: rect),
                 with: .radialGradient(Gradient(colors: [Theme.accent.opacity(a), Theme.accent.opacity(0)]),
                                       center: c, startRadius: 0, endRadius: r))
    }

    /// Normale d'un segment, orientée vers `toward` (ou `fallback` si le membre est tendu).
    private static func sideNormal(_ p1: CGPoint, _ p2: CGPoint, toward: CGPoint, fallback: CGPoint) -> CGPoint {
        let d = p2 - p1
        let l = max(d.length, 0.0001)
        let n = CGPoint(x: -d.y / l, y: d.x / l)
        var s = n.x * toward.x + n.y * toward.y
        if abs(s) < 0.001 { s = n.x * fallback.x + n.y * fallback.y }
        return s >= 0 ? n : n * -1
    }

    private static func drawMuscles(_ ctx: inout GraphicsContext, _ k: Skeleton, _ list: [Muscle], _ a: Double) {
        let front = BodyGeo.dir(k.pose.torso + 90)
        let back = front * -1
        let thighBack = sideNormal(k.hip, k.kneeN, toward: k.ankleN - k.kneeN, fallback: back)
        let shinBack = sideNormal(k.kneeN, k.ankleN, toward: k.hip - k.kneeN, fallback: back)
        let armFront = sideNormal(k.shoulder, k.elbowN, toward: k.wristN - k.elbowN, fallback: front)
        for m in list {
            switch m {
            case .quads:
                glow(&ctx, k.hip.lerp(k.kneeN, 0.35) + thighBack * -9, 17, a)
                glow(&ctx, k.hip.lerp(k.kneeN, 0.72) + thighBack * -8, 15, a)
            case .hamstrings:
                glow(&ctx, k.hip.lerp(k.kneeN, 0.45) + thighBack * 9, 17, a)
                glow(&ctx, k.hip.lerp(k.kneeN, 0.75) + thighBack * 8, 14, a)
            case .glutes:
                glow(&ctx, k.hip + back * 15, 20, a)
            case .calves:
                glow(&ctx, k.kneeN.lerp(k.ankleN, 0.35) + shinBack * 7, 14, a)
            case .chest:
                glow(&ctx, k.hip.lerp(k.shoulder, 0.8) + front * 13, 19, a)
            case .core:
                glow(&ctx, k.hip.lerp(k.shoulder, 0.38) + front * 12, 20, a)
            case .back:
                glow(&ctx, k.hip.lerp(k.shoulder, 0.72) + back * 13, 21, a)
            case .shoulders:
                glow(&ctx, k.shoulder, 17, a)
            case .triceps:
                glow(&ctx, k.shoulder.lerp(k.elbowN, 0.5) + armFront * -7, 13, a)
            case .biceps:
                glow(&ctx, k.shoulder.lerp(k.elbowN, 0.5) + armFront * 7, 13, a)
            }
        }
    }
}

// MARK: - Vues

/// Dessine une pose précise (pour un temps donné).
struct ExerciseFigure: View {
    let animation: ExerciseAnimation
    let time: Double
    var muscles = false
    var onAccent = false

    var body: some View {
        Canvas { ctx, size in
            let pose = animation.sample(at: time).pose
            FigureRenderer.draw(&ctx, size: size, animation: animation, pose: pose, muscles: muscles, onAccent: onAccent)
        }
    }
}

/// Animation en boucle autonome (vignettes, montre).
struct AnimatedExerciseFigure: View {
    let animation: ExerciseAnimation
    var muscles = false
    var onAccent = false
    var playing = true
    var fps: Double = 30

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / fps, paused: !playing)) { context in
            ExerciseFigure(animation: animation,
                           time: context.date.timeIntervalSinceReferenceDate,
                           muscles: muscles, onAccent: onAccent)
        }
    }
}
