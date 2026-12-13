import Foundation
import Testing
@testable import PingBar

struct AlertMonitorTests {
    private let start = ContinuousClock.now
    private func at(_ seconds: Int) -> ContinuousClock.Instant { start + .seconds(seconds) }

    @Test func ignoresProblemsShorterThanConfirmWindow() {
        var monitor = AlertMonitor(confirmAfter: .seconds(10), recoverAfter: .seconds(30))
        for second in 0..<10 {
            #expect(monitor.record(.internetDown, at: at(second)) == nil)
        }
        #expect(monitor.record(nil, at: at(10)) == nil)
        #expect(!monitor.isAlerting)
    }

    @Test func alertsOnceWhenProblemPersists() {
        var monitor = AlertMonitor(confirmAfter: .seconds(10), recoverAfter: .seconds(30))
        #expect(monitor.record(.internetDown, at: at(0)) == nil)
        #expect(monitor.record(.internetDown, at: at(10)) == .problemStarted(.internetDown))
        #expect(monitor.record(.internetDown, at: at(11)) == nil)
        #expect(monitor.record(.localNetworkDown, at: at(20)) == nil)
        #expect(monitor.isAlerting)
    }

    @Test func recoversOnlyAfterSustainedHealth() {
        var monitor = AlertMonitor(confirmAfter: .seconds(10), recoverAfter: .seconds(30))
        _ = monitor.record(.packetLoss(20), at: at(0))
        _ = monitor.record(.packetLoss(20), at: at(10))

        #expect(monitor.record(nil, at: at(15)) == nil)
        // A relapse restarts the recovery clock without a second "problem" notification.
        #expect(monitor.record(.packetLoss(20), at: at(30)) == nil)
        #expect(monitor.record(nil, at: at(31)) == nil)
        #expect(monitor.record(nil, at: at(60)) == nil)
        #expect(monitor.record(nil, at: at(61)) == .recovered(after: .seconds(31)))
        #expect(!monitor.isAlerting)
    }

    @Test func resetClearsStreakButKeepsActiveAlert() {
        var monitor = AlertMonitor(confirmAfter: .seconds(10), recoverAfter: .seconds(30))
        _ = monitor.record(.internetDown, at: at(0))
        monitor.reset()
        #expect(monitor.record(.internetDown, at: at(9)) == nil)

        _ = monitor.record(.internetDown, at: at(19))
        #expect(monitor.isAlerting)
        monitor.reset()
        #expect(monitor.isAlerting)
        _ = monitor.record(nil, at: at(20))
        #expect(monitor.record(nil, at: at(50)) == .recovered(after: .seconds(11)))
    }
}

struct EscalationTests {
    private let start = ContinuousClock.now
    private func at(_ seconds: Int) -> ContinuousClock.Instant { start + .seconds(seconds) }

    @Test func outageAfterSlownessIsAnnouncedOnce() {
        var monitor = AlertMonitor(confirmAfter: .seconds(5), recoverAfter: .seconds(10))
        _ = monitor.record(.highLatency(600), at: at(0))
        #expect(monitor.record(.highLatency(600), at: at(5)) == .problemStarted(.highLatency(600)))
        #expect(monitor.record(.internetDown, at: at(6)) == nil)
        #expect(monitor.record(.internetDown, at: at(11)) == .problemStarted(.internetDown))
        #expect(monitor.record(.internetDown, at: at(20)) == nil)
        #expect(monitor.record(.localNetworkDown, at: at(21)) == nil)
    }

    @Test func briefOutageDuringSlownessIsNotAnnounced() {
        var monitor = AlertMonitor(confirmAfter: .seconds(5), recoverAfter: .seconds(10))
        _ = monitor.record(.highLatency(600), at: at(0))
        _ = monitor.record(.highLatency(600), at: at(5))
        #expect(monitor.record(.internetDown, at: at(6)) == nil)
        #expect(monitor.record(.highLatency(600), at: at(8)) == nil)
        #expect(monitor.record(.internetDown, at: at(9)) == nil)
        #expect(monitor.record(.internetDown, at: at(13)) == nil)
    }
}

struct AssessConnectionTests {
    private func history(_ samples: [Double?]) -> MetricHistory {
        var history = MetricHistory()
        samples.forEach { history.add($0) }
        return history
    }

    private let defaults = AlertRules()

    @Test func healthyOrUnmeasuredIsNotAProblem() {
        #expect(assessConnection(internet: history([]), router: history([]), rules: defaults) == nil)
        #expect(assessConnection(internet: history([20, 25]), router: history([2, 3]), rules: defaults) == nil)
    }

    @Test func failedInternetPingBlamesRouterOnlyWhenItStoppedAnswering() {
        let down = history([20, nil])
        #expect(assessConnection(internet: down, router: history([2, nil]), rules: defaults) == .localNetworkDown)
        #expect(assessConnection(internet: down, router: history([2, 3]), rules: defaults) == .internetDown)
        // A router that never answers pings, or no known router, mustn't be blamed.
        #expect(assessConnection(internet: down, router: history([nil, nil]), rules: defaults) == .internetDown)
        #expect(assessConnection(internet: down, router: history([]), rules: defaults) == .internetDown)
    }

    @Test func slownessAndLossAreIgnoredByDefault() {
        let awful = history([900, nil, 900, nil, 900])
        #expect(assessConnection(internet: awful, router: history([]), rules: defaults) == nil)
    }

    @Test func optInSlownessAndLossUseTheirThresholds() {
        var rules = AlertRules()
        rules.latencyAlertsEnabled = true
        rules.latencyThreshold = 300
        #expect(assessConnection(internet: history([310]), router: history([]), rules: rules) == .highLatency(310))
        #expect(assessConnection(internet: history([290]), router: history([]), rules: rules) == nil)

        rules.lossAlertsEnabled = true
        rules.lossThreshold = 20
        let lossy = history([20, 20, 20, nil, 20])
        #expect(assessConnection(internet: lossy, router: history([]), rules: rules) == .packetLoss(20))
        // Loss wins over slowness: it's the more disruptive of the two.
        #expect(assessConnection(internet: history([400, nil, 400, 400, 400]), router: history([]), rules: rules) == .packetLoss(20))
    }
}

struct RecentLossTests {
    @Test func measuresOnlyTheRequestedWindow() {
        var history = MetricHistory()
        for _ in 0..<10 { history.add(nil) }
        for _ in 0..<10 { history.add(20) }
        #expect(history.lossPercentage == 50)
        #expect(history.lossPercentage(overLast: 10) == 0)
        #expect(history.lossPercentage(overLast: 20) == 50)
        #expect(history.lossPercentage(overLast: 0) == 0)
        #expect(MetricHistory().lossPercentage(overLast: 5) == 0)
    }

    @Test func formatsDurations() {
        #expect(formatDuration(.seconds(1)) == "1 second")
        #expect(formatDuration(.seconds(45)) == "45 seconds")
        #expect(formatDuration(.seconds(90)) == "2 minutes")
        #expect(formatDuration(.seconds(3600)) == "1 hour")
        #expect(formatDuration(.seconds(5400)) == "1h 30m")
    }
}
