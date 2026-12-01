// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum TrackpadGuardSupport {
    /// Uses the shared app picker identities. Wine's temporary executable path
    /// changes at launch, so selected .exe paths also match by file name.
    static func matches(apps: [String], identities: [String], executablePath: String?) -> Bool {
        let selected = Set(apps)
        if identities.contains(where: selected.contains) { return true }
        guard let executablePath else { return false }
        let name = URL(fileURLWithPath: executablePath).lastPathComponent.lowercased()
        guard name.hasSuffix(".exe") else { return false }
        return apps.contains {
            $0.hasPrefix("/") && URL(fileURLWithPath: $0).lastPathComponent.lowercased() == name
        }
    }

    static func shouldIgnore(enabled: Bool, selectedAppInFront: Bool,
                             mousePresent: Bool, sessionActive: Bool, awake: Bool) -> Bool {
        enabled && selectedAppInFront && mousePresent && sessionActive && awake
    }

    /// An explicit system preference changed during a lease wins over the
    /// captured baseline. A runtime value of 0 already restored usable input.
    static func restorationTarget(original: Int, current: Int,
                                  savedAtCapture: Int?, savedNow: Int?) -> Int? {
        guard current == 1 else { return nil }
        if savedAtCapture != savedNow, let savedNow { return savedNow }
        return original
    }

    /// Transport is not enough: a built-in trackpad also conforms to Mouse,
    /// and a virtual mouse must not make the user's only trackpad unusable.
    static func isExternalMouse(conformsToMouse: Bool, builtIn: Bool,
                                accelerationType: String?, transport: String?) -> Bool {
        guard conformsToMouse, !builtIn, accelerationType != "HIDTrackpadAcceleration",
              let transport else { return false }
        return ["usb", "bluetooth", "bluetooth low energy"].contains(transport.lowercased())
    }
}

/// The service's actual lease boundary, injectable without changing live input
/// in unit tests. Blocking startup, heartbeat, and normal teardown run on a
/// serial worker queue so the main run loop never stalls waiting on the helper.
/// Failure latches until an explicit preference sync retries it.
protocol TrackpadGuardLeaseHandle: AnyObject {
    func heartbeat() -> Bool
    func stop() -> Bool
}

final class TrackpadGuardSession {
    private let acquire: (@escaping () -> Bool) -> TrackpadGuardLeaseHandle?
    private let recover: () -> Bool
    private let workQueue: DispatchQueue
    private let notifyQueue: DispatchQueue
    private let onChange: (() -> Void)?
    private let lock = NSLock()
    private var desired = false
    private var generation: UInt64 = 1
    private var startingGeneration: UInt64?
    private var activeGeneration: UInt64 = 0
    private var lease: TrackpadGuardLeaseHandle?
    private var heartbeatInFlight = false
    private var restored = true
    private var _failed = false

    var isIgnoring: Bool { lock.withLock { lease != nil } }
    var failed: Bool { lock.withLock { _failed } }

    init(workQueue: DispatchQueue = DispatchQueue(label: "com.vorssaint.trackpad-guard.lease", qos: .userInitiated),
         notifyQueue: DispatchQueue = .main,
         recover: @escaping () -> Bool = { true },
         onChange: (() -> Void)? = nil,
         acquire: @escaping (@escaping () -> Bool) -> TrackpadGuardLeaseHandle?) {
        self.workQueue = workQueue
        self.notifyQueue = notifyQueue
        self.recover = recover
        self.onChange = onChange
        self.acquire = acquire
    }

    func update(shouldIgnore: Bool) {
        guard shouldIgnore else { stopAsync(); return }
        let startGen: UInt64? = lock.withLock {
            desired = true
            guard !_failed, lease == nil, startingGeneration == nil else { return nil }
            generation &+= 1
            startingGeneration = generation
            return generation
        }
        guard let startGen else { return }
        workQueue.async { [weak self] in
            self?.runStart(generation: startGen)
        }
    }

    func heartbeat() {
        let target: (TrackpadGuardLeaseHandle, UInt64)? = lock.withLock {
            guard let lease, !heartbeatInFlight else { return nil }
            heartbeatInFlight = true
            return (lease, activeGeneration)
        }
        guard let (activeLease, gen) = target else { return }
        workQueue.async { [weak self] in
            self?.runHeartbeat(lease: activeLease, generation: gen)
        }
    }

