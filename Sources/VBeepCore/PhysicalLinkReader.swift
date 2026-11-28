import Foundation

public struct PhysicalLinkReading: Equatable, Sendable {
    public let interfaceName: String
    public let isActive: Bool?
    public let routerARPVerified: Bool?
    public let interfaceType: String?

    public init(
        interfaceName: String,
        isActive: Bool?,
        routerARPVerified: Bool?,
        interfaceType: String?
    ) {
        self.interfaceName = interfaceName
        self.isActive = isActive
        self.routerARPVerified = routerARPVerified
        self.interfaceType = interfaceType
    }

    public var isUsable: Bool? {
        guard let isActive else {
            return nil
        }
        if isActive == false || routerARPVerified == false {
            return false
        }
        return true
    }
}

public enum PhysicalLinkReader {
    public static func read(interfaceName: String) -> PhysicalLinkReading? {
        guard isValidInterfaceName(interfaceName) else {
            return nil
        }

        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/ipconfig")
        process.arguments = ["getsummary", interfaceName]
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
            guard let text = String(data: data, encoding: .utf8),
                  !text.isEmpty else {
                return nil
            }
            return PhysicalLinkParser.parse(text, interfaceName: interfaceName)
        } catch {
            return nil
        }
    }

    private static func isValidInterfaceName(_ name: String) -> Bool {
        !name.isEmpty && name.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics
                .union(CharacterSet(charactersIn: "._-"))
                .contains($0)
        }
    }
}

public enum PhysicalLinkParser {
    public static func parse(
        _ output: String,
        interfaceName: String
    ) -> PhysicalLinkReading {
        var isActive: Bool?
        var routerARPVerified: Bool?
        var interfaceType: String?

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let pieces = rawLine.split(separator: ":", maxSplits: 1)
            guard pieces.count == 2 else {
                continue
            }

            let key = pieces[0].trimmingCharacters(in: .whitespaces)
            let value = pieces[1].trimmingCharacters(in: .whitespaces)

            switch key {
            case "LinkStatusActive":
                isActive = parseBoolean(value)
            case "RouterARPVerified":
                routerARPVerified = parseBoolean(value)
            case "InterfaceType":
                interfaceType = value
            default:
                continue
            }
        }

        return PhysicalLinkReading(
            interfaceName: interfaceName,
            isActive: isActive,
            routerARPVerified: routerARPVerified,
            interfaceType: interfaceType
        )
    }

    private static func parseBoolean(_ value: String) -> Bool? {
        switch value.uppercased() {
        case "TRUE", "YES", "1":
            return true
        case "FALSE", "NO", "0":
            return false
        default:
            return nil
        }
    }
}
