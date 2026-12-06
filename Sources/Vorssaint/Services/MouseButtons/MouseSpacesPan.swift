// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation
import ObjectiveC

/// The Dock's own swipe, posted the way a trackpad posts it, so the Spaces
/// and Mission Control follow the hand instead of jumping one step at a time.
///
/// macOS 27 reads a Dock swipe from an `IOHIDEvent` attached to the event,
/// built here through the private `HIDEvent` class and SkyLight's
/// `SLEventSetIOHIDEvent`. Earlier releases are untested with this path and
/// keep the keyboard-shortcut gesture, so `isAvailable` is false there, as it
/// is whenever a private piece is missing. The event layout follows yabai's
/// SIP-enabled Space switch.
enum DockSwipe {
    enum Motion: Int {
        case horizontal = 1
        case vertical = 2
    }

    static var isAvailable: Bool { api != nil }

    /// Posts one frame of a Dock swipe.
    static func post(_ frame: MouseSpacesPanSupport.Frame, motion: Motion) {
        autoreleasepool {
            guard let event = event(frame, motion: motion) else { return }
            event.post(tap: .cgSessionEventTap)
        }
    }

    // MARK: - The private pieces

    // `IOHIDEventFieldBase(type)` is `type << 16`.
    private static let typeVelocity: UInt32 = 9
    private static let typeDockSwipe: UInt32 = 23
    private static let fieldMotion: UInt32 = typeDockSwipe << 16 | 1
    private static let fieldProgress: UInt32 = typeDockSwipe << 16 | 2
    private static let fieldFlavor: UInt32 = typeDockSwipe << 16 | 5
    private static let fieldVelocityX: UInt32 = typeVelocity << 16
    private static let fieldVelocityY: UInt32 = typeVelocity << 16 | 1
    private static let flavorDockPrimary = 3
    private static let optionPhaseShift: UInt32 = 24
    /// The private DockControl event type, not the generic gesture type 29.
    private static let dockControlType = CGEventType(rawValue: 30)!

    private typealias Alloc = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
    private typealias Initialize = @convention(c) (AnyObject, Selector, UInt32, UInt64, UInt64) -> Unmanaged<AnyObject>?
    private typealias SetOptions = @convention(c) (AnyObject, Selector, UInt32) -> Void
    private typealias SetInteger = @convention(c) (AnyObject, Selector, Int, UInt32) -> Void
    private typealias SetDouble = @convention(c) (AnyObject, Selector, Double, UInt32) -> Void
    private typealias Append = @convention(c) (AnyObject, Selector, AnyObject) -> Void
    private typealias SetHIDEvent = @convention(c) (CGEvent, UnsafeMutableRawPointer) -> Void

    private struct API {
        let hidClass: AnyClass
        let alloc: Alloc
        let initialize: Initialize
        let setOptions: SetOptions
        let setInteger: SetInteger
        let setDouble: SetDouble
        let append: Append
        let setHIDEvent: SetHIDEvent
    }

    private static let selectors = (
        alloc: NSSelectorFromString("alloc"),
        initialize: NSSelectorFromString("initWithType:timestamp:senderID:"),
        setOptions: NSSelectorFromString("setOptions:"),
        setInteger: NSSelectorFromString("setIntegerValue:forField:"),
        setDouble: NSSelectorFromString("setDoubleValue:forField:"),
        append: NSSelectorFromString("appendEvent:")
    )

    /// Resolved once. Nil before macOS 27 or when any piece is missing.
    private static let api: API? = {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27,
              let hidClass = NSClassFromString("HIDEvent"),
              let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let setHIDEvent = dlsym(skyLight, "SLEventSetIOHIDEvent"),
              let allocMethod = class_getClassMethod(hidClass, selectors.alloc)
        else { return nil }
        func implementation<T>(_ selector: Selector, as type: T.Type) -> T? {
            class_getInstanceMethod(hidClass, selector).map { unsafeBitCast(method_getImplementation($0), to: type) }
        }
        guard let initialize = implementation(selectors.initialize, as: Initialize.self),
              let setOptions = implementation(selectors.setOptions, as: SetOptions.self),
              let setInteger = implementation(selectors.setInteger, as: SetInteger.self),
              let setDouble = implementation(selectors.setDouble, as: SetDouble.self),
              let append = implementation(selectors.append, as: Append.self)
        else { return nil }
        return API(hidClass: hidClass,
                   alloc: unsafeBitCast(method_getImplementation(allocMethod), to: Alloc.self),
                   initialize: initialize, setOptions: setOptions, setInteger: setInteger,
                   setDouble: setDouble, append: append,
                   setHIDEvent: unsafeBitCast(setHIDEvent, to: SetHIDEvent.self))
    }()

