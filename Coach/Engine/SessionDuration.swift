// SessionDuration.swift — « Adapter » : faire tenir une séance dans 15, 30, 45 ou 60 min (#1).
// L'intensité suit la durée : raccourcir rend toujours la séance plus dure que prévu (décision du 12/12/2026) —
// 15 min = explosif, 30 = intense ; un jour facile (footing, sortie longue, semaine plus légère), 15 et 30 = intense.
// 45 = normal (la séance prévue ajustée), 60 = volume (plus long, jamais plus de temps en zone haute que prévu).
// Valeurs de départ décidées dans l'issue #1 : toute autre valeur se discute d'abord dans l'issue.
// Garde-fous : genou à ménager = ni sprint ni saut ; séance allégée par le coach, repos, douleur récente, fatigue
// ou risque de blessure = version calme seulement (45 min au plus), avec la raison affichée.
// Suite (#203) : jour facile raccourci à côté d'une séance dure ou clé, ou semaine sous 75 % de facile = version
// tonique (footing + accélérations) ; douleur récente : seule la zone gênée est ménagée ; renfo court en charge
// lourde (option) ; circuit intense tiré d'une liste au poids du corps quand la séance n'a que des charges.

import Foundation

/// Niveau d'une séance adaptée à une durée.
enum DurationLevel: String, Codable, Hashable {
    case explosive, intense, normal, volume
    /// Garde-fou (coach, douleur, risque) : reste calme quelle que soit la durée.
    case calm
    /// Jour facile raccourci qui ne doit pas fatiguer les jambes (#203) : footing et accélérations courtes.
    case tonic

    var label: String {
        switch self {
        case .explosive: return "Explosif"
        case .intense: return "Intense"
        case .normal: return "Normal"
        case .volume: return "Volume"
        case .calm: return "Calme"
        case .tonic: return "Tonique"
        }
    }
}

/// Ce que le coach sait du jour, pour choisir l'intensité de la séance adaptée.
struct DurationContext: Hashable {
    /// Genou à ménager : ni sprint ni saut.
    var kneeSpared = false
    /// Raison de rester calme (douleur récente, fatigue, risque de blessure) : nil = la séance peut être plus dure.
    var calmReason: String? = nil
    /// Semaine voulue plus légère par le plan (récupération, affûtage) : intense au plus, jamais explosif.
    var lighterWeek = false
    /// Course : plus longue sortie des 30 derniers jours (minutes). Allonger ne dépasse pas +10 % (#179).
    var longestRecentRunMinutes: Double? = nil
    /// Séance dure ou séance clé la veille ou le lendemain (#203) : un jour facile raccourci devient tonique.
    var hardNeighbor = false
    /// Temps de course des autres séances de la semaine (minutes), nil si inconnu (#203).
    var weekRunMinutes: Double? = nil
    /// Minutes dures des autres séances de la semaine (`IntervalPlanner.hardMinutes`) (#203).
    var weekHardMinutes: Double = 0
    /// Part dure permise (réglage « Garde-fous »).
    var hardShare = IntervalPlanner.maxHardShare
    /// Course ou compétition dans 3 jours ou moins (#203) : un jour facile raccourci devient tonique.
    var nearGoal = false
    /// Zones d'une douleur notée ces 14 derniers jours (#203) : seule la zone gênée est ménagée. Une douleur
    /// sans zone connue (« Autre ») passe par `calmReason`.
    var painZones: Set<BodyZone> = []
    /// Renfo court en charge lourde plutôt qu'en circuit (#203, au choix de l'utilisateur).
    var heavyStrength = false

    /// Zones à ménager : profil (genou) et douleur récente.
    var sparedZones: Set<BodyZone> { kneeSpared ? painZones.union([.knee]) : painZones }
}

/// Séance adaptée à une durée, avec ce qu'il faut afficher avant de valider.
struct DurationAdaptation: Hashable {
    var session: PlannedSession
    var level: DurationLevel
    /// Genou à ménager : version sans sprint ni saut.
    var noImpact: Bool
    var warmupMinutes: Int
    var cooldownMinutes: Int
    /// Durée estimée de toute la séance (échauffement et retour au calme compris).
    var estimatedMinutes: Int
    /// Bloc principal en une ligne (« 8 × (30 s vite · 30 s trot) »).
    var mainSummary: String
    /// Garde-fou appliqué, en une phrase (« Genou à ménager : sans saut ni sprint. »), sinon nil.
    var guardNote: String?
}

enum SessionDuration {
    /// Durées proposées dans « Adapter » (minutes).
    static let choices = [15, 30, 45, 60]

    static func label(_ minutes: Int) -> String { minutes == 60 ? "1 h" : "\(minutes) min" }

    /// Écart toléré entre la durée choisie et la durée estimée.
    static let tolerance = 0.10
    /// Allure de repère pour estimer une étape à la distance (6:00/km).
    static let referencePaceSecPerKm = 360.0

    /// Échauffement et retour au calme (minutes) pour chaque durée.
    static func frame(_ minutes: Int) -> (warm: Int, cool: Int) {
        switch minutes {
        case ...15: return (4, 3)
        case ...30: return (6, 4)
        case ...45: return (8, 5)
        default: return (10, 6)
        }
    }

    /// Niveau d'une durée, avant les garde-fous.
    static func level(minutes: Int) -> DurationLevel {
        switch minutes {
        case ...15: return .explosive
        case ...30: return .intense
        case ...45: return .normal
        default: return .volume
        }
    }

    /// Séance allégée, raccourcie ou rendue plus facile par le coach (« Allégée par le coach (…) »,
    /// « Raccourcie par le coach (…) », « Plus facile (…) », « Intervalles allégés… »), ou « Repos ».
    static func isCoachLightened(_ s: PlannedSession) -> Bool {
        if folded(s.title) == "repos" { return true }
        guard let note = s.coachNote.map(folded) else { return false }
        return lightenedNotePrefixes.contains { note.hasPrefix($0) }
    }
    static let lightenedNotePrefixes = ["allegee", "raccourcie", "plus facile", "seance facile", "version facile",
                                        "intervalles alleges"]

    /// Durée de la séance telle que prévue (minutes) : échauffement, retour au calme et bloc principal.
    static func baseMinutes(_ s: PlannedSession) -> Double {
        var seconds = mainSeconds(s)
        if let run = s.run {
            seconds += [run.warmup, run.cooldown].compactMap { $0 }.reduce(0.0) { $0 + stepSeconds($1) }
        }
        return seconds / 60
    }

    /// Plus court que prévu (au-delà de 15 %) : plus dur ; plus long : plus de volume ; sinon la séance prévue.
    static let sameLengthMargin = 0.15

