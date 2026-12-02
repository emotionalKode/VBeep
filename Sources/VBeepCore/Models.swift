import Foundation

public enum NetworkPathKind: String, CaseIterable, Sendable {
    case offline
    case direct
    case vpn
    case proxy

    public var displayName: String {
        switch self {
        case .offline:
            return L10n.text("离线", "Offline")
        case .direct:
            return L10n.text("直连", "Direct")
        case .vpn:
            return "VPN"
        case .proxy:
            return L10n.text("代理", "Proxy")
        }
    }
}

public enum DetectionMode: String, CaseIterable, Sendable {
    case automatic
    case manual

    public var displayName: String {
        switch self {
        case .automatic:
            return L10n.text("自动检测", "Automatic")
        case .manual:
            return L10n.text("指定接口", "Manual interface")
        }
    }
}

public enum VPNRouteScope: String, Equatable, Sendable {
    case fullTunnel
    case splitTunnel
    case manual
    case proxy
}

public struct DetectionSettings: Equatable, Sendable {
    public var mode: DetectionMode
    public var manualInterface: String?

    public init(mode: DetectionMode = .automatic, manualInterface: String? = nil) {
        self.mode = mode
        self.manualInterface = manualInterface
    }
}

public struct InterfaceReading: Identifiable, Equatable, Sendable {
    public var id: String { name }

    public let name: String
    public let isUp: Bool
    public let addresses: [String]
    public let receivedBytes: UInt64
    public let sentBytes: UInt64
    public let counterWidth: UInt64

    public init(
        name: String,
        isUp: Bool,
        addresses: [String],
        receivedBytes: UInt64,
        sentBytes: UInt64,
        counterWidth: UInt64 = 0
    ) {
        self.name = name
        self.isUp = isUp
        self.addresses = addresses
        self.receivedBytes = receivedBytes
        self.sentBytes = sentBytes
        self.counterWidth = counterWidth
    }

    public var isVPNLike: Bool {
        ["utun", "ppp", "ipsec", "tun", "tap", "wg"].contains {
            name.hasPrefix($0)
        }
    }

    public var isAutomaticallyDetectedVPN: Bool {
        ["utun", "ppp", "ipsec", "wg"].contains {
            name.hasPrefix($0)
        }
    }

    public var hasUsableAddress: Bool {
        addresses.contains(where: Self.isUsableAddress)
    }

    public var addressSummary: String {
        let usable = addresses.filter(Self.isUsableAddress)
        return usable.isEmpty
            ? L10n.text("无 IP", "No IP")
            : usable.joined(separator: ", ")
    }

    public static func isUsableAddress(_ address: String) -> Bool {
        let bareAddress = address
            .split(separator: "%", maxSplits: 1)
            .first
            .map(String.init) ?? address
        let lowercased = bareAddress.lowercased()

        if lowercased == "::1" || lowercased == "::" {
            return false
        }
        if lowercased.hasPrefix("fe80:") || lowercased.hasPrefix("169.254.") {
            return false
        }
        if lowercased.hasPrefix("127.") || lowercased.hasPrefix("0.") {
            return false
        }
        return true
    }
}

public struct RoutingTable: Equatable, Sendable {
    public var primaryDefaultInterface: String?
    public var defaultInterfaces: [String]
    public var interfaceRouteCounts: [String: Int]

    public init(
        primaryDefaultInterface: String? = nil,
        defaultInterfaces: [String] = [],
        interfaceRouteCounts: [String: Int] = [:]
    ) {
        self.primaryDefaultInterface = primaryDefaultInterface
        self.defaultInterfaces = defaultInterfaces
        self.interfaceRouteCounts = interfaceRouteCounts
    }

    public var isEmpty: Bool {
        defaultInterfaces.isEmpty && interfaceRouteCounts.isEmpty
    }

    public func routeCount(for interfaceName: String) -> Int {
        interfaceRouteCounts[interfaceName, default: 0]
    }
}

public struct NetworkSample: Sendable {
    public let timestamp: Date
    public let pathKind: NetworkPathKind
    public let detectedPathKind: NetworkPathKind
    public let activeInterface: String?
    public let physicalInterface: String?
    public let reason: String
    public let downloadBytesPerSecond: Double
    public let uploadBytesPerSecond: Double
    public let interfaces: [InterfaceReading]
    public let defaultInterfaces: [String]
    public let vpnRouteScope: VPNRouteScope?
    public let publicInternetState: PublicInternetState
    public let vpnExitState: VPNExitState
    public let vpnExitHealth: VPNExitHealthMetrics?
    public let physicalBytesPerSecond: Double
    public let vpnBytesPerSecond: Double
    public let nonVPNBytesPerSecond: Double
    public let proxyConfigurations: [ProxyConfiguration]

