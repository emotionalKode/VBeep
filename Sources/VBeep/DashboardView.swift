import SwiftUI
import VBeepCore

struct DashboardView: View {
    @ObservedObject var monitor: NetworkMonitor
    let openSettings: () -> Void
    let quit: () -> Void

    private var sample: NetworkSample { monitor.sample }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            speedCards
            chartLegend
            ThroughputChart(samples: monitor.history)
            connectionDetails
            Divider()
            footer
        }
        .padding(18)
        .frame(width: 340)
        .background(.ultraThinMaterial)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(.primary.opacity(0.06))
                    .frame(width: 34, height: 34)

                if sample.isVPNExitUnstable {
                    BlinkingVPNRing(color: vpnAlertColor)
                    Circle()
                        .fill(.green)
                        .frame(width: 12, height: 12)
                        .shadow(
                            color: .green.opacity(
                                hasDirectTraffic ? 0.8 : 0.25
                            ),
                            radius: hasDirectTraffic ? 5 : 2
                        )
                } else if sample.isVPNExitUnavailable {
                    Circle()
                        .stroke(vpnAlertColor, lineWidth: 5)
                        .frame(width: 24, height: 24)
                        .shadow(
                            color: vpnAlertColor.opacity(0.25),
                            radius: 2
                        )
                    Circle()
                        .fill(.green)
                        .frame(width: 12, height: 12)
                        .shadow(
                            color: .green.opacity(
                                hasDirectTraffic ? 0.8 : 0.25
                            ),
                            radius: hasDirectTraffic ? 5 : 2
                        )
                } else if sample.pathKind == .vpn || sample.pathKind == .proxy {
                    Circle()
                        .stroke(
                            accentColor,
                            lineWidth: 5
                        )
                        .frame(width: 24, height: 24)
                        .shadow(
                            color: accentColor
                                .opacity(hasTunnelTraffic ? 0.8 : 0.25),
                            radius: hasTunnelTraffic ? 5 : 2
                        )
                    Circle()
                        .fill(.green)
                        .frame(width: 12, height: 12)
                        .shadow(
                            color: .green.opacity(
                                hasDirectTraffic ? 0.8 : 0.25
                            ),
                            radius: hasDirectTraffic ? 5 : 2
                        )
                } else {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 12, height: 12)
                        .shadow(color: accentColor.opacity(0.7), radius: 4)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("VBeep")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Text(statusLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(accentColor)
            }

            Spacer()

            Text(interfaceLabel)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.primary.opacity(0.07), in: Capsule())
        }
    }

    private var speedCards: some View {
        HStack(spacing: 10) {
            SpeedCard(
                symbol: "arrow.down",
                label: L10n.text("下载", "Download"),
                value: Formatting.rate(sample.downloadBytesPerSecond),
                color: sample.pathKind == .vpn || sample.pathKind == .proxy
                    ? accentColor
                    : .green
            )
            SpeedCard(
                symbol: "arrow.up",
                label: L10n.text("上传", "Upload"),
                value: Formatting.rate(sample.uploadBytesPerSecond),
                color: .orange
            )
        }
    }

    private var chartLegend: some View {
        HStack(spacing: 12) {
            chartLegendItem(
                color: Color(red: 0.76, green: 0.36, blue: 0.98),
                text: tunnelLegendLabel
            )
            chartLegendItem(
                color: .orange,
                text: L10n.text("上传", "Upload")
            )
            chartLegendItem(
                color: .green,
                text: L10n.text("直连", "Direct")
            )
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.secondary)
    }

    private func chartLegendItem(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Capsule()
                .fill(color)
                .frame(width: 12, height: 2)
            Text(text)
        }
    }

    private var connectionDetails: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label {
                Text(sample.reason)
                    .lineLimit(2)
            } icon: {
                Image(systemName: "point.3.connected.trianglepath.dotted")
            }

            if let physicalInterface = sample.physicalInterface,
               let vpnInterface = sample.pathKind == .vpn ? sample.activeInterface : nil {
                Label(
                    L10n.text(
                        "VPN \(vpnInterface) · 物理链路 \(physicalInterface)",
                        "VPN \(vpnInterface) · Physical link \(physicalInterface)"
                    ),
                    systemImage: "lock.shield"
                )
            } else if sample.pathKind == .proxy,
                      let physicalInterface = sample.physicalInterface {
                Label(
                    L10n.text(
                        "物理链路 \(physicalInterface)",
                        "Physical link \(physicalInterface)"
                    ),
                    systemImage: "network"
                )
            } else if !sample.defaultInterfaces.isEmpty {
                Label(
                    L10n.text(
                        "默认路由：\(sample.defaultInterfaces.joined(separator: ", "))",
                        "Default routes: \(sample.defaultInterfaces.joined(separator: ", "))"
                    ),
                    systemImage: "arrow.triangle.branch"
                )
            }

            if !sample.proxyConfigurations.isEmpty {
                Label(
                    L10n.text(
                        "系统代理：\(proxySummary)",
                        "System proxy: \(proxySummary)"
                    ),
                    systemImage: "arrow.triangle.branch"
                )
            }

            if let health = sample.vpnExitHealth {
                Label(
                    Formatting.vpnHealth(health),
                    systemImage: "waveform.path.ecg"
                )
            }

            Label(publicInternetLabel, systemImage: "globe")
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }

    private var footer: some View {
        VStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 8) {
                Button(action: openSettings) {
                    Label(
                        L10n.text("设置", "Settings"),
                        systemImage: "gearshape"
                    )
                }
                .buttonStyle(.plain)

                Button(action: quit) {
                    Label(
                        L10n.text("退出 VBeep", "Quit VBeep"),
                        systemImage: "power"
                    )
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                Image(systemName: "signature")
                Text("by \(AppMetadata.authorName)")
            }
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: 12))
    }

    private var accentColor: Color {
        if sample.isVPNExitUnavailable || sample.isVPNExitUnstable {
            return vpnAlertColor
        }
        switch sample.pathKind {
        case .offline:
            return .gray
        case .direct:
            return .green
        case .vpn:
            return Color(red: 0.76, green: 0.36, blue: 0.98)
        case .proxy:
            return Color(red: 0.76, green: 0.36, blue: 0.98)
        }
    }

    private var hasTunnelTraffic: Bool {
        !sample.isVPNExitUnavailable
            && !sample.isVPNExitUnstable
            && sample.hasVPNTraffic(
                threshold: NetworkTrafficPolicy.trafficThreshold
            )
    }

    private var hasDirectTraffic: Bool {
        sample.hasDirectTraffic(threshold: NetworkTrafficPolicy.trafficThreshold)
    }

    private var statusLabel: String {
        if sample.isVPNExitUnavailable {
            return L10n.text(
                "VPN · 出口不可达",
                "VPN · Exit unreachable"
            )
        }
        if sample.isVPNExitUnstable {
            return L10n.text(
                "VPN · 连接不稳定",
                "VPN · Connection unstable"
            )
        }
        switch sample.pathKind {
        case .offline:
            return sample.pathKind.displayName
        case .direct:
            return hasDirectTraffic
                ? L10n.text("直连 · 传输中", "Direct · Active")
                : L10n.text("直连 · 空闲", "Direct · Idle")
        case .proxy:
            return hasTunnelTraffic
                ? L10n.text("代理 · 传输中", "Proxy · Active")
                : L10n.text("代理 · 空闲", "Proxy · Idle")
        case .vpn:
            return hasTunnelTraffic
                ? L10n.text("VPN · 传输中", "VPN · Active")
                : L10n.text("VPN · 空闲", "VPN · Idle")
        }
    }

    private var publicInternetLabel: String {
        if sample.isVPNExitUnavailable {
            return L10n.text(
                "公网可达 · VPN 出口不可达",
                "Internet reachable · VPN exit unreachable"
            )
        }
        if sample.isVPNExitUnstable {
            return L10n.text(
                "公网可达 · VPN 连接不稳定",
                "Internet reachable · VPN connection unstable"
            )
        }
        switch sample.publicInternetState {
        case .checking:
            return L10n.text(
                "正在确认公网可达性",
                "Checking public internet"
            )
        case .reachable:
            if sample.pathKind == .vpn || sample.pathKind == .proxy {
                switch sample.vpnRouteScope {
                case .fullTunnel:
                    return L10n.text(
                        "公网可达 · 经 VPN 路径",
                        "Internet reachable · Via VPN"
                    )
                case .proxy:
                    return L10n.text(
                        "公网可达 · \(proxySettingsName)已启用",
                        "Internet reachable · \(proxySettingsName) enabled"
                    )
                case .splitTunnel, .manual, .none:
                    return L10n.text(
                        "公网可达 · VPN 出口未验证",
                        "Internet reachable · VPN exit unverified"
                    )
                }
            }
            return L10n.text("公网可达", "Internet reachable")
        case .unreachable:
            return L10n.text("公网不可达", "Internet unreachable")
        }
    }

    private var interfaceLabel: String {
        if sample.pathKind == .proxy,
           !sample.proxyConfigurations.isEmpty {
            return ProxyConfiguration.protocolSummary(
                for: sample.proxyConfigurations
            )
        }
        return sample.activeInterface ?? "—"
    }

    private var tunnelLegendLabel: String {
        sample.pathKind == .proxy
            ? L10n.text("代理", "Proxy")
            : "VPN"
    }

    private var proxySettingsName: String {
        let hasPAC = sample.proxyConfigurations.contains {
            $0.protocolType == .pac
        }
        return hasPAC
            ? L10n.text("系统代理/PAC", "System proxy/PAC")
            : L10n.text("系统代理", "System proxy")
    }

    private var proxySummary: String {
        ProxyConfiguration.summary(for: sample.proxyConfigurations)
    }

    private var vpnAlertColor: Color {
        Color(red: 0.95, green: 0.20, blue: 0.22)
    }
}