    /// Séance prévue déjà dure (fractionné, escaliers, circuit, martial cross, renfo) : le format explosif est permis.
    static func isHardPlanned(_ s: PlannedSession) -> Bool {
        s.role == .quality || s.role == .strength
    }

    /// Niveau de `s` à `minutes`, garde-fous compris, avec la phrase à afficher.
    /// Raccourcir rend la séance plus dure (explosif à 15 min si elle est déjà dure, intense sinon) ;
    /// allonger ajoute du volume, jamais d'intensité (décision du propriétaire, 12/12/2026).
    static func level(_ s: PlannedSession, minutes: Int, context: DurationContext) -> (DurationLevel, String?) {
        if isCoachLightened(s) {
            return (.calm, "Séance allégée par le coach : elle reste calme, jamais plus longue que prévu.")
        }
        if let reason = context.calmReason { return (.calm, reason) }
        // Douleur récente sur une zone que la séance sollicite : calme ; ailleurs, seule la zone est ménagée.
        let pain = painLabel(context.painZones)
        // Un exercice prévu qui charge la zone compte aussi (Nordic, pont fessier : ischios, hanche).
        if !context.painZones.isEmpty, !s.stressedZones.isDisjoint(with: context.painZones.map(\.rawValue))
            || plannedExercises(s).contains(where: { !spares($0.name, zones: context.painZones) }) {
            return (.calm, "Douleur notée ces derniers jours (\(pain)) : la séance reste calme, jamais plus longue que prévu.")
        }
        let planned = baseMinutes(s)
        let chosen = Double(minutes)
        if chosen > planned * (1 + sameLengthMargin) { return (.volume, nil) }
        if chosen >= planned * (1 - sameLengthMargin) { return (.normal, nil) }
        let knee = context.kneeSpared ? "Genou à ménager : sans saut ni sprint." : nil
        var level = Self.level(minutes: minutes) == .explosive ? DurationLevel.explosive : .intense
        var reason: String?
        if level == .explosive, context.lighterWeek {
            level = .intense
            reason = "Semaine plus légère : intense, sans aller jusqu'à l'explosif."
        } else if level == .explosive, !context.painZones.isEmpty {
            level = .intense
            reason = "Douleur notée ces derniers jours (\(pain)) : zone ménagée, sans aller jusqu'à l'explosif."
        } else if !isHardPlanned(s) {
            level = .intense
            reason = "Séance facile prévue : plus courte, donc plus intense."
        }
        let note = [reason, knee].compactMap { $0 }.joined(separator: " ")
        return (level, note.isEmpty ? nil : note)
    }

    /// Douleurs des 14 derniers jours (#203) : zones connues à ménager, ou version calme partout si une zone n'est
    /// pas connue (« Autre »).
    static func painContext(_ zones: [String]) -> (zones: Set<BodyZone>, calmReason: String?) {
        guard !zones.isEmpty else { return ([], nil) }
        let known = zones.compactMap(BodyZone.init(rawValue:))
        guard known.count == zones.count else {
            return (Set(known), "Douleur notée ces derniers jours : la séance reste calme, jamais plus longue que prévu.")
        }
        return (Set(known), nil)
    }

    /// Voisinage de la séance dans le plan (#203) : séance dure ou clé la veille ou le lendemain, temps de course et
    /// minutes dures des autres séances de la semaine. `sessions` : le plan actuel (une voisine raccourcie en intense compte).
    static func weekContext(for slot: PlannedSession, sessions: [PlannedSession],
                            calendar: Calendar = .current) -> (hardNeighbor: Bool, runMinutes: Double?, hardMinutes: Double) {
        guard let day = slot.dayStart else { return (false, nil, 0) }
        let others = sessions.filter { $0.id != slot.id && folded($0.title) != "repos" }
        let cal = calendar
        let neighbors = [-1, 1].compactMap { calendar.date(byAdding: .day, value: $0, to: day) }
        let hardNeighbor = others.contains { s in
            guard let d = s.dayStart, neighbors.contains(where: { calendar.isDate($0, inSameDayAs: d) }) else { return false }
            // Un renfo du haut du corps ne fatigue pas les jambes : seules les séances clés ou dures qui chargent
            // les jambes comptent.
            return s.isKey || s.tiresLegs
        }
        let monday = PlanWeeks.start(of: day, calendar: cal)
        let end = cal.date(byAdding: .day, value: 7, to: monday) ?? monday.addingTimeInterval(7 * 86_400)
        let week = others.filter { s in s.dayStart.map { $0 >= monday && $0 < end } ?? false }
        let run = week.filter { $0.type == .run }.reduce(0) { $0 + LoadPlanner.minutes(of: $1) }
        let hard = week.reduce(0) { $0 + IntervalPlanner.hardMinutes(of: $1) }
        return (hardNeighbor, run, hard)
    }

    /// « épaule, poignet » : zones de la douleur récente, dans un ordre stable.
    static func painLabel(_ zones: Set<BodyZone>) -> String {
        zones.sorted { $0.rawValue < $1.rawValue }.map { $0.label.lowercased() }.joined(separator: ", ")
    }

    /// Jour facile raccourci qui deviendrait intense (#203) : version tonique si la veille ou le lendemain porte une
    /// séance dure ou clé, ou si la semaine passerait sous 75 % de facile avec la version intense `intense`.
    static func tonicReason(intense: PlannedSession, context: DurationContext) -> String? {
        if context.nearGoal {
            return "Ta course est dans quelques jours : version tonique, qui ne fatigue pas les jambes."
        }
        if context.hardNeighbor {
            return "Séance dure ou clé la veille ou le lendemain : version tonique, qui ne fatigue pas les jambes."
        }
        if let others = context.weekRunMinutes {
            let total = others + LoadPlanner.minutes(of: intense)
            let hard = context.weekHardMinutes + IntervalPlanner.hardMinutes(of: intense)
            if total > 0, hard > total * context.hardShare {
                return "Semaine sous \(Int(((1 - context.hardShare) * 100).rounded())) % de facile : version tonique, qui ne fatigue pas les jambes."
            }
        }
        return nil
    }

    /// Durée choisie la plus proche de `minutes` (pour présélectionner la durée prévue).
    static func nearestChoice(_ minutes: Int) -> Int {
        choices.min { abs($0 - minutes) < abs($1 - minutes) } ?? 45
    }

    /// La durée a un sens : pas un cours collectif (son contenu est celui du cours) ni une séance vide.
    static func canAdapt(_ s: PlannedSession) -> Bool {
        if let circuit = s.circuit {
            return !(circuit.exercises.count == 1 && folded(circuit.exercises[0].name).hasPrefix("cours "))
                && !circuit.exercises.isEmpty
        }
        if let run = s.run { return !run.blocks.isEmpty }
        if let strength = s.strength { return !strength.exercises.isEmpty }
        return false
    }

