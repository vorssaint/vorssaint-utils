// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices

/// Production activation and bridge bodies run against transports that never
/// activate an app or post input. Native window ordering is validated separately.
enum SwitcherActivationTests {
    /// An activation lane the test drains itself, so the remote Accessibility
    /// steps stay inspectable instead of running on a real queue.
    final class DeferredQueue {
        var pending: [() -> Void] = []
        func async(execute work: @escaping () -> Void) { pending.append(work) }
        func drain() {
            while !pending.isEmpty {
                let work = pending.removeFirst()
                work()
            }
        }
        func reset() { pending.removeAll() }
    }

    /// The production cancellation guard installs monitors here. Emitting an
    /// event invokes their actual handlers without posting input to the system.
    final class InputEvent {
        typealias EventTypeMask = NSEvent.EventTypeMask
        let type: NSEvent.EventType
        let timestamp: TimeInterval
        let cgEvent: CGEvent?
        static var global: [UUID: (EventTypeMask, (InputEvent) -> Void)] = [:]
        static var local: [UUID: (EventTypeMask, (InputEvent) -> InputEvent?)] = [:]

        init(_ type: NSEvent.EventType, timestamp: TimeInterval = .greatestFiniteMagnitude,
             sourcePID: pid_t = 0) {
            self.type = type
            self.timestamp = timestamp
            let event = CGEvent(source: nil)
            event?.setIntegerValueField(.eventSourceUnixProcessID, value: Int64(sourcePID))
            cgEvent = event
        }
        static func addGlobalMonitorForEvents(matching mask: EventTypeMask,
                                              handler: @escaping (InputEvent) -> Void) -> Any? {
            let token = UUID()
            global[token] = (mask, handler)
            return token
        }
        static func addLocalMonitorForEvents(matching mask: EventTypeMask,
                                             handler: @escaping (InputEvent) -> InputEvent?) -> Any? {
            let token = UUID()
            local[token] = (mask, handler)
            return token
        }
        static func removeMonitor(_ monitor: Any) {
            guard let token = monitor as? UUID else { return }
            global[token] = nil
            local[token] = nil
        }
        @discardableResult
        static func emit(_ event: InputEvent, locally: Bool = false) -> InputEvent? {
            let mask = EventTypeMask(rawValue: 1 << event.type.rawValue)
            if locally {
                return local.values.filter { $0.0.contains(mask) }
                    .reduce(Optional(event)) { current, monitor in current.flatMap(monitor.1) }
            }
            global.values.filter { $0.0.contains(mask) }.forEach { $0.1(event) }
            return event
        }
    }

    static var events: [String] = []
    static var records: [[UInt8]] = []
    static var frontOptions: [UInt32] = []
    static var canRaise = true
    static var generationAfterFocus: UInt64?

