# VBeep

简体中文 | [English](README.en.md) | [更新日志](CHANGELOG.md)

VBeep 是一个原生 macOS 菜单栏网络状态灯：

- 直连：纯绿色圆灯；直连吞吐超过 3 KB/s 时绿色灯开始脉冲
- 公网可达且 VPN 已连接：一半直径的绿色内芯，加紫色外圈
- VPN/代理吞吐超过 3 KB/s：紫色外圈随速度脉冲；速度越高，脉冲越强、越快
- VPN 模式同时存在直连吞吐时：绿色内芯按直连速度独立脉冲，紫灯与外圈互不影响
- VPN 空闲或吞吐不超过 3 KB/s：绿色内芯与紫色外圈保持静止
- 仅启用系统 HTTP、HTTPS、SOCKS、PAC 或 WPAD 代理：使用绿色内芯与紫色外圈，估算代理吞吐超过 3 KB/s 时驱动外圈脉冲
- VPN 出口偶发失败或响应明显变慢：红色外圈闪烁，绿色内芯继续显示直连线路状态
- 基础公网可达但 Cloudflare、Google、YouTube 三个 VPN 出口目标连续两轮全部失败：红色外圈常亮，绿色内芯继续显示直连线路状态
- 直连或代理公网不可达、物理链路断开、无可用路径：灰色

点击菜单栏图标可以查看实时下载/上传速度、最近一分钟吞吐曲线、当前接口、默认路由、VPN 检测原因和公网可达状态。

紫色曲线统计 VPN 接口的下载与上传总和，因此只有一个方向有流量时也会显示；代理模式下则用 `max(物理链路吞吐 - 已归属直连吞吐, 0)` 估算，避免整条物理链路的流量都被算作代理流量。全隧道模式下，如果 VPN 工具没有正确维护 `utun` 计数，会回退到物理链路吞吐。绿色“直连”曲线通过 `nettop` 按进程、连接和接口归属字节，并排除 VPN、常见代理进程和 VBeep 自身探测流量。`nettop` 不可用时回退到物理链路吞吐。

`nettop` 使用低 CPU 模式并每 5 秒刷新。弹窗关闭后暂停图表历史和 SwiftUI 状态发布；弹窗打开时，速度卡片和曲线以 1 秒节奏更新，菜单栏状态仍每 0.5 秒检测一次。

菜单栏灯使用 `CAShapeLayer` 和 Core Animation 在系统渲染进程中运行脉冲动画；直连绿色内芯和 VPN/代理紫色外圈分别使用独立动画，吞吐都必须严格大于 3,000 B/s 才会脉冲。应用只在网络状态或吞吐档位变化时更新图层，不再逐帧设置菜单栏图片。

## 特性

- 直接读取网卡收发计数，不抓包，不需要管理员权限
- 使用 64 位接口计数器，并区分正常回绕与接口重建
- 同时解析 IPv4/IPv6 路由表
- 自动识别全隧道 VPN 和带有效地址/路由的分隧道 VPN
- 自动识别系统 HTTP、HTTPS、SOCKS、PAC 脚本和 WPAD 自动发现
- 支持 `utun`、`ppp`、`ipsec`、`tun`、`tap`、`wg`
- 自动模式排除通用 `tun`/`tap`，避免误认 Docker 或虚拟机网络；需要时可在设置中手动指定
- 自动忽略只有链路本地地址的 macOS 常驻 `utun`
- 物理 Wi‑Fi/Ethernet 链路失效时优先显示离线，不把残留 VPN 隧道算作在线
- 多网卡时检查全部可用物理链路，避免错误绑定到已断开的接口
- 使用公开 HTTPS 校验地址确认公网实际可达，欠费、运营商中断或强制门户会显示离线
- VPN 出口目标全部失败时显示红色外圈常亮，避免与普通灰灯混淆
- VPN 出口断续时显示红色外圈闪烁，并根据最近探测成功率和响应延迟展示健康明细
- 可在设置中手动指定 VPN 接口
- 可在设置中启用登录时自动启动
- 界面支持跟随系统、English 和简体中文
- 设置页显示应用版本号
- 直连与 VPN/代理灯使用 3 KB/s 脉冲阈值，小于或等于该值时保持静止
- 设置页可手动检查 GitHub 最新版本，并在校验 SHA-256、版本与代码签名后完成升级；不会自动检查或后台轮询
- 吞吐曲线用紫色显示 VPN/代理总吞吐、橙色显示当前上传、绿色显示连接级归属的直连吞吐
- 公网探测无遥测，无第三方依赖

## 环境要求

### 运行现有安装包

| 项目 | 要求 |
| --- | --- |
| 操作系统 | macOS 13.0 或更高版本 |
| 当前安装包架构 | Apple Silicon（arm64） |
| Intel Mac | 当前安装包不兼容，需要从源码构建 |
| 管理员权限 | 不需要 |
| 网络扩展或系统扩展 | 不需要 |
| 外部依赖 | 无 |

应用会使用系统自带的 `/usr/sbin/netstat`、`/usr/sbin/ipconfig` 和 `/usr/bin/nettop` 读取路由、物理链路与连接级吞吐，并通过以下公开 HTTPS 地址确认公网可达：

- `https://captive.apple.com/hotspot-detect.html`
- `https://www.apple.com/library/test/success.html`

检测到 VPN 路径时，还会额外通过以下目标确认 VPN 出口是否可用：

- `https://www.cloudflare.com/cdn-cgi/trace`
- `https://www.google.com/generate_204`
- `https://www.youtube.com/generate_204`

如果网络环境禁止访问这些地址，可能影响公网或 VPN 出口状态判断。VPN 连接、Wi‑Fi 和运营商网络必须能够正常完成相应 HTTPS 校验。

