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
    @Environment(\.dismiss) private var dismiss

    /// Séance principale (marquée à la main, ou lancée depuis Coach), une ou plusieurs par séance (#236).
    private var link: HealthLinks.Link? { store.healthLinks.link(for: activity.id) }

    private var linkedSession: PlannedSession? {
        store.healthLinks.session(for: activity.id).flatMap { id in store.plan?.sessions.first { $0.id == id } }
    }

    /// Séance aussi notée dans Coach : l'activité lui reste rattachée (#154).
    private var absorbedSession: PlannedSession? { store.absorbedSession(for: activity.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                header
                figures
                VStack(alignment: .leading, spacing: Space.m) {
                    Eyebrow(text: "Ton ressenti").accessibilityAddTraits(.isHeader)
                    EffortPicker(value: Binding(
                        get: { store.activityChoices.efforts[activity.id] },
                        set: { if let v = $0 { Task { await store.rateActivity(v, for: activity) } } }))
                }
                coachSection
                if store.canCorrectKind(of: activity), link == nil || linkedSession == nil {
                    // La montre s'est trompée de sport (#221) : le coach suit le type choisi ici.
                    Button { correctingKind = true } label: {
                        PlanLine(title: "Type d'activité", trailing: activity.info.label)
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
                    .accessibilityHint("Corriger le sport enregistré")
                }
                source
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: Space.s) { barNotes }
                }
            }
            .padding(.horizontal, Theme.screenMargin)
            .padding(.vertical, Space.l)
        }
        .background(Theme.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityAction(.escape) { dismiss() }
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

    /// Compte pour une séance du plan (séance du jour, ou doublon d'une séance faite dans Coach) : icône sur fond mangue.
    private var counts: Bool { isMain || absorbedSession != nil }

    /// La première séance du jour de cette séance : elle seule la remplace (#236).
    private var isFirst: Bool {
        linkedSession.map { store.healthLinks.bySession[$0.id]?.activity.id == activity.id } ?? false
    }


    // MARK: En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .top, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.hairline) {
                    Text(activity.info.label).font(.screenTitle).foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(dayLabel.capitalizedFirst).font(.strong).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                CloseButton(label: "Fermer l'activité") { dismiss() }
            }
        }
    }

    /// La mesure principale en très grand, le reste sur une ligne : mangue si elle compte pour le plan, sombre sinon.
    private var figures: some View {
        let facts = [distance == nil ? nil : "\(activity.minutes) min", activity.pace.map { "\($0) /km" },
                     activity.ascentM.flatMap { $0 >= 5 ? "\(Int($0.rounded())) m de montée" : nil },
                     activity.avgHR.map { "\(Int($0.rounded())) bpm" }].compactMap { $0 }
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(distance ?? "\(activity.minutes)").font(.hero).lineLimit(1).minimumScaleFactor(0.5)
                Text(distance == nil ? "min" : "km").font(.cardTitle)
            }
            .accessibilityElement(children: .combine)
            if !facts.isEmpty { Text(facts.joined(separator: "   ")).font(.number).fixedSize(horizontal: false, vertical: true) }
        }
        .foregroundStyle(Theme.ink(counts))
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: counts ? Theme.accent : Theme.card)
    }

    /// D'où viennent ces chiffres.
    private var source: some View {
            Label {
                Text("Enregistrée avec \(activity.sourceName) (Santé)")
            } icon: {
                Image(systemName: "heart.text.square")
            }
            .font(.detail)
            .foregroundStyle(Theme.muted)
    }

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
                    .font(.strong)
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
                SportSymbol(session.sport).foregroundStyle(Theme.text)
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
                CoachBarLine(text: "Il y a une erreur ? Dis-moi.")
                if let stairs = weekStairs { otherButton(stairs) }
                Button("Ce n'était pas ma séance") { Task { await store.unlink(activity) } }
                    .buttonStyle(.coachQuiet())
                    .accessibilityHint("Ne compte plus comme séance du jour")
                    .accessibilityIdentifier("retirer-activite")
                if store.canCorrectKind(of: activity) {
                    Button("C'était un autre sport") { correctingKind = true }.buttonStyle(.coachQuiet())
                }
            }
        } else if let session = markable {
            bar {
                CoachBarLine(text: "J'en fais quoi ?")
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
            Text("C'était ma séance")
        }
    }

    private func bar<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        BottomBar(content: content)
    }
}

/// Le coach parle au-dessus des réponses d'une barre du bas : sa bulle, sa phrase.
struct CoachBarLine: View {
    let text: String

    var body: some View {
        HStack(spacing: Space.s) {
            CoachMark(size: Theme.minTap).accessibilityHidden(true)
            Text(text).font(.strong).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Coach. \(text)")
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
    /// Séance principale de plus (#236) : icône et nom en blanc.
    var isMain = false
    /// Très grand texte : jour et durée passent sous le nom, comme `PlanLine`.
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: activity.info.symbol)
                .font(Theme.smallIconFont)
                .foregroundStyle(isMain ? Theme.text : Theme.muted)
                .frame(width: Theme.minTap / 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(activity.info.label)
                    .font(.text)
                    .foregroundStyle(isMain ? Theme.text : Theme.muted)
                if typeSize.isAccessibilitySize { Text(meta).font(.detail).foregroundStyle(Theme.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize { Text(meta).font(.detail).foregroundStyle(Theme.muted) }
            if isMain {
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
        .accessibilityValue(isMain ? "Séance du jour" : "")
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
                    Text("C'était quoi ?").font(.number).foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("Rien ne change dans Santé.")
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
                        Text("\(level.value)").font(.number).monospacedDigit()
                            .foregroundStyle(Theme.text)
                        Text(level.word).font(on ? .label : .small)
                            .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, Space.hairline)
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
