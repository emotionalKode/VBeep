import Combine
import Foundation
import ServiceManagement

final class LaunchAtLoginController: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var requiresApproval = false
    @Published private(set) var statusDescription = "未启用"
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
            statusDescription = "已启用"
        case .requiresApproval:
            isEnabled = true
            requiresApproval = true
            statusDescription = "已注册，等待在系统设置中允许"
        case .notRegistered:
            isEnabled = false
            requiresApproval = false
            statusDescription = "未启用"
        case .notFound:
            isEnabled = false
            requiresApproval = false
            statusDescription = "当前应用无法注册为登录项"
        @unknown default:
            isEnabled = false
            requiresApproval = false
            statusDescription = "登录项状态未知"
        }
    }
}
