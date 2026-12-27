// ExerciseGuideView.swift — écran « Comment faire » : animation, consignes, muscles, erreurs

import SwiftUI

struct ExerciseGuideView: View {
    let exercise: Exercise
    @Environment(\.dismiss) private var dismiss

    @State private var playing = true
    /// Lent par défaut (retour du propriétaire : l'animation allait trop vite).
    @State private var speed = ExerciseGuideView.slow
    @State private var showMuscles = false
    @State private var elapsed: Double = 0
    @State private var anchor = Date()

    private var animation: ExerciseAnimation? { ExerciseLibrary.animation(for: exercise) }
    /// Consignes du plan, sinon celles de l'animation quand c'est la sienne, sinon celles de la fiche écrite
    /// (`ExerciseSteps`), sinon celles de l'animation d'un exercice voisin. Vide pour une variante sans matériel
    /// dont on n'a que les consignes avec matériel (avertissement).
    private var steps: [String] { ExerciseSteps.steps(for: exercise, animation: animation) }
    /// Erreurs et muscles : ceux du plan ou de l'animation, sinon ceux de la fiche écrite (#222).
    private var mistakes: [String] { ExerciseSteps.mistakes(for: exercise, animation: animation) }
    private var muscles: [Muscle] { ExerciseSteps.muscles(for: exercise, animation: animation) }
    /// Étirement : muscles étirés en puces neutres sous leur titre, pas en puces « travaillés » dans l'en-tête.
    private var isStretch: Bool { ExerciseSteps.isStretch(exercise, animation: animation) }

