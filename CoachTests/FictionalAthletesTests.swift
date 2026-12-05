// FictionalAthletesTests.swift — coach local (#165) : l'équipe de sportifs fictifs passe à chaque compilation.
// 1. L'équipe couvre toujours chaque paire de critères (elle reste représentative quand on la modifie).
// 2. Pour chaque sportif, le moteur crée un plan qui respecte les règles de sécurité.

import XCTest
@testable import Coach

final class FictionalAthletesTests: XCTestCase {
    private typealias Athlete = FictionalAthlete

    // MARK: Couverture

    func testTeamCoversEveryPairOfCriteria() {
        let values: [[String]] = [
            Athlete.Start.allCases.map(\.rawValue),
            Athlete.dayChoices.map(String.init),
            Athlete.minuteChoices.map(String.init),
            Athlete.Objective.allCases.map(\.rawValue),
            PlanIntensity.allCases.map(\.rawValue),
            Athlete.Disciplines.allCases.map(\.rawValue),
            Athlete.Constraint.allCases.map(\.rawValue),
        ]
        var covered = Set<String>()
        for athlete in Athlete.team {
            let c = athlete.criteria
            XCTAssertEqual(c.count, values.count)
            for (i, v) in c.enumerated() {
                XCTAssertTrue(values[i].contains(v), "\(athlete.name) : valeur inconnue \(v)")
            }
            for i in 0..<c.count {
                for j in (i + 1)..<c.count { covered.insert("\(i)=\(c[i])|\(j)=\(c[j])") }
            }
        }
        var missing: [String] = []
        for i in 0..<values.count {
            for j in (i + 1)..<values.count {
                for x in values[i] {
                    for y in values[j] where !covered.contains("\(i)=\(x)|\(j)=\(y)") { missing.append("\(x) + \(y)") }
                }
            }
        }
        XCTAssertEqual(missing, [], "paires de critères sans aucun sportif fictif")
        XCTAssertEqual(Set(Athlete.team.map(\.name)).count, Athlete.team.count, "noms uniques")
    }

    // MARK: Règles de sécurité, pour chaque sportif

    func testEveryAthleteGetsASafePlan() {
        for athlete in Athlete.team {
            XCTContext.runActivity(named: "\(athlete.name) — \(athlete.summary)") { _ in
                check(athlete)
            }
        }
    }

    private func check(_ athlete: Athlete) {
        let s = athlete.settings
        let profile = athlete.profile
        let who = athlete.name
        XCTAssertEqual(s.validationIssues(profile: profile, today: Athlete.today), [], "\(who) : réglages valides")

        let g: GeneratedPlan
        do {
            g = try PlanGenerator(settings: s, profile: profile, start: athlete.startingPoint).generate(today: Athlete.today)
        } catch {
            return XCTFail("\(who) : le moteur n'a pas créé de plan (\(error))")
        }
        PlanChecks.rules(g, settings: s, profile: profile)

        // Départ prudent : séance test si le niveau est inconnu, +10 % au plus sur un niveau connu.
        let first = g.weeks[0]
        if athlete.start == .unknown {
            XCTAssertTrue(first.sessions.contains(where: \.isTest), "\(who) : séance test la première semaine")
            XCTAssertLessThanOrEqual(first.runMinutes, 99, "\(who) : 90 min de course + 10 % au plus au départ")
        } else if let known = athlete.startingPoint.plausibleRunMinutes {
            XCTAssertLessThanOrEqual(Double(first.runMinutes), (known * 1.10).rounded(.up),
                                     "\(who) : pas de bond par rapport au volume connu")
        }

        // Hausse de course limitée (+10 %, +5 % en doux), rien après une semaine allégée ; semaine allégée plus légère.
        let maxRise = 1 + s.intensity.maxWeeklyIncrease
        var lastBuild: Int?
        var afterDeload = false
        var previous: GeneratedWeek?
        for week in g.weeks {
            defer { previous = week }
            guard week.week.phase != .taper, !week.isPartial else { continue }
            if week.week.isDeload {
                if let previous, !previous.isPartial, previous.runMinutes >= 40 {
                    XCTAssertLessThan(week.runMinutes, previous.runMinutes, "\(who) : semaine \(week.week.index + 1) allégée")
                }
                afterDeload = true
                continue
            }
            if let lastBuild {
                let limit = (Double(lastBuild) * (afterDeload ? 1.0 : maxRise)).rounded(.up)
                XCTAssertLessThanOrEqual(Double(week.runMinutes), limit,
                                         "\(who) : semaine \(week.week.index + 1), hausse de course trop forte")
            }
            lastBuild = week.runMinutes
            afterDeload = false
        }

        // Avant l'événement : rien de dur les derniers jours, repos la veille.
        if let event = s.objective.eventDate {
            for session in g.weeks.flatMap(\.sessions) {
                let left = Calendar.current.dateComponents([.day], from: session.date, to: event).day!
                XCTAssertGreaterThan(left, 1, "\(who) : repos la veille de l'événement")
                if left <= PlanGenerator.easyDaysBeforeEvent {
                    XCTAssertFalse(session.kind.countsAsHard, "\(who) : rien de dur juste avant l'événement")
                }
            }
        }

        // Genou à ménager : ni escaliers ni côtes.
        if profile.sparedZones.contains(.knee) {
            let kinds = Set(g.weeks.flatMap(\.sessions).map(\.kind))
            XCTAssertFalse(kinds.contains(.stairsEndurance) || kinds.contains(.hillsOrStairs), "\(who) : genou ménagé")
        }
    }
}
