// Theme.swift — identité visuelle de Coach (iPhone + montre)
// ⚠️ Ce fichier doit appartenir AUX DEUX cibles.
// Refonte (#284) : noir et mangue. Une seule couleur, un seul héros par écran, cartes sans bordure.

import SwiftUI
#if os(watchOS)
import WatchKit
#endif

enum Theme {
    /// Fond de tous les écrans.
    static let bg = Color(hex: 0x0A0A0B)
    /// Carte.
    static let card = Color(hex: 0x1A1A1D)
    /// Fond un cran plus clair : étiquette, tuile dans une carte, choix sélectionné, bouton indisponible.
    static let card2 = Color(hex: 0x26262B)
    /// Trait décoratif (barre d'onglets). Jamais pour un contour qui dit quelque chose : `controlStroke`.
    static let line = Color(hex: 0x4A4A52)
    /// Séparateur entre deux lignes d'une liste.
    static let separator = card2
    /// Contour d'un bouton discret, d'un choix, d'un jour prévu : au moins 3:1 sur tous les fonds.
    static let controlStroke = Color(hex: 0x85858F)
    static let chevron = controlStroke
    /// Partie vide d'une barre de progression (au moins 3:1 sur le fond et sur une carte).
    static let track = Color(hex: 0x6A6A73)
    /// Activité en plus (autre app, #54) : pastille grise.
    static let extraFill = Color(hex: 0x3A3A41)
    static let text = Color.white
    static let muted = Color(hex: 0xB4B4BC)
    /// Mangue, la seule couleur : l'action principale, ce qui est fait, aujourd'hui, l'effort en cours.
    static let accent = Color(hex: 0xFF9500)
    /// Dessin d'une séance sur la mangue : la même teinte, plus sombre (décoratif).
    static let accentShade = Color(hex: 0xD17A00)
    /// Texte et icône posés sur la mangue.
    static let onAccent = bg
    /// Rouge : supprimer, erreur, alerte de douleur. Toujours avec une icône ou un mot.
    static let danger = Color(hex: 0xFF6B61)
    static let dangerBg = Color(hex: 0x2A1513)

    // Montre
    /// Petit écran (41 mm et moins) : chronos et titres un cran plus petits.
    static let watchIsSmall: Bool = {
        #if os(watchOS)
        return WKInterfaceDevice.current().screenBounds.width < 190
        #else
        return false
        #endif
    }()
    /// Montre, pendant la séance : nom de l'exercice.
    static let watchExercise: Font = watchIsSmall ? .number : .cardTitle
    /// Montre : chrono d'effort ou de repos, le plus grand possible. `long` : dix minutes et plus.
    static func watchCountdown(long: Bool = false) -> Font {
        .figure(watchIsSmall ? (long ? 62 : 82) : (long ? 76 : 98))
    }
    /// Montre : répétitions à faire (il faut aussi la place du poids et de « Série faite »).
    static let watchReps = Font.figure(watchIsSmall ? 54 : 66)
    /// Montre : compte à rebours de départ (« 3 »).
    static let watchStartCountdown = Font.figure(watchIsSmall ? 88 : 108)
    /// Montre : marge autour du contenu, pour qu'aucun texte ne touche le bord arrondi de l'écran (#23).
    static let watchMargin: CGFloat = 8
    /// Montre : contour de la valeur réglée par la Digital Crown.
    static let watchValueRadius: CGFloat = Radius.s
    /// Montre : grands boutons de la page de commandes (pause, passer, repos, terminer).
    static let watchControlHeight: CGFloat = watchIsSmall ? 48 : 56
    static let watchControlRadius: CGFloat = 20
    static let watchPrimaryHeight: CGFloat = 52
    static let watchQuietHeight: CGFloat = 44
    /// Pilule de zone pendant la course ; petite au-dessus de « Suivant ».
    static let watchZoneHeight: CGFloat = 44
    static let watchZoneCompact: CGFloat = 32
    /// Départ : le symbole du sport, seul au-dessus du titre. Bulle du coach, chiffres des totaux, séries faites.
    static let watchStartSymbol: CGFloat = watchIsSmall ? 28 : 56
    static let watchCoachMark: CGFloat = 28
    /// Bas de l'heure du système : rien au-dessus.
    static let watchClock: CGFloat = watchIsSmall ? 32 : 42
    static let watchTotal = Font.figure(watchIsSmall ? 30 : 36)
    static let watchPip = CGSize(width: 22, height: 6)
    static let watchControlIcon = Font.system(size: 22, weight: .bold)
    static let watchStepIcon = Font.system(size: 16, weight: .bold)
    static let watchMeasureIcon = Font.system(size: 12, weight: .bold)
    static let watchDoneIcon = Font.system(size: 18, weight: .heavy)
    static let watchDoneCircle: CGFloat = 34

