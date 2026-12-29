// PlanTools.swift — confirmer la réinitialisation du plan

import SwiftUI

// MARK: - Réinitialiser (confirmation)

extension View {
    /// Demande confirmation puis supprime le plan (les journaux sont conservés).
    func resetPlanConfirmation(isPresented: Binding<Bool>, store: PlanStore) -> some View {
        confirmationDialog("Réinitialiser le plan ?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Réinitialiser", role: .destructive) {
                Task { await store.resetPlan() }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le plan est archivé puis retiré de l'iPhone et de la montre. Ton historique (séances faites, ressentis) est conservé, mais le prochain plan démarre sans aucune séance faite. Enregistre une sauvegarde avant si tu veux le garder.")
        }
    }
}
