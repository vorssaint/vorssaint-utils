// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Test hardware adapted from Airband, Copyright (c) 2026 Kaeden Murphy (MIT).
// See Resources/Licenses/Airband.txt.

import AVFoundation
import CoreAudio
import Foundation
import AppKit

/// A fake AirPods pair that reproduces the BTAudioHALPlugin behaviors Airband has to work around:
/// - btfo=1 while output IO is running lands in 24 kHz Low Stereo instead of 48 kHz High Stereo.
/// - btfo=0 is ignored while the input shim still has IO running.
/// - btfo=1 is ignored while already in 'tsco'.
/// - 'avcp' changes asynchronously after btfo writes.
/// It also records any hardware call made on the main thread.
final class AirPodsTestHardware: AirPodsBluetoothAudioHardwareProviding, @unchecked Sendable {
    static let outputID: AudioDeviceID = 200
    static let inputID: AudioDeviceID = 201

    private let lock = NSLock()
    private let linkQueue = DispatchQueue(label: "test.scriptedHeadset.link")

    private var profile: AirPodsBluetoothAudioProfile = .a2dp
    private var sampleRate: Double = 48_000
    private var outputRunning = false
    private var inputRunning = false
    private var events: [String] = []
    private var listeners: [@Sendable () -> Void] = []
    private var mainThreadCalls: [String] = []
    private var discoveryCount = 0

    var connected = true
    var supported = true
    var isDefaultOutput = true
    var writeError: OSStatus = noErr
    var deferSCOConfirmation = false
    var scoDelay: TimeInterval = 0.05
    var a2dpDelay: TimeInterval = 0.05
    var inputStopDelay: TimeInterval = 0.04
    var discoveryDelay: TimeInterval = 0
    /// Number of upcoming btfo=1 writes that land in 24 kHz regardless of output IO.
    var forcedLowStereoEngages = 0

    // MARK: Test controls and inspection

    var recordedEvents: [String] { lock.withLock { events } }
    var btfoWrites: [UInt32] {
        recordedEvents.compactMap { $0 == "btfo=1" ? 1 : ($0 == "btfo=0" ? 0 : nil) }
    }
    var currentSampleRate: Double { lock.withLock { sampleRate } }
    var callsOnMainThread: [String] { lock.withLock { mainThreadCalls } }
    var discoveries: Int { lock.withLock { discoveryCount } }

    func record(_ event: String) {
        lock.withLock { events.append(event) }
    }

    var profileName: String {
        lock.withLock { AirPodsBluetoothAudioProfile.fourCCString(profile.rawValue) }
    }

    func confirmSCO() {
        lock.withLock { profile = .sco; sampleRate = 48_000 }
        fireListeners()
    }

    func reconnect() {
        lock.withLock { connected = true; profile = .a2dp; sampleRate = 48_000; inputRunning = false }
        fireListeners()
    }

    func setOutputRunning(_ running: Bool) {
        lock.withLock { outputRunning = running }
        fireListeners()
    }

    func setInputRunning(_ running: Bool) {
        lock.withLock { inputRunning = running }
    }

    /// IO stops asynchronously after AudioDeviceStop, like the real input shim's IO count.
    func stopInputSoon() {
        linkQueue.asyncAfter(deadline: .now() + inputStopDelay) { [self] in
            setInputRunning(false)
            fireListeners()
        }
    }

    func fireListeners() {
        let blocks = lock.withLock { listeners }
        for block in blocks { block() }
    }

    private func touch(_ name: String) {
        if Thread.isMainThread {
            lock.withLock { mainThreadCalls.append(name) }
        }
    }

    // MARK: AirPodsBluetoothAudioHardwareProviding

    func allDevices() -> [AudioDeviceID] { touch("allDevices"); return [Self.outputID, Self.inputID] }
    func defaultOutputDeviceID() -> AudioDeviceID { touch("defaultOutputDeviceID"); return Self.outputID }
    func defaultInputDeviceID() -> AudioDeviceID { touch("defaultInputDeviceID"); return Self.inputID }
    func isAlive(_ deviceID: AudioDeviceID) -> Bool { touch("isAlive"); return connected }

    func isRunningSomewhere(_ deviceID: AudioDeviceID) -> Bool {
        touch("isRunningSomewhere")
        return lock.withLock { deviceID == Self.outputID ? outputRunning : inputRunning }
    }

