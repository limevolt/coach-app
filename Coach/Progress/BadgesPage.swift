// BadgesPage.swift — les 200 badges par parties, et la fiche d'un badge (#220, maquette validée le 27/12/2026).
// Jamais de reproche ni de « sur 200 » : ce qui est gagné, et ce qui vient.

import CoreMotion
import SwiftUI

/// La page des badges, ouverte sur une partie.
struct BadgesRoute: Hashable { let group: BadgeGroup }

extension BadgeText {
    static func count(_ n: Int) -> String { "\(n) badge\(n > 1 ? "s" : "")" }

    /// Le talon : la date d'un badge gagné (ou « ×2 »), sinon le compteur.
    static func stub(_ badge: Badge, _ board: BadgeBoard) -> String? {
        if let day = board.day(badge) {
            if let times = board.times[badge.id], times > 1 { return "×\(times)" }
            return self.day(day)
        }
        return badge.family.flatMap { progress(badge, value: board.value($0)) }
    }

    /// Lu par VoiceOver.
    static func spoken(_ badge: Badge, _ board: BadgeBoard) -> String {
        var parts = [badge.name, "finition \(badge.finish.name)"]
        if badge.family != nil { parts.insert(amount(badge), at: 1) }
        if let day = board.day(badge) {
            parts.append("gagné le \(PlanDate.date(day).map { ProgressText.day($0) } ?? day)")
        } else {
            parts.append("à venir")
            if let left = badge.family.flatMap({ left(badge, value: board.value($0)) }) { parts.append(left) }
        }
        return parts.joined(separator: ", ")
    }
}

/// Le badge tel qu'il est dans le tableau : gagné et daté, ou gris avec son compteur.
struct BoardBadge: View {
    let badge: Badge
    let board: BadgeBoard
    let width: CGFloat
    var showsUnit = false
    var showsStub = true
    /// La jauge du talon : seulement là où le compteur se lit.
    var showsShare = true
    var reflection = 0.0

    var body: some View {
        BadgeView(badge: badge, width: width, earned: board.has(badge), stub: showsStub ? BadgeText.stub(badge, board) : nil,
                  share: board.has(badge) || !showsShare ? 0 : board.share(badge) ?? 0, showsUnit: showsUnit, reflection: reflection)
    }
}

/// Un badge aussi large que sa colonne.
struct ColumnBadge<Content: View>: View {
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        Color.clear
            .aspectRatio(1 / BadgeView.ratio, contentMode: .fit)
            .frame(maxWidth: Theme.badgeCell)
            .overlay { GeometryReader { content($0.size.width) } }
    }
}

/// Badge et nom dessous, à toucher : les derniers gagnés, les secrets.
struct BadgeCell: View {
    let badge: Badge
    let board: BadgeBoard
    let open: (Badge) -> Void

    var body: some View {
        Button { open(badge) } label: {
            VStack(spacing: Space.s) {
                ColumnBadge { BoardBadge(badge: badge, board: board, width: $0, showsUnit: true) }
                Text(badge.name).font(.label).foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.coachPressable)
        .accessibilityLabel(BadgeText.spoken(badge, board))
        .accessibilityIdentifier("badge-\(badge.id)")
    }
}

struct BadgesPage: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var group: BadgeGroup
    @State private var opened: Badge?

    init(group: BadgeGroup) { _group = State(initialValue: group) }

