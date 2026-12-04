// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Adapted from Airband. Copyright (c) 2026 Kaeden Murphy (MIT).
// See Resources/Licenses/Airband.txt for the original license.

import AppKit
import AVFoundation
import CoreAudio
import CoreGraphics
import Foundation
import Combine

enum AirPodsStereoState: Equatable {
    case off
    case failed(OSStatus)
    case noSupportedDevice
    case enabling
    /// Turned off; btfo=0 and the wait for 'tacl' haven't finished yet.
    case disabling
    case activeHighStereo
    case activeLowOrDegraded(sampleRate: Double)
    case pendingMicReset
    /// The request was accepted, but the bounded wait did not confirm SCO.
    case awaitingProfile
    /// Output is playing; btfo=1 now would land in 24 kHz Low Stereo, so wait for a pause.
    case pendingAudioPause
    case pausedForIdleOrLock(reason: String)

    /// CoreAudio/Bluetooth is mid-switch; the menu shows a spinner.
    var isTransitioning: Bool {
        switch self {
        case .enabling, .disabling: return true
        default: return false
        }
    }

    var isActivelyEngaged: Bool {
        switch self {
        case .enabling, .activeHighStereo, .activeLowOrDegraded:
            return true
        case .failed, .off, .disabling, .noSupportedDevice, .pendingMicReset, .awaitingProfile, .pendingAudioPause, .pausedForIdleOrLock:
            return false
        }
    }
}

enum AirPodsIdleTimeoutOption: Int, CaseIterable, Identifiable {
    case never = 0
    case fiveMinutes = 5
    case tenMinutes = 10
    case thirtyMinutes = 30

    var id: Int { rawValue }

    var label: String { rawValue == 0 ? "0" : "\(rawValue) min" }

}

final class AirPodsStereoService: ObservableObject {
    @Published private(set) var headsets: [AirPodsBluetoothHeadsetDevice] = []
    @Published private(set) var selectedHeadset: AirPodsBluetoothHeadsetDevice?
    @Published private(set) var state: AirPodsStereoState = .noSupportedDevice
    @Published private(set) var isKeeperHolding: Bool = false
    @Published private(set) var micAuthStatus: AVAuthorizationStatus

    var isEnabled: Bool { runtimeEnabled }

    private(set) var prewarmMic: Bool
    private(set) var pauseOnSleep: Bool
    private(set) var pauseOnScreenLock: Bool
    private(set) var deferReleaseWhilePlaying: Bool
    private(set) var idleTimeout: AirPodsIdleTimeoutOption
    private(set) var selectedOutputUID: String?

    private enum Keys {
        static let isEnabled = DefaultsKey.airPodsStereoEnabled
        static let prewarmMic = DefaultsKey.airPodsInstantMic
        static let pauseOnSleep = DefaultsKey.airPodsPauseOnSleep
        static let pauseOnScreenLock = DefaultsKey.airPodsPauseOnLock
        static let deferReleaseWhilePlaying = DefaultsKey.airPodsKeepPlaying
        static let idleTimeout = DefaultsKey.airPodsIdleMinutes
        static let selectedOutputUID = DefaultsKey.airPodsOutputUID
    }

    private static var instance: AirPodsStereoService?
    static var shared: AirPodsStereoService {
        if let instance { return instance }
        let service = AirPodsStereoService()
        instance = service
        return service
    }
    static func shutdownIfLoaded() { instance?.shutdownForTermination() }
    private var watching = false
    private var watchGeneration: UInt64 = 0

    static var isSupported: Bool {
        #if arch(arm64)
        if #available(macOS 26, *) { return true }
        #endif
        return false
    }

