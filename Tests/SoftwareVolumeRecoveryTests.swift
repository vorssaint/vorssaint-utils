// SPDX-License-Identifier: GPL-3.0-or-later
import CoreAudio
import Foundation
import os

/// Production teardown/removal bodies with deterministic HAL and authorization
/// boundaries. No installed driver, audio device or user preference is changed.
enum SoftwareVolumeRecoveryTests {
    enum Preferences { static var standard: UserDefaults! }
    final class Queue {
        static let main = Queue()
        var pending: [() -> Void] = []
        func async(execute: @escaping () -> Void) { pending.append(execute) }
        func flush() { while !pending.isEmpty { pending.removeFirst()() } }
    }
    final class Timer {
        var cancelled = false
        func cancel() { cancelled = true }
    }
    final class Bridge {
        let physicalUID = "monitor"
        final class Progress { var cycles: Int64 = 1 }
        let progress = Progress()
        func configurationIsCurrent() -> Bool { true }
        var stopped = false
        func stop() { stopped = true }
    }
    enum HAL {
        static var playback: String? = VirtualOutputSupport.deviceUID
        static var effects: String? = VirtualOutputSupport.deviceUID
        static var rejected: Set<AudioObjectPropertySelector> = []
        static var ignored: Set<AudioObjectPropertySelector> = []
        static var missing = false, present = true, ready = true
        static var installedComponentBuild: Int? = 6
        static var releases = 0
        static func defaultUID(_ selector: AudioObjectPropertySelector = kAudioHardwarePropertyDefaultOutputDevice) -> String? {
            selector == kAudioHardwarePropertyDefaultSystemOutputDevice ? effects : playback
        }
        static func physicalDevices() -> [(uid: String, id: AudioObjectID)] { missing ? [] : [("monitor", 1), ("speakers", 2)] }
        static func restorableOutputs(systemSounds: Bool) -> [String] { missing ? [] : ["monitor", "speakers", "separate-alerts"] }
        static func select(_ uid: String, selector: AudioObjectPropertySelector = kAudioHardwarePropertyDefaultOutputDevice) -> Bool {
            guard !rejected.contains(selector) else { return false }
            if !ignored.contains(selector) {
                if selector == kAudioHardwarePropertyDefaultSystemOutputDevice { effects = uid } else { playback = uid }
            }
            return true
        }
        static func write<T>(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, value: T) -> OSStatus {
            if selector == VirtualOutputSupport.ownerSelector, CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID(),
               !CFBooleanGetValue((value as! CFBoolean)) { releases += 1 }
            return noErr
        }
        static func installedComponentExists() -> Bool { present }
    }
    enum Bundle {
        static let main = Resource()
        struct Resource {
            func url(forResource: String, withExtension: String) -> URL? { URL(fileURLWithPath: "/bundled/" + forResource + "." + withExtension) }
        }
    }
    enum AdminShell {
        static var completions: [(Bool) -> Void] = []
        static func run(_ command: String, prompt: String, completion: @escaping (Bool) -> Void) { completions.append(completion) }
    }
    final class Host {
        static let log = Logger(subsystem: "com.vorssaint.tests", category: "output-recovery")
        typealias VirtualOutputHAL = HAL
        typealias VirtualOutputBridge = SoftwareVolumeStartupTests.Bridge
        typealias UserDefaults = Preferences
        typealias DispatchQueue = Queue
        typealias Bundle = SoftwareVolumeRecoveryTests.Bundle
        typealias AdminShell = SoftwareVolumeRecoveryTests.AdminShell
        typealias L10n = MixerUniversalRoutingContract.UpdateL10n
        let outputRequests = VirtualOutputSupport.OutputRequests()
        let queue = Queue()
        var requestedOutputUID: String?
        var installerOpened = false, isRemoving = false, componentReady = true, componentPresent = true
        var acceptsOutputSelections = true
        var error: String?
        var bridge: Bridge? = Bridge()
        var timer: Timer? = Timer()
        var virtual: AudioObjectID? = 99
        var virtualUID = VirtualOutputSupport.deviceUID
        var ownsVirtualOutput = true
        var previousOutput: String? = "monitor"
        var deactivationPending = false
        var suspended = false
        var lastCycles: Int64 = 0
        var lastProgress = ProcessInfo.processInfo.systemUptime
        var issues: [VirtualOutputSupport.Issue] = []
        var syncs: [Bool] = []
        var isInstalled: Bool { HAL.ready }
        func rememberLevel() {}
        func publish(error: VirtualOutputSupport.Issue? = nil, refreshApps: Bool = true) { if let error { issues.append(error) } }
        func sync(enabled: Bool) { syncs.append(enabled) }
        func startHeartbeat() { if timer == nil { timer = Timer() } }
    }

