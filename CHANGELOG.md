# Changelog

VBeep 的重要变更记录。发布页可直接使用对应版本的章节。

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
