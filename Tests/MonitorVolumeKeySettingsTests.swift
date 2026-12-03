// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum MonitorVolumeKeySettingsTests {
    static func run(_ suite: TestSuite) {
        typealias Keys = NotchVolumeRoutingTests
        typealias Hardware = MixerOutputAdjustmentContract.Hardware
        typealias Write = DisplaySpeakerVolumeTests.Write
        let volume = BrightnessSupport.audioVolumeCode
        let mute = BrightnessSupport.audioMuteCode
        let limits = MonitorVolumeKeySettings(stepPercent: 10, minimumPercent: 20, maximumPercent: 70)

        var tap = Keys.Service()
        func connect(raw: UInt16, maximum: UInt16 = 100, muted: Bool? = false, unmutedReads: UInt16 = 2,
                     chip: UInt32 = BrightnessSupport.chipAddress, registryEntryID: UInt64? = 1,
                     settings: MonitorVolumeKeySettings = .init(stepPercent: 1, maximumPercent: 5)) -> DisplaySpeakerVolumeTests.Service {
            Hardware.reset()
            Keys.DispatchQueue.main = MixerOutputAdjustmentContract.Queue()
            Keys.AppVolumeMixer.shared = MixerOutputAdjustmentContract.Mixer()
            Keys.UserDefaults.precise = false
            Keys.NotchService.shared.shownLevels = []
            tap = Keys.Service()
            let service = DisplaySpeakerVolumeTests.connect(Keys.AppVolumeMixer.shared, raw: raw, maximum: maximum,
                muted: muted, unmutedReads: unmutedReads, chip: chip, registryEntryID: registryEntryID)
            service.monitorVolumeKeySettings = settings
            return service
        }

        // Route both halves of a physical press through the production handler. The
        // mixer, queue and DDC readback run against the existing in-memory display.
        @discardableResult
        func press(_ key: PreciseVolumeMediaKey, flags: CGEventFlags = []) -> Bool {
            let code = Int(key.rawValue) << 16
            let down = tap.routeMonitorVolume(.init(data1: code | 0x0a00), flags: flags)
            let up = tap.routeMonitorVolume(.init(data1: code | 0x0b00), flags: flags)
            return down && up
        }

        var service = connect(raw: 2)
        suite.expect(press(.volumeDown), "one-percent mode claims the plain volume-down key")
        service.finish()
        suite.expect(service.writes == [Write(volume, 1)] && Keys.NotchService.shared.shownLevels == [0.01],
                     "a quiet monitor goes from two to one percent with confirmed feedback")
        service = connect(raw: 0)
        press(.volumeDown)
        service.finish()
        suite.expect(service.writes == [Write(mute, 1)], "down at zero can still silence native speakers")

        service = connect(raw: 2)
        service.maximum = 0
        press(.volumeDown)
        service.finish()
        suite.expect(service.writes.isEmpty && Keys.NotchService.shared.shownLevels.isEmpty,
                     "a missing range after discovery cannot seed the first key or announce a write")

        service = connect(raw: 2)
        press(.volumeUp)
        press(.volumeUp)
        press(.mute)
        service.finish()
        suite.expect(service.writes == [Write(volume, 3), Write(volume, 4), Write(mute, 1)]
                     && service.nativeMuted == true && Hardware.writes.isEmpty,
                     "queued one-percent presses finish before a later mute and never reach CoreAudio")

        service = connect(raw: 2, settings: limits)
        press(.volumeDown)
        service.finish()
        suite.expect(service.writes.isEmpty && service.raw == 2, "down below the floor cannot turn the volume up")
        press(.volumeUp, flags: [.maskAlternate, .maskShift])
        service.finish()
        suite.expect(service.writes == [Write(volume, 3)], "a fine raise below the floor still moves just one percent")
        service = connect(raw: 40, settings: limits)
        press(.volumeUp)
        service.finish()
        suite.expect(service.writes == [Write(volume, 50)], "a plain key uses the configured ten-percent grid")
        service = connect(raw: 40, settings: limits)
        Keys.AppFeature.mixerAvailable = false
        Keys.UserDefaults.precise = true
        press(.volumeUp)
        service.finish()
        suite.expect(service.writes == [Write(volume, 50)],
                     "a disabled mixer's saved fine-step preference cannot override the monitor's key step")
        Keys.AppFeature.mixerAvailable = true
        service = connect(raw: 29, settings: .init(stepPercent: 2))
        press(.volumeDown)
        service.finish()
        suite.expect(service.writes == [Write(volume, 28)], "an exact half-step on the monitor rejoins the nearest grid point")

        service = connect(raw: 1, maximum: 3, settings: limits)
        press(.volumeUp, flags: [.maskAlternate, .maskShift])
        press(.volumeUp)
        service.finish()
        suite.expect(service.writes == [Write(volume, 2)], "a coarse monitor moves one unit but cannot round past its ceiling")
        service = connect(raw: 1, maximum: 3, settings: .init(stepPercent: 1, minimumPercent: 34, maximumPercent: 60))
        press(.volumeUp)
        press(.volumeDown)
        service.finish()
        suite.expect(service.writes.isEmpty, "keys leave an unrepresentable range alone")

        service = connect(raw: 4)
        press(.volumeUp)
        service.monitorVolumeKeySettings = .init(stepPercent: 1, minimumPercent: 0, maximumPercent: 3)
        service.finish()
        suite.expect(service.writes.isEmpty, "the ceiling in effect at write time also protects an already queued key")
        Keys.AppVolumeMixer.shared.requestOutputAdjustment(volume: 0.8)
        service.finish()
        suite.expect(service.raw == 80, "the explicit monitor slider still reaches its full range")
        service = connect(raw: 4)
        service.onSend = { [weak service] in
            service?.monitorVolumeKeySettings = .init(stepPercent: 1, maximumPercent: 3)
        }
        press(.volumeUp)
        service.finish()
        suite.expect(service.writes.isEmpty && Keys.NotchService.shared.shownLevels.isEmpty,
                     "a ceiling lowered after the DDC read also cancels the paced write")

        for (initial, target): (UInt16, UInt16) in [(40, 5), (0, 1)] {
            service = connect(raw: initial, muted: true)
            press(.mute)
            service.finish()
            suite.expect(service.writes == [Write(volume, target), Write(mute, 2)] && service.nativeMuted == false,
                         "a capped unmute confirms a positive level even when the original level was zero")
        }
        service = connect(raw: 0, maximum: 10, muted: true)
        press(.mute)
        service.finish()
        suite.expect(service.writes.isEmpty && service.nativeMuted == true,
                     "a ceiling below one hardware unit leaves native mute engaged")
        service = connect(raw: 0, muted: true, settings: .init())
        press(.mute)
        service.finish()
        suite.expect(service.writes == [Write(mute, 2)] && service.nativeMuted == false && service.raw == 0,
                     "without a ceiling the mute key can release native mute independently of a zero level")
        service = connect(raw: 40, muted: true)
        service.ignoreVolume = true
        press(.mute)
        service.finish()
        suite.expect(service.writes == [Write(volume, 5)] && service.nativeMuted == true
                     && Keys.NotchService.shared.shownLevels.isEmpty,
                     "an ignored level write cannot release mute at the old loud level")
        for restored: UInt16 in [0, 40] {
            service = connect(raw: 40, muted: true)
            service.volumeOnUnmute = restored
            press(.mute)
            service.finish()
            suite.expect(service.writes == [Write(volume, 5), Write(mute, 2), Write(mute, 1)]
                         && service.nativeMuted == true && Keys.NotchService.shared.shownLevels.isEmpty,
                         "firmware that restores a loud or default level cannot confirm capped unmute")
        }
        for restored: UInt16 in [5, 80] {
            service = connect(raw: 40, muted: true)
            service.volumeOnUnmute = restored
            var readAfterUnmute = false
            service.afterUnmute = { [weak service] in
                service?.wantsMonitorVolumeKeys = false
                service?.onRead = { code in
                    if code == volume { readAfterUnmute = true }
                }
            }
            press(.mute)
            service.finish()
            let tooLoud = restored > 5
            let expected = [Write(volume, 5), Write(mute, 2)] + (tooLoud ? [Write(mute, 1)] : [])
            suite.expect(readAfterUnmute && service.raw == restored && service.nativeMuted == tooLoud
                         && service.writes == expected && Keys.NotchService.shared.shownLevels.isEmpty,
                         "disabling keys just after unmute checks the restored \(restored)% and silences only an unsafe level")
        }
        service = connect(raw: 40, muted: true)
        service.afterUnmute = { [weak service] in service?.actualDevice = 32 }
        press(.mute)
        service.finish()
        suite.expect(service.raw == 5 && service.nativeMuted == false && service.writes == [Write(volume, 5), Write(mute, 2)]
                     && Keys.NotchService.shared.shownLevels.isEmpty,
                     "a quiet unmute cannot announce success after the output changes ahead of its listener")

        service = connect(raw: 40, muted: true)
        service.afterSend = { [weak service] in service?.wantsMonitorVolumeKeys = false }
        press(.mute)
        service.finish()
        suite.expect(service.writes == [Write(volume, 5)] && service.nativeMuted == true,
                     "disabling keys after the capped level write still cancels the pending unmute")

        for nativeMute in [true, false] {
            for hasRegistryID in [false, true] {
                let id: UInt64? = hasRegistryID ? 1 : nil
                service = nativeMute ? connect(raw: 40, muted: true, registryEntryID: id)
                                     : connect(raw: 0, unmutedReads: 0, registryEntryID: id)
                if hasRegistryID {
                    service.afterSend = { [weak service] in service?.connectedSpeakerEndpointID = 2 }
                }
                service.nativeMuted = true
                service.volumeOnUnmute = 80
                let claimed = press(nativeMute ? .mute : .volumeUp)
                service.finish()
                let expectedWrites = hasRegistryID ? [Write(volume, nativeMute ? 5 : 1)] : []
                suite.expect(claimed == (hasRegistryID || !nativeMute) && service.writes == expectedWrites && service.nativeMuted == true
                             && (!hasRegistryID || service.connectedSpeakerEndpointID == 2)
                             && Keys.NotchService.shared.shownLevels.isEmpty,
                             "a missing or vanished registry endpoint prevents unmute (native: \(nativeMute), registered: \(hasRegistryID))")
            }
        }
        service = connect(raw: 1, registryEntryID: nil)
        let claimedMissingMute = press(.mute)
        press(.volumeDown)
        var acceptedMute: Bool?
        Keys.AppVolumeMixer.shared.requestOutputAdjustment(muted: true) { acceptedMute = $0 }
        service.finish()
        suite.expect(!claimedMissingMute && acceptedMute == false && service.writes.isEmpty && service.nativeMuted == false
                     && service.displays.first?.audio?.muted == false && !Keys.AppVolumeMixer.shared.canToggleOutputMute,
                     "a monitor without a verifiable endpoint offers no mute and cannot be silenced by a key or mixer")
        press(.volumeUp)
        service.finish()
        suite.expect(service.writes == [Write(volume, 2)] && Keys.AppVolumeMixer.shared.systemOutputMuted == false
                     && !Keys.AppVolumeMixer.shared.canToggleOutputMute,
                     "changing an audible level preserves the reported mute and disabled control")

        for latches in [false, true] {
            service = connect(raw: 10, muted: latches ? false : nil, unmutedReads: 0, registryEntryID: nil)
            guard let target = service.displays.first?.audio?.target else {
                suite.expect(false, "a monitor without an endpoint ID keeps its panel volume slider")
                continue
            }
            var accepted: Bool?
            service.requestSpeakers(.set(volume: 0, muted: nil), target: target) { accepted = $0 }
            service.finish()
            suite.expect(accepted == true && service.writes == [Write(volume, latches ? 1 : 0)],
                         "the panel keeps the lowest reversible volume when zero would require a separate unmute")
        }

        service = connect(raw: 2)
        service.onSend = { [weak service] in service?.connectedSpeakerEndpointID = 2 }
        press(.mute)
        service.finish()
        suite.expect(service.writes.isEmpty && service.nativeMuted == false,
                     "losing the endpoint while a claimed mute waits for DDC prevents the mute write")

        for nativeMute in [true, false] {
            let target: UInt16 = nativeMute ? 5 : 1
            let restorations: [(UInt16, Bool)] = [(target, false), (80, false), (80, true)]
            for (restored, ignoresMute) in restorations {
                service = nativeMute ? connect(raw: 40, muted: true) : connect(raw: 0, unmutedReads: 0)
                service.volumeOnUnmute = restored
                service.ignoreMute = ignoresMute
                var checkedVolume = false
                service.afterUnmute = { [weak service] in
                    guard let service else { return }
                    service.wantsMonitorVolume = false
                    service.syncWithPreferences()
                    service.onRead = { code in
                        if code == volume { checkedVolume = true }
                    }
                }
                press(nativeMute ? .mute : .volumeUp)
                service.finish()
                var expected = [Write(volume, target), Write(mute, 2)]
                if restored > target { expected.append(Write(mute, 1)) }
                if ignoresMute { expected.append(Write(volume, target)) }
                suite.expect(checkedVolume && service.writes == expected && service.writtenIDs.allSatisfy { $0 == 7 }
                             && service.nativeMuted == (restored > target && !ignoresMute)
                             && service.raw == (ignoresMute ? target : restored)
                             && service.audioRoutes.isEmpty && service.displays.first?.audio == nil
                             && Keys.AppVolumeMixer.shared.monitorOutput == nil
                             && Hardware.writes.isEmpty && Keys.NotchService.shared.shownLevels.isEmpty,
                             "disabled speaker controls finish the accepted unmute at \(restored)% (native: \(nativeMute), ignores mute: \(ignoresMute))")
            }
        }

        let disconnects: [(String, (DisplaySpeakerVolumeTests.Service) -> Void)] = [
            ("sleep", { $0.displayIsAsleep = true }),
            ("replacement display", { $0.displayFingerprint = "replacement" }),
            ("replacement DDC endpoint on the same port", { $0.connectedSpeakerEndpointID = 2 }),
            ("explicit stop", { $0.stop() }),
        ]
        for (reason, disconnect) in disconnects {
            service = connect(raw: 40, muted: true)
            service.volumeOnUnmute = 80
            var readsAfterLoss = 0
            service.afterUnmute = { [weak service] in
                guard let service else { return }
                service.wantsMonitorVolume = false
                service.syncWithPreferences()
                disconnect(service)
                service.onRead = { _ in readsAfterLoss += 1 }
            }
            press(.mute)
            service.finish()
            suite.expect(readsAfterLoss == 0 && service.writes == [Write(volume, 5), Write(mute, 2)]
                         && Keys.NotchService.shared.shownLevels.isEmpty,
                         "after speaker controls are disabled, \(reason) prevents further DDC reads and writes")
        }

        service = connect(raw: 40, muted: true)
        service.volumeOnUnmute = 80
        var readsDuringRecovery: [UInt8] = []
        var revokedDuringLookup = false
        service.afterUnmute = { [weak service] in
            guard let service else { return }
            service.wantsMonitorVolume = false
            service.syncWithPreferences()
            service.onRead = { [weak service] code in
                readsDuringRecovery.append(code)
                service?.onEndpointLookup = { [weak service] in
                    guard let service else { return }
                    service.onEndpointLookup = nil
                    service.stateLock.withLock { service.invalidateSpeakerRoutes() }
                    revokedDuringLookup = true
                }
            }
        }
        press(.mute)
        service.finish()
        suite.expect(revokedDuringLookup && readsDuringRecovery == [volume]
                     && service.writes == [Write(volume, 5), Write(mute, 2)] && Keys.NotchService.shared.shownLevels.isEmpty,
                     "a physical disconnect during the next registry lookup cancels the remaining recovery reads and writes")

        for nativeMute in [true, false] {
            service = nativeMute ? connect(raw: 40, muted: true) : connect(raw: 0, unmutedReads: 0)
            service.volumeOnUnmute = 80
            service.rejectMute = true
            service.afterUnmute = { [weak service] in
                guard let service else { return }
                service.brightnessControlsEnabled = false
                service.syncWithPreferences()
            }
            press(nativeMute ? .mute : .volumeUp)
            service.finish()
            let target: UInt16 = nativeMute ? 5 : 1
            suite.expect(!service.running && service.audioRoutes.isEmpty && service.raw == target
                         && service.writes == [Write(volume, target), Write(mute, 2), Write(mute, 1), Write(volume, target)]
                         && service.writtenIDs == [7, 7, 7, 7] && Keys.NotchService.shared.shownLevels.isEmpty,
                         "disabled controls finish the rejected re-mute at the last verified positive level (native: \(nativeMute))")
        }

        service = connect(raw: 40, muted: true)
        service.afterUnmute = { [weak service] in
            service?.monitorVolumeKeySettings = .init(stepPercent: 1, maximumPercent: 3)
        }
        press(.mute)
        service.finish()
        suite.expect(service.writes == [Write(volume, 5), Write(mute, 2), Write(mute, 1)] && service.nativeMuted == true
                     && Keys.NotchService.shared.shownLevels.isEmpty,
                     "lowering the ceiling to three percent just after unmute silences a monitor still at five")

        for maximum: UInt16 in [20, 100] {
            service = connect(raw: maximum, maximum: maximum, muted: true)
            service.volumeOnUnmute = maximum
            service.rejectMute = true
            service.afterUnmute = { [weak service] in
                service?.monitorVolumeKeySettings = .init(maximumPercent: 3)
            }
            press(.mute)
            service.finish()
            let writes = [Write(volume, maximum / 20), Write(mute, 2), Write(mute, 1)]
            suite.expect(service.writes == writes + (maximum == 100 ? [Write(volume, 3)] : [])
                         && service.raw == (maximum == 100 ? 3 : maximum) && Keys.NotchService.shared.shownLevels.isEmpty,
                         "the latest ceiling bounds the recovery level and a ceiling below one unit prevents the write")
        }
        for (maximum, ignoresWrite): (UInt16, Bool) in [(100, false), (100, true), (20, false)] {
            let restored = min(80, maximum)
            service = connect(raw: min(40, maximum), maximum: maximum, muted: true)
            service.volumeOnUnmute = restored
            service.rejectMute = true
            var readbacks: [UInt16] = []
            service.onRead = { [weak service] code in
                guard let service, code == volume else { return }
                if service.writes.count == 4 { readbacks.append(service.raw) }
                if service.writes.last == Write(mute, 1) {
                    service.onSend = { [weak service] in
                        service?.monitorVolumeKeySettings = .init(maximumPercent: 3)
                        service?.ignoreVolume = ignoresWrite
                    }
                }
            }
            press(.mute)
            service.finish()
            let recovery = maximum == 100 ? [Write(volume, 3)] : []
            let finalLevel: UInt16 = maximum == 100 && !ignoresWrite ? 3 : restored
            suite.expect(service.monitorVolumeKeySettings.maximumPercent == 3 && service.raw == finalLevel
                         && service.writes == [Write(volume, maximum / 20), Write(mute, 2), Write(mute, 1)] + recovery
                         && service.singleAttemptWrites == recovery && readbacks == (recovery.isEmpty ? [] : [finalLevel])
                         && Keys.NotchService.shared.shownLevels.isEmpty,
                         "a ceiling lowered during recovery pacing sets a representable live level once and reads it back")
        }

        for chip in [BrightnessSupport.chipAddress, BrightnessSupport.hdmiConverterChipAddress] {
            service = connect(raw: 0, unmutedReads: 0, chip: chip)
            service.volumeOnUnmute = 80
            press(.volumeUp)
            service.finish()
            suite.expect(service.nativeMuted == true && Keys.NotchService.shared.shownLevels.isEmpty
                         && service.writes == [Write(volume, 1), Write(mute, 2), Write(mute, 1)]
                         && service.chips.allSatisfy { $0 == chip },
                         "a nonstandard unmute that restores a loud volume is silenced on the original DDC route")
        }
        let converter = BrightnessSupport.hdmiConverterChipAddress
        for nativeMute in [true, false] {
            service = nativeMute ? connect(raw: 40, muted: true, chip: converter)
                                 : connect(raw: 0, unmutedReads: 0, chip: converter)
            service.audioRoutes[8] = .init(path: "port-b", fingerprint: service.displayFingerprint,
                                           service: NSObject(), registryEntryID: 2, chipAddress: BrightnessSupport.chipAddress,
                                           hasNativeMute: true, unmutesLeavingZero: false)
            let otherTarget = BrightnessSupport.SpeakerTarget(displayID: 8, path: "port-b")
            service.displays.append(.init(id: 8, name: "Monitor B", audio: .init(target: otherTarget, volume: 0.5, muted: false, canToggleMute: true)))
            service.volumeOnUnmute = 80
            service.ignoreMute = true
            var checkedMute = false
            var checkedLevel = false
            service.onRead = { [weak service] code in
                if code == mute, service?.writes.last == Write(mute, 1) { checkedMute = true }
                if code == volume, service?.writes.count == 4 { checkedLevel = true }
            }
            service.afterUnmute = { [weak service] in
                guard let service else { return }
                service.actualDevice = 32
                service.selectedAudioOutput = (32, "Monitor B", "monitor-b")
                service.audioOutputGeneration += 1
                Keys.AppVolumeMixer.shared.monitorOutput = service.monitorSpeakerOutput()
            }
            press(nativeMute ? .mute : .volumeUp)
            service.finish()
            let target: UInt16 = nativeMute ? 5 : 1
            let expected = [Write(volume, target), Write(mute, 2), Write(mute, 1), Write(volume, target)]
            suite.expect(checkedMute && checkedLevel && service.nativeMuted == false && service.raw == target && service.writes == expected
                         && service.writtenIDs == [7, 7, 7, 7] && service.chips.allSatisfy { $0 == converter }
                         && Keys.AppVolumeMixer.shared.monitorOutput?.target.displayID == 8
                         && Keys.AppVolumeMixer.shared.systemOutputVolume == 0.5
                         && Hardware.writes.isEmpty && Keys.NotchService.shared.shownLevels.isEmpty,
                         "after switching outputs only the original monitor receives and verifies the recovery level (native: \(nativeMute))")
        }

        service = connect(raw: 40, muted: true)
        service.volumeOnUnmute = 80
        service.afterUnmute = { [weak service] in
            service?.onSend = { [weak service] in service?.displayFingerprint = "replacement" }
        }
        press(.mute)
        service.finish()
        suite.expect(service.displayFingerprint == "replacement" && service.writes == [Write(volume, 5), Write(mute, 2)]
                     && Keys.NotchService.shared.shownLevels.isEmpty,
                     "a monitor that replaces the original during re-mute pacing never receives its safety write")

        for (reason, disconnect) in disconnects {
            service = connect(raw: 40, muted: true)
            service.volumeOnUnmute = 80
            service.ignoreMute = true
            var interrupted = false
            service.onRead = { [weak service] code in
                guard let service, code == mute, service.writes.last == Write(mute, 1) else { return }
                service.onSend = { [weak service] in
                    guard let service else { return }
                    disconnect(service)
                    interrupted = true
                }
            }
            press(.mute)
            service.finish()
            suite.expect(interrupted && service.writes == [Write(volume, 5), Write(mute, 2), Write(mute, 1)]
                         && Keys.NotchService.shared.shownLevels.isEmpty,
                         "\(reason) during recovery pacing cancels the fallback volume write")
        }

        service = connect(raw: 40, muted: true)
        service.volumeOnUnmute = 80
        var readsAfterReplacement = 0
        service.afterUnmute = { [weak service] in
            guard let service, let old = service.audioRoutes[7] else { return }
            service.audioRoutes[7] = .init(path: old.path, fingerprint: old.fingerprint, service: old.service,
                                           registryEntryID: 2, chipAddress: old.chipAddress,
                                           hasNativeMute: true, unmutesLeavingZero: false)
            service.onRead = { _ in readsAfterReplacement += 1 }
        }
        press(.mute)
        service.finish()
        suite.expect(readsAfterReplacement == 0 && service.writes == [Write(volume, 5), Write(mute, 2)]
                     && Keys.NotchService.shared.shownLevels.isEmpty,
                     "even a reused service handle cannot transfer verification or re-mute to a new registry entry")

        service = connect(raw: 40, muted: nil, settings: .init(stepPercent: 1, minimumPercent: 3, maximumPercent: 5))
        let claimedMute = press(.mute)
        service.finish()
        suite.expect(!claimedMute && service.writes.isEmpty && Keys.NotchService.shared.shownLevels.isEmpty,
                     "the mute key passes through without feedback when only volume is supported")

        // Speed. A monitor answers over a slow bus, so a key that first reads the
        // level, writes and then reads it back made every press wait for three
        // transactions. A level this app confirmed moments ago is stepped from
        // directly: one write, with a single read once the keys go quiet.
        let tenths = MonitorVolumeKeySettings(stepPercent: 10)
        var reads = 0
        func countReads(_ service: DisplaySpeakerVolumeTests.Service) { service.onRead = { _ in reads += 1 } }
        func runQueues(_ service: DisplaySpeakerVolumeTests.Service, until done: () -> Bool) {
            while !done(), !service.workQueue.jobs.isEmpty || !Keys.DispatchQueue.main.jobs.isEmpty {
                if !service.workQueue.jobs.isEmpty { service.workQueue.runOne() }
                if !Keys.DispatchQueue.main.jobs.isEmpty { Keys.DispatchQueue.main.runOne() }
            }
        }
        func shown() -> [Double] { Keys.NotchService.shared.shownLevels }

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        reads = 0
        countReads(service)
        press(.volumeUp)
        runQueues(service, until: { shown().count == 2 })
        suite.expect(service.writes == [Write(volume, 50), Write(volume, 60)] && reads == 0 && shown() == [0.5, 0.6],
                     "a key right after a confirmed one writes the next level and shows it without reading first")
        suite.expect(service.displays[0].audio?.volume == 0.6 && service.displays[0].audio?.muted == false,
                     "the level a direct step wrote is published as audible")
        service.finish()
        suite.expect(reads == 2 && service.writes.count == 2 && service.displays[0].audio?.volume == 0.6,
                     "once the keys go quiet the monitor is read once, level and mute, and nothing is written")

        // A level the monitor just reported is not owed a confirmation. Were it, the read that confirms it
        // would be owed one too, and the monitor would be read for ever.
        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        runQueues(service, until: { shown().count == 1 })
        reads = 0
        countReads(service)
        for _ in 0..<8 {
            if !service.workQueue.jobs.isEmpty { service.workQueue.runOne() }
            if !Keys.DispatchQueue.main.jobs.isEmpty { Keys.DispatchQueue.main.runOne() }
        }
        suite.expect(reads == 0 && service.writes == [Write(volume, 50)],
                     "a level the monitor just reported is not followed by another read")

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        service.ignoreVolume = true
        press(.volumeUp)
        service.finish()
        suite.expect(shown() == [0.5, 0.6] && service.raw == 50 && service.displays[0].audio?.volume == 0.5,
                     "a level the monitor did not take is corrected by the read that follows")

        service = connect(raw: 40, muted: nil, settings: tenths)
        press(.volumeUp)
        service.finish()
        reads = 0
        countReads(service)
        press(.volumeUp)
        runQueues(service, until: { shown().count == 2 })
        suite.expect(service.writes == [Write(volume, 50), Write(volume, 60)] && reads > 0
                     && service.displays[0].audio?.muted == nil,
                     "a monitor whose mute cannot be read keeps the full transaction: nothing here says it is audible")

        // A monitor behind the Mac's HDMI converter answers on another chip, and
        // a monitor still owed an unmute must have it sent: neither is a reason
        // to skip the speed-up, but both must survive it.
        service = connect(raw: 40, chip: 0x4A, settings: tenths)
        press(.volumeUp)
        service.finish()
        service.chips = []
        reads = 0
        countReads(service)
        press(.volumeUp)
        runQueues(service, until: { shown().count == 2 })
        suite.expect(service.writes == [Write(volume, 50), Write(volume, 60)] && reads == 0
                     && service.chips == [0x4A],
                     "a direct step is sent to the chip the monitor's route was found on")

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        service.pendingSpeakerUnmutes["port-a"] = service.audioLifetime
        reads = 0
        countReads(service)
        press(.volumeUp)
        runQueues(service, until: { shown().count == 2 })
        suite.expect(reads > 0 && service.writes.first == Write(volume, 50),
                     "a monitor still owed an unmute is read and decided in full, not stepped blind")

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        service.rejectVolume = true
        press(.volumeUp)
        service.finish()
        suite.expect(service.speakerBeliefs.isEmpty && shown() == [0.5],
                     "a write the monitor refused leaves no level to step from")

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        // The monitor was reconnected and changed meanwhile: the new connection
        // publishes its own reading and nothing seen on the old one applies.
        service.audioLifetime &+= 1
        service.raw = 20
        if let audio = service.displays[0].audio {
            var target = audio.target
            target.connectionGeneration = service.audioLifetime
            service.displays[0].audio = .init(target: target, volume: 0.2, muted: false, canToggleMute: true)
        }
        reads = 0
        countReads(service)
        press(.volumeUp)
        service.finish()
        suite.expect(service.writes == [Write(volume, 50), Write(volume, 30)] && reads > 0,
                     "a level seen on another connection of the monitor is not stepped from")

        service = connect(raw: 20, settings: .init(stepPercent: 10, minimumPercent: 0))
        press(.volumeDown)
        service.finish()
        service.rejectVolume = true
        press(.volumeDown)
        service.finish()
        suite.expect(service.speakerBeliefs.isEmpty,
                     "a change decided from a fresh reading that fails leaves no level to step from")

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        service.raw = 20
        Hardware.uptime = 4
        reads = 0
        countReads(service)
        press(.volumeUp)
        service.finish()
        suite.expect(service.writes == [Write(volume, 50), Write(volume, 30)] && reads > 0,
                     "a level confirmed more than three seconds ago is not stepped from")

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        service.onSend = { [weak service] in
            service?.monitorVolumeKeySettings = .init(stepPercent: 10, maximumPercent: 50)
        }
        press(.volumeUp)
        service.finish()
        suite.expect(service.writes == [Write(volume, 50)] && shown() == [0.5],
                     "a ceiling lowered while a direct step waits for the bus cancels it too")

        service = connect(raw: 20, settings: .init(stepPercent: 10, minimumPercent: 0))
        press(.volumeDown)
        service.finish()
        reads = 0
        countReads(service)
        press(.volumeDown)
        service.finish()
        suite.expect(reads > 0 && service.raw == 0 && service.nativeMuted == true,
                     "reaching zero is decided from a fresh reading and still mutes the monitor")

        service = connect(raw: 40, settings: tenths)
        press(.mute)
        service.finish()
        reads = 0
        countReads(service)
        press(.volumeUp)
        service.finish()
        suite.expect(reads > 0 && service.nativeMuted == false,
                     "a key after a mute reads the monitor before it lifts the mute")

        service = connect(raw: 40, settings: .init(stepPercent: 10, maximumPercent: 50))
        press(.volumeUp)
        service.finish()
        reads = 0
        countReads(service)
        press(.volumeUp)
        service.finish()
        suite.expect(service.writes == [Write(volume, 50)] && reads > 0,
                     "a key at the ceiling leaves the monitor alone after asking it")

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        reads = 0
        countReads(service)
        press(.mute)
        service.finish()
        suite.expect(reads > 0 && service.nativeMuted == true,
                     "a mute after a key is decided from a fresh reading")

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        reads = 0
        countReads(service)
        Keys.AppVolumeMixer.shared.requestOutputAdjustment(volume: 0.8)
        runQueues(service, until: { service.writes.count == 2 })
        suite.expect(service.writes == [Write(volume, 50), Write(volume, 80)] && reads == 0,
                     "the monitor slider also writes straight after a confirmed level")

        // The Displays panel slider plays a sound once the monitor confirms its last request, and the
        // readback of the full transaction is what confirms it: it never writes straight from a belief.
        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        reads = 0
        countReads(service)
        let sliderFeedback = SpeakerSliderFeedback { DisplaySpeakerVolumeTests.Service.shared.sliderFeedbackOutput }
        service.requestSpeakers(.set(volume: 0.8, muted: nil), target: service.displays[0].audio!.target,
                                sliderFeedback: sliderFeedback.request())
        service.finish()
        suite.expect(reads > 0 && service.writes == [Write(volume, 50), Write(volume, 80)] && service.raw == 80,
                     "the panel slider keeps the full transaction after a confirmed level, so its feedback has a readback to wait for")

        // A write straight from a belief goes through the same checks as the transaction's own volume
        // write: a route lost while the bus paces it cancels it and leaves nothing to step from.
        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        service.onSend = { [weak service] in service?.audioLifetime &+= 1 }
        press(.volumeUp)
        service.finish()
        suite.expect(service.writes == [Write(volume, 50)] && service.speakerBeliefs.isEmpty && shown() == [0.5],
                     "a direct write whose route was lost while the bus paced it is cancelled")

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        reads = 0
        countReads(service)
        press(.volumeUp)
        runQueues(service, until: { shown().count == 2 })
        press(.volumeUp)
        // The read that follows a quiet moment would fall due after this press.
        let due = Keys.DispatchQueue.main.jobs.removeFirst()
        Keys.DispatchQueue.main.jobs.append(due)
        service.finish()
        suite.expect(service.writes == [Write(volume, 50), Write(volume, 60), Write(volume, 70)] && reads == 2
                     && service.displays[0].audio?.volume == 0.7,
                     "a key that lands before the quiet-time read takes its place, so one read follows the last key")

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        reads = 0
        countReads(service)
        press(.volumeUp)
        runQueues(service, until: { shown().count == 2 })
        press(.volumeUp)
        service.finish()
        suite.expect(service.writes == [Write(volume, 50), Write(volume, 60), Write(volume, 70)]
                     && service.raw == 70 && service.displays[0].audio?.volume == 0.7,
                     "a key that lands while the quiet-time read is running is applied after it")

        // Two monitors on one bus. A level written to the first without a reading is owed a confirmation. A
        // transaction on the second, running when the quiet time is up or finished before it, must neither
        // cancel that confirmation nor make it give up: it follows once the bus is free.
        for secondFinishesFirst in [false, true] {
            service = connect(raw: 40, settings: tenths)
            let second = DisplaySpeakerVolumeTests.addMonitor(to: service, id: 8, path: "port-b")
            press(.volumeUp)
            service.finish()
            service.ignoreVolume = true
            press(.volumeUp)
            runQueues(service, until: { shown().count == 2 })
            // The first monitor shows 60 and is owed a read; the monitor itself kept 50.
            service.ignoreVolume = false
            service.readIDs = []
            service.requestSpeakers(.set(volume: 0.5, muted: nil), target: second)
            service.workQueue.runOne()
            if secondFinishesFirst {
                let secondDone = Keys.DispatchQueue.main.jobs.removeLast()
                secondDone()
            }
            Keys.DispatchQueue.main.runOne()
            service.finish()
            suite.expect(service.readIDs.contains(7) && service.displays[0].audio?.volume == 0.5,
                         secondFinishesFirst
                            ? "a write to another monitor that finished before the quiet time does not cancel this one's confirmation"
                            : "a write to another monitor that holds the bus when the quiet time is up delays this one's confirmation instead of dropping it")
        }

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        Hardware.uptime = 2
        press(.volumeUp)
        runQueues(service, until: { shown().count == 2 })
        Hardware.uptime = 4
        reads = 0
        countReads(service)
        press(.volumeUp)
        // The read that follows a quiet moment falls due after this press.
        let early = Keys.DispatchQueue.main.jobs.removeFirst()
        Keys.DispatchQueue.main.jobs.append(early)
        runQueues(service, until: { shown().count == 3 })
        suite.expect(service.writes.count == 3 && reads > 0,
                     "steps written without a reading stop being trusted three seconds after the last real one")
        service.finish()

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        press(.volumeUp)
        runQueues(service, until: { shown().count == 2 })
        service.displays[0].isActive = false
        reads = 0
        countReads(service)
        service.finish()
        suite.expect(reads == 0 && service.writes.count == 2,
                     "a monitor that went away is not read once the keys go quiet")

        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        press(.volumeUp)
        runQueues(service, until: { shown().count == 2 })
        let late = Keys.DispatchQueue.main.jobs.removeFirst()
        press(.volumeUp)
        service.finish()
        reads = 0
        countReads(service)
        late()
        service.finish()
        suite.expect(reads == 0 && service.writes.count == 3,
                     "a quiet-time read that falls due after a newer key finished does nothing")

        // The same, while the newer key is the one still unconfirmed: reading the monitor then would land in the
        // middle of the burst, and the newer key brings its own read.
        service = connect(raw: 40, settings: tenths)
        press(.volumeUp)
        service.finish()
        press(.volumeUp)
        runQueues(service, until: { shown().count == 2 })
        let older = Keys.DispatchQueue.main.jobs.removeFirst()
        press(.volumeUp)
        runQueues(service, until: { shown().count == 3 })
        reads = 0
        countReads(service)
        older()
        while !service.workQueue.jobs.isEmpty { service.workQueue.runOne() }
        suite.expect(reads == 0 && service.writes.count == 3,
                     "a confirmation owed to an older key does nothing while a newer key is still unconfirmed")
        service.finish()
        suite.expect(reads == 2 && service.writes.count == 3 && service.displays[0].audio?.volume == 0.7,
                     "the newest key is confirmed by its own read, once")

        // The rule behind it, without the queue: which changes may start from a
        // level that was not just read.
        typealias Level = BrightnessSupport.SpeakerLevel
        typealias Change = BrightnessSupport.SpeakerChange
        func belief(raw: UInt16 = 40, maximum: UInt16 = 100, muted: Bool? = false, generation: UInt64 = 1,
                    readAt: TimeInterval = 10, predicted: Bool = false) -> BrightnessSupport.SpeakerBelief {
            BrightnessSupport.SpeakerBelief(level: Level(raw: raw, maximum: maximum), muted: muted,
                                            generation: generation, readAt: readAt, predicted: predicted)
        }
        func known(_ change: Change, _ belief: BrightnessSupport.SpeakerBelief?, generation: UInt64 = 1,
                   now: TimeInterval = 11, settings: MonitorVolumeKeySettings = tenths) -> Level? {
            BrightnessSupport.knownLevelTarget(for: change, belief: belief, generation: generation,
                                               now: now, keySettings: settings)
        }
        let raise = Change.step(levels: [{ $0 + 0.1 }], raises: true)
        let lower = Change.step(levels: [{ $0 - 0.1 }], raises: false)
        suite.expect(known(raise, belief()) == Level(raw: 50, maximum: 100)
                     && known(lower, belief()) == Level(raw: 30, maximum: 100),
                     "a fresh reading is stepped from without asking the monitor")
        suite.expect(known(raise, belief(predicted: true)) == Level(raw: 50, maximum: 100),
                     "a level this app wrote and has not read back yet can be stepped from")
        suite.expect(known(raise, belief(readAt: 10), now: 13) != nil && known(raise, belief(readAt: 10), now: 13.01) == nil
                     && known(raise, belief(readAt: 10), now: 9) == nil,
                     "a reading is trusted for three seconds, never longer and never from the future")
        suite.expect(BrightnessSupport.speakerVerifyDelay > 0
                     && BrightnessSupport.speakerVerifyDelay < BrightnessSupport.speakerTrustWindow,
                     "a level written without a reading is confirmed after a short quiet time, inside the time it is trusted")
        suite.expect(known(raise, belief(generation: 1), generation: 2) == nil && known(raise, nil) == nil,
                     "a reading from another connection, or none at all, is not a level to step from")
        suite.expect(known(raise, belief(muted: true)) == nil && known(raise, belief(muted: nil)) == nil
                     && known(raise, belief(raw: 0)) == nil,
                     "a muted, undecided or silent monitor is read before any change")
        suite.expect(known(lower, belief(raw: 10)) == nil && known(lower, belief(raw: 5)) == nil,
                     "a step that reaches zero is decided from a fresh reading")
        suite.expect(known(raise, belief(raw: 50), settings: .init(stepPercent: 10, maximumPercent: 50)) == nil
                     && known(lower, belief(raw: 20), settings: .init(stepPercent: 10, minimumPercent: 20)) == nil,
                     "a step that changes nothing at a limit is left to a fresh reading")
        suite.expect(known(.step(levels: [{ _ in .nan }], raises: true), belief()) == nil
                     && known(.step(levels: [{ _ in .infinity }], raises: true), belief()) == nil,
                     "a step that is not a number never reaches the monitor")
        suite.expect(known(.toggleMute, belief()) == nil && known(.verification, belief()) == nil,
                     "a mute toggle and the quiet-time read always talk to the monitor first")
        suite.expect(known(.set(volume: 0.8, muted: nil), belief()) == Level(raw: 80, maximum: 100)
                     && known(.set(volume: 0.8, muted: nil), belief(maximum: 40)) == Level(raw: 32, maximum: 40),
                     "an absolute level is scaled to the monitor's own range")
        suite.expect(known(.set(volume: 0, muted: nil), belief()) == nil
                     && known(.set(volume: 0.4, muted: nil), belief()) == nil
                     && known(.set(volume: .nan, muted: nil), belief()) == nil
                     && known(.set(volume: 0.5, muted: false), belief()) == nil
                     && known(.set(volume: nil, muted: nil), belief()) == nil,
                     "silence, no change, a mute request or a bad number are left to a fresh reading")
        do {
            var needsUnmute = false
            var confirmedZeroUnmute = false
            var wrote = false
            let quiet = BrightnessSupport.applySpeakerChange(
                .verification, hasNativeMute: true, unmutesLeavingZero: false, muteVersion: nil, hasEndpointID: true,
                keySettings: MonitorVolumeKeySettings(minimumPercent: 0), unmuteCeiling: { $0 },
                canVerifyUnmute: { true }, needsUnmute: &needsUnmute, confirmedZeroUnmute: &confirmedZeroUnmute,
                read: { $0 == volume ? (0, 100) : (2, 2) }, write: { _, value in wrote = true; return value })
            suite.expect(!wrote && quiet?.level == Level(raw: 0, maximum: 100) && quiet?.muted == false,
                         "the quiet-time read only reports, even for a monitor sitting at zero unmuted")
        }

        let defaults = MonitorVolumeKeySettings(stepPercent: .nan, minimumPercent: -1, maximumPercent: 0)
        suite.expect(defaults.stepPercent == 6.25 && defaults.minimumPercent == 0 && defaults.maximumPercent == 100,
                     "invalid or missing preferences use the standard grid and full range")
        let domain = "vorss.tests.monitor-volume-keys.\(UUID().uuidString)"
        if let preferences = UserDefaults(suiteName: domain) {
            defer { preferences.removePersistentDomain(forName: domain) }
            preferences.set(10.0, forKey: DefaultsKey.ddcVolumeStep)
            preferences.set(20, forKey: DefaultsKey.ddcVolumeMinimum)
            preferences.set(70, forKey: DefaultsKey.ddcVolumeMaximum)
            suite.expect(MonitorVolumeKeySettings(in: preferences) == limits,
                         "the keys read the step and limits stored by the settings controls")
        } else {
            suite.expect(false, "the isolated monitor volume preference suite opens")
        }
        for key in [DefaultsKey.ddcVolumeStep, DefaultsKey.ddcVolumeMinimum, DefaultsKey.ddcVolumeMaximum] {
            suite.expect(SettingsBackupSupport.exportKeys().contains(key), "monitor key setting travels in backup: \(key)")
        }
    }
}
