// GuidedScreens.swift — les écrans d'une séance guidée sur l'iPhone (#288), communs au circuit et au renfo :
// entrée d'un bloc, exercice chronométré, souffle, étirement, pause, « Tu t'arrêtes là ? » et fin.
// Mangue pendant l'effort, noir au repos ; ce qui se touche fait 72 points.

import SwiftUI

/// La séance en marches : une par bloc, plus haute quand c'est plus dur, remplie au fil de la séance.
struct StageBars: View {
    struct Bar: Equatable { var weight: Double; var effort: Int; var fill: Double }
    let bars: [Bar]
    var spoken = ""
    @Environment(\.onEffort) private var onEffort

    var body: some View {
        GeometryReader { geometry in
            let gaps = Space.xs * CGFloat(max(0, bars.count - 1))
            let total = max(bars.reduce(0) { $0 + $1.weight }, 1)
            HStack(alignment: .bottom, spacing: Space.xs) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                    let width = max(0, (geometry.size.width - gaps) * bar.weight / total)
                    RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                        .fill(onEffort ? Theme.accentShade : Theme.card2)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(onEffort ? Theme.onAccent : Theme.accent).frame(width: width * min(max(bar.fill, 0), 1))
                        }
                        .clipShape(RoundedRectangle(cornerRadius: Radius.xs, style: .continuous))
                        .frame(width: width, height: Theme.stageBase + Theme.stageStep * CGFloat(bar.effort))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: Theme.stageBase + Theme.stageStep * 5)
        .accessibilityElement()
        .accessibilityLabel(spoken)
    }
}

/// Le cadre commun : la barre des blocs en haut, le contenu, puis le grand bouton et la pause.
struct GuidedFrame<Content: View>: View {
    let bars: [StageBars.Bar]
    let spoken: String
    let onEffort: Bool
    /// La montre ne donne plus de nouvelles.
    var silent = false
    /// Miroir : ferme l'écran de l'iPhone, la séance continue sur la montre.
    var onReduce: (() -> Void)?
    var help: (() -> Void)?
    let main: (title: String, action: () -> Void)
    let pause: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: Space.l) {
            HStack(alignment: .bottom, spacing: Space.m) {
                if let onReduce {
                    Button(action: onReduce) {
                        Image(systemName: "chevron.down").font(Theme.iconFont).foregroundStyle(Theme.ink(onEffort))
                            .frame(width: Theme.minTap, height: Theme.minTap).contentShape(Rectangle())
                    }
                    .buttonStyle(.coachPressable)
                    .accessibilityLabel("Fermer l'écran")
                    .accessibilityHint("La séance continue sur la montre")
                }
                StageBars(bars: bars, spoken: spoken)
            }
            if silent {
                Label("Montre injoignable", systemImage: "applewatch.slash").font(.detailStrong).foregroundStyle(Theme.ink(onEffort))
            }
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: Space.s) {
                if let help {
                    Button(action: help) {
                        Text("Comment faire ?").font(.strong).underline().foregroundStyle(Theme.ink(onEffort))
                            .frame(minHeight: Theme.minTap).padding(.horizontal, Space.l).contentShape(Rectangle())
                    }
                    .buttonStyle(.coachPressable)
                }
                HStack(spacing: Space.s) {
                    Button(main.title, action: main.action).buttonStyle(GiantButtonStyle())
                        .accessibilityIdentifier("bouton-seance")
                    Button(action: pause) {
                        Image(systemName: "pause.fill").font(Theme.guidedControlIcon).foregroundStyle(Theme.ink(onEffort))
                            .frame(width: Theme.guidedTouch, height: Theme.guidedTouch)
                            .overlay(Circle().strokeBorder(Theme.ink(onEffort), lineWidth: Theme.selectionStroke))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.coachPressable)
                    .accessibilityLabel("Pause")
                }
            }
        }
        .padding(.horizontal, Theme.screenMargin)
        .padding(.vertical, Space.l)
        .background((onEffort ? Theme.accent : Theme.bg).ignoresSafeArea())
        .environment(\.onEffort, onEffort)
    }
}

/// Le grand bouton d'une séance : 72 points de haut, impossible à rater.
struct GiantButtonStyle: ButtonStyle {
    var quiet = false
    @Environment(\.onEffort) private var onEffort

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.number)
            .multilineTextAlignment(.center)
            .foregroundStyle(quiet || onEffort ? Theme.text : Theme.onAccent)
            .padding(.horizontal, Space.l)
            .frame(maxWidth: .infinity, minHeight: Theme.guidedTouch)
            .background { if !quiet { Capsule().fill(onEffort ? Theme.onAccent : Theme.accent) } }
            .overlay { if quiet { Capsule().strokeBorder(Theme.controlStroke, lineWidth: Theme.controlStrokeWidth) } }
            .contentShape(Capsule())
            .coachPressEffect(configuration.isPressed)
    }
}

