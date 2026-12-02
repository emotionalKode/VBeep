import Foundation

public enum PublicInternetState: Equatable, Sendable {
    case checking
    case reachable
    case unreachable
}

public enum VPNExitState: Equatable, Sendable {
    case notApplicable
    case checking
    case reachable
    case unstable
    case unreachable
}

public struct VPNExitProbeRound: Equatable, Sendable {
    public let totalRequests: Int
    public let successfulLatencies: [TimeInterval]

    public init(
        totalRequests: Int,
        successfulLatencies: [TimeInterval]
    ) {
        let totalRequests = max(totalRequests, 0)
        self.totalRequests = totalRequests
        self.successfulLatencies = Array(
            successfulLatencies
            .filter { $0.isFinite && $0 >= 0 }
            .sorted()
            .prefix(totalRequests)
        )
    }

    public var successfulRequests: Int {
        successfulLatencies.count
    }

    public var medianLatency: TimeInterval? {
        Self.median(of: successfulLatencies)
    }

    static func median(of values: [TimeInterval]) -> TimeInterval? {
        guard !values.isEmpty else {
            return nil
        }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }
}

public struct VPNExitHealthMetrics: Equatable, Sendable {
    public let successfulRequests: Int
    public let totalRequests: Int
    public let medianLatency: TimeInterval?

    public init(
        successfulRequests: Int,
        totalRequests: Int,
        medianLatency: TimeInterval?
    ) {
        self.successfulRequests = successfulRequests
        self.totalRequests = totalRequests
        self.medianLatency = medianLatency
    }

    public var successRate: Double {
        guard totalRequests > 0 else {
            return 0
        }
        return Double(successfulRequests) / Double(totalRequests)
    }
}

public struct VPNExitHealthTracker: Sendable {
    private struct RoundRecord: Sendable {
        let round: VPNExitProbeRound
        let isHealthy: Bool
    }

    private static let windowSize = 4
    private static let baselineSampleCount = 8
    private static let minimumLatencyThreshold: TimeInterval = 3
    private static let maximumLatencyThreshold: TimeInterval = 5.5
    private static let healthyRequestCount = 2
    private static let requiredConsecutiveFailures = 2
    private static let requiredHealthyRounds = 3

    private var rounds: [RoundRecord] = []
    private var healthyLatencyBaseline: [TimeInterval] = []
    private var consecutiveFullFailures = 0
    private var consecutiveHealthyRounds = 0

    public private(set) var state = VPNExitState.notApplicable
    public private(set) var metrics: VPNExitHealthMetrics?
    public private(set) var lastRoundWasDegraded = false

    public init() {}

    public var shouldProbeSoon: Bool {
        state == .unstable
            || state == .unreachable
            || lastRoundWasDegraded
    }

    public mutating func reset(isVPN: Bool) {
        rounds.removeAll()
        healthyLatencyBaseline.removeAll()
        consecutiveFullFailures = 0
        consecutiveHealthyRounds = 0
        metrics = nil
        lastRoundWasDegraded = false
        state = isVPN ? .checking : .notApplicable
    }

    public mutating func record(_ round: VPNExitProbeRound) {
        guard round.totalRequests > 0 else {
            return
        }

        let previousState = state
        let baseline = VPNExitProbeRound.median(
            of: healthyLatencyBaseline
        ) ?? 0
        let latencyThreshold = min(
            max(
                Self.minimumLatencyThreshold,
                baseline * 2
            ),
            Self.maximumLatencyThreshold
        )
        let isHealthy = round.successfulRequests >= Self.healthyRequestCount
            && (round.medianLatency ?? .infinity) <= latencyThreshold

        rounds.append(RoundRecord(round: round, isHealthy: isHealthy))
        if rounds.count > Self.windowSize {
            rounds.removeFirst(rounds.count - Self.windowSize)
        }

        if round.successfulRequests == 0 {
            consecutiveFullFailures += 1
        } else {
            consecutiveFullFailures = 0
        }
        if isHealthy {
            consecutiveHealthyRounds += 1
            if let latency = round.medianLatency {
                healthyLatencyBaseline.append(latency)
                if healthyLatencyBaseline.count > Self.baselineSampleCount {
                    healthyLatencyBaseline.removeFirst(
                        healthyLatencyBaseline.count - Self.baselineSampleCount
                    )
                }
            }
        } else {
            consecutiveHealthyRounds = 0
        }

        lastRoundWasDegraded = !isHealthy
        refreshMetrics()

        if consecutiveFullFailures >= Self.requiredConsecutiveFailures {
            state = .unreachable
        } else if consecutiveHealthyRounds >= Self.requiredHealthyRounds {
            state = .reachable
        } else if previousState == .unreachable || previousState == .unstable {
            state = .unstable
        } else if rounds.filter({ !$0.isHealthy }).count >= 2 {
            state = .unstable
        } else if isHealthy {
            state = .reachable
        } else if previousState == .notApplicable {
            state = .checking
        }
    }

