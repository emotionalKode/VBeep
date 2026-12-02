import Foundation
import VBeepCore

enum Formatting {
    static func rate(_ bytesPerSecond: Double) -> String {
        let value = max(bytesPerSecond, 0)
        let units = ["B/s", "KB/s", "MB/s", "GB/s"]
        var amount = value
        var unitIndex = 0

        while amount >= 1_000, unitIndex < units.count - 1 {
            amount /= 1_000
            unitIndex += 1
        }

        if unitIndex == 0 {
            return "\(Int(amount.rounded())) \(units[unitIndex])"
        }
        return String(format: "%.1f %@", amount, units[unitIndex])
    }

    static func vpnHealth(_ metrics: VPNExitHealthMetrics) -> String {
        let successPercentage = Int((metrics.successRate * 100).rounded())
        let latency = metrics.medianLatency.map {
            String(format: "%.1f s", $0)
        } ?? "—"
        return L10n.text(
            "健康窗口：端点成功率 \(successPercentage)% · 中位响应 \(latency)",
            "Health window: \(successPercentage)% endpoint success · median \(latency)"
        )
    }
}
