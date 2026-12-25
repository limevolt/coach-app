// HealthLinkingTests.swift — séances Santé enregistrées avec une autre app (#54). Données fictives.

import XCTest
@testable import Coach

final class HealthLinkingTests: XCTestCase {
    private let cal = Calendar(identifier: .gregorian)

    private func session(_ id: String, _ date: String, _ type: SessionType) -> PlannedSession {
        PlannedSession(id: id, date: date, time: "18:00", type: type, title: "Séance \(id)")
    }

    private func activity(_ id: String, _ date: String, _ kind: String, minutes: Double,
                          bundle: String = "com.example.autre") -> HealthActivity {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        let start = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))!
        return HealthActivity(id: id, start: start, end: start.addingTimeInterval(minutes * 60), kind: kind,
                              durationSec: minutes * 60, distanceKm: nil, avgHR: 140,
                              sourceName: "Exercice", sourceBundleId: bundle)
    }

    private func resolve(_ sessions: [PlannedSession], _ activities: [HealthActivity],
                         doneByLog: Set<String> = [], logTimes: [String: Date] = [:],
                         declared: [String: Double] = [:], choices: ActivityChoices = ActivityChoices()) -> HealthLinks {
        HealthLinking.resolve(sessions: sessions, activities: activities, doneByLog: doneByLog, logTimes: logTimes,
                              declared: declared, choices: choices, ownBundlePrefix: "app.coach.fictif", calendar: cal)
    }

    private func at(_ date: String, hour: Int, minute: Int = 0) -> Date {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        return cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour, minute: minute))!
    }

    // MARK: Règle 1 (#221, #236) : rien n'est relié tout seul

    func testSameDaySameTypeStaysExtra() {
        let links = resolve([session("s1", "2030-03-04", .run)], [activity("a1", "2030-03-04", "running", minutes: 40)])
        XCTAssertNil(links.bySession["s1"], "une course d'une autre app ne valide plus la course du jour d'elle-même")
        XCTAssertEqual(links.extras.map(\.id), ["a1"], "elle arrive en gris")
    }

    func testOtherTypeStaysExtra() {
        let links = resolve([session("s1", "2030-03-04", .run)], [activity("a1", "2030-03-04", "squash", minutes: 55)])
        XCTAssertNil(links.bySession["s1"], "un autre sport ne remplace jamais tout seul")
        XCTAssertEqual(links.extras.map(\.id), ["a1"])
    }

    /// #221 : un HIIT lancé dans l'app Exercice ne valide plus le renfo ni le circuit du jour.
    func testHIITNoLongerValidatesStrengthOrCircuit() {
        for type in [SessionType.strength, .circuit] {
            let links = resolve([session("s1", "2030-03-04", type)], [activity("a1", "2030-03-04", "hiit", minutes: 30)])
            XCTAssertNil(links.bySession["s1"])
            XCTAssertEqual(links.extras.map(\.id), ["a1"])
        }
    }

    // MARK: Règle 2 (#236) : séance lancée depuis Coach, validée d'office

    func testRunLaunchedFromCoachIsLinked() {
        var choices = ActivityChoices()
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 11, minute: 50))
        let links = resolve([session("s1", "2030-03-04", .run)],
                            [activity("a1", "2030-03-04", "running", minutes: 8)], choices: choices)
        XCTAssertEqual(links.bySession["s1"]?.activity.id, "a1", "même arrêtée tôt : pas de seuil de durée")
        XCTAssertEqual(links.bySession["s1"]?.kind, .auto)
        XCTAssertTrue(links.extras.isEmpty)
    }

    func testLaunchLinksOnlySameTypeStartingSoonAfter() {
        var choices = ActivityChoices()
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 9))
        let s = session("s1", "2030-03-04", .run)
        // Course 3 h après le départ, squash à l'heure du départ : rien n'est relié.
        let late = resolve([s], [activity("a1", "2030-03-04", "running", minutes: 40)], choices: choices)
        XCTAssertNil(late.bySession["s1"])
        XCTAssertEqual(late.extras.map(\.id), ["a1"])
        choices.launches = []
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 12))
        let other = resolve([s], [activity("a2", "2030-03-04", "squash", minutes: 40)], choices: choices)
        XCTAssertNil(other.bySession["s1"])
        // Avant le départ (au-delà de 5 min) : pas cette séance.
        choices.launches = []
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 12, minute: 10))
        let before = resolve([s], [activity("a3", "2030-03-04", "running", minutes: 40)], choices: choices)
        XCTAssertNil(before.bySession["s1"])
    }

    /// Relancée après « Retirer » : la nouvelle course est reliée, l'ancienne reste en gris.
    func testRelaunchAfterRemovalLinksTheNewRun() {
        var choices = ActivityChoices()
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 12))
        choices.detached.insert("short")
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 13))
        let short = activity("short", "2030-03-04", "running", minutes: 6)
        var full = activity("full", "2030-03-04", "running", minutes: 45)
        full.start = at("2030-03-04", hour: 13, minute: 3)
        full.end = full.start.addingTimeInterval(45 * 60)
        let links = resolve([session("s1", "2030-03-04", .run)], [short, full], choices: choices)
        XCTAssertEqual(links.bySession["s1"]?.activity.id, "full")
        XCTAssertEqual(links.extras.map(\.id), ["short"])
    }

    /// Relecture : course S1 lancée puis abandonnée, S2 lancée 20 min plus tard : la course va au départ le plus récent.
    func testRunGoesToTheLatestLaunchBeforeIt() {
        var choices = ActivityChoices()
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 10))
        choices.recordLaunch("s2", at: at("2030-03-04", hour: 10, minute: 20))
        var run = activity("r", "2030-03-04", "running", minutes: 40)
        run.start = at("2030-03-04", hour: 10, minute: 21)
        run.end = run.start.addingTimeInterval(40 * 60)
        let links = resolve([session("s1", "2030-03-04", .run), session("s2", "2030-03-04", .run)], [run], choices: choices)
        XCTAssertEqual(links.bySession["s2"]?.activity.id, "r")
        XCTAssertNil(links.bySession["s1"])
    }

    /// Relecture : séance faite dans Coach, course coupée en deux : la 2e partie reste en plus (comptée), pas cachée.
    func testSecondActivityOfASessionDoneInCoachStaysExtra() {
        var choices = ActivityChoices()
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 10))
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 10, minute: 40))
        var first = activity("p1", "2030-03-04", "running", minutes: 30)
        first.start = at("2030-03-04", hour: 10, minute: 1)
        first.end = first.start.addingTimeInterval(30 * 60)
        var second = activity("p2", "2030-03-04", "running", minutes: 15)
        second.start = at("2030-03-04", hour: 10, minute: 41)
        second.end = second.start.addingTimeInterval(15 * 60)
        let links = resolve([session("s1", "2030-03-04", .run)], [first, second], doneByLog: ["s1"],
                            logTimes: ["s1": first.end], choices: choices)
        XCTAssertEqual(links.absorbedBySession["s1"]?.id, "p1")
        XCTAssertEqual(links.extras.map(\.id), ["p2"])
    }

    /// Relecture : la course faite reste faite, même après une course lancée des semaines plus tard.
    func testOldLaunchKeepsItsSessionDone() {
        var choices = ActivityChoices()
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 12))
        choices.recordLaunch("s2", at: at("2030-04-20", hour: 9))
        choices.recordLaunch("s2", at: at("2030-04-20", hour: 9))
        XCTAssertEqual(choices.launches.map(\.sessionId), ["s1", "s2"], "gardé ; pas de doublon")
        let links = resolve([session("s1", "2030-03-04", .run)], [activity("a1", "2030-03-04", "running", minutes: 40)],
                            choices: choices)
        XCTAssertEqual(links.bySession["s1"]?.activity.id, "a1")
    }

    private func run(_ id: String, _ hour: Int, _ minute: Int, minutes: Double) -> HealthActivity {
        var a = activity(id, "2030-03-04", "running", minutes: minutes)
        a.start = at("2030-03-04", hour: hour, minute: minute)
        a.end = a.start.addingTimeInterval(minutes * 60)
        return a
    }

    /// Relecture : « Retirer » ne relie pas une autre course commencée peu après le même départ.
    func testRemovedRunKeepsItsLaunch() {
        var choices = ActivityChoices()
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 10))
        choices.detached = ["p1"]
        let sessions = [session("s1", "2030-03-04", .run)]
        let runs = [run("p1", 10, 1, minutes: 10), run("p2", 10, 14, minutes: 30)]
        let links = resolve(sessions, runs, choices: choices)
        XCTAssertNil(links.bySession["s1"], "la séance redevient à faire")
        XCTAssertEqual(links.extras.map(\.id), ["p1", "p2"])
        // Relancée depuis Coach : la nouvelle course compte.
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 10, minute: 13))
        XCTAssertEqual(resolve(sessions, runs, choices: choices).bySession["s1"]?.activity.id, "p2")
    }

    /// Relecture : faux départ, relancée 2 min après : la vraie course est reliée aussi.
    func testFalseStartRelaunchedAtOnceLinksTheRealRun() {
        var choices = ActivityChoices()
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 10))
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 10, minute: 3))
        let links = resolve([session("s1", "2030-03-04", .run)],
                            [run("false", 10, 1, minutes: 1), run("real", 10, 4, minutes: 40)], choices: choices)
        XCTAssertEqual(links.links(for: "s1").map(\.activity.id), ["false", "real"])
        XCTAssertTrue(links.extras.isEmpty)
    }

    /// Relecture : « Démarrer » (iPhone) puis « Commencer » (montre), deux départs pour une seule course.
    func testTwoLaunchesOfOneRunLinkOnlyIt() {
        var choices = ActivityChoices()
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 10))
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 10, minute: 2))
        let links = resolve([session("s1", "2030-03-04", .run)],
                            [run("p1", 10, 3, minutes: 10), run("p2", 10, 20, minutes: 30)], choices: choices)
        XCTAssertEqual(links.links(for: "s1").map(\.activity.id), ["p1"])
        XCTAssertEqual(links.extras.map(\.id), ["p2"])
    }

    /// CodeRabbit : S1 abandonnée, S2 lancée ensuite et courue en deux morceaux. Le deuxième ne revient pas à S1.
    func testSecondPartNeverFallsBackToAnAbandonedLaunch() {
        var choices = ActivityChoices()
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 10))
        choices.recordLaunch("s2", at: at("2030-03-04", hour: 10, minute: 20))
        let links = resolve([session("s1", "2030-03-04", .run), session("s2", "2030-03-04", .run)],
                            [run("p1", 10, 21, minutes: 3), run("p2", 10, 25, minutes: 30)], choices: choices)
        XCTAssertEqual(links.bySession["s2"]?.activity.id, "p1")
        XCTAssertNil(links.bySession["s1"])
        XCTAssertEqual(links.extras.map(\.id), ["p2"])
    }

    /// Relecture : « Je l'ai faite » (heure devinée) et la course du même jour : une seule séance.
    func testDeclaredSessionAbsorbsTheRunOfTheDay() {
        let sessions = [session("s1", "2030-03-04", .run)]   // 45 min par défaut
        let runs = [run("warmup", 9, 0, minutes: 8), run("real", 12, 0, minutes: 42)]
        let evening = ["s1": at("2030-03-04", hour: 18)]
        let links = resolve(sessions, runs, doneByLog: ["s1"], logTimes: evening, declared: ["s1": 1])
        XCTAssertEqual(links.absorbedBySession["s1"]?.id, "real")
        XCTAssertEqual(links.extras.map(\.id), ["warmup"])
        // Séance raccourcie : comparée à la part dite faite.
        XCTAssertEqual(resolve(sessions, [run("short", 12, 0, minutes: 20)], doneByLog: ["s1"], logTimes: evening,
                               declared: ["s1": 0.5]).absorbedBySession["s1"]?.id, "short")
        // Trop courte pour être la séance : elle reste en plus.
        XCTAssertEqual(resolve(sessions, [runs[0]], doneByLog: ["s1"], logTimes: evening, declared: ["s1": 1]).extras.map(\.id), ["warmup"])
    }

    /// Relecture : séance commencée juste après l'arrêt d'une séance guidée : une autre séance, pas un doublon.
    func testActivityStartedRightAfterACoachSessionStaysExtra() {
        let links = resolve([session("s1", "2030-03-04", .run)], [run("next", 10, 12, minutes: 48)],
                            doneByLog: ["s1"], logTimes: ["s1": at("2030-03-04", hour: 10, minute: 8)])
        XCTAssertEqual(links.extras.map(\.id), ["next"])
    }

    /// Relecture : séance marquée avant la mise à jour (sans rang) : elle reste la première.
    func testMainMarkedBeforeTheUpdateStaysFirst() {
        var choices = ActivityChoices()
        choices.mainFor = ["old": "s1", "new": "s1"]
        choices.mainOrder = ["new"]
        let links = resolve([session("s1", "2030-03-04", .run)],
                            [run("new", 9, 0, minutes: 30), run("old", 12, 0, minutes: 30)], choices: choices)
        XCTAssertEqual(links.links(for: "s1").map(\.activity.id), ["old", "new"])
    }

    func testDecoratedShowsReplacementAndExtras() {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let key = Day.key(today)
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Démo", sessions: [session("s1", key, .run)])
        let start = cal.date(byAdding: .hour, value: 1, to: today)!
        let squash = HealthActivity(id: "a1", start: start, end: start.addingTimeInterval(3300), kind: "squash",
                                    durationSec: 3300, distanceKm: nil, avgHR: 150, sourceName: "Exercice",
                                    sourceBundleId: "com.example.autre")
        var choices = ActivityChoices()
        choices.mainFor["a1"] = "s1"
        let links = HealthLinking.resolve(sessions: plan.sessions, activities: [squash], doneByLog: [],
                                          choices: choices, ownBundlePrefix: nil)
        let week = WeekOverview.make(plan: plan, isDone: { links.bySession[$0] != nil }, now: start.addingTimeInterval(4000))
            .decorated(with: links, now: start.addingTimeInterval(4000))
        let day = week.days.first { $0.isToday }
        XCTAssertEqual(day?.status, .done, "la séance compte comme faite")
        XCTAssertEqual(day?.replacement?.id, "a1", "pastille : icône du squash")
        XCTAssertEqual(week.doneCount, 1)
        XCTAssertTrue(week.extras.isEmpty)

        // La course prévue, faite avec une autre app et marquée : la séance elle-même, pas un remplacement (#236).
        let run = HealthActivity(id: "a1", start: start, end: start.addingTimeInterval(5400), kind: "running",
                                 durationSec: 5400, distanceKm: nil, avgHR: 145, sourceName: "Exercice",
                                 sourceBundleId: "com.example.autre")
        let same = HealthLinking.resolve(sessions: plan.sessions, activities: [run], doneByLog: [],
                                         choices: choices, ownBundlePrefix: nil)
        let done = WeekOverview.make(plan: plan, isDone: { same.bySession[$0] != nil }, now: start.addingTimeInterval(6000))
            .decorated(with: same, now: start.addingTimeInterval(6000)).days.first { $0.isToday }
        XCTAssertEqual(done?.status, .done)
        XCTAssertNil(done?.replacement)
    }

    /// #125 : hier, un autre sport choisi comme séance du jour. Le lendemain, le jour est fait
    /// et garde sa carte « faite » (même règle `isDone` que PlanStore : journal ou lien Santé).
    func testPastReplacedDayKeepsDoneCard() {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        let plan = TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Démo",
                                sessions: [session("s1", Day.key(yesterday), .run), session("s2", Day.key(today), .run)])
        let start = cal.date(byAdding: .hour, value: 18, to: yesterday)!
        let squash = HealthActivity(id: "a1", start: start, end: start.addingTimeInterval(3300), kind: "squash",
                                    durationSec: 3300, distanceKm: nil, avgHR: 150, sourceName: "Exercice",
                                    sourceBundleId: "com.example.autre")
        var choices = ActivityChoices()
        choices.mainFor["a1"] = "s1"
        let links = HealthLinking.resolve(sessions: plan.sessions, activities: [squash], doneByLog: [],
                                          choices: choices, ownBundlePrefix: nil)
        let now = cal.date(byAdding: .hour, value: 8, to: today)!
        let week = WeekOverview.make(plan: plan, isDone: { links.bySession[$0] != nil }, now: now)
            .decorated(with: links, now: now)
        let day = week.days.first { cal.isDate($0.date, inSameDayAs: yesterday) }
        // Lundi : hier est dans la semaine d'avant, rien à vérifier sur la semaine affichée.
        guard let day else { return }
        XCTAssertEqual(day.status, .done)
        XCTAssertEqual(day.doneCard?.id, "s1", "même carte que ce jour-là")
        XCTAssertEqual(day.replacement?.id, "a1")
    }

    func testDifferentDayIsExtra() {
        let links = resolve([session("s1", "2030-03-04", .run)], [activity("a1", "2030-03-05", "running", minutes: 40)])
        XCTAssertNil(links.bySession["s1"])
        XCTAssertEqual(links.extras.map(\.id), ["a1"])
    }

    func testNeverCountedTwice() {
        // Séance faite dans Coach et course enregistrée au même moment par une autre app : une seule séance.
        let end = at("2030-03-04", hour: 12, minute: 40)
        let links = resolve([session("s1", "2030-03-04", .run)], [activity("a1", "2030-03-04", "running", minutes: 40)],
                            doneByLog: ["s1"], logTimes: ["s1": end])
        XCTAssertNil(links.bySession["s1"])
        XCTAssertTrue(links.extras.isEmpty)
        XCTAssertEqual(links.absorbed, ["a1"])
        // #236 : commencée après la fin de la séance Coach (arrêtée tôt) : une autre séance, en gris.
        let after = resolve([session("s1", "2030-03-04", .run)], [activity("a1", "2030-03-04", "running", minutes: 40)],
                            doneByLog: ["s1"], logTimes: ["s1": at("2030-03-04", hour: 11)])
        XCTAssertEqual(after.extras.map(\.id), ["a1"])
        // Séance écrite par Coach lui-même (montre) : jamais reprise.
        let own = resolve([session("s2", "2030-03-04", .strength)],
                          [activity("a2", "2030-03-04", "strength", minutes: 30, bundle: "app.coach.fictif.watch")])
        XCTAssertNil(own.bySession["s2"])
        XCTAssertTrue(own.extras.isEmpty)
    }

    func testMainOfTheDayReplacesAndCanBeUndone() {
        let s = session("s1", "2030-03-04", .run)
        let squash = activity("a1", "2030-03-04", "squash", minutes: 55)
        var choices = ActivityChoices()
        choices.mainFor["a1"] = "s1"
        let links = resolve([s], [squash], choices: choices)
        XCTAssertEqual(links.bySession["s1"]?.kind, .main)
        XCTAssertTrue(links.extras.isEmpty)
        // « Ce n'est plus la séance du jour » : redevient une activité en plus, la séance redevient à faire.
        choices.mainFor["a1"] = nil
        choices.detached.insert("a1")
        let undone = resolve([s], [squash], choices: choices)
        XCTAssertNil(undone.bySession["s1"])
        XCTAssertEqual(undone.extras.map(\.id), ["a1"])
    }

    // MARK: Règle 3 (#236) : plusieurs séances principales le même jour

    func testSeveralMainsForTheSameSession() {
        var choices = ActivityChoices()
        choices.mainFor["warmup"] = "s1"
        choices.mainFor["free"] = "s1"
        choices.mainOrder = ["warmup", "free"]
        let links = resolve([session("s1", "2030-03-04", .strength)],
                            [activity("warmup", "2030-03-04", "strength", minutes: 8),
                             activity("free", "2030-03-04", "hiit", minutes: 50)], choices: choices)
        XCTAssertEqual(links.bySession["s1"]?.activity.id, "warmup",
                       "la première marquée reste la première, même si une plus longue est marquée ensuite")
        XCTAssertEqual(links.others["s1"]?.map(\.activity.id), ["free"])
        XCTAssertEqual(links.links(for: "s1").count, 2)
        XCTAssertEqual(links.allLinks.count, 2, "toutes comptent dans la charge")
        XCTAssertEqual(links.session(for: "warmup"), "s1")
        XCTAssertEqual(links.link(for: "warmup")?.kind, .main)
        XCTAssertTrue(links.extras.isEmpty)
    }

    /// #236 : séance commencée dans Coach (journal), puis la vraie séance faite ailleurs : marquable aussi.
    func testMainAddedToASessionDoneInCoach() {
        var choices = ActivityChoices()
        choices.mainFor["free"] = "s1"
        let links = resolve([session("s1", "2030-03-04", .strength)],
                            [activity("free", "2030-03-04", "hiit", minutes: 50)], doneByLog: ["s1"], choices: choices)
        XCTAssertNil(links.bySession["s1"], "faite par son journal")
        XCTAssertEqual(links.others["s1"]?.map(\.activity.id), ["free"])
        XCTAssertTrue(links.extras.isEmpty)
        let sessions = [session("s1", "2030-03-04", .strength)]
        XCTAssertEqual(HealthLinking.replaceable(for: activity("x", "2030-03-04", "hiit", minutes: 20),
                                                 sessions: sessions, isDone: { _ in true }, calendar: cal)?.id, "s1",
                       "une séance déjà faite peut recevoir une autre séance principale")
    }

    // MARK: Escaliers un autre jour, marche active (#221)

    func testStairsDoneAnotherDayCanCountForTheWeekStairs() {
        var stairs = session("st", "2030-03-07", .run)
        stairs.title = "Escaliers"
        let easy = session("s1", "2030-03-05", .run)
        var a = activity("a1", "2030-03-05", "stairClimbing", minutes: 60)
        XCTAssertEqual(HealthLinking.replaceable(for: a, sessions: [easy, stairs], isDone: { _ in false })?.id, "st")
        var choices = ActivityChoices()
        choices.mainFor["a1"] = "st"
        XCTAssertEqual(resolve([easy, stairs], [a], choices: choices).bySession["st"]?.activity.id, "a1")
        // Le titre que le coach donne le plus souvent.
        stairs.title = "Côtes ou escaliers"
        XCTAssertEqual(resolve([easy, stairs], [a], choices: choices).bySession["st"]?.activity.id, "a1")
        XCTAssertEqual(HealthLinking.replaceables(for: a, sessions: [easy, stairs], isDone: { _ in false }).map(\.id),
                       ["st", "s1"], "au choix : les escaliers de la semaine, ou la séance du jour")
        // Trop courts : la séance reste à faire le jour prévu.
        a.durationSec = 10 * 60
        XCTAssertEqual(HealthLinking.replaceable(for: a, sessions: [easy, stairs], isDone: { _ in false })?.id, "s1")
        a.durationSec = 60 * 60
        // Autre semaine, ou autre sport : jamais.
        stairs.date = "2030-03-12"
        XCTAssertNil(resolve([easy, stairs], [a], choices: choices).bySession["st"])
        stairs.date = "2030-03-07"
        a.kind = "running"
        XCTAssertEqual(HealthLinking.replaceable(for: a, sessions: [easy, stairs], isDone: { _ in false })?.id, "s1")
    }

    /// Corrigée en marche par erreur : l'activité reste visible, on peut revenir en arrière.
    func testShortActivityCorrectedToWalkStaysVisible() {
        var choices = ActivityChoices()
        choices.kinds["w"] = "walking"
        XCTAssertEqual(resolve([], [activity("w", "2030-03-04", "walking", minutes: 20)], choices: choices).extras.count, 1)
    }

    /// Fichier d'une version d'avant : lu sans perte.
    func testOldChoicesFileIsRead() throws {
        let json = #"{"mainFor":{"a":"s"},"detached":[],"efforts":{"a":6}}"#
        let c = try JSONDecoder().decode(ActivityChoices.self, from: Data(json.utf8))
        XCTAssertEqual(c.efforts["a"], 6)
        XCTAssertTrue(c.kinds.isEmpty && c.converted.isEmpty)
    }

    /// Une balade ne compte pas ; longue et avec du dénivelé, c'est une randonnée.
    func testOnlyHillyLongWalkIsAHike() {
        XCTAssertEqual(ActivityCatalog.key(for: .walking, minutes: 90, ascentM: 400), "hiking")
        XCTAssertEqual(ActivityCatalog.key(for: .walking, minutes: 90, ascentM: 120), "walking")
        XCTAssertEqual(ActivityCatalog.key(for: .walking, minutes: 40, ascentM: 400), "walking")
        XCTAssertEqual(ActivityCatalog.key(for: .walking, minutes: 90, ascentM: nil), "walking")
        XCTAssertFalse(LoadPlanner.countsForLoad(activity("w", "2030-03-04", "walking", minutes: 90)))
    }

    /// Escaliers sans ressenti : durs à partir de 20 min, dans la charge comme pour le risque.
    func testStairsAreHardFromTwentyMinutes() {
        let long = activity("a", "2030-03-04", "stairClimbing", minutes: 40)
        let short = activity("b", "2030-03-04", "stairClimbing", minutes: 10)
        XCTAssertEqual(ReplacementPlanner.intensity(of: long, effort: nil), .hard)
        XCTAssertEqual(ReplacementPlanner.intensity(of: short, effort: nil), .moderate)
        XCTAssertEqual(ReplacementPlanner.intensity(of: long, effort: 4), .easy, "le ressenti passe avant")
        XCTAssertTrue(InjuryRisk.item(activity: long, session: nil, rpe: nil, zoneTime: nil).hard)
        XCTAssertFalse(InjuryRisk.item(activity: short, session: nil, rpe: nil, zoneTime: nil).hard)
    }

    // MARK: Règle 4 (#236) : une séance principale se retire à tout moment

    func testRemovingOneOfTwoMainsKeepsTheSessionDone() {
        var choices = ActivityChoices()
        choices.mainFor["a1"] = "s1"
        choices.mainFor["a2"] = "s1"
        let s = session("s1", "2030-03-04", .run)
        let list = [activity("a1", "2030-03-04", "squash", minutes: 30), activity("a2", "2030-03-04", "boxing", minutes: 60)]
        choices.mainFor["a2"] = nil
        choices.detached.insert("a2")
        let links = resolve([s], list, choices: choices)
        XCTAssertEqual(links.bySession["s1"]?.activity.id, "a1", "l'autre séance principale reste")
        XCTAssertEqual(links.extras.map(\.id), ["a2"])
        choices.mainFor["a1"] = nil
        choices.detached.insert("a1")
        XCTAssertNil(resolve([s], list, choices: choices).bySession["s1"], "plus aucune : la séance redevient à faire")
    }

    func testRemovingALaunchedRunMakesTheSessionToDoAgain() {
        var choices = ActivityChoices()
        choices.recordLaunch("s1", at: at("2030-03-04", hour: 12))
        choices.detached.insert("a1")
        let links = resolve([session("s1", "2030-03-04", .run)],
                            [activity("a1", "2030-03-04", "running", minutes: 6)], choices: choices)
        XCTAssertNil(links.bySession["s1"])
        XCTAssertEqual(links.extras.map(\.id), ["a1"], "redevient une activité en plus")
    }

    // MARK: Migration (#236)

    func testOldChoicesAreMigrated() throws {
        let old = try Coding.decoder.decode(ActivityChoices.self, from: Data(#"{"mainFor":{},"detached":["d1"]}"#.utf8))
        let sessions = [session("s1", "2030-03-04", .run), session("s2", "2030-03-05", .strength),
                        session("s3", "2030-03-06", .run)]
        let list = [activity("a1", "2030-03-04", "running", minutes: 40),   // reliée d'office avant
                    activity("a2", "2030-03-05", "boxing", minutes: 40),    // autre sport : resté en plus
                    activity("d1", "2030-03-06", "running", minutes: 40)]   // « Ce n'était pas cette séance »
        let migrated = HealthLinking.migrated(old, sessions: sessions, activities: list, doneByLog: [],
                                              ownBundlePrefix: nil, calendar: cal)
        XCTAssertEqual(migrated.keptAuto, ["a1": "s1"])
        let links = resolve(sessions, list, choices: migrated)
        XCTAssertEqual(links.bySession["s1"]?.activity.id, "a1", "une séance faite ne disparaît pas")
        XCTAssertEqual(links.bySession["s1"]?.kind, .auto)
        XCTAssertEqual(Set(links.extras.map(\.id)), ["a2", "d1"])
        // Retirable ensuite comme les autres.
        var removed = migrated
        removed.keptAuto["a1"] = nil
        removed.detached.insert("a1")
        XCTAssertNil(resolve(sessions, list, choices: removed).bySession["s1"])
    }

    /// Ancien doublon d'une séance faite dans Coach : il reste compté avec elle, pas en plus.
    func testMigrationKeepsOldDuplicatesWithTheirSession() {
        let old = ActivityChoices()
        let sessions = [session("s1", "2030-03-04", .run)]
        let list = [activity("a1", "2030-03-04", "running", minutes: 40)]
        let migrated = HealthLinking.migrated(old, sessions: sessions, activities: list, doneByLog: ["s1"],
                                              ownBundlePrefix: nil, calendar: cal)
        let links = resolve(sessions, list, doneByLog: ["s1"], choices: migrated)
        XCTAssertEqual(links.absorbedBySession["s1"]?.id, "a1")
        XCTAssertTrue(links.extras.isEmpty)
    }

    func testShortWalkHiddenFromHome() {
        let links = resolve([], [activity("w1", "2030-03-04", "walking", minutes: 20),
                                 activity("w2", "2030-03-04", "walking", minutes: 45)])
        XCTAssertEqual(links.extras.map(\.id), ["w2"])
    }

    func testReplaceableIsSameDayNotDone() {
        let sessions = [session("s1", "2030-03-04", .run), session("s2", "2030-03-05", .run)]
        let squash = activity("a1", "2030-03-04", "squash", minutes: 55)
        XCTAssertEqual(HealthLinking.replaceable(for: squash, sessions: sessions, isDone: { _ in false }, calendar: cal)?.id, "s1")
        // Déjà faite : toujours proposée, pour une deuxième séance principale (#236).
        XCTAssertEqual(HealthLinking.replaceable(for: squash, sessions: sessions, isDone: { $0 == "s1" }, calendar: cal)?.id,
                       "s1")
    }

    func testUnknownSportUsesGenericIcon() {
        XCTAssertEqual(ActivityCatalog.entry("curling").symbol, ActivityCatalog.genericSymbol)
        XCTAssertEqual(ActivityCatalog.entry("squash").symbol, "figure.squash")
    }

    func testPace() {
        var run = activity("r1", "2030-03-04", "running", minutes: 30)
        run.distanceKm = 5
        XCTAssertEqual(run.pace, "6:00", "arrondi : jamais « 5:60 »")
        run.durationSec = 1799.8
        XCTAssertEqual(run.pace, "6:00")
        run.distanceKm = 0.1
        XCTAssertNil(run.pace, "distance trop courte")
        var bike = activity("b1", "2030-03-04", "cycling", minutes: 30)
        bike.distanceKm = 12
        XCTAssertNil(bike.pace, "allure seulement pour la course")
    }

    func testEffortNearestLevel() {
        XCTAssertEqual(EffortPicker.nearest(7), 6)
        XCTAssertEqual(EffortPicker.nearest(9), 8)
        XCTAssertEqual(EffortPicker.nearest(1), 2)
    }
}
