// PlanStoreChat.swift — la conversation branchée sur le plan (#286) : ce qu'une réponse ferait (`chatPreview`),
// ce qu'elle fait (`perform`), et les messages que le coach poste de lui-même (`postCoachNews`).
// Rien n'est décidé ici : chaque action passe par la même fonction que son écran.

import Foundation

extension PlanStore {
    func chat(now: Date = .now) -> CoachChat {
        CoachChat(sessions: (plan?.sessions ?? []).map { shownInChat($0) }, trainingDays: TrainingDays.current,
                  freedDays: Set(activityChoices.daysOff.map(\.dayOff.date)), now: now, isLocked: { self.isLocked($0) },
                  generator: { self.sessionGenerator() }, focusOffer: focusOffer, focus: raceFocus, focusRuns: focusRuns)
    }

    /// Le titre affiché partout (version sans matériel comprise), sans toucher au contenu.
    private func shownInChat(_ s: PlannedSession) -> PlannedSession {
        var copy = s
        copy.title = s.effective.title
        return copy
    }

    /// Échanger seulement avec une séance à venir de la même semaine, à 7 jours près : au-delà, le contenu est repris.
    func chatSwap(_ slot: PlannedSession, source: PlannedSession?) -> Bool {
        guard let source, source.id != slot.id, isAvailable(source), isAvailable(slot), !isLocked(source.id),
              let a = source.dayStart, let b = slot.dayStart else { return false }
        return abs(a.timeIntervalSince(b)) < 7 * 86_400
    }

    /// Ce que ferait une réponse, calculé maintenant ; nil : rien ne changerait.
    func chatPreview(_ action: ChatAction, now: Date = .now) -> ChatPreview? {
        let chat = chat(now: now)
        func session(_ id: String) -> PlannedSession? { plan?.sessions.first { $0.id == id } }
        switch action {
        case .duration(let id, let minutes):
            guard let s = session(id), let a = durationPreview(for: s, minutes: minutes) else { return nil }
            return chat.preview(a, asked: minutes)
        case .activity(let id, let choice):
            guard let slot = session(id) else { return nil }
            let source = contentSource(for: slot, choice: choice)
            let swap = chatSwap(slot, source: source)
            let bare = Self.bareInChat(slot, source: source)
            var advice = [AdaptSessionView.stairsWarning(choice: choice, date: slot.dayStart, alert: painAlert(now: now))]
            if let source, swap { advice += swapAdvice([slot], [source], now) }
            return chat.preview(choice, for: slot, source: source, swap: swap,
                                made: source == nil ? DefaultSessions.make(choice, id: "", date: slot.date, time: nil).title : nil,
                                equipment: Self.equipmentNote(choice, bare: bare),
                                advice: advice.contains { $0 != nil } ? advice.compactMap { $0 }.joined(separator: " ") : nil)
        case .move(let id, let date):
            guard let s = session(id) else { return nil }
            return chat.previewMove(to: date, advice: placementPlanner(now: now).advice(moving: s, to: date, in: plan?.sessions ?? []))
        case .swapDays(let id, let day):
            guard let s = session(id) else { return nil }
            let advice = swapAdvice(chat.movable(on: s.date), chat.movable(on: day), now)
            return chat.previewSwap(s.date, day, advice: advice.isEmpty ? nil : advice.joined(separator: " "))
        case .dayOff(let off):
            guard let edited = dayOffPreview(off, now: now) else { return nil }
            return chat.preview(edited.change, rearrangesOthers: edited.rearrangesOthers)
        case .effort(let id, _):
            return isDone(id) ? ChatPreview(done: "Noté.") : nil
        case .skip: return ChatPreview(done: "Ok, on la saute. Le reste ne bouge pas.")
        case .undo(let id): return canUndo(id, now: now) ? ChatPreview(done: "C'est remis comme avant.") : nil
        case .showProgress: return ChatPreview(done: "")
        case .startFocus(let f): return ChatPreview(done: CoachChat.started(f))
        case .declineFocus: return ChatPreview(done: "Ça marche, on garde ta semaine.")
        case .keepFocus: return ChatPreview(done: "Ça marche, on continue.")
        case .stopFocus: return ChatPreview(done: "C'est fait. Ta semaine habituelle revient lundi.")
        case .add(let s): return ChatPreview(done: s.date == Day.key(now) ? "C'est prêt. Ta séance t'attend sur l'accueil." : "C'est ajouté \(chat.onDay(s.date)).")
        }
    }

