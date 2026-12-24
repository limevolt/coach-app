// CoachWhy.swift — « Pourquoi ? » (#170) : explique un changement du coach avec les chiffres de l'utilisateur.
// Le moteur pose une note courte sur chaque séance changée (`coachNote`) ; ici, la même raison en clair, la règle
// suivie et les chiffres regardés. Une note inconnue ne donne rien : l'écran n'invente jamais une raison.

import Foundation

/// Chiffres lus au moment de l'explication ; absents : la ligne n'est pas affichée.
struct CoachFacts: Equatable {
    /// Charge de la semaine d'avant / moyenne des dernières semaines (`LoadPlanner.ratio`).
    var loadRatio: Double?
    /// Plus longue course récente, en minutes (`LoadPlanner.longestRecentRun`).
    var longestRunMinutes: Double?
    /// Dernière séance du même genre : ce qui était prévu, et le ressenti donné.
    var lastSame: (title: String, rpe: Int?)?
    /// Dernier test 3 km, en secondes.
    var testSeconds: Double?

    static func == (a: CoachFacts, b: CoachFacts) -> Bool {
        a.loadRatio == b.loadRatio && a.longestRunMinutes == b.longestRunMinutes && a.testSeconds == b.testSeconds
            && a.lastSame?.title == b.lastSame?.title && a.lastSame?.rpe == b.lastSame?.rpe
    }
}

struct CoachWhy: Equatable {
    struct Fact: Equatable, Hashable {
        var label: String
        var value: String
    }

    /// Ce que le coach a vu, en une ou deux phrases.
    var reason: String
    /// La règle suivie.
    var rule: String
    var facts: [Fact] = []

    private enum Kind { case load, longestRun, lastSame, test }

    static func explain(note: String, facts: CoachFacts = CoachFacts()) -> CoachWhy? {
        guard let (reason, rule, kinds) = text(note) else { return nil }
        return CoachWhy(reason: reason, rule: rule, facts: kinds.compactMap { fact($0, facts) })
    }

    private static func fact(_ kind: Kind, _ f: CoachFacts) -> Fact? {
        switch kind {
        case .load:
            return f.loadRatio.map { r in
                let percent = Int((r * 100).rounded()) - 100
                let value = percent == 0 ? "comme d'habitude" : (percent > 0 ? "+\(percent) %" : "−\(-percent) %")
                return Fact(label: "Semaine d'avant, par rapport à ton habitude", value: value)
            }
        case .longestRun:
            return f.longestRunMinutes.map { Fact(label: "Ta plus longue course des 30 derniers jours", value: "\(Int($0.rounded())) min") }
        case .lastSame:
            return f.lastSame.map { last in
                Fact(label: "Dernière fois : \(last.title)", value: last.rpe.map { "effort \($0)/10" } ?? "sans ressenti")
            }
        case .test:
            return f.testSeconds.map { Fact(label: "Ton dernier test 3 km", value: Durations.clock(Int($0.rounded()))) }
        }
    }

