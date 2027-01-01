// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI


/// Reports a horizontal two-finger swipe made over the view it is placed behind.
/// It never takes a click and passes every event it does not use.
struct NotchAgentAccountSwipe: NSViewRepresentable {
    /// -1 for a swipe toward the next account (fingers moving left), 1 for the previous.
    let step: (Int) -> Void

    func makeNSView(context: Context) -> SwipeView {
        let view = SwipeView()
        view.step = step
        return view
    }

    func updateNSView(_ view: SwipeView, context: Context) { view.step = step }

    final class SwipeView: NSView {
        var step: ((Int) -> Void)?
        private var monitor: Any?
        private var travelled = 0.0
        private var fired = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                self?.handle(event) ?? event
            }
        }

        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard let window, event.window === window, event.hasPreciseScrollingDeltas else { return event }
            let point = convert(event.locationInWindow, from: nil)
            guard bounds.contains(point) else { return event }
            if event.phase.contains(.began) { travelled = 0; fired = false }
            let x = Double(event.scrollingDeltaX), y = Double(event.scrollingDeltaY)
            // Mostly sideways: this is the card's swipe, not a scroll of the page.
            guard abs(x) > abs(y) || fired else { return event }
            if !event.momentumPhase.isEmpty { return fired ? nil : event }
            travelled += x
            if !fired, abs(travelled) >= 36 {
                fired = true
                // Fingers moving left carry the next account in, whichever way the pad scrolls.
                let left = (travelled < 0) == event.isDirectionInvertedFromDevice
                step?(left ? -1 : 1)
            }
            return nil
        }
    }
}
