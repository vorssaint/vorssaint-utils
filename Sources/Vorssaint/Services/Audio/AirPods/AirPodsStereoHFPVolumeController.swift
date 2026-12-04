// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Adapted from Airband. Copyright (c) 2026 Kaeden Murphy (MIT).
// See Resources/Licenses/Airband.txt for the original license.

import AudioToolbox
import CoreAudio
import Foundation

/// What `fadeOutForRelease` learned before btfo=0, handed back to `completeRelease`.
struct AirPodsStereoHFPReleasePlan: Sendable {
    let generation: UInt64
    let manualHFPVolume: Float?
    let isAlive: Bool
}

struct AirPodsStereoHFPTransitionConfig: Sendable {
    var fadeOutDuration: TimeInterval = 0.06
    var fadeOutSteps: Int = 4
    var fadeOutMaxDuration: TimeInterval = 0.12
    var postFadeOutSettle: TimeInterval = 0.015
    var entryFadeInDuration: TimeInterval = 0.14
    var entryFadeInSteps: Int = 8
    var entrySettleDelay: TimeInterval = 0.85
    var volumeSyncInterval: TimeInterval = 0.15
    var volumeSyncTimeout: TimeInterval = 2.0
    var rebalanceCheckDelays: [TimeInterval] = [0.15, 0.45, 0.90]
    /// Idle entry (no audio playing): after restoring the saved volume on 'tsco', re-assert it at these
    /// delays (from btfo=1) through bluetoothd's settle window, then capture `settledSCOLevel`.
    var idleEntryReassertDelays: [TimeInterval] = [0.25, 0.60, 0.95]
    /// Any volume change within this long of first seeing 'tsco' is bluetoothd's cached HFP push, never the user.
    var idleEntrySpikeWindow: TimeInterval = 0.40
    /// Levels at or below this are bluetoothd's stale post-fade cache, never a deliberate user volume.
    var staleSCOVolumeCeiling: Float = 0.06
    /// Never save or restore a volume quieter than this (it's left over from a fade, not the user's level).
    var minimumRestorableVolume: Float = 0.02

    static let `default` = AirPodsStereoHFPTransitionConfig()
}

/// Manages smooth, centered, pop-free volume handoffs between A2DP ('tacl') and Stereo HFP ('tsco'):
/// - Snapshots A2DP volume before btfo=1 (never a near-zero leftover from a fade-out).
/// - Idle entry (the normal path): restores that volume, centered, as soon as 'avcp' reads 'tsco', and
///   re-asserts it through bluetoothd's settle window so SCO never stays at bluetoothd's cached ~0 level.
/// - Watches 'avcp', 'vmvc', AND wildcard 'volm' during the 0.85s bringup window, immediately clamping
///   any stale/loud cached HFP volume pushed by bluetoothd down to 0.0 until the link settles.
/// - Fades Stereo HFP volume smoothly 0 -> savedVolume (sine ease-out, explicit L+R) once settled.
/// - Re-verifies L/R channel balance after both entry and exit transitions.
/// - Syncs manual user volume adjustments in Stereo HFP back to A2DP on exit.
final class AirPodsStereoHFPVolumeController: @unchecked Sendable {
    private let hardware: AirPodsBluetoothAudioHardwareProviding
    private let config: AirPodsStereoHFPTransitionConfig
    private let queue = DispatchQueue(label: "com.vorssaint.airpods.stereoHFPVolume", qos: .userInitiated)
    private let listenerQueue = DispatchQueue(label: "com.vorssaint.airpods.volumeListeners", qos: .userInitiated)

    private var generation: UInt64 = 0
    private var activeOutputID: AudioDeviceID = 0
    private var savedA2DPVolume: Float?
    private var settledSCOLevel: Float?
    private var syncVolumeToA2DP: Bool = false
    private var isFadedOut: Bool = false
    private var awaitingEntryFadeIn: Bool = false
    private var userBalanceWasCentered: Bool = true
    private var idleRestore: IdleEntryRestore?

