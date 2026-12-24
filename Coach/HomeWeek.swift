// HomeWeek.swift — éléments de l'accueil, nouvelle ambiance (#40, version pastilles) :
// héros « séances faites », semaine en 7 pastilles, carte du jour, lignes « À venir ».

import SwiftUI

// MARK: - Héros

/// Le seul gros chiffre de l'écran : séances faites / prévues, en dégradé (progression).
/// Semaine à venir (#164) : seulement le nombre de séances prévues, en blanc (le dégradé dit la progression).
struct WeekHero: View {
    let done: Int
    let planned: Int
    var upcoming = false

    var body: some View {
        VStack(spacing: Space.hairline) {
            Group {
                if upcoming {
                    Text("\(planned)").foregroundStyle(Theme.text)
                } else {
                    Text("\(done) / \(planned)").foregroundStyle(Theme.heroGradient)
                }
            }
            .font(.hero)
            .tracking(-2)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Eyebrow(text: upcoming ? (planned > 1 ? "Séances prévues" : "Séance prévue") : "Séances faites")
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(upcoming
            ? "\(planned) séance\(planned > 1 ? "s" : "") prévue\(planned > 1 ? "s" : "")"
            : "\(done) séance\(done > 1 ? "s" : "") faite\(done > 1 ? "s" : "") sur \(planned) cette semaine")
    }
}

/// Indicateur de page sous la semaine (#164) : un trait pour la semaine affichée, un point pour les autres.
/// Décoratif : VoiceOver passe par les actions « Semaine suivante / précédente » du carrousel.
struct PageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: Space.s) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == current ? Theme.text : Theme.line)
                    .frame(width: i == current ? Theme.pageDotCurrent : Theme.pageDot, height: Theme.pageDot)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

/// « Générer » (#159) et « Séance libre » (aujourd'hui seulement), côte à côte ; empilés en très grand texte.
struct EmptyDayButtons: View {
    let generate: () -> Void
    var openTimers: (() -> Void)? = nil

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.m) { buttons }
            VStack(spacing: Space.m) { buttons }
        }
    }

    @ViewBuilder private var buttons: some View {
        Button(action: generate) {
            Label("Générer", systemImage: "sparkles")
                .lineLimit(1)
        }
        .buttonStyle(.coachQuiet())
        .accessibilityLabel("Générer une séance")
        if let openTimers {
            Button(action: openTimers) {
                Label("Séance libre", systemImage: "timer")
                    .lineLimit(1)
            }
            .buttonStyle(.coachQuiet())
        }
    }
}

// MARK: - Semaine en pastilles

