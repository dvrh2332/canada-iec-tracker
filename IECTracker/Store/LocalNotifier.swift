import Foundation
import UserNotifications

/// Notifications posted by the app itself, for updates this iPhone finds in its own checks.
/// (Alerts from the cloud monitor arrive through the ntfy app instead.)
enum LocalNotifier {
    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    @discardableResult
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Posts the alert if its type is switched on. Returns whether it was posted.
    @discardableResult
    static func post(_ event: IECEvent) async -> Bool {
        guard AlertSettings.isOn(event.kind) else { return false }
        let content = UNMutableNotificationContent()
        content.title = event.title
        content.body = event.message
        content.sound = .default
        content.userInfo = ["source": event.source.absoluteString]
        if event.kind.priority >= 5 { content.interruptionLevel = .timeSensitive }
        // The fingerprint as identifier means the same update can't stack up twice.
        let request = UNNotificationRequest(identifier: event.fingerprint, content: content, trigger: nil)
        do { try await UNUserNotificationCenter.current().add(request); return true } catch { return false }
    }

    static func postTest() async -> Bool {
        let content = UNMutableNotificationContent()
        content.title = "🇨🇦 Canada IEC Tracker test"
        content.body = "Notifications from this iPhone are working."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "test-\(Date().timeIntervalSince1970)", content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false))
        do { try await UNUserNotificationCenter.current().add(request); return true } catch { return false }
    }
}
