// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation

private typealias EdgeSnapGeometry = WindowEdgeSnapSupport

/// The production pointer callback, tracking, lookup, target and release bodies
/// are extracted on every test build, and so is the move gesture's callback with
/// its arming and promotion, which hands a modifier move over to the tracking. Scheduling, window server snapshots, AX,
/// screens, preferences, the preview and the final snap placement are replaced.
/// Drag restoration, its frame matching and its release completion run their
/// production bodies against controlled AX reads and writes, and
/// every AX call is counted by where it is asked: on the lookup queue, or on the
/// main run loop that also serves the event taps. Events are passed directly,
/// never posted, and timers run on the test's clock.
enum WindowEdgeSnapRuntimeTests {
    static var accessibilityGranted = true
    static var canBePlaced = true
    static var currentFrame = initialFrame
    static var windowExists = true
    static var buttonDown = false
    static var onLookupQueue = false
    static var lookupQueueAX = 0
    static var mainAXWhileHeld = 0
    static var mainAXAfterRelease = 0
    static var mainLookupsAfterRelease = 0
    static var serverFrameReads = 0
    /// Seconds since the test began, on which events are stamped and timers
    /// come due. Only a test or a timer moves it.
    static var clock: TimeInterval = 0
    /// The real uptime when the test began. An event timestamp is read in
    /// nanoseconds or in machine ticks by whichever lands nearer the real
    /// clock, so the test's events are stamped close to it.
    static var clockStart: TimeInterval = 0
    /// Off for a test about events posted with no timestamp.
    static var stampsEvents = true
    /// The saved placements of the drop areas, read only under their own key.
    static var zoneActions: String?
    /// Whether the window's app is on the ignored list.
    static var appIgnored = false
    /// Whether the window's server ID can be read from its Accessibility element.
    static var windowIDReadable = true
    static var reserveStageManager = false
    static var restoreEnabled = false
    static var edgeSnappingEnabled = true
    static var customZoneStorage: String?
    enum ResizeResponse { case accept, refuse, clamp(CGSize), delayed }
    static var resizeResponse = ResizeResponse.accept
    static var pendingSize: CGSize?
    static var sizeWrites: [CGSize] = []
    static var positionWrites: [CGPoint] = []
    static var enhancedInterfaceEnabled = false
    static var suspensionResumes = 0
    static var frameReadable = true
    static var positionAccepted = true
    /// A real timer fires at or after its deadline, here a millisecond after,
    /// so a look set for exactly the rest of a pause finds it complete.
    static let timerLatency: TimeInterval = 0.001
    static let initialFrame = CGRect(x: 100, y: 100, width: 800, height: 500)
    static let pressPoint = CGPoint(x: 200, y: 200)
    static let edgePoint = CGPoint(x: 1439, y: 200)
    static let windowID: CGWindowID = 7
    static let processID: pid_t = 1001
    static let launch = Date(timeIntervalSince1970: 100)
    static var processGeneration = 1
    static var windowGeneration = 1
    /// The process start time the window key records. It is fixed instead of
    /// looked up: pid 1001 need not exist on the runner, and substituting zero
    /// for a missing process never matches the missing start time the drag
    /// check reads. A test sets it to nil for a key made while the lookup failed.
    static var processStart: TimeInterval? = 100
    /// The process start time the extracted drag check reads now. It stands in
    /// for the kernel lookup so the fixture's identity never depends on which
    /// processes the runner happens to have.
    static var readProcessStart: TimeInterval? = 100
    static func readProcessStartTime(of pid: pid_t) -> TimeInterval? { readProcessStart }

