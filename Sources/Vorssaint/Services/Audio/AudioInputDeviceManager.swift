// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AudioToolbox
import Combine
import CoreAudio
import Foundation

struct MixerInputDevice: Identifiable, Equatable {
    let id: String
    let uid: String
    let name: String
    let isDefault: Bool
    let priorityTier: MixerRoutingSupport.PriorityTier
    fileprivate let audioObjectID: AudioObjectID
}

/// Keeps Vorssaint's preferred microphone in sync with macOS' global input.
/// This is intentionally separate from the per-app output mixer: selecting a
/// microphone changes the system default input, without taps or audio capture.
final class AudioInputDeviceManager: ObservableObject {
    static let shared = AudioInputDeviceManager()

    @Published private(set) var inputDevices: [MixerInputDevice] = []
    @Published private(set) var preferredInputDeviceUID: String?
    @Published private(set) var currentInputDeviceUID: String?
    @Published private(set) var effectiveInputDeviceUID: String?
    @Published private(set) var inputVolume: Double?
    @Published private(set) var preferredUnavailable = false
    @Published private(set) var lastError: String?
    /// Opt-in: while enabled, a change to the locked microphone's input gain
    /// made outside Vorssaint is put back to the saved level.
    @Published private(set) var inputVolumeLockEnabled = false
    @Published private(set) var inputVolumeLockDeviceUID: String?
    /// The locked microphone kept refusing the saved level, so enforcement
    /// stopped until the level, the lock or the device changes.
    @Published private(set) var inputVolumeLockFailed = false

    private var listenerInstalled = false
    /// Stored so stop() can remove the HAL listeners when the mixer leaves
    /// the hub.
    private var globalListeners: [AudioObjectPropertySelector] = []
    private var volumeDeviceID: AudioObjectID?
    private var volumeListenerAddresses: [AudioObjectPropertyAddress] = []
    private var volumeRefreshGeneration = 0
    /// Restores of the locked level in a row that did not read back as the
    /// saved level. Bounded so an ignored or rounded write cannot loop.
    private var lockRestoreAttempts = 0
    private var lockRestorePending = false
    /// The last restore did not read back on every control it wrote. The mean
    /// of the channels can still match the saved level, so it is not enough.
    private var lockRestoreUnverified = false
    /// Guarded by `volumeWriteLock`. A new saved level or turning the lock
    /// off invalidates a restore that is still waiting for the audio queue.
    private var lockWriteGeneration = 0
    private let volumeWriteLock = NSLock()
    private var volumeWriteLifetime = UUID()
    private var applyingPreferred = false
    private var refreshPending = false
    private var lastListenerRefreshAt: CFAbsoluteTime = 0
    /// Same arbitration as the mixer: the device sweep reads the audio HAL off
    /// the main thread, one reader at a time, and a sweep the manager no longer
    /// wants is dropped instead of publishing what it saw.
    private var refresh = MixerRefreshCoordinator()
    /// Every CoreAudio call of a refresh runs here, and every HAL notification
    /// is delivered here. A device being reconfigured can hold a property read
    /// for as long as the audio daemon holds the device, and that is exactly
    /// the moment the listeners fire.
    private let halQueue = DispatchQueue(label: "com.vorssaint.utils.audioinput.hal", qos: .userInitiated)
    /// The system input before the singular preferred-microphone behavior
    /// changed it, and the device that behavior applied. Priority selections
    /// clear this pair and become the new system choice instead of a temporary
    /// override that stop() would undo.
    private var inputDeviceBeforeOverride: String?
    private var appliedInputDeviceUID: String?
    /// True while Audio device priority is steering the input: the singular
    /// preferred-input enforcement steps aside so the two do not fight.
    private(set) var inputPriorityIsActive = false

    private init() {}

