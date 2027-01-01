// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Pure decisions behind showing and reaching windows that live on a Space the
/// user is not currently looking at (issue #339). Kept free of AppKit and
/// window-server calls so the unit tests can exercise every branch.
enum SpaceHopSupport {
    /// Numbered desktop shortcuts skip fullscreen and system-owned Spaces.
    /// An unknown type is not assigned a desktop number on a guess.
    static func desktopSpaceIDs(_ spaces: [[String: Any]]) -> [UInt64]? {
        var desktops: [UInt64] = []
        for space in spaces {
            guard let type = (space["type"] as? NSNumber)?.intValue,
                  let id = (space["id64"] as? NSNumber)?.uint64Value else { return nil }
            if type == 0 { desktops.append(id) }
        }
        return desktops
    }

    /// The largest number of "move a space" steps a hop will replay. Spaces
    /// beyond that are treated as unreachable rather than flooding the session
    /// with synthetic shortcuts.
    static let maximumArrowSteps = 16

    /// What a hop does right after activating the app.
    enum FirstStage: Equatable {
        /// Activating the app travels on its own, so wait for it to land.
        case waitForActivationTravel
        /// Activation cannot travel; the move has to be asked for right away.
        case moveASpace
    }

    /// macOS follows an activation to another Space only when the app has no
    /// window where the user is already looking. With one there, activating
    /// just raises that window, so waiting for a travel that cannot happen is
    /// pure delay and the hop asks for the move immediately (issue #422).
    /// An accepted Accessibility raise gets a chance to travel directly to the
    /// target Space. Arrival still has to be verified; success is only an
    /// acknowledgement of the request (issue #2210).
    static func firstStage(appHasWindowOnVisibleSpace: Bool,
                           directRaiseSucceeded: Bool = false) -> FirstStage {
        if directRaiseSucceeded { return .waitForActivationTravel }
        return appHasWindowOnVisibleSpace ? .moveASpace : .waitForActivationTravel
    }

    /// Whether an arrival pulse should run the focus pass again (issue #1733).
    /// The first pulse always runs: it is the one Accessibility has to settle
    /// for. A later pulse only repeats it when the earlier pass has not landed,
    /// because raising a window that is already its app's focused window, with
    /// that app in front, deactivates and reactivates it for nothing and reads
    /// as a flicker. Only the process that owns the window counts as in front:
    /// for a window of an embedded helper, fronting it makes the helper the
    /// front process, so the host app in front means the keyboard is still
    /// with the host even while the helper reports the window as focused. While
    /// the window's Space is still hidden every pulse runs: when the "move a
    /// space" shortcut is off or unreadable the pulses are the hop's last tries
    /// to bring the window up, and the app can already be in front reporting
    /// that window as focused before it has arrived.
    static func arrivalPulseShouldFocus(isFirstPulse: Bool,
                                        targetSpaceIsVisible: @autoclosure () -> Bool,
                                        targetWindowID: CGWindowID,
                                        windowOwnerPID: pid_t,
                                        frontmostPID: pid_t?,
                                        focusedWindowID: @autoclosure () -> CGWindowID?) -> Bool {
        guard !isFirstPulse, targetSpaceIsVisible() else { return true }
        guard frontmostPID == windowOwnerPID else { return true }
        return focusedWindowID() != targetWindowID
    }

    /// A window the window server places on at least one Space, none of which
    /// is visible right now, is a real window parked elsewhere. A window on no
    /// Space at all is a leftover surface (the ghosts the Accessibility veto
    /// exists for), and a window on a visible Space needs no special handling.
    static func isParkedOnHiddenSpace(windowSpaces: [UInt64], visibleSpaces: Set<UInt64>) -> Bool {
        guard !windowSpaces.isEmpty, !visibleSpaces.isEmpty else { return false }
        return !windowSpaces.contains { visibleSpaces.contains($0) }
    }

    /// Whether at least one Space assigned to a window is a native fullscreen
    /// Space. This is stronger than guessing from the window frame: a tiled or
    /// zoomed window can fill the same rectangle without owning its own Space.
    static func isOnFullscreenSpace(windowSpaces: [UInt64],
                                    fullscreenSpaces: Set<UInt64>) -> Bool {
        windowSpaces.contains { fullscreenSpaces.contains($0) }
    }

