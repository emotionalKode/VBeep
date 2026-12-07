# Changelog

VBeep 的重要变更记录。发布页可直接使用对应版本的章节。

## [1.9.0] - 2026-12-07

### 新增

- 菜单栏弹窗图表区域新增「吞吐 / 健康度」模式切换按钮，支持记忆上次选择的图表模式。
- 新增 VPN 健康度连续折线图：以紫色折线展示最近多轮窗口成功率、青色折线展示中位延迟，并在图表右侧实时标出最新成功率与延迟数值，数据源与下方详情文字完全同步。

### 修复

- 修复弹窗图表模式切换按钮未选中区域热区缺失及外层玻璃容器拦截点击事件的问题。

### Added

- Added a Traffic / Health mode switcher to the menu-bar popover chart area with persisted mode selection.
- Added a continuous VPN Health line chart plotting rolling-window success rate (purple) and median latency (cyan) with live numeric readouts on the right, fully synchronized with the detail summary below.

### Fixed

- Fixed intermittent unresponsive clicks on the chart mode switcher by adding full-capsule hit targets and removing interactive gesture interception from the outer glass container.

### 验证

- 核心检查（`VBeepCoreChecks`）、`-warnings-as-errors` 严格构建、release 打包与代码签名验证均通过。

### Verification

- Core checks (`VBeepCoreChecks`), a `-warnings-as-errors` build, release packaging, and code-signature verification all passed.

[1.9.0]: https://github.com/emotionalKode/VBeep/compare/v1.8.4...v1.9.0

## [1.8.4] - 2026-12-06

### 改进

- 精简英文界面的 VPN 状态描述：去掉 `endpoint` 字段并将 `median` 改为 `latency`（`VPN status: XX% success · latency X.X s`）。

### Improved

- Simplified the English VPN status label by removing `endpoint` and replacing `median` with `latency` (`VPN status: XX% success · latency X.X s`).

### 验证

- 核心检查（`VBeepCoreChecks`）、`-warnings-as-errors` 严格构建、release 打包与代码签名验证均通过。

### Verification

- Core checks (`VBeepCoreChecks`), a `-warnings-as-errors` build, release packaging, and code-signature verification all passed.

[1.8.4]: https://github.com/emotionalKode/VBeep/compare/v1.8.3...v1.8.4

## [1.8.3] - 2026-12-06

### 改进

- 将“健康窗口 / Health window”文案调整为“VPN健康度 / VPN status”。
- 修复菜单栏弹窗详情卡片中较长英文文本超出容器框架的问题，统一支持多行自动换行与垂直自适应。

### Improved

- Renamed the "Health window" label to "VPN status" (and "健康窗口" to "VPN健康度").
- Fixed long English detail lines overflowing the popover card frame by enabling uniform multi-line wrapping and vertical sizing in `connectionDetails`.

### 验证

- 核心检查（`VBeepCoreChecks`）、`-warnings-as-errors` 严格构建、release 打包与代码签名验证均通过。

### Verification

- Core checks (`VBeepCoreChecks`), a `-warnings-as-errors` build, release packaging, and code-signature verification all passed.

[1.8.3]: https://github.com/emotionalKode/VBeep/compare/v1.8.2...v1.8.3

## [1.8.2] - 2026-12-06

### 修复

- 修复首次打开菜单栏弹窗或设置窗口时“液态玻璃”效果未能完全生效的问题：在展示前先激活应用并完成视图预布局，并在弹窗展示回调中确保窗口成为 Key Window 后刷新布局。

### Fixed

- Fixed an issue where Liquid Glass effects were not fully applied on the first presentation of the menu-bar popover or Settings window by activating the app and pre-laying out views before showing, and ensuring the popover window becomes key and refreshes layout in `popoverDidShow`.

### 验证

- 核心检查（`VBeepCoreChecks`）、`-warnings-as-errors` 严格构建、release 打包与代码签名验证均通过。

### Verification

- Core checks (`VBeepCoreChecks`), a `-warnings-as-errors` build, release packaging, and code-signature verification all passed.

[1.8.2]: https://github.com/emotionalKode/VBeep/compare/v1.8.1...v1.8.2

## [1.8.1] - 2026-12-06

### 新增

- 在菜单栏弹窗首页左下角增加当前应用版本号显示（如 `v1.8.1`），与右下角作者署名对齐。

### Added

- Added the current app version label (such as `v1.8.1`) to the bottom-left corner of the menu-bar popover footer, aligned with the author credit on the right.

### 验证

- 核心检查（`VBeepCoreChecks`）、`-warnings-as-errors` 严格构建、release 打包与代码签名验证均通过。

### Verification

- Core checks (`VBeepCoreChecks`), a `-warnings-as-errors` build, release packaging, and code-signature verification all passed.

[1.8.1]: https://github.com/emotionalKode/VBeep/compare/v1.8.0...v1.8.1

## [1.8.0] - 2026-12-05

### 新增

- 为前端界面引入 macOS 26+ 原生 Liquid Glass 玻璃视觉效果，覆盖菜单栏状态弹窗与设置窗口。
- 新增统一玻璃视觉样式层（`GlassStyle`），在 macOS 26+ 上使用 `glassEffect`、`GlassEffectContainer`、`.buttonStyle(.glass)` 与 `NSGlassEffectView` 窗口背景，在 macOS 13–15 及“降低透明度”模式下自动平滑回退。
- 菜单栏弹窗升级状态灯微染色玻璃徽章、接口玻璃胶囊、下载/上传玻璃速率卡片、轻通透吞吐曲线与连接详情卡片，以及底部横向交互式玻璃按钮。
- 设置窗口升级为透明标题栏、支持拖拽背景移动的分组玻璃卡片布局，并自适应内容高度。

### Added

- Adopted native macOS 26+ Liquid Glass styling across the menu-bar popover and Settings window.
- Added a shared glass styling layer (`GlassStyle`) using `glassEffect`, `GlassEffectContainer`, `.buttonStyle(.glass)`, and `NSGlassEffectView` on macOS 26+, with automatic fallback on macOS 13–15 and when Reduce Transparency is enabled.
- Upgraded the menu-bar popover with tinted glass status badges, a glass interface capsule, glass download/upload speed cards, clear-glass chart and detail surfaces, and horizontal interactive glass action buttons.
- Redesigned the Settings window with a transparent titlebar, window-background dragging, grouped glass section cards, and automatic preferred-content sizing.

### 验证

- 核心检查（`VBeepCoreChecks`）、`-warnings-as-errors` 严格构建、release 打包与代码签名验证均通过。

### Verification

- Core checks (`VBeepCoreChecks`), a `-warnings-as-errors` build, release packaging, and code-signature verification all passed.

[1.8.0]: https://github.com/emotionalKode/VBeep/compare/v1.7.2...v1.8.0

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