    // Boutons et cartes de l'iPhone
    /// Une seule hauteur pour tous les boutons ; `minTap` = cible tactile minimale (44 pt).
    static let primaryButtonHeight: CGFloat = 48
    static let quietButtonHeight: CGFloat = 48
    static let minTap: CGFloat = 44
    /// Hauteur d'une ligne de liste simple (titre + valeur + chevron).
    static let rowHeight: CGFloat = 54
    /// Colonne de l'icône d'une ligne de séance.
    static let rowIconWidth: CGFloat = 24
    /// Contour d'un choix : mangue et épais quand il est choisi, gris sinon ; bouton discret.
    static let selectionStroke: CGFloat = 3
    static let controlStrokeWidth: CGFloat = 2
    /// Trait fin : séparateur, barre d'onglets.
    static let quietStroke: CGFloat = 1
    /// Marge intérieure d'un champ de saisie ou d'une pastille de choix.
    static let fieldPadding: CGFloat = Space.l
    static let chipPadding: CGFloat = Space.m
    /// Choix en onglets (SegmentedChoice) : une pilule de 36 dans un cadre de 44, 4 tout autour.
    static let segmentHeight: CGFloat = 36
    static let segmentSpacing: CGFloat = Space.xs
    /// Case à cocher (choix multiple) et interrupteur Coach (#45).
    static let checkboxSize: CGFloat = 26
    static let checkboxRadius: CGFloat = Radius.xs
    /// Rond d'un choix unique et son point noir.
    static let radioSize: CGFloat = 24
    static let radioInset: CGFloat = 8
    static let switchWidth: CGFloat = 56
    static let switchHeight: CGFloat = 34
    static let switchThumb: CGFloat = 24
    static let controlMarkFont = Font.system(size: 14, weight: .heavy)
    /// Fondu au-dessus d'une barre d'action fixée en bas : le contenu qui défile dessous n'est pas tranché.
    static let bottomFadeHeight: CGFloat = 32
    /// Étiquette discrète à côté d'un choix (« Conseillé », #57).
    static let tagRadius: CGFloat = Radius.xs
    /// Gros bouton de ressenti (#54).
    static let effortButtonHeight: CGFloat = 60
    /// Feuille « Noter mon effort » (#54).
    static let effortSheetHeight: CGFloat = 240
    /// Barres d'intensité (1 à 4) d'un niveau du plan (#57) : largeur, espace, hauteur de la 1re et pas.
    static let intensityBarWidth: CGFloat = 5
    static let intensityBarSpacing: CGFloat = 3
    static let intensityBarBase: CGFloat = 6
    static let intensityBarStep: CGFloat = 4

