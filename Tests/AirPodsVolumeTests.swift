// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Adapted from Airband tests, Copyright (c) 2026 Kaeden Murphy (MIT).
// See Resources/Licenses/Airband.txt. Assertions use the repository harness.

import CoreAudio
import Foundation

final class AirPodsVolumeTestHardware: AirPodsBluetoothAudioHardwareProviding, @unchecked Sendable {
    let lock = NSLock()

    var alive: Bool = true
    var running: Bool = true
    var currentProfile: UInt32? = AirPodsBluetoothAudioProfile.a2dp.rawValue
    var hasMainVolume: Bool = false
    var hasVirtualMainVolume: Bool = true
    var hasStereoChannels: Bool = true
    var channelVolumes: [AudioObjectPropertyElement: Float] = [1: 0.6, 2: 0.6]
    var virtualMainVolume: Float = 0.6

    var flipProfileAfterLeftWriteTo: UInt32?
    var failRightWriteWith: OSStatus = noErr

    var recordedChannelWrites: [(AudioObjectPropertyElement, Float)] = []
    var recordedVirtualWrites: [Float] = []
    var recordedBtfoWrites: [UInt32] = []
    /// (left, right) after every volume write, in order.
    var volumeHistory: [(Float, Float)] = []
    var listenerBlocks: [@Sendable () -> Void] = []

