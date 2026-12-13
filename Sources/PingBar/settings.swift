import Foundation

enum SettingsKey {
    static let internetTarget = "internetTarget"
    static let dnsHostname = "dnsHostname"
    static let pingInterval = "pingInterval"
    static let showIconMode = "showIconMode"
    static let notificationsEnabled = "notificationsEnabled"
    static let outageAlertAfter = "outageAlertAfter"
    static let restoredAlertAfter = "restoredAlertAfter"
    static let latencyAlertsEnabled = "latencyAlertsEnabled"
    static let latencyAlertThreshold = "latencyAlertThreshold"
    static let lossAlertsEnabled = "lossAlertsEnabled"
    static let lossAlertThreshold = "lossAlertThreshold"
}

/// The knobs that decide when the connection counts as bad, and for how long before notifying.
struct AlertRules: Equatable, Sendable {
    static let defaultOutageAfter = 5.0
    static let defaultRestoredAfter = 10.0
    static let defaultLatencyThreshold = 500.0
    static let defaultLossThreshold = 20.0
    /// Loss is measured over this many recent samples, so it reflects the last half-minute or so.
    static let lossWindow = 20

    static let outageChoices: [Double] = [3, 5, 10, 20, 30, 60]
    static let restoredChoices: [Double] = [5, 10, 30, 60]
    static let latencyChoices: [Double] = [200, 300, 500, 1000]
    static let lossChoices: [Double] = [5, 10, 20, 50]

    /// How long a problem must last before notifying, in seconds.
    var outageAfter = defaultOutageAfter
    /// How long the connection must be clean before announcing it's back, in seconds.
    var restoredAfter = defaultRestoredAfter
    var latencyAlertsEnabled = false
    var latencyThreshold = defaultLatencyThreshold
    var lossAlertsEnabled = false
    var lossThreshold = defaultLossThreshold
}

struct AppSettings: Equatable, Sendable {
    static let defaultInternetTarget = "1.1.1.1"
    static let defaultDNSHostname = "google.com"
    static let defaultPingInterval = 1.0

    var internetTarget: String
    var dnsHostname: String
    var pingInterval: Double
    var showIconMode: Bool
    var notificationsEnabled: Bool
    var alertRules: AlertRules

    static func registerDefaults(_ defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            SettingsKey.internetTarget: defaultInternetTarget,
            SettingsKey.dnsHostname: defaultDNSHostname,
            SettingsKey.pingInterval: defaultPingInterval,
            SettingsKey.showIconMode: false,
            SettingsKey.notificationsEnabled: true,
            SettingsKey.outageAlertAfter: AlertRules.defaultOutageAfter,
            SettingsKey.restoredAlertAfter: AlertRules.defaultRestoredAfter,
            SettingsKey.latencyAlertsEnabled: false,
            SettingsKey.latencyAlertThreshold: AlertRules.defaultLatencyThreshold,
            SettingsKey.lossAlertsEnabled: false,
            SettingsKey.lossAlertThreshold: AlertRules.defaultLossThreshold,
        ])
    }

    static func sanitized(_ value: String?, fallback: String) -> String {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? fallback : trimmed
    }

    /// Accepts blank input (meaning "use the default"), hostnames, and IPv4/IPv6 literals.
    static func isValidHost(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 253 else { return false }
        return trimmed.unicodeScalars.allSatisfy { hostCharacters.contains($0) }
            && !trimmed.hasPrefix(".") && !trimmed.hasPrefix("-")
    }

    private static let hostCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-:_%"))

    static var current: AppSettings { load(from: .standard) }

    static func load(from defaults: UserDefaults) -> AppSettings {
        let rawInterval = defaults.double(forKey: SettingsKey.pingInterval)
        let interval = rawInterval.isFinite && rawInterval >= 1 ? rawInterval : defaultPingInterval
        return AppSettings(
            internetTarget: sanitized(defaults.string(forKey: SettingsKey.internetTarget), fallback: defaultInternetTarget),
            dnsHostname: sanitized(defaults.string(forKey: SettingsKey.dnsHostname), fallback: defaultDNSHostname),
            pingInterval: interval,
            showIconMode: defaults.bool(forKey: SettingsKey.showIconMode),
            notificationsEnabled: defaults.bool(forKey: SettingsKey.notificationsEnabled),
            alertRules: AlertRules(
                outageAfter: positive(defaults.double(forKey: SettingsKey.outageAlertAfter), or: AlertRules.defaultOutageAfter),
                restoredAfter: positive(defaults.double(forKey: SettingsKey.restoredAlertAfter), or: AlertRules.defaultRestoredAfter),
                latencyAlertsEnabled: defaults.bool(forKey: SettingsKey.latencyAlertsEnabled),
                latencyThreshold: positive(defaults.double(forKey: SettingsKey.latencyAlertThreshold), or: AlertRules.defaultLatencyThreshold),
                lossAlertsEnabled: defaults.bool(forKey: SettingsKey.lossAlertsEnabled),
                lossThreshold: positive(defaults.double(forKey: SettingsKey.lossAlertThreshold), or: AlertRules.defaultLossThreshold)
            )
        )
    }
}

private func positive(_ value: Double, or fallback: Double) -> Double {
    value.isFinite && value > 0 ? value : fallback
}