    // Espacements iPhone (multiples de 4/8)
    /// Marge latérale de l'écran.
    static let screenMargin: CGFloat = 20
    /// Espace entre deux blocs d'un écran.
    static let blockSpacing: CGFloat = Space.xl  // 24 (choix du propriétaire, 24/11/2026, #76)
    /// Vignettes d'exercices du détail de séance (maquette validée) : hauteur de l'image,
    /// espace entre deux colonnes.
    static let exerciseTileHeight: CGFloat = 160
    static let tileSpacing: CGFloat = Space.m
    /// Séance guidée sur l'iPhone (maquette validée) : visuel, boutons précédent / suivant et pause.
    static let guidedProgressHeight: CGFloat = 7
    /// Sur fond mangue : segments au contour noir, un peu plus hauts.
    static let guidedControlIcon = Font.system(size: 20, weight: .bold)
    static let guidedDoneIcon = Font.system(size: 34, weight: .bold)
    /// Page « Course en cours » (#152) : le symbole du sport, dans son disque.
    static let runningSymbol: CGFloat = 64
    static let runningIconCircle: CGFloat = 120
    /// Pastille effort / récup du déroulé d'une course.
    static let stepDot: CGFloat = 10
    /// Renfo guidé (#142) : visuel un peu plus petit (nom, série et reps en dessous), aperçu au repos.
    static let guidedStrengthVisualHeight: CGFloat = 300
    /// Hauteur minimale d'un visuel qui rétrécit quand la place manque.
    static let guidedMinVisualHeight: CGFloat = 96
    /// Pastille de la coche « Ton plan est prêt » et taille de la coche.
    static let creationDone: CGFloat = 96
    static let creationDoneIcon = Font.system(size: 44, weight: .bold)
    /// Pastille d'un jour de la semaine (accueil).
    static let dayDot: CGFloat = 44
    static let dayDotSymbol: CGFloat = 19
    /// Séance faite aujourd'hui : écart entre la pastille pleine et son anneau.
    static let dayRingGap: CGFloat = 6
    /// Petit badge sur une pastille (séance manquée, deux séances le même jour).
    static let dotBadge: CGFloat = 16
    /// Sport déjà fait un jour où la séance reste à faire (#221).
    static let sportBadge: CGFloat = 20
    /// Indicateur de page sous la semaine (#164) : point, et trait de la semaine affichée.
    static let pageDot: CGFloat = 6
    static let pageDotCurrent: CGFloat = 18
    static let tileSymbol: CGFloat = 24
    /// Tuile d'un jour libre dans « Adapter » (#73) et point « jour d'entraînement » dessous.
    static let dayTileWidth: CGFloat = 54
    static let dayTileHeight: CGFloat = 68
    static let dayTileSpacing: CGFloat = Space.s
    static let trainingDayDot: CGFloat = 6
    /// Petit titre gris au-dessus d'un choix qui dépend d'un autre (« Genre de course », « Matériel »).
    static let subChoiceTitleSpacing: CGFloat = Space.s

    // Barres de l'iPhone (#64) : barre d'onglets maison et boutons du haut sans bulle
    /// Hauteur de la barre d'onglets (hors zone du bas de l'écran).
    static let tabBarHeight: CGFloat = 56
    /// Trait mangue au-dessus de l'onglet choisi.
    static let tabIndicatorWidth: CGFloat = 44
    static let tabIndicatorHeight: CGFloat = 4
    /// Pastille d'un onglet appuyé.
    static let tabPressInset: CGFloat = 4
    static let tabPressOpacity = 0.6
    /// Espace entre l'icône et le libellé d'un onglet ; hauteur réservée à l'icône.
    static let tabItemSpacing: CGFloat = 3
    /// Air entre le trait du haut de la barre et les icônes (retour du propriétaire, #64).
    static let tabItemTopPadding: CGFloat = Space.s
    static let tabIconHeight: CGFloat = 26
    /// Marge sous les libellés sur un iPhone à bouton d'accueil.
    static let tabBarBottomPadding: CGFloat = 6
    /// Icône d'un onglet (taille fixe, comme la barre d'Apple).
    static let tabIconFont = Font.system(size: 22, weight: .medium)
    /// Libellé d'un onglet : 13, taille fixe (appui long = visionneuse de grand contenu).
    static let tabLabelFont = Font.custom(CoachFont.semibold, fixedSize: 13)
    static let tabLabelSelectedFont = Font.custom(CoachFont.bold, fixedSize: 13)
    /// Icône d'un bouton du haut (•••, +), posée sur le fond, sans bulle.
    static let barIconFont = Font.system(size: 20, weight: .semibold)
    /// Bouton du haut appuyé : atténué.
    static let pressedOpacity: Double = 0.45
    /// Choix impossible (niveau grisé, #46) : titre et barres atténués, la raison reste lisible.
    static let unavailableOpacity: Double = 0.5
    /// Voile noir derrière la fenêtre de Coach.
    static let dimOpacity: Double = 0.8