/// Un très grand chiffre et son unité.
struct GiantNumber: View {
    let value: String
    var unit = ""
    var font: Font = .guidedCountdown
    @Environment(\.onEffort) private var onEffort

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(value).font(font).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
                .contentTransition(.numericText())
            if !unit.isEmpty { Text(unit).font(.cardTitle).fixedSize() }
        }
        .foregroundStyle(Theme.ink(onEffort))
        .accessibilityElement(children: .combine)
    }
}

/// Entrée dans un bloc : ce qui vient, et quelques secondes pour se placer.
struct StageIntro: View {
    let title: String
    let cue: String
    let seconds: Int
    let how: String
    let items: [SessionStages.Item]

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text(title).font(.screenTitle).foregroundStyle(Theme.accent).accessibilityAddTraits(.isHeader)
            if !cue.isEmpty { Text(cue).font(.strong).foregroundStyle(Theme.text) }
            GiantNumber(value: "\(seconds)", unit: "s", font: .hero)
                .accessibilityLabel("Départ dans \(seconds) secondes")
            VStack(alignment: .leading, spacing: 0) {
                if !how.isEmpty { Text(how).font(.detail).foregroundStyle(Theme.muted).padding(.bottom, Space.s) }
                ForEach(items) { item in
                    HStack(spacing: Space.m) {
                        Text(item.name).font(.strong).frame(maxWidth: .infinity, alignment: .leading)
                        Text(item.value).font(.number).monospacedDigit()
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.vertical, Space.s)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: 1) }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Exercice chronométré : le nom, le personnage en grand, les secondes, la suite.
struct TimedEffort: View {
    let name: String
    let exercise: Exercise?
    let seconds: Int
    var next: String?

    var body: some View {
        VStack(spacing: Space.s) {
            Text(name).font(.screenTitle).lineLimit(2).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            EffortFigure(exercise: exercise)
            GiantNumber(value: seconds < 60 ? "\(seconds)" : Durations.clock(seconds))
            if let next { Text("Ensuite : \(next)").font(.strong).lineLimit(2).multilineTextAlignment(.center) }
        }
        .foregroundStyle(Theme.onAccent)
    }
}

/// Le personnage, directement sur la mangue ; sans animation, ses consignes sur une carte noire.
struct EffortFigure: View {
    let exercise: Exercise?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let animation = exercise.flatMap({ ExerciseLibrary.animation(for: $0) }) {
            AnimatedExerciseFigure(animation: animation, onAccent: true, playing: !reduceMotion)
                .frame(maxWidth: .infinity, minHeight: Theme.guidedMinVisualHeight, maxHeight: .infinity)
                .accessibilityHidden(true)
        } else {
            GuidedExerciseVisual(exercise: exercise, height: Theme.guidedStrengthVisualHeight, shrinks: true)
                .frame(maxHeight: .infinity)
        }
    }
}

/// Souffle entre deux efforts : les secondes, la suite, et de quoi corriger la série finie.
struct RestScreen<Extra: View>: View {
    var title = "Souffle"
    let seconds: Int
    let next: (name: String, detail: String)?
    let addTime: () -> Void
    @ViewBuilder let extra: () -> Extra