    /// Preference synchronization is also used after backup import and feature removal.
    func syncWithPreferences() {
        lastFailure = nil
        micAuthStatus = micAuthorization()
        let oldPrewarm = prewarmMic
        prewarmMic = defaults.bool(forKey: Keys.prewarmMic)
        pauseOnSleep = defaults.bool(forKey: Keys.pauseOnSleep)
        pauseOnScreenLock = defaults.bool(forKey: Keys.pauseOnScreenLock)
        deferReleaseWhilePlaying = defaults.bool(forKey: Keys.deferReleaseWhilePlaying)
        idleTimeout = AirPodsIdleTimeoutOption(rawValue: defaults.integer(forKey: Keys.idleTimeout)) ?? .tenMinutes
        let uid = defaults.string(forKey: Keys.selectedOutputUID).flatMap { $0.isEmpty ? nil : $0 }
        if selectedOutputUID != uid { selectedOutputUID = uid }
        let enabled = platformSupported() && defaults.bool(forKey: AppFeature.airPodsStereo.availabilityKey)
            && defaults.bool(forKey: Keys.isEnabled)
        if enabled {
            startWatching()
        }
        // Runtime gating must not overwrite the user's saved enable preference.
        let changed = runtimeEnabled != enabled
        runtimeEnabled = enabled
        if changed { handleToggleChanged() }
        else if enabled {
            if isPausedForSystemEvent { disengage(reason: "pause settings changed") }
            checkUserIdle()
            refreshDevices()
        }
        if !enabled { stopWatching() }
        else if oldPrewarm != prewarmMic
            || (isKeeperHolding && micAuthStatus != .authorized)
            || (prewarmMic && micAuthStatus == .authorized && !isKeeperHolding && !engageInFlight) {
            handlePrewarmChanged()
        }
    }

    private var lastFailure: OSStatus?
    private var runtimeEnabled = false
    private let integratesWithSystem: Bool
    private let workspaceNotifications: NotificationCenter
    private let lockNotifications: NotificationCenter

    private let userIdleSeconds: () -> TimeInterval
    private let platformSupported: () -> Bool
    private let defaults: UserDefaults
    private let hardware: AirPodsBluetoothAudioHardwareProviding
    private let timing: AirPodsHighStereoTimingConfig
    private let micAuthorization: () -> AVAuthorizationStatus
    private let volumeController: AirPodsStereoHFPVolumeController
    private let engine: AirPodsHighStereoTransitionEngine
    /// btfo writes and AirPodsInputKeeper start/stop, serialized by `engine`.
    private let hardwareQueue: DispatchQueue
    /// Device scans and listener (re)registration; kept off `hardwareQueue` so a scan never waits behind a transition.
    private let discoveryQueue = DispatchQueue(label: "com.vorssaint.airpods.discovery", qos: .userInitiated)
    private let listenerRegistry: AirPodsDeviceListenerRegistry

    // Transition bookkeeping (main actor). The engine owns the hardware truth on `hardwareQueue`.
    private var opGeneration: UInt64 = 0
    private var activeBtfoDeviceID: AudioDeviceID = 0
    private var activeInputDeviceID: AudioDeviceID = 0
    private var engageInFlight = false
    private var releasesInFlight = 0
    /// Waiting for another app's mic session to end ('tsco' -> 'tacl') before btfo=1.
    private var pendingDeviceID: AudioDeviceID = 0
    /// Waiting for output playback to stop before btfo=1.
    private var pendingAudioPauseDeviceID: AudioDeviceID = 0
    private var audioPauseRecheck: Task<Void, Never>?
    /// AirPodsInputKeeper was skipped because 'avcp' hadn't reached 'tsco'; start it once discovery sees 'tsco'.
    private var keeperDeferredUntilSCO = false
    private var lowStereoRecoveryUsed = false
    private var lowStereoLoggedForGeneration: UInt64?

    private var discoveryInFlight = false
    private var discoveryPending = false

    private var isScreenLocked = false
    private var isSleeping = false
    private var isIdlePaused = false

