// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreAudio
import Foundation

/// Which outputs join the shared headphones device, where stopping returns the
/// sound, and how each step behaves when the HAL refuses it. The steps run
/// against an in-memory HAL; no audio device is created or touched.
enum SharedHeadphonesTests {
    typealias Candidate = MixerRoutingSupport.SharedHeadphonesCandidate

    /// Outputs, shared devices and the default, with switches to make any
    /// step fail the way the real HAL can.
    final class FakeHAL: SharedHeadphonesHAL {
        var connected: Set<String>
        var defaultUID: String?
        var shared: [String: [String]] = [:]
        /// Connected members that never become active in the aggregate.
        var inactive: Set<String> = []
        var failCreate = false
        var failSelect: Set<String> = []
        /// Accepts the request but leaves the default where it was.
        var ignoreSelect: Set<String> = []
        var failDestroy: Set<String> = []
        private(set) var log: [String] = []

        init(connected: Set<String>, defaultUID: String?) {
            self.connected = connected
            self.defaultUID = defaultUID
        }

        func existingSharedDeviceUIDs() -> [String] {
            MixerRoutingSupport.sharedHeadphonesDeviceUIDs.filter { shared[$0] != nil }
        }

        func createSharedDevice(uid: String, members: [String]) -> Bool {
            log.append("create \(uid)")
            guard !failCreate else { return false }
            shared[uid] = members
            return true
        }

        func destroySharedDevice(uid: String) -> Bool {
            log.append("destroy \(uid)")
            guard shared[uid] != nil else { return true }
            guard !failDestroy.contains(uid) else { return false }
            shared[uid] = nil
            // macOS picks an output when the default disappears.
            if defaultUID == uid { defaultUID = connected.sorted().first }
            return true
        }

        func setDefaultOutput(uid: String) -> Bool {
            log.append("select \(uid)")
            guard !failSelect.contains(uid), shared[uid] != nil || connected.contains(uid) else { return false }
            if !ignoreSelect.contains(uid) { defaultUID = uid }
            return true
        }

        func defaultOutputUID() -> String? { defaultUID }
        func memberUIDs(ofShared uid: String) -> [String] { shared[uid] ?? [] }
        func activeMemberUIDs(ofShared uid: String) -> [String] {
            (shared[uid] ?? []).filter { connected.contains($0) && !inactive.contains($0) }
        }

        var selections: [String] { log.filter { $0.hasPrefix("select ") } }
    }

    static func run(_ suite: TestSuite) {
        membership(suite)
        composition(suite)
        decisions(suite)
        rebuildFailures(suite)
        participation(suite)
        restoreFailures(suite)
        shutDown(suite)
        declines(suite)
        preferencesAndStrings(suite)
    }

    // MARK: - Membership

