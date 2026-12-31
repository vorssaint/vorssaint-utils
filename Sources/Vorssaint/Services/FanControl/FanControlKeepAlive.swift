// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Keeps the helper's heartbeat going while the main thread is briefly busy.
///
/// The regular heartbeat runs on the main run loop, so a stall longer than
/// `FanControlPolicy.heartbeatLimit` looked like a dead app and handed the fans
/// back while the Mac was under load. This only fills in for a silent main
/// thread, and only for `mainThreadGrace`: an app that stays hung cannot offer
/// a way back to System, so the helper's own limit must still end its session.
final class FanControlKeepAlive {
    static let interval: TimeInterval = 2
    static let mainThreadGrace: TimeInterval = 30

    private let queue = DispatchQueue(label: "com.vorssaint.fan-control.keep-alive",
                                      qos: .userInitiated)
    private let lock = NSLock()
    private let interval: TimeInterval
    private let uptime: () -> TimeInterval
    private var timer: DispatchSourceTimer?
    private var beat: (() -> Void)?
    private var lastMainThreadRun: TimeInterval = 0

    init(interval: TimeInterval = FanControlKeepAlive.interval,
         uptime: @escaping () -> TimeInterval = { Foundation.ProcessInfo.processInfo.systemUptime }) {
        self.interval = interval
        self.uptime = uptime
    }

    deinit { timer?.cancel() }

    /// `beat` runs on a private queue and must not wait for the main thread.
    func start(_ beat: @escaping () -> Void) {
        lock.withLock {
            self.beat = beat
            lastMainThreadRun = uptime()
            guard timer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + interval, repeating: interval,
                           leeway: .milliseconds(200))
            timer.setEventHandler { [weak self] in self?.tick() }
            self.timer = timer
            timer.resume()
        }
    }

    func stop() {
        lock.withLock {
            timer?.cancel()
            timer = nil
            beat = nil
        }
    }

    func mainThreadDidRun() {
        lock.withLock { lastMainThreadRun = uptime() }
    }

    func tick() {
        let due: (() -> Void)? = lock.withLock {
            let silence = uptime() - lastMainThreadRun
            return silence >= interval && silence <= Self.mainThreadGrace ? beat : nil
        }
        due?()
    }
}