    static func run(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.software-volume-recovery"
        let preferences = UserDefaults(suiteName: domain)!
        preferences.removePersistentDomain(forName: domain)
        Preferences.standard = preferences
        defer { preferences.removePersistentDomain(forName: domain); Preferences.standard = nil }
        func prepare(enabled: Bool = true) -> Host {
            HAL.playback = VirtualOutputSupport.deviceUID; HAL.effects = VirtualOutputSupport.deviceUID
            HAL.rejected = []; HAL.ignored = []; HAL.missing = false
            HAL.present = true; HAL.ready = true; HAL.installedComponentBuild = 6; HAL.releases = 0
            AdminShell.completions = []; Queue.main.pending = []
            preferences.set(enabled, forKey: DefaultsKey.mixerSoftwareVolumeEnabled)
            return Host()
        }
        func drain(_ host: Host) { host.queue.flush(); Queue.main.flush() }

        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
            for ignoreWrite in [false, true] {
                let host = prepare(), bridge = host.bridge!, timer = host.timer!
                if ignoreWrite { HAL.ignored = [selector] } else { HAL.rejected = [selector] }
                host.deactivate()
                suite.expect(host.bridge === bridge && !bridge.stopped && host.ownsVirtualOutput && host.previousOutput == "monitor",
                             "a refused or unobserved route restoration retains the working bridge and recovery destination")
                suite.expect(!timer.cancelled && HAL.releases == 0 && !host.issues.isEmpty,
                             "failed playback/alert restoration reports failure without dropping the timer or owner")
                HAL.ignored = []; HAL.rejected = []
                host.deactivate()
                suite.expect(HAL.playback == "monitor" && HAL.effects == "monitor" && bridge.stopped && timer.cancelled
                             && host.bridge == nil && host.previousOutput == nil && HAL.releases == 1,
                             "retry completes both routes before releasing processing and recovery state")
            }
        }
        let missing = prepare()
        HAL.missing = true
        missing.deactivate()
        suite.expect(missing.bridge != nil && missing.ownsVirtualOutput && missing.previousOutput == "monitor",
                     "no available destination preserves recovery state instead of silently abandoning the virtual default")
        let unreadable = prepare()
        HAL.playback = nil
        unreadable.deactivate()
        suite.expect(unreadable.bridge != nil && unreadable.ownsVirtualOutput,
                     "an unreadable default cannot confirm safe teardown")
        let retrying = prepare(), retained = retrying.bridge!
        HAL.rejected = [kAudioHardwarePropertyDefaultOutputDevice]
        retrying.deactivate()
        retrying.heartbeat()
        suite.expect(retrying.bridge === retained && !retained.stopped && retrying.deactivationPending,
                     "the real heartbeat retains a bridge while its default restoration still fails")
        HAL.rejected = []
        retrying.heartbeat()
        suite.expect(retained.stopped && !retrying.deactivationPending && HAL.playback == "monitor" && HAL.effects == "monitor",
                     "the real heartbeat retries restoration and finishes teardown after HAL recovers")
        let separate = prepare()
        HAL.effects = "separate-alerts"
        separate.deactivate()
        suite.expect(HAL.playback == "monitor" && HAL.effects == "separate-alerts" && separate.bridge == nil,
                     "successful teardown preserves an independently selected alert route")

        let blocked = prepare()
        HAL.rejected = [kAudioHardwarePropertyDefaultOutputDevice]
        blocked.removeComponent()
        drain(blocked)
        suite.expect(AdminShell.completions.isEmpty && !blocked.isRemoving && blocked.bridge != nil
                     && preferences.bool(forKey: DefaultsKey.mixerSoftwareVolumeEnabled),
                     "removal never asks for root deletion while a default still needs the bridge")
        for enabled in [false, true] {
            let host = prepare(enabled: enabled)
            var completed: Bool?
            host.removeComponent { completed = $0 }
            drain(host)
            suite.expect(AdminShell.completions.count == 1, "safe teardown reaches the administrator prompt")
            AdminShell.completions.removeFirst()(false)
            drain(host)
            suite.expect(completed == false && !host.isRemoving
                         && preferences.bool(forKey: DefaultsKey.mixerSoftwareVolumeEnabled) == enabled,
                         "cancelled removal restores the previous enabled preference while the driver is intact")
            suite.expect(host.syncs == (enabled ? [true] : []),
                         "only a previously enabled fallback resumes after cancellation")
        }
        let partial = prepare()
        partial.removeComponent(); drain(partial)
        HAL.present = false; HAL.ready = false
        AdminShell.completions.removeFirst()(false); drain(partial)
        suite.expect(!preferences.bool(forKey: DefaultsKey.mixerSoftwareVolumeEnabled) && partial.syncs.isEmpty,
                     "failed partial removal never re-enables a missing driver")
        let removed = prepare()
        preferences.set(["monitor": 0.5], forKey: DefaultsKey.mixerSoftwareVolumes)
        removed.removeComponent(); drain(removed)
        HAL.present = false; HAL.ready = false
        AdminShell.completions.removeFirst()(true); drain(removed)
        suite.expect(!preferences.bool(forKey: DefaultsKey.mixerSoftwareVolumeEnabled)
                     && preferences.object(forKey: DefaultsKey.mixerSoftwareVolumes) == nil && removed.syncs.isEmpty,
                     "successful removal clears saved levels and leaves fallback disabled")
    }
}
