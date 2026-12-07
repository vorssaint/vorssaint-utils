// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import CoreAudio
import Foundation

/// Plays the system output on every connected pair of headphones at once.
///
/// macOS can already do this through a Multi-Output device built by hand in
/// Audio MIDI Setup. This builds the same device from the headphones connected
/// right now and makes it the default output. It is a public (not private)
/// aggregate, because only a public one can be the system default and appear in
/// Control Center.
///
/// A public aggregate outlives its members and this process, so the device is
/// kept in step with the hardware while the mixer runs: headphones that connect
/// later join it, the sound moves to the headphones still connected when fewer
/// than two remain, and the device is deleted once the sound goes anywhere else
/// or the app quits. It is never left listed after its headphones are gone.
///
/// With automatic sharing on (the default), two or more connected headphones
/// start sharing by themselves, and the island says so.
final class SharedHeadphonesOutput: ObservableObject {
    static let shared = SharedHeadphonesOutput()

    @Published private(set) var lastFailed = false

    /// The output in use before sharing started, kept for this launch only.
    /// It is machine state, not a preference, so it stays out of backup.
    private var previousOutputUID: String?
    /// The candidates the device was last built from, so a pair that will not
    /// join is not rebuilt for on every device change.
    private var rebuiltFor: [String]?
    /// The headphones the user stopped sharing or moved the sound away from.
    /// Automatic sharing leaves that set alone until a pair connects or goes.
    private var declinedFor: Set<String>?
    private var cancellables = Set<AnyCancellable>()
    private var started = false

    /// Long enough for a Bluetooth connect or a default switch, which CoreAudio
    /// publishes in several steps, to settle before acting on it.
    private static let settleDelay: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(800)

    private init() {}

    // MARK: - Lifecycle

    func syncWithPreferences() {
        if AppFeature.mixer.isAvailable {
            start()
        } else {
            stop()
        }
    }

    private func start() {
        guard !started else { return }
        started = true
        let mixer = AppVolumeMixer.shared
        mixer.$outputDevices
            .combineLatest(mixer.$currentOutputDeviceUID)
            .debounce(for: Self.settleDelay, scheduler: DispatchQueue.main)
            .sink { [weak self] devices, currentUID in
                self?.reconcile(devices: devices, currentUID: currentUID)
            }
            .store(in: &cancellables)
    }

    /// The mixer turning off or the app quitting ends the share: nothing would
    /// be left to move the sound if its headphones then disconnected.
    func stop() {
        cancellables.removeAll()
        started = false
        guard Self.deviceID(forUID: MixerRoutingSupport.sharedHeadphonesDeviceUID) != nil else { return }
        stopSharing(devices: AppVolumeMixer.shared.outputDevices)
    }

    /// The automatic sharing switch changed. Turning it on is a fresh request,
    /// so an earlier stop no longer holds it back.
    func preferencesChanged() {
        declinedFor = nil
        let mixer = AppVolumeMixer.shared
        reconcile(devices: mixer.outputDevices, currentUID: mixer.currentOutputDeviceUID)
    }

