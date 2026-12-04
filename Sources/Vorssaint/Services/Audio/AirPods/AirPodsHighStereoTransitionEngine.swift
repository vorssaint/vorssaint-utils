// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Adapted from Airband. Copyright (c) 2026 Kaeden Murphy (MIT).
// See Resources/Licenses/Airband.txt for the original license.

import CoreAudio
import Foundation

/// The parts of `AirPodsInputKeeper` that `AirPodsStereoService` drives, so tests can substitute a recorder.
protocol AirPodsInputKeeperControlling: AnyObject, Sendable {
    var onDeviceDied: (@Sendable (AudioDeviceID) -> Void)? { get set }
    @discardableResult
    func startHolding(inputDeviceID: AudioDeviceID) -> Bool
    func stopHolding()
}

extension AirPodsInputKeeper: AirPodsInputKeeperControlling {}

/// Delays used to stay clear of the races in Apple's BTAudioHALPlugin.driver.
struct AirPodsHighStereoTimingConfig: Sendable {
    /// After stopping AirPodsInputKeeper, poll the input device's IsRunningSomewhere this often...
    var inputIdlePollInterval: TimeInterval = 0.020
    /// ...for at most this long. BTAudioHALPlugin ignores btfo=0 while the input shim's IO count is > 0.
    var inputIdleTimeout: TimeInterval = 0.300
    /// Extra settle after input IO stops, before btfo=0.
    var postInputIdleSettle: TimeInterval = 0.060
    /// After btfo=0, wait up to this long for 'avcp' to return to 'tacl' before any later btfo=1.
    var a2dpPollInterval: TimeInterval = 0.020
    var a2dpWaitTimeout: TimeInterval = 1.0
    /// After btfo=1, wait for 'avcp' == 'tsco' before starting AirPodsInputKeeper (BTAudioHALPlugin reconfigures async).
    var scoPollInterval: TimeInterval = 0.025
    var scoWaitTimeout: TimeInterval = 1.5
    var postSCOSettle: TimeInterval = 0.060
    /// After output IO looks idle, wait this long before engaging (the engine re-checks right before btfo=1).
    var audioPauseRecheckDelay: TimeInterval = 0.120
    /// Extra device rescans after an engage, to pick up the sample rate once the link settles.
    var postEngageRefreshDelays: [TimeInterval] = [0.35, 1.05]

    static let `default` = AirPodsHighStereoTimingConfig()
}

enum AirPodsHighStereoEngageOutcome: Equatable, Sendable {
    /// btfo=1 was accepted. `reachedSCO` is false if 'avcp' never reported 'tsco' within the timeout.
    case engaged(keeperHolding: Bool, reachedSCO: Bool)
    /// Output IO was running, so btfo=1 would land in 24 kHz Low Stereo. Nothing was sent.
    case outputBusy
    /// The device is already in 'tsco' (another app's mic session); BTAudioHALPlugin would ignore btfo=1.
    case waitingForA2DP
    case failed(OSStatus)
    /// A newer engage/disengage request superseded this one.
    case cancelled
}

/// Runs every btfo / AirPodsInputKeeper transition serially on one queue so a release (stop keeper,
/// wait for input IO to stop, btfo=0, wait for 'tacl') always finishes before the next btfo=1,
/// and is never aborted by a later request.
final class AirPodsHighStereoTransitionEngine: @unchecked Sendable {
    let queue: DispatchQueue

    private let hardware: AirPodsBluetoothAudioHardwareProviding
    private let keeper: AirPodsInputKeeperControlling
    private let volume: AirPodsStereoHFPVolumeController
    private let timing: AirPodsHighStereoTimingConfig

    private let generationLock = NSLock()
    private var latestGeneration: UInt64 = 0

    /// Confined to `queue`: the device we sent btfo=1 to and haven't released yet.
    private var engagedOutputID: AudioDeviceID = 0

    init(
        hardware: AirPodsBluetoothAudioHardwareProviding,
        keeper: AirPodsInputKeeperControlling,
        volume: AirPodsStereoHFPVolumeController,
        timing: AirPodsHighStereoTimingConfig,
        queue: DispatchQueue
    ) {
        self.hardware = hardware
        self.keeper = keeper
        self.volume = volume
        self.timing = timing
        self.queue = queue
    }

