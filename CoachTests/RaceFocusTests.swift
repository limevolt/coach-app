// RaceFocusTests.swift — le bloc course avant l'objectif (#293) : une règle = un test. Sportifs fictifs, dates en 2030.

import XCTest
@testable import Coach

final class RaceFocusTests: XCTestCase {
    private let cal = Calendar.current
    private func athlete(_ disciplines: FictionalAthlete.Disciplines = .runStrength, days: Int = 6, objective: FictionalAthlete.Objective = .farEvent,
                         constraint: FictionalAthlete.Constraint = .none) -> FictionalAthlete {
        FictionalAthlete(name: "Alex", summary: "", start: .mid, days: days, minutes: 60, objective: objective, intensity: .firm,
                         disciplines: disciplines, constraint: constraint)
    }
    private func planner(_ a: FictionalAthlete) -> PlanChangePlanner {
        PlanChangePlanner(settings: a.settings, profile: a.profile, start: a.startingPoint)
    }
    private func plan(_ a: FictionalAthlete) throws -> TrainingPlan {
        try PlanGenerator(settings: a.settings, profile: a.profile, start: a.startingPoint).generate(today: FictionalAthlete.today).plan
    }
    /// Mercredi de la semaine `week` du plan (1 : la première).
    private func wednesday(_ week: Int) -> Date { cal.date(byAdding: .day, value: (week - 1) * 7 + 2, to: FictionalAthlete.today)! }
    private func offers(_ p: PlanChangePlanner) -> [(week: Int, offer: RaceFocusOffer)] {
        guard let plan = try? PlanGenerator(settings: p.settings, profile: p.profile, start: p.start).generate(today: FictionalAthlete.today).plan else { return [] }
        return (1...20).compactMap { w in p.raceFocusOffer(today: wednesday(w), plan: plan).map { (w, $0) } }
    }
    private func count(_ plan: TrainingPlan, week: Int, _ keep: (PlannedSession) -> Bool) -> Int {
        let monday = Day.key(cal.date(byAdding: .day, value: (week - 1) * 7, to: FictionalAthlete.today)!)
        let end = Day.key(cal.date(byAdding: .day, value: week * 7, to: FictionalAthlete.today)!)
        return plan.sessions.filter { $0.date >= monday && $0.date < end && keep($0) }.count
    }

    // De 6 à 4 semaines avant l'affûtage, le lundi d'après ; ni plus tôt, ni plus tard.
    func testOfferedInItsWindowOnly() throws {
        let p = planner(athlete()), found = offers(p)
        XCTAssertEqual(found.map(\.offer.weeks), [6, 5, 4])
        for (week, offer) in found {
            XCTAssertEqual(offer.from, Day.key(cal.date(byAdding: .day, value: week * 7, to: FictionalAthlete.today)!), "dès lundi")
            let last = try XCTUnwrap(offer.focus(.strength).lastDay)
            let taper = try XCTUnwrap(p.calendarWeeks.first(where: \.tapers)?.monday)
            XCTAssertLessThan(last, taper, "fini avant l'affûtage")
        }
        XCTAssertTrue(offers(planner(athlete(objective: .fitness))).isEmpty, "pas de course, pas de bloc")
        XCTAssertTrue(offers(planner(athlete(constraint: .knee))).isEmpty, "genou ménagé : pas de course en plus")
    }

    // Il reste toujours un renfo ; un cours collectif ne saute pas.
    func testWhatCanGiveASession() {
        XCTAssertEqual(offers(planner(athlete())).first?.offer.choices, [.strength])
        XCTAssertTrue(offers(planner(athlete(days: 5))).isEmpty, "un seul renfo : on n'y touche pas")
        XCTAssertTrue(offers(planner(athlete(.all, days: 5))).isEmpty, "martial cross seul : gain pas assez sûr")
        XCTAssertTrue(offers(planner(athlete(.runMartial, constraint: .noEquipment))).isEmpty, "cours collectif")
        XCTAssertTrue(offers(planner(athlete(.run))).isEmpty)
    }

