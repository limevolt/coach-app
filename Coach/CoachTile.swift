// CoachTile.swift — encadré « Coach » dans une carte ou une feuille (#154, #159, #205).

import SwiftUI

/// Encadré « Coach » dans une carte : une phrase, une ligne grise, et une action discrète facultative.
/// Avis avant de générer une séance (#159), mini-séance d'un jour de repos (#205).
struct CoachTile: View {
    struct Action {
        var label: String
        var symbol: String?
        var run: () -> Void
    }

    let text: String
    let detail: String
    /// Icône devant la phrase (flèche vers le haut ou le bas), de la couleur du texte.
    var symbol: String?
    var action: Action?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            // Lu d'un bloc par VoiceOver : « Coach. Phrase. Ligne grise. », puis le bouton à part.
            VStack(alignment: .leading, spacing: Space.s) {
                Label { Text("Coach") } icon: { Image(systemName: "bubble.left") }
                    .labelStyle(EyebrowLabelStyle())
                Group {
                    if let symbol {
                        Label { Text(text) } icon: { Image(systemName: symbol) }
                    } else {
                        Text(text)
                    }
                }
                .font(.text).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.detail).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Coach. \(text). \(detail)")
            if let action {
                Button(action: action.run) {
                    Group {
                        if let symbol = action.symbol {
                            Label(action.label, systemImage: symbol)
                        } else {
                            Text(action.label)
                        }
                    }
                    .padding(.horizontal, Space.m)
                }
                .buttonStyle(.coachQuiet())
                // Largeur ajustée au texte, alignée à gauche (maquette) : ne concurrence pas « Démarrer ».
                // Aux tailles d'accessibilité, pleine largeur : le libellé passe à la ligne dans la tuile.
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
            }
        }
        .padding(Theme.tilePadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card2, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
        .animation(reduceMotion ? nil : .snappy, value: text + detail)
    }
}
