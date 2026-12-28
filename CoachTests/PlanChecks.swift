// PlanChecks.swift — coach local (#43, #165) : règles de sécurité valables pour tout plan créé par le moteur.
// Partagées par les scénarios de `PlanGeneratorTests` et l'équipe de sportifs fictifs (`FictionalAthletesTests`).

import XCTest
@testable import Coach

enum PlanChecks {
    /// Règles valables pour tout plan généré.
    static func rules(_ g: GeneratedPlan, settings s: PlanSettings, profile: AthleteProfile,
                      file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(g.plan.validationErrors(), [], "plan au format valide", file: file, line: line)
        XCTAssertFalse(g.plan.sessions.isEmpty, file: file, line: line)

        // Jours à la suite, du premier lundi au dernier dimanche : règles d'enchaînement.
        var loads: [DayLoad] = []
        for week in g.weeks {
            for iso in 1...7 {
                let kinds = week.sessions.filter { $0.isoDay == iso }.map(\.kind)
                loads.append(DayLoad(week.sessions.filter { $0.isoDay == iso }))
                if !s.allowTwoSessionsPerDay {
                    XCTAssertLessThanOrEqual(kinds.count, 1, "une séance par jour", file: file, line: line)
                } else if kinds.count == 2 {
                    XCTAssertEqual(kinds[0].module, .run, file: file, line: line)
                    XCTAssertTrue(kinds[0].countsAsHard, "le renfo suit une course dure", file: file, line: line)
                    XCTAssertEqual(kinds[1].module, .strength, file: file, line: line)
                }
            }
            let used = Set(week.sessions.map(\.isoDay))
            XCTAssertLessThan(used.count, 7, "au moins un jour de repos complet", file: file, line: line)
            XCTAssertTrue(used.isSubset(of: s.effectiveTrainingDays), "seulement les jours possibles", file: file, line: line)

            for session in week.sessions {
                if session.kind == .longRunEasy || session.kind == .longRunProgressive {
                    XCTAssertLessThanOrEqual(session.minutes, s.defaultLongRunMinutes, file: file, line: line)
                } else if session.kind != .martialCrossClass {
                    XCTAssertLessThanOrEqual(session.minutes, s.sessionMinutes, "durée d'une séance respectée", file: file, line: line)
                }
                if session.kind == .martialCrossSolo && !profile.homeEquipment.contains(.punchingBag) {
                    XCTAssertTrue(s.gymDays.contains(session.isoDay), "martial cross seul à la salle", file: file, line: line)
                }
                if let event = s.objective.eventDate {
                    XCTAssertLessThan(session.date, event, "avant l'événement", file: file, line: line)
                }
            }
        }
        let intensity = s.intensity
        if intensity.hardPairsPerWeek == 0 {
            XCTAssertEqual(PlanRules.violations(loads), [], "jamais deux jours durs d'affilée, rien pour les jambes la veille d'une séance clé",
                           file: file, line: line)
        } else {
            // Soutenu / Intense (#57) : paires de jours durs comptées semaine par semaine (avec le dimanche d'avant).
            for w in 0..<g.weeks.count {
                let window = (w == 0 ? [DayLoad.rest] : [loads[w * 7 - 1]]) + Array(loads[(w * 7)..<(w * 7 + 7)])
                XCTAssertEqual(PlanRules.violations(window, hardPairs: intensity.hardPairsPerWeek,
                                                    legsPairAllowed: intensity.legsPairAllowed), [],
                               "semaine \(w + 1) : paires de jours durs permises seulement", file: file, line: line)
            }
        }
        for i in 0..<max(0, loads.count - 2) {
            XCTAssertFalse(loads[i].hard && loads[i + 1].hard && loads[i + 2].hard, "jamais trois jours durs de suite",
                           file: file, line: line)
        }

        // Le contenu tient dans la durée prévue (parties chronométrées).
        let minutesById = Dictionary(uniqueKeysWithValues: zip(g.plan.sessions.map(\.id),
                                                               g.weeks.flatMap(\.sessions).map(\.minutes)))
        let tapering = Set(zip(g.plan.sessions.map(\.id), g.weeks.flatMap { w in w.sessions.map { _ in w.week.tapers } })
            .filter(\.1).map(\.0))
        for session in g.plan.sessions {
            let limit = (minutesById[session.id] ?? 0) * 60
            if let run = session.run {
                XCTAssertLessThanOrEqual(Self.timedSeconds(run), limit, "\(session.title) tient dans sa durée", file: file, line: line)
            }
            if let circuit = session.circuit, session.title != SessionKind.martialCrossClass.label {
                // Affûtage : 3 min de plus au plus, plutôt qu'un tour entier en moins (`SessionBuilder`).
                let extra = tapering.contains(session.id) ? 180 : 0
                XCTAssertLessThanOrEqual(circuit.totalSeconds, limit + extra, "martial cross dans sa durée", file: file, line: line)
            }
        }
    }

    static func timedSeconds(_ run: RunWorkout) -> Int {
        func sec(_ step: RunStep?) -> Double {
            guard let step, step.goal.type == "time", let v = step.goal.value else { return 0 }
            return step.goal.unit == "s" ? v : v * 60
        }
        let blocks = run.blocks.reduce(0.0) { $0 + Double($1.iterations) * $1.steps.reduce(0.0) { $0 + sec($1) } }
        return Int((sec(run.warmup) + blocks + sec(run.cooldown)).rounded())
    }
}

extension DayLoad {
    init(_ sessions: [GeneratedSession]) {
        self.init(sessions.map(\.kind))
        hard = sessions.contains(where: \.countsAsHard)
    }
}
