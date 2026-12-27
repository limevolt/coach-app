// BadgeEngine.swift — le calcul des badges (#220). Fonctions pures, à partir de ce qui est déjà sur l'iPhone.
// Un badge gagné reste gagné, d'un plan à l'autre. Règles de sécurité :
// - on compte des cumuls ou de la régularité, jamais le volume d'un jour ou d'une semaine ;
// - la plus longue course ne compte que si le plan la prévoyait (10 % près) ou si c'est une course officielle ;
// - le repos a ses propres badges ; douleur, fatigue et repos conseillé ne coûtent jamais une série ;
// - « prochain badge » ne met jamais en avant une famille qui pousserait à en faire trop.

import Foundation

/// Un total atteint ce jour-là (« AAAA-MM-JJ »).
struct BadgePoint: Codable, Hashable {
    var day: String
    var value: Double
}

/// Une séance du plan faite, avec ce que les badges en gardent une fois le plan remplacé.
struct BadgeSession: Codable, Hashable {
    enum Kind: String, Codable { case run, stairs, strength, cross, other }
    var id: String
    var day: String
    var kind: Kind
    /// Footing facile prévu par le plan.
    var easy = false
    /// Tours de martial cross faits.
    var rounds = 0.0
    /// Déplacée à un autre jour, puis faite.
    var moved = false

    /// La même séance, gardée d'un ancien plan et encore dans le nouveau, ne compte qu'une fois.
    var key: String { "\(id)|\(day)" }
}

/// Ce que l'app garde (`badges.json`) : les badges gagnés, et ce qui disparaît avec un plan.
struct BadgeBook: Codable, Equatable {
    /// Badge → jour où il a été gagné.
    var earned: [String: String] = [:]
    var sessions: [BadgeSession] = []
    /// Jours des courses officielles courues.
    var races: Set<String> = []
    /// Semaines allégées bien suivies (lundis).
    var lightWeeks: Set<String> = []
    /// Plans menés au bout → dernier jour.
    var plans: [String: String] = [:]
    /// Plan → moments atteints (quart, moitié, trois quarts).
    var moments: [String: [BadgePoint]] = [:]
    var longest: [BadgePoint] = []
    /// Badges du jour qui attendent leur fête.
    var waiting: [String] = []
    /// Déjà fêtés : une séance relue par Santé ne refait pas la fête.
    var partied: Set<String> = []
    /// Faux tant que les badges d'avant n'ont pas été comptés : ce premier compte ne fête rien.
    var started = false

    init() {}

    /// Un champ absent (ancienne version de l'app) ne rend pas le fichier illisible.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        earned = try c.decodeIfPresent([String: String].self, forKey: .earned) ?? [:]
        sessions = try c.decodeIfPresent([BadgeSession].self, forKey: .sessions) ?? []
        races = try c.decodeIfPresent(Set<String>.self, forKey: .races) ?? []
        lightWeeks = try c.decodeIfPresent(Set<String>.self, forKey: .lightWeeks) ?? []
        plans = try c.decodeIfPresent([String: String].self, forKey: .plans) ?? [:]
        moments = try c.decodeIfPresent([String: [BadgePoint]].self, forKey: .moments) ?? [:]
        longest = try c.decodeIfPresent([BadgePoint].self, forKey: .longest) ?? []
        waiting = try c.decodeIfPresent([String].self, forKey: .waiting) ?? []
        partied = try c.decodeIfPresent(Set<String>.self, forKey: .partied) ?? []
        started = try c.decodeIfPresent(Bool.self, forKey: .started) ?? false
    }

    /// Combien de fois ce moment a été atteint, tous plans confondus.
    func times(_ badge: Badge) -> Int {
        moments.values.filter { $0.contains { $0.value >= badge.target } }.count
    }
}

