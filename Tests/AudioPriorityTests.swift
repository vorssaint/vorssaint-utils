// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreAudio
import Foundation

enum AudioPriorityTests {
    static func run(_ suite: TestSuite) {
        let available: Set<String> = ["speakers", "display"]
        suite.expect(MixerRoutingSupport.firstAvailablePriorityDeviceUID(
            orderedUIDs: ["offline", "display", "speakers"],
            availableUIDs: available) == "display",
            "priority falls through unavailable devices in the saved order")
        suite.expect(MixerRoutingSupport.firstAvailablePriorityDeviceUID(
            orderedUIDs: ["offline"], availableUIDs: available) == nil,
            "priority leaves the current system choice alone when no listed device is present")
        let tiers: [String: MixerRoutingSupport.PriorityTier] = [
            "speakers": .builtIn, "mic": .builtIn, "loopback": .virtual, "group": .virtual,
        ]
        let tier: (String) -> MixerRoutingSupport.PriorityTier = { tiers[$0] ?? .hardware }
        suite.expect(MixerRoutingSupport.initialPriorityList(
            availableUIDs: ["loopback", "display", "speakers", "dac"],
            currentUID: "dac", tier: tier) == ["dac", "speakers", "display", "loopback"],
            "a new list starts with the current device, then built-in, other hardware and virtual devices")
        suite.expect(MixerRoutingSupport.initialPriorityList(
            availableUIDs: ["speakers", "loopback"], currentUID: "loopback", tier: tier)
            == ["loopback", "speakers"],
            "a virtual device in use still leads a new list, so installing changes nothing")
        suite.expect(MixerRoutingSupport.placingNewPriorityDevice(
            "headphones", in: ["speakers", "display"], isCurrent: true, tier: tier)
            == ["headphones", "speakers", "display"],
            "a newly seen device macOS switched to goes first instead of being taken back")
        suite.expect(MixerRoutingSupport.placingNewPriorityDevice(
            "display", in: ["speakers", "loopback"], isCurrent: false, tier: tier)
            == ["speakers", "display", "loopback"],
            "a newly seen device macOS did not pick joins below the ranked hardware and above virtual devices")
        suite.expect(MixerRoutingSupport.placingNewPriorityDevice(
            "group", in: ["loopback", "speakers"], isCurrent: false, tier: tier)
            == ["loopback", "speakers", "group"],
            "a newly seen virtual or aggregate device goes last")
        suite.expect(MixerRoutingSupport.placingNewPriorityDevice(
            "speakers", in: ["offline", "speakers"], isCurrent: true, tier: tier)
            == ["offline", "speakers"],
            "a device the list already ranks keeps its place")
        let imac = "Jimmy's iMac"
        let receiver = "E8C4B808-3A80-4A04-A1C2-61F7A8526DF9"
        let older = "\(receiver)-1-Audio"
        let previous = "\(receiver)-15-Audio"
        let current = "\(receiver)-123-Audio"
        let other = "9620E146-7914-4CA3-876D-B0199343C994-1-Audio"
        let ranked = [older, "speakers", previous, other]
        let names = [older: imac, previous: imac, other: imac]
        typealias Output = (uid: String, name: String, isAirPlay: Bool)
        func rebound(_ list: [String], _ devices: [Output]) -> [String] {
            MixerRoutingSupport.rebindingAirPlayOutputs(list, connected: devices, storedNames: names)
        }
        let live: Output = (current, imac, true)
        suite.expect(rebound(ranked, [live]) == [current, "speakers", other],
                     "a reconnected AirPlay receiver reclaims its highest rank while a namesake keeps its place")
        suite.expect(rebound(ranked + [current], [live]) == [current, "speakers", other],
                     "a live session already ranked lower moves to the oldest slot without duplication")
        suite.expect(rebound(ranked, []) == ranked,
                     "an empty device list at startup never prunes offline entries")
        suite.expect(rebound(ranked, [(current, imac, false)]) == ranked,
                     "even a matching name and session-like UID cannot merge a non-AirPlay output")
        suite.expect(rebound(ranked, [(current, "Other receiver", true)]) == ranked,
                     "a mismatched receiver name leaves its saved priority alone")
        suite.expect(rebound(ranked, [live, (previous, imac, true)]) == ranked,
                     "two sessions still connected at once are ambiguous and keep their positions")
        let usb = ["usb-a", "speakers", "usb-b"]
        suite.expect(rebound(usb, [("usb-b", "USB Audio", false)]) == usb,
                     "one of two same-named interfaces unplugging cannot reorder the other")
        for unknown in ["airplay-204-Audio", "\(receiver)--Audio", "\(receiver)-word-Audio",
                        "\(receiver)-1-Audio-more"] {
            suite.expect(rebound(ranked, [(unknown, imac, true)]) == ranked,
                         "unknown session format leaves manual ordering intact: \(unknown)")
        }
        suite.expect(MixerRoutingSupport.PriorityTier(transportType: kAudioDeviceTransportTypeBuiltIn) == .builtIn
                && MixerRoutingSupport.PriorityTier(transportType: kAudioDeviceTransportTypeVirtual) == .virtual
                && MixerRoutingSupport.PriorityTier(transportType: kAudioDeviceTransportTypeAggregate) == .virtual
                && MixerRoutingSupport.PriorityTier(transportType: kAudioDeviceTransportTypeAutoAggregate) == .virtual
                && MixerRoutingSupport.PriorityTier(transportType: kAudioDeviceTransportTypeBluetooth) == .hardware
                && MixerRoutingSupport.PriorityTier(transportType: 0) == .hardware,
            "the tier comes from the device's transport type, with unknown ones treated as hardware")
        suite.expect(!MixerRoutingSupport.deviceAvailabilityChanged(
            previousUIDs: nil, currentUIDs: available),
            "the initial device snapshot establishes a baseline")
        suite.expect(!MixerRoutingSupport.deviceAvailabilityChanged(
            previousUIDs: available, currentUIDs: ["display", "speakers"]),
            "changing only the default device does not count as a connection event")
        suite.expect(MixerRoutingSupport.deviceAvailabilityChanged(
            previousUIDs: available, currentUIDs: ["speakers"]),
            "disconnecting a device re-evaluates priority")
        suite.expect(MixerRoutingSupport.deviceAvailabilityChanged(
            previousUIDs: available, currentUIDs: ["speakers", "display", "headphones"]),
            "connecting a device re-evaluates priority")
        suite.expect(MixerRoutingSupport.shouldSwitchToDevice(
            targetUID: "display", currentUID: "speakers")
            && !MixerRoutingSupport.shouldSwitchToDevice(
                targetUID: "display", currentUID: "display"),
            "priority writes only when its target differs from the current device")

        let input = MixerRoutingSupport.resolveInputDevice(
            preferredUID: "preferred",
            availableUIDs: ["preferred", "priority"],
            currentUID: "priority",
            priorityIsActive: true)
        suite.expect(input == MixerInputRouteResolution(
            effectiveUID: "priority", selectedUnavailable: false,
            shouldApplyPreferred: false),
            "microphone priority leaves the dormant preferred microphone unapplied")
        let prioritySelection = MixerRoutingSupport.selectedInputDeviceUID(
            preferredUID: "preferred", currentUID: "priority", priorityIsActive: true)
        suite.expect(prioritySelection == "priority"
            && MixerRoutingSupport.selectedInputDeviceUID(
                preferredUID: "preferred", currentUID: "priority", priorityIsActive: false) == "preferred",
            "every microphone menu follows the current input while priority owns selection")

        let priorityOnlyInput = MixerRoutingSupport.resolveInputDevice(
            preferredUID: "preferred",
            availableUIDs: ["preferred", "current"],
            currentUID: "current",
            preferredInputIsActive: false)
        suite.expect(priorityOnlyInput == MixerInputRouteResolution(
            effectiveUID: "current", selectedUnavailable: false,
            shouldApplyPreferred: false),
            "an uninstalled volume mixer cannot apply its saved preferred microphone")

        suite.expect(AppFeature.audioPriority.group == .sound
            && AppFeature.audioPriority.permissions.isEmpty
            && AppFeature.audioPriority.enabledKeys == [
                DefaultsKey.audioPriorityOutputEnabled, DefaultsKey.audioPriorityInputEnabled],
            "audio priority is an independent Sound feature with no additional permissions")
        suite.expect((AppFeature.availabilityDefaults[AppFeature.audioPriority.availabilityKey] as? Bool) == false
            && (Defaults.registeredDefaults[DefaultsKey.audioPriorityOutputEnabled] as? Bool) == true
            && (Defaults.registeredDefaults[DefaultsKey.audioPriorityInputEnabled] as? Bool) == true,
            "the feature ships uninstalled but both directions are ready on first install")
        let storedKeys: Set<String> = [
            DefaultsKey.audioPriorityOutputUIDs,
            DefaultsKey.audioPriorityInputUIDs,
            DefaultsKey.audioPriorityDeviceNames,
            DefaultsKey.audioPriorityOutputStrict,
            DefaultsKey.audioPriorityInputStrict,
        ]
        suite.expect(storedKeys.isDisjoint(with: SettingsBackupSupport.unregisteredPreferenceKeys)
            && SettingsBackupSupport.exportKeys().isSuperset(of: storedKeys),
            "registered priority preferences travel in settings backups once")
        suite.expect(Defaults.sanitizedAudioPriorityUIDs(["a", "b", "a", "\n"]) == ["a", "b"],
            "saved lists keep valid devices once and preserve their order")
        joinWindow(suite)
        keepEnforcing(suite)
    }

