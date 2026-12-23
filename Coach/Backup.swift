// Backup.swift — sauvegarde complète (#238) : tout ce que l'app sait de l'utilisateur dans un seul fichier,
// chiffré par un mot de passe, et sa restauration tout ou rien. Rien n'est envoyé ailleurs : le fichier part
// par le menu de partage d'iOS (Fichiers, AirDrop…).
//
// Contenu : tous les fichiers JSON du dossier de l'app (plan, version d'origine, plans archivés, séances
// faites et ressentis, activités d'autres apps, chronos, réglages, profil et mémoire du coach), sauf les
// exports de plan (`plan-*.json`) ; et tous les réglages gardés dans `UserDefaults` par l'app (jours
// d'entraînement, récupération, freins, conseils déjà montrés…), sauf la course en cours.
// Chiffrement : clé tirée du mot de passe (PBKDF2-SHA256, 200 000 tours, sel de 16 octets), AES-GCM.
// Sans le mot de passe, le fichier est illisible.

import CommonCrypto
import CryptoKit
import Security
import Foundation

enum Backup {
    static let formatVersion = 1
    static let magic = Data("COACHBK1".utf8)
    static let iterations: UInt32 = 200_000
    static let saltLength = 16
    static let minPasswordLength = 8
    /// Extension du fichier partagé.
    static let fileExtension = "coachsave"
    /// Réglage qui n'a pas de sens sur un autre appareil ou plus tard : la course en cours.
    static let excludedDefaults: Set<String> = ["runInProgress"]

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
        case unreadable(String)
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .passwordTooShort: return "Le mot de passe doit faire au moins \(Backup.minPasswordLength) caractères."
            case .wrongPassword: return "Mot de passe incorrect, ou fichier abîmé."
            case .notABackup: return "Ce fichier n'est pas une sauvegarde de Coach."
            case .newerFormat: return "Cette sauvegarde vient d'une version plus récente de Coach : mets l'app à jour."
            case .unreadable(let name): return "La sauvegarde contient un fichier illisible (\(name)) : rien n'a été remplacé."
            case .writeFailed(let name): return "Impossible d'écrire \(name) : tes données d'avant ont été remises."
            }
        }
    }

    /// Fichier repris dans la sauvegarde.
    static func isIncluded(_ name: String) -> Bool {
        name.hasSuffix(".json") && !name.hasPrefix("plan-")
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
        if let domain, var values = defaults.persistentDomain(forName: domain) {
            for key in excludedDefaults { values.removeValue(forKey: key) }
            settings = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        }
        return Archive(formatVersion: formatVersion, createdAt: now, appVersion: appVersion, files: files,
                       defaults: settings)
    }

    /// Fichier chiffré : « COACHBK1 », sel, puis l'archive scellée (AES-GCM).
    static func seal(_ archive: Archive, password: String) throws -> Data {
        guard password.count >= minPasswordLength else { throw Failure.passwordTooShort }
        var salt = Data(count: saltLength)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, saltLength, $0.baseAddress!) }
        let key = try deriveKey(password, salt: salt)
        let json = try Coding.encoder.encode(archive)
        let box = try AES.GCM.seal(json, using: key)
        guard let combined = box.combined else { throw Failure.notABackup }
        return magic + salt + combined
    }

    // MARK: Relire

    static func open(_ data: Data, password: String) throws -> Archive {
        guard data.count > magic.count + saltLength, data.prefix(magic.count) == magic else { throw Failure.notABackup }
        let salt = data.dropFirst(magic.count).prefix(saltLength)
        let sealed = data.dropFirst(magic.count + saltLength)
        let key = try deriveKey(password, salt: Data(salt))
        let json: Data
        do {
            json = try AES.GCM.open(AES.GCM.SealedBox(combined: Data(sealed)), using: key)
        } catch {
            throw Failure.wrongPassword
        }
        guard let archive = try? Coding.decoder.decode(Archive.self, from: json) else { throw Failure.notABackup }
        guard archive.formatVersion <= formatVersion else { throw Failure.newerFormat(archive.formatVersion) }
        return archive
    }

    static func summary(_ archive: Archive) -> Summary {
        let logs = archive.files["logs.json"].flatMap { try? Coding.decoder.decode([SessionLog].self, from: $0) } ?? []
        let plan = archive.files["plan.json"].flatMap { try? Coding.decoder.decode(TrainingPlan.self, from: $0) }
        return Summary(createdAt: archive.createdAt, appVersion: archive.appVersion, sessionsDone: logs.count,
                       planName: plan?.name)
    }

    // MARK: Restaurer

    /// Chaque fichier doit se lire avec son modèle (les autres : JSON valide). Sinon rien n'est remplacé.
    static func validate(_ archive: Archive) throws {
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

    /// Remplace tout par la sauvegarde, tout ou rien : les données d'avant sont mises de côté et remises si une
    /// écriture échoue ; supprimées seulement quand tout a réussi.
    static func restore(_ archive: Archive, directory: URL, defaults: UserDefaults, domain: String?) throws {
        try validate(archive)
        let fm = FileManager.default
        let safety = directory.appending(path: ".avant-restauration")
        try? fm.removeItem(at: safety)
        try fm.createDirectory(at: safety, withIntermediateDirectories: true)
        let existing = ((try? fm.contentsOfDirectory(atPath: directory.path)) ?? []).filter(isIncluded)
        let oldDefaults = domain.flatMap { defaults.persistentDomain(forName: $0) }

        func rollback() {
            for name in ((try? fm.contentsOfDirectory(atPath: directory.path)) ?? []).filter(isIncluded) {
                try? fm.removeItem(at: directory.appending(path: name))
            }
            for name in existing {
                try? fm.moveItem(at: safety.appending(path: name), to: directory.appending(path: name))
            }
            if let domain { defaults.setPersistentDomain(oldDefaults ?? [:], forName: domain) }
            try? fm.removeItem(at: safety)
        }

        do {
            for name in existing {
                try fm.moveItem(at: directory.appending(path: name), to: safety.appending(path: name))
            }
        } catch {
            rollback()
            throw Failure.writeFailed("la copie de secours")
        }
        for (name, data) in archive.files.sorted(by: { $0.key < $1.key }) {
            do {
                try data.write(to: directory.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch {
                rollback()
                throw Failure.writeFailed(name)
            }
        }
        if let domain {
            var values = archive.defaults
                .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:]
            // La course en cours de cet appareil reste.
            for key in excludedDefaults { values[key] = oldDefaults?[key] }
            defaults.setPersistentDomain(values, forName: domain)
        }
        try? fm.removeItem(at: safety)
    }

    // MARK: Clé

    private static func deriveKey(_ password: String, salt: Data) throws -> SymmetricKey {
        let pass = Array(password.utf8)
        var key = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { saltBytes in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pass.map { Int8(bitPattern: $0) }, pass.count,
                                 saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations, &key, key.count)
        }
        guard status == kCCSuccess else { throw Failure.notABackup }
        return SymmetricKey(data: key)
    }
}