/// Tout ce qu'il faut pour compter, à un moment donné.
struct BadgeFacts {
    var today: String
    /// Premier jour dans Coach : le sport d'avant ne compte pas.
    var since: String?
    var activities: [HealthActivity] = []
    var logs: [SessionLog] = []
    var miniDays: [String] = []
    /// Séances du plan faites : le plan en cours et ceux d'avant.
    var sessions: [BadgeSession] = []
    var weeks: [Achievements.Week] = []
    /// Semaines (lundis) avec douleur, fatigue ou repos conseillé : elles mettent la série en pause.
    var excused: Set<String> = []
    /// Semaines où la douleur ou la fatigue a été notée : pas « parfaites ».
    var noted: Set<String> = []
    /// Semaines avec une vraie douleur : la série attend le retour au sport.
    var injured: Set<String> = []
    /// Jours où le coach a conseillé le repos.
    var restDays: Set<String> = []
    var tests: [RunTestResult] = []
    /// Jours des ressentis notés sur une activité (ceux des journaux sont dans `logs`).
    var effortDays: [String] = []
    var races: Set<String> = []
    var lightWeeks: Set<String> = []
    var plans: [String: String] = [:]
    var moments: [BadgePoint] = []
    var longest: [BadgePoint] = []
}

enum BadgeEngine {
    typealias Timeline = [BadgeFamily.ID: [BadgePoint]]

    /// Écart entre deux jours de sport qui vaut « Retour gagnant ».
    static let comebackDays = 21
    /// Semaines où la série attend après une douleur marquée.
    static let healingWeeks = 12
    static let roundKmMin = 5.0, roundKmMargin = 0.01
    /// Part du plan faite pour qu'il soit « mené au bout ».
    static let planShare = 0.5
    /// Plan trop court pour avoir des « grands moments ».
    static let momentsFrom = 8
    /// Part de la distance courue pour qu'une course officielle compte (précision du GPS).
    static let raceShare = 0.9

    // MARK: Les compteurs, avec leurs dates

    static func timeline(_ f: BadgeFacts) -> Timeline {
        let activities = distinct(f.activities).filter { inApp(Day.key($0.start), f) }
        let sport = activities.filter(LoadPlanner.countsForLoad)
        let runs = sport.filter { $0.kind == "running" }
        let logs = f.logs.filter { $0.kind == nil && inApp(Day.key($0.completedAt), f) }
        let done = distinct(f.sessions)
        var out: Timeline = [:]

        // Course
        out[.km] = running(runs.map { (Day.key($0.start), $0.distanceKm ?? 0) })
        out[.foot] = running(done.filter(\.easy).map { ($0.day, 1) })
        out[.longue] = f.longest
        let tests = f.tests.filter { $0.confirmed != false }.sorted { $0.date < $1.date }
        out[.test] = running(tests.map { ($0.date, 1) })
        if let first = tests.first, tests.count > 1 {
            out[.gain] = tests.dropFirst().map { BadgePoint(day: $0.date, value: max(0, first.seconds - $0.seconds)) }
        }
        out[.course] = running(f.races.map { ($0, 1) })
        out[.escalier] = running(done.filter { $0.kind == .stairs }.map { ($0.day, 1) })

        // Renfo
        out[.renfo] = running(done.filter { $0.kind == .strength }.map { ($0.day, 1) })
        out[.pompe] = running(logs.map { (Day.key($0.completedAt), Double(Achievements.pushups(in: $0))) })
        out[.trac] = running(logs.map { (Day.key($0.completedAt), Double(sum($0, prefix: "traction") { $0.reps })) })
        out[.gainage] = running(logs.map { (Day.key($0.completedAt), Double(sum($0, prefix: "gainage") { $0.durationSec }) / 60) })
        out[.defi] = running(logs.map { (Day.key($0.completedAt), Double(($0.chrono ?? []).filter { $0.complete != false }.count)) })
        out[.round] = running(done.map { ($0.day, $0.rounds) })

        // Rythme
        let days = sportDays(f, sport: sport, logs: logs)
        let active = activeWeeks(days)
        out[.active] = running(active.map { ($0.first, 1) })
        out[.serie] = series(active, facts: f)
        let current = Day.key(PlanWeeks.start(of: PlanDate.date(f.today) ?? .now))
        let known = f.weeks.filter { $0.start <= current }.sorted { $0.start < $1.start }
        let doneDays = Dictionary(grouping: done.map(\.day)) { monday(of: $0) }
        func end(_ week: Achievements.Week) -> String { doneDays[week.start]?.max() ?? min(sunday(of: week.start), f.today) }
        out[.parfaite] = running(known.filter { isPerfect($0, noted: f.noted) }.map { (end($0), 1) })
        out[.seance] = running(known.flatMap { week -> [(String, Double)] in
            let days = (doneDays[week.start] ?? []).sorted()
            return (0..<max(0, week.done)).map { ($0 < days.count ? days[$0] : end(week), 1) }
        })
        out[.heure] = running(sport.map { (Day.key($0.start), $0.durationSec / 3_600) })
        out[.plan] = running(f.plans.values.map { ($0, 1) })
        out[.moment] = f.moments
        out[.retour] = running(logs.filter { $0.rpe != nil }.map { (Day.key($0.completedAt), 1) }
                               + f.effortDays.filter { inApp($0, f) }.map { ($0, 1) })

        // Repos
        out[.repos] = running(active.filter { $0.days.count < 7 && $0.start < current && $0.start >= f.since ?? "" }
            .map { (sunday(of: $0.start), 1) })
        out[.leger] = running(f.lightWeeks.map { (sunday(of: $0), 1) })
        out[.calme] = running(activities.filter { $0.info.family == .calm && !["walking", "cooldown"].contains($0.kind) }
            .map { (Day.key($0.start), 1) })
        var kinds: Set<String> = []
        out[.sports] = running(sport.sorted { $0.start < $1.start }.compactMap { a in
            // Renfo, HIIT ou cross training : la même famille, un seul sport.
            kinds.insert(a.info.family == .strength ? "strength" : a.kind).inserted ? (Day.key(a.start), 1) : nil
        })
        out[.mini] = running(Set(f.miniDays).filter { $0 <= f.today }.map { ($0, 1) })
        return out
    }