    /// State for restoring `savedA2DPVolume` onto Stereo HFP when entering while nothing is playing.
    private struct IdleEntryRestore {
        let target: Float
        let startedAt = Date()
        /// When we first saw 'tsco' and wrote `target`; nil until then.
        var appliedAt: Date?
        /// Levels bluetoothd pushed during bringup; seeing one of these again is bluetoothd, not the user.
        var staleLevels: [Float] = []
        var userTookOver = false
    }

    private var entryListeners: [AirPodsCoreAudioListenerToken] = []
    private var entryFadeWorkItem: DispatchWorkItem?
    private var syncWorkItem: DispatchWorkItem?
    private var rebalanceWorkItems: [DispatchWorkItem] = []
    private var idleRestoreWorkItems: [DispatchWorkItem] = []

    init(
        hardware: AirPodsBluetoothAudioHardwareProviding = AirPodsCoreAudioBluetoothHardware.shared,
        config: AirPodsStereoHFPTransitionConfig = .default
    ) {
        self.hardware = hardware
        self.config = config
    }

    /// Call on a background queue immediately before sending `btfo = 1`.
    func prepareForEntry(outputDeviceID: AudioDeviceID) {
        queue.sync {
            guard outputDeviceID != 0 else { return }
            generation &+= 1
            let gen = generation
            cancelPendingWorkLocked()

            activeOutputID = outputDeviceID
            settledSCOLevel = nil
            syncVolumeToA2DP = false

            let currentProfile = hardware.currentAudioProfile(outputDeviceID)
            let isPlaying = hardware.isRunningSomewhere(outputDeviceID)

            let wasMidTransition = isFadedOut || awaitingEntryFadeIn
            if !wasMidTransition {
                userBalanceWasCentered = AirPodsSystemAudioVolume.isBalanceCentered(hardware: hardware, deviceID: outputDeviceID)
            }
            // The A2DP level is the user's real volume whether or not audio is playing, so always snapshot it.
            // Only fall back to a non-A2DP reading if we have nothing better and aren't mid-fade.
            if currentProfile == AirPodsBluetoothAudioProfile.a2dp.rawValue || (savedA2DPVolume == nil && !wasMidTransition) {
                snapshotSavedVolumeLocked(deviceID: outputDeviceID)
            }
            isFadedOut = false
            awaitingEntryFadeIn = false

            guard let targetVolume = savedA2DPVolume, targetVolume >= config.minimumRestorableVolume else {
                scheduleSettledCaptureLocked(deviceID: outputDeviceID, generation: gen)
                scheduleRebalanceChecksLocked(
                    deviceID: outputDeviceID,
                    expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue,
                    preferredVolume: savedA2DPVolume,
                    expectedGen: gen
                )
                return
            }

            guard isPlaying else {
                // The normal path: btfo=1 is only sent while output IO is idle. bluetoothd brings SCO up at
                // its cached HFP volume (near 0 if the last release faded out), so put the A2DP level back.
                beginIdleEntryRestoreLocked(deviceID: outputDeviceID, target: targetVolume, generation: gen)
                return
            }

            // Hold Stereo HFP clamped at 0 while bluetoothd pushes its cached HFP volume during bringup.
            awaitingEntryFadeIn = true
            installEntryClampListenersLocked(deviceID: outputDeviceID, expectedGen: gen)

            let work = DispatchWorkItem { [weak self] in
                self?.performEntryFadeInLocked(deviceID: outputDeviceID, expectedGen: gen)
            }
            entryFadeWorkItem = work
            queue.asyncAfter(deadline: .now() + config.entrySettleDelay, execute: work)
        }
    }

    /// Call once 'avcp' reports 'tsco' after btfo=1. If entry happened while idle, writes `savedA2DPVolume`
    /// (centered, L == R) now instead of waiting for the property listener or the next re-assert.
    func applySavedVolumeForIdleEntry(outputDeviceID: AudioDeviceID) {
        queue.async { [weak self] in
            guard let self else { return }
            self.handleIdleRestoreEventLocked(deviceID: outputDeviceID, expectedGen: self.generation)
        }
    }

    /// True while an idle entry is still restoring/re-asserting the saved volume. For tests.
    var isIdleEntryRestorePending: Bool {
        queue.sync { idleRestore != nil }
    }

