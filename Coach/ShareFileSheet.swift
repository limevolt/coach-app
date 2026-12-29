// ShareFileSheet.swift — feuille de partage d'un fichier déjà préparé en arrière-plan (#34, #20).

import SwiftUI
import UIKit

// MARK: - Partager un fichier préparé

struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    /// Appelé quand la feuille se ferme : vrai si le fichier a été enregistré ou envoyé, faux si annulé.
    let onFinish: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in onFinish(completed) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension View {
    /// Feuille de partage iOS pour un fichier déjà écrit sur le disque.
    /// `onComplete` : vrai si le fichier a été enregistré ou envoyé.
    func shareFileSheet(_ file: Binding<SharedFile?>, onComplete: @escaping (Bool) -> Void = { _ in }) -> some View {
        sheet(item: file) { shared in
            ActivityView(items: [shared.url]) { completed in
                file.wrappedValue = nil
                onComplete(completed)
            }
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
    }
}
