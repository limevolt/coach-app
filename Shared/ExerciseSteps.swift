// ExerciseSteps.swift — consignes écrites des exercices qui n'ont pas (encore) d'animation.
// La fiche « Comment faire ? » ne doit jamais être vide : sans animation ni consignes du plan,
// elle affiche ces étapes (retour du propriétaire : sans illustration, il n'y avait aucune description).

import Foundation

enum ExerciseSteps {

    /// Consignes à afficher pour un exercice : celles du plan, sinon celles de son animation,
    /// sinon celles du catalogue d'après le nom. Pour une variante sans matériel, jamais de consignes
    /// qui parlent de matériel : liste vide, et l'écran affiche un avertissement.
    static func steps(for exercise: Exercise, animation: ExerciseAnimation?) -> [String] {
        if let own = exercise.instructions, !own.isEmpty { return own }
        if let anim = animation?.steps, !anim.isEmpty { return anim }
        guard let byName = steps(forName: exercise.name) else { return [] }
        if exercise.homeVariant == true, byName.contains(where: EquipmentText.mentions) { return [] }
        return byName
    }

    /// Consignes trouvées d'après le nom de l'exercice (sans accents ni majuscules), ou nil.
    static func steps(forName name: String) -> [String]? {
        let n = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .lowercased()
        // Clé en début de mot : « traction » ne doit pas trouver « rétractions ».
        return catalogue.first { entry in
            entry.keys.contains { n.range(of: "\\b" + NSRegularExpression.escapedPattern(for: $0), options: .regularExpression) != nil }
        }?.steps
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
    private static let catalogue: [(keys: [String], steps: [String])] = [
        (["course dehors"], outdoorRun),
        (["corde a sauter"], jumpRope),
        // Variantes sans matériel (aussi utilisées par « Sans matériel » dans Adapter) : avant les versions avec charge.
        (["souleve de terre roumain sur une jambe", "roumain sur une jambe", "roumain une jambe", "roumain a une jambe",
          "rdl sur une jambe", "rdl une jambe", "single leg rdl", "single leg deadlift"], [
            "Debout sur une jambe, genou légèrement fléchi.",
            "Bascule le buste vers l'avant, dos plat, l'autre jambe tendue vers l'arrière.",
            "Remonte en serrant le fessier.",
            "Fais toutes les répétitions d'un côté, puis change."]),
        (["rowing sac a dos"], [
            "Remplis un sac à dos (livres, bouteilles d'eau).",
            "Buste penché à 45°, dos plat, sac tenu à deux mains.",
            "Tire le sac vers le nombril en serrant les omoplates.",
            "Redescends lentement."]),
        (["rowing inverse sous une table"], [
            "Allongé sous une table solide, mains sur le bord, bras tendus.",
            "Corps gainé et droit, talons au sol.",
            "Tire la poitrine vers le bord de la table en serrant les omoplates.",
            "Redescends lentement. Plus facile : genoux pliés."]),
        (["mollets sur une marche, une jambe"], [
            "Avant du pied sur une marche, talon dans le vide, une main au mur.",
            "Monte le plus haut possible sur la pointe.",
            "Descends lentement sous le niveau de la marche.",
            "Fais un côté, puis l'autre."]),
        (["pont fessier une jambe", "pont fessier sur une jambe"], [
            "Allongé sur le dos, un pied au sol, l'autre jambe tendue.",
            "Pousse dans le talon et monte le bassin.",
            "Serre le fessier 1 s en haut, redescends lentement.",
            "Change de jambe à chaque série."]),
        (["jab-cross-crochet"], [
            "En garde, poings au menton, pieds décalés.",
            "Jab : bras avant tendu vite, puis retour en garde.",
            "Cross : bras arrière, en tournant la hanche et le pied arrière.",
            "Crochet du bras avant, coude à hauteur du poing, puis retour en garde."]),
        (["jab-cross", "direct"], [
            "En garde, poings au menton, pieds décalés.",
            "Jab : bras avant tendu vite, puis retour en garde.",
            "Cross : bras arrière, en tournant la hanche et le pied arrière.",
            "Enchaîne les deux sans t'arrêter, souffle à chaque coup."]),
        (["crochet"], [
            "En garde, poings au menton.",
            "Bras plié à 90°, coude à hauteur du poing.",
            "Pivote sur le pied du même côté : le coup part de la hanche.",
            "Alterne gauche et droite, retour en garde à chaque fois."]),
        (["uppercut"], [
            "En garde, fléchis un peu les genoux.",
            "Pousse sur les jambes et monte le poing de bas en haut, paume vers toi.",
            "Le coude reste près du corps.",
            "Alterne gauche et droite."]),
        (["coups de pied", "low kick", "pied bas"], [
            "En garde, poids sur la jambe avant.",
            "Pivote sur le pied d'appui et fouette avec le tibia de la jambe arrière, à hauteur de cuisse.",
            "Le bras du même côté descend pour équilibrer.",
            "Reviens en garde, puis change de jambe."]),
        (["montees de genoux", "montee de genoux"], [
            "Cours sur place en montant les genoux à hauteur de hanches.",
            "Reste sur l'avant du pied, buste droit.",
            "Les bras accompagnent, comme pour un sprint."]),
        (["coups de genou", "genoux au sac", "genoux en shadow", "genoux"], [
            "Mains devant toi, comme si tu tenais la nuque d'un adversaire.",
            "Tire vers le bas et monte le genou fort vers l'avant.",
            "Buste droit, gainé.",
            "Alterne les jambes."]),
        (["enchainement libre", "shadow"], [
            "En garde, sur l'avant des pieds, toujours en mouvement.",
            "Enchaîne 2 à 4 coups (jab, cross, crochets, genoux), puis bouge.",
            "Varie les rythmes : rafales rapides, puis enchaînements plus lourds.",
            "Retour en garde après chaque série de coups."]),
        (["burpee"], [
            "Debout, descends en squat et pose les mains au sol.",
            "Saute les pieds en arrière : position de pompe.",
            "Ramène les pieds près des mains.",
            "Saute bras en l'air, puis enchaîne."]),
        (["kettlebell swing", "swing"], [
            "Pieds un peu plus larges que les hanches, kettlebell tenue à deux mains.",
            "Bascule le buste en arrière des hanches, dos plat, kettlebell entre les jambes.",
            "Pousse les hanches vers l'avant d'un coup sec : la kettlebell monte à hauteur de poitrine.",
            "Les bras guident, ce sont les fessiers qui travaillent."]),
        (["crunch"], [
            "Allongé sur le dos, genoux fléchis, pieds au sol, mains aux tempes.",
            "Enroule le haut du dos en soufflant, regard vers le plafond.",
            "Ne tire pas sur la nuque.",
            "Redescends lentement."]),
        (["releves de jambes", "leg raise"], [
            "Allongé sur le dos, mains sous les fesses, jambes tendues.",
            "Bas du dos collé au sol.",
            "Monte les jambes jusqu'à la verticale.",
            "Redescends lentement, sans toucher le sol."]),
        (["russian twist"], [
            "Assis, genoux fléchis, buste incliné en arrière, dos droit.",
            "Pieds au sol (plus dur : pieds décollés).",
            "Tourne les épaules d'un côté puis de l'autre, mains jointes.",
            "Le regard suit les mains."]),
        (["hollow"], [
            "Allongé sur le dos, bras tendus derrière la tête.",
            "Bas du dos collé au sol.",
            "Décolle épaules et jambes tendues de quelques centimètres : forme de banane.",
            "Tiens la position en respirant."]),
        (["nordic"], [
            "À genoux, pieds calés sous un meuble lourd ou tenus.",
            "Corps droit des genoux à la tête.",
            "Descends vers l'avant le plus lentement possible.",
            "Rattrape-toi avec les mains, puis remonte en t'aidant des bras."]),
        (["traction", "pull-up", "pull up"], [
            "Suspendu à la barre, mains un peu plus larges que les épaules.",
            "Serre les omoplates et tire jusqu'au menton au-dessus de la barre.",
            "Redescends bras tendus, sans élan.",
            "Trop dur ? Pieds sur une chaise pour t'aider."]),
        (["pompes piquees", "pike"], [
            "Position de pompe, puis monte les fesses : corps en V inversé.",
            "Plie les bras : la tête descend entre les mains.",
            "Repousse le sol pour remonter.",
            "Plus dur : pieds sur une chaise."]),
        (["developpe au-dessus", "developpe militaire", "overhead press"], [
            "Debout, haltères à hauteur des épaules, gainé.",
            "Pousse les bras au-dessus de la tête, sans cambrer le dos.",
            "Redescends lentement aux épaules."]),
        (["course sur place"], [
            "Alterne sprint sur place, montées de genoux et petits pas rapides.",
            "Reste sur l'avant du pied, bras actifs.",
            "Garde un rythme que tu tiens jusqu'au bout de l'atelier."]),
        (["rameur"], rower),
        (["dead bug"], [
            "Allongé sur le dos, bras tendus vers le plafond, genoux à 90°.",
            "Bas du dos collé au sol.",
            "Tends le bras droit et la jambe gauche vers le sol, sans toucher.",
            "Reviens et alterne."]),
        (["jumping jack"], [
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
