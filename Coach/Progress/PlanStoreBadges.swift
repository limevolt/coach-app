// PlanStoreBadges.swift — les badges (#220) dans l'app : ce qu'on compte, ce qu'on garde d'un plan à l'autre.
// `badges.json` garde les badges gagnés et ce qu'un plan emporte avec lui (footings, renfos, plans finis…).
// Un badge gagné ne se retire jamais, sauf si la séance du jour est annulée le jour même.

import Foundation

extension PlanStore {
    private var badgesURL: URL { directory.appending(path: "badges.json") }

    // MARK: Lecture, écriture

    /// Nil si le fichier existe mais ne se lit pas (iPhone pas encore déverrouillé) : rien n'est écrit par-dessus.
    /// Fichier abîmé : mis de côté, et on repart de ce qui se recompte.
    private func readBook() -> BadgeBook? {
        if let badgeBook { return badgeBook }
        guard !DemoMode.isOn, FileManager.default.fileExists(atPath: badgesURL.path) else { return BadgeBook() }
        guard let data = try? Data(contentsOf: badgesURL) else { return nil }
        if let book = try? Coding.decoder.decode(BadgeBook.self, from: data) { return book }
        let aside = directory.appending(path: "badges-illisible.json")
        try? FileManager.default.removeItem(at: aside)
        guard (try? FileManager.default.moveItem(at: badgesURL, to: aside)) != nil else { return nil }
        return BadgeBook()
    }

