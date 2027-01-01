// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation

/// Decides whether a lid transition should lock the screen, kept as a plain
/// function so it can be exercised without a physical lid or login session.
enum LidScreenLockSupport {
    /// Locks only on a real closed-to-open transition while the screen is still
    /// unlocked; opening the app with the lid already open or receiving repeat
    /// IOKit general-interest callbacks does nothing.
    static func shouldLock(previousClosed: Bool?, isClosed: Bool, screenLocked: Bool) -> Bool {
        previousClosed == true && !isClosed && !screenLocked
    }
}

/// Performs the actual session lock query and immediate screen lock for
/// `KeepAwakeManager`'s lock-on-lid-open option.
enum LidScreenLocker {
    static func isScreenLocked() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return KeepAwakeAutomationSupport.isScreenLocked(sessionDictionary: session)
    }

    static func lockScreen() {
        if let lock = lockScreenFunction {
            _ = lock()
        } else {
            let url = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")
            NSWorkspace.shared.openApplication(at: url,
                                               configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// SACLockScreenImmediate from the login framework, resolved once and
    /// guarded: a missing symbol falls back to the screen saver.
    private static let lockScreenFunction: (@convention(c) () -> Int32)? = {
        let path = "/System/Library/PrivateFrameworks/login.framework/login"
        guard let handle = dlopen(path, RTLD_LAZY),
              let symbol = dlsym(handle, "SACLockScreenImmediate") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) () -> Int32).self)
    }()
}
