import Foundation

public struct DetectionResult: Equatable, Sendable {
    public let pathKind: NetworkPathKind
    public let activeInterface: String?
    public let physicalInterface: String?
    public let reason: String

    public init(
        pathKind: NetworkPathKind,
        activeInterface: String?,
        physicalInterface: String?,
        reason: String
    ) {
        self.pathKind = pathKind
        self.activeInterface = activeInterface
        self.physicalInterface = physicalInterface
        self.reason = reason
    }
}

public enum NetworkDetector {
    public static func detect(
        interfaces: [InterfaceReading],
        routes: RoutingTable,
        settings: DetectionSettings
    ) -> DetectionResult {
        let byName = Dictionary(uniqueKeysWithValues: interfaces.map { ($0.name, $0) })
        let physical = preferredPhysicalInterface(interfaces: interfaces, routes: routes)

        if settings.mode == .manual {
            return detectManual(
                interfaces: byName,
                physicalInterface: physical,
                manualName: settings.manualInterface
            )
        }

        if let primaryName = routes.primaryDefaultInterface,
           let primary = byName[primaryName],
           primary.isUp,
           primary.isVPNLike {
            return DetectionResult(
                pathKind: .vpn,
                activeInterface: primary.name,
                physicalInterface: physical?.name,
                reason: "默认路由经由 \(primary.name)"
            )
        }

        let splitTunnelCandidates = interfaces
            .filter {
                $0.isUp
                    && $0.isVPNLike
                    && $0.hasUsableAddress
                    && routes.routeCount(for: $0.name) > 0
            }
            .sorted {
                let leftCount = routes.routeCount(for: $0.name)
                let rightCount = routes.routeCount(for: $1.name)
                if leftCount != rightCount {
                    return leftCount > rightCount
                }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }

        if let vpn = splitTunnelCandidates.first {
            return DetectionResult(
                pathKind: .vpn,
                activeInterface: vpn.name,
                physicalInterface: physical?.name,
                reason: "\(vpn.name) 承载 VPN 路由"
            )
        }

        if let physical {
            return DetectionResult(
                pathKind: .direct,
                activeInterface: physical.name,
                physicalInterface: physical.name,
                reason: "流量走 \(physical.name) 直连"
            )
        }

        if let vpn = interfaces.first(where: { $0.isUp && $0.isVPNLike && $0.hasUsableAddress }) {
            return DetectionResult(
                pathKind: .vpn,
                activeInterface: vpn.name,
                physicalInterface: nil,
                reason: "检测到活动的 \(vpn.name)"
            )
        }

        return DetectionResult(
            pathKind: .offline,
            activeInterface: nil,
            physicalInterface: nil,
            reason: "没有可用的网络路径"
        )
    }

    public static func enforcePhysicalLink(
        detection: DetectionResult,
        physicalLinkIsUsable: Bool?
    ) -> DetectionResult {
        guard detection.pathKind != .offline,
              physicalLinkIsUsable == false else {
            return detection
        }

        let interface = detection.physicalInterface.map { "\($0) " } ?? ""
        return DetectionResult(
            pathKind: .offline,
            activeInterface: nil,
            physicalInterface: detection.physicalInterface,
            reason: "\(interface)没有可用的物理网络链路"
        )
    }

    private static func detectManual(
        interfaces: [String: InterfaceReading],
        physicalInterface: InterfaceReading?,
        manualName: String?
    ) -> DetectionResult {
        guard let manualName, !manualName.isEmpty else {
            return DetectionResult(
                pathKind: physicalInterface == nil ? .offline : .direct,
                activeInterface: physicalInterface?.name,
                physicalInterface: physicalInterface?.name,
                reason: "尚未选择 VPN 接口"
            )
        }

        if let selected = interfaces[manualName], selected.isUp {
            return DetectionResult(
                pathKind: .vpn,
                activeInterface: selected.name,
                physicalInterface: physicalInterface?.name,
                reason: "手动监控 \(selected.name)"
            )
        }

        if let physicalInterface {
            return DetectionResult(
                pathKind: .direct,
                activeInterface: physicalInterface.name,
                physicalInterface: physicalInterface.name,
                reason: "\(manualName) 未连接，流量走 \(physicalInterface.name)"
            )
        }

        return DetectionResult(
            pathKind: .offline,
            activeInterface: nil,
            physicalInterface: nil,
            reason: "\(manualName) 未连接"
        )
    }

    private static func preferredPhysicalInterface(
        interfaces: [InterfaceReading],
        routes: RoutingTable
    ) -> InterfaceReading? {
        let byName = Dictionary(uniqueKeysWithValues: interfaces.map { ($0.name, $0) })

        if let directDefault = routes.defaultInterfaces.first(where: {
            guard let interface = byName[$0] else { return false }
            return interface.isUp && !interface.isVPNLike
        }) {
            return byName[directDefault]
        }

        if let primary = routes.primaryDefaultInterface,
           let interface = byName[primary],
           interface.isUp,
           !interface.isVPNLike {
            return interface
        }

        return interfaces.first {
            $0.isUp && !$0.isVPNLike && $0.hasUsableAddress
        }
    }
}