    private func save(_ book: BadgeBook) {
        guard book != badgeBook else { return }
        if !DemoMode.isOn {
            guard let data = try? Coding.encoder.encode(book),
                  (try? data.write(to: badgesURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
            else { return }
        }
        badgeBook = book
        badgeCache = nil
    }

    // MARK: Compter

    /// Le tableau des badges, à jour. Ne modifie rien : l'écran peut le demander à tout moment.
    func badges(now: Date = .now) -> BadgeBoard {
        _ = (progressStamp, badgeBook)
        let key = Day.key(now)
        if let badgeCache, badgeCache.key == key { return badgeCache.board }
        let book = readBook() ?? BadgeBook()
        let facts = badgeFacts(book, now: now)
        let timeline = BadgeEngine.timeline(facts)
        var board = BadgeBoard()
        board.earned = merged(book, BadgeEngine.reached(timeline, facts: facts), today: key)
        board.values = timeline.compactMapValues { $0.map(\.value).max() }
        board.streak = BadgeEngine.streak(facts)
        board.values[.serie] = Double(board.streak.current)
        board.offered = offeredFamilies()
        for badge in BadgeCatalog.family(.moment).badges { board.times[badge.id] = kept(book, now: now).times(badge) }
        badgeCache = (key, board)
        return board
    }

    /// Ceux d'avant restent ; ceux d'aujourd'hui suivent ce qui est vraiment fait (séance annulée le jour même).
    private func merged(_ book: BadgeBook, _ reached: [String: String], today: String) -> [String: String] {
        var earned = book.earned.filter { $0.value < today || reached[$0.key] != nil }
        for (id, day) in reached where earned[id] == nil { earned[id] = day }
        return earned
    }

    /// Après chaque séance, relecture de Santé ou retour dans l'app : les nouveaux badges sont écrits.
    /// `archives` : plans d'avant, déjà lus (premier compte seulement).
    func refreshBadges(now: Date = .now, archives: [TrainingPlan]? = nil) {
        guard var book = readBook() else { return }
        let counting = !book.started
        if counting { addOldPlans(archives ?? Self.archivedPlans(in: directory), to: &book) }
        let old = book.earned, today = Day.key(now), full = kept(book, now: now), facts = badgeFacts(book, now: now)
        let earned = merged(book, BadgeEngine.reached(BadgeEngine.timeline(facts), facts: facts), today: today)
        // Ce qui est passé est rangé ; le reste se recompte, pour suivre une séance annulée.
        book.races.formUnion(full.races.filter { $0 < today })
        book.lightWeeks = full.lightWeeks
        book.plans = full.plans
        // Un badge de repos ou de fin de plan ne se sait que le lendemain : la fête attend jusqu'à deux jours.
        let recent = Day.key(Calendar.current.date(byAdding: .day, value: -Self.partyDays, to: now) ?? now)
        if !counting {
            book.waiting += earned.filter {
                $0.value >= recent && old[$0.key] == nil && !book.partied.contains($0.key) && !book.waiting.contains($0.key)
            }.map(\.key).sorted()
        }
        book.waiting = book.waiting.filter { (earned[$0] ?? "") >= recent }
        book.earned = earned
        book.started = true
        if DemoMode.isOn, DemoMode.badgeParty, badgeBook == nil {
            book.waiting = Self.rarestFirst(BadgeCatalog.all.filter { earned[$0.id] != nil }).prefix(3).map(\.id)
        }
        save(book)
    }

    private static let partyDays = 2

    private static func rarestFirst(_ badges: [Badge]) -> [Badge] {
        badges.sorted { ($0.finish, $0.target) > ($1.finish, $1.target) }
    }

    /// Le premier compte relit tous les anciens plans : la lecture se fait hors de l'écran.
    func prepareBadges() async {
        guard !DemoMode.isOn, let book = readBook(), !book.started else { return refreshBadges() }
        let folder = directory
        let archives = await Task.detached(priority: .utility) { Self.archivedPlans(in: folder) }.value
        refreshBadges(archives: archives)
    }

    /// Plan remplacé ou supprimé : ce que ses séances faites comptaient est rangé.
    func keepBadges(now: Date, stillIn ids: Set<String>) {
        refreshBadges(now: now)
        guard let old = badgeBook else { return }
        var book = kept(old, now: now, closing: ids.isEmpty)
        let known = Set(book.sessions.map(\.key))
        book.sessions += (plan?.sessions ?? []).filter { !ids.contains($0.id) }.compactMap(badgeSession)
            .filter { !known.contains($0.key) }
        save(book)
    }

    /// Le livre, avec ce que le plan en cours y ajoute : courses, semaines allégées, moments, plan fini.
    /// `closing` : le plan s'arrête aujourd'hui.
    private func kept(_ old: BadgeBook, now: Date, closing: Bool = false) -> BadgeBook {
        var book = old
        guard let plan else { return book }
        let today = Day.key(now), monday = Day.key(PlanWeeks.start(of: now))
        let key = plan.planId + "|" + (lastReset.map { Day.key($0) } ?? "")
        let runs = healthActivities.filter { $0.kind == "running" }

        // Courses officielles et objectif : une course ce jour-là, à la bonne distance. Le temps ne compte pas.
        var longest = book.longest
        for race in raceTargets() where race.day <= today {
            let km = runs.filter { Day.key($0.start) == race.day }.compactMap(\.distanceKm).max() ?? 0
            guard km >= race.km * BadgeEngine.raceShare else { continue }
            book.races.insert(race.day)
            // La distance officielle : ni le GPS un peu court, ni une boucle en plus.
            longest.append(BadgePoint(day: race.day, value: race.km))
        }
        // Plus longue course : seulement si le plan prévoyait cette durée.
        for session in plan.sessions where session.sport == .run {
            guard let activity = doneActivity(for: session.id), let point = Self.plannedRun(session, activity) else { continue }
            longest.append(point)
        }
        var best = 0.0
        book.longest = longest.sorted { ($0.day, $0.value) < ($1.day, $1.value) }.filter { point in
            guard point.value > best else { return false }
            best = point.value
            return true
        }

        let light = lightWeeks()
        book.lightWeeks.formUnion(progressWeeks(of: plan.sessions, until: .distantFuture, raceDays: book.races)
            .filter { $0.start < monday && light.contains($0.start) && BadgeEngine.isWellRested($0) }.map(\.start))

        let planned = plan.sessions.filter { !$0.isGenerated }
        let done = planned.compactMap { doneDate($0).map { Day.key($0) } }.sorted()
        if planned.count >= BadgeEngine.momentsFrom {
            var moments = book.moments[key] ?? []
            for badge in BadgeCatalog.family(.moment).badges where !moments.contains(where: { $0.value == badge.target }) {
                let needed = Int((Double(planned.count) * badge.target / 100).rounded(.up))
                if done.count >= needed { moments.append(BadgePoint(day: done[needed - 1], value: badge.target)) }
            }
            if !moments.isEmpty { book.moments[key] = moments }
        }
        if let last = (planned.map(\.date) + (plan.goals ?? []).map(\.date)).max(),
           last < today || (closing && last == today && (done.last == today || book.races.contains(today))),
           Double(done.count) >= Double(planned.count) * BadgeEngine.planShare, !done.isEmpty, book.plans[key] == nil {
            book.plans[key] = last
        }
        return book
    }

    private static func plannedRun(_ session: PlannedSession, _ activity: HealthActivity) -> BadgePoint? {
        guard activity.kind == "running", let km = activity.distanceKm, km >= 1,
              Achievements.respectsPlan(minutes: activity.minutes, planned: session.effective.plannedMinutes) else { return nil }
        return BadgePoint(day: Day.key(activity.start), value: km)
    }

    /// Toutes les versions gardées des plans, la plus récente d'abord.
    nonisolated private static func archivedPlans(in directory: URL) -> [TrainingPlan] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasPrefix("archive-") && $0.hasSuffix(".json") }
            .compactMap { try? Data(contentsOf: directory.appending(path: $0)) }
            .compactMap { try? Coding.decoder.decode(TrainingPlan.self, from: $0) }
            .sorted { $0.version > $1.version }
    }