    private var idleTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    /// - Parameter integratesWithSystem: Pass `false` in tests to skip sleep/lock observers,
    ///   the idle timer and the Launch at Login query.
    init(
        hardware: AirPodsBluetoothAudioHardwareProviding = AirPodsCoreAudioBluetoothHardware.shared,
        inputKeeper: AirPodsInputKeeperControlling = AirPodsInputKeeper(),
        defaults: UserDefaults = .standard,
        timing: AirPodsHighStereoTimingConfig = .default,
        volumeConfig: AirPodsStereoHFPTransitionConfig = .default,
        micAuthorization: @escaping () -> AVAuthorizationStatus = { AVCaptureDevice.authorizationStatus(for: .audio) },
        platformSupported: @escaping () -> Bool = { AirPodsStereoService.isSupported },
        userIdleSeconds: @escaping () -> TimeInterval = { AirPodsStereoService.currentUserIdleSeconds() },
        integratesWithSystem: Bool = true,
        workspaceNotifications: NotificationCenter = NSWorkspace.shared.notificationCenter,
        lockNotifications: NotificationCenter = DistributedNotificationCenter.default()
    ) {
        self.userIdleSeconds = userIdleSeconds
        self.platformSupported = platformSupported
        self.integratesWithSystem = integratesWithSystem
        self.workspaceNotifications = workspaceNotifications
        self.lockNotifications = lockNotifications
        self.defaults = defaults
        self.hardware = hardware
        self.timing = timing
        self.micAuthorization = micAuthorization
        self.micAuthStatus = micAuthorization()

        self.prewarmMic = defaults.bool(forKey: Keys.prewarmMic)
        self.pauseOnSleep = defaults.bool(forKey: Keys.pauseOnSleep)
        self.pauseOnScreenLock = defaults.bool(forKey: Keys.pauseOnScreenLock)
        self.deferReleaseWhilePlaying = defaults.bool(forKey: Keys.deferReleaseWhilePlaying)
        self.idleTimeout = AirPodsIdleTimeoutOption(rawValue: defaults.integer(forKey: Keys.idleTimeout)) ?? .tenMinutes
        self.selectedOutputUID = defaults.string(forKey: Keys.selectedOutputUID)

        let hwQueue = Self.makeHardwareQueue()
        self.hardwareQueue = hwQueue
        let volume = AirPodsStereoHFPVolumeController(hardware: hardware, config: volumeConfig)
        self.volumeController = volume
        self.engine = AirPodsHighStereoTransitionEngine(
            hardware: hardware,
            keeper: inputKeeper,
            volume: volume,
            timing: timing,
            queue: hwQueue
        )
        self.listenerRegistry = AirPodsDeviceListenerRegistry(hardware: hardware, listenerQueue: Self.makeListenerQueue())

        inputKeeper.onDeviceDied = { [weak self] deadID in
            Task { @MainActor in
                self?.handleInputDeviceDied(deadID)
            }
        }

        listenerRegistry.onChange = { [weak self] in
            Task { @MainActor in
                self?.refreshDevices()
            }
        }
        // Work begins only when the installed feature is explicitly enabled.
    }

    private func startWatching() {
        guard !watching else { return }
        watching = true
        watchGeneration &+= 1
        let registry = listenerRegistry
        discoveryQueue.async { registry.installSystemListeners() }
        if integratesWithSystem {
            installLifecycleObservers()
            startIdleTimer()
        }
        refreshDevices()
    }

    private func stopWatching() {
        guard watching else { return }
        watching = false
        watchGeneration &+= 1
        idleTimer?.invalidate()
        idleTimer = nil
        workspaceObservers.forEach { workspaceNotifications.removeObserver($0) }
        distributedObservers.forEach { lockNotifications.removeObserver($0) }
        workspaceObservers.removeAll()
        distributedObservers.removeAll()
        let registry = listenerRegistry
        discoveryQueue.async { registry.removeAll() }
        discoveryPending = false
        headsets = []
        selectedHeadset = nil
        state = .off
        isSleeping = false
        isScreenLocked = false
        isIdlePaused = false
    }

    // MARK: - Public Actions

