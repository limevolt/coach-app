// CoachWhyTests.swift — « Pourquoi ? » (#170) : chaque changement du coach a son explication, avec les vrais chiffres.
// Données fictives uniquement.

import XCTest
@testable import Coach

final class CoachWhyTests: XCTestCase {
    /// Toutes les notes que le moteur peut poser. Une nouvelle note sans explication : l'ajouter dans `CoachWhy`.
    private var notes: [String] {
        [LoadPlanner.softNote, LoadPlanner.softRiskNote, LoadPlanner.riskLightNote, LoadPlanner.heavyWeekNote,
         LoadPlanner.riskVolumeNote, LoadPlanner.longestRunNote, FeedbackPlanner.tiredNote, RunTest.note, RunTest.paceNote,
         ReplacementPlanner.longRunReplacedNote("vélo"), "Allégée par le coach (squash la veille)",
         "Allégée par le coach (vélo plus tôt)", ReplacementPlanner.movedPrefix + " (squash mardi)",
         "Allégée par le coach (douleur signalée)", "Sans impact (douleur : genou)", "Allégée par le coach (gêne : genou)",
         "Remplacée par le coach (genou : deuxième alerte)", "Allégée par le coach (deux séances trop dures)",
         "Sans progression (deux séances trop dures)", "Sans progression (séance raccourcie)"]
            + LoadPlanner.brakeNotes + LoadPlanner.progressionNotes + Recovery.notes + IntervalPlanner.notes
    }

    func testEveryNoteIsExplained() {
        for note in notes {
            let why = CoachWhy.explain(note: note)
            XCTAssertNotNil(why, note)
            XCTAssertEqual(why?.facts, [], "sans chiffres : aucune ligne inventée (\(note))")
        }
        XCTAssertNil(CoachWhy.explain(note: "Note inconnue"))
    }

    func testFactsUseTheRealNumbers() {
        var facts = CoachFacts(loadRatio: 1.42, longestRunMinutes: 48.4, lastSame: ("Intervalles 5 × 3 min", 7), testSeconds: 845)
        XCTAssertEqual(CoachWhy.explain(note: LoadPlanner.softNote, facts: facts)?.facts.map(\.value), ["+42 %"])
        XCTAssertEqual(CoachWhy.explain(note: LoadPlanner.longestRunNote, facts: facts)?.facts.map(\.value), ["48 min"])
        XCTAssertEqual(CoachWhy.explain(note: IntervalPlanner.upNote, facts: facts)?.facts,
                       [.init(label: "Dernière fois : Intervalles 5 × 3 min", value: "effort 7/10")])
        XCTAssertEqual(CoachWhy.explain(note: RunTest.paceNote, facts: facts)?.facts.map(\.value), ["14:05"])
        facts.loadRatio = 0.8
        XCTAssertEqual(CoachWhy.explain(note: LoadPlanner.progressionDownNote, facts: facts)?.facts.map(\.value), ["−20 %"])
        facts.lastSame = ("Côtes", nil)
        XCTAssertEqual(CoachWhy.explain(note: IntervalPlanner.sameNote, facts: facts)?.facts.map(\.value), ["sans ressenti"])
    }
}