    /// Fades Stereo HFP smoothly to 0 (if playing), executes `releaseAction` (btfo=0 / stop keeper),
    /// syncs any manual HFP volume adjustment back to A2DP once 'avcp' flips to 'tacl',
    /// and verifies L/R balance stays centered after the switch. `releaseAction` always runs.
    func fadeOutAndRelease(
        outputDeviceID: AudioDeviceID,
        releaseAction: @escaping @Sendable () -> Void,
        completion: (@Sendable () -> Void)? = nil
    ) {
        queue.async { [weak self] in
            guard let self else {
                releaseAction()
                completion?()
                return
            }
            let plan = self.fadeOutLocked(outputDeviceID: outputDeviceID)
            releaseAction()
            self.completeReleaseLocked(outputDeviceID: outputDeviceID, plan: plan)
            completion?()
        }
    }

    /// Blocking: snapshots the user's HFP volume and fades Stereo HFP to 0 (if playing).
    /// The caller sends btfo=0, then calls `completeRelease`.
    func fadeOutForRelease(outputDeviceID: AudioDeviceID) -> AirPodsStereoHFPReleasePlan {
        queue.sync { fadeOutLocked(outputDeviceID: outputDeviceID) }
    }

    /// Schedules the A2DP volume sync and balance checks after btfo=0 was sent.
    func completeRelease(outputDeviceID: AudioDeviceID, plan: AirPodsStereoHFPReleasePlan) {
        queue.async { [weak self] in
            self?.completeReleaseLocked(outputDeviceID: outputDeviceID, plan: plan)
        }
    }

    private func fadeOutLocked(outputDeviceID: AudioDeviceID) -> AirPodsStereoHFPReleasePlan {
        generation &+= 1
        let gen = generation
        // Mid-bringup volume belongs to bluetoothd/us, not the user, unless they already took over.
        let wasClamped = awaitingEntryFadeIn || (idleRestore.map { !$0.userTookOver } ?? false)
        awaitingEntryFadeIn = false
        idleRestore = nil
        cancelPendingWorkLocked()

        let isAlive = hardware.isAlive(outputDeviceID)
        let currentProfile = isAlive ? hardware.currentAudioProfile(outputDeviceID) : nil
        let isInSCO = currentProfile == AirPodsBluetoothAudioProfile.sco.rawValue
        let isPlaying = isAlive && hardware.isRunningSomewhere(outputDeviceID)
        let currentVolume = isAlive ? readStableVolumeLocked(deviceID: outputDeviceID) : nil

        if !isFadedOut && !wasClamped {
            userBalanceWasCentered = AirPodsSystemAudioVolume.isBalanceCentered(hardware: hardware, deviceID: outputDeviceID)
        }

        // Only treat HFP volume as a manual user change if we finished entering and weren't clamped/faded
        var manualHFPVolume: Float?
        if let cur = currentVolume, isInSCO, !isFadedOut, !wasClamped {
            let reference = settledSCOLevel ?? savedA2DPVolume
            if let reference, abs(cur - reference) > 0.025 {
                manualHFPVolume = cur
                syncVolumeToA2DP = true
                // A near-zero level would make the next entry restore silence; keep the last audible one.
                if cur >= config.minimumRestorableVolume {
                    savedA2DPVolume = cur
                }
            }
        }

        // Smoothly fade Stereo HFP volume -> 0 before btfo=0 so A2DP handoff doesn't pop
        if isInSCO && isPlaying, !wasClamped, let startVol = currentVolume, startVol > 0.005 {
            AirPodsEventLog.shared.log(
                String(format: "[StereoHFP] Fading volume %.2f -> 0 before btfo=0 on device %u", startVol, outputDeviceID)
            )
            isFadedOut = true
            let steps = max(config.fadeOutSteps, 1)
            let stepInterval = config.fadeOutDuration / Double(steps)
            let deadline = Date().addingTimeInterval(config.fadeOutMaxDuration)

            for step in 1...steps {
                if Date() >= deadline {
                    _ = AirPodsSystemAudioVolume.setOutputVolume(
                        hardware: hardware,
                        deviceID: outputDeviceID,
                        volume: 0,
                        expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue
                    )
                    break
                }
                let frac = Float(step) / Float(steps)
                let eased = 0.5 * (1.0 - cosf(frac * .pi))
                let level = max(0, startVol * (1.0 - eased))
                _ = AirPodsSystemAudioVolume.setOutputVolume(
                    hardware: hardware,
                    deviceID: outputDeviceID,
                    volume: level,
                    expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue
                )
                if step < steps {
                    Thread.sleep(forTimeInterval: stepInterval)
                }
            }
            if config.postFadeOutSettle > 0 {
                Thread.sleep(forTimeInterval: config.postFadeOutSettle)
            }
        }

        return AirPodsStereoHFPReleasePlan(generation: gen, manualHFPVolume: manualHFPVolume, isAlive: isAlive)
    }

