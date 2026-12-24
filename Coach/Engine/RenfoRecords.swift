// RenfoRecords.swift — records des WOD (#219, étape 3b) : après une séance guidée, le temps (pyramide) ou les
// tours (max de tours) du WOD mettent à jour son record ; une réussite fait monter les répétitions (ou passer
// à la variante), et les séances de renfo à venir avec ce WOD sont refaites avec ce nouveau niveau.

import Foundation

enum RenfoRecords {
    /// Effort ressenti qui bloque la montée : 10, ou 9 deux séances de WOD de suite (un WOD se fait à fond, 9 est
    /// fréquent ; décision du 23/12/2026, #219).
    static let hardRPE = 10
    static let repeatedRPE = 9
    /// Sans effort ressenti noté, délai avant de compter le WOD quand même.
    static let waitForFeedback: TimeInterval = 2 * 3600
    /// Records enregistrés (jamais ceux de l'appareil pendant les tests ; remplaçable dans les tests).
    nonisolated(unsafe) static var stored: () -> [String: RenfoRecord] = {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil ? [:] : CoachStorage.loadMemory().renfoRecords
    }
    /// Au-delà, un journal n'est plus compté (jamais un vieux résultat sur le record actuel).
    static let maxAge: TimeInterval = 7 * 24 * 3600

    /// Modèle de WOD d'une clé de record (« lower-A.L0.+1|… » → « lower-A »).
    static func templateId(_ recordKey: String) -> String {
        String(recordKey.split(separator: ".", maxSplits: 1).first ?? Substring(recordKey))
    }

    /// Records après une séance faite. `log.chrono` vide, déjà compté ou séance sans WOD : rien ne change.
    static func after(_ log: SessionLog, session: PlannedSession, memory: CoachMemory,
                      blocksIncrease: Bool) -> CoachMemory {
        let logId = log.id.uuidString
        guard let renfo = session.renfo, let results = log.chrono, !results.isEmpty,
              !memory.renfoCountedLogs.contains(logId) else { return memory }
        var memory = memory
        let rpe = log.rpe ?? 0
        let repeated = rpe >= repeatedRPE && (memory.renfoLastRPE ?? 0) >= repeatedRPE
        let hard = rpe >= hardRPE || repeated || log.fatigued == true || log.pain?.marked == true
        for block in renfo.blocks {
            guard let key = block.recordKey,
                  let result = results.first(where: { $0.kind == block.kind && $0.format == block.format }) else { continue }
            // Séries passées ou max de tours arrêté avant la fin : le résultat ne compte pas.
            if result.complete == false { continue }
            if block.format == .amrap && result.rounds == nil { continue }
            if block.format != .amrap && result.sec == nil { continue }
            let id = templateId(key)
            memory.renfoRecords[id] = RenfoProgress.after(
                memory.renfoRecords[id], block: block,
                result: RenfoResult(sec: result.sec, rounds: result.rounds, reps: result.reps, hard: hard),
                blocksIncrease: blocksIncrease)
        }
        memory.renfoCountedLogs = Array((memory.renfoCountedLogs + [logId]).suffix(500))
        // Effort non noté : la série de 9 continue (oublier de noter ne fait pas sauter le garde-fou).
        if let rpe = log.rpe { memory.renfoLastRPE = rpe }
        return memory
    }

    /// Séances de renfo à venir (après `today`, pas faites) refaites avec les records : même longueur, même
    /// contexte ; seul le WOD change quand son niveau a changé. Restent telles quelles : séance sans contexte,
    /// séance générée (#235), séance dont la durée a été choisie (« Adapter ») et séance déjà changée par le coach
    /// (douleur, forme du jour…).
    static func refreshed(_ sessions: [PlannedSession], records: [String: RenfoRecord], today: String,
                          done: Set<String>) -> [PlannedSession] {
        sessions.map { s in
            guard s.date > today, !done.contains(s.id), !s.isGenerated, s.coachNote == nil,
                  !SessionDuration.isAdapted(s),
                  let renfo = s.renfo, let ctx = renfo.context,
                  let builder = RenfoBuilder(context: ctx, length: renfo.length, records: records) else { return s }
            let rebuilt = builder.build()
            guard rebuilt.wod?.recordKey != renfo.wod?.recordKey, !rebuilt.blocks.isEmpty else { return s }
            var s = s
            s.renfo = rebuilt
            s.strength = rebuilt.flattened
            return s
        }
    }

    /// Record à montrer pour un WOD (même contenu seulement : après une montée, l'ancien record ne compte plus).
    static func record(for block: RenfoBlock, in records: [String: RenfoRecord]) -> RenfoRecord? {
        guard let key = block.recordKey, let r = records[templateId(key)], r.key == key else { return nil }
        return r.bestSec != nil || r.bestRounds != nil ? r : nil
    }

    /// Objectif après une montée (temps à ne pas dépasser ou répétitions à atteindre), si ce WOD vient de monter.
    static func target(for block: RenfoBlock, in records: [String: RenfoRecord]) -> RenfoRecord? {
        guard let key = block.recordKey, let r = records[templateId(key)], r.key != key,
              r.targetSec != nil || r.targetReps != nil else { return nil }
        return r
    }
}