    // Coach et progrès (#285)
    /// Bulle du coach à côté de son mot.
    /// Calendrier : pastille d'un jour, symbole dedans, colonne de la semaine.
    static let calendarDot: CGFloat = 38
    static let calendarSymbol: CGFloat = 18
    static let calendarWeekWidth: CGFloat = 36
    static let calendarSymbolFont = Font.system(size: 17, weight: .bold)
    /// Jour prévu : pointillés.
    static let plannedDash: [CGFloat] = [2, 4]
    /// Flammes : semaine parfaite dans le calendrier, carte des semaines actives.
    static let weekFlame: CGFloat = 30
    static let cardFlame: CGFloat = 46
    /// Symbole d'une séance sur sa carte ; pastille d'un record.
    static let itemSymbol: CGFloat = 36
    static let itemSymbolFont = Font.system(size: 28, weight: .bold)
    static let recordDot: CGFloat = 34
    /// Courbes : épaisseur, hauteur, point d'arrivée.
    static let curveStroke: CGFloat = 8
    static let curveHeight: CGFloat = 118
    static let curveDot: CGFloat = 24
    static let curveDotStroke: CGFloat = 5
    static let curvePoint: CGFloat = 14
    /// Repères derrière la courbe du cœur : discrets, la courbe passe devant.
    static let curveGridStroke: CGFloat = 1
    static let curveGridOpacity = 0.3
    /// Trait d'une séance comptée avant la première courbe.
    static let countBar: CGFloat = 12

    // Badges (#220)
    /// Contour et bandes d'un badge pas encore gagné.
    static let badgeEdge = Color(hex: 0x77777F)
    static let badgeStripe = Color(hex: 0x303036)
    /// Largeur d'un badge : en grand, en tête d'une partie, à trois par ligne, dans une ligne.
    static let badgeBig: CGFloat = 224
    static let badgeTop: CGFloat = 104
    static let badgeCell: CGFloat = 124
    static let badgeRow: CGFloat = 88
    static let badgeMini: CGFloat = 60

