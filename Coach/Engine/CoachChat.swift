// CoachChat.swift — la conversation avec le coach (#233), étape 1 : ce qu'il dit, ce qu'on peut répondre et ce que ça
// déclenche. Sans IA, sans écran, sans texte libre : des réponses à toucher (maquette « le coach au cœur de l'app »).
// Fonctions pures, une règle = un test (CoachChatTests).
//
// - Le chat ne décide de rien : chaque réponse finit par une action qui existe déjà (« Adapter », « Pas dispo »…).
// - Au moment de toucher une réponse, tout est revérifié (`resolve`) : heure, séance encore à faire, effet réel.
// - Un changement qui touche d'autres séances, que le coach déconseille ou qui ne donne pas ce qu'on demande est annoncé et
//   confirmé avant d'être fait. L'annonce a changé entre-temps : il redemande.
// - Le coach dit ce qui a vraiment été fait (durée obtenue, séances déplacées), pas ce qu'on a demandé.
// - Séance faite, en cours ou disparue entre-temps, ou jour passé : le coach le dit, il ne change rien.
// - Une réponse sans intérêt n'est pas proposée (durée déjà choisie, sport déjà prévu, aucun jour libre).
// - Un même message automatique n'est jamais posté deux fois.

import Foundation

/// Ce qu'une réponse déclenche. Les actions passent par `PlanStore`, comme depuis les écrans.
enum ChatAction: Hashable {
    case duration(String, minutes: Int)
    case activity(String, ActivityChoice)
    case move(String, to: String)
    /// Le jour de cette séance s'échange avec un autre jour (« AAAA-MM-JJ »), séances comprises.
    case swapDays(String, with: String)
    case dayOff(DayOff)
    /// Ressenti d'une séance faite, sur 10.
    case effort(String, Int)
    /// « On la saute » : la séance reste où elle est, le coach n'en reparle pas.
    case skip(String)
    /// Retire un changement déjà fait (`PlanUndo`).
    case undo(UUID)
    case showProgress
    /// Bloc course avant l'objectif (#293) : le commencer lundi, dire non, le garder ou l'arrêter.
    case startFocus(RaceFocus), declineFocus, keepFocus, stopFocus
    /// La séance en plus que le coach vient de proposer, telle qu'il l'a dite.
    case add(PlannedSession)
}

/// Séance en plus demandée au coach : le jour, puis le sport, puis la durée.
struct ExtraRequest: Codable, Hashable {
    var date: String
    var choice: ActivityChoice
    /// nil : le coach choisit.
    var minutes: Int?
    var variant = 0

    var withoutLength: ExtraRequest { ExtraRequest(date: date, choice: choice) }
}

/// Où en est la conversation.
enum ChatStep: Codable, Hashable {
    case start
    /// « Changer une séance » : laquelle ?
    case pickSession
    case session(String)
    case duration(String), sport(String), day(String)
    /// « Échanger avec un autre jour » : lequel ?
    case swapDay(String)
    /// « Je ne suis pas dispo » : quel jour ?
    case unavailable
    /// « Autre sport » : quel jour, puis léger ou dur.
    case otherSport, sportEffort(String)
    /// Suite de la liste des séances.
    case later(Int)
    /// Questions du coach : « C'était comment ? », « Pas de course hier. On la met quand ? », « On la met quel jour ? ».
    case howWasIt(String), missed(String), postpone(String)
    /// « Modifier la semaine 6 » : lundi de la semaine (« AAAA-MM-JJ »).
    case week(String)
    /// « Je veux bouger » : quel sport ce jour-là, combien de temps, puis la séance proposée.
    case extra(String), extraLength(ExtraRequest), extraProposal(ExtraRequest)
    /// Le coach propose le bloc course ; nil : la discipline qu'il conseille de réduire. Puis le bloc en cours.
    case raceFocus(CoachModuleID?), currentFocus
}

struct ChatReply: Hashable {
    enum Effect: Hashable {
        case step(ChatStep)
        case action(ChatAction)
        /// « Oui » à cette annonce.
        case confirmed(ChatAction, announced: String)
    }
    var label: String
    var effect: Effect
    /// La réponse que le coach met en avant : un grand bouton.
    var isMain = false
}

/// Une proposition chiffrée dans le fil : titre, avant → après, unité, et une phrase dessous.
struct ChatCard: Codable, Hashable {
    var title: String
    var lines: [ChangeLine]
    var caption: String
    var after: String?

    var spoken: String {
        ([title] + lines.map { "\($0.name), \($0.before), puis \($0.after)" } + [caption, after].compactMap { $0 }).joined(separator: ". ")
    }
}

/// Une phrase du coach et les réponses possibles.
struct ChatTurn: Hashable {
    var text: String
    var replies: [ChatReply]
    var card: ChatCard?
}

/// Ce qu'une action ferait maintenant, calculé avec le moteur au moment du toucher.
struct ChatPreview: Hashable {
    /// À dire et à confirmer avant ; nil : rien à signaler.
    var announce: String?
    /// À dire une fois que c'est fait.
    var done: String
}

struct CoachChat {
    enum Resolution: Hashable {
        /// Faire l'action, puis dire cette phrase.
        case go(ChatAction, done: String)
        /// Ne rien changer, dire ceci.
        case say(ChatTurn)
    }