    private static func membership(_ suite: TestSuite) {
        let sony = Candidate(uid: "sony", isHeadphones: true, isBluetooth: true, canBeDefaultOutput: true)
        let buds = Candidate(uid: "buds", isHeadphones: true, isBluetooth: true, canBeDefaultOutput: true)
        let boat = Candidate(uid: "boat", isHeadphones: false, isBluetooth: true, canBeDefaultOutput: true)
        let jblSpeaker = Candidate(uid: "jbl", isHeadphones: false, isBluetooth: true,
                                   identifiesAsSpeaker: true, canBeDefaultOutput: true)
        let wired = Candidate(uid: "jack", isHeadphones: true, isBluetooth: false, canBeDefaultOutput: true)
        let speakers = Candidate(uid: "speakers", isHeadphones: false, isBluetooth: false,
                                 identifiesAsSpeaker: true, canBeDefaultOutput: true)
        let display = Candidate(uid: "display", isHeadphones: false, isBluetooth: false, canBeDefaultOutput: true)
        let perAppOnly = Candidate(uid: "airplay", isHeadphones: true, isBluetooth: true, canBeDefaultOutput: false)
        func members(_ outputs: [Candidate], included: Set<String> = []) -> [String] {
            MixerRoutingSupport.sharedHeadphonesMemberUIDs(outputs, included: included)
        }

        suite.expect(members([speakers, sony, display, buds]) == ["sony", "buds"],
                     "two headphones share while speakers and displays stay out")
        suite.expect(members([sony, speakers, buds, wired]) == ["sony", "buds", "jack"],
                     "wired headphones join too, in the listed order, the first being the clock")
        suite.expect(members([jblSpeaker, sony]).isEmpty && members([sony, jblSpeaker], included: ["jbl"]).isEmpty,
                     "a Bluetooth speaker next to one pair of headphones never forms a share, even if included")
        suite.expect(members([sony, buds, jblSpeaker]) == ["sony", "buds"],
                     "a Bluetooth speaker stays out of a share between two headphones")
        suite.expect(MixerRoutingSupport.sharedHeadphonesUndecidedUIDs([sony, jblSpeaker]).isEmpty,
                     "a known speaker is not even offered as a choice")
        suite.expect(members([sony, boat]).isEmpty
                     && MixerRoutingSupport.sharedHeadphonesUndecidedUIDs([sony, boat]) == ["boat"],
                     "a wireless output of unknown type waits for the user's choice")
        suite.expect(members([sony, boat], included: ["boat"]) == ["sony", "boat"],
                     "a wireless output the user included joins")
        suite.expect(members([buds, boat]).isEmpty, "a single pair of headphones has nothing to share with")
        let sharedA = Candidate(uid: MixerRoutingSupport.sharedHeadphonesDeviceUIDs[0], isHeadphones: true,
                                isBluetooth: false, canBeDefaultOutput: true)
        let sharedB = Candidate(uid: MixerRoutingSupport.sharedHeadphonesDeviceUIDs[1], isHeadphones: true,
                                isBluetooth: false, canBeDefaultOutput: true)
        suite.expect(members([sony, sharedA]).isEmpty && members([sharedA, sharedB, sony, buds]) == ["sony", "buds"],
                     "neither shared device ever counts as one of its own members")
        suite.expect(members([sony, perAppOnly]).isEmpty, "an output that cannot be the system default cannot join")
        suite.expect(members([sony, sony, buds]) == ["sony", "buds"]
                     && members([sony, Candidate(uid: "  ", isHeadphones: true, isBluetooth: true,
                                                 canBeDefaultOutput: true)]).isEmpty,
                     "duplicate and blank device UIDs are not counted twice or at all")

        let speaker = MixerRoutingSupport.outputIdentifiesAsSpeaker
        suite.expect(speaker("JBL Flip 6", [kAudioStreamTerminalTypeSpeaker]),
                     "a Bluetooth stream that reports a speaker terminal is a speaker")
        suite.expect(speaker("MacBook Air Speakers", [0x0301]) && !speaker("USB DAC", [0x0302]),
                     "USB terminal codes passed through by drivers count: 0x301 speaker, 0x302 headphones")
        suite.expect(speaker("Beats Pill", [kAudioStreamTerminalTypeSpeaker]),
                     "a speaker terminal wins over a headphone-like brand name")
        suite.expect(speaker("Bose SoundLink Flex", [kAudioStreamTerminalTypeUnknown]),
                     "a speaker name counts when the terminals say nothing")
        suite.expect(!speaker("WH-1000XM4", [kAudioStreamTerminalTypeHeadphones])
                     && !speaker("Desk Speaker Headset", [kAudioStreamTerminalTypeHeadphones]),
                     "a headphone terminal is never overridden by the name")
    }

    // MARK: - Composition

    private static func composition(_ suite: TestSuite) {
        let uid = MixerRoutingSupport.sharedHeadphonesDeviceUIDs[1]
        let description = MixerRoutingSupport.sharedHeadphonesComposition(uid: uid, members: ["sony", "buds", "jack"])
        let subDevices = description[kAudioAggregateDeviceSubDeviceListKey] as? [[String: Any]] ?? []
        suite.expect(description[kAudioAggregateDeviceIsStackedKey] as? Int == 1,
                     "the composition is stacked, the value Audio MIDI Setup's Multi-Output device uses")
        suite.expect(description[kAudioAggregateDeviceIsPrivateKey] as? Int == 0
                     && description[kAudioAggregateDeviceUIDKey] as? String == uid,
                     "the device is public, so it can be the default, under the UID asked for")
        suite.expect(description[kAudioAggregateDeviceMainSubDeviceKey] as? String == "sony"
                     && subDevices.map { $0[kAudioSubDeviceUIDKey] as? String } == ["sony", "buds", "jack"]
                     && subDevices.map { $0[kAudioSubDeviceDriftCompensationKey] as? Int } == [0, 1, 1],
                     "the first member is the clock and every other member is resampled to it")
        suite.expect(subDevices.allSatisfy { $0[kAudioSubDeviceDriftCompensationQualityKey] as? Int
                                             == Int(kAudioSubDeviceDriftCompensationMediumQuality) },
                     "resampling uses medium quality, so a pair that joins later keeps time without losing sound")
        suite.expect(MixerRoutingSupport.sharedHeadphonesSpareUID(inUse: MixerRoutingSupport.sharedHeadphonesDeviceUIDs[0])
                     == MixerRoutingSupport.sharedHeadphonesDeviceUIDs[1]
                     && MixerRoutingSupport.sharedHeadphonesSpareUID(inUse: MixerRoutingSupport.sharedHeadphonesDeviceUIDs[1])
                     == MixerRoutingSupport.sharedHeadphonesDeviceUIDs[0],
                     "a replacement is always built under the UID that is not playing")
    }

