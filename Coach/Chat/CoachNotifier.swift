// CoachNotifier.swift — les rappels du coach (#286) : facultatifs, éteints au départ, un par jour au plus, et seulement une
// question. Tout reste sur l'iPhone. Le choix (`CoachReminders`) est fait de fonctions pures, testées.

import UIKit
import UserNotifications

/// Les trois rappels qu'on peut activer dans les Réglages.
enum CoachReminder: String, CaseIterable {
    case after = "rappel.apres", missed = "rappel.manquee", big = "rappel.grosse"

    var label: String {
        switch self {
        case .after: return "Après une séance"
        case .missed: return "Séance pas faite"
        case .big: return "Veille de grosse séance"
        }
    }
}

enum CoachReminders {
    struct Item: Equatable {
        var day: String
        var date: Date
        var kind: CoachReminder
        var text: String
    }

    static let horizonDays = 7

    /// Rappels des jours à venir. La phrase d'une séance passée ne dit jamais « tu l'as manquée » : elle a pu être faite
    /// sans que l'iPhone le sache encore. Rien après une douleur ou une fatigue (`needsRest`).
    /// `sentOn` : jour du dernier rappel parti tout de suite après une séance.
    static func upcoming(_ sessions: [PlannedSession], on: Set<CoachReminder>, isDone: (String) -> Bool, freedDays: Set<String> = [],
                         needsRest: Bool = false, sentOn: String? = nil, now: Date, calendar: Calendar = .current) -> [Item] {
        guard !needsRest else { return [] }
        let today = calendar.startOfDay(for: now)
        var byDay: [String: Item] = [:]
        func add(_ offset: Int, hour: Int, _ kind: CoachReminder, _ text: String) {
            guard on.contains(kind), let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), date > now else { return }
            let key = Day.key(day)
            guard key != sentOn, byDay[key] == nil else { return }
            byDay[key] = Item(day: key, date: date, kind: kind, text: text)
        }
        for offset in 0..<horizonDays {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let list = sessions.filter { $0.date == Day.key(day) && !isDone($0.id) && !$0.isGenerated && !freedDays.contains($0.date) }
            // La question sur la séance de la veille passe avant l'annonce du lendemain.
            if !list.isEmpty { add(offset + 1, hour: 10, .missed, "Et ta séance d'hier ? Dis-moi, j'ajuste la suite.") }
            if list.contains(where: { $0.isKey || $0.countsAsHard }) { add(offset - 1, hour: 19, .big, "Demain, grosse séance. On garde ?") }
        }
        return byDay.values.sorted { $0.date < $1.date }
    }

    /// « C'était comment ? » après une séance : jamais après une douleur ou une fatigue, et un seul rappel par jour.
    static func asksAfter(on: Set<CoachReminder>, sentOn: String?, scheduled: [String], needsRest: Bool, now: Date,
                          calendar: Calendar = .current) -> Bool {
        guard on.contains(.after), !needsRest, sentOn != Day.key(now) else { return false }
        return !firedToday(scheduled, now: now, calendar: calendar)
    }

    static func firedToday(_ scheduled: [String], now: Date, calendar: Calendar = .current) -> Bool {
        scheduled.contains { hasFired($0, by: now) && Double($0).map { calendar.isDate(Date(timeIntervalSince1970: $0), inSameDayAs: now) } ?? false }
    }

    static func stamp(_ date: Date) -> String { String(Int(date.timeIntervalSince1970)) }
    static func hasFired(_ stamp: String, by now: Date) -> Bool { Double(stamp).map { $0 <= now.timeIntervalSince1970 } ?? false }
}

@MainActor
final class CoachNotifier {
    static let shared = CoachNotifier()
    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard
    private static let prefix = "coach-rappel-"
    private static let sentKey = "rappel.dernier"
    /// Heures des rappels programmés (secondes), pour savoir si celui du jour est déjà parti.
    private static let scheduledKey = "rappel.heures"

    var active: Set<CoachReminder> { Set(CoachReminder.allCases.filter { defaults.bool(forKey: $0.rawValue) }) }

    /// Demande l'accord au premier rappel activé ; faux : refusé dans iOS.
    func authorize() async -> Bool { (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false }

    /// Reprogramme les jours à venir : à chaque ouverture, départ de l'app et séance reçue.
    func refresh(_ store: PlanStore, now: Date = .now) {
        guard !DemoMode.isOn else { return }
        let on = active, today = Day.key(now)
        // Un rappel déjà parti aujourd'hui compte : jamais deux le même jour.
        let sent = (defaults.stringArray(forKey: Self.scheduledKey) ?? []).filter { CoachReminders.hasFired($0, by: now) }.suffix(1)
        let sentToday = defaults.string(forKey: Self.sentKey) == today || CoachReminders.firedToday(Array(sent), now: now)
        let items = on.isEmpty ? [] : CoachReminders.upcoming(
            store.plan?.sessions ?? [], on: on, isDone: { id in
                store.isDone(id) || store.plan?.sessions.first { $0.id == id }.map { store.thread.knows(CoachNews.missedEvent($0)) } ?? false
            },
            freedDays: Set(store.activityChoices.daysOff.map(\.dayOff.date)), needsRest: store.coachStaysQuiet(now: now),
            sentOn: sentToday ? today : nil, now: now)
        // Un identifiant par jour : jamais deux rappels le même jour.
        center.removePendingNotificationRequests(withIdentifiers: (0...CoachReminders.horizonDays).compactMap {
            Calendar.current.date(byAdding: .day, value: $0, to: now).map { Self.prefix + Day.key($0) }
        })
        defaults.set(Array(sent) + items.map { CoachReminders.stamp($0.date) }, forKey: Self.scheduledKey)
        for item in items {
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)
            add(item.text, id: Self.prefix + item.day, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
        }
    }

    /// Une séance vient d'arriver de la montre, app fermée : « C'était comment ? », dans dix minutes. D'ici là, le
    /// ressenti donné sur la montre arrive et la question ne part pas.
    func sessionReceived(_ store: PlanStore, rated: Bool, now: Date = .now) {
        let today = Day.key(now), id = Self.prefix + "apres-" + today
        if rated {
            center.removePendingNotificationRequests(withIdentifiers: [id])
        } else if UIApplication.shared.applicationState != .active, !DemoMode.isOn,
                  CoachReminders.asksAfter(on: active, sentOn: defaults.string(forKey: Self.sentKey),
                                           scheduled: defaults.stringArray(forKey: Self.scheduledKey) ?? [],
                                           needsRest: store.coachStaysQuiet(now: now), now: now) {
            defaults.set(today, forKey: Self.sentKey)
            add("C'est dans la poche. C'était comment ?", id: id, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false))
        }
        refresh(store, now: now)
    }

    private func add(_ text: String, id: String, trigger: UNNotificationTrigger?) {
        let content = UNMutableNotificationContent()
        content.title = "Coach"
        content.body = text
        content.sound = .default
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
