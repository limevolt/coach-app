// RaceTalkTests.swift — les courses officielles : réponses du coach, création du plan, accueil et plan suivant (#177).
// Données fictives.

import XCTest
@testable import Coach

@MainActor
final class RaceTalkTests: XCTestCase {
    private let today = StrictDate.date("2030-01-07")!

    private func race(_ date: String, km: Double = 10, relaxed: Bool = false, id: String? = nil) -> PlanRace {
        PlanRace(id: id ?? date, date: date, km: km, relief: "flat", relaxed: relaxed)
    }

    private func settings(_ races: [PlanRace] = []) -> PlanSettings {
        var s = PlanSettings(id: "demo", name: "Plan de démo", objective: .event(name: "Semi fictif", date: "2030-06-16"),
                             modules: [ModuleChoice(module: .run)], principal: .run, trainingDays: [2, 4, 7], sessionMinutes: 60, gymDays: [],
                             startLevel: .health, intensity: .firm, startDate: "2030-01-07")
        s.goal = GoalProfile(distance: .half, terrain: .flat)
        s.races = races
        return s
    }

    // MARK: Ce que répond le coach

    func testAnswers() {
        let fits = RaceTalk.answer(race("2030-03-10"), in: settings(), today: today)
        XCTAssertEqual(fits.choices, [.add, .otherDate, .drop])
        XCTAssertEqual(fits.text, "Ça rentre. Ton semi reste la priorité.")
        XCTAssertEqual(fits.lines.map(\.name), ["10 km", "2 jours avant", "3 jours après", "Ensuite"])

        let close = RaceTalk.answer(race("2030-06-09"), in: settings(), today: today)
        XCTAssertEqual(close.fact, "C'est 7 jours avant ton semi.")
        XCTAssertEqual(close.choices, [.relax, .otherDate, .drop])

        let after = race("2030-10-20")
        XCTAssertEqual(RaceTalk.answer(after, in: settings(), today: today).choices.prefix(2), [.nextGoal, .justRace])
        XCTAssertEqual(RaceTalk.answer(after, in: settings(), decided: true, today: today).choices.first, .add)
    }

    func testMovingTheGoalWarnsAboutTheRace() {
        XCTAssertNil(RaceTalk.conflict(in: settings([race("2030-03-10")]), today: today))
        XCTAssertNotNil(RaceTalk.conflict(in: settings([race("2030-06-09")]), today: today))
    }

    /// Bien plus long que ce que le plan prépare : prévenir, proposer tranquille, jamais un marathon sans base.
    func testTooLongForThePlan() {
        XCTAssertEqual(RaceTalk.answer(race("2030-03-10", km: 42.2), in: settings(), today: today).choices, [.drop])
        var fitness = settings()
        fitness.objective = .fitness; fitness.goal = nil; fitness.sessionMinutes = 30
        XCTAssertEqual(RaceTalk.answer(race("2030-02-10", km: 42.2), in: fitness, today: today).choices, [.drop])
        XCTAssertEqual(RaceTalk.answer(race("2030-02-10", km: 21.1), in: fitness, today: today).choices, [.relax, .drop])
        XCTAssertEqual(RaceTalk.answer(race("2030-02-10", km: 10), in: fitness, today: today).choices.first, .add)
    }

    func testDates() {
        XCTAssertEqual(RaceTalk.day("2030-03-01", today: today), "vendredi 1er mars")
        XCTAssertEqual(RaceTalk.day("2031-03-01", today: today), "samedi 1er mars 2031")
    }

    func testOneNextGoalAtATime() {
        var s = settings()
        var a = race("2030-10-20"), b = race("2030-11-24")
        a.isNextGoal = true; b.isNextGoal = true
        s.put(b); s.put(a)
        XCTAssertEqual(s.races.map(\.date), ["2030-10-20", "2030-11-24"])
        XCTAssertEqual(s.races.filter(\.isNextGoal).map(\.id), [a.id])
    }

    func testNearestDistance() {
        XCTAssertEqual([5, 10, 13, 21.1, 42.2].map(GoalDistance.nearest), [.k5, .k10, .other, .half, .marathon])
    }

    // MARK: Le plan suivant

