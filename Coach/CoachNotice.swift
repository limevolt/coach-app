// CoachNotice.swift — la fenêtre de Coach, à la place de l'alerte d'iOS (choix du propriétaire, 28/12/2026).
// Une carte mangue au milieu de l'écran, l'app assombrie derrière. Sert au plan refait tout seul et aux messages de l'app.

import SwiftUI

/// Ce que dit la fenêtre : un titre, un grand chiffre et son unité s'il y en a un, une phrase.
struct CoachNotice: Equatable {
    var title: String
    var number: Int? = nil
    var unit = ""
    var text: String
    /// « Voir mon plan » en plus de la fermeture.
    var opensPlan = false
    var isError = false

    /// Plan refait tout seul par une nouvelle version du coach.
    static func planUpdated(changes: Int, from day: String) -> CoachNotice {
        CoachNotice(title: "Ton plan est à jour.", number: changes,
                    unit: (changes > 1 ? "séances changent" : "séance change") + "\nà partir du \(day)",
                    text: "Tes séances faites ou modifiées ne bougent pas.",
                    opensPlan: true)
    }
}

/// Une feuille ou une page plein écran cache-t-elle l'app ? Ce qui se pose par-dessus les onglets attend alors.
@MainActor
enum AppCover {
    static var isCovered: Bool {
        UIApplication.shared.connectedScenes
            .contains { ($0 as? UIWindowScene)?.keyWindow?.rootViewController?.presentedViewController != nil }
    }
}

/// Posée une fois sur l'app : montre `PlanStore.notice` par-dessus les onglets.
struct CoachNoticeHost: ViewModifier {
    let openPlan: () -> Void
    @Environment(PlanStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Ce qui est à l'écran : attend qu'aucune feuille ne cache l'app.
    @State private var shown: CoachNotice?

    func body(content: Content) -> some View {
        content
            .overlay {
                if let notice = shown {
                    ZStack {
                        Theme.bg.opacity(Theme.dimOpacity).ignoresSafeArea()
                            .onTapGesture { store.notice = nil }
                            .accessibilityHidden(true)
                        CoachNoticeCard(notice: notice, openPlan: openPlan) { store.notice = nil }
                            .transition(reduceMotion ? .opacity : .pop(.center))
                    }
                    .transition(.opacity)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityAction(.escape) { store.notice = nil }
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.2) : Motion.bounce, value: shown)
            .sensoryFeedback(trigger: shown) { _, new in new.map { $0.isError ? .error : .success } }
            .task(id: store.notice) {
                while store.notice != nil, AppCover.isCovered, !Task.isCancelled { try? await Task.sleep(for: .seconds(0.5)) }
                if !Task.isCancelled { shown = store.notice }
            }
            .task {
                if DemoMode.isOn, DemoMode.planNews { store.notice = .planUpdated(changes: 24, from: "lundi 4 janvier") }
            }
    }
}

private struct CoachNoticeCard: View {
    let notice: CoachNotice
    let openPlan: () -> Void
    let close: () -> Void

    var body: some View {
        // Très grand texte ou petit écran : le message défile, les boutons restent visibles.
        VStack(alignment: .leading, spacing: Space.l) {
            ViewThatFits(in: .vertical) {
                message
                ScrollView { message }
            }
            VStack(spacing: Space.xs) {
                if notice.opensPlan {
                    Button("Voir mon plan") { close(); openPlan() }
                        .buttonStyle(.coachPrimary())
                    Button("OK", action: close)
                        .font(.strong).foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: Theme.minTap)
                        .contentShape(Rectangle())
                        .buttonStyle(.coachPressable)
                } else {
                    Button("OK", action: close).buttonStyle(.coachPrimary())
                }
            }
            .environment(\.onEffort, true)
        }
        .foregroundStyle(Theme.onAccent)
        .padding(Space.xl)
        .background { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Theme.accent) }
        .padding(.horizontal, Theme.screenMargin)
        .padding(.vertical, Space.xl)
        .accessibilityIdentifier("fenetre-coach")
    }

    private var message: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            CoachMark(onAccent: true)
            if !notice.title.isEmpty {
                Text(notice.title).font(.screenTitle).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            if let number = notice.number {
                HStack(alignment: .center, spacing: Space.m) {
                    Text("\(number)").font(.hero)
                    Text(notice.unit).font(.strong).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            Text(notice.text).font(.text).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
