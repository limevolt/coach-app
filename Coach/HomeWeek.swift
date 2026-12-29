// HomeWeek.swift — la semaine en 7 pastilles (#40), les lignes de séance et le conseil après une douleur.

import SwiftUI

// MARK: - Semaine en pastilles

/// La semaine en 7 pastilles : pleine = faite, contour = prévue, tiret = repos, « ! » = pas faite.
/// Anneau mangue = jour affiché (il suit le jour touché) ; lettre mangue = aujourd'hui (#54).
/// Le symbole dit le sport ; la mangue dit seulement « fait » ou « jour affiché ».
struct WeekDots<MenuItems: View>: View {
    let days: [WeekOverview.Day]
    /// Jour affiché par la carte (aujourd'hui au départ).
    @Binding var selected: Date
    /// Menu contextuel d'une séance (marquer non faite, reprogrammer).
    @ViewBuilder let menu: (PlannedSession) -> MenuItems
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var taps = 0

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(days) { day in
                let isSelected = Calendar.current.isDate(day.date, inSameDayAs: selected)
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { selected = day.date }
                    taps += 1
                } label: {
                    DayDot(day: day, isSelected: isSelected)
                }
                .buttonStyle(.coachPressable)
                .contextMenu { if let session = day.main { menu(session) } }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityHint(isSelected ? "Jour affiché" : "Affiche ce jour")
                // Repère du script de captures (#201) : « jour-AAAA-MM-JJ ».
                .accessibilityIdentifier("jour-" + day.date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()))
            }
        }
        // Vibration au toucher seulement (pas au retour dans l'app).
        .sensoryFeedback(.selection, trigger: taps)
    }
}

struct DayDot: View {
    let day: WeekOverview.Day
    /// Jour affiché : anneau mangue (par défaut, aujourd'hui).
    var isSelected: Bool? = nil

    private var ringed: Bool { day.isToday }

    /// « Lu », « Ma »…
    static func shortName(_ date: Date) -> String {
        ["Lu", "Ma", "Me", "Je", "Ve", "Sa", "Di"][TrainingDays.isoWeekday(date) - 1]
    }

