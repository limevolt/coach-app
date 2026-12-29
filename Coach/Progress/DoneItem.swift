// DoneItem.swift — une séance passée, vue de l'onglet Progrès (#285) : son chiffre, sa durée, son ressenti
// et le mot du coach. Séance du plan ou sport fait hors du plan, même fiche.

import Foundation

struct DoneItem: Identifiable, Hashable {
    enum Symbol: Hashable {
        case sport(Sport)
        /// Symbole SF d'un sport d'une autre app.
        case system(String)
    }

    /// Écran complet : corriger, noter le ressenti, retirer.
    enum Destination: Hashable {
        case session(PlannedSession)
        case activity(HealthActivity)
    }

    /// Un chiffre et son libellé (« 141 », « cœur moyen »).
    struct Fact: Hashable {
        var value: String
        var label: String
        /// « 141 battements par minute » : ce que lit VoiceOver.
        var spoken: String
        /// Dans une phrase : « Effort soutenu », pas « Soutenu ressenti ».
        var inline: String?
        var text: String { inline ?? "\(value) \(label)" }
    }

    var id: String
    var title: String
    var symbol: Symbol
    var date: Date
    /// Compte dans les totaux (faux : marche, yoga, étirements).
    var counts: Bool
    /// Le chiffre de la séance ; nil si rien n'a été mesuré.
    var figure: String?
    /// « kilomètres », « minutes »…
    var figureLabel: String?
    /// Même chiffre avec son unité, sur la ligne du calendrier (« 7,2 km »).
    var short: String?
    var facts: [Fact]
    /// Le mot du coach sur cette séance.
    var word: String?
    /// Début et fin réels, pour relire le cœur dans Santé ; nil sans enregistrement.
    var recorded: DateInterval?
    var destination: Destination

    /// `minutesShown` : la durée est déjà le grand chiffre.
    static func facts(activity: HealthActivity?, effort: Int?, minutesShown: Bool) -> [Fact] {
        var out: [Fact] = []
        if let a = activity, !minutesShown {
            out.append(Fact(value: "\(a.minutes)", label: "minutes", spoken: "\(a.minutes) minutes"))
        }
        if let up = activity?.ascentM.map({ Int($0.rounded()) }), up >= 5 {
            out.append(Fact(value: "\(up)", label: "m de montée", spoken: "\(up) mètres de montée"))
        }
        if let hr = activity?.avgHR.map({ Int($0.rounded()) }) {
            out.append(Fact(value: "\(hr)", label: "cœur moyen", spoken: "cœur moyen, \(hr) battements par minute"))
        }
        if let effort {
            let word = EffortPicker.word(effort)
            out.append(Fact(value: word, label: "ressenti", spoken: "ressenti, \(word.localizedLowercase)",
                            inline: "effort \(word.localizedLowercase)"))
        }
        return out
    }

    /// Le grand chiffre : kilomètres d'une course, résultat du WOD, sinon la durée, sinon les répétitions.
    static func figure(session: PlannedSession?, activity: HealthActivity?, log: SessionLog?)
        -> (value: String, label: String, short: String)? {
        if let a = activity, let km = a.distanceKm, km > 0.2, a.info.family == .run {
            let value = km.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR")))
            return (value, a.pace.map { "kilomètres, à \($0) au km" } ?? "kilomètres", "\(value) km")
        }
        if let block = session?.renfo?.wod,
           let r = log?.chrono?.first(where: { $0.kind == block.kind && $0.format == block.format }), r.complete != false {
            if block.format == .amrap, let rounds = r.rounds {
                let n = Int(rounds)
                return ("\(n)", n > 1 ? "tours au défi" : "tour au défi", "\(n) tour\(n > 1 ? "s" : "")")
            }
            if block.format != .amrap, let sec = r.sec {
                return (Durations.clock(sec), "au défi", Durations.clock(sec))
            }
        }
        if let a = activity { return ("\(a.minutes)", "minutes", "\(a.minutes) min") }
        let reps = (log?.sets ?? []).reduce(0) { $0 + max(0, $1.reps ?? 0) }
        return reps > 0 ? ("\(reps)", "répétitions", "\(reps) reps") : nil
    }
}

extension EffortPicker {
    /// « Soutenu » pour 6 : le mot du bouton le plus proche.
    static func word(_ effort: Int) -> String {
        levels.min { abs($0.value - effort) < abs($1.value - effort) }?.word ?? ""
    }
}

extension PlanStore {
    /// Ce qui a été fait ce jour-là : séances du plan, puis sport en plus.
    func doneItems(on day: WeekOverview.Day) -> [DoneItem] {
        var out: [DoneItem] = []
        for session in day.sessions where isDone(session.id) { out.append(item(for: session)) }
        for extra in day.moreMains.map(\.activity) + day.extras where !out.contains(where: { $0.id == extra.id }) {
            out.append(item(for: extra))
        }
        return out
    }