    /// Séance de récupération : footing de récupération, ou course sans aucune étape au-dessus de la zone 2.
    static func isRecovery(_ s: PlannedSession) -> Bool {
        guard s.type == .run, let run = s.run, !s.isStairs, !s.isHillsOrStairs, !s.isHills else { return false }
        if folded(s.title).contains("recup") { return true }
        let steps = run.blocks.flatMap(\.steps)
        let hasIntervals = steps.contains { $0.purpose == "recovery" }
        let hard = steps.contains { step in
            guard let alert = step.alert else { return false }
            return alert.type == "pace" || (alert.zone ?? 0) >= 3
        }
        return !hasIntervals && !hard && folded(s.title).contains(anyOf: ["footing", "endurance", "facile", "easy"])
    }

    // MARK: Adapter

    /// Durée maximale d'une version calme.
    static let calmCapMinutes = 45

    static func adapt(_ s: PlannedSession, to minutes: Int, kneeSpared: Bool) -> DurationAdaptation? {
        adapt(s, to: minutes, context: DurationContext(kneeSpared: kneeSpared))
    }

    /// Séance `s` adaptée à `minutes`. nil si la durée n'a pas de sens pour cette séance (cours collectif).
    static func adapt(_ s: PlannedSession, to minutes: Int, context: DurationContext) -> DurationAdaptation? {
        guard canAdapt(s) else { return nil }
        var s = s
        s = CircuitPlanner.withoutAdvice(s)
        s.notes = withoutHeader(s.notes)
        var (level, levelNote) = Self.level(s, minutes: minutes, context: context)
        var guardNote = levelNote
        let spared = context.sparedZones
        let knee = spared.contains(.knee)
        let planned = Int(baseMinutes(s).rounded())
        var effective = minutes
        // Version calme : 45 min au plus, jamais plus longue que prévu.
        if level == .calm { effective = max(15, min(minutes, calmCapMinutes, planned)) }
        // 3 jours ou moins avant une course : jamais plus long que prévu (#203).
        if context.nearGoal, effective > planned {
            effective = planned
            guardNote = "Ta course est dans quelques jours : pas plus long que prévu."
        }
        // Course allongée : pas plus de +10 % de la plus longue sortie des 30 derniers jours (#179).
        if s.type == .run, !s.isStairs, !s.isHillsOrStairs, effective > planned,
           let longest = context.longestRecentRunMinutes {
            let cap = max(planned, Int((longest * 1.1).rounded(.down)))
            if cap < effective {
                effective = cap
                guardNote = [guardNote, "Pas plus de 10 % au-dessus de ta plus longue sortie récente : \(cap) min."]
                    .compactMap { $0 }.joined(separator: " ")
            }
        }
        var (warm, cool) = frame(effective)
        // 45 min : échauffement et retour au calme du plan quand il en a (course).
        if level == .normal, let run = s.run, let w = run.warmup, let c = run.cooldown {
            warm = Int((stepSeconds(w) / 60).rounded())
            cool = Int((stepSeconds(c) / 60).rounded())
            if warm + cool > effective / 2 { (warm, cool) = frame(effective) }
        }
        // Course facile (version calme, ou footing et sortie longue à durée proche ou plus longue) : cadre d'une
        // course facile (#178), échauffement et retour au calme sans alerte, pris dans la durée choisie.
        let easyRun = s.run != nil && (level == .calm || ((level == .normal || level == .volume) && !isHardPlanned(s)))
        if easyRun {
            let frame = RunWorkout.easyFrame(totalMinutes: Double(effective))
            (warm, cool) = (Int(frame.warm), Int(frame.cool))
        }
        let mainSec = Double((effective - warm - cool) * 60)
        var out = s
        out.targetMinutes = effective
        let summary: String
        if let run = s.run {
            var main: [RunBlock] = []
            if easyRun {
                out.run = RunWorkout.easy(totalMinutes: Double(effective)) { body in
                    main = runMain(s, run: run, level: level, mainSec: body * 60, knee: knee)
                    return main
                }
                out.run?.location = run.location
            } else {
                main = runMain(s, run: run, level: level, mainSec: mainSec, knee: knee)
                // Jour facile raccourci : tonique plutôt qu'intense à côté d'une séance dure, ou semaine trop dure (#203).
                if level == .explosive || level == .intense, !isHardPlanned(s) {
                    var probe = out
                    probe.run = RunWorkout(location: run.location, warmup: timeStep(Double(warm * 60), zone: nil, purpose: nil),
                                           blocks: main, cooldown: timeStep(Double(cool * 60), zone: nil, purpose: nil))
                    if let why = tonicReason(intense: probe, context: context) {
                        level = .tonic
                        guardNote = [why, knee ? "Genou à ménager : sans accélérations." : nil].compactMap { $0 }
                            .joined(separator: " ")
                        main = tonicMain(s, mainSec: mainSec, knee: knee)
                    }
                }
                // Échauffement et retour au calme sans alerte de zone FC (#178), comme les séances de qualité.
                let keepPlanFrame = level == .normal && run.warmup != nil && run.cooldown != nil
                out.run = RunWorkout(location: run.location,
                                     warmup: withoutAlert(keepPlanFrame ? run.warmup : timeStep(Double(warm * 60), zone: nil, purpose: nil)),
                                     blocks: main,
                                     cooldown: withoutAlert(keepPlanFrame ? run.cooldown : timeStep(Double(cool * 60), zone: nil, purpose: nil)))
            }
            summary = runSummary(main, fast: level == .explosive || level == .intense || level == .tonic, tonic: level == .tonic)
        } else if let circuit = s.circuit {
            let base = level == .calm ? calmCircuit(circuit, spared: spared) : circuit
            out.circuit = circuitMain(base.exercises, base: base, level: level, mainSec: mainSec,
                                      knee: knee, spared: spared, martial: s.isMartial)
            out.notes = framedNotes(s.notes, warm: warm, cool: cool)
            summary = circuitSummary(out.circuit!)
        } else if let strength = s.strength {
            let short = level == .explosive || level == .intense
            if short, context.heavyStrength,
               let heavy = heavyMain(mainExercises(s), mainSec: mainSec, spared: spared) {
                // Renfo court en charge lourde (au choix) : les deux exercices principaux, peu de répétitions.
                out.strength = StrengthWorkout(exercises: heavy)
                out.renfo = nil
                summary = "\(heavy.count) exercices · \(heavy.map { $0.sets ?? 1 }.reduce(0, +)) séries lourdes"
            } else if short {
                // Renfo court : en circuit (tabata ou 40 s / 20 s), plus de séries longues.
                out.type = .circuit
                out.strength = nil
                out.renfo = nil
                out.circuit = circuitMain(mainExercises(s), base: nil, level: level, mainSec: mainSec,
                                          knee: knee, spared: spared, martial: false)
                summary = circuitSummary(out.circuit!)
            } else if let ctx = s.renfo?.context?.sparing(spared),
                      let renfo = RenfoBuilder(context: ctx, length: level == .calm ? .calm : RenfoLength.forMinutes(effective))?.build() {
                // Renfo en trois parties (#219) : la même séance, à la longueur qui tient dans la durée choisie.
                out.renfo = renfo
                out.strength = renfo.flattened
                // Son échauffement et son retour au calme sont déjà dans la séance : pas un deuxième cadre.
                warm = Int((Double(RenfoDuration.moves(renfo.warmup)) / 60).rounded())
                cool = Int((Double(RenfoDuration.moves(renfo.cooldown)) / 60).rounded())
                summary = "Séance \(renfo.length.label.lowercased()) · \(RenfoDuration.minutes(renfo)) min"
            } else {
                let planned = mainExercises(s)
                let list = level == .calm ? calmExercises(planned, spared: spared) : planned
                out.renfo = nil
                out.strength = StrengthWorkout(exercises: fitSets(list, mainSec: mainSec,
                                                                  extraSets: level == .calm ? 0 : 1, spared: spared))
                summary = "\(out.strength!.exercises.count) exercices · \(out.strength!.exercises.map { $0.sets ?? 1 }.reduce(0, +)) séries"
            }
            out.notes = out.renfo == nil ? framedNotes(s.notes, warm: warm, cool: cool) : s.notes
        } else {
            return nil
        }
        out.title = title(s, minutes: effective, level: level)
        let header = adaptedPrefix + "\(effective) min : \(level.label.lowercased()).**"
            + (Self.losesWork(from: s, to: out) ? " " + lessWorkText : "")
            + (guardNote.map { " " + $0 } ?? "")
        out.notes = [header, out.notes].compactMap { $0 }.joined(separator: "\n")
        let frameSec = out.renfo == nil ? Double((warm + cool) * 60) : 0
        let total = Int((frameSec + mainSeconds(out)) / 60 + 0.5)
        return DurationAdaptation(session: out, level: level,
                                  noImpact: knee && (level == .explosive || level == .intense || level == .tonic),
                                  warmupMinutes: warm, cooldownMinutes: cool,
                                  estimatedMinutes: total, mainSummary: summary, guardNote: guardNote)
    }

