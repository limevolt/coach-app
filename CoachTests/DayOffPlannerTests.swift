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

    private func change(_ day: Int, _ sessions: [PlannedSession], days: Set<Int> = [], gym: Set<Int> = [],
                        classDay: Int? = nil, done: Set<String> = [], others: [DayOff] = [], now: Int = 4) -> DayOffChange {
        change(day, .unavailable, sessions, days: days, gym: gym, classDay: classDay, done: done, others: others, now: now)
    }

    private func change(_ day: Int, _ reason: DayOff.Reason, _ sessions: [PlannedSession],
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
        XCTAssertEqual(DayOffPlanner.undo(c, in: changed, isLocked: { _ in false }, now: at(4)), p)
        // Faite entre-temps : elle reste où elle a été faite.
        let done = DayOffPlanner.undo(c, in: changed, isLocked: { $0 == "q" }, now: at(4))
        XCTAssertEqual(done.sessions.first { $0.id == "q" }?.date, key(9))
    }

    func testMovedSessionRemembersItsDay() {
        let c = change(5, [easy("e", 5)], days: [2, 3])
        XCTAssertEqual(c.after.first?.originalDate, key(5))
        XCTAssertTrue(DayOffPlanner.line(easy("e", 5), in: c).contains("au lieu de"))
    }

    // MARK: Avant une course

    func testNothingHardJustBeforeARace() {
        func dates(_ s: PlannedSession, days: Set<Int>) -> [String: String] {
            let c = DayOffPlanner(trainingDays: days, isDone: { _ in false }, goals: [at(10, hour: 0)])
                .plan(DayOff(date: key(5), reason: .unavailable), sessions: [s], now: at(4))
            return self.dates(c)
        }
        // Course le dimanche 10. Fractionné du mardi : mercredi oui (4 jours avant), jeudi ou samedi non.
        XCTAssertEqual(dates(quality("q", 5), days: [2, 3, 4, 6]), ["q": key(6)])
        XCTAssertEqual(dates(quality("q", 5), days: [2, 4, 6, 7]), [:])
        // Footing : jusqu'à l'avant-veille.
        XCTAssertEqual(dates(easy("e", 5), days: [2, 5]), ["e": key(8)])
        XCTAssertEqual(dates(easy("e", 5), days: [2, 6, 7]), [:])
    }

    // MARK: Aujourd'hui, sport déjà fait

    func testTodayAfternoonOnlyForALaterSession() {
        var timed = easy("e", 6)
        let planner = DayOffPlanner(trainingDays: [2, 3], isDone: { _ in false })
        let off = DayOff(date: key(6), reason: .unavailable)
        XCTAssertEqual(dates(planner.plan(off, sessions: [timed], now: at(5, hour: 9))), ["e": key(5)])
        XCTAssertEqual(dates(planner.plan(off, sessions: [timed], now: at(5, hour: 14))), [:])
        timed.time = "19:00"
        XCTAssertEqual(dates(planner.plan(off, sessions: [timed], now: at(5, hour: 14))), ["e": key(5)])
        XCTAssertEqual(dates(planner.plan(off, sessions: [timed], now: at(5, hour: 21))), [:])
    }

    func testHardSportAlreadyDoneIsAHardDay() {
        // Sport dur fait mardi : le fractionné de jeudi ne vient pas mercredi.
        let c = DayOffPlanner(trainingDays: [3, 4, 6], isDone: { _ in false }, hardSportDone: [key(5)])
            .plan(DayOff(date: key(7), reason: .unavailable), sessions: [quality("q", 7)], now: at(6))
        XCTAssertEqual(dates(c), ["q": key(9)])
        // Ni le jour même, par-dessus le sport ; un footing, si.
        let same = DayOffPlanner(trainingDays: [2, 3], isDone: { _ in false }, hardSportDone: [key(5)])
        XCTAssertEqual(dates(same.plan(DayOff(date: key(6), reason: .unavailable), sessions: [quality("q", 6)], now: at(5))), [:])
        XCTAssertEqual(dates(same.plan(DayOff(date: key(6), reason: .unavailable), sessions: [easy("e", 6)], now: at(5))), ["e": key(5)])
    }

    /// Placée aujourd'hui le matin : un nouveau calcul l'après-midi ne la supprime pas.
    func testSessionAlreadyPlacedTodayStays() {
        let c = DayOffPlanner(trainingDays: [2, 3], isDone: { _ in false }, alreadyToday: ["e"])
            .plan(DayOff(date: key(6), reason: .unavailable), sessions: [easy("e", 6)], now: at(5, hour: 14))
        XCTAssertEqual(dates(c), ["e": key(5)])
    }

    func testCapStartsFromTheLongestRecentRun() {
        // Semaine allégée : 65 min supprimées, mais 100 min courues récemment. Les suivantes ne reculent pas.
        let c = DayOffPlanner(trainingDays: [], isDone: { _ in false }, longestRun: 100)
            .plan(DayOff(date: key(10), reason: .unavailable),
                  sessions: [long("l1", 10, minutes: 65), long("l2", 17, minutes: 100)], now: at(10))
        XCTAssertEqual(c.dropped.map(\.id), ["l1"])
        XCTAssertTrue(c.after.isEmpty)
    }

    func testClassLineSaysItKeepsItsDay() {
        let c = change(7, [circuit("c", 7)], classDay: 4)
        XCTAssertTrue(DayOffPlanner.line(circuit("c", 7), in: c).contains("le cours garde son jour"))
    }

    // MARK: Plusieurs jours libérés

    private func off(_ day: Int, _ reason: DayOff.Reason = .unavailable) -> DayOff { DayOff(date: key(day), reason: reason) }

    /// Libère des jours, puis les annule dans tous les ordres : le plan prévu revient toujours, et aucune séance ne
    /// reste sur un jour encore libéré.
    func testCancellingInAnyOrderGivesThePlanBack() {
        let week = [easy("e1", 5), easy("e2", 6), quality("q", 7), long("l", 10)]
        let planner = DayOffPlanner(trainingDays: [2, 3, 4, 5, 7], isDone: { _ in false })
        func orders(_ list: [Int]) -> [[Int]] {
            list.count < 2 ? [list] : list.flatMap { x in orders(list.filter { $0 != x }).map { [x] + $0 } }
        }
        for days in [[5, 6], [7, 5], [5, 6, 7], [10, 7, 5]] {
            for order in orders(days) {
                var p = plan(week)
                var changes: [DayOffChange] = []
                for d in days {
                    let e = planner.edit(key(d), to: off(d), in: p, changes: changes, now: at(4))
                    (p, changes) = (e.plan, e.changes)
                }
                for d in order {
                    let e = planner.edit(key(d), to: nil, in: p, changes: changes, now: at(4))
                    (p, changes) = (e.plan, e.changes)
                    let free = Set(changes.map(\.dayOff.date))
                    XCTAssertFalse(p.sessions.contains { free.contains($0.date) }, "\(days) puis \(order)")
                }
                XCTAssertEqual(p, plan(week), "\(days) puis \(order)")
            }
        }
    }

    func testChangingTheReasonStartsFromThePlannedDay() {
        let p = plan([quality("q", 7)])
        let planner = DayOffPlanner(trainingDays: [], isDone: { _ in false })
        let first = planner.edit(key(7), to: off(7), in: p, changes: [], now: at(4))
        XCTAssertEqual(first.plan.sessions[0].date, key(8))
        let second = planner.edit(key(7), to: off(7, .hardSport), in: first.plan, changes: first.changes, now: at(4))
        XCTAssertEqual(second.plan.sessions[0].date, key(9))
        XCTAssertEqual(second.changes.count, 1)
    }

    /// Séance avancée puis faite, ou en cours : elle reste, et la séance dont elle a pris le jour ne revient pas dessus.
    func testUndoNeverStacksOnADoneSessionNorGoesBackInTime() {
        let week = [easy("e1", 5), quality("q", 7), easy("e2", 9)]
        let c = change(7, week, days: [2, 4, 6])   // fractionné samedi, footing du samedi supprimé
        let p = DayOffPlanner.apply(c, to: plan(week))
        XCTAssertEqual(DayOffPlanner.undo(c, in: p, isLocked: { $0 == "q" }, now: at(9)), p)
        XCTAssertEqual(DayOffPlanner.undo(c, in: p, isLocked: { _ in false }, now: at(8)), p,
                       "jeudi est passé : le fractionné reste samedi, le footing ne revient pas dessus")
        XCTAssertFalse(DayOffPlanner.canUndo(c, isLocked: { _ in false }, now: at(8)))
        XCTAssertTrue(DayOffPlanner.canUndo(c, isLocked: { _ in false }, now: at(7)))
    }

    // MARK: Recalcul, sport finalement facile

    func testUnwoundKeepsRemadeWeeksAsTheEngineWroteThem() {
        let week = [easy("e1", 5), quality("q", 7), easy("e2", 9)]
        let c = change(7, week, days: [2, 4, 6])
        let p = DayOffPlanner.apply(c, to: plan(week))
        // Semaine gardée telle quelle : tout revient.
        let kept = DayOffPlanner.unwound(p, changes: [c], keptIds: ["e1", "q"], isLocked: { _ in false }, now: at(4))
        XCTAssertEqual(kept, plan(week))
        // Semaine refaite par le moteur : rien ne s'ajoute.
        XCTAssertEqual(DayOffPlanner.unwound(plan(week), changes: [c], keptIds: [], isLocked: { _ in false }, now: at(4)), plan(week))
        let remade = plan([easy("e1", 5), quality("q", 9)])
        XCTAssertEqual(DayOffPlanner.unwound(remade, changes: [c], keptIds: ["e1"], isLocked: { _ in false }, now: at(4)), remade)
    }

    /// Avancée à mardi, pas faite ; mercredi, le moteur refait la semaine : pas de deuxième séance vendredi.
    func testMissedMovedSessionDoesNotComeBackInARemadeWeek() {
        let c = change(8, [easy("e", 8)], days: [2, 5])
        XCTAssertEqual(dates(c), ["e": key(5)])
        let remade = plan([easy("e", 5), easy("e-v2", 8)])
        XCTAssertEqual(DayOffPlanner.unwound(remade, changes: [c], keptIds: ["e"], isLocked: { _ in false }, now: at(6)), remade)
    }

    func testPlannedDateIsTheOneBeforeTheDaysOff() {
        let planner = DayOffPlanner(trainingDays: [], isDone: { _ in false })
        let one = planner.edit(key(5), to: off(5), in: plan([easy("e", 5)]), changes: [], now: at(4))
        let two = planner.edit(key(6), to: off(6), in: one.plan, changes: one.changes, now: at(4))
        let last = two.plan.sessions[0].date
        XCTAssertNotEqual(last, key(5))
        XCTAssertEqual(DayOffPlanner.plannedDate("e", date: last, changes: two.changes, now: at(4)), key(5))
        XCTAssertEqual(DayOffPlanner.plannedDate("autre", date: key(9), changes: two.changes, now: at(4)), key(9))
    }

    func testSportRatedEasyGivesTheSessionBack() {
        let c = change(5, .hardSport, [quality("q", 6)])
        let p = DayOffPlanner.apply(c, to: plan([quality("q", 6)]))
        let same = DayOffPlanner.settled([c], in: p, easyDays: [key(7)], isLocked: { _ in false })
        XCTAssertEqual(same.changes, [c])
        let back = DayOffPlanner.settled([c], in: p, easyDays: [key(5)], isLocked: { _ in false })
        XCTAssertEqual(back.plan.sessions, [quality("q", 6)])
        XCTAssertEqual(back.changes[0].dayOff.reason, .easySport)
        XCTAssertTrue(back.changes[0].before.isEmpty, "plus rien à annuler")
        XCTAssertEqual(DayOffPlanner.settled([c], in: p, easyDays: [key(5)], isLocked: { _ in true }).plan, p, "faite : inchangée")
    }

    /// Le coach ne refait pas une séance un jour libéré.
    func testReplacementAvoidsADayOff() {
        let squash = HealthActivity(id: "s", start: at(5, hour: 9), end: at(5, hour: 10), kind: "squash", durationSec: 3600,
                                    sourceName: "Test", sourceBundleId: "test.app")
        func day(_ offs: [DayOff]) -> ReplacementDecision.Fate {
            ReplacementPlanner.decide(activity: squash, effort: nil, replaced: strength("r", 5), sessions: [strength("r", 5)],
                                      isDone: { _ in false }, trainingDays: [3, 4], daysOff: offs, now: at(5, hour: 11)).fate
        }
        XCTAssertEqual(day([]), .redoneOn(key(6)))
        XCTAssertEqual(day([off(6)]), .redoneOn(key(7)))
    }

    /// Le contenu a changé depuis (charge du lundi) : elle retrouve son jour, avec son nouveau contenu.
    func testUndoKeepsALaterChange() {
        let c = change(5, [easy("e", 5)], days: [2, 3])
        var p = DayOffPlanner.apply(c, to: plan([easy("e", 5)]))
        p.sessions[0].title = "Footing plus long"
        let back = DayOffPlanner.undo(c, in: p, isLocked: { _ in false }, now: at(4))
        XCTAssertEqual(back.sessions[0].date, key(5))
        XCTAssertNil(back.sessions[0].originalDate)
        XCTAssertEqual(back.sessions[0].title, "Footing plus long")
    }

    // MARK: Échanger deux jours (#286)

    /// Un vrai souci à l'arrivée se dit, même si la séance avait déjà un voisin dur là où elle était.
    func testSwapWarnsAboutTheDayOfArrival() {
        let planner = DayOffPlanner(trainingDays: [], isDone: { _ in false })
        let hard = quality("q", 6), light = easy("e", 9)
        let plan = [circuit("mardi", 5), hard, circuit("vendredi", 8), light]
        XCTAssertEqual(planner.advice(swapping: [hard], with: [light], in: plan), ["La veille est déjà dure."])
    }

    /// Ce qui était déjà vrai avant l'échange n'est pas reproché : deux jours durs voisins, semaine pleine (même à cheval
    /// sur deux semaines), deux sorties longues.
    func testSwapIgnoresWhatWasAlreadyThere() {
        let planner = DayOffPlanner(trainingDays: [], isDone: { _ in false })
        let a = quality("a", 5), b = quality("b", 6)
        XCTAssertEqual(planner.advice(swapping: [a], with: [b], in: [a, b]), [])
        let full = (4...17).map { easy("e\($0)", $0) }
        XCTAssertEqual(planner.advice(swapping: [full[0]], with: [full[1]], in: full), [])
        XCTAssertEqual(planner.advice(swapping: [full[6]], with: [full[7]], in: full), [], "dimanche contre lundi")
        // Le jour de départ avait un souci plus important : la semaine pleine n'est toujours pas de son fait.
        let busy = [easy("l", 4), circuit("m", 5), quality("q", 6), easy("j", 7), easy("v", 8), easy("s", 9), easy("d", 10)]
        XCTAssertEqual(planner.advice(swapping: [busy[2]], with: [busy[4]], in: busy), [])
        let longs = [long("l1", 5), easy("e", 7), long("l2", 9)]
        XCTAssertEqual(planner.advice(swapping: [longs[0]], with: [longs[1]], in: longs), [])
    }

    /// Un cours n'a pas lieu un autre jour : le coach le dit, sans l'empêcher.
    func testMovingAClassIsSaid() {
        let planner = DayOffPlanner(trainingDays: [], classDay: 3, isDone: { _ in false })
        let lesson = circuit("cours", 6), run = easy("e", 7)
        XCTAssertEqual(planner.advice(swapping: [lesson], with: [run], in: [lesson, run]), ["Ton cours a lieu le mercredi."])
        XCTAssertEqual(planner.advice(moving: lesson, to: key(7), in: [lesson]), "Ton cours a lieu le mercredi.")
        XCTAssertNil(planner.advice(moving: lesson, to: key(13), in: [lesson]), "le même jour, une semaine plus tard")
    }
}

