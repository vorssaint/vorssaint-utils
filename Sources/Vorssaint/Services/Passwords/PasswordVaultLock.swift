// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import LocalAuthentication

/// Touch ID, or the Mac's password where there is no sensor, before any
/// saved password is shown or copied. One success keeps the vault open for a
/// few minutes, and locking the Mac, the window running out or quitting
/// closes it again.
final class PasswordVaultLock {
    static let shared = PasswordVaultLock()

    static let unlockWindow: TimeInterval = 5 * 60

    private var unlockedAt: TimeInterval?
    private var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    private var lockObserver: NSObjectProtocol?

    private init() {
        lockObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.lock()
        }
    }

    static func isOpen(unlockedAt: TimeInterval?, now: TimeInterval) -> Bool {
        guard let unlockedAt else { return false }
        return now >= unlockedAt && now - unlockedAt < unlockWindow
    }

    var isUnlocked: Bool { Self.isOpen(unlockedAt: unlockedAt, now: clock()) }

    /// Posted on the main thread whenever the vault closes, by hand, by the
    /// Mac locking, or by the unlock window running out, so a view that shows
    /// a password can drop it.
    static let didLock = Notification.Name("PasswordVaultLock.didLock")

    /// Moves on with every lock. An answer from Touch ID that was asked for
    /// before the latest lock is turned down when it arrives.
    private(set) var generation = 0
    private var expiry: DispatchWorkItem?

    func lock() {
        generation += 1
        unlockedAt = nil
        expiry?.cancel(); expiry = nil
        NotificationCenter.default.post(name: Self.didLock, object: self)
    }

    /// Runs `then` on the main thread with whether the person proved it is them.
    func unlock(reason: String, then: @escaping (Bool) -> Void) {
        guard !isUnlocked else { then(true); return }
        let context = LAContext()
        context.localizedFallbackTitle = ""
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            DispatchQueue.main.async { then(false) }
            return
        }
        let attempt = generation
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, _ in
            DispatchQueue.main.async {
                then(self?.finish(attempt: attempt, success: success) ?? false)
            }
        }
    }

    /// Opens the vault for an attempt only when nothing locked it since the
    /// attempt began, and closes it again once the window runs out.
    func finish(attempt: Int, success: Bool) -> Bool {
        guard success, attempt == generation else { return false }
        unlockedAt = clock()
        expiry?.cancel()
        let opened = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == opened else { return }
            self.lock()
        }
        expiry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.unlockWindow, execute: work)
        return true
    }
}