    enum SessionActivity {
        final class State { var isActive = true }
        static let shared = State()
    }
    enum AppFeature {
        struct Feature { var isAvailable = true }
        static var windowLayout = Feature()
    }
    enum UserDefaults {
        final class Store {
            func bool(forKey key: String) -> Bool {
                switch key {
                case DefaultsKey.windowEdgeSnapEnabled: return edgeSnappingEnabled
                case DefaultsKey.windowEdgeSnapRestoreOnDrag: return restoreEnabled
                default: return false
                }
            }
            func string(forKey key: String) -> String? {
                if key == DefaultsKey.windowCustomZoneLayouts { return customZoneStorage }
                return key == DefaultsKey.windowEdgeSnapZoneActions ? zoneActions : nil
            }
        }
        static let standard = Store()
    }
    /// Deadlines on the test's clock.
    struct DispatchTime {
        let seconds: TimeInterval
        static func now() -> DispatchTime { DispatchTime(seconds: clock) }
        static func + (time: DispatchTime, delay: Double) -> DispatchTime {
            DispatchTime(seconds: time.seconds + delay)
        }
    }
    final class DispatchQueue {
        final class Jobs {
            var jobs: [() -> Void] = []
            var timers: [(due: TimeInterval, job: () -> Void)] = []
            func async(execute: @escaping () -> Void) { jobs.append(execute) }
            func asyncAfter(deadline: DispatchTime, execute: @escaping () -> Void) {
                timers.append((deadline.seconds, execute))
            }
            /// The queued jobs and every timer due by `limit`, in the order
            /// they come due, moving the clock on to each one.
            func run(until limit: TimeInterval) {
                while true {
                    if !jobs.isEmpty {
                        jobs.removeFirst()()
                        continue
                    }
                    guard let next = timers.indices.min(by: { timers[$0].due < timers[$1].due }),
                          timers[next].due + timerLatency <= limit else { return }
                    let timer = timers.remove(at: next)
                    clock = max(clock, timer.due + timerLatency)
                    timer.job()
                }
            }
            /// The queued jobs and the timers already due, with no time passing.
            func runDue() { run(until: clock) }
            /// Everything, timers included, as if the pointer then rested until
            /// nothing was left.
            func drain() { run(until: .infinity) }
        }
        static let main = Jobs()
        static let lookup = Jobs()
        init(label: String, qos: DispatchQoS) {}
        func async(execute: @escaping () -> Void) { Self.lookup.async(execute: execute) }
        /// The lookup queue's jobs, run the way the real queue runs them, off
        /// the main run loop.
        static func drainLookups() {
            onLookupQueue = true
            let pending = lookup.jobs
            lookup.jobs.removeAll()
            pending.forEach { $0() }
            onLookupQueue = false
        }
    }
    enum WindowEdgeSnapSupport {
        static var isSystemTilingEnabled = false
        static var optionTilingEnabled = true
        static func systemTilingEnabledForDrag(optionHeld: Bool) -> Bool {
            isSystemTilingEnabled || (optionHeld && optionTilingEnabled)
        }
        static var isSystemTopWindowOverviewDragEnabled = false
        static func needsSizeRestore(from snapped: CGSize, to restore: CGSize) -> Bool {
            EdgeSnapGeometry.needsSizeRestore(from: snapped, to: restore)
        }
        static func restoredFrame(snapped: CGRect, restoreSize: CGSize,
                                  pointerStart: CGPoint, pointerNow: CGPoint,
                                  screenFrame: CGRect?) -> CGRect {
            EdgeSnapGeometry.restoredFrame(snapped: snapped, restoreSize: restoreSize,
                                           pointerStart: pointerStart, pointerNow: pointerNow,
                                           screenFrame: screenFrame)
        }
        static func startsAtResizeHandle(_ point: CGPoint, frame: CGRect) -> Bool {
            EdgeSnapGeometry.startsAtResizeHandle(point, frame: frame)
        }
        static func classify(initialFrame: CGRect, currentFrame: CGRect,
                             pointerStart: CGPoint, pointerNow: CGPoint) -> WindowEdgeDragClassification {
            EdgeSnapGeometry.classify(initialFrame: initialFrame, currentFrame: currentFrame,
                                      pointerStart: pointerStart, pointerNow: pointerNow)
        }
        static func locationAvoidingSystemTopDrag(_ point: CGPoint, screenFrames: [CGRect],
                                                  enabledZones: Set<WindowEdgeSnapZone>) -> CGPoint {
            EdgeSnapGeometry.locationAvoidingSystemTopDrag(point, screenFrames: screenFrames,
                                                           enabledZones: enabledZones)
        }
        static func target(at point: CGPoint, screens: [WindowEdgeSnapScreen], velocity: CGVector,
                           enabledZones: Set<WindowEdgeSnapZone>,
                           layout: WindowEdgeSnapLayout) -> WindowEdgeSnapTarget? {
            EdgeSnapGeometry.target(at: point, screens: screens, velocity: velocity,
                                    enabledZones: enabledZones, layout: layout)
        }
    }
    /// The displays the real target lookup sees, in AppKit coordinates. The
    /// right edge of the first is a wall unless a test puts the second past
    /// it, which makes it a seam.
    final class NSScreen {
        let frame: CGRect
        let visibleFrame: CGRect
        var customZoneID: String { frame.minX == 0 ? "primary" : "beside" }
        var windowLayoutVisibleFrame: CGRect {
            WindowStageManagerSupport.adjustedFrame(
                visibleFrame: visibleFrame, screenFrame: frame, enabled: reserveStageManager,
                stageManagerEnabled: true, autoHide: false, dockPosition: nil,
                stripFrames: [CGRect(x: frame.minX + 8, y: frame.minY + 200, width: 120, height: 400)])
        }
        init(frame: CGRect, visibleFrame: CGRect) {
            self.frame = frame
            self.visibleFrame = visibleFrame
        }
        static let primary = NSScreen(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                      visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875))
        static let beside = NSScreen(frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                                     visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1055))
        static var screens = [primary]
    }
    enum WindowServerWindowHitTest {
        static func candidate(at point: CGPoint,
                              pidIsEligible: (pid_t) -> Bool) -> WindowServerWindowCandidate? {
            guard windowExists, currentFrame.contains(point), pidIsEligible(processID) else { return nil }
            return WindowServerWindowCandidate(pid: processID, windowID: windowID, frame: currentFrame)
        }
    }
    enum WindowServerSupport {
        static func frame(ofWindowID id: CGWindowID) -> CGRect? {
            serverFrameReads += 1
            return windowExists && id == windowID ? currentFrame : nil
        }
    }
    final class NSRunningApplication: NSObject {
        enum ActivationPolicy { case regular }
        let processIdentifier: pid_t
        let launchDate: Date? = launch
        let activationPolicy = ActivationPolicy.regular
        let bundleIdentifier: String? = "com.example.dragged"
        let executableURL: URL? = nil
        struct ActivationOptions: OptionSet { let rawValue: Int }
        func activate(options: ActivationOptions) -> Bool { true }
        var isTerminated: Bool { !windowExists }
        let generation = processGeneration
        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? NSRunningApplication else { return false }
            return processIdentifier == other.processIdentifier && generation == other.generation
        }
        override var hash: Int { generation }
        init(pid: pid_t) { processIdentifier = pid }
        convenience init?(processIdentifier: pid_t) {
            guard windowExists, processIdentifier == processID else { return nil }
            self.init(pid: processIdentifier)
        }
    }
    final class WindowLayoutIgnoredApps {
        static let shared = WindowLayoutIgnoredApps()
        func contains(bundleID: String?, executablePath: @autoclosure () -> String?) -> Bool {
            appIgnored && bundleID == "com.example.dragged"
        }
    }
    struct Window {
        let pid: pid_t
        let id: CGWindowID
        let generation = windowGeneration
    }
    typealias AXUIElement = Window
    enum AXError { case success }
    static func AXUIElementCreateApplication(_ pid: pid_t) -> Window { Window(pid: pid, id: 0) }
    static func AXUIElementSetMessagingTimeout(_ window: Window, _ timeout: Float) {}
    static func AXUIElementGetPid(_ window: Window, _ pid: inout pid_t) -> AXError {
        pid = window.pid
        return .success
    }
    enum AXWindowResolver {
        static func windowID(for window: Window) -> CGWindowID? {
            countAX()
            return windowIDReadable && window.generation == windowGeneration ? window.id : nil
        }
    }
    struct EnhancedUserInterfaceSuspension {
        static func suspend(forAppOf window: Window) -> EnhancedUserInterfaceSuspension? {
            guard enhancedInterfaceEnabled else { return nil }
            enhancedInterfaceEnabled = false
            return EnhancedUserInterfaceSuspension()
        }
        func resume() {
            enhancedInterfaceEnabled = true
            suspensionResumes += 1
        }
    }
    final class SettleTimer {
        var invalidated = false
        func invalidate() { invalidated = true }
    }
    static func AXUIElementPerformAction(_ window: Window, _ action: CFString) {}

    /// Every question to the window's app. Asked from the main run loop it
    /// holds the taps until that app answers.
    static func countAX() {
        if onLookupQueue {
            lookupQueueAX += 1
        } else if buttonDown {
            mainAXWhileHeld += 1
        } else {
            mainAXAfterRelease += 1
        }
    }

    class Fixture {
        static let syntheticEventMarker: Int64 = 0x564F5253
        static let ownProcessID: Int64 = 999
        var pointerTap: CFMachPort?
        var pointerTapDemand: WindowLayoutPointerDemand = .edgeSnap
        var edgeSnapPressOrigin: CGPoint?
        var edgeSnapPressCandidate: WindowServerWindowCandidate?
        var edgeSnapSequenceSuppressed = false
        var edgeSnapSystemDrag = WindowEdgeSnapSystemDrag.idle
        var edgeSnapOptionClaims: UInt64 = 0
        var edgeSnapResolveAttempts = 0
        var edgeSnapLastResolveAt: TimeInterval = 0
        var edgeSnapDrag: WindowEdgeSnapDrag?
        var edgeSnapSequenceGeneration = 0
        var edgeSnapResolving = false
        var edgeSnapLastPointer: CGPoint?
        var edgeSnapTrail = WindowEdgeSnapPointerTrail()
        var customZoneCache = WindowCustomZoneCache()
        var customZonesShiftDown = false
        var customZonesEnabled = false
        var edgeSnapFollowsMoveGesture = false
        var edgeSnapStillCheckGeneration = 0
        var edgeSnapStillCheckPending = false
        let edgeSnapResolveQueue = DispatchQueue(label: "test lookup", qos: .userInitiated)
        var activeGesture: WindowPointerGesture?
        var pendingGesture: PendingWindowGesture?
        var gestureAssistiveMode: EnhancedUserInterfaceSuspension?
        let moveGestureUpdateInterval: TimeInterval = 0
        let resizeGestureUpdateInterval: TimeInterval = 0
        let edgeSnapResolveAttemptLimit = 4
        var replayedClicks = 0
        let edgeSnapSampleInterval: TimeInterval = 0
        var enabledEdgeSnapZones = WindowEdgeSnapZone.allEnabled
        var previews = 0
        var previewShown = false
        var previewFrame: CGRect?
        var placementVisibleFrames: [CGRect] = []
        var placements: [WindowLayoutFrame] = []
        var placedActions: [WindowLayoutAction] = []
        let frameTolerance = WindowLayoutGeometry.frameTolerance
        var lastActions: [WindowLayoutWindowKey: WindowLayoutAction] = [:]
        var restoreFrames: [WindowLayoutWindowKey: WindowLayoutFrame] = [:]
        var settledFrames: [WindowLayoutWindowKey: WindowLayoutSettledFrame] = [:]
        var assistiveModeSuspensions: [CGWindowID: EnhancedUserInterfaceSuspension] = [:]
        var settleTimers: [CGWindowID: SettleTimer] = [:]

        func syncWithPreferences() {}
        var customOverlayShown = false
        var customHighlight: WindowCustomZoneTarget?
        var customPlacements: [WindowCustomZoneTarget] = []
        func syncCustomZoneOverlaysForDrag() {
            customOverlayShown = customZonesShiftDown && edgeSnapDrag?.isMoving == true
            if !customOverlayShown { customHighlight = nil }
        }
        func setCustomZoneHighlight(_ target: WindowCustomZoneTarget?) { customHighlight = target }
        func applyCustomZone(_ drag: WindowEdgeSnapDrag, target: WindowCustomZoneTarget) {
            customPlacements.append(target)
        }
        func edgeSnapQuartzScreenFrames() -> [CGRect] { [CGRect(x: 0, y: 0, width: 1440, height: 900)] }
        var menuBarScreenTopY: CGFloat { NSScreen.primary.frame.maxY }
        static var uptimeSeconds: TimeInterval { clockStart + clock }
        func showEdgeSnapPreview(frame: CGRect) {
            previewFrame = frame
            previews += 1
            previewShown = true
        }
        func hideEdgeSnapPreview(immediately: Bool) { previewShown = false }
        func onScreenWindowIDs() -> Set<CGWindowID>? { windowExists ? [windowID] : [] }
        func windowsAttribute(_ app: Window) -> [Window]? {
            countAX()
            if !onLookupQueue, !buttonDown { mainLookupsAfterRelease += 1 }
            return [Window(pid: processID, id: windowID)]
        }
        func target(from window: Window, app: NSRunningApplication,
                    onScreenWindowIDs: Set<CGWindowID>,
                    capability: WindowLayoutTargetCapability) -> WindowLayoutTarget? {
            countAX()
            guard windowExists, canBePlaced else { return nil }
            return WindowLayoutTarget(window: window,
                                      key: WindowLayoutWindowKey(processID: processID,
                                                                 processLaunchTime: readProcessStart,
                                                                 windowID: windowID, application: app,
                                                                 element: NSNumber(value: window.generation)),
                                      frame: WindowLayoutFrame(origin: currentFrame.origin, size: currentFrame.size))
        }
        func frame(of window: Window) -> WindowLayoutFrame? {
            countAX()
            guard frameReadable, windowExists else { return nil }
            return WindowLayoutFrame(origin: currentFrame.origin, size: currentFrame.size)
        }
        func setSize(_ size: CGSize, on window: Window) -> Bool {
            countAX()
            sizeWrites.append(size)
            switch resizeResponse {
            case .accept: currentFrame.size = size
            case .refuse: return false
            case .clamp(let minimum):
                currentFrame.size = CGSize(width: max(size.width, minimum.width),
                                           height: max(size.height, minimum.height))
            case .delayed: pendingSize = size
            }
            return true
        }
        func setPosition(_ origin: CGPoint, on window: Window) -> Bool {
            countAX()
            positionWrites.append(origin)
            guard positionAccepted else { return false }
            currentFrame.origin = origin
            return true
        }
        func canSetFrame(on window: Window) -> Bool {
            countAX()
            return canBePlaced
        }
        func pruneWindowState(keeping key: WindowLayoutWindowKey) {}
        func isTrackedButtonDown() -> Bool { false }
        func flushPending(proxy: CGEventTapProxy?, at point: CGPoint?) {
            guard pendingGesture != nil else { return }
            pendingGesture = nil
            replayedClicks += 1
        }
        func endGestureAssistiveMode() {}
        func gestureTarget(at point: CGPoint, requiresResize: Bool) -> WindowGestureTarget? {
            guard currentFrame.contains(point), let app = NSRunningApplication(processIdentifier: processID)
            else { return nil }
            return WindowGestureTarget(window: Window(pid: processID, id: windowID), app: app,
                                       frame: WindowLayoutFrame(origin: currentFrame.origin, size: currentFrame.size))
        }
        /// The app takes every frame the gesture writes at once.
        func enqueueGestureApply(_ gesture: WindowPointerGesture, pointer: CGPoint) {
            switch gesture.kind {
            case .move:
                currentFrame.origin = WindowGestureSupport.movedOrigin(from: gesture.originalFrame.origin,
                                                                       pointerStart: gesture.pointerStart,
                                                                       pointerNow: pointer)
            case .resize(let edges):
                currentFrame = WindowGestureSupport.resizedFrame(from: gesture.originalFrame,
                                                                 pointerStart: gesture.pointerStart,
                                                                 pointerNow: pointer, edges: edges)
            }
        }
        @discardableResult
        func applyPlacement(_ action: WindowLayoutAction, to target: WindowLayoutTarget,
                            visibleFrame: CGRect, historyFrame: WindowLayoutFrame,
                            cyclesRepeatedAction: Bool) -> Bool {
            placements.append(historyFrame)
            placementVisibleFrames.append(visibleFrame)
            placedActions.append(action)
            return true
        }
    }

    private static func reset() {
        serverFrameReads = 0
        accessibilityGranted = true
        canBePlaced = true
        currentFrame = initialFrame
        windowExists = true
        buttonDown = false
        onLookupQueue = false
        lookupQueueAX = 0
        mainAXWhileHeld = 0
        mainAXAfterRelease = 0
        mainLookupsAfterRelease = 0
        clock = 0
        clockStart = TimeInterval(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000
        stampsEvents = true
        zoneActions = nil
        appIgnored = false
        windowIDReadable = true
        processStart = 100
        readProcessStart = 100
        processGeneration = 1
        windowGeneration = 1
        reserveStageManager = false
        restoreEnabled = false
        edgeSnappingEnabled = true
        customZoneStorage = nil
        resizeResponse = .accept
        pendingSize = nil
        sizeWrites.removeAll()
        positionWrites.removeAll()
        enhancedInterfaceEnabled = false
        suspensionResumes = 0
        frameReadable = true
        positionAccepted = true
        NSScreen.screens = [NSScreen.primary]
        WindowEdgeSnapSupport.isSystemTilingEnabled = false
        WindowEdgeSnapSupport.optionTilingEnabled = true
        WindowEdgeSnapSupport.isSystemTopWindowOverviewDragEnabled = false
        DispatchQueue.main.jobs.removeAll()
        DispatchQueue.main.timers.removeAll()
        DispatchQueue.lookup.jobs.removeAll()
    }

    private static func event(_ type: CGEventType, at point: CGPoint, flags: CGEventFlags = []) -> CGEvent {
        let event: CGEvent
        if type == .flagsChanged {
            event = CGEvent(source: nil)!
            event.type = type
            event.location = point
        } else {
            event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!
        }
        event.flags = flags
        event.setIntegerValueField(.eventSourceUnixProcessID, value: Int64(processID))
        event.setIntegerValueField(.eventSourceUserData, value: 0)
        event.timestamp = stampsEvents ? CGEventTimestamp(((clockStart + clock) * 1e9).rounded()) : 0
        return event
    }

    /// One event through the tap callback and every main-queue job it leaves,
    /// the still check and the delayed release checks included, as if the
    /// pointer then rested. Lookups wait for `drainLookups`.
    private static func send(_ host: Host, _ type: CGEventType, _ point: CGPoint) {
        hand(host, type, point)
        DispatchQueue.main.drain()
    }

    /// The release handed to the callback alone, so a test can change the
    /// window before the delayed check that follows it runs.
    private static func releaseOnly(_ host: Host, at point: CGPoint) {
        buttonDown = false
        _ = host.handlePointerTapEvent(proxy: nil, type: .leftMouseUp, event: event(.leftMouseUp, at: point))
        DispatchQueue.main.jobs.removeFirst()()
    }

    /// Deliver one event without advancing the clock. Queued work normally
    /// runs before the next event, unless the main queue is being held up.
    @discardableResult
    private static func hand(_ host: Host, _ type: CGEventType, _ point: CGPoint,
                             flags: CGEventFlags = [], runQueuedJobs: Bool = true) -> Bool {
        if type == .leftMouseDown { buttonDown = true }
        if type == .leftMouseUp { buttonDown = false }
        let input = event(type, at: point, flags: flags)
        let passed = host.handlePointerTapEvent(proxy: nil, type: type, event: input) != nil
        if runQueuedJobs { DispatchQueue.main.runDue() }
        return passed
    }

    /// A drag step the window follows, while the pointer is still on its way.
    private static func move(_ host: Host, to point: CGPoint) {
        currentFrame = initialFrame.offsetBy(dx: point.x - pressPoint.x, dy: point.y - pressPoint.y)
        hand(host, .leftMouseDragged, point)
    }

    /// Time passing with no event, running whatever comes due meanwhile.
    private static func rest(for seconds: TimeInterval) {
        let end = clock + seconds
        DispatchQueue.main.run(until: end)
        clock = end
    }

    /// A press and a first step that the lookup answers at once, so the drag
    /// is tracked as a move before the pointer heads anywhere.
    private static func pressAndTrack(_ host: Host) {
        send(host, .leftMouseDown, pressPoint)
        clock += 0.01
        move(host, to: CGPoint(x: 240, y: 200))
        DispatchQueue.drainLookups()
        DispatchQueue.main.runDue()
    }

    private static var movedToEdge: CGRect {
        initialFrame.offsetBy(dx: edgePoint.x - pressPoint.x, dy: 0)
    }

    /// A modifier move or resize as the gesture tap promotes it from the press.
    private static func gesture(_ kind: WindowPointerGesture.Kind = .move,
                                snapsAtEdges: Bool = true) -> WindowPointerGesture {
        WindowPointerGesture(window: Window(pid: processID, id: windowID), kind: kind, button: .primary,
                             originalFrame: initialFrame, pointerStart: pressPoint, lastAppliedAt: 0,
                             snapsAtEdges: snapsAtEdges)
    }

    /// The promotion past the drag slop, handed over the way the gesture tap
    /// hands it: the gesture holds the window, and its first step follows.
    private static func take(_ host: Host, _ gesture: WindowPointerGesture,
                             to point: CGPoint = CGPoint(x: 240, y: 200), windowFollows: Bool = true) {
        buttonDown = true
        host.activeGesture = gesture
        host.forwardToEdgeSnap(gesture, .moveGestureBegan(pressOrigin: pressPoint, initialFrame: initialFrame,
                                                          windowID: windowID, processID: processID))
        carry(host, gesture, to: point, windowFollows: windowFollows)
    }

    /// A gesture step. A move writes the window under the pointer itself,
    /// unless the app is still behind with it.
    private static func carry(_ host: Host, _ gesture: WindowPointerGesture, to point: CGPoint,
                              windowFollows: Bool = true) {
        if case .move = gesture.kind, windowFollows {
            currentFrame = initialFrame.offsetBy(dx: point.x - pressPoint.x, dy: point.y - pressPoint.y)
        }
        host.forwardToEdgeSnap(gesture, .dragged(location: point, time: clockStart + clock))
        DispatchQueue.main.runDue()
    }

    /// The release, handed over once the gesture has written its last frame.
    private static func drop(_ host: Host, _ gesture: WindowPointerGesture, at point: CGPoint) {
        buttonDown = false
        host.activeGesture = nil
        host.forwardToEdgeSnap(gesture, .up(location: point, time: clockStart + clock))
        DispatchQueue.main.drain()
    }

    private static var restoreKey: WindowLayoutWindowKey {
        WindowLayoutWindowKey(processID: processID, processLaunchTime: processStart,
                              windowID: windowID, application: NSRunningApplication(pid: processID),
                              element: NSNumber(value: windowGeneration))
    }

    private static let snappedFrame = CGRect(x: 0, y: 25, width: 720, height: 875)
    private static let restoreSize = CGSize(width: 800, height: 500)

    private static func prepareRestore(_ host: Host, actual: CGRect = snappedFrame) {
        restoreEnabled = true
        currentFrame = actual
        host.lastActions[restoreKey] = .leftHalf
        host.restoreFrames[restoreKey] = WindowLayoutFrame(origin: CGPoint(x: 100, y: 100), size: restoreSize)
        host.settledFrames[restoreKey] = WindowLayoutSettledFrame(
            requested: WindowLayoutFrame(origin: snappedFrame.origin, size: snappedFrame.size),
            actual: WindowLayoutFrame(origin: actual.origin, size: actual.size))
    }

    /// The same press, callback, background resolver and move classification
    /// as a native drag. Only the external window's responses are controlled.
    @discardableResult
    private static func pullRestorable(_ host: Host, resolve: Bool = true,
                                        windowFollows: Bool = true) -> CGPoint {
        let startFrame = currentFrame
        let start = CGPoint(x: startFrame.midX, y: startFrame.minY + 15)
        let point = CGPoint(x: start.x + 60, y: start.y + 50)
        hand(host, .leftMouseDown, start)
        clock += 0.01
        if windowFollows { currentFrame = startFrame.offsetBy(dx: 60, dy: 50) }
        hand(host, .leftMouseDragged, point)
        if resolve {
            DispatchQueue.drainLookups()
            DispatchQueue.main.runDue()
        }
        return point
    }

    private static func runRestoreTests(_ suite: TestSuite) {
        for drift in [0, 3] {
            reset()
            let click = Host()
            prepareRestore(click)
            let start = CGPoint(x: snappedFrame.midX, y: snappedFrame.minY + 15)
            let end = CGPoint(x: start.x + CGFloat(drift), y: start.y)
            hand(click, .leftMouseDown, start)
            currentFrame = snappedFrame.offsetBy(dx: CGFloat(drift), dy: 0)
            if drift > 0 { hand(click, .leftMouseDragged, end) }
            send(click, .leftMouseUp, end)
            suite.expect(serverFrameReads == 0 && sizeWrites.isEmpty && click.restoreFrames[restoreKey] != nil,
                         "a click within drag slop neither probes nor restores a snapped window")
        }

        reset()
        let ordinary = Host()
        prepareRestore(ordinary)
        let ordinaryPoint = pullRestorable(ordinary)
        let confirmed = WindowLayoutFrame(origin: currentFrame.origin, size: currentFrame.size)
        suite.expect(currentFrame.size == restoreSize && sizeWrites == [restoreSize]
                && ordinary.restoreFrames[restoreKey] == nil && ordinary.lastActions[restoreKey] == nil
                && ordinary.edgeSnapDrag?.initialFrame == CGRect(origin: confirmed.origin, size: confirmed.size),
                     "a title bar drag restores the saved size once and records the confirmed frame")
        hand(ordinary, .leftMouseDragged, CGPoint(x: ordinaryPoint.x + 20, y: ordinaryPoint.y))
        suite.expect(sizeWrites.count == 1, "later events in the same drag never repeat the resize")

        reset()
        processStart = nil
        let unidentified = Host()
        prepareRestore(unidentified)
        pullRestorable(unidentified)
        suite.expect(sizeWrites == [restoreSize] && unidentified.restoreFrames[restoreKey] == nil,
                     "a drag restores the saved size when the process start time was unreadable")

        reset()
        let nowUnreadable = Host()
        prepareRestore(nowUnreadable)
        readProcessStart = nil
        pullRestorable(nowUnreadable)
        suite.expect(sizeWrites == [restoreSize], "a missing live start time still restores the same AX window")

        for replacedProcess in [true, false] {
            reset()
            let replacement = Host()
            processStart = nil
            prepareRestore(replacement)
            if replacedProcess { processGeneration += 1 } else { windowGeneration += 1 }
            pullRestorable(replacement)
            suite.expect(sizeWrites.isEmpty, "reusing the process or window number never resizes its replacement")
        }

        reset()
        let widened = Host()
        prepareRestore(widened)
        currentFrame.size.width = 1000
        pullRestorable(widened)
        suite.expect(sizeWrites.isEmpty && currentFrame.width == 1000,
                     "a half widened by hand no longer qualifies for automatic size restoration")

        reset()
        let clampedPlacement = Host()
        prepareRestore(clampedPlacement, actual: CGRect(x: 0, y: 25, width: 900, height: 875))
        pullRestorable(clampedPlacement)
        suite.expect(sizeWrites == [restoreSize],
                     "the actual settled frame still qualifies when the app clamped the earlier snap")

        for disabled in [true, false] {
            reset()
            let gated = Host()
            prepareRestore(gated)
            restoreEnabled = !disabled
            appIgnored = !disabled
            pullRestorable(gated)
            suite.expect(sizeWrites.isEmpty && positionWrites.isEmpty,
                         disabled ? "turning restore off preserves the native drag" : "ignored apps never restore on drag")
        }

        reset()
        let content = Host()
        prepareRestore(content)
        pullRestorable(content, windowFollows: false)
        suite.expect(sizeWrites.isEmpty && mainAXWhileHeld == 0,
                     "selecting content in a snapped window does not trigger restoration or main-thread AX")

        reset()
        let resized = Host()
        prepareRestore(resized)
        hand(resized, .leftMouseDown, CGPoint(x: 360, y: 40))
        currentFrame.size.width = 900
        hand(resized, .leftMouseDragged, CGPoint(x: 540, y: 40))
        DispatchQueue.drainLookups()
        DispatchQueue.main.runDue()
        suite.expect(sizeWrites.isEmpty && resized.edgeSnapDrag == nil,
                     "a resize with anchored edges cancels tracking instead of restoring")

        reset()
        let modifier = Host()
        prepareRestore(modifier)
        modifier.handleEdgeSnapInput(.moveGestureBegan(pressOrigin: CGPoint(x: 360, y: 40),
            initialFrame: snappedFrame, windowID: windowID, processID: processID))
        currentFrame = snappedFrame.offsetBy(dx: 60, dy: 50)
        modifier.handleEdgeSnapInput(.dragged(location: CGPoint(x: 420, y: 90), time: clockStart + 0.01))
        DispatchQueue.drainLookups()
        DispatchQueue.main.runDue()
        suite.expect(sizeWrites.isEmpty, "a modifier move keeps ownership of the window frame")

        reset()
        let suspended = Host()
        prepareRestore(suspended)
        enhancedInterfaceEnabled = true
        suspended.assistiveModeSuspensions[windowID] = EnhancedUserInterfaceSuspension.suspend(
            forAppOf: Window(pid: processID, id: windowID))
        let timer = SettleTimer()
        suspended.settleTimers[windowID] = timer
        pullRestorable(suspended)
        suite.expect(timer.invalidated && suspended.settleTimers.isEmpty
                && suspended.assistiveModeSuspensions.isEmpty
                && enhancedInterfaceEnabled && suspensionResumes == 1,
                     "restoration takes ownership of a pending placement's suspension and resumes it exactly once")

        reset()
        let refused = Host()
        prepareRestore(refused)
        resizeResponse = .refuse
        let refusedPoint = pullRestorable(refused)
        let moved = currentFrame
        send(refused, .leftMouseUp, refusedPoint)
        suite.expect(currentFrame == moved && positionWrites.isEmpty
                && refused.restoreFrames[restoreKey]?.size == restoreSize
                && refused.lastActions[restoreKey] == .leftHalf
                && refused.settledFrames[restoreKey]?.actual == WindowLayoutFrame(origin: moved.origin, size: moved.size),
                     "a refused resize keeps the original size and confirmed position without a false restore")
        resizeResponse = .accept
        pullRestorable(refused)
        suite.expect(currentFrame.size == restoreSize && refused.restoreFrames[restoreKey] == nil,
                     "a refused restoration can succeed on the next drag")

        reset()
        let limited = Host()
        prepareRestore(limited)
        let minimum = CGSize(width: 900, height: 550)
        resizeResponse = .clamp(minimum)
        let limitedPoint = pullRestorable(limited)
        let actualFrame = currentFrame
        let anchor = EdgeSnapGeometry.restoredFrame(snapped: snappedFrame, restoreSize: minimum,
            pointerStart: CGPoint(x: 360, y: 40), pointerNow: limitedPoint,
            screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900))
        suite.expect(currentFrame == anchor && limited.edgeSnapDrag?.initialFrame == actualFrame,
                     "a limited restore anchors the pointer and records history using the accepted size")
        send(limited, .leftMouseUp, edgePoint)
        suite.expect(limited.placements.last?.size == minimum,
                     "a new snap in the same drag remembers the confirmed restored size")

        reset()
        let refusedPosition = Host()
        prepareRestore(refusedPosition)
        positionAccepted = false
        pullRestorable(refusedPosition)
        let nativePosition = snappedFrame.origin.applying(CGAffineTransform(translationX: 60, y: 50))
        let positionConfirmed = CGRect(origin: nativePosition, size: restoreSize)
        suite.expect(currentFrame == positionConfirmed
                && refusedPosition.edgeSnapDrag?.initialFrame == positionConfirmed
                && refusedPosition.restoreFrames[restoreKey] == nil,
                     "a refused position after a successful resize records the confirmed frame, not the requested anchor")
        send(refusedPosition, .leftMouseUp, edgePoint)
        suite.expect(refusedPosition.placements.last == WindowLayoutFrame(origin: nativePosition, size: restoreSize),
                     "snapping after a refused position preserves only the frame that actually existed")

        reset()
        let delayed = Host()
        prepareRestore(delayed)
        resizeResponse = .delayed
        let delayedPoint = pullRestorable(delayed)
        suite.expect(delayed.restoreFrames[restoreKey] != nil && positionWrites.isEmpty,
                     "a delayed resize retains its original size until a read confirms it")
        releaseOnly(delayed, at: delayedPoint)
        currentFrame.size = pendingSize!
        DispatchQueue.main.drain()
        suite.expect(currentFrame.size == restoreSize && delayed.restoreFrames[restoreKey] == nil
                && positionWrites.count == 1 && sizeWrites.count == 1,
                     "release observes a late resize without repeating it and completes restoration away from edges")

        for disableSnapping in [false, true] {
            reset()
            let switchedOff = Host()
            prepareRestore(switchedOff)
            resizeResponse = .delayed
            pullRestorable(switchedOff)
            releaseOnly(switchedOff, at: edgePoint)
            restoreEnabled = false
            edgeSnappingEnabled = !disableSnapping
            currentFrame.size = pendingSize!
            let confirmedBeforeSnap = WindowLayoutFrame(origin: currentFrame.origin, size: currentFrame.size)
            DispatchQueue.main.drain()
            suite.expect(positionWrites.isEmpty && sizeWrites.count == 1
                    && switchedOff.placements == (disableSnapping ? [] : [confirmedBeforeSnap]),
                         disableSnapping
                         ? "disabling edge snapping cancels the whole pending release"
                         : "disabling only restoration preserves the valid snap and its confirmed history")
        }

        for chordPress in [false, true] {
            reset()
            let interrupted = Host()
            interrupted.pointerTapDemand = [.gesture, .edgeSnap]
            prepareRestore(interrupted)
            resizeResponse = .delayed
            let interruptedPoint = pullRestorable(interrupted)
            releaseOnly(interrupted, at: edgePoint)
            let passed = hand(interrupted, .leftMouseDown, interruptedPoint,
                              flags: chordPress ? [.maskControl, .maskCommand] : [])
            currentFrame.size = pendingSize!
            DispatchQueue.main.drain()
            suite.expect(passed == !chordPress && positionWrites.isEmpty
                    && interrupted.restoreFrames[restoreKey] != nil && interrupted.placements.isEmpty,
                         chordPress
                         ? "a press held by the move gesture cancels the previous drag's delayed restoration and snap"
                         : "a late resize confirmation never repositions or snaps a newer gesture")
        }

        reset()
        let quick = Host()
        prepareRestore(quick)
        let quickPoint = pullRestorable(quick, resolve: false)
        send(quick, .leftMouseUp, quickPoint)
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        suite.expect(sizeWrites == [restoreSize] && quick.restoreFrames[restoreKey] == nil
                && quick.placements.isEmpty,
                     "a quick drag released away from every snap zone restores even if release beats lookup")

        for resolve in [true, false] {
            reset()
            let late = Host()
            prepareRestore(late)
            let point = pullRestorable(late, resolve: resolve, windowFollows: false)
            releaseOnly(late, at: point)
            currentFrame = snappedFrame.offsetBy(dx: 60, dy: 50)
            DispatchQueue.main.drain()
            DispatchQueue.drainLookups()
            DispatchQueue.main.drain()
            suite.expect(sizeWrites == [restoreSize] && late.restoreFrames[restoreKey] == nil,
                         "late movement restores away from edges with lookup already resolved = \(resolve)")
        }

        for resolve in [true, false] {
            reset()
            let late = Host()
            prepareRestore(late)
            let point = pullRestorable(late, resolve: resolve, windowFollows: false)
            late.customZonesEnabled = true
            var layouts = WindowCustomZoneLayouts(storageValue: nil)
            layouts.set([WindowCustomZone(x: 0.95, y: 0.95, width: 0.05, height: 0.05)], for: "primary")
            customZoneStorage = layouts.storageValue
            late.setCustomZoneShiftDown(true)
            suite.expect(late.customZonesShiftDown, "Shift is held when the delayed drag ends")
            hand(late, .leftMouseUp, point, flags: .maskShift)
            currentFrame = snappedFrame.offsetBy(dx: 60, dy: 50)
            DispatchQueue.main.drain()
            DispatchQueue.drainLookups()
            DispatchQueue.main.drain()
            suite.expect(late.customPlacements.isEmpty && late.placements.isEmpty && sizeWrites == [restoreSize] && late.restoreFrames[restoreKey] == nil,
                         "missed Shift drop restores after late movement with lookup already resolved = \(resolve)")
        }

        reset()
        let cancelled = Host()
        prepareRestore(cancelled)
        let cancelledPoint = pullRestorable(cancelled, resolve: false, windowFollows: false)
        releaseOnly(cancelled, at: cancelledPoint)
        hand(cancelled, .leftMouseDown, CGPoint(x: 360, y: 40))
        currentFrame = snappedFrame.offsetBy(dx: 60, dy: 50)
        DispatchQueue.main.drain()
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        suite.expect(sizeWrites.isEmpty, "a newer press cancels the older drag's delayed movement check")
    }

    private static func runCustomZoneTests(_ suite: TestSuite) {
        let drop = CGPoint(x: 1200, y: 200)
        let moved = initialFrame.offsetBy(dx: drop.x - pressPoint.x, dy: drop.y - pressPoint.y)
        let zone = WindowCustomZone(x: 0, y: 0, width: 0.5, height: 1,
                                    trigger: CGRect(x: 0.8, y: 0.1, width: 0.1, height: 0.2))
        func host() -> Host {
            reset()
            edgeSnappingEnabled = false
            var layouts = WindowCustomZoneLayouts(storageValue: nil)
            layouts.set([zone], for: "primary")
            customZoneStorage = layouts.storageValue
            let host = Host()
            host.customZonesEnabled = true
            return host
        }
        let destination = zone.frame(in: NSScreen.primary.visibleFrame)
        for resolveBeforeRelease in [false, true] {
            let h = host()
            hand(h, .leftMouseDown, pressPoint, flags: .maskShift)
            hand(h, .leftMouseDragged, drop, flags: .maskShift)
            if resolveBeforeRelease {
                DispatchQueue.drainLookups()
                DispatchQueue.main.runDue()
            }
            suite.expect(!h.customOverlayShown, "custom targets do not require a visible overlay")
            currentFrame = moved
            hand(h, .leftMouseUp, drop, flags: .maskShift)
            DispatchQueue.main.drain()
            DispatchQueue.drainLookups()
            DispatchQueue.main.drain()
            suite.expect(h.customPlacements.map(\.frame) == [destination] && !h.customOverlayShown,
                         "quick custom drop uses independent destination whether AX lookup has returned or not")
        }

        let late = host()
        hand(late, .leftMouseDown, pressPoint, flags: .maskShift)
        hand(late, .leftMouseDragged, drop, flags: .maskShift)
        hand(late, .leftMouseUp, drop, flags: .maskShift)
        currentFrame = moved
        DispatchQueue.main.drain()
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        suite.expect(late.customPlacements.map(\.frame) == [destination],
                     "custom release fallback waits for late window-server movement")

        for resize in [false, true] {
            let h = host()
            hand(h, .leftMouseDown, pressPoint, flags: .maskShift)
            hand(h, .leftMouseDragged, drop, flags: .maskShift)
            if resize { currentFrame.size.width += 150 }
            hand(h, .leftMouseUp, drop, flags: .maskShift)
            DispatchQueue.main.drain()
            DispatchQueue.drainLookups()
            DispatchQueue.main.drain()
            suite.expect(h.customPlacements.isEmpty && !h.customOverlayShown,
                         "content drags and resizes cannot apply a custom destination")
        }

        let stationary = host()
        edgeSnappingEnabled = true
        pressAndTrack(stationary)
        move(stationary, to: edgePoint)
        suite.expect(stationary.edgeSnapDrag?.target != nil, "edge preview before Shift")
        stationary.setCustomZoneShiftDown(true)
        suite.expect(stationary.edgeSnapDrag?.target == nil, "Shift clears the stationary edge preview")
        stationary.setCustomZoneShiftDown(false)
        suite.expect(stationary.edgeSnapDrag?.target != nil, "releasing Shift restores the stationary preview")

        let ordinaryOff = host()
        WindowEdgeSnapSupport.isSystemTopWindowOverviewDragEnabled = true
        pressAndTrack(ordinaryOff)
        move(ordinaryOff, to: edgePoint)
        let top = event(.leftMouseDragged, at: CGPoint(x: 700, y: 0))
        _ = ordinaryOff.handlePointerTapEvent(proxy: nil, type: .leftMouseDragged, event: top)
        DispatchQueue.main.runDue()
        suite.expect(top.location.y == 0 && ordinaryOff.previews == 0 && ordinaryOff.edgeSnapDrag?.target == nil,
                     "custom-only tracking never previews ordinary targets or rewrites native top-edge events")
        move(ordinaryOff, to: drop)
        hand(ordinaryOff, .flagsChanged, drop, flags: .maskShift)
        hand(ordinaryOff, .leftMouseDragged, drop, flags: .maskShift)
        suite.expect(ordinaryOff.customOverlayShown && ordinaryOff.customHighlight?.frame == destination,
                     "Shift pressed after a confirmed drag activates and highlights the independent target")
        hand(ordinaryOff, .leftMouseUp, drop, flags: .maskShift)
        DispatchQueue.main.drain()
        suite.expect(ordinaryOff.customPlacements.map(\.frame) == [destination] && ordinaryOff.placements.isEmpty,
                     "custom-only tracking places only the selected custom zone")

        let noShift = host()
        pressAndTrack(noShift)
        move(noShift, to: edgePoint)
        send(noShift, .leftMouseUp, edgePoint)
        suite.expect(noShift.previews == 0 && noShift.placements.isEmpty && noShift.customPlacements.isEmpty,
                     "unmodified custom-only drags never snap")

        let noFallback = host()
        currentFrame = initialFrame
        hand(noFallback, .leftMouseDown, pressPoint)
        move(noFallback, to: edgePoint)
        send(noFallback, .leftMouseUp, edgePoint)
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        suite.expect(noFallback.placements.isEmpty && mainLookupsAfterRelease == 0,
                     "custom-only quick unmodified release never enters ordinary snap lookup")
    }

    static func run(_ suite: TestSuite) {
        defer { reset() }
        runRestoreTests(suite)
        runCustomZoneTests(suite)

        reset()
        reserveStageManager = true
        let stageManager = Host()
        send(stageManager, .leftMouseDown, pressPoint)
        currentFrame = initialFrame.offsetBy(dx: 40, dy: 0)
        send(stageManager, .leftMouseDragged, CGPoint(x: 240, y: 200))
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        currentFrame = movedToEdge
        send(stageManager, .leftMouseDragged, edgePoint)
        let stageFrame = CGRect(x: 136, y: 0, width: 1304, height: 875)
        let expectedPreview = WindowLayoutGeometry.rect(for: .rightHalf, current: stageFrame,
                                                        visibleFrame: stageFrame)
        suite.expect(stageManager.previewFrame == expectedPreview,
                     "edge snap previews a half of the available space beside Stage Manager")
        send(stageManager, .leftMouseUp, edgePoint)
        suite.expect(stageManager.placementVisibleFrames == [stageFrame]
                && stageManager.placements == [WindowLayoutFrame(origin: initialFrame.origin, size: initialFrame.size)],
                     "edge snap places in the preview's Stage Manager frame while Restore keeps the original")

        reset()
        let content = Host()
        send(content, .leftMouseDown, pressPoint)
        send(content, .leftMouseDragged, CGPoint(x: 240, y: 200))
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        for step in 1...12 { send(content, .leftMouseDragged, CGPoint(x: 240 + step * 20, y: 200)) }
        send(content, .leftMouseUp, CGPoint(x: 480, y: 200))
        suite.expect(lookupQueueAX > 0 && mainAXWhileHeld == 0 && mainAXAfterRelease == 0
                     && content.previews == 0 && content.placements.isEmpty,
                     "a drag inside an app asks that app only from the lookup queue, never from the main run loop the taps share")

        reset()
        let contentToEdge = Host()
        send(contentToEdge, .leftMouseDown, pressPoint)
        send(contentToEdge, .leftMouseDragged, CGPoint(x: 240, y: 200))
        send(contentToEdge, .leftMouseDragged, edgePoint)
        send(contentToEdge, .leftMouseUp, edgePoint)
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        suite.expect(mainAXWhileHeld == 0 && mainAXAfterRelease == 0 && contentToEdge.placements.isEmpty,
                     "a drag inside an app that ends over a snap zone never asks that app from the main run loop")

        reset()
        let quick = Host()
        send(quick, .leftMouseDown, pressPoint)
        send(quick, .leftMouseDragged, CGPoint(x: 240, y: 200))
        send(quick, .leftMouseUp, CGPoint(x: 250, y: 200))
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        suite.expect(mainAXWhileHeld == 0 && mainAXAfterRelease == 0
                     && !quick.edgeSnapResolving && quick.edgeSnapDrag == nil,
                     "a short drag inside an app released before its lookup never asks that app from the main run loop")

        reset()
        canBePlaced = false
        let fixed = Host()
        send(fixed, .leftMouseDown, pressPoint)
        for step in 1...5 {
            send(fixed, .leftMouseDragged, CGPoint(x: 200 + step * 40, y: 200))
            DispatchQueue.drainLookups()
            DispatchQueue.main.drain()
            fixed.edgeSnapLastResolveAt = 0
        }
        send(fixed, .leftMouseUp, CGPoint(x: 400, y: 200))
        suite.expect(mainAXWhileHeld == 0 && mainAXAfterRelease == 0,
                     "a drag inside a window that cannot be placed, such as a full-screen one, never asks its app from the main run loop")

        reset()
        canBePlaced = false
        let fixedMove = Host()
        send(fixedMove, .leftMouseDown, pressPoint)
        currentFrame = movedToEdge
        send(fixedMove, .leftMouseDragged, edgePoint)
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        send(fixedMove, .leftMouseUp, edgePoint)
        suite.expect(fixedMove.previews == 0 && fixedMove.placements.isEmpty
                     && mainLookupsAfterRelease == 1,
                     "a window that cannot be placed shows no preview, is not placed at an edge and is looked up once at release")

        reset()
        let midScreen = Host()
        let midPoint = CGPoint(x: 700, y: 200)
        send(midScreen, .leftMouseDown, pressPoint)
        currentFrame = initialFrame.offsetBy(dx: midPoint.x - pressPoint.x, dy: 0)
        send(midScreen, .leftMouseDragged, midPoint)
        send(midScreen, .leftMouseUp, midPoint)
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        suite.expect(mainAXAfterRelease == 0 && midScreen.placements.isEmpty,
                     "a window moved but released away from every snap zone never asks its app from the main run loop")

        reset()
        let titleBar = Host()
        send(titleBar, .leftMouseDown, pressPoint)
        currentFrame = initialFrame.offsetBy(dx: 40, dy: 0)
        send(titleBar, .leftMouseDragged, CGPoint(x: 240, y: 200))
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        currentFrame = movedToEdge
        send(titleBar, .leftMouseDragged, edgePoint)
        let previewedWhileHeld = titleBar.previews == 1
        send(titleBar, .leftMouseUp, edgePoint)
        suite.expect(previewedWhileHeld && mainAXWhileHeld == 0 && titleBar.placements
                        == [WindowLayoutFrame(origin: initialFrame.origin, size: initialFrame.size)],
                     "a window dragged to an edge previews the zone, snaps on release and keeps its starting frame for Restore")

        for optionAtPress in [true, false] {
            reset()
            let host = Host()
            if !optionAtPress { pressAndTrack(host) }
            hand(host, optionAtPress ? .leftMouseDown : .flagsChanged, pressPoint, flags: .maskAlternate)
            DispatchQueue.main.drain()
            currentFrame = movedToEdge
            send(host, .leftMouseDragged, edgePoint)
            send(host, .leftMouseUp, edgePoint)
            DispatchQueue.drainLookups()
            DispatchQueue.main.drain()
            suite.expect(!host.previewShown && host.placements.isEmpty,
                         "an Option gesture belongs to macOS until mouse-up even after Option is released")

            currentFrame = initialFrame
            send(host, .leftMouseDown, pressPoint)
            currentFrame = movedToEdge
            send(host, .leftMouseDragged, edgePoint)
            send(host, .leftMouseUp, edgePoint)
            DispatchQueue.drainLookups()
            DispatchQueue.main.drain()
            suite.expect(host.placements.count == 1, "the next unmodified drag can snap")
        }

        reset()
        WindowEdgeSnapSupport.isSystemTilingEnabled = true
        let customTiles = Host()
        customTiles.customZonesEnabled = true
        let customShift = event(.leftMouseDown, at: pressPoint)
        customShift.flags = .maskShift
        _ = customTiles.observeEdgeSnapEvent(type: .flagsChanged, event: customShift)
        DispatchQueue.main.drain()
        let customPress = event(.leftMouseDown, at: pressPoint)
        customPress.flags = .maskShift
        _ = customTiles.observeEdgeSnapEvent(type: .leftMouseDown, event: customPress)
        DispatchQueue.main.drain()
        suite.expect(customTiles.customZonesShiftDown && customTiles.edgeSnapSystemDrag != .claimed
                        && !customTiles.edgeSnapSequenceSuppressed,
                     "opt-in custom tiles receive Shift drags even when macOS tiling is enabled")

        reset()
        zoneActions = "right=rightThird"
        let chosenEdge = Host()
        send(chosenEdge, .leftMouseDown, pressPoint)
        currentFrame = initialFrame.offsetBy(dx: 40, dy: 0)
        send(chosenEdge, .leftMouseDragged, CGPoint(x: 240, y: 200))
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        currentFrame = movedToEdge
        send(chosenEdge, .leftMouseDragged, edgePoint)
        send(chosenEdge, .leftMouseUp, edgePoint)
        suite.expect(chosenEdge.placedActions == [.rightThird],
                     "a window dropped on an area set to another placement lands in that placement")

        reset()
        var splitRight = WindowEdgeSnapLayout.standard
        splitRight.setPartCount(2, for: .right)
        zoneActions = splitRight.storageValue
        let splitEdge = Host()
        send(splitEdge, .leftMouseDown, pressPoint)
        currentFrame = initialFrame.offsetBy(dx: 40, dy: 0)
        send(splitEdge, .leftMouseDragged, CGPoint(x: 240, y: 200))
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        currentFrame = movedToEdge
        send(splitEdge, .leftMouseDragged, edgePoint)
        let lowerArea = CGPoint(x: edgePoint.x, y: 600)
        currentFrame = movedToEdge.offsetBy(dx: 0, dy: lowerArea.y - edgePoint.y)
        send(splitEdge, .leftMouseDragged, lowerArea)
        send(splitEdge, .leftMouseUp, lowerArea)
        suite.expect(splitEdge.previews == 2 && splitEdge.placedActions == [.bottomHalf],
                     "sliding down a split edge previews each area in turn and drops into the one under the pointer")

        reset()
        let flick = Host()
        send(flick, .leftMouseDown, pressPoint)
        currentFrame = movedToEdge
        send(flick, .leftMouseDragged, edgePoint)
        send(flick, .leftMouseUp, edgePoint)
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        suite.expect(flick.placements.count == 1,
                     "a window flicked to an edge snaps even when the release beats its lookup")

        reset()
        let lateAdopted = Host()
        send(lateAdopted, .leftMouseDown, pressPoint)
        send(lateAdopted, .leftMouseDragged, CGPoint(x: 240, y: 200))
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        releaseOnly(lateAdopted, at: edgePoint)
        currentFrame = movedToEdge
        DispatchQueue.main.drain()
        suite.expect(lateAdopted.placements.count == 1,
                     "a window whose new frame reaches the window server after the release still snaps")

        reset()
        let lateUnresolved = Host()
        send(lateUnresolved, .leftMouseDown, pressPoint)
        send(lateUnresolved, .leftMouseDragged, CGPoint(x: 240, y: 200))
        releaseOnly(lateUnresolved, at: edgePoint)
        currentFrame = movedToEdge
        DispatchQueue.main.drain()
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        suite.expect(lateUnresolved.placements.count == 1,
                     "a late window frame still snaps when the release also beat the lookup")

        reset()
        WindowEdgeSnapSupport.isSystemTopWindowOverviewDragEnabled = true
        let resting = Host()
        send(resting, .leftMouseDown, pressPoint)
        currentFrame = movedToEdge
        send(resting, .leftMouseDragged, edgePoint)
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        let previewedOnArrival = resting.previews == 1 && resting.edgeSnapDrag?.isMoving == true
        let topEdge = event(.leftMouseDragged, at: CGPoint(x: 700, y: 0))
        _ = resting.handlePointerTapEvent(proxy: nil, type: .leftMouseDragged, event: topEdge)
        DispatchQueue.main.drain()
        suite.expect(previewedOnArrival && topEdge.location.y > 0,
                     "a lookup landing while the window rests at an edge shows the preview and protects the next top-edge event")

        reset()
        let cancelled = Host()
        send(cancelled, .leftMouseDown, pressPoint)
        send(cancelled, .leftMouseDragged, CGPoint(x: 240, y: 200))
        _ = cancelled.handlePointerTapEvent(proxy: nil, type: .tapDisabledByTimeout, event: CGEvent(source: nil)!)
        DispatchQueue.main.drain()
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        let adoptedStale = cancelled.edgeSnapDrag != nil
        send(cancelled, .leftMouseUp, CGPoint(x: 240, y: 200))
        send(cancelled, .leftMouseDown, pressPoint)
        send(cancelled, .leftMouseDragged, CGPoint(x: 240, y: 200))
        suite.expect(!adoptedStale && DispatchQueue.lookup.jobs.count == 1,
                     "a lookup still running when tracking is cancelled is dropped, and the next drag starts its own")

        reset()
        let flung = Host()
        pressAndTrack(flung)
        clock += 0.01
        move(flung, to: edgePoint)
        let previewedAtWall = flung.previews == 1
        send(flung, .leftMouseUp, edgePoint)
        suite.expect(previewedAtWall && flung.placements.count == 1,
                     "a window flung at an edge with no display past it previews on arrival and snaps when let go at once")

        reset()
        NSScreen.screens = [NSScreen.primary, NSScreen.beside]
        let passing = Host()
        pressAndTrack(passing)
        clock += 0.01
        move(passing, to: edgePoint)
        send(passing, .leftMouseUp, edgePoint)
        suite.expect(passing.previews == 0 && passing.placements.isEmpty,
                     "a window carried through a seam at speed shows no preview and is not placed")

        reset()
        NSScreen.screens = [NSScreen.primary, NSScreen.beside]
        let stopping = Host()
        pressAndTrack(stopping)
        clock += 0.01
        move(stopping, to: edgePoint)
        let hiddenWhileFast = stopping.previews == 0
        DispatchQueue.main.drain()
        let shownOnceStill = stopping.previews == 1
        send(stopping, .leftMouseUp, edgePoint)
        suite.expect(hiddenWhileFast && shownOnceStill && stopping.placements.count == 1,
                     "a pointer that arrives fast and stops at a seam shows the preview once still, with no further event, and snaps")

        reset()
        NSScreen.screens = [NSScreen.primary, NSScreen.beside]
        let streaming = Host()
        pressAndTrack(streaming)
        var mostPending = DispatchQueue.main.timers.count
        for step in 1...30 {
            clock += 0.01
            move(streaming, to: CGPoint(x: min(240 + CGFloat(step) * 40, edgePoint.x), y: 200))
            mostPending = max(mostPending, DispatchQueue.main.timers.count)
        }
        let hiddenWhileStreaming = streaming.previews == 0
        DispatchQueue.main.drain()
        suite.expect(mostPending == 1 && hiddenWhileStreaming && streaming.previews == 1,
                     "a drag keeps one still check waiting however many events it sends, and that check still finds the stop")

        reset()
        NSScreen.screens = [NSScreen.primary, NSScreen.beside]
        let again = Host()
        pressAndTrack(again)
        hand(again, .leftMouseUp, CGPoint(x: 240, y: 200))
        currentFrame = initialFrame
        clock += 0.01
        hand(again, .leftMouseDown, pressPoint)
        clock += 0.01
        move(again, to: CGPoint(x: 240, y: 200))
        DispatchQueue.drainLookups()
        DispatchQueue.main.runDue()
        clock += 0.01
        move(again, to: edgePoint)
        let hiddenOnSecondArrival = again.previews == 0
        // The first drag's check comes due here and must end without waiting
        // again, leaving the second drag's own check as the only one.
        rest(for: 0.08)
        let oneCheckLeft = DispatchQueue.main.timers.count == 1
        DispatchQueue.main.drain()
        suite.expect(hiddenOnSecondArrival && oneCheckLeft && again.previews == 1,
                     "a release and a new press drop the waiting still check, and the next drag gets its own")

        reset()
        NSScreen.screens = [NSScreen.primary, NSScreen.beside]
        stampsEvents = false
        let unstamped = Host()
        pressAndTrack(unstamped)
        clock += 0.01
        move(unstamped, to: CGPoint(x: 1400, y: 200))
        rest(for: 0.2)
        for step in 1...15 {
            clock += 0.01
            move(unstamped, to: CGPoint(x: 1400 + CGFloat(step) * 2, y: 200))
        }
        let previewedWhileCreeping = unstamped.previews == 1
        send(unstamped, .leftMouseUp, CGPoint(x: 1430, y: 200))
        suite.expect(previewedWhileCreeping && unstamped.placements.count == 1,
                     "events posted with no timestamp are timed by the clock, so creeping onto a seam previews and snaps")

        reset()
        let modifierMove = Host()
        let move = gesture()
        take(modifierMove, move)
        DispatchQueue.drainLookups()
        DispatchQueue.main.runDue()
        carry(modifierMove, move, to: edgePoint)
        let previewedDuringMove = modifierMove.previews == 1
        drop(modifierMove, move, at: edgePoint)
        suite.expect(previewedDuringMove && mainAXWhileHeld == 0 && modifierMove.placedActions == [.rightHalf]
                        && modifierMove.placements == [WindowLayoutFrame(origin: initialFrame.origin,
                                                                         size: initialFrame.size)],
                     "a window carried to an edge by the modifier move previews the zone, snaps on release and keeps its starting frame for Restore")

        reset()
        zoneActions = "right=rightThird"
        let modifierChosen = Host()
        take(modifierChosen, move)
        DispatchQueue.drainLookups()
        carry(modifierChosen, move, to: edgePoint)
        drop(modifierChosen, move, at: edgePoint)
        suite.expect(modifierChosen.placedActions == [.rightThird],
                     "a modifier move dropped on an area set to another placement lands in that placement")

        reset()
        let modifierZoneOff = Host()
        modifierZoneOff.enabledEdgeSnapZones.remove(.right)
        take(modifierZoneOff, move)
        DispatchQueue.drainLookups()
        carry(modifierZoneOff, move, to: edgePoint)
        drop(modifierZoneOff, move, at: edgePoint)
        suite.expect(modifierZoneOff.previews == 0 && modifierZoneOff.placements.isEmpty,
                     "a modifier move dropped on a switched-off zone shows no preview and stays where it was dropped")

        reset()
        let modifierMidScreen = Host()
        take(modifierMidScreen, move)
        DispatchQueue.drainLookups()
        carry(modifierMidScreen, move, to: CGPoint(x: 700, y: 200))
        drop(modifierMidScreen, move, at: CGPoint(x: 700, y: 200))
        suite.expect(modifierMidScreen.previews == 0 && modifierMidScreen.placements.isEmpty
                        && mainAXAfterRelease == 0,
                     "a modifier move released away from every zone leaves the window where it was dropped")

        reset()
        let modifierFlick = Host()
        take(modifierFlick, move, to: edgePoint)
        drop(modifierFlick, move, at: edgePoint)
        suite.expect(modifierFlick.placements.count == 1,
                     "a modifier move flicked to an edge snaps even when the release beats its lookup")

        reset()
        let modifierResize = Host()
        let resize = gesture(.resize([.right]))
        take(modifierResize, resize)
        carry(modifierResize, resize, to: edgePoint)
        drop(modifierResize, resize, at: edgePoint)
        suite.expect(modifierResize.previews == 0 && modifierResize.placements.isEmpty
                        && DispatchQueue.lookup.jobs.isEmpty && lookupQueueAX + mainAXAfterRelease == 0,
                     "a modifier resize dragged to an edge never previews, snaps or asks its app")

        reset()
        let modifierSnapOff = Host()
        let unsnapped = gesture(snapsAtEdges: false)
        take(modifierSnapOff, unsnapped)
        carry(modifierSnapOff, unsnapped, to: edgePoint)
        drop(modifierSnapOff, unsnapped, at: edgePoint)
        suite.expect(modifierSnapOff.previews == 0 && modifierSnapOff.placements.isEmpty,
                     "a modifier move begun while edge snapping is off never snaps")

        reset()
        WindowEdgeSnapSupport.isSystemTilingEnabled = true
        let modifierSystemTiling = Host()
        take(modifierSystemTiling, move)
        DispatchQueue.drainLookups()
        carry(modifierSystemTiling, move, to: edgePoint)
        drop(modifierSystemTiling, move, at: edgePoint)
        suite.expect(modifierSystemTiling.previews == 0 && modifierSystemTiling.placements.isEmpty,
                     "with macOS tiling on, a modifier move does not snap")

        reset()
        let modifierDropped = Host()
        take(modifierDropped, move)
        DispatchQueue.drainLookups()
        carry(modifierDropped, move, to: edgePoint)
        let previewedBeforeDrop = modifierDropped.previews == 1
        modifierDropped.forwardToEdgeSnap(move, .moveGestureDropped)
        DispatchQueue.main.drain()
        let hiddenOnDrop = !modifierDropped.previewShown
        carry(modifierDropped, move, to: CGPoint(x: edgePoint.x, y: 300))
        modifierDropped.forwardToEdgeSnap(move, .up(location: edgePoint, time: clockStart + clock))
        DispatchQueue.main.drain()
        suite.expect(previewedBeforeDrop && hiddenOnDrop && modifierDropped.previews == 1
                        && modifierDropped.placements.isEmpty,
                     "a modifier move the system cuts off mid-drag hides the preview and nothing after it snaps")

        reset()
        let modifierLagging = Host()
        take(modifierLagging, move, to: CGPoint(x: 240, y: 200), windowFollows: false)
        DispatchQueue.drainLookups()
        DispatchQueue.main.runDue()
        for step in 1...6 {
            clock += 0.05
            carry(modifierLagging, move, to: CGPoint(x: 240 + CGFloat(step) * 150, y: 200), windowFollows: false)
        }
        clock += 0.05
        carry(modifierLagging, move, to: edgePoint, windowFollows: false)
        let previewedWhileLagging = modifierLagging.previews == 1
        drop(modifierLagging, move, at: edgePoint)
        suite.expect(previewedWhileLagging && modifierLagging.placedActions == [.rightHalf],
                     "a modifier move previews and snaps even while the window server still shows the window behind the pointer")

        reset()
        let modifierLaggingFlick = Host()
        take(modifierLaggingFlick, move, to: edgePoint, windowFollows: false)
        drop(modifierLaggingFlick, move, at: edgePoint)
        suite.expect(modifierLaggingFlick.placements.count == 1,
                     "a modifier move flicked to an edge snaps when the release beats both its lookup and the window server")

        reset()
        appIgnored = true
        let modifierIgnored = Host()
        take(modifierIgnored, move)
        DispatchQueue.drainLookups()
        carry(modifierIgnored, move, to: edgePoint)
        drop(modifierIgnored, move, at: edgePoint)
        suite.expect(modifierIgnored.previews == 0 && modifierIgnored.placements.isEmpty,
                     "a modifier move of a listed app's window carried in the background never snaps")

        reset()
        let titleBarDuringGesture = Host()
        send(titleBarDuringGesture, .leftMouseDown, pressPoint)
        titleBarDuringGesture.pendingGesture = PendingWindowGesture(
            down: event(.leftMouseDown, at: pressPoint), button: .primary, kind: .move,
            window: Window(pid: processID, id: windowID), app: NSRunningApplication(processIdentifier: processID)!,
            originalFrame: initialFrame, origin: pressPoint, optionClaimsAtPress: nil)
        currentFrame = initialFrame.offsetBy(dx: 40, dy: 0)
        send(titleBarDuringGesture, .leftMouseDragged, CGPoint(x: 240, y: 200))
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        currentFrame = movedToEdge
        send(titleBarDuringGesture, .leftMouseDragged, edgePoint)
        send(titleBarDuringGesture, .leftMouseUp, edgePoint)
        suite.expect(titleBarDuringGesture.previews == 0 && titleBarDuringGesture.placements.isEmpty,
                     "a title bar drag seen while the move gesture holds a press is not tracked toward an edge")

        reset()
        let titleBarDuringMove = Host()
        send(titleBarDuringMove, .leftMouseDown, pressPoint)
        titleBarDuringMove.activeGesture = gesture()
        currentFrame = initialFrame.offsetBy(dx: 40, dy: 0)
        send(titleBarDuringMove, .leftMouseDragged, CGPoint(x: 240, y: 200))
        DispatchQueue.drainLookups()
        DispatchQueue.main.drain()
        currentFrame = movedToEdge
        send(titleBarDuringMove, .leftMouseDragged, edgePoint)
        send(titleBarDuringMove, .leftMouseUp, edgePoint)
        suite.expect(titleBarDuringMove.previews == 0 && titleBarDuringMove.placements.isEmpty,
                     "a title bar drag seen while a move gesture is under way is not tracked toward an edge")

        reset()
        canBePlaced = false
        let modifierUnplaceable = Host()
        take(modifierUnplaceable, move)
        for step in 1...5 {
            DispatchQueue.drainLookups()
            DispatchQueue.main.runDue()
            modifierUnplaceable.edgeSnapLastResolveAt = 0
            clock += 0.1
            carry(modifierUnplaceable, move, to: CGPoint(x: 240 + CGFloat(step) * 200, y: 200))
        }
        carry(modifierUnplaceable, move, to: edgePoint)
        drop(modifierUnplaceable, move, at: edgePoint)
        suite.expect(mainLookupsAfterRelease == 0 && modifierUnplaceable.placements.isEmpty,
                     "a modifier move whose window every lookup turned down is not looked up again at release")

        // Send the chord through the same shared callback as a native drag.
        let chord: CGEventFlags = [.maskControl, .maskCommand]
        func chordDrag(_ host: Host, from start: CGPoint = pressPoint,
                       flags: CGEventFlags = chord) -> (heldPress: Bool, preview: Bool) {
            let pressPassed = hand(host, .leftMouseDown, start, flags: flags)
            hand(host, .leftMouseDragged, CGPoint(x: start.x + 40, y: start.y), flags: flags)
            DispatchQueue.drainLookups()
            DispatchQueue.main.runDue()
            clock += 0.05
            hand(host, .leftMouseDragged, edgePoint, flags: flags)
            return (!pressPassed, host.previewShown)
        }

        reset()
        let tapMove = Host()
        tapMove.pointerTapDemand = [.gesture, .edgeSnap]
        let tapMoveDrag = chordDrag(tapMove)
        let releaseSwallowed = !hand(tapMove, .leftMouseUp, edgePoint, flags: chord)
        DispatchQueue.main.drain()
        suite.expect(tapMoveDrag.heldPress && tapMoveDrag.preview && releaseSwallowed
                        && tapMove.placedActions == [.rightHalf]
                        && tapMove.placements == [WindowLayoutFrame(origin: initialFrame.origin,
                                                                    size: initialFrame.size)],
                     "a chord drag through the gesture tap previews the zone, snaps on release and keeps its starting frame for Restore")

        reset()
        let optionMove = Host()
        optionMove.pointerTapDemand = [.gesture, .edgeSnap]
        let moveBeforeOption = chordDrag(optionMove)
        hand(optionMove, .flagsChanged, edgePoint, flags: chord.union(.maskAlternate))
        let previewHidden = !optionMove.previewShown
        hand(optionMove, .flagsChanged, edgePoint, flags: chord)
        let dropPoint = CGPoint(x: edgePoint.x, y: edgePoint.y + 20)
        hand(optionMove, .leftMouseDragged, dropPoint, flags: chord)
        hand(optionMove, .leftMouseUp, dropPoint, flags: chord)
        DispatchQueue.main.drain()
        suite.expect(moveBeforeOption.heldPress && moveBeforeOption.preview && previewHidden
                     && optionMove.previews == 1 && optionMove.placements.isEmpty,
                     "Option cancels the snap of a modifier move even when released before the mouse")

        for (optionTilingEnabled, releaseBeforePromotion) in [(true, true), (true, false), (false, false)] {
            reset()
            WindowEdgeSnapSupport.optionTilingEnabled = optionTilingEnabled
            let host = Host()
            host.pointerTapDemand = [.gesture, .edgeSnap]
            let withOption = chord.union(.maskAlternate)
            let pressHeld = !hand(host, .leftMouseDown, pressPoint, flags: chord)
            hand(host, .flagsChanged, pressPoint, flags: withOption)
            if releaseBeforePromotion { hand(host, .flagsChanged, pressPoint, flags: chord) }
            let firstStep = CGPoint(x: pressPoint.x + 40, y: pressPoint.y)
            // The tap can receive the release before the main queue handles
            // the start of the move and the steps forwarded by the gesture.
            let waitForRelease = optionTilingEnabled && releaseBeforePromotion
            hand(host, .leftMouseDragged, firstStep, flags: releaseBeforePromotion ? chord : withOption,
                 runQueuedJobs: !waitForRelease)
            if !releaseBeforePromotion { hand(host, .flagsChanged, firstStep, flags: chord) }
            clock += 0.05
            hand(host, .leftMouseDragged, edgePoint, flags: chord, runQueuedJobs: !waitForRelease)
            if !waitForRelease {
                DispatchQueue.drainLookups()
                DispatchQueue.main.drain()
            }
            let previewAtEdge = host.previewShown
            hand(host, .leftMouseUp, edgePoint, flags: chord, runQueuedJobs: false)
            DispatchQueue.main.runDue()
            DispatchQueue.drainLookups()
            DispatchQueue.main.drain()
            if !optionTilingEnabled {
                suite.expect(pressHeld && previewAtEdge && host.placedActions == [.rightHalf],
                             "with macOS Option tiling off, holding Option across the first drag step still previews and snaps")
                continue
            }
            suite.expect(pressHeld && currentFrame == movedToEdge && host.previews == 0 && host.placements.isEmpty,
                         releaseBeforePromotion
                         ? "Option released before the move starts keeps that drag moving freely through the snap zone"
                         : "Option held across the first drag step keeps that drag moving freely through the snap zone")

            let nextPress = CGPoint(x: currentFrame.minX + 20, y: edgePoint.y)
            let nextMove = chordDrag(host, from: nextPress)
            hand(host, .leftMouseUp, edgePoint, flags: chord)
            DispatchQueue.main.drain()
            suite.expect(nextMove.heldPress && nextMove.preview && host.placedActions == [.rightHalf],
                         "the next modifier move can snap the same window after Option interrupted the previous press")
        }

        reset()
        let tapResize = Host()
        tapResize.pointerTapDemand = [.gesture, .edgeSnap]
        let tapResizeDrag = chordDrag(tapResize, flags: chord.union(.maskShift))
        hand(tapResize, .leftMouseUp, edgePoint, flags: chord.union(.maskShift))
        DispatchQueue.main.drain()
        suite.expect(tapResizeDrag.heldPress && !tapResizeDrag.preview && tapResize.placements.isEmpty
                        && mainAXWhileHeld + lookupQueueAX + mainAXAfterRelease == 0,
                     "a resize chord through the gesture tap never previews, snaps or asks for the window's server ID")

        reset()
        let tapSnapOff = Host()
        tapSnapOff.pointerTapDemand = .gesture
        let tapSnapOffDrag = chordDrag(tapSnapOff)
        hand(tapSnapOff, .leftMouseUp, edgePoint, flags: chord)
        DispatchQueue.main.drain()
        suite.expect(tapSnapOffDrag.heldPress && !tapSnapOffDrag.preview && tapSnapOff.placements.isEmpty
                        && mainAXWhileHeld + lookupQueueAX + mainAXAfterRelease == 0,
                     "a chord drag while edge snapping is off moves the window without snapping or asking for its server ID")

        reset()
        let tapClick = Host()
        tapClick.pointerTapDemand = [.gesture, .edgeSnap]
        hand(tapClick, .leftMouseDown, pressPoint, flags: chord)
        hand(tapClick, .leftMouseUp, pressPoint, flags: chord)
        DispatchQueue.main.drain()
        suite.expect(tapClick.replayedClicks == 1 && mainAXWhileHeld + mainAXAfterRelease == 0,
                     "a plain chord click is handed back without asking for the window's server ID")

        reset()
        windowIDReadable = false
        let tapNoID = Host()
        tapNoID.pointerTapDemand = [.gesture, .edgeSnap]
        let tapNoIDDrag = chordDrag(tapNoID)
        hand(tapNoID, .leftMouseUp, edgePoint, flags: chord)
        DispatchQueue.main.drain()
        suite.expect(!tapNoIDDrag.preview && tapNoID.placements.isEmpty,
                     "a chord drag whose window has no readable server ID moves without snapping")

        reset()
        let tapCutOff = Host()
        tapCutOff.pointerTapDemand = [.gesture, .edgeSnap]
        let tapCutOffDrag = chordDrag(tapCutOff)
        _ = tapCutOff.handlePointerTapEvent(proxy: nil, type: .tapDisabledByTimeout, event: CGEvent(source: nil)!)
        DispatchQueue.main.runDue()
        let hiddenOnCutOff = !tapCutOff.previewShown
        hand(tapCutOff, .leftMouseUp, edgePoint, flags: chord)
        DispatchQueue.main.drain()
        suite.expect(tapCutOffDrag.preview && hiddenOnCutOff && tapCutOff.placements.isEmpty,
                     "a chord drag the system cuts off through the gesture tap hides the preview and never snaps")
    }
}
