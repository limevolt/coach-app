// CoachControls.swift — interrupteur et case à cocher au style de Coach (#45, maquette validée) :
// activé ou coché = mangue pleine et coche ; désactivé = contour gris lisible.

import SwiftUI

// MARK: - Interrupteur (option A validée)

/// À appliquer à un `Toggle` natif : VoiceOver garde le rôle d'interrupteur et annonce « activé / désactivé ».
struct CoachToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        CoachToggleRow(configuration: configuration)
    }
}

extension ToggleStyle where Self == CoachToggleStyle {
    static var coach: CoachToggleStyle { CoachToggleStyle() }
}

private struct CoachToggleRow: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var taps = 0

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { configuration.isOn.toggle() }
            taps += 1
        } label: {
            HStack(alignment: .center, spacing: Space.m) {
                configuration.label
                    .frame(maxWidth: .infinity, alignment: .leading)
                CoachSwitch(isOn: configuration.isOn)
            }
            .frame(minHeight: Theme.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.5)
        .sensoryFeedback(.selection, trigger: taps)
        .accessibilityRepresentation {
            // Style système ici, sinon ce Toggle reprendrait `.coach` et se redessinerait sans fin.
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

/// La piste seule (aussi utilisée dans les aperçus).
struct CoachSwitch: View {
    let isOn: Bool

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? Theme.accent : Color.clear)
            Capsule()
                .strokeBorder(isOn ? Theme.accent : Theme.controlStroke, lineWidth: Theme.controlStrokeWidth)
            Circle()
                .fill(isOn ? Theme.onAccent : Theme.muted)
                .frame(width: Theme.switchThumb, height: Theme.switchThumb)
                .overlay {
                    if isOn {
                        Image(systemName: "checkmark")
                            .font(Theme.controlMarkFont)
                            .foregroundStyle(Theme.accent)
                    }
                }
                .padding(.horizontal, (Theme.switchHeight - Theme.switchThumb) / 2)
        }
        .frame(width: Theme.switchWidth, height: Theme.switchHeight)
        .accessibilityHidden(true)
    }
}

// MARK: - Case à cocher (choix multiple)

/// Carré arrondi : contour gris non coché ; coché = mangue pleine, coche noire.
/// Les ronds restent pour les choix uniques (RadioRow).
struct CoachCheckbox: View {
    let isOn: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.checkboxRadius, style: .continuous)
            .fill(isOn ? Theme.accent : Color.clear)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.checkboxRadius, style: .continuous)
                    .strokeBorder(isOn ? Theme.accent : Theme.controlStroke, lineWidth: Theme.controlStrokeWidth)
            )
            .overlay {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(Theme.controlMarkFont)
                        .foregroundStyle(Theme.onAccent)
                }
            }
            .frame(width: Theme.checkboxSize, height: Theme.checkboxSize)
            .accessibilityHidden(true)
    }
}

// MARK: - Pastille ronde d'icône (#203)

/// Icône SF Symbols dans une pastille ronde teintée, devant un titre (Adapter, assistant, détail d'activité).
/// Décorative : masquée pour VoiceOver, le titre voisin dit déjà ce qu'elle montre.
struct IconBadge: View {
    let symbol: String
    let tint: Color
    var foreground: Color = Theme.onAccent

    var body: some View {
        Image(systemName: symbol)
            .font(Theme.tintedIconFont)
            .foregroundStyle(foreground)
            .frame(width: Theme.dayDot - 4, height: Theme.dayDot - 4)
            .background(tint, in: Circle())
            .accessibilityHidden(true)
    }
}
