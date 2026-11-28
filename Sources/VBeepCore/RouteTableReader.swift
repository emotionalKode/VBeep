import Foundation

public enum RouteTableReader {
    public static func read(knownInterfaces: Set<String>) -> RoutingTable {
        let output = run(
            executable: "/usr/sbin/netstat",
            arguments: ["-rn"]
        ) ?? ""
        return parse(output, knownInterfaces: knownInterfaces)
    }

    public static func parse(
        _ output: String,
        knownInterfaces: Set<String>
    ) -> RoutingTable {
        let ipv4Text = section(
            named: "Internet:",
            stoppingBefore: "Internet6:",
            in: output
        )
        let ipv6Text = section(
            named: "Internet6:",
            stoppingBefore: nil,
            in: output
        )
        let ipv4 = RouteTableParser.parse(
            ipv4Text,
            knownInterfaces: knownInterfaces,
            family: .ipv4
        )
        let ipv6 = RouteTableParser.parse(
            ipv6Text,
            knownInterfaces: knownInterfaces,
            family: .ipv6
        )

        return merge(ipv4: ipv4, ipv6: ipv6)
    }

    private static func merge(ipv4: ParsedRouteTable, ipv6: ParsedRouteTable) -> RoutingTable {
        let primary = ipv4.defaultInterfaces.first ?? ipv6.defaultInterfaces.first
        let defaults = unique(ipv4.defaultInterfaces + ipv6.defaultInterfaces)
        let counts = ipv4.interfaceRouteCounts.merging(
            ipv6.interfaceRouteCounts,
            uniquingKeysWith: +
        )

        return RoutingTable(
            primaryDefaultInterface: primary,
            defaultInterfaces: defaults,
            interfaceRouteCounts: counts
        )
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    private static func section(
        named header: String,
        stoppingBefore nextHeader: String?,
        in output: String
    ) -> String {
        var lines: [String] = []
        var collecting = false

        for rawLine in output.split(
            omittingEmptySubsequences: false,
            whereSeparator: \.isNewline
        ) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == header {
                collecting = true
                lines.append(line)
                continue
            }
            if collecting, let nextHeader, trimmed == nextHeader {
                break
            }
            if collecting {
                lines.append(line)
            }
        }

        return lines.joined(separator: "\n")
    }

    private static func run(executable: String, arguments: [String]) -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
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
            guard !data.isEmpty else {
                return nil
            }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}

private extension ParsedRouteTable {
    static let empty = ParsedRouteTable(defaultInterfaces: [], interfaceRouteCounts: [:])
}

public struct ParsedRouteTable {
    public var defaultInterfaces: [String]
    public var interfaceRouteCounts: [String: Int]

    public init(defaultInterfaces: [String], interfaceRouteCounts: [String: Int]) {
        self.defaultInterfaces = defaultInterfaces
        self.interfaceRouteCounts = interfaceRouteCounts
    }
}

public enum RouteFamily {
    case ipv4
    case ipv6
}

public enum RouteTableParser {
    public static func parse(
        _ output: String,
        knownInterfaces: Set<String>,
        family: RouteFamily
    ) -> ParsedRouteTable {
        var defaults: [String] = []
        var counts: [String: Int] = [:]

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty,
                  !line.hasPrefix("Internet"),
                  !line.hasPrefix("Destination"),
                  !line.hasPrefix("Routing tables") else {
                continue
            }

            let columns = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard columns.count >= 4 else {
                continue
            }

            let destination = columns[0]
            guard let interface = columns.dropFirst().first(where: knownInterfaces.contains) else {
                continue
            }

            counts[interface, default: 0] += 1

            if destination == "default", isMeaningfulDefault(columns: columns, family: family) {
                defaults.append(interface)
            }
        }

        var seen = Set<String>()
        let uniqueDefaults = defaults.filter { seen.insert($0).inserted }
        return ParsedRouteTable(
            defaultInterfaces: uniqueDefaults,
            interfaceRouteCounts: counts
        )
    }

    private static func isMeaningfulDefault(columns: [String], family: RouteFamily) -> Bool {
        guard family == .ipv6, columns.count > 1 else {
            return true
        }

        // macOS keeps many interface-scoped IPv6 defaults on idle utun devices.
        // A link-local gateway identifies those and must not be treated as VPN.
        return !columns[1].hasPrefix("fe80:")
    }
}