    // MARK: - Pure decisions

    private static func decisions(_ suite: TestSuite) {
        func restore(_ previous: String?, _ available: Set<String>) -> String? {
            MixerRoutingSupport.sharedHeadphonesRestoreUID(previousUID: previous, memberUIDs: ["sony", "buds"],
                                                           availableUIDs: available)
        }
        suite.expect(restore("speakers", ["speakers", "sony", "buds"]) == "speakers",
                     "stopping returns to the output in use before sharing")
        suite.expect(restore("display", ["speakers", "buds"]) == "buds",
                     "a disconnected previous output falls back to headphones still connected")
        suite.expect(restore(MixerRoutingSupport.sharedHeadphonesDeviceUID,
                             [MixerRoutingSupport.sharedHeadphonesDeviceUID]) == nil,
                     "a shared device is never the place the sound returns to")

        let sharedUID = MixerRoutingSupport.sharedHeadphonesDeviceUID
        func action(exists: Bool = true, current: String? = MixerRoutingSupport.sharedHeadphonesDeviceUID,
                    members: [String] = ["sony", "buds"], available: Set<String>,
                    candidates: [String], previous: String? = "speakers",
                    rebuiltFor: [String]? = ["sony", "buds"]) -> MixerRoutingSupport.SharedHeadphonesAction {
            MixerRoutingSupport.sharedHeadphonesAction(deviceExists: exists, currentUID: current,
                                                       memberUIDs: members, availableUIDs: available,
                                                       candidateUIDs: candidates, previousUID: previous,
                                                       rebuiltFor: rebuiltFor)
        }
        suite.expect(action(available: ["speakers", "sony", "buds"], candidates: ["sony", "buds"]) == .keep,
                     "a share whose headphones are all connected is left alone")
        suite.expect(action(current: nil, available: [], candidates: []) == .keep,
                     "an unknown default while CoreAudio settles is not a reason to act")
        suite.expect(action(current: "speakers", available: ["speakers", "sony", "buds"],
                            candidates: ["sony", "buds"]) == .remove,
                     "choosing another output deletes the shared device instead of leaving it listed")
        suite.expect(action(current: MixerRoutingSupport.sharedHeadphonesDeviceUIDs[1],
                            available: ["speakers", "sony", "buds"], candidates: ["sony", "buds"]) == .keep,
                     "a share playing under the second UID is recognized as the share")
        suite.expect(action(available: ["speakers", "sony"], candidates: []) == .fallBack(to: "sony"),
                     "one pair disconnecting moves the sound to the pair still on, not the speakers")
        suite.expect(action(available: ["speakers", "display"], candidates: []) == .fallBack(to: "speakers"),
                     "every pair disconnecting returns the sound to the previous output instead of silence")
        suite.expect(action(available: ["speakers", "sony", "buds", "jack"],
                            candidates: ["sony", "buds", "jack"]) == .rebuild,
                     "headphones connecting during a share join it")
        suite.expect(action(available: ["speakers", "sony", "buds", "jack"], candidates: ["sony", "buds", "jack"],
                            rebuiltFor: ["sony", "buds", "jack"]) == .keep,
                     "a pair that failed to join is not rebuilt for on every device change")
        suite.expect(action(members: ["sony", sharedUID], available: ["sony", sharedUID], candidates: [])
                     == .fallBack(to: "sony"),
                     "the shared device is never counted as one of its own live members")
        suite.expect(MixerRoutingSupport.sharedHeadphonesAction(
                        deviceExists: false, currentUID: "speakers", memberUIDs: [],
                        availableUIDs: ["speakers", "sony", "buds"], candidateUIDs: ["sony", "buds"],
                        previousUID: nil, rebuiltFor: nil, autoShare: false) == .keep,
                     "with automatic sharing off, connecting headphones changes nothing")
    }

