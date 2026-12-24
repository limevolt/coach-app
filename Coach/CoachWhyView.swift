// CoachWhyView.swift — « Pourquoi ? » (#170) : la raison d'un changement du coach, avec les chiffres de l'utilisateur,
// et la page « Comment le coach décide » (réglages). Textes et chiffres viennent de `CoachWhy` : rien d'inventé ici.

import SwiftUI

struct CoachWhySheet: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let sessionId: String
    /// Calculée une fois à l'ouverture (historique relu).
    @State private var explanation: (why: CoachWhy, change: String?)?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let (why, change) = explanation {
                    VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text(why.reason).font(.number).foregroundStyle(Theme.text)
                                .accessibilityAddTraits(.isHeader)
                            if let change { Text(change).font(.text).foregroundStyle(Theme.muted) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        if !why.facts.isEmpty { facts(why.facts) }
                        VStack(alignment: .leading, spacing: Space.s) {
                            Eyebrow(text: "La règle").accessibilityAddTraits(.isHeader)
                            Text(why.rule).font(.text).foregroundStyle(Theme.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        NavigationLink { CoachRulesView(background: Theme.card) } label: {
                            HStack {
                                Text("Comment le coach décide").font(.text).foregroundStyle(Theme.text)
                                Spacer(minLength: Space.s)
                                RowChevron()
                            }
                            .frame(minHeight: Theme.minTap)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.screenMargin)
                    .padding(.vertical, Theme.blockSpacing)
                }
            }
            .background(Theme.card.ignoresSafeArea())
            .navigationTitle("Pourquoi ?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text("Fermer").font(.text).foregroundStyle(Theme.text) }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { if explanation == nil { explanation = store.why(for: sessionId) } }
    }

    private func facts(_ facts: [CoachWhy.Fact]) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Eyebrow(text: "Tes chiffres").accessibilityAddTraits(.isHeader)
            ForEach(facts, id: \.self) { fact in
                // Libellé à gauche, chiffre à droite ; l'un sous l'autre en très grand texte.
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.hairline))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.m))
                layout {
                    Text(fact.label).font(.detail).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(fact.value).font(.text).foregroundStyle(Theme.text).monospacedDigit()
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(fact.label) : \(fact.value)")
            }
        }
    }
}

/// Les règles du coach en quelques phrases (version courte de `docs/COMMENT_LE_COACH_REFLECHIT.md`).
struct CoachRulesView: View {
    /// Fond de la fiche « Pourquoi ? » quand la page s'ouvre depuis elle ; celui des écrans depuis Réglages.
    var background: Color = Theme.bg
    /// Icônes de largeur égale : les titres démarrent au même endroit.
    @ScaledMetric(relativeTo: .body) private var iconWidth = Space.xl

    struct Rule: Identifiable {
        let symbol: String
        let title: String
        let text: String
        var id: String { title }
    }

    static let rules = [
        Rule(symbol: "shield", title: "Ta santé d'abord",
             text: "Une douleur ou une grosse fatigue notée, ou une semaine trop chargée, passent avant la progression."),
        Rule(symbol: "checkmark.circle", title: "Après chaque séance",
             text: "Intervalles réussis : un peu plus la fois suivante, en général. Raccourcis ou avec une douleur : un peu moins."),
        Rule(symbol: "calendar", title: "Chaque lundi",
             text: "Le coach compare ta semaine à ton habitude, puis allonge, garde ou allège les séances à venir."),
        Rule(symbol: "moon", title: "Chaque matin",
             text: "Tes dernières nuits peuvent alléger ou durcir un peu la séance dure du jour."),
        Rule(symbol: "stopwatch", title: "Toutes les 4 semaines environ",
             text: "Un test de 3 km mesure tes progrès et règle tes allures."),
        Rule(symbol: "chart.line.uptrend.xyaxis", title: "Forme et fatigue",
             text: "Chaque séance fait monter les deux. La fatigue retombe plus vite : c'est après le repos qu'on progresse."),
        Rule(symbol: "questionmark.circle", title: "Quand il n'est pas sûr",
             text: "Il apprend avec tes footings et ta fréquence cardiaque. En attendant, il suit le plan et reste prudent."),
        Rule(symbol: "cross.case", title: "Risque de blessure",
             text: "Tes 3 dernières semaines, évaluées avec un modèle appris sur d'autres coureurs : un indice, pas un diagnostic."),
        Rule(symbol: "lock", title: "Sur ton iPhone",
             text: "Tout est calculé sur ton iPhone. Rien n'est envoyé."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                ForEach(Self.rules) { rule in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Label { Text(rule.title) } icon: { Image(systemName: rule.symbol).foregroundStyle(Theme.muted).frame(width: iconWidth) }
                            .font(.text)
                            .foregroundStyle(Theme.text)
                            .accessibilityAddTraits(.isHeader)
                        Text(rule.text).font(.detail).foregroundStyle(Theme.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.screenMargin)
            .padding(.vertical, Theme.blockSpacing)
        }
        .background(background.ignoresSafeArea())
        .navigationTitle("Comment le coach décide")
        .navigationBarTitleDisplayMode(.inline)
    }
}