    func allDevices() -> [AudioDeviceID] { [100] }
    func defaultOutputDeviceID() -> AudioDeviceID { 100 }
    func defaultInputDeviceID() -> AudioDeviceID { 101 }
    func isAlive(_ deviceID: AudioDeviceID) -> Bool { lock.withLock { alive } }
    func isRunningSomewhere(_ deviceID: AudioDeviceID) -> Bool { lock.withLock { running } }
    func transportType(_ deviceID: AudioDeviceID) -> UInt32? { kAudioDeviceTransportTypeBluetooth }
    func deviceName(_ deviceID: AudioDeviceID) -> String? { "Mock AirPods Pro" }
    func deviceUID(_ deviceID: AudioDeviceID) -> String? { "AA-BB-CC:output" }
    func nominalSampleRate(_ deviceID: AudioDeviceID) -> Double { 48_000 }
    func streamCount(_ deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int { 1 }
    func relatedDevices(_ deviceID: AudioDeviceID) -> [AudioDeviceID] { [101] }
    func stereoHFPSupported(_ deviceID: AudioDeviceID) -> Bool { true }
    func stereoHFPEnabled(_ deviceID: AudioDeviceID) -> Bool { true }
    func isFormatSettable(_ deviceID: AudioDeviceID) -> Bool { true }

    func currentAudioProfile(_ deviceID: AudioDeviceID) -> UInt32? {
        lock.withLock { currentProfile }
    }

    @discardableResult
    func setBluetoothFormat(_ deviceID: AudioDeviceID, format: UInt32) -> OSStatus {
        lock.withLock { recordedBtfoWrites.append(format) }
        return noErr
    }

    func getVirtualMainVolume(_ deviceID: AudioDeviceID) -> Float? {
        lock.withLock { virtualMainVolume }
    }

    func hasSettableVirtualMainVolume(_ deviceID: AudioDeviceID) -> Bool {
        lock.withLock { hasVirtualMainVolume }
    }

    func hasSettableVolume(_ deviceID: AudioDeviceID, element: AudioObjectPropertyElement) -> Bool {
        lock.withLock {
            if element == kAudioObjectPropertyElementMain { return hasMainVolume }
            if element == 1 || element == 2 { return hasStereoChannels }
            return false
        }
    }

    func getChannelVolume(_ deviceID: AudioDeviceID, element: AudioObjectPropertyElement) -> Float? {
        lock.withLock {
            if (element == 1 || element == 2) && !hasStereoChannels { return nil }
            return channelVolumes[element]
        }
    }

    func setChannelVolume(_ deviceID: AudioDeviceID, element: AudioObjectPropertyElement, volume: Float) -> OSStatus {
        lock.withLock {
            if element == 2 && failRightWriteWith != noErr {
                return failRightWriteWith
            }
            channelVolumes[element] = volume
            recordedChannelWrites.append((element, volume))
            volumeHistory.append((channelVolumes[1] ?? 0, channelVolumes[2] ?? 0))
            if element == 1, let flipTo = flipProfileAfterLeftWriteTo {
                currentProfile = flipTo
                flipProfileAfterLeftWriteTo = nil
            }
            if element == 0 && hasMainVolume {
                virtualMainVolume = volume
            } else if let l = channelVolumes[1], let r = channelVolumes[2] {
                virtualMainVolume = (l + r) * 0.5
            }
            return noErr
        }
    }

    func setVirtualMainVolume(_ deviceID: AudioDeviceID, volume: Float) -> OSStatus {
        lock.withLock {
            virtualMainVolume = volume
            channelVolumes[1] = volume
            channelVolumes[2] = volume
            recordedVirtualWrites.append(volume)
            volumeHistory.append((volume, volume))
            return noErr
        }
    }

    func addPropertyListener(
        objectID: AudioObjectID,
        address: AudioObjectPropertyAddress,
        queue: DispatchQueue,
        block: @escaping @Sendable () -> Void
    ) -> AirPodsCoreAudioListenerToken? {
        lock.withLock {
            listenerBlocks.append(block)
        }
        return nil
    }

    func simulateBluetoothdLoudHFPVolumeSpike(left: Float, right: Float) {
        let blocks: [@Sendable () -> Void] = lock.withLock {
            currentProfile = AirPodsBluetoothAudioProfile.sco.rawValue
            channelVolumes[1] = left
            channelVolumes[2] = right
            virtualMainVolume = (left + right) * 0.5
            return listenerBlocks
        }
        for b in blocks { b() }
    }

    /// A volume change in the current profile (user keypress or bluetoothd push), with listeners fired.
    func simulateVolumeChange(left: Float, right: Float) {
        let blocks: [@Sendable () -> Void] = lock.withLock {
            channelVolumes[1] = left
            channelVolumes[2] = right
            virtualMainVolume = (left + right) * 0.5
            return listenerBlocks
        }
        for b in blocks { b() }
    }

    func levels() -> (left: Float, right: Float) {
        lock.withLock { (channelVolumes[1] ?? -1, channelVolumes[2] ?? -1) }
    }
}

enum AirPodsVolumeTests {
    static func run(_ suite: TestSuite) {
        let tests = AirPodsVolumeFixture(suite)
        tests.testMasterOnlySCOControls()
        tests.testVirtualOnlyVolumeFallback()
        tests.testWrongProfileDoesNotWriteVolume()
        tests.testFourCCSelectorsMatchBTAudioHALPlugin()
        tests.testExplicitStereoChannelsPreferredToForceCenteredBalance()
        tests.testStereoBalanceRollbackWhenProfileFlipsMidWrite()
        tests.testStereoBalanceRollbackWhenRightChannelWriteFails()
        tests.testRebalanceEqualizesDriftedLeftAndRightChannels()
        tests.testEntryClampsLoudAsymmetricBluetoothdSpikeThenFadesInCentered()
        tests.testIdleReenableAfterFadeOutRestoresSavedVolumeCentered()
        tests.testIdleEntryRestoreCentersLopsidedBluetoothdPush()
        tests.testIdleEntryStopsReassertingAfterManualVolumeChange()
    }
}

private final class AirPodsVolumeFixture {
    private let suite: TestSuite
    init(_ suite: TestSuite) { self.suite = suite }

    // The physical pair exposed per-channel A2DP controls, but only a
    // master scalar in SCO. Do not assume L/R controls exist in both modes.
    func testMasterOnlySCOControls() {
        let mock = AirPodsVolumeTestHardware()
        mock.currentProfile = AirPodsBluetoothAudioProfile.sco.rawValue
        mock.hasMainVolume = true
        mock.hasStereoChannels = false
        mock.channelVolumes = [0: 0.4]
        mock.virtualMainVolume = 0.4
        suite.expect(AirPodsSystemAudioVolume.setOutputVolume(
            hardware: mock, deviceID: 100, volume: 0.3,
            expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue),
            "master-only SCO accepts one master write")
        suite.expect(mock.recordedChannelWrites.map(\.0) == [0] && mock.recordedVirtualWrites.isEmpty,
                     "master-only SCO never writes unavailable left/right controls")
        suite.expectClose(Double(mock.channelVolumes[0] ?? -1), 0.3,
                          "master-only SCO preserves the requested target", tol: 0.0001)
    }