    var sessions: [PlannedSession]
    /// Jours d'entraînement (1 = lundi) ; vide : inconnus.
    var trainingDays: Set<Int> = []
    /// Jours libérés (« pas dispo », « autre sport », #232) : jamais proposés pour y mettre une séance.
    var freedDays: Set<String> = []
    var now: Date
    /// Séance faite ou en cours : elle ne change plus.
    var isLocked: (String) -> Bool = { _ in false }
    /// Séances à la demande ; lu seulement quand on en demande une.
    var generator: () -> SessionGenerator? = { nil }
    /// Bloc course que le coach peut proposer ; bloc en cours, avec ses courses par semaine.
    var focusOffer: RaceFocusOffer?
    var focus: RaceFocus?
    var focusRuns = 0
    /// Aujourd'hui et les deux semaines suivantes, 7 réponses au plus à la fois.
    static let horizonDays = 15
    static let maxReplies = 7

    private var cal: Calendar { .current }
    private var days: [Date] {
        let today = cal.startOfDay(for: now)
        return (0..<Self.horizonDays).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
    }

    func turn(_ step: ChatStep) -> ChatTurn {
        switch step {
        case .start:
            return ChatTurn(text: "Qu'est-ce qu'on change ?", replies: startReplies)
        case .pickSession:
            guard !upcoming.isEmpty else { return nothingPlanned }
            return sessionList(from: 0)
        case .later(let first):
            return sessionList(from: first < upcoming.count ? first : 0)
        case .session(let id):
            guard let s = editable(id) else { return gone }
            return ChatTurn(text: "\(dayName(s.date)), \(s.title). On change quoi ?", replies: changes(for: s))
        case .duration(let id):
            guard let s = editable(id), !durations(for: s).isEmpty else { return gone }
            return ChatTurn(text: "Tu as combien de temps ?", replies: durations(for: s).map {
                reply(SessionDuration.label($0), doing: .duration(id, minutes: $0))
            })
        case .sport(let id):
            guard let s = editable(id) else { return gone }
            return ChatTurn(text: "Tu préfères quoi ?", replies: sports(for: s).map {
                reply($0.label, doing: .activity(id, $0))
            })
        case .week(let monday):
            let end = StrictDate.date(monday).flatMap { cal.date(byAdding: .day, value: 7, to: $0) }.map { Day.key($0) } ?? monday
            let list = sessions.filter { $0.date >= monday && $0.date < end && !isLocked($0.id) }
                .sorted { ($0.date, $0.time ?? "") < ($1.date, $1.time ?? "") }.prefix(Self.maxReplies)
            guard !list.isEmpty else { return ChatTurn(text: "Rien à changer cette semaine-là.", replies: startReplies) }
            return ChatTurn(text: "Tu veux changer quoi ?", replies: list.map { reply("\(dayName($0.date)) : \($0.title)", .session($0.id)) })
        case .howWasIt(let id):
            guard let s = sessions.first(where: { $0.id == id }) else { return ChatTurn(text: "Qu'est-ce qu'on change ?", replies: startReplies) }
            return ChatTurn(text: "\(s.sport.name) \(onDay(s.date)). C'était comment ?", replies: Feeling.allCases.map {
                reply($0.rawValue, doing: .effort(id, $0.effort(challenge: s.hasChallenge)))
            })
        case .missed(let id):
            guard let s = editable(id) else { return gone }
            // Une grosse séance ne se rattrape que dans sa semaine : la suivante a déjà la sienne.
            let big = s.isKey || s.countsAsHard || DayOffPlanner.isLongRun(s)
            let free = freeDays(for: s).filter { !big || isSameWeek($0, s.date) }.prefix(3)
            guard !free.isEmpty else {
                return ChatTurn(text: "\(s.sport.name) \(onDay(s.date)) : pas faite. On la laisse, la suite compte plus.",
                                replies: [reply("Ok", doing: .skip(id))])
            }
            // Jamais un reproche, jamais une blague : une question, et « On la saute » compte autant que le reste.
            return ChatTurn(text: "\(s.sport.name) \(onDay(s.date)) : pas faite. On la remet ?",
                            replies: free.map { reply(dayName($0), doing: .move(id, to: $0)) } + [reply("On la saute", doing: .skip(id))])
        case .postpone(let id):
            guard let s = editable(id) else { return gone }
            return ChatTurn(text: "Ça marche. On la met quand ?",
                            replies: freeDays(for: s).prefix(4).map { reply(dayName($0), doing: .move(id, to: $0)) }
                                + [reply("On la saute", doing: .skip(id))])
        case .raceFocus(let gives): return focusProposal(gives)
        case .currentFocus: return focusStatus
        case .day(let id):
            guard let s = editable(id) else { return gone }
            let free = freeDays(for: s)
            guard !free.isEmpty else { return ChatTurn(text: "Aucun jour libre dans les deux semaines à venir.", replies: swapReply(for: s) + startReplies) }
            return ChatTurn(text: "Quel jour t'arrange ?", replies: free.map { reply(dayName($0), doing: .move(id, to: $0)) } + swapReply(for: s))
        case .swapDay(let id):
            guard let s = editable(id) else { return gone }
            let others = daysToSwap(with: s)
            guard !others.isEmpty else { return ChatTurn(text: "Aucun jour à échanger pour l'instant.", replies: startReplies) }
            return ChatTurn(text: "On échange avec quel jour ?", replies: others.map { day in
                reply("\(dayName(day)) : \(movable(on: day).map(\.title).joined(separator: " + "))", doing: .swapDays(id, with: day))
            })
        case .unavailable:
            guard !daysToFree.isEmpty else {
                return ChatTurn(text: "Rien à libérer dans les deux semaines à venir.", replies: startReplies)
            }
            return ChatTurn(text: "Pas de souci. Quel jour ?", replies: daysToFree.map {
                reply(dayName($0), doing: .dayOff(DayOff(date: $0, reason: .unavailable)))
            })
        case .otherSport:
            // Tous les jours, même sans séance : un sport dur la veille d'une sortie longue compte aussi.
            return ChatTurn(text: "Ça compte aussi. Quel jour ?", replies: days.prefix(Self.maxReplies).map {
                reply(dayName(Day.key($0)), .sportEffort(Day.key($0)))
            })
        case .sportEffort(let date):
            return ChatTurn(text: "Plutôt léger ou dur ?", replies: [
                reply("Léger", doing: .dayOff(DayOff(date: date, reason: .easySport))),
                reply("Dur", doing: .dayOff(DayOff(date: date, reason: .hardSport)))
            ])
        case .extra(let date):
            guard date >= Day.key(now), let day = StrictDate.date(date), let generator = generator() else { return noExtra }
            // L'avis du coach d'abord : il informe, le choix reste libre.
            let advice = generator.advice(on: day)
            let reason = advice.reason.map { $0 + "." } ?? ""
            let word = switch advice.level {
            case .go: "Ok."
            case .easyOnly: "\(reason) On reste facile."
            case .rest: "\(reason) Je te conseille le repos. Sinon, très doux."
            }
            return ChatTurn(text: word.trimmingCharacters(in: .whitespaces) + " Tu veux faire quoi ?", replies: Self.extraChoices.map {
                reply($0.label, .extraLength(ExtraRequest(date: date, choice: $0)))
            })
        case .extraLength(let asked):
            return ChatTurn(text: "Tu as combien de temps ?", replies: SessionGenerator.durationChoices.map { minutes in
                var next = asked
                next.minutes = minutes
                return reply(minutes.map { "\($0) min" } ?? "Choisis pour moi", .extraProposal(next))
            })
        case .extraProposal(let asked):
            guard asked.date >= Day.key(now), let day = StrictDate.date(asked.date), let generator = generator() else { return noExtra }
            let proposal = generator.propose(asked.choice, on: day, minutes: asked.minutes, variant: asked.variant)
            var other = asked
            other.variant += 1
            return ChatTurn(text: say(proposal, known: generator.advice(on: day).reason), replies: [reply("Je la prends", doing: .add(proposal.session))]
                + (generator.hasAlternatives(asked.choice, level: proposal.level) ? [reply("Autre proposition", .extraProposal(other))] : [])
                + [reply("Changer de sport", .extra(asked.date)), reply("Non merci", .start)])
        }
    }

