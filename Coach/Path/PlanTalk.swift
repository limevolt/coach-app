// PlanTalk.swift — « Modifier le plan » en conversation (#287) : ce que le coach demande, ce que la réponse changerait
// (avant → après), puis « Valider ». Les calculs et les garde-fous sont ceux de `PlanChangePlanner`, inchangés.

import SwiftUI

enum PlanTalk {
    typealias Line = ChangeLine

    enum Change: Equatable {
        case days(Set<Int>), intensity(PlanIntensity), putRace(PlanRace), dropRace(String)
        case zones(Set<BodyZone>), age(AgeBand), wish(StrengthGoal)
    }

    static func spoken(_ line: Line) -> String {
        line.before.isEmpty ? "\(line.name) : \(line.after)" : "\(line.name) : \(line.before), devient \(line.after)"
    }

    /// Ce que le coach fait en plus de l'objectif : seulement ce qui change vraiment les séances.
    static let wishes: [(title: String, goal: StrengthGoal)] = [
        ("Prendre du muscle", .muscle), ("Gagner en force", .strength), ("Juste aider ma course", .supportRunning)]

    /// L'envie choisie remplace l'autre : le renfo vise une chose à la fois.
    static func apply(_ change: Change, _ planner: PlanChangePlanner, plan: TrainingPlan, done: Set<String>, now: Date) throws -> PlanChangeResult {
        var settings = planner.settings, profile = planner.profile
        switch change {
        case .days(let days): return try planner.change(days: days, plan: plan, done: done, today: now)
        case .intensity(let level): return try planner.change(to: level, plan: plan, done: done, today: now)
        case .putRace(let race): settings.put(race)
        case .dropRace(let id): settings.races.removeAll { $0.id == id }
        case .zones(let zones): profile.sparedZones = zones
        case .age(let age): profile.changeAge(to: age, today: Day.key(now))
        case .wish(let goal): profile.strengthGoals = [goal]
        }
        // Objectif passé : plus rien à recalculer, la course se change toute seule.
        if settings.races != planner.settings.races, let event = settings.objective.eventDate, event < PlanCalendar.calendar.startOfDay(for: now) {
            var plan = plan
            plan.races = settings.races.isEmpty ? nil : settings.races
            return PlanChangeResult(plan: plan, settings: settings, keptIds: Set(plan.sessions.map(\.id)))
        }
        return try planner.change(to: settings, profile: profile == planner.profile ? nil : profile, plan: plan, done: done, today: now)
    }

    /// « Je ménage : genou, dos. Autre chose ? »
    static func body(_ zones: Set<BodyZone>) -> String {
        guard !zones.isEmpty else { return "Rien à ménager pour l'instant. Autre chose à savoir ?" }
        let names = BodyZone.allCases.filter(zones.contains).map { $0.label.localizedLowercase }
        return "Je ménage : \(names.joined(separator: ", ")). Autre chose ?"
    }

    struct Recap: Equatable {
        var text: String
        var lines: [Line]
        /// nil : rien à valider (même réglage, ou refusé par une règle).
        var change: Change?
    }

    static func days(_ days: Set<Int>, _ planner: PlanChangePlanner, today: Date = .now) -> Recap {
        if let issue = planner.issues(forDays: days).first { return Recap(text: issue.message, lines: [], change: nil) }
        let old = planner.settings.effectiveTrainingDays, new = planner.settingsWith(days: days).effectiveTrainingDays
        guard old != new else { return Recap(text: "Rien ne bouge, alors.", lines: [], change: nil) }
        let before = planner.sessionsPerWeek(days: old), after = planner.sessionsPerWeek(days: days)
        // Un jour de salle retiré n'est plus un jour de salle (#194) : dit avant de valider.
        let lostGym = planner.settings.gymDays.intersection(old).subtracting(new).sorted()
        let gym = lostGym.isEmpty ? "" : " \(names(Set(lostGym))) : plus de salle ce\(lostGym.count > 1 ? "s jours" : " jour")-là."
        return Recap(text: (after < before ? "Moins de séances, mais je garde les plus utiles." : "Ça me va. Je replace tes séances.") + gym,
                     lines: [Line(name: "Tes jours", before: names(old), after: names(new)),
                             Line(name: "Par semaine", before: count(before), after: count(after))],
                     change: .days(days))
    }

