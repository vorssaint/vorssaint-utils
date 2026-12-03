// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import CoreAudio
import Foundation

/// The real shortcut switch runs against in-memory outputs. Nothing is routed.
enum SoundOutputSwitchContract {
    struct Device {
        let uid: String
        let canBeDefaultOutput: Bool
        var audioObjectID: AudioObjectID = 0
    }

    final class Mixer {
        typealias MixerOutputDevice = Device

        var outputDevices: [Device] = []
        var currentOutputDeviceUID: String?
        var switchedTo: [String] = []
        @Published var outputControlDeviceID: AudioObjectID?

        func setUniversalOutputDeviceUID(_ uid: String) -> Bool {
            switchedTo.append(uid)
            return true
        }
    }

    static func run(_ suite: TestSuite) {
        let mixer = Mixer()
        mixer.outputDevices = [Device(uid: "BuiltInSpeakerDevice", canBeDefaultOutput: true),
                               Device(uid: "ExternalDisplay", canBeDefaultOutput: true)]
        mixer.currentOutputDeviceUID = "BuiltInSpeakerDevice"
        suite.expect(mixer.switchToNextSoundOutput(in: ["BuiltInSpeakerDevice"]) && mixer.switchedTo.isEmpty,
                     "the only selected output already playing is not reported as a failed switch")
        suite.expect(!mixer.switchToNextSoundOutput(in: ["USBHeadphones"]) && mixer.switchedTo.isEmpty,
                     "a selection with no connected output still fails")
        suite.expect(mixer.switchToNextSoundOutput(in: ["BuiltInSpeakerDevice", "ExternalDisplay"])
                     && mixer.switchedTo == ["ExternalDisplay"],
                     "two selected outputs still switch to the next one")

        // The AirPlay entry is a per-app route: the mixer never marks it as a
        // possible system output, so the shortcut skips it like any output
        // that cannot be the default.
        let airPlayUID = AirPlayRouteManager.airPlaySentinelUID
        mixer.outputDevices = [Device(uid: "BuiltInSpeakerDevice", canBeDefaultOutput: true),
                               Device(uid: airPlayUID, canBeDefaultOutput: false),
                               Device(uid: "ExternalDisplay", canBeDefaultOutput: true)]
        mixer.currentOutputDeviceUID = "BuiltInSpeakerDevice"
        mixer.switchedTo = []
        suite.expect(mixer.switchToNextSoundOutput(in: ["BuiltInSpeakerDevice", airPlayUID, "ExternalDisplay"])
                     && mixer.switchedTo == ["ExternalDisplay"],
                     "the output shortcut skips the per-app AirPlay entry")
        checkConfirmation(suite)
    }

    private static func checkConfirmation(_ suite: TestSuite) {
        let mixer = Mixer()
        mixer.outputDevices = [
            Device(uid: "speakers", canBeDefaultOutput: true, audioObjectID: 10),
            Device(uid: "headphones", canBeDefaultOutput: true, audioObjectID: 20)
        ]
        mixer.outputControlDeviceID = 10
        mixer.currentOutputDeviceUID = "headphones"

        func drain() {
            var delivered = false
            DispatchQueue.main.async { delivered = true }
            let deadline = Date().addingTimeInterval(1)
            while !delivered && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.005))
            }
            suite.expect(delivered, "queued output confirmation settles within the test deadline")
        }

        var confirmations: [String?] = []
        let first = mixer.confirmSoundOutput("headphones").sink { confirmations.append($0?.uid) }
        drain()
        suite.expect(confirmations.isEmpty, "an optimistic selection does not confirm the output")
        first.cancel()

        mixer.outputControlDeviceID = nil
        mixer.currentOutputDeviceUID = "speakers"
        let latest = mixer.confirmSoundOutput("speakers").sink { confirmations.append($0?.uid) }
        mixer.outputControlDeviceID = 20
        drain()
        suite.expect(confirmations.isEmpty, "a superseded switch cannot confirm when its snapshot arrives")
        mixer.outputControlDeviceID = 10
        drain()
        suite.expect(confirmations == ["speakers"], "feedback confirms only the latest matching HAL snapshot")
        latest.cancel()

        confirmations.removeAll()
        let unconfirmed = mixer.confirmSoundOutput("headphones", within: .milliseconds(20))
            .sink { confirmations.append($0?.uid) }
        let deadline = Date().addingTimeInterval(1)
        while confirmations.isEmpty && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.005))
        }
        suite.expect(confirmations == [nil], "a write that never becomes the default reports an unconfirmed output")
        unconfirmed.cancel()
    }
}
