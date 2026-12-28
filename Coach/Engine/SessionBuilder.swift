// SessionBuilder.swift — coach local (#43) : le contenu d'une séance, au format JSON actuel du plan.
// Les durées et zones sont des valeurs de départ (#47, #48, #49), ajustées ensuite par l'adaptation (#44).

import Foundation

struct SessionBuilder {
    var settings: PlanSettings
    var profile: AthleteProfile
    var week: PlanWeek
    /// Records des WOD (#219) : niveau de chaque WOD (répétitions ajoutées, variante).
    var renfoRecords: [String: RenfoRecord] = [:]

    /// Durée d'un cours collectif (repère pour la charge de la semaine).
    static let groupClassMinutes = 60

    func build(_ session: ComposedSession, id: String, date: String) -> PlannedSession {
        var planned = PlannedSession(id: id, date: date, time: session.time, type: session.kind.module.sessionType,
                                     title: session.kind.label, notes: nil, run: nil, strength: nil, circuit: nil,
                                     equipment: nil, originalDate: nil, replaces: nil)
        switch session.kind.module {
        case .run:
            let (run, notes) = runWorkout(session.kind, minutes: session.minutes, hardLimit: session.hardLimit)
            planned.run = run
            planned.notes = notes
        case .strength:
            let iso = PlanDate.date(date).map(TrainingDays.isoWeekday) ?? 1
            let variants = settings.choice(for: .strength)?.variants ?? []
            let home = !(variants.contains(.gym) && settings.gymDays.contains(iso))
            // Renfo en trois parties (#219) ; `strength` en garde la version en séries (séance guidée, montre).
            var renfo = RenfoBuilder(zone: RenfoZone(session.kind), length: session.renfoLength ?? .normal,
                                     equipment: home ? profile.homeEquipment : profile.gymEquipment,
                                     sparedZones: profile.sparedZones, goals: profile.strengthGoals,
                                     weekIndex: week.index, sessionIndex: session.renfoIndex, phase: week.phase,
                                     records: renfoRecords,
                                     lighterWeek: session.renfoLighterWeek, hardSameDay: session.renfoHardSameDay,
                                     keepsForce: session.renfoLength == .calm).build()
            if renfo.blocks.allSatisfy({ $0.exercises.isEmpty }) { renfo.blocks = [] }
            if renfo.blocks.isEmpty {
                planned.strength = strengthWorkout(session.kind, atHome: home)
            } else {
                planned.renfo = renfo
                planned.strength = renfo.flattened
            }
            planned.notes = home ? "À la maison, avec ton matériel." : "À la salle."
            if home && profile.homeEquipment.isEmpty { planned.equipment = "none" }
        case .martialCross:
            let iso = PlanDate.date(date).map(TrainingDays.isoWeekday) ?? 1
            let atGym = settings.gymDays.contains(iso)
            if session.kind == .martialCrossClass {
                planned.notes = "Ton cours collectif. Le coach compte sa fatigue dans la semaine."
                planned.circuit = classPlaceholder(minutes: session.minutes)
            } else {
                planned.circuit = martialCircuit(minutes: session.minutes, atGym: atGym)
                planned.notes = Self.martialNote
            }
        }
        return planned
    }

    // MARK: Course

    private func step(_ minutes: Double, zone: Int?, purpose: String? = nil, unit: String = "min") -> RunStep {
        RunStep(purpose: purpose, goal: StepGoal(type: "time", value: minutes, unit: unit),
                alert: zone.map { StepAlert(type: "hrZone", zone: $0, min: nil, max: nil) })
    }

    private func openStep(_ purpose: String) -> RunStep {
        RunStep(purpose: purpose, goal: StepGoal(type: "open", value: nil, unit: nil), alert: nil)
    }

    /// Échauffement et retour au calme proportionnés, en minutes : la séance tient dans la durée choisie.
    /// Une séance plus longue a toujours plus d'effort (28/12/2026) : avant, passer de 45 à 50 min retirait une répétition.
    static func warmCool(minutes: Int) -> (warmup: Double, cooldown: Double) {
        minutes < 50 ? (10, 5) : (minutes < 60 ? (12, 7) : (15, 8))
    }

