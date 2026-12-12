// SegmentedChoice.swift — choix en onglets au style de Coach (maquette #45, retour du propriétaire) :
// cadre gris fin ; option choisie sur fond Theme.card2, contour citron vert et texte blanc semi-gras,
// comme un jour choisi (#74 : le fond seul ne se voyait pas sur une ligne grise) ; les autres en gris.
// Remplace le Picker segmenté natif partout sur l'iPhone (DESIGN.md).

import SwiftUI

struct SegmentedChoice<Value: Hashable>: View {
    /// Libellé VoiceOver du groupe.
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    /// Petite ligne grise sous une option (« Prévue », #1). Dite aussi à VoiceOver.
    let details: [Value: String]

    init(_ title: String, selection: Binding<Value>, options: [(value: Value, label: String)],
         details: [Value: String] = [:]) {
        self.title = title
        self._selection = selection
        self.options = options
        self.details = details
    }

    @Environment(\.dynamicTypeSize) private var typeSize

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
                            .font(.coach(.subheadline, weight: on ? .semibold : .medium))
                            .foregroundStyle(on ? Theme.text : Theme.muted)
                        if let detail = details[option.value] {
                            Text(detail)
                                .font(.label)
                                .foregroundStyle(Theme.muted)
                        }
                    }
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(0.8)
                        .padding(.vertical, details.isEmpty || typeSize.isAccessibilitySize ? 0 : Space.xs)
                        .frame(maxWidth: .infinity, minHeight: Theme.minTap)
                        .background(on ? Theme.card2 : Color.clear,
                                    in: RoundedRectangle(cornerRadius: Theme.segmentRadius, style: .continuous))
                        .overlay {
                            if on {
                                RoundedRectangle(cornerRadius: Theme.segmentRadius, style: .continuous)
                                    .strokeBorder(Theme.accent, lineWidth: Theme.selectionStroke)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(details[option.value].map { "\(option.label), \($0)" } ?? option.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(Theme.segmentSpacing)
        .overlay(RoundedRectangle(cornerRadius: Theme.smallButtonRadius, style: .continuous)
            .stroke(Theme.line, lineWidth: Theme.quietStroke))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
