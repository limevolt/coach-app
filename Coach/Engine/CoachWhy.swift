// CoachWhy.swift — « Pourquoi ? » (#170) : explique un changement du coach avec les chiffres de l'utilisateur.
// Le moteur pose une note courte sur chaque séance changée (`coachNote`) ; ici, la même raison en clair, la règle
// suivie et les chiffres regardés. Une note inconnue ne donne rien : l'écran n'invente jamais une raison.

import Foundation

/// Chiffres lus au moment de l'explication, les mêmes que ceux du moteur ; absents : la ligne n'est pas affichée.
struct CoachFacts: Equatable {
    /// Dernière séance du même genre, telle que le moteur la compte (`IntervalPlanner.outcome`).
    struct LastSame: Equatable {
        var rpe: Int?
        var shortened = false
        var pain = false
    }

    /// Charge de la semaine d'avant / moyenne des dernières semaines (`LoadPlanner.ratio`).
    var loadRatio: Double?
    /// Course de référence des 30 derniers jours, en minutes (`LoadPlanner.longestRecentRun`).
    var longestRunMinutes: Double?
    /// Dépassement permis de cette course (réglage « Garde-fous »).
    var longestRunSpike = LoadPlanner.longestRunSpike
    /// Minutes de course de la semaine d'avant, hors plan comprises.
    var lastWeekRunMinutes: Double?
    var lastSame: LastSame?
    /// Test 3 km qui règle les allures, en secondes (`RunTest.currentReference`).
    var testSeconds: Double?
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

    /// Étiquette de la séance quand « Pourquoi ? » donne la raison : « Raccourcie par le coach », sans la parenthèse.
    /// Une consigne de santé ne se coupe pas : la zone d'une douleur reste, comme le conseil de repos si on est malade.
    static func short(_ label: String, note: String?) -> String {
        guard let note, let open = note.range(of: " ("), note.hasSuffix(")") else { return label }
        if note == Recovery.veryLowNote { return label.replacingOccurrences(of: note, with: sickLabel) }
        if ["douleur", "gêne", "alerte"].contains(where: note.contains) { return label }
        return label.replacingOccurrences(of: note, with: String(note[..<open.lowerBound]))
    }

    static let sickLabel = "Séance facile · malade ? Repose-toi"

    private enum Kind { case load, longestRun, lastWeekRun, lastSame, test }