    final class App {
        static let current = App(processIdentifier: 1)!
        static var executablePaths: [pid_t: String] = [:]
        static var names: [pid_t: String] = [:]
        static var bundleIdentifiers: [pid_t: String] = [:]
        static var hiddenPIDs: Set<pid_t> = []
        let processIdentifier: pid_t
        var executableURL: URL? { Self.executablePaths[processIdentifier].map { URL(fileURLWithPath: $0) } }
        var localizedName: String? { Self.names[processIdentifier] }
        var bundleIdentifier: String? { Self.bundleIdentifiers[processIdentifier] }
        var isHidden: Bool { Self.hiddenPIDs.contains(processIdentifier) }
        var isTerminated = false
        init?(processIdentifier: pid_t) {
            guard processIdentifier > 0 else { return nil }
            self.processIdentifier = processIdentifier
        }
        func unhide() { events.append("unhide") }
        @discardableResult func activate(from: App, options: NSApplication.ActivationOptions) -> Bool {
            events.append("activate:\(processIdentifier):\(options.contains(.activateAllWindows))")
            return true
        }
        @discardableResult func activate(options: NSApplication.ActivationOptions) -> Bool { false }
    }
    enum Handoff {
        static func yield(to app: App) { events.append("yield:\(app.processIdentifier)") }
    }
    enum Activator {
        enum NSApp {
            static let windows: [NSWindow] = []
            static func activate(ignoringOtherApps: Bool) { events.append("activate-own") }
        }
        typealias DispatchQueue = Queue
        typealias NSWorkspace = Workspace
        typealias NSRunningApplication = App
        typealias ActivationHandoff = Handoff
        typealias SpaceWindowBridge = Bridge
        /// The activation's write lane, drained by the test.
        static let activationAXQueue = DeferredQueue()
        /// The activation's main-thread hop, drained by the test.
        static let activationMainQueue = DeferredQueue()
        static var focusedID: CGWindowID? = 66
        static var currentGeneration: UInt64 = 1
        static var frontmostPID: pid_t? = 20
        /// Whether the app cannot describe the target window at all.
        static var targetResolutionFails = false
        enum Permissions {
            static let shared = Session()
            final class Session {
                var accessibility = true
            }
        }
        static func isCurrentActivation(_ generation: UInt64) -> Bool {
            currentGeneration == generation
        }
        static func readFocusWindows(for ownerPID: pid_t, completion: @escaping (CGWindowID?, Set<CGWindowID>) -> Void) {
            let focused = Activator.focusedWindowID(for: ownerPID)
            Bridge.beforeFocusReply?()
            completion(focused, Bridge.listedWindows)
        }
        static func focusedWindowID(for pid: pid_t) -> CGWindowID? { focusedID }
        /// The per-window attribute read the compiled activation ends up
        /// calling. The test build compiles the real caller, so this stand-in
        /// performs the same read the production wrapper does.
        static func minimizedState(of axWindow: AXUIElement) -> Bool? {
            SwitcherActivationTargetWindow.minimizedState(of: axWindow)
        }
        /// The target window of one activation, resolved once and shared.
        static func makeTarget(windowID: CGWindowID) -> SwitcherActivationTargetWindow {
            SwitcherActivationTargetWindow(windowID: windowID) {
                guard !targetResolutionFails else { return nil }
                let element = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
                AXUIElementSetMessagingTimeout(element, Float(0.05))
                return element
            }
        }
        static func isActivationTargetFrontmost(_ app: App, windowOwnerPID: pid_t) -> Bool {
            guard let frontmostPID else { return false }
            if frontmostPID == app.processIdentifier || frontmostPID == windowOwnerPID { return true }
            guard let bundleIdentifier = app.bundleIdentifier,
                  let frontmostBundleIdentifier = App.bundleIdentifiers[frontmostPID] else { return false }
            return frontmostBundleIdentifier == bundleIdentifier
        }
        @discardableResult static func prepareWindowForActivation(windowID: CGWindowID,
                                                                   pid: pid_t,
                                                                   generation: UInt64? = nil) -> Bool { true }
        @discardableResult static func focusWindow(windowID: CGWindowID,
                                                   pid: pid_t,
                                                   makeAppFrontmost: Bool = true,
                                                   generation: UInt64? = nil,
                                                   writeGuard: SwitcherActivationWriteGuard? = nil) -> Bool {
            events.append("raise:\(windowID):\(pid):\(makeAppFrontmost)")
            if let nextGeneration = SwitcherActivationTests.generationAfterFocus {
                currentGeneration = nextGeneration
                SwitcherActivationTests.generationAfterFocus = nil
            }
            return canRaise
        }
    }
    enum Bridge {
        typealias NSRunningApplication = App
        typealias WindowActivator = Activator
        typealias NSWorkspace = Workspace
        typealias DispatchQueue = Queue
        static var processForPID: ((pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus)?
        static var setFrontProcess: ((UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError)?
        static var postEventRecord: ((UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError)?
        static var needsFocusPress = false
        static var listedWindows: Set<CGWindowID> = [66, 77]
        static var beforeFocusReply: (() -> Void)?
        /// The window server's answer for a window, when it has one.
        static var windowServerMinimizedState: ((CGWindowID) -> Bool?)?
        /// The windows the window server was asked about.
        static var windowServerMinimizedReads: [CGWindowID] = []
        static func minimizedState(of windowID: CGWindowID) -> Bool? {
            windowServerMinimizedReads.append(windowID)
            return windowServerMinimizedState?(windowID)
        }
    }

    /// The production hidden-Space raise and source staging methods run with
    /// inert elements. Only the orchestration is tested; macOS travel is not.
    enum HiddenSpaceActivator {
        static let activationAXQueue = DeferredQueue()
        final class Element: NSObject {
            let pid: pid_t
            let windowID: CGWindowID?
            init(pid: pid_t, windowID: CGWindowID? = nil) {
                self.pid = pid
                self.windowID = windowID
            }
        }
        typealias AXUIElement = Element
        final class AXObserver {}
        struct SwitcherActivationTargetWindow {
            let window: Element
            func element() -> Element? { window }
        }
        typealias NSWorkspace = SwitcherActivationTests.Workspace
        struct PermissionState { var accessibility = true }
        enum Permissions { static var shared = PermissionState() }
        enum SpaceWindowBridge {
            static var hiddenWindows: Set<CGWindowID> = []
            static var fronts = true
            static func frontWindow(_ windowID: CGWindowID, ownerPID: pid_t, sendPress: Bool) -> Bool {
                transportEvents.append("front:\(windowID):\(ownerPID):\(sendPress)")
                return fronts
            }
            static func isParkedOnHiddenSpace(_ windowID: CGWindowID) -> Bool {
                hiddenWindows.contains(windowID)
            }
        }
        static var transportEvents: [String] = []
        static var missingWindows: Set<CGWindowID> = []
        static var minimizedWindows: Set<CGWindowID> = []
        static var raiseResult: AXError = .success
        static var currentGeneration: UInt64 = 1
        static var afterRead: (() -> Void)?
        static var afterWrite: (() -> Void)?
        static var observerCreationResult: AXError = .success
        static var observerRegistrationResult: AXError = .success
        static var afterObserverCreation: (() -> Void)?
        static var afterObserverRegistration: (() -> Void)?
        static var observerCompletion: UnsafeMutablePointer<Bool>?

        static func reset() {
            activationAXQueue.reset()
            Permissions.shared = PermissionState()
            SpaceWindowBridge.hiddenWindows = []
            SpaceWindowBridge.fronts = true
            transportEvents = []
            missingWindows = []
            minimizedWindows = []
            raiseResult = .success
            currentGeneration = 1
            afterRead = nil
            afterWrite = nil
            observerCreationResult = .success
            observerRegistrationResult = .success
            afterObserverCreation = nil
            afterObserverRegistration = nil
            observerCompletion = nil
            // The staging path asks who is in front; no app of this fixture is.
            Workspace.shared.frontmostApplication = App(processIdentifier: 99)
        }
        static func isCurrentActivation(_ generation: UInt64) -> Bool { currentGeneration == generation }
        static func AXIsProcessTrusted() -> Bool { Permissions.shared.accessibility }
        /// Visibility is the window server's answer, which this fixture does
        /// not model: staging treats the target as not visibly focused.
        static func windowIsVisiblyFocused(windowID: CGWindowID,
                                          pid: pid_t,
                                          window: Element) -> Bool { false }
        static func AXUIElementCreateApplication(_ pid: pid_t) -> Element {
            transportEvents.append("app:\(pid)")
            return Element(pid: pid)
        }
        @discardableResult
        static func AXUIElementSetMessagingTimeout(_ element: Element, _ timeout: Float) -> AXError {
            transportEvents.append("timeout:\(element.pid)")
            return .success
        }
        static var afterLookup: (() -> Void)?
        static func axElement(windowID: CGWindowID, in app: Element, pid: pid_t? = nil,
                              searchesLonger: Bool = false, isCancelled: () -> Bool = { false }) -> Element? {
            let mode = pid.map { (searchesLonger ? "longer:" : "remote:") + "\($0)" } ?? "published"
            transportEvents.append("resolve:\(windowID):\(app.pid):\(mode)")
            afterLookup?()
            guard !isCancelled(), !missingWindows.contains(windowID) else { return nil }
            return Element(pid: app.pid, windowID: windowID)
        }
        static func AXUIElementCopyAttributeValue(_ element: Element, _ attribute: CFString,
                                                  _ value: UnsafeMutablePointer<CFTypeRef?>) -> AXError {
            transportEvents.append("read:\(element.windowID ?? 0):\(attribute)")
            defer { afterRead?() }
            guard attribute as String == kAXMinimizedAttribute as String,
                  let windowID = element.windowID else { return .attributeUnsupported }
            value.pointee = NSNumber(value: minimizedWindows.contains(windowID))
            return .success
        }
        @discardableResult
        static func AXUIElementSetAttributeValue(_ element: Element, _ attribute: CFString,
                                                 _ value: CFTypeRef) -> AXError {
            transportEvents.append("set:\(element.windowID ?? 0):\(attribute)")
            if attribute as String == kAXMinimizedAttribute as String {
                observerCompletion?.pointee = true
            }
            afterWrite?()
            return .success
        }
        @discardableResult
        static func AXUIElementPerformAction(_ element: Element, _ action: CFString) -> AXError {
            transportEvents.append("action:\(element.windowID ?? 0):\(action)")
            afterWrite?()
            return raiseResult
        }
        static func AXObserverCreate(_ pid: pid_t,
                                     _ callback: (AXObserver, Element, CFString, UnsafeMutableRawPointer?) -> Void,
                                     _ observer: UnsafeMutablePointer<AXObserver?>) -> AXError {
            transportEvents.append("observer:create")
            observer.pointee = observerCreationResult == .success ? AXObserver() : nil
            afterObserverCreation?()
            return observerCreationResult
        }
        static func AXObserverAddNotification(_ observer: AXObserver, _ window: Element,
                                              _ notification: CFString,
                                              _ completion: UnsafeMutableRawPointer?) -> AXError {
            transportEvents.append("observer:register")
            if observerRegistrationResult == .success {
                observerCompletion = completion?.assumingMemoryBound(to: Bool.self)
            }
            afterObserverRegistration?()
            return observerRegistrationResult
        }
        static func AXObserverGetRunLoopSource(_ observer: AXObserver) -> Int { 1 }
        static func CFRunLoopAddSource(_ loop: CFRunLoop?, _ source: Int, _ mode: CFRunLoopMode) {
            transportEvents.append("observer:attach")
        }
        static func CFRunLoopRemoveSource(_ loop: CFRunLoop?, _ source: Int, _ mode: CFRunLoopMode) {
            transportEvents.append("observer:detach")
        }
        static func AXObserverRemoveNotification(_ observer: AXObserver, _ window: Element,
                                                 _ notification: CFString) {
            transportEvents.append("observer:remove")
            observerCompletion = nil
        }
    }
    final class Workspace {
        static let shared = Workspace()
        static let didActivateApplicationNotification = NSWorkspace.didActivateApplicationNotification
        static let applicationUserInfoKey = NSWorkspace.applicationUserInfoKey
        let notificationCenter = NotificationCenter()
        var frontmostApplication = App(processIdentifier: 20)
    }
    final class Queue {
        static let main = Queue()
        var pending: [() -> Void] = []
        func asyncAfter(deadline: DispatchTime, execute work: @escaping () -> Void) {
            pending.append(work)
        }
        func finish() {
            let work = pending
            pending = []
            work.forEach { $0() }
        }
    }
    static func reset(raise: Bool = true, front: CGError = .success, down: CGError = .success, up: CGError = .success) {
        events = []; records = []; frontOptions = []; canRaise = raise
        Bridge.needsFocusPress = false
        Bridge.listedWindows = [66, 77]
        Bridge.beforeFocusReply = nil
        generationAfterFocus = nil
        Activator.currentGeneration = 1
        Activator.frontmostPID = 20
        Activator.targetResolutionFails = false
        Activator.Permissions.shared.accessibility = true
        Activator.activationAXQueue.reset()
        Activator.activationMainQueue.reset()
        Bridge.windowServerMinimizedState = nil
        Bridge.windowServerMinimizedReads = []
        Queue.main.pending = []; Activator.focusedID = 66
        Workspace.shared.frontmostApplication = App(processIdentifier: 20)
        App.executablePaths = [:]; App.names = [:]; App.bundleIdentifiers = [:]; App.hiddenPIDs = []
        Bridge.processForPID = { pid, _ in events.append("owner:\(pid)"); return noErr }
        Bridge.setFrontProcess = { _, id, options in
            events.append("front:\(id)"); frontOptions.append(options); return front
        }
        Bridge.postEventRecord = { _, bytes in
            events.append("event:\(bytes[8])")
            records.append(Array(UnsafeBufferPointer(start: bytes, count: 0x100)))
            return bytes[8] == 1 ? down : up
        }
    }
    static func run(_ suite: TestSuite) {
        let app = App(processIdentifier: 20)!
        let windowPlan = SwitcherSupport.activationPlan(targetsSpecificWindow: true)
        func select(owner: pid_t = 20) { Activator.activateApp(app, plan: windowPlan, windowID: 77, windowOwnerPID: owner) }
        reset(); select()
        suite.expect(events == ["owner:20", "front:77", "event:1", "raise:77:20:false"],
                     "a delivered window selection raises the exact window without activating every sibling")
        suite.expect(frontOptions == [0x200], "intentional window activation keeps its user-generated front request")
        // The press that makes the window key must name the window and aim far
        // past its bottom-right: a point near the frame's corner hits the resize
        // border, and some apps turn a NaN point into their top-left corner.
        // Compatibility layers must skip this input path altogether.
        let windowIDBytes = withUnsafeBytes(of: CGWindowID(77).littleEndian, Array.init)
        let farPointBytes = withUnsafeBytes(of: CGPoint(x: 300_000, y: 300_000), Array.init)
        suite.expect(records.count == 1 && records.allSatisfy { record in
            record[0x04] == 0xf8 && record[0x3a] == 0x10
                && Array(record[0x3c..<0x40]) == windowIDBytes
                && Array(record[0x20..<0x30]) == farPointBytes
        }, "the key-making press names the window and points far past its bottom-right")
        suite.expect(records.map { $0[0x08] } == [1], "the key-making event is a lone press with no release")
        reset(raise: false); select()
        suite.expect(events.contains("activate:20:false"), "a window lost by Accessibility retains cooperative recovery")
        reset(front: .failure); select()
        suite.expect(!events.contains("event:1") && events.contains("activate:20:false"), "a refused front request uses the previous activation path")
        for down in [CGError.success, .failure] {
            reset(down: down); select()
            suite.expect(events.contains("activate:20:false") == (down != .success),
                         "a refused press triggers recovery")
            suite.expect(!events.contains("event:2"), "no release is ever posted")
        }
        reset(); Bridge.postEventRecord = nil; select()
        suite.expect(!events.contains("front:77") && events.contains("activate:20:false"), "missing event transport cannot claim success")
        reset(); Bridge.postEventRecord = nil
        suite.expect(Bridge.frontWindow(77, ownerPID: 20, sendPress: false)
                     && events == ["owner:20", "front:77"] && frontOptions == [0x200],
                     "direct Space travel targets the window without requiring or posting a mouse press")
        reset(); Bridge.setFrontProcess = nil; select()
        suite.expect(events.contains("activate:20:false"), "missing front transport recovers")
        reset(); Bridge.processForPID = { _, _ in -1 }; select()
        suite.expect(events.contains("activate:20:false"), "missing process identity recovers")
        reset(); select(owner: 30)
        suite.expect(events.prefix(3) == ["yield:20", "activate:20:false", "owner:30"],
                     "host menus are activated before fronting an accessory owner's window")
        suite.expect(events.last == "raise:77:30:false", "helper window focusing does not replace host activation")
        // Unhiding an app that is not hidden raises every one of its windows.
        reset(); _ = Activator.activateSource(pid: 20, windowID: nil, windowOwnerPID: nil)
        suite.expect(events == ["yield:20", "activate:20:false"],
                     "returning to a visible source without a saved window raises none of its other windows")
        reset(); App.hiddenPIDs = [20]
        _ = Activator.activateSource(pid: 20, windowID: 77, windowOwnerPID: 20)
        suite.expect(events.first == "unhide" && events.contains("front:77"), "a hidden source is shown again before its window returns")
        reset(); _ = Activator.activateSource(pid: 20, windowID: 77, windowOwnerPID: 20)
        suite.expect(!events.contains("activate:20:true") && events.contains("front:77"), "returning to an identified source still selects its window")
        reset(); Activator.activateApp(app, plan: SwitcherSupport.activationPlan(targetsSpecificWindow: false))
        suite.expect(events == ["yield:20", "activate:20:true"], "explicit app selection still brings all its windows forward")
        for cancel in [false, true] {
            reset()
            Workspace.shared.frontmostApplication = App(processIdentifier: 10)
            let guardToken = SwitcherActivationWriteGuard()
            let state = Activator.SwitcherAppActivationRetryState(targetPID: 20)
            let plan = SwitcherSupport.activationPlan(targetsSpecificWindow: false)
            Activator.scheduleAppActivationRetries(targetPID: 20, sourcePID: 10, plan: plan,
                                                   state: state, generation: 1, writeGuard: guardToken,
                                                   delays: [0.18, 0.38, 0.68])
            Queue.main.pending.removeFirst()()
            suite.expect(events == ["yield:20", "activate:20:true"], "a stalled fullscreen app switch retries")
            events = []
            if cancel { guardToken.invalidate() }
            Queue.main.finish()
            suite.expect(!state.isActive && events.count == (cancel ? 0 : 4),
                         "input stops remaining retries even while the fullscreen source stays frontmost")
        }
        reset(); let restored = Activator.activateSource(pid: -1, windowID: nil, windowOwnerPID: nil)
        suite.expect(!restored && events.isEmpty, "an exited source cannot receive restoration")

        for path in ["/usr/local/bin/wine64-preloader",
                     "/Applications/Game.app/Contents/MacOS/wine64-preloader",
                     "/Users/u/Library/Bottles/winetemp-8f3a21/Game"] {
            reset(); App.executablePaths[20] = path
            select()
            suite.expect(events == ["owner:20", "front:77", "raise:77:20:false"] && records.isEmpty,
                         "Wine receives exact-window activation without a mouse press: \(path)")
            select()
            suite.expect(records.isEmpty, "a repeated focus pass never injects a game mouse button")
        }
        reset(); App.names[20] = "wine-preloader"
        Bridge.postEventRecord = nil
        select()
        suite.expect(events.contains("front:77") && !events.contains("activate:20:false") && records.isEmpty,
                     "Wine can be focused without an event transport when only its process name is known")
        reset(raise: false); App.executablePaths[30] = "/usr/local/bin/wine64-preloader"
        select(owner: 30)
        suite.expect(events.contains("activate:20:false") && records.isEmpty,
                     "a Wine window owner retains cooperative recovery without clicking, even under a native host")
        reset(front: .failure); App.names[20] = "wine-preloader"
        select()
        suite.expect(events.contains("activate:20:false") && records.isEmpty,
                     "a failed Wine front request falls back to app activation without a mouse event")
        runGenerationContracts(suite)
        runFrontWindowPress(suite)
        runFocusWithoutRaisePress(suite)
        runInputCancellationContracts(suite)
        runCancelledWriteContracts(suite)
        runRestoreCancellationContracts(suite)
        runActivationBaselineContracts(suite)
        runHiddenSpaceContracts(suite)
        runFocusWithoutRaise(suite)
        runDesktopFocusRestore(suite)
    }

    /// The guarded path a real switch takes: remote Accessibility focus and the
    /// cooperative fallback run on the activation's own lanes, and every step
    /// rechecks the generation that asked for it.
    private static func runGenerationContracts(_ suite: TestSuite) {
        let app = App(processIdentifier: 20)!
        let windowPlan = SwitcherSupport.activationPlan(targetsSpecificWindow: true)
        func select(owner: pid_t = 20, generation: UInt64 = 1) {
            Activator.activateApp(app,
                                  plan: windowPlan,
                                  windowID: 77,
                                  windowOwnerPID: owner,
                                  generation: generation)
        }
        func selectWithoutGeneration(owner: pid_t = 20) {
            Activator.activateApp(app, plan: windowPlan, windowID: 77, windowOwnerPID: owner)
        }
        func drainAll() {
            Activator.activationAXQueue.drain()
            Activator.activationMainQueue.drain()
        }

        reset(); select()
        suite.expect(events == ["owner:20", "front:77", "event:1"]
                        && Activator.activationAXQueue.pending.count == 1,
                     "exact-window routing returns before remote Accessibility focus")
        Activator.activationAXQueue.drain()
        suite.expect(events == ["owner:20", "front:77", "event:1", "raise:77:20:false"],
                     "the activation lane raises the exact window once it runs")

        reset(); selectWithoutGeneration()
        suite.expect(events == ["owner:20", "front:77", "event:1", "raise:77:20:false"]
                        && Activator.activationAXQueue.pending.isEmpty,
                     "an unguarded legacy exact-window call preserves synchronous focus")
        reset(raise: false); selectWithoutGeneration()
        suite.expect(events.filter { $0 == "raise:77:20:false" }.count == 2
                        && events.contains("activate:20:false")
                        && Activator.activationAXQueue.pending.isEmpty,
                     "an unguarded legacy focus failure preserves synchronous cooperative recovery")

        reset(raise: false); select()
        suite.expect(!events.contains("activate:20:false")
                        && Activator.activationAXQueue.pending.count == 1,
                     "a selected window defers Accessibility focus before considering recovery")
        Activator.activationAXQueue.drain()
        suite.expect(events.contains("raise:77:20:false")
                        && Activator.activationMainQueue.pending.count == 1,
                     "failed exact-window focus queues cooperative recovery")
        Activator.activationMainQueue.drain()
        suite.expect(events.contains("activate:20:false"),
                     "a window lost by Accessibility retains cooperative recovery")

        reset(raise: false); select()
        generationAfterFocus = 2
        Activator.activationAXQueue.drain()
        suite.expect(Activator.activationMainQueue.pending.isEmpty
                        && !events.contains("activate:20:false"),
                     "a newer switch during remote focus cancels stale cooperative recovery")
        reset(raise: false); select()
        Activator.activationAXQueue.drain()
        Activator.currentGeneration = 2
        Activator.activationMainQueue.drain()
        suite.expect(!events.contains("activate:20:false"),
                     "a newer switch before main-thread recovery prevents stale activation")
        reset(raise: false); select()
        Activator.activationAXQueue.drain()
        Activator.frontmostPID = 99
        Activator.activationMainQueue.drain()
        suite.expect(!events.contains("activate:20:false"),
                     "a manual foreground change suppresses delayed cooperative activation")
        reset(raise: false); App.bundleIdentifiers[20] = "com.example.host"
        App.bundleIdentifiers[21] = "com.example.host"
        select()
        Activator.activationAXQueue.drain()
        Activator.frontmostPID = 21
        Activator.activationMainQueue.drain()
        suite.expect(events.contains("activate:20:false"),
                     "a same-bundle frontmost process remains a valid activation target")
        reset(raise: false); select(owner: 30)
        Activator.activationAXQueue.drain()
        Activator.frontmostPID = 30
        Activator.activationMainQueue.drain()
        suite.expect(events.contains("activate:20:false"),
                     "an accessory owner remains a valid frontmost target for host recovery")
        reset(); select()
        Activator.currentGeneration = 2
        Activator.activationAXQueue.drain()
        suite.expect(!events.contains("raise:77:20:false"),
                     "deferred Accessibility focus checks the activation generation before starting")
        drainAll()
        reset()
    }

    private static func runInputCancellationContracts(_ suite: TestSuite) {
        let missing = SwitcherActivationWriteGuard()
        Activator.activateOwnWindow(77, writeGuard: missing)
        suite.expect(missing.cancelBeforeWrite() && !missing.activation.carriesSelectionForward,
                     "a vanished own-process window leaves activation unwritten and cannot seed a queued shortcut")
        let app = App(processIdentifier: 20)!
        let plan = SwitcherSupport.activationPlan(targetsSpecificWindow: true)
        func select(_ writeGuard: SwitcherActivationWriteGuard) {
            Activator.activateApp(app, plan: plan, windowID: 77, windowOwnerPID: 20,
                                  generation: 1, writeGuard: writeGuard)
        }

        for locally in [false, true] {
            for type: NSEvent.EventType in [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown] {
                reset()
                let writeGuard = SwitcherActivationWriteGuard()
                select(writeGuard)
                let beforeInput = events
                let event = InputEvent(type)
                let forwarded = InputEvent.emit(event, locally: locally)
                Activator.activationAXQueue.drain()
                Activator.activationMainQueue.drain()
                suite.expect(!writeGuard.isActive && Activator.currentGeneration == 1
                                && events == beforeInput && forwarded === event,
                             "new user input cancels queued focus without swallowing the event or requiring a new switch")
            }
        }

        for event in [InputEvent(.keyDown, timestamp: 0),
                      InputEvent(.keyDown, sourcePID: ProcessInfo.processInfo.processIdentifier),
                      InputEvent(.flagsChanged), InputEvent(.mouseMoved)] {
            reset()
            let writeGuard = SwitcherActivationWriteGuard()
            select(writeGuard)
            InputEvent.emit(event)
            Activator.activationAXQueue.drain()
            suite.expect(writeGuard.isActive && events.contains("raise:77:20:false"),
                         "the selecting event, our synthetic travel and modifier releases preserve deferred focus")
        }

        reset(raise: false)
        let writeGuard = SwitcherActivationWriteGuard()
        select(writeGuard)
        Activator.activationAXQueue.drain()
        InputEvent.emit(InputEvent(.keyDown))
        Activator.activationMainQueue.drain()
        suite.expect(!events.contains("activate:20:false"),
                     "typing before queued cooperative recovery keeps the user's new selection")
        reset()

        let monitorCount = InputEvent.global.count + InputEvent.local.count
        var temporary: SwitcherActivationWriteGuard? = SwitcherActivationWriteGuard()
        suite.expect(temporary?.isActive == true
                        && InputEvent.global.count + InputEvent.local.count == monitorCount + 2,
                     "one pending activation owns its two input monitors")
        temporary = nil
        suite.expect(InputEvent.global.count + InputEvent.local.count == monitorCount,
                     "finishing the last activation pass removes both monitors")
    }

    private static func runCancelledWriteContracts(_ suite: TestSuite) {
        typealias AX = HiddenSpaceActivator
        let plan = SwitcherSupport.activationPlan(targetsSpecificWindow: true)
        func writes() -> [String] {
            AX.transportEvents.filter { $0.hasPrefix("set:") || $0.hasPrefix("action:") }
        }
        func perform(_ operation: Int, _ writeGuard: SwitcherActivationWriteGuard) {
            switch operation {
            case 0:
                _ = AX.prepareWindowForActivation(windowID: 77, pid: 20, generation: 1,
                                                  writeGuard: writeGuard)
            case 1:
                _ = AX.focusWindow(windowID: 77, pid: 20, generation: 1, writeGuard: writeGuard)
            default:
                _ = AX.stageSourceBehindTargetIfNeeded(targetWindowID: 77, targetPID: 20,
                                                       targetWindowOwnerPID: 20, sourcePID: 10,
                                                       sourceWindowID: 55, sourceWindowOwnerPID: 10,
                                                       activationPlan: plan, generation: 1,
                                                       writeGuard: writeGuard)
            }
        }

        for operation in 0..<3 {
            AX.reset()
            let active = SwitcherActivationWriteGuard()
            perform(operation, active)
            suite.expect(!writes().isEmpty,
                         "uninterrupted preparation, focus and staging retain their window writes")
            if operation == 0 {
                suite.expect(!active.cancelBeforeWrite(), "completed preparation keeps the recorded selection")
            }

            AX.reset()
            let resolving = SwitcherActivationWriteGuard()
            AX.afterLookup = resolving.invalidate
            perform(operation, resolving)
            AX.afterLookup = nil
            if operation == 0 {
                suite.expect(resolving.cancelBeforeWrite(), "cancelled lookup leaves the selection provisional")
            }
            suite.expect(!resolving.isActive && writes().isEmpty && !AX.transportEvents.contains { $0.hasPrefix("read:") },
                         "cancelling during resolution skips follow-up AX reads and writes")

            AX.reset()
            let cancelled = SwitcherActivationWriteGuard()
            AX.afterRead = { InputEvent.emit(InputEvent(.leftMouseDown)) }
            perform(operation, cancelled)
            suite.expect(!cancelled.isActive && writes().isEmpty,
                         "a click during an AX read cancels every subsequent preparation, focus or staging write")

            AX.reset()
            let interrupted = SwitcherActivationWriteGuard()
            AX.afterWrite = { InputEvent.emit(InputEvent(.keyDown)) }
            perform(operation, interrupted)
            suite.expect(!interrupted.isActive && writes().count == 1,
                         "new input during an AX write stops the remaining writes in the pass")
        }

        AX.reset()
        let stagingGuard = SwitcherActivationWriteGuard()
        AX.scheduleSourceStaging(targetWindowID: 77, targetPID: 20, targetWindowOwnerPID: 20,
                                 sourcePID: 10, sourceWindowID: 55, sourceWindowOwnerPID: 10,
                                 activationPlan: plan, generation: 1, writeGuard: stagingGuard,
                                 stagingState: SwitcherSourceStagingState(generation: 1),
                                 observedFrontmostPID: nil)
        suite.expect(AX.activationAXQueue.pending.count == 1, "source staging waits on the write queue")
        InputEvent.emit(InputEvent(.leftMouseDown))
        AX.activationAXQueue.drain()
        suite.expect(AX.transportEvents.isEmpty, "a newer selection cancels staging before even resolving its windows")
        AX.reset()
    }

    private static func runRestoreCancellationContracts(_ suite: TestSuite) {
        typealias AX = HiddenSpaceActivator
        let window = AX.Element(pid: 20, windowID: 77)
        func restore(_ writeGuard: SwitcherActivationWriteGuard) -> Bool {
            AX.restoreWindowBeforeFocus(window, pid: 20, generation: 1, writeGuard: writeGuard)
        }
        func restored() -> Bool { AX.transportEvents.contains("set:77:AXMinimized") }

        for registration in [AXError.success, .notificationUnsupported] {
            for cancellation in 0..<2 {
                AX.reset()
                let writeGuard = SwitcherActivationWriteGuard()
                AX.observerRegistrationResult = registration
                AX.afterObserverRegistration = {
                    if cancellation == 0 { AX.currentGeneration = 2 }
                    else { InputEvent.emit(InputEvent(.keyDown)) }
                }
                suite.expect(!restore(writeGuard) && !restored(),
                             "successful and failed observer registration cannot restore a superseded selection")
                suite.expect(AX.transportEvents.contains("observer:remove") == (registration == .success)
                                && AX.observerCompletion == nil,
                             "cancelled restore removes only successfully registered observers")
            }
            AX.reset()
            AX.minimizedWindows = [77]
            var externalCurrent = true
            AX.observerRegistrationResult = registration
            AX.afterObserverRegistration = { externalCurrent = false }
            let focused = AX.focusWindow(windowID: 77, pid: 20, generation: 1,
                                         isCurrent: { externalCurrent })
            suite.expect(!focused && !restored(),
                         "external focus cancellation during observer registration prevents restoring the old window")
            suite.expect(AX.transportEvents.contains("observer:remove") == (registration == .success)
                            && AX.observerCompletion == nil,
                         "external focus cancellation cleans up a registered observer without a stale restore")
            AX.reset()
            let active = SwitcherActivationWriteGuard()
            AX.observerRegistrationResult = registration
            let completed = restore(active)
            suite.expect(restored() && completed == (registration == .success),
                         "current activation restores through both observer success and the unsupported fallback")
        }

        for creation in [AXError.success, .cannotComplete] {
            AX.reset()
            let cancelled = SwitcherActivationWriteGuard()
            AX.observerCreationResult = creation
            AX.afterObserverCreation = { AX.currentGeneration = 2 }
            suite.expect(!restore(cancelled) && !restored(),
                         "observer creation cannot revive a cancelled activation")
        }
        AX.reset()
    }

    /// The fresh minimized state of an activation target, and the activation
    /// baseline a walk can hand over instead of asking the app again.
    private static func runActivationBaselineContracts(_ suite: TestSuite) {
        func window(_ id: CGWindowID, owner: pid_t, layer: Int) -> [String: Any] {
            [kCGWindowNumber as String: NSNumber(value: id),
             kCGWindowOwnerPID as String: NSNumber(value: owner),
             kCGWindowLayer as String: NSNumber(value: layer)]
        }
        let windowInfo = [window(77, owner: 20, layer: 0),
                          window(101, owner: 20, layer: 3),
                          window(201, owner: 30, layer: 0)]
        let snapshot = SwitcherWindowServerSnapshot(windowInfo: windowInfo,
                                                     capturesActivationBaseline: true)
        let validated = snapshot.activationWindowIDs(ownerPID: 20, targetWindowID: 77,
                                                      currentWindowIDs: [77, 101, 201])
        suite.expect(validated == [77, 101],
                     "a validated owner baseline retains existing auxiliary windows outside the normal layer")
        suite.expect(snapshot.normalLevelWindowIDs == [77, 201]
                        && snapshot.normalLevelOwnerPIDs == [20, 30],
                     "collecting a complete owner baseline does not change normal-window enumeration metadata")
        suite.expect(snapshot.activationWindowIDs(ownerPID: 20, targetWindowID: 77,
                                                  currentWindowIDs: [77, 201]) == [77],
                     "validation removes closed owner windows from the activation baseline")
        suite.expect(snapshot.activationWindowIDs(ownerPID: 20, targetWindowID: 77,
                                                  currentWindowIDs: [77, 101, 201, 333]) == nil,
                     "any new global window forces a fresh owner snapshot instead of hiding a new dialog")
        suite.expect(snapshot.activationWindowIDs(ownerPID: 20, targetWindowID: 77,
                                                  currentWindowIDs: [101, 201]) == nil,
                     "a missing target cannot validate a stale activation baseline")
        suite.expect(snapshot.activationWindowIDs(ownerPID: 30, targetWindowID: 77,
                                                  currentWindowIDs: [77, 101, 201]) == nil,
                     "an app identity cannot substitute for the selected window's actual owner")
        let uncaptured = SwitcherWindowServerSnapshot(windowInfo: windowInfo,
                                                       capturesActivationBaseline: false)
        suite.expect(uncaptured.activationWindowIDs(ownerPID: 20, targetWindowID: 77,
                                                    currentWindowIDs: [77, 101, 201]) == nil,
                     "a walk without a complete owner map requires a fresh activation snapshot")
        let incomplete = SwitcherWindowServerSnapshot(
            windowInfo: windowInfo + [[kCGWindowNumber as String: NSNumber(value: 333)]],
            capturesActivationBaseline: true)
        suite.expect(incomplete.activationWindowIDs(ownerPID: 20, targetWindowID: 77,
                                                     currentWindowIDs: [77, 101, 201, 333]) == nil,
                     "missing ownership metadata cannot turn a partial owner map into a validated baseline")
        let retryState = SwitcherWindowFocusRetryState(targetWindowID: 77,
                                                        targetStartedMinimized: false,
                                                        targetWasObservedRestored: true,
                                                        knownWindowIDs: validated ?? [])
        suite.expect(SwitcherSupport.shouldContinueFocusRetry(
            targetPID: 20, sourcePID: 30, frontmostPID: 20,
            targetIsMinimized: false, targetStartedMinimized: false,
            knownWindowIDs: retryState.knownWindowIDs,
            targetAppWindowIDs: [77, 101], targetAppFocusedWindowID: 101, ownPID: 99),
            "a pre-existing auxiliary window is not mistaken for a new window during retry")
        suite.expect(!SwitcherSupport.shouldContinueFocusRetry(
            targetPID: 20, sourcePID: 30, frontmostPID: 20,
            targetIsMinimized: false, targetStartedMinimized: false,
            knownWindowIDs: retryState.knownWindowIDs,
            targetAppWindowIDs: [77, 101, 333], targetAppFocusedWindowID: 333, ownPID: 99),
            "a new dialog after validation ends retry instead of reclaiming its focus")

        // A pass that stood down does not come back for the old target, not
        // even when the late answer of its own observation finds the target
        // app in front again.
        let stoodDownState = SwitcherWindowFocusRetryState(targetWindowID: 77,
                                                           targetStartedMinimized: false,
                                                           targetWasObservedRestored: true,
                                                           knownWindowIDs: [77, 101])
        suite.expect(!stoodDownState.shouldContinue(targetPID: 10,
                                                    sourcePID: 20,
                                                    frontmostPID: 30,
                                                    targetMinimizedState: false,
                                                    targetAppWindowIDs: [77, 101],
                                                    targetAppFocusedWindowID: 77,
                                                    ownPID: 99),
                     "a pass that saw another app in front stands the retry down")
        suite.expect(!stoodDownState.isActive,
                     "the retry state records that it stood down")
        suite.expect(!stoodDownState.shouldContinue(targetPID: 10,
                                                    sourcePID: 20,
                                                    frontmostPID: 10,
                                                    targetMinimizedState: false,
                                                    targetAppWindowIDs: [77, 101],
                                                    targetAppFocusedWindowID: 77,
                                                    ownPID: 99),
                     "a late answer cannot bring the old target back after the retry stood down")

        // The fresh state of an activation target. The window server answers
        // without the other app's help, so an ordinary target never waits on
        // the Accessibility of an app that is busy answering something else.
        reset()
        Bridge.windowServerMinimizedState = { _ in true }
        let minimizedTarget = Activator.activationMinimizedState(target: Activator.makeTarget(windowID: 77),
                                                                 pid: 20)
        suite.expect(minimizedTarget.state == true
                        && minimizedTarget.source == .windowServer,
                     "a window the window server holds minimized is read from the window server")
        reset()
        Bridge.windowServerMinimizedState = { _ in false }
        let restoredTarget = Activator.activationMinimizedState(target: Activator.makeTarget(windowID: 77),
                                                                 pid: 20)
        suite.expect(restoredTarget.state == false
                        && restoredTarget.source == .windowServer,
                     "a window the window server holds restored is read from the window server")
        reset()
        Bridge.windowServerMinimizedState = { _ in nil }
        let fallbackTarget = Activator.activationMinimizedState(target: Activator.makeTarget(windowID: 77),
                                                                 pid: 20)
        suite.expect(fallbackTarget.source == .accessibility
                        && fallbackTarget.state == nil,
                     "a window the window server cannot answer falls back to the app's Accessibility")
        // A window the app cannot describe stays unknown; the step that asked
        // falls back to its own lookup.
        reset()
        Bridge.windowServerMinimizedState = { _ in nil }
        Activator.targetResolutionFails = true
        let unknownTarget = Activator.activationMinimizedState(target: Activator.makeTarget(windowID: 77),
                                                                pid: 20)
        suite.expect(unknownTarget.state == nil
                        && unknownTarget.source == .accessibility,
                     "a state the app cannot resolve stays unknown")
        // Without Accessibility permission the app is not asked at all.
        reset()
        Bridge.windowServerMinimizedState = { _ in nil }
        Activator.Permissions.shared.accessibility = false
        let untrusted = Activator.activationMinimizedState(target: Activator.makeTarget(windowID: 77),
                                                           pid: 20)
        suite.expect(untrusted.state == nil
                        && untrusted.source == .accessibility,
                     "without Accessibility permission the state stays unknown")
        // The state belongs to the target window: the source window's own
        // state is never read on the way to the target.
        reset()
        Bridge.windowServerMinimizedState = { windowID in windowID == 88 ? true : false }
        let targetOnly = Activator.activationMinimizedState(target: Activator.makeTarget(windowID: 77),
                                                            pid: 20)
        suite.expect(targetOnly.state == false
                        && Bridge.windowServerMinimizedReads == [77],
                     "the fresh state is read for the target window, never for the source window")
        reset()
    }

    private static func runHiddenSpaceContracts(_ suite: TestSuite) {
        typealias AX = HiddenSpaceActivator
        func raise(pid: pid_t = 20) -> SpaceHopSupport.WindowRaise {
            AX.raiseWindowOnHiddenSpace(windowID: 77, pid: pid, writeGuard: SwitcherActivationWriteGuard())
        }
        AX.reset(); AX.Permissions.shared.accessibility = false
        suite.expect(raise() == .failed && AX.transportEvents.isEmpty,
                     "a hidden-Space raise does not query Accessibility without permission")
        for pid in [pid_t(-1), 0, ProcessInfo.processInfo.processIdentifier] {
            AX.reset()
            suite.expect(raise(pid: pid) == .failed && AX.transportEvents.isEmpty,
                         "a hidden-Space raise rejects invalid or own process \(pid) before any AX call")
        }
        AX.reset()
        let interrupted = SwitcherActivationWriteGuard()
        AX.afterLookup = interrupted.invalidate
        let cancelled = AX.raiseWindowOnHiddenSpace(windowID: 77, pid: 20, writeGuard: interrupted)
        AX.afterLookup = nil
        suite.expect(cancelled == .failed && interrupted.cancelBeforeWrite() && !AX.transportEvents.contains {
            $0.hasPrefix("front:") || $0.hasPrefix("set:") || $0.hasPrefix("action:")
        }, "input during hidden-window lookup prevents all subsequent focus writes")
        AX.reset(); AX.missingWindows = [77]
        let unresolved = raise()
        suite.expect(unresolved == .failed && AX.transportEvents == ["app:20", "timeout:20", "resolve:77:20:longer:20"],
                     "an unresolved hidden-Space target cannot mutate or raise another window")
        for result in [AXError.success, .cannotComplete] {
            AX.reset(); AX.raiseResult = result
            let raised = raise()
            suite.expect(raised == .targeted,
                         "an accepted front request gets time to travel even when AXRaise times out")
            suite.expect(AX.transportEvents.suffix(2) == ["front:77:20:false", "action:77:AXRaise"]
                         && !AX.transportEvents.contains { $0.hasPrefix("set:") },
                         "the exact window is fronted before AXRaise without intermediate focus writes")
            suite.expect(AX.transportEvents.contains("resolve:77:20:longer:20"),
                         "the single hidden-Space raise searches longer, for the actual window owner")
        }

        AX.reset(); AX.SpaceWindowBridge.fronts = false
        suite.expect(raise() == .accessibilityOnly && AX.transportEvents.contains("set:77:AXFocused")
                     && AX.transportEvents.last == "action:77:AXRaise",
                     "a refused front request preserves the Accessibility fallback")
        AX.raiseResult = .cannotComplete
        suite.expect(raise() == .failed, "a rejected front request and failed AXRaise need application fallback")

        let windowPlan = SwitcherSupport.activationPlan(targetsSpecificWindow: true)
        func stage(plan: SwitcherActivationPlan? = nil) -> Bool {
            AX.stageSourceBehindTargetIfNeeded(targetWindowID: 77, targetPID: 20, targetWindowOwnerPID: 40,
                                              sourcePID: 10, sourceWindowID: 55, sourceWindowOwnerPID: 30,
                                              activationPlan: plan ?? windowPlan,
                                              generation: 1) == .staged
        }
        let hiddenCases: [Set<CGWindowID>] = [[55], [77], [55, 77]]
        for hidden in hiddenCases {
            AX.reset(); AX.SpaceWindowBridge.hiddenWindows = hidden
            suite.expect(!stage() && AX.transportEvents.isEmpty,
                         "source staging does not query or raise a window when either Space is hidden: \(hidden)")
        }
        AX.reset(); AX.Permissions.shared.accessibility = false
        suite.expect(!stage() && AX.transportEvents.isEmpty,
                     "source staging retains the Accessibility permission guard")
        AX.reset()
        suite.expect(!stage(plan: SwitcherSupport.activationPlan(targetsSpecificWindow: false))
                        && AX.transportEvents.isEmpty,
                     "app-only activation never stages a particular source window")
        AX.reset()
        let staged = stage()
        suite.expect(staged && AX.transportEvents.filter { $0.hasPrefix("action:") }
                        == ["action:55:AXRaise", "action:77:AXRaise"],
                     "visible source staging preserves the source-then-target raise order")
        suite.expect(AX.transportEvents.filter { $0.hasPrefix("resolve:") }
                        == ["resolve:55:30:published", "resolve:77:40:published"],
                     "source staging queries window owners and does not repeat remote scans")
        AX.reset(); AX.minimizedWindows = [55]
        suite.expect(!stage() && !AX.transportEvents.contains { $0.hasPrefix("action:") || $0.hasPrefix("set:") },
                     "source staging leaves a minimized source untouched")
        for missing in [CGWindowID(55), 77] {
            AX.reset(); AX.missingWindows = [missing]
            suite.expect(!stage() && !AX.transportEvents.contains { $0.hasPrefix("action:") || $0.hasPrefix("set:") },
                         "source staging does not raise a substitute when window \(missing) cannot be resolved")
        }
        AX.reset()
    }

    static func runDesktopFocusRestore(_ suite: TestSuite) {
        func focusRecords() -> [[UInt32]] {
            records.filter { $0[0x08] == 0x0d }.map { record in
                [record[0x3c..<0x40].enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * $1.offset) },
                 UInt32(record[0x8a])]
            }
        }
        for press in [false, true] {
            var current = true
            var allowed = true
            var desktopKeepsFocus = true
            var results: [Bool] = []
            var reads = 0
            var delayedReply: ((Bool, Bool) -> Void)?
            func begin(deferRead: Bool = false) {
                reset()
                Bridge.needsFocusPress = press
                Activator.focusedID = nil
                current = true
                allowed = true
                desktopKeepsFocus = true
                results = []
                reads = 0
                delayedReply = nil
                Bridge.focusWithoutRaise(77, ownerPID: 20, replacing: 58,
                                         readDesktopFocus: { reply in
                                             reads += 1
                                             if deferRead { delayedReply = reply }
                                             else { reply(desktopKeepsFocus, Bridge.listedWindows.contains(77)) }
                                         },
                                         while: { current }, canFocus: { _ in allowed },
                                         completion: { results.append($0) })
            }
            func untouched() -> Bool {
                results == [false] && frontOptions.isEmpty && focusRecords() == [[58, 2]] && records.count == 1
            }
            func safePress(on id: UInt8) -> Bool {
                let mouse = records.filter { $0[0x08] != 0x0d }
                let point = withUnsafeBytes(of: CGPoint(x: 300_000, y: 300_000), Array.init)
                return mouse.map { $0[0x08] } == (press ? [1, 2] : [])
                    && mouse.allSatisfy {
                        $0[0x3c] == id && Array($0[0x10..<0x20]) == point && Array($0[0x20..<0x30]) == point
                    }
            }
            begin(deferRead: true)
            suite.expect(results.isEmpty && reads == 0 && focusRecords() == [[58, 2]],
                         "only the desktop loss is delivered before the handoff delay")
            Queue.main.finish()
            suite.expect(results.isEmpty && reads == 1 && records.count == 1 && frontOptions.isEmpty,
                         "desktop handoff waits for the asynchronous focus and window list reply")
            delayedReply?(true, true)
            suite.expect(results == [true] && focusRecords() == [[58, 2], [77, 1]] && safePress(on: 77)
                         && frontOptions == (press ? [0x200] : [0x400]),
                         "a verified desktop can hand keyboard focus to the listed Finder window once")
            begin()
            current = false
            Queue.main.finish()
            suite.expect(results == [false] && focusRecords() == [[58, 2], [58, 1]]
                         && safePress(on: 58) && frontOptions.count == 1,
                         "a canceled hover restores the verified desktop once even though AXWindows omits it (press \(press))")
            begin()
            desktopKeepsFocus = false
            Queue.main.finish()
            suite.expect(untouched(), "a new Finder window or sheet wins over a pending desktop handoff (press \(press))")
            begin()
            allowed = false
            Queue.main.finish()
            suite.expect(untouched(), "a configuration change cancels both halves of desktop focus (press \(press))")
            begin()
            Workspace.shared.frontmostApplication = App(processIdentifier: 30)
            Queue.main.finish()
            suite.expect(untouched(), "a desktop handoff cannot displace a new foreground app (press \(press))")
            begin()
            Bridge.listedWindows.remove(77)
            Queue.main.finish()
            suite.expect(results == [false] && focusRecords() == [[58, 2], [58, 1]]
                         && records.allSatisfy { $0[0x3c] == 58 },
                         "a closing Finder target leaves focus on the desktop (press \(press))")
            for cancel in [true, false] {
                begin(deferRead: true)
                Queue.main.finish()
                current = !cancel
                allowed = false
                delayedReply?(true, true)
                suite.expect(untouched(), "disabling hover during the read forbids both target and rollback")
                begin(deferRead: true)
                Queue.main.finish()
                current = !cancel
                Workspace.shared.frontmostApplication = App(processIdentifier: 30)
                delayedReply?(true, true)
                suite.expect(untouched(), "a delayed desktop reply cannot displace a different foreground app")
            }
            begin()
            Bridge.setFrontProcess = { _, _, _ in .failure }
            Bridge.postEventRecord = { _, bytes in
                records.append(Array(UnsafeBufferPointer(start: bytes, count: 0x100)))
                desktopKeepsFocus = false
                return .failure
            }
            Queue.main.finish()
            suite.expect(reads == 2 && results == [false] && focusRecords() == [[58, 2], [77, 1]]
                         && records.count == 2,
                         "a failed handoff reads focus again before restoring and respects a new selection")
            if press {
                for failure in [CGEventType.leftMouseDown, .leftMouseUp] {
                    begin()
                    Bridge.postEventRecord = { _, bytes in
                        records.append(Array(UnsafeBufferPointer(start: bytes, count: 0x100)))
                        return bytes[0x08] == UInt8(failure.rawValue) ? .failure : .success
                    }
                    Queue.main.finish()
                    let mouse = records.map { $0[0x08] }.filter { $0 != 0x0d }
                    suite.expect(results == [false] && reads == 2 && frontOptions == [0x200]
                                 && mouse == (failure == .leftMouseUp ? [1, 2] : [1])
                                 && focusRecords() == [[58, 2], [77, 1], [58, 1]],
                                 "a failed press or release never sends another press to the desktop")
                }
            }
        }
        reset()
        var current = true
        Activator.focusedID = nil
        Bridge.focusWithoutRaise(77, ownerPID: 20, replacing: 66,
                                 while: { current }, completion: { _ in })
        current = false
        Queue.main.finish()
        suite.expect(records.filter { $0[0x08] == 0x0d }.count == 1,
                     "without a desktop check a canceled handoff still needs the old window to be reported")
        reset()
    }