    public init(
        timestamp: Date,
        pathKind: NetworkPathKind,
        activeInterface: String?,
        physicalInterface: String?,
        reason: String,
        downloadBytesPerSecond: Double,
        uploadBytesPerSecond: Double,
        interfaces: [InterfaceReading],
        defaultInterfaces: [String],
        vpnRouteScope: VPNRouteScope? = nil,
        publicInternetState: PublicInternetState = .checking,
        vpnExitState: VPNExitState? = nil,
        vpnExitHealth: VPNExitHealthMetrics? = nil,
        physicalBytesPerSecond: Double = 0,
        vpnBytesPerSecond: Double? = nil,
        nonVPNBytesPerSecond: Double? = nil,
        proxyConfigurations: [ProxyConfiguration] = [],
        detectedPathKind: NetworkPathKind? = nil
    ) {
        self.timestamp = timestamp
        self.pathKind = pathKind
        self.detectedPathKind = detectedPathKind ?? pathKind
        self.activeInterface = activeInterface
        self.physicalInterface = physicalInterface
        self.reason = reason
        self.downloadBytesPerSecond = downloadBytesPerSecond
        self.uploadBytesPerSecond = uploadBytesPerSecond
        self.interfaces = interfaces
        self.defaultInterfaces = defaultInterfaces
        self.vpnRouteScope = vpnRouteScope
        self.publicInternetState = publicInternetState
        self.vpnExitState = vpnExitState
            ?? (pathKind == .vpn ? .checking : .notApplicable)
        self.vpnExitHealth = vpnExitHealth
        self.physicalBytesPerSecond = physicalBytesPerSecond
        self.vpnBytesPerSecond = vpnBytesPerSecond
            ?? ((pathKind == .vpn || pathKind == .proxy)
                ? downloadBytesPerSecond + uploadBytesPerSecond
                : 0)
        self.nonVPNBytesPerSecond = nonVPNBytesPerSecond
            ?? max(
                physicalBytesPerSecond - self.vpnBytesPerSecond,
                0
            )
        self.proxyConfigurations = proxyConfigurations
    }

    public var totalBytesPerSecond: Double {
        downloadBytesPerSecond + uploadBytesPerSecond
    }

    public var directBytesPerSecond: Double {
        switch pathKind {
        case .offline:
            return isVPNExitUnavailable ? nonVPNBytesPerSecond : 0
        case .direct:
            return max(totalBytesPerSecond, nonVPNBytesPerSecond)
        case .vpn, .proxy:
            return nonVPNBytesPerSecond
        }
    }

    public var estimatedNonVPNBytesPerSecond: Double {
        max(physicalBytesPerSecond - vpnBytesPerSecond, 0)
    }

    public var isVPNExitUnavailable: Bool {
        pathKind == .vpn
            && detectedPathKind == .vpn
            && publicInternetState == .reachable
            && vpnExitState == .unreachable
    }

    public var isVPNExitUnstable: Bool {
        pathKind == .vpn
            && detectedPathKind == .vpn
            && publicInternetState == .reachable
            && vpnExitState == .unstable
    }

    public func hasVPNTraffic(threshold: Double) -> Bool {
        hasTunnelTraffic(threshold: threshold)
    }

    public func hasTunnelTraffic(threshold: Double) -> Bool {
        (pathKind == .vpn || pathKind == .proxy)
            && vpnBytesPerSecond > threshold
    }

    public func hasDirectTraffic(threshold: Double) -> Bool {
        (pathKind != .offline || isVPNExitUnavailable)
            && directBytesPerSecond > threshold
    }

