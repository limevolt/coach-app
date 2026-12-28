// CoachNews.swift — quand le coach parle le premier (#286) : peu de messages, chacun une seule fois.
// Fonctions pures, une règle = un test (CoachNewsTests).
//
// - Séance faite aujourd'hui ou hier sans ressenti : « C'était comment ? ».
// - Séance d'hier pas faite : « On la remet ? », sans reproche. Jamais après une douleur, une fatigue ou un matin où le
//   coach conseillait le repos ; jamais pour un jour « pas dispo » ; une seule question, pour la séance la plus importante.
// - Le lundi (ou le mardi, si l'app n'a pas été ouverte) : deux phrases, la semaine finie et celle qui commence.
// - Record ou badge : le mot de bravo, une fois le ressenti noté.
// - Quatre à six semaines avant l'affûtage : le bloc course (#293), proposé une fois par objectif.
// - De l'humour seulement quand tout va bien : jamais sur une douleur, la fatigue ou une séance manquée.

import Foundation

struct CoachNews: Equatable {
    var event: String
    var text: String
    var step: ChatStep?
    var card: ChatCard?

    static func missedEvent(_ s: PlannedSession) -> String { "manquee-\(s.id)-\(s.date)" }

    /// Ce que l'app sait au moment de l'ouverture.
    struct Facts {
        /// Séances faites aujourd'hui ou hier, sans ressenti noté.
        var toRate: [PlannedSession] = []
        /// Séances d'hier pas faites, jour « pas dispo » exclu.
        var missedYesterday: [PlannedSession] = []
        /// Douleur, fatigue ou matin de repos conseillé : le coach ne relance pas.
        var needsRest = false
        /// Bravo du jour : événement et texte.
        var bravo: (event: String, text: String)?
        var lastWeek: WeekScore?
        /// Séances de la semaine qui commence.
        var thisWeek: [PlannedSession] = []
    }

    struct WeekScore: Equatable {
        var done: Int
        var planned: Int
        /// Séances en plus du plan.
        var extras = 0
        var held = false
    }

    static func make(_ facts: Facts, chat: CoachChat, now: Date) -> [CoachNews] {
        var out: [CoachNews] = []
        if let word = monday(facts, now: now) { out.append(word) }
        // Le ressenti d'abord, la fête ensuite.
        if facts.toRate.isEmpty, let bravo = facts.bravo { out.append(CoachNews(event: bravo.event, text: bravo.text)) }
        // Une question à la fois (`ChatThread.deliver`) : le ressenti d'abord.
        if let s = facts.toRate.last {
            out.append(CoachNews(event: "ressenti-\(s.id)-\(s.date)", text: chat.turn(.howWasIt(s.id)).text, step: .howWasIt(s.id)))
        }
        if !facts.needsRest, let s = facts.missedYesterday.min(by: { DayOffPlanner.rank($0) < DayOffPlanner.rank($1) }) {
            out.append(CoachNews(event: missedEvent(s), text: chat.turn(.missed(s.id)).text, step: .missed(s.id)))
        }
        // Le bloc course avant l'objectif (#293) : une seule fois par objectif, quand rien d'autre n'attend.
        if !facts.needsRest, let offer = chat.focusOffer {
            let turn = chat.turn(.raceFocus(nil))
            out.append(CoachNews(event: "bloc-\(Day.key(offer.eventDate))", text: turn.text, step: .raceFocus(nil), card: turn.card))
        }
        return out
    }

    /// Le mot du lundi : deux phrases, sans question ni notification.
    static func monday(_ facts: Facts, now: Date) -> CoachNews? {
        let cal = PlanWeeks.calendar(timeZone: Calendar.current.timeZone)
        guard TrainingDays.isoWeekday(now) <= 2, !facts.thisWeek.isEmpty || facts.lastWeek != nil,
              let start = cal.dateInterval(of: .weekOfYear, for: now)?.start else { return nil }
        let week = cal.component(.weekOfYear, from: now)
        return CoachNews(event: "lundi-\(Day.key(start))",
                         text: [past(facts.lastWeek, needsRest: facts.needsRest, week: week), coming(facts.thisWeek, week: week)]
                            .compactMap { $0 }.joined(separator: " "))
    }

    private static func past(_ score: WeekScore?, needsRest: Bool, week: Int) -> String? {
        guard !needsRest else { return "On repart à ton rythme." }
        guard let score, score.planned > 0 else { return nil }
        let total = score.done + score.extras
        if score.done >= score.planned {
            return pick(["\(score.done) sur \(score.planned) : semaine parfaite.",
                         "Semaine parfaite, je n'ai rien à redire. C'est rare.",
                         "\(score.done) sur \(score.planned). Tu me facilites le travail."], week)
        }
        if score.held { return pick(["Belle semaine, ta série continue.", "\(total) séances faites, ta série continue."], week) }
        // Peu ou rien de fait : ni chiffre, ni blague.
        return total > 1 ? "\(total) séances faites la semaine dernière." : "Nouvelle semaine, on repart."
    }

    private static func coming(_ sessions: [PlannedSession], week: Int) -> String? {
        guard !sessions.isEmpty else { return "Rien de prévu cette semaine : profite." }
        let count = "\(sessions.count) séance\(sessions.count > 1 ? "s" : "") cette semaine"
        guard sessions.count > 1, let big = sessions.filter({ $0.isKey || $0.countsAsHard })
            .min(by: { DayOffPlanner.rank($0) < DayOffPlanner.rank($1) }), let day = big.dayStart else { return count + "." }
        let name = day.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide))
        return "\(count), la plus grosse \(name)."
    }

    private static func pick(_ texts: [String], _ week: Int) -> String { texts[week % texts.count] }

    // MARK: Le mot d'un jour de repos, sur l'accueil

    /// « Hier, renfo. Aujourd'hui, tes muscles se construisent. Demain, on court. »
    static func restDay(yesterday: Sport?, tomorrow: Sport?) -> String {
        [yesterday.map { "Hier, \($0.name.localizedLowercase)." },
         yesterday == nil ? "Aujourd'hui, tu recharges." : "Aujourd'hui, ton corps se construit.",
         tomorrow.map { "Demain, \($0.verb)" }].compactMap { $0 }.joined(separator: " ")
    }
    static let whyRest = "C'est au repos que ton corps devient plus fort. La séance donne le signal, le repos fait le travail."
}

extension Sport {
    /// « on court. » : la fin des titres de l'accueil.
    var verb: String {
        switch self {
        case .run: return "on court."
        case .stairs: return "on grimpe."
        case .strength: return "on pousse."
        case .cross: return "on cogne."
        }
    }
}