    func stopAsync() {
        let activeLease: TrackpadGuardLeaseHandle? = lock.withLock {
            let hadWork = desired || lease != nil || startingGeneration != nil
            desired = false
            if hadWork { generation &+= 1 }
            startingGeneration = nil
            let current = lease
            lease = nil
            return current
        }
        guard let activeLease else { return }
        workQueue.async { [weak self] in
            let ok = activeLease.stop()
            self?.finishStop(ok: ok)
        }
    }

    @discardableResult
    func stopAndWait() -> Bool {
        let activeLease: TrackpadGuardLeaseHandle? = lock.withLock {
            let hadWork = desired || lease != nil || startingGeneration != nil
            desired = false
            if hadWork { generation &+= 1 }
            startingGeneration = nil
            let current = lease
            lease = nil
            return current
        }
        return workQueue.sync {
            if let activeLease {
                let ok = activeLease.stop()
                lock.withLock {
                    restored = ok
                    if !ok { _failed = true }
                }
            }
            return lock.withLock { restored }
        }
    }

    func recoverPending() {
        let shouldCheck = lock.withLock { lease == nil && startingGeneration == nil && !_failed }
        guard shouldCheck else { return }
        workQueue.async { [weak self] in
            guard let self else { return }
            let stillIdle = self.lock.withLock {
                self.lease == nil && self.startingGeneration == nil && !self._failed
            }
            guard stillIdle else { return }
            guard !self.recover() else { return }
            let changed = self.lock.withLock { () -> Bool in
                guard !self._failed else { return false }
                self._failed = true
                return true
            }
            if changed { self.notifyChange() }
        }
    }

    func retry() {
        lock.withLock {
            guard lease == nil else { return }
            _failed = false
            restored = true
        }
    }

    func waitForIdle() {
        workQueue.sync {}
    }

    private func isStale(generation gen: UInt64) -> Bool {
        lock.withLock { generation != gen || !desired || _failed }
    }

    private func runStart(generation gen: UInt64) {
        if isStale(generation: gen) {
            lock.withLock {
                if startingGeneration == gen { startingGeneration = nil }
            }
            return
        }
        let acquired = acquire { [weak self] in self?.isStale(generation: gen) ?? true }
        let disposition: (staleLease: TrackpadGuardLeaseHandle?, changed: Bool) = lock.withLock {
            if startingGeneration == gen { startingGeneration = nil }
            if generation != gen || !desired || _failed {
                return (acquired, false)
            }
            if let acquired {
                lease = acquired
                activeGeneration = gen
                return (nil, true)
            }
            _failed = true
            return (nil, true)
        }
        if let staleLease = disposition.staleLease {
            let ok = staleLease.stop()
            let failedNow = lock.withLock { () -> Bool in
                guard !ok else { return false }
                restored = false
                let wasFailed = _failed
                _failed = true
                return !wasFailed
            }
            if failedNow { notifyChange() }
            return
        }
        if disposition.changed { notifyChange() }
    }

    private func runHeartbeat(lease activeLease: TrackpadGuardLeaseHandle, generation gen: UInt64) {
        let stillActive = lock.withLock { () -> Bool in
            guard lease === activeLease && activeGeneration == gen else {
                heartbeatInFlight = false
                return false
            }
            return true
        }
        guard stillActive else { return }
        let alive = activeLease.heartbeat()
        if alive {
            lock.withLock { heartbeatInFlight = false }
            return
        }
        let shouldStop = lock.withLock { () -> Bool in
            heartbeatInFlight = false
            guard lease === activeLease && activeGeneration == gen else { return false }
            lease = nil
            generation &+= 1
            _failed = true
            return true
        }
        guard shouldStop else { return }
        let ok = activeLease.stop()
        lock.withLock { restored = ok }
        notifyChange()
    }

    private func finishStop(ok: Bool) {
        let failedNow = lock.withLock { () -> Bool in
            restored = ok
            guard !ok else { return false }
            let wasFailed = _failed
            _failed = true
            return !wasFailed
        }
        if failedNow { notifyChange() }
    }

    private func notifyChange() {
        guard let onChange else { return }
        notifyQueue.async(execute: onChange)
    }
}

/// Raw MultitouchSupport contacts can still reach Vorssaint while macOS ignores
/// the native trackpad. Its own tap actions must observe the same boundary.
enum TrackpadGuardInputGate {
    private static let lock = NSLock()
    private static var active = false
    static var isActive: Bool { lock.withLock { active } }
    static func setActive(_ value: Bool) { lock.withLock { active = value } }
}