    /// Ordre des réponses : course, escaliers, renfo, martial cross.
    static let extraChoices: [ActivityChoice] = [.run, .stairs, .strength, .martial]

    private var noExtra: ChatTurn { ChatTurn(text: "Je ne peux rien ajouter ce jour-là.", replies: startReplies) }

    /// « Footing, 35 min, facile. » ; avec les premiers exercices d'un renfo ou d'un circuit.
    func say(_ proposal: SessionProposal, known: String? = nil) -> String {
        let session = proposal.session.effective
        var parts = [([session.title] + [SessionOutline.make(session).minutes.map { "\($0) min" }, proposal.intensityLabel.lowercased()]
            .compactMap { $0 }).joined(separator: ", ") + "."]
        var names: [String] = []
        for name in (session.strength?.exercises ?? session.circuit?.exercises ?? []).map(\.name) where !names.contains(name) { names.append(name) }
        if !names.isEmpty {
            let more = names.count - Self.namedExercises
            parts.append(names.prefix(Self.namedExercises).joined(separator: ", ") + (more > 0 ? " et \(more) de plus." : "."))
        }
        if let reason = proposal.reason, reason != known { parts.append(reason + ".") }
        return parts.joined(separator: " ")
    }
    private static let namedExercises = 3

    /// « Retour » : la question d'avant ; nil : il n'y en a pas.
    static func parent(of step: ChatStep) -> ChatStep? {
        switch step {
        case .start, .raceFocus, .currentFocus: nil
        case .session, .later: .pickSession
        case .duration(let id), .sport(let id), .day(let id), .swapDay(let id): .session(id)
        case .sportEffort: .otherSport
        case .postpone(let id): .missed(id)
        case .extraLength(let asked): .extra(asked.date)
        case .extraProposal(let asked): .extraLength(asked.withoutLength)
        case .pickSession, .unavailable, .otherSport, .week, .howWasIt, .missed, .extra: .start
        }
    }

