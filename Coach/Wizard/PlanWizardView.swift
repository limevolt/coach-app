// PlanWizardView.swift — créer un plan, 100 % local (#45, #289) : les questions du coach (FirstTalk), un résumé dont
// chaque ligne s'ouvre pour corriger, puis le moteur (PlanGenerator) crée le plan, qui remplace le plan actuel.

import SwiftUI

struct PlanWizardView: View {
    /// Tout premier lancement : les sports qui s'enchaînent, puis « Moi, c'est Coach. »
    var hello = false
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PlanDraft
    @State private var talk: FirstTalk
    @State private var helloDone = false
    @State private var path: [WizardStep] = []
    @State private var confirmCancel = false
    @State private var showRestore = false

    init(hello: Bool = false) {
        self.hello = hello
        let draft = PlanDraft()
        _draft = State(initialValue: draft)
        _talk = State(initialValue: FirstTalk(draft: draft))
    }

    var body: some View {
        Group {
            if hello && !helloDone {
                FirstHello(start: { withAnimation { helloDone = true } }, restore: store.plan == nil ? { showRestore = true } : nil)
            } else if !talk.isFinished {
                FirstTalkView(talk: talk, cancel: cancel)
            } else {
                NavigationStack(path: $path) {
                    WizardStepView(step: .summary, draft: draft, path: $path, cancel: cancel, back: { withAnimation { talk.back() } },
                                   sports: orderedSports, goals: max(1, talk.goals.count), editRaces: { withAnimation { talk.reopenRaces() } },
                                   finish: { dismiss() })
                        .navigationDestination(for: WizardStep.self) { step in
                            WizardStepView(step: step, draft: draft, path: $path, cancel: cancel)
                        }
                }
            }
        }
        .environment(store)
        .task { await draft.prefillLevel() }
        .sheet(isPresented: $showRestore) { BackupRestoreSheet() }
        .confirmationDialog("Abandonner la création du plan ?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Abandonner", role: .destructive) { dismiss() }
            Button("Continuer la création", role: .cancel) {}
        } message: {
            Text("Tes choix ne seront pas gardés.")
        }
    }

    private var orderedSports: [Sport] { [Sport.run, .stairs, .cross, .strength].filter(talk.sports.contains) }

    private func cancel() {
        if talk.goals.isEmpty && !talk.canGoBack { dismiss() } else { confirmCancel = true }
    }
}

// MARK: - Résumé et corrections

private struct WizardStepView: View {
    let step: WizardStep
    @Bindable var draft: PlanDraft
    @Binding var path: [WizardStep]
    let cancel: () -> Void
    var back: () -> Void = {}
    var sports: [Sport] = []
    var goals = 1
    var editRaces: () -> Void = {}
    var finish: () -> Void = {}

