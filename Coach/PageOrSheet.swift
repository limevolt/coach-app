// PageOrSheet.swift — une seule façon d'ouvrir (retour du propriétaire, 27/12/2026) : dans les Réglages, tout est une
// page, avec la flèche et le glissement depuis le bord gauche pour revenir. Ailleurs (chat, création), une feuille.

import SwiftUI

/// Les Réglages, ouverts depuis l'accueil ou le plan.
struct SettingsRoute: Hashable {}

extension EnvironmentValues {
    /// Vrai dans les Réglages : ce qui s'ouvre est une page.
    @Entry var opensAsPage = false
}

private struct PageOrSheet<Page: View>: ViewModifier {
    @Binding var isPresented: Bool
    let onClose: () -> Void
    @ViewBuilder let page: () -> Page
    @Environment(\.opensAsPage) private var asPage
    @Environment(\.openPlanTab) private var openPlanTab

    func body(content: Content) -> some View {
        if asPage {
            content.navigationDestination(isPresented: $isPresented) {
                // Une page ouverte ne reçoit pas l'environnement de celle d'avant.
                page().settingsPage(openPlanTab: openPlanTab).onDisappear(perform: onClose)
            }
        } else {
            content.sheet(isPresented: $isPresented, onDismiss: onClose, content: page)
        }
    }
}

/// La même chose pour un choix : la page garde son contenu pendant qu'elle se ferme.
private struct ItemPageOrSheet<Item: Identifiable & Hashable, Page: View>: ViewModifier {
    @Binding var item: Item?
    let onClose: () -> Void
    @ViewBuilder let page: (Item) -> Page
    @Environment(\.opensAsPage) private var asPage
    @Environment(\.openPlanTab) private var openPlanTab

    func body(content: Content) -> some View {
        if asPage {
            content.navigationDestination(item: $item) { page($0).settingsPage(openPlanTab: openPlanTab).onDisappear(perform: onClose) }
        } else {
            content.sheet(item: $item, onDismiss: onClose, content: page)
        }
    }
}

extension View {
    func pageOrSheet<Page: View>(isPresented: Binding<Bool>, onClose: @escaping () -> Void = {},
                                 @ViewBuilder page: @escaping () -> Page) -> some View {
        modifier(PageOrSheet(isPresented: isPresented, onClose: onClose, page: page))
    }

    func pageOrSheet<Item: Identifiable & Hashable, Page: View>(item: Binding<Item?>, onClose: @escaping () -> Void = {},
                                                                @ViewBuilder page: @escaping (Item) -> Page) -> some View {
        modifier(ItemPageOrSheet(item: item, onClose: onClose, page: page))
    }

    /// Une page des Réglages : barre du haut avec son retour, sans les onglets ni la bulle.
    func settingsPage(openPlanTab: (@MainActor () -> Void)?) -> some View {
        environment(\.opensAsPage, true)
            .environment(\.openPlanTab, openPlanTab)
            .toolbar(.visible, for: .navigationBar)
            .fullPage()
    }
}