    var body: some View {
        let board = store.badges()
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                chips
                switch group {
                case .secret: secrets(board)
                default:
                    top(board)
                    families(board)
                }
            }
            .padding(.horizontal, Theme.screenMargin)
            .padding(.vertical, Space.s)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Badges").font(.screenTitle).foregroundStyle(Theme.text)
                    .fixedSize().accessibilityAddTraits(.isHeader)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Text(BadgeText.count(board.count)).font(.detailStrong).foregroundStyle(Theme.muted).fixedSize()
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .fullScreenCover(item: $opened) { BadgeSheet(badge: $0) }
    }

    private var chips: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(ChipFlow(spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.xs))
        return layout {
            ForEach(BadgeGroup.allCases) { item in
                let isOn = item == group
                Button { group = item } label: {
                    Text(item.rawValue).font(.detailStrong)
                        .foregroundStyle(isOn ? Theme.onAccent : Theme.text)
                        .lineLimit(1)
                        .padding(.horizontal, typeSize.isAccessibilitySize ? Space.l : Space.xs)
                        .frame(maxWidth: typeSize.isAccessibilitySize ? nil : .infinity, minHeight: Theme.minTap)
                        .background(isOn ? Theme.text : Theme.card2, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.coachPressable)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("badges-\(item.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Partie")
    }

    // MARK: Le plus rare et le sommet

    @ViewBuilder private func top(_ board: BadgeBoard) -> some View {
        let rarest = board.rarest(in: group)
        // Le sommet déjà gagné est le plus rare : il ne se montre pas deux fois.
        let summit = board.summit(of: group).flatMap { $0 == rarest ? nil : $0 }
        if rarest != nil || summit != nil {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: Space.xl)) : AnyLayout(HStackLayout(alignment: .top, spacing: Space.s))
            layout {
                if let rarest { topItem("Ton plus rare", rarest, board) }
                if let summit { topItem("Le sommet", summit, board) }
            }
            .frame(maxWidth: .infinity)
            .card(padding: Space.l)
        }
    }

    private func topItem(_ title: String, _ badge: Badge, _ board: BadgeBoard) -> some View {
        Button { opened = badge } label: {
            VStack(spacing: Space.s) {
                Text(title).font(.small).foregroundStyle(Theme.muted)
                BoardBadge(badge: badge, board: board, width: Theme.badgeTop, showsUnit: true, showsStub: board.has(badge), showsShare: false)
                VStack(spacing: Space.hairline) {
                    Text(badge.name).font(.number).foregroundStyle(Theme.text)
                    Text(BadgeText.amount(badge)).font(.detail).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.coachPressable)
        .accessibilityLabel("\(title) : \(BadgeText.spoken(badge, board))")
    }

    // MARK: Familles

    private func families(_ board: BadgeBoard) -> some View {
        let shown = board.families(in: group)
        return VStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, family in
                row(family, board, showsSeparator: i < shown.count - 1)
            }
            if shown.isEmpty {
                Text("Les badges de cette partie arrivent avec un plan.").font(.text).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func row(_ family: BadgeFamily, _ board: BadgeBoard, showsSeparator: Bool) -> some View {
        let last = board.last(family), current = board.current(family)
        let large = typeSize.isAccessibilitySize
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.m) {
                if let last { badgeButton(last, board) }
                if !large { rowText(family, current, board) }
                if let current { badgeButton(current, board) }
            }
            if large { rowText(family, current, board) }
        }
        .padding(.vertical, Space.m)
        .overlay(alignment: .bottom) {
            if showsSeparator { Rectangle().fill(Theme.separator).frame(height: Theme.quietStroke) }
        }
    }

    private func badgeButton(_ badge: Badge, _ board: BadgeBoard) -> some View {
        Button { opened = badge } label: { BoardBadge(badge: badge, board: board, width: Theme.badgeRow).contentShape(Rectangle()) }
            .buttonStyle(.coachPressable)
            .accessibilityLabel(BadgeText.spoken(badge, board))
            .accessibilityIdentifier("badge-\(badge.id)")
    }

    private func rowText(_ family: BadgeFamily, _ current: Badge?, _ board: BadgeBoard) -> some View {
        VStack(alignment: .leading, spacing: Space.hairline) {
            Text(family.name).font(.number).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text(current.flatMap { BadgeText.left($0, value: board.value(family.id)) } ?? "Famille complète")
                .font(.detailStrong).foregroundStyle(Theme.text)
            if let current {
                Text("→ \(current.name)").font(.small).foregroundStyle(Theme.muted)
                    .accessibilityLabel("Ensuite : \(current.name)")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { opened = current ?? board.last(family) }
    }

    // MARK: Secrets

    private func secrets(_ board: BadgeBoard) -> some View {
        let found = BadgeCatalog.secrets.filter(board.has).sorted { (board.day($0) ?? "") < (board.day($1) ?? "") }
        // Deux points d'interrogation, jamais plus : on ne montre pas une grille vide.
        let hidden = BadgeCatalog.secrets.filter { !board.has($0) }.sorted { $0.finish < $1.finish }
        let columns = Array(repeating: GridItem(.flexible(), spacing: Space.s, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 3)
        return VStack(spacing: Space.xl) {
            LazyVGrid(columns: columns, spacing: Space.l) {
                ForEach(found) { BadgeCell(badge: $0, board: board) { opened = $0 } }
                ForEach(hidden.suffix(2)) { badge in
                    VStack(spacing: Space.s) {
                        ColumnBadge { BadgeView(badge: badge, width: $0, hidden: true) }
                        Text("À découvrir").font(.label).foregroundStyle(Theme.text)
                    }
                    .accessibilityHidden(true)
                }
            }
            if !hidden.isEmpty {
                VStack(spacing: Space.xs) {
                    Text("Encore \(hidden.count) à découvrir").font(.number).foregroundStyle(Theme.text)
                    Text("Pas d'indice. Ils arrivent\nquand on ne les cherche pas.").font(.detail).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, Space.s)
    }
}

// MARK: - La fiche

/// Un badge en grand, ce qu'il veut dire, et sa famille à parcourir.
struct BadgeSheet: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var badge: Badge

    init(badge: Badge) { _badge = State(initialValue: badge) }

    var body: some View {
        let board = store.badges()
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: Space.xl) {
                    HStack {
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.down").font(Theme.iconFont).foregroundStyle(Theme.text)
                                .frame(width: Theme.quietButtonHeight, height: Theme.quietButtonHeight)
                                .background(Theme.card2, in: Circle())
                        }
                        .buttonStyle(.coachPressable)
                        .accessibilityLabel("Fermer")
                    }
                    .padding(.horizontal, Theme.screenMargin)
                    Spacer(minLength: 0)
                    big(board).padding(.horizontal, Theme.screenMargin)
                    Spacer(minLength: 0)
                    if let id = badge.family { strip(BadgeCatalog.family(id), board) }
                }
                .padding(.vertical, Space.s)
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Theme.bg.ignoresSafeArea())
    }

    private func big(_ board: BadgeBoard) -> some View {
        let earned = board.has(badge), goal = BadgeText.goal(badge)
        return VStack(spacing: Space.xl) {
            BigBadge(badge: badge, board: board)
                .id(badge.id)
                .transition(.opacity)
            VStack(spacing: Space.m) {
                Text(badge.name).font(.screenTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                VStack(spacing: Space.xs) {
                    Text(earned ? badge.phrase : goal.text).font(.text).foregroundStyle(Theme.text)
                    if let note = goal.note { Text(note).font(.text).foregroundStyle(Theme.muted) }
                }
                if !earned, let left = badge.family.flatMap({ BadgeText.left(badge, value: board.value($0)) }) {
                    Text(left + ".").font(.strong).foregroundStyle(Theme.text)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel([BadgeText.spoken(badge, board), earned ? badge.phrase : goal.text, goal.note].compactMap { $0 }.joined(separator: ". "))
        .accessibilityIdentifier("fiche-badge")
    }

    private func strip(_ family: BadgeFamily, _ board: BadgeBoard) -> some View {
        VStack(spacing: Space.m) {
            HStack {
                Text(family.name).font(.number).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.s)
                Text("\(family.badges.filter(board.has).count) sur \(family.badges.count)")
                    .font(.detailStrong).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, Theme.screenMargin)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: Space.m) {
                        ForEach(family.badges) { item in
                            Button {
                                withAnimation(reduceMotion ? nil : .snappy) { badge = item; proxy.scrollTo(item.id, anchor: .center) }
                            } label: {
                                VStack(spacing: Space.m) {
                                    BoardBadge(badge: item, board: board, width: Theme.badgeRow, showsStub: false,
                                               showsShare: item == board.current(family))
                                    Circle().fill(item == badge ? Theme.text : .clear)
                                        .frame(width: Theme.pageDot, height: Theme.pageDot)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.coachPressable)
                            .id(item.id)
                            .accessibilityLabel(BadgeText.spoken(item, board))
                            .accessibilityAddTraits(item == badge ? .isSelected : [])
                            .accessibilityIdentifier("famille-\(item.id)")
                        }
                    }
                    .padding(.horizontal, Theme.screenMargin)
                    .padding(.vertical, Space.xs)
                }
                .onAppear { proxy.scrollTo(badge.id, anchor: .center) }
            }
        }
    }
}

/// Le badge en grand. À part : le reflet le redessine sans toucher au reste de la fiche.
private struct BigBadge: View {
    let badge: Badge
    let board: BadgeBoard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tilt = TiltReader()

    var body: some View {
        BoardBadge(badge: badge, board: board, width: Theme.badgeBig, showsUnit: true, reflection: tilt.value)
            // Le reflet suit la main seulement sur un Éclat gagné, et jamais avec « Réduire les animations ».
            .onAppear { if badge.finish == .shine, board.has(badge), !reduceMotion { tilt.start() } }
            .onDisappear { tilt.stop() }
    }
}

/// L'inclinaison de l'iPhone, pour le reflet d'un Éclat.
@MainActor @Observable
private final class TiltReader {
    private(set) var value = 0.0
    @ObservationIgnored private let motion = CMMotionManager()

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let roll = data?.attitude.roll else { return }
            MainActor.assumeIsolated { self?.value = max(-1, min(1, roll)) }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        value = 0
    }
}
