// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import CoreAudio
import Foundation

/// Runs the production subscription and notice selection with real Combine
/// delivery and a controlled audio source, without changing hardware volume.
enum NotchVolumeFeedbackTests {
    struct ProcessInfo {
        static var processInfo = ProcessInfo()
        var systemUptime: TimeInterval = 100
    }

    struct OutputDevice {
        let uid: String
        let name: String
        let isHeadphones: Bool
    }

    final class AppVolumeMixer {
        static var shared = AppVolumeMixer()
        var outputDevices = [
            OutputDevice(uid: "speakers", name: "MacBook Pro Speakers", isHeadphones: false),
            OutputDevice(uid: "headphones", name: "Wireless Headphones", isHeadphones: true)
        ]
        @Published var currentOutputDeviceUID: String? = "speakers"
        @Published var systemOutputVolume: Double? = 0.3
        @Published var systemOutputMuted: Bool? = false
        var outputIsMonitorSpeakers = false
        var currentOutputControlLifetime = UUID()
        var currentOutputKeyGeneration = 0

        func publish(device: String?, volume: Double?, muted: Bool?, identityFirst: Bool = true) {
            if identityFirst { currentOutputDeviceUID = device }
            systemOutputVolume = volume
            systemOutputMuted = muted
            if !identityFirst { currentOutputDeviceUID = device }
        }
    }

    class State {
        var subscriptions = Set<AnyCancellable>()
        var volumeDeviceUID: String?
        var volumeBaseline: Double?
        var muteBaseline: Bool?
        var ownLevelAdjustmentUntil: [NotchEvent: TimeInterval] = [:]
        var lastVolumeRide: TimeInterval = -.infinity
        var expanded = false
        var showsSystemFeedback = true
        var captureControls: Bool?
        var dragPlaceholder = false
        var showingCommandBar = false
        var notice: NotchNotice?
        var presented: [NotchNotice] = []
        @discardableResult
        func show(_ incoming: NotchNotice) -> Bool {
            guard showsSystemFeedback,
                  NotchSupport.shouldReplace(notice?.event, with: incoming.event) else { return false }
            notice = incoming
            presented.append(incoming)
            return true
        }
        var dismissals = 0
        func dismissNotice() {
            notice = nil
            dismissals += 1
        }
    }

