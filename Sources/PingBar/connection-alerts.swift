import Foundation

/// What's wrong with the connection right now, from the most recent samples.
enum ConnectionProblem: Equatable, Sendable {
    /// The router answers but the internet target doesn't: the ISP or upstream is down.
    case internetDown
    /// The router itself isn't answering: Wi-Fi or the local network is the problem.
    case localNetworkDown
    /// Pings get through but slowly; carries the smoothed latency in ms.
    case highLatency(Double)
    /// Some pings are lost; carries the recent loss percentage.
    case packetLoss(Double)

    /// Nothing gets through, as opposed to getting through badly.
    var isOutage: Bool {
        switch self {
        case .internetDown, .localNetworkDown: return true
        case .highLatency, .packetLoss: return false
        }
    }

    var title: String {
        switch self {
        case .internetDown: return "Internet connection lost"
        case .localNetworkDown: return "Local network not responding"
        case .highLatency: return "Connection is slow"
        case .packetLoss: return "Connection is dropping packets"
        }
    }

    var body: String {
        switch self {
        case .internetDown:
            return "Your router responds, but the internet doesn't. The problem is likely with your ISP."
        case .localNetworkDown:
            return "Your router isn't responding. Check your Wi-Fi or cable."
        case .highLatency(let ms):
            return "Latency is \(formatLatency(ms)). Calls and video may stutter."
        case .packetLoss(let percent):
            return "\(Int(percent.rounded()))% of pings are being lost. Calls may freeze or drop."
        }
    }
}

/// Decides whether the latest measurements show a problem worth telling the user about.
/// Returns nil when the connection looks healthy.
///
/// Outages come first: a failed internet ping is always a problem. Slowness and loss only count
/// when the user opted into them, since PingBar is mainly for noticing a connection that's gone.
/// How long any of these must last before notifying is `AlertMonitor`'s job, not this function's.
func assessConnection(internet: MetricHistory, router: MetricHistory, rules: AlertRules) -> ConnectionProblem? {
    guard !internet.values.isEmpty else { return nil }

    if internet.latest == nil {
        // Some routers never answer pings, so only blame the router if it has answered before.
        let routerAnswers = router.values.contains { $0 != nil }
        return routerAnswers && router.latest == nil ? .localNetworkDown : .internetDown
    }

    if rules.lossAlertsEnabled {
        let loss = internet.lossPercentage(overLast: AlertRules.lossWindow)
        if loss >= rules.lossThreshold { return .packetLoss(loss) }
    }

    if rules.latencyAlertsEnabled, let ms = internet.smoothed, ms >= rules.latencyThreshold {
        return .highLatency(ms)
    }

    return nil
}

enum AlertEvent: Equatable, Sendable {
    case problemStarted(ConnectionProblem)
    case recovered(after: Duration)
}

/// Turns a stream of per-probe assessments into a few notifications: one when a problem has
/// persisted for `confirmAfter`, and one when the connection has been clean for `recoverAfter`.
/// Short blips in either direction are ignored, so a single lost ping never notifies.
/// If an alert for slowness or loss turns into a full outage, the outage is announced too.
struct AlertMonitor: Sendable {
    var confirmAfter: Duration = .seconds(AlertRules.defaultOutageAfter)
    var recoverAfter: Duration = .seconds(AlertRules.defaultRestoredAfter)

    private(set) var isAlerting = false
    private var alertedOutage = false
    private var problemSince: ContinuousClock.Instant?
    private var outageSince: ContinuousClock.Instant?
    private var healthySince: ContinuousClock.Instant?
    private var alertStarted: ContinuousClock.Instant?

    init(confirmAfter: Duration = .seconds(AlertRules.defaultOutageAfter),
         recoverAfter: Duration = .seconds(AlertRules.defaultRestoredAfter)) {
        self.confirmAfter = confirmAfter
        self.recoverAfter = recoverAfter
    }

    init(rules: AlertRules) {
        self.init(confirmAfter: .seconds(rules.outageAfter), recoverAfter: .seconds(rules.restoredAfter))
    }

    mutating func record(_ problem: ConnectionProblem?, at now: ContinuousClock.Instant) -> AlertEvent? {
        if let problem {
            healthySince = nil
            let since = problemSince ?? now
            problemSince = since
            outageSince = problem.isOutage ? (outageSince ?? now) : nil

            if !isAlerting {
                guard now - since >= confirmAfter else { return nil }
                isAlerting = true
                alertedOutage = problem.isOutage
                alertStarted = since
                return .problemStarted(problem)
            }
            if !alertedOutage, let outageSince, now - outageSince >= confirmAfter {
                alertedOutage = true
                return .problemStarted(problem)
            }
            return nil
        } else {
            problemSince = nil
            outageSince = nil
            guard isAlerting else { return nil }
            let since = healthySince ?? now
            healthySince = since
            guard now - since >= recoverAfter else { return nil }
            isAlerting = false
            alertedOutage = false
            healthySince = nil
            defer { alertStarted = nil }
            return .recovered(after: since - (alertStarted ?? since))
        }
    }

    /// Forget any streak in progress, e.g. after sleep or a network switch, where a burst of
    /// failures is expected and says nothing about connection quality.
    mutating func reset() {
        problemSince = nil
        outageSince = nil
        healthySince = nil
        if !isAlerting { alertStarted = nil }
    }
}