    private func completeReleaseLocked(outputDeviceID: AudioDeviceID, plan: AirPodsStereoHFPReleasePlan) {
        // A newer entry or reset owns the volume state now.
        guard generation == plan.generation else { return }

        let targetA2DPVol = plan.manualHFPVolume ?? savedA2DPVolume

        if let volToSync = plan.manualHFPVolume, syncVolumeToA2DP, plan.isAlive {
            scheduleA2DPVolumeSyncLocked(
                deviceID: outputDeviceID,
                targetVolume: volToSync,
                expectedGen: plan.generation,
                startedAt: Date()
            )
        } else {
            activeOutputID = 0
            settledSCOLevel = nil
            isFadedOut = false
            if plan.isAlive {
                scheduleRebalanceChecksLocked(
                    deviceID: outputDeviceID,
                    expectedProfile: AirPodsBluetoothAudioProfile.a2dp.rawValue,
                    preferredVolume: targetA2DPVol,
                    expectedGen: plan.generation
                )
            }
        }
    }

    func reset() {
        queue.async { [weak self] in
            guard let self else { return }
            self.generation &+= 1
            self.awaitingEntryFadeIn = false
            self.idleRestore = nil
            self.cancelPendingWorkLocked()
            self.activeOutputID = 0
            self.savedA2DPVolume = nil
            self.settledSCOLevel = nil
            self.syncVolumeToA2DP = false
            self.isFadedOut = false
            self.userBalanceWasCentered = true
        }
    }

    // MARK: - Private (queue-confined)

    private func snapshotSavedVolumeLocked(deviceID: AudioDeviceID) {
        guard let vol = readStableVolumeLocked(deviceID: deviceID) else { return }
        if vol >= config.minimumRestorableVolume {
            savedA2DPVolume = vol
        } else if let saved = savedA2DPVolume {
            AirPodsEventLog.shared.log(
                String(format: "[StereoHFP] Ignoring near-zero volume %.3f; keeping saved %.2f on device %u", vol, saved, deviceID)
            )
        }
    }

    // MARK: Idle entry restore

    private func beginIdleEntryRestoreLocked(deviceID: AudioDeviceID, target: Float, generation gen: UInt64) {
        idleRestore = IdleEntryRestore(target: target)
        installVolumeListenersLocked(deviceID: deviceID) { [weak self] in
            self?.handleIdleRestoreEventLocked(deviceID: deviceID, expectedGen: gen)
        }

        let delays = config.idleEntryReassertDelays.sorted()
        guard let last = delays.last else {
            scheduleIdleRestoreWorkLocked(after: config.entrySettleDelay) { [weak self] in
                self?.finishIdleEntryRestoreLocked(deviceID: deviceID, expectedGen: gen)
            }
            return
        }
        for delay in delays {
            scheduleIdleRestoreWorkLocked(after: delay) { [weak self] in
                guard let self else { return }
                self.handleIdleRestoreEventLocked(deviceID: deviceID, expectedGen: gen)
                if delay == last {
                    self.finishIdleEntryRestoreLocked(deviceID: deviceID, expectedGen: gen)
                }
            }
        }
    }

