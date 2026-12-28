// DoneItemView.swift — une séance passée, en grand sur la mangue (#285) : son chiffre, le cœur pendant
// la séance, la durée, le ressenti et le mot du coach.

import SwiftUI

struct DoneItemView: View {
    let item: DoneItem
    /// Ouvre l'écran complet (corriger, noter le ressenti, retirer).
    let openDetail: () -> Void

    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var heart: [Double] = []

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    header
                    if let figure = item.figure {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(figure).font(.hero).lineLimit(1).minimumScaleFactor(0.6)
                            if let label = item.figureLabel { Text(label).font(.strong) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Spacer(minLength: 0)
                    if !heart.isEmpty {
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text("Ton cœur pendant la séance").font(.detailStrong)
                            TrendLine(heights: heart).accessibilityHidden(true)
                        }
                        .transition(.opacity)
                        Spacer(minLength: 0)
                    }
                    if !item.facts.isEmpty { facts }
                    if let word = item.word { coach(word) }
                    Button("Voir le détail", action: openDetail).buttonStyle(.coachPrimary())
                }
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, Theme.screenMargin)
                .padding(.vertical, Space.l)
                .frame(minHeight: geometry.size.height, alignment: .top)
            }
        }
        .background(Theme.accent.ignoresSafeArea())
        .environment(\.onEffort, true)
        .statusBarHidden()
        .accessibilityAction(.escape) { dismiss() }
        .task {
            guard let recorded = item.recorded else { return }
            let curve = await store.heartCurve(recorded)
            withAnimation { heart = curve }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(item.title).font(.screenTitle).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(DoneItemCard.day(item.date)).font(.strong)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(Theme.iconFont)
                    .foregroundStyle(Theme.text)
                    .frame(width: Theme.quietButtonHeight, height: Theme.quietButtonHeight)
                    .background(Theme.onAccent, in: Circle())
            }
            .buttonStyle(.coachPressable)
            .accessibilityLabel("Fermer")
        }
    }

    private var facts: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.s))
        // Quatre chiffres : deux par ligne, sinon les mots se coupent.
        let half = item.facts.count > 3 && !typeSize.isAccessibilitySize ? 2 : item.facts.count
        return VStack(spacing: Space.s) {
            layout { tiles(item.facts.prefix(half)) }
            if half < item.facts.count { layout { tiles(item.facts.dropFirst(half)) } }
        }
    }

    private func tiles(_ facts: ArraySlice<DoneItem.Fact>) -> some View {
        ForEach(facts, id: \.self) { fact in
            VStack(spacing: Space.hairline) {
                Text(fact.value).font(.number).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
                Text(fact.label).font(.small).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.m)
            .background(Theme.onAccent, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(fact.spoken)
        }
    }

    private func coach(_ word: String) -> some View {
        HStack(alignment: .bottom, spacing: Space.s) {
            Text(word).font(.text).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.l).padding(.vertical, Space.m)
                .background(Theme.onAccent, in: BubbleShape())
            CoachMark(onAccent: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Coach. \(word)")
    }
}
