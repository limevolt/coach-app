// Typography.swift — polices de Coach (refonte, #284) :
// - Barlow Condensed (très gras, italique) : titres et chiffres ;
// - Figtree : tous les autres textes.
// Licences libres SIL OFL 1.1 (Shared/Fonts/OFL-*.txt). Fichiers dans Shared/Fonts,
// déclarés dans UIAppFonts (project.yml) pour l'iPhone et la montre.
//
// Dans une vue : toujours un rôle ci-dessous (`.screenTitle`, `.text`, `.detail`…), jamais une taille.
// Sept tailles seulement : 96, 34, 28, 22, 17, 15, 13 (plus les chronos de la montre et le « Prêt ? »).

import SwiftUI

enum CoachFont {
    static let title = "BarlowCondensed-ExtraBoldItalic"
    static let medium = "Figtree-Medium"
    static let semibold = "Figtree-SemiBold"
    static let bold = "Figtree-Bold"
}

extension Font {
    // MARK: Titres et chiffres (Barlow Condensed)

    /// Héros : le seul gros chiffre de l'écran (taille fixe).
    static let hero = figure(96)
    /// Titre de la carte du jour, lu d'un coup d'œil.
    static let dayTitle = title(48, .largeTitle)
    /// Titre d'écran.
    static let screenTitle = title(34, .largeTitle)
    /// Titre de la carte du jour, d'un bloc, d'une feuille.
    static let cardTitle = title(28, .title)
    /// Petit chiffre ou petit titre. En dessous de 22, l'italique condensé se lit mal : passer à Figtree.
    static let number = title(22, .title2)
    /// Compte à rebours « Prêt ? » de la séance guidée sur l'iPhone, lu à 2 m.
    static let guidedCountdown = figure(160)

    // MARK: Textes (Figtree)

    /// Texte courant.
    static let text = Font.custom(CoachFont.medium, size: 17, relativeTo: .body)
    /// Bouton, titre d'une ligne.
    static let strong = Font.custom(CoachFont.bold, size: 17, relativeTo: .body)
    /// Texte secondaire, unité à côté d'un chiffre.
    static let detail = Font.custom(CoachFont.medium, size: 15, relativeTo: .subheadline)
    static let detailStrong = Font.custom(CoachFont.bold, size: 15, relativeTo: .subheadline)
    /// Étiquette, petit titre (`Eyebrow`).
    static let label = Font.custom(CoachFont.bold, size: 13, relativeTo: .footnote)
    /// Petite légende.
    static let small = Font.custom(CoachFont.medium, size: 13, relativeTo: .footnote)

    // MARK: Définitions

    /// Très grand chiffre, à taille fixe (héros, chronos).
    static func figure(_ size: CGFloat) -> Font { .custom(CoachFont.title, fixedSize: size) }
    private static func title(_ size: CGFloat, _ style: Font.TextStyle) -> Font {
        .custom(CoachFont.title, size: size, relativeTo: style)
    }
}
