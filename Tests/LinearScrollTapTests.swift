// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The raw wheel tap's handler is extracted from ScrollInverter.swift on every
/// test build (Tests/generate_sources.py) and fed real wheel events. Only the
/// services it asks and the defaults it reads are replaced here.
enum LinearScrollTapTests {
    enum StandardDefaults { static var standard = Foundation.UserDefaults() }
    final class Exceptions {
        static let shared = Exceptions()
        var excepted: Set<MouseExceptionScope> = []
        func excludesPointerTarget(_ scope: MouseExceptionScope, at point: CGPoint,
                                   sourceProcessID: Int64 = 0) -> Bool {
            excepted.contains(scope)
        }
    }
    final class Target {
        static let shared = Target()
        var isOwn = false
        var enabled = false
        let clickThroughWindowIDs = Set<CGWindowID>()
        func contains(_ point: CGPoint) -> Bool { isOwn }
        func setEnabled(_ enabled: Bool) { self.enabled = enabled }
    }
    final class Permissions {
        static let shared = Permissions()
        var accessibility = false
    }
    final class Session {
        static let shared = Session()
        let isActive = true
    }
    /// False stands for a remote screen's scroll, posted below the HID stage.
    final class HIDStage {
        static let shared = HIDStage()
        var passes = true
        func passed(_ event: CGEvent) -> Bool { passes }
    }
    final class GridTracker {
        static let shared = GridTracker()
        var containsPoint = false
        func contains(_ point: CGPoint) -> Bool { containsPoint }
    }
    /// Mouse button shortcuts' side-wheel reader, extracted as shipped.
    final class SideWheel {
        typealias ScrollInverter = Inverter
        var lastGesturePhaseTimestamp: UInt64?
    }
    final class Switcher {
        static let shared = Switcher()
        var scrollNavigationActive = false
    }
    final class Inverter {
        typealias UserDefaults = StandardDefaults
        typealias Permissions = LinearScrollTapTests.Permissions
        typealias MouseAppExceptions = Exceptions
        typealias ScrollWheelTarget = Target
        typealias SessionActivity = Session
        typealias ScrollWheelHIDStage = HIDStage
        typealias DockStackGridTracker = GridTracker
        typealias AppSwitcher = Switcher
        // Events built here carry this process's id, which the shipped tap
        // skips as its own glide frames.
        static let ownProcessID: Int64 = -1
        let tapStateLock = NSLock()
        var tap: CFMachPort?
        var lastGesturePhaseTimestamp: UInt64?
        var linearCarryVertical: Double = 0
        var linearCarryHorizontal: Double = 0
        let pinchZoomLock = NSLock()
        var zoomState = ScrollZoomGestureState()
        var pinchPosts = 0
        var pinchEvents: [(phase: Int64, point: CGPoint?)] = []
        var isRunning = false
        func start() { isRunning = true; zoomState.start() }
        func stop() {
            isRunning = false
            Target.shared.setEnabled(false)
            _ = zoomState.stop()
        }
        func postPinch(phase: Int64, magnification: Double, at point: CGPoint?) {
            pinchEvents.append((phase, point))
            if phase == 2 { pinchPosts += 1 }
        }
    }

