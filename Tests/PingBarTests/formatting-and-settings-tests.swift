import Cocoa
import Foundation
import Testing
@testable import PingBar

struct FormattingTests {
    @Test func formatsLatenciesAndRejectsInvalidValues() {
        #expect(formatLatency(nil) == "---")
        #expect(formatLatency(.nan) == "---")
        #expect(formatLatency(.infinity) == "---")
        #expect(formatLatency(-1) == "---")
        #expect(formatLatency(0) == "0ms")
        #expect(formatLatency(12.4) == "12ms")
        #expect(formatLatency(12.5) == "13ms")
        #expect(formatLatency(999.4) == "999ms")
        #expect(formatLatency(999.6) == "1.0s")
        #expect(formatLatency(1550) == "1.6s")
    }

    @Test func menuBarLatencyDropsMilliseconds() {
        #expect(formatMenuBarLatency(nil) == "---")
        #expect(formatMenuBarLatency(.nan) == "---")
        #expect(formatMenuBarLatency(0) == "0")
        #expect(formatMenuBarLatency(12.5) == "13")
        #expect(formatMenuBarLatency(999.4) == "999")
        #expect(formatMenuBarLatency(999.6) == "1.0s")
        #expect(formatMenuBarLatency(1550) == "1.6s")
        // Capped so the readout never outgrows the fixed-width pill.
        #expect(formatMenuBarLatency(25_000) == "9.9s")
    }

    @Test func latencyColorDistinguishesEmptyFailedAndHealthy() {
        #expect(latencyColor(MetricHistory()) == .secondaryLabelColor)

        var failed = MetricHistory()
        failed.add(nil)
        #expect(latencyColor(failed) == StatusColor.bad)

        var healthy = MetricHistory()
        healthy.add(10)
        let color = latencyColor(healthy)
        #expect(color != .secondaryLabelColor && color != StatusColor.bad)
    }

    @Test func signalAndLossColorBoundaries() {
        #expect(signalColor(-50) == StatusColor.good)
        #expect(signalColor(-51) == StatusColor.warning)
        #expect(signalColor(-70) == StatusColor.warning)
        #expect(signalColor(-71) == StatusColor.bad)

        #expect(snrColor(25) == StatusColor.good)
        #expect(snrColor(24) == StatusColor.warning)
        #expect(snrColor(15) == StatusColor.warning)
        #expect(snrColor(14) == StatusColor.bad)

        #expect(lossColor(-1) == StatusColor.good)
        #expect(lossColor(0) == StatusColor.good)
        #expect(lossColor(0.1) == StatusColor.warning)
        #expect(lossColor(4.9) == StatusColor.warning)
        #expect(lossColor(5.0) == StatusColor.bad)
    }
}

struct AppSettingsTests {
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "com.elitan.pingbar.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (defaults, suite)
    }

    @Test func fallsBackToDefaultsWhenMissingOrBlank() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set("   \n ", forKey: SettingsKey.internetTarget)
        defaults.set("", forKey: SettingsKey.dnsHostname)
        defaults.set(0.0, forKey: SettingsKey.pingInterval)

        let loaded = AppSettings.load(from: defaults)
        #expect(loaded.internetTarget == AppSettings.defaultInternetTarget)
        #expect(loaded.dnsHostname == AppSettings.defaultDNSHostname)
        #expect(loaded.pingInterval == AppSettings.defaultPingInterval)
        #expect(loaded.showIconMode == false)
    }

    @Test func validatesHosts() {
        for valid in ["", "  ", "1.1.1.1", " example.com ", "my-host.local", "2606:4700:4700::1111", "fe80::1%en0"] {
            #expect(AppSettings.isValidHost(valid), "\(valid)")
        }
        for invalid in ["exa mple.com", "http://example.com", ".example.com", "-host", "example.com/path"] {
            #expect(!AppSettings.isValidHost(invalid), "\(invalid)")
        }
    }

    @Test func trimsWhitespaceAndClampsNonFiniteIntervals() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set("  8.8.8.8  ", forKey: SettingsKey.internetTarget)
        defaults.set(" example.com\n", forKey: SettingsKey.dnsHostname)
        defaults.set(Double.nan, forKey: SettingsKey.pingInterval)
        defaults.set(true, forKey: SettingsKey.showIconMode)

        var loaded = AppSettings.load(from: defaults)
        #expect(loaded.internetTarget == "8.8.8.8")
        #expect(loaded.dnsHostname == "example.com")
        #expect(loaded.pingInterval == 1.0)
        #expect(loaded.showIconMode == true)

        defaults.set(Double.infinity, forKey: SettingsKey.pingInterval)
        loaded = AppSettings.load(from: defaults)
        #expect(loaded.pingInterval == 1.0)

        defaults.set(5.0, forKey: SettingsKey.pingInterval)
        loaded = AppSettings.load(from: defaults)
        #expect(loaded.pingInterval == 5.0)
    }
}
