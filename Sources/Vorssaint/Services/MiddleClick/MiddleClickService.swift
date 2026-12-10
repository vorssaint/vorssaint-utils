// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import IOKit

/// Middle-click emulation for trackpads: a three-finger PHYSICAL click (four
/// while macOS three-finger drag owns three fingers) becomes a middle click
/// (mouse wheel click), and an opt-in tap mode fires
/// it from a light three or four finger tap (issue #161). By default taps,
/// swipes and resting fingers never click. Contact data comes from the
/// MultitouchSupport private framework (the only source; every middle-click
/// utility uses it), loaded via dlopen/dlsym so a macOS that changes it
/// degrades to the feature simply staying off. Requires Accessibility for
/// the event tap. The same tap recognizer also opens the radial menu from a
/// four-finger tap, and the same contact stream drives the trackpad edge
/// sliders (one finger sliding along the left or right edge changes brightness
/// or volume), so the service runs for any of the three features.
final class MiddleClickService: ObservableObject {
    static let shared = MiddleClickService()

    @Published private(set) var isRunning = false
    /// The system's own three-finger drag gesture (Accessibility) is enabled:
    /// it owns three-finger touches and synthesizes clicks from unpressed
    /// contact, so the press moves to four fingers and Settings shows why.
    @Published private(set) var systemDragGestureConflict = false
    /// Middle click started but MultitouchSupport gave it no touch device, so
    /// no contact can ever arrive. A pause or session switch clears it.
    @Published private(set) var touchDeviceMissing = false

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    /// Guards the tap port above and the press state below: the callback runs
    /// on the pointer thread while the main thread arms and tears the feature
    /// down.
    private let tapStateLock = NSLock()
    /// Guards the cached system gesture setting, read on the tap callback and
    /// written on the main thread.
    private let dragLock = NSLock()
    private var dragGestureRefreshScheduled = false
    /// Retains the MTDeviceRefs while listening; the framework hands out
    /// CF objects owned by this array.
    private var deviceList: CFArray?
    private var observers: [Any] = []
    private var hotplugPort: IONotificationPortRef?
    private var hotplugIterators: [io_iterator_t] = []
    /// Whether presses are turned into middle clicks. Off while the service
    /// runs only for the radial menu's tap. Guarded by `tapStateLock`.
    private var middleClickOn = false
    /// A physical primary or secondary press is currently being relayed as a
    /// middle button, so its drag and release must transform too.
    private var middleButtonHeld = false
    /// A duplicate native down was dropped; its drag and up must be dropped as
    /// well instead of leaking an orphan event or ending the real held click.
    private var suppressedButtonSequence = false
    /// The process that received the transformed down. A recovery up targets
    /// the same process even while this app is terminating.
    private var middleButtonTargetPID: pid_t?
    /// When the hold began; a hold without its release for far too long means
    /// the up was lost (tap briefly disabled), and the flag must not keep
    /// swallowing clicks forever.
    private var middleButtonHeldSince: TimeInterval = 0
    /// When the last transformed click finished, for the bounce guard.
    private var lastTransformEnd: TimeInterval?
    /// Cached three-finger drag system setting; re-read at most every 2 s,
    /// always on the main thread, never from the event path.
    private var dragGestureCache: (enabled: Bool, readAt: TimeInterval) = (false, -10)

    /// Contact state shared between the multitouch callback thread and the
    /// main thread; every access goes through `stateLock`.
    private let stateLock = NSLock()
    private var fingerCount = 0
    private var lastFrameUptime: TimeInterval = 0
    /// When the contact count last changed, for the press settle guard.
    private var fingerCountSince: TimeInterval = 0

    // Tap-to-middle-click (issue #161), all under `stateLock`. A candidate
    // starts when the chosen finger count lands, collects movement, and is
    // judged when every finger lifts.
    private var tapFingers = 0
    private var radialMenuTapFingers = 0
    /// The finger count the current candidate started with: the larger count
    /// takes over when both taps are on and a fourth finger lands.
    private var tapCandidateFingers = 0
    private var tapDragConflict = false
    private var tapStartUptime: TimeInterval?
    private var tapStartPosition: (x: Float, y: Float)?
    private var tapStartSpread: Float?
    private var tapMaxMovement: Float = 0
    private var tapMaxSpreadChange: Float = 0
    private var tapExceededCount = false
    private var tapSawButton = false
    private var tapPositionUnavailable = false