    private func scheduleIdleRestoreWorkLocked(after delay: TimeInterval, _ body: @escaping () -> Void) {
        let item = DispatchWorkItem(block: body)
        idleRestoreWorkItems.append(item)
        queue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// Runs on every 'avcp'/volume change, the 'tsco' hook, and each re-assert tick during an idle entry.
    private func handleIdleRestoreEventLocked(deviceID: AudioDeviceID, expectedGen: UInt64) {
        guard generation == expectedGen, var restore = idleRestore, !restore.userTookOver else { return }
        guard hardware.isAlive(deviceID),
              hardware.currentAudioProfile(deviceID) == AirPodsBluetoothAudioProfile.sco.rawValue
        else { return }

        let levels = readChannelLevelsLocked(deviceID: deviceID)
        let tolerance: Float = 0.01
        let offTarget = levels.filter { abs($0 - restore.target) > tolerance }

        guard let appliedAt = restore.appliedAt else {
            // First look at 'tsco': whatever is there now is bluetoothd's cached HFP volume.
            restore.appliedAt = Date()
            restore.staleLevels = offTarget
            idleRestore = restore
            if !offTarget.isEmpty {
                AirPodsEventLog.shared.log(
                    String(
                        format: "[StereoHFP] Idle entry: restoring volume %.2f over bluetoothd's cached HFP %@ on device %u",
                        restore.target, offTarget.map { String(format: "%.2f", $0) }.joined(separator: "/"), deviceID
                    )
                )
                writeIdleRestoreTargetLocked(deviceID: deviceID, target: restore.target)
            }
            return
        }

        guard !offTarget.isEmpty else { return }

        let inSpikeWindow = Date().timeIntervalSince(appliedAt) <= config.idleEntrySpikeWindow
        let isBluetoothdPush = offTarget.allSatisfy { level in
            level <= config.staleSCOVolumeCeiling
                || restore.staleLevels.contains { abs($0 - level) <= tolerance }
        }

        if inSpikeWindow || isBluetoothdPush {
            if inSpikeWindow {
                restore.staleLevels.append(contentsOf: offTarget)
                idleRestore = restore
            }
            writeIdleRestoreTargetLocked(deviceID: deviceID, target: restore.target)
        } else {
            restore.userTookOver = true
            idleRestore = restore
            AirPodsEventLog.shared.log(
                String(format: "[StereoHFP] Idle entry: user changed volume to %.2f; no longer re-asserting %.2f",
                       readStableVolumeLocked(deviceID: deviceID) ?? -1, restore.target)
            )
        }
    }

    private func writeIdleRestoreTargetLocked(deviceID: AudioDeviceID, target: Float) {
        _ = AirPodsSystemAudioVolume.setOutputVolume(
            hardware: hardware,
            deviceID: deviceID,
            volume: target,
            expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue
        )
    }

    private func finishIdleEntryRestoreLocked(deviceID: AudioDeviceID, expectedGen: UInt64) {
        guard generation == expectedGen, let restore = idleRestore else { return }
        // 'tsco' arrived late (or just now): keep watching until bluetoothd's spike window after it has passed.
        let sinceTSCO = restore.appliedAt.map { Date().timeIntervalSince($0) } ?? 0
        if !restore.userTookOver,
           restore.appliedAt == nil || sinceTSCO < config.idleEntrySpikeWindow,
           Date().timeIntervalSince(restore.startedAt) < config.volumeSyncTimeout {
            scheduleIdleRestoreWorkLocked(after: config.volumeSyncInterval) { [weak self] in
                self?.handleIdleRestoreEventLocked(deviceID: deviceID, expectedGen: expectedGen)
                self?.finishIdleEntryRestoreLocked(deviceID: deviceID, expectedGen: expectedGen)
            }
            return
        }
        idleRestore = nil
        idleRestoreWorkItems.removeAll()
        entryListeners.forEach { $0.invalidate() }
        entryListeners.removeAll()

        guard hardware.currentAudioProfile(deviceID) == AirPodsBluetoothAudioProfile.sco.rawValue else { return }
        settledSCOLevel = readStableVolumeLocked(deviceID: deviceID)
        if !restore.userTookOver {
            scheduleRebalanceChecksLocked(
                deviceID: deviceID,
                expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue,
                preferredVolume: restore.target,
                expectedGen: expectedGen
            )
        }
    }

    /// Every readable level (main/virtual main, left, right) so a lopsided push is caught too.
    private func readChannelLevelsLocked(deviceID: AudioDeviceID) -> [Float] {
        [
            hardware.getVirtualMainVolume(deviceID),
            hardware.getChannelVolume(deviceID, element: 1),
            hardware.getChannelVolume(deviceID, element: 2)
        ].compactMap { $0 }
    }

    private func installVolumeListenersLocked(deviceID: AudioDeviceID, onChange: @escaping () -> Void) {
        let addresses: [AudioObjectPropertyAddress] = [
            AudioObjectPropertyAddress(
                mSelector: AirPodsBluetoothAudioProperty.currentAudioProfile,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementWildcard
            )
        ]

        for addr in addresses {
            let token = hardware.addPropertyListener(
                objectID: deviceID,
                address: addr,
                queue: listenerQueue,
                block: { [weak self] in
                    self?.queue.async { onChange() }
                }
            )
            if let token {
                entryListeners.append(token)
            }
        }
    }

    private func installEntryClampListenersLocked(deviceID: AudioDeviceID, expectedGen: UInt64) {
        installVolumeListenersLocked(deviceID: deviceID) { [weak self] in
            self?.clampEntryVolumeIfNeededLocked(deviceID: deviceID, expectedGen: expectedGen)
        }
    }

    private func clampEntryVolumeIfNeededLocked(deviceID: AudioDeviceID, expectedGen: UInt64) {
        guard generation == expectedGen, awaitingEntryFadeIn else { return }
        guard hardware.isAlive(deviceID),
              hardware.currentAudioProfile(deviceID) == AirPodsBluetoothAudioProfile.sco.rawValue else {
            return
        }
        // Whenever bluetoothd pushes its cached HFP volume during bringup, clamp both L & R to 0 immediately.
        let left = hardware.getChannelVolume(deviceID, element: 1) ?? 0
        let right = hardware.getChannelVolume(deviceID, element: 2) ?? 0
        let main = hardware.getVirtualMainVolume(deviceID) ?? 0
        if left > 0.002 || right > 0.002 || main > 0.002 {
            _ = AirPodsSystemAudioVolume.setOutputVolume(
                hardware: hardware,
                deviceID: deviceID,
                volume: 0,
                expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue
            )
        }
    }

    private func performEntryFadeInLocked(deviceID: AudioDeviceID, expectedGen: UInt64) {
        guard generation == expectedGen else { return }
        awaitingEntryFadeIn = false
        entryFadeWorkItem = nil
        entryListeners.forEach { $0.invalidate() }
        entryListeners.removeAll()

        guard hardware.isAlive(deviceID),
              hardware.currentAudioProfile(deviceID) == AirPodsBluetoothAudioProfile.sco.rawValue,
              let targetVol = savedA2DPVolume,
              targetVol > 0.001
        else {
            return
        }

        AirPodsEventLog.shared.log(
            String(format: "[StereoHFP] Fading volume 0 -> %.2f on device %u", targetVol, deviceID)
        )

        let steps = max(config.entryFadeInSteps, 1)
        let stepInterval = config.entryFadeInDuration / Double(steps)

        _ = AirPodsSystemAudioVolume.setOutputVolume(
            hardware: hardware,
            deviceID: deviceID,
            volume: 0,
            expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue
        )

        for step in 1...steps {
            guard generation == expectedGen else { return }
            let frac = Float(step) / Float(steps)
            let eased = sinf(frac * (.pi * 0.5))
            let level = targetVol * eased
            let ok = AirPodsSystemAudioVolume.setOutputVolume(
                hardware: hardware,
                deviceID: deviceID,
                volume: level,
                expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue
            )
            if !ok { break }
            if step < steps {
                Thread.sleep(forTimeInterval: stepInterval)
            }
        }

        // Final exact write to ensure both L & R settle at exact targetVol
        _ = AirPodsSystemAudioVolume.setOutputVolume(
            hardware: hardware,
            deviceID: deviceID,
            volume: targetVol,
            expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue
        )
        settledSCOLevel = readStableVolumeLocked(deviceID: deviceID) ?? targetVol

        scheduleRebalanceChecksLocked(
            deviceID: deviceID,
            expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue,
            preferredVolume: targetVol,
            expectedGen: expectedGen
        )
    }

    private func scheduleSettledCaptureLocked(deviceID: AudioDeviceID, generation expectedGen: UInt64) {
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == expectedGen else { return }
            if self.hardware.currentAudioProfile(deviceID) == AirPodsBluetoothAudioProfile.sco.rawValue {
                self.settledSCOLevel = self.readStableVolumeLocked(deviceID: deviceID)
            }
        }
        entryFadeWorkItem = work
        queue.asyncAfter(deadline: .now() + config.entrySettleDelay, execute: work)
    }

