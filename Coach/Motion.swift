// Motion.swift — les mouvements de la refonte (#237) : ce qui s'ouvre part de ce qu'on a touché, et y retourne.
// Durées et courbes de la maquette. « Réduire les animations » : un simple fondu.

import SwiftUI

enum Motion {
    /// Une page s'ouvre, puis se replie plus vite.
    static let open = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.5)
    static let close = Animation.easeIn(duration: 0.32)
    /// Un message, une réponse, une pastille qui arrive : un petit rebond.
    static let bounce = Animation.timingCurve(0.2, 1.4, 0.4, 1, duration: 0.4)
    /// Écart entre deux réponses qui arrivent l'une après l'autre.
    static let step = 0.06
}

/// Un cercle qui grandit depuis un point jusqu'à couvrir l'écran, marges du système comprises.
private struct GrowingCircle: Shape {
    var progress: CGFloat
    let from: CGPoint
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let small = Theme.coachBubble / 2
        // Au-delà du coin le plus loin, encoche et barre du bas comprises.
        let large = hypot(rect.width, rect.height) * 1.3
        let radius = small + (large - small) * progress
        return Path(ellipseIn: CGRect(x: from.x - radius, y: from.y - radius, width: radius * 2, height: radius * 2))
    }
}

private struct CircleReveal: ViewModifier {
    let progress: CGFloat
    let from: CGPoint

    func body(content: Content) -> some View {
        content
            // C'est la bulle, mangue, qui grandit : la page apparaît dedans.
            .overlay { Theme.accent.ignoresSafeArea().opacity(1 - progress).allowsHitTesting(false) }
            .clipShape(GrowingCircle(progress: progress, from: from))
    }
}

extension AnyTransition {
    /// S'ouvre en cercle depuis `point` et s'y referme.
    static func circle(from point: CGPoint) -> AnyTransition {
        .modifier(active: CircleReveal(progress: 0, from: point), identity: CircleReveal(progress: 1, from: point))
    }

    /// Un message qui arrive de son côté du fil.
    static func pop(_ anchor: UnitPoint) -> AnyTransition { .scale(scale: 0.6, anchor: anchor).combined(with: .opacity) }
}

/// Arrive avec un petit rebond, à son tour dans la file.
private struct PopIn: ViewModifier {
    let order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown || reduceMotion ? 1 : 0.6)
            .opacity(shown ? 1 : 0)
            .onAppear {
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Motion.bounce.delay(Double(order) * Motion.step)) { shown = true }
            }
    }
}

extension EnvironmentValues {
    /// Ce qui relie une carte à la page qu'elle ouvre.
    @Entry var zoom: Namespace.ID?
    /// « C'est parti » et l'écran de séance, posé tout en haut de l'app.
    @Entry var startZoom: Namespace.ID?
}

private struct ZoomSource<ID: Hashable>: ViewModifier {
    let id: ID
    let radius: CGFloat
    @Environment(\.zoom) private var zoom

    func body(content: Content) -> some View {
        if #available(iOS 18, *), let zoom {
            content.matchedTransitionSource(id: id, in: zoom) {
                $0.background(.clear).clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
        } else {
            content
        }
    }
}

extension View {
    func popIn(_ order: Int = 0) -> some View { modifier(PopIn(order: order)) }

    /// La page ouverte avec le même `id` grandit depuis cette vue (iOS 18 ; avant : le glissement habituel).
    /// `radius` : arrondi de la vue, gardé quand la page s'y replie (sinon un carré noir apparaît un instant).
    func zoomSource(_ id: some Hashable, radius: CGFloat = Radius.card) -> some View { modifier(ZoomSource(id: id, radius: radius)) }

    /// Page qui grandit depuis la vue marquée `zoomSource` du même `id`, et s'y replie.
    @ViewBuilder func zoomed(from id: some Hashable, in space: Namespace.ID) -> some View {
        if #available(iOS 18, *) {
            navigationTransition(.zoom(sourceID: id, in: space))
        } else {
            self
        }
    }
}

/// Croix ronde des pages qui s'ouvrent en grand.
struct CloseButton: View {
    let label: String
    var fill = Theme.card2
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(Theme.iconFont).foregroundStyle(Theme.text)
                .frame(width: Theme.quietButtonHeight, height: Theme.quietButtonHeight)
                .background(fill, in: Circle())
        }
        .buttonStyle(.coachPressable)
        .accessibilityLabel(label)
        .accessibilityIdentifier("fermer-page")
    }
}