    // MARK: - Steps against the HAL

    private static let a = MixerRoutingSupport.sharedHeadphonesDeviceUIDs[0]
    private static let b = MixerRoutingSupport.sharedHeadphonesDeviceUIDs[1]

    private static func snapshot(_ hal: FakeHAL, eligible: [String]) -> SharedHeadphonesSnapshot {
        SharedHeadphonesSnapshot(eligibleUIDs: eligible.filter(hal.connected.contains),
                                 availableUIDs: ["speakers", "display", "sony", "buds", "jack"]
                                    .filter(hal.connected.contains))
    }

    /// Two pairs sharing through the first UID, the speakers before.
    private static func sharing(_ connected: Set<String> = ["speakers", "display", "sony", "buds"])
        -> (FakeHAL, SharedHeadphonesController) {
        let hal = FakeHAL(connected: connected, defaultUID: "speakers")
        let controller = SharedHeadphonesController(hal: hal)
        _ = controller.start(members: ["sony", "buds"])
        _ = controller.confirmParticipation(snapshot(hal, eligible: ["sony", "buds"]))
        return (hal, controller)
    }

    private static func rebuildFailures(_ suite: TestSuite) {
        do {
            let (hal, controller) = sharing()
            suite.expect(hal.defaultUID == a && hal.shared[a] == ["sony", "buds"] && controller.failure == nil,
                         "a share starts as the default output with both headphones")
        }
        do {
            let (hal, controller) = sharing()
            hal.connected.insert("jack")
            hal.failCreate = true
            let outcome = controller.reconcile(snapshot(hal, eligible: ["sony", "buds", "jack"]), autoShare: false)
            suite.expect(outcome == .failed(.couldNotCreate) && hal.defaultUID == a
                         && hal.shared[a] == ["sony", "buds"] && !hal.log.contains("destroy \(a)"),
                         "a third pair whose rebuild cannot be created leaves the two pairs playing")
            hal.failCreate = false
            suite.expect(controller.reconcile(snapshot(hal, eligible: ["sony", "buds", "jack"]), autoShare: false)
                         == .unchanged,
                         "the failed rebuild is not retried on every device change")
        }
        do {
            let (hal, controller) = sharing()
            hal.connected.insert("jack")
            hal.failSelect = [b]
            let outcome = controller.reconcile(snapshot(hal, eligible: ["sony", "buds", "jack"]), autoShare: false)
            suite.expect(outcome == .failed(.couldNotSelect) && hal.defaultUID == a
                         && hal.shared[a] == ["sony", "buds"] && hal.shared[b] == nil,
                         "a rebuild that cannot be selected is removed and the two pairs keep playing")
        }
        do {
            let (hal, controller) = sharing()
            hal.connected.insert("jack")
            hal.ignoreSelect = [b]
            let outcome = controller.reconcile(snapshot(hal, eligible: ["sony", "buds", "jack"]), autoShare: false)
            suite.expect(outcome == .failed(.couldNotSelect) && hal.defaultUID == a && hal.shared[b] == nil,
                         "a selection the HAL accepted but did not apply counts as a failure")
        }
        do {
            let (hal, controller) = sharing()
            hal.connected.insert("jack")
            let outcome = controller.reconcile(snapshot(hal, eligible: ["sony", "buds", "jack"]), autoShare: false)
            let selectB = hal.log.firstIndex(of: "select \(b)") ?? .max
            let destroyA = hal.log.lastIndex(of: "destroy \(a)") ?? -1
            suite.expect(outcome == .started(["sony", "buds", "jack"]) && hal.defaultUID == b
                         && hal.shared[a] == nil && hal.shared[b] == ["sony", "buds", "jack"] && selectB < destroyA,
                         "a successful rebuild is selected before the share it replaces is removed")
        }
        do {
            let hal = FakeHAL(connected: ["speakers", "sony", "buds"], defaultUID: "speakers")
            let controller = SharedHeadphonesController(hal: hal)
            hal.failSelect = [a]
            suite.expect(controller.start(members: ["sony", "buds"]) == .failed(.couldNotSelect)
                         && hal.defaultUID == "speakers" && hal.existingSharedDeviceUIDs().isEmpty,
                         "a first share that cannot be selected leaves the speakers playing and no device behind")
        }
    }