    @Environment(PlanStore.self) private var store
    @State private var creating = false
    @State private var creationState: PlanCreationState = .working
    @State private var created: TrainingPlan?
    @State private var createError: String?
    @State private var confirmReplace = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(step.title)
                        .font(.screenTitle)
                        .foregroundStyle(Theme.text)
                        .accessibilityLabel(step.title)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle = step.subtitle {
                        Text(subtitle).font(.detail).foregroundStyle(Theme.muted)
                    }
                }
                content
            }
            .padding(.horizontal, Theme.screenMargin)
            .padding(.top, Space.s)
            .padding(.bottom, Theme.blockSpacing)
        }
        .scrollDismissesKeyboard(.interactively)
        // Intensité (#57) : le garde-fou sous le choix remonte au-dessus de « Continuer » (petit écran).
        .onChange(of: draft.intensity) { _, level in
            guard step == .intensity, draft.intensityNote(for: level) != nil else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(100)) // après l'affichage du message
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { proxy.scrollTo(level, anchor: .bottom) }
            }
        }
        }
        .background(Theme.bg.ignoresSafeArea())
        .wizardTopBar()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if step == .summary {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: back) { Image(systemName: "chevron.left") }.accessibilityLabel("Dernière question").disabled(creating)
                }
            }
            // « Annuler » toujours à droite, en blanc (maquette validée).
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: cancel) {
                    Text("Annuler").font(.text).foregroundStyle(Theme.text)
                }
                .disabled(creating)
            }
        }
        // Pendant la création : ni retour ni annulation (le plan serait remplacé quand même).
        .navigationBarBackButtonHidden(creating)
        .interactiveDismissDisabled(creating)
        .safeAreaInset(edge: .bottom) { bottomBar }
        // Écran d'attente « Le coach prépare ton plan » par-dessus l'étape, barres du haut cachées.
        .overlay {
            if creating {
                PlanCreationView(state: creationState, sports: sports, sessions: created?.sessions.count,
                                 weeks: created.map(Self.weeks), goals: goals, retry: create, edit: { creating = false }, start: finish)
                    .transition(.opacity)
            }
        }
        .toolbar(creating ? .hidden : .automatic, for: .navigationBar)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: creating)
        .confirmationDialog("Remplacer ton plan actuel ?", isPresented: $confirmReplace, titleVisibility: .visible) {
            Button("Remplacer mon plan", role: .destructive) { create() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le plan en cours est archivé sur ton iPhone. Tes séances faites sont conservées.")
        }
    }

    // MARK: Bas de l'écran

    private var bottomBar: some View {
        let issue = draft.blockingIssue(at: step)
        return VStack(spacing: Space.m) {
            if let createError {
                InfoLine(text: createError, isAlert: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let issue {
                Text(issue.message).font(.detail).foregroundStyle(Theme.muted)
            }
            Button {
                if step == .summary {
                    if store.plan != nil { confirmReplace = true } else { create() }
                } else {
                    path.removeAll()
                }
            } label: {
                // Pendant la création, l'écran d'attente recouvre ce bouton (#68).
                Text(step == .summary ? (store.plan == nil ? "Crée mon plan" : "Remplacer mon plan") : "C'est bon")
            }
            .buttonStyle(.coachPrimary(enabled: issue == nil))
            .disabled(issue != nil || creating)
        }
        .padding(.horizontal, Theme.screenMargin)
        .padding(.top, Space.m)
        .padding(.bottom, Space.s)
        .background(Theme.bg)
        // Fondu au-dessus du bouton (maquette #45 / #57) : la dernière ligne n'est pas coupée net.
        .background(alignment: .top) {
            LinearGradient(colors: [Theme.bg.opacity(0), Theme.bg], startPoint: .top, endPoint: .bottom)
                .frame(height: Theme.bottomFadeHeight)
                .offset(y: -Theme.bottomFadeHeight)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .objective: ObjectiveStep(draft: draft)
        case .disciplines: DisciplinesStep(draft: draft)
        case .availability: AvailabilityStep(draft: draft)
        case .equipment: EquipmentStep(draft: draft)
        case .level: LevelStep(draft: draft)
        case .intensity: IntensityStep(draft: draft)
        case .summary: SummaryStep(draft: draft, path: $path, editRaces: editRaces)
        }
    }

    // MARK: Création

    /// Attente maximale du calcul du plan (normalement moins d'une seconde).
    static let generationTimeout: Duration = .seconds(10)
    /// Durée minimale de l'écran d'attente : le temps de l'anneau de la maquette.
    static let minimumWaiting: Duration = .seconds(PlanCreationView.duration + 0.6)

    /// Semaines couvertes par le plan, de sa première à sa dernière séance.
    static func weeks(_ plan: TrainingPlan) -> Int {
        let cal = PlanWeeks.calendar()
        let days = plan.sessions.compactMap(\.dayStart)
        guard let first = days.min(), let last = days.max() else { return 0 }
        return (cal.dateComponents([.weekOfYear], from: PlanWeeks.start(of: first, calendar: cal), to: PlanWeeks.start(of: last, calendar: cal)).weekOfYear ?? 0) + 1
    }

    private func create() {
        if creating && creationState == .working { return }
        creating = true
        creationState = .working
        createError = nil
        created = nil
        let settings = draft.settings()
        var newProfile = draft.profile
        newProfile.ageBandFrom = nil   // nouveau plan : l'âge compte dès le début
        let profile = newProfile
        let start = draft.startingPoint
        let memory = CoachStorage.loadMemory()
        let started = ContinuousClock.now
        Task {
            do {
                // Garde-fou : le calcul est local et rapide ; s'il ne finit pas, on le dit au lieu de tourner sans fin.
                let result = await Deadline.value(within: Self.generationTimeout) {
                    await Task.detached(priority: .userInitiated) {
                        Result { try PlanGenerator(settings: settings, profile: profile, memory: memory, start: start).generate() }
                    }.value
                }
                guard let result else {
                    creationState = .failed("Le coach n'a pas réussi à créer le plan. Réessaie, ou change un réglage (jours, disciplines).")
                    return
                }
                let generated = try result.get()
                created = generated.plan
                // Réglages et profil d'abord : en cas d'échec, le plan actuel n'est pas remplacé.
                try CoachStorage.save(settings: settings, profile: profile)
                // Réglages › Mes jours d'entraînement affiche les jours choisis ici (#106).
                if !DemoMode.isOn { TrainingDays.adopt(settings) }
                let waited = ContinuousClock.now - started
                if waited < Self.minimumWaiting { try? await Task.sleep(for: Self.minimumWaiting - waited) }
                // La montre est mise à jour en arrière-plan : on n'attend pas sa réponse ici.
                try await store.apply(generated.plan)
                store.markEngineVersion(planId: generated.plan.planId)
                withAnimation(.easeInOut(duration: 0.4)) { creationState = .ready }
            } catch PlanGeneratorError.invalidSettings(let issues) {
                // Réglage à corriger : retour à l'étape, message au-dessus du bouton.
                createError = issues.first?.message ?? "Réglages incomplets."
                creating = false
            } catch {
                creationState = .failed("Impossible de créer le plan : \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - Étape 1 : objectif

private struct ObjectiveStep: View {
    @Bindable var draft: PlanDraft
    @State private var showCalendar = false
    @FocusState private var nameFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            SegmentedChoice("Type d'objectif", selection: $draft.hasEvent,
                            options: [(true, "Une date à viser"), (false, "Être en forme")])

            if draft.hasEvent {
                WizardSection(title: "Événement") {
                    TextField("Nom de la course ou de l'épreuve", text: $draft.eventName)
                        .textInputAutocapitalization(.sentences)
                        .focused($nameFocused)
                        .submitLabel(.next)
                        // « Suivant » sur le clavier : on passe directement à la date (#99).
                        .onSubmit { toggleCalendar(open: true, proxy: proxy) }
                        .fieldStyle()
                }
                WizardSection(title: "Date") {
                    Button { toggleCalendar(open: !showCalendar, proxy: proxy) } label: {
                        HStack {
                            Text(draft.eventDate.formatted(.dateTime.weekday(.wide).day().month(.wide).year()).capitalizingFirst)
                                .foregroundStyle(Theme.text)
                            Spacer(minLength: Space.s)
                            if let weeksLine { Text(weeksLine).font(.detail).foregroundStyle(Theme.muted) }
                        }
                        .fieldStyle()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(showCalendar ? "Masquer le calendrier" : "Choisir la date")
                    if showCalendar {
                        DatePicker("Date de l'événement", selection: $draft.eventDate, in: draft.earliestEventDate...,
                                   displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .tint(Theme.accent)
                            .id(Self.calendarID)
                    }
                }
                if let warning = draft.settings().warnings().first(where: { $0 == .shortPlan || $0 == .maintenanceOnly }) {
                    Label(warning.message, systemImage: "info.circle")
                        .font(.detail)
                        .foregroundStyle(Theme.muted)
                }
            } else {
                Text("Pas de date : le coach enchaîne des cycles de 4 semaines (3 de progression, 1 plus légère) et ajuste en continu.")
                    .font(.text)
                    .foregroundStyle(Theme.text)
            }
        }
        }
    }

    private static let calendarID = "calendrier"

    /// Toucher « Date » avec le clavier ouvert (#99) : le calendrier s'ouvrait sous le clavier, invisible.
    /// On ferme d'abord le clavier, puis on fait défiler jusqu'au calendrier.
    private func toggleCalendar(open: Bool, proxy: ScrollViewProxy) {
        let keyboardWasOpen = nameFocused
        nameFocused = false
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { showCalendar = open }
        guard open else { return }
        Task { @MainActor in
            // Le temps que le clavier se ferme et que le calendrier s'affiche.
            try? await Task.sleep(for: .milliseconds(keyboardWasOpen ? 350 : 100))
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { proxy.scrollTo(Self.calendarID, anchor: .bottom) }
        }
    }

    private var weeksLine: String? {
        let s = draft.settings()
        guard let first = s.firstDay(today: .now), let event = s.objective.eventDate else { return nil }
        let weeks = PlanCalendar.weeks(firstDay: first, eventDate: event).count
        return "dans \(weeks) semaine\(weeks > 1 ? "s" : "")"
    }
}

// MARK: - Étape 2 : disciplines

/// Étape « Tes disciplines », reprise par la feuille Disciplines de « Modifier le plan » (#46).
struct DisciplinesStep: View {
    @Bindable var draft: PlanDraft
    /// « Ta discipline principale » : seulement dans l'assistant (#46 : l'objectif fixe les priorités).
    var showsPrincipal = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            VStack(spacing: 0) {
                ForEach(CoachModuleID.allCases, id: \.self) { module in
                    moduleRow(module)
                    if module != CoachModuleID.allCases.last { Divider().overlay(Theme.separator) }
                }
            }
            if showsPrincipal && draft.activeModules.count > 1 {
                WizardSection(title: "Ta discipline principale", footer: "Les autres servent de complément.") {
                    ChipFlow {
                        ForEach(draft.activeModules, id: \.self) { module in
                            SelectChip(title: module.label, isOn: draft.principal == module) { draft.principal = module }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func moduleRow(_ module: CoachModuleID) -> some View {
        let on = draft.isActive(module)
        VStack(alignment: .leading, spacing: Space.m) {
            Button {
                // Accordéon : les variantes se déplient en douceur (simple fondu si « Réduire les animations »).
                withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .snappy(duration: 0.25)) {
                    draft.toggle(module)
                }
            } label: {
                HStack(spacing: Space.m) {
                    SportSymbol(Sport(module.sessionType), size: Theme.tileSymbol)
                        .foregroundStyle(Theme.text)
                        .frame(width: Space.xxl)
                    Text(module.label).font(.strong).foregroundStyle(Theme.text)
                    Spacer()
                    CoachCheckbox(isOn: on)
                }
                .frame(minHeight: Theme.rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: on)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityHint(on ? "Décocher replie les choix" : "Cocher affiche les choix")

            if on {
                VStack(alignment: .leading, spacing: Space.m) {
                    ChipFlow {
                        ForEach(module.variants, id: \.self) { variant in
                            SelectChip(title: variant.label, isOn: draft.modules[module]?.variants.contains(variant) == true) {
                                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { draft.toggle(variant) }
                            }
                        }
                    }
                    if module == .martialCross && draft.modules[.martialCross]?.hasClass == true { classRows }
                    // Matériel du martial cross seul (#224) : toujours dans l'assistant ; dans « Modifier le plan »,
                    // seulement s'il manque une machine.
                    if module == .martialCross && draft.martialSolo && (showsPrincipal || !draft.hasCardioMachine) {
                        InfoLine(text: "Sac de frappe indispensable, tapis de course ou rameur conseillé.")
                    }
                }
                .padding(.leading, Theme.dayDot + 8)
                .padding(.bottom, Space.l)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .clipped()
    }

    /// Cours collectif : jour et heure (maquette : deux lignes sous les pastilles).
    @ViewBuilder private var classRows: some View {
        let day = Binding<Int>(
            get: { draft.modules[.martialCross]?.classDay ?? 4 },
            set: { draft.modules[.martialCross]?.classDay = $0 })
        let time = Binding<Date>(
            get: { Self.date(from: draft.modules[.martialCross]?.classTime) },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                draft.modules[.martialCross]?.classTime = String(format: "%02d:%02d", c.hour ?? 19, c.minute ?? 0)
            })
        VStack(spacing: 0) {
            Menu {
                Picker("Jour du cours", selection: day) {
                    ForEach(1...7, id: \.self) { Text(TrainingDays.names[$0 - 1].capitalized).tag($0) }
                }
            } label: {
                HStack {
                    Text("Jour du cours").font(.text).foregroundStyle(Theme.text)
                    Spacer()
                    Text(TrainingDays.names[min(max(day.wrappedValue, 1), 7) - 1].capitalized)
                        .font(.text).foregroundStyle(Theme.muted)
                    Image(systemName: "chevron.up.chevron.down").font(Theme.chevronFont).foregroundStyle(Theme.chevron)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: Theme.rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke)
            DatePicker(selection: time, displayedComponents: .hourAndMinute) {
                Text("Heure du cours").font(.text).foregroundStyle(Theme.text)
            }
            .tint(Theme.accent)
            .frame(minHeight: Theme.rowHeight)
        }
        .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
    }

    static func date(from time: String?) -> Date {
        let parts = (time ?? "19:00").split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: parts.first ?? 19, minute: parts.count > 1 ? parts[1] : 0,
                                     second: 0, of: .now) ?? .now
    }
}

// MARK: - Étape 3 : disponibilités

private struct AvailabilityStep: View {
    @Bindable var draft: PlanDraft

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            WizardSection(title: "Jours possibles", footer: daysFooter) {
                DayGrid(selection: $draft.trainingDays)
            }
            WizardSection(title: "Durée") { SessionDurationFields(draft: draft) }
            if draft.needsGymDays && !draft.gymDayChoices.isEmpty {
                WizardSection(title: "Jours à la salle",
                              footer: "Renfo en salle et martial cross (sac de frappe) ces jours-là.") {
                    DayGrid(selection: $draft.gymDays, days: draft.gymDayChoices)
                }
            }
            WizardSection(title: "Organisation") {
                Toggle(isOn: $draft.allowTwoSessionsPerDay) {
                    VStack(alignment: .leading, spacing: Space.hairline) {
                        Text("Deux séances le même jour").font(.text).foregroundStyle(Theme.text)
                        Text("Le coach peut placer un renfo juste après une course.")
                            .font(.detail).foregroundStyle(Theme.muted)
                    }
                }
                .toggleStyle(.coach)
                RestDayMiniToggle(isOn: $draft.restDayMini)
            }
        }
    }

    private var daysFooter: String? {
        let n = draft.trainingDays.count
        guard n > 0 else { return nil }
        return n == 7 ? "7 jours : le coach garde quand même un jour de repos." : "\(n) jour\(n > 1 ? "s" : "")."
    }

    static func label(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : (minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60)")
    }
}


/// Durée par séance et plafond de la sortie longue : assistant et feuille « Durée des séances » (#46).
struct SessionDurationFields: View {
    @Bindable var draft: PlanDraft

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SegmentedChoice("Durée par séance", selection: $draft.sessionMinutes,
                            options: PlanSettings.sessionMinuteChoices.map { (value: $0, label: Self.label($0)) })
            if draft.isActive(.run) {
                Menu {
                    Picker("Sortie longue jusqu'à", selection: longRun) {
                        Text("Automatique (\(Self.label(draft.settings().defaultLongRunMinutes)))").tag(0)
                        ForEach(PlanSettings.longRunMinuteChoices.filter { $0 >= draft.sessionMinutes }, id: \.self) {
                            Text(Self.label($0)).tag($0)
                        }
                    }
                } label: {
                    HStack(spacing: Space.s) {
                        Text("Sortie longue jusqu'à").font(.text).foregroundStyle(Theme.text)
                        Spacer(minLength: Space.s)
                        Text(Self.label(draft.longRunMinutes ?? draft.settings().defaultLongRunMinutes))
                            .font(.text).foregroundStyle(Theme.muted)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(Theme.chevronFont).foregroundStyle(Theme.chevron)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: Theme.rowHeight)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .onChange(of: draft.sessionMinutes) { _, minutes in
            if let long = draft.longRunMinutes, long < minutes { draft.longRunMinutes = PlanSettings.longRunMinuteChoices.first { $0 >= minutes } }
        }
    }

    private var longRun: Binding<Int> {
        Binding(get: { draft.longRunMinutes ?? 0 }, set: { draft.longRunMinutes = $0 == 0 ? nil : $0 })
    }

    static func label(_ minutes: Int) -> String { AvailabilityStep.label(minutes) }
}

// MARK: - Étape 4 : matériel

/// Étape « Ton matériel », reprise par la feuille Matériel de « Modifier le plan » (#46).
struct EquipmentStep: View {
    @Bindable var draft: PlanDraft

    static let home: [Equipment] = [.dumbbells, .kettlebell, .bands, .pullUpBar, .jumpRope, .medicineBall, .bench, .mat,
                                    .punchingBag, .treadmill, .rower]
    static let gym: [Equipment] = [.punchingBag, .rower, .treadmill, .barbell, .machines]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            if draft.missingGymDay && !draft.gymDayChoices.isEmpty {
                WizardSection(title: "Jours à la salle", footer: "Choisis au moins un jour, ou un sac de frappe à la maison.") {
                    DayGrid(selection: $draft.gymDays, days: draft.gymDayChoices)
                }
            }
            WizardSection(title: "À la maison") {
                ChipFlow { ForEach(Self.home, id: \.self) { chip($0, in: \.homeEquipment) } }
            }
            if draft.needsGymDays || draft.modules[.strength] != nil {
                WizardSection(title: "À la salle", footer: "Décoche ce qui manque dans ta salle.") {
                    ChipFlow { ForEach(Self.gym, id: \.self) { chip($0, in: \.gymEquipment) } }
                }
            }
            // #224 : après la dernière liste ; masquée tant que le sac de frappe bloque (jours à la salle, en haut).
            if let note = draft.cardioFallbackNote, !(draft.missingGymDay && !draft.trainingDays.isEmpty) {
                InfoLine(text: note)
            }
            if draft.usesStairs {
                StaircasesSection(draft: draft)
            }
            WizardSection(title: "À ménager (facultatif)") {
                ChipFlow {
                    ForEach(BodyZone.allCases, id: \.self) { zone in
                        SelectChip(title: zone.label, isOn: draft.profile.sparedZones.contains(zone)) {
                            if draft.profile.sparedZones.contains(zone) { draft.profile.sparedZones.remove(zone) }
                            else { draft.profile.sparedZones.insert(zone) }
                        }
                    }
                }
            }
            WizardSection(title: "Ton âge (facultatif)",
                          footer: "À partir de 50 ans, le volume de course monte un peu plus doucement. L'intensité ne baisse pas.") {
                ChipFlow {
                    ForEach(AgeBand.allCases, id: \.self) { age in
                        SelectChip(title: age.label, isOn: draft.profile.ageBand == age) {
                            draft.profile.ageBand = draft.profile.ageBand == age ? nil : age
                        }
                    }
                }
            }
        }
    }

    private func chip(_ equipment: Equipment, in key: WritableKeyPath<AthleteProfile, Set<Equipment>>) -> some View {
        let on = draft.profile[keyPath: key].contains(equipment)
        return SelectChip(title: equipment.label, isOn: on) {
            if on { draft.profile[keyPath: key].remove(equipment) } else { draft.profile[keyPath: key].insert(equipment) }
        }
    }

    static func describe(_ s: Staircase) -> String {
        if let climb = s.climbSec, climb > 0 { return Durations.label(climb) }
        if let steps = s.steps { return "\(steps) marches" }
        return ""
    }
}


/// « Mes escaliers » : assistant (étape Matériel) et feuilles Disciplines / Matériel de « Modifier le plan » (#46).
struct StaircasesSection: View {
    @Bindable var draft: PlanDraft
    @State private var addingStairs = false

    var body: some View {
        WizardSection(title: "Mes escaliers") {
            VStack(spacing: 0) {
                ForEach(draft.profile.staircases) { stairs in
                    HStack {
                        Text(stairs.name).font(.text).foregroundStyle(Theme.text)
                        Spacer()
                        Text(Self.describe(stairs)).font(.detail).foregroundStyle(Theme.muted)
                        Button(role: .destructive) {
                            draft.profile.staircases.removeAll { $0.id == stairs.id }
                        } label: {
                            Image(systemName: "trash")
                                .font(Theme.smallIconFont)
                                .foregroundStyle(Theme.danger)
                                .frame(width: Theme.minTap, height: Theme.minTap)
                        }
                        .accessibilityLabel("Supprimer \(stairs.name)")
                    }
                    .frame(minHeight: Theme.rowHeight)
                    Divider().overlay(Theme.separator)
                }
                Button { addingStairs = true } label: {
                    Label("Ajouter un escalier", systemImage: "plus")
                        .font(.text)
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, minHeight: Theme.rowHeight, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .pageOrSheet(isPresented: $addingStairs) {
            StaircaseEditor { draft.profile.staircases.append($0) }
        }
    }

    static func describe(_ s: Staircase) -> String { EquipmentStep.describe(s) }
}

/// Feuille « Nouvel escalier » : Annuler / Ajouter en haut (le clavier ne cache rien). Une page dans les Réglages.
private struct StaircaseEditor: View {
    let add: (Staircase) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.opensAsPage) private var asPage
    @State private var name = ""
    @State private var byTime = false
    @State private var value = ""

    var body: some View {
        if asPage { page } else { NavigationStack { page }.presentationDetents([.medium]) }
    }

    private var page: some View {
        Form {
            Section("Nom") {
                TextField("Escalier du parc", text: $name)
            }
            Section {
                SegmentedChoice("Je connais", selection: $byTime,
                                options: [(false, "Marches"), (true, "Temps de montée")])
                HStack {
                    TextField(byTime ? "Secondes" : "Nombre de marches", text: $value)
                        .keyboardType(.numberPad)
                        .font(.number)
                    Text(byTime ? "s" : "marches").font(.detail).foregroundStyle(Theme.muted)
                }
            } footer: {
                Text(byTime ? "Le temps pour le monter tranquillement, sans t'arrêter." : "")
            }
        }
        .themedForm()
        .navigationTitle("Nouvel escalier")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !asPage { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Ajouter") {
                    let n = Int(value)
                    add(Staircase(id: UUID().uuidString, name: name.trimmingCharacters(in: .whitespaces),
                                  steps: byTime ? nil : n, climbSec: byTime ? n : nil))
                    dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (Int(value) ?? 0) <= 0)
            }
        }
    }
}

// MARK: - Étape 5 : niveau

private struct LevelStep: View {
    @Bindable var draft: PlanDraft

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            VStack(spacing: Space.m) {
                RadioRow(title: "Mes séances dans Santé", detail: healthDetail, isOn: draft.startLevel == .health) {
                    draft.startLevel = .health
                    readHealth()
                }
                RadioRow(title: "Une séance test",
                         detail: "Placée la première semaine : 6 minutes à fond après l'échauffement. Le coach en déduit ton niveau.",
                         isOn: draft.startLevel == .test) {
                    draft.startLevel = .test
                }
            }
            Text(draft.isActive(.run)
                 ? "Dans les deux cas, le coach ajuste ton niveau après chaque séance."
                 : "Sans course à pied, le niveau sert peu au départ : le coach ajuste au fil des séances.")
                .font(.detail).foregroundStyle(Theme.muted)
        }
        .onAppear {
            if draft.startLevel == .health && draft.healthState == .notAsked { readHealth() }
        }
    }

    private var healthDetail: String {
        switch draft.healthState {
        case .notAsked: return "Le coach lit tes séances des 8 dernières semaines. Tes données restent sur ton iPhone."
        case .reading: return "Lecture de Santé…"
        case .found:
            return "\(Int((draft.healthRunMinutes ?? 0).rounded())) min de course par semaine en moyenne sur 8 semaines."
        case .nothing: return "Aucune course trouvée (ou accès refusé) : une séance test sera prévue."
        }
    }

    private func readHealth() { Task { await draft.readHealth() } }
}

extension PlanDraft {
    /// Séances des 8 dernières semaines. `asking` : demande l'accès s'il ne l'a jamais été.
    func readHealth(asking: Bool = true) async {
        guard healthState != .reading else { return }
        // Captures (mode démo) : jamais de Santé.
        guard !DemoMode.isOn else { healthState = .nothing; return }
        healthState = .reading
        let reader = HealthReader()
        if asking { try? await reader.requestAuthorization() }
        // Les deux lectures avant de les afficher : le niveau conseillé ne bouge pas sous les yeux.
        async let runMinutes = reader.averageRunMinutesPerWeek()
        async let sessions = reader.averageSessionsPerWeek()
        async let longest = reader.longestRunMinutes()
        let (minutes, perWeek, longestRun) = await (runMinutes, sessions, longest)
        healthLongestRun = longestRun
        healthSessions = perWeek
        healthRunMinutes = minutes
        healthState = minutes == nil ? .nothing : .found
    }

    /// Accès à Santé déjà donné : le niveau vient de tes séances, sans rien demander ; sinon la séance test.
    func prefillLevel() async {
        guard !DemoMode.isOn, healthState == .notAsked, await HealthReader().wasReadRequested() else { return }
        await readHealth(asking: false)
        if healthState == .found { startLevel = .health }
    }
}

// MARK: - Étape 6 : intensité (#57)

private struct IntensityStep: View {
    @Bindable var draft: PlanDraft

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            VStack(spacing: Space.m) {
                ForEach(PlanIntensity.allCases, id: \.self) { level in
                    RadioRow(title: level.label, detail: level.summary, isOn: draft.intensity == level,
                             tag: level == draft.recommendedIntensity ? "Conseillé" : nil,
                             bars: level.level,
                             note: draft.intensity == level ? draft.intensityNote(for: level) : nil) {
                        draft.intensity = level
                    }
                    .id(level)
                }
            }
            Text("Tu pourras la changer en cours de plan.")
                .font(.detail).foregroundStyle(Theme.muted)
        }
        .sensoryFeedback(.selection, trigger: draft.intensity)
        // Le choix affiché est figé à l'arrivée sur l'étape (le conseil peut encore changer d'étiquette).
        .onAppear { if draft.chosenIntensity == nil { draft.chosenIntensity = draft.recommendedIntensity } }
    }
}

// MARK: - Étape 7 : récapitulatif

private struct SummaryStep: View {
    @Bindable var draft: PlanDraft
    @Binding var path: [WizardStep]
    let editRaces: () -> Void

    var body: some View {
        let s = draft.settings()
        let top = hero(s)
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                    Text(top.value).font(.hero).foregroundStyle(Theme.text).monospacedDigit()
                    Text(top.unit).font(.text).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
                Text(phases(s)).font(.detail).foregroundStyle(Theme.muted)
                if let conflict = RaceTalk.conflict(in: s, inPlan: false) {
                    Label(conflict, systemImage: "info.circle").font(.detail).foregroundStyle(Theme.muted)
                }
                ForEach(s.warnings(), id: \.message) { w in
                    Label(w.message, systemImage: "info.circle").font(.detail).foregroundStyle(Theme.muted)
                }
            }
            VStack(spacing: 0) {
                row("Objectif", value: objectiveLabel(s), step: .objective)
                if s.goalRace != nil { row("Courses officielles", value: racesLabel, action: editRaces) }
                row("Disciplines", value: s.activeModules.map(\.label).joined(separator: ", "), step: .disciplines)
                row("Jours", value: "\(s.effectiveTrainingDays.count) par semaine · \(AvailabilityStep.label(s.sessionMinutes))", step: .availability)
                row("Matériel", value: equipmentLabel, step: .equipment)
                row("Niveau de départ", value: levelLabel, step: .level)
                row("Intensité", value: intensityLabel, step: .intensity)
            }
            WizardSection(title: "Nom du plan") {
                TextField(draft.suggestedName, text: Binding(
                    get: { draft.nameEdited ? draft.name : draft.suggestedName },
                    set: { draft.name = $0; draft.nameEdited = true }))
                    .fieldStyle()
            }
            WizardSection(title: "Description (facultatif)") {
                TextField("Une note pour toi…", text: $draft.notes, axis: .vertical)
                    .lineLimit(3...6)
                    .padding(.vertical, Theme.fieldPadding)
                    .fieldStyle()
            }
        }
    }

    private func hero(_ s: PlanSettings) -> (value: String, unit: String) {
        if let first = s.firstDay(today: .now), let event = s.objective.eventDate {
            let n = PlanCalendar.weeks(firstDay: first, eventDate: event).count
            return ("\(n)", "semaine\(n > 1 ? "s" : "") jusqu'au \(event.formatted(.dateTime.day().month(.wide).year()))")
        }
        let days = WeekComposer.usableDays(s).count
        return ("\(days)", "jour\(days > 1 ? "s" : "") d'entraînement par semaine")
    }

    private func phases(_ s: PlanSettings) -> String {
        guard let first = s.firstDay(today: .now), let event = s.objective.eventDate else {
            return "Cycles de 4 semaines, sans date de fin"
        }
        var parts: [(TrainingPhase, Int)] = []
        for w in PlanCalendar.weeks(firstDay: first, eventDate: event) {
            if let last = parts.last, last.0 == w.phase { parts[parts.count - 1].1 += 1 } else { parts.append((w.phase, 1)) }
        }
        return parts.map { "\($0.0.label) \($0.1)" }.joined(separator: " · ")
    }

    private func objectiveLabel(_ s: PlanSettings) -> String {
        if case .event(let name, _) = s.objective {
            return name.isEmpty ? (s.objective.eventDate?.formatted(.dateTime.day().month(.abbreviated).year()) ?? "Une date") : name
        }
        return "Être en forme"
    }

    /// « Intense (début en Soutenu) » quand le garde-fou s'applique (#57).
    private var intensityLabel: String {
        let ceiling = PlanIntensity.startCeiling(sessionsPerWeek: draft.historySessions)
        let level = draft.intensity
        return level > ceiling ? "\(level.label) (début en \(ceiling.label))" : level.label
    }

    private var levelLabel: String {
        if draft.usesHealthData { return "Santé" }
        if draft.startLevel == .health { return "Séance test (rien trouvé dans Santé)" }
        return "Séance test"
    }

    private var equipmentLabel: String {
        var parts: [String] = []
        if !draft.profile.homeEquipment.isEmpty { parts.append("maison") }
        if !draft.gymDays.intersection(draft.gymDayChoices).isEmpty { parts.append("salle") }
        let stairs = draft.usesStairs ? draft.profile.staircases.count : 0
        if stairs > 0 { parts.append("\(stairs) escalier\(stairs > 1 ? "s" : "")") }
        return parts.isEmpty ? "Sans matériel" : parts.joined(separator: " · ").capitalizingFirst
    }

    private var racesLabel: String {
        switch draft.races.count {
        case 0: "Aucune"
        case 1: draft.races[0].title
        default: "\(draft.races.count) courses"
        }
    }

    private func row(_ title: String, value: String, step: WizardStep) -> some View { row(title, value: value) { path = [step] } }

    private func row(_ title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                Text(title).font(.text).foregroundStyle(Theme.text)
                Spacer(minLength: Space.s)
                Text(value).font(.detail).foregroundStyle(Theme.muted).multilineTextAlignment(.trailing)
                RowChevron()
            }
            .frame(minHeight: Theme.rowHeight)
            // Séparateur horizontal (un Divider dans une HStack serait vertical).
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Modifier")
    }
}

private extension String {
    var capitalizingFirst: String { prefix(1).uppercased() + dropFirst() }
}

private extension View {
    /// Haut de l'écran lisible quand le contenu défile : bord net sous iOS 26 (Liquid Glass, barre native),
    /// fond de l'app avant.
    @ViewBuilder func wizardTopBar() -> some View {
        if #available(iOS 26, *) {
            self.scrollEdgeEffectStyle(.hard, for: .top)
        } else {
            self.toolbarBackground(Theme.bg, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
        }
    }
}
