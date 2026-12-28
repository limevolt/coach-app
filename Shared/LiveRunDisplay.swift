// LiveRunDisplay.swift — ce que l'écran d'une course menée par Coach montre à un instant (#244, étape 2, maquette).
// Le nom de l'étape en haut, ce qui reste au centre, la cible en bas. Fonctions pures, une règle = un test.
// - La coche veut dire « dans la cible » : jamais sans mesure fiable, jamais hors de la cible.
// - Le bandeau reste jusqu'au retour dans la cible. Jamais d'allure inventée : « –:-- » quand on ne sait pas.
// ⚠️ Fichier partagé : appartient aux deux cibles (dossier Shared/).

import Foundation

struct LiveRunDisplay: Equatable {
    /// Ligne du bas. Le texte lu par VoiceOver est dans `spoken`.
    enum Line: Equatable {
        case inside(String)
        /// Hors de la cible sans alerte, sans cible, ou mesure pas encore fiable.
        case plain(String)
        case warning(up: Bool, String)
        case gpsLost
    }

    /// « Fraction 3 sur 6 », « Échauffement »…
    var label: String
    /// Chiffre géant, et son unité en petit (« m », « km ») ; vide pour un temps.
    var value: String
    var unit = ""
    /// Étape sans fin : temps écoulé, pas un reste.
    var isElapsed = false
    /// Distance qui n'avance plus (GPS perdu).
    var isFrozen = false
    var line: Line
    var spokenLine: String
    /// Pendant une récupération : ce qui arrive (« 2 min à 4:50 »).
    var upcoming: String?
    /// Étape sans fin suivie d'une autre : un bouton pour y passer.
    var showsNext = false
    /// Hors de la cible ou GPS perdu : le mot à montrer sous le grand chiffre (« Ralentis »).
    var notice: String?
    /// Décompte « 3, 2, 1 » : la suite s'affiche dessous.
    var isCounting = false
    /// La cible se lit au pouls (sinon à l'allure).
    var isByHeart = false

    /// `gpsLost` : la montre ne reçoit plus de position ; une distance qui n'arrive plus ne le prouve pas (feu rouge).
    /// `zone` : la zone (1 à 5) d'un pouls. Nil si la course est finie.
    init?(_ run: LiveRun, gpsLost: Bool = false, zone: (Double) -> Int?) {
        guard let step = run.step else { return nil }
        label = Self.label(step)
        switch run.remaining {
        case .seconds(let left): value = Self.clock(left.rounded(.up))
        case .meters(let left):
            (value, unit) = Self.distance(left)
            isFrozen = gpsLost
        case .open, nil:
            value = Self.clock(run.stepSeconds.rounded(.down))
            isElapsed = true
            showsNext = run.next != nil
        }
        isCounting = run.countdown != nil
        if let count = run.countdown { (value, unit) = ("\(count)", "") }
        if step.kind == .recovery || step.kind == .ready || isCounting { upcoming = run.next.map(Self.summary) }
        let measure = Self.measure(run, step: step, zone: zone)
        let aim = run.aim(zone: zone)
        if case .zone = step.target { isByHeart = true }
        if gpsLost, !isByHeart {
            line = .gpsLost
            spokenLine = "GPS perdu"
        } else if run.warning == .tooLow, aim == .below, case .zone(let target) = step.target, target < 4 {
            // En facile, un pouls bas n'est pas une faute : dit sans alerte.
            line = .plain(measure.text)
            spokenLine = "Tu peux accélérer, \(measure.spoken)"
            notice = "Tu peux accélérer"
        } else if let warning = run.warning, aim == .above || aim == .below {
            // Mesure périmée (plus rien n'arrive) : pas de bandeau, il parlerait du passé.
            let up = warning == .tooSlow || warning == .tooLow
            line = .warning(up: up, "\(up ? "Accélère" : "Ralentis")\(measure.short.map { " · " + $0 } ?? "")")
            spokenLine = "\(up ? "Accélère" : "Ralentis"), \(measure.spoken)"
        } else if gpsLost, isFrozen {
            line = .gpsLost
            spokenLine = "GPS perdu"
        } else if aim == .inside, measure.short != nil {
            line = .inside(measure.text)
            spokenLine = "Dans la cible, \(measure.spoken)"
        } else {
            line = .plain(measure.text)
            spokenLine = measure.spoken
        }
        switch line {
        case .warning(let up, _): notice = up ? "Accélère" : "Ralentis"
        case .gpsLost: notice = "GPS perdu"
        case .inside, .plain: break
        }
    }

