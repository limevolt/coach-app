// WatchButtons.swift — les styles de boutons de la montre, les mêmes partout.
// - principal : pilule mangue, texte noir (Commencer, Série faite, Enregistrer) ; noire sur le fond mangue d'un effort
// - discret (`.coachQuiet`, même rôle que sur l'iPhone) : contour gris, texte blanc (passer, terminer)

import SwiftUI

struct CoachPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration)
    }

    private struct StyledLabel: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.onEffort) private var onEffort

        var body: some View {
            configuration.label
                .labelStyle(.titleAndIcon)
                .font(.strong)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(!isEnabled ? Theme.muted : (onEffort ? Theme.text : Theme.onAccent))
                .padding(.horizontal, Space.s)
                .frame(maxWidth: .infinity, minHeight: Theme.watchPrimaryHeight)
                .background(!isEnabled ? Theme.card2 : (onEffort ? Theme.onAccent : Theme.accent), in: Capsule())
                .scaleEffect(configuration.isPressed ? Theme.buttonPressedScale : 1)
                .opacity(configuration.isPressed ? Theme.buttonPressedOpacity : 1)
        }
    }
}

struct CoachQuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.detailStrong)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .labelStyle(.titleAndIcon)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, Space.m)
            .frame(maxWidth: .infinity, minHeight: Theme.watchQuietHeight)
            .background(configuration.isPressed ? Theme.card2 : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.controlStroke, lineWidth: Theme.controlStrokeWidth))
            .contentShape(Capsule())
    }
}

/// Réponse moins mise en avant, dans une question du coach : pilule grise.
struct CoachSoftButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.strong)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, Space.m)
            .frame(maxWidth: .infinity, minHeight: Theme.watchPrimaryHeight)
            .background(Theme.card2, in: Capsule())
            .opacity(configuration.isPressed ? Theme.buttonPressedOpacity : 1)
            .contentShape(Capsule())
    }
}

extension ButtonStyle where Self == CoachSoftButtonStyle {
    static var coachSoft: CoachSoftButtonStyle { CoachSoftButtonStyle() }
}

extension ButtonStyle where Self == CoachPrimaryButtonStyle {
    static var coachPrimary: CoachPrimaryButtonStyle { CoachPrimaryButtonStyle() }
}

extension ButtonStyle where Self == CoachQuietButtonStyle {
    static var coachQuiet: CoachQuietButtonStyle { CoachQuietButtonStyle() }
}
