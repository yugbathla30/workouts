import Foundation
import UserNotifications

/// Reads when this install stops opening (free Apple ID installs last 7 days) from the app's
/// embedded provisioning profile, and schedules a reminder the day before.
/// Returns nil in the Simulator and for App Store builds, which have no such profile.
enum InstallExpiry {

    static let date: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let raw = try? Data(contentsOf: url),
              let text = String(data: raw, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>") else { return nil }
        let xml = String(text[start.lowerBound..<end.upperBound])
        guard let plistData = xml.data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        else { return nil }
        return plist["ExpirationDate"] as? Date
    }()

    /// Whole days left (0 = expires within 24 hours).
    static var daysLeft: Int? {
        guard let date else { return nil }
        return max(0, Int(date.timeIntervalSinceNow / 86_400))
    }

    static var shouldWarn: Bool { (daysLeft ?? .max) <= 2 }

    static var warningText: String {
        guard let date else { return "" }
        let when = date.formatted(.dateTime.weekday(.wide).hour().minute())
        return "This install stops opening \(when). Plug your iPhone into your Mac and press ⌘R in Xcode – your data stays."
    }

    private static let reminderID = "install-expiry-reminder"

    /// Reminder ~24 h before expiry (or 2 h before if that's already past). Safe to call on every launch.
    static func scheduleReminder() async {
        guard let date, date > Date() else { return }
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }

        var fire = date.addingTimeInterval(-24 * 3600)
        if fire <= Date() { fire = date.addingTimeInterval(-2 * 3600) }
        guard fire > Date() else { return }

        let content = UNMutableNotificationContent()
        content.title = "Workouts needs a refresh"
        content.body = "The app stops opening soon. Plug your iPhone into your Mac and press ⌘R in Xcode. Your data is safe."
        content.sound = .default

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        let request = UNNotificationRequest(identifier: reminderID, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        center.removePendingNotificationRequests(withIdentifiers: [reminderID])
        try? await center.add(request)
    }
}