    func testStartAddsARunAndKeepsHeavyStrength() throws {
        let a = athlete(), old = try plan(a), p = planner(a)
        let (week, offer) = try XCTUnwrap(offers(p).first)
        let result = try p.start(offer.focus(.strength), plan: old, today: wednesday(week))
        XCTAssertEqual(result.settings.raceFocus, offer.focus(.strength))
        let new = result.plan
        for w in 1...week {
            XCTAssertEqual(count(new, week: w) { _ in true }, count(old, week: w) { _ in true }, "semaine \(w) : rien ne bouge")
        }
        for w in week + 1...week + offer.weeks {
            XCTAssertEqual(count(new, week: w) { $0.type == .run }, count(old, week: w) { $0.type == .run } + 1, "semaine \(w)")
            XCTAssertEqual(count(new, week: w) { $0.type == .strength }, 1, "semaine \(w)")
        }
        let after = week + offer.weeks + 1
        XCTAssertEqual(count(new, week: after) { $0.type == .run }, count(old, week: after) { $0.type == .run }, "l'affûtage revient à l'habitude")
        XCTAssertNil(planner(a).settings.raceFocus)
        XCTAssertThrowsError(try p.start(RaceFocus(from: offer.from, weeks: 9, gives: .strength), plan: old, today: wednesday(week)))
        var running = p
        running.settings = result.settings
        XCTAssertNil(running.raceFocusOffer(today: wednesday(week), plan: result.plan), "un seul bloc à la fois")
    }

    // La hausse d'une semaine à l'autre reste bornée : la marche habituelle, rien de plus.
    func testVolumeStaysBounded() throws {
        for d in [FictionalAthlete.Disciplines.runStrength] {
            var a = athlete(d)
            let offer = try XCTUnwrap(offers(planner(a)).first?.offer)
            a.raceFocus = offer.focus(offer.choices[0])
            let weeks = try PlanGenerator(settings: a.settings, profile: a.profile, start: a.startingPoint).generate(today: FictionalAthlete.today).plan
            let minutes = (1...20).map { w -> Double in
                let monday = Day.key(cal.date(byAdding: .day, value: (w - 1) * 7, to: FictionalAthlete.today)!)
                let end = Day.key(cal.date(byAdding: .day, value: w * 7, to: FictionalAthlete.today)!)
                return weeks.sessions.filter { $0.type == .run && $0.date >= monday && $0.date < end }.reduce(0) { $0 + SessionDuration.baseMinutes($1) }
            }
            for i in 1..<minutes.count {
                let before = minutes[max(0, i - 3)..<i].max() ?? 0
                XCTAssertLessThanOrEqual(minutes[i], before * (1 + CoachMemory.maxWeeklyIncrease) + 6, "\(d), semaine \(i + 1) : \(minutes)")
            }
        }
    }

    // Les réglages ont changé depuis le oui : sans deuxième renfo, ou avec un genou ménagé, le bloc ne fait plus rien.
    func testBlockSleepsWhenItNoLongerApplies() throws {
        let offer = try XCTUnwrap(offers(planner(athlete())).first?.offer)
        for (days, constraint) in [(5, FictionalAthlete.Constraint.none), (6, .knee)] {
            var a = athlete(days: days, constraint: constraint)
            let without = try plan(a)
            a.raceFocus = offer.focus(.strength)
            XCTAssertEqual(try plan(a).sessions, without.sessions, "\(days) jours")
        }
    }

    // La course ajoutée est un footing jusqu'à la première semaine de progression du bloc.
    func testAddedRunStartsEasy() throws {
        let a = athlete(), old = try plan(a), p = planner(a)
        for (week, offer) in offers(p) {
            let new = try p.start(offer.focus(.strength), plan: old, today: wednesday(week)).plan
            func hard(_ plan: TrainingPlan, _ w: Int) -> Int { count(plan, week: w) { $0.type == .run && $0.countsAsHard } }
            let light = p.lightWeeks
            for w in week + 1...week + offer.weeks {
                XCTAssertLessThanOrEqual(hard(new, w), hard(old, w), "semaine \(w)")
                if !light.contains(Day.key(cal.date(byAdding: .day, value: (w - 1) * 7, to: FictionalAthlete.today)!)) { break }
            }
        }
    }

    // Petit volume : une course de plus les rendrait toutes trop courtes.
    func testNotOfferedOnASmallVolume() throws {
        let week = try XCTUnwrap(offers(planner(athlete())).first?.week)
        let short = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Démo", notes: nil, goals: nil, sessions: [])
        XCTAssertFalse(RaceFocus.fits(runs: 2, in: short, from: "2030-01-07", to: "2030-03-07"))
        XCTAssertNil(planner(athlete()).raceFocusOffer(today: wednesday(week), plan: short))
    }

