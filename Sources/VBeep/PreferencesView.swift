import AppKit
import SwiftUI
import VBeepCore

struct PreferencesView: View {
    @ObservedObject var monitor: NetworkMonitor
    @StateObject private var launchAtLogin = LaunchAtLoginController()
    @StateObject private var updater = UpdateController()
    @AppStorage(PreferenceKey.detectionMode)
    private var detectionMode = DetectionMode.automatic.rawValue
    @AppStorage(PreferenceKey.manualInterface)
    private var manualInterface = ""
    @AppStorage(PreferenceKey.appLanguage)
    private var interfaceLanguage = AppLanguage.system.rawValue

    private var availableInterfaces: [InterfaceReading] {
        monitor.sample.interfaces.filter { $0.isUp }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                Text(L10n.text("VBeep 设置", "VBeep Settings"))
                    .font(.system(size: 20, weight: .semibold, design: .rounded))

                Spacer()

                Text(monitor.sample.activeInterface ?? "—")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .vbeepGlassSurface(in: Capsule(), variant: .regular)
            }
            .padding(.top, 14)

            GlassContainer(spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    languageSection
                    vpnDetectionSection
                    launchAtLoginSection
                    aboutSection
                }
            }

            statusFooter
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .frame(width: 488)
        .vbeepWindowBackdrop()
        .onChange(of: detectionMode) { _ in
            monitor.forceRefresh()
        }
        .onChange(of: manualInterface) { _ in
            monitor.forceRefresh()
        }
        .onChange(of: interfaceLanguage) { _ in
            launchAtLogin.refreshStatus()
            monitor.forceRefresh()
        }
        .onAppear {
            launchAtLogin.refreshStatus()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSApplication.didBecomeActiveNotification
            )
        ) { _ in
            launchAtLogin.refreshStatus()
        }
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(
                L10n.text("界面语言", "Language"),
                selection: $interfaceLanguage
            ) {
                ForEach(AppLanguage.allCases, id: \.rawValue) { language in
                    Text(L10n.languageName(for: language)).tag(language.rawValue)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vbeepGlassSurface(
            in: RoundedRectangle(cornerRadius: 14, style: .continuous),
            variant: .regular
        )
    }

    private var vpnDetectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(
                L10n.text("VPN 检测方式", "VPN detection"),
                selection: $detectionMode
            ) {
                ForEach(DetectionMode.allCases, id: \.rawValue) { mode in
                    Text(mode.displayName).tag(mode.rawValue)
                }
            }
            .pickerStyle(.segmented)

            if detectionMode == DetectionMode.manual.rawValue {
                Picker(
                    L10n.text("VPN 接口", "VPN interface"),
                    selection: $manualInterface
                ) {
                    Text(L10n.text("请选择", "Choose an interface")).tag("")
                    ForEach(availableInterfaces) { interface in
                        Text("\(interface.name)  ·  \(interface.addressSummary)")
                            .tag(interface.name)
                    }
                }

                Text(L10n.text(
                    "手动模式适合自动检测把握不准、或同时有多个 VPN 接口的情况。",
                    "Use manual mode when automatic detection is ambiguous or multiple VPN interfaces are active."
                ))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(nil)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(L10n.text(
                    "自动模式会检查默认路由、VPN 接口以及系统 HTTP/HTTPS/SOCKS/PAC 代理。通用 tun/tap 需要手动选择。",
                    "Automatic mode checks the default route, VPN interfaces, and system HTTP/HTTPS/SOCKS/PAC proxies. Select generic tun/tap interfaces manually."
                ))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(nil)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vbeepGlassSurface(
            in: RoundedRectangle(cornerRadius: 14, style: .continuous),
            variant: .regular
        )
    }

    private var launchAtLoginSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.text("登录时自动启动", "Launch at login"))
                        .font(.system(size: 13, weight: .medium))
                    Text(launchAtLogin.statusDescription)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle(
                    "",
                    isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: { launchAtLogin.setEnabled($0) }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityLabel(L10n.text(
                    "登录时自动启动",
                    "Launch at login"
                ))
                .accessibilityValue(
                    launchAtLogin.isEnabled
                        ? L10n.text("已启用", "Enabled")
                        : L10n.text("未启用", "Disabled")
                )
            }

            Text(L10n.text(
                "建议先将 VBeep.app 移入“应用程序”后再启用。",
                "Move VBeep.app to Applications before enabling this option."
            ))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if launchAtLogin.requiresApproval {
                Button(L10n.text(
                    "前往系统设置允许",
                    "Open Login Items Settings"
                )) {
                    launchAtLogin.openLoginItemsSettings()
                }
                .vbeepGlassButton()
                .controlSize(.small)
                .font(.system(size: 11))
            }

            if let errorMessage = launchAtLogin.errorMessage {
                Text(L10n.text(
                    "无法更新登录项：\(errorMessage)",
                    "Unable to update login item: \(errorMessage)"
                ))
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vbeepGlassSurface(
            in: RoundedRectangle(cornerRadius: 14, style: .continuous),
            variant: .regular
        )
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(L10n.text("版本", "Version"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(AppMetadata.versionDescription)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
                if updater.isBusy {
                    ProgressView()
                        .controlSize(.mini)
                }
                Button(updater.buttonTitle) {
                    updater.checkForUpdates()
                }
                .vbeepGlassButton()
                .controlSize(.small)
                .disabled(updater.isBusy)
            }

            HStack(spacing: 5) {
                Link(destination: AppMetadata.repositoryURL) {
                    Label(
                        L10n.text("GitHub 项目", "VBeep on GitHub"),
                        systemImage: "link"
                    )
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Text("·")
                    .foregroundStyle(.tertiary)

                Text(
                    L10n.text(
                        "由 \(AppMetadata.authorName) 开发",
                        "by \(AppMetadata.authorName)"
                    )
                )
                .foregroundStyle(.tertiary)

                Spacer(minLength: 0)
            }
            .font(.system(size: 10, weight: .medium))

            if let updateMessage = updater.statusMessage {
                Text(updateMessage)
                    .font(.system(size: 10))
                    .foregroundStyle(
                        updater.statusIsError ? .red : .secondary
                    )
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vbeepGlassSurface(
            in: RoundedRectangle(cornerRadius: 14, style: .continuous),
            variant: .regular
        )
    }

    private var statusFooter: some View {
        HStack(spacing: 8) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Text(monitor.sample.reason)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .vbeepGlassSurface(
            in: RoundedRectangle(cornerRadius: 11, style: .continuous),
            variant: .clear
        )
    }

}
