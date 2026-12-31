// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Lets the wheel scroll while text is being selected by dragging. AppKit's
/// selection loop asks the window only for mouse-up, drag and periodic events,
/// so a wheel turned mid-drag waited in the queue until the button came up.
/// A window hosting text routes those wheel events as they arrive; the loop's
/// next periodic event then extends the selection into the scrolled text.
/// macOS 27.0 runs no such loop: the mouse-down returns at once and the window
/// drops the wheel until the button comes up, so it is delivered here instead.
/// Other drags, such as a resize handle or a slider, keep the stock behavior.
@MainActor enum DragSelectionWheel {
    /// The window whose press on text is being dispatched. A selection loop
    /// runs inside that mouse-down, so this is set for exactly its duration.
    private static weak var selecting: NSWindow?
    /// The window whose press on text is still held with no loop following it.
    private static weak var held: NSWindow?
    /// The buttons down right now. Dropping dragged text takes the release with
    /// it, so `held` can outlast the press.
    static var pressedMouseButtons: () -> Int = { NSEvent.pressedMouseButtons }

    /// Dispatches a window's event, noting while it runs whether a press
    /// began on a text view.
    static func sendEvent(_ event: NSEvent, in window: NSWindow, send: () -> Void) {
        switch event.type {
        case .leftMouseDown where startsOnText(event, in: window):
            let previous = selecting
            selecting = window
            held = window
            defer { selecting = previous }
            send()
        case .leftMouseDown, .leftMouseUp:
            held = nil
            send()
        case .scrollWheel where held === window && pressedMouseButtons() & 1 != 0:
            guard let hit = hitView(for: event, in: window) else { return send() }
            deliver(event, to: hit)
        default:
            send()
        }
    }

    /// The next event a text selection loop asked for, after dispatching any
    /// wheel events that arrive first. Other requests pass through unchanged.
    static func nextEvent(matching mask: NSEvent.EventTypeMask, dequeue: Bool, in window: NSWindow,
                          next: (NSEvent.EventTypeMask) -> NSEvent?,
                          scroll: (NSEvent) -> Void) -> NSEvent? {
        guard selecting === window, dequeue, mask.contains(.leftMouseDragged) else { return next(mask) }
        // This loop follows the press to its release, which sendEvent never sees.
        held = nil
        guard !mask.contains(.scrollWheel) else { return next(mask) }
        while let event = next(mask.union(.scrollWheel)) {
            guard event.type == .scrollWheel else { return event }
            scroll(event)
        }
        return nil
    }

    /// Hands a wheel notch to `view`. A swipe, or a wheel smoothed into points,
    /// would make its scroll view cancel the press that is selecting, and the
    /// selection would stop following the pointer. Its points move the text here.
    private static func deliver(_ event: NSEvent, to view: NSView) {
        guard event.hasPreciseScrollingDeltas, let scrollView = view.enclosingScrollView else {
            return view.scrollWheel(with: event)
        }
        let clip = scrollView.contentView
        var bounds = clip.bounds
        bounds.origin.y -= event.scrollingDeltaY
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    private static func startsOnText(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard let hit = hitView(for: event, in: window) else { return false }
        // A field editor's single line has nothing to scroll into.
        return sequence(first: hit, next: \.superview).contains { ($0 as? NSTextView)?.isFieldEditor == false }
    }

    private static func hitView(for event: NSEvent, in window: NSWindow) -> NSView? {
        guard let content = window.contentView else { return nil }
        let point = content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
        return content.hitTest(point)
    }
}
