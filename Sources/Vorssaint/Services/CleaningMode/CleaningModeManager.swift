// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import SwiftUI

/// "Cleaning mode" temporarily locks the keyboard so the user can wipe it down
/// without typing gibberish, then restores it on a deliberate gesture. The lock
/// is a HID-level event tap that swallows key events before the system handles
/// them, including keyboard system keys such as brightness, media and volume.
/// The very same tap watches for the unlock gesture, so there is always a way
/// back.
///
/// Two deliberate escapes guarantee no one is ever stranded:
///   1. press Escape five times in a row,
///   2. click Unlock on the overlay (pointer movement and clicks stay available).
///
/// Requires Accessibility, like the app's other event taps. If it is missing the
/// tap can't be created, so we never lock the keyboard with no way to unlock it.
///
/// Agent Lock uses the same lock with a PIN screen in place of both escapes:
/// apps and agents keep running underneath, idle sleep is held off, and only
/// the PIN, or one recovery answer and a new PIN, unlocks. It never starts
/// without a saved PIN.
final class CleaningModeManager: ObservableObject {
    static let shared = CleaningModeManager()

    private static let systemDefinedEventType = CGEventType(rawValue: CleaningSystemKeyEvent.systemDefinedEventTypeRawValue)!
    private static let gestureEventType = CGEventType(rawValue: UInt32(NSEvent.EventType.gesture.rawValue))!
    private static let escapeKeyCode: Int64 = 53
    private static let eventMask: CGEventMask = [
        CGEventType.keyDown,
        .keyUp,
        .flagsChanged,
        .scrollWheel,
        .leftMouseDown,
        .leftMouseUp,
        .rightMouseDown,
        .rightMouseUp,
        .otherMouseDown,
        .otherMouseUp,
        systemDefinedEventType,
        gestureEventType,
    ].reduce(CGEventMask(0)) { mask, type in
        mask | (CGEventMask(1) << type.rawValue)
    }

    @Published private(set) var isActive = false
    /// Consecutive Escape presses so far (0...unlockThreshold). The
    /// overlay shows this as progress.
    @Published private(set) var unlockProgress = 0

    /// Deliberate Escape presses needed to unlock. Other keys reset the count so
    /// wiping the keyboard cannot complete the gesture accidentally.
    let unlockThreshold = 5

    enum Kind { case cleaning, agent }
    @Published private(set) var kind = Kind.cleaning
    /// The PIN screen while Agent Lock is up.
    @Published private(set) var agentEntry = AgentLockEntry()
    private var agentCredentials: AgentLockCredentials?
    private var agentSleepActivity: NSObjectProtocol?

    private var tap: CFMachPort?
    private var stallPolicy: CleaningStallPolicy?
    private var runLoopSource: CFRunLoopSource?
    private var overlays: [NSPanel] = []
    private var screenObserver: NSObjectProtocol?
    private var shouldRestoreSuspendedFeaturesOnSessionReturn = false
    // Mouse events still pass through Cleaning Mode. We only remember the
    // down/up lifecycle so teardown never cuts a click in half.
    private var mouseReleaseGate = CleaningMouseReleaseGate()
    /// Ends a user unlock's wait for a release this tap never sees.
    private var releaseDeadline: DispatchWorkItem?

    /// The unlock-gesture state machine (pure, unit-tested separately).
    /// The 6s press window forgives hesitant, deliberate presses — at 2s a user
    /// pressing Escape slower than once per two seconds could never unlock
    /// (progress restarted at 1 on every press). The window's one remaining job
    /// is rejecting five isolated Esc-only contacts spread across a long wipe:
    /// every other key resets the count — modifiers included, they reach the
    /// counter as flags-changed events — and auto-repeat never counts, but a
    /// cloth can strike Escape alone. Widening to 6s weakens that guard on
    /// purpose — a gesture a deliberate user cannot complete protects nothing.
    private lazy var unlock = CleaningUnlockCounter(requiredKeyCode: Self.escapeKeyCode,
                                                    threshold: unlockThreshold,
                                                    pressWindow: 6.0)

    private init() {
        // A switched-away login session cannot keep a filter tap in the input
        // chain. Cleaning is a temporary local state, so leaving the session
        // ends it; suspended features resume only after this session returns.
        SessionActivity.shared.onChange { [weak self] active in
            guard let self else { return }
            if active {
                guard self.shouldRestoreSuspendedFeaturesOnSessionReturn else { return }
                self.shouldRestoreSuspendedFeaturesOnSessionReturn = false
                self.resumeSuspendedFeatures()
            } else if self.isActive {
                self.deactivate(restoreSuspendedFeatures: false)
            }
        }
    }

    func toggle() { isActive ? deactivate() : activate() }

    func activate() { activate(kind: .cleaning) }

