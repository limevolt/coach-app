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
        guard openSession("Fractionné", in: app), tap("Adapter", in: app), tap("Escaliers", in: app) else {
            return note("Alerte douleur : « Adapter » › « Escaliers » introuvable")
        }
        shot("61a-adapter-escaliers-douleur")
        audit("Adapter — escaliers et douleur", app)
    }

    /// Lundi de cette semaine.
    static var monday: Date {
        Calendar(identifier: .iso8601).dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
    }

    @MainActor
    func testCaptures() {
        // 1. Accueil, séance du jour
        var app = launchDemo(plan: DemoPlan.json())
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("01-accueil")
        audit("Accueil", app)
        app.swipeUp()
        shot("02-accueil-bas")
        app.swipeDown()

        // 2. Détail d'une course, puis d'un renfo
        if openSession("Footing", in: app) {
            shot("03-seance-course")
            audit("Séance course", app)
            // Défilement depuis la liste (un geste sur un bouton ne fait pas défiler) : barre du haut sur fond (#64).
            app.scrollViews.firstMatch.swipeUp()
            shot("04-seance-course-bas")
            back(app)
        }
        if openSession("Renfo A", in: app) {
            shot("05-seance-renfo")
            audit("Séance renfo", app)
            app.swipeUp()
            shot("06-seance-renfo-bas")
            app.swipeDown()
            // « Démarrer » avec une montre (#142) : la séance part sur la montre et l'iPhone ouvre le suivi.
            // En mode démo, la montre ne répond jamais : après 10 s, « Continuer sur l'iPhone seul ».
            if tap("Démarrer", in: app) {
                shot("06b-attente-montre", settle: 1.5)
                let alone = app.buttons["Continuer sur l'iPhone seul"].firstMatch
                if alone.waitForExistence(timeout: 15) {
                    shot("06b2-montre-sans-reponse", settle: 0.5)
                    audit("Attente de la montre", app)
                    alone.tap()
                    // Renfo guidé sur l'iPhone : « Prêt ? », série, puis repos avec correction des reps.
                    shot("06f-renfo-pret", settle: 1)
                    shot("06g-renfo-serie", settle: 5)
                    audit("Renfo guidé — série", app)
                    if tap("Série faite", in: app) {
                        shot("06h-renfo-repos", settle: 1)
                        audit("Renfo guidé — repos", app)
                    }
                    let close = app.buttons["Quitter la séance"].firstMatch
                    if close.waitForExistence(timeout: 3) {
                        close.tap()
                        _ = tap("Abandonner", in: app)
                    }
                } else {
                    note("Renfo : « Continuer sur l'iPhone seul » introuvable")
                }
            }
            // Retour sur le détail : « En cours sur ta montre » (#5) et « Sans la montre ».
            shot("06b-seance-en-cours-montre", settle: 1)
            back(app)
        }
        // Circuit : détail en vignettes (#129) et séance guidée sur l'iPhone (#130)
        if openSession("Circuit découverte", in: app) {
            shot("06c-seance-circuit")
            audit("Séance circuit", app)
            // Contenu différent à chaque tour (#157) : une ligne par tour, on en ouvre une.
            if tap("Tour 2,", in: app) {
                shot("06c2-circuit-tour-ouvert", settle: 0.5)
                app.swipeUp()
                shot("06c3-circuit-tour-ouvert-suite", settle: 0.5)
                _ = tap("Tour 2,", in: app)
            }
            if tap("Sans la montre", in: app) {
                shot("06d-guidee-pret", settle: 1.5)
                shot("06e-guidee-effort", settle: 12)
                let close = app.buttons["Quitter la séance"].firstMatch
                if close.waitForExistence(timeout: 3) {
                    close.tap()
                    _ = tap("Abandonner", in: app)
                }
            } else {
                note("« Sans la montre » introuvable")
            }
            back(app)
        }
        // Très fatigué après le footing du jour : le renfo de demain en version légère (#44, B2)
        if openSession("Footing", in: app), tap("Je l'ai faite", in: app) {
            _ = tap("Dur, 8", in: app)
            if tap("Très fatigué", in: app) { shot("55-retour-fatigue") }
            _ = tap("Plus tard", in: app)
            back(app)
        }

        // Barre d'onglets de Coach (#64) : pas de barre native sur un écran ouvert depuis l'accueil,
        // et ré-appui sur « Plan » = retour à l'accueil.
        if openSession("Footing", in: app) {
            if app.tabBars.count > 0 { note("Barre d'onglets native visible sur la séance (#64)") }
            if !app.buttons["onglet-Plan"].exists { note("Barre d'onglets de Coach absente sur la séance (#64)") }
            app.buttons["onglet-Plan"].tap()
            if !app.staticTexts["Cette semaine"].waitForExistence(timeout: 5) {
                note("Ré-appui sur Plan : pas de retour à l'accueil (#64)")
                back(app)
            }
        }

        // 3. Les autres onglets
        for (index, tab) in ["Libre", "Réglages"].enumerated() {
            let item = app.buttons["onglet-\(tab)"]
            guard item.waitForExistence(timeout: 5) else {
                note("Onglet introuvable : \(tab)")
                continue
            }
            item.tap()
            shot("0\(7 + index)-onglet-\(tab.lowercased().folding(options: .diacriticInsensitive, locale: nil))")
            audit("Onglet \(tab)", app)
            // Bas des Réglages : version et numéro de build (#143).
            if tab == "Réglages" {
                app.swipeUp()
                shot("08b-reglages-version")
            }
        }

        // 4a. Accueil : séance du jour faite (#40, carte « Fait aujourd'hui »)
        app = launchDemo(plan: DemoPlan.json(), done: [DemoPlan.sessionIds[0]])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("10b-accueil-fait")

        // 4a bis. Course du jour enregistrée par la montre : chiffres, ressenti d'un appui, mot du coach (#154).
        // (Lancée depuis Coach, #236 : reliée d'office ; une course d'une autre app resterait en gris.)
        app = launchDemo(plan: DemoPlan.json(), activities: ["0:running:52:141:\(DemoPlan.sessionIds[0])"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("10c-accueil-ressenti", settle: 1)
        let soutenu = app.buttons["Soutenu, 6 sur 10"].firstMatch
        if soutenu.waitForExistence(timeout: 5) {
            soutenu.tap()
            shot("10d-accueil-mot-du-coach", settle: 2)
            audit("Accueil, mot du coach", app)
        } else {
            note("Ressenti introuvable sur l'accueil (#154)")
        }
        // Même carte en très grand texte : les 5 boutons passent en colonne.
        app = launchDemo(plan: DemoPlan.json(), activities: ["0:running:52:141:\(DemoPlan.sessionIds[0])"],
                         arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        app.swipeUp()
        shot("10e-accueil-ressenti-grand-texte", settle: 1)
        if app.buttons["Soutenu, 6 sur 10"].firstMatch.waitForExistence(timeout: 5) {
            app.buttons["Soutenu, 6 sur 10"].firstMatch.tap()
            shot("10f-accueil-mot-du-coach-grand-texte", settle: 2)
        }

        // 4b. Séances Santé d'une autre app (#54) : squash aujourd'hui (course prévue), randonnée hier.
        // La randonnée reste dans la semaine affichée, même un lundi.
        let hikeOffset = Calendar.current.component(.weekday, from: .now) == 2 ? 0 : -1
        app = launchDemo(plan: DemoPlan.json(), activities: ["0:squash:55:152", "\(hikeOffset):hiking:100:112"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("39-accueil-avant-seance-du-jour")
        app.swipeUp()
        shot("40-accueil-en-plus")
        audit("Accueil — activités en plus", app)
        if tap("aujourd'hui · 55 min", in: app) {
            shot("41-activite-squash")
            audit("Activité en plus", app)
            if tap("Compter comme séance du jour", in: app) {
                shot("42-activite-seance-du-jour")
                back(app)
                app.swipeDown()
                shot("43-accueil-seance-du-jour")
                // Toucher un autre jour : l'anneau suit, la carte montre ce jour (#54).
                // (Le lundi, la randonnée tombe aujourd'hui : capture sautée.)
                if hikeOffset != 0, tap("En plus : randonnée", in: app) {
                    Thread.sleep(forTimeInterval: 0.4)
                    shot("44-accueil-autre-jour")
                    audit("Accueil — autre jour", app)
                }
            }
        }

        // 4. Accueil un jour de repos, avec des séances faites
        app = launchDemo(plan: DemoPlan.json(firstOffset: -2), done: Array(DemoPlan.sessionIds.prefix(2)))
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("10-accueil-repos")
        // Séance faite : ressenti + menu « Marquer comme non faite » (#13)
        if openSession("Footing", in: app) {
            app.swipeUp()
            shot("14-seance-faite")
            let more = app.buttons["Plus d'options"]
            if more.waitForExistence(timeout: 5) {
                more.tap()
                shot("15-seance-faite-menu")
            } else {
                note("Bouton « Plus d'options » introuvable")
            }
        }

        // Jour de repos : « Générer une séance » (#159), puis la séance proposée et ajoutée.
        app = launchDemo(plan: DemoPlan.json(firstOffset: -2), done: Array(DemoPlan.sessionIds.prefix(2)))
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        if tap("Générer une séance", in: app) {
            shot("10g-generer-choix", settle: 1)
            // Par identifiant : « Renfo » se trouve aussi sur l'accueil, derrière la feuille.
            let renfo = app.descendants(matching: .any)["activite-strength"].firstMatch
            if renfo.waitForExistence(timeout: 5) { renfo.tap() } else { note("Tuile « Renfo » introuvable") }
            shot("10h-generer-renfo-choisi", settle: 0.5)
            audit("Générer — choix", app)
            if tap("Proposer une séance", in: app) {
                shot("10i-generer-proposition", settle: 1)
                audit("Générer — proposition", app)
                if tap("Ajouter au", in: app) {
                    shot("10j-accueil-seance-generee", settle: 1.5)
                }
            }
        }

        // Semaines suivantes (#164) : plan de 3 semaines, on fait glisser la semaine.
        app = launchDemo(plan: DemoPlan.json { sessions in
            let first = sessions
            for week in 1...2 {
                for var s in first {
                    s["id"] = "\(s["id"] ?? "s")-w\(week)"
                    if let d = s["date"] as? String, let date = Self.dayFormat.date(from: d),
                       let moved = Calendar.current.date(byAdding: .day, value: 7 * week, to: date) {
                        s["date"] = Self.dayFormat.string(from: moved)
                    }
                    sessions.append(s)
                }
            }
        })
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        let title = app.staticTexts["Cette semaine"].firstMatch
        if title.waitForExistence(timeout: 10) {
            title.swipeLeft()
            shot("10k-accueil-semaine-suivante", settle: 1)
            audit("Accueil — semaine suivante", app)
            if tap("Aujourd'hui", in: app, timeout: 3) {
                shot("10l-accueil-retour-semaine", settle: 1)
            }
        } else {
            note("Titre « Cette semaine » introuvable")
        }

        // Deuxième douleur au même endroit : conseil du coach sur l'accueil (#44, B2)
        app = launchDemo(plan: DemoPlan.json(firstOffset: -2), done: Array(DemoPlan.sessionIds.prefix(2)), pain: "knee")
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        // Défilement court : le titre du conseil reste visible, même sur petit iPhone.
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        shot("50-accueil-conseil-douleur")
        audit("Accueil — conseil douleur", app)

        // Séance passée non faite : « Pas encore faite » avec « Adapter » (#21)
        app = launchDemo(plan: DemoPlan.json(firstOffset: -3))
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        if openSession("Footing", in: app) {
            shot("16-seance-manquee")
            // « Je l'ai faite » → feuille « Ton retour » (#44, B2)
            if tap("Je l'ai faite", in: app) {
                shot("51-retour")
                audit("Ton retour", app)
                if tap("Douleur", in: app) {
                    _ = tap("Genou", in: app)
                    shot("52-retour-douleur")
                    _ = tap("Douleur marquée", in: app)
                    shot("53-retour-douleur-marquee")
                    _ = tap("Douleur", in: app)
                }
                if tap("Séance raccourcie", in: app) {
                    shot("54-retour-raccourcie")
                }
                _ = tap("Très fatigué", in: app)
                // Retour avec douleur marquée au genou enregistré : « Ce que le coach a changé » sur le détail.
                // (`tap` fait défiler la feuille : pas de glissement vers le bas, qui la fermerait.)
                _ = tap("Séance raccourcie", in: app)
                _ = tap("Très fatigué", in: app)
                _ = tap("Douleur", in: app)
                if tap("Enregistrer", in: app) {
                    Thread.sleep(forTimeInterval: 1.0)
                    app.swipeUp()
                    shot("56-seance-apres-retour")
                    audit("Séance après le retour", app)
                }
            }
        }

        // « Adapter » une course : onglets (#74), genre de course (#73), jours libres
        app = launchDemo(plan: DemoPlan.json())
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        if openSession("Fractionné", in: app) {
            if tap("Adapter", in: app) {
                Thread.sleep(forTimeInterval: 0.6)
                shot("60-adapter-course")
                audit("Adapter", app)
                // Durée de la séance (#1) : 15 min explosif, 1 h volume.
                if tap("15 min", in: app) {
                    shot("60a-adapter-duree-15")
                }
                if tap("1 h", in: app) {
                    shot("60b-adapter-duree-60")
                }
                if tap("Escaliers", in: app) {
                    shot("61-adapter-escaliers")
                }
                if tap("Renfo", in: app) {
                    shot("62-adapter-renfo")
                }
                app.swipeUp()
                shot("63-adapter-jours")
            } else {
                note("Bouton « Adapter » introuvable")
            }
        }
        // « Adapter » en très grand texte : onglets empilés, tuiles de jour qui grandissent (revue #74)
        app = launchDemo(plan: DemoPlan.json(),
                         arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        if openSession("Fractionné", in: app), tap("Adapter", in: app) {
            Thread.sleep(forTimeInterval: 0.6)
            shot("64-adapter-grand-texte")
            if tap("15 min", in: app) {
                shot("64a-adapter-duree-grand-texte")
            }
            app.swipeUp()
            shot("65-adapter-grand-texte-suite")
            audit("Adapter — grand texte", app)
        }

        // Circuit dont le contenu change à chaque tour, en très grand texte (#157) : durée sous « Tour N »,
        // vignettes sur une colonne. À la plus grande taille (XXXL).
        app = launchDemo(plan: DemoPlan.json(),
                         arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        if openSession("Circuit découverte", in: app), tap("Tour 1,", in: app) {
            Thread.sleep(forTimeInterval: 0.6)
            shot("06c4-circuit-grand-texte")
            app.swipeUp()
            shot("06c5-circuit-grand-texte-suite")
            audit("Séance circuit — grand texte", app)
        }

        // Renfo guidé en très grand texte (#142) : seul le visuel rétrécit, les boutons restent visibles.
        app = launchDemo(plan: DemoPlan.json(),
                         arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        if openSession("Renfo A", in: app), tap("Sans la montre", in: app) {
            shot("06i-renfo-serie-grand-texte", settle: 7)
            audit("Renfo guidé — grand texte", app)
        } else {
            note("Renfo en grand texte : « Sans la montre » introuvable")
        }

        // « Sans matériel » sur un renfo (#149) : le soulevé de terre roumain aux haltères devient la version
        // sur une jambe, avec ses propres consignes et sa propre animation (jamais celles aux haltères).
        app = launchDemo(plan: DemoPlan.json { sessions in
            guard let i = sessions.firstIndex(where: { $0["id"] as? String == "demo-s2" }),
                  var strength = sessions[i]["strength"] as? [String: Any],
                  var exercises = strength["exercises"] as? [[String: Any]] else { return }
            exercises.insert(["name": "Soulevé de terre roumain", "sets": 3, "reps": 10, "weightKg": 12,
                              "restSec": 90, "animation": "rdl"], at: 0)
            strength["exercises"] = exercises
            sessions[i]["strength"] = strength
        })
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        if openSession("Renfo A", in: app), tap("Adapter", in: app) {
            Thread.sleep(forTimeInterval: 0.6)
            if tap("Sans matériel", in: app) {
                shot("66-adapter-sans-materiel")
                if tap("Faire sans matériel", in: app) {
                    shot("67-renfo-sans-materiel", settle: 1.5)
                    if tap("sur une jambe", in: app) {
                        shot("68-fiche-rdl-une-jambe", settle: 2)
                        audit("Fiche — soulevé de terre roumain sur une jambe", app)
                        app.swipeUp()
                        shot("69-fiche-rdl-une-jambe-bas")
                    }
                }
            }
        } else {
            note("Sans matériel : « Adapter » introuvable sur le renfo")
        }

        // Séance en cours sur la montre (#146) : le suivi s'ouvre ; fermé, un bandeau permet d'y revenir.
        app = launchDemo(plan: DemoPlan.json(), watchSession: "demo-s2")
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        let closeMirror = app.buttons["Quitter la séance"].firstMatch
        if closeMirror.waitForExistence(timeout: 10) {
            shot("06j-suivi-ouvert-tout-seul", settle: 1)
            closeMirror.tap()
            let banner = app.buttons["bandeau-seance-en-cours"].firstMatch
            if banner.waitForExistence(timeout: 5) {
                shot("06k-bandeau-seance-en-cours", settle: 1)
                audit("Bandeau séance en cours", app)
                _ = tap("Libre", in: app)
                shot("06l-bandeau-onglet-libre", settle: 1)
                banner.tap()
                if closeMirror.waitForExistence(timeout: 5) {
                    shot("06m-suivi-rouvert", settle: 1)
                    // Détail de la séance pendant qu'elle tourne : bandeau, « En cours sur ta montre »,
                    // ni « Sans la montre », ni « Adapter », ni « Je l'ai faite ».
                    closeMirror.tap()
                    _ = tap("Plan", in: app)
                    // La ligne « Renfo A » de la liste (pas le bandeau, qui porte aussi ce nom).
                    let row = app.buttons["seance-demo-s2"].firstMatch
                    if row.waitForExistence(timeout: 5) {
                        for _ in 0..<4 where !row.isHittable {
                            app.swipeUp(velocity: .slow)
                            Thread.sleep(forTimeInterval: 0.3)
                        }
                        row.tap()
                        if closeMirror.waitForExistence(timeout: 2) { note("06n : le suivi s'est ouvert au lieu du détail") }
                        shot("06n-detail-seance-en-cours", settle: 1)
                    } else {
                        note("Ligne « Renfo A » introuvable avec le bandeau")
                    }
                }
            } else {
                note("Bandeau « séance en cours » introuvable")
            }
        } else {
            note("Suivi de la séance en cours sur la montre : pas ouvert")
        }

        // Course lancée depuis l'iPhone (#152) : page « Course en cours », bandeau une fois fermée, « Course terminée ».
        app = launchDemo(plan: DemoPlan.json())
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        if tap("Démarrer", in: app) {
            let close = app.buttons["Fermer"].firstMatch
            if close.waitForExistence(timeout: 5) {
                shot("06o-course-en-cours", settle: 1)
                audit("Course en cours", app)
                close.tap()
                let banner = app.buttons["bandeau-seance-en-cours"].firstMatch
                if banner.waitForExistence(timeout: 5) {
                    shot("06p-bandeau-course-en-cours", settle: 1)
                    banner.tap()
                    if tap("Course terminée", in: app) {
                        shot("06q-course-terminee", settle: 1)
                    }
                } else {
                    note("Bandeau « Course en cours » introuvable")
                }
            } else {
                note("Page « Course en cours » pas ouverte")
            }
        }

        // 5. Accueil en très grande taille de texte
        app = launchDemo(plan: DemoPlan.json(),
                         arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("11-accueil-grand-texte")
        app.swipeUp()
        shot("12-accueil-grand-texte-bas")
        app.swipeDown()
        if openSession("Footing", in: app), tap("Je l'ai faite", in: app) {
            _ = tap("Douleur", in: app)
            shot("57-retour-grand-texte")
            app.swipeUp()
            shot("58-retour-grand-texte-bas")
        }

        // 5b. Récupération du matin (#186) : fractionné du jour allégé (réglage activé), circuit corsé,
        // puis la section des réglages.
        // Circuit du jour à 4 tours : un tour de plus possible quand on est bien récupéré.
        app = launchDemo(plan: DemoPlan.json(firstOffset: -5) { sessions in
            for i in sessions.indices where sessions[i]["type"] as? String == "circuit" {
                if var c = sessions[i]["circuit"] as? [String: Any] { c["rounds"] = 4; sessions[i]["circuit"] = c }
            }
        }, recovery: "fresh")
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("59c-recuperation-corsee", settle: 2)
        app = launchDemo(plan: DemoPlan.json(firstOffset: -3), recovery: "low")
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("59-recuperation-allegee", settle: 2)
        audit("Accueil — récupération", app)
        if tap("Garder le plan prévu", in: app) { shot("59b-recuperation-plan-garde", settle: 1.5) }
        // Réglage désactivé : l'encadré propose « Alléger », sans rien changer ; puis en très grand texte.
        app = launchDemo(plan: DemoPlan.json(firstOffset: -3), recovery: "low", arguments: ["-recoveryAuto", "NO"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("59e-recuperation-proposee", settle: 2)
        app = launchDemo(plan: DemoPlan.json(firstOffset: -3), recovery: "low",
                         arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        app.swipeUp()
        shot("59f-recuperation-grand-texte", settle: 1.5)
        let settings = app.buttons["onglet-Réglages"]
        if settings.waitForExistence(timeout: 5) {
            settings.tap()
            if app.staticTexts["Récupération"].waitForExistence(timeout: 5) == false { app.swipeUp() }
            shot("59d-reglages-recuperation", settle: 1)
        }

        // 5c. Séance test (#168, lot 3) : carte du jour avec le record à battre, puis le résultat (record,
        // premier test, test moins bon). Temps fictifs.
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
        app = launchDemo(plan: testPlan, runTests: [845, 822])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("60a-accueil-seance-test", settle: 2)
        audit("Accueil — séance test", app)
        app = launchDemo(plan: DemoPlan.json(), runTests: [845, 822, 798], arguments: ["-runTestResult"])
        _ = app.buttons["Terminer"].waitForExistence(timeout: 30)
        shot("60b-resultat-test-record", settle: 1.5)
        audit("Résultat du test", app)
        app = launchDemo(plan: DemoPlan.json(), runTests: [845], arguments: ["-runTestResult"])
        _ = app.buttons["Terminer"].waitForExistence(timeout: 30)
        shot("60c-resultat-premier-test", settle: 1.5)
        app = launchDemo(plan: DemoPlan.json(), runTests: [845, 798, 807], arguments: ["-runTestResult"])
        _ = app.buttons["Terminer"].waitForExistence(timeout: 30)
        shot("60d-resultat-test-moins-bon", settle: 1.5)
        app = launchDemo(plan: DemoPlan.json(), runTests: [845, 822, 798],
                         arguments: ["-runTestResult", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        _ = app.buttons["Terminer"].waitForExistence(timeout: 30)
        shot("60e-resultat-test-grand-texte", settle: 1.5)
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
        if tap("aujourd'hui · 12 min", in: app) {
            shot("72-principale-activite-grise")
            if tap("Compter comme séance du jour", in: app) {
                shot("73-principale-marquee", settle: 1.5)
                audit("Activité — séance du jour", app)
                back(app)
                app.swipeDown()
                shot("74-principale-accueil-faite")
                // Retour sur l'activité (« Voir le détail » de la carte du jour), puis « Retirer ».
                if tap("Voir le détail", in: app) {
                    if !button("Retirer", in: app).waitForExistence(timeout: 3) { _ = tap("Remplacée par", in: app) }
                    shot("76-principale-activite-avant-retrait")
                    if tap("Retirer", in: app) {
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
        if tap("aujourd'hui · 12 min", in: app) {
            shot("81-deuxieme-activite-bouton-discret")
            if tap("Compter comme séance du jour", in: app) {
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
        guard tap("aujourd'hui · 40 min", in: app) else { return }
        shot("93-type-activite")
        guard tap("Type d'activité", in: app) else { return }
        shot("94-type-choix")
        guard tap("Escaliers", in: app) else { return }
        shot("95-type-corrige", settle: 1.5)
    }

    /// Pas dispo un jour, ou autre sport (#232) : la feuille, puis la carte du jour libéré.
    @MainActor
    func testCapturesPasDispo() throws {
        let app = launchDemo(plan: DemoPlan.json())
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        guard tap("Actions du plan", in: app), tap("Pas dispo un jour", in: app) else { return }
        shot("98-pas-dispo")
        audit("Pas dispo", app)
        _ = tap("Sport dur", in: app)
        shot("99-pas-dispo-sport-dur")
        guard tap("Appliquer", in: app) else { return }
        shot("100-pas-dispo-applique", settle: 1.5)
        guard tap("Reprendre le plan prévu", in: app) else { return }
        shot("101-pas-dispo-annule", settle: 1.5)
        audit("Pas dispo — accueil", app)
    }

    /// Mini-séance d'un jour de repos (#205) : proposée, aperçu, faite en partie, ressenti, option du plan.
    @MainActor
    func testCapturesMiniSeance() throws {
        let plan = DemoPlan.json(firstOffset: 1) { $0 = $0.filter { $0["type"] as? String == "run" } }
        let app = launchDemo(plan: plan, arguments: ["-restDayMini"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        shot("104-mini-proposee")
        audit("Mini-séance — accueil", app)
        guard tap("Voir la mini-séance", in: app) else { return }
        shot("105-mini-apercu")
        guard tap("Commencer", in: app) else { return }
        guard tap("Série faite", in: app, timeout: 20) else { return }
        shot("106-mini-guidee", settle: 1)
        guard tap("Quitter la séance", in: app), tap("Terminer", in: app) else { return }
        shot("107-mini-finie", settle: 1)
        guard tap("Donner mon ressenti", in: app) else { return }
        _ = tap("Bien", in: app)
        if !app.buttons["Bien"].firstMatch.isSelected { note("Mini-séance : « Bien » touché mais pas sélectionné") }
        _ = tap("Épaule", in: app)
        if !app.buttons["Épaule"].firstMatch.isSelected { note("Mini-séance : « Épaule » touché mais pas sélectionné") }
        shot("108-mini-ressenti", settle: 1)
        audit("Mini-séance — ressenti", app)
        guard tap("Terminer", in: app) else { return }
        shot("109-mini-faite", settle: 1)
    }

    @MainActor
    func testCapturesMiniSeanceGrandTexte() throws {
        let plan = DemoPlan.json(firstOffset: 1) { $0 = $0.filter { $0["type"] as? String == "run" } }
        let app = launchDemo(plan: plan, arguments: ["-restDayMini", "-UIPreferredContentSizeCategoryName",
                                                     "UICTContentSizeCategoryAccessibilityXL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        app.swipeUp()
        shot("110-xl-mini-proposee")
        guard tap("Voir la mini-séance", in: app) else { return }
        shot("111-xl-mini-apercu")
        guard tap("Commencer", in: app), tap("Série faite", in: app, timeout: 20) else { return }
        guard tap("Quitter la séance", in: app), tap("Terminer", in: app), tap("Donner mon ressenti", in: app) else { return }
        shot("112-xl-mini-ressenti", settle: 1)
        audit("Mini-séance — ressenti, grand texte", app)
    }

    /// Pas dispo en très grand texte (#232).
    @MainActor
    func testCapturesPasDispoGrandTexte() throws {
        let app = launchDemo(plan: DemoPlan.json(),
                             arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        guard tap("Actions du plan", in: app), tap("Pas dispo un jour", in: app) else { return }
        shot("102-xl-pas-dispo")
        app.swipeUp()
        shot("103-xl-pas-dispo-bas")
        guard tap("Appliquer", in: app) else { return }
        shot("103b-xl-pas-dispo-applique", settle: 1.5)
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
        guard tap("aujourd'hui · 43 min", in: app) else { return }
        shot("75-meme-seance-avant")
        guard tap("Compter comme séance du jour", in: app) else { return }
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
            if tap("Compter comme séance du jour", in: app) {
                app.swipeUp()
                shot("88-xl-compte-aussi", settle: 1.5)
                back(app)
                for _ in 0..<4 { app.swipeDown() }
                app.swipeUp()
                shot("89-xl-accueil-ligne-sous-la-carte")
            }
        }
    }

    /// Séance guidée : temps écoulé et temps restant sous la position (#187), en taille normale et en grand texte.
    @MainActor
    func testCapturesTempsEcoule() {
        for (suffix, size) in [("", nil), ("-grand-texte", "UICTContentSizeCategoryAccessibilityL")] as [(String, String?)] {
            let arguments = size.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? []
            for (name, title) in [("circuit", "Circuit découverte"), ("renfo", "Renfo A")] {
                let app = launchDemo(plan: DemoPlan.json(), arguments: arguments)
                _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
                let opened = openSession(title, in: app)
                // Grand texte : le bouton est plus bas que l'écran.
                for _ in 0..<4 where opened && !app.buttons["Sans la montre"].isHittable { app.swipeUp() }
                guard opened, tap("Sans la montre", in: app) else {
                    note("Temps écoulé : « Sans la montre » introuvable (\(title))")
                    continue
                }
                shot("120-temps-ecoule-\(name)\(suffix)", settle: 14)
                audit("Séance guidée — temps écoulé, \(name)\(suffix)", app)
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
            if size != nil { app.swipeUp() }   // la ligne passe sinon sous la barre du bas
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

    /// « Mes progrès » (#220) : jalon et record du jour sur la carte, puis la page ; plan neuf ; très grand texte.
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
        let activities = ["-20:running:52:141:km8.4", "-12:squash:55:152", "-6:running:61:143:km9.8", "-9:cycling:70:125"]
        var app = launchDemo(plan: plan, done: past + ["demo-s1"], activities: activities, runTests: [845, 822])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        app.swipeUp()
        shot("140-progres-jalon", settle: 1.5)
        audit("Accueil — jalon", app)
        openProgress(app)
        shot("141-progres-page", settle: 1)
        audit("Mes progrès", app)

        app = launchDemo(plan: DemoPlan.json())
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        openProgress(app)
        shot("142-progres-debut", settle: 1)

        app = launchDemo(plan: plan, done: past + ["demo-s1"], activities: activities, runTests: [845, 822], arguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        openProgress(app)
        shot("143-xl-progres-page", settle: 1)
        app.swipeUp()
        shot("144-xl-progres-bas", settle: 1)
    }

    @MainActor
    private func openProgress(_ app: XCUIApplication) {
        let row = button("Mes progrès", in: app)
        // Au-dessus de la barre d'onglets : sinon le toucher change d'onglet.
        let bar = app.buttons["onglet-Plan"].frame.minY
        for _ in 0..<8 where !(row.exists && row.isHittable && row.frame.maxY < bar - 20) { app.swipeUp(velocity: .slow) }
        if row.exists { row.tap() } else { note("Ligne « Mes progrès » introuvable") }
        Thread.sleep(forTimeInterval: 0.8)
    }

    /// Renfo en trois parties (#219) : la carte du haut (durée, défi, muscles, Démarrer), puis Échauffement,
    /// Blocs et Retour au calme. Données fictives, en grand texte aussi.
    @MainActor
    func testCapturesRenfoTroisParties() {
        let plan = DemoPlan.json { sessions in
            guard let i = sessions.firstIndex(where: { ($0["title"] as? String)?.hasPrefix("Renfo A") == true }) else { return }
            sessions[i]["renfo"] = Self.demoRenfo
        }
        var app = launchDemo(plan: plan)
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        if openSession("Renfo A", in: app) {
            shot("70-renfo-3-parties", settle: 1.5)
            audit("Renfo en trois parties", app)
            app.scrollViews.firstMatch.swipeUp()
            shot("71-renfo-3-parties-blocs")
            app.scrollViews.firstMatch.swipeUp()
            shot("72-renfo-3-parties-bas")
        }
        app = launchDemo(plan: plan, arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        if openSession("Renfo A", in: app) {
            shot("73-renfo-3-parties-grand-texte", settle: 1.5)
        }
        app = launchDemo(plan: plan, renfoRecord: 522)
        _ = app.buttons["onglet-Plan"].waitForExistence(timeout: 30)
        if openSession("Renfo A", in: app) {
            shot("74-renfo-record", settle: 1.5)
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
        let settings = app.buttons["onglet-Réglages"]
        if settings.waitForExistence(timeout: 30) {
            settings.tap()
            app.swipeUp()
            shot("89-reglages-sauvegarde")
            if tap("Enregistrer une sauvegarde", in: app) {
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
                _ = tap("Annuler", in: app)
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
                    Thread.sleep(forTimeInterval: 0.4)
                    shot("29e-jours-choix")
                    if tap("Appliquer", in: app) { Thread.sleep(forTimeInterval: 2) }
                }
            }
            let intensityRow = app.buttons["reglage-intensite"].firstMatch
            // La feuille précédente peut encore être ouverte (calcul en cours) : on attend, puis on la ferme.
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
            // Feuilles ouvertes puis fermées sans rien changer : Disciplines, Matériel, Durée, Jours de salle,
            // Recalculer (plan tout juste calculé : « Rien à changer » attendu).
            for (id, name) in [("reglage-disciplines", "29j-disciplines"), ("reglage-materiel", "29k-materiel"),
                               ("reglage-duree", "29l-duree"), ("reglage-salle", "29m-jours-de-salle"),
                               ("reglage-recalculer", "29g2-recalculer")] {
                let row = app.buttons[id].firstMatch
                waitUntilHittable(row, app: app)
                guard row.exists else { note("Ligne « \(id) » absente"); continue }
                if !row.isHittable { app.swipeUp() }
                row.tap()
                Thread.sleep(forTimeInterval: id == "reglage-recalculer" ? 2 : 0.8)
                shot(name)
                audit(name, app)
                _ = tap("Annuler", in: app)
                Thread.sleep(forTimeInterval: 0.6)
            }
            app.navigationBars.buttons.firstMatch.tap()
            Thread.sleep(forTimeInterval: 0.6)
        }
        if app.buttons["onglet-Réglages"].exists {
            app.buttons["onglet-Réglages"].tap()
            Thread.sleep(forTimeInterval: 0.8)
            shot("29i-reglages-mon-plan")
            if app.buttons["onglet-Plan"].exists { app.buttons["onglet-Plan"].tap() }
        }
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

    /// Assistant de création d'un plan (#45) jusqu'au plan créé. `capture` : captures et audits de chaque écran.
    @MainActor
    private func createPlan(_ app: XCUIApplication, capture: Bool) -> Bool {
        func shot(_ name: String) { if capture { self.shot(name) } }
        func audit(_ screen: String, _ app: XCUIApplication) { if capture { self.audit(screen, app) } }
        guard tap("Créer mon plan", in: app) else {
            note("Bouton « Créer mon plan » introuvable")
            return false
        }
        shot("20-assistant-objectif")
        audit("Assistant — objectif", app)
        next(app)
        shot("21-assistant-disciplines-vide")
        _ = tap("Course à pied", in: app)
        _ = tap("Renfo", in: app)
        shot("22-assistant-disciplines")
        audit("Assistant — disciplines", app)
        // Martial cross seul + en cours : pastilles, jour et heure du cours dépliés (accordéon).
        if tap("Martial cross", in: app) {
            _ = tap("En cours", in: app)
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.6) // fin de l'accordéon avant capture et audit
            shot("22b-assistant-disciplines-martial")
            audit("Assistant — martial cross", app)
            // Martial cross seul (#224) : la ligne du matériel nécessaire, sous les pastilles (« Seul » coché).
            let solo = app.buttons.matching(NSPredicate(format: "label == %@", "Seul")).firstMatch
            if solo.exists && !solo.isSelected { solo.tap(); Thread.sleep(forTimeInterval: 0.6) }
            shot("22c-assistant-martial-seul-materiel")
        }
        next(app)
        for day in ["Mardi", "Jeudi", "Dimanche"] { _ = tap(day, in: app) }
        shot("23-assistant-disponibilites")
        audit("Assistant — disponibilités", app)
        app.swipeUp()
        // Jour à la salle (2e « Mardi » : grille du bas), demandé par la séance seule de martial cross.
        let gymDay = app.buttons.matching(NSPredicate(format: "label == %@", "Mardi")).element(boundBy: 1)
        if gymDay.waitForExistence(timeout: 3) { gymDay.tap() } else { note("Jour à la salle introuvable") }
        // Interrupteur Coach activé (option A validée).
        let twoPerDay = app.switches.firstMatch
        if twoPerDay.waitForExistence(timeout: 3) { twoPerDay.tap() } else { note("Interrupteur introuvable") }
        Thread.sleep(forTimeInterval: 0.4)
        shot("24-assistant-disponibilites-bas")
        next(app)
        shot("25-assistant-materiel")
        audit("Assistant — matériel", app)
        app.swipeUp()
        shot("26-assistant-materiel-bas")
        if capture { captureWithoutCardioMachine(app) }
        next(app)
        shot("27-assistant-niveau")
        audit("Assistant — niveau", app)
        next(app)
        // Intensité (#57) : « Modéré » conseillé, puis « Intense » avec le garde-fou (sans historique en démo).
        shot("27b-assistant-intensite")
        if tap("Intense", in: app) {
            Thread.sleep(forTimeInterval: 0.4)
            shot("27c-assistant-intensite-garde-fou")
        }
        audit("Assistant — intensité", app)
        next(app)
        shot("28-assistant-recap")
        audit("Assistant — récapitulatif", app)
        app.swipeUp()
        shot("29-assistant-recap-bas")
        // Écran d'attente, puis le plan : jamais d'attente sans fin (10 s voulues, 20 s au plus ici).
        guard tap("Créer le plan", in: app) else {
            note("Bouton « Créer le plan » introuvable")
            return false
        }
        Thread.sleep(forTimeInterval: 2.5)
        shot("29b-creation-en-cours")
        // Pas d'audit ici : l'écran disparaît tout seul pendant l'audit, qui échoue alors.
        let waiting = app.staticTexts["Le coach prépare ton plan"]
        let deadline = Date.now.addingTimeInterval(20)
        while waiting.exists && Date.now < deadline { Thread.sleep(forTimeInterval: 0.5) }
        if waiting.exists { note("Création du plan : toujours en attente après 20 s") }
        Thread.sleep(forTimeInterval: 1.5)
        shot("29c-plan-cree")
        return true
    }

    /// Étape Matériel (#224) : sans tapis ni rameur (maison et salle), la ligne « Sans tapis ni rameur… » ;
    /// tout est recoché ensuite, pour que la suite du test ne change pas.
    @MainActor
    private func captureWithoutCardioMachine(_ app: XCUIApplication) {
        var unchecked: [XCUIElement] = []
        for name in ["Tapis de course", "Rameur"] {
            let chips = app.buttons.matching(NSPredicate(format: "label == %@", name))
            for i in 0..<chips.count {
                let chip = chips.element(boundBy: i)
                guard chip.isSelected else { continue }
                chip.tap()
                unchecked.append(chip)
                Thread.sleep(forTimeInterval: 0.3)
            }
        }
        let line = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Sans tapis ni rameur")).firstMatch
        if line.waitForExistence(timeout: 3) {
            for _ in 0..<3 where !line.isHittable { app.swipeUp(velocity: .slow); Thread.sleep(forTimeInterval: 0.3) }
        } else {
            note("Ligne « Sans tapis ni rameur » absente")
        }
        shot("26b-assistant-materiel-sans-machine")
        for chip in unchecked {
            chip.tap()
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    /// Réglages › « Modifier le plan ». `capture` : captures et audit de l'écran.
    @MainActor
    private func openEditPlan(_ app: XCUIApplication, capture: Bool) -> Bool {
        let settingsTab = app.buttons["onglet-Réglages"].firstMatch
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
        _ = tap("Vallonné", in: app)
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

    /// Attend qu'un réglage du plan soit touchable (feuille précédente fermée, 10 s au plus) ;
    /// sinon ferme la feuille restée ouverte avec « Annuler ».
    @MainActor
    private func waitUntilHittable(_ element: XCUIElement, app: XCUIApplication) {
        let deadline = Date.now.addingTimeInterval(10)
        while !(element.exists && element.isHittable) && Date.now < deadline { Thread.sleep(forTimeInterval: 0.5) }
        if !(element.exists && element.isHittable) {
            note("Feuille restée ouverte avant « \(element.identifier) » : fermée avec « Annuler »")
            let cancel = app.buttons["Annuler"].firstMatch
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
        let button = app.navigationBars.buttons.firstMatch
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

    /// Ouvre une séance depuis l'accueil (#54, #201), par les identifiants d'accessibilité :
    /// « seance-<id> » sur chaque lien qui ouvre une séance (carte du jour, jour touché, « À venir »,
    /// « Semaines passées ») et « jour-AAAA-MM-JJ » sur chaque pastille du carrousel des semaines (#164).
    /// Repart toujours de « Cette semaine », en haut : un retour depuis une séance garde la semaine affichée.
    @MainActor
    func openSession(_ text: String, in app: XCUIApplication) -> Bool {
        showCurrentWeek(app)
        // 1. Un lien déjà sur l'accueil (carte du jour, « À venir »).
        if openRow(text, in: app, timeout: 3) { return true }
        // 2. La pastille du jour, semaine par semaine (cette semaine et les 2 suivantes) : elle affiche
        //    la carte du jour, dont la ligne ouvre la séance. Seule la semaine affichée est lisible.
        for page in 0..<3 {
            let dot = sessionDot(text, in: app)
            if dot.waitForExistence(timeout: 2) {
                scrollToTop(app)
                if dot.isHittable {
                    dot.tap()
                    Thread.sleep(forTimeInterval: 0.6)
                    if openRow(text, in: app, timeout: 3) { return true }
                }
            }
            if page < 2, !swipeWeek(left: true, in: app) { break }
        }
        // 3. Séance passée (capture lancée un lundi) : « Semaines passées », repliée sous l'accueil.
        showCurrentWeek(app)
        if button("Semaines passées", in: app).exists, tap("Semaines passées", in: app) {
            Thread.sleep(forTimeInterval: 0.6)
            if openRow(text, in: app, timeout: 2) { return true }
        }
        note("Séance introuvable : « \(text) »")
        return false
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
        let dot = dots(in: app).firstMatch
        guard dot.exists, dot.isHittable else { return false }
        let y = dot.frame.midY / app.frame.height
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.9 : 0.1, dy: y))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.1 : 0.9, dy: y))
        from.press(forDuration: 0.05, thenDragTo: to)
        Thread.sleep(forTimeInterval: 0.8)
        return true
    }

    /// Accueil sur « Cette semaine » (1re page du carrousel), en haut de la page.
    @MainActor
    private func showCurrentWeek(_ app: XCUIApplication) {
        let title = app.staticTexts["Cette semaine"]
        for _ in 0..<3 where !title.exists {
            guard swipeWeek(left: false, in: app) else { break }
        }
        scrollToTop(app)
    }
}
