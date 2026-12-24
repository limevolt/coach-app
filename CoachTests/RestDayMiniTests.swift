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
            for v in t.variants { XCTAssertFalse(legWords.contains { v.lowercased().contains($0) }, v) }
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
        XCTAssertTrue(p.exercises.allSatisfy { $0.sets == 3 && $0.restSec == 60 && ($0.notes ?? "").contains("réserve") })
        XCTAssertLessThanOrEqual(p.minutes, 10)
        XCTAssertGreaterThanOrEqual(p.minutes, 5)
        // Au plafond aussi.
        let top = MiniTrack.all.map { RestDayMini.exercise($0, progress: MiniProgress(level: 2, target: $0.ceiling)) }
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
        let start = MiniProgress(target: 6)
        XCTAssertEqual(RestDayMini.after(start, track: pushup, feeling: .easy).target, 8)
        XCTAssertEqual(RestDayMini.after(start, track: pushup, feeling: .ok).target, 7)
        XCTAssertEqual(RestDayMini.after(start, track: pushup, feeling: .hard).target, 6)
        XCTAssertEqual(RestDayMini.after(start, track: pushup, feeling: nil).target, 6)
        XCTAssertEqual(RestDayMini.after(MiniProgress(target: 20), track: plank, feeling: .easy).target, 30)
        XCTAssertEqual(RestDayMini.after(MiniProgress(target: 20), track: plank, feeling: .ok).target, 25)
    }

    func testPlafondPuisVariantePlusDure() {
        let near = RestDayMini.after(MiniProgress(target: 14), track: pushup, feeling: .easy)
        XCTAssertEqual(near, MiniProgress(level: 0, target: 15))
        let next = RestDayMini.after(near, track: pushup, feeling: .ok)
        XCTAssertEqual(next, MiniProgress(level: 1, target: 6))
        XCTAssertEqual(RestDayMini.exercise(pushup, progress: next).name, "Pompes pieds surélevés")
        XCTAssertEqual(RestDayMini.exercise(pushup, progress: next).reps, 6)
        // Au plafond, « dur » : on reste sur la même variante.
        XCTAssertEqual(RestDayMini.after(near, track: pushup, feeling: .hard).level, 0)
    }

    func testDerniereVarianteResteAuPlafond() {
        let top = MiniProgress(level: 2, target: 15)
        XCTAssertEqual(RestDayMini.after(top, track: pushup, feeling: .easy), top)
    }

    func testDeuxDurDeSuiteOnRedescend() {
        let once = RestDayMini.after(MiniProgress(target: 11), track: pushup, feeling: .hard)
        XCTAssertEqual(once.target, 11)
        XCTAssertEqual(RestDayMini.after(once, track: pushup, feeling: .hard).target, 9)
        XCTAssertEqual(RestDayMini.after(MiniProgress(target: 7, hardStreak: 1), track: pushup, feeling: .hard).target, 6)
        XCTAssertEqual(RestDayMini.after(MiniProgress(target: 40, hardStreak: 1), track: plank, feeling: .hard).target, 30)
    }

    func testProgressionDeSeanceEnSeance() {
        var memory = MiniMemory()
        for (i, day) in ["2030-01-08", "2030-01-10"].enumerated() {
            memory = RestDayMini.record(done(day, ["pushup", "plank"], .easy), in: memory)
            XCTAssertEqual(memory.progress["pushup"]?.target, 6 + 2 * (i + 1))
        }
        let e = RestDayMini.exercise(pushup, progress: memory.progress["pushup"])
        XCTAssertEqual(e.reps, 10)
        XCTAssertEqual(RestDayMini.exercise(plank, progress: memory.progress["plank"]).durationSec, 40)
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
        let harder = RestDayMini.exercise(track, progress: MiniProgress(level: 1, target: 6))
        XCTAssertNil(ExerciseLibrary.animation(for: harder))
        for t in MiniTrack.all { XCTAssertFalse(t.steps.isEmpty, t.id) }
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

    @MainActor func testFichierIllisibleJamaisEcrase() throws {
        let isolated = try IsolatedStore(self)
        let url = isolated.directory.appending(path: "mini-seances.json")
        try Data("illisible".utf8).write(to: url)
        let store = PlanStore(directory: isolated.directory, defaults: isolated.defaults, connectsToWatch: false)
        store.recordMini(try XCTUnwrap(propose().proposal), doneFraction: nil)
        XCTAssertEqual(try Data(contentsOf: url), Data("illisible".utf8))
    }
}
