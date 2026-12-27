// WorkoutScreens.swift — briques communes des écrans de séance de la montre (renfo, circuit, minuteur).
// Règles (DESIGN.md, #16) :
// - avant le départ : un seul bouton, « Commencer » ;
// - pendant l'effort : nom, série x/y, chrono ou répétitions, rien d'autre ;
// - l'effort est sur fond mangue, avec une bande noire derrière l'heure ; repos, pause et écran en veille : fond noir ;
// - pendant le repos : compte à rebours géant + exercice suivant ;
// - pause, passer, +30 s et terminer sont sur une page à part (glisser vers la droite).

import SwiftUI

// MARK: - Avant le départ

/// Écran « séance prête » : type, titre, résumé, et un seul bouton (en général « Commencer »).
struct WorkoutReadyView<Action: View>: View {
    let typeLabel: String
    let sport: Sport?
    let title: String
    let summary: String?
    @ViewBuilder let action: () -> Action

    var body: some View {
        VStack(spacing: Space.xs) {
            Group {
                if let sport { SportSymbol(sport, size: Theme.watchStartSymbol) } else { Image(systemName: "timer") }
            }
            .foregroundStyle(Theme.accent)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(typeLabel)
            Text(title)
                .font(Theme.watchExercise)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
            if let summary {
                Text(summary)
                    .font(.small)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: Space.xs)
            action()
        }
        .padding(.horizontal, Theme.watchMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Bouton « Commencer » : le seul visible avant le départ.
struct StartButton: View {
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Commencer")
        }
        .buttonStyle(.coachPrimary)
        .disabled(disabled)
    }
}

// MARK: - Pendant la séance

/// Écran d'effort ou de repos, sur fond plein écran.
struct WorkoutStage<Center: View, Bottom: View>: View {
    var label: String? = nil
    var title: String? = nil
    var subtitle: String? = nil
    /// Séries faites et à faire, en petits traits au-dessus du nom.
    var pips: Pips? = nil
    /// Effort en cours (pas en pause) : fond mangue, sauf écran en veille.
    var effort = false
    @ViewBuilder let center: () -> Center
    @ViewBuilder let bottom: () -> Bottom
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    private var onEffort: Bool { effort && !isLuminanceReduced }

    var body: some View {
        GeometryReader { geometry in stage(gap: max(0, Theme.watchClock - geometry.safeAreaInsets.top)) }
    }

    /// `gap` : ce qui manque sous l'heure du système (la marge de l'écran ne suffit pas toujours).
    private func stage(gap: CGFloat) -> some View {
        VStack(spacing: 0) {
            if let label {
                Text(label).font(.detailStrong).foregroundStyle(Theme.muted)
            }
            if let pips { pips.padding(.vertical, Space.xs) }
            if let title {
                Text(title)
                    .font(Theme.watchExercise)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(isLuminanceReduced ? Theme.muted : Theme.ink(onEffort))
            }
            if let subtitle {
                Text(subtitle)
                    .font(.detailStrong)
                    .foregroundStyle(Theme.mutedInk(onEffort))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: Space.xs)
            center()
            Spacer(minLength: Space.s)
            bottom()
        }
        .foregroundStyle(Theme.ink(onEffort))
        .padding(.horizontal, Theme.watchMargin)
        // Le bouton descend près du bord : les chiffres gagnent la place.
        .padding(.bottom, Space.m)
        .padding(.top, gap)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(edges: .bottom)
        .background {
            ZStack {
                Theme.bg.ignoresSafeArea()
                // Pas sous l'heure : le blanc du système sur la mangue se lit mal.
                if onEffort { Theme.accent.ignoresSafeArea(edges: [.horizontal, .bottom]).padding(.top, gap) }
            }
        }
        .environment(\.onEffort, onEffort)
    }
}

/// Une série = un trait : faite, en cours, à venir. Au-delà de huit, « 3/12 ».
struct Pips: View {
    let current: Int
    let total: Int
    @Environment(\.onEffort) private var onEffort
    static let most = 8