    /// Séance dont l'utilisateur a choisi la durée (ligne « Adaptée à … » dans les consignes).
    static func isAdapted(_ s: PlannedSession) -> Bool {
        s.notes?.split(separator: "\n").contains { $0.hasPrefix(adaptedPrefix) } ?? false
    }
    static let adaptedPrefix = "**Adaptée à "

    /// Dit dans les consignes, et relu par `isShortened`.
    static let lessWorkText = "Moins de répétitions que prévu."

    /// Course sans le footing ajouté à la fin par `fitRun` pour remplir la durée : lui ne compte pas comme un effort
    /// d'intervalles (sinon 10 min de fractionné et 29 min de footing se liraient « 39 min d'effort »).
    static func withoutFiller(_ s: PlannedSession) -> PlannedSession {
        guard let run = s.run, run.blocks.count > 1, let last = run.blocks.last, last.iterations <= 1, last.steps.count == 1,
              last.steps[0].purpose == "work", last.steps[0].alert?.type == "hrZone", last.steps[0].alert?.zone == 2 else { return s }
        var out = s
        out.run?.blocks.removeLast()
        return out
    }

    /// Course dont l'adaptation a retiré du temps d'effort (répétitions en moins).
    private static func losesWork(from s: PlannedSession, to out: PlannedSession) -> Bool {
        // Montées libres ou à la distance : le temps d'effort est inconnu, les répétitions se comparent.
        func reps(_ s: PlannedSession) -> Int { s.run?.blocks.reduce(0) { $0 + max(1, $1.iterations) } ?? 0 }
        let a = withoutFiller(s), b = withoutFiller(out)
        // Un footing raccourci n'a pas de répétitions à perdre.
        guard s.run != nil, IntervalFamily.of(a) != nil || reps(a) > 1 else { return false }
        if reps(b) < reps(a) { return true }
        guard let before = IntervalPlanner.workMinutes(of: a), before > 0 else { return false }
        return (IntervalPlanner.workMinutes(of: b) ?? 0) < before - 0.01
    }

    /// Séance adaptée qui n'a plus tout le travail prévu : format court, calme ou tonique, ou des répétitions en moins.
    /// Adaptée à une durée proche ou plus longue avec toutes ses répétitions, elle compte comme la séance prévue.
    static func isShortened(_ s: PlannedSession) -> Bool {
        let full: [DurationLevel] = [.normal, .volume]
        return s.notes?.split(separator: "\n").contains { line in
            line.hasPrefix(adaptedPrefix)
                && (line.contains(lessWorkText) || !full.contains { line.contains(" : \($0.label.lowercased()).**") })
        } ?? false
    }

    /// Version tonique (#203) : en-tête « Adaptée à … min : tonique. ».
    static func isTonic(_ s: PlannedSession) -> Bool {
        s.notes?.split(separator: "\n").contains { $0.hasPrefix(adaptedPrefix) && $0.contains(" : tonique.**") } ?? false
    }

    /// Mots en plus des filtres du renfo pour une douleur récente (#203) : la hanche et les ischios travaillent aussi
    /// au pont fessier et au hip thrust, les ischios au soulevé de terre et au good morning.
    private static let punches = ["jab", "crochet", "uppercut", "enchainement libre", "sac de frappe", "shadow"]
    static let painExtraWords: [BodyZone: [String]] = [
        .hip: ["pont fessier", "hip thrust", "swing", "releves de jambes", "genoux au sac", "coups de pied"],
        .hamstring: ["nordic", "pont fessier", "hip thrust", "souleve de terre", "good morning", "swing"],
        .back: ["swing", "releves de jambes"],
        // Épaule ou poignet douloureux : ni appui sur les bras, ni frappe des poings (les coups de pied et de genou restent).
        .shoulder: ["pompe", "burpee", "mountain", "traction", "developpe", "sprawl"] + punches, .wrist: punches,
        .calf: ["mollet"], .ankle: ["mollet"], .shin: ["mollet"], .foot: ["mollet"],
    ]

    /// Exercice permis avec ces zones à ménager : filtres du renfo, plus `painExtraWords`.
    static func spares(_ name: String, zones: Set<BodyZone>) -> Bool {
        guard RenfoBuilder.allowed(name, sparing: zones) else { return false }
        let n = folded(name)
        return !zones.contains { zone in (painExtraWords[zone] ?? []).contains { n.contains($0) } }
    }