    static var autoShareEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.mixerAutoShareHeadphones)
    }

    // MARK: - Actions

    static func isSharedDevice(_ uid: String?) -> Bool {
        uid == MixerRoutingSupport.sharedHeadphonesDeviceUID
    }

    static func memberUIDs(in devices: [MixerOutputDevice]) -> [String] {
        MixerRoutingSupport.sharedHeadphonesMemberUIDs(devices.map {
            MixerRoutingSupport.SharedHeadphonesCandidate(uid: $0.uid,
                                                          isHeadphones: $0.isHeadphones,
                                                          isBluetooth: $0.isBluetooth,
                                                          canBeDefaultOutput: $0.canBeDefaultOutput)
        })
    }

    /// Main thread. Builds the shared device from the headphones connected
    /// now, replacing an older one, and makes it the system output.
    @discardableResult
    func startSharing(devices: [MixerOutputDevice], currentUID: String?) -> Bool {
        let members = Self.memberUIDs(in: devices)
        guard !members.isEmpty else { return fail() }
        if let currentUID, !Self.isSharedDevice(currentUID) { previousOutputUID = currentUID }
        rebuiltFor = members
        // A failure is not retried automatically until the headphones change.
        declinedFor = Set(members)

        Self.destroySharedDevice()
        let subDevices: [[String: Any]] = members.enumerated().map { index, uid in
            // Each wireless pair runs on its own clock. Every member but the
            // clock source is resampled to it so they do not drift apart.
            [kAudioSubDeviceUIDKey: uid,
             kAudioSubDeviceDriftCompensationKey: index == 0 ? 0 : 1]
        }
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: MixerRoutingSupport.sharedHeadphonesDeviceName,
            kAudioAggregateDeviceUIDKey: MixerRoutingSupport.sharedHeadphonesDeviceUID,
            kAudioAggregateDeviceSubDeviceListKey: subDevices,
            kAudioAggregateDeviceMainSubDeviceKey: members[0],
            // Stacked: the same audio on every member, which is what macOS
            // calls a Multi-Output device. Unstacked would split the channels.
            kAudioAggregateDeviceIsStackedKey: 1,
            kAudioAggregateDeviceIsPrivateKey: 0,
        ]
        var deviceID = AudioObjectID(0)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &deviceID)
        guard status == noErr, deviceID != 0 else { return fail() }

        guard Self.setDefaultOutput(deviceID) == noErr else {
            // A device that cannot become the output only clutters the list.
            Self.destroySharedDevice()
            return fail()
        }
        lastFailed = false
        declinedFor = nil
        AppVolumeMixer.shared.refreshApps()
        announce(members, in: devices)
        return true
    }

    /// Main thread. Returns the sound to where it was and removes the device.
    func stopSharing(devices: [MixerOutputDevice]) {
        let declined = Set(Self.memberUIDs(in: devices))
        defer { declinedFor = declined.isEmpty ? nil : declined }
        let available = Self.availableUIDs(devices)
        let target = MixerRoutingSupport.sharedHeadphonesRestoreUID(
            previousUID: previousOutputUID,
            memberUIDs: Self.sharedMemberUIDs(),
            availableUIDs: available)
        end(movingTo: target)
    }

    private func reconcile(devices: [MixerOutputDevice], currentUID: String?) {
        let sharedID = Self.deviceID(forUID: MixerRoutingSupport.sharedHeadphonesDeviceUID)
        // The mixer's published default can trail a switch this class just
        // made. Asked directly, the HAL never mistakes a fresh share for the
        // sound having moved elsewhere, which would delete the device.
        let sharedIsDefault = sharedID != nil && Self.defaultOutputID() == sharedID
        let action = MixerRoutingSupport.sharedHeadphonesAction(
            deviceExists: sharedID != nil,
            currentUID: sharedIsDefault ? MixerRoutingSupport.sharedHeadphonesDeviceUID : currentUID,
            memberUIDs: Self.sharedMemberUIDs(),
            availableUIDs: Self.availableUIDs(devices),
            candidateUIDs: Self.memberUIDs(in: devices),
            previousUID: previousOutputUID,
            rebuiltFor: rebuiltFor,
            autoShare: Self.autoShareEnabled,
            declinedFor: declinedFor)
        switch action {
        case .keep:
            break
        case .remove:
            // The user sent the sound elsewhere; do not take it straight back.
            let declined = Set(Self.memberUIDs(in: devices))
            Self.destroySharedDevice()
            previousOutputUID = nil
            rebuiltFor = nil
            declinedFor = declined.isEmpty ? nil : declined
            AppVolumeMixer.shared.refreshApps()
        case .fallBack(let target):
            end(movingTo: target)
            // The headphones changed, so the next pair to connect may share again.
            declinedFor = nil
        case .rebuild, .start:
            startSharing(devices: devices, currentUID: currentUID)
        }
    }

    /// Tells the island which headphones are playing. A share can start with
    /// nobody touching the Mac, so the sound moving must not go unannounced.
    private func announce(_ members: [String], in devices: [MixerOutputDevice]) {
        guard AppFeature.notch.isAvailable else { return }
        let names = members.compactMap { uid in devices.first { $0.uid == uid }?.name }
        NotchService.shared.showSharedHeadphones(names: names)
    }

    private func end(movingTo target: String?) {
        if let target, let targetID = Self.deviceID(forUID: target) {
            _ = Self.setDefaultOutput(targetID)
        }
        Self.destroySharedDevice()
        previousOutputUID = nil
        rebuiltFor = nil
        lastFailed = false
        AppVolumeMixer.shared.refreshApps()
    }

    private func fail() -> Bool {
        lastFailed = true
        AppVolumeMixer.shared.refreshApps()
        return false
    }

    private static func availableUIDs(_ devices: [MixerOutputDevice]) -> Set<String> {
        Set(devices.filter { $0.canBeDefaultOutput && !isSharedDevice($0.uid) }.map(\.uid))
    }

    // MARK: - HAL

    private static func sharedMemberUIDs() -> [String] {
        guard let id = deviceID(forUID: MixerRoutingSupport.sharedHeadphonesDeviceUID) else { return [] }
        var address = AudioObjectPropertyAddress(mSelector: kAudioAggregateDevicePropertyFullSubDeviceList,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var list: Unmanaged<CFArray>?
        var size = UInt32(MemoryLayout<Unmanaged<CFArray>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &list) == noErr,
              let array = list?.takeRetainedValue() as? [String] else { return [] }
        return array
    }

    private static func destroySharedDevice() {
        guard let id = deviceID(forUID: MixerRoutingSupport.sharedHeadphonesDeviceUID) else { return }
        AudioHardwareDestroyAggregateDevice(id)
    }

    private static func deviceID(forUID uid: String) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var qualifier = uid as CFString
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafeMutablePointer(to: &qualifier) { pointer in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                       UInt32(MemoryLayout<CFString>.size), pointer, &size, &deviceID)
        }
        return status == noErr && deviceID != kAudioObjectUnknown ? deviceID : nil
    }

    private static func defaultOutputID() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &size, &id) == noErr, id != kAudioObjectUnknown else { return nil }
        return id
    }

    private static func setDefaultOutput(_ id: AudioObjectID) -> OSStatus {
        var next = id
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                          UInt32(MemoryLayout<AudioObjectID>.size), &next)
    }
}