    static func names(_ days: Set<Int>) -> String { days.sorted().map { DayGrid.short[$0 - 1] }.joined(separator: " ") }
    private static func count(_ n: Int) -> String { "\(n) séance\(n > 1 ? "s" : "")" }

    /// Un cran de plus ou de moins ; nil : déjà au bout.
    static func level(_ planner: PlanChangePlanner, harder: Bool) -> PlanIntensity? {
        PlanIntensity.allCases.first { $0.level == planner.settings.currentIntensity.level + (harder ? 1 : -1) }
    }

    static func intensity(harder: Bool, _ planner: PlanChangePlanner, today: Date = .now) -> Recap {
        guard let level = level(planner, harder: harder) else {
            return Recap(text: harder ? "Tu es déjà au maximum. Dors plutôt." : "C'est déjà le plus doux.", lines: [], change: nil)
        }
        let current = planner.settings.currentIntensity
        let refusal: String? = switch planner.option(for: level, today: today) {
        case .allowed, .current: nil
        case .tooHigh: "Un cran à la fois. On remonte la semaine prochaine."
        case .endOfPlan: "Pas maintenant : on garde la fraîcheur pour ton objectif."
        case .planOver: "Le plan est terminé."
        case .tooSoon(let weeks): "Un cran à la fois : encore \(weeks) semaine\(weeks > 1 ? "s" : "") en \(current.label), puis on monte."
        }
        if let refusal { return Recap(text: refusal, lines: [], change: nil) }
        let text = harder ? "Je monte par étapes, pas d'un coup. Tes tendons me remercieront." : "On ralentit un peu. Mieux vaut durer."
        return Recap(text: text + (planner.note(for: level, today: today).map { " " + $0 } ?? ""),
                     lines: [Line(name: "Intensité", before: current.label, after: level.label)], change: .intensity(level))
    }
}

struct PlanTalkView: View {
    let newPlan: () -> Void
    /// Course touchée sur le plan : la conversation commence par elle.
    let raceId: String?
    @State private var planner: PlanChangePlanner
    @Environment(PlanStore.self) private var store
    @Environment(CoachDesk.self) private var desk
    @Environment(\.dismiss) private var dismiss
    @State private var node = Node.menu
    @State private var typing = false
    @State private var picked: Set<Int> = []
    @State private var zones: Set<BodyZone> = []
    /// La course dont on parle, et sa date tant qu'elle n'est pas choisie.
    @State private var race = PlanRace(id: "", date: "", km: 10, relief: nil)
    @State private var raceDay = Date.now
    @State private var raceDecided = false
    @State private var sheet: PlanChangeSheetKind?
    /// Plan avant l'ouverture d'une feuille : a-t-elle changé quelque chose ?
    @State private var before: String?
    @State private var undoBefore: UUID?

    init(planner: PlanChangePlanner, raceId: String? = nil, newPlan: @escaping () -> Void) {
        _planner = State(initialValue: planner)
        self.raceId = raceId
        self.newPlan = newPlan
    }

    static let hello = "Qu'est-ce qui change ? Ton historique et ta flamme ne bougent pas."

    private enum Node: Equatable {
        case menu, more, days, force, recap(PlanTalk.Change), after
        case races, raceKm, raceOther, raceRelief, raceDate, raceAnswer([RaceTalk.Choice]), raceMenu
        case body, zones, age, wishes
    }

    private var isNewRace: Bool { !planner.settings.races.contains { $0.id == race.id } }

