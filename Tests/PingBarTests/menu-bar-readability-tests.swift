import AppKit
import Foundation
import Testing
@testable import PingBar

struct LightModeColorTests {
    private func srgb(_ color: NSColor, dark: Bool) -> (Int, Int, Int) {
        var result = (0, 0, 0)
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            let c = color.usingColorSpace(.sRGB)!
            result = (Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
        }
        return result
    }

    /// WCAG relative luminance contrast against a light-gray menu bar (#E8E8E8).
    private func contrastOnLightMenuBar(_ rgb: (Int, Int, Int)) -> Double {
        func channel(_ value: Int) -> Double {
            let c = Double(value) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * channel(rgb.0) + 0.7152 * channel(rgb.1) + 0.0722 * channel(rgb.2)
        return (0.807 + 0.05) / (luminance + 0.05)
    }

    @Test func lightModeStatusColorsAreReadable() {
        for color in [StatusColor.good, StatusColor.warning, StatusColor.bad] {
            #expect(contrastOnLightMenuBar(srgb(color, dark: false)) >= 3.9)
        }
        for ms in stride(from: 0.0, through: 250, by: 25) {
            #expect(contrastOnLightMenuBar(srgb(latencyGradientColor(ms), dark: false)) >= 3.9, "at \(ms) ms")
        }
    }

    @Test func gradientEndpointsMatchStatusColors() {
        #expect(srgb(latencyGradientColor(0), dark: false) == srgb(StatusColor.good, dark: false))
        #expect(srgb(latencyGradientColor(100), dark: false) == srgb(StatusColor.warning, dark: false))
        #expect(srgb(latencyGradientColor(500), dark: false) == srgb(StatusColor.bad, dark: false))
    }

    @Test func darkModeKeepsBrightColors() {
        #expect(srgb(StatusColor.good, dark: true) == (48, 209, 88))
        #expect(srgb(latencyGradientColor(0), dark: true) != srgb(latencyGradientColor(0), dark: false))
    }
}

struct StatusPillTests {
    @Test func pulseBreathesBetweenFullAndMinimum() {
        let period = StatusPill.pulsePeriod, minimum = StatusPill.pulseMinimumOpacity
        #expect(abs(StatusPill.pulseOpacity(at: 0) - 1) < 0.001)
        #expect(abs(StatusPill.pulseOpacity(at: period / 2) - minimum) < 0.001)
        #expect(abs(StatusPill.pulseOpacity(at: period) - 1) < 0.001)
        for step in 0...40 {
            let opacity = StatusPill.pulseOpacity(at: Double(step) * 0.07)
            #expect(opacity >= minimum - 0.001 && opacity <= 1 + 0.001)
        }
    }

    @Test func imageHasFixedSizeAndIsNotATemplate() {
        let short = StatusPill.image(text: "8", color: StatusColor.good)
        let long = StatusPill.image(text: "9.9s", color: StatusColor.bad, opacity: 0.4)
        #expect(short.size == long.size)
        #expect(!short.isTemplate)
        #expect(short.size.width > 20 && short.size.width < 60)
    }
}