    private func scheduleA2DPVolumeSyncLocked(
        deviceID: AudioDeviceID,
        targetVolume: Float,
        expectedGen: UInt64,
        startedAt: Date
    ) {
        guard generation == expectedGen else { return }
        guard hardware.isAlive(deviceID) else { return }

        if hardware.currentAudioProfile(deviceID) == AirPodsBluetoothAudioProfile.a2dp.rawValue {
            if AirPodsSystemAudioVolume.setOutputVolume(
                hardware: hardware,
                deviceID: deviceID,
                volume: targetVolume,
                expectedProfile: AirPodsBluetoothAudioProfile.a2dp.rawValue
            ) {
                AirPodsEventLog.shared.log(
                    String(format: "[StereoHFP] Synced manual HFP volume %.2f to A2DP on device %u", targetVolume, deviceID)
                )
            }
            syncVolumeToA2DP = false
            activeOutputID = 0
            settledSCOLevel = nil
            isFadedOut = false
            scheduleRebalanceChecksLocked(
                deviceID: deviceID,
                expectedProfile: AirPodsBluetoothAudioProfile.a2dp.rawValue,
                preferredVolume: targetVolume,
                expectedGen: expectedGen
            )
            return
        }

        if Date().timeIntervalSince(startedAt) >= config.volumeSyncTimeout {
            syncVolumeToA2DP = false
            return
        }

        let work = DispatchWorkItem { [weak self] in
            self?.scheduleA2DPVolumeSyncLocked(
                deviceID: deviceID,
                targetVolume: targetVolume,
                expectedGen: expectedGen,
                startedAt: startedAt
            )
        }
        syncWorkItem = work
        queue.asyncAfter(deadline: .now() + config.volumeSyncInterval, execute: work)
    }

