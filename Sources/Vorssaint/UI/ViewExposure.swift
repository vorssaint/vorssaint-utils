// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

extension NSView {
    /// Whether anyone can see this view: neither it nor a view around it is
    /// hidden, and its window is open and not fully covered. Decorations move
    /// only while this holds. `NSWindow.didChangeOcclusionStateNotification`,
    /// `viewDidHide` and `viewDidUnhide` tell when it may have changed.
    var isExposed: Bool {
        !isHiddenOrHasHiddenAncestor && window?.isVisible == true
            && window?.occlusionState.contains(.visible) == true
    }
}
