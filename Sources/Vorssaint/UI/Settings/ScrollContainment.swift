// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

extension View {
    /// Keeps the wheel inside the enclosing vertical scroll view: once it reaches its top or bottom,
    /// the scroll stops there instead of carrying on into the page around it. Put it on the scroll
    /// view's content. A list short enough not to scroll lets the page scroll as usual.
    func containsScroll() -> some View {
        background(ScrollContainmentAnchor())
    }
}

enum ScrollContainment {
    /// Whether a wheel event over the list should go nowhere instead of scrolling the page:
    /// the list scrolls, and the event pushes past the edge it is already at.
    /// `deltaY` is AppKit's: positive moves toward the top of the content.
    static func blocks(deltaX: CGFloat, deltaY: CGFloat, visibleMinY: CGFloat, visibleHeight: CGFloat,
                       documentHeight: CGFloat, flipped: Bool) -> Bool {
        guard documentHeight > visibleHeight + 1, deltaY != 0, abs(deltaY) >= abs(deltaX) else { return false }
        let fromTop = flipped ? visibleMinY : documentHeight - (visibleMinY + visibleHeight)
        let fromBottom = documentHeight - visibleHeight - fromTop
        return deltaY > 0 ? fromTop <= 0.5 : fromBottom <= 0.5
    }
}

private struct ScrollContainmentAnchor: NSViewRepresentable {
    func makeNSView(context _: Context) -> ScrollContainmentView { ScrollContainmentView() }
    func updateNSView(_: ScrollContainmentView, context _: Context) {}
}

final class ScrollContainmentView: NSView {
    private var monitor: Any?

    override func hitTest(_: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.shouldBlock(event) else { return event }
            return nil
        }
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    private func shouldBlock(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, !isHiddenOrHasHiddenAncestor,
              let scrollView = enclosingScrollView, let document = scrollView.documentView else { return false }
        let point = scrollView.convert(event.locationInWindow, from: nil)
        guard scrollView.bounds.contains(point) else { return false }
        let visible = scrollView.documentVisibleRect
        return ScrollContainment.blocks(deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY,
                                        visibleMinY: visible.minY, visibleHeight: visible.height,
                                        documentHeight: document.bounds.height, flipped: document.isFlipped)
    }
}
