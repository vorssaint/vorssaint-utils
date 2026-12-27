// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

enum TestLayout {
    // Drain queued SwiftUI updates and stop once child positions and scroll
    // offsets have stayed still for three turns. Animations can start late.
    static func settle(_ view: NSView, animated: Bool = false) {
        let deadline = Date().addingTimeInterval(0.3)
        var previous: [NSRect] = []
        var stablePasses = 0
        while Date() < deadline {
            view.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: min(deadline, Date().addingTimeInterval(0.01)))
            guard !animated else { continue }
            var current: [NSRect] = []
            collectGeometry(view, into: &current)
            stablePasses = current == previous ? stablePasses + 1 : 0
            if stablePasses == 3 { break }
            previous = current
        }
        view.layoutSubtreeIfNeeded()
    }

    private static func collectGeometry(_ view: NSView, into result: inout [NSRect]) {
        result.append(view.frame)
        result.append(view.bounds)
        for child in view.subviews { collectGeometry(child, into: &result) }
    }
}
