import AppKit
import VBeepCore

enum MenuBarLampRenderer {
    static let iconSize = NSSize(width: 18, height: 18)
    static let trafficThreshold: Double = 0

    static func image(
        for sample: NetworkSample,
        phase: TimeInterval
    ) -> NSImage {
        let normalizedTraffic = trafficLevel(sample.totalBytesPerSecond)
        let pulse = pulseValue(
            phase: phase,
            bytesPerSecond: sample.totalBytesPerSecond
        )
        let hasVPNTraffic = sample.hasVPNTraffic(threshold: trafficThreshold)
        let trafficAmplitude = hasVPNTraffic ? max(normalizedTraffic, 0.18) : 0
        let pulseAmplitude = pulse * trafficAmplitude

        let image = NSImage(size: iconSize, flipped: false) { rect in
            let context = NSGraphicsContext.current?.cgContext

            switch sample.pathKind {
            case .vpn:
                drawVPNLamp(
                    in: rect,
                    context: context,
                    pulse: pulse,
                    pulseAmplitude: pulseAmplitude
                )
            case .direct:
                drawSolidLamp(in: rect, context: context, color: green)
            case .offline:
                drawSolidLamp(in: rect, context: context, color: offline)
            }

            return true
        }
        image.isTemplate = false
        return image
    }

    static func pulseValue(phase: TimeInterval, bytesPerSecond: Double) -> Double {
        guard bytesPerSecond > trafficThreshold else {
            return 0
        }

        let normalized = trafficLevel(bytesPerSecond)
        let pulsesPerSecond = 0.92 + normalized * 2.75
        return 0.5 + 0.5 * sin(phase * pulsesPerSecond * 2 * .pi)
    }

    private static let green = NSColor(
        srgbRed: 0.22,
        green: 0.91,
        blue: 0.36,
        alpha: 1
    )

    private static let purple = NSColor(
        srgbRed: 0.76,
        green: 0.36,
        blue: 0.98,
        alpha: 1
    )

    private static let offline = NSColor(
        srgbRed: 0.55,
        green: 0.56,
        blue: 0.60,
        alpha: 1
    )

    private static func drawVPNLamp(
        in rect: NSRect,
        context: CGContext?,
        pulse: Double,
        pulseAmplitude: Double
    ) {
        let amplitude = CGFloat(pulseAmplitude)

        // The base outer diameter is 14.4 px, while the green core is 7.2 px:
        // exactly 50% of the visual lamp diameter.
        let ringPathDiameter = 10.8 + 0.8 * amplitude
        let ringPathInset = (rect.width - ringPathDiameter) / 2
        let ringWidth = 3.6 + 1.1 * amplitude
        let ringAlpha = 0.62 + 0.38 * CGFloat(0.18 + 0.82 * pulse)
        let glowBlur = 1.8 + 4.4 * amplitude

        context?.saveGState()
        context?.setShadow(
            offset: .zero,
            blur: glowBlur,
            color: purple.withAlphaComponent(0.22 + 0.58 * amplitude).cgColor
        )
        purple.withAlphaComponent(ringAlpha).setStroke()
        let ring = NSBezierPath(
            ovalIn: rect.insetBy(dx: ringPathInset, dy: ringPathInset)
        )
        ring.lineWidth = ringWidth
        ring.stroke()
        context?.restoreGState()

        context?.saveGState()
        context?.setShadow(
            offset: .zero,
            blur: 1.8,
            color: green.withAlphaComponent(0.24).cgColor
        )
        green.setFill()
        NSBezierPath(ovalIn: rect.insetBy(dx: 5.4, dy: 5.4)).fill()
        context?.restoreGState()
    }

    private static func drawSolidLamp(
        in rect: NSRect,
        context: CGContext?,
        color: NSColor
    ) {
        context?.saveGState()
        context?.setShadow(
            offset: .zero,
            blur: 2.5,
            color: color.withAlphaComponent(0.30).cgColor
        )
        color.setFill()
        NSBezierPath(ovalIn: rect.insetBy(dx: 3.8, dy: 3.8)).fill()
        context?.restoreGState()

        color.setStroke()
        let border = NSBezierPath(ovalIn: rect.insetBy(dx: 3.0, dy: 3.0))
        border.lineWidth = 0.8
        border.stroke()
    }

    private static func trafficLevel(_ bytesPerSecond: Double) -> Double {
        guard bytesPerSecond > 0 else {
            return 0
        }

        let ceiling = 12_000_000.0
        return min(log1p(max(bytesPerSecond, 0)) / log1p(ceiling), 1)
    }
}
