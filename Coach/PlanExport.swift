// PlanExport.swift — le plan en fichier, pour le garder ou le donner (Réglages › Sauvegarde).

import Foundation

/// Le plan en fichier JSON, préparé en arrière-plan pour ne pas figer l'écran (#34).
enum PlanExport {
    static func fileName(for plan: TrainingPlan) -> String {
        let id = plan.planId.replacingOccurrences(of: "/", with: "-")
        return "plan-\(id)-v\(plan.version).json"
    }

    static func file(for plan: TrainingPlan) async throws -> SharedFile {
        let name = fileName(for: plan)
        let url = try await Task.detached(priority: .userInitiated) {
            let url = URL.temporaryDirectory.appending(path: name)
            try Coding.encoder.encode(plan).write(to: url, options: .atomic)
            return url
        }.value
        return SharedFile(url: url)
    }
}