    func testVirtualOnlyVolumeFallback() {
        let mock = AirPodsVolumeTestHardware()
        mock.currentProfile = AirPodsBluetoothAudioProfile.sco.rawValue
        mock.hasMainVolume = false
        mock.hasStereoChannels = false
        mock.channelVolumes = [:]
        suite.expect(AirPodsSystemAudioVolume.setOutputVolume(
            hardware: mock, deviceID: 100, volume: 0.3,
            expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue),
            "devices exposing only virtual main volume can restore their level")
        suite.expect(mock.recordedVirtualWrites == [0.3] && mock.recordedChannelWrites.isEmpty,
                     "the virtual-only path uses its service control without channel writes")
    }

    func testWrongProfileDoesNotWriteVolume() {
        let mock = AirPodsVolumeTestHardware()
        suite.expect(!AirPodsSystemAudioVolume.setOutputVolume(
            hardware: mock, deviceID: 100, volume: 0.9,
            expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue),
            "a stale SCO restore cannot write A2DP's controls")
        suite.expect(mock.recordedChannelWrites.isEmpty && mock.recordedVirtualWrites.isEmpty,
                     "a profile mismatch leaves volume and balance untouched")
    }

    func testFourCCSelectorsMatchBTAudioHALPlugin() {
        suite.expect(AirPodsBluetoothAudioProfile.fourCCString(AirPodsBluetoothAudioProperty.stereoHFPSupported) == "shsp", "Airband volume regression")
        suite.expect(AirPodsBluetoothAudioProfile.fourCCString(AirPodsBluetoothAudioProperty.stereoHFPEnabled) == "shen", "Airband volume regression")
        suite.expect(AirPodsBluetoothAudioProfile.fourCCString(AirPodsBluetoothAudioProperty.format) == "btfo", "Airband volume regression")
        suite.expect(AirPodsBluetoothAudioProfile.fourCCString(AirPodsBluetoothAudioProperty.currentAudioProfile) == "avcp", "Airband volume regression")
        suite.expect(AirPodsBluetoothAudioProfile.fourCCString(AirPodsBluetoothAudioProfile.a2dp.rawValue) == "tacl", "Airband volume regression")
        suite.expect(AirPodsBluetoothAudioProfile.fourCCString(AirPodsBluetoothAudioProfile.sco.rawValue) == "tsco", "Airband volume regression")
    }

    func testExplicitStereoChannelsPreferredToForceCenteredBalance() {
        let mock = AirPodsVolumeTestHardware()
        mock.currentProfile = AirPodsBluetoothAudioProfile.sco.rawValue
        mock.hasVirtualMainVolume = true
        mock.hasStereoChannels = true
        mock.channelVolumes = [1: 0.9, 2: 0.2]

        let ok = AirPodsSystemAudioVolume.setOutputVolume(
            hardware: mock,
            deviceID: 100,
            volume: 0.45,
            expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue
        )

        suite.expect(ok, "Airband volume regression")
        suite.expectClose(Double(mock.channelVolumes[1] ?? -1), Double(0.45), "Airband volume regression", tol: Double(0.0001))
        suite.expectClose(Double(mock.channelVolumes[2] ?? -1), Double(0.45), "Airband volume regression", tol: Double(0.0001))
    }

    func testStereoBalanceRollbackWhenProfileFlipsMidWrite() {
        let mock = AirPodsVolumeTestHardware()
        mock.currentProfile = AirPodsBluetoothAudioProfile.sco.rawValue
        mock.channelVolumes = [1: 0.7, 2: 0.7]
        mock.flipProfileAfterLeftWriteTo = AirPodsBluetoothAudioProfile.a2dp.rawValue

        let ok = AirPodsSystemAudioVolume.setOutputVolume(
            hardware: mock,
            deviceID: 100,
            volume: 0.2,
            expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue
        )

        suite.expect(!(ok), "Airband volume regression")
        // Profile flipped so rollback skips writing to wrong profile; next rebalance/sync handles it cleanly
        suite.expect(mock.currentProfile == AirPodsBluetoothAudioProfile.a2dp.rawValue, "Airband volume regression")
    }

