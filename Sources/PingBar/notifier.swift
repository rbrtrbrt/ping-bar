import AppKit
import Foundation
import UserNotifications

/// Posts connection alerts to Notification Center.
@MainActor
final class Notifier: NSObject {
    /// The alert currently shown, removed before posting the next so only one is ever in
    /// Notification Center. Each alert gets a fresh identifier: reusing one makes macOS silently
    /// update the existing entry instead of showing a new banner.
    private var currentIdentifier: String?

    /// UNUserNotificationCenter traps when the process isn't a proper .app bundle
    /// (e.g. `swift run` or the test runner), so only touch it from inside one.
    private static var isAppBundle: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    private let center: UNUserNotificationCenter? = Notifier.isAppBundle ? .current() : nil

    override init() {
        super.init()
        center?.delegate = self
        // Alerts from a previous run describe a connection state that's no longer current.
        center?.removeAllDeliveredNotifications()
    }

    func requestAuthorization() {
        center?.requestAuthorization(options: [.alert, .sound]) { _, error in
            if let error { NSLog("PingBar: notification authorization failed: \(error)") }
        }
    }

    func post(_ event: AlertEvent) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        switch event {
        case .problemStarted(let problem):
            content.title = problem.title
            content.body = problem.body
            content.sound = .default
        case .recovered(let duration):
            content.title = "Connection restored"
            content.body = "Back to normal after \(formatDuration(duration))."
        }
        content.threadIdentifier = "connection-status"
        if let currentIdentifier {
            center.removeDeliveredNotifications(withIdentifiers: [currentIdentifier])
        }
        let identifier = UUID().uuidString
        currentIdentifier = identifier
        center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil)) { error in
            if let error { NSLog("PingBar: couldn't post notification: \(error)") }
        }
    }

    /// What macOS currently lets PingBar do, for the hint in Settings.
    enum Permission { case allowed, notAsked, silenced, denied }

    static func permission() async -> Permission {
        guard isAppBundle else { return .allowed }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notAsked
        case .denied: return .denied
        default: return settings.alertStyle == .none ? .silenced : .allowed
        }
    }

    static func requestPermission() async {
        guard isAppBundle else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    /// Opens PingBar's page in System Settings → Notifications.
    static func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)")!
        NSWorkspace.shared.open(url)
    }
}

extension Notifier: UNUserNotificationCenterDelegate {
    /// The app counts as frontmost while its popover is open; show banners then too.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

func formatDuration(_ duration: Duration) -> String {
    let seconds = max(0, Int(duration.components.seconds))
    if seconds < 60 { return "\(seconds) second\(seconds == 1 ? "" : "s")" }
    let minutes = (seconds + 30) / 60
    if minutes < 60 { return "\(minutes) minute\(minutes == 1 ? "" : "s")" }
    let hours = minutes / 60, rest = minutes % 60
    return rest == 0 ? "\(hours) hour\(hours == 1 ? "" : "s")" : "\(hours)h \(rest)m"
}