    /// `hardLimit` : effort dur au plus dans la séance, en minutes (dose de la semaine, `HardDose`).
    func runWorkout(_ kind: SessionKind, minutes: Int, hardLimit: Double? = nil) -> (RunWorkout, String?) {
        let m = Double(minutes)
        let hardLimit = hardLimit ?? .greatestFiniteMagnitude
        // Échauffement et retour au calme proportionnés : la séance tient dans la durée choisie.
        // Échauffement sans alerte de zone FC (#178) : le cœur et le capteur du poignet mettent quelques minutes à suivre.
        let (w, c) = Self.warmCool(minutes: minutes)
        let warm = step(w, zone: nil)
        let cool = step(c, zone: nil)
        let main = max(5, m - w - c)
        let taper = week.tapers
        switch kind {
        // Courses faciles (#178) : échauffement et retour au calme sans alerte, pris dans la durée choisie.
        case .recoveryRun:
            return (RunWorkout.easy(totalMinutes: m) { [step($0, zone: 1, purpose: "work")] },
                    "Très facile : tu dois pouvoir parler sans effort.")
        case .easyRun, .longRunEasy:
            return (RunWorkout.easy(totalMinutes: m) { [step($0, zone: 2, purpose: "work")] },
                    kind == .longRunEasy ? "Sortie longue en aisance : la durée compte, pas la vitesse." : "En aisance respiratoire.")
        case .longRunProgressive:
            return (RunWorkout.easy(totalMinutes: m) { body in
                // Fin à allure objectif : un tiers du bloc principal au plus, 20 min au plus, par 5 min.
                let end = (min(20, body / 3) / 5).rounded(.down) * 5
                return end > 0 ? [step(body - end, zone: 2, purpose: "work"), step(end, zone: 4, purpose: "work")]
                    : [step(body, zone: 2, purpose: "work")]
            }, "Les dernières minutes à allure objectif.")
        case .trailRun:
            return (RunWorkout.easy(totalMinutes: m) { [step($0, zone: 3, purpose: "work")] },
                    "Sur sentier : marche dans les montées raides, descentes prudentes.")
        case .tempo:
            return (RunWorkout(location: nil, warmup: warm, blocks: [RunBlock(iterations: 1, steps: [step(min(main, max(5, hardLimit)), zone: 4, purpose: "work")])], cooldown: cool),
                    "Allure soutenue mais tenable, sans finir à bout.")
        case .longIntervals:
            var reps = Int((main / 6).rounded(.down))
            reps = max(1, min(6, reps, Int(min(hardLimit, 60) / 4)))
            if taper { reps = max(1, reps / 2) }
            return (RunWorkout(location: nil, warmup: warm, blocks: [RunBlock(iterations: reps, steps: [
                step(4, zone: 4, purpose: "work"), step(2, zone: nil, purpose: "recovery")])], cooldown: cool),
                    "\(reps) × 4 min soutenues, 2 min de trot entre deux.")
        case .shortIntervals:
            var reps = Int((main / 2).rounded(.down))
            reps = max(2, min(15, reps, Int(min(hardLimit, 60))))
            if taper { reps = max(2, reps / 2) }
            return (RunWorkout(location: nil, warmup: warm, blocks: [RunBlock(iterations: reps, steps: [
                step(60, zone: 5, purpose: "work", unit: "s"), step(60, zone: nil, purpose: "recovery", unit: "s")])], cooldown: cool),
                    "\(reps) × 1 min vite, 1 min de trot.")
        case .hillsOrStairs:
            return hillsOrStairs(main: main, warm: warm, cool: cool)
        case .stairsEndurance:
            let name = stairs.map { " (\($0.name))" } ?? ""
            var blocks: [RunBlock] = []
            var work = main
            var note = ""
            if isTimedClimbWeek, let stairs {
                let t = timedClimb(stairs)
                if t.seconds < main * 30 {
                    blocks.append(t.block)
                    work = max(5, ((main * 60 - t.seconds) / 60).rounded(.down))
                    note = timedNote
                }
            }
            blocks.append(RunBlock(iterations: 1, steps: [step(work, zone: 3, purpose: "work")]))
            return (RunWorkout(location: nil, warmup: warm, blocks: blocks, cooldown: cool),
                    "Escaliers en continu\(name) : montées et descentes enchaînées, à ton rythme. Descends en marchant si les genoux tirent.\(note)")
        default:
            return (RunWorkout(location: nil, warmup: nil, blocks: [RunBlock(iterations: 1, steps: [step(m, zone: 2, purpose: "work")])], cooldown: nil), nil)
        }
    }

    /// Escalier pour la séance : le plus long encodé (le plus utile pour l'endurance de montée).
    var stairs: Staircase? {
        guard settings.choice(for: .run)?.variants.contains(.stairs) == true else { return nil }
        return profile.staircases.filter { $0.isValid && !$0.isVeryShort }
            .max { ($0.estimatedClimbSec ?? 0) < ($1.estimatedClimbSec ?? 0) }
            ?? profile.staircases.first(where: \.isValid)
    }

    /// Montée complète chronométrée, test de progrès (#47) : toutes les 5 semaines, jamais en semaine allégée
    /// ni en affûtage. Elle s'ajoute à la séance d'escaliers de la semaine, quelle qu'elle soit.
    var isTimedClimbWeek: Bool { week.index % 5 == 4 && !week.tapers && !week.isDeload && stairs != nil }

    /// Temps passé en zone haute, plafonné (#47) : 10 min en phase de base, 18 min ensuite.
    var hardTimeCapSec: Double { week.phase == .base ? 600 : 1080 }

    private func reps(available: Double, cycle: Double, hard: Double, most: Int = 10) -> Int {
        guard cycle > 0, hard > 0 else { return 1 }
        return max(1, min(most, Int(min(available / cycle, hardTimeCapSec / hard).rounded(.down))))
    }

    /// Montée chronométrée : une montée complète à fond (≈ 80 % du temps tranquille), retour en marchant.
    private func timedClimb(_ stairs: Staircase) -> (block: RunBlock, seconds: Double) {
        let climb = Double(stairs.estimatedClimbSec ?? 60)
        return (RunBlock(iterations: 1, steps: [openStep("work"), step(climb, zone: nil, purpose: "recovery", unit: "s")]),
                climb * 0.8 + climb)
    }

    private var timedNote: String {
        week.phase == .base
            ? " Commence par une montée complète chronométrée, régulière et sans te mettre dans le rouge : c'est ton repère de progrès."
            : " Commence par une montée complète chronométrée, vite mais régulière : c'est ton test de progrès."
    }