    /// Une réponse vient d'être touchée. `shownAt` : quand la question a été posée ; `preview` : l'effet réel, calculé
    /// maintenant (nil : rien ne changerait). À appeler sur un `CoachChat` neuf, avec l'heure et le plan du moment.
    func resolve(_ effect: ChatReply.Effect, shownAt: Date, preview: (ChatAction) -> ChatPreview?) -> Resolution {
        let action: ChatAction, accepted: String?
        switch effect {
        case .step(let step): return .say(turn(step))
        case .action(let a): (action, accepted) = (a, nil)
        case .confirmed(let a, let announced): (action, accepted) = (a, announced)
        }
        // Rien ne change dans le plan : toujours possible.
        switch action {
        case .showProgress, .effort, .skip, .undo, .declineFocus, .keepFocus:
            guard isPossible(action), let effect = preview(action) else {
                return action == .showProgress ? .go(action, done: "") : .say(refused(action))
            }
            return .go(action, done: effect.done)
        default: break
        }
        // « Demain » touché après minuit : ce n'est plus le même jour.
        guard cal.isDate(shownAt, inSameDayAs: now) else {
            return .say(ChatTurn(text: "On a changé de jour, je repose la question.", replies: startReplies))
        }
        guard isPossible(action) else { return .say(refused(action)) }
        guard let effect = preview(action) else {
            return .say(ChatTurn(text: "Rien à changer.", replies: startReplies))
        }
        if let announce = effect.announce, announce != accepted {
            return .say(ChatTurn(text: announce + " On y va ?", replies: [
                ChatReply(label: "Oui", effect: .confirmed(action, announced: announce)), reply("Non", .start)
            ]))
        }
        return .go(action, done: effect.done)
    }

    /// L'action a encore un sens (la séance a pu être lancée, la journée finir).
    func isPossible(_ action: ChatAction) -> Bool {
        switch action {
        case .duration(let id, _): return editable(id).map(SessionDuration.canAdapt) ?? false
        case .activity(let id, let choice): return editable(id).map { !isPlannedThatDay(choice, with: $0) } ?? false
        case .move(let id, let date):
            guard let s = editable(id) else { return false }
            return isFree(date, for: s) && date >= Day.key(now)
        case .swapDays(let id, let day): return editable(id).map { canSwap($0.date, day) } ?? false
        case .dayOff(let off):
            guard off.date >= Day.key(now) else { return false }
            return off.reason != .unavailable || sessions.contains { $0.date == off.date && canFree($0) }
        case .effort(let id, _), .skip(let id): return sessions.contains { $0.id == id }
        case .undo, .showProgress, .declineFocus, .keepFocus: return true
        case .startFocus(let f): return focusOffer.map { $0.choices.contains(f.gives) && $0.focus(f.gives) == f } ?? false
        case .stopFocus: return (focus?.weeksLeft(today: now) ?? 0) > 0
        case .add(let s): return s.date >= Day.key(now) && !sessions.contains { $0.id == s.id }
        }
    }

    // MARK: Bloc course (#293)

    private func focusProposal(_ asked: CoachModuleID?) -> ChatTurn {
        guard let offer = focusOffer, let gives = asked.flatMap({ offer.choices.contains($0) ? $0 : nil }) ?? offer.choices.first else {
            return ChatTurn(text: "Ce n'est plus possible maintenant.", replies: startReplies)
        }
        let lines = offer.lines(gives).map {
            ChangeLine(name: $0.module == .run ? "Course" : $0.module.label, before: "\($0.before)", after: $0.after == 0 ? "pause" : "\($0.after)")
        }
        let kept = offer.lines(gives).last?.after ?? 0
        let word = switch gives {
        case .strength: kept == 1 ? "Tu gardes un renfo. Un peu plus de vitesse, un peu moins de force." : "Tu gardes \(kept) renfos pour ta force."
        case .martialCross, .run: kept == 0 ? "Le martial cross fait une pause." : "Tu gardes un martial cross."
        }
        let strength = offer.counts[.strength] ?? 0
        let other = offer.choices.first { $0 != gives }.map { choice in
            reply(choice == .strength ? "Plutôt un renfo" : strength > 1 ? "Garder mes \(strength) renfos" : "Plutôt le martial cross", .raceFocus(choice))
        }
        return ChatTurn(text: asked == nil ? "\(offer.goal.prefix(1).uppercased() + offer.goal.dropFirst()) est dans \(offer.weeksToEvent(today: now)) semaines. On court plus pour progresser ?" : word,
                        replies: [ChatReply(label: "On y va", effect: .action(.startFocus(offer.focus(gives))), isMain: true)]
                            + [other, reply("Non merci", doing: .declineFocus), reply("Autre chose", .start)].compactMap { $0 },
                        card: ChatCard(title: "Pendant \(offer.weeks) semaines", lines: lines, caption: "Séances par semaine", after: asked == nil ? word : nil))
    }

