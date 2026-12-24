import AppKit
@preconcurrency import UserNotifications

/// Shows limit alerts as Mac notifications. Clicking one opens the dropdown.
@MainActor final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Alerts()
    static var isOn: Bool { UserDefaults.standard.object(forKey: "limitAlerts") == nil || UserDefaults.standard.bool(forKey: "limitAlerts") }
    var onClick: () -> Void = {}

    private var waiting: [String: Task<Void, Never>] = [:]
    private static func permission() async -> UNAuthorizationStatus { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }

    /// Asks macOS for permission. It shows its question only once; `denied` runs if the answer is or was no.
    func ask(denied: @escaping @MainActor () -> Void = {}) {
        UNUserNotificationCenter.current().delegate = self
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            if await Self.permission() == .denied { denied() }
        }
    }

    func show(_ alert: LimitAlert) {
        let content = UNMutableNotificationContent()
        content.title = alert.title; content.body = alert.body
        if let account = alert.account { content.subtitle = account }
        if alert.critical { content.sound = .default }
        let request = UNNotificationRequest(identifier: alert.id, content: content, trigger: nil)
        waiting[alert.id]?.cancel()
        waiting[alert.id] = Task {
            // The first alert can come while macOS is still asking for permission: wait for the answer, but not past the reset.
            while !Task.isCancelled, Date() < alert.until {
                switch await Self.permission() {
                case .notDetermined: try? await Task.sleep(for: .seconds(3))
                case .denied: return
                default: try? await UNUserNotificationCenter.current().add(request); return
                }
            }
        }
    }

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")")!)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { onClick() }
    }
}
