import AppKit
@preconcurrency import UserNotifications

/// Shows limit alerts and new versions as Mac notifications. Clicking one opens the dropdown.
@MainActor final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Alerts()
    static var isOn: Bool { UserDefaults.standard.object(forKey: "limitAlerts") == nil || UserDefaults.standard.bool(forKey: "limitAlerts") }
    var onClick: () -> Void = {}
    /// "Update" was chosen on the notification about a new version.
    var onUpdate: () -> Void = {}

    private var waiting: [String: Task<Void, Never>] = [:]
    private static func permission() async -> UNAuthorizationStatus { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }

    /// Answers clicks on notifications, also those from before the app was started.
    func listen() {
        guard Bundle.main.bundleIdentifier != nil else { return } // the bare program has no notifications
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([UNNotificationCategory(identifier: "update", actions: [UNNotificationAction(identifier: "update", title: "Update")], intentIdentifiers: [])])
    }

    /// Asks macOS for permission. It shows its question only once; `denied` runs if the answer is or was no.
    func ask(denied: @escaping @MainActor () -> Void = {}) {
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
        post(content, id: alert.id, until: alert.until)
    }

    /// Tells about a new version, with a button to install it.
    func show(_ release: Release) {
        let content = UNMutableNotificationContent()
        content.title = "Tokenotch \(release.version) is available"
        content.body = "Choose Update here or in Tokenotch. It takes a few seconds."
        content.categoryIdentifier = "update"
        ask() // does nothing if macOS asked before
        post(content, id: "update", until: Date().addingTimeInterval(3600))
    }

    private func post(_ content: UNNotificationContent, id: String, until: Date) {
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        waiting[id]?.cancel()
        waiting[id] = Task {
            // The first alert can come while macOS is still asking for permission: wait for the answer, but not past the reset.
            while !Task.isCancelled, Date() < until {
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
        let update = response.actionIdentifier == "update"
        await MainActor.run { onClick(); if update { onUpdate() } }
    }
}