    /// Version calme avec une zone à ménager (#203) : ni l'exercice qui la charge, ni aucun explosif. Il en reste
    /// moins de deux : du gainage doux, permis avec ces zones. Sans zone à ménager, la séance prévue sans ses explosifs.
    static func calmExercises(_ list: [Exercise], spared: Set<BodyZone>) -> [Exercise] {
        if spared.isEmpty, list.allSatisfy({ SessionBuilder.isExplosive($0.name) }) { return list }
        func ok(_ e: Exercise) -> Bool { spares(e.name, zones: spared) && !SessionBuilder.isExplosive(e.name) }
        var kept = list.filter(ok).map { e in
            var e = e
            e.perRound = e.perRound.map { $0.filter(ok) }.flatMap { $0.isEmpty ? nil : $0 }
            return e
        }
        guard !spared.isEmpty else { return kept }
        for name in calmMoves where kept.count < 2 && !kept.contains(where: { folded($0.name) == folded(name) }) {
            let e = Exercise(name: name, sets: 2, durationSec: 20, restSec: 40)
            if ok(e) { kept.append(e) }
        }
        return kept
    }
    static let calmMoves = ["Dead bug", "Gainage planche", "Gainage latéral"]

    private static func calmCircuit(_ c: CircuitWorkout, spared: Set<BodyZone>) -> CircuitWorkout {
        var c = c
        let ids = Set(c.exercises.map(\.name))
        c.exercises = calmExercises(c.exercises, spared: spared).map { ids.contains($0.name) ? $0 : timed($0) }
        return c
    }

    /// Exercices prévus (renfo, circuit et contenu par tour).
    static func plannedExercises(_ s: PlannedSession) -> [Exercise] {
        let list = (s.strength?.exercises ?? []) + (s.circuit?.exercises ?? [])
        return list + list.flatMap { $0.perRound ?? [] }
    }

