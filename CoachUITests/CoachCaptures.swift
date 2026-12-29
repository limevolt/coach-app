// CoachCaptures.swift — captures automatiques de l'app iPhone + audit d'accessibilité d'Apple
// Lancé par le build GitHub « Captures ». Ne teste pas le comportement : photographie les écrans
// clés avec le plan de démo, pour la relecture design (voir DESIGN.md).

import XCTest

final class CoachCaptures: XCTestCase {

    override func setUp() {
        continueAfterFailure = true
    }

    /// « AAAA-MM-JJ » des dates du plan de démo.
    static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// #82 : escaliers choisis dans « Adapter » pendant une alerte douleur.
    @MainActor
    func testCapturesEscaliersDouleur() {
        let app = launchDemo(plan: DemoPlan.json(firstOffset: -2), done: Array(DemoPlan.sessionIds.prefix(2)), pain: "knee")
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        app.swipeUp()   // le conseil douleur pousse « À venir » sous l'écran
        guard openSession("Fractionné", in: app), tapAdapt(in: app), tap("Escaliers", in: app) else {
            return note("Alerte douleur : « Adapter » › « Escaliers » introuvable")
        }
        shot("61a-adapter-escaliers-douleur")
        audit("Adapter — escaliers et douleur", app)
    }

    /// « Aujourd'hui » et la conversation avec le coach (#286).
    @MainActor
    func testCapturesAccueil() {
        var app = launchDemo(plan: DemoPlan.json())
        _ = app.buttons["bulle-coach"].waitForExistence(timeout: 30)
        shot("160-aujourdhui-course", settle: 2)
        audit("Aujourd'hui, à faire", app)
        _ = tap("Détail de la séance", in: app)
        shot("161-aujourdhui-detail", settle: 1)
        back(app)
        Thread.sleep(forTimeInterval: 1)
        app.buttons["bulle-coach"].tap()
        shot("162-conversation")
        audit("Conversation", app)
        _ = tap("Autre chose", in: app)
        _ = app.buttons["reponse-Changer une séance"].waitForExistence(timeout: 5)
        _ = tap("Changer une séance", in: app)
        shot("163-conversation-seances", settle: 1.5)
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reponse-' AND label CONTAINS ' : '")).element(boundBy: 1).tap()
        _ = app.buttons["reponse-Le jour"].waitForExistence(timeout: 5)
        app.buttons["reponse-Le jour"].tap()
        Thread.sleep(forTimeInterval: 1.5)
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reponse-'")).firstMatch.tap()
        shot("164-conversation-fait", settle: 2)
        if app.buttons["reponse-Oui"].exists { app.buttons["reponse-Oui"].tap(); shot("165-conversation-confirme", settle: 2) }
        // Échanger deux jours : la liste, puis ce que le coach a fait.
        if tap("Changer une séance", in: app) || (tap("Autre chose", in: app) && tap("Changer une séance", in: app)) {
            Thread.sleep(forTimeInterval: 1.5)
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reponse-' AND label CONTAINS ' : '")).firstMatch.tap()
            if app.buttons["reponse-Échanger avec un autre jour"].waitForExistence(timeout: 5) {
                shot("164b-conversation-changer")
                app.buttons["reponse-Échanger avec un autre jour"].tap()
                shot("164c-conversation-echanger", settle: 1.5)
                app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'reponse-' AND label CONTAINS ' : '")).firstMatch.tap()
                shot("164d-conversation-echange", settle: 2)
                if app.buttons["reponse-Oui"].exists { app.buttons["reponse-Oui"].tap(); shot("164e-conversation-echange-confirme", settle: 2) }
            } else { note("« Échanger avec un autre jour » introuvable") }
        } else { note("« Changer une séance » introuvable après un changement") }
        // Depuis le message lui-même, puis tout revient comme avant (#286).
        if app.buttons["annuler-message"].firstMatch.waitForExistence(timeout: 4) {
            app.buttons["annuler-message"].firstMatch.tap()
            shot("165b-conversation-annule", settle: 2)
        } else { note("« Annuler » absent sous le message (#286)") }
        _ = tap("Fermer la conversation", in: app)
        shot("166-annuler", settle: 1)
        if tap("Réglages", in: app) { shot("167-reglages", settle: 1.5); app.navigationBars.buttons.firstMatch.tap() }

        // Repos, hier un renfo ; puis fait, avec la question du coach ; puis en grand texte.
        app = launchDemo(plan: DemoPlan.json(firstOffset: -2), done: ["demo-s1", "demo-s2"])
        shot("168-repos", settle: 3)
        audit("Aujourd'hui, repos", app)
        app.buttons["bulle-coach"].tap()
        if app.buttons["reponse-Pourquoi ?"].waitForExistence(timeout: 5) { app.buttons["reponse-Pourquoi ?"].tap(); shot("169-repos-pourquoi") }
        app = launchDemo(plan: DemoPlan.json(), done: ["demo-s1"], activities: ["0:running:43:139:km7.2:demo-s1"],
                         arguments: ["-coachTalks"])
        shot("170-faite", settle: 3)
        audit("Aujourd'hui, faite", app)
        app.buttons["bulle-coach"].tap()
        if app.buttons["reponse-Facile"].waitForExistence(timeout: 5) { app.buttons["reponse-Facile"].tap(); shot("171-ressenti", settle: 2) }
        else { note("Question « C'était comment ? » absente (#286)") }
        // Repos avec la prochaine séance posée en bas de la carte.
        app = launchDemo(plan: DemoPlan.json(firstOffset: -2), done: ["demo-s1"])
        shot("168b-repos-prochaine", settle: 3)
        app = launchDemo(plan: nil)
        shot("172-sans-plan", settle: 2)
        app = launchDemo(plan: DemoPlan.json(), arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        shot("173-xl-aujourdhui", settle: 2)
        app.swipeUp()
        shot("174-xl-aujourdhui-bas")
        app.buttons["bulle-coach"].tap()
        shot("175-xl-conversation")
    }

    /// Gestes et courses officielles (#177, #286, #289) : glisser d'une semaine à l'autre, revenir depuis le bord gauche,
    /// jour de course et veille de course.
    @MainActor
    func testCapturesGestes() {
        var app = launchDemo(plan: DemoPlan.json(firstOffset: -2, races: [(0, 10, false)]), done: ["demo-s1", "demo-s2"])
        shot("180-jour-de-course", settle: 3)
        audit("Jour de course", app)
        app = launchDemo(plan: DemoPlan.json(firstOffset: -2, races: [(1, 10, true), (9, 21.1, false)]), done: ["demo-s1", "demo-s2"])
        shot("181-veille-de-course", settle: 3)
        // Les semaines glissent sous le titre, dans les deux sens.
        let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Semaine '")).firstMatch
        let before = title.label
        func slide(from: CGFloat, to: CGFloat, y: CGFloat) {
            app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: y)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: y)))
            Thread.sleep(forTimeInterval: 1)
        }
        slide(from: 0.85, to: 0.15, y: 0.17)
        shot("182-semaine-suivante")
        if title.label == before { note("Glisser vers la semaine suivante ne change rien : \(before)") }
        slide(from: 0.15, to: 0.85, y: 0.17)
        shot("183-semaine-revenue")
        if title.label != before { note("Glisser vers la semaine d'avant ne revient pas : \(title.label)") }
        // Réglages : une page, puis une page dans la page ; deux retours depuis le bord.
        app.buttons["reglages"].firstMatch.tap()
        shot("184-reglages", settle: 1)
        // Deux pages l'une dans l'autre (sauvegarde), puis trois retours depuis le bord.
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sauvegarde'")).firstMatch
        if row.waitForExistence(timeout: 3) {
            row.tap()
            shot("185-reglages-page", settle: 1)
            app.buttons["enregistrer-sauvegarde"].firstMatch.tap()
            shot("185b-reglages-page-page", settle: 1)
            slide(from: 0.005, to: 0.8, y: 0.5)
            if !app.buttons["enregistrer-sauvegarde"].firstMatch.exists { note("Retour depuis le bord impossible dans la page de sauvegarde") }
            slide(from: 0.005, to: 0.8, y: 0.5)
        }
        if !row.waitForExistence(timeout: 3) { note("Retour depuis le bord impossible dans une page des Réglages") }
        slide(from: 0.005, to: 0.8, y: 0.5)
        if !app.buttons["bulle-coach"].waitForExistence(timeout: 3) || row.exists { note("Retour depuis le bord impossible dans les Réglages") }
        shot("186-accueil-revenu")
        app.buttons["onglet-Plan"].tap()
        shot("187-plan-courses", settle: 1.5)
        audit("Plan avec courses", app)
    }

    /// L'onglet Plan (#287) : le chemin, une semaine ouverte, une semaine passée, « Ton plan », l'objectif.
    @MainActor
    func testCapturesPlan() {
        var app = launchDemo(plan: nil, arguments: ["-coachPlan"])
        app.buttons["onglet-Plan"].tap()
        shot("200-plan-chemin", settle: 2.5)
        audit("Plan, chemin", app)
        for (week, name) in [(5, "201-semaine-en-cours"), (6, "202-semaine-a-venir"), (2, "203-semaine-passee"), (1, "204-semaine-parfaite")] {
            guard app.buttons["semaine-\(week)"].waitForExistence(timeout: 5) else { note("Semaine \(week) introuvable"); continue }
            app.buttons["semaine-\(week)"].tap()
            shot(name, settle: 1.5)
            audit(name, app)
            if week == 6, tap("Modifier avec le coach", in: app) {
                shot("205-semaine-modifier", settle: 1.5)
                _ = tap("Fermer la conversation", in: app)
            }
            backToPath(app)
        }
        app.buttons["modifier-le-plan"].tap()
        shot("206-ton-plan", settle: 1.5)
        audit("Ton plan", app)
        _ = tap("Mes jours", in: app)
        shot("207-tes-jours", settle: 1.5)
        audit("Tes jours", app)
        _ = tap("Dimanche", in: app, timeout: 3)
        pickLevel("Calme", in: app)
        shot("208-tes-jours-calme", settle: 1)
        _ = tap("Appliquer", in: app)
        shot("209-ton-plan-fait", settle: 3)
        if app.buttons["annuler-message"].firstMatch.waitForExistence(timeout: 4) {
            app.buttons["annuler-message"].firstMatch.tap()
            shot("209b-ton-plan-annule", settle: 3)
        } else { note("« Annuler » absent après un changement du plan (#286)") }
        _ = tap("C'est tout", in: app)
        app.buttons["objectif-du-plan"].firstMatch.tap()
        shot("210-objectif", settle: 1.5)
        app.swipeUp()
        shot("211-objectif-relief")
        app = launchDemo(plan: DemoPlan.json())
        app.buttons["onglet-Plan"].tap()
        shot("212-plan-importe", settle: 2)
        // Bloc course (#293) : la proposition, l'autre choix, le oui, le chemin, puis en parler.
        app = launchDemo(plan: nil, arguments: ["-coachPlan", "-coachTalks", "-raceFocus"])
        app.buttons["bulle-coach"].firstMatch.tap()
        // Le ressenti d'abord, le bloc ensuite.
        _ = tap("Facile", in: app, timeout: 5)
        _ = app.buttons["reponse-On y va"].waitForExistence(timeout: 8)
        shot("216-bloc-propose", settle: 2)
        audit("Bloc course proposé", app)
        _ = tap("Garder mes 2 renfos", in: app)
        shot("217-bloc-autre-choix", settle: 2)
        _ = tap("Plutôt un renfo", in: app)
        Thread.sleep(forTimeInterval: 1.5)
        _ = tap("On y va", in: app)
        shot("218-bloc-parti", settle: 2)
        _ = tap("Fermer la conversation", in: app)
        _ = tap("Continuer", in: app, timeout: 4)
        app.buttons["onglet-Plan"].tap()
        shot("219-bloc-chemin", settle: 2.5)
        if app.buttons["bloc-course"].firstMatch.waitForExistence(timeout: 3) { app.buttons["bloc-course"].firstMatch.tap() } else { note("Ligne « Bloc course » absente") }
        shot("220-bloc-en-parler", settle: 2)
        app = launchDemo(plan: nil, arguments: ["-coachPlan", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        app.buttons["onglet-Plan"].tap()
        shot("213-xl-plan", settle: 2)
        _ = app.buttons["semaine-5"].waitForExistence(timeout: 8)
        app.buttons["semaine-5"].tap()
        shot("214-xl-semaine", settle: 1.5)
        backToPath(app)
        _ = app.buttons["semaine-2"].waitForExistence(timeout: 8)
        app.buttons["semaine-2"].tap()
        shot("215-xl-semaine-passee", settle: 1.5)
    }

    /// La séance (#288) : le détail, la fiche d'un exercice, les écrans bloc par bloc, la pause, l'arrêt et la fin.
    @MainActor
    func testCapturesSeance() {
        var app = launchDemo(plan: Self.renfoPlan(), renfoRecord: 522, arguments: ["-coachNoWatch"])
        shot("220-accueil-renfo", settle: 2)
        app.buttons["detail-carte"].tap()
        shot("221-detail", settle: 1.5)
        audit("Détail de séance", app)
        app.swipeUp()
        shot("222-detail-suite")
        app.swipeDown()
        if tap("Fentes arrière", in: app) { shot("223-fiche", settle: 1.5); app.swipeUp(); shot("224-fiche-bas"); app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast) }
        Thread.sleep(forTimeInterval: 1)
        let start = app.buttons["C'est parti"].firstMatch
        guard start.waitForExistence(timeout: 5) else { note("Départ sur l'iPhone introuvable (#288)"); return }
        start.tap()
        shot("225-entree-bloc", settle: 1.2)
        // Pas d'audit sur un écran à minuteur : il change pendant l'audit, qui échoue alors.
        let main = app.buttons["bouton-seance"]
        main.tap()
        shot("226-echauffement")
        var seen: Set<String> = []
        for _ in 0..<60 {
            guard main.exists else { break }
            let label = main.label
            let names = ["Fait": "227-force", "Je suis prêt": "228-souffle", "C'est parti": "229-entree-defi", "Tour fini": "230-defi", "+ 1 tour": "231-finisher"]
            if let name = names[label], seen.insert(label).inserted { shot(name); if ["Fait", "Tour fini"].contains(label) { audit(name, app) } }
            if label == "+ 1 tour" { break }
            main.tap()
            Thread.sleep(forTimeInterval: 0.6)
        }
        if app.buttons["Pause"].exists {
            app.buttons["Pause"].tap()
            shot("232-pause")
            audit("Pause", app)
            _ = tap("Arrêter", in: app)
            shot("233-arret")
            audit("Arrêt", app)
            _ = tap("Oui, elle compte", in: app)
            shot("234-fin", settle: 1.5)
            audit("Fin", app)
            _ = tap("Continuer", in: app)
            shot("235-apres", settle: 2)
        } else { note("Pause introuvable (#288)") }
        app = launchDemo(plan: Self.renfoPlan(), arguments: ["-coachNoWatch", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        app.buttons["detail-carte"].tap()
        shot("236-xl-detail", settle: 1.5)
        let xl = app.buttons["C'est parti"].firstMatch
        if xl.waitForExistence(timeout: 5) {
            xl.tap()
            shot("237-xl-entree-bloc", settle: 1.2)
            main.tap()
            shot("238-xl-echauffement")
            app.buttons["Pause"].tap()
            shot("239-xl-pause")
            _ = tap("Arrêter", in: app)
            shot("240-xl-arret")
        }
    }

    /// Premier lancement et Réglages (#289).
    @MainActor
    func testCapturesDebut() {
        var app = launchDemo(plan: nil, arguments: ["-firstHelloSeen", "NO"])
        guard createPlan(app, capture: true) else { return }
        app.buttons["reglages"].tap()
        shot("270-reglages", settle: 1)
        audit("Réglages", app)
        app.swipeUp()
        shot("271-reglages-suite")
        app.swipeUp()
        shot("272-reglages-bas")
        app = launchDemo(plan: nil, arguments: ["-firstHelloSeen", "YES", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        _ = tap("Créer mon plan", in: app)
        shot("275-xl-objectif", settle: 1)
        _ = tap("Garder la forme", in: app)
        Thread.sleep(forTimeInterval: 1)
        app.buttons["suite-question"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        shot("276-xl-sports", settle: 1)
        _ = tap("Course", in: app)
        Thread.sleep(forTimeInterval: 1)
        app.buttons["suite-question"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        shot("277-xl-jours", settle: 1)
    }

    /// Lundi de cette semaine.
    static var monday: Date {
        Calendar(identifier: .iso8601).dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
    }

    static let largeText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]

    /// Circuit : le détail, un tour ouvert, puis en très grand texte (#157).
    @MainActor
    func testCapturesCircuit() {
        for (suffix, arguments) in [("", []), ("-xl", Self.largeText)] {
            let app = launchDemo(plan: DemoPlan.json(), arguments: arguments)
            guard openSession("Circuit découverte", in: app) else { continue }
            shot("300-circuit\(suffix)", settle: 1.5)
            app.swipeUp()
            shot("301-circuit-suite\(suffix)")
            audit("Circuit\(suffix)", app)
        }
    }

    /// « Ton retour » d'une séance passée (#44) : douleur, séance raccourcie, puis ce que le coach a changé.
    @MainActor
    func testCapturesRetour() {
        var app = launchDemo(plan: DemoPlan.json(firstOffset: -3))
        if openSession("Footing", in: app) {
            shot("310-pas-faite")
            if tap("Je l'ai faite", in: app) {
                shot("311-retour")
                audit("Ton retour", app)
                _ = tap("Séance raccourcie", in: app)
                _ = tap("Très fatigué", in: app)
                if tap("Douleur", in: app) { _ = tap("Genou", in: app) }
                shot("312-retour-rempli")
                if tap("Enregistrer", in: app) {
                    shot("313-apres-retour", settle: 1.5)
                    audit("Séance après le retour", app)
                }
            }
        }
        app = launchDemo(plan: DemoPlan.json(), arguments: Self.largeText)
        if openSession("Footing", in: app), tap("Je l'ai faite", in: app) {
            _ = tap("Douleur", in: app)
            shot("314-xl-retour")
        }
        // Deuxième douleur au même endroit : le conseil sur l'accueil.
        app = launchDemo(plan: DemoPlan.json(firstOffset: -2), done: Array(DemoPlan.sessionIds.prefix(2)), pain: "knee")
        shot("315-conseil-douleur", settle: 2)
        audit("Accueil — conseil douleur", app)
    }

    /// « Adapter » (#1, #73, #74, #149) : autre durée, autre sport, sans matériel.
    @MainActor
    func testCapturesAdapter() {
        for (suffix, arguments) in [("", []), ("-xl", Self.largeText)] {
            let app = launchDemo(plan: DemoPlan.json(), arguments: arguments)
            guard openSession("Fractionné", in: app) else { continue }
            app.buttons["adapter"].firstMatch.tap()
            shot("320-adapter\(suffix)", settle: 1)
            audit("Adapter\(suffix)", app)
            if tap("15 min", in: app) { shot("321-adapter-duree\(suffix)") }
            if suffix.isEmpty, tap("Escaliers", in: app) { shot("322-adapter-escaliers") }
            app.swipeUp()
            shot("323-adapter-jours\(suffix)")
        }
        let app = launchDemo(plan: DemoPlan.json())
        guard openSession("Renfo A", in: app) else { return }
        app.buttons["adapter"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 0.8)
        if tap("Sans matériel", in: app) {
            shot("324-sans-materiel")
            if tap("Faire sans matériel", in: app) { shot("325-renfo-sans-materiel", settle: 1.5) }
        }
    }

    /// La montre : attente, « Continuer sur l'iPhone seul », séance suivie en miroir et son bandeau, course en cours.
    @MainActor
    func testCapturesAvecLaMontre() {
        var app = launchDemo(plan: Self.renfoPlan())
        if tap("C'est parti", in: app) {
            shot("330-attente-montre", settle: 1.5)
            if app.buttons["Continuer sur l'iPhone seul"].firstMatch.waitForExistence(timeout: 15) {
                shot("331-montre-sans-reponse", settle: 0.5)
                audit("Attente de la montre", app)
            } else { note("« Continuer sur l'iPhone seul » introuvable") }
        }
        app = launchDemo(plan: DemoPlan.json(), watchSession: "demo-s2")
        let close = app.buttons["Fermer l'écran"].firstMatch
        if close.waitForExistence(timeout: 10) {
            shot("332-suivi", settle: 1)
            close.tap()
            if app.buttons["bandeau-seance-en-cours"].firstMatch.waitForExistence(timeout: 5) {
                shot("333-bandeau", settle: 1)
                audit("Bandeau séance en cours", app)
            } else { note("Bandeau « séance en cours » introuvable") }
        } else { note("Suivi de la séance en cours sur la montre : pas ouvert") }
        app = launchDemo(plan: DemoPlan.json())
        if tap("C'est parti", in: app) {
            shot("334a-course-prete", settle: 1)
            audit("Course prête sur la montre", app)
            if app.staticTexts["Course en cours"].firstMatch.waitForExistence(timeout: 25) {
                shot("334-course-en-cours", settle: 1)
                audit("Course en cours", app)
            } else { note("« Course en cours » introuvable") }
        }
        // Lancer aujourd'hui la séance d'un autre jour.
        app = launchDemo(plan: DemoPlan.json(firstOffset: 1))
        shot("335-repos-seance-demain", settle: 1.5)
        app.buttons["prochaine-seance"].firstMatch.tap()
        shot("336-seance-de-demain", settle: 1.5)
        audit("Séance d'un autre jour", app)
    }

    /// Récupération du matin (#186) et séance ajoutée un jour libre (#159).
    @MainActor
    func testCapturesRecuperation() {
        var app = launchDemo(plan: DemoPlan.json(firstOffset: -3), recovery: "low")
        shot("340-recuperation-allegee", settle: 3)
        audit("Accueil — récupération", app)
        app.buttons["bulle-coach"].tap()
        shot("341a-recuperation-conversation", settle: 1.5)
        if tap("Garder le plan prévu", in: app) { shot("341-plan-garde", settle: 1.5) }
        app = launchDemo(plan: DemoPlan.json(firstOffset: -3), recovery: "low", arguments: ["-recoveryAuto", "NO"])
        shot("342-recuperation-proposee", settle: 3)
        app.buttons["bulle-coach"].tap()
        shot("342a-recuperation-choix", settle: 1.5)
        app = launchDemo(plan: DemoPlan.json(firstOffset: -3), recovery: "low", arguments: Self.largeText)
        app.swipeUp()
        shot("343-xl-recuperation", settle: 2)
        // Le premier jour libre à venir.
        app = launchDemo(plan: DemoPlan.json())
        let add = app.buttons["ajouter-seance"].firstMatch
        _ = dots(in: app).firstMatch.waitForExistence(timeout: 30)
        // Le dimanche, il n'y en a plus cette semaine.
        _ = swipeWeek(left: true, in: app)
        for i in 0..<dots(in: app).count where !add.exists {
            dots(in: app).element(boundBy: i).tap()
            Thread.sleep(forTimeInterval: 0.6)
        }
        guard add.exists else { return note("Aucun jour libre à venir cette semaine") }
        shot("344-jour-libre")
        add.tap()
        shot("345-nouvelle-seance", settle: 1.5)
        guard tap("Renfo", in: app) else { return }
        shot("346-duree", settle: 1.5)
        guard tap("Choisis pour moi", in: app) else { return }
        shot("347-proposition", settle: 1.5)
        audit("Séance proposée", app)
        guard tap("Je la prends", in: app) else { return }
        shot("348-seance-ajoutee", settle: 2)
        audit("Séance ajoutée", app)
        let line = app.buttons["seance-ajoutee"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5), "la séance ajoutée se montre sous la phrase du coach")
        line.tap()
        XCTAssertTrue(app.buttons["adapter"].waitForExistence(timeout: 5), "elle ouvre son détail")
        XCTAssertTrue(app.buttons["Fermer la séance"].firstMatch.isHittable, "rien ne cache le haut de la séance")
        shot("349-seance-ajoutee-ouverte", settle: 1.5)
    }

    /// La séance ajoutée (#286) s'ouvre aussi depuis la conversation de l'onglet Plan.
    @MainActor
    func testCapturesSeanceAjouteeDepuisPlan() {
        let app = launchDemo(plan: nil, arguments: ["-coachPlan"])
        let add = app.buttons["ajouter-seance"].firstMatch
        _ = dots(in: app).firstMatch.waitForExistence(timeout: 30)
        _ = swipeWeek(left: true, in: app)
        for i in 0..<dots(in: app).count where !add.exists {
            dots(in: app).element(boundBy: i).tap()
            Thread.sleep(forTimeInterval: 0.6)
        }
        guard add.exists else { return note("Aucun jour libre à venir cette semaine") }
        add.tap()
        guard tap("Renfo", in: app), tap("Choisis pour moi", in: app), tap("Je la prends", in: app) else { return XCTFail("ajout impossible") }
        let line = app.buttons["seance-ajoutee"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        _ = tap("Fermer la conversation", in: app)
        app.buttons["onglet-Plan"].tap()
        app.buttons["modifier-le-plan"].tap()
        XCTAssertTrue(line.waitForExistence(timeout: 5), "le même fil dans « Ton plan »")
        shot("349b-ton-plan-seance-ajoutee", settle: 1.5)
        line.tap()
        XCTAssertTrue(app.buttons["adapter"].waitForExistence(timeout: 5), "elle ouvre son détail")
        XCTAssertTrue(app.buttons["Fermer la séance"].firstMatch.isHittable)
        shot("349c-seance-ouverte-depuis-plan", settle: 1.5)
    }

    /// Séance test (#168, lot 3) : la carte du jour, puis le résultat.
    @MainActor
    func testCapturesSeanceTest() {
        let testPlan = DemoPlan.json { sessions in
            sessions[0]["title"] = "Test 3 km"
            sessions[0]["test"] = "run3k"
            sessions[0]["notes"] = "Échauffe-toi 15 min, puis cours 3 km le plus vite possible."
            sessions[0]["run"] = [
                "location": "outdoor",
                "warmup": ["goal": ["type": "time", "value": 15, "unit": "min"], "alert": ["type": "hrZone", "zone": 2]],
                "blocks": [["iterations": 1, "steps": [["purpose": "work", "goal": ["type": "distance", "value": 3000, "unit": "m"]]]]],
                "cooldown": ["goal": ["type": "time", "value": 10, "unit": "min"]]
            ] as [String: Any]
        }
        var app = launchDemo(plan: testPlan, runTests: [845, 822])
        shot("350-seance-test", settle: 3)
        audit("Accueil — séance test", app)
        for (name, times) in [("record", [845, 822, 798]), ("premier", [845]), ("moins-bon", [845, 798, 807])] as [(String, [Double])] {
            app = launchDemo(plan: DemoPlan.json(), runTests: times, arguments: ["-runTestResult"])
            _ = app.buttons["Terminer"].waitForExistence(timeout: 30)
            shot("351-test-\(name)", settle: 1.5)
        }
        // Temps estimé le jour J (#168, C) : au résultat du test, puis sous l'objectif de l'onglet Plan.
        for (name, times, extra) in [("vise", [845, 822, 798], ["-raceTarget"]), ("stagne", [845, 842, 844], ["-raceTarget"]),
                                     ("relief", [845, 822, 798], []), ("vise-xl", [845, 822, 798], ["-raceTarget"] + Self.largeText)] as [(String, [Double], [String])] {
            app = launchDemo(plan: DemoPlan.json(), runTests: times, arguments: ["-coachPlan", "-runTestResult"] + extra)
            _ = app.buttons["Terminer"].waitForExistence(timeout: 30)
            if name == "vise-xl" { app.swipeUp() }
            shot("353-estime-\(name)", settle: 1.5)
            app.buttons["Terminer"].tap()
            app.buttons["onglet-Plan"].tap()
            let goal = app.buttons["objectif-du-plan"].firstMatch
            _ = goal.waitForExistence(timeout: 20)
            for _ in 0..<6 where !goal.isHittable { app.swipeUp() }
            shot("354-plan-\(name)", settle: 1.5)
            if name == "vise" { audit("Plan, temps estimé", app) }
        }
        app = launchDemo(plan: DemoPlan.json(), runTests: [845, 822, 798], arguments: ["-runTestResult"] + Self.largeText)
        _ = app.buttons["Terminer"].waitForExistence(timeout: 30)
        shot("352-xl-test", settle: 1.5)
    }

    /// #236 : une course faite avec une autre app arrive en gris, devient « Séance du jour », puis est
    /// retirée (la course du jour redevient à faire). Un test à part, pour être lancé seul.
    @MainActor
    func testCapturesSeancePrincipale() {
        var app = launchDemo(plan: DemoPlan.json(), activities: ["0:running:12:150"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("70-principale-accueil-gris")
        app.swipeUp()
        shot("71-principale-accueil-gris-bas")
        if tap("12 min", in: app) {
            shot("72-principale-activite-grise")
            if tap("C'était ma séance", in: app) {
                shot("73-principale-marquee", settle: 1.5)
                audit("Activité — séance du jour", app)
                back(app)
                app.swipeDown()
                shot("74-principale-accueil-faite")
                // Retour sur l'activité (« Voir le détail » de la carte du jour), puis « Retirer ».
                if tap("Revoir la séance", in: app), tap("Voir le détail", in: app) {
                    if !button("Ce n'était pas ma séance", in: app).waitForExistence(timeout: 3) { _ = tap("Remplacée par", in: app) }
                    shot("76-principale-activite-avant-retrait")
                    if tap("Ce n'était pas ma séance", in: app) {
                        shot("77-principale-retiree", settle: 1.5)
                        back(app)
                        app.swipeDown()
                        shot("78-principale-accueil-retiree")
                    }
                }
            }
        }

        // Séance déjà faite (course lancée depuis Coach) + une 2e course en gris, comptée aussi.
        app = launchDemo(plan: DemoPlan.json(),
                         activities: ["0:running:30:150:\(DemoPlan.sessionIds[0])", "0:running:12:140"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("80-deuxieme-accueil-faite-et-gris")
        if tap("12 min", in: app) {
            shot("81-deuxieme-activite-bouton-discret")
            if tap("C'était ma séance", in: app) {
                shot("82-deuxieme-compte-aussi", settle: 1.5)
                audit("Activité — 2e séance du jour", app)
                back(app)
                app.swipeDown()
                shot("83-deuxieme-accueil-ligne-sous-la-carte")
                app.swipeUp()
                shot("84-deuxieme-accueil-ligne-sous-la-carte-bas")
            }
        }

        // Doublon d'une séance faite dans Coach : « Compte comme « X » », sans « Retirer ».
        app = launchDemo(plan: DemoPlan.json(), done: [DemoPlan.sessionIds[0]], activities: ["0:running:52:141"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        openProgress(app)
        app.buttons["seance-faite"].firstMatch.tap()
        if tap("Voir le détail", in: app) {
            shot("85-doublon-seance")
            if tap("Faite avec", in: app) {
                shot("86-doublon-compte-comme", settle: 1.5)
            }
        }

    }

    /// Séances passées pas faites (#221) : la 1re avec un autre sport le même jour (pastille grise, sans « ! »),
    /// la 2e sans rien (« ! »).
    @MainActor
    func testCapturesJourManqueAvecSport() throws {
        let app = launchDemo(plan: DemoPlan.json(firstOffset: -2), activities: ["-2:cycling:45:130"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("79-jours-passes-sport-en-gris")
    }

    /// #221 : séance encore prévue et vélo déjà fait (badge gris), puis « Type d'activité » corrigé en escaliers.
    @MainActor
    func testCapturesTypeActivite() throws {
        let app = launchDemo(plan: DemoPlan.json(), activities: ["0:running:40:165"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("92-type-badge-sport-deja-fait")
        guard tap("40 min", in: app) else { return }
        shot("93-type-activite")
        guard tap("Type d'activité", in: app) else { return }
        shot("94-type-choix")
        guard tap("Escaliers", in: app) else { return }
        shot("95-type-corrige", settle: 1.5)
    }

    /// Mini-séance d'un jour de repos (#205) : proposée, aperçu, faite en partie, ressenti, option du plan.
    @MainActor
    func testCapturesMiniSeance() throws {
        let plan = DemoPlan.json(firstOffset: 1) { $0 = $0.filter { $0["type"] as? String == "run" } }
        let app = launchDemo(plan: plan, arguments: ["-restDayMini"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("104-mini-proposee")
        audit("Mini-séance — accueil", app)
        let mini = app.buttons["Voir la mini-séance"].firstMatch
        guard mini.waitForExistence(timeout: 10) else { return note("Mini-séance introuvable (#205)") }
        mini.tap()
        shot("105-mini-apercu")
        guard tap("Commencer", in: app) else { return }
        guard finishMini(app, shots: true) else { return }
        _ = tap("Bien", in: app)
        if !app.buttons["Bien"].firstMatch.isSelected { note("Mini-séance : « Bien » touché mais pas sélectionné") }
        _ = tap("Épaule", in: app)
        if !app.buttons["Épaule"].firstMatch.isSelected { note("Mini-séance : « Épaule » touché mais pas sélectionné") }
        shot("108-mini-ressenti", settle: 1)
        audit("Mini-séance — ressenti", app)
        guard tap("Terminer", in: app) else { return }
        shot("109-mini-faite", settle: 1)
    }

    /// Une série faite, puis arrêt : « Oui, elle compte », et la question du ressenti.
    @MainActor
    private func finishMini(_ app: XCUIApplication, shots: Bool) -> Bool {
        // Écran d'effort : le bouton est en bas, on le touche sans faire défiler. L'entrée du bloc passe toute seule.
        func press(_ label: String, _ timeout: TimeInterval) -> Bool {
            let button = app.buttons[label].firstMatch
            guard button.waitForExistence(timeout: timeout) else { note("Mini-séance : « \(label) » introuvable"); return false }
            button.tap()
            return true
        }
        guard press("Fait", 30) else { return false }
        if shots { shot("106-mini-guidee", settle: 1) }
        guard press("Pause", 10), press("Arrêter", 10) else { return false }
        if shots { shot("107a-mini-arret", settle: 0.5) }
        let counts = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Oui, elle compte'")).firstMatch
        guard counts.waitForExistence(timeout: 5) else { note("Mini-séance : « Oui, elle compte » introuvable"); return false }
        counts.tap()
        if shots { shot("107-mini-finie", settle: 1.5) }
        return press("Continuer", 10)
    }

    @MainActor
    func testCapturesMiniSeanceGrandTexte() throws {
        let plan = DemoPlan.json(firstOffset: 1) { $0 = $0.filter { $0["type"] as? String == "run" } }
        let app = launchDemo(plan: plan, arguments: ["-restDayMini", "-UIPreferredContentSizeCategoryName",
                                                     "UICTContentSizeCategoryAccessibilityXL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        app.swipeUp()
        shot("110-xl-mini-proposee")
        let mini = app.buttons["Voir la mini-séance"].firstMatch
        guard mini.waitForExistence(timeout: 10) else { return note("Mini-séance introuvable (#205)") }
        mini.tap()
        shot("111-xl-mini-apercu")
        guard tap("Commencer", in: app), finishMini(app, shots: false) else { return }
        shot("112-xl-mini-ressenti", settle: 1)
        audit("Mini-séance — ressenti, grand texte", app)
    }

    /// Type d'activité en très grand texte (#221).
    @MainActor
    func testCapturesTypeActiviteGrandTexte() throws {
        let app = launchDemo(plan: DemoPlan.json(), activities: ["0:running:40:165"],
                             arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        for _ in 0..<4 { app.swipeUp() }
        guard tap("40 min", in: app) else { return }
        for _ in 0..<2 { app.swipeUp() }
        shot("96-xl-type-activite")
        guard tap("Type d'activité", in: app) else { return }
        shot("97-xl-type-choix")
    }

    /// La séance prévue faite avec une autre app (même sport, même durée), marquée à la main (#236) : « Compte comme ».
    @MainActor
    func testCapturesSeancePrevueFaiteAilleurs() throws {
        let app = launchDemo(plan: DemoPlan.json(), activities: ["0:running:43:145"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        guard tap("43 min", in: app) else { return }
        shot("75-meme-seance-avant")
        guard tap("C'était ma séance", in: app) else { return }
        shot("75b-meme-seance-compte-comme", settle: 1.5)
    }

    /// Séance encore à faire et activité en gris, en très grand texte (#236) : phrases dans le contenu, bouton fixe.
    @MainActor
    func testCapturesActiviteGriseGrandTexte() throws {
        let app = launchDemo(plan: DemoPlan.json(), activities: ["0:running:12:150"],
                             arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        for _ in 0..<4 { app.swipeUp() }
        guard tap("12 min", in: app) else { return }
        shot("90-xl-a-faire")
        for _ in 0..<3 { app.swipeUp() }
        shot("91-xl-a-faire-bas")
    }

    /// #236 en très grand texte : 2e séance du jour, avant et après (à part : relancer l'app en fin de test long
    /// échoue parfois sur un Mac chargé).
    @MainActor
    func testCapturesSeancePrincipaleGrandTexte() {
        let app = launchDemo(plan: DemoPlan.json(),
                         activities: ["0:running:30:150:\(DemoPlan.sessionIds[0])", "0:running:12:140"],
                         arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        // Très grand texte : la ligne est tout en bas, sous la barre d'onglets si on ne descend pas d'abord.
        for _ in 0..<4 { app.swipeUp() }
        if tap("12 min", in: app) {
            shot("87-xl-activite-grise")
            for _ in 0..<3 { app.swipeUp() }
            shot("87b-xl-activite-grise-bas")
            if tap("C'était ma séance", in: app) {
                app.swipeUp()
                shot("88-xl-compte-aussi", settle: 1.5)
                back(app)
                for _ in 0..<4 { app.swipeDown() }
                app.swipeUp()
                shot("89-xl-accueil-ligne-sous-la-carte")
            }
        }
    }

    /// « Pourquoi ? » d'une séance changée par le coach (#170) et « Comment le coach décide ».
    @MainActor
    func testCapturesPourquoi() {
        let plan = DemoPlan.json(firstOffset: -2) { sessions in
            guard let i = sessions.firstIndex(where: { ($0["title"] as? String ?? "").contains("Fractionné") }) else { return }
            sessions[i]["coachNote"] = "Raccourcie par le coach (plus longue que tes sorties récentes)"
        }
        for (suffix, size) in [("", nil), ("-grand-texte", "UICTContentSizeCategoryAccessibilityL")] as [(String, String?)] {
            let app = launchDemo(plan: plan, done: Array(DemoPlan.sessionIds.prefix(2)),
                                 arguments: size.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? [])
            _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
            guard openSession("Fractionné", in: app) else { continue }
            shot("130-seance-changee\(suffix)")
            guard tap("Pourquoi le coach a changé cette séance", in: app) else { continue }
            shot("131-pourquoi\(suffix)", settle: 1)
            audit("Pourquoi ?\(suffix)", app)
            if size != nil { app.swipeUp(); shot("131b-pourquoi-bas\(suffix)", settle: 1) }
            guard tap("Comment le coach décide", in: app) else { continue }
            shot("132-comment-le-coach-decide\(suffix)", settle: 1)
            audit("Comment le coach décide\(suffix)", app)
        }
    }

    /// « Mes progrès » (#220) : badge et record du jour sur la carte, puis la page ; plan neuf ; très grand texte.
    @MainActor
    func testCapturesProgres() {
        // 3 semaines finies (2 séances chacune), puis la séance d'aujourd'hui faite.
        let monday = Self.monday
        let plan = DemoPlan.json { sessions in
            let model = sessions[0]
            var out: [[String: Any]] = []
            for week in 1...3 {
                for day in [1, 5] {
                    var s = model
                    s["id"] = "passe-\(week)-\(day)"
                    s["date"] = Self.dayFormat.string(from: Calendar.current.date(byAdding: .day, value: day - 7 * week, to: monday)!)
                    out.append(s)
                }
            }
            sessions = out + sessions
        }
        let past = (1...3).flatMap { ["passe-\($0)-1", "passe-\($0)-5"] }
        let activities = ["-60:running:80:148:km13.1", "-20:running:52:141:km8.4", "-12:squash:55:152", "-6:running:61:143:km9.8", "-9:cycling:70:125", "-8:walking:45:98", "0:running:43:139:km7.2:demo-s1"]
        var app = launchDemo(plan: plan, done: past, activities: activities, runTests: [845, 822])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        app.swipeUp()
        shot("140-progres-badge", settle: 1.5)
        audit("Accueil — badge", app)
        openProgress(app)
        shot("141-progres-calendrier", settle: 1)
        audit("Progrès, calendrier", app)
        let card = app.buttons["seance-faite"].firstMatch
        if card.waitForExistence(timeout: 5), card.isHittable {
            card.tap()
            shot("142-progres-seance", settle: 2)
            audit("Progrès, séance passée", app)
            let heart = app.descendants(matching: .any)["courbe-coeur"].firstMatch
            if heart.waitForExistence(timeout: 5) {
                heart.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)).tap()
                shot("142b-progres-coeur-touche", settle: 1)
            } else { note("Courbe du cœur introuvable (#285)") }
            _ = tap("Fermer", in: app)
        } else { note("Carte de la séance introuvable (#285)") }
        _ = tap("Mois précédent", in: app)
        shot("143-progres-mois-precedent", settle: 1)
        _ = tap("Courbes", in: app)
        shot("144-progres-courbes", settle: 2)
        audit("Progrès, courbes", app)
        app.swipeUp()
        shot("145-progres-courbes-bas", settle: 1)

        // Six footings : ce que la courbe raconte, un point touché, puis sa séance (#285).
        let footings = ["-24:running:42:146:km6.6", "-21:running:41:145:km6.5", "-17:running:42:144:km6.7",
                        "-14:running:41:142:km6.8", "-10:running:42:141:km7.0", "-3:running:41:140:km6.9"]
        let easy = DemoPlan.json { sessions in
            let model = sessions[0]
            sessions = footings.enumerated().map { i, f in
                var s = model
                s["id"] = "footing-\(i)"
                s["title"] = "Footing facile"
                // Le modèle a des répétitions : sans son contenu, c'est un vrai footing.
                s["run"] = nil
                s["date"] = Self.dayFormat.string(from: Calendar.current.date(byAdding: .day, value: Int(f.prefix { $0 != ":" })!, to: .now)!)
                return s
            } + sessions
        }
        app = launchDemo(plan: easy, done: footings.indices.map { "footing-\($0)" },
                         activities: footings.enumerated().map { "\($1):footing-\($0)" })
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        openProgress(app)
        _ = tap("Courbes", in: app)
        shot("144b-courbe-footing", settle: 2)
        audit("Progrès, courbe d'un footing", app)
        let curve = app.descendants(matching: .any)["courbe"].firstMatch
        if curve.waitForExistence(timeout: 5) {
            curve.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap()
            shot("144c-courbe-point", settle: 1)
            let row = app.buttons["seance-courbe"].firstMatch
            if row.waitForExistence(timeout: 3) { row.tap(); shot("144d-courbe-seance", settle: 1.5) } else { note("Séance du point introuvable (#285)") }
        } else { note("Courbe introuvable (#285)") }

        app = launchDemo(plan: DemoPlan.json())
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        openProgress(app)
        shot("146-progres-debut", settle: 1)
        _ = tap("Courbes", in: app)
        shot("147-progres-courbes-debut", settle: 1)

        app = launchDemo(plan: plan, done: past, activities: activities, runTests: [845, 822], arguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        openProgress(app)
        shot("148-xl-progres-calendrier", settle: 1)
        app.swipeUp()
        shot("149-xl-progres-bas", settle: 1)
        app.swipeDown(velocity: .fast)
        _ = tap("Courbes", in: app)
        shot("150-xl-progres-courbes", settle: 2)
    }

    /// Badges (#220) : sous la courbe, la page par parties, la fiche, la fête d'un nouveau badge ; très grand texte.
    @MainActor
    func testCapturesBadges() {
        // Un an de sport fictif, trois fois par semaine.
        let sports = ["running:46:142:km7.4", "running:62:139:km10.6", "squash:55:150"]
        let year = (0..<52).flatMap { w in [1, 3, 5].enumerated().map { "-\(w * 7 + $1):\(sports[$0])" } }
            + ["-40:hiking:150:118", "-33:yoga:40:80", "-20:cycling:75:125"]
        let done = Array(DemoPlan.sessionIds.prefix(2))
        let plan = DemoPlan.json(firstOffset: -4)
        var app = launchDemo(plan: plan, done: done, activities: year, runTests: [905, 884, 862])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        openProgress(app)
        _ = tap("Courbes", in: app)
        app.swipeUp()
        shot("400-badges-progres", settle: 1.5)
        audit("Progrès, badges", app)
        for _ in 0..<3 where !app.buttons["tous-les-badges"].isHittable { app.swipeUp() }
        app.buttons["tous-les-badges"].tap()
        for (i, group) in ["Course", "Renfo", "Rythme", "Repos", "Secrets"].enumerated() {
            let chip = app.buttons["badges-\(group)"]
            guard chip.waitForExistence(timeout: 5) else { note("Partie \(group) introuvable (#220)"); continue }
            chip.tap()
            shot("40\(i + 1)-badges-\(group.lowercased())", settle: 1)
            if i == 0 { audit("Badges, course", app); app.swipeUp(); shot("401b-badges-course-bas", settle: 1); app.swipeDown() }
        }
        app.buttons["badges-Rythme"].tap()
        let row = app.buttons["badge-serie-52"].firstMatch
        if row.waitForExistence(timeout: 5) {
            row.tap()
            shot("406-badge-fiche", settle: 1.5)
            audit("Fiche d'un badge", app)
            let next = app.buttons["famille-serie-104"].firstMatch
            if next.exists, next.isHittable { next.tap(); shot("407-badge-a-venir", settle: 1) }
            _ = tap("Fermer", in: app)
        } else { note("Badge de la série introuvable (#220)") }

        // Sommet fictif atteint : l'Éclat, sa fête, puis très grand texte.
        let summit = year + ["-300:running:60:140:km4300"]
        for (suffix, size) in [("", nil), ("-xl", "UICTContentSizeCategoryAccessibilityL")] as [(String, String?)] {
            app = launchDemo(plan: plan, done: done, activities: summit, runTests: [905, 884, 862],
                             arguments: ["-badgeParty"] + (size.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? []))
            guard app.buttons["badge-continuer"].waitForExistence(timeout: 20) else { note("Fête du badge introuvable (#220)"); continue }
            shot("408-badge-nouveau\(suffix)", settle: 2)
            app.buttons["badge-continuer"].tap()
            openProgress(app)
            _ = tap("Courbes", in: app)
            for _ in 0..<5 where !app.buttons["tous-les-badges"].isHittable { app.swipeUp() }
            if size != nil { app.swipeUp() }
            shot("409-badges-progres\(suffix)", settle: 1)
            if !app.buttons["tous-les-badges"].isHittable { app.swipeDown() }
            app.buttons["tous-les-badges"].tap()
            _ = app.buttons["badges-Course"].waitForExistence(timeout: 5)
            app.buttons["badges-Secrets"].tap()
            shot("410-badges-secrets\(suffix)", settle: 1)
            app.buttons["badges-Course"].tap()
            shot("411-badges-course\(suffix)", settle: 1)
            let top = app.buttons["badge-km-5000"].firstMatch
            for _ in 0..<4 where !top.isHittable { app.swipeUp() }
            if top.exists, top.isHittable { top.tap(); shot("412-badge-eclat\(suffix)", settle: 1.5) } else { note("Éclat introuvable (#220)") }
        }
    }

    @MainActor
    private func openProgress(_ app: XCUIApplication) {
        let item = app.buttons["onglet-Progrès"]
        if item.waitForExistence(timeout: 5) { item.tap() } else { note("Onglet Progrès introuvable (#285)") }
        Thread.sleep(forTimeInterval: 0.8)
    }

    /// Le renfo de démo, en trois parties.
    static func renfoPlan() -> String {
        // Renfo A est le lendemain de la 1re séance : il tombe aujourd'hui.
        DemoPlan.json(firstOffset: -1) { sessions in
            guard let i = sessions.firstIndex(where: { ($0["title"] as? String)?.hasPrefix("Renfo A") == true }) else { return }
            sessions[i]["renfo"] = Self.demoRenfo
        }
    }

    /// Séance renfo fictive au format `renfo` (docs/PLAN_FORMAT.md).
    static let demoRenfo: [String: Any] = [
        "length": "normal",
        "warmup": [["name": "Montées de genoux", "durationSec": 40], ["name": "Squat lent avec pause", "durationSec": 40],
                   ["name": "Fente avec rotation du buste", "durationSec": 40], ["name": "Rotations de hanches", "durationSec": 40],
                   ["name": "Pont fessier", "durationSec": 40]],
        "blocks": [
            ["kind": "force", "format": "sets", "detail": "3 séries · récup 75 s · garde 2 répétitions en réserve",
             "exercises": [["name": "Fentes arrière", "sets": 3, "reps": 10, "restSec": 75, "notes": "Par jambe"],
                           ["name": "Soulevé de terre roumain sur une jambe", "sets": 3, "reps": 10, "restSec": 75, "notes": "Par jambe"]]],
            ["kind": "wod", "format": "forTime", "detail": "Circuit chrono · 5 tours · 10-8-6-8-10",
             "exercises": [["name": "Squat sauté"], ["name": "Fentes alternées"], ["name": "Mountain climbers"]],
             "roundReps": [[10, 10, 20], [8, 8, 16], [6, 6, 12], [8, 8, 16], [10, 10, 20]],
             "recordKey": "lower-A.L0.+0|démo", "increase": 0],
            ["kind": "finisher", "format": "amrap", "detail": "Le plus de tours possible en 4 min", "capSec": 240,
             "exercises": [["name": "Pont fessier", "reps": 15], ["name": "Superman", "reps": 12]]]
        ],
        "cooldown": [["name": "Étirement des quadriceps debout", "durationSec": 40], ["name": "Étirement des ischios", "durationSec": 40],
                     ["name": "Étirement du fessier", "durationSec": 40], ["name": "Étirement des mollets au mur", "durationSec": 40]],
        "context": ["zone": "lower", "weekIndex": 0, "sessionIndex": 0, "phase": "base", "equipment": [String](),
                    "sparedZones": [String](), "goals": ["supportRunning"], "plannedLength": "normal"]
    ]

    /// Création d'un plan puis « Modifier le plan » : un test à part, pour que ces écrans soient capturés
    /// même si une étape plus haut bloque (les captures ne s'arrêtent alors pas au premier écran en échec).
    /// Sauvegarde complète (#238) : section des réglages, enregistrer (mots de passe différents, puis prêts),
    /// et « J'ai déjà une sauvegarde » au premier lancement (choix du fichier).
    @MainActor
    func testCapturesSauvegarde() {
        var app = launchDemo(plan: DemoPlan.json())
        let settings = app.buttons["reglages"].firstMatch
        if settings.waitForExistence(timeout: 30) {
            settings.tap()
            app.swipeUp()
            shot("89-reglages-sauvegarde")
            if tap("Sauvegarde chiffrée", in: app), tap("Enregistrer une sauvegarde", in: app) {
                shot("90-sauvegarde-enregistrer")
                audit("Sauvegarde — enregistrer", app)
                let fields = app.secureTextFields
                if fields.count >= 2 {
                    fields.element(boundBy: 0).tap()
                    fields.element(boundBy: 0).typeText("motdepasse-demo")
                    fields.element(boundBy: 1).tap()
                    fields.element(boundBy: 1).typeText("motdepasse")
                    shot("91-sauvegarde-differents")
                    fields.element(boundBy: 1).typeText("-demo")
                    shot("92-sauvegarde-pret")
                    // Champs secrets masqués sur les captures : le même texte, affiché en clair.
                    _ = tap("Afficher le mot de passe", in: app)
                    shot("92b-sauvegarde-en-clair")
                } else {
                    note("Champs de mot de passe introuvables")
                }
            }
        }

        app = launchDemo(plan: nil)
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        if tap("J'ai déjà une sauvegarde", in: app) {
            shot("93-restaurer")
            audit("Sauvegarde — restaurer", app)
            if tap("Choisir", in: app) { shot("94-restaurer-choix-du-fichier", settle: 4) }
        }
    }

    @MainActor
    func testCapturesCreerEtModifierLePlan() {
        // 6. Aucun plan
        let app = launchDemo(plan: nil)
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("13-accueil-vide")
        audit("Accueil vide", app)

        // 7. Assistant de création d'un plan (#45), puis le plan créé.
        guard createPlan(app, capture: true) else { return }
        // Plan en cours (#46) : Réglages › « Modifier le plan », puis chaque réglage ; effet dès aujourd'hui.
        if openEditPlan(app, capture: true) {
            // Objectif du plan (#177) : carte, feuille « Objectif », puis « Plan recalculé ».
            editGoal(app, sheet: "29c3-objectif", deduction: "29c4-objectif-deduction",
                     recalculated: "29c5-plan-recalcule", after: "29c6-modifier-le-plan-avec-objectif")
            let daysRow = app.buttons["reglage-jours"].firstMatch
            if daysRow.waitForExistence(timeout: 3) {
                daysRow.tap()
                Thread.sleep(forTimeInterval: 0.6)
                shot("29d-jours")
                audit("Jours d'entraînement", app)
                if tap("Dimanche", in: app) {
                    pickLevel("Calme", in: app)
                    Thread.sleep(forTimeInterval: 0.4)
                    shot("29e-jours-choix")
                    // Plus assez de jours pour performer : le coach le dit.
                    if tap("Samedi", in: app) {
                        pickLevel("Calme", in: app)
                        shot("29e2-jours-manquants", settle: 0.6)
                        pickLevel("Performer", in: app)
                    }
                    if tap("Appliquer", in: app) { Thread.sleep(forTimeInterval: 2) }
                }
            }
            let intensityRow = app.buttons["reglage-intensite"].firstMatch
            // La page précédente peut encore être ouverte (calcul en cours) : on attend, puis on la ferme.
            waitUntilHittable(intensityRow, app: app)
            if intensityRow.waitForExistence(timeout: 3) {
                intensityRow.tap()
                Thread.sleep(forTimeInterval: 0.6)
                shot("29f-intensite")
                audit("Intensité du plan", app)
                if tap("Modéré", in: app) {
                    Thread.sleep(forTimeInterval: 0.4)
                    shot("29g-intensite-choix")
                    if tap("Appliquer", in: app) { Thread.sleep(forTimeInterval: 2) }
                }
            }
            // Pages ouvertes puis fermées sans rien changer : Disciplines, Matériel, Durée,
            // Recalculer (plan tout juste calculé : « Rien à changer » attendu).
            for (id, name) in [("reglage-disciplines", "29j-disciplines"), ("reglage-materiel", "29k-materiel"),
                               ("reglage-duree", "29l-duree"), ("reglage-recalculer", "29g2-recalculer")] {
                let row = app.buttons[id].firstMatch
                waitUntilHittable(row, app: app)
                guard row.exists else { note("Ligne « \(id) » absente"); continue }
                if !row.isHittable { app.swipeUp() }
                row.tap()
                Thread.sleep(forTimeInterval: id == "reglage-recalculer" ? 2 : 0.8)
                shot(name)
                audit(name, app)
                app.navigationBars.buttons.firstMatch.tap()
                Thread.sleep(forTimeInterval: 0.6)
            }
            app.navigationBars.buttons.firstMatch.tap()
            Thread.sleep(forTimeInterval: 0.6)
        }
        if app.buttons["reglages"].firstMatch.exists {
            app.buttons["reglages"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 0.8)
            shot("29i-reglages-mon-plan")
            // Les Réglages sont une page (#289) : retour, puis les onglets.
            app.navigationBars.buttons.firstMatch.tap()
            if app.buttons["onglet-Plan"].waitForExistence(timeout: 3) { app.buttons["onglet-Plan"].tap() }
        }
    }

    /// Un appui pendant la fermeture de la conversation se perd : on recommence tant que la semaine est ouverte.
    @MainActor private func backToPath(_ app: XCUIApplication) {
        let back = app.buttons["Revenir au chemin"]
        for _ in 0..<3 where back.waitForExistence(timeout: 2) {
            if back.isHittable { back.tap() }
            if back.waitForNonExistence(timeout: 3) { return }
        }
    }

    /// Le niveau du jour choisi : le bouton touchable, pas un homonyme caché derrière la feuille.
    @MainActor private func pickLevel(_ name: String, in app: XCUIApplication) {
        let all = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
        guard let button = all.first(where: \.isHittable) else { note("« \(name) » introuvable"); return }
        button.tap()
    }

    /// « Tes jours » en très grand texte (#292) : une carte par jour.
    @MainActor func testCapturesTesJoursGrandTexte() {
        let app = launchDemo(plan: nil, arguments: ["-coachPlan"] + Self.largeText)
        app.buttons["onglet-Plan"].tap()
        guard app.buttons["modifier-le-plan"].waitForExistence(timeout: 8) else { note("« Modifier le plan » absent"); return }
        app.buttons["modifier-le-plan"].tap()
        _ = tap("Mes jours", in: app)
        shot("212-xl-tes-jours", settle: 1.5)
        audit("Tes jours, très grand texte", app)
        pickLevel("Calme", in: app)
        shot("212a-xl-tes-jours-calme", settle: 0.6)
        app.swipeUp()
        shot("212b-xl-tes-jours-bas")
    }

    /// Objectif du plan en très grand texte (Dynamic Type « Accessibilité XL ») : carte, feuille « Objectif »
    /// et « Plan recalculé ». Le plan est créé par les mêmes étapes, sans capture.
    @MainActor
    func testCapturesObjectifGrandTexte() {
        let app = launchDemo(plan: nil, arguments: ["-UIPreferredContentSizeCategoryName",
                                                    "UICTContentSizeCategoryAccessibilityXL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        guard createPlan(app, capture: false), openEditPlan(app, capture: false) else { return }
        let goalCard = app.buttons["objectif-du-plan"].firstMatch
        if goalCard.waitForExistence(timeout: 3) {
            shot("29x1-objectif-carte-vide")
            audit("Objectif (grand texte) — carte", app)
        }
        editGoal(app, sheet: "29x2-objectif", deduction: "29x3-objectif-deduction",
                 recalculated: "29x4-plan-recalcule", recalculatedBottom: "29x5-plan-recalcule-bas",
                 after: "29x6-objectif-carte")
    }

    // MARK: Étapes partagées

    /// Premier lancement (#289) : les questions du coach, le résumé, puis le plan créé. `capture` : captures et audits.
    @MainActor
    private func createPlan(_ app: XCUIApplication, capture: Bool) -> Bool {
        func shot(_ name: String) { if capture { self.shot(name, settle: 0.8) } }
        func audit(_ screen: String) { if capture { self.audit(screen, app) } }
        let next = app.buttons["suite-question"]
        func answer(_ name: String, _ choices: [String], question: String) {
            for c in choices where !tap(c, in: app) { note("Choix « \(c) » introuvable (#289)") }
            shot(name); audit(question)
            guard next.waitForExistence(timeout: 5) else { note("Suite introuvable : \(question)"); return }
            next.tap()
            Thread.sleep(forTimeInterval: 0.7)
        }
        if app.buttons["on-y-va"].waitForExistence(timeout: 10) {
            _ = app.buttons["on-y-va"].wait(for: \.isHittable, toEqual: true, timeout: 8)
            shot("250-bienvenue"); audit("Bienvenue")
            app.buttons["on-y-va"].tap()
            Thread.sleep(forTimeInterval: 0.7)
        } else {
            _ = tap("Créer mon plan", in: app)
        }
        answer("251-objectif", ["Préparer une course"], question: "Objectif")
        answer("252-distance", ["Semi"], question: "Distance")
        answer("253-relief", ["Des côtes"], question: "Relief")
        // La flèche du calendrier n'a pas le même nom selon la version d'iOS : on la vise par sa place.
        func nextMonth() {
            app.datePickers.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0)).withOffset(CGVector(dx: 0, dy: 22)).tap()
            Thread.sleep(forTimeInterval: 0.6)
        }
        _ = app.datePickers.firstMatch.waitForExistence(timeout: 5)
        for _ in 0..<3 { nextMonth() }
        app.datePickers.firstMatch.buttons.matching(NSPredicate(format: "label CONTAINS ' 14 '")).firstMatch.tap()
        answer("254-date", [], question: "Date")
        // Une course officielle en plus (#177) : dans un mois, bien avant l'objectif.
        shot("254b-courses"); audit("Courses officielles")
        let addRace = app.buttons["ajouter-course"].firstMatch
        if addRace.waitForExistence(timeout: 3) {
            addRace.tap()
            Thread.sleep(forTimeInterval: 0.7)
            answer("254c-course-distance", [], question: "Distance de la course")
            answer("254d-course-relief", ["Plat"], question: "Relief de la course")
            nextMonth()
            app.datePickers.firstMatch.buttons.matching(NSPredicate(format: "label CONTAINS ' 14 '")).firstMatch.tap()
            answer("254e-course-date", [], question: "Date de la course")
        }
        answer("254f-courses-liste", [], question: "Courses ajoutées")
        answer("255-sports", ["Martial cross", "Renfo"], question: "Sports")
        answer("256-martial", ["En cours"], question: "Martial cross")
        answer("257-cours", ["jeudi"], question: "Jour du cours")
        answer("258-jours", ["mardi", "samedi", "dimanche"], question: "Jours")
        answer("259-materiel", ["Haltères", "Une salle de sport"], question: "Matériel")
        answer("260-zones", ["Genou"], question: "Zones")
        answer("261-effort", ["Comme il faut"], question: "Effort")
        shot("262-resume"); audit("Résumé")
        app.swipeUp()
        shot("263-resume-bas")
        guard tap("Crée mon plan", in: app) else { note("« Crée mon plan » introuvable"); return false }
        Thread.sleep(forTimeInterval: 2.5)
        shot("264-creation")
        guard app.buttons["commencer"].waitForExistence(timeout: 20) else { note("« Commencer » introuvable"); return false }
        Thread.sleep(forTimeInterval: 1.4)
        shot("265-pret"); audit("Plan prêt")
        app.buttons["commencer"].tap()
        shot("266-accueil")
        return true
    }

    /// Réglages › « Modifier le plan ». `capture` : captures et audit de l'écran.
    @MainActor
    private func openEditPlan(_ app: XCUIApplication, capture: Bool) -> Bool {
        let settingsTab = app.buttons["reglages"].firstMatch
        if settingsTab.waitForExistence(timeout: 5) { settingsTab.tap() } else { note("Onglet Réglages introuvable") }
        Thread.sleep(forTimeInterval: 0.8)
        let editRow = app.buttons["modifier-le-plan-reglages"].firstMatch
        for _ in 0..<4 where !(editRow.exists && editRow.isHittable) { app.swipeUp() }
        Thread.sleep(forTimeInterval: 0.6)
        if capture { shot("29h-plan-modifier-le-plan") }
        guard editRow.waitForExistence(timeout: 3) else {
            note("Ligne « Modifier le plan » introuvable")
            return false
        }
        editRow.tap()
        Thread.sleep(forTimeInterval: 0.8)
        if capture {
            shot("29c2-modifier-le-plan")
            audit("Modifier le plan", app)
        }
        return true
    }

    /// Objectif du plan (#177) : carte, feuille « Objectif » (10 km vallonné), puis « Plan recalculé » et la carte.
    @MainActor
    private func editGoal(_ app: XCUIApplication, sheet: String, deduction: String, recalculated: String,
                          recalculatedBottom: String? = nil, after: String) {
        let goalCard = app.buttons["objectif-du-plan"].firstMatch
        guard goalCard.waitForExistence(timeout: 3) else {
            note("Carte de l'objectif absente")
            return
        }
        goalCard.tap()
        Thread.sleep(forTimeInterval: 0.8)
        shot(sheet)
        audit("Objectif", app)
        _ = tap("10 km", in: app)
        _ = tap("Des côtes", in: app)
        app.swipeUp()
        shot(deduction)
        guard tap("Enregistrer", in: app) else { return }
        Thread.sleep(forTimeInterval: 3)
        shot(recalculated)
        audit("Plan recalculé", app)
        if let recalculatedBottom {
            app.swipeUp()
            shot(recalculatedBottom)
        }
        _ = tap("OK", in: app)
        Thread.sleep(forTimeInterval: 0.8)
        shot(after)
    }

    // MARK: Outils

    /// Attend qu'un réglage du plan soit touchable (page précédente fermée, 10 s au plus) ;
    /// sinon ferme la page restée ouverte avec la flèche.
    @MainActor
    private func waitUntilHittable(_ element: XCUIElement, app: XCUIApplication) {
        let deadline = Date.now.addingTimeInterval(10)
        while !(element.exists && element.isHittable) && Date.now < deadline { Thread.sleep(forTimeInterval: 0.5) }
        if !(element.exists && element.isHittable) {
            note("Page restée ouverte : fermée avec la flèche")
            let cancel = app.navigationBars.buttons.firstMatch
            if cancel.exists { cancel.tap(); Thread.sleep(forTimeInterval: 1) }
        }
    }

    /// Assistant : « Continuer » en bas de l'écran.
    @MainActor
    private func next(_ app: XCUIApplication) {
        let button = app.buttons["Continuer"].firstMatch
        if button.waitForExistence(timeout: 5), button.isEnabled {
            Thread.sleep(forTimeInterval: 0.5)   // après un défilement : l'appui ne doit pas seulement l'arrêter
            button.tap()
            Thread.sleep(forTimeInterval: 0.6)
        } else {
            note("« Continuer » indisponible")
        }
    }

    @MainActor
    private func back(_ app: XCUIApplication) {
        // Une page ouverte depuis une carte a sa croix, les autres la barre du système.
        let cross = app.buttons.matching(identifier: "fermer-page").allElementsBoundByIndex.last { $0.isHittable }
        let button = cross ?? app.navigationBars.buttons.firstMatch
        if button.waitForExistence(timeout: 5) { button.tap() }
        Thread.sleep(forTimeInterval: 0.6)
    }

    /// Audit d'accessibilité d'Apple sur l'écran affiché. Les problèmes sont listés dans le
    /// rapport, sans faire échouer le test.
    @MainActor
    private func audit(_ screen: String, _ app: XCUIApplication) {
        var found: [String] = []
        do {
            try app.performAccessibilityAudit { issue in
                var line = "- **\(Self.label(issue.auditType))** : \(issue.compactDescription)"
                if let element = issue.element, element.exists {
                    let name = element.label.isEmpty ? element.identifier : element.label
                    if !name.isEmpty { line += " — « \(name.prefix(60)) »" }
                }
                found.append(line)
                return true
            }
        } catch {
            found.append("- Audit impossible : \(error.localizedDescription)")
        }
        // Publié tout de suite, écran par écran : un échec plus loin dans le test ne fait plus perdre l'audit.
        let report = XCTAttachment(string: "### \(screen)\n"
            + (found.isEmpty ? "- Rien à signaler." : Array(Set(found)).sorted().joined(separator: "\n")))
        report.name = "audit"
        report.lifetime = .keepAlways
        add(report)
    }

    private static func label(_ type: XCUIAccessibilityAuditType) -> String {
        switch type {
        case .contrast: return "Contraste"
        case .elementDetection: return "Élément non détecté"
        case .hitRegion: return "Zone tactile trop petite"
        case .sufficientElementDescription: return "Libellé VoiceOver insuffisant"
        case .dynamicType: return "Taille de texte non réglable"
        case .textClipped: return "Texte coupé"
        case .trait: return "Rôle VoiceOver"
        default: return "Autre"
        }
    }

    /// Ouvre une séance depuis l'accueil : sa pastille (`jour-…`), puis sa ligne ou le chevron de la carte. Cherche aussi dans les deux semaines suivantes.
    @MainActor
    func openSession(_ text: String, in app: XCUIApplication) -> Bool {
        _ = dots(in: app).firstMatch.waitForExistence(timeout: 30)
        for page in 0..<3 {
            let dot = sessionDot(text, in: app)
            if dot.waitForExistence(timeout: 2) {
                scrollToTop(app)
                if dot.isHittable { dot.tap(); Thread.sleep(forTimeInterval: 0.6) }
                if openRow(text, in: app, timeout: 1) { return true }
                let detail = app.buttons["detail-carte"].firstMatch
                // La carte s'agrandit en page.
                if detail.exists { detail.tap(); Thread.sleep(forTimeInterval: 1); return true }
            }
            if page < 2, !swipeWeek(left: true, in: app) { break }
        }
        note("Séance introuvable : « \(text) »")
        return false
    }

    /// Le crayon du détail ouvre « Adapter ».
    @MainActor
    private func tapAdapt(in app: XCUIApplication) -> Bool {
        let button = app.buttons["adapter"].firstMatch
        guard button.waitForExistence(timeout: 5) else { note("« Adapter » introuvable"); return false }
        button.tap()
        Thread.sleep(forTimeInterval: 0.6)
        return true
    }

    /// Lien qui ouvre la séance (`seance-<id>`) : son identifiant (plan d'exemple) ou son libellé désigne la
    /// séance. Amené à l'écran (sans passer sous la barre d'onglets), puis touché.
    @MainActor
    private func openRow(_ text: String, in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let ids = DemoPlan.sessionIds(titled: text).map { "seance-\($0)" }
        let rows = app.buttons.matching(NSPredicate(
            format: "identifier IN %@ OR (identifier BEGINSWITH 'seance-' AND label CONTAINS[c] %@)", ids, text))
        guard rows.firstMatch.waitForExistence(timeout: timeout) else { return false }
        let row = rows.firstMatch
        // Petit iPhone (#95) : la ligne peut être sous le bord de l'écran ; petits glissements vers elle.
        for _ in 0..<6 where !row.isHittable || row.frame.maxY > app.frame.maxY * 0.85
                             || row.frame.minY < app.frame.minY + 60 {
            let up = row.frame.midY > app.frame.midY
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.65 : 0.35))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.4 : 0.6))
            from.press(forDuration: 0.05, thenDragTo: to)
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard row.isHittable else {
            note("Ligne de séance hors écran : « \(text) »")
            return false
        }
        Thread.sleep(forTimeInterval: 0.3)   // laisser le défilement s'arrêter : sinon l'appui ne fait que le stopper
        row.tap()
        return true
    }

    /// Pastilles de la semaine affichée (les autres semaines sont cachées à l'accessibilité).
    @MainActor
    private func dots(in app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'jour-'"))
    }

    /// Pastille de la semaine affichée dont une séance a `text` dans son titre.
    @MainActor
    private func sessionDot(_ text: String, in app: XCUIApplication) -> XCUIElement {
        dots(in: app).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    /// Remonte en haut de l'accueil, où se trouve le carrousel des semaines.
    @MainActor
    private func scrollToTop(_ app: XCUIApplication) {
        let dot = dots(in: app).firstMatch
        for _ in 0..<5 where !(dot.exists && dot.isHittable && dot.frame.minY > app.frame.minY + 80) {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
            from.press(forDuration: 0.05, thenDragTo: to)
            Thread.sleep(forTimeInterval: 0.4)
        }
    }

    /// Fait glisser le carrousel d'une semaine, sur la rangée des pastilles. Renvoie false sans carrousel.
    @MainActor
    @discardableResult
    private func swipeWeek(left: Bool, in app: XCUIApplication) -> Bool {
        scrollToTop(app)
        let arrow = app.buttons[left ? "Semaine suivante" : "Semaine précédente"].firstMatch
        guard arrow.exists, arrow.isHittable else { return false }
        arrow.tap()
        Thread.sleep(forTimeInterval: 0.8)
        return true
    }
}
