// GeneratedSessionProtectionTests.swift — une séance générée à la demande n'est jamais changée par le coach (#235).
// Données fictives.

import XCTest
@testable import Coach

@MainActor
final class GeneratedSessionProtectionTests: XCTestCase {
    private func step(_ value: Double, zone: Int?, purpose: String = "work", unit: String = "min") -> RunStep {
        RunStep(purpose: purpose, goal: StepGoal(type: "time", value: value, unit: unit),
                alert: zone.map { StepAlert(type: "hrZone", zone: $0) })
    }

    /// « Côtes ou escaliers » générée : échauffement, 4 × 60 s de montée, retour au calme.
    private func generatedStairs() -> PlannedSession {
        PlannedSession(id: SessionGenerator.idPrefix + "2030-03-06-abc123", date: "2030-03-06", type: .run,
                       title: "Côtes ou escaliers",
                       run: RunWorkout(warmup: step(10, zone: 2),
                                       blocks: [RunBlock(iterations: 4, steps: [
                                           step(60, zone: 4, unit: "s"),
                                           step(90, zone: nil, purpose: "recovery", unit: "s")])],
                                       cooldown: step(5, zone: nil)))
    }

    private func planned(_ id: String) -> PlannedSession {
        PlannedSession(id: id, date: "2030-03-07", type: .run, title: "Footing",
                       run: RunWorkout(blocks: [RunBlock(iterations: 1, steps: [step(40, zone: 2)])]))
    }

    private func plan(_ sessions: [PlannedSession]) -> TrainingPlan {
        TrainingPlan(schemaVersion: 1, planId: "demo", version: 1, title: "Plan de démo", notes: nil, goals: nil,
                     sessions: sessions)
    }

    func testCoachMayNotChangeGeneratedSession() {
        XCTAssertFalse(PlanStore.coachMayChange(generatedStairs()))
        XCTAssertTrue(PlanStore.coachMayChange(planned("p1")))
    }

    /// Une règle de charge allège tout : la séance générée garde ses répétitions, la séance du plan est allégée.
    func testLighteningKeepsGeneratedRepetitions() {
        let before = plan([generatedStairs(), planned("p1")])
        var after = before
        after.sessions = after.sessions.map { $0.lightened(note: "Allégée par le coach (semaine chargée)") }
        XCTAssertEqual(after.sessions[0].run?.blocks.first?.iterations, 1, "allègement : une seule étape")

        let kept = PlanStore.keepingGenerated(after, from: before)
        XCTAssertEqual(kept.sessions[0], generatedStairs())
        XCTAssertEqual(kept.sessions[0].run?.blocks.first?.iterations, 4)
        XCTAssertNil(kept.sessions[0].coachNote)
        XCTAssertEqual(kept.sessions[1], after.sessions[1], "les séances du plan restent adaptables")
    }

    /// Une décision qui retirerait ou déplacerait la séance générée est annulée.
    func testRemovedOrMovedGeneratedSessionComesBack() {
        let before = plan([generatedStairs(), planned("p1")])
        let removed = PlanStore.keepingGenerated(plan([planned("p1")]), from: before)
        XCTAssertTrue(removed.sessions.contains(generatedStairs()))

        var moved = before
        moved.sessions[0].date = "2030-03-08"
        XCTAssertEqual(PlanStore.keepingGenerated(moved, from: before).sessions[0].date, "2030-03-06")
    }

    /// La séance que l'utilisateur remplace lui-même (« Séance principale du jour ») suit son choix.
    func testUserReplacementIsAllowed() {
        let before = plan([generatedStairs(), planned("p1")])
        let after = plan([planned("p1")])
        let kept = PlanStore.keepingGenerated(after, from: before, except: generatedStairs().id)
        XCTAssertEqual(kept.sessions, after.sessions)
    }
}
