import SwiftUI
import VBeepCore

struct PreferencesView: View {
    @ObservedObject var monitor: NetworkMonitor
    @AppStorage(PreferenceKey.detectionMode)
    private var detectionMode = DetectionMode.automatic.rawValue
    @AppStorage(PreferenceKey.manualInterface)
    private var manualInterface = ""

    private var availableInterfaces: [InterfaceReading] {
        monitor.sample.interfaces.filter { $0.isUp }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("VBeep 设置")
                .font(.system(size: 20, weight: .semibold, design: .rounded))

            Picker("VPN 检测方式", selection: $detectionMode) {
                ForEach(DetectionMode.allCases, id: \.rawValue) { mode in
                    Text(mode.displayName).tag(mode.rawValue)
                }
            }
            .pickerStyle(.segmented)

            if detectionMode == DetectionMode.manual.rawValue {
                Picker("VPN 接口", selection: $manualInterface) {
                    Text("请选择").tag("")
                    ForEach(availableInterfaces) { interface in
                        Text("\(interface.name)  ·  \(interface.addressSummary)")
                            .tag(interface.name)
                    }
                }

                Text("手动模式适合自动检测把握不准、或同时有多个 VPN 接口的情况。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Text("自动模式会检查默认路由，以及带有效 IP 地址和路由的 utun、ppp、ipsec、tun、tap 接口。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack(spacing: 20) {
                legend(color: .green, text: "直连")
                legend(
                    color: Color(red: 0.76, green: 0.36, blue: 0.98),
                    text: "VPN：绿芯 + 紫外圈（吞吐时脉冲）"
                )
                legend(color: .gray, text: "离线")
            }

            HStack {
                Text(monitor.sample.reason)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                Spacer()
                Text(monitor.sample.activeInterface ?? "—")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(22)
        .frame(width: 450)
        .onChange(of: detectionMode) { _ in
            monitor.forceRefresh()
        }
        .onChange(of: manualInterface) { _ in
            monitor.forceRefresh()
        }
    }

    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}
