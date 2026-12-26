// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import CoreGraphics
import SwiftUI

private struct SwitcherSourceContext {
    let itemID: String?
    let pid: pid_t
    let windowID: CGWindowID?
    let windowOwnerPID: pid_t?
    let isFullscreen: Bool
    /// Window server bounds of the source window; `.zero` for an app-only entry.
    let frame: CGRect

    init(_ item: SwitcherItem) {
        itemID = item.id
        pid = item.pid
        windowID = item.windowID
        windowOwnerPID = item.windowOwnerPID
        isFullscreen = item.isFullscreen
        frame = item.frame
    }
}

/// The window switcher: a global event tap takes over the configured shortcut,
/// and while its modifiers are held a non-activating panel cycles through real
/// windows. Releasing commits, middle-clicking a card or pressing W closes the
/// highlighted window, and Q quits its app. When the optional pin-search
/// preference is enabled, S pins the search field open (so typing no longer
/// needs the modifier held). Esc and a click outside cancel. The panel joins
/// every Space and fullscreen app, so the switcher is available wherever the
/// user is.
final class AppSwitcher: ObservableObject {
    static let shared = AppSwitcher()

    @Published private(set) var windows: [SwitcherItem] = []
    @Published private(set) var previews: [CGWindowID: CGImage] = [:]
    @Published private(set) var selectedIndex = 0 {
        didSet {
            guard oldValue != selectedIndex else { return }
            cancelLetterConfirmation()
            updateIconRowLayoutForCurrentSelection()
            revealSelectedIconInVisibleRow()
            if sessionActive, simpleModeEnabled, !usesWindowRow {
                resizePanel(animated: !UserDefaults.standard.bool(forKey: DefaultsKey.switcherInstantSelection))
            }
        }
    }
    @Published private(set) var grid = SwitcherGrid.empty
    @Published private(set) var iconRowLayout = SwitcherIconRowLayout.empty
    /// First icon currently shown in an overflow row. The row steps this
    /// index by one when the pointer parks on the last visible icon.
    @Published private(set) var iconRowFirstVisibleIndex = 0
    @Published private(set) var searchQuery = ""
    /// True once S pinned the search field open. While set, releasing the
    /// session's modifier no longer commits — search text can then be typed
    /// with no modifier held, so a letter never comes out as the modifier's
    /// special character (⌥ on its own types symbols on layouts like US,
    /// e.g. ⌥S types "ß").
    @Published private(set) var isSearchPinned = false
    @Published private(set) var totalWindowCount = 0

    /// Single source of truth for "a session is open": the stored value lives
    /// under `routeLock` because the tap thread routes every keystroke by it.
    /// Written only on the main thread.
    private var sessionActive: Bool {
        get { routeLock.withLock { routeSessionActive } }
        set { routeLock.withLock { routeSessionActive = newValue } }
    }

    /// Other keyboard filters must yield during enumeration as well as an
    /// open session. Read the generation with the ownership flag so a pending
    /// confirmation cannot survive a switcher session that has already ended.
    var keyboardInputOwnership: (isOwned: Bool, generation: UInt64) {
        routeLock.withLock {
            (!routeCapturing && !routeTapRecoveryPending && (routeHasInteractiveSession
                || (routeCanStartSession && (routePendingSessionStart != nil || secureInputReplays.hasPending))),
             sessionStartGeneration)
        }
    }

    var scrollNavigationActive: Bool {
        routeLock.withLock { routeHasInteractiveSession && !routeCapturing && !routeTapRecoveryPending }
    }

    private var panel: NSPanel?
    private var sessionItems: [SwitcherItem] = []
    // A process can exit and its PID be reused before the first Q or W.
    private var sessionCloseTargets: [String: SwitcherCloseTarget] = [:]
    private var sessionWindowServerSnapshot: SwitcherWindowServerSnapshot?

    /// Keep the first main-thread sample through inventory callbacks and activation.
    private struct SessionOrigin {
        struct AnnouncedWindows {
            let spaceRevision: Int
            var waiting = true
            var focusedWindowID: CGWindowID?
        }
        let generation: UInt64
        let pid: pid_t
        let regularBundleIdentifier: String?
        let displayScope: WindowEnumerator.DisplayScope?
        var readingFrontApp = false
        var announcedWindows: AnnouncedWindows?
        var groupedSource: SwitcherWindowInventory.GroupedSource?
        var removals: Set<SwitcherWindowInventory.Removal> = []
        var environmentStillCurrent: (() -> Bool)?
    }
    private let frontAppReadQueue = DispatchQueue(label: "com.vorssaint.switcher.front-app", qos: .userInitiated)
    private var sessionOrigin: SessionOrigin?

    // The tap lives on a dedicated thread: an active keyDown tap makes the
    // window server hold every keystroke in the login session until this
    // process answers, so the callback must never queue behind main-thread
    // work. On the main run loop, any stall here delayed keys system-wide
    // and then released them in a burst (issue #275). Same lifecycle shape
    // as the keyboard debounce tap.
    private let lifecycleLock = NSLock()
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var shouldStopTapThread = false
    private var pendingStartAfterStop = false
    private var tapLifecycleGeneration: UInt = 0
    /// Alive only while the Switcher's tap needs layout labels off main.
    private var keyboardLayoutObserver: NSObjectProtocol?
    /// Registered only while the switcher takes macOS's keys over.
    private lazy var secureInputWatch = SecureInputWatch { [weak self] enabled in
        self?.secureInputChanged(enabled)
    }
    private var wakeObserver: NSObjectProtocol?
    private var wakeRetry: DispatchWorkItem?
    private var secureInputHotKeys: [UInt32: (ref: EventHotKeyRef, shortcut: GlobalShortcut)] = [:] {
        didSet {
            if coversSecureInput == secureInputHotKeys.isEmpty {
                coversSecureInput = !secureInputHotKeys.isEmpty
            }
        }
    }
    @Published private(set) var coversSecureInput = false
    private var secureInputHotKeyHandler: EventHandlerRef?
    private static let secureInputHotKeySignature: OSType = 0x5655_5357
    private static let secureInputActionHotKeySignature: OSType = 0x5655_5341
    private var secureInputActionHotKeys: [GlobalShortcut: EventHotKeyRef] = [:]
    private var secureInputGuardedModifiers: Set<GlobalShortcutModifiers> = []
    private var secureInputRegistrationFailed = false
    private lazy var exclusiveFullscreenWatch = SwitcherExclusiveFullscreenWatch { [weak self] in
        self?.setYieldsToExclusiveFullscreen($0)
    }
    private var yieldsToExclusiveFullscreen = false

    /// The little state the tap thread needs to route an event without
    /// touching the main thread; mutated only under `routeLock`.
    private let routeLock = NSLock()
    private var routeSessionActive = false
    private var routeTapRecoveryPending = false
    private var routeShortcut = GlobalShortcut.switcherDefault
    private var routeWindowShortcut = GlobalShortcut.switcherWindowDefault
    private var routeAllWindowsShortcut: GlobalShortcut?
    private var routeCapturing = false
    private var routeCanStartSession = false
    private var routeYieldsToExclusiveFullscreen = false
    // A released window gesture stays owned until its activation hands off to the next press.
    private var routeQuickWindowCommit: UInt64?
    private var routeHasInteractiveSession: Bool { routeSessionActive && routeQuickWindowCommit == nil }
    private var routePendingStarts: [SwitcherPendingSessionStart] = []
    private var routePendingSessionStart: SwitcherPendingSessionStart? { routePendingStarts.first }
    private var sessionStartGeneration: UInt64 = 0
    /// The start or session the current trackpad swipe opened. Main thread only.
    private var swipeGeneration: UInt64?
    private var secureInputReplays = SwitcherSecureInputReplayState()

    private let windowInventory = SwitcherWindowInventory()
    private var pendingShow: DispatchWorkItem?
    /// True once the user moved the selection themselves.
    private var userNavigated = false
    /// Mouse position when the panel appeared; hover is inert until it moves.
    private var hoverAnchor: NSPoint?
    /// The placement screen's visible frame from the last layout pass, so
    /// browsing never asks the window server for the pointer's screen again.
    private var sessionPlacementVisibleFrame: CGRect?
    /// The card currently under the pointer. Kept separate from selection so
    /// a middle click on panel chrome can never close an unrelated window.
    private var hoveredWindowIndex: Int?
    private var scrollNavigation = SwitcherScrollNavigation()
    /// A protected Q or W waiting for its second press. Tied to the item that
    /// was selected when it started, so moving on never confirms by surprise.
    private struct PendingLetterConfirmation {
        let action: SwitcherLetterAction
        let target: SwitcherCloseTarget
        let expiry: DispatchWorkItem
    }
    private var pendingLetterConfirmation: PendingLetterConfirmation?
    // Paired on the tap thread, including when a claimed close outlasts the gate.
    private var swallowingMiddleMouseUp = false
    /// Fires while the pointer stays on the last visible overflow icon.
    private var iconRowEdgeHoverWork: DispatchWorkItem?
    private var iconRowEdgeHoverIndex: Int?
    private var previewCaptureTask: Task<Void, Never>?
    private var pendingPreviewUpdates: [CGWindowID: CGImage] = [:]
    private var previewBatchWorkItem: DispatchWorkItem?

    /// The on-screen window when the current session opened — becomes the
    /// second-most-recent window on commit, so a flick toggles straight back.
    /// Cleared if that window is closed during the session: a window the user
    /// just got rid of is not somewhere to send them back to.
    private var sessionStartWindowID: CGWindowID?
    private var sessionSourceContext: SwitcherSourceContext?
    private(set) var sessionShortcut: GlobalShortcut?
    @Published private(set) var sessionScope: SwitcherSessionScope = .allApps
    private var shiftBackNavigationHeld = false
    /// Pressing Shift mid-session already steps back once, so the Tab landing
    /// in that same physical chord must not step again — but later Tabs during
    /// the same Shift hold must keep walking the list (issue #784). The chord
    /// is recognized by time: anything after this deadline is a deliberate
    /// separate press.
    private var shiftBackChordDeadline: TimeInterval = 0

    /// Windows already asked to close, still listed until they are really
    /// gone. Releasing the shortcut skips them, so they are never raised on
    /// the way out.
    private var closingItemIDs: Set<String> = []
    private var commitPendingForClose = false
    /// Live only while a session is open; see `startObservingTermination`.
    private var terminationObserver: NSObjectProtocol?
    /// Apps already asked to quit this session, so a repeated Q is ignored
    /// while a window closing through W is not.
    private var quittingPIDs: Set<pid_t> = []