    /// Consignes sans la ligne « Adaptée à … » d'une adaptation précédente (elles ne s'empilent pas).
    static func withoutHeader(_ notes: String?) -> String? {
        guard let notes else { return nil }
        let kept = notes.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.hasPrefix(adaptedPrefix) }
            .joined(separator: "\n")
        return kept.isEmpty ? nil : kept
    }

    /// Titre de la séance adaptée, lisible aussi sur la montre (« Course · 15 min explosif »).
    /// 45 et 60 min gardent le titre prévu : le contenu reste celui de la séance.
    static func title(_ s: PlannedSession, minutes: Int, level: DurationLevel) -> String {
        switch level {
        case .normal, .volume:
            return "\(s.title) · \(minutes) min"
        case .explosive, .intense, .calm, .tonic:
            let kind: String
            if s.isMartial { kind = "Martial cross" }
            else if s.isHillsOrStairs { kind = "Côtes ou escaliers" }
            else if s.isStairs { kind = "Escaliers" }
            else if s.isHills { kind = "Côtes" }
            else if s.type == .run { kind = "Course" }
            else { kind = "Renfo" }
            return "\(kind) · \(minutes) min \(level.label.lowercased())"
        }
    }

    // MARK: Course et escaliers

    private static func runMain(_ s: PlannedSession, run: RunWorkout, level: DurationLevel, mainSec: Double,
                                knee: Bool) -> [RunBlock] {
        let stairs = s.isStairs || s.isHillsOrStairs || s.isHills
        switch level {
        case .calm:
            // Version calme : endurance facile (zone 1 si la séance prévue est déjà une récupération).
            return [RunBlock(iterations: 1, steps: [timeStep(mainSec, zone: isRecovery(s) ? 1 : 2, purpose: "work")])]
        case .explosive, .intense:
            // Escaliers dont la montée n'est pas au temps (libre, à la distance) : la montée du plan, plus vite,
            // moins de répétitions, descente en marchant.
            if stairs, let climb = planClimb(run), climb.goal.seconds == nil {
                return climbs(climb, mainSec: mainSec, level: level, knee: knee)
            }
            let maxWork = level == .explosive ? explosiveWorkCap : intenseWorkCap
            if level == .explosive {
                // Efforts courts guidés à la sensation (le cœur n'a pas le temps de monter) ; genou à ménager :
                // pas de sprint, efforts un peu plus longs en zone 4.
                if stairs { return interval(work: 45, zone: knee ? 4 : nil, recovery: 45, mainSec: mainSec, maxWork: maxWork) }
                return knee ? interval(work: 40, zone: 4, recovery: 40, mainSec: mainSec, maxWork: maxWork)
                            : interval(work: 30, zone: nil, recovery: 30, mainSec: mainSec, maxWork: maxWork)
            }
            return stairs ? interval(work: 75, zone: 4, recovery: 75, mainSec: mainSec, maxWork: maxWork)
                          : interval(work: 120, zone: 4, recovery: 90, mainSec: mainSec, maxWork: maxWork)
        case .normal, .volume:
            return fitRun(run.blocks, mainSec: mainSec)
        case .tonic:
            return tonicMain(s, mainSec: mainSec, knee: knee)
        }
    }

    /// Version tonique (#203) : 6 accélérations de 20 s (1 min de trot entre deux), sur la moitié du bloc principal
    /// au plus ; genou à ménager : aucune.
    static let tonicStrides = 6
    static let tonicStrideSec = 20.0
    static let tonicStrideRecoverySec = 60.0

    /// Footing (zone 2, zone 1 pour une récupération) puis accélérations courtes : ne fatigue pas les jambes.
    private static func tonicMain(_ s: PlannedSession, mainSec: Double, knee: Bool) -> [RunBlock] {
        let each = tonicStrideSec + tonicStrideRecoverySec
        let reps = knee ? 0 : min(tonicStrides, Int(mainSec / 2 / each))
        var blocks = [RunBlock(iterations: 1, steps: [timeStep(mainSec - Double(reps) * each,
                                                              zone: isRecovery(s) ? 1 : 2, purpose: "work")])]
        if reps > 0 {
            blocks.append(RunBlock(iterations: reps, steps: [timeStep(tonicStrideSec, zone: nil, purpose: "work"),
                                                             timeStep(tonicStrideRecoverySec, zone: 1, purpose: "recovery")]))
        }
        return blocks
    }

    /// Temps d'effort au plus dans le bloc principal : ~8 min en explosif, 20 min en intense ; le reste en zone 2.
    static let explosiveWorkCap = 480.0
    static let intenseWorkCap = 1200.0

    /// N × (effort · récupération) qui tient dans `mainSec`, avec `maxWork` d'effort au plus ; le temps qui
    /// reste (3 min et plus) en endurance zone 2. `zone` nil : effort à la sensation (« vite »).
    private static func interval(work: Double, zone: Int?, recovery: Double, mainSec: Double,
                                 maxWork: Double) -> [RunBlock] {
        let reps = max(1, min(Int(mainSec / (work + recovery)), Int(maxWork / work)))
        var blocks = [RunBlock(iterations: reps, steps: [timeStep(work, zone: zone, purpose: "work"),
                                                         timeStep(recovery, zone: 1, purpose: "recovery")])]
        let rest = mainSec - Double(reps) * (work + recovery)
        if rest >= 180 { blocks.append(RunBlock(iterations: 1, steps: [timeStep(rest, zone: 2, purpose: "work")])) }
        return blocks
    }

    /// Montée d'escaliers du plan (première étape d'effort d'un bloc répété).
    private static func planClimb(_ run: RunWorkout) -> RunStep? {
        run.blocks.first { $0.iterations > 1 }?.steps.first { $0.purpose == "work" }
    }

    /// Montées du plan, plus rapides (sans alerte en explosif), descente en marchant, autant que le temps le
    /// permet (effort plafonné comme pour la course).
    private static func climbs(_ climb: RunStep, mainSec: Double, level: DurationLevel, knee: Bool) -> [RunBlock] {
        var up = climb
        up.alert = level == .explosive && !knee ? nil : StepAlert(type: "hrZone", zone: 4)
        let down = RunStep(purpose: "recovery", goal: StepGoal(type: "open", value: nil, unit: nil), alert: nil)
        let each = stepSeconds(up) + stepSeconds(down)
        let cap = level == .explosive ? explosiveWorkCap : intenseWorkCap
        let reps = max(1, min(Int(mainSec / each), Int(cap / max(1, stepSeconds(up)))))
        return [RunBlock(iterations: reps, steps: [up, down])]
    }

    /// Séance prévue ajustée : moins de répétitions si elle est trop longue, et de l'endurance (zone 2) pour
    /// remplir si elle est trop courte. Jamais plus de temps en zone haute que la séance prévue (45 et 60 min).
    /// Les étapes à la distance ou « libres » (montées d'escaliers) ne changent que par répétitions.
    static func fitRun(_ blocks: [RunBlock], mainSec: Double) -> [RunBlock] {
        var blocks = blocks.filter { !$0.steps.isEmpty }
        guard !blocks.isEmpty else {
            return [RunBlock(iterations: 1, steps: [timeStep(mainSec, zone: 2, purpose: "work")])]
        }
        // Une seule étape continue au temps (footing, sortie longue) : même effort, à la durée voulue,
        // sauf si elle est dure (zone 3 et plus) : on la raccourcit au besoin, sans l'allonger.
        if blocks.count == 1, blocks[0].iterations <= 1, blocks[0].steps.count == 1,
           blocks[0].steps[0].goal.seconds != nil {
            let step = blocks[0].steps[0]
            let hard = (step.alert?.zone ?? 0) >= 3 || step.alert?.type == "pace"
            let length = hard ? min(mainSec, stepSeconds(step)) : mainSec
            var result = [RunBlock(iterations: 1, steps: [RunStep(purpose: step.purpose ?? "work",
                                                                  goal: timeGoal(length), alert: step.alert)])]
            if mainSec - length >= 180 {
                result.append(RunBlock(iterations: 1, steps: [timeStep(mainSec - length, zone: 2, purpose: "work")]))
            }
            return result
        }
        func total(_ b: [RunBlock]) -> Double { b.reduce(0) { $0 + blockSeconds($1) } }
        // Trop long : on retire une répétition au bloc qui en a le plus, jusqu'à tenir.
        while total(blocks) > mainSec * (1 + tolerance),
              let i = blocks.indices.filter({ blocks[$0].iterations > 1 })
                  .max(by: { blocks[$0].iterations < blocks[$1].iterations }) {
            blocks[i].iterations -= 1
        }
        // Toujours trop long (une seule répétition partout) : les étapes au temps raccourcies d'autant.
        let long = total(blocks)
        if long > mainSec * (1 + tolerance) {
            var fixed = 0.0
            for b in blocks {
                for step in b.steps where step.goal.seconds == nil {
                    fixed += stepSeconds(step) * Double(max(1, b.iterations))
                }
            }
            let timed = long - fixed
            if timed > 0 {
                let factor = max(0.2, (mainSec - fixed) / timed)
                blocks = blocks.map { b in
                    var b = b
                    b.steps = b.steps.map { step in
                        guard let sec = step.goal.seconds else { return step }
                        var step = step
                        step.goal = timeGoal(sec * factor)
                        return step
                    }
                    return b
                }
            }
        }
        // Trop court : endurance (zone 2) pour remplir, à partir de 3 min.
        let missing = mainSec - total(blocks)
        if missing >= 180 {
            blocks.append(RunBlock(iterations: 1, steps: [timeStep(missing, zone: 2, purpose: "work")]))
        }
        return blocks
    }

    /// `fast` : une étape d'effort sans alerte se lit « vite » (format court, guidé à la sensation).
    private static func runSummary(_ blocks: [RunBlock], fast: Bool, tonic: Bool = false) -> String {
        blocks.map { b in
            let steps = b.steps.map { step in
                let label = step.goal.seconds.map(durationLabel) ?? step.goal.label
                if step.purpose == "recovery" { return "\(label) trot" }
                return label + (tonic && step.alert == nil ? " en accélérant sans sprinter" : zoneLabel(step.alert, fast: fast))
            }.joined(separator: " · ")
            return b.iterations > 1 ? "\(b.iterations) × (\(steps))" : steps
        }.joined(separator: " + ")
    }

    private static func zoneLabel(_ alert: StepAlert?, fast: Bool) -> String {
        guard let alert else { return fast ? " vite" : "" }
        guard alert.type == "hrZone", let zone = alert.zone else { return "" }
        return zone >= 5 ? " vite" : " zone \(zone)"
    }

    // MARK: Circuit et renfo

    /// Explosif : 8 tours de 20 s / 10 s sur 2 exercices (deux tabatas mêlés, ~8 min).
    /// Intense : tous les exercices en 40 s / 20 s, autant de tours que le temps le permet ; en martial cross,
    /// le circuit prévu avec des tours en moins (variantes par tour gardées).
    /// Normal, volume : le circuit prévu, avec plus ou moins de tours. Calme : jamais plus de tours que prévu.
    /// Formats courts : ni charge lourde, ni plus d'un exercice explosif.
    private static func circuitMain(_ exercises: [Exercise], base: CircuitWorkout?, level: DurationLevel,
                                    mainSec: Double, knee: Bool, spared: Set<BodyZone>, martial: Bool) -> CircuitWorkout {
        switch level {
        case .explosive:
            let picks = explosivePicks(exercises, knee: knee, martial: martial)
            var c = CircuitWorkout(rounds: 8, workSec: 20, restSec: 10, roundRestSec: 10, prepareSec: 10,
                                   exercises: picks)
            fitRounds(&c, mainSec: mainSec, range: 4...8)
            return c
        case .intense:
            if martial, var c = base {
                if knee {
                    c.exercises = c.exercises.filter { !SessionBuilder.isKneeLoading($0.name) }
                    if c.exercises.isEmpty { c.exercises = noImpactMoves(martial: true) }
                }
                fitRounds(&c, mainSec: mainSec, range: 1...max(1, c.rounds))
                return c
            }
            var list = (knee ? exercises.filter { !SessionBuilder.isKneeLoading($0.name) } : exercises)
                .filter { $0.weightKg == nil && spares($0.name, zones: spared) }
            var explosiveSeen = false
            list = list.filter { e in
                guard SessionBuilder.isExplosive(e.name) else { return true }
                defer { explosiveSeen = true }
                return !explosiveSeen && !knee
            }
            // Que des exercices avec charge : une liste au poids du corps, plus variée que deux exercices (#203).
            let moves = list.isEmpty && !martial
                ? bodyweightMoves(count: min(bodyweightMax, max(bodyweightMin, exercises.count)), knee: knee, spared: spared)
                : list
            var c = CircuitWorkout(rounds: 1, workSec: 40, restSec: 20, roundRestSec: 30, prepareSec: 10,
                                   exercises: (moves.isEmpty ? noImpactMoves(martial: martial) : moves).map(timed))
            fitRounds(&c, mainSec: min(mainSec, intenseWorkCap * 1.5), range: 1...8)
            return c
        case .normal, .volume, .calm, .tonic:
            // Jamais plus d'un tour de plus que prévu (comme une série de plus en renfo) ; calme : pas de tour en plus.
            var c = base ?? CircuitWorkout(rounds: 1, workSec: 40, restSec: 20, roundRestSec: 30, prepareSec: 10,
                                           exercises: exercises.map(timed))
            fitRounds(&c, mainSec: mainSec, range: 1...max(1, c.rounds + (level == .calm ? 0 : 1)))
            return c
        }
    }

    /// Le plus de tours possible dans `mainSec` (au moins le bas de `range`).
    private static func fitRounds(_ c: inout CircuitWorkout, mainSec: Double, range: ClosedRange<Int>) {
        c.rounds = range.lowerBound
        for rounds in range.reversed() {
            c.rounds = rounds
            if Double(c.workoutSeconds) <= mainSec * (1 + tolerance) { break }
        }
    }

    /// Deux exercices pour le format explosif, sans charge lourde. Martial cross : le sac de frappe d'abord.
    /// Ailleurs : un exercice de la séance et un seul explosif (celui de la séance, sinon des burpees).
    /// Genou à ménager : rien qui charge le genou (ni saut, ni fente, ni coup de genou ou de pied).
    private static func explosivePicks(_ exercises: [Exercise], knee: Bool, martial: Bool) -> [Exercise] {
        var seen = Set<String>()
        var all: [Exercise] = []
        for e in exercises {
            for candidate in [e] + (e.perRound ?? []) where seen.insert(candidate.name).inserted {
                if candidate.weightKg != nil { continue }
                if knee && SessionBuilder.isKneeLoading(candidate.name) { continue }
                all.append(candidate)
            }
        }
        var explosive: Exercise? = all.first { SessionBuilder.isExplosive($0.name) }
        if explosive == nil && !knee { explosive = Exercise(name: burpeesName) }
        let calm: [Exercise] = all.filter { !SessionBuilder.isExplosive($0.name) }
        var ordered: [Exercise] = []
        if martial {
            ordered += calm.filter { Bodyweight.isBagExercise($0) }
            if let explosive { ordered.append(explosive) }
            ordered += calm
        } else {
            if let first = calm.first { ordered.append(first) }
            if let explosive { ordered.append(explosive) }
            ordered += calm.dropFirst()
        }
        var picks: [Exercise] = []
        for e in ordered where picks.count < 2 && !picks.contains(where: { $0.name == e.name }) {
            picks.append(e)
        }
        var names = Set(picks.map(\.name))
        for e in noImpactMoves(martial: martial) where picks.count < 2 && names.insert(e.name).inserted {
            picks.append(e)
        }
        return picks.map(timed)
    }

    /// Exercice explosif ajouté quand la séance n'en a pas (décision du propriétaire, 12/12/2026).
    static let burpeesName = "Burpees"

    /// Circuit intense d'une séance qui n'a que des exercices avec charge (#203) : exercices au poids du corps, dans
    /// cet ordre, un seul explosif (aucun si genou à ménager), rien qui charge une zone à ménager et, si une zone des
    /// jambes est à ménager, aucun exercice de jambes ni explosif.
    static let bodyweightCircuit = ["Squat au poids du corps", "Pompes", "Fentes alternées", "Mountain climbers",
                                    "Gainage planche", "Pont fessier", "Superman", "Gainage latéral"]
    /// Autant d'exercices que la séance prévue, entre 4 et 6.
    static let bodyweightMin = 4
    static let bodyweightMax = 6
    static let legZones: Set<BodyZone> = [.knee, .ankle, .calf, .foot, .hip, .hamstring, .shin]

    static func bodyweightMoves(count: Int, knee: Bool, spared: Set<BodyZone>) -> [Exercise] {
        let legs = !spared.isDisjoint(with: legZones)
        var explosiveSeen = false
        let names = bodyweightCircuit.filter { name in
            if knee && SessionBuilder.isKneeLoading(name) { return false }
            if !spares(name, zones: spared) { return false }
            if legs, SessionBuilder.isExplosive(name) || ReplacementPlanner.legWords.contains(where: { folded(name).contains($0) }) {
                return false
            }
            guard SessionBuilder.isExplosive(name) else { return true }
            defer { explosiveSeen = true }
            return !explosiveSeen && !knee
        }
        return names.prefix(count).map { timed(Exercise(name: $0)) }
    }

    /// Renfo court en charge lourde (#203) : les deux exercices principaux (avec charge d'abord, dans l'ordre du
    /// plan ; ni gainage au temps, ni explosif, rien qui charge une zone à ménager), 3 séries si elles tiennent,
    /// sinon 2, de 3 à 6 répétitions, au moins 2 min de repos. La charge du plan est gardée, jamais augmentée.
    static let heavySets = 2...3
    static let heavyReps = 3...6
    static let heavyRestSec = 120

    static func heavyMain(_ exercises: [Exercise], mainSec: Double, spared: Set<BodyZone>) -> [Exercise]? {
        let fit = exercises.filter { e in
            e.durationSec == nil && !SessionBuilder.isExplosive(e.name) && spares(e.name, zones: spared)
        }
        let picks = Array((fit.filter { $0.weightKg != nil } + fit.filter { $0.weightKg == nil }).prefix(2))
        guard !picks.isEmpty else { return nil }
        func make(_ sets: Int) -> [Exercise] {
            picks.map { e in
                var e = e
                e.sets = sets
                e.reps = min(heavyReps.upperBound, max(heavyReps.lowerBound, e.reps ?? heavyReps.upperBound))
                e.restSec = max(e.restSec ?? 0, heavyRestSec)
                e.durationSec = nil
                e.perRound = nil
                return e
            }
        }
        let most = make(heavySets.upperBound)
        return setsSeconds(most) <= mainSec * (1 + tolerance) ? most : make(heavySets.lowerBound)
    }

    /// Exercices sans impact quand la séance n'en a pas assez.
    private static func noImpactMoves(martial: Bool) -> [Exercise] {
        [Exercise(name: martial ? "Shadow boxing rapide" : "Squat au poids du corps"),
         Exercise(name: "Gainage planche")].map(timed)
    }

    /// Exercice de circuit : la durée vient du circuit (ni séries, ni répétitions, ni contenu par tour).
    private static func timed(_ e: Exercise) -> Exercise {
        var e = e
        e.sets = 1
        e.reps = nil
        e.durationSec = nil
        e.restSec = nil
        e.perRound = nil
        e.weightKg = nil
        return e
    }

    /// Renfo en séries : chaque exercice garde sa part, avec moins de séries pour tenir, ou `extraSets` de plus au plus.
    /// Jamais de série en plus sur un exercice qui charge une zone à ménager (`spared`, #203).
    static func fitSets(_ exercises: [Exercise], mainSec: Double, extraSets: Int = 1,
                        spared: Set<BodyZone> = []) -> [Exercise] {
        var list = exercises
        let base = setsSeconds(list)
        guard base > 0 else { return list }
        let factor = mainSec / base
        list = list.map { e in
            var e = e
            let planned = e.sets ?? 1
            let extra = spares(e.name, zones: spared) ? extraSets : 0
            e.sets = min(planned + extra, max(1, Int((Double(planned) * factor).rounded())))
            return e
        }
        // Encore trop long : une série de moins à l'exercice qui en a le plus.
        while setsSeconds(list) > mainSec * (1 + tolerance),
              let i = list.indices.filter({ (list[$0].sets ?? 1) > 1 })
                  .max(by: { (list[$0].sets ?? 1) < (list[$1].sets ?? 1) }) {
            list[i].sets = (list[i].sets ?? 1) - 1
        }
        return list
    }

    private static func circuitSummary(_ c: CircuitWorkout) -> String {
        c.hasOwnRests ? "\(c.rounds) tours de \(Durations.label(c.roundSeconds)) · \(c.exercises.count) exercices"
            : "\(c.rounds) tours · \(c.workSec) s effort / \(c.restSec) s repos · \(c.exercises.count) exercices"
    }

    private static func framedNotes(_ notes: String?, warm: Int, cool: Int) -> String {
        let frame = "- **Échauffement \(warm) min** : mobilité articulaire puis cardio léger.\n"
            + "- **Retour au calme \(cool) min** : marche et étirements."
        return [frame, notes].compactMap { $0 }.joined(separator: "\n")
    }

    // MARK: Durées

    /// Durée du bloc principal (sans échauffement ni retour au calme ajoutés par l'adaptation).
    static func mainSeconds(_ s: PlannedSession) -> Double {
        if let circuit = s.circuit { return Double(circuit.workoutSeconds) }
        if let run = s.run { return run.blocks.reduce(0) { $0 + blockSeconds($1) } }
        // Renfo en trois parties (#219) : la durée affichée partout, échauffement et retour au calme compris.
        if let renfo = s.renfo, !renfo.blocks.isEmpty { return Double(RenfoDuration.estimate(renfo)) }
        if let strength = s.strength { return setsSeconds(strength.exercises) }
        return 0
    }

    /// Exercices du travail : pour un renfo en trois parties, ceux de ses blocs, une fois chacun (la version en
    /// séries contient aussi l'échauffement, les étirements et chaque tour de WOD).
    static func mainExercises(_ s: PlannedSession) -> [Exercise] {
        guard let renfo = s.renfo, !renfo.blocks.isEmpty else { return s.strength?.exercises ?? [] }
        var seen: Set<String> = []
        return renfo.blocks.flatMap(\.exercises).filter { seen.insert(folded($0.name)).inserted }
    }

    /// Une série = effort (durée, ou 3 s par répétition) + repos (60 s par défaut).
    static func setsSeconds(_ exercises: [Exercise]) -> Double {
        exercises.reduce(0) { total, e in
            let work = Double(e.durationSec ?? (e.reps.map { $0 * 3 } ?? 30))
            return total + Double(e.sets ?? 1) * (work + Double(e.restSec ?? 60))
        }
    }

    static func blockSeconds(_ b: RunBlock) -> Double {
        b.steps.reduce(0) { $0 + stepSeconds($1) } * Double(max(1, b.iterations))
    }

    /// Durée d'une étape : au temps, ou estimée à 6:00/km à la distance (libre : 5 min).
    static func stepSeconds(_ step: RunStep) -> Double {
        if let s = step.goal.seconds { return s }
        if step.goal.type == "distance", let v = step.goal.value {
            let km = step.goal.unit == "km" ? v : v / 1000
            return km * referencePaceSecPerKm
        }
        return 300
    }

    private static func timeGoal(_ seconds: Double) -> StepGoal {
        let s = max(10, (seconds / 5).rounded() * 5)
        return s.truncatingRemainder(dividingBy: 60) == 0
            ? StepGoal(type: "time", value: s / 60, unit: "min")
            : StepGoal(type: "time", value: s, unit: "s")
    }

    /// Étape d'échauffement ou de retour au calme sans alerte de zone FC (#178).
    private static func withoutAlert(_ step: RunStep?) -> RunStep? {
        guard var step else { return nil }
        step.alert = nil
        return step
    }

    private static func timeStep(_ seconds: Double, zone: Int?, purpose: String?) -> RunStep {
        RunStep(purpose: purpose, goal: timeGoal(seconds),
                alert: zone.map { StepAlert(type: "hrZone", zone: $0) })
    }

    private static func durationLabel(_ seconds: Double) -> String {
        seconds >= 60 && seconds.truncatingRemainder(dividingBy: 60) == 0
            ? "\(Int(seconds / 60)) min"
            : seconds > 60 ? "\(Int(seconds) / 60) min \(Int(seconds) % 60)" : "\(Int(seconds)) s"
    }

    private static func folded(_ s: String) -> String { SessionBuilder.folded(s) }
}
