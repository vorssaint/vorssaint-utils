// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Which outputs join the shared headphones device and where stopping returns
/// the sound. No audio device is created or touched.
enum SharedHeadphonesTests {
    typealias Candidate = MixerRoutingSupport.SharedHeadphonesCandidate

    static func run(_ suite: TestSuite) {
        let sony = Candidate(uid: "sony", isHeadphones: true, isBluetooth: true, canBeDefaultOutput: true)
        let boat = Candidate(uid: "boat", isHeadphones: false, isBluetooth: true, canBeDefaultOutput: true)
        let wired = Candidate(uid: "jack", isHeadphones: true, isBluetooth: false, canBeDefaultOutput: true)
        let speakers = Candidate(uid: "speakers", isHeadphones: false, isBluetooth: false, canBeDefaultOutput: true)
        let display = Candidate(uid: "display", isHeadphones: false, isBluetooth: false, canBeDefaultOutput: true)
        let shared = Candidate(uid: MixerRoutingSupport.sharedHeadphonesDeviceUID,
                               isHeadphones: true, isBluetooth: false, canBeDefaultOutput: true)
        let perAppOnly = Candidate(uid: "airplay", isHeadphones: true, isBluetooth: true, canBeDefaultOutput: false)
        func members(_ outputs: [Candidate]) -> [String] {
            MixerRoutingSupport.sharedHeadphonesMemberUIDs(outputs)
        }

        suite.expect(members([speakers, sony, display, boat]) == ["sony", "boat"],
                     "two wireless headphones share while speakers and displays stay out")
        suite.expect(members([sony, speakers, boat, wired]) == ["sony", "boat", "jack"],
                     "wired headphones join too, in the listed order, the first being the clock")
        suite.expect(members([boat, speakers]).isEmpty,
                     "a single pair of headphones has nothing to share with")
        suite.expect(members([sony, shared]).isEmpty && members([shared, sony, boat]) == ["sony", "boat"],
                     "the shared device never counts as one of its own members")
        suite.expect(members([sony, perAppOnly]).isEmpty,
                     "an output that cannot be the system default cannot join")
        suite.expect(members([sony, sony, boat]) == ["sony", "boat"]
                     && members([sony, Candidate(uid: "  ", isHeadphones: true, isBluetooth: true,
                                                 canBeDefaultOutput: true)]).isEmpty,
                     "duplicate and blank device UIDs are not counted twice or at all")

        func restore(_ previous: String?, _ available: Set<String>) -> String? {
            MixerRoutingSupport.sharedHeadphonesRestoreUID(previousUID: previous,
                                                           memberUIDs: ["sony", "boat"],
                                                           availableUIDs: available)
        }
        suite.expect(restore("speakers", ["speakers", "sony", "boat"]) == "speakers",
                     "stopping returns to the output in use before sharing")
        suite.expect(restore("display", ["speakers", "boat"]) == "boat",
                     "a disconnected previous output falls back to headphones still connected")
        suite.expect(restore(nil, ["speakers", "sony"]) == "sony",
                     "after a relaunch the first sharing headphones take the sound")
        suite.expect(restore(MixerRoutingSupport.sharedHeadphonesDeviceUID,
                             [MixerRoutingSupport.sharedHeadphonesDeviceUID]) == nil,
                     "the device being removed is never the place the sound returns to")

        let sharedUID = MixerRoutingSupport.sharedHeadphonesDeviceUID
        func action(exists: Bool = true, current: String? = MixerRoutingSupport.sharedHeadphonesDeviceUID,
                    members: [String] = ["sony", "boat"], available: Set<String>,
                    candidates: [String], previous: String? = "speakers",
                    rebuiltFor: [String]? = ["sony", "boat"]) -> MixerRoutingSupport.SharedHeadphonesAction {
            MixerRoutingSupport.sharedHeadphonesAction(deviceExists: exists, currentUID: current,
                                                       memberUIDs: members, availableUIDs: available,
                                                       candidateUIDs: candidates, previousUID: previous,
                                                       rebuiltFor: rebuiltFor)
        }
        suite.expect(action(available: ["speakers", "sony", "boat"], candidates: ["sony", "boat"]) == .keep,
                     "a share whose headphones are all connected is left alone")
        suite.expect(action(exists: false, current: "speakers", available: ["speakers"], candidates: []) == .keep,
                     "nothing happens while no shared device exists")
        suite.expect(action(current: nil, available: [], candidates: []) == .keep,
                     "an unknown default while CoreAudio settles is not a reason to act")
        suite.expect(action(current: "speakers", available: ["speakers", "sony", "boat"],
                            candidates: ["sony", "boat"]) == .remove,
                     "choosing another output deletes the shared device instead of leaving it listed")
        suite.expect(action(current: "speakers", members: ["sony", "boat"], available: ["speakers"],
                            candidates: []) == .remove,
                     "a device left from a disconnect or earlier launch is deleted once not in use")
        suite.expect(action(available: ["speakers", "sony"], candidates: []) == .fallBack(to: "sony"),
                     "one pair disconnecting moves the sound to the pair still on, not the speakers")
        suite.expect(action(available: ["speakers", "display"], candidates: []) == .fallBack(to: "speakers"),
                     "every pair disconnecting returns the sound to the previous output instead of silence")
        suite.expect(action(available: ["display"], candidates: []) == .fallBack(to: nil),
                     "with nothing known to return to, macOS picks the output")
        suite.expect(action(available: ["speakers", "sony", "boat", "jbl"],
                            candidates: ["sony", "boat", "jbl"]) == .rebuild,
                     "headphones connecting during a share join it")
        suite.expect(action(available: ["speakers", "sony", "boat", "jbl"], candidates: ["sony", "boat", "jbl"],
                            rebuiltFor: ["sony", "boat", "jbl"]) == .keep,
                     "a pair that failed to join is not rebuilt for on every device change")
        suite.expect(action(members: ["sony", "boat", "jbl"], available: ["speakers", "sony", "boat"],
                            candidates: ["sony", "boat"], rebuiltFor: ["sony", "boat", "jbl"]) == .keep,
                     "three pairs dropping to two keep sharing without a rebuild")
        suite.expect(action(members: ["sony", sharedUID], available: ["sony", sharedUID], candidates: [])
                     == .fallBack(to: "sony"),
                     "the shared device is never counted as one of its own live members")

        func auto(_ candidates: [String], enabled: Bool = true, declined: Set<String>? = nil,
                  current: String? = "speakers") -> MixerRoutingSupport.SharedHeadphonesAction {
            MixerRoutingSupport.sharedHeadphonesAction(deviceExists: false, currentUID: current, memberUIDs: [],
                                                       availableUIDs: Set(["speakers"] + candidates),
                                                       candidateUIDs: candidates, previousUID: nil,
                                                       rebuiltFor: nil, autoShare: enabled, declinedFor: declined)
        }
        suite.expect(auto(["sony", "boat"]) == .start,
                     "two connected headphones start sharing by themselves")
        suite.expect(auto(["sony", "boat"], enabled: false) == .keep,
                     "with automatic sharing off, connecting headphones changes nothing")
        suite.expect(auto(["sony"]) == .keep, "one pair of headphones is not shared")
        suite.expect(auto(["sony", "boat"], declined: ["sony", "boat"]) == .keep,
                     "after the user stops or moves away from a share, the same headphones are not reshared")
        suite.expect(auto(["sony", "boat", "jbl"], declined: ["sony", "boat"]) == .start,
                     "another pair connecting is a new situation and shares again")
        suite.expect(auto(["sony", "boat"], current: nil) == .keep,
                     "automatic sharing waits for CoreAudio to report the current output")
        suite.expect(action(available: ["speakers", "sony", "boat"], candidates: ["sony", "boat"]) == .keep
                     && MixerRoutingSupport.sharedHeadphonesAction(
                        deviceExists: true, currentUID: sharedUID, memberUIDs: ["sony", "boat"],
                        availableUIDs: ["sony", "boat"], candidateUIDs: ["sony", "boat"], previousUID: nil,
                        rebuiltFor: ["sony", "boat"], autoShare: true, declinedFor: nil) == .keep,
                     "a running share is not restarted by automatic sharing")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.mixerAutoShareHeadphones] as? Bool == true,
                     "automatic sharing is on until the user turns it off")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.mixerAutoShareHeadphones),
                     "the automatic sharing switch is part of settings backup")
        suite.expect(NotchEvent.sharedHeadphones.preferenceKey == DefaultsKey.notchVolume
                     && NotchEvent.sharedHeadphones.priority > NotchEvent.accessory.priority,
                     "the sharing notice follows the volume notice switch and outranks connect notices")

        let english = MixerSharedHeadphonesStrings.localized(.enUS)
        for language in AppLanguage.allCases {
            let strings = MixerSharedHeadphonesStrings.localized(language)
            LocalizationTests.check(strings, against: english, name: "MixerSharedHeadphonesStrings.\(language)",
                                    suite: suite)
            suite.expect(String(format: strings.playFormat, 3).contains("3"),
                         "\(language) shows how many headphones will share")
        }
    }
}
