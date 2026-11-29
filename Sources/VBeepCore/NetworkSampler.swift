import Foundation

public final class NetworkSampler {
    private var cachedRoutes = RoutingTable()
    private var routeRefreshDate = Date.distantPast
    private var proxyConfigurations: [ProxyConfiguration] = []
    private var proxyRefreshDate = Date.distantPast
    private var physicalLinkCache: [String: (checkedAt: Date, reading: PhysicalLinkReading?)] = [:]
    private var previousDate: Date?
    private var previousCounters: [String: (received: UInt64, sent: UInt64)] = [:]
    private let attributedTrafficReader = NettopTrafficReader()
    private var attributedNonVPNSpeed: Double?
    private var attributedTrafficRefreshDate = Date.distantPast
    private let routeRefreshInterval: TimeInterval
    private let physicalLinkRefreshInterval: TimeInterval
    private let attributedTrafficRefreshInterval: TimeInterval
    private let proxyRefreshInterval: TimeInterval

    public init(
        routeRefreshInterval: TimeInterval = 5,
        physicalLinkRefreshInterval: TimeInterval = 3,
        attributedTrafficRefreshInterval: TimeInterval = 5,
        proxyRefreshInterval: TimeInterval = 5
    ) {
        self.routeRefreshInterval = routeRefreshInterval
        self.physicalLinkRefreshInterval = physicalLinkRefreshInterval
        self.attributedTrafficRefreshInterval = attributedTrafficRefreshInterval
        self.proxyRefreshInterval = proxyRefreshInterval
    }

    public func sample(
        settings: DetectionSettings,
        at date: Date = Date()
    ) -> NetworkSample {
        let interfaces = InterfaceReader.read()
        let interfaceNames = Set(interfaces.map(\.name))

        if routeRefreshDate == .distantPast
            || date.timeIntervalSince(routeRefreshDate) >= routeRefreshInterval {
            cachedRoutes = RouteTableReader.read(knownInterfaces: interfaceNames)
            routeRefreshDate = date
        }

        if proxyRefreshDate == .distantPast
            || date.timeIntervalSince(proxyRefreshDate) >= proxyRefreshInterval {
            proxyConfigurations = SystemProxyReader.read()
            proxyRefreshDate = date
        }

        var detection = NetworkDetector.detect(
            interfaces: interfaces,
            routes: cachedRoutes,
            settings: settings
        )
        detection = NetworkDetector.applyingProxy(
            proxyConfigurations,
            to: detection
        )

        if detection.pathKind != .offline {
            let candidates = NetworkDetector.physicalInterfaceCandidates(
                interfaces: interfaces,
                routes: cachedRoutes
            )
            let physicalStatus = evaluatePhysicalLinks(
                candidates,
                at: date
            )
            if let selected = physicalStatus.selected {
                detection = NetworkDetector.applyingPhysicalInterface(
                    selected,
                    to: detection
                )
            }
            detection = NetworkDetector.enforcePhysicalLink(
                detection: detection,
                physicalLinkIsUsable: physicalStatus.isUsable
            )
        }

        let active = detection.activeInterface.flatMap { activeName in
            interfaces.first(where: { $0.name == activeName })
        }

        let activeRates = throughputRates(for: active, at: date)
        let physicalInterfaceName = detection.pathKind == .vpn
            ? detection.physicalInterface
            : detection.activeInterface
        let physicalInterfaceReading = physicalInterfaceName.flatMap { interfaceName in
            interfaces.first(where: { $0.name == interfaceName })
        }
        let physicalRates = throughputRates(
            for: physicalInterfaceReading,
            at: date
        )
        let activeTotal = activeRates.download + activeRates.upload
        let physicalTotal = physicalRates.download + physicalRates.upload
        let displayedActiveRates: (download: Double, upload: Double)
        let vpnTotal: Double
        let nonVPNTotal: Double

        if detection.pathKind != .offline,
           date.timeIntervalSince(attributedTrafficRefreshDate)
            >= attributedTrafficRefreshInterval {
            attributedNonVPNSpeed = attributedTrafficReader.bytesPerSecond(at: date)
            attributedTrafficRefreshDate = date
        }

        if detection.pathKind == .vpn {
            vpnTotal = detection.vpnRouteScope == .fullTunnel
                ? max(activeTotal, physicalTotal)
                : activeTotal
            displayedActiveRates = detection.vpnRouteScope == .fullTunnel
                && activeTotal == 0
                && physicalTotal > 0
                ? physicalRates
                : activeRates
            nonVPNTotal = attributedNonVPNSpeed
                ?? max(physicalTotal - vpnTotal, 0)
        } else if detection.pathKind == .proxy {
            let estimate = ProxyTrafficEstimator.estimate(
                physicalBytesPerSecond: physicalTotal,
                attributedDirectBytesPerSecond: attributedNonVPNSpeed
            )
            vpnTotal = estimate.tunnelBytesPerSecond
            nonVPNTotal = estimate.directBytesPerSecond
            displayedActiveRates = physicalRates
        } else {
            vpnTotal = 0
            nonVPNTotal = detection.pathKind == .offline
                ? 0
                : (attributedNonVPNSpeed ?? physicalTotal)
            displayedActiveRates = activeRates
        }

        previousDate = date
        previousCounters = Dictionary(
            uniqueKeysWithValues: interfaces.map {
                ($0.name, (received: $0.receivedBytes, sent: $0.sentBytes))
            }
        )

        return NetworkSample(
            timestamp: date,
            pathKind: detection.pathKind,
            activeInterface: detection.activeInterface,
            physicalInterface: detection.physicalInterface,
            reason: detection.reason,
            downloadBytesPerSecond: displayedActiveRates.download,
            uploadBytesPerSecond: displayedActiveRates.upload,
            interfaces: interfaces,
            defaultInterfaces: cachedRoutes.defaultInterfaces,
            vpnRouteScope: detection.vpnRouteScope,
            physicalBytesPerSecond: physicalTotal,
            vpnBytesPerSecond: vpnTotal,
            nonVPNBytesPerSecond: nonVPNTotal,
            proxyConfigurations: proxyConfigurations
        )
    }

