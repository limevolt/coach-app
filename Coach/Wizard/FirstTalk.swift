// FirstTalk.swift — premier lancement (#289) : les questions du coach, une par écran, et ce que chaque réponse change
// dans les réglages du plan. Logique pure, testée (FirstTalkTests) ; l'écran est FirstTalkView.

import Foundation
import Observation

extension Sport {
    /// Nom d'un sport à choisir.
    var choiceTitle: String {
        switch self {
        case .run: "Course"
        case .stairs: "Escaliers"
        case .cross: "Martial cross"
        case .strength: "Renfo"
        }
    }
}

@Observable
@MainActor
final class FirstTalk {
    enum Question: Hashable {
        case goals, distance, relief, date, sports, martial, classDay, stairs, days, equipment, zones, effort

        /// Étape montrée par la barre (1 à 6) : les précisions restent dans l'étape de leur question.
        var step: Double {
            switch self {
            case .goals: 1
            case .distance: 1.25
            case .relief: 1.5
            case .date: 1.75
            case .sports: 2
            case .martial: 2.4
            case .classDay: 2.6
            case .stairs: 2.8
            case .days: 3
            case .equipment: 4
            case .zones: 5
            case .effort: 6
            }
        }

        static let steps = 6

        var title: String {
            switch self {
            case .goals: "Quel est\nton objectif ?"
            case .distance: "Ta course\nfait combien ?"
            case .relief: "Ça grimpe\ncomment ?"
            case .date: "Quel jour\nest ta course ?"
            case .sports: "Tu aimes\nfaire quoi ?"
            case .martial: "Le martial cross,\nseul ou en cours ?"
            case .classDay: "Ton cours,\nc'est quel jour ?"
            case .stairs: "Ton escalier,\ncombien de marches ?"
            case .days: "Tu es libre\nquand ?"
            case .equipment: "Tu as quoi\nsous la main ?"
            case .zones: "Une zone\nà ménager ?"
            case .effort: "Je te pousse\ncomment ?"
            }
        }
    }

    enum Goal: String, CaseIterable, Hashable {
        case race, muscle, weight, fit, comeback

        var title: String {
            switch self {
            case .race: "Préparer une course"
            case .muscle: "Prendre du muscle"
            case .weight: "Perdre du poids"
            case .fit: "Garder la forme"
            case .comeback: "Reprendre le sport"
            }
        }
    }

    enum Effort: CaseIterable, Hashable {
        case easy, right, full

        var title: String {
            switch self {
            case .easy: "Tranquille"
            case .right: "Comme il faut"
            case .full: "À fond"
            }
        }
        var intensity: PlanIntensity {
            switch self {
            case .easy: .gentle
            case .right: .moderate
            case .full: .intense
            }
        }
    }

    private struct Snapshot { var question: Question; var says: String }

    let draft: PlanDraft
    private(set) var question: Question = .goals
    /// Ce que le coach dit au-dessus de la question.
    private(set) var says = "Un seul, ou plusieurs."
    private(set) var isFinished = false
    private var history: [Snapshot] = []

    var goals: Set<Goal> = []
    var km = 10.0
    var terrain: GoalTerrain?
    var raceSteps: Int?
    var date: Date?
    var sports: Set<Sport> = []
    /// Martial cross seul, en cours, ou les deux.
    var martial: Set<ModuleVariant> = []
    var classDay: Int?
    var staircase: Int?
    var days: Set<Int> = []
    var equipment: Set<Equipment> = []
    var hasGym = false
    var nothingAtHome = false
    var zones: Set<BodyZone> = []
    var effort: Effort?

    /// Matériel déjà noté que l'écran ne montre pas (tapis de course, banc…) : gardé tel quel.
    private let hiddenEquipment: Set<Equipment>

    init(draft: PlanDraft) {
        self.draft = draft
        // Un nouveau plan ne repart pas de zéro : matériel et zones à ménager sont déjà connus.
        let known = Set(Self.equipmentChoices + [.punchingBag])
        equipment = draft.profile.homeEquipment.intersection(known)
        hiddenEquipment = draft.profile.homeEquipment.subtracting(known)
        zones = draft.profile.sparedZones
    }