    /// Record the newest request. In-flight engages with an older generation stop early;
    /// releases ignore generations and always run to completion.
    func noteRequest(generation: UInt64) {
        generationLock.withLock { latestGeneration = generation }
    }

    private func isCurrent(_ generation: UInt64) -> Bool {
        generationLock.withLock { latestGeneration == generation }
    }

    func engage(
        outputID: AudioDeviceID,
        inputID: AudioDeviceID,
        holdInput: Bool,
        generation: UInt64,
        completion: @escaping @Sendable (AirPodsHighStereoEngageOutcome) -> Void
    ) {
        queue.async { [self] in
            completion(performEngage(outputID: outputID, inputID: inputID, holdInput: holdInput, generation: generation))
        }
    }

    func release(
        outputID: AudioDeviceID,
        inputID: AudioDeviceID,
        reason: String,
        completion: @escaping @Sendable () -> Void
    ) {
        queue.async { [self] in
            performRelease(outputID: outputID, inputID: inputID, reason: reason, waitForA2DP: true)
            completion()
        }
    }

    /// Start AirPodsInputKeeper on an already engaged device, only once it's in 'tsco'.
    func startKeeper(outputID: AudioDeviceID, inputID: AudioDeviceID, completion: @escaping @Sendable (Bool) -> Void) {
        queue.async { [self] in
            guard engagedOutputID == outputID, inputID != 0,
                  hardware.currentAudioProfile(outputID) == AirPodsBluetoothAudioProfile.sco.rawValue
            else {
                completion(false)
                return
            }
            completion(keeper.startHolding(inputDeviceID: inputID))
        }
    }