/// Le magasin de séances avec des jours libérés (#232). Semaine fictive : lundi 4 au dimanche 10 mars 2030.
@MainActor
final class DayOffStoreTests: XCTestCase {
    private func at(_ day: Int, hour: Int = 9) -> Date {
        Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: day, hour: hour))!
    }

    private func easy(_ id: String, _ day: Int, minutes: Double = 40) -> PlannedSession {
        PlannedSession(id: id, date: String(format: "2030-03-%02d", day), type: .run, title: "Footing",
                       run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
                           RunStep(purpose: "work", goal: StepGoal(type: "time", value: minutes, unit: "min"),
                                   alert: StepAlert(type: "hrZone", zone: 2))])]))
    }

    private func plan(_ sessions: [PlannedSession], version: Int = 1) -> TrainingPlan {
        TrainingPlan(schemaVersion: 1, planId: "demo-pas-dispo", version: version, title: "Plan de démo", sessions: sessions)
    }

    private func makeStore(_ sessions: [PlannedSession]) throws -> IsolatedStore {
        let isolated = try IsolatedStore(self)
        let store = isolated.store
        store.runSync = { _ in "ok" }
        addTeardownBlock { @MainActor in store.cancelScheduledRunSync() }
        store.plan = plan(sessions)
        return isolated
    }

    private func date(_ id: String, _ store: PlanStore) -> String? { store.plan?.sessions.first { $0.id == id }?.date }

    func testFreeADayThenCancel() async throws {
        let isolated = try makeStore([easy("a", 5), easy("b", 7)])
        let store = isolated.store
        let before = store.plan
        await store.setDayOff(DayOff(date: "2030-03-05", reason: .unavailable), now: at(4))
        XCTAssertEqual(date("a", store), "2030-03-06")
        XCTAssertNotNil(store.dayOff(on: at(5)))
        // Relu après un redémarrage.
        let again = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        XCTAssertEqual(again.activityChoices.daysOff, store.activityChoices.daysOff)

        await store.cancelDayOff("2030-03-05", now: at(4))
        XCTAssertEqual(store.plan, before)
        XCTAssertNil(store.dayOff(on: at(5)))
    }

    func testAPastDayIsRefused() async throws {
        let store = try makeStore([easy("a", 5)]).store
        await store.setDayOff(DayOff(date: "2030-03-05", reason: .unavailable), now: at(6))
        XCTAssertTrue(store.activityChoices.daysOff.isEmpty)
    }

    /// Recalcul : la semaine en cours est gardée, « Reprendre le plan prévu » marche toujours.
    func testCancelStillWorksAfterARecalculation() async throws {
        let store = try makeStore([easy("a", 5), easy("b", 12)]).store
        await store.setDayOff(DayOff(date: "2030-03-05", reason: .unavailable), now: at(4))
        await store.setDayOff(DayOff(date: "2030-03-12", reason: .unavailable), now: at(4))
        let current = try XCTUnwrap(store.plan)
        // Semaine du 11 refaite par le moteur : « b » revient au mardi, plus long.
        let kept = current.sessions.filter { $0.id == "a" }
        try await store.applyUpcoming(plan(kept + [easy("b", 12, minutes: 50)], version: 2), keeping: ["a"])
        XCTAssertEqual(date("a", store), "2030-03-06")
        XCTAssertEqual(date("b", store), "2030-03-13", "le jour reste libéré, avec la nouvelle séance")

        await store.cancelDayOff("2030-03-05", now: at(4))
        await store.cancelDayOff("2030-03-12", now: at(4))
        XCTAssertEqual(store.plan?.sessions, [easy("a", 5), easy("b", 12, minutes: 50)])
    }

    /// Le recalcul se compare au plan sans les jours libérés : pas de fausse annonce « séance déplacée ».
    func testComparisonIgnoresDaysOff() async throws {
        let store = try makeStore([easy("a", 5), easy("b", 7)]).store
        let before = store.plan
        await store.setDayOff(DayOff(date: "2030-03-05", reason: .unavailable), now: at(4))
        await store.setDayOff(DayOff(date: "2030-03-06", reason: .unavailable), now: at(4))
        XCTAssertEqual(store.planBeforeAdaptations(), before)
    }

    /// Séance déjà déplacée à la main puis libérée : « Revenir » garde le jour choisi par le coach ou l'utilisateur.
    func testRevertNeverGoesBackToTheFreedDay() async throws {
        let store = try makeStore([easy("a", 5), easy("b", 9)]).store
        await store.move("a", to: "2030-03-05")   // garde une version d'origine à ce jour
        await store.setDayOff(DayOff(date: "2030-03-05", reason: .unavailable), now: at(4))
        await store.revert("a")
        XCTAssertEqual(date("a", store), "2030-03-06")
    }

    // MARK: Conseils sur la semaine d'arrivée (#290)

    func testAdviceOnTheWeekOfArrival() {
        func key(_ day: Int) -> String { String(format: "2030-03-%02d", day) }
        let planner = DayOffPlanner(trainingDays: [1, 2, 3, 4, 5, 6, 7], isDone: { _ in false })
        func easy(_ id: String, _ day: Int, _ title: String = "Footing") -> PlannedSession {
            PlannedSession(id: id, date: key(day), type: .run, title: title,
                           run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
                               RunStep(purpose: "work", goal: StepGoal(type: "time", value: 40, unit: "min"),
                                       alert: StepAlert(type: "hrZone", zone: 2))])]))
        }
        // Lundi 4 mars 2030.
        let long = easy("l1", 3, "Sortie longue"), other = easy("l2", 10, "Sortie longue")
        XCTAssertEqual(planner.advice(moving: long, to: key(6), in: [long, other]), "Tu as déjà une sortie longue cette semaine-là.")
        let six = (4...9).map { easy("e\($0)", $0) }, moved = easy("m", 12)
        XCTAssertEqual(planner.advice(moving: moved, to: key(10), in: six + [moved]), "Il ne te resterait plus de jour de repos cette semaine-là.")
        XCTAssertNil(planner.advice(moving: moved, to: key(10), in: Array(six.dropLast()) + [moved]))
    }
}
