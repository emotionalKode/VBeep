import Foundation
import SystemConfiguration

public enum ProxyProtocol: String, CaseIterable, Equatable, Sendable {
    case http
    case https
    case socks
    case pac
}

public struct ProxyConfiguration: Equatable, Hashable, Sendable {
    public let protocolType: ProxyProtocol
    public let host: String
    public let port: Int

    public init(protocolType: ProxyProtocol, host: String, port: Int) {
        self.protocolType = protocolType
        self.host = host
        self.port = port
    }

    public var displayName: String {
        if protocolType == .pac {
            return "PAC \(host)"
        }
        return "\(protocolType.rawValue.uppercased()) \(host):\(port)"
    }

    public static func protocolSummary(
        for configurations: [ProxyConfiguration]
    ) -> String {
        var endpoints: [String] = []
        var protocolsByEndpoint: [String: [ProxyProtocol]] = [:]

        for configuration in configurations {
            let endpoint = endpointKey(for: configuration)
            if protocolsByEndpoint[endpoint] == nil {
                endpoints.append(endpoint)
            }
            var protocols = protocolsByEndpoint[endpoint, default: []]
            if !protocols.contains(configuration.protocolType) {
                protocols.append(configuration.protocolType)
            }
            protocolsByEndpoint[endpoint] = protocols
        }

        return endpoints.compactMap { endpoint in
            guard let protocols = protocolsByEndpoint[endpoint] else {
                return nil
            }
            return protocols
                .map { $0.rawValue.uppercased() }
                .joined(separator: "/")
        }
        .joined(separator: "+")
    }

    public static func summary(
        for configurations: [ProxyConfiguration]
    ) -> String {
        var endpoints: [String] = []
        var protocolsByEndpoint: [String: [ProxyProtocol]] = [:]

        for configuration in configurations {
            let endpoint = endpointKey(for: configuration)
            if protocolsByEndpoint[endpoint] == nil {
                endpoints.append(endpoint)
            }
            var protocols = protocolsByEndpoint[endpoint, default: []]
            if !protocols.contains(configuration.protocolType) {
                protocols.append(configuration.protocolType)
            }
            protocolsByEndpoint[endpoint] = protocols
        }

        return endpoints.compactMap { endpoint in
            guard let protocols = protocolsByEndpoint[endpoint] else {
                return nil
            }
            let names = protocols
                .map { $0.rawValue.uppercased() }
                .joined(separator: "/")
            return "\(names) \(endpoint)"
        }
        .joined(separator: " · ")
    }

    private static func endpointKey(
        for configuration: ProxyConfiguration
    ) -> String {
        if configuration.protocolType == .pac {
            return configuration.host
        }
        return "\(configuration.host):\(configuration.port)"
    }
}

public enum SystemProxyReader {
    public static func read() -> [ProxyConfiguration] {
        guard let properties = SCDynamicStoreCopyProxies(nil) as? [String: Any] else {
            return []
        }
        return parse(properties)
    }

    public static func parse(_ properties: [String: Any]) -> [ProxyConfiguration] {
        var configurations: [ProxyConfiguration] = []

        appendPACProxy(
            properties: properties,
            to: &configurations
        )
        appendProxy(
            enabledKey: "HTTPEnable",
            hostKey: "HTTPProxy",
            portKey: "HTTPPort",
            protocolType: .http,
            properties: properties,
            to: &configurations
        )
        appendProxy(
            enabledKey: "HTTPSEnable",
            hostKey: "HTTPSProxy",
            portKey: "HTTPSPort",
            protocolType: .https,
            properties: properties,
            to: &configurations
        )
        appendProxy(
            enabledKey: "SOCKSEnable",
            hostKey: "SOCKSProxy",
            portKey: "SOCKSPort",
            protocolType: .socks,
            properties: properties,
            to: &configurations
        )

        return configurations
    }

    private static func appendPACProxy(
        properties: [String: Any],
        to configurations: inout [ProxyConfiguration]
    ) {
        if boolValue(properties["ProxyAutoConfigEnable"]),
           let url = properties["ProxyAutoConfigURLString"] as? String,
           !url.isEmpty {
            configurations.append(
                ProxyConfiguration(
                    protocolType: .pac,
                    host: url,
                    port: 0
                )
            )
            return
        }

        if boolValue(properties["ProxyAutoDiscoveryEnable"]) {
            configurations.append(
                ProxyConfiguration(
                    protocolType: .pac,
                    host: "WPAD",
                    port: 0
                )
            )
        }
    }

    private static func appendProxy(
        enabledKey: String,
        hostKey: String,
        portKey: String,
        protocolType: ProxyProtocol,
        properties: [String: Any],
        to configurations: inout [ProxyConfiguration]
    ) {
        guard boolValue(properties[enabledKey]),
              let host = properties[hostKey] as? String,
              !host.isEmpty,
              let port = integerValue(properties[portKey]),
              port > 0,
              port <= 65_535 else {
            return
        }

        configurations.append(
            ProxyConfiguration(
                protocolType: protocolType,
                host: host,
                port: port
            )
        )
    }

    private static func boolValue(_ value: Any?) -> Bool {
        if let number = value as? NSNumber {
            return number.boolValue
        }
        return value as? Bool ?? false
    }

    private static func integerValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber {
            return number.intValue
        }
        if let string = value as? String {
            return Int(string)
        }
        return nil
    }
}