    // Trackpad edge sliders, all under `stateLock`.
    private var edgeSlidersOn = false
    /// One engine per trackpad, so two pads never feed the same slide.
    private var edgeRouter = TrackpadEdgeSliderRouter()
    /// Steps and ticks queued for the main thread are dropped once the
    /// feature is turned off, reconfigured or stopped.
    private var edgeGate = TrackpadEdgeSliderDeliveryGate()
    /// Where the pointer sat when the slide committed, put back on every
    /// frame of the slide so it never drags the pointer along.
    private var edgePointerAnchor: CGPoint?
    /// Each trackpad's haptic actuator, opened on its first tick and closed
    /// with the devices. Touched only on the main thread.
    private var edgeActuators: [UInt: AnyObject] = [:]

    private init() {
        // Multitouch callbacks and the filter tap belong only to the login
        // session on screen. A switched-away process must own neither.
        SessionActivity.shared.onChange { [weak self] _ in
            self?.syncWithPreferences()
        }
    }

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let enabled = AppFeature.middleClick.isAvailable
            && defaults.bool(forKey: DefaultsKey.middleClickEnabled)
        let tap = enabled ? Defaults.sanitizedMiddleClickTapFingers(
            defaults.integer(forKey: DefaultsKey.middleClickTapFingers)) : 0
        let radialMenuTap = MiddleClickSupport.radialMenuTapFingers(
            radialMenuWantsTap: AppFeature.radialMenu.isAvailable
                && defaults.bool(forKey: DefaultsKey.radialMenuEnabled)
                && RadialMenuSupport.decodeProfiles(defaults.data(forKey: DefaultsKey.radialMenuProfiles),
                                                    defaults: defaults).contains(where: \.trackpadTap),
            middleClickTapFingers: tap)
        let edgeSliders = AppFeature.trackpadEdgeSliders.isAvailable
            && defaults.bool(forKey: DefaultsKey.trackpadEdgeSlidersEnabled)
        tapStateLock.withLock { middleClickOn = enabled }
        stateLock.lock()
        tapFingers = tap
        radialMenuTapFingers = radialMenuTap
        edgeSlidersOn = edgeSliders
        edgeRouter.config = TrackpadEdgeSliderConfig(defaults: defaults)
        resetEdgeSlidersLocked()
        resetTapCandidateLocked()
        stateLock.unlock()
        refreshDragGestureConflict()
        if SessionActivitySupport.tapShouldRun(
            featureWanted: enabled || radialMenuTap > 0 || edgeSliders,
            accessibilityGranted: AXIsProcessTrusted(),
            sessionIsActive: SessionActivity.shared.isActive
        ) {
            start()
        } else {
            stop()
        }
    }

    /// Re-reads the conflicting system gesture; Settings calls this when the
    /// Mouse tab appears so the warning reflects reality.
    func refreshDragGestureConflict() {
        let enabled = Self.systemThreeFingerDragEnabled()
        dragLock.lock()
        dragGestureCache = (enabled, ProcessInfo.processInfo.systemUptime)
        dragGestureRefreshScheduled = false
        dragLock.unlock()
        if systemDragGestureConflict != enabled {
            systemDragGestureConflict = enabled
        }
        stateLock.lock()
        tapDragConflict = enabled
        stateLock.unlock()
    }

    /// Answers from the cache: reading a system preference and publishing the
    /// conflict belong on the main thread, never in the path of a click. A
    /// stale answer refreshes behind the press and applies to the next one.
    private func dragGestureEnabled(now: TimeInterval) -> Bool {
        dragLock.lock()
        let cache = dragGestureCache
        let needsRefresh = now - cache.readAt > 2 && !dragGestureRefreshScheduled
        if needsRefresh { dragGestureRefreshScheduled = true }
        dragLock.unlock()
        if needsRefresh {
            DispatchQueue.main.async { [weak self] in self?.refreshDragGestureConflict() }
        }
        return cache.enabled
    }

    private static func systemThreeFingerDragEnabled() -> Bool {
        boolPreference("TrackpadThreeFingerDrag", domain: "com.apple.AppleMultitouchTrackpad")
            || boolPreference("TrackpadThreeFingerDrag",
                              domain: "com.apple.driver.AppleBluetoothMultitouch.trackpad")
    }

    private static func boolPreference(_ key: String, domain: String) -> Bool {
        guard let value = CFPreferencesCopyAppValue(key as CFString, domain as CFString) else {
            return false
        }
        return (value as? NSNumber)?.boolValue ?? false
    }

    /// Force-stops everything regardless of the preference. Used by Cleaning
    /// Mode (wiping the trackpad is nothing but stray contacts) and before
    /// the app resets its own permissions.
    func suspend() { stop() }

    // MARK: - Lifecycle

    private func start() {
        guard tapStateLock.withLock({ tap }) == nil else { return }
        guard Multitouch.available else {
            touchDeviceMissing = true
            return
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
                | CGEventMask(1 << CGEventType.leftMouseUp.rawValue)
                | CGEventMask(1 << CGEventType.leftMouseDragged.rawValue)
                | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
                | CGEventMask(1 << CGEventType.rightMouseUp.rawValue)
                | CGEventMask(1 << CGEventType.rightMouseDragged.rawValue),
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let service = Unmanaged<MiddleClickService>.fromOpaque(userInfo).takeUnretainedValue()
                return service.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        tapStateLock.withLock {
            self.tap = tap
            runLoopSource = source
        }
        if let source {
            PointerTapRunLoop.add(source)
        }
        CGEvent.tapEnable(tap: tap, enable: true)

        startMultitouch()
        installObservers()
        isRunning = true
    }

    private func stop() {
        // Close a transformed press while this process and its event tap are
        // still alive, before tearing down either source.
        releaseHeldMiddleButton()
        let (port, source) = tapStateLock.withLock { () -> (CFMachPort?, CFRunLoopSource?) in
            let current = (tap, runLoopSource)
            tap = nil
            runLoopSource = nil
            return current
        }
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
        }
        if let source {
            PointerTapRunLoop.remove(source, invalidating: port)
        }
        stopMultitouch()
        removeObservers()
        tapStateLock.withLock {
            lastTransformEnd = nil
            suppressedButtonSequence = false
        }
        stateLock.lock()
        fingerCount = 0
        lastFrameUptime = 0
        fingerCountSince = 0
        resetEdgeSlidersLocked()
        resetTapCandidateLocked()
        stateLock.unlock()
        isRunning = false
        touchDeviceMissing = false
    }

    /// Trackpads come and go across sleep and Bluetooth: drop every contact
    /// registration and rebuild from the current device list.
    private func restartMultitouch() {
        guard tapStateLock.withLock({ tap }) != nil else { return }
        stopMultitouch()
        startMultitouch()
    }

    private func startMultitouch() {
        guard deviceList == nil else { return }
        guard let list = Multitouch.deviceList() else {
            touchDeviceMissing = true
            return
        }
        touchDeviceMissing = false
        deviceList = list
        for index in 0..<CFArrayGetCount(list) {
            guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
            Multitouch.register(UnsafeMutableRawPointer(mutating: device), middleClickContactCallback)
            Multitouch.start(UnsafeMutableRawPointer(mutating: device))
        }
    }

    private func stopMultitouch() {
        guard let list = deviceList else { return }
        // Contacts stop arriving, so an edge touch in progress can never end
        // by itself; the next one starts from an empty pad.
        stateLock.withLock { resetEdgeSlidersLocked() }
        closeEdgeActuators()
        for index in 0..<CFArrayGetCount(list) {
            guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
            Multitouch.stop(UnsafeMutableRawPointer(mutating: device))
            Multitouch.register(UnsafeMutableRawPointer(mutating: device), nil)
        }
        deviceList = nil
    }

    private func installObservers() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification,
                                            object: nil,
                                            queue: .main) { [weak self] _ in
            self?.restartMultitouch()
        })
        installHotplugObserver()
    }

    /// Rebuild on both arrivals and removals, so unplugging the last trackpad
    /// releases its contacts and shows the same warning as starting without one.
    /// If notification registration fails, the current trackpad still works.
    private func installHotplugObserver() {
        guard hotplugPort == nil else { return }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        let context = Unmanaged.passUnretained(self).toOpaque()
        var iterators: [io_iterator_t] = []
        for notification in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(
                port,
                notification,
                IOServiceMatching("AppleMultitouchDevice"),
                { context, iterator in
                    guard let context else { return }
                    while case let entry = IOIteratorNext(iterator), entry != 0 {
                        IOObjectRelease(entry)
                    }
                    let service = Unmanaged<MiddleClickService>.fromOpaque(context).takeUnretainedValue()
                    service.restartMultitouch()
                },
                context,
                &iterator
            )
            guard result == KERN_SUCCESS else {
                if iterator != 0 { IOObjectRelease(iterator) }
                for registered in iterators { IOObjectRelease(registered) }
                IONotificationPortDestroy(port)
                return
            }
            // Drain the existing devices or the notification never arms.
            while case let entry = IOIteratorNext(iterator), entry != 0 {
                IOObjectRelease(entry)
            }
            iterators.append(iterator)
        }
        hotplugPort = port
        hotplugIterators = iterators
    }

    private func removeObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers {
            center.removeObserver(observer)
        }
        observers = []
        for iterator in hotplugIterators { IOObjectRelease(iterator) }
        hotplugIterators.removeAll()
        if let hotplugPort {
            IONotificationPortDestroy(hotplugPort)
            self.hotplugPort = nil
        }
    }

    // MARK: - Contact frames (multitouch callback thread)

    fileprivate func contactFrame(device: UInt,
                                  fingerCount count: Int,
                                  touches: UnsafeMutableRawPointer?) {
        let now = ProcessInfo.processInfo.systemUptime
        var firedFingers: Int?
        stateLock.lock()
        if count != fingerCount { fingerCountSince = now }
        fingerCount = count
        lastFrameUptime = now
        if tapFingers > 0 || radialMenuTapFingers > 0 {
            // Touch geometry is read only while a tap option is on: with them
            // off (the default) the per-frame cost stays what it always was.
            let geometry = Multitouch.touchGeometry(touches: touches, count: count)
            firedFingers = trackTapLocked(count: count, geometry: geometry, now: now)
        }
        let radialMenuFingers = radialMenuTapFingers
        var edgeOutput = TrackpadEdgeSliderOutput.idle
        var pointerAnchor: CGPoint?
        let edgeTicket = edgeGate.ticket
        if edgeSlidersOn {
            // One finger is all a slide needs, so that is the only position read.
            let position = count == 1
                ? Multitouch.touchGeometry(touches: touches, count: 1)?.center
                : nil
            edgeOutput = edgeRouter.update(device: device,
                                           fingerCount: count,
                                           position: position,
                                           typedRecently: Self.typedRecently())
            if edgeOutput.holdsPointer {
                if edgePointerAnchor == nil { edgePointerAnchor = CGEvent(source: nil)?.location }
                pointerAnchor = edgePointerAnchor
            } else {
                edgePointerAnchor = nil
            }
        }
        stateLock.unlock()
        if let firedFingers {
            if firedFingers == radialMenuFingers {
                DispatchQueue.main.async { RadialMenuService.shared.toggleFromTrackpad() }
            } else {
                postMiddleTap()
            }
        }
        if let pointerAnchor {
            CGWarpMouseCursorPosition(pointerAnchor)
        }
        if let target = edgeOutput.target, edgeOutput.steps != 0 {
            postEdgeSliderSteps(target: target, steps: edgeOutput.steps, ticket: edgeTicket)
        }
        if edgeOutput.haptic {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.edgeSliderDeliveryAdmits(edgeTicket) else { return }
                self.tickEdgeSlider(on: device)
            }
        }
    }

    /// A light tick on the trackpad the finger is on. AppKit's haptic
    /// performer is ignored while another app is frontmost, which is always
    /// the case for a slide, so the tick goes to the device's own actuator.
    /// AppKit is the fallback for a macOS without the actuator symbols.
    /// Runs on the main thread, after the delivery ticket was checked, so the
    /// device is still in the retained list.
    private func tickEdgeSlider(on device: UInt) {
        dispatchPrecondition(condition: .onQueue(.main))
        if edgeActuators[device] == nil,
           let pointer = UnsafeMutableRawPointer(bitPattern: device),
           let actuator = Multitouch.openActuator(for: pointer) {
            edgeActuators[device] = actuator
        }
        if let actuator = edgeActuators[device], Multitouch.actuate(actuator) { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    /// Queued behind any tick already waiting, and ahead of the first tick
    /// after a restart, since both run on the main queue.
    private func closeEdgeActuators() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.edgeActuators.values.forEach(Multitouch.closeActuator)
            self.edgeActuators.removeAll()
        }
    }

    /// Typing right before a touch means the contact is a palm or a resting
    /// hand, not a deliberate slide.
    private static func typedRecently() -> Bool {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
            < MiddleClickSupport.tapKeyboardIdle
    }

    private func resetEdgeSlidersLocked() {
        edgeRouter.reset()
        edgeGate.invalidate()
        edgePointerAnchor = nil
    }

    /// Whether work queued under `ticket` may still change a level: the
    /// feature is on and nothing reset it since.
    private func edgeSliderDeliveryAdmits(_ ticket: UInt64) -> Bool {
        stateLock.withLock { edgeGate.admits(ticket, enabled: edgeSlidersOn) }
    }

    /// Sends the same system-defined key events the keyboard's volume and
    /// brightness keys do, so macOS applies the change, shows its own indicator
    /// and treats each external display the way it already does. Option and Shift
    /// make each press a quarter step; the marker keeps the precise volume
    /// feature from handling its own neighbour's events twice.
    private func postEdgeSliderSteps(target: TrackpadEdgeSliderTarget, steps: Int, ticket: UInt64) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.edgeSliderDeliveryAdmits(ticket),
                  self.tapStateLock.withLock({ self.tap }) != nil else { return }
            let code = TrackpadEdgeSliderSupport.keyCode(for: target, raising: steps > 0)
            for _ in 0..<abs(steps) {
                for event in PreciseVolumeKeyEvents.fineStep(code) {
                    event.post(tap: .cghidEventTap)
                }
            }
        }
    }

    /// The tap candidate's life, under `stateLock`: born when the chosen
    /// finger count lands, cancelled by extra fingers, movement (a swipe), a
    /// physical click or unreadable positions, judged when the pad empties.
    /// Returns the finger count of a finished touch that should fire.
    private func trackTapLocked(count: Int,
                                geometry: (center: (x: Float, y: Float), spread: Float)?,
                                now: TimeInterval) -> Int? {
        if count == 0 {
            defer { resetTapCandidateLocked() }
            guard let startedAt = tapStartUptime else { return nil }
            let secondsSinceLastKeyDown = CGEventSource.secondsSinceLastEventType(
                .combinedSessionState,
                eventType: .keyDown
            )
            let fires = MiddleClickSupport.tapShouldFire(duration: now - startedAt,
                                                         maxMovement: tapMaxMovement,
                                                         maxSpreadChange: tapMaxSpreadChange,
                                                         exceededFingerCount: tapExceededCount,
                                                         buttonPressedDuring: tapSawButton,
                                                         positionUnavailable: tapPositionUnavailable,
                                                         systemDragGestureEnabled: tapDragConflict,
                                                         tapFingers: tapCandidateFingers,
                                                         secondsSinceLastKeyDown: secondsSinceLastKeyDown)
            return fires ? tapCandidateFingers : nil
        }
        if count > max(tapFingers, radialMenuTapFingers) {
            tapExceededCount = true
            return nil
        }
        if count == tapFingers || count == radialMenuTapFingers {
            if tapStartUptime == nil || count > tapCandidateFingers {
                guard !tapExceededCount else { return nil }
                tapCandidateFingers = count
                tapStartUptime = now
                tapStartPosition = geometry?.center
                tapStartSpread = geometry?.spread
                tapMaxMovement = 0
                tapMaxSpreadChange = 0
                tapSawButton = false
                tapPositionUnavailable = geometry == nil
            } else if count < tapCandidateFingers {
                // A finger lifting from a larger tap leaves the candidate alone.
            } else if let start = tapStartPosition, let geometry {
                tapMaxMovement = max(tapMaxMovement,
                                     max(abs(geometry.center.x - start.x),
                                         abs(geometry.center.y - start.y)))
                if let startSpread = tapStartSpread {
                    tapMaxSpreadChange = max(tapMaxSpreadChange,
                                             abs(geometry.spread - startSpread))
                }
            } else if geometry == nil {
                tapPositionUnavailable = true
            }
        }
        // Counts between 1 and tapFingers - 1 are fingers landing or lifting
        // mid-touch; the candidate stays as it is until the pad empties.
        return nil
    }

    private func resetTapCandidateLocked() {
        tapCandidateFingers = 0
        tapStartUptime = nil
        tapStartPosition = nil
        tapStartSpread = nil
        tapMaxMovement = 0
        tapMaxSpreadChange = 0
        tapExceededCount = false
        tapSawButton = false
        tapPositionUnavailable = false
    }

    /// A judged tap becomes a full middle click at the current pointer. Runs
    /// on the main thread, away from the tap callback; also arms the bounce
    /// guard so a system-synthesized click right behind the tap is not
    /// transformed into a second one.
    private func postMiddleTap() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.tapStateLock.withLock({ self.tap }) != nil else { return }
            let position = CGEvent(source: nil)?.location ?? .zero
            // Nothing is synthesized over an app on the exception list.
            guard !MouseAppExceptions.shared.excludesPointerTarget(.middleClick, at: position) else { return }
            let source = CGEventSource(stateID: .hidSystemState)
            guard let down = CGEvent(mouseEventSource: source,
                                     mouseType: .otherMouseDown,
                                     mouseCursorPosition: position,
                                     mouseButton: .center),
                  let up = CGEvent(mouseEventSource: source,
                                   mouseType: .otherMouseUp,
                                   mouseCursorPosition: position,
                                   mouseButton: .center) else { return }
            down.setIntegerValueField(.mouseEventClickState, value: 1)
            up.setIntegerValueField(.mouseEventClickState, value: 1)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            self.tapStateLock.withLock {
                self.lastTransformEnd = ProcessInfo.processInfo.systemUptime
            }
        }
    }

    // MARK: - Event tap (pointer thread)

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            releaseHeldMiddleButton()
            let enabled = AppFeature.middleClick.isAvailable
                && UserDefaults.standard.bool(forKey: DefaultsKey.middleClickEnabled)
                || stateLock.withLock { radialMenuTapFingers > 0 || edgeSlidersOn }
            let shouldRearm = SessionActivitySupport.tapShouldRun(
                featureWanted: enabled,
                accessibilityGranted: AXIsProcessTrusted(),
                sessionIsActive: SessionActivity.shared.isActive
            )
            // stop() lets go of the port before it switches the tap off, and
            // that switch-off arrives here as well. A suspension has to
            // outlast it, so only a tap still held is recovered.
            let port = tapStateLock.withLock { tap }
            switch SessionActivitySupport.disabledTapRecovery(tapHeld: port != nil,
                                                              tapShouldRun: shouldRearm) {
            case .rearm:
                if let port { CGEvent.tapEnable(tap: port, enable: true) }
            case .tearDown:
                // The matching middle-up was sent above. Tear the disabled tap
                // down after its callback returns instead of resurrecting it.
                DispatchQueue.main.async { [weak self] in
                    self?.stop()
                    self?.syncWithPreferences()
                }
            case .leaveStopped:
                break
            }
            return Unmanaged.passUnretained(event)
        }

        let now = ProcessInfo.processInfo.systemUptime
        switch type {
        case .leftMouseDown, .rightMouseDown:
            stateLock.lock()
            if tapStartUptime != nil { tapSawButton = true }
            // A press on the edge is a click, not the start of a slide.
            edgeRouter.cancel()
            stateLock.unlock()
            tapStateLock.lock()
            guard middleClickOn else {
                tapStateLock.unlock()
                return Unmanaged.passUnretained(event)
            }
            if suppressedButtonSequence {
                tapStateLock.unlock()
                return nil
            }
            var releaseLostHold = false
            if middleButtonHeld {
                // A lost release must not swallow the user's clicks forever.
                if now - middleButtonHeldSince > 10 {
                    releaseLostHold = true
                } else {
                    // Duplicate synthesized press while the middle button is
                    // already being relayed: drop its whole sequence without
                    // ending the real held click.
                    suppressedButtonSequence = true
                    tapStateLock.unlock()
                    return nil
                }
            }
            tapStateLock.unlock()
            // The release posts an event and waits for it, so it happens with
            // no lock held. It also ends a transform, which the bounce guard
            // below reads back afterwards, exactly as it did inline.
            if releaseLostHold { releaseHeldMiddleButton() }
            // An app on the exception list keeps the plain native click, so a
            // three-finger click means to it what it always meant (issue #358).
            if MouseAppExceptions.shared.excludesPointerTarget(.middleClick, at: event.location) {
                return Unmanaged.passUnretained(event)
            }
            stateLock.lock()
            let count = fingerCount
            let age = now - lastFrameUptime
            let settledFor = now - fingerCountSince
            stateLock.unlock()
            let sinceLastTransformEnd = tapStateLock.withLock { lastTransformEnd }
            let action = MiddleClickSupport.actionForClick(
                fingerCount: count,
                frameAge: age,
                settledFor: settledFor,
                sinceLastTransformEnd: sinceLastTransformEnd.map { now - $0 },
                systemDragGestureEnabled: dragGestureEnabled(now: now)
            )
            switch action {
            case .passThrough:
                return Unmanaged.passUnretained(event)
            case .swallow:
                tapStateLock.withLock { suppressedButtonSequence = true }
                return nil
            case .transform:
                let targetPID = event.getIntegerValueField(.eventTargetUnixProcessID)
                tapStateLock.withLock {
                    middleButtonHeld = true
                    middleButtonHeldSince = now
                    middleButtonTargetPID = targetPID > 0 ? pid_t(targetPID) : nil
                }
                return Unmanaged.passUnretained(asMiddle(event, type: .otherMouseDown))
            }
        case .leftMouseDragged, .rightMouseDragged:
            let (held, suppressed) = tapStateLock.withLock {
                (middleButtonHeld, suppressedButtonSequence)
            }
            if held {
                return Unmanaged.passUnretained(asMiddle(event, type: .otherMouseDragged))
            }
            return suppressed ? nil : Unmanaged.passUnretained(event)
        case .leftMouseUp, .rightMouseUp:
            tapStateLock.lock()
            if suppressedButtonSequence {
                suppressedButtonSequence = false
                tapStateLock.unlock()
                return nil
            }
            guard middleButtonHeld else {
                tapStateLock.unlock()
                return Unmanaged.passUnretained(event)
            }
            middleButtonHeld = false
            middleButtonTargetPID = nil
            lastTransformEnd = now
            tapStateLock.unlock()
            return Unmanaged.passUnretained(asMiddle(event, type: .otherMouseUp))
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    /// A transformed down must always get its matching middle-button up, even
    /// when the native release was lost or the event tap is being torn down.
    private func releaseHeldMiddleButton() {
        tapStateLock.lock()
        suppressedButtonSequence = false
        guard middleButtonHeld else {
            tapStateLock.unlock()
            return
        }
        middleButtonHeld = false
        let targetPID = middleButtonTargetPID
        middleButtonTargetPID = nil
        tapStateLock.unlock()
        let position = CGEvent(source: nil)?.location ?? .zero
        let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState),
                            mouseType: .otherMouseUp,
                            mouseCursorPosition: position,
                            mouseButton: .center)
        if let targetPID {
            event?.postToPid(targetPID)
        } else {
            event?.post(tap: .cghidEventTap)
        }
        // CGEvent posting is asynchronous. During app termination, keep this
        // process alive just long enough for WindowServer to deliver the up.
        Thread.sleep(forTimeInterval: 0.02)
        tapStateLock.withLock { lastTransformEnd = ProcessInfo.processInfo.systemUptime }
    }

    /// Rewrites the event in place: same position, timestamp and modifiers,
    /// but a middle-button event instead of its native button.
    private func asMiddle(_ event: CGEvent, type: CGEventType) -> CGEvent {
        event.type = type
        event.setIntegerValueField(.mouseEventButtonNumber, value: 2)
        return event
    }
}

