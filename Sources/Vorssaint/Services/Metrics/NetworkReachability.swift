// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation
import Network

/// One main-queue observer shared by the menu bar, Network card and detail.
/// A working route alone cannot distinguish internet access from a captive
/// portal. A failed check cannot distinguish an outage from a blocked host.
final class NetworkReachability: ObservableObject {
    static let shared = NetworkReachability()
    static let checkIntervalSeconds = 60

    enum Status: String {
        case checking, online, unverified, offline
    }

    typealias Watch = (@escaping (NWPath.Status) -> Void) -> AnyCancellable
    typealias Probe = (@escaping (Bool) -> Void) -> AnyCancellable

    @Published private(set) var status: Status?
    private let defaults: UserDefaults
    private let workspace: NotificationCenter
    private let clock: () -> TimeInterval
    private let scheduleCheck: (TimeInterval, DispatchWorkItem) -> Void
    private let watch: Watch
    private let probe: Probe
    private var panels = Set<UUID>()
    private var powerEvents: AnyCancellable?
    private var sleeping = false
    private var observer: AnyCancellable?
    private var request: AnyCancellable?
    private var nextCheck: DispatchWorkItem?
    private var lastCheck: TimeInterval?
    private var observation = 0
    private var generation = 0

    init(defaults: UserDefaults = .standard,
         workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         scheduleCheck: @escaping (TimeInterval, DispatchWorkItem) -> Void = { delay, work in
             DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
         },
         watch: @escaping Watch = NetworkReachability.watchPath,
         probe: @escaping Probe = NetworkReachability.check) {
        self.defaults = defaults
        self.workspace = workspace
        self.clock = clock
        self.scheduleCheck = scheduleCheck
        self.watch = watch
        self.probe = probe
    }

    func setPanel(_ id: UUID, visible: Bool) {
        if visible { panels.insert(id) } else { panels.remove(id) }
        sync()
    }

    private var needed: Bool {
        defaults.bool(forKey: DefaultsKey.networkConnectionIndicator)
            && defaults.bool(forKey: AppFeature.monitorNetwork.availabilityKey)
            && (defaults.bool(forKey: DefaultsKey.menuBarNetwork) || !panels.isEmpty)
    }

    /// Called on changes to the preference, hub availability or pinned metric.
    func sync() {
        guard needed else {
            powerEvents = nil
            sleeping = false
            stopWatching()
            if status != nil { status = nil }
            return
        }
        if powerEvents == nil {
            powerEvents = workspace.publisher(for: NSWorkspace.willSleepNotification)
                .merge(with: workspace.publisher(for: NSWorkspace.didWakeNotification))
                .sink { [weak self] note in
                    self?.setSleeping(note.name == NSWorkspace.willSleepNotification)
                }
        }
        guard !sleeping, observer == nil else { return }
        if status != .checking { status = .checking }
        observation &+= 1
        observer = watch { [weak self, observation] path in
            guard let self, self.observation == observation else { return }
            self.pathChanged(path)
        }
    }

    // Uptime and the periodic timer pause during sleep. Even if macOS reports
    // the same route after waking, only a new check can confirm access.
    private func setSleeping(_ sleeping: Bool) {
        guard self.sleeping != sleeping else { return }
        self.sleeping = sleeping
        if sleeping {
            stopWatching()
            lastCheck = nil
            status = .checking
        } else {
            sync()
        }
    }

    private func stopWatching() {
        guard observer != nil else { return }
        observation &+= 1
        observer = nil
        cancelChecks()
    }

    private func cancelChecks() {
        generation &+= 1
        request = nil
        nextCheck?.cancel()
        nextCheck = nil
    }

    private func pathChanged(_ path: NWPath.Status) {
        cancelChecks()
        guard path == .satisfied else {
            status = path == .unsatisfied ? .offline : .unverified
            return
        }
        status = .checking
        // Coalesce route churn and rapidly reopening the popover.
        let elapsed = lastCheck.map { clock() - $0 } ?? .infinity
        if elapsed < 5 { schedule(after: 5 - elapsed) } else { checkNow() }
    }

    private func schedule(after seconds: TimeInterval) {
        let work = DispatchWorkItem { [weak self, generation] in
            guard let self, self.generation == generation else { return }
            self.checkNow()
        }
        nextCheck = work
        scheduleCheck(seconds, work)
    }

    private func checkNow() {
        guard needed else { sync(); return }
        lastCheck = clock()
        request = probe { [weak self, generation] reached in
            guard let self, self.generation == generation else { return }
            self.request = nil
            let result: Status = reached ? .online : .unverified
            if self.status != result { self.status = result }
            self.schedule(after: TimeInterval(Self.checkIntervalSeconds))
        }
    }

    private static func watchPath(_ update: @escaping (NWPath.Status) -> Void) -> AnyCancellable {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { update($0.status) }
        monitor.start(queue: .main)
        return AnyCancellable { monitor.cancel() }
    }

    static let endpoint = URL(string: "https://speed.cloudflare.com/__down?bytes=0")!

    static func isReachable(_ response: URLResponse?, error: Error?) -> Bool {
        guard error == nil, let http = response as? HTTPURLResponse else { return false }
        return http.url == endpoint && (200...299).contains(http.statusCode)
    }

    private static func check(_ finish: @escaping (Bool) -> Void) -> AnyCancellable {
        // Only the headers from the speed test's zero-byte latency endpoint.
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.httpMethod = "HEAD"
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 6
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: .main)
        let task = session.dataTask(with: request) { _, response, error in
            finish(isReachable(response, error: error))
        }
        task.resume()
        return AnyCancellable { session.invalidateAndCancel() }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
