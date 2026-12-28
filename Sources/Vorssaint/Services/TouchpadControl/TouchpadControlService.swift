// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import CoreAudio
import CoreGraphics
import Foundation

/// Turns edge and corner swipes on built-in or Magic Trackpads into volume,
/// display brightness, keyboard brightness, video scrubbing, window management,
/// Spaces switching, system toggles, app launching, custom key combos, and
/// macOS Shortcuts.
///
/// Shares the single `MultitouchDeviceHub` contact stream with Middle Click so
/// both features coexist without overwriting each other's callbacks, and runs
/// its lightweight suppression event tap on `PointerTapRunLoop`.
final class TouchpadControlService: ObservableObject {
    static let shared = TouchpadControlService()

    struct LiveTouchReading: Equatable {
        let x: Float
        let y: Float
        let fingerCount: Int
        let activeEdge: TouchpadEdge?
    }

    @Published private(set) var isRunning = false
    @Published private(set) var touchDeviceMissing = false
    @Published private(set) var liveTouch: LiveTouchReading?

    private let stateLock = NSLock()
    private var config = TouchpadControlConfig.fromDefaults()
    private var tracker = TouchpadControlSupport.Tracker()
    private var lastFrameUptime: TimeInterval = 0
    private var buttonPressed = false
    private var isReportingLiveTouch = false
    private var lastLivePublishAt: TimeInterval = 0

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let tapLock = NSLock()
    private var missingDeviceCancellable: AnyCancellable?
    private var screenLocked = false
    private var displaysAsleep = false
    private var distributedObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var scrollMomentumSuppressionUntil: TimeInterval = 0
    private let audioQueue = DispatchQueue(label: "com.vorssaint.touchpad.audio", qos: .userInteractive)

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in
            self?.syncWithPreferences()
        }
    }

    func setReportingLiveTouch(_ reporting: Bool) {
        stateLock.withLock {
            isReportingLiveTouch = reporting
            if !reporting { lastLivePublishAt = 0 }
        }
        if !reporting {
            DispatchQueue.main.async { [weak self] in self?.liveTouch = nil }
        }
    }

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let enabled = AppFeature.touchpadControl.isAvailable
            && defaults.bool(forKey: DefaultsKey.touchpadControlEnabled)
        let latestConfig = TouchpadControlConfig.fromDefaults(defaults)
        stateLock.withLock {
            config = latestConfig
            tracker.reset()
        }

        if SessionActivitySupport.tapShouldRun(
            featureWanted: enabled,
            accessibilityGranted: AXIsProcessTrusted(),
            sessionIsActive: SessionActivity.shared.isActive
        ) {
            start()
        } else {
            stop()
            if !AppFeature.touchpadControl.isAvailable {
                MacOSShortcutsBridge.shared.clearCache()
            }
        }
    }

    func suspend() {
        stop()
    }

    /// Triggers a single preview step for `edge` in `direction` (`-1` or `1`)
    /// from the Settings UI so users can verify actions immediately.
    func performPreview(edge: TouchpadEdge, direction: Int) {
        let currentConfig = TouchpadControlConfig.fromDefaults()
        let edgeConfig = currentConfig.config(for: edge)
        if !AXIsProcessTrusted(), Self.requiresAccessibility(edgeConfig.action) {
            Permissions.shared.requestAccessibility()
            return
        }
        let signedDirection = edgeConfig.reversed ? -direction : direction
        perform(action: edgeConfig.action,
                direction: signedDirection >= 0 ? 1 : -1,
                steps: 1,
                edge: edge,
                edgeConfig: edgeConfig,
                showHUD: true,
                fromPreview: true)
    }

    private static func requiresAccessibility(_ action: TouchpadEdgeAction) -> Bool {
        switch action {
        case .none, .volume, .volumeMute, .micMute, .keyboardBrightness, .darkMode,
             .mediaTrack, .mediaPlayPause, .mediaRewindFastForward,
             .keepAwake, .desktopIcons, .hiddenFiles, .lockScreen, .sleepDisplay, .screenSaver,
             .macOSShortcut, .launchApp, .openURL:
            return false
        default:
            return true
        }
    }

    // MARK: - Lifecycle

    private func start() {
        if let existingTap = tapLock.withLock({ tap }) {
            if !CGEvent.tapIsEnabled(tap: existingTap) {
                CGEvent.tapEnable(tap: existingTap, enable: true)
            }
            setIsRunning(true)
            return
        }
        guard MultitouchDeviceHub.shared.isSupported else {
            setTouchDeviceMissing(true)
            return
        }
        guard AXIsProcessTrusted() else {
            setTouchDeviceMissing(false)
            return
        }

        let mask = (CGEventMask(1) << CGEventType.mouseMoved.rawValue)
            | (CGEventMask(1) << CGEventType.scrollWheel.rawValue)
            | (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.leftMouseUp.rawValue)
            | (CGEventMask(1) << CGEventType.rightMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.rightMouseUp.rawValue)
            | (CGEventMask(1) << CGEventType.otherMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.otherMouseUp.rawValue)

        guard let created = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let service = Unmanaged<TouchpadControlService>
                    .fromOpaque(userInfo)
                    .takeUnretainedValue()
                return service.handleEvent(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0)
        tapLock.withLock {
            tap = created
            runLoopSource = source
        }
        if let source {
            PointerTapRunLoop.add(source)
        }
        CGEvent.tapEnable(tap: created, enable: true)

        missingDeviceCancellable = MultitouchDeviceHub.shared.$touchDeviceMissing
            .receive(on: DispatchQueue.main)
            .sink { [weak self] missing in
                self?.touchDeviceMissing = missing
            }
        installSecurityObservers()
        MultitouchDeviceHub.shared.register(id: .touchpadControl) { [weak self] count, touches in
            self?.contactFrame(fingerCount: count, touches: touches)
        }
        setIsRunning(true)
    }

    func stop() {
        let (port, source) = tapLock.withLock { () -> (CFMachPort?, CFRunLoopSource?) in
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
        removeSecurityObservers()
        MultitouchDeviceHub.shared.unregister(id: .touchpadControl)
        missingDeviceCancellable = nil
        stateLock.withLock {
            tracker.reset()
            lastFrameUptime = 0
            buttonPressed = false
            screenLocked = false
            displaysAsleep = false
            scrollMomentumSuppressionUntil = 0
        }
        setIsRunning(false)
        setTouchDeviceMissing(false)
        DispatchQueue.main.async { [weak self] in self?.liveTouch = nil }
    }

    private func installSecurityObservers() {
        let sessionLocked = KeepAwakeAutomationSupport.isScreenLocked(
            sessionDictionary: CGSessionCopyCurrentDictionary() as? [String: Any]
        )
        stateLock.withLock {
            screenLocked = sessionLocked
            displaysAsleep = false
        }
        let apply = { [weak self] in
            guard let self, self.distributedObservers.isEmpty else { return }
            let dnc = DistributedNotificationCenter.default()
            for name in ["com.apple.screenIsLocked", "com.apple.screensaver.didstart"] {
                self.distributedObservers.append(
                    dnc.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                        self?.setScreenLocked(true)
                    }
                )
            }
            for name in ["com.apple.screenIsUnlocked", "com.apple.screensaver.didstop"] {
                self.distributedObservers.append(
                    dnc.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                        self?.setScreenLocked(false)
                    }
                )
            }
            let wnc = NSWorkspace.shared.notificationCenter
            self.workspaceObservers.append(
                wnc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.setDisplaysAsleep(true)
                }
            )
            self.workspaceObservers.append(
                wnc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.setDisplaysAsleep(false)
                }
            )
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    private func removeSecurityObservers() {
        let clear = { [weak self] in
            guard let self else { return }
            let dnc = DistributedNotificationCenter.default()
            for obs in self.distributedObservers { dnc.removeObserver(obs) }
            self.distributedObservers.removeAll()
            let wnc = NSWorkspace.shared.notificationCenter
            for obs in self.workspaceObservers { wnc.removeObserver(obs) }
            self.workspaceObservers.removeAll()
        }
        if Thread.isMainThread {
            clear()
        } else {
            DispatchQueue.main.async(execute: clear)
        }
    }

    private func setScreenLocked(_ locked: Bool) {
        stateLock.withLock {
            screenLocked = locked
            if locked { tracker.reset() }
        }
    }

    private func setDisplaysAsleep(_ asleep: Bool) {
        stateLock.withLock {
            displaysAsleep = asleep
            if asleep { tracker.reset() }
        }
    }

    private func isBlockedByLockOrSecureInput() -> Bool {
        let cachedBlocked = stateLock.withLock { screenLocked || displaysAsleep }
        if cachedBlocked || IsSecureEventInputEnabled() { return true }
        return KeepAwakeAutomationSupport.isScreenLocked(
            sessionDictionary: CGSessionCopyCurrentDictionary() as? [String: Any]
        )
    }

    private func setIsRunning(_ value: Bool) {
        if Thread.isMainThread {
            if isRunning != value { isRunning = value }
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isRunning != value else { return }
                self.isRunning = value
            }
        }
    }

    private func setTouchDeviceMissing(_ value: Bool) {
        if Thread.isMainThread {
            if touchDeviceMissing != value { touchDeviceMissing = value }
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.touchDeviceMissing != value else { return }
                self.touchDeviceMissing = value
            }
        }
    }

    // MARK: - Pointer suppression tap (PointerTapRunLoop)

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            stateLock.withLock {
                buttonPressed = false
                tracker.reset()
                scrollMomentumSuppressionUntil = 0
            }
            let enabled = AppFeature.touchpadControl.isAvailable
                && UserDefaults.standard.bool(forKey: DefaultsKey.touchpadControlEnabled)
            let shouldRearm = SessionActivitySupport.tapShouldRun(
                featureWanted: enabled,
                accessibilityGranted: AXIsProcessTrusted(),
                sessionIsActive: SessionActivity.shared.isActive
            )
            // stop() drops `tap` before disabling the port; a deliberate stop
            // (Cleaning Mode, quit, TCC reset) sees `tapHeld == false` -> `.leaveStopped`.
            let port = tapLock.withLock { tap }
            switch SessionActivitySupport.disabledTapRecovery(tapHeld: port != nil,
                                                              tapShouldRun: shouldRearm) {
            case .rearm:
                if let port { CGEvent.tapEnable(tap: port, enable: true) }
            case .tearDown:
                DispatchQueue.main.async { [weak self] in
                    self?.stop()
                    self?.syncWithPreferences()
                }
            case .leaveStopped:
                break
            }
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            stateLock.withLock { buttonPressed = true }
            return Unmanaged.passUnretained(event)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            stateLock.withLock { buttonPressed = false }
            return Unmanaged.passUnretained(event)
        case .mouseMoved:
            guard shouldSuppress(.cursor, at: event.location) else {
                return Unmanaged.passUnretained(event)
            }
            return nil
        case .scrollWheel:
            guard event.getIntegerValueField(.eventSourceUserData) != ScrollWheelSupport.syntheticTag else {
                return Unmanaged.passUnretained(event)
            }
            let scrollPhase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
            let momentumPhase = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
            guard scrollPhase != 0 || momentumPhase != 0 else {
                return Unmanaged.passUnretained(event)
            }
            if scrollPhase != 0 {
                stateLock.withLock {
                    if tracker.suppressionMode(fingerCount: config.fingerCount) != .scroll {
                        scrollMomentumSuppressionUntil = 0
                    }
                }
            }
            if scrollPhase == 0 && momentumPhase != 0 {
                let now = ProcessInfo.processInfo.systemUptime
                let suppressMomentum = stateLock.withLock { () -> Bool in
                    guard now <= scrollMomentumSuppressionUntil else {
                        scrollMomentumSuppressionUntil = 0
                        return false
                    }
                    if momentumPhase == 8 || momentumPhase == 16 {
                        scrollMomentumSuppressionUntil = 0
                    }
                    return true
                }
                if suppressMomentum,
                   !MouseAppExceptions.shared.excludesPointerTarget(.touchpadControl, at: event.location) {
                    return nil
                }
            }
            guard shouldSuppress(.scroll, at: event.location) else {
                return Unmanaged.passUnretained(event)
            }
            return nil
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func shouldSuppress(_ mode: TouchpadControlSupport.SuppressionMode, at point: CGPoint) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let activeMode: TouchpadControlSupport.SuppressionMode = stateLock.withLock {
            guard !screenLocked, !displaysAsleep, !IsSecureEventInputEnabled(),
                  now - lastFrameUptime <= TouchpadControlSupport.frameStaleInterval else {
                tracker.reset()
                return .none
            }
            return tracker.suppressionMode(fingerCount: config.fingerCount)
        }
        guard activeMode == mode else { return false }
        return !MouseAppExceptions.shared.excludesPointerTarget(.touchpadControl, at: point)
    }

    // MARK: - Multitouch contact frames

    private func contactFrame(fingerCount count: Int, touches: UnsafeMutableRawPointer?) {
        let now = ProcessInfo.processInfo.systemUptime
        let secureBlocked = IsSecureEventInputEnabled()
        let geometry = (count > 0 && !secureBlocked)
            ? Multitouch.touchGeometry(touches: touches, count: count)
            : nil
        let keysIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        let hardwareButtonDown = CGEventSource.buttonState(.combinedSessionState, button: .left)
            || CGEventSource.buttonState(.combinedSessionState, button: .right)
            || CGEventSource.buttonState(.combinedSessionState, button: .center)

        var outcome: TouchpadControlSupport.EventOutcome = .none
        var activeConfig: TouchpadControlConfig
        var publishReading: LiveTouchReading?
        var shouldClearReading = false

        stateLock.lock()
        lastFrameUptime = now
        if count == 0 && !hardwareButtonDown {
            buttonPressed = false
        }
        activeConfig = config
        if screenLocked || displaysAsleep || secureBlocked {
            tracker.reset()
            if isReportingLiveTouch { shouldClearReading = true }
            stateLock.unlock()
            if shouldClearReading {
                DispatchQueue.main.async { [weak self] in self?.liveTouch = nil }
            }
            return
        }
        let previousActiveEdge = tracker.activeEdge
        let sample = TouchpadControlSupport.Sample(
            count: count,
            center: geometry?.center,
            spread: geometry?.spread ?? 0,
            timestamp: now,
            buttonPressed: hardwareButtonDown || buttonPressed,
            secondsSinceLastKeyDown: keysIdle
        )
        outcome = tracker.process(sample, config: activeConfig)
        let activeEdge = tracker.activeEdge
        if let previousActiveEdge, activeEdge == nil,
           activeConfig.fingerCount == 2,
           activeConfig.config(for: previousActiveEdge).action == .scroll {
            scrollMomentumSuppressionUntil = now + 0.45
        } else if activeEdge != nil,
                  activeConfig.fingerCount == 2,
                  let currentEdge = activeEdge,
                  activeConfig.config(for: currentEdge).action == .scroll {
            scrollMomentumSuppressionUntil = now + 0.45
        }
        if isReportingLiveTouch {
            if count == 0 {
                shouldClearReading = true
                lastLivePublishAt = 0
            } else if let center = geometry?.center, now - lastLivePublishAt >= 1.0 / 30.0 {
                lastLivePublishAt = now
                publishReading = LiveTouchReading(
                    x: center.x, y: center.y, fingerCount: count, activeEdge: activeEdge)
            }
        }
        stateLock.unlock()

        if shouldClearReading {
            DispatchQueue.main.async { [weak self] in self?.liveTouch = nil }
        } else if let publishReading {
            DispatchQueue.main.async { [weak self] in self?.liveTouch = publishReading }
        }

        switch outcome {
        case .none:
            break
        case let .step(edge, action, direction, steps):
            let pointerPoint = CGEvent(source: nil)?.location ?? .zero
            let edgeConfig = activeConfig.config(for: edge)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard !MouseAppExceptions.shared.excludesActionTarget(.touchpadControl, at: pointerPoint) else {
                    return
                }
                self.perform(action: action, direction: direction, steps: steps,
                             edge: edge, edgeConfig: edgeConfig, showHUD: activeConfig.showHUD)
            }
        case let .scroll(edge, delta):
            let pointerPoint = CGEvent(source: nil)?.location ?? .zero
            let sensitivity = activeConfig.sensitivity
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard !MouseAppExceptions.shared.excludesActionTarget(.touchpadControl, at: pointerPoint) else {
                    return
                }
                self.performScroll(edge: edge, delta: delta, sensitivity: sensitivity)
            }
        }
    }

    // MARK: - Action execution (main thread)

    private func perform(action: TouchpadEdgeAction,
                         direction: Int,
                         steps: Int,
                         edge: TouchpadEdge,
                         edgeConfig: TouchpadEdgeConfig,
                         showHUD: Bool,
                         fromPreview: Bool = false) {
        if !fromPreview {
            guard isRunning,
                  AppFeature.touchpadControl.isAvailable,
                  UserDefaults.standard.bool(forKey: DefaultsKey.touchpadControlEnabled) else { return }
        }
        guard SessionActivity.shared.isActive, !isBlockedByLockOrSecureInput() else { return }
        let strings = FeatureStrings.touchpadControl(L10n.shared.language)

        switch action {
        case .none, .scroll:
            break

        // MARK: Audio & Display
        case .volume:
            performVolume(direction: direction, steps: steps, showHUD: showHUD, strings: strings)

        case .volumeMute:
            let wantsMuted = direction < 0
            audioQueue.async { [weak self] in
                let updated = AppVolumeMixer.setSystemOutputMuted(wantsMuted)
                DispatchQueue.main.async {
                    guard let self, SessionActivity.shared.isActive, !self.isBlockedByLockOrSecureInput() else { return }
                    if !updated {
                        Self.postAuxKey(7, down: true) // NX_KEYTYPE_MUTE
                        Self.postAuxKey(7, down: false)
                    }
                    if showHUD {
                        QuickToolHUD.show(icon: wantsMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                          message: wantsMuted ? strings.hudMuted : strings.hudUnmuted)
                    }
                }
            }

        case .micMute:
            if AppFeature.micMute.isAvailable {
                MicMuteService.shared.toggle()
            } else {
                audioQueue.async { [weak self] in
                    let toggled = Self.toggleDefaultInputMuteDirect()
                    DispatchQueue.main.async {
                        guard let self, SessionActivity.shared.isActive, !self.isBlockedByLockOrSecureInput(),
                              showHUD, let isMuted = toggled else { return }
                        QuickToolHUD.show(icon: isMuted ? "mic.slash.fill" : "mic.fill",
                                          message: strings.hudMicMuted)
                    }
                }
            }

        case .displayBrightness:
            let delta = Double(direction * steps) * 0.03125
            let updated: Double?
            if AppFeature.brightness.isAvailable,
               UserDefaults.standard.bool(forKey: DefaultsKey.brightnessControlEnabled) {
                updated = BrightnessService.shared.adjustDisplayBrightnessFromTouchpad(
                    delta: delta, showOSD: showHUD)
            } else {
                updated = BrightnessService.adjustSystemDisplayBrightnessDirect(
                    delta: Float(delta), showHUD: showHUD)
            }
            if updated == nil {
                let auxKey: Int32 = direction > 0 ? 2 : 3 // NX_KEYTYPE_BRIGHTNESS_UP / DOWN
                for _ in 0..<steps {
                    PreciseVolumeKeyEvents.fineStep(auxKey).forEach { $0.post(tap: .cghidEventTap) }
                }
            }

        case .keyboardBrightness:
            let delta = Float(direction * steps) * 0.0625
            if let level = BrightnessService.adjustKeyboardLightFromExternalGesture(delta: delta) {
                let notchRoutesKeyboardLight = AppFeature.notch.isAvailable && NotchSupport.routes(.keyboardLight)
                if showHUD, !notchRoutesKeyboardLight {
                    let percent = BrightnessSupport.wholePercent(level)
                    QuickToolHUD.show(icon: "keyboard",
                                      message: String(format: strings.hudKeyboardLightFormat, percent))
                }
            }

        case .darkMode:
            let dark = direction > 0
            if QuickTogglesService.setAppearanceDarkDirect(dark), showHUD {
                QuickToolHUD.show(icon: dark ? "moon.fill" : "sun.max.fill",
                                  message: dark ? strings.hudDarkMode : strings.hudLightMode)
            }

        // MARK: Media & Video
        case .playbackSeek:
            guard AXIsProcessTrusted() else { return }
            let key = direction > 0 ? CGKeyCode(kVK_RightArrow) : CGKeyCode(kVK_LeftArrow)
            for _ in 0..<steps { Self.postKey(keyCode: key) }
            if showHUD {
                QuickToolHUD.show(icon: direction > 0 ? "goforward.5" : "gobackward.5",
                                  message: direction > 0 ? strings.hudSeekForward : strings.hudSeekBackward)
            }

        case .playbackSkip10s:
            guard AXIsProcessTrusted() else { return }
            let key = direction > 0 ? CGKeyCode(kVK_ANSI_L) : CGKeyCode(kVK_ANSI_J)
            for _ in 0..<steps { Self.postKey(keyCode: key) }
            if showHUD {
                QuickToolHUD.show(icon: direction > 0 ? "goforward.10" : "gobackward.10",
                                  message: direction > 0 ? strings.hudSkipForward10s : strings.hudSkipBackward10s)
            }

        case .mediaSeek:
            let offsetSeconds = Double(direction * steps) * 5.0
            var performed = false
            if AppFeature.notch.isAvailable,
               UserDefaults.standard.bool(forKey: DefaultsKey.notchEnabled),
               NotchMusicService.shared.canSeek,
               let playback = NotchMusicService.shared.playback {
                let current = playback.position(at: Date())
                NotchMusicService.shared.seek(to: current + offsetSeconds,
                                              in: playback.track,
                                              context: playback.commandContext)
                performed = true
            } else if AXIsProcessTrusted() {
                let key = direction > 0 ? CGKeyCode(kVK_RightArrow) : CGKeyCode(kVK_LeftArrow)
                for _ in 0..<steps { Self.postKey(keyCode: key) }
                performed = true
            }
            if performed, showHUD {
                QuickToolHUD.show(icon: direction > 0 ? "goforward.5" : "gobackward.5",
                                  message: direction > 0 ? strings.hudSeekForward : strings.hudSeekBackward)
            }

        case .playbackSpeed:
            guard AXIsProcessTrusted() else { return }
            let key = direction > 0 ? CGKeyCode(kVK_ANSI_Period) : CGKeyCode(kVK_ANSI_Comma)
            for _ in 0..<steps { Self.postKey(keyCode: key, flags: [.maskShift]) }
            if showHUD {
                QuickToolHUD.show(icon: "gauge.with.needle",
                                  message: direction > 0 ? strings.hudSpeedUp : strings.hudSpeedDown)
            }

        case .mediaTrack:
            let auxKey: Int32 = direction > 0 ? 19 : 20 // NX_KEYTYPE_NEXT / PREVIOUS
            Self.postAuxKey(auxKey, down: true)
            Self.postAuxKey(auxKey, down: false)
            if showHUD {
                QuickToolHUD.show(icon: direction > 0 ? "forward.fill" : "backward.fill",
                                  message: direction > 0 ? strings.hudNextTrack : strings.hudPreviousTrack)
            }

        case .mediaPlayPause:
            Self.postAuxKey(16, down: true) // NX_KEYTYPE_PLAY
            Self.postAuxKey(16, down: false)
            if showHUD {
                QuickToolHUD.show(icon: "playpause.fill", message: strings.hudPlayPause)
            }

        case .mediaRewindFastForward:
            let auxKey: Int32 = direction > 0 ? 17 : 18 // NX_KEYTYPE_FAST / REWIND
            for _ in 0..<steps {
                Self.postAuxKey(auxKey, down: true)
                Self.postAuxKey(auxKey, down: false)
            }
            if showHUD {
                QuickToolHUD.show(icon: direction > 0 ? "forward.frame.fill" : "backward.frame.fill",
                                  message: direction > 0 ? strings.hudSeekForward : strings.hudSeekBackward)
            }

        // MARK: Spaces & Desktop
        case .switchSpaces:
            guard AXIsProcessTrusted() else { return }
            let dir: SpaceWindowBridge.SpaceDirection = direction > 0 ? .right : .left
            guard let shortcut = SpaceWindowBridge.spaceShortcut(dir) else { return }
            SpaceWindowBridge.pressSpaceShortcut(shortcut)
            if showHUD {
                QuickToolHUD.show(icon: direction > 0 ? "arrow.right.square" : "arrow.left.square",
                                  message: direction > 0 ? strings.hudSpaceRight : strings.hudSpaceLeft)
            }

        case .missionControlExpose:
            guard AXIsProcessTrusted() else { return }
            let overview: SpaceWindowBridge.SpaceOverview = direction > 0 ? .missionControl : .appExpose
            if let shortcut = SpaceWindowBridge.overviewShortcut(overview) {
                SpaceWindowBridge.pressSpaceShortcut(shortcut)
            } else if overview == .missionControl {
                let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            } else {
                return
            }
            if showHUD {
                QuickToolHUD.show(icon: "rectangle.3.group",
                                  message: direction > 0 ? strings.hudMissionControl : strings.hudAppExpose)
            }

        case .showDesktop:
            guard AXIsProcessTrusted() else { return }
            if let shortcut = SpaceWindowBridge.systemShortcut(hotKeyID: 36) {
                SpaceWindowBridge.pressSpaceShortcut(shortcut)
            } else {
                Self.postKey(keyCode: CGKeyCode(kVK_F11))
            }
            if showHUD {
                QuickToolHUD.show(icon: "desktopcomputer", message: strings.hudShowDesktop)
            }

        case .spotlightSearch:
            guard AXIsProcessTrusted() else { return }
            if let shortcut = SpaceWindowBridge.systemShortcut(hotKeyID: 64) {
                SpaceWindowBridge.pressSpaceShortcut(shortcut)
            } else {
                Self.postKey(keyCode: CGKeyCode(kVK_Space), flags: [.maskCommand])
            }
            if showHUD {
                QuickToolHUD.show(icon: "magnifyingglass", message: strings.hudSpotlight)
            }

        case .appSwitcher:
            guard AXIsProcessTrusted() else { return }
            let flags: CGEventFlags = direction > 0 ? [.maskCommand] : [.maskCommand, .maskShift]
            Self.postModifierShortcut(keyCode: CGKeyCode(kVK_Tab), flags: flags)
            if showHUD {
                QuickToolHUD.show(icon: "rectangle.on.rectangle.angled",
                                  message: direction > 0 ? strings.hudNextApp : strings.hudPreviousApp)
            }

        // MARK: Window Management
        case .windowSnapHalf, .windowSnapThirds, .windowMaximizeRestore, .windowMoveDisplay:
            guard AXIsProcessTrusted(),
                  let layoutAction = TouchpadWindowPlacement.layoutAction(
                    for: action, edge: edge, direction: direction) else { return }
            if case .failure = WindowLayoutService.shared.apply(layoutAction) {
                NSSound.beep()
                return
            }
            if showHUD {
                QuickToolHUD.show(icon: layoutAction.symbolName,
                                  message: hudLabel(for: layoutAction, strings: strings))
            }

        case .windowMinimizeHide:
            guard AXIsProcessTrusted() else { return }
            if direction > 0 {
                Self.postKey(keyCode: CGKeyCode(kVK_ANSI_H), flags: [.maskCommand])
                if showHUD { QuickToolHUD.show(icon: "eye.slash", message: strings.hudHideApp) }
            } else {
                Self.postKey(keyCode: CGKeyCode(kVK_ANSI_M), flags: [.maskCommand])
                if showHUD {
                    QuickToolHUD.show(icon: "arrow.down.right.and.arrow.up.left",
                                      message: strings.hudMinimizeWindow)
                }
            }

        // MARK: Apps & Navigation
        case .switchTabs:
            guard AXIsProcessTrusted() else { return }
            let flags: CGEventFlags = direction > 0 ? [.maskControl] : [.maskControl, .maskShift]
            for _ in 0..<steps { Self.postKey(keyCode: CGKeyCode(kVK_Tab), flags: flags) }
            if showHUD {
                QuickToolHUD.show(icon: "square.on.square",
                                  message: direction > 0 ? strings.hudNextTab : strings.hudPreviousTab)
            }

        case .navigateHistory:
            guard AXIsProcessTrusted() else { return }
            let key = direction > 0 ? CGKeyCode(kVK_ANSI_RightBracket) : CGKeyCode(kVK_ANSI_LeftBracket)
            for _ in 0..<steps { Self.postKey(keyCode: key, flags: [.maskCommand]) }
            if showHUD {
                QuickToolHUD.show(icon: direction > 0 ? "chevron.right" : "chevron.left",
                                  message: direction > 0 ? strings.hudForward : strings.hudBack)
            }

        case .cycleWindows:
            guard AXIsProcessTrusted() else { return }
            let flags: CGEventFlags = direction > 0 ? [.maskCommand] : [.maskCommand, .maskShift]
            for _ in 0..<steps { Self.postModifierShortcut(keyCode: CGKeyCode(kVK_ANSI_Grave), flags: flags) }
            if showHUD {
                QuickToolHUD.show(icon: "macwindow.on.rectangle", message: strings.hudCycleWindows)
            }

        case .zoom:
            guard AXIsProcessTrusted() else { return }
            let key = direction > 0 ? CGKeyCode(kVK_ANSI_Equal) : CGKeyCode(kVK_ANSI_Minus)
            for _ in 0..<steps { Self.postKey(keyCode: key, flags: [.maskCommand]) }
            if showHUD {
                QuickToolHUD.show(icon: direction > 0 ? "plus.magnifyingglass" : "minus.magnifyingglass",
                                  message: direction > 0 ? strings.hudZoomIn : strings.hudZoomOut)
            }

        case .pageScroll:
            guard AXIsProcessTrusted() else { return }
            let key = direction > 0 ? CGKeyCode(kVK_PageUp) : CGKeyCode(kVK_PageDown)
            for _ in 0..<steps { Self.postKey(keyCode: key) }
            if showHUD {
                QuickToolHUD.show(icon: direction > 0 ? "arrow.up" : "arrow.down",
                                  message: direction > 0 ? strings.hudPageUp : strings.hudPageDown)
            }

        case .undoRedo:
            guard AXIsProcessTrusted() else { return }
            let flags: CGEventFlags = direction > 0 ? [.maskCommand, .maskShift] : [.maskCommand]
            Self.postKey(keyCode: CGKeyCode(kVK_ANSI_Z), flags: flags)
            if showHUD {
                QuickToolHUD.show(icon: direction > 0 ? "arrow.uturn.forward" : "arrow.uturn.backward",
                                  message: direction > 0 ? strings.hudRedo : strings.hudUndo)
            }

        // MARK: System & Tools
        case .screenshot:
            if direction < 0, AppFeature.screenshot.isAvailable {
                ScreenshotService.shared.capture()
            } else if AXIsProcessTrusted() {
                let key = direction > 0 ? CGKeyCode(kVK_ANSI_5) : CGKeyCode(kVK_ANSI_4)
                Self.postKey(keyCode: key, flags: [.maskCommand, .maskShift])
                if showHUD {
                    QuickToolHUD.show(icon: "camera.viewfinder",
                                      message: direction > 0 ? strings.hudScreenshotMenu : strings.hudScreenshotArea)
                }
            }

        case .emojiPicker:
            guard AXIsProcessTrusted() else { return }
            Self.postKey(keyCode: CGKeyCode(kVK_Space), flags: [.maskControl, .maskCommand])

        case .keepAwake:
            if AppFeature.keepAwake.isAvailable {
                KeepAwakeManager.shared.toggle()
                if showHUD {
                    let active = KeepAwakeManager.shared.isActive
                    QuickToolHUD.show(icon: "cup.and.saucer",
                                      message: active ? strings.hudKeepAwakeOn : strings.hudKeepAwakeOff)
                }
            } else if showHUD {
                QuickToolHUD.show(icon: "cup.and.saucer",
                                  message: AppFeature.keepAwake.enableReason(L10n.shared))
            }

        case .desktopIcons:
            QuickTogglesService.toggleFinderFlagDirect(
                key: QuickTogglesSupport.createDesktopKey, default: true) { _, ok in
                if !ok { NSSound.beep(); return }
                if showHUD { QuickToolHUD.show(icon: "eye.slash", message: strings.hudDesktopIcons) }
            }

        case .hiddenFiles:
            QuickTogglesService.toggleFinderFlagDirect(
                key: QuickTogglesSupport.showAllFilesKey, default: false) { _, ok in
                if !ok { NSSound.beep(); return }
                if showHUD { QuickToolHUD.show(icon: "eye", message: strings.hudHiddenFiles) }
            }

        case .lockScreen:
            if showHUD { QuickToolHUD.show(icon: "lock.fill", message: strings.hudLockScreen) }
            QuickTogglesService.lockScreenDirect()

        case .sleepDisplay:
            if showHUD { QuickToolHUD.show(icon: "moon.zzz.fill", message: strings.hudSleepDisplay) }
            QuickTogglesService.sleepDisplayDirect { ok in
                if !ok { NSSound.beep() }
            }

        case .screenSaver:
            if showHUD { QuickToolHUD.show(icon: "sparkles.tv", message: strings.hudScreenSaver) }
            QuickTogglesService.startScreenSaverDirect()

        // MARK: Custom & macOS Automation
        case .customShortcut:
            guard AXIsProcessTrusted() else { return }
            let shortcut = direction > 0 ? edgeConfig.positiveShortcut : edgeConfig.negativeShortcut
            guard let shortcut, shortcut.hasUsableKeyCode else {
                if showHUD {
                    QuickToolHUD.show(icon: "exclamationmark.triangle", message: strings.hudNoTargetAssigned)
                }
                return
            }
            for _ in 0..<steps { Self.post(shortcut) }
            if showHUD {
                QuickToolHUD.show(icon: "command", message: shortcut.displayString)
            }

        case .macOSShortcut:
            guard let payload = edgeConfig.resolvedPayload(directionPositive: direction > 0),
                  let info = MacOSShortcutInfo.decode(storageValue: payload) else {
                if showHUD {
                    QuickToolHUD.show(icon: "exclamationmark.triangle", message: strings.hudNoTargetAssigned)
                }
                return
            }
            if showHUD {
                QuickToolHUD.show(icon: "sparkles",
                                  message: String(format: strings.hudRunningShortcutFormat, info.name))
            }
            MacOSShortcutsBridge.shared.run(storageValue: payload) { _, ok in
                if !ok {
                    NSSound.beep()
                    if showHUD {
                        QuickToolHUD.show(icon: "exclamationmark.triangle", message: info.name)
                    }
                }
            }

        case .launchApp:
            guard let rawPath = edgeConfig.resolvedPayload(directionPositive: direction > 0),
                  let appURL = TouchpadControlConfig.validatedAppBundleURL(from: rawPath) else {
                NSSound.beep()
                if showHUD {
                    QuickToolHUD.show(icon: "exclamationmark.triangle", message: strings.hudNoTargetAssigned)
                }
                return
            }
            let appName = FileManager.default.displayName(atPath: appURL.path)
                .replacingOccurrences(of: ".app", with: "")
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                DispatchQueue.main.async {
                    if error != nil {
                        NSSound.beep()
                    } else if showHUD {
                        QuickToolHUD.show(icon: "app.badge",
                                          message: String(format: strings.hudLaunchingAppFormat, appName))
                    }
                }
            }

        case .openURL:
            guard let rawURL = edgeConfig.resolvedPayload(directionPositive: direction > 0),
                  let normalized = TouchpadControlConfig.normalizedURLString(rawURL),
                  let url = URL(string: normalized),
                  let scheme = url.scheme?.lowercased(),
                  TouchpadControlConfig.allowedURLSchemes.contains(scheme) else {
                NSSound.beep()
                if showHUD {
                    QuickToolHUD.show(icon: "exclamationmark.triangle", message: strings.hudNoTargetAssigned)
                }
                return
            }
            let opened = NSWorkspace.shared.open(url)
            if !opened {
                NSSound.beep()
            } else if showHUD {
                let host = url.host ?? url.scheme ?? normalized
                QuickToolHUD.show(icon: "link", message: "\(strings.hudOpeningURL): \(host)")
            }
        }
    }

    private func hudLabel(for layoutAction: WindowLayoutAction, strings: TouchpadControlStrings) -> String {
        switch layoutAction {
        case .leftHalf: return strings.hudSnapLeftHalf
        case .rightHalf: return strings.hudSnapRightHalf
        case .topHalf: return strings.hudSnapTopHalf
        case .bottomHalf: return strings.hudSnapBottomHalf
        case .leftThird: return strings.hudSnapLeftThird
        case .rightThird: return strings.hudSnapRightThird
        case .topThird: return strings.hudSnapTopThird
        case .bottomThird: return strings.hudSnapBottomThird
        case .maximize: return strings.hudMaximizeWindow
        case .restore: return strings.hudRestoreWindow
        case .previousDisplay: return strings.hudPrevDisplay
        case .nextDisplay: return strings.hudNextDisplay
        default: return strings.hudMaximizeWindow
        }
    }

    private func performVolume(direction: Int,
                               steps: Int,
                               showHUD: Bool,
                               strings: TouchpadControlStrings) {
        let delta = Double(direction * steps) * 0.025
        if AppFeature.brightness.isAvailable,
           UserDefaults.standard.bool(forKey: DefaultsKey.brightnessControlEnabled),
           BrightnessService.shared.wantsMonitorVolumeKeys,
           let monitor = AppVolumeMixer.shared.monitorOutput {
            let settings = BrightnessService.shared.monitorVolumeKeySettings
            AppVolumeMixer.shared.requestOutputStep(level: { current in
                let stepCount = max(1, steps)
                var value = current
                for _ in 0..<stepCount {
                    value = settings.requestedLevel(from: value, direction: direction, fine: true)
                }
                return value
            }, raises: direction > 0) { applied in
                DispatchQueue.main.async {
                    guard applied == .applied, AppVolumeMixer.shared.monitorOutput?.target == monitor.target else { return }
                    if AppFeature.notch.isAvailable,
                       SessionActivity.shared.isActive,
                       NotchService.shared.showCurrentVolume() { return }
                    if showHUD, let output = AppVolumeMixer.shared.monitorOutput {
                        BrightnessOSD.show(displayID: output.target.displayID,
                                           level: output.volume,
                                           kind: output.muted == true ? .mutedVolume : .volume)
                    }
                }
            }
            return
        }

        audioQueue.async { [weak self] in
            if let current = AppVolumeMixer.currentSystemOutputVolume() {
                let target = min(1, max(0, current + delta))
                if AppVolumeMixer.setSystemOutputVolume(target) {
                    DispatchQueue.main.async {
                        guard let self, SessionActivity.shared.isActive, !self.isBlockedByLockOrSecureInput() else { return }
                        if AppFeature.notch.isAvailable,
                           NotchSupport.routes(.volume),
                           NotchService.shared.showVolume(target, muted: target <= 0.0001) {
                            return
                        }
                        if showHUD {
                            let percent = Int((target * 100).rounded())
                            QuickToolHUD.show(icon: target <= 0.0001 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                              message: String(format: strings.hudVolumeFormat, percent))
                        }
                    }
                    return
                }
            }
            // Fallback for outputs without scalar CoreAudio control (e.g. AirPlay/HDMI).
            DispatchQueue.main.async {
                guard let self, SessionActivity.shared.isActive, !self.isBlockedByLockOrSecureInput() else { return }
                let auxKey: Int32 = direction > 0 ? 0 : 1 // NX_KEYTYPE_SOUND_UP / DOWN
                for _ in 0..<steps {
                    PreciseVolumeKeyEvents.fineStep(auxKey).forEach { $0.post(tap: .cghidEventTap) }
                }
            }
        }
    }

    private func performScroll(edge: TouchpadEdge, delta: Float, sensitivity: Int) {
        guard isRunning,
              AppFeature.touchpadControl.isAvailable,
              UserDefaults.standard.bool(forKey: DefaultsKey.touchpadControlEnabled),
              SessionActivity.shared.isActive,
              !isBlockedByLockOrSecureInput(),
              AXIsProcessTrusted() else { return }
        let pixels = Int32((delta * 1400.0 * (Float(sensitivity) / 50.0)).rounded())
        guard pixels != 0 else { return }
        let vertical: Int32 = edge.isVertical ? pixels : 0
        let horizontal: Int32 = edge.isHorizontal ? -pixels : 0
        guard let event = CGEvent(scrollWheelEvent2Source: nil,
                                  units: .pixel,
                                  wheelCount: 2,
                                  wheel1: vertical,
                                  wheel2: horizontal,
                                  wheel3: 0) else { return }
        event.setIntegerValueField(.eventSourceUserData, value: ScrollWheelSupport.syntheticTag)
        event.post(tap: .cghidEventTap)
    }

    // MARK: - CoreAudio input fallback when MicMute is uninstalled

    private static func toggleDefaultInputMuteDirect() -> Bool? {
        var device = AudioDeviceID(0)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                         &address, 0, nil, &size, &device) == noErr,
              device != 0 else { return nil }
        for element in [AudioObjectPropertyElement(kAudioObjectPropertyElementMain), 1, 2] {
            var muteAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                      mScope: kAudioObjectPropertyScopeInput,
                                                      mElement: element)
            guard AudioObjectHasProperty(device, &muteAddr) else { continue }
            var muted: UInt32 = 0
            var muteSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(device, &muteAddr, 0, nil, &muteSize, &muted) == noErr else { continue }
            var nextMute: UInt32 = muted == 0 ? 1 : 0
            if AudioObjectSetPropertyData(device, &muteAddr, 0, nil,
                                          UInt32(MemoryLayout<UInt32>.size), &nextMute) == noErr {
                return nextMute != 0
            }
        }
        return nil
    }

    // MARK: - Event posting helpers

    private static func postKey(keyCode: CGKeyCode, flags: CGEventFlags = []) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    /// Posts modifier flag press -> keystroke -> flag release so switchers such
    /// as macOS Command-Tab and Vorssaint's AppSwitcher commit instead of
    /// waiting indefinitely for `.flagsChanged`.
    private static func postModifierShortcut(keyCode: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        if let flagDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Command), keyDown: true) {
            flagDown.type = .flagsChanged
            flagDown.flags = flags
            flagDown.post(tap: .cghidEventTap)
        }
        postKey(keyCode: keyCode, flags: flags)
        if let flagUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Command), keyDown: false) {
            flagUp.type = .flagsChanged
            flagUp.flags = []
            flagUp.post(tap: .cghidEventTap)
        }
    }

    private static func post(_ shortcut: GlobalShortcut) {
        guard shortcut.hasUsableKeyCode else { return }
        postKey(keyCode: CGKeyCode(shortcut.keyCode), flags: shortcut.syntheticEventFlags)
    }

    private static func postAuxKey(_ type: Int32, down: Bool) {
        let stateFlags: NSEvent.ModifierFlags = down
            ? NSEvent.ModifierFlags(rawValue: 0xA00)
            : NSEvent.ModifierFlags(rawValue: 0xB00)
        let data1 = (Int(type) << 16) | ((down ? 0xA : 0xB) << 8)
        guard let event = NSEvent.otherEvent(with: .systemDefined,
                                             location: .zero,
                                             modifierFlags: stateFlags,
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: 0,
                                             context: nil,
                                             subtype: 8,
                                             data1: data1,
                                             data2: -1)
        else { return }
        event.cgEvent?.post(tap: .cghidEventTap)
    }
}
