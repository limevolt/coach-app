// RestDayMiniTests.swift — #205 : mini-séance de renfo facultative les jours de repos. Une règle = un test.
// Données fictives (semaine du lundi 7 janvier 2030).

import XCTest
@testable import Coach

final class RestDayMiniTests: XCTestCase {

    private func d(_ s: String) -> Date { StrictDate.date(s)! }

    private func run(_ date: String, _ title: String = "Footing") -> PlannedSession {
        PlannedSession(id: "run-\(date)", date: date, type: .run, title: title)
    }

    private func renfo(_ date: String) -> PlannedSession {
        PlannedSession(id: "renfo-\(date)", date: date, type: .strength, title: "Renfo haut du corps",
                       strength: StrengthWorkout(exercises: [Exercise(name: "Pompes", sets: 3, reps: 10)]))
    }

    /// Lundi, mercredi, vendredi : footings. Repos mardi, jeudi, samedi, dimanche.
    private var week: [PlannedSession] { [run("2030-01-07"), run("2030-01-09"), run("2030-01-11")] }

    private func propose(_ day: String = "2030-01-08", enabled: Bool = true, sessions: [PlannedSession]? = nil,
                         profile: AthleteProfile = AthleteProfile(), guards: MiniGuards = MiniGuards(),
                         memory: MiniMemory = MiniMemory(), other: [MiniOtherSport] = [],
                         event: Date? = nil) -> MiniDecision {
        RestDayMini.propose(on: d(day), enabled: enabled, sessions: sessions ?? week, profile: profile,
                            guards: guards, memory: memory, otherSports: other, eventDate: event)
    }

    private func done(_ date: String, _ tracks: [String], _ feeling: MiniFeeling? = .ok) -> MiniDone {
        MiniDone(date: date, tracks: tracks, minutes: 8, feeling: feeling)
    }

    // MARK: Option et jour

    func testDesactiveeParDefaut() {
        let json = #"{"id":"demo","name":"Plan de démo"}"#.data(using: .utf8)!
        let s = try! JSONDecoder().decode(PlanSettings.self, from: json)
        XCTAssertFalse(s.restDayMini)
        XCTAssertEqual(propose(enabled: false), .none(.disabled))
    }

    @MainActor func testOptionGardeeEnModifiantLePlan() {
        let json = #"{"id":"demo","name":"Plan de démo","restDayMini":true,"startDate":"2030-01-07"}"#.data(using: .utf8)!
        let s = try! JSONDecoder().decode(PlanSettings.self, from: json)
        XCTAssertTrue(s.restDayMini)
        let draft = PlanDraft(today: d("2030-01-07"), previous: s, profile: AthleteProfile())
        XCTAssertTrue(draft.settings(today: d("2030-01-07")).restDayMini)
    }

    func testProposeeUnJourDeRepos() {
        let p = propose().proposal
        XCTAssertNotNil(p)
        XCTAssertEqual(p?.exercises.count, 2)
        XCTAssertEqual(p?.optional, true)
    }

    func testJamaisUnJourAvecSeance() {
        XCTAssertEqual(propose("2030-01-09"), .none(.sessionPlanned))
    }

    func testJamaisUnJourAvecUnAutreSport() {
        XCTAssertEqual(propose(other: [MiniOtherSport(day: d("2030-01-08"), hard: false)]), .none(.otherSport))
    }

    // MARK: Mêmes muscles

    func testJamaisLaVeilleNiLeLendemainDunRenfo() {
        let before = [run("2030-01-07"), renfo("2030-01-09"), run("2030-01-11")]
        XCTAssertEqual(propose(sessions: before), .none(.hardNeighbour))
        let after = [renfo("2030-01-07"), run("2030-01-09"), run("2030-01-11")]
        XCTAssertEqual(propose(sessions: after), .none(.hardNeighbour))
    }

    func testUneCourseDureACoteNeBloquePas() {
        let s = [run("2030-01-07", "Fractionné 6 × 400 m"), run("2030-01-09", "Sortie longue"), run("2030-01-11")]
        XCTAssertNotNil(propose(sessions: s).proposal)
    }

    func testPasLeLendemainDunSportDur() {
        XCTAssertEqual(propose(other: [MiniOtherSport(day: d("2030-01-07"), hard: true)]), .none(.hardNeighbour))
    }

    func testAucunExerciceDeJambes() {
        let legWords = ["squat", "fente", "saut", "mollet"]
        for t in MiniTrack.all {
            for v in t.variants { XCTAssertFalse(legWords.contains { v.name.lowercased().contains($0) }, v.name) }
        }
    }

