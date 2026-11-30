// CoachDebrief.swift — le mot du coach après le ressenti (#44, #154) : deux phrases, la séance puis le plan.
// Pas d'IA : des tournures écrites à l'avance, choisies par des règles et remplies avec les chiffres de la
// séance. Fonctions pures, une règle = un test (CoachDebriefTests). Règles proposées dans #44 (30/11).
//
// La séance (première phrase) :
// - Séance raccourcie : moins de 75 % de la durée prévue → on le dit, sans reproche.
// - Ressenti ≥ effort prévu + 2 (`SessionRole.expectedEffort`, même seuil que « trop dur » de B2) → plus dur que prévu.
// - Ressenti ≤ effort prévu − 2 → facile, de la marge.
// - Sinon → bien dosé.
// - Les chiffres de la montre viennent en appui (distance et durée, ou durée ; pouls moyen) : des faits, pas un
//   jugement. Pas de « zone » tant que l'app ne connaît pas les zones de l'utilisateur.
// Le plan (deuxième phrase) : ce que le moteur vient de changer (B2), sinon « rien ne change » et la prochaine séance.
// Plusieurs tournures par cas, choisie d'après l'identifiant de la séance : stable d'un affichage à l'autre.

import Foundation

struct CoachDebrief: Equatable {
    var session: String
    var plan: String

    /// Ce que la montre (ou Coach) a mesuré.
    struct Measures: Equatable {
        var minutes: Int?
        var distanceKm: Double?
        var avgHR: Int?
        var setsDone: Int?
    }

    enum Feel: Equatable { case short, hard, easy, right }

    /// Moins de 75 % de la durée prévue : séance raccourcie.
    static let shortRatio = 0.75

    static func feel(session: PlannedSession, effort: Int, measures: Measures) -> Feel {
        if let planned = session.plannedMinutes, planned > 0, let done = measures.minutes,
           Double(done) < Double(planned) * shortRatio { return .short }
        let expected = session.role.expectedEffort
        if effort >= expected + 2 { return .hard }
        if effort <= expected - 2 { return .easy }
        return .right
    }

    static func make(session: PlannedSession, effort: Int, measures: Measures,
                     changes: [PlannedSession], next: PlannedSession?, now: Date = .now) -> CoachDebrief {
        CoachDebrief(session: sessionLine(session: session, effort: effort, measures: measures),
                     plan: planLine(changes: changes, next: next, now: now))
    }

    // MARK: La séance

    static func sessionLine(session: PlannedSession, effort: Int, measures: Measures) -> String {
        let facts = factsLine(measures)
        let lines: [String]
        switch feel(session: session, effort: effort, measures: measures) {
        case .short:
            let planned = session.plannedMinutes ?? 0
            lines = ["Séance écourtée, \(measures.minutes ?? 0) min sur \(planned) prévues : ça arrive, l'essentiel est d'y être allé.",
                     "\(measures.minutes ?? 0) min au lieu de \(planned) : c'est fait quand même, et ça compte."]
        case .hard:
            lines = ["Plus dur que prévu : tu l'as sentie à \(effort)/10\(facts.map { ", \($0)" } ?? "").",
                     "Séance exigeante aujourd'hui, \(effort)/10\(facts.map { " pour \($0)" } ?? "")."]
        case .easy:
            lines = ["Facile aujourd'hui, \(effort)/10\(facts.map { " pour \($0)" } ?? "") : tu as de la marge.",
                     "Tout en contrôle\(facts.map { " : \($0)" } ?? ""), et seulement \(effort)/10."]
        case .right:
            lines = ["Bien dosé\(facts.map { " : \($0)" } ?? ""), à \(effort)/10. C'est exactement ce qu'on cherchait.",
                     "Belle séance\(facts.map { ", \($0)" } ?? ""). \(effort)/10, pile l'effort visé."]
        }
        return pick(lines, for: session.id)
    }

    /// « 8,4 km en 52 min, pouls moyen 141 » ; « 12 séries en 34 min » ; nil sans mesure.
    static func factsLine(_ m: Measures) -> String? {
        var main: String?
        if let km = m.distanceKm, km > 0.2 {
            let distance = km.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR")))
            main = m.minutes.map { "\(distance) km en \($0) min" } ?? "\(distance) km"
        } else if let sets = m.setsDone, sets > 0 {
            main = "\(sets) série\(sets > 1 ? "s" : "")" + (m.minutes.map { " en \($0) min" } ?? "")
        } else if let minutes = m.minutes {
            main = "\(minutes) min"
        }
        let hr = m.avgHR.map { "pouls moyen \($0)" }
        let parts = [main, hr].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // MARK: Le plan

    static func planLine(changes: [PlannedSession], next: PlannedSession?, now: Date = .now) -> String {
        if let changed = changes.first {
            let day = dayName(changed, now: now)
            let what = changed.coachNote.map(lightened) == true ? "J'allège" : "J'ajuste"
            let more = changes.count > 1 ? " (et \(changes.count - 1) autre\(changes.count > 2 ? "s" : ""))" : ""
            return "\(what) \(day) : \(changed.title)\(more), pour que tu récupères bien."
        }
        guard let next else { return "Rien ne change pour la suite." }
        return "Rien ne change. \(capitalized(dayName(next, now: now))) : \(next.title)."
    }

    private static func lightened(_ note: String) -> Bool {
        note.localizedCaseInsensitiveContains("allég") || note.localizedCaseInsensitiveContains("sans impact")
    }

    /// « demain », « jeudi », « jeudi 12 déc. »
    static func dayName(_ s: PlannedSession, now: Date, calendar: Calendar = .current) -> String {
        guard let d = s.startDate else { return s.date }
        if calendar.isDateInTomorrow(d) { return "demain" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: d)).day ?? 0
        let fr = Locale(identifier: "fr_FR")
        if days < 7 { return d.formatted(.dateTime.weekday(.wide).locale(fr)) }
        return d.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(fr))
    }

    private static func capitalized(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    /// Tournure stable pour une séance (pas de hasard : même texte à chaque affichage).
    static func pick(_ lines: [String], for id: String) -> String {
        let sum = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fff_ffff }
        return lines[sum % lines.count]
    }
}
