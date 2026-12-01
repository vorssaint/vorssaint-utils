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
/// or the app quits. The steps and their failure handling live in
/// `SharedHeadphonesController`; this class feeds it the mixer's outputs.
///
/// Automatic sharing is off until the user turns it on, and wireless outputs
/// that may be speakers join only once the user includes them.
final class SharedHeadphonesOutput: ObservableObject {
    static let shared = SharedHeadphonesOutput()

    @Published private(set) var failure: SharedHeadphonesController.Failure?
    /// Requested headphones that did not join the share playing now.
    @Published private(set) var missingNames: [String] = []

    private let controller = SharedHeadphonesController(hal: CoreAudioSharedHeadphonesHAL())
    private var cancellables = Set<AnyCancellable>()
    private var started = false
    private var confirmation: DispatchWorkItem?

    /// Long enough for a Bluetooth connect or a default switch, which CoreAudio
    /// publishes in several steps, to settle before acting on it.
    private static let settleDelay: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(800)
    /// How long a new share's members get to become active before the island
    /// says who is listening.
    private static let participationDelay: TimeInterval = 1.5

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
            .sink { [weak self] devices, _ in self?.reconcile(devices: devices) }
            .store(in: &cancellables)
    }

    /// The mixer turning off or the app quitting ends the share: nothing would
    /// be left to move the sound if its headphones then disconnected. The
    /// output the user picked since is left alone.
    func stop() {
        cancellables.removeAll()
        started = false
        confirmation?.cancel()
        confirmation = nil
        controller.shutDown(Self.snapshot(AppVolumeMixer.shared.outputDevices))
        publish()
    }

    /// The automatic sharing switch or the included outputs changed. Turning
    /// it on is a fresh request, so an earlier stop no longer holds it back.
    func preferencesChanged() {
        reconcile(devices: AppVolumeMixer.shared.outputDevices, freshRequest: true)
    }

    static var autoShareEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.mixerAutoShareHeadphones)
    }

    // MARK: - Included wireless outputs

    static var includedUIDs: Set<String> {
        let raw = UserDefaults.standard.array(forKey: DefaultsKey.mixerSharedHeadphonesIncludedOutputs) ?? []
        return Set(raw.compactMap { MixerRoutingSupport.sanitizedDeviceUID($0) })
    }

    func setIncluded(_ included: Bool, uid: String) {
        var uids = Self.includedUIDs
        if included { uids.insert(uid) } else { uids.remove(uid) }
        if uids.isEmpty {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.mixerSharedHeadphonesIncludedOutputs)
        } else {
            UserDefaults.standard.set(uids.sorted(), forKey: DefaultsKey.mixerSharedHeadphonesIncludedOutputs)
        }
        objectWillChange.send()
        preferencesChanged()
    }

    // MARK: - Actions

    static func isSharedDevice(_ uid: String?) -> Bool {
        MixerRoutingSupport.isSharedHeadphonesDeviceUID(uid)
    }

    static func candidates(_ devices: [MixerOutputDevice]) -> [MixerRoutingSupport.SharedHeadphonesCandidate] {
        devices.map {
            MixerRoutingSupport.SharedHeadphonesCandidate(uid: $0.uid,
                                                          isHeadphones: $0.isHeadphones,
                                                          isBluetooth: $0.isBluetooth,
                                                          identifiesAsSpeaker: $0.identifiesAsSpeaker,
                                                          canBeDefaultOutput: $0.canBeDefaultOutput)
        }
    }

    static func memberUIDs(in devices: [MixerOutputDevice]) -> [String] {
        MixerRoutingSupport.sharedHeadphonesMemberUIDs(candidates(devices), included: includedUIDs)
    }

    /// Wireless outputs connected now that may be speakers, for the mixer to
    /// offer as an explicit choice.
    static func undecidedOutputs(in devices: [MixerOutputDevice]) -> [MixerOutputDevice] {
        let uids = Set(MixerRoutingSupport.sharedHeadphonesUndecidedUIDs(candidates(devices)))
        return devices.filter { uids.contains($0.uid) }
    }

    /// Main thread. Builds the shared device from the headphones connected
    /// now and makes it the system output; a share already playing keeps
    /// playing until the new one has taken over.
    @discardableResult
    func startSharing(devices: [MixerOutputDevice]) -> Bool {
        let outcome = controller.start(members: Self.memberUIDs(in: devices))
        handle(outcome, devices: devices)
        return outcome != .failed(.couldNotCreate) && outcome != .failed(.couldNotSelect)
    }

    /// Main thread. Returns the sound to where it was and removes the device.
    func stopSharing(devices: [MixerOutputDevice]) {
        handle(controller.stop(Self.snapshot(devices)), devices: devices)
    }

    private func reconcile(devices: [MixerOutputDevice], freshRequest: Bool = false) {
        if freshRequest { controller.liftDecline() }
        handle(controller.reconcile(Self.snapshot(devices), autoShare: Self.autoShareEnabled), devices: devices)
    }

    private func handle(_ outcome: SharedHeadphonesController.Outcome, devices: [MixerOutputDevice]) {
        switch outcome {
        case .unchanged:
            return
        case .started:
            missingNames = []
            scheduleConfirmation()
        case .ended:
            confirmation?.cancel()
            missingNames = []
        case .failed:
            break
        }
        publish()
        AppVolumeMixer.shared.refreshApps()
    }

    /// Announces the share only once its members had time to become active,
    /// naming the headphones that actually play and those that did not join.
    private func scheduleConfirmation() {
        confirmation?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let devices = AppVolumeMixer.shared.outputDevices
            guard let participation = controller.confirmParticipation(Self.snapshot(devices)) else { return }
            let names = { (uids: [String]) in uids.map { uid in devices.first { $0.uid == uid }?.name ?? uid } }
            missingNames = participation.isSharing ? names(participation.missing) : []
            publish()
            AppVolumeMixer.shared.refreshApps()
            if participation.isSharing {
                announce(joined: names(participation.joined), missing: names(participation.missing))
            }
        }
        confirmation = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.participationDelay, execute: work)
    }

    private func publish() {
        if failure != controller.failure { failure = controller.failure }
    }

    /// Tells the island which headphones are playing. A share can start with
    /// nobody touching the Mac, so the sound moving must not go unannounced.
    private func announce(joined: [String], missing: [String]) {
        guard AppFeature.notch.isAvailable else { return }
        NotchService.shared.showSharedHeadphones(names: joined, missing: missing)
    }

    private static func snapshot(_ devices: [MixerOutputDevice]) -> SharedHeadphonesSnapshot {
        SharedHeadphonesSnapshot(
            eligibleUIDs: MixerRoutingSupport.sharedHeadphonesEligibleUIDs(candidates(devices),
                                                                          included: includedUIDs),
            availableUIDs: devices.filter { $0.canBeDefaultOutput && !isSharedDevice($0.uid) }.map(\.uid))
    }
}