    func testStereoBalanceRollbackWhenRightChannelWriteFails() {
        let mock = AirPodsVolumeTestHardware()
        mock.currentProfile = AirPodsBluetoothAudioProfile.sco.rawValue
        mock.channelVolumes = [1: 0.5, 2: 0.5]
        mock.failRightWriteWith = kAudioHardwareUnspecifiedError

        let ok = AirPodsSystemAudioVolume.setOutputVolume(
            hardware: mock,
            deviceID: 100,
            volume: 0.9,
            expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue
        )

        suite.expect(!(ok), "Airband volume regression")
        suite.expectClose(Double(mock.channelVolumes[1] ?? -1), Double(0.5), "Airband volume regression", tol: Double(0.0001))
        suite.expectClose(Double(mock.channelVolumes[2] ?? -1), Double(0.5), "Airband volume regression", tol: Double(0.0001))
    }

    func testRebalanceEqualizesDriftedLeftAndRightChannels() {
        let mock = AirPodsVolumeTestHardware()
        mock.currentProfile = AirPodsBluetoothAudioProfile.sco.rawValue
        mock.channelVolumes = [1: 0.62, 2: 0.31]

        let fixed = AirPodsSystemAudioVolume.rebalanceIfDrifted(
            hardware: mock,
            deviceID: 100,
            expectedProfile: AirPodsBluetoothAudioProfile.sco.rawValue,
            preferredVolume: 0.62
        )

        suite.expect(fixed, "Airband volume regression")
        suite.expectClose(Double(mock.channelVolumes[1] ?? -1), Double(0.62), "Airband volume regression", tol: Double(0.0001))
        suite.expectClose(Double(mock.channelVolumes[2] ?? -1), Double(0.62), "Airband volume regression", tol: Double(0.0001))
    }

    func testEntryClampsLoudAsymmetricBluetoothdSpikeThenFadesInCentered() {
        let mock = AirPodsVolumeTestHardware()
        mock.currentProfile = AirPodsBluetoothAudioProfile.a2dp.rawValue
        mock.channelVolumes = [1: 0.35, 2: 0.35]
        mock.virtualMainVolume = 0.35

        var fastConfig = AirPodsStereoHFPTransitionConfig.default
        fastConfig.fadeOutDuration = 0.01
        fastConfig.fadeOutSteps = 2
        fastConfig.postFadeOutSettle = 0.005
        fastConfig.entryFadeInDuration = 0.02
        fastConfig.entryFadeInSteps = 4
        fastConfig.entrySettleDelay = 0.08
        fastConfig.volumeSyncInterval = 0.01
        fastConfig.volumeSyncTimeout = 0.5
        fastConfig.rebalanceCheckDelays = [0.02]

        let controller = AirPodsStereoHFPVolumeController(hardware: mock, config: fastConfig)

        // 1. Enter Stereo HFP from A2DP (0.35)
        controller.prepareForEntry(outputDeviceID: 100)

        // 2. Simulate bluetoothd pushing a loud, unbalanced cached HFP volume (L=0.95, R=0.50) during bringup!
        let (historyBeforeSpike, channelWritesBeforeSpike, virtualWritesBeforeSpike) = mock.lock.withLock {
            (mock.volumeHistory.count, mock.recordedChannelWrites.count, mock.recordedVirtualWrites.count)
        }
        mock.simulateBluetoothdLoudHFPVolumeSpike(left: 0.95, right: 0.50)

        // 3. Settle + fade-in must land both pods centered at 0.35. Poll rather than sleep a
        //    fixed time so a slow machine (CI) can't sample mid-fade.
        waitUntil("entry fade completes centered at 0.35") {
            mock.lock.withLock {
                abs((mock.channelVolumes[1] ?? -1) - 0.35) < 0.01 && abs((mock.channelVolumes[2] ?? -1) - 0.35) < 0.01
            }
        }

        let afterSpike = mock.lock.withLock { Array(mock.volumeHistory[historyBeforeSpike...]) }
        // Both pods were clamped to 0 during bringup...
        suite.expect(afterSpike.contains { $0.0 <= 0.001 && $0.1 <= 0.001 }, "spike was never clamped to 0: \(afterSpike)")
        // ...and nothing written after the spike was louder than the pre-entry A2DP volume.
        let written = mock.lock.withLock {
            mock.recordedChannelWrites[channelWritesBeforeSpike...].map(\.1) + mock.recordedVirtualWrites[virtualWritesBeforeSpike...]
        }
        suite.expect(written.max() ?? 0 <= 0.351, "wrote a louder volume than 0.35 after the spike: \(written)")

        // 4. Simulate manual volume change in HFP -> verify synced to A2DP on exit
        mock.lock.withLock {
            mock.channelVolumes = [1: 0.50, 2: 0.50]
            mock.virtualMainVolume = 0.50
        }

        let exit = AirPodsVolumeCompletion()
        controller.fadeOutAndRelease(
            outputDeviceID: 100,
            releaseAction: {
                mock.setBluetoothFormat(100, format: AirPodsBluetoothAudioProperty.formatA2DP)
                mock.lock.withLock {
                    mock.channelVolumes = [1: 0.35, 2: 0.35]
                    mock.virtualMainVolume = 0.35
                    mock.currentProfile = AirPodsBluetoothAudioProfile.a2dp.rawValue
                }
            },
            completion: {
                exit.fulfill()
            }
        )
        waitUntil("exit release completes", timeout: 1) { exit.isComplete }

        waitUntil("HFP volume synced back to A2DP") {
            mock.lock.withLock {
                abs((mock.channelVolumes[1] ?? -1) - 0.50) < 0.01 && abs((mock.channelVolumes[2] ?? -1) - 0.50) < 0.01
            }
        }

        suite.expect(mock.recordedBtfoWrites == [0], "Airband volume regression")
        suite.expectClose(Double(mock.channelVolumes[1] ?? -1), Double(0.50), "Airband volume regression", tol: Double(0.01))
        suite.expectClose(Double(mock.channelVolumes[2] ?? -1), Double(0.50), "Airband volume regression", tol: Double(0.01))
    }

