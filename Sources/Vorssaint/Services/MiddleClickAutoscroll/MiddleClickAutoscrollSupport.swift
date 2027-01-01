// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The pure half of middle-click autoscroll (issue #4222): who owns the middle
/// button, what under the pointer may scroll, how fast, and what happens to
/// every press and release. Nothing here posts an event or reads the screen.
enum MiddleClickAutoscrollSupport {
    static let button: Int64 = 2

    // MARK: - Who owns the middle button

    /// Whether the Spaces drag has the middle button. It was bound by hand, so
    /// it comes before autoscroll. It is the only feature that can: shortcuts
    /// and the radial menu start at the buttons after the middle one.
    static func buttonIsTaken(defaults: UserDefaults = .standard) -> Bool {
        MouseButtonShortcutSupport.spacesGestureButton(defaults) == button
    }

    /// A middle click with a modifier is a command of the app's own.
    static func isPlainPress(_ flags: CGEventFlags) -> Bool {
        flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate, .maskShift])
    }

    // MARK: - What is under the pointer

    /// One Accessibility element, reduced to what the decision needs.
    struct Element: Equatable {
        let role: String
        var subrole: String?
        var hasScrollBar = false
    }

    enum Surface: Equatable {
        case content
        /// A link, a button, a tab in something that scrolls: a drag scrolls
        /// there, but a click means something of its own.
        case control
        /// Nothing here scrolls, or the app does not say.
        case unknown
    }

    private static let controlRoles: Set<String> = [
        "AXLink", "AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton",
        "AXComboBox", "AXDisclosureTriangle", "AXSwitch", "AXMenu", "AXMenuItem", "AXMenuBar",
        "AXMenuBarItem", "AXTabGroup", "AXToolbar", "AXDockItem",
    ]
    private static let controlSubroles: Set<String> = ["AXTabButton", "AXSortButton", "AXSwitch", "AXToggle"]

    /// Reads the element under the pointer and its parents, innermost first.
    /// Whatever sits outside the area that scrolls is not under the press, so
    /// a list inside a tab group is plain content. A scroll area without
    /// scroll bars has nothing to scroll, and is also what a browser answers
    /// with before it has built its page for Accessibility.
    static func surface(path: [Element]) -> Surface {
        var isControl = false
        for element in path {
            // An iPhone or iPad app shows Accessibility only one group for its
            // whole window, so nothing tells where it scrolls or what a click
            // would press there. A drag scrolls; a click stays the app's.
            if element.subrole == "iOSContentGroup" { return .control }
            if element.role == "AXWebArea" || (element.role == "AXScrollArea" && element.hasScrollBar) {
                return isControl ? .control : .content
            }
            if controlRoles.contains(element.role) || element.subrole.map(controlSubroles.contains) == true {
                isControl = true
            }
        }
        return .unknown
    }

    /// A browser asked for the first time needs a moment to answer, and may
    /// correct its first answer moments later.
    static let agreeingSamples = 3
    static let maximumSamples = 5
    static let sampleInterval: TimeInterval = 0.02

    /// The surface, or nil while another look is needed. A drag only asks
    /// whether it scrolls, so one answer will do. Where a click starts
    /// autoscroll, a control seen even once wins: a missed autoscroll costs a
    /// second click, a swallowed link costs the link.
    static func verdict(_ samples: [Surface], clickStarts: Bool) -> Surface? {
        if samples.contains(.control) { return .control }
        let needed = clickStarts ? agreeingSamples : 1
        if samples.count >= needed, samples.suffix(needed).allSatisfy({ $0 == .content }) { return .content }
        guard samples.count >= maximumSamples else { return nil }
        // Content that did not settle still scrolls for a drag.
        return samples.contains(.content) ? .control : .unknown
    }

    /// How long a press may wait for an answer before the app gets its click.
    static let inspectionTimeout: TimeInterval = 0.3

    // MARK: - Speed

    /// Distance from the anchor, on either axis, that does not scroll yet.
    static let deadZone: CGFloat = 10
    static let maximumSpeed: Double = 6000

    static func isInDeadZone(_ offset: CGVector) -> Bool {
        abs(offset.dx) <= deadZone && abs(offset.dy) <= deadZone
    }

    /// Pixels a second for one axis, starting from nothing at the edge of the
    /// dead zone: slow enough to read near the anchor, pages at a time far out.
    static func speed(_ offset: CGFloat) -> Double {
        let distance = Double(abs(offset) - deadZone)
        guard distance > 0 else { return 0 }
        let speed = min(4 * distance + 0.04 * distance * distance, maximumSpeed)
        return offset < 0 ? -speed : speed
    }

    /// Wheel distance for one frame. The pointer's offset is in the window
    /// server's coordinates, y downward, and a wheel delta that reveals what
    /// lies below or to the right is negative.
    static func wheelDistance(offset: CGVector, elapsed: TimeInterval) -> (vertical: Double, horizontal: Double) {
        let elapsed = min(max(elapsed, 0), SmoothScrollSupport.maximumFrameInterval)
        return (-speed(offset.dy) * elapsed, -speed(offset.dx) * elapsed)
    }

    // MARK: - Presses

    /// Follows the middle button from its press to the end of autoscroll. It
    /// answers each event with whether the app may see it and what to do.
    struct Session {
        enum Action: Equatable {
            case inspect
            case start
            case stop
            /// Hand the held press back; the button is still down.
            case replayPress
            case replayRelease
            case replayClick
        }

        struct Response: Equatable {
            var swallow: Bool
            var action: Action?
            static let pass = Response(swallow: false)
            static let hold = Response(swallow: true)
        }

        /// An input whose release belongs here because its press did.
        enum Input: Hashable {
            case button(Int64)
            case escape
        }

        private enum Phase: Equatable {
            case idle
            /// The press is held back: it scrolls once the surface is known to
            /// and the pointer has left the dead zone.
            case pending(moved: Bool, surface: Surface?)
            /// A click waits to learn whether it starts autoscroll.
            case clicked
            /// Scrolling while the button is down.
            case held
            /// Scrolling after a click, with no button down.
            case latched
            /// The press was posted again and has not come through yet. A
            /// release overtaking it would leave the button stuck in the app.
            case handingBack
        }

        private static let middle = Input.button(MiddleClickAutoscrollSupport.button)

        private var phase = Phase.idle
        private var clickStarts = false
        private(set) var owedReleases: Set<Input> = []

        /// True until the surface under a press is known.
        var isInspecting: Bool {
            if case .pending(_, surface: nil) = phase { return true }
            return isClicked
        }

        var isClicked: Bool { phase == .clicked }
        var isHeld: Bool { phase == .held }
        var isLatched: Bool { phase == .latched }
        var isScrolling: Bool { isHeld || isLatched }

        /// A middle press that nothing else claims. One arriving while
        /// another is held means that release never came.
        mutating func press(clickStarts: Bool) -> Response {
            guard phase != .handingBack else { return .pass }
            owedReleases.remove(Self.middle)
            self.clickStarts = clickStarts
            phase = .pending(moved: false, surface: nil)
            return Response(swallow: true, action: .inspect)
        }

        mutating func drag(leftDeadZone: Bool) -> Response {
            switch phase {
            case .pending(let moved, let surface):
                return Response(swallow: true, action: advance(moved: moved || leftDeadZone, surface: surface))
            case .held, .handingBack: return .hold
            case .idle, .clicked, .latched:
                return owedReleases.contains(Self.middle) ? .hold : .pass
            }
        }

        mutating func release() -> Response {
            switch phase {
            case .pending(moved: false, surface: nil) where clickStarts:
                phase = .clicked
                return .hold
            case .pending(moved: false, surface: .content) where clickStarts:
                phase = .latched
                return Response(swallow: true, action: .start)
            case .pending:
                phase = .idle
                return Response(swallow: true, action: .replayClick)
            case .held:
                phase = .idle
                return Response(swallow: true, action: .stop)
            case .handingBack:
                phase = .idle
                return Response(swallow: true, action: .replayRelease)
            case .idle, .clicked, .latched:
                return release(of: Self.middle)
            }
        }

        mutating func resolve(_ surface: Surface) -> Action? {
            switch phase {
            case .clicked:
                phase = surface == .content ? .latched : .idle
                return surface == .content ? .start : .replayClick
            case .pending(let moved, surface: nil):
                guard surface != .unknown else {
                    phase = .handingBack
                    return .replayPress
                }
                return advance(moved: moved, surface: surface)
            default: return nil
            }
        }

        private mutating func advance(moved: Bool, surface: Surface?) -> Action? {
            guard moved, surface != nil else {
                phase = .pending(moved: moved, surface: surface)
                return nil
            }
            phase = .held
            return .start
        }

        /// The press handed back has come through again.
        mutating func replayedPressArrived() {
            if phase == .handingBack { phase = .idle }
        }

        /// A press or a key that ends autoscroll and never reaches the app.
        mutating func end(by input: Input) -> Response {
            guard isScrolling else {
                // A repeat of the key that ended it is still the same press.
                if input == .escape, owedReleases.contains(.escape) { return .hold }
                owedReleases.remove(input)
                return .pass
            }
            owedReleases.insert(input)
            return Response(swallow: true, action: cancel())
        }

        mutating func release(of input: Input) -> Response {
            owedReleases.remove(input) == nil ? .pass : .hold
        }

        /// Ends autoscroll, or gives up a press that is still held back.
        mutating func cancel() -> Action? {
            switch phase {
            case .idle, .handingBack: return nil
            case .pending:
                phase = .handingBack
                return .replayPress
            case .clicked:
                phase = .idle
                return .replayClick
            case .held:
                owedReleases.insert(Self.middle)
                phase = .idle
                return .stop
            case .latched:
                phase = .idle
                return .stop
            }
        }

        /// Forgets everything, for a tap that can no longer see releases.
        mutating func reset() { self = Session() }
    }
}