    var body: some View {
        VStack(spacing: Space.s) {
            dot
                .frame(width: Theme.dayDot, height: Theme.dayDot)
                .overlay(alignment: .topTrailing) { badge }
                .overlay(alignment: .bottomTrailing) { extraBadge }
            // Le jour affiché est en mangue ; aujourd'hui porte l'anneau (maquette v6).
            Text(Self.shortName(day.date))
                .font(.label)
                .foregroundStyle(isSelected ?? day.isToday ? Theme.accent : Theme.muted)
        }
        .frame(maxWidth: .infinity, minHeight: Theme.minTap)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder private var dot: some View {
        switch day.status {
        case .rest where day.race != nil && day.extras.isEmpty:
            // Jour de course : un drapeau, comme dans le calendrier.
            ring(around: Circle().fill(Theme.text)
                .overlay(Image(systemName: "flag.fill").font(Theme.iconFont).foregroundStyle(Theme.onAccent)))
        case .rest where !day.extras.isEmpty, .missed where !day.extras.isEmpty:
            // Repos ou séance prévue pas faite, mais un autre sport fait (#54, #221) : pastille grise, jamais mangue.
            // Une journée avec du sport n'a jamais l'air vide.
            ring(around: Circle().fill(Theme.extraFill)
                .overlay(Image(systemName: day.extras[0].info.symbol).font(Theme.iconFont).foregroundStyle(Theme.text)))
        case .rest:
            ZStack {
                if ringed { Circle().strokeBorder(Theme.accent, lineWidth: Theme.selectionStroke) }
                Circle()
                    .fill(ringed ? Theme.accent : Theme.track)
                    .frame(width: Theme.restDot, height: Theme.restDot)
            }
        case .done:
            ring(around: Circle().fill(Theme.accent).overlay(symbol.foregroundStyle(Theme.onAccent)))
        case .planned:
            outline.overlay(symbol.foregroundStyle(Theme.text))
        case .missed:
            // Pas faite : le sport en gris, sans alerte ni reproche (maquette v6).
            Circle().fill(Theme.extraFill).overlay(symbol.foregroundStyle(Theme.muted))
        }
    }

    private var outline: some View {
        Circle().strokeBorder(ringed ? Theme.accent : Theme.controlStroke,
                              lineWidth: ringed ? Theme.selectionStroke : Theme.controlStrokeWidth)
    }

    /// Pastille pleine ; jour affiché : anneau mangue séparé de la pastille par un filet noir.
    @ViewBuilder private func ring(around fill: some View) -> some View {
        if ringed {
            Circle().strokeBorder(Theme.accent, lineWidth: Theme.selectionStroke)
                .overlay(fill.padding(Theme.dayRingGap))
        } else {
            fill
        }
    }

    /// Symbole du sport ; celui de l'autre app quand un autre sport a remplacé la séance (#54).
    @ViewBuilder private var symbol: some View {
        if day.status == .done, let replacement = day.replacement {
            Image(systemName: replacement.info.symbol).font(Theme.iconFont)
        } else if let session = day.main {
            SportSymbol(session.sport, size: Theme.dayDotSymbol, scales: false)
        }
    }

    /// « 2 » quand le jour a plusieurs séances.
    @ViewBuilder private var badge: some View {
        if day.sessions.count > 1, day.status != .missed {
            Text("\(day.sessions.count)")
                .font(Theme.badgeTextFont)
                .foregroundStyle(Theme.bg)
                .frame(width: Theme.dotBadge, height: Theme.dotBadge)
                .background(Theme.text, in: Circle())
                .overlay(Circle().stroke(Theme.bg, lineWidth: Theme.controlStrokeWidth))
                .offset(x: 3, y: -3)
        }
    }

    /// Séance encore prévue, mais un sport déjà fait ce jour-là (#221) : petite pastille grise avec son icône.
    @ViewBuilder private var extraBadge: some View {
        if day.status == .planned, let extra = day.extras.first {
            Image(systemName: extra.info.symbol)
                .font(Theme.badgeFont)
                .foregroundStyle(Theme.text)
                .frame(width: Theme.sportBadge, height: Theme.sportBadge)
                .background(Theme.extraFill, in: Circle())
                .overlay(Circle().stroke(Theme.bg, lineWidth: Theme.controlStrokeWidth))
                .offset(x: 3, y: 3)
        }
    }

    private var accessibilityText: String {
        var text = day.date.formatted(.dateTime.weekday(.wide)).capitalized
        if day.isToday { text += ", aujourd'hui" }
        func list(_ title: String, _ activities: [HealthActivity]) -> String {
            activities.isEmpty ? "" : ". \(title) : " + activities.map { $0.info.label.localizedLowercase }.joined(separator: ", ")
        }
        let extras = list("Aussi séance du jour", day.moreMains.map(\.activity)) + list("En plus", day.extras)
        if let race = day.race { text += ", \(race.isGoal ? "ton objectif" : "course officielle") : \(race.title)" }
        if day.race != nil, day.sessions.isEmpty { return text + extras }
        guard !day.sessions.isEmpty else { return text + " : \(day.dayOff?.dayOff.reason.dayLabel ?? "repos")" + extras }
        if let replacement = day.replacement {
            return text + " : \(replacement.info.label.localizedLowercase), séance du jour à la place de « \(day.main?.title ?? "") »" + extras
        }
        let what = day.sessions.map(\.typeLabel.localizedLowercase).joined(separator: " et ")
        let titles = day.sessions.map(\.title).joined(separator: ", ")
        let plural = day.sessions.count > 1
        let state: String
        switch day.status {
        case .done: state = "fait\(plural ? "s" : "")"
        case .missed: state = "pas fait\(plural ? "s" : "")"
        default: state = "prévu\(plural ? "s" : "")"
        }
        return text + " : \(what) \(state). \(titles)" + extras
    }
}

/// Étiquette avec une petite icône (« ✓ Fait aujourd'hui »).
struct EyebrowLabelStyle: LabelStyle {
    var color: Color = Theme.muted

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.s) {
            configuration.icon.font(Theme.smallIconFont)
            configuration.title
        }
        .font(.label)
        .foregroundStyle(color)
    }
}

// MARK: - Lignes

/// Ligne simple : titre, valeur grise à droite, chevron. Séparateur sous la ligne sauf la dernière.
struct PlanLine: View {
    let title: String
    let trailing: String
    var showsSeparator = true
    /// Étiquette à la place de la valeur (« Nouveau », #191).
    var tag: String? = nil
    /// Réglage impossible pour l'instant (« Plan terminé ») : ligne atténuée.
    var enabled = true
    /// Icônes des types de séance à la place de la valeur (« Disciplines », #46).
    var types: [SessionType] = []
    /// Ligne grise sous le titre (« Modifier le plan » : l'objectif, #46).
    var subtitle: String? = nil
    /// Très grand texte : la valeur passe sous le titre (maquette #46).
    @Environment(\.dynamicTypeSize) private var typeSize
    private var valueBelow: Bool { typeSize.isAccessibilitySize && !trailing.isEmpty }

    init(session: PlannedSession, trailing: String, showsSeparator: Bool = true) {
        self.init(title: session.title, trailing: trailing, showsSeparator: showsSeparator)
    }