    /// The microphone selector lives in the mixer panel section, so it
    /// follows the mixer's hub availability.
    func syncWithPreferences() {
        inputPriorityIsActive = AppFeature.audioPriority.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.audioPriorityInputEnabled)
        if AppFeature.mixer.isAvailable || AppFeature.audioPriority.isAvailable {
            start()
        } else {
            stop()
        }
    }

    func start() {
        loadInputVolumeLock()
        guard !listenerInstalled else {
            refreshAndApply()
            return
        }
        listenerInstalled = true
        installListener(selector: kAudioHardwarePropertyDevices)
        installListener(selector: kAudioHardwarePropertyDefaultInputDevice)
        refreshAndApply()
    }

    func stop() {
        removeVolumeListeners()
        // Priority selections are meant to survive a quit and the next
        // launch. Only the singular preferred-microphone override is restored.
        if !inputPriorityIsActive {
            restoreOriginalInputDevice()
        } else {
            inputDeviceBeforeOverride = nil
            appliedInputDeviceUID = nil
        }
        guard listenerInstalled else { return }
        listenerInstalled = false
        // A sweep already reading the HAL must not publish into a manager that
        // has stopped watching.
        refresh.discardInFlight()
        for selector in globalListeners {
            var address = AudioObjectPropertyAddress(mSelector: selector,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            AudioObjectRemovePropertyListener(AudioObjectID(kAudioObjectSystemObject),
                                              &address,
                                              Self.listenerCallback,
                                              listenerClient)
        }
        globalListeners.removeAll()
        if !inputDevices.isEmpty { inputDevices = [] }
        if preferredUnavailable { preferredUnavailable = false }
        if lastError != nil { lastError = nil }
        if inputVolume != nil { inputVolume = nil }
        inputPriorityIsActive = false
    }

    func setInputPriorityActive(_ active: Bool) {
        guard inputPriorityIsActive != active else { return }
        inputPriorityIsActive = active
        refresh.discardInFlight()
        if listenerInstalled { refreshAndApply() }
    }

    func setPreferredInputDeviceUID(_ uid: String?) {
        volumeWriteLock.withLock { volumeWriteLifetime = UUID() }
        let sanitized = Defaults.sanitizedPreferredInputDeviceUID(uid)
        // While priority owns input selection, the picker follows the actual
        // current device. Keep the dormant single preferred choice untouched
        // so it can resume when priority is disabled.
        if inputPriorityIsActive {
            if let sanitized { setCurrentInputDeviceUID(sanitized) }
            return
        }
        if let sanitized {
            UserDefaults.standard.set(sanitized, forKey: DefaultsKey.preferredInputDevice)
        } else {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.preferredInputDevice)
        }
        preferredInputDeviceUID = sanitized
        lastError = nil
        // The choice supersedes a sweep still reading the HAL: that one saw the
        // previous preference and would publish it back for an instant.
        refresh.discardInFlight()
        refreshAndApply()
    }

    /// Points the system input at a concrete device without changing the
    /// dormant preferred-microphone setting. A successful selection becomes
    /// the new persistent system choice, so it also supersedes any restoration
    /// record left by the singular preferred-microphone behavior. The HAL write
    /// runs off-main: a device connecting or disappearing is exactly when
    /// CoreAudio may block.
    func setCurrentInputDeviceUID(_ uid: String) {
        volumeWriteLock.withLock { volumeWriteLifetime = UUID() }
        guard listenerInstalled,
              uid != currentInputDeviceUID,
              let device = inputDevices.first(where: { $0.uid == uid }) else { return }
        refresh.discardInFlight()
        halQueue.async { [weak self] in
            let status = Self.setDefaultInputDevice(device.audioObjectID)
            DispatchQueue.main.async {
                guard let self, self.listenerInstalled else { return }
                if status == noErr {
                    self.inputDeviceBeforeOverride = nil
                    self.appliedInputDeviceUID = nil
                    if self.lastError != nil { self.lastError = nil }
                } else {
                    let message = "OSStatus \(status)"
                    if self.lastError != message { self.lastError = message }
                }
                // Do not claim the device synchronously. The HAL may publish
                // the new default a moment later; this refresh is the source
                // of truth for the picker and priority-list highlight.
                self.refreshAndApply()
            }
        }
    }

    func setInputVolume(_ volume: Double) {
        guard listenerInstalled, volume.isFinite,
              let muteLifetime = MicMuteService.shared.inputVolumeAdjustmentLifetime,
              let uid = effectiveInputDeviceUID,
              let device = inputDevices.first(where: { $0.uid == uid }),
              volumeDeviceID == device.audioObjectID, inputVolume != nil else { return }
        let clamped = min(max(volume, 0), 1)
        if inputVolumeLockEnabled, inputVolumeLockDeviceUID == uid {
            // A level chosen in Vorssaint becomes the new locked level.
            UserDefaults.standard.set(clamped, forKey: DefaultsKey.inputVolumeLockLevel)
            resetInputVolumeLockEnforcement()
        }
        let lifetime = volumeWriteLock.withLock { volumeWriteLifetime }
        volumeRefreshGeneration &+= 1
        if inputVolume != clamped { inputVolume = clamped }
        halQueue.async { [weak self] in
            guard let self else { return }
            // Serialize with mute itself, including a mute requested while
            // this adjustment was waiting for the audio device.
            let gain = Float32(clamped)
            let mute = MicMuteService.shared
            let deviceID = device.audioObjectID
            mute.withUnmutedInput(lifetime: muteLifetime) {
                Self.writeInputVolume(on: deviceID) { address in
                    mute.writeMixerGain(for: uid, isCurrent: {
                        Self.defaultInputDeviceID() == deviceID && Self.inputDeviceUID(for: deviceID) == uid
                            && mute.inputVolumeAdjustmentLifetime == muteLifetime
                            && self.volumeWriteLock.withLock { self.volumeWriteLifetime == lifetime }
                    }) {
                        var address = address
                        var value = gain
                        return AudioObjectSetPropertyData(deviceID, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
                    }
                }
            }
            DispatchQueue.main.async {
                guard self.volumeWriteLock.withLock({ self.volumeWriteLifetime == lifetime }) else { return }
                // Success may still mean a rounded or ignored adjustment.
                self.scheduleVolumeRefresh(for: device.audioObjectID)
            }
        }
    }

    /// The smallest possible answer to a change: the system decides which
    /// thread this arrives on, so it only asks the main thread for a refresh
    /// and returns. The reading that follows happens away from the main
    /// thread. Handing a closure back to be removed never matches the one that
    /// was registered, so the plain callback is what makes stopping work.
    private static let listenerCallback: AudioObjectPropertyListenerProc = { _, _, _, client in
        guard let client else { return noErr }
        let manager = Unmanaged<AudioInputDeviceManager>.fromOpaque(client).takeUnretainedValue()
        DispatchQueue.main.async { manager.scheduleListenerRefresh() }
        return noErr
    }

    private static let volumeListenerCallback: AudioObjectPropertyListenerProc = {
        device, _, _, client in
        guard let client else { return noErr }
        let manager = Unmanaged<AudioInputDeviceManager>.fromOpaque(client).takeUnretainedValue()
        DispatchQueue.main.async { manager.scheduleVolumeRefresh(for: device) }
        return noErr
    }

    /// Unretained is safe here and only here: this is a single instance that
    /// lives as long as the app.
    private var listenerClient: UnsafeMutableRawPointer {
        Unmanaged.passUnretained(self).toOpaque()
    }

    private func installListener(selector: AudioObjectPropertySelector) {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectAddPropertyListener(AudioObjectID(kAudioObjectSystemObject),
                                             &address,
                                             Self.listenerCallback,
                                             listenerClient) == noErr else { return }
        globalListeners.append(selector)
    }

    /// Same coalescing as AppVolumeMixer.scheduleListenerRefresh: one hardware
    /// event fires both listeners back-to-back, and a busy audio HAL keeps the
    /// stream going. Isolated notifications refresh immediately; bursts fold
    /// into a single trailing refresh.
    private func scheduleListenerRefresh() {
        guard !refreshPending else { return }
        let now = CFAbsoluteTimeGetCurrent()
        let elapsed = now - lastListenerRefreshAt
        if elapsed >= Self.listenerRefreshInterval {
            lastListenerRefreshAt = now
            refreshAndApply()
            return
        }
        refreshPending = true
        let delay = Self.listenerRefreshInterval - elapsed
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.refreshPending = false
            self.lastListenerRefreshAt = CFAbsoluteTimeGetCurrent()
            self.refreshAndApply()
        }
    }

    private static let listenerRefreshInterval: CFAbsoluteTime = 0.2

    /// The main-thread state one sweep needs, copied in.
    private struct RefreshRequest {
        let savedUID: String?
        let inputDeviceBeforeOverride: String?
        let mayApplyPreferred: Bool
        let priorityIsActive: Bool
        let preferredInputIsActive: Bool
        let volumeGeneration: Int
    }

    /// Everything one sweep read from the HAL, handed back to the main thread.
    private struct RefreshSnapshot {
        let savedUID: String?
        let currentUID: String?
        let devices: [MixerInputDevice]
        let resolution: MixerInputRouteResolution
        let inputVolume: Double?
        let volumeGeneration: Int
        /// Non-nil when this sweep actually pointed the system input at the
        /// preferred device; the write has already happened on the HAL.
        let applied: AppliedInput?
    }

    private struct AppliedInput {
        let device: MixerInputDevice
        let status: OSStatus
        let deviceBeforeOverride: String?
    }

    /// Kicks off one sweep. Reading the devices and pointing the system input
    /// at the preferred one are HAL calls and run on `halQueue`; every
    /// published property is written back on the main thread.
    private func refreshAndApply() {
        // A throttled refresh can land after stop(); watching is over.
        guard listenerInstalled else { return }
        // One reader at a time; a request that arrives meanwhile is remembered
        // and runs with the values the current sweep is about to publish.
        guard let generation = refresh.begin() else { return }
        let request = RefreshRequest(
            savedUID: Defaults.sanitizedPreferredInputDeviceUID(
                UserDefaults.standard.string(forKey: DefaultsKey.preferredInputDevice)),
            inputDeviceBeforeOverride: inputDeviceBeforeOverride,
            mayApplyPreferred: !applyingPreferred && !inputPriorityIsActive,
            priorityIsActive: inputPriorityIsActive,
            preferredInputIsActive: AppFeature.mixer.isAvailable,
            volumeGeneration: volumeRefreshGeneration)

        halQueue.async { [weak self] in
            let snapshot = Self.readSnapshot(request)
            DispatchQueue.main.async {
                self?.apply(snapshot, generation: generation)
            }
        }
    }

    /// Runs on `halQueue`. Every CoreAudio call of a sweep happens here.
    private static func readSnapshot(_ request: RefreshRequest) -> RefreshSnapshot {
        let savedUID = request.savedUID
        let currentUID = defaultInputDeviceUID()
        let devices = inputDevices(defaultUID: currentUID)
        let availableUIDs = Set(devices.map(\.uid))
        let resolution = MixerRoutingSupport.resolveInputDevice(
            preferredUID: savedUID,
            availableUIDs: availableUIDs,
            currentUID: currentUID,
            priorityIsActive: request.priorityIsActive,
            preferredInputIsActive: request.preferredInputIsActive)

        guard resolution.shouldApplyPreferred,
              request.mayApplyPreferred,
              let savedUID,
              let device = devices.first(where: { $0.uid == savedUID }) else {
            let volume = resolution.effectiveUID
                .flatMap { uid in devices.first(where: { $0.uid == uid }) }
                .flatMap { volumeReading(on: $0.audioObjectID, uid: $0.uid)?.gain }
            return RefreshSnapshot(savedUID: savedUID,
                                   currentUID: currentUID,
                                   devices: devices,
                                   resolution: resolution,
                                   inputVolume: volume,
                                   volumeGeneration: request.volumeGeneration,
                                   applied: nil)
        }

        // Remembered once, at the first override: what the system had before
        // the app started steering it.
        let before = request.inputDeviceBeforeOverride ?? currentUID
        let status = setDefaultInputDevice(device.audioObjectID)
        return RefreshSnapshot(savedUID: savedUID,
                               currentUID: currentUID,
                               devices: devices,
                               resolution: resolution,
                               inputVolume: volumeReading(on: device.audioObjectID, uid: device.uid)?.gain,
                               volumeGeneration: request.volumeGeneration,
                               applied: AppliedInput(device: device,
                                                     status: status,
                                                     deviceBeforeOverride: before))
    }

    /// Main thread. Publishes one sweep in the same order the synchronous
    /// version used.
    private func apply(_ snapshot: RefreshSnapshot, generation: Int) {
        guard refresh.finish(generation) else {
            // The sweep is stale (the manager stopped, or the preference
            // changed, while it was reading), but a system input change it
            // already made on the HAL still has to be restorable on quit.
            if let applied = snapshot.applied, applied.status == noErr {
                if inputDeviceBeforeOverride == nil {
                    inputDeviceBeforeOverride = applied.deviceBeforeOverride
                }
                appliedInputDeviceUID = applied.device.uid
            }
            return
        }
        let refreshAgain = refresh.takeRepeatRequest()
        guard listenerInstalled else { return }
        defer { if refreshAgain { refreshAndApply() } }

        // Publish only real changes: refreshes run on every CoreAudio
        // notification, and assigning a @Published property signals SwiftUI
        // even when the value is identical — a chatty HAL would otherwise
        // re-render the mixer panel continuously.
        if preferredInputDeviceUID != snapshot.savedUID {
            preferredInputDeviceUID = snapshot.savedUID
        }
        if currentInputDeviceUID != snapshot.currentUID {
            currentInputDeviceUID = snapshot.currentUID
        }
        let effectiveDeviceChanged = effectiveInputDeviceUID != snapshot.resolution.effectiveUID
        if effectiveDeviceChanged {
            effectiveInputDeviceUID = snapshot.resolution.effectiveUID
        }
        if preferredUnavailable != snapshot.resolution.selectedUnavailable {
            preferredUnavailable = snapshot.resolution.selectedUnavailable
        }
        if inputDevices != snapshot.devices {
            inputDevices = snapshot.devices
        }
        let effectiveDeviceID = snapshot.resolution.effectiveUID
            .flatMap { uid in snapshot.devices.first(where: { $0.uid == uid })?.audioObjectID }
        // Rewiring listeners invalidates pending control reads. Capture the
        // sweep's validity first so that initial wiring cannot invalidate the
        // volume value discovered by this same sweep. A stale read is still
        // useful when it belongs to a newly selected device: it must replace
        // the old device's level while a slider drag is in flight.
        let sweepVolumeIsCurrent = volumeRefreshGeneration == snapshot.volumeGeneration
        let volumeDeviceChanged = volumeDeviceID != effectiveDeviceID
        updateVolumeListeners(for: effectiveDeviceID)
        if (sweepVolumeIsCurrent || effectiveDeviceChanged || volumeDeviceChanged), inputVolume != snapshot.inputVolume {
            inputVolume = snapshot.inputVolume
        }
        // Another microphone, or the same one reconnected, gets a fresh
        // restore budget.
        if effectiveDeviceChanged || volumeDeviceChanged {
            lockRestoreAttempts = 0
            lockRestoreUnverified = false
            if inputVolumeLockFailed { inputVolumeLockFailed = false }
        }
        enforceInputVolumeLock()

        guard let applied = snapshot.applied else { return }
        applyPreferredInputDevice(applied)
    }

    /// Main thread. Records the outcome of a system input change the sweep
    /// already made on the HAL.
    private func applyPreferredInputDevice(_ applied: AppliedInput) {
        applyingPreferred = true
        defer { applyingPreferred = false }

        if inputDeviceBeforeOverride == nil {
            inputDeviceBeforeOverride = applied.deviceBeforeOverride
        }
        let device = applied.device
        guard applied.status == noErr else {
            let message = "OSStatus \(applied.status)"
            if lastError != message {
                lastError = message
            }
            return
        }

        if lastError != nil {
            lastError = nil
        }
        appliedInputDeviceUID = device.uid
        if currentInputDeviceUID != device.uid {
            currentInputDeviceUID = device.uid
        }
        if effectiveInputDeviceUID != device.uid {
            effectiveInputDeviceUID = device.uid
        }
        let updated = inputDevices.map {
            MixerInputDevice(id: $0.id,
                             uid: $0.uid,
                             name: $0.name,
                             isDefault: $0.uid == device.uid,
                             priorityTier: $0.priorityTier,
                             audioObjectID: $0.audioObjectID)
        }
        if inputDevices != updated {
            inputDevices = updated
        }
    }

    /// Hands the system input back the way it was found. Only when the app is
    /// still the last one to have set it: if something else picked a
    /// microphone since, that choice stays.
    ///
    /// Deliberately synchronous on the main thread even though it reads and
    /// writes the HAL: `stop()` runs while the app is quitting, so the system
    /// setting has to go back before the process does.
    private func restoreOriginalInputDevice() {
        guard let originalUID = inputDeviceBeforeOverride,
              let appliedUID = appliedInputDeviceUID else { return }
        inputDeviceBeforeOverride = nil
        appliedInputDeviceUID = nil
        let devices = Self.inputDevices(defaultUID: nil)
        guard let restoredUID = MixerRoutingSupport.restorableInputDeviceUID(
            originalUID: originalUID,
            appliedUID: appliedUID,
            currentUID: Self.defaultInputDeviceUID(),
            availableUIDs: Set(devices.map(\.uid))),
            let device = devices.first(where: { $0.uid == restoredUID }) else { return }
        _ = Self.setDefaultInputDevice(device.audioObjectID)
    }

    private static func setDefaultInputDevice(_ deviceID: AudioObjectID) -> OSStatus {
        var nextDeviceID = deviceID
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                          &address,
                                          0,
                                          nil,
                                          UInt32(MemoryLayout<AudioObjectID>.size),
                                          &nextDeviceID)
    }

    private static let inputVolumeSelectors: [AudioObjectPropertySelector] = [
        kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        kAudioDevicePropertyVolumeScalar,
    ]

    private static func mainInputVolumeAddresses() -> [AudioObjectPropertyAddress] {
        inputVolumeSelectors.map { selector in
            AudioObjectPropertyAddress(mSelector: selector,
                                       mScope: kAudioDevicePropertyScopeInput,
                                       mElement: kAudioObjectPropertyElementMain)
        }
    }

    private static func channelInputVolumeAddresses(for deviceID: AudioObjectID) -> [AudioObjectPropertyAddress] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                                mScope: kAudioDevicePropertyScopeInput,
                                                mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size >= UInt32(MemoryLayout<AudioBufferList>.size) else { return [] }
        let storage = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { storage.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, storage) == noErr else { return [] }
        let buffers = UnsafeMutableAudioBufferListPointer(storage.assumingMemoryBound(to: AudioBufferList.self))
        let channelCount = buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
        guard channelCount > 0 else { return [] }
        return (1...channelCount).map { channel in
            AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                       mScope: kAudioDevicePropertyScopeInput,
                                       mElement: AudioObjectPropertyElement(channel))
        }
    }

    private func updateVolumeListeners(for deviceID: AudioObjectID?) {
        guard volumeDeviceID != deviceID else { return }
        removeVolumeListeners()
        guard let deviceID else { return }

        // The active device is also needed for explicit read-back when a
        // driver cannot install notifications.
        volumeDeviceID = deviceID
        let addresses = Self.mainInputVolumeAddresses() + Self.channelInputVolumeAddresses(for: deviceID)
        for var address in addresses where Self.isSettable(deviceID, &address) {
            guard AudioObjectAddPropertyListener(deviceID,
                                                 &address,
                                                 Self.volumeListenerCallback,
                                                 listenerClient) == noErr else { continue }
            volumeListenerAddresses.append(address)
        }
    }

    private func removeVolumeListeners() {
        volumeWriteLock.withLock { volumeWriteLifetime = UUID() }
        volumeRefreshGeneration &+= 1
        guard let deviceID = volumeDeviceID else {
            volumeListenerAddresses.removeAll()
            return
        }
        for var address in volumeListenerAddresses {
            AudioObjectRemovePropertyListener(deviceID,
                                              &address,
                                              Self.volumeListenerCallback,
                                              listenerClient)
        }
        volumeListenerAddresses.removeAll()
        volumeDeviceID = nil
    }

    private func scheduleVolumeRefresh(for deviceID: AudioObjectID) {
        guard listenerInstalled, volumeDeviceID == deviceID, let uid = effectiveInputDeviceUID else { return }
        volumeRefreshGeneration &+= 1
        let generation = volumeRefreshGeneration
        // A drag can emit several property notifications for each step. Read
        // once after the burst, and never let an older read replace newer UI.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            guard let self,
                  self.listenerInstalled,
                  self.volumeDeviceID == deviceID,
                  self.effectiveInputDeviceUID == uid,
                  self.volumeRefreshGeneration == generation else { return }
            self.halQueue.async { [weak self] in
                guard let reading = Self.volumeReading(on: deviceID, uid: uid) else { return }
                DispatchQueue.main.async {
                    guard let self,
                          self.listenerInstalled,
                          self.volumeDeviceID == deviceID,
                          self.effectiveInputDeviceUID == reading.uid,
                          self.volumeRefreshGeneration == generation else { return }
                    if self.inputVolume != reading.gain { self.inputVolume = reading.gain }
                    self.enforceInputVolumeLock()
                }
            }
        }
    }

    /// A matching device can legitimately have no readable gain.
    private static func volumeReading(on deviceID: AudioObjectID, uid: String) -> (uid: String, gain: Double?)? {
        guard inputDeviceUID(for: deviceID) == uid else { return nil }
        let gain = inputVolume(for: deviceID).map(Double.init)
        guard inputDeviceUID(for: deviceID) == uid else { return nil }
        return (uid, gain)
    }

    /// Locks the current microphone at its current level, or turns the lock
    /// off. Turning it on needs a readable, writable level and an unmuted
    /// microphone: a muted microphone reads as silence, and locking that
    /// level would keep it silent after the user unmutes.
    func setInputVolumeLockEnabled(_ enabled: Bool) {
        let defaults = UserDefaults.standard
        guard enabled else {
            resetInputVolumeLockEnforcement()
            defaults.set(false, forKey: DefaultsKey.inputVolumeLockEnabled)
            if inputVolumeLockEnabled { inputVolumeLockEnabled = false }
            return
        }
        guard listenerInstalled,
              MicMuteService.shared.inputVolumeAdjustmentLifetime != nil,
              let uid = effectiveInputDeviceUID,
              let device = inputDevices.first(where: { $0.uid == uid }),
              volumeDeviceID == device.audioObjectID,
              let volume = inputVolume else { return }
        resetInputVolumeLockEnforcement()
        defaults.set(volume, forKey: DefaultsKey.inputVolumeLockLevel)
        defaults.set(uid, forKey: DefaultsKey.inputVolumeLockDeviceUID)
        defaults.set(true, forKey: DefaultsKey.inputVolumeLockEnabled)
        if inputVolumeLockDeviceUID != uid { inputVolumeLockDeviceUID = uid }
        if !inputVolumeLockEnabled { inputVolumeLockEnabled = true }
    }

    private func loadInputVolumeLock() {
        let defaults = UserDefaults.standard
        let uid = Defaults.sanitizedPreferredInputDeviceUID(
            defaults.string(forKey: DefaultsKey.inputVolumeLockDeviceUID))
        let enabled = defaults.bool(forKey: DefaultsKey.inputVolumeLockEnabled)
            && uid != nil && Self.savedInputVolumeLockLevel() != nil
        if inputVolumeLockDeviceUID != uid { inputVolumeLockDeviceUID = uid }
        if inputVolumeLockEnabled != enabled { inputVolumeLockEnabled = enabled }
    }

    /// A missing or invalid saved level never becomes zero: that would
    /// silence the microphone instead of keeping its level.
    private static func savedInputVolumeLockLevel() -> Double? {
        guard let level = UserDefaults.standard.object(forKey: DefaultsKey.inputVolumeLockLevel) as? Double,
              level.isFinite, level >= 0, level <= 1 else { return nil }
        return level
    }

    private func resetInputVolumeLockEnforcement() {
        volumeWriteLock.withLock { lockWriteGeneration &+= 1 }
        lockRestoreAttempts = 0
        lockRestoreUnverified = false
        if inputVolumeLockFailed { inputVolumeLockFailed = false }
    }

    private static let inputVolumeLockTolerance = 0.01
    private static let inputVolumeLockRestoreLimit = 3

    /// Main thread, after a published level. Puts the saved level back on the
    /// locked microphone only: a replacement device with another UID, a
    /// different default input or a muted microphone is left alone.
    private func enforceInputVolumeLock() {
        guard listenerInstalled, inputVolumeLockEnabled, !inputVolumeLockFailed, !lockRestorePending,
              let uid = effectiveInputDeviceUID, uid == inputVolumeLockDeviceUID,
              let observed = inputVolume,
              let target = Self.savedInputVolumeLockLevel(),
              let device = inputDevices.first(where: { $0.uid == uid }),
              volumeDeviceID == device.audioObjectID else { return }
        guard lockRestoreUnverified || abs(observed - target) > Self.inputVolumeLockTolerance else {
            lockRestoreAttempts = 0
            return
        }
        // Mic Mute owns the level while it is active and restores it itself.
        guard let muteLifetime = MicMuteService.shared.inputVolumeAdjustmentLifetime else { return }
        guard lockRestoreAttempts < Self.inputVolumeLockRestoreLimit else {
            inputVolumeLockFailed = true
            return
        }
        lockRestoreAttempts += 1
        lockRestorePending = true
        let deviceID = device.audioObjectID
        let (lifetime, generation) = volumeWriteLock.withLock { (volumeWriteLifetime, lockWriteGeneration) }
        halQueue.async { [weak self] in
            guard let self else { return }
            var verified: Bool?
            MicMuteService.shared.withUnmutedInput(lifetime: muteLifetime) {
                // A level Mic Mute still has to restore stays with Mic Mute.
                guard !MicMuteService.owesRestore(for: uid), !Self.isInputMuted(deviceID) else { return }
                verified = Self.restoreInputVolume(Float32(target), on: deviceID) {
                    self.volumeWriteLock.withLock {
                        self.volumeWriteLifetime == lifetime && self.lockWriteGeneration == generation
                    } && Self.defaultInputDeviceID() == deviceID && Self.inputDeviceUID(for: deviceID) == uid
                }
            }
            let outcome = verified
            DispatchQueue.main.async {
                self.lockRestorePending = false
                // A newer level or another device overtook this restore, and
                // its own check may have found this one still pending.
                guard self.volumeWriteLock.withLock({
                    self.volumeWriteLifetime == lifetime && self.lockWriteGeneration == generation
                }) else {
                    if let current = self.volumeDeviceID { self.scheduleVolumeRefresh(for: current) }
                    return
                }
                // A skipped restore (muted or changed device) is not a refusal
                // and must not count toward the limit.
                guard let outcome else {
                    self.lockRestoreAttempts = max(0, self.lockRestoreAttempts - 1)
                    return
                }
                self.lockRestoreUnverified = !outcome
                self.scheduleVolumeRefresh(for: deviceID)
            }
        }
    }

    /// Runs on `halQueue`. Writes the locked level and reads back every control
    /// it wrote: a driver can report success and ignore the write. Returns nil
    /// when the restore was overtaken or the device has no writable gain.
    private static func restoreInputVolume(_ gain: Float32, on deviceID: AudioObjectID,
                                           isCurrent: () -> Bool) -> Bool? {
        var overtaken = false
        var written: [(address: AudioObjectPropertyAddress, status: OSStatus)] = []
        writeInputVolume(on: deviceID) { address in
            guard isCurrent() else {
                overtaken = true
                return nil
            }
            var address = address
            var value = gain
            let status = AudioObjectSetPropertyData(deviceID, &address, 0, nil,
                                                    UInt32(MemoryLayout<Float32>.size), &value)
            written.append((address, status))
            return status
        }
        guard !overtaken, !written.isEmpty else { return nil }
        func holds(_ address: AudioObjectPropertyAddress) -> Bool {
            var address = address
            var level = Float32(0)
            var size = UInt32(MemoryLayout<Float32>.size)
            return AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &level) == noErr
                && abs(Double(level) - Double(gain)) <= inputVolumeLockTolerance
        }
        // A master control that took the write speaks for the whole device.
        // Without one, every channel has to hold the level.
        if let master = written.last, master.address.mElement == kAudioObjectPropertyElementMain {
            return master.status == noErr && holds(master.address)
        }
        return written.filter { $0.address.mElement != kAudioObjectPropertyElementMain }
            .allSatisfy { $0.status == noErr && holds($0.address) }
    }

    /// The device's own input mute, set by the user or another app. The lock
    /// never writes a level under it.
    private static func isInputMuted(_ deviceID: AudioObjectID) -> Bool {
        var muted: UInt32 = 0
        return read(deviceID, kAudioDevicePropertyMute, &muted, scope: kAudioDevicePropertyScopeInput) && muted != 0
    }

    private static func isSettable(_ deviceID: AudioObjectID,
                                   _ address: inout AudioObjectPropertyAddress) -> Bool {
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr
            && settable.boolValue
    }

    private static func inputVolume(for deviceID: AudioObjectID) -> Float32? {
        for var address in mainInputVolumeAddresses() where isSettable(deviceID, &address) {
            var volume = Float32(0)
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume) == noErr {
                // A device can report infinity or NaN. Treat that as no
                // usable gain control instead of publishing it to the UI.
                return volume.isFinite ? min(max(volume, 0), 1) : nil
            }
        }

        // Some input devices expose writable gain only on their individual
        // channels. Represent those controls with their mean so they remain
        // visible and editable through the single slider.
        let channelVolumes = channelInputVolumeAddresses(for: deviceID).compactMap { address -> Float32? in
            var address = address
            guard isSettable(deviceID, &address) else { return nil }
            var volume = Float32(0)
            var size = UInt32(MemoryLayout<Float32>.size)
            guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume) == noErr else {
                return nil
            }
            return volume
        }
        // One unreadable channel makes the mean meaningless, so the whole
        // control is treated as unavailable.
        guard !channelVolumes.isEmpty, channelVolumes.allSatisfy(\.isFinite) else { return nil }
        return min(max(channelVolumes.reduce(0, +) / Float32(channelVolumes.count), 0), 1)
    }

    private static func writeInputVolume(on deviceID: AudioObjectID,
                                         write: (AudioObjectPropertyAddress) -> OSStatus?) {
        // Prefer a master control and stop at the first successful selector so
        // devices exposing both master and channels keep their channel balance.
        for var address in mainInputVolumeAddresses() where isSettable(deviceID, &address) {
            guard let status = write(address), status != noErr else { return }
        }

        // With no usable master, every writable channel must be updated or a
        // channel-only microphone would remain partially unchanged.
        for var address in channelInputVolumeAddresses(for: deviceID) where isSettable(deviceID, &address) {
            guard write(address) != nil else { return }
        }
    }

    private static func inputDevices(defaultUID: String?) -> [MixerInputDevice] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject),
                                             &address, 0, nil, &size) == noErr else { return [] }
        var deviceIDs = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                         &address, 0, nil, &size, &deviceIDs) == noErr else { return [] }

        var devices: [MixerInputDevice] = []
        for deviceID in deviceIDs {
            guard hasInputStreams(deviceID) else { continue }

            var isAlive: UInt32 = 1
            if read(deviceID, kAudioDevicePropertyDeviceIsAlive, &isAlive), isAlive == 0 {
                continue
            }
            var isHidden: UInt32 = 0
            if read(deviceID, kAudioDevicePropertyIsHidden, &isHidden), isHidden != 0 {
                continue
            }
            var canBeDefault: UInt32 = 1
            if read(deviceID,
                    kAudioDevicePropertyDeviceCanBeDefaultDevice,
                    &canBeDefault,
                    scope: kAudioObjectPropertyScopeInput),
               canBeDefault == 0 {
                continue
            }

            guard let uid = inputDeviceUID(for: deviceID) else { continue }

            var nameRef: CFString = "" as CFString
            let name = read(deviceID, kAudioObjectPropertyName, &nameRef)
                ? nameRef as String
                : uid
            guard !MicMuteSupport.isOwnDevice(name: name) else { continue }
            var transportType: UInt32 = 0
            _ = read(deviceID, kAudioDevicePropertyTransportType, &transportType)

            devices.append(MixerInputDevice(id: uid,
                                            uid: uid,
                                            name: name,
                                            isDefault: uid == defaultUID,
                                            priorityTier: MixerRoutingSupport.PriorityTier(
                                                transportType: transportType),
                                            audioObjectID: deviceID))
        }

        return devices.sorted { lhs, rhs in
            MixerRoutingSupport.deviceDisplayOrderedBefore(
                isDefault: lhs.isDefault, name: lhs.name, uid: lhs.uid,
                otherIsDefault: rhs.isDefault, otherName: rhs.name, otherUID: rhs.uid)
        }
    }

    private static func hasInputStreams(_ deviceID: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                 mScope: kAudioObjectPropertyScopeInput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr
            && size >= MemoryLayout<AudioObjectID>.size
    }

    private static func defaultInputDeviceID() -> AudioObjectID? {
        var defaultDevice = AudioObjectID(0)
        guard read(AudioObjectID(kAudioObjectSystemObject),
                   kAudioHardwarePropertyDefaultInputDevice, &defaultDevice),
              defaultDevice != 0 else { return nil }
        return defaultDevice
    }

    private static func inputDeviceUID(for deviceID: AudioObjectID) -> String? {
        var uidRef: CFString = "" as CFString
        guard read(deviceID, kAudioDevicePropertyDeviceUID, &uidRef) else { return nil }
        let uid = uidRef as String
        return uid.isEmpty ? nil : uid
    }

    private static func defaultInputDeviceUID() -> String? {
        defaultInputDeviceID().flatMap(inputDeviceUID(for:))
    }

    @discardableResult
    private static func read<T>(_ object: AudioObjectID,
                                _ selector: AudioObjectPropertySelector,
                                _ value: inout T,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: scope,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size,
                                       UnsafeMutableRawPointer(pointer)) == noErr
        }
    }
}
