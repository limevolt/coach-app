// GoalProfile.swift — objectif du plan (#177, lot 1) : ce que demande l'épreuve, décrit par des choix
// (jamais du texte à interpréter), et les priorités que le coach en tire. Rien d'écrit pour une course précise.
//
// Règle stricte (décision du 11/12/2026) : le coach ne propose que des séances des disciplines cochées dans le
// plan. Le profil ne fait que choisir, parmi elles, ce qui compte le plus ; il peut seulement conseiller de cocher
// une autre discipline. Sans profil (anciens plans, « Être en forme »), rien ne change.

import Foundation

/// Ce que l'épreuve demande : plusieurs choix possibles (épreuve mixte).
enum GoalDiscipline: String, Codable, CaseIterable, Hashable {
    case run, stairs, strength, combat

    var label: String {
        switch self {
        case .run: return "Course"
        case .stairs: return "Escaliers"
        case .strength: return "Renfo"
        case .combat: return "Combat"
        }
    }
}

enum GoalDistance: String, Codable, CaseIterable, Hashable {
    case k5, k10, half, marathon, other

    var label: String {
        switch self {
        case .k5: return "5 km"
        case .k10: return "10 km"
        case .half: return "Semi"
        case .marathon: return "Marathon"
        case .other: return "Autre"
        }
    }

    /// Distance en km (« Autre » : celle saisie).
    func km(other: Double?) -> Double? {
        switch self {
        case .k5: return 5
        case .k10: return 10
        case .half: return 21.1
        case .marathon: return 42.2
        case .other: return other
        }
    }
}

/// Parcours : terrain et dénivelé fusionnés (maquette validée le 11/12/2026).
enum GoalTerrain: String, Codable, CaseIterable, Hashable {
    case flat, hilly, mountain, stairs

    var label: String {
        switch self {
        case .flat: return "Plat"
        case .hilly: return "Vallonné"
        case .mountain: return "Montagne"
        case .stairs: return "Escaliers"
        }
    }

    /// Après un nom masculin (« 10 km vallonné », « Semi en montagne »).
    var masculineLabel: String {
        switch self {
        case .flat: return "plat"
        case .hilly: return "vallonné"
        case .mountain: return "en montagne"
        case .stairs: return "en escaliers"
        }
    }

    /// Après « Course » (« Course vallonnée »).
    var feminineLabel: String {
        switch self {
        case .flat: return "plate"
        case .hilly: return "vallonnée"
        case .mountain, .stairs: return masculineLabel
        }
    }

    /// Parcours qui monte : côtes ou marches comptent.
    var climbs: Bool { self != .flat }
}

enum GoalAmbition: String, Codable, CaseIterable, Hashable {
    case comfortable, targetTime

    var label: String {
        switch self {
        case .comfortable: return "Finir à l'aise"
        case .targetTime: return "Viser un temps"
        }
    }
}

extension GoalDistance {
    /// La distance connue, sinon « Autre ».
    static func nearest(_ km: Double) -> GoalDistance {
        switch km {
        case 5: .k5
        case 10: .k10
        case PlanRace.halfKm...21.2: .half
        case PlanRace.marathonKm...42.3: .marathon
        default: .other
        }
    }
}

struct GoalProfile: Codable, Hashable {
    var disciplines: Set<GoalDiscipline> = [.run]
    var distance: GoalDistance? = nil
    /// Distance saisie pour « Autre » (km).
    var otherKm: Double? = nil
    var terrain: GoalTerrain? = nil
    /// Marches du parcours, à la centaine près (#177, page « Objectif de course ») ; nil : aucune.
    var steps: Int? = nil
    var ambition: GoalAmbition = .comfortable
    /// Temps visé (secondes), avec « Viser un temps ».
    var targetSeconds: Int? = nil

    init(disciplines: Set<GoalDiscipline> = [.run], distance: GoalDistance? = nil, otherKm: Double? = nil,
         terrain: GoalTerrain? = nil, steps: Int? = nil, ambition: GoalAmbition = .comfortable, targetSeconds: Int? = nil) {
        self.disciplines = disciplines
        self.distance = distance
        self.otherKm = otherKm
        self.terrain = terrain
        self.steps = steps
        self.ambition = ambition
        self.targetSeconds = targetSeconds
    }

