// BadgeParty.swift — un nouveau badge arrive (#220) : gris, puis la mangue monte, les œillets se posent un par un,
// il se balance et son nom apparaît. Une seule fête, pour le plus rare ; les autres du jour sont en petit dessous.
// Jamais un jour de douleur, de fatigue ou de repos conseillé (`badgeParty`), ni par-dessus une autre page.

import SwiftUI

struct BadgeParty: View {
    let badges: [Badge]
    let close: () -> Void

    @Environment(PlanStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var shown = false
    /// Hauteur de mangue, de 0 à 1.
    @State private var level = 0.0
    @State private var pins = 0
    @State private var named = false
    @State private var angle = 0.0
    @State private var reflection = -1.0
    @State private var landed = 0

    private static let rest = -4.0
    private static let bleed: CGFloat = 16

    var body: some View {
        let board = store.badges()
        let first = badges[0], others = Array(badges.dropFirst().prefix(3))
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: Space.xl) {
                    Spacer(minLength: 0)
                    Text(badges.count > 1 ? "Nouveaux badges" : "Nouveau badge").font(.detailStrong).foregroundStyle(Theme.muted)
                        .accessibilityHidden(true)
                    ZStack {
                        BadgeView(badge: first, width: Theme.badgeBig)
                        BadgeView(badge: first, width: Theme.badgeBig, earned: true, stub: BadgeText.stub(first, board), showsUnit: true,
                                  pins: pins, reflection: reflection)
                            .mask(alignment: .bottom) {
                                Rectangle()
                                    .frame(height: (Theme.badgeBig * BadgeView.ratio + 2 * Self.bleed) * level)
                                    .padding(-Self.bleed)
                            }
                    }
                    .rotationEffect(.degrees(angle))
                    .opacity(shown ? 1 : 0)
                    VStack(spacing: Space.m) {
                        Text(first.name).font(.screenTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                        Text(first.phrase).font(.text).foregroundStyle(Theme.text)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(named ? 1 : 0)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Nouveau badge. \(BadgeText.spoken(first, board)). \(first.phrase)")
                    if !others.isEmpty {
                        let layout = typeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(spacing: Space.l)) : AnyLayout(HStackLayout(alignment: .top, spacing: Space.s))
                        layout {
                            ForEach(others) { badge in
                                VStack(spacing: Space.s) {
                                    BoardBadge(badge: badge, board: board, width: Theme.badgeRow, showsUnit: true)
                                    Text(badge.name).font(.label).foregroundStyle(Theme.text).multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : Theme.badgeTop)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(BadgeText.spoken(badge, board))
                            }
                        }
                        .opacity(named ? 1 : 0)
                    }
                    Spacer(minLength: 0)
                    Button("Continuer", action: close).buttonStyle(.coachQuiet())
                        .accessibilityIdentifier("badge-continuer")
                }
                .padding(Theme.screenMargin)
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Theme.bg.ignoresSafeArea())
        .sensoryFeedback(.impact(weight: .light), trigger: pins) { _, new in new > 0 && !reduceMotion }
        .sensoryFeedback(.success, trigger: landed)
        .task { await play() }
    }

    private func play() async {
        guard !reduceMotion else {
            (level, pins, angle, reflection) = (1, 4, Self.rest, 0)
            withAnimation(.easeInOut(duration: 0.2)) { shown = true; named = true }
            landed += 1
            return
        }
        withAnimation(.easeOut(duration: 0.2)) { shown = true }
        try? await Task.sleep(for: .seconds(0.2))
        withAnimation(.easeInOut(duration: 0.4)) { level = 1 }
        try? await Task.sleep(for: .seconds(0.4))
        for pin in 1...4 {
            pins = pin
            try? await Task.sleep(for: .seconds(0.08))
        }
        withAnimation(.spring(duration: 0.5, bounce: 0.6)) { angle = Self.rest }
        withAnimation(.easeOut(duration: 0.3)) { named = true }
        withAnimation(.easeInOut(duration: 0.8)) { reflection = 0 }
        landed += 1
    }
}

/// Posée une fois, tout en haut de l'app : compte les nouveaux badges et les fête quand plus rien n'est ouvert.
struct BadgePartyHost: ViewModifier {
    /// Rien d'autre n'est affiché par-dessus l'app (le chat, une séance).
    let isFree: Bool
    @Environment(PlanStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var party: [Badge] = []

    private struct Trigger: Equatable { var stamp: Int; var free: Bool; var active: Bool }

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(!party.isEmpty)
            .overlay {
                if !party.isEmpty {
                    BadgeParty(badges: party) {
                        store.endBadgeParty(party)
                        withAnimation(reduceMotion ? nil : Motion.close) { party = [] }
                    }
                    .accessibilityAddTraits(.isModal)
                    .transition(.opacity)
                }
            }
            .task(id: Trigger(stamp: store.progressStamp, free: isFree, active: scenePhase == .active)) { await look() }
    }

    private func look() async {
        // Plusieurs changements d'affilée (séance, puis Santé) : un seul calcul.
        try? await Task.sleep(for: .seconds(0.6))
        guard !Task.isCancelled else { return }
        await store.prepareBadges()
        guard isFree, scenePhase == .active, party.isEmpty, !store.badgeParty().isEmpty else { return }
        // Une feuille encore ouverte (le ressenti, une fiche) : on attend qu'elle se ferme.
        while Self.isCovered, !Task.isCancelled { try? await Task.sleep(for: .seconds(0.5)) }
        guard !Task.isCancelled else { return }
        let next = store.badgeParty()
        if !next.isEmpty { withAnimation(reduceMotion ? nil : Motion.open) { party = next } }
    }

    private static var isCovered: Bool {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController?.presentedViewController }.isEmpty == false
    }
}