    private static func text(_ note: String) -> (String, String, [Kind])? {
        switch note {
        case LoadPlanner.softNote, LoadPlanner.heavyWeekNote:
            return ("Ta dernière semaine a été plus chargée que d'habitude.",
                    "À partir de 30 % au-dessus de ton habitude, rien ne monte. À partir de 50 %, une séance dure est allégée.",
                    [.load])
        case LoadPlanner.softRiskNote, LoadPlanner.riskLightNote, LoadPlanner.riskVolumeNote:
            return ("Ton entraînement des dernières semaines ressemble à ceux qui précèdent plus souvent une blessure.",
                    "C'est une estimation, apprise sur les données publiques d'autres coureurs. Dans le doute, le coach lève le pied une semaine.",
                    [.load])
        case LoadPlanner.progressionUpNote:
            return ("Ta forme monte et ta fatigue reste basse : tu peux en faire un peu plus.",
                    "Une course gagne au plus 30 %, sans dépasser de plus de 10 % ta plus longue des 30 derniers jours.",
                    [.load, .longestRun])
        case LoadPlanner.progressionDownNote:
            return ("Ta fatigue est montée plus vite que ta forme.",
                    "Les courses raccourcissent de 15 % au plus, le temps de récupérer. C'est là que la forme monte.",
                    [.load])
        case LoadPlanner.progressionRestartNote:
            return ("Tu reprends après une pause.",
                    "Les premières courses sont plus courtes, puis elles reviennent au plan.", [.longestRun])
        case LoadPlanner.longestRunNote:
            return ("Cette course dépassait trop tes sorties récentes.",
                    "Jamais plus de 10 % au-dessus de ta plus longue course des 30 derniers jours : une seule sortie trop longue est un vrai risque de blessure.",
                    [.longestRun])
        case LoadPlanner.heartBrakeNote:
            return ("Ton cœur battait plus vite que d'habitude à ton dernier footing, à la même allure.",
                    "C'est souvent un signe de fatigue : la séance dure est allégée, et rien ne monte jusqu'à lundi.", [])
        case LoadPlanner.recoveryBrakeNote, Recovery.easierNote, Recovery.veryLowNote:
            return ("Tes mesures de la nuit sont en dessous de ta normale.",
                    "Le coach compare ta variabilité cardiaque, ton cœur au repos et ton sommeil à tes 60 derniers jours. En baisse : plus facile.", [])
        case Recovery.harderNote:
            return ("Tes mesures de la nuit sont meilleures que ta normale.",
                    "Bien récupéré, sans douleur ni semaine trop chargée : c'est le bon jour pour pousser un peu.", [])
        case RunTest.postponedNote:
            return ("Tes mesures de la nuit sont en dessous de ta normale.",
                    "Un test ne compte que si tu es en forme : il sera reproposé.", [.test])
        case RunTest.note:
            return ("Il est temps de mesurer tes progrès.",
                    "Un test toutes les 4 semaines environ, jamais près d'une course ni quand tu es fatigué. Il règle ensuite tes allures.", [.test])
        case RunTest.paceNote:
            return ("L'allure vient de ton dernier test, pas d'une moyenne.",
                    "Elle change à chaque nouveau test. Trop dure ce jour-là : fie-toi à ton ressenti.", [.test])
        case IntervalPlanner.upNote:
            return ("Tu as tenu ta dernière séance de ce genre sans être à fond.",
                    "Finie avec un effort de 8 ou moins, sans douleur : un cran de plus. 9 : pareil. 10 : un cran de moins.", [.lastSame])
        case IntervalPlanner.sameNote:
            return ("Cette version est réglée sur ce que tu as vraiment tenu, pas sur le plan de départ.",
                    "Finie avec un effort de 8 ou moins, sans douleur : un cran de plus. 9 : pareil. 10 : un cran de moins.", [.lastSame])
        case IntervalPlanner.downNote:
            return ("Ta dernière séance de ce genre était trop dure, pas finie, ou suivie d'une douleur.",
                    "Un cran de moins maintenant, pour remonter ensuite. Mieux vaut finir une séance que la rater.", [.lastSame])
        case IntervalPlanner.maxNote:
            return ("Tu as atteint le maximum possible dans la durée que tu as choisie.",
                    "Pour continuer à progresser, tu peux allonger tes séances dans « Modifier le plan ».", [.lastSame])
        case FeedbackPlanner.tiredNote:
            return ("Tu as dit être très fatigué après ta séance de la veille.",
                    "Une séance dure sur un corps fatigué fait peu progresser. Elle est allégée, pas supprimée.", [])
        default: break
        }
        // Notes avec une partie variable (sport, zone du corps).
        if ReplacementPlanner.isSportLightNote(note) {
            return ("Tu as fait un autre sport juste avant.",
                    "Un sport dur ou qui charge les jambes compte comme une vraie séance : la suivante est allégée.", [])
        }
        if ReplacementPlanner.isLongRunReplacedNote(note) {
            return ("Ta sortie longue a été remplacée par un autre sport.",
                    "Tes jambes n'ont pas eu cette longue course : les sorties longues suivantes repartent de ce que tu as vraiment couru.", [.longestRun])
        }
        if note.hasPrefix(ReplacementPlanner.movedPrefix) {
            return ("Tu as fait un autre sport à la place de cette séance.",
                    "Une séance importante est refaite un autre jour de la semaine, si une place libre le permet.", [])
        }
        if note.contains("deuxième alerte") {
            return ("Tu as signalé la même douleur deux fois en deux semaines.",
                    "Escaliers et intervalles sont retirés un moment. Si la douleur dure, consulte.", [])
        }
        if note.contains("(douleur") || note.contains("(gêne") {
            return ("Tu as signalé une douleur.",
                    "Les séances des 3 jours suivants qui chargent cette zone sont allégées, ou sans impact si la douleur est marquée.", [])
        }
        if note.contains("deux séances trop dures") {
            return ("Tes deux dernières séances étaient bien plus dures que prévu.",
                    "La prochaine séance dure est allégée et la course ne monte pas la semaine suivante.", [])
        }
        if note.contains("séance raccourcie") {
            return ("Tu as raccourci la séance précédente de ce genre.",
                    "Le coach repart de ce que tu as fait, sans rattraper.", [])
        }
        return nil
    }
}