    /// Lecture tolérante : un champ absent ou inconnu reprend sa valeur par défaut.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        disciplines = LossyDecoding.set(GoalDiscipline.self, in: c, forKey: .disciplines) ?? [.run]
        distance = try? c.decodeIfPresent(GoalDistance.self, forKey: .distance)
        // Valeurs d'un fichier importé : hors bornes, elles sont ignorées (jamais de plantage ni de négatif affiché).
        otherKm = (try? c.decodeIfPresent(Double.self, forKey: .otherKm)).flatMap { $0 }.flatMap(Self.validKm)
        terrain = try? c.decodeIfPresent(GoalTerrain.self, forKey: .terrain)
        steps = (try? c.decodeIfPresent(Int.self, forKey: .steps)).flatMap { $0 }.flatMap { (1...100_000).contains($0) ? $0 : nil }
        ambition = (try? c.decodeIfPresent(GoalAmbition.self, forKey: .ambition)) ?? .comfortable
        targetSeconds = (try? c.decodeIfPresent(Int.self, forKey: .targetSeconds)).flatMap { $0 }
            .flatMap { $0 > 0 && $0 <= Self.maxTargetSeconds ? $0 : nil }
    }

    /// À partir de 300 marches, les séances d'escaliers deviennent la clé ; en dessous, le relief décide.
    static let stairsFromSteps = 300
    static let stepChoices = [100, 300, 600, 1000]

    /// Une épreuve de course : distance et parcours ont un sens (sinon ils disparaissent de l'écran).
    var isRace: Bool { disciplines.contains(.run) }

    /// Parcours effectif : « Escaliers » coché dans les disciplines vaut parcours escaliers s'il n'est pas précisé.
    var effectiveTerrain: GoalTerrain? {
        guard isRace || disciplines.contains(.stairs) else { return nil }
        // Assez de marches pour qu'elles comptent plus que les côtes : le parcours devient « Escaliers ».
        if isRace, (steps ?? 0) >= Self.stairsFromSteps { return .stairs }
        return terrain ?? (disciplines.contains(.stairs) ? .stairs : nil)
    }

    var km: Double? { isRace ? distance?.km(other: otherKm.flatMap(Self.validKm)) : nil }

    /// Distance « Autre » acceptée (km) : un nombre fini entre 0,1 et 1000.
    static let kmRange: ClosedRange<Double> = 0.1...1000
    /// Temps visé le plus long accepté : 48 h.
    static let maxTargetSeconds = 48 * 3600

    static func validKm(_ km: Double) -> Double? { km.isFinite && kmRange.contains(km) ? km : nil }

    /// Profil complet : au moins une discipline, une distance valable pour « Autre », un temps pour « Viser un temps ».
    var isComplete: Bool {
        guard !disciplines.isEmpty else { return false }
        if isRace, distance == .other, otherKm.flatMap(Self.validKm) == nil { return false }
        if ambition == .targetTime, !(1...Self.maxTargetSeconds).contains(targetSeconds ?? 0) { return false }
        return true
    }

    // MARK: Règles (#177, valeurs de départ à valider dans l'issue)

    /// Plafond de la sortie longue tiré de la distance (minutes), quand l'utilisateur n'en a pas choisi.
    /// 5 km : 60 ; 10 km : 75 ; semi : 105 ; marathon : 150 ; « Autre » : selon les km.
    var longRunMinutes: Int? {
        guard let km else { return nil }
        switch km {
        case ..<7: return 60
        case ..<15: return 75
        case ..<30: return 105
        default: return 150
        }
    }

    /// « Finir à l'aise » : une séance de qualité de moins dans les semaines qui en ont deux ou plus.
    func qualityCount(_ n: Int) -> Int {
        ambition == .comfortable && n > 1 ? n - 1 : n
    }

    /// Séances de qualité de course de la semaine, dans l'ordre de priorité (la première est la séance clé).
    /// nil : la règle générale (sans objectif, ou parcours plat sans précision).
    func runQuality(phase: TrainingPhase, stairs: Bool) -> [SessionKind]? {
        let climb: SessionKind = stairs ? .stairsEndurance : .hillsOrStairs
        switch (effectiveTerrain, phase) {
        case (_, .taper), (_, .maintenance), (nil, _):
            return nil
        case (.stairs?, .base):
            return [.hillsOrStairs]
        case (.stairs?, .development):
            return [.hillsOrStairs, .longIntervals]
        case (.stairs?, .specific):
            // Plus l'épreuve approche, plus les séances lui ressemblent : marches, puis côtes ou marches. Sans escalier
            // encodé, jamais deux fois la même séance de côtes : la seconde devient de l'allure (relecture coach).
            return stairs ? [climb, .hillsOrStairs] : [.hillsOrStairs, .tempo]
        case (.hilly?, .base), (.mountain?, .base):
            return [.hillsOrStairs]
        case (.hilly?, .development), (.mountain?, .development):
            return [.hillsOrStairs, .longIntervals]
        case (.hilly?, .specific), (.mountain?, .specific):
            return [.hillsOrStairs, .tempo]
        case (.flat?, .base):
            return [.longIntervals]
        case (.flat?, .development):
            return [.longIntervals, .tempo]
        case (.flat?, .specific):
            return [.tempo, .shortIntervals]
        }
    }

    /// Renfo de soutien ciblé : parcours qui monte → jambes et gainage d'abord.
    var strengthLegsFirst: Bool { effectiveTerrain?.climbs == true }

    /// Trail chaque semaine (au lieu d'une sur deux) pour un parcours de montagne.
    var weeklyTrail: Bool { isRace && terrain == .mountain }

    // MARK: Ce que le coach en déduit (écran « Modifier un objectif »)

    /// Lignes de l'encadré « Ce que le coach en déduit », mises à jour à chaque choix.
    func deduction(modules: [ModuleChoice], hasEventDate: Bool) -> GoalDeduction {
        let active = Set(modules.map(\.module))
        var keys: [String] = []
        if active.contains(.run) {
            switch effectiveTerrain {
            case .stairs?: keys = ["escaliers", "côtes"]
            case .hilly?, .mountain?: keys = ["côtes", "sortie longue"]
            case .flat?: keys = ["fractionné", "allure soutenue"]
            case nil: keys = isRace ? ["sortie longue"] : []
            }
        }
        if active.contains(.strength) && strengthLegsFirst { keys.append("renfo jambes") }
        if active.contains(.martialCross) && disciplines.contains(.combat) { keys.append("martial cross") }

        let only = CoachModuleID.allCases.filter(active.contains).map { $0.label.lowercased() }

        var advice: [String] = []
        let run = modules.first { $0.module == .run }
        if (disciplines.contains(.run) || disciplines.contains(.stairs)) && run == nil {
            advice.append("cocher Course à pied")
        } else if effectiveTerrain == .stairs, let run, !run.variants.contains(.stairs) {
            advice.append("cocher Escaliers dans Course")
        }
        if (strengthLegsFirst || disciplines.contains(.strength)) && !active.contains(.strength) {
            advice.append("cocher Renfo")
        }
        if disciplines.contains(.combat) && !active.contains(.martialCross) {
            advice.append("cocher Martial cross")
        }
        let reason = effectiveTerrain == .stairs ? "pour les marches" : effectiveTerrain?.climbs == true ? "pour les montées"
            : "pour l'épreuve"
        let tip = advice.isEmpty ? nil
            : "Conseil : \(Self.joined(advice)) aiderait \(reason). Rien n'est ajouté sans toi."
        return GoalDeduction(keys: keys, only: only, advice: tip,
                             end: hasEventDate ? "séances proches de l'épreuve" : nil)
    }

    /// « a », « a et b », « a, b et c ».
    static func joined(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " et " + (items.last ?? "")
    }

    // MARK: Affichage

    /// « finir à l'aise », « viser 42:00 ».
    var ambitionText: String {
        switch ambition {
        case .comfortable: return "finir à l'aise"
        case .targetTime: return targetSeconds.map { "viser \(Self.timeLabel($0))" } ?? "viser un temps"
        }
    }

    /// 2520 → « 42:00 », 5400 → « 1:30:00 ».
    static func timeLabel(_ seconds: Int) -> String {
        let seconds = min(max(seconds, 0), maxTargetSeconds)
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// « 42:00 », « 42 », « 1:30:00 » → secondes ; nil si illisible ou au-delà de 48 h. Un nombre seul = des minutes.
    /// Chaque partie est bornée avant le calcul : un très grand nombre tapé ne déborde jamais.
    static func parseTime(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
            .map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        let p = parts.compactMap { $0 }
        let maxMinutes = maxTargetSeconds / 60, maxHours = maxTargetSeconds / 3600
        let total: Int
        switch p.count {
        case 1: guard p[0] <= maxMinutes else { return nil }; total = p[0] * 60
        case 2: guard p[0] <= maxMinutes, p[1] < 60 else { return nil }; total = p[0] * 60 + p[1]
        case 3:
            guard p[0] <= maxHours, p[1] < 60, p[2] < 60 else { return nil }
            total = p[0] * 3600 + p[1] * 60 + p[2]
        default: return nil
        }
        return total > 0 && total <= maxTargetSeconds ? total : nil
    }

    /// Titre de la carte de l'objectif quand l'épreuve n'a pas de nom : « 10 km vallonné », « Semi plat »,
    /// « Course 10 km », « Escaliers », « Renfo et combat ». Rien de propre à une course précise.
    var title: String {
        guard isRace else {
            let labels = GoalDiscipline.allCases.filter(disciplines.contains).map(\.label)
            guard let first = labels.first else { return "Objectif" }
            return Self.joined([first] + labels.dropFirst().map { $0.lowercased() })
        }
        let terrain = effectiveTerrain
        guard let distance else {
            return terrain.map { "Course " + $0.feminineLabel } ?? "Course"
        }
        var name = distance.label
        if distance == .other {
            guard let km else { return terrain.map { "Course " + $0.feminineLabel } ?? "Course" }
            name = km.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR"))) + " km"
        }
        if let terrain { return name + " " + terrain.masculineLabel }
        switch distance {
        case .half, .marathon: return name
        default: return "Course " + name
        }
    }

    /// Étiquette du parcours sur la carte de l'objectif (« ESCALIERS »), ou nil.
    var terrainTag: String? { effectiveTerrain.map { $0.label.uppercased() } }
}

/// Encadré « Ce que le coach en déduit ».
struct GoalDeduction: Equatable {
    /// Séances clés.
    var keys: [String]
    /// Disciplines du plan (seules proposées).
    var only: [String]
    /// Conseil de cocher une autre discipline (jamais ajoutée sans l'utilisateur).
    var advice: String?
    /// Fin du plan.
    var end: String?
}