    /// Premier compte (mise à jour de l'app) : les séances faites qui ne sont plus dans le plan, relues dans les archives.
    private func addOldPlans(_ archives: [TrainingPlan], to book: inout BadgeBook) {
        guard !DemoMode.isOn else { return }
        let current = Set((plan?.sessions ?? []).map(\.id))
        let old = logs.filter { $0.kind == nil && ($0.archivedAt != nil || !current.contains($0.sessionId)) }
        let byId = Dictionary(grouping: archives.flatMap(\.sessions), by: \.id)
        var known = Set(book.sessions.map(\.key))
        for log in old {
            // Le même identifiant peut servir dans deux plans : la séance la plus proche de ce jour-là.
            let gap = { (s: PlannedSession) in abs((s.startDate ?? .distantPast).timeIntervalSince(log.completedAt)) }
            guard let session = byId[log.sessionId]?.min(by: { gap($0) < gap($1) }), gap(session) < 14 * 86_400 else { continue }
            let item = Self.badgeSession(session, day: Day.key(log.completedAt), fraction: log.doneFraction)
            if known.insert(item.key).inserted { book.sessions.append(item) }
            if session.sport == .run, let run = healthActivities.first(where: { HealthLinks.isSameSession($0, completedAt: log.completedAt) }),
               let point = Self.plannedRun(session, run) { book.longest.append(point) }
        }
        book.longest.sort { $0.day < $1.day }
    }

    // MARK: Les faits