/// La semaine en 7 pastilles : pleine = faite, contour = prévue, tiret = repos.
/// Anneau citron vert = jour affiché (il suit le jour touché) ; lettre citron vert = aujourd'hui (#54).
/// L'icône dit le type, pas seulement la couleur.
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
    /// Jour affiché : anneau citron vert (par défaut, aujourd'hui).
    var isSelected: Bool? = nil

    private var ringed: Bool { isSelected ?? day.isToday }

    private var tint: Color { day.main.map { Theme.color(for: $0.type) } ?? Theme.line }

    var body: some View {
        VStack(spacing: Space.s) {
            Text(day.date.formatted(.dateTime.weekday(.narrow)))
                .font(day.isToday ? .labelStrong : .label)
                .foregroundStyle(day.isToday ? Theme.accent : Theme.muted)
            dot
                .frame(width: Theme.dayDot, height: Theme.dayDot)
                .overlay(alignment: .topTrailing) { badge }
                .overlay(alignment: .bottomTrailing) { extraBadge }
        }
        .frame(maxWidth: .infinity, minHeight: Theme.minTap)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder private var dot: some View {
        switch day.status {
        case .rest where !day.extras.isEmpty, .missed where !day.extras.isEmpty:
            // Repos ou séance prévue pas faite, mais un autre sport fait (#54, #221) : comme une séance faite, en gris.
            // Une journée avec du sport n'a jamais l'air vide.
            let extra = Circle().fill(Theme.extraFill)
                .overlay(Circle().strokeBorder(Theme.muted, lineWidth: 1.5))
                .overlay(Image(systemName: day.extras[0].info.symbol)
                    .font(Theme.tintedIconFont).foregroundStyle(Theme.text))
            if ringed {
                Circle().strokeBorder(Theme.accent, lineWidth: 2).overlay(extra.padding(5)) // design-ok: anneau du jour, géométrie de la pastille
            } else {
                extra
            }
        case .rest:
            ZStack {
                if ringed { Circle().strokeBorder(Theme.accent, lineWidth: 2) }
                Capsule()
                    .fill(ringed ? Theme.accent : Theme.line)
                    .frame(width: Theme.dayDot * 0.3, height: 3)
            }
        case .done:
            if ringed {
                Circle().strokeBorder(Theme.accent, lineWidth: 2)
                    .overlay(filled.padding(5)) // design-ok: anneau du jour, géométrie de la pastille
            } else {
                filled
            }
        case .planned, .missed:
            Circle()
                .strokeBorder(ringed ? Theme.accent : tint.opacity(day.status == .missed ? 0.3 : 0.5),
                              lineWidth: ringed ? 2 : 1.5)
                .overlay(icon.font(Theme.smallIconFont).foregroundStyle(tint)
                    .opacity(day.status == .missed ? 0.6 : 1))
        }
    }

    private var filled: some View {
        Circle().fill(tint)
            .overlay(icon.font(Theme.tintedIconFont).foregroundStyle(Theme.onTint))
    }

    /// Icône de la séance ; celle du sport quand un autre sport l'a remplacée (#54).
    private var icon: Image {
        if day.status == .done, let replacement = day.replacement { return Image(systemName: replacement.info.symbol) }
        return Image(systemName: day.main.map { Theme.icon(for: $0.type) } ?? "minus")
    }

    /// « ! » orange : séance passée pas faite. Sinon « 2 » quand le jour a plusieurs séances.
    @ViewBuilder private var badge: some View {
        if day.status == .missed, day.extras.isEmpty {
            Image(systemName: "exclamationmark")
                .font(Theme.badgeFont)
                .foregroundStyle(Theme.onTint)
                .frame(width: Theme.dotBadge, height: Theme.dotBadge)
                .background(Theme.warm, in: Circle())
                .overlay(Circle().stroke(Theme.bg, lineWidth: 2))
                .offset(x: 3, y: -3)
        } else if day.sessions.count > 1, day.status != .missed {
            Text("\(day.sessions.count)")
                .font(Theme.badgeTextFont)
                .foregroundStyle(Theme.bg)
                .frame(width: Theme.dotBadge, height: Theme.dotBadge)
                .background(Theme.text, in: Circle())
                .overlay(Circle().stroke(Theme.bg, lineWidth: 2))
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
                .overlay(Circle().stroke(Theme.bg, lineWidth: 2))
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

// MARK: - Carte d'un autre jour (#54)

/// Jour touché dans la semaine (pas entièrement fait) : ses séances du plan et ses activités en plus.
/// Pas de bouton « Aujourd'hui » : toucher la pastille du jour suffit (#126).
struct SelectedDayCard: View {
    @Environment(PlanStore.self) private var store
    let day: WeekOverview.Day
    /// Jour sans séance, aujourd'hui ou plus tard : « Générer une séance » (#159).
    var generate: (() -> Void)? = nil
    /// « Pas dispo ce jour-là » (#232).
    var chooseDayOff: (() -> Void)? = nil
    @State private var effortFor: HealthActivity?
    @State private var cancelling = false

    /// « mardi 18 nov. · repos », « jeudi 20 nov. · course et renfo »
    static func title(for day: WeekOverview.Day) -> String {
        let date = Calendar.current.isDateInToday(day.date) ? "Aujourd'hui"
            : day.date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
        let what = day.sessions.isEmpty ? (day.dayOff?.dayOff.reason.dayLabel ?? "repos")
            : day.sessions.map(\.typeLabel.localizedLowercase).joined(separator: " et ")
        return "\(date) · \(what)"
    }

    /// État d'une séance du jour touché, à droite de la ligne.
    private func trailing(_ session: PlannedSession) -> String {
        if let link = store.healthLink(for: session.id), store.replaces(link, session) {
            return "remplacée : \(link.activity.info.label.localizedLowercase)"
        }
        if store.isDone(session.id) { return "faite" }
        return store.isMissed(session) ? "pas faite" : "prévue"
    }

    /// Séances du jour faites avec une autre app sans ressenti noté.
    private var effortToNote: HealthActivity? {
        day.sessions.lazy.compactMap { store.healthLink(for: $0.id)?.activity }
            .first { store.activityChoices.efforts[$0.id] == nil }
    }

    private var moreMains: [WeekOverview.MoreMain] { day.moreMains }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Eyebrow(text: Self.title(for: day))
            if let off = day.dayOff {
                DayOffLines(change: off)
            } else if day.sessions.isEmpty {
                Text("Pas de séance du plan ce jour-là.").font(.detail).foregroundStyle(Theme.muted)
                if let generate, !day.isPast {
                    EmptyDayButtons(generate: generate)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(day.sessions.enumerated()), id: \.element.id) { i, session in
                    let last = i == day.sessions.count - 1 && day.extras.isEmpty && moreMains.isEmpty
                    Group {
                        if let link = store.healthLink(for: session.id), link.kind == .main {
                            NavigationLink(value: link.activity) {
                                PlanLine(session: session.effective, trailing: trailing(session), showsSeparator: !last)
                            }
                        } else {
                            NavigationLink(value: session) {
                                PlanLine(session: session.effective, trailing: trailing(session), showsSeparator: !last)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("seance-\(session.id)")
                }
                // Séances principales de plus (#236) : même ligne qu'une activité en plus, icône en couleur.
                ForEach(Array(moreMains.enumerated()), id: \.element.activity.id) { i, item in
                    NavigationLink(value: item.activity) {
                        ExtraActivityLine(activity: item.activity,
                                          showsSeparator: i < moreMains.count - 1 || !day.extras.isEmpty,
                                          showsDay: false, mainTint: Theme.color(for: item.type))
                    }
                    .buttonStyle(.plain)
                }
                ForEach(Array(day.extras.enumerated()), id: \.element.id) { i, activity in
                    NavigationLink(value: activity) {
                        ExtraActivityLine(activity: activity, showsSeparator: i < day.extras.count - 1, showsDay: false)
                    }
                    .buttonStyle(.plain)
                }
            }
            if let off = day.dayOff, store.canCancel(off) {
                Button {
                    cancelling = true
                    Task {
                        await store.cancelDayOff(off.dayOff.date)
                        cancelling = false
                    }
                } label: {
                    // Le texte garde sa place : le bouton ne change pas de taille.
                    Text("Reprendre le plan prévu").opacity(cancelling ? 0 : 1)
                        .overlay { if cancelling { ProgressView().tint(Theme.text) } }
                }
                .buttonStyle(.coachQuiet())
                .disabled(cancelling)
            } else if let chooseDayOff, !day.isPast, day.sessions.contains(where: { !store.isDone($0.id) }) {
                Button(action: chooseDayOff) { Text("Pas dispo ce jour-là") }
                    .buttonStyle(.coachQuiet())
            }
            if let activity = effortToNote {
                Button { effortFor = activity } label: { Text("Noter mon effort") }
                    .buttonStyle(.coachQuiet())
            }
        }
        // Même forme que la carte du jour : la carte ne saute pas quand on change de jour.
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.l)
        .padding(.top, Space.l)
        .padding(.bottom, Space.l)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.heroCardRadius, style: .continuous))
        .sheet(item: $effortFor) { EffortSheet(activity: $0) }
    }
}

// MARK: - Carte du jour

/// La seule carte pleine de l'accueil. Elle change selon le jour : à faire, faite, ou repos.
struct TodayCard: View {
    @Environment(PlanStore.self) private var store
    let today: WeekOverview.Today
    var planEnded = false
    /// « Séance libre » : ouvre l'onglet Libre.
    let openTimers: () -> Void
    /// Plan terminé : « Créer un nouveau plan ».
    var newPlan: () -> Void = {}
    /// Jour de repos : « Générer une séance » (#159).
    var generate: (() -> Void)? = nil
    /// Mini-séance d'un jour de repos (#205).
    var openMini: (MiniTarget) -> Void = { _ in }
    /// Jour de la carte quand ce n'est pas aujourd'hui (jour passé touché dans la semaine, #125) :
    /// même carte que ce jour-là, seul « aujourd'hui » devient « hier » ou le nom du jour.
    var date: Date? = nil
    /// Ressenti noté sur la carte (#154) : la page défile jusqu'au mot du coach.
    var onRated: () -> Void = {}

    /// Séance test dont le temps se saisit à la main (#168, lot 3).
    @State private var testEntry: PlannedSession?

    /// Repère du mot du coach, pour y faire défiler l'accueil (#154).
    static let debriefAnchor = "coach-debrief"

    /// « aujourd'hui », « hier », « mardi ».
    static func dayName(for date: Date?, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let date, !calendar.isDate(date, inSameDayAs: now) else { return "aujourd'hui" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return "hier" }
        return date.formatted(.dateTime.weekday(.wide)).localizedLowercase
    }

    /// « Fait aujourd'hui », « Fait hier », « Fait mardi ».
    static func doneLabel(for date: Date?, now: Date = .now, calendar: Calendar = .current) -> String {
        "Fait " + dayName(for: date, now: now, calendar: calendar)
    }

    /// Autre sport en séance du jour : « Séance du jour », ou « Séance du jour · hier » un autre jour.
    static func replacementLabel(for date: Date?, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let date, !calendar.isDate(date, inSameDayAs: now) else { return "Séance du jour" }
        return "Séance du jour · " + dayName(for: date, now: now, calendar: calendar)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            switch today {
            case .toDo(let stored):
                let session = stored.effective
                NavigationLink(value: stored) {
                    heading(eyebrow: "Aujourd'hui · \(session.isRunTest ? "Test" : session.typeLabel)",
                            color: Theme.color(for: session.type),
                            title: session.title, detail: session.isRunTest ? RunTest.summary(session) : detail(for: session))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Ouvre la séance")
                .accessibilityIdentifier("seance-\(stored.id)")
                // Séance test (#168, lot 3) : le record à battre, avant « Démarrer ».
                if session.isRunTest, let record = store.runTests().min(by: { $0.seconds < $1.seconds }) {
                    RunTestRecordTile(record: record)
                }
                // Séance en cours sur la montre : « En cours sur ta montre », qui rouvre le suivi (#146).
                // Course lancée depuis l'iPhone (#152) : même chose, la page « Course en cours » se rouvre.
                let state = WatchRunningState(session, store: store)
                StartOnWatchButton(reopen: state.reopen, running: state.running, runActive: state.run) {
                    await store.startOnWatch(session)
                }
                    .id(stored.id)
                // Récupération du matin (#186) : séance déjà adaptée, ou proposée. Sous « Démarrer » : l'action
                // principale reste visible sans défiler sur petit iPhone.
                if let tile = store.recoveryTile(for: stored.effective) {
                    CoachTile(text: tile.title, detail: tile.detail,
                              symbol: tile.harder ? "arrow.up" : "arrow.down",
                              action: CoachTile.Action(label: tile.actionLabel,
                                                       symbol: tile.applied ? "arrow.uturn.backward" : nil) {
                        Task {
                            if tile.applied { await store.keepPlannedToday() } else { await store.adaptTodayToRecovery(session.id) }
                        }
                    })
                }

            case .done(let stored):
                let session = stored.effective
                let link = store.healthLink(for: stored.id)
                if let link, link.kind == .main {
                    // Autre sport choisi comme séance du jour (#54).
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Label { Text(Self.replacementLabel(for: date)) } icon: { Image(systemName: "checkmark") }
                            .labelStyle(EyebrowLabelStyle(color: Theme.accent))
                        Label { Text(link.activity.info.label) } icon: { Image(systemName: link.activity.info.symbol) }
                            .font(.number).foregroundStyle(Theme.text)
                        Text("\(store.replaces(link, session) ? "À la place de" : "Compte comme") « \(session.title) » · enregistrée avec \(link.activity.sourceName)")
                            .font(.detail).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Label { Text("\(Self.doneLabel(for: date)) · \(session.typeLabel)") } icon: { Image(systemName: "checkmark") }
                            .labelStyle(EyebrowLabelStyle(color: Theme.accent))
                        Text(session.title).font(.number).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if let source = store.doneActivity(for: stored.id)?.sourceName {
                            Text("Enregistrée avec \(source)").font(.detail).foregroundStyle(Theme.muted)
                        }
                    }
                }
                // Chiffres de la montre, puis le ressenti d'un appui, puis le mot du coach (#154, maquette du 30/11).
                let log = store.log(for: stored.id)
                let activity = store.doneActivity(for: stored.id)
                let waiting = Self.waitsForWatch(session, activity: activity, log: log,
                                                 healthOn: !store.healthActivities.isEmpty)
                let stats = Self.doneStats(session, activity: activity, log: log, waiting: waiting)
                if waiting {
                    Label("En attente de la montre…", systemImage: "applewatch")
                        .font(.detail).foregroundStyle(Theme.muted)
                }
                if !stats.isEmpty {
                    HStack(alignment: .top, spacing: Space.s) {
                        ForEach(stats, id: \.label) { StatValue(value: $0.value, unit: $0.unit, label: $0.label) }
                    }
                }
                Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke)
                VStack(alignment: .leading, spacing: Space.m) {
                    Eyebrow(text: "Ressenti")
                    EffortPicker(value: Binding(
                        get: { store.doneEffort(for: stored.id) },
                        set: { value in
                            guard let value else { return }
                            Task {
                                await store.rateDone(session, effort: value)
                                onRated()
                                if let debrief = store.debrief(for: session) {
                                    let news = store.progressNews(for: session).map { " " + ProgressText.spoken($0) } ?? ""
                                    AccessibilityNotification.Announcement(
                                        CoachDebriefView(debrief: debrief).announcement + news).post()
                                }
                            }
                        }))
                }
                if let debrief = store.debrief(for: session) {
                    let changes = log.map { store.feedbackChanges(of: $0) } ?? []
                    // Pas de « Garder le plan prévu » d'un geste quand une douleur a été signalée : la
                    // protection se retire séance par séance, dans le détail (relecture coach).
                    CoachDebriefView(debrief: debrief, keep: changes.isEmpty || log?.pain != nil ? nil : {
                        Task { for change in changes { await store.undoFeedbackChange(change.session.id) } }
                    })
                    .id(Self.debriefAnchor)
                }
                // Jalon ou record du jour (#220).
                if let news = store.progressNews(for: session) { ProgressNewsTile(news: news) }
                // Séance test faite (#168, lot 3) : revoir le résultat, ou saisir le temps s'il n'a pas pu être lu.
                if session.isRunTest, !waiting {
                    if let result = store.runTestResult(for: stored.id) {
                        Button { store.newRunTestResult = result } label: { Text("Voir ton résultat") }
                            .buttonStyle(.coachQuiet())
                    } else {
                        Button { testEntry = session } label: { Text("Saisir ton temps") }
                            .buttonStyle(.coachQuiet())
                    }
                }
                Group {
                    if let link, link.kind == .main {
                        NavigationLink(value: link.activity) { Text("Voir le détail") }.buttonStyle(.coachQuiet())
                    } else {
                        NavigationLink(value: stored) { Text("Voir le détail") }.buttonStyle(.coachQuiet())
                    }
                }
                .accessibilityIdentifier("seance-\(stored.id)")

            case .rest where planEnded:
                heading(eyebrow: "Plan terminé", color: Theme.accent,
                        title: "Bravo, le plan est bouclé",
                        detail: "Crée le suivant avec le coach.")
                Button(action: newPlan) {
                    Label("Créer un nouveau plan", systemImage: "sparkles")
                }
                .buttonStyle(.coachPrimary())

            case .rest(let next):
                heading(eyebrow: "Aujourd'hui · Repos", color: Theme.muted,
                        title: Self.restTitle,
                        detail: next.map { Self.nextLine($0.effective) })
                if date == nil { RestDayMiniTile(open: openMini) }
                if let generate {
                    EmptyDayButtons(generate: generate, openTimers: openTimers)
                } else {
                    Button(action: openTimers) {
                        Label("Séance libre", systemImage: "timer")
                    }
                    .buttonStyle(.coachQuiet())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.l)
        .padding(.top, Space.l)
        .padding(.bottom, Space.l)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.heroCardRadius, style: .continuous))
        .sheet(item: $testEntry) { RunTestEntrySheet(session: $0) }
    }

    private func heading(eyebrow: String, color: Color, title: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Eyebrow(text: eyebrow, color: color)
            Text(title)
                .font(.number)
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(detail).font(.detail).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// « 40 min · sans matériel »
    private func detail(for session: PlannedSession) -> String? {
        var parts: [String] = []
        if let minutes = session.plannedMinutes { parts.append("\(minutes) min") }
        if session.withoutEquipment { parts.append("sans matériel") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Titre neutre (#159, choix du propriétaire) : la carte propose aussi « Générer ».
    static let restTitle = "Jour de repos"

    /// « Demain : Fractionné 6×400 m · 50 min »
    static func nextLine(_ next: PlannedSession) -> String {
        let when = next.upcomingLabel()
        var line = "\(when.prefix(1).uppercased() + when.dropFirst()) : \(next.title)"
        if let minutes = next.plannedMinutes { line += " · \(minutes) min" }
        return line
    }

    struct Stat { let value: String; let unit: String?; let label: String }

    /// Course notée faite il y a moins de 3 h, sans encore l'entraînement de la montre (#154).
    /// Seulement quand Santé donne des séances (`healthOn`) : sans montre ni accès, rien n'arrivera.
    static func waitsForWatch(_ session: PlannedSession, activity: HealthActivity?, log: SessionLog?,
                              healthOn: Bool, now: Date = .now) -> Bool {
        guard healthOn, activity == nil, session.type == .run, let log, log.sets?.isEmpty ?? true else { return false }
        return now.timeIntervalSince(log.completedAt) < 3 * 3600
    }

    /// Chiffres d'une séance faite, sans le ressenti (il se note juste dessous, #154) :
    /// durée, distance (course) ou séries (renfo, circuit), pouls moyen. « — » en attendant la montre.
    static func doneStats(_ session: PlannedSession, activity: HealthActivity?, log: SessionLog?,
                          waiting: Bool) -> [Stat] {
        if waiting {
            return [Stat(value: "—", unit: nil, label: "Durée"), Stat(value: "—", unit: nil, label: "Distance"),
                    Stat(value: "—", unit: nil, label: "FC moy.")]
        }
        var out: [Stat] = []
        if let activity { out.append(Stat(value: "\(activity.minutes)", unit: "min", label: "Durée")) }
        if let km = activity?.distanceKm, km > 0.2 {
            out.append(Stat(value: km.formatted(.number.precision(.fractionLength(1))), unit: "km", label: "Distance"))
        } else if session.type != .run, let sets = log?.sets, !sets.isEmpty {
            // Course faite avec la montre Coach : ses « séries » sont des blocs d'effort, pas à afficher.
            out.append(Stat(value: "\(sets.count)", unit: nil,
                            label: session.type == .circuit ? "Exercices" : "Séries"))
        }
        if let hr = activity?.avgHR {
            out.append(Stat(value: "\(Int(hr.rounded()))", unit: "bpm", label: "FC moy."))
        }
        return out
    }
}

/// Étiquette avec une petite icône (« ✓ FAIT AUJOURD'HUI »).
struct EyebrowLabelStyle: LabelStyle {
    var color: Color = Theme.muted

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.s) {
            configuration.icon.font(Theme.chevronFont)
            configuration.title
        }
        .font(.label)
        .tracking(1.3)
        .textCase(.uppercase)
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
                    .font(.text)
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
                        Image(systemName: Theme.icon(for: type))
                            .font(Theme.smallIconFont)
                            .foregroundStyle(Theme.color(for: type))
                    }
                }
                .accessibilityHidden(true)
            } else if !trailing.isEmpty && !valueBelow {
                Text(trailing)
                    .font(.coach(.subheadline))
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
                Label("Le coach te conseille", systemImage: "sparkles")
                    .labelStyle(EyebrowLabelStyle())
                    .accessibilityAddTraits(.isHeader)
                Text("\(FeedbackText.zoneLabel(advice.zone)) : deuxième alerte en 14 jours")
                    .font(.coach(.body, weight: .semibold)).foregroundStyle(Theme.text)
                Text(Self.sentence(until: advice.until))
                    .font(.detail).foregroundStyle(Theme.muted)
                Label("Consulte un professionnel si la douleur persiste.", systemImage: "info.circle")
                    .font(.detail).foregroundStyle(Theme.text)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.m) { buttons(advice, spareable: spareable) }
                    VStack(spacing: Space.m) { buttons(advice, spareable: spareable) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func buttons(_ advice: (zone: String, logId: String, until: Date?), spareable: Bool) -> some View {
        if spareable {
            Button { store.spareZone(advice.zone, advice: advice.logId) } label: {
                Text("Ménager \(Self.withArticle(advice.zone))")
            }
            .buttonStyle(.coachQuiet(color: Theme.accent))
            .accessibilityHint("Les prochains plans créés par le coach éviteront de la charger")
        }
        Button { store.dismissAdvice(advice.logId) } label: {
            Text(spareable ? "Pas maintenant" : "Compris")
        }
        .buttonStyle(.coachQuiet())
    }
}
