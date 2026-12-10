// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum MonitorVolumePointerTests {
    static func run(_ suite: TestSuite) {
        typealias Keys = NotchVolumeRoutingTests
        typealias Hardware = MixerOutputAdjustmentContract.Hardware
        typealias Write = DisplaySpeakerVolumeTests.Write
        let volume = BrightnessSupport.audioVolumeCode
        let mute = BrightnessSupport.audioMuteCode

        var tap = Keys.Service()
        func connect(followsPointer: Bool = true, pointer: UInt32? = 8) -> DisplaySpeakerVolumeTests.Service {
            Hardware.reset()
            Keys.DispatchQueue.main = MixerOutputAdjustmentContract.Queue()
            Keys.AppVolumeMixer.shared = MixerOutputAdjustmentContract.Mixer()
            Keys.UserDefaults.precise = false
            Keys.NotchService.shared.shownLevels = []
            Keys.State.speakerFeedback = []
            tap = Keys.Service()
            let service = DisplaySpeakerVolumeTests.connect(Keys.AppVolumeMixer.shared, raw: 40)
            service.monitorVolumeKeySettings = .init(stepPercent: 10)
            service.audioRoutes[8] = .init(path: "port-b", fingerprint: "fixture-identity",
                                           service: NSObject(), registryEntryID: 1, chipAddress: BrightnessSupport.chipAddress,
                                           hasNativeMute: true, unmutesLeavingZero: false)
            service.displays.append(.init(id: 8, name: "Monitor B", audio: .init(
                target: .init(displayID: 8, path: "port-b"), volume: 0.4, muted: false, canToggleMute: true)))
            service.volumeKeysFollowPointer = followsPointer
            service.pointerDisplay = pointer
            return service
        }
        func key(_ key: PreciseVolumeMediaKey, _ state: Int, flags: CGEventFlags = []) -> Bool {
            tap.routeMonitorVolume(.init(data1: Int(key.rawValue) << 16 | state), flags: flags)
        }
        @discardableResult
        func press(_ pressed: PreciseVolumeMediaKey) -> Bool {
            key(pressed, 0x0a00) && key(pressed, 0x0b00)
        }

        var service = connect(followsPointer: false)
        press(.volumeUp)
        service.finish()
        suite.expect(service.writtenIDs == [7],
                     "with the pointer setting off, a key over another monitor's speakers still moves the output's monitor")

        service = connect()
        suite.expect(press(.volumeUp), "a volume key over another monitor's speakers is claimed")
        service.finish()
        suite.expect(service.writtenIDs == [8] && service.writes == [Write(volume, 50)],
                     "a volume key reaches the speakers of the monitor under the pointer")

        service = connect(pointer: 9)
        press(.volumeUp)
        service.finish()
        suite.expect(service.writtenIDs == [7] && service.clickDeviceUIDs == ["monitor-a"],
                     "a pointer over a display without speakers falls back to the output's monitor")
        service = connect(pointer: 7)
        press(.volumeUp)
        service.finish()
        suite.expect(service.writtenIDs == [7] && service.clickDeviceUIDs == ["monitor-a"],
                     "a pointer over the output's own monitor keeps the output's path and its click")

        service = connect()
        service.selectedAudioOutput = (33, "Monitor C", "monitor-c")
        Keys.AppVolumeMixer.shared.monitorOutput = service.monitorSpeakerOutput()
        suite.expect(press(.volumeUp), "a monitor output without speakers still lets the pointer claim a key")
        service.finish()
        suite.expect(service.writtenIDs == [8],
                     "with no speakers on the output's monitor, the pointer still reaches a monitor that has them")
        let reached = service.writtenIDs
        service.pointerDisplay = 9
        suite.expect(!press(.volumeUp), "a key with nothing to reach is left to macOS")
        service.finish()
        suite.expect(service.writtenIDs == reached,
                     "with no speakers under the pointer or on the output, the key stays with macOS")

        service = connect()
        service.selectedAudioOutput = (40, nil, "airpods")
        Keys.AppVolumeMixer.shared.monitorOutput = service.monitorSpeakerOutput()
        suite.expect(!press(.volumeUp) && !press(.mute), "an output macOS can set keeps its keys")
        service.finish()
        suite.expect(service.writes.isEmpty && Keys.State.speakerFeedback.isEmpty,
                     "with an output macOS can set, a volume key over a monitor with speakers stays with macOS")

        service = connect()
        suite.expect(press(.mute), "a mute key over another monitor with a mute control is claimed")
        service.finish()
        suite.expect(service.writtenIDs == [8] && service.writes == [Write(mute, 1)] && service.nativeMuted == true,
                     "the mute key toggles the mute of the monitor under the pointer")
        service = connect()
        service.displays[1].audio = .init(target: .init(displayID: 8, path: "port-b"), volume: 0.4, muted: nil,
                                          canToggleMute: false)
        press(.mute)
        service.finish()
        suite.expect(service.writtenIDs == [7] && service.writes == [Write(mute, 1)],
                     "a mute key over speakers without a mute control falls back to the output's monitor")

        service = connect()
        suite.expect(key(.volumeUp, 0x0a00), "a press starts over the monitor under the pointer")
        service.finish()
        service.pointerDisplay = 7
        suite.expect(key(.volumeUp, 0x0a01) && key(.volumeUp, 0x0a01) && key(.volumeUp, 0x0b00),
                     "the repeats and the release of a pointer press stay consumed")
        service.finish()
        suite.expect(!service.writtenIDs.isEmpty && service.writtenIDs.allSatisfy { $0 == 8 } && service.raw > 50,
                     "a held key that went to the monitor under the pointer keeps going there wherever the pointer moves")

        service = connect(pointer: 7)
        suite.expect(key(.volumeUp, 0x0a00), "a press starts on the output's monitor")
        service.finish()
        service.pointerDisplay = 8
        suite.expect(key(.volumeUp, 0x0a01) && key(.volumeUp, 0x0b00), "its repeat and release stay consumed")
        service.finish()
        suite.expect(service.writtenIDs == [7, 7] && Keys.State.speakerFeedback.isEmpty
                     && service.clickDeviceUIDs == ["monitor-a"],
                     "a held key that went to the output's monitor keeps going there when the pointer moves onto speakers")
        suite.expect(press(.volumeUp), "a fresh press is claimed after the release")
        service.finish()
        suite.expect(service.writtenIDs == [7, 7, 8], "after the key is released, the next press follows the pointer again")

        service = connect(pointer: 9)
        service.selectedAudioOutput = (33, "Monitor C", "monitor-c")
        Keys.AppVolumeMixer.shared.monitorOutput = service.monitorSpeakerOutput()
        let leftDown = key(.volumeUp, 0x0a00)
        service.pointerDisplay = 8
        suite.expect(!leftDown && !key(.volumeUp, 0x0a01) && !key(.volumeUp, 0x0b00),
                     "every half of a press left to macOS passes through")
        service.finish()
        suite.expect(service.writes.isEmpty,
                     "a held key that went to macOS stays with macOS when the pointer moves onto speakers")

        service = connect()
        suite.expect(key(.mute, 0x0a00) && key(.mute, 0x0a01) && key(.mute, 0x0a01) && key(.mute, 0x0b00),
                     "every half of a held mute over another monitor is consumed")
        service.finish()
        suite.expect(service.writtenIDs == [8] && service.writes == [Write(mute, 1)],
                     "a held mute key over another monitor toggles once")

        service = connect()
        press(.volumeUp)
        service.finish()
        suite.expect(Keys.State.speakerFeedback.count == 1 && Keys.State.speakerFeedback.last?.displayID == 8
                     && Keys.State.speakerFeedback.last?.volume == 0.5 && Keys.NotchService.shared.shownLevels.isEmpty,
                     "the level shown after a pointer press is that monitor's")
        service = connect()
        service.rejectVolume = true
        press(.volumeUp)
        service.finish()
        suite.expect(service.writtenIDs == [8] && Keys.State.speakerFeedback.isEmpty,
                     "a rejected pointer write shows no level")

        service = connect(pointer: 7)
        suite.expect(key(.volumeUp, 0x0a00), "an output press waits for its release")
        service.finish()
        service.pointerDisplay = 8
        suite.expect(key(.volumeDown, 0x0a00), "a pointer press starts while the output's key is held")
        suite.expect(key(.volumeUp, 0x0b00) && key(.volumeDown, 0x0b00), "both releases are consumed")
        service.finish()
        suite.expect(service.writtenIDs == [7, 8] && service.clicks == 0,
                     "a pointer press plays no click and cancels the output's pending click")

        service = connect()
        service.defaultOutputReads = 0
        suite.expect(key(.volumeUp, 0x0a00), "the pointer press is claimed in the event tap")
        let quietTap = service.defaultOutputReads == 0 && service.audioOutputQueue.jobs.isEmpty
            && service.workQueue.jobs.isEmpty && service.writes.isEmpty
        _ = key(.volumeUp, 0x0b00)
        service.finish()
        suite.expect(quietTap && service.writtenIDs == [8],
                     "the pointer press is resolved without reading CoreAudio in the event tap")

        service = connect()
        suite.expect(key(.volumeUp, 0x0a00), "a press starts over a monitor that later leaves")
        service.finish()
        let written = service.writtenIDs
        let shown = Keys.State.speakerFeedback.count
        service.displays.removeAll { $0.id == 8 }
        service.audioRoutes[8] = nil
        suite.expect(key(.volumeUp, 0x0a01) && key(.volumeUp, 0x0a01) && key(.volumeUp, 0x0b00),
                     "the repeats and release of a monitor that left stay consumed")
        service.finish()
        suite.expect(written == [8] && service.writtenIDs == written && Keys.State.speakerFeedback.count == shown,
                     "a held key whose monitor left writes nothing and stays consumed until release")

        service = connect()
        service.actualDevice = 40
        press(.volumeUp)
        service.finish()
        suite.expect(!service.writtenIDs.contains(8) && Keys.State.speakerFeedback.isEmpty,
                     "a pointer press made before the switch to an output macOS can set is announced moves no monitor")
        service = connect()
        suite.expect(key(.volumeUp, 0x0a00), "a pointer press starts while the sound plays through a monitor")
        service.finish()
        let beforeSwitch = service.writtenIDs
        let shownBeforeSwitch = Keys.State.speakerFeedback.count
        service.actualDevice = 40
        let claimedAfterSwitch = key(.volumeUp, 0x0a01) && key(.volumeUp, 0x0a01) && key(.volumeUp, 0x0b00)
        service.finish()
        suite.expect(claimedAfterSwitch && beforeSwitch == [8] && service.writtenIDs == beforeSwitch
                     && Keys.State.speakerFeedback.count == shownBeforeSwitch,
                     "a held pointer key stops moving the monitor once the output becomes one macOS can set")
        service = connect()
        suite.expect(key(.volumeUp, 0x0a00), "a pointer press starts before the output switch is announced")
        service.finish()
        let refreshesBeforeSwitch = service.refreshes
        service.actualDevice = 40
        service.selectedAudioOutput = (40, nil, "airpods")
        Keys.AppVolumeMixer.shared.monitorOutput = service.monitorSpeakerOutput()
        let claimedAfterNotice = key(.volumeUp, 0x0a01) && key(.volumeUp, 0x0a01) && key(.volumeUp, 0x0b00)
        service.finish()
        suite.expect(claimedAfterNotice && service.writtenIDs == [8] && service.refreshes == refreshesBeforeSwitch
                     && service.displays.first { $0.id == 8 }?.audio != nil,
                     "a held pointer key after an announced output switch keeps the monitor's speakers and rescans nothing")

        service = connect()
        Keys.UserDefaults.precise = true
        tap.gate.minimumSpacing = 60
        suite.expect(press(.volumeUp) && press(.volumeUp), "both wheel clicks over the monitor are consumed")
        service.finish()
        suite.expect(service.writtenIDs == [8] && service.writes == [Write(volume, 41)],
                     "precise volume thins wheel bursts sent to the monitor under the pointer")
        Keys.UserDefaults.precise = false
    }
}
