// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import CoreGraphics
import HIDEventSystem
import IOKit
import IOKit.hid
import IOKit.hidsystem

/// The outcome of one mapping write. Richer than `SuperKeyMappingFailure`
/// because a missing keyboard is a transient "not yet", not a refusal to show.
enum SuperKeyMappingResult: Equatable {
    /// The mapping is in place and the readback confirms it.
    case applied
    /// No keyboard was available to read or confirm the mapping.
    case noKeyboard
    /// A refusal the feature must surface.
    case failed(SuperKeyMappingFailure)
}

/// Turns one key into the user's chosen modifiers.
///
/// Two halves make it work. The keyboard mapping table turns the source into
/// F18; the event tap then keeps that key to itself and adds the user's
/// chosen modifiers to whatever is pressed while it is down. Nothing is
/// installed while the feature is off, and the mapping is always taken back
/// out when the feature goes off or the app quits. Requires Accessibility:
/// without it the tap cannot modify events, and the mapping is not applied
/// either, so the source is never left as a key that does nothing.
final class SuperKeyService: ObservableObject {
    static let shared = SuperKeyService()

    /// True while the key is actually working: tap up and mapping applied.
    @Published private(set) var isRunning = false
    @Published private(set) var isPausedForApplication = false
    /// What stopped the mapping, while it is stopped. The feature has several
    /// reasons to refuse, and none of them is visible in the key itself.
    @Published private(set) var mappingFailure: SuperKeyMappingFailure?
    @Published private(set) var modifiers = SuperKeySupport.defaultModifiers
    @Published private(set) var source = SuperKeySource.capsLock

    /// Published on the main thread after the system confirms the mapping.
    private(set) static var isEngaged = false

    /// The recorder sits ahead of our tap. It must handle the same F18 events
    /// as that tap, including ones that arrive before mapping readback finishes.
    var keyboardTapForRecording: CFMachPort? {
        guard stateLock.withLock({ capturesMappedKeys }),
              let keyboard = lifecycleLock.withLock({ shouldStopTapThread ? nil : tap }),
              CGEvent.tapIsEnabled(tap: keyboard) else { return nil }
        return keyboard
    }

    /// A held gesture can follow this virtual modifier. True means the key was
    /// released; false means the hold was cancelled by teardown or recovery.
    var onHoldEnded: ((_ released: Bool) -> Void)?
    var isHeld: Bool { stateLock.withLock { state.isHeld } }