    static func explain(note: String, facts: CoachFacts = CoachFacts()) -> CoachWhy? {
        guard let (reason, rule, kinds) = text(note, facts) else { return nil }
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
            return f.longestRunMinutes.map { Fact(label: "Ta plus longue course récente", value: "\(Int($0.rounded())) min") }
        case .lastWeekRun:
            return f.lastWeekRunMinutes.map { Fact(label: "Course et escaliers, semaine d'avant", value: "\(Int($0.rounded())) min") }
        case .lastSame:
            return f.lastSame.map { last in
                let value = last.pain ? "avec une douleur" : last.shortened ? "raccourcie"
                    : last.rpe.map { "effort \($0)/10" } ?? "sans effort noté"
                return Fact(label: "Ta dernière séance de ce genre", value: value)
            }
        case .test:
            return f.testSeconds.map { Fact(label: "Ton test 3 km de référence", value: Durations.clock(Int($0.rounded()))) }
        }
    }

    private static func percent(_ share: Double) -> String { "\(Int((share * 100).rounded())) %" }

    /// Règle des intervalles, tirée des seuils de `IntervalPlanner.outcome`.
    static var intervalRule: String {
        let e = IntervalPlanner.expectedEffort
        return "Finie sans douleur, avec un effort de \(e + 1) ou moins : un cran de plus en général, sauf fatigue, douleur récente, semaine chargée ou longue pause. "
            + "Effort de \(e + 2), ou pas noté : pareil. Raccourcie ou avec une douleur : un cran de moins."
    }

    /// Règle du martial cross (#188), tirée des seuils de `CircuitPlanner.outcome`.
    static var circuitRule: String {
        let e = SessionRole.quality.expectedEffort
        return "Fini sans douleur, avec un effort de \(e) ou moins : un niveau de plus en général, sauf fatigue, douleur récente ou longue pause. "
            + "Effort de \(e + 1), ou pas noté : pareil. Raccourci, avec une douleur ou à fond : un niveau de moins."
    }
    private static let recoveryRule = "Le coach compare ta variabilité cardiaque et ton cœur au repos à tes \(Recovery.baselineDays) derniers jours. Moins de 6 h de sommeil deux nuits de suite compte aussi. En baisse : plus facile."

    private static func text(_ note: String, _ facts: CoachFacts) -> (String, String, [Kind])? {
        switch note {
        case LoadPlanner.softNote, LoadPlanner.heavyWeekNote:
            return ("Ta dernière semaine a été plus chargée que d'habitude.",
                    "Au-delà de \(percent(LoadPlanner.noProgressionRatio - 1)) au-dessus de ton habitude, rien ne monte. Au-delà de \(percent(LoadPlanner.lightenRatio - 1)), une séance dure ou longue est allégée.",
                    [.load])
        case LoadPlanner.softRiskNote, LoadPlanner.riskLightNote, LoadPlanner.riskVolumeNote:
            return ("Ton risque de blessure estimé est plus haut que d'habitude pour toi.",
                    "C'est une estimation, apprise sur les données publiques d'autres coureurs. Dans le doute, le coach lève le pied une semaine.", [])
        case LoadPlanner.progressionUpNote:
            return ("Ta forme et ta fatigue te permettent de courir un peu plus que prévu cette semaine.",
                    "Une course gagne au plus \(percent(LoadPlanner.progressionUpStep)), sans dépasser de plus de \(percent(facts.longestRunSpike)) ta plus longue course récente.",
                    [.lastWeekRun, .longestRun])
        case LoadPlanner.progressionDownNote:
            return ("La semaine prévue était trop longue, vu ta fatigue du moment et ce que tu as couru la semaine dernière.",
                    "Le coach part de ce que tu as vraiment couru, de ta forme et de ta fatigue. Une course raccourcit de \(percent(LoadPlanner.progressionStep)) au plus.",
                    [.lastWeekRun])
        case LoadPlanner.progressionRestartNote:
            return ("Tu n'as pas couru la semaine dernière : tu reprends en douceur.",
                    "Cette semaine, les footings et les sorties longues raccourcissent de \(percent(LoadPlanner.progressionStep)) au plus.", [])
        case LoadPlanner.longestRunNote where facts.longestRunMinutes == nil:
            return ("Tu n'as pas couru depuis plus de 30 jours.",
                    "Tes premières sorties font \(Int(LoadPlanner.restartCapMinutes)) min au plus. Ensuite, elles s'allongent petit à petit.", [])
        case LoadPlanner.longestRunNote:
            return ("Cette course dépassait trop tes sorties récentes.",
                    "Jamais plus de \(percent(facts.longestRunSpike)) au-dessus de ta plus longue course des 30 derniers jours : une seule sortie trop longue est un vrai risque de blessure.",
                    [.longestRun])
        case LoadPlanner.heartBrakeNote:
            return ("Ton cœur battait plus vite que d'habitude à ton dernier footing, à la même allure.",
                    "C'est souvent un signe de fatigue : la séance dure est allégée, et rien ne monte jusqu'à lundi.", [])
        case LoadPlanner.recoveryBrakeNote, Recovery.easierNote:
            return ("Ta récupération est en baisse.", recoveryRule, [])
        case Recovery.veryLowNote:
            return ("Ta récupération est nettement en baisse. Si tu te sens malade, préfère le repos.", recoveryRule, [])
        case Recovery.harderNote:
            return ("Ta variabilité cardiaque des 7 derniers jours est au-dessus de ta normale, et ta dernière nuit le confirme.",
                    "Bonne récupération, sans douleur ni semaine trop chargée : c'est le bon jour pour pousser un peu.", [])
        case RunTest.postponedNote:
            return ("Ta récupération est en baisse.",
                    "Un test n'est utile que si tu es en forme : il sera reproposé.", [.test])
        case RunTest.note:
            return ("Il est temps de mesurer tes progrès.",
                    "Un test toutes les 4 semaines environ, jamais dans les 10 jours avant ton objectif, ni après une douleur récente ou avec une grosse fatigue. Il règle ensuite tes allures.", [.test])
        case RunTest.paceNote:
            return ("L'allure de cette séance vient de ton test 3 km.",
                    "Le meilleur de tes 2 derniers tests compte. Trop dure ce jour-là : fie-toi à ton ressenti.", [.test])
        case IntervalPlanner.upNote:
            return ("Tu as réussi ta dernière séance de ce genre.", intervalRule, [.lastSame])
        case IntervalPlanner.sameNote:
            return ("Cette séance est réglée sur ton niveau du moment, pas sur le plan de départ.", intervalRule, [.lastSame])
        case IntervalPlanner.downNote:
            return ("Le plan allait plus vite que ton niveau du moment.", intervalRule, [.lastSame])
        case IntervalPlanner.maxNote:
            return ("Tu as atteint le maximum possible dans la durée que tu as choisie.",
                    "L'étape suivante ne tient plus dans cette durée. Si tu peux, choisis une durée plus longue dans « Modifier le plan ».", [.lastSame])
        case CircuitPlanner.upNote:
            return ("Tu as réussi ton dernier circuit.", circuitRule, [])
        case CircuitPlanner.sameNote:
            return ("Ce circuit est réglé sur ton niveau du moment, pas sur le plan de départ.", circuitRule, [])
        case CircuitPlanner.downNote:
            return ("Ton dernier circuit était trop dur, raccourci ou avec une douleur, ou il date un peu.", circuitRule, [])
        case CircuitPlanner.maxNote:
            return ("Tu as réussi le niveau le plus haut du circuit.",
                    "Les temps ne changent plus : vise plus de coups et de répétitions, sans perdre la technique.", [])
        case MartialCardio.note:
            return ("La vitesse ou la puissance du cardio suit ton ressenti des 2 derniers martial cross.",
                    "Faciles tous les deux : un peu plus. Très durs : un peu moins. Un seul changement par semaine.", [])
        case RunTest.speedNote:
            return ("La vitesse du cardio vient de ton test 3 km.",
                    "Elle change quand un nouveau test change tes allures. Trop dure ce jour-là : fie-toi à ton ressenti.", [.test])
        case DayOffPlanner.longRunNote:
            return ("Une sortie longue a été supprimée.",
                    "Les suivantes ne font pas de bond : elles repartent de sa durée, puis montent de 10 % par semaine au plus.", [])
        case FeedbackPlanner.tiredNote:
            return ("Tu as noté une grosse fatigue la veille de cette séance.",
                    "Une séance dure sur un corps fatigué fait peu progresser. Elle est allégée, pas supprimée.", [])
        default: break
        }
        // Notes avec une partie variable (sport, zone du corps).
        if ReplacementPlanner.isSportLightNote(note) {
            return ("Tu as fait un autre sport juste avant.",
                    "Un sport dur, ou long pour les jambes, compte comme une vraie séance : la séance importante du même jour ou du lendemain est allégée.", [])
        }
        if ReplacementPlanner.isLongRunReplacedNote(note) {
            return ("Une sortie longue a été remplacée par un autre sport, et pas refaite.",
                    "Les sorties longues suivantes repartent de la durée de celle qui a été remplacée, puis montent de 10 % par semaine au plus.", [])
        }
        if note.hasPrefix(ReplacementPlanner.movedPrefix) {
            return ("Tu as fait un autre sport à la place de cette séance.",
                    "Une séance importante est refaite un autre jour de la semaine, si une place libre le permet.", [])
        }
        if note.contains("deuxième alerte") {
            return ("Tu as signalé la même douleur deux fois en deux semaines.",
                    "Escaliers et intervalles deviennent du footing facile, et les circuits sont allégés, jusqu'à la fin de la semaine suivante. Si la douleur persiste, consulte un professionnel.", [])
        }
        if note.contains("(douleur signalée)") {
            return ("Tu as signalé une douleur marquée.", "Par prudence, la prochaine séance dure est allégée.", [])
        }
        if note.contains("(douleur") || note.contains("(gêne") {
            return ("Tu as signalé une douleur.",
                    "Les séances des 3 jours suivants qui chargent cette zone sont allégées. Douleur marquée : elles passent sans impact, et la prochaine qui charge la zone aussi, même plus tard. Si elle persiste, consulte un professionnel.", [])
        }
        if note.contains("deux séances trop dures") {
            return ("Tes deux dernières séances étaient trop dures, ou raccourcies.",
                    "Trop dure : un effort noté au moins 2 points au-dessus de l'effort prévu. La prochaine séance dure est allégée et la course ne monte pas la semaine suivante.", [])
        }
        if note.contains("séance raccourcie") {
            return ("Tu as fait la moitié ou moins de ta séance précédente de ce genre.",
                    "Le coach redonne la même séance, sans l'augmenter.", [])
        }
        return nil
    }
}
