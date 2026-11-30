// CoachDebriefView.swift — « Coach » sous le ressenti, sur l'accueil (#154, maquette validée le 30/11) :
// une phrase sur la séance, une sur le plan, et « Garder le plan prévu » quand le coach a changé une séance.

import SwiftUI

struct CoachDebriefView: View {
    let debrief: CoachDebrief
    /// Séances changées par le coach après ce ressenti : les remettre comme prévu.
    var keep: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label { Text("Coach") } icon: { Image(systemName: "bubble.left") }
                .labelStyle(EyebrowLabelStyle())
                .accessibilityAddTraits(.isHeader)
            Text(debrief.session)
                .font(.text).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Text(debrief.plan)
                .font(.detail).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let keep {
                Button(action: keep) {
                    Label("Garder le plan prévu", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.coachQuiet())
            }
        }
        .padding(Theme.tilePadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card2, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
        .animation(reduceMotion ? nil : .snappy, value: debrief)
    }

    /// Ce que VoiceOver annonce quand le mot du coach apparaît ou change.
    var announcement: String { "Coach. \(debrief.session) \(debrief.plan)" }
}
