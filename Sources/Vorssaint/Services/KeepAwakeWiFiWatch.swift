// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Network

/// Main-queue only. Keep the path alive through pmset restoration, but
/// never carry a sleep request through a wake or a reconnection.
final class KeepAwakeWiFiWatch {
    var expired: (() -> Void)?
    private var minutes: Int?
    private var monitor: NWPathMonitor?
    private var grace = WiFiLossGrace()
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var expiresAt: ContinuousClock.Instant?
    private var delivered = false

    var canSleep: Bool {
        guard let expiresAt, ContinuousClock.now < expiresAt else { return false }
        return monitor?.currentPath.status == .unsatisfied
    }

    func configure(minutes: Int?) {
        guard self.minutes != minutes else { return }
        self.minutes = minutes
        guard minutes != nil else {
            stop()
            observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
            observers.removeAll()
            return
        }
        if observers.isEmpty {
            let center = NSWorkspace.shared.notificationCenter
            observers = [
                center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) {
                    [weak self] _ in self?.stop()
                },
                center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) {
                    [weak self] _ in self?.start()
                }
            ]
            start()
        } else if let monitor {
            update(monitor.currentPath)
        }
    }

    private func start() {
        guard minutes != nil, monitor == nil, !delivered else { return }
        let path = NWPathMonitor(requiredInterfaceType: .wifi)
        monitor = path
        path.pathUpdateHandler = { [weak self, weak path] value in
            guard let self, let path, self.monitor === path else { return }
            self.update(value)
        }
        path.start(queue: .main)
    }

    private func stop() {
        monitor?.cancel()
        monitor = nil
        timer?.invalidate()
        timer = nil
        grace = WiFiLossGrace()
        expiresAt = nil
        if minutes == nil { delivered = false }
    }

    private func update(_ path: NWPath) {
        timer?.invalidate()
        timer = nil
        if path.status != .unsatisfied { expiresAt = nil }
        guard !delivered, let minutes,
              let seconds = grace.update(connected: path.status == .satisfied,
                                         now: ProcessInfo.processInfo.systemUptime,
                                         minutes: minutes) else { return }
        if seconds == 0 {
            guard path.status == .unsatisfied, monitor?.currentPath.status == .unsatisfied else { return }
            delivered = true
            expiresAt = .now.advanced(by: .seconds(10))
            expired?()
            return
        }
        let next = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self, let monitor = self.monitor else { return }
            self.update(monitor.currentPath)
        }
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }
}
