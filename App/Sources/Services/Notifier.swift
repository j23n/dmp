import Engine
import Foundation
import Model
import UserNotifications

/// Notifications, scheduled on the device. They name the company and nothing of what it wrote.
enum Notifier {
    private static let deadlinePrefix = "deadline-"

    static func askForPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// Replaces the scheduled deadline notifications with the ones the cases need now.
    static func schedule(_ notices: [DeadlineNotice]) async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(deadlinePrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        // The system keeps 64 at most, and the notices come soonest first.
        for notice in notices.prefix(50) {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "\(notice.companyName) is out of time")
            content.body = String(localized: "The deadline for your request has passed. Open the app to check for a reply and send a reminder.")
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: notice.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(.init(identifier: deadlinePrefix + notice.caseID.uuidString, content: content, trigger: trigger))
        }
    }

    static func announce(_ cases: [PrivacyCase]) async {
        for item in cases {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "New mail in your case with \(item.company.name)")
            content.sound = .default
            try? await UNUserNotificationCenter.current().add(.init(identifier: "reply-\(item.id.uuidString)", content: content, trigger: nil))
        }
    }
}
