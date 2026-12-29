// ChronoEffort.swift — le défi et le finisher (#288) : le temps en géant, la course contre ton record, le tour à faire.

import SwiftUI

struct ChronoEffort: View {
    let clock: StrengthClock
    let segment: ChronoSegment
    let exercises: [Exercise]
    var record: RenfoRecord?
    let now: Date
    /// Avec la montre, un appui par exercice : celui du moment est mis en avant.
    var highlights = false

    private var elapsed: Int { Int((clock.chronoElapsed(at: now) ?? 0).rounded(.down)) }
    private var rounds: Int { Int(clock.chronoRoundsDone ?? 0) }

    var body: some View {
        VStack(spacing: Space.l) {
            HStack {
                Text(segment.kind.title).frame(maxWidth: .infinity, alignment: .leading)
                Text(segment.format == .amrap ? Durations.clock(Int((clock.chronoRemaining(at: now) ?? 0).rounded(.up)))
                     : "Tour \(clock.chronoRound ?? 1) sur \(segment.rounds)").monospacedDigit()
            }
            .font(.number)
            .accessibilityElement(children: .combine)
            if segment.format == .amrap {
                Spacer(minLength: 0)
                GiantNumber(value: "\(rounds)")
                Text(Self.toBeat(rounds: rounds, best: segment.kind == .wod ? record?.bestRounds : nil))
                    .font(.strong).multilineTextAlignment(.center)
            } else {
                GiantNumber(value: Durations.clock(elapsed))
                if let best = record?.bestSec, best > 0 {
                    RaceLine(you: share, record: min(1, Double(elapsed) / Double(best)), ahead: Self.lead(share: share, elapsed: elapsed, best: best))
                }
            }
            Spacer(minLength: 0)
            list
        }
        .foregroundStyle(Theme.onAccent)
    }

    /// Part du défi déjà faite.
    private var share: Double { Double(clock.chronoDone ?? 0) / Double(max(1, segment.upper - segment.lower)) }

    /// Secondes d'avance (positif) sur le record, à allure régulière.
    static func lead(share: Double, elapsed: Int, best: Int) -> Int { Int((share * Double(best)).rounded()) - elapsed }

    static func toBeat(rounds: Int, best: Double?) -> String {
        let word = rounds > 1 ? "tours" : "tour"
        guard let best else { return word }
        let left = Int(best.rounded(.down)) + 1 - rounds
        return left > 0 ? "\(word). \(left) de plus et c'est battu" : "\(word). Record battu, continue"
    }

    /// Le tour à faire : ses exercices, avec leurs répétitions.
    private var list: some View {
        let first = segment.lower + max(0, (clock.exerciseIndex - segment.lower) / max(1, segment.perRound)) * segment.perRound
        let round = (first..<(first + segment.perRound)).filter { exercises.indices.contains($0) }
        return VStack(alignment: .leading, spacing: Space.s) {
            ForEach(round, id: \.self) { i in
                let isDone = highlights && i < clock.exerciseIndex, isNow = highlights && i == clock.exerciseIndex
                HStack(spacing: Space.l) {
                    Text(exercises[i].reps.map(String.init) ?? exercises[i].durationSec.map { "\($0) s" } ?? "")
                        .font(.number).monospacedDigit().foregroundStyle(isDone ? Theme.muted : Theme.accent)
                        .frame(minWidth: Theme.minTap, alignment: .leading)
                    Text(exercises[i].name).font(.strong).foregroundStyle(isDone ? Theme.muted : Theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if isDone { Image(systemName: "checkmark").font(Theme.smallIconFont).foregroundStyle(Theme.muted) }
                    if isNow { Image(systemName: "chevron.left").font(Theme.smallIconFont).foregroundStyle(Theme.accent) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(isDone ? "fait" : isNow ? "maintenant" : "")
            }
        }
        .padding(Space.l)
        .background(Theme.onAccent, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
    }
}

/// Toi contre ton record, sur deux lignes.
private struct RaceLine: View {
    let you: Double
    let record: Double
    let ahead: Int

    var body: some View {
        VStack(spacing: Space.s) {
            GeometryReader { geometry in
                let width = geometry.size.width - Theme.raceDot
                VStack(alignment: .leading, spacing: Space.s) {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.accentShade).frame(height: Theme.raceTrack)
                        Capsule().fill(Theme.text).frame(width: width * you + Theme.raceDot / 2, height: Theme.raceTrack)
                        Circle().fill(Theme.text).frame(width: Theme.raceDot, height: Theme.raceDot).offset(x: width * you)
                    }
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.accentShade).frame(height: Theme.raceTrack)
                        Circle().fill(Theme.accent).overlay(Circle().strokeBorder(Theme.onAccent, lineWidth: Theme.pathDotStroke))
                            .frame(width: Theme.raceDot, height: Theme.raceDot).offset(x: width * record)
                    }
                }
            }
            .frame(height: Theme.raceDot * 2 + Space.s)
            HStack {
                Label { Text("Toi") } icon: { Image(systemName: "circle.fill").foregroundStyle(Theme.text) }
                Spacer()
                Text(ahead == 0 ? "à égalité" : ahead > 0 ? "\(ahead) s d'avance" : "\(-ahead) s de retard").monospacedDigit()
                Spacer()
                Label("Record", systemImage: "circle")
            }
            .font(.detailStrong)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ahead >= 0 ? "\(ahead) secondes d'avance sur ton record" : "\(-ahead) secondes de retard sur ton record")
    }
}
