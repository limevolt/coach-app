// CurveStory.swift — ce qu'une courbe raconte (#285) : est-ce que ça monte, ce que ça veut dire, quoi faire ensuite.
// Règles de départ de l'issue ; une règle = un test (SportCurvesTests).
// - Dès 6 séances : valeur du milieu des 3 premières face aux 3 dernières, pour qu'une seule séance ne fausse rien.
// - Footing : un changement s'annonce à partir de 10 s par km ; le cœur, à partir de 3 battements, s'il est mesuré sur
//   au moins 2 séances de chaque côté.
// - Allure en mieux sans mesure du cœur : pas de félicitation, un footing couru trop fort va plus vite aussi.
// - Répétitions en plus avec moins de poids : pas « mieux ». Plus lourd : seulement si rien d'autre n'a baissé.
// - Défi : 3 % et 5 s au moins. Répétitions : 5 % et 5 au moins.
// - Moins bien : dit simplement, sans reproche et sans inventer la cause.
// - 3 semaines sans ce sport : on repart de zéro. Durées et courses mélangées : aucune conclusion sur la forme.
// - Douleur, fatigue ou repos conseillé : le coach ne pousse pas.

import Foundation

struct CurveStory: Equatable {
    enum Verdict: Equatable { case tooEarly, comeback, waiting, better, worse, easier, heavier, steady, plain }
    struct Side: Equatable { var value: String, label: String }
    struct Row: Equatable { var title: String, before: String, after: String }

    var verdict: Verdict
    var title: String
    var detail: String
    /// Séances faites sur les 6 qu'il faut ; nil : la courbe est là.
    var count: Int?
    var before: Side?
    var after: Side?
    /// Ce que le coach en dit ; nil : rien à dire.
    var coach: String?
    /// « Depuis 6 semaines » et ce qui a changé.
    var since: String?
    var rows: [Row] = []

    static let minimum = 6
    private static let group = 3
    private static let paceStep = 10.0
    private static let heartStep = 3.0
    private static let maxRows = 3

    static func make(_ curve: SportCurve, quiet: Bool = false, now: Date = .now) -> CurveStory {
        var story = judge(curve, now: now)
        if quiet, story.coach != nil { story.coach = "Écoute ton corps d'abord. La courbe peut attendre." }
        return story
    }

    private static func judge(_ curve: SportCurve, now: Date) -> CurveStory {
        let points = curve.points
        let noun = noun(curve)
        if now.timeIntervalSince(curve.lastActive) >= Double(SportCurve.breakDays) * 86_400 {
            return CurveStory(verdict: .waiting, title: "Ta courbe t'attend.",
                              detail: "Dernière séance le \(day(curve.lastActive)). Elle repart avec la prochaine.")
        }
        if curve.measure == .minutes || curve.measure == .anyPace {
            guard points.count > 1, let first = points.first, let last = points.last else {
                return CurveStory(verdict: .tooEarly, title: "C'est lancé.", detail: "Encore une séance, et ta courbe démarre.")
            }
            return CurveStory(verdict: .plain, title: plainTitle(curve),
                              detail: curve.measure == .minutes ? "La durée de chaque séance." : "L'allure de chaque sortie.",
                              before: Side(value: curve.label(first.value), label: day(first.date)),
                              after: Side(value: curve.label(last.value), label: day(last.date)))
        }
        guard points.count >= minimum else {
            let n = points.count
            return CurveStory(verdict: curve.isComeback ? .comeback : .tooEarly, title: curve.isComeback ? "Tu reprends." : "Encore un peu.",
                              detail: "\(n) \(noun.name)\(n > 1 ? "s" : "") sur \(minimum)\(curve.isComeback ? " depuis ta pause" : ""). À \(minimum), "
                                  + "je compare \(noun.feminine ? "tes premières et tes dernières" : "tes premiers et tes derniers").",
                              count: n)
        }
        let first = Array(points.prefix(group)), last = Array(points.suffix(group))
        let old = median(first.map(\.value)), new = median(last.map(\.value))
        var story = switch curve.measure {
        case .easyPace: pace(old: old, new: new, first: first, last: last, curve)
        case .wodTime: challenge(old: old, new: new)
        default: reps(old: old, new: new, points)
        }
        let ending = noun.feminine ? "ères" : "ers"
        story.before = Side(value: curve.label(old), label: "tes \(group) premi\(ending)")
        story.after = Side(value: curve.label(new), label: "tes \(group) derni\(ending)")
        if !story.rows.isEmpty, let start = points.first?.date, let end = points.last?.date {
            let weeks = Int((end.timeIntervalSince(start) / (7 * 86_400)).rounded())
            story.since = weeks > 1 ? "Depuis \(weeks) semaines" : "Depuis le \(day(start))"
        }
        return story
    }