    /// Issue #2985: with keep enforcing on, the order holds through any change
    /// of the default, not only through connects and disconnects.
    private static func keepEnforcing(_ suite: TestSuite) {
        suite.expect((Defaults.registeredDefaults[DefaultsKey.audioPriorityOutputStrict] as? Bool) == false
            && (Defaults.registeredDefaults[DefaultsKey.audioPriorityInputStrict] as? Bool) == false,
            "keep enforcing is opt-in, so a choice made anywhere still stays by default")
        suite.expect(MixerRoutingSupport.strictPriorityShouldReapply(
            currentUID: "airpods", listChoiceUID: "lark", currentIsUnplaced: false),
            "keep enforcing takes the default back from any device that is not the list's choice")
        suite.expect(!MixerRoutingSupport.strictPriorityShouldReapply(
            currentUID: "lark", listChoiceUID: "lark", currentIsUnplaced: false),
            "landing on the list's choice, including priority's own write, needs nothing")
        suite.expect(!MixerRoutingSupport.strictPriorityShouldReapply(
            currentUID: "airpods", listChoiceUID: nil, currentIsUnplaced: false),
            "with no ranked device connected the current device stays")
        suite.expect(!MixerRoutingSupport.strictPriorityShouldReapply(
            currentUID: "headphones", listChoiceUID: "lark", currentIsUnplaced: true),
            "a device the list has not placed yet keeps macOS's pick until it has its place")
        suite.expect(MixerRoutingSupport.strictPriorityShouldReapply(
            currentUID: nil, listChoiceUID: "lark", currentIsUnplaced: false),
            "no current device is answered with the list's choice")
        suite.expect(MixerRoutingSupport.promotingPriorityDevice("airpods", in: ["lark", "airpods", "builtin"])
                == ["airpods", "lark", "builtin"]
            && MixerRoutingSupport.promotingPriorityDevice("usb", in: ["lark"]) == ["usb", "lark"],
            "a pick made in Vorssaint becomes the first device and keeps the rest in order")

        typealias Budget = MixerRoutingSupport.PriorityEnforcementBudget
        var budget = Budget()
        let allowed = (0..<Budget.limit).allSatisfy { budget.spend(at: 100 + Double($0)) }
        suite.expect(allowed && !budget.spend(at: 100 + Double(Budget.limit)),
            "keep enforcing backs off after repeated take-backs, so it cannot fight another app forever")
        suite.expect(budget.spend(at: 100 + Budget.period),
            "keep enforcing resumes once the earlier take-backs age out")
    }

