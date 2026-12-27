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
    var color: Color = Theme.text
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .quietActionStyle(color: isEnabled ? color : Theme.muted)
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
    static func coachQuiet(color: Color = Theme.text) -> CoachQuietButtonStyle {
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