    // MARK: Repos et rythme

    func testPasLeLendemainDuneMiniSeance() {
        let m = MiniMemory(history: [done("2030-01-08", ["pushup", "plank"])])
        XCTAssertEqual(propose("2030-01-09", sessions: [run("2030-01-07"), run("2030-01-11")], memory: m),
                       .none(.afterMini))
    }

    func testGardeUnJourDeReposComplet() {
        // Six jours de séance : le seul jour sans séance reste un jour de repos complet.
        let six = ["2030-01-07", "2030-01-08", "2030-01-09", "2030-01-10", "2030-01-11", "2030-01-12"].map { run($0) }
        XCTAssertEqual(propose("2030-01-13", sessions: six), .none(.lastRestDay))
        // Deux jours libres : un pour la mini-séance, l'autre reste au repos.
        XCTAssertNotNil(propose("2030-01-13", sessions: Array(six.dropLast())).proposal)
        // Le dernier jour libre déjà pris par une mini-séance : plus rien.
        let m = MiniMemory(history: [done("2030-01-12", ["pushup", "plank"])])
        XCTAssertEqual(propose("2030-01-13", sessions: Array(six.dropLast()), memory: m), .none(.afterMini))
        XCTAssertEqual(propose("2030-01-10", sessions: Array(six.prefix(3)) + [run("2030-01-11"), run("2030-01-13")],
                               memory: m), .none(.lastRestDay))
    }

    func testAuPlusTroisParSemaine() {
        let m = MiniMemory(history: [done("2030-01-07", ["pushup", "plank"]), done("2030-01-09", ["chairDips", "legRaise"]),
                                     done("2030-01-11", ["pushup", "legRaise"])])
        XCTAssertEqual(propose("2030-01-13", sessions: [], memory: m), .none(.weeklyMax))
    }

    func testPasJusteAvantLEpreuve() {
        XCTAssertEqual(propose(event: d("2030-01-11")), .none(.nearEvent))
        XCTAssertNotNil(propose(event: d("2030-01-12")).proposal)
    }

    // MARK: Garde-fous

    func testRecuperationDuMatinEnBaisse() {
        XCTAssertEqual(propose(guards: MiniGuards(recovery: .low)), .none(.recovery))
        XCTAssertEqual(propose(guards: MiniGuards(recovery: .veryLow)), .none(.recovery))
        XCTAssertNotNil(propose(guards: MiniGuards(recovery: .fresh)).proposal)
    }

    func testDouleurRecente() {
        XCTAssertEqual(propose(guards: MiniGuards(recentPain: true)), .none(.pain))
    }

    func testFatigueAuPlafond() {
        XCTAssertEqual(propose(guards: MiniGuards(loadRatio: 1.35)), .none(.fatigue))
        XCTAssertEqual(propose(guards: MiniGuards(risk: .elevated)), .none(.fatigue))
        XCTAssertNotNil(propose(guards: MiniGuards(loadRatio: 1.2)).proposal)
    }

    // MARK: Contenu

    func testTroisSeriesLoinDeLEchecEnMoinsDeDixMinutes() {
        let p = propose().proposal!
        XCTAssertTrue(p.exercises.allSatisfy { $0.sets == 3 && $0.restSec == 60 && ($0.notes ?? "").contains($0.durationSec == nil ? "réserve" : "Arrête-toi avant") })
        XCTAssertLessThanOrEqual(p.minutes, 10)
        XCTAssertGreaterThanOrEqual(p.minutes, 5)
        // Au plafond aussi.
        let top = MiniTrack.all.map { RestDayMini.exercise($0, progress: MiniProgress(level: 9, target: 99)) }
        XCTAssertLessThanOrEqual(RestDayMini.minutes([top[0], top[2]]), 10)
    }

    func testDeuxFamillesDifferentes() {
        for c in RestDayMini.couples(MiniTrack.all) { XCTAssertNotEqual(c[0].family, c[1].family) }
    }

    func testTractionsSeulementAvecUneBarre() {
        XCTAssertFalse(RestDayMini.available(profile: AthleteProfile()).contains { $0.id == "pullup" })
        var p = AthleteProfile()
        p.homeEquipment = [.pullUpBar]
        XCTAssertTrue(RestDayMini.available(profile: p).contains { $0.id == "pullup" })
    }

