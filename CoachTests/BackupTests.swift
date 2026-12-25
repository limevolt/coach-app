import CryptoKit
import XCTest
@testable import Coach

/// Sauvegarde complète (#238) : données fictives uniquement.
final class BackupTests: XCTestCase {
    private var source: URL!
    private var target: URL!
    private let domain = "test.backup.source"
    private let targetDomain = "test.backup.target"
    private let password = "motdepasse-fictif"

    override func setUp() {
        source = FileManager.default.temporaryDirectory.appending(path: "backup-src-\(UUID())")
        target = FileManager.default.temporaryDirectory.appending(path: "backup-dst-\(UUID())")
        try? FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        UserDefaults().removePersistentDomain(forName: domain)
        UserDefaults().removePersistentDomain(forName: targetDomain)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: source)
        try? FileManager.default.removeItem(at: target)
        UserDefaults().removePersistentDomain(forName: domain)
        UserDefaults().removePersistentDomain(forName: targetDomain)
    }

    private func write(_ name: String, _ text: String, in dir: URL) {
        try? Data(text.utf8).write(to: dir.appending(path: name))
    }

    private func read(_ name: String, in dir: URL) -> String? {
        (try? Data(contentsOf: dir.appending(path: name))).map { String(decoding: $0, as: UTF8.self) }
    }

    private func sampleArchive() throws -> Backup.Archive {
        write("logs.json", "[]", in: source)
        write("activities.json", #"{"fictif":true}"#, in: source)
        write("plan-demo-v3.json", "{}", in: source)        // export : pas repris
        write("notes.txt", "x", in: source)                 // pas un JSON : pas repris
        UserDefaults().setPersistentDomain(["trainingDays": "1,3,5", "runInProgress": "en cours",
                                            "recoveryAuto": true], forName: domain)
        return try Backup.collect(directory: source, defaults: UserDefaults(), domain: domain,
                                  now: Date(timeIntervalSince1970: 1_000_000), appVersion: "1.0")
    }

    func testCollectTakesTheAppDataButNotExportsNorTheRunInProgress() throws {
        let archive = try sampleArchive()
        XCTAssertEqual(Set(archive.files.keys), ["logs.json", "activities.json"])
        let settings = try XCTUnwrap(archive.defaults)
        let values = try XCTUnwrap(PropertyListSerialization.propertyList(from: settings, format: nil) as? [String: Any])
        XCTAssertEqual(values["trainingDays"] as? String, "1,3,5")
        XCTAssertNil(values["runInProgress"])
    }

    /// Un fichier abîmé mis de côté ne doit pas rendre la sauvegarde impossible à restaurer.
    func testUnFichierMisDeCoteNEstPasSauvegarde() throws {
        write("mini-seances-illisible.json", "abîmé", in: source)
        write("progress-illisible.json", "abîmé", in: source)
        let archive = try sampleArchive()
        XCTAssertEqual(Set(archive.files.keys), ["logs.json", "activities.json"])
        XCTAssertNoThrow(try Backup.restore(archive, directory: target, defaults: UserDefaults(), domain: targetDomain))
    }

    /// Après une restauration, les mini-séances en mémoire sont celles du disque : sinon elles réécriraient le fichier.
    @MainActor
    func testMiniSeancesReluesApresUneRestauration() throws {
        func save(_ minutes: Int) throws {
            let memory = MiniMemory(history: [MiniDone(date: "2026-01-05", tracks: ["fictif"], minutes: minutes)])
            try Coding.encoder.encode(memory).write(to: target.appending(path: "mini-seances.json"))
        }
        try save(5)
        let store = PlanStore(directory: target, defaults: try XCTUnwrap(UserDefaults(suiteName: targetDomain)), connectsToWatch: false)
        XCTAssertEqual(store.miniMemory.history.first?.minutes, 5)
        try save(9)
        store.reloadFromDisk()
        XCTAssertEqual(store.miniMemory.history.first?.minutes, 9)
        try FileManager.default.removeItem(at: target.appending(path: "mini-seances.json"))
        store.reloadFromDisk()
        XCTAssertTrue(store.miniMemory.history.isEmpty)
    }

    func testLaDerniereReinitialisationEstSauvegardee() throws {
        UserDefaults().setPersistentDomain(["lastReset": 1_000.0], forName: domain)
        let archive = try Backup.collect(directory: source, defaults: UserDefaults(), domain: domain,
                                         now: Date(timeIntervalSince1970: 1_000_000), appVersion: "1.0")
        let settings = try XCTUnwrap(archive.defaults)
        let values = try XCTUnwrap(PropertyListSerialization.propertyList(from: settings, format: nil) as? [String: Any])
        XCTAssertEqual(values["lastReset"] as? Double, 1_000)
    }

    func testRestaurationInterrompueAuPremierLancementNeLaisseRien() throws {
        // Dossier vide au départ ; l'app a été fermée après avoir écrit logs.json et les réglages.
        let safety = target.appending(path: Backup.safetyFolder)
        try FileManager.default.createDirectory(at: safety, withIntermediateDirectories: true)
        try Backup.writeManifest(files: [], defaults: ["trainingDays": "2,4"], in: safety)
        write("logs.json", "[1]", in: target)
        UserDefaults().setPersistentDomain(["trainingDays": "1,3,5"], forName: targetDomain)

        try Backup.recoverIfInterrupted(directory: target, defaults: UserDefaults(), domain: targetDomain)
        XCTAssertNil(read("logs.json", in: target))
        XCTAssertEqual(UserDefaults().persistentDomain(forName: targetDomain)?["trainingDays"] as? String, "2,4")
        XCTAssertFalse(FileManager.default.fileExists(atPath: safety.path))
    }

    func testRestaurationInterrompueRemetLesFichiersDAvant() throws {
        let safety = target.appending(path: Backup.safetyFolder)
        try FileManager.default.createDirectory(at: safety, withIntermediateDirectories: true)
        try Backup.writeManifest(files: ["logs.json"], defaults: nil, in: safety)
        write("logs.json", "[1]", in: safety)             // mis de côté
        write("logs.json", "[2]", in: target)             // écrit par la restauration
        write("plan.json", "{}", in: target)              // écrit par la restauration, absent avant
        UserDefaults().setPersistentDomain(["trainingDays": "1,3,5"], forName: targetDomain)

        try Backup.recoverIfInterrupted(directory: target, defaults: UserDefaults(), domain: targetDomain)
        XCTAssertEqual(read("logs.json", in: target), "[1]")
        XCTAssertNil(read("plan.json", in: target))
        XCTAssertTrue(UserDefaults().persistentDomain(forName: targetDomain)?.isEmpty ?? true,
                      "aucun réglage avant : aucun après")
    }

    func testSealedFileOpensOnlyWithTheRightPassword() throws {
        let archive = try sampleArchive()
        let data = try Backup.seal(archive, password: password)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("fictif"), "le contenu doit être chiffré")
        XCTAssertEqual(try Backup.open(data, password: password), archive)
        XCTAssertThrowsError(try Backup.open(data, password: "autre-mot-de-passe")) {
            XCTAssertEqual($0 as? Backup.Failure, .wrongPassword)
        }
    }

    func testShortPasswordAndOtherFilesAreRefused() throws {
        let archive = try sampleArchive()
        XCTAssertThrowsError(try Backup.seal(archive, password: "court")) {
            XCTAssertEqual($0 as? Backup.Failure, .passwordTooShort)
        }
        XCTAssertThrowsError(try Backup.open(Data("pas une sauvegarde du tout".utf8), password: password)) {
            XCTAssertEqual($0 as? Backup.Failure, .notABackup)
        }
    }

    func testNewerFormatIsRefused() throws {
        var archive = try sampleArchive()
        archive.formatVersion = Backup.formatVersion + 1
        let data = try Backup.seal(archive, password: password)
        XCTAssertThrowsError(try Backup.open(data, password: password)) {
            XCTAssertEqual($0 as? Backup.Failure, .newerFormat(Backup.formatVersion + 1))
        }
    }

    func testRestoreReplacesEverythingAndKeepsTheRunInProgressOfThisDevice() throws {
        let archive = try sampleArchive()
        write("logs.json", "[{\"ancien\":1}]", in: target)
        write("archive-old-v1.json", "{}", in: target)     // pas dans la sauvegarde : disparaît
        write("plan-export-v1.json", "{}", in: target)     // export : n'est pas touché
        UserDefaults().setPersistentDomain(["ancien": 1, "brake:2026-01-05": true, "runInProgress": "ici"],
                                           forName: targetDomain)

        try Backup.restore(archive, directory: target, defaults: UserDefaults(), domain: targetDomain)

        XCTAssertEqual(read("logs.json", in: target), "[]")
        XCTAssertEqual(read("activities.json", in: target), #"{"fictif":true}"#)
        XCTAssertNil(read("archive-old-v1.json", in: target))
        XCTAssertEqual(read("plan-export-v1.json", in: target), "{}")
        let values = try XCTUnwrap(UserDefaults().persistentDomain(forName: targetDomain))
        XCTAssertEqual(values["trainingDays"] as? String, "1,3,5")
        XCTAssertNil(values["brake:2026-01-05"], "réglage de l'app absent de la sauvegarde : retiré")
        XCTAssertEqual(values["ancien"] as? Int, 1, "clé inconnue : pas touchée")
        XCTAssertEqual(values["runInProgress"] as? String, "ici")
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.appending(path: ".avant-restauration").path))
    }

    func testUnreadableFileRestoresNothing() throws {
        var archive = try sampleArchive()
        archive.files["logs.json"] = Data("pas du json".utf8)
        write("logs.json", "[]", in: target)
        write("activities.json", "{\"avant\":1}", in: target)

        XCTAssertThrowsError(try Backup.restore(archive, directory: target, defaults: UserDefaults(), domain: targetDomain)) {
            XCTAssertEqual($0 as? Backup.Failure, .unreadable("logs.json"))
        }
        XCTAssertEqual(read("activities.json", in: target), "{\"avant\":1}")
    }

    func testFileNamesFromTheBackupCannotLeaveTheFolder() throws {
        var archive = try sampleArchive()
        archive.files["../ailleurs.json"] = Data("{}".utf8)
        XCTAssertThrowsError(try Backup.validate(archive))
    }

    func testSummaryCountsTheSessionsDone() throws {
        let archive = try sampleArchive()
        let summary = Backup.summary(archive)
        XCTAssertEqual(summary.sessionsDone, 0)
        XCTAssertEqual(summary.appVersion, "1.0")
        XCTAssertNil(summary.planName)
    }

    func testEchecDEcritureRemetLesDonneesDAvant() throws {
        var archive = try sampleArchive()
        // Nom trop long pour le système de fichiers : son écriture échoue, après celle des autres (ordre alphabétique).
        archive.files[String(repeating: "z", count: 300) + ".json"] = Data("{}".utf8)
        write("logs.json", "[1]", in: target)
        write("activities.json", "{\"avant\":1}", in: target)
        UserDefaults().setPersistentDomain(["trainingDays": "2,4"], forName: targetDomain)

        XCTAssertThrowsError(try Backup.restore(archive, directory: target, defaults: UserDefaults(), domain: targetDomain))
        XCTAssertEqual(read("logs.json", in: target), "[1]")
        XCTAssertEqual(read("activities.json", in: target), "{\"avant\":1}")
        XCTAssertEqual(UserDefaults().persistentDomain(forName: targetDomain)?["trainingDays"] as? String, "2,4")
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.appending(path: Backup.safetyFolder).path))
    }

    func testRestaurationInterrompueEstAnnuleeAvantTout() throws {
        let safety = target.appending(path: Backup.safetyFolder)
        try FileManager.default.createDirectory(at: safety, withIntermediateDirectories: true)
        write("logs.json", "[\"avant\"]", in: safety)
        write("logs.json", "[\"moitie\"]", in: target)
        try Backup.recoverIfInterrupted(directory: target)
        XCTAssertEqual(read("logs.json", in: target), "[\"avant\"]")
        XCTAssertFalse(FileManager.default.fileExists(atPath: safety.path))
    }

    func testSauvegardeSansPlanNiJournalRefusee() {
        let empty = Backup.Archive(formatVersion: 1, createdAt: .now, appVersion: "1.0", files: [:], defaults: nil)
        XCTAssertThrowsError(try Backup.validate(empty)) { XCTAssertEqual($0 as? Backup.Failure, .notABackup) }
    }

    func testSansReglagesDansLaSauvegardeLesReglagesRestent() throws {
        var archive = try sampleArchive()
        archive.defaults = nil
        UserDefaults().setPersistentDomain(["trainingDays": "2,4"], forName: targetDomain)
        try Backup.restore(archive, directory: target, defaults: UserDefaults(), domain: targetDomain)
        XCTAssertEqual(UserDefaults().persistentDomain(forName: targetDomain)?["trainingDays"] as? String, "2,4")
    }

    func testReglagesDAppleNiSauvegardesNiRemplaces() throws {
        UserDefaults().setPersistentDomain(["AppleLanguages": ["fr"], "trainingDays": "1"], forName: domain)
        write("logs.json", "[]", in: source)
        let archive = try Backup.collect(directory: source, defaults: UserDefaults(), domain: domain, now: .now, appVersion: "1.0")
        let values = try XCTUnwrap(PropertyListSerialization.propertyList(from: archive.defaults!, format: nil) as? [String: Any])
        XCTAssertNil(values["AppleLanguages"])
        XCTAssertEqual(values["trainingDays"] as? String, "1")
    }

    // MARK: Durcissements (audit de sécurité)

    private func settings(of archive: Backup.Archive) throws -> [String: Any] {
        try XCTUnwrap(PropertyListSerialization.propertyList(from: XCTUnwrap(archive.defaults), format: nil) as? [String: Any])
    }

    func testListeBlancheDesReglagesALaSauvegarde() throws {
        write("logs.json", "[]", in: source)
        UserDefaults().setPersistentDomain([
            "trainingDays": "1,3", "brake:2026-01-05": true, "progression:2026-01-05": 1.1,
            "engineVersions": ["plan": 3], "UIPreferredContentSizeCategoryName": "UICTContentSizeCategoryXXXL",
            "_UIFoo": 1, "inconnue": "x"
        ], forName: domain)
        let values = try settings(of: Backup.collect(directory: source, defaults: UserDefaults(), domain: domain,
                                                     now: .now, appVersion: "1.0"))
        XCTAssertEqual(Set(values.keys), ["trainingDays", "brake:2026-01-05", "progression:2026-01-05", "engineVersions"])
    }

    func testSauvegardeHostileNEcritAucunReglageInconnu() throws {
        var archive = try sampleArchive()
        let hostile: [String: Any] = ["UIPreferredContentSizeCategoryName": "UICTContentSizeCategoryAccessibilityXXXL",
                                      "_UIFoo": true, "cleInconnue": "x"]
        archive.defaults = try PropertyListSerialization.data(fromPropertyList: hostile, format: .binary, options: 0)
        UserDefaults().setPersistentDomain(["trainingDays": "2,4"], forName: targetDomain)

        try Backup.restore(archive, directory: target, defaults: UserDefaults(), domain: targetDomain)
        let values = UserDefaults().persistentDomain(forName: targetDomain) ?? [:]
        XCTAssertNil(values["UIPreferredContentSizeCategoryName"])
        XCTAssertNil(values["_UIFoo"])
        XCTAssertNil(values["cleInconnue"])
        XCTAssertNil(Backup.appSettings(in: archive).flatMap { $0.isEmpty ? nil : $0 }, "rien à annoncer non plus")
    }

    func testValeurDeTypeInattenduIgnoree() {
        let values: [String: Any] = ["trainingDays": "1,3", "recoveryAuto": NSObject(), "brake:2026-01-05": [NSObject()]]
        XCTAssertEqual(Set(Backup.appSettings(values).keys), ["trainingDays"])
        XCTAssertTrue(Backup.isPlainValue(["a": [1, 2.5, "x", Data(), Date()]]))
    }

    func testFinDeLaDerniereCourseNiSauvegardeeNiRemplacee() throws {
        write("logs.json", "[]", in: source)
        let ended = Date(timeIntervalSince1970: 5_000)
        UserDefaults().setPersistentDomain(["runInProgressEndedAt": ended, "trainingDays": "1"], forName: domain)
        var archive = try Backup.collect(directory: source, defaults: UserDefaults(), domain: domain, now: .now,
                                         appVersion: "1.0")
        XCTAssertNil(try settings(of: archive)["runInProgressEndedAt"])

        let here = Date(timeIntervalSince1970: 9_000)
        archive.defaults = try PropertyListSerialization.data(
            fromPropertyList: ["runInProgressEndedAt": ended, "trainingDays": "1"], format: .binary, options: 0)
        UserDefaults().setPersistentDomain(["runInProgressEndedAt": here], forName: targetDomain)
        try Backup.restore(archive, directory: target, defaults: UserDefaults(), domain: targetDomain)
        XCTAssertEqual(UserDefaults().persistentDomain(forName: targetDomain)?["runInProgressEndedAt"] as? Date, here)
    }

    func testFichierTropGrosRefuseAvantLecture() throws {
        let url = source.appending(path: "gros.coachsave")
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(Backup.maxFileSize + 1))   // fichier creux : rien n'est écrit
        try handle.close()
        XCTAssertThrowsError(try Backup.load(url)) { XCTAssertEqual($0 as? Backup.Failure, .tooLarge) }
        XCTAssertEqual(Backup.Failure.tooLarge.errorDescription, "Fichier trop gros pour être une sauvegarde de Coach.")

        let small = source.appending(path: "petit.coachsave")
        try Data("abc".utf8).write(to: small)
        XCTAssertEqual(try Backup.load(small), Data("abc".utf8))
    }

    func testEnTeteAuthentifie() throws {
        let data = try Backup.seal(try sampleArchive(), password: password)
        var salt = data
        salt[Backup.magic.count] ^= 0x01
        XCTAssertThrowsError(try Backup.open(salt, password: password))
        var magic = data
        magic[0] ^= 0x01
        XCTAssertThrowsError(try Backup.open(magic, password: password)) {
            XCTAssertEqual($0 as? Backup.Failure, .notABackup)
        }
        XCTAssertEqual(try Backup.open(data, password: password).appVersion, "1.0")
        // Bonne clé, mais contenu scellé sans authentifier l'en-tête : refusé.
        let header = data.prefix(Backup.magic.count + Backup.saltLength)
        let key = try XCTUnwrap(Backup.deriveKey(password, salt: Data(header.dropFirst(Backup.magic.count))))
        let json = try Coding.encoder.encode(try sampleArchive())
        let unbound = try XCTUnwrap(AES.GCM.seal(json, using: key).combined)
        XCTAssertThrowsError(try Backup.open(header + unbound, password: password)) {
            XCTAssertEqual($0 as? Backup.Failure, .wrongPassword)
        }
    }

    func testCreationRateeNeDitPasPasUneSauvegarde() {
        XCTAssertEqual(Backup.Failure.cannotCreate.errorDescription, "Impossible de créer la sauvegarde. Réessaie.")
    }

    func testSauvegardesResteesDansLeDossierTemporaireSupprimees() throws {
        write("Coach-sauvegarde-2026-01-05.coachsave", "x", in: source)
        write("autre.json", "{}", in: source)
        Backup.removeLeftoverFiles(in: source)
        XCTAssertNil(read("Coach-sauvegarde-2026-01-05.coachsave", in: source))
        XCTAssertEqual(read("autre.json", in: source), "{}")
    }
}