    /// Badge → jour où il a été gagné : le premier jour où le total y était.
    static func reached(_ timeline: Timeline, facts: BadgeFacts) -> [String: String] {
        var out = secrets(facts)
        for family in BadgeCatalog.families {
            let points = timeline[family.id] ?? []
            for badge in family.badges {
                if let day = points.filter({ $0.value >= badge.target - 0.000_1 }).map(\.day).min() { out[badge.id] = day }
            }
        }
        return out
    }

    // MARK: Semaines

    struct ActiveWeek { var start: String; var days: Set<String>; var first: String { days.min() ?? start } }

    /// Jours avec au moins un sport : séance notée, mini-séance, ou activité qui compte (pas la marche).
    static func sportDays(_ f: BadgeFacts, sport: [HealthActivity], logs: [SessionLog]) -> Set<String> {
        var days = Set(sport.map { Day.key($0.start) })
        days.formUnion(logs.map { Day.key($0.completedAt) })
        days.formUnion(f.sessions.map(\.day))
        days.formUnion(f.miniDays)
        return days.filter { inApp($0, f) }
    }

    static func activeWeeks(_ days: Set<String>) -> [ActiveWeek] {
        Dictionary(grouping: days) { monday(of: $0) }.map { ActiveWeek(start: $0.key, days: Set($0.value)) }
            .sorted { $0.start < $1.start }
    }

    /// Semaine parfaite : toutes les séances prévues, sans douleur ni fatigue notée (rien ne le dit).
    static func isPerfect(_ week: Achievements.Week, noted: Set<String>) -> Bool {
        week.planned > 0 && week.done >= week.planned && week.cut != true && !noted.contains(week.start)
    }

    /// Semaine allégée bien suivie : tout ce qui est prévu, rien de plus. Une fatigue notée n'enlève rien.
    static func isWellRested(_ week: Achievements.Week) -> Bool {
        week.planned > 0 && week.done >= week.planned && !week.extra
    }

    /// Les semaines depuis le premier jour, actives ou non, pour la série.
    static func rhythm(_ active: [ActiveWeek], facts f: BadgeFacts) -> [Achievements.Week] {
        let cal = PlanWeeks.calendar()
        guard let first = active.first?.start, var day = PlanDate.date(first) else { return [] }
        let known = Set(active.map(\.start)), rest = Set(f.restDays.map { monday(of: $0) })
        var out: [Achievements.Week] = []
        // Blessure : la série attend le prochain sport, douze semaines au plus.
        var healing = 0
        while Day.key(day) <= f.today {
            let start = Day.key(day), active = known.contains(start)
            healing = f.injured.contains(start) ? healingWeeks : active ? 0 : max(0, healing - 1)
            out.append(.init(start: start, planned: 1, done: active ? 1 : 0,
                             excused: f.excused.contains(start) || rest.contains(start) || healing > 0))
            guard let next = cal.date(byAdding: .weekOfYear, value: 1, to: day) else { break }
            day = next
        }
        return out
    }

