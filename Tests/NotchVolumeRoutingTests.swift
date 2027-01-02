// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreAudio
import CoreGraphics
import Foundation

private typealias ProductionNotchSupport = NotchSupport

enum NotchVolumeRoutingTests {
    typealias DispatchQueue = MixerOutputAdjustmentContract.DispatchQueue
    enum AppVolumeMixer {
        typealias OutputKeyResult = MixerOutputAdjustmentContract.Mixer.OutputKeyResult
        static var shared = MixerOutputAdjustmentContract.Mixer()
    }
    enum UserDefaults {
        static let standard = UserDefaults.self
        static var precise = false
        static func bool(forKey key: String) -> Bool {
            if key == DefaultsKey.preciseVolumeRollerEnabled { return precise }
            return DisplaySpeakerVolumeTests.UserDefaults.bool(forKey: key)
        }
    }
    enum AppFeature {
        case mixer
        static var mixerAvailable = true
        var isAvailable: Bool { Self.mixerAvailable }
    }
    enum NotchSupport {
        enum Module { case volume }
        static func routes(_ module: Module) -> Bool { true }
        static func volumeLevel(current: Double, direction: Int, fine: Bool) -> Double {
            ProductionNotchSupport.volumeLevel(current: current, direction: direction, fine: fine)
        }
    }
    final class NotchService {
        static let shared = NotchService()
        let acceptsSystemFeedback = true
        var showsSystemFeedback = true
        var shownLevels: [Double] = []
        var nativeKeys: [PreciseVolumeMediaKey] = []
        func noteNativeVolumeKey(_ key: PreciseVolumeMediaKey) { nativeKeys.append(key) }
        @discardableResult func showCurrentVolume() -> Bool {
            let mixer = AppVolumeMixer.shared
            if let level = mixer.systemOutputVolume {
                shownLevels.append(mixer.systemOutputMuted == true ? 0 : level)
                return true
            }
            return false
        }
    }
    struct NSEvent {
        struct Subtype { let rawValue = 8 }
        let subtype = Subtype()
        let data1: Int
    }
    typealias BrightnessService = DisplaySpeakerVolumeTests.Service
    final class CGEvent {
        var flags: CGEventFlags = []
        var marker: Int64?
        var posts = 0
        func copy() -> CGEvent? { self }
        func setIntegerValueField(_ field: CGEventField, value: Int64) { marker = value }
        func post(tap: CGEventTapLocation) { posts += 1 }
    }
    class State {
        var monitorVolumeKeysHeld: [BrightnessSupport.VolumeKeyAction: BrightnessSupport.SpeakerTarget] = [:]
        static func showMonitorFeedback() { NotchService.shared.showCurrentVolume() }
        var notchKeyGate = NotchVolumeKeyGate()
        var gate = PreciseVolumeRollerGate()
        var keyOwnership = PreciseVolumeKeyOwnership()
        var nativeOutputKeysHeld: [Int32: NativeVolumeKeyPress] = [:]
        var drainingNativeKeys = false
        var drainRenewals = 0
        func renewNativeKeyDrain() { drainRenewals += 1 }
        var pendingNotchKeys = 0
        var feedbackStep = 0
        var feedback: (key: Int32, step: Int, monitorTarget: BrightnessSupport.SpeakerTarget?,
                       applied: Bool, released: Bool)?
        static let volumeFeedback = DisplaySpeakerVolumeTests.PreciseVolumeRollerService.volumeFeedback
        static var forwardedReleases: [Int32] = []
        static var forwardedReleaseFlags: [CGEventFlags] = []
        static func postForwardedRelease(_ code: Int32, flags: CGEventFlags) {
            forwardedReleases.append(code)
            forwardedReleaseFlags.append(flags)
        }
        static var fineSteps: [Int32] = []
        static var fineStepFlags: CGEventFlags = []
        @discardableResult
        static func postFineStep(_ code: Int32, preserving flags: CGEventFlags = []) -> Bool {
            fineSteps.append(code)
            fineStepFlags = flags
            return true
        }
    }