    /// Sans matériel si la séance reprise l'est déjà, ou si celle du jour l'était.
    private static func bareInChat(_ slot: PlannedSession, source: PlannedSession?) -> Bool {
        source?.withoutEquipment ?? slot.withoutEquipment
    }

    static func equipmentNote(_ choice: ActivityChoice, bare: Bool) -> String? {
        switch choice {
        case .stairs: return "Il faut un escalier."
        case .martial: return bare ? nil : "Il faut un sac de frappe."
        case .run, .strength: return nil
        }
    }

    private func swapAdvice(_ first: [PlannedSession], _ second: [PlannedSession], _ now: Date) -> [String] {
        placementPlanner(now: now).advice(swapping: first, with: second, in: plan?.sessions ?? [])
    }

    /// Fait ce qui a été touché ; renvoie ce que le coach dit s'il a mieux que la phrase prévue.
    func perform(_ action: ChatAction) async -> String? {
        switch action {
        case .duration(let id, let minutes): await adaptDuration(slotId: id, minutes: minutes)
        case .activity(let id, let choice):
            guard let slot = plan?.sessions.first(where: { $0.id == id }) else { return nil }
            let source = contentSource(for: slot, choice: choice)
            await adapt(slotId: id, to: choice, withoutEquipment: Self.bareInChat(slot, source: source),
                        swap: chatSwap(slot, source: source))
        case .move(let id, let date): await move(id, to: date)
        case .swapDays(let id, let day):
            if let s = plan?.sessions.first(where: { $0.id == id }) { await swapDays(s.date, with: day) }
        case .dayOff(let off): await setDayOff(off)
        case .effort(let id, let effort):
            guard let session = plan?.sessions.first(where: { $0.id == id })?.effective else { return nil }
            await rateDone(session, effort: effort)
            return debrief(for: session).map { "\($0.word) \($0.plan)" }
        case .undo(let id):
            let said = await undoAndTell(id)
            await refreshRaceFocus()
            return said
        case .skip(let id):
            if let s = plan?.sessions.first(where: { $0.id == id }) { editThread { $0.settle(CoachNews.missedEvent(s)) } }
        case .add(let session):
            await addGenerated(session)
            // Enregistrement impossible : rien n'est promis à tort.
            if plan?.sessions.contains(where: { $0.id == session.id }) != true { return "Je n'ai pas réussi à l'ajouter. Réessaie." }
        case .startFocus(let focus):
            #if DEBUG
            if DemoMode.raceFocus { raceFocus = focus; await refreshRaceFocus(); return nil }
            #endif
            let failure = await applyChange(store: self) { try $0.start(focus, plan: $1, done: $2, today: $3) }
            await refreshRaceFocus()
            return failure
        case .stopFocus:
            let failure = await applyChange(store: self) { try $0.stopRaceFocus(plan: $1, done: $2, today: $3) }
            await refreshRaceFocus()
            return failure
        case .showProgress, .declineFocus, .keepFocus: break
        }
        return nil
    }

    // MARK: Bloc course (#293)