    private func item(for session: PlannedSession) -> DoneItem {
        let log = log(for: session.id)
        let link = healthLinks.bySession[session.id]
        // Un autre sport à la place : c'est lui qu'on montre.
        if let link, replaces(link, session) {
            var item = item(for: link.activity)
            item.word = debrief(for: session)?.session ?? "Ça compte dans ta semaine."
            return item
        }
        let activity = doneActivity(for: session.id)
        let effective = session.effective
        let figure = DoneItem.figure(session: effective, activity: activity, log: log)
        return DoneItem(id: session.id, title: session.sport == .run ? effective.title : session.sport.name,
                        symbol: .sport(session.sport), date: doneDate(session) ?? session.startDate ?? .now, counts: true,
                        figure: figure?.value, figureLabel: figure?.label, short: figure?.short,
                        facts: DoneItem.facts(activity: activity, effort: doneEffort(for: session.id),
                                              minutesShown: figure?.label == "minutes"),
                        word: debrief(for: session)?.session,
                        recorded: activity.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) },
                        destination: .session(session))
    }

    private func item(for activity: HealthActivity) -> DoneItem {
        let figure = DoneItem.figure(session: nil, activity: activity, log: nil)
        let counts = LoadPlanner.countsForLoad(activity)
        return DoneItem(id: activity.id, title: activity.info.label, symbol: .system(activity.info.symbol),
                        date: activity.start, counts: counts,
                        figure: figure?.value, figureLabel: figure?.label, short: figure?.short,
                        facts: DoneItem.facts(activity: activity, effort: activityChoices.efforts[activity.id],
                                              minutesShown: figure?.label == "minutes"),
                        word: nil,
                        recorded: DateInterval(start: activity.start, end: max(activity.start, activity.end)),
                        destination: .activity(activity))
    }

    /// Courbes de l'onglet Progrès, à partir des séances faites du plan.
    func sportCurves() -> [SportCurve] { SportCurve.make(doneForCurves(), runs: healthActivities) }

    /// Record du défi refait le plus souvent.
    func bestChallenge() -> SportCurve.Point? { SportCurve.bestChallenge(doneForCurves()) }

    private func doneForCurves() -> [SportCurve.Done] {
        (plan?.sessions ?? []).compactMap { session -> SportCurve.Done? in
            guard let date = doneDate(session) else { return nil }
            let link = healthLinks.bySession[session.id]
            let other = link.map { replaces($0, session) } ?? false
            // Un autre sport à la place ne dit rien des progrès dans celui-ci.
            guard !other else { return nil }
            return .init(session: session.effective, date: date, activity: doneActivity(for: session.id),
                         log: log(for: session.id), planned: session)
        }
    }

    /// Le cœur pendant la séance ; nil sans assez de mesures.
    func heartCurve(_ interval: DateInterval) async -> HeartCurve? {
        if DemoMode.isOn {
            return HeartCurve((0..<120).map { i in
                HeartRateSample(date: interval.start.addingTimeInterval(interval.duration * Double(i) / 120),
                                bpm: 118 + Double(i) * 0.25 + 14 * sin(Double(i) / 7))
            }, in: interval)
        }
        return HeartCurve(await HealthReader().heartRateSamples(from: interval.start, to: interval.end), in: interval)
    }
}

/// Mesures du cœur ramenées à une courbe lisible : une moyenne par tranche de temps, et le plus haut tel que mesuré.
struct HeartCurve: Equatable {
    /// En dessous, la courbe ne dirait rien.
    static let minimumPoints = 6

    /// Battements à intervalles réguliers, du début à la fin.
    let bpm: [Double]
    let duration: TimeInterval

    init?(_ samples: [HeartRateSample], in interval: DateInterval, points: Int = 32) {
        guard interval.duration > 0, points > 1 else { return nil }
        var slots = [[Double]](repeating: [], count: points)
        for s in samples where s.date >= interval.start && s.date <= interval.end {
            slots[min(points - 1, Int(s.date.timeIntervalSince(interval.start) / interval.duration * Double(points)))].append(s.bpm)
        }
        let top = slots.joined().max()
        let known: [(index: Int, bpm: Double)] = slots.enumerated().compactMap { i, slot in
            guard !slot.isEmpty else { return nil }
            // Le plus haut n'est pas gommé par la moyenne : c'est le même chiffre que dans Santé.
            return (i, slot.max() == top ? top! : slot.reduce(0, +) / Double(slot.count))
        }
        guard known.count >= Self.minimumPoints else { return nil }
        // Tranche sans mesure : entre ses voisines, pour que le temps sous la courbe reste juste.
        bpm = (0..<points).map { i in
            let before = known.last { $0.index <= i }, after = known.first { $0.index >= i }
            guard let a = before ?? after, let b = after ?? before else { return 0 }
            return b.index == a.index ? a.bpm : a.bpm + (b.bpm - a.bpm) * Double(i - a.index) / Double(b.index - a.index)
        }
        duration = interval.duration
        guard bpm.max() ?? 0 > bpm.min() ?? 0 else { return nil }
    }

    private var low: Double { bpm.min() ?? 0 }
    private var high: Double { bpm.max() ?? 0 }

    /// De 0 (le plus bas) à 1 (le plus haut).
    func height(_ value: Double) -> Double { (value - low) / (high - low) }
    var heights: [Double] { bpm.map(height) }
    var peak: Int { bpm.firstIndex(of: high) ?? 0 }
    var minutes: Int { Int((duration / 60).rounded()) }

    /// Repères ronds dans la courbe, trois au plus.
    var ticks: [Int] {
        for step in [5, 10, 20, 30, 40, 50] {
            let first = Int((low / Double(step)).rounded(.up)) * step
            let list = Array(stride(from: first, through: Int(high), by: step))
            if list.count <= 3 { return list }
        }
        return []
    }

    func beats(_ index: Int) -> Int { Int((bpm.indices.contains(index) ? bpm[index] : high).rounded()) }

    /// « battements au plus haut, à 31 min »
    func caption(_ index: Int) -> String {
        let minute = Int((duration * Double(index) / Double(bpm.count - 1) / 60).rounded())
        return "battements" + (index == peak ? " au plus haut," : "") + (minute == 0 ? " au départ" : " à \(minute) min")
    }
}