    // MARK: Textes

    static func label(_ step: LiveRunStep) -> String {
        let count = step.repetitions > 1 ? " \(step.repetition) sur \(step.repetitions)" : ""
        switch step.kind {
        case .warmup: return "Échauffement"
        case .ready: return "Quand tu veux"
        case .cooldown: return "Retour au calme"
        case .recovery: return "Récup" + count
        // Une seule fois : « Course », jamais « Fraction 1 sur 1 ».
        case .work: return step.goal == .open ? "Libre" + count : count.isEmpty ? "Course" : "Fraction" + count
        }
    }

    /// Sous le chiffre géant : « mètres restants », « restant », « écoulé ».
    var caption: String {
        if isElapsed { return "écoulé" }
        switch unit {
        case "m": return "mètres restants"
        case "km": return "km restants"
        default: return "restant"
        }
    }

    /// « 2 min à 4:50 », « 400 m en zone 4 », « Retour au calme ».
    static func summary(_ step: LiveRunStep) -> String {
        if step.kind == .cooldown { return "Retour au calme" }
        if step.kind == .ready { return "quand tu veux" }
        let goal: String
        switch step.goal {
        case .seconds(let s): goal = Durations.label(Int(s.rounded()))
        case .meters(let m):
            goal = exactDistance(m)
        case .open: goal = "Libre"
        }
        switch step.target {
        case .speed(let slow, let fast): return "\(goal) à \(pace(2 / (1 / slow + 1 / fast)))"
        case .zone(let zone): return "\(goal) en zone \(zone)"
        case nil: return goal
        }
    }

    /// Allure au kilomètre d'une vitesse (m/s) ; plus lent que 20 min/km : « –:-- », ce n'est plus une allure de course.
    static func pace(_ speed: Double?) -> String {
        guard let speed, speed > 1000.0 / 1200 else { return "–:--" }
        return clock((1000 / speed).rounded())
    }

    /// Reste de distance, arrondi au-dessus : « 240 m » (à 10 m près), « 1,2 km » à partir de 1 000 m.
    static func distance(_ meters: Double) -> (String, String) {
        let tens = Int((meters / 10).rounded(.up)) * 10
        if tens < 1000 { return ("\(tens)", "m") }
        let tenths = Int((meters / 100).rounded(.up))
        return ("\(tenths / 10),\(tenths % 10)", "km")
    }

    /// Objectif d'une étape, sans arrondir au-dessus : « 425 m », « 1,25 km ».
    static func exactDistance(_ meters: Double) -> String {
        let m = Int(meters.rounded())
        guard m >= 1000 else { return "\(m) m" }
        let hundredths = Int((meters / 10).rounded())
        var decimals = String(format: "%02d", hundredths % 100)
        while decimals.hasSuffix("0") { decimals.removeLast() }
        return "\(hundredths / 100)\(decimals.isEmpty ? "" : "," + decimals) km"
    }

    /// « 1:24 », « 1:05:20 » à partir d'une heure.
    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60)
            : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    /// Poignet baissé : pas de secondes, au même endroit et à la même taille (« 1:-- », « 1:05:-- »).
    static func withoutSeconds(_ clock: String) -> String {
        guard clock.contains(":") else { return clock }
        return clock.dropLast(2) + "--"
    }

    private static func measure(_ run: LiveRun, step: LiveRunStep, zone: (Double) -> Int?)
        -> (text: String, short: String?, spoken: String) {
        if case .zone = step.target {
            guard let bpm = run.heartRate else { return ("– –", nil, "pouls pas encore lu") }
            let beats = "\(Int(bpm.rounded()))"
            let name = zone(bpm).map { "Zone \($0)" }
            return ([name, beats].compactMap { $0 }.joined(separator: " · "), beats,
                    [name, "\(beats) battements"].compactMap { $0 }.joined(separator: ", "))
        }
        let pace = pace(run.speed)
        guard pace != "–:--" else {
            let spoken = run.speed == nil ? "allure pas encore connue" : run.stopped ? "à l'arrêt" : "allure très lente"
            return (pace + " /km", nil, spoken)
        }
        return (pace + " /km", pace, "\(pace) par kilomètre")
    }
}