    private static func hidEvent(_ api: API, type: UInt32) -> AnyObject? {
        // +alloc hands over one reference and -init consumes it, returning its own.
        guard let allocated = api.alloc(api.hidClass, selectors.alloc)?.takeUnretainedValue() else { return nil }
        return api.initialize(allocated, selectors.initialize, type, 0, 0)?.takeRetainedValue()
    }

    /// One Dock swipe frame. The end phases carry a child velocity event.
    private static func event(_ frame: MouseSpacesPanSupport.Frame, motion: Motion) -> CGEvent? {
        guard let api, let hid = hidEvent(api, type: typeDockSwipe) else { return nil }
        api.setOptions(hid, selectors.setOptions, frame.phase.rawValue << optionPhaseShift)
        api.setInteger(hid, selectors.setInteger, motion.rawValue, fieldMotion)
        api.setInteger(hid, selectors.setInteger, flavorDockPrimary, fieldFlavor)
        api.setDouble(hid, selectors.setDouble, frame.progress, fieldProgress)
        if frame.phase == .ended || frame.phase == .cancelled {
            guard let child = hidEvent(api, type: typeVelocity) else { return nil }
            api.setDouble(child, selectors.setDouble, frame.velocity, fieldVelocityX)
            api.setDouble(child, selectors.setDouble, frame.velocity, fieldVelocityY)
            api.append(hid, selectors.append, child)
        }
        guard let event = CGEvent(source: nil) else { return nil }
        event.type = dockControlType
        // SkyLight retains the HID event it is handed.
        api.setHIDEvent(event, Unmanaged.passUnretained(hid).toOpaque())
        return event
    }
}

/// One live pan: a Dock swipe that follows the held button's motion and
/// settles when it is let go. Main thread only, like the tap that drives it.
/// Ends when released, so the Dock is never left mid-swipe.
final class MouseSpacesPan {
    static var isAvailable: Bool { DockSwipe.isAvailable }

    private var pan: MouseSpacesPanSupport.Pan
    private let motion: DockSwipe.Motion
    /// Dock progress per point of hand travel.
    private let scale: Double
    private let displayID: CGDirectDisplayID
    /// What each vertical direction opens, and the hand's height above where
    /// the swipe began (in progress units), so each side can open its own.
    private let up: MouseSpacesGestureSupport.OverviewChoice
    private let down: MouseSpacesGestureSupport.OverviewChoice
    private var handUp = 0.0

    /// Starts a pan on the display under the pointer. Nil when that display
    /// or its Spaces cannot be read, so the caller can fall back.
    init?(axis: MouseSpacesGestureSupport.Axis,
          up: MouseSpacesGestureSupport.OverviewChoice = .missionControl,
          down: MouseSpacesGestureSupport.OverviewChoice = .appExpose) {
        guard DockSwipe.isAvailable, let displayID = Self.pointerDisplay() else { return nil }
        let bounds = CGDisplayBounds(displayID)
        let span: Double
        let room: MouseSpacesPanSupport.Room
        switch axis {
        case .horizontal:
            guard bounds.width > 0, let state = Self.spaceState(on: displayID),
                  let current = MouseSpacesPanSupport.Room(state) else { return nil }
            span = MouseSpacesPanSupport.spaceSpan(spaces: state.ordered.count)
            room = current
            scale = span / (bounds.width + MouseSpacesPanSupport.spaceGap) * MouseSpacesPanSupport.spacesFollow
        case .vertical:
            guard bounds.height > 0 else { return nil }
            span = 1
            room = .init(previous: 1, next: 1)
            scale = MouseSpacesPanSupport.missionFollow / bounds.height
        }
        motion = axis == .horizontal ? .horizontal : .vertical
        self.displayID = displayID
        self.up = up
        self.down = down
        // A pan that starts while the last one still settles takes that very
        // swipe over, so a hand can catch a moving Space and turn it back.
        pan = .init(axis: axis, span: span, room: room, carried: DockSwipeSettle.take(motion: motion))
    }

    deinit { end(animated: false) }

    /// Hand travel in points, +x right and +y down. Spaces follow the hand
    /// (right brings the previous Space); up and down open what each was set to.
    func push(dx: Double, dy: Double) {
        let progress: Double
        if motion == .horizontal {
            progress = dx * scale
        } else {
            let before = MouseSpacesGestureSupport.overviewProgress(handUp: handUp, up: up, down: down)
            handUp -= dy * scale
            progress = MouseSpacesGestureSupport.overviewProgress(handUp: handUp, up: up, down: down) - before
        }
        let displayID = displayID
        let frames = pan.push(progress, now: ProcessInfo.processInfo.systemUptime) {
            Self.spaceState(on: displayID)
        }
        frames.forEach { DockSwipe.post($0, motion: motion) }
    }