// MARK: - HAL

/// The real calls behind `SharedHeadphonesHAL`. Main thread.
final class CoreAudioSharedHeadphonesHAL: SharedHeadphonesHAL {
    func existingSharedDeviceUIDs() -> [String] {
        MixerRoutingSupport.sharedHeadphonesDeviceUIDs.filter { Self.deviceID(forUID: $0) != nil }
    }

    func createSharedDevice(uid: String, members: [String]) -> Bool {
        let description = MixerRoutingSupport.sharedHeadphonesComposition(uid: uid, members: members)
        var deviceID = AudioObjectID(0)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &deviceID)
        return status == noErr && deviceID != 0
    }

    /// The HAL unpublishes a destroyed aggregate shortly after the call
    /// returns (10-20 ms measured on macOS 27.2), so its UID is polled for a
    /// bounded time instead of being read back once.
    func destroySharedDevice(uid: String) -> Bool {
        guard let id = Self.deviceID(forUID: uid) else { return true }
        guard AudioHardwareDestroyAggregateDevice(id) == noErr else { return false }
        for _ in 0..<Self.removalChecks {
            if Self.deviceID(forUID: uid) == nil { return true }
            usleep(Self.removalCheckInterval)
        }
        return Self.deviceID(forUID: uid) == nil
    }

    private static let removalChecks = 40
    private static let removalCheckInterval: useconds_t = 10_000

    func setDefaultOutput(uid: String) -> Bool {
        guard let id = Self.deviceID(forUID: uid) else { return false }
        var next = id
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                          UInt32(MemoryLayout<AudioObjectID>.size), &next) == noErr
    }

    func defaultOutputUID() -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &size, &id) == noErr, id != kAudioObjectUnknown else { return nil }
        return Self.uid(of: id)
    }

    func memberUIDs(ofShared uid: String) -> [String] {
        guard let id = Self.deviceID(forUID: uid) else { return [] }
        var address = AudioObjectPropertyAddress(mSelector: kAudioAggregateDevicePropertyFullSubDeviceList,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var list: Unmanaged<CFArray>?
        var size = UInt32(MemoryLayout<Unmanaged<CFArray>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &list) == noErr,
              let array = list?.takeRetainedValue() as? [String] else { return [] }
        return array
    }

    /// The sub-devices the aggregate plays through. A member that is
    /// disconnected or failed to start is missing from this list.
    func activeMemberUIDs(ofShared uid: String) -> [String] {
        guard let id = Self.deviceID(forUID: uid) else { return [] }
        var address = AudioObjectPropertyAddress(mSelector: kAudioAggregateDevicePropertyActiveSubDeviceList,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap(Self.uid(of:))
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

    private static func uid(of id: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr,
              let value else { return nil }
        return value.takeRetainedValue() as String
    }
}