    /// Série de semaines actives, à jour aujourd'hui.
    static func streak(_ f: BadgeFacts) -> Achievements.Streak {
        let sport = f.activities.filter { inApp(Day.key($0.start), f) && LoadPlanner.countsForLoad($0) }
        let logs = f.logs.filter { $0.kind == nil && inApp(Day.key($0.completedAt), f) }
        let active = activeWeeks(sportDays(f, sport: sport, logs: logs))
        return Achievements.streak(rhythm(active, facts: f), currentWeek: monday(of: f.today))
    }

    private static func series(_ active: [ActiveWeek], facts f: BadgeFacts) -> [BadgePoint] {
        let weeks = rhythm(active, facts: f)
        let first = Dictionary(uniqueKeysWithValues: active.map { ($0.start, $0.first) })
        var out: [BadgePoint] = []
        Achievements.walk(weeks, currentWeek: monday(of: f.today)) { week, streak in
            if let day = first[week.start] { out.append(BadgePoint(day: day, value: Double(streak))) }
        }
        return out
    }

    // MARK: Secrets

    static func secrets(_ f: BadgeFacts) -> [String: String] {
        let cal = Calendar.current
        let activities = f.activities.filter { inApp(Day.key($0.start), f) && LoadPlanner.countsForLoad($0) }
            .sorted { $0.start < $1.start }
        let logs = f.logs.filter { $0.kind == nil && inApp(Day.key($0.completedAt), f) }
        let days = sportDays(f, sport: activities, logs: logs).sorted()
        var out: [String: String] = [:]
        func give(_ id: String, _ day: String?) { if let day { out["secret-\(id)"] = day } }
        func first(_ test: (HealthActivity) -> Bool) -> String? { activities.first(where: test).map { Day.key($0.start) } }
        func hour(_ a: HealthActivity) -> Int { cal.component(.hour, from: a.start) }

        give("avant-le-jour", first { (4..<7).contains(hour($0)) })
        give("oiseau-de-nuit", first { hour($0) >= 21 || hour($0) < 4 })
        give("jour-en-plus", days.first { $0.hasSuffix("-02-29") })
        give("bonne-annee", days.first { $0.hasSuffix("-01-01") })
        if let since = f.since { give("bougie", days.first { $0 > since && $0.dropFirst(4) == since.dropFirst(4) }) }
        give("vendredi-13", days.first { $0.hasSuffix("-13") && PlanDate.date($0).map { cal.component(.weekday, from: $0) } == 6 })
        give("compte-rond", first { a in
            guard a.kind == "running", let km = a.distanceKm, km >= roundKmMin - roundKmMargin else { return false }
            return abs(km - km.rounded()) <= roundKmMargin
        })
        let sportSet = Set(days)
        give("fine-oreille", f.restDays.filter { $0 < f.today && !sportSet.contains($0) }.min())
        give("retour-gagnant", zip(days, days.dropFirst()).first { a, b in
            guard let a = PlanDate.date(a), let b = PlanDate.date(b) else { return false }
            return (cal.dateComponents([.day], from: a, to: b).day ?? 0) >= comebackDays
        }?.1)
        var seasons: Set<Int> = []
        give("quatre-saisons", days.first { day in
            guard let month = Int(day.dropFirst(5).prefix(2)) else { return false }
            seasons.insert((month % 12) / 3)
            return seasons.count == 4
        })
        give("grand-air", first { $0.kind == "hiking" })
        give("croissants", first { $0.kind == "running" && cal.component(.weekday, from: $0.start) == 1 && (4..<9).contains(hour($0)) })
        give("plan-b", f.sessions.filter(\.moved).map(\.day).min())
        return out
    }

    // MARK: Ce qui se montre