    var body: some View {
        Group {
            if total > Self.most {
                Text("\(current)/\(total)").font(.detailStrong)
            } else if total > 1 {
                HStack(spacing: Space.xs) {
                    ForEach(1...total, id: \.self) { i in
                        Capsule()
                            .fill(i == current ? Theme.text : i < current ? (onEffort ? Theme.onAccent : Theme.accent)
                                  : onEffort ? Theme.accentShade : Theme.track)
                            .frame(maxWidth: Theme.watchPip.width)
                            .frame(height: Theme.watchPip.height)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Série \(current) sur \(total)")
    }
}

/// L'exercice qui arrive, en bas d'un repos ou du départ : en mangue, sans titre.
struct UpcomingLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(Theme.watchExercise)
            .foregroundStyle(Theme.accent)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .accessibilityLabel("Ensuite : \(title)")
    }
}

extension Exercise {
    /// « Grimpeur 20 », « Planche 30 s » : le nom et ce qu'il faut faire.
    var shortGoal: String {
        if let durationSec { return "\(name) \(durationSec) s" }
        return reps.map { "\(name) \($0)" } ?? name
    }
}

struct PausedLabel: View {
    var body: some View {
        Label("En pause", systemImage: "pause.fill").font(.detailStrong).foregroundStyle(Theme.text)
    }
}

/// Compte à rebours (en cours) ou temps restant figé (en pause).
struct CountdownText: View {
    let end: Date?
    let remaining: TimeInterval?
    /// Durée de départ : dix minutes et plus = chiffres plus petits du début à la fin (la taille ne saute pas).
    let seconds: Int
    /// Effort : mangue quand l'écran est en veille (noir sur la mangue sinon).
    var effort = false
    @Environment(\.onEffort) private var onEffort
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    /// « 17 » sous la minute, « 1:20 » au-dessus.
    private static func short(_ left: TimeInterval) -> String {
        let s = max(0, Int(left.rounded(.up)))
        return s < 60 ? "\(s)" : Durations.clock(s)
    }

    var body: some View {
        Group {
            if let end, isLuminanceReduced {
                // Poignet baissé : le système anime ce texte, l'app non.
                Text(timerInterval: Date.now...max(end, Date.now), countsDown: true)
            } else if let end {
                TimelineView(.periodic(from: .now, by: 0.25)) { context in
                    Text(Self.short(end.timeIntervalSince(context.date)))
                }
            } else {
                Text(Self.short(remaining ?? 0))
            }
        }
        .font(Theme.watchCountdown(long: seconds >= 600))
        .monospacedDigit()
        .multilineTextAlignment(.center)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .foregroundStyle(end == nil ? Theme.muted : onEffort ? Theme.onAccent : effort ? Theme.accent : Theme.text)
        .accessibilityLabel(end == nil ? "En pause" : "Temps restant")
    }
}

/// Compte à rebours de départ (5 s) : « Prêt ? », chiffre géant, exercice qui arrive.
/// Le chrono de la séance ne part qu'à la fin (#16).
struct StartCountdownStage: View {
    let end: Date?
    let remaining: TimeInterval?
    let upcoming: String?

    var body: some View {
        // Chiffre seul (maquette 9) : pas de libellé en haut, qui chevauchait le bouton retour sur 40 mm.
        WorkoutStage {
            // Secondes seules (« 3 », pas « 0:03 ») : lisible d'un coup d'œil.
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let left = end.map { $0.timeIntervalSince(context.date) } ?? remaining ?? 0
                Text("\(max(0, Int(left.rounded(.up))))")
                    .font(Theme.watchStartCountdown)
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .foregroundStyle(end == nil ? Theme.muted : Theme.text)
                    .accessibilityLabel("Départ dans \(max(0, Int(left.rounded(.up)))) secondes")
            }
        } bottom: {
            if let upcoming { UpcomingLabel(title: upcoming) }
        }
    }
}

// MARK: - Commandes (page de gauche)

/// Page de commandes, comme dans l'app Exercice : on y arrive en glissant vers la droite.
struct WorkoutControlsPage: View {
    var isPaused: Bool
    var canPause: Bool
    var canSkip: Bool
    var canAddRest: Bool
    /// Course : pas de repos à rallonger.
    var showsRest = true
    var heartRate: Double
    /// Début de la séance, décalé des pauses, et pause en cours : même temps écoulé que sur l'iPhone (#187).
    var activeSince: Date?
    var pausedAt: Date?
    let onPause: () -> Void
    let onSkip: () -> Void
    let onAddRest: () -> Void
    let onStop: () -> Void

    var body: some View {
        GeometryReader { geometry in commands.padding(.top, max(0, Theme.watchClock - geometry.safeAreaInsets.top)) }
    }

