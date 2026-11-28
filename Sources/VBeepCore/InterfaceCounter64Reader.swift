import Darwin
import Foundation

public struct InterfaceCounters: Equatable, Sendable {
    public let receivedBytes: UInt64
    public let sentBytes: UInt64

    public init(receivedBytes: UInt64, sentBytes: UInt64) {
        self.receivedBytes = receivedBytes
        self.sentBytes = sentBytes
    }
}

public enum InterfaceCounter64Reader {
    public static func read() -> [String: InterfaceCounters] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0

        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0,
              length > 0 else {
            return [:]
        }

        var buffer = [UInt8](repeating: 0, count: length)
        guard buffer.withUnsafeMutableBytes({ bytes in
            sysctl(&mib, u_int(mib.count), bytes.baseAddress, &length, nil, 0)
        }) == 0 else {
            return [:]
        }

        var counters: [String: InterfaceCounters] = [:]
        var offset = 0

        while offset + MemoryLayout<if_msghdr>.size <= length {
            let messageLength = buffer.withUnsafeBytes {
                Int($0.load(fromByteOffset: offset, as: UInt16.self))
            }
            guard messageLength > 0, offset + messageLength <= length else {
                break
            }

            let messageType = buffer.withUnsafeBytes {
                $0.load(
                    fromByteOffset: offset + MemoryLayout<UInt16>.size + 1,
                    as: UInt8.self
                )
            }

            if messageType == UInt8(RTM_IFINFO2),
               messageLength >= MemoryLayout<if_msghdr2>.size {
                var message = if_msghdr2()
                withUnsafeMutableBytes(of: &message) { destination in
                    buffer.withUnsafeBytes { source in
                        destination.copyBytes(
                            from: UnsafeRawBufferPointer(
                                rebasing: source[
                                    offset..<offset + MemoryLayout<if_msghdr2>.size
                                ]
                            )
                        )
                    }
                }

                var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                let resolvedName = nameBuffer.withUnsafeMutableBufferPointer {
                    if_indextoname(UInt32(message.ifm_index), $0.baseAddress)
                }
                if resolvedName != nil {
                    let name = String(cString: nameBuffer)
                    counters[name] = InterfaceCounters(
                        receivedBytes: message.ifm_data.ifi_ibytes,
                        sentBytes: message.ifm_data.ifi_obytes
                    )
                }
            }

            offset += messageLength
        }

        return counters
    }
}
