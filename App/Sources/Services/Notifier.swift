import Engine
import Foundation
import Model
import UserNotifications

/// Notifications, scheduled on the device. They name the company and nothing of what it wrote.
enum Notifier {
    private static let deadlinePrefix = "deadline-"

    /// Returns whether the person allows notifications.
    static func askForPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Replaces the scheduled deadline notifications with the ones the cases need now.
    static func schedule(_ notices: [DeadlineNotice]) async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(deadlinePrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        // The system keeps 64 at most, and the notices come soonest first.
        for notice in notices.prefix(50) {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Time is up for \(notice.companyName)")
            content.body = String(localized: "The period for your request is over. Open the app to look for an answer, and to send a reminder if there is none.")
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: notice.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(.init(identifier: deadlinePrefix + notice.caseID.uuidString, content: content, trigger: trigger))
        }
    }

    /// One notification for everything a check found.
    static func announce(_ cases: [PrivacyCase]) async {
        guard let first = cases.first else { return }
        let content = UNMutableNotificationContent()
        content.title = cases.count == 1 ? String(localized: "\(first.company.name) answered") : String(localized: "\(cases.count) companies answered")
        content.body = cases.count == 1 ? String(localized: "Tap to see what to do next.")
            : String(localized: "\(cases.map(\.company.name).formatted(.list(type: .and))). Tap to see all.")
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(.init(identifier: "replies", content: content, trigger: nil))
    }
}
