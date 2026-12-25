// ExerciseSteps.swift — fiches écrites des exercices qui n'ont pas (encore) d'animation propre.
// La fiche « Comment faire ? » ne doit jamais être vide : sans animation ni consignes du plan,
// elle affiche ces étapes (retour du propriétaire : sans illustration, il n'y avait aucune description).
// Une fiche complète (#222) a aussi ses muscles et ses erreurs à éviter ; la version plus facile est
// dans la dernière étape (« Plus facile : … »).

import Foundation

/// Fiche écrite d'un exercice, trouvée d'après son nom.
struct ExerciseSheet {
    /// Débuts de mots cherchés dans le nom (sans accents ni majuscules).
    let keys: [String]
    let steps: [String]
    let mistakes: [String]
    let muscles: [Muscle]
    /// L'animation devinée d'après le nom montre un autre exercice (« Étirement des mollets au mur » trouvait
    /// « Mollets debout ») : aucune animation plutôt qu'une fausse.
    let hidesNameAnimation: Bool
    /// Étirement du retour au calme : la fiche montre les « Muscles étirés », pas des muscles travaillés.
    let stretch: Bool

    init(_ keys: [String], _ steps: [String], mistakes: [String] = [], muscles: [Muscle] = [],
         hidesNameAnimation: Bool = false, stretch: Bool = false) {
        self.keys = keys
        self.steps = steps
        self.mistakes = mistakes
        self.muscles = muscles
        self.hidesNameAnimation = hidesNameAnimation
        self.stretch = stretch
    }
}

/// Petit cache par nom d'exercice, sûr entre fils d'exécution (fiche et animation devinées d'après le nom).
final class NameCache<Value> {
    private var store: [String: Value] = [:]
    private let lock = NSLock()

    func value(for name: String, compute: () -> Value) -> Value {
        lock.lock()
        if let v = store[name] { lock.unlock(); return v }
        lock.unlock()
        let v = compute()
        lock.lock()
        store.updateValue(v, forKey: name)
        lock.unlock()
        return v
    }
}

enum ExerciseSteps {

    /// Consignes à afficher pour un exercice : celles du plan, sinon celles de son animation quand c'est la
    /// sienne, sinon celles de la fiche écrite d'après le nom (une variante comme « Squat lent avec pause » a
    /// ses propres consignes, même si elle reprend l'animation du squat), sinon celles de l'animation.
    /// Pour une variante sans matériel, jamais de consignes qui parlent de matériel : liste vide, et l'écran
    /// affiche un avertissement.
    static func steps(for exercise: Exercise, animation: ExerciseAnimation?) -> [String] {
        if let own = exercise.instructions, !own.isEmpty { return own }
        let anim = animation?.steps ?? []
        if let animation, !anim.isEmpty, ownsAnimation(exercise, animation) { return anim }
        guard let byName = steps(forName: exercise.name) else { return anim }
        if exercise.homeVariant == true, byName.contains(where: EquipmentText.mentions) { return anim }
        return byName
    }

    /// Erreurs à éviter : celles du plan, sinon celles de l'animation quand c'est la sienne, sinon celles de
    /// la fiche écrite, sinon celles de l'animation.
    static func mistakes(for exercise: Exercise, animation: ExerciseAnimation?) -> [String] {
        if let own = exercise.mistakes { return own }
        let anim = animation?.mistakes ?? []
        if let animation, !anim.isEmpty, ownsAnimation(exercise, animation) { return anim }
        guard let sheet = sheet(forName: exercise.name), !sheet.mistakes.isEmpty else { return anim }
        if exercise.homeVariant == true, sheet.steps.contains(where: EquipmentText.mentions) { return anim }
        return sheet.mistakes
    }

    /// Muscles travaillés : ceux de l'animation quand c'est la sienne, sinon ceux de la fiche écrite,
    /// sinon ceux de l'animation.
    static func muscles(for exercise: Exercise, animation: ExerciseAnimation?) -> [Muscle] {
        if let animation, ownsAnimation(exercise, animation) { return animation.muscles }
        if let sheet = sheet(forName: exercise.name), !sheet.muscles.isEmpty { return sheet.muscles }
        return animation?.muscles ?? []
    }

    /// Étirement (fiche écrite marquée comme telle, sans animation propre) : muscles étirés, en puces neutres.
    static func isStretch(_ exercise: Exercise, animation: ExerciseAnimation?) -> Bool {
        if let animation, ownsAnimation(exercise, animation) { return false }
        return sheet(forName: exercise.name)?.stretch ?? false
    }

    /// L'animation est celle de l'exercice lui-même (même nom, ou choisie par le plan), pas celle d'un
    /// exercice voisin devinée d'après le nom.
    static func ownsAnimation(_ exercise: Exercise, _ animation: ExerciseAnimation) -> Bool {
        exercise.animation == animation.id || folded(exercise.name) == folded(animation.name)
    }

    /// Consignes trouvées d'après le nom de l'exercice (sans accents ni majuscules), ou nil.
    static func steps(forName name: String) -> [String]? {
        sheet(forName: name)?.steps
    }

    /// Fiche écrite trouvée d'après le nom de l'exercice, ou nil. Calculée une fois par nom : les vues la
    /// redemandent à chaque affichage.
    static func sheet(forName name: String) -> ExerciseSheet? {
        sheetCache.value(for: name) {
            let n = folded(name)
            let range = NSRange(n.startIndex..., in: n)
            return zip(catalogue, patterns).first { _, regexes in
                regexes.contains { $0.firstMatch(in: n, range: range) != nil }
            }?.0
        }
    }

    /// Clés compilées une fois, en début de mot : « traction » ne doit pas trouver « rétractions ».
    private static let patterns: [[NSRegularExpression]] = catalogue.map { entry in
        entry.keys.compactMap { try? NSRegularExpression(pattern: "\\b" + NSRegularExpression.escapedPattern(for: $0)) }
    }

    private static let sheetCache = NameCache<ExerciseSheet?>()

    /// Sans accents ni majuscules, apostrophe typographique remplacée par l'apostrophe droite.
    static func folded(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
    }

    /// Atelier cardio du martial cross sans machine (#223, #224).
    static let outdoorRun = [
        "Aller-retour : cours la moitié du temps dans un sens, puis reviens.",
        "Tiens la vitesse indiquée ; la montre affiche ta vitesse.",
        "Choisis un tracé plat et sûr, près de ton sac.",
        talkSpeed
    ]
    /// Repère de l'atelier cardio (#223) : on doit encore pouvoir dire une phrase.
    static let talkSpeed = "Baisse de 0,5 km/h si tu ne peux plus dire une phrase."
    static let talkWatts = "Baisse de 10 W si tu ne peux plus dire une phrase."
    static let treadmill = [
        "Tiens la vitesse indiquée sur le tapis.",
        "Ralentis dans les 10 dernières secondes, et attends que le tapis soit lent pour descendre.",
        talkSpeed
    ]
    static let rower = [
        "Pieds sanglés, bras tendus, dos droit.",
        "Pousse d'abord avec les jambes, puis bascule le buste, puis tire la poignée au nombril.",
        "Reviens dans l'ordre inverse : bras, buste, jambes.",
        "Rythme régulier, environ 2 fois plus long au retour qu'à la poussée."
    ]
    static let rowerCardio = rower + ["Tiens la puissance indiquée.", talkWatts]
    static let jumpRope = [
        "Petits sauts sur l'avant du pied, genoux souples.",
        "Les poignets font tourner la corde, les coudes restent près du corps.",
        "Raté ? Reprends tout de suite, sans t'arrêter."
    ]