    private func throughputRates(
        for interface: InterfaceReading?,
        at date: Date
    ) -> (download: Double, upload: Double) {
        guard let interface,
              let previous = previousCounters[interface.name],
              let previousDate else {
            return (0, 0)
        }

        let elapsed = max(date.timeIntervalSince(previousDate), 0.001)
        let receivedDelta = CounterMath.delta(
            current: interface.receivedBytes,
            previous: previous.received,
            counterWidth: interface.counterWidth
        )
        let sentDelta = CounterMath.delta(
            current: interface.sentBytes,
            previous: previous.sent,
            counterWidth: interface.counterWidth
        )
        return (
            Double(receivedDelta) / elapsed,
            Double(sentDelta) / elapsed
        )
    }

    private func physicalLinkReading(
        interfaceName: String,
        at date: Date
    ) -> PhysicalLinkReading? {
        if let cached = physicalLinkCache[interfaceName],
           date.timeIntervalSince(cached.checkedAt) < physicalLinkRefreshInterval {
            return cached.reading
        }

        let reading = PhysicalLinkReader.read(interfaceName: interfaceName)
        physicalLinkCache[interfaceName] = (checkedAt: date, reading: reading)
        return reading
    }

    private func evaluatePhysicalLinks(
        _ candidates: [InterfaceReading],
        at date: Date
    ) -> (selected: InterfaceReading?, isUsable: Bool?) {
        guard !candidates.isEmpty else {
            return (nil, false)
        }

        var sawUnknown = false
        for candidate in candidates {
            let status = physicalLinkReading(
                interfaceName: candidate.name,
                at: date
            )?.isUsable
            if status == true {
                return (candidate, true)
            }
            if status == nil {
                sawUnknown = true
            }
        }

        return (nil, sawUnknown ? nil : false)
    }
}