    private func hillsOrStairs(main: Double, warm: RunStep, cool: RunStep) -> (RunWorkout, String?) {
        let base = week.phase == .base
        var available = main * 60
        guard let stairs else {
            // Phase de base : montées de 1 min dès qu'on peut en faire 5, 6 au plus au départ ; le coach monte ensuite (`hills`).
            // Mollet ou pied à ménager : montées courtes.
            let tender = !profile.sparedZones.isDisjoint(with: SessionKind.hillsOrStairs.stressedZones)
            let effort = base ? (available >= 900 && !tender ? 60.0 : 30.0) : 45.0
            let n = reps(available: available, cycle: effort * 3, hard: effort, most: effort == 60 ? 6 : (base ? 10 : 14))
            return (RunWorkout(location: nil, warmup: warm, blocks: [RunBlock(iterations: n, steps: [
                step(effort, zone: base ? 4 : 5, purpose: "work", unit: "s"),
                step(effort * 2, zone: nil, purpose: "recovery", unit: "s")])], cooldown: cool),
                    "Côtes : \(n) × \(Int(effort)) s en montée, retour en descendant en marchant.")
        }
        var blocks: [RunBlock] = []
        var note = ""
        if isTimedClimbWeek {
            let t = timedClimb(stairs)
            if t.seconds < available * 0.5 {
                blocks.append(t.block)
                available -= t.seconds
                note = timedNote
            }
        }
        let climb = Double(stairs.estimatedClimbSec ?? 60)
        if stairs.isLong {
            // Escalier long : consigne en secondes de montée rapide, retour au départ en marchant (#47).
            // En phase de base : zone 4 au plus.
            let effort = base ? 60.0 : 90.0
            let n = reps(available: available, cycle: effort * 2.5, hard: effort)
            blocks.append(RunBlock(iterations: n, steps: [
                step(effort, zone: base ? 4 : 5, purpose: "work", unit: "s"),
                step(effort * 1.5, zone: nil, purpose: "recovery", unit: "s")]))
            return (RunWorkout(location: nil, warmup: warm, blocks: blocks, cooldown: cool),
                    "\(stairs.name) : \(n) × \(Int(effort)) s de montée rapide, puis redescends en marchant.\(note)")
        }
        // Montées complètes (3 enchaînées par répétition sur un escalier très court).
        let per = stairs.isVeryShort ? 3.0 : 1.0
        let up = climb * 0.7 * per
        let down = climb * per
        let n = reps(available: available, cycle: up + down, hard: up)
        blocks.append(RunBlock(iterations: n, steps: [openStep("work"), step(down.rounded(), zone: nil, purpose: "recovery", unit: "s")]))
        if stairs.isVeryShort {
            return (RunWorkout(location: nil, warmup: warm, blocks: blocks, cooldown: cool),
                    "\(stairs.name) : \(n) répétitions de 3 montées enchaînées, redescends en marchant entre deux.\(note)")
        }
        return (RunWorkout(location: nil, warmup: warm, blocks: blocks, cooldown: cool),
                "\(stairs.name) : \(n) montées rapides, redescends en marchant. Appuie en haut pour passer à la récupération.\(note)")
    }

    // MARK: Renfo

    private func available(_ needs: Set<Equipment>, atHome: Bool) -> Bool {
        needs.isSubset(of: atHome ? profile.homeEquipment : profile.gymEquipment)
    }

    private func ex(_ name: String, sets: Int, reps: Int? = nil, sec: Int? = nil, rest: Int, notes: String? = nil) -> Exercise {
        Exercise(name: name, sets: sets, reps: reps, durationSec: sec, weightKg: nil, restSec: rest, notes: notes,
                 instructions: nil, mistakes: nil, animation: nil, videoURL: nil, noEquipment: nil)
    }

    func strengthWorkout(_ kind: SessionKind, atHome: Bool) -> StrengthWorkout {
        let goals = profile.strengthGoals
        let (sets, reps, rest): (Int, Int, Int) = goals.contains(.strength) ? (4, 5, 150)
            : goals.contains(.muscle) ? (3, 10, 90) : (3, 12, 60)
        let weights = available([.dumbbells], atHome: atHome) || available([.kettlebell], atHome: atHome)
        let bar = available([.pullUpBar], atHome: atHome)
        let rdl = weights ? "Soulevé de terre roumain" : "Soulevé de terre roumain sur une jambe"
        let row = available([.dumbbells], atHome: atHome) ? "Rowing haltères" : "Rowing inversé sous une table"
        let zones = profile.sparedZones
        let workout: StrengthWorkout
        switch kind {
        case .runnerCore:
            workout = StrengthWorkout(exercises: [
                ex(rdl, sets: 3, reps: 8, rest: 90),
                ex("Pont fessier", sets: 3, reps: 12, rest: 60),
                ex("Nordic curl", sets: 3, reps: 4, rest: 120, notes: "Pieds calés sous un meuble lourd ou tenus. Descends le plus lentement possible."),
                ex("Mollets debout", sets: 3, reps: 15, rest: 45),
                ex("Gainage planche", sets: 3, sec: 40, rest: 45),
                ex("Gainage latéral", sets: 2, sec: 30, rest: 30, notes: "Chaque côté")
            ])
        case .strengthLower:
            workout = StrengthWorkout(exercises: [
                ex(weights ? "Squat goblet" : "Squat", sets: sets, reps: reps, rest: rest),
                ex(rdl, sets: sets, reps: reps, rest: rest),
                ex("Fentes alternées", sets: 3, reps: 10, rest: 60, notes: "Par jambe"),
                ex("Pont fessier", sets: 3, reps: 12, rest: 60),
                ex("Mollets debout", sets: 3, reps: 15, rest: 45)
            ])
        case .strengthUpper:
            workout = StrengthWorkout(exercises: [
                ex("Pompes", sets: sets, reps: max(reps, 8), rest: rest),
                bar ? ex("Tractions", sets: sets, reps: max(3, reps - 2), rest: rest) : ex(row, sets: sets, reps: reps, rest: rest),
                ex(weights ? "Développé au-dessus de la tête" : "Pompes piquées", sets: 3, reps: 10, rest: 60),
                ex("Gainage planche", sets: 3, sec: 40, rest: 45)
            ])
        default:
            workout = StrengthWorkout(exercises: [
                ex(weights ? "Squat goblet" : "Squat", sets: sets, reps: reps, rest: rest),
                ex("Pompes", sets: sets, reps: max(reps, 8), rest: rest),
                ex(rdl, sets: 3, reps: reps, rest: rest),
                bar ? ex("Tractions", sets: 3, reps: max(3, reps - 2), rest: rest) : ex(row, sets: 3, reps: reps, rest: rest),
                ex("Gainage planche", sets: 3, sec: 40, rest: 45)
            ])
        }
        // Zones à ménager : on retire les exercices qui les sollicitent le plus.
        var removed: Set<String> = []
        if zones.contains(.hamstring) { removed.insert("Nordic curl") }
        if zones.contains(.knee) { removed.insert("Fentes alternées") }
        if zones.contains(.shoulder) { removed.insert("Développé au-dessus de la tête") }
        return StrengthWorkout(exercises: workout.exercises.filter { !removed.contains($0.name) })
    }