    // The active tap must answer every key before the window server can deliver
    // it. A user-interactive run loop keeps that answer independent from UI,
    // window enumeration and every other main-thread task.
    private let lifecycleLock = NSLock()
    private var tap: CFMachPort?
    private var mouseTap: CFMachPort?
    /// How many times in a row the mouse tap was asked for and refused. A
    /// refusal is otherwise indistinguishable from never having asked, and the
    /// keyboard half would keep working with drag chords quietly still broken.
    /// Only the first one counts as a dead tap: the cure is a full rebuild, and
    /// that takes the healthy keyboard tap down with it, dropping held-key
    /// state and letting events through untapped for the gap. A system that
    /// refuses once refuses the retry too, so one is all it is worth — after
    /// that the mouse half stays broken and the keyboard half is left alone.
    /// Back to zero only when a tap is actually created, so a refusal after a
    /// working stretch is a new episode with its own single retry.
    private var mouseTapRefusals = 0
    /// The presses the mouse tap watches, one list for both the tap mask and
    /// classify, so a button added later is added in one place.
    private static let mouseDownTypes: [CGEventType] = [
        .leftMouseDown, .rightMouseDown, .otherMouseDown,
    ]
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var shouldStopTapThread = false
    private var pendingTapRestart = false
    /// Invalidates a mapping request that was captured before a stop. Without
    /// this, a raw-key repair can enqueue a new mapping after the final clear.
    private var mappingGeneration: UInt = 0
    private let stateLock = NSLock()
    private var state = SuperKeySupport.State()
    /// Protected by stateLock. The kernel can deliver F18 as soon as we write
    /// the mapping, but a physical or externally mapped F18 is free until then.
    private var capturesMappedKeys = false
    private var soloAction: SuperKeySoloAction = .none
    private var eventModifiers = SuperKeySupport.defaultModifiers
    private var eventSource = SuperKeySource.capsLock
    // Protected by stateLock. Track event order across the hop from the tap
    // to main, including two solo releases waiting for the same busy queue.
    private var rawCapsLockCount: UInt = 0
    private var soloCapsLockWrite: (generation: UInt, count: UInt, on: Bool)?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var hidManager: IOHIDManager?
    private var reapplySchedule = SuperKeySupport.MappingReapplySchedule()
    private var reapplyWork: DispatchWorkItem?
    private var exceptionObservation: AnyCancellable?
    /// The mapping is written off the main thread, and in the order it was
    /// asked for: a queue of one keeps an apply and a clear from crossing.
    private let mappingQueue = DispatchQueue(label: "com.vorssaint.utils.superkey-mapping")
    /// Lives only while the mapping is owned and clears it if this process is
    /// killed before applicationWillTerminate can run.
    private var mappingGuard: SuperKeyMappingGuard.Handle?
    /// When the last mapping went in, so a keyboard that arrives without one
    /// is repaired once and not on every keystroke.
    private var lastMappingAt: TimeInterval = 0
    private lazy var mappingStore = SuperKeyMappingGuard.Store()
    private let keyboardAccess = SuperKeyMappingGuard.systemKeyboards
    private let mappingRepairInterval: TimeInterval = 3
    /// Main-thread only, and scheduled only while the keyboard is absent.
    private var keyboardRetry: DispatchWorkItem?
    private var keyboardRetryDelay: TimeInterval = 0.25
    /// Lets go of a press whose release never arrived. Without it the chosen
    /// modifiers would ride every keystroke from then on, with no way back but
    /// pressing the key again, and typing would be dead in the meantime.
    private var heldKeyWatchdog: DispatchWorkItem?
    /// How long before a held press is re-checked. The source is remapped to
    /// F18, which does not autorepeat, so the deadline cannot lean on repeats to
    /// know the key is still down: when it fires the watchdog reads the key's
    /// real state and either watches again or lets go (`reevaluateHold`).
    /// So this is both the poll interval while held and the longest a press
    /// whose key-up was lost keeps the modifiers down. Taken from the keyboard's
    /// own first-repeat delay and bounded at both ends: never so short it churns,
    /// never so long a lost release strands the keyboard.
    private var heldKeyTimeout: TimeInterval {
        let firstRepeat = NSEvent.keyRepeatDelay
        guard firstRepeat.isFinite, firstRepeat > 0 else { return 3 }
        return min(30, max(3, firstRepeat * 2))
    }

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
    }

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let action = SuperKeySoloAction.sanitized(
            defaults.string(forKey: DefaultsKey.superKeySoloAction)
        )
        let modifiers = SuperKeySupport.modifiers(
            from: defaults.string(forKey: DefaultsKey.superKeyModifiers)
        )
        let source = SuperKeySource.sanitized(
            defaults.string(forKey: DefaultsKey.superKeySource)
        )
        let sourceChanged = self.source != source
        stateLock.withLock {
            soloAction = action
            eventModifiers = modifiers
            eventSource = source
        }
        self.modifiers = modifiers
        self.source = source
        let enabled = AppFeature.superKey.isAvailable
            && defaults.bool(forKey: DefaultsKey.superKeyEnabled)
            && SessionActivity.shared.isActive
        syncExceptionMonitoring(enabled: enabled && AXIsProcessTrusted() && ActiveEventTapGuard.shared.allowsActiveTaps)
        guard enabled, !isPausedForApplication, ActiveEventTapGuard.shared.allowsActiveTaps else {
            stop()
            return
        }
        // A tap the system disabled (Accessibility revoked and granted again)
        // never revives on its own; rebuild it instead of keeping the corpse.
        // A mouse tap the system refused counts as dead too, or it would stay
        // missing for the rest of the run with nothing to notice — but only
        // the first refusal does, or every sync from here on would tear the
        // working keyboard tap down to ask a question already answered.
        let deadTap = lifecycleLock.withLock { () -> Bool in
            let keyboardDead = tap.map { !CGEvent.tapIsEnabled(tap: $0) } ?? false
            let mouseDead = mouseTap.map { !CGEvent.tapIsEnabled(tap: $0) }
                ?? (mouseTapRefusals == 1)
            return keyboardDead || mouseDead
        }
        if deadTap || sourceChanged { stop() }
        start()
    }

    /// Quitting takes the mapping out on the spot: the process is about to go
    /// away, and a mapping left behind would leave its source doing nothing.
    func suspend() {
        syncExceptionMonitoring(enabled: false)
        stop(synchronously: true)
    }

    private func syncExceptionMonitoring(enabled: Bool) {
        let exceptions = MouseAppExceptions.shared
        if enabled {
            if exceptionObservation == nil {
                exceptionObservation = exceptions.$runningScopes
                    .map { $0.contains(.superKey) }
                    .removeDuplicates()
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] _ in self?.syncWithPreferences() }
            }
        } else {
            exceptionObservation = nil
        }
        // Tracking outlives a pause: the final app exit must restart the key.
        // An empty list leaves the shared workspace observer stopped.
        exceptions.setSourceTracking(enabled, for: .superKey)
        let paused = enabled && exceptions.runningScopes.contains(.superKey)
        if isPausedForApplication != paused { isPausedForApplication = paused }
    }

    private func start() {
        let tapExists = lifecycleLock.withLock { tap != nil && !shouldStopTapThread }
        guard !tapExists else { return }
        // Without Accessibility the tap cannot add the modifiers, and a
        // mapping alone would turn its source into a dead key. One left by a
        // run that was killed comes out here too: with the feature still
        // enabled, the launch-time stop() that normally clears it never runs.
        guard AXIsProcessTrusted(), ActiveEventTapGuard.shared.allowsActiveTaps else {
            clearLeftoverMapping()
            isRunning = false
            return
        }
        forgetHeldKey()
        let thread = lifecycleLock.withLock { () -> Thread? in
            if tapThread != nil {
                if shouldStopTapThread { pendingTapRestart = true }
                return nil
            }
            shouldStopTapThread = false
            pendingTapRestart = false
            let thread = Thread { [weak self] in self?.runEventTap() }
            thread.name = "Vorssaint Super Key"
            thread.qualityOfService = .userInteractive
            tapThread = thread
            return thread
        }
        thread?.start()
    }

    private func stop(synchronously: Bool = false) {
        cancelKeyboardWait()
        let snapshot = lifecycleLock.withLock {
            () -> (runLoop: CFRunLoop?, tap: CFMachPort?, mouseTap: CFMachPort?, threadExists: Bool) in
            shouldStopTapThread = true
            pendingTapRestart = false
            mappingGeneration &+= 1
            stateLock.withLock { capturesMappedKeys = false }
            return (tapRunLoop, tap, mouseTap, tapThread != nil)
        }
        if let tap = snapshot.tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let mouseTap = snapshot.mouseTap { CGEvent.tapEnable(tap: mouseTap, enable: false) }
        if let runLoop = snapshot.runLoop {
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(runLoop)
            }
            CFRunLoopWakeUp(runLoop)
        } else if !snapshot.threadExists {
            lifecycleLock.withLock {
                shouldStopTapThread = false
                tapThread = nil
            }
        }
        forgetHeldKey()
        ShortcutRecordingTap.resetSuperKey()
        Self.isEngaged = false
        stopSystemAndDeviceObservation()
        clearLeftoverMapping(synchronously: synchronously)
        isRunning = false
        setMappingFailure(nil)
    }

    private func runEventTap() {
        autoreleasepool {
            let runLoop = CFRunLoopGetCurrent()
            lifecycleLock.withLock { tapRunLoop = runLoop }
            guard !lifecycleLock.withLock({ shouldStopTapThread }) else {
                if clearEventTapThread() { startOnMain() }
                return
            }

            let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
                | (CGEventMask(1) << CGEventType.keyUp.rawValue)
                | (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
            // Transform keys before every session shortcut consumer, even one
            // that starts or restarts after us (#3556). The HID tail keeps raw
            // filters and shortcut recording ahead of the transformation.
            guard let tap = ActiveEventTapGuard.shared.createTap(
                tap: .cghidEventTap,
                place: .tailAppendEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let service = Unmanaged<SuperKeyService>.fromOpaque(userInfo)
                        .takeUnretainedValue()
                    return service.handle(type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                _ = clearEventTapThread()
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    let stillStopped = self.lifecycleLock.withLock {
                        self.tap == nil && self.tapThread == nil
                    }
                    guard stillStopped else { return }
                    self.clearLeftoverMapping()
                    self.isRunning = false
                    Self.isEngaged = false
                    self.setMappingFailure(.keyboardTapRefused)
                }
                return
            }

            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            lifecycleLock.withLock { self.tap = tap }
            CFRunLoopAddSource(runLoop, source, .commonModes)
            ActiveEventTapGuard.shared.setEnabled(tap: tap, enable: true)

            // Mouse button presses need the modifiers too — a drag chord like
            // "move and resize by dragging" reads them off the mouse-down, not
            // off any keyboard event (#888). They are stamped from a separate
            // tap at the HID stage, which runs before every session tap
            // regardless of creation order, so consumers in this process and
            // clicks delivered to other apps both see the held modifiers.
            // Moves and drags stay out of the mask: chords are read on the
            // press, and per-move tap work is a known stutter source. Middle,
            // back and forward are in: their consumers read the button number
            // and set their own flags on anything they send on, so a stamped
            // press changes nothing for them and every mouse shortcut is
            // reached by the same chord as every other click.
            let mouseMask = Self.mouseDownTypes.reduce(CGEventMask(0)) {
                $0 | (CGEventMask(1) << $1.rawValue)
            }
            let mouseTap = ActiveEventTapGuard.shared.createTap(
                tap: .cghidEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mouseMask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let service = Unmanaged<SuperKeyService>.fromOpaque(userInfo)
                        .takeUnretainedValue()
                    return service.handle(type: type, event: event, isMouseTap: true)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            )
            var mouseSource: CFRunLoopSource?
            lifecycleLock.withLock {
                self.mouseTap = mouseTap
                self.mouseTapRefusals = mouseTap == nil ? self.mouseTapRefusals + 1 : 0
            }
            if let mouseTap {
                mouseSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, mouseTap, 0)
                CFRunLoopAddSource(runLoop, mouseSource, .commonModes)
                ActiveEventTapGuard.shared.setEnabled(tap: mouseTap, enable: true)
            }

            DispatchQueue.main.async { [weak self] in self?.tapDidStart(tap) }
            if lifecycleLock.withLock({ shouldStopTapThread }) {
                CGEvent.tapEnable(tap: tap, enable: false)
                if let mouseTap { CGEvent.tapEnable(tap: mouseTap, enable: false) }
            } else {
                CFRunLoopRun()
            }

            CGEvent.tapEnable(tap: tap, enable: false)
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
            CFMachPortInvalidate(tap)
            ActiveEventTapGuard.shared.unregisterActiveTap(tap)
            if let mouseTap {
                CGEvent.tapEnable(tap: mouseTap, enable: false)
                if let mouseSource { CFRunLoopRemoveSource(runLoop, mouseSource, .commonModes) }
                CFMachPortInvalidate(mouseTap)
                ActiveEventTapGuard.shared.unregisterActiveTap(mouseTap)
            }
            if clearEventTapThread() { startOnMain() }
        }
    }

    private func clearEventTapThread() -> Bool {
        lifecycleLock.withLock {
            let shouldRestart = pendingTapRestart
            tap = nil
            mouseTap = nil
            // mouseTapRefusals deliberately stays: it has to outlive the
            // teardown its own count asked for, or the rebuild it triggers
            // would clear the count and ask again for the rest of the run.
            tapRunLoop = nil
            tapThread = nil
            shouldStopTapThread = false
            pendingTapRestart = false
            return shouldRestart
        }
    }

    private func startOnMain() {
        DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() }
    }

    private func tapDidStart(_ startedTap: CFMachPort) {
        let generation = lifecycleLock.withLock { () -> UInt? in
            guard tap === startedTap, !shouldStopTapThread else { return nil }
            return mappingGeneration
        }
        guard let generation else { return }
        confirmMapping(for: startedTap, generation: generation, publishingRunState: true)
    }

    /// The mapping is cleared even when this service never applied it: an
    /// app that was killed while the feature was on leaves one behind, and
    /// every path that ends without a live tap takes it out, so the source is
    /// never left as a key that does nothing.
    private func clearLeftoverMapping(synchronously: Bool = false) {
        // Queue even during an in-flight enable. The journal may not exist
        // yet, and a synchronous quit must wait for earlier cleanup work.
        applyMapping(false, synchronously: synchronously)
    }

    /// System wake, display wake, screen unlock, and keyboard hotplug can all
    /// bring a keyboard back without its mapping — and Bluetooth/USB keyboards
    /// often finish attaching a moment after the notification fires.
    private func observeWake() {
        observeSystemEvents()
        startKeyboardObservation()
    }

    private func stopSystemAndDeviceObservation() {
        cancelMappingReapply()
        stopKeyboardObservation()
        let workspace = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { workspace.removeObserver(observer) }
        workspaceObservers = []
        let distributed = DistributedNotificationCenter.default()
        for observer in distributedObservers { distributed.removeObserver(observer) }
        distributedObservers = []
    }

    private func observeSystemEvents() {
        guard workspaceObservers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        let onWakeOrUnlock: (Notification) -> Void = { [weak self] _ in
            self?.handleSystemWakeOrUnlock()
        }
        workspaceObservers = [
            workspace.addObserver(forName: NSWorkspace.didWakeNotification,
                                  object: nil, queue: .main, using: onWakeOrUnlock),
            workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification,
                                  object: nil, queue: .main, using: onWakeOrUnlock),
        ]
        distributedObservers = [
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.screenIsUnlocked"),
                object: nil, queue: .main, using: onWakeOrUnlock
            ),
        ]
    }

    private func handleSystemWakeOrUnlock() {
        ensureTapsEnabledAfterIdle()
        scheduleMappingReapply()
    }

    /// If macOS disabled a tap while asleep or locked, bring it back before the
    /// user presses the Super key so the very first shortcut is not dropped.
    private func ensureTapsEnabledAfterIdle() {
        let currentTaps = lifecycleLock.withLock {
            shouldStopTapThread ? (nil, nil) : (tap, mouseTap)
        }
        guard currentTaps.0 != nil else { return }
        if SessionActivity.shared.isActive, AXIsProcessTrusted(), ActiveEventTapGuard.shared.allowsActiveTaps {
            if let currentTap = currentTaps.0, !CGEvent.tapIsEnabled(tap: currentTap) {
                ActiveEventTapGuard.shared.setEnabled(tap: currentTap, enable: true)
            }
            if let currentMouseTap = currentTaps.1, !CGEvent.tapIsEnabled(tap: currentMouseTap) {
                ActiveEventTapGuard.shared.setEnabled(tap: currentMouseTap, enable: true)
            }
        } else {
            syncWithPreferences()
        }
    }

    private static let keyboardConnected: IOHIDDeviceCallback = { context, _, _, _ in
        guard let context else { return }
        let service = Unmanaged<SuperKeyService>.fromOpaque(context).takeUnretainedValue()
        service.scheduleMappingReapply(delays: [0.25, 1.0, 2.5])
    }

    /// Watches for keyboards that connect. The manager is never opened: an
    /// arrival notice needs no access to the keyboard itself, and opening one
    /// is what macOS puts behind Input Monitoring.
    private func startKeyboardObservation() {
        guard hidManager == nil else { return }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Any]] = [
            [
                kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
                kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Keyboard,
            ],
            [
                kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
                kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Keypad,
            ],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, Self.keyboardConnected, context)
        IOHIDManagerScheduleWithRunLoop(manager,
                                        CFRunLoopGetMain(),
                                        CFRunLoopMode.commonModes.rawValue)
        hidManager = manager
    }

    private func stopKeyboardObservation() {
        guard let manager = hidManager else { return }
        IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
        IOHIDManagerUnscheduleFromRunLoop(manager,
                                          CFRunLoopGetMain(),
                                          CFRunLoopMode.commonModes.rawValue)
        hidManager = nil
    }

    private func scheduleMappingReapply(delays: [TimeInterval] = [0, 0.5, 1.5, 3.0]) {
        let isActive = lifecycleLock.withLock { tap != nil && !shouldStopTapThread }
        guard isActive else { return }
        reapplyWork?.cancel()
        let token = reapplySchedule.restart(delays: delays)
        scheduleMappingReapplyStep(for: token)
    }

    private func scheduleMappingReapplyStep(for token: UUID) {
        guard let delay = reapplySchedule.nextDelay(for: token) else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.reapplySchedule.isCurrent(token) else { return }
            self.reapplyWork = nil
            guard let active = self.lifecycleLock.withLock({
                self.shouldStopTapThread ? nil : self.tap.map { ($0, self.mappingGeneration) }
            }) else { return }
            self.confirmMapping(for: active.0, generation: active.1, publishingRunState: false)
            self.scheduleMappingReapplyStep(for: token)
        }
        reapplyWork = work
        if delay == 0 {
            DispatchQueue.main.async(execute: work)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func cancelMappingReapply() {
        reapplyWork?.cancel()
        reapplyWork = nil
        reapplySchedule.cancel()
    }

    // MARK: - The key mapping

    private func applyMapping(_ enabled: Bool,
                              expectedTap: CFMachPort? = nil,
                              generation: UInt? = nil,
                              checkingKeyboardPresence: Bool = false,
                              synchronously: Bool = false,
                              completion: ((SuperKeyMappingResult) -> Void)? = nil) {
        let source = stateLock.withLock { eventSource }
        stateLock.withLock { lastMappingAt = ProcessInfo.processInfo.systemUptime }
        let work = { [weak self] in
            guard let self else { return }
            if enabled {
                guard let expectedTap, let generation,
                      self.lifecycleLock.withLock({
                          SuperKeySupport.mappingRequestIsAuthorized(
                              requestGeneration: generation,
                              currentGeneration: self.mappingGeneration,
                              tapIsCurrent: self.tap === expectedTap,
                              stopping: self.shouldStopTapThread
                          )
                      })
                else { return }
            }
            let defaults = UserDefaults.standard
            // The old global marker cannot identify a service, even if only
            // one keyboard is currently connected. Retire it without claiming one.
            if defaults.bool(forKey: DefaultsKey.superKeyMappingApplied) {
                defaults.removeObject(forKey: DefaultsKey.superKeyMappingApplied)
                defaults.removeObject(forKey: DefaultsKey.superKeyMappedSource)
            }
            let result: SuperKeyMappingResult
            if checkingKeyboardPresence, Self.hasKeyboardService() == false {
                result = .noKeyboard
            } else {
                result = self.performMapping(enabled, source: source, generation: generation)
            }
            if enabled, result == .noKeyboard {
                self.stateLock.withLock { self.capturesMappedKeys = false }
            }
            if let completion {
                DispatchQueue.main.async { completion(result) }
            }
        }
        if synchronously {
            mappingQueue.sync(execute: work)
        } else {
            mappingQueue.async(execute: work)
        }
    }

    /// All mapping changes run on mappingQueue. Normal teardown, recovery on
    /// launch and the pipe guard share exactly the same scoped cleanup.
    private func performMapping(_ enabled: Bool, source: SuperKeySource,
                                generation: UInt?) -> SuperKeyMappingResult {
        if !enabled || mappingGuard?.source != source {
            stateLock.withLock { capturesMappedKeys = false }
            let cleared = SuperKeyMappingGuard.clear(
                store: mappingStore, token: mappingGuard?.token, source: mappingGuard?.source,
                access: keyboardAccess
            )
            mappingStore.endActivation()
            let retried = mappingGuard?.stop() ?? false
            mappingGuard = nil
            guard cleared || retried else { return .failed(.systemRefused) }
            if !enabled { return .applied }
        }

        let hadGuard = mappingGuard != nil
        var hasConfirmedMapping = false
        let result: SuperKeyMappingResult = mappingStore.withLock(forActivation: true) { boot, previous, save in
            if let previous, previous.token != mappingGuard?.token || previous.source != source {
                return .failed(.systemRefused)
            }
            var owned = previous?.ids ?? []
            let pair = SuperKeyMapping(source: source.usage, destination: SuperKeySupport.triggerUsage)
            func retire(_ id: UInt64) -> Bool {
                guard owned.remove(id) != nil, let mappingGuard else { return true }
                return save(.init(boot: boot, token: mappingGuard.token, source: source, ids: owned))
            }

            var access = keyboardAccess(nil)
            var listed = access.listed(confirming: owned)
            if listed == nil {
                access = keyboardAccess(nil)
                listed = access.listed(confirming: owned)
            }
            guard let keyboards = listed else { return .failed(.systemRefused) }
            let rechecking = keyboards.contains { owned.contains($0.id) }
            func retireDeparted(from listed: [UInt64]) -> Bool {
                owned.subtracting(listed).filter(access.departed).allSatisfy(retire)
            }
            guard retireDeparted(from: keyboards.map(\.id)) else { return .failed(.systemRefused) }
            var tables: [[SuperKeyMapping]] = []
            for entry in keyboards {
                guard let table = access.confirmedTable(entry.keyboard) else { continue }
                if case .value(let mappings) = table, !mappings.contains(pair), !retire(entry.id) {
                    return .failed(.systemRefused)
                }
                tables.append(table.mappings)
            }
            guard tables.count == keyboards.count else { return .failed(.systemRefused) }
            let plans: [SuperKeySupport.KeyboardMappingPlan]
            switch SuperKeySupport.planPerKeyboardMappings(
                tables: tables, source: source, rechecking: rechecking
            ) {
            case .noKeyboard: return .noKeyboard
            case .foreignMapping: return .failed(.foreignMapping)
            case .apply(let changes): plans = changes
            }

            if mappingGuard == nil { mappingGuard = SuperKeyMappingGuard.start(source: source) }
            guard let mappingGuard else { return .failed(.systemRefused) }
            var nativeTables: [UInt64: [SuperKeyMapping]] = [:]
            if source == .capsLock, plans.contains(where: \.needsWrite) {
                nativeTables = clearUnmappedCapsLock(reportedOn: false)
                for (id, table) in nativeTables where !table.contains(pair) {
                    guard retire(id) else { return .failed(.systemRefused) }
                }
            }
            func arm() -> Bool {
                lifecycleLock.withLock {
                    guard generation == mappingGeneration, !shouldStopTapThread else { return false }
                    stateLock.withLock { capturesMappedKeys = true }
                    return true
                }
            }

            var failed = false
            var awaitingConfirmation: UInt64?
            for (entry, plan) in zip(keyboards, plans) where plan.needsWrite {
                // A missing property on the planning client cannot override
                // a different table just seen by the native lock client.
                if let table = nativeTables[entry.id], !SuperKeySupport.mappingsMatch(table, plan.existing) {
                    if !owned.contains(entry.id) || !table.contains(pair) { failed = true }
                    continue
                }
                // A missing property can be transient. A valid table
                // without the pair retires the claim even if plans changed.
                func unchanged() -> Bool {
                    guard let current = access.table(entry.keyboard) else { return false }
                    if case .value(let table) = current, !table.contains(pair), !retire(entry.id) {
                        return false
                    }
                    return current.mappings == plan.existing
                }
                guard unchanged() else { failed = true; break }

                // Stage the journal before touching the device. The guard
                // reads only the committed file, never the proposed IDs.
                let next = owned.union([entry.id])
                var installed = false
                let committed = save(.init(boot: boot, token: mappingGuard.token, source: source, ids: next)) {
                    guard unchanged(), retire(entry.id), arm() else { return false }
                    guard access.write(entry.keyboard, plan.wanted) else { return false }
                    guard case .value(let actual) = access.confirmedTable(entry.keyboard, afterWrite: true) else {
                        // Only an accepted write with no readable result can
                        // still be confirmed by the final service snapshot.
                        awaitingConfirmation = entry.id
                        return false
                    }
                    installed = SuperKeySupport.mappingsMatch(actual, plan.wanted)
                    return installed
                }
                guard committed else {
                    if installed, case .value(let actual) = access.table(entry.keyboard),
                       SuperKeySupport.mappingsMatch(actual, plan.wanted) {
                        _ = access.write(entry.keyboard, plan.existing)
                    }
                    failed = awaitingConfirmation == nil
                    break
                }
                owned = next
            }

            var expected = owned
            if let awaitingConfirmation { expected.insert(awaitingConfirmation) }
            guard let present = access.listed(confirming: expected),
                  retireDeparted(from: present.map(\.id)) else { return .failed(.systemRefused) }
            let planned = Dictionary(uniqueKeysWithValues: zip(keyboards, plans).map { ($0.id, $1.wanted) })
            var actual: [UInt64: [SuperKeyMapping]?] = [:]
            var confirmed = false
            var retained = false
            var conflict = false
            for entry in present {
                let observation = access.confirmedTable(entry.keyboard)
                actual.updateValue(observation?.mappings, forKey: entry.id)
                // Keep the previous claim through an inconclusive readback.
                // Only the final client can confirm the whole plan below.
                if case .absent = observation, owned.contains(entry.id),
                   nativeTables[entry.id]?.contains(pair) == true { retained = true }
                guard case .value(let table) = observation else { continue }
                if awaitingConfirmation == entry.id, let wanted = planned[entry.id],
                   SuperKeySupport.mappingsMatch(table, wanted) {
                    let next = owned.union([entry.id])
                    if save(.init(boot: boot, token: mappingGuard.token, source: source, ids: next)) {
                        owned = next
                        awaitingConfirmation = nil
                    } else if case .value(let current) = access.table(entry.keyboard),
                              SuperKeySupport.mappingsMatch(current, wanted) {
                        _ = access.write(entry.keyboard, current.filter { $0 != pair })
                    }
                }
                if table.contains(pair) {
                    if owned.contains(entry.id) { confirmed = true }
                } else if !retire(entry.id) { return .failed(.systemRefused) }
                if table.contains(where: { $0.source == source.usage && $0 != pair }) { conflict = true }
            }
            guard !conflict else { return .failed(.foreignMapping) }
            hasConfirmedMapping = (confirmed || retained) && actual.values.allSatisfy { $0 != nil }
            guard !failed, awaitingConfirmation == nil else { return .failed(.systemRefused) }
            switch SuperKeySupport.perKeyboardReadback(planned: planned, actual: actual) {
            case .confirmed:
                guard confirmed else { return .failed(.foreignMapping) }
                return arm() ? .applied : .failed(.systemRefused)
            case .noKeyboard: return .noKeyboard
            case .mismatch: return .failed(.systemRefused)
            }
        } ?? .failed(.systemRefused)
        // Never wait for a child that needs the journal lock while holding it.
        if result != .applied && (!hadGuard || !hasConfirmedMapping) {
            stateLock.withLock { capturesMappedKeys = false }
            forgetHeldKey()
            if let mappingGuard {
                _ = SuperKeyMappingGuard.clear(store: mappingStore, token: mappingGuard.token,
                                               source: source, access: keyboardAccess)
            }
            if !hadGuard {
                mappingStore.endActivation()
                _ = mappingGuard?.stop()
                mappingGuard = nil
            }
        }
        return result
    }

    private func confirmMapping(for expectedTap: CFMachPort,
                                generation: UInt,
                                publishingRunState: Bool,
                                checkingKeyboardPresence: Bool = false) {
        applyMapping(true, expectedTap: expectedTap, generation: generation,
                     checkingKeyboardPresence: checkingKeyboardPresence) { [weak self] result in
            self?.mappingDidFinish(result, for: expectedTap, generation: generation,
                                   publishingRunState: publishingRunState)
        }
    }

    private func mappingDidFinish(_ result: SuperKeyMappingResult, for expectedTap: CFMachPort,
                                  generation: UInt, publishingRunState: Bool) {
        let active = lifecycleLock.withLock {
            SuperKeySupport.mappingRequestIsAuthorized(
                requestGeneration: generation, currentGeneration: mappingGeneration,
                tapIsCurrent: tap === expectedTap, stopping: shouldStopTapThread
            )
        }
        guard active else { return }
        switch result {
        case .applied:
            cancelKeyboardWait()
            setMappingFailure(nil)
            if publishingRunState || !isRunning { finishStart() }
        case .noKeyboard:
            if keyboardRetry == nil {
                forgetHeldKey()
                ShortcutRecordingTap.resetSuperKey()
                isRunning = false
                Self.isEngaged = false
            }
            setMappingFailure(nil)
            waitForKeyboard(for: expectedTap, generation: generation)
        case .failed(let failure):
            if publishingRunState || keyboardRetry != nil {
                stop()
            } else {
                if !stateLock.withLock({ capturesMappedKeys }) {
                    ShortcutRecordingTap.resetSuperKey()
                    Self.isEngaged = false
                }
                isRunning = false
            }
            setMappingFailure(failure)
        }
    }

    private func waitForKeyboard(for expectedTap: CFMachPort, generation: UInt) {
        keyboardRetry?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.confirmMapping(for: expectedTap, generation: generation,
                                 publishingRunState: true, checkingKeyboardPresence: true)
        }
        keyboardRetry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + keyboardRetryDelay, execute: work)
        keyboardRetryDelay = min(mappingRepairInterval, keyboardRetryDelay * 2)
    }

    private func cancelKeyboardWait() {
        keyboardRetry?.cancel()
        keyboardRetry = nil
        keyboardRetryDelay = 0.25
    }

    /// Only a known absence can skip the full mapping check.
    private static func hasKeyboardService() -> Bool? {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        defer { withExtendedLifetime(client) {} }
        guard let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else { return nil }
        for service in services where IOHIDServiceClientConformsTo(
            service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)
        ) != 0 {
            // A mouse with keyboard buttons can also conform to Keyboard.
            // Match keyboards by primary usage.
            guard let page = IOHIDServiceClientCopyProperty(service, kIOHIDPrimaryUsagePageKey as CFString) as? NSNumber,
                  let usage = IOHIDServiceClientCopyProperty(service, kIOHIDPrimaryUsageKey as CFString) as? NSNumber
            else { return nil }
            if page.uint32Value == UInt32(kHIDPage_GenericDesktop),
               usage.uint32Value == UInt32(kHIDUsage_GD_Keyboard) { return true }
        }
        return false
    }

    private func finishStart() {
        // Caps Lock left on would have no way back once the key stops locking.
        let lastSoloGeneration = stateLock.withLock { soloCapsLockWrite?.generation }
        if source == .capsLock, lastSoloGeneration != lifecycleLock.withLock({ mappingGeneration }) {
            setCapsLock(false)
        }
        observeWake()
        isRunning = true
        Self.isEngaged = true
    }

    /// Repair runs every few seconds while typing; republishing an unchanged
    /// reason would redraw Settings just as often.
    private func setMappingFailure(_ failure: SuperKeyMappingFailure?) {
        guard mappingFailure != failure else { return }
        mappingFailure = failure
    }

    /// A keyboard that arrives after the mapping was applied still sends the
    /// raw source; the first press on it is the signal to map it too. Repaired
    /// at most once every few seconds. A keyboard that refuses the mapping
    /// cannot turn typing into a stream of commands.
    private func repairMappingIfStale(rawCapsLockOn: Bool?) {
        guard let active = lifecycleLock.withLock({
            shouldStopTapThread ? nil : tap.map { ($0, mappingGeneration) }
        }) else { return }
        if let rawCapsLockOn {
            // Inspect the devices before our queued repair installs F18. Even
            // a throttled repair must neutralize a newly attached keyboard.
            mappingQueue.async { [weak self] in
                guard let self, self.lifecycleLock.withLock({
                    self.tap === active.0 && self.mappingGeneration == active.1 && !self.shouldStopTapThread
                }) else { return }
                let tables = self.clearUnmappedCapsLock(reportedOn: rawCapsLockOn)
                guard let handle = self.mappingGuard, handle.source == .capsLock else { return }
                let pair = SuperKeyMapping(source: handle.source.usage, destination: SuperKeySupport.triggerUsage)
                let lost = tables.compactMap { $0.value.contains(pair) ? nil : $0.key }
                guard !lost.isEmpty else { return }
                // The next mapping check may be throttled. Retire only this
                // activation's claims before a later rule can be mistaken for ours.
                _ = self.mappingStore.withLock { _, previous, save in
                    guard var saved = previous, saved.token == handle.token, saved.source == handle.source,
                          !saved.ids.isDisjoint(with: lost) else { return }
                    saved.ids.subtract(lost)
                    _ = save(saved)
                }
            }
        }
        let now = ProcessInfo.processInfo.systemUptime
        let shouldRepair = stateLock.withLock {
            now - lastMappingAt >= mappingRepairInterval
        }
        if shouldRepair {
            confirmMapping(for: active.0, generation: active.1, publishingRunState: false)
        }
    }

    // MARK: - The tap

    private func handle(type: CGEventType, event: CGEvent, isMouseTap: Bool = false) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let currentTaps = lifecycleLock.withLock {
                shouldStopTapThread ? (nil, nil) : (tap, mouseTap)
            }
            if SessionActivity.shared.isActive, AXIsProcessTrusted(), ActiveEventTapGuard.shared.allowsActiveTaps {
                if let currentTap = currentTaps.0 { ActiveEventTapGuard.shared.setEnabled(tap: currentTap, enable: true) }
                if let currentMouseTap = currentTaps.1 { ActiveEventTapGuard.shared.setEnabled(tap: currentMouseTap, enable: true) }
            } else if currentTaps.0 != nil || currentTaps.1 != nil {
                DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() }
            }
            if !isMouseTap { forgetHeldKey() }
            return Unmanaged.passUnretained(event)
        }
        guard ActiveEventTapGuard.shared.noteActiveTapActivity() else {
            return Unmanaged.passUnretained(event)
        }
        let source = stateLock.withLock { eventSource }
        let event0 = SuperKeyService.classify(type: type, source: source, event: event)
        guard let decision = stateLock.withLock({ () -> SuperKeySupport.Decision? in
            guard state.shouldCapture(event0, enabled: capturesMappedKeys) else { return nil }
            return state.decide(event0)
        }) else { return Unmanaged.passUnretained(event) }
        // Only the key's own events say it is still down: the first press and
        // the repeats the system sends while it is held. Keys pressed meanwhile
        // must NOT push the deadline out. Someone whose keyboard is stuck under
        // a press that never lifted is typing, and letting that typing hold the
        // deadline open would keep it stuck for exactly as long as they kept
        // trying to get out of it.
        switch event0 {
        case .triggerDown:
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      self.lifecycleLock.withLock({
                          self.tap != nil && !self.shouldStopTapThread
                      }),
                      self.stateLock.withLock({ self.state.isHeld })
                else { return }
                self.armHeldKeyWatchdog()
            }
        case .triggerUp:
            DispatchQueue.main.async { [weak self] in
                self?.cancelHeldKeyWatchdog()
                self?.onHoldEnded?(true)
            }
        case .otherKey, .otherModifier, .sourceKey:
            break
        }
        switch decision {
        case .pass:
            return Unmanaged.passUnretained(event)
        case .swallow:
            return nil
        case .addModifiers:
            let modifierFlags = stateLock.withLock { eventModifiers.cgFlags }
            event.flags = event.flags.union(modifierFlags)
            return Unmanaged.passUnretained(event)
        case .soloTap(repeated: let repeated):
            performSoloAction(longHold: false, repeated: repeated, flags: event.flags)
            return nil
        case .soloHold(repeated: let repeated):
            performSoloAction(longHold: true, repeated: repeated, flags: event.flags)
            return nil
        case .interceptAndRemap:
            if source == .capsLock { stateLock.withLock { rawCapsLockCount &+= 1 } }
            repairMappingIfStale(rawCapsLockOn: source == .capsLock ? event.flags.contains(.maskAlphaShift) : nil)
            return nil
        }
    }

    // MARK: - A press whose release never came

    private func armHeldKeyWatchdog() {
        heldKeyWatchdog?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reevaluateHold() }
        heldKeyWatchdog = work
        DispatchQueue.main.asyncAfter(deadline: .now() + heldKeyTimeout, execute: work)
    }

    /// Decides whether a hold that reached its deadline should survive, and
    /// acts on it — re-arm the watchdog or let the modifiers go. The watchdog
    /// exists for a press whose key-up was lost, but the physical key (F18) does
    /// not autorepeat, so a key held perfectly steadily reaches here too. The
    /// only way to tell those apart is the real hardware state: still down means
    /// the hold is real, so watch again; up means the release was missed, so let
    /// go. Runs on the main thread, where the watchdog is scheduled; only the
    /// hardware read is moved off it.
    private func reevaluateHold() {
        guard stateLock.withLock({ state.isHeld }),
              lifecycleLock.withLock({ tap != nil && !shouldStopTapThread })
        else { forgetHeldKey(); return }
        readPhysicalKeyDown { [weak self] physicalKeyDown in
            guard let self else { return }
            // Re-read on the way back: the key may have come up during the hop.
            let stateThinksHeld = self.stateLock.withLock { self.state.isHeld }
            let tapAlive = self.lifecycleLock.withLock { self.tap != nil && !self.shouldStopTapThread }
            switch SuperKeySupport.heldKeyWatchdogOutcome(physicalKeyDown: physicalKeyDown,
                                                          stateThinksHeld: stateThinksHeld,
                                                          tapAlive: tapAlive) {
            case .reArm:
                self.armHeldKeyWatchdog()
            case .forget:
                self.forgetHeldKey()
            }
        }
    }

    /// Reads whether the physical source key is down, then calls `handler` on
    /// the main thread. It queries `triggerKeyCode` (F18), not `source.keyCode`:
    /// the key the user presses is remapped to F18 by the keyboard service, so that is what
    /// the hardware reports as down. Two things force the read off the main
    /// thread: keyState reaches the window server over a lock the main run loop
    /// itself has to service, so calling it from a main-queue block deadlocks
    /// the app; and only `.hidSystemState` reflects the remapped key — the
    /// combined session state reports it up even while it is held.
    private func readPhysicalKeyDown(_ handler: @escaping (Bool) -> Void) {
        let key = CGKeyCode(SuperKeySupport.triggerKeyCode)
        DispatchQueue.global(qos: .userInitiated).async {
            let physicalKeyDown = CGEventSource.keyState(.hidSystemState, key: key)
            DispatchQueue.main.async { handler(physicalKeyDown) }
        }
    }

    private func cancelHeldKeyWatchdog() {
        heldKeyWatchdog?.cancel()
        heldKeyWatchdog = nil
    }

    /// Back to the key being up. State resets synchronously; UI callbacks stay
    /// on the main thread.
    private func forgetHeldKey() {
        let wasHeld = stateLock.withLock { () -> Bool in
            let held = state.isHeld
            state.reset()
            return held
        }
        let notify = { [weak self] in
            self?.cancelHeldKeyWatchdog()
            if wasHeld { self?.onHoldEnded?(false) }
        }
        if Thread.isMainThread {
            notify()
        } else {
            DispatchQueue.main.async(execute: notify)
        }
    }

    private static func classify(type: CGEventType, source: SuperKeySource,
                                 event: CGEvent) -> SuperKeySupport.Event {
        // A mouse press while the key is held behaves like any other key: the
        // modifiers ride along and the press cancels the solo action. Answered
        // above the keycode read on purpose: a mouse event carries no keycode
        // and the field reads back as 0 on one, which is the keycode for A.
        // Kept here, no caller can hand that phantom key to anything.
        if mouseDownTypes.contains(type) { return .otherKey }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .flagsChanged {
            return keyCode == source.keyCode ? .sourceKey : .otherModifier
        }
        guard keyCode == SuperKeySupport.triggerKeyCode else { return .otherKey }
        let timestamp = EventTimestamp.nanoseconds(of: event)
        if type == .keyDown {
            return .triggerDown(
                isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                hasPrimaryModifiers: !GlobalShortcutModifiers(cgFlags: event.flags).isEmpty,
                timestamp: timestamp
            )
        }
        return .triggerUp(timestamp: timestamp)
    }

    // MARK: - Tapped on its own

    private func performSoloAction(longHold: Bool, repeated: Bool, flags: CGEventFlags) {
        let action = stateLock.withLock { soloAction }
        switch SuperKeySupport.soloEffect(action: action,
                                          longHold: longHold,
                                          repeated: repeated) {
        case .none:
            return
        case .escape:
            runOnMainIfNeeded { _ = Self.postKey(CGKeyCode(kVK_Escape)) }
        case .capsLock:
            toggleCapsLock(flags: flags)
        case .inputSource:
            // Must finish before this tap returns: the next keystroke is already
            // in flight, and hopping to main (or waiting on Accessibility) left
            // that character in the old source.
            Self.selectNextInputSource()
        }
    }

    private func runOnMainIfNeeded(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    private static func postKey(_ keyCode: CGKeyCode) -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else { return false }
        // The HID source can inherit a still-held physical modifier.
        down.flags = []
        up.flags = []
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
        return true
    }

    /// Cycle enabled keyboard sources through TIS before the tap lets the next
    /// key through. An earlier path asked another app for marked text (up to
    /// 200 ms) and then slept 100 ms so Control-Space could commit IME
    /// composition; that wait ran on every tap, including ones with nothing to
    /// commit. Selecting the next source directly lets the input method commit
    /// or cancel on its own, the same way the Input menu does.
    private static func selectNextInputSource() {
        let apply = {
            let sources = InputSourceSelection.selectableInputSources()
            let ids = sources.compactMap {
                InputSourceSelection.inputSourceString($0, property: kTISPropertyInputSourceID)
            }
            guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return }
            let currentID = InputSourceSelection.inputSourceString(current, property: kTISPropertyInputSourceID)
            guard let nextID = SuperKeySupport.nextInputSourceID(currentID: currentID,
                                                                 enabledIDs: ids),
                  let next = sources.first(where: {
                      InputSourceSelection.inputSourceString($0, property: kTISPropertyInputSourceID) == nextID
                  })
            else { return }
            _ = TISSelectInputSource(next)
        }
        // TIS talks to the text-input server from the main thread. Waiting
        // for it keeps the switch ahead of the next keystroke this tap is
        // about to let through, but only for a limited time: a switch the main
        // thread does not start in time is dropped rather than holding the
        // keyboard of every app until it is free.
        if Thread.isMainThread {
            apply()
        } else {
            _ = MainThreadGate.mainQueue.run(apply)
        }
    }

    // MARK: - Caps Lock itself

    private func toggleCapsLock(flags: CGEventFlags) {
        let generation = lifecycleLock.withLock { mappingGeneration }
        let atRelease = stateLock.withLock { (raw: rawCapsLockCount, write: soloCapsLockWrite?.count) }
        runOnMainIfNeeded {
            guard self.lifecycleLock.withLock({
                self.tap != nil && self.mappingGeneration == generation && !self.shouldStopTapThread
            }) else { return }
            let (rawCount, lastWrite) = self.stateLock.withLock { (self.rawCapsLockCount, self.soloCapsLockWrite) }
            let wasOn: Bool
            if let lastWrite, lastWrite.generation == generation, lastWrite.count != atRelease.write {
                wasOn = lastWrite.on  // An earlier queued solo action just ran.
            } else if rawCount != atRelease.raw {
                wasOn = flags.contains(.maskAlphaShift)  // The live lock can already reflect a later raw press.
            } else {
                wasOn = self.capsLockIsOn() ?? flags.contains(.maskAlphaShift)
            }
            if self.setCapsLock(!wasOn) {
                self.stateLock.withLock {
                    self.soloCapsLockWrite = (generation, (lastWrite?.count ?? 0) &+ 1, !wasOn)
                }
            }
        }
    }

    /// Setting the system lock emits flagsChanged on mapped keyboards too.
    /// Only a keyboard that still has a native Caps Lock needs a corrective
    /// write. A system-wide reset here would undo a solo tap on another device.
    private func clearUnmappedCapsLock(reportedOn: Bool) -> [UInt64: [SuperKeyMapping]] {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        // The services read and write properties through their client's connection.
        defer { withExtendedLifetime(client) {} }
        let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        var seen = Set<UInt64>()
        var tables: [UInt64: [SuperKeyMapping]] = [:]
        for keyboard in services {
            guard IOHIDServiceClientConformsTo(keyboard, UInt32(kHIDPage_GenericDesktop),
                                               UInt32(kHIDUsage_GD_Keyboard)) != 0 else { continue }
            let mapping = IOHIDServiceClientCopyProperty(keyboard, SuperKeySupport.userMappingProperty as CFString)
            // A native lock reset also reads the table. Only a valid table
            // on an unambiguous service can disprove an earlier mapping.
            if let id = SuperKeyMappingGuard.validatedRegistryID(IOHIDServiceClientGetRegistryID(keyboard)) {
                if !seen.insert(id).inserted {
                    tables[id] = nil
                } else if case .value(let table) = SuperKeyMappingGuard.Table.read(mapping) {
                    tables[id] = table
                }
            }
            guard SuperKeySupport.hasNativeCapsLock(in: mapping) else { continue }
            let lockKey = "HIDCapsLockState" as CFString
            if reportedOn || IOHIDServiceClientCopyProperty(keyboard, lockKey) as? Bool != false {
                _ = IOHIDServiceClientSetProperty(keyboard, lockKey, kCFBooleanFalse)
            }
        }
        return tables
    }

    /// The lock state lives with the system's own keyboard service, which is
    /// also what lights the key.
    private func withHIDSystem<T>(_ body: (io_connect_t) -> T?) -> T? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connection) == KERN_SUCCESS
        else { return nil }
        defer { IOServiceClose(connection) }
        return body(connection)
    }

    private func capsLockIsOn() -> Bool? {
        withHIDSystem { connection in
            var state = false
            guard IOHIDGetModifierLockState(connection, Int32(kIOHIDCapsLockState), &state) == KERN_SUCCESS
            else { return nil }
            return state
        }
    }

    @discardableResult private func setCapsLock(_ on: Bool) -> Bool {
        withHIDSystem { connection in
            IOHIDSetModifierLockState(connection, Int32(kIOHIDCapsLockState), on) == KERN_SUCCESS
        } ?? false
    }
}