    private mutating func refreshMetrics() {
        let totalRequests = rounds.reduce(0) {
            $0 + $1.round.totalRequests
        }
        let latencies = rounds.flatMap(\.round.successfulLatencies)
        metrics = VPNExitHealthMetrics(
            successfulRequests: latencies.count,
            totalRequests: totalRequests,
            medianLatency: VPNExitProbeRound.median(of: latencies)
        )
    }
}

public struct PublicInternetProbeResult: Equatable, Sendable {
    public let publicInternetState: PublicInternetState
    public let vpnExitState: VPNExitState
    public let vpnExitRound: VPNExitProbeRound?

    public init(
        publicInternetState: PublicInternetState,
        vpnExitState: VPNExitState,
        vpnExitRound: VPNExitProbeRound? = nil
    ) {
        self.publicInternetState = publicInternetState
        self.vpnExitState = vpnExitState
        self.vpnExitRound = vpnExitRound
    }
}

public final class PublicInternetProbe {
    private static let requestTimeout: TimeInterval = 6
    private static let resourceTimeout: TimeInterval = 7

    private struct Endpoint {
        let url: URL
        let responseKind: PublicInternetResponseKind
    }

    private final class ProbeAccumulator: @unchecked Sendable {
        private let lock = NSLock()
        private let vpnExitRequestCount: Int
        private var publicReachable = false
        private var vpnExitReachable = false
        private var vpnExitLatencies: [TimeInterval] = []

        init(vpnExitRequestCount: Int) {
            self.vpnExitRequestCount = vpnExitRequestCount
        }

        func markPublicReachable() {
            lock.lock()
            publicReachable = true
            lock.unlock()
        }

        func recordVPNExit(success: Bool, latency: TimeInterval) {
            lock.lock()
            if success {
                vpnExitReachable = true
                vpnExitLatencies.append(latency)
            }
            lock.unlock()
        }

        func result(includeVPNExit: Bool) -> PublicInternetProbeResult {
            lock.lock()
            let publicReachable = publicReachable
            let vpnExitReachable = vpnExitReachable
            let vpnExitLatencies = vpnExitLatencies
            lock.unlock()

            let publicInternetState: PublicInternetState =
                publicReachable || vpnExitReachable ? .reachable : .unreachable
            let vpnExitState: VPNExitState
            if !includeVPNExit {
                vpnExitState = .notApplicable
            } else if vpnExitReachable {
                vpnExitState = .reachable
            } else {
                vpnExitState = .unreachable
            }
            return PublicInternetProbeResult(
                publicInternetState: publicInternetState,
                vpnExitState: vpnExitState,
                vpnExitRound: includeVPNExit
                    ? VPNExitProbeRound(
                        totalRequests: vpnExitRequestCount,
                        successfulLatencies: vpnExitLatencies
                    )
                    : nil
            )
        }
    }

    private let queue = DispatchQueue(
        label: "com.vbeep.public-internet-probe",
        qos: .utility
    )
    private let publicEndpoints: [Endpoint]
    private let vpnExitEndpoints: [Endpoint]
    private var isRunning = false

