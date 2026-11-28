import Foundation

public enum PublicInternetState: Equatable, Sendable {
    case checking
    case reachable
    case unreachable
}

public final class PublicInternetProbe {
    private struct Endpoint {
        let url: URL
        let responseKind: PublicInternetResponseKind
    }

    private let queue = DispatchQueue(
        label: "com.vbeep.public-internet-probe",
        qos: .utility
    )
    private let session: URLSession
    private let endpoints: [Endpoint]
    private var isRunning = false

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = 2
        configuration.timeoutIntervalForResource = 2.5
        session = URLSession(configuration: configuration)
        endpoints = [
            Endpoint(
                url: URL(string: "https://captive.apple.com/hotspot-detect.html")!,
                responseKind: .appleSuccessPage
            ),
            Endpoint(
                url: URL(string: "https://www.apple.com/library/test/success.html")!,
                responseKind: .appleSuccessPage
            ),
            Endpoint(
                url: URL(string: "https://www.cloudflare.com/cdn-cgi/trace")!,
                responseKind: .cloudflareTrace
            )
        ]
    }

    deinit {
        session.invalidateAndCancel()
    }

    public func check(
        completion: @escaping @Sendable (PublicInternetState) -> Void
    ) {
        queue.async { [weak self] in
            guard let self, !self.isRunning else {
                return
            }
            self.isRunning = true
            self.attempt(index: 0, completion: completion)
        }
    }

    private func attempt(
        index: Int,
        completion: @escaping @Sendable (PublicInternetState) -> Void
    ) {
        guard index < endpoints.count else {
            isRunning = false
            completion(.unreachable)
            return
        }

        let endpoint = endpoints[index]
        var request = URLRequest(url: endpoint.url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 2

        let task = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else {
                return
            }

            self.queue.async {
                let statusCode = (response as? HTTPURLResponse)?.statusCode
                if error == nil,
                   let statusCode,
                   PublicInternetResponseValidator.isSuccess(
                       statusCode: statusCode,
                       data: data,
                       responseKind: endpoint.responseKind
                   ) {
                    self.isRunning = false
                    completion(.reachable)
                } else {
                    self.attempt(index: index + 1, completion: completion)
                }
            }
        }
        task.resume()
    }
}

public enum PublicInternetResponseValidator {
    public static func isSuccess(
        statusCode: Int,
        data: Data?,
        responseKind: PublicInternetResponseKind = .appleSuccessPage
    ) -> Bool {
        guard (200..<400).contains(statusCode),
              let data,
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
        }
    }
}

public enum PublicInternetResponseKind {
    case appleSuccessPage
    case cloudflareTrace
}
