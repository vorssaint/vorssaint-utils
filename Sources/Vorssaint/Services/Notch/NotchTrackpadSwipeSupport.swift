// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The pure half of the trackpad swipe for the Dynamic Island: reading the
/// Dock's own swipe events and deciding, once per swipe, whether it opens or
/// closes the island and whether macOS still gets to see it.
///
/// The swipe is read from the events the window server sends the Dock for
/// the system's vertical swipe (Mission Control and App Exposé), so it follows
/// the finger count chosen in Trackpad settings and needs no touch reading.
/// While the island is closed the swipe always reaches macOS: a swipe down
/// opens the island and Mission Control keeps its swipe up. While the island
/// is open the whole swipe is kept from the Dock, and a swipe up closes the
/// island instead of opening Mission Control.
///
/// The event type and fields are private window server details, the same
/// ones other utilities use to read and replace these swipes. They are kept
/// here, in one place, so a macOS change has one place to land.
struct NotchTrackpadSwipeSupport {
    enum Action: Equatable { case open, close }

    struct Decision: Equatable {
        /// Whether the event continues to the Dock.
        let passes: Bool
        let action: Action?

        static let pass = Decision(passes: true, action: nil)
    }

    /// Raw window server event types: the Dock control event that carries a
    /// system swipe, and the plain gesture event sent alongside it.
    static let dockControlEventType: UInt32 = 30
    static let gestureEventType: UInt32 = 29

    /// Private `CGEventField` indices of a Dock control event.
    enum Field {
        static let eventType = CGEventField(rawValue: 55)!
        static let hidType = CGEventField(rawValue: 110)!
        static let motion = CGEventField(rawValue: 123)!
        static let progress = CGEventField(rawValue: 124)!
        static let velocityY = CGEventField(rawValue: 130)!
        static let phase = CGEventField(rawValue: 132)!
    }

    /// The IOHID event type of a system swipe and the motion of a vertical
    /// one. Sideways swipes (Spaces), pinches and edge swipes carry other
    /// motions and are left alone.
    static let dockSwipeHIDType: Int64 = 23
    static let verticalMotion: Int64 = 2

    /// A swipe silent for this long may have lost its end (its tap was
    /// disabled and re-armed in between). It then stops holding back the
    /// companion gestures every app uses (pinch, rotate); the swipe's own
    /// events keep their state until its end or the next swipe's start, so a
    /// finger resting mid-swipe never splits it.
    static let staleAfter: TimeInterval = 3

    enum Phase: Int64 {
        case began = 1, changed = 2, ended = 4, cancelled = 8
    }

    static var eventMask: CGEventMask {
        (CGEventMask(1) << CGEventMask(dockControlEventType))
            | (CGEventMask(1) << CGEventMask(gestureEventType))
    }

    /// Independent of the scroll gestures over the island: the swipe works
    /// from anywhere, so it is useful on its own.
    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        NotchSupport.isEnabled(in: defaults)
            && defaults.bool(forKey: DefaultsKey.notchTrackpadSwipeEnabled)
    }

    /// Whether a Dock control event is a vertical system swipe. Anything
    /// else the Dock is sent passes untouched.
    static func isVerticalSwipe(hidType: Int64, motion: Int64) -> Bool {
        hidType == dockSwipeHIDType && motion == verticalMotion
    }

    /// Negative progress and velocity move up, the Mission Control direction.
    static func isUpward(_ value: Double) -> Bool { value < 0 }

    /// The open state when the current swipe began; nil between swipes.
    private var islandWasOpen: Bool?
    /// The current swipe began while the island could not be used (Mission
    /// Control or App Exposé on screen): it belongs to macOS entirely, so a
    /// swipe down that leaves Mission Control does not also open the island.
    private var systemOwned = false
    private var decided = false
    private var lastEvent: TimeInterval = 0

    /// One vertical swipe event at `now` (seconds, any monotonic clock).
    /// `islandOpen` is read live; the swipe keeps the state it began with, so
    /// the island closing halfway through does not hand the rest of the swipe
    /// to Mission Control.
    mutating func handleSwipe(phase rawPhase: Int64, progress: Double, velocityY: Double,
                              islandOpen: Bool, islandUsable: Bool = true, now: TimeInterval) -> Decision {
        // A decision left by a swipe that lost its end must not block the
        // next one, whose start may be unseen too.
        if islandWasOpen == nil, now - lastEvent > Self.staleAfter { decided = false }
        lastEvent = now
        guard let phase = Phase(rawValue: rawPhase) else {
            return Decision(passes: islandWasOpen != true, action: nil)
        }
        if phase == .began {
            systemOwned = !islandUsable
            islandWasOpen = islandOpen && islandUsable
            decided = false
            return Decision(passes: islandWasOpen != true, action: nil)
        }
        if systemOwned || (islandWasOpen == nil && !islandUsable) {
            if phase == .ended || phase == .cancelled { reset() }
            return .pass
        }
        // A swipe whose start the island did not see (the tap was just
        // installed or re-armed) already reached the Dock: holding back its
        // rest would leave the Dock mid-gesture, so it passes whole and can
        // only open a closed island.
        let wasOpen = islandWasOpen ?? false
        var action: Action?
        switch phase {
        case .changed:
            if !decided, progress != 0 { action = decide(upward: Self.isUpward(progress), wasOpen: wasOpen) }
        case .ended:
            // A quick flick can end without a Changed event that moved.
            if !decided, velocityY != 0 { action = decide(upward: Self.isUpward(velocityY), wasOpen: wasOpen) }
        case .began, .cancelled:
            break
        }
        if action == .open && islandOpen { action = nil }
        if phase == .ended || phase == .cancelled { reset() }
        return Decision(passes: !wasOpen, action: action)
    }

    /// The gesture event that accompanies a Dock control event is held back
    /// with it, so the Dock never sees half a swipe.
    func passesCompanionGesture(now: TimeInterval) -> Bool {
        islandWasOpen != true || now - lastEvent > Self.staleAfter
    }

    private mutating func reset() {
        islandWasOpen = nil
        decided = false
        systemOwned = false
    }

    private mutating func decide(upward: Bool, wasOpen: Bool) -> Action? {
        decided = true
        if wasOpen { return upward ? .close : nil }
        return upward ? nil : .open
    }
}