    private static var idleEntryConfig: AirPodsStereoHFPTransitionConfig {
        var config = AirPodsStereoHFPTransitionConfig.default
        config.fadeOutDuration = 0.01
        config.fadeOutSteps = 2
        config.fadeOutMaxDuration = 0.05
        config.postFadeOutSettle = 0
        config.entrySettleDelay = 0.08
        config.volumeSyncInterval = 0.01
        config.volumeSyncTimeout = 1.0
        config.rebalanceCheckDelays = [0.02]
        config.idleEntryReassertDelays = [0.05, 0.25, 0.45]
        config.idleEntrySpikeWindow = 0.10
        return config
    }

    /// Disable while playing fades SCO to 0 before btfo=0, so bluetoothd caches ~0 as the HFP volume.
    /// Re-enabling happens while idle (btfo=1 waits for a pause), and SCO must come back at the saved
    /// A2DP volume, centered, not at bluetoothd's stale level.
    func testIdleReenableAfterFadeOutRestoresSavedVolumeCentered() {
        let mock = AirPodsVolumeTestHardware()
        mock.currentProfile = AirPodsBluetoothAudioProfile.a2dp.rawValue
        mock.running = false
        mock.channelVolumes = [1: 0.45, 2: 0.45]
        mock.virtualMainVolume = 0.45
        let controller = AirPodsStereoHFPVolumeController(hardware: mock, config: Self.idleEntryConfig)

        // 1. First enable, idle. SCO comes up at the same level, so nothing needs restoring.
        controller.prepareForEntry(outputDeviceID: 100)
        mock.simulateBluetoothdLoudHFPVolumeSpike(left: 0.45, right: 0.45)
        waitUntil("first idle entry finishes") { !controller.isIdleEntryRestorePending }

        // 2. Audio starts; user disables. Release fades SCO to 0, then btfo=0.
        mock.lock.withLock { mock.running = true }
        let plan = controller.fadeOutForRelease(outputDeviceID: 100)
        suite.expect(plan.manualHFPVolume == nil, "Airband volume regression")
        suite.expectClose(Double(mock.levels().left), Double(0), "release should fade SCO to 0", tol: Double(0.0001))
        suite.expectClose(Double(mock.levels().right), Double(0), "Airband volume regression", tol: Double(0.0001))
        mock.lock.withLock {
            mock.recordedBtfoWrites.append(0)
            // Worst case: A2DP also reads back the faded level.
            mock.currentProfile = AirPodsBluetoothAudioProfile.a2dp.rawValue
        }
        controller.completeRelease(outputDeviceID: 100, plan: plan)

        // 3. Audio pauses; user re-enables. The near-zero A2DP reading must not replace the saved 0.45.
        mock.lock.withLock { mock.running = false }
        controller.prepareForEntry(outputDeviceID: 100)
        suite.expect(controller.isIdleEntryRestorePending, "Airband volume regression")
        let writesStart = mock.lock.withLock { mock.recordedChannelWrites.count }

        // 4. 'avcp' flips to 'tsco' and bluetoothd pushes its stale HFP volume.
        mock.simulateBluetoothdLoudHFPVolumeSpike(left: 0.05, right: 0.05)
        controller.applySavedVolumeForIdleEntry(outputDeviceID: 100)
        waitUntil("saved volume restored on tsco") {
            let (l, r) = mock.levels()
            return abs(l - 0.45) < 0.001 && abs(r - 0.45) < 0.001
        }

        // 5. Late bluetoothd re-push of the stale level, after the spike window: still re-asserted.
        Thread.sleep(forTimeInterval: 0.15)
        mock.simulateVolumeChange(left: 0.05, right: 0.05)
        waitUntil("idle entry restore finishes") { !controller.isIdleEntryRestorePending }

        let (left, right) = mock.levels()
        suite.expectClose(Double(left), Double(0.45), "Airband volume regression", tol: Double(0.001))
        suite.expectClose(Double(right), Double(0.45), "Airband volume regression", tol: Double(0.001))
        // Every restore is an explicit L+R pair at the same level, never louder than the saved volume.
        let writes = mock.lock.withLock { Array(mock.recordedChannelWrites[writesStart...]) }
        suite.expect(!(writes.isEmpty), "Airband volume regression")
        suite.expect(writes.count % 2 == 0, "unpaired channel write: \(writes)")
        for pair in stride(from: 0, to: writes.count - 1, by: 2) {
            suite.expect(writes[pair].0 == 1, "Airband volume regression")
            suite.expect(writes[pair + 1].0 == 2, "Airband volume regression")
            suite.expect(writes[pair].1 == writes[pair + 1].1, "L/R written differently: \(writes)")
        }
        suite.expect(writes.map(\.1).max() ?? 0 <= 0.451, "restore overshot: \(writes)")
    }