    static func run(_ suite: TestSuite) {
        let name = "com.vorssaint.tests.linear-scroll-tap.\(UUID().uuidString)"
        let defaults = Foundation.UserDefaults(suiteName: name)!
        let previousDefaults = StandardDefaults.standard
        StandardDefaults.standard = defaults
        defer {
            defaults.removePersistentDomain(forName: name)
            StandardDefaults.standard = previousDefaults
            Exceptions.shared.excepted = []
            HIDStage.shared.passes = true
            GridTracker.shared.containsPoint = false
            DockGridWheelLedger.shared.reset()
            Switcher.shared.scrollNavigationActive = false
            Target.shared.isOwn = false
            Target.shared.enabled = false
            Permissions.shared.accessibility = false
        }
        func configure(linear: Bool = true, installed: Bool = true, lines: Int = 3,
                       invert: Bool = false, invertHorizontal: Bool = false, inverterInstalled: Bool = true,
                       sidewaysKey: ScrollHorizontalModifier? = nil,
                       speedKey: ScrollHorizontalModifier? = nil, speedFactor: Int = 3) {
            defaults.set(installed, forKey: AppFeature.linearScroll.availabilityKey)
            defaults.set(linear, forKey: DefaultsKey.linearScrollEnabled)
            defaults.set(lines, forKey: DefaultsKey.linearScrollLines)
            defaults.set(inverterInstalled, forKey: AppFeature.scrollInverter.availabilityKey)
            defaults.set(invert, forKey: DefaultsKey.scrollInverterEnabled)
            defaults.set(invertHorizontal, forKey: DefaultsKey.scrollInverterHorizontalEnabled)
            defaults.set(sidewaysKey != nil, forKey: AppFeature.scrollHorizontal.availabilityKey)
            defaults.set(sidewaysKey != nil, forKey: DefaultsKey.scrollHorizontalEnabled)
            defaults.set(sidewaysKey?.rawValue, forKey: DefaultsKey.scrollHorizontalModifier)
            defaults.set(speedKey != nil, forKey: AppFeature.scrollSpeed.availabilityKey)
            defaults.set(speedKey != nil, forKey: DefaultsKey.scrollSpeedEnabled)
            defaults.set(speedKey?.rawValue, forKey: DefaultsKey.scrollSpeedModifier)
            defaults.set(speedFactor, forKey: DefaultsKey.scrollSpeedMultiplier)
            Exceptions.shared.excepted = []
        }
        /// One event through the shipped handler; nil when it was held back.
        func deliver(_ event: CGEvent, through inverter: Inverter = Inverter()) -> CGEvent? {
            inverter.handle(type: .scrollWheel, event: event)?.takeUnretainedValue()
        }

        // Notches as a plain Bluetooth wheel sends them with macOS acceleration
        // on: slow, medium and fast turns of the same single notch.
        configure()
        let slow = deliver(wheel(line: 1, fixed: 0.1, point: 1))
        let medium = deliver(wheel(line: 1, fixed: 0.403, point: 5))
        let fast = deliver(wheel(line: 7, fixed: 7.298, point: 73))
        suite.expect([slow, medium, fast].allSatisfy { $0.map(verticalLine) == 3 },
                     "a slow, a medium and a fast notch leave the wheel tap as the same three lines")

        let pointOnly = deliver(wheel(line: 0, fixed: 0, point: 10))
        suite.expect(pointOnly.map(verticalLine) == 3,
                     "a discrete point-only wheel event survives the raw tap and moves one notch")

        configure(lines: 1)
        let fraction = deliver(wheel(line: 1, fixed: 1.5, point: 15))
        suite.expect(fraction.map(verticalLine) == 1 && fraction.map(verticalFixed) == 1,
                     "a high-resolution notch whose line already matches still loses its extra half line")

        configure()
        let carrying = Inverter()
        let quarters = (0..<4).map { _ in deliver(wheel(line: 0, fixed: 0.25, point: 0), through: carrying) }
        let delivered = quarters.compactMap { $0 }
        suite.expect(delivered.map(verticalLine).reduce(0, +) == 3
                        && delivered.allSatisfy { verticalLine($0) != 0 },
                     "four quarter notches add up to one notch, and a quarter that moves no whole line is held back")

        configure()
        let afterException = Inverter()
        _ = deliver(wheel(line: 0, fixed: 0.25, point: 0), through: afterException)
        Exceptions.shared.excepted = [.linearScroll]
        _ = deliver(wheel(line: 1, fixed: 1, point: 10), through: afterException)
        Exceptions.shared.excepted = []
        suite.expect(deliver(wheel(line: 0, fixed: 0.25, point: 0), through: afterException) == nil,
                     "a fractional notch does not carry through an excepted app")

        configure()
        let afterOff = Inverter()
        _ = deliver(wheel(line: 0, fixed: 0.25, point: 0), through: afterOff)
        configure(linear: false)
        _ = deliver(wheel(line: 1, fixed: 1, point: 10), through: afterOff)
        configure()
        suite.expect(deliver(wheel(line: 0, fixed: 0.25, point: 0), through: afterOff) == nil,
                     "a fractional notch does not carry through a disabled interval")

        configure()
        Exceptions.shared.excepted = [.linearScroll]
        let excepted = deliver(wheel(line: 4, fixed: 4, point: 40))
        suite.expect(excepted.map(verticalLine) == 4 && excepted.map(verticalFixed) == 4,
                     "an app on linear scrolling's own list gets the wheel exactly as macOS sent it")

        configure(linear: false)
        let off = deliver(wheel(line: 4, fixed: 4, point: 40))
        configure(installed: false)
        let uninstalled = deliver(wheel(line: 4, fixed: 4, point: 40))
        suite.expect(off.map(verticalLine) == 4 && uninstalled.map(verticalLine) == 4,
                     "linear scrolling switched off or uninstalled leaves the wheel alone")

        configure(invert: true)
        let flipped = deliver(wheel(line: 4, fixed: 4, point: 40))
        configure(invert: true, inverterInstalled: false)
        let inverterRemoved = deliver(wheel(line: 4, fixed: 4, point: 40))
        suite.expect(flipped.map(verticalLine) == -3 && inverterRemoved.map(verticalLine) == 3,
                     "the capped notch is flipped only while the inverter is installed, not because linear scrolling keeps the tap up")

        configure(invert: true)
        Exceptions.shared.excepted = [.scrollDirection]
        let directionExcepted = deliver(wheel(line: 4, fixed: 4, point: 40))
        suite.expect(directionExcepted.map(verticalLine) == 3,
                     "an app excepted from the direction change is still capped by linear scrolling")

        configure(linear: false, invert: true)
        defaults.set(true, forKey: AppFeature.scrollZoom.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.pinchZoomEnabled)
        defaults.set(ScrollZoomModifier.command.rawValue, forKey: DefaultsKey.pinchZoomModifier)
        Switcher.shared.scrollNavigationActive = true
        let switcherInverter = Inverter()
        let switcherWheel = deliver(wheel(line: 4, fixed: 4, point: 40, flags: .maskCommand),
                                    through: switcherInverter)
        suite.expect(switcherWheel.map(verticalLine) == -4 && switcherInverter.pinchPosts == 0,
                     "Command-wheel keeps inversion and never enters Zoom while the switcher owns scrolling")
        Switcher.shared.scrollNavigationActive = false
        let pinchDirection = ScrollDirectionPreferences(defaults: defaults)
        let ownInverter = Inverter()
        _ = ownInverter.zoomState.update(pinchDirection.zoom)
        ownInverter.zoomState.start()
        Target.shared.isOwn = true
        suite.expect(!ownInverter.consumeZoom(wheel(line: 1, fixed: 1, point: 10, flags: .maskCommand),
                                              direction: pinchDirection) && ownInverter.pinchPosts == 0,
                     "Pinch leaves an own panel's wheel unchanged")
        configure(invert: true)
        defaults.set(true, forKey: AppFeature.scrollZoom.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.pinchZoomEnabled)
        defaults.set(ScrollZoomModifier.option.rawValue, forKey: DefaultsKey.pinchZoomModifier)
        let ownWheel = deliver(wheel(line: 4, fixed: 4, point: 40, flags: .maskAlternate))
        suite.expect(ownWheel.map(verticalLine) == -3,
                     "a panel that declines zoom still receives inversion and the linear cap")
        Target.shared.isOwn = false
        suite.expect(ownInverter.consumeZoom(wheel(line: 1, fixed: 1, point: 10, flags: .maskCommand),
                                             direction: pinchDirection) && ownInverter.pinchPosts == 1,
                     "Pinch still consumes a single tick over an external window")
        let a = CGPoint(x: 10, y: 20), b = CGPoint(x: 30, y: 40)
        let gestures = Inverter()
        gestures.postPinchZoomLocked(1, modifier: .option, at: a)
        gestures.postPinchZoomLocked(1, modifier: .option, at: a)
        gestures.postPinchZoomLocked(-1, modifier: .option, at: b)
        gestures.endPinchZoomLocked()
        suite.expect(gestures.pinchEvents.map(\.phase) == [1, 2, 2, 4, 1, 2, 4]
                     && gestures.pinchEvents.map(\.point) == [a, a, a, a, b, b, b],
                     "moving between views ends the old gesture at its original point before beginning the next")

        defaults.set(false, forKey: AppFeature.scrollZoom.availabilityKey)
        defaults.set(false, forKey: DefaultsKey.pinchZoomEnabled)

        configure(sidewaysKey: .option)
        let sideways = deliver(wheel(line: 4, fixed: 4, point: 40, flags: .maskAlternate))
        suite.expect(sideways.map(verticalLine) == 0
                        && sideways?.getIntegerValueField(.scrollWheelEventDeltaAxis2) == 3,
                     "a modifier-held notch is capped before it is turned sideways")

        configure()
        let nativeZoom = deliver(wheel(line: 4, fixed: 4, point: 40, flags: .maskControl))
        suite.expect(nativeZoom.map(verticalLine) == 4 && nativeZoom.map(verticalFixed) == 4,
                     "Control-wheel keeps native zoom when Control is not the horizontal shortcut")
        configure(sidewaysKey: .control)
        let controlSideways = deliver(wheel(line: 4, fixed: 4, point: 40, flags: .maskControl))
        suite.expect(controlSideways.map(verticalLine) == 0
                        && controlSideways?.getIntegerValueField(.scrollWheelEventDeltaAxis2) == 3,
                     "the explicit Control-to-horizontal shortcut still receives the fixed notch")
        Exceptions.shared.excepted = [.scrollDirection]
        let exceptedZoom = deliver(wheel(line: 4, fixed: 4, point: 40, flags: .maskControl))
        suite.expect(exceptedZoom.map(verticalLine) == 4,
                     "a direction exception also preserves Control-wheel zoom")

        configure()
        let continuous = deliver(wheel(continuous: true, line: 0, fixed: 4, point: 40))
        suite.expect(continuous?.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 30
                        && continuous.map(verticalFixed) == 3,
                     "a wheel reported as continuous is capped in the points and lines apps read")

        configure()
        let trackpad = wheel(continuous: true, line: 0, fixed: 4, point: 40)
        trackpad.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1)
        suite.expect(deliver(trackpad)?.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 40,
                     "a trackpad gesture passes through untouched")

