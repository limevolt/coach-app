// FirstTalkView.swift — les questions du premier lancement (#289), une par écran : noir, puis mangue, puis noir.
// Le coach réagit à chaque réponse ; la barre du haut suit les six étapes.

import SwiftUI

struct FirstTalkView: View {
    @Bindable var talk: FirstTalk
    let cancel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var titleFocused: Bool
    @FocusState private var editsDistance: Bool
    @State private var distanceText = ""
    @State private var wave = true
    @State private var before = true

    private var question: FirstTalk.Question { talk.question }
    private var isDark: Bool { Self.isDark(question) }

    static func isDark(_ q: FirstTalk.Question) -> Bool {
        switch q {
        case .distance, .sports, .classDay, .equipment, .effort: false
        default: true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            top
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    Text(question.title).font(.screenTitle).foregroundStyle(Theme.ink(!isDark))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(question.title.replacingOccurrences(of: "\n", with: " "))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($titleFocused)
                    choices
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, Space.l)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .id(question)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
        }
        .padding(.horizontal, Theme.screenMargin)
        .padding(.top, Space.s)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(talk.answerTitle) { move { talk.answer() } }
                .buttonStyle(GiantButtonStyle())
                .disabled(!talk.canAnswer)
                .opacity(talk.canAnswer ? 1 : 0)
                .accessibilityHidden(!talk.canAnswer)
                .accessibilityIdentifier("suite-question")
                .padding(.horizontal, Theme.screenMargin)
                .padding(.vertical, Space.s)
                // Une longue liste s'efface sous le bouton, sans être tranchée.
                .background {
                    if talk.canAnswer {
                        let ground = isDark ? Theme.bg : Theme.accent
                        LinearGradient(stops: [.init(color: ground.opacity(0), location: 0), .init(color: ground, location: 0.3)],
                                       startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea(edges: .bottom)
                    }
                }
        }
        .background { background }
        // L'heure du système, blanche, se lirait mal sur la mangue.
        .statusBarHidden()
        .environment(\.onEffort, !isDark)
        .sensoryFeedback(.selection, trigger: question)
        .onChange(of: question) { old, _ in
            before = Self.isDark(old)
            wave = reduceMotion
            withAnimation(.easeInOut(duration: 0.55)) { wave = true }
            titleFocused = true
        }
    }

    private func move(_ change: () -> Void) {
        editsDistance = false
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.45)) { change() }
    }

    /// La couleur suivante monte du bouton, comme une vague.
    private var background: some View {
        GeometryReader { geometry in
            let size = max(geometry.size.width, geometry.size.height) * 2.6
            ZStack {
                before ? Theme.bg : Theme.accent
                Circle().fill(isDark ? Theme.bg : Theme.accent)
                    .frame(width: size, height: size)
                    .scaleEffect(wave ? 1 : 0.01)
                    .position(x: geometry.size.width / 2, y: geometry.size.height)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    // MARK: Haut

    private var top: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(spacing: Space.m) {
                QuestionPath(step: question.step, total: FirstTalk.Question.steps, dark: isDark)
                Text("\(Int(question.step))/\(FirstTalk.Question.steps)").font(.number).monospacedDigit().accessibilityHidden(true)
                Button(action: cancel) {
                    Image(systemName: "xmark").font(Theme.iconFont).frame(width: Theme.minTap, height: Theme.minTap).contentShape(Rectangle())
                }
                .buttonStyle(.coachPressable)
                .accessibilityLabel("Fermer")
            }
            HStack(spacing: Space.m) {
                CoachMark()
                Text(talk.says).font(.strong).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(.opacity)
                    .accessibilityLabel("Coach. \(talk.says)")
                if talk.canGoBack {
                    Button { move { talk.back() } } label: {
                        Image(systemName: "chevron.left").font(Theme.iconFont)
                            .frame(width: Theme.minTap, height: Theme.minTap).contentShape(Rectangle())
                    }
                    .buttonStyle(.coachPressable)
                    .accessibilityLabel("Question précédente")
                }
            }
        }
        .foregroundStyle(Theme.ink(!isDark))
    }

    // MARK: Choix

    @ViewBuilder private var choices: some View {
        switch question {
        case .goals:
            list(FirstTalk.Goal.allCases, title: \.title, isOn: { talk.goals.contains($0) }) { talk.toggle($0) }
        case .distance: distance
        case .relief: relief
        case .date:
            DatePicker("Jour de la course", selection: Binding(get: { talk.date ?? talk.draft.earliestEventDate }, set: { talk.date = $0 }),
                       in: talk.draft.earliestEventDate..., displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden().tint(Theme.accent)
                .environment(\.locale, Locale(identifier: "fr_FR"))
                // Le jour montré choisi l'est vraiment : le bouton l'écrit en toutes lettres.
                .onAppear { if talk.date == nil { talk.date = talk.draft.earliestEventDate } }
        case .sports: sports
        case .martial:
            list([ModuleVariant.solo, .group], title: { $0 == .solo ? "Seul, au sac" : "En cours" }, isOn: { talk.martial.contains($0) }) {
                if talk.martial.remove($0) == nil { talk.martial.insert($0) }
            }
        case .classDay: dayColumns(isOn: { talk.classDay == $0 }) { talk.classDay = $0 }
        case .stairs:
            list(FirstTalk.stairChoices, title: { $0 == FirstTalk.stairChoices.last ? "\($0) et plus" : "\($0) environ" },
                 isOn: { talk.staircase == $0 }) { talk.staircase = $0 }
        case .days:
            dayColumns(isOn: { talk.days.contains($0) }) { if talk.days.remove($0) == nil { talk.days.insert($0) } }
        case .equipment:
            VStack(spacing: Space.s) {
                option("Rien du tout", isOn: talk.nothingAtHome) { talk.chooseNothing() }
                ForEach(talk.shownEquipment, id: \.self) { item in
                    option(item.label, isOn: talk.equipment.contains(item)) { talk.toggle(item) }
                }
                option("Une salle de sport", isOn: talk.hasGym) { talk.toggleGym() }
            }
        case .zones:
            ChipFlow {
                ForEach(BodyZone.allCases, id: \.self) { zone in
                    let isOn = talk.zones.contains(zone)
                    Button { if talk.zones.remove(zone) == nil { talk.zones.insert(zone) } } label: {
                        Text(zone.label).font(.number)
                            .foregroundStyle(isOn ? Theme.onAccent : Theme.text)
                            .padding(.horizontal, Space.l)
                            .frame(minHeight: Theme.primaryButtonHeight)
                            .background(isOn ? Theme.accent : Theme.card, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.coachPressable)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        case .effort:
            list(FirstTalk.Effort.allCases, title: \.title, isOn: { talk.effort == $0 }) { talk.effort = $0 }
        }
    }

    private func list<T: Hashable>(_ items: [T], title: @escaping (T) -> String, isOn: @escaping (T) -> Bool,
                                   choose: @escaping (T) -> Void) -> some View {
        VStack(spacing: Space.s) {
            ForEach(items, id: \.self) { item in option(title(item), isOn: isOn(item)) { choose(item) } }
        }
    }

    private func option(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy(duration: 0.2)) { action() } } label: {
            HStack(spacing: Space.m) {
                Text(title).font(.cardTitle).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                if isOn { Image(systemName: "checkmark").font(Theme.playIcon) }
            }
            .choiceStyle(isOn: isOn, dark: isDark)
        }
        .buttonStyle(.coachPressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var sports: some View {
        let columns = typeSize.isAccessibilitySize ? 1 : 2
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s), count: columns), spacing: Space.s) {
            ForEach([Sport.run, .stairs, .cross, .strength], id: \.self) { sport in
                let isOn = talk.sports.contains(sport)
                Button { withAnimation(.snappy(duration: 0.2)) { talk.toggle(sport) } } label: {
                    let large = typeSize.isAccessibilitySize
                    let layout = large ? AnyLayout(HStackLayout(spacing: Space.l)) : AnyLayout(VStackLayout(spacing: Space.l))
                    layout {
                        SportSymbol(sport, size: Theme.talkSymbol, scales: false)
                        Text(sport.choiceTitle).font(.cardTitle).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: large ? Theme.guidedTouch : Theme.talkSportTile, alignment: large ? .leading : .center)
                    .choiceStyle(isOn: isOn, dark: isDark)
                }
                .buttonStyle(.coachPressable)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    /// Sept colonnes : un jour choisi grandit. En très grand texte, une liste.
    @ViewBuilder private func dayColumns(isOn: @escaping (Int) -> Bool, choose: @escaping (Int) -> Void) -> some View {
        if typeSize.isAccessibilitySize {
            list(Array(1...7), title: { TrainingDays.names[$0 - 1].capitalized }, isOn: isOn, choose: choose)
        } else {
            HStack(alignment: .bottom, spacing: Space.xs) {
                ForEach(1...7, id: \.self) { day in
                    let on = isOn(day)
                    Button { withAnimation(reduceMotion ? nil : .bouncy(duration: 0.35)) { choose(day) } } label: {
                        Text(DayGrid.short[day - 1]).font(.number).fixedSize()
                            .foregroundStyle(ChoiceStyle.ink(isOn: on, dark: isDark))
                            .padding(.bottom, Space.l)
                            .frame(maxWidth: .infinity, minHeight: on ? Theme.talkDayOn : Theme.talkDayOff, alignment: .bottom)
                            .background(ChoiceStyle.fill(isOn: on, dark: isDark), in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.coachPressable)
                    .accessibilityLabel(TrainingDays.names[day - 1])
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .frame(height: Theme.talkDayOn, alignment: .bottom)
        }
    }

    // MARK: Course

    private var distance: some View {
        VStack(spacing: Space.xl) {
            VStack(spacing: Space.xs) {
                TextField("10", text: $distanceText)
                    .font(.guidedCountdown).minimumScaleFactor(0.4).multilineTextAlignment(.center).monospacedDigit()
                    .keyboardType(.decimalPad).focused($editsDistance)
                    .accessibilityLabel("Distance en kilomètres")
                    .onAppear { distanceText = Self.number(talk.km) }
                    .onChange(of: distanceText) { _, text in
                        guard editsDistance else { return }
                        talk.km = FirstTalk.typedKm(text)
                    }
                    .onChange(of: editsDistance) { _, edits in if !edits { distanceText = Self.number(talk.km) } }
                    .onChange(of: talk.km) { _, km in if !editsDistance { distanceText = Self.number(km) } }
                Text("kilomètres").font(.cardTitle).accessibilityHidden(true)
            }
            HStack(spacing: Space.m) {
                step("minus", "Un kilomètre de moins", by: -1)
                KmRuler(km: Binding(get: { talk.km }, set: { set($0) }))
                step("plus", "Un kilomètre de plus", by: 1)
            }
            ChipFlow {
                ForEach([("5", 5.0), ("10", 10), ("20", 20), ("Semi", 21.1), ("Marathon", 42.2)], id: \.0) { title, km in
                    Button { set(km) } label: {
                        Text(title).font(.strong).foregroundStyle(ChoiceStyle.ink(isOn: talk.km == km, dark: false))
                            .padding(.horizontal, Space.l).frame(minHeight: Theme.quietButtonHeight)
                            .background(ChoiceStyle.fill(isOn: talk.km == km, dark: false), in: Capsule())
                    }
                    .buttonStyle(.coachPressable)
                    .accessibilityAddTraits(talk.km == km ? .isSelected : [])
                }
            }
        }
        .foregroundStyle(Theme.onAccent)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { editsDistance = false }
            }
        }
    }

    private static func number(_ km: Double) -> String {
        km.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(Locale(identifier: "fr_FR")))
    }

    private func set(_ km: Double) {
        editsDistance = false
        talk.km = min(max((km * 10).rounded() / 10, FirstTalk.kmRange.lowerBound), FirstTalk.kmRange.upperBound)
        distanceText = Self.number(talk.km)
    }

    private func step(_ symbol: String, _ label: String, by delta: Double) -> some View {
        Button { set(talk.km + delta) } label: {
            Image(systemName: symbol).font(Theme.guidedControlIcon)
                .frame(width: Theme.primaryButtonHeight, height: Theme.primaryButtonHeight)
                .overlay(Circle().strokeBorder(Theme.onAccent, lineWidth: Theme.selectionStroke))
                .contentShape(Circle())
        }
        .buttonStyle(.coachPressable)
        .accessibilityLabel(label)
    }

    private var relief: some View {
        VStack(spacing: Space.s) {
            ForEach(ReliefQuestion.choices, id: \.terrain) { choice in
                option(choice.title, isOn: talk.terrain == choice.terrain) { talk.terrain = choice.terrain }
            }
            Toggle("Il y a des marches", isOn: Binding(get: { talk.raceSteps != nil },
                                                      set: { talk.raceSteps = $0 ? GoalProfile.stairsFromSteps : nil }))
                .toggleStyle(.coach).padding(.top, Space.m)
            if talk.raceSteps != nil {
                ChipFlow {
                    ForEach(GoalProfile.stepChoices, id: \.self) { n in
                        SelectChip(title: ReliefQuestion.label(n), isOn: talk.raceSteps == n) { talk.raceSteps = n }
                    }
                }
            }
        }
    }
}

// MARK: - Morceaux

/// Couleurs d'un grand choix, sur fond noir ou mangue.
private enum ChoiceStyle {
    static func fill(isOn: Bool, dark: Bool) -> Color { isOn ? (dark ? Theme.accent : Theme.onAccent) : (dark ? Theme.card : Theme.accentShade) }
    static func ink(isOn: Bool, dark: Bool) -> Color { isOn ? (dark ? Theme.onAccent : Theme.text) : (dark ? Theme.text : Theme.onAccent) }
}

private extension View {
    func choiceStyle(isOn: Bool, dark: Bool) -> some View {
        self.foregroundStyle(ChoiceStyle.ink(isOn: isOn, dark: dark))
            .padding(.horizontal, Space.l).padding(.vertical, Space.s)
            .frame(minHeight: Theme.guidedTouch)
            .background(ChoiceStyle.fill(isOn: isOn, dark: dark), in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// Le chemin des questions : une vague, et une bille qui avance.
private struct QuestionPath: View {
    let step: Double
    let total: Int
    let dark: Bool

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width - Theme.raceDot
            let share = (step - 1) / Double(total - 1)
            ZStack(alignment: .topLeading) {
                WavePath(bumps: total - 1).stroke(Theme.ink(!dark).opacity(0.28), style: .init(lineWidth: Theme.raceTrack, lineCap: .round))
                WavePath(bumps: total - 1).trim(from: 0, to: share)
                    .stroke(Theme.ink(!dark), style: .init(lineWidth: Theme.raceTrack, lineCap: .round))
                Circle().fill(Theme.text)
                    .overlay(Circle().strokeBorder(dark ? Theme.accent : Theme.onAccent, lineWidth: Theme.pathDotStroke))
                    .frame(width: Theme.raceDot, height: Theme.raceDot)
                    .position(x: width * share, y: WavePath.y(share * Double(total - 1), in: geometry.size.height))
            }
            .padding(.horizontal, Theme.raceDot / 2)
        }
        .frame(height: Theme.raceDot * 1.5)
        .accessibilityElement()
        .accessibilityLabel("Question \(Int(step)) sur \(total)")
    }
}

private struct WavePath: Shape {
    let bumps: Int

    static func y(_ t: Double, in height: CGFloat) -> CGFloat { height * (0.5 + 0.28 * cos(t * .pi)) }

    func path(in rect: CGRect) -> Path {
        Path { p in
            let points = bumps * 12
            for i in 0...points {
                let t = Double(i) / 12
                let point = CGPoint(x: rect.width * t / Double(bumps), y: Self.y(t, in: rect.height))
                if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
        }
    }
}

/// Règle à glisser : un trait par kilomètre.
private struct KmRuler: View {
    @Binding var km: Double
    @State private var start: Double?
    private static let gap: CGFloat = Space.l

    var body: some View {
        Canvas { context, size in
            let middle = size.width / 2
            for k in max(0, Int(km) - 20)...(Int(km) + 20) {
                let x = middle + (Double(k) - km) * Self.gap
                let height = size.height * (k % 5 == 0 ? 0.7 : 0.4)
                context.fill(Path(roundedRect: CGRect(x: x - 1.5, y: 0, width: 3, height: height), cornerSize: CGSize(width: 1.5, height: 1.5)), with: .color(Theme.onAccent))
            }
            context.fill(Path(roundedRect: CGRect(x: middle - 3, y: 0, width: 6, height: size.height), cornerSize: CGSize(width: 3, height: 3)), with: .color(Theme.text))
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
