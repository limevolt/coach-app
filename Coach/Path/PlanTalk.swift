// PlanTalk.swift — « Modifier le plan » en conversation (#287) : ce que le coach demande, ce que la réponse changerait
// (avant → après), puis « Valider ». Les calculs et les garde-fous sont ceux de `PlanChangePlanner`, inchangés.

import SwiftUI

enum PlanTalk {
    /// Ce qui change, affiché avant de valider.
    struct Line: Equatable, Identifiable {
        var id: String { name }
        var name: String
        var before: String
        var after: String
    }

    enum Change: Equatable { case days(Set<Int>), intensity(PlanIntensity) }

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
    @State private var planner: PlanChangePlanner
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var log: [Entry] = [Entry(coach: true, text: Self.hello)]
    @State private var node = Node.menu
    @State private var typing = false
    @State private var picked: Set<Int> = []
    @State private var sheet: PlanChangeSheetKind?
    /// Plan avant l'ouverture d'une feuille : a-t-elle changé quelque chose ?
    @State private var before: String?

    init(planner: PlanChangePlanner, newPlan: @escaping () -> Void) {
        _planner = State(initialValue: planner)
        self.newPlan = newPlan
    }

    static let hello = "Qu'est-ce qui change ? Ton historique et ta flamme ne bougent pas."

    private enum Node: Equatable { case menu, more, days, force, recap(PlanTalk.Change), after }
    private struct Entry: Identifiable {
        let id = UUID()
        var coach: Bool
        var text = ""
        var lines: [PlanTalk.Line] = []
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.s) {
                        ForEach(log) { entry in
                            if entry.lines.isEmpty { MessageBubble(text: entry.text, fromCoach: entry.coach) } else { ChangeCard(lines: entry.lines) }
                        }
                        if typing { TypingBubble() }
                        Color.clear.frame(height: 0).id("bas")
                    }
                    .padding(.horizontal, Theme.screenMargin).padding(.vertical, Space.m)
                }
                .onChange(of: log.count) { withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo("bas", anchor: .bottom) } }
            }
            answers
                .padding(.horizontal, Theme.screenMargin).padding(.vertical, Space.m)
                .frame(maxWidth: .infinity, minHeight: Theme.primaryButtonHeight * 2, alignment: .topLeading)
                .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: Theme.quietStroke) }
        }
        .background(Theme.bg.ignoresSafeArea())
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
                      + [("Mes jours", { ask("Mes jours", "Touche les jours où tu es dispo.", .days) { picked = planner.settings.effectiveTrainingDays } }),
                         ("Mes sports", { open(.disciplines) }),
                         ("L'intensité", { ask("L'intensité", "Je te pousse comment, maintenant ?", .force) }),
                         ("Autre chose", { ask("Autre chose", "Dis-moi.", .more) })])
            case .more:
                chips([("La durée", { open(.duration) }), ("Mon matériel", { open(.equipment) })]
                      + (planner.needsGymDays ? [("Mes jours de salle", { open(.gymDays) })] : [])
                      + [("Recalculer", { open(.recalc) }), ("Un nouveau plan", { dismiss(); newPlan() }), ("Retour", { node = .menu })])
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

    // MARK: Ce qui se passe

    private func ask(_ reply: String, _ question: String, _ next: Node, prepare: () -> Void = {}) {
        prepare()
        log.append(Entry(coach: false, text: reply))
        Task { await say(question); node = next }
    }

    private func say(_ text: String, lines: [PlanTalk.Line] = []) async {
        typing = true
        try? await Task.sleep(for: .milliseconds(500))
        typing = false
        log.append(Entry(coach: true, text: text))
        if !lines.isEmpty { log.append(Entry(coach: true, lines: lines)) }
        let change = lines.map { "\($0.name) : \($0.before), devient \($0.after)" }.joined(separator: ". ")
        AccessibilityNotification.Announcement("Coach. \(text) \(change)").post()
    }

    private func recap(_ reply: String, _ recap: PlanTalk.Recap) {
        log.append(Entry(coach: false, text: reply))
        Task { await say(recap.text, lines: recap.lines); node = recap.change.map(Node.recap) ?? .after }
    }

    private func apply(_ change: PlanTalk.Change) {
        log.append(Entry(coach: false, text: "Valider"))
        typing = true
        Task {
            let failure = await applyChange(store: store) { planner, plan, done, now in
                switch change {
                case .days(let days): try planner.change(days: days, plan: plan, done: done, today: now)
                case .intensity(let level): try planner.change(to: level, plan: plan, done: done, today: now)
                }
            }
            if failure == nil, let fresh = await store.planChangePlanner() { planner = fresh }
            await say(failure ?? "C'est fait. On continue.")
            node = .after
        }
    }

    private func open(_ kind: PlanChangeSheetKind) {
        before = store.plan?.key
        sheet = kind
    }

    private func sheetClosed() async {
        guard before != store.plan?.key else { return }
        if let fresh = await store.planChangePlanner() { planner = fresh }
        await say("C'est fait. On continue.")
        node = .after
    }
}

/// « Avant → après » : ce qui change si on valide.
private struct ChangeCard: View {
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
                .accessibilityLabel("\(line.name) : \(line.before), devient \(line.after)")
            }
        }
        .foregroundStyle(Theme.onAccent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: Theme.accent)
    }

    @ViewBuilder private func values(_ line: PlanTalk.Line) -> some View {
        Text(line.before).strikethrough(true, color: Theme.onAccent)
        Image(systemName: "arrow.right").font(Theme.smallIconFont)
        Text(line.after)
    }
}
