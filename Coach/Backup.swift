// Backup.swift — sauvegarde complète (#238) : tout ce que l'app sait de l'utilisateur dans un seul fichier,
// chiffré par un mot de passe, et sa restauration tout ou rien. Rien n'est envoyé ailleurs : le fichier part
// par le menu de partage d'iOS (Fichiers, AirDrop…).
//
// Contenu : tous les fichiers JSON du dossier de l'app (plan, version d'origine, plans archivés, séances
// faites et ressentis, activités d'autres apps, chronos, réglages, profil et mémoire du coach), sauf les
// exports de plan (`plan-*.json`) ; et les réglages `UserDefaults` connus de l'app (liste blanche : jours
// d'entraînement, récupération, freins, conseils déjà montrés…), sauf ceux propres à l'appareil.
// Chiffrement : clé tirée du mot de passe (PBKDF2-SHA256, 600 000 tours, sel de 16 octets), AES-GCM ; l'en-tête
// (« COACHBK1 » et sel) est authentifié avec le contenu.
// Sans le mot de passe, le fichier est illisible.

import CommonCrypto
import CryptoKit
import Security
import Foundation

enum Backup {
    static let formatVersion = 1
    static let magic = Data("COACHBK1".utf8)
    static let iterations: UInt32 = 600_000
    static let saltLength = 16
    static let minPasswordLength = 8
    /// Extension du fichier partagé.
    static let fileExtension = "coachsave"
    /// Fichier plus gros : refusé avant d'être lu.
    static let maxFileSize = 50 * 1024 * 1024
    /// Réglages propres à cet appareil et à ce moment (course en cours et fin de la dernière, synchronisation,
    /// date de la dernière sauvegarde) : jamais sauvegardés ni remplacés.
    static let deviceDefaults: Set<String> = [RunInProgress.key, RunInProgress.endedKey, "lastSyncDay", "lastBackupAt"]
    /// Liste blanche : seuls ces réglages de l'app sont sauvegardés et restaurés ; tout le reste (réglages d'Apple,
    /// d'UIKit, clés inconnues) est ignoré. `lastReset` (dernière réinitialisation du plan) est sauvegardé : il dit
    /// quelles séances Santé sont d'un ancien plan.
    static let appDefaults: Set<String> = [TrainingDays.key, CoachReminder.after.rawValue, CoachReminder.missed.rawValue,
                                           CoachReminder.big.rawValue, PlanStore.recoveryAutoKey, PlanStore.engineVersionsKey,
                                            "lastReset"]
    /// Réglages datés (un par jour, semaine ou séance).
    static let appDefaultPrefixes = [PlanStore.recoveryKeptPrefix, PlanStore.recoveryStatePrefix, PlanStore.riskKeyPrefix,
                                     PlanStore.progressionKeyPrefix, PlanStore.midweekKeyPrefix, PlanStore.brakeKeyPrefix,
                                     PlanStore.decidedKeyPrefix, PlanStore.runTestShownPrefix]
    /// Copie de secours pendant une restauration.
    static let safetyFolder = ".avant-restauration"
    /// Dans la copie de secours : fichiers présents avant la restauration et réglages d'avant.
    static let manifestName = ".avant.plist"

    static func isAppSetting(_ key: String) -> Bool {
        !deviceDefaults.contains(key) && (appDefaults.contains(key) || appDefaultPrefixes.contains { key.hasPrefix($0) })
    }

    /// Valeur de liste de propriétés simple : nombre (Bool, Int, Double), texte, données, date, ou tableau et
    /// dictionnaire de celles-ci (profondeur limitée).
    static func isPlainValue(_ value: Any, depth: Int = 0) -> Bool {
        guard depth < 4 else { return false }
        switch value {
        case is NSNumber, is String, is Data, is Date: return true
        case let array as [Any]: return array.allSatisfy { isPlainValue($0, depth: depth + 1) }
        case let dict as [String: Any]: return dict.values.allSatisfy { isPlainValue($0, depth: depth + 1) }
        default: return false
        }
    }

    /// Réglages gardés : clé de la liste blanche et valeur simple.
    static func appSettings(_ values: [String: Any]) -> [String: Any] {
        values.filter { isAppSetting($0.key) && isPlainValue($0.value) }
    }

    /// Réglages d'une sauvegarde, filtrés.
    static func appSettings(in archive: Archive) -> [String: Any]? {
        guard let settings = archive.defaults,
              let values = try? PropertyListSerialization.propertyList(from: settings, format: nil) as? [String: Any]
        else { return nil }
        return appSettings(values)
    }

