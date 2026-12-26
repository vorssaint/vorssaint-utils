// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Locks the Mac when its lid is shut with no external display, while the
/// closed-lid mode keeps it running. With lid sleep off macOS never locks by
/// itself, so whoever opens the lid would find the session unlocked.
///
/// The lock does not pause Keep Awake, even with "Pause while the Mac is
/// locked" on: what runs behind the shut lid is why the mode is on.
/// Main thread only.
final class KeepAwakeLidLock {
    struct Environment {
        var lidClosed: () -> Bool?
        /// nil when the display list cannot be read.
        var externalDisplayConnected: () -> Bool?
        var requestLock: () -> Void
        var isScreenLocked: () -> Bool
        var after: (TimeInterval, @escaping () -> Void) -> Void
        var reportFailure: () -> Void
    }

    static let confirmDelay: TimeInterval = 0.5
    static let maximumAttempts = 10

    /// True from the lid's lock until the unlock.
    private(set) var keepsSession = false

    private let environment: Environment
    private var armed = false
    private var shutAlone = false
    private var failed = false
    /// Tells the current lock's checks from those of an earlier one.
    private var request = 0

    init(environment: Environment) {
        self.environment = environment
    }

    /// Arming with the lid already shut only notes it: the lock answers the
    /// lid closing, not the option or a session being switched on.
    func setArmed(_ armed: Bool) {
        guard armed != self.armed else { return }
        self.armed = armed
        request += 1
        keepsSession = false
        failed = false
        shutAlone = armed && isShutAlone
    }

    /// Unplugging the last display with the lid shut counts as closing it.
    func lidOrDisplaysChanged() {
        guard armed else { return }
        let wasShutAlone = shutAlone
        shutAlone = isShutAlone
        if shutAlone, !wasShutAlone {
            failed = false
            // Set first: the lock is announced before it can be confirmed.
            keepsSession = true
            lock(attemptsLeft: Self.maximumAttempts)
        } else if !shutAlone, failed {
            failed = false
            environment.reportFailure()
        }
    }

    func screenUnlocked() {
        keepsSession = false
    }

    /// An unreadable display list counts as none: a needless lock costs one
    /// unlock, a missed one leaves the Mac open.
    private var isShutAlone: Bool {
        environment.lidClosed() == true && environment.externalDisplayConnected() != true
    }

    /// A request can be refused without a word, so the lock is confirmed with
    /// the login session and asked for again while the lid stays shut.
    private func lock(attemptsLeft: Int) {
        request += 1
        let current = request
        environment.requestLock()
        environment.after(Self.confirmDelay) { [weak self] in
            guard let self, self.armed, self.request == current, !self.environment.isScreenLocked() else { return }
            if self.shutAlone, attemptsLeft > 1 {
                self.lock(attemptsLeft: attemptsLeft - 1)
            } else {
                self.keepsSession = false
                self.failed = self.shutAlone
                // Opened between two attempts: someone is there to be told. An
                // unconfirmed first one may just have been unlocked already.
                if !self.shutAlone, attemptsLeft < Self.maximumAttempts { self.environment.reportFailure() }
            }
        }
    }
}