    // MARK: Martial cross

    /// Consigne du circuit du plan. Sans les chiffres quand le coach les a changés (#188).
    static let martialNote = "Chaque atelier est suivi de 40 s d'abdos, puis 20 s de repos. Le renfo se fait en 40 s d'effort, 20 s de repos."
    static let adjustedMartialNote = "Chaque atelier est suivi d'abdos, puis d'un repos. Le renfo se fait en intervalles."
    /// Consigne des plans calculés avant l'atelier renfo en intervalles (#49).
    static let oldMartialNote = "Chaque atelier est suivi de 40 s d'abdos, puis 20 s de repos."
    static let oldAdjustedMartialNote = "Chaque atelier est suivi d'abdos, puis d'un repos."

    static let boxing = ["Jab-cross au sac", "Crochets au sac", "Uppercuts au sac", "Jab-cross-crochet au sac",
                         "Coups de pied bas au sac", "Genoux au sac", "Enchaînement libre au sac"]
    /// Atelier renfo (#49) : un exercice de jambes puis un de poussée ou de gainage dynamique, pour que chaque muscle récupère.
    static let legMoves = ["Squat sauté", "Fentes alternées", "Squat", "Kettlebell swing", "Pont fessier", "Jumping jacks"]
    static let upperMoves = ["Pompes", "Mountain climbers", "Pompes piquées"]
    static let gentleUpperMoves = ["Dead bug", "Gainage planche"]
    static let strengthMoves = legMoves + upperMoves + ["Burpees"]
    /// Intervalles de l'atelier renfo (#49) : 2 exercices dans un atelier de 2 min, 3 dans un atelier de 3 min.
    static let strengthWorkSec = 40
    static let strengthRestSec = 20
    static let abs = ["Crunch", "Gainage planche", "Relevés de jambes", "Russian twist", "Gainage latéral",
                      "Mountain climbers", "Hollow hold"]

    /// Exercices qui chargent le genou (sauts, fentes, coups de genou ou de pied) : retirés quand le genou est
    /// à ménager, et de la version allégée après une gêne au genou (#157, relecture entraîneur).
    static let kneeLoadingWords = ["saut", "burpee", "jumping", "fente", "genoux au sac", "coups de pied",
                                   "montees de genoux"]
    /// Muscles qui lèvent la cuisse : un seul de ces ateliers par tour.
    static let hipFlexorWords = ["montees de genoux", "genoux au sac", "mountain climber", "releves de jambes",
                                  "releves de genoux"]

