import Foundation

public final class NetworkSampler {
    private var cachedRoutes = RoutingTable()
    private var routeRefreshDate = Date.distantPast
    private var physicalLinkCache: [String: (checkedAt: Date, reading: PhysicalLinkReading?)] = [:]
    private var previousDate: Date?
    private var previousCounters: [String: (received: UInt64, sent: UInt64)] = [:]
    private let routeRefreshInterval: TimeInterval
    private let physicalLinkRefreshInterval: TimeInterval

    public init(
        routeRefreshInterval: TimeInterval = 5,
        physicalLinkRefreshInterval: TimeInterval = 3
    ) {
        self.routeRefreshInterval = routeRefreshInterval
        self.physicalLinkRefreshInterval = physicalLinkRefreshInterval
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

        var detection = NetworkDetector.detect(
            interfaces: interfaces,
            routes: cachedRoutes,
            settings: settings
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

        var downloadSpeed: Double = 0
        var uploadSpeed: Double = 0

        if detection.pathKind != .offline,
           let active,
           let previous = previousCounters[active.name],
           let previousDate {
            let elapsed = max(date.timeIntervalSince(previousDate), 0.001)
            let receivedDelta = CounterMath.delta(
                current: active.receivedBytes,
                previous: previous.received,
                counterWidth: active.counterWidth
            )
            let sentDelta = CounterMath.delta(
                current: active.sentBytes,
                previous: previous.sent,
                counterWidth: active.counterWidth
            )
            downloadSpeed = Double(receivedDelta) / elapsed
            uploadSpeed = Double(sentDelta) / elapsed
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
            downloadBytesPerSecond: downloadSpeed,
            uploadBytesPerSecond: uploadSpeed,
            interfaces: interfaces,
            defaultInterfaces: cachedRoutes.defaultInterfaces,
            vpnRouteScope: detection.vpnRouteScope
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
            switch status {
            case true:
                return (candidate, true)
            case nil:
                sawUnknown = true
            case false:
                continue
            }
        }

        return (nil, sawUnknown ? nil : false)
    }
}