    /// Familles sans jauge ni « encore » : elles pousseraient à en faire trop.
    static let quiet: Set<BadgeFamily.ID> = [.longue, .gain, .course, .parfaite]
    /// Jamais proposées comme « Prochain badge ».
    static let neverNext: Set<BadgeFamily.ID> = quiet.union([.test, .defi, .round, .plan, .mini, .retour, .moment, .sports, .calme])

    // MARK: Outils

    private static func inApp(_ day: String, _ f: BadgeFacts) -> Bool { day <= f.today && day >= f.since ?? "" }

    /// Total après chaque jour. Les jours sans rien ne laissent pas de trace.
    static func running(_ items: [(String, Double)]) -> [BadgePoint] {
        var total = 0.0
        return Dictionary(items.filter { $0.1 > 0 }.map { ($0.0, $0.1) }, uniquingKeysWith: +)
            .sorted { $0.key < $1.key }
            .map { total += $0.value; return BadgePoint(day: $0.key, value: total) }
    }

    private static func sum(_ log: SessionLog, prefix: String, _ value: (SetLog) -> Int?) -> Int {
        (log.sets ?? []).filter { $0.exercise.lowercased().hasPrefix(prefix) }.reduce(0) { $0 + max(0, value($1) ?? 0) }
    }

    private static func distinct(_ sessions: [BadgeSession]) -> [BadgeSession] {
        var seen: Set<String> = []
        return sessions.filter { seen.insert($0.key).inserted }
    }

    /// La même sortie enregistrée par deux apps ne compte qu'une fois : la plus longue est gardée.
    static func distinct(_ activities: [HealthActivity]) -> [HealthActivity] {
        var out: [HealthActivity] = []
        for a in activities.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            // Triées par début : seules les dernières gardées peuvent recouvrir celle-ci.
            guard let i = out.indices.suffix(4).last(where: { sameOuting(out[$0], a) }) else { out.append(a); continue }
            if a.durationSec > out[i].durationSec { out[i] = a }
        }
        return out
    }

    private static func sameOuting(_ a: HealthActivity, _ b: HealthActivity) -> Bool {
        guard a.info.family == b.info.family else { return false }
        let shared = min(a.end, b.end).timeIntervalSince(max(a.start, b.start))
        let shortest = min(a.end.timeIntervalSince(a.start), b.end.timeIntervalSince(b.start))
        return shortest > 0 && shared > shortest / 2
    }

    static func monday(of day: String) -> String {
        PlanDate.date(day).map { Day.key(PlanWeeks.start(of: $0)) } ?? day
    }

    private static func sunday(of monday: String) -> String {
        PlanDate.date(monday).flatMap { PlanWeeks.calendar().date(byAdding: .day, value: 6, to: $0) }.map { Day.key($0) } ?? monday
    }
}

// MARK: - Le tableau affiché

/// Les badges gagnés, où en est chaque famille, et le prochain.
struct BadgeBoard: Equatable {
    /// Badge → jour.
    var earned: [String: String] = [:]
    var values: [BadgeFamily.ID: Double] = [:]
    /// Familles qui concernent la personne (son plan, ses réglages).
    var offered: Set<BadgeFamily.ID> = []
    /// Combien de fois un « grand moment » a été atteint.
    var times: [String: Int] = [:]
    var streak = Achievements.Streak()

    var count: Int { earned.count }

    func day(_ badge: Badge) -> String? { earned[badge.id] }
    func has(_ badge: Badge) -> Bool { earned[badge.id] != nil }
    func value(_ family: BadgeFamily.ID) -> Double { values[family] ?? 0 }

    /// Une famille se montre si elle concerne la personne, et pour toujours dès qu'un badge est gagné.
    func shows(_ family: BadgeFamily) -> Bool {
        offered.contains(family.id) || value(family.id) > 0 || family.badges.contains(where: has)
    }
    func families(in group: BadgeGroup) -> [BadgeFamily] { BadgeCatalog.families.filter { $0.group == group && shows($0) } }

    /// Le premier badge pas encore gagné, et le dernier gagné.
    func current(_ family: BadgeFamily) -> Badge? { family.badges.first { !has($0) } }
    func last(_ family: BadgeFamily) -> Badge? { family.badges.last(where: has) }

