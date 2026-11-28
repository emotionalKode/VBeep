import Foundation

public enum CounterMath {
    public static let defaultCounterWidth = UInt64(UInt32.max) + 1

    public static func delta(
        current: UInt64,
        previous: UInt64,
        counterWidth: UInt64 = defaultCounterWidth
    ) -> UInt64 {
        guard counterWidth > 0 else {
            return current >= previous ? current - previous : 0
        }

        if current >= previous {
            return current - previous
        }

        let wrapped = counterWidth - previous + current
        return min(wrapped, counterWidth)
    }
}