    public init() {
        publicEndpoints = [
            Endpoint(
                url: URL(string: "https://captive.apple.com/hotspot-detect.html")!,
                responseKind: .appleSuccessPage
            ),
            Endpoint(
                url: URL(string: "https://www.apple.com/library/test/success.html")!,
                responseKind: .appleSuccessPage
            )
        ]
        vpnExitEndpoints = [
            Endpoint(
                url: URL(string: "https://www.cloudflare.com/cdn-cgi/trace")!,
                responseKind: .cloudflareTrace
            ),
            Endpoint(
                url: URL(string: "https://www.google.com/generate_204")!,
                responseKind: .noContent
            ),
            Endpoint(
                url: URL(string: "https://www.youtube.com/generate_204")!,
                responseKind: .noContent
            )
        ]
    }

    public func check(
        completion: @escaping @Sendable (PublicInternetState) -> Void
    ) {
        check(includeVPNExit: false) { result in
            completion(result.publicInternetState)
        }
    }

    public func check(
        includeVPNExit: Bool,
        completion: @escaping @Sendable (PublicInternetProbeResult) -> Void
    ) {
        queue.async { [weak self] in
            guard let self, !self.isRunning else {
                return
            }
            self.isRunning = true
            let session = self.makeSession()
            let accumulator = ProbeAccumulator(
                vpnExitRequestCount: includeVPNExit
                    ? self.vpnExitEndpoints.count
                    : 0
            )
            let group = DispatchGroup()

            group.enter()
            self.probe(
                session: session,
                endpoints: self.publicEndpoints,
                onResult: { success, _ in
                    if success {
                        accumulator.markPublicReachable()
                    }
                },
                completion: { group.leave() }
            )

            if includeVPNExit {
                group.enter()
                self.probe(
                    session: session,
                    endpoints: self.vpnExitEndpoints,
                    onResult: { success, latency in
                        accumulator.recordVPNExit(
                            success: success,
                            latency: latency
                        )
                    },
                    completion: { group.leave() }
                )
            }

            group.notify(queue: self.queue) { [weak self] in
                session.invalidateAndCancel()
                guard let self else {
                    return
                }
                self.isRunning = false
                completion(accumulator.result(includeVPNExit: includeVPNExit))
            }
        }
    }

    private func probe(
        session: URLSession,
        endpoints: [Endpoint],
        onResult: @escaping @Sendable (Bool, TimeInterval) -> Void,
        completion: @escaping @Sendable () -> Void
    ) {
        let group = DispatchGroup()
        for endpoint in endpoints {
            group.enter()
            var request = URLRequest(url: endpoint.url)
            request.httpMethod = "GET"
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = Self.requestTimeout
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

            let startedAt = DispatchTime.now().uptimeNanoseconds
            let task = session.dataTask(with: request) {
                data, response, error in
                let statusCode = (response as? HTTPURLResponse)?.statusCode
                let isSuccess: Bool
                if error == nil, let statusCode {
                    isSuccess = PublicInternetResponseValidator.isSuccess(
                        statusCode: statusCode,
                        data: data,
                        responseKind: endpoint.responseKind
                    )
                } else {
                    isSuccess = false
                }
                let elapsed = Double(
                    DispatchTime.now().uptimeNanoseconds - startedAt
                ) / 1_000_000_000
                onResult(isSuccess, elapsed)
                group.leave()
            }
            task.resume()
        }
        group.notify(queue: queue, execute: completion)
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpShouldUsePipelining = false
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = Self.requestTimeout
        configuration.timeoutIntervalForResource = Self.resourceTimeout
        return URLSession(configuration: configuration)
    }
}

public enum PublicInternetResponseValidator {
    public static func isSuccess(
        statusCode: Int,
        data: Data?,
        responseKind: PublicInternetResponseKind = .appleSuccessPage
    ) -> Bool {
        guard (200..<400).contains(statusCode) else {
            return false
        }

        if case .noContent = responseKind {
            return statusCode == 204
        }

        guard let data,
              let body = String(data: data, encoding: .utf8) else {
            return false
        }

        let compact = body.lowercased().filter { !$0.isWhitespace }
        switch responseKind {
        case .appleSuccessPage:
            return compact.contains("<title>success</title>")
                || compact == "success"
        case .cloudflareTrace:
            return compact.contains("colo=")
        case .noContent:
            return false
        }
    }
}

public enum PublicInternetResponseKind {
    case appleSuccessPage
    case cloudflareTrace
    case noContent
}