    func transportType(_ deviceID: AudioDeviceID) -> UInt32? { touch("transportType"); return kAudioDeviceTransportTypeBluetooth }
    func deviceName(_ deviceID: AudioDeviceID) -> String? { touch("deviceName"); return "Test AirPods Pro" }
    func deviceUID(_ deviceID: AudioDeviceID) -> String? {
        touch("deviceUID")
        return deviceID == Self.outputID ? "TEST:output" : "TEST:input"
    }
    func nominalSampleRate(_ deviceID: AudioDeviceID) -> Double { touch("nominalSampleRate"); return currentSampleRate }
    func streamCount(_ deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int { touch("streamCount"); return 1 }
    func relatedDevices(_ deviceID: AudioDeviceID) -> [AudioDeviceID] { touch("relatedDevices"); return [Self.inputID] }
    func stereoHFPSupported(_ deviceID: AudioDeviceID) -> Bool { touch("stereoHFPSupported"); return true }
    func stereoHFPEnabled(_ deviceID: AudioDeviceID) -> Bool { touch("stereoHFPEnabled"); return true }
    func isFormatSettable(_ deviceID: AudioDeviceID) -> Bool { touch("isFormatSettable"); return true }

    func currentAudioProfile(_ deviceID: AudioDeviceID) -> UInt32? {
        touch("currentAudioProfile")
        return lock.withLock { profile.rawValue }
    }

    @discardableResult
    func setBluetoothFormat(_ deviceID: AudioDeviceID, format: UInt32) -> OSStatus {
        touch("setBluetoothFormat")
        if writeError != noErr { return writeError }
        record("btfo=\(format)")
        if format == AirPodsBluetoothAudioProperty.formatStereoHFP {
            let (alreadySCO, lowStereo): (Bool, Bool) = lock.withLock {
                if profile == .sco { return (true, false) }
                let forced = forcedLowStereoEngages > 0
                if forced { forcedLowStereoEngages -= 1 }
                return (false, outputRunning || forced)
            }
            if alreadySCO {
                record("btfo=1 ignored (already tsco)")
                return noErr
            }
            if deferSCOConfirmation { return noErr }
            linkQueue.asyncAfter(deadline: .now() + scoDelay) { [self] in
                lock.withLock {
                    profile = .sco
                    sampleRate = lowStereo ? 24_000 : 48_000
                    events.append("avcp=tsco")
                }
                fireListeners()
            }
        } else {
            if lock.withLock({ inputRunning }) {
                record("btfo=0 ignored (input IO running)")
                return noErr
            }
            linkQueue.asyncAfter(deadline: .now() + a2dpDelay) { [self] in
                lock.withLock {
                    profile = .a2dp
                    sampleRate = 48_000
                    events.append("avcp=tacl")
                }
                fireListeners()
            }
        }
        return noErr
    }

    func getVirtualMainVolume(_ deviceID: AudioDeviceID) -> Float? { touch("getVirtualMainVolume"); return 0.5 }
    func hasSettableVirtualMainVolume(_ deviceID: AudioDeviceID) -> Bool { touch("hasSettableVirtualMainVolume"); return true }
    func hasSettableVolume(_ deviceID: AudioDeviceID, element: AudioObjectPropertyElement) -> Bool { touch("hasSettableVolume"); return true }
    func getChannelVolume(_ deviceID: AudioDeviceID, element: AudioObjectPropertyElement) -> Float? { touch("getChannelVolume"); return 0.5 }
    func setChannelVolume(_ deviceID: AudioDeviceID, element: AudioObjectPropertyElement, volume: Float) -> OSStatus {
        touch("setChannelVolume")
        return noErr
    }
    func setVirtualMainVolume(_ deviceID: AudioDeviceID, volume: Float) -> OSStatus { touch("setVirtualMainVolume"); return noErr }

    func addPropertyListener(
        objectID: AudioObjectID,
        address: AudioObjectPropertyAddress,
        queue: DispatchQueue,
        block: @escaping @Sendable () -> Void
    ) -> AirPodsCoreAudioListenerToken? {
        touch("addPropertyListener")
        lock.withLock { listeners.append(block) }
        return nil
    }

    func discoverBluetoothHeadsets() -> [AirPodsBluetoothHeadsetDevice] {
        touch("discoverBluetoothHeadsets")
        if discoveryDelay > 0 {
            Thread.sleep(forTimeInterval: discoveryDelay)
        }
        return lock.withLock {
            discoveryCount += 1
            guard connected else { return [] }
            return [AirPodsBluetoothHeadsetDevice(
                outputDeviceID: Self.outputID,
                inputDeviceID: Self.inputID,
                name: "Test AirPods Pro",
                outputUID: "TEST:output",
                transportType: kAudioDeviceTransportTypeBluetooth,
                stereoHFPSupported: supported,
                stereoHFPEnabled: true,
                formatSettable: true,
                currentProfileRaw: profile.rawValue,
                nominalSampleRate: sampleRate,
                isOutputRunning: outputRunning,
                isInputRunning: inputRunning,
                isDefaultOutput: isDefaultOutput
            )]
        }
    }
}

final class AirPodsTestKeeper: AirPodsInputKeeperControlling, @unchecked Sendable {
    private let hardware: AirPodsTestHardware
    private let lock = NSLock()
    private var holding = false

