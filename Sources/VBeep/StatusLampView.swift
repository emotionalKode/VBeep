import AppKit
import QuartzCore
import VBeepCore

enum NetworkTrafficPolicy {
    static let trafficThreshold: Double = 3_000
}

final class StatusLampView: NSView {
    static let preferredSize = NSSize(width: 18, height: 18)
    var onClick: (() -> Void)?

    private enum LampMode: Equatable {
        case offline
        case direct
        case vpn
        case vpnUnstable
        case vpnUnavailable
    }

    private let coreLayer = CAShapeLayer()
    private let ringLayer = CAShapeLayer()
    private var mode: LampMode = .offline
    private var directTrafficBand: Int?
    private var tunnelTrafficBand: Int?

    override var intrinsicContentSize: NSSize {
        Self.preferredSize
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureLayers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureLayers()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseUp(with event: NSEvent) {
        onClick?()
    }

    override func rightMouseUp(with event: NSEvent) {
        onClick?()
    }

    override func layout() {
        super.layout()
        updateLayerGeometry()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor
            ?? NSScreen.main?.backingScaleFactor
            ?? 2
        layer?.contentsScale = scale
        coreLayer.contentsScale = scale
        ringLayer.contentsScale = scale
    }

    func update(with sample: NetworkSample) {
        let vpnIsUnavailable = sample.isVPNExitUnavailable
        let vpnIsUnstable = sample.isVPNExitUnstable
        let hasDirectTraffic = sample.hasDirectTraffic(
            threshold: NetworkTrafficPolicy.trafficThreshold
        )
        let hasTunnelTraffic = !vpnIsUnavailable
            && !vpnIsUnstable
            && sample.hasVPNTraffic(
                threshold: NetworkTrafficPolicy.trafficThreshold
            )
        let nextMode: LampMode
        if vpnIsUnavailable {
            nextMode = .vpnUnavailable
        } else if vpnIsUnstable {
            nextMode = .vpnUnstable
        } else {
            switch sample.pathKind {
            case .offline:
                nextMode = .offline
            case .direct:
                nextMode = .direct
            case .vpn, .proxy:
                nextMode = .vpn
            }
        }

        let nextDirectBand = hasDirectTraffic
            ? trafficBand(for: sample.directBytesPerSecond)
            : nil
        let nextTunnelBand = hasTunnelTraffic
            ? trafficBand(for: sample.vpnBytesPerSecond)
            : nil
        let modeChanged = nextMode != mode
        let directBandChanged = nextDirectBand != directTrafficBand
        let tunnelBandChanged = nextTunnelBand != tunnelTrafficBand
        mode = nextMode

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        applyStaticAppearance(for: nextMode)

        if hasDirectTraffic {
            if modeChanged || directBandChanged {
                applyDirectPulse(bytesPerSecond: sample.directBytesPerSecond)
            }
        } else {
            removeDirectPulse()
        }

        if hasTunnelTraffic {
            if modeChanged || tunnelBandChanged {
                applyTunnelPulse(bytesPerSecond: sample.vpnBytesPerSecond)
            }
        } else {
            removeTunnelPulse()
        }

        if nextMode == .vpnUnstable {
            if modeChanged {
                applyUnstableBlink()
            }
        } else {
            removeUnstableBlink()
        }

        directTrafficBand = nextDirectBand
        tunnelTrafficBand = nextTunnelBand
        CATransaction.commit()
    }

    private func configureLayers() {
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.addSublayer(ringLayer)
        layer?.addSublayer(coreLayer)

        ringLayer.fillColor = NSColor.clear.cgColor
        ringLayer.strokeColor = purple
        ringLayer.lineWidth = 3.6
        ringLayer.lineCap = .round
        ringLayer.shadowColor = purple
        ringLayer.shadowOffset = .zero
        ringLayer.shadowOpacity = 0.25
        ringLayer.shadowRadius = 1.8

        coreLayer.fillColor = green
        coreLayer.shadowColor = green
        coreLayer.shadowOffset = .zero
        coreLayer.shadowOpacity = 0.24
        coreLayer.shadowRadius = 1.8

        setAccessibilityElement(false)
        updateLayerGeometry()
    }

    private func updateLayerGeometry() {
        let bounds = self.bounds
        let side = min(bounds.width, bounds.height)
        let origin = CGPoint(
            x: (bounds.width - side) / 2,
            y: (bounds.height - side) / 2
        )
        let contentRect = CGRect(
            origin: origin,
            size: CGSize(width: side, height: side)
        )
        let ringRect = contentRect.insetBy(dx: 3.6, dy: 3.6)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shapeLayer in [coreLayer, ringLayer] {
            shapeLayer.frame = bounds
            shapeLayer.shadowPath = nil
        }
        ringLayer.path = CGPath(
            ellipseIn: ringRect,
            transform: nil
        )
        ringLayer.shadowPath = ringLayer.path
        coreLayer.path = corePath(
            in: contentRect,
            mode: mode
        )
        coreLayer.shadowPath = coreLayer.path
        CATransaction.commit()
    }

    private func applyStaticAppearance(for mode: LampMode) {
        ringLayer.opacity = 1
        ringLayer.transform = CATransform3DIdentity
        ringLayer.lineWidth = 3.6
        ringLayer.shadowOpacity = 0.25
        ringLayer.shadowRadius = 1.8
        ringLayer.isHidden = mode != .vpn
            && mode != .vpnUnstable
            && mode != .vpnUnavailable

        let ringColor = mode == .vpnUnavailable || mode == .vpnUnstable
            ? red
            : purple
        ringLayer.strokeColor = ringColor
        ringLayer.shadowColor = ringColor

        let coreColor: CGColor
        switch mode {
        case .offline:
            coreColor = offline
        case .direct, .vpn, .vpnUnstable, .vpnUnavailable:
            coreColor = green
        }
        coreLayer.isHidden = false
        coreLayer.opacity = 1
        coreLayer.transform = CATransform3DIdentity
        coreLayer.fillColor = coreColor
        coreLayer.shadowColor = coreColor
        coreLayer.shadowOpacity = 0.24
        coreLayer.shadowRadius = 1.8
        coreLayer.path = corePath(in: bounds, mode: mode)
        coreLayer.shadowPath = coreLayer.path
    }

    private func applyDirectPulse(bytesPerSecond: Double) {
        let normalized = trafficLevel(bytesPerSecond)
        let visibleTraffic = max(normalized, 0.18)
        let pulsesPerSecond = 0.75 + normalized * 1.65
        let duration = 0.5 / pulsesPerSecond

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1
        scale.toValue = 1 + 0.12 * visibleTraffic

        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = 0.67
        opacity.toValue = 1

        let shadowOpacity = CABasicAnimation(keyPath: "shadowOpacity")
        shadowOpacity.fromValue = 0.12
        shadowOpacity.toValue = 0.68

        let group = CAAnimationGroup()
        group.animations = [scale, opacity, shadowOpacity]
        group.duration = duration
        group.autoreverses = true
        group.repeatCount = .infinity
        group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        group.isRemovedOnCompletion = false
        coreLayer.add(group, forKey: "directPulse")
    }

    private func applyTunnelPulse(bytesPerSecond: Double) {
        let normalized = trafficLevel(bytesPerSecond)
        let visibleTraffic = max(normalized, 0.18)
        let pulsesPerSecond = 0.75 + normalized * 1.65
        let duration = 0.5 / pulsesPerSecond

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1
        scale.toValue = 1 + 0.12 * visibleTraffic

        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = 0.67
        opacity.toValue = 1

        let lineWidth = CABasicAnimation(keyPath: "lineWidth")
        lineWidth.fromValue = 3.6
        lineWidth.toValue = 3.6 + 1.0 * visibleTraffic

        let shadowOpacity = CABasicAnimation(keyPath: "shadowOpacity")
        shadowOpacity.fromValue = 0.12
        shadowOpacity.toValue = 0.68

        let group = CAAnimationGroup()
        group.animations = [scale, opacity, lineWidth, shadowOpacity]
        group.duration = duration
        group.autoreverses = true
        group.repeatCount = .infinity
        group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        group.isRemovedOnCompletion = false
        ringLayer.add(group, forKey: "tunnelPulse")
    }

    private func removeDirectPulse() {
        coreLayer.removeAnimation(forKey: "directPulse")
    }

    private func removeTunnelPulse() {
        ringLayer.removeAnimation(forKey: "tunnelPulse")
    }

    private func applyUnstableBlink() {
        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = 1
        opacity.toValue = 0.25
        opacity.duration = 0.6
        opacity.autoreverses = true
        opacity.repeatCount = .infinity
        opacity.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        opacity.isRemovedOnCompletion = false
        ringLayer.add(opacity, forKey: "unstableBlink")
    }

    private func removeUnstableBlink() {
        ringLayer.removeAnimation(forKey: "unstableBlink")
    }

    private func corePath(in rect: CGRect, mode: LampMode) -> CGPath {
        let inset: CGFloat
        switch mode {
        case .vpn, .vpnUnstable, .vpnUnavailable:
            inset = 5.4
        case .offline, .direct:
            inset = 3.8
        }
        return CGPath(
            ellipseIn: rect.insetBy(dx: inset, dy: inset),
            transform: nil
        )
    }

    private func trafficBand(for bytesPerSecond: Double) -> Int {
        min(Int(trafficLevel(bytesPerSecond) * 4), 3)
    }

    private func trafficLevel(_ bytesPerSecond: Double) -> Double {
        guard bytesPerSecond > 0 else {
            return 0
        }
        return min(
            log1p(bytesPerSecond) / log1p(12_000_000),
            1
        )
    }

    private let green = NSColor(
        srgbRed: 0.22,
        green: 0.91,
        blue: 0.36,
        alpha: 1
    ).cgColor

    private let purple = NSColor(
        srgbRed: 0.76,
        green: 0.36,
        blue: 0.98,
        alpha: 1
    ).cgColor

    private let red = NSColor(
        srgbRed: 0.95,
        green: 0.20,
        blue: 0.22,
        alpha: 1
    ).cgColor

    private let offline = NSColor(
        srgbRed: 0.55,
        green: 0.56,
        blue: 0.60,
        alpha: 1
    ).cgColor
}
