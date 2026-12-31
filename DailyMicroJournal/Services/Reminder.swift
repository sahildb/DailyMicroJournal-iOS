import Foundation
import UserNotifications

/// The daily reminder, as local notifications.
///
/// It stays quiet on a day that already has a moment. A notification cannot check that for itself
/// when it fires, so one is booked for each coming day, and all are booked again whenever the
/// journal or the setting changes and whenever the app is opened.
enum Reminder {
    private static let prefix = "daily-reminder."
    /// iOS keeps at most 64 pending notifications.
    private static let daysAhead = 60

    /// The first time later than `after` that the clock shows `minutes` past midnight.
    static func next(after: Date, minutes: Int, calendar: Calendar) -> Date {
        let time = DateComponents(hour: minutes / 60, minute: minutes % 60)
        return calendar.nextDate(after: after, matching: time, matchingPolicy: .nextTime)!
    }

    /// The coming reminder times, leaving out the days in `skipping`.
    static func upcoming(after: Date, minutes: Int, skipping: Set<Day>, count: Int = daysAhead,
                         calendar: Calendar) -> [Date] {
        var result: [Date] = []
        var last = after
        // Bounded, in case every day ahead is written already.
        for _ in 0..<(count + skipping.count) where result.count < count {
            last = next(after: last, minutes: minutes, calendar: calendar)
            if !skipping.contains(Day(last, timeZone: calendar.timeZone)) { result.append(last) }
        }
        return result
    }

    @MainActor private static var pendingWork: Task<Void, Never>?

    /// Books the reminders afresh, or removes them all when `on` is false.
    @MainActor
    static func refresh(on: Bool, minutes: Int, momentDays: Set<Day>) {
        let earlier = pendingWork
        pendingWork = Task {
            // One at a time, or two runs could undo each other.
            await earlier?.value
            await book(on: on, minutes: minutes, momentDays: momentDays)
        }
    }

    private static func book(on: Bool, minutes: Int, momentDays: Set<Day>) async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard on else { return }

        let content = UNMutableNotificationContent()
        content.title = "One day. One moment."
        content.body = "Take a minute to save today's memory."
        content.sound = .default

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        for date in upcoming(after: Date(), minutes: minutes, skipping: momentDays, calendar: calendar) {
            var when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            // Read as this calendar's, whatever calendar the phone uses.
            when.calendar = Calendar(identifier: .gregorian)
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            let id = prefix + String(Day(date).epoch)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    /// Asks once; afterwards answers with what the person decided.
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }
}

/// Lets the reminder pop up even while the app is open.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