// MARK: - MultitouchSupport bridge

/// The raw contact callback: (device, touches, count, timestamp, frame).
/// The finger count always feeds the press path; the touch records are read
/// (two floats per touch, range-checked) only while the opt-in tap mode is
/// on — see Multitouch.touchGeometry for the layout contract.
private func middleClickContactCallback(_ device: UnsafeMutableRawPointer?,
                                        _ touches: UnsafeMutableRawPointer?,
                                        _ count: Int32,
                                        _ timestamp: Double,
                                        _ frame: Int32) -> Int32 {
    MiddleClickService.shared.contactFrame(device: UInt(bitPattern: device),
                                           fingerCount: Int(count), touches: touches)
    return 0
}

/// dlopen/dlsym bridge to MultitouchSupport. Everything is optional: a macOS
/// build without the framework or its symbols makes `available` false and the
/// feature stays off instead of crashing.
private enum Multitouch {
    typealias ContactCallback = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32
    ) -> Int32
    private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias RegisterFn = @convention(c) (UnsafeMutableRawPointer, ContactCallback?) -> Void
    private typealias StartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
    private typealias StopFn = @convention(c) (UnsafeMutableRawPointer) -> Void

    private static let handle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
        RTLD_NOW
    )

    private static let createListFn: CreateListFn? = symbol("MTDeviceCreateList")
    private static let registerFn: RegisterFn? = symbol("MTRegisterContactFrameCallback")
    private static let startFn: StartFn? = symbol("MTDeviceStart")
    private static let stopFn: StopFn? = symbol("MTDeviceStop")

    // The trackpad's haptic motor, for the edge sliders' tick.
    private typealias DeviceIDFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias ActuatorCreateFn = @convention(c) (UInt64) -> Unmanaged<AnyObject>?
    private typealias ActuatorFn = @convention(c) (AnyObject) -> Int32
    private typealias ActuateFn = @convention(c) (AnyObject, Int32, UInt32, Float, Float) -> Int32
    private static let deviceIDFn: DeviceIDFn? = symbol("MTDeviceGetDeviceID")
    private static let actuatorCreateFn: ActuatorCreateFn? = symbol("MTActuatorCreateFromDeviceID")
    private static let actuatorOpenFn: ActuatorFn? = symbol("MTActuatorOpen")
    private static let actuatorCloseFn: ActuatorFn? = symbol("MTActuatorClose")
    private static let actuateFn: ActuateFn? = symbol("MTActuatorActuate")
    /// The lightest of the trackpad's built-in click waveforms.
    private static let lightTickWaveform: Int32 = 6

    static var available: Bool {
        createListFn != nil && registerFn != nil && startFn != nil && stopFn != nil
    }

    static func deviceList() -> CFArray? {
        guard let createListFn else { return nil }
        let list = createListFn()?.takeRetainedValue()
        guard let list, CFArrayGetCount(list) > 0 else { return nil }
        return list
    }

    static func register(_ device: UnsafeMutableRawPointer, _ callback: ContactCallback?) {
        registerFn?(device, callback)
    }

    static func start(_ device: UnsafeMutableRawPointer) {
        startFn?(device, 0)
    }

    static func stop(_ device: UnsafeMutableRawPointer) {
        stopFn?(device)
    }

    /// The device's actuator, opened; nil on a trackpad without one (no Force
    /// Touch) or a macOS without the symbols.
    static func openActuator(for device: UnsafeMutableRawPointer) -> AnyObject? {
        guard let deviceIDFn, let actuatorCreateFn, let actuatorOpenFn, actuateFn != nil else { return nil }
        var id: UInt64 = 0
        guard deviceIDFn(device, &id) == 0, id != 0,
              let actuator = actuatorCreateFn(id)?.takeRetainedValue(),
              actuatorOpenFn(actuator) == 0 else { return nil }
        return actuator
    }

    static func actuate(_ actuator: AnyObject) -> Bool {
        actuateFn?(actuator, lightTickWaveform, 0, 0, 0) == 0
    }

    static func closeActuator(_ actuator: AnyObject) {
        _ = actuatorCloseFn?(actuator)
    }

    /// The canonical touch record layout every multitouch utility relies on
    /// (96-byte stride; normalized position floats at offsets 32/36),
    /// unchanged for over a decade. Only those two floats are read, and any
    /// value outside the pad's normalized range means the layout moved: the
    /// frame reports no position and tap detection stands down for the touch
    /// instead of misfiring.
    private static let touchStride = 96
    private static let touchPositionXOffset = 32
    private static let touchPositionYOffset = 36

    /// Centroid plus spread (mean distance of the touches from the centroid):
    /// the spread is what separates a still tap from a pinch, whose centroid
    /// barely moves.
    static func touchGeometry(touches: UnsafeMutableRawPointer?,
                              count: Int) -> (center: (x: Float, y: Float), spread: Float)? {
        guard let touches, count > 0 else { return nil }
        var sumX: Float = 0
        var sumY: Float = 0
        for index in 0..<count {
            let base = touches.advanced(by: index * touchStride)
            let x = base.loadUnaligned(fromByteOffset: touchPositionXOffset, as: Float.self)
            let y = base.loadUnaligned(fromByteOffset: touchPositionYOffset, as: Float.self)
            guard x.isFinite, y.isFinite,
                  x >= -0.2, x <= 1.2, y >= -0.2, y <= 1.2 else { return nil }
            sumX += x
            sumY += y
        }
        let centerX = sumX / Float(count)
        let centerY = sumY / Float(count)
        var spread: Float = 0
        for index in 0..<count {
            let base = touches.advanced(by: index * touchStride)
            let x = base.loadUnaligned(fromByteOffset: touchPositionXOffset, as: Float.self)
            let y = base.loadUnaligned(fromByteOffset: touchPositionYOffset, as: Float.self)
            let dx = x - centerX
            let dy = y - centerY
            spread += (dx * dx + dy * dy).squareRoot()
        }
        spread /= Float(count)
        return ((centerX, centerY), spread)
    }

    private static func symbol<T>(_ name: String) -> T? {
        guard let handle, let raw = dlsym(handle, name) else { return nil }
        return unsafeBitCast(raw, to: T.self)
    }
}