        // Screen Sharing posts the controlling computer's scroll below the
        // HID stage as phaseless pixel events, already turned its way.
        configure(invert: true)
        let local = Inverter()
        _ = deliver(wheel(line: 0, fixed: 0.25, point: 0), through: local)
        let carried = local.linearCarryVertical
        HIDStage.shared.passes = false
        let remote = wheel(continuous: true, line: 0, fixed: 4, point: 40)
        suite.expect(deliver(remote, through: local) === remote
                        && remote.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 40
                        && verticalFixed(remote) == 4 && local.linearCarryVertical == carried,
                     "a remote screen's scroll is neither capped nor turned, and leaves the local carry alone")
        HIDStage.shared.passes = true

        // The Dock stack grid's wheel was already turned at the HID stage and
        // recorded there; the annotated tap must not apply direction, linear
        // scaling or speed a second time.
        configure(invert: true, speedKey: .option, speedFactor: 4)
        let gridWheel = timed(wheel(line: 2, fixed: 2, point: 20, flags: .maskAlternate))
        DockGridWheelLedger.shared.reset()
        DockGridWheelLedger.shared.record(gridWheel)
        suite.expect(deliver(gridWheel) === gridWheel && verticalLine(gridWheel) == 2
                        && gridWheel.flags.contains(.maskAlternate),
                     "a HID-prepared Dock stack grid wheel is left alone by the annotated tap")

