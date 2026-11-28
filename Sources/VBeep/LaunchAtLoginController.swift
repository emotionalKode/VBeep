import Combine
import Foundation
import ServiceManagement
import VBeepCore

final class LaunchAtLoginController: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var requiresApproval = false
    @Published private(set) var statusDescription = L10n.text(
        "未启用",
        "Disabled"
    )
    @Published private(set) var errorMessage: String?

    init() {
        refreshStatus()
    }

    func setEnabled(_ enabled: Bool) {
        errorMessage = nil
        let service = SMAppService.mainApp

        do {
            if enabled {
                if service.status == .notRegistered || service.status == .notFound {
                    try service.register()
                }
            } else if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        refreshStatus()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func refreshStatus() {
        switch SMAppService.mainApp.status {
        case .enabled:
            isEnabled = true
            requiresApproval = false
            statusDescription = L10n.text("已启用", "Enabled")
        case .requiresApproval:
            isEnabled = true
            requiresApproval = true
            statusDescription = L10n.text(
                "已注册，等待在系统设置中允许",
                "Registered; approval required in System Settings"
            )
        case .notRegistered:
            isEnabled = false
            requiresApproval = false
            statusDescription = L10n.text("未启用", "Disabled")
        case .notFound:
            isEnabled = false
            requiresApproval = false
            statusDescription = L10n.text(
                "当前应用无法注册为登录项",
                "This app cannot be registered as a login item"
            )
        @unknown default:
            isEnabled = false
            requiresApproval = false
            statusDescription = L10n.text(
                "登录项状态未知",
                "Unknown login item status"
            )
        }
    }
}
