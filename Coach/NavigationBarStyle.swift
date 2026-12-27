// NavigationBarStyle.swift — boutons du haut au style de Coach (#64, maquette validée).
// Plus de bulle de verre : texte ou icône posés sur le fond, en blanc ; la validation d'une
// feuille (« Appliquer », « Enregistrer »…) en mangue, gras ; grise quand elle est inactive.
// En haut de page, la barre est transparente ; dès que la page défile, elle prend le fond de
// l'app avec un trait fin dessous, pour que les boutons restent lisibles.
// Sous iOS 26, Liquid Glass est désactivé pour l'app (UIDesignRequiresCompatibility, project.yml) :
// ces réglages s'appliquent alors comme sous iOS 17 et 18. À revoir avant Xcode 27, qui retirera
// cette option (voir DESIGN.md).

import SwiftUI
import UIKit

enum NavigationBarStyle {
    static func apply() {
        let bar = UINavigationBar.appearance()
        bar.standardAppearance = appearance(scrolled: true)
        bar.compactAppearance = appearance(scrolled: true)
        bar.scrollEdgeAppearance = appearance(scrolled: false)
        bar.compactScrollEdgeAppearance = appearance(scrolled: false)
        // Chevron du retour et icônes (•••, +) : blancs.
        bar.tintColor = UIColor(Theme.text)
    }

    private static func appearance(scrolled: Bool) -> UINavigationBarAppearance {
        let look = UINavigationBarAppearance()
        if scrolled {
            look.configureWithOpaqueBackground()
            look.backgroundColor = UIColor(Theme.bg)
            look.shadowColor = UIColor(Theme.separator)
        } else {
            look.configureWithTransparentBackground()
        }
        // Grand titre en Barlow Condensed, le reste en Figtree, à une taille qui suit Dynamic Type.
        let text = UIColor(Theme.text)
        look.largeTitleTextAttributes = [.font: font(CoachFont.title, 34, .largeTitle), .foregroundColor: text]
        look.titleTextAttributes = [.font: font(CoachFont.bold, 17, .headline), .foregroundColor: text]

        // Chevron du retour en blanc, quelle que soit la teinte de l'app (mangue).
        let chevronConfig = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        if let chevron = UIImage(systemName: "chevron.backward", withConfiguration: chevronConfig)?
            .withTintColor(UIColor(Theme.text), renderingMode: .alwaysOriginal) {
            look.setBackIndicatorImage(chevron, transitionMaskImage: chevron)
        }

        let plain = UIBarButtonItemAppearance(style: .plain)
        style(plain, font: CoachFont.semibold, color: Theme.text)
        look.buttonAppearance = plain
        look.backButtonAppearance = plain

        let done = UIBarButtonItemAppearance(style: .done)
        style(done, font: CoachFont.bold, color: Theme.accent)
        look.doneButtonAppearance = done
        return look
    }

    private static func style(_ item: UIBarButtonItemAppearance, font name: String, color: Color) {
        let uiFont = font(name, 17, .body)
        item.normal.titleTextAttributes = [.font: uiFont, .foregroundColor: UIColor(color)]
        item.highlighted.titleTextAttributes = [.font: uiFont,
                                                .foregroundColor: UIColor(color.opacity(Theme.pressedOpacity))]
        item.disabled.titleTextAttributes = [.font: uiFont, .foregroundColor: UIColor(Theme.muted)]
    }

    private static func font(_ name: String, _ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont {
        guard let base = UIFont(name: name, size: size) else {
            return .preferredFont(forTextStyle: style)
        }
        return UIFontMetrics(forTextStyle: style).scaledFont(for: base)
    }
}

/// Icône d'un bouton du haut (•••, +) : posée sur le fond, sans bulle, cible de 44 pt.
struct BarIcon: View {
    let systemName: String
    var body: some View {
        Image(systemName: systemName)
            .font(Theme.barIconFont)
            .foregroundStyle(Theme.text)
            .frame(width: Theme.minTap, height: Theme.minTap)
            .contentShape(Rectangle())
    }
}
