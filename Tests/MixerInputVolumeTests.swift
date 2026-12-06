// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AudioToolbox
import Combine
import CoreAudio
import Foundation

/// Production input and mute services use controlled HAL data, queues and
/// preferences. No microphone, hotkey or real user preference is changed.
enum MixerInputVolumeContract {
    final class DispatchQueue {
        static let main = DispatchQueue(label: "main", qos: .default)
        static var queues: [DispatchQueue] = []
        var work: [() -> Void] = []
        var delayed: [DispatchWorkItem] = []
        var timedEnqueues = 0
        init(label: String, qos: DispatchQoS) { Self.queues.append(self) }
        func async(execute: @escaping () -> Void) { work.append(execute) }
        func asyncAfter(deadline: DispatchTime, execute: @escaping () -> Void) {
            timedEnqueues += 1
            work.append(execute)
        }
        func asyncAfter(deadline: DispatchTime, execute: DispatchWorkItem) { delayed.append(execute) }
        func runTimers() {
            let pending = delayed
            delayed.removeAll()
            for item in pending where !item.isCancelled { item.perform() }
        }
        func sync<T>(execute: () -> T) -> T {
            while !work.isEmpty { run() }
            return execute()
        }
        func run() { if !work.isEmpty { work.removeFirst()() } }
        static func drain() {
            for _ in 0..<100 {
                if queues.allSatisfy({ $0.work.isEmpty }) { return }
                for q in queues { q.run() }
            }
            fatalError("queue did not settle")
        }
    }
    enum AppFeature {
        case mixer, audioPriority, micMute
        static var micMuteAvailable = true
        var isAvailable: Bool {
            switch self {
            case .micMute: return Self.micMuteAvailable
            default: return true
            }
        }
    }
    enum DefaultsKey {
        static let preferredInputDevice = "preferred"
        static let inputVolumeLockEnabled = "inputVolumeLockEnabled"
        static let inputVolumeLockLevel = "inputVolumeLockLevel"
        static let inputVolumeLockDeviceUID = "inputVolumeLockDeviceUID"
        static let audioPriorityInputEnabled = "audioPriorityInputEnabled"
        static let micMuteActive = "mute"
        static let micMuteSavedVolumes = "savedVolumes"
        static let micMuteSavedChannelVolumes = "savedChannelVolumes"
        static let micMuteSavedControls = "savedControls"
        static let micMuteMutedDevices = "owned"
        static let micMuteSavedVolume = "legacyVolume"
        static let micMuteShortcutEnabled = "shortcutEnabled"
        static let micMuteShortcut = "shortcut"
    }
    enum Defaults { static func sanitizedPreferredInputDeviceUID(_ s: String?) -> String? { s } }
    enum UserDefaults {
        static let standard = Store()
        final class Store {
            var values: [String: Any] = [:]
            var writtenKeys: [String] = []
            func object(forKey k: String) -> Any? { values[k] }
            func string(forKey k: String) -> String? { values[k] as? String }
            func bool(forKey k: String) -> Bool { values[k] as? Bool ?? false }
            func double(forKey k: String) -> Double { values[k] as? Double ?? 0 }
            func dictionary(forKey k: String) -> [String: Any]? { values[k] as? [String: Any] }
            func stringArray(forKey k: String) -> [String]? { values[k] as? [String] }
            func set(_ v: Any, forKey k: String) {
                values[k] = v
                writtenKeys.append(k)
            }
            func removeObject(forKey k: String) { values[k] = nil }
        }
    }
    final class QuickToolHotkey {
        var onPress: (() -> Void)?
        init(id: Int) {}
        func sync(enabled: Bool, shortcut: GlobalShortcut, storageKey: String) -> Bool { true }
        func unregister() {}
    }
    struct GlobalShortcut {
        static let micMuteDefault = GlobalShortcut()
        static func saved(for key: String, fallback: GlobalShortcut) -> GlobalShortcut { fallback }
    }
    enum QuickToolHUD {
        static var messages: [String] = []
        static func show(icon: String, message: String) { messages.append(message) }
    }
    final class NotchService {
        static let shared = NotchService()
        var showsMicrophone = false
        var microphone: [Bool] = []
        func showMicrophone(muted: Bool) -> Bool {
            guard showsMicrophone else { return false }
            microphone.append(muted)
            return true
        }
        var retractions = 0
        func retractMicrophoneNotice() { retractions += 1 }
        var reactions: [NotchMascotReaction] = []
        func reactMascot(_ reaction: NotchMascotReaction) { reactions.append(reaction) }
    }
    enum L10n {
        static let shared = Strings()
        struct Strings {
            var s: Strings { self }
            let micMutedHUD = "muted"
            let micUnmutedHUD = "unmuted"
            let micMutePartialHUD = "mute partial"
            let micUnmutePartialHUD = "unmute partial"
        }
    }
    struct Key: Hashable {
        let d: UInt32
        let s: UInt32
        let e: UInt32
        init(_ d: UInt32, _ a: AudioObjectPropertyAddress) {
            self.d = d
            s = a.mSelector
            e = a.mElement
        }
    }
    enum HAL {
        static var levels: [Key: Float] = [:]
        static var readOnly: Set<Key> = []
        static var readFails: Set<Key> = []
        static var writeFails: Set<Key> = []
        static var mute: [UInt32: UInt32] = [:]
        static var muteElements: [Key: UInt32] = [:]
        static var writes: [Key] = []
        static var listeners: Set<Key> = []
        static var listenerFails = false
        static var ignoreWrites = false
        static var ignoredWrites: Set<Key> = []
        static var devices: [UInt32] = [10]
        static var streamChannels: [UInt32: [UInt32]] = [:]
        static var streamReadFails = false
        static var afterWrite: (() -> Void)?
        static var afterUIDRead: (() -> Void)?
        static var current: UInt32 = 10
        static var uids: [UInt32: String] = [:]
        static var aggregates: Set<UInt32> = []
        static var virtual: Set<UInt32> = []
        static var running: Set<UInt32> = []
        static func key(_ d: UInt32, _ e: UInt32 = 0, _ s: UInt32 = kAudioDevicePropertyVolumeScalar)
            -> Key
        {
            Key(
                d,
                AudioObjectPropertyAddress(
                    mSelector: s, mScope: kAudioDevicePropertyScopeInput, mElement: e))
        }
        static func reset() {
            levels = [:]
            readOnly = []
            readFails = []
            writeFails = []
            mute = [:]
            muteElements = [:]
            writes = []
            listeners = []
            listenerFails = false
            ignoreWrites = false
            ignoredWrites = []
            devices = [10]
            current = 10
            uids = [:]
            aggregates = []
            virtual = []
            running = []
            streamChannels = [:]
            streamReadFails = false
            afterWrite = nil
            afterUIDRead = nil
            UserDefaults.standard.values = [:]
            AppFeature.micMuteAvailable = true
            MicMuteService.shared = MicMuteService()
        }
        static func HasProperty(_ d: UInt32, _ a: UnsafePointer<AudioObjectPropertyAddress>) -> Bool {
            let k = Key(d, a.pointee)
            return levels[k] != nil || (a.pointee.mSelector == kAudioDevicePropertyMute
                && (muteElements[k] != nil || (a.pointee.mElement == 0 && mute[d] != nil)))
        }
        static func IsPropertySettable(
            _ d: UInt32, _ a: UnsafePointer<AudioObjectPropertyAddress>,
            _ v: UnsafeMutablePointer<DarwinBoolean>
        ) -> OSStatus {
            v.pointee = DarwinBoolean(!readOnly.contains(Key(d, a.pointee)))
            return noErr
        }
        static func GetPropertyDataSize(
            _ d: UInt32, _ a: UnsafePointer<AudioObjectPropertyAddress>, _ q: UInt32,
            _ qp: UnsafeRawPointer?, _ size: UnsafeMutablePointer<UInt32>
        ) -> OSStatus {
            if a.pointee.mSelector == kAudioDevicePropertyStreamConfiguration {
                size.pointee = UInt32(
                    MemoryLayout<AudioBufferList>.size + max(0, (streamChannels[d] ?? [2]).count - 1)
                        * MemoryLayout<AudioBuffer>.stride)
                return streamReadFails ? -1 : noErr
            }
            size.pointee =
                a.pointee.mSelector == kAudioHardwarePropertyDevices ? UInt32(devices.count * 4) : 4
            return noErr
        }
        static func GetPropertyData(
            _ d: UInt32, _ a: UnsafePointer<AudioObjectPropertyAddress>, _ q: UInt32,
            _ qp: UnsafeRawPointer?, _ size: UnsafeMutablePointer<UInt32>, _ p: UnsafeMutableRawPointer
        ) -> OSStatus {
            let k = Key(d, a.pointee)
            if readFails.contains(k) { return -1 }
            if let v = levels[k] {
                p.storeBytes(of: v, as: Float.self)
                return noErr
            }
            switch a.pointee.mSelector {
            case kAudioDevicePropertyStreamConfiguration:
                if streamReadFails { return -1 }
                let channels = streamChannels[d] ?? [2]
                let list = p.assumingMemoryBound(to: AudioBufferList.self)
                list.pointee.mNumberBuffers = UInt32(channels.count)
                let buffers = UnsafeMutableAudioBufferListPointer(list)
                for (i, n) in channels.enumerated() {
                    buffers[i] = AudioBuffer(mNumberChannels: n, mDataByteSize: 0, mData: nil)
                }
            case kAudioHardwarePropertyDevices:
                for (i, v) in devices.enumerated() {
                    p.storeBytes(of: v, toByteOffset: i * 4, as: UInt32.self)
                }
            case kAudioHardwarePropertyDefaultInputDevice: p.storeBytes(of: current, as: UInt32.self)
            case kAudioDevicePropertyDeviceUID, kAudioObjectPropertyName:
                p.assumingMemoryBound(to: CFString.self).pointee = (uids[d] ?? "device-\(d)") as CFString
                let callback = afterUIDRead
                afterUIDRead = nil
                callback?()
            case kAudioDevicePropertyDeviceIsAlive, kAudioDevicePropertyDeviceCanBeDefaultDevice:
                p.storeBytes(of: UInt32(1), as: UInt32.self)
            case kAudioDevicePropertyIsHidden: p.storeBytes(of: UInt32(0), as: UInt32.self)
            case kAudioDevicePropertyTransportType:
                if virtual.contains(d) {
                    p.storeBytes(of: kAudioDeviceTransportTypeVirtual, as: UInt32.self)
                } else if aggregates.contains(d) {
                    p.storeBytes(of: kAudioDeviceTransportTypeAggregate, as: UInt32.self)
                } else {
                    return -1
                }
            case kAudioDevicePropertyDeviceIsRunningSomewhere:
                p.storeBytes(of: UInt32(running.contains(d) ? 1 : 0), as: UInt32.self)
            case kAudioDevicePropertyMute:
                guard let v = muteElements[k] ?? (a.pointee.mElement == 0 ? mute[d] : nil) else { return -1 }
                p.storeBytes(of: v, as: UInt32.self)
            default: return -1
            }
            return noErr
        }
        static func SetPropertyData(
            _ d: UInt32, _ a: UnsafePointer<AudioObjectPropertyAddress>, _ q: UInt32,
            _ qp: UnsafeRawPointer?, _ size: UInt32, _ p: UnsafeRawPointer
        ) -> OSStatus {
            let k = Key(d, a.pointee)
            writes.append(k)
            if writeFails.contains(k) { return -1 }
            if ignoreWrites || ignoredWrites.contains(k) { return noErr }
            if a.pointee.mSelector == kAudioHardwarePropertyDefaultInputDevice {
                current = p.load(as: UInt32.self)
                return noErr
            }
            if a.pointee.mSelector == kAudioDevicePropertyMute {
                if muteElements[k] != nil {
                    muteElements[k] = p.load(as: UInt32.self)
                } else if a.pointee.mElement == 0, mute[d] != nil {
                    mute[d] = p.load(as: UInt32.self)
                } else {
                    return -1
                }
                return noErr
            }
            guard levels[k] != nil else { return -1 }
            levels[k] = p.load(as: Float.self)
            let callback = afterWrite
            afterWrite = nil
            callback?()
            return noErr
        }
        static func AddPropertyListener(
            _ d: UInt32, _ a: UnsafePointer<AudioObjectPropertyAddress>,
            _ cb: AudioObjectPropertyListenerProc, _ client: UnsafeMutableRawPointer?
        ) -> OSStatus {
            if listenerFails { return -1 }
            listeners.insert(Key(d, a.pointee))
            return noErr
        }
        @discardableResult
        static func RemovePropertyListener(
            _ d: UInt32, _ a: UnsafePointer<AudioObjectPropertyAddress>,
            _ cb: AudioObjectPropertyListenerProc, _ client: UnsafeMutableRawPointer?
        ) -> OSStatus {
            listeners.remove(Key(d, a.pointee))
            return noErr
        }
    }
    static func run(_ suite: TestSuite) {
        func check(_ condition: @autoclosure () -> Bool, _ name: String) {
            suite.expect(condition(), name)
        }
        func near(_ x: Double?, _ y: Double) -> Bool { x.map { abs($0 - y) < 0.0001 } ?? false }
        func manager() -> AudioInputDeviceManager {
            let m = AudioInputDeviceManager()
            m.start()
            DispatchQueue.drain()
            return m
        }
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.4
        var m = manager()
        check(near(m.inputVolume, 0.4), "initial discovery publishes gain")
        m.setInputVolume(0.7)
        DispatchQueue.drain()
        check(near(m.inputVolume, 0.7), "normal write and readback")
        HAL.ignoreWrites = true
        m.setInputVolume(0.8)
        DispatchQueue.drain()
        check(near(m.inputVolume, 0.7), "successful ignored write reads back")
        HAL.ignoreWrites = false
        HAL.writeFails.insert(HAL.key(10))
        m.setInputVolume(0.9)
        DispatchQueue.drain()
        check(near(m.inputVolume, 0.7), "failed write reads back")
        m.stop()
        DispatchQueue.drain()
        check(m.inputVolume == nil && HAL.listeners.isEmpty, "stop clears volume and observers")
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.6
        HAL.readOnly.insert(HAL.key(10))
        m = manager()
        check(m.inputVolume == nil, "read-only gain hidden")
        m.stop()
        for (label, bad) in [("positive infinity", Float.infinity),
                             ("negative infinity", -Float.infinity),
                             ("NaN", Float.nan)] {
            HAL.reset()
            HAL.levels[HAL.key(10)] = bad
            m = manager()
            check(m.inputVolume == nil, "\(label) main gain is hidden")
            m.stop()
            HAL.reset()
            HAL.levels[HAL.key(10, 1)] = 0.4
            HAL.levels[HAL.key(10, 2)] = bad
            m = manager()
            check(m.inputVolume == nil, "\(label) on one channel hides the gain")
            m.stop()
        }
        HAL.reset()
        HAL.levels[HAL.key(10)] = -0.5
        m = manager()
        check(near(m.inputVolume, 0), "negative gain clamps to 0")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 1.5
        m = manager()
        check(near(m.inputVolume, 1), "gain above 1 clamps to 1")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10, 1)] = 0.2
        HAL.levels[HAL.key(10, 2)] = 0.8
        m = manager()
        check(near(m.inputVolume, 0.5), "channel mean")
        m.setInputVolume(0.6)
        DispatchQueue.drain()
        check(HAL.levels.values.allSatisfy { abs($0 - 0.6) < 0.0001 }, "writes both channels")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10, 0, kAudioHardwareServiceDeviceProperty_VirtualMainVolume)] = 0.5
        HAL.levels[HAL.key(10)] = 0.5
        HAL.levels[HAL.key(10, 1)] = 0.2
        HAL.levels[HAL.key(10, 2)] = 0.8
        m = manager()
        m.setInputVolume(0.6)
        DispatchQueue.drain()
        check(
            HAL.writes.count == 1
                && HAL.writes[0].s == kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            "virtual master preferred and channel balance intact")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.3
        m = manager()
        HAL.devices = [10, 20]
        HAL.current = 20
        m.refreshAndApply()
        m.setInputVolume(0.8)
        DispatchQueue.drain()
        check(
            m.effectiveInputDeviceUID == "device-20" && m.inputVolume == nil,
            "device changes during drag clear unsupported volume")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.4
        m = manager()
        m.scheduleVolumeRefresh(for: 10)
        DispatchQueue.main.run()
        m.halQueue.run()
        m.setInputVolume(0.9)
        DispatchQueue.main.run()
        check(near(m.inputVolume, 0.9), "older volume result cannot undo latest drag")
        DispatchQueue.drain()
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.4
        HAL.listenerFails = true
        HAL.ignoreWrites = true
        m = manager()
        m.setInputVolume(0.9)
        DispatchQueue.drain()
        check(near(m.inputVolume, 0.4), "listener failure still reads back ignored writes")
        m.stop()
        HAL.reset()
        HAL.streamChannels[10] = [1, 3]
        for channel: UInt32 in 1...4 { HAL.levels[HAL.key(10, channel)] = 0.5 }
        m = manager()
        m.setInputVolume(0)
        DispatchQueue.drain()
        check(
            near(m.inputVolume, 0) && HAL.levels[HAL.key(10, 3)] == 0 && HAL.levels[HAL.key(10, 4)] == 0,
            "all input channels across multiple streams follow the slider")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(
            MicMuteService.shared.isMuted && MicMuteService.isSilenced(10),
            "production mute falls back to zero gain")
        m.setInputVolume(0.8)
        DispatchQueue.drain()
        check(
            MicMuteService.isSilenced(10) && MicMuteService.shared.isMuted,
            "slider preserves the active gain mute")
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(
            !MicMuteService.shared.isMuted && HAL.levels[HAL.key(10)] == 0.5,
            "explicit unmute restores the saved gain")
        m.setInputVolume(0.8)
        DispatchQueue.drain()
        check(near(m.inputVolume, 0.8), "gain remains adjustable after unmute")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        HAL.mute[10] = 0
        m = manager()
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        m.setInputVolume(0.8)
        DispatchQueue.drain()
        check(MicMuteService.isSilenced(10), "hardware mute switch remains silent after gain gesture")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.setInputVolume(0.8)
        m.stop()
        DispatchQueue.drain()
        check(
            HAL.levels[HAL.key(10)] == 0.5 && m.inputVolume == nil, "stop cancels queued volume writes")

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.2
        m = manager()
        HAL.devices = [20]
        HAL.current = 20
        HAL.uids[20] = "device-10"
        HAL.levels[HAL.key(20)] = 0.7
        m.refreshAndApply()
        m.halQueue.run()
        m.scheduleVolumeRefresh(for: 10)
        DispatchQueue.main.run()
        DispatchQueue.drain()
        check(
            m.inputDevices.first?.audioObjectID == 20 && near(m.inputVolume, 0.7),
            "same UID reconnect publishes new gain despite old notification")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.2
        m = manager()
        HAL.devices = [20]
        HAL.current = 20
        HAL.levels[HAL.key(20)] = 0.7
        m.refreshAndApply()
        m.halQueue.run()
        m.scheduleVolumeRefresh(for: 10)
        DispatchQueue.main.run()
        DispatchQueue.drain()
        check(
            near(m.inputVolume, 0.7),
            "different UID reconnect publishes new gain despite old notification")
        m.stop()
        HAL.reset()
        HAL.streamChannels[10] = [4]
        HAL.levels[HAL.key(10, 3)] = 0.7
        m = manager()
        check(near(m.inputVolume, 0.7), "gain on channel 3 is discovered")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10, 1)] = 0.5
        HAL.levels[HAL.key(10, 2)] = 0.7
        HAL.readOnly.insert(HAL.key(10, 2))
        m = manager()
        m.setInputVolume(0.4)
        DispatchQueue.drain()
        check(
            HAL.levels[HAL.key(10, 2)] == 0.7 && near(m.inputVolume, 0.4), "read-only channel left intact"
        )
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.setInputVolume(-1)
        DispatchQueue.drain()
        check(near(m.inputVolume, 0), "negative volume clamped")
        m.setInputVolume(2)
        DispatchQueue.drain()
        check(near(m.inputVolume, 1), "volume above one clamped")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.scheduleVolumeRefresh(for: 10)
        m.stop()
        DispatchQueue.drain()
        check(m.inputVolume == nil && HAL.listeners.isEmpty, "pending read canceled by stop")
        m.start()
        DispatchQueue.drain()
        check(near(m.inputVolume, 0.5), "restart rediscovers volume")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.setPreferredInputDeviceUID("missing")
        DispatchQueue.drain()
        check(
            m.preferredUnavailable && m.effectiveInputDeviceUID == "device-10"
                && near(m.inputVolume, 0.5), "missing preference uses active input")
        m.setPreferredInputDeviceUID(nil)
        DispatchQueue.drain()
        check(
            !m.preferredUnavailable && near(m.inputVolume, 0.5), "clear missing preference preserves gain"
        )
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        HAL.devices = [10, 20]
        HAL.levels[HAL.key(20)] = 0.8
        m.setPreferredInputDeviceUID("device-20")
        DispatchQueue.drain()
        check(
            HAL.current == 20 && near(m.inputVolume, 0.8), "preferred input selected with its own gain")
        m.stop()
        check(HAL.current == 10, "stop restores original input selection")

        // Audio device priority: a microphone it puts in use becomes the
        // system's own choice, so quitting leaves it there. Only a change made
        // by the saved preferred microphone is undone.
        func priorityManager() -> AudioInputDeviceManager {
            HAL.reset()
            HAL.devices = [10, 20, 30]
            HAL.levels[HAL.key(10)] = 0.5
            HAL.levels[HAL.key(20)] = 0.5
            HAL.levels[HAL.key(30)] = 0.5
            let m = manager()
            m.setInputPriorityActive(true)
            DispatchQueue.drain()
            m.setCurrentInputDeviceUID("device-20")
            DispatchQueue.drain()
            return m
        }
        m = priorityManager()
        check(HAL.current == 20, "a priority pick becomes the system input")
        m.stop()
        check(HAL.current == 20, "quitting keeps the microphone the priority list picked")
        m = priorityManager()
        m.setInputPriorityActive(false)
        DispatchQueue.drain()
        m.stop()
        check(HAL.current == 20, "turning priority off does not make quitting undo its pick")
        m = priorityManager()
        m.setInputPriorityActive(false)
        DispatchQueue.drain()
        m.setPreferredInputDeviceUID("device-30")
        DispatchQueue.drain()
        check(HAL.current == 30, "the saved preferred microphone takes over once priority is off")
        m.stop()
        check(HAL.current == 20, "quitting then goes back to the microphone the priority list picked")

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.6
        m = manager()
        for _ in 0..<20 { m.scheduleVolumeRefresh(for: 10) }
        DispatchQueue.main.run()
        check(m.halQueue.work.isEmpty, "superseded callback burst does not issue stale read")
        DispatchQueue.drain()
        check(
            near(m.inputVolume, 0.6) && m.halQueue.work.isEmpty,
            "callback burst settles without recurring work")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.6
        HAL.readFails.insert(HAL.key(10))
        m = manager()
        check(m.inputVolume == nil, "unreadable gain hidden")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10, 0, kAudioHardwareServiceDeviceProperty_VirtualMainVolume)] = 0.6
        HAL.levels[HAL.key(10)] = 0.6
        HAL.writeFails.insert(HAL.key(10, 0, kAudioHardwareServiceDeviceProperty_VirtualMainVolume))
        m = manager()
        m.setInputVolume(0.2)
        DispatchQueue.drain()
        check(
            HAL.writes.count == 2 && HAL.levels[HAL.key(10)] == 0.2,
            "failed virtual master falls back to scalar")
        m.stop()

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.setInputVolume(0.8)
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(
            MicMuteService.shared.isMuted && HAL.levels[HAL.key(10)] == 0,
            "mute requested after a queued adjustment wins")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.setInputVolume(0.8)
        MicMuteService.shared.setMuted(true)
        MicMuteService.shared.halQueue.run()
        DispatchQueue.main.run()
        MicMuteService.shared.setMuted(false)
        MicMuteService.shared.halQueue.run()
        DispatchQueue.main.run()
        DispatchQueue.drain()
        check(
            !MicMuteService.shared.isMuted && HAL.levels[HAL.key(10)] == 0.5,
            "mute and unmute invalidate a drag from before the mute")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        HAL.afterWrite = { MicMuteService.shared.setMuted(true) }
        m.setInputVolume(0.8)
        DispatchQueue.drain()
        check(
            MicMuteService.shared.isMuted && HAL.levels[HAL.key(10)] == 0,
            "mute serializes after an adjustment already writing")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        MicMuteService.shared.setMuted(true)
        MicMuteService.shared.syncWithPreferences()
        m.setInputVolume(0.8)
        DispatchQueue.drain()
        check(
            HAL.levels[HAL.key(10)] == 0 && MicMuteService.shared.isMuted,
            "preference sync cannot reopen a pending mute")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        HAL.writeFails.insert(HAL.key(10))
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        HAL.writeFails = []
        m.setInputVolume(0.8)
        DispatchQueue.drain()
        check(
            !MicMuteService.shared.isMuted && near(m.inputVolume, 0.8),
            "a failed mute does not permanently disable gain control")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.setInputVolume(0.8)
        m.stop()
        m.start()
        DispatchQueue.drain()
        check(
            HAL.levels[HAL.key(10)] == 0.5 && near(m.inputVolume, 0.5),
            "stop and restart do not revive an old gain adjustment")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.setInputVolume(0.8)
        HAL.current = 20
        HAL.devices = [10, 20]
        HAL.levels[HAL.key(20)] = 0.2
        DispatchQueue.drain()
        check(HAL.writes.isEmpty, "current hardware input overrides an outdated cached selection")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.setInputVolume(0.8)
        HAL.uids[10] = "replacement"
        DispatchQueue.drain()
        check(HAL.writes.isEmpty, "recycled audio object cannot receive an old gain adjustment")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.setInputVolume(0.8)
        m.setPreferredInputDeviceUID("missing")
        DispatchQueue.drain()
        check(
            HAL.writes.isEmpty && near(m.inputVolume, 0.5),
            "a new preference cancels earlier adjustments even if effective input stays the same")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.setInputVolume(.nan)
        m.setInputVolume(.infinity)
        DispatchQueue.drain()
        check(
            HAL.writes.isEmpty && near(m.inputVolume, 0.5),
            "nonfinite gain requests do not write or publish")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.setInputVolume(0.8)
        HAL.afterUIDRead = { m.stop() }
        DispatchQueue.drain()
        check(
            HAL.writes.isEmpty && m.inputVolume == nil,
            "stop during hardware identity validation cancels the pending gain write")
        m.stop()

        HAL.reset()
        HAL.streamChannels[10] = []
        m = manager()
        check(m.inputVolume == nil, "zero input channels expose no gain control")
        m.stop()
        HAL.reset()
        HAL.streamReadFails = true
        HAL.levels[HAL.key(10)] = 0.5
        m = manager()
        m.setInputVolume(0.8)
        DispatchQueue.drain()
        check(near(m.inputVolume, 0.8), "master gain works even if channel discovery fails")
        m.stop()
        HAL.reset()
        HAL.streamReadFails = true
        HAL.levels[HAL.key(10, 1)] = 0.5
        m = manager()
        check(m.inputVolume == nil, "channel discovery failure does not guess channel addresses")
        m.stop()
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        HAL.readOnly.insert(HAL.key(10))
        HAL.running = [10]
        NotchService.shared.showsMicrophone = true
        NotchService.shared.microphone = []
        NotchService.shared.reactions = []
        NotchService.shared.retractions = 0
        QuickToolHUD.messages = []
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(QuickToolHUD.messages == ["mute partial"]
                && NotchService.shared.microphone.isEmpty
                && NotchService.shared.reactions.isEmpty
                && NotchService.shared.retractions == 1,
              "a wholly refused mute warns and retracts an older island confirmation")
        check(!MicMuteService.shared.isMuted
                && !UserDefaults.standard.bool(forKey: DefaultsKey.micMuteActive)
                && !MicMuteService.shared.hasOutstandingClaims
                && MicMuteService.shared.inputVolumeAdjustmentLifetime != nil
                && HAL.levels[HAL.key(10)] == 0.5,
              "a wholly refused mute keeps its state off and the original gain unclaimed")
        HAL.reset()
        HAL.mute[10] = 0
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        HAL.writeFails.insert(HAL.key(10, 0, kAudioDevicePropertyMute))
        NotchService.shared.microphone = []
        NotchService.shared.reactions = []
        NotchService.shared.retractions = 0
        QuickToolHUD.messages = []
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(QuickToolHUD.messages == ["unmute partial"]
                && NotchService.shared.microphone.isEmpty
                && NotchService.shared.reactions.isEmpty
                && NotchService.shared.retractions == 1,
              "a wholly refused unmute warns without announcing that mute is off")
        check(MicMuteService.shared.isMuted && MicMuteService.shared.hasOutstandingClaims
                && UserDefaults.standard.bool(forKey: DefaultsKey.micMuteActive)
                && MicMuteService.shared.inputVolumeAdjustmentLifetime == nil
                && HAL.mute[10] == 1,
              "a wholly refused unmute preserves the state and claim for retry")
        HAL.writeFails = []
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(!MicMuteService.shared.isMuted && !MicMuteService.shared.hasOutstandingClaims
                && HAL.mute[10] == 0,
              "retrying a refused unmute releases the device still owned by the app")
        HAL.reset()
        HAL.mute[10] = 0
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        HAL.mute[10] = 0
        HAL.running = [10]
        HAL.writeFails.insert(HAL.key(10, 0, kAudioDevicePropertyMute))
        NotchService.shared.microphone = []
        NotchService.shared.retractions = 0
        QuickToolHUD.messages = []
        MicMuteService.shared.syncWithPreferences()
        DispatchQueue.drain()
        check(QuickToolHUD.messages.isEmpty && NotchService.shared.microphone.isEmpty
                && NotchService.shared.retractions == 0,
              "a failed background reapply stays silent instead of repeating the warning")
        NotchService.shared.showsMicrophone = false
        HAL.reset()
        HAL.devices = [10, 20]
        HAL.levels[HAL.key(10)] = 0.5
        HAL.levels[HAL.key(20)] = 0.5
        HAL.readOnly.insert(HAL.key(20))
        HAL.running = [20]
        QuickToolHUD.messages = []
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(
            QuickToolHUD.messages == ["mute partial"] && HAL.levels[HAL.key(20)] == 0.5,
            "a microphone left open is announced instead of a plain mute")
        HAL.reset()
        HAL.devices = [10, 20]
        HAL.mute[10] = 0
        HAL.mute[20] = 0
        QuickToolHUD.messages = []
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        HAL.writeFails.insert(HAL.key(20, 0, kAudioDevicePropertyMute))
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(
            QuickToolHUD.messages == ["muted", "unmute partial"] && HAL.mute[10] == 0 && HAL.mute[20] == 1,
            "a claimed microphone that stays muted is announced instead of a plain unmute")
        HAL.reset()
        HAL.devices = [10, 20]
        HAL.levels[HAL.key(10)] = 0.5
        HAL.mute[20] = 1
        QuickToolHUD.messages = []
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(
            QuickToolHUD.messages == ["muted"] && MicMuteService.isSilenced(10),
            "every microphone silent, one by the user, still announces a plain mute")
        HAL.reset()
        HAL.devices = [10, 30]
        HAL.levels[HAL.key(10)] = 0.5
        HAL.aggregates = [30]
        HAL.running = [30]
        QuickToolHUD.messages = []
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(
            QuickToolHUD.messages == ["muted"] && MicMuteService.isSilenced(10),
            "an aggregate with no mute or level of its own does not make the mute partial")
        HAL.reset()
        HAL.devices = [10, 40]
        HAL.levels[HAL.key(10)] = 0.5
        QuickToolHUD.messages = []
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(
            QuickToolHUD.messages == ["muted"] && MicMuteService.isSilenced(10),
            "an idle microphone with no mute or level of its own does not make the mute partial")
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        NotchService.shared.showsMicrophone = true
        NotchService.shared.reactions = []
        QuickToolHUD.messages = []
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(
            QuickToolHUD.messages.isEmpty && NotchService.shared.microphone == [true, false],
            "with Dynamic Island showing it, the switch reports there instead of a floating confirmation")
        check(NotchService.shared.reactions == [.hush, .perk],
              "the companion hushes as the microphone mutes and perks up as it opens")
        HAL.reset()
        HAL.devices = [10, 20]
        HAL.levels[HAL.key(10)] = 0.5
        HAL.levels[HAL.key(20)] = 0.5
        HAL.readOnly.insert(HAL.key(20))
        HAL.running = [20]
        NotchService.shared.microphone = []
        NotchService.shared.retractions = 0
        QuickToolHUD.messages = []
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(
            QuickToolHUD.messages == ["mute partial"] && NotchService.shared.microphone.isEmpty,
            "a microphone left open keeps its whole warning in the floating confirmation")
        check(NotchService.shared.retractions == 1,
              "a partial result takes back the island notice of the press before it")
        NotchService.shared.showsMicrophone = false
        NotchService.shared.microphone = []
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        HAL.levels[HAL.key(10, 1)] = 1
        HAL.levels[HAL.key(10, 2)] = 0.6
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(
            MicMuteService.shared.isMuted && HAL.levels[HAL.key(10)] == 0
                && HAL.levels[HAL.key(10, 1)] == 0 && HAL.levels[HAL.key(10, 2)] == 0,
            "a gain mute lowers the main level and every channel")
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(
            HAL.levels[HAL.key(10)] == 0.5 && HAL.levels[HAL.key(10, 1)] == 1
                && HAL.levels[HAL.key(10, 2)] == 0.6,
            "a gain unmute puts back the main level and the balance between channels")
        HAL.reset()
        HAL.levels[HAL.key(10, 1)] = 0.8
        HAL.levels[HAL.key(10, 2)] = 0.4
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(
            HAL.levels[HAL.key(10, 1)] == 0.8 && HAL.levels[HAL.key(10, 2)] == 0.4,
            "a device with channel levels only keeps their balance through a gain mute")
        // What a version without saved channel levels leaves behind: the main
        // level and both channels at zero, with only the main level saved.
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0
        HAL.levels[HAL.key(10, 1)] = 0
        HAL.levels[HAL.key(10, 2)] = 0
        UserDefaults.standard.set(true, forKey: DefaultsKey.micMuteActive)
        UserDefaults.standard.set(["device-10": 0.5], forKey: DefaultsKey.micMuteSavedVolumes)
        UserDefaults.standard.set(["device-10"], forKey: DefaultsKey.micMuteMutedDevices)
        MicMuteService.shared = MicMuteService()
        MicMuteService.shared.syncWithPreferences()
        DispatchQueue.drain()
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(
            !MicMuteService.shared.isMuted && HAL.levels[HAL.key(10)] == 0.5
                && HAL.levels[HAL.key(10, 1)] == 0.5 && HAL.levels[HAL.key(10, 2)] == 0.5,
            "an unmute after updating brings back the channels an earlier version lowered")

        HAL.reset()
        HAL.mute[10] = 1
        HAL.levels[HAL.key(10)] = 0.5
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(HAL.mute[10] == 1 && HAL.levels[HAL.key(10)] == 0,
              "mute also zeros gain when the user already engaged the hardware switch")
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(HAL.mute[10] == 1 && HAL.levels[HAL.key(10)] == 0.5
                && !MicMuteService.shared.hasOutstandingClaims,
              "unmute preserves the user's pre-existing hardware mute while restoring gain")

        let firstMute = HAL.key(10, 1, kAudioDevicePropertyMute)
        let secondMute = HAL.key(10, 2, kAudioDevicePropertyMute)
        HAL.reset()
        HAL.muteElements = [firstMute: 1, secondMute: 0]
        check(!MicMuteService.isSilenced(10), "one muted channel does not silence the whole input")
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(HAL.muteElements[firstMute] == 1 && HAL.muteElements[secondMute] == 1
                && MicMuteService.isSilenced(10), "channel-only mute closes every input channel")
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(HAL.muteElements[firstMute] == 1 && HAL.muteElements[secondMute] == 0,
              "channel-only unmute preserves independently muted channels")

        HAL.reset()
        HAL.streamChannels[10] = [1]
        HAL.muteElements[firstMute] = 0
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(MicMuteService.isSilenced(10), "a mono input needs no nonexistent second mute switch")
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(HAL.muteElements[firstMute] == 0, "a mono channel mute restores normally")

        HAL.reset()
        HAL.devices = [10, 20]
        HAL.mute[10] = 0
        HAL.levels[HAL.key(10)] = 0.5
        HAL.readOnly.insert(HAL.key(10))
        HAL.levels[HAL.key(20)] = 0.4
        QuickToolHUD.messages = []
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        check(HAL.mute[10] == 1 && HAL.levels[HAL.key(10)] == 0.5
                && QuickToolHUD.messages == ["mute partial"]
                && UserDefaults.standard.stringArray(forKey: DefaultsKey.micMuteMutedDevices)?.contains("device-10") == true,
              "a successful switch with refused gain retains its partial change for restore")
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(HAL.mute[10] == 0 && HAL.levels[HAL.key(20)] == 0.4
                && !MicMuteService.shared.hasOutstandingClaims,
              "partial mute releases both the changed switch and the other microphone")

        for ignoredControl in [HAL.key(10, 0, kAudioDevicePropertyMute), HAL.key(10)] {
            HAL.reset()
            HAL.mute[10] = 0
            HAL.levels[HAL.key(10)] = 0.5
            MicMuteService.shared.setMuted(true)
            DispatchQueue.drain()
            HAL.ignoredWrites.insert(ignoredControl)
            MicMuteService.shared.setMuted(false)
            DispatchQueue.drain()
            check(MicMuteService.shared.isMuted && MicMuteService.shared.hasOutstandingClaims
                    && (HAL.mute[10] == 1 || HAL.levels[HAL.key(10)] == 0),
                  "an ignored switch or volume restore retains the obligation despite another successful control")
            HAL.ignoredWrites = []
            MicMuteService.shared.setMuted(false)
            DispatchQueue.drain()
            check(HAL.mute[10] == 0 && HAL.levels[HAL.key(10)] == 0.5
                    && !MicMuteService.shared.hasOutstandingClaims,
                  "retry restores the original state after an ignored control write")
        }

        HAL.reset()
        HAL.muteElements = [firstMute: 0, secondMute: 0]
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        HAL.writeFails.insert(secondMute)
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(HAL.muteElements[firstMute] == 0 && HAL.muteElements[secondMute] == 1
                && MicMuteService.shared.hasOutstandingClaims,
              "a later channel failure cannot be hidden by an earlier successful unmute")
        HAL.writeFails = []
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(HAL.muteElements[secondMute] == 0 && !MicMuteService.shared.hasOutstandingClaims,
              "a later channel can be restored on retry without losing its snapshot")

        HAL.reset()
        HAL.mute[10] = 0
        HAL.levels[HAL.key(10)] = 0.5
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        HAL.readFails.insert(HAL.key(10))
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(HAL.levels[HAL.key(10)] == 0 && MicMuteService.shared.hasOutstandingClaims
                && !(UserDefaults.standard.dictionary(forKey: DefaultsKey.micMuteSavedControls) ?? [:]).isEmpty,
              "an unreadable zeroed volume retains its saved level after clearing the switch")
        HAL.readFails = []
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(HAL.levels[HAL.key(10)] == 0.5 && HAL.mute[10] == 0
                && !MicMuteService.shared.hasOutstandingClaims,
              "the original volume returns once the property can be read again")

        HAL.reset()
        HAL.mute[10] = 0
        HAL.levels[HAL.key(10)] = 0.5
        HAL.levels[HAL.key(10, 1)] = 0
        HAL.levels[HAL.key(10, 2)] = 0.6
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        MicMuteService.shared = MicMuteService()
        MicMuteService.shared.syncWithPreferences()
        DispatchQueue.drain()
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(HAL.levels[HAL.key(10)] == 0.5 && HAL.levels[HAL.key(10, 1)] == 0
                && HAL.levels[HAL.key(10, 2)] == 0.6 && HAL.mute[10] == 0,
              "the exact zero channel and other levels survive a relaunch while muted")

        HAL.reset()
        HAL.streamChannels[10] = [4]
        for channel in 1...4 { HAL.levels[HAL.key(10, UInt32(channel))] = Float(channel) / 10 }
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        let raisedChannel = HAL.key(10, 3)
        check(HAL.listeners.contains(raisedChannel), "mute watches channels beyond the stereo pair")
        HAL.levels[raisedChannel] = 0.9
        var changedAddress = AudioObjectPropertyAddress(mSelector: raisedChannel.s,
                                                        mScope: kAudioDevicePropertyScopeInput,
                                                        mElement: raisedChannel.e)
        _ = MicMuteService.listenerCallback(10, 1, &changedAddress, MicMuteService.shared.listenerClient)
        DispatchQueue.drain()
        check(HAL.levels[raisedChannel] == 0 && MicMuteService.isSilenced(10),
              "a listener reasserts mute when a later channel rises while the first stays at zero")
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check((1...4).allSatisfy { HAL.levels[HAL.key(10, UInt32($0))] == Float($0) / 10 },
              "reapplying an external gain change preserves every original channel level")

        HAL.reset()
        let virtualMain = HAL.key(10, 0, kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        HAL.levels[virtualMain] = 0.5
        HAL.levels[HAL.key(10, 1)] = 0
        HAL.levels[HAL.key(10, 2)] = 0.5
        HAL.afterWrite = {
            HAL.levels[HAL.key(10, 1)] = 0
            HAL.levels[HAL.key(10, 2)] = 0
        }
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(HAL.levels[virtualMain] == 0.5 && HAL.levels[HAL.key(10, 1)] == 0
                && HAL.levels[HAL.key(10, 2)] == 0.5,
              "channel snapshots precede the virtual master write that also changes their levels")

        HAL.reset()
        HAL.mute[10] = 0
        HAL.levels[HAL.key(10)] = 0.5
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        HAL.devices = []
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(!MicMuteService.shared.isMuted && MicMuteService.shared.hasOutstandingClaims,
              "an unplugged microphone keeps its control snapshot after mute is switched off")
        HAL.devices = [20]
        HAL.uids[20] = "device-10"
        HAL.mute[20] = 1
        HAL.levels[HAL.key(20)] = 0
        MicMuteService.shared.reapplyIfNeeded()
        DispatchQueue.drain()
        check(HAL.mute[20] == 0 && HAL.levels[HAL.key(20)] == 0.5
                && !MicMuteService.shared.hasOutstandingClaims,
              "a returning device restores by stable uid even after its audio object id changes")

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        HAL.devices = []
        AppFeature.micMuteAvailable = false
        MicMuteService.shared.syncWithPreferences()
        DispatchQueue.drain()
        var devicesChanged = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                        mScope: kAudioObjectPropertyScopeGlobal,
                                                        mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        check(HAL.listeners.contains(Key(system, devicesChanged)),
              "disabling mic mute keeps device discovery until an unplugged microphone is restored")
        HAL.devices = [10]
        if HAL.listeners.contains(Key(system, devicesChanged)) {
            _ = MicMuteService.listenerCallback(system, 1, &devicesChanged, MicMuteService.shared.listenerClient)
        }
        DispatchQueue.drain()
        check(HAL.levels[HAL.key(10)] == 0.5 && !MicMuteService.shared.hasOutstandingClaims && HAL.listeners.isEmpty,
              "a claimed microphone regains its volume on reconnection with the feature disabled")

        HAL.reset()
        HAL.mute[10] = 1
        HAL.levels[HAL.key(10)] = 0.5
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        AppFeature.micMuteAvailable = false
        MicMuteService.shared.syncWithPreferences()
        DispatchQueue.drain()
        check(!MicMuteService.shared.isMuted && !MicMuteService.shared.hasOutstandingClaims
                && HAL.mute[10] == 1 && HAL.levels[HAL.key(10)] == 0.5 && HAL.listeners.isEmpty,
              "disabling the feature restores only its own changes and removes all listeners")

        HAL.reset()
        HAL.mute[10] = 0
        HAL.levels[HAL.key(10)] = 0.5
        MicMuteService.shared.setMuted(true)
        MicMuteService.shared.unmuteForTeardown()
        DispatchQueue.drain()
        check(HAL.mute[10] == 0 && HAL.levels[HAL.key(10)] == 0.5
                && !MicMuteService.shared.hasOutstandingClaims && HAL.listeners.isEmpty,
              "teardown drains an in-flight combined mute and restores its exact controls")

        for mainMute in [UInt32(0), 1] {
            HAL.reset()
            HAL.mute[10] = mainMute
            HAL.levels[HAL.key(10, 1)] = 0
            HAL.levels[HAL.key(10, 2)] = 0.5
            HAL.muteElements[firstMute] = 1
            UserDefaults.standard.set(true, forKey: DefaultsKey.micMuteActive)
            UserDefaults.standard.set(["device-10"], forKey: DefaultsKey.micMuteMutedDevices)
            MicMuteService.shared = MicMuteService()
            MicMuteService.shared.syncWithPreferences()
            DispatchQueue.drain()
            MicMuteService.shared.setMuted(false)
            DispatchQueue.drain()
            check(HAL.mute[10] == 0 && HAL.levels[HAL.key(10, 2)] == 0.5
                    && HAL.levels[HAL.key(10, 1)] == 0 && HAL.muteElements[firstMute] == 1
                    && !MicMuteService.shared.hasOutstandingClaims,
                  "a legacy switch mute preserves the channel mix even if another client already released the switch")
        }

        HAL.reset()
        HAL.mute[10] = 0
        HAL.levels[HAL.key(10)] = 0
        UserDefaults.standard.set(0.625, forKey: DefaultsKey.micMuteSavedVolume)
        UserDefaults.standard.set(["device-10"], forKey: DefaultsKey.micMuteMutedDevices)
        MicMuteService.shared.syncWithPreferences()
        DispatchQueue.drain()
        check(HAL.levels[HAL.key(10)] == 0.625 && !MicMuteService.shared.hasOutstandingClaims,
              "a zeroed legacy gain mute still uses its saved fallback when the main switch is off")

        HAL.reset()
        HAL.mute[10] = 1
        HAL.levels[HAL.key(10)] = 0
        HAL.muteElements[firstMute] = 1
        UserDefaults.standard.set(["device-10"], forKey: DefaultsKey.micMuteMutedDevices)
        MicMuteService.shared.syncWithPreferences()
        DispatchQueue.drain()
        check(HAL.mute[10] == 0 && HAL.levels[HAL.key(10)] == 0 && HAL.muteElements[firstMute] == 1
                && !MicMuteService.shared.hasOutstandingClaims,
              "a pending legacy unmute restores only the claimed main switch when the microphone returns")

        HAL.reset()
        var now: TimeInterval = 10
        MicMuteService.shared = MicMuteService(uptime: { now })
        let retryService = MicMuteService.shared
        HAL.uids[10] = "MSLoopbackDriverDevice_UID"
        HAL.devices = [10, 20]
        HAL.levels[HAL.key(10)] = 0.5
        HAL.levels[HAL.key(20)] = 0.75
        HAL.ignoredWrites.insert(HAL.key(10))
        retryService.setMuted(true)
        DispatchQueue.drain()
        var refusedLevel = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                                      mScope: kAudioDevicePropertyScopeInput,
                                                      mElement: kAudioObjectPropertyElementMain)
        func changed(_ device: UInt32) {
            _ = MicMuteService.listenerCallback(device, 1, &refusedLevel, MicMuteService.shared.listenerClient)
            DispatchQueue.drain()
        }
        for _ in 0..<10 { changed(10) }
        let refusingWrites = HAL.writes.filter { $0 == HAL.key(10) }.count
        check(refusingWrites == 3 && HAL.listeners.contains(HAL.key(10)),
              "a refusing driver stops receiving writes from its callbacks but remains watched")
        let backoffGeneration = retryService.applyGeneration
        UserDefaults.standard.writtenKeys = []
        for _ in 0..<8 {
            _ = MicMuteService.listenerCallback(10, 1, &refusedLevel, retryService.listenerClient)
        }
        DispatchQueue.drain()
        check(retryService.applyGeneration == backoffGeneration + 1 && UserDefaults.standard.writtenKeys.isEmpty
                && HAL.writes.filter { $0 == HAL.key(10) }.count == refusingWrites
                && retryService.retryDeadline == now + 0.25,
              "a callback burst during driver backoff preserves the retry deadline without writing hardware or defaults")
        HAL.levels[HAL.key(20)] = 0.8
        changed(20)
        check(HAL.levels[HAL.key(20)] == 0 && HAL.writes.filter { $0 == HAL.key(10) }.count == refusingWrites,
              "another input is silenced immediately without retrying the refusing device")
        now += 0.25
        retryService.halQueue.runTimers()
        check(HAL.writes.filter { $0 == HAL.key(10) }.count == refusingWrites + 1
                && retryService.retryDeadline == now + 0.5,
              "a refusing device retries without a notification and doubles its backoff")
        HAL.ignoredWrites.removeAll()
        HAL.levels[HAL.key(10)] = 0
        changed(10)
        HAL.levels[HAL.key(10)] = 0.5
        changed(10)
        check(HAL.levels[HAL.key(10)] == 0 && retryService.retryDeadline == nil,
              "delayed silence restores immediate enforcement on the next gain change")
        retryService.setMuted(false)
        DispatchQueue.drain()
        retryService.halQueue.runTimers()
        check(HAL.levels[HAL.key(10)] == 0.5 && HAL.levels[HAL.key(20)] == 0.75,
              "a canceled retry cannot remute inputs after an explicit unmute")

        HAL.reset()
        now = 20
        MicMuteService.shared = MicMuteService(uptime: { now })
        HAL.virtual = [10]
        HAL.levels[HAL.key(10)] = 1
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        for _ in 0..<10 {
            HAL.levels[HAL.key(10)] = 1
            changed(10)
        }
        check(HAL.writes.filter { $0 == HAL.key(10) }.count == 3,
              "a virtual driver that resets after successful readback cannot loop on its own notifications")
        now += 0.25
        MicMuteService.shared.halQueue.runTimers()
        check(HAL.levels[HAL.key(10)] == 0, "a virtual driver that recovers without notifying is silenced")
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        now += 1
        MicMuteService.shared.halQueue.runTimers()
        check(HAL.levels[HAL.key(10)] == 1, "an explicit unmute cancels a pending virtual driver retry")

        HAL.reset()
        now = 30
        MicMuteService.shared = MicMuteService(uptime: { now })
        HAL.virtual = [10]
        HAL.levels[HAL.key(10)] = 1
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        for _ in 0..<3 {
            HAL.levels[HAL.key(10)] = 1
            changed(10)
        }
        let runningKey = HAL.key(10, 0, kAudioDevicePropertyDeviceIsRunningSomewhere)
        check(HAL.listeners.contains(runningKey) && MicMuteService.shared.retryDeadline != nil,
              "a virtual driver in backoff keeps its recording-start listener")
        HAL.running = [10]
        var runningAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                                        mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        _ = MicMuteService.listenerCallback(10, 1, &runningAddress, MicMuteService.shared.listenerClient)
        DispatchQueue.drain()
        for _ in 0..<5 {
            HAL.levels[HAL.key(10)] = 1
            changed(10)
            check(HAL.levels[HAL.key(10)] == 0, "a recording virtual input is immediately silenced")
        }
        check(MicMuteService.shared.retryDeadline == nil,
              "starting capture bypasses a previously idle virtual input's backoff")

        HAL.reset()
        now = 40
        MicMuteService.shared = MicMuteService(uptime: { now })
        HAL.uids = [10: "first input"]
        HAL.virtual = [10]
        HAL.levels[HAL.key(10)] = 0.5
        HAL.ignoredWrites = [HAL.key(10)]
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        changed(10)
        changed(10)
        let hotPlugged = MicMuteService.shared
        HAL.ignoredWrites = []
        HAL.uids = [10: "replacement input"]
        HAL.levels[HAL.key(10)] = 0.35
        changed(10)
        check(HAL.levels[HAL.key(10)] == 0 && hotPlugged.retryDeadline == nil,
              "a new UID reusing an old audio object ID is not subject to the old cooldown")
        hotPlugged.setMuted(false)
        DispatchQueue.drain()
        now += 1
        hotPlugged.halQueue.runTimers()
        check(HAL.levels[HAL.key(10)] == 0.35 && hotPlugged.hasOutstandingClaims,
              "the new input restores its own gain and retains the disconnected input's separate claim")

        HAL.reset()
        now = 50
        MicMuteService.shared = MicMuteService(uptime: { now })
        HAL.virtual = [10]
        HAL.levels[HAL.key(10)] = 0.5
        HAL.ignoredWrites = [HAL.key(10)]
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        changed(10)
        changed(10)
        HAL.levels[HAL.key(10)] = 0.2
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        check(MicMuteService.shared.isMuted && MicMuteService.shared.retryDeadline != nil,
              "a wholly failed manual unmute keeps the active mute's retry")
        AppFeature.micMuteAvailable = false
        MicMuteService.shared.syncWithPreferences()
        DispatchQueue.drain()
        check(!MicMuteService.shared.isMuted && MicMuteService.shared.retryDeadline == nil,
              "disabling the feature cancels mute retries even if unmute fails")
        MicMuteService.shared.unmuteForTeardown()
        HAL.ignoredWrites = []
        now += 1
        MicMuteService.shared.halQueue.runTimers()
        check(!MicMuteService.shared.isMuted && MicMuteService.shared.retryDeadline == nil
                && HAL.levels[HAL.key(10)] == 0.2,
              "teardown cancels retries even when the audio driver refuses restoration")

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        HAL.ignoreWrites = true
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        for _ in 0..<5 { changed(10) }
        check(MicMuteService.shared.retryDeadline == nil && HAL.writes.filter { $0 == HAL.key(10) }.count == 6,
              "an unclassified or physical microphone never enters virtual-driver backoff")
        HAL.ignoreWrites = false
        changed(10)
        check(HAL.levels[HAL.key(10)] == 0, "a slow physical microphone is silenced on its next change")

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        HAL.levels[HAL.key(10)] = 0.5
        HAL.afterWrite = { HAL.levels[HAL.key(10)] = 0.5 }
        _ = MicMuteService.listenerCallback(10, 1, &refusedLevel, MicMuteService.shared.listenerClient)
        DispatchQueue.drain()
        check(HAL.listeners.contains(HAL.key(10)),
              "a gain raised again right after the re-mute keeps the microphone watched")

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        var changedLevel = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                                      mScope: kAudioDevicePropertyScopeInput,
                                                      mElement: kAudioObjectPropertyElementMain)
        let sweepsBefore = MicMuteService.shared.applyGeneration
        UserDefaults.standard.writtenKeys = []
        for _ in 0..<5 {
            _ = MicMuteService.listenerCallback(10, 1, &changedLevel, MicMuteService.shared.listenerClient)
        }
        DispatchQueue.drain()
        check(MicMuteService.shared.applyGeneration == sweepsBefore + 1,
              "a burst of device changes is answered by one sweep")
        check(UserDefaults.standard.writtenKeys.isEmpty,
              "a re-assert that finds everything muted writes no preferences")
        let service = MicMuteService.shared
        let timersBefore = DispatchQueue.main.timedEnqueues
        HAL.levels[HAL.key(10)] = 0.5
        _ = MicMuteService.listenerCallback(10, 1, &changedLevel, service.listenerClient)
        DispatchQueue.main.run()
        check(DispatchQueue.main.timedEnqueues == timersBefore && service.halQueue.work.count == 1,
              "the first callback queues an audio sweep immediately, without a mute delay")
        let firstSweep = service.applyGeneration
        // Let main handle each arrival separately while the audio queue is busy.
        for _ in 0..<8 {
            _ = MicMuteService.listenerCallback(10, 1, &changedLevel, service.listenerClient)
            DispatchQueue.main.run()
        }
        check(service.applyGeneration == firstSweep && service.halQueue.work.count == 1,
              "a busy audio queue never accumulates additional listener sweeps")
        service.halQueue.run()
        HAL.levels[HAL.key(10)] = 0.75
        DispatchQueue.drain()
        check(service.applyGeneration == firstSweep + 1 && HAL.levels[HAL.key(10)] == 0,
              "one trailing sweep covers changes the busy sweep missed")

        HAL.writeFails.insert(HAL.key(10))
        QuickToolHUD.messages = []
        _ = MicMuteService.listenerCallback(10, 1, &changedLevel, service.listenerClient)
        service.setMuted(false)
        DispatchQueue.main.run()
        service.syncWithPreferences()
        DispatchQueue.drain()
        check(QuickToolHUD.messages == ["unmute partial"] && service.isMuted && service.hasOutstandingClaims,
              "an older device notification or preference sync cannot hide a failed manual unmute")
        HAL.writeFails = []
        service.setMuted(false)
        DispatchQueue.drain()
        check(!service.isMuted && HAL.levels[HAL.key(10)] == 0.5,
              "a later manual retry restores the original input gain")

        HAL.reset()
        let stopped = MicMuteService.shared
        HAL.levels[HAL.key(10)] = 0.65
        HAL.mute[20] = 1
        HAL.devices = [10, 20]
        stopped.toggle()
        stopped.toggle()
        check(!stopped.wantsMute, "a second toggle cancels a mute that is still on the audio queue")
        QuickToolHUD.messages = []
        _ = MicMuteService.listenerCallback(10, 1, &changedLevel, stopped.listenerClient)
        stopped.unmuteForTeardown()
        check(stopped.halQueue.work.isEmpty && HAL.levels[HAL.key(10)] == 0.65 && HAL.mute[20] == 1,
              "teardown drains a queued mute and unmute without opening a user-muted input")
        DispatchQueue.drain()
        check(HAL.listeners.isEmpty && !stopped.isMuted && QuickToolHUD.messages.isEmpty,
              "old callbacks cannot publish, remute or reinstall listeners after teardown")

        HAL.reset()
        let removed = MicMuteService.shared
        HAL.levels[HAL.key(10)] = 0.6
        removed.setMuted(true)
        DispatchQueue.drain()
        HAL.devices = []
        removed.unmuteForTeardown()
        _ = MicMuteService.listenerCallback(system, 1, &devicesChanged, removed.listenerClient)
        DispatchQueue.drain()
        check(removed.hasOutstandingClaims && HAL.listeners.isEmpty,
              "a late HAL callback for an absent claim cannot reinstall listeners after teardown")

        // Deliver a topology callback before the manual sweep, and change the
        // device list after that sweep but before it can publish on main.
        for mute in [true, false] {
            HAL.reset()
            HAL.levels[HAL.key(10)] = 0.5
            HAL.levels[HAL.key(20)] = 0.75
            let pending = MicMuteService.shared
            if !mute {
                HAL.devices = [10, 20]
                pending.setMuted(true)
                DispatchQueue.drain()
                HAL.devices = [10]
            }
            pending.setMuted(mute)
            _ = MicMuteService.listenerCallback(system, 1, &devicesChanged, pending.listenerClient)
            DispatchQueue.main.run()
            check(UserDefaults.standard.bool(forKey: DefaultsKey.micMuteActive) != mute
                    && pending.halQueue.work.count == 1,
                  "a device change during a manual request cannot queue the stale persisted state")
            pending.halQueue.run()
            HAL.devices = [10, 20]
            DispatchQueue.drain()
            check(pending.isMuted == mute
                    && UserDefaults.standard.bool(forKey: DefaultsKey.micMuteActive) == mute
                    && HAL.levels[HAL.key(10)] == (mute ? 0 : 0.5)
                    && HAL.levels[HAL.key(20)] == (mute ? 0 : 0.75),
                  "the requested mute or unmute reaches a device that arrives before publication")
        }

        // Opt-in input volume lock: only the locked microphone, never while
        // muted, and a bounded number of restores when a write does not stick.
        func lockedLevel(_ device: UInt32 = 10) -> Double? { HAL.levels[HAL.key(device)].map(Double.init) }
        func externalChange(_ lock: AudioInputDeviceManager, to level: Float, device: UInt32 = 10) {
            HAL.levels[HAL.key(device)] = level
            lock.scheduleVolumeRefresh(for: device)
            DispatchQueue.drain()
        }
        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.6
        var lock = manager()
        externalChange(lock, to: 0.3)
        check(near(lockedLevel(), 0.3) && near(lock.inputVolume, 0.3), "without the lock an external change stays")
        lock.setInputVolumeLockEnabled(true)
        check(lock.inputVolumeLockEnabled && lock.inputVolumeLockDeviceUID == "device-10"
                && near(UserDefaults.standard.double(forKey: DefaultsKey.inputVolumeLockLevel), 0.3)
                && UserDefaults.standard.bool(forKey: DefaultsKey.inputVolumeLockEnabled),
              "turning the lock on saves the microphone and its current level")
        externalChange(lock, to: 0.9)
        check(near(lockedLevel(), 0.3) && near(lock.inputVolume, 0.3) && !lock.inputVolumeLockFailed,
              "an external change returns to the locked level")
        lock.setInputVolume(0.7)
        DispatchQueue.drain()
        externalChange(lock, to: 0.1)
        check(near(lockedLevel(), 0.7) && near(UserDefaults.standard.double(forKey: DefaultsKey.inputVolumeLockLevel), 0.7),
              "a level chosen in Vorssaint becomes the locked level")
        lock.setInputVolumeLockEnabled(false)
        externalChange(lock, to: 0.2)
        check(!lock.inputVolumeLockEnabled && near(lockedLevel(), 0.2),
              "turning the lock off stops enforcement at once")

        lock.setInputVolumeLockEnabled(true)
        lock.stop()
        HAL.levels[HAL.key(10)] = 0.45
        lock = manager()
        check(lock.inputVolumeLockEnabled && near(lockedLevel(), 0.2),
              "the lock and its level survive a relaunch and apply to the same microphone")
        lock.stop()

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        UserDefaults.standard.set(true, forKey: DefaultsKey.inputVolumeLockEnabled)
        UserDefaults.standard.set("device-10", forKey: DefaultsKey.inputVolumeLockDeviceUID)
        lock = manager()
        check(!lock.inputVolumeLockEnabled && near(lockedLevel(), 0.5),
              "a lock without a saved level never forces the microphone to zero")
        lock.stop()

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        lock = manager()
        lock.setInputVolumeLockEnabled(true)
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        lock.scheduleVolumeRefresh(for: 10)
        DispatchQueue.drain()
        check(MicMuteService.shared.isMuted && MicMuteService.isSilenced(10) && !lock.inputVolumeLockFailed,
              "the lock never undoes Mic Mute")
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        externalChange(lock, to: 0.8)
        check(!MicMuteService.shared.isMuted && near(lockedLevel(), 0.5),
              "the locked level resumes after an explicit unmute")
        lock.stop()

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        lock = manager()
        MicMuteService.shared.setMuted(true)
        DispatchQueue.drain()
        lock.setInputVolumeLockEnabled(true)
        check(!lock.inputVolumeLockEnabled, "a muted microphone cannot be locked at its silent level")
        MicMuteService.shared.setMuted(false)
        DispatchQueue.drain()
        lock.stop()

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        HAL.mute[10] = 0
        lock = manager()
        lock.setInputVolumeLockEnabled(true)
        HAL.mute[10] = 1
        HAL.writes = []
        externalChange(lock, to: 0.2)
        check(near(lockedLevel(), 0.2) && !HAL.writes.contains(HAL.key(10)) && !lock.inputVolumeLockFailed,
              "the lock does not write a level under the device's own mute")
        lock.stop()

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        lock = manager()
        lock.setInputVolumeLockEnabled(true)
        HAL.ignoreWrites = true
        HAL.writes = []
        externalChange(lock, to: 0.2)
        check(lock.inputVolumeLockFailed && HAL.writes.filter { $0 == HAL.key(10) }.count == 3,
              "an ignored restore stops after a bounded number of writes and reports it")
        HAL.writes = []
        externalChange(lock, to: 0.25)
        check(HAL.writes.isEmpty, "a failed lock stops writing")
        HAL.ignoreWrites = false
        lock.setInputVolume(0.6)
        DispatchQueue.drain()
        check(!lock.inputVolumeLockFailed && near(lockedLevel(), 0.6), "a new level clears the failure")
        lock.stop()

        // F-01: a channel-only microphone's mean must not certify a restore
        // that only reached some of its channels. Verification now reads
        // every writable channel back, not just the single-slider mean.
        func lockedChannelLock() -> AudioInputDeviceManager {
            HAL.reset()
            HAL.streamChannels[10] = [4]
            for channel in 1...4 { HAL.levels[HAL.key(10, UInt32(channel))] = 0.5 }
            let m = manager()
            m.setInputVolumeLockEnabled(true)
            HAL.writes = []
            return m
        }
        let channelKeys = (1...4).map { HAL.key(10, UInt32($0)) }
        func externalChannelChange(_ lock: AudioInputDeviceManager, _ levels: [Float]) {
            for (key, level) in zip(channelKeys, levels) { HAL.levels[key] = level }
            lock.scheduleVolumeRefresh(for: 10)
            DispatchQueue.drain()
        }
        lock = lockedChannelLock()
        HAL.writeFails = Set(channelKeys.prefix(2))
        externalChannelChange(lock, [0.2, 0.8, 0.3, 0.3])
        check(HAL.writes == channelKeys
                && HAL.levels[channelKeys[0]] == 0.2 && HAL.levels[channelKeys[1]] == 0.8
                && HAL.levels[channelKeys[2]] == 0.5 && HAL.levels[channelKeys[3]] == 0.5,
              "F-01 a balanced partial write failure leaves two channels untouched")
        check(lock.inputVolumeLockFailed,
              "F-01 the masked balanced mean no longer certifies this restore as a success")
        HAL.writeFails = []
        lock.stop()

        lock = lockedChannelLock()
        HAL.ignoredWrites = Set(channelKeys.prefix(2))
        externalChannelChange(lock, [0.2, 0.8, 0.3, 0.3])
        check(near(lock.inputVolume, 0.5), "F-01 ignored channel writes also balance the mean at target")
        check(lock.inputVolumeLockFailed,
              "F-01 a driver that reports success but ignores a channel write still stops enforcement")
        HAL.ignoredWrites = []
        lock.stop()

        lock = lockedChannelLock()
        externalChannelChange(lock, [0.2, 0.8, 0.3, 0.3])
        check(HAL.writes == channelKeys && channelKeys.allSatisfy { HAL.levels[$0] == 0.5 }
                && near(lock.inputVolume, 0.5) && !lock.inputVolumeLockFailed,
              "F-01 an all-success restore still verifies and applies every channel")
        HAL.writes = []
        externalChannelChange(lock, [0.1, 0.9, 0.2, 0.4])
        check(HAL.writes == channelKeys && channelKeys.allSatisfy { HAL.levels[$0] == 0.5 }
                && near(lock.inputVolume, 0.5) && !lock.inputVolumeLockFailed,
              "F-01 a verified lock keeps enforcing on a later coalesced event")
        lock.stop()

        HAL.reset()
        HAL.levels[HAL.key(10)] = 0.5
        HAL.levels[HAL.key(20)] = 0.3
        HAL.devices = [10, 20]
        lock = manager()
        lock.setInputVolumeLockEnabled(true)
        HAL.current = 20
        lock.refreshAndApply()
        DispatchQueue.drain()
        externalChange(lock, to: 0.35, device: 20)
        check(lock.effectiveInputDeviceUID == "device-20" && near(lockedLevel(20), 0.35),
              "another default microphone never receives the locked level")
        HAL.uids[30] = "device-10"
        HAL.devices = [20, 30]
        HAL.levels[HAL.key(30)] = 0.1
        HAL.current = 30
        lock.refreshAndApply()
        DispatchQueue.drain()
        check(lock.effectiveInputDeviceUID == "device-10" && near(lockedLevel(30), 0.5),
              "the locked microphone gets its level back when it reconnects")
        lock.stop()
    }
}
