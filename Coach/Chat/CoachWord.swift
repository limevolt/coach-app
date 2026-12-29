// CoachWord.swift — le mot du coach sur la journée (#286) : jamais affiché sur l'accueil, il ouvre la conversation quand on
// touche la bulle. Une pastille l'annonce seulement quand il y a un choix à faire.

import Foundation

struct CoachWord {
    enum Act: Hashable {
        /// La séance du jour suit la récupération de la nuit, ou reste comme prévu.
        case adapt(String), keep
        case why(String)
    }
    struct Quick: Hashable {
        var label: String
        var act: Act
    }

    var text: String
    /// Séance dont on parle : ses changements possibles suivent.
    var sessionId: String?
    var quick: [Quick] = []
    /// Séance à alléger ou à garder : la question reste tant qu'on n'a pas répondu.
    var isChoice: Bool {
        quick.contains { if case .why = $0.act { false } else { true } }
    }
    /// Un choix attend une réponse aujourd'hui : la bulle appelle.
    var calls = false
}

extension PlanStore {
    /// Ce que le coach a à dire d'aujourd'hui ; nil : rien de particulier.
    func wordOfDay(now: Date = .now) -> CoachWord? {
        guard let plan else { return nil }
        let week = WeekOverview.make(plan: plan, isDone: { self.isDone($0) }, now: now, weekOf: nil)
            .decorated(with: healthLinks, now: now)
            .marked(daysOff: activityChoices.daysOff)
        switch week.today {
        case .toDo(let stored):
            let session = stored.effective
            if let tile = recoveryTile(for: session, now: now) {
                return CoachWord(text: "\(tile.title). \(tile.detail).", sessionId: stored.id,
                                 quick: [.init(label: tile.actionLabel, act: tile.applied ? .keep : .adapt(stored.id))], calls: true)
            }
            if let note = stored.coachNote {
                let why = CoachWhy.explain(note: note).map { CoachWord.Quick(label: "Pourquoi ?", act: .why("\($0.reason) \($0.rule)")) }
                return CoachWord(text: CoachWhy.short(note, note: note) + ".", sessionId: stored.id, quick: why.map { [$0] } ?? [], calls: true)
            }
            let outline = SessionOutline.make(session)
            let figures = [outline.minutes.map { "\($0) min" }, outline.highlight].compactMap { $0 }.joined(separator: ", ")
            return CoachWord(text: "Aujourd'hui, \(session.sport.verb)" + (figures.isEmpty ? "" : " \(figures).") + " Tu veux changer un truc ?",
                             sessionId: stored.id)
        case .rest(let next) where !week.planEnded:
            let cal = Calendar.current
            func key(_ days: Int) -> String? { cal.date(byAdding: .day, value: days, to: now).map { Day.key($0) } }
            let yesterday = plan.sessions.last { $0.date == key(-1) && isDone($0.id) }?.sport
            let tomorrow = next.flatMap { $0.date == key(1) ? $0.sport : nil }
            return CoachWord(text: CoachNews.restDay(yesterday: yesterday, tomorrow: tomorrow), quick: [
                .init(label: "Pourquoi ?", act: .why(CoachNews.whyRest))
            ])
        default: return nil
        }
    }

    private static let answeredKey = "coachWordAnswered"
    /// Le choix du jour a eu sa réponse : la bulle n'appelle plus, même si la phrase change.
    var answeredWordToday: Bool { UserDefaults.standard.string(forKey: Self.answeredKey) == Day.key(.now) }
    func markWordAnswered() { UserDefaults.standard.set(Day.key(.now), forKey: Self.answeredKey) }

    /// La bulle appelle pour ce mot.
    func wordCalls(_ word: CoachWord) -> Bool { word.calls && !answeredWordToday && !hasSaid(word) }

    /// Déjà dit aujourd'hui.
    func hasSaid(_ word: CoachWord, now: Date = .now) -> Bool {
        thread.messages.contains { $0.fromCoach && $0.text == word.text && Calendar.current.isDate($0.date, inSameDayAs: now) }
    }
}
