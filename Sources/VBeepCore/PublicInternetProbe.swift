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
    case unreachable
}

public struct VPNExitHealthGate: Sendable {
    public let requiredConsecutiveFailures: Int
    public private(set) var consecutiveFailures = 0

    public init(requiredConsecutiveFailures: Int = 2) {
        self.requiredConsecutiveFailures = max(requiredConsecutiveFailures, 1)
    }

    public mutating func reset() {
        consecutiveFailures = 0
    }

    public mutating func confirmedState(
        observing observedState: VPNExitState,
        previousState: VPNExitState
    ) -> VPNExitState {
        switch observedState {
        case .notApplicable:
            reset()
            return .notApplicable
        case .checking:
            return previousState == .notApplicable
                ? .checking
                : previousState
        case .reachable:
            reset()
            return .reachable
        case .unreachable:
            consecutiveFailures = min(
                consecutiveFailures + 1,
                requiredConsecutiveFailures
            )
            guard consecutiveFailures >= requiredConsecutiveFailures else {
                return previousState == .notApplicable
                    ? .checking
                    : previousState
            }
            return .unreachable
        }
    }
}

public struct PublicInternetProbeResult: Equatable, Sendable {
    public let publicInternetState: PublicInternetState
    public let vpnExitState: VPNExitState

    public init(
        publicInternetState: PublicInternetState,
        vpnExitState: VPNExitState
    ) {
        self.publicInternetState = publicInternetState
        self.vpnExitState = vpnExitState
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
        private var publicReachable = false
        private var vpnExitReachable = false

        func markPublicReachable() {
            lock.lock()
            publicReachable = true
            lock.unlock()
        }

        func markVPNExitReachable() {
            lock.lock()
            vpnExitReachable = true
            lock.unlock()
        }

        func result(includeVPNExit: Bool) -> PublicInternetProbeResult {
            lock.lock()
            let publicReachable = publicReachable
            let vpnExitReachable = vpnExitReachable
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
                vpnExitState: vpnExitState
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
            let accumulator = ProbeAccumulator()
            let group = DispatchGroup()

            group.enter()
            self.probe(
                session: session,
                endpoints: self.publicEndpoints,
                onSuccess: { accumulator.markPublicReachable() },
                completion: { group.leave() }
            )

            if includeVPNExit {
                group.enter()
                self.probe(
                    session: session,
                    endpoints: self.vpnExitEndpoints,
                    onSuccess: { accumulator.markVPNExitReachable() },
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
        onSuccess: @escaping @Sendable () -> Void,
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

            let task = session.dataTask(with: request) {
                data, response, error in
                let statusCode = (response as? HTTPURLResponse)?.statusCode
                if error == nil,
                   let statusCode,
                   PublicInternetResponseValidator.isSuccess(
                       statusCode: statusCode,
                       data: data,
                       responseKind: endpoint.responseKind
                   ) {
                    onSuccess()
                }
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
