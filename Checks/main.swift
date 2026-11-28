import Foundation
import VBeepCore

struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}

func expect(
    _ condition: @autoclosure () -> Bool,
    _ message: String
) throws {
    guard condition() else {
        throw CheckFailure(description: message)
    }
}

func expectEqual<T: Equatable>(
    _ actual: T,
    _ expected: T,
    _ message: String
) throws {
    guard actual == expected else {
        throw CheckFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

func interface(_ name: String, address: String) -> InterfaceReading {
    InterfaceReading(
        name: name,
        isUp: true,
        addresses: [address],
        receivedBytes: 1_000,
        sentBytes: 500
    )
}

do {
    let routeTable = RouteTableParser.parse(
        """
        Routing tables

        Internet:
        Destination        Gateway            Flags        Netif Expire
        default            link#21            UCSg         utun4
        default            192.168.5.1        UGScIg       en1
        10.8/16            10.8.0.1           UGSc         utun5
        192.168            link#12            UCS          en1
        """,
        knownInterfaces: ["utun4", "utun5", "en1"],
        family: .ipv4
    )
    try expectEqual(
        routeTable.defaultInterfaces,
        ["utun4", "en1"],
        "主路由和物理备用路由"
    )
    try expectEqual(routeTable.interfaceRouteCounts["utun5"], 1, "分隧道路由计数")

    let ipv6Table = RouteTableParser.parse(
        """
        Internet6:
        Destination       Gateway          Flags    Netif
        default           fe80::%utun0     UGcIg    utun0
        default           fd00:1234::/64   UGcg     utun4
        default           fe80::5%en1      UGcIg    en1
        """,
        knownInterfaces: ["utun0", "utun4", "en1"],
        family: .ipv6
    )
    try expectEqual(
        ipv6Table.defaultInterfaces,
        ["utun4"],
        "忽略 IPv6 链路本地伪默认路由"
    )

    let interfaces = [
        interface("en1", address: "192.168.5.34"),
        interface("utun0", address: "fe80::1"),
        interface("utun4", address: "198.18.0.1")
    ]
    let routes = RoutingTable(
        primaryDefaultInterface: "utun4",
        defaultInterfaces: ["utun4", "en1"],
        interfaceRouteCounts: ["utun4": 9, "en1": 2, "utun0": 1]
    )
    let fullTunnel = NetworkDetector.detect(
        interfaces: interfaces,
        routes: routes,
        settings: DetectionSettings()
    )
    try expectEqual(fullTunnel.pathKind, .vpn, "全隧道检测")
    try expectEqual(fullTunnel.activeInterface, "utun4", "全隧道 VPN 接口")
    try expectEqual(fullTunnel.physicalInterface, "en1", "物理接口")

    let directRoutes = RoutingTable(
        primaryDefaultInterface: "en1",
        defaultInterfaces: ["en1"],
        interfaceRouteCounts: ["en1": 3, "utun0": 1]
    )
    let direct = NetworkDetector.detect(
        interfaces: interfaces,
        routes: directRoutes,
        settings: DetectionSettings()
    )
    try expectEqual(direct.pathKind, .direct, "忽略空闲 utun")
    try expectEqual(direct.activeInterface, "en1", "直连接口")

    let splitInterfaces = [
        interface("en1", address: "192.168.5.34"),
        interface("utun5", address: "10.8.0.2")
    ]
    let splitRoutes = RoutingTable(
        primaryDefaultInterface: "en1",
        defaultInterfaces: ["en1"],
        interfaceRouteCounts: ["en1": 5, "utun5": 4]
    )
    let split = NetworkDetector.detect(
        interfaces: splitInterfaces,
        routes: splitRoutes,
        settings: DetectionSettings()
    )
    try expectEqual(split.pathKind, .vpn, "分隧道检测")
    try expectEqual(split.activeInterface, "utun5", "分隧道接口")

    let inactiveLink = PhysicalLinkParser.parse(
        """
        InterfaceType : WiFi
        LinkStatusActive : FALSE
        RouterARPVerified : FALSE
        """,
        interfaceName: "en1"
    )
    try expectEqual(inactiveLink.isUsable, false, "断开的 Wi-Fi 应判定为不可用")

    let offline = NetworkDetector.enforcePhysicalLink(
        detection: fullTunnel,
        physicalLinkIsUsable: inactiveLink.isUsable
    )
    try expectEqual(offline.pathKind, .offline, "物理链路断开时必须覆盖 VPN 状态")
    try expectEqual(offline.activeInterface, nil, "离线时不应保留活动接口")

    let activeLink = PhysicalLinkParser.parse(
        """
        InterfaceType : WiFi
        LinkStatusActive : TRUE
        RouterARPVerified : TRUE
        """,
        interfaceName: "en1"
    )
    try expectEqual(activeLink.isUsable, true, "已连接的 Wi-Fi 应判定为可用")

    let width = UInt64(UInt32.max) + 1
    try expectEqual(CounterMath.delta(current: 1_500, previous: 1_000), 500, "普通流量差")
    try expectEqual(
        CounterMath.delta(current: 42, previous: width - 20, counterWidth: width),
        62,
        "32 位计数器回绕"
    )

    let idleVPN = NetworkSample(
        timestamp: Date(),
        pathKind: .vpn,
        activeInterface: "utun4",
        physicalInterface: "en1",
        reason: "test",
        downloadBytesPerSecond: 0,
        uploadBytesPerSecond: 0,
        interfaces: [],
        defaultInterfaces: []
    )
    try expect(
        !idleVPN.hasVPNTraffic(threshold: 0),
        "VPN 空闲时菜单灯应保持绿色状态"
    )

    let tinyVPN = NetworkSample(
        timestamp: Date(),
        pathKind: .vpn,
        activeInterface: "utun4",
        physicalInterface: "en1",
        reason: "test",
        downloadBytesPerSecond: 1,
        uploadBytesPerSecond: 0,
        interfaces: [],
        defaultInterfaces: []
    )
    try expect(
        tinyVPN.hasVPNTraffic(threshold: 0),
        "VPN 任意正向吞吐都应切换紫色"
    )

    let busyVPN = NetworkSample(
        timestamp: Date(),
        pathKind: .vpn,
        activeInterface: "utun4",
        physicalInterface: "en1",
        reason: "test",
        downloadBytesPerSecond: 1_500,
        uploadBytesPerSecond: 700,
        interfaces: [],
        defaultInterfaces: []
    )
    try expect(
        busyVPN.hasVPNTraffic(threshold: 0),
        "VPN 有吞吐时应切换紫色"
    )

    let unreachableInternet = busyVPN.confirmingPublicInternet(.unreachable)
    try expectEqual(
        unreachableInternet.pathKind,
        .offline,
        "公网不可达时必须显示离线"
    )
    try expectEqual(
        unreachableInternet.totalBytesPerSecond,
        0,
        "公网不可达时吞吐应清零"
    )

    let reachableInternet = busyVPN.confirmingPublicInternet(.reachable)
    try expectEqual(
        reachableInternet.pathKind,
        .vpn,
        "公网可达时保留 VPN 状态"
    )
    try expect(
        reachableInternet.hasVPNTraffic(threshold: 0),
        "公网可达且 VPN 有吞吐时才允许紫灯"
    )
    try expect(
        !busyVPN.suppressingTraffic().hasVPNTraffic(threshold: 0),
        "公网探测自身流量不应触发紫灯"
    )

    if CommandLine.arguments.contains("--live") {
        let sampler = NetworkSampler(routeRefreshInterval: 0.1)
        _ = sampler.sample(settings: DetectionSettings())
        Thread.sleep(forTimeInterval: 0.6)
        let live = sampler.sample(settings: DetectionSettings())
        print(
            "Live: \(live.pathKind.displayName) · "
                + "\(live.activeInterface ?? "无接口") · "
                + "↓ \(Int(live.downloadBytesPerSecond)) B/s "
                + "↑ \(Int(live.uploadBytesPerSecond)) B/s · "
                + live.reason
        )
        if let physicalInterface = live.physicalInterface,
           let physicalLink = PhysicalLinkReader.read(interfaceName: physicalInterface) {
            print(
                "Physical: \(physicalInterface) · active=\(String(describing: physicalLink.isActive)) "
                    + "router-arp=\(String(describing: physicalLink.routerARPVerified)) "
                    + "type=\(physicalLink.interfaceType ?? "unknown")"
            )
        }
    }

    if CommandLine.arguments.contains("--live-public") {
        let semaphore = DispatchSemaphore(value: 0)
        let probe = PublicInternetProbe()
        probe.check { state in
            print("Public internet: \(state)")
            semaphore.signal()
        }
        guard semaphore.wait(timeout: .now() + 6) == .success else {
            throw CheckFailure(description: "公网可达性探测超时")
        }
    }

    print("VBeep core checks passed")
} catch {
    fputs("VBeep core check failed: \(error)\n", stderr)
    exit(1)
}
