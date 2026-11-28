import Foundation

public struct NettopConnectionKey: Hashable, Sendable {
    public let processName: String
    public let connection: String
    public let interfaceName: String

    public init(
        processName: String,
        connection: String,
        interfaceName: String
    ) {
        self.processName = processName
        self.connection = connection
        self.interfaceName = interfaceName
    }
}

public enum NettopAttributionParser {
    public static func parse(
        _ csv: String,
        excludedProcessNames: Set<String> = []
    ) -> [NettopConnectionKey: UInt64] {
        var currentProcess = ""
        var counters: [NettopConnectionKey: UInt64] = [:]
        var isFirstLine = true

        for rawLine in csv.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            if isFirstLine {
                isFirstLine = false
                continue
            }

            let columns = line.split(
                separator: ",",
                omittingEmptySubsequences: false
            )
            guard columns.count >= 6 else {
                continue
            }

            let connector = String(columns[1])
            let interfaceName = String(columns[2])

            if interfaceName.isEmpty {
                if let process = processName(fromSummary: connector) {
                    currentProcess = process
                }
                continue
            }

            guard !currentProcess.isEmpty,
                  !isNonNetworkInterface(interfaceName),
                  !isExcluded(
                      processName: currentProcess,
                      configured: excludedProcessNames
                  ),
                  let received = UInt64(columns[4]),
                  let sent = UInt64(columns[5]) else {
                continue
            }

            let key = NettopConnectionKey(
                processName: currentProcess,
                connection: connector,
                interfaceName: interfaceName
            )
            counters[key] = received + sent
        }

        return counters
    }

    private static func processName(fromSummary connector: String) -> String? {
        guard !connector.contains("<->"),
              let separator = connector.lastIndex(of: ".") else {
            return nil
        }

        let pid = connector[connector.index(after: separator)...]
        guard !pid.isEmpty, pid.allSatisfy(\.isNumber) else {
            return nil
        }
        return String(connector[..<separator])
    }

    private static func isNonNetworkInterface(_ name: String) -> Bool {
        ["lo0", "utun", "ppp", "ipsec", "tun", "tap", "wg"].contains {
            name.hasPrefix($0)
        }
    }

    private static func isExcluded(
        processName: String,
        configured: Set<String>
    ) -> Bool {
        let lowercased = processName.lowercased()
        let builtInMarkers = [
            "packettunnel",
            "wireguard",
            "openvpn",
            "tailscale",
            "clash",
            "mihomo",
            "sing-box",
            "v2ray",
            "xray",
            "shadowrocket",
            "vbeep",
            "nettop"
        ]
        return builtInMarkers.contains(where: lowercased.contains)
            || configured.contains { lowercased.contains($0.lowercased()) }
    }
}

public final class NettopTrafficReader {
    private var previousCounters: [NettopConnectionKey: UInt64]?
    private var previousDate: Date?

    public init() {}

    public func bytesPerSecond(at date: Date) -> Double? {
        guard let current = readCounters() else {
            return nil
        }

        defer {
            previousCounters = current
            previousDate = date
        }

        guard let previousCounters, let previousDate else {
            return 0
        }

        let elapsed = max(date.timeIntervalSince(previousDate), 0.001)
        var transferred: UInt64 = 0
        for (key, currentBytes) in current {
            let previousBytes = previousCounters[key, default: 0]
            transferred += currentBytes >= previousBytes
                ? currentBytes - previousBytes
                : currentBytes
        }
        return Double(transferred) / elapsed
    }

    private func readCounters() -> [NettopConnectionKey: UInt64]? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-c", "-L", "1", "-n", "-x"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.environment = ProcessInfo.processInfo.environment.merging(
            ["LC_ALL": "C"],
            uniquingKeysWith: { _, new in new }
        )

        do {
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let csv = String(data: data, encoding: .utf8),
                  !csv.isEmpty else {
                return nil
            }
            return NettopAttributionParser.parse(csv)
        } catch {
            return nil
        }
    }
}