    static func folded(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).lowercased()
    }
    static func isKneeLoading(_ name: String) -> Bool { kneeLoadingWords.contains { folded(name).contains($0) } }
    static func isExplosive(_ name: String) -> Bool {
        ReplacementPlanner.explosiveWords.contains { folded(name).contains($0) }
    }
    static func isHipFlexor(_ name: String) -> Bool { hipFlexorWords.contains { folded(name).contains($0) } }

    /// Format (#49) : 45 min = ateliers de 2 min, 1 h = ateliers de 3 min, 5 tours. Moins de temps = moins de tours.
    /// Mêmes ateliers à chaque tour (cardio, renfo, sac de frappe, abdos entre deux), mais leur contenu change
    /// d'un tour à l'autre (#157). Règles (relecture entraîneur) :
    /// - genou ménagé : ni sauts, ni fentes, ni coups de genou ou de pied ;
    /// - atelier cardio (#223) : course ou rameur, le même à chaque tour, vitesse qui monte puis redescend ;
    /// - tour 1 = mise en route : cardio à la vitesse d'endurance, rien d'explosif ;
    /// - dans un tour : au plus un exercice explosif et un seul atelier qui lève la cuisse, jamais deux fois le même ;
    /// - d'une semaine à l'autre, un autre départ dans chaque liste (pas le même cycle décalé d'un cran).
    func martialCircuit(minutes: Int, atGym: Bool) -> CircuitWorkout {
        let station = minutes >= 60 ? 180 : 120
        let w = week.index
        let home = !atGym
        let knee = profile.sparedZones.contains(.knee)
        func allowed(_ list: [String]) -> [String] { knee ? list.filter { !Self.isKneeLoading($0) } : list }
        // Atelier cardio (#223, #224) : course ou rameur, jamais de frappe ni de poids du corps. Le même à chaque
        // tour : tapis de course s'il y en a un (par défaut), sinon rameur, sinon corde à sauter (sauf genou ménagé),
        // sinon course dehors. La vitesse (ou la puissance) monte de tour en tour, puis redescend au dernier.
        let cardio = Self.cardioStation(treadmill: available([.treadmill], atHome: home),
                                        rower: available([.rower], atHome: home),
                                        jumpRope: available([.jumpRope], atHome: home) && !knee)
        let homeJumpRope = profile.homeEquipment.contains(.jumpRope) && !knee
        let legs = allowed(Self.legMoves.filter { $0 != "Kettlebell swing" || available([.kettlebell], atHome: home) })
        // Épaule ou poignet à ménager : du gainage sans appui sur les mains.
        let upper = profile.sparedZones.isDisjoint(with: [.shoulder, .wrist]) ? Self.upperMoves : Self.gentleUpperMoves
        let movesPerStation = station / (Self.strengthWorkSec + Self.strengthRestSec)
        /// Atelier cardio du tour `r` sur `count` : cible du tour ; une machine (ou la corde) garde une variante sans
        /// matériel qui reste du cardio (corde à sauter si on en a une, sinon course dehors), jamais de burpees.
        func cardioStation(round r: Int, of count: Int) -> Exercise {
            var e = ex(cardio, sets: 1, sec: station, rest: 0)
            let speed = Self.cardioSpeed(round: r, of: count)
            switch cardio {
            case Self.rowerName:
                e.targetWatts = Self.cardioWatts(round: r, of: count)
                e.instructions = ExerciseSteps.rowerCardio
            case Self.jumpRopeName:
                e.instructions = Self.jumpRopeSteps
            case Self.outdoorRunName:
                e.instructions = Self.outdoorRunSteps
                e.targetSpeedKmh = speed
            default:
                e.instructions = ExerciseSteps.treadmill
                e.targetSpeedKmh = speed
            }
            if cardio != Self.outdoorRunName {
                e.noEquipment = homeJumpRope && cardio != Self.jumpRopeName
                    ? ExerciseAlternative(name: Self.jumpRopeName, instructions: Self.jumpRopeSteps)
                    : ExerciseAlternative(name: Self.outdoorRunName, instructions: Self.outdoorRunSteps,
                                          targetSpeedKmh: speed)
            }
            return e
        }
        let boxing = allowed(Self.boxing)
        let abs = allowed(Self.abs)

        // Tours construits dans l'ordre : chaque atelier évite ce qu'il a déjà donné aux tours d'avant.
        func rounds(_ count: Int) -> [[Exercise]] {
            var history: [Int: Set<String>] = [:]
            return (0..<count).map { r in
                var used: Set<String> = []
                var explosive = false
                var hipFlexor = false
                // Premier exercice de la liste, en partant de `start`, qui respecte les règles du tour ;
                // les règles se relâchent une à une s'il n'y en a pas (liste courte, genou ménagé).
                func pick(_ station: Int, _ list: [String], _ start: Int, calm: Bool = false) -> String {
                    let ordered = (0..<list.count).map { list[(start + $0) % list.count] }
                    func ok(_ n: String, level: Int) -> Bool {
                        guard !used.contains(n) else { return false }
                        if level >= 1 {
                            if (calm || explosive) && Self.isExplosive(n) { return false }
                            if hipFlexor && Self.isHipFlexor(n) { return false }
                        }
                        return level < 2 || !(history[station]?.contains(n) ?? false)
                    }
                    let n = [2, 1, 0].lazy.compactMap { level in ordered.first { ok($0, level: level) } }.first
                        ?? ordered[0]
                    used.insert(n)
                    history[station, default: []].insert(n)
                    explosive = explosive || Self.isExplosive(n)
                    hipFlexor = hipFlexor || Self.isHipFlexor(n)
                    return n
                }
                // Tour 1 = mise en route : cardio à la vitesse d'endurance, et rien d'explosif (renfo et abdos compris).
                used.insert(cardio)
                explosive = explosive || Self.isExplosive(cardio)
                // Jambes, haut du corps, jambes… : `pick` évite ce que l'atelier a déjà donné aux tours d'avant.
                let moves = (0..<movesPerStation).map { k in
                    k % 2 == 0 ? pick(2, legs, 2 * w + r + k, calm: r == 0) : pick(6, upper, w + r, calm: r == 0)
                }
                let bag = pick(4, boxing, 2 * w + r)
                let a = [1, 3, 5].enumerated().map { k, slot in pick(slot, abs, w + 2 * k + 3 * r, calm: r == 0) }
                return [
                    cardioStation(round: r, of: count),
                    ex(a[0], sets: 1, sec: 40, rest: 20),
                ] + moves.map { ex($0, sets: 1, sec: Self.strengthWorkSec, rest: Self.strengthRestSec) } + [
                    ex(a[1], sets: 1, sec: 40, rest: 20),
                    ex(bag, sets: 1, sec: station, rest: 0),
                    ex(a[2], sets: 1, sec: 40, rest: 20)
                ]
            }
        }
        // Un tour (#49) : cardio et sac s'enchaînent avec les abdos (repos 0), puis 20 s de repos : 9 min ou 12 min.
        var circuit = CircuitWorkout(rounds: 1, workSec: station, restSec: 20, roundRestSec: 20, prepareSec: 10,
                                     exercises: rounds(1)[0])
        for rounds in stride(from: 5, through: 1, by: -1) {
            circuit.rounds = rounds
            if circuit.totalSeconds <= minutes * 60 { break }
        }
        // Affûtage : la durée visée est déjà réduite, le nombre de tours le plus proche suffit (3 min de plus au plus),
        // sinon l'arrondi au tour entier enlèverait plus de la moitié du circuit.
        if week.tapers {
            var longer = circuit
            longer.rounds += 1
            if longer.rounds <= 5, longer.totalSeconds <= (minutes + 3) * 60 { circuit = longer }
        }
        if circuit.rounds > 1 {
            let all = rounds(circuit.rounds)
            circuit.exercises = circuit.exercises.indices.map { i in
                var e = circuit.exercises[i]
                e.perRound = all.map { $0[i] }
                return e
            }
        }
        return circuit
    }

    // MARK: Atelier cardio (#223)

    static let treadmillName = "Tapis de course"
    static let rowerName = "Rameur"
    static let jumpRopeName = "Corde à sauter"
    static let outdoorRunName = "Course dehors"
    static let outdoorRunSteps = ExerciseSteps.outdoorRun
    static let jumpRopeSteps = ExerciseSteps.jumpRope

    /// Vitesse du tour 1 (km/h) : allure d'endurance par défaut (6:00/km), recalée ensuite sur le test 3 km.
    static let cardioBaseSpeedKmh = 60 / LoadPlanner.estimatePaceMinPerKm
    /// Puissance du tour 1 au rameur (W) : valeur de départ, sans mesure de l'utilisateur.
    static let cardioBaseWatts = 110
    /// Montée totale de la vitesse jusqu'au tour le plus dur : 2 km/h au plus, par pas de 0,5 à 1 km/h.
    static let cardioMaxRiseKmh = 2.0
    /// Watts gagnés pour 1 km/h de plus (même principe au rameur).
    static let cardioWattsPerKmh = 20.0

    /// Matériel de l'atelier cardio, dans l'ordre de préférence (décision du 13/12/2026).
    static func cardioStation(treadmill: Bool, rower: Bool, jumpRope: Bool) -> String {
        treadmill ? treadmillName : rower ? rowerName : jumpRope ? jumpRopeName : outdoorRunName
    }

    /// Tour le plus dur (0 = premier) : l'avant-dernier à partir de 3 tours (on redescend au dernier), sinon le dernier.
    static func peakRound(of count: Int) -> Int { count >= 3 ? count - 2 : count - 1 }

    /// Écart de vitesse du tour `r` (0 = premier) par rapport au tour 1, en km/h : on monte de 0,5 à 1 km/h par
    /// tour jusqu'au tour le plus dur, puis on redescend d'un cran au dernier tour.
    static func cardioRise(round r: Int, of count: Int) -> Double {
        let peak = peakRound(of: count)
        guard peak > 0 else { return 0 }
        let step = min(1.0, max(0.5, ((cardioMaxRiseKmh / Double(peak)) * 2).rounded(.down) / 2))
        return Double(r <= peak ? r : peak - (r - peak)) * step
    }

    /// Vitesse à tenir au tour `r` (0 = premier), à partir de la vitesse du tour 1.
    static func cardioSpeed(round r: Int, of count: Int, base: Double = cardioBaseSpeedKmh) -> Double {
        ((base + cardioRise(round: r, of: count)) * 2).rounded() / 2
    }

    /// Puissance à tenir au rameur au tour `r` (0 = premier), à partir de celle du tour 1, arrondie à 5 W.
    static func cardioWatts(round r: Int, of count: Int, base: Int = cardioBaseWatts) -> Int {
        Int(((Double(base) + cardioRise(round: r, of: count) * cardioWattsPerKmh) / 5).rounded()) * 5
    }

    /// Séance avec un atelier cardio qui a une vitesse ou une puissance à tenir (martial cross seul, pas le cours).
    static func hasCardioTargets(_ s: PlannedSession) -> Bool {
        s.circuit?.exercises.contains { e in
            ([e] + (e.perRound ?? [])).contains {
                $0.targetSpeedKmh != nil || $0.targetWatts != nil || $0.noEquipment?.targetSpeedKmh != nil
            }
        } ?? false
    }

    /// Atelier cardio recalé (#223) : vitesse (`speed`) et/ou puissance (`watts`) du tour 1, puis la même montée de
    /// tour en tour. nil : ne change pas. Renvoie nil si rien ne change (pas d'atelier cardio, déjà ces valeurs).
    /// La note du coach n'est pas touchée.
    static func withCardioBase(_ s: PlannedSession, speed: Double?, watts: Int?) -> PlannedSession? {
        guard var c = s.circuit, speed != nil || watts != nil else { return nil }
        func set(_ e: Exercise, round r: Int, of count: Int) -> Exercise {
            var e = e
            if let speed {
                let v = cardioSpeed(round: r, of: count, base: speed)
                if e.targetSpeedKmh != nil { e.targetSpeedKmh = v }
                if e.noEquipment?.targetSpeedKmh != nil { e.noEquipment?.targetSpeedKmh = v }
            }
            if let watts, e.targetWatts != nil { e.targetWatts = cardioWatts(round: r, of: count, base: watts) }
            return e
        }
        let exercises = c.exercises.map { e -> Exercise in
            let rounds = e.perRound ?? []
            var out = set(e, round: 0, of: max(1, rounds.count))
            if !rounds.isEmpty { out.perRound = rounds.enumerated().map { set($1, round: $0, of: rounds.count) } }
            return out
        }
        guard exercises != c.exercises else { return nil }
        c.exercises = exercises
        var copy = s
        copy.circuit = c
        return copy
    }

    /// Version sans intensité d'un atelier cardio (#223) : la vitesse ou la puissance du tour 1 à chaque tour, et la
    /// corde à sauter (des sauts) devient de la course dehors. Les autres exercices ne changent pas.
    static func calmCardio(_ e: Exercise) -> Exercise {
        let first = e.forRound(1)
        // Au rameur ou à la corde, la vitesse du tour 1 est celle de la variante « Course dehors ».
        let firstRunSpeed = first.noEquipment?.targetSpeedKmh ?? first.targetSpeedKmh
        func calm(_ x: Exercise) -> Exercise {
            var x = x
            if x.name == jumpRopeName {
                x.name = outdoorRunName
                x.instructions = outdoorRunSteps
                x.targetSpeedKmh = first.targetSpeedKmh ?? firstRunSpeed ?? cardioBaseSpeedKmh
            } else if x.targetSpeedKmh != nil {
                x.targetSpeedKmh = first.targetSpeedKmh
            }
            if x.targetWatts != nil { x.targetWatts = first.targetWatts }
            if x.noEquipment?.targetSpeedKmh != nil { x.noEquipment?.targetSpeedKmh = firstRunSpeed }
            return x
        }
        guard e.name == jumpRopeName || e.targetSpeedKmh != nil || e.targetWatts != nil else { return e }
        var out = calm(e)
        out.perRound = e.perRound?.map(calm)
        return out
    }

    /// Cours collectif : séance repère (le contenu est celui du cours).
    func classPlaceholder(minutes: Int) -> CircuitWorkout {
        CircuitWorkout(rounds: 1, workSec: minutes * 60, restSec: 0, roundRestSec: nil, prepareSec: 5,
                       exercises: [ex("Cours de martial cross", sets: 1, sec: minutes * 60, rest: 0)])
    }
}

