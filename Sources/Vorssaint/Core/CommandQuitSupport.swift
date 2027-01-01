// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What Cmd+Q does. With the preference on it closes windows and leaves the
/// app, its menu bar icon and its background features running (issue #4993).
enum CommandQuitSupport {
    static func keepsRunning(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: DefaultsKey.keepRunningOnCommandQ)
    }

    /// Whether a window is a regular titled window that Cmd+Q should close.
    /// Borderless floating panels are dismissed only when one of them is key.
    static func closesWithCommandQ(isVisible: Bool, isTitled: Bool) -> Bool {
        isVisible && isTitled
    }
}
