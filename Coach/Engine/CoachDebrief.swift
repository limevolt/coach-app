// CoachDebrief.swift — le mot du coach après le ressenti (#44, #154) : deux phrases, la séance puis le plan.
// Pas d'IA : des tournures écrites à l'avance, choisies par des règles et remplies avec les chiffres de la
// séance. Fonctions pures, une règle = un test (CoachDebriefTests). Règles proposées dans #44 (30/11),
// revues par coach-reviewer.
//
// La séance (première phrase), dans cet ordre :
// - Autre sport choisi à la place : pas de comparaison avec la séance remplacée ; prudence demain dès 7/10.
// - Douleur signalée : on ménage la zone (elle passe avant tout le reste).
// - Très fatigué : rien de dur demain (comme B2).
// - Écourtée : part faite < 75 % (part notée dans Coach, sinon durée de la montre / durée prévue).
//   Écourtée ET dure (ressenti ≥ prévu + 2) : « tu as bien fait de t'arrêter ».
// - Ressenti ≥ effort prévu + 2 (`SessionRole.expectedEffort`, même seuil que « trop dur » de B2) → plus dur.
//   Footing ou sortie longue : conseil de ralentir jusqu'à pouvoir parler.
// - Ressenti ≤ effort prévu − 2 → facile. Footing ou sortie longue : c'est le but (endurance) ; sinon, de la marge.
// - Sinon → dans la cible.
// - Les chiffres de la montre en appui, comme des faits. Pas de zone cardiaque tant que l'app ne connaît pas
//   les zones de l'utilisateur.
// Le plan (deuxième phrase) : ce que B2 vient de changer, avec sa raison (`FeedbackPlanner.what`) ; sinon
// « rien ne change » et la prochaine séance (après une séance dure : « si c'est encore dur, j'allège »).

import Foundation

struct CoachDebrief: Equatable {
    var session: String
    var plan: String
    /// Dans la conversation : une phrase courte, sans chiffre (ils restent dans le détail de la séance).
    var word = ""

    /// Ce que la montre et le retour de séance disent.
    struct Measures: Equatable {
        var minutes: Int?
        var distanceKm: Double?
        var avgHR: Int?
        var setsDone: Int?
        /// Part faite notée dans Coach (séance raccourcie).
        var doneFraction: Double?
        var pain: SessionPain?
        var fatigued = false
        /// Autre sport choisi comme séance du jour : son nom (« Squash »).
        var replacedBy: String?
    }

    enum Feel: Equatable { case replaced, pain, fatigued, shortHard, short, hard, easy, right }

    /// Moins de 75 % de la séance : écourtée.
    static let shortRatio = 0.75

    static func doneShare(session: PlannedSession, measures m: Measures) -> Double? {
        if let f = m.doneFraction { return f }
        if let planned = session.plannedMinutes, planned > 0, let done = m.minutes {
            return Double(done) / Double(planned)
        }
        return nil
    }

    static func feel(session: PlannedSession, effort: Int, measures m: Measures) -> Feel {
        if m.replacedBy != nil { return .replaced }
        if m.pain != nil { return .pain }
        if m.fatigued { return .fatigued }
        let expected = session.expectedEffort
        let hard = effort >= expected + 2
        if let share = doneShare(session: session, measures: m), share < shortRatio {
            return hard ? .shortHard : .short
        }
        if hard { return .hard }
        if effort <= expected - 2 { return .easy }
        return .right
    }

    static func make(session: PlannedSession, effort: Int, measures: Measures,
                     changes: [PlannedSession], next: PlannedSession?, now: Date = .now) -> CoachDebrief {
        let feel = feel(session: session, effort: effort, measures: measures)
        return CoachDebrief(session: sessionLine(session: session, effort: effort, measures: measures),
                            plan: planLine(changes: changes, next: next, feel: feel, now: now), word: word(feel))
    }

    static func word(_ feel: Feel) -> String {
        switch feel {
        case .replaced: return "Ça compte."
        case .pain: return "Noté, je fais attention."
        case .fatigued: return "Noté. On récupère d'abord."
        case .shortHard, .hard: return "Dur, celle-là. Noté."
        case .short: return "Plus courte que prévu, mais ça compte."
        case .easy: return "Tu as de la marge. Noté."
        case .right: return "Pile ce qu'il fallait."
        }
    }

    // MARK: La séance

