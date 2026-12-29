// AthleteLifeTests.swift — coach local (#165, lot 2) : l'équipe de sportifs fictifs vit ses plans à chaque compilation.
// Chaque sportif suit 12 semaines avec le vrai coach, puis le même plan sans ses ajustements. On vérifie :
// 1. la sécurité, chaque jour (rien d'ajouté, rien après une douleur, durées, jour de repos, jours durs) ;
// 2. que le coach ne coûte pas de progrès par rapport au plan suivi tel quel, en vitesse comme en force.
// Le rapport complet est imprimé (lignes « BANC| ») et joint au résultat du test.
// Le corps des sportifs est inventé (`AthleteLife`) : les chiffres comparent deux versions du coach, rien d'autre.

import XCTest
@testable import Coach

@MainActor
final class AthleteLifeTests: XCTestCase {
    private static let weeks = 12

    func testTeamLivesItsPlans() async throws {
        var report: [String] = []
        var coachedSpeed: [Double] = [], planSpeed: [Double] = [], coachedStrength: [Double] = [], planStrength: [Double] = []
        for (i, athlete) in FictionalAthlete.team.enumerated() {
            let life = Life.allCases[i % Life.allCases.count]
            let coached = try await AthleteLife.live(athlete, life, coached: true, weeks: Self.weeks)
            let alone = try await AthleteLife.live(athlete, life, coached: false, weeks: Self.weeks)
            report += lines(coached, alone)
            checkSafety(coached)
            if life.isMotivated {
                // La moyenne ne doit pas cacher un sportif bloqué.
                XCTAssertGreaterThan(coached.speedGain, alone.speedGain - 0.02, "\(athlete.name) : freiné par le coach")
                coachedSpeed.append(coached.speedGain)
                planSpeed.append(alone.speedGain)
                if athlete.disciplines == .runStrength || athlete.disciplines == .all {
                    coachedStrength.append(coached.strength)
                    planStrength.append(alone.strength)
                }
            }
        }
        func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(max(1, v.count)) }
        report.append(String(format: "Motivés : 3 km %+.2f %% avec le coach, %+.2f %% plan seul ; force %+.2f %% et %+.2f %%",
                             mean(coachedSpeed) * 100, mean(planSpeed) * 100,
                             (mean(coachedStrength) - 1) * 100, (mean(planStrength) - 1) * 100))
        print(report.map { "BANC| " + $0 }.joined(separator: "\n"))
        let file = XCTAttachment(string: report.joined(separator: "\n"))
        file.name = "Banc des sportifs fictifs"
        file.lifetime = .keepAlways
        add(file)

        XCTAssertFalse(coachedSpeed.isEmpty)
        XCTAssertFalse(coachedStrength.isEmpty)
        // Un sportif sans accroc ne perd presque rien à suivre le coach. Marge de 0,25 point : le plan seul ignore le
        // risque de blessure, la fatigue et les séances test (la limite de + 10 % sur la plus longue sortie vaut des deux côtés).
        // Ne pas élargir cette marge sans en parler dans #168.
        XCTAssertGreaterThanOrEqual(mean(coachedSpeed), mean(planSpeed) - 0.0025, "le coach fait perdre de la vitesse")
        XCTAssertGreaterThanOrEqual(mean(coachedStrength), mean(planStrength), "le coach fait perdre de la force")
    }

    /// Garde-fous allégés (#168) : le coach pousse davantage, sans jamais enfreindre les règles qui restent.
    func testGardeFousAllegesPoussentPlusEtRestentSurs() async throws {
        let normal = FictionalAthlete(name: "Alex", summary: "", start: .mid, days: 5, minutes: 60, objective: .farEvent,
                                      intensity: .firm, disciplines: .runStrength, constraint: .none)
        var light = normal
        light.lightGuards = true
        let a = try await AthleteLife.live(normal, .steady, coached: true, weeks: Self.weeks)
        let b = try await AthleteLife.live(light, .steady, coached: true, weeks: Self.weeks)
        checkSafety(b)
        XCTAssertGreaterThan(b.speedGain, a.speedGain)
        XCTAssertGreaterThanOrEqual(b.strength, a.strength - 0.005)
    }

    // MARK: Sécurité

    private func checkSafety(_ r: LifeResult) {
        let who = "\(r.athlete.name) (\(r.life.rawValue))"
        XCTAssertEqual(r.problems, [], who)
        XCTAssertFalse(r.done.isEmpty, "\(who) : aucune séance faite")
        let cal = Calendar.current
        let hardDays = Set(r.done.filter(\.isHard).map { cal.startOfDay(for: $0.date) })
        for day in hardDays {
            let next = (1...2).compactMap { cal.date(byAdding: .day, value: $0, to: day) }
            XCTAssertFalse(next.allSatisfy(hardDays.contains), "\(who) : trois jours durs de suite à partir du \(Day.key(day))")
        }
        for week in 0..<r.weeks {
            let days = Set(r.done.filter { LifeResult.index($0.date) == week }.map { Day.key($0.date) })
            XCTAssertLessThan(days.count, 7, "\(who) : aucun jour de repos en semaine \(week + 1)")
        }
        // Le test 3 km a sa propre durée (échauffement, 3 km, retour au calme).
        for s in r.done where s.isRun && s.title != RunTest.title {
            XCTAssertLessThanOrEqual(s.minutes, s.limit + 5, "\(who) : « \(s.title) » dépasse la durée réglée")
        }
    }

    // MARK: Rapport

    private func lines(_ c: LifeResult, _ p: LifeResult) -> [String] {
        func list(_ r: LifeResult, _ value: @escaping (LivedSession) -> Double) -> String {
            (0..<r.weeks).map { w in "\(Int(r.week(w) { $0.isRun ? value($0) : 0 }))" }.joined(separator: " ")
        }
        let a = c.athlete
        return [
            String(format: "%@ (%@, %@, %d j, %d min, %@, %@) : 3 km %+.1f %% (plan seul %+.1f %%), force %+.1f %% (%+.1f %%), %d cran(s), %d séance(s) ratée(s)",
                   a.name, c.life.rawValue, a.start.rawValue, a.days, a.minutes, a.intensity.rawValue, a.disciplines.rawValue,
                   c.speedGain * 100, p.speedGain * 100, (c.strength - 1) * 100, (p.strength - 1) * 100, c.strengthRises, c.missed),
            "   course avec le coach : \(list(c) { $0.minutes }) min ; dur : \(list(c) { $0.hardMinutes })",
            "   course plan seul     : \(list(p) { $0.minutes }) min ; dur : \(list(p) { $0.hardMinutes })",
            "   " + c.notes.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { "\($0.value) × \($0.key)" }.joined(separator: " ; "),
        ] + c.problems.map { "   !! " + $0 }
    }
}
