// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import CoreGraphics
import Foundation

/// Global multi-finger trackpad gesture engine.
///
/// Consumes raw contact frames from `MultitouchTrackpadMonitor` (so gestures
/// work anywhere on screen, including over desktop and fullscreen apps),
/// feeds them into `TrackpadGesturesSupport.Recognizer`, and dispatches the
/// bound action on the main thread.
final class TrackpadGesturesService: ObservableObject {
    static let shared = TrackpadGesturesService()

    @Published private(set) var isRunning = false
    @Published private(set) var touchDeviceMissing = false
    @Published private(set) var conflictsByFingers: [TrackpadFingerCount: [TrackpadGestureConflict]] = [:]

    private let stateLock = NSLock()
    private var recognizer = TrackpadGesturesSupport.Recognizer()
    private var activeConfig = TrackpadGestureConfig.defaultConfig
    private var scrollGate = TrackpadGesturesSupport.ScrollSuppressionGate()
    private var multitouchConsumerID: UUID?
    private var deviceMissingCancellable: AnyCancellable?
    private var buttonMonitorTap: CFMachPort?
    private var buttonMonitorSource: CFRunLoopSource?
    private var timerWorkItem: DispatchWorkItem?
    private var scheduledDeadline: TimeInterval?

    // MRU regular apps for smooth Next / Previous App switching
    private var recentAppPIDs: [pid_t] = []
    private var appCycleSession = TrackpadGesturesSupport.AppCycleSession()
    private var holdingCommandForSwitcher = false
    private var commandReleaseWatchdog: DispatchWorkItem?
    private var workspaceObservers: [Any] = []

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in
            self?.syncWithPreferences()
        }
        installAppActivationObserver()
    }

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let enabled = AppFeature.trackpadGestures.isAvailable
            && defaults.bool(forKey: DefaultsKey.trackpadGesturesEnabled)
        let config = TrackpadGestureConfig.decode(defaults.data(forKey: DefaultsKey.trackpadGesturesConfig))

        stateLock.withLock {
            activeConfig = config
            recognizer.updateConfig(config)
            scrollGate.reset()
        }
        refreshConflicts(config: config)

        let wanted = enabled && config.hasAnyActiveBinding
        if SessionActivitySupport.tapShouldRun(
            featureWanted: wanted,
            accessibilityGranted: AXIsProcessTrusted(),
            sessionIsActive: SessionActivity.shared.isActive
        ) {
            start()
        } else {
            stop()
        }
    }

    /// Force-stops regardless of preferences (Cleaning Mode, quit, uninstall).
    func suspend() { stop() }

    /// Re-reads macOS trackpad preferences and Vorssaint tap settings so
    /// Settings reflects current conflicts.
    func refreshConflicts(config: TrackpadGestureConfig? = nil) {
        let defaults = UserDefaults.standard
        let resolvedConfig = config
            ?? TrackpadGestureConfig.decode(defaults.data(forKey: DefaultsKey.trackpadGesturesConfig))
        let middleTap = (AppFeature.middleClick.isAvailable
            && defaults.bool(forKey: DefaultsKey.middleClickEnabled))
            ? Defaults.sanitizedMiddleClickTapFingers(defaults.integer(forKey: DefaultsKey.middleClickTapFingers))
            : 0
        let radialTap = MiddleClickSupport.radialMenuTapFingers(
            radialMenuWantsTap: AppFeature.radialMenu.isAvailable
                && defaults.bool(forKey: DefaultsKey.radialMenuEnabled)
                && RadialMenuSupport.decodeProfiles(defaults.data(forKey: DefaultsKey.radialMenuProfiles),
                                                    defaults: defaults).contains(where: \.trackpadTap),
            middleClickTapFingers: middleTap
        )

        let threeDrag = Self.boolPref("TrackpadThreeFingerDrag")
        let threeHoriz = Self.intPref("TrackpadThreeFingerHorizSwipeGesture") > 0
        let threeVert = Self.intPref("TrackpadThreeFingerVertSwipeGesture") > 0
        let fourHoriz = Self.intPref("TrackpadFourFingerHorizSwipeGesture") > 0
        let fourVert = Self.intPref("TrackpadFourFingerVertSwipeGesture") > 0

        var map: [TrackpadFingerCount: [TrackpadGestureConflict]] = [:]
        for fingers in TrackpadFingerCount.allCases {
            map[fingers] = TrackpadGesturesSupport.conflicts(
                for: fingers,
                config: resolvedConfig,
                systemThreeFingerDrag: threeDrag,
                systemThreeFingerHorizSwipe: threeHoriz,
                systemThreeFingerVertSwipe: threeVert,
                systemFourFingerHorizSwipe: fourHoriz,
                systemFourFingerVertSwipe: fourVert,
                middleClickTapFingers: middleTap,
                radialMenuTapFingers: radialTap
            )
        }
        if Thread.isMainThread {
            if conflictsByFingers != map { conflictsByFingers = map }
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.conflictsByFingers != map else { return }
                self.conflictsByFingers = map
            }
        }
    }

    // MARK: - Lifecycle

    private func start() {
        guard multitouchConsumerID == nil else { return }
        guard MultitouchTrackpadMonitor.isFrameworkAvailable else {
            touchDeviceMissing = true
            return
        }

        seedRecentAppsIfNeeded()
        installButtonObserverTap()
        multitouchConsumerID = MultitouchTrackpadMonitor.shared.addConsumer(
            needsGeometry: true
        ) { [weak self] frame in
            self?.handleContactFrame(frame)
        }
        deviceMissingCancellable = MultitouchTrackpadMonitor.shared.$touchDeviceMissing
            .receive(on: DispatchQueue.main)
            .sink { [weak self] missing in
                self?.touchDeviceMissing = missing
            }
        isRunning = true
    }

    private func stop() {
        releaseHeldCommandForSwitcher()
        cancelScheduledTimer()
        removeButtonObserverTap()
        deviceMissingCancellable = nil
        if let consumerID = multitouchConsumerID {
            multitouchConsumerID = nil
            MultitouchTrackpadMonitor.shared.removeConsumer(consumerID)
        }
        stateLock.withLock {
            recognizer.reset()
            scrollGate.reset()
        }
        isRunning = false
        touchDeviceMissing = false
    }

    // MARK: - Event tap (click observation + 3/4-finger scroll suppression)

    /// Watches physical trackpad clicks (so a click never also fires a tap) and
    /// swallows continuous trackpad `scrollWheel` events while an enabled 3- or
    /// 4-finger gesture is active (plus its post-lift momentum tail). When
    /// macOS's built-in 3-finger swipes are turned off, WindowServer falls back
    /// to emitting trackpad scroll events for 3-finger motion, which would
    /// otherwise scroll the app under the pointer alongside our gesture.
    private func installButtonObserverTap() {
        guard buttonMonitorTap == nil else { return }
        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let service = Unmanaged<TrackpadGesturesService>.fromOpaque(userInfo).takeUnretainedValue()
                return service.handleEventTap(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        buttonMonitorTap = tap
        buttonMonitorSource = source
        if let source {
            PointerTapRunLoop.add(source)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handleEventTap(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = buttonMonitorTap {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        if type == .leftMouseDown || type == .rightMouseDown {
            stateLock.withLock {
                recognizer.notePhysicalButtonPress()
            }
            return Unmanaged.passUnretained(event)
        }
        if type == .scrollWheel {
            let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            let scrollPhase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
            let momentumPhase = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
            let isTrackpadScroll = isContinuous || scrollPhase != 0 || momentumPhase != 0
            let now = ProcessInfo.processInfo.systemUptime
            let swallow = stateLock.withLock {
                scrollGate.shouldSwallowScroll(
                    isTrackpadScroll: isTrackpadScroll,
                    scrollPhase: scrollPhase,
                    momentumPhase: momentumPhase,
                    now: now
                )
            }
            if swallow {
                return nil
            }
        }
        return Unmanaged.passUnretained(event)
    }

    private func removeButtonObserverTap() {
        let port = buttonMonitorTap
        let source = buttonMonitorSource
        buttonMonitorTap = nil
        buttonMonitorSource = nil
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
        }
        if let source {
            PointerTapRunLoop.remove(source, invalidating: port)
        }
    }

    // MARK: - Contact frames & timers

    private func handleContactFrame(_ frame: MultitouchTrackpadMonitor.ContactFrame) {
        let secondsSinceKeyDown = CGEventSource.secondsSinceLastEventType(
            .combinedSessionState,
            eventType: .keyDown
        )
        let center = frame.geometry.map { ($0.centerX, $0.centerY) }
        let spread = frame.geometry?.spread
        let points = frame.geometry?.points
        let sanitizedCount: Int
        let plausibleCluster: Bool
        if let points, !points.isEmpty {
            let sanitized = TrackpadGesturesSupport.sanitizedContacts(from: points)
            sanitizedCount = sanitized.points.count
            plausibleCluster = sanitized.isPlausibleCluster
        } else {
            sanitizedCount = frame.fingerCount
            plausibleCluster = true
        }
        let result = stateLock.withLock { () -> TrackpadGesturesSupport.StepResult in
            let isEnabledMultiFinger: Bool = {
                guard plausibleCluster,
                      sanitizedCount >= 3,
                      let fingers = TrackpadFingerCount(rawValue: sanitizedCount) else {
                    return false
                }
                return activeConfig.hasAnyActiveBinding(for: fingers)
            }()
            scrollGate.noteContactFrame(
                fingerCount: sanitizedCount,
                isEnabledMultiFinger: isEnabledMultiFinger,
                now: frame.uptime
            )
            let step = recognizer.processFrame(
                fingerCount: frame.fingerCount,
                center: center,
                spread: spread,
                points: points,
                now: frame.uptime,
                secondsSinceLastKeyDown: secondsSinceKeyDown
            )
            if let fired = step.fired {
                scrollGate.noteGestureFired(fingers: fired.fingers, now: frame.uptime)
            }
            if !step.continuousEvents.isEmpty,
               let fingers = TrackpadFingerCount(rawValue: sanitizedCount) {
                scrollGate.noteGestureFired(fingers: fingers, now: frame.uptime)
            }
            return step
        }
        applyStepResult(result, now: frame.uptime)
    }

    private func applyStepResult(_ result: TrackpadGesturesSupport.StepResult, now: TimeInterval) {
        if let fired = result.fired {
            DispatchQueue.main.async { [weak self] in
                self?.dispatch(fired)
            }
        }
        if !result.continuousEvents.isEmpty {
            let events = result.continuousEvents
            DispatchQueue.main.async { [weak self] in
                for event in events {
                    self?.dispatchContinuous(event)
                }
            }
        }
        if let deadline = result.nextDeadline {
            scheduleTimer(for: deadline, now: now)
        } else {
            cancelScheduledTimer()
        }
    }

    private func scheduleTimer(for deadline: TimeInterval, now: TimeInterval) {
        let delay = max(0.01, deadline - now)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let existing = self.scheduledDeadline, abs(existing - deadline) < 0.015 {
                return
            }
            self.timerWorkItem?.cancel()
            self.scheduledDeadline = deadline
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.scheduledDeadline = nil
                self.timerWorkItem = nil
                let now = ProcessInfo.processInfo.systemUptime
                let secondsSinceKeyDown = CGEventSource.secondsSinceLastEventType(
                    .combinedSessionState,
                    eventType: .keyDown
                )
                let result = self.stateLock.withLock {
                    self.recognizer.checkTimers(at: now, secondsSinceLastKeyDown: secondsSinceKeyDown)
                }
                self.applyStepResult(result, now: now)
            }
            self.timerWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    private func cancelScheduledTimer() {
        DispatchQueue.main.async { [weak self] in
            self?.timerWorkItem?.cancel()
            self?.timerWorkItem = nil
            self?.scheduledDeadline = nil
        }
    }

    // MARK: - Action execution (main thread)

    private func dispatch(_ gesture: TrackpadGesturesSupport.RecognizedGesture) {
        guard isRunning else { return }
        let pointer = CGEvent(source: nil)?.location ?? .zero
        if MouseAppExceptions.shared.excludesPointerTarget(.trackpadGestures, at: pointer) {
            return
        }
        perform(gesture.action)
    }

    private func dispatchContinuous(_ event: TrackpadGesturesSupport.ContinuousEvent) {
        guard isRunning else { return }
        switch event {
        case .begin(_, let action, let initialDirection):
            let pointer = CGEvent(source: nil)?.location ?? .zero
            if MouseAppExceptions.shared.excludesPointerTarget(.trackpadGestures, at: pointer) {
                return
            }
            switch action {
            case .none:
                break
            case .switcher:
                beginCommandTabHold(initialDirection: initialDirection)
            case .volume:
                postSystemDefinedMediaKey(initialDirection > 0 ? NX_KEYTYPE_SOUND_UP : NX_KEYTYPE_SOUND_DOWN)
            case .brightness:
                postSystemDefinedMediaKey(initialDirection > 0 ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN)
            }
        case .step(_, let action, let delta):
            switch action {
            case .none:
                break
            case .switcher:
                stepCommandTabHold(delta: delta)
            case .volume:
                postSystemDefinedMediaKey(delta > 0 ? NX_KEYTYPE_SOUND_UP : NX_KEYTYPE_SOUND_DOWN)
            case .brightness:
                postSystemDefinedMediaKey(delta > 0 ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN)
            }
        case .end(_, let action, _):
            if action == .switcher {
                releaseHeldCommandForSwitcher()
            }
        }
    }

    // MARK: - Held Cmd+Tab switcher gesture

    private func beginCommandTabHold(initialDirection: Int) {
        let source = CGEventSource(stateID: .hidSystemState)
        if !holdingCommandForSwitcher {
            if let cmdDown = CGEvent(keyboardEventSource: source,
                                     virtualKey: CGKeyCode(kVK_Command),
                                     keyDown: true) {
                cmdDown.flags = .maskCommand
                cmdDown.post(tap: .cghidEventTap)
                holdingCommandForSwitcher = true
            }
        }
        stepCommandTabHold(delta: initialDirection)
    }

    private func stepCommandTabHold(delta: Int) {
        guard holdingCommandForSwitcher, delta != 0 else { return }
        let flags: CGEventFlags = delta > 0 ? .maskCommand : [.maskCommand, .maskShift]
        let source = CGEventSource(stateID: .hidSystemState)
        if let tabDown = CGEvent(keyboardEventSource: source,
                                 virtualKey: CGKeyCode(kVK_Tab),
                                 keyDown: true),
           let tabUp = CGEvent(keyboardEventSource: source,
                               virtualKey: CGKeyCode(kVK_Tab),
                               keyDown: false) {
            tabDown.flags = flags
            tabUp.flags = flags
            tabDown.post(tap: .cghidEventTap)
            tabUp.post(tap: .cghidEventTap)
        }
        armCommandReleaseWatchdog()
    }

    private func releaseHeldCommandForSwitcher() {
        commandReleaseWatchdog?.cancel()
        commandReleaseWatchdog = nil
        guard holdingCommandForSwitcher else { return }
        holdingCommandForSwitcher = false
        let source = CGEventSource(stateID: .hidSystemState)
        if let cmdUp = CGEvent(keyboardEventSource: source,
                               virtualKey: CGKeyCode(kVK_Command),
                               keyDown: false) {
            cmdUp.flags = []
            cmdUp.post(tap: .cghidEventTap)
        }
    }

    /// Safety net: if a trackpad disconnects mid-gesture and never sends a
    /// zero-finger frame, release Command automatically so it never sticks.
    private func armCommandReleaseWatchdog() {
        commandReleaseWatchdog?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.releaseHeldCommandForSwitcher()
        }
        commandReleaseWatchdog = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0, execute: item)
    }

    func perform(_ action: TrackpadGestureAction) {
        switch action {
        case .none:
            break
        case .nextApp:
            switchApplication(direction: 1)
        case .previousApp:
            switchApplication(direction: -1)
        case .nextWindowOfApp:
            postKey(CGKeyCode(kVK_ANSI_Grave), flags: .maskCommand)
        case .missionControl:
            if let shortcut = SpaceWindowBridge.overviewShortcut(.missionControl) {
                SpaceWindowBridge.pressSpaceShortcut(shortcut)
            } else {
                postKey(CGKeyCode(kVK_UpArrow), flags: .maskControl)
            }
        case .appExpose:
            if let shortcut = SpaceWindowBridge.overviewShortcut(.appExpose) {
                SpaceWindowBridge.pressSpaceShortcut(shortcut)
            } else {
                postKey(CGKeyCode(kVK_DownArrow), flags: .maskControl)
            }
        case .showDesktop:
            postKey(CGKeyCode(kVK_F11), flags: [])
        case .minimizeWindow:
            postKey(CGKeyCode(kVK_ANSI_M), flags: .maskCommand)
        case .toggleFullscreen:
            postKey(CGKeyCode(kVK_ANSI_F), flags: [.maskCommand, .maskControl])
        case .closeWindow:
            postKey(CGKeyCode(kVK_ANSI_W), flags: .maskCommand)
        case .spaceLeft:
            if let shortcut = SpaceWindowBridge.spaceShortcut(.left) {
                SpaceWindowBridge.pressSpaceShortcut(shortcut)
            }
        case .spaceRight:
            if let shortcut = SpaceWindowBridge.spaceShortcut(.right) {
                SpaceWindowBridge.pressSpaceShortcut(shortcut)
            }
        case .navigateBack:
            postKey(CGKeyCode(kVK_ANSI_LeftBracket), flags: .maskCommand)
        case .navigateForward:
            postKey(CGKeyCode(kVK_ANSI_RightBracket), flags: .maskCommand)
        case .previousTab:
            postKey(CGKeyCode(kVK_Tab), flags: [.maskControl, .maskShift])
        case .nextTab:
            postKey(CGKeyCode(kVK_Tab), flags: .maskControl)
        case .newTab:
            postKey(CGKeyCode(kVK_ANSI_T), flags: .maskCommand)
        case .reopenClosedTab:
            postKey(CGKeyCode(kVK_ANSI_T), flags: [.maskCommand, .maskShift])
        case .commandBar:
            if AppFeature.commandBar.isAvailable {
                CommandBarService.shared.toggle()
            }
        case .radialMenu:
            if AppFeature.radialMenu.isAvailable {
                RadialMenuService.shared.toggleFromTrackpad()
            }
        case .screenshot:
            if AppFeature.screenshot.isAvailable {
                ScreenshotService.shared.capture()
            }
        case .clipboardHistory:
            if AppFeature.clipboardHistory.isAvailable {
                ClipboardHistoryService.shared.showHistoryWindow()
            }
        case .playPause:
            postSystemDefinedMediaKey(NX_KEYTYPE_PLAY)
        case .volumeUp:
            postSystemDefinedMediaKey(NX_KEYTYPE_SOUND_UP)
        case .volumeDown:
            postSystemDefinedMediaKey(NX_KEYTYPE_SOUND_DOWN)
        case .muteAudio:
            postSystemDefinedMediaKey(NX_KEYTYPE_MUTE)
        case .micMute:
            if AppFeature.micMute.isAvailable {
                MicMuteService.shared.toggle()
            }
        case .shortcut(let shortcut):
            postGlobalShortcut(shortcut)
        }
    }

    // MARK: - App switching (MRU regular apps)

    private func installAppActivationObserver() {
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular else { return }
            self?.promoteRecentApp(app.processIdentifier)
        })
        workspaceObservers.append(center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            self?.recentAppPIDs.removeAll { $0 == app.processIdentifier }
        })
    }

    private func seedRecentAppsIfNeeded() {
        let regularApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }
        let regularPIDs = Set(regularApps.map(\.processIdentifier))
        var ordered: [pid_t] = []

        if let front = NSWorkspace.shared.frontmostApplication,
           regularPIDs.contains(front.processIdentifier) {
            ordered.append(front.processIdentifier)
        }
        for pid in recentAppPIDs where regularPIDs.contains(pid) && !ordered.contains(pid) {
            ordered.append(pid)
        }
        for pid in WindowUseTracker.shared.apps where regularPIDs.contains(pid) && !ordered.contains(pid) {
            ordered.append(pid)
        }
        for app in regularApps where !ordered.contains(app.processIdentifier) {
            ordered.append(app.processIdentifier)
        }
        recentAppPIDs = ordered
    }

    private func promoteRecentApp(_ pid: pid_t) {
        recentAppPIDs.removeAll { $0 == pid }
        recentAppPIDs.insert(pid, at: 0)
    }

    private func switchApplication(direction: Int) {
        seedRecentAppsIfNeeded()
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let now = ProcessInfo.processInfo.systemUptime
        guard let targetPID = appCycleSession.step(
            direction: direction,
            currentMRU: recentAppPIDs,
            frontmostPID: frontPID,
            now: now
        ) else { return }
        guard let targetApp = NSRunningApplication(processIdentifier: targetPID),
              !targetApp.isTerminated else { return }
        WindowActivator.activate(
            pid: targetPID,
            windowID: nil,
            appName: targetApp.localizedName ?? "",
            handoffSourcePID: frontPID
        )
    }

    // MARK: - Synthetic key & media helpers

    private func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func postGlobalShortcut(_ shortcut: GlobalShortcut) {
        guard shortcut.hasUsableKeyCode else { return }
        postKey(CGKeyCode(shortcut.keyCode), flags: shortcut.syntheticEventFlags)
    }

    private func postSystemDefinedMediaKey(_ keyType: Int32) {
        func send(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((keyType << 16) | (down ? 0xa00 : 0xb00))
            guard let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ) else { return }
            event.cgEvent?.post(tap: .cghidEventTap)
        }
        send(down: true)
        send(down: false)
    }

    // MARK: - System preference readers

    private static let trackpadDomains = [
        "com.apple.AppleMultitouchTrackpad",
        "com.apple.driver.AppleBluetoothMultitouch.trackpad",
    ]

    private static func boolPref(_ key: String) -> Bool {
        trackpadDomains.contains { domain in
            guard let value = CFPreferencesCopyAppValue(key as CFString, domain as CFString) else {
                return false
            }
            return (value as? NSNumber)?.boolValue ?? false
        }
    }

    private static func intPref(_ key: String) -> Int {
        for domain in trackpadDomains {
            if let value = CFPreferencesCopyAppValue(key as CFString, domain as CFString),
               let number = value as? NSNumber,
               number.intValue > 0 {
                return number.intValue
            }
        }
        return 0
    }
}