    func requestMicrophonePermission() {
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                self.micAuthStatus = self.micAuthorization()
                AirPodsEventLog.shared.log("Microphone permission \(granted ? "granted" : "denied")")
                if granted && self.isEnabled && self.prewarmMic && self.activeBtfoDeviceID != 0 && !self.engageInFlight {
                    self.startKeeperForCurrentDevice()
                }
            }
        }
    }

    /// Blocks until AirPodsInputKeeper is stopped and btfo=0 is sent (after any queued transitions), so
    /// AirPods aren't left in Stereo HFP when the app quits. Safe to call more than once.
    func shutdownForTermination() {
        AirPodsEventLog.shared.log("App terminating; cleaning up Stereo HFP")
        runtimeEnabled = false
        stopWatching()
        bumpGeneration()
        cancelAudioPauseRecheck()
        let inputID = activeInputDeviceID
        activeBtfoDeviceID = 0
        activeInputDeviceID = 0
        engageInFlight = false
        engine.shutdownSynchronously(inputID: inputID)
        volumeController.reset()
    }

    // MARK: - Device Discovery

    /// Schedules a device scan on `discoveryQueue` and publishes the result on the main actor.
    /// Bursts collapse to at most one scan in flight plus one pending rescan.
    func refreshDevices() {
        guard watching else { return }
        if discoveryInFlight {
            discoveryPending = true
            return
        }
        discoveryInFlight = true

        let hw = hardware
        let registry = listenerRegistry
        let preferredUID = selectedOutputUID
        let generation = watchGeneration
        discoveryQueue.async { [weak self] in
            let discovered = hw.discoverBluetoothHeadsets()
            registry.observe(Self.resolveSelection(in: discovered, preferredUID: preferredUID))
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.discoveryInFlight = false
                    guard self.watching, self.watchGeneration == generation else {
                        if self.watching { self.refreshDevices() }
                        return
                    }
                    self.finishDiscovery(discovered)
                }
            }
        }
    }

    private nonisolated static func resolveSelection(
        in discovered: [AirPodsBluetoothHeadsetDevice],
        preferredUID: String?
    ) -> AirPodsBluetoothHeadsetDevice? {
        if let uid = preferredUID {
            return discovered.first(where: { $0.outputUID == uid && $0.canUseStereoHFP })
        }
        return discovered.first(where: { $0.isDefaultOutput && $0.canUseStereoHFP })
    }

    private func finishDiscovery(_ discovered: [AirPodsBluetoothHeadsetDevice]) {
        discoveryInFlight = false
        applyDiscovery(discovered)
        if discoveryPending {
            discoveryPending = false
            refreshDevices()
        }
    }

    private func applyDiscovery(_ discovered: [AirPodsBluetoothHeadsetDevice]) {
        headsets = discovered
        selectedHeadset = Self.resolveSelection(in: discovered, preferredUID: selectedOutputUID)
        micAuthStatus = micAuthorization()

        // Clean up if our previously active btfo device disappeared
        if activeBtfoDeviceID != 0 && !discovered.contains(where: { $0.outputDeviceID == activeBtfoDeviceID }) {
            AirPodsEventLog.shared.log("Active Stereo HFP device \(activeBtfoDeviceID) disconnected")
            let goneID = activeBtfoDeviceID
            bumpGeneration()
            activeBtfoDeviceID = 0
            activeInputDeviceID = 0
            engageInFlight = false
            isKeeperHolding = false
            engine.forget(outputID: goneID)
        }

        guard lastFailure == nil, isEnabled, !isPausedForSystemEvent,
              let headset = selectedHeadset, headset.canUseStereoHFP
        else {
            if activeBtfoDeviceID != 0 { disengage(reason: "route unavailable or paused") }
            recomputeState()
            return
        }
        let outputID = headset.outputDeviceID

        // Another app's mic session holds 'tsco'; btfo=1 waits until it drops back to A2DP ('tacl').
        if pendingDeviceID == outputID {
            if headset.isInA2DP {
                AirPodsEventLog.shared.log("Mic went idle (returned to A2DP); applying pending btfo=1 on \(headset.name)")
                pendingDeviceID = 0
                engage(headset: headset)
            } else {
                recomputeState()
            }
            return
        }

        // Output was playing; engage once DeviceIsRunningSomewhere reports it idle.
        if pendingAudioPauseDeviceID == outputID {
            if headset.isOutputRunning {
                cancelAudioPauseRecheck()
            } else {
                scheduleAudioPauseRecheck()
            }
            recomputeState()
            return
        }

        if activeBtfoDeviceID != outputID {
            // Idle, or the user picked a different headset.
            engage(headset: headset)
            return
        }

        if keeperDeferredUntilSCO && headset.isInSCO && !engageInFlight {
            keeperDeferredUntilSCO = false
            if prewarmMic {
                startKeeperForCurrentDevice()
            }
        }

        recoverFromLowStereoIfNeeded(headset)
        recomputeState()
    }

    // MARK: - Core State Machine

    private var isPausedForSystemEvent: Bool {
        (pauseOnSleep && isSleeping) || (pauseOnScreenLock && isScreenLocked) || isIdlePaused
    }

    private func handleToggleChanged() {
        lastFailure = nil
        isIdlePaused = false
        pendingDeviceID = 0
        pendingAudioPauseDeviceID = 0
        cancelAudioPauseRecheck()
        if isEnabled {
            lowStereoRecoveryUsed = false
            engageIfPossible()
        } else {
            disengage(reason: "disabled or unavailable")
        }
    }

    private func handlePrewarmChanged() {
        guard isEnabled, activeBtfoDeviceID != 0 else { return }
        if prewarmMic && micAuthorization() == .authorized {
            startKeeperForCurrentDevice()
        } else {
            keeperDeferredUntilSCO = false
            engine.stopKeeper { [weak self] in
                Self.onMain { self?.isKeeperHolding = false }
            }
        }
    }

    private func engageIfPossible() {
        guard lastFailure == nil, isEnabled, !isPausedForSystemEvent,
              let headset = selectedHeadset, headset.canUseStereoHFP
        else {
            recomputeState()
            return
        }
        engage(headset: headset)
    }

    private func engage(headset: AirPodsBluetoothHeadsetDevice) {
        let outputID = headset.outputDeviceID
        guard outputID != 0, headset.canUseStereoHFP else {
            recomputeState()
            return
        }

        // Already engaged (or engaging) on this device
        if activeBtfoDeviceID == outputID {
            if !engageInFlight && prewarmMic && !isKeeperHolding && headset.isInSCO {
                startKeeperForCurrentDevice()
            }
            recomputeState()
            return
        }

        // Release any previous device first; the engine runs the release before this engage.
        if activeBtfoDeviceID != 0 {
            disengage(reason: "switching devices")
        }

        // Apple only upgrades to 48 kHz High Stereo when output IO is idle at btfo=1
        // (BTUnifiedAudioDevice::SetFormat checks the virtual output device's IO count).
        if headset.isOutputRunning {
            if pendingAudioPauseDeviceID != outputID {
                AirPodsEventLog.shared.log(
                    "Audio is playing on \(headset.name); waiting for playback to pause before btfo=1 so it lands in 48 kHz instead of 24 kHz"
                )
            }
            pendingAudioPauseDeviceID = outputID
            recomputeState()
            return
        }

        pendingDeviceID = 0
        pendingAudioPauseDeviceID = 0
        cancelAudioPauseRecheck()

        let gen = bumpGeneration()
        let inputID = headset.inputDeviceID ?? 0
        activeBtfoDeviceID = outputID
        activeInputDeviceID = inputID
        engageInFlight = true
        keeperDeferredUntilSCO = false
        state = .enabling

        let micAuth = micAuthorization()
        micAuthStatus = micAuth
        let holdInput = prewarmMic && inputID != 0 && micAuth == .authorized

        AirPodsEventLog.shared.log("Engaging High Stereo HFP on \(headset.name) (output=\(outputID), input=\(inputID))")

        engine.engage(outputID: outputID, inputID: inputID, holdInput: holdInput, generation: gen) { [weak self] outcome in
            Self.onMain {
                self?.handleEngageOutcome(outcome, outputID: outputID, generation: gen, wantedKeeper: holdInput)
            }
        }
    }

    private func handleEngageOutcome(
        _ outcome: AirPodsHighStereoEngageOutcome,
        outputID: AudioDeviceID,
        generation gen: UInt64,
        wantedKeeper: Bool
    ) {
        guard gen == opGeneration, activeBtfoDeviceID == outputID else { return }
        engageInFlight = false

        switch outcome {
        case .engaged(let keeperHolding, let reachedSCO):
            isKeeperHolding = keeperHolding
            keeperDeferredUntilSCO = wantedKeeper && !reachedSCO
            refreshDevices()
            for delay in timing.postEngageRefreshDelays {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.opGeneration == gen else { return }
                        self.refreshDevices()
                    }
                }
            }
        case .outputBusy:
            activeBtfoDeviceID = 0
            activeInputDeviceID = 0
            pendingAudioPauseDeviceID = outputID
            refreshDevices()
        case .waitingForA2DP:
            activeBtfoDeviceID = 0
            activeInputDeviceID = 0
            pendingDeviceID = outputID
            AirPodsEventLog.shared.log("Device \(outputID) is already in SCO; waiting for A2DP before setting btfo=1")
            refreshDevices()
        case .failed(let status):
            lastFailure = status
            activeBtfoDeviceID = 0
            activeInputDeviceID = 0
            AirPodsEventLog.shared.log("Engaging High Stereo on device \(outputID) failed (\(status))")
        case .cancelled:
            break
        }
        recomputeState()
    }

    private func disengage(reason: String) {
        bumpGeneration()
        pendingDeviceID = 0
        pendingAudioPauseDeviceID = 0
        cancelAudioPauseRecheck()
        keeperDeferredUntilSCO = false
        engageInFlight = false
        isKeeperHolding = false

        let outputID = activeBtfoDeviceID
        let inputID = activeInputDeviceID
        activeBtfoDeviceID = 0
        activeInputDeviceID = 0

        guard outputID != 0 else {
            engine.stopKeeper {}
            recomputeState()
            return
        }

        AirPodsEventLog.shared.log("Disengaging High Stereo HFP on device \(outputID) (\(reason))")
        releasesInFlight += 1
        engine.release(outputID: outputID, inputID: inputID, reason: reason) { [weak self] in
            Self.onMain {
                guard let self else { return }
                self.releasesInFlight -= 1
                self.refreshDevices()
            }
        }
        recomputeState()
    }

    private func startKeeperForCurrentDevice() {
        let outputID = activeBtfoDeviceID
        guard outputID != 0, let inputID = selectedHeadset?.inputDeviceID, inputID != 0 else {
            return
        }
        let auth = micAuthorization()
        micAuthStatus = auth
        switch auth {
        case .authorized:
            let gen = opGeneration
            engine.startKeeper(outputID: outputID, inputID: inputID) { [weak self] held in
                Self.onMain {
                    guard let self, self.opGeneration == gen else { return }
                    self.isKeeperHolding = held
                }
            }
        case .notDetermined:
            isKeeperHolding = false
        case .denied, .restricted:
            AirPodsEventLog.shared.log("AirPodsInputKeeper skipped: microphone permission not granted (btfo=1 still active)")
            isKeeperHolding = false
        @unknown default:
            break
        }
    }

    private func handleInputDeviceDied(_ deadID: AudioDeviceID) {
        isKeeperHolding = false
        if activeBtfoDeviceID != 0, activeInputDeviceID == deadID {
            disengage(reason: "input device died")
        } else {
            refreshDevices()
        }
    }

    // MARK: - Output-idle gating and 24 kHz recovery

    private func scheduleAudioPauseRecheck() {
        guard audioPauseRecheck == nil else { return }
        let delay = timing.audioPauseRecheckDelay
        audioPauseRecheck = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.audioPauseRecheck = nil
            guard self.isEnabled, !self.isPausedForSystemEvent,
                  let headset = self.selectedHeadset,
                  headset.outputDeviceID == self.pendingAudioPauseDeviceID,
                  !headset.isOutputRunning
            else { return }
            // The engine re-checks output IO on hardwareQueue right before btfo=1.
            AirPodsEventLog.shared.log("Playback paused on \(headset.name); engaging 48 kHz High Stereo")
            self.engage(headset: headset)
        }
    }

    private func cancelAudioPauseRecheck() {
        audioPauseRecheck?.cancel()
        audioPauseRecheck = nil
    }

    /// If btfo=1 still landed in 24 kHz Low Stereo (output started between our check and Apple's),
    /// cycle once per enable: release -> wait for 'tacl' -> re-engage while output is idle.
    private func recoverFromLowStereoIfNeeded(_ headset: AirPodsBluetoothHeadsetDevice) {
        guard headset.isLowStereo, !engageInFlight, releasesInFlight == 0 else { return }

        if lowStereoLoggedForGeneration != opGeneration {
            lowStereoLoggedForGeneration = opGeneration
            AirPodsEventLog.shared.log(
                "\(headset.name) settled in \(headset.formattedSampleRate) Low Stereo, not 48 kHz: BTAudioHALPlugin skips the High Stereo upgrade when output IO is running at btfo=1"
                    + (lowStereoRecoveryUsed ? "; automatic recovery already used this session" : "")
            )
        }
        guard !lowStereoRecoveryUsed else { return }
        if headset.isOutputRunning {
            return
        }
        lowStereoRecoveryUsed = true
        AirPodsEventLog.shared.log("Output is idle; cycling btfo 1 -> 0 -> 1 on \(headset.name) to recover 48 kHz")
        disengage(reason: "recovering from 24 kHz Low Stereo")
        engage(headset: headset)
    }

    private func recomputeState() {
        if isEnabled, let lastFailure { state = .failed(lastFailure); return }
        guard isEnabled else {
            state = releasesInFlight > 0 ? .disabling : .off
            return
        }
        guard let headset = selectedHeadset, headset.canUseStereoHFP else {
            state = .noSupportedDevice
            return
        }

        if !isEnabled {
            state = releasesInFlight > 0 ? .disabling : .off
            return
        }

        if pauseOnSleep && isSleeping {
            state = .pausedForIdleOrLock(reason: "Sleep")
            return
        }

        if pauseOnScreenLock && isScreenLocked {
            state = .pausedForIdleOrLock(reason: "Locked")
            return
        }

        if isIdlePaused {
            state = .pausedForIdleOrLock(reason: "Idle")
            return
        }

        if pendingDeviceID == headset.outputDeviceID {
            state = .pendingMicReset
            return
        }

        if pendingAudioPauseDeviceID == headset.outputDeviceID {
            state = .pendingAudioPause
            return
        }

        if activeBtfoDeviceID == headset.outputDeviceID {
            if engageInFlight {
                state = .enabling
            } else if headset.isHighStereo {
                state = .activeHighStereo
            } else if headset.isInSCO {
                state = .activeLowOrDegraded(sampleRate: headset.nominalSampleRate)
            } else {
                // A successful property write is not a confirmed Bluetooth
                // transition. The engine already finished its bounded wait;
                // retain the request so a late SCO notification can complete it.
                state = .awaitingProfile
            }
            return
        }

        state = releasesInFlight > 0 ? .enabling : .off
    }

    private nonisolated static func makeHardwareQueue() -> DispatchQueue {
        DispatchQueue(label: "com.vorssaint.airpods.hardwareOps", qos: .userInitiated)
    }

    private nonisolated static func makeListenerQueue() -> DispatchQueue {
        DispatchQueue(label: "com.vorssaint.airpods.deviceListeners", qos: .userInitiated)
    }

    @discardableResult
    private func bumpGeneration() -> UInt64 {
        opGeneration &+= 1
        engine.noteRequest(generation: opGeneration)
        return opGeneration
    }

    /// Hops to the main actor in FIFO order, so engine completions apply in the order the engine ran them.
    private nonisolated static func onMain(_ body: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated(body)
        }
    }

    // MARK: - Lifecycle

    private func installLifecycleObservers() {
        let ws = workspaceNotifications
        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.isSleeping = true
                    if self.pauseOnSleep && self.activeBtfoDeviceID != 0 {
                        self.disengage(reason: "system sleep")
                    } else {
                        self.recomputeState()
                    }
                }
            }
        )
        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.isSleeping = false
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    // Device IDs can change across sleep; the fresh scan re-engages if enabled.
                    self.refreshDevices()
                }
            }
        )

        let dnc = lockNotifications
        distributedObservers.append(
            dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.isScreenLocked = true
                    if self.pauseOnScreenLock && self.activeBtfoDeviceID != 0 {
                        self.disengage(reason: "screen locked")
                    } else {
                        self.recomputeState()
                    }
                }
            }
        )
        distributedObservers.append(
            dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.isScreenLocked = false
                    self.isIdlePaused = false
                    self.refreshDevices()
                }
            }
        )
    }

    private func startIdleTimer() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkUserIdle()
            }
        }
    }

    func checkUserIdle() {
        let authorization = micAuthorization()
        if micAuthStatus != authorization {
            micAuthStatus = authorization
            handlePrewarmChanged()
        }
        guard isEnabled, idleTimeout != .never else {
            if isIdlePaused {
                isIdlePaused = false
                refreshDevices()
            }
            return
        }

        let idleSeconds = userIdleSeconds()
        let limitSeconds = Double(idleTimeout.rawValue * 60)

        if idleSeconds >= limitSeconds {
            guard activeBtfoDeviceID != 0 else { return }
            if deferReleaseWhilePlaying,
               let headset = selectedHeadset,
               headset.isOutputRunning {
                AirPodsEventLog.shared.log("Idle timeout reached, deferring Stereo HFP release while audio is playing")
                return
            }
            isIdlePaused = true
            disengage(reason: "user idle \(idleTimeout.label)")
        } else if isIdlePaused && idleSeconds < 30.0 {
            AirPodsEventLog.shared.log("User activity resumed; re-engaging High Stereo HFP")
            isIdlePaused = false
            refreshDevices()
        }
    }

    private static func currentUserIdleSeconds() -> TimeInterval {
        let events: [CGEventType] = [
            .keyDown,
            .mouseMoved,
            .leftMouseDown,
            .rightMouseDown,
            .scrollWheel,
            .flagsChanged
        ]
        var minSeconds = TimeInterval.greatestFiniteMagnitude
        for type in events {
            let secs = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type)
            if secs < minSeconds {
                minSeconds = secs
            }
        }
        return minSeconds == .greatestFiniteMagnitude ? 0 : minSeconds
    }
}

