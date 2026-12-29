// CoachStorage.swift — coach local (#52) : réglages du plan, profil et mémoire du coach, enregistrés
// uniquement sur l'iPhone, chiffrés au repos (lisibles après le premier déverrouillage, pour que l'app
// puisse les lire en arrière-plan). Rien n'est envoyé ailleurs.
// Un fichier présent mais illisible n'est jamais écrasé par des valeurs par défaut.

import Foundation

enum CoachStorage {
    /// Remplacé seulement par les tests (équipe de sportifs fictifs, #165) : jamais les fichiers de l'app.
    #if DEBUG
    nonisolated(unsafe) static var folder = URL.documentsDirectory
    #else
    static let folder = URL.documentsDirectory
    #endif
    private static var settingsURL: URL { folder.appending(path: "coach-settings.json") }
    private static var profileURL: URL { folder.appending(path: "coach-profile.json") }
    private static var memoryURL: URL { folder.appending(path: "coach-memory.json") }

    /// Mode démo (captures) : les réglages du plan créé par l'assistant restent en mémoire, jamais sur l'appareil.
    nonisolated(unsafe) private static var demoSettings: PlanSettings?

    /// Mode démo : tests 3 km fictifs (#168, lot 3), un toutes les 4 semaines jusqu'à aujourd'hui.
    private static var demoMemory: CoachMemory {
        var memory = CoachMemory()
        let count = DemoMode.runTestSeconds.count
        memory.runTests = DemoMode.runTestSeconds.enumerated().map { i, seconds in
            let day = Calendar.current.date(byAdding: .day, value: -28 * (count - 1 - i), to: .now) ?? .now
            return RunTestResult(date: Day.key(day), seconds: seconds, sessionId: "demo-test-\(i)")
        }
        return memory
    }

    static func loadSettings() -> PlanSettings? {
        guard !DemoMode.isOn else { return demoSettings ?? DemoCoach.settings }
        return load(PlanSettings.self, from: settingsURL)
    }

    /// Mode démo : profil en mémoire, pour voir un changement de matériel (#46).
    nonisolated(unsafe) private static var demoProfile = AthleteProfile()

    static func loadProfile() -> AthleteProfile {
        guard !DemoMode.isOn else { return demoProfile }
        return load(AthleteProfile.self, from: profileURL) ?? AthleteProfile()
    }

    /// Profil pour un calcul du plan (#200) : nil s'il existe mais ne se lit pas (iPhone pas encore déverrouillé),
    /// pour ne pas calculer avec le profil par défaut (zones à ménager perdues).
    static func loadProfileForPlanChange() -> AthleteProfile? {
        guard !DemoMode.isOn else { return demoProfile }
        return readableProfile(at: profileURL)
    }

    /// Profil enregistré à cette adresse ; le profil par défaut s'il n'y en a pas, nil s'il ne se lit pas.
    static func readableProfile(at url: URL) -> AthleteProfile? {
        guard FileManager.default.fileExists(atPath: url.path) else { return AthleteProfile() }
        return load(AthleteProfile.self, from: url)
    }

    static func loadMemory() -> CoachMemory {
        guard !DemoMode.isOn else { return demoMemory }
        return load(CoachMemory.self, from: memoryURL) ?? CoachMemory()
    }

    static func save(settings: PlanSettings, profile: AthleteProfile) throws {
        guard !DemoMode.isOn else { demoSettings = settings; demoProfile = profile; return }
        try write(settings, to: settingsURL)
        try write(profile, to: profileURL)
    }

    /// Réglages seuls (intensité changée en cours de plan, #46).
    static func save(settings: PlanSettings) throws {
        guard !DemoMode.isOn else { demoSettings = settings; return }
        try write(settings, to: settingsURL)
    }

    /// Changement en cours de plan (#200) : réglages, profil (s'il change) et `also` (le plan) enregistrés d'un seul
    /// bloc. Si une écriture échoue, les fichiers déjà écrits reviennent à leur état d'avant.
    /// Profil présent mais illisible : rien n'est écrit (on n'écrase pas un profil avec celui par défaut).
    static func save(settings: PlanSettings, profile: AthleteProfile?, with also: [FileWrite]) throws {
        guard !DemoMode.isOn else {
            demoSettings = settings
            if let profile { demoProfile = profile }
            try FileTransaction.write(also)
            return
        }
        var writes = [FileWrite(url: settingsURL, data: try Coding.encoder.encode(settings), options: protection)]
        if let profile {
            if FileManager.default.fileExists(atPath: profileURL.path), load(AthleteProfile.self, from: profileURL) == nil {
                throw CocoaError(.fileReadNoPermission)
            }
            writes.append(FileWrite(url: profileURL, data: try Coding.encoder.encode(profile), options: protection))
        }
        try FileTransaction.write(writes + also)
    }

    /// Jours choisis dans Réglages (#106) : reportés dans les réglages du plan, s'il y en a.
    /// Réglages absents ou illisibles : rien n'est écrit.
    static func update(trainingDays days: Set<Int>) {
        guard !DemoMode.isOn, let settings = loadSettings() else { return }
        try? write(settings.choosingTrainingDays(days), to: settingsURL)
    }

    /// Profil seul (« Ménager le genou », #44). Présent mais illisible : on n'écrase pas.
    static func save(profile: AthleteProfile) throws {
        guard !DemoMode.isOn else { demoProfile = profile; return }
        if FileManager.default.fileExists(atPath: profileURL.path), load(AthleteProfile.self, from: profileURL) == nil {
            throw CocoaError(.fileReadNoPermission)
        }
        try write(profile, to: profileURL)
    }

    static func save(memory: CoachMemory) throws {
        guard !DemoMode.isOn else { return }
        // Mémoire présente mais illisible (téléphone pas encore déverrouillé) : on n'écrase pas.
        if FileManager.default.fileExists(atPath: memoryURL.path), load(CoachMemory.self, from: memoryURL) == nil {
            throw CocoaError(.fileReadNoPermission)
        }
        try write(memory, to: memoryURL)
    }

    private static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? Coding.decoder.decode(T.self, from: data)
    }

    /// Chiffrés au repos, lisibles après le premier déverrouillage.
    private static let protection: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]

    private static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try Coding.encoder.encode(value).write(to: url, options: protection)
    }
}

/// Un fichier à écrire, avec sa protection.
struct FileWrite {
    var url: URL
    var data: Data
    var options: Data.WritingOptions
}

/// Plusieurs fichiers écrits d'un seul bloc (#200) : si une écriture échoue, ceux déjà écrits reprennent leur contenu
/// d'avant (ou disparaissent s'ils n'existaient pas), avec la même protection.
enum FileTransaction {
    static func write(_ writes: [FileWrite]) throws {
        // Contenu d'avant de chaque fichier. Un fichier présent mais illisible (téléphone verrouillé) : on n'écrit rien,
        // faute de pouvoir revenir en arrière.
        let before: [Data?] = try writes.map { w in
            guard FileManager.default.fileExists(atPath: w.url.path) else { return nil }
            return try Data(contentsOf: w.url)
        }
        for (i, w) in writes.enumerated() {
            do {
                try w.data.write(to: w.url, options: w.options)
            } catch {
                for j in (0..<i).reversed() {
                    if let old = before[j] {
                        try? old.write(to: writes[j].url, options: writes[j].options)
                    } else {
                        try? FileManager.default.removeItem(at: writes[j].url)
                    }
                }
                throw error
            }
        }
    }
}
