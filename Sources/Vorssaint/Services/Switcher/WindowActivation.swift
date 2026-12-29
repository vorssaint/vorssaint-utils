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
    private enum Travel { case pending, arrived, finished }
    private var travel = Travel.pending
    private var onStop: (() -> Void)?
    private var preparationEnded: ((Bool) -> Void)?

    var isActive: Bool { lock.withLock { !stopped } }

    var isPreparing: Bool { lock.withLock { !writing && !stopped && travel != .finished } }

    /// Deliver the first-write decision once, even if input won the race
    /// with registration. No observer or focus request belongs to this token.
    func onPreparationEnd(_ action: @escaping (_ beganWriting: Bool) -> Void) {
        let decision: Bool? = lock.withLock {
            guard !writing, !stopped, travel != .finished else { return writing }
            preparationEnded = action
            return nil
        }
        if let decision { action(decision) }
    }

    func beginWrite() -> Bool {
        let (allowed, action): (Bool, ((Bool) -> Void)?) = lock.withLock {
            guard !stopped else { return (false, nil) }
            writing = true
            defer { preparationEnded = nil }
            return (true, preparationEnded)
        }
        action?(true)
        return allowed
    }

    func onInterruption(_ action: @escaping () -> Void) {
        let interrupted = lock.withLock {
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
        let (unwritten, action, decision) = lock.withLock {
            stopped = true
            defer { onStop = nil; preparationEnded = nil }
            return (!writing, onStop, preparationEnded)
        }
        action?()
        decision?(false)
        return unwritten
    }

    func recordArrival() {
        lock.withLock { if travel == .pending { travel = .arrived } }
    }

    /// Only the owner that finishes travel supplies the final visibility
    /// sample. Late callbacks cannot revise the decision or apply it twice.
    func finish(visible: Bool, superseded: Bool = false) -> Outcome? {
        var decision: ((Bool) -> Void)?
        let outcome: Outcome? = lock.withLock {
            guard travel != .finished else { return nil }
            decision = preparationEnded
            preparationEnded = nil
            let arrived = travel == .arrived || visible
            travel = .finished
            onStop = nil
            if superseded || !arrived { stopped = true }
            if arrived { return .committed }
            return superseded ? .superseded : .rolledBack
        }
        decision?(false)
        return outcome
    }
}
