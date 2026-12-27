// PlanCreationView.swift — le coach prépare le plan (#289) : un anneau qui se ferme, les sports choisis, les séances qui
// s'ajoutent ; puis « Ton chemin est prêt ». Le calcul est local et rapide : l'écran reste quelques secondes, sans plus.

import SwiftUI

enum PlanCreationState: Equatable {
    case working
    case ready
    case failed(String)
}

struct PlanCreationView: View {
    let state: PlanCreationState
    var sports: [Sport] = [.run]
    /// Connus dès que le plan est calculé.
    var sessions: Int?
    var weeks: Int?
    var goals = 1
    var retry: () -> Void = {}
    var edit: () -> Void = {}
    var start: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var beat = 0
    @State private var ring = 0.0
    @State private var drawn = false

    static let duration = 4.2
    private static let phrases = ["Je pose les bases.", "Je place tes repos.", "Je règle l'intensité.", "Je vérifie que tu vas tenir."]

    var body: some View {
        Group {
            switch state {
            case .working: working
            case .ready: ready
            case .failed(let text): failed(text)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityAddTraits(.isModal)
        .sensoryFeedback(.success, trigger: state) { _, new in new == .ready }
        .onAppear { AccessibilityNotification.Announcement("Le coach prépare ton plan").post() }
        .onChange(of: state) { _, new in
            switch new {
            case .ready: AccessibilityNotification.Announcement("Ton chemin est prêt").post()
            case .failed(let text): AccessibilityNotification.Announcement(text).post()
            case .working: break
            }
        }
    }

    private var working: some View {
        VStack(spacing: Space.xl) {
            Spacer(minLength: 0)
            ZStack {
                Circle().stroke(Theme.card2, lineWidth: Theme.pathStroke)
                Circle().trim(from: 0, to: ring).stroke(Theme.accent, style: .init(lineWidth: Theme.pathStroke, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                SportSymbol(sports.isEmpty ? .run : sports[beat % sports.count], size: Theme.creationSymbol, scales: false)
                    .foregroundStyle(Theme.accent)
                    .id(beat)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .opacity))
            }
            .frame(width: Theme.creationRing, height: Theme.creationRing)
            .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text("\(shownSessions)").font(.hero).monospacedDigit().contentTransition(.numericText())
                Text("séances").font(.cardTitle)
            }
            .foregroundStyle(Theme.text)
            .accessibilityHidden(true)
            Text(Self.phrases[min(beat, Self.phrases.count - 1)]).font(.strong).foregroundStyle(Theme.text)
                .accessibilityLabel("Création du plan en cours")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg.ignoresSafeArea())
        .task {
            withAnimation(.easeInOut(duration: Self.duration)) { ring = 1 }
            beat = 0
            for _ in 1..<Self.phrases.count {
                try? await Task.sleep(for: .seconds(Self.duration / Double(Self.phrases.count)))
                if Task.isCancelled { return }
                withAnimation(.snappy(duration: 0.4)) { beat += 1 }
            }
        }
        .onDisappear { ring = 0 }
    }

    /// Le vrai nombre de séances du plan, atteint à la dernière phrase.
    private var shownSessions: Int { (sessions ?? 0) * (beat + 1) / Self.phrases.count }

    private var ready: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Ton chemin\nest prêt.").font(.hero).minimumScaleFactor(0.5).lineLimit(2)
                .accessibilityLabel("Ton chemin est prêt.").accessibilityAddTraits(.isHeader)
            ZStack(alignment: .topLeading) {
                ReadyPath().trim(from: 0, to: drawn || reduceMotion ? 1 : 0)
                    .stroke(Theme.onAccent, style: .init(lineWidth: Theme.pathStroke, lineCap: .round))
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: Space.xl) {
                if let weeks { figure(weeks, "semaine") }
                if let sessions { figure(sessions, "séance") }
            }
            Button("Commencer", action: start).buttonStyle(GiantButtonStyle())
                .accessibilityIdentifier("commencer")
        }
        .foregroundStyle(Theme.onAccent)
        .padding(.horizontal, Theme.screenMargin).padding(.vertical, Space.l)
        .background(Theme.accent.ignoresSafeArea())
        .environment(\.onEffort, true)
        .onAppear { withAnimation(.easeInOut(duration: 1.2)) { drawn = true } }
    }

    private func figure(_ n: Int, _ word: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text("\(n)").font(.screenTitle).monospacedDigit()
            Text(n > 1 ? word + "s" : word).font(.strong)
        }
        .accessibilityElement(children: .combine)
    }

    private func failed(_ text: String) -> some View {
        VStack(spacing: Space.l) {
            Spacer(minLength: 0)
            CoachMark(size: Theme.breathCircle / 1.5)
            Text("Ça coince.").font(.screenTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Label(text, systemImage: "exclamationmark.triangle").font(.text).foregroundStyle(Theme.danger).multilineTextAlignment(.center)
            Spacer(minLength: 0)
            VStack(spacing: Space.m) {
                Button("Réessayer", action: retry).buttonStyle(.coachPrimary())
                Button("Modifier mes choix", action: edit).buttonStyle(.coachQuiet())
            }
        }
        .padding(.horizontal, Theme.screenMargin).padding(.vertical, Space.l)
        .background(Theme.bg.ignoresSafeArea())
    }
}

/// Le chemin de la maquette, étiré à la place disponible.
private struct ReadyPath: Shape {
    func path(in rect: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x / 322 * rect.width, y: (y - 80) / 330 * rect.height) }
        return Path { p in
            p.move(to: at(40, 404))
            p.addLine(to: at(232, 404))
            p.addCurve(to: at(232, 298), control1: at(300, 404), control2: at(300, 304))
            p.addLine(to: at(104, 290))
            p.addCurve(to: at(104, 172), control1: at(22, 284), control2: at(22, 172))
            p.addLine(to: at(220, 172))
            p.addCurve(to: at(282, 86), control1: at(290, 172), control2: at(286, 120))
        }
    }
}
