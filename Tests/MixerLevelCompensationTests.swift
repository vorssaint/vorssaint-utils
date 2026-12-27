// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreAudio
import Foundation

/// The complete production watch is extracted on every test build. Only its
/// queues and HAL transport are replaced, so no audio device is touched.
enum MixerLevelCompensationContract {
    final class DispatchQueue {
        private var jobs: [() -> Void] = []
        init(label: String, qos: DispatchQoS) {}
        func async(execute work: @escaping () -> Void) { jobs.append(work) }
        func run() {
            while !jobs.isEmpty { jobs.removeFirst()() }
        }
    }

    final class OperationQueue {
        private var jobs: [() -> Void] = []
        func addOperation(_ work: @escaping () -> Void) { jobs.append(work) }
        func run() {
            while !jobs.isEmpty { jobs.removeFirst()() }
        }
    }

    enum TapGainEngine { static let teardownQueue = OperationQueue() }

    enum HAL {
        struct Registration {
            let object: AudioObjectID
            let address: AudioObjectPropertyAddress
            let callback: AudioObjectPropertyListenerProc
            let client: UnsafeMutableRawPointer?
        }

        static var processes: [AudioObjectID] = []
        static var processOutputs: [AudioObjectID: [AudioObjectID]] = [:]
        static var runningOutputs: [AudioObjectID: UInt32] = [:]
        static var refusedRunningListener: AudioObjectID?
        static var refusedRunningRemoval: AudioObjectID?
        static var onRunningRead: (() -> Void)?
        static var registrations: [Registration] = []
        static var removalStatus: OSStatus = noErr
        static var removalAttempts: [AudioObjectID] = []

        static func AddPropertyListener(_ object: AudioObjectID,
                                        _ address: UnsafePointer<AudioObjectPropertyAddress>,
                                        _ callback: @escaping AudioObjectPropertyListenerProc,
                                        _ client: UnsafeMutableRawPointer?) -> OSStatus {
            if object == refusedRunningListener, address.pointee.mSelector == kAudioProcessPropertyIsRunningOutput {
                return kAudioHardwareUnspecifiedError
            }
            registrations.append(Registration(object: object, address: address.pointee,
                                              callback: callback, client: client))
            return noErr
        }

        static func RemovePropertyListener(_ object: AudioObjectID,
                                           _ address: UnsafePointer<AudioObjectPropertyAddress>,
                                           _ callback: AudioObjectPropertyListenerProc,
                                           _ client: UnsafeMutableRawPointer?) -> OSStatus {
            removalAttempts.append(object)
            if object == refusedRunningRemoval, address.pointee.mSelector == kAudioProcessPropertyIsRunningOutput {
                return kAudioHardwareUnspecifiedError
            }
            let status = object == AudioObjectID(kAudioObjectSystemObject) ? noErr : removalStatus
            if status == noErr || status == kAudioHardwareBadObjectError {
                registrations.removeAll {
                    $0.object == object && $0.client == client && $0.address.mSelector == address.pointee.mSelector
                }
            }
            return status
        }

        static func announce(_ object: AudioObjectID, selector: AudioObjectPropertySelector? = nil) {
            for registration in registrations where registration.object == object
                && (selector == nil || registration.address.mSelector == selector) {
                var address = registration.address
                _ = registration.callback(object, 1, &address, registration.client)
            }
        }
    }

