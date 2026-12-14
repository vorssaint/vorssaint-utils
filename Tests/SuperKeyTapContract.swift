// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Darwin
import Foundation

/// Captures production tap registrations, then routes in-memory events through
/// the production handlers in Quartz order. No tap, mapping or input is posted.
enum SuperKeyTapContract {
    struct Request {
        let location: CGEventTapLocation
        let placement: CGEventTapPlacement
        let mask: CGEventMask
    }
    enum Tap {
        static var requests: [Request] = []
        static var disabled: [CFMachPort] = []
        static func enable(tap: CFMachPort, enable: Bool) {
            disabled.removeAll { $0 === tap }
            if !enable { disabled.append(tap) }
        }
        static func isEnabled(tap: CFMachPort) -> Bool { !disabled.contains { $0 === tap } }
        static func create(tap: CGEventTapLocation, place: CGEventTapPlacement, options: CGEventTapOptions,
                           eventsOfInterest: CGEventMask, callback: CGEventTapCallBack,
                           userInfo: UnsafeMutableRawPointer?) -> CFMachPort? {
            requests.append(Request(location: tap, placement: place, mask: eventsOfInterest))
            return nil
        }
    }
    final class Queue {
        static let main = Queue()
        var pending: [() -> Void] = []
        var delayed: [DispatchWorkItem] = []
        func async(execute: @escaping () -> Void) { pending.append(execute) }
        func async(execute work: DispatchWorkItem) {
            pending.append { if !work.isCancelled { work.perform() } }
        }
        func asyncAfter(deadline: DispatchTime, execute work: DispatchWorkItem) { delayed.append(work) }
        func sync(execute: () -> Void) { drain(); execute() }
        func drain() {
            while !pending.isEmpty { pending.removeFirst()() }
        }
        func advance() {
            let due = delayed
            delayed.removeAll()
            for work in due where !work.isCancelled { work.perform() }
        }
    }
    enum Clock {
        static var processInfo: Self.Type { Self.self }
        static var systemUptime: TimeInterval = 100
    }
    final class EventSystemClient {}
    struct MappingGuard {
        let source: SuperKeySource
        static func start(source: SuperKeySource) -> Self? { Self(source: source) }
        func stop() -> Bool { true }
    }
    final class MappingDefaults {
        private var values: [String: Any] = [:]
        func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
        func string(forKey key: String) -> String? { values[key] as? String }
        func set(_ value: Any, forKey key: String) { values[key] = value }
        func removeObject(forKey key: String) { values.removeValue(forKey: key) }
    }
    final class Keyboard {
        weak var client: EventSystemClient?
        static let superMapping = [["HIDKeyboardModifierMappingSrc": NSNumber(value: SuperKeySource.capsLock.usage),
                                    "HIDKeyboardModifierMappingDst": NSNumber(value: SuperKeySupport.triggerUsage)]]
        var mapping: [[String: NSNumber]]?
        var lockOn = false
        var lockReadable = true
        var deviceWrites: [Bool] = []
        static var lastRegistryID: UInt64 = 0x100000a00
        let registryID: NSNumber