    private func time(at date: Date) -> Double {
        playing ? elapsed + date.timeIntervalSince(anchor) * speed : elapsed
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    header
                    chips
                    if let animation {
                        TimelineView(.animation(minimumInterval: 1 / 60, paused: !playing)) { context in
                            let t = time(at: context.date)
                            stage(animation, t)
                        }
                        controls
                    } else {
                        noAnimation
                    }
                    if isStretch && !muscles.isEmpty { stretchedSection }
                    if let notes = exercise.notes, !notes.isEmpty {
                        Label(notes, systemImage: "info.circle")
                            .font(.text)
                            .foregroundStyle(Theme.text)
                    }
                    if !steps.isEmpty { stepsSection }
                    if !mistakes.isEmpty { mistakesSection }
                    if let video = exercise.video {
                        Link(destination: video) {
                            Label("Voir la vidéo de démo", systemImage: "play.rectangle.fill")
                                .font(.strong)
                                .frame(maxWidth: .infinity)
                        }
                        .card(fill: Theme.card2)
                    }
                }
                .padding(Space.l)
            }
            .background(Theme.bg.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").font(Theme.playIcon).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
    }

    static let slow = 0.5

    // MARK: En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(exercise.name).font(.screenTitle).foregroundStyle(Theme.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                if !isStretch { ForEach(muscles, id: \.self) { Chip(text: $0.label) } }
                if let level = animation?.level { Chip(text: level) }
                if let target = targetText { Chip(text: target) }
            }
        }
    }

    private var targetText: String? {
        if exercise.sets == nil && exercise.reps == nil && exercise.durationSec == nil { return nil }
        return exercise.targetLabel
    }

    // MARK: Scène

    private func stage(_ animation: ExerciseAnimation, _ t: Double) -> some View {
        let sample = animation.sample(at: t)
        return ZStack {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(showMuscles ? Theme.card : Theme.accent)
            ExerciseFigure(animation: animation, time: t, muscles: showMuscles, onAccent: !showMuscles)
                .padding(Space.s)
        }
        .overlay(alignment: .topLeading) {
            Text(sample.phase.label).font(.label).foregroundStyle(Theme.text)
                .padding(.horizontal, Space.m).padding(.vertical, Space.s)
                .background(Theme.bg, in: Capsule())
            .padding(Space.l)
        }
        .overlay(alignment: .bottom) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(showMuscles ? Theme.track : Theme.accentShade)
                    Capsule()
                        .fill(showMuscles ? Theme.text : Theme.onAccent)
                        .frame(width: geo.size.width * CGFloat(sample.progress))
                }
            }
            .frame(height: 4)
            .padding(Space.l)
        }
        .aspectRatio(1 / 1.05, contentMode: .fit)
    }

    // MARK: Commandes

    private var controls: some View {
        VStack(spacing: Space.m) {
            HStack(spacing: Space.m) {
                Button { togglePlay() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(Theme.playIcon)
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: Theme.primaryButtonHeight, height: Theme.primaryButtonHeight)
                        .background(Theme.accent, in: Circle())
                }
                .accessibilityLabel(playing ? "Pause" : "Lecture")
                // Deux vitesses seulement (maquette) : la légende qui sautait a disparu,
                // l'étape en cours se lit dans la liste des étapes, sans rien déplacer.
                SegmentedChoice("Vitesse", selection: speedChoice, options: [(Self.slow, "Lent"), (1, "Normal")])
            }
            Button {
                showMuscles.toggle()
            } label: {
                HStack(spacing: Space.s) {
                    if showMuscles {
                        Image(systemName: "checkmark").font(Theme.chevronFont).foregroundStyle(Theme.accent)
                            .accessibilityHidden(true)
                    }
                    Text("Muscles sollicités").font(.detailStrong)
                }
                .foregroundStyle(showMuscles ? Theme.text : Theme.muted)
                .frame(maxWidth: .infinity, minHeight: Theme.quietButtonHeight)
                .selectableStyle(isOn: showMuscles)
            }
            .accessibilityAddTraits(showMuscles ? .isSelected : [])
        }
        .buttonStyle(.plain)
    }

    /// Changer de vitesse sans faire sauter l'animation.
    private var speedChoice: Binding<Double> {
        Binding(get: { speed }, set: { value in
            elapsed = time(at: Date())
            anchor = Date()
            speed = value
        })
    }

    private func togglePlay() {
        if playing {
            elapsed = time(at: Date())
            playing = false
        } else {
            anchor = Date()
            playing = true
        }
    }

    // MARK: Consignes

    private var stepsSection: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            sectionTitle("Les étapes")
            // Étapes fixes : plus de surlignage qui suit l'animation (retour du propriétaire, #207 :
            // ça changeait trop vite et brouillait la lecture).
            VStack(spacing: Space.s) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .top, spacing: Space.m) {
                        Text("\(i + 1)")
                            .font(.label)
                            .foregroundStyle(Theme.text)
                            .frame(width: Space.xl, height: Space.xl)
                            .background(Theme.card2, in: RoundedRectangle(cornerRadius: Radius.xs, style: .continuous))
                        Text(step)
                            .font(.detail)
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .block()
                }
            }
        }
    }

    private var stretchedSection: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            sectionTitle("Muscles étirés")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.s) {
                    ForEach(muscles, id: \.self) { Chip(text: $0.label) }
                }
            }
        }
    }

    private var mistakesSection: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            sectionTitle("Erreurs à éviter")
            ForEach(Array(mistakes.enumerated()), id: \.offset) { _, m in
                // Pas de rouge : un conseil, pas une alerte.
                Label { Text(m).foregroundStyle(Theme.text) } icon: {
                    Image(systemName: "xmark").foregroundStyle(Theme.muted)
                }
                .font(.detail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .block()
            }
        }
    }

    private var noAnimation: some View {
        // Pas d'image de remplacement (#206) : une icône laissait croire à un autre exercice.
        Text(noAnimationText)
            .font(.text)
            .foregroundStyle(Theme.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xxl)
        .card()
    }

    private var noAnimationText: String {
        if !steps.isEmpty { return "Pas encore d'animation : suis les étapes." }
        return exercise.homeVariant == true
            ? "Pas encore de consignes pour cette version sans matériel."
            : "Pas encore de consignes pour cet exercice."
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.number).foregroundStyle(Theme.text)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, Space.s)
    }
}

/// Liste de tous les exercices animés.
struct ExerciseLibraryView: View {
    @State private var selected: Exercise?

    private let columns = [GridItem(.flexible(), spacing: Space.m), GridItem(.flexible(), spacing: Space.m)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: Space.m) {
                ForEach(ExerciseLibrary.all) { anim in
                    Button {
                        selected = Exercise(name: anim.name, animation: anim.id)
                    } label: {
                        VStack(alignment: .leading, spacing: Space.s) {
                            AnimatedExerciseFigure(animation: anim, fps: 24)
                                .frame(height: 130)
                                .frame(maxWidth: .infinity)
                                .background(Theme.card2, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                            Text(anim.name)
                                .font(.detailStrong)
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Text(anim.muscles.prefix(2).map(\.label).joined(separator: " · "))
                                .font(.small)
                                .foregroundStyle(Theme.muted)
                                .lineLimit(1)
                        }
                        .block()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Space.l)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("Exercices")
        .sheet(item: $selected) { ExerciseGuideView(exercise: $0) }
    }
}

extension Exercise: Identifiable {
    var id: String { name }
}
