import Cocoa

/// Status colors that stay readable on both a light and a dark menu bar.
///
/// The system green and orange are built for dark backgrounds; on a light menu bar they reach only
/// about 2:1 contrast. The light variants here are darker (about 4–5:1 on a light-gray menu bar)
/// while staying far apart in hue, so green, amber and red remain easy to tell apart.
enum StatusColor {
    static let good = dynamic(light: rgb(0x1A7F37), dark: rgb(0x30D158))
    static let warning = dynamic(light: rgb(0x9A6700), dark: rgb(0xFF9F0A))
    static let bad = dynamic(light: rgb(0xCF222E), dark: rgb(0xFF453A))

    /// Light-mode latency gradient stops: green at 0 ms, amber at 100 ms, red at 200 ms and above.
    fileprivate static let lightGradient = [rgb(0x1A7F37), rgb(0x9A6700), rgb(0xCF222E)]

    fileprivate static func rgb(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    fileprivate static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { isDark($0) ? dark : light }
    }

    fileprivate static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}

func formatLatency(_ ms: Double?) -> String {
    guard let ms, ms.isFinite, ms >= 0 else { return "---" }
    if ms >= 999.5 { return String(format: "%.1fs", ms / 1000) }
    return "\(Int(ms.rounded()))ms"
}

/// The menu bar readout: just the number of milliseconds, since the unit is obvious there.
/// Seconds keep their "s" so a 1.6-second ping can't be mistaken for 1.6 ms.
func formatMenuBarLatency(_ ms: Double?) -> String {
    guard let ms, ms.isFinite, ms >= 0 else { return "---" }
    if ms >= 999.5 { return String(format: "%.1fs", min(ms, 9_949) / 1000) }
    return "\(Int(ms.rounded()))"
}

/// Gray when empty, red when the last probe failed, otherwise green-to-red over 0–200 ms of smoothed latency.
func latencyColor(_ history: MetricHistory) -> NSColor {
    guard !history.values.isEmpty else { return .secondaryLabelColor }
    guard history.latest != nil, let ms = history.smoothed else { return StatusColor.bad }
    return latencyGradientColor(ms)
}

/// Green-to-red over 0–200 ms. Dark mode sweeps the hue at full brightness; light mode blends
/// between the darker `StatusColor` stops instead, because a bright yellow-green midpoint
/// is unreadable on a light menu bar.
func latencyGradientColor(_ ms: Double) -> NSColor {
    let ratio = min(1.0, max(0.0, ms / 200.0))
    let hue = (1.0 - ratio) * 0.33
    let stops = StatusColor.lightGradient
    let segment = ratio < 0.5 ? 0 : 1
    let light = stops[segment].blended(withFraction: ratio * 2 - Double(segment), of: stops[segment + 1]) ?? stops[segment]
    return NSColor(name: nil) { appearance in
        StatusColor.isDark(appearance)
            ? NSColor(hue: hue, saturation: 0.8, brightness: 0.9, alpha: 1.0)
            : light
    }
}

func signalColor(_ rssi: Int) -> NSColor {
    switch rssi {
    case (-50)...: return StatusColor.good
    case (-70)...: return StatusColor.warning
    default: return StatusColor.bad
    }
}

/// Signal-to-noise margin in dB: 25+ is solid, 15–24 usable, below that unreliable.
func snrColor(_ snr: Int) -> NSColor {
    switch snr {
    case 25...: return StatusColor.good
    case 15...: return StatusColor.warning
    default: return StatusColor.bad
    }
}

func lossColor(_ loss: Double) -> NSColor {
    switch loss {
    case ...0: return StatusColor.good
    case ..<5: return StatusColor.warning
    default: return StatusColor.bad
    }
}
