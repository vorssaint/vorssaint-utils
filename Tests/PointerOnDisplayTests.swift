// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The production checks of whether the pointer is on a display run against
/// stand-in screens, so the edges between displays are covered without a
/// second monitor. Nothing is warped, pressed or shown.
enum PointerOnDisplayContract {
    final class Screen {
        static var screens: [Screen] = []
        static var main: Screen?
        let displayID: CGDirectDisplayID
        let frame: NSRect
        var deviceDescription: [NSDeviceDescriptionKey: Any] {
            [NSDeviceDescriptionKey("NSScreenNumber"): NSNumber(value: displayID)]
        }
        init(_ displayID: CGDirectDisplayID, _ frame: NSRect) {
            self.displayID = displayID
            self.frame = frame
        }

        /// The display as CoreGraphics places it, measured down from the top
        /// of the primary display.
        static func bounds(of displayID: CGDirectDisplayID) -> CGRect {
            guard let frame = screens.first(where: { $0.displayID == displayID })?.frame,
                  let top = screens.first?.frame.maxY else { return .null }
            return CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        }
    }
    enum Event { static var mouseLocation = NSPoint.zero }
    enum HopCalls { static var values: [String] = [] }

    /// `SpaceWindowBridge` over a fixed Space topology, with a Spaces shortcut
    /// whose presses are only counted.
    enum Bridge {
        enum SpaceDirection { case left, right }
        struct SpaceShortcut {}
        static var current: Topology?
        static var windowSpaces: [UInt64] = []
        static var presses = 0
        static func topology() -> Topology? { current }
        static func spaces(of windowID: CGWindowID) -> [UInt64] { windowSpaces }
        static func spaceShortcut(_ direction: SpaceDirection) -> SpaceShortcut? { SpaceShortcut() }
        static func pressSpaceShortcut(_ shortcut: SpaceShortcut) {
            presses += 1
            HopCalls.values.append("press")
        }
        static func frontWindow(_ windowID: CGWindowID, ownerPID: pid_t) {
            HopCalls.values.append("front:\(windowID):\(ownerPID)")
        }
    }

