# VBeep

[简体中文](README.md) | English | [Changelog](CHANGELOG.md)

VBeep is a native macOS menu bar network status indicator:

- Direct connection: solid green lamp; the green lamp pulses when Direct traffic exceeds 3 KB/s
- Public internet reachable and VPN connected: green core at half the overall diameter with a purple outer ring
- VPN/proxy traffic above 3 KB/s: the purple outer ring pulses with throughput; higher speeds produce stronger and faster pulses
- Direct and VPN traffic at the same time: the green core pulses independently based on Direct throughput
- VPN idle or traffic at or below 3 KB/s: the green core and purple outer ring remain static
- Only an enabled system HTTP, HTTPS, SOCKS, PAC, or WPAD proxy: green core and purple outer ring, with an outer-ring pulse only when estimated proxy traffic exceeds 3 KB/s
- Intermittent VPN exit failures or clearly slower responses: blinking red outer ring while the green core continues to show Direct status
- Baseline internet reachable but every VPN exit target fails in two consecutive rounds: red outer ring, always on, while the green core continues to show Direct status
- Direct/proxy public internet unreachable, physical link down, or no usable path: gray lamp

Click the menu bar icon to view real-time download and upload speeds, a one-minute throughput chart, the active interface, default routes, VPN detection details, and public internet reachability.

The purple curve combines VPN download and upload traffic, so it remains visible when only one direction is active. In proxy mode, VBeep estimates proxy traffic as `max(physical-link throughput - attributed Direct throughput, 0)` so unrelated physical-link traffic is not automatically counted as proxy traffic. In full-tunnel mode, VBeep falls back to physical-link throughput if the VPN tool does not maintain reliable `utun` counters. The green Direct curve uses `nettop` to attribute bytes by process, connection, and interface while excluding VPN, common proxy processes, and VBeep's own probes. If `nettop` is unavailable, VBeep falls back to physical-link throughput.

`nettop` runs in low-CPU mode and refreshes every 5 seconds. Chart history and SwiftUI state publication stop while the popover is closed. While it is visible, speed cards and chart history update once per second, while the menu-bar status still samples every 0.5 seconds.

The menu-bar lamp uses `CAShapeLayer` and Core Animation, with independent animations for the Direct green core and VPN/proxy purple ring. Traffic must be strictly greater than 3,000 B/s before an animation starts. The app updates layers only when the network state or throughput band changes instead of replacing the menu-bar image on every frame.

## Features

- Reads interface byte counters directly without packet capture or administrator privileges
- Uses 64-bit interface counters and distinguishes normal rollover from interface recreation
- Parses both IPv4 and IPv6 routing tables
- Automatically detects full-tunnel and split-tunnel VPN connections
- Automatically detects system HTTP, HTTPS, SOCKS, PAC scripts, and WPAD auto-discovery
- Supports `utun`, `ppp`, `ipsec`, `tun`, `tap`, and `wg` interfaces
- Automatic mode excludes generic `tun`/`tap` devices to avoid mistaking Docker or virtual-machine networks for VPNs; they remain manually selectable
- Ignores idle macOS `utun` interfaces that only have link-local addresses
- Prioritizes offline status when the physical Wi-Fi or Ethernet link is unavailable instead of treating a stale VPN route as online
- Checks all available physical links on multi-homed Macs instead of permanently binding to one stale interface
- Uses public HTTPS checks to verify actual internet reachability, including operator outages, unpaid service, and captive portals
- Shows a solid red outer ring when every VPN exit target fails
- Shows a blinking red outer ring and recent health details when the VPN exit is intermittent or unusually slow
- Allows manual VPN interface selection in Settings
- Supports launch at login from Settings
- Interface supports System, English, and Simplified Chinese
- Settings displays the app version
- Direct and VPN/proxy pulse animations use a 3 KB/s threshold and remain static at or below it
- Manual GitHub update check in Settings; downloads only after a click and verifies SHA-256, version, and code signature before upgrading, with no automatic polling
- Throughput chart uses purple for estimated VPN/proxy throughput, orange for current upload, and green for connection-attributed Direct throughput
- Uses no analytics, telemetry, or third-party runtime dependencies

## Requirements

### Running the existing app

| Item | Requirement |
| --- | --- |
| Operating system | macOS 13.0 or later |
| Current app architecture | Apple Silicon (arm64) |
| Intel Mac | The current app is incompatible; build from source |
| Administrator privileges | Not required |
| Network or system extension | Not required |
| Runtime dependencies | None |

VBeep uses the system-provided `/usr/sbin/netstat`, `/usr/sbin/ipconfig`, and `/usr/bin/nettop` commands to read routing, physical link, and connection-level traffic state. It checks baseline public internet reachability through the following public HTTPS endpoints:

- `https://captive.apple.com/hotspot-detect.html`
- `https://www.apple.com/library/test/success.html`

When a VPN path is detected, it additionally checks VPN exit availability through:

- `https://www.cloudflare.com/cdn-cgi/trace`
- `https://www.google.com/generate_204`
- `https://www.youtube.com/generate_204`

If a network blocks these endpoints, public internet or VPN exit classification may be affected. The VPN connection, Wi-Fi network, and operator network must be able to complete the relevant HTTPS checks.