/// CoreAudio property listeners that trigger rescans. Confined to the controller's `discoveryQueue`,
/// since adding and removing listeners are blocking CoreAudio calls.
private final class AirPodsDeviceListenerRegistry: @unchecked Sendable {
    private let hardware: AirPodsBluetoothAudioHardwareProviding
    private let listenerQueue: DispatchQueue
    /// Set once on the main actor before any listener is installed.
    var onChange: (@Sendable () -> Void)?

    private var systemListeners: [AirPodsCoreAudioListenerToken] = []
    private var deviceListeners: [AirPodsCoreAudioListenerToken] = []
    private var observedOutputID: AudioDeviceID = 0
    private var observedInputID: AudioDeviceID = 0

    init(hardware: AirPodsBluetoothAudioHardwareProviding, listenerQueue: DispatchQueue) {
        self.hardware = hardware
        self.listenerQueue = listenerQueue
    }

    func removeAll() {
        (systemListeners + deviceListeners).forEach { $0.invalidate() }
        systemListeners.removeAll()
        deviceListeners.removeAll()
        observedOutputID = 0
        observedInputID = 0
    }

    func installSystemListeners() {
        let sysObj = AudioObjectID(kAudioObjectSystemObject)
        for sel in [
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice
        ] {
            if let token = addListener(objectID: sysObj, selector: sel) {
                systemListeners.append(token)
            }
        }
    }