    private static func participation(_ suite: TestSuite) {
        do {
            let hal = FakeHAL(connected: ["speakers", "sony", "buds", "jack"], defaultUID: "speakers")
            hal.inactive = ["jack"]
            let controller = SharedHeadphonesController(hal: hal)
            _ = controller.start(members: ["sony", "buds", "jack"])
            let result = controller.confirmParticipation(snapshot(hal, eligible: ["sony", "buds", "jack"]))
            suite.expect(result?.joined == ["sony", "buds"] && result?.missing == ["jack"]
                         && result?.isSharing == true && hal.defaultUID == a,
                         "a pair that never became active is reported as missing, not as listening")
            hal.connected.remove("buds")
            let outcome = controller.reconcile(snapshot(hal, eligible: ["sony", "jack"]), autoShare: false)
            suite.expect(outcome == .ended && hal.defaultUID == "sony",
                         "later checks count active members, so an inactive pair does not keep a share alive")
        }
        do {
            let hal = FakeHAL(connected: ["speakers", "sony", "buds"], defaultUID: "speakers")
            hal.inactive = ["buds"]
            let controller = SharedHeadphonesController(hal: hal)
            _ = controller.start(members: ["sony", "buds"])
            let result = controller.confirmParticipation(snapshot(hal, eligible: ["sony", "buds"]))
            suite.expect(result?.isSharing == false && hal.defaultUID == "sony"
                         && hal.existingSharedDeviceUIDs().isEmpty && controller.failure == .tooFewJoined,
                         "when only one pair joins, the sound goes to it and the failure is surfaced")
        }
        do {
            let (hal, controller) = sharing()
            suite.expect(controller.confirmParticipation(snapshot(hal, eligible: ["sony", "buds"])) == nil,
                         "a share is confirmed once, not on every check")
        }
    }

    private static func restoreFailures(_ suite: TestSuite) {
        do {
            let (hal, controller) = sharing()
            hal.failSelect = ["speakers"]
            let outcome = controller.stop(snapshot(hal, eligible: ["sony", "buds"]))
            suite.expect(outcome == .failed(.couldNotRestore) && hal.defaultUID == a && hal.shared[a] != nil
                         && controller.previousOutputUID == "speakers",
                         "a Stop whose output cannot be restored keeps the share playing and remembers the way back")
            hal.failSelect = []
            suite.expect(controller.stop(snapshot(hal, eligible: ["sony", "buds"])) == .ended
                         && hal.defaultUID == "speakers" && hal.shared[a] == nil,
                         "the next Stop finishes the job")
        }
        do {
            let (hal, controller) = sharing()
            hal.ignoreSelect = ["speakers"]
            suite.expect(controller.stop(snapshot(hal, eligible: ["sony", "buds"])) == .failed(.couldNotRestore)
                         && hal.shared[a] != nil,
                         "the share is not removed until the fallback is confirmed as the default")
        }
        do {
            let (hal, controller) = sharing()
            hal.failDestroy = [a]
            let outcome = controller.stop(snapshot(hal, eligible: ["sony", "buds"]))
            suite.expect(outcome == .failed(.couldNotRemove) && hal.defaultUID == "speakers"
                         && hal.shared[a] != nil && controller.failure == .couldNotRemove,
                         "a device that would not delete is reported instead of being forgotten")
            hal.failDestroy = []
            _ = controller.reconcile(snapshot(hal, eligible: ["sony", "buds"]), autoShare: false)
            suite.expect(hal.existingSharedDeviceUIDs().isEmpty && hal.defaultUID == "speakers"
                         && controller.failure == nil,
                         "the next device change removes it without touching the output")
        }
        do {
            let (hal, controller) = sharing()
            hal.connected = ["display"]
            hal.failSelect = ["display"]
            let outcome = controller.reconcile(snapshot(hal, eligible: []), autoShare: false)
            suite.expect(outcome == .failed(.couldNotRestore) && hal.shared[a] != nil,
                         "a fallback that cannot be selected after a disconnect keeps the state to retry")
        }
    }

    private static func shutDown(_ suite: TestSuite) {
        do {
            let (hal, controller) = sharing()
            hal.defaultUID = "display" // the user picked the display, then quit at once
            let before = hal.selections.count
            controller.shutDown(snapshot(hal, eligible: ["sony", "buds"]))
            suite.expect(hal.defaultUID == "display" && hal.selections.count == before
                         && hal.existingSharedDeviceUIDs().isEmpty,
                         "quitting after choosing another output removes the share without overriding the choice")
        }
        do {
            let (hal, controller) = sharing()
            controller.shutDown(snapshot(hal, eligible: ["sony", "buds"]))
            suite.expect(hal.defaultUID == "speakers" && hal.existingSharedDeviceUIDs().isEmpty,
                         "quitting while sharing returns the sound to the previous output")
        }
        do {
            let (hal, controller) = sharing()
            hal.failSelect = ["speakers", "sony", "buds", "display"]
            controller.shutDown(snapshot(hal, eligible: ["sony", "buds"]))
            suite.expect(hal.defaultUID == a && hal.shared[a] != nil,
                         "a quit that cannot move the sound leaves the share playing rather than silence")
        }
    }

