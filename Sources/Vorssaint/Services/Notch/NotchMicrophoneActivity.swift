// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreAudio
import Foundation

/// Whether any process records from a microphone: the moment the system's
/// island grows its orange privacy indicator. Read from Core Audio's process
/// objects, which report input per process, so a headset that only plays
/// does not count. Listeners run on the main queue and only while started.
final class NotchMicrophoneActivity {
    static let shared = NotchMicrophoneActivity()

    /// False while stopped.
    private(set) var isActive = false
    /// Called on the main queue when `isActive` changes while listening.
    /// Starting and stopping set it without a call: their caller reads it.
    var onChange: ((Bool) -> Void)?

    private var started = false
    private var observed: [AudioObjectID] = []
    private lazy var listListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        guard let self, self.started else { return }
        self.observeProcesses()
        self.update()
    }
    private lazy var inputListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.update() }

    private init() {}

    private static var processListAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyProcessObjectList,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    private static var runningInputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioProcessPropertyIsRunningInput,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    /// Starts listening; repeated calls do nothing.
    func start() {
        guard !started, #available(macOS 14.2, *) else { return }
        started = true
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.processListAddress,
                                            .main, listListener)
        observeProcesses()
        isActive = isRecording
    }

    func stop() {
        guard started else { return }
        started = false
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.processListAddress,
                                               .main, listListener)
        removeInputListeners()
        isActive = false
    }

    private func observeProcesses() {
        removeInputListeners()
        observed = Self.processes()
        for process in observed {
            AudioObjectAddPropertyListenerBlock(process, &Self.runningInputAddress, .main, inputListener)
        }
    }

    private func removeInputListeners() {
        for process in observed {
            AudioObjectRemovePropertyListenerBlock(process, &Self.runningInputAddress, .main, inputListener)
        }
        observed = []
    }

    private func update() {
        guard started else { return }
        let active = isRecording
        guard active != isActive else { return }
        isActive = active
        onChange?(active)
    }

    private var isRecording: Bool {
        observed.contains { process in
            var running: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(process, &Self.runningInputAddress, 0, nil, &size, &running) == noErr
                && running != 0
        }
    }

    private static func processes() -> [AudioObjectID] {
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &processListAddress, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &processListAddress, 0, nil, &size, &processes) == noErr else {
            return []
        }
        return Array(processes.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }
}
