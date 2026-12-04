// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import IOKit
import IOKit.hidsystem
import os

/// QMK-style layers on any Mac keyboard.
///
/// Two halves, like the Super key: the keyboard mapping table turns each layer
/// key into a spare function key (`KeyLayerHIDMapping`), and an event tap feeds
/// every key event through `KeyLayerEngine`. Each layer output is posted as a
/// new event carrying the original's timestamp and autorepeat flag, and the
/// physical event is swallowed. The mapping is only written while the tap is
/// live, and it comes out whenever the feature goes off, a write fails, the
/// session ends or the app quits, so a layer key is never left mapped to a key
/// nobody listens for.
final class KeyLayersService: ObservableObject {
    static let shared = KeyLayersService()

    @Published private(set) var status: KeyLayersStatus = .off
    @Published private(set) var activeLayerIDs: Set<UUID> = []
    /// Layers on without their key held, for the on-screen pill and the menu.
    @Published private(set) var lockedLayerIDs: Set<UUID> = []
    /// True while the Super key is on or its mapping may still be in the
    /// table, which widens every layer key to all keyboards (`KeyLayerSyncPlan`).
    @Published private(set) var scopesWidenedForSuperKey = false
    /// Layer keys taken from a layer because the Super Key is on and uses
    /// that key. The page offers to hand the key over.
    @Published private(set) var superKeyConflictKeys: Set<UInt16> = []
    /// The last physical key pressed, for the editor's live preview. Only
    /// published while something asked for it.
    @Published private(set) var lastPressedKeyCode: UInt16?
    var publishesPressedKeys = false {
        didSet { stateLock.withLock { reportPresses = publishesPressedKeys } }
    }

    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint", category: "KeyLayers")

    // Tap thread state, guarded by stateLock.
    private let stateLock = NSLock()
    private var engine = KeyLayerEngine(configuration: KeyLayerConfiguration(layers: []))
    private var triggerLayers: [UInt16: UUID] = [:]
    private var capturing = false
    private var reportPresses = false

    // Lifecycle, guarded by lifecycleLock.
    private let lifecycleLock = NSLock()
    private var tap: CFMachPort?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?
    /// The tap thread is on its way out; a start meanwhile restarts it after.
    private var tapStopping = false
    private var pendingTapRestart = false
    /// Bumped by every stop and every new mapping request. A queued write
    /// whose generation is stale does nothing.
    private var mappingGeneration: UInt = 0

    // Main thread.
    /// The configuration the engine runs, nil while stopped. The pill and the
    /// menu-bar submenu read it rather than decoding defaults again.
    private(set) var runningConfiguration: KeyLayerConfiguration?
    private var plan: KeyLayerSyncPlan?
    private var appliedRequests: [KeyLayerHIDRequest]?
    /// Requests written or being written; compared on sync so changing a
    /// layer key and quickly back still sends a fresh request, which
    /// invalidates the in-flight one.
    private var pendingRequests: [KeyLayerHIDRequest]?
    private var mappingPendingTap = false
    private var wakeObserver: NSObjectProtocol?
    private var keyboardRetry: DispatchWorkItem?
    private var appObservers: [NSObjectProtocol] = []
    /// Launches and quits of every kind of app. The launch and terminate
    /// notifications skip menu-bar-only apps such as BetterDisplay, which is
    /// exactly the kind a "While open" exception is for.
    private var runningAppsObservation: NSKeyValueObservation?
    private var listObservation: AnyCancellable?
    private var lastPauseReason: KeyLayerAppPause.Reason?