    /// Les réponses déjà appliquées : au retour du résumé, seules celles qui changent sont réécrites.
    private struct Answers: Equatable {
        var isRace: Bool, km: Double, terrain: GoalTerrain?, raceSteps: Int?, date: Date?
        var goals: Set<Goal>, sports: Set<Sport>, martial: Set<ModuleVariant>, classDay: Int?, staircase: Int?
        var days: Set<Int>, equipment: Set<Equipment>, hasGym: Bool, nothingAtHome: Bool, zones: Set<BodyZone>, effort: Effort?
    }
    private var applied: Answers?
    /// Nom de course et escalier écrits par les questions, pas par l'utilisateur : elles peuvent les corriger.
    private var ownName: String?
    private var ownStaircase: String?

    static let minDays = 2
    static let kmRange = 1.0...300.0
    static let stairChoices = [50, 100, 200, 400]
    static let equipmentChoices: [Equipment] = [.dumbbells, .kettlebell, .pullUpBar, .bands]
    /// Le sac n'est demandé que s'il sert : martial cross seul.
    var shownEquipment: [Equipment] { Self.equipmentChoices + (needsBag ? [.punchingBag] : []) }
    private var needsBag: Bool { sports.contains(.cross) && martial.contains(.solo) }

    var canGoBack: Bool { !history.isEmpty }

    /// La réponse suffit-elle pour continuer ?
    var canAnswer: Bool {
        switch question {
        case .goals: !goals.isEmpty
        case .distance: Self.kmRange.contains(km)
        case .relief: terrain != nil
        case .date: date != nil
        case .sports: !sports.isEmpty
        case .martial: !martial.isEmpty
        case .classDay: classDay != nil
        case .stairs: staircase != nil
        case .days: !days.isEmpty
        case .equipment: hasGym || nothingAtHome || !equipment.isEmpty || !hiddenEquipment.isEmpty
        // Rien à ménager : on continue sans rien toucher.
        case .zones: true
        case .effort: effort != nil
        }
    }