    static func runFocusWithoutRaise(_ suite: TestSuite) {
        var current = true
        var results: [Bool] = []
        func focus(replacing oldWindow: CGWindowID? = nil) {
            Bridge.focusWithoutRaise(77, ownerPID: 20, replacing: oldWindow,
                                     while: { current }, completion: { results.append($0) })
        }
        func resetFocus() {
            reset(); current = true; results = []
        }
        func focusRecords() -> [(CGWindowID, UInt8)] {
            records.map { record in
                let id = record[0x3c..<0x40].enumerated().reduce(UInt32(0)) {
                    $0 | UInt32($1.element) << (8 * $1.offset)
                }
                return (id, record[0x8a])
            }
        }
        func hasFocusRecords(_ expected: [(CGWindowID, UInt8)]) -> Bool {
            let actual = focusRecords()
            return actual.count == expected.count && zip(actual, expected).allSatisfy {
                $0.0.0 == $0.1.0 && $0.0.1 == $0.1.1
            } && records.allSatisfy { $0[0x04] == 0xf8 && $0[0x08] == 0x0d }
        }

        resetFocus(); Workspace.shared.frontmostApplication = App(processIdentifier: 30)
        focus()
        suite.expect(results == [true] && frontOptions == [0x400] && hasFocusRecords([(77, 1)]),
                     "hover activates another app without ordering windows or posting a mouse press")
        suite.expect(Queue.main.pending.isEmpty,
                     "cross-app focus has no same-app handoff to delay")
        suite.expect(!events.contains("event:1") && !events.contains { $0.hasPrefix("raise:") },
                     "a successful no-raise activation does not fall back to a raise or a click")

        resetFocus(); focus(replacing: 66)
        suite.expect(results.isEmpty && frontOptions.isEmpty && hasFocusRecords([(66, 2)])
                        && Queue.main.pending.count == 1,
                     "same-app hover releases the old window before scheduling the new focus")
        Queue.main.finish()
        suite.expect(results == [true] && frontOptions == [0x400]
                        && hasFocusRecords([(66, 2), (77, 1)]),
                     "same-app hover gives the target keyboard focus without ordering windows or clicking")
        suite.expect(!events.contains("event:1") && !events.contains { $0.hasPrefix("raise:") },
                     "a successful same-app no-raise handoff does not fall back to a raise or a click")

        for oldWindow: CGWindowID? in [nil, 66] {
            resetFocus(); current = false; focus(replacing: oldWindow)
            suite.expect(results == [false] && events.isEmpty && Queue.main.pending.isEmpty,
                         "an obsolete hover cannot activate or release any window")
            for missing in 1..<3 {
                resetFocus()
                if missing == 1 { Bridge.processForPID = nil }
                if missing == 2 { Bridge.postEventRecord = nil }
                focus(replacing: oldWindow)
                suite.expect(results == [false] && events.isEmpty && Queue.main.pending.isEmpty,
                             "unavailable focus transport leaves the old window alone without a raising fallback")
            }
            resetFocus(); Bridge.processForPID = { _, _ in -1 }; focus(replacing: oldWindow)
            suite.expect(results == [false] && frontOptions.isEmpty && records.isEmpty,
                         "an unknown process cannot receive hover focus")
        }

        for reported: CGWindowID? in [nil, 66, 88] {
            for frontPID: pid_t in [20, 30] {
                resetFocus(); focus(replacing: 66); current = false
                Activator.focusedID = reported
                Workspace.shared.frontmostApplication = App(processIdentifier: frontPID)
                Queue.main.finish()
                let restores = reported == 66 && frontPID == 20
                suite.expect(results == [false] && frontOptions.isEmpty
                                && hasFocusRecords(restores ? [(66, 2), (66, 1)] : [(66, 2)]),
                             "cancelled hover restores only the verified old focus without activating an app")
            }
        }

        resetFocus(); Bridge.postEventRecord = { _, _ in .failure }; focus(replacing: 66)
        suite.expect(results == [false] && frontOptions.isEmpty && Queue.main.pending.isEmpty,
                     "a failed focus release stops the handoff before activating its target")
        for oldWindow: CGWindowID? in [nil, 66] {
            resetFocus()
            Bridge.setFrontProcess = { _, _, options in frontOptions.append(options); return .failure }
            focus(replacing: oldWindow); Queue.main.finish()
            suite.expect(results == [true] && frontOptions == [0x400]
                            && hasFocusRecords(oldWindow == nil ? [(77, 1)] : [(66, 2), (77, 1)])
                            && !events.contains("event:1"),
                         "a refused no-raise activation falls back to the focus handoff and reports success")

            for activationResult: CGError? in [.success, .failure, nil] {
                resetFocus()
                if let activationResult {
                    Bridge.setFrontProcess = { _, _, options in
                        frontOptions.append(options)
                        return activationResult
                    }
                } else {
                    Bridge.setFrontProcess = nil
                }
                Bridge.postEventRecord = { _, bytes in
                    records.append(Array(UnsafeBufferPointer(start: bytes, count: 0x100)))
                    // A mouse press would succeed, but disabled raising must
                    // never use it to recover from this refused focus record.
                    return bytes[0x08] == 0x0d && bytes[0x3c] == 77 ? .failure : .success
                }
                focus(replacing: oldWindow); Queue.main.finish()
                suite.expect(results == [false] && frontOptions == (activationResult == nil ? [] : [0x400])
                                && hasFocusRecords(oldWindow == nil ? [(77, 1)] : [(66, 2), (77, 1), (66, 1)]),
                             "an undelivered focus gain restores old focus without a raising request or mouse press")
            }

            resetFocus()
            var lookups = 0
            Bridge.processForPID = { _, _ in
                lookups += 1
                return lookups == (oldWindow == nil ? 2 : 3) ? -1 : noErr
            }
            focus(replacing: oldWindow); Queue.main.finish()
            suite.expect(results == [false] && frontOptions == [0x400]
                            && hasFocusRecords(oldWindow == nil ? [] : [(66, 2), (66, 1)]),
                         "losing the process after activation reports failure without a raising fallback")
        }

        for oldWindow: CGWindowID? in [nil, 66] {
            resetFocus()
            Bridge.setFrontProcess = nil
            focus(replacing: oldWindow); Queue.main.finish()
            suite.expect(results == [true] && frontOptions.isEmpty
                            && hasFocusRecords(oldWindow == nil ? [(77, 1)] : [(66, 2), (77, 1)]),
                         "a missing no-raise activation still moves focus through the previous handoff")
        }

        resetFocus(); focus(replacing: 66)
        current = false
        Bridge.setFrontProcess = { _, _, options in frontOptions.append(options); return .failure }
        Queue.main.finish()
        suite.expect(results == [false] && frontOptions.isEmpty
                        && hasFocusRecords([(66, 2), (66, 1)]),
                     "a hover that ends first restores the old window and does not fall back")

        resetFocus(); focus(replacing: 66)
        Bridge.setFrontProcess = { _, _, options in
            frontOptions.append(options)
            Activator.focusedID = 88
            return .failure
        }
        Bridge.postEventRecord = { _, bytes in
            records.append(Array(UnsafeBufferPointer(start: bytes, count: 0x100)))
            return bytes[0x08] == 0x0d && bytes[0x3c] == 77 ? .failure : .success
        }
        Queue.main.finish()
        suite.expect(results == [false] && frontOptions == [0x400]
                        && hasFocusRecords([(66, 2), (77, 1)]),
                     "a failed focus gain neither raises the target nor restores old focus over a newer window")
        resetFocus()
    }