    func testNextPlanStartsAfterTheRecovery() throws {
        var next = race("2030-10-20")
        next.isNextGoal = true
        let old = settings([next])
        let day = StrictDate.date("2030-06-18")!
        XCTAssertEqual(old.nextGoal(after: day), next)
        let s = old.following(next, runMinutesPerWeek: 180, sessionsPerWeek: 3, today: day)
        XCTAssertEqual(s.objective, .event(name: "10 km", date: "2030-10-20"))
        XCTAssertEqual(s.goal?.distance, .k10)
        XCTAssertEqual(s.startDate, "2030-06-24", "sept jours de récupération après le semi")
        XCTAssertTrue(s.resumesAfterRace)
        XCTAssertTrue(s.races.isEmpty)
        XCTAssertNotEqual(s.id, old.id)
        let plan = try PlanGenerator(settings: s, profile: AthleteProfile(), start: s.startingPoint ?? .unknown).generate(today: day).plan
        XCTAssertGreaterThanOrEqual(plan.sessions.map(\.date).min() ?? "", "2030-06-24")
    }

    func testHabitsComeFromOrdinaryWeeks() throws {
        var s = settings()
        s.startingPoint = StartingPoint(runMinutesPerWeek: 150, sessionsPerWeek: 3)
        let plan = try PlanGenerator(settings: s, profile: AthleteProfile(), start: s.startingPoint!).generate(today: today).plan
        let habits = PlanHabits.make(plan, before: StrictDate.date("2030-06-16")!, isDone: { _ in true })
        XCTAssertEqual(habits.sessions, 3)
        XCTAssertGreaterThan(habits.runMinutes ?? 0, 100)
        XCTAssertNil(PlanHabits.make(TrainingPlan(schemaVersion: 1, planId: "vide", version: 1, title: "Vide", notes: nil, goals: nil, sessions: []), before: today, isDone: { _ in true }).runMinutes)
        XCTAssertNil(PlanHabits.make(plan, before: StrictDate.date("2030-06-16")!, isDone: { _ in false }).runMinutes, "rien de fait, rien de supposé")
    }

    // MARK: Accueil

    func testRaceDayHasItsCard() {
        let session = PlannedSession(id: "a", date: "2030-03-07", type: .run, title: "Footing")
        var plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Démo", notes: nil, goals: nil, sessions: [session])
        plan.races = [race("2030-03-10", relaxed: true)]
        let week = WeekOverview.make(plan: plan, isDone: { _ in true }, now: StrictDate.date("2030-03-10")!)
        let expected = WeekOverview.RaceDay(title: "10 km", relaxed: true)
        XCTAssertEqual(week.days.last?.race, expected)
        XCTAssertEqual(week.days.last.map { HomeDay.kind($0, week: week, isDone: { _ in true }, isRated: { _ in true }) }, .race(expected),
                       "la course passe avant la semaine parfaite")
    }

