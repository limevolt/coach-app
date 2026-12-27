// DayOffLines.swift — « Pas dispo » ou « Autre sport » un jour (#232) : ce que le coach a déplacé, en lignes, et la tuile d'un jour.

import SwiftUI

extension DayOff.Reason {
    var label: String {
        switch self {
        case .unavailable: return "Pas dispo"
        case .easySport: return "Sport léger"
        case .hardSport: return "Sport dur"
        }
    }

    /// Sur la carte du jour : « jeudi 7 mars · pas dispo ».
    var dayLabel: String { self == .unavailable ? "pas dispo" : "autre sport" }
}

/// Une ligne par séance qui change ; une phrase quand rien ne bouge.
struct DayOffLines: View {
    let change: DayOffChange
    /// Même largeur pour tous les symboles : les textes restent alignés.
    @ScaledMetric private var iconWidth = Space.xl

    var body: some View {
        if change.before.isEmpty {
            Text("Aucune séance à bouger.").font(.text).foregroundStyle(Theme.muted)
        } else {
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(change.before.sorted { $0.date < $1.date }) { session in
                    Label {
                        Text(DayOffPlanner.line(session, in: change)).font(.text).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        SportSymbol(session.sport)
                            .foregroundStyle(Theme.text)
                            .frame(width: iconWidth)
                    }
                }
            }
        }
    }
}

/// Une tuile de jour : jour court, numéro, point (séance prévue, ou jour d'entraînement dans « Déplacer »).
/// Même tuile dans « Pas dispo un jour » et « Déplacer à un jour libre ».
struct DayTile: View {
    let day: Date
    var isOn = false
    let hasDot: Bool

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.m, style: .continuous) }

    var body: some View {
        VStack(spacing: Space.hairline) {
            Text(day.formatted(.dateTime.weekday(.abbreviated)))
                .font(.label).foregroundStyle(isOn ? Theme.text : Theme.muted)
            Text(day.formatted(.dateTime.day()))
                .font(.number).foregroundStyle(Theme.text)
            Circle()
                .fill(hasDot ? Theme.text : Color.clear)
                .frame(width: Theme.trainingDayDot, height: Theme.trainingDayDot)
        }
        .padding(.horizontal, Space.s)
        .padding(.vertical, Space.s)
        .frame(minWidth: Theme.dayTileWidth, minHeight: Theme.dayTileHeight)
        .background(isOn ? Theme.card2 : Color.clear, in: shape)
        .overlay(shape.strokeBorder(isOn ? Theme.accent : Theme.controlStroke, lineWidth: isOn ? Theme.selectionStroke : Theme.controlStrokeWidth))
        .contentShape(Rectangle())
    }
}
