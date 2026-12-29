// DemoMode.swift — mode démo pour les captures automatiques (tests d'interface)
// Activé uniquement en build Debug, par les tests : rien n'est lu ni écrit sur l'appareil,
// pas de Santé, pas de synchronisation iPhone ↔ montre.
//   COACH_DEMO_PLAN = plan JSON à afficher (variable d'environnement)
//   -coachDemo      = mode démo sans plan (écran vide)

import Foundation

enum DemoMode {
    #if DEBUG
    static let planJSON: String? = ProcessInfo.processInfo.environment["COACH_DEMO_PLAN"]
    static let isOn: Bool = planJSON != nil || ProcessInfo.processInfo.arguments.contains("-coachDemo")
    /// Séances marquées « faites » (identifiants séparés par des virgules).
    static let doneIds: [String] = (ProcessInfo.processInfo.environment["COACH_DEMO_DONE"] ?? "")
        .split(separator: ",").map(String.init)
    /// Séances Santé fictives (#54) : « jours depuis aujourd'hui:sport:minutes:FC:km8.4 » (FC et distance facultatifs), séparées par des virgules.
    /// Ex. « 0:squash:55:152,-2:hiking:100:112 ».
    static let activitySpecs: [String] = (ProcessInfo.processInfo.environment["COACH_DEMO_ACTIVITIES"] ?? "")
        .split(separator: ",").map(String.init)
    /// Douleur signalée sur les séances faites (#44), ex. « knee ».
    static let painZone: String? = ProcessInfo.processInfo.environment["COACH_DEMO_PAIN"]
    /// Séance qui « tourne sur la montre » (#146) : l'iPhone reçoit un faux état toutes les 5 s.
    static let watchSessionId: String? = ProcessInfo.processInfo.environment["COACH_DEMO_WATCH"]
    /// État de récupération de la nuit (#186) : « fresh », « low », « veryLow ».
    static let recovery: String? = ProcessInfo.processInfo.environment["COACH_DEMO_RECOVERY"]
    /// Temps fictifs de tests 3 km (#168, lot 3), en secondes, du plus ancien au plus récent : « 845,822,798 ».
    static let runTestSeconds: [Double] = (ProcessInfo.processInfo.environment["COACH_DEMO_RUNTESTS"] ?? "")
        .split(separator: ",").compactMap { Double($0) }
    /// Record fictif d'un WOD (#219), en secondes.
    static let renfoRecordSeconds: Int? = ProcessInfo.processInfo.environment["COACH_DEMO_RENFO_RECORD"].flatMap { Int($0) }
    /// Ouvre l'écran du résultat du dernier test au lancement.
    static let showsRunTestResult: Bool = ProcessInfo.processInfo.arguments.contains("-runTestResult")
    /// Mini-séances des jours de repos activées (#205).
    static let restDayMini: Bool = ProcessInfo.processInfo.arguments.contains("-restDayMini")
    /// Fête d'un nouveau badge au lancement (#220).
    static let badgeParty: Bool = ProcessInfo.processInfo.arguments.contains("-badgeParty")
    /// Fenêtre « Ton plan est à jour » au lancement.
    static let planNews: Bool = ProcessInfo.processInfo.arguments.contains("-planNews")
    /// Le coach poste ses messages (« C'était comment ? », mot du lundi) comme dans la vraie app (#286).
    static let coachTalks: Bool = ProcessInfo.processInfo.arguments.contains("-coachTalks")
    /// Le coach propose le bloc course (#293), avec des chiffres fictifs.
    static let raceFocus: Bool = ProcessInfo.processInfo.arguments.contains("-raceFocus")
    /// Sans montre jumelée : l'iPhone mène la séance.
    static let hasWatch: Bool = !ProcessInfo.processInfo.arguments.contains("-coachNoWatch")
    /// Montre : la course menée par Coach (#244), et une question du coach (#290).
    static var watchExtras: WatchExtras {
        let arguments = ProcessInfo.processInfo.arguments
        return WatchExtras(coachLeadsRuns: arguments.contains("-coachLeadsRuns"), maxHeartRate: 185,
                           ask: arguments.contains("-coachAsk")
                               ? CoachAsk(id: "demo", text: "Course hier : pas faite. On la remet ?", replies: ["Jeudi", "On la saute"]) : nil,
                           minutes: Dictionary(uniqueKeysWithValues: (plan?.sessions ?? []).map { ($0.id, 30) }))
    }
    #else
    static let watchExtras = WatchExtras()
    static let coachTalks = false
    static let badgeParty = false
    static let planNews = false
    static let hasWatch = true
    static let restDayMini = false
    static let planJSON: String? = nil
    static let isOn = false
    static let doneIds: [String] = []
    static let activitySpecs: [String] = []
    static let painZone: String? = nil
    static let watchSessionId: String? = nil
    static let recovery: String? = nil
    static let runTestSeconds: [Double] = []
    static let renfoRecordSeconds: Int? = nil
    static let showsRunTestResult = false
    #endif

    static var plan: TrainingPlan? {
        guard let planJSON else { return nil }
        var plan = try? Coding.decoder.decode(TrainingPlan.self, from: Data(planJSON.utf8))
        // Comme un vrai plan : le déroulé guidé vient des trois parties du renfo.
        for i in plan?.sessions.indices ?? 0..<0 {
            if let renfo = plan?.sessions[i].renfo { plan?.sessions[i].strength = renfo.flattened }
        }
        return plan
    }
}