    private var focusStatus: ChatTurn {
        guard let focus, case let left = focus.weeksLeft(today: now), left > 0 else {
            return ChatTurn(text: "Ton bloc course est fini.", replies: startReplies)
        }
        let stop = reply("Arrêter le bloc", doing: .stopFocus), keep = reply("Je continue", doing: .keepFocus)
        if focus.from > Day.key(now) {
            return ChatTurn(text: "Ton bloc commence lundi. Si tu arrêtes, tu gardes ta semaine habituelle.", replies: [keep, stop])
        }
        // Le bloc s'arrête toujours un dimanche : la dernière semaine, il n'y a plus rien à arrêter.
        guard left > 1 else {
            return ChatTurn(text: "C'est la dernière semaine du bloc. Ta semaine habituelle revient lundi.", replies: [reply("Ok", doing: .keepFocus)])
        }
        return ChatTurn(text: "Encore \(left) semaines à \(focusRuns) courses. Si tu arrêtes, ta semaine habituelle revient lundi.", replies: [keep, stop])
    }

    /// « C'est parti : ton bloc course commence lundi, jusqu'au 7 février. »
    static func started(_ focus: RaceFocus) -> String {
        "C'est parti : ton bloc course commence lundi" + (focus.lastDay.map { ", jusqu'au \(RaceTalk.short($0))." } ?? ".")
    }

    // MARK: Effet réel, dit simplement

    func preview(_ a: DurationAdaptation, asked minutes: Int) -> ChatPreview {
        let real = "environ \(SessionDuration.label(a.estimatedMinutes))"
        let gap = abs(a.estimatedMinutes - minutes) > Int((Double(minutes) * SessionDuration.tolerance).rounded(.up))
        // Raccourcir rend souvent la séance plus dure : le niveau se dit avant (relecture de #233).
        let harder: String? = switch a.level {
        case .explosive: "Plus court, donc à fond : niveau explosif."
        case .intense: "Plus court, donc plus intense."
        case .tonic: "Plus court, avec quelques accélérations."
        case .normal, .volume, .calm: nil
        }
        let parts = [harder, a.guardNote, gap || a.guardNote != nil ? "Ça fera plutôt \(real)." : nil].compactMap { $0 }
        return ChatPreview(announce: parts.isEmpty ? nil : parts.joined(separator: " "), done: "C'est fait : \(real).")
    }

    /// `source` : la séance d'où vient le contenu ; `swap` : les deux séances échangent leur jour ; `made` : le titre de la
    /// séance type quand le plan n'en a aucune de ce sport ; `equipment` : ce qu'il faut sous la main.
    func preview(_ choice: ActivityChoice, for slot: PlannedSession, source: PlannedSession?, swap: Bool,
                 made: String? = nil, equipment: String? = nil, advice: String? = nil) -> ChatPreview {
        var parts = advice.map { [$0] } ?? []
        if let source, swap {
            parts.append("Je mets « \(source.title) » \(onDay(slot.date)), et « \(slot.title) » passe \(onDay(source.date)).")
        } else if let source {
            parts.append("Je reprends « \(source.title) » \(onDay(slot.date)), à la place de « \(slot.title) ».")
        } else if let made {
            parts.append("Ton plan n'en a pas : je te propose une séance type, « \(made) ».")
        }
        if let equipment { parts.append(equipment) }
        return ChatPreview(announce: parts.isEmpty ? nil : parts.joined(separator: " "), done: "C'est fait : \(choice.label).")
    }

    /// nil : la journée n'a rien à libérer. `rearrangesOthers` : un autre jour déjà libéré est arrangé autrement.
    func preview(_ change: DayOffChange, rearrangesOthers: Bool) -> ChatPreview? {
        let off = change.dayOff
        if off.reason == .unavailable && change.before.isEmpty && !rearrangesOthers { return nil }
        var parts = change.moved.map { new in
            let old = change.before.first { $0.id == new.id }
            let lighter = new.coachNote != nil && new.coachNote != old?.coachNote
            return "« \(new.title) » passe \(onDay(new.date))\(lighter ? ", allégée" : "")."
        }
        parts += change.dropped.map { "« \($0.title) » saute." }
        parts += change.lightened.map { "« \($0.title) » est allégée." }
        if rearrangesOthers { parts.append("Tes autres jours libérés sont arrangés autrement.") }
        return ChatPreview(announce: parts.isEmpty ? nil : parts.joined(separator: " "),
                           done: off.reason == .unavailable ? freed(off.date) : "Noté : autre sport \(onDay(off.date)).")
    }

    /// Une séance faite, en cours ou générée soi-même reste ce jour-là : le jour n'est pas annoncé libéré.
    private func freed(_ date: String) -> String {
        let staying = sessions.filter { $0.date == date && !canFree($0) }
        guard !staying.isEmpty else { return "\(dayName(date)) libéré." }
        return "C'est fait. " + staying.map { "« \($0.title) » reste\(isLocked($0.id) ? "" : ", c'est toi qui l'as ajoutée")." }.joined(separator: " ")
    }

    func previewMove(to date: String, advice: String? = nil) -> ChatPreview {
        ChatPreview(announce: advice, done: "C'est fait : \(onDay(date)).")
    }

    /// Le jour demandé avait plusieurs séances : toutes partent, c'est dit avant.
    func previewSwap(_ a: String, _ b: String, advice: String? = nil) -> ChatPreview {
        let first = movable(on: a), second = movable(on: b)
        func moves(_ list: [PlannedSession], to day: String) -> String {
            list.map { "« \($0.title) »" }.joined(separator: " et ") + (list.count > 1 ? " passent " : " passe ") + onDay(day)
        }
        let what = "\(moves(first, to: b)), \(moves(second, to: a))."
        let announce = [advice, advice != nil || first.count > 1 ? what : nil].compactMap { $0 }.joined(separator: " ")
        return ChatPreview(announce: announce.isEmpty ? nil : announce, done: "C'est fait : \(what)")
    }

