// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One selection, shared by the event tap, AX work and Space travel.
/// Stopping future writes is independent of whether a visit already happened.
final class WindowActivation {
    enum Outcome { case committed, rolledBack, superseded }

    private let lock = NSLock()
    private var writing = false
    private var stopped = false
    private enum Travel: Equatable { case idle, pending, arrived, finished(Outcome) }
    private var travel = Travel.idle
    private var onStop: (() -> Void)?
    private var firstWrite: (() -> Void)?

    var isActive: Bool { lock.withLock { !stopped } }

    /// A queued shortcut can precede physical focus, but must not inherit
    /// a destination that was abandoned or rolled back.
    var carriesSelectionForward: Bool {
        lock.withLock {
            switch travel {
            case .idle: return writing
            case .pending, .arrived: return true
            case .finished(let outcome): return outcome == .committed
            }
        }
    }

    /// Cancellation leaves settlement to the owner of the provisional history.
    func onFirstWrite(_ action: @escaping () -> Void) {
        let alreadyWriting = lock.withLock {
            guard !writing, !stopped, travel == .idle else { return writing }
            firstWrite = action
            return false
        }
        if alreadyWriting { action() }
    }

    func beginWrite() -> Bool {
        let (allowed, action): (Bool, (() -> Void)?) = lock.withLock {
            guard !stopped else { return (false, nil) }
            writing = true
            defer { firstWrite = nil }
            return (true, firstWrite)
        }
        action?()
        return allowed
    }

    /// Close an abandoned selection without interrupting a write or a Space hop.
    func abandonBeforeWrite() -> Bool {
        lock.withLock {
            guard !writing, travel == .idle else { return false }
            stopped = true
            firstWrite = nil
            return true
        }
    }

    func beginTravel(onInterruption action: @escaping () -> Void) {
        let interrupted = lock.withLock {
            guard travel == .idle else { return false }
            travel = .pending
            guard !stopped else { return true }
            onStop = action
            return false
        }
        if interrupted { action() }
    }

    /// Returns true when no focus write was attempted. Never call the
    /// continuation under the lock: it can schedule completion on another lane.
    @discardableResult
    func stopWrites() -> Bool {
        let (unwritten, action) = lock.withLock {
            stopped = true
            defer { onStop = nil; firstWrite = nil }
            return (!writing, onStop)
        }
        action?()
        return unwritten
    }

    func recordArrival() {
        lock.withLock { if travel == .pending || travel == .idle { travel = .arrived } }
    }

    /// Only the owner that finishes travel supplies the final visibility
    /// sample. Late callbacks cannot revise the decision or apply it twice.
    func finish(visible: Bool, superseded: Bool = false) -> Outcome? {
        lock.withLock {
            if case .finished = travel { return nil }
            firstWrite = nil
            let arrived = travel == .arrived || visible
            let outcome: Outcome = arrived ? .committed : (superseded ? .superseded : .rolledBack)
            travel = .finished(outcome)
            onStop = nil
            if superseded || !arrived { stopped = true }
            return outcome
        }
    }
}