    struct Archive: Codable, Equatable {
        var formatVersion: Int
        var createdAt: Date
        var appVersion: String
        /// Nom du fichier → contenu.
        var files: [String: Data]
        /// Réglages `UserDefaults` de l'app, en liste de propriétés binaire.
        var defaults: Data?
    }

    /// Ce que montre l'app avant de restaurer.
    struct Summary: Equatable {
        var createdAt: Date
        var appVersion: String
        var sessionsDone: Int
        var planName: String?
    }

    enum Failure: LocalizedError, Equatable {
        case passwordTooShort
        case wrongPassword
        case notABackup
        case newerFormat(Int)
        case tooLarge
        case cannotCreate
        case unreadable(String)
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .passwordTooShort: return "Le mot de passe doit faire au moins \(Backup.minPasswordLength) caractères."
            case .wrongPassword: return "Mot de passe incorrect, ou fichier abîmé."
            case .notABackup: return "Ce fichier n'est pas une sauvegarde de Coach."
            case .newerFormat: return "Cette sauvegarde vient d'une version plus récente de Coach : mets l'app à jour."
            case .tooLarge: return "Fichier trop gros pour être une sauvegarde de Coach."
            case .cannotCreate: return "Impossible de créer la sauvegarde. Réessaie."
            case .unreadable(let name): return "La sauvegarde contient un fichier illisible (\(name)) : rien n'a été remplacé."
            case .writeFailed(let name): return "Impossible d'écrire \(name) : tes données d'avant ont été remises."
            }
        }
    }

    /// Fichier repris dans la sauvegarde.
    static func isIncluded(_ name: String) -> Bool {
        // Un fichier abîmé mis de côté (« …-illisible.json ») rendrait la sauvegarde impossible à relire.
        name.hasSuffix(".json") && !name.hasPrefix("plan-") && !name.hasSuffix("-illisible.json")
    }

    // MARK: Enregistrer

    /// Contenu à sauvegarder : fichiers du dossier et réglages du domaine `domain` (identifiant de l'app).
    static func collect(directory: URL, defaults: UserDefaults, domain: String?, now: Date,
                        appVersion: String) throws -> Archive {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        var files: [String: Data] = [:]
        for name in names where isIncluded(name) {
            files[name] = try Data(contentsOf: directory.appending(path: name))
        }
        var settings: Data?
        if let domain, let all = defaults.persistentDomain(forName: domain) {
            let values = appSettings(all)
            settings = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        }
        return Archive(formatVersion: formatVersion, createdAt: now, appVersion: appVersion, files: files,
                       defaults: settings)
    }

    /// Fichier chiffré : « COACHBK1 », sel, puis l'archive scellée (AES-GCM, en-tête authentifié).
    static func seal(_ archive: Archive, password: String) throws -> Data {
        guard password.count >= minPasswordLength else { throw Failure.passwordTooShort }
        var salt = Data(count: saltLength)
        let random = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, saltLength, $0.baseAddress!) }
        guard random == errSecSuccess else { throw Failure.cannotCreate }
        guard let key = deriveKey(password, salt: salt) else { throw Failure.cannotCreate }
        let json = try Coding.encoder.encode(archive)
        let header = magic + salt
        guard let box = try? AES.GCM.seal(json, using: key, authenticating: header),
              let combined = box.combined else { throw Failure.cannotCreate }
        return header + combined
    }

    // MARK: Relire

    /// Fichier choisi lu seulement s'il ne dépasse pas `maxFileSize` (taille lue sans ouvrir le fichier).
    static func load(_ url: URL) throws -> Data {
        let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        if let size, size > maxFileSize { throw Failure.tooLarge }
        guard let data = try? Data(contentsOf: url) else { throw Failure.notABackup }
        guard data.count <= maxFileSize else { throw Failure.tooLarge }
        return data
    }

    /// Sauvegardes préparées pour le partage restées dans le dossier temporaire (app fermée avant le partage).
    static func removeLeftoverFiles(in temporary: URL = FileManager.default.temporaryDirectory) {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: temporary.path)) ?? [] where name.hasSuffix(".\(fileExtension)") {
            try? fm.removeItem(at: temporary.appending(path: name))
        }
    }

    static func open(_ data: Data, password: String) throws -> Archive {
        guard data.count > magic.count + saltLength, data.prefix(magic.count) == magic else { throw Failure.notABackup }
        let salt = data.dropFirst(magic.count).prefix(saltLength)
        let sealed = data.dropFirst(magic.count + saltLength)
        guard let key = deriveKey(password, salt: Data(salt)) else { throw Failure.notABackup }
        let json: Data
        do {
            json = try AES.GCM.open(AES.GCM.SealedBox(combined: Data(sealed)), using: key,
                                    authenticating: data.prefix(magic.count + saltLength))
        } catch {
            throw Failure.wrongPassword
        }
        // Version lue d'abord : un format plus récent peut avoir une autre structure.
        struct Header: Decodable { var formatVersion: Int }
        guard let header = try? Coding.decoder.decode(Header.self, from: json) else { throw Failure.notABackup }
        guard header.formatVersion <= formatVersion else { throw Failure.newerFormat(header.formatVersion) }
        guard let archive = try? Coding.decoder.decode(Archive.self, from: json) else { throw Failure.notABackup }
        return archive
    }

    static func summary(_ archive: Archive) -> Summary {
        let logs = (archive.files["logs.json"].flatMap { try? Coding.decoder.decode([SessionLog].self, from: $0) } ?? [])
            .filter { $0.archivedAt == nil && $0.kind == nil }
        let plan = archive.files["plan.json"].flatMap { try? Coding.decoder.decode(TrainingPlan.self, from: $0) }
        return Summary(createdAt: archive.createdAt, appVersion: archive.appVersion, sessionsDone: logs.count,
                       planName: plan?.title)
    }

    // MARK: Restaurer

    /// Chaque fichier doit se lire avec son modèle (les autres : JSON valide). Sinon rien n'est remplacé.
    static func validate(_ archive: Archive) throws {
        // Ni plan ni journal : rien à restaurer, on n'efface pas tout pour rien.
        guard archive.files["plan.json"] != nil || archive.files["logs.json"] != nil else { throw Failure.notABackup }
        for (name, data) in archive.files {
            guard isIncluded(name), !name.contains("/"), !name.hasPrefix(".") else { throw Failure.unreadable(name) }
            let ok: Bool
            switch name {
            case "plan.json": ok = (try? Coding.decoder.decode(TrainingPlan.self, from: data)) != nil
            case "logs.json": ok = (try? Coding.decoder.decode([SessionLog].self, from: data)) != nil
            case "originals.json": ok = (try? Coding.decoder.decode(OriginalsFile.self, from: data)) != nil
            case "timers.json": ok = (try? Coding.decoder.decode([IntervalTemplate].self, from: data)) != nil
            case "coach-settings.json": ok = (try? Coding.decoder.decode(PlanSettings.self, from: data)) != nil
            case "coach-profile.json": ok = (try? Coding.decoder.decode(AthleteProfile.self, from: data)) != nil
            case "mini-seances.json": ok = (try? Coding.decoder.decode(MiniMemory.self, from: data)) != nil
            case "progress.json": ok = (try? Coding.decoder.decode(Achievements.Kept.self, from: data)) != nil
            case "badges.json": ok = (try? Coding.decoder.decode(BadgeBook.self, from: data)) != nil
            case "chat.json": ok = (try? Coding.decoder.decode(ChatThread.self, from: data)) != nil
            case "coach-memory.json": ok = (try? Coding.decoder.decode(CoachMemory.self, from: data)) != nil
            default:
                if name.hasPrefix("archive-") {
                    ok = (try? Coding.decoder.decode(TrainingPlan.self, from: data)) != nil
                } else {
                    ok = (try? JSONSerialization.jsonObject(with: data)) != nil
                }
            }
            guard ok else { throw Failure.unreadable(name) }
        }
        if let settings = archive.defaults,
           (try? PropertyListSerialization.propertyList(from: settings, format: nil)) as? [String: Any] == nil {
            throw Failure.unreadable("réglages")
        }
    }

    /// Remplace tout par la sauvegarde, tout ou rien : les données d'avant vont dans une copie de secours, et
    /// reviennent si une écriture échoue ; la copie n'est supprimée qu'une fois tout réussi. Une restauration
    /// interrompue (app fermée en route) est d'abord annulée (`recoverIfInterrupted`).
    static func restore(_ archive: Archive, directory: URL, defaults: UserDefaults, domain: String?) throws {
        try validate(archive)
        try recoverIfInterrupted(directory: directory, defaults: defaults, domain: domain)
        let fm = FileManager.default
        let safety = directory.appending(path: safetyFolder)
        try fm.createDirectory(at: safety, withIntermediateDirectories: true)
        let existing = ((try? fm.contentsOfDirectory(atPath: directory.path)) ?? []).filter(isIncluded)
        // Ce qu'il y avait avant, écrit avant de toucher à quoi que ce soit : une restauration interrompue
        // (app fermée en route) retire ce qu'elle a écrit et remet fichiers et réglages d'avant.
        do {
            try writeManifest(files: existing, defaults: domain.flatMap { defaults.persistentDomain(forName: $0) },
                              in: safety)
        } catch {
            try? fm.removeItem(at: safety)
            throw Failure.writeFailed("la copie de secours")
        }

        func rollback() {
            try? recoverIfInterrupted(directory: directory, defaults: defaults, domain: domain)
        }

        for name in existing {
            do {
                try fm.moveItem(at: directory.appending(path: name), to: safety.appending(path: name))
            } catch {
                rollback()
                throw Failure.writeFailed("la copie de secours")
            }
        }
        for (name, data) in archive.files.sorted(by: { $0.key < $1.key }) {
            do {
                try data.write(to: directory.appending(path: name),
                               options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch {
                rollback()
                throw Failure.writeFailed(name)
            }
        }
        // Réglages : seulement ceux de l'app, et seulement si la sauvegarde en contient.
        if let domain, let values = appSettings(in: archive) {
            var merged = (defaults.persistentDomain(forName: domain) ?? [:]).filter { !isAppSetting($0.key) }
            for (key, value) in values { merged[key] = value }
            defaults.setPersistentDomain(merged, forName: domain)
        }
        try? fm.removeItem(at: safety)
    }

    /// Copie de secours présente (restauration interrompue ou ratée) : ce que la restauration a écrit est retiré,
    /// les fichiers et réglages d'avant sont remis, puis la copie est supprimée, seulement si tout est revenu.
    static func recoverIfInterrupted(directory: URL, defaults: UserDefaults = .standard,
                                     domain: String? = Bundle.main.bundleIdentifier) throws {
        let fm = FileManager.default
        let safety = directory.appending(path: safetyFolder)
        guard fm.fileExists(atPath: safety.path) else { return }
        let manifest = readManifest(in: safety)
        var failed = false
        if let before = manifest?.files {
            // Fichiers écrits par la restauration, absents avant : retirés (dossier vide au premier lancement).
            let now = ((try? fm.contentsOfDirectory(atPath: directory.path)) ?? []).filter(isIncluded)
            for name in now where !before.contains(name) {
                do { try fm.removeItem(at: directory.appending(path: name)) } catch { failed = true }
            }
        }
        let saved = ((try? fm.contentsOfDirectory(atPath: safety.path)) ?? []).filter(isIncluded)
        for name in saved {
            let target = directory.appending(path: name)
            do {
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                try fm.moveItem(at: safety.appending(path: name), to: target)
            } catch {
                failed = true
            }
        }
        if let domain, let manifest {
            if let before = manifest.defaults {
                defaults.setPersistentDomain(before, forName: domain)
            } else {
                defaults.removePersistentDomain(forName: domain)
            }
        }
        guard !failed else { throw Failure.writeFailed("la copie de secours") }
        try? fm.removeItem(at: safety)
    }

    struct Manifest {
        var files: [String]
        var defaults: [String: Any]?
    }

    static func writeManifest(files: [String], defaults: [String: Any]?, in safety: URL) throws {
        var plist: [String: Any] = ["files": files]
        if let defaults { plist["defaults"] = defaults }
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        try data.write(to: safety.appending(path: manifestName), options: .atomic)
    }

    static func readManifest(in safety: URL) -> Manifest? {
        guard let data = try? Data(contentsOf: safety.appending(path: manifestName)),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let files = plist["files"] as? [String] else { return nil }
        return Manifest(files: files, defaults: plist["defaults"] as? [String: Any])
    }

    /// Réglages restaurés réécrits un par un dans `defaults` : les vues qui les observent (`@AppStorage`) les voient.
    static func announceRestoredSettings(_ archive: Archive, defaults: UserDefaults = .standard) {
        for (key, value) in appSettings(in: archive) ?? [:] { defaults.set(value, forKey: key) }
    }

    // MARK: Clé

    /// Nil si la dérivation échoue.
    static func deriveKey(_ password: String, salt: Data) -> SymmetricKey? {
        // Même mot de passe tapé autrement (é composé ou non) : même clé.
        let pass = Array(password.precomposedStringWithCanonicalMapping.utf8)
        var key = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { saltBytes in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pass.map { Int8(bitPattern: $0) }, pass.count,
                                 saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations, &key, key.count)
        }
        guard status == kCCSuccess else { return nil }
        return SymmetricKey(data: key)
    }
}