    /// Du plus récent au plus ancien ; le même jour, le plus rare d'abord.
    var recent: [Badge] {
        BadgeCatalog.all.filter(has).sorted {
            let a = earned[$0.id] ?? "", b = earned[$1.id] ?? ""
            return a == b ? $0.finish > $1.finish : a > b
        }
    }

    func rarest(in group: BadgeGroup) -> Badge? {
        recent.filter { b in b.family.map { BadgeCatalog.family($0).group } == group }
            .enumerated().max { ($0.element.finish, -$0.offset) < ($1.element.finish, -$1.offset) }?.element
    }

    /// Le plus haut badge de la partie : celui d'une famille qui concerne la personne.
    func summit(of group: BadgeGroup) -> Badge? {
        let first: BadgeFamily.ID? = switch group {
        case .run: .km
        case .strength: .pompe
        case .rhythm: .seance
        case .rest: .repos
        case .secret: nil
        }
        guard let first else { return nil }
        let shown = families(in: group)
        return (shown.first { $0.id == first } ?? shown.max { ($0.badges.last?.finish ?? .mat) < ($1.badges.last?.finish ?? .mat) })?.badges.last
    }

    /// Part faite, de 0 à 1 ; nil quand on ne montre pas de jauge.
    func share(_ badge: Badge) -> Double? {
        guard let family = badge.family, !BadgeEngine.quiet.contains(family), badge.target > 0 else { return nil }
        return min(1, value(family) / badge.target)
    }

    /// Le plus avancé, parmi les familles qui ne poussent pas à en faire trop.
    /// `calm` : douleur, fatigue ou repos conseillé, seulement le repos est mis en avant.
    func next(calm: Bool = false) -> Badge? {
        BadgeCatalog.families.filter { shows($0) && !BadgeEngine.neverNext.contains($0.id) && (!calm || [.repos, .leger].contains($0.id)) }
            .compactMap(current)
            .enumerated()
            .max { (share($0.element) ?? 0, -$0.offset) < (share($1.element) ?? 0, -$1.offset) }?.element
    }
}

// MARK: - Les mots

enum BadgeText {
    static func number(_ n: Double) -> String {
        n.formatted(.number.precision(.fractionLength(n == n.rounded() ? 0 : 1)).locale(Locale(identifier: "fr_FR")))
    }

    /// Le nombre sur le dossard ; nil au palier 1 et pour les moments d'un plan.
    static func onBadge(_ badge: Badge) -> String? {
        guard let family = badge.family, badge.target > 1, family != .moment else { return nil }
        if badge.target >= 10_000 { return "\(Int(badge.target / 1_000))k" }
        if family == .trac, badge.target >= 1_000 { return "\(Int(badge.target / 1_000))k" }
        return number(badge.target)
    }

    /// Unité à côté du nombre, hors de sa famille : « km », « h », « s ».
    static func unit(_ badge: Badge) -> String? {
        switch badge.family {
        case .km?, .longue?: "km"
        case .heure?: "h"
        case .gain?: "s"
        case .gainage?: "min"
        default: nil
        }
    }

    /// « 5 000 km », « 10 défis » : sous le badge le plus rare et sous le sommet.
    static func amount(_ badge: Badge) -> String {
        guard let id = badge.family else { return badge.finish.name }
        let family = BadgeCatalog.family(id)
        if id == .moment { return "\(Int(badge.target)) % du plan" }
        if id == .gain { return "\(number(badge.target)) secondes" }
        return "\(number(badge.target)) \(badge.target < 2 ? family.one : family.many)"
    }

    static let activeWeek = "Au moins un sport dans la semaine."
    static let perfectWeek = "Toutes les séances prévues par ton plan."

