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

    // Relecture : tours identiques = une grille, avec le contenu du tour 1 (pas l'atelier de base).
    func testSingleGridUsesFirstRoundContent() {
        var squat = Exercise(name: "Squat", durationSec: 40)
        squat.perRound = [Exercise(name: "Pompes")]
        let same = CircuitWorkout(rounds: 3, workSec: 40, restSec: 20, roundRestSec: nil, prepareSec: nil, exercises: [squat])
        XCTAssertEqual(CircuitRounds.singleGrid(same)?.map(\.name), ["Pompes"])
        XCTAssertNil(CircuitRounds.singleGrid(same)?.first?.perRound)

        var varied = squat
        varied.perRound = [Exercise(name: "Squat"), Exercise(name: "Pompes")]
        XCTAssertNil(CircuitRounds.singleGrid(CircuitWorkout(rounds: 3, workSec: 40, restSec: 20, roundRestSec: nil,
                                                             prepareSec: nil, exercises: [varied])),
                     "contenu différent : une ligne par tour")
    }

    // Durées différentes selon le tour : l'en-tête ne donne plus la durée « d'un tour ».
    func testRoundLineDropsTheDurationWhenRoundsDiffer() {
        var e = Exercise(name: "Squat", durationSec: 40)
        let same = CircuitWorkout(rounds: 2, workSec: 40, restSec: 20, roundRestSec: nil, prepareSec: nil, exercises: [e, e])
        XCTAssertTrue(SessionDetailView.roundLine(same).hasPrefix("1 tour = 2 exercices · "))
        e.perRound = [Exercise(name: "Squat"), Exercise(name: "Pompes", durationSec: 60)]
        let varied = CircuitWorkout(rounds: 2, workSec: 40, restSec: 20, roundRestSec: nil, prepareSec: nil, exercises: [e, e])
        XCTAssertEqual(SessionDetailView.roundLine(varied), "1 tour = 2 exercices")
    }

    // CodeRabbit : mêmes noms, autres durées selon le tour = une ligne par tour (la durée n'est plus dans l'en-tête).
    func testSameNamesOtherDurationsGetOneRowPerRound() {
        var plank = Exercise(name: "Gainage", durationSec: 20)
        plank.perRound = [Exercise(name: "Gainage", durationSec: 20), Exercise(name: "Gainage", durationSec: 40)]
        let c = CircuitWorkout(rounds: 2, workSec: 20, restSec: 10, roundRestSec: nil, prepareSec: nil, exercises: [plank])
        XCTAssertNil(CircuitRounds.singleGrid(c))
        XCTAssertEqual(SessionDetailView.roundLine(c), "1 tour = 1 exercice")
    }
}