System proxy settings are read through macOS `SystemConfiguration`. Enabled HTTP, HTTPS, SOCKS, PAC URLs, and WPAD auto-discovery are supported. VBeep detects PAC state only; macOS performs the actual proxy selection.

Manual updates query `https://api.github.com/repos/emotionalKode/VBeep/releases/latest` only when the user clicks `Check & Upgrade` in Settings. The updater accepts either the standalone `.sha256` asset or the SHA-256 digest supplied by the GitHub API when the standalone asset is temporarily unavailable. Before replacement, it terminates any stale VBeep processes, stages and verifies the new app inside Applications, then performs a same-volume replacement. VBeep must be in Applications before it can download, verify, and replace the installed version.

If background installation fails, Settings shows the reason. Detailed logs are written to `~/Library/Logs/VBeepUpdater.log`.

### Install from GitHub Releases

1. Download the latest `VBeep-*-macOS-arm64.zip` from [Releases](https://github.com/emotionalKode/VBeep/releases).
2. Unzip it and move `VBeep.app` to Applications.
3. Current builds use an ad-hoc signature and are not Apple-notarized. If macOS blocks the first launch, right-click the app and choose Open.

Each release also includes a SHA-256 checksum file:

```sh
shasum -a 256 -c VBeep-1.8.1-macOS-arm64.sha256
```

### Building from source

| Item | Requirement |
| --- | --- |
| Build system | macOS 13.0 or later |
| Swift | Swift 5.9 or later |
| Development tools | Xcode Command Line Tools |
| Full Xcode | Not required |
| Third-party build dependencies | None |

The current build script produces a native-architecture app for the Mac running the build:

- Apple Silicon Mac: `arm64`
- Intel Mac: `x86_64`
- The current script does not directly produce a Universal 2 package

The application icon source is stored at `App/AppIconSource.jpg`. After replacing it, run:

```sh
./scripts/build_app_icon.sh
```

```sh
./scripts/build_app.sh
open dist/VBeep.app
```

The app is created at `dist/VBeep.app` and can be dragged into Applications. Local builds and GitHub Release builds both use an ad-hoc signature and are not Apple-notarized.

Run the core checks without a full Xcode installation:

```sh
swift run --disable-sandbox VBeepCoreChecks
```

## VPN detection

Automatic mode checks the following conditions in order:

1. Whether the default route uses a VPN-type interface
2. Whether a VPN-type interface has a usable IP address and active routes
3. Whether an HTTP, HTTPS, SOCKS, PAC, or WPAD system proxy is enabled
4. Whether a physical default interface can be used for a direct connection

When direct and split-tunnel traffic exist together, VBeep displays the green-and-purple lamp when the public internet is reachable and a VPN is detected, and prioritizes throughput from the VPN interface. To monitor a specific tunnel, open Settings and select its interface manually.

VPN interface names are not fixed. Interfaces such as `utun0` and `utun1` are commonly used by macOS itself, so VBeep does not treat an interface as a VPN solely because it exists.

When system proxy settings are enabled without a VPN tunnel, VBeep reports a Proxy path and uses the green-and-purple lamp. The popover lists proxy protocols, hosts, and ports. VPN takes precedence when both VPN and proxy settings are active. PAC can choose Direct or Proxy per URL, so the purple lamp and curve mean that system proxy/PAC settings are enabled and estimated traffic is present; they do not prove that every HTTP connection uses the proxy.

In split-tunnel mode, the baseline internet check may use the direct path, so VBeep also checks VPN exit endpoints whenever a VPN is detected. The purple ring means the VPN path and exit are healthy. A solid red ring means baseline public internet remains reachable while every VPN exit endpoint times out in two consecutive rounds. A blinking red ring means two of the last four rounds were degraded. A round is degraded when fewer than two endpoints succeed or the median successful-request latency exceeds `max(3 seconds, twice the recent healthy baseline)`, capped at 5.5 seconds. Both alarm states require three consecutive healthy rounds before returning to purple.

Exit probe requests have a 6-second timeout and a 7-second resource timeout. Public internet and VPN exit reachability are checked every 15 seconds while stable, retried every 5 seconds while degraded, unstable, unreachable, or recovering, and rechecked immediately when the network path changes. When the VPN is idle, VBeep suppresses the small amount of traffic generated by the reachability checks so they cannot be mistaken for user VPN throughput.

CI builds, runs the core checks, verifies icon generation, and packages the app on macOS 15.

## Known limitations

- VBeep detects enabled macOS system proxies and recognizable VPN interfaces. App-local or browser-local proxy settings cannot be detected reliably.
- Proxy throughput is an estimate after subtracting `nettop`-attributed Direct traffic. Proxy processes with unknown names may be included in the Direct curve, and VBeep conservatively falls back to physical-link throughput when `nettop` is unavailable.
- PAC routing is chosen by macOS per URL. VBeep does not evaluate PAC contents and does not guarantee that every connection uses a proxy.
- Automatic mode depends on common VPN interface types. Generic `tun`/`tap` or unrecognized VPN interfaces must be selected manually in Settings.
- The VPN red ring requires baseline public internet reachability plus failures from all three Cloudflare, Google, and YouTube exit targets. Split rules, regional restrictions, or failures at the destination services can still affect the result.

## License

The source code is publicly viewable, with all rights reserved. See [LICENSE](LICENSE) for details.

---

VBeep by Bingxiang Huang