    // Virtual key codes handled during a session.
    private enum KeyCode {
        static let tab: Int64 = 48
        static let delete: Int64 = 51
        static let escape: Int64 = 53
        static let enter: Int64 = 36
        static let leftArrow: Int64 = 123
        static let rightArrow: Int64 = 124
        static let downArrow: Int64 = 125
        static let upArrow: Int64 = 126
    }

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
        windowInventory.onReady = { [weak self] items in
            guard let self else { return }
            if let generation = self.routeLock.withLock({ self.routePendingSessionStart?.generation }) {
                self.beginPendingSession(generation: generation)
            } else {
                self.updateSessionTitles(from: items)
            }
        }
    }

    private var isTapLive: Bool {
        lifecycleLock.withLock {
            guard let tap else { return false }
            return CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap)
        }
    }

    private var tapIsWanted: Bool {
        SessionActivitySupport.tapShouldRun(
            featureWanted: AppFeature.switcher.isAvailable
                && UserDefaults.standard.bool(forKey: DefaultsKey.switcherEnabled),
            accessibilityGranted: AXIsProcessTrusted(),
            sessionIsActive: SessionActivity.shared.isActive)
    }

    /// Applies the persisted preference; safe to call repeatedly.
    func syncWithPreferences() {
        // The trackpad swipe is recognized by the middle click's contact reader.
        defer { MiddleClickService.shared.syncWithPreferences() }
        secureInputRegistrationFailed = false
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.switcherShortcut,
                                            fallback: .switcherDefault)
        let windowShortcut = GlobalShortcut.saved(for: DefaultsKey.switcherWindowShortcut,
                                                  fallback: .switcherWindowDefault)
        let allWindowsShortcut = Self.allWindowsShortcut
        routeLock.withLock {
            routeShortcut = shortcut
            routeWindowShortcut = windowShortcut
            routeAllWindowsShortcut = allWindowsShortcut
        }
        let canStartSession = tapIsWanted
        routeLock.withLock { routeCanStartSession = canStartSession }
        if canStartSession {
            windowInventory.start()
            startObservingKeyboardLayout()
            startObservingWake()
            installTap()
            // A live tap can pick up a shortcut change without rebuilding;
            // apply here so the native hotkeys follow immediately.
            if !UserDefaults.standard.bool(forKey: DefaultsKey.switcherTakeOverSystemShortcuts) {
                secureInputWatch.stop()
                stopObservingExclusiveFullscreen()
                restoreNativeHotkeys()
            } else {
                secureInputWatch.start()
                exclusiveFullscreenWatch.start()
                applyNativeHotkeySuppressionIfTapLive()
            }
            // Build the panel and its SwiftUI tree now: the first hosting-view
            // render costs hundreds of milliseconds, far too slow to pay on
            // the first ⌘Tab.
            let panel = ensurePanel()
            panel.contentViewController?.view.layoutSubtreeIfNeeded()
            if !capturesPreviews {
                cancelSessionPreviews()
                WindowPreviewProvider.shared.stopWarming()
            } else {
                WindowPreviewProvider.shared.startWarming()
            }
        } else {
            windowInventory.stop()
            secureInputWatch.stop()
            stopObservingExclusiveFullscreen()
            restoreNativeHotkeys()
            stopObservingKeyboardLayout()
            stopObservingWake()
            removeTap()
            WindowPreviewProvider.shared.stopWarming()
        }
    }

    /// Force-stops the tap regardless of the preference. Used before the app
    /// resets its own permissions, so a revoked Accessibility grant can never
    /// leave a live tap behind.
    func suspend() {
        routeLock.withLock { routeCanStartSession = false }
        windowInventory.stop()
        secureInputWatch.stop()
        stopObservingExclusiveFullscreen()
        restoreNativeHotkeys()
        stopObservingWake()
        removeTap()
    }

    /// While a shortcut field is listening, every key has to reach it, even
    /// the switcher's own combination. This is a flag the routing reads, not a
    /// teardown: tearing the tap down and rebuilding it per recording would
    /// churn the window server's keyboard path for no reason (issue #275).
    /// Main thread only, like every other write to the routing state.
    func setCapturingShortcut(_ capturing: Bool) {
        if capturing, sessionActive {
            cancelSession()
        }
        routeLock.withLock {
            routeCapturing = capturing
            if capturing {
                routePendingStarts.removeAll()
            }
        }
        if capturing { unregisterSecureInputHotKeys() }
        applyNativeHotkeySuppressionIfTapLive()
    }

    // MARK: - Exclusive full screen

    private func stopObservingExclusiveFullscreen() {
        exclusiveFullscreenWatch.stop()
        setYieldsToExclusiveFullscreen(false)
    }

    private func setYieldsToExclusiveFullscreen(_ yields: Bool) {
        guard yields != yieldsToExclusiveFullscreen else { return }
        yieldsToExclusiveFullscreen = yields
        routeLock.withLock {
            routeYieldsToExclusiveFullscreen = yields
            if yields {
                routePendingStarts.removeAll()
                secureInputReplays.invalidate()
            }
        }
        if yields {
            if sessionActive { cancelSession() }
            // A disabled tap can still own Dock hotkeys from before its timeout.
            restoreNativeHotkeys()
        } else {
            applyNativeHotkeySuppressionIfTapLive()
        }
    }

    // MARK: - Event tap

    private func startObservingKeyboardLayout() {
        GlobalShortcut.refreshLayoutLabels()
        guard keyboardLayoutObserver == nil else { return }
        keyboardLayoutObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            GlobalShortcut.refreshLayoutLabels()
            // The guarded Q/W positions can change with the keyboard layout.
            guard let self, IsSecureEventInputEnabled(), self.keyboardInputOwnership.isOwned else { return }
            self.routeLock.withLock { self.routePendingStarts.removeAll() }
            self.invalidateSecureInputReplays()
            if self.sessionActive { self.cancelSession() }
            self.unregisterSecureInputActionHotKeys()
        }
    }

    private func stopObservingKeyboardLayout() {
        if let keyboardLayoutObserver {
            DistributedNotificationCenter.default().removeObserver(keyboardLayoutObserver)
        }
        keyboardLayoutObserver = nil
    }

    private func startObservingWake() {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in self?.recoverTapAfterWake() }
    }

    private func stopObservingWake() {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        wakeObserver = nil
        wakeRetry?.cancel()
        wakeRetry = nil
    }

    private func recoverTapAfterWake() {
        reconcileTakeover()
        wakeRetry?.cancel()
        // Input services and Dock hotkeys can settle after the workspace wake
        // itself. Recheck once so neither half of the takeover stays stale.
        let retry = DispatchWorkItem { [weak self] in self?.reconcileTakeover() }
        wakeRetry = retry
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: retry)
    }

    private func reconcileTakeover() {
        guard tapIsWanted else {
            restoreNativeHotkeys()
            return
        }
        if !isTapLive {
            restoreNativeHotkeys()
            removeTap()
            installTap()
        } else {
            applyNativeHotkeySuppressionIfTapLive()
        }
    }

    private func installTap() {
        // Thread creation and the tapThread assignment share one critical
        // section with the decision, so a concurrent stop can never observe
        // a committed start without its thread.
        let thread = lifecycleLock.withLock { () -> Thread? in
            if tapThread != nil {
                if shouldStopTapThread { pendingStartAfterStop = true }
                return nil
            }
            shouldStopTapThread = false
            pendingStartAfterStop = false
            tapLifecycleGeneration &+= 1
            let thread = Thread { [weak self] in
                self?.runEventTap()
            }
            thread.name = "Vorssaint Switcher"
            thread.qualityOfService = .userInteractive
            tapThread = thread
            return thread
        }
        thread?.start()
    }

    private func removeTap() {
        if sessionActive { cancelSession() }
        routeLock.withLock {
            swallowingMiddleMouseUp = false
            routePendingStarts.removeAll()
        }
        invalidateSecureInputReplays()
        unregisterSecureInputActionHotKeys()
        let snapshot = lifecycleLock.withLock {
            () -> (runLoop: CFRunLoop?, tap: CFMachPort?, threadExists: Bool) in
            shouldStopTapThread = true
            pendingStartAfterStop = false
            tapLifecycleGeneration &+= 1
            return (tapRunLoop, tap, tapThread != nil)
        }
        if let tap = snapshot.tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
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
    }

    private func runEventTap() {
        autoreleasepool {
            let runLoop = CFRunLoopGetCurrent()
            lifecycleLock.withLock { tapRunLoop = runLoop }

            let shouldStopBeforeCreatingTap = lifecycleLock.withLock { shouldStopTapThread }
            guard !shouldStopBeforeCreatingTap else {
                finishEventTapThread()
                return
            }

            let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
                | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
                | CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
                | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
                | CGEventMask(1 << CGEventType.otherMouseDown.rawValue)
                | CGEventMask(1 << CGEventType.otherMouseUp.rawValue)
                | CGEventMask(1 << CGEventType.scrollWheel.rawValue)
            guard let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let switcher = Unmanaged<AppSwitcher>.fromOpaque(userInfo).takeUnretainedValue()
                    return switcher.route(type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                finishEventTapThread(creationFailed: true)
                return
            }

            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            routeLock.withLock { routeTapRecoveryPending = false }
            lifecycleLock.withLock {
                self.tap = tap
                runLoopSource = source
            }
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)

            let shouldStop = lifecycleLock.withLock { shouldStopTapThread }
            if shouldStop {
                CGEvent.tapEnable(tap: tap, enable: false)
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.applyNativeHotkeySuppressionIfTapLive()
                }
                CFRunLoopRun()
            }

            CGEvent.tapEnable(tap: tap, enable: false)
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
            CFMachPortInvalidate(tap)
            finishEventTapThread()
        }
    }

    /// Dock's ⌘Tab handler is a symbolic hotkey, not an event the session tap
    /// can swallow. Switch those hotkeys off only while this tap is actually
    /// installed, so a missing Accessibility grant never kills both switchers,
    /// and only while it can hear the keyboard, so Secure Event Input never
    /// does either.
    private func applyNativeHotkeySuppression() {
        let (apps, windows, allWindows, capturing) = routeLock.withLock {
            (routeShortcut, routeWindowShortcut, routeAllWindowsShortcut, routeCapturing)
        }
        let takeOver = UserDefaults.standard.bool(
            forKey: DefaultsKey.switcherTakeOverSystemShortcuts)
        SystemShortcutTakeover.setWanted(
            SwitcherSupport.nativeHotkeyIDs(
                takeOverSystemShortcuts: takeOver,
                // Recording uses the focused AppKit field, even under secure
                // input. Keep native keys out of its way while Carbon yields.
                secureInputEnabled: IsSecureEventInputEnabled() && secureInputHotKeys.isEmpty && !capturing,
                exclusiveFullscreen: yieldsToExclusiveFullscreen,
                appsShortcut: apps,
                windowShortcut: windows,
                allWindowsShortcut: allWindows,
                liveEntries: SymbolicHotKeys.entries(for: SwitcherNativeSymbolicHotKey.ids) ?? []),
            for: SystemShortcutTakeover.switcherSource)
    }

    /// What the switcher will ask to keep switched off once it is running,
    /// read from preferences alone so launch recovery can hold those ids
    /// instead of flipping them on and back off while the tap comes up. If
    /// the tap then never starts, `syncWithPreferences` gives them back.
    static func launchTakeoverIDs() -> Set<Int32> {
        // The same gate as the tap's: without Accessibility or an active
        // session the switcher hands its keys back moments later, so launch
        // must not hold them either or the keys flip off and on.
        guard SessionActivitySupport.tapShouldRun(
                  featureWanted: AppFeature.switcher.isAvailable
                      && UserDefaults.standard.bool(forKey: DefaultsKey.switcherEnabled),
                  accessibilityGranted: AXIsProcessTrusted(),
                  sessionIsActive: SessionActivity.shared.isActive),
              UserDefaults.standard.bool(forKey: DefaultsKey.switcherTakeOverSystemShortcuts)
        else { return [] }
        return SwitcherSupport.nativeHotkeyIDs(
            takeOverSystemShortcuts: true,
            secureInputEnabled: IsSecureEventInputEnabled(),
            appsShortcut: GlobalShortcut.saved(for: DefaultsKey.switcherShortcut,
                                               fallback: .switcherDefault),
            windowShortcut: GlobalShortcut.saved(for: DefaultsKey.switcherWindowShortcut,
                                                 fallback: .switcherWindowDefault),
            allWindowsShortcut: allWindowsShortcut,
            liveEntries: SymbolicHotKeys.entries(for: SwitcherNativeSymbolicHotKey.ids) ?? [])
    }

    private static var allWindowsShortcut: GlobalShortcut? {
        guard UserDefaults.standard.bool(forKey: DefaultsKey.switcherAllWindowsShortcutEnabled) else { return nil }
        return GlobalShortcut.saved(for: DefaultsKey.switcherAllWindowsShortcut,
                                     fallback: .switcherAllWindowsDefault)
    }

    private func applyNativeHotkeySuppressionIfTapLive() {
        let canStart = routeLock.withLock { routeCanStartSession }
        guard isTapLive, canStart else { return }
        updateSecureInputHotKeys()
        applyNativeHotkeySuppression()
    }

    private func restoreNativeHotkeys() {
        if IsSecureEventInputEnabled() {
            routeLock.withLock { routePendingStarts.removeAll() }
            if sessionActive { cancelSession() }
        }
        unregisterSecureInputHotKeys()
        SystemShortcutTakeover.setWanted([], for: SystemShortcutTakeover.switcherSource)
    }

    /// Secure Event Input stops every key press from reaching the tap, though
    /// modifier changes still arrive. Carbon hotkeys stand in for the shortcut
    /// keys while it lasts; if they cannot register, macOS gets its keys back
    /// instead. A session already open is dropped either way.
    private func secureInputChanged(_ enabled: Bool) {
        secureInputRegistrationFailed = false
        guard enabled else {
            applyNativeHotkeySuppressionIfTapLive()
            return
        }
        routeLock.withLock {
            routePendingStarts.removeAll()
        }
        if sessionActive { cancelSession() }
        else { releaseSecureInputActionsIfIdle() }
        applyNativeHotkeySuppressionIfTapLive()
        if secureInputHotKeys.isEmpty, !routeLock.withLock({ routeCapturing }) { restoreNativeHotkeys() }
    }

    private func updateSecureInputHotKeys() {
        let (canStart, capturing) = routeLock.withLock { (routeCanStartSession, routeCapturing) }
        let wanted = SwitcherSupport.secureInputHotKeysWanted(
            canStartSession: canStart, capturingShortcut: capturing,
            takeOverSystemShortcuts: UserDefaults.standard.bool(forKey: DefaultsKey.switcherTakeOverSystemShortcuts),
            secureInputEnabled: IsSecureEventInputEnabled(),
            registrationFailed: secureInputRegistrationFailed)
        // No Carbon stand-in either while a game owns the display: macOS's
        // switcher answers ⌘Tab there, as it does without any stand-in.
        guard wanted, !yieldsToExclusiveFullscreen else {
            unregisterSecureInputHotKeys()
            return
        }
        let (apps, windows, allWindows) = routeLock.withLock {
            (routeShortcut, routeWindowShortcut, routeAllWindowsShortcut)
        }
        let shortcuts = SwitcherSupport.secureInputHotKeyShortcuts(appsShortcut: apps,
                                                                   windowShortcut: windows,
                                                                   allWindowsShortcut: allWindows)
        if !secureInputHotKeys.isEmpty,
           Set(secureInputHotKeys.values.map(\.shortcut)) == Set(shortcuts) { return }
        if !secureInputHotKeys.isEmpty {
            routeLock.withLock { routePendingStarts.removeAll() }
            if sessionActive { cancelSession() }
        }
        unregisterSecureInputHotKeys()
        guard installSecureInputHotKeyHandler(),
              let registrations = registerSecureInputHotKeys(shortcuts, signature: Self.secureInputHotKeySignature)
        else { return }
        secureInputHotKeys = registrations
    }

    private func unregisterSecureInputHotKeys() {
        invalidateSecureInputReplays()
        unregisterSecureInputActionHotKeys()
        for (ref, _) in secureInputHotKeys.values {
            UnregisterEventHotKey(ref)
        }
        secureInputHotKeys.removeAll()
    }

    private func registerSecureInputHotKeys(_ shortcuts: [GlobalShortcut], signature: OSType,
                                            firstIdentifier: UInt32 = 1)
        -> [UInt32: (ref: EventHotKeyRef, shortcut: GlobalShortcut)]? {
        SwitcherSupport.registerSecureInputHotKeys(shortcuts, register: { shortcut, identifier in
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: signature, id: firstIdentifier + identifier - 1)
            guard RegisterEventHotKey(shortcut.carbonKeyCode, shortcut.carbonModifiers, id,
                                      GetEventDispatcherTarget(), 0, &ref) == noErr else { return nil }
            return ref
        }, unregister: { _ = UnregisterEventHotKey($0) })
    }

    /// Q/W remain unavailable under secure input, but must never fall through
    /// to the password app while a different app is selected in our panel.
    private func guardSecureInputActions(for shortcut: GlobalShortcut) -> Bool {
        guard IsSecureEventInputEnabled() else { return true }
        if secureInputGuardedModifiers.contains(shortcut.modifiers) { return true }
        // A queued trigger can replace an opening after its modifier is
        // released. Keep both chords protected until all ownership ends.
        let registered = Set(secureInputActionHotKeys.keys)
            .union(secureInputHotKeys.values.map(\.shortcut))
        let shortcuts = SwitcherSupport.secureInputActionShortcuts(for: shortcut, excluding: registered)
        guard !secureInputHotKeys.isEmpty,
              let registrations = registerSecureInputHotKeys(shortcuts, signature: Self.secureInputActionHotKeySignature,
                                                              firstIdentifier: UInt32(secureInputActionHotKeys.count + 1))
        else {
            secureInputRegistrationFailed = true
            restoreNativeHotkeys()
            return false
        }
        for registration in registrations.values {
            secureInputActionHotKeys[registration.shortcut] = registration.ref
        }
        secureInputGuardedModifiers.insert(shortcut.modifiers)
        return true
    }

    private func unregisterSecureInputActionHotKeys() {
        for ref in secureInputActionHotKeys.values { UnregisterEventHotKey(ref) }
        secureInputActionHotKeys.removeAll()
        secureInputGuardedModifiers.removeAll()
    }

    private func releaseSecureInputActionsIfIdle() {
        guard !routeLock.withLock({ routeSessionActive || routePendingSessionStart != nil || secureInputReplays.hasPending })
        else { return }
        if sessionOrigin != nil {
            sessionOrigin = nil
            windowInventory.onRemoval = nil
        }
        unregisterSecureInputActionHotKeys()
    }

    private func invalidateSecureInputReplays() {
        routeLock.withLock { secureInputReplays.invalidate() }
    }

    private func installSecureInputHotKeyHandler() -> Bool {
        guard secureInputHotKeyHandler == nil else { return true }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetEventDispatcherTarget(), { _, event, userData -> OSStatus in
            guard let userData, let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            if id.signature == AppSwitcher.secureInputActionHotKeySignature { return noErr }
            guard id.signature == AppSwitcher.secureInputHotKeySignature else {
                return OSStatus(eventNotHandledErr)
            }
            Unmanaged<AppSwitcher>.fromOpaque(userData).takeUnretainedValue()
                .routeSecureInputHotKey(id: id.id)
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &secureInputHotKeyHandler)
        return status == noErr && secureInputHotKeyHandler != nil
    }

    private func routeSecureInputHotKey(id: UInt32) {
        guard let shortcut = secureInputHotKeys[id]?.shortcut,
              IsSecureEventInputEnabled(),
              let runLoop = lifecycleLock.withLock({ shouldStopTapThread ? nil : tapRunLoop }),
              let event = CGEvent(keyboardEventSource: nil,
                                  virtualKey: CGKeyCode(shortcut.keyCode),
                                  keyDown: true)
        else { return }
        event.flags = shortcut.syntheticEventFlags
        // Claim ownership and guard Q/W on this callback, before the tap or
        // enumeration can be delayed. A click can cancel this queued start.
        guard let accepted = routeLock.withLock({ () -> (generation: UInt64, shortcut: GlobalShortcut,
                                                        requestedShortcut: GlobalShortcut)? in
            guard routeCanStartSession, !routeCapturing, !routeYieldsToExclusiveFullscreen, !routeTapRecoveryPending,
                  let match = SwitcherSupport.shortcutMatch(event: event, appsShortcut: routeShortcut,
                                                             windowShortcut: routeWindowShortcut,
                                                             allWindowsShortcut: routeAllWindowsShortcut)
            else { return nil }
            let owner = sessionShortcut ?? routePendingSessionStart?.shortcut ?? secureInputReplays.shortcut ?? match.shortcut
            return (secureInputReplays.enqueue(shortcut: owner), owner, match.shortcut)
        }) else { return }
        let generation = accepted.generation
        guard guardSecureInputActions(for: accepted.shortcut),
              guardSecureInputActions(for: accepted.requestedShortcut),
              routeLock.withLock({ secureInputReplays.contains(generation) })
        else {
            releaseSecureInputActionsIfIdle()
            return
        }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { [weak self] in
            guard let self else { return }
            defer {
                self.routeLock.withLock { self.secureInputReplays.finish(generation) }
                DispatchQueue.main.async { [weak self] in self?.releaseSecureInputActionsIfIdle() }
            }
            guard IsSecureEventInputEnabled(),
                  self.routeLock.withLock({ self.secureInputReplays.contains(generation) }) else { return }
            _ = self.route(type: .keyDown, event: event, secureInputReplay: true)
        }
        CFRunLoopWakeUp(runLoop)
    }

    private func finishEventTapThread(creationFailed: Bool = false) {
        let completion = lifecycleLock.withLock { () -> (shouldRestart: Bool, generation: UInt) in
            let shouldRestart = pendingStartAfterStop
            tap = nil
            runLoopSource = nil
            tapRunLoop = nil
            tapThread = nil
            shouldStopTapThread = false
            pendingStartAfterStop = false
            return (shouldRestart, tapLifecycleGeneration)
        }
        guard creationFailed || completion.shouldRestart else { return }
        DispatchQueue.main.async { [weak self] in
            // A suspension or a new install supersedes work left by this thread.
            guard let self, self.lifecycleLock.withLock({ self.tapLifecycleGeneration == completion.generation })
            else { return }
            if creationFailed { self.restoreNativeHotkeys() }
            if completion.shouldRestart, self.routeLock.withLock({ self.routeCanStartSession }), self.tapIsWanted {
                self.installTap()
            }
        }
    }

    /// Runs on the tap thread. The window server holds every keystroke in
    /// the login session until this returns, so the common case — no session
    /// open, key is not the shortcut — must stay pure math and never wait on
    /// the main thread. Only events the switcher may actually consume hop to
    /// the main thread, and those are rare by definition: one shortcut press,
    /// then the handful of keys typed while the panel is up. Even those wait
    /// for it only for a limited time (`verdictFromMain`).
    private func route(type: CGEventType, event: CGEvent, secureInputReplay: Bool = false) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            guard let currentTap = lifecycleLock.withLock({ shouldStopTapThread ? nil : tap }) else {
                return Unmanaged.passUnretained(event)
            }
            let needsRecovery = routeLock.withLock {
                swallowingMiddleMouseUp = false
                guard !routeTapRecoveryPending else { return false }
                routeTapRecoveryPending = true
                routePendingStarts.removeAll()
                secureInputReplays.invalidate()
                return true
            }
            guard needsRecovery else { return Unmanaged.passUnretained(event) }
            // Quartz has stopped filtering. Keep it that way until main can
            // discard the session that may have missed a click or key release.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.lifecycleLock.withLock({ !self.shouldStopTapThread && self.tap === currentTap })
                else { return }
                if self.sessionActive { self.cancelSession() }
                self.releaseSecureInputActionsIfIdle()
                if self.tapIsWanted, CFMachPortIsValid(currentTap) {
                    self.routeLock.withLock { self.routeTapRecoveryPending = false }
                    CGEvent.tapEnable(tap: currentTap, enable: true)
                    if self.isTapLive {
                        self.applyNativeHotkeySuppressionIfTapLive()
                        return
                    }
                }
                // Permission can return before the preference sync checks
                // again. Stop this tap so that sync can start a replacement.
                self.restoreNativeHotkeys()
                self.removeTap()
                self.syncWithPreferences()
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .otherMouseDown || type == .otherMouseUp {
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            if button == 2 {
                let paired = routeLock.withLock {
                    defer { swallowingMiddleMouseUp = false }
                    return SwitcherSupport.shouldSwallowMiddleMouseUp(
                        eventType: type, buttonNumber: button, swallowedMouseDown: swallowingMiddleMouseUp)
                }
                if paired { return nil }
            }
        }
        let (active, shortcut, windowShortcut, allWindowsShortcut, canStartSession, hasPendingStart, passThrough) = routeLock.withLock {
            (routeHasInteractiveSession, routeShortcut, routeWindowShortcut, routeAllWindowsShortcut, routeCanStartSession,
             routePendingSessionStart != nil, routeCapturing || routeYieldsToExclusiveFullscreen || routeTapRecoveryPending)
        }
        if passThrough { return Unmanaged.passUnretained(event) }
        if !active {
            guard canStartSession else { return Unmanaged.passUnretained(event) }
            if type == .flagsChanged {
                let stillInactive = routeLock.withLock { () -> Bool in
                    guard !routeHasInteractiveSession else { return false }
                    if let last = routePendingStarts.indices.last,
                       !routePendingStarts[last].shortcut.requiredModifiersHeld(in: event.flags) {
                        if routePendingStarts[last].cancelsReleasedReplay {
                            // The next typed key is invisible to the tap after modifier-up.
                            routePendingStarts.removeAll()
                            secureInputReplays.invalidate()
                            DispatchQueue.main.async { [weak self] in self?.releaseSecureInputActionsIfIdle() }
                            return true
                        }
                        // A quick flick still commits once enumeration finishes,
                        // but can never flash a panel after the key was released.
                        routePendingStarts[last].observeModifiers(event.flags)
                    }
                    return true
                }
                if stillInactive { return Unmanaged.passUnretained(event) }
                return verdictFromMain(type: type, event: event)
            }
            if type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown || type == .otherMouseUp {
                // A click discards a session that is still enumerating, so that
                // pointing at something else while it prepares does not open a
                // panel over it. On the Accessibility Keyboard the next Tab *is*
                // a click, and it arrives before the enumeration finishes: it
                // would cancel the opening it was meant to advance, and the step
                // it carried would be lost with it.
                //
                // Only asked when a start is actually pending, so the window
                // scan stays off the mouse-down path of everyone who is not
                // mid-open. Without the keyboard, only the process lookup runs.
                let startPending = routeLock.withLock {
                    !routeHasInteractiveSession && (routePendingSessionStart != nil || secureInputReplays.hasPending)
                }
                let clickPressedAKey = startPending && AssistiveKeyboard.ownsPoint(event.location)
                let stillInactive = routeLock.withLock { () -> Bool in
                    guard !routeHasInteractiveSession else { return false }
                    if !clickPressedAKey {
                        routePendingStarts.removeAll()
                        secureInputReplays.invalidate()
                    }
                    return true
                }
                if startPending, !clickPressedAKey {
                    DispatchQueue.main.async { [weak self] in self?.releaseSecureInputActionsIfIdle() }
                }
                if stillInactive { return Unmanaged.passUnretained(event) }
                return verdictFromMain(type: type, event: event)
            }
            guard type == .keyDown else { return Unmanaged.passUnretained(event) }
            let match = SwitcherSupport.shortcutMatch(event: event,
                                                       appsShortcut: shortcut,
                                                       windowShortcut: windowShortcut,
                                                       allWindowsShortcut: allWindowsShortcut)
            guard match != nil || hasPendingStart else {
                return Unmanaged.passUnretained(event)
            }
            let isEscape = hasPendingStart && event.getIntegerValueField(.keyboardEventKeycode) == KeyCode.escape
            guard let claim = claimPendingKey(match: match, isEscape: isEscape, secureInputReplay: secureInputReplay,
                                              eventTargetPID: event.getIntegerValueField(.eventTargetUnixProcessID)) else {
                return Unmanaged.passUnretained(event)
            }
            switch claim.decision {
            case .cancelAndSwallow:
                DispatchQueue.main.async { [weak self] in self?.releaseSecureInputActionsIfIdle() }
                return nil
            case .swallow:
                return nil
            case .handleActiveSession:
                break
            case .routeShortcut:
                if let generation = claim.generation {
                    // The active tap returns before main performs TCC or window enumeration.
                    DispatchQueue.main.async { [weak self] in
                        self?.beginPendingSession(generation: generation)
                    }
                }
                return nil
            }
        }

        return verdictFromMain(type: type, event: event)
    }

    /// Asks the main thread what becomes of an event the session may consume,
    /// and waits for the answer only as long as `MainThreadGate` allows.
    ///
    /// A claimed close still consumes its event if the action itself stalls.
    /// Track completion separately so both a missed event and a stalled action
    /// give up the session, while a normal pass-through keeps it open.
    private func verdictFromMain(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let generation = routeLock.withLock { sessionStartGeneration }
        let finished = DispatchSemaphore(value: 0)
        let consumed = MainThreadGate.mainQueue.runDeciding { pending, commit in
            guard pending() else { return }
            guard self.routeLock.withLock({ self.sessionStartGeneration == generation }) else { return }
            var claimed = false
            let verdict = self.handle(type: type, event: event) {
                guard self.routeLock.withLock({
                    self.routeHasInteractiveSession && self.sessionStartGeneration == generation
                        && !self.routeTapRecoveryPending && !self.routeCapturing && !self.routeYieldsToExclusiveFullscreen
                }) else { return false }
                guard !claimed else { return false }
                claimed = commit(true)
                return claimed
            }
            if claimed || commit(verdict == nil) { finished.signal() }
        }
        if finished.wait(timeout: .now()) == .timedOut,
           routeLock.withLock({ sessionStartGeneration == generation }) {
            _ = route(type: .tapDisabledByTimeout, event: event)
        }
        if consumed, type == .otherMouseDown, event.getIntegerValueField(.mouseEventButtonNumber) == 2 {
            routeLock.withLock { swallowingMiddleMouseUp = true }
        }
        return consumed ? nil : Unmanaged.passUnretained(event)
    }

    /// The window scan can hand the keyboard back while the tap is matching
    /// a shortcut. Check ownership under the same lock that claims the press.
    private func claimPendingKey(match: (shortcut: GlobalShortcut, scope: SwitcherSessionScope, reversed: Bool)?,
                                 isEscape: Bool = false,
                                 secureInputReplay: Bool,
                                 eventTargetPID: Int64 = 0) -> (decision: SwitcherPendingKeyDecision, generation: UInt64?)? {
        routeLock.withLock {
            guard routeCanStartSession, !routeCapturing, !routeYieldsToExclusiveFullscreen else { return nil }
            let decision = SwitcherSupport.pendingKeyDecision(
                sessionIsActive: routeHasInteractiveSession, hasPendingStart: routePendingSessionStart != nil,
                commitWhenReady: routePendingStarts.last?.commitWhenReady ?? false, matchesShortcut: match != nil,
                isEscape: isEscape)
            if decision == .cancelAndSwallow {
                if let target = routePendingSessionStart?.activatingWindow {
                    // The activation has already started. Return the original key only once the
                    // final destination has observed focus. Keep guarding later keys until then.
                    if !isEscape, routePendingStarts.count == 1, let id = target.windowID,
                       let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                       frontPID == target.pid || frontPID == target.windowOwnerPID,
                       eventTargetPID == 0 || eventTargetPID == Int64(frontPID) {
                        let focus = WindowUseTracker.shared.frontAppFocus(for: frontPID, appPID: target.pid)
                        if focus.windowID == id, focus.latest?.wasObserved == true { return nil }
                    }
                    routePendingStarts.removeSubrange(1...)
                    secureInputReplays.invalidate()
                    return (.swallow, nil)
                }
                routePendingStarts.removeAll()
                secureInputReplays.invalidate()
            }
            guard decision == .routeShortcut else { return (decision, nil) }
            guard let match else { return nil }
            if let last = routePendingStarts.indices.last, !routePendingStarts[last].commitWhenReady {
                if routePendingStarts[last].scope == match.scope {
                    let next = routePendingStarts[last].additionalNavigation + (match.reversed ? -1 : 1)
                    routePendingStarts[last].additionalNavigation = max(-64, min(64, next))
                }
                return (.swallow, nil)
            }
            sessionStartGeneration &+= 1
            let start = SwitcherPendingSessionStart(
                generation: sessionStartGeneration, shortcut: match.shortcut, scope: match.scope,
                reversed: match.reversed, isSecureInputReplay: secureInputReplay)
            if let previous = routePendingStarts.last, !previous.isSecureInputReplay, !secureInputReplay,
               usesIndividualWindows(previous.scope), usesIndividualWindows(match.scope) {
                // The previous modifier-up finished a gesture. Its commit supplies the next source.
                routePendingStarts.append(start)
                return (.routeShortcut, nil)
            }
            routePendingStarts = [start]
            return (.routeShortcut, start.generation)
        }
    }

    /// Main-thread side of the tap; reached only for events `route` decided
    /// the switcher may care about.
    private func handle(type: CGEventType, event: CGEvent, claim: () -> Bool = { true }) -> Unmanaged<CGEvent>? {
        // A hand-back on main can precede an active-session event dispatched by the tap.
        guard !yieldsToExclusiveFullscreen else { return Unmanaged.passUnretained(event) }
        // With Accessibility revoked the AX lookups behind a session would hang
        // and freeze input; pass events through and drop any session that was
        // open. Cached flag: a live TCC round-trip is too heavy per key.
        guard Permissions.shared.accessibility else {
            if sessionActive { cancelSession() }
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .scrollWheel:
            guard sessionActive else { return Unmanaged.passUnretained(event) }
            // Fingers moving for the swipe can reach macOS as a scroll too,
            // which would move the selection a second time.
            if swipeOwnsSession { return nil }
            // A remote screen's scroll comes already turned the controlling
            // computer's way, so Scroll Direction is for local wheels only.
            let direction = ScrollDirectionPreferences(defaults: .standard)
            let directionApplies = direction.isEnabled
                && ScrollWheelHIDStage.shared.passed(event)
                && !MouseAppExceptions.shared.excludesPointerTarget(
                    .scrollDirection, at: event.location,
                    sourceProcessID: event.getIntegerValueField(.eventSourceUnixProcessID))
            let delta = scrollNavigation.selectionDelta(for: event, direction: directionApplies ? direction : nil)
            if delta != 0 {
                // Moving the row must not select the card under a stationary pointer.
                hoverAnchor = NSEvent.mouseLocation
                hoveredWindowIndex = nil
                advanceSelection(by: delta, wrapping: false)
            }
            return nil
        case .keyDown:
            return handleKeyDown(event, claim: claim)
        case .flagsChanged:
            if sessionActive, !isSearchPinned {
                if let shortcut = sessionShortcut,
                   !shortcut.requiredModifiersHeld(in: event.flags) {
                    commitSession()
                } else if handleShiftBackNavigation(flags: event.flags) {
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            if type == .otherMouseDown,
               let panel,
               let hoveredWindowIndex,
               windows.indices.contains(hoveredWindowIndex),
               SwitcherSupport.isMiddleClickInsidePanel(
                   eventType: type,
                   buttonNumber: event.getIntegerValueField(.mouseEventButtonNumber),
                   panelIsVisible: panel.isVisible,
                   panelFrame: panel.frame,
                   location: NSEvent.mouseLocation,
                   itemIsHovered: true
               ) {
                self.hoveredWindowIndex = nil
                closeWindow(windows[hoveredWindowIndex], claim: claim)
                return nil
            }
            dismissForClickOutsidePanel(event)
            return Unmanaged.passUnretained(event)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func handleKeyDown(_ event: CGEvent, claim: () -> Bool) -> Unmanaged<CGEvent>? {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags

        // Initial presses are claimed directly on the tap thread and queued
        // asynchronously. Reaching main after that session ended is only a
        // race with teardown; the already-claimed key must stay swallowed.
        guard sessionActive else { return nil }

        let (appsShortcut, windowShortcut) = routeLock.withLock {
            (routeShortcut, routeWindowShortcut)
        }
        let shortcut = sessionShortcut ?? appsShortcut
        switch keyCode {
        case _ where keyCode == shortcut.keyCode && shortcut.matches(event: event, allowingExtraShift: true):
            if shortcut.shiftIsNavigationModifier, flags.contains(.maskShift), consumesShiftBackChordTab() {
                break
            }
            let delta = shortcut.shiftIsNavigationModifier && flags.contains(.maskShift) ? -1 : 1
            // Holding the key stops at the list's end instead of wrapping, like
            // the system switcher; a fresh press wraps around (issue #187).
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            advanceSelection(by: delta, wrapping: !isRepeat)
        case _ where sessionScope != .allApps
            && keyCode == appsShortcut.keyCode
            && appsShortcut.matches(event: event,
                                    allowingExtraShift: true,
                                    tolerating: shortcut.modifiers):
            // A window-scoped session keeps its list when the Apps shortcut is
            // pressed with overlapping modifiers instead of changing scope.
            if appsShortcut.shiftIsNavigationModifier, flags.contains(.maskShift), consumesShiftBackChordTab() {
                break
            }
            let delta = appsShortcut.shiftIsNavigationModifier && flags.contains(.maskShift) ? -1 : 1
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            advanceSelection(by: delta, wrapping: !isRepeat)
        case _ where searchQuery.isEmpty
            && (windowShortcut.matches(event: event, allowingExtraShift: true,
                                       tolerating: shortcut.modifiers)
                || windowShortcut.matchesByCharacter(event: event,
                                                     tolerating: shortcut.modifiers)):
            // Jumps between the selected app's windows. In the icon row mode
            // that is the grouped app; in the plain grid it hops across the
            // same app's thumbnails, so the key works in both looks. The
            // session shortcut's modifiers are necessarily held while the
            // panel is up, so they never disqualify the window key (a window
            // shortcut like ⌥Tab works during a ⌘Tab session). Matching by
            // character too keeps the default ⌘` on the key that actually
            // types ` on ABNT2, German and other non-US layouts (#187). Shift
            // only means "backward" on a positional match: on a character
            // match it may be part of typing the character itself.
            let positional = windowShortcut.matches(event: event, allowingExtraShift: true,
                                                    tolerating: shortcut.modifiers)
            let delta = SwitcherSupport.windowNavigationDelta(
                positionalMatch: positional,
                shiftIsNavigationModifier: windowShortcut.shiftIsNavigationModifier,
                shiftHeld: flags.contains(.maskShift)
            )
            if sessionScope == .frontmostApp {
                let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                advanceSelection(by: delta, wrapping: !isRepeat)
            } else {
                advanceWindowInSelectedApp(by: delta)
            }
        case KeyCode.rightArrow:
            advanceSelection(by: 1)
        case KeyCode.leftArrow:
            advanceSelection(by: -1)
        case KeyCode.downArrow:
            moveSelection(by: grid.columns)
        case KeyCode.upArrow:
            moveSelection(by: -grid.columns)
        case KeyCode.delete:
            removeLastSearchCharacter()
        case KeyCode.escape:
            cancelSession()
        case KeyCode.enter:
            commitSession()
        default:
            let text = printableSearchText(from: event)
            // The first letter typed is a command: W closes the highlighted
            // window, Q quits its app, S pins the search field open so typing
            // no longer needs the session's modifier held. Once a search is
            // under way (or already pinned) every key belongs to the query,
            // so all three letters can still be typed.
            if searchQuery.isEmpty, !isSearchPinned,
               let action = SwitcherSupport.letterAction(typedCharacter: text, keyCode: keyCode, pinSearchEnabled: searchPinEnabled) {
                // One window per press: holding the key down must never walk
                // through the list closing or quitting everything on the way.
                if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                    switch action {
                    case .closeWindow, .quitApp: runProtectedLetterAction(action, claim: claim)
                    case .pinSearch: pinSearch()
                    }
                }
            } else if let text {
                appendSearchText(text)
            }
            // Swallow stray keys so they never leak into the focused app.
        }
        return nil
    }

    // MARK: - Session lifecycle

    /// The tap returns before main adopts the remembered list. A modifier
    /// released during that handoff commits the selection without showing UI.
    private func beginPendingSession(generation: UInt64) {
        guard routeLock.withLock({
            routeQuickWindowCommit != generation && SwitcherSupport.isCurrentSessionStart(
                generation: generation,
                pendingGeneration: routePendingSessionStart?.generation
            )
        }) else {
            return
        }
        guard Permissions.shared.accessibility,
              AXIsProcessTrusted(),
              lifecycleLock.withLock({ tap != nil && !shouldStopTapThread })
        else {
            discardPendingSessionStart(generation: generation,
                                       reason: "accessibility_or_tap_unavailable")
            return
        }

        guard let requested = routeLock.withLock({ () -> SwitcherPendingSessionStart? in
            guard SwitcherSupport.isCurrentSessionStart(
                generation: generation,
                pendingGeneration: routePendingSessionStart?.generation
            ) else { return nil }
            return routePendingSessionStart
        }) else { return }
        let origin: SessionOrigin
        if let captured = sessionOrigin, captured.generation == generation {
            origin = captured
        } else {
            windowInventory.onRemoval = nil
            guard let app = NSWorkspace.shared.frontmostApplication else {
                discardPendingSessionStart(generation: generation, reason: "no_frontmost_app")
                return
            }
            let pid = app.processIdentifier
            let useAppBundle = requested.scope == .frontmostApp
                && (app.activationPolicy == .regular || pid == ProcessInfo.processInfo.processIdentifier)
            origin = SessionOrigin(generation: generation, pid: pid,
                                   regularBundleIdentifier: useAppBundle ? app.bundleIdentifier : nil,
                                   displayScope: currentDisplayScope)
            sessionOrigin = origin
        }
        if requested.scope == .frontmostApp,
           windowInventory.excludesFrontmostApp(pid: origin.pid, regularBundleIdentifier: origin.regularBundleIdentifier) {
            discardPendingSessionStart(generation: generation, reason: "frontmost_app_hidden")
            return
        }
        // No modifier is held during a swipe, so there is no chord to guard.
        if !requested.isTrackpadSwipe {
            guard guardSecureInputActions(for: requested.shortcut) else {
                discardPendingSessionStart(generation: generation, reason: "secure_input_guard_unavailable")
                return
            }
        }
        if requested.scope == .frontmostApp {
            if requested.isSecureInputReplay,
               !requested.shortcut.requiredModifiersHeld(in: CGEventSource.flagsState(.combinedSessionState)) {
                discardPendingSessionStart(generation: generation, reason: "released_secure_input_shortcut")
                return
            }
            guard !origin.readingFrontApp else { return }
            sessionOrigin?.readingFrontApp = true
            readFrontAppWindows(origin: origin)
            return
        }
        let ready = windowInventory.readyForSession(currentSpaceOnly: currentSpaceOnly)
        let individual = usesIndividualWindows(requested.scope)
        if let announced = origin.announcedWindows {
            guard individual, !currentSpaceOnly || announced.spaceRevision == windowInventory.currentSpaceRevision else {
                discardPendingSessionStart(generation: generation, reason: "window_scope_changed")
                return
            }
            if let source = announced.focusedWindowID, !windowInventory.knownWindowIDs.contains(source) {
                discardPendingSessionStart(generation: generation, reason: "source_window_closed")
                return
            }
        } else if individual, windowInventory.afterAnnouncedWindows(
            frontmostPID: origin.pid,
            isPending: { [weak self] in self?.isPendingStart(generation) == true },
            resume: { [weak self] needsFocus in self?.resumeWindowSelection(origin: origin, needsFocus: needsFocus) }
        ) {
            sessionOrigin?.announcedWindows = .init(spaceRevision: windowInventory.currentSpaceRevision)
        }
        guard ready, sessionOrigin?.announcedWindows?.waiting != true, let selection = windowInventory.selection(
            for: generation,
            scope: requested.scope,
            frontmostPID: origin.pid,
            displayScope: origin.displayScope,
            confirmedFocus: origin.announcedWindows?.focusedWindowID) else {
            if individual, requested.isSecureInputReplay {
                let released = routeLock.withLock {
                    guard routePendingSessionStart?.generation == generation else { return false }
                    routePendingStarts[0].awaitsWindowSelection = true
                    routePendingStarts[0].reconcileReplayedModifiers(CGEventSource.flagsState(.combinedSessionState))
                    return routePendingStarts[0].commitWhenReady
                }
                if released { discardPendingSessionStart(generation: generation, reason: "released_secure_input_shortcut") }
            }
            return
        }
        finishPendingSession(generation: generation,
                             reportedFrontPID: origin.pid,
                             focusedSourceWindowID: selection.focusedWindowID,
                             windows: selection.list.items,
                             sourceItems: selection.list.sourceItems,
                             windowServerSnapshot: selection.list.activationSnapshot)
    }

    private func usesIndividualWindows(_ scope: SwitcherSessionScope) -> Bool {
        guard scope == .allApps else { return scope == .allWindows }
        return !UserDefaults.standard.bool(forKey: DefaultsKey.switcherMergeTabs) && (simpleModeEnabled || !iconRowModeEnabled)
    }

    private func isPendingStart(_ generation: UInt64) -> Bool {
        routeLock.withLock { routePendingSessionStart?.generation == generation }
    }

    private func resumeWindowSelection(origin: SessionOrigin, needsFocus: Bool) {
        guard isPendingStart(origin.generation) else { return }
        let tracker = WindowUseTracker.shared
        let knownWindows = needsFocus ? windowInventory.knownWindowIDs : []
        let observation = needsFocus ? tracker.frontAppFocus(for: origin.pid).latest?.confirmation : nil
        let resume = { [weak self] (focus: CGWindowID?) in
            guard let self, self.isPendingStart(origin.generation) else { return }
            let latest = needsFocus ? tracker.frontAppFocus(for: origin.pid).latest : nil
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == origin.pid,
                  latest?.confirmation == observation || latest?.windowID == focus else {
                self.discardPendingSessionStart(generation: origin.generation, reason: "all_windows_source_changed")
                return
            }
            // An unlisted inspector can hold AX focus. Only a listed window can be the switcher's source.
            self.sessionOrigin?.announcedWindows?.focusedWindowID = focus.flatMap {
                knownWindows.contains($0) || self.windowInventory.knownWindowIDs.contains($0) ? $0 : nil
            }
            self.sessionOrigin?.announcedWindows?.waiting = false
            self.beginPendingSession(generation: origin.generation)
        }
        guard needsFocus else { resume(nil); return }
        // Creation and ordering notifications alone cannot tell whether the new window took focus.
        frontAppReadQueue.async { [weak self] in
            guard self?.isPendingStart(origin.generation) == true else { return }
            let focus = WindowActivator.focusedWindowID(for: origin.pid)
            DispatchQueue.main.async { resume(focus) }
        }
    }

    /// The app can focus a new window before either inventory observer catches up.
    /// Keep this answer private to the key press that requested it.
    private func readFrontAppWindows(origin: SessionOrigin) {
        let generation = origin.generation
        let deadline = ProcessInfo.processInfo.systemUptime + 1
        let isCancelled = { [weak self] in
            guard let self, ProcessInfo.processInfo.systemUptime < deadline else { return true }
            return self.routeLock.withLock { self.routePendingSessionStart?.generation != generation }
        }
        let currentSpaceOnly = UserDefaults.standard.bool(forKey: DefaultsKey.switcherCurrentSpaceOnly)
        let secureInputAtOpening = IsSecureEventInputEnabled()
        let spaceRevision = windowInventory.currentSpaceRevision
        let visibleSpaces = currentSpaceOnly ? SpaceWindowBridge.topology()?.visibleSpaces : nil
        windowInventory.onRemoval = { [weak self] removal in
            guard let self, self.sessionOrigin?.generation == generation else { return }
            if !self.sessionItems.isEmpty, !self.sessionItems.contains(where: removal.removes) {
                guard let source = self.sessionSourceContext,
                      removal.matches(windowID: source.windowID, pid: source.pid, ownerPID: source.windowOwnerPID) else { return }
            }
            self.sessionOrigin?.removals.insert(removal)
        }
        let knownIDs = windowInventory.knownWindowIDs
        let appKitSnapshot = WindowEnumerator.snapshot(includingRunningApps: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.sessionOrigin?.generation == generation else { return }
            if self.routeLock.withLock({ self.routePendingSessionStart?.generation == generation }) {
                self.discardPendingSessionStart(generation: generation, reason: "front_app_read_timeout")
            } else {
                self.releaseSecureInputActionsIfIdle()
            }
        }
        frontAppReadQueue.async { [weak self] in
            var previousOrder: (focused: CGWindowID, front: CGWindowID)?
            let read = { (isRetry: Bool) in
                var snapshot = appKitSnapshot
                snapshot.runningApps = WindowEnumerator.runningApplications()
                return WindowEnumerator.readFrontAppSelection(
                    snapshot: snapshot, frontmostPID: origin.pid, displayScope: origin.displayScope,
                    knownWindowIDs: knownIDs, isRetry: isRetry, confirmsFocusBehindFront: { focused, front in
                        defer { previousOrder = (focused, front) }
                        return previousOrder?.focused == focused && previousOrder?.front == front
                    }, isCancelled: isCancelled)
            }
            guard !isCancelled() else { return }
            let first = read(false)
            // AX and the WindowServer may straddle the creation or focus change.
            let result = first.list.items.isEmpty && !isCancelled() ? read(true) : first
            DispatchQueue.main.async { [weak self] in
                guard let self, !isCancelled() else { return }
                let readSpaces = result.list.capturedVisibleSpaces
                let focusStillCurrent = result.focusStillCurrent
                let environmentStillCurrent = { [weak self] in
                    guard let self, IsSecureEventInputEnabled() == secureInputAtOpening else { return false }
                    guard currentSpaceOnly else { return true }
                    // A late notification can describe the Space already sampled at the key press.
                    let current = SpaceWindowBridge.topology()?.visibleSpaces
                    let sameOrigin = visibleSpaces.map { $0 == current } ?? (spaceRevision == self.windowInventory.currentSpaceRevision)
                    return sameOrigin && (readSpaces.map { $0 == current } ?? true)
                }
                guard environmentStillCurrent(), focusStillCurrent() else {
                    self.discardPendingSessionStart(generation: generation, reason: "front_app_source_changed")
                    return
                }
                self.sessionOrigin?.environmentStillCurrent = environmentStillCurrent
                self.finishPendingSession(generation: generation, reportedFrontPID: result.list.items.first?.pid ?? origin.pid,
                                          focusedSourceWindowID: result.focusedWindowID,
                                          windows: result.list.items, sourceItems: result.list.sourceItems,
                                          windowServerSnapshot: result.list.activationSnapshot, validateQuickSource: focusStillCurrent)
            }
        }
    }

    private func finishPendingSession(generation: UInt64,
                                      reportedFrontPID: pid_t,
                                      focusedSourceWindowID: CGWindowID?,
                                      windows: [SwitcherItem],
                                      sourceItems: [SwitcherItem],
                                      windowServerSnapshot: SwitcherWindowServerSnapshot?,
                                      validateQuickSource: (() -> Bool)? = nil) {
        guard routeLock.withLock({
            SwitcherSupport.isCurrentSessionStart(
                generation: generation,
                pendingGeneration: routePendingSessionStart?.generation
            )
        }) else {
            return
        }
        guard !windows.isEmpty else {
            discardPendingSessionStart(generation: generation, reason: "empty_window_list")
            return
        }
        // The foreground window is what a session is measured against, and it
        // does not always exist: an app left with no windows, or with all of
        // them minimized or on another Space, still owns the keyboard. The
        // switcher opens either way. Bailing out here handed ⌘Tab back to the
        // system, so the shortcut looked dead until it was pressed a second
        // time (issue #324).
        let source = SwitcherSupport.sessionSourceItem(frontmostPID: reportedFrontPID,
                                                       focusedWindowID: focusedSourceWindowID,
                                                       items: sourceItems)
        // Keep the original source for activation, but start at the first
        // entry if display filtering removes the foreground window.
        let listedSource = source.flatMap { item in
            windows.contains { $0.id == item.id } ? item : nil
        }

        let list = SwitcherSupport.orderedForSession(windows, currentID: listedSource?.id)
        let handedOverPending = routeLock.withLock({ () -> SwitcherPendingSessionStart? in
            guard !routeYieldsToExclusiveFullscreen,
                  SwitcherSupport.isCurrentSessionStart(
                      generation: generation,
                      pendingGeneration: routePendingSessionStart?.generation
                  ) else { return nil }
            var pending = routePendingStarts[0]
            pending.reconcileReplayedModifiers(CGEventSource.flagsState(.combinedSessionState))
            if pending.commitWhenReady, !pending.isSecureInputReplay, usesIndividualWindows(pending.scope) {
                routeQuickWindowCommit = pending.generation
            } else {
                routePendingStarts.removeFirst()
            }
            routeSessionActive = true
            return pending
        })
        guard let pending = handedOverPending else {
            return
        }
        if pending.cancelsReleasedReplay, pending.commitWhenReady {
            endSession()
            return
        }
        sessionItems = list
        if !pending.commitWhenReady {
            sessionCloseTargets = SwitcherCloseTarget.targets(for: list)
        }
        windowInventory.setSessionActive(true)
        sessionWindowServerSnapshot = windowServerSnapshot
        totalWindowCount = list.count
        searchQuery = ""
        isSearchPinned = false
        SwitcherAppIconCache.beginSession()
        self.windows = list
        // Optional.map: a session that starts with no source clears the
        // context instead of keeping the previous session's.
        sessionSourceContext = source.map(SwitcherSourceContext.init)
        sessionStartWindowID = source?.windowID
        if let source, pending.scope == .allApps, !usesIndividualWindows(pending.scope),
           let grouped = windowInventory.groupedSource(frontmostPID: reportedFrontPID, representative: source) {
            sessionOrigin?.groupedSource = grouped
        }
        // A destroyed window may be replaced under the same number before
        // an outstanding close reaches its button.
        windowInventory.onRemoval = { [weak self] removal in
            guard let self, self.sessionOrigin?.generation == generation,
                  self.sessionItems.contains(where: removal.removes)
                    || source.map(removal.removes) == true
                    || self.sessionOrigin?.groupedSource?.confirmed.map(removal.removes) == true else { return }
            self.sessionOrigin?.removals.insert(removal)
        }
        // The layout pass below reads usesWindowRow, which depends on the
        // session scope; teardown resets it to .allApps, so assigning it after
        // recomputeLayouts would size a window-scoped panel for the grouped
        // layout on its first frame.
        sessionScope = pending.scope
        recomputeLayouts(for: list)
        if !capturesPreviews {
            previews = [:]
        } else {
            previews = Dictionary(uniqueKeysWithValues: list.compactMap { item in
                item.previewWindowID.flatMap { id in
                    WindowPreviewProvider.shared.cachedPreview(for: id).map { (id, $0) }
                }
            })
        }
        userNavigated = false
        // Index 0 is the on-screen window; index 1 is the most-recently-used
        // other window — the toggle target, which may be another window of the
        // same app. Shift starts from the far end. With no on-screen window
        // the session opens on the first entry from another app.
        selectedIndex = initialSelectionIndex(in: list,
                                              reversed: pending.reversed,
                                              hasForegroundItem: listedSource != nil,
                                              frontmostPID: SwitcherSupport.appPID(forFrontmost: reportedFrontPID,
                                                                                   items: list))
        // Without a shortcut, modifier keys neither commit nor step back: only
        // lifting the fingers ends a swipe.
        sessionShortcut = pending.isTrackpadSwipe ? nil : pending.shortcut
        shiftBackNavigationHeld = !pending.isTrackpadSwipe
            && pending.reversed && pending.shortcut.shiftIsNavigationModifier
        if pending.additionalNavigation != 0 {
            let delta = pending.additionalNavigation < 0 ? -1 : 1
            for _ in 0..<abs(pending.additionalNavigation) {
                advanceSelection(by: delta)
            }
        }
        startObservingTermination(generation: generation)
        if pending.commitWhenReady {
            if validateQuickSource?() == false || source.map({ item in
                sessionOrigin?.removals.contains(where: { $0.removes(item) }) == true
            }) == true {
                endSession()
                return
            }
            commitSession()
            return
        }
        scheduleShowPanel { [weak self] in
            self?.refreshSessionPreviews(for: list, generation: generation)
        }
    }

    private func discardPendingSessionStart(generation: UInt64, reason: String) {
        // Only the lock that really cleared this generation may end the
        // session: a generation that was already replaced keeps the terminal
        // it was given then.
        routeLock.withLock {
            guard SwitcherSupport.isCurrentSessionStart(
                generation: generation,
                pendingGeneration: routePendingSessionStart?.generation
            ) else { return }
            windowInventory.onRemoval = nil
            sessionOrigin = nil
            routePendingStarts.removeAll()
            secureInputReplays.invalidate()
        }
        releaseSecureInputActionsIfIdle()
    }

    // MARK: - Trackpad swipe

    /// Opens, moves and commits the switcher for a sideways trackpad swipe.
    /// The fingers stand in for the held shortcut. Main thread only.
    func handleTrackpadSwipe(_ event: SwitcherSwipeEvent) {
        switch event {
        case .began(let fingers, let reversed): beginSwipe(fingers: fingers, reversed: reversed)
        case .moved(let steps): moveSwipe(by: steps)
        case .movedRows(let steps): moveSwipeRows(by: steps)
        case .ended: endSwipe(commit: true)
        case .cancelled: endSwipe(commit: false)
        }
    }

    /// False once another start replaced the one this swipe opened.
    private var swipeOwnsSession: Bool {
        guard let swipeGeneration else { return false }
        return routeLock.withLock { sessionStartGeneration == swipeGeneration }
    }

    private func beginSwipe(fingers: Int, reversed: Bool) {
        swipeGeneration = nil
        // macOS acts on the same fingers and cannot be stopped from here.
        guard SwitcherSwipeSystemUse.current(fingers: fingers) == nil else { return }
        // A switcher the keyboard opened keeps following the keyboard.
        guard let generation = routeLock.withLock({ () -> UInt64? in
            guard routeCanStartSession, !routeCapturing, !routeYieldsToExclusiveFullscreen, !routeTapRecoveryPending,
                  !routeSessionActive, routePendingStarts.isEmpty, !secureInputReplays.hasPending else { return nil }
            sessionStartGeneration &+= 1
            routePendingStarts = [SwitcherPendingSessionStart(
                generation: sessionStartGeneration, shortcut: routeShortcut, scope: .allApps,
                reversed: reversed, isTrackpadSwipe: true)]
            return sessionStartGeneration
        }) else { return }
        swipeGeneration = generation
        beginPendingSession(generation: generation)
        if sessionActive || isPendingStart(generation) { SwitcherSwipeHaptics.tick() }
    }

    private func moveSwipe(by steps: Int) {
        guard steps != 0, swipeOwnsSession else { return }
        guard sessionActive else {
            routeLock.withLock {
                guard routePendingStarts.first?.generation == swipeGeneration else { return }
                let next = routePendingStarts[0].additionalNavigation + steps
                routePendingStarts[0].additionalNavigation = max(-64, min(64, next))
            }
            return
        }
        stepSwipe(times: steps) {
            // Past the last window comes the first one again, as with the shortcut.
            advanceSelection(by: steps < 0 ? -1 : 1)
        }
    }

    /// Up and down do what the arrow keys do in every layout. The rows are not
    /// known before the switcher opens.
    private func moveSwipeRows(by steps: Int) {
        guard steps != 0, swipeOwnsSession, sessionActive else { return }
        stepSwipe(times: steps) {
            moveSelection(by: steps < 0 ? -grid.columns : grid.columns)
        }
    }

    /// Ticks once when the selection really moved, so an edge stays silent.
    private func stepSwipe(times: Int, _ step: () -> Void) {
        // Moving the row must not select the card under a stationary pointer.
        hoverAnchor = NSEvent.mouseLocation
        hoveredWindowIndex = nil
        let previous = selectedIndex
        for _ in 0..<min(abs(times), 64) { step() }
        if selectedIndex != previous { SwitcherSwipeHaptics.tick() }
    }

    private func endSwipe(commit: Bool) {
        defer { swipeGeneration = nil }
        guard let generation = swipeGeneration, swipeOwnsSession else { return }
        if sessionActive {
            // A pinned search stays open, as it does when the shortcut is released.
            guard !isSearchPinned else { return }
            if commit { commitSession() } else { cancelSession() }
        } else if commit {
            // A quick flick still commits once the windows are known, without a panel.
            routeLock.withLock {
                guard routePendingStarts.first?.generation == generation else { return }
                routePendingStarts[0].commitWhenReady = true
            }
        } else {
            discardPendingSessionStart(generation: generation, reason: "trackpad_swipe_cancelled")
        }
    }

    private func handleShiftBackNavigation(flags: CGEventFlags) -> Bool {
        let shiftHeld = flags.contains(.maskShift)
        defer { shiftBackNavigationHeld = shiftHeld }
        guard let shortcut = sessionShortcut,
              SwitcherSupport.shouldNavigateBackwardOnShiftPress(shiftIsNavigationModifier: shortcut.shiftIsNavigationModifier,
                                                                  wasShiftHeld: shiftBackNavigationHeld,
                                                                  isShiftHeld: shiftHeld)
        else { return false }
        advanceSelection(by: -1)
        shiftBackChordDeadline = ProcessInfo.processInfo.systemUptime
            + SwitcherSupport.shiftBackChordWindow
        return true
    }

    /// True exactly once for the Tab that belongs to the Shift press that just
    /// stepped back; consuming it keeps a Shift+Tab chord at one step.
    private func consumesShiftBackChordTab() -> Bool {
        guard ProcessInfo.processInfo.systemUptime < shiftBackChordDeadline else { return false }
        shiftBackChordDeadline = 0
        return true
    }

    private func initialSelectionIndex(in items: [SwitcherItem],
                                       reversed: Bool,
                                       hasForegroundItem: Bool,
                                       frontmostPID: pid_t) -> Int {
        guard !items.isEmpty else { return 0 }
        if sessionScope != .allApps {
            return SwitcherSupport.initialWindowScopedSelectionIndex(itemCount: items.count,
                                                                      hasForegroundItem: hasForegroundItem,
                                                                      reversed: reversed)
        }
        guard SwitcherSupport.usesAppGroupsForMainShortcut(
            iconRowLayout: usesIconRowLayout,
            windowRow: usesWindowRow
        ) else {
            return SwitcherSupport.initialSelectionPosition(pids: items.map(\.pid),
                                                            hasForegroundEntry: hasForegroundItem,
                                                            frontmostPID: frontmostPID,
                                                            reversed: reversed)
        }

        // The icon row steps app by app, so the same rule runs over the groups
        // and lands on the chosen group's representative window.
        let groups = SwitcherSupport.appGroups(items: items, currentSpaceOnly: currentSpaceOnly)
        guard !groups.isEmpty else { return 0 }
        let groupIndex = SwitcherSupport.initialSelectionPosition(pids: groups.map(\.pid),
                                                                  hasForegroundEntry: hasForegroundItem,
                                                                  frontmostPID: frontmostPID,
                                                                  reversed: reversed)
        return groups[groupIndex].representativeIndex
    }

    /// Records a switch straight away instead of waiting for the window server
    /// and Accessibility to report it: a flick of the shortcut is faster than
    /// either, and it is exactly the moment the toggle has to be right.
    private func recordUse(_ activated: SwitcherItem, previous: CGWindowID?, focusPID: pid_t?,
                           sourceRequest: WindowFocusHistory.Request?) {
        WindowUseTracker.shared.recordSwitch(to: activated.windowID, pid: activated.pid, from: previous,
                                             focusPID: focusPID, sourceRequest: sourceRequest)
    }

    func select(index: Int) {
        guard sessionActive, windows.indices.contains(index) else { return }
        userNavigated = true
        selectedIndex = index
    }

    /// Hover-selection from the panel. Ignored until the mouse really moves:
    /// the panel may open centered on the cursor's screen, and the card that
    /// happens to sit under a stationary pointer must not steal the selection.
    func hoverSelect(index: Int) {
        guard sessionActive, windows.indices.contains(index) else { return }
        hoveredWindowIndex = index
        let mouse = NSEvent.mouseLocation
        if let anchor = hoverAnchor {
            guard hypot(mouse.x - anchor.x, mouse.y - anchor.y) > 4 else { return }
            hoverAnchor = nil
        }
        // The edge slide starts only after the anchor clears, and it selects on its own.
        guard SwitcherSupport.hoverMovesSelection(
            ignoreHoverSelection: UserDefaults.standard.bool(forKey: DefaultsKey.switcherIgnoreHoverSelection))
        else { return }
        select(index: index)
    }

    func hoverSelectEnded(index: Int) {
        if hoveredWindowIndex == index { hoveredWindowIndex = nil }
    }

    /// Icon-row hover. Selects the tile unless hover selection is ignored,
    /// then only the last visible overflow icon may start the one-by-one slide.
    func hoverSelectIconRow(index: Int) {
        hoverSelect(index: index)
        guard hoverAnchor == nil else { return }
        beginIconRowEdgeHoverIfNeeded(at: index)
    }

    func hoverSelectIconRowEnded(index: Int) {
        hoverSelectEnded(index: index)
        guard iconRowEdgeHoverIndex == iconRowIndex(forSelectionIndex: index) else { return }
        cancelIconRowEdgeHover()
    }

    private var selectedItemID: String? {
        guard windows.indices.contains(selectedIndex) else { return nil }
        return windows[selectedIndex].id
    }

    private func appendSearchText(_ text: String) {
        let clean = sanitizedSearchInput(text)
        guard !clean.isEmpty else { return }
        let preferredID = selectedItemID
        let remaining = max(0, 64 - searchQuery.count)
        guard remaining > 0 else { return }
        searchQuery += String(clean.prefix(remaining))
        applySearchFilter(preferredItemID: preferredID)
    }

    private func removeLastSearchCharacter() {
        guard !searchQuery.isEmpty else { return }
        let preferredID = selectedItemID
        searchQuery.removeLast()
        applySearchFilter(preferredItemID: preferredID)
    }

    private func printableSearchText(from event: CGEvent) -> String? {
        var length = 0
        var chars = [UniChar](repeating: 0, count: 16)
        event.keyboardGetUnicodeString(maxStringLength: chars.count,
                                       actualStringLength: &length,
                                       unicodeString: &chars)
        guard length > 0 else { return nil }
        return sanitizedSearchInput(String(utf16CodeUnits: chars, count: length))
    }

    private func sanitizedSearchInput(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar)
                && !CharacterSet.newlines.contains(scalar)
        }))
    }

    private func pinSearch() {
        isSearchPinned = true
        recomputeLayouts(for: windows)
        resizePanel()
    }

    private func updateSessionTitles(from current: [SwitcherItem]) {
        guard sessionActive else { return }
        let byID = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        var changed = false
        for index in sessionItems.indices {
            let item = sessionItems[index]
            guard let updated = byID[item.id], updated.pid == item.pid,
                  updated.windowOwnerPID == item.windowOwnerPID, updated.title != item.title else { continue }
            sessionItems[index].title = updated.title
            changed = true
        }
        guard changed else { return }
        let previousIDs = windows.map(\.id)
        applySearchFilter(preferredItemID: selectedItemID)
        if !windows.lazy.map(\.id).elementsEqual(previousIDs) {
            // A stationary pointer may now be over a different document.
            hoveredWindowIndex = nil
            hoverAnchor = NSEvent.mouseLocation
            cancelIconRowEdgeHover()
        }
    }

    private func applySearchFilter(preferredItemID: String?) {
        let records = sessionItems.map { item in
            SwitcherSearchRecord(id: item.id, title: item.title, appName: item.appName)
        }
        let visibleIDs = Set(SwitcherSupport.filteredSearchIDs(records: records, query: searchQuery))
        let hoveredID = hoveredWindowIndex.flatMap { windows.indices.contains($0) ? windows[$0].id : nil }
        windows = sessionItems.filter { visibleIDs.contains($0.id) }
        if let index = hoveredWindowIndex, !windows.indices.contains(index) || windows[index].id != hoveredID {
            hoveredWindowIndex = nil
        }
        selectedIndex = SwitcherSupport.searchSelectionIndex(itemIDs: windows.map(\.id),
                                                             preferredID: preferredItemID,
                                                             previousIndex: selectedIndex)
        recomputeLayouts(for: windows)
        resizePanel()
    }

    func closeWindow(_ item: SwitcherItem, claim: () -> Bool = { true }) {
        let generation = routeLock.withLock { sessionStartGeneration }
        guard sessionActive, Permissions.shared.accessibility, !closingItemIDs.contains(item.id),
              let windowID = item.windowID, let target = sessionCloseTargets[item.id], target.matches(item),
              windows.contains(where: target.matches) else { return }

        func sessionIsCurrent() -> Bool {
            routeLock.withLock {
                routeHasInteractiveSession && !routeTapRecoveryPending && sessionStartGeneration == generation
            }
        }
        func isCurrent() -> Bool {
            target.isCurrent && sessionItems.contains(where: target.matches)
                && sessionOrigin?.removals.contains(where: { $0.removes(item) }) != true
                && Permissions.shared.accessibility && sessionIsCurrent()
        }
        guard sessionIsCurrent() else { return }
        closingItemIDs.insert(item.id)
        WindowActivator.closeWindowIncludingHiddenState(item, isCurrent: isCurrent, claim: claim) { [weak self] didClose in
            guard let self, sessionIsCurrent() else { return }
            guard didClose else {
                self.closingItemIDs.remove(item.id)
                self.resumePendingCommitAfterClose()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                self?.finishClosingWindow(itemID: item.id,
                                          windowID: windowID,
                                          pid: item.pid,
                                          attempt: 0,
                                          generation: generation)
            }
        }
    }

    private func advanceSelection(by delta: Int, wrapping: Bool = true) {
        cancelIconRowEdgeHover()
        guard !windows.isEmpty else { return }
        if SwitcherSupport.usesAppGroupsForMainShortcut(
            iconRowLayout: usesIconRowLayout,
            windowRow: usesWindowRow
        ), sessionScope == .allApps {
            advanceAppSelection(by: delta, wrapping: wrapping)
            return
        }
        userNavigated = true
        let next = selectedIndex + delta
        if !wrapping, !windows.indices.contains(next) {
            return
        }
        selectedIndex = (next + windows.count) % windows.count
    }

    private func advanceAppSelection(by delta: Int, wrapping: Bool = true) {
        cancelIconRowEdgeHover()
        userNavigated = true
        selectedIndex = SwitcherSupport.nextAppSelectionIndex(items: windows,
                                                              selectedIndex: selectedIndex,
                                                              delta: delta,
                                                              wrapping: wrapping,
                                                              currentSpaceOnly: currentSpaceOnly)
    }

    private func advanceWindowInSelectedApp(by delta: Int) {
        userNavigated = true
        selectedIndex = SwitcherSupport.nextWindowSelectionIndexWithinApp(items: windows,
                                                                          selectedIndex: selectedIndex,
                                                                          delta: delta)
    }

    /// W and Q act on the selected item, which quit protection's own tap cannot
    /// see: it yields the keyboard for the whole session. Ask for the second
    /// press here instead, so turning the protection on still means something
    /// where a single letter closes a window the user is not looking at.
    private func runProtectedLetterAction(_ action: SwitcherLetterAction, claim: () -> Bool) {
        let generation = routeLock.withLock { sessionStartGeneration }
        guard windows.indices.contains(selectedIndex),
              let target = sessionCloseTargets[windows[selectedIndex].id], target.matches(windows[selectedIndex]) else { return }
        let shortcut: QuitProtectionShortcut = action == .quitApp ? .quit : .close
        let confirmation = QuitProtectionService.shared.selectionConfirmation(
            for: shortcut, bundleIdentifier: target.app.bundleIdentifier)
        func stillSelected() -> Bool {
            windows.indices.contains(selectedIndex) && target.matches(windows[selectedIndex])
                && searchQuery.isEmpty && !isSearchPinned && Permissions.shared.accessibility
                && sessionOrigin?.removals.contains(where: { $0.removes(target.item) }) != true
                && routeLock.withLock {
                    routeHasInteractiveSession && !routeTapRecoveryPending && sessionStartGeneration == generation
                }
        }
        guard stillSelected() else { return }
        let pending = pendingLetterConfirmation
        let confirmed = pending?.action == action && pending?.target.matches(target) == true
        if confirmation != nil { cancelLetterConfirmation() }
        guard target.isCurrent, stillSelected() else { return }
        if let confirmation, !confirmed {
            guard claim() else { return }
            let expiry = DispatchWorkItem { [weak self] in self?.cancelLetterConfirmation() }
            pendingLetterConfirmation = PendingLetterConfirmation(action: action, target: target, expiry: expiry)
            if confirmation.showsFeedback {
                QuitProtectionService.shared.showSelectionHUD(for: shortcut, on: placementScreen)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + confirmation.intervalMilliseconds / 1_000,
                                          execute: expiry)
            return
        }
        switch action {
        case .closeWindow: closeSelectedWindow { stillSelected() && claim() }
        case .quitApp: quitSelectedApp(target) { stillSelected() && claim() }
        case .pinSearch: break
        }
    }

    private func cancelLetterConfirmation() {
        guard let pending = pendingLetterConfirmation else { return }
        pending.expiry.cancel()
        pendingLetterConfirmation = nil
        QuitProtectionService.shared.hideSelectionHUD()
    }

    /// Closes the highlighted window (⌘Tab → W) and keeps the session open, so
    /// the app stays running and the panel moves on to the next window. Same
    /// path as the card's close button.
    private func closeSelectedWindow(claim: () -> Bool = { true }) {
        guard windows.indices.contains(selectedIndex) else { return }
        closeWindow(windows[selectedIndex], claim: claim)
    }

    /// Asks the app owning the selected window to quit (⌘Tab → Q) and keeps the
    /// session open — mirroring the system switcher. The request is not the
    /// answer: an app with unsaved work stays up on its own save sheet. Its
    /// windows are treated like closing ones: still listed, never raised on
    /// release, gone when macOS reports the app gone, and given back if it is
    /// still running after about as long as a closing window gets.
    private func quitSelectedApp(_ target: SwitcherCloseTarget, claim: () -> Bool) {
        let pid = target.item.pid
        let app = target.app
        let generation = routeLock.withLock { sessionStartGeneration }
        guard app.bundleIdentifier != Defaults.finderBundleIdentifier,
              !quittingPIDs.contains(pid), claim() else { return }
        // A nested modifier release during terminate() must wait for this quit.
        quittingPIDs.insert(pid)
        // Only what this quit marked is given back; a window W is closing
        // keeps its own mark.
        let markedIDs = Set(sessionItems.lazy.filter { $0.pid == pid }.map(\.id))
            .subtracting(closingItemIDs)
        closingItemIDs.formUnion(markedIDs)
        let accepted = app.terminate()
        guard routeLock.withLock({ routeHasInteractiveSession && !routeTapRecoveryPending && sessionStartGeneration == generation }),
              quittingPIDs.contains(pid) else { return }
        guard accepted else {
            quittingPIDs.remove(pid)
            closingItemIDs.subtract(markedIDs)
            resumePendingCommitAfterClose()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self, self.sessionActive,
                  self.routeLock.withLock({ self.sessionStartGeneration == generation }),
                  self.quittingPIDs.contains(pid) else { return }
            if app.isTerminated {
                self.removeTerminatedApp(pid: pid)
            } else {
                self.quittingPIDs.remove(pid)
                self.closingItemIDs.subtract(markedIDs)
                self.resumePendingCommitAfterClose()
            }
        }
    }

    /// Watches for terminations while a session is open, so a quit the app
    /// finishes later still updates the grid. The generation ties the observer
    /// to the session that started it.
    private func startObservingTermination(generation: UInt64) {
        stopObservingTermination()
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self, self.sessionActive,
                  self.routeLock.withLock({ self.sessionStartGeneration == generation }),
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }
            self.removeTerminatedApp(pid: app.processIdentifier)
        }
    }

    private func stopObservingTermination() {
        guard let terminationObserver else { return }
        NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver)
        self.terminationObserver = nil
    }

    private func removeTerminatedApp(pid: pid_t) {
        quittingPIDs.remove(pid)
        guard sessionActive, sessionItems.contains(where: { $0.pid == pid }) else { return }
        let removedIDs = Set(sessionItems.lazy.filter { $0.pid == pid }.map(\.id))
        closingItemIDs.subtract(removedIDs)
        let removedBeforeSelection = windows[..<selectedIndex].filter { $0.pid == pid }.count
        sessionItems.removeAll { $0.pid == pid }
        totalWindowCount = sessionItems.count
        hoveredWindowIndex = nil
        windows.removeAll { $0.pid == pid }
        let remaining = Set(windows.compactMap(\.previewWindowID))
        previews = previews.filter { remaining.contains($0.key) }

        guard !sessionItems.isEmpty else {
            endSession()
            return
        }
        guard !windows.isEmpty else {
            selectedIndex = 0
            recomputeLayouts(for: windows)
            resizePanel()
            resumePendingCommitAfterClose()
            return
        }
        selectedIndex = min(max(0, selectedIndex - removedBeforeSelection), windows.count - 1)
        recomputeLayouts(for: windows)
        resizePanel()
        resumePendingCommitAfterClose()
    }

    private func finishClosingWindow(itemID: String, windowID: CGWindowID, pid: pid_t,
                                     attempt: Int, generation: UInt64) {
        // Closing can finish after Escape and another shortcut press. Only
        // the session that requested it may change its list or pending commit.
        guard sessionActive,
              routeLock.withLock({ sessionStartGeneration == generation }) else { return }
        guard sessionItems.contains(where: { $0.id == itemID }) else {
            finishTrackingClose(itemID: itemID)
            return
        }

        let refreshed = WindowEnumerator.listWindows(for: pid, maximumCount: 64)
        guard routeLock.withLock({ routeHasInteractiveSession && !routeTapRecoveryPending && sessionStartGeneration == generation }),
              closingItemIDs.contains(itemID) else { return }
        guard !refreshed.contains(where: { $0.windowID == windowID }) else {
            // Still there after the retries: the app kept it, so it is a
            // normal entry again and the release may raise it.
            guard attempt < 2 else {
                closingItemIDs.remove(itemID)
                resumePendingCommitAfterClose()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.finishClosingWindow(itemID: itemID,
                                          windowID: windowID,
                                          pid: pid,
                                          attempt: attempt + 1,
                                          generation: generation)
            }
            return
        }

        applyClosedWindowRemoval(itemID: itemID, windowID: windowID)
    }

    private func applyClosedWindowRemoval(itemID: String, windowID: CGWindowID) {
        let state = SwitcherSupport.closeState(afterRemoving: itemID,
                                               itemIDs: windows.map(\.id),
                                               selectedIndex: selectedIndex)
        guard state.didRemove else {
            sessionItems.removeAll { $0.id == itemID }
            totalWindowCount = sessionItems.count
            previews.removeValue(forKey: windowID)
            closingItemIDs.remove(itemID)
            if sessionSourceContext?.itemID == itemID {
                sessionStartWindowID = nil
            }
            guard !sessionItems.isEmpty else {
                endSession()
                return
            }
            applySearchFilter(preferredItemID: selectedItemID)
            resumePendingCommitAfterClose()
            return
        }

        sessionItems.removeAll { $0.id == itemID }
        totalWindowCount = sessionItems.count
        let remaining = Set(state.remainingItemIDs)
        hoveredWindowIndex = nil
        windows = windows.filter { remaining.contains($0.id) }
        let remainingPreviews = Set(windows.compactMap(\.previewWindowID))
        previews = previews.filter { remainingPreviews.contains($0.key) && $0.key != windowID }
        closingItemIDs.remove(itemID)
        if sessionSourceContext?.itemID == itemID {
            sessionStartWindowID = nil
        }

        guard !state.shouldEndSession else {
            if sessionItems.isEmpty || searchQuery.isEmpty {
                endSession()
            } else {
                selectedIndex = 0
                recomputeLayouts(for: windows)
                resizePanel()
                resumePendingCommitAfterClose()
            }
            return
        }

        selectedIndex = state.selectedIndex
        recomputeLayouts(for: windows)
        resizePanel()
        resumePendingCommitAfterClose()
    }

    private func finishTrackingClose(itemID: String) {
        closingItemIDs.remove(itemID)
        resumePendingCommitAfterClose()
    }

    /// Row jump (↑/↓): moves without wrapping so the selection stays put at
    /// the grid edges.
    private func moveSelection(by delta: Int) {
        if usesIconRowLayout {
            if iconRowLayout.isWrapped {
                moveIconRowSelection(movingDown: delta > 0)
            } else {
                advanceWindowInSelectedApp(by: delta < 0 ? -1 : 1)
            }
            return
        }
        guard delta != 0 else { return }
        let target = SwitcherSupport.gridSelectionIndex(after: selectedIndex,
                                                        itemCount: windows.count,
                                                        columns: grid.columns,
                                                        movingDown: delta > 0)
        guard target != selectedIndex else { return }
        userNavigated = true
        selectedIndex = target
    }

    /// A wrapped icon row has rows to move between, so ↑/↓ step a row there;
    /// the window shortcut still walks the selected app's windows.
    private func moveIconRowSelection(movingDown: Bool) {
        guard let next = SwitcherSupport.iconRowSelectionIndex(after: selectedIndex,
                                                               items: windows,
                                                               windowRow: usesWindowRow,
                                                               columns: iconRowLayout.columns,
                                                               movingDown: movingDown,
                                                               currentSpaceOnly: currentSpaceOnly)
        else { return }
        userNavigated = true
        selectedIndex = next
    }

    /// Activates the current selection. Also used by the panel on click.
    func commitSession() {
        guard sessionActive else { return }
        guard closingItemIDs.isEmpty else {
            commitPendingForClose = true
            return
        }
        // A window that was just closed is still listed for a moment; letting
        // go right after must land on what takes its place, never on it.
        let frontAppSession = sessionScope == .frontmostApp
        let removals = sessionOrigin?.removals ?? []
        if frontAppSession {
            guard sessionOrigin?.environmentStillCurrent?() != false,
                  windows.indices.contains(selectedIndex),
                  !removals.contains(where: { $0.removes(windows[selectedIndex]) }) else {
                endSession()
                return
            }
        }
        // The current app supplied its own session list; the shared inventory can still be behind.
        let unavailableIDs = frontAppSession ? [] : Set(windows.filter { !windowInventory.contains($0) }.map(\.id))
        let selection = SwitcherSupport.commitTargetID(itemIDs: windows.map(\.id),
                                                       selectedIndex: selectedIndex,
                                                       closingItemIDs: closingItemIDs.union(unavailableIDs))
            .flatMap { id in windows.first { $0.id == id } }
        var source = sessionSourceContext
        var previousWindowID = sessionStartWindowID
        if frontAppSession, let original = source, original.windowID != nil, let frontPID = sessionOrigin?.pid,
           previousWindowID == nil || removals.contains(where: {
               $0.matches(windowID: original.windowID, pid: original.pid, ownerPID: original.windowOwnerPID)
           }) {
            // Closing the source in the panel can focus a sibling while the user chooses the target.
            let focus = WindowUseTracker.shared.frontAppFocus(for: frontPID, appPID: original.pid).windowID
            let replacement = sessionItems.first { item in
                item.windowID != nil && item.windowID == focus && item.pid == original.pid
                    && !removals.contains(where: { $0.removes(item) })
            }
            source = replacement.map(SwitcherSourceContext.init)
            previousWindowID = source?.windowID
        }
        let windowServerSnapshot = sessionWindowServerSnapshot
        var sourceRequest: WindowFocusHistory.Request?
        var awaitsSourceDiscovery = false
        if let grouped = sessionOrigin?.groupedSource, let selection, selection.pid != grouped.request.pid {
            if let confirmed = grouped.confirmed, !removals.contains(where: { $0.removes(confirmed) }),
               previousWindowID != nil || confirmed.id != grouped.representative.id {
                source = SwitcherSourceContext(confirmed)
                previousWindowID = confirmed.windowID
            } else if previousWindowID == nil || removals.contains(where: { $0.removes(grouped.representative) }) {
                source = nil
                previousWindowID = nil
            } else {
                sourceRequest = grouped.pendingRequest
                awaitsSourceDiscovery = grouped.awaitsDiscovery
            }
        }
        // The app that held the keyboard can be the source even without a listed window.
        let handoffSourcePID = sessionOrigin?.pid
        let quickCommit = routeLock.withLock { routeQuickWindowCommit }
        endSession()
        let stillRequested = routeLock.withLock {
            guard let selection else { return false }
            if let quickCommit {
                guard routePendingSessionStart?.generation == quickCommit else { return false }
                routePendingStarts[0].activatingWindow = selection
            }
            // Publish the target and record the switch together. A prior observation of the
            // same window must not release a key before this activation takes focus.
            recordUse(selection, previous: previousWindowID, focusPID: frontAppSession ? handoffSourcePID : nil,
                      sourceRequest: sourceRequest)
            return true
        }
        if let selection, stillRequested {
            WindowActivator.activate(selection,
                                     sourceWasFullscreen: source?.isFullscreen ?? false,
                                     sourcePID: source?.pid,
                                     handoffSourcePID: handoffSourcePID,
                                     // Staging a guessed window can change the focus the inventory is about to read.
                                     sourceWindowID: source?.isFullscreen == true || awaitsSourceDiscovery ? nil : source?.windowID,
                                     sourceWindowOwnerPID: source?.windowOwnerPID,
                                     windowServerSnapshot: windowServerSnapshot)
        }
        guard let quickCommit else { return }
        let next = routeLock.withLock { () -> SwitcherPendingSessionStart? in
            guard routeQuickWindowCommit == quickCommit else { return nil }
            routeQuickWindowCommit = nil
            guard routePendingSessionStart?.generation == quickCommit else { return nil }
            routePendingStarts.removeFirst()
            return routePendingSessionStart
        }
        guard let next else { return }
        guard let selection else {
            discardPendingSessionStart(generation: next.generation, reason: "previous_window_unavailable")
            return
        }
        // The physical focus notification can lag behind our own activation.
        sessionOrigin = SessionOrigin(generation: next.generation, pid: selection.pid, regularBundleIdentifier: nil,
                                     displayScope: currentDisplayScope, announcedWindows: .init(
                                        spaceRevision: windowInventory.currentSpaceRevision, waiting: false,
                                        focusedWindowID: selection.windowID))
        DispatchQueue.main.async { [weak self] in self?.beginPendingSession(generation: next.generation) }
    }

    private func resumePendingCommitAfterClose() {
        guard commitPendingForClose, closingItemIDs.isEmpty, sessionActive else { return }
        let generation = routeLock.withLock { sessionStartGeneration }
        if windows.indices.contains(selectedIndex) {
            let item = windows[selectedIndex]
            let valid = sessionCloseTargets[item.id]?.isCurrent == true
            guard routeLock.withLock({ routeHasInteractiveSession && !routeTapRecoveryPending && sessionStartGeneration == generation })
            else { return }
            guard valid, Permissions.shared.accessibility, selectedItemID == item.id,
                  sessionOrigin?.removals.contains(where: { $0.removes(item) }) != true else {
                cancelSession()
                return
            }
        }
        commitPendingForClose = false
        commitSession()
    }

    private func cancelSession() {
        guard sessionActive else { return }
        endSession()
    }

    private func endSession() {
        cancelSessionPreviews()
        stopObservingTermination()
        cancelLetterConfirmation()
        SwitcherAppIconCache.endSession()
        sessionActive = false
        windowInventory.setSessionActive(false)
        sessionOrigin = nil
        windowInventory.onRemoval = nil
        invalidateSecureInputReplays()
        pendingShow?.cancel()
        pendingShow = nil
        panel?.orderOut(nil)
        unregisterSecureInputActionHotKeys()
        sessionItems = []
        sessionCloseTargets = [:]
        sessionWindowServerSnapshot = nil
        windows = []
        previews = [:]
        selectedIndex = 0
        grid = .empty
        iconRowLayout = .empty
        searchQuery = ""
        isSearchPinned = false
        totalWindowCount = 0
        hoverAnchor = nil
        hoveredWindowIndex = nil
        cancelIconRowEdgeHover()
        scrollNavigation = SwitcherScrollNavigation()
        iconRowFirstVisibleIndex = 0
        userNavigated = false
        sessionStartWindowID = nil
        sessionPlacementVisibleFrame = nil
        sessionSourceContext = nil
        sessionShortcut = nil
        sessionScope = .allApps
        shiftBackNavigationHeld = false
        shiftBackChordDeadline = 0
        closingItemIDs = []
        quittingPIDs = []
        commitPendingForClose = false
    }

    private func refreshSessionPreviews(for list: [SwitcherItem], generation: UInt64) {
        guard capturesPreviews, sessionActive,
              routeLock.withLock({ sessionStartGeneration == generation }) else { return }
        previewCaptureTask?.cancel()
        previewCaptureTask = WindowPreviewProvider.shared.refreshPreviews(
            for: list, maxPixelSize: 640 * PreviewSizing.switcherScale,
            excludedAppsKey: DefaultsKey.switcherPreviewExcludedApps
        ) { [weak self] windowID, image in
            guard let self, self.sessionActive,
                  self.routeLock.withLock({ self.sessionStartGeneration == generation }),
                  self.sessionItems.contains(where: { $0.previewWindowID == windowID }) else { return }
            self.enqueuePreviewUpdate(windowID: windowID, image: image)
        }
    }

    private func enqueuePreviewUpdate(windowID: CGWindowID, image: CGImage) {
        pendingPreviewUpdates[windowID] = image
        guard previewBatchWorkItem == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.previewBatchWorkItem = nil
            guard self.sessionActive else { return }
            // The listing is re-checked here, not only when the capture landed:
            // closing a window or quitting an app drops its thumbnail, and a
            // capture that arrived just before must not put it back.
            let listed = Set(self.sessionItems.compactMap(\.previewWindowID))
            let updates = self.pendingPreviewUpdates.filter { listed.contains($0.key) }
            self.pendingPreviewUpdates.removeAll()
            guard !updates.isEmpty else { return }
            self.previews.merge(updates) { _, new in new }
        }
        previewBatchWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: work)
    }

    private func cancelSessionPreviews() {
        previewCaptureTask?.cancel()
        previewCaptureTask = nil
        previewBatchWorkItem?.cancel()
        previewBatchWorkItem = nil
        pendingPreviewUpdates.removeAll()
    }

    // MARK: - Panel

    /// Shows the panel after a short delay — quick flicks commit before it
    /// fires and never see any UI, exactly like the system switcher.
    private func scheduleShowPanel(afterShowing: @escaping () -> Void) {
        pendingShow?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.sessionActive else { return }
            self.showPanel()
            DispatchQueue.main.async(execute: afterShowing)
        }
        pendingShow = work
        let appearanceDelay = SwitcherSupport.appearanceDelay(
            milliseconds: UserDefaults.standard.integer(forKey: DefaultsKey.switcherAppearanceDelay))
        if appearanceDelay == 0 {
            work.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + appearanceDelay, execute: work)
        }
    }

    private func showPanel() {
        let panel = ensurePanel()
        panel.hasShadow = !usesIconRowLayout
        hoverAnchor = NSEvent.mouseLocation
        panel.setFrame(centeredFrame(for: currentPanelSize), display: true)
        panel.invalidateShadow()
        let animationBehavior = panel.animationBehavior
        panel.animationBehavior = .none
        panel.orderFrontRegardless()
        panel.animationBehavior = animationBehavior
    }

    /// A click outside cancels before the event continues through the session
    /// tap. This preserves the click and prevents a nearly simultaneous Command
    /// release from committing the highlighted window first (issues #384 and
    /// #539).
    private func dismissForClickOutsidePanel(_ event: CGEvent) {
        guard sessionActive, let panel else { return }
        // On the Accessibility Keyboard a modifier is latched by double-clicking
        // it and every other key is then pressed with the mouse. Those clicks
        // land outside the panel, but they are the user driving the switcher,
        // not dismissing it: without this the session dies on the second Tab.
        if AssistiveKeyboard.ownsPoint(event.location) { return }
        guard SwitcherSupport.shouldDismissForClick(panelIsVisible: panel.isVisible,
                                                    panelFrame: panel.frame,
                                                    location: NSEvent.mouseLocation)
        else { return }
        cancelSession()
    }

    /// Re-fits the panel after the grid changed mid-session (e.g. an app quit
    /// with Q). Normally animates only when on screen; instant selection skips
    /// that animation when browsing changes the panel width.
    private func resizePanel(animated: Bool = true) {
        guard let panel else { return }
        let frame = centeredFrame(for: currentPanelSize)
        panel.hasShadow = !usesIconRowLayout
        guard panel.frame != frame else { return }
        panel.setFrame(frame, display: true, animate: panel.isVisible && animated)
        panel.invalidateShadow()
    }

    private var currentPanelSize: CGSize {
        let contentSize = usesIconRowLayout && !windows.isEmpty
            ? (simpleModeEnabled
                ? (usesWindowRow ? iconRowLayout.simpleWindowPanelSize : iconRowLayout.simplePanelSize)
                : iconRowLayout.panelSize)
            : grid.panelSize
        return CGSize(width: contentSize.width, height: contentSize.height + searchTopInset)
    }

    var searchTopInset: CGFloat {
        SwitcherSearchLayout.topInset(
            query: searchQuery,
            isPinned: isSearchPinned,
            contentPadding: usesIconRowLayout && !windows.isEmpty
                ? SwitcherIconRowLayout.padding : SwitcherGrid.padding
        )
    }

    private var iconRowModeEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.switcherIconRowMode)
    }

    private var simpleModeEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.switcherSimpleMode)
    }

    private var currentSpaceOnly: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.switcherCurrentSpaceOnly)
    }

    private var usesWindowRow: Bool {
        SwitcherSupport.usesWindowRow(
            simpleMode: simpleModeEnabled,
            mergeWindowsByApp: UserDefaults.standard.bool(forKey: DefaultsKey.switcherMergeTabs),
            sessionScope: sessionScope
        )
    }

    private var searchPinEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.switcherSearchPinEnabled)
    }

    private var showsShortcutHints: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.switcherShowShortcutHints)
    }

    private var usesIconRowLayout: Bool {
        SwitcherSupport.usesIconRowLayout(iconRowMode: iconRowModeEnabled,
                                          simpleMode: simpleModeEnabled)
    }

    private var capturesPreviews: Bool {
        SwitcherSupport.capturesPreviews(simpleMode: simpleModeEnabled)
    }

    // MARK: - Placement screen

    private var screenPlacement: SwitcherScreenPlacement {
        SwitcherScreenPlacement.placement(
            storedValue: UserDefaults.standard.string(forKey: DefaultsKey.switcherScreenPlacement))
    }

    /// The screen the panel is laid out on. Every choice falls back to the
    /// pointer's screen, which exists whenever any display does: the menu bar
    /// screen goes missing only mid-reconfiguration, and the active window's
    /// screen is unknown for an app-only source or a window parked entirely
    /// off screen.
    private var placementScreen: NSScreen? {
        switch screenPlacement {
        case .pointer:
            return NSScreen.withMouse
        case .menuBar:
            return NSScreen.withMenuBar ?? NSScreen.withMouse
        case .activeWindow:
            return activeWindowScreen ?? NSScreen.withMouse
        }
    }

    /// The screen showing most of the window that was in front when the
    /// session began. The source frame comes from the window server, so it is
    /// matched against `CGDisplayBounds` rather than the flipped AppKit frames.
    private var activeWindowScreen: NSScreen? {
        guard let frame = sessionSourceContext?.frame else { return nil }
        let screens = NSScreen.screens
        let bounds = screens.map { CGDisplayBounds($0.displayID) }
        guard let index = SwitcherSupport.displayIndex(showingMostOf: frame, displayBounds: bounds) else {
            return nil
        }
        return screens[index]
    }

    /// Freeze the pointer's display before the asynchronous window walk.
    private var currentDisplayScope: WindowEnumerator.DisplayScope? {
        guard UserDefaults.standard.bool(forKey: DefaultsKey.switcherCurrentDisplayOnly) else {
            return nil
        }
        let screens = NSScreen.screens
        let targetID = NSScreen.withMouse?.displayID
        return WindowEnumerator.DisplayScope(
            bounds: screens.map { CGDisplayBounds($0.displayID) },
            targetIndex: screens.firstIndex { $0.displayID == targetID } ?? -1)
    }

    private var placementVisibleFrame: CGRect {
        if sessionActive, let cached = sessionPlacementVisibleFrame {
            return cached
        }
        return placementScreen?.visibleFrame ?? NSScreen.pointerVisibleFrame
    }

    private func recomputeLayouts(for items: [SwitcherItem]) {
        guard let screen = placementScreen ?? NSScreen.screens.first else { return }
        sessionPlacementVisibleFrame = screen.visibleFrame
        grid = SwitcherGrid.compute(count: max(items.count, 1), on: screen,
                                    maxColumns: SwitcherSupport.userMaxColumns,
                                    searchTopInset: searchTopInset)
        let appGroups = SwitcherSupport.appGroups(items: items)
        iconRowLayout = SwitcherIconRowLayout.compute(
            appCount: usesWindowRow ? items.count : appGroups.count,
            selectedWindowCount: usesWindowRow ? 1 : selectedAppWindowCount(in: items),
            maximumWindowCount: usesWindowRow ? 1 : appGroups.map(\.windowCount).max() ?? 1,
            sessionScope: sessionScope,
            screenVisibleFrame: screen.visibleFrame,
            showsShortcutHints: showsShortcutHints,
            tileWidth: usesWindowRow ? SwitcherIconRowLayout.windowTileWidth
                                     : SwitcherIconRowLayout.appTileWidth,
            maxColumns: SwitcherSupport.userMaxColumns,
            searchTopInset: searchTopInset
        )
    }

    private func updateIconRowLayoutForCurrentSelection() {
        guard !windows.isEmpty else { return }
        let appGroups = SwitcherSupport.appGroups(items: windows)
        let newLayout = SwitcherIconRowLayout.compute(
            appCount: usesWindowRow ? windows.count : appGroups.count,
            selectedWindowCount: usesWindowRow ? 1 : selectedAppWindowCount(in: windows),
            maximumWindowCount: usesWindowRow ? 1 : appGroups.map(\.windowCount).max() ?? 1,
            sessionScope: sessionScope,
            screenVisibleFrame: placementVisibleFrame,
            showsShortcutHints: showsShortcutHints,
            tileWidth: usesWindowRow ? SwitcherIconRowLayout.windowTileWidth
                                     : SwitcherIconRowLayout.appTileWidth,
            maxColumns: SwitcherSupport.userMaxColumns,
            searchTopInset: searchTopInset
        )
        if iconRowLayout != newLayout {
            iconRowLayout = newLayout
        }
        revealSelectedIconInVisibleRow()
    }

    private var iconRowItemCount: Int {
        usesWindowRow ? windows.count : SwitcherSupport.appGroups(items: windows).count
    }

    private func iconRowIndex(forSelectionIndex selectionIndex: Int) -> Int? {
        guard windows.indices.contains(selectionIndex) else { return nil }
        if usesWindowRow { return selectionIndex }
        let groups = SwitcherSupport.appGroups(items: windows)
        return groups.firstIndex { $0.pid == windows[selectionIndex].pid }
    }

    private func selectionIndex(forIconRowIndex iconIndex: Int) -> Int? {
        if usesWindowRow {
            return windows.indices.contains(iconIndex) ? iconIndex : nil
        }
        let groups = SwitcherSupport.appGroups(items: windows, currentSpaceOnly: currentSpaceOnly)
        return groups.indices.contains(iconIndex) ? groups[iconIndex].representativeIndex : nil
    }

    private func revealSelectedIconInVisibleRow() {
        guard usesIconRowLayout,
              let iconIndex = iconRowIndex(forSelectionIndex: selectedIndex)
        else { return }
        let newFirst = SwitcherSupport.iconRowFirstVisibleIndex(
            revealing: iconIndex,
            itemCount: iconRowItemCount,
            visibleCount: iconRowLayout.visibleIconCount,
            currentFirstVisibleIndex: iconRowFirstVisibleIndex
        )
        if iconRowFirstVisibleIndex != newFirst {
            iconRowFirstVisibleIndex = newFirst
        }
    }

    private func beginIconRowEdgeHoverIfNeeded(at selectionIndex: Int) {
        guard usesIconRowLayout,
              let iconIndex = iconRowIndex(forSelectionIndex: selectionIndex),
              SwitcherSupport.iconRowEdgeHoverDelta(
                hoveredIndex: iconIndex,
                firstVisibleIndex: iconRowFirstVisibleIndex,
                visibleCount: iconRowLayout.visibleIconCount,
                itemCount: iconRowItemCount
              ) != nil
        else {
            cancelIconRowEdgeHover()
            return
        }
        guard iconRowEdgeHoverIndex != iconIndex else { return }
        cancelIconRowEdgeHover()
        iconRowEdgeHoverIndex = iconIndex
        let work = DispatchWorkItem { [weak self] in
            self?.stepIconRowFromEdgeHover()
        }
        iconRowEdgeHoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + SwitcherSupport.iconRowEdgeHoverInterval,
                                      execute: work)
    }

    private func stepIconRowFromEdgeHover() {
        guard sessionActive, usesIconRowLayout,
              let hovered = iconRowEdgeHoverIndex,
              let delta = SwitcherSupport.iconRowEdgeHoverDelta(
                hoveredIndex: hovered,
                firstVisibleIndex: iconRowFirstVisibleIndex,
                visibleCount: iconRowLayout.visibleIconCount,
                itemCount: iconRowItemCount
              )
        else {
            cancelIconRowEdgeHover()
            return
        }

        let nextFirst = SwitcherSupport.clampedIconRowFirstVisibleIndex(
            itemCount: iconRowItemCount,
            visibleCount: iconRowLayout.visibleIconCount,
            firstVisibleIndex: iconRowFirstVisibleIndex + delta
        )
        guard nextFirst != iconRowFirstVisibleIndex else {
            cancelIconRowEdgeHover()
            return
        }

        let nextIcon = SwitcherSupport.iconRowIndexAfterEdgeHoverStep(
            firstVisibleIndex: nextFirst,
            visibleCount: iconRowLayout.visibleIconCount,
            itemCount: iconRowItemCount,
            delta: delta
        )
        // Publish the new hover target first. Sliding the row fires a hover-end
        // on the previous last icon, and that must not cancel this step.
        iconRowEdgeHoverIndex = nextIcon
        iconRowFirstVisibleIndex = nextFirst
        if let nextSelection = selectionIndex(forIconRowIndex: nextIcon) {
            userNavigated = true
            selectedIndex = nextSelection
        }

        let work = DispatchWorkItem { [weak self] in
            self?.stepIconRowFromEdgeHover()
        }
        iconRowEdgeHoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + SwitcherSupport.iconRowEdgeHoverRepeatInterval,
                                      execute: work)
    }

    private func cancelIconRowEdgeHover() {
        iconRowEdgeHoverWork?.cancel()
        iconRowEdgeHoverWork = nil
        iconRowEdgeHoverIndex = nil
    }

    private func selectedAppWindowCount(in items: [SwitcherItem]) -> Int {
        guard items.indices.contains(selectedIndex) else { return 1 }
        let pid = items[selectedIndex].pid
        return max(1, items.filter { $0.pid == pid }.count)
    }

    private func centeredFrame(for size: CGSize) -> NSRect {
        let screen = placementVisibleFrame
        return NSRect(x: screen.midX - size.width / 2,
                      y: screen.midY - size.height / 2,
                      width: size.width,
                      height: size.height)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let panel = OverlayPanel(contentRect: .zero,
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered,
                                 defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentViewController = NSHostingController(rootView: SwitcherView().environmentObject(self))
        self.panel = panel
        return panel
    }

}

