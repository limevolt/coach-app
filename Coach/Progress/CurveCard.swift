// CurveCard.swift — la courbe d'un sport et ce qu'elle raconte (#285) : la phrase d'abord, la courbe ensuite.
// Toucher ou glisser sur la courbe montre une séance ; toucher ailleurs revient à la comparaison.

import SwiftUI

struct CurveCard: View {
    let curve: SportCurve
    let story: CurveStory
    /// Point touché ; nil : la comparaison.
    @State private var selected: Int?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(story.title).font(.screenTitle).accessibilityAddTraits(.isHeader)
                Text(story.detail).font(.strong)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            if let count = story.count {
                CountBar(count: count, total: CurveStory.minimum)
            } else if story.before != nil {
                TrendLine(heights: curve.heights, showsPoints: true, selected: selected, onSelect: { selected = $0 })
                    .id(curve.sport)
                    .accessibilityElement()
                    .accessibilityLabel(curve.spoken(selected))
                    .accessibilityAdjustableAction(step)
                    .accessibilityIdentifier("courbe")
                // Les deux tiennent la même place : la carte ne bouge pas quand on touche un point.
                ZStack(alignment: .leading) {
                    ends.opacity(point == nil ? 1 : 0).accessibilityHidden(point != nil)
                    if let point { chosen(point) }
                }
            }
        }
        .foregroundStyle(Theme.onAccent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: Theme.accent)
        .contentShape(Rectangle())
        .onTapGesture { selected = nil }
        .sensoryFeedback(.selection, trigger: selected)
        .onChange(of: curve) { selected = nil }
    }

    private var point: SportCurve.Point? {
        selected.flatMap { curve.points.indices.contains($0) ? curve.points[$0] : nil }
    }

    private func step(_ direction: AccessibilityAdjustmentDirection) {
        let last = curve.points.count - 1
        switch direction {
        case .increment: selected = min(last, (selected ?? -1) + 1)
        case .decrement: selected = max(0, (selected ?? last + 1) - 1)
        @unknown default: break
        }
    }

    // MARK: Sous la courbe

    private var ends: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s)) : AnyLayout(HStackLayout(alignment: .top))
        return layout {
            if let before = story.before { side(before, .leading) }
            if !typeSize.isAccessibilitySize { Spacer(minLength: Space.s) }
            if let after = story.after { side(after, typeSize.isAccessibilitySize ? .leading : .trailing) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func side(_ side: CurveStory.Side, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(side.value).font(.number)
            Text(side.label).font(.detailStrong)
        }
        .accessibilityElement(children: .combine)
    }

    /// La séance touchée ; un second toucher l'ouvre.
    @ViewBuilder private func chosen(_ point: SportCurve.Point) -> some View {
        switch point.opens {
        case .session(let session)?: NavigationLink(value: session) { chosenLabel(point, opens: true) }.buttonStyle(.coachPressable)
        case .activity(let activity)?: NavigationLink(value: activity) { chosenLabel(point, opens: true) }.buttonStyle(.coachPressable)
        case nil: chosenLabel(point, opens: false)
        }
    }

    private func chosenLabel(_ point: SportCurve.Point, opens: Bool) -> some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text(curve.label(point.value)).font(.number)
                Text(curve.caption(point)).font(.detailStrong)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if opens { Image(systemName: "chevron.right").font(Theme.iconFont).accessibilityHidden(true) }
        }
        .frame(minHeight: Theme.minTap)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(opens ? "Ouvre la séance" : "")
        .accessibilityIdentifier("seance-courbe")
    }
}

/// Séances faites sur celles qu'il faut : un trait plein par séance.
private struct CountBar: View {
    let count: Int
    let total: Int

    var body: some View {
        HStack(spacing: Space.s) {
            ForEach(0..<total, id: \.self) { i in
                Capsule().fill(i < count ? Theme.onAccent : Color.clear)
                    .overlay(Capsule().strokeBorder(Theme.onAccent, lineWidth: Theme.selectionStroke))
                    .frame(height: Theme.countBar)
            }
        }
        .padding(.top, Space.xs)
        .accessibilityHidden(true)
    }
}

/// « Cœur en footing  142 → 139 bpm »
struct CompareRow: View {
    let row: CurveStory.Row
    var showsLine = true
    /// VoiceOver : « maintenant » pour un progrès, « puis » pour une proposition.
    var spokenArrow = "maintenant"
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs)) : AnyLayout(HStackLayout(spacing: Space.m))
        layout {
            Text(row.title).font(.strong).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            (Text(row.before + " → ").foregroundStyle(Theme.muted) + Text(row.after).foregroundStyle(Theme.text))
                .font(.number)
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: showsLine ? Theme.rowHeight : nil)
        .overlay(alignment: .bottom) { if showsLine { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) } }
        .accessibilityElement()
        .accessibilityLabel("\(row.title) : \(row.before), \(spokenArrow) \(row.after)")
    }
}
