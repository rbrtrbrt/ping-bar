import SwiftUI
import ServiceManagement

struct SettingsView: View {
    var onClose: () -> Void = {}

    @AppStorage(SettingsKey.showIconMode) private var showIconMode = false
    @AppStorage(SettingsKey.notificationsEnabled) private var notificationsEnabled = true
    @AppStorage(SettingsKey.outageAlertAfter) private var outageAfter = AlertRules.defaultOutageAfter
    @AppStorage(SettingsKey.restoredAlertAfter) private var restoredAfter = AlertRules.defaultRestoredAfter
    @AppStorage(SettingsKey.latencyAlertsEnabled) private var latencyAlertsEnabled = false
    @AppStorage(SettingsKey.latencyAlertThreshold) private var latencyThreshold = AlertRules.defaultLatencyThreshold
    @AppStorage(SettingsKey.lossAlertsEnabled) private var lossAlertsEnabled = false
    @AppStorage(SettingsKey.lossAlertThreshold) private var lossThreshold = AlertRules.defaultLossThreshold
    @AppStorage(SettingsKey.pingInterval) private var pingInterval = AppSettings.defaultPingInterval
    @AppStorage(SettingsKey.internetTarget) private var internetTarget = AppSettings.defaultInternetTarget
    @AppStorage(SettingsKey.dnsHostname) private var dnsHostname = AppSettings.defaultDNSHostname
    @State private var permission: Notifier.Permission = .allowed
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError: String?
    @State private var internetTargetDraft = ""
    @State private var dnsHostnameDraft = ""