/// Grid metrics for one switcher session: large cards laid out in as many
/// rows as needed, sized to the screen the panel opens on — no sideways
/// scrolling, no squinting.
struct SwitcherGrid: Equatable {
    let columns: Int
    let rows: Int
    let visibleRows: Int
    let panelSize: CGSize

    // Breathing room scales with the cards, so making previews smaller also
    // keeps the panel from spending that saved space on empty gaps.
    static var cardWidth: CGFloat { SwitcherGridCard.width }
    static var cardHeight: CGFloat { SwitcherGridCard.height }
    static var spacing: CGFloat { 12 * PreviewSizing.switcherScale }
    static var padding: CGFloat { 20 * PreviewSizing.switcherScale }

    static let empty = SwitcherGrid(columns: 1, rows: 1, visibleRows: 1, panelSize: .zero)

    static func compute(count: Int, on screen: NSScreen, maxColumns userMax: Int? = nil,
                        searchTopInset: CGFloat = 0) -> SwitcherGrid {
        let usableWidth = screen.visibleFrame.width * 0.92
        let usableHeight = screen.visibleFrame.height * 0.85 - searchTopInset

        let fitByWidth = max(1, Int((usableWidth - padding * 2 + spacing) / (cardWidth + spacing)))
        let columns = SwitcherSupport.wrappingColumnCount(itemCount: count, fitByWidth: fitByWidth,
                                                          userMax: userMax)
        let rows = Int(ceil(Double(count) / Double(columns)))

        let maxRows = max(1, Int((usableHeight - padding * 2 + spacing) / (cardHeight + spacing)))
        let visibleRows = min(rows, maxRows)

        let width = CGFloat(columns) * cardWidth + CGFloat(columns - 1) * spacing + padding * 2
        let height = CGFloat(visibleRows) * cardHeight + CGFloat(visibleRows - 1) * spacing + padding * 2
        return SwitcherGrid(columns: columns, rows: rows, visibleRows: visibleRows,
                            panelSize: CGSize(width: width, height: height))
    }
}