    func testIdleEntryRestoreCentersLopsidedBluetoothdPush() {
        let mock = AirPodsVolumeTestHardware()
        mock.running = false
        mock.channelVolumes = [1: 0.3, 2: 0.3]
        mock.virtualMainVolume = 0.3
        let controller = AirPodsStereoHFPVolumeController(hardware: mock, config: Self.idleEntryConfig)

        controller.prepareForEntry(outputDeviceID: 100)
        mock.simulateBluetoothdLoudHFPVolumeSpike(left: 0.0, right: 0.04)
        waitUntil("idle entry restore finishes") { !controller.isIdleEntryRestorePending }

        let (left, right) = mock.levels()
        suite.expectClose(Double(left), Double(0.3), "Airband volume regression", tol: Double(0.001))
        suite.expectClose(Double(right), Double(0.3), "Airband volume regression", tol: Double(0.001))
    }

    func testIdleEntryStopsReassertingAfterManualVolumeChange() {
        let mock = AirPodsVolumeTestHardware()
        mock.running = false
        mock.channelVolumes = [1: 0.4, 2: 0.4]
        mock.virtualMainVolume = 0.4
        let controller = AirPodsStereoHFPVolumeController(hardware: mock, config: Self.idleEntryConfig)

        controller.prepareForEntry(outputDeviceID: 100)
        mock.simulateBluetoothdLoudHFPVolumeSpike(left: 0.02, right: 0.02)
        waitUntil("restored") { abs(mock.levels().left - 0.4) < 0.001 }

        // Outside bluetoothd's spike window, the user turns it up.
        Thread.sleep(forTimeInterval: 0.15)
        mock.simulateVolumeChange(left: 0.7, right: 0.7)
        waitUntil("idle entry restore finishes") { !controller.isIdleEntryRestorePending }

        suite.expectClose(Double(mock.levels().left), Double(0.7), "Airband volume regression", tol: Double(0.001))
        suite.expectClose(Double(mock.levels().right), Double(0.7), "Airband volume regression", tol: Double(0.001))
    }


    /// Polls `condition` until it's true or `timeout` passes, so timing tests don't depend on machine speed.
    func waitUntil(_ description: String, timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line, _ condition: @escaping () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                suite.expect(false, "Timed out waiting: \(description)", file: file, line: line)
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.005))
        }
    }
}

private final class AirPodsVolumeCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var complete = false
    func fulfill() { lock.withLock { complete = true } }
    var isComplete: Bool { lock.withLock { complete } }
}
