import AppKit
import Combine
import SwiftUI
import VBeepCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let monitor = NetworkMonitor()
    private var latestSample = NetworkSample.empty
    private let lampView = StatusLampView()
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var preferencesWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Preferences.registerDefaults()
        NSApp.setActivationPolicy(.accessory)
        configureStatusItem()
        configurePopover()
        observeNetwork()
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: 25)
        guard let button = item.button else {
            return
        }

        button.action = #selector(togglePopover)
        button.target = self
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.image = nil
        button.title = ""
        button.setAccessibilityLabel(L10n.text(
            "VBeep 网络状态",
            "VBeep network status"
        ))
        lampView.translatesAutoresizingMaskIntoConstraints = false
        lampView.onClick = { [weak self] in
            self?.togglePopover()
        }
        button.addSubview(lampView)
        NSLayoutConstraint.activate([
            lampView.centerXAnchor.constraint(equalTo: button.centerXAnchor),
            lampView.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            lampView.widthAnchor.constraint(
                equalToConstant: StatusLampView.preferredSize.width
            ),
            lampView.heightAnchor.constraint(
                equalToConstant: StatusLampView.preferredSize.height
            )
        ])
        statusItem = item
        lampView.update(with: latestSample)
    }

    private func configurePopover() {
        let rootView = DashboardView(
            monitor: monitor,
            openSettings: { [weak self] in
                self?.popover?.performClose(nil)
                self?.openPreferences()
            },
            quit: {
                NSApp.terminate(nil)
            }
        )
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = .preferredContentSize
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = hostingController
        self.popover = popover
    }

    private func observeNetwork() {
        monitor.onStatusSample = { [weak self] sample in
            self?.sampleDidChange(sample)
        }

        NotificationCenter.default.publisher(
            for: UserDefaults.didChangeNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.localizationDidChange()
        }
        .store(in: &cancellables)
    }

    private func sampleDidChange(_ sample: NetworkSample) {
        latestSample = sample
        lampView.update(with: sample)
        statusItem?.button?.toolTip = tooltip(for: sample)
        statusItem?.button?.setAccessibilityValue(accessibilitySummary(for: sample))
    }

    private func tooltip(for sample: NetworkSample) -> String {
        let interface: String
        if sample.pathKind == .proxy,
           let proxy = sample.proxyConfigurations.first {
            interface = proxy.displayName
        } else {
            interface = sample.activeInterface
                ?? L10n.text("无接口", "No interface")
        }
        let status: String
        if sample.isVPNExitUnavailable {
            status = L10n.text(
                "VPN · 出口不可达",
                "VPN · Exit unreachable"
            )
        } else if sample.isVPNExitUnstable {
            status = L10n.text(
                "VPN · 连接不稳定",
                "VPN · Connection unstable"
            )
        } else if sample.pathKind == .vpn {
            status = sample.hasVPNTraffic(
                threshold: NetworkTrafficPolicy.trafficThreshold
            )
                ? L10n.text("VPN · 传输中", "VPN · Active")
                : L10n.text("VPN · 空闲", "VPN · Idle")
        } else if sample.pathKind == .proxy {
            status = sample.hasVPNTraffic(
                threshold: NetworkTrafficPolicy.trafficThreshold
            )
                ? L10n.text("代理 · 传输中", "Proxy · Active")
                : L10n.text("代理 · 空闲", "Proxy · Idle")
        } else if sample.pathKind == .direct {
            status = sample.hasDirectTraffic(
                threshold: NetworkTrafficPolicy.trafficThreshold
            )
                ? L10n.text("直连 · 传输中", "Direct · Active")
                : L10n.text("直连 · 空闲", "Direct · Idle")
        } else {
            status = sample.pathKind.displayName
        }
        return "\(status) · \(interface)\n↓ \(Formatting.rate(sample.downloadBytesPerSecond))  ↑ \(Formatting.rate(sample.uploadBytesPerSecond))"
    }

    private func accessibilitySummary(for sample: NetworkSample) -> String {
        if sample.isVPNExitUnavailable {
            return L10n.text(
                "VPN，出口不可达",
                "VPN, exit unreachable"
            )
        }
        if sample.isVPNExitUnstable {
            let health = sample.vpnExitHealth.map(Formatting.vpnHealth)
                ?? L10n.text("健康数据收集不足", "Insufficient health data")
            return L10n.text(
                "VPN，连接不稳定，\(health)",
                "VPN, connection unstable, \(health)"
            )
        }
        let publicState: String
        switch sample.publicInternetState {
        case .checking:
            publicState = L10n.text(
                "正在确认公网",
                "Checking public internet"
            )
        case .reachable:
            publicState = L10n.text("公网可达", "Internet reachable")
        case .unreachable:
            publicState = L10n.text("公网不可达", "Internet unreachable")
        }
        return L10n.text(
            "\(sample.pathKind.displayName)，\(publicState)",
            "\(sample.pathKind.displayName), \(publicState)"
        )
    }

    private func localizationDidChange() {
        statusItem?.button?.setAccessibilityLabel(L10n.text(
            "VBeep 网络状态",
            "VBeep network status"
        ))
        preferencesWindow?.title = L10n.text(
            "VBeep 设置",
            "VBeep Settings"
        )
        sampleDidChange(latestSample)
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button, let popover else {
            return
        }

        if popover.isShown {
            popover.performClose(nil)
            return
        }

        monitor.setDashboardVisible(true)
        monitor.forceRefresh()
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.layoutSubtreeIfNeeded()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidShow(_ notification: Notification) {
        guard let popoverWindow = popover?.contentViewController?.view.window else {
            return
        }
        popoverWindow.makeKey()
        popoverWindow.contentView?.needsLayout = true
        popoverWindow.contentView?.layoutSubtreeIfNeeded()
    }

    func popoverDidClose(_ notification: Notification) {
        monitor.setDashboardVisible(false)
    }

    private func openPreferences() {
        NSApp.activate(ignoringOtherApps: true)

        if let preferencesWindow {
            preferencesWindow.makeKeyAndOrderFront(nil)
            return
        }

        let view = PreferencesView(monitor: monitor)
        let hostingController = NSHostingController(rootView: view)
        hostingController.sizingOptions = .preferredContentSize
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 488, height: 560),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.text("VBeep 设置", "VBeep Settings")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentViewController = hostingController
        window.isReleasedWhenClosed = false
        hostingController.view.layoutSubtreeIfNeeded()
        window.center()
        window.makeKeyAndOrderFront(nil)
        preferencesWindow = window
    }
}