    func observe(_ headset: AirPodsBluetoothHeadsetDevice?) {
        let outID = headset?.outputDeviceID ?? 0
        let inID = headset?.inputDeviceID ?? 0
        if outID == observedOutputID && inID == observedInputID {
            return
        }

        deviceListeners.forEach { $0.invalidate() }
        deviceListeners.removeAll()
        observedOutputID = outID
        observedInputID = inID

        if outID != 0 {
            for sel in [
                AirPodsBluetoothAudioProperty.currentAudioProfile,
                kAudioDevicePropertyNominalSampleRate,
                kAudioDevicePropertyDeviceIsRunningSomewhere,
                kAudioDevicePropertyDeviceIsAlive
            ] {
                if let token = addListener(objectID: outID, selector: sel) {
                    deviceListeners.append(token)
                }
            }
        }

        if inID != 0 && inID != outID,
           let token = addListener(objectID: inID, selector: kAudioDevicePropertyDeviceIsRunningSomewhere) {
            deviceListeners.append(token)
        }
    }

    private func addListener(objectID: AudioObjectID, selector: AudioObjectPropertySelector) -> AirPodsCoreAudioListenerToken? {
        let address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return hardware.addPropertyListener(objectID: objectID, address: address, queue: listenerQueue) { [weak self] in
            self?.onChange?()
        }
    }
}
