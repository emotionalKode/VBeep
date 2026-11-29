import AppKit
import Combine
import CryptoKit
import Foundation
import VBeepCore

@MainActor
final class UpdateController: ObservableObject {
    enum Phase: Equatable {
        case idle
        case checking
        case downloading
        case installing
    }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var statusMessage: String?
    @Published private(set) var statusIsError = false

    private let repository = "emotionalKode/VBeep"
    private let session: URLSession
    private var updateTask: Task<Void, Never>?

    var isBusy: Bool {
        phase != .idle
    }

    var buttonTitle: String {
        switch phase {
        case .idle:
            return L10n.text(
                "检查最新版本并升级",
                "Check & Upgrade"
            )
        case .checking:
            return L10n.text("正在检查…", "Checking…")
        case .downloading:
            return L10n.text("正在下载…", "Downloading…")
        case .installing:
            return L10n.text("正在升级…", "Updating…")
        }
    }

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 300
        session = URLSession(configuration: configuration)
        loadPreviousUpdateFailure()
    }

    deinit {
        updateTask?.cancel()
        session.invalidateAndCancel()
    }

    func checkForUpdates() {
        guard !isBusy else {
            return
        }

        statusIsError = false
        phase = .checking
        statusMessage = L10n.text(
            "正在查询 GitHub 最新版本…",
            "Checking the latest GitHub release…"
        )
        updateTask = Task { [weak self] in
            guard let self else {
                return
            }

            do {
                try await self.performManualUpdate()
            } catch is CancellationError {
                self.finishWithoutError()
            } catch {
                self.fail(with: error)
            }
        }
    }

    private func performManualUpdate() async throws {
        let local = try localAppInformation()
        let release = try await latestRelease()
        guard release.isDraft == false, release.isPrerelease == false else {
            throw UpdateFailure.invalidRelease
        }
        guard let latestVersion = release.version else {
            throw UpdateFailure.invalidReleaseVersion(release.tagName)
        }

        guard latestVersion.isNewer(than: local.version) else {
            phase = .idle
            statusIsError = false
            statusMessage = latestVersion == local.version
                ? L10n.text(
                    "已是最新版本：\(local.version)",
                    "You're on the latest version: \(local.version)"
                )
                : L10n.text(
                    "当前版本 \(local.version) 高于 GitHub 最新公开版本 \(latestVersion)",
                    "Current version \(local.version) is newer than the latest public GitHub release \(latestVersion)"
                )
            return
        }

        guard let assets = ReleasePackageSelector.packageAssets(for: release),
              assets.archive.browserDownloadURL.scheme == "https",
              assets.checksum.map({
                  $0.browserDownloadURL.scheme == "https"
              }) ?? true else {
            throw UpdateFailure.missingReleaseAssets
        }
        let destination = try validatedDestination()

        guard confirmUpgrade(
            from: local.version.description,
            to: latestVersion.description,
            releaseName: release.name
        ) else {
            phase = .idle
            statusIsError = false
            statusMessage = L10n.text("已取消升级", "Upgrade canceled")
            return
        }

        phase = .downloading
        statusMessage = L10n.text(
            "正在下载并校验 \(assets.archive.name)…",
            "Downloading and verifying \(assets.archive.name)…"
        )

        let workDirectory = try makeWorkDirectory()
        do {
            let downloadedArchive = try await download(
                assets.archive.browserDownloadURL,
                to: workDirectory
            )
            let checksumText: String?
            if let checksumURL = assets.checksum?.browserDownloadURL {
                checksumText = try await downloadChecksum(from: checksumURL)
            } else {
                checksumText = nil
            }
            try verifyChecksum(
                for: downloadedArchive,
                asset: assets.archive,
                checksumText: checksumText
            )

            let sourceApp = try extractApp(
                archive: downloadedArchive,
                into: workDirectory
            )
            let downloadedBuild = try validateDownloadedApp(
                sourceApp,
                expectedVersion: latestVersion,
                minimumBuild: local.build
            )
            try launchInstaller(
                sourceApp: sourceApp,
                destination: destination,
                workDirectory: workDirectory,
                expectedVersion: latestVersion,
                expectedBuild: downloadedBuild
            )

            phase = .installing
            statusMessage = L10n.text(
                "校验通过，VBeep 即将重启并完成升级。",
                "Verification passed. VBeep will restart to finish upgrading."
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                NSApp.terminate(nil)
            }
        } catch {
            try? FileManager.default.removeItem(at: workDirectory)
            throw error
        }
    }

    private func latestRelease() async throws -> GitHubReleaseInfo {
        guard let url = URL(
            string: "https://api.github.com/repos/\(repository)/releases/latest"
        ) else {
            throw UpdateFailure.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue(
            "application/vnd.github+json",
            forHTTPHeaderField: "Accept"
        )
        request.setValue(
            "2022-11-28",
            forHTTPHeaderField: "X-GitHub-Api-Version"
        )
        request.setValue(
            "VBeep-macOS-Manual-Updater",
            forHTTPHeaderField: "User-Agent"
        )

        let (data, response) = try await session.data(for: request)
        try validateHTTPResponse(response)
        do {
            return try JSONDecoder().decode(GitHubReleaseInfo.self, from: data)
        } catch {
            throw UpdateFailure.invalidResponse
        }
    }

    private func downloadChecksum(from url: URL) async throws -> String {
        let (data, response) = try await session.data(from: url)
        try validateHTTPResponse(response)
        guard let text = String(data: data, encoding: .utf8) else {
            throw UpdateFailure.invalidChecksum
        }
        return text
    }

    private func download(_ url: URL, to directory: URL) async throws -> URL {
        let (temporaryURL, response) = try await session.download(from: url)
        try validateHTTPResponse(response)

        let destination = directory.appendingPathComponent(
            url.lastPathComponent,
            isDirectory: false
        )
        try FileManager.default.moveItem(
            at: temporaryURL,
            to: destination
        )
        return destination
    }

    private func verifyChecksum(
        for archive: URL,
        asset: GitHubReleaseAsset,
        checksumText: String?
    ) throws {
        var expectedHashes: [String] = []
        if let checksumText {
            guard let checksumHash = ReleaseChecksum.expectedSHA256(
                from: checksumText,
                expectedFileName: asset.name
            ) else {
                throw UpdateFailure.invalidChecksum
            }
            expectedHashes.append(checksumHash)
        }

        let actual = try sha256(of: archive)

        if let digest = asset.digest {
            let prefix = "sha256:"
            guard digest.lowercased().hasPrefix(prefix) else {
                throw UpdateFailure.checksumMismatch
            }
            expectedHashes.append(
                String(digest.dropFirst(prefix.count)).lowercased()
            )
        }

        guard !expectedHashes.isEmpty,
              expectedHashes.allSatisfy({ $0 == actual }) else {
            throw UpdateFailure.checksumMismatch
        }
    }

    private func extractApp(
        archive: URL,
        into directory: URL
    ) throws -> URL {
        let extracted = directory.appendingPathComponent(
            "extracted",
            isDirectory: true
        )
        try runTool(
            "/usr/bin/ditto",
            arguments: [
                "-x",
                "-k",
                archive.path,
                extracted.path
            ]
        )

        let app = extracted.appendingPathComponent(
            "VBeep.app",
            isDirectory: true
        )
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(
            atPath: app.path,
            isDirectory: &isDirectory
        ), isDirectory.boolValue else {
            throw UpdateFailure.invalidArchive
        }
        return app
    }

    private func validateDownloadedApp(
        _ appURL: URL,
        expectedVersion: AppVersion,
        minimumBuild: Int
    ) throws -> Int {
        guard let bundle = Bundle(url: appURL),
              let bundleIdentifier = bundle.bundleIdentifier,
              bundleIdentifier == Bundle.main.bundleIdentifier,
              let shortVersion = bundle.object(
                  forInfoDictionaryKey: "CFBundleShortVersionString"
              ) as? String,
              let downloadedVersion = AppVersion(shortVersion),
              downloadedVersion == expectedVersion,
              let buildValue = bundle.object(
                  forInfoDictionaryKey: "CFBundleVersion"
              ) as? String,
              let build = Int(buildValue),
              build > minimumBuild,
              let executable = bundle.executableURL,
              FileManager.default.isExecutableFile(
                  atPath: executable.path
              ) else {
            throw UpdateFailure.invalidAppBundle
        }

        do {
            try runTool(
                "/usr/bin/codesign",
                arguments: [
                    "--verify",
                    "--deep",
                    "--strict",
                    appURL.path
                ]
            )
        } catch {
            throw UpdateFailure.invalidSignature
        }
        return build
    }

    private func localAppInformation() throws -> (
        version: AppVersion,
        build: Int
    ) {
        guard let shortVersion = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String,
        let version = AppVersion(shortVersion),
        let buildValue = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleVersion"
        ) as? String,
        let build = Int(buildValue) else {
            throw UpdateFailure.invalidLocalApp
        }
        return (version, build)
    }

    private func validatedDestination() throws -> URL {
        let destination = Bundle.main.bundleURL.standardizedFileURL
        let applicationsDirectory = URL(
            fileURLWithPath: "/Applications",
            isDirectory: true
        )
        guard destination.pathExtension == "app",
              destination.deletingLastPathComponent().standardizedFileURL
                == applicationsDirectory,
              FileManager.default.isWritableFile(
                atPath: applicationsDirectory.path
              ) else {
            throw UpdateFailure.requiresApplications
        }
        return destination
    }

    private func confirmUpgrade(
        from currentVersion: String,
        to latestVersion: String,
        releaseName: String?
    ) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.text(
            "发现 VBeep 新版本",
            "VBeep Update Available"
        )
        alert.informativeText = L10n.text(
            "当前版本：\(currentVersion)\n最新版本：\(latestVersion)\n\n将下载更新，校验文件完整性与签名，然后重启 VBeep。",
            "Current version: \(currentVersion)\nLatest version: \(latestVersion)\n\nVBeep will download the update, verify its integrity and signature, then restart."
        )
        if let releaseName, !releaseName.isEmpty {
            alert.accessoryView = NSTextField(
                labelWithString: releaseName
            )
            alert.accessoryView?.frame.size.width = 360
        }
        alert.addButton(withTitle: L10n.text("升级", "Upgrade"))
        alert.addButton(withTitle: L10n.text("取消", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func makeWorkDirectory() throws -> URL {
        let caches = FileManager.default.urls(
            for: .cachesDirectory,
            in: .userDomainMask
        )[0]
        let directory = caches
            .appendingPathComponent("com.vbeep.app", isDirectory: true)
            .appendingPathComponent("Updater", isDirectory: true)
            .appendingPathComponent(
                "update-\(UUID().uuidString)",
                isDirectory: true
            )
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: directory.path
        )
        return directory
    }

    private func launchInstaller(
        sourceApp: URL,
        destination: URL,
        workDirectory: URL,
        expectedVersion: AppVersion,
        expectedBuild: Int
    ) throws {
        let scriptURL = workDirectory.appendingPathComponent("install.zsh")
        let updateToken = UUID().uuidString
        let destinationDirectory = destination.deletingLastPathComponent()
        let stagingURL = destinationDirectory.appendingPathComponent(
            ".VBeep.update-\(updateToken).app",
            isDirectory: true
        )
        let backupURL = destinationDirectory.appendingPathComponent(
            ".VBeep.previous-\(updateToken).app",
            isDirectory: true
        )
        let logDirectory = FileManager.default.urls(
            for: .libraryDirectory,
            in: .userDomainMask
        )[0].appendingPathComponent("Logs", isDirectory: true)
        try FileManager.default.createDirectory(
            at: logDirectory,
            withIntermediateDirectories: true
        )
        let logURL = logDirectory.appendingPathComponent(
            "VBeepUpdater.log",
            isDirectory: false
        )
        let script = """
        #!/bin/zsh
        set -u

        parent_pid="$1"
        target="$2"
        source="$3"
        backup="$4"
        workdir="$5"
        expected_id="$6"
        expected_version="$7"
        expected_build="$8"
        staging="$9"
        log_file="${10}"
        failure_file="${log_file:h}/VBeepUpdateFailure.txt"

        /bin/mkdir -p "${log_file:h}"
        exec >>"$log_file" 2>&1
        print "$(date -u '+%Y-%m-%dT%H:%M:%SZ') updater started"
        print "target=$target"
        print "source=$source"
        print "expected=$expected_version ($expected_build)"

        write_failure() {
            print "$(date -u '+%Y-%m-%dT%H:%M:%SZ') failure: $1"
            print "$1" >"$failure_file"
        }

        restore_previous() {
            write_failure "$1"
            /bin/rm -rf "$staging"
            if [[ "${moved_old:-0}" -eq 1 ]]; then
                /bin/rm -rf "$target"
                if [[ -d "$backup" ]]; then
                    /bin/mv "$backup" "$target" || print "failed to restore backup"
                fi
            fi
            /usr/bin/open -n "$target" 2>/dev/null || true
            exit 1
        }

        for _ in {1..100}; do
            if ! /bin/kill -0 "$parent_pid" 2>/dev/null; then
                break
            fi
            /bin/sleep 0.2
        done
        if /bin/kill -0 "$parent_pid" 2>/dev/null; then
            /bin/kill "$parent_pid" 2>/dev/null || true
            /bin/sleep 0.5
        fi
        if /bin/kill -0 "$parent_pid" 2>/dev/null; then
            /bin/kill -9 "$parent_pid" 2>/dev/null || true
            /bin/sleep 0.5
        fi

        /usr/bin/pkill -x VBeep 2>/dev/null || true
        /bin/sleep 0.5

        moved_old=0
        /bin/rm -rf "$staging"
        if ! /usr/bin/ditto "$source" "$staging"; then
            restore_previous "unable to stage downloaded app"
        fi

        staged_id="$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$staging/Contents/Info.plist" 2>/dev/null || true)"
        staged_version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$staging/Contents/Info.plist" 2>/dev/null || true)"
        staged_build="$(/usr/bin/plutil -extract CFBundleVersion raw -o - "$staging/Contents/Info.plist" 2>/dev/null || true)"
        if [[ "$staged_id" != "$expected_id" \
            || "$staged_version" != "$expected_version" \
            || "$staged_build" != "$expected_build" ]] \
            || ! /usr/bin/codesign --verify --deep --strict "$staging"; then
            /bin/rm -rf "$staging"
            restore_previous "staged app failed identity or signature validation"
        fi

        install_ok=0
        if /bin/mv "$target" "$backup"; then
            moved_old=1
            if /bin/mv "$staging" "$target"; then
                copied_id="$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$target/Contents/Info.plist" 2>/dev/null || true)"
                copied_version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$target/Contents/Info.plist" 2>/dev/null || true)"
                copied_build="$(/usr/bin/plutil -extract CFBundleVersion raw -o - "$target/Contents/Info.plist" 2>/dev/null || true)"
                if [[ "$copied_id" == "$expected_id" \
                    && "$copied_version" == "$expected_version" \
                    && "$copied_build" == "$expected_build" ]] \
                    && /usr/bin/codesign --verify --deep --strict "$target"; then
                    install_ok=1
                fi
            fi
        fi

        if [[ "$install_ok" -eq 1 ]] && /usr/bin/open -n "$target"; then
            print "$(date -u '+%Y-%m-%dT%H:%M:%SZ') update installed"
            /bin/rm -f "$failure_file"
            /bin/rm -rf "$backup"
            cd /
            /bin/rm -rf "$workdir"
            exit 0
        fi

        restore_previous "unable to install or verify replacement app"
        """

        try script.write(
            to: scriptURL,
            atomically: true,
            encoding: .utf8
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: scriptURL.path
        )

        let bundleIdentifier = Bundle.main.bundleIdentifier ?? ""

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        process.arguments = [
            "/bin/zsh",
            scriptURL.path,
            String(ProcessInfo.processInfo.processIdentifier),
            destination.path,
            sourceApp.path,
            backupURL.path,
            workDirectory.path,
            bundleIdentifier,
            expectedVersion.description,
            String(expectedBuild),
            stagingURL.path,
            logURL.path
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            throw UpdateFailure.cannotStartInstaller
        }
    }

    private func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer {
            try? handle.close()
        }

        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 1_048_576) ?? Data()
            if data.isEmpty {
                break
            }
            hasher.update(data: data)
        }
        return hasher.finalize().map {
            String(format: "%02x", $0)
        }.joined()
    }

    private func validateHTTPResponse(_ response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse else {
            throw UpdateFailure.invalidResponse
        }
        guard (200..<300).contains(response.statusCode) else {
            throw UpdateFailure.httpStatus(response.statusCode)
        }
    }

    private func runTool(
        _ executable: String,
        arguments: [String]
    ) throws {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw UpdateFailure.toolFailed(
                output: String(data: data, encoding: .utf8) ?? ""
            )
        }
    }

    private func finishWithoutError() {
        phase = .idle
        statusIsError = false
        statusMessage = nil
    }

    private func loadPreviousUpdateFailure() {
        let failureURL = FileManager.default.urls(
            for: .libraryDirectory,
            in: .userDomainMask
        )[0]
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent(
                "VBeepUpdateFailure.txt",
                isDirectory: false
            )
        guard let message = try? String(
            contentsOf: failureURL,
            encoding: .utf8
        ).trimmingCharacters(in: .whitespacesAndNewlines),
        !message.isEmpty else {
            return
        }

        try? FileManager.default.removeItem(at: failureURL)
        statusIsError = true
        statusMessage = L10n.text(
            "上次升级未完成：\(message)",
            "Previous upgrade failed: \(message)"
        )
    }

    private func fail(with error: Error) {
        phase = .idle
        statusIsError = true
        statusMessage = L10n.text(
            "升级失败：\(error.localizedDescription)",
            "Upgrade failed: \(error.localizedDescription)"
        )
    }
}