    /// Lets go: settles on the nearest Space or returns. Safe to call twice.
    func end(animated: Bool) {
        let displayID = displayID
        let (frames, ending) = pan.finish(animated: animated, now: ProcessInfo.processInfo.systemUptime) {
            Self.spaceState(on: displayID)
        }
        frames.forEach { DockSwipe.post($0, motion: motion) }
        switch ending {
        case .none: break
        case .post(let frame): DockSwipe.post(frame, motion: motion)
        case .settle(let from, let release): DockSwipeSettle.start(motion: motion, from: from, release: release)
        }
    }

    /// The display under the pointer. Mirrored displays are ambiguous and
    /// answer nil rather than a guess.
    private static func pointerDisplay() -> CGDirectDisplayID? {
        guard let point = CGEvent(source: nil)?.location else { return nil }
        var displays = [CGDirectDisplayID](repeating: 0, count: 2)
        var count: UInt32 = 0
        guard CGGetDisplaysWithPoint(point, 2, &displays, &count) == .success,
              count == 1, displays[0] != 0 else { return nil }
        return displays[0]
    }

    /// The Spaces of one display. With separate Spaces off the window server
    /// reports a single record for every display.
    private static func spaceState(on displayID: CGDirectDisplayID) -> MouseSpacesPanSupport.SpaceState? {
        guard let topology = SpaceWindowBridge.topology() else { return nil }
        let display = topology.displays.first { $0.displayID == displayID }
            ?? (topology.displays.count == 1 ? topology.displays.first : nil)
        guard let display, let current = display.currentSpace else { return nil }
        return .init(current: current, ordered: display.spaces)
    }
}

/// The glide after a release that is slower than the Dock's own, driven on
/// its own thread at the pace a trackpad swipe keeps.
private final class DockSwipeSettle {
    private static let slotLock = NSLock()
    private static var current: DockSwipeSettle?

    private let lock = NSLock()
    private var aborted = false
    private var finished = false
    private var progress: Double
    private let motion: DockSwipe.Motion
    private let release: MouseSpacesPanSupport.Release

    private init(motion: DockSwipe.Motion, from: Double, release: MouseSpacesPanSupport.Release) {
        self.motion = motion
        self.release = release
        progress = from
    }

    static func start(motion: DockSwipe.Motion, from: Double, release: MouseSpacesPanSupport.Release) {
        let settle = DockSwipeSettle(motion: motion, from: from, release: release)
        slotLock.withLock { current = settle }
        let thread = Thread { settle.run(from: from) }
        thread.name = "Vorssaint Dock Swipe Settle"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Stops the settle in flight. A pan on the same axis gets the progress of
    /// the swipe it leaves open; on the other axis that swipe ends where it
    /// was going.
    static func take(motion: DockSwipe.Motion) -> Double? {
        guard let settle = slotLock.withLock({ () -> DockSwipeSettle? in
            defer { current = nil }
            return current
        }) else { return nil }
        // Frames are posted under the lock, so none follows once aborted.
        let open: Double? = settle.lock.withLock {
            guard !settle.finished else { return nil }
            settle.aborted = true
            return settle.progress
        }
        guard let open else { return nil }
        if settle.motion == motion { return open }
        DockSwipe.post(.init(phase: settle.release.phase, progress: settle.release.target, velocity: 0),
                       motion: settle.motion)
        return nil
    }

    private func run(from: Double) {
        let started = ProcessInfo.processInfo.systemUptime
        while true {
            let done: Bool = lock.withLock {
                guard !aborted else { return true }
                let t = (ProcessInfo.processInfo.systemUptime - started) / release.settle
                if t >= 1 {
                    DockSwipe.post(.init(phase: release.phase, progress: release.target, velocity: 0),
                                   motion: motion)
                    finished = true
                    return true
                }
                progress = MouseSpacesPanSupport.settleProgress(from: from, to: release.target, t: t)
                DockSwipe.post(.init(phase: .changed, progress: progress, velocity: 0), motion: motion)
                return false
            }
            if done { break }
            Thread.sleep(forTimeInterval: MouseSpacesPanSupport.settleFrame)
        }
        Self.slotLock.withLock { if Self.current === self { Self.current = nil } }
    }
}