    // MARK: Course

    private static func pace(old: Double, new: Double, first: [SportCurve.Point], last: [SportCurve.Point], _ curve: SportCurve) -> CurveStory {
        let gain = Int((old - new).rounded())
        let hearts = heart(first).flatMap { a in heart(last).map { (old: a, new: $0) } }
        let beat = hearts.map { $0.new - $0.old }
        let up = beat.map { $0 >= heartStep } ?? false, down = beat.map { $0 <= -heartStep } ?? false
        let keepEasy = "Garde tes footings faciles"
        var story: CurveStory
        if Double(gain) >= paceStep {
            let word = up ? "Mais ton cœur travaille plus. \(keepEasy) : tu dois pouvoir parler."
                : beat != nil ? "Et ton cœur ne monte pas. Bon signe pour ton endurance. \(keepEasy)."
                : "Si tu peux encore parler en courant, c'est bon signe. Sinon, ralentis."
            story = CurveStory(verdict: .better, title: "Tu vas plus vite.", detail: "\(gain) secondes de mieux par km, en footing.", coach: word)
        } else if Double(-gain) >= paceStep {
            let detail = "\(-gain) secondes de plus par km, en footing."
            if down {
                story = CurveStory(verdict: .easier, title: "Tu cours plus facile.", detail: detail,
                                   coach: "Ton cœur travaille moins. Un footing, c'est fait pour ça.")
            } else {
                story = CurveStory(verdict: .worse, title: "Un peu plus lent.", detail: detail,
                                   coach: up ? "Ton cœur monte aussi. Chaleur, côtes, fatigue : ça arrive. Vas-y doucement, on regarde les prochains."
                                       : "Ça arrive : chaleur, côtes, fatigue. \(keepEasy), on regarde les prochains.")
            }
        } else {
            let word = down ? "Même allure, et ton cœur travaille moins. Bon signe pour ton endurance."
                : up ? "Ton cœur travaille un peu plus. Ça arrive : chaleur, fatigue. \(keepEasy)."
                : "C'est du solide. L'endurance se construit comme ça. \(keepEasy)."
            story = CurveStory(verdict: .steady, title: "Tu tiens le rythme.", detail: "Autour de \(curve.label(new)), en footing.", coach: word)
        }
        if let hearts {
            story.rows = [Row(title: "Cœur en footing", before: "\(Int(hearts.old.rounded()))", after: "\(Int(hearts.new.rounded())) bpm")]
        }
        return story
    }

    private static func heart(_ points: [SportCurve.Point]) -> Double? {
        let known = points.compactMap(\.heart).filter(ProgressionModel.plausibleHR.contains)
        return known.count >= 2 ? median(known) : nil
    }

    // MARK: Renfo

    private static func challenge(old: Double, new: Double) -> CurveStory {
        let gain = old - new, step = max(5, old * 0.03), seconds = Int(abs(gain).rounded())
        if gain >= step {
            return CurveStory(verdict: .better, title: "Tu finis plus vite.", detail: "\(seconds) secondes de mieux au défi.",
                              coach: "Même défi, moins de temps. Garde des gestes propres.")
        }
        if -gain >= step {
            return CurveStory(verdict: .worse, title: "Un peu plus long.", detail: "\(seconds) secondes de plus au défi.",
                              coach: "Ça arrive : fatigue, grosse semaine. Des gestes propres d'abord, on regarde les prochains.")
        }
        return CurveStory(verdict: .steady, title: "Tu tiens ton défi.", detail: "Même temps, à quelques secondes près.",
                          coach: "C'est du solide. Des gestes propres d'abord, le temps suivra.")
    }

