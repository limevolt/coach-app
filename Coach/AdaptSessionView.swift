// AdaptSessionView.swift — « Adapter » : choisir la durée (#1), faire autre chose à la place, sans matériel,
// ou changer de jour

import SwiftUI

struct AdaptSessionView: View {
    let sessionId: String
    /// Séance à afficher ensuite sur la fiche : celle qui occupe maintenant ce jour (après un échange, ce n'est
    /// plus la même, #160). Pas appelé après « Déplacer » : la séance affichée a changé de jour avec elle.
    var onShow: (String) -> Void = { _ in }
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var choice: ActivityChoice = .strength
    @State private var noEquipment = false
    @State private var swapDates = true
    @State private var working = false
    @State private var ready = false
    /// Durée choisie dans la section « Durée » (#1) ; nil = celle de la séance.
    @State private var durationChoice: Int?
    /// Ce que le coach sait du jour (douleur, fatigue…), lu une fois à l'ouverture (#1).
    @State private var durationContext: DurationContext?

    private var slot: PlannedSession? { store.plan?.sessions.first { $0.id == sessionId } }

    /// Onglet affiché : « Course » pour la course classique comme pour les escaliers (#73).
    /// Passer d'un autre onglet à « Course » choisit la course classique.
    private var tab: Binding<ActivityChoice> {
        Binding(get: { choice.tab }, set: { if $0 != choice.tab { choice = $0 } })
    }