private struct BlinkingVPNRing: View {
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1)) { context in
            let seconds = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 1.2)
            let progress = (1 - cos(seconds / 1.2 * 2 * .pi)) / 2
            let opacity = 1 - progress * 0.75
            Circle()
                .stroke(color, lineWidth: 5)
                .opacity(opacity)
                .shadow(
                    color: color.opacity(opacity * 0.35),
                    radius: 2
                )
        }
        .frame(width: 24, height: 24)
    }
}

private struct SpeedCard: View {
    let symbol: String
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(color)
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Text(value)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
    }
}

private struct ThroughputChart: View {
    let samples: [ThroughputPoint]

    var body: some View {
        Canvas { context, size in
            guard samples.count > 1 else {
                return
            }

            let maxValue = max(
                samples.map {
                    max(max($0.vpn, $0.upload), $0.nonVPN)
                }.max() ?? 1,
                1
            )
            let inset: CGFloat = 2
            let chartSize = CGSize(
                width: max(size.width - inset * 2, 1),
                height: max(size.height - inset * 2, 1)
            )

            drawSeries(
                samples: samples,
                value: \.nonVPN,
                color: .green,
                maxValue: maxValue,
                inset: inset,
                size: chartSize,
                lineWidth: 2.6,
                context: &context
            )
            drawSeries(
                samples: samples,
                value: \.vpn,
                color: Color(red: 0.76, green: 0.36, blue: 0.98),
                maxValue: maxValue,
                inset: inset,
                size: chartSize,
                lineWidth: 1.4,
                context: &context
            )
            drawSeries(
                samples: samples,
                value: \.upload,
                color: .orange,
                maxValue: maxValue,
                inset: inset,
                size: chartSize,
                lineWidth: 1.2,
                context: &context
            )
        }
        .frame(height: 48)
        .padding(.horizontal, 2)
        .background {
            RoundedRectangle(cornerRadius: 10)
                .fill(.primary.opacity(0.035))
        }
        .overlay {
            if samples.count <= 1 {
                Text(L10n.text("正在采集吞吐…", "Collecting throughput…"))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func drawSeries(
        samples: [ThroughputPoint],
        value: KeyPath<ThroughputPoint, Double>,
        color: Color,
        maxValue: Double,
        inset: CGFloat,
        size: CGSize,
        lineWidth: CGFloat,
        context: inout GraphicsContext
    ) {
        var path = Path()
        for (index, sample) in samples.enumerated() {
            let x = inset + CGFloat(index) / CGFloat(max(samples.count - 1, 1)) * size.width
            let normalized = min(sample[keyPath: value] / maxValue, 1)
            let y = inset + size.height - CGFloat(normalized) * size.height

            if index == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        context.stroke(
            path,
            with: .color(color.opacity(0.82)),
            lineWidth: lineWidth
        )
    }
}
