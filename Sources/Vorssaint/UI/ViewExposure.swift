// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

extension NSView {
    /// Whether anyone can see this view: neither it nor a view around it is
    /// hidden, and its window is open and not fully covered. Decorations move
    /// only while this holds. `ExposureObserver`, `viewDidHide` and
    /// `viewDidUnhide` tell when it may have changed.
    var isExposed: Bool {
        !isHiddenOrHasHiddenAncestor && window?.isVisible == true
            && window?.occlusionState.contains(.visible) == true
    }

    /// Pixels a point has where this view is, or will be, on screen.
    var drawingScale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }
}

/// Tells a view when its window is covered or uncovered.
final class ExposureObserver {
    private var tokens: [NSObjectProtocol] = []

    deinit { stop() }

    /// Follows the window the view is in now, and no other.
    /// - Parameter others: Notifications of that window that matter as well.
    func follow(_ window: NSWindow?, others: [Notification.Name] = [], changed: @escaping () -> Void) {
        stop()
        guard let window else { return }
        tokens = ([NSWindow.didChangeOcclusionStateNotification] + others).map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { _ in changed() }
        }
    }

    func stop() {
        tokens.forEach(NotificationCenter.default.removeObserver)
        tokens = []
    }
}