    // L'objectif suivant : le bloc se reproposera.
    func testNextGoalForgetsTheBlock() {
        var s = athlete().settings
        s.raceFocus = RaceFocus(from: "2030-03-04", weeks: 5, gives: .strength)
        let race = PlanRace(id: "suite", date: "2030-09-15", km: 10)
        XCTAssertNil(s.following(race, runMinutesPerWeek: 150, sessionsPerWeek: 4).raceFocus)
    }

    func testStopGivesTheUsualWeekBack() throws {
        let a = athlete(), old = try plan(a), p = planner(a)
        let (week, offer) = try XCTUnwrap(offers(p).first)
        let started = try p.start(offer.focus(.strength), plan: old, today: wednesday(week))
        var running = p
        running.settings = started.settings
        // Deuxième semaine du bloc : il s'arrête dimanche.
        let stopped = try running.stopRaceFocus(plan: started.plan, today: wednesday(week + 2))
        XCTAssertEqual(stopped.settings.raceFocus?.weeks, 2)
        XCTAssertEqual(count(stopped.plan, week: week + 3) { $0.type == .strength }, 2)
        var after = running
        after.settings = stopped.settings
        XCTAssertNil(after.raceFocusOffer(today: wednesday(week + 2), plan: started.plan), "pas reproposé")
        // Avant même d'avoir commencé : le bloc disparaît.
        let never = try running.stopRaceFocus(plan: started.plan, today: wednesday(week))
        XCTAssertEqual(never.settings.raceFocus?.weeks, 0)
        XCTAssertEqual(count(never.plan, week: week + 1) { $0.type == .strength }, 2)
    }