    /// Ce que le coach peut proposer maintenant, et le bloc en cours. Jamais après une douleur, avec une fatigue ou un
    /// risque au plafond, ni en pleine reprise.
    func refreshRaceFocus(now: Date = .now) async {
        #if DEBUG
        if DemoMode.raceFocus { (focusOffer, raceFocus, focusRuns) = DemoMode.demoFocus(now: now, accepted: raceFocus); return }
        #endif
        guard let planner = await planChangePlanner() else { (focusOffer, raceFocus, focusRuns) = (nil, nil, 0); return }
        let runDays = loadItems().filter { $0.isRun && !$0.isStairs }.map(\.date)
        let blocked = coachStaysQuiet(now: now) || recentPain(now: now) || fatigueAboveCeiling(now: now)
            || injuryRiskLevel(now: now) == .high || (!DemoMode.isOn && RunTest.isComingBack(runDays: runDays, now: now))
        focusOffer = blocked ? nil : plan.flatMap { planner.raceFocusOffer(today: now, plan: $0) }
        raceFocus = planner.settings.raceFocus.flatMap { $0.weeksLeft(today: now) > 0 ? $0 : nil }
        focusRuns = (WeekComposer.counts(settings: planner.settings, dayCount: WeekComposer.usableDays(planner.settings).count)[.run] ?? 0) + 1
    }

    /// Fait ce qui a été touché, puis le dit dans le fil avec de quoi revenir en arrière.
    func performAndSay(_ action: ChatAction, done: String, pause: Duration? = nil) async {
        let last = undos.last?.id
        let better = await perform(action)
        if let pause { try? await Task.sleep(for: pause) }
        let fresh = undos.last.flatMap { $0.id == last ? nil : $0.id }
        var undo = fresh, redo: ChatStep?, added: String?
        switch action {
        case .effort(let id, _): redo = .howWasIt(id)
        case .skip(let id): redo = .missed(id)
        case .declineFocus: redo = .raceFocus(nil)
        case .add(let session): added = session.id
        // Un changement retiré n'en laisse pas un autre à annuler.
        case .undo, .showProgress, .keepFocus: undo = nil
        default: break
        }
        editThread { $0.say(better ?? done, undo: undo, redo: redo, sessionId: added, at: .now) }
    }

    /// « Changer ma réponse » a-t-il encore un sens ?
    func canRedo(_ step: ChatStep, now: Date = .now) -> Bool {
        switch step {
        case .howWasIt(let id): isDone(id)
        case .missed, .raceFocus: isOpen(step, now: now)
        default: false
        }
    }

    // MARK: Le coach parle le premier

    /// Douleur, fatigue ou matin de repos conseillé : le coach ne relance pas.
    func coachStaysQuiet(now: Date) -> Bool {
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now
        let recent = logs.filter { $0.archivedAt == nil && $0.completedAt > now.addingTimeInterval(-7 * 86_400) }
        return painAlert(now: now) != nil || advisedRest(on: Day.key(now)) || advisedRest(on: Day.key(yesterday))
            || recent.contains { $0.pain != nil || $0.fatigued == true }
    }

    /// La question a-t-elle encore un sens ? Non si le ressenti est noté, la séance faite, déplacée ou retirée depuis.
    func isOpen(_ step: ChatStep, now: Date = .now) -> Bool {
        switch step {
        case .howWasIt(let id): return isDone(id) && doneEffort(for: id) == nil
        case .missed(let id): return !isDone(id) && plan?.sessions.contains { $0.id == id && $0.date < Day.key(now) } ?? false
        // Une proposition vaut sur le moment : la conversation rouverte repart de zéro.
        case .extra, .extraLength, .extraProposal: return false
        case .raceFocus: return focusOffer != nil
        case .currentFocus: return false
        // Le menu de départ n'attend pas de réponse.
        case .start: return false
        default: return true
        }
    }

    /// Ce que le coach a de nouveau, sans les questions déjà réglées.
    var news: [ChatMessage] { thread.unreadNews.filter { $0.step.map { isOpen($0) } ?? true } }

