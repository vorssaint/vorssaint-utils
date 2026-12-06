// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Adapted from Airband. Copyright (c) 2026 Kaeden Murphy (MIT).
// See Resources/Licenses/Airband.txt for the original license.

import CoreAudio
import Foundation

/// Keeps an AirPods CoreAudio input device warm for <100ms mic startup by attaching a silent
/// dummy IOProc with `kAudioDevicePropertyIOProcStreamUsage` zeroed out for every input and output stream.
final class AirPodsInputKeeper: @unchecked Sendable {
    private let lock = NSLock()
    private let listenerQueue = DispatchQueue(label: "com.vorssaint.airpods.inputKeeper", qos: .utility)

    private var heldDeviceID: AudioDeviceID = 0
    private var ioProcID: AudioDeviceIOProcID?
    private var aliveListener: AirPodsCoreAudioListenerToken?

    var onDeviceDied: (@Sendable (AudioDeviceID) -> Void)?

    var isHolding: Bool {
        lock.lock()
        defer { lock.unlock() }
        return ioProcID != nil && heldDeviceID != 0
    }

    var currentHeldDeviceID: AudioDeviceID {
        lock.lock()
        defer { lock.unlock() }
        return heldDeviceID
    }

    @discardableResult
    func startHolding(inputDeviceID: AudioDeviceID) -> Bool {
        lock.lock()
        if heldDeviceID == inputDeviceID && ioProcID != nil {
            lock.unlock()
            return true
        }
        lock.unlock()

        stopHolding()

        guard inputDeviceID != 0 else { return false }

        var procID: AudioDeviceIOProcID?
        let createStatus = AudioDeviceCreateIOProcIDWithBlock(&procID, inputDeviceID, nil) { _, _, _, _, _ in
            // Intentional no-op: all streams are disabled via IOProcStreamUsage.
        }
        guard createStatus == noErr, let validProcID = procID else {
            AirPodsEventLog.shared.log("AirPodsInputKeeper: AudioDeviceCreateIOProcIDWithBlock failed on device \(inputDeviceID) (\(createStatus))")
            return false
        }

        // Disable all input and output streams on this IOProc so we hold the transport warm without pulling audio buffers.
        guard disableAllStreams(deviceID: inputDeviceID, procID: validProcID, scope: kAudioDevicePropertyScopeInput),
              disableAllStreams(deviceID: inputDeviceID, procID: validProcID, scope: kAudioDevicePropertyScopeOutput)
        else {
            _ = AudioDeviceDestroyIOProcID(inputDeviceID, validProcID)
            return false
        }

        let startStatus = AudioDeviceStart(inputDeviceID, validProcID)
        guard startStatus == noErr else {
            AirPodsEventLog.shared.log("AirPodsInputKeeper: AudioDeviceStart failed on device \(inputDeviceID) (\(startStatus))")
            _ = AudioDeviceDestroyIOProcID(inputDeviceID, validProcID)
            return false
        }

        let aliveAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsAlive,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let token = AirPodsCoreAudioBluetoothHardware.shared.addPropertyListener(
            objectID: inputDeviceID,
            address: aliveAddress,
            queue: listenerQueue
        ) { [weak self] in
            guard let self else { return }
            if !AirPodsCoreAudioBluetoothHardware.shared.isAlive(inputDeviceID) {
                AirPodsEventLog.shared.log("AirPodsInputKeeper: device \(inputDeviceID) died; releasing hold")
                self.stopHolding()
                self.onDeviceDied?(inputDeviceID)
            }
        }

        lock.lock()
        heldDeviceID = inputDeviceID
        ioProcID = validProcID
        aliveListener = token
        lock.unlock()

        AirPodsEventLog.shared.log("AirPodsInputKeeper: holding input device \(inputDeviceID) with zero-stream IOProc")
        return true
    }

    func stopHolding() {
        lock.lock()
        let deviceID = heldDeviceID
        let procID = ioProcID
        let token = aliveListener
        heldDeviceID = 0
        ioProcID = nil
        aliveListener = nil
        lock.unlock()

        token?.invalidate()

        if let procID, deviceID != 0 {
            _ = AudioDeviceStop(deviceID, procID)
            _ = AudioDeviceDestroyIOProcID(deviceID, procID)
            AirPodsEventLog.shared.log("AirPodsInputKeeper: released input device \(deviceID)")
        }
    }

    deinit {
        stopHolding()
    }

    private func disableAllStreams(
        deviceID: AudioDeviceID,
        procID: AudioDeviceIOProcID,
        scope: AudioObjectPropertyScope
    ) -> Bool {
        var streamsAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &streamsAddr) else {
            return scope == kAudioDevicePropertyScopeOutput
        }
        var streamsSize: UInt32 = 0
        let sizeStatus = AudioObjectGetPropertyDataSize(deviceID, &streamsAddr, 0, nil, &streamsSize)
        guard sizeStatus == noErr else {
            // A failed input query must never start an IOProc with streams left enabled.
            return false
        }
        let streamCount = Int(streamsSize) / MemoryLayout<AudioStreamID>.size
        guard streamCount > 0 else { return true }

        // Layout of AudioHardwareIOProcStreamUsage:
        // offset 0: mIOProc (UnsafeMutableRawPointer, 8 bytes)
        // offset 8: mNumberStreams (UInt32, 4 bytes)
        // offset 12: mStreamIsOn[mNumberStreams] (UInt32[N], 4 * N bytes)
        let headerSize = MemoryLayout<UnsafeMutableRawPointer>.size + MemoryLayout<UInt32>.size
        let totalSize = headerSize + streamCount * MemoryLayout<UInt32>.size
        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: totalSize,
            alignment: MemoryLayout<UnsafeMutableRawPointer>.alignment
        )
        defer { raw.deallocate() }

        // Zero-fill entire buffer (so every mStreamIsOn[i] = 0)
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: totalSize)
        raw.storeBytes(of: procID, toByteOffset: 0, as: AudioDeviceIOProcID.self)
        raw.storeBytes(of: UInt32(streamCount), toByteOffset: MemoryLayout<UnsafeMutableRawPointer>.size, as: UInt32.self)

        var usageAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyIOProcStreamUsage,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectSetPropertyData(deviceID, &usageAddr, 0, nil, UInt32(totalSize), raw)
        if status != noErr {
            AirPodsEventLog.shared.log(
                "AirPodsInputKeeper: AudioObjectSetPropertyData(kAudioDevicePropertyIOProcStreamUsage, scope=\(scope)) failed on device \(deviceID) (\(status))"
            )
            return false
        }
        return true
    }
}