    private static func reps(old: Double, new: Double, _ points: [SportCurve.Point]) -> CurveStory {
        let gain = new - old, step = max(5, old * 0.05), n = Int(abs(gain).rounded())
        let changes = exercises(points)
        var story: CurveStory
        if gain >= step, changes.contains(where: \.isLighter) {
            // Plus de répétitions avec moins de poids : autre chose, pas forcément mieux.
            story = CurveStory(verdict: .steady, title: "Plus léger, plus de répétitions.", detail: "\(n) de plus par séance.",
                               coach: "C'est un autre travail. Quand c'est facile, remonte le poids.")
        } else if gain >= step {
            story = CurveStory(verdict: .better, title: "Tu fais plus de répétitions.", detail: "\(n) de plus par séance.",
                               coach: changes.contains(where: \.hasMoreSets) ? "Ton programme a grandi, et tu suis. Garde des gestes propres."
                                   : "Même séance, plus de travail. Garde des gestes propres.")
        } else if let heavier = changes.first(where: \.isHeavier), !changes.contains(where: \.isWorse) {
            // Plus lourd avec moins de répétitions : c'est un progrès, pas un recul.
            story = CurveStory(verdict: .heavier, title: "Tu portes plus lourd.", detail: "\(heavier.row.title) : \(heavier.weights).",
                               coach: "Plus lourd, donc parfois moins de répétitions : c'est normal.")
        } else if -gain >= step {
            story = CurveStory(verdict: .worse, title: "Un peu moins de répétitions.", detail: "\(n) de moins par séance.",
                               coach: "Ça arrive : exercices plus durs, fatigue. Des gestes propres d'abord, on regarde les prochaines.")
        } else {
            story = CurveStory(verdict: .steady, title: "Tu tiens le niveau.", detail: "Autour de \(Int(new.rounded())) répétitions par séance.",
                               coach: "C'est du solide. La régularité compte plus que le chiffre.")
        }
        story.rows = changes.prefix(maxRows).map(\.row)
        return story
    }

    private struct Change {
        var row: Row
        var isHeavier: Bool
        var isBetter: Bool
        var isLighter: Bool
        /// Moins de poids, ou moins de travail au même poids.
        var isWorse: Bool
        var hasMoreSets: Bool
        var weights: String
    }

    /// Chaque exercice, de sa première à sa dernière fois ; rien quand rien n'a changé.
    private static func exercises(_ points: [SportCurve.Point]) -> [Change] {
        struct Work: Equatable {
            var sets: Int, reps: Int, weight: Double?
            var text: String { "\(sets) × \(reps)" + (weight.map { " · \(Self.kg($0))" } ?? "") }
            static func kg(_ w: Double) -> String { w.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR"))) + " kg" }
        }
        func work(_ name: String, _ point: SportCurve.Point) -> Work? {
            let sets = point.sets.filter { $0.exercise == name && ($0.reps ?? 0) > 0 }
            guard !sets.isEmpty else { return nil }
            return Work(sets: sets.count, reps: Int(median(sets.map { Double($0.reps ?? 0) }).rounded()),
                        weight: sets.compactMap(\.weightKg).filter { $0 > 0 }.max())
        }
        var names: [String] = []
        for name in points.flatMap(\.sets).map(\.exercise) where !names.contains(name) { names.append(name) }
        let changes = names.compactMap { name -> Change? in
            guard let old = points.prefix(group).lazy.compactMap({ work(name, $0) }).first,
                  let new = points.suffix(group).reversed().lazy.compactMap({ work(name, $0) }).first, old != new else { return nil }
            let heavier = old.weight.flatMap { a in new.weight.map { $0 > a } } ?? false
            let lighter = old.weight.flatMap { a in new.weight.map { $0 < a } } ?? false
            return Change(row: Row(title: name, before: old.text, after: new.text), isHeavier: heavier,
                          isBetter: heavier || (old.weight == new.weight && new.sets * new.reps > old.sets * old.reps),
                          isLighter: lighter, isWorse: lighter || (old.weight == new.weight && new.sets * new.reps < old.sets * old.reps),
                          hasMoreSets: new.sets > old.sets,
                          weights: heavier ? "\(Work.kg(old.weight ?? 0)) → \(Work.kg(new.weight ?? 0))" : "")
        }
        return changes.filter(\.isBetter) + changes.filter { !$0.isBetter }
    }

    // MARK: Mots

    private static func noun(_ curve: SportCurve) -> (name: String, feminine: Bool) {
        switch curve.measure {
        case .easyPace: ("footing", false)
        case .wodTime: ("défi", false)
        default: ("séance", true)
        }
    }

    private static func plainTitle(_ curve: SportCurve) -> String {
        switch curve.sport {
        case .run: "Tes courses."
        case .stairs: "Tes escaliers."
        case .cross: "Ton martial cross."
        case .strength: "Ton renfo."
        }
    }

    private static func median(_ values: [Double]) -> Double { ProgressionModel.median(values) ?? 0 }
    private static func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }
}