        init(mapped: Bool) {
            Self.lastRegistryID += 1
            registryID = NSNumber(value: Self.lastRegistryID)
            mapping = mapped ? Self.superMapping : nil
        }
    }
    final class SessionActivity {
        static let shared = SessionActivity()
        let isActive = true
        func onChange(_ handler: @escaping (Bool) -> Void) {}
    }
    enum ShortcutCapture { static func end() {} }
    class State {
        typealias DispatchQueue = Queue
        typealias ProcessInfo = Clock
        static var shared = State()
        static var isEngaged = true
        static let mouseDownTypes: [CGEventType] = [.leftMouseDown]
        let lifecycleLock = NSLock()
        let stateLock = NSLock()
        var state = SuperKeySupport.State()
        var eventSource = SuperKeySource.capsLock
        var source: SuperKeySource { eventSource }
        var soloAction = SuperKeySoloAction.inputSource
        var eventModifiers = SuperKeySupport.defaultModifiers
        var modifiers: GlobalShortcutModifiers { eventModifiers }
        var onHoldEnded: ((Bool) -> Void)?
        var tapRunLoop: CFRunLoop?
        var tapThread: Thread?
        var shouldStopTapThread = false
        var pendingTapRestart = false
        var workspaceObservers: [NSObjectProtocol] = []
        var distributedObservers: [NSObjectProtocol] = []
        var reapplySchedule = SuperKeySupport.MappingReapplySchedule()
        var reapplyWork: DispatchWorkItem?
        var tap: CFMachPort?
        var mouseTap: CFMachPort?
        var mouseTapRefusals = 0
        var capturesMappedKeys = true
        var isRunning = true
        var mappingFailure: SuperKeyMappingFailure?
        var clearedMappings = 0
        let mappingQueue = Queue()
        var mappingGeneration: UInt = 0
        var rawCapsLockCount: UInt = 0
        var soloCapsLockWrite: (generation: UInt, count: UInt, on: Bool)?
        var lastMappingAt = Clock.systemUptime
        let mappingRepairInterval: TimeInterval = 3
        let hidutilPath = "/usr/bin/hidutil"
        let keyboardMatch = "keyboard"
        var hidutilReads = 0
        var repairs = 0
        var onMappingWrite: (() -> Void)?
        var presenceChecks = 0
        var presenceReadable = true
        let defaults = MappingDefaults()
        var pendingMappingEnableCount = 0
        var mappingGuard: MappingGuard?
        var retiredGuards: [(handle: MappingGuard, clearsMarker: Bool)] = []
        var narrowedLayerKeys = 0
        func layerKeysMayNarrow() { narrowedLayerKeys += 1 }
        func waitForLayerMappingWrites() {}
        var keyboardRetry: DispatchWorkItem?
        var keyboardRetryDelay: TimeInterval = 0.25
        var keyboards: [Keyboard] = []
        typealias IOHIDServiceClient = Keyboard
        let kHIDPage_GenericDesktop = 1
        let kHIDUsage_GD_Keyboard = 6
        let kIOHIDPrimaryUsagePageKey = "PrimaryUsagePage"
        let kIOHIDPrimaryUsageKey = "PrimaryUsage"
        var releasedClientAccesses = 0
        /// False makes the service list unreadable, which is what sends the
        /// mapping to the shared table.
        var servicesReadable = true
        var propertyReads: [String] = []
        var lockReadable = true
        var lockWritable = true
        var soloWrites: [Bool] = []
        static var inputSourceChanges = 0
        func AXIsProcessTrusted() -> Bool { true }
        func syncWithPreferences() {}
        func clearEventTapThread() -> Bool { false }
        func startOnMain() {}
        func clearLeftoverMapping(synchronously: Bool = false) { clearedMappings += 1 }
        func forgetHeldKey() { state.reset() }
        func armHeldKeyWatchdog() {}
        func cancelHeldKeyWatchdog() {}
        func observeWake() {}
        func stopKeyboardObservation() {}
        static func hasKeyboardService() -> Bool? {
            shared.presenceChecks += 1
            return shared.presenceReadable ? !shared.keyboards.isEmpty : nil
        }
        func runHidutil(_ path: String, _ arguments: [String]) -> (status: Int32, output: String) {
            if arguments.contains("--get") {
                hidutilReads += 1
                let blocks = keyboards.enumerated().map { index, keyboard in
                    let entries = (keyboard.mapping ?? []).map { entry in
                        "{ " + entry.map { "\($0.key) = \($0.value);" }.joined(separator: " ") + " }"
                    }
                    return "\(index) UserKeyMapping (\(entries.joined(separator: " ")))"
                }
                return (0, blocks.joined(separator: "\n"))
            }
            guard arguments.contains("--set"), let argument = arguments.last,
                  let properties = (try? JSONSerialization.jsonObject(with: Data(argument.utf8)))
                    as? [String: [[String: NSNumber]]],
                  let mappings = properties[SuperKeySupport.userMappingProperty] else { return (1, "") }
            repairs += 1
            onMappingWrite?()
            for keyboard in keyboards { keyboard.mapping = mappings }
            return (0, "")
        }
        func IOHIDEventSystemClientCreateSimpleClient(_ allocator: CFAllocator?) -> EventSystemClient {
            EventSystemClient()
        }
        func IOHIDEventSystemClientCopyServices(_ client: EventSystemClient) -> AnyObject? {
            guard servicesReadable else { return nil }
            hidutilReads += 1
            for keyboard in keyboards { keyboard.client = client }
            return keyboards as NSArray
        }
        func IOHIDServiceClientGetRegistryID(_ keyboard: Keyboard) -> AnyObject? {
            if keyboard.client == nil { releasedClientAccesses += 1 }
            return keyboard.registryID
        }
        func IOHIDServiceClientConformsTo(_ keyboard: Keyboard, _ page: UInt32, _ usage: UInt32) -> Int {
            if keyboard.client == nil { releasedClientAccesses += 1 }
            return 1
        }
        func IOHIDServiceClientCopyProperty(_ keyboard: Keyboard, _ key: CFString) -> AnyObject? {
            if keyboard.client == nil { releasedClientAccesses += 1 }
            if key as String == kIOHIDPrimaryUsagePageKey { return NSNumber(value: kHIDPage_GenericDesktop) }
            if key as String == kIOHIDPrimaryUsageKey { return NSNumber(value: kHIDUsage_GD_Keyboard) }
            propertyReads.append(key as String)
            if key as String == SuperKeySupport.userMappingProperty { return keyboard.mapping as NSArray? }
            guard key as String == "HIDCapsLockState", keyboard.lockReadable else { return nil }
            return NSNumber(value: keyboard.lockOn)
        }
        func IOHIDServiceClientSetProperty(_ keyboard: Keyboard, _ key: CFString, _ value: AnyObject) -> Bool {
            if keyboard.client == nil { releasedClientAccesses += 1 }
            if key as String == SuperKeySupport.userMappingProperty,
               let mappings = value as? [[String: NSNumber]] {
                repairs += 1
                onMappingWrite?()
                keyboard.mapping = mappings.isEmpty ? nil : mappings
                return true
            }
            guard key as String == "HIDCapsLockState" else { return false }
            keyboard.lockOn = CFBooleanGetValue((value as! CFBoolean))
            keyboard.deviceWrites.append(keyboard.lockOn)
            return true
        }
        func capsLockIsOn() -> Bool? { lockReadable ? keyboards.contains { $0.lockOn } : nil }
        @discardableResult func setCapsLock(_ on: Bool) -> Bool {
            guard lockWritable else { return false }
            soloWrites.append(on)
            for keyboard in keyboards { keyboard.lockOn = on }
            return true
        }
        // Production receives keys on its dedicated tap thread.
        func runOnMainIfNeeded(_ work: @escaping () -> Void) { Queue.main.async(execute: work) }
        static func postKey(_ code: CGKeyCode) -> Bool { true }
        static func selectNextInputSource() { inputSourceChanges += 1 }
    }
    class RecordingState {
        typealias DispatchQueue = Queue
        static var tap: CFMachPort?
        static var runLoopSource: CFRunLoopSource?
        static var drainWatchdog: DispatchWorkItem?
        static var heldKeyCode: Int64?
        static var drainingKeyCode: Int64?
        static var drainGeneration = 0
        static var drainIsSettled: Bool { drainingKeyCode == nil }
        static var superState = SuperKeySupport.State()
        static var superKeyTap: CFMachPort?
        static var observingSession = false
        static var handler: ((Int64, GlobalShortcutModifiers, CGEventFlags) -> Void)?
        static func AXIsProcessTrusted() -> Bool { true }
        static func tearDown() {}
        static func armDrainWatchdog() {}
    }
    struct Pipeline {
        struct Filter {
            let name: String
            let request: Request
            let handle: (CGEvent) -> CGEvent?
        }
        var filters: [Filter] = []

        mutating func install(_ name: String, _ request: Request,
                              handle: @escaping (CGEvent) -> CGEvent?) {
            filters.removeAll { $0.name == name }
            // HID precedes session; head insertion precedes older filters only
            // at the same location. Reinstalling models a daemon restart.
            let index = filters.firstIndex {
                $0.request.location.rawValue > request.location.rawValue
                    || ($0.request.location == request.location && request.placement == .headInsertEventTap)
            } ?? filters.count
            filters.insert(Filter(name: name, request: request, handle: handle), at: index)
        }

        @discardableResult
        func send(_ event: CGEvent) -> CGEvent? {
            var current = event
            for filter in filters where filter.request.mask & (1 << event.type.rawValue) != 0 {
                guard let next = filter.handle(current) else { return nil }
                current = next
            }
            return current
        }
    }

