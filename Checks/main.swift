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

func vpnProbeRound(
    successes: Int,
    latency: TimeInterval = 0.8,
    total: Int = 3
) -> VPNExitProbeRound {
    VPNExitProbeRound(
        totalRequests: total,
        successfulLatencies: Array(
            repeating: latency,
            count: min(successes, total)
        )
    )
}

do {
    try expectEqual(
        AppLanguage.resolve(
            override: AppLanguage.system.rawValue,
            preferredLanguageIdentifier: "en-US"
        ),
        .english,
        "系统英文环境应选择英文界面"
    )
    try expectEqual(
        AppLanguage.resolve(
            override: AppLanguage.english.rawValue,
            preferredLanguageIdentifier: "zh-Hans"
        ),
        .english,
        "手动英文应覆盖系统中文"
    )
    try expectEqual(
        AppLanguage.resolve(
            override: AppLanguage.system.rawValue,
            preferredLanguageIdentifier: "zh-Hans-CN"
        ),
        .simplifiedChinese,
        "系统中文环境应选择中文界面"
    )
    try expectEqual(
        AppLanguage.resolve(
            override: AppLanguage.system.rawValue,
            preferredLanguageIdentifier: "fr-FR"
        ),
        .english,
        "非中文系统应默认英文界面"
    )

    let currentVersion = AppVersion("v1.5.1")
    let latestVersion = AppVersion("1.6.0")
    try expect(currentVersion != nil, "当前版本号应可解析")
    try expect(latestVersion != nil, "最新版本号应可解析")
    try expect(
        latestVersion! > currentVersion!,
        "较新的语义版本应排在旧版本之后"
    )
    try expectEqual(
        AppVersion("1.5"),
        AppVersion("1.5.0"),
        "版本比较应忽略末尾的零"
    )

    let updateReleaseJSON = """
    {
      "tag_name": "v1.6.0",
      "name": "VBeep 1.6.0",
      "body": "Manual updater",
      "html_url": "https://github.com/emotionalKode/VBeep/releases/tag/v1.6.0",
      "draft": false,
      "prerelease": false,
      "assets": [
        {
          "name": "VBeep-1.6.0-macOS-arm64.zip",
          "browser_download_url": "https://github.com/emotionalKode/VBeep/releases/download/v1.6.0/VBeep-1.6.0-macOS-arm64.zip",
          "digest": "sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
        },
        {
          "name": "VBeep-1.6.0-macOS-arm64.sha256",
          "browser_download_url": "https://github.com/emotionalKode/VBeep/releases/download/v1.6.0/VBeep-1.6.0-macOS-arm64.sha256"
        }
      ]
    }
    """
    let decodedRelease = try JSONDecoder().decode(
        GitHubReleaseInfo.self,
        from: Data(updateReleaseJSON.utf8)
    )
    try expectEqual(decodedRelease.version, latestVersion, "Release 版本解析")
    let packageAssets = ReleasePackageSelector.packageAssets(
        for: decodedRelease
    )
    try expect(packageAssets != nil, "应选择 Release ZIP 与校验文件")
    try expectEqual(
        packageAssets?.archive.name,
        "VBeep-1.6.0-macOS-arm64.zip",
        "安装包资产名称"
    )
    try expectEqual(
        packageAssets?.checksum?.name,
        "VBeep-1.6.0-macOS-arm64.sha256",
        "应识别当前发布使用的校验资产名称"
    )
    let archiveOnlyRelease = GitHubReleaseInfo(
        tagName: decodedRelease.tagName,
        name: decodedRelease.name,
        body: decodedRelease.body,
        htmlURL: decodedRelease.htmlURL,
        isDraft: false,
        isPrerelease: false,
        assets: [decodedRelease.assets[0]]
    )
    try expectEqual(
        ReleasePackageSelector.packageAssets(
            for: archiveOnlyRelease
        )?.archive.name,
        "VBeep-1.6.0-macOS-arm64.zip",
        "缺少独立校验资产时仍应使用 GitHub 内置摘要"
    )
    try expectEqual(
        ReleaseChecksum.expectedSHA256(
            from: """
            0123456789ABCDEF0123456789abcdef0123456789abcdef0123456789ABCDEF  VBeep-1.6.0-macOS-arm64.zip
            """,
            expectedFileName: "VBeep-1.6.0-macOS-arm64.zip"
        ),
        "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
        "SHA-256 校验文本解析"
    )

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

    let combinedRoutes = RouteTableReader.parse(
        """
        Routing tables

        Internet:
        Destination        Gateway            Flags        Netif Expire
        default            link#21            UCSg         utun4
        default            192.168.5.1        UGScIg       en1

        Internet6:
        Destination        Gateway            Flags        Netif Expire
        default            fe80::%utun0       UGcIg        utun0
        default            fd00:1234::/64     UGcg         utun4
        """,
        knownInterfaces: ["utun0", "utun4", "en1"]
    )
    try expectEqual(combinedRoutes.primaryDefaultInterface, "utun4", "合并路由读取")
    try expectEqual(combinedRoutes.defaultInterfaces, ["utun4", "en1"], "IPv4/IPv6 默认路由合并")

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
    try expectEqual(fullTunnel.vpnRouteScope, .fullTunnel, "全隧道范围")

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

    let proxyConfigurations = SystemProxyReader.parse([
        "HTTPEnable": 1,
        "HTTPProxy": "127.0.0.1",
        "HTTPPort": 1082,
        "SOCKSEnable": 1,
        "SOCKSProxy": "127.0.0.1",
        "SOCKSPort": 1080
    ])
    try expectEqual(proxyConfigurations.count, 2, "HTTP 与 SOCKS 系统代理")
    try expectEqual(proxyConfigurations[0].protocolType, .http, "HTTP 代理类型")
    try expectEqual(proxyConfigurations[1].protocolType, .socks, "SOCKS 代理类型")
    try expectEqual(
        ProxyConfiguration.summary(for: proxyConfigurations),
        "HTTP 127.0.0.1:1082 · SOCKS 127.0.0.1:1080",
        "系统代理聚合文本"
    )

    let pacConfigurations = SystemProxyReader.parse([
        "ProxyAutoConfigEnable": 1,
        "ProxyAutoConfigURLString": "http://127.0.0.1:1082/proxy.pac"
    ])
    try expectEqual(pacConfigurations.count, 1, "PAC 自动代理脚本")
    try expectEqual(pacConfigurations[0].protocolType, .pac, "PAC 代理类型")
    try expectEqual(
        ProxyConfiguration.summary(for: pacConfigurations),
        "PAC http://127.0.0.1:1082/proxy.pac",
        "PAC 地址显示"
    )

    let wpadConfigurations = SystemProxyReader.parse([
        "ProxyAutoDiscoveryEnable": 1
    ])
    try expectEqual(wpadConfigurations.count, 1, "WPAD 自动发现")
    try expectEqual(wpadConfigurations[0].host, "WPAD", "WPAD 标识")

    let combinedPACConfigurations = SystemProxyReader.parse([
        "ProxyAutoConfigEnable": 1,
        "ProxyAutoConfigURLString": "http://127.0.0.1:1082/proxy.pac",
        "ProxyAutoDiscoveryEnable": 1,
        "HTTPEnable": 1,
        "HTTPProxy": "127.0.0.1",
        "HTTPPort": 1082
    ])
    try expectEqual(
        combinedPACConfigurations.map(\.protocolType),
        [.pac, .pac, .http],
        "同时启用的 PAC、WPAD 与手动代理应全部保留"
    )

    let proxyDetection = NetworkDetector.applyingProxy(
        proxyConfigurations,
        to: direct
    )
    try expectEqual(proxyDetection.pathKind, .proxy, "系统代理路径")
    try expectEqual(proxyDetection.vpnRouteScope, .proxy, "系统代理范围")
    try expect(
        proxyDetection.reason.contains("macOS"),
        "系统代理说明不应声称所有流量都经代理"
    )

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
    try expectEqual(split.vpnRouteScope, .splitTunnel, "分隧道范围")

    let genericTun = interface("tun0", address: "10.99.0.1")
    let genericTunRoutes = RoutingTable(
        primaryDefaultInterface: "tun0",
        defaultInterfaces: ["tun0"],
        interfaceRouteCounts: ["tun0": 4]
    )
    let genericAuto = NetworkDetector.detect(
        interfaces: [genericTun],
        routes: genericTunRoutes,
        settings: DetectionSettings()
    )
    try expectEqual(
        genericAuto.pathKind,
        .offline,
        "通用 tun 不应在自动模式中冒充 VPN"
    )
    let genericManual = NetworkDetector.detect(
        interfaces: [genericTun],
        routes: genericTunRoutes,
        settings: DetectionSettings(mode: .manual, manualInterface: "tun0")
    )
    try expectEqual(
        genericManual.pathKind,
        .vpn,
        "通用 tun 应允许手动选择"
    )

    let physicalCandidates = NetworkDetector.physicalInterfaceCandidates(
        interfaces: [
            interface("en0", address: "10.0.0.2"),
            interface("en1", address: "192.168.1.2")
        ],
        routes: RoutingTable(
            primaryDefaultInterface: "en0",
            defaultInterfaces: ["en0", "en1"],
            interfaceRouteCounts: ["en0": 4, "en1": 2]
        )
    )
    try expectEqual(
        physicalCandidates.map(\.name),
        ["en0", "en1"],
        "多物理链路应全部作为候选"
    )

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
    try expectEqual(
        CounterMath.delta(
            current: 0,
            previous: 1_000_000_000,
            counterWidth: 0
        ),
        0,
        "64 位计数器下降应按接口重置处理"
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
        "VPN 空闲时不应启动脉冲"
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
        "VPN 任意正向吞吐都应启动脉冲"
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
        defaultInterfaces: [],
        physicalBytesPerSecond: 640
    )
    try expect(
        busyVPN.hasVPNTraffic(threshold: 0),
        "VPN 有吞吐时应保持脉冲"
    )

    let pulseThreshold: Double = 3_000
    let subThresholdDirect = NetworkSample(
        timestamp: Date(),
        pathKind: .direct,
        activeInterface: "en1",
        physicalInterface: "en1",
        reason: "test",
        downloadBytesPerSecond: 2_000,
        uploadBytesPerSecond: 1_000,
        interfaces: [],
        defaultInterfaces: ["en1"]
    )
    try expect(
        !subThresholdDirect.hasDirectTraffic(threshold: pulseThreshold),
        "直连吞吐等于阈值时不应启动脉冲"
    )
    let activeDirect = NetworkSample(
        timestamp: Date(),
        pathKind: .direct,
        activeInterface: "en1",
        physicalInterface: "en1",
        reason: "test",
        downloadBytesPerSecond: 2_000,
        uploadBytesPerSecond: 1_001,
        interfaces: [],
        defaultInterfaces: ["en1"]
    )
    try expect(
        activeDirect.hasDirectTraffic(threshold: pulseThreshold),
        "直连吞吐超过 3 KB/s 时应启动绿色脉冲"
    )
    let splitTunnelDirect = NetworkSample(
        timestamp: Date(),
        pathKind: .vpn,
        activeInterface: "utun5",
        physicalInterface: "en1",
        reason: "test",
        downloadBytesPerSecond: 5_000,
        uploadBytesPerSecond: 0,
        interfaces: [],
        defaultInterfaces: ["en1"],
        vpnRouteScope: .splitTunnel,
        physicalBytesPerSecond: 8_000,
        vpnBytesPerSecond: 4_000,
        nonVPNBytesPerSecond: 4_000
    )
    try expect(
        splitTunnelDirect.hasDirectTraffic(threshold: pulseThreshold),
        "VPN 模式下的直连吞吐也应触发绿色脉冲"
    )

    let unreachableInternet = busyVPN.confirmingPublicInternet(
        .unreachable,
        vpnExitState: .unreachable
    )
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
    try expectEqual(
        unreachableInternet.physicalBytesPerSecond,
        640,
        "VPN 公网不可达时应保留物理链路统计供直连内芯使用"
    )
    try expectEqual(
        unreachableInternet.publicInternetState,
        .unreachable,
        "离线样本应保留公网不可达状态"
    )
    try expectEqual(
        unreachableInternet.detectedPathKind,
        .vpn,
        "公网不可达时应保留探测前的 VPN 路由类型"
    )
    try expect(
        !unreachableInternet.isVPNExitUnavailable,
        "公网整体不可达时应显示普通离线，不显示 VPN 红灯"
    )
    try expect(
        !unreachableInternet.hasVPNTraffic(threshold: 0),
        "VPN 公网不可达时不应保留隧道脉冲"
    )
    let measuredProbeRound = VPNExitProbeRound(
        totalRequests: 3,
        successfulLatencies: [1.5, 0.7, 0.9]
    )
    try expectEqual(
        measuredProbeRound.successfulRequests,
        3,
        "单轮健康明细应统计成功端点"
    )
    try expectEqual(
        measuredProbeRound.medianLatency,
        0.9,
        "单轮延迟应使用成功请求中位数"
    )
    var vpnExitHealthTracker = VPNExitHealthTracker()
    vpnExitHealthTracker.reset(isVPN: true)
    try expectEqual(
        vpnExitHealthTracker.state,
        .checking,
        "VPN 健康窗口初始应处于检查状态"
    )
    vpnExitHealthTracker.record(vpnProbeRound(successes: 3))
    try expectEqual(
        vpnExitHealthTracker.state,
        .reachable,
        "首轮健康探测应恢复正常状态"
    )
    vpnExitHealthTracker.record(vpnProbeRound(successes: 1))
    try expectEqual(
        vpnExitHealthTracker.state,
        .reachable,
        "单轮部分失败不应立即闪烁"
    )
    try expectEqual(
        vpnExitHealthTracker.lastRoundWasDegraded,
        true,
        "低于 2/3 成功应标记为降级轮次"
    )
    try expect(
        vpnExitHealthTracker.shouldProbeSoon,
        "出现降级轮次后应使用快速复测"
    )
    vpnExitHealthTracker.record(vpnProbeRound(successes: 3))
    vpnExitHealthTracker.record(vpnProbeRound(successes: 1))
    try expectEqual(
        vpnExitHealthTracker.state,
        .unstable,
        "最近四轮出现两次降级应进入不稳定状态"
    )
    let unstableMetrics = vpnExitHealthTracker.metrics
    try expectEqual(
        unstableMetrics?.successfulRequests,
        8,
        "四轮健康明细应累计成功端点"
    )
    try expectEqual(
        unstableMetrics?.totalRequests,
        12,
        "四轮健康明细应累计全部端点"
    )
    vpnExitHealthTracker.record(vpnProbeRound(successes: 3))
    try expectEqual(
        vpnExitHealthTracker.state,
        .unstable,
        "不稳定状态首轮健康后仍应继续确认"
    )
    vpnExitHealthTracker.record(vpnProbeRound(successes: 3))
    try expectEqual(
        vpnExitHealthTracker.state,
        .unstable,
        "不稳定状态第二轮健康后仍应继续确认"
    )
    vpnExitHealthTracker.record(vpnProbeRound(successes: 3))
    try expectEqual(
        vpnExitHealthTracker.state,
        .reachable,
        "连续三轮健康后应恢复正常"
    )
    try expectEqual(
        vpnExitHealthTracker.shouldProbeSoon,
        false,
        "恢复正常后应回到常规探测节奏"
    )

    var outageHealthTracker = VPNExitHealthTracker()
    outageHealthTracker.reset(isVPN: true)
    outageHealthTracker.record(vpnProbeRound(successes: 0))
    try expectEqual(
        outageHealthTracker.state,
        .checking,
        "单轮全部失败不应立即确认不可达"
    )
    outageHealthTracker.record(vpnProbeRound(successes: 0))
    try expectEqual(
        outageHealthTracker.state,
        .unreachable,
        "连续两轮全部失败应确认持续不可达"
    )
    outageHealthTracker.record(vpnProbeRound(successes: 3))
    try expectEqual(
        outageHealthTracker.state,
        .unstable,
        "持续不可达恢复后应先进入不稳定状态"
    )
    outageHealthTracker.record(vpnProbeRound(successes: 3))
    outageHealthTracker.record(vpnProbeRound(successes: 3))
    try expectEqual(
        outageHealthTracker.state,
        .reachable,
        "持续不可达恢复后连续三轮健康才恢复正常"
    )

    var latencyHealthTracker = VPNExitHealthTracker()
    latencyHealthTracker.reset(isVPN: true)
    latencyHealthTracker.record(vpnProbeRound(successes: 3, latency: 0.8))
    latencyHealthTracker.record(vpnProbeRound(successes: 3, latency: 0.8))
    latencyHealthTracker.record(vpnProbeRound(successes: 3, latency: 3.1))
    try expectEqual(
        latencyHealthTracker.lastRoundWasDegraded,
        true,
        "超过 3 秒下限的响应应标记为高延迟"
    )
    latencyHealthTracker.record(vpnProbeRound(successes: 3, latency: 3.1))
    try expectEqual(
        latencyHealthTracker.state,
        .unstable,
        "最近四轮两次高延迟应进入不稳定状态"
    )

    var adaptiveLatencyTracker = VPNExitHealthTracker()
    adaptiveLatencyTracker.reset(isVPN: true)
    adaptiveLatencyTracker.record(vpnProbeRound(successes: 3, latency: 2.5))
    adaptiveLatencyTracker.record(vpnProbeRound(successes: 3, latency: 2.5))
    adaptiveLatencyTracker.record(vpnProbeRound(successes: 3, latency: 4.5))
    try expectEqual(
        adaptiveLatencyTracker.lastRoundWasDegraded,
        false,
        "慢节点的高延迟阈值应随健康基线自适应提高"
    )

    var intermittentFailureTracker = VPNExitHealthTracker()
    intermittentFailureTracker.reset(isVPN: true)
    intermittentFailureTracker.record(vpnProbeRound(successes: 0))
    intermittentFailureTracker.record(vpnProbeRound(successes: 1))
    try expectEqual(
        intermittentFailureTracker.state,
        .unstable,
        "失败与部分成功交替时应进入不稳定而非持续不可达"
    )

    latencyHealthTracker.reset(isVPN: false)
    try expectEqual(
        latencyHealthTracker.state,
        .notApplicable,
        "离开 VPN 路径后应清空健康状态"
    )
    try expectEqual(
        latencyHealthTracker.metrics,
        nil,
        "路径切换后应清空旧健康明细"
    )
    let unavailableVPNExit = splitTunnelDirect.confirmingPublicInternet(
        .reachable,
        vpnExitState: .unreachable
    )
    try expectEqual(
        unavailableVPNExit.pathKind,
        .vpn,
        "基础公网可达但 VPN 出口失败时应保留 VPN 路径"
    )
    try expect(
        unavailableVPNExit.isVPNExitUnavailable,
        "基础公网可达但 VPN 出口全部失败时应显示红灯"
    )
    try expect(
        unavailableVPNExit.hasDirectTraffic(threshold: pulseThreshold),
        "VPN 失效红灯期间绿色内芯仍应响应直连吞吐"
    )
    let unstableVPNExit = splitTunnelDirect.confirmingPublicInternet(
        .reachable,
        vpnExitState: .unstable,
        vpnExitHealth: VPNExitHealthMetrics(
            successfulRequests: 8,
            totalRequests: 12,
            medianLatency: 2.4
        )
    )
    try expect(
        unstableVPNExit.isVPNExitUnstable,
        "间歇失败或高延迟应显示 VPN 不稳定状态"
    )
    try expect(
        !unstableVPNExit.isVPNExitUnavailable,
        "不稳定状态不应与持续不可达混淆"
    )
    try expectEqual(
        unstableVPNExit.vpnExitHealth?.successfulRequests,
        8,
        "不稳定样本应保留健康明细"
    )
    try expect(
        unstableVPNExit.hasDirectTraffic(threshold: pulseThreshold),
        "不稳定状态下的绿色内芯仍应响应直连吞吐"
    )

    let reachableInternet = busyVPN.confirmingPublicInternet(
        .reachable,
        vpnExitState: .reachable
    )
    try expectEqual(
        reachableInternet.pathKind,
        .vpn,
        "公网可达时保留 VPN 状态"
    )
    try expect(
        reachableInternet.hasVPNTraffic(threshold: 0),
        "公网可达且 VPN 有吞吐时才允许脉冲"
    )
    try expectEqual(
        reachableInternet.publicInternetState,
        .reachable,
        "在线样本应保留公网可达状态"
    )
    try expect(
        !reachableInternet.isVPNExitUnavailable,
        "VPN 公网恢复可达后不应继续显示红灯"
    )
    let checkingInternet = busyVPN.confirmingPublicInternet(
        .checking,
        vpnExitState: .checking
    )
    try expect(
        !checkingInternet.isVPNExitUnavailable,
        "公网检查中不应提前显示 VPN 失效红灯"
    )
    let unreachableDirect = activeDirect.confirmingPublicInternet(
        .unreachable,
        vpnExitState: .notApplicable
    )
    try expect(
        !unreachableDirect.isVPNExitUnavailable,
        "直连公网不可达仍应显示普通离线状态"
    )
    let physicallyOffline = offlineSample(pathKind: .offline)
        .confirmingPublicInternet(
            .unreachable,
            vpnExitState: .notApplicable
        )
    try expect(
        !physicallyOffline.isVPNExitUnavailable,
        "物理链路断开不应误报为 VPN 节点故障"
    )
    let staleReachableOffline = offlineSample(pathKind: .offline)
        .confirmingPublicInternet(
            .reachable,
            vpnExitState: .notApplicable
        )
    try expectEqual(
        staleReachableOffline.publicInternetState,
        .checking,
        "物理离线时旧的成功探测不应继续显示公网可达"
    )
    try expect(
        !busyVPN.suppressingTraffic().hasVPNTraffic(threshold: 0),
        "公网探测自身流量不应触发紫灯"
    )
    try expectEqual(
        busyVPN.suppressingTraffic().physicalBytesPerSecond,
        0,
        "屏蔽探测流量时直连曲线也应清零"
    )
    let fullTunnelFallback = NetworkSample(
        timestamp: Date(),
        pathKind: .vpn,
        activeInterface: "utun4",
        physicalInterface: "en1",
        reason: "test",
        downloadBytesPerSecond: 0,
        uploadBytesPerSecond: 0,
        interfaces: [],
        defaultInterfaces: ["utun4", "en1"],
        vpnRouteScope: .fullTunnel,
        physicalBytesPerSecond: 900,
        vpnBytesPerSecond: 900
    )
    try expect(
        fullTunnelFallback.hasVPNTraffic(threshold: 0),
        "全隧道下 utun 计数为 0 时应使用物理链路吞吐"
    )
    try expectEqual(
        fullTunnelFallback.estimatedNonVPNBytesPerSecond,
        0,
        "全隧道下非 VPN 估算应接近零"
    )
    let splitEstimate = NetworkSample(
        timestamp: Date(),
        pathKind: .vpn,
        activeInterface: "utun5",
        physicalInterface: "en1",
        reason: "test",
        downloadBytesPerSecond: 800,
        uploadBytesPerSecond: 200,
        interfaces: [],
        defaultInterfaces: ["en1"],
        vpnRouteScope: .splitTunnel,
        physicalBytesPerSecond: 1_500,
        vpnBytesPerSecond: 1_000
    )
    try expectEqual(
        splitEstimate.estimatedNonVPNBytesPerSecond,
        500,
        "非 VPN 估算应使用物理吞吐减 VPN 吞吐"
    )

    let proxySample = NetworkSample(
        timestamp: Date(),
        pathKind: .proxy,
        activeInterface: "en1",
        physicalInterface: "en1",
        reason: "test",
        downloadBytesPerSecond: 600,
        uploadBytesPerSecond: 400,
        interfaces: [],
        defaultInterfaces: ["en1"],
        vpnRouteScope: .proxy,
        proxyConfigurations: proxyConfigurations
    )
    try expect(
        proxySample.hasTunnelTraffic(threshold: 0),
        "系统代理有吞吐时应启用隧道灯脉冲"
    )
    let unreachableProxy = proxySample.confirmingPublicInternet(.unreachable)
    try expect(
        !unreachableProxy.isVPNExitUnavailable,
        "系统代理公网不可达不应误报为 VPN 节点故障"
    )
    try expect(
        PublicInternetResponseValidator.isSuccess(
            statusCode: 204,
            data: nil,
            responseKind: .noContent
        ),
        "VPN 出口探测应接受无正文的 HTTP 204"
    )
    try expect(
        !PublicInternetResponseValidator.isSuccess(
            statusCode: 200,
            data: Data(),
            responseKind: .noContent
        ),
        "VPN 出口探测不应把 HTTP 200 当作无正文成功"
    )
    try expectEqual(
        proxySample.proxyConfigurations.count,
        2,
        "代理配置应保留在样本中"
    )

    let proxyTraffic = ProxyTrafficEstimator.estimate(
        physicalBytesPerSecond: 1_500,
        attributedDirectBytesPerSecond: 400
    )
    try expectEqual(
        proxyTraffic.tunnelBytesPerSecond,
        1_100,
        "代理吞吐应扣除已归属的直连吞吐"
    )
    try expectEqual(
        proxyTraffic.directBytesPerSecond,
        400,
        "代理模式下应保留直连归属"
    )
    let unattributedProxyTraffic = ProxyTrafficEstimator.estimate(
        physicalBytesPerSecond: 1_500,
        attributedDirectBytesPerSecond: nil
    )
    try expectEqual(
        unattributedProxyTraffic.tunnelBytesPerSecond,
        1_500,
        "无法归属时应回退到物理链路吞吐"
    )
    try expectEqual(
        unattributedProxyTraffic.directBytesPerSecond,
        0,
        "无法归属时不应虚构直连吞吐"
    )

    let nettopCSV = """
    time,,interface,state,bytes_in,bytes_out
    12:00:00.000000,ExampleApp.123,,,0,0
    12:00:00.000001,tcp4 10.0.0.2:50000<->8.8.8.8:443,en1,Established,700,500
    12:00:00.000002,tcp4 198.18.0.2:50001<->1.1.1.1:443,utun4,Established,9000,9000
    12:00:00.000003,MacPacketTunnel.456,,,0,0
    12:00:00.000004,tcp4 192.168.1.2:50002<->104.18.1.1:443,en1,Established,6000,4000
    """
    let nettopCounters = NettopAttributionParser.parse(nettopCSV)
    try expectEqual(nettopCounters.count, 1, "仅应统计非 VPN 进程连接")
    try expectEqual(
        nettopCounters.values.reduce(0, +),
        1_200,
        "非 VPN 连接累计字节"
    )
    try expect(
        PublicInternetResponseValidator.isSuccess(
            statusCode: 200,
            data: Data("<HTML><TITLE>Success</TITLE></HTML>".utf8)
        ),
        "标准 Apple 成功页面应通过"
    )
    try expect(
        !PublicInternetResponseValidator.isSuccess(
            statusCode: 200,
            data: Data("Request Unsuccessful".utf8)
        ),
        "Unsuccessful 不应被误判为成功"
    )
    try expect(
        PublicInternetResponseValidator.isSuccess(
            statusCode: 200,
            data: Data("fl=123\ncolo=HKG\n".utf8),
            responseKind: .cloudflareTrace
        ),
        "Cloudflare 回退探测应识别 colo 响应"
    )

    if CommandLine.arguments.contains("--live") {
        let proxies = SystemProxyReader.read()
        print(
            "System proxies: "
                + (proxies.isEmpty
                    ? "none"
                    : proxies.map(\.displayName).joined(separator: " / "))
        )
        let sampler = NetworkSampler(routeRefreshInterval: 0.1)
        _ = sampler.sample(settings: DetectionSettings())
        Thread.sleep(forTimeInterval: 0.6)
        let live = sampler.sample(settings: DetectionSettings())
        print(
            "Live: \(live.pathKind.displayName) · "
                + "\(live.activeInterface ?? "无接口") · "
                + "↓ \(Int(live.downloadBytesPerSecond)) B/s "
                + "↑ \(Int(live.uploadBytesPerSecond)) B/s "
                + "VPN \(Int(live.vpnBytesPerSecond)) B/s "
                + "physical \(Int(live.physicalBytesPerSecond)) B/s "
                + "non-VPN \(Int(live.estimatedNonVPNBytesPerSecond)) B/s · "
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
        let attributedReader = NettopTrafficReader()
        _ = attributedReader.bytesPerSecond(at: Date())
        Thread.sleep(forTimeInterval: 1)
        if let attributed = attributedReader.bytesPerSecond(at: Date()) {
            print("Attributed non-VPN: \(Int(attributed)) B/s")
        }
        let counters = InterfaceCounter64Reader.read()
        try expect(!counters.isEmpty, "应读取到 64 位接口计数器")
        if let activeInterface = live.activeInterface,
           let counters = counters[activeInterface] {
            print(
                "64-bit counters: \(activeInterface) "
                    + "↓\(counters.receivedBytes) ↑\(counters.sentBytes)"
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

    if CommandLine.arguments.contains("--live-update") {
        let semaphore = DispatchSemaphore(value: 0)
        let url = URL(
            string: "https://api.github.com/repos/emotionalKode/VBeep/releases/latest"
        )!
        var request = URLRequest(url: url)
        request.setValue(
            "application/vnd.github+json",
            forHTTPHeaderField: "Accept"
        )
        request.setValue(
            "VBeep-live-update-check",
            forHTTPHeaderField: "User-Agent"
        )
        var releaseData: Data?
        var requestError: Error?
        URLSession.shared.dataTask(with: request) { data, _, error in
            releaseData = data
            requestError = error
            semaphore.signal()
        }.resume()
        guard semaphore.wait(timeout: .now() + 15) == .success else {
            throw CheckFailure(description: "最新版本查询超时")
        }
        if let requestError {
            throw requestError
        }
        guard let releaseData else {
            throw CheckFailure(description: "最新版本查询没有返回数据")
        }
        let release = try JSONDecoder().decode(
            GitHubReleaseInfo.self,
            from: releaseData
        )
        let assets = ReleasePackageSelector.packageAssets(for: release)
        try expect(
            assets != nil,
            "真实最新 Release 应能匹配升级资产"
        )
        print(
            "Live update: "
                + "\(release.tagName) · "
                + (assets?.archive.name ?? "missing")
                + " · checksum="
                + (assets?.checksum?.name ?? "GitHub digest fallback")
        )
    }

    print("VBeep core checks passed")
} catch {
    fputs("VBeep core check failed: \(error)\n", stderr)
    exit(1)
}

func offlineSample(pathKind: NetworkPathKind) -> NetworkSample {
    NetworkSample(
        timestamp: Date(),
        pathKind: pathKind,
        activeInterface: nil,
        physicalInterface: nil,
        reason: "test",
        downloadBytesPerSecond: 0,
        uploadBytesPerSecond: 0,
        interfaces: [],
        defaultInterfaces: []
    )
}