    /// Ligne de réglage (« Intensité   Modéré › », #46) : même rendu qu'une séance.
    init(title: String, trailing: String, showsSeparator: Bool = true, tag: String? = nil, enabled: Bool = true,
         types: [SessionType] = [], subtitle: String? = nil) {
        self.title = title
        self.trailing = trailing
        self.showsSeparator = showsSeparator
        self.tag = tag
        self.enabled = enabled
        self.types = types
        self.subtitle = subtitle
    }

    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(title)
                    .font(.strong)
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.leading)
                if let subtitle {
                    Text(subtitle).font(.detail).foregroundStyle(Theme.muted)
                }
                if valueBelow && tag == nil && types.isEmpty {
                    Text(trailing).font(.detail).foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let tag {
                OutlineTag(text: tag)
            } else if !types.isEmpty {
                HStack(spacing: Space.s) {
                    ForEach(Array(types.enumerated()), id: \.offset) { _, type in
                        SportSymbol(Sport(type)).foregroundStyle(Theme.text)
                    }
                }
                .accessibilityHidden(true)
            } else if !trailing.isEmpty && !valueBelow {
                Text(trailing)
                    .font(.detail)
                    .foregroundStyle(Theme.muted)
            }
            RowChevron()
        }
        .opacity(enabled ? 1 : Theme.unavailableOpacity)
        .padding(.vertical, Space.s)
        .frame(minHeight: Theme.rowHeight)
        .overlay(alignment: .bottom) {
            if showsSeparator { Rectangle().fill(Theme.separator).frame(height: 1) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Conseil du coach (#44, B2)

/// Deuxième douleur au même endroit en 14 jours : ce que le coach a fait, conseil de consulter,
/// et proposition de ménager la zone dans les prochains plans.
struct PainAdviceCard: View {
    @Environment(PlanStore.self) private var store
    /// Pas d'autre bouton mangue à l'écran (jour sans séance à faire) : « Ménager » devient l'action principale.
    var primary = false

    /// « le genou », « la cheville », « l'arrière de la cuisse ».
    static func withArticle(_ zone: String) -> String {
        let label = FeedbackText.zoneLabel(zone).localizedLowercase
        switch zone {
        case "ankle", "hip": return "la \(label)"
        case "hamstring": return "l'\(label)"
        default: return "le \(label)"
        }
    }

    /// « Escaliers et intervalles remplacés par un footing facile jusqu'au dimanche 6 déc. … »
    static func sentence(until: Date?) -> String {
        let end = until.map { " jusqu'au " + $0.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)) } ?? ""
        // « déc. » finit déjà par un point : pas de double point.
        let sentence = "Escaliers et intervalles remplacés par un footing facile\(end)"
        return sentence + (sentence.hasSuffix(".") ? "" : ".") + " Tu peux annuler depuis chaque séance."
    }

    var body: some View {
        if let advice = store.painAdvice {
            let spareable = BodyZone(rawValue: advice.zone) != nil
            VStack(alignment: .leading, spacing: Space.m) {
                Label("Le coach te conseille", systemImage: "exclamationmark.triangle")
                    .labelStyle(EyebrowLabelStyle(color: Theme.danger))
                    .accessibilityAddTraits(.isHeader)
                Text("\(FeedbackText.zoneLabel(advice.zone)) : deuxième alerte en 14 jours")
                    .font(.cardTitle).foregroundStyle(Theme.text)
                Text(Self.sentence(until: advice.until))
                    .font(.detail).foregroundStyle(Theme.muted)
                Label("Consulte un professionnel si la douleur persiste.", systemImage: "info.circle")
                    .font(.detail).foregroundStyle(Theme.text)
                SideBySide { buttons(advice, spareable: spareable) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .card(fill: Theme.dangerBg)
        }
    }

    @ViewBuilder private func buttons(_ advice: (zone: String, logId: String, until: Date?), spareable: Bool) -> some View {
        if spareable {
            Group {
                if primary {
                    spareButton(advice).buttonStyle(.coachPrimary(compact: true))
                } else {
                    spareButton(advice).buttonStyle(.coachQuiet())
                }
            }
            .accessibilityHint("Les prochains plans créés par le coach éviteront de la charger")
        }
        Button { store.dismissAdvice(advice.logId) } label: {
            Text(spareable ? "Pas maintenant" : "Compris")
        }
        .buttonStyle(.coachQuiet())
    }

    private func spareButton(_ advice: (zone: String, logId: String, until: Date?)) -> some View {
        Button { store.spareZone(advice.zone, advice: advice.logId) } label: {
            Text("Ménager \(Self.withArticle(advice.zone))")
        }
    }
}

extension WeekOverview {
    /// La carte du jour a un bouton principal : « Démarrer », ou « Créer un nouveau plan ».
    var hasPrimaryAction: Bool {
        guard days.first(where: \.isToday)?.dayOff == nil else { return false }
        if case .toDo = today { return true }
        return planEnded
    }
}
