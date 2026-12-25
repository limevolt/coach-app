// ProgressPage.swift — « Mes progrès » (#220) : semaines tenues, jalons, records.
// Pas de message culpabilisant : on montre ce qui est fait et le prochain jalon, jamais ce qui a été raté.

import SwiftUI

/// Destination de la ligne « Mes progrès » de l'accueil.
struct ProgressRoute: Hashable {}

enum ProgressText {
    static func weeks(_ n: Int) -> String { "\(n) semaine\(n > 1 ? "s" : "")" }
    static func km(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR"))) + " km"
    }
    static func longest(_ km: Double) -> String { "\(Self.km(km)), ta plus longue course dans Coach" }
    /// Lu par VoiceOver à la suite du mot du coach.
    static func spoken(_ news: PlanStore.ProgressNews) -> String {
        [news.longestRun.map { longest($0.km) }, news.milestone.map { "Jalon atteint : \($0.title)" }]
            .compactMap { $0 }.joined(separator: ". ")
    }
    static func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated).year()) }
}

/// Ligne de l'accueil, comme une séance : « Mes progrès   3 semaines › ».
struct ProgressLine: View {
    @Environment(PlanStore.self) private var store

    var body: some View {
        let weeks = store.progress().streak.current
        NavigationLink(value: ProgressRoute()) {
            PlanLine(title: "Mes progrès", trailing: weeks > 0 ? ProgressText.weeks(weeks) : "", showsSeparator: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(weeks > 0 ? "Mes progrès, \(ProgressText.weeks(weeks)) tenue\(weeks > 1 ? "s" : "")" : "Mes progrès")
        .accessibilityHint("Semaines tenues, jalons et records")
    }
}

struct ProgressPage: View {
    @Environment(PlanStore.self) private var store

    var body: some View {
        let summary = store.progress()
        let next = Achievements.next(summary.milestones)
        let reached = Array(summary.milestones.filter(\.reached).reversed())
        let test = store.runTests().filter { $0.confirmed != false }.min { $0.seconds < $1.seconds }
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                hero(summary.streak)
                if summary.longestRun != nil || test != nil {
                    section("Records") {
                        if let run = summary.longestRun {
                            ProgressRow(symbol: "trophy.fill", title: "Plus longue course",
                                        detail: ProgressText.day(run.date), value: ProgressText.km(run.km),
                                        showsSeparator: test != nil)
                        }
                        if let test {
                            ProgressRow(symbol: "trophy.fill", title: "3 km",
                                        detail: PlanDate.date(test.date).map(ProgressText.day),
                                        value: RunTest.timeLabel(test.seconds), showsSeparator: false)
                        }
                    }
                }
                if !next.isEmpty {
                    section("Prochains jalons") {
                        ForEach(Array(next.enumerated()), id: \.element.id) { i, m in
                            ProgressRow(symbol: m.symbol, title: m.title, value: "\(m.value) / \(m.target)",
                                        spokenValue: "\(m.value) sur \(m.target)", tint: Theme.muted,
                                        showsSeparator: i < next.count - 1)
                        }
                    }
                }
                if !reached.isEmpty {
                    section("Atteints") {
                        ForEach(Array(reached.enumerated()), id: \.element.id) { i, m in
                            ProgressRow(symbol: m.symbol, title: m.title, showsSeparator: i < reached.count - 1)
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.screenMargin)
            .padding(.vertical, Theme.blockSpacing)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("Mes progrès")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Série en cours ; sans série, une invitation, jamais un zéro géant.
    @ViewBuilder private func hero(_ streak: Achievements.Streak) -> some View {
        VStack(spacing: Space.xs) {
            if streak.current > 0 {
                Text("\(streak.current)")
                    .font(.hero).tracking(-2).monospacedDigit()
                    .foregroundStyle(Theme.heroGradient)
                Eyebrow(text: streak.current > 1 ? "Semaines tenues" : "Semaine tenue")
            } else {
                Text("Ta série commence ici").font(.number).foregroundStyle(Theme.text)
                Text("Fais les séances prévues d'une semaine.")
                    .font(.detail).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
            }
            if streak.best > streak.current {
                Label("Record : \(ProgressText.weeks(streak.best))", systemImage: "trophy.fill")
                    .font(.detail).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow(text: title)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, Space.xs)
            content()
        }
    }
}

/// Ligne sans action : icône, titre, valeur. En très grand texte, la valeur passe sous le titre.
struct ProgressRow: View {
    let symbol: String
    let title: String
    var detail: String?
    var value: String?
    var spokenValue: String?
    var tint: Color = Theme.accent
    var showsSeparator = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol)
                .font(Theme.smallIconFont)
                .foregroundStyle(tint)
                .frame(width: Space.xl)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(title).font(.text).foregroundStyle(Theme.text)
                if let detail { Text(detail).font(.detail).foregroundStyle(Theme.muted) }
                if typeSize.isAccessibilitySize { valueText }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize { valueText }
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: Theme.rowHeight)
        .overlay(alignment: .bottom) {
            if showsSeparator { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var valueText: some View {
        if let value {
            Text(value).font(.text).monospacedDigit().foregroundStyle(Theme.text)
                .accessibilityLabel(spokenValue ?? value)
        }
    }
}

/// Jalon ou record du jour, sur la carte de la séance faite.
struct ProgressNewsTile: View {
    let news: PlanStore.ProgressNews
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let run = news.longestRun, let gain = run.gainKm {
                line(symbol: "trophy.fill", title: ProgressText.longest(run.km),
                     detail: "+\(ProgressText.km(gain))")
            }
            if let milestone = news.milestone {
                line(symbol: milestone.symbol, title: milestone.title, detail: "Jalon atteint")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.tilePadding, radius: Radius.s, fill: Theme.card2)
        .onAppear { if !reduceMotion { shown = true } }
    }

    private func line(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol)
                .font(Theme.smallIconFont)
                .foregroundStyle(Theme.accent)
                .symbolEffect(.bounce, value: shown)
                .frame(width: Space.xl)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(title).font(.text).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.detail).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
