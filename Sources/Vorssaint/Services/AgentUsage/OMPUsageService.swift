// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// Runs Oh My Pi's own quota command. Oh My Pi keeps and refreshes provider
/// credentials; Vorssaint receives only the bounded JSON usage report.
enum OMPUsageClient {
    static let timeout: TimeInterval = 30

    static func environment(for executable: URL,
                            base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        // Keep only the standard user, proxy, certificate, and telemetry-opt-out
        // variables so stray profile overrides such as PI_CODING_AGENT_DIR cannot
        // redirect the check to another OMP profile.
        let allowed = ["HOME", "USER", "LOGNAME", "TMPDIR", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY",
                       "http_proxy", "https_proxy", "all_proxy", "no_proxy", "SSL_CERT_FILE", "SSL_CERT_DIR",
                       "NODE_EXTRA_CA_CERTS", "DO_NOT_TRACK", "DISABLE_TELEMETRY"]
        var result = base.filter { allowed.contains($0.key) }
        result["PATH"] = ([executable.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin"]
            + [base["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":")
        result["LANG"] = "en_US.UTF-8"
        return result
    }

    static func fetch(executable: URL, cancellation: BoundedProcessCancellation) -> Result<[OMPUsageReading], OMPUsageError> {
        let environment = environment(for: executable)
        let result = BoundedProcessRunner.run(executable.path,
            ["usage", "--json", "--no-extensions"], timeout: timeout, maxOutputBytes: 4 * 1024 * 1024,
            environment: environment, cancellation: cancellation)
        if cancellation.isCancelled { return .failure(.cancelled) }
        guard !result.timedOut, result.status == 0 else { return .failure(.unavailable) }
        guard let readings = OMPUsageParser.readings(result.output, observedAt: Date()) else {
            return .failure(.invalidResponse)
        }
        return .success(readings)
    }
}

/// Account limits checked only while the AI page uses them. The last good
/// readings survive a command or network failure.
final class OMPUsageService: ObservableObject {
    static let shared = OMPUsageService()

    @Published private(set) var configured = false
    @Published private(set) var checking = false
    @Published private(set) var failure: OMPUsageError?
    @Published private(set) var readings: [OMPUsageReading] = []

    private static let refreshInterval: TimeInterval = 5 * 60
    private static let renewedInterval: TimeInterval = 60
    private static let retryInterval: TimeInterval = 5 * 60
    private static let settledRetry: TimeInterval = 30 * 60

    private let queue = DispatchQueue(label: "com.vorssaint.omp-limits", qos: .utility)
    private var timer: Timer?
    private var cancellation: BoundedProcessCancellation?
    private var request = 0
    private var attempted = Date.distantPast
    private var visible = false

    private var monitoringEnabled: Bool {
        NotchAgentSupport.isEnabled() && NotchAgentSupport.providers().contains(.omp)
    }

    private init() {
        configured = monitoringEnabled && OMPCLI.executable() != nil
    }

    var isEnabled: Bool {
        configured && monitoringEnabled
    }

    func synchronize() {
        guard monitoringEnabled else {
            cancel()
            configured = false
            failure = nil
            readings = []
            AgentUsageService.shared.clearOMPAccounts()
            syncTimer()
            return
        }
        let previous = configured
        configured = OMPCLI.executable() != nil
        guard configured else {
            cancel()
            failure = .missing
            readings = []
            AgentUsageService.shared.clearOMPAccounts()
            syncTimer()
            return
        }
        if !previous {
            cancel()
            readings = []
            failure = nil
            AgentUsageService.shared.clearOMPAccounts()
        }
        syncTimer()
        if visible { refresh() }
    }

    func pageDidAppear(preview: Bool = false) {
        if !preview { visible = true }
        synchronize()
    }

    func pageDidDisappear() {
        visible = false
        syncTimer()
    }

    func pause() {
        visible = false
        cancel()
        syncTimer()
    }

    func refresh(force: Bool = false, now: Date = Date()) {
        guard isEnabled, !checking, force || NotchAgentSupport.limitsInUse(pageShown: visible) else { return }
        if !force {
            let renewed = readings.contains { reading in
                reading.limits.windows.contains {
                    $0.resetsAt.map { $0 > reading.limits.observedAt && $0 <= now } ?? false
                }
            }
            let wait: TimeInterval
            switch failure {
            case nil: wait = renewed ? Self.renewedInterval : Self.refreshInterval
            case .unavailable?, .cancelled?: wait = Self.retryInterval
            case .missing?, .invalidResponse?: wait = Self.settledRetry
            }
            guard now.timeIntervalSince(attempted) >= wait else { return }
        }
        attempted = now
        guard let executable = OMPCLI.executable() else {
            configured = false
            failure = .missing
            readings = []
            AgentUsageService.shared.clearOMPAccounts()
            syncTimer()
            return
        }
        start(executable)
    }

    private func start(_ executable: URL) {
        checking = true
        failure = nil
        request += 1
        let request = request
        let cancellation = BoundedProcessCancellation()
        self.cancellation = cancellation
        queue.async { [weak self] in
            let result = OMPUsageClient.fetch(executable: executable, cancellation: cancellation)
            DispatchQueue.main.async {
                guard let self, self.request == request else { return }
                self.cancellation = nil
                self.checking = false
                switch result {
                case .success(let readings):
                    self.readings = readings
                    self.failure = nil
                    AgentUsageService.shared.noteOMPAccounts(readings)
                case .failure(.cancelled):
                    self.attempted = .distantPast
                case .failure(let failure):
                    self.failure = failure
                }
            }
        }
    }

    private func cancel() {
        request += 1
        cancellation?.cancel()
        cancellation = nil
        checking = false
        attempted = .distantPast
    }

    private func syncTimer() {
        guard visible, isEnabled else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
