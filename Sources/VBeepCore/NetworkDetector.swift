import Foundation

public struct DetectionResult: Equatable, Sendable {
    public let pathKind: NetworkPathKind
    public let activeInterface: String?
    public let physicalInterface: String?
    public let reason: String
    public let vpnRouteScope: VPNRouteScope?

    public init(
        pathKind: NetworkPathKind,
        activeInterface: String?,
        physicalInterface: String?,
        reason: String,
        vpnRouteScope: VPNRouteScope? = nil
    ) {
        self.pathKind = pathKind
        self.activeInterface = activeInterface
        self.physicalInterface = physicalInterface
        self.reason = reason
        self.vpnRouteScope = vpnRouteScope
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
           primary.isAutomaticallyDetectedVPN {
            return DetectionResult(
                pathKind: .vpn,
                activeInterface: primary.name,
                physicalInterface: physical?.name,
                reason: L10n.text(
                    "默认路由经由 \(primary.name)",
                    "Default route uses \(primary.name)"
                ),
                vpnRouteScope: .fullTunnel
            )
        }

        let splitTunnelCandidates = interfaces
            .filter {
                $0.isUp
                    && $0.isAutomaticallyDetectedVPN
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
                reason: L10n.text(
                    "\(vpn.name) 承载 VPN 路由",
                    "\(vpn.name) carries VPN routes"
                ),
                vpnRouteScope: .splitTunnel
            )
        }

        if let physical {
            return DetectionResult(
                pathKind: .direct,
                activeInterface: physical.name,
                physicalInterface: physical.name,
                reason: L10n.text(
                    "流量走 \(physical.name) 直连",
                    "Traffic uses direct interface \(physical.name)"
                )
            )
        }

        if let vpn = interfaces.first(where: {
            $0.isUp && $0.isAutomaticallyDetectedVPN && $0.hasUsableAddress
        }) {
            return DetectionResult(
                pathKind: .vpn,
                activeInterface: vpn.name,
                physicalInterface: nil,
                reason: L10n.text(
                    "检测到活动的 \(vpn.name)",
                    "Active \(vpn.name) detected"
                ),
                vpnRouteScope: .splitTunnel
            )
        }

        return DetectionResult(
            pathKind: .offline,
            activeInterface: nil,
            physicalInterface: nil,
            reason: L10n.text(
                "没有可用的网络路径",
                "No usable network path"
            )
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
            reason: L10n.text(
                "\(interface)没有可用的物理网络链路",
                "\(interface)has no usable physical network link"
            ),
            vpnRouteScope: detection.vpnRouteScope
        )
    }

    public static func applyingPhysicalInterface(
        _ interface: InterfaceReading,
        to detection: DetectionResult
    ) -> DetectionResult {
        guard detection.pathKind != .offline else {
            return detection
        }

        if detection.pathKind == .direct {
            return DetectionResult(
                pathKind: .direct,
                activeInterface: interface.name,
                physicalInterface: interface.name,
                reason: L10n.text(
                    "流量走 \(interface.name) 直连",
                    "Traffic uses direct interface \(interface.name)"
                ),
                vpnRouteScope: nil
            )
        }

        return DetectionResult(
            pathKind: detection.pathKind,
            activeInterface: detection.activeInterface,
            physicalInterface: interface.name,
            reason: detection.reason,
            vpnRouteScope: detection.vpnRouteScope
        )
    }

    public static func applyingProxy(
        _ configurations: [ProxyConfiguration],
        to detection: DetectionResult
    ) -> DetectionResult {
        guard detection.pathKind == .direct,
              !configurations.isEmpty else {
            return detection
        }

        let summary = ProxyConfiguration.summary(for: configurations)
        let containsPAC = configurations.contains {
            $0.protocolType == .pac
        }
        let reason = containsPAC
            ? L10n.text(
                "系统代理/PAC 已启用（\(summary)），由 macOS 选择实际路径",
                "System proxy/PAC enabled (\(summary)); macOS selects the actual route"
            )
            : L10n.text(
                "系统代理已启用（\(summary)），由 macOS 选择实际路径",
                "System proxy enabled (\(summary)); macOS selects the actual route"
            )
        return DetectionResult(
            pathKind: .proxy,
            activeInterface: detection.activeInterface,
            physicalInterface: detection.physicalInterface,
            reason: reason,
            vpnRouteScope: .proxy
        )
    }

    public static func physicalInterfaceCandidates(
        interfaces: [InterfaceReading],
        routes: RoutingTable
    ) -> [InterfaceReading] {
        let byName = Dictionary(uniqueKeysWithValues: interfaces.map { ($0.name, $0) })
        var ordered: [InterfaceReading] = []
        var seen = Set<String>()

        for name in routes.defaultInterfaces {
            guard let interface = byName[name],
                  interface.isUp,
                  !interface.isVPNLike,
                  interface.hasUsableAddress,
                  seen.insert(name).inserted else {
                continue
            }
            ordered.append(interface)
        }

        for interface in interfaces where
            interface.isUp
                && !interface.isVPNLike
                && interface.hasUsableAddress
                && seen.insert(interface.name).inserted {
            ordered.append(interface)
        }

        return ordered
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
                reason: L10n.text(
                    "尚未选择 VPN 接口",
                    "No VPN interface selected"
                )
            )
        }

        if let selected = interfaces[manualName], selected.isUp {
            return DetectionResult(
                pathKind: .vpn,
                activeInterface: selected.name,
                physicalInterface: physicalInterface?.name,
                reason: L10n.text(
                    "手动监控 \(selected.name)",
                    "Manually monitoring \(selected.name)"
                ),
                vpnRouteScope: .manual
            )
        }

        if let physicalInterface {
            return DetectionResult(
                pathKind: .direct,
                activeInterface: physicalInterface.name,
                physicalInterface: physicalInterface.name,
                reason: L10n.text(
                    "\(manualName) 未连接，流量走 \(physicalInterface.name)",
                    "\(manualName) is disconnected; traffic uses \(physicalInterface.name)"
                )
            )
        }

        return DetectionResult(
            pathKind: .offline,
            activeInterface: nil,
            physicalInterface: nil,
            reason: L10n.text(
                "\(manualName) 未连接",
                "\(manualName) is disconnected"
            )
        )
    }

    private static func preferredPhysicalInterface(
        interfaces: [InterfaceReading],
        routes: RoutingTable
    ) -> InterfaceReading? {
        physicalInterfaceCandidates(interfaces: interfaces, routes: routes).first
    }
}