    var body: some View {
        NavigationStack {
            Form {
                if let slot {
                    Section {
                        Group {
                            LabeledContent("Prévu", value: slot.title)
                            LabeledContent("Jour", value: slot.dateLabel)
                        }
                        .coachRow()
                    }
                    if let original = store.original(for: slot.id) {
                        Section {
                            Button {
                                run {
                                    let shown = store.shownAfterRevert(slot.id, date: slot.date)
                                    await store.revert(slot.id)
                                    return shown
                                }
                            } label: {
                                Label("Revenir à « \(original.title) » (\(original.dateLabel))",
                                      systemImage: "arrow.uturn.backward")
                            }
                            .coachRow()
                        } footer: {
                            let linked = store.linkedOriginals(for: slot.id)
                            if !linked.isEmpty {
                                Text("« \(linked.map(\.title).joined(separator: " », « ")) » retrouve aussi son jour d'origine.")
                            }
                        }
                    }
                    durationSection(slot)
                    activitySection(slot)
                    moveSection(slot)
                    swapSection(slot)
                }
            }
            .themedForm()
            .navigationTitle("Adapter la séance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }.tint(Theme.text)
                }
            }
            .disabled(working)
            .overlay {
                if working {
                    ProgressView("Enregistrement…")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.smallButtonRadius))
                }
            }
            .onAppear {
                guard !ready, let slot else { return }
                choice = slot.activity
                noEquipment = slot.withoutEquipment
                durationContext = store.durationContext(for: store.durationBase(for: slot))
                ready = true
            }
        }
        .presentationDetents([.large])
    }

    // MARK: Autre activité

    @ViewBuilder private func activitySection(_ slot: PlannedSession) -> some View {
        let source = store.contentSource(for: slot, choice: choice)
        let isSame = source?.id == slot.id
        let canSwap = source.map { !isSame && store.isAvailable($0) } ?? false
        // Martial cross : seulement s'il y a des exercices au sac (pas sur un cours collectif).
        let equipmentChoice = choice == .strength || (choice == .martial && (source?.hasHomeVariant ?? true))
        let unchanged = isSame && (!equipmentChoice || noEquipment == slot.withoutEquipment)

        Section {
            Group {
                // Onglets et choix qui en dépend dans une seule ligne : pas de séparateur entre eux (#73).
                VStack(alignment: .leading, spacing: Theme.blockSpacing / 2) {
                    SegmentedChoice("Activité", selection: tab,
                                    options: ActivityChoice.tabs.map { (value: $0, label: $0.label) })
                    switch choice {
                    case .strength, .martial:
                        // Martial cross aussi : à la maison, les exercices au sac passent en shadow boxing.
                        if equipmentChoice {
                            subChoice("Matériel", selection: $noEquipment,
                                      options: [(false, "Avec matériel"), (true, "Sans matériel")])
                        }
                    case .run, .stairs:
                        // Toujours les deux : on peut changer de genre de course dans les deux sens (#73).
                        subChoice("Genre de course", selection: $choice, options: ActivityChoice.runKinds)
                    }
                }

                if let warning = Self.stairsWarning(choice: choice, date: slot.dayStart, alert: store.painAlert) {
                    InfoLine(text: warning, isAlert: true)
                }

                if let source, !isSame {
                    Text("Reprend « \(source.title) », prévue \(source.dateLabel.endingSentence)")
                        .font(.coach(.subheadline))
                        .foregroundStyle(Theme.text)
                    if canSwap {
                        Toggle(isOn: $swapDates) {
                            VStack(alignment: .leading, spacing: Space.hairline) {
                                Text("Échanger les jours")
                                Text("« \(slot.title) » passe \(source.dateLabel.endingSentence)")
                                    .font(.coach(.caption))
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                        .toggleStyle(.coach)
                    }
                }

                let replace = Button {
                    run {
                        await store.adapt(slotId: slot.id, to: choice, withoutEquipment: noEquipment,
                                          swap: canSwap && swapDates)
                    }
                } label: {
                    Label(Self.buttonTitle(choice: choice, isSame: isSame, unchanged: unchanged,
                                           noEquipment: noEquipment && equipmentChoice),
                          systemImage: unchanged ? "equal.circle" : "checkmark")
                }
                .disabled(unchanged)
                // Une seule action principale par écran : celle de « Durée » quand elle est là (#1).
                if showsDuration(slot) {
                    replace.buttonStyle(.coachQuiet(color: unchanged ? Theme.muted : Theme.text))
                } else {
                    replace.buttonStyle(.coachPrimary(enabled: !unchanged))
                }
            }
            .listRowSeparator(.hidden)   // un seul bloc, comme la maquette
            .coachRow()
        } header: {
            Text("Faire autre chose à la place")
        } footer: {
            let notes = Self.activityNotes(choice: choice, isSame: isSame,
                                           noEquipment: noEquipment && (choice != .martial || (source?.hasHomeVariant ?? true)),
                                           madeTitle: source == nil
                                               ? DefaultSessions.make(choice, id: "", date: slot.date, time: nil).title
                                               : nil)
            if !notes.isEmpty { Text(notes) }
        }
    }

    /// Choix qui dépend de l'onglet, avec son petit titre gris (DESIGN.md, #73).
    private func subChoice<Value: Hashable>(_ title: String, selection: Binding<Value>,
                                            options: [(value: Value, label: String)]) -> some View {
        VStack(alignment: .leading, spacing: Theme.subChoiceTitleSpacing) {
            Text(title)
                .font(.detail)
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)   // déjà le nom du groupe pour VoiceOver
            SegmentedChoice(title, selection: selection, options: options)
        }
    }

    /// Note grise sous le bloc : matériel nécessaire, séance type proposée, variante maison.
    nonisolated static func activityNotes(choice: ActivityChoice, isSame: Bool, noEquipment: Bool,
                                          madeTitle: String?) -> String {
        var notes: [String] = []
        if let madeTitle {
            notes.append("Aucune séance de ce type dans ton plan : l'app te propose une séance type (\(madeTitle)).")
        }
        if !isSame {
            if choice == .stairs { notes.append("Il faut un escalier.") }
            if choice == .martial && !noEquipment { notes.append("Il faut un sac de frappe.") }
        }
        if choice == .strength && noEquipment {
            notes.append("Chaque exercice avec charge est remplacé par une variante maison (ex. squat lesté → squat sauté, rowing haltères → rowing sac à dos).")
        }
        if choice == .martial && noEquipment {
            notes.append("Les exercices au sac passent en shadow boxing, même durée.")
        }
        return notes.joined(separator: " ")
    }

    /// Escaliers pendant une alerte douleur (#82) : le choix reste possible, mais le coach dit ce qu'il conseille.
    nonisolated static func stairsWarning(choice: ActivityChoice, date: Date?,
                                          alert: (zone: String, logId: String, until: Date?)?) -> String? {
        guard choice == .stairs, let alert else { return nil }
        if let date, let until = alert.until, date > until { return nil }
        let end = alert.until.map { " jusqu'au \($0.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))" } ?? ""
        return "\(FeedbackText.zoneLabel(alert.zone)) : deuxième alerte en 14 jours. "
            + "Le coach déconseille les escaliers\(end)".endingSentence
    }

    /// Libellé du bouton (#72) : « avec / sans matériel » pour le renfo et le martial cross ; quand rien ne change,
    /// le bouton (inactif) dit pourquoi.
    nonisolated static func buttonTitle(choice: ActivityChoice, isSame: Bool, unchanged: Bool, noEquipment: Bool) -> String {
        if unchanged { return "C'est déjà la séance prévue" }
        guard isSame, choice.hasEquipmentChoice else { return "Remplacer" }
        return noEquipment ? "Faire sans matériel" : "Faire avec matériel"
    }

    // MARK: Durée (#1)

    /// La section « Durée » a un sens pour cette séance (pas un cours collectif, pas une séance vide).
    private func showsDuration(_ slot: PlannedSession) -> Bool {
        SessionDuration.canAdapt(store.durationBase(for: slot))
    }

    @ViewBuilder private func durationSection(_ slot: PlannedSession) -> some View {
        let base = store.durationBase(for: slot)
        if SessionDuration.canAdapt(base) {
            let planned = SessionDuration.nearestChoice(Int(SessionDuration.baseMinutes(base).rounded()))
            let current = slot.targetMinutes.map(SessionDuration.nearestChoice) ?? planned
            let minutes = durationChoice ?? current
            let preview = store.durationPreview(for: slot, minutes: minutes, context: durationContext)
            let unchanged = minutes == current
            Section {
                    VStack(alignment: .leading, spacing: Space.l) {
                        SegmentedChoice("Durée de la séance",
                                        selection: Binding(get: { minutes }, set: { durationChoice = $0 }),
                                        options: SessionDuration.choices.map { (value: $0, label: Self.minutesLabel($0)) },
                                        details: [planned: "Prévue"])
                        if let preview {
                            levelHeader(preview)
                            if let note = preview.guardNote {
                                InfoLine(text: note, isAlert: preview.level == .calm || preview.noImpact)
                            }
                            structure(preview)
                        }
                        Button {
                            run {
                                await store.adaptDuration(slotId: slot.id, minutes: minutes)
                                return nil
                            }
                        } label: {
                            Text(Self.durationButtonTitle(minutes: minutes, unchanged: unchanged,
                                                          adapted: slot.targetMinutes != nil))
                        }
                        .buttonStyle(.coachPrimary(enabled: !unchanged && preview != nil))
                        .disabled(unchanged || preview == nil)
                    }
                .listRowSeparator(.hidden)
                .coachRow()
            } header: {
                Text("Durée")
            }
        }
    }

    /// Niveau (Explosif, Intense…) et durée estimée, en grand.
    private func levelHeader(_ preview: DurationAdaptation) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: Self.levelSymbol(preview.level))
                .font(Theme.tintedIconFont)
                .foregroundStyle(preview.level == .calm ? Theme.muted : Theme.onTint)
                .frame(width: Theme.dayDot - 4, height: Theme.dayDot - 4)
                .background(preview.level == .calm ? Theme.card2 : Theme.warm, in: Circle())
                .accessibilityHidden(true)
            Text(preview.level.label)
                .font(.number)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("≈ \(preview.estimatedMinutes) min")
                .font(.text)
                .monospacedDigit()
                .foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(preview.level.label), environ \(preview.estimatedMinutes) minutes")
    }

    /// Échauffement · bloc principal · retour au calme.
    private func structure(_ preview: DurationAdaptation) -> some View {
        let main = max(0, preview.estimatedMinutes - preview.warmupMinutes - preview.cooldownMinutes)
        return VStack(alignment: .leading, spacing: Space.m) {
            structureRow("Échauffement", value: "\(preview.warmupMinutes) min")
            structureRow("Bloc principal", value: preview.mainSummary, detail: "≈ \(main) min")
            structureRow("Retour au calme", value: "\(preview.cooldownMinutes) min")
        }
    }

    private func structureRow(_ title: String, value: String, detail: String? = nil) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Text(title).font(.detail).foregroundStyle(Theme.muted).fixedSize()
                Spacer(minLength: 0)
                structureValue(value, detail: detail, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(title).font(.detail).foregroundStyle(Theme.muted)
                structureValue(value, detail: detail, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func structureValue(_ value: String, detail: String?, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: Space.hairline) {
            Text(value)
                .font(.detail.weight(detail == nil ? .regular : .semibold))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(alignment == .trailing ? .trailing : .leading)
                .fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(detail).font(.detail).monospacedDigit().foregroundStyle(Theme.muted)
            }
        }
    }

    nonisolated static func minutesLabel(_ minutes: Int) -> String {
        minutes == 60 ? "1 h" : "\(minutes) min"
    }

    /// Bouton de « Durée » : inactif quand la durée choisie est déjà celle de la séance.
    nonisolated static func durationButtonTitle(minutes: Int, unchanged: Bool, adapted: Bool) -> String {
        if unchanged { return adapted ? "C'est déjà la durée choisie" : "C'est déjà la séance prévue" }
        return "Adapter à \(minutesLabel(minutes))"
    }

    nonisolated static func levelSymbol(_ level: DurationLevel) -> String {
        switch level {
        case .explosive: return "bolt.fill"
        case .intense: return "flame.fill"
        case .normal: return "figure.run"
        case .volume: return "infinity"
        case .calm: return "leaf.fill"
        }
    }

    // MARK: Échanger avec un autre jour

    @ViewBuilder private func swapSection(_ slot: PlannedSession) -> some View {
        let candidates = swapCandidates(slot)
        if !candidates.isEmpty {
            Section {
                ForEach(candidates) { other in
                    Button {
                        run {
                            await store.swap(slot.id, with: other.id)
                            return other.id   // l'autre séance prend ce jour (#160)
                        }
                    } label: {
                        HStack(spacing: Space.m) {
                            Image(systemName: Theme.icon(for: other.type))
                                .foregroundStyle(Theme.color(for: other.type))
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: Space.hairline) {
                                Text(other.title)
                                    .font(.coach(.subheadline, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                Text("\(other.typeLabel) · \(other.dateLabel)")
                                    .font(.coach(.caption))
                                    .foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Image(systemName: "arrow.left.arrow.right")
                                .foregroundStyle(Theme.muted)
                                .accessibilityHidden(true)
                        }
                    }
                    .coachRow()
                }
            } header: {
                Text("Ou échanger avec un autre jour")
            } footer: {
                Text("Les deux séances échangent leur jour. Les courses sont reprogrammées sur la montre.")
            }
        }
    }

    // MARK: Déplacer vers un jour libre

    @ViewBuilder private func moveSection(_ slot: PlannedSession) -> some View {
        let days = freeDays(slot)
        if !days.isEmpty {
            let mine = TrainingDays.current
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.dayTileSpacing) {
                        ForEach(days, id: \.self) { day in
                            // Jour d'entraînement : petit point citron vert, et dit à VoiceOver (#73).
                            let training = !mine.isEmpty && mine.contains(TrainingDays.isoWeekday(day))
                            Button {
                                run {
                                    await store.move(slot.id, to: Day.key(day))
                                    return nil   // la séance change de jour, la fiche la suit
                                }
                            } label: {
                                VStack(spacing: Space.hairline) {
                                    Text(day.formatted(.dateTime.weekday(.abbreviated)))
                                        .font(.label)
                                        .foregroundStyle(Theme.muted)
                                    Text(day.formatted(.dateTime.day()))
                                        .font(.coach(.headline))
                                        .foregroundStyle(Theme.text)
                                    Circle()
                                        .fill(training ? Theme.accent : Color.clear)
                                        .frame(width: Theme.trainingDayDot, height: Theme.trainingDayDot)
                                }
                                .padding(.horizontal, Theme.segmentSpacing)
                                .frame(minWidth: Theme.dayTileWidth, minHeight: Theme.dayTileHeight)
                                .overlay(RoundedRectangle(cornerRadius: Theme.smallButtonRadius, style: .continuous)
                                    .strokeBorder(Theme.line, lineWidth: Theme.quietStroke))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month(.wide))
                                                + (training ? ", jour d'entraînement" : ""))
                        }
                    }
                    .padding(.vertical, Space.xs)
                }
                .coachRow()
            } header: {
                Text("Déplacer à un jour libre")
            } footer: {
                Text(TrainingDays.current.isEmpty
                     ? "Jours sans séance des 2 prochaines semaines."
                     : "Point vert : tes jours d'entraînement. Les autres restent possibles.")
            }
        }
    }

    /// Jours sans séance, d'aujourd'hui à 14 jours.
    private func freeDays(_ slot: PlannedSession) -> [Date] {
        let today = Calendar.current.startOfDay(for: .now)
        let busy = Set((store.plan?.sessions ?? []).map(\.date))
        return (0..<15).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
            .filter { !busy.contains(Day.key($0)) && Day.key($0) != slot.date }
    }

    /// Séances à venir, pas encore faites, dans les 7 jours autour de celle-ci.
    private func swapCandidates(_ slot: PlannedSession) -> [PlannedSession] {
        guard let day = slot.dayStart else { return [] }
        return (store.plan?.sessions ?? [])
            .filter { s in
                guard s.id != slot.id, store.isAvailable(s), let d = s.dayStart else { return false }
                return abs(d.timeIntervalSince(day)) <= 7 * 86_400
            }
            .sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
    }

    /// L'opération retourne la séance à afficher ensuite sur la fiche (nil = la même). Après un échange, ce
    /// n'est plus la même : sans ça, la fiche restait sur la séance partie à un autre jour et « Démarrer »
    /// lançait celle-là (#160).
    private func run(_ operation: @escaping () async -> String?) {
        working = true
        Task {
            if let id = await operation() { onShow(id) }
            working = false
            dismiss()
        }
    }
}
