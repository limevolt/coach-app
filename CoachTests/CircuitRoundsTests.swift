// CircuitRoundsTests.swift — #157 : sur le détail de séance, une ligne par tour quand le contenu change.
// Données fictives uniquement.

import XCTest
@testable import Coach

final class CircuitRoundsTests: XCTestCase {
    private let six = ["Rameur", "Relevés de jambes", "Squat sauté", "Gainage latéral", "Crochets au sac", "Hollow hold"]
        .map { Exercise(name: $0, durationSec: 40) }

    func testSummaryShowsThreeNamesAndTheRest() {
        let s = CircuitRounds.summary(six)
        XCTAssertEqual(s.names, "Rameur · Relevés de jambes · Squat sauté")
        XCTAssertEqual(s.more, 3)
        XCTAssertEqual(CircuitRounds.summary(Array(six.prefix(2))).more, 0)
    }

    func testVoiceOverReadsEveryExercise() {
        let spoken = CircuitRounds.spoken(round: 2, exercises: six, seconds: 600)
        XCTAssertTrue(spoken.hasPrefix("Tour 2, 10 min : Rameur"), spoken)
        XCTAssertTrue(spoken.hasSuffix("Hollow hold"), spoken)
    }

    // L'exemple de plan (captures, mode démo) a un circuit dont le contenu change : la fiche montre les tours.
    func testDemoCircuitVariesByRound() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/exemple-plan.json")
        guard let data = try? Data(contentsOf: url) else { throw XCTSkip("exemple-plan.json non lisible ici") }
        let plan = try JSONDecoder().decode(TrainingPlan.self, from: data)
        let circuit = try XCTUnwrap(plan.sessions.first { $0.title == "Circuit découverte" }?.circuit)
        XCTAssertTrue(circuit.variesByRound)
        XCTAssertEqual(circuit.exercises(round: 2)[1].name, "Fentes alternées")
    }
}