    /// Without a saved PIN there would be no way back, so this opens Agent
    /// Lock's settings instead of locking.
    func activateAgentLock() {
        guard !isActive else { return }
        guard let credentials = AgentLockCredentials.load() else {
            SettingsRouter.shared.request(AppFeature.agentLock.settingsDestination)
            appDelegate()?.openSettingsWindow()
            return
        }
        agentCredentials = credentials
        activate(kind: .agent)
    }

    /// Starts the lock. No-op (and guides the user) when Accessibility is missing,
    /// because without the tap there would be no way to unlock the keyboard.
    private func activate(kind: Kind) {
        guard !isActive else { return }
        // Check Accessibility explicitly (same gate the other event taps use) so a
        // missing grant is reported clearly, rather than inferred from a nil tap.
        guard Permissions.shared.accessibility else {
            promptForAccessibility()
            return
        }
        mouseReleaseGate.reset()
        // Set before the tap exists, so no event is ever read under the other kind.
        self.kind = kind
        agentEntry = AgentLockEntry(questions: agentCredentials?.answeredQuestions ?? [])
        guard installTap() else { return }
        // Debounce must not filter while the lock is up: its tap can run ahead
        // of ours (head-insert order depends on creation order) and would eat
        // the repeated same-key presses the unlock gesture counts on.
        KeyboardDebounceService.shared.suspend()
        MouseClickDebounceService.shared.suspend()
        // Wiping the trackpad is nothing but stray three-finger contacts;
        // middle-click emulation must not fire from them.
        MiddleClickService.shared.suspend()
        MouseNavigationService.shared.suspend()
        // A stray side-button press while wiping the mouse must not type a
        // key combination into the frontmost app (the synthesized keys are
        // posted below this lock's keyboard tap) nor open the wheel over
        // the cleaning overlay.
        MouseButtonShortcutService.shared.suspend()
        RadialMenuService.shared.suspend()
        unlock.reset()
        unlockProgress = 0
        if kind == .agent {
            // Idle sleep would pause the agents the lock is there to let finish.
            agentSleepActivity = ProcessInfo.processInfo.beginActivity(
                options: .idleSystemSleepDisabled, reason: "Agent Lock is keeping agents running")
        }
        isActive = true
        installScreenObserver()
        showOverlays()
    }

    /// The Unlock button and the Escape gesture. Agent Lock ignores it: only
    /// its PIN, or a recovery answer and a new PIN, unlocks.
    func deactivate() {
        guard kind == .cleaning else { return }
        requestDeactivation()
    }

    private func requestDeactivation() {
        guard isActive else { return }
        // If a click began while the overlay was up, keep the overlay and tap
        // alive until its real mouse-up passes through. Never manufacture a
        // release: the physical event is the only event that completes the click.
        armReleaseDeadline()
        guard mouseReleaseGate.requestDeactivation() else { return }
        scheduleUserDeactivation()
    }