    /// Ordre important : la première entrée qui correspond l'emporte (le plus précis d'abord).
    static let catalogue: [ExerciseSheet] = [
        // Atelier cardio du martial cross sans machine (#223).
        .init(["course dehors"], outdoorRun + ["Plus facile : alterne marche rapide et course."],
              mistakes: ["Partir trop vite : le premier tour est une mise en route.",
                         "Grandes foulées, talon loin devant : raccourcis le pas.",
                         "Traverser une route en plein effort : choisis un trajet sans voiture."],
              muscles: [.quads, .calves, .hamstrings]),
        .init(["corde a sauter"], jumpRope),
        // Échauffement (#219, #222) : mouvements doux, amplitude qui grandit peu à peu.
        .init(["squat lent", "squat avec pause"], [
            "Pieds largeur d'épaules, pointes légèrement ouvertes.",
            "Inspire et descends en 3 s, fesses en arrière, bras devant.",
            "Tiens 2 s en bas, dos droit, talons au sol.",
            "Expire en remontant calmement. Plus facile : descends moins bas, ou vers une chaise."],
              mistakes: ["Talons qui décollent : garde tout le pied au sol.",
                         "Genoux vers l'intérieur : dans l'axe des pointes de pieds.",
                         "Te laisser tomber en bas : la descente reste lente."],
              muscles: [.quads, .glutes]),
        .init(["fente avec rotation", "fentes avec rotation"], [
            "Debout, fais un grand pas en avant et descends en fente : talon avant au sol, genou arrière qui effleure le sol sans le cogner.",
            "Bras tendus devant toi, tourne le buste du côté de la jambe avant.",
            "Reviens face, puis remonte en poussant dans le talon avant.",
            "Change de jambe à chaque fois. Plus facile : rotation du buste debout, sans fente."],
              mistakes: ["Genou avant qui rentre vers l'intérieur : dans l'axe du pied.",
                         "Bassin qui tourne avec le buste : seul le haut du corps tourne.",
                         "Aller vite : c'est un échauffement, garde le contrôle."],
              muscles: [.quads, .glutes, .core], hidesNameAnimation: true),
        .init(["rotations de bras", "rotation de bras", "rotations des bras", "moulinets"], [
            "Debout, pieds largeur de hanches, bras tendus sur les côtés.",
            "Fais de petits cercles vers l'avant, puis de plus en plus grands.",
            "À mi-temps, change de sens : cercles vers l'arrière.",
            "Ventre serré, épaules basses. Plus facile : un bras à la fois."],
              mistakes: ["Hausser les épaules : laisse-les loin des oreilles.",
                         "Partir trop grand et trop vite : commence petit.",
                         "Cambrer le dos : serre le ventre."],
              muscles: [.shoulders, .back]),
        .init(["rotations des epaules", "rotations d'epaules", "rotation des epaules"], [
            "Debout, bras relâchés le long du corps.",
            "Monte les épaules vers les oreilles, tire-les en arrière, puis descends-les.",
            "Grands cercles lents : 5 vers l'arrière, 5 vers l'avant, et alterne les sens jusqu'à la fin.",
            "Respire calmement, nuque longue. Plus facile : assis sur une chaise."],
              mistakes: ["Bouger la tête avec les épaules.",
                         "Petits cercles rapides : cherche l'amplitude, pas la vitesse."],
              muscles: [.shoulders, .back]),
        .init(["rotations de hanches", "rotations des hanches", "rotation de hanches", "cercles de hanches",
               "mobilite des hanches"], [
            "Debout, pieds largeur d'épaules, mains sur les hanches.",
            "Dessine de grands cercles avec le bassin, buste presque immobile.",
            "À mi-temps, change de sens.",
            "Genoux souples, mouvement lent. Plus facile : petits cercles, une main au mur."],
              mistakes: ["Bouger les épaules au lieu du bassin.",
                         "Genoux verrouillés : garde-les souples.",
                         "Forcer l'amplitude : reste là où c'est confortable."],
              muscles: [.glutes, .core]),
        .init(["rotations des chevilles", "rotations de chevilles", "rotation des chevilles"], [
            "Debout, une main au mur, pointe d'un pied posée au sol.",
            "Dessine des cercles lents avec la cheville, 10 dans un sens.",
            "Puis 10 dans l'autre sens.",
            "Change de pied. Plus facile : assis, pied levé."],
              mistakes: ["Aller vite : cherche l'amplitude, pas la vitesse.",
                         "Perdre l'équilibre : garde la main au mur."],
              muscles: [.calves]),
        .init(["chat-vache", "chat vache", "cat-cow", "cat cow"], [
            "À quatre pattes, mains sous les épaules, genoux sous les hanches. Poignets sensibles : sur les poings.",
            "Inspire : creuse doucement le dos, poitrine en avant, regard vers le sol un peu devant.",
            "Expire : arrondis le dos vers le plafond, menton vers la poitrine.",
            "Enchaîne lentement, au rythme de ta respiration. Plus facile : assis, mains sur les genoux."],
              mistakes: ["Creuser trop fort : reste dans une amplitude confortable.",
                         "Rejeter la tête en arrière : la nuque prolonge le dos.",
                         "Plier les bras : ils restent tendus.",
                         "Bloquer la respiration."],
              muscles: [.back, .core]),
        .init(["marche des mains", "inchworm"], [
            "Debout, penche-toi et pose les mains au sol devant les pieds, genoux pliés si besoin.",
            "Avance les mains l'une après l'autre jusqu'à la position de planche, en respirant calmement.",
            "Tiens 1 s, corps gainé, puis ramène les mains vers les pieds.",
            "Redresse-toi en déroulant le dos, en expirant. Plus facile : genoux bien pliés, petite avancée."],
              mistakes: ["Bassin qui s'affaisse en planche : serre le ventre et les fessiers.",
                         "Forcer jambes tendues : plie les genoux, c'est un échauffement.",
                         "Te relever d'un coup : déroule le dos lentement."],
              muscles: [.hamstrings, .shoulders, .core]),
        .init(["pompes inclinees", "pompe inclinee"], [
            "Mains sur le bord d'une table ou d'une chaise stable, un peu plus larges que les épaules.",
            "Recule les pieds : corps droit de la tête aux talons.",
            "Inspire et descends la poitrine vers le bord, coudes à 45° du corps.",
            "Expire et repousse jusqu'aux bras tendus. Plus facile : mains plus haut, contre un mur."],
              mistakes: ["Support qui glisse : cale la chaise contre un mur.",
                         "Bassin qui s'affaisse : serre le ventre et les fessiers.",
                         "Coudes écartés en T : rapproche-les à 45°."],
              muscles: [.chest, .triceps, .shoulders], hidesNameAnimation: true),
        .init(["talons-fesses", "talons fesses", "talon-fesse", "talon fesse"], [
            "Cours sur place, buste droit.",
            "Ramène les talons vers les fesses, un pied après l'autre.",
            "Reste sur l'avant du pied, bras actifs.",
            "Plus facile : en marchant, un talon après l'autre."],
              mistakes: ["Pencher le buste en avant.",
                         "Atterrir sur les talons : reste léger sur l'avant du pied."],
              muscles: [.hamstrings, .calves]),
        // Retour au calme (#219, #222) : étirements tenus sans à-coups, jamais jusqu'à la douleur.
        .init(["etirement des quadriceps", "etirement du quadriceps", "quadriceps debout"], [
            "Debout, une main au mur.",
            "Attrape ton pied et ramène le talon vers la fesse, sans à-coups.",
            "Genoux côte à côte, fessier serré, buste droit.",
            "Tiens environ 20 s par côté en respirant. Plus facile : une serviette autour de la cheville."],
              mistakes: ["Cambrer le dos : serre le fessier.",
                         "Genou qui part vers l'avant ou sur le côté.",
                         "Tirer jusqu'à la douleur : une tension douce suffit."],
              muscles: [.quads], stretch: true),
        .init(["etirement des ischios", "etirement des ischio", "etirement de l'ischio"], [
            "Debout, pose un talon devant toi, jambe presque tendue, genou non verrouillé, pointe vers le haut.",
            "Plie l'autre genou, mains sur la cuisse de la jambe pliée, jamais sur le genou tendu.",
            "Penche le buste en avant, dos plat, sans à-coups, jusqu'à sentir l'arrière de la cuisse.",
            "Tiens environ 20 s par côté. Plus facile : penche-toi moins, ou allongé sur le dos avec une serviette autour du pied."],
              mistakes: ["Arrondir le dos pour descendre plus bas.",
                         "Appuyer sur le genou tendu.",
                         "Rebondir : reste immobile."],
              muscles: [.hamstrings], stretch: true),
        .init(["etirement du fessier", "etirement des fessiers", "figure 4"], [
            "Allongé sur le dos, genoux pliés, pieds au sol.",
            "Pose la cheville droite sur le genou gauche, pied droit fléchi, pointe vers toi.",
            "Attrape l'arrière de la cuisse gauche et ramène-la doucement vers toi, sans à-coups.",
            "Tiens environ 20 s par côté. Plus facile : garde le pied gauche au sol."],
              mistakes: ["Décoller la tête : la nuque reste posée.",
                         "Tirer sur le genou ou la cheville : tire sur la cuisse.",
                         "Gêne au genou : arrête et rapproche moins."],
              muscles: [.glutes], stretch: true),
        .init(["etirement des flechisseurs", "flechisseurs de hanche"], [
            "En fente, genou arrière posé au sol, sur un coussin, genou avant au-dessus de la cheville.",
            "Buste droit, serre le fessier de la jambe arrière.",
            "Avance doucement le bassin, sans à-coups, jusqu'à sentir l'avant de la hanche.",
            "Tiens environ 20 s par côté. Plus facile : debout, en petite fente, une main au mur."],
              mistakes: ["Cambrer le dos : rentre le ventre.",
                         "Genou avant qui rentre vers l'intérieur ou dépasse loin devant la cheville.",
                         "Genou arrière sur un sol dur : mets un coussin."],
              muscles: [.quads], stretch: true),
        .init(["etirement des mollets", "etirement du mollet", "mollets au mur"], [
            "Face au mur, mains contre le mur.",
            "Recule une jambe, tendue, talon au sol, pied bien droit.",
            "Plie le genou avant et avance le bassin, sans à-coups, jusqu'à sentir le mollet.",
            "Tiens environ 20 s par côté. Plus facile : petit pas en arrière seulement."],
              mistakes: ["Talon arrière qui décolle.",
                         "Pied arrière tourné vers l'extérieur.",
                         "Rebondir : reste immobile."],
              muscles: [.calves], hidesNameAnimation: true, stretch: true),
        .init(["etirement des pectoraux", "etirement du pectoral", "pectoraux au mur"], [
            "De profil contre un mur, avant-bras posé sur le mur, coude à hauteur d'épaule.",
            "Avance le pied du même côté.",
            "Tourne doucement le buste vers l'extérieur, sans à-coups, jusqu'à sentir la poitrine.",
            "Tiens environ 20 s par côté. Plus facile : coude plus bas."],
              mistakes: ["Coude plus haut que l'épaule : ça tire sur l'épaule.",
                         "Fourmillements dans le bras ou la main : arrête.",
                         "Forcer la rotation : une tension douce suffit."],
              muscles: [.chest, .shoulders], stretch: true),
        .init(["etirement des epaules", "etirement de l'epaule"], [
            "Debout ou assis, amène un bras tendu devant la poitrine.",
            "Avec l'autre main, presse doucement au-dessus du coude, sans à-coups.",
            "Épaule basse, loin de l'oreille.",
            "Tiens environ 20 s par côté. Plus facile : bras moins haut, coude un peu plié."],
              mistakes: ["Appuyer sur le coude lui-même : presse au-dessus.",
                         "Tourner le buste avec le bras.",
                         "Hausser l'épaule."],
              muscles: [.shoulders, .back], stretch: true),
        .init(["etirement des triceps", "etirement du triceps"], [
            "Lève un bras et plie le coude : la main descend dans le dos.",
            "Avec l'autre main, pousse doucement le coude vers l'arrière, sans à-coups.",
            "Buste droit, ventre serré, sans cambrer.",
            "Tiens environ 20 s par côté. Plus facile : main sur l'épaule, coude moins haut."],
              mistakes: ["Cambrer le dos.",
                         "Pencher la tête en avant.",
                         "Tirer fort sur le coude."],
              muscles: [.triceps, .shoulders], stretch: true),
        .init(["etirement du dos", "dos en boule", "genoux poitrine", "genoux a la poitrine"], [
            "Allongé sur le dos, ramène les genoux vers la poitrine.",
            "Mains sous les genoux ou derrière les cuisses.",
            "Laisse le bas du dos s'arrondir et se relâcher au sol, sans à-coups.",
            "Respire lentement 20 à 30 s. Plus facile : une jambe à la fois, l'autre pied au sol."],
              mistakes: ["Décoller la tête : la nuque reste posée.",
                         "Tirer fort sur les genoux.",
                         "Bloquer la respiration."],
              muscles: [.back], stretch: true),
        .init(["posture de l'enfant", "child's pose"], [
            "À genoux, gros orteils qui se touchent, genoux écartés.",
            "Assieds-toi sur les talons et allonge les bras devant toi, front au sol, sans à-coups.",
            "Relâche les épaules et respire lentement dans le dos.",
            "Tiens 30 s. Plus facile : un coussin entre les fesses et les talons."],
              mistakes: ["Fesses qui décollent des talons : écarte plus les genoux.",
                         "Gêne aux genoux : coussin, ou étirement du dos en boule à la place.",
                         "Bloquer la respiration."],
              muscles: [.back, .shoulders], stretch: true),
        .init(["cobra"], [
            "Allongé sur le ventre, mains sous les épaules, fessiers relâchés, pubis au sol.",
            "Pousse doucement pour lever la poitrine, sans à-coups, coudes un peu pliés : inutile de tendre les bras.",
            "Épaules basses, regard vers le sol, un peu devant toi.",
            "Tiens 15 à 20 s, repose-toi, recommence. Plus facile : sur les avant-bras (sphinx)."],
              mistakes: ["Décoller le bassin.",
                         "Douleur (pas une simple tension) dans le bas du dos : passe au sphinx ou arrête.",
                         "Rentrer la tête dans les épaules."],
              muscles: [.core, .chest], stretch: true),
        // Variantes précises (#222, lot 2) : avant les exercices plus généraux.
        .init(["squat goblet", "goblet squat"], [
            "Tiens un haltère ou une kettlebell contre la poitrine, coudes vers le bas.",
            "Pieds largeur d'épaules, pointes légèrement ouvertes.",
            "Inspire et descends, buste droit, coudes entre les genoux.",
            "Expire et pousse dans tout le pied pour remonter. Plus facile : plus léger, ou descends moins bas."],
              mistakes: ["Charge qui s'éloigne du corps : garde-la collée à la poitrine.",
                         "Talons qui décollent : descends moins bas.",
                         "Genoux vers l'intérieur : dans l'axe des pointes de pieds."],
              muscles: [.quads, .glutes, .core], hidesNameAnimation: true),
        .init(["squat bulgare", "fente bulgare", "fentes bulgares"], [
            "Dos à une chaise calée contre un mur, pose le dessus d'un pied dessus. L'autre pied est loin devant.",
            "Descends à la verticale, talon avant au sol, buste légèrement penché. Garde une main près d'un appui.",
            "Arrête quand la cuisse avant est presque à l'horizontale.",
            "Pousse dans le talon avant pour remonter. Fais un côté, puis l'autre. Plus facile : pied arrière au sol, une main au mur."],
              mistakes: ["Pied avant trop près de la chaise : avance-le.",
                         "Genou avant qui rentre vers l'intérieur : dans l'axe du pied.",
                         "Pousser avec la jambe arrière : elle sert seulement à l'équilibre."],
              muscles: [.quads, .glutes, .hamstrings], hidesNameAnimation: true),
        .init(["fentes arriere", "fente arriere", "reverse lunge"], [
            "Debout, pieds largeur de hanches, ventre serré.",
            "Fais un grand pas en arrière et descends : le genou arrière effleure le sol.",
            "Garde le poids sur le pied avant, talon au sol, buste droit.",
            "Pousse dans le talon avant pour revenir debout, puis change de jambe. Plus facile : petit pas, ou une main au mur."],
              mistakes: ["Pas trop court : le genou avant part loin devant la pointe du pied.",
                         "Pieds sur une même ligne : garde la largeur des hanches pour l'équilibre.",
                         "Cogner le genou arrière au sol."],
              muscles: [.glutes, .quads, .hamstrings], hidesNameAnimation: true),
        .init(["pompes diamant", "pompe diamant"], [
            "En position de pompe, mains rapprochées sous la poitrine, pouces et index qui se touchent presque.",
            "Corps droit de la tête aux talons, ventre et fessiers serrés.",
            "Inspire et descends la poitrine vers les mains, coudes près du corps.",
            "Expire et repousse le sol. Plus facile : genoux au sol, ou mains un peu plus écartées."],
              mistakes: ["Coudes qui s'ouvrent : garde-les près du corps.",
                         "Gêne aux poignets : écarte un peu les mains.",
                         "Bassin qui s'affaisse : serre le ventre."],
              muscles: [.triceps, .chest, .shoulders, .core]),
        .init(["mountain climbers croises", "mountain climber croise"], [
            "En position de pompe, mains sous les épaules, corps gainé.",
            "Ramène le genou droit vers le coude gauche, sans bouger les épaules.",
            "Repose le pied et ramène le genou gauche vers le coude droit.",
            "Alterne en respirant régulièrement. Plus facile : en marchant, un genou après l'autre, ou mains sur une chaise calée au mur."],
              mistakes: ["Fesses qui montent : garde le corps aligné.",
                         "Aller si vite que le bassin balance : ralentis.",
                         "Épaules derrière les mains : reste au-dessus."],
              muscles: [.core, .shoulders, .quads]),
        .init(["mollets sur une jambe"], [
            "Debout sur un pied, une main au mur pour l'équilibre.",
            "Monte le plus haut possible sur l'avant du pied, genou presque tendu.",
            "Tiens 1 s en haut.",
            "Redescends lentement, en 2 à 3 s. Fais un côté, puis l'autre. Plus facile : monte sur deux pieds, redescends sur un seul."],
              mistakes: ["Descendre d'un coup : c'est la descente lente qui fait travailler.",
                         "Cheville qui part vers l'extérieur : appuie sur le gros orteil.",
                         "Douleur au tendon d'Achille : arrête. La prochaine fois, sur deux jambes, et seulement si tu n'as plus mal."],
              muscles: [.calves]),
        .init(["rowing inverse pieds sureleves"], [
            "Vérifie que la table est solide : tire d'abord doucement dessus. Allonge-toi dessous, mains sur le bord.",
            "Pose les talons sur une chaise calée contre un mur, corps droit et gainé.",
            "Tire la poitrine vers le bord de la table en serrant les omoplates.",
            "Redescends lentement jusqu'à tendre les bras. Plus facile : pieds au sol, genoux pliés."],
              mistakes: ["Table légère, bancale ou en verre : elle peut basculer ou casser, change de support.",
                         "Bassin qui tombe : serre les fessiers.",
                         "Hausser les épaules : garde-les loin des oreilles."],
              muscles: [.back, .biceps, .core]),
        .init(["releves de genoux suspendu", "releve de genoux suspendu", "hanging knee raise"], [
            "Suspends-toi à une barre solide, mains à largeur d'épaules, bras tendus, épaules basses.",
            "Serre les abdos et arrête tout balancement avant de commencer.",
            "Expire et monte les genoux jusqu'à hauteur de hanches, en enroulant un peu le bassin.",
            "Redescends lentement, en 2 s, sans te balancer. Plus facile : un genou à la fois, ou relevés de genoux allongé sur le dos."],
              mistakes: ["Prendre de l'élan : repars d'un corps immobile à chaque répétition.",
                         "Épaules remontées vers les oreilles : garde-les basses et actives.",
                         "Descendre de la barre en sautant : pose les pieds, au besoin sur une chaise stable."],
              muscles: [.core], hidesNameAnimation: true),
        .init(["dips sur chaise", "dips sur une chaise"], [
            "Assis au bord d'une chaise calée contre un mur, mains de chaque côté des hanches.",
            "Avance les fesses devant la chaise, genoux pliés, pieds au sol.",
            "Descends en pliant les coudes vers l'arrière, sans dépasser 90°, dos près de la chaise.",
            "Repousse jusqu'aux bras tendus. Plus facile : descends moins bas, pieds plus près."],
              mistakes: ["Descendre trop bas : ça tire sur l'avant de l'épaule. Douleur : arrête.",
                         "Épaules vers les oreilles : garde-les basses.",
                         "Chaise qui glisse : cale-la contre un mur."],
              muscles: [.triceps, .chest, .shoulders]),
        .init(["superman"], [
            "Allongé sur le ventre, bras tendus devant toi, regard vers le sol.",
            "Serre les fessiers, puis décolle un peu les bras, la poitrine et les jambes.",
            "Tiens 2 s, la nuque longue, en respirant.",
            "Redescends lentement. Plus facile : un bras et la jambe opposée à la fois."],
              mistakes: ["Monter le plus haut possible : quelques centimètres suffisent.",
                         "Lever la tête : regarde le sol.",
                         "Douleur dans le bas du dos : arrête l'exercice."],
              muscles: [.back, .glutes]),
        .init(["tapis de course"], [
            "Accroche la clé de sécurité, commence en marchant, puis monte la vitesse peu à peu.",
            "Cours au milieu du tapis, buste droit, regard devant toi.",
            "Petits pas rapides, pieds sous le bassin, sans tenir les poignées.",
            "Ralentis progressivement avant de descendre. Plus facile : marche rapide avec une petite pente."],
              mistakes: ["Regarder tes pieds : regarde devant toi.",
                         "Te tenir aux poignées : ralentis plutôt.",
                         "Descendre du tapis en marche : attends l'arrêt complet."],
              muscles: [.quads, .calves, .hamstrings]),
        .init(["shadow boxing en deplacement"], [
            "En garde, poings au menton, sur l'avant des pieds.",
            "Déplace-toi par petits pas : avant, arrière, côtés, sans croiser les pieds.",
            "Enchaîne 2 à 4 coups dans le vide, puis bouge aussitôt.",
            "Varie le rythme et reviens toujours en garde. Plus facile : coups sur place, déplacements en marchant."],
              mistakes: ["Croiser les pieds : le pied du côté où tu vas part en premier.",
                         "Tendre le coude à fond dans le vide : arrête le coup juste avant.",
                         "Baisser la garde en te déplaçant."],
              muscles: [.shoulders, .core, .calves]),
        .init(["crunch bicyclette", "bicycle crunch"], [
            "Allongé sur le dos, bas du dos au sol, mains aux tempes, jambes levées et genoux pliés.",
            "Tends une jambe et amène l'épaule opposée vers le genou plié.",
            "Change de côté lentement, en soufflant à chaque rotation.",
            "Garde les coudes ouverts. Plus facile : pieds au sol, tourne seulement le buste."],
              mistakes: ["Tirer sur la nuque : les mains touchent à peine les tempes.",
                         "Bas du dos qui se creuse : tends la jambe plus haut.",
                         "Pédaler vite : cherche la rotation, pas la vitesse."],
              muscles: [.core]),
        // Nouveaux exercices (#222) : fiches prêtes avant que le coach ne les propose.
        .init(["corde a sauter", "saut a la corde", "sauts a la corde"], [
            "Pieds joints, coudes près du corps, poignées à hauteur des hanches.",
            "Tourne la corde avec les poignets, pas avec les bras.",
            "Saute juste assez haut pour la laisser passer, sur l'avant des pieds.",
            "Atterris souple, genoux un peu fléchis. Plus facile : sans corde, petits sauts sur place, ou un pied après l'autre."],
              mistakes: ["Sauter trop haut : 2 à 3 cm suffisent.",
                         "Écarter les bras : garde les coudes près du corps.",
                         "En faire trop au début : commence par 30 s de sauts, 30 s de repos. Les mollets mettent plusieurs semaines à s'habituer.",
                         "Douleur au mollet ou au tendon d'Achille : arrête."],
              muscles: [.calves, .shoulders, .core]),
        .init(["wall ball", "wall-ball", "wallball"], [
            "Face à un mur solide, à un bras de distance, médecine-ball souple contre la poitrine.",
            "Descends en squat, dos droit, talons au sol.",
            "Remonte d'un coup et lance le ballon vers le haut du mur.",
            "Suis le ballon des yeux, rattrape-le devant toi et enchaîne sur le squat suivant. Plus facile : ballon plus léger, ou lance moins haut."],
              mistakes: ["Ballon dur qui rebondit : il peut revenir dans le visage, prends un ballon souple.",
                         "Rattraper bras tendus : garde les coudes pliés, amortis avec les jambes.",
                         "Lancer avec les bras seuls : la force vient des jambes.",
                         "Dos rond en bas : descends moins bas."],
              muscles: [.quads, .glutes, .shoulders, .core]),
        .init(["sprawl"], [
            "Debout, pieds largeur d'épaules, genoux souples.",
            "Pose les mains au sol et envoie les pieds en arrière, un peu écartés : corps droit, ventre serré, comme en planche.",
            "Ramène les pieds près des mains, un peu écartés.",
            "Relève-toi en garde et enchaîne. Plus facile : recule et ramène les pieds un par un."],
              mistakes: ["Bas du dos qui se creuse : serre le ventre et les fessiers.",
                         "Tomber lourdement sur les mains : pose-les d'abord, puis envoie les jambes.",
                         "Se relever dos rond : plie les genoux."],
              muscles: [.core, .quads, .shoulders, .chest]),
        .init(["fentes sautees", "fente sautee"], [
            "Descends en fente, dos droit, genou arrière près du sol.",
            "Pousse fort et saute en changeant de jambe en l'air.",
            "Atterris souple, directement en fente, genou avant dans l'axe du pied, sans cogner le genou arrière.",
            "Alterne en gardant l'équilibre. Plus facile : fentes sans saut."],
              mistakes: ["Réception raide : amortis avec les genoux et les hanches.",
                         "Genou avant qui rentre vers l'intérieur.",
                         "Continuer quand la réception n'est plus stable : passe aux fentes sans saut."],
              muscles: [.quads, .glutes, .calves], hidesNameAnimation: true),
        .init(["montee sur chaise", "montees sur chaise", "montee sur banc", "montees sur banc", "step-up", "step up"], [
            "Devant une chaise solide calée contre un mur, pose un pied entier au milieu de l'assise.",
            "Pousse dans ce talon et monte, buste droit.",
            "Tends la jambe en haut, sans verrouiller le genou.",
            "Redescends lentement, le même pied reste sur la chaise. Fais un côté, puis l'autre. Plus facile : une marche plus basse, une main au mur."],
              mistakes: ["Pousser avec le pied resté au sol : c'est la jambe du haut qui travaille.",
                         "Genou qui rentre vers l'intérieur.",
                         "Support trop haut : si le genou monte plus haut que la hanche, prends une marche plus basse.",
                         "Chaise pliante, à roulettes ou qui glisse : change de support."],
              muscles: [.quads, .glutes]),
        .init(["chaise au mur", "chaise contre le mur", "wall sit"], [
            "Dos contre un mur, avance les pieds d'environ deux longueurs de pied.",
            "Glisse le long du mur jusqu'à avoir les cuisses presque à l'horizontale. Ajuste tes pieds si les genoux dépassent les chevilles.",
            "Genoux au-dessus des chevilles, dos collé au mur.",
            "Tiens en respirant calmement. Plus facile : reste plus haut."],
              mistakes: ["Mains qui appuient sur les cuisses : laisse-les le long du corps.",
                         "Bloquer la respiration.",
                         "Douleur au genou : arrête. La prochaine fois, reste plus haut, et seulement si tu n'as plus mal."],
              muscles: [.quads, .glutes]),
        .init(["bird dog", "bird-dog"], [
            "À quatre pattes, mains sous les épaules, genoux sous les hanches. Poignets sensibles : sur les poings.",
            "Tends un bras devant toi et la jambe opposée derrière, à hauteur du dos.",
            "Tiens 2 s, dos plat, ventre serré.",
            "Reviens lentement et change de côté. Plus facile : seulement la jambe, ou seulement le bras."],
              mistakes: ["Lever la jambe trop haut : le bas du dos se creuse.",
                         "Bassin qui bascule : garde les hanches à la même hauteur.",
                         "Lever la tête : regarde le sol."],
              muscles: [.core, .glutes, .back]),
        .init(["skater jump", "skaters"], [
            "Debout sur une jambe, genou un peu fléchi, buste légèrement penché.",
            "Saute sur le côté et atterris sur l'autre jambe.",
            "Amortis et stabilise 1 s, l'autre pied derrière toi.",
            "Repars dans l'autre sens. Plus facile : un grand pas de côté, sans saut."],
              mistakes: ["Genou qui rentre vers l'intérieur à la réception.",
                         "Sauter trop loin, ou sur un sol glissant : la stabilité d'abord.",
                         "Réception raide : plie le genou et la hanche."],
              muscles: [.glutes, .quads, .calves]),
        // Variantes sans matériel (aussi utilisées par « Sans matériel » dans Adapter) : avant les versions avec charge.
        .init(["souleve de terre roumain sur une jambe", "roumain sur une jambe", "roumain une jambe", "roumain a une jambe", "rdl sur une jambe", "rdl une jambe", "single leg rdl", "single leg deadlift"], [
            "Debout sur une jambe, genou légèrement fléchi.",
            "Bascule le buste vers l'avant, dos plat, l'autre jambe tendue vers l'arrière, jusqu'à sentir l'arrière de la cuisse.",
            "Remonte en serrant le fessier.",
            "Fais toutes les répétitions d'un côté, puis change. Plus facile : une main au mur, ou la pointe du pied arrière au sol."],
              mistakes: ["Dos rond : descends moins bas.",
                         "Bassin qui s'ouvre sur le côté : les deux hanches regardent le sol.",
                         "Genou d'appui verrouillé : garde-le souple."],
              muscles: [.hamstrings, .glutes, .core]),
        .init(["rowing sac a dos"], [
            "Remplis un sac à dos (livres, bouteilles d'eau).",
            "Genoux fléchis, buste penché à 45°, dos plat, sac tenu à deux mains.",
            "Tire le sac vers le nombril en serrant les omoplates.",
            "Redescends lentement. Plus facile : sac moins rempli, buste plus droit."],
              mistakes: ["Dos rond : garde-le plat, ventre serré.",
                         "Te redresser pour tirer : le buste ne bouge pas.",
                         "Hausser les épaules : garde-les basses."],
              muscles: [.back, .biceps, .core]),
        .init(["rowing inverse sous une table"], [
            "Vérifie que la table est solide : tire d'abord doucement dessus. Allonge-toi dessous, mains sur le bord, bras tendus.",
            "Corps gainé et droit, talons au sol.",
            "Tire la poitrine vers le bord de la table en serrant les omoplates.",
            "Redescends lentement. Plus facile : genoux pliés, pieds plus près."],
              mistakes: ["Table légère, bancale ou en verre : elle peut basculer ou casser, change de support.",
                         "Bassin qui tombe : serre les fessiers.",
                         "Tirer avec les épaules hautes : garde-les loin des oreilles."],
              muscles: [.back, .biceps, .core]),
        .init(["mollets sur une marche, une jambe"], [
            "Avant du pied sur une marche, talon dans le vide, une main au mur ou à la rampe.",
            "Monte le plus haut possible sur la pointe.",
            "Descends lentement sous le niveau de la marche.",
            "Fais un côté, puis l'autre. Plus facile : sur deux jambes, ou au sol."],
              mistakes: ["Descendre d'un coup : c'est la descente lente qui fait travailler.",
                         "Rebondir en bas : marque un petit arrêt.",
                         "Douleur au tendon d'Achille : arrête. La prochaine fois, au sol et sur deux jambes, seulement si tu n'as plus mal."],
              muscles: [.calves]),
        .init(["pont fessier une jambe", "pont fessier sur une jambe"], [
            "Allongé sur le dos, un pied au sol près des fesses, l'autre jambe tendue.",
            "Pousse dans le talon et monte le bassin, hanches à la même hauteur.",
            "Serre le fessier 1 s en haut, redescends lentement.",
            "Fais un côté, puis l'autre. Plus facile : les deux pieds au sol."],
              mistakes: ["Bassin qui penche d'un côté : garde les hanches à niveau.",
                         "Cambrer en haut : serre le fessier, ventre rentré.",
                         "Crampe derrière la cuisse : rapproche le pied des fesses."],
              muscles: [.glutes, .hamstrings, .core]),
        .init(["jab-cross-crochet"], [
            "En garde, poings au menton, pieds décalés. Au sac : mets des gants.",
            "Jab : lance vite le bras avant, sans verrouiller le coude, puis cross du bras arrière, en tournant la hanche et le pied arrière.",
            "Crochet du bras avant, coude à hauteur du poing, en pivotant sur le pied avant.",
            "Retour en garde après les trois coups. Plus facile : lentement, un coup à la fois."],
              mistakes: ["Poignet plié à l'impact : garde-le droit, dans l'axe de l'avant-bras.",
                         "Baisser l'autre main : elle reste au menton.",
                         "Frapper avec le bras seul : le coup part de la hanche."],
              muscles: [.shoulders, .core, .chest]),
        .init(["jab-cross", "direct"], [
            "En garde, poings au menton, pieds décalés. Au sac : mets des gants.",
            "Jab : lance vite le bras avant, sans verrouiller le coude, puis retour en garde.",
            "Cross : bras arrière, en tournant la hanche et le pied arrière.",
            "Enchaîne les deux, souffle à chaque coup. Plus facile : lentement, à moitié de ta force."],
              mistakes: ["Poignet plié à l'impact : garde-le droit, dans l'axe de l'avant-bras.",
                         "Bras qui revient bas : ramène le poing au menton.",
                         "Verrouiller le coude : garde-le très légèrement plié."],
              muscles: [.shoulders, .chest, .core]),
        .init(["crochet"], [
            "En garde, poings au menton. Au sac : mets des gants.",
            "Bras plié à 90°, coude à hauteur du poing.",
            "Pivote sur le pied du même côté : le coup part de la hanche.",
            "Alterne gauche et droite, retour en garde à chaque fois. Plus facile : lentement, à moitié de ta force."],
              mistakes: ["Coude plus bas que le poing : l'épaule et le poignet prennent le choc.",
                         "Poignet plié à l'impact : garde-le droit.",
                         "Pied qui ne pivote pas : le genou se tord."],
              muscles: [.shoulders, .core, .chest]),
        .init(["uppercut"], [
            "En garde, fléchis un peu les genoux. Au sac : mets des gants.",
            "Pousse sur les jambes et monte le poing de bas en haut, paume vers toi. Au sac, avance un peu le poing vers le sac.",
            "Le coude reste plié, près du corps.",
            "Alterne gauche et droite, retour en garde. Plus facile : lentement, à moitié de ta force."],
              mistakes: ["Descendre la main trop bas avant de frapper : le coup part de la garde.",
                         "Cambrer le dos : la force vient des jambes.",
                         "Poignet plié à l'impact : garde-le droit."],
              muscles: [.shoulders, .biceps, .core]),
        .init(["coups de pied", "low kick", "pied bas"], [
            "En garde, poids sur la jambe avant.",
            "Pivote sur le pied d'appui et fouette avec le tibia de la jambe arrière, à hauteur de cuisse.",
            "Le bras du même côté descend pour équilibrer.",
            "Reviens en garde, puis change de jambe. Plus facile : plus bas et plus lentement."],
              mistakes: ["Pied d'appui qui ne pivote pas : le genou se tord.",
                         "Frapper avec le pied ou la cheville : c'est le tibia qui touche.",
                         "Frapper fort dès le début : monte en puissance peu à peu."],
              muscles: [.glutes, .quads, .core]),
        .init(["montees de genoux", "montee de genoux"], [
            "Cours sur place en montant les genoux à hauteur de hanches.",
            "Reste sur l'avant du pied, buste droit.",
            "Les bras accompagnent, comme pour un sprint.",
            "Plus facile : en marchant, genoux hauts."],
              mistakes: ["Buste qui part en arrière : reste droit, ventre serré.",
                         "Atterrir lourdement : reste léger sur l'avant du pied."],
              muscles: [.quads, .calves, .core]),
        .init(["coups de genou", "genoux au sac", "genoux en shadow"], [
            "Mains devant toi (en haut du sac), comme si tu tenais la nuque d'un adversaire.",
            "Tire vers le bas et monte le genou fort vers l'avant.",
            "Buste droit, ventre serré, pied d'appui bien au sol.",
            "Alterne les jambes. Plus facile : moins haut, en gardant l'équilibre."],
              mistakes: ["Partir en arrière : garde le buste au-dessus du bassin.",
                         "Frapper avec la cuisse : c'est le genou qui touche.",
                         "Reposer le pied lourdement : contrôle la descente."],
              muscles: [.core, .quads, .glutes]),
        .init(["enchainement libre", "shadow"], [
            "En garde, sur l'avant des pieds, toujours en mouvement.",
            "Enchaîne 2 à 4 coups de poing (jab, cross, crochets, uppercuts), puis bouge.",
            "Varie les rythmes : rafales rapides, puis enchaînements plus lourds.",
            "Retour en garde après chaque série. Plus facile : deux coups seulement, puis respire en te déplaçant."],
              mistakes: ["Bloquer la respiration : souffle à chaque coup.",
                         "Tout donner la première minute : garde un rythme que tu tiens.",
                         "Baisser la garde quand la fatigue arrive."],
              muscles: [.shoulders, .core, .calves]),
        .init(["burpees avec pompe", "burpee avec pompe"], [
            "Debout, descends en squat et pose les mains au sol.",
            "Saute les pieds en arrière : position de pompe.",
            "Fais une pompe complète, corps gainé.",
            "Ramène les pieds près des mains et saute bras en l'air. Plus facile : genoux au sol pour la pompe."],
              mistakes: ["Bassin qui s'affaisse pendant la pompe : serre le ventre.",
                         "Réception jambes tendues : amortis toujours.",
                         "Pompe à moitié pour aller vite : la qualité d'abord."],
              muscles: [.chest, .quads, .core, .triceps, .shoulders], hidesNameAnimation: true),
        // L'animation devinée (jumping jacks) ne montre qu'un des deux exercices de l'atelier.
        .init(["cardio maison"], [
            "Alterne 20 s de burpees et 40 s de jumping jacks.",
            "À ton rythme : environ un burpee toutes les 5 à 6 s.",
            "Atterris souple sur l'avant du pied, genoux fléchis.",
            "Plus facile : burpee sans saut ni pompe, en reculant les pieds un par un ; jumping jacks en pas chassés."],
              mistakes: ["Partir trop vite : tu dois tenir tout l'atelier.",
                         "Réception jambes tendues : amortis toujours.",
                         "Dos qui se creuse en position de pompe : serre le ventre."],
              muscles: [.quads, .calves, .shoulders, .core], hidesNameAnimation: true),
        .init(["burpee"], [
            "Debout, descends en squat et pose les mains au sol.",
            "Saute les pieds en arrière : position de pompe.",
            "Ramène les pieds près des mains.",
            "Saute bras en l'air, puis enchaîne. Plus facile : recule et ramène les pieds un par un, sans saut."],
              mistakes: ["Dos qui se creuse en position de pompe : serre le ventre.",
                         "Réception jambes tendues : amortis toujours.",
                         "Aller si vite que la forme se perd : ralentis."],
              muscles: [.quads, .chest, .core]),
        .init(["kettlebell swing", "swing"], [
            "Pieds un peu plus larges que les hanches, kettlebell tenue à deux mains.",
            "Recule les fesses et penche le buste, dos plat, kettlebell entre les jambes.",
            "Pousse les hanches vers l'avant d'un coup sec : la kettlebell monte à hauteur de poitrine.",
            "Les bras guident, les fessiers poussent. Plus facile : plus léger, ou le même mouvement de hanches sans charge."],
              mistakes: ["Dos rond : garde-le plat, arrête la série s'il s'arrondit.",
                         "Faire un squat : ce sont les hanches qui reculent, les genoux plient peu.",
                         "Tirer avec les bras ou cambrer en haut : serre les fessiers et le ventre."],
              muscles: [.glutes, .hamstrings, .core, .back]),
        .init(["crunch"], [
            "Allongé sur le dos, genoux fléchis, pieds au sol, mains aux tempes.",
            "Enroule le haut du dos en soufflant, regard vers le plafond.",
            "Le bas du dos reste au sol.",
            "Redescends lentement. Plus facile : bras tendus vers les genoux, monte moins haut."],
              mistakes: ["Tirer sur la nuque : les mains touchent à peine les tempes.",
                         "Te redresser jusqu'à t'asseoir : seules les épaules décollent.",
                         "Prendre de l'élan."],
              muscles: [.core]),
        .init(["releves de jambes", "leg raise"], [
            "Allongé sur le dos, mains sous les fesses, jambes tendues.",
            "Bas du dos collé au sol, ventre serré.",
            "Monte les jambes jusqu'à la verticale en soufflant.",
            "Redescends lentement, seulement tant que le bas du dos reste collé au sol. Plus facile : genoux pliés, ou une jambe à la fois."],
              mistakes: ["Bas du dos qui se creuse : descends moins bas.",
                         "Laisser tomber les jambes : freine la descente.",
                         "Prendre de l'élan."],
              muscles: [.core, .quads]),
        .init(["russian twist"], [
            "Assis, genoux fléchis, pieds au sol, buste incliné en arrière, dos droit.",
            "Mains jointes devant la poitrine, ventre serré.",
            "Tourne les épaules d'un côté puis de l'autre, le regard suit les mains.",
            "Souffle à chaque rotation. Plus dur : pieds décollés. Plus facile : penche-toi moins, tourne moins loin."],
              mistakes: ["Dos rond : redresse la poitrine, penche-toi moins.",
                         "Bouger seulement les bras : ce sont les épaules qui tournent.",
                         "Aller vite et par à-coups."],
              muscles: [.core]),
        .init(["hollow"], [
            "Allongé sur le dos, bras tendus derrière la tête.",
            "Bas du dos collé au sol, ventre serré.",
            "Décolle les épaules et les jambes tendues, dos légèrement arrondi, comme une barque.",
            "Tiens la position en respirant. Plus facile : genoux pliés, bras le long du corps."],
              mistakes: ["Bas du dos qui décolle : monte les jambes ou plie les genoux.",
                         "Bloquer la respiration.",
                         "Menton collé à la poitrine : garde un petit espace."],
              muscles: [.core]),
        .init(["nordic"], [
            "À genoux sur un coussin, pieds calés sous un meuble très lourd, qui ne peut ni glisser ni basculer, ou tenus par quelqu'un.",
            "Corps droit des genoux à la tête, fessiers serrés.",
            "Descends vers l'avant le plus lentement possible.",
            "Rattrape-toi avec les mains, puis remonte en t'aidant des bras. Plus facile : descends seulement de quelques centimètres."],
              mistakes: ["Plier les hanches : garde le corps droit.",
                         "Tomber d'un coup : pose les mains dès que tu ne freines plus.",
                         "En faire trop au début : les courbatures sont fortes. Arrête la série dès que tu ne freines plus."],
              muscles: [.hamstrings, .glutes]),
        .init(["traction", "pull-up", "pull up"], [
            "Vérifie que la barre est bien fixée. Suspends-toi, mains un peu plus larges que les épaules.",
            "Baisse les épaules, serre les omoplates et tire jusqu'à passer le menton au-dessus de la barre.",
            "Redescends lentement, bras presque tendus, sans élan.",
            "Plus facile : pieds sur une chaise stable pour t'aider, ou seulement la descente, lente."],
              mistakes: ["Balancer le corps pour monter : serre le ventre et les fessiers.",
                         "Épaules vers les oreilles en bas : garde-les actives.",
                         "Tendre le cou pour passer la barre."],
              muscles: [.back, .biceps, .core]),
        .init(["pompes piquees", "pike"], [
            "Position de pompe, puis monte les fesses : corps en V inversé. Plie les genoux si l'arrière des cuisses tire.",
            "Plie les bras : la tête descend vers un point un peu devant les mains.",
            "Repousse le sol pour remonter.",
            "Plus dur : pieds sur une chaise. Plus facile : descends moins bas, ou pieds plus loin, V moins fermé."],
              mistakes: ["Coudes qui s'écartent : garde-les vers l'arrière.",
                         "Dos rond : fesses hautes, dos plat.",
                         "Nuque cassée, menton projeté : la tête reste dans l'axe des bras.",
                         "Tête qui tape le sol : descends lentement."],
              muscles: [.shoulders, .triceps], hidesNameAnimation: true),
        .init(["developpe au-dessus", "developpe militaire", "overhead press"], [
            "Debout, haltères ou kettlebell à hauteur des épaules, ventre et fessiers serrés.",
            "Expire et pousse les bras au-dessus de la tête, sans cambrer le dos.",
            "En haut, bras presque tendus, près des oreilles, ventre serré.",
            "Redescends lentement aux épaules. Plus facile : plus léger, ou un bras à la fois."],
              mistakes: ["Cambrer le bas du dos : allège la charge.",
                         "Pousser vers l'avant : la charge monte droit.",
                         "Donner de l'élan avec les jambes."],
              muscles: [.shoulders, .triceps, .core]),
        .init(["course sur place"], [
            "Alterne sprint sur place, montées de genoux et petits pas rapides.",
            "Reste sur l'avant du pied, bras actifs.",
            "Garde un rythme que tu tiens jusqu'au bout de l'atelier.",
            "Plus facile : marche rapide sur place, genoux hauts."],
              mistakes: ["Partir trop vite : garde de la réserve.",
                         "Atterrir lourdement : reste léger.",
                         "Buste qui part en arrière : reste droit."],
              muscles: [.calves, .quads, .core]),
        .init(["rameur"], [
            "Pieds sanglés, genoux pliés, bras tendus, dos droit.",
            "Pousse d'abord avec les jambes, puis ouvre le buste, puis tire la poignée sous la poitrine.",
            "Reviens dans l'ordre inverse : bras, buste, jambes, deux fois plus lentement.",
            "Garde un rythme régulier. Plus facile : résistance basse, 18 à 20 coups par minute."],
              mistakes: ["Dos rond : grandis-toi, penche-toi à partir des hanches.",
                         "Tirer avec les bras avant d'avoir poussé avec les jambes.",
                         "Revenir trop vite : le retour sert à récupérer."],
              muscles: [.quads, .back, .glutes, .hamstrings, .core]),
        .init(["dead bug"], [
            "Allongé sur le dos, bras tendus vers le plafond, genoux à 90°.",
            "Bas du dos collé au sol.",
            "Tends le bras droit et la jambe gauche vers le sol, sans toucher, en soufflant.",
            "Reviens et alterne. Plus facile : pose seulement le talon au sol, genou plié."],
              mistakes: ["Bas du dos qui se creuse : tends la jambe moins bas.",
                         "Aller vite : chaque geste est lent.",
                         "Bloquer la respiration."],
              muscles: [.core]),
        .init(["jumping jack"], [
            "Debout, pieds joints, bras le long du corps.",
            "Saute en écartant les pieds et en montant les bras au-dessus de la tête.",
            "Saute à nouveau pour revenir pieds joints.",
            "Reste sur l'avant du pied, rythme régulier."])
    ]
}