    func testWeeksLeftAndOldSettings() throws {
        let focus = RaceFocus(from: "2030-03-04", weeks: 5, gives: .strength)
        func day(_ key: String) -> Date { StrictDate.date(key)! }
        XCTAssertEqual(focus.weeksLeft(today: day("2030-02-28")), 5)
        XCTAssertEqual(focus.weeksLeft(today: day("2030-03-04")), 5)
        XCTAssertEqual(focus.weeksLeft(today: day("2030-04-07")), 1)
        XCTAssertEqual(focus.weeksLeft(today: day("2030-04-08")), 0)
        XCTAssertEqual(focus.lastDay.map(Day.key), "2030-04-07")
        var s = athlete().settings
        s.raceFocus = focus
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(PlanSettings.self, from: data).raceFocus, focus)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "raceFocus")
        XCTAssertNil(try JSONDecoder().decode(PlanSettings.self, from: JSONSerialization.data(withJSONObject: json)).raceFocus)
    }

    // MARK: La conversation

    private let now = Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: 7, hour: 9))!
    private func offer(_ choices: [CoachModuleID] = [.strength, .martialCross]) -> RaceFocusOffer {
        RaceFocusOffer(from: "2030-03-11", weeks: 5, choices: choices, counts: [.run: 2, .strength: 2, .martialCross: 1],
                       eventDate: StrictDate.date("2030-04-28")!, goal: "ton 10 km")
    }

    func testTheCoachProposes() {
        let chat = CoachChat(sessions: [], now: now, focusOffer: offer())
        let turn = chat.turn(.raceFocus(nil))
        XCTAssertEqual(turn.text, "Ton 10 km est dans 7 semaines. On court plus pour progresser ?")
        XCTAssertEqual(turn.replies.map(\.label), ["On y va", "Garder mes 2 renfos", "Non merci", "Autre chose"])
        XCTAssertEqual(turn.replies.filter(\.isMain).map(\.label), ["On y va"])
        XCTAssertEqual(turn.card?.lines.map { "\($0.name) \($0.before) \($0.after)" }, ["Course 2 3", "Renfo 2 1"])
        XCTAssertEqual(turn.card?.after, "Tu gardes un renfo. Un peu plus de vitesse, un peu moins de force.")
        let other = chat.turn(.raceFocus(.martialCross))
        XCTAssertEqual(other.card?.lines.last?.after, "pause")
        XCTAssertEqual(other.replies.map(\.label), ["On y va", "Plutôt un renfo", "Non merci", "Autre chose"])
        XCTAssertEqual(CoachChat(sessions: [], now: now, focusOffer: offer([.martialCross])).turn(.raceFocus(nil)).replies.count, 3)
        XCTAssertEqual(CoachChat.started(offer().focus(.strength)), "C'est parti : ton bloc course commence lundi, jusqu'au 14 avril.")
        XCTAssertFalse(CoachChat(sessions: [], now: now).isPossible(.startFocus(offer().focus(.strength))), "la proposition a disparu entre-temps")
    }

    func testProposedOnceAndNeverWhenTired() {
        let chat = CoachChat(sessions: [], now: now, focusOffer: offer())
        XCTAssertEqual(CoachNews.make(.init(), chat: chat, now: now).map(\.step), [.raceFocus(nil)])
        XCTAssertTrue(CoachNews.make(.init(needsRest: true), chat: chat, now: now).isEmpty)
        var thread = ChatThread()
        let news = CoachNews.make(.init(), chat: chat, now: now)
        thread.deliver(news, at: now)
        XCTAssertEqual(thread.pending, .raceFocus(nil))
        XCTAssertNotNil(thread.messages.last?.card)
        // Une séance à noter passe devant ; le bloc se repose ensuite.
        thread.deliver([CoachNews(event: "ressenti-a", text: "C'était comment ?", step: .howWasIt("a"))] + news, at: now)
        XCTAssertEqual(thread.pending, .howWasIt("a"))
        thread.answer("Facile", at: now)
        thread.deliver(news, at: now)
        XCTAssertEqual(thread.pending, .raceFocus(nil))
        thread.answer("Non merci", at: now)
        thread.deliver(news, at: now)
        XCTAssertNil(thread.pending, "une réponse : il n'en reparle plus")
    }

    // Une semaine plus tard, la carte affichée doit dire ce que « On y va » fera.
    func testOldNumbersAreAskedAgain() throws {
        var next = offer()
        next.weeks = 4
        var thread = ChatThread()
        thread.deliver(CoachNews.make(.init(), chat: CoachChat(sessions: [], now: now, focusOffer: offer()), now: now), at: now)
        // Relu depuis l'iPhone : la carte est gardée.
        thread = try JSONDecoder().decode(ChatThread.self, from: JSONEncoder().encode(thread))
        XCTAssertEqual(thread.messages.last?.card?.title, "Pendant 5 semaines")
        thread.deliver(CoachNews.make(.init(), chat: CoachChat(sessions: [], now: now, focusOffer: next), now: now), at: now)
        XCTAssertEqual(thread.messages.map { $0.card?.title }, ["Pendant 4 semaines"])
    }

    func testTalkingAboutTheRunningBlock() {
        func turn(_ day: Int, month: Int = 3) -> ChatTurn {
            let date = cal.date(from: DateComponents(year: 2030, month: month, day: day, hour: 9))!
            return CoachChat(sessions: [], now: date, focus: offer().focus(.strength), focusRuns: 3).turn(.currentFocus)
        }
        XCTAssertEqual(turn(7).text, "Ton bloc commence lundi. Si tu arrêtes, tu gardes ta semaine habituelle.")
        XCTAssertEqual(turn(19).text, "Encore 4 semaines à 3 courses. Si tu arrêtes, ta semaine habituelle revient lundi.")
        XCTAssertEqual(turn(19).replies.map(\.label), ["Je continue", "Arrêter le bloc"])
        XCTAssertEqual(turn(10, month: 4).replies.map(\.label), ["Ok"], "dernière semaine : plus rien à arrêter")
    }

    func testThePathShowsTheBlock() {
        let sessions = ["2030-03-05", "2030-03-12", "2030-03-19"].map { PlannedSession(id: $0, date: $0, type: .run, title: "Course") }
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Démo", notes: nil, goals: nil, sessions: sessions)
        let path = PlanPath.make(plan: plan, focus: RaceFocus(from: "2030-03-11", weeks: 1, gives: .strength), isDone: { _ in false }, now: now)
        XCTAssertEqual(path.steps.map(\.inFocus), [false, true, false])
        XCTAssertTrue(path.steps[1].spoken.hasSuffix("bloc course"))
    }
}