    func stopKeeper(completion: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            keeper.stopHolding()
            completion()
        }
    }

    /// The device vanished: drop our bookkeeping without touching btfo.
    func forget(outputID: AudioDeviceID) {
        queue.async { [self] in
            if engagedOutputID == outputID {
                engagedOutputID = 0
            }
            keeper.stopHolding()
            volume.reset()
        }
    }

    /// App termination: blocks the caller until the keeper is stopped and btfo=0 is sent.
    func shutdownSynchronously(inputID: AudioDeviceID) {
        queue.sync {
            let outputID = engagedOutputID
            guard outputID != 0 else {
                keeper.stopHolding()
                return
            }
            performRelease(outputID: outputID, inputID: inputID, reason: "app terminating", waitForA2DP: false)
        }
    }

    // MARK: - Queue-confined

    private func performEngage(
        outputID: AudioDeviceID,
        inputID: AudioDeviceID,
        holdInput: Bool,
        generation: UInt64
    ) -> AirPodsHighStereoEngageOutcome {
        guard isCurrent(generation) else { return .cancelled }
        guard hardware.isAlive(outputID) else { return .failed(kAudioHardwareBadDeviceError) }

        let profile = hardware.currentAudioProfile(outputID)
        if engagedOutputID == outputID && profile == AirPodsBluetoothAudioProfile.sco.rawValue {
            let held = holdInput && inputID != 0 ? keeper.startHolding(inputDeviceID: inputID) : false
            return .engaged(keeperHolding: held, reachedSCO: true)
        }

        // BTAudioHALPlugin ignores btfo=1 while already in tsco ("HFPStereo HFP->HFP change format, ignore").
        if profile == AirPodsBluetoothAudioProfile.sco.rawValue {
            return .waitingForA2DP
        }

        // BTUnifiedAudioDevice::SetFormat only sets mSCOFormatUpgradeStereo (48 kHz High Stereo)
        // when the virtual output device's IO count is 0. Otherwise SelectHFPCodec picks 24 kHz Low Stereo.
        if hardware.isRunningSomewhere(outputID) {
            AirPodsEventLog.shared.log("Output IO is running on device \(outputID); holding off btfo=1 to avoid 24 kHz Low Stereo")
            return .outputBusy
        }

        volume.prepareForEntry(outputDeviceID: outputID)
        guard isCurrent(generation) else {
            volume.reset()
            return .cancelled
        }

        let status = hardware.setBluetoothFormat(outputID, format: AirPodsBluetoothAudioProperty.formatStereoHFP)
        guard status == noErr else {
            volume.reset()
            return .failed(status)
        }
        engagedOutputID = outputID

        // BTAudioHALPlugin finishes the SCO reconfigure asynchronously; starting IO on the input shim
        // before 'avcp' reports 'tsco' races it.
        let reachedSCO = poll(interval: timing.scoPollInterval, timeout: timing.scoWaitTimeout) {
            !self.isCurrent(generation)
                || self.hardware.currentAudioProfile(outputID) == AirPodsBluetoothAudioProfile.sco.rawValue
        }
        guard isCurrent(generation) else { return .cancelled }

        guard reachedSCO else {
            AirPodsEventLog.shared.log(
                "Device \(outputID) didn't report 'tsco' within \(Int(timing.scoWaitTimeout * 1000))ms of btfo=1; deferring AirPodsInputKeeper"
            )
            return .engaged(keeperHolding: false, reachedSCO: false)
        }

        // Idle entry: put the saved A2DP volume back now instead of leaving bluetoothd's cached HFP level.
        volume.applySavedVolumeForIdleEntry(outputDeviceID: outputID)

        sleep(timing.postSCOSettle)
        guard isCurrent(generation) else { return .cancelled }

        let held = holdInput && inputID != 0 ? keeper.startHolding(inputDeviceID: inputID) : false
        return .engaged(keeperHolding: held, reachedSCO: true)
    }

    private func performRelease(outputID: AudioDeviceID, inputID: AudioDeviceID, reason: String, waitForA2DP: Bool) {
        let wasEngaged = engagedOutputID == outputID
        if wasEngaged {
            engagedOutputID = 0
        }
        let alive = hardware.isAlive(outputID)

        let plan = wasEngaged && alive ? volume.fadeOutForRelease(outputDeviceID: outputID) : nil

        keeper.stopHolding()

        guard wasEngaged, alive else {
            if let plan {
                volume.completeRelease(outputDeviceID: outputID, plan: plan)
            }
            return
        }

        // BTAudioHALPlugin drops btfo=0 ("HFPStereo Transit out of HFP profile ignored") while the
        // input shim still has IO running, so wait for our IOProc to actually stop.
        if inputID != 0 {
            let idle = poll(interval: timing.inputIdlePollInterval, timeout: timing.inputIdleTimeout) {
                !self.hardware.isRunningSomewhere(inputID)
            }
            if !idle {
                AirPodsEventLog.shared.log(
                    "Input device \(inputID) still running \(Int(timing.inputIdleTimeout * 1000))ms after releasing AirPodsInputKeeper (another app using the mic?); btfo=0 may be ignored"
                )
            }
            sleep(timing.postInputIdleSettle)
        }

        AirPodsEventLog.shared.log("Releasing High Stereo on device \(outputID) (\(reason))")
        hardware.setBluetoothFormat(outputID, format: AirPodsBluetoothAudioProperty.formatA2DP)

        if waitForA2DP {
            let backInA2DP = poll(interval: timing.a2dpPollInterval, timeout: timing.a2dpWaitTimeout) {
                !self.hardware.isAlive(outputID)
                    || self.hardware.currentAudioProfile(outputID) == AirPodsBluetoothAudioProfile.a2dp.rawValue
            }
            if !backInA2DP {
                AirPodsEventLog.shared.log(
                    "Device \(outputID) still not in 'tacl' \(Int(timing.a2dpWaitTimeout * 1000))ms after btfo=0"
                )
            }
        }

        if let plan {
            volume.completeRelease(outputDeviceID: outputID, plan: plan)
        }
    }

    private func poll(interval: TimeInterval, timeout: TimeInterval, until condition: () -> Bool) -> Bool {
        let deadline = DispatchTime.now() + timeout
        while true {
            if condition() { return true }
            if DispatchTime.now() >= deadline { return false }
            sleep(interval)
        }
    }

    private func sleep(_ seconds: TimeInterval) {
        if seconds > 0 {
            Thread.sleep(forTimeInterval: seconds)
        }
    }
}