    private func badgeFacts(_ stored: BadgeBook, now: Date) -> BadgeFacts {
        let book = kept(stored, now: now), days = keptProgress()
        var facts = activityFacts(now: now, since: DemoMode.isOn ? nil : progressSince(days ?? Achievements.Kept()))
        facts.sessions = book.sessions + (plan?.sessions ?? []).compactMap(badgeSession)
        facts.weeks = progress(now: now).weeks
        facts.tests = runTests()
        let byId = Dictionary(healthActivities.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Ressenti noté aussi dans le journal de la séance : compté une fois.
        let rated = logs.filter { $0.rpe != nil }.map(\.completedAt)
        facts.effortDays = activityChoices.efforts.keys.compactMap { byId[$0] }
            .filter { a in !rated.contains { HealthLinks.isSameSession(a, completedAt: $0) } }.map { Day.key($0.start) }
        facts.races = book.races
        facts.lightWeeks = book.lightWeeks
        facts.plans = book.plans
        facts.moments = book.moments.values.flatMap { $0 }
        facts.longest = book.longest
        return facts
    }

    /// Ce qu'il faut pour savoir quels jours ont eu du sport.
    func activityFacts(now: Date, until end: Date = .distantFuture, since: String?) -> BadgeFacts {
        var facts = BadgeFacts(today: Day.key(now), since: since)
        facts.activities = healthActivities.filter { $0.start < end }
        facts.logs = logs.filter { $0.completedAt < end }
        facts.miniDays = miniMemory.history.map(\.date).filter { end == .distantFuture || $0 < Day.key(end) }
        facts.excused = excusedWeeks(until: end)
        facts.noted = excusedWeeks(until: end, onlyNoted: true)
        facts.injured = excusedWeeks(until: end, onlyNoted: true, onlyPain: true)
        facts.restDays = keptProgress()?.restDays ?? []
        return facts
    }

    private func badgeSession(_ session: PlannedSession) -> BadgeSession? {
        guard let day = doneActivity(for: session.id)?.start ?? doneDate(session) else { return nil }
        // Remplacée par un autre sport : elle compte comme séance du plan, pas comme footing ou renfo.
        if let link = healthLinks.bySession[session.id], replaces(link, session) {
            return BadgeSession(id: session.id, day: Day.key(day), kind: .other)
        }
        return Self.badgeSession(session, day: Day.key(day), fraction: log(for: session.id)?.doneFraction)
    }

    private static func badgeSession(_ session: PlannedSession, day: String, fraction: Double?) -> BadgeSession {
        let shown = session.effective
        let kind: BadgeSession.Kind = switch shown.sport {
        case .run: .run
        case .stairs: .stairs
        case .strength: .strength
        case .cross: .cross
        }
        return BadgeSession(id: session.id, day: day, kind: kind,
                            easy: kind == .run && !session.isGenerated && shown.role == .easyRun,
                            rounds: Double(shown.circuit?.rounds ?? 0) * (fraction ?? 1),
                            moved: session.originalDate.map { $0 != session.date } ?? false)
    }

    /// Réglages du plan en cours (jamais dans les tests ni la démo).
    private var badgeSettings: PlanSettings? {
        guard connectsToWatch, !DemoMode.isOn else { return nil }
        if let badgeSettingsCache, badgeSettingsCache.stamp == progressStamp { return badgeSettingsCache.settings }
        let found = CoachStorage.loadSettings().flatMap { $0.id == plan?.planId ? $0 : nil }
        badgeSettingsCache = (progressStamp, found)
        return found
    }

    private func raceTargets() -> [(day: String, km: Double)] {
        var out = (plan?.races ?? []).map { (day: $0.date, km: $0.km) }
        if let settings = badgeSettings, let day = settings.objective.eventDate, let km = settings.goal?.km {
            out.append((day: Day.key(day), km: km))
        }
        return out
    }

    private func lightWeeks() -> Set<String> {
        guard let settings = badgeSettings else { return [] }
        return PlanChangePlanner(settings: settings, profile: AthleteProfile(), memory: CoachMemory(), start: .unknown).lightWeeks
    }

    /// Familles qui concernent la personne : son plan et ses réglages.
    private func offeredFamilies() -> Set<BadgeFamily.ID> {
        var out: Set<BadgeFamily.ID> = [.serie, .active, .heure, .retour, .repos, .sports]
        guard let plan else { return out }
        out.formUnion([.parfaite, .seance, .plan, .moment])
        let sports = Set(plan.sessions.map { $0.effective.sport })
        if sports.contains(.run) { out.formUnion([.km, .foot, .longue, .test]) }
        if runTests().count > 1 { out.insert(.gain) }
        if !raceTargets().isEmpty { out.insert(.course) }
        if sports.contains(.stairs) { out.insert(.escalier) }
        if sports.contains(.cross) { out.insert(.round) }
        if sports.contains(.strength) {
            out.formUnion([.renfo, .defi])
            let names = Set(plan.sessions.flatMap { ($0.effective.strength?.exercises ?? []).map { $0.name.lowercased() } })
            if names.contains(where: { $0.hasPrefix("pompe") && !$0.contains("piqué") }) { out.insert(.pompe) }
            if names.contains(where: { $0.hasPrefix("traction") }) { out.insert(.trac) }
            if names.contains(where: { $0.hasPrefix("gainage") }) { out.insert(.gainage) }
        }
        if badgeSettings != nil { out.insert(.leger) }
        if restDayMiniOn { out.insert(.mini) }
        return out
    }

    // MARK: La fête

    /// Badges qui viennent d'être gagnés, pas encore fêtés : après le ressenti, et jamais un jour de douleur ou de fatigue.
    func badgeParty(now: Date = .now) -> [Badge] {
        guard let book = badgeBook, !book.waiting.isEmpty else { return [] }
        let today = Day.key(now)
        let unrated = (plan?.sessions ?? []).contains { s in
            isDone(s.id) && doneEffort(for: s.id) == nil && doneDate(s).map { Day.key($0) } == today
        }
        guard !unrated || DemoMode.badgeParty else { return [] }
        // Ni aujourd'hui, ni le jour où il a été gagné.
        func isQuiet(_ badge: Badge) -> Bool {
            let onlyPain = badge.family == .course
            return isQuietDay(now: now, onlyPain: onlyPain)
                || book.earned[badge.id].flatMap(PlanDate.date).map { isQuietDay(now: $0, onlyPain: onlyPain) } == true
        }
        return Self.rarestFirst(book.waiting.compactMap { BadgeCatalog.byId[$0] }.filter { !isQuiet($0) })
    }

    /// `shown` : ceux que l'écran a montrés ; un badge arrivé pendant la fête aura la sienne.
    func endBadgeParty(_ shown: [Badge]) {
        guard var book = badgeBook else { return }
        let ids = Set(shown.map(\.id))
        book.partied.formUnion(ids)
        book.waiting.removeAll(where: ids.contains)
        save(book)
    }
}