    static func sessionLine(session: PlannedSession, effort: Int, measures m: Measures) -> String {
        let facts = factsLine(m, type: session.type).map { " (\($0))" } ?? ""
        let endurance = session.role == .easyRun || session.role == .longRun
        switch feel(session: session, effort: effort, measures: m) {
        case .replaced:
            let sport = m.replacedBy ?? "Autre sport"
            let length = m.minutes.map { ", \($0) min" } ?? ""
            let careful = effort >= 7 ? " On reste prudent demain." : ""
            return "\(sport) à la place\(length) à \(effort)/10 : ça compte dans ta semaine.\(careful)"
        case .pain:
            let pain = m.pain
            let what = pain?.marked == true ? "Douleur signalée" : "Gêne signalée"
            let zone = pain.flatMap { $0.zone == "other" ? nil : FeedbackText.zoneLabel($0.zone).localizedLowercase }
            return "\(what)\(zone.map { " (\($0))" } ?? "") : on ménage la zone les prochains jours."
        case .fatigued:
            return "Grosse fatigue notée\(facts) : rien de dur demain, récupère."
        case .shortHard:
            return "Écourtée et dure, \(effort)/10\(facts) : tu as bien fait de t'arrêter. On lève le pied."
        case .short:
            return pick(["Séance écourtée\(facts) : ça arrive, l'essentiel, c'est d'avoir bougé.",
                         "Un peu plus courte que prévu\(facts), et c'est fait quand même : ça compte."], for: session.id)
        case .hard:
            let advice = endurance ? " La prochaine fois, ralentis jusqu'à pouvoir parler." : " Récupère bien."
            return "Plus dur que prévu, \(effort)/10\(facts).\(advice)"
        case .easy:
            if endurance {
                return "\(effort)/10 en endurance\(facts) : c'est le but, l'endurance se construit à cette allure."
            }
            // Sans « facile » : ne pas contredire le mot que la personne vient de toucher (« Soutenu »…).
            return "\(effort)/10 pour une séance prévue plus intense\(facts) : tu as de la marge."
        case .right:
            return pick(["Bien dosé, \(effort)/10\(facts) : dans la cible.",
                         "Belle séance, \(effort)/10\(facts), dans la cible."], for: session.id)
        }
    }

    /// « 8,4 km en 52 min, pouls moyen 141 bpm » ; « 12 séries en 34 min » ; nil sans mesure.
    static func factsLine(_ m: Measures, type: SessionType = .run) -> String? {
        var main: String?
        if let km = m.distanceKm, km > 0.2 {
            let distance = km.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR")))
            main = m.minutes.map { "\(distance) km en \($0) min" } ?? "\(distance) km"
        } else if let sets = m.setsDone, sets > 0 {
            let unit = type == .circuit ? "exercice" : "série"
            main = "\(sets) \(unit)\(sets > 1 ? "s" : "")" + (m.minutes.map { " en \($0) min" } ?? "")
        } else if let minutes = m.minutes {
            main = "\(minutes) min"
        }
        let hr = m.avgHR.map { "pouls moyen \($0) bpm" }
        let parts = [main, hr].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // MARK: Le plan

    static func planLine(changes: [PlannedSession], next: PlannedSession?, feel: Feel = .right,
                         now: Date = .now) -> String {
        if let changed = changes.first {
            var line = "J'ajuste \(dayName(changed, now: now)) : \(FeedbackPlanner.what(changed))."
            if changes.count > 1 {
                let n = changes.count - 1
                line += " Et \(n) autre\(n > 1 ? "s" : "") séance\(n > 1 ? "s" : "") ajustée\(n > 1 ? "s" : "")."
            }
            return line
        }
        if feel == .hard { return "Rien ne change pour l'instant ; si c'est encore dur la prochaine fois, j'allège." }
        guard let next else { return "Rien ne change pour la suite." }
        return "Rien ne change. \(capitalized(dayName(next, now: now))) : \(next.title)."
    }

    /// « aujourd'hui », « demain », « jeudi », « jeudi 12 déc. »
    static func dayName(_ s: PlannedSession, now: Date, calendar: Calendar = .current) -> String {
        guard let d = s.startDate else { return s.date }
        if calendar.isDate(d, inSameDayAs: now) { return "plus tard aujourd'hui" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(d, inSameDayAs: tomorrow) {
            return "demain"
        }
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
