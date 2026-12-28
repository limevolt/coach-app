// Haptics.swift — vibrations de la montre, fortes aux moments clés pour être senties en plein effort (#24).

import WatchKit

enum Haptics {
    private static var device: WKInterfaceDevice { .current() }

    /// Les 3 dernières secondes d'un minuteur.
    static func tick() { play(.start) }

    /// Départ d'un effort (fin du « Prêt ? », fin du repos) : double vibration forte.
    static func go() {
        play(.notification)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { play(.notification) }
    }

    /// Fin d'un effort, début du repos.
    static func rest() { play(.retry) }

    /// Fin de la séance.
    static func done() {
        play(.success)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { play(.notification) }
    }

    /// Course hors de la cible (#244), à reconnaître sans regarder et sans confondre avec un changement d'étape :
    /// deux coups lents pour ralentir, trois coups rapides pour accélérer.
    static func slowDown() { pulse(.directionDown, count: 2, every: 0.7) }
    static func speedUp() { pulse(.directionUp, count: 3, every: 0.3) }

    /// Coups pas encore donnés : une autre vibration les annule, elles ne se mélangent jamais.
    private static var waiting: [DispatchWorkItem] = []

    private static func play(_ type: WKHapticType) {
        waiting.forEach { $0.cancel() }
        waiting = []
        device.play(type)
    }

    private static func pulse(_ type: WKHapticType, count: Int, every seconds: Double) {
        play(type)
        waiting = (1..<count).map { _ in DispatchWorkItem { device.play(type) } }
        for (i, item) in waiting.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds * Double(i + 1), execute: item)
        }
    }

    /// Simple confirmation d'un appui (« Série faite »).
    static func tap() { play(.click) }
}