    static func run(_ suite: TestSuite) {
        func drain() {
            var delivered = false
            DispatchQueue.main.async { delivered = true }
            let deadline = Date().addingTimeInterval(1)
            while !delivered && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.005))
            }
            suite.expect(delivered, "queued volume publications settle within the test deadline")
        }
        defer { AppVolumeMixer.shared = AppVolumeMixer() }
        let outputs: [(name: String, dataSource: String?, terminals: [UInt32], symbol: String)] = [
            ("MacBook Pro Speakers", nil, [kAudioStreamTerminalTypeSpeaker], "speaker.wave.2.fill"),
            ("Built-in Output", "Headphones", [], "headphones"),
            ("WH-1000XM5", "Headphones", [], "headphones"),
            ("Alex's AirPods", nil, [kAudioStreamTerminalTypeHeadphones], "airpods"),
            ("Alex's AirPods Pro", nil, [kAudioStreamTerminalTypeHeadphones], "airpodspro"),
            ("Alex's AirPods Max", nil, [kAudioStreamTerminalTypeHeadphones], "airpodsmax"),
            ("JBL Flip 6", nil, [kAudioStreamTerminalTypeSpeaker], "speaker.wave.2.fill"),
            ("HUAWEI FreeClip 2", nil, [kAudioStreamTerminalTypeHeadphones], "headphones"),
            ("My renamed audio device", nil, [kAudioStreamTerminalTypeHeadphones], "headphones"),
            ("Soundcore speaker", nil, [kAudioStreamTerminalTypeSpeaker], "speaker.wave.2.fill")
        ]
        for output in outputs {
            let mixer = AppVolumeMixer()
            AppVolumeMixer.shared = mixer
            mixer.outputDevices.append(OutputDevice(
                uid: "selected", name: output.name,
                isHeadphones: MixerRoutingSupport.outputLooksLikeHeadphones(
                    name: output.name, uid: "selected", dataSourceName: output.dataSource,
                    terminalTypes: output.terminals)))
            mixer.currentOutputDeviceUID = "selected"
            let service = Service()
            service.showCurrentVolume()
            suite.expect(service.notice?.symbol == output.symbol,
                         "volume keys identify the active output: \(output.name)")
            service.showVolume(0.6)
            suite.expect(service.notice?.symbol == output.symbol && service.notice?.level == 0.6,
                         "explicit volume feedback identifies the active output: \(output.name)")
            for muted in [false, true] {
                service.showVolume(muted ? 0.6 : 0, muted: muted)
                let silentSymbol = output.symbol == "speaker.wave.2.fill" ? "speaker.slash.fill" : output.symbol
                suite.expect(service.notice?.symbol == silentSymbol && service.notice?.level == 0
                             && service.notice?.detail == "0%",
                             "silent output keeps its device identity and reports zero: \(output.name)")
            }
            mixer.currentOutputDeviceUID = "missing"
            service.showCurrentVolume()
            suite.expect(service.notice?.symbol == "speaker.wave.2.fill",
                         "missing output metadata falls back without using another connected device")
        }
        let monitor = AppVolumeMixer()
        monitor.outputIsMonitorSpeakers = true
        AppVolumeMixer.shared = monitor
        for muted: Bool? in [nil, false, true] {
            monitor.systemOutputMuted = muted
            monitor.systemOutputVolume = muted == true ? 0.6 : 0
            let service = Service()
            service.showCurrentVolume()
            suite.expect(service.notice?.level == 0 && service.notice?.detail == "0%"
                         && service.notice?.symbol == (muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill"),
                         "a monitor's HUD shows a muted speaker only for a confirmed audio mute")
            let spoken = service.notice?.accessibilityText
            let levelOnly = "\(FeatureStrings.notch(L10n.shared.language).volume), 0%"
            if muted == true {
                suite.expect(spoken?.hasSuffix(", 0%") == true && spoken != levelOnly,
                             "the accessible volume HUD announces confirmed mute alongside the level")
            } else {
                suite.expect(spoken == levelOnly, "an unmuted or unknown monitor announces only its reported level")
            }
        }
        let connection = NotchNotice(event: .accessory, title: "Wireless Headphones",
                                     detail: "Connected", symbol: "headphones")
        for identityFirst in [false, true] {
            let mixer = AppVolumeMixer()
            AppVolumeMixer.shared = mixer
            let service = Service()
            service.bindVolumeEvents()
            drain()
            suite.expect(service.presented.isEmpty, "starting volume observation establishes a silent baseline")
            service.notice = connection
            mixer.publish(device: "headphones", volume: 0.75, muted: true, identityFirst: identityFirst)
            drain()
            suite.expect(service.notice == connection && service.presented.isEmpty,
                   "switching output never replaces its connection notice with stored volume or mute")
            mixer.systemOutputVolume = 0.8
            mixer.systemOutputMuted = false
            drain()
            suite.expect(service.notice?.event == .volume && service.notice?.level == 0.8 && service.presented.count == 1,
                   "a real adjustment on the new output appears once with its final mute state")
            suite.expect(service.notice?.symbol == "headphones",
                   "observed volume feedback uses the new output after either publication order")
            service.presented.removeAll()
            service.notice = connection
            mixer.publish(device: "another-output", volume: 0.8, muted: false, identityFirst: identityFirst)
            drain()
            suite.expect(service.notice == connection && service.presented.isEmpty,
                   "an output switch at the same level is also silent")
            mixer.systemOutputMuted = true
            drain()
            suite.expect(service.notice?.event == .volume && service.notice?.level == 0,
                   "the first real mute change after an equal-volume switch is not swallowed")
            suite.expect(service.notice?.symbol == "speaker.slash.fill",
                   "switching away from headphones clears the previous device icon")
            service.presented.removeAll()
            service.notice = connection
            mixer.publish(device: nil, volume: nil, muted: nil)
            mixer.publish(device: "headphones", volume: nil, muted: nil)
            drain()
            mixer.publish(device: "headphones", volume: 0.5, muted: false)
            drain()
            suite.expect(service.notice == connection && service.presented.isEmpty,
                   "disconnecting and receiving a delayed initial reading remain silent")
            mixer.publish(device: "old-output", volume: 0.9, muted: true)
            mixer.publish(device: "latest-output", volume: 0.2, muted: false)
            drain()
            suite.expect(service.notice == connection && service.presented.isEmpty,
                   "queued publications from superseded outputs cannot flash a volume notice")
            mixer.publish(device: nil, volume: nil, muted: nil)
            mixer.publish(device: "latest-output", volume: 0.4, muted: false)
            drain()
            suite.expect(service.notice == connection && service.presented.isEmpty,
                   "a quick reconnect to the same output invalidates its old baseline before queued delivery")
            service.showCurrentVolume()
            suite.expect(service.notice?.event == .volume && service.notice?.level == 0.4,
                   "an explicit volume key still shows feedback even when the level has not changed")
            service.expanded = true
            service.presented.removeAll()
            mixer.systemOutputVolume = 0.6
            drain()
            suite.expect(service.notice?.level == 0.6 && service.presented.count == 1,
                   "volume changes supply header feedback while the island is open on any page")
            service.presented.removeAll()
            // Each step of the island's slider or mute button marks its change.
            service.noteOwnLevelAdjustment(.volume)
            mixer.systemOutputVolume = 0.35
            drain()
            service.noteOwnLevelAdjustment(.volume)
            mixer.systemOutputMuted = true
            drain()
            suite.expect(service.presented.isEmpty,
                   "the island's own level and mute controls leave the open island's top row alone")
            service.showCurrentVolume()
            suite.expect(service.presented.count == 1 && service.notice?.level == 0,
                   "a volume key right after an own adjustment still shows feedback")
            service.presented.removeAll()
            service.ownLevelAdjustmentUntil = [:]
            mixer.systemOutputMuted = false
            drain()
            suite.expect(service.presented.count == 1 && service.notice?.level == 0.35,
                   "a change after the own adjustment's moment shows in the open island's top row again")
            service.presented.removeAll()
            service.expanded = false
            service.noteOwnLevelAdjustment(.volume)
            mixer.systemOutputVolume = 0.5
            drain()
            suite.expect(service.presented.count == 1,
                   "a closed island keeps its volume feedback whatever changed the level")
            service.presented.removeAll()
            service.subscriptions.removeAll()
            mixer.publish(device: "stopped-output", volume: 0.1, muted: false)
            drain()
            suite.expect(service.presented.isEmpty, "stopping observation cancels volume feedback")
        }

        bannerChecks(suite, drain)

        // The command bar writes a level and then reports it, because the
        // observer can have nothing new to show for that write.
        let mixer = AppVolumeMixer()
        AppVolumeMixer.shared = mixer
        let service = Service()
        service.bindVolumeEvents()
        drain()
        mixer.systemOutputVolume = 0.3
        drain()
        suite.expect(service.presented.isEmpty, "rewriting the current level gives the observer nothing to show")
        suite.expect(service.showVolume(0.3) && service.notice?.level == 0.3,
               "a level set outside the island shows even when it matches the current one")
        service.presented.removeAll()
        mixer.publish(device: "headphones", volume: 0.6, muted: false)
        drain()
        suite.expect(service.presented.isEmpty && service.showVolume(0.6) && service.notice?.level == 0.6,
               "a level set outside the island shows when it is a new output's silent first reading")
        service.expanded = true
        suite.expect(service.showVolume(0.2) && service.notice?.level == 0.2,
               "a level set outside the open island supplies its header feedback")
        service.showsSystemFeedback = false
        suite.expect(!service.showVolume(0.9) && service.notice?.level == 0.2,
               "an island that cannot show volume leaves the confirmation to the caller")
        service.subscriptions.removeAll()

        // The island's keyboard light controls mark their own changes the same
        // way, apart from volume's, and still count as shown.
        let lights = Service()
        lights.expanded = true
        lights.noteOwnLevelAdjustment(.keyboardLight)
        let ownKeyboardQuiet = lights.showKeyboardLight(0.5) && lights.presented.isEmpty
        let otherLevelShows = lights.showBrightness(0.4) && lights.presented.last?.event == .brightness
        suite.expect(ownKeyboardQuiet && otherLevelShows,
               "the island's own keyboard light slider leaves the open island's top row alone")
        lights.presented.removeAll()
        lights.notice = nil
        lights.ownLevelAdjustmentUntil = [:]
        let laterShows = lights.showKeyboardLight(0.6) && lights.presented.last?.level == 0.6
        lights.presented.removeAll()
        lights.notice = nil
        lights.expanded = false
        lights.noteOwnLevelAdjustment(.keyboardLight)
        let closedShows = lights.showKeyboardLight(0.7) && lights.presented.last?.level == 0.7
        suite.expect(laterShows && closedShows,
               "a level change after the slider's moment, or on a closed island, shows its reading")

        // An output that adapts its own level, measured from AirPods Pro
        // reacting to the room: a hundredth at a time, a ramp up and back
        // down, steps 0.2 to 0.6 s apart, each ramp closing with a coarser
        // correction about 1.7 s after its last fine step.
        suite.expect(NotchSupport.volumeChangeOrigin(from: 0.43, to: 0.44, sinceRide: .infinity) == .rides,
               "a hundredth of the scale is finer than any volume key can press")
        suite.expect(NotchSupport.volumeChangeOrigin(from: 0.47, to: 0.45, sinceRide: 0.5) == .rides,
               "the coarser correction that closes a ramp belongs to the ramp")
        suite.expect(NotchSupport.volumeChangeOrigin(from: 0.47, to: 0.45, sinceRide: 10) == .announces,
               "the same two hundredths announce themselves when no ramp is under way")
        suite.expect(NotchSupport.volumeChangeOrigin(from: 0.42, to: 0.42 + 1.0 / 16, sinceRide: 0.1) == .announces,
               "a full key step reports however busy the output is")
        suite.expect(NotchSupport.volumeChangeOrigin(from: 0.41, to: 0.47, sinceRide: 0.1) == .announces,
               "a full key step rounded into hundredths by the output still reports")
        suite.expect(NotchSupport.volumeChangeOrigin(from: 0.42, to: 0.42 + 1.0 / 64,
                                                     sinceRide: .infinity) == .announces,
               "the keyboard's fine step reports when the output is still")
        suite.expect(NotchSupport.volumeChangeOrigin(from: 0.005, to: 0, sinceRide: 0.1) == .announces
               && NotchSupport.volumeChangeOrigin(from: 0.995, to: 1, sinceRide: 0.1) == .announces,
               "a level pressed against either end reports however little it moved")
        suite.expect(NotchSupport.volumeChangeOrigin(from: .nan, to: 0.5, sinceRide: 0) == .announces,
               "an unreadable previous level leaves the change to the caller's judgement")

        let adaptive = AppVolumeMixer()
        AppVolumeMixer.shared = adaptive
        let island = Service()
        island.bindVolumeEvents()
        drain()
        // The level the person left it at, which reports as it always did.
        adaptive.systemOutputVolume = 0.43
        drain()
        suite.expect(island.presented.count == 1, "the level a person sets still reports before any ramp")
        island.presented.removeAll()
        island.notice = nil
        // The levels this Mac recorded over one ramp, including the two
        // hundredths that turn it around.
        for level in [0.44, 0.45, 0.46, 0.47, 0.45, 0.44, 0.43, 0.42] {
            adaptive.systemOutputVolume = level
            drain()
        }
        suite.expect(island.presented.isEmpty && island.notice == nil,
               "a ramp the output drives itself never raises the volume indicator")
        adaptive.systemOutputMuted = true
        drain()
        suite.expect(island.presented.count == 1 && island.notice?.level == 0,
               "muting during such a ramp still reports")
        island.presented.removeAll()
        adaptive.systemOutputMuted = false
        drain()
        adaptive.systemOutputVolume = 0.42 + 1.0 / 16
        drain()
        suite.expect(island.presented.count == 2 && island.notice?.level == 0.42 + 1.0 / 16,
               "a key press after the ramp reports from the level the ramp left behind")
        island.subscriptions.removeAll()

        // A press handed to macOS is answered by macOS's own HUD, so the
        // island stays out of every level that press moves.
        func handedToMacOS(volume: Double = 0.43, muted: Bool? = false) -> (AppVolumeMixer, Service) {
            let output = AppVolumeMixer()
            output.systemOutputVolume = volume
            output.systemOutputMuted = muted
            AppVolumeMixer.shared = output
            let island = Service()
            island.bindVolumeEvents()
            drain()
            return (output, island)
        }
        let step = 1.0 / 16
        var (usb, native) = handedToMacOS()
        usb.systemOutputVolume = 0.44
        native.noteNativeVolumeKey(.volumeUp)
        drain()
        suite.expect(native.presented.isEmpty, "a fine reading queued before a native press stays quiet")
        ProcessInfo.processInfo.systemUptime += 0.2
        usb.systemOutputVolume = 0.45
        drain()
        usb.systemOutputVolume = 0.45
        usb.systemOutputVolume = 0.47
        drain()
        suite.expect(native.presented.isEmpty,
                     "a delayed one-percent key step is left to macOS's own HUD, and the adaptive ramp stays quiet")
        ProcessInfo.processInfo.systemUptime += 5
        usb.systemOutputVolume = 0.47 + step
        drain()
        suite.expect(native.presented.map(\.level) == [0.47 + step],
                     "a level changed by something other than that press still reports once its window has passed")
        native.subscriptions.removeAll()

        (usb, native) = handedToMacOS()
        native.noteNativeVolumeKey(.volumeUp)
        native.noteNativeVolumeKey(.volumeUp)
        usb.systemOutputVolume = 0.43 + step
        drain()
        usb.systemOutputVolume = 0.43 + 2 * step
        drain()
        suite.expect(native.presented.isEmpty,
                     "a held key whose readings arrive after its repeats is left to macOS's own HUD")
        usb.systemOutputVolume = 0.43 + 3 * step
        native.noteNativeVolumeKey(.volumeUp)
        drain()
        suite.expect(native.presented.isEmpty,
                     "a reading still queued when the next repeat arrives belongs to the same held key")
        native.noteNativeVolumeKey(.volumeDown)
        usb.systemOutputVolume = 0.43 + 4 * step
        drain()
        usb.systemOutputVolume = 0.43 + 3 * step
        drain()
        suite.expect(native.presented.isEmpty,
                     "a quick press the other way, read back after the one before it, is still macOS's to show")
        ProcessInfo.processInfo.systemUptime += 0.9
        native.noteNativeVolumeKey(.volumeDown)
        ProcessInfo.processInfo.systemUptime += 0.9
        usb.systemOutputVolume = 0.43 + 2 * step
        drain()
        suite.expect(native.presented.isEmpty, "each repeat of a held key renews the time its readings may take")
        native.subscriptions.removeAll()

        (usb, native) = handedToMacOS(volume: 0.5, muted: true)
        native.noteNativeVolumeKey(.volumeUp)
        usb.systemOutputVolume = 0.5 + step
        drain()
        usb.systemOutputMuted = false
        drain()
        suite.expect(native.presented.isEmpty,
                     "a press that raises a muted output stays quiet when its level and its mute switch arrive apart")
        native.noteNativeVolumeKey(.mute)
        usb.systemOutputMuted = true
        drain()
        suite.expect(native.presented.isEmpty, "a native mute is left to macOS's own HUD")
        native.subscriptions.removeAll()

        // The window belongs to that press on that output, and to nothing else.
        (usb, native) = handedToMacOS()
        native.noteNativeVolumeKey(.volumeUp)
        usb.currentOutputKeyGeneration += 1
        usb.systemOutputVolume = 0.43 + step
        drain()
        suite.expect(native.presented.map(\.level) == [0.43 + step],
                     "a slider write that supersedes the key reports its own level")
        native.presented.removeAll()
        native.noteNativeVolumeKey(.volumeUp)
        usb.currentOutputControlLifetime = UUID()
        usb.systemOutputVolume = 0.43 + 2 * step
        drain()
        suite.expect(native.presented.map(\.level) == [0.43 + 2 * step],
                     "a reconnected output's level is not the earlier key's")
        native.presented.removeAll()
        native.noteNativeVolumeKey(.play)
        usb.systemOutputVolume = 0.43 + 3 * step
        drain()
        suite.expect(native.presented.map(\.level) == [0.43 + 3 * step], "the play key accounts for no level")
        native.presented.removeAll()
        native.noteNativeVolumeKey(.volumeUp)
        native.noteOwnLevelAdjustment(.volume)
        usb.systemOutputVolume = 0.43 + 4 * step
        drain()
        suite.expect(native.presented.map(\.level) == [0.43 + 4 * step],
                     "a level the app's own slider sets is not the earlier key's")
        native.presented.removeAll()
        native.noteNativeVolumeKey(.volumeUp)
        usb.publish(device: "headphones", volume: nil, muted: nil)
        drain()
        native.noteNativeVolumeKey(.volumeUp)
        usb.publish(device: "headphones", volume: 0.31, muted: false)
        drain()
        suite.expect(native.presented.isEmpty, "a new device's delayed first reading stays a silent baseline")
        usb.systemOutputVolume = 0.31 + step
        drain()
        suite.expect(native.presented.map(\.level) == [0.31 + step],
                     "a key pressed on the previous output hides nothing on the new one")
        native.subscriptions.removeAll()

        // The island's own answer to a key always stays, and a level it was
        // already showing leaves once macOS has moved it.
        (usb, native) = handedToMacOS()
        native.noteNativeVolumeKey(.volumeUp)
        usb.systemOutputMuted = true
        native.showCurrentVolume()
        drain()
        suite.expect(native.notice?.level == 0 && native.dismissals == 0,
                     "a key the island handles itself keeps the level it shows, a native press just before it or not")
        native.subscriptions.removeAll()

        (usb, native) = handedToMacOS()
        usb.systemOutputVolume = 0.43 + step
        drain()
        native.presented.removeAll()
        native.noteNativeVolumeKey(.volumeUp)
        usb.systemOutputVolume = 0.43 + step
        drain()
        suite.expect(native.notice?.level == 0.43 + step && native.dismissals == 0,
                     "a level on show stays until the press has moved it")
        usb.systemOutputVolume = 0.43 + 2 * step
        drain()
        suite.expect(native.notice == nil && native.dismissals == 1 && native.presented.isEmpty,
                     "a level the island was showing leaves when a press handed to macOS moves it")
        native.showBrightness(0.4)
        native.noteNativeVolumeKey(.volumeUp)
        usb.systemOutputVolume = 0.43 + 3 * step
        drain()
        suite.expect(native.notice?.event == .brightness && native.dismissals == 1,
                     "another reading on show is not the volume key's to take down")
        native.subscriptions.removeAll()
    }

    /// macOS raises its own volume banner for a level set outside the keys,
    /// such as an AirPods swipe. The banner may leave only while the island
    /// shows that level itself, so no change is left without feedback.
    private static func bannerChecks(_ suite: TestSuite, _ drain: () -> Void) {
        let mixer = AppVolumeMixer()
        AppVolumeMixer.shared = mixer
        let service = Service()
        service.bindVolumeEvents()
        drain()
        suite.expect(!service.showsVolumeNotice, "with no change shown, macOS keeps its volume banner")
        mixer.systemOutputVolume = 0.3 + 8.0 / 127
        drain()
        suite.expect(service.showsVolumeNotice && !service.coversVolumeNotice,
                     "an AirPods-sized step shows in the island, so its banner can leave")
        service.showsSystemFeedback = false
        suite.expect(!service.showsVolumeNotice && service.coversVolumeNotice,
                     "an island hidden mid-notice gives the banner back")
        service.showsSystemFeedback = true
        service.captureControls = true
        suite.expect(!service.showsVolumeNotice && service.coversVolumeNotice,
                     "capture controls drawn over the notice give the banner back")
        service.captureControls = nil
        service.dragPlaceholder = true
        suite.expect(!service.showsVolumeNotice && service.coversVolumeNotice,
                     "a file drop hint drawn over the notice gives the banner back")
        service.dragPlaceholder = false
        service.showingCommandBar = true
        suite.expect(!service.showsVolumeNotice && service.coversVolumeNotice,
                     "the Command Bar drawn over the notice gives the banner back")
        service.showingCommandBar = false
        let volumeNotice = service.notice
        service.notice = NotchNotice(event: .accessory, title: "Wireless Headphones", detail: "Connected", symbol: "headphones")
        suite.expect(!service.showsVolumeNotice && service.coversVolumeNotice,
                     "another notice taking the volume notice's place gives the banner back")
        service.notice = volumeNotice
        service.notice = nil
        // The menu bar is fading the banner out by the time the notice ends,
        // so bringing it back then would only flash it again.
        suite.expect(!service.showsVolumeNotice && !service.coversVolumeNotice,
                     "a volume notice that simply ends leaves its banner to expire")
        // Opening capture controls clears the notice in the same step.
        service.captureControls = true
        suite.expect(service.coversVolumeNotice, "capture controls that clear the notice still give the banner back")
        service.captureControls = nil
        service.showsSystemFeedback = false
        suite.expect(service.coversVolumeNotice, "an island hidden after its notice cleared gives the banner back")
        service.showsSystemFeedback = true
        mixer.systemOutputVolume = (mixer.systemOutputVolume ?? 0) + 0.01
        drain()
        suite.expect(!service.showsVolumeNotice, "a change the island rides quietly keeps macOS' banner")
        service.showsSystemFeedback = false
        mixer.systemOutputVolume = 0.6
        drain()
        suite.expect(!service.showsVolumeNotice, "a hidden island keeps macOS' banner")
        service.showsSystemFeedback = true
        mixer.publish(device: "speakers", volume: nil, muted: nil)
        drain()
        mixer.systemOutputMuted = true
        drain()
        suite.expect(service.notice == nil && !service.showsVolumeNotice,
                     "an output without a readable level or mute keeps macOS' banner")
        mixer.publish(device: "speakers", volume: 0.95, muted: false)
        drain()
        mixer.systemOutputVolume = 1
        drain()
        mixer.systemOutputVolume = 1
        drain()
        // A swipe past the top changes nothing. The island is still showing
        // that level, so the banner for it may leave until the notice does.
        suite.expect(service.showsVolumeNotice && service.notice?.level == 1,
                     "a swipe past the top leaves the banner only while the island shows the top level")
        service.subscriptions.removeAll()
    }
}