// MARK: Cardio du martial cross recalé sur le ressenti (#223, décision du 24/12/2026)

/// Vitesse et puissance du tour 1 de l'atelier cardio, apprises sur l'effort ressenti des derniers martial cross.
/// Gardées dans la mémoire du coach ; `week` = lundi (« AAAA-MM-JJ ») de la semaine du dernier cran,
/// `lastSession` = la plus récente des séances qui l'ont décidé (elle ne sert pas une seconde fois).
struct MartialCardioLevel: Codable, Equatable {
    var speedKmh: Double
    var watts: Int
    var week: String
    var lastSession: Date?
}

enum MartialCardio {
    /// Un martial cross seul fait, avec son ressenti (1 à 10) et une douleur éventuelle notée au retour.
    struct Done: Equatable {
        var date: Date
        var effort: Int
        var pain: Bool
    }

    /// Nombre de séances regardées : les 2 derniers martial cross faits avec un ressenti.
    static let sessionsCounted = 2
    /// Effort moyen à partir duquel on baisse d'un cran (trop dur).
    static let hardEffort = 9.0
    /// Effort moyen jusqu'auquel on monte d'un cran (facile), sans douleur ni fatigue.
    static let easyEffort = 6.0
    /// Un cran : 0,5 km/h ou 10 W. Jamais plus d'un cran par semaine.
    static let speedStepKmh = 0.5
    static let wattsStep = 10
    /// Bornes du tour 1.
    static let speedRange = 7.0...14.0
    static let wattsRange = 70...200
    /// Séances plus vieilles : elles ne disent plus rien du niveau actuel.
    static let maxAgeDays = 28
    static let note = "Cardio recalé sur ton ressenti des derniers martial cross"

