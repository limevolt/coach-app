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

    /// Ordre important : la première entrée qui correspond l'emporte (le plus précis d'abord).
    static let catalogue: [ExerciseSheet] = [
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
        // Variantes sans matériel (aussi utilisées par « Sans matériel » dans Adapter) : avant les versions avec charge.
        .init(["souleve de terre roumain sur une jambe", "roumain sur une jambe", "roumain une jambe", "roumain a une jambe",
          "rdl sur une jambe", "rdl une jambe", "single leg rdl", "single leg deadlift"], [
            "Debout sur une jambe, genou légèrement fléchi.",
            "Bascule le buste vers l'avant, dos plat, l'autre jambe tendue vers l'arrière.",
            "Remonte en serrant le fessier.",
            "Fais toutes les répétitions d'un côté, puis change."]),
        .init(["rowing sac a dos"], [
            "Remplis un sac à dos (livres, bouteilles d'eau).",
            "Buste penché à 45°, dos plat, sac tenu à deux mains.",
            "Tire le sac vers le nombril en serrant les omoplates.",
            "Redescends lentement."]),
        .init(["rowing inverse sous une table"], [
            "Allongé sous une table solide, mains sur le bord, bras tendus.",
            "Corps gainé et droit, talons au sol.",
            "Tire la poitrine vers le bord de la table en serrant les omoplates.",
            "Redescends lentement. Plus facile : genoux pliés."]),
        .init(["mollets sur une marche, une jambe"], [
            "Avant du pied sur une marche, talon dans le vide, une main au mur.",
            "Monte le plus haut possible sur la pointe.",
            "Descends lentement sous le niveau de la marche.",
            "Fais un côté, puis l'autre."]),
        .init(["pont fessier une jambe", "pont fessier sur une jambe"], [
            "Allongé sur le dos, un pied au sol, l'autre jambe tendue.",
            "Pousse dans le talon et monte le bassin.",
            "Serre le fessier 1 s en haut, redescends lentement.",
            "Change de jambe à chaque série."]),
        .init(["jab-cross-crochet"], [
            "En garde, poings au menton, pieds décalés.",
            "Jab : bras avant tendu vite, puis retour en garde.",
            "Cross : bras arrière, en tournant la hanche et le pied arrière.",
            "Crochet du bras avant, coude à hauteur du poing, puis retour en garde."]),
        .init(["jab-cross", "direct"], [
            "En garde, poings au menton, pieds décalés.",
            "Jab : bras avant tendu vite, puis retour en garde.",
            "Cross : bras arrière, en tournant la hanche et le pied arrière.",
            "Enchaîne les deux sans t'arrêter, souffle à chaque coup."]),
        .init(["crochet"], [
            "En garde, poings au menton.",
            "Bras plié à 90°, coude à hauteur du poing.",
            "Pivote sur le pied du même côté : le coup part de la hanche.",
            "Alterne gauche et droite, retour en garde à chaque fois."]),
        .init(["uppercut"], [
            "En garde, fléchis un peu les genoux.",
            "Pousse sur les jambes et monte le poing de bas en haut, paume vers toi.",
            "Le coude reste près du corps.",
            "Alterne gauche et droite."]),
        .init(["coups de pied", "low kick", "pied bas"], [
            "En garde, poids sur la jambe avant.",
            "Pivote sur le pied d'appui et fouette avec le tibia de la jambe arrière, à hauteur de cuisse.",
            "Le bras du même côté descend pour équilibrer.",
            "Reviens en garde, puis change de jambe."]),
        .init(["montees de genoux", "montee de genoux"], [
            "Cours sur place en montant les genoux à hauteur de hanches.",
            "Reste sur l'avant du pied, buste droit.",
            "Les bras accompagnent, comme pour un sprint.",
            "Plus facile : en marchant, genoux hauts."],
              mistakes: ["Buste qui part en arrière : reste droit, ventre serré.",
                         "Atterrir lourdement : reste léger sur l'avant du pied."],
              muscles: [.quads, .calves, .core]),
        .init(["coups de genou", "genoux au sac", "genoux en shadow", "genoux"], [
            "Mains devant toi, comme si tu tenais la nuque d'un adversaire.",
            "Tire vers le bas et monte le genou fort vers l'avant.",
            "Buste droit, gainé.",
            "Alterne les jambes."]),
        .init(["enchainement libre", "shadow"], [
            "En garde, sur l'avant des pieds, toujours en mouvement.",
            "Enchaîne 2 à 4 coups (jab, cross, crochets, genoux), puis bouge.",
            "Varie les rythmes : rafales rapides, puis enchaînements plus lourds.",
            "Retour en garde après chaque série de coups."]),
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
            "Bascule le buste en arrière des hanches, dos plat, kettlebell entre les jambes.",
            "Pousse les hanches vers l'avant d'un coup sec : la kettlebell monte à hauteur de poitrine.",
            "Les bras guident, ce sont les fessiers qui travaillent."]),
        .init(["crunch"], [
            "Allongé sur le dos, genoux fléchis, pieds au sol, mains aux tempes.",
            "Enroule le haut du dos en soufflant, regard vers le plafond.",
            "Ne tire pas sur la nuque.",
            "Redescends lentement."]),
        .init(["releves de jambes", "leg raise"], [
            "Allongé sur le dos, mains sous les fesses, jambes tendues.",
            "Bas du dos collé au sol.",
            "Monte les jambes jusqu'à la verticale.",
            "Redescends lentement, sans toucher le sol."]),
        .init(["russian twist"], [
            "Assis, genoux fléchis, buste incliné en arrière, dos droit.",
            "Pieds au sol (plus dur : pieds décollés).",
            "Tourne les épaules d'un côté puis de l'autre, mains jointes.",
            "Le regard suit les mains."]),
        .init(["hollow"], [
            "Allongé sur le dos, bras tendus derrière la tête.",
            "Bas du dos collé au sol.",
            "Décolle épaules et jambes tendues de quelques centimètres : forme de banane.",
            "Tiens la position en respirant."]),
        .init(["nordic"], [
            "À genoux, pieds calés sous un meuble lourd ou tenus.",
            "Corps droit des genoux à la tête.",
            "Descends vers l'avant le plus lentement possible.",
            "Rattrape-toi avec les mains, puis remonte en t'aidant des bras."]),
        .init(["traction", "pull-up", "pull up"], [
            "Suspendu à la barre, mains un peu plus larges que les épaules.",
            "Serre les omoplates et tire jusqu'au menton au-dessus de la barre.",
            "Redescends bras tendus, sans élan.",
            "Trop dur ? Pieds sur une chaise pour t'aider."]),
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
            "Debout, haltères à hauteur des épaules, gainé.",
            "Pousse les bras au-dessus de la tête, sans cambrer le dos.",
            "Redescends lentement aux épaules."]),
        .init(["course sur place"], [
            "Alterne sprint sur place, montées de genoux et petits pas rapides.",
            "Reste sur l'avant du pied, bras actifs.",
            "Garde un rythme que tu tiens jusqu'au bout de l'atelier."]),
        .init(["rameur"], [
            "Pieds sanglés, bras tendus, dos droit.",
            "Pousse d'abord avec les jambes, puis bascule le buste, puis tire la poignée au nombril.",
            "Reviens dans l'ordre inverse : bras, buste, jambes.",
            "Rythme régulier, environ 2 fois plus long au retour qu'à la poussée."]),
        .init(["dead bug"], [
            "Allongé sur le dos, bras tendus vers le plafond, genoux à 90°.",
            "Bas du dos collé au sol.",
            "Tends le bras droit et la jambe gauche vers le sol, sans toucher.",
            "Reviens et alterne."]),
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