    static func key(_ code: Int64, down: Bool = true, flags: CGEventFlags = [],
                    timestamp: UInt64 = mach_absolute_time()) -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down)!
        event.flags = flags
        event.timestamp = timestamp
        return event
    }

    static func run(_ suite: TestSuite) {
        let cleanup = SuperKeyService()
        let native = Keyboard(mapped: false)
        native.lockOn = true
        cleanup.keyboards = [native]
        cleanup.clearUnmappedCapsLock(reportedOn: false)
        suite.expect(cleanup.propertyReads == [SuperKeySupport.userMappingProperty, "HIDCapsLockState"]
                     && native.deviceWrites == [false] && cleanup.releasedClientAccesses == 0
                     && native.client == nil,
                     "Caps Lock cleanup keeps the HID client alive through keyboard selection, property reads and reset, then releases it")
        Tap.requests = []
        State.isEngaged = true
        let service = SuperKeyService()
        service.runEventTap()
        Queue.main.drain()
        suite.expect(Tap.requests.count == 1 && !service.isRunning && !State.isEngaged && service.clearedMappings == 1
                     && service.mappingFailure == .keyboardTapRefused,
                     "a refused keyboard tap stops the key and reports why, found \(String(describing: service.mappingFailure))")
        guard let request = Tap.requests.first else { return }
        defer {
            Tap.requests = []
            Tap.disabled = []
            Queue.main.pending = []
            Queue.main.delayed = []
            State.shared = State()
            State.isEngaged = false
            State.inputSourceChanges = 0
            Clock.systemUptime = 100
            RecordingState.handler = nil
            RecordingState.superState.reset()
            RecordingState.superKeyTap = nil
            RecordingState.heldKeyCode = nil
            RecordingState.drainingKeyCode = nil
            RecordingState.drainGeneration = 0
            RecordingState.observingSession = false
        }
        let trigger = SuperKeySupport.triggerKeyCode
        let consumer = Request(location: .cgSessionEventTap, placement: .headInsertEventTap,
                               mask: (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue))
        let rawFilter = Request(location: .cghidEventTap, placement: .headInsertEventTap, mask: consumer.mask)
        State.inputSourceChanges = 0

        for consumerStartsLast in [false, true] {
            let remapper = SuperKeyService()
            remapper.eventModifiers = [.control, .command]
            var seen: [(Int64, CGEventFlags)] = []
            var rawSeen: [(Int64, CGEventFlags)] = []
            var pipeline = Pipeline()
            let record: (CGEvent) -> CGEvent? = { event in
                seen.append((event.getIntegerValueField(.keyboardEventKeycode), event.flags))
                return event
            }
            let recordRaw: (CGEvent) -> CGEvent? = { event in
                rawSeen.append((event.getIntegerValueField(.keyboardEventKeycode), event.flags))
                return event
            }
            if !consumerStartsLast {
                pipeline.install("raw", rawFilter, handle: recordRaw)
                pipeline.install("consumer", consumer, handle: record)
            }
            pipeline.install("super", request) { remapper.handle(type: $0.type, event: $0)?.takeUnretainedValue() }
            if consumerStartsLast {
                pipeline.install("raw", rawFilter, handle: recordRaw)
                pipeline.install("consumer", consumer, handle: record)
            }
            for restarted in [false, true] {
                if restarted { pipeline.install("consumer", consumer, handle: record) }
                seen = []
                rawSeen = []
                pipeline.send(key(trigger))
                pipeline.send(key(8, flags: .maskAlternate))
                pipeline.send(key(8, down: false, flags: .maskAlternate))
                pipeline.send(key(trigger, down: false))
                pipeline.send(key(9, flags: .maskShift))
                let expected = remapper.eventModifiers.cgFlags.union(.maskAlternate)
                suite.expect(seen.map { $0.0 } == [8, 8, 9]
                        && seen.map { $0.1 } == [expected, expected, .maskShift]
                        && !remapper.state.isHeld && State.inputSourceChanges == 0 && remapper.soloWrites.isEmpty,
                             "session shortcuts see both halves with chosen and physical modifiers, never F18, "
                             + "and release preserves ordinary typing (consumer last: \(consumerStartsLast), restart: \(restarted))")
                suite.expect(rawSeen.map { $0.0 } == [trigger, 8, 8, trigger, 9]
                        && rawSeen.map { $0.1 } == [[], .maskAlternate, .maskAlternate, [], .maskShift],
                             "HID head filters such as keyboard debounce retain the original keys and flags "
                             + "in either startup order (filter last: \(consumerStartsLast))")
            }
        }

        // A field still owns the trigger ahead of the remapper, including solo
        // presses that would otherwise switch layouts or post Escape.
        State.shared = service
        State.isEngaged = true
        guard let keyboardPort = CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil) else {
            suite.expect(false, "the recorder fixture can allocate a local port")
            return
        }
        defer { CFMachPortInvalidate(keyboardPort) }
        service.tap = keyboardPort
        service.eventModifiers = [.control, .option, .command]
        var captured: [(Int64, GlobalShortcutModifiers)] = []
        let capture: (Int64, GlobalShortcutModifiers, CGEventFlags) -> Void = { code, modifiers, _ in
            captured.append((code, modifiers))
        }
        _ = ShortcutRecordingTap.begin(capture)
        guard let recordingRequest = Tap.requests.last, Tap.requests.count == 2 else {
            suite.expect(false, "the recorder requests a keyboard tap")
            return
        }
        ShortcutRecordingTap.handler = capture
        var recording = Pipeline()
        recording.install("super", request) { service.handle(type: $0.type, event: $0)?.takeUnretainedValue() }
        recording.install("recorder", recordingRequest) { ShortcutRecordingTap.handle(type: $0.type, event: $0)?.takeUnretainedValue() }
        var leaked = 0
        recording.install("consumer", consumer) { event in leaked += 1; return event }
        recording.install("super", request) { service.handle(type: $0.type, event: $0)?.takeUnretainedValue() }
        recording.send(key(trigger))
        recording.send(key(12, flags: .maskShift))
        recording.send(key(12, down: false, flags: .maskShift))
        recording.send(key(trigger, down: false))
        recording.send(key(trigger))
        recording.send(key(trigger, down: false))
        recording.send(key(0, flags: .maskCommand))
        recording.send(key(0, down: false, flags: .maskCommand))
        suite.expect(captured.map { $0.0 } == [12, 0]
                && captured.map { $0.1 } == [.validMask, .command]
                && leaked == 0 && State.inputSourceChanges == 0 && service.soloWrites.isEmpty && !service.state.isHeld,
                     "recording owns Super key chords and solo taps after a remapper restart, preserves ordinary shortcuts, "
                     + "and leaks no keys to a later session listener")

        // The kernel can already be sending F18 while readback is pending.
        captured = []
        State.isEngaged = false
        recording.send(key(trigger))
        recording.send(key(1))
        recording.send(key(1, down: false))
        recording.send(key(trigger, down: false))
        suite.expect(captured.map { $0.0 } == [1] && captured.first?.1 == service.eventModifiers,
                     "recording a chord before mapping confirmation captures the modifiers and never F18")

        recording.send(key(trigger))
        guard let replacementPort = CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil) else {
            suite.expect(false, "the recorder fixture can replace a local port")
            return
        }
        defer { CFMachPortInvalidate(replacementPort) }
        service.tap = replacementPort
        recording.send(key(2))
        recording.send(key(2, down: false))
        suite.expect(captured.last?.0 == 2 && captured.last?.1 == [],
                     "a replacement tap cannot inherit a held trigger whose release was lost")
        service.shouldStopTapThread = true
        recording.send(key(trigger))
        recording.send(key(trigger, down: false))
        suite.expect(captured.last?.0 == trigger && captured.last?.1 == [],
                     "F18 remains recordable once the Super Key stops")
        service.shouldStopTapThread = false
        CFMachPortInvalidate(replacementPort)
        captured = []
        recording.send(key(trigger))
        recording.send(key(trigger, down: false))
        suite.expect(captured.map { $0.0 } == [trigger],
                     "a disabled tap does not reserve F18")
        service.tap = nil

        // HID hardware carries mach ticks; synthetic events carry nanoseconds.
        // Both must keep the same 500 ms tap/hold boundary on Apple Silicon.
        let timebase = EventTimestamp.machTimebase
        let now = mach_absolute_time()
        let timestampKinds = request.location == .cghidEventTap ? [true, false] : [false]
        for hardware in timestampKinds {
            for duration in [UInt64(300_000_000), 700_000_000] {
                let remapper = SuperKeyService()
                remapper.tap = CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil)
                State.inputSourceChanges = 0
                let startTicks = now - 1_000_000_000 * timebase.denom / timebase.numer
                let endTicks = startTicks + duration * timebase.denom / timebase.numer
                let start = hardware ? startTicks : EventTimestamp.nanoseconds(ticks: startTicks, timebase: timebase)
                let end = hardware ? endTicks : EventTimestamp.nanoseconds(ticks: endTicks, timebase: timebase)
                _ = remapper.handle(type: .keyDown, event: key(trigger, timestamp: start))
                _ = remapper.handle(type: .keyUp, event: key(trigger, down: false, timestamp: end))
                Queue.main.drain()
                let longHold = duration > 500_000_000
                suite.expect(remapper.soloWrites == (longHold ? [true] : [])
                        && State.inputSourceChanges == (longHold ? 0 : 1),
                             "solo tap/hold timing survives the HID stage (hardware: \(hardware), ns: \(duration))")
            }
        }
        checkCapsLock(suite, request: request)
        checkKeyboardWait(suite)
        checkMappingRecheck(suite)

        // A mouse-tap timeout must not wipe an active keyboard Super Key hold,
        // while a keyboard-tap timeout still resets it.
        let timeoutService = SuperKeyService()
        _ = timeoutService.handle(type: .keyDown, event: key(trigger))
        _ = timeoutService.handle(type: .tapDisabledByTimeout, event: key(0), isMouseTap: true)
        let heldAfterMouseTimeout = timeoutService.state.isHeld
        _ = timeoutService.handle(type: .tapDisabledByTimeout, event: key(0), isMouseTap: false)
        suite.expect(heldAfterMouseTimeout && !timeoutService.state.isHeld,
                     "a mouse-tap timeout preserves keyboard hold state while a keyboard-tap timeout resets it")

        // Confirming an already-mapped keyboard with a matching guard writes
        // nothing. Listed one by one, the keyboard is left alone. With the
        // shared table, hidutil --set and the second readback are skipped.
        func confirmedAgain(servicesReadable: Bool) -> SuperKeyService {
            let service = SuperKeyService()
            service.tap = keyboardPort
            service.mappingGeneration = 1
            service.capturesMappedKeys = false
            service.servicesReadable = servicesReadable
            service.mappingGuard = MappingGuard(source: .capsLock)
            service.defaults.set(true, forKey: DefaultsKey.superKeyMappingApplied)
            service.defaults.set(SuperKeySource.capsLock.rawValue, forKey: DefaultsKey.superKeyMappedSource)
            service.keyboards = [Keyboard(mapped: true)]
            service.confirmMapping(for: keyboardPort, generation: 1, publishingRunState: false)
            service.mappingQueue.drain()
            Queue.main.drain()
            return service
        }
        let noopService = confirmedAgain(servicesReadable: true)
        suite.expect(noopService.repairs == 0 && noopService.capturesMappedKeys && noopService.isRunning,
                     "an already-mapped keyboard with an active guard is confirmed without a write")
        let sharedNoopService = confirmedAgain(servicesReadable: false)
        suite.expect(sharedNoopService.hidutilReads == 1 && sharedNoopService.repairs == 0
                     && sharedNoopService.capturesMappedKeys && sharedNoopService.isRunning,
                     "an already-mapped keyboard with an active guard skips redundant hidutil writes")
    }

    /// Wake, unlock and a connecting keyboard all end in the same check. No
    /// notification or device takes part: each entry point is called the way
    /// its observer calls it.
    private static func checkMappingRecheck(_ suite: TestSuite) {
        guard let port = CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil),
              let mousePort = CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil) else {
            suite.expect(false, "local ports represent the Super key taps while the mapping is rechecked")
            return
        }
        defer {
            CFMachPortInvalidate(port)
            CFMachPortInvalidate(mousePort)
            Tap.disabled = []
        }
        func running() -> SuperKeyService {
            Queue.main.pending = []
            Queue.main.delayed = []
            Tap.disabled = []
            let service = SuperKeyService()
            State.shared = service
            service.tap = port
            service.mouseTap = mousePort
            service.mappingGeneration = 1
            service.mappingGuard = MappingGuard(source: .capsLock)
            service.defaults.set(true, forKey: DefaultsKey.superKeyMappingApplied)
            service.defaults.set(SuperKeySource.capsLock.rawValue, forKey: DefaultsKey.superKeyMappedSource)
            service.keyboards = [Keyboard(mapped: true)]
            return service
        }
        func settle(_ service: SuperKeyService) {
            Queue.main.drain()
            service.mappingQueue.drain()
            Queue.main.drain()
        }

        // The reported case: one keyboard stays, another comes back unmapped.
        let service = running()
        let late = Keyboard(mapped: false)
        service.keyboards.append(late)
        service.scheduleMappingReapply(delays: [0.25, 1.0])
        settle(service)
        let waitedForTheDevice = late.mapping == nil && service.repairs == 0 && Queue.main.delayed.count == 1
        Queue.main.advance()
        settle(service)
        let mappedByTheCheck = late.mapping != nil && service.repairs == 1
        Queue.main.advance()
        settle(service)
        suite.expect(waitedForTheDevice && mappedByTheCheck && service.repairs == 1
                     && service.isRunning && service.mappingFailure == nil,
                     "a keyboard that connects beside a mapped one is mapped by the scheduled check, before its first press, "
                     + "and the next check writes nothing")
        Queue.main.advance()
        settle(service)
        suite.expect(Queue.main.delayed.isEmpty && service.reapplyWork == nil && service.repairs == 1,
                     "the mapping check ends with its last delay instead of repeating")

        let restarted = running()
        restarted.scheduleMappingReapply(delays: [0.25, 1.0])
        let replaced = restarted.reapplyWork
        restarted.scheduleMappingReapply(delays: [0.25])
        let readsBefore = restarted.hidutilReads
        Queue.main.advance()
        settle(restarted)
        let readsForOneCheck = restarted.hidutilReads - readsBefore
        Queue.main.advance()
        settle(restarted)
        suite.expect(replaced?.isCancelled == true && readsForOneCheck > 0
                     && restarted.hidutilReads - readsBefore == readsForOneCheck && Queue.main.delayed.isEmpty,
                     "a second keyboard event replaces the pending checks instead of adding to them")

        let stopping = running()
        stopping.keyboards.append(Keyboard(mapped: false))
        stopping.scheduleMappingReapply(delays: [0.25])
        let pending = stopping.reapplyWork
        stopping.stop()
        Queue.main.advance()
        settle(stopping)
        suite.expect(pending?.isCancelled == true && stopping.reapplyWork == nil && stopping.repairs == 0,
                     "turning the key off cancels a pending mapping check")

        // Waking or unlocking: the taps come back first, then the mapping is
        // checked at once and again while late keyboards settle.
        let woken = running()
        let unmapped = Keyboard(mapped: false)
        woken.keyboards = [unmapped]
        Tap.enable(tap: port, enable: false)
        Tap.enable(tap: mousePort, enable: false)
        woken.handleSystemWakeOrUnlock()
        let tapsAreBack = Tap.isEnabled(tap: port) && Tap.isEnabled(tap: mousePort)
        settle(woken)
        suite.expect(tapsAreBack, "waking or unlocking switches disabled taps back on")
        suite.expect(unmapped.mapping != nil && woken.repairs == 1 && Queue.main.delayed.count == 1,
                     "waking or unlocking restores a lost mapping without a key press and keeps checking while keyboards settle")

        let stopped = running()
        stopped.tap = nil
        Tap.enable(tap: mousePort, enable: false)
        stopped.handleSystemWakeOrUnlock()
        settle(stopped)
        suite.expect(!Tap.isEnabled(tap: mousePort) && stopped.reapplyWork == nil && stopped.hidutilReads == 0
                     && Queue.main.delayed.isEmpty,
                     "waking with the key off touches neither the taps nor the mapping")
        Queue.main.delayed = []
    }

    private static func checkKeyboardWait(_ suite: TestSuite) {
        let service = SuperKeyService()
        guard let port = CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil) else {
            suite.expect(false, "a local port represents the Super key tap waiting for a keyboard")
            return
        }
        defer { CFMachPortInvalidate(port) }
        service.tap = port
        service.tapThread = Thread {}
        service.mappingGeneration = 1
        State.shared = service
        State.isEngaged = false
        service.isRunning = false
        service.capturesMappedKeys = false

        func drainMapping() {
            service.mappingQueue.drain()
            Queue.main.drain()
        }
        service.tapDidStart(port)
        drainMapping()
        suite.expect(service.tap === port && !service.shouldStopTapThread && !service.isRunning
                     && !State.isEngaged && service.mappingFailure == nil,
                     "a launch without a keyboard keeps the tap available and reports no conflict")

        let trigger = SuperKeySupport.triggerKeyCode
        let down = key(trigger)
        let chord = key(8)
        let up = key(trigger, down: false)
        let raw = key(service.source.keyCode)
        raw.type = .flagsChanged
        let keysPassed = [down, chord, up, raw].allSatisfy {
            service.handle(type: $0.type, event: $0)?.takeUnretainedValue() === $0
        }
        var captured: [Int64] = []
        ShortcutRecordingTap.handler = { code, _, _ in captured.append(code) }
        _ = ShortcutRecordingTap.handle(type: .keyDown, event: down)
        _ = ShortcutRecordingTap.handle(type: .keyUp, event: up)
        ShortcutRecordingTap.handler = nil
        suite.expect(keysPassed && chord.flags.isEmpty && !service.state.isHeld
                     && service.keyboardTapForRecording == nil && captured == [trigger],
                     "an unverified keyboard keeps its native modifier and F18, including when recording a shortcut")
        service.mappingDidFinish(.applied, for: port, generation: 0, publishingRunState: true)
        suite.expect(!service.isRunning && !State.isEngaged && service.soloWrites.isEmpty,
                     "a confirmation from another generation cannot activate the waiting tap")
        func fireRetry() {
            Queue.main.advance()
            drainMapping()
        }
        fireRetry()
        suite.expect(service.presenceChecks == 1 && service.keyboardRetry != nil
                     && service.hidutilReads == 1 && service.repairs == 0 && !service.isRunning
                     && service.mappingFailure == nil,
                     "an absent HID keyboard keeps the service waiting without launching another mapping command")
        service.keyboards = [Keyboard(mapped: false)]
        service.presenceReadable = false
        var capturedDuringWrite = false
        service.onMappingWrite = {
            let modified = key(8)
            let intercepted = service.handle(type: .keyDown, event: down) == nil
            _ = service.handle(type: .keyDown, event: modified)
            _ = service.handle(type: .keyUp, event: up)
            capturedDuringWrite = intercepted && modified.flags == service.eventModifiers.cgFlags
                && service.keyboardTapForRecording === port && !service.isRunning
        }
        fireRetry()
        service.onMappingWrite = nil
        suite.expect(service.presenceChecks == 2 && service.keyboardRetry == nil
                     && capturedDuringWrite && service.isRunning && State.isEngaged
                     && service.soloWrites == [false],
                     "when the HID probe is unreadable the late keyboard is checked, armed before writing and activated without a raw press")
        service.presenceReadable = true

        var recordedModifiers: [GlobalShortcutModifiers] = []
        ShortcutRecordingTap.handler = { _, modifiers, _ in recordedModifiers.append(modifiers) }
        _ = ShortcutRecordingTap.handle(type: .keyDown, event: down)
        func wakeWithoutKeyboard() {
            service.keyboards = []
            service.confirmMapping(for: port, generation: service.mappingGeneration, publishingRunState: false)
            drainMapping()
        }
        wakeWithoutKeyboard()
        suite.expect(!service.isRunning && !State.isEngaged && service.keyboardTapForRecording == nil
                     && service.tap === port && service.keyboardRetry != nil,
                     "waking before the keyboard clears active status and releases F18 while waiting")
        service.keyboards = [Keyboard(mapped: false)]
        fireRetry()
        _ = ShortcutRecordingTap.handle(type: .keyDown, event: chord)
        ShortcutRecordingTap.handler = nil
        suite.expect(service.isRunning && service.soloWrites == [false, false] && recordedModifiers == [[]],
                     "reconnecting after wake completes startup and a recorder hold from the old keyboard is forgotten")

        wakeWithoutKeyboard()
        service.keyboards = [Keyboard(mapped: false)]
        service.onMappingWrite = { service.keyboards = [] }
        fireRetry()
        service.onMappingWrite = nil
        suite.expect(!service.capturesMappedKeys && service.keyboardRetry != nil
                     && !service.isRunning && service.mappingFailure == nil,
                     "disconnecting between write and readback releases F18 and returns to waiting")
        let writesBeforeConflict = service.repairs
        let foreign = Keyboard(mapped: false)
        foreign.mapping = [["HIDKeyboardModifierMappingSrc": NSNumber(value: service.source.usage),
                            "HIDKeyboardModifierMappingDst": NSNumber(value: 0x700000029)]]
        service.keyboards = [foreign]
        Queue.main.advance()
        service.mappingQueue.drain()
        suite.expect(!service.capturesMappedKeys && service.repairs == writesBeforeConflict,
                     "a conflict on the arriving device never arms the tap or reaches a mapping write")
        Queue.main.drain()
        suite.expect(!service.isRunning && service.mappingFailure == .foreignMapping
                     && service.keyboardTapForRecording == nil && service.keyboardRetry == nil,
                     "a keyboard arriving with a conflicting mapping is refused without capturing F18")
        let reads = service.hidutilReads
        fireRetry()
        suite.expect(service.hidutilReads == reads && !service.isRunning,
                     "a refused activation does not keep retrying after it stops")

        for alreadyQueued in [false, true] {
            let disabled = SuperKeyService()
            State.shared = disabled
            disabled.tap = port
            disabled.mappingDidFinish(.noKeyboard, for: port, generation: 0, publishingRunState: true)
            let scheduled = disabled.keyboardRetry
            if alreadyQueued { Queue.main.advance() }
            disabled.stop()
            Queue.main.advance()
            disabled.mappingQueue.drain()
            suite.expect(scheduled?.isCancelled == true && disabled.presenceChecks == 0
                         && disabled.repairs == 0 && !disabled.isRunning,
                         "disabling cancels a pending keyboard check, including one already on the mapping queue")
        }

        let perDevice = SuperKeyService()
        State.shared = perDevice
        perDevice.tap = port
        let mainKeyboard = Keyboard(mapped: false)
        let remoteKeyboard = Keyboard(mapped: false)
        let remoteF5Mapping: [String: NSNumber] = [
            "HIDKeyboardModifierMappingSrc": NSNumber(value: UInt64(0x70000003E)),
            "HIDKeyboardModifierMappingDst": NSNumber(value: UInt64(0)),
        ]
        let remotePowerMapping: [String: NSNumber] = [
            "HIDKeyboardModifierMappingSrc": NSNumber(value: UInt64(0x700000066)),
            "HIDKeyboardModifierMappingDst": NSNumber(value: UInt64(0x70000006F)),
        ]
        remoteKeyboard.mapping = [remoteF5Mapping, remotePowerMapping]
        perDevice.keyboards = [mainKeyboard, remoteKeyboard]
        perDevice.confirmMapping(for: port, generation: 0, publishingRunState: true)
        perDevice.mappingQueue.drain()
        Queue.main.drain()
        func mappingPairs(_ mapping: [[String: NSNumber]]?) -> Set<String> {
            Set((mapping ?? []).compactMap { entry in
                guard let s = entry["HIDKeyboardModifierMappingSrc"]?.uint64Value,
                      let d = entry["HIDKeyboardModifierMappingDst"]?.uint64Value
                else { return nil }
                return "\(s)->\(d)"
            })
        }
        let ownedPair = "\(SuperKeySource.capsLock.usage)->\(SuperKeySupport.triggerUsage)"
        let remotePairs = Set(["\(0x70000003E)->0", "\(0x700000066)->\(0x70000006F)"])
        suite.expect(perDevice.isRunning && perDevice.mappingFailure == nil
                     && mappingPairs(mainKeyboard.mapping) == [ownedPair]
                     && mappingPairs(remoteKeyboard.mapping) == remotePairs.union([ownedPair]),
                     "unrelated per-device mappings survive on their keyboard without blocking activation or copying onto others")
        perDevice.applyMapping(false)
        perDevice.mappingQueue.drain()
        suite.expect(mappingPairs(mainKeyboard.mapping).isEmpty
                     && mappingPairs(remoteKeyboard.mapping) == remotePairs,
                     "disabling removes only the owned mapping from each keyboard and preserves per-device rules")

        // What happens between the write and the readback must not be read
        // as a refusal. The readback goes by registry ID: the list can come
        // back reordered, a written keyboard can leave, another can arrive.
        func activated(_ boards: [Keyboard], duringFirstWrite change: @escaping (SuperKeyService) -> Void)
            -> SuperKeyService {
            let service = SuperKeyService()
            State.shared = service
            service.tap = port
            service.isRunning = false
            service.keyboards = boards
            var changed = false
            service.onMappingWrite = {
                guard !changed else { return }
                changed = true
                change(service)
            }
            service.confirmMapping(for: port, generation: 0, publishingRunState: true)
            service.mappingQueue.drain()
            Queue.main.drain()
            service.onMappingWrite = nil
            return service
        }
        func remoteBoard() -> Keyboard {
            let board = Keyboard(mapped: false)
            board.mapping = [remoteF5Mapping, remotePowerMapping]
            return board
        }
        let reorderedMain = Keyboard(mapped: false)
        let reorderedRemote = remoteBoard()
        let reordered = activated([reorderedMain, reorderedRemote]) { $0.keyboards.reverse() }
        suite.expect(reordered.isRunning && reordered.mappingFailure == nil
                     && mappingPairs(reorderedMain.mapping) == [ownedPair]
                     && mappingPairs(reorderedRemote.mapping) == remotePairs.union([ownedPair]),
                     "keyboards listed in another order for the readback are still confirmed, each against its own table")
        let arrival = Keyboard(mapped: false)
        let joined = activated([Keyboard(mapped: false), remoteBoard()]) { $0.keyboards.append(arrival) }
        suite.expect(joined.isRunning && joined.mappingFailure == nil && arrival.mapping == nil,
                     "a keyboard that arrives between the write and the readback does not turn the key off")
        let staying = Keyboard(mapped: false)
        let left = activated([staying, remoteBoard()]) { $0.keyboards.removeLast() }
        suite.expect(left.isRunning && left.mappingFailure == nil && mappingPairs(staying.mapping) == [ownedPair],
                     "a written keyboard that leaves before the readback does not turn the key off")

        // Only a keyboard whose table changes is written.
        let settled = SuperKeyService()
        State.shared = settled
        settled.tap = port
        settled.mappingGuard = MappingGuard(source: .capsLock)
        settled.defaults.set(true, forKey: DefaultsKey.superKeyMappingApplied)
        settled.defaults.set(SuperKeySource.capsLock.rawValue, forKey: DefaultsKey.superKeyMappedSource)
        let alreadyMapped = Keyboard(mapped: true)
        let newcomer = Keyboard(mapped: false)
        settled.keyboards = [alreadyMapped, newcomer]
        var writtenBoards = 0
        settled.onMappingWrite = { writtenBoards += 1 }
        settled.confirmMapping(for: port, generation: 0, publishingRunState: false)
        settled.mappingQueue.drain()
        Queue.main.drain()
        settled.onMappingWrite = nil
        suite.expect(writtenBoards == 1 && mappingPairs(newcomer.mapping) == [ownedPair]
                     && mappingPairs(alreadyMapped.mapping) == [ownedPair] && settled.mappingFailure == nil,
                     "repairing a new keyboard leaves the keyboards that already hold the mapping unwritten")

        // A second key that someone else mapped onto F18 stays a working
        // trigger, as it always was with one shared table.
        let secondTriggerService = SuperKeyService()
        State.shared = secondTriggerService
        secondTriggerService.tap = port
        secondTriggerService.isRunning = false
        let cleanBoard = Keyboard(mapped: false)
        let secondTriggerBoard = Keyboard(mapped: false)
        secondTriggerBoard.mapping = [[
            "HIDKeyboardModifierMappingSrc": NSNumber(value: UInt64(0x70000003E)),
            "HIDKeyboardModifierMappingDst": NSNumber(value: SuperKeySupport.triggerUsage),
        ]]
        let secondTriggerPair = "\(0x70000003E)->\(SuperKeySupport.triggerUsage)"
        secondTriggerService.keyboards = [cleanBoard, secondTriggerBoard]
        secondTriggerService.confirmMapping(for: port, generation: 0, publishingRunState: true)
        secondTriggerService.mappingQueue.drain()
        Queue.main.drain()
        suite.expect(secondTriggerService.isRunning && secondTriggerService.mappingFailure == nil
                     && mappingPairs(cleanBoard.mapping) == [ownedPair]
                     && mappingPairs(secondTriggerBoard.mapping) == [ownedPair, secondTriggerPair],
                     "another key mapped onto F18 on one keyboard neither blocks activation nor loses its mapping")

        let sourceConflictService = SuperKeyService()
        State.shared = sourceConflictService
        sourceConflictService.tap = port
        let untouchedBoard = Keyboard(mapped: false)
        let sourceConflictBoard = Keyboard(mapped: false)
        sourceConflictBoard.mapping = [[
            "HIDKeyboardModifierMappingSrc": NSNumber(value: SuperKeySource.capsLock.usage),
            "HIDKeyboardModifierMappingDst": NSNumber(value: UInt64(0x700000029)),
        ]]
        sourceConflictService.keyboards = [untouchedBoard, sourceConflictBoard]
        sourceConflictService.confirmMapping(for: port, generation: 0, publishingRunState: true)
        sourceConflictService.mappingQueue.drain()
        Queue.main.drain()
        suite.expect(!sourceConflictService.isRunning && sourceConflictService.mappingFailure == .foreignMapping
                     && mappingPairs(untouchedBoard.mapping).isEmpty
                     && mappingPairs(sourceConflictBoard.mapping)
                        == ["\(SuperKeySource.capsLock.usage)->\(0x700000029)"],
                     "the selected key mapped elsewhere on one keyboard still refuses activation and no keyboard is written")

        // When the keyboards cannot be listed one by one, the shared table
        // still applies and clears the mapping.
        let shared = SuperKeyService()
        State.shared = shared
        shared.tap = port
        shared.isRunning = false
        shared.servicesReadable = false
        let sharedFirst = Keyboard(mapped: false)
        let sharedSecond = Keyboard(mapped: false)
        shared.keyboards = [sharedFirst, sharedSecond]
        shared.confirmMapping(for: port, generation: 0, publishingRunState: true)
        shared.mappingQueue.drain()
        Queue.main.drain()
        let sharedApplied = shared.isRunning && shared.repairs == 1
            && mappingPairs(sharedFirst.mapping) == [ownedPair] && mappingPairs(sharedSecond.mapping) == [ownedPair]
        shared.applyMapping(false)
        shared.mappingQueue.drain()
        suite.expect(sharedApplied && shared.repairs == 2
                     && mappingPairs(sharedFirst.mapping).isEmpty && mappingPairs(sharedSecond.mapping).isEmpty,
                     "keyboards that cannot be listed one by one still get and lose the mapping through the shared table")
    }

    private static func checkCapsLock(_ suite: TestSuite, request: Request) {
        let service = SuperKeyService()
        service.soloAction = .capsLock
        service.defaults.set(true, forKey: DefaultsKey.superKeyMappingApplied)
        service.defaults.set(SuperKeySource.capsLock.rawValue, forKey: DefaultsKey.superKeyMappedSource)
        guard let port = CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil) else {
            suite.expect(false, "a local port represents the live tap in the Caps Lock contract")
            return
        }
        defer { CFMachPortInvalidate(port) }
        service.tap = port
        let first = Keyboard(mapped: true)
        let second = Keyboard(mapped: true)
        service.keyboards = [first, second]
        var pipeline = Pipeline()
        pipeline.install("super", request) { service.handle(type: $0.type, event: $0)?.takeUnretainedValue() }
        let trigger = SuperKeySupport.triggerKeyCode
        func flagsChanged(_ source: SuperKeySource, _ flags: CGEventFlags) -> CGEvent? {
            let raw = key(source.keyCode, flags: flags)
            raw.type = .flagsChanged
            return pipeline.send(raw)
        }
        func tapAlone(flags: CGEventFlags = []) {
            pipeline.send(key(trigger, flags: flags))
            pipeline.send(key(trigger, down: false, flags: flags))
        }

        tapAlone()
        Queue.main.drain()
        let echo = flagsChanged(.capsLock, .maskAlphaShift)
        Clock.systemUptime += 1
        service.mappingQueue.drain()
        service.finishStart()
        suite.expect(echo == nil && first.lockOn && second.lockOn && service.soloWrites == [true]
                && first.deviceWrites.isEmpty && second.deviceWrites.isEmpty,
               "a delayed lock notification and a late mapping confirmation preserve the solo tap on both keyboards")

        // The other ordering: a raw notification runs between F18 down and up.
        pipeline.send(key(trigger, flags: .maskAlphaShift))
        _ = flagsChanged(.capsLock, .maskAlphaShift)
        service.mappingQueue.drain()
        pipeline.send(key(trigger, down: false, flags: .maskAlphaShift))
        Queue.main.drain()
        _ = flagsChanged(.capsLock, [])
        service.mappingQueue.drain()
        suite.expect(!first.lockOn && !second.lockOn && service.soloWrites == [true, false],
                     "the second solo tap turns capitals off with a raw event before release and another after it")

        tapAlone()
        Queue.main.drain()
        let native = Keyboard(mapped: false)
        native.lockOn = true
        native.lockReadable = false
        service.keyboards.append(native)
        _ = flagsChanged(.capsLock, [])
        service.mappingQueue.drain()
        suite.expect(native.deviceWrites == [false] && native.mapping == nil && first.lockOn && second.lockOn
                && service.repairs == 0 && service.soloWrites == [true, false, true],
               "an unmapped keyboard still gets its own reset when the lock read fails and remapping is throttled")
        Clock.systemUptime += service.mappingRepairInterval
        native.lockOn = true
        var resetBeforeMapping = false
        service.onMappingWrite = { resetBeforeMapping = !native.lockOn }
        _ = flagsChanged(.capsLock, .maskAlphaShift)
        service.mappingQueue.drain()
        service.onMappingWrite = nil
        let attachWrites = native.deviceWrites
        // An unreadable native lock is reset on each raw event and again
        // when performMapping checks the device immediately before the write.
        suite.expect(resetBeforeMapping && attachWrites == [false, false, false]
                && native.mapping != nil && service.repairs == 1
                && first.deviceWrites.isEmpty && second.deviceWrites.isEmpty,
               "a raw press on a new keyboard is neutralized before its mapping is installed")

        service.eventSource = .rightCommand
        service.lockReadable = false
        tapAlone(flags: .maskAlphaShift)
        Queue.main.drain()
        let passes = flagsChanged(.capsLock, .maskAlphaShift)
        _ = flagsChanged(.rightCommand, .maskAlphaShift)
        service.mappingQueue.drain()
        suite.expect(passes != nil && service.soloWrites == [true, false, true, false]
                && first.deviceWrites.isEmpty && native.deviceWrites == attachWrites,
               "a right Command solo tap can toggle capitals from the event flags and its raw key leaves the lock alone")

        service.eventSource = .capsLock
        native.mapping = nil
        native.lockOn = true
        _ = flagsChanged(.capsLock, .maskAlphaShift)
        tapAlone()
        service.mappingGeneration += 1
        Queue.main.drain()
        service.mappingQueue.drain()
        suite.expect(native.lockOn && service.soloWrites == [true, false, true, false]
                && native.deviceWrites == attachWrites,
               "queued solo and raw Caps Lock work cannot change the keyboard after that tap has stopped")

        native.lockOn = false
        service.lockReadable = true
        tapAlone()
        tapAlone()
        native.lockOn = true
        _ = flagsChanged(.capsLock, .maskAlphaShift)
        Queue.main.drain()
        service.mappingQueue.drain()
        suite.expect(service.soloWrites.suffix(2) == [true, false] && !first.lockOn
                && !second.lockOn && !native.lockOn,
               "two queued solo releases toggle in order even if a later native key turns the lock on before main runs")

        service.mappingGeneration += 1
        first.lockOn = true
        service.lockWritable = false
        let previousWrites = service.soloWrites
        tapAlone(flags: .maskAlphaShift)
        Queue.main.drain()
        service.lockWritable = true
        service.finishStart()
        suite.expect(!first.lockOn && service.soloWrites == previousWrites + [false],
                     "a failed solo write on a new tap cannot suppress its initial reset")
    }
}