    private static let intervals: [Double] = [1, 2, 5, 10, 30, 60]

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Menu bar shows", selection: $showIconMode) {
                        Text("Latency").tag(false)
                        Text("Wi-Fi icon").tag(true)
                    }
                    .pickerStyle(.segmented)

                    Picker("Measure every", selection: $pingInterval) {
                        ForEach(Self.intervals, id: \.self) { seconds in
                            Text(seconds == 60 ? "1 minute" : seconds == 1 ? "1 second" : "\(Int(seconds)) seconds")
                                .tag(seconds)
                        }
                    }

                    Toggle("Launch at login", isOn: Binding(get: { launchAtLogin }, set: { setLaunchAtLogin($0) }))
                    if let launchError {
                        Text(launchError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                notificationsSection

                Section {
                    hostField("Internet target", text: $internetTargetDraft, placeholder: AppSettings.defaultInternetTarget)
                    hostField("DNS lookup", text: $dnsHostnameDraft, placeholder: AppSettings.defaultDNSHostname)
                } header: {
                    Text("Targets")
                } footer: {
                    Text("Leave a field empty to use its default. Changing a target clears its history.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)

            HStack {
                Button("Restore Defaults", action: restoreDefaults)
                    .disabled(isDefault)
                Spacer()
                if hasChanges {
                    Text("Unsaved changes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Save", action: saveTargets)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!hasChanges || !isValid)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: loadDrafts)
        .task { await refreshPermission() }
        // Coming back from System Settings re-checks, so the hint disappears once fixed.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refreshPermission() }
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle("Notify about connection problems", isOn: $notificationsEnabled)
            if notificationsEnabled && permission != .allowed {
                permissionHint
            }

            Group {
                Picker("Alert when down for", selection: $outageAfter) {
                    ForEach(AlertRules.outageChoices, id: \.self) { Text(Self.seconds($0)).tag($0) }
                }
                Picker("Announce recovery after", selection: $restoredAfter) {
                    ForEach(AlertRules.restoredChoices, id: \.self) { Text(Self.seconds($0)).tag($0) }
                }

                Toggle("Also alert on slow connections", isOn: $latencyAlertsEnabled)
                if latencyAlertsEnabled {
                    Picker("Slow means latency above", selection: $latencyThreshold) {
                        ForEach(AlertRules.latencyChoices, id: \.self) { Text(formatLatency($0)).tag($0) }
                    }
                }

                Toggle("Also alert on packet loss", isOn: $lossAlertsEnabled)
                if lossAlertsEnabled {
                    Picker("Alert when loss reaches", selection: $lossThreshold) {
                        ForEach(AlertRules.lossChoices, id: \.self) { Text("\(Int($0))%").tag($0) }
                    }
                }
            }
            .disabled(!notificationsEnabled)
        } header: {
            Text("Notifications")
        } footer: {
            Text("Measured against the internet target. Short blips are ignored: a problem must last for the time above before you're notified.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var permissionHint: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(permission == .silenced
                 ? "macOS delivers PingBar's alerts silently. Set the alert style to Banners to see them."
                 : permission == .notAsked
                    ? "PingBar hasn't been allowed to show notifications yet."
                    : "macOS is blocking PingBar's notifications.")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(permission == .notAsked ? "Allow…" : "Open Settings…") {
                if permission == .notAsked {
                    Task { await Notifier.requestPermission(); await refreshPermission() }
                } else {
                    Notifier.openSystemSettings()
                }
            }
        }
    }

    private func refreshPermission() async {
        permission = await Notifier.permission()
    }

    private static func seconds(_ value: Double) -> String {
        value >= 60 ? "\(Int(value / 60)) minute\(value == 60 ? "" : "s")" : "\(Int(value)) seconds"
    }

    private func hostField(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            TextField(title, text: text, prompt: Text(placeholder))
                .autocorrectionDisabled()
                .onSubmit { if hasChanges && isValid { saveTargets() } }
            if !AppSettings.isValidHost(text.wrappedValue) {
                Text("Enter a hostname or IP address.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var cleanedTarget: String {
        AppSettings.sanitized(internetTargetDraft, fallback: AppSettings.defaultInternetTarget)
    }

    private var cleanedHostname: String {
        AppSettings.sanitized(dnsHostnameDraft, fallback: AppSettings.defaultDNSHostname)
    }

    private var hasChanges: Bool {
        cleanedTarget != internetTarget || cleanedHostname != dnsHostname
    }

    private var isValid: Bool {
        AppSettings.isValidHost(internetTargetDraft) && AppSettings.isValidHost(dnsHostnameDraft)
    }

    private var isDefault: Bool {
        !showIconMode
            && notificationsEnabled
            && outageAfter == AlertRules.defaultOutageAfter
            && restoredAfter == AlertRules.defaultRestoredAfter
            && !latencyAlertsEnabled
            && latencyThreshold == AlertRules.defaultLatencyThreshold
            && !lossAlertsEnabled
            && lossThreshold == AlertRules.defaultLossThreshold
            && pingInterval == AppSettings.defaultPingInterval
            && cleanedTarget == AppSettings.defaultInternetTarget
            && cleanedHostname == AppSettings.defaultDNSHostname
            && internetTarget == AppSettings.defaultInternetTarget
            && dnsHostname == AppSettings.defaultDNSHostname
    }

    /// Shows defaults as placeholders rather than literal text, so the fields read as "using default".
    private func loadDrafts() {
        internetTargetDraft = internetTarget == AppSettings.defaultInternetTarget ? "" : internetTarget
        dnsHostnameDraft = dnsHostname == AppSettings.defaultDNSHostname ? "" : dnsHostname
    }

    private func saveTargets() {
        internetTarget = cleanedTarget
        dnsHostname = cleanedHostname
        loadDrafts()
        onClose()
    }

    private func restoreDefaults() {
        showIconMode = false
        notificationsEnabled = true
        outageAfter = AlertRules.defaultOutageAfter
        restoredAfter = AlertRules.defaultRestoredAfter
        latencyAlertsEnabled = false
        latencyThreshold = AlertRules.defaultLatencyThreshold
        lossAlertsEnabled = false
        lossThreshold = AlertRules.defaultLossThreshold
        pingInterval = AppSettings.defaultPingInterval
        internetTarget = AppSettings.defaultInternetTarget
        dnsHostname = AppSettings.defaultDNSHostname
        loadDrafts()
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = enabled
            launchError = nil
        } catch {
            launchError = "Couldn't update login item: \(error.localizedDescription)"
        }
    }
}