    func testZonesAMenager() {
        var p = AthleteProfile()
        p.sparedZones = [.wrist]
        XCTAssertEqual(Set(RestDayMini.available(profile: p).map(\.id)), ["plank", "legRaise"])
        p.sparedZones = [.back]
        XCTAssertFalse(RestDayMini.available(profile: p).contains { $0.id == "legRaise" })
    }

    func testPasAssezDExercicesVaries() {
        var p = AthleteProfile()
        p.sparedZones = [.shoulder]   // il ne reste que les relevés de jambes
        XCTAssertEqual(propose(profile: p), .none(.notEnoughExercises))
        p.homeEquipment = [.pullUpBar]
        p.sparedZones = [.wrist, .back]   // un seul couple possible (tractions + gainage) : rien
        XCTAssertEqual(propose(profile: p), .none(.notEnoughExercises))
    }

    // MARK: Rotation

    func testJamaisDeuxFoisLeMemeCoupleDAffilee() {
        var memory = MiniMemory()
        var previous: Set<String> = []
        for day in ["2030-01-08", "2030-01-10", "2030-01-12", "2030-01-14", "2030-01-16", "2030-01-18"] {
            let p = RestDayMini.propose(on: d(day), enabled: true, sessions: [], profile: AthleteProfile(),
                                        guards: MiniGuards(), memory: memory).proposal!
            XCTAssertNotEqual(Set(p.tracks), previous, day)
            XCTAssertTrue(Set(p.tracks).isDisjoint(with: previous), day)
            previous = Set(p.tracks)
            memory = RestDayMini.record(done(day, p.tracks), in: memory)
        }
    }

    func testUneMiniProposeeMaisPasFaiteNeComptePas() {
        // Rien n'est gardé tant qu'elle n'est pas faite : la proposition du lendemain libre est la même.
        let a = propose("2030-01-08").proposal!
        let b = propose("2030-01-10").proposal!
        XCTAssertEqual(a.tracks, b.tracks)
    }

    // MARK: Progression

    private let pushup = MiniTrack.named("pushup")!
    private let plank = MiniTrack.named("plank")!

    func testRessentiRegleLePas() {
        let start = MiniProgress(level: 1, target: 6)
        XCTAssertEqual(RestDayMini.after(start, track: pushup, feeling: .easy).target, 8)
        XCTAssertEqual(RestDayMini.after(start, track: pushup, feeling: .ok).target, 7)
        XCTAssertEqual(RestDayMini.after(start, track: pushup, feeling: .hard).target, 6)
        XCTAssertEqual(RestDayMini.after(start, track: pushup, feeling: nil).target, 6)
        XCTAssertEqual(RestDayMini.after(MiniProgress(target: 20), track: plank, feeling: .easy).target, 30)
        XCTAssertEqual(RestDayMini.after(MiniProgress(target: 20), track: plank, feeling: .ok).target, 25)
    }

    func testPlafondPuisVariantePlusDure() {
        let near = RestDayMini.after(MiniProgress(level: 1, target: 14), track: pushup, feeling: .ok)
        XCTAssertEqual(near, MiniProgress(level: 1, target: 15))
        let next = RestDayMini.after(near, track: pushup, feeling: .ok)
        XCTAssertEqual(next, MiniProgress(level: 2, target: 6))
        XCTAssertEqual(RestDayMini.exercise(pushup, progress: next).name, "Pompes pieds surélevés")
        // L'archer repart plus bas, par côté.
        XCTAssertEqual(RestDayMini.after(MiniProgress(level: 2, target: 15), track: pushup, feeling: .ok),
                       MiniProgress(level: 3, target: 3))
        // Au plafond, « dur » : on reste sur la même variante.
        XCTAssertEqual(RestDayMini.after(near, track: pushup, feeling: .hard).level, 1)
    }

    func testDerniereVarianteResteAuPlafond() {
        let top = RestDayMini.after(MiniProgress(level: 3, target: 8), track: pushup, feeling: .easy)
        XCTAssertEqual(top.level, 3)
        XCTAssertEqual(top.target, 8)
    }

