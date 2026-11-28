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
        routeRefreshInterval: TimeInterval = 3,
        physicalLinkRefreshInterval: TimeInterval = 1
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
            let physicalLinkIsUsable: Bool?
            if let physicalInterface = detection.physicalInterface {
                physicalLinkIsUsable = physicalLinkReading(
                    interfaceName: physicalInterface,
                    at: date
                )?.isUsable
            } else {
                physicalLinkIsUsable = false
            }

            detection = NetworkDetector.enforcePhysicalLink(
                detection: detection,
                physicalLinkIsUsable: physicalLinkIsUsable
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
                previous: previous.received
            )
            let sentDelta = CounterMath.delta(
                current: active.sentBytes,
                previous: previous.sent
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
            defaultInterfaces: cachedRoutes.defaultInterfaces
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
}
