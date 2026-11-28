import Darwin
import Foundation

public enum InterfaceReader {
    public static func read() -> [InterfaceReading] {
        let counters64 = InterfaceCounter64Reader.read()
        var firstAddress: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&firstAddress) == 0, let firstAddress else {
            return []
        }
        defer { freeifaddrs(firstAddress) }

        struct Builder {
            var isUp = false
            var addresses: [String] = []
            var receivedBytes: UInt64 = 0
            var sentBytes: UInt64 = 0
            var counterWidth: UInt64 = 0
        }

        var builders: [String: Builder] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddress

        while let current = cursor {
            let interface = current.pointee
            defer { cursor = interface.ifa_next }

            guard let rawName = interface.ifa_name else {
                continue
            }

            let name = String(cString: rawName)
            var builder = builders[name, default: Builder()]
            builder.isUp = builder.isUp
                || (interface.ifa_flags & UInt32(IFF_UP)) != 0
                && (interface.ifa_flags & UInt32(IFF_RUNNING)) != 0

            if let address = addressString(interface.ifa_addr),
               !builder.addresses.contains(address) {
                builder.addresses.append(address)
            }

            if let dataPointer = interface.ifa_data {
                let data = dataPointer.assumingMemoryBound(to: if_data.self).pointee
                builder.receivedBytes = max(builder.receivedBytes, UInt64(data.ifi_ibytes))
                builder.sentBytes = max(builder.sentBytes, UInt64(data.ifi_obytes))
                builder.counterWidth = UInt64(UInt32.max) + 1
            }

            builders[name] = builder
        }

        return builders.map { name, builder in
            let counters = counters64[name]
            return InterfaceReading(
                name: name,
                isUp: builder.isUp,
                addresses: builder.addresses,
                receivedBytes: counters?.receivedBytes ?? builder.receivedBytes,
                sentBytes: counters?.sentBytes ?? builder.sentBytes,
                counterWidth: counters == nil ? builder.counterWidth : 0
            )
        }
        .sorted { left, right in
            let leftPriority = sortPriority(for: left.name)
            let rightPriority = sortPriority(for: right.name)
            if leftPriority != rightPriority {
                return leftPriority < rightPriority
            }
            return left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
    }

    private static func addressString(_ address: UnsafeMutablePointer<sockaddr>?) -> String? {
        guard let address else {
            return nil
        }

        switch Int32(address.pointee.sa_family) {
        case AF_INET:
            var ipv4 = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                $0.pointee.sin_addr
            }
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            let result = withUnsafePointer(to: &ipv4) { pointer in
                inet_ntop(AF_INET, pointer, &buffer, socklen_t(INET_ADDRSTRLEN))
            }
            guard result != nil else {
                return nil
            }
            return String(cString: buffer)

        case AF_INET6:
            var ipv6 = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                $0.pointee.sin6_addr
            }
            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            let result = withUnsafePointer(to: &ipv6) { pointer in
                inet_ntop(AF_INET6, pointer, &buffer, socklen_t(INET6_ADDRSTRLEN))
            }
            guard result != nil else {
                return nil
            }
            return String(cString: buffer)

        default:
            return nil
        }
    }

    private static func sortPriority(for name: String) -> Int {
        if name.hasPrefix("en") {
            return 0
        }
        if ["utun", "ppp", "ipsec", "tun", "tap", "wg"].contains(where: name.hasPrefix) {
            return 1
        }
        return 2
    }
}