    func testDeuxDurDeSuiteOnRedescend() {
        let once = RestDayMini.after(MiniProgress(level: 1, target: 11), track: pushup, feeling: .hard)
        XCTAssertEqual(once.target, 11)
        XCTAssertEqual(RestDayMini.after(once, track: pushup, feeling: .hard).target, 9)
        XCTAssertEqual(RestDayMini.after(MiniProgress(level: 1, target: 7, hardStreak: 1), track: pushup, feeling: .hard).target, 6)
        XCTAssertEqual(RestDayMini.after(MiniProgress(target: 40, hardStreak: 1), track: plank, feeling: .hard).target, 30)
        // Déjà à la base : la variante d'avant, un peu sous son plafond.
        XCTAssertEqual(RestDayMini.after(MiniProgress(level: 1, target: 6, hardStreak: 1), track: pushup, feeling: .hard),
                       MiniProgress(level: 0, target: 11))
        XCTAssertEqual(RestDayMini.after(MiniProgress(target: 6, hardStreak: 1), track: pushup, feeling: .hard),
                       MiniProgress(level: 0, target: 6))
    }

    func testDeuxFacileDeSuiteDoublentLePas() {
        var memory = MiniMemory()
        var targets: [Int] = []
        for day in ["2030-01-08", "2030-01-10", "2030-01-12"] {
            memory = RestDayMini.record(done(day, ["pushup", "plank"], .easy), in: memory)
            targets.append(memory.progress["pushup"]!.target)
        }
        XCTAssertEqual(targets, [8, 12, 15])
        // Gainage : 30, 45 (plafond), puis la variante plus dure, de nouveau à 20 s.
        XCTAssertEqual(memory.progress["plank"]?.level, 1)
        XCTAssertEqual(RestDayMini.exercise(plank, progress: memory.progress["plank"]).durationSec, 20)
    }

    func testPartFaiteDapresLesRepetitionsNotees() {
        let p = propose().proposal!
        func logs(_ factor: Double) -> [SetLog] {
            p.exercises.flatMap { e in (1...3).map { n in
                SetLog(exercise: e.name, setNumber: n, reps: e.reps.map { Int(Double($0) * factor) },
                       durationSec: e.durationSec.map { Int(Double($0) * factor) }, weightKg: nil)
            } }
        }
        XCTAssertNil(RestDayMini.fraction(p, sets: logs(1)))
        XCTAssertNil(RestDayMini.fraction(p, sets: logs(2)), "en faire plus : tout est fait")
        XCTAssertEqual(RestDayMini.fraction(p, sets: logs(0.5)) ?? 0, 0.5, accuracy: 0.01)
        XCTAssertEqual(RestDayMini.fraction(p, sets: Array(logs(1).prefix(3))) ?? 0, 0.5, accuracy: 0.01)
    }

    func testRenfoFaitAilleursLaVeille() {
        XCTAssertEqual(propose(other: [MiniOtherSport(day: d("2030-01-07"), hard: false, upperBody: true)]), .none(.hardNeighbour))
    }

    func testGeneSignaleeMenageLaZone14Jours() {
        var memory = RestDayMini.record(done("2030-01-08", ["pushup", "plank"]), in: MiniMemory())
        memory = RestDayMini.hurting("2030-01-08", zone: .shoulder, in: memory)
        XCTAssertEqual(RestDayMini.painZones(memory, now: d("2030-01-20")), [.shoulder])
        XCTAssertTrue(RestDayMini.painZones(memory, now: d("2030-01-23")).isEmpty)
    }

    // MARK: Charge

    func testCompteeDansLaCharge() {
        let item = RestDayMini.loadItem(done("2030-01-08", ["pushup", "plank"], .hard))
        XCTAssertEqual(item?.load, 8 * 7)
        XCTAssertEqual(RestDayMini.loadItem(done("2030-01-08", ["pushup", "plank"], .easy))?.load, 8 * 4)
        XCTAssertEqual(RestDayMini.loadItem(done("2030-01-08", ["pushup", "plank"], nil))?.load, 8 * 5)
    }

    // MARK: Écran et magasin

    func testJamaisUnJourLibereNiDeuxFoisLeMemeJour() {
        let off = RestDayMini.propose(on: d("2030-01-08"), enabled: true, sessions: week, profile: AthleteProfile(),
                                      guards: MiniGuards(), memory: MiniMemory(), isDayOff: true)
        XCTAssertEqual(off, .none(.dayOff))
        let memory = RestDayMini.record(done("2030-01-08", ["pushup", "plank"]), in: MiniMemory())
        XCTAssertEqual(propose(memory: memory), .none(.alreadyDone))
    }

    func testRessentiDonneApresCoup() {
        var memory = RestDayMini.record(done("2030-01-08", ["pushup", "plank"], nil), in: MiniMemory())
        XCTAssertEqual(memory.progress["pushup"]?.target, 6)
        memory = RestDayMini.rated("2030-01-08", feeling: .easy, in: memory)
        XCTAssertEqual(memory.progress["pushup"]?.target, 8)
        memory = RestDayMini.rated("2030-01-08", feeling: .hard, in: memory)
        XCTAssertEqual(memory.progress["pushup"]?.target, 6, "changer d'avis ne cumule pas")
        XCTAssertTrue(RestDayMini.removing("2030-01-08", from: memory).history.isEmpty)
    }