    /// Every unlock path waits on the gate, and the overlay can cover the menu
    /// bar, so the wait is bounded. Nothing is posted; it only stops waiting.
    private func armReleaseDeadline() {
        guard releaseDeadline == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.releaseDeadline = nil
            guard self.isActive, self.mouseReleaseGate.releaseWaitExpired() else { return }
            self.scheduleUserDeactivation()
        }
        releaseDeadline = work
        DispatchQueue.main.asyncAfter(deadline: .now() + CleaningMouseReleaseGate.releaseWaitLimit, execute: work)
    }

    /// Permission teardown must remove the tap before Accessibility is reset.
    func deactivateForSystemTeardown() {
        deactivate(restoreSuspendedFeatures: true)
    }

    private func deactivate(restoreSuspendedFeatures: Bool) {
        guard isActive else { return }
        // Session/tap failure paths cannot wait for another input event. They
        // retain the existing fail-open behaviour and tear down immediately.
        finishDeactivation(restoreSuspendedFeatures: restoreSuspendedFeatures)
    }

    private func scheduleUserDeactivation() {
        // Even when no button is currently held, leave the AppKit control action
        // before unmapping its non-activating panel. A new press may arrive before
        // this block runs, so keep the request pending until teardown completes.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isActive, self.mouseReleaseGate.deactivationPending,
                  self.mouseReleaseGate.pressedButtons.isEmpty else { return }
            self.finishDeactivation(restoreSuspendedFeatures: true)
        }
    }

    private func finishDeactivation(restoreSuspendedFeatures: Bool) {
        guard isActive else { return }
        releaseDeadline?.cancel()
        releaseDeadline = nil
        mouseReleaseGate.reset()
        removeTap()
        removeScreenObserver()
        hideOverlays()
        unlock.reset()
        unlockProgress = 0
        if let agentSleepActivity {
            ProcessInfo.processInfo.endActivity(agentSleepActivity)
        }
        agentSleepActivity = nil
        agentCredentials = nil
        agentEntry = AgentLockEntry()
        isActive = false
        guard restoreSuspendedFeatures else {
            shouldRestoreSuspendedFeaturesOnSessionReturn = true
            return
        }
        shouldRestoreSuspendedFeaturesOnSessionReturn = false
        resumeSuspendedFeatures()
    }

    private func resumeSuspendedFeatures() {
        // Each owner reads its current availability, preference and permission,
        // so a feature changed while Cleaning Mode was active stays changed.
        KeyboardDebounceService.shared.syncWithPreferences()
        MouseClickDebounceService.shared.syncWithPreferences()
        MiddleClickService.shared.syncWithPreferences()
        MouseNavigationService.shared.syncWithPreferences()
        MouseButtonShortcutService.shared.syncWithPreferences()
        RadialMenuService.shared.syncWithPreferences()
    }

    // MARK: - Event tap

    private func installTap() -> Bool {
        let mask = Self.eventMask
        unlock.reset()
        let policy = CleaningStallPolicy(unlock: unlock) { [weak self] policy in
            DispatchQueue.main.async {
                guard let self, self.stallPolicy === policy else { return }
                self.deactivate()
            }
        }
        guard let tap = MainHandledTap.create(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let manager = Unmanaged<CleaningModeManager>.fromOpaque(userInfo).takeUnretainedValue()
                return manager.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque(),
            stallPolicy: policy
        ) else {
            return false
        }
        self.tap = tap
        stallPolicy = policy
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        MainHandledTap.serve(source)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func removeTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        MainHandledTap.retire(tap, source: runLoopSource)
        stallPolicy = nil
        tap = nil
        runLoopSource = nil
    }

    /// The tap callback. `MainHandledTap` runs it on the main thread, so it can
    /// touch published state and AppKit directly.
    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // The system disables taps that stall or when the session locks; re-arm so
        // the keyboard stays locked instead of silently coming back.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // A missed key may have broken the sequence of Escape presses.
            unlock.reset()
            unlockProgress = 0
            if SessionActivity.shared.isActive, AXIsProcessTrusted(), let tap {
                // A disabled tap creates an observation gap: any tracked mouseDown
                // may already have received its real mouseUp while we were blind.
                // Invalidate that incomplete sequence so no later unlock can wait
                // forever for a release that already happened. If the user had
                // already requested deactivation, fail open after the callback.
                let shouldFinishUserDeactivation = mouseReleaseGate.deactivationPending
                mouseReleaseGate.invalidateTrackedPresses()
                CGEvent.tapEnable(tap: tap, enable: true)
                if shouldFinishUserDeactivation {
                    scheduleUserDeactivation()
                }
                return nil
            }
            let restoreSuspendedFeatures = SessionActivity.shared.isActive
            DispatchQueue.main.async { [weak self] in
                self?.deactivate(restoreSuspendedFeatures: restoreSuspendedFeatures)
            }
            return Unmanaged.passUnretained(event)
        }

        // Mouse clicks are never locked. Observe only their boundaries so a
        // user-requested teardown can wait for a matching real release.
        if handleMouseButton(type: type, event: event) {
            return Unmanaged.passUnretained(event)
        }

        if kind == .agent {
            // Typed keys go to the PIN screen. Modifiers and media keys stay
            // swallowed, and a held key is entered once.
            if type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                registerAgentKeyDown(event)
            }
            return nil
        }

        // Feed key-downs to the unlock state machine. Auto-repeat (holding a key)
        // is ignored, so only distinct, deliberate taps of the same key count.
        if type == .keyDown {
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            registerUnlockKeyDown(code: code, isRepeat: isRepeat)
        } else if type == .flagsChanged {
            // Shift, control, option, command, fn and caps lock arrive here rather
            // than as key-downs, and they are the keys nearest Escape — a cloth
            // resting on them must reset the count like any other key. Both the
            // press and the release report the same key code and neither is
            // Escape, so each one resets and the pair is idempotent. Modifiers
            // never auto-repeat.
            registerUnlockKeyDown(code: event.getIntegerValueField(.keyboardEventKeycode),
                                  isRepeat: false)
        } else if type == Self.systemDefinedEventType,
                  let systemKey = systemKeyEvent(from: event),
                  systemKey.isKeyDown {
            registerUnlockKeyDown(code: systemKey.code, isRepeat: systemKey.isRepeat)
        }

        // Swallow keys, scrolling and trackpad gestures while the lock is on.
        // Pointer movement and clicks remain available for the Unlock button.
        return nil
    }

    private func handleMouseButton(type: CGEventType, event: CGEvent) -> Bool {
        let button: Int64
        let isDown: Bool
        switch type {
        case .leftMouseDown:
            button = 0
            isDown = true
        case .leftMouseUp:
            button = 0
            isDown = false
        case .rightMouseDown:
            button = 1
            isDown = true
        case .rightMouseUp:
            button = 1
            isDown = false
        case .otherMouseDown:
            button = event.getIntegerValueField(.mouseEventButtonNumber)
            isDown = true
        case .otherMouseUp:
            button = event.getIntegerValueField(.mouseEventButtonNumber)
            isDown = false
        default:
            return false
        }

        if isDown {
            mouseReleaseGate.buttonDown(button)
        } else if mouseReleaseGate.buttonUp(button) {
            // The callback is running on this tap's run loop. Removing the tap
            // here would invalidate it from its own callback stack, so finish on
            // the next main-loop turn after the real release has propagated.
            scheduleUserDeactivation()
        }
        return true
    }

    private func systemKeyEvent(from event: CGEvent) -> CleaningSystemKeyEvent? {
        guard let nsEvent = NSEvent(cgEvent: event) else { return nil }
        return CleaningSystemKeyEvent.decode(subtype: Int(nsEvent.subtype.rawValue),
                                             data1: nsEvent.data1)
    }

    private func registerUnlockKeyDown(code: Int64, isRepeat: Bool) {
        let unlocked = unlock.registerKeyDown(code: code,
                                              time: ProcessInfo.processInfo.systemUptime,
                                              isRepeat: isRepeat)
        unlockProgress = unlock.progress
        if unlocked {
            // deactivate() only records the request here; actual teardown is
            // scheduled after this tap callback has returned.
            deactivate()
        }
    }

    private func registerAgentKeyDown(_ event: CGEvent) {
        guard let credentials = agentCredentials else { return }
        let outcome = agentEntry.press(keyCode: Int(event.getIntegerValueField(.keyboardEventKeycode)),
                                       characters: NSEvent(cgEvent: event)?.characters ?? "",
                                       at: ProcessInfo.processInfo.systemUptime,
                                       credentials: credentials)
        switch outcome {
        case .stay:
            return
        case .unlock:
            break
        case .unlockWithNewPIN(let pin):
            credentials.replacingPIN(pin)?.save()
        }
        requestDeactivation()
    }

    // MARK: - Agent Lock overlay actions

    func agentForgotPIN() { agentEntry.forgotPIN() }
    func agentNextQuestion() { agentEntry.nextQuestion() }
    func agentCancelEntry() { agentEntry.cancel() }

    // MARK: - Overlay

    private func showOverlays() {
        let frames = NSScreen.screens.map(\.frame)
        let targetFrames = frames.isEmpty
            ? [NSRect(x: 0, y: 0, width: 800, height: 600)]
            : frames
        // Screen notifications can arrive in bursts even when the frames stay
        // unchanged. Reuse those panels so the overlay never flashes or drops a click.
        var reusable = overlays
        overlays = targetFrames.map { frame in
            if let index = reusable.firstIndex(where: { $0.frame == frame }) {
                return reusable.remove(at: index)
            }
            return makeOverlay(frame: frame)
        }
        reusable.forEach { $0.orderOut(nil) }
    }

    private func makeOverlay(frame: NSRect) -> NSPanel {
        let panel = OverlayPanel(contentRect: frame,
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        // Above the menu bar and full-screen apps — the shielding level macOS uses
        // for its own lock-style windows.
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // acceptsFirstMouse so the Unlock button fires on the very first click even
        // though the panel never becomes key or activates the app — otherwise that
        // click would just be absorbed as the window-activating click.
        // Agent Lock's screen is opaque everywhere, so no click reaches an app
        // below it, whatever Cleaning Mode's keep-visible choice is.
        let host = OverlayHostingView(rootView: kind == .agent
            ? AnyView(AgentLockOverlayView()) : AnyView(CleaningOverlayView()))
        host.frame = NSRect(origin: .zero, size: frame.size)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        panel.orderFrontRegardless()
        return panel
    }

    private func hideOverlays() {
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
    }

    private func installScreenObserver() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard self?.isActive == true else { return }
            self?.showOverlays()
        }
    }

    private func removeScreenObserver() {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        screenObserver = nil
    }

    /// Hosting view that accepts the first click into the (non-key, non-activating)
    /// overlay panel, so the Unlock button works without a throwaway activating click.
    private final class OverlayHostingView: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private func promptForAccessibility() {
        let strings = L10n.shared.s
        let alert = NSAlert()
        alert.messageText = strings.cleaningNeedsAxTitle
        alert.informativeText = strings.cleaningNeedsAxBody
        alert.addButton(withTitle: strings.permissionOpenSettings)
        alert.addButton(withTitle: strings.uninstallerCancel)
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            Permissions.shared.requestAccessibility()
            Permissions.shared.openAccessibilitySettings()
        }
    }
}