    /// Writes happen off main, in order. `mappingGuard` is touched only there.
    private let mappingQueue = DispatchQueue(label: "com.vorssaint.utils.key-layers-mapping")
    private var mappingGuard: KeyLayerMappingGuard.Handle?

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
    }

    // MARK: - Lifecycle

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let enabled = AppFeature.keyboardLayers.isAvailable
            && defaults.bool(forKey: DefaultsKey.keyLayersEnabled)
            && SessionActivity.shared.isActive
        guard enabled else {
            syncExceptionMonitoring(enabled: false)
            stop()
            return
        }
        guard AXIsProcessTrusted() else {
            syncExceptionMonitoring(enabled: false)
            stop()
            status = .needsAccessibility
            return
        }
        let plan = KeyLayerSyncPlan.make(
            stored: Self.storedConfiguration(defaults),
            superKeyOn: AppFeature.superKey.isAvailable && defaults.bool(forKey: DefaultsKey.superKeyEnabled),
            superKeyCode: Self.superKeyCode(defaults),
            superKeyMappingMayExist: defaults.bool(forKey: DefaultsKey.superKeyMappingApplied)
        )
        self.plan = plan
        // Paused for an app only after the conflicts are known: they describe
        // the configuration, so the page shows them whether or not layers run.
        if let reason = syncExceptionMonitoring(enabled: true) {
            stop()
            superKeyConflictKeys = plan.superKeyConflicts
            status = .pausedForApplication(reason)
            return
        }
        if superKeyConflictKeys != plan.superKeyConflicts { superKeyConflictKeys = plan.superKeyConflicts }
        scopesWidenedForSuperKey = plan.widenScopes

        let deadTap = lifecycleLock.withLock { tap.map { !CGEvent.tapIsEnabled(tap: $0) } ?? false }
        if deadTap {
            stopTap()
            appliedRequests = nil
        }
        if plan.configuration != runningConfiguration {
            let releases = stateLock.withLock { () -> [KeyLayerEngine.Decision] in
                let releases = engine.reset()
                engine = KeyLayerEngine(configuration: plan.configuration)
                return releases
            }
            perform(releases)
            runningConfiguration = plan.configuration
        }
        startTap()
        if plan.requests != (pendingRequests ?? appliedRequests) || !status.isSettled {
            requestMapping()
        } else {
            status = plan.settledStatus
        }
        observeWake()
    }

    /// Blocks until every queued table write has finished. The Super Key's
    /// mapping queue calls this so its write reads the table after ours.
    /// Never call it on main: a write here saves a preference, which notifies
    /// observers on main and waits for them, so main waiting here deadlocks.
    func waitForPendingMapping() {
        dispatchPrecondition(condition: .notOnQueue(.main))
        mappingQueue.sync {}
    }

    /// Locks or unlocks a layer from the menu bar. Only while layers run.
    func toggleLock(_ layerID: UUID) {
        guard runningConfiguration != nil else { return }
        let decisions = stateLock.withLock { engine.toggleLock(layerID) }
        perform(decisions)
    }

    /// Gives the Super key's key to the layers: the Super key turns off. With
    /// `combine`, each layer on that key adds the Super key's modifiers to the
    /// keys it doesn't assign, so the one key still works as a Super key.
    func takeKeyFromSuperKey(combine: Bool) {
        let defaults = UserDefaults.standard
        if combine {
            let modifiers = SuperKeySupport.modifiers(from: defaults.string(forKey: DefaultsKey.superKeyModifiers))
            KeyLayerStorage.save(Self.storedConfiguration(defaults)
                                    .combiningSuperKey(keyCode: Self.superKeyCode(defaults), modifiers: modifiers),
                                 to: defaults)
        }
        defaults.set(false, forKey: DefaultsKey.superKeyEnabled)
        // The Super Key's sync clears its mapping and then resyncs layers.
        SuperKeyService.shared.syncWithPreferences()
    }

    /// The stored layers, or the default with its name in the app's language
    /// and the rest of this Mac's keyboard blank.
    static func storedConfiguration(_ defaults: UserDefaults = .standard) -> KeyLayerConfiguration {
        KeyLayerStorage.load(from: defaults,
                             defaultName: FeatureStrings.keyLayers(L10n.shared.language).defaultLayerName,
                             keyboardKeys: KeyboardLayoutGeometry.allKeyCodes)
    }

    private static func superKeyCode(_ defaults: UserDefaults) -> UInt16 {
        UInt16(SuperKeySource.sanitized(defaults.string(forKey: DefaultsKey.superKeySource)).keyCode)
    }

    /// Quitting takes the mapping out on the spot.
    func suspend() {
        stop(synchronously: true)
    }

    private func stop(synchronously: Bool = false) {
        keyboardRetry?.cancel()
        keyboardRetry = nil
        mappingPendingTap = false
        stopTap()
        lifecycleLock.withLock { mappingGeneration &+= 1 }
        let releases = stateLock.withLock { () -> [KeyLayerEngine.Decision] in
            capturing = false
            return engine.reset()
        }
        perform(releases)
        runningConfiguration = nil
        plan = nil
        appliedRequests = nil
        pendingRequests = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        enqueueClear(synchronously: synchronously)
        status = .off
        superKeyConflictKeys = []
        activeLayerIDs = []
        lockedLayerIDs = []
        KeyLayerHUD.shared.update()
    }

    /// Watches app switches, launches and quits while the feature is on,
    /// and answers whether an app on the exception list pauses layers now.
    /// Watching outlives a pause, so leaving or quitting that app resumes.
    @discardableResult
    private func syncExceptionMonitoring(enabled: Bool) -> KeyLayerAppPause.Reason? {
        let exceptions = MouseAppExceptions.shared.list(.keyLayers)
        guard enabled, !exceptions.isEmpty else {
            appObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
            appObservers = []
            runningAppsObservation = nil
            listObservation = enabled ? listObservation ?? observeList() : nil
            lastPauseReason = nil
            return nil
        }
        if listObservation == nil { listObservation = observeList() }
        if appObservers.isEmpty {
            appObservers = [NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.resyncIfPauseChanged() }]
            runningAppsObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.resyncIfPauseChanged() }
            }
        }
        let reason = currentPauseReason()
        lastPauseReason = reason
        return reason
    }

    private func resyncIfPauseChanged() {
        guard currentPauseReason() != lastPauseReason else { return }
        syncWithPreferences()
    }

    /// Main thread: what the front and running apps say right now.
    private func currentPauseReason() -> KeyLayerAppPause.Reason? {
        let exceptions = MouseAppExceptions.shared.list(.keyLayers)
        guard !exceptions.isEmpty else { return nil }
        let whileOpen = Set(UserDefaults.standard.stringArray(forKey: DefaultsKey.keyLayersExceptionsWhileOpen) ?? [])
        let readsPath = exceptions.contains { MouseAppExceptionSupport.isExecutablePathIdentity($0) }
        func identities(_ app: NSRunningApplication?) -> [String] {
            guard let app else { return [] }
            return MouseAppExceptionSupport.identities(bundleID: app.bundleIdentifier,
                                                       executablePath: app.executableURL?.path,
                                                       readsPath: readsPath)
        }
        let running = whileOpen.isEmpty ? [] : NSWorkspace.shared.runningApplications.map(identities)
        return KeyLayerAppPause.reason(exceptions: exceptions, whileOpen: whileOpen,
                                       frontmost: identities(NSWorkspace.shared.frontmostApplication),
                                       running: running)
    }

    /// Adding or removing an app resyncs.
    private func observeList() -> AnyCancellable {
        MouseAppExceptions.shared.$lists
            .map { $0[.keyLayers] ?? [] }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncWithPreferences() }
    }

    // MARK: - Mapping

    private var tapIsLive: Bool {
        lifecycleLock.withLock { (tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false) && !tapStopping }
    }

    /// Writes the wanted layer keys once the tap can hear them. A request made
    /// before the tap is up waits for `tapDidStart`.
    private func requestMapping() {
        keyboardRetry?.cancel()
        keyboardRetry = nil
        guard tapIsLive else {
            mappingPendingTap = true
            return
        }
        mappingPendingTap = false
        guard let requests = plan?.requests else { return }
        pendingRequests = requests
        let generation = lifecycleLock.withLock { () -> UInt in
            mappingGeneration &+= 1
            return mappingGeneration
        }
        let clearsCapsLock = requests.contains { $0.source == SuperKeySource.capsLock.usage }
        mappingQueue.async { [weak self] in
            guard let self else { return }
            // Re-checked on the queue: a stop or a newer request since then
            // means this write must not happen.
            let authorized = self.lifecycleLock.withLock {
                generation == self.mappingGeneration && !self.tapStopping && self.tap != nil
            }
            guard authorized else { return }
            if self.mappingGuard == nil {
                self.mappingGuard = KeyLayerMappingGuard.start()
            }
            let result: KeyLayerHIDMapping.Result
            if self.mappingGuard == nil {
                result = .systemRefused
            } else if requests.isEmpty {
                result = KeyLayerHIDMapping.clear() ? .applied([:]) : .systemRefused
            } else {
                result = KeyLayerHIDMapping.apply(requests)
            }
            if case .applied = result, clearsCapsLock { Self.setCapsLock(false) }
            DispatchQueue.main.async { self.finishMapping(result, requests: requests, generation: generation) }
        }
    }

    private func finishMapping(_ result: KeyLayerHIDMapping.Result, requests: [KeyLayerHIDRequest],
                               generation: UInt) {
        guard lifecycleLock.withLock({ generation == mappingGeneration }), let plan, let runningConfiguration
        else { return }
        pendingRequests = nil
        // A failed write clears our entries; any its clear could not take out
        // keep working as layer keys.
        var leftover: [UInt16: UUID] = [:]
        if case .applied = result {} else {
            leftover = KeyLayerHIDMappingSupport.layerKeyCodes(owned: KeyLayerHIDMapping.ownedEntries,
                                                               configuration: runningConfiguration)
        }
        let outcome = plan.outcome(of: result, leftover: leftover)
        stateLock.withLock {
            capturing = outcome.capturing
            triggerLayers = outcome.triggerLayers
        }
        if case .applied = result { appliedRequests = requests } else { appliedRequests = nil }
        status = outcome.status
        if outcome.status == .systemRefused { logger.error("The keyboard mapping for layer keys was refused") }
        if outcome.retry {
            let retry = DispatchWorkItem { [weak self] in
                guard let self, self.runningConfiguration != nil else { return }
                self.requestMapping()
            }
            keyboardRetry = retry
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: retry)
        }
    }

    /// The guard clears for us when it is running; without one, or if it
    /// fails, the clear runs here. Either way only our own entries go.
    private func enqueueClear(synchronously: Bool) {
        let clear = { [weak self] in
            guard let self else { return }
            if let handle = self.mappingGuard {
                self.mappingGuard = nil
                if handle.stop() { return }
            }
            if !KeyLayerHIDMapping.ownedEntries.isEmpty { KeyLayerHIDMapping.clear() }
        }
        if synchronously { mappingQueue.sync(execute: clear) } else { mappingQueue.async(execute: clear) }
    }

    /// Sleep can bring a keyboard back without its mapping; waking is the
    /// moment to put it back and to forget any hold whose release was lost.
    private func observeWake() {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.runningConfiguration != nil else { return }
            self.resetEngine()
            self.requestMapping()
        }
    }

    // MARK: - Tap

    private func startTap() {
        let thread = lifecycleLock.withLock { () -> Thread? in
            guard tapThread == nil else {
                if tapStopping { pendingTapRestart = true }
                return nil
            }
            let thread = Thread { [weak self] in self?.runEventTap() }
            thread.name = "Vorssaint Keyboard Layers"
            thread.qualityOfService = .userInteractive
            tapThread = thread
            return thread
        }
        thread?.start()
    }

    private func stopTap() {
        let runLoop = lifecycleLock.withLock { () -> CFRunLoop? in
            if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
            if tapThread != nil { tapStopping = true }
            pendingTapRestart = false
            return tapRunLoop
        }
        if let runLoop {
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { CFRunLoopStop(runLoop) }
            CFRunLoopWakeUp(runLoop)
        }
    }

    private func tapDidStart() {
        if mappingPendingTap, runningConfiguration != nil { requestMapping() }
    }

    private func runEventTap() {
        autoreleasepool {
            let runLoop = CFRunLoopGetCurrent()
            let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
                | (CGEventMask(1) << CGEventType.keyUp.rawValue)
                | (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
            // Tail of the HID stage, like the Super Key: after raw filters such
            // as Keyboard Debounce, before every session shortcut consumer.
            guard let tap = CGEvent.tapCreate(
                tap: .cghidEventTap, place: .tailAppendEventTap, options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    return Unmanaged<KeyLayersService>.fromOpaque(userInfo).takeUnretainedValue()
                        .handle(type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                lifecycleLock.withLock {
                    tapThread = nil
                    tapStopping = false
                }
                // No tap, so no mapping: a layer key nobody hears is a dead key.
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.mappingPendingTap = false
                    self.appliedRequests = nil
                    self.enqueueClear(synchronously: false)
                    self.status = .systemRefused
                }
                return
            }
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            lifecycleLock.withLock {
                self.tap = tap
                self.tapRunLoop = runLoop
            }
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            DispatchQueue.main.async { [weak self] in self?.tapDidStart() }
            // A stop that came before the run loop was published could not
            // reach it; honour it here instead of running on.
            if !lifecycleLock.withLock({ tapStopping }) { CFRunLoopRun() }
            CGEvent.tapEnable(tap: tap, enable: false)
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
            CFMachPortInvalidate(tap)
            let restart = lifecycleLock.withLock { () -> Bool in
                self.tap = nil
                self.tapRunLoop = nil
                self.tapThread = nil
                self.tapStopping = false
                defer { self.pendingTapRestart = false }
                return self.pendingTapRestart
            }
            if restart { DispatchQueue.main.async { [weak self] in self?.startTap() } }
        }
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            logger.notice("Keyboard Layers tap was disabled (\(type == .tapDisabledByTimeout ? "timeout" : "user input")); re-enabling")
            if let tap = lifecycleLock.withLock({ tap }), SessionActivity.shared.isActive {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            DispatchQueue.main.async { [weak self] in self?.resetEngine() }
            return Unmanaged.passUnretained(event)
        }
        guard !OwnKeyEvent.isPosted(event) else { return Unmanaged.passUnretained(event) }
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let flags = GlobalShortcutModifiers(cgFlags: event.flags)
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        // Hardware events at the HID stage are stamped in machine ticks, not
        // nanoseconds (#1689); raw, a 200 ms tap window was about 8 seconds.
        let timestamp = EventTimestamp.nanoseconds(of: event)

        typealias Outcome = (decisions: [KeyLayerEngine.Decision], report: Bool)
        let result = stateLock.withLock { () -> Outcome? in
            guard capturing else { return nil }
            if let layerID = triggerLayers[keyCode] {
                switch type {
                case .keyDown:
                    if isRepeat { return ([.swallow], false) }
                    return (engine.handle(.triggerDown(layerID: layerID, flags: flags, timestamp: timestamp)), false)
                case .keyUp:
                    return (engine.handle(.triggerUp(layerID: layerID, timestamp: timestamp)), false)
                default:
                    return ([.pass], false)
                }
            }
            let engineEvent: KeyLayerEngine.Event
            switch type {
            case .keyDown: engineEvent = .keyDown(keyCode: keyCode, flags: flags, isRepeat: isRepeat)
            case .keyUp: engineEvent = .keyUp(keyCode: keyCode)
            case .flagsChanged: engineEvent = .modifiersChanged
            default: return ([.pass], false)
            }
            return (engine.handle(engineEvent), reportPresses && type == .keyDown && !isRepeat)
        }
        guard let result else { return Unmanaged.passUnretained(event) }
        if result.report {
            DispatchQueue.main.async { [weak self] in
                self?.lastPressedKeyCode = keyCode
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    if self?.lastPressedKeyCode == keyCode { self?.lastPressedKeyCode = nil }
                }
            }
        }

        // The first decision is what happens to this event; any after it are
        // extra events to post or state to publish.
        var outcome: Unmanaged<CGEvent>? = Unmanaged.passUnretained(event)
        if let first = result.decisions.first {
            switch first {
            case .pass:
                break
            case .swallow:
                outcome = nil
            case .replace(let output, let modifiers):
                // Every layer output is posted fresh and the real event
                // swallowed. Editing the real event is not enough: it keeps the
                // original key's identity, which text input and the Globe key
                // shortcuts still read (Caps + O typed "o", Caps + S became
                // Fn + S). Only adding modifiers in place, for a layer that
                // doubles as a Super Key, worked on the built-in keyboard but
                // not on a Keychron Q11: Right Option + 4 never reached the
                // ⌃⌥⌘4 shortcut there.
                Self.post(keyCode: output, modifiers: modifiers, down: type == .keyDown,
                          isRepeat: isRepeat, timestamp: event.timestamp)
                outcome = nil
            case .postKey, .toggleCapsLock, .activeLayersChanged:
                perform([first])
            }
        }
        perform(Array(result.decisions.dropFirst()))
        return outcome
    }

    // MARK: - Decisions

    private func perform(_ decisions: [KeyLayerEngine.Decision]) {
        for decision in decisions {
            switch decision {
            case .pass, .swallow, .replace:
                continue
            case .postKey(let keyCode, let modifiers, let down):
                Self.post(keyCode: keyCode, modifiers: modifiers, down: down, isRepeat: false, timestamp: nil)
            case .toggleCapsLock:
                DispatchQueue.main.async { Self.setCapsLock(!(Self.capsLockIsOn() ?? false)) }
            case .activeLayersChanged(let layers):
                let locked = stateLock.withLock { engine.lockedLayerIDs }
                DispatchQueue.main.async { [weak self] in
                    self?.activeLayerIDs = layers
                    self?.lockedLayerIDs = locked
                    KeyLayerHUD.shared.update()
                }
            }
        }
    }

    /// Its own state, so posted keys never show up as held in the shared
    /// keyboard state other apps read.
    private static let postSource = CGEventSource(stateID: .privateState)

    /// Posts a key as this app. The tap lets its own events through
    /// (`OwnKeyEvent`), so a posted key is never layered twice.
    private static func post(keyCode: UInt16, modifiers: GlobalShortcutModifiers, down: Bool,
                             isRepeat: Bool, timestamp: CGEventTimestamp?) {
        guard let event = CGEvent(keyboardEventSource: postSource, virtualKey: keyCode, keyDown: down) else { return }
        event.flags = KeyLayerKeys.eventFlags(for: keyCode, modifiers: modifiers)
        if isRepeat { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        if let timestamp { event.timestamp = timestamp }
        event.post(tap: .cgSessionEventTap)
    }

    private func resetEngine() {
        let releases = stateLock.withLock { engine.reset() }
        perform(releases)
    }

    // MARK: - Caps Lock

    private static func withHIDSystem<T>(_ body: (io_connect_t) -> T?) -> T? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connection) == KERN_SUCCESS
        else { return nil }
        defer { IOServiceClose(connection) }
        return body(connection)
    }

    private static func capsLockIsOn() -> Bool? {
        withHIDSystem { connection in
            var state = false
            guard IOHIDGetModifierLockState(connection, Int32(kIOHIDCapsLockState), &state) == KERN_SUCCESS
            else { return nil }
            return state
        }
    }

    @discardableResult
    private static func setCapsLock(_ on: Bool) -> Bool {
        withHIDSystem { connection in
            IOHIDSetModifierLockState(connection, Int32(kIOHIDCapsLockState), on) == KERN_SUCCESS
        } ?? false
    }
}
