// CoachChatTests.swift — la conversation avec le coach (#233) : une règle = un test. Données fictives, lundi 4 mars 2030.

import XCTest
@testable import Coach

final class CoachChatTests: XCTestCase {
    private func at(_ day: Int, hour: Int = 9) -> Date {
        Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: day, hour: hour))!
    }

    private func key(_ day: Int) -> String { String(format: "2030-03-%02d", day) }

    private func run(_ id: String, _ day: Int, minutes: Double = 45) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .run, title: "Footing",
                       run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [
                           RunStep(purpose: "work", goal: StepGoal(type: "time", value: minutes, unit: "min"),
                                   alert: StepAlert(type: "hrZone", zone: 2))])]))
    }

    private func strength(_ id: String, _ day: Int) -> PlannedSession {
        PlannedSession(id: id, date: key(day), type: .strength, title: "Renfo",
                       strength: StrengthWorkout(exercises: [Exercise(name: "Pompes", sets: 4, reps: 10)]))
    }

    private func chat(_ sessions: [PlannedSession], locked: Set<String> = [], days: Set<Int> = [],
                      warning: @escaping (ChatAction) -> String? = { _ in nil }) -> CoachChat {
        CoachChat(sessions: sessions, trainingDays: days, now: at(4), isLocked: locked.contains, warning: warning)
    }

    private func labels(_ turn: ChatTurn) -> [String] { turn.replies.map(\.label) }

    func testStartOffersTheTopics() {
        XCTAssertEqual(labels(chat([run("a", 5)]).turn(.start)),
                       ["Changer une séance", "Je ne suis pas dispo", "Autre sport", "Où j'en suis ?"])
        XCTAssertEqual(labels(chat([]).turn(.start)), ["Où j'en suis ?"], "rien à changer sans séance à venir")
    }

    func testPicksUpcomingSessionsInOrder() {
        let c = chat([run("c", 12), run("a", 5), run("fait", 4), run("hier", 3), run("loin", 25)], locked: ["fait"])
        XCTAssertEqual(labels(c.turn(.pickSession)), ["Demain : Footing", "Mardi 12 : Footing"])
        XCTAssertEqual(c.turn(.pickSession).replies.first?.effect, .step(.session("a")))
    }

    func testSessionQuestions() {
        let c = chat([run("a", 9)])
        let turn = c.turn(.session("a"))
        XCTAssertEqual(turn.text, "Samedi, Footing. On change quoi ?")
        XCTAssertEqual(labels(turn), ["La durée", "Le sport", "Le jour", "Pas dispo ce jour-là"])
    }

    func testDurationSkipsTheCurrentOne() {
        let c = chat([run("a", 5, minutes: 45)])
        XCTAssertEqual(labels(c.turn(.duration("a"))), ["15 min", "30 min", "1 h"])
        XCTAssertEqual(c.turn(.duration("a")).replies[1].effect, .action(.duration("a", minutes: 30)))
        var chosen = run("a", 5, minutes: 45)
        chosen.targetMinutes = 30
        XCTAssertEqual(labels(chat([chosen]).turn(.duration("a"))), ["15 min", "45 min", "1 h"])
    }

    func testSportSkipsThePlannedOne() {
        XCTAssertEqual(labels(chat([strength("a", 5)]).turn(.sport("a"))), ["Course", "Martial cross", "Escaliers"])
        XCTAssertEqual(labels(chat([run("a", 5)]).turn(.sport("a"))), ["Renfo", "Martial cross", "Escaliers"])
    }

    func testDayOffersFreeDaysAndTrainingDaysFirst() {
        // Lundi 4 et mercredi 6 pris ; sept réponses au plus, jours d'entraînement (mardi, jeudi) toujours dedans.
        let c = chat([run("a", 4), run("b", 6)], days: [2, 4])
        let dates = c.turn(.day("a")).replies.compactMap { reply -> String? in
            if case .action(.move(_, let date)) = reply.effect { return date }
            return nil
        }
        XCTAssertEqual(dates.count, CoachChat.maxReplies)
        XCTAssertFalse(dates.contains(key(4)) || dates.contains(key(6)))
        XCTAssertTrue(Set([key(5), key(7), key(12), key(14)]).isSubset(of: dates))
        XCTAssertEqual(dates, dates.sorted())
    }

    func testNoFreeDay() {
        let full = (4...17).map { run("s\($0)", $0) }
        let c = chat(full)
        XCTAssertFalse(labels(c.turn(.session("s4"))).contains("Le jour"))
        XCTAssertEqual(c.turn(.day("s4")).text, "Aucun jour libre dans les deux semaines à venir.")
    }

    func testUnavailableAndOtherSport() {
        let c = chat([run("a", 5), strength("b", 5), run("c", 7)])
        XCTAssertEqual(c.turn(.unavailable).replies, [
            ChatReply(label: "Demain", effect: .action(.dayOff(DayOff(date: key(5), reason: .unavailable)))),
            ChatReply(label: "Jeudi", effect: .action(.dayOff(DayOff(date: key(7), reason: .unavailable))))
        ], "un jour une seule fois, même avec deux séances")
        XCTAssertEqual(c.turn(.otherSport).replies.last?.effect, .step(.sportEffort(key(7))))
        XCTAssertEqual(c.turn(.sportEffort(key(7))).replies.map(\.effect), [
            .action(.dayOff(DayOff(date: key(7), reason: .easySport))), .action(.dayOff(DayOff(date: key(7), reason: .hardSport)))
        ])
    }

    // Un changement signalé est annoncé, puis confirmé ; « Non » ne change rien.
    func testWarningAsksFirst() {
        let c = chat([run("a", 5)]) { action in
            if case .activity(_, .stairs) = action { return "Genou : je te déconseille les escaliers. Quand même ?" }
            return nil
        }
        let replies = c.turn(.sport("a")).replies
        XCTAssertEqual(replies.first { $0.label == "Renfo" }?.effect, .action(.activity("a", .strength)))
        let stairs = ChatAction.activity("a", .stairs)
        XCTAssertEqual(replies.first { $0.label == "Escaliers" }?.effect, .step(.confirm(stairs)))
        let confirm = c.turn(.confirm(stairs))
        XCTAssertEqual(confirm.text, "Genou : je te déconseille les escaliers. Quand même ?")
        XCTAssertEqual(confirm.replies.map(\.effect), [.action(stairs), .step(.start)])
    }

    // Séance faite, lancée ou disparue pendant la conversation : rien ne change.
    func testLockedSessionIsRefused() {
        let c = chat([run("a", 5), run("b", 7)], locked: ["a"])
        for step in [ChatStep.session("a"), .duration("a"), .sport("a"), .day("a"), .session("inconnue"),
                     .confirm(.duration("a", minutes: 30))] {
            XCTAssertEqual(c.turn(step).text, "Je ne peux plus changer cette séance.")
        }
        XCTAssertFalse(c.isPossible(.move("a", to: key(6))))
        XCTAssertFalse(c.isPossible(.move("b", to: key(5))), "jour déjà pris")
        XCTAssertFalse(c.isPossible(.move("b", to: key(3))), "jour passé")
        XCTAssertFalse(c.isPossible(.dayOff(DayOff(date: key(3), reason: .unavailable))))
        XCTAssertTrue(c.isPossible(.move("b", to: key(6))))
    }

    func testDoneSentences() {
        let c = chat([run("a", 5)])
        XCTAssertEqual(c.done(.duration("a", minutes: 60)), "C'est fait : 1 h.")
        XCTAssertEqual(c.done(.move("a", to: key(9))), "C'est fait : samedi.")
        XCTAssertEqual(c.done(.dayOff(DayOff(date: key(9), reason: .unavailable))), "Samedi libéré.")
    }

    // MARK: Le fil

    func testSameEventIsPostedOnce() {
        var t = ChatThread()
        XCTAssertTrue(t.post("Comment ça s'est passé ?", event: "effort-a", at: at(4)))
        XCTAssertFalse(t.post("Alors, cette séance ?", event: "effort-a", at: at(5)))
        XCTAssertEqual(t.messages.count, 1)
    }

    // La pastille compte les messages venus du coach, pas ses réponses à ce qu'on vient de toucher.
    func testUnreadCountsOnlyNewCoachMessages() {
        var t = ChatThread()
        t.post("Comment ça s'est passé ?", event: "effort-a", at: at(4))
        XCTAssertEqual(t.unread, 1)
        t.markRead(at: at(4, hour: 10))
        XCTAssertEqual(t.unread, 0)
        t.exchange("Samedi", answer: "Samedi libéré.", at: at(4, hour: 11))
        XCTAssertEqual(t.unread, 0)
        t.post("Semaine tenue.", event: "semaine-9", at: at(5))
        XCTAssertEqual(t.unread, 1)
        t.markRead(at: at(4))
        XCTAssertEqual(t.unread, 1, "la lecture ne revient pas en arrière")
    }

    func testThreadIsTrimmedAndKeepsEvents() throws {
        var t = ChatThread()
        t.post("Premier", event: "premier", at: at(4))
        for i in 0..<ChatThread.keptMessages { t.exchange("r\(i)", answer: "a\(i)", at: at(5)) }
        XCTAssertEqual(t.messages.count, ChatThread.keptMessages)
        XCTAssertFalse(t.post("Premier", event: "premier", at: at(6)), "événement connu même si son message est effacé")
        XCTAssertEqual(try JSONDecoder().decode(ChatThread.self, from: JSONEncoder().encode(t)), t)
    }
}
