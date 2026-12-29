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
                      freed: Set<String> = []) -> CoachChat {
        CoachChat(sessions: sessions, trainingDays: days, freedDays: freed, now: at(4), isLocked: locked.contains)
    }

    private func resolve(_ c: CoachChat, _ effect: ChatReply.Effect, shownAt: Date? = nil,
                         _ preview: ChatPreview?) -> CoachChat.Resolution {
        c.resolve(effect, shownAt: shownAt ?? at(4), preview: { _ in preview })
    }

    private func labels(_ turn: ChatTurn) -> [String] { turn.replies.map(\.label) }

    func testStartOffersTheTopics() {
        XCTAssertEqual(labels(chat([run("a", 5)]).turn(.start)),
                       ["Je veux bouger", "Changer une séance", "Je ne suis pas dispo", "Autre sport", "Où j'en suis ?"])
        XCTAssertEqual(labels(chat([]).turn(.start)), ["Je veux bouger", "Autre sport", "Où j'en suis ?"], "rien à changer sans séance à venir")
    }

    /// « Je veux bouger » : le sport, la durée, la séance proposée, puis l'ajout ; jamais de page à part.
    func testExtraSessionIsBuiltInTheConversation() throws {
        var c = chat([run("a", 6)])
        XCTAssertEqual(labels(c.turn(.start)).first, "Je veux bouger")
        c.generator = { SessionGenerator(sessions: c.sessions) }
        XCTAssertEqual(labels(c.turn(.extra("2030-03-04"))), ["Course", "Escaliers", "Renfo", "Martial cross"])
        let asked = ExtraRequest(date: "2030-03-04", choice: .run)
        XCTAssertEqual(labels(c.turn(.extraLength(asked))), ["Choisis pour moi", "30 min", "45 min"])
        let turn = c.turn(.extraProposal(asked))
        XCTAssertEqual(turn.replies.last?.label, "Non merci")
        guard case .action(.add(let session))? = turn.replies.first?.effect else { return XCTFail("la séance dite est celle qu'on ajoute") }
        XCTAssertEqual(session.date, "2030-03-04")
        XCTAssertTrue(turn.text.contains(session.title))
        XCTAssertTrue(c.isPossible(.add(session)))
        c.sessions.append(session)
        XCTAssertFalse(c.isPossible(.add(session)), "jamais deux fois")
    }

    /// La séance ajoutée reste à toucher sous la phrase du coach, même une fois l'app fermée ; un ancien fil se relit.
    func testAddedSessionStaysInTheThread() throws {
        var thread = ChatThread()
        thread.say("Bonjour.", at: at(4))
        thread.say("C'est ajouté demain.", sessionId: "a", at: at(4))
        let data = try JSONEncoder().encode(thread)
        let read = try JSONDecoder().decode(ChatThread.self, from: data)
        XCTAssertEqual(read.messages.map(\.sessionId), [nil, "a"])
    }

    /// Une séance passée garde sa date : « lun. » seul se lirait comme lundi prochain.
    func testPastSessionShowsItsDate() {
        let now = at(28)
        XCTAssertTrue(run("a", 4).upcomingLabel(now: now).contains("4"))
        XCTAssertFalse(run("b", 31).upcomingLabel(now: now).contains("31"), "dans la semaine : le jour suffit")
    }

    func testExtraSessionIsNotOfferedOnATrainingOrFreedDay() {
        XCTAssertFalse(labels(chat([run("a", 4)]).turn(.start)).contains("Je veux bouger"))
        XCTAssertFalse(labels(chat([], freed: ["2030-03-04"]).turn(.start)).contains("Je veux bouger"))
        XCTAssertEqual(chat([]).turn(.extra("2030-03-03")).text, "Je ne peux rien ajouter ce jour-là.", "jour passé")
    }

    func testPicksUpcomingSessionsInOrder() {
        let c = chat([run("c", 12), run("a", 5), run("fait", 4), run("hier", 3), run("loin", 25)], locked: ["fait"])
        XCTAssertEqual(labels(c.turn(.pickSession)), ["Demain : Footing", "Mardi 12 : Footing"])
        XCTAssertEqual(c.turn(.pickSession).replies.first?.effect, .step(.session("a")))
    }

    func testLongListContinues() {
        let c = chat((4...13).map { run("s\($0)", $0) })
        let first = c.turn(.pickSession)
        XCTAssertEqual(first.replies.count, CoachChat.maxReplies + 1)
        XCTAssertEqual(first.replies.last, ChatReply(label: "Plus tard…", effect: .step(.later(7))))
        XCTAssertEqual(c.turn(.later(7)).replies.map(\.effect), [.step(.session("s11")), .step(.session("s12")), .step(.session("s13"))])
        XCTAssertEqual(chat([run("a", 5)]).turn(.later(7)).replies.count, 1, "liste raccourcie entre-temps")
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
        var hills = run("a", 5)
        hills.title = "Côtes 8 × 1 min"
        XCTAssertTrue(labels(chat([hills]).turn(.sport("a"))).contains("Course"), "des côtes peuvent devenir une course classique")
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

    // Un jour déclaré « pas dispo » n'est jamais proposé pour y mettre une séance.
    func testFreedDayIsNotOffered() {
        let c = chat([run("a", 4)], freed: [key(7)])
        XCTAssertFalse(c.turn(.day("a")).replies.contains { $0.effect == .action(.move("a", to: key(7))) })
        XCTAssertFalse(c.isPossible(.move("a", to: key(7))))
    }

    func testNoFreeDay() {
        let full = (4...18).map { run("s\($0)", $0) }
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
        XCTAssertEqual(c.turn(.otherSport).replies.map(\.effect), (4...10).map { .step(.sportEffort(key($0))) },
                       "même un jour sans séance")
        XCTAssertEqual(c.turn(.sportEffort(key(7))).replies.map(\.effect), [
            .action(.dayOff(DayOff(date: key(7), reason: .easySport))), .action(.dayOff(DayOff(date: key(7), reason: .hardSport)))
        ])
    }

    /// Une séance générée à la demande ou en cours reste : le jour n'est pas proposé, ni annoncé libéré.
    func testDayWithNothingToFree() {
        let mine = run(SessionGenerator.idPrefix + "1", 5)
        XCTAssertTrue(mine.isGenerated)
        let c = chat([mine, run("b", 6), run("c", 7)], locked: ["b"])
        XCTAssertEqual(labels(c.turn(.unavailable)), ["Jeudi"])
        XCTAssertFalse(c.isPossible(.dayOff(DayOff(date: key(5), reason: .unavailable))))
        XCTAssertFalse(c.isPossible(.dayOff(DayOff(date: key(6), reason: .unavailable))))
        XCTAssertTrue(c.isPossible(.dayOff(DayOff(date: key(6), reason: .hardSport))))
        XCTAssertFalse(labels(c.turn(.session(mine.id))).contains("Pas dispo ce jour-là"))
    }

    // MARK: Échanger deux jours

    /// Un jour déjà pris ne se propose pas comme jour libre : il s'échange, à 7 jours près, jamais dans le passé.
    func testSwapOffersOnlyDaysWithASessionToDo() {
        let c = chat([run("a", 4), strength("b", 5), run("fait", 6), run("c", 11), run("loin", 12), run("hier", 3), run("libéré", 8)],
                     locked: ["fait"], freed: [key(8)])
        XCTAssertTrue(labels(c.turn(.session("a"))).contains("Échanger avec un autre jour"))
        XCTAssertEqual(c.turn(.day("a")).replies.last?.effect, .step(.swapDay("a")), "aussi derrière « Le jour »")
        XCTAssertEqual(c.turn(.swapDay("a")).replies, [
            ChatReply(label: "Demain : Renfo", effect: .action(.swapDays("a", with: key(5)))),
            ChatReply(label: "Lundi 11 : Footing", effect: .action(.swapDays("a", with: key(11))))
        ])
        XCTAssertFalse(labels(c.turn(.session("hier"))).contains("Échanger avec un autre jour"), "rien ne part dans le passé")
        XCTAssertFalse(labels(chat([run("a", 4)]).turn(.session("a"))).contains("Échanger avec un autre jour"), "personne avec qui échanger")
        XCTAssertEqual(CoachChat.parent(of: .swapDay("a")), .session("a"))
    }

    /// Trop de jours : les plus proches, dans l'ordre du calendrier.
    func testSwapKeepsTheNearestDays() {
        let c = chat((4...18).map { run("s\($0)", $0) })
        XCTAssertEqual(c.turn(.swapDay("s11")).replies.map(\.effect),
                       [8, 9, 10, 12, 13, 14, 15].map { .action(.swapDays("s11", with: key($0))) })
    }

    func testSwapIsCheckedWhenTouched() {
        let action = ChatAction.swapDays("a", with: key(5))
        XCTAssertTrue(chat([run("a", 4), strength("b", 5)]).isPossible(action))
        XCTAssertFalse(chat([run("a", 4)]).isPossible(action), "le jour s'est vidé")
        let started = chat([run("a", 4), strength("b", 5)], locked: ["a"])
        XCTAssertFalse(started.isPossible(action), "séance lancée")
        XCTAssertFalse(chat([run("a", 4), run("c", 4), strength("b", 5)], locked: ["a"]).isPossible(action),
                       "faite entre-temps : l'autre séance du jour ne part pas à sa place")
        guard case .say(let late) = resolve(chat([run("a", 4), strength("b", 5)]), .action(action), shownAt: at(3), nil) else {
            return XCTFail("question d'hier")
        }
        XCTAssertEqual(late.text, "On a changé de jour, je repose la question.")
        guard case .say(let turn) = resolve(started, .action(action), nil) else { return XCTFail("rien à échanger") }
        XCTAssertEqual(turn.text, "Je ne peux plus échanger ces deux jours.")
    }

    /// Ce qui bouge est dit ; un jour à deux séances ou un conseil se confirme avant.
    func testSwapSaysWhatMoves() {
        let simple = chat([run("a", 4), strength("b", 5)])
        XCTAssertEqual(simple.previewSwap(key(4), key(5)),
                       ChatPreview(announce: nil, done: "C'est fait : « Footing » passe demain, « Renfo » passe aujourd'hui."))
        XCTAssertEqual(simple.previewSwap(key(4), key(5), advice: "La veille est déjà dure.").announce,
                       "La veille est déjà dure. « Footing » passe demain, « Renfo » passe aujourd'hui.")
        let double = chat([run("a", 4), strength("c", 4), strength("b", 5)])
        XCTAssertEqual(double.previewSwap(key(4), key(5)).announce,
                       "« Footing » et « Renfo » passent demain, « Renfo » passe aujourd'hui.")
    }

    // MARK: Au moment de toucher

    func testActionGoesWithItsRealResult() {
        let action = ChatAction.duration("a", minutes: 30)
        XCTAssertEqual(resolve(chat([run("a", 5)]), .action(action), ChatPreview(announce: nil, done: "C'est fait.")),
                       .go(action, done: "C'est fait."))
        guard case .say(let turn) = resolve(chat([run("a", 5)]), .action(action), nil) else { return XCTFail("rien à faire") }
        XCTAssertEqual(turn.text, "Rien à changer.")
    }

    // Annoncé, puis confirmé ; si l'annonce a changé entre-temps, il redemande. « Non » ne change rien.
    func testAnnouncedChangeAsksFirst() {
        let c = chat([run("a", 5)]), action = ChatAction.activity("a", .stairs)
        let first = ChatPreview(announce: "Genou : je te déconseille les escaliers.", done: "C'est fait.")
        guard case .say(let turn) = resolve(c, .action(action), first) else { return XCTFail("question attendue") }
        XCTAssertEqual(turn.text, "Genou : je te déconseille les escaliers. On y va ?")
        XCTAssertEqual(turn.replies.last?.effect, .step(.start))
        let yes = turn.replies[0].effect
        XCTAssertEqual(resolve(c, yes, first), .go(action, done: "C'est fait."))
        guard case .say(let again) = resolve(c, yes, ChatPreview(announce: "« Renfo » saute.", done: "C'est fait.")) else {
            return XCTFail("l'annonce a changé")
        }
        XCTAssertEqual(again.text, "« Renfo » saute. On y va ?")
    }

    // « Demain » touché après minuit : aucun changement.
    func testMidnightAsksAgain() {
        let effect = ChatReply.Effect.action(.dayOff(DayOff(date: key(5), reason: .unavailable)))
        guard case .say(let turn) = resolve(chat([run("a", 5)]), effect, shownAt: at(3, hour: 23), ChatPreview(done: "Fait.")) else {
            return XCTFail("rien ne doit changer")
        }
        XCTAssertEqual(turn.text, "On a changé de jour, je repose la question.")
    }

    // Séance faite, lancée ou disparue pendant la conversation : rien ne change.
    func testLockedSessionIsRefused() {
        let c = chat([run("a", 5), run("b", 7)], locked: ["a"])
        for step in [ChatStep.session("a"), .duration("a"), .sport("a"), .day("a"), .session("inconnue")] {
            XCTAssertEqual(c.turn(step).text, "Je ne peux plus changer cette séance.")
        }
        guard case .say = resolve(c, .action(.duration("a", minutes: 30)), ChatPreview(done: "Fait.")) else { return XCTFail("séance en cours") }
        XCTAssertFalse(c.isPossible(.move("a", to: key(6))))
        XCTAssertFalse(c.isPossible(.move("b", to: key(5))), "jour déjà pris")
        XCTAssertFalse(c.isPossible(.move("b", to: key(3))), "jour passé")
        XCTAssertFalse(c.isPossible(.dayOff(DayOff(date: key(3), reason: .easySport))))
        XCTAssertTrue(c.isPossible(.move("b", to: key(6))))
    }

    // Une séance manquée, ou dans plus de deux semaines, se change comme dans « Adapter ».
    func testMissedOrFarSessionCanChange() {
        let c = chat([run("hier", 3), run("loin", 28)])
        XCTAssertTrue(labels(c.turn(.session("hier"))).contains("Le jour"))
        XCTAssertFalse(labels(c.turn(.session("hier"))).contains("Pas dispo ce jour-là"))
        XCTAssertTrue(c.isPossible(.activity("loin", .strength)))
    }

    func testClassAndEmptySessionHaveNoDuration() {
        let empty = PlannedSession(id: "a", date: key(5), type: .strength, title: "Renfo")
        XCTAssertFalse(labels(chat([empty]).turn(.session("a"))).contains("La durée"))
        XCTAssertFalse(chat([empty]).isPossible(.duration("a", minutes: 30)))
    }

    // MARK: Ce que le coach dit : le résultat réel

    // Une heure demandée pendant une période calme : la séance s'arrête à 45 min, et le coach le dit avant et après.
    func testCappedDurationIsAnnounced() throws {
        let c = chat([run("a", 5, minutes: 45)])
        let calm = DurationContext(calmReason: "Douleur récente : la séance reste calme.")
        let capped = try XCTUnwrap(SessionDuration.adapt(c.sessions[0], to: 60, context: calm))
        XCTAssertLessThan(capped.estimatedMinutes, 60)
        let said = c.preview(capped, asked: 60)
        XCTAssertTrue(try XCTUnwrap(said.announce).contains("\(capped.estimatedMinutes) min"))
        XCTAssertTrue(said.done.contains("\(capped.estimatedMinutes) min"))
    }

    func testSwapIsAnnounced() {
        let slot = run("a", 5), source = strength("b", 7), c = chat([slot, source])
        XCTAssertEqual(c.preview(.strength, for: slot, source: source, swap: true).announce,
                       "Je mets « Renfo » demain, et « Footing » passe jeudi.")
        XCTAssertEqual(c.preview(.strength, for: slot, source: source, swap: false).announce,
                       "Je reprends « Renfo » demain, à la place de « Footing ».", "une reprise se dit aussi")
        XCTAssertEqual(c.preview(.stairs, for: slot, source: nil, swap: false, made: "Escaliers", equipment: "Il faut un escalier.").announce,
                       "Ton plan n'en a pas : je te propose une séance type, « Escaliers ». Il faut un escalier.")
    }

    // Raccourcir rend la séance plus dure : c'est dit avant (relecture de #233).
    func testHarderLevelIsAnnounced() throws {
        let intervals = PlannedSession(id: "a", date: key(5), type: .run, title: "Fractionné", run: RunWorkout(
            warmup: RunStep(purpose: "work", goal: StepGoal(type: "time", value: 15, unit: "min"), alert: nil),
            blocks: [RunBlock(iterations: 8, steps: [
                RunStep(purpose: "work", goal: StepGoal(type: "time", value: 3, unit: "min"), alert: StepAlert(type: "hrZone", zone: 4)),
                RunStep(purpose: "recovery", goal: StepGoal(type: "time", value: 2, unit: "min"), alert: nil)])]))
        let short = try XCTUnwrap(SessionDuration.adapt(intervals, to: 15, context: DurationContext()))
        let said = chat([intervals]).preview(short, asked: 15).announce
        if [.explosive, .intense, .tonic].contains(short.level) {
            XCTAssertTrue(try XCTUnwrap(said).hasPrefix("Plus court"))
        }
    }

    func testSportAlreadyThatDayIsRefused() {
        let c = chat([run("a", 5), strength("b", 5)])
        XCTAssertFalse(labels(c.turn(.sport("a"))).contains("Renfo"))
        guard case .say(let turn) = resolve(c, .action(.activity("a", .strength)), ChatPreview(done: "x")) else { return XCTFail() }
        XCTAssertEqual(turn.text, "Ce sport est déjà prévu ce jour-là.")
    }

    func testCoachQuestions() {
        let c = chat([run("hier", 3), run("a", 6)])
        XCTAssertEqual(labels(c.turn(.howWasIt("hier"))), ["Facile", "Costaud", "Rincé"])
        XCTAssertEqual(c.turn(.missed("hier")).replies.last?.label, "On la saute")
        XCTAssertEqual(resolve(c, .action(.skip("hier")), shownAt: at(3), ChatPreview(done: "Ok.")), .go(.skip("hier"), done: "Ok."),
                       "répondre le lendemain reste possible")
        XCTAssertFalse(labels(c.turn(.postpone("a"))).isEmpty)
    }

    // La question reste ouverte tant qu'on n'a pas répondu.
    func testPendingQuestion() {
        var t = ChatThread()
        t.post("C'était comment ?", event: "e", step: .howWasIt("a"), at: at(4))
        XCTAssertEqual(t.pending, .howWasIt("a"))
        XCTAssertEqual(t.unreadNews.map(\.text), ["C'était comment ?"])
        t.answer("Facile", at: at(4, hour: 10))
        XCTAssertNil(t.pending)
    }

    func testDayOffSaysWhatMoves() {
        let a = run("a", 5), b = strength("b", 5), c = chat([a, b])
        var moved = a
        moved.date = key(6)
        let off = DayOff(date: key(5), reason: .unavailable)
        XCTAssertEqual(c.preview(DayOffChange(dayOff: off, before: [a, b], after: [moved]), rearrangesOthers: false),
                       ChatPreview(announce: "« Footing » passe mercredi. « Renfo » saute.", done: "Demain libéré."))
        XCTAssertNil(c.preview(DayOffChange(dayOff: off), rearrangesOthers: false), "rien à libérer")
        XCTAssertEqual(c.preview(DayOffChange(dayOff: DayOff(date: key(9), reason: .hardSport)), rearrangesOthers: false),
                       ChatPreview(announce: nil, done: "Noté : autre sport samedi."))
        XCTAssertEqual(c.preview(DayOffChange(dayOff: off), rearrangesOthers: true)?.announce,
                       "Tes autres jours libérés sont arrangés autrement.")
    }

    // Une séance ajoutée soi-même reste : le jour n'est pas annoncé libéré.
    func testMixedDayIsNotSaidFree() {
        let a = run("a", 5), mine = run(SessionGenerator.idPrefix + "1", 5), c = chat([a, mine])
        let off = DayOff(date: key(5), reason: .unavailable)
        XCTAssertTrue(c.isPossible(.dayOff(off)))
        XCTAssertEqual(c.preview(DayOffChange(dayOff: off, before: [a], after: []), rearrangesOthers: false),
                       ChatPreview(announce: "« Footing » saute.", done: "C'est fait. « Footing » reste, c'est toi qui l'as ajoutée."))
    }

    func testPastDaysAreNotAmbiguous() {
        let c = chat([])
        XCTAssertEqual(c.dayName(key(3)), "Hier")
        XCTAssertEqual(c.dayName("2030-02-25"), "Lundi 25")
        XCTAssertEqual(c.dayName(key(11)), "Lundi 11")
    }

    func testProgressAlwaysOpens() {
        XCTAssertEqual(resolve(chat([]), .action(.showProgress), shownAt: at(3, hour: 23), nil), .go(.showProgress, done: ""))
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
        XCTAssertEqual(t.unreadNews.count, 1)
        t.markRead(at: at(4, hour: 10))
        XCTAssertEqual(t.unreadNews.count, 0)
        t.answer("Samedi", at: at(4, hour: 11))
        t.say("Samedi libéré.", at: at(4, hour: 11))
        XCTAssertEqual(t.unreadNews.count, 0)
        t.post("Semaine tenue.", event: "semaine-9", at: at(5))
        XCTAssertEqual(t.unreadNews.count, 1)
        t.markRead(at: at(4))
        XCTAssertEqual(t.unreadNews.count, 1, "la lecture ne revient pas en arrière")
    }

    private func word(_ event: String, _ step: ChatStep? = nil) -> CoachNews { CoachNews(event: event, text: event, step: step) }

    // Deux questions en même temps : une seule est posée, l'autre attend la réponse au lieu d'être perdue.
    func testOneQuestionAtATime() {
        var t = ChatThread()
        let news = [word("bravo"), word("ressenti", .howWasIt("a")), word("manquee", .missed("b"))]
        t.deliver(news, at: at(4))
        XCTAssertEqual(t.messages.map(\.text), ["bravo", "ressenti"], "la question en dernier")
        XCTAssertEqual(t.pending, .howWasIt("a"))
        t.deliver(news, at: at(4, hour: 10))
        XCTAssertEqual(t.messages.count, 2, "rien de nouveau")
        t.answer("Facile", at: at(4, hour: 11))
        t.deliver([news[0], news[2]], at: at(4, hour: 11))
        XCTAssertEqual(t.pending, .missed("b"))
    }

    // Un mot arrive après la question : elle repasse en dernier.
    func testAWordNeverBuriesTheQuestion() {
        var t = ChatThread()
        t.deliver([word("ressenti", .howWasIt("a"))], at: at(4))
        t.deliver([word("bravo"), word("ressenti", .howWasIt("a"))], at: at(4, hour: 10))
        XCTAssertEqual(t.messages.map(\.text), ["bravo", "ressenti"])
    }

    // On parle d'autre chose : la question se reposera. « On la saute » : plus jamais.
    func testQuestionSetAsideComesBack() {
        var t = ChatThread()
        t.deliver([word("manquee", .missed("b"))], at: at(4))
        t.setAside()
        t.answer("Modifier le plan", at: at(4))
        t.deliver([word("manquee", .missed("b"))], at: at(4, hour: 10))
        XCTAssertEqual(t.pending, .missed("b"))
        var skipped = ChatThread()
        skipped.settle("manquee")
        skipped.deliver([word("manquee", .missed("b"))], at: at(4))
        XCTAssertTrue(skipped.messages.isEmpty)
    }

    func testWordsAreReadOneByOne() {
        var t = ChatThread()
        t.deliver([word("lundi"), word("ressenti", .howWasIt("a"))], at: at(4))
        t.markRead(t.messages[0])
        XCTAssertEqual(t.unreadNews.map(\.text), ["ressenti"])
        t.markRead(at: at(4))
        XCTAssertTrue(t.unreadNews.isEmpty)
    }

    // Une question inconnue (version plus récente) ne fait pas perdre le fil.
    func testUnknownMessageKeepsTheThread() throws {
        var t = ChatThread()
        t.post("Un", event: "un", step: .missed("a"), at: at(4))
        t.say("Deux", at: at(4))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(t)) as? [String: Any])
        var list = try XCTUnwrap(json["messages"] as? [[String: Any]])
        list[0]["step"] = ["inconnue": ["_0": "a"]]
        list.append(["text": "abîmé"])
        json["messages"] = list
        let read = try JSONDecoder().decode(ChatThread.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(read.messages.map(\.text), ["Un", "Deux"])
        XCTAssertNil(read.messages[0].step)
        XCTAssertTrue(read.knows("un"))
    }

    // Une grosse séance ne se rattrape que dans sa semaine ; un footing, n'importe quel jour libre.
    func testBigMissedSessionStaysInItsWeek() {
        var long = run("long", 3, minutes: 90)
        long.title = "Sortie longue"
        let c = chat([long, run("facile", 2)])
        XCTAssertEqual(labels(c.turn(.missed("long"))), ["Ok"], "manquée le dimanche, on est lundi")
        XCTAssertEqual(labels(c.turn(.missed("facile"))).count, 4)
    }

    // « Pas aujourd'hui » puis « On la saute » : cette séance seulement, sans rien recaser.
    func testPostponeCanSkipOnlyThatSession() {
        XCTAssertEqual(chat([run("a", 4), strength("b", 4)]).turn(.postpone("a")).replies.last?.effect, .action(.skip("a")))
    }

    func testThreadIsTrimmedAndKeepsEvents() throws {
        var t = ChatThread()
        t.post("Premier", event: "premier", at: at(4))
        for i in 0..<ChatThread.keptMessages { t.answer("r\(i)", at: at(5)) }
        XCTAssertEqual(t.messages.count, ChatThread.keptMessages)
        XCTAssertFalse(t.post("Premier", event: "premier", at: at(6)), "événement connu même si son message est effacé")
        XCTAssertEqual(try JSONDecoder().decode(ChatThread.self, from: JSONEncoder().encode(t)), t)
    }
}