    /// « C'est bon », « 10 km, c'est bon », « 4 jours, c'est bon »
    var answerTitle: String {
        switch question {
        case .distance: return "\(Self.kmText(km)), c'est bon"
        case .date:
            guard let date else { return "Choisis un jour" }
            let text = date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide).day().month(.wide))
            return text.prefix(1).uppercased() + text.dropFirst()
        case .days: return "\(days.count) jour\(days.count > 1 ? "s" : "")\(martial.contains(.group) && sports.contains(.cross) ? " + ton cours" : ""), c'est bon"
        case .zones where zones.isEmpty: return "Rien à ménager"
        default: return "C'est bon"
        }
    }

    /// Distance tapée : jamais négative ni démesurée, 0 si ce n'est pas un nombre.
    static func typedKm(_ text: String) -> Double {
        guard let km = Double(text.replacingOccurrences(of: ",", with: ".")), km.isFinite else { return 0 }
        return min(max(km, 0), kmRange.upperBound)
    }

    static func kmText(_ km: Double) -> String {
        km.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR"))) + " km"
    }

    // MARK: Choix

    func toggle(_ goal: Goal) {
        if goals.remove(goal) == nil { goals.insert(goal) }
    }

    func toggle(_ sport: Sport) {
        // Une course à préparer demande de courir : le coach le dit au lieu d'ignorer la réponse.
        if sport == .run, sports.contains(.run), goals.contains(.race) {
            says = "Pour ta course, il faut courir un peu."
            return
        }
        if sports.remove(sport) == nil { sports.insert(sport) }
    }

    func toggle(_ item: Equipment) {
        nothingAtHome = false
        if equipment.remove(item) == nil { equipment.insert(item) }
    }

    func chooseNothing() {
        nothingAtHome.toggle()
        if nothingAtHome { equipment = []; hasGym = false }
    }

    func toggleGym() {
        nothingAtHome = false
        hasGym.toggle()
    }

    // MARK: Suite

    func answer(today: Date = .now) {
        guard canAnswer else { return }
        switch question {
        case .goals:
            if goals.contains(.race) { sports.insert(.run) }
            if goals.contains(.muscle) { sports.insert(.strength) }
            let line = goals.count > 1 ? "Tout ça ? J'adore." : goals == [.comeback] ? "On y va en douceur, alors." : "Très bon choix."
            go(goals.contains(.race) ? .distance : .sports, line)
        case .distance: go(.relief, (42...43).contains(km) ? "Un marathon. Respect." : "\(Self.kmText(km)), ça me plaît.")
        case .relief: go(.date, terrain == .flat ? "Tout plat. On va filer." : "Ça grimpe. On va s'y préparer.")
        case .date:
            // Même compte que le résumé et le plan.
            let weeks = max(1, date.map { PlanCalendar.weeks(firstDay: today, eventDate: $0).count } ?? 1)
            go(.sports, "\(weeks) semaine\(weeks > 1 ? "s" : ""). " + (weeks < PlanSettings.shortPlanWeeks ? "Court, mais on tente." : "On a le temps."))
        case .sports: afterSports(sports.count > 2 ? "Tu ne vas pas t'ennuyer." : "On va bien s'entendre.")
        case .martial:
            if martial.contains(.group) { go(.classDay, "Je bloque ton cours dans la semaine.") } else { afterMartial("Seul face au sac. J'aime.") }
        case .classDay: afterMartial("Noté, à 19 h. L'heure se change à la fin.")
        case .stairs: go(.days, "\(staircase ?? 0) marches. Elles vont te connaître.")
        case .days:
            guard days.count >= Self.minDays else { says = "Il m'en faut au moins deux."; return }
            go(.equipment, days.count > 5 ? "Je te garde des jours de repos." : "\(days.count) jours. Parfait.")
        case .equipment:
            guard !needsBag || hasGym || equipment.contains(.punchingBag) else {
                says = "Seul, il te faut un sac, ou une salle."
                return
            }
            go(.zones, nothingAtHome ? "Ton corps suffit." : "On va s'en servir.")
        case .zones: go(.effort, (zones.isEmpty ? "Tant mieux." : "J'en tiens compte partout.") + " Dernière question.")
        case .effort:
            apply()
            isFinished = true
        }
    }

    private func afterSports(_ line: String) {
        if sports.contains(.cross) { go(.martial, line) } else { afterMartial(line) }
    }

    private func afterMartial(_ line: String) {
        go(sports.contains(.stairs) && (draft.profile.staircases.isEmpty || ownStaircase != nil) ? .stairs : .days, line)
    }

    private func go(_ next: Question, _ line: String) {
        history.append(Snapshot(question: question, says: says))
        question = next
        says = line
    }

    func back() {
        if isFinished { isFinished = false; return }
        guard let last = history.popLast() else { return }
        question = last.question
        says = last.says
    }

    // MARK: Réglages du plan

    /// Les réponses deviennent les réglages ; durée, niveau, âge et jours de salle restent à revoir dans le résumé.
    /// Une réponse inchangée depuis la dernière fois ne réécrit rien : les corrections du résumé restent.
    func apply() {
        let isRace = goals.contains(.race)
        let new = Answers(isRace: isRace, km: km, terrain: terrain, raceSteps: raceSteps, date: date, goals: goals, sports: sports,
                          martial: martial, classDay: classDay, staircase: staircase, days: days, equipment: equipment,
                          hasGym: hasGym, nothingAtHome: nothingAtHome, zones: zones, effort: effort)
        let old = applied
        applied = new
        func changed<V: Equatable>(_ value: KeyPath<Answers, V>) -> Bool { old.map { $0[keyPath: value] != new[keyPath: value] } ?? true }

        if changed(\.isRace) || (isRace && (changed(\.km) || changed(\.terrain) || changed(\.raceSteps))) { applyGoal(isRace) }
        if isRace, let date, changed(\.isRace) || changed(\.date) { draft.eventDate = date }

        if changed(\.isRace) || changed(\.sports) || changed(\.martial) || changed(\.classDay) || changed(\.hasGym)
            || (isRace && changed(\.terrain)) { applyModules(isRace) }
        if changed(\.goals) || changed(\.sports) { draft.principal = principal(draft.modules) }
        if let staircase, sports.contains(.stairs), changed(\.staircase) || changed(\.sports) { applyStaircase(staircase) }

        if changed(\.days) { draft.trainingDays = days }
        if changed(\.equipment) || changed(\.nothingAtHome) {
            draft.profile.homeEquipment = nothingAtHome ? [] : equipment.union(hiddenEquipment)
        }
        if changed(\.hasGym) || changed(\.days) { draft.gymDays = hasGym ? Set(draft.gymDayChoices) : [] }
        if changed(\.zones) { draft.profile.sparedZones = zones }
        if changed(\.goals) {
            if goals.contains(.muscle) { draft.profile.strengthGoals.insert(.muscle) } else if old?.goals.contains(.muscle) == true {
                draft.profile.strengthGoals.remove(.muscle)
            }
            if draft.profile.strengthGoals.isEmpty { draft.profile.strengthGoals = [.supportRunning] }
        }
        if changed(\.effort) { draft.chosenIntensity = effort?.intensity }
    }

    private func applyGoal(_ isRace: Bool) {
        draft.hasEvent = isRace
        guard isRace else { draft.goal = nil; return }
        let distance = Self.distance(km)
        draft.goal = GoalProfile(disciplines: [.run], distance: distance, otherKm: distance == .other ? km : nil,
                                 terrain: terrain, steps: raceSteps)
        if draft.eventName.isEmpty || draft.eventName == ownName {
            let name = distance == .other ? "Course de \(Self.kmText(km))" : distance.label
            draft.eventName = name
            ownName = name
        }
    }

    private func applyModules(_ isRace: Bool) {
        var modules: [CoachModuleID: ModuleChoice] = [:]
        if sports.contains(.run) || sports.contains(.stairs) {
            var variants: Set<ModuleVariant> = sports.contains(.run) ? [.urban] : []
            if sports.contains(.stairs) { variants.insert(.stairs) }
            if isRace, terrain == .mountain { variants.insert(.trail) }
            modules[.run] = ModuleChoice(module: .run, variants: variants)
        }
        if sports.contains(.strength) {
            modules[.strength] = ModuleChoice(module: .strength, variants: hasGym ? [.gym, .home] : [.home])
        }
        if sports.contains(.cross) {
            // L'heure corrigée dans le résumé reste.
            modules[.martialCross] = ModuleChoice(module: .martialCross, variants: martial, classDay: classDay,
                                                  classTime: draft.modules[.martialCross]?.classTime ?? "19:00")
        }
        draft.modules = modules
    }

    private func applyStaircase(_ steps: Int) {
        if let i = draft.profile.staircases.firstIndex(where: { $0.id == ownStaircase }) {
            draft.profile.staircases[i].steps = steps
        } else if draft.profile.staircases.isEmpty {
            let made = Staircase(id: UUID().uuidString, name: "Mon escalier", steps: steps, climbSec: nil)
            draft.profile.staircases = [made]
            ownStaircase = made.id
        }
    }

    /// Une course d'abord ; sinon le renfo pour le muscle, la course pour le poids, sinon le premier sport choisi.
    private func principal(_ modules: [CoachModuleID: ModuleChoice]) -> CoachModuleID? {
        let wanted: [CoachModuleID] = goals.contains(.race) ? [.run] : goals.contains(.muscle) ? [.strength] : [.run]
        return (wanted + CoachModuleID.allCases).first { modules[$0] != nil }
    }

    static func distance(_ km: Double) -> GoalDistance {
        switch km {
        case 5: .k5
        case 10: .k10
        case 21.1: .half
        case 42.2: .marathon
        default: .other
        }
    }
}