系统代理通过 macOS `SystemConfiguration` 读取。支持启用的 HTTP、HTTPS、SOCKS、PAC URL 和 WPAD 自动发现；VBeep 只检测 PAC 状态，实际代理选择由 macOS 执行。

手动升级通过 `https://api.github.com/repos/emotionalKode/VBeep/releases/latest` 查询最新公开 Release。升级器兼容独立的 `.sha256` 资产，并在该资产暂不可用时使用 GitHub API 提供的 SHA-256 摘要。替换前会结束其他遗留的 VBeep 进程，在“应用程序”内暂存并验证新包，再执行同卷替换。仅当 VBeep.app 位于“应用程序”中时，才允许下载、校验并替换当前版本；整个过程只在点击“检查最新版本并升级”后执行。

如果后台安装失败，设置页会显示原因。详细日志位于 `~/Library/Logs/VBeepUpdater.log`。

### 安装 GitHub Release

1. 从 [Releases](https://github.com/emotionalKode/VBeep/releases) 下载最新版 `VBeep-*-macOS-arm64.zip`。
2. 解压后将 `VBeep.app` 移入“应用程序”。
3. 当前发布包使用临时签名，未经过 Apple 公证；首次打开若被拦截，请右键应用并选择“打开”。

发布包同时提供 SHA-256 校验文件。校验命令：

```sh
shasum -a 256 -c VBeep-1.8.2-macOS-arm64.sha256
```

### 从源码构建

| 项目 | 要求 |
| --- | --- |
| 构建系统 | macOS 13.0 或更高版本 |
| Swift | Swift 5.9 或更高版本 |
| 开发工具 | Xcode Command Line Tools |
| 完整 Xcode | 非必需 |
| 第三方构建依赖 | 无 |

当前构建脚本会为执行构建的 Mac 生成原生架构应用：

- 在 Apple Silicon Mac 上生成 `arm64`
- 在 Intel Mac 上生成 `x86_64`
- 当前脚本尚未直接生成 Universal 2 包

应用图标源文件位于 `App/AppIconSource.jpg`。修改图标后运行：

```sh
./scripts/build_app_icon.sh
```

```sh
./scripts/build_app.sh
open dist/VBeep.app
```

构建产物位于 `dist/VBeep.app`，可以拖入“应用程序”目录。本地构建同样使用临时签名；GitHub Release 也使用临时签名，尚未经过 Apple 公证。

运行不依赖完整 Xcode 的核心检查：

```sh
swift run --disable-sandbox VBeepCoreChecks
```

## VPN 检测

自动模式按以下顺序判断：

1. 默认路由是否经过 VPN 类型接口
2. 是否存在带有效 IP 地址和路由的 VPN 类型接口
3. 是否启用了系统 HTTP、HTTPS、SOCKS、PAC 或 WPAD 代理
4. 否则使用物理默认接口作为直连路径

如果同时有直连和分隧道流量，VBeep 会在公网可达且检测到 VPN 时显示绿紫组合灯，并优先展示 VPN 接口的吞吐。需要监控特定隧道时，打开“设置”切换到“指定接口”。

VPN 应用的接口名不是固定值。`utun0`、`utun1` 等通常由 macOS 自身占用，因此 VBeep 不会仅凭接口存在就判定为 VPN。

系统代理设置已启用但没有 VPN 隧道时，VBeep 显示“代理”路径并使用绿紫灯；面板会同时列出代理协议、地址和端口。VPN 与系统代理同时存在时优先显示 VPN 路径。PAC 可以按 URL 选择直连或代理，因此紫灯和紫色曲线表示系统代理/PAC 已启用并检测到估算吞吐，并不表示所有 HTTP 流量都经过代理。

分隧道模式下，基础公网探测可能经由直连网络，因此 VBeep 会在检测到 VPN 时额外检查 VPN 出口目标。紫灯表示 VPN 路径和出口正常；基础公网仍可达但所有 VPN 出口目标连续两轮超时时，显示红色外圈常亮。最近四轮中有两轮降级时显示红色外圈闪烁。降级包括少于两个出口成功，或成功请求的中位延迟超过 `max(3 秒, 最近健康基线的两倍)`，动态阈值最高为 5.5 秒。闪烁和常亮状态恢复后都需要连续三轮健康探测才回到紫灯。

出口探测请求超时为 6 秒，资源超时为 7 秒。公网与 VPN 出口可达性在稳定时每 15 秒确认一次；出现降级、不稳定、不可达或恢复确认时每 5 秒复测，并在网络路径变化时立即重新探测。VPN 空闲时会屏蔽探测自身产生的少量流量，避免把公网测试误判为用户 VPN 吞吐。

CI 会在 macOS 15 上编译、运行核心检查、验证图标脚本并打包应用。

## 已知限制

- 只检测 macOS 已启用的系统代理，以及应用自身能够识别的 VPN 接口；浏览器或其他应用内单独配置的代理无法可靠检测。
- 代理吞吐是扣除 `nettop` 直连归属后的估算值。未知名称的代理进程可能被归入直连曲线，且 `nettop` 不可用时会保守回退到物理链路吞吐。
- PAC 的实际选择由 macOS 按 URL 执行，VBeep 不解析 PAC 内容，也不保证每个连接都经过代理。
- 自动模式依赖常见 VPN 接口类型；通用 `tun`、`tap` 或名称不可识别的 VPN 需要在设置中手动指定。
- VPN 红灯依据基础公网可达且 Cloudflare、Google、YouTube 三个出口目标全部失败；分流规则、地区限制或目标站点自身故障仍可能影响判断。

## 许可证

源代码公开可见，但保留所有权利。许可条款见 [LICENSE](LICENSE)。

---

VBeep by Bingxiang Huang
