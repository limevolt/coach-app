// RunTestViews.swift — séance test de course (#168, lot 3, maquette « Coach — séances test (#168) », validée le
// 13/12/2026) : record à battre sur la carte du jour, écran du résultat, saisie du temps à la main.

import SwiftUI

extension RunTestResult: Identifiable {
    var id: String { sessionId }
}

extension RunTest {
    /// « 15′ + 3 km à fond + 10′ » : le déroulé de la séance sur une ligne (carte du jour).
    static func summary(_ s: PlannedSession) -> String {
        let warm = (s.run?.warmup?.goal.seconds ?? warmupMinutes * 60) / 60
        let cool = (s.run?.cooldown?.goal.seconds ?? cooldownMinutes * 60) / 60
        return "\(Int(warm.rounded()))′ + 3 km à fond + \(Int(cool.rounded()))′"
    }
}

// MARK: - Carte du jour : record à battre

struct RunTestRecordTile: View {
    let record: RunTestResult

    var body: some View {
        let pace = RunTest.paces(seconds: record.seconds).testPace
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: "trophy").foregroundStyle(Theme.text).accessibilityHidden(true)
            Text(RunTest.timeLabel(record.seconds)).font(.number).foregroundStyle(Theme.text).monospacedDigit()
            Text("· \(RunTest.label(pace)) /km").font(.detail).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.tilePadding, radius: Radius.s, fill: Theme.card2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Record à battre : \(RunTest.timeLabel(record.seconds)), \(RunTest.label(pace)) par kilomètre")
    }
}

// MARK: - Résultat

/// Écran du résultat : s'ouvre seul quand le temps est lu (bouton « Terminer »). « Corriger » : le temps se
/// retape (GPS, autre montre). Temps nettement plus rapide que d'habitude : à confirmer avant de compter.
struct RunTestResultSheet: View {
    @State var result: RunTestResult
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var minutes = 14
    @State private var seconds = 0
    @State private var working = false
    @State private var forecast: RaceForecast?

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if editing {
                        RunTestTimeForm(minutes: $minutes, seconds: $seconds)
                    } else {
                        RunTestResultContent(result: result, results: store.runTests(), forecast: forecast)
                    }
                }
                .padding(.horizontal, Theme.screenMargin)
                .padding(.top, Space.l)
                .padding(.bottom, Theme.blockSpacing)
            }
            .background(Theme.card.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                BottomBar(fill: Theme.card) { actions }
            }
            .navigationTitle(editing ? "Corriger ton temps" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if editing {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Annuler") { editing = false }.tint(Theme.text)
                    }
                } else if result.confirmed != false {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Corriger") { startEditing() }.tint(Theme.text)
                    }
                }
            }
            .interactiveDismissDisabled(editing || working)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.card)
        // Relu après une correction du temps.
        .task(id: result) { forecast = store.raceForecast() }
    }

    @ViewBuilder private var actions: some View {
        if editing {
            Button {
                working = true
                Task {
                    if let saved = await store.saveRunTest(seconds: Double(minutes * 60 + seconds), sessionId: result.sessionId) {
                        result = saved
                    }
                    editing = false
                    working = false
                }
            } label: { Text("Enregistrer") }
                .buttonStyle(.coachPrimary(enabled: !working))
                .disabled(working)
        } else if result.confirmed == false {
            Text("Bien plus rapide que d'habitude : c'est le bon temps ?")
                .font(.detail).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            Button {
                working = true
                Task {
                    if let kept = await store.confirmRunTest(result.sessionId) { result = kept }
                    working = false
                }
            } label: { Text("Garder ce temps") }
                .buttonStyle(.coachPrimary(enabled: !working))
                .disabled(working)
            Button { startEditing() } label: { Text("Corriger") }
                .buttonStyle(.coachQuiet())
        } else {
            Button { dismiss() } label: { Text("Terminer") }
                .buttonStyle(.coachPrimary())
        }
    }

    private func startEditing() {
        let total = Int(result.seconds.rounded())
        minutes = min(max(total / 60, RunTestTimeForm.minutesRange.lowerBound), RunTestTimeForm.minutesRange.upperBound)
        seconds = total % 60
        editing = true
    }
}