    /// Ce qu'il faut faire, et la définition quand le mot ne suffit pas.
    static func goal(_ badge: Badge) -> (text: String, note: String?) {
        guard let id = badge.family else { return (badge.phrase, nil) }
        let n = number(badge.target), one = badge.target < 2
        let amount = amount(badge)
        switch id {
        case .km: return ("\(n) km courus depuis tes débuts dans Coach.", nil)
        case .foot: return ("\(amount) de ton plan.", nil)
        case .longue: return ("Une course de \(n) km, prévue par ton plan.", "Une course officielle compte aussi.")
        case .test: return (one ? "Ton premier test de 3 km." : "\(n) tests de 3 km.", "Le temps ne compte pas.")
        case .gain: return ("\(n) secondes de mieux que ton premier test de 3 km.", nil)
        case .course: return (one ? "Ta course, courue jusqu'à la ligne." : "\(n) courses officielles courues.", "Le temps ne compte pas.")
        case .escalier: return (one ? "Ta première séance d'escaliers." : "\(amount).", nil)
        case .renfo: return (one ? "Ton premier renfo." : "\(n) séances de renfo.", nil)
        case .pompe, .trac: return ("\(amount) en séance, mises bout à bout.", nil)
        case .gainage: return ("\(amount) de gainage, mises bout à bout.", nil)
        case .defi: return (one ? "Un défi de renfo mené au bout." : "\(n) défis de renfo menés au bout.", "Le temps ne compte pas.")
        case .round: return ("\(amount) de martial cross.", nil)
        case .serie: return ("\(n) semaines actives d'affilée.", activeWeek)
        case .active: return ("\(amount).", activeWeek)
        case .parfaite: return ("\(amount).", perfectWeek)
        case .seance: return (one ? "Ta première séance du plan." : "\(n) séances de ton plan.", nil)
        case .heure: return ("\(amount) de sport.", nil)
        case .plan: return (one ? "Un plan mené au bout." : "\(n) plans menés au bout.", "Avec au moins la moitié des séances.")
        case .moment:
            let part = badge.target < 50 ? "Un quart" : badge.target < 75 ? "La moitié" : "Trois quarts"
            return ("\(part) des séances de ton plan.", nil)
        case .retour: return (one ? "Un ressenti donné après une séance." : "\(n) ressentis donnés après une séance.", nil)
        case .repos: return ("\(amount) avec un vrai jour de repos.", "Un jour entier sans sport.")
        case .leger: return (one ? "Une semaine allégée, bien suivie." : "\(n) semaines allégées, bien suivies.", "Tout ce qui est prévu, rien de plus.")
        case .calme: return ("\(amount).", "Yoga, pilates, étirements, tai-chi, détente.")
        case .sports: return ("\(n) sports différents.", "La marche et les séances calmes ne comptent pas.")
        case .mini: return ("\(amount) un jour de repos.", nil)
        }
    }

    /// « Encore 130 km » ; une famille qui pourrait pousser trop loin dit seulement quand ça viendra.
    static func left(_ badge: Badge, value: Double) -> String? {
        guard let id = badge.family else { return nil }
        switch id {
        case .longue: return "Quand ton plan y sera"
        case .gain, .test: return "Au prochain test"
        case .course: return "À ta prochaine course"
        case .moment: return "En suivant ton plan"
        case .parfaite: return value > 0 ? amount(done: value, id) : "Une par une"
        default:
            let rest = max(1, (badge.target - value - 0.000_1).rounded(.up))
            return "Encore \(amount(done: rest, id))"
        }
    }

    /// « 3 semaines », « 130 km » : le mot court, la ligne dit déjà la famille.
    private static func amount(done n: Double, _ id: BadgeFamily.ID) -> String {
        let family = BadgeCatalog.family(id), word = n < 2 ? family.one : family.many
        let short: Set<BadgeFamily.ID> = [.foot, .active, .parfaite, .leger, .calme, .escalier]
        return "\(number(n)) \(short.contains(id) ? String(word.prefix { $0 != " " }) : word)"
    }

    /// Où en est le compteur, sur le talon gris.
    static func progress(_ badge: Badge, value: Double) -> String? {
        guard let id = badge.family, !BadgeEngine.quiet.contains(id), id != .moment, value > 0 else { return nil }
        return number(value.rounded(.down))
    }

    /// « 24 janv. » ; une autre année : « janv. 2025 ».
    static func day(_ key: String, now: Date = .now) -> String {
        guard let date = PlanDate.date(key) else { return "" }
        let style = Date.FormatStyle(locale: Locale(identifier: "fr_FR"))
        guard Calendar.current.isDate(date, equalTo: now, toGranularity: .year) else { return date.formatted(style.month(.abbreviated).year()) }
        let text = date.formatted(style.day().month(.abbreviated))
        return text.hasPrefix("1 ") ? "1er" + text.dropFirst() : text
    }
}