    /// La veille de l'objectif, dernière séance passée : le plan n'est pas « bouclé ».
    func testPlanIsNotOverTheDayBefore() {
        let session = PlannedSession(id: "a", date: "2030-03-07", type: .run, title: "Footing")
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Démo", notes: nil,
                                goals: [PlanGoal(id: "g", title: "10 km", date: "2030-03-10")], sessions: [session])
        func over(_ day: String) -> Bool { WeekOverview.make(plan: plan, isDone: { _ in true }, now: StrictDate.date(day)!).planEnded }
        XCTAssertFalse(over("2030-03-09"))
        XCTAssertTrue(over("2030-03-11"))
    }

    /// Une course réduite à l'essentiel se lit ; une course impossible est laissée de côté, pas le plan.
    func testImportedRaces() throws {
        let json = #"{"schemaVersion":1,"planId":"p","version":1,"title":"Démo","sessions":[],"races":[{"date":"2030-03-10","km":10},{"date":"2030-04-10","km":1e300},{"km":5}]}"#
        let plan = try JSONDecoder().decode(TrainingPlan.self, from: Data(json.utf8))
        XCTAssertEqual(plan.races?.map(\.km), [10])
        XCTAssertEqual(plan.races?.first?.relaxed, false)
    }

    /// Objectif repoussé après la course suivante : elle redevient une étape.
    func testNextGoalFlagFollowsTheGoal() {
        var next = race("2030-10-20")
        next.isNextGoal = true
        XCTAssertTrue(next.checkedNextGoal(goal: "2030-06-16").isNextGoal)
        XCTAssertFalse(next.checkedNextGoal(goal: "2030-11-10").isNextGoal)
    }

    // MARK: Création du plan

    /// Jusqu'à la page « D'autres courses officielles ? ».
    private func talkAtRaces() -> FirstTalk {
        let t = FirstTalk(draft: PlanDraft(today: today, profile: AthleteProfile()))
        t.goals = [.race]; t.km = 21.1; t.terrain = .flat; t.date = StrictDate.date("2030-06-16")
        for _ in 0..<4 { t.answer(today: today) }
        return t
    }

    private func add(_ date: String, km: Double = 10, to t: FirstTalk) {
        t.addRace()
        t.race.km = km; t.race.relief = "flat"; t.raceDay = StrictDate.date(date)
        for _ in 0..<3 { t.answer(today: today) }
    }

    func testAddingRacesWhileCreating() {
        let t = talkAtRaces()
        XCTAssertEqual(t.question, .races)
        XCTAssertEqual(t.goalLine.title, "Semi")
        XCTAssertEqual(t.answerTitle, "Non, juste celle-là")
        add("2030-03-10", to: t)
        XCTAssertEqual(t.question, .races)
        XCTAssertEqual(t.says, "Ton semi reste la priorité.")
        add("2030-04-14", to: t); add("2030-05-12", to: t)
        XCTAssertEqual(t.races.count, 3)
        XCTAssertEqual(t.says, "Trois, c'est le maximum.")
        t.addRace()
        XCTAssertEqual(t.question, .races, "pas de quatrième")
        t.removeRace(t.races[0].id)
        XCTAssertEqual(t.races.map(\.date), ["2030-04-14", "2030-05-12"])
        t.answer(today: today)
        XCTAssertEqual(t.question, .sports)
        t.back()
        XCTAssertEqual(t.question, .races, "les pages d'une course ajoutée ne se rouvrent pas")
        t.back()
        XCTAssertEqual(t.question, .date)
    }

    func testRaceTooCloseWhileCreating() {
        let t = talkAtRaces()
        add("2030-06-09", to: t)
        XCTAssertEqual(t.question, .raceAnswer)
        XCTAssertEqual(t.title, "C'est 7 jours avant ton semi.")
        XCTAssertFalse(t.canAnswer)
        t.raceChoice = .otherDate; t.answer(today: today)
        XCTAssertEqual(t.question, .raceDate)
        t.answer(today: today)
        t.raceChoice = .relax; t.answer(today: today)
        XCTAssertEqual(t.question, .races)
        XCTAssertEqual(t.races.map(\.relaxed), [true])
        add("2030-06-10", to: t)
        t.raceChoice = .drop; t.answer(today: today)
        XCTAssertEqual(t.races.count, 1)
    }

    func testRacesReachThePlanAndTheSummary() throws {
        let t = talkAtRaces()
        add("2030-03-10", to: t)
        t.answer(today: today)
        t.sports = [.run]; t.days = [2, 4, 7]; t.nothingAtHome = true; t.effort = .right
        while !t.isFinished { t.answer(today: today) }
        XCTAssertEqual(t.draft.settings(today: today).races.map(\.date), ["2030-03-10"])
        XCTAssertEqual(t.draft.issues(today: today), [])
        // Corriger depuis le résumé, puis y revenir.
        t.reopenRaces()
        XCTAssertEqual(t.question, .races)
        t.removeRace(t.races[0].id)
        t.answer(today: today)
        XCTAssertTrue(t.isFinished)
        XCTAssertTrue(t.draft.settings(today: today).races.isEmpty)
        t.back()
        XCTAssertEqual(t.question, .effort)
    }

    func testChangingTheGoalDateDropsRacesTooClose() {
        let t = talkAtRaces()
        add("2030-03-10", to: t)
        t.back()
        t.date = StrictDate.date("2030-03-17")
        t.answer(today: today)
        XCTAssertTrue(t.races.isEmpty)
        XCTAssertTrue(t.says.contains("retiré"))
    }
}