    /// Issue #2985: reconnecting AirPods while a higher-ranked microphone stays
    /// connected left the AirPods in use, because macOS switches to them only
    /// after priority has already applied the list.
    private static func joinWindow(_ suite: TestSuite) {
        typealias Window = MixerRoutingSupport.PriorityJoinWindow
        let ranked = ["lark", "airpods", "builtin"]
        let duration: TimeInterval = 10
        func claim(_ window: inout Window, _ uid: String?, at now: TimeInterval,
                   ranked: [String] = ranked, choice: String? = "lark") -> Window.Claim {
            window.claimSwitch(to: uid, rankedUIDs: ranked, listChoiceUID: choice,
                               at: now, duration: duration)
        }

        var window = Window()
        window.open(joinedUIDs: ["airpods"], at: 100)
        suite.expect(claim(&window, "airpods", at: 102) == .reapply,
            "macOS switching to a ranked device a moment after it reconnects re-applies the list")
        suite.expect(claim(&window, "airpods", at: 103) == .none,
            "each reconnected device is taken back at most once, so priority cannot fight macOS")

        window = Window()
        window.open(joinedUIDs: ["airpods"], at: 100)
        suite.expect(claim(&window, "builtin", at: 102) == .none,
            "switching to a device that did not just connect stays a manual choice")
        suite.expect(claim(&window, "airpods", at: 103) == .reapply,
            "a manual choice of another device does not use up the reconnected device's claim")

        window = Window()
        window.open(joinedUIDs: ["airpods"], at: 100)
        suite.expect(claim(&window, "airpods", at: 100 + duration + 0.1) == .late
                && claim(&window, "airpods", at: 100 + duration + 0.2) == .none,
            "a switch to the reconnected device after the window stays, and is reported once")

        window = Window()
        window.open(joinedUIDs: ["airpods"], at: 100)
        suite.expect(claim(&window, "airpods", at: 101, choice: "airpods") == .none,
            "landing on the device the list picks, including priority's own write, needs nothing")

        window = Window()
        window.open(joinedUIDs: ["headphones"], at: 100)
        suite.expect(claim(&window, "headphones", at: 101) == .none,
            "a device the list has never ranked is left where macOS put it")
        window = Window()
        window.open(joinedUIDs: ["airpods"], newlySeenUIDs: ["airpods"], at: 100)
        suite.expect(claim(&window, "airpods", at: 104) == .none,
            "a device seen for the first time keeps macOS's choice even once it has its place")

        window = Window()
        window.open(joinedUIDs: ["airpods"], at: 100)
        window.close()
        suite.expect(claim(&window, "airpods", at: 101) == .none,
            "picking the reconnected device in Vorssaint keeps it, without a flip back")

        window = Window()
        window.open(joinedUIDs: ["airpods-output"], at: 100)
        window.open(joinedUIDs: ["airpods"], at: 108)
        suite.expect(claim(&window, "airpods-output", at: 110, ranked: ranked + ["airpods-output"]) == .reapply
                && claim(&window, "airpods", at: 110) == .reapply,
            "a device that appears in stages keeps the window open from its latest arrival")
        suite.expect(claim(&window, nil, at: 110) == .none,
            "no current device claims nothing")
        suite.expect(MixerRoutingSupport.joinedDeviceUIDs(previousUIDs: ["lark", "builtin"],
                                                          currentUIDs: ["lark", "builtin", "airpods"])
                == ["airpods"]
            && MixerRoutingSupport.joinedDeviceUIDs(previousUIDs: nil, currentUIDs: ["lark"]).isEmpty,
            "only devices entering an established inventory count as joining")
    }
}
