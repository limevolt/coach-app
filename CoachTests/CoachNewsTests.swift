// CoachNewsTests.swift — quand le coach parle le premier, ses rappels, et la carte du jour (#286) : une règle = un test.
// Données fictives, semaine du lundi 4 mars 2030.

import XCTest
@testable import Coach

final class CoachNewsTests: XCTestCase {
    private func at(_ day: Int, hour: Int = 9) -> Date {
        Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: day, hour: hour))!
    }
    private func key(_ day: Int) -> String { String(format: "2030-03-%02d", day) }

    private func run(_ id: String, _ day: Int, zone: Int = 2, times: Int = 1) -> PlannedSession {
        var steps = [RunStep(purpose: "work", goal: StepGoal(type: "time", value: times > 1 ? 3 : 45, unit: "min"),
                             alert: StepAlert(type: "hrZone", zone: zone))]
        if times > 1 { steps.append(RunStep(purpose: "recovery", goal: StepGoal(type: "time", value: 2, unit: "min"), alert: nil)) }
        return PlannedSession(id: id, date: key(day), type: .run, title: "Course", run: RunWorkout(blocks: [RunBlock(iterations: times, steps: steps)]))
    }

    private func news(_ facts: CoachNews.Facts, day: Int = 7) -> [CoachNews] {
        let sessions = facts.toRate + facts.missedYesterday
        return CoachNews.make(facts, chat: CoachChat(sessions: sessions, now: at(day)), now: at(day))
    }

    func testAsksHowItWas() {
        XCTAssertEqual(news(.init(toRate: [run("a", 7)])).map(\.step), [.howWasIt("a")])
    }

    // Le bravo attend le ressenti.
    func testBravoComesAfterTheFeeling() {
        let bravo = (event: "bravo-a", text: "Bravo.")
        XCTAssertEqual(news(.init(toRate: [run("a", 7)], bravo: bravo)).map(\.step), [.howWasIt("a")])
        XCTAssertEqual(news(.init(bravo: bravo)).map(\.text), ["Bravo."])
    }

    func testMissedSessionIsAskedOnceForTheMainOne() {
        let list = news(.init(missedYesterday: [run("a", 6), run("dur", 6, zone: 4, times: 6)]))
        XCTAssertEqual(list.map(\.step), [.missed("dur")])
    }

    // Douleur, fatigue, matin de repos : le coach ne relance pas.
    func testNoNudgeWhenRestIsNeeded() {
        XCTAssertTrue(news(.init(missedYesterday: [run("a", 6)], needsRest: true)).isEmpty)
    }

    func testMondayWordOnlyEarlyInTheWeek() {
        let facts = CoachNews.Facts(lastWeek: .init(done: 3, planned: 3), thisWeek: [run("a", 5), run("b", 9, zone: 4, times: 6)])
        XCTAssertNil(CoachNews.monday(facts, now: at(7)))
        let word = CoachNews.monday(facts, now: at(4))
        XCTAssertNil(word?.step, "deux phrases, pas de question")
        XCTAssertTrue(word?.text.contains("2 séances cette semaine, la plus grosse samedi.") ?? false)
        XCTAssertEqual(word?.event, CoachNews.monday(facts, now: at(5))?.event, "lundi ou mardi : le même mot, une seule fois")
    }

    func testNoScoreAfterAWeakWeek() {
        let text = CoachNews.monday(.init(lastWeek: .init(done: 0, planned: 4), thisWeek: [run("a", 5)]), now: at(4))?.text ?? ""
        XCTAssertFalse(text.contains("0"))
        XCTAssertTrue(text.contains("on repart"))
    }

    func testRestDayWord() {
        XCTAssertEqual(CoachNews.restDay(yesterday: .strength, tomorrow: .run),
                       "Hier, renfo. Aujourd'hui, ton corps se construit. Demain, on court.")
        XCTAssertEqual(CoachNews.restDay(yesterday: nil, tomorrow: nil), "Aujourd'hui, tu recharges.")
    }

    // MARK: Rappels

    private func reminders(_ sessions: [PlannedSession], on: Set<CoachReminder> = Set(CoachReminder.allCases), done: Set<String> = [],
                           rest: Bool = false, sentOn: String? = nil) -> [CoachReminders.Item] {
        CoachReminders.upcoming(sessions, on: on, isDone: done.contains, needsRest: rest, sentOn: sentOn, now: at(4, hour: 12))
    }

    func testRemindersAreOffByDefaultAndQuietDuringRest() {
        XCTAssertTrue(reminders([run("a", 5)], on: []).isEmpty)
        XCTAssertTrue(reminders([run("a", 5)], rest: true).isEmpty)
    }

    func testOneReminderADay() {
        // Séance le 5, grosse séance le 7 : le 6, la question sur la veille passe avant l'annonce du lendemain.
        let list = reminders([run("a", 5), run("dur", 7, zone: 4, times: 6)])
        XCTAssertEqual(Set(list.map(\.day)).count, list.count)
        XCTAssertEqual(list.map(\.day), [key(6), key(8)])
        XCTAssertEqual(list.map(\.kind), [.missed, .missed])
        XCTAssertEqual(reminders([run("dur", 7, zone: 4, times: 6)]).first?.kind, .big)
    }

    func testNoReminderForADoneSessionOrADayAlreadyUsed() {
        XCTAssertTrue(reminders([run("a", 5)], done: ["a"]).isEmpty)
        XCTAssertTrue(reminders([run("a", 5)], sentOn: key(6)).isEmpty)
    }

    // Un seul rappel par jour, celui déjà parti compris ; aucun après une douleur ou une fatigue.
    func testQuestionAfterASessionRespectsTheLimits() {
        func asks(on: Set<CoachReminder> = [.after], sentOn: String? = nil, scheduled: [Date] = [], rest: Bool = false) -> Bool {
            CoachReminders.asksAfter(on: on, sentOn: sentOn, scheduled: scheduled.map(CoachReminders.stamp), needsRest: rest, now: at(4, hour: 12))
        }
        XCTAssertTrue(asks())
        XCTAssertFalse(asks(on: []))
        XCTAssertFalse(asks(rest: true))
        XCTAssertFalse(asks(sentOn: key(4)))
        XCTAssertFalse(asks(scheduled: [at(4, hour: 9)]), "le rappel de ce matin est déjà parti")
        XCTAssertTrue(asks(scheduled: [at(3, hour: 9), at(4, hour: 18)]), "hier, ou pas encore parti")
    }

    func testReminderNeverSaysMissed() {
        XCTAssertFalse(reminders([run("a", 5)]).contains { $0.text.lowercased().contains("manqu") || $0.text.contains("pas faite") })
    }

    // MARK: Accueil

    private func card(_ day: Int, _ sessions: [PlannedSession], done: Set<String> = [], rated: Set<String> = []) -> HomeDay.Kind? {
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Démo", notes: nil, goals: nil, sessions: sessions)
        let week = WeekOverview.make(plan: plan, isDone: done.contains, now: at(6))
        return week.days.first { Calendar.current.isDate($0.date, inSameDayAs: at(day)) }
            .map { HomeDay.kind($0, week: week, isDone: done.contains, isRated: rated.contains) }
    }

    func testCardOfTheDay() {
        let a = run("a", 4), b = run("b", 6), c = run("c", 8)
        XCTAssertEqual(card(4, [a, b, c]), .missed(a))
        XCTAssertEqual(card(6, [a, b, c]), .toDo(b))
        XCTAssertEqual(card(5, [a, b, c]), .rest)
        XCTAssertEqual(card(8, [a, b, c]), .toDo(c))
        XCTAssertEqual(card(6, [a, b, c], done: ["b"]), .done(b))
    }

    // Le ressenti d'abord, la fête ensuite.
    func testPerfectWeekWaitsForTheFeeling() {
        let a = run("a", 4), b = run("b", 6), later = run("d", 12)
        XCTAssertEqual(card(6, [a, b, later], done: ["a", "b"]), .done(b))
        XCTAssertEqual(card(6, [a, b, later], done: ["a", "b"], rated: ["b"]), .perfect)
        XCTAssertEqual(card(4, [a, b, later], done: ["a", "b"], rated: ["b"]), .done(a), "un jour passé garde sa carte")
    }

    func testOutline() {
        let o = SessionOutline.make(run("a", 6, zone: 4, times: 6))
        XCTAssertEqual(o.highlight, "6 × 3 min")
        XCTAssertEqual(o.minutes, 30)
        XCTAssertEqual(o.blocks.first?.repeats, 6)
        XCTAssertEqual(o.profile.filter { $0 > 0.7 }.count, 6, "six efforts, six bosses")
        XCTAssertTrue(o.profile.allSatisfy { (0...1).contains($0) })
        XCTAssertTrue(SessionOutline.make(PlannedSession(id: "x", date: key(6), type: .strength, title: "Vide")).blocks.isEmpty)
    }

    private func climb(_ title: String, _ steps: [RunStep], notes: String? = nil) -> PlannedSession {
        let ease = { (n: Double) in RunStep(purpose: nil, goal: StepGoal(type: "time", value: n, unit: "min"), alert: nil) }
        return PlannedSession(id: "m", date: key(6), type: .run, title: title, notes: notes,
                              run: RunWorkout(location: nil, warmup: ease(10), blocks: [RunBlock(iterations: 6, steps: steps)], cooldown: ease(5)))
    }

    /// « 6 fois, 90 s » ne dit rien : on dit ce qu'on répète, et comment on souffle.
    func testRepeatsSaySomething() {
        let up = RunStep(purpose: "work", goal: StepGoal(type: "time", value: 60, unit: "s"), alert: StepAlert(type: "hrZone", zone: 4, min: nil, max: nil))
        let down = RunStep(purpose: "recovery", goal: StepGoal(type: "time", value: 90, unit: "s"), alert: nil)
        let stairs = SessionOutline.make(climb("Escaliers", [up, down])).blocks
        XCTAssertEqual(stairs.map(\.title), ["Échauffement", "6 montées de 1 min", "Retour au calme"])
        XCTAssertEqual(stairs.map(\.amount), ["10 min", "15 min", "5 min"])
        XCTAssertEqual(stairs.map(\.detail), ["tranquille", "fort", "tranquille"])
        XCTAssertEqual(stairs[1].note, "1 min 30 pour redescendre")
        XCTAssertEqual(SessionOutline.make(climb("Côtes 6 × 1 min", [up, down])).blocks[1].title, "6 côtes de 1 min")
        let track = RunStep(purpose: "work", goal: StepGoal(type: "distance", value: 400, unit: "m"), alert: StepAlert(type: "pace", zone: nil, min: "4:30", max: "4:40"))
        let laps = SessionOutline.make(climb("Fractionné", [track, down])).blocks[1]
        XCTAssertEqual([laps.title, laps.note, laps.detail], ["6 fois 400 m", "1 min 30 de récup", "vite"])
        XCTAssertNotNil(laps.minutes, "durée du bloc : ce qui reste de la séance")
        // Montée complète, sans durée : jamais « 6 fois, libre ».
        let open = RunStep(purpose: "work", goal: StepGoal(type: "open", value: nil, unit: nil), alert: nil)
        XCTAssertEqual(SessionOutline.make(climb("Escaliers", [open, down])).blocks[1].title, "6 montées")
        XCTAssertEqual(SessionOutline.make(climb("Escaliers", [open, down], notes: "Parc : 6 répétitions de 3 montées enchaînées.")).blocks[1].title, "6 fois 3 montées")
    }

    func testRepeatsPageShowsEffortThenRest() {
        let up = RunStep(purpose: "work", goal: StepGoal(type: "time", value: 60, unit: "s"), alert: StepAlert(type: "hrZone", zone: 4, min: nil, max: nil))
        let down = RunStep(purpose: "recovery", goal: StepGoal(type: "time", value: 90, unit: "s"), alert: nil)
        let block = SessionBlock.make(climb("Escaliers", [up, down]))[1]
        XCTAssertEqual(block.title, "6 montées")
        XCTAssertEqual(block.how, "Zone cardio 4 : tu ne dis plus que quelques mots.")
        XCTAssertEqual(block.rows.map(\.name), ["Monte fort", "Redescends en marchant"])
        XCTAssertEqual(block.rows.map(\.value), ["1 min", "1 min 30"])
    }

    // MARK: Page de la séance : rien de répété, rien de perdu

    func testNotesKeepOnlyWhatThePageDoesNotSay() {
        var s = run("a", 6, zone: 4, times: 6)
        s.notes = "- Footing en **zone 2** : tu dois pouvoir parler.\n- Reste sur du plat.\n- Séance proposée par l'app."
        XCTAssertEqual(SessionBlock.usefulNotes(s), ["Footing en zone 2 : tu dois pouvoir parler.", "Reste sur du plat."])
    }

    func testWithoutBlocksTheNotesStay() {
        let s = PlannedSession(id: "x", date: key(6), type: .strength, title: "Cours", notes: "À la salle.\nProtège tes poignets.")
        XCTAssertTrue(SessionBlock.make(s).isEmpty)
        XCTAssertEqual(SessionBlock.usefulNotes(s), ["Protège tes poignets."])
        XCTAssertEqual(SessionBlock.place(s), "À la salle")
    }

    // Une consigne d'échauffement écrite par quelqu'un, ou sans bloc pour la dire, n'est jamais cachée.
    func testWarmupAdviceIsNeverLost() {
        let written = "Échauffement obligatoire : arrête si douleur."
        let generated = "- **Échauffement 5 min** : mobilité articulaire puis cardio léger."
        var plain = run("a", 6)
        plain.notes = written + "\n" + generated
        XCTAssertEqual(SessionBlock.usefulNotes(plain).count, 2, "pas de bloc d'échauffement : tout reste")
        plain.run?.warmup = RunStep(purpose: "work", goal: StepGoal(type: "time", value: 5, unit: "min"), alert: nil)
        XCTAssertEqual(SessionBlock.usefulNotes(plain), [written])
    }

    // Une seule étape : la durée n'est dite qu'une fois.
    func testSingleStepBlockHasNoRow() {
        XCTAssertTrue(SessionBlock.usefulNotes(run("a", 6)).isEmpty)
        XCTAssertEqual(SessionBlock.make(run("a", 6)).map(\.rows.count), [0])
        XCTAssertEqual(SessionBlock.make(run("a", 6, times: 6)).map(\.rows.count), [2])
    }
}