    var body: some View {
        VStack(spacing: Space.l) {
            Text(title).font(.screenTitle).foregroundStyle(Theme.text)
            Spacer(minLength: 0)
            GiantNumber(value: seconds < 60 ? "\(seconds)" : Durations.clock(seconds))
                .accessibilityLabel("\(seconds) secondes")
            Button("+30 s", action: addTime).buttonStyle(.coachQuiet()).fixedSize()
                .accessibilityLabel("Trente secondes de plus")
            Spacer(minLength: 0)
            extra()
            if let next {
                HStack(spacing: Space.m) {
                    Text("Ensuite").font(.strong).foregroundStyle(Theme.muted)
                    VStack(alignment: .trailing, spacing: Space.hairline) {
                        Text(next.name).font(.number).foregroundStyle(Theme.text)
                        if !next.detail.isEmpty { Text(next.detail).font(.detail).foregroundStyle(Theme.muted).monospacedDigit() }
                    }
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .card()
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Étirement : fond noir, un cercle lent, les secondes dedans.
struct StretchScreen: View {
    let name: String
    let seconds: Int
    var next: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wide = false

    var body: some View {
        VStack(spacing: Space.l) {
            Text(name).font(.screenTitle).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            ZStack {
                Circle().fill(Theme.accentShade.opacity(0.5))
                    .frame(width: Theme.breathCircle + Theme.breathRing * 2, height: Theme.breathCircle + Theme.breathRing * 2)
                    .scaleEffect(wide || reduceMotion ? 1 : 0.8)
                Circle().fill(Theme.accent).frame(width: Theme.breathCircle, height: Theme.breathCircle)
                GiantNumber(value: "\(seconds)", font: .hero).environment(\.onEffort, true)
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 4).repeatForever()) { wide = true }
            }
            Spacer(minLength: 0)
            if let next { Text("Ensuite : \(next)").font(.strong).foregroundStyle(Theme.muted).multilineTextAlignment(.center) }
        }
    }
}

/// En pause : reprendre, ou arrêter. Revenir et passer restent possibles, en petit.
struct PauseScreen: View {
    let line: String
    let resume: () -> Void
    var stop: (() -> Void)?
    var previous: (() -> Void)?
    var skip: (() -> Void)?

    var body: some View {
        VStack(spacing: Space.m) {
            Spacer(minLength: 0)
            Text("En pause").font(.screenTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text(line).font(.strong).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            Spacer(minLength: 0)
            SideBySide {
                if let previous { Button("Revenir en arrière", action: previous).buttonStyle(.coachQuiet()) }
                if let skip { Button("Passer", action: skip).buttonStyle(.coachQuiet()) }
            }
            .padding(.bottom, Space.s)
            Button("Reprendre", action: resume).buttonStyle(GiantButtonStyle())
            if let stop { Button("Arrêter", action: stop).buttonStyle(GiantButtonStyle(quiet: true)) }
        }
        .padding(.horizontal, Theme.screenMargin).padding(.vertical, Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg.ignoresSafeArea())
    }
}

/// « Tu t'arrêtes là ? » : à part, elle compte, ou on l'efface.
struct StopScreen: View {
    let line: String
    let fraction: Double
    /// Mini-séance d'un jour de repos : aucune séance du jour à remplacer.
    var isMini = false
    let choose: (StopChoice) -> Void
    let resume: () -> Void

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg.ignoresSafeArea())
    }

    private var question: String { fraction <= 0 || isMini ? "\(line) Je la garde ?" : "\(line) Je la compte comme ta séance du jour ?" }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Tu t'arrêtes\nlà ?").font(.screenTitle).foregroundStyle(Theme.text)
                .accessibilityLabel("Tu t'arrêtes là ?").accessibilityAddTraits(.isHeader)
            HStack(alignment: .bottom, spacing: Space.s) {
                Text(question).font(.strong).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(Space.l)
                    .background(Theme.card2, in: BubbleShape(trailingTip: true))
                    .accessibilityLabel("Coach. \(question)")
                CoachMark()
            }
            Spacer(minLength: Space.l)
            ForEach(Array(StopChoice.ordered(fraction: fraction, isMini: isMini).enumerated()), id: \.element) { i, choice in
                Button { choose(choice) } label: {
                    VStack(alignment: .leading, spacing: Space.hairline) {
                        Text(choice.title).font(.number)
                        Text(isMini && choice == .counts ? "Ce que tu as fait est noté" : choice.detail).font(.detail)
                    }
                    .foregroundStyle(i == 0 ? Theme.onAccent : Theme.text)
                    .frame(maxWidth: .infinity, minHeight: Theme.guidedTouch, alignment: .leading)
                    .padding(.horizontal, Space.l)
                    .background(i == 0 ? Theme.accent : Theme.card2, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.coachPressable)
            }
            Button("Je continue la séance", action: resume)
                .font(.strong).foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, minHeight: Theme.guidedTouch).contentShape(Rectangle())
                .buttonStyle(.coachPressable)
        }
        .padding(.horizontal, Theme.screenMargin).padding(.vertical, Space.l)
    }
}

/// Fin de séance : le chiffre du jour en géant ; des étincelles pour un record.
struct FinishScreen: View {
    let finish: SessionFinish
    let onContinue: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        VStack(spacing: Space.l) {
            Spacer(minLength: 0)
            Text(finish.title).font(.screenTitle).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                .accessibilityLabel(finish.title.replacingOccurrences(of: "\n", with: " "))
            GiantNumber(value: finish.value, unit: finish.unit).scaleEffect(shown || reduceMotion ? 1 : 0.6)
            Text(finish.detail).font(.strong).multilineTextAlignment(.center)
            Spacer(minLength: 0)
            Button("Continuer", action: onContinue).buttonStyle(GiantButtonStyle())
        }
        .foregroundStyle(Theme.onAccent)
        .padding(.horizontal, Theme.screenMargin).padding(.vertical, Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                Theme.accent
                if finish.isRecord { Sparks(open: shown || reduceMotion) }
            }
            .ignoresSafeArea()
        }
        .environment(\.onEffort, true)
        .onAppear { withAnimation(.spring(duration: 0.7, bounce: 0.35)) { shown = true } }
        .sensoryFeedback(.success, trigger: shown)
    }
}

/// Des éclats blancs qui partent du centre : seulement pour un record.
private struct Sparks: View {
    let open: Bool
    private static let count = 16

    var body: some View {
        GeometryReader { geometry in
            let radius = min(geometry.size.width, geometry.size.height) * 0.46
            ForEach(0..<Self.count, id: \.self) { i in
                let angle = Double(i) / Double(Self.count) * 2 * .pi
                let reach = radius * (i.isMultiple(of: 2) ? 1 : 0.8)
                Capsule().fill(Theme.text)
                    .frame(width: Space.xs, height: i.isMultiple(of: 2) ? Space.xl : Space.m)
                    .rotationEffect(.radians(angle + .pi / 2))
                    .position(x: geometry.size.width / 2 + cos(angle) * (open ? reach : 0),
                              y: geometry.size.height * 0.46 + sin(angle) * (open ? reach : 0))
                    .opacity(open ? 1 : 0)
            }
        }
        .accessibilityHidden(true)
    }
}