    /// À l'ouverture et après chaque relecture de Santé : poste ce qui est nouveau, jamais deux fois.
    func postCoachNews(now: Date = .now) {
        guard let plan, !DemoMode.isOn || DemoMode.coachTalks else { return }
        let cal = Calendar.current
        let today = Day.key(now), yesterdayDate = cal.date(byAdding: .day, value: -1, to: now) ?? now
        let yesterday = Day.key(yesterdayDate)
        var facts = CoachNews.Facts()
        facts.toRate = plan.sessions.filter { [today, yesterday].contains($0.date) && isDone($0.id) && doneEffort(for: $0.id) == nil }
        let freed = Set(activityChoices.daysOff.map(\.dayOff.date))
        facts.missedYesterday = freed.contains(yesterday) ? [] : plan.sessions.filter {
            $0.date == yesterday && isMissed($0) && !$0.isGenerated
        }
        facts.needsRest = coachStaysQuiet(now: now)
        facts.bravo = plan.sessions.filter { $0.date == today }.lazy.compactMap { s in
            self.progressNews(for: s, now: now).map { (event: "bravo-\(s.id)-\(s.date)", text: "Bravo. " + ProgressText.spoken($0) + ".") }
        }.first
        let weekCal = PlanWeeks.calendar(timeZone: cal.timeZone)
        if let week = weekCal.dateInterval(of: .weekOfYear, for: now) {
            facts.thisWeek = plan.sessions.filter { s in s.dayStart.map { week.contains($0) && $0 < week.end } ?? false }
            let before = weekCal.date(byAdding: .day, value: -7, to: now) ?? now
            let last = WeekOverview.make(plan: plan, isDone: { self.isDone($0) }, now: now, weekOf: before)
                .decorated(with: healthLinks, now: now)
            if last.plannedCount > 0 {
                let extras = last.days.reduce(0) { $0 + $1.countedExtras.count }
                facts.lastWeek = .init(done: last.doneCount, planned: last.plannedCount, extras: extras,
                                       held: progress(now: now, until: week.start).streak.current > 0
                                           && last.doneCount * 2 >= last.plannedCount)
            }
        }
        let news = CoachNews.make(facts, chat: chat(now: now), now: now)
        // « Plus tard » : la question revient, mais pas tout de suite.
        let wait = questionsWaitUntil.map { now < $0 } ?? false
        editThread { $0.deliver(wait ? news.filter { $0.step == nil } : news, at: now) }
    }

    // MARK: La question du coach sur la montre (#290)

    /// La question en attente, avec les réponses que la montre peut donner d'un seul toucher : celles qui demandent
    /// encore un « Oui / Non » se donnent sur l'iPhone. Nil : rien à demander.
    func watchAsk(now: Date = .now) -> CoachAsk? {
        guard let step = thread.pending, let asked = thread.messages.last else { return nil }
        switch step {
        case .howWasIt, .missed: guard isOpen(step, now: now) else { return nil }
        default: return nil
        }
        let turn = chat(now: now).turn(step)
        let direct = turn.replies.filter { reply in
            if case .go = chat(now: now).resolve(reply.effect, shownAt: now, preview: { chatPreview($0, now: now) }) { return true }
            return false
        }
        guard !direct.isEmpty else { return nil }
        // Trois boutons au plus : les premiers jours, et toujours la dernière réponse (« On la saute »).
        let shown = direct.count > 3 ? Array(direct.prefix(2)) + direct.suffix(1) : direct
        return CoachAsk(id: asked.id.uuidString, day: Calendar.current.startOfDay(for: now), text: turn.text, replies: shown.map(\.label))
    }

    /// Réponse touchée sur la montre : comme si elle l'avait été ici, avec les jours écrits le jour de la question
    /// (« Demain » touché hier soir). Reçue deux fois, elle ne fait rien ; plus possible, la question se repose.
    func answerFromWatch(_ answer: CoachAsk.Answer, now: Date = .now) async {
        guard let asked = thread.messages.last, asked.id.uuidString == answer.id, let step = thread.pending, isOpen(step, now: now),
              let reply = chat(now: answer.day ?? now).turn(step).replies.first(where: { $0.label == answer.reply }) else { return }
        guard case .go(let action, let done) = chat(now: now).resolve(reply.effect, shownAt: now, preview: { chatPreview($0, now: now) }) else {
            editThread { $0.setAside() }
            return postCoachNews(now: now)
        }
        editThread { $0.answer(reply.label, at: now) }
        await performAndSay(action, done: done)
        postCoachNews()
    }
}