    var onDeviceDied: (@Sendable (AudioDeviceID) -> Void)?

    init(hardware: AirPodsTestHardware) {
        self.hardware = hardware
    }

    var isHolding: Bool { lock.withLock { holding } }

    func startHolding(inputDeviceID: AudioDeviceID) -> Bool {
        if lock.withLock({ holding }) { return true }
        hardware.record("keeper.start(avcp=\(hardware.profileName))")
        hardware.setInputRunning(true)
        lock.withLock { holding = true }
        return true
    }

    func stopHolding() {
        let wasHolding = lock.withLock {
            let was = holding
            holding = false
            return was
        }
        guard wasHolding else { return }
        hardware.record("keeper.stop")
        hardware.stopInputSoon()
    }
}

enum AirPodsStereoTests {
    static func run(_ suite: TestSuite) {
        func spin(_ seconds: TimeInterval = 0.08) {
            RunLoop.current.run(until: Date().addingTimeInterval(seconds))
        }
        func wait(_ message: String, _ predicate: () -> Bool) {
            let deadline = Date().addingTimeInterval(4)
            while !predicate(), Date() < deadline { spin(0.01) }
            suite.expect(predicate(), message)
        }
        func scenario(platform: Bool = true, authorization: AVAuthorizationStatus = .authorized, lifecycle: Bool = false, center: NotificationCenter = NotificationCenter(), idle: @escaping () -> TimeInterval = { 0 }, auth: (() -> AVAuthorizationStatus)? = nil, _ body: (AirPodsStereoService, AirPodsTestHardware, AirPodsTestKeeper, UserDefaults) -> Void) {
            let name = "AirPodsStereoTests.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: name)!
            // register(defaults:) shares NSRegistrationDomain with other suites
            // in this process. Seed only this scenario's persistent domain.
            for key in [DefaultsKey.airPodsStereoEnabled, DefaultsKey.airPodsInstantMic,
                        DefaultsKey.airPodsPauseOnSleep, DefaultsKey.airPodsPauseOnLock,
                        DefaultsKey.airPodsKeepPlaying, DefaultsKey.airPodsIdleMinutes, DefaultsKey.airPodsOutputUID] {
                defaults.set(Defaults.registeredDefaults[key], forKey: key)
            }
            defaults.set(true, forKey: AppFeature.airPodsStereo.availabilityKey)
            let hardware = AirPodsTestHardware()
            let keeper = AirPodsTestKeeper(hardware: hardware)
            var volume = AirPodsStereoHFPTransitionConfig.default
            volume.fadeOutDuration = 0.005
            volume.fadeOutSteps = 1
            volume.postFadeOutSettle = 0
            volume.entryFadeInDuration = 0.005
            volume.entrySettleDelay = 0.02
            volume.rebalanceCheckDelays = []
            volume.idleEntryReassertDelays = []
            var timing = AirPodsHighStereoTimingConfig.default
            timing.audioPauseRecheckDelay = 0.01
            timing.postEngageRefreshDelays = []
            let controller = AirPodsStereoService(
                hardware: hardware, inputKeeper: keeper, defaults: defaults,
                timing: timing, volumeConfig: volume, micAuthorization: { auth?() ?? authorization },
                platformSupported: { platform }, userIdleSeconds: idle, integratesWithSystem: lifecycle,
                workspaceNotifications: center, lockNotifications: center)
            body(controller, hardware, keeper, defaults)
            controller.shutdownForTermination()
            spin()
            defaults.removePersistentDomain(forName: name)
        }
        func enable(_ service: AirPodsStereoService, _ defaults: UserDefaults, _ value: Bool = true) {
            defaults.set(value, forKey: DefaultsKey.airPodsStereoEnabled)
            service.syncWithPreferences()
        }

        scenario { service, hardware, keeper, defaults in
            service.syncWithPreferences()
            spin()
            suite.expect(hardware.discoveries == 0 && hardware.btfoWrites.isEmpty,
                         "disabled feature performs no discovery or profile writes")
            suite.expect(!keeper.isHolding, "instant mic starts off")
            hardware.setOutputRunning(true)
            enable(service, defaults)
            wait("playing output defers engagement") { service.state == .pendingAudioPause }
            for _ in 0..<20 { hardware.fireListeners() }
            spin()
            suite.expect(hardware.btfoWrites.isEmpty, "listener storms never force a handoff during playback")
            hardware.setOutputRunning(false)
            wait("a playback pause engages 48 kHz") { service.state == .activeHighStereo }
            suite.expect(hardware.btfoWrites == [1] && !keeper.isHolding,
                         "stereo works without holding the microphone")
            suite.expect(hardware.callsOnMainThread.isEmpty, "all CoreAudio access stays off main")
            enable(service, defaults, false)
            wait("disable releases the profile") { hardware.btfoWrites == [1, 0] }
            spin(0.2)
            let scans = hardware.discoveries
            hardware.fireListeners()
            service.refreshDevices()
            spin()
            suite.expect(hardware.discoveries == scans, "disabled feature ignores callbacks and stops discovery")
        }

        scenario { service, hardware, keeper, defaults in
            defaults.set(true, forKey: DefaultsKey.airPodsInstantMic)
            enable(service, defaults)
            wait("mic warm-up engages after SCO") { service.isKeeperHolding }
            let initialEvents = hardware.recordedEvents
            let profile = initialEvents.firstIndex(of: "avcp=tsco")
            let start = initialEvents.firstIndex(of: "keeper.start(avcp=tsco)")
            suite.expect(profile != nil && start != nil && profile! < start!,
                         "input is not started before Bluetooth profile reconfiguration finishes")
            enable(service, defaults, false)
            enable(service, defaults)
            wait("rapid off/on completes release before re-engaging") {
                hardware.btfoWrites == [1, 0, 1] && service.isKeeperHolding
            }
            suite.expect(!hardware.recordedEvents.contains { $0.contains("ignored") },
                         "release waits for input idle and A2DP before the next engage")
            defaults.set(false, forKey: DefaultsKey.airPodsInstantMic)
            service.syncWithPreferences()
            wait("disabling mic warm-up releases its IOProc") { !keeper.isHolding }
            suite.expect(hardware.btfoWrites == [1, 0, 1], "warm-up toggle preserves active stereo")
            service.shutdownForTermination()
            suite.expect(hardware.btfoWrites == [1, 0, 1, 0] && !keeper.isHolding,
                         "termination synchronously releases the active profile and IOProc")
        }

        scenario { service, hardware, keeper, defaults in
            defaults.set(true, forKey: DefaultsKey.airPodsInstantMic)
            hardware.scoDelay = 0.2
            enable(service, defaults)
            wait("engagement is in flight") { hardware.btfoWrites == [1] }
            defaults.set(false, forKey: DefaultsKey.airPodsInstantMic)
            service.syncWithPreferences()
            wait("engagement survives an in-flight warm-up disable") { service.state == .activeHighStereo }
            spin()
            suite.expect(!keeper.isHolding && !service.isKeeperHolding,
                         "in-flight completion cannot resurrect a disabled input hold")
        }

        scenario { service, hardware, _, defaults in
            hardware.supported = false
            enable(service, defaults)
            wait("unsupported headset is rejected") { service.state == .noSupportedDevice }
            suite.expect(hardware.btfoWrites.isEmpty, "unsupported hardware never receives private property writes")
            hardware.supported = true
            hardware.isDefaultOutput = false
            service.refreshDevices()
            spin()
            suite.expect(hardware.btfoWrites.isEmpty, "automatic mode never captures a non-default headset")
            defaults.set("TEST:output", forKey: DefaultsKey.airPodsOutputUID)
            service.syncWithPreferences()
            wait("an explicit headset can be selected") { service.state == .activeHighStereo }
            defaults.set("offline-headset", forKey: DefaultsKey.airPodsOutputUID)
            service.syncWithPreferences()
            wait("unavailable saved headset releases the previous profile") { hardware.btfoWrites == [1, 0] }
            suite.expect(service.selectedHeadset == nil, "missing pinned headset does not silently select a different one")
        }

        scenario { service, hardware, _, defaults in
            hardware.forcedLowStereoEngages = 2
            enable(service, defaults)
            wait("low stereo recovery cycles once") { hardware.btfoWrites == [1, 0, 1] }
            spin(0.3)
            for _ in 0..<10 { hardware.fireListeners() }
            spin(0.2)
            suite.expect(hardware.btfoWrites == [1, 0, 1], "degraded stereo cannot trigger a recovery loop")
        }

        scenario { service, hardware, _, defaults in
            hardware.discoveryDelay = 0.15
            enable(service, defaults)
            enable(service, defaults, false)
            spin(0.3)
            suite.expect(hardware.btfoWrites.isEmpty && service.headsets.isEmpty,
                         "a late discovery after disabling cannot re-engage or republish devices")
            hardware.discoveryDelay = 0
            enable(service, defaults)
            wait("a new lifetime can discover and engage") { service.state == .activeHighStereo }
            defaults.set(false, forKey: AppFeature.airPodsStereo.availabilityKey)
            service.syncWithPreferences()
            wait("uninstalling releases stereo") { hardware.btfoWrites == [1, 0] }
            suite.expect(defaults.bool(forKey: DefaultsKey.airPodsStereoEnabled),
                         "uninstall preserves the dormant user enable preference")
        }

        scenario { service, hardware, _, defaults in
            hardware.writeError = kAudioHardwareIllegalOperationError
            enable(service, defaults)
            wait("a failed format request is visible") { service.state == .failed(kAudioHardwareIllegalOperationError) }
            let scans = hardware.discoveries
            hardware.fireListeners()
            spin()
            suite.expect(hardware.discoveries <= scans + 2, "a format failure cannot cause a busy retry loop")
        }

        scenario(platform: false) { service, hardware, _, defaults in
            enable(service, defaults)
            spin()
            suite.expect(hardware.discoveries == 0 && hardware.btfoWrites.isEmpty,
                         "unsupported operating systems never start CoreAudio work")
            suite.expect(defaults.bool(forKey: DefaultsKey.airPodsStereoEnabled),
                         "platform gating preserves a restored preference")
        }

        scenario(authorization: .denied) { service, hardware, keeper, defaults in
            defaults.set(true, forKey: DefaultsKey.airPodsInstantMic)
            enable(service, defaults)
            wait("denied mic access still allows profile control") { service.state == .activeHighStereo }
            suite.expect(!keeper.isHolding && service.micAuthStatus == .denied,
                         "microphone denial never starts an input hold")
            hardware.connected = false
            hardware.fireListeners()
            wait("disconnect clears the active device") { service.selectedHeadset == nil }
            suite.expect(!keeper.isHolding, "disconnect releases any input hold")
            hardware.reconnect()
            wait("reconnection re-engages without a settings change") { hardware.btfoWrites.count >= 2 }
        }

        let lifecycleCenter = NotificationCenter()
        scenario(lifecycle: true, center: lifecycleCenter) { service, hardware, keeper, defaults in
            defaults.set(true, forKey: DefaultsKey.airPodsInstantMic)
            enable(service, defaults)
            wait("sleep scenario starts active") { service.isKeeperHolding }
            lifecycleCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
            wait("sleep releases stereo and the input hold") {
                hardware.btfoWrites == [1, 0] && !keeper.isHolding
            }
            spin(0.2)
            lifecycleCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
            wait("wake rescans and re-engages") {
                hardware.btfoWrites == [1, 0, 1] && service.isKeeperHolding
            }
            defaults.set(true, forKey: DefaultsKey.airPodsPauseOnLock)
            service.syncWithPreferences()
            lifecycleCenter.post(name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
            wait("screen lock follows its opt-in pause setting") { hardware.btfoWrites == [1, 0, 1, 0] }
            lifecycleCenter.post(name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
            wait("unlock resumes stereo") { hardware.btfoWrites == [1, 0, 1, 0, 1] }
        }

        var idleSeconds: TimeInterval = 0
        scenario(idle: { idleSeconds }) { service, hardware, keeper, defaults in
            defaults.set(true, forKey: DefaultsKey.airPodsInstantMic)
            enable(service, defaults)
            wait("idle scenario starts active") { service.isKeeperHolding }
            idleSeconds = 601
            hardware.setOutputRunning(true)
            service.refreshDevices()
            spin()
            service.checkUserIdle()
            suite.expect(hardware.btfoWrites == [1], "playback defers the configured idle pause")
            hardware.setOutputRunning(false)
            service.refreshDevices()
            spin()
            service.checkUserIdle()
            wait("idle pause releases the input and profile") { hardware.btfoWrites == [1, 0] && !keeper.isHolding }
            idleSeconds = 0
            service.checkUserIdle()
            wait("activity resumes stereo after idle pause") { hardware.btfoWrites == [1, 0, 1] && service.isKeeperHolding }
        }

        var authorization: AVAuthorizationStatus = .authorized
        scenario(auth: { authorization }) { service, hardware, keeper, defaults in
            defaults.set(true, forKey: DefaultsKey.airPodsInstantMic)
            enable(service, defaults)
            wait("permission-revocation scenario starts active") { service.isKeeperHolding }
            authorization = .denied
            service.syncWithPreferences()
            wait("permission revocation releases the input hold") { !keeper.isHolding }
            suite.expect(hardware.btfoWrites == [1], "permission revocation preserves profile control")
            authorization = .authorized
            service.syncWithPreferences()
            wait("granting permission again resumes optional mic warm-up") { service.isKeeperHolding }
        }

        scenario { service, hardware, keeper, defaults in
            hardware.deferSCOConfirmation = true
            enable(service, defaults)
            wait("an accepted but unconfirmed switch leaves the transient Switching state") {
                service.state == .awaitingProfile
            }
            suite.expect(!service.state.isTransitioning && !service.state.isActivelyEngaged,
                         "48 kHz A2DP is not presented as confirmed active Stereo HFP")
            suite.expect(hardware.btfoWrites == [1] && !keeper.isHolding,
                         "waiting for confirmation neither loops requests nor opens the microphone")
            for _ in 0..<10 { hardware.fireListeners() }
            spin()
            suite.expect(service.state == .awaitingProfile && hardware.btfoWrites == [1],
                         "listener callbacks do not restart a completed confirmation wait")
            hardware.confirmSCO()
            wait("a late Bluetooth confirmation resolves the waiting status") { service.state == .activeHighStereo }
        }

        // One permission applies only to the optional input hold.
        let active: (Bool) -> [AppFeature] = { warm in
            AppFeature.activeFeatures(using: .microphone, isAvailable: { $0 == .airPodsStereo },
                                      boolFor: { $0 == DefaultsKey.airPodsStereoEnabled || (warm && $0 == DefaultsKey.airPodsInstantMic) },
                                      stringFor: { _ in nil })
        }
        suite.expect(active(false).isEmpty && active(true) == [.airPodsStereo],
                     "microphone permission is attributed only while warm-up is enabled")
        suite.expect(!AppFeature.airPodsStereo.installedByDefault,
                     "an update never silently installs the feature")
        suite.expect(AppFeature.airPodsStereo.group == .sound
            && AppFeature.airPodsStereo.settingsDestination == FeatureSettingsDestination(.general, sectionAnchor: .airPodsStereo),
                     "the feature belongs in the Sound settings group")
        let backup = SettingsBackupSupport.exportKeys()
        for key in [DefaultsKey.airPodsStereoEnabled, DefaultsKey.airPodsInstantMic,
                    DefaultsKey.airPodsIdleMinutes, DefaultsKey.airPodsKeepPlaying,
                    DefaultsKey.airPodsPauseOnSleep, DefaultsKey.airPodsPauseOnLock, DefaultsKey.airPodsOutputUID] {
            suite.expect(backup.contains(key), "settings backup includes \(key)")
        }
        for language in AppLanguage.allCases {
            LocalizationTests.check(AirPodsStereoStrings.localized(language), against: AirPodsStereoStrings.enUS,
                                    name: "AirPods stereo \(language)", suite: suite)
        }
    }
}
