// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import CoreGraphics

/// Opens the Dynamic Island with the system's vertical trackpad swipe and
/// closes it with the swipe up instead of Mission Control while it is open.
/// See `NotchTrackpadSwipeSupport` for the rules. Nothing is installed while
/// the option is off, and the tap needs Accessibility because it holds the
/// Dock's events back while the island is open.
final class NotchTrackpadSwipeService {
    static let shared = NotchTrackpadSwipeService()

    private var eventTap: EventTap?
    /// Only touched from the tap callback, which runs on the main run loop.
    private var tracker = NotchTrackpadSwipeSupport()

    private init() {
        // A filter tap owned by a switched-away login session stalls input in
        // the session on screen; rebuild it when this session is back.
        SessionActivity.shared.onChange { [weak self] _ in
            self?.syncWithPreferences()
        }
    }

    private static func shouldRun() -> Bool {
        SessionActivitySupport.tapShouldRun(
            featureWanted: NotchTrackpadSwipeSupport.isEnabled() && NotchService.shared.running,
            accessibilityGranted: AXIsProcessTrusted(),
            sessionIsActive: SessionActivity.shared.isActive
        )
    }

    func syncWithPreferences() {
        if Self.shouldRun() { start() } else { stop() }
    }

    private func start() {
        if let current = eventTap {
            guard !current.isActive else { return }
            stop()
        }
        tracker = NotchTrackpadSwipeSupport()
        let tap = EventTap(
            mask: NotchTrackpadSwipeSupport.eventMask,
            onRearmRefused: { [weak self] in self?.tapWasRefused($0) },
            handler: { [weak self] _, event in
                guard let self else { return Unmanaged.passUnretained(event) }
                return self.handle(event)
            },
            rearm: { Self.shouldRun() }
        )
        eventTap = tap
        if !tap.install() { eventTap = nil }
    }

    func stop() {
        eventTap?.stop()
        eventTap = nil
        tracker = NotchTrackpadSwipeSupport()
    }

    private func tapWasRefused(_ tap: EventTap) {
        guard eventTap === tap else { return }
        stop()
        syncWithPreferences()
    }

    private func handle(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        typealias Support = NotchTrackpadSwipeSupport
        let type = UInt32(truncatingIfNeeded: event.getIntegerValueField(Support.Field.eventType))
        if type == Support.gestureEventType {
            return tracker.passesCompanionGesture(now: ProcessInfo.processInfo.systemUptime)
                ? Unmanaged.passUnretained(event) : nil
        }
        guard type == Support.dockControlEventType,
              Support.isVerticalSwipe(hidType: event.getIntegerValueField(Support.Field.hidType),
                                      motion: event.getIntegerValueField(Support.Field.motion))
        else { return Unmanaged.passUnretained(event) }

        let notch = NotchService.shared
        let phase = event.getIntegerValueField(Support.Field.phase)
        // Mission Control and App Exposé own the swipes that begin in them,
        // such as the swipe down that leaves them. The island's own record of
        // the overview trails by a polling interval, so a swipe's start asks
        // the window list directly; it costs well under a millisecond.
        let overview = phase == NotchTrackpadSwipeSupport.Phase.began.rawValue
            && NotchOverview.isVisible(on: NSScreen.main?.frame ?? .zero)
        let decision = tracker.handleSwipe(
            phase: phase,
            progress: event.getDoubleValueField(Support.Field.progress),
            velocityY: event.getDoubleValueField(Support.Field.velocityY),
            islandOpen: notch.expanded,
            // Mission Control and App Exposé conceal the island; their own
            // swipes (such as the swipe down that leaves them) stay theirs.
            islandUsable: notch.acceptsUserInteraction && !overview,
            now: ProcessInfo.processInfo.systemUptime
        )
        if let action = decision.action {
            // Leave the callback first: opening builds views and the window
            // server only waits a moment for the tap's answer.
            DispatchQueue.main.async {
                guard notch.acceptsUserInteraction else { return }
                switch action {
                case .open: if !notch.expanded { notch.open() }
                case .close: if notch.expanded { notch.collapse() }
                }
            }
        }
        return decision.passes ? Unmanaged.passUnretained(event) : nil
    }
}
