// ActivityDetailView.swift — détail d'une séance enregistrée avec une autre app (#54) :
// chiffres de Santé, ressenti, et « Séance du jour » (avec « Retirer » à tout moment, #236).

import SwiftUI

struct ActivityDetailView: View {
    /// L'activité ouverte ; son type peut avoir été corrigé depuis (#221).
    let opened: HealthActivity
    private var activity: HealthActivity { store.healthActivities.first { $0.id == opened.id } ?? opened }

    init(activity: HealthActivity) { opened = activity }

    @Environment(PlanStore.self) private var store
    /// Très grand texte : les phrases du bas défilent avec le reste, seul le bouton reste fixe (#236).
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var correctingKind = false

    /// Séance principale (marquée à la main, ou lancée depuis Coach), une ou plusieurs par séance (#236).
    private var link: HealthLinks.Link? { store.healthLinks.link(for: activity.id) }

    private var linkedSession: PlannedSession? {
        store.healthLinks.session(for: activity.id).flatMap { id in store.plan?.sessions.first { $0.id == id } }
    }

    /// Séance aussi notée dans Coach : l'activité lui reste rattachée (#154).
    private var absorbedSession: PlannedSession? { store.absorbedSession(for: activity.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                header
                HStack(alignment: .top, spacing: Space.s) {
                    StatValue(value: "\(activity.minutes)", unit: "min", label: "Durée")
                    StatValue(value: activity.avgHR.map { "\(Int($0.rounded()))" } ?? "—",
                              unit: activity.avgHR == nil ? nil : "bpm", label: "FC moy.")
                    StatValue(value: distance ?? "—", unit: distance == nil ? nil : "km", label: "Distance")
                }
                if let pace = activity.pace {
                    // Course : allure en plus (#54).
                    HStack(alignment: .top, spacing: Space.s) {
                        StatValue(value: pace, unit: "/km", label: "Allure")
                    }
                }
                VStack(alignment: .leading, spacing: Space.m) {
                    Eyebrow(text: "Ton ressenti").accessibilityAddTraits(.isHeader)
                    EffortPicker(value: Binding(
                        get: { store.activityChoices.efforts[activity.id] },
                        set: { if let v = $0 { Task { await store.rateActivity(v, for: activity) } } }))
                }
                coachSection
                if store.canCorrectKind(of: activity) {
                    // La montre s'est trompée de sport (#221) : le coach suit le type choisi ici.
                    Button { correctingKind = true } label: {
                        PlanLine(title: "Type d'activité", trailing: activity.info.label)
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
                    .accessibilityHint("Corriger le sport enregistré")
                }
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: Space.s) { barNotes }
                }
            }
            .padding(.horizontal, Theme.screenMargin)
            .padding(.top, Space.s)
            .padding(.bottom, Space.xl)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .sensoryFeedback(.success, trigger: isMain) { _, now in now }
        .sheet(isPresented: $correctingKind) { ActivityKindSheet(activity: activity) }
    }

    /// Phrase au-dessus de « Retirer ».
    private func undoSentence(_ session: PlannedSession) -> String {
        // Une autre séance principale, ou la séance faite dans Coach, reste (#236).
        if store.staysDone(session.id, without: activity.id) { return "Si tu retires : « \(session.title) » reste faite." }
        if let copy = store.doneCoachCopy(for: activity) {
            return "« \(copy.title) » a déjà été refaite \(ReplacementPlanner.dayLabel(copy.date)) : elle reste faite. Le reste redevient comme avant."
        }
        if store.activityChoices.adaptations[activity.id] != nil {
            return "Si tu retires : « \(session.title) » redevient à faire et le planning redevient comme avant."
        }
        return "Si tu retires : « \(session.title) » redevient à faire."
    }

    private var distance: String? {
        guard let km = activity.distanceKm, km > 0.2 else { return nil }
        return km.formatted(.number.precision(.fractionLength(1)))
    }

    /// Séance du jour (marquée, ou lancée depuis Coach, #236).
    private var isMain: Bool { link != nil }

    /// Compte pour une séance du plan (séance du jour, ou doublon d'une séance faite dans Coach) : icône en couleur.
    private var counts: Bool { isMain || absorbedSession != nil }

    /// La première séance du jour de cette séance : elle seule la remplace (#236).
    private var isFirst: Bool {
        linkedSession.map { store.healthLinks.bySession[$0.id]?.activity.id == activity.id } ?? false
    }


    // MARK: En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.m) {
                Image(systemName: activity.info.symbol)
                    .font(Theme.tintedIconFont)
                    .foregroundStyle(counts ? Theme.onTint : Theme.muted)
                    .frame(width: Theme.dayDot - 4, height: Theme.dayDot - 4)
                    .background(counts ? tint : Theme.card2, in: Circle())
                    .accessibilityHidden(true)
                Text(activity.info.label).font(.display(30)).foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
            }
            Label {
                Text("Enregistrée avec \(activity.sourceName) (Santé) · \(dayLabel)")
            } icon: {
                Image(systemName: "heart.text.square")
            }
            .font(.detail)
            .foregroundStyle(Theme.muted)
        }
    }

    private var tint: Color { (linkedSession ?? absorbedSession).map { Theme.color(for: $0.type) } ?? Theme.muted }

    private var dayLabel: String {
        let cal = Calendar.current
        if cal.isDateInToday(activity.start) { return "aujourd'hui" }
        if cal.isDateInYesterday(activity.start) { return "hier" }
        return activity.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    // MARK: Pour le coach

    private var coachSection: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Eyebrow(text: "Pour le coach").accessibilityAddTraits(.isHeader)
            if let link, let session = linkedSession {
                // Toutes les séances du jour s'affichent pareil (#236).
                Label { Text("Séance du jour") } icon: { Image(systemName: "checkmark") }
                    .font(.coach(.body, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .labelStyle(TintedIconLabelStyle(color: Theme.accent))
                Text(!isFirst ? "Compte aussi pour « \(session.title) »."
                     : store.replaces(link, session) ? "À la place de « \(session.title) », comptée comme faite."
                     : "Compte comme « \(session.title) ».")
                    .font(.detail).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let session = absorbedSession {
                countsAs(session)
            } else {
                Text("Activité en plus : elle ne change pas ton plan.")
                    .font(.text).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func countsAs(_ session: PlannedSession) -> some View {
        Text("Compte comme « \(session.title) ».")
            .font(.text).foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Bas d'écran

    /// Séance que cette activité peut faire ou remplacer (activité en gris).
    private var markable: PlannedSession? {
        link == nil && absorbedSession == nil ? store.replaceable(for: activity) : nil
    }

    /// « Prévu aujourd'hui », « Prévu ce jour-là », ou « Prévu jeudi » (escaliers faits un autre jour, #221).
    private func plannedLabel(_ session: PlannedSession) -> String {
        let sameDay = session.startDate.map { Calendar.current.isDate($0, inSameDayAs: activity.start) } ?? true
        guard sameDay else { return "Prévu \(ReplacementPlanner.dayLabel(session.date))" }
        return Calendar.current.isDateInToday(activity.start) ? "Prévu aujourd'hui" : "Prévu ce jour-là"
    }

    /// Ce que fait le bouton du bas.
    @ViewBuilder private var barNotes: some View {
        if link != nil, let session = linkedSession {
            Text(undoSentence(session))
                .font(.detail).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        } else if let session = markable {
            Label {
                Text("\(plannedLabel(session)) : \(session.title)")
            } icon: {
                Image(systemName: Theme.icon(for: session.type)).foregroundStyle(Theme.color(for: session.type))
            }
            .font(.detail).foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            Text(store.replacementSentence(for: activity, replacing: session))
                .font(.detail).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var bottomBar: some View {
        // Séance du jour, marquée ou lancée depuis Coach : « Retirer » à tout moment (#236). (Le doublon d'une séance
        // faite dans Coach n'a pas de « Retirer » : son journal ne s'efface que par « Marquer comme non faite ».)
        if link != nil, linkedSession != nil {
            bar {
                if !typeSize.isAccessibilitySize { barNotes }
                if let stairs = weekStairs { otherButton(stairs) }
                Button {
                    Task { await store.unlink(activity) }
                } label: {
                    Text("Retirer")
                }
                .buttonStyle(.coachQuiet())
                .accessibilityHint("Ne compte plus comme séance du jour")
            }
        } else if let session = markable {
            bar {
                if !typeSize.isAccessibilitySize { barNotes }
                // Séance déjà faite : bouton discret, ce n'est plus l'action du moment (#236).
                if store.isDone(session.id) {
                    markButton(session).buttonStyle(.coachQuiet())
                } else {
                    markButton(session).buttonStyle(.coachPrimary())
                }
                // Escaliers faits un jour où autre chose était prévu (#221) : au choix.
                ForEach(store.replaceables(for: activity).dropFirst()) { other in
                    otherButton(other)
                }
            }
        }
    }

    /// Déjà séance du jour, mais des escaliers sont prévus un autre jour de la semaine (#221) : les compter pour eux.
    private var weekStairs: PlannedSession? {
        guard link?.kind == .main else { return nil }
        return store.replaceables(for: activity).first {
            $0.id != linkedSession?.id && HealthLinking.isWeekStairs(activity, $0)
        }
    }

    /// Autre séance possible pour cette activité : « Plutôt pour « Escaliers » (jeudi) ».
    private func otherButton(_ session: PlannedSession) -> some View {
        Button { Task { await store.markMain(activity, replacing: session.id) } } label: {
            Text("Plutôt pour « \(session.title) » (\(ReplacementPlanner.dayLabel(session.date)))")
        }
        .buttonStyle(.coachQuiet())
    }

    private func markButton(_ session: PlannedSession) -> some View {
        Button {
            Task { await store.markMain(activity, replacing: session.id) }
        } label: {
            Text("Compter comme séance du jour")
        }
    }

    private func bar<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        BottomBar(content: content)
    }
}

/// Étiquette dont seule l'icône est teintée (« ✓ Séance du jour »).
struct TintedIconLabelStyle: LabelStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.s) {
            configuration.icon.foregroundStyle(color)
            configuration.title
        }
    }
}

// MARK: - Ligne « En plus cette semaine »

/// Activité en plus, toute en gris : icône du sport, nom, jour et durée.
struct ExtraActivityLine: View {
    let activity: HealthActivity
    var showsSeparator = true
    /// Dans la carte d'un jour, le jour est déjà dit : durée et distance seulement.
    var showsDay = true
    /// Séance principale de plus (#236) : icône de la couleur de la séance, nom en blanc.
    var mainTint: Color? = nil
    /// Très grand texte : jour et durée passent sous le nom, comme `PlanLine`.
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: activity.info.symbol)
                .font(Theme.smallIconFont)
                .foregroundStyle(mainTint ?? Theme.muted)
                .frame(width: Theme.minTap / 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(activity.info.label)
                    .font(.text)
                    .foregroundStyle(mainTint == nil ? Theme.muted : Theme.text)
                if typeSize.isAccessibilitySize { Text(meta).font(.detail).foregroundStyle(Theme.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize { Text(meta).font(.detail).foregroundStyle(Theme.muted) }
            if mainTint != nil {
                // Repère en plus de la couleur : la coche de « ✓ Séance du jour » (#236).
                Image(systemName: "checkmark")
                    .font(Theme.smallIconFont)
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
            RowChevron()
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: Theme.rowHeight)
        .overlay(alignment: .bottom) {
            if showsSeparator { Rectangle().fill(Theme.separator).frame(height: 1) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        // La couleur ne porte pas seule l'information (DESIGN.md).
        .accessibilityValue(mainTint == nil ? "" : "Séance du jour")
    }

    /// « aujourd'hui · 55 min », « mar. · 1 h 40 »
    private var meta: String {
        let day = Calendar.current.isDateInToday(activity.start) ? "aujourd'hui"
            : activity.start.formatted(.dateTime.weekday(.abbreviated))
        let m = activity.minutes
        let duration = m >= 60 ? "\(m / 60) h \(String(format: "%02d", m % 60))" : "\(m) min"
        guard !showsDay else { return "\(day) · \(duration)" }
        if let km = activity.distanceKm, km > 0.2 {
            return "\(duration) · " + km.formatted(.number.precision(.fractionLength(1))) + " km"
        }
        return duration
    }
}

// MARK: - Type d'activité

/// « C'était quoi ? » (#221) : corriger le sport enregistré par la montre. Un appui choisit et ferme.
struct ActivityKindSheet: View {
    let activity: HealthActivity
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("C'était quoi ?").font(.coach(.title3, weight: .semibold)).foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("Le coach en tient compte. Rien ne change dans Santé.")
                        .font(.detail).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                list("Les plus courants", ActivityCatalog.frequent)
                list("Autres sports", ActivityCatalog.others)
            }
            .padding(Theme.screenMargin)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.card)
    }

    private func list(_ title: String, _ entries: [ActivityCatalog.Entry]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow(text: title).accessibilityAddTraits(.isHeader)
            ForEach(entries, id: \.key) { row($0) }
        }
    }

    private func row(_ entry: ActivityCatalog.Entry) -> some View {
        let on = entry.key == activity.kind
        return Button {
            Task { await store.correctKind(entry.key, for: activity) }
            dismiss()
        } label: {
            HStack(spacing: Space.m) {
                Image(systemName: entry.symbol)
                    .font(Theme.smallIconFont)
                    .foregroundStyle(Theme.muted)
                    .frame(width: Theme.minTap / 2)
                    .accessibilityHidden(true)
                Text(entry.label).font(.text).foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if on {
                    Image(systemName: "checkmark").font(Theme.smallIconFont).foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: Theme.rowHeight)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Ressenti

/// Feuille « Noter mon effort » d'une séance faite avec une autre app : un appui enregistre (#54).
struct EffortSheet: View {
    let activity: HealthActivity
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Ton ressenti").font(.coach(.title3, weight: .semibold)).foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Text("\(activity.info.label) · \(activity.minutes) min").font(.detail).foregroundStyle(Theme.muted)
            EffortPicker(value: Binding(
                get: { store.activityChoices.efforts[activity.id] },
                set: { if let v = $0 { Task { await store.rateActivity(v, for: activity) }; dismiss() } }))
        }
        .padding(Theme.screenMargin)
        .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Très grand texte : les 5 boutons passent en colonne, la feuille s'ouvre en grand.
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(Theme.effortSheetHeight), .medium])
        .presentationBackground(Theme.card)
    }
}

/// Ressenti en 5 gros boutons (2 Facile → 10 Max), un appui suffit (#54).
/// Le choix se voit sans la couleur : fond, contour et texte gras.
struct EffortPicker: View {
    @Binding var value: Int?

    static let levels: [(value: Int, word: String)] = [(2, "Facile"), (4, "Modéré"), (6, "Soutenu"), (8, "Dur"), (10, "Max")]

    /// Niveau le plus proche d'une note sur 10 (ancienne échelle 1 à 10).
    static func nearest(_ rpe: Int) -> Int {
        levels.min { abs($0.value - rpe) < abs($1.value - rpe) }?.value ?? 6
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.s))
        layout {
            ForEach(Self.levels, id: \.value) { level in
                let on = value.map(Self.nearest) == level.value
                Button {
                    value = level.value
                } label: {
                    VStack(spacing: Space.hairline) {
                        // Chiffre toujours blanc, mot gris sauf choisi (maquette #44).
                        Text("\(level.value)").font(.coach(.title3, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(Theme.text)
                        Text(level.word).font(.coach(.caption, weight: on ? .bold : .medium))
                            .foregroundStyle(on ? Theme.text : Theme.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: Theme.effortButtonHeight)
                    .selectableStyle(isOn: on)
                }
                .buttonStyle(.coachPressable)
                .accessibilityLabel("\(level.word), \(level.value) sur 10")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }
}
