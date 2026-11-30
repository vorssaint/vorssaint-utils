// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import LocalAuthentication

/// Touch ID, or the Mac's password where there is no sensor, before any
/// saved password is shown or copied. One success keeps the vault open for a
/// few minutes, and locking the Mac or quitting closes it again.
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

    func lock() { unlockedAt = nil }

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
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, _ in
            DispatchQueue.main.async {
                if success { self?.unlockedAt = self?.clock() }
                then(success)
            }
        }
    }
}