    /// `SpaceHop` starting and taking one step toward a window on a hidden
    /// Space, with an app and a pointer warp that only record what they did.
    final class Hop {
        static var current: Hop?
        var activationObserver: NSObjectProtocol?
        final class NSWorkspace {
            static let shared = NSWorkspace()
            var frontmostApplication: App?
            let notificationCenter = NotificationCenter()
            static let didActivateApplicationNotification = Notification.Name("activation")
            static let applicationUserInfoKey = "app"
            static func activate(_ pid: pid_t) {
                shared.frontmostApplication = App(pid)
                shared.notificationCenter.post(name: didActivateApplicationNotification, object: nil,
                                               userInfo: [applicationUserInfoKey: App(pid)])
            }
        }
        enum WindowUseTracker {
            static var shared = SwitcherQuickCommitTests.HistoryFixture()
        }
        typealias WriteGuard = SwitcherActivationWriteGuard
        let writeGuard = WriteGuard()
        let appPID: pid_t = 2
        var travelOrigin: Set<UInt64>?
        typealias NSScreen = Screen
        typealias NSEvent = Event
        typealias SpaceWindowBridge = Bridge
        typealias NSRunningApplication = App
        typealias ActivationHandoff = Handoff
        typealias WindowActivator = Activator
        struct CGEvent {
            let location = CGPoint.zero
            init?(source: CGEventSource?) {}
        }
        final class App {
            static let current = App()
            let processIdentifier: pid_t
            init(_ pid: pid_t = 0) { processIdentifier = pid }
            var isHidden = false
            var isTerminated = false
            var unhides = 0
            func unhide() { unhides += 1 }
            var cooperativeActivationSucceeds = true
            var cooperativeOptions: [NSApplication.ActivationOptions] = []
            var fallbackOptions: [NSApplication.ActivationOptions] = []
            var receivedCurrentApp = false
            func activate(from: App, options: NSApplication.ActivationOptions) -> Bool {
                receivedCurrentApp = from === App.current
                cooperativeOptions.append(options)
                HopCalls.values.append("activate")
                return cooperativeActivationSucceeds
            }
            @discardableResult func activate(options: NSApplication.ActivationOptions) -> Bool {
                fallbackOptions.append(options)
                HopCalls.values.append("fallback")
                return true
            }
        }
        enum Handoff {
            static let isHandingOff = false
            static func yield(to app: App) { HopCalls.values.append("yield") }
        }
        enum Activator {
            static var result = SpaceHopSupport.WindowRaise.failed
            static var interruptLookup = false
            static func focusedWindowID(for pid: pid_t) -> CGWindowID? { 1 }
            static func focusAfterSpaceHop(windowID: CGWindowID, appPID: pid_t, windowOwnerPID: pid_t,
                                           sourcePID: pid_t?, state: SwitcherWindowFocusRetryState, writeGuard: WriteGuard) {
                HopCalls.values.append("focus:\(windowID)")
            }
            static func raiseWindowOnHiddenSpace(windowID: CGWindowID, pid: pid_t,
                                                 writeGuard: WriteGuard) -> SpaceHopSupport.WindowRaise {
                if interruptLookup { writeGuard.invalidate(); return .failed }
                HopCalls.values.append("raise:\(windowID):\(pid)")
                return result
            }
        }
        let app = App()
        let windowOwnerPID: pid_t = 1
        let windowID: CGWindowID = 1
        var arrowPressesLeft = SpaceHopSupport.maximumArrowSteps
        var originalCursorLocation: CGPoint?
        var warpedCursorLocation: CGPoint?
        var warps: [CGPoint] = []
        var appIsAlreadyHere = false
        let sourcePID: pid_t? = nil
        let focusState = SwitcherWindowFocusRetryState(targetWindowID: 1, targetStartedMinimized: false,
                                                       targetWasObservedRestored: true, knownWindowIDs: [1])
        var visible = false
        var waits = 0
        var capturesTravel = false
        var travelCompletion: ((TravelOutcome) -> Void)?
        func windowSpaceIsVisible() -> Bool { visible }
        func appHasWindowOnVisibleSpace() -> Bool {
            HopCalls.values.append("visible")
            return appIsAlreadyHere
        }
        func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) { work() }
        func restoreCursorIfNeeded() {}
        func waitForTravel(from visibleBefore: Set<UInt64>, then completion: @escaping (TravelOutcome) -> Void) {
            waits += 1
            HopCalls.values.append("wait")
            if capturesTravel { travelCompletion = completion }
        }
        func completeTravel(_ outcome: TravelOutcome) {
            let completion = travelCompletion
            travelCompletion = nil
            completion?(outcome)
        }
        func CGDisplayBounds(_ display: CGDirectDisplayID) -> CGRect { Screen.bounds(of: display) }
        func CGWarpMouseCursorPosition(_ point: CGPoint) { warps.append(point) }
    }

    /// One display's capture overlay deciding whether its guide shows.
    final class Overlay {
        typealias NSEvent = Event
        struct Options { let controlsInNotch: Bool }
        final class Controller {
            var currentPointerLocation: CGPoint?
            var selectionInProgress = false
        }
        final class Panel {
            let screenFrame: CGRect
            init(_ screenFrame: CGRect) { self.screenFrame = screenFrame }
        }
        final class Guide { var isHidden = false }
        let screenCaptureOptions: Options? = nil
        let controller: Controller? = Controller()
        let panel: Panel?
        let guideHost = Guide()
        let isCapturePending = false
        let displayID: CGDirectDisplayID
        init(_ screen: Screen) {
            panel = Panel(screen.frame)
            displayID = screen.displayID
        }
    }

    /// `DockPreviewService` deciding whether the pointer is close enough to
    /// the Dock to be worth an Accessibility hit test.
    final class Dock {
        typealias NSScreen = Screen
        let cachedPreferences: DockPreviewPreferences?
        init(_ orientation: DockPreviewOrientation) {
            cachedPreferences = DockPreviewPreferences(orientation: orientation, autohide: false, tileSize: 64,
                                                       magnification: false, magnifiedTileSize: 128)
        }
    }

    static func run(_ suite: TestSuite) {
        // A display on the right of the primary and one stacked above it.
        // AppKit reports a display's top row at frame.maxY and its bottom row
        // just above frame.minY. The key window, and so `main`, stays on the
        // primary.
        let primary = Screen(1, NSRect(x: 0, y: 0, width: 1440, height: 900))
        let right = Screen(2, NSRect(x: 1440, y: 0, width: 1920, height: 1080))
        let above = Screen(3, NSRect(x: 0, y: 900, width: 1440, height: 900))
        Screen.screens = [primary, right, above]
        Screen.main = primary
        // Each display shows its first Space; the selected window waits on the
        // second Space of its display.
        Bridge.current = Bridge.Topology(displays: Screen.screens.map {
            let first = UInt64($0.displayID) * 10
            return .init(displayID: $0.displayID, spaces: [first, first + 1],
                         fullscreenSpaces: [], currentSpace: first)
        })
        let edges: [(NSPoint, Screen, String)] = [
            (NSPoint(x: 2000, y: 1080), right, "a pointer on the top row of a secondary display"),
            (NSPoint(x: 700, y: 900), primary, "a pointer on the top row of a display with another above it"),
            (NSPoint(x: 700, y: 1800), above, "a pointer on the top row of the upper display"),
            (NSPoint(x: 700, y: 901), above, "a pointer on the bottom row of the upper display"),
            (NSPoint(x: 700, y: 1), primary, "a pointer on the bottom row of a display"),
            (NSPoint(x: 1440, y: 500), right, "a pointer on the first column of a display on the right"),
            (NSPoint(x: 2000, y: 500), right, "a pointer inside a display"),
        ]
        for (pointer, under, place) in edges {
            Event.mouseLocation = pointer
            // The Spaces shortcut acts on the display under the pointer, so a
            // hop brings the pointer to the window's display only from another.
            for target in Screen.screens {
                Bridge.windowSpaces = [UInt64(target.displayID) * 10 + 1]
                Bridge.presses = 0
                let hop = Hop()
                hop.stepWithSpaceShortcut()
                let bounds = Screen.bounds(of: target.displayID)
                let expected = target === under ? [] : [CGPoint(x: bounds.midX, y: bounds.midY)]
                let behavior = target === under
                    ? "leaves \(place) where it is when the window is on that display"
                    : "brings \(place) to the window's display \(target.displayID)"
                suite.expect(hop.warps == expected && Bridge.presses == 1,
                             "a Space hop \(behavior), found warps \(hop.warps) and \(Bridge.presses) presses")
            }
            // The capture guide follows the pointer to its display and no other.
            let overlays = Screen.screens.map(Overlay.init)
            overlays.forEach { $0.refreshGuideVisibility() }
            let shown = overlays.filter { !$0.guideHost.isHidden }.map(\.displayID)
            suite.expect(shown == [under.displayID],
                         "the capture guide shows only on display \(under.displayID) for \(place), found \(shown)")
        }
        // Issue #1503: unhiding an app that is not hidden raises every one of
        // its windows, so a hop shows its app again only when it was hidden.
        let visibleHop = Hop()
        visibleHop.start()
        let hiddenHop = Hop()
        hiddenHop.app.isHidden = true
        hiddenHop.start()
        suite.expect(visibleHop.app.unhides == 0 && hiddenHop.app.unhides == 1,
                     "a Space hop unhides its app only when the app is hidden")

        // When targeting fails, an accepted AXRaise still gets a chance to
        // travel before the first shortcut, even with a visible sibling.
        Bridge.windowSpaces = [11]
        Event.mouseLocation = NSPoint(x: 700, y: 500)
        for raises in [false, true] {
            for here in [false, true] {
                for acceptsActivation in [false, true] {
                    HopCalls.values = []
                    Bridge.presses = 0
                    Hop.Activator.result = raises ? .accessibilityOnly : .failed
                    let hop = Hop()
                    hop.appIsAlreadyHere = here
                    hop.app.cooperativeActivationSucceeds = acceptsActivation
                    hop.start()
                    let movesImmediately = !raises && here
                    let options: NSApplication.ActivationOptions = here || raises ? [] : [.activateAllWindows]
                    var expectedCalls = ["visible", "raise:1:1"]
                    if movesImmediately { expectedCalls.append("front:1:1") }
                    expectedCalls += ["yield", "activate"]
                    if !acceptsActivation { expectedCalls.append("fallback") }
                    if movesImmediately { expectedCalls.append("press") }
                    expectedCalls.append("wait")
                    let state = "raise=\(raises), app visible=\(here), activation accepted=\(acceptsActivation)"
                    suite.expect(HopCalls.values == expectedCalls,
                                 "Space hop ordering for \(state), found \(HopCalls.values)")
                    suite.expect(hop.app.receivedCurrentApp
                                 && hop.app.cooperativeOptions == [options]
                                 && hop.app.fallbackOptions == (acceptsActivation ? [] : [options]),
                                 "Space hop keeps the same cooperative and fallback options for \(state)")
                    suite.expect(Bridge.presses == (movesImmediately ? 1 : 0)
                                 && hop.waits == 1 && !HopCalls.values.contains("focus:1"),
                                 "Space hop waits for native travel or its first shortcut for \(state)")
                }
            }
        }

        Hop.Activator.result = .targeted
        for here in [false, true] {
            HopCalls.values = []
            let hop = Hop()
            hop.appIsAlreadyHere = here
            hop.start()
            suite.expect(HopCalls.values == ["visible", "raise:1:1", "wait"],
                         "targeted activation waits without another front request, app activation or shortcut")
        }

        let outcomes: [(Hop.TravelOutcome, String, Bool)] = [
            (.arrived, "arrival", true),
            (.stalled, "stalled travel", false),
            (.landedShort, "travel to an intermediate Space", false),
        ]
        let interrupted = Hop()
        Hop.current = interrupted
        interrupted.observeActivations()
        interrupted.travelOrigin = [999]
        Hop.NSWorkspace.activate(3)
        suite.expect(interrupted.writeGuard.isActive,
                     "fronting an intermediate desktop's app preserves travel")
        interrupted.travelOrigin = Bridge.current?.visibleSpaces
        Hop.NSWorkspace.activate(interrupted.appPID)
        suite.expect(interrupted.writeGuard.isActive,
                     "the requested activation preserves travel")
        Hop.NSWorkspace.activate(3)
        suite.expect(interrupted.activationObserver == nil
                     && !interrupted.writeGuard.isActive && Hop.current == nil,
                     "without MRU tracking, an unrelated activation cancels travel and invalidates pending writes")
        let stopped = Hop()
        let tracker = SwitcherQuickCommitTests.HistoryFixture()
        Hop.WindowUseTracker.shared = tracker
        _ = tracker.recordActivation(10)
        let activation = stopped.writeGuard.activation
        tracker.recordSwitch(to: 1, pid: 2, from: 2, visible: false, activation: activation)
        tracker.beginActivation(activation)
        tracker.beginSpaceHop(to: 1, pid: 2, known: [1], activation: activation)
        Hop.current = stopped
        stopped.observeActivations()
        stopped.travelOrigin = [999]
        Hop.NSWorkspace.activate(3)
        tracker.endNavigation()
        stopped.finish()
        tracker.recordObservedFocus(windowID: 4, pid: 3)
        suite.expect(tracker.observedPID == 3 && tracker.windows == [4, 2, 1]
                     && stopped.activationObserver == nil && Hop.current == nil,
                     "interrupted travel on a crossed desktop follows its app without a second notification")
        for (outcome, name, arrives) in outcomes {
            Bridge.presses = 0
            let hop = Hop()
            hop.appIsAlreadyHere = true
            hop.capturesTravel = true
            hop.start()
            HopCalls.values = []
            hop.visible = arrives
            Hop.NSWorkspace.shared.frontmostApplication = Hop.App(hop.windowOwnerPID)
            hop.completeTravel(outcome)
            suite.expect(Bridge.presses == (arrives ? 0 : 1)
                         && hop.waits == (arrives ? 1 : 2)
                         && HopCalls.values == (arrives ? ["focus:1"] : ["press", "wait"]),
                         "targeted \(name) needs one keyboard handoff even when AX reports focus, or one shortcut if short")
            hop.travelCompletion = nil
        }
        for outcome in [Hop.TravelOutcome.stalled, .landedShort] {
            Bridge.presses = 0
            let hop = Hop()
            hop.capturesTravel = true
            hop.start()
            hop.writeGuard.invalidate()
            HopCalls.values = []
            hop.completeTravel(outcome)
            suite.expect(Bridge.presses == 0 && hop.waits == 1
                         && hop.arrowPressesLeft == SpaceHopSupport.maximumArrowSteps
                         && hop.warps.isEmpty && HopCalls.values.isEmpty,
                         "a cancelled hop cannot replay a shortcut after unsuccessful native travel")
        }
        let beforeLookup = Hop()
        Hop.current = beforeLookup
        beforeLookup.writeGuard.invalidate()
        HopCalls.values = []
        beforeLookup.start()
        suite.expect(Hop.current == nil && HopCalls.values.isEmpty,
                     "input before travel registration prevents even the initial raise")
        let duringLookup = Hop()
        Hop.current = duringLookup
        duringLookup.appIsAlreadyHere = true
        Hop.Activator.interruptLookup = true
        Bridge.presses = 0
        HopCalls.values = []
        duringLookup.start()
        Hop.Activator.interruptLookup = false
        suite.expect(Hop.current == nil && HopCalls.values == ["visible"] && Bridge.presses == 0,
                     "input during lookup prevents fallback activation and Space shortcuts")
        let cancelledHop = Hop()
        cancelledHop.writeGuard.invalidate()
        Bridge.presses = 0
        cancelledHop.stepWithSpaceShortcut()
        suite.expect(Bridge.presses == 0 && cancelledHop.waits == 0
                     && cancelledHop.arrowPressesLeft == SpaceHopSupport.maximumArrowSteps
                     && cancelledHop.warps.isEmpty,
                     "a hop cancelled before its first step does not press or move the pointer")
        Hop.Activator.result = .failed
        HopCalls.values = []

        // With 64-point icons the Dock's strip is 160 points deep, measured
        // from the edge of the display the pointer is on.
        let dock: [(NSPoint, DockPreviewOrientation, Bool, String)] = [
            (NSPoint(x: 700, y: 900), .bottom, false, "a pointer on the top row of a display with another above it"),
            (NSPoint(x: 2000, y: 1080), .right, false, "a pointer on the top row of a display on the right"),
            (NSPoint(x: 3300, y: 1080), .right, true, "a pointer on the top row of a display on the right, by its right edge"),
            (NSPoint(x: 700, y: 901), .bottom, true, "a pointer on the bottom row of the upper display"),
            (NSPoint(x: 700, y: 1), .bottom, true, "a pointer on the bottom row of a display"),
            (NSPoint(x: 1440, y: 500), .left, true, "a pointer on the first column of a display on the right"),
        ]
        for (pointer, orientation, near, place) in dock {
            let found = Dock(orientation).isNearDock(pointer)
            suite.expect(found == near,
                         "\(place) is \(near ? "inside" : "outside") the strip of a Dock on the \(orientation) edge of that display, found \(found)")
        }
        Screen.screens = []
        Screen.main = nil
        Bridge.current = nil
        Bridge.windowSpaces = []
        Event.mouseLocation = .zero
    }
}
