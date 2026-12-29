// SessionDoneView.swift — fin de séance (#290, maquette M5) : « Bien joué », un chiffre géant, « Terminer » sur fond
// mangue ; puis le coach demande « C'était comment ? », avec les trois réponses de l'iPhone.
// Même écran pour le renfo, les circuits et la course.

import SwiftUI

struct SessionResult: Equatable {
    var title = "Bien joué"
    var value: String
    var caption: String
}

struct SessionDoneView: View {
    let result: SessionResult
    let saving: Bool
    var challenge = false
    /// Séance finie : notée faite tout de suite, le ressenti la complète ensuite.
    let onDone: () async -> Void
    /// Le ressenti, ou nil : « Plus tard », le coach le redemande sur l'iPhone.
    let onSave: (Int?) -> Void

    @State private var asks = false

    var body: some View {
        if asks {
            CoachQuestion(text: "C'était comment ?", replies: Feeling.allCases.map(\.rawValue), later: "Plus tard") { label in
                onSave(Feeling(rawValue: label)?.effort(challenge: challenge))
            }
            .disabled(saving)
        } else {
            WorkoutStage(title: result.title, effort: true) {
                VStack(spacing: 0) {
                    Text(result.value)
                        .font(Theme.watchCountdown(long: result.value.count > 3))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(result.caption).font(.strong).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .combine)
            } bottom: {
                Button("Terminer") { asks = true }.buttonStyle(.coachPrimary)
            }
            .task { await onDone() }
        }
    }
}

/// Une question du coach (maquette M6) : sa bulle, sa phrase, la première réponse en mangue, les autres en gris.
struct CoachQuestion: View {
    let text: String
    let replies: [String]
    var later: String?
    let answer: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(text)
                    .font(.strong)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Coach. \(text)")
                ForEach(Array(replies.enumerated()), id: \.element) { i, reply in
                    if i == 0 {
                        Button(reply) { answer(reply) }.buttonStyle(.coachPrimary)
                    } else {
                        Button(reply) { answer(reply) }.buttonStyle(.coachSoft)
                    }
                }
                if let later { Button(later) { answer(later) }.buttonStyle(.coachQuiet) }
            }
            .padding(.horizontal, Theme.watchMargin)
        }
        // La bulle du coach à côté de l'heure : la question et ses réponses gardent la place.
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { CoachMark(size: Theme.watchCoachMark).accessibilityHidden(true) }
        }
    }
}

extension WorkoutManager {
    /// « 32 » : minutes de la séance Santé, sans les pauses.
    var durationLabel: String? {
        guard let activeDuration else { return nil }
        let minutes = Int((activeDuration / 60).rounded())
        return "\(max(1, minutes))"
    }

    /// « 32 », « minutes · 14 séries » ; un défi fini passe devant : « 8:31 », « au défi ».
    func result(done count: Int, unit: String, chrono: [ChronoResult] = []) -> SessionResult {
        if let sec = chrono.first(where: { $0.kind == .wod && $0.complete != false })?.sec {
            return SessionResult(value: LiveRunDisplay.clock(Double(sec)), caption: "au défi")
        }
        let work = "\(count) \(unit)\(count > 1 ? "s" : "")"
        guard let minutes = durationLabel else { return SessionResult(value: "\(count)", caption: unit + (count > 1 ? "s" : "")) }
        return SessionResult(value: minutes, caption: "\(minutes == "1" ? "minute" : "minutes") · \(work)")
    }
}