    enum AppVolumeMixer {
        static func audioProcessObjects() -> [AudioObjectID] { HAL.processes }
        static func objectList(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                               scope: AudioObjectPropertyScope) -> [AudioObjectID] {
            guard selector == kAudioProcessPropertyDevices, scope == kAudioObjectPropertyScopeOutput else { return [] }
            return HAL.processOutputs[object] ?? []
        }
        static func defaultOutputDeviceID() -> AudioObjectID? { nil }
        static func subDeviceUIDs(of device: AudioObjectID) -> [String] { [] }
        static func deviceID(forUID uid: String) -> AudioObjectID? { nil }
        static func outputStreamChannels(of device: AudioObjectID) -> [Int] { [] }
        static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                            _ value: inout T, scope: AudioObjectPropertyScope) -> Bool {
            guard selector == kAudioProcessPropertyIsRunningOutput,
                  scope == kAudioObjectPropertyScopeGlobal,
                  let running = HAL.runningOutputs[object] as? T else { return false }
            HAL.onRunningRead?()
            value = running
            return true
        }
    }

    static func run(_ suite: TestSuite) {
        guard #available(macOS 14.4, *) else { return }
        outputChangeContract(suite)
        runningListenerStopContract(suite)
        removalContract(suite, initial: noErr, final: noErr, name: "successful removal")
        removalContract(suite, initial: kAudioHardwareBadObjectError, final: kAudioHardwareBadObjectError,
                        name: "vanished process")
        removalContract(suite, initial: kAudioHardwareUnspecifiedError, final: noErr,
                        name: "removal that succeeds during stop")
        removalContract(suite, initial: kAudioHardwareUnspecifiedError, final: kAudioHardwareUnspecifiedError,
                        name: "removal still refused during stop")
    }

    private static func outputChangeContract(_ suite: TestSuite) {
        let player: AudioObjectID = 41, helper: AudioObjectID = 42
        let speakers: AudioObjectID = 81, headphones: AudioObjectID = 82
        HAL.removalStatus = noErr
        HAL.processOutputs = [player: [speakers], helper: [speakers]]
        var changes: [AudioObjectID?] = []
        let watch = LevelCompensationWatch.started(objects: [player, helper],
                                                   onSoleOutputChange: { changes.append($0) }) { _ in }
        defer {
            watch.stop()
            TapGainEngine.teardownQueue.run()
            suite.expect(HAL.registrations.isEmpty, "the route watch removes device and running listeners")
            HAL.processOutputs = [:]
            HAL.runningOutputs = [:]
        }

        watch.queue.run()
        suite.expect(changes == [speakers], "the watch identifies the output both processes use")
        HAL.announce(player)
        watch.queue.run()
        suite.expect(changes == [speakers], "an unchanged output does not publish another route change")

        HAL.processOutputs[helper] = [headphones]
        HAL.announce(helper)
        watch.queue.run()
        suite.expect(changes == [speakers, nil], "a helper moving to another output invalidates the shared route")
        HAL.processOutputs[player] = [headphones]
        HAL.announce(player)
        watch.queue.run()
        suite.expect(changes == [speakers, nil, headphones], "the watch reports the new output when both processes use it")

        HAL.processOutputs.removeValue(forKey: helper)
        HAL.announce(helper)
        watch.queue.run()
        suite.expect(changes == [speakers, nil, headphones, nil],
                     "an unreadable process cannot inherit the output the other process still reports")

        // A browser can keep a silent audio client alongside its player.
        // Only a confirmed idle client can be ignored at the 100% crossing.
        HAL.runningOutputs[helper] = 0
        HAL.announce(helper)
        watch.queue.run()
        suite.expect(changes.last == .some(headphones),
                     "an idle browser helper with no output preserves the playing process's route at unity")
        HAL.runningOutputs[helper] = 1
        HAL.announce(helper, selector: kAudioProcessPropertyIsRunningOutput)
        watch.queue.run()
        suite.expect(changes.last == .some(nil),
                     "an active helper with an unknown output prevents retention at unity")
        HAL.runningOutputs[helper] = 0
        HAL.announce(helper, selector: kAudioProcessPropertyIsRunningOutput)
        watch.queue.run()
        suite.expect(changes.last == .some(headphones), "an idle helper allows the known route again")
        HAL.processOutputs[helper] = [speakers]
        HAL.runningOutputs[helper] = 1
        HAL.announce(helper, selector: kAudioProcessPropertyIsRunningOutput)
        watch.queue.run()
        suite.expect(changes.last == .some(nil),
                     "a running change alone catches a helper resuming on another output")
        HAL.runningOutputs[helper] = 0
        HAL.announce(helper)
        watch.queue.run()
        suite.expect(changes.last == .some(nil),
                     "a second reported output still prevents retention even if the running flag lags")
        HAL.processOutputs[helper] = []
        watch.lastReadAt = 0
        watch.refresh(immediately: false)
        watch.queue.run()
        suite.expect(changes.last == .some(headphones), "the periodic read catches an unannounced idle helper")
        HAL.runningOutputs[helper] = 1
        watch.lastReadAt = 0
        watch.refresh(immediately: false)
        watch.queue.run()
        suite.expect(changes.last == .some(nil), "a missed running notification cannot pin a stale output")

        HAL.processOutputs = [:]
        HAL.runningOutputs[player] = 0
        HAL.runningOutputs[helper] = 0
        HAL.announce(player)
        watch.queue.run()
        suite.expect(changes.last == .some(nil), "idle clients alone never identify a playback route")

        HAL.processOutputs[player] = [headphones]
        HAL.runningOutputs[player] = 1
        HAL.refusedRunningListener = helper
        var unobservedRoute: AudioObjectID?
        let partial = LevelCompensationWatch.started(objects: [player, helper],
                                                    onSoleOutputChange: { unobservedRoute = $0 }) { _ in }
        HAL.refusedRunningListener = nil
        partial.queue.run()
        suite.expect(unobservedRoute == nil, "a missing running listener makes an idle exception unsafe")
        HAL.processOutputs[helper] = [headphones]
        HAL.announce(helper, selector: kAudioProcessPropertyDevices)
        partial.queue.run()
        suite.expect(unobservedRoute == headphones, "two known matching outputs still work after partial registration")
        partial.stop()
        TapGainEngine.teardownQueue.run()
        watch.queue.run()
    }

    private static func runningListenerStopContract(_ suite: TestSuite) {
        let player: AudioObjectID = 41, helper: AudioObjectID = 42
        HAL.processOutputs = [player: [81]]
        HAL.runningOutputs = [helper: 0]
        defer {
            HAL.processOutputs = [:]
            HAL.runningOutputs = [:]
            HAL.onRunningRead = nil
            HAL.refusedRunningRemoval = nil
            HAL.registrations = []
        }
        for stopDuringRead in [false, true] {
            var changes: [AudioObjectID?] = []
            var stores = 0
            var watch: LevelCompensationWatch? = LevelCompensationWatch.started(
                objects: [player, helper], onSoleOutputChange: { changes.append($0) }) { _ in stores += 1 }
            watch?.queue.run()
            suite.expect(changes == [81], "the helper starts idle on a known route")
            let client = HAL.registrations.first { $0.address.mSelector == kAudioProcessPropertyIsRunningOutput }?.client
            let registered = client != nil && AudioListenerClients.owner(of: client) === watch
            suite.expect(registered, "running notifications use the watch's listener token")
            let previousStores = stores
            HAL.runningOutputs[helper] = 1
            HAL.refusedRunningRemoval = helper
            HAL.announce(helper, selector: kAudioProcessPropertyIsRunningOutput)
            if stopDuringRead {
                HAL.onRunningRead = { watch?.stop() }
            } else {
                watch?.stop()
            }
            watch?.queue.run()
            HAL.onRunningRead = nil
            TapGainEngine.teardownQueue.run()
            suite.expect(HAL.registrations.count == 1 && HAL.registrations.first?.object == helper,
                         "only the refused running listener remains registered")
            HAL.announce(helper, selector: kAudioProcessPropertyIsRunningOutput)
            watch?.queue.run()
            suite.expect(changes == [81] && stores == previousStores,
                         "a stopped watch drops pending and late running updates, including during a read (\(stopDuringRead))")
            weak var stopped: LevelCompensationWatch?
            stopped = watch
            watch = nil
            suite.expect(stopped == nil && AudioListenerClients.owner(of: client) == nil,
                         "a refused running listener cannot keep a stopped route alive")
            if registered { HAL.announce(helper, selector: kAudioProcessPropertyIsRunningOutput) }
            HAL.registrations = []
            HAL.runningOutputs[helper] = 0
        }
    }

    private static func removalContract(_ suite: TestSuite, initial: OSStatus, final: OSStatus, name: String) {
        let process: AudioObjectID = 41
        HAL.processes = [process]
        HAL.registrations = []
        HAL.removalAttempts = []
        HAL.removalStatus = initial
        var watch: LevelCompensationWatch? = LevelCompensationWatch.started(everyProcessExcept: [99]) { _ in }
        watch?.queue.run()
        weak var weakWatch: LevelCompensationWatch?
        weakWatch = watch
        let client = HAL.registrations.first { $0.object == process }?.client
        let registered = client != nil && AudioListenerClients.owner(of: client) === watch
        suite.expect(registered, "\(name) registers the watch with a listener token")

        // An unreadable process list also appears empty; it does not prove
        // that the previous process objects and their listeners are gone.
        HAL.processes = []
        HAL.announce(AudioObjectID(kAudioObjectSystemObject))
        watch?.queue.run()
        let removalFailed = initial != noErr && initial != kAudioHardwareBadObjectError
        suite.expect(watch?.listenedObjects.contains(process) == removalFailed,
                     "\(name) tracks an incremental removal until success or a vanished object")
        suite.expect(HAL.registrations.contains { $0.object == process } == removalFailed,
                     "\(name) keeps bookkeeping consistent with the installed callbacks")

        HAL.removalStatus = final
        watch?.stop()
        TapGainEngine.teardownQueue.run()
        watch?.queue.run()
        watch = nil
        let remainsInstalled = removalFailed && final != noErr && final != kAudioHardwareBadObjectError
        suite.expect(weakWatch == nil && AudioListenerClients.owner(of: client) == nil,
                     "\(name) retires the token and releases the stopped watch")
        suite.expect(HAL.registrations.contains { $0.object == process } == remainsInstalled,
                     "\(name) leaves only a refused registration behind")
        suite.expect(HAL.removalAttempts.filter { $0 == process }.count == (removalFailed ? 2 : 1),
                     "\(name) retries a refused incremental removal during stop")
        if remainsInstalled, registered {
            HAL.announce(process)
            HAL.registrations = []
        }
        suite.expect(weakWatch == nil && HAL.registrations.isEmpty,
                     "\(name) leaves the fixture without callbacks or retained watches")
    }
}
