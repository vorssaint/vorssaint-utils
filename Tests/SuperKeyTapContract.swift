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
        let token = UUID()
        static func start(source: SuperKeySource) -> Self? { Self(source: source) }
        func stop() -> Bool { false }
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

        var rejectsWrite = false
        var onRefusal: (() -> Void)?
        var unreadable = false
        var emptyPropertyOnRead: Int?
        var absentReads = 0
        var unreadableReads = 0
        var afterWrite: (() -> Void)?
        var onNativeMappingRead: (() -> Void)?
        init(mapped: Bool, id: UInt64? = nil) {
            Self.lastRegistryID += 1
            registryID = NSNumber(value: id ?? Self.lastRegistryID)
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
        var serviceReads = 0
        var repairs = 0
        var onMappingWrite: (() -> Void)?
        var presenceChecks = 0
        var presenceReadable = true
        let defaults = MappingDefaults()
        var mappingStore = SuperKeyMappingGuard.Store(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            boot: UUID()
        )
        deinit {
            if let directory = mappingStore.directory { try? FileManager.default.removeItem(at: directory) }
        }
        var mappingGuard: MappingGuard?
        var keyboardRetry: DispatchWorkItem?
        var keyboardRetryDelay: TimeInterval = 0.25
        var keyboards: [Keyboard] = []
        typealias IOHIDServiceClient = Keyboard
        let kHIDPage_GenericDesktop = 1
        let kHIDUsage_GD_Keyboard = 6
        let kIOHIDPrimaryUsagePageKey = "PrimaryUsagePage"
        let kIOHIDPrimaryUsageKey = "PrimaryUsage"
        var releasedClientAccesses = 0
        var missedLists = 0
        var omitFirstOnList: Int?
        var partialLists = 0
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
        func clearLeftoverMapping(synchronously: Bool = false) {
            clearedMappings += 1
            (self as? SuperKeyService)?.applyMapping(false, synchronously: synchronously)
        }
        func forgetHeldKey() { state.reset() }
        func armHeldKeyWatchdog() {}
        func cancelHeldKeyWatchdog() {}
        func observeWake() {}
        func stopKeyboardObservation() {}
        static func hasKeyboardService() -> Bool? {
            shared.presenceChecks += 1
            return shared.presenceReadable ? !shared.keyboards.isEmpty : nil
        }
        func keyboardAccess(_ ownedIDs: Set<UInt64>?) -> SuperKeyMappingGuard.KeyboardAccess<Keyboard> {
            let client = EventSystemClient()
            return SuperKeyMappingGuard.KeyboardAccess(
                keyboards: { [self] in
                    guard let list = IOHIDEventSystemClientCopyServices(client) as? [Keyboard] else { return nil }
                    let omit = omitFirstOnList == 1 || partialLists > 0
                    if partialLists > 0 { partialLists -= 1 }
                    if let count = omitFirstOnList { omitFirstOnList = count - 1 }
                    return list.dropFirst(omit ? 1 : 0).compactMap { board in
                        let id = board.registryID.uint64Value
                        guard ownedIDs?.contains(id) != false else { return nil }
                        return (board, id)
                    }
                },
                table: { keyboard in
                    if keyboard.unreadableReads > 0 {
                        keyboard.unreadableReads -= 1
                        return nil
                    }
                    if keyboard.absentReads > 0 {
                        keyboard.absentReads -= 1
                        return .absent
                    }
                    if let count = keyboard.emptyPropertyOnRead {
                        keyboard.emptyPropertyOnRead = count - 1
                        if count == 1 { return .absent }
                    }
                    return keyboard.unreadable ? nil : SuperKeyMappingGuard.Table.read(keyboard.mapping)
                },
                write: { [self] keyboard, mappings in
                    guard !keyboard.rejectsWrite else { keyboard.onRefusal?(); return false }
                    keyboard.client = client
                    return IOHIDServiceClientSetProperty(keyboard, SuperKeySupport.userMappingProperty as CFString,
                                                         SuperKeySupport.mappingProperty(mappings) as CFArray)
                },
                departed: { [self] id in !keyboards.contains { $0.registryID.uint64Value == id } },
                isKeyboard: { _ in true }
            )
        }
        func seedOwnership() {
            let handle = MappingGuard(source: eventSource)
            mappingGuard = handle
            let saved = mappingStore.withLock { boot, _, save in
                save(.init(boot: boot, token: handle.token, source: eventSource,
                           ids: Set(keyboards.map { $0.registryID.uint64Value })))
            }
            precondition(saved == true)
        }
        func IOHIDEventSystemClientCreateSimpleClient(_ allocator: CFAllocator?) -> EventSystemClient {
            EventSystemClient()
        }
        func IOHIDEventSystemClientCopyServices(_ client: EventSystemClient) -> AnyObject? {
            guard servicesReadable else { return nil }
            if missedLists > 0 { missedLists -= 1; return nil }
            serviceReads += 1
            for keyboard in keyboards { keyboard.client = client }
            return keyboards as NSArray
        }
        func IOHIDServiceClientConformsTo(_ keyboard: Keyboard, _ page: UInt32, _ usage: UInt32) -> Int {
            if keyboard.client == nil { releasedClientAccesses += 1 }
            return 1
        }
        func IOHIDServiceClientGetRegistryID(_ keyboard: Keyboard) -> NSNumber { keyboard.registryID }
        func IOHIDServiceClientCopyProperty(_ keyboard: Keyboard, _ key: CFString) -> AnyObject? {
            if keyboard.client == nil { releasedClientAccesses += 1 }
            if key as String == kIOHIDPrimaryUsagePageKey { return NSNumber(value: kHIDPage_GenericDesktop) }
            if key as String == kIOHIDPrimaryUsageKey { return NSNumber(value: kHIDUsage_GD_Keyboard) }
            propertyReads.append(key as String)
            if key as String == SuperKeySupport.userMappingProperty {
                keyboard.onNativeMappingRead?()
                return keyboard.mapping as NSArray?
            }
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
                keyboard.afterWrite?()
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
        static var functionKeyHandler: ((CGEventType, CGEvent) -> Bool)?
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
        _ = cleanup.clearUnmappedCapsLock(reportedOn: false)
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
        let fnFlags = CGEvent(source: nil)!
        fnFlags.setIntegerValueField(.keyboardEventKeycode, value: 63)
        suite.expect(ShortcutRecordingTap.handle(type: .flagsChanged, event: fnFlags) != nil
            && captured.isEmpty, "ordinary recording forwards modifier events without treating them as keys")
        ShortcutRecordingTap.functionKeyHandler = { type, _ in type == .flagsChanged }
        suite.expect(ShortcutRecordingTap.handle(type: .flagsChanged, event: fnFlags) == nil
            && captured.isEmpty, "opt-in Fn recording can own modifier events ahead of native actions")
        ShortcutRecordingTap.functionKeyHandler = nil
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

        // Confirming an already-mapped keyboard with a matching guard writes nothing.
        func confirmedAgain(missedLists: Int) -> SuperKeyService {
            let service = SuperKeyService()
            service.tap = keyboardPort
            service.mappingGeneration = 1
            service.capturesMappedKeys = false
            service.missedLists = missedLists
            service.keyboards = [Keyboard(mapped: true)]
            service.seedOwnership()
            service.confirmMapping(for: keyboardPort, generation: 1, publishingRunState: false)
            service.mappingQueue.drain()
            Queue.main.drain()
            return service
        }
        let noopService = confirmedAgain(missedLists: 0)
        suite.expect(noopService.repairs == 0 && noopService.capturesMappedKeys && noopService.isRunning,
                     "an already-mapped keyboard with an active guard is confirmed without a write")
        let retriedService = confirmedAgain(missedLists: 1)
        suite.expect(retriedService.serviceReads == 2 && retriedService.repairs == 0
                     && retriedService.capturesMappedKeys && retriedService.isRunning,
                     "a fresh client recovers an unreadable list without rewriting a confirmed keyboard")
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
            service.keyboards = [Keyboard(mapped: true)]
            service.seedOwnership()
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
        let readsBefore = restarted.serviceReads
        Queue.main.advance()
        settle(restarted)
        let readsForOneCheck = restarted.serviceReads - readsBefore
        Queue.main.advance()
        settle(restarted)
        suite.expect(replaced?.isCancelled == true && readsForOneCheck > 0
                     && restarted.serviceReads - readsBefore == readsForOneCheck && Queue.main.delayed.isEmpty,
                     "a second keyboard event replaces the pending checks instead of adding to them")

        let stopping = running()
        stopping.keyboards.append(Keyboard(mapped: false))
        stopping.scheduleMappingReapply(delays: [0.25])
        let pending = stopping.reapplyWork
        stopping.stop()
        Queue.main.advance()
        settle(stopping)
        suite.expect(pending?.isCancelled == true && stopping.reapplyWork == nil && stopping.repairs == 1
                     && stopping.keyboards.allSatisfy { $0.mapping == nil },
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
        suite.expect(!Tap.isEnabled(tap: mousePort) && stopped.reapplyWork == nil && stopped.serviceReads == 0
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
                     && service.serviceReads == 1 && service.repairs == 0 && !service.isRunning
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
        let reads = service.serviceReads
        fireRetry()
        suite.expect(service.serviceReads == reads && !service.isRunning,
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
        let alreadyMapped = Keyboard(mapped: true)
        let newcomer = Keyboard(mapped: false)
        settled.keyboards = [alreadyMapped]
        settled.seedOwnership()
        settled.keyboards.append(newcomer)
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

        checkMappingOwnership(suite, port: port, external: remoteF5Mapping)
    }

    private static func checkMappingOwnership(_ suite: TestSuite, port: CFMachPort,
                                              external: [String: NSNumber]) {
        func makeService(_ boards: [Keyboard]) -> SuperKeyService {
            let service = SuperKeyService()
            service.tap = port
            service.keyboards = boards
            service.capturesMappedKeys = false
            return service
        }
        func enable(_ service: SuperKeyService) {
            service.applyMapping(true, expectedTap: port, generation: service.mappingGeneration,
                                 synchronously: true)
        }
        func recover(_ service: SuperKeyService, _ handle: MappingGuard) -> Bool {
            SuperKeyMappingGuard.clear(store: service.mappingStore, token: handle.token,
                                       source: handle.source, access: service.keyboardAccess)
        }
        let original = [external] + Keyboard.superMapping
        for owned in [false, true] {
            for refused in [false, true] {
                let board = Keyboard(mapped: false)
                let service = makeService([board])
                board.mapping = [external]
                if owned { enable(service) }
                let before = board.mapping
                // Only the native lock client can see the actual table.
                board.absentReads = 4
                board.rejectsWrite = refused
                var attempted = false
                board.onRefusal = { attempted = true }
                enable(service)
                let unchanged = !attempted && service.repairs == (owned ? 1 : 0) && board.mapping == before
                board.absentReads = 0
                board.rejectsWrite = false
                service.applyMapping(false, synchronously: true)
                let restored = board.mapping == [external] && !service.mappingStore.hasPending
                enable(service)
                let active = service.capturesMappedKeys && board.mapping == Keyboard.superMapping + [external]
                service.applyMapping(false, synchronously: true)
                suite.expect(unchanged && restored && active && board.mapping == [external],
                             "a conflicting native read prevents a blind rewrite and preserves earlier ownership")
            }
        }

        for throttled in [false, true] {
            for emergency in [false, true] {
                for observed in [[], [external]] {
                    let first = Keyboard(mapped: false)
                    first.mapping = [external]
                    let service = makeService([first])
                    enable(service)
                    guard let handle = service.mappingGuard else {
                        suite.expect(false, "a confirmed mapping has a guard")
                        return
                    }
                    let added = Keyboard(mapped: false)
                    service.keyboards.append(added)
                    first.lockOn = true
                    first.onNativeMappingRead = { first.mapping = observed }
                    if throttled {
                        let raw = key(SuperKeySource.capsLock.keyCode, flags: .maskAlphaShift)
                        raw.type = .flagsChanged
                        _ = service.handle(type: .flagsChanged, event: raw)
                        service.mappingQueue.drain()
                        first.mapping = original
                    } else {
                        added.afterWrite = { first.mapping = original }
                        enable(service)
                        added.afterWrite = nil
                    }
                    first.onNativeMappingRead = nil
                    let repaired = throttled ? added.mapping == nil : added.mapping == Keyboard.superMapping
                    if emergency {
                        service.mappingStore.endActivation()
                        _ = recover(service, handle)
                    } else {
                        service.stop(synchronously: true)
                    }
                    suite.expect(repaired && first.deviceWrites == [false] && first.mapping == original
                                 && added.mapping == nil && !service.mappingStore.hasPending,
                                 "a native Caps Lock reset retires a lost rule before cleanup can delete its replacement")
                }
            }
        }

        for emergency in [false, true] {
            for recheck in [false, true] {
                let a = Keyboard(mapped: false)
                let b = Keyboard(mapped: false)
                b.mapping = original
                let service = makeService([a])
                enable(service)
                guard let handle = service.mappingGuard else {
                    suite.expect(false, "the first keyboard has a live guard")
                    return
                }
                service.keyboards = [b, a]
                if recheck { enable(service) }
                let active = a.mapping == Keyboard.superMapping && b.mapping == original
                    && service.repairs == 1 && service.capturesMappedKeys
                if emergency {
                    suite.expect(recover(service, handle), "the crash guard can read the service's journal")
                } else {
                    service.applyMapping(false, synchronously: true)
                }
                suite.expect(active && a.mapping == nil && b.mapping == original
                             && service.repairs == 2 && !service.mappingStore.hasPending,
                             "only the service we wrote loses its F18 rule (guard: \(emergency), repair: \(recheck))")
            }
        }

        let before = Keyboard(mapped: true)
        let legacy = makeService([before])
        legacy.defaults.set(true, forKey: DefaultsKey.superKeyMappingApplied)
        legacy.defaults.set("capsLock", forKey: DefaultsKey.superKeyMappedSource)
        legacy.applyMapping(false, synchronously: true)
        enable(legacy)
        suite.expect(legacy.repairs == 0 && !legacy.capturesMappedKeys && before.mapping == Keyboard.superMapping
                     && !legacy.mappingStore.hasPending,
                     "a legacy source marker cannot clear or adopt a preexisting mapping even on one keyboard")

        let a = Keyboard(mapped: false)
        let service = makeService([a])
        enable(service)
        let old = service.mappingGuard!
        let b = Keyboard(mapped: false)
        b.mapping = [external]
        service.keyboards.append(b)
        enable(service)
        a.mapping?.append(external)
        service.applyMapping(false, synchronously: true)
        suite.expect(a.mapping == [external] && b.mapping == [external] && !service.mappingStore.hasPending,
                     "a repaired keyboard and the original lose their own rules while later external changes survive")
        service.mappingGeneration += 1
        enable(service)
        suite.expect(recover(service, old) && a.mapping == Keyboard.superMapping + [external]
                     && b.mapping == a.mapping && service.mappingStore.hasPending,
                     "a delayed guard from a previous activation cannot clear the new activation")
        service.servicesReadable = false
        service.applyMapping(false, synchronously: true)
        let pending = service.mappingStore.hasPending && a.mapping == Keyboard.superMapping + [external]
        service.servicesReadable = true
        b.unreadable = true
        service.applyMapping(false, synchronously: true)
        let partial = service.mappingStore.hasPending && a.mapping == [external] && b.mapping != [external]
        a.mapping = original
        b.unreadable = false
        service.applyMapping(false, synchronously: true)
        suite.expect(pending && partial && !service.mappingStore.hasPending && a.mapping == original
                     && b.mapping == [external], "an unreadable list never causes a broadcast and only unfinished clears are retried")

        let transient = makeService([Keyboard(mapped: false)])
        enable(transient)
        transient.keyboards[0].emptyPropertyOnRead = 1
        transient.applyMapping(false, synchronously: true)
        suite.expect(transient.repairs == 2 && transient.keyboards[0].mapping == nil
                     && !transient.mappingStore.hasPending,
                     "one absent property cannot falsely confirm cleanup while the service is still mapped")

        // Lose one observation, not the service. The mapping is still live
        // at the next read, including when the other keyboard looks identical.
        for read in [1, 2] {
            for emptyProperty in [true, false] {
                let first = Keyboard(mapped: false)
                let other = Keyboard(mapped: false)
                other.mapping = original
                let active = makeService([first])
                enable(active)
                active.keyboards.append(other)
                if emptyProperty { first.emptyPropertyOnRead = read }
                else { active.omitFirstOnList = read }
                enable(active)
                let tracked = active.mappingStore.hasPending && active.repairs == 1
                active.applyMapping(false, synchronously: true)
                suite.expect(tracked && first.mapping == nil && other.mapping == original
                             && active.repairs == 2 && !active.mappingStore.hasPending,
                             "recheck retains ownership on one missing observation (property: \(emptyProperty), read: \(read))")
            }

            let clearing = makeService([Keyboard(mapped: false)])
            enable(clearing)
            let board = clearing.keyboards[0]
            // On the second listing the clear has already run. Simulate
            // refusal so a missed service would lose an outstanding retry.
            board.rejectsWrite = read == 2
            clearing.omitFirstOnList = read
            clearing.applyMapping(false, synchronously: true)
            let pendingRetry = read == 1 || clearing.mappingStore.hasPending
            board.rejectsWrite = false
            clearing.applyMapping(false, synchronously: true)
            suite.expect(pendingRetry && board.mapping == nil && !clearing.mappingStore.hasPending,
                         "cleanup retains ownership on one missing service (read: \(read))")
        }

        let starting = makeService([Keyboard(mapped: false)])
        starting.omitFirstOnList = 2
        enable(starting)
        let trackedAtStartup = starting.mappingStore.hasPending && starting.repairs == 1
        starting.applyMapping(false, synchronously: true)
        suite.expect(trackedAtStartup && starting.keyboards[0].mapping == nil && starting.repairs == 2,
                     "activation retains ownership when only its readback omits a service")

        let newBoard = Keyboard(mapped: false)
        newBoard.mapping = original
        let existing = makeService([Keyboard(mapped: false)])
        enable(existing)
        existing.keyboards.append(newBoard)
        newBoard.emptyPropertyOnRead = 1
        enable(existing)
        existing.applyMapping(false, synchronously: true)
        suite.expect(existing.keyboards[0].mapping == nil && newBoard.mapping == original
                     && existing.repairs == 2, "a transient empty property on a foreign keyboard never grants ownership")

        let unplugged = Keyboard(mapped: false)
        let reconnect = makeService([unplugged])
        enable(reconnect)
        reconnect.keyboards = []
        enable(reconnect)
        let replacement = Keyboard(mapped: true, id: unplugged.registryID.uint64Value)
        reconnect.keyboards = [replacement]
        reconnect.applyMapping(false, synchronously: true)
        suite.expect(replacement.mapping == Keyboard.superMapping && !reconnect.mappingStore.hasPending,
                     "a departed keyboard cannot transfer its claim to a reused ID")

        let rebooted = makeService([Keyboard(mapped: false)])
        enable(rebooted)
        rebooted.mappingStore = .init(directory: rebooted.mappingStore.directory, boot: UUID())
        rebooted.applyMapping(false, synchronously: true)
        suite.expect(!rebooted.mappingStore.hasPending && rebooted.keyboards.first?.mapping == Keyboard.superMapping,
                     "the same registry ID on a later boot provides no ownership")

        let refused = Keyboard(mapped: false)
        refused.rejectsWrite = true
        let allowed = Keyboard(mapped: false)
        let failed = makeService([allowed, refused])
        enable(failed)
        refused.mapping = original
        failed.applyMapping(false, synchronously: true)
        suite.expect(allowed.mapping == nil && refused.mapping == original && failed.repairs == 2,
                     "a refused write never authorizes removing an identical entry installed later")

        let otherWriter = Keyboard(mapped: false)
        otherWriter.rejectsWrite = true
        otherWriter.onRefusal = { [weak otherWriter] in otherWriter?.mapping = Keyboard.superMapping }
        let concurrent = makeService([otherWriter])
        enable(concurrent)
        concurrent.applyMapping(false, synchronously: true)
        suite.expect(otherWriter.mapping == Keyboard.superMapping && concurrent.repairs == 0
                     && !concurrent.capturesMappedKeys && !concurrent.mappingStore.hasPending,
                     "identical readback after a refused setter cannot establish ownership")

        let changed = Keyboard(mapped: false)
        let racing = makeService([Keyboard(mapped: false), changed])
        racing.onMappingWrite = { changed.mapping = original }
        enable(racing)
        racing.onMappingWrite = nil
        racing.applyMapping(false, synchronously: true)
        suite.expect(changed.mapping == original && racing.repairs == 2 && racing.keyboards[0].mapping == nil,
                     "a rule installed between planning and the second write is neither overwritten nor claimed")

        let duplicate = makeService([Keyboard(mapped: false, id: 77), Keyboard(mapped: false, id: 77)])
        enable(duplicate)
        suite.expect(duplicate.repairs == 0 && !duplicate.mappingStore.hasPending,
                     "ambiguous service IDs cannot authorize a mapping")

        let switching = makeService([Keyboard(mapped: false)])
        enable(switching)
        switching.eventSource = .rightCommand
        enable(switching)
        let switched = SuperKeySupport.parseMappings(property: switching.keyboards[0].mapping)
            == [SuperKeyMapping(source: SuperKeySource.rightCommand.usage, destination: SuperKeySupport.triggerUsage)]
        switching.applyMapping(false)
        switching.stop(synchronously: true)
        suite.expect(switched && switching.keyboards[0].mapping == nil && !switching.mappingStore.hasPending,
                     "a source change retires Caps Lock first and synchronous suspension drains a queued clear")

        // Exercise the real boot lookup and directory lock on each CI host.
        let primary = makeService([Keyboard(mapped: false)])
        let contender = makeService(primary.keyboards)
        primary.mappingStore = .init(directory: primary.mappingStore.directory)
        contender.mappingStore = .init(directory: primary.mappingStore.directory)
        primary.onMappingWrite = { enable(contender) }
        enable(primary)
        primary.onMappingWrite = nil
        enable(contender)
        contender.applyMapping(false, synchronously: true)
        suite.expect(primary.mappingStore.boot != nil && primary.mappingStore.boot == contender.mappingStore.boot
                     && primary.keyboards[0].mapping == Keyboard.superMapping && primary.repairs == 1
                     && contender.repairs == 0 && !contender.capturesMappedKeys,
                     "a second instance cannot take an in-flight or active mapping for a crash remnant")
        primary.applyMapping(false, synchronously: true)
        enable(contender)
        contender.applyMapping(false, synchronously: true)
        suite.expect(primary.repairs == 2 && contender.repairs == 2 && primary.keyboards[0].mapping == nil,
                     "the next instance can activate and restore after the owner releases its lease")

        let noBoot = makeService([Keyboard(mapped: false)])
        noBoot.mappingStore = .init(directory: noBoot.mappingStore.directory, boot: nil)
        enable(noBoot)
        suite.expect(noBoot.repairs == 0 && !noBoot.capturesMappedKeys,
                     "a missing boot session cannot leave an unrecoverable mapping")

        let unavailable = makeService([Keyboard(mapped: false)])
        unavailable.servicesReadable = false
        enable(unavailable)
        suite.expect(unavailable.repairs == 0 && !unavailable.capturesMappedKeys,
                     "a persistently unavailable service list cannot direct a safe write")

        let damaged = makeService([Keyboard(mapped: true)])
        damaged.seedOwnership()
        if let file = damaged.mappingStore.url, let data = try? Data(contentsOf: file) {
            let manager = FileManager.default
            let target = file.deletingLastPathComponent().appendingPathComponent("target")
            do {
                try manager.moveItem(at: file, to: target)
                try manager.createSymbolicLink(at: file, withDestinationURL: target)
                func rejected() -> Bool {
                    !recover(damaged, damaged.mappingGuard!) && damaged.repairs == 0
                }
                suite.expect(rejected(), "a link to valid journal data cannot authorize a clear")
                try manager.removeItem(at: file)
                try manager.linkItem(at: target, to: file)
                suite.expect(rejected(), "a hard link cannot stand in for the journal")
                try manager.removeItem(at: file)
                suite.expect(mkfifo(file.path, 0o600) == 0 && rejected(), "a FIFO cannot block recovery")
                try manager.removeItem(at: file)
                try manager.createDirectory(at: file, withIntermediateDirectories: false)
                suite.expect(rejected(), "a directory cannot stand in for the journal")
                try manager.removeItem(at: file)
                try (data + Data(repeating: 32, count: 65536)).write(to: file)
                try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
                suite.expect(rejected(), "an oversized journal fails closed")
                try Data("invalid".utf8).write(to: file)
                suite.expect(rejected(), "a malformed journal cannot authorize cleanup")
                damaged.mappingStore = .init(directory: damaged.mappingStore.directory, boot: UUID())
                damaged.keyboards = [Keyboard(mapped: false)]
                enable(damaged)
                let mapped = damaged.keyboards[0].mapping == Keyboard.superMapping
                damaged.applyMapping(false, synchronously: true)
                suite.expect(mapped && damaged.keyboards[0].mapping == nil && !damaged.mappingStore.hasPending,
                             "a corrupt journal cannot prevent a fresh boot from applying and clearing")
            } catch { suite.expect(false, "journal fixtures could not be created") }
        } else { suite.expect(false, "missing isolated journal") }

        for missingProperty in [true, false] {
            let board = Keyboard(mapped: false)
            let interrupted = makeService([board])
            enable(interrupted)
            if missingProperty { board.absentReads = 2 } else { interrupted.partialLists = 2 }
            interrupted.applyMapping(false, synchronously: true)
            let firstPass = missingProperty
                ? board.mapping == nil && !interrupted.mappingStore.hasPending
                : board.mapping == Keyboard.superMapping && interrupted.mappingStore.hasPending
            interrupted.applyMapping(false, synchronously: true)
            suite.expect(firstPass && interrupted.repairs == 2 && board.mapping == nil && !interrupted.mappingStore.hasPending,
                         "a fresh client restores a hidden rule immediately, but a missing service waits for a retry")
        }

        for guardFirst in [false, true] {
            let board = Keyboard(mapped: false)
            let owner = makeService([board])
            enable(owner)
            let handle = owner.mappingGuard!
            board.mapping = nil
            if guardFirst {
                owner.mappingStore.endActivation()
                suite.expect(recover(owner, handle), "the guard retires an absent rule on the same service")
            } else {
                owner.applyMapping(false, synchronously: true)
            }
            let retired = !owner.mappingStore.hasPending && owner.repairs == 1
            let foreign = guardFirst ? Keyboard.superMapping : original
            board.mapping = foreign
            let late = recover(owner, handle)
            let restarted = makeService([board])
            restarted.mappingStore = .init(directory: owner.mappingStore.directory, boot: owner.mappingStore.boot)
            enable(restarted)
            restarted.applyMapping(false, synchronously: true)
            suite.expect(retired && late && owner.repairs == 1 && restarted.repairs == 0 && board.mapping == foreign,
                         "a later rule on the same ID survives both a delayed guard and a new session")
        }

        for source in [SuperKeySource.capsLock, .rightCommand] {
            let board = Keyboard(mapped: false)
            let restarted = makeService([board])
            enable(restarted)
            board.mapping = nil
            restarted.applyMapping(false, synchronously: true)
            restarted.eventSource = source
            enable(restarted)
            let active = restarted.capturesMappedKeys && SuperKeySupport.parseMappings(property: board.mapping)
                == [SuperKeyMapping(source: source.usage, destination: SuperKeySupport.triggerUsage)]
            restarted.applyMapping(false, synchronously: true)
            suite.expect(active && board.mapping == nil && restarted.repairs == 3 && !restarted.mappingStore.hasPending,
                         "a lost property permits reactivation and a new source without a device reset")
        }

        let hidden = Keyboard(mapped: false)
        let uncertain = makeService([hidden])
        enable(uncertain)
        hidden.absentReads = 2
        hidden.unreadable = true
        uncertain.applyMapping(false, synchronously: true)
        let awaitingRetry = uncertain.mappingStore.hasPending && hidden.mapping == Keyboard.superMapping
        hidden.unreadable = false
        uncertain.applyMapping(false, synchronously: true)
        suite.expect(awaitingRetry && hidden.mapping == nil && !uncertain.mappingStore.hasPending,
                     "a malformed independent observation cannot confirm absence")

        for repair in [false, true] {
            for absent in [false, true] {
                let first = Keyboard(mapped: false)
                let service = makeService([first])
                let target = repair ? Keyboard(mapped: false) : first
                if repair {
                    enable(service)
                    target.mapping = [external]
                    service.keyboards.append(target)
                }
                target.afterWrite = {
                    target.afterWrite = nil
                    if absent { target.absentReads = 2 } else { target.unreadableReads = 2 }
                    if !repair && !absent { service.partialLists = 1 }
                }
                enable(service)
                let active = service.capturesMappedKeys && service.mappingStore.withLock { _, saved, _ in
                    saved?.ids.contains(target.registryID.uint64Value) == true
                } == true
                if repair, let handle = service.mappingGuard {
                    _ = recover(service, handle)
                } else {
                    service.applyMapping(false, synchronously: true)
                }
                suite.expect(active && first.mapping == nil && target.mapping == (repair ? [external] : nil)
                             && !service.mappingStore.hasPending,
                             "the final readback can confirm a write after two unavailable reads and restore each keyboard")
            }
        }

        for unavailable in [0, 2, 3, 4, 5, 6, 100] {
            let target = Keyboard(mapped: false)
            let service = makeService([target])
            target.afterWrite = {
                target.afterWrite = nil
                target.absentReads = unavailable
            }
            let activation = service.performMapping(true, source: .capsLock, generation: service.mappingGeneration)
            if unavailable == 100 {
                let pending = service.mappingStore.withLock { _, saved, _ in
                    saved?.ids.isEmpty == true && saved?.unconfirmed?.id == target.registryID.uint64Value
                }
                suite.expect(pending == true && activation == .failed(.systemRefused)
                             && service.performMapping(false, source: .capsLock, generation: nil) == .failed(.systemRefused),
                             "an accepted but still invisible write stays pending without reporting a successful cleanup")
            }
            target.absentReads = 0
            let cleanup = service.performMapping(false, source: .capsLock, generation: nil)
            let restored = target.mapping == nil && !service.mappingStore.hasPending
            let retry = service.performMapping(true, source: .capsLock, generation: service.mappingGeneration)
            service.applyMapping(false, synchronously: true)
            suite.expect(cleanup == .applied && restored && retry == .applied && target.mapping == nil,
                         "cleanup and reactivation recover from \(unavailable) unavailable reads after a successful write")
        }

        for changed in [false, true] {
            let board = Keyboard(mapped: false)
            board.mapping = [external]
            let service = makeService([board])
            board.afterWrite = {
                board.afterWrite = nil
                board.unreadable = true
            }
            enable(service)
            let pending = service.mappingStore.hasPending
            board.unreadable = false
            if changed { board.mapping = Keyboard.superMapping }
            let store = SuperKeyMappingGuard.Store(directory: service.mappingStore.directory, boot: service.mappingStore.boot)
            let recovered = SuperKeyMappingGuard.clear(store: store, token: nil, source: nil, access: service.keyboardAccess)
            suite.expect(pending && recovered && !store.hasPending && board.mapping == (changed ? Keyboard.superMapping : [external]),
                         "a fresh guard recovers only the complete written table and preserves unrelated changes")
        }

        for refused in [true, false] {
            let board = Keyboard(mapped: false)
            let active = makeService([board])
            enable(active)
            let added = Keyboard(mapped: false)
            added.mapping = [external]
            active.keyboards.append(added)
            let directory = active.mappingStore.directory!.path
            var provisional = false
            let observe = {
                provisional = active.mappingStore.withLock { _, saved, _ in
                    saved?.ids.contains(added.registryID.uint64Value) == true
                } == true
            }
            added.rejectsWrite = refused
            added.onRefusal = {
                observe()
                added.mapping = original
                _ = chmod(directory, 0o500)
            }
            added.afterWrite = {
                observe()
                added.mapping = [external]
            }
            enable(active)
            _ = chmod(directory, 0o700)
            added.onRefusal = nil
            added.afterWrite = nil
            added.rejectsWrite = false
            added.mapping = original
            suite.expect(recover(active, active.mappingGuard!) && !provisional
                         && added.mapping == original && board.mapping == nil,
                         "a refused or unconfirmed write never authorizes the guard, including inside the setter")
        }

        let partialA = Keyboard(mapped: false)
        let partialB = Keyboard(mapped: false)
        let partialClear = makeService([partialA, partialB])
        enable(partialClear)
        let directory = partialClear.mappingStore.directory!.path
        partialB.rejectsWrite = true
        let denied = chmod(directory, 0o500) == 0
        let unfinished = !recover(partialClear, partialClear.mappingGuard!)
        _ = chmod(directory, 0o700)
        partialB.rejectsWrite = false
        partialA.mapping = original
        suite.expect(denied && unfinished && recover(partialClear, partialClear.mappingGuard!)
                     && partialA.mapping == original && partialB.mapping == nil,
                     "a directory refusing replacement cannot revive a retired claim on the guard's next pass")

        for lost in [[external], []] {
            let board = Keyboard(mapped: false)
            let active = makeService([board])
            enable(active)
            let invalid = Keyboard(mapped: false)
            invalid.unreadable = true
            active.keyboards.insert(invalid, at: 0)
            board.mapping = lost
            enable(active)
            board.mapping = original
            active.applyMapping(false, synchronously: true)
            suite.expect(board.mapping == original && !active.mappingStore.hasPending,
                         "a valid table without our rule retires its claim even after another table failed")
        }

        let held = Keyboard(mapped: false)
        let conflict = Keyboard(mapped: false)
        conflict.mapping = [["HIDKeyboardModifierMappingSrc": NSNumber(value: SuperKeySource.capsLock.usage),
                             "HIDKeyboardModifierMappingDst": NSNumber(value: 0x700000029)]]
        let engaged = makeService([held])
        State.shared = engaged
        func checkMapping(_ first: Bool) {
            engaged.confirmMapping(for: port, generation: engaged.mappingGeneration, publishingRunState: first)
            engaged.mappingQueue.drain()
            Queue.main.drain()
        }
        checkMapping(true)
        let trigger = SuperKeySupport.triggerKeyCode
        let swallowed = engaged.handle(type: .keyDown, event: key(trigger)) == nil
        var recorded: [GlobalShortcutModifiers] = []
        ShortcutRecordingTap.handler = { _, modifiers, _ in recorded.append(modifiers) }
        _ = ShortcutRecordingTap.handle(type: .keyDown, event: key(trigger))
        engaged.keyboards.append(conflict)
        checkMapping(false)
        let next = key(8)
        _ = engaged.handle(type: .keyDown, event: next)
        let passed = engaged.handle(type: .keyDown, event: key(trigger)) != nil
        _ = ShortcutRecordingTap.handle(type: .keyDown, event: key(trigger))
        _ = ShortcutRecordingTap.handle(type: .keyDown, event: key(8))
        ShortcutRecordingTap.handler = nil
        suite.expect(swallowed && passed && !State.isEngaged && !engaged.isRunning && !engaged.state.isHeld
                     && engaged.keyboardTapForRecording == nil && next.flags.isEmpty && recorded == [[], []]
                     && held.mapping == nil && engaged.mappingFailure == .foreignMapping,
                     "a hotplug conflict releases the hold, F18 and the recorder, and restores the owned source")
        engaged.keyboards = [held]
        checkMapping(false)
        suite.expect(engaged.isRunning && State.isEngaged && !engaged.state.isHeld && held.mapping == Keyboard.superMapping,
                     "the next scheduled check restores the key after the conflicting keyboard leaves")
        engaged.stop(synchronously: true)

        let fast = makeService([Keyboard(mapped: false)])
        fast.onMappingWrite = {
            fast.stop()
        }
        enable(fast)
        fast.onMappingWrite = nil
        fast.mappingQueue.drain()
        fast.applyMapping(true, expectedTap: port, generation: 0)
        fast.mappingQueue.drain()
        suite.expect(fast.repairs == 2 && fast.keyboards[0].mapping == nil && !fast.mappingStore.hasPending,
                     "a stop during the first write clears it and an older queued enable cannot put it back")
    }

    private static func checkCapsLock(_ suite: TestSuite, request: Request) {
        let service = SuperKeyService()
        service.soloAction = .capsLock
        guard let port = CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil) else {
            suite.expect(false, "a local port represents the live tap in the Caps Lock contract")
            return
        }
        defer { CFMachPortInvalidate(port) }
        service.tap = port
        let first = Keyboard(mapped: true)
        let second = Keyboard(mapped: true)
        service.keyboards = [first, second]
        service.seedOwnership()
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
