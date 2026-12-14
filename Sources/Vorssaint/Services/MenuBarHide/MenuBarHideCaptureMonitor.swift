// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
//
// Adapted from Hidden Bar (https://github.com/consolelabs/hidden), MIT License:
// Copyright (c) 2019 Dwarves Foundation
// Copyright (c) 2026 Console Labs
// See Resources/LICENSE-HiddenBar.txt for license details.

import CoreAudio
import CoreMediaIO
import Foundation

/// Monitors whether any process is actively capturing from a microphone or
/// camera without requiring mic/camera permissions. Used on macOS 27 to expand
/// hidden icons once when capture starts so macOS can show the privacy indicator capsule.
final class MenuBarHideCaptureMonitor {
    var onChange: (() -> Void)?

    private var processes: [AudioObjectID] = []
    private var cameras: [CMIOObjectID] = []
    private let id: Int
    private var clientData: UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: id) }

    private static var nextID = 0
    private static var live: [Int: WeakBox] = [:]

    private final class WeakBox {
        weak var monitor: MenuBarHideCaptureMonitor?
        init(_ monitor: MenuBarHideCaptureMonitor) { self.monitor = monitor }
    }

    private static let audioListener: AudioObjectPropertyListenerProc = { _, _, _, clientData in
        MenuBarHideCaptureMonitor.notify(clientData)
        return noErr
    }

    private static let cameraListener: CMIOObjectPropertyListenerProc = { _, _, _, clientData in
        MenuBarHideCaptureMonitor.notify(clientData)
        return noErr
    }

    private static func notify(_ clientData: UnsafeMutableRawPointer?) {
        let id = Int(bitPattern: clientData)
        DispatchQueue.main.async { live[id]?.monitor?.devicesDidChange() }
    }

    init() {
        Self.nextID += 1
        id = Self.nextID
        Self.live[id] = WeakBox(self)
        if #available(macOS 14.2, *) {
            var processList = Self.audioAddress(kAudioHardwarePropertyProcessObjectList)
            AudioObjectAddPropertyListener(AudioObjectID(kAudioObjectSystemObject), &processList, Self.audioListener, clientData)
        }
        var cameraList = Self.cameraAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        CMIOObjectAddPropertyListener(CMIOObjectID(kCMIOObjectSystemObject), &cameraList, Self.cameraListener, clientData)
        track()
    }

    deinit {
        untrack()
        if #available(macOS 14.2, *) {
            var processList = Self.audioAddress(kAudioHardwarePropertyProcessObjectList)
            AudioObjectRemovePropertyListener(AudioObjectID(kAudioObjectSystemObject), &processList, Self.audioListener, clientData)
        }
        var cameraList = Self.cameraAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        CMIOObjectRemovePropertyListener(CMIOObjectID(kCMIOObjectSystemObject), &cameraList, Self.cameraListener, clientData)
        Self.live[id] = nil
    }

    var isActive: Bool {
        if #available(macOS 14.2, *) {
            if processes.contains(where: { Self.audioFlag(kAudioProcessPropertyIsRunningInput, of: $0) }) {
                return true
            }
        }
        return cameras.contains { Self.cameraIsRunning($0) }
    }

    private func devicesDidChange() {
        untrack()
        track()
        onChange?()
    }

    private func track() {
        if #available(macOS 14.2, *) {
            processes = Self.audioObjects(kAudioHardwarePropertyProcessObjectList)
            var running = Self.audioAddress(kAudioProcessPropertyIsRunningInput)
            for process in processes {
                AudioObjectAddPropertyListener(process, &running, Self.audioListener, clientData)
            }
        }
        cameras = Self.cameraDevices()
        var running = Self.cameraAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
        for camera in cameras {
            CMIOObjectAddPropertyListener(camera, &running, Self.cameraListener, clientData)
        }
    }

    private func untrack() {
        if #available(macOS 14.2, *) {
            var running = Self.audioAddress(kAudioProcessPropertyIsRunningInput)
            for process in processes {
                AudioObjectRemovePropertyListener(process, &running, Self.audioListener, clientData)
            }
            processes = []
        }
        var running = Self.cameraAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
        for camera in cameras {
            CMIOObjectRemovePropertyListener(camera, &running, Self.cameraListener, clientData)
        }
        cameras = []
    }

    private static func audioAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func audioObjects(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = audioAddress(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var objects = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &objects) == noErr else {
            return []
        }
        return objects
    }

    private static func audioFlag(_ selector: AudioObjectPropertySelector, of object: AudioObjectID) -> Bool {
        var address = audioAddress(selector)
        var flag: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &flag) == noErr else { return false }
        return flag != 0
    }

    private static func cameraAddress(_ selector: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: selector,
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
    }

    private static func cameraDevices() -> [CMIOObjectID] {
        var address = cameraAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<CMIOObjectID>.size
        var devices = [CMIOObjectID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, size, &used, &devices) == noErr else {
            return []
        }
        return devices
    }

    private static func cameraIsRunning(_ device: CMIOObjectID) -> Bool {
        var address = cameraAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
        var flag: UInt32 = 0
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &flag) == noErr else {
            return false
        }
        return flag != 0
    }
}