    /// Un seul réglage à la fois (#49) : la vitesse ne monte pas la semaine où le circuit gagne un niveau (séance faite
    /// comprise), ni sans martial cross encore à venir cette semaine : la hausse tomberait la semaine d'après, en même
    /// temps que le niveau suivant.
    static func holdsRise(_ sessions: [PlannedSession], week: DateInterval, firstDay: Date, isDone: (String) -> Bool) -> Bool {
        let circuits = sessions.filter { s in
            SessionBuilder.hasCardioTargets(s) && (s.dayStart.map { $0 >= week.start && $0 < week.end } ?? false)
        }
        return circuits.contains { $0.coachNote == CircuitPlanner.upNote }
            || !circuits.contains { !isDone($0.id) && ($0.dayStart ?? .distantPast) >= firstDay }
    }

    /// Cran : -1 (baisser), +1 (monter) ou 0. Il faut 2 séances récentes avec un ressenti, dont la plus récente
    /// faite après la dernière séance déjà utilisée (`after`) : les mêmes séances ne servent pas deux fois.
    static func step(_ done: [Done], after: Date?, now: Date, fatigue: Bool) -> Int {
        let recent = done.filter { $0.date <= now && now.timeIntervalSince($0.date) < Double(maxAgeDays) * 86_400 }
            .sorted { $0.date < $1.date }.suffix(sessionsCounted)
        guard recent.count == sessionsCounted, let last = recent.last, after.map({ last.date > $0 }) ?? true else { return 0 }
        let mean = Double(recent.map(\.effort).reduce(0, +)) / Double(recent.count)
        if mean >= hardEffort { return -1 }
        if mean <= easyEffort && !fatigue && !recent.contains(where: \.pain) { return 1 }
        return 0
    }

    /// Atelier cardio de la semaine : la vitesse du test 3 km d'abord (elle garde la priorité), sinon celle apprise
    /// sur le ressenti ; la puissance du rameur apprise dans tous les cas. nil si rien ne change.
    static func apply(_ s: PlannedSession, paces: RunPaces?, level: MartialCardioLevel?) -> PlannedSession? {
        var out = paces.flatMap { RunTest.withCardioSpeed(s, paces: $0) } ?? s
        if let level, var felt = SessionBuilder.withCardioBase(out, speed: paces == nil ? level.speedKmh : nil,
                                                               watts: level.watts) {
            felt.coachNote = out.coachNote ?? note
            out = felt
        }
        return out == s ? nil : out
    }