    private static func declines(_ suite: TestSuite) {
        do {
            let (hal, controller) = sharing()
            _ = controller.stop(snapshot(hal, eligible: ["sony", "buds"]))
            suite.expect(controller.reconcile(snapshot(hal, eligible: ["sony", "buds"]), autoShare: true) == .unchanged
                         && hal.defaultUID == "speakers",
                         "after Stop the same headphones are not shared again automatically")
            hal.connected.remove("buds")
            _ = controller.reconcile(snapshot(hal, eligible: ["sony"]), autoShare: true)
            suite.expect(controller.declinedFor == nil,
                         "the decline is lifted when the connected headphones change, even below two")
            hal.connected.insert("buds")
            let outcome = controller.reconcile(snapshot(hal, eligible: ["sony", "buds"]), autoShare: true)
            suite.expect(outcome == .started(["sony", "buds"]) && hal.defaultUID == a,
                         "unplugging one pair after Stop and plugging it back in shares again")
        }
        do {
            let (hal, controller) = sharing()
            hal.defaultUID = "speakers" // the user moved the sound away
            _ = controller.reconcile(snapshot(hal, eligible: ["sony", "buds"]), autoShare: true)
            suite.expect(hal.existingSharedDeviceUIDs().isEmpty && controller.declinedFor == ["sony", "buds"]
                         && controller.reconcile(snapshot(hal, eligible: ["sony", "buds"]), autoShare: true)
                         == .unchanged,
                         "moving the sound away removes the share and is not undone automatically")
            controller.liftDecline()
            suite.expect(controller.reconcile(snapshot(hal, eligible: ["sony", "buds"]), autoShare: true)
                         == .started(["sony", "buds"]),
                         "turning automatic sharing on again is a fresh request")
        }
        suite.expect(MixerRoutingSupport.sharedHeadphonesDecline(["sony", "buds"], connected: ["sony"]) == nil
                     && MixerRoutingSupport.sharedHeadphonesDecline(["sony", "buds"], connected: ["sony", "buds"])
                     == ["sony", "buds"],
                     "a decline holds only while exactly the same headphones are connected")
        do {
            let hal = FakeHAL(connected: ["speakers", "sony", "buds"], defaultUID: "speakers")
            let controller = SharedHeadphonesController(hal: hal)
            suite.expect(controller.reconcile(snapshot(hal, eligible: ["sony", "buds"]), autoShare: false) == .unchanged
                         && hal.log.isEmpty,
                         "with automatic sharing off, two headphones connecting touch nothing")
        }
    }

    private static func preferencesAndStrings(_ suite: TestSuite) {
        suite.expect(Defaults.registeredDefaults[DefaultsKey.mixerAutoShareHeadphones] as? Bool == false,
                     "automatic sharing stays off until the user turns it on, so an update never reroutes sound")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.mixerAutoShareHeadphones)
                     && SettingsBackupSupport.exportKeys().contains(DefaultsKey.mixerSharedHeadphonesIncludedOutputs),
                     "the automatic sharing switch and the included outputs are part of settings backup")
        suite.expect(NotchEvent.sharedHeadphones.preferenceKey == DefaultsKey.notchVolume
                     && NotchEvent.sharedHeadphones.priority > NotchEvent.accessory.priority,
                     "the sharing notice follows the volume notice switch and outranks connect notices")

        let english = MixerSharedHeadphonesStrings.localized(.enUS)
        for language in AppLanguage.allCases {
            let strings = MixerSharedHeadphonesStrings.localized(language)
            LocalizationTests.check(strings, against: english, name: "MixerSharedHeadphonesStrings.\(language)",
                                    suite: suite)
            suite.expect(String(format: strings.playFormat, 3).contains("3")
                         && String(format: strings.includeFormat, "JBL").contains("JBL")
                         && String(format: strings.missingFormat, "JBL").contains("JBL"),
                         "\(language) fills in the count and device names")
        }
    }
}