    func testArreteeAvantLaFinNeProgressePas() {
        var half = done("2030-01-08", ["pushup", "plank"], .easy)
        half.doneFraction = 0.5
        XCTAssertEqual(RestDayMini.record(half, in: MiniMemory()).progress["pushup"]?.target, 6)
    }

    func testVariantePlusDureSansLAnimationDeLaSimple() {
        let track = MiniTrack.named("pushup")!
        XCTAssertNotNil(ExerciseLibrary.animation(for: RestDayMini.exercise(track, progress: nil)))
        let harder = RestDayMini.exercise(track, progress: MiniProgress(level: 2, target: 6))
        XCTAssertNil(ExerciseLibrary.animation(for: harder))
        for v in MiniTrack.all.flatMap(\.variants) { XCTAssertFalse(v.steps.isEmpty, v.name) }
    }

    @MainActor func testFaiteCompteeEtGardeeAuLancementSuivant() throws {
        let isolated = try IsolatedStore(self)
        let store = isolated.store
        let proposal = try XCTUnwrap(propose().proposal)
        store.recordMini(proposal, doneFraction: nil)
        store.recordMini(proposal, doneFraction: nil)
        XCTAssertEqual(store.miniMemory.history.count, 1, "une seule par jour")
        XCTAssertEqual(store.loadItems().count, 1, "comptée dans la charge")
        store.rateMini(proposal.date, feeling: .ok)
        XCTAssertTrue(store.logs.isEmpty, "jamais une séance du plan")
        let again = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        XCTAssertEqual(again.miniMemory, store.miniMemory)
        XCTAssertEqual(again.miniDone(on: d("2030-01-08"))?.feeling, .ok)
        again.removeMini(proposal.date)
        XCTAssertTrue(again.loadItems().isEmpty)
    }

    // Fichier abîmé : mis de côté, et les mini-séances sont de nouveau gardées.
    @MainActor func testFichierAbimeMisDeCote() throws {
        let isolated = try IsolatedStore(self)
        let url = isolated.directory.appending(path: "mini-seances.json")
        try Data("abîmé".utf8).write(to: url)
        let store = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        store.recordMini(try XCTUnwrap(propose().proposal), doneFraction: nil)
        let aside = isolated.directory.appending(path: "mini-seances-illisible.json")
        XCTAssertEqual(try Data(contentsOf: aside), Data("abîmé".utf8))
        let again = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        XCTAssertEqual(again.miniMemory.history.count, 1)
    }

