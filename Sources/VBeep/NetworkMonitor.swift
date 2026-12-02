import Combine
import Foundation
import VBeepCore

struct ThroughputPoint: Identifiable {
    let id = UUID()
    let date: Date
    let download: Double
    let upload: Double
    let vpn: Double
    let nonVPN: Double
}

final class NetworkMonitor: ObservableObject {
    @Published private(set) var sample = NetworkSample.empty
    @Published private(set) var history: [ThroughputPoint] = []

    var onStatusSample: ((NetworkSample) -> Void)?

    private let sampler = NetworkSampler()
    private let publicInternetProbe = PublicInternetProbe()
    private let queue = DispatchQueue(label: "com.vbeep.network-monitor", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var sampledPublicInternetState = PublicInternetState.checking
    private var sampledVPNExitState = VPNExitState.notApplicable
    private var sampledVPNExitHealth: VPNExitHealthMetrics?
    private var vpnExitHealthTracker = VPNExitHealthTracker()
    private var publicProbeRunning = false
    private var nextPublicProbeDate = Date.distantPast
    private var probeStartedWhileIdle = false
    private var suppressProbeTrafficUntil = Date.distantPast
    private var lastNetworkSignature: String?
    private var latestSample = NetworkSample.empty
    private var dashboardVisible = false
    private var lastUIUpdateDate = Date.distantPast

    init() {
        start()
    }

    deinit {
        timer?.cancel()
    }

    func start() {
        guard timer == nil else {
            return
        }

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(
            deadline: .now(),
            repeating: .milliseconds(500),
            leeway: .milliseconds(80)
        )
        timer.setEventHandler { [weak self] in
            self?.collectSample()
        }
        self.timer = timer
        timer.resume()
    }

    func forceRefresh() {
        queue.async { [weak self] in
            self?.collectSample()
        }
    }

    func setDashboardVisible(_ visible: Bool) {
        dashboardVisible = visible
        lastUIUpdateDate = .distantPast
        if visible {
            sample = latestSample
        } else {
            history.removeAll()
        }
    }

    private func collectSample() {
        let now = Date()
        let rawSample = sampler.sample(settings: Preferences.current(), at: now)
        refreshProbeScheduleIfNetworkChanged(rawSample)
        startPublicProbeIfNeeded(using: rawSample, at: now)

        var nextSample = rawSample.confirmingPublicInternet(
            sampledPublicInternetState,
            vpnExitState: sampledVPNExitState,
            vpnExitHealth: sampledVPNExitHealth
        )
        if now < suppressProbeTrafficUntil,
           nextSample.hasVPNTraffic(threshold: 0) {
            nextSample = nextSample.suppressingTraffic()
        }

        DispatchQueue.main.async { [weak self] in
            self?.apply(nextSample)
        }
    }

    private func startPublicProbeIfNeeded(
        using sample: NetworkSample,
        at date: Date
    ) {
        guard !publicProbeRunning, date >= nextPublicProbeDate else {
            return
        }

        publicProbeRunning = true
        probeStartedWhileIdle = !sample.hasVPNTraffic(threshold: 0)
        if probeStartedWhileIdle {
            suppressProbeTrafficUntil = date.addingTimeInterval(5)
        }
        nextPublicProbeDate = date.addingTimeInterval(30)

        let checksVPNExit = sample.pathKind == .vpn
        let probeSignature = networkSignature(for: sample)
        publicInternetProbe.check(
            includeVPNExit: checksVPNExit
        ) { [weak self] result in
            guard let self else {
                return
            }

            self.queue.async {
                guard self.lastNetworkSignature == probeSignature else {
                    self.publicProbeRunning = false
                    self.nextPublicProbeDate = .distantPast
                    self.collectSample()
                    return
                }
                let completedAt = Date()
                if checksVPNExit,
                   result.publicInternetState == .reachable,
                   let round = result.vpnExitRound {
                    self.vpnExitHealthTracker.record(round)
                } else {
                    self.vpnExitHealthTracker.reset(isVPN: checksVPNExit)
                }
                self.sampledPublicInternetState = result.publicInternetState
                self.sampledVPNExitState = self.vpnExitHealthTracker.state
                self.sampledVPNExitHealth = self.vpnExitHealthTracker.metrics
                self.publicProbeRunning = false
                self.nextPublicProbeDate = completedAt.addingTimeInterval(
                    self.probeRetryInterval(
                        for: result,
                        shouldProbeSoon: self.vpnExitHealthTracker.shouldProbeSoon
                    )
                )
                if self.probeStartedWhileIdle {
                    self.suppressProbeTrafficUntil = completedAt.addingTimeInterval(0.8)
                }
                self.collectSample()
            }
        }
    }

    private func refreshProbeScheduleIfNetworkChanged(_ sample: NetworkSample) {
        let signature = networkSignature(for: sample)

        if let lastNetworkSignature,
           signature != lastNetworkSignature {
            sampledPublicInternetState = .checking
            vpnExitHealthTracker.reset(isVPN: sample.pathKind == .vpn)
            sampledVPNExitState = vpnExitHealthTracker.state
            sampledVPNExitHealth = vpnExitHealthTracker.metrics
            nextPublicProbeDate = .distantPast
        }
        lastNetworkSignature = signature
    }

    private func networkSignature(for sample: NetworkSample) -> String {
        [
            sample.pathKind.rawValue,
            sample.activeInterface ?? "",
            sample.physicalInterface ?? ""
        ].joined(separator: "|")
    }

    private func probeRetryInterval(
        for result: PublicInternetProbeResult,
        shouldProbeSoon: Bool
    ) -> TimeInterval {
        result.publicInternetState == .reachable
            && !shouldProbeSoon
            ? 15
            : 5
    }

    private func apply(_ nextSample: NetworkSample) {
        latestSample = nextSample
        onStatusSample?(nextSample)

        guard dashboardVisible else {
            return
        }
        guard nextSample.timestamp.timeIntervalSince(lastUIUpdateDate) >= 1 else {
            return
        }
        lastUIUpdateDate = nextSample.timestamp
        sample = nextSample
        history.append(
            ThroughputPoint(
                date: nextSample.timestamp,
                download: nextSample.downloadBytesPerSecond,
                upload: nextSample.uploadBytesPerSecond,
                vpn: nextSample.vpnBytesPerSecond,
                nonVPN: nextSample.nonVPNBytesPerSecond
            )
        )

        // Keep one minute of samples at the normal 1-second UI cadence.
        if history.count > 60 {
            history.removeFirst(history.count - 60)
        }
    }

}

extension NetworkMonitor: @unchecked Sendable {}
