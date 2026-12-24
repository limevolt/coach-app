// DayOffPlannerTests.swift — « Pas dispo » ou « Autre sport » un jour donné (#232) : une règle = un test.
// Semaines fictives : lundi 4 au dimanche 10 mars 2030.

import XCTest
@testable import Coach

final class DayOffPlannerTests: XCTestCase {
    private let cal = Calendar.current

    private func at(_ day: Int, hour: Int = 9) -> Date {
        cal.date(from: DateComponents(year: 2030, month: 3, day: day, hour: hour))!
    }

    private func key(_ day: Int) -> String { String(format: "2030-03-%02d", day) }

    private func step(_ minutes: Double, zone: Int, purpose: String = "work") -> RunStep {
        RunStep(purpose: purpose, goal: StepGoal(type: "time", value: minutes, unit: "min"),
                alert: StepAlert(type: "hrZone", zone: zone))
    }

    private func easy(_ id: String, _ day: Int) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .run, title: "Footing",
                       run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step(40, zone: 2)])]))
    }

    private func quality(_ id: String, _ day: Int) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .run, title: "Fractionné",
                       run: RunWorkout(warmup: step(15, zone: 2),
                                       blocks: [RunBlock(iterations: 6, steps: [step(3, zone: 4), step(2, zone: 1, purpose: "recovery")])],
                                       cooldown: step(10, zone: 1)))
    }

    private func long(_ id: String, _ day: Int, minutes: Double = 90) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .run, title: "Sortie longue",
                       run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step(minutes, zone: 2)])]))
    }

    private func strength(_ id: String, _ day: Int, legs: Bool = false) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .strength, title: "Renfo",
                       strength: StrengthWorkout(exercises: [Exercise(name: legs ? "Squat" : "Pompes", sets: 4, reps: 10)]))
    }

    private func circuit(_ id: String, _ day: Int) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .circuit, title: "Circuit")
    }

    private func change(_ day: Int, _ reason: DayOff.Reason = .unavailable, _ sessions: [PlannedSession],
                        days: Set<Int> = [], gym: Set<Int> = [], classDay: Int? = nil, done: Set<String> = [],
                        others: [DayOff] = [], now: Int = 4) -> DayOffChange {
        DayOffPlanner(trainingDays: days, gymDays: gym, classDay: classDay, isDone: { done.contains($0) }, others: others)
            .plan(DayOff(date: key(day), reason: reason), sessions: sessions, now: at(now))
    }

    private func dates(_ c: DayOffChange) -> [String: String] {
        Dictionary(uniqueKeysWithValues: c.after.map { ($0.id, $0.date) })
    }

    // MARK: Recaser

    func testSessionMovesToTheNearestFreeTrainingDay() {
        // Mardi libéré ; mercredi libre et permis.
        XCTAssertEqual(dates(change(5, [easy("e", 5)], days: [2, 3, 6])), ["e": key(6)])
        // Après plutôt qu'avant, à égalité.
        XCTAssertEqual(dates(change(6, [easy("e", 6)], days: [2, 3, 4])), ["e": key(7)])
        // Jamais un jour déjà passé.
        XCTAssertEqual(dates(change(7, [easy("e", 7)], days: [3, 4, 7], now: 7)), ["e": key(10)])
        // Hors des jours d'entraînement : supprimée.
        XCTAssertEqual(change(5, [easy("e", 5)], days: [2]).dropped.map(\.id), ["e"])
    }

    func testNeverNextWeek() {
        let c = change(10, [easy("e", 10)], now: 10)
        XCTAssertEqual(c.dropped.map(\.id), ["e"], "dimanche : plus de jour cette semaine")
    }

    func testKeySessionKeepsItsDistanceFromHardDays() {
        // Fractionné du mardi ; sortie longue le samedi : mercredi et jeudi conviennent, pas vendredi.
        XCTAssertEqual(dates(change(5, [quality("q", 5), long("l", 9)])), ["q": key(6)])
        XCTAssertEqual(change(5, [quality("q", 5), long("l", 9)], days: [2, 5, 7]).dropped.map(\.id), ["q"],
                       "vendredi et dimanche collés à la sortie longue : pas de place")
    }

    func testStrengthNeverMakesThreeHardDaysOrTouchesAKeySession() {
        let week = [strength("r", 5, legs: true), quality("q", 7), long("l", 10)]
        XCTAssertEqual(dates(change(5, week)), ["r": key(4)], "mercredi, vendredi et samedi collés à une séance clé")
        XCTAssertEqual(dates(change(5, week, now: 5))["r"], nil)
    }

    func testImportantSessionTakesTheDayOfAnEasyOne() {
        // Jeudi : fractionné ; mardi et samedi : footings ; pas de jour libre permis.
        let week = [easy("e1", 5), quality("q", 7), easy("e2", 9)]
        let c = change(7, week, days: [2, 4, 6])
        XCTAssertEqual(dates(c), ["q": key(9)])
        XCTAssertEqual(c.dropped.map(\.id), ["e2"], "la séance la moins importante est supprimée")
    }

    func testEasySessionMovesAsideWhenAnotherDayIsFree() {
        // Samedi libéré : la sortie longue ne peut pas aller vendredi (jeudi dur), elle prend le dimanche du footing,
        // qui va vendredi.
        let week = [quality("q", 7), long("l", 9), easy("e", 10)]
        let c = change(9, week, days: [4, 5, 6, 7], now: 7)
        XCTAssertEqual(dates(c), ["l": key(10), "e": key(8)])
        XCTAssertTrue(c.dropped.isEmpty)
    }

    func testMostImportantSessionFirst() {
        // Deux séances le même jour, un seul jour libre : la sortie longue passe avant le renfo.
        let c = change(9, [strength("r", 9), long("l", 9)], days: [6, 7], now: 9)
        XCTAssertEqual(dates(c), ["l": key(10)])
        XCTAssertEqual(c.dropped.map(\.id), ["r"])
    }

    func testGymSessionPrefersAnotherGymDay() {
        XCTAssertEqual(dates(change(5, [strength("r", 5)], days: [2, 3, 5], gym: [2, 5])), ["r": key(8)])
    }

    func testClassIsNeverMoved() {
        XCTAssertEqual(change(7, [circuit("c", 7)], classDay: 4).dropped.map(\.id), ["c"])
        XCTAssertEqual(change(7, [circuit("c", 7)]).dropped, [])
    }

    func testDoneAndGeneratedSessionsStay() {
        let generated = easy(SessionGenerator.idPrefix + "x", 5)
        let c = change(5, [easy("e", 5), generated], done: ["e"])
        XCTAssertTrue(c.before.isEmpty)
    }

    func testAnotherDayOffIsNeverChosen() {
        let c = change(5, [easy("e", 5)], days: [2, 3, 5], others: [DayOff(date: key(6), reason: .unavailable)])
        XCTAssertEqual(dates(c), ["e": key(8)])
    }

    // MARK: Autre sport

    func testHardSportCountsAsAHardDay() {
        // Fractionné du jeudi : ni mercredi ni vendredi (collés au sport dur) ; samedi.
        XCTAssertEqual(dates(change(7, .hardSport, [quality("q", 7)])), ["q": key(9)])
        XCTAssertEqual(dates(change(7, .easySport, [quality("q", 7)])), ["q": key(8)])
    }

    func testHardSportLightensTheNextHardSession() {
        let c = change(5, .hardSport, [quality("q", 6)])
        XCTAssertEqual(c.lightened.map(\.id), ["q"])
        XCTAssertEqual(c.after.first?.coachNote, DayOffPlanner.sportNote)
        XCTAssertTrue(ReplacementPlanner.isSportLightNote(DayOffPlanner.sportNote))
        XCTAssertTrue(change(5, .hardSport, [easy("e", 6)]).before.isEmpty, "un footing reste tel quel")
        XCTAssertTrue(change(5, .easySport, [quality("q", 6)]).before.isEmpty)
        XCTAssertTrue(change(5, .unavailable, [quality("q", 6)]).before.isEmpty)
    }

    // MARK: Sortie longue supprimée

    func testDroppedLongRunCapsTheNextOnes() {
        let week = [long("l1", 10, minutes: 80), long("l2", 17, minutes: 100)]
        let c = change(10, week, now: 10)
        XCTAssertEqual(c.dropped.map(\.id), ["l1"])
        XCTAssertEqual(c.after.first { $0.id == "l2" }?.plannedMinutes ?? 0, 80, accuracy: 5)
        XCTAssertTrue(ReplacementPlanner.isLongRunReplacedNote(DayOffPlanner.longRunNote))
    }

    // MARK: Appliquer, annuler

    private func plan(_ sessions: [PlannedSession]) -> TrainingPlan {
        TrainingPlan(schemaVersion: 1, planId: "fictif", version: 1, title: "Fictif", sessions: sessions)
    }

    func testUndoPutsEverythingBack() {
        let week = [easy("e1", 5), quality("q", 7), easy("e2", 9)]
        let p = plan(week)
        let c = change(7, week, days: [2, 4, 6])
        let changed = DayOffPlanner.apply(c, to: p)
        XCTAssertEqual(changed.sessions.map(\.id), ["e1", "q"])
        XCTAssertEqual(DayOffPlanner.undo(c, in: changed, isDone: { _ in false }), p)
        // Faite entre-temps : elle reste où elle a été faite.
        let done = DayOffPlanner.undo(c, in: changed, isDone: { $0 == "q" })
        XCTAssertEqual(done.sessions.first { $0.id == "q" }?.date, key(9))
    }

    func testMovedSessionRemembersItsDay() {
        let c = change(5, [easy("e", 5)], days: [2, 3])
        XCTAssertEqual(c.after.first?.originalDate, key(5))
        XCTAssertTrue(DayOffPlanner.line(easy("e", 5), in: c).contains("au lieu de"))
    }

    /// Le contenu a changé depuis (charge du lundi) : elle retrouve son jour, avec son nouveau contenu.
    func testUndoKeepsALaterChange() {
        let c = change(5, [easy("e", 5)], days: [2, 3])
        var p = DayOffPlanner.apply(c, to: plan([easy("e", 5)]))
        p.sessions[0].title = "Footing plus long"
        let back = DayOffPlanner.undo(c, in: p, isDone: { _ in false })
        XCTAssertEqual(back.sessions[0].date, key(5))
        XCTAssertNil(back.sessions[0].originalDate)
        XCTAssertEqual(back.sessions[0].title, "Footing plus long")
    }
}