    public func confirmingPublicInternet(
        _ state: PublicInternetState,
        vpnExitState: VPNExitState? = nil,
        vpnExitHealth: VPNExitHealthMetrics? = nil
    ) -> NetworkSample {
        let confirmedVPNExitState = vpnExitState ?? self.vpnExitState
        let confirmedVPNExitHealth = vpnExitHealth ?? self.vpnExitHealth
        if state == .reachable {
            if pathKind == .offline {
                return replacingPublicInternetState(
                    .checking,
                    vpnExitState: confirmedVPNExitState,
                    vpnExitHealth: confirmedVPNExitHealth
                )
            }
            return replacingPublicInternetState(
                .reachable,
                vpnExitState: confirmedVPNExitState,
                vpnExitHealth: confirmedVPNExitHealth
            )
        }

        let reason = state == .checking
            ? L10n.text(
                "正在确认公网可达性",
                "Checking public internet reachability"
            )
            : L10n.text(
                "公网不可达（本地链路仍连接）",
                "Public internet unreachable (local link remains connected)"
            )

        return NetworkSample(
            timestamp: timestamp,
            pathKind: .offline,
            activeInterface: nil,
            physicalInterface: physicalInterface,
            reason: reason,
            downloadBytesPerSecond: 0,
            uploadBytesPerSecond: 0,
            interfaces: interfaces,
            defaultInterfaces: defaultInterfaces,
            vpnRouteScope: vpnRouteScope,
            publicInternetState: state,
            vpnExitState: confirmedVPNExitState,
            vpnExitHealth: confirmedVPNExitHealth,
            physicalBytesPerSecond: physicalBytesPerSecond,
            vpnBytesPerSecond: 0,
            nonVPNBytesPerSecond: nonVPNBytesPerSecond,
            proxyConfigurations: proxyConfigurations,
            detectedPathKind: detectedPathKind
        )
    }

    public func suppressingTraffic() -> NetworkSample {
        NetworkSample(
            timestamp: timestamp,
            pathKind: pathKind,
            activeInterface: activeInterface,
            physicalInterface: physicalInterface,
            reason: reason,
            downloadBytesPerSecond: 0,
            uploadBytesPerSecond: 0,
            interfaces: interfaces,
            defaultInterfaces: defaultInterfaces,
            vpnRouteScope: vpnRouteScope,
            publicInternetState: publicInternetState,
            vpnExitState: vpnExitState,
            vpnExitHealth: vpnExitHealth,
            physicalBytesPerSecond: 0,
            vpnBytesPerSecond: 0,
            nonVPNBytesPerSecond: 0,
            proxyConfigurations: proxyConfigurations,
            detectedPathKind: detectedPathKind
        )
    }

    private func replacingPublicInternetState(
        _ state: PublicInternetState,
        vpnExitState: VPNExitState,
        vpnExitHealth: VPNExitHealthMetrics?
    ) -> NetworkSample {
        NetworkSample(
            timestamp: timestamp,
            pathKind: pathKind,
            activeInterface: activeInterface,
            physicalInterface: physicalInterface,
            reason: reason,
            downloadBytesPerSecond: downloadBytesPerSecond,
            uploadBytesPerSecond: uploadBytesPerSecond,
            interfaces: interfaces,
            defaultInterfaces: defaultInterfaces,
            vpnRouteScope: vpnRouteScope,
            publicInternetState: state,
            vpnExitState: vpnExitState,
            vpnExitHealth: vpnExitHealth,
            physicalBytesPerSecond: physicalBytesPerSecond,
            vpnBytesPerSecond: vpnBytesPerSecond,
            nonVPNBytesPerSecond: nonVPNBytesPerSecond,
            proxyConfigurations: proxyConfigurations,
            detectedPathKind: detectedPathKind
        )
    }

    public static let empty = NetworkSample(
        timestamp: .distantPast,
        pathKind: .offline,
        activeInterface: nil,
        physicalInterface: nil,
        reason: L10n.text("正在检测网络", "Detecting network"),
        downloadBytesPerSecond: 0,
        uploadBytesPerSecond: 0,
        interfaces: [],
        defaultInterfaces: [],
        publicInternetState: .checking
    )
}

public enum ProxyTrafficEstimator {
    public static func estimate(
        physicalBytesPerSecond: Double,
        attributedDirectBytesPerSecond: Double?
    ) -> (
        tunnelBytesPerSecond: Double,
        directBytesPerSecond: Double
    ) {
        let physical = max(physicalBytesPerSecond, 0)
        guard let attributedDirectBytesPerSecond else {
            return (physical, 0)
        }

        let direct = max(attributedDirectBytesPerSecond, 0)
        return (max(physical - direct, 0), direct)
    }
}