    // Accueil et conversation (#286)
    /// Bulle flottante du coach, son écart aux bords, et la pastille des nouveaux messages.
    static let coachBubble: CGFloat = 44
    static let coachBadge: CGFloat = 22
    static let coachBubbleGap: CGFloat = 12
    /// Largeur d'un message : le fil se lit de gauche à droite.
    static let messageMaxWidth: CGFloat = 290
    /// Sous la carte du jour : la place de la bulle, avec la marge au-dessus des onglets.
    static let homeBottom: CGFloat = coachBubble + coachBubbleGap + Space.m - bottomFadeHeight
    /// Dessin de la séance : il prend la place libre, entre ces deux hauteurs.
    static let effortTightHeight: CGFloat = 72
    static let effortHeight: CGFloat = 220
    static let freeWeekHeight: CGFloat = 360
    static let bigFlame: CGFloat = 96
    static let weekScoreHeight: CGFloat = 138
    static let effortStroke: CGFloat = 14
    static let effortEnd: CGFloat = 26
    /// Durée d'un bloc : elle s'étire avec la carte.
    static let blockTimeWidth: CGFloat = 66
    static let blockTimeHeight: ClosedRange<CGFloat> = 34...48
    static let breathCircle: CGFloat = 150
    /// Vide de la police au-dessus des lettres du grand titre de l'accueil.
    static let dayTitleTop: CGFloat = 12
    /// Liseré noir autour de la bulle du coach.
    static let bubbleHalo: CGFloat = 5
    // Séance guidée (#288)
    static let guidedTouch: CGFloat = 72
    static let stageBase: CGFloat = 12
    static let stageStep: CGFloat = 5
    static let raceDot: CGFloat = 20
    // Premier lancement (#289)
    static let helloSymbol: CGFloat = 200
    static let talkSymbol: CGFloat = 84
    static let talkSportTile: CGFloat = 180
    static let talkDayOn: CGFloat = 300
    static let talkDayOff: CGFloat = 110
    static let creationRing: CGFloat = 250
    static let creationSymbol: CGFloat = 130
    static let gaugeBar: CGFloat = 4
    /// Détail d'une course : une répétition.
    static let repeatDot = CGSize(width: 16, height: 12)
    static let gaugeStep: CGFloat = 3
    static let raceTrack: CGFloat = 6
    static let breathRing: CGFloat = 14
    static let headerFlame: CGFloat = 26
    // Chemin du plan (#287)
    static let pathStroke: CGFloat = 14
    static let pathRow: CGFloat = 88
    /// Place des demi-tours, de chaque côté du chemin.
    static let pathMargin: CGFloat = 34
    static let pathDot: CGFloat = 36
    static let pathBigDot: CGFloat = 44
    /// Légende du bloc course : un bout du trait noir du chemin.
    static let pathLegend = CGSize(width: 28, height: 14)
    static let pathSmallDot: CGFloat = 30
    static let pathDotStroke: CGFloat = 3
    static let pathFlame: CGFloat = 20
    static let pathDotFont = Font.custom(CoachFont.title, fixedSize: 22)
    static let pathSmallDotFont = Font.custom(CoachFont.title, fixedSize: 17)
    static let dayLabelWidth: CGFloat = 24
    /// « J-67 », devant l'objectif et les courses du plan.
    static let countdownWidth: CGFloat = 52
    static let restDot: CGFloat = 6
    // « Tes jours » (#292) : trois hauteurs de colonne, pointe et carte du jour choisi.
    static let dayPerform: CGFloat = 246
    static let dayCalm: CGFloat = 148
    static let dayRest: CGFloat = 94
    static let dayPointer = CGSize(width: 20, height: 9)
    static let dayCardHeight: CGFloat = 172

    // Icônes SF Symbols (taille fixe, graisse commune)
    /// Icône d'un bouton rond ou d'un état (•••, ✓ d'une ligne).
    static let iconFont = Font.system(size: 17, weight: .semibold)
    /// Icône du type dans une pastille ou en début de ligne.
    static let smallIconFont = Font.system(size: 15, weight: .semibold)
    /// Icône sur une pastille pleine (plus grasse pour rester lisible).
    static let tintedIconFont = Font.system(size: 15, weight: .bold)
    /// Chevron de fin de ligne, coche d'une étiquette.
    static let chevronFont = Font.system(size: 12, weight: .bold)
    /// Badge sur une pastille : icône « ! » et chiffre (taille fixe, le badge ne grandit pas).
    static let badgeFont = Font.system(size: 9, weight: .heavy)
    /// Bouton « lecture / pause » de la fiche d'un exercice, départ d'un minuteur libre.
    static let playIcon = Font.system(size: 22, weight: .bold)
    static let badgeTextFont = Font.custom(CoachFont.bold, fixedSize: 10)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

extension EnvironmentValues {
    /// Posé sur le fond mangue d'un effort en cours : textes, icônes et boutons passent en noir (`Theme.ink`).
    @Entry var onEffort = false
}

extension Theme {
    /// Couleur du texte et des icônes selon le fond : noir sur la mangue de l'effort, blanc ailleurs.
    static func ink(_ onEffort: Bool) -> Color { onEffort ? onAccent : text }
    /// Texte secondaire : pas de gris lisible sur la mangue, il reste noir.
    static func mutedInk(_ onEffort: Bool) -> Color { onEffort ? onAccent : muted }
}

extension View {
    /// Bouton principal plein, en mangue ; noir sur le fond mangue d'un effort. Indisponible : gris lisible (#45).
    func primaryActionStyle(compact: Bool = false, enabled: Bool = true, onEffort: Bool = false) -> some View {
        self.font(.strong)
            .foregroundStyle(!enabled ? Theme.muted : (onEffort ? Theme.text : Theme.onAccent))
            .multilineTextAlignment(.center)
            .padding(.vertical, Space.s)
            .padding(.horizontal, Space.l)
            .frame(maxWidth: .infinity, minHeight: compact ? Theme.quietButtonHeight : Theme.primaryButtonHeight)
            .background(!enabled ? Theme.card2 : (onEffort ? Theme.onAccent : Theme.accent),
                        in: RoundedRectangle(cornerRadius: Theme.primaryButtonHeight / 2, style: .continuous))
            .contentShape(Rectangle())
    }