private enum UpdateFailure: LocalizedError {
    case invalidRelease
    case invalidReleaseVersion(String)
    case invalidResponse
    case httpStatus(Int)
    case missingReleaseAssets
    case invalidChecksum
    case checksumMismatch
    case invalidArchive
    case invalidAppBundle
    case invalidSignature
    case invalidLocalApp
    case requiresApplications
    case cannotStartInstaller
    case toolFailed(output: String)

    var errorDescription: String? {
        switch self {
        case .invalidRelease:
            return L10n.text(
                "GitHub 最新 Release 不可用于升级",
                "The latest GitHub release cannot be used for upgrading"
            )
        case let .invalidReleaseVersion(tag):
            return L10n.text(
                "无法识别版本号：\(tag)",
                "Unable to parse release version: \(tag)"
            )
        case .invalidResponse:
            return L10n.text(
                "GitHub 返回了无效响应",
                "GitHub returned an invalid response"
            )
        case let .httpStatus(status):
            return L10n.text(
                "GitHub 请求失败（HTTP \(status)）",
                "GitHub request failed (HTTP \(status))"
            )
        case .missingReleaseAssets:
            return L10n.text(
                "最新 Release 缺少 macOS arm64 安装包或校验文件",
                "The latest release is missing the macOS arm64 archive or checksum"
            )
        case .invalidChecksum:
            return L10n.text(
                "更新校验文件无效",
                "The update checksum file is invalid"
            )
        case .checksumMismatch:
            return L10n.text(
                "SHA-256 校验失败，已取消升级",
                "SHA-256 verification failed; the upgrade was canceled"
            )
        case .invalidArchive:
            return L10n.text(
                "更新压缩包中没有有效的 VBeep.app",
                "The update archive does not contain a valid VBeep.app"
            )
        case .invalidAppBundle:
            return L10n.text(
                "下载的 App Bundle ID、版本或可执行文件无效",
                "The downloaded app has an invalid bundle ID, version, or executable"
            )
        case .invalidSignature:
            return L10n.text(
                "下载的 App 代码签名验证失败",
                "The downloaded app failed code signature verification"
            )
        case .invalidLocalApp:
            return L10n.text(
                "无法读取当前 VBeep 版本",
                "Unable to read the current VBeep version"
            )
        case .requiresApplications:
            return L10n.text(
                "请先将 VBeep.app 移入“应用程序”再升级",
                "Move VBeep.app to Applications before upgrading"
            )
        case .cannotStartInstaller:
            return L10n.text(
                "无法启动升级安装器",
                "Unable to start the update installer"
            )
        case let .toolFailed(output):
            let detail = output.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            return L10n.text(
                detail.isEmpty ? "系统工具执行失败" : "系统工具执行失败：\(detail)",
                detail.isEmpty
                    ? "A system tool failed"
                    : "A system tool failed: \(detail)"
            )
        }
    }
}
