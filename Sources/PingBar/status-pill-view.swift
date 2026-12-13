import AppKit

/// Draws the latency readout for the menu bar as an image.
///
/// The menu bar on recent macOS is drawn by a separate process from snapshots of the status item's
/// button, so it only shows the button's own title or image: custom subviews and layer animations
/// never appear. Hence an image, redrawn for each pulse step.
///
/// On a light menu bar it's white text on a rounded, colored pill, because colored text alone is hard
/// to read there. On a dark menu bar the colored text reads fine on its own, so it stays plain text.
/// The image is drawn on demand under the button's appearance, so it follows the menu bar's.
enum StatusPill {
    static let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    private static let pillHeight: CGFloat = 17
    private static let idleGray = NSColor(srgbRed: 0.43, green: 0.43, blue: 0.45, alpha: 1)

    /// Fits the widest readout ("999", "9.9s", "---") so the item doesn't jump around.
    static let size: NSSize = {
        let widest = ["999", "9.9s", "---"]
            .map { NSAttributedString(string: $0, attributes: [.font: font]).size().width }
            .max() ?? 0
        return NSSize(width: ceil(widest) + 12, height: 22)
    }()

    /// - opacity: how strongly the color shows, for pulsing; the white text itself never fades.
    static func image(text: String, color: NSColor, opacity: CGFloat = 1) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let textColor: NSColor

            if isDark {
                textColor = color.withAlphaComponent(opacity)
            } else {
                // secondaryLabelColor is translucent; use a solid gray so white text stays readable.
                let fill = color == .secondaryLabelColor ? idleGray : color
                let pill = NSRect(x: 0, y: (rect.height - pillHeight) / 2, width: rect.width, height: pillHeight)
                fill.withAlphaComponent(opacity).setFill()
                NSBezierPath(roundedRect: pill, xRadius: 4.5, yRadius: 4.5).fill()
                textColor = .white
            }

            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
            let textSize = NSAttributedString(string: text, attributes: attributes).size()
            let origin = NSPoint(x: (rect.width - textSize.width) / 2, y: (rect.height - textSize.height) / 2)
            (text as NSString).draw(at: origin, withAttributes: attributes)
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = text
        return image
    }

    static let pulsePeriod: TimeInterval = 1.4
    static let pulseMinimumOpacity: CGFloat = 0.15

    /// One pulse cycle: a breath of 1.4 seconds that fades down to 15%, eased at both ends so it
    /// swells rather than blinks. Takes seconds since the pulse began.
    static func pulseOpacity(at elapsed: TimeInterval) -> CGFloat {
        let phase = (1 - cos(elapsed / pulsePeriod * 2 * .pi)) / 2   // 0 → 1 → 0
        return 1 - (1 - pulseMinimumOpacity) * CGFloat(phase)
    }
}

/// Drives the pulse by asking for a new frame a few times per second, only while pulsing.
@MainActor
final class PulseDriver {
    private var timer: Timer?
    private var startedAt = Date()
    var onFrame: ((CGFloat) -> Void)?

    var isRunning: Bool { timer != nil }

    func start() {
        guard timer == nil else { return }
        startedAt = Date()
        let timer = Timer(timeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.onFrame?(StatusPill.pulseOpacity(at: Date().timeIntervalSince(self.startedAt)))
            }
        }
        // Keep pulsing while a menu or the popover is tracking events.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}