    /// Bouton discret (contour gris, texte blanc par défaut), pleine largeur : « Voir le détail », « Adapter ».
    func quietActionStyle(color: Color = Theme.text) -> some View {
        self.font(.strong)
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
            .padding(.vertical, Space.s)
            .padding(.horizontal, Space.s)
            .frame(maxWidth: .infinity, minHeight: Theme.quietButtonHeight)
            .overlay(RoundedRectangle(cornerRadius: Theme.quietButtonHeight / 2, style: .continuous)
                .strokeBorder(color == Theme.onAccent ? color : Theme.controlStroke, lineWidth: Theme.controlStrokeWidth))
            .contentShape(Rectangle())
    }
}

extension View {
    /// Choix sélectionnable (#45) : fond gris et contour mangue quand choisi, contour gris sinon.
    /// La mangue pleine reste réservée à l'action principale.
    func selectableStyle(isOn: Bool) -> some View {
        self.background(isOn ? Theme.card2 : Color.clear, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                .strokeBorder(isOn ? Theme.accent : Theme.controlStroke,
                              lineWidth: isOn ? Theme.selectionStroke : Theme.controlStrokeWidth))
            .contentShape(Rectangle())
    }

    /// Champ de saisie sur fond gris arrondi (#45).
    func fieldStyle() -> some View {
        self.font(.text)
            .padding(.horizontal, Theme.fieldPadding)
            .frame(minHeight: Theme.primaryButtonHeight)
            .background(Theme.card2, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
    }
}

/// Carte pleine, sans bordure par défaut (#40). Une bordure colorée reste possible pour un
/// avertissement (`stroke: Theme.danger`).
struct CardModifier: ViewModifier {
    var padding: CGFloat = Theme.cardPadding
    var radius: CGFloat = Radius.card
    var fill: Color = Theme.card
    var stroke: Color = .clear

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(stroke, lineWidth: 1))
    }
}

extension View {
    func card(padding: CGFloat = Theme.cardPadding, radius: CGFloat = Radius.card, fill: Color = Theme.card, stroke: Color = .clear) -> some View {
        modifier(CardModifier(padding: padding, radius: radius, fill: fill, stroke: stroke))
    }
}

/// Petit titre, gris par défaut. Blanc à côté d'un symbole de sport, mangue pour « Fait », rouge pour une alerte.
struct Eyebrow: View {
    let text: String
    var color: Color = Theme.muted

    var body: some View {
        Text(text)
            .font(.label)
            .foregroundStyle(color)
    }
}

/// Chiffre + unité grise (« 42 min », « 6 /10 ») avec son libellé dessous.
struct StatValue: View {
    let value: String
    var unit: String? = nil
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.hairline) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(value).font(.number).foregroundStyle(Theme.text)
                if let unit { Text(unit).font(.detail).foregroundStyle(Theme.muted) }
            }
            Text(label).font(.small).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Étiquette arrondie (muscles, niveau…).
struct Chip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.label)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .background(Theme.card2, in: Capsule())
    }
}
