# Changelog

VBeep 的重要变更记录。发布页可直接使用对应版本的章节。

## [1.7.2] - 2026-12-02

### 新增

- 新增 VPN 连接不稳定状态：最近四轮探测中有两轮降级时，菜单栏显示红色闪烁外圈并保留绿色直连内芯。
- 健康度同时统计端点成功率和成功请求的中位响应时间，并在弹窗显示最近四轮健康明细。
- 使用自适应延迟阈值：`max(3 秒, 健康基线两倍)`，最高为 5.5 秒。
- 不稳定状态和持续不可达状态恢复后都需要连续三轮健康探测才返回正常紫灯。
- 降级、不稳定、不可达和恢复确认期间自动使用 5 秒快速复测。

### Added

- Added an unstable VPN state with a blinking red menu-bar ring and independent green Direct core when two of the last four probe rounds are degraded.
- Added endpoint success-rate and successful-request median-latency tracking with recent health details in the popover.
- Added an adaptive latency threshold of `max(3 seconds, twice the healthy baseline)`, capped at 5.5 seconds.
- Both unstable and unreachable states now require three consecutive healthy rounds before returning to purple.
- Probe retries run every five seconds while degraded, unstable, unreachable, or confirming recovery.

### 验证

- 增加健康窗口、高延迟、持续不可达、红灯闪烁恢复、路径切换和健康明细的回归检查。
- 核心检查、warnings-as-errors 构建和发布包验证均通过。

### Verification

- Added regression coverage for the health window, high latency, persistent outage, blinking alarm recovery, path changes, and health metrics.
- Core checks, a warnings-as-errors build, and release-package verification pass.

[1.7.2]: https://github.com/emotionalKode/VBeep/compare/v1.7.1...v1.7.2

## [1.7.1] - 2026-12-02

### 修复

- 修复 VPN 出口实际可用但菜单栏误亮红灯的问题。
- 将出口探测请求超时从 2 秒提高到 6 秒，资源超时提高到 7 秒，避免首次 TLS 握手较慢被误判为不可达。
- VPN 出口首次全部超时时保留上一次已确认状态；连续两轮全部失败后才确认红灯。
- 任一出口恢复时立即清除失败状态；公网整体不可达时不累计 VPN 出口失败次数。

### Fixed

- Fixed false red status lamps when the VPN exit remained usable.
- Increased exit-probe request timeout from 2 to 6 seconds and resource timeout to 7 seconds, avoiding false failures during slower initial TLS handshakes.
- Preserved the last confirmed state after one failed round; the red ring is now confirmed only after two consecutive failed rounds.
- Cleared failures immediately when any exit recovered and avoided accumulating VPN exit failures while baseline internet was offline.

### 验证

- 增加首轮失败、连续失败、恢复、启动和公网离线场景的回归检查。
- 核心检查、release 构建和代码签名验证均通过。

### Verification

- Added regression checks for first-round failure, consecutive failure, recovery, startup, and offline baseline states.
- Core checks, release packaging, and code-signature verification passed.

[1.7.1]: https://github.com/emotionalKode/VBeep/compare/v1.7.0...v1.7.1
