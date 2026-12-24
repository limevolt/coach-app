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
            + LoadPlanner.brakeNotes + LoadPlanner.progressionNotes + Recovery.notes + IntervalPlanner.notes + CircuitPlanner.notes
            + [MartialCardio.note, RunTest.speedNote, DayOffPlanner.sportNote, DayOffPlanner.longRunNote]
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
        var facts = CoachFacts(loadRatio: 1.42, longestRunMinutes: 48.4, lastWeekRunMinutes: 95, lastSame: .init(rpe: 7),
                               testSeconds: 845)
        func values(_ note: String) -> [String]? { CoachWhy.explain(note: note, facts: facts)?.facts.map(\.value) }
        XCTAssertEqual(values(LoadPlanner.softNote), ["+42 %"])
        XCTAssertEqual(values(LoadPlanner.riskLightNote), [], "le risque ne vient pas de la charge seule")
        XCTAssertEqual(values(LoadPlanner.longestRunNote), ["48 min"])
        XCTAssertEqual(values(LoadPlanner.progressionUpNote), ["95 min", "48 min"])
        XCTAssertEqual(values(LoadPlanner.progressionDownNote), ["95 min"])
        XCTAssertEqual(values(RunTest.paceNote), ["14:05"])
        XCTAssertEqual(values(IntervalPlanner.upNote), ["effort 7/10"])
        facts.loadRatio = 0.8
        XCTAssertEqual(values(LoadPlanner.softNote), ["−20 %"])
        facts.lastSame = .init(rpe: nil)
        XCTAssertEqual(values(IntervalPlanner.sameNote), ["sans effort noté"])
        facts.lastSame = .init(rpe: 6, shortened: true)
        XCTAssertEqual(values(IntervalPlanner.downNote), ["raccourcie"])
        facts.lastSame = .init(rpe: 6, pain: true)
        XCTAssertEqual(values(IntervalPlanner.downNote), ["avec une douleur"])
    }

    /// La règle affichée dit la même chose que le moteur, seuil par seuil.
    func testIntervalRuleMatchesTheEngine() {
        func outcome(_ rpe: Int?, fraction: Double? = nil, pain: Bool = false) -> IntervalPlanner.Outcome {
            IntervalPlanner.outcome(IntervalResult(date: .now, family: .long, workMinutes: 15, rpe: rpe, doneFraction: fraction, anyPain: pain))
        }
        XCTAssertEqual(outcome(9), .success)
        XCTAssertEqual(outcome(10), .same)
        XCTAssertEqual(outcome(nil), .same)
        XCTAssertEqual(outcome(5, fraction: 0.5), .failure)
        XCTAssertEqual(outcome(5, pain: true), .failure)
        XCTAssertTrue(CoachWhy.intervalRule.contains("effort de 9 ou moins : un cran de plus"))
        XCTAssertTrue(CoachWhy.intervalRule.contains("Effort de 10, ou pas noté : pareil"))
    }

    /// Plafond de reprise : sans course depuis 30 jours, la raison n'est pas une sortie trop longue.
    func testLongestRunNoteWithoutRecentRun() {
        let restart = CoachWhy.explain(note: LoadPlanner.longestRunNote)
        let capped = CoachWhy.explain(note: LoadPlanner.longestRunNote, facts: CoachFacts(longestRunMinutes: 40))
        XCTAssertTrue(restart?.rule.contains("30 min au plus") ?? false)
        XCTAssertNotEqual(restart?.reason, capped?.reason)
    }

    func testShortLabelKeepsTheOtherChanges() {
        let note = "Raccourcie par le coach (plus longue que tes sorties récentes)"
        XCTAssertEqual(CoachWhy.short(note + " · Déplacée (prévue mardi)", note: note), "Raccourcie par le coach · Déplacée (prévue mardi)")
        XCTAssertEqual(CoachWhy.short("Déplacée (prévue mardi)", note: nil), "Déplacée (prévue mardi)")
    }

    // Une consigne de santé n'est jamais coupée : conseil de repos si on est malade, zone de la douleur.
    func testShortLabelKeepsHealthAdvice() throws {
        XCTAssertEqual(CoachWhy.short(Recovery.veryLowNote, note: Recovery.veryLowNote), CoachWhy.sickLabel)
        let why = try XCTUnwrap(CoachWhy.explain(note: Recovery.veryLowNote))
        XCTAssertTrue(why.reason.contains("malade, préfère le repos"))
        for note in ["Sans impact (douleur : genou)", "Allégée par le coach (gêne : mollet)"] {
            XCTAssertEqual(CoachWhy.short(note, note: note), note)
        }
    }
}