    var body: some View {
        VStack(spacing: 0) {
            header
            ThreadScroll(isTyping: typing, undo: takeBack, open: { desk.show($0, store); dismiss() })
            answers
                .padding(.horizontal, Theme.screenMargin).padding(.vertical, Space.m)
                .frame(maxWidth: .infinity, minHeight: Theme.primaryButtonHeight * 2, alignment: .topLeading)
                .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: Theme.quietStroke) }
        }
        .background(Theme.bg.ignoresSafeArea())
        // La même conversation que la bulle : tout reste dans le fil.
        .onAppear {
            guard node == .menu else { return }
            if let known = planner.settings.races.first(where: { $0.id == raceId }) {
                race = known
                node = .raceMenu
            }
            let hello = node == .menu ? Self.hello : RaceTalk.question(race)
            guard store.thread.messages.last?.text != hello else { return }
            store.editThread { $0.setAside(); $0.say(hello, at: .now); $0.markRead(at: .now) }
        }
        .planChangeSheet($sheet, planner: planner, store: store)
        .onChange(of: sheet) { old, new in if old != nil, new == nil { Task { await sheetClosed() } } }
    }

    private var header: some View {
        HStack(spacing: Space.m) {
            CoachMark()
            Text("Ton plan").font(.cardTitle).foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(Theme.iconFont).foregroundStyle(Theme.text)
                    .frame(width: Theme.quietButtonHeight, height: Theme.quietButtonHeight)
                    .background(Theme.card2, in: Circle())
            }
            .buttonStyle(.coachPressable)
            .accessibilityLabel("Fermer sans rien changer")
        }
        .padding(.horizontal, Theme.screenMargin).padding(.vertical, Space.s)
    }

    @ViewBuilder private var answers: some View {
        if !typing {
            switch node {
            case .menu:
                chips((planner.settings.objective.eventDate != nil ? [("Mon objectif", { open(.goal) })] : [])
                      + (planner.settings.choice(for: .run) == nil ? [("Mes sports", { open(.disciplines) })] : [("Une course officielle", askRace)])
                      + [("Mes jours", { ask("Mes jours", "Touche les jours où tu es dispo.", .days) { picked = planner.settings.effectiveTrainingDays } }),
                         ("L'intensité", { ask("L'intensité", "Je te pousse comment, maintenant ?", .force) }),
                         ("Autre chose", { ask("Autre chose", "Dis-moi.", .more) })])
            case .more:
                chips((planner.settings.choice(for: .run) == nil ? [] : [("Mes sports", { open(.disciplines) })])
                      + [("Mon corps", { ask("Mon corps", PlanTalk.body(planner.profile.sparedZones), .body) }), ("Mes envies", askWishes),
                         ("La durée", { open(.duration) }), ("Mon matériel", { open(.equipment) })]
                      + (planner.needsGymDays ? [("Mes jours de salle", { open(.gymDays) })] : [])
                      + [("Recalculer", { open(.recalc) }), ("Un nouveau plan", { dismiss(); newPlan() }), ("Retour", { node = .menu })])
            case .races:
                chips(planner.settings.comingRaces().map { race in ("\(race.title), \(race.day.map(RaceTalk.short) ?? "")", { talkAbout(race) }) }
                      + (planner.settings.comingRaces().count < RaceVerdict.most ? [("En ajouter une", { newRace("En ajouter une") })] : [])
                      + [("Retour", { node = .menu })])
            case .raceKm:
                chips([("5 km", 5.0), ("10 km", 10), ("Semi", 21.1), ("Marathon", 42.2)].map { title, km in
                    (title, { race.km = km; ask(title, "Ça grimpe comment ?", .raceRelief) })
                } + [("Autre", { ask("Autre", "Combien, alors ?", .raceOther) })])
            case .raceOther:
                VStack(spacing: Space.m) {
                    DistancePicker(km: $race.km, onAccent: false, compact: true)
                    Button("C'est bon") { ask(FirstTalk.kmText(race.km), "Ça grimpe comment ?", .raceRelief) }
                        .buttonStyle(.coachPrimary(enabled: FirstTalk.kmRange.contains(race.km)))
                        .disabled(!FirstTalk.kmRange.contains(race.km))
                }
            case .raceRelief:
                chips(ReliefQuestion.choices.map { choice in
                    (choice.title, { race.relief = choice.terrain.rawValue; ask(choice.title, "C'est quel jour ?", .raceDate) })
                })
            case .raceDate:
                VStack(spacing: Space.m) {
                    DatePicker("Jour de la course", selection: $raceDay, in: Self.tomorrow..., displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden().tint(Theme.accent)
                        .environment(\.locale, Locale(identifier: "fr_FR"))
                    Button("Choisir le \(RaceTalk.short(raceDay))") { chooseDay() }
                        .buttonStyle(.coachPrimary())
                        .accessibilityIdentifier("choisir-date")
                }
            case .raceAnswer(let choices):
                VStack(alignment: .leading, spacing: Space.s) {
                    if choices.first == .add {
                        Button(RaceTalk.Choice.add.title(isNew: isNewRace)) { choose(.add) }.buttonStyle(.coachPrimary())
                            .accessibilityIdentifier("reponse-ajouter-course")
                    }
                    chips(choices.filter { $0 != .add }.map { choice in (choice.title(isNew: isNewRace), { choose(choice) }) })
                }
            case .raceMenu:
                chips([("Changer la date", { askDay("Changer la date") }),
                       (race.relaxed ? "La courir à fond" : "La courir tranquille", {
                           hear(race.relaxed ? "La courir à fond" : "La courir tranquille")
                           race.relaxed.toggle()
                           answerRace()
                       }),
                       ("La retirer", { apply(.dropRace(race.id), saying: "La retirer", done: "Retirée. Tes séances reprennent leur place.") }),
                       ("Retour", { node = .menu })])
            case .body:
                chips([("Mes douleurs", { ask("Mes douleurs", "Touche ce que je dois ménager.", .zones) { zones = planner.profile.sparedZones } }),
                       ("Mon âge", { ask("Mon âge", "Tu as quel âge ?", .age) }), ("Retour", { node = .menu })])
            case .zones:
                VStack(spacing: Space.m) {
                    ChipFlow(spacing: Space.s) {
                        ForEach(BodyZone.allCases, id: \.self) { zone in
                            SelectChip(title: zone.label, isOn: zones.contains(zone)) {
                                if zones.remove(zone) == nil { zones.insert(zone) }
                            }
                        }
                    }
                    Button(zones.isEmpty ? "Rien à ménager" : "C'est bon") {
                        let names = BodyZone.allCases.filter(zones.contains).map(\.label)
                        guard zones != planner.profile.sparedZones else { ask("C'est bon", "Rien ne bouge, alors.", .after); return }
                        apply(.zones(zones), saying: names.isEmpty ? "Rien à ménager" : names.joined(separator: ", "),
                              done: names.isEmpty ? "Bonne nouvelle. J'arrête de ménager." : "C'est noté. J'évite ce qui tire dessus.")
                    }
                    .buttonStyle(.coachPrimary())
                }
            case .age:
                chips(AgeBand.allCases.map { age in
                    (age.label, {
                        guard age != planner.profile.ageBand else { ask(age.label, "C'est ce que j'avais noté.", .after); return }
                        apply(.age(age), saying: age.label, done: "C'est noté. Je dose avec ça.")
                    })
                } + [("Retour", { node = .menu })])
            case .wishes:
                chips(PlanTalk.wishes.filter { $0.goal != .supportRunning || planner.settings.choice(for: .run) != nil }.map { wish in
                    (wish.title, {
                        guard planner.profile.strengthGoals != [wish.goal] else { ask(wish.title, "C'est déjà ce qu'on fait.", .after); return }
                        apply(.wish(wish.goal), saying: wish.title, done: "C'est parti. Ton renfo s'adapte.")
                    })
                } + [("Retour", { node = .menu })])
            case .force:
                chips([("Plus doux", { recap("Plus doux", PlanTalk.intensity(harder: false, planner)) }),
                       ("Plus fort", { recap("Plus fort", PlanTalk.intensity(harder: true, planner)) }), ("Retour", { node = .menu })])
            case .days:
                VStack(spacing: Space.m) {
                    DayGrid(selection: $picked).sensoryFeedback(.selection, trigger: picked)
                    Button("C'est bon") { recap(PlanTalk.names(picked), PlanTalk.days(picked, planner)) }
                        .buttonStyle(.coachPrimary())
                        .disabled(picked.isEmpty)
                }
            case .recap(let change):
                VStack(spacing: Space.s) {
                    Button("Valider") { apply(change) }.buttonStyle(.coachPrimary())
                    chips([("Autre chose", { node = .menu }), ("Laisser comme avant", { dismiss() })])
                }
            case .after:
                chips([("Autre chose", { node = .menu }), ("C'est tout", { dismiss() })])
            }
        }
    }

    private func chips(_ list: [(String, () -> Void)]) -> some View {
        ChipFlow(spacing: Space.s) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, item in
                Button(action: item.1) { ReplyLabel(text: item.0) }
                    .buttonStyle(.coachPressable)
                    .accessibilityIdentifier("reponse-\(item.0)")
            }
        }
    }

    // MARK: Courses officielles

    private static var tomorrow: Date { PlanCalendar.calendar.date(byAdding: .day, value: 1, to: .now) ?? .now }

    private func askRace() {
        let coming = planner.settings.comingRaces()
        if coming.isEmpty { newRace("Une course officielle") } else {
            ask("Une course officielle", coming.count < RaceVerdict.most ? "Laquelle ?" : RaceTalk.full, .races)
        }
    }

    private func newRace(_ reply: String) {
        ask(reply, "Un dossard ? J'aime. Elle fait combien ?", .raceKm) {
            race = PlanRace(id: UUID().uuidString, date: "", km: 10, relief: nil)
            raceDay = PlanCalendar.calendar.date(byAdding: .weekOfYear, value: 4, to: .now) ?? Self.tomorrow
            raceDecided = false
        }
    }

    private func talkAbout(_ known: PlanRace) {
        ask("\(known.title), \(known.day.map(RaceTalk.short) ?? "")", RaceTalk.question(known), .raceMenu) { race = known; raceDecided = false }
    }

    private func askDay(_ reply: String) {
        ask(reply, "C'est quel jour ?", .raceDate) { if let day = race.day { raceDay = max(day, Self.tomorrow) } }
    }

    private func chooseDay() {
        hear(RaceTalk.short(raceDay))
        race.date = PlanCalendar.string(raceDay)
        // Une autre date : on ne sait plus si elle devient le prochain objectif.
        race.isNextGoal = false
        raceDecided = false
        answerRace()
    }

    private func answerRace() {
        let answer = RaceTalk.answer(race, in: planner.settings, decided: raceDecided)
        Task { await say(answer.spoken, lines: answer.lines); node = .raceAnswer(answer.choices) }
    }

    private func choose(_ choice: RaceTalk.Choice) {
        let title = choice.title(isNew: isNewRace)
        switch choice {
        case .add: apply(.putRace(race), saying: title, done: isNewRace ? "C'est dans ton plan." : "C'est fait. On continue.")
        case .relax, .nextGoal, .justRace:
            hear(title)
            if choice == .relax { race.relaxed = true } else { race.isNextGoal = choice == .nextGoal; raceDecided = true }
            answerRace()
        case .otherDate: askDay(title)
        case .drop: ask(title, "Ça marche. Rien ne change.", .after)
        }
    }

    private func askWishes() {
        guard planner.settings.choice(for: .strength) != nil else {
            ask("Mes envies", "Pour ça, il me faut du renfo. Ajoute-le dans tes sports.", .more)
            return
        }
        let goal = planner.settings.objective.eventDate == nil ? "" : ", en plus de \(RaceTalk.goalName(planner.settings))"
        ask("Mes envies", "Tu veux quoi\(goal) ?", .wishes)
    }

    // MARK: Ce qui se passe

    private func ask(_ reply: String, _ question: String, _ next: Node, prepare: () -> Void = {}) {
        prepare()
        hear(reply)
        Task { await say(question); node = next }
    }

    private func hear(_ reply: String) { store.editThread { $0.answer(reply, at: .now) } }

    /// Le changement qui vient d'être fait, pour l'annuler depuis son message.
    private func fresh(since last: UUID?) -> UUID? { store.undos.last.flatMap { $0.id == last ? nil : $0.id } }

    private func takeBack(_ id: UUID) {
        guard !typing else { return }
        hear("Annuler")
        typing = true
        Task {
            let said = await store.undoAndTell(id)
            if let fresh = await store.planChangePlanner() { planner = fresh }
            await say(said)
            node = .after
        }
    }

    private func say(_ text: String, lines: [PlanTalk.Line] = [], undo: UUID? = nil) async {
        typing = true
        try? await Task.sleep(for: .milliseconds(500))
        typing = false
        store.editThread {
            $0.say(text, undo: undo, at: .now)
            if !lines.isEmpty { $0.say("", lines: lines, at: .now) }
            $0.markRead(at: .now)
        }
        let change = lines.map(PlanTalk.spoken).joined(separator: ". ")
        AccessibilityNotification.Announcement("Coach. \(text) \(change)").post()
    }

    private func recap(_ reply: String, _ recap: PlanTalk.Recap) {
        hear(reply)
        Task { await say(recap.text, lines: recap.lines); node = recap.change.map(Node.recap) ?? .after }
    }

    private func apply(_ change: PlanTalk.Change, saying reply: String = "Valider", done said: String = "C'est fait. On continue.") {
        hear(reply)
        let last = store.undos.last?.id
        typing = true
        Task {
            let failure = await applyChange(store: store) { planner, plan, done, now in
                try PlanTalk.apply(change, planner, plan: plan, done: done, now: now)
            }
            if failure == nil, let fresh = await store.planChangePlanner() { planner = fresh }
            await say(failure ?? said, undo: failure == nil ? fresh(since: last) : nil)
            node = .after
        }
    }

    private func open(_ kind: PlanChangeSheetKind) {
        before = store.plan?.key
        undoBefore = store.undos.last?.id
        sheet = kind
    }

    private func sheetClosed() async {
        guard before != store.plan?.key else { return }
        if let fresh = await store.planChangePlanner() { planner = fresh }
        await say("C'est fait. On continue.", undo: fresh(since: undoBefore))
        node = .after
    }
}

/// « Avant → après » : ce qui change si on valide.
struct ChangeCard: View {
    let lines: [PlanTalk.Line]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            ForEach(lines) { line in
                VStack(alignment: .leading, spacing: Space.hairline) {
                    Text(line.name).font(.detailStrong)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.m) { values(line) }
                        VStack(alignment: .leading, spacing: 0) { values(line) }
                    }
                    .font(.number)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(PlanTalk.spoken(line))
            }
        }
        .foregroundStyle(Theme.onAccent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: Theme.accent)
    }

    @ViewBuilder private func values(_ line: PlanTalk.Line) -> some View {
        // Une information, pas un changement : rien à barrer.
        if !line.before.isEmpty {
            Text(line.before).strikethrough(true, color: Theme.onAccent)
            Image(systemName: "arrow.right").font(Theme.smallIconFont)
        }
        Text(line.after)
    }
}