    func onDay(_ key: String) -> String { dayName(key).lowercased() }

    // MARK: Réponses

    static let wantsMore = "Je veux bouger"

    private var startReplies: [ChatReply] {
        let today = Day.key(now)
        let isFree = !freedDays.contains(today) && !sessions.contains { $0.date == today }
        return (isFree ? [reply(Self.wantsMore, .extra(today))] : [])
            + (upcoming.isEmpty ? [] : [reply("Changer une séance", .pickSession), reply("Je ne suis pas dispo", .unavailable)])
            + [reply("Autre sport", .otherSport), ChatReply(label: "Où j'en suis ?", effect: .action(.showProgress))]
    }

    private var gone: ChatTurn { ChatTurn(text: "Je ne peux plus changer cette séance.", replies: startReplies) }
    private func refused(_ action: ChatAction) -> ChatTurn {
        switch action {
        case .activity(let id, let choice) where editable(id).map({ isPlannedThatDay(choice, with: $0) }) ?? false:
            return ChatTurn(text: "Ce sport est déjà prévu ce jour-là.", replies: startReplies)
        case .undo: return ChatTurn(text: "Je ne peux plus revenir en arrière.", replies: startReplies)
        case .move(let id, _) where editable(id) != nil: return ChatTurn(text: "Ce jour n'est plus libre.", replies: startReplies)
        case .swapDays: return ChatTurn(text: "Je ne peux plus échanger ces deux jours.", replies: startReplies)
        case .add: return noExtra
        case .startFocus, .stopFocus: return ChatTurn(text: "Ce n'est plus possible maintenant.", replies: startReplies)
        case .dayOff: return ChatTurn(text: "Il n'y a plus rien à changer ce jour-là.", replies: startReplies)
        default: return gone
        }
    }
    private var nothingPlanned: ChatTurn { ChatTurn(text: "Rien de prévu dans les deux semaines à venir.", replies: startReplies) }

    private func sessionList(from first: Int) -> ChatTurn {
        let list = upcoming.dropFirst(first).prefix(Self.maxReplies)
        let next = first + list.count
        return ChatTurn(text: "Quelle séance ?", replies: list.map { reply("\(dayName($0.date)) : \($0.title)", .session($0.id)) }
            + (next < upcoming.count ? [reply("Plus tard…", .later(next))] : []))
    }

    private func changes(for s: PlannedSession) -> [ChatReply] {
        var list: [ChatReply] = []
        if !durations(for: s).isEmpty { list.append(reply("La durée", .duration(s.id))) }
        list.append(reply("Le sport", .sport(s.id)))
        if !freeDays(for: s).isEmpty { list.append(reply("Le jour", .day(s.id))) }
        list += swapReply(for: s)
        if canFree(s) { list.append(reply("Pas dispo ce jour-là", doing: .dayOff(DayOff(date: s.date, reason: .unavailable)))) }
        return list
    }

    private func reply(_ label: String, _ step: ChatStep) -> ChatReply { ChatReply(label: label, effect: .step(step)) }

    private func reply(_ label: String, doing action: ChatAction) -> ChatReply { ChatReply(label: label, effect: .action(action)) }

    // MARK: Séances et jours

    private var upcoming: [PlannedSession] {
        let keys = Set(days.map { Day.key($0) })
        return sessions.filter { keys.contains($0.date) && !isLocked($0.id) }.sorted { ($0.date, $0.time ?? "") < ($1.date, $1.time ?? "") }
    }

    /// Comme « Adapter » : aussi une séance manquée, ou au-delà de la liste.
    private func editable(_ id: String) -> PlannedSession? { sessions.first { $0.id == id && !isLocked(id) } }

    /// Une séance que « Pas dispo » peut enlever du jour : pas celle qu'on a générée soi-même.
    private func canFree(_ s: PlannedSession) -> Bool { s.date >= Day.key(now) && !isLocked(s.id) && !s.isGenerated }

    private var daysToFree: [String] {
        Array(Set(upcoming.filter(canFree).map(\.date)).sorted().prefix(Self.maxReplies))
    }

    private func durations(for s: PlannedSession) -> [Int] {
        guard SessionDuration.canAdapt(s) else { return [] }
        let current = s.targetMinutes ?? Int(SessionDuration.baseMinutes(s).rounded())
        return SessionDuration.choices.filter { $0 != SessionDuration.nearestChoice(current) }
    }

    /// Autres activités que celle prévue, avec la règle d'« Adapter » : des côtes peuvent devenir une course classique.
    private func sports(for s: PlannedSession) -> [ActivityChoice] {
        (ActivityChoice.tabs + [.stairs]).filter { $0.rank(s) == nil && !isPlannedThatDay($0, with: s) }
    }

    /// Une autre séance du même jour est déjà de ce sport : l'échanger ne changerait rien (relecture de #233).
    private func isPlannedThatDay(_ choice: ActivityChoice, with s: PlannedSession) -> Bool {
        sessions.contains { $0.id != s.id && $0.date == s.date && choice.rank($0) != nil }
    }

