// CoachButtons.swift — les styles de boutons de l'iPhone (design système, #76).
// Un style par rôle, avec l'appui intégré (le bouton s'enfonce légèrement) :
// - `.coachPrimary()` : mangue pleine, l'action principale de l'écran (une seule) ; noir pendant un effort ;
// - `.coachQuiet()`   : contour gris, texte blanc, les actions secondaires.
// Le rendu vient de `primaryActionStyle` / `quietActionStyle` (Theme.swift), qui restent utilisables
// seuls pour l'étiquette d'un `Menu` (un menu n'accepte pas de style de bouton).
// `enabled` est explicite : un bouton peut être indisponible le temps d'un envoi sans devenir gris.

import SwiftUI

struct CoachPrimaryButtonStyle: ButtonStyle {
    var compact = false
    var enabled = true
    @Environment(\.onEffort) private var onEffort

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .primaryActionStyle(compact: compact, enabled: enabled, onEffort: onEffort)
            .coachPressEffect(configuration.isPressed)
    }
}

struct CoachQuietButtonStyle: ButtonStyle {
    var color: Color?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.onEffort) private var onEffort

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .quietActionStyle(color: isEnabled || onEffort ? color ?? Theme.ink(onEffort) : Theme.muted)
            .coachPressEffect(configuration.isPressed)
    }
}

/// Bouton sans habillage qui s'enfonce à l'appui (cartes, lignes, pastilles).
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.coachPressEffect(configuration.isPressed)
    }
}

extension ButtonStyle where Self == CoachPrimaryButtonStyle {
    /// Action principale. `compact` : dans une ligne, ou à côté d'un bouton discret.
    static func coachPrimary(compact: Bool = false, enabled: Bool = true) -> CoachPrimaryButtonStyle {
        CoachPrimaryButtonStyle(compact: compact, enabled: enabled)
    }
}

extension ButtonStyle where Self == CoachQuietButtonStyle {
    /// Action secondaire discrète.
    /// Sans couleur donnée : blanc, ou noir posé sur le fond mangue.
    static func coachQuiet(color: Color? = nil) -> CoachQuietButtonStyle {
        CoachQuietButtonStyle(color: color)
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var coachPressable: PressableButtonStyle { PressableButtonStyle() }
}

extension View {
    /// Effet d'appui commun à tous les boutons de l'iPhone.
    func coachPressEffect(_ isPressed: Bool) -> some View {
        self.scaleEffect(isPressed ? Theme.buttonPressedScale : 1)
            .opacity(isPressed ? Theme.buttonPressedOpacity : 1)
            .animation(.snappy(duration: 0.15), value: isPressed)
    }
}

/// Deux boutons côte à côte ; l'un sous l'autre quand la place manque (très grand texte, petit iPhone).
struct SideBySide<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            // Une ligne par bouton : un libellé coupé en deux passe plutôt dessous.
            HStack(spacing: Space.m) { content() }.lineLimit(1)
            VStack(spacing: Space.m) { content() }
        }
    }
}

/// Barre fixée en bas de l'écran (bouton principal, phrase d'explication), avec un fondu au-dessus
/// pour le contenu qui défile dessous. `fill` : fond de l'écran ou de la feuille.
struct BottomBar<Content: View>: View {
    var fill: Color = Theme.bg
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) { content() }
            .padding(.horizontal, Theme.screenMargin)
            .padding(.top, Space.m)
            .padding(.bottom, Theme.barBottom)
            .background(fill)
            .background(alignment: .top) {
                LinearGradient(colors: [fill.opacity(0), fill], startPoint: .top, endPoint: .bottom)
                    .frame(height: Theme.bottomFadeHeight)
                    .offset(y: -Theme.bottomFadeHeight)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

extension Theme {
    /// Sous un bouton du bas : il descend près du trait d'accueil, sans grand vide. iPhone à bouton : une petite marge.
    @MainActor static var barBottom: CGFloat {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        return (window?.safeAreaInsets.bottom ?? 0) > 0 ? -Space.s : Space.s
    }
}