/// Repère le matériel cité dans un texte (nom, note, consigne) : haltères, barre, machine, rameur…
enum EquipmentText {
    /// Mots entiers (pluriel accepté) ; « * » final = début de mot (« velo d'appart* »).
    /// Pas de morceaux de mots : « presser », « bancal » ne parlent pas de matériel.
    static let words = ["haltere", "barre", "kettlebell", "kb", "machine", "poulie", "leste", "lest",
                        "avec poids", "avec charge", "disque", "elastique", "banc", "smith", "presse a cuisses", "presse a jambes", "leg press",
                        "rameur", "tapis de course", "elliptique", "ski erg", "skierg", "assault", "airbike", "air bike",
                        "stepper", "velo d'appart*", "velo stationnaire", "spinning", "poignee"]

    private static let patterns: [String] = words.map { w in
        w.hasSuffix("*")
            ? "\\b" + NSRegularExpression.escapedPattern(for: String(w.dropLast()))
            : "\\b" + NSRegularExpression.escapedPattern(for: w) + "(s|x)?\\b"
    }

    static func normalized(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).lowercased()
    }

    static func mentions(_ text: String) -> Bool {
        let t = normalized(text)
            .replacingOccurrences(of: "poids du corps", with: "")
            .replacingOccurrences(of: "sans charge", with: "")
            .replacingOccurrences(of: "sans materiel", with: "")
        if t.range(of: "\\d+\\s?kg", options: .regularExpression) != nil { return true }
        return patterns.contains { t.range(of: $0, options: .regularExpression) != nil }
    }
}