    /// The window server marks surfaces that must stay out of app window
    /// cycling. This remains meaningful when Accessibility cannot inspect a
    /// window because it lives on another Space.
    static func isExcludedFromWindowCycle(windowTags: UInt64) -> Bool {
        let ignoresCycleTag: UInt64 = 1 << 18
        return windowTags & ignoresCycleTag != 0
    }

    /// Hiding an app tags each window it takes off screen. A window the app
    /// had already closed keeps its desktop assignment but never gets the
    /// tag (issues #512 and #2628). The tag only means this while the app is
    /// hidden: a window closed in the meantime keeps it.
    static func isHiddenWithApp(windowTags: UInt64) -> Bool {
        let hiddenWithAppTag: UInt64 = 1 << 39
        return windowTags & hiddenWithAppTag != 0
    }

    /// Minimizing a window into the Dock tags it from the start of the
    /// animation until it is restored. A window its app closed or hid never
    /// gets the tag, though both leave it off screen on the Space in front
    /// (measured on macOS 27, issue #3249).
    static func isMinimized(windowTags: UInt64) -> Bool {
        let minimizedTag: UInt64 = 1 << 60
        return windowTags & minimizedTag != 0
    }

    /// Whether a window its app no longer lists was closed and kept by the
    /// app. A window on another Space or in full screen stays ordered in.
    /// Ordering out has three causes and only the last is a close: the app
    /// was hidden, the window was minimized, or the window was closed
    /// (measured on macOS 27.2). The hidden tag counts only while the app is
    /// hidden, because a window closed in the meantime keeps it. A missing
    /// answer never counts as a close, so callers keep their earlier
    /// behavior. The minimized state is asked last and only when everything
    /// else already points at a close.
    static func unlistedWindowWasClosed(isOrderedIn: Bool?,
                                        appIsHidden: Bool,
                                        isHiddenWithApp: Bool?,
                                        isMinimized: () -> Bool?) -> Bool {
        guard isOrderedIn == false else { return false }
        if appIsHidden, isHiddenWithApp != false { return false }
        return isMinimized() == false
    }

    /// The windows a window query's answer tags as hidden with their app. A
    /// window missing from the answer no longer exists, so it is never one.
    /// Every live window carries some tag, so an answer without any is one
    /// the server withheld, as `CGSGetWindowTags` does for other apps on
    /// macOS 27. Nil then keeps callers on their earlier behavior instead of
    /// dropping every window of a hidden app.
    static func windowsHiddenWithApp(windowTags: [CGWindowID: UInt64]) -> Set<CGWindowID>? {
        guard windowTags.values.contains(where: { $0 != 0 }) else { return nil }
        return Set(windowTags.filter { isHiddenWithApp(windowTags: $0.value) }.keys)
    }

    /// How many "move a space" presses take the user from the visible Space to
    /// `target`. Positive means move right, negative means move left. Returns
    /// nil when the target is already visible, cannot be found, or sits
    /// farther than `maximumArrowSteps` away.
    static func arrowSteps(orderedSpacesPerDisplay: [[UInt64]],
                           visibleSpaces: Set<UInt64>,
                           target: UInt64) -> Int? {
        guard let row = orderedSpacesPerDisplay.first(where: { $0.contains(target) }) else { return nil }
        guard !visibleSpaces.contains(target) else { return nil }
        guard let targetIndex = row.firstIndex(of: target),
              let currentIndex = row.firstIndex(where: { visibleSpaces.contains($0) })
        else { return nil }
        let steps = targetIndex - currentIndex
        guard steps != 0, abs(steps) <= maximumArrowSteps else { return nil }
        return steps
    }

    /// Translates the modifier mask reported for a system Spaces shortcut into
    /// event flags for replaying it. The mask uses the classic modifier bit
    /// layout; the function-key bit matters, because the system only honors a
    /// replayed Spaces shortcut whose modifiers match the registered ones
    /// exactly (arrow keys carry the function bit on real presses).
    static func eventFlags(fromCarbonModifiers modifiers: UInt32) -> CGEventFlags {
        var flags = CGEventFlags()
        if modifiers & 0x20000 != 0 { flags.insert(.maskShift) }
        if modifiers & 0x40000 != 0 { flags.insert(.maskControl) }
        if modifiers & 0x80000 != 0 { flags.insert(.maskAlternate) }
        if modifiers & 0x100000 != 0 { flags.insert(.maskCommand) }
        if modifiers & 0x800000 != 0 { flags.insert(.maskSecondaryFn) }
        return flags
    }
}