    private func scheduleRebalanceChecksLocked(
        deviceID: AudioDeviceID,
        expectedProfile: UInt32,
        preferredVolume: Float?,
        expectedGen: UInt64
    ) {
        guard userBalanceWasCentered else { return }
        for delay in config.rebalanceCheckDelays {
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.generation == expectedGen else { return }
                _ = AirPodsSystemAudioVolume.rebalanceIfDrifted(
                    hardware: self.hardware,
                    deviceID: deviceID,
                    expectedProfile: expectedProfile,
                    preferredVolume: preferredVolume
                )
            }
            rebalanceWorkItems.append(item)
            queue.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    private func readStableVolumeLocked(deviceID: AudioDeviceID) -> Float? {
        if let v = hardware.getVirtualMainVolume(deviceID) {
            return v
        }
        if let l = hardware.getChannelVolume(deviceID, element: 1),
           let r = hardware.getChannelVolume(deviceID, element: 2) {
            return (l + r) * 0.5
        }
        return nil
    }

    private func cancelPendingWorkLocked() {
        entryFadeWorkItem?.cancel()
        entryFadeWorkItem = nil
        syncWorkItem?.cancel()
        syncWorkItem = nil
        rebalanceWorkItems.forEach { $0.cancel() }
        rebalanceWorkItems.removeAll()
        idleRestoreWorkItems.forEach { $0.cancel() }
        idleRestoreWorkItems.removeAll()
        entryListeners.forEach { $0.invalidate() }
        entryListeners.removeAll()
    }
}
