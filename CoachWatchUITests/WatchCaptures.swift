// WatchCaptures.swift — captures automatiques de l'app Apple Watch
// Lancé par le build GitHub « Captures », avec le plan de démo (séances simulées, sans Santé).

import XCTest

final class WatchCaptures: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    /// Effort qui vise une zone du cœur : dans la zone, sans fin fixée (avec « Suivant »), puis trop bas.
    @MainActor
    func testCapturesZone() {
        let cases: [(name: String, goal: [String: Any], zone: Int, times: Int, wait: TimeInterval)] = [
            ("30-zone-course", ["type": "time", "value": 25, "unit": "min"], 1, 1, 8),
            ("31-zone-libre", ["type": "open"], 4, 4, 5),
            ("32-zone-trop-bas", ["type": "time", "value": 14, "unit": "min"], 4, 4, 140),
        ]
        for c in cases {
            let app = launchDemo(plan: DemoPlan.json { sessions in
                sessions[0]["run"] = ["location": "outdoor", "blocks": [["iterations": c.times, "steps": [
                    ["purpose": "work", "goal": c.goal, "alert": ["type": "hrZone", "zone": c.zone]],
                    ["purpose": "recovery", "goal": ["type": "time", "value": 90, "unit": "s"]],
                ]]]] as [String: Any]
            }, arguments: ["-coachLeadsRuns"])
            guard tap("Commencer", in: app, timeout: 30), tap("Commencer", in: app) else { note("\(c.name) : départ absent"); continue }
            _ = tap("C'est parti", in: app, timeout: 6)
            shot(c.name, settle: c.wait)
        }
    }

    @MainActor
    func testCaptures() {
        // 1. Accueil : seulement la séance du jour (course)
        var app = launchDemo(plan: DemoPlan.json())
        _ = button("Commencer", in: app).waitForExistence(timeout: 30)
        shot("01-accueil")

        // 1 bis. Accueil un jour de repos (renfo hier, fractionné demain)
        app = launchDemo(plan: DemoPlan.json(firstOffset: -2))
        _ = app.staticTexts["Repos aujourd'hui"].waitForExistence(timeout: 30)
        shot("02-accueil-repos")

        // 2. Renfo du jour : « Commencer » → « Prêt ? » 5 s → série en cours → repos
        app = launchDemo(plan: DemoPlan.json(firstOffset: -1))
        if tap("Commencer", in: app, timeout: 30) {
            shot("04a-depart-pret", settle: 0.5)
            shot("04-renfo-serie", settle: 6.0)
            // Page de commandes (pause, passer, +30 s, terminer) : glisser vers la droite
            app.swipeRight()
            shot("05-renfo-commandes")
            app.swipeLeft()
            if tap("Série faite", in: app) {
                shot("06-renfo-repos")
            }
            app.swipeRight()
            if tap("Terminer", in: app) {
                // La question d'arrêt : son bouton est le seul qu'on puisse toucher.
                Thread.sleep(forTimeInterval: 1)
                let ends = app.buttons.matching(NSPredicate(format: "label == 'Terminer'")).allElementsBoundByIndex
                ends.last(where: \.isHittable)?.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                shot("12-fin", settle: 1)
                shot("13-ressenti", settle: 2)
            }
        }

        // 3. Circuit du jour : « Commencer » → en cours
        app = launchDemo(plan: DemoPlan.json(firstOffset: -5))
        if tap("Commencer", in: app, timeout: 30) {
            shot("08-circuit-en-cours", settle: 13.0)
        }

        // 3 bis. Course menée par Coach (#244, essai) : départ, échauffement, fraction, totaux, pause
        app = launchDemo(plan: DemoPlan.json(firstOffset: -3), arguments: ["-coachLeadsRuns"])
        if tap("Commencer", in: app, timeout: 30) {
            shot("20-course-prete", settle: 1)
            if tap("Commencer", in: app) {
                shot("21-course-echauffement", settle: 14)
                app.swipeRight()
                _ = tap("Passer", in: app)
                shot("21b-course-quand-tu-veux", settle: 3)
                _ = tap("C'est parti", in: app)
                shot("22-course-fraction", settle: 18)
                app.swipeUp()
                shot("23-course-totaux", settle: 1)
                app.swipeDown()
                app.swipeRight()
                _ = tap("Pause", in: app)
                app.swipeLeft()
                shot("24-course-pause", settle: 1)
            }
        }
        // 3 ter. Question du coach (#290)
        app = launchDemo(plan: DemoPlan.json(), arguments: ["-coachAsk"])
        _ = button("Jeudi", in: app).waitForExistence(timeout: 30)
        shot("25-question")
        if tap("Jeudi", in: app) { shot("26-apres-question", settle: 1) }

        // 4. Accueil quand la séance du jour est faite : « Fait »
        app = launchDemo(plan: DemoPlan.json(), done: [DemoPlan.sessionIds[0]])
        _ = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Séance du jour faite'")).firstMatch.waitForExistence(timeout: 30)
        shot("11-accueil-fait")

        // 5. Aucune séance
        app = launchDemo(plan: nil)
        Thread.sleep(forTimeInterval: 2)
        shot("10-accueil-vide")
    }
}