    private func isFree(_ date: String, for s: PlannedSession) -> Bool {
        date != s.date && !freedDays.contains(date) && !sessions.contains { $0.date == date }
    }

    /// Séances de ce jour qui peuvent changer de jour : une séance faite ou en cours reste où elle est.
    func movable(on date: String) -> [PlannedSession] {
        sessions.filter { $0.date == date && !isLocked($0.id) }.sorted { ($0.time ?? "") < ($1.time ?? "") }
    }

    private func canSwap(_ a: String, _ b: String) -> Bool {
        a != b && [a, b].allSatisfy { $0 >= Day.key(now) && !freedDays.contains($0) && !movable(on: $0).isEmpty }
    }

    /// Jours avec une séance à venir, à 7 jours près, comme dans « Adapter ».
    private func daysToSwap(with s: PlannedSession) -> [String] {
        guard let day = StrictDate.date(s.date) else { return [] }
        // Les plus proches d'abord s'il y en a trop, le lendemain avant la veille ; montrés dans l'ordre du calendrier.
        return (1...7).flatMap { [$0, -$0] }.compactMap { cal.date(byAdding: .day, value: $0, to: day) }.map { Day.key($0) }
            .filter { canSwap(s.date, $0) }.prefix(Self.maxReplies).sorted()
    }

    private func swapReply(for s: PlannedSession) -> [ChatReply] {
        daysToSwap(with: s).isEmpty ? [] : [reply("Échanger avec un autre jour", .swapDay(s.id))]
    }

    private func isSameWeek(_ a: String, _ b: String) -> Bool {
        guard let a = StrictDate.date(a), let b = StrictDate.date(b) else { return false }
        return PlanWeeks.calendar(timeZone: cal.timeZone).isDate(a, equalTo: b, toGranularity: .weekOfYear)
    }

    /// Jours sans séance : les jours d'entraînement d'abord s'il y en a trop, puis dans l'ordre du calendrier.
    private func freeDays(for s: PlannedSession) -> [String] {
        let free = days.filter { isFree(Day.key($0), for: s) }
        let mine = free.filter { trainingDays.contains(TrainingDays.isoWeekday($0)) }
        let rest = free.filter { !mine.contains($0) }
        return (mine + rest).prefix(Self.maxReplies).map { Day.key($0) }.sorted()
    }

    /// « Hier », « Aujourd'hui », « Demain », « Samedi », puis « Samedi 16 » au-delà de 6 jours ou avant hier.
    func dayName(_ key: String) -> String {
        guard let day = StrictDate.date(key) else { return key }
        let left = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: day)).day ?? 0
        if left == -1 { return "Hier" }
        if left == 0 { return "Aujourd'hui" }
        if left == 1 { return "Demain" }
        let style = Date.FormatStyle(locale: Locale(identifier: "fr_FR"))
        let name = (2..<7).contains(left) ? day.formatted(style.weekday(.wide)) : day.formatted(style.weekday(.wide).day())
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}

// MARK: - Le fil

struct ChatMessage: Codable, Hashable, Identifiable {
    var id = UUID()
    var date: Date
    var fromCoach: Bool
    var text: String
    /// Événement qui a déclenché le message (« effort-<séance> ») : jamais posté deux fois.
    var event: String?
    /// Question posée : les réponses se recalculent à partir d'elle, avec le plan du moment.
    var step: ChatStep?
    /// Ce changement se retire depuis le message (`PlanUndo`).
    var undo: UUID?
    /// Réponse qui se change : la question à reposer (ressenti, séance sautée).
    var redo: ChatStep?
    /// « Avant → après », affiché en carte à la place du texte.
    var lines: [ChangeLine]?
    /// Proposition chiffrée, sous le texte.
    var card: ChatCard?
    /// Séance ajoutée : sa ligne, sous le texte, ouvre son détail. Lue dans le plan du moment.
    var sessionId: String?

    var spoken: String { [text, card?.spoken].compactMap { $0 }.joined(separator: " ") }
}

/// Ce qu'un changement du plan modifie : « Tes jours : Lu Me → Lu Ve ».
struct ChangeLine: Codable, Hashable, Identifiable {
    var id: String { name }
    var name: String
    var before: String
    var after: String
}

/// Messages gardés sur l'iPhone. La pastille de la bulle compte ceux du coach arrivés depuis la dernière ouverture.
struct ChatThread: Codable, Hashable {
    private(set) var messages: [ChatMessage] = []
    private(set) var readUntil: Date?
    /// Événements déjà postés, gardés même quand leur message est effacé.
    private(set) var events: [String] = []

    static let keptMessages = 300
    static let keptEvents = 300

    /// Messages automatiques pas encore lus, du plus ancien au plus récent.
    var unreadNews: [ChatMessage] { messages.filter { $0.fromCoach && $0.event != nil && $0.date > (readUntil ?? .distantPast) } }

    /// Message automatique du coach ; faux s'il a déjà été posté.
    @discardableResult
    mutating func post(_ text: String, event: String, step: ChatStep? = nil, card: ChatCard? = nil, undo: UUID? = nil,
                       sessionId: String? = nil, at date: Date) -> Bool {
        guard !events.contains(event) else { return false }
        events = Array((events + [event]).suffix(Self.keptEvents))
        add(ChatMessage(date: date, fromCoach: true, text: text, event: event, step: step, undo: undo, card: card, sessionId: sessionId))
        return true
    }

