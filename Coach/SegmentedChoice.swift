// SegmentedChoice.swift — choix en onglets au style de Coach (maquette #45, retour du propriétaire) :
// cadre gris ; option choisie en blanc avec un texte noir, les autres en gris clair.
// Remplace le Picker segmenté natif partout sur l'iPhone (DESIGN.md).

import SwiftUI

struct SegmentedChoice<Value: Hashable>: View {
    /// Libellé VoiceOver du groupe.
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    /// Petite ligne grise sous une option (« Prévue », #1). Dite aussi à VoiceOver.
    let details: [Value: String]
    /// À côté d'un titre : juste la largeur des mots, au lieu de toute la ligne.
    let fitsText: Bool

    init(_ title: String, selection: Binding<Value>, options: [(value: Value, label: String)],
         details: [Value: String] = [:], fitsText: Bool = false) {
        self.title = title
        self._selection = selection
        self.options = options
        self.details = details
        self.fitsText = fitsText
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private var width: CGFloat? { fitsText && !typeSize.isAccessibilitySize ? nil : .infinity }

    var body: some View {
        // Très grand texte : options empilées, pour garder des libellés entiers (#44).
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.segmentSpacing)) : AnyLayout(HStackLayout(spacing: Theme.segmentSpacing))
        layout {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let on = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    // Très grand texte (options empilées) : « Prévue » à côté du libellé, pour garder la même taille.
                    let stack = typeSize.isAccessibilitySize
                        ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.s))
                        : AnyLayout(VStackLayout(spacing: Space.hairline))
                    stack {
                        Text(option.label)
                            .font(on ? .detailStrong : .detail)
                            .foregroundStyle(on ? Theme.onAccent : Theme.muted)
                        if let detail = details[option.value] {
                            Text(detail)
                                .font(.label)
                                .foregroundStyle(on ? Theme.onAccent : Theme.muted)
                        }
                    }
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(0.8)
                        .padding(.vertical, details.isEmpty || typeSize.isAccessibilitySize ? 0 : Space.xs)
                        .padding(.horizontal, fitsText ? Space.m : 0)
                        .frame(maxWidth: width, minHeight: Theme.segmentHeight)
                        .background(on ? Theme.text : Color.clear,
                                    in: RoundedRectangle(cornerRadius: Theme.segmentHeight / 2, style: .continuous))
                        // Le cadre compte aussi : on touche sur toute sa hauteur (44).
                        .contentShape(Rectangle().inset(by: -Theme.segmentSpacing))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(details[option.value].map { "\(option.label), \($0)" } ?? option.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(Theme.segmentSpacing)
        .background(Theme.card2, in: RoundedRectangle(cornerRadius: Theme.minTap / 2, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
