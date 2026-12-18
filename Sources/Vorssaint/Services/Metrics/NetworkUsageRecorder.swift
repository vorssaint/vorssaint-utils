// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// Records daily network usage in the background, independent of whether the
/// panel is open, and keeps it in `network-usage.json` inside the app's private
/// Application Support container.
///
/// Collects only while the Network monitor feature is installed: the timer
/// stops when it is removed, and installing it again starts from a fresh
/// baseline. Ledger state is only touched on `queue`; the published copy is
/// for the UI on the main thread.
final class NetworkUsageRecorder: ObservableObject {
    static let shared = NetworkUsageRecorder()

    @Published private(set) var ledger = NetworkUsageLedger()

    private let queue = DispatchQueue(label: "com.vorssaint.utils.network-usage", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var state = NetworkUsageLedger()
    private var loaded = false
    private var dirty = false
    private var lastSave = Date.distantPast

    private static let interval: TimeInterval = 60
    private static let saveInterval: TimeInterval = 300

    private static var fileURL: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent("network-usage.json")
    }

    /// Starts or stops collection to match the Network monitor feature. Called
    /// at launch and whenever the feature is installed or removed.
    func syncWithFeatures() {
        let collect = AppFeature.monitorNetwork.isAvailable
        queue.async { [self] in
            loadIfNeeded()
            collect ? startCollecting() : stopCollecting()
        }
    }

    /// Saves what is pending. Synchronous so it completes before the app quits.
    func stop() {
        queue.sync {
            if timer != nil { tick() }
            stopCollecting()
        }
    }

    /// Reads the counters now, so an opened panel shows up-to-date numbers.
    func refresh() {
        queue.async { [self] in
            guard timer != nil else { return }
            tick()
        }
    }

    /// Clears the history and the baseline: traffic from before the reset is
    /// never counted, even if the next counter read fails.
    func reset() {
        queue.async { [self] in
            state.resetUsage()
            dirty = true
            save(force: true)
            publish()
        }
    }

    private func startCollecting() {
        guard timer == nil else { return }
        state.clearBaseline()
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + 1, repeating: Self.interval, leeway: .seconds(10))
        source.setEventHandler { [weak self] in self?.tick() }
        timer = source
        source.resume()
    }

    private func stopCollecting() {
        timer?.cancel()
        timer = nil
        state.clearBaseline()
        save(force: true)
    }

    private func tick() {
        guard let counters = NetworkSampler.readCounters() else {
            // The bytes until the next good read cannot be placed on a day.
            state.clearBaseline()
            return
        }
        let now = Date()
        state.record(received: counters.received, sent: counters.sent,
                     interfaces: counters.interfaces, at: now)
        state.prune(today: now)
        dirty = true
        save(force: false)
        publish()
    }

    private func publish() {
        let snapshot = state
        DispatchQueue.main.async { self.ledger = snapshot }
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let url = Self.fileURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(NetworkUsageLedger.self, from: data) {
            state = decoded
        }
        publish()
    }

    private func save(force: Bool) {
        guard dirty, force || Date().timeIntervalSince(lastSave) >= Self.saveInterval,
              let url = Self.fileURL,
              PrivateFileStore.createDirectory(at: url.deletingLastPathComponent()),
              let data = try? JSONEncoder().encode(state),
              PrivateFileStore.write(data, to: url) else { return }
        dirty = false
        lastSave = Date()
    }
}