    /// Le coach dit ce qu'il a de nouveau : les mots d'abord, puis UNE question, la dernière phrase du fil. Les autres
    /// questions attendent leur tour : leur événement n'est pas consommé.
    mutating func deliver(_ news: [CoachNews], at date: Date) {
        let questions = news.filter { $0.step != nil }
        let words = news.filter { $0.step == nil && !events.contains($0.event) }
        if case .raceFocus = pending, let asked = messages.last,
           !questions.contains(where: { $0.step == pending && $0.text == asked.text && $0.card == asked.card }) || questions.count > 1 {
            // Le bloc course n'est pas pressé : une séance à noter passe devant, il se reposera après. Une semaine plus
            // tard, ses chiffres ont changé : il se repose à neuf.
            setAside()
        } else if let pending, questions.contains(where: { $0.step == pending }) {
            guard !words.isEmpty else { return }
            setAside()
        }
        // Une seconde d'écart : chacun se lit et se marque lu à son tour.
        for (i, n) in words.enumerated() { post(n.text, event: n.event, at: date.addingTimeInterval(Double(i))) }
        for q in questions where post(q.text, event: q.event, step: q.step, card: q.card, at: date.addingTimeInterval(Double(words.count))) { break }
    }

    /// On parle d'autre chose avant d'avoir répondu : la question se reposera, au lieu d'être perdue.
    mutating func setAside() {
        guard let last = messages.last, last.fromCoach, last.step != nil, let event = last.event else { return }
        messages.removeLast()
        events.removeAll { $0 == event }
    }

    /// « Plus tard » : la question reste écrite dans le fil, et pourra se reposer.
    mutating func postpone() {
        guard let i = messages.indices.last, messages[i].fromCoach, messages[i].step != nil else { return }
        if let event = messages[i].event { events.removeAll { $0 == event } }
        messages[i].event = nil
        messages[i].step = nil
    }

    func knows(_ event: String) -> Bool { events.contains(event) }

    /// Rien à demander plus tard sur ce sujet (« On la saute »).
    mutating func settle(_ event: String) {
        if !events.contains(event) { events = Array((events + [event]).suffix(Self.keptEvents)) }
    }

    mutating func answer(_ text: String, at date: Date) { add(ChatMessage(date: date, fromCoach: false, text: text)) }

    /// Le coach parle sans rien demander (ouverture depuis « Modifier »).
    mutating func say(_ text: String, step: ChatStep? = nil, undo: UUID? = nil, redo: ChatStep? = nil, lines: [ChangeLine]? = nil,
                      card: ChatCard? = nil, sessionId: String? = nil, at date: Date) {
        add(ChatMessage(date: date, fromCoach: true, text: text, step: step, undo: undo, redo: redo, lines: lines, card: card,
                        sessionId: sessionId))
    }

    /// La question en attente : la dernière phrase du coach, si rien n'a été répondu depuis.
    var pending: ChatStep? { messages.last.flatMap { $0.fromCoach ? $0.step : nil } }

    /// Tout est lu à cet instant, avec les messages postés ensemble à une seconde d'écart.
    mutating func markRead(at date: Date) {
        let together = messages.last.map(\.date).flatMap { $0 <= date.addingTimeInterval(10) ? $0 : nil }
        readUntil = [readUntil, date, together].compactMap { $0 }.max()
    }

    /// Lu jusqu'à ce message : ceux d'après attendent.
    mutating func markRead(_ message: ChatMessage) { readUntil = max(readUntil ?? message.date, message.date) }

    private mutating func add(_ message: ChatMessage) { messages = Array((messages + [message]).suffix(Self.keptMessages)) }
}

// Lecture tolérante : un message illisible (version plus récente) est laissé de côté, le reste du fil est gardé.
extension ChatMessage {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        date = try c.decode(Date.self, forKey: .date)
        fromCoach = try c.decode(Bool.self, forKey: .fromCoach)
        text = try c.decode(String.self, forKey: .text)
        event = try? c.decodeIfPresent(String.self, forKey: .event)
        step = try? c.decodeIfPresent(ChatStep.self, forKey: .step)
        undo = try? c.decodeIfPresent(UUID.self, forKey: .undo)
        redo = try? c.decodeIfPresent(ChatStep.self, forKey: .redo)
        lines = try? c.decodeIfPresent([ChangeLine].self, forKey: .lines)
        card = try? c.decodeIfPresent(ChatCard.self, forKey: .card)
        sessionId = try? c.decodeIfPresent(String.self, forKey: .sessionId)
    }
}

extension ChatThread {
    private struct Lossy: Decodable {
        var message: ChatMessage?
        init(from decoder: Decoder) throws { message = try? ChatMessage(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        messages = try c.decodeIfPresent([Lossy].self, forKey: .messages)?.compactMap(\.message) ?? []
        readUntil = try? c.decodeIfPresent(Date.self, forKey: .readUntil)
        events = (try? c.decodeIfPresent([String].self, forKey: .events)) ?? []
    }
}
