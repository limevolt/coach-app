// DistancePicker.swift — choisir une distance : le grand chiffre à toucher, la règle à glisser et les distances connues.
// Sur la mangue (premières questions) ou sur le noir (courses officielles, conversation du plan).

import SwiftUI

struct DistancePicker: View {
    @Binding var km: Double
    let onAccent: Bool
    /// Plus petit, au bas d'une conversation.
    var compact = false
    @FocusState private var edits: Bool
    @State private var text = ""

    private var ink: Color { Theme.ink(onAccent) }

    var body: some View {
        VStack(spacing: compact ? Space.m : Space.xl) {
            VStack(spacing: Space.xs) {
                TextField("10", text: $text)
                    .font(compact ? .hero : .guidedCountdown).minimumScaleFactor(0.4).multilineTextAlignment(.center).monospacedDigit()
                    .keyboardType(.decimalPad).focused($edits)
                    .accessibilityLabel("Distance en kilomètres")
                    .onAppear { text = Self.number(km) }
                    .onChange(of: text) { _, text in
                        guard edits else { return }
                        km = FirstTalk.typedKm(text)
                    }
                    .onChange(of: edits) { _, edits in if !edits { text = Self.number(km) } }
                    .onChange(of: km) { _, km in if !edits { text = Self.number(km) } }
                Text("kilomètres").font(.cardTitle).accessibilityHidden(true)
            }
            HStack(spacing: Space.m) {
                step("minus", "Un kilomètre de moins", by: -1)
                KmRuler(km: Binding(get: { km }, set: { set($0) }), ink: ink, needle: onAccent ? Theme.text : Theme.accent)
                step("plus", "Un kilomètre de plus", by: 1)
            }
            ChipFlow {
                ForEach([("5", 5.0), ("10", 10), ("20", 20), ("Semi", 21.1), ("Marathon", 42.2)], id: \.0) { title, value in
                    Button { set(value) } label: {
                        Text(title).font(.strong).foregroundStyle(ChoiceStyle.ink(isOn: km == value, dark: !onAccent))
                            .padding(.horizontal, Space.l).frame(minHeight: Theme.quietButtonHeight)
                            .background(ChoiceStyle.fill(isOn: km == value, dark: !onAccent), in: Capsule())
                    }
                    .buttonStyle(.coachPressable)
                    .accessibilityAddTraits(km == value ? .isSelected : [])
                }
            }
        }
        .foregroundStyle(ink)
        .onDisappear { edits = false }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { edits = false }
            }
        }
    }

    private static func number(_ km: Double) -> String {
        km.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(Locale(identifier: "fr_FR")))
    }

    private func set(_ value: Double) {
        edits = false
        km = min(max((value * 10).rounded() / 10, FirstTalk.kmRange.lowerBound), FirstTalk.kmRange.upperBound)
        text = Self.number(km)
    }

    private func step(_ symbol: String, _ label: String, by delta: Double) -> some View {
        Button { set(km + delta) } label: {
            Image(systemName: symbol).font(Theme.guidedControlIcon)
                .frame(width: Theme.primaryButtonHeight, height: Theme.primaryButtonHeight)
                .overlay(Circle().strokeBorder(ink, lineWidth: Theme.selectionStroke))
                .contentShape(Circle())
        }
        .buttonStyle(.coachPressable)
        .accessibilityLabel(label)
    }
}

/// Règle à glisser : un trait par kilomètre.
private struct KmRuler: View {
    @Binding var km: Double
    let ink: Color
    let needle: Color
    @State private var start: Double?
    private static let gap: CGFloat = Space.l

    var body: some View {
        Canvas { context, size in
            let middle = size.width / 2
            for k in max(0, Int(km) - 20)...(Int(km) + 20) {
                let x = middle + (Double(k) - km) * Self.gap
                let height = size.height * (k % 5 == 0 ? 0.7 : 0.4)
                context.fill(Path(roundedRect: CGRect(x: x - 1.5, y: 0, width: 3, height: height), cornerSize: CGSize(width: 1.5, height: 1.5)), with: .color(ink))
            }
            context.fill(Path(roundedRect: CGRect(x: middle - 3, y: 0, width: 6, height: size.height), cornerSize: CGSize(width: 3, height: 3)), with: .color(needle))
        }
        .frame(height: Theme.primaryButtonHeight)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: Space.xs)
            .onChanged { value in
                let from = start ?? km
                start = from
                km = ((from - value.translation.width / Self.gap) * 2).rounded() / 2
            }
            .onEnded { _ in start = nil })
        .accessibilityHidden(true)
    }
}