    static func runFrontWindowPress(_ suite: TestSuite) {
        let app = App(processIdentifier: 20)!
        let windowPlan = SwitcherSupport.activationPlan(targetsSpecificWindow: true)
        func select() {
            Bridge.needsFocusPress = true
            Activator.activateApp(app, plan: windowPlan, windowID: 77, windowOwnerPID: 20)
        }
        reset(); select()
        suite.expect(events == ["owner:20", "front:77", "event:1", "raise:77:20:false"]
                        && frontOptions == [0x200] && records.count == 1,
                     "the hover workaround does not add a release to intentional switcher selections")
        reset(down: .failure); select()
        suite.expect(events.contains("activate:20:false") && !events.contains("event:2"),
                     "a refused selection press retains cooperative activation")
        reset(); App.executablePaths[20] = "/usr/local/bin/wine64-preloader"; select()
        suite.expect(events == ["owner:20", "front:77", "raise:77:20:false"] && records.isEmpty,
                     "Wine still receives exact-window activation without a mouse press")
        reset()
    }

    static func runFocusWithoutRaisePress(_ suite: TestSuite) {
        var current = true
        var allowed = true
        var results: [Bool] = []
        func focus(replacing oldWindow: CGWindowID? = nil) {
            Bridge.focusWithoutRaise(77, ownerPID: 20, replacing: oldWindow,
                                     while: { current }, canFocus: { _ in allowed }, completion: { results.append($0) })
        }
        func resetFocus() {
            reset(); current = true; allowed = true; results = []
            Bridge.needsFocusPress = true
        }
        func focusRecords() -> [(CGWindowID, UInt8)] {
            records.filter { $0[0x08] == 0x0d }.map { record in
                let id = record[0x3c..<0x40].enumerated().reduce(UInt32(0)) {
                    $0 | UInt32($1.element) << (8 * $1.offset)
                }
                return (id, record[0x8a])
            }
        }
        func hasFocusRecords(_ expected: [(CGWindowID, UInt8)]) -> Bool {
            let actual = focusRecords()
            return actual.count == expected.count && zip(actual, expected).allSatisfy {
                $0.0.0 == $0.1.0 && $0.0.1 == $0.1.1
            } && records.allSatisfy { $0[0x04] == 0xf8 }
        }
        func presses() -> [UInt8] {
            records.filter { $0[0x08] != 0x0d }.map { $0[0x08] }
        }

        resetFocus(); Workspace.shared.frontmostApplication = App(processIdentifier: 30)
        focus()
        suite.expect(results == [true] && frontOptions == [0x200] && hasFocusRecords([]) && presses() == [1, 2],
                     "hover activates another app's window and makes it key with a released press")
        suite.expect(Queue.main.pending.isEmpty,
                     "cross-app focus has no same-app handoff to delay")
        suite.expect(!events.contains { $0.hasPrefix("raise:") },
                     "a successful no-raise activation does not fall back to a raise")

        let windowIDBytes = withUnsafeBytes(of: CGWindowID(77).littleEndian, Array.init)
        let farPointBytes = withUnsafeBytes(of: CGPoint(x: 300_000, y: 300_000), Array.init)
        suite.expect(records.count == 2 && records.allSatisfy { record in
            record[0x04] == 0xf8 && record[0x3a] == 0x10
                && Array(record[0x3c..<0x40]) == windowIDBytes
                && Array(record[0x10..<0x20]) == farPointBytes
                && Array(record[0x20..<0x30]) == farPointBytes
        }, "both records name the exact window and place both coordinates far outside it")

        resetFocus(); focus(replacing: 66)
        suite.expect(results.isEmpty && frontOptions.isEmpty && hasFocusRecords([(66, 2)])
                        && Queue.main.pending.count == 1,
                     "same-app hover releases the old window before scheduling the new focus")
        Queue.main.finish()
        suite.expect(results == [true] && frontOptions == [0x200]
                        && hasFocusRecords([(66, 2), (77, 1)]) && presses() == [1, 2],
                     "same-app hover hands focus over, then activates the target and presses it key")
        suite.expect(!events.contains { $0.hasPrefix("raise:") },
                     "a successful same-app no-raise handoff does not fall back to a raise")

        resetFocus(); focus(replacing: 66)
        Bridge.listedWindows.remove(77)
        Queue.main.finish()
        suite.expect(results == [false] && hasFocusRecords([(66, 2), (66, 1)])
                        && records.allSatisfy { $0[0x3c] == 66 } && !events.contains("front:77"),
                     "a window dropped from the app list during the delay cannot be brought back by hover")

        resetFocus(); focus(replacing: 66)
        current = false
        Bridge.listedWindows.remove(66)
        Queue.main.finish()
        suite.expect(results == [false] && hasFocusRecords([(66, 2)]) && frontOptions.isEmpty && presses().isEmpty,
                     "a stale focused ID cannot restore a closed window after cancellation")

        resetFocus(); focus(replacing: 66)
        Activator.focusedID = 88
        Queue.main.finish()
        suite.expect(results == [false] && hasFocusRecords([(66, 2)]) && frontOptions.isEmpty && presses().isEmpty,
                     "a newer window in the same app wins even if the pointer stays put")

        resetFocus(); focus(replacing: 66)
        Workspace.shared.frontmostApplication = App(processIdentifier: 30)
        Queue.main.finish()
        suite.expect(results == [false] && hasFocusRecords([(66, 2)]) && frontOptions.isEmpty && presses().isEmpty,
                     "a different app taking focus during a handoff cannot be displaced")

        resetFocus(); focus(replacing: 66)
        Bridge.beforeFocusReply = { Workspace.shared.frontmostApplication = App(processIdentifier: 30) }
        Queue.main.finish()
        suite.expect(results == [false] && hasFocusRecords([(66, 2)]) && frontOptions.isEmpty && presses().isEmpty,
                     "a delayed window list cannot displace a new foreground app")

        resetFocus(); focus(replacing: 66)
        Activator.focusedID = nil
        Queue.main.finish()
        suite.expect(results == [true] && presses() == [1, 2] && hasFocusRecords([(66, 2), (77, 1)]),
                     "the old window can relinquish focus before the new one becomes key")

        for moved in [true, false] {
            resetFocus(); focus(replacing: 66)
            current = !moved
            allowed = false
            Queue.main.finish()
            suite.expect(results == [false] && hasFocusRecords([(66, 2)]) && frontOptions.isEmpty && presses().isEmpty,
                         "disabling hover or superseding its activation forbids both the target and a rollback press")
        }
        resetFocus(); focus(replacing: 66)
        Bridge.beforeFocusReply = { allowed = false }
        Queue.main.finish()
        suite.expect(results == [false] && hasFocusRecords([(66, 2)]) && frontOptions.isEmpty && presses().isEmpty,
                     "a focus read in flight cannot revive a disabled feature")

        for oldWindow: CGWindowID? in [nil, 66] {
            resetFocus(); current = false; focus(replacing: oldWindow)
            suite.expect(results == [false] && events.isEmpty && Queue.main.pending.isEmpty,
                         "an obsolete hover cannot activate or release any window")
            for missing in 1..<3 {
                resetFocus()
                if missing == 1 { Bridge.processForPID = nil }
                if missing == 2 { Bridge.postEventRecord = nil }
                focus(replacing: oldWindow)
                suite.expect(results == [false] && events.isEmpty && Queue.main.pending.isEmpty,
                             "unavailable focus transport leaves the old window alone without a raising fallback")
            }
            resetFocus(); Bridge.processForPID = { _, _ in -1 }; focus(replacing: oldWindow)
            suite.expect(results == [false] && frontOptions.isEmpty && records.isEmpty,
                         "an unknown process cannot receive hover focus")
        }

        resetFocus(); App.executablePaths[20] = "/usr/local/bin/wine64-preloader"; focus()
        suite.expect(results == [true] && frontOptions == [0x200] && records.isEmpty,
                     "Wine receives hover activation without a mouse press")

        for cancelled in [false, true] {
            resetFocus(); App.names[20] = "wine-preloader"; focus(replacing: 66)
            current = !cancelled
            Queue.main.finish()
            suite.expect(results == [!cancelled] && presses().isEmpty
                            && hasFocusRecords([(66, 2), (cancelled ? 66 : 77, 1)]),
                         "handing focus to a Wine window or restoring it sends no mouse input")
        }
        resetFocus(); App.hiddenPIDs = [20]; focus()
        suite.expect(results == [false] && frontOptions.isEmpty && records.isEmpty,
                     "hover cannot unhide a background app")

        for (down, up) in [(CGError.failure, CGError.success), (.success, .failure)] {
            resetFocus()
            Bridge.postEventRecord = { _, bytes in
                records.append(Array(UnsafeBufferPointer(start: bytes, count: 0x100)))
                return bytes[0x08] == 1 ? down : up
            }
            focus()
            suite.expect(results == [false] && frontOptions == [0x200] && presses() == (down == .success ? [1, 2] : [1]),
                         "a refused cross-app press or release fails without a raise or another press")
        }

        for reported: CGWindowID? in [nil, 66, 88] {
            for frontPID: pid_t in [20, 30] {
                resetFocus(); focus(replacing: 66); current = false
                Activator.focusedID = reported
                Workspace.shared.frontmostApplication = App(processIdentifier: frontPID)
                Queue.main.finish()
                let restores = reported == 66 && frontPID == 20
                suite.expect(results == [false] && frontOptions == (restores ? [0x200] : [])
                                && presses() == (restores ? [1, 2] : [])
                                && records.allSatisfy { $0[0x3c] == 66 }
                                && hasFocusRecords(restores ? [(66, 2), (66, 1)] : [(66, 2)]),
                             "cancelled hover makes only the verified old window key again")
            }
        }

        resetFocus(); Bridge.postEventRecord = { _, _ in .failure }; focus(replacing: 66)
        suite.expect(results == [false] && frontOptions.isEmpty && Queue.main.pending.isEmpty,
                     "a failed focus release stops the handoff before activating its target")
        for oldWindow: CGWindowID? in [nil, 66] {
            resetFocus()
            Bridge.setFrontProcess = { _, _, options in frontOptions.append(options); return .failure }
            focus(replacing: oldWindow); Queue.main.finish()
            suite.expect(results == [true] && frontOptions == [0x200]
                            && hasFocusRecords(oldWindow == nil ? [(77, 1)] : [(66, 2), (77, 1)])
                            && presses().isEmpty,
                         "a refused activation falls back to the focus handoff without a press")

            for activationResult: CGError? in [.success, .failure, nil] {
                resetFocus()
                if let activationResult {
                    Bridge.setFrontProcess = { _, _, options in
                        frontOptions.append(options)
                        return activationResult
                    }
                } else {
                    Bridge.setFrontProcess = nil
                }
                Bridge.postEventRecord = { _, bytes in
                    records.append(Array(UnsafeBufferPointer(start: bytes, count: 0x100)))
                    return bytes[0x08] == 0x0d && bytes[0x3c] == 77 ? .failure : .success
                }
                focus(replacing: oldWindow); Queue.main.finish()
                if activationResult == .success {
                    suite.expect(results == [true] && frontOptions == [0x200] && presses() == [1, 2]
                                    && hasFocusRecords(oldWindow == nil ? [] : [(66, 2), (77, 1)]),
                                 "a delivered activation and press do not depend on the focus record")
                } else {
                    suite.expect(results == [false]
                                    && frontOptions == (activationResult == nil ? [] : oldWindow == nil ? [0x200] : [0x200, 0x200])
                                    && presses().isEmpty
                                    && hasFocusRecords(oldWindow == nil
                                        ? [(77, 1)] : [(66, 2), (77, 1), (66, 1)]),
                                 "an undelivered focus gain restores old focus without a raising request or mouse press")
                }
            }
        }

        for (down, up) in [(CGError.failure, CGError.success), (.success, .failure)] {
            resetFocus(); focus(replacing: 66)
            Bridge.postEventRecord = { _, bytes in
                records.append(Array(UnsafeBufferPointer(start: bytes, count: 0x100)))
                return bytes[0x08] == 1 ? down : bytes[0x08] == 2 ? up : .success
            }
            Queue.main.finish()
            suite.expect(results == [false] && frontOptions == (down == .success ? [0x200] : [0x200, 0x200])
                            && presses() == (down == .success ? [1, 2] : [1, 1])
                            && hasFocusRecords([(66, 2), (77, 1), (66, 1)]),
                         "a failed press restores verified focus without another press after an unconfirmed release")
        }

        resetFocus()
        var lookups = 0
        Bridge.processForPID = { _, _ in
            lookups += 1
            return lookups >= 2 ? -1 : noErr
        }
        focus(replacing: 66); Queue.main.finish()
        suite.expect(results == [false] && frontOptions.isEmpty && hasFocusRecords([(66, 2)]),
                     "losing the process during a same-app handoff reports failure without activation")

        for oldWindow: CGWindowID? in [nil, 66] {
            resetFocus()
            Bridge.setFrontProcess = nil
            focus(replacing: oldWindow); Queue.main.finish()
            suite.expect(results == [true] && frontOptions.isEmpty && presses().isEmpty
                            && hasFocusRecords(oldWindow == nil ? [(77, 1)] : [(66, 2), (77, 1)]),
                         "a missing activation still moves focus through the previous handoff")
        }

        resetFocus(); focus(replacing: 66)
        current = false
        Bridge.setFrontProcess = { _, _, options in frontOptions.append(options); return .failure }
        Queue.main.finish()
        suite.expect(results == [false] && frontOptions == [0x200] && presses().isEmpty
                        && hasFocusRecords([(66, 2), (66, 1)]),
                     "a hover that ends first restores the old window without raising it")

        resetFocus(); focus(replacing: 66)
        Bridge.setFrontProcess = { _, _, options in
            frontOptions.append(options)
            Activator.focusedID = 88
            return .failure
        }
        Bridge.postEventRecord = { _, bytes in
            records.append(Array(UnsafeBufferPointer(start: bytes, count: 0x100)))
            return bytes[0x08] == 0x0d && bytes[0x3c] == 77 ? .failure : .success
        }
        Queue.main.finish()
        suite.expect(results == [false] && frontOptions == [0x200]
                        && hasFocusRecords([(66, 2), (77, 1)]),
                     "a failed focus gain neither raises the target nor restores old focus over a newer window")
        resetFocus()
    }
}
