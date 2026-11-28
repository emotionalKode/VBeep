import Foundation

public enum PublicInternetState: Equatable, Sendable {
    case checking
    case reachable
    case unreachable
}

public final class PublicInternetProbe {
    private let queue = DispatchQueue(
        label: "com.vbeep.public-internet-probe",
        qos: .utility
    )
    private let session: URLSession
    private let endpoints: [URL]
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
            URL(string: "https://captive.apple.com/hotspot-detect.html")!,
            URL(string: "https://www.apple.com/library/test/success.html")!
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
            let group = DispatchGroup()
            var anySuccess = false

            for endpoint in self.endpoints {
                var request = URLRequest(url: endpoint)
                request.httpMethod = "GET"
                request.cachePolicy = .reloadIgnoringLocalCacheData
                request.timeoutInterval = 2

                group.enter()
                let task = self.session.dataTask(with: request) {
                    [weak self] data, response, error in
                    guard let self else {
                        return
                    }

                    self.queue.async {
                        if self.isSuccessful(data: data, response: response, error: error) {
                            anySuccess = true
                        }
                        group.leave()
                    }
                }
                task.resume()
            }

            group.notify(queue: self.queue) {
                self.isRunning = false
                completion(anySuccess ? .reachable : .unreachable)
            }
        }
    }

    private func isSuccessful(
        data: Data?,
        response: URLResponse?,
        error: Error?
    ) -> Bool {
        guard error == nil,
              let httpResponse = response as? HTTPURLResponse,
              (200..<400).contains(httpResponse.statusCode),
              let data,
              let body = String(data: data, encoding: .utf8) else {
            return false
        }

        return body.localizedCaseInsensitiveContains("Success")
    }
}