    private var commands: some View {
        VStack(spacing: Theme.watchIsSmall ? Space.xs : Space.s) {
            Spacer(minLength: 0)
            // Grands boutons gris, centrés, comme dans l'app Exercice d'Apple.
            Grid(horizontalSpacing: Space.s, verticalSpacing: Space.s) {
                GridRow {
                    control(isPaused ? "Reprendre" : "Pause", icon: isPaused ? "play.fill" : "pause.fill",
                            enabled: canPause, action: onPause)
                    control("Passer", icon: "forward.fill", enabled: canSkip, action: onSkip)
                }
                GridRow {
                    if showsRest { control("Repos", icon: "goforward.30", enabled: canAddRest, action: onAddRest) }
                    control("Terminer", icon: "xmark", color: Theme.danger, enabled: true, action: onStop)
                        .gridCellColumns(showsRest ? 1 : 2)
                }
            }
            Spacer(minLength: 0)
            // En bas, discret : fréquence cardiaque et durée (en haut, ça touchait l'heure sur 40 mm).
            metricsRow
        }
        .padding(.horizontal, Theme.watchMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var metricsRow: some View {
        HStack(spacing: Space.m) {
            if heartRate > 0 {
                Label("\(Int(heartRate))", systemImage: "heart.fill")
                    .foregroundStyle(Theme.muted)
                    .accessibilityLabel("Fréquence cardiaque \(Int(heartRate))")
            }
            if let activeSince {
                // Borne à 10 h : la largeur réservée reste celle d'un chrono de séance.
                let time = Text(timerInterval: activeSince...activeSince.addingTimeInterval(35_999), pauseTime: pausedAt,
                                countsDown: false)
                time
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
                    .accessibilityLabel(Text("Durée de la séance : \(time)"))
            }
        }
        .font(.label)
    }

    private func control(_ title: String, icon: String, color: Color = Theme.text, enabled: Bool,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: Space.hairline) {
                Image(systemName: icon)
                    .font(Theme.watchControlIcon)
                    .foregroundStyle(enabled ? color : Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: Theme.watchControlHeight)
                    .background(Theme.card2,
                                in: RoundedRectangle(cornerRadius: Theme.watchControlRadius, style: .continuous))
                Text(title)
                    .font(.label)
                    .foregroundStyle(enabled ? Theme.text : Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title == "Repos" ? "Ajouter 30 secondes de repos" : title)
    }
}

/// Séance en cours : page de commandes à gauche, écran principal à droite (affiché par défaut).
/// Revient tout seul sur l'écran principal à chaque changement d'étape.
struct WorkoutPager<Main: View, Controls: View>: View {
    var step: AnyHashable
    @ViewBuilder let main: () -> Main
    @ViewBuilder let controls: () -> Controls

    @State private var page = 1

    var body: some View {
        TabView(selection: $page) {
            controls().tag(0)
            main().tag(1)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .onChange(of: step) { _, _ in withAnimation { page = 1 } }
    }
}

// MARK: Question d'arrêt

extension View {
    /// « Terminer la séance ? » : terminer, abandonner sans rien enregistrer (#118) ou continuer.
    func stopQuestion(_ title: String, isPresented: Binding<Bool>,
                      onFinish: @escaping () -> Void, onAbandon: @escaping () -> Void) -> some View {
        modifier(StopQuestion(title: title, isPresented: isPresented, onFinish: onFinish, onAbandon: onAbandon))
    }
}

/// La question se ferme d'abord, puis la séance s'arrête : si l'écran change pendant qu'elle se ferme,
/// watchOS la laisse affichée par-dessus.
private struct StopQuestion: ViewModifier {
    let title: String
    @Binding var isPresented: Bool
    let onFinish: () -> Void
    let onAbandon: () -> Void

    private static let closing = Duration.milliseconds(450)

    func body(content: Content) -> some View {
        content.confirmationDialog(title, isPresented: $isPresented) {
            Button("Terminer") { close(then: onFinish) }
            Button("Abandonner", role: .destructive) { close(then: onAbandon) }
            Button("Continuer", role: .cancel) {}
        } message: {
            Text("Abandonner n'enregistre rien.")
        }
    }

    private func close(then action: @escaping () -> Void) {
        isPresented = false
        Task { @MainActor in
            try? await Task.sleep(for: Self.closing)
            action()
        }
    }
}