    // Illisible au lancement (iPhone verrouillé) puis lisible : rien d'écrasé, rien de perdu.
    @MainActor func testIllisiblePuisLisible() throws {
        let isolated = try IsolatedStore(self)
        let url = isolated.directory.appending(path: "mini-seances.json")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)   // existe, mais ne se lit pas
        let store = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        store.recordMini(try XCTUnwrap(propose().proposal), doneFraction: nil)
        XCTAssertEqual(store.miniMemory.history.map(\.date), ["2030-01-08"])
        try FileManager.default.removeItem(at: url)
        try Coding.encoder.encode(MiniMemory(history: [done("2030-01-02", ["plank", "chairDips"])])).write(to: url)
        store.reloadMiniIfNeeded()
        XCTAssertEqual(store.miniMemory.history.map(\.date).sorted(), ["2030-01-02", "2030-01-08"])
        let again = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        XCTAssertEqual(again.miniMemory.history.count, 2)
    }

    func testEnregistreeAussiDansSanteCompteUneFois() {
        let end = d("2030-01-08").addingTimeInterval(18 * 3600)
        var mini = done("2030-01-08", ["pushup", "plank"])
        mini.endedAt = end
        func activity(_ from: Double, _ to: Double, _ source: String) -> HealthActivity {
            HealthActivity(id: "a", start: end.addingTimeInterval(from), end: end.addingTimeInterval(to), kind: "strength",
                           durationSec: to - from, distanceKm: nil, avgHR: nil, sourceName: "Demo", sourceBundleId: source)
        }
        func isMini(_ a: HealthActivity) -> Bool { RestDayMini.recordedAs(a, history: [mini], own: "com.example.coach") }
        XCTAssertTrue(isMini(activity(-600, 30, "com.example.sport")), "lancée en même temps dans une autre app")
        XCTAssertFalse(isMini(activity(-7200, 30, "com.example.sport")), "longue séance qui l'englobe")
        XCTAssertFalse(isMini(activity(-4200, -3600, "com.example.sport")), "autre renfo du jour")
        XCTAssertTrue(isMini(activity(-600, 0, "com.example.coach.watch")), "écrite par Coach")
    }

    @MainActor func testJourLibereLuDansLeMagasin() async throws {
        let isolated = try IsolatedStore(self)
        isolated.store.runSync = { _ in "" }
        isolated.store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-mini", version: 1, title: "Plan de démo", notes: nil,
                                           goals: nil, sessions: [run("2030-01-10")])
        let day = d("2030-01-08")
        XCTAssertNotNil(isolated.store.miniDecision(enabled: true, profile: AthleteProfile(), now: day).proposal)
        await isolated.store.setDayOff(DayOff(date: "2030-01-08", reason: .unavailable), now: day)
        XCTAssertEqual(isolated.store.miniDecision(enabled: true, profile: AthleteProfile(), now: day), .none(.dayOff))
    }

    /// Gêne notée après une mini-séance : le circuit des 3 jours suivants est allégé ; retirée, il revient.
    @MainActor func testGeneDeMiniSeanceAllegeLePlan() async throws {
        let isolated = try IsolatedStore(self)
        isolated.store.runSync = { _ in "" }
        let today = Date.now, day = Day.key(today)
        let circuit = PlannedSession(id: "c1", date: Day.key(today.addingTimeInterval(2 * 86_400)), type: .circuit, title: "Martial cross",
                                     circuit: CircuitWorkout(rounds: 2, workSec: 40, restSec: 20, roundRestSec: nil, prepareSec: 10,
                                                             exercises: ["Pompes", "Squat", "Fentes alternées"].map {
                                                                 Exercise(name: $0, sets: 1, durationSec: 40, restSec: 20)
                                                             }))
        isolated.store.plan = TrainingPlan(schemaVersion: 1, planId: "demo-mini", version: 1, title: "Plan de démo", notes: nil,
                                           goals: nil, sessions: [circuit])
        var proposal = try XCTUnwrap(propose().proposal)
        proposal.date = day
        isolated.store.recordMini(proposal, doneFraction: nil)
        await isolated.store.hurtMini(day, zone: .shoulder).value
        let light = try XCTUnwrap(isolated.store.plan?.sessions.first)
        XCTAssertEqual(light.coachNote, "Allégée par le coach (gêne : épaule)")
        XCTAssertFalse(try XCTUnwrap(light.circuit).exercises.contains { $0.name == "Pompes" })
        XCTAssertNil(isolated.store.painAdvice, "première gêne : pas de conseil de consulter")
        await isolated.store.hurtMini(day, zone: nil).value
        XCTAssertEqual(isolated.store.plan?.sessions.first, circuit)
        await isolated.store.hurtMini(day, zone: .shoulder).value
        XCTAssertNotEqual(isolated.store.plan?.sessions.first, circuit)
        await isolated.store.removeMini(day).value
        XCTAssertEqual(isolated.store.plan?.sessions.first, circuit)
        // Deuxième gêne au même endroit en 14 jours : le conseil s'affiche, et le fermer tient.
        for back in [3, 0] {
            proposal.date = Day.key(today.addingTimeInterval(Double(-back) * 86_400))
            isolated.store.recordMini(proposal, doneFraction: nil)
            await isolated.store.hurtMini(proposal.date, zone: .shoulder).value
        }
        let advice = try XCTUnwrap(isolated.store.painAdvice)
        XCTAssertEqual(advice.zone, "shoulder")
        isolated.store.dismissAdvice(advice.logId)
        XCTAssertNil(isolated.store.painAdvice)
    }

    /// Quinze minutes au plus, même tout en haut de la progression (demande du propriétaire, 27/12/2026).
    func testNeverLongerThanFifteenMinutes() {
        for couple in RestDayMini.couples(MiniTrack.all) {
            for level in 0..<4 {
                let exercises = couple.map { track in
                    RestDayMini.exercise(track, progress: MiniProgress(level: level, target: track.variant(level).ceiling))
                }
                XCTAssertLessThanOrEqual(RestDayMini.minutes(exercises), 15, exercises.map(\.name).joined(separator: " + "))
            }
        }
    }
}