    /// Niveau à garder (`monday` = lundi de la semaine en cours, « AAAA-MM-JJ ») ; nil si rien ne change (déjà un
    /// cran cette semaine, pas de nouvelle séance, ou pas de cran). Calculé à chaque mise à jour du plan, donc
    /// n'importe quel jour. Départ : 10 km/h et 110 W.
    static func next(_ current: MartialCardioLevel?, done: [Done], monday: String, now: Date,
                     fatigue: Bool) -> MartialCardioLevel? {
        guard current?.week != monday else { return nil }
        let delta = step(done, after: current?.lastSession, now: now, fatigue: fatigue)
        guard delta != 0 else { return nil }
        let speed = current?.speedKmh ?? SessionBuilder.cardioBaseSpeedKmh
        let watts = current?.watts ?? SessionBuilder.cardioBaseWatts
        let level = MartialCardioLevel(
            speedKmh: min(speedRange.upperBound, max(speedRange.lowerBound, speed + Double(delta) * speedStepKmh)),
            watts: min(wattsRange.upperBound, max(wattsRange.lowerBound, watts + delta * wattsStep)),
            week: monday,
            lastSession: done.filter { $0.date <= now }.map(\.date).max())
        guard level.speedKmh != speed || level.watts != watts else { return nil }
        return level
    }
}

// MARK: Courses faciles encadrées (#178)

extension RunWorkout {
    /// Échauffement d'une course facile, sans alerte de zone FC : 10 min, 5 min sous 25 min de séance.
    static let easyWarmupMinutes = 10.0
    static let shortEasyWarmupMinutes = 5.0
    /// Retour au calme d'une course facile, sans alerte de zone FC.
    static let easyCooldownMinutes = 5.0
    /// En dessous : échauffement réduit à 5 min (décision du 13/12/2026).
    static let shortEasyRunMinutes = 25.0

    /// Échauffement et retour au calme d'une course facile de `total` minutes, pris dans cette durée.
    /// Sous 15 min (valeur prudente, non fixée dans #178) : pas de retour au calme, pour garder au moins 5 min
    /// de bloc principal ; sous 10 min, pas d'échauffement non plus.
    static func easyFrame(totalMinutes total: Double) -> (warm: Double, cool: Double) {
        if total >= shortEasyRunMinutes { return (easyWarmupMinutes, easyCooldownMinutes) }
        if total >= 15 { return (shortEasyWarmupMinutes, easyCooldownMinutes) }
        if total >= 10 { return (shortEasyWarmupMinutes, 0) }
        return (0, 0)
    }

    /// Course facile de `total` minutes : échauffement sans alerte, bloc principal (`main` reçoit sa durée en
    /// minutes), retour au calme sans alerte. La durée totale reste celle choisie.
    static func easy(totalMinutes total: Double, main: (Double) -> [RunStep]) -> RunWorkout {
        easy(totalMinutes: total, blocks: { [RunBlock(iterations: 1, steps: main($0))] })
    }

    /// Comme `easy(totalMinutes:main:)`, avec un bloc principal en plusieurs blocs (« Adapter », #1).
    /// Sert aussi aux séances allégées par le coach et à la durée choisie dans « Adapter » (#178).
    static func easy(totalMinutes total: Double, blocks: (Double) -> [RunBlock]) -> RunWorkout {
        let (w, c) = easyFrame(totalMinutes: total)
        func frameStep(_ minutes: Double) -> RunStep? {
            minutes > 0 ? RunStep(purpose: nil, goal: StepGoal(type: "time", value: minutes, unit: "min"), alert: nil) : nil
        }
        return RunWorkout(location: nil, warmup: frameStep(w), blocks: blocks(total - w - c), cooldown: frameStep(c))
    }

    /// Une seule étape continue au temps (footing, sortie longue), sans cadre ou avec le cadre d'une course
    /// facile (#178) : seule sa durée change quand le coach l'ajuste. Avec un cadre, l'étape principale doit être
    /// facile (alerte en zone 2 au plus) : un tempo court (échauffement sans alerte, zone 4) n'est pas un footing
    /// encadré, et le plafond de la plus longue sortie en fait la version facile (`lightened`).
    var isContinuous: Bool {
        guard blocks.count == 1, blocks[0].iterations <= 1, blocks[0].steps.count == 1,
              let mainSec = blocks[0].steps[0].goal.seconds else { return false }
        if warmup == nil && cooldown == nil { return true }
        guard let alert = blocks[0].steps[0].alert, alert.type == "hrZone", let zone = alert.zone,
              zone <= Self.easyMaxZone else { return false }
        return hasEasyFrame(mainSeconds: mainSec)
    }

    /// Zone la plus haute du bloc principal d'une course facile encadrée que le coach ajuste en durée seulement.
    static let easyMaxZone = 2

    /// Échauffement et retour au calme sont ceux d'une course facile (#178) de cette durée totale.
    private func hasEasyFrame(mainSeconds: Double) -> Bool {
        func seconds(_ s: RunStep?) -> Double? {
            guard let s else { return 0 }
            return s.alert == nil ? s.goal.seconds : nil
        }
        guard let w = seconds(warmup), let c = seconds(cooldown) else { return false }
        let frame = Self.easyFrame(totalMinutes: (w + c + mainSeconds) / 60)
        return w == frame.warm * 60 && c == frame.cool * 60
    }

    /// Course continue (`isContinuous`) à `minutes` au total : l'étape garde sa zone ; le cadre d'une course
    /// facile est recalculé pour la nouvelle durée, une course sans cadre reste sans cadre.
    func retimedContinuous(to minutes: Double) -> RunWorkout {
        var step = blocks[0].steps[0]
        guard warmup != nil || cooldown != nil else {
            var run = self
            step.goal = StepGoal(type: "time", value: minutes, unit: "min")
            run.blocks[0].steps[0] = step
            return run
        }
        var framed = Self.easy(totalMinutes: minutes) { body in
            step.goal = StepGoal(type: "time", value: body, unit: "min")
            return [step]
        }
        framed.location = location
        return framed
    }
}