    static func run(_ suite: TestSuite) {
        typealias Hardware = MixerOutputAdjustmentContract.Hardware
        func reset() -> Service {
            DispatchQueue.main = MixerOutputAdjustmentContract.Queue()
            Hardware.reset()
            BrightnessService.shared.clickDeviceUIDs = []
            UserDefaults.precise = false
            Hardware.volume = 0.5
            AppVolumeMixer.shared = MixerOutputAdjustmentContract.Mixer()
            AppVolumeMixer.shared.selectOutput(1, volume: 0.5, muted: false)
            Service.forwardedReleases = []
            Service.forwardedReleaseFlags = []
            Service.fineSteps = []
            NotchService.shared.shownLevels = []
            NotchService.shared.showsSystemFeedback = true
            NotchService.shared.nativeKeys = []
            return Service()
        }
        func drain() {
            let mixer = AppVolumeMixer.shared
            while !DispatchQueue.main.jobs.isEmpty || !mixer.halQueue.jobs.isEmpty {
                if !DispatchQueue.main.jobs.isEmpty { DispatchQueue.main.runOne() }
                if !mixer.halQueue.jobs.isEmpty { mixer.halQueue.runOne() }
            }
        }
        func press(_ key: PreciseVolumeMediaKey, service: Service, event: CGEvent) -> Bool {
            service.routeNotchVolume(NSEvent(data1: Int(key.rawValue) << 16 | 0x0a00), event: event)
        }

        var service = reset()
        let tap = [0x0a00, 0x0b00]
        let fullPress = [0x0a00, 0x0a01, 0x0b00]
        let fineFlags: CGEventFlags = [.maskAlternate, .maskShift]
        func route(_ key: PreciseVolumeMediaKey, states: [Int], flags: CGEventFlags = [])
            -> (consumed: [Bool], events: [CGEvent]) {
            var events = [CGEvent]()
            let consumed = states.map { state in
                let event = CGEvent()
                event.flags = flags
                events.append(event)
                return service.routeVolumeKey(NSEvent(data1: Int(key.rawValue) << 16 | state), event: event)
            }
            return (consumed, events)
        }
        func checkLearnedNativeKeys() {
            let priorWrites = Hardware.writes
            let priorReleases = Service.forwardedReleases
            let priorQueries = Hardware.queries
            UserDefaults.precise = true
            service.gate.minimumSpacing = -1
            service.gate.reversalWindow = 0
            let down = route(.volumeUp, states: [0x0a00])
            UserDefaults.precise = false
            let held = route(.volumeUp, states: [0x0a01, 0x0b00])
            UserDefaults.precise = true
            NotchService.shared.nativeKeys = []
            let mute = route(.mute, states: fullPress)
            drain()
            suite.expect(down.consumed == [false] && held.consumed == [false, false]
                         && (down.events + held.events).allSatisfy { $0.flags == fineFlags && $0.posts == 0 && $0.marker == nil },
                         "known native volume keeps fine modifiers through release even when the roller is turned off")
            suite.expect(mute.consumed == [false, false, false] && NotchService.shared.nativeKeys == [.mute]
                         && mute.events.allSatisfy { $0.flags.isEmpty && $0.posts == 0 && $0.marker == nil },
                         "known native mute keeps its original down and up without fine modifiers")
            suite.expect(Hardware.writes == priorWrites && Hardware.queries == priorQueries
                         && Service.forwardedReleases == priorReleases && Service.fineSteps.isEmpty
                         && NotchService.shared.shownLevels.isEmpty,
                         "later native keys neither repeat the failed plan nor enqueue synthetic feedback")
        }

        do {
            let output = AppVolumeMixer.shared
            output.listenerInstalled = true
            output.acceptsControlListener = { _ in false }
            Hardware.requiresQuantizedKeys = true
            Hardware.supportsScalarConversion = false
            output.selectOutput(1, volume: 0.5, muted: false, uid: "usb")
            let lifetime = output.currentOutputControlLifetime
            let physical = route(.volumeDown, states: tap)
            suite.expect(output.outputControlListenerDevice == nil && physical.consumed == [false, false]
                         && physical.events.allSatisfy { $0.posts == 0 } && Hardware.writes.isEmpty,
                         "a confirmed virtual-only output uses the first physical press even if every listener fails")
            output.selectOutput(1, volume: 0.5, muted: false, uid: "usb")
            suite.expect(output.currentOutputControlLifetime == lifetime,
                         "retrying failed listeners leaves the confirmed output identity intact")
            output.refreshNativeKeyLevelIfUnobserved(.volumeDown)
            output.refreshNativeKeyLevelIfUnobserved(.volumeDown)
            Hardware.volume = 0.375
            drain()
            suite.expect(output.systemOutputVolume == 0.375 && Hardware.volumeReads == 1,
                         "unobserved native keys coalesce into one off-tap read of the actual level")

            func finishFirstNativeRead() {
                DispatchQueue.main.runOne()
                output.halQueue.runOne()
                DispatchQueue.main.runOne()
            }
            let readsBeforeLateChange = Hardware.volumeReads
            output.refreshNativeKeyLevelIfUnobserved(.volumeDown)
            finishFirstNativeRead()
            suite.expect(output.systemOutputVolume == 0.375 && Hardware.volumeReads == readsBeforeLateChange + 1,
                         "the first native read publishes no estimated volume for a slow USB driver")
            output.selectOutput(1, volume: 0.375, muted: false, uid: "usb")
            Hardware.volume = 0.3125
            drain()
            suite.expect(output.systemOutputVolume == 0.3125 && Hardware.volumeReads == readsBeforeLateChange + 2,
                         "an unchanged same-output snapshot preserves the retry that reads a late native change")
            let readsBeforeNoChange = Hardware.volumeReads
            output.refreshNativeKeyLevelIfUnobserved(.volumeDown)
            drain()
            suite.expect(Hardware.volumeReads == readsBeforeNoChange + 2,
                         "an unobserved native press whose level never changes stops after two reads")

            output.acceptsControlListener = { $0 == kAudioDevicePropertyMute }
            output.selectOutput(1, volume: 0.3125, muted: false, uid: "usb")
            output.refreshNativeKeyLevelIfUnobserved(.mute)
            suite.expect(DispatchQueue.main.jobs.isEmpty,
                         "a registered mute listener handles native mute without an extra read")
            output.refreshNativeKeyLevelIfUnobserved(.volumeDown)
            finishFirstNativeRead()
            let readsBeforeMute = Hardware.volumeReads
            output.refreshNativeKeyLevelIfUnobserved(.mute)
            drain()
            suite.expect(Hardware.volumeReads == readsBeforeMute,
                         "a newer observed native key cancels the older key's delayed read")
            output.refreshNativeKeyLevelIfUnobserved(.volumeDown)
            finishFirstNativeRead()
            output.requestOutputAdjustment(volume: 0.375)
            let sliderJobs = output.halQueue.jobs.count
            DispatchQueue.main.runOne()
            suite.expect(sliderJobs > 0 && output.halQueue.jobs.count == sliderJobs,
                         "an explicit slider adjustment cancels the second native read before it reaches the HAL")
            drain()
            output.refreshNativeKeyLevelIfUnobserved(.volumeDown)
            suite.expect(!DispatchQueue.main.jobs.isEmpty,
                         "registering only mute still schedules readback of unobserved native volume")
            DispatchQueue.main.runOne()
            output.halQueue.runOne()
            output.currentOutputDeviceUID = "replacement"
            suite.expect(!output.prefersNativeOutputKey(.volumeDown) && output.currentOutputControlLifetime != lifetime,
                         "a new default UID invalidates the old snapshot before its replacement arrives")
            Hardware.requiresQuantizedKeys = false
            output.selectOutput(1, volume: 0.25, muted: false, uid: "replacement")
            drain()
            suite.expect(output.systemOutputVolume == 0.25 && !output.prefersNativeOutputKey(.volumeDown),
                         "a late native read cannot publish into a replacement that reuses the HAL device ID")
        }
        service = reset()
        Hardware.requiresQuantizedKeys = true
        Hardware.supportsScalarConversion = false
        let mixer = AppVolumeMixer.shared
        mixer.selectOutput(1, volume: nil, muted: false)
        suite.expect(!mixer.prefersNativeOutputKey(.volumeUp),
                     "a mute-only device is not classified as having adjustable virtual volume")
        mixer.selectOutput(1, volume: 0.5, muted: false)
        let nativeUp = route(.volumeUp, states: fullPress)
        suite.expect(nativeUp.consumed == [false, false, false]
                     && NotchService.shared.nativeKeys == [.volumeUp, .volumeUp],
                     "the first physical down and repeat arm native feedback, and their release reaches macOS")
        drain()
        suite.expect(nativeUp.events.allSatisfy { $0.posts == 0 && $0.flags.isEmpty && $0.marker == nil }
                     && Service.forwardedReleases.isEmpty && Service.fineSteps.isEmpty
                     && Hardware.writes.isEmpty && Hardware.queries.isEmpty
                     && mixer.systemOutputVolume == 0.5 && NotchService.shared.shownLevels.isEmpty
                     && BrightnessService.shared.clicks == 0,
                     "native keys do not synthesize a pair, plan a write or announce an unobserved level")
        Hardware.volume = 0.5625
        mixer.readSnapshot(volume: 0.5625, muted: false)
        suite.expect(mixer.systemOutputVolume == 0.5625,
                     "the late native level reaches the mixer after the physical key")

        UserDefaults.precise = true
        NotchService.shared.nativeKeys = []
        for flags: CGEventFlags in [[.maskAlternate], [.maskCommand], [.maskControl]] {
            let shortcut = route(.volumeDown, states: fullPress, flags: flags)
            suite.expect(shortcut.consumed == [false, false, false]
                         && shortcut.events.allSatisfy { $0.flags == flags && $0.posts == 0 },
                         "an existing modified volume shortcut retains all three original events")
        }
        suite.expect(NotchService.shared.nativeKeys.isEmpty,
                     "system shortcuts do not arm a later spontaneous volume change")
        let physicalFine = route(.volumeDown, states: fullPress, flags: fineFlags)
        suite.expect(physicalFine.consumed == [false, false, false]
                     && NotchService.shared.nativeKeys == [.volumeDown, .volumeDown]
                     && physicalFine.events.allSatisfy { $0.flags == fineFlags && $0.posts == 0 },
                     "an Option-Shift physical press stays native with the precise roller enabled")
        service.gate.minimumSpacing = -1
        service.gate.reversalWindow = 0
        let roller = route(.volumeUp, states: fullPress)
        drain()
        suite.expect(roller.consumed == [false, false, false]
                     && roller.events.allSatisfy { $0.flags == fineFlags && $0.posts == 0 }
                     && Service.fineSteps.isEmpty && Service.forwardedReleases.isEmpty
                     && Hardware.writes.isEmpty && NotchService.shared.shownLevels.isEmpty,
                     "the roller applies fine modifiers to each original native event without a synthetic pair")

        service.gate.minimumSpacing = .infinity
        let suppressed = route(.volumeUp, states: fullPress)
        suite.expect(suppressed.consumed == [true, true, true] && Service.fineSteps.isEmpty,
                     "a roller down rejected for spacing also consumes its repeats and release")

        func fine(_ key: PreciseVolumeMediaKey, _ state: Int, at time: TimeInterval) -> Bool? {
            let event = CGEvent()
            event.flags = [.maskAlphaShift]
            return service.routeNativeOutputKey(NSEvent(data1: Int(key.rawValue) << 16 | state),
                                                event: event, at: time)
        }
        service.gate = PreciseVolumeRollerGate()
        NotchService.shared.nativeKeys = []
        suite.expect(fine(.volumeUp, 0x0a00, at: 1) == false && fine(.volumeUp, 0x0b00, at: 1.05) == false
                     && fine(.volumeDown, 0x0a00, at: 1.10) == true && fine(.volumeDown, 0x0a01, at: 1.15) == true
                     && Service.fineSteps.isEmpty && NotchService.shared.nativeKeys == [.volumeUp],
                     "a quick reversal filters the down and early repeat without native feedback")
        suite.expect(fine(.volumeDown, 0x0a01, at: 1.45) == true && fine(.volumeDown, 0x0a01, at: 1.46) == true
                     && fine(.volumeDown, 0x0a01, at: 1.55) == true && fine(.volumeDown, 0x0b00, at: 1.60) == true
                     && Service.fineSteps == [1, 1] && Service.fineStepFlags == [.maskAlphaShift, .maskAlternate, .maskShift]
                     && NotchService.shared.nativeKeys == [.volumeUp, .volumeDown, .volumeDown],
                     "a held reversal recovers with one complete fine pair per accepted repeat and no orphan release")
        suite.expect(fine(.volumeUp, 0x0a00, at: 1.65) == true, "a second quick reversal is filtered")
        service.drainingNativeKeys = true
        suite.expect(fine(.volumeUp, 0x0a01, at: 2) == true && fine(.volumeUp, 0x0b00, at: 2.1) == true
                     && Service.fineSteps == [1, 1] && service.drainRenewals == 1,
                     "a suppressed physical hold renews the drain without synthesizing a step after shutdown")
        service.drainingNativeKeys = false

        UserDefaults.precise = false
        suite.expect(route(.mute, states: tap).consumed == [true, true],
                     "a separate USB mute control remains available to the island")
        drain()
        suite.expect(Hardware.muted == true && NotchService.shared.shownLevels == [0],
                     "mute confirms independently of volume-step support")
        mixer.requestOutputAdjustment(volume: 0.375)
        drain()
        suite.expect(Hardware.volume == 0.375 && Hardware.scalarWrites == 0 && mixer.systemOutputVolume == 0.375,
                     "the slider still sets the virtual main volume directly")

        suite.expect(route(.volumeDown, states: [0x0a00]).consumed == [false],
                     "the virtual-only output starts a native hold before the device switches")
        Hardware.device = 2
        Hardware.requiresQuantizedKeys = false
        Hardware.volume = 0.5
        Hardware.muted = false
        mixer.selectOutput(2, volume: 0.5, muted: false)
        suite.expect(route(.volumeDown, states: [0x0a01, 0x0b00]).consumed == [false, false],
                     "a new output leaves the native hold's repeat and release with macOS")
        suite.expect(route(.volumeUp, states: tap).consumed == [true, true],
                     "selecting an ordinary output restores island key ownership")
        drain()
        suite.expect(Hardware.volume == 0.5625 && NotchService.shared.shownLevels.last == 0.5625,
                     "the replacement output applies and announces its first ordinary step")

        // USB hardware with a main volume but no decibel conversion, as
        // measured on a Behringer STUDIO L.
        func keepStudioOutput(volume: Double = 0.5, muted: Bool = false) {
            service = reset()
            Hardware.requiresQuantizedKeys = true
            Hardware.plugIn = "com.apple.usbaudiod"
            Hardware.quantizes = { _ in nil }
            Hardware.volume = Float32(volume)
            Hardware.muted = muted
            AppVolumeMixer.shared.selectOutput(1, volume: volume, muted: muted)
            AppVolumeMixer.shared.listenerInstalled = true
        }
        func volumeWrites() -> [Float] { Hardware.writes.compactMap(\.volume) }
        /// Runs until that many levels show, before the last key's run is checked.
        func untilShown(_ count: Int) {
            let mixer = AppVolumeMixer.shared
            var turns = 0
            while NotchService.shared.shownLevels.count < count, turns < 50 {
                turns += 1
                if !DispatchQueue.main.jobs.isEmpty { DispatchQueue.main.runOne() }
                else if !mixer.halQueue.jobs.isEmpty { mixer.halQueue.runOne() }
            }
        }
        keepStudioOutput()
        let kept = route(.volumeUp, states: tap)
        drain()
        suite.expect(kept.consumed == [true, true] && kept.events.allSatisfy { $0.posts == 0 }
                     && Hardware.volume == 0.5625 && NotchService.shared.shownLevels == [0.5625]
                     && NotchService.shared.nativeKeys.isEmpty,
                     "a kept USB output steps in the island without a macOS indicator")
        for key in [PreciseVolumeMediaKey.volumeUp, .volumeDown] {
            keepStudioOutput()
            Hardware.accepts = { ($0 * 10).rounded() / 10 }
            _ = route(key, states: tap)
            drain()
            let rounded: Float32 = key == .volumeUp ? 0.6 : 0.4
            suite.expect(Hardware.volume == rounded && AppVolumeMixer.shared.systemOutputVolume == Double(rounded)
                         && !AppVolumeMixer.shared.prefersNativeOutputKey(key),
                         "a kept output ends on the level it rounded to and keeps its keys (\(key))")
        }

        // A drag sends a burst of fine steps faster than the driver answers.
        keepStudioOutput()
        for _ in 0..<16 { _ = route(.volumeUp, states: tap, flags: fineFlags) }
        drain()
        suite.expect(Hardware.volume == 0.75 && AppVolumeMixer.shared.systemOutputVolume == 0.75
                     && volumeWrites().count <= 2,
                     "a queued drag lands on its full distance without a write for each step (writes: \(volumeWrites()))")
        keepStudioOutput()
        for key in [PreciseVolumeMediaKey.volumeUp, .volumeUp, .volumeDown] { _ = route(key, states: tap) }
        drain()
        suite.expect(Hardware.volume == 0.5625, "keys in both directions add up in one write")

        keepStudioOutput()
        Hardware.readVolume = { 0.5 }
        _ = route(.volumeUp, states: tap)
        untilShown(1)
        suite.expect(NotchService.shared.shownLevels == [0.5625],
                     "a kept output's level shows before a slow driver reports it")
        AppVolumeMixer.shared.readSnapshot(volume: 0.5, muted: false)
        suite.expect(AppVolumeMixer.shared.systemOutputVolume == 0.5625,
                     "an older level reported during a run does not pull the island back")
        // The first key's check comes due only after the second key.
        let firstCheck = AppVolumeMixer.shared.halQueue.jobs
        AppVolumeMixer.shared.halQueue.jobs = []
        _ = route(.volumeUp, states: tap)
        untilShown(2)
        AppVolumeMixer.shared.halQueue.jobs.insert(contentsOf: firstCheck, at: 0)
        suite.expect(firstCheck.count == 1, "one key leaves one check behind")
        suite.expect(volumeWrites() == [0.5625, 0.625],
                     "the next key continues from the requested level, not the stale reading (writes: \(volumeWrites()))")
        Hardware.readVolume = nil
        drain()
        suite.expect(AppVolumeMixer.shared.systemOutputVolume == 0.625
                     && !AppVolumeMixer.shared.prefersNativeOutputKey(.volumeUp),
                     "the level is read back once the run ends")

        keepStudioOutput(volume: 0.0625)
        _ = route(.volumeDown, states: tap)
        drain()
        suite.expect(Hardware.volume == 0 && Hardware.muted == true, "a kept output still mutes at zero")
        _ = route(.volumeUp, states: tap)
        drain()
        suite.expect(Hardware.volume == 0.0625 && Hardware.muted == false, "a kept output unmutes from zero")
        keepStudioOutput(volume: 0, muted: true)
        Hardware.readVolume = { 0.5 }
        AppVolumeMixer.shared.requestOutputStep(level: { _ in 0.0625 })
        drain()
        suite.expect(Hardware.muted == true, "a kept output never unmutes while it still reports a louder level")

        // A drag up and back that ends where a coarse output already was.
        keepStudioOutput()
        Hardware.accepts = { ($0 * 8).rounded() / 8 }
        _ = route(.volumeUp, states: tap)
        untilShown(1)
        let upCheck = AppVolumeMixer.shared.halQueue.jobs
        AppVolumeMixer.shared.halQueue.jobs = []
        for _ in 0..<3 { _ = route(.volumeDown, states: tap, flags: fineFlags) }
        untilShown(2)
        AppVolumeMixer.shared.halQueue.jobs.insert(contentsOf: upCheck, at: 0)
        drain()
        suite.expect(Hardware.volume == 0.5 && !AppVolumeMixer.shared.prefersNativeOutputKey(.volumeUp),
                     "a drag that reverses does not read as an output ignoring its keys")

        keepStudioOutput()
        Hardware.afterVolumeWrite = { AppVolumeMixer.shared.requestOutputAdjustment(volume: 0.25) }
        _ = route(.volumeUp, states: tap)
        drain()
        suite.expect(Hardware.volume == 0.25 && AppVolumeMixer.shared.systemOutputVolume == 0.25
                     && NotchService.shared.shownLevels.allSatisfy { $0 != 0.5625 },
                     "a slider moved while a key is being written wins")

        keepStudioOutput()
        Hardware.accepts = { _ in 0.5 }
        _ = route(.volumeUp, states: tap)
        drain()
        suite.expect(AppVolumeMixer.shared.systemOutputVolume == 0.5
                     && route(.volumeUp, states: tap).consumed == [false, false],
                     "a kept output that ignores a step gives its next keys back to macOS")
        // Another output keeps one write for each key.
        service = reset()
        for _ in 0..<3 { _ = route(.volumeUp, states: tap) }
        drain()
        suite.expect(volumeWrites() == [0.5625, 0.625, 0.6875], "other outputs still apply each key on its own")
        keepStudioOutput()
        Hardware.accepts = { ($0 * 10).rounded() / 10 }
        AppVolumeMixer.shared.requestOutputAdjustment(volume: 0.33)
        drain()
        suite.expect(!AppVolumeMixer.shared.prefersNativeOutputKey(.volumeUp),
                     "a rounded slider level leaves a kept output's keys with the island")
        let notKept: [(String, () -> Void)] = [
            ("a vendor's own plug-in", { Hardware.plugIn = "com.example.virtual" }),
            ("an unknown driver", { Hardware.plugIn = nil }),
            ("a continuous conversion", { Hardware.quantizes = nil }),
        ]
        for (name, change) in notKept {
            keepStudioOutput()
            change()
            let first = route(.volumeUp, states: tap)
            drain()
            suite.expect(first.events[0].posts == 1 && volumeWrites().isEmpty
                         && NotchService.shared.shownLevels.isEmpty,
                         "USB keys still go to macOS before any write with \(name)")
        }
        keepStudioOutput()
        Hardware.supportsScalarConversion = false
        AppVolumeMixer.shared.selectOutput(2, volume: 0.5, muted: false)
        suite.expect(route(.volumeUp, states: tap).consumed == [false, false],
                     "USB hardware without a main volume still leaves its keys to macOS")
        // The measured STUDIO L steps: fine keys each round to a nearby level.
        keepStudioOutput(volume: 0.6324632)
        Hardware.accepts = { ($0 * 85).rounded() / 85 }
        for _ in 0..<10 { _ = route(.volumeDown, states: tap, flags: fineFlags); drain() }
        suite.expect(abs((Hardware.volume ?? 1) - 0.476) < 0.03 && !AppVolumeMixer.shared.prefersNativeOutputKey(.volumeDown),
                     "separate fine keys keep moving an output with slightly smaller steps (level: \(Hardware.volume ?? -1))")

        service = reset()
        let pendingPress = route(.volumeDown, states: tap)
        suite.expect(pendingPress.consumed == [true, true],
                     "the island claims the press on the initial output")
        Hardware.device = 2
        AppVolumeMixer.shared.selectOutput(2, volume: 0.5, muted: false)
        drain()
        suite.expect(Hardware.writes.isEmpty && pendingPress.events.allSatisfy { $0.posts == 0 }
                     && NotchService.shared.shownLevels.isEmpty && NotchService.shared.nativeKeys.isEmpty,
                     "a device switch before dispatch cannot apply or replay the old press on the new output")

        service = reset()
        Hardware.requiresQuantizedKeys = true
        Hardware.supportsScalarConversion = false
        AppVolumeMixer.shared.selectOutput(1, volume: 0.5, muted: false)
        Hardware.muted = nil
        let pendingMute = route(.mute, states: tap)
        let followingVolume = route(.volumeUp, states: tap)
        suite.expect(pendingMute.consumed == [true, true] && followingVolume.consumed == [true, true]
                     && NotchService.shared.nativeKeys.isEmpty && Service.forwardedReleases.isEmpty,
                     "a native volume press cannot overtake a mute press still waiting for dispatch")
        drain()
        suite.expect(pendingMute.events[0].posts == 1 && followingVolume.events[0].posts == 1
                     && Service.forwardedReleases == [PreciseVolumeMediaKey.mute.rawValue, PreciseVolumeMediaKey.volumeUp.rawValue]
                     && NotchService.shared.nativeKeys == [.mute, .volumeUp] && Hardware.writes.isEmpty
                     && BrightnessService.shared.clicks == 0,
                     "both native replays and their feedback intents arrive once in physical press order")
        NotchService.shared.showsSystemFeedback = false
        UserDefaults.precise = true
        let rollerOnly = route(.volumeDown, states: tap)
        suite.expect(rollerOnly.consumed == [false, false] && rollerOnly.events.allSatisfy { $0.flags == fineFlags }
                     && NotchService.shared.nativeKeys == [.mute, .volumeUp],
                     "a hidden island leaves an idle native fine press intact without arming its indicator")

        service = reset()
        let lostMute = CGEvent()
        suite.expect(press(.mute, service: service, event: lostMute), "supported mute is accepted before dispatch")
        AppVolumeMixer.shared.systemOutputMuted = nil
        Hardware.muted = nil
        drain()
        suite.expect(Hardware.writes.isEmpty && AppVolumeMixer.shared.systemOutputVolume == 0.5,
                     "mute capability lost before dispatch must not lower or write volume (writes: \(Hardware.writes))")
        suite.expect(lostMute.posts == 1 && lostMute.marker == PreciseVolumeKeyEvents.postedMarker
                     && Service.forwardedReleases == [7],
                     "mute capability lost before dispatch forwards the native press and release")

        service = reset()
        let ordinaryMute = CGEvent()
        _ = press(.mute, service: service, event: ordinaryMute)
        drain()
        suite.expect(Hardware.writes == [.init(device: 1, volume: nil, muted: true)]
                     && AppVolumeMixer.shared.systemOutputVolume == 0.5 && ordinaryMute.posts == 0,
                     "ordinary mute preserves the stored volume")

        for key in [PreciseVolumeMediaKey.volumeUp, .volumeDown] {
            service = reset()
            let event = CGEvent()
            _ = press(key, service: service, event: event)
            drain()
            let expected: Double = key == .volumeUp ? 0.5625 : 0.4375
            suite.expect(AppVolumeMixer.shared.systemOutputVolume == expected && event.posts == 0
                         && Hardware.writes.contains { $0.volume == Float(expected) },
                         "\(key) still applies its ordinary volume step")
        }
        for initiallyMuted in [false, true] {
            service = reset()
            Hardware.muted = initiallyMuted
            Hardware.accepts = { ($0 * 100).rounded() / 100 }
            AppVolumeMixer.shared.selectOutput(1, volume: 0.5, muted: initiallyMuted)
            let roundedKey = CGEvent()
            _ = press(.volumeUp, service: service, event: roundedKey)
            drain()
            suite.expect(Hardware.muted == false && roundedKey.posts == 0
                         && Hardware.writes.compactMap(\.volume).count == 1
                         && NotchService.shared.shownLevels.map { ($0 * 100).rounded() } == [56],
                         "a regular output reporting whole percentages confirms its accepted level, including unmuting from the stored level")
        }
        for key in [PreciseVolumeMediaKey.volumeUp, .volumeDown] {
            service = reset()
            Hardware.muted = true
            AppVolumeMixer.shared.selectOutput(1, volume: 0.5, muted: true)
            let mutedKey = CGEvent()
            _ = press(key, service: service, event: mutedKey)
            drain()
            let expected: Double = key == .volumeUp ? 0.5625 : 0.4375
            suite.expect(Hardware.muted == false && mutedKey.posts == 0
                         && AppVolumeMixer.shared.systemOutputVolume == expected
                         && AppVolumeMixer.shared.systemOutputMuted == false
                         && NotchService.shared.shownLevels == [expected],
                         "\(key) on a muted output steps from the stored level and unmutes, as macOS does")
        }

        // One person's presses in order, each landing before the next. Mute
        // is a switch beside the level: the mute key returns the level it
        // left, and a volume key steps from that level and unmutes.
        func keys(_ sequence: [PreciseVolumeMediaKey], flags: CGEventFlags = []) -> Bool {
            sequence.allSatisfy { key in
                let pressed = route(key, states: tap, flags: flags)
                drain()
                return pressed.consumed == [true, true] && pressed.events.allSatisfy { $0.posts == 0 }
            }
        }
        service = reset()
        suite.expect(keys([.mute, .mute])
                     && Hardware.writes == [.init(device: 1, volume: nil, muted: true),
                                            .init(device: 1, volume: nil, muted: false)]
                     && Hardware.volume == 0.5 && AppVolumeMixer.shared.systemOutputMuted == false
                     && NotchService.shared.shownLevels == [0, 0.5],
                     "mute pressed twice returns the level it left, without a volume write")
        for (key, level) in [(PreciseVolumeMediaKey.volumeUp, 0.5625), (.volumeDown, 0.4375)] {
            service = reset()
            suite.expect(keys([.mute, key]) && Hardware.muted == false && Hardware.volume == Float32(level)
                         && NotchService.shared.shownLevels == [0, level],
                         "mute then \(key) unmutes one step from the level mute left")
            suite.expect(keys([.mute, .mute]) && Hardware.muted == false && Hardware.volume == Float32(level)
                         && NotchService.shared.shownLevels.suffix(2) == [0, level],
                         "a later mute and unmute return the level \(key) reached")
        }
        service = reset()
        suite.expect(keys([.mute]) && keys([.volumeDown], flags: fineFlags)
                     && Hardware.muted == false && Hardware.volume == 0.484375
                     && NotchService.shared.shownLevels == [0, 0.484375],
                     "a fine key after mute takes its quarter step from the level mute left")
        service = reset()
        Hardware.volume = 1
        AppVolumeMixer.shared.selectOutput(1, volume: 1, muted: false)
        suite.expect(keys([.mute, .volumeUp]) && Hardware.muted == false && Hardware.volume == 1
                     && Hardware.writes.compactMap(\.volume).isEmpty
                     && NotchService.shared.shownLevels == [0, 1],
                     "volume up on an output muted at its full level unmutes it there")

        service = reset()
        Hardware.volume = 0.0625
        AppVolumeMixer.shared.selectOutput(1, volume: 0.0625, muted: false)
        suite.expect(keys([.volumeDown]) && Hardware.volume == 0 && Hardware.muted == true,
                     "the key that reaches zero mutes the output")
        Hardware.writes = []
        suite.expect(keys([.volumeDown, .mute, .mute]) && Hardware.volume == 0 && Hardware.muted == true
                     && Hardware.writes.compactMap(\.volume).isEmpty
                     && NotchService.shared.shownLevels.allSatisfy { $0 == 0 },
                     "at a silent level, volume down and the mute key leave the level at zero")
        suite.expect(keys([.volumeUp]) && Hardware.volume == 0.0625 && Hardware.muted == false
                     && NotchService.shared.shownLevels.last == 0.0625,
                     "volume up from a muted silent level unmutes at the first step")
        service = reset()
        Hardware.volume = 0.03
        Hardware.muted = true
        AppVolumeMixer.shared.selectOutput(1, volume: 0.03, muted: true)
        suite.expect(keys([.volumeDown]) && Hardware.volume == 0 && Hardware.muted == true
                     && NotchService.shared.shownLevels == [0],
                     "volume down from a muted level below one step reaches zero and stays muted")

        // The output is the only record of the level. Nothing remembered
        // from the mute press can go stale.
        service = reset()
        suite.expect(keys([.mute]) && Hardware.muted == true, "the mute key mutes an audible output")
        Hardware.volume = 0.75
        suite.expect(keys([.volumeUp]) && Hardware.volume == 0.8125 && Hardware.muted == false
                     && NotchService.shared.shownLevels.last == 0.8125,
                     "a key after mute steps from the level the output reports now, even if it moved while muted")
        service = reset()
        Hardware.muted = true
        suite.expect(keys([.mute]) && Hardware.muted == false && Hardware.volume == 0.5
                     && NotchService.shared.shownLevels == [0.5],
                     "the mute key toggles the state the output reports, not a published one that went stale")

        // Each output keeps its own level and mute. The fixture holds one
        // device's state, set here to what the selected output would report.
        service = reset()
        suite.expect(keys([.mute]) && Hardware.muted == true, "the first output is muted at its level")
        Hardware.device = 2
        Hardware.volume = 0.25
        Hardware.muted = false
        AppVolumeMixer.shared.selectOutput(2, volume: 0.25, muted: false)
        Hardware.writes = []
        NotchService.shared.shownLevels = []
        suite.expect(keys([.volumeUp]) && Hardware.volume == 0.3125 && Hardware.muted == false
                     && Hardware.writes == [.init(device: 2, volume: 0.3125, muted: nil)]
                     && NotchService.shared.shownLevels == [0.3125],
                     "after a switch, a key steps from the new output's level and leaves its mute alone")
        suite.expect(keys([.mute]) && Hardware.muted == true
                     && Hardware.writes.last == .init(device: 2, volume: nil, muted: true),
                     "the mute key mutes the output selected now")
        Hardware.device = 1
        Hardware.volume = 0.5
        Hardware.muted = true
        AppVolumeMixer.shared.selectOutput(1, volume: 0.5, muted: true)
        Hardware.writes = []
        suite.expect(keys([.mute]) && Hardware.muted == false && Hardware.volume == 0.5
                     && Hardware.writes == [.init(device: 1, volume: nil, muted: false)]
                     && NotchService.shared.shownLevels.last == 0.5,
                     "back on the first output, the mute key returns the level it was muted at")

        // Headphones with a mute switch take the path above. An output
        // without one leaves mute to macOS and has no mute to lift.
        service = reset()
        Hardware.muted = nil
        AppVolumeMixer.shared.selectOutput(1, volume: 0.5, muted: nil)
        let unswitched = route(.mute, states: tap)
        drain()
        suite.expect(unswitched.consumed == [false, false] && unswitched.events.allSatisfy { $0.posts == 0 }
                     && Hardware.writes.isEmpty && NotchService.shared.shownLevels.isEmpty,
                     "an output without a mute switch leaves the whole mute press to macOS")
        suite.expect(keys([.volumeDown]) && Hardware.volume == 0.4375
                     && Hardware.writes == [.init(device: 1, volume: 0.4375, muted: nil)],
                     "its volume keys step from its level with no mute write")

        service = reset()
        Hardware.volume = 0.3
        Hardware.requiresQuantizedKeys = true
        let coarse: (Float32) -> Float32 = { value in
            let levels: [Float32] = [0, 0.05, 0.1, 0.2, 0.3, 0.45, 0.65, 1]
            return levels.min { abs($0 - value) < abs($1 - value) }!
        }
        Hardware.accepts = coarse
        Hardware.quantizes = { coarse($0) }
        AppVolumeMixer.shared.selectOutput(1, volume: 0.3, muted: false)
        Hardware.afterVolumeWrite = {
            suite.expect(abs((AppVolumeMixer.shared.systemOutputVolume ?? -1) - 0.3) < 0.0001
                         && NotchService.shared.shownLevels.isEmpty,
                         "a volume key keeps the confirmed level until its write is read back")
        }
        let coarseKey = CGEvent()
        _ = press(.volumeUp, service: service, event: coarseKey)
        drain()
        suite.expect(Hardware.volume == 0.45 && coarseKey.posts == 0
                     && Hardware.writes.compactMap(\.volume).count == 1,
                     "one intercepted key advances coarse USB volume with one write and no native replay")
        suite.expect(NotchService.shared.shownLevels.map { ($0 * 100).rounded() } == [45],
                     "the notch announces the device's accepted volume instead of the rounded-away request")

        service = reset()
        Hardware.requiresQuantizedKeys = true
        Hardware.volume = 0.3
        Hardware.muted = true
        Hardware.accepts = coarse
        Hardware.quantizes = { coarse($0) }
        AppVolumeMixer.shared.selectOutput(1, volume: 0.3, muted: true)
        let fineUnmute = CGEvent()
        fineUnmute.flags = [.maskAlternate, .maskShift]
        _ = press(.volumeUp, service: service, event: fineUnmute)
        drain()
        suite.expect(Hardware.volume == 0.45 && Hardware.muted == false && fineUnmute.posts == 0
                     && Hardware.writes.compactMap(\.volume).count == 1
                     && NotchService.shared.shownLevels.map { ($0 * 100).rounded() } == [45],
                     "one fine USB key steps muted stored volume to the next audible level and announces it")

        service = reset()
        Hardware.requiresQuantizedKeys = true
        Hardware.quantizes = { ($0 * 8).rounded() / 8 }
        Hardware.accepts = { _ in 0.5 }
        AppVolumeMixer.shared.selectOutput(1, volume: 0.5, muted: false)
        let ignoredKey = route(.volumeDown, states: tap)
        drain()
        suite.expect(ignoredKey.consumed == [true, true] && ignoredKey.events.allSatisfy { $0.posts == 0 }
                     && Service.forwardedReleases.isEmpty
                     && Hardware.writes.compactMap(\.volume).count == 1
                     && NotchService.shared.shownLevels.isEmpty,
                     "an unconfirmed successful write is neither escalated nor replayed and shows no false confirmation")
        suite.expect(AppVolumeMixer.shared.systemOutputVolume == 0.5,
                     "an ignored key leaves the last confirmed volume published")
        checkLearnedNativeKeys()
        Hardware.volume = 0.375
        AppVolumeMixer.shared.readSnapshot(volume: 0.375, muted: false)
        suite.expect(AppVolumeMixer.shared.systemOutputVolume == 0.375 && Hardware.writes.count == 1,
                     "a late USB acknowledgement is published without reapplying the unconfirmed key")

        service = reset()
        Hardware.requiresQuantizedKeys = true
        AppVolumeMixer.shared.selectOutput(1, volume: 0.5, muted: false)
        Hardware.supportsScalarConversion = false
        let unsupportedPlan = CGEvent()
        _ = press(.volumeUp, service: service, event: unsupportedPlan)
        drain()
        suite.expect(Hardware.writes.isEmpty && unsupportedPlan.posts == 1
                     && Service.forwardedReleases == [PreciseVolumeMediaKey.volumeUp.rawValue]
                     && NotchService.shared.shownLevels.isEmpty,
                     "a volume control lost after the snapshot receives native handling before any hardware write")

        service = reset()
        UserDefaults.precise = true
        Hardware.requiresQuantizedKeys = true
        AppVolumeMixer.shared.selectOutput(1, volume: 0.5, muted: false)
        Hardware.supportsScalarConversion = false
        let preciseFallback = CGEvent()
        _ = press(.volumeUp, service: service, event: preciseFallback)
        drain()
        suite.expect(Hardware.writes.isEmpty && preciseFallback.posts == 1
                     && preciseFallback.flags.contains([.maskAlternate, .maskShift])
                     && Service.forwardedReleaseFlags == [preciseFallback.flags]
                     && Service.forwardedReleases == [PreciseVolumeMediaKey.volumeUp.rawValue]
                     && NotchService.shared.shownLevels.isEmpty,
                     "a USB control lost after the snapshot forwards the precise step with one press and release")

        service = reset()
        UserDefaults.precise = true
        let muteFallback = CGEvent()
        _ = press(.mute, service: service, event: muteFallback)
        Hardware.muted = nil
        drain()
        suite.expect(Hardware.writes.isEmpty && muteFallback.posts == 1
                     && muteFallback.flags.isDisjoint(with: [.maskAlternate, .maskShift])
                     && Service.forwardedReleaseFlags == [muteFallback.flags]
                     && Service.forwardedReleases == [PreciseVolumeMediaKey.mute.rawValue],
                     "precise roller mode adds no fine-step modifiers to a native mute fallback")

        for missingConversion in [false, true] {
            service = reset()
            Hardware.requiresQuantizedKeys = true
            if missingConversion { Hardware.quantizes = { _ in nil } }
            let selected = AppVolumeMixer.shared
            selected.selectOutput(1, volume: 0.5, muted: false)
            let firstDown = route(.volumeUp, states: [0x0a00])
            drain()
            let firstUp = route(.volumeUp, states: [0x0b00])
            suite.expect(firstDown.consumed == [true] && firstDown.events[0].posts == 1
                         && firstUp.consumed == [true] && firstUp.events[0].posts == 0
                         && Service.forwardedReleases == [PreciseVolumeMediaKey.volumeUp.rawValue]
                         && Hardware.writes.isEmpty && NotchService.shared.shownLevels.isEmpty,
                         "a missing or continuous conversion forwards the first intercepted press once and owns its release")
            var sliderConfirmed = false
            let priorKeyGeneration = selected.currentOutputKeyGeneration
            selected.requestOutputAdjustment(volume: 0.375) { sliderConfirmed = $0 }
            suite.expect(selected.currentOutputKeyGeneration != priorKeyGeneration,
                         "a slider invalidates the preceding native key before publishing its optimistic level")
            let queued = route(.volumeDown, states: tap)
            suite.expect(queued.consumed == [true, true] && queued.events[0].posts == 0 && !sliderConfirmed,
                         "a known native key waits behind a slider write in the same output lifetime")
            drain()
            suite.expect(sliderConfirmed && Hardware.volume == 0.375 && queued.events[0].posts == 1
                         && Service.forwardedReleases == [PreciseVolumeMediaKey.volumeUp.rawValue,
                                                         PreciseVolumeMediaKey.volumeDown.rawValue],
                         "the queued fallback is forwarded once after the slider finishes")
            checkLearnedNativeKeys()

            UserDefaults.precise = false
            Hardware.requiresQuantizedKeys = false
            Hardware.volume = 0.5
            selected.selectOutput(1, volume: 0.5, muted: false)
            let renewed = route(.volumeDown, states: tap)
            drain()
            suite.expect(renewed.consumed == [true, true] && Hardware.volume == 0.4375
                         && NotchService.shared.shownLevels == [0.4375],
                         "a new lifetime revalidates a reused device ID before intercepting a fresh press")
        }

        service = reset()
        Hardware.requiresQuantizedKeys = true
        Hardware.quantizes = { _ in
            Hardware.device = 2
            Hardware.volume = 0.2
            return nil
        }
        let replacedDuringPlanning = CGEvent()
        _ = press(.volumeUp, service: service, event: replacedDuringPlanning)
        drain()
        suite.expect(Hardware.writes.isEmpty && Hardware.volume == 0.2
                     && replacedDuringPlanning.posts == 0 && Service.forwardedReleases.isEmpty
                     && NotchService.shared.shownLevels.isEmpty,
                     "a default change that invalidates conversion consumes the old key instead of falling back on the new output")

        service = reset()
        Hardware.afterVolumeWrite = {
            Hardware.device = 2
            Hardware.volume = 0.2
        }
        let replacedOutput = CGEvent()
        _ = press(.volumeUp, service: service, event: replacedOutput)
        drain()
        suite.expect(Hardware.writes.count == 1 && Hardware.writes[0].device == 1
                     && Hardware.volume == 0.2 && replacedOutput.posts == 0
                     && Service.forwardedReleases.isEmpty && NotchService.shared.shownLevels.isEmpty,
                     "a default change during a write consumes the old key without replay, stale mute or feedback")

        service = reset()
        AppVolumeMixer.shared.systemOutputMuted = nil
        let unsupportedMute = CGEvent()
        suite.expect(!press(.mute, service: service, event: unsupportedMute)
                     && DispatchQueue.main.jobs.isEmpty && Hardware.writes.isEmpty && unsupportedMute.posts == 0,
                     "initially unsupported mute passes through without scheduling or reposting")

        service = reset()
        AppVolumeMixer.shared.monitorOutput = BrightnessSupport.MonitorSpeakerOutput(target: .init(displayID: 7, path: "port-a"), volume: 0.4, muted: nil, canToggleMute: false)
        let monitorUp = CGEvent()
        suite.expect(!press(.volumeUp, service: service, event: monitorUp)
                     && monitorUp.posts == 0 && DispatchQueue.main.jobs.isEmpty && Hardware.writes.isEmpty,
                     "monitor speakers with keys off pass volume keys through to macOS")
        service = reset()
        AppVolumeMixer.shared.monitorOutput = BrightnessSupport.MonitorSpeakerOutput(target: .init(displayID: 7, path: "port-a"), volume: 0.4, muted: false, canToggleMute: true)
        let monitorMute = CGEvent()
        suite.expect(!press(.mute, service: service, event: monitorMute)
                     && monitorMute.posts == 0 && DispatchQueue.main.jobs.isEmpty,
                     "monitor speakers with keys off pass mute through to macOS")

        service = reset()
        let speakers = DisplaySpeakerVolumeTests.connect(AppVolumeMixer.shared, raw: 2)
        func monitorPress(_ data: Int, flags: CGEventFlags = []) -> Bool {
            service.routeMonitorVolume(NSEvent(data1: data), flags: flags)
        }
        let fine: CGEventFlags = [.maskAlternate, .maskShift]
        suite.expect(monitorPress(0x0a00, flags: fine), "the matched display claims the fine volume key")
        speakers.finish()
        suite.expect(speakers.raw == 3 && NotchService.shared.shownLevels == [0.03] && speakers.clicks == 0,
                     "the monitor shows the confirmed fine level and holds its click until release")
        speakers.selectedAudioOutput = (32, "Monitor B", "monitor-b")
        speakers.actualDevice = 32
        speakers.audioRoutes[8] = .init(path: "port-b", fingerprint: "fixture-identity",
                                        service: NSObject(), registryEntryID: 2, chipAddress: BrightnessSupport.chipAddress,
                                        hasNativeMute: true, unmutesLeavingZero: false)
        speakers.displays.append(.init(id: 8, name: "Monitor B", audio: .init(target: .init(displayID: 8, path: "port-b"), volume: 0.4, muted: false, canToggleMute: true)))
        suite.expect(monitorPress(0x0a01) && monitorPress(0x0b00), "the old hold owns its repeats and release")
        speakers.finish()
        suite.expect(speakers.writes.count == 1 && NotchService.shared.shownLevels.count == 1 && speakers.clicks == 0,
                     "a held key does not transfer writes or its release click to the new monitor")
        suite.expect(monitorPress(0x0a00, flags: fine) && monitorPress(0x0b00),
                     "a fresh press can start on the newly selected monitor")
        speakers.finish()
        suite.expect(speakers.writtenIDs == [7, 8] && NotchService.shared.shownLevels.last == 0.04
                     && speakers.clickDeviceUIDs == ["monitor-b"],
                     "a fresh press released before confirmation clicks once when the new monitor confirms")
        suite.expect(monitorPress(0x0a00, flags: fine) && monitorPress(0x0a01, flags: fine),
                     "the same monitor claims the press and its repeat")
        speakers.finish()
        suite.expect(speakers.raw == 6 && speakers.clicks == 1, "confirmed repeats wait for release")
        suite.expect(monitorPress(0x0b00) && speakers.clicks == 1, "the release waits for the default-output check")
        speakers.finish()
        suite.expect(speakers.clickDeviceUIDs == ["monitor-b", "monitor-b"], "the held key clicks once on the same monitor")
        speakers.displays[0].name = "Monitor B"
        suite.expect(!monitorPress(0x0a00) && !monitorPress(0x0a01) && !monitorPress(0x0b00),
                     "identical names pass a whole press through even if only one endpoint can write")
        speakers.finish()
        suite.expect(speakers.clicks == 2, "a press left to macOS adds no monitor click")
        speakers.displays[0].name = "Monitor A"
        speakers.selectedAudioOutput = (31, "Monitor A", "monitor-a")
        speakers.actualDevice = 31
        AppVolumeMixer.shared.monitorOutput = speakers.monitorSpeakerOutput()
        speakers.rejectVolume = true
        suite.expect(monitorPress(0x0a00, flags: fine) && monitorPress(0x0b00), "the current target can claim a new press")
        speakers.finish()
        suite.expect(NotchService.shared.shownLevels.count == 4 && Hardware.writes.isEmpty && speakers.clicks == 2,
                     "a rejected DDC transaction never announces a level, writes HAL or plays a click")
        DisplaySpeakerVolumeTests.PreciseVolumeRollerService.playVolumeFeedback()
        suite.expect(speakers.clickDeviceUIDs == ["monitor-b", "monitor-b", nil],
                     "ordinary volume feedback uses the default output again")

        enum ReleaseChange: CaseIterable {
            case defaultBeforeRelease, reusedDeviceID, missingUID, newKeyAfterRead, routeAfterRead, defaultAfterRead
        }
        for change in ReleaseChange.allCases {
            service = reset()
            let mixer = AppVolumeMixer.shared
            let display = DisplaySpeakerVolumeTests.connect(mixer, raw: 2)
            let down = route(.volumeUp, states: [0x0a00], flags: fine)
            display.finish()
            suite.expect(down.consumed == [true] && display.writtenIDs == [7] && display.raw == 3 && display.clicks == 0,
                         "the held monitor key confirms its write before the output changes (\(change))")
            if change == .defaultBeforeRelease { display.actualDevice = 32 }
            if change == .reusedDeviceID { display.outputUIDs[31] = "monitor-b" }
            if change == .missingUID { display.outputUIDs[31] = nil }
            let up = route(.volumeUp, states: [0x0b00])
            suite.expect(up.consumed == [true] && mixer.monitorOutput?.target.deviceID == 31
                         && display.defaultOutputReads == 0 && display.clicks == 0 && display.audioOutputQueue.jobs.count == 1,
                         "release queues the hardware check without reading CoreAudio in the event tap (\(change))")
            if !display.audioOutputQueue.jobs.isEmpty { display.audioOutputQueue.runOne() }
            suite.expect(display.defaultOutputReads > 0 && display.clicks == 0, "the HAL reply waits for the main queue (\(change))")
            switch change {
            case .newKeyAfterRead:
                let shortcut = route(.volumeDown, states: tap, flags: [.maskAlternate])
                suite.expect(shortcut.consumed == [false, false] && shortcut.events.allSatisfy { $0.posts == 0 },
                             "the newer Option-volume shortcut still reaches macOS")
            case .routeAfterRead:
                display.selectedAudioOutput = nil
                mixer.monitorOutput = display.monitorSpeakerOutput()
            case .defaultAfterRead:
                // The listener has not published the new default yet.
                display.actualDevice = 32
            case .defaultBeforeRelease, .reusedDeviceID, .missingUID: break
            }
            display.finish()
            let clickedOnConfirmedOutput = change == .defaultAfterRead && display.clickDeviceUIDs == ["monitor-a"]
            suite.expect((display.clicks == 0 || clickedOnConfirmedOutput) && display.writtenIDs == [7],
                         "a current release can play only on the UID confirmed for its write (\(change))")
        }
    }
}