        // HID preparation runs only inside the cached grid rectangle, turns a
        // wheel once, records the changed event, and leaves other input alone.
        configure(linear: false, invert: true)
        DockGridWheelLedger.shared.reset()
        let outside = Inverter()
        let outsideWheel = timed(wheel(line: 2, fixed: 2, point: 20))
        let untouched = outside.processDockGridAtHID(outsideWheel)?.takeUnretainedValue()
        suite.expect(untouched === outsideWheel && verticalLine(outsideWheel) == 2
                        && !DockGridWheelLedger.shared.contains(outsideWheel),
                     "a wheel outside the Dock stack grid is left for the annotated tap")
        GridTracker.shared.containsPoint = true
        let inside = Inverter()
        let insideWheel = timed(wheel(line: 2, fixed: 2, point: 20))
        let prepared = inside.processDockGridAtHID(insideWheel)?.takeUnretainedValue()
        suite.expect(prepared === insideWheel && verticalLine(insideWheel) == -2
                        && DockGridWheelLedger.shared.contains(insideWheel)
                        && insideWheel.getIntegerValueField(.eventSourceUserData) == 0,
                     "a wheel over the Dock stack grid is turned once at HID and recorded")
        DockGridWheelLedger.shared.reset()
        let trackpadOverGrid = timed(wheel(continuous: true, line: 0, fixed: 4, point: 40))
        trackpadOverGrid.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1)
        let untouchedTrackpad = inside.processDockGridAtHID(trackpadOverGrid)?.takeUnretainedValue()
        suite.expect(untouchedTrackpad === trackpadOverGrid
                        && trackpadOverGrid.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 40
                        && !DockGridWheelLedger.shared.contains(trackpadOverGrid),
                     "a trackpad gesture over the grid keeps its phase and is not recorded")
        configure(linear: false, invert: true)
        Exceptions.shared.excepted = [.scrollDirection]
        DockGridWheelLedger.shared.reset()
        let exceptedGrid = Inverter()
        let exceptedWheel = timed(wheel(line: 2, fixed: 2, point: 20))
        let unchanged = exceptedGrid.processDockGridAtHID(exceptedWheel)?.takeUnretainedValue()
        suite.expect(unchanged === exceptedWheel && verticalLine(exceptedWheel) == 2
                        && !DockGridWheelLedger.shared.contains(exceptedWheel),
                     "an excepted grid wheel is not recorded, so its annotated path stays unchanged")
        configure(linear: false, invert: true, invertHorizontal: true, sidewaysKey: .shift)
        DockGridWheelLedger.shared.reset()
        let redirected = Inverter()
        let shiftedWheel = timed(wheel(line: 2, fixed: 2, point: 20, flags: .maskShift))
        _ = redirected.processDockGridAtHID(shiftedWheel)
        suite.expect(shiftedWheel.getIntegerValueField(.scrollWheelEventDeltaAxis1) == 0
                        && shiftedWheel.getIntegerValueField(.scrollWheelEventDeltaAxis2) == -2
                        && !shiftedWheel.flags.contains(.maskShift)
                        && shiftedWheel.getIntegerValueField(.eventSourceUserData) == ScrollWheelSupport.horizontalRedirectTag
                        && DockGridWheelLedger.shared.contains(shiftedWheel),
                     "a redirected grid wheel keeps its horizontal redirect marker and is recorded for the annotated skip")
        configure(linear: true, lines: 3, invert: false)
        DockGridWheelLedger.shared.reset()
        let capped = Inverter()
        let cappedWheel = timed(wheel(line: 7, fixed: 7, point: 70))
        let cappedResult = capped.processDockGridAtHID(cappedWheel)?.takeUnretainedValue()
        suite.expect(cappedResult === cappedWheel && verticalLine(cappedWheel) == 3
                        && DockGridWheelLedger.shared.contains(cappedWheel),
                     "linear scrolling caps a grid wheel at HID once and records the result")
        DockGridWheelLedger.shared.reset()

        // The session taps that keep the wheel read it through this copy.
        configure(invert: true)
        let notch = wheel(line: 2, fixed: 2, point: 20)
        let turned = Inverter.directionApplied(to: notch)
        suite.expect(turned !== notch && verticalLine(turned) == -2 && verticalLine(notch) == 2,
                     "session taps read a local wheel turned the way Scroll Direction turns it, on a copy")
        HIDStage.shared.passes = false
        suite.expect(Inverter.directionApplied(to: notch) === notch,
                     "session taps read a remote screen's scroll as it came")
        HIDStage.shared.passes = true
        Exceptions.shared.excepted = [.scrollDirection]
        suite.expect(Inverter.directionApplied(to: notch) === notch,
                     "session taps read the wheel unturned over an app excepted from Scroll Direction")
        configure(invert: false)
        suite.expect(Inverter.directionApplied(to: notch) === notch,
                     "session taps read the wheel unturned while Scroll Direction is off")

        // Scroll Direction turned the side wheel at the HID stage before
        // Mouse button shortcuts saw it, so saved shortcuts hold the turned
        // direction. A push AppKit calls left reads right while it is on.
        let push = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                           wheel1: 0, wheel2: 0, wheel3: 0)!
        push.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
        push.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: 1)
        push.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: 1)
        push.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: 10)
        configure(invertHorizontal: true)
        suite.expect(SideWheel().sideWheelInput(for: push) == MouseButtonShortcutSupport.sideWheelRightInput,
                     "a side-wheel push reads the way horizontal Scroll Direction turns it, so saved shortcuts keep their direction")
        configure()
        suite.expect(SideWheel().sideWheelInput(for: push) == MouseButtonShortcutSupport.sideWheelLeftInput,
                     "a side-wheel push reads as pushed while horizontal Scroll Direction is off")

        configure(linear: false, speedKey: .option, speedFactor: 4)
        let sped = deliver(wheel(line: 2, fixed: 2, point: 20, flags: .maskAlternate))
        suite.expect(sped.map(verticalLine) == 8 && sped?.flags.isEmpty == true,
                     "Option-held speed multiplies the raw notch and consumes the modifier")
        configure(speedKey: .option, speedFactor: 3)
        let linearThenSpeed = deliver(wheel(line: 7, fixed: 7, point: 70, flags: .maskAlternate))
        suite.expect(linearThenSpeed.map(verticalLine) == 9,
                     "linear scrolling caps the notch before speed multiplies it")
        configure(linear: false, sidewaysKey: .option, speedKey: .option, speedFactor: 4)
        let horizontalWins = deliver(wheel(line: 2, fixed: 2, point: 20, flags: .maskAlternate))
        suite.expect(horizontalWins.map(verticalLine) == 0
                        && horizontalWins?.getIntegerValueField(.scrollWheelEventDeltaAxis2) == 2,
                     "horizontal redirection with the same modifier wins over speed")
        configure(linear: false, speedKey: .option, speedFactor: 4)
        Exceptions.shared.excepted = [.scrollSpeed]
        let speedExcepted = deliver(wheel(line: 2, fixed: 2, point: 20, flags: .maskAlternate))
        suite.expect(speedExcepted.map(verticalLine) == 2
                        && speedExcepted?.flags.contains(.maskAlternate) == true,
                     "an app on scroll speed's own list keeps the unmodified wheel")
        configure(linear: false, speedKey: .option, speedFactor: 4)
        Target.shared.isOwn = true
        let ownSpeed = deliver(wheel(line: 2, fixed: 2, point: 20, flags: .maskAlternate))
        suite.expect(ownSpeed.map(verticalLine) == 2
                        && ownSpeed?.flags.contains(.maskAlternate) == true,
                     "own windows skip modifier-held speed")
        Target.shared.isOwn = false
        configure(linear: false, speedKey: .option, speedFactor: 4)
        let trackpadSpeed = wheel(continuous: true, line: 0, fixed: 4, point: 40, flags: .maskAlternate)
        trackpadSpeed.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1)
        let continuousMouseSpeed = deliver(wheel(continuous: true, line: 0, fixed: 4, point: 40,
                                                 flags: .maskAlternate))
        suite.expect(deliver(trackpadSpeed)?.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 40,
                     "trackpad gestures stay unscaled while the speed modifier is held")
        suite.expect(continuousMouseSpeed?.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 160,
                     "continuous mouse wheels still multiply under the speed modifier")
        let subline = deliver(wheel(line: 0, fixed: 0.125, point: 0, flags: .maskAlternate))
        suite.expect(subline.map(verticalFixed) == 0.5 && subline.map(verticalLine) == 0
                        && subline?.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 0,
                     "a fixed-point-only wheel tick keeps its scaled fraction without inventing pixels or lines")
        for sign: Int64 in [-1, 1] {
            let large = deliver(wheel(line: sign * 20_000, fixed: Double(sign), point: sign * 1_000_000_000,
                                      flags: .maskAlternate))
            suite.expect(large.map(verticalLine) == Int64(sign > 0 ? Int16.max : Int16.min)
                            && large?.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
                                == Int64(sign > 0 ? Int32.max : Int32.min),
                         "scaling a large input saturates the Quartz integer fields without reversing direction")
        }

        for continuous in [false, true] {
            configure(linear: false, invertHorizontal: true, sidewaysKey: .option, speedKey: .option)
            let diagonal = wheel(continuous: continuous, line: 1, fixed: 0.125, point: 1,
                                 flags: [.maskAlternate, .maskAlphaShift])
            diagonal.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -2)
            diagonal.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -0.5)
            diagonal.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -5)
            let scaled = deliver(diagonal)
            suite.expect(scaled.map { ScrollWheelAxisDelta($0, axis: .vertical) }
                            == ScrollWheelAxisDelta(line: 3, point: 3, fixedPoint: 0.375)
                            && scaled.map { ScrollWheelAxisDelta($0, axis: .horizontal) }
                            == ScrollWheelAxisDelta(line: 6, point: 15, fixedPoint: 1.5)
                            && scaled?.flags == .maskAlphaShift,
                         "a diagonal wheel scales each precise field, inverts the selected axis and keeps other flags")
        }

        configure(linear: false, sidewaysKey: .control, speedKey: .control)
        defaults.set(true, forKey: AppFeature.scrollZoom.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.pinchZoomEnabled)
        defaults.set(ScrollZoomModifier.control.rawValue, forKey: DefaultsKey.pinchZoomModifier)
        let pinching = Inverter()
        _ = pinching.zoomState.update(ScrollDirectionPreferences(defaults: defaults).zoom)
        pinching.zoomState.start()
        suite.expect(deliver(wheel(line: 1, fixed: 1, point: 10, flags: .maskControl), through: pinching) == nil
                        && pinching.pinchPosts == 1, "Pinch wins when all three actions share Control")
        Exceptions.shared.excepted = [.scrollDirection]
        let onlySpeed = deliver(wheel(line: 1, fixed: 0.125, point: 1, flags: .maskControl))
        suite.expect(onlySpeed?.flags.isEmpty == true && onlySpeed?.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 3,
                     "a direction-only exception leaves Control speed available with both competing actions excepted")
        Exceptions.shared.excepted.insert(.scrollSpeed)
        let allExcepted = deliver(wheel(line: 1, fixed: 0.125, point: 1, flags: .maskControl))
        suite.expect(allExcepted?.flags == .maskControl && allExcepted?.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 1,
                     "an exception for speed as well leaves the original Control-wheel available to the app")
        defaults.set(false, forKey: AppFeature.scrollZoom.availabilityKey)
        defaults.set(false, forKey: DefaultsKey.pinchZoomEnabled)

        configure(lines: 1, speedKey: .option)
        for boostFirst in [true, false] {
            let inverter = Inverter()
            let first = deliver(wheel(line: 0, fixed: 0.5, point: 5, flags: boostFirst ? .maskAlternate : []),
                                through: inverter)
            let second = deliver(wheel(line: 0, fixed: 0.5, point: 5, flags: boostFirst ? [] : .maskAlternate),
                                 through: inverter)
            suite.expect(first.map(verticalLine) == (boostFirst ? 1 : nil)
                            && second.map(verticalLine) == (boostFirst ? 1 : 2)
                            && inverter.linearCarryVertical == 0,
                         "each half-notch carries the speed of its own tick through a modifier change")
        }

        configure(linear: false, installed: false, inverterInstalled: false, speedKey: .option)
        let lifecycle = Inverter()
        lifecycle.syncWithPreferences()
        suite.expect(!lifecycle.isRunning && !Target.shared.enabled, "speed alone waits for Accessibility")
        Permissions.shared.accessibility = true
        lifecycle.syncWithPreferences()
        suite.expect(lifecycle.isRunning && Target.shared.enabled, "the accessibility grant arms speed and protects own windows")
        Permissions.shared.accessibility = false
        lifecycle.syncWithPreferences()
        suite.expect(!lifecycle.isRunning && !Target.shared.enabled, "revocation releases the speed-only wheel tap")
        Permissions.shared.accessibility = true
        defaults.set(false, forKey: AppFeature.scrollSpeed.availabilityKey)
        lifecycle.syncWithPreferences()
        suite.expect(!lifecycle.isRunning && !Target.shared.enabled, "an old enabled switch cannot rearm an uninstalled feature")
    }

    private static func timed(_ event: CGEvent) -> CGEvent {
        event.timestamp = mach_absolute_time()
        return event
    }

    private static func verticalLine(_ event: CGEvent) -> Int64 {
        event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
    }

    private static func verticalFixed(_ event: CGEvent) -> Double {
        event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
    }

    private static func wheel(continuous: Bool = false, line: Int64, fixed: Double, point: Int64,
                              flags: CGEventFlags = []) -> CGEvent {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                            wheel1: 0, wheel2: 0, wheel3: 0)!
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: continuous ? 1 : 0)
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: line)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: fixed)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: point)
        event.flags = flags
        return event
    }
}