/// Minutes et secondes du 3 km (saisie ou correction).
struct RunTestTimeForm: View {
    /// Dans `RunTest.plausibleSeconds` (8:00 à 40:00), secondes comprises.
    static let minutesRange = Int(RunTest.plausibleSeconds.lowerBound / 60)...(Int(RunTest.plausibleSeconds.upperBound / 60) - 1)
    @Binding var minutes: Int
    @Binding var seconds: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Ton temps sur les 3 km").font(.text).foregroundStyle(Theme.text)
            HStack(spacing: Space.s) {
                Picker("Minutes", selection: $minutes) {
                    ForEach(Self.minutesRange, id: \.self) { Text("\($0) min").tag($0) }
                }
                Picker("Secondes", selection: $seconds) {
                    ForEach(0..<60, id: \.self) { Text(String(format: "%02d s", $0)).tag($0) }
                }
            }
            .pickerStyle(.wheel)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RunTestResultContent: View {
    let result: RunTestResult
    let results: [RunTestResult]
    var forecast: RaceForecast? = nil

    private var outcome: RunTest.Outcome { RunTest.outcome(of: result, in: results) }
    /// Tests jusqu'à celui-ci (un ancien résultat se relit tel qu'il était ce jour-là).
    private var upToThis: [RunTestResult] { results.filter { $0.date <= result.date } }
    private var before: [RunTestResult] { upToThis.filter { $0.sessionId != result.sessionId } }
    private var newPaces: RunPaces? { RunTest.reference(upToThis).map { RunTest.paces(seconds: $0.seconds) } }
    private var oldPaces: RunPaces? { RunTest.reference(before).map { RunTest.paces(seconds: $0.seconds) } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.blockSpacing) {
            VStack(alignment: .leading, spacing: Space.s) {
                SportEyebrow(text: "Test · 3 km", sport: .run)
                Text(RunTest.timeLabel(result.seconds))
                    .font(.hero).foregroundStyle(Theme.text).monospacedDigit()
                    .accessibilityLabel("Temps : \(RunTest.timeLabel(result.seconds))")
                Text("\(RunTest.label(RunTest.paces(seconds: result.seconds).testPace)) /km")
                    .font(.detail).foregroundStyle(Theme.muted)
                outcomeLine
            }
            if upToThis.count > 1 {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Eyebrow(text: "Tes tests")
                    Text(upToThis.map { RunTest.timeLabel($0.seconds) }.joined(separator: " → "))
                        .font(.text).foregroundStyle(Theme.text).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(upToThis.map { RunTest.timeLabel($0.seconds) }.joined(separator: ", puis "))
                }
            }
            // Le dernier test seulement : un ancien résultat relu ne dit rien de l'épreuve à venir.
            if let forecast, results.last?.sessionId == result.sessionId { race(forecast) }
            adjustments
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var outcomeLine: some View {
        switch outcome {
        case .first:
            Text("Premier repère : le coach part de ce temps.")
                .font(.detail).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        case .record(let gain):
            OutlineTag(text: "−\(Int(gain.rounded())) s", symbol: "trophy")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Nouveau record, \(Int(gain.rounded())) secondes de mieux")
        case .slower(let loss):
            VStack(alignment: .leading, spacing: Space.s) {
                OutlineTag(text: "+\(Int(loss.rounded())) s")
                    .accessibilityLabel("\(Int(loss.rounded())) secondes de plus que ton record")
                Text(newPaces == oldPaces ? "Écart normal d'un jour à l'autre. Tes allures ne changent pas."
                                          : "Deuxième test sous ton record : tes allures s'ajustent un peu.")
                    .font(.detail).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func race(_ f: RaceForecast) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow(text: "Ton épreuve").padding(.bottom, Space.xs)
            row(f.isFlatEquivalent ? "Temps estimé, sur le plat" : "Temps estimé le jour J", value: f.timeLabel, accessibility: nil)
            if let endurance = f.enduranceLabel { row("Plus longue sortie", value: endurance, accessibility: nil) }
            VStack(alignment: .leading, spacing: Space.xs) {
                if let status = f.statusLabel { Text(status).font(.strong).foregroundStyle(Theme.text) }
                if let advice = f.advice {
                    Text(advice).font(.detail).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, f.statusLabel == nil && f.advice == nil ? 0 : Space.m)
        }
    }

    @ViewBuilder private var adjustments: some View {
        if let new = newPaces {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow(text: "Ce que le coach ajuste").padding(.bottom, Space.xs)
                paceRow("Intervalles longs", old: oldPaces.map { $0.testPace * RunTest.longRepRatio },
                        new: new.testPace * RunTest.longRepRatio)
                paceRow("Intervalles au seuil", old: oldPaces?.threshold, new: new.threshold)
                // Le dernier test seulement (un ancien résultat relu ne dit rien du prochain).
                if results.last?.sessionId == result.sessionId {
                    row("Prochain test", value: "dans 4 semaines", accessibility: nil)
                }
            }
        }
    }

    private func paceRow(_ title: String, old: Double?, new: Double) -> some View {
        let newLabel = RunTest.label(new) + " /km"
        let changed = old.map { RunTest.label($0) != RunTest.label(new) } ?? false
        let value = changed ? "\(RunTest.label(old ?? new)) → \(newLabel)" : newLabel
        let spoken = changed ? "de \(RunTest.label(old ?? new)) à \(RunTest.label(new)) par kilomètre"
                             : "\(RunTest.label(new)) par kilomètre"
        return row(title, value: value, accessibility: spoken)
    }

    private func row(_ title: String, value: String, accessibility: String?) -> some View {
        // Très grand texte : la valeur passe sous le libellé.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.m) {
                Text(title).font(.text).foregroundStyle(Theme.text)
                Spacer(minLength: Space.s)
                Text(value).font(.detail).foregroundStyle(Theme.text).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(title).font(.text).foregroundStyle(Theme.text)
                Text(value).font(.detail).foregroundStyle(Theme.text).monospacedDigit()
            }
        }
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity, minHeight: Theme.rowHeight, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) : \(accessibility ?? value)")
    }
}

// MARK: - Saisie du temps à la main

/// Temps du 3 km quand Santé ne le donne pas (autre montre, course sans distance).
struct RunTestEntrySheet: View {
    let session: PlannedSession
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 14
    @State private var seconds = 0
    @State private var saving = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Theme.blockSpacing) {
                RunTestTimeForm(minutes: $minutes, seconds: $seconds)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.screenMargin)
            .padding(.top, Space.l)
            .background(Theme.card.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                BottomBar(fill: Theme.card) {
                    Button {
                        saving = true
                        Task {
                            await store.saveRunTest(seconds: Double(minutes * 60 + seconds), sessionId: session.id)
                            dismiss()
                        }
                    } label: { Text("Enregistrer") }
                        .buttonStyle(.coachPrimary(enabled: !saving))
                        .disabled(saving)
                }
            }
            .navigationTitle("Test 3 km")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }.tint(Theme.text)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.card)
    }
}
