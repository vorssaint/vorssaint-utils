// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Adapted from Airband. Copyright (c) 2026 Kaeden Murphy (MIT).
// See Resources/Licenses/Airband.txt for the original license.

import CoreAudio
import Foundation

/// Profile-guarded output volume & stereo balance helper:
/// 1. Main channel ('volm' element 0) if settable
/// 2. Explicit left (ch 1) + right (ch 2) ('volm') with 'avcp' guard & rollback so L == R always
/// 3. VirtualMainVolume ('vmvc') only as fallback (since 'vmvc' preserves pre-existing L/R asymmetry)
enum AirPodsSystemAudioVolume {
    @discardableResult
    static func setOutputVolume(
        hardware: AirPodsBluetoothAudioHardwareProviding,
        deviceID: AudioDeviceID,
        volume: Float,
        expectedProfile: UInt32?
    ) -> Bool {
        guard deviceID != 0, volume.isFinite else { return false }
        let clamped = min(max(volume, 0.0), 1.0)

        func profileMatches() -> Bool {
            guard let expected = expectedProfile else { return true }
            return hardware.currentAudioProfile(deviceID) == expected
        }

        // 1. Main channel (element 0) if directly settable
        if hardware.hasSettableVolume(deviceID, element: kAudioObjectPropertyElementMain) {
            guard profileMatches() else { return false }
            return hardware.setChannelVolume(deviceID, element: kAudioObjectPropertyElementMain, volume: clamped) == noErr
        }

        // 2. Explicit per-channel stereo write (ch 1 = Left, ch 2 = Right) with rollback guard.
        //    Writing both channels explicitly forces L == R instead of scaling an asymmetric ratio.
        let leftSettable = hardware.hasSettableVolume(deviceID, element: 1)
        let rightSettable = hardware.hasSettableVolume(deviceID, element: 2)
        if leftSettable && rightSettable {
            guard let priorLeft = hardware.getChannelVolume(deviceID, element: 1),
                  hardware.getChannelVolume(deviceID, element: 2) != nil else {
                return false
            }

            guard profileMatches() else { return false }
            guard hardware.setChannelVolume(deviceID, element: 1, volume: clamped) == noErr else {
                return false
            }

            let rightSucceeded: Bool
            if profileMatches() {
                rightSucceeded = hardware.setChannelVolume(deviceID, element: 2, volume: clamped) == noErr
            } else {
                rightSucceeded = false
            }

            if !rightSucceeded {
                if profileMatches() {
                    let rollbackStatus = hardware.setChannelVolume(deviceID, element: 1, volume: priorLeft)
                    if rollbackStatus != noErr {
                        AirPodsEventLog.shared.log(
                            "AirPodsSystemAudioVolume: could not restore left channel (\(priorLeft)) after right-channel failure (\(rollbackStatus))"
                        )
                    }
                }
                return false
            }
            return true
        }

        // 3. Fallback to VirtualMainVolume ('vmvc')
        guard profileMatches() else { return false }
        return hardware.setVirtualMainVolume(deviceID, volume: clamped) == noErr
    }

    /// Re-centers L/R channels if a Bluetooth profile transition left them asymmetric.
    @discardableResult
    static func rebalanceIfDrifted(
        hardware: AirPodsBluetoothAudioHardwareProviding,
        deviceID: AudioDeviceID,
        expectedProfile: UInt32?,
        preferredVolume: Float? = nil
    ) -> Bool {
        guard deviceID != 0, hardware.isAlive(deviceID) else { return false }
        if let expected = expectedProfile, hardware.currentAudioProfile(deviceID) != expected {
            return false
        }

        guard let left = hardware.getChannelVolume(deviceID, element: 1),
              let right = hardware.getChannelVolume(deviceID, element: 2) else {
            return false
        }

        guard abs(left - right) > 0.005 else {
            return false
        }

        let target = min(max(preferredVolume ?? max(left, right), 0.0), 1.0)
        AirPodsEventLog.shared.log(
            String(format: "[Balance] Re-centering L/R drift (L=%.2f R=%.2f -> %.2f)", left, right, target)
        )
        return setOutputVolume(
            hardware: hardware,
            deviceID: deviceID,
            volume: target,
            expectedProfile: expectedProfile
        )
    }

    static func isBalanceCentered(
        hardware: AirPodsBluetoothAudioHardwareProviding,
        deviceID: AudioDeviceID
    ) -> Bool {
        guard let left = hardware.getChannelVolume(deviceID, element: 1),
              let right = hardware.getChannelVolume(deviceID, element: 2) else {
            return true
        }
        return abs(left - right) <= 0.015
    }
}
