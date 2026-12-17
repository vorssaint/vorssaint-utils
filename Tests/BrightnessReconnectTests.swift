// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation
import os

/// Run the service's rebuild, slider, queue and gamma code against a virtual dock.
enum BrightnessReconnectTests {
    typealias Queue = BrightnessStepTests.Queue
    typealias DispatchQueue = BrightnessStepTests.DispatchQueue

    static var online: [UInt32: String] = [:]
    static var inactive = Set<UInt32>()
    static var system: [UInt32: Float] = [:]
    static var asleep = Set<UInt32>()
    static var panels = Set<UInt32>()

    static func readDock(_ limit: UInt32, _ ids: inout [UInt32], _ count: inout UInt32) -> CGError {
        ids = online.keys.sorted()
        count = UInt32(ids.count)
        return .success
    }
    static func isPanel(_ id: UInt32) -> UInt32 { panels.contains(id) ? 1 : 0 }
    static func isAsleep(_ id: UInt32) -> UInt32 { asleep.contains(id) ? 1 : 0 }
    enum BrightnessBridge {
        static let ddcAvailable = true
        static let setBrightness: Bool? = true
        static let getBrightness: ((UInt32, UnsafeMutablePointer<Float>) -> Int32)? = { id, value in
            guard let level = system[id] else { return -1 }
            value.pointee = level
            return 0
        }
    }
    enum DisplayConfigurationBridge { static let configureEnabled: Bool? = true }
    enum UserDefaults {
        static let standard = UserDefaults.self
        static func bool(forKey key: String) -> Bool { true }
    }
    struct NotchService {
        static let shared = Self()
        static var levels: [Double] = []
        func showBrightness(_ value: Double) -> Bool { Self.levels.append(value); return false }
    }
    enum BrightnessOSD {
        static var levels: [Double] = []
        static func show(displayID: UInt32, level: Double) { levels.append(level) }
    }
    struct AppVolumeMixer {
        static let shared = Self()
        func refreshMonitorOutput() {}
    }

    class Fixture {
        static let log = Logger(subsystem: "vorssaint.tests", category: "brightness-reconnect")
        let stateLock = NSLock()
        let workQueue = Queue()
        var running = true
        var wakeRebuild: DispatchWorkItem?
        var rebuildDebounce: DispatchWorkItem?
        var ddcPendingSteps: [UInt32: (request: UUID, target: UUID, delta: Double)] = [:]
        static let levelTrustWindow: TimeInterval = 3
        func focusKeyDisplay(_ id: UInt32) {}
        func suspendSpeakerRoutes() {}
        var gamma: [UInt32: Float] = [:]
        var failGammaRead = false
        var unreadableGamma = Set<UInt32>()
        var retries: [TimeInterval] = []
        var refreshes = 0
        var incompleteScans = 0
        func scheduleDDCRetry(after delay: TimeInterval) { retries.append(delay) }
        var pathChanges: [String] = []
        var rebuildGeneration = 0
        var rebuildingTopology: BrightnessSupport.DisplayTopology?
        var knownTopology = Set<UInt32>()
        var knownActiveTopology = Set<UInt32>()
        var knownMirrorSources: [UInt32: UInt32] = [:]
        var knownDisplayFingerprints: [UInt32: String] = [:]
        var managedDisabledDisplays: [UInt32: BrightnessDisplay] = [:]
        var managedDisabledIDs = Set<UInt32>()
        let deferredRestoration = BrightnessSupport.DeferredDisplayRestoration()
        var displays: [BrightnessDisplay] = []
        var drawableDisplays = Set<UInt32>()
        var brightnessOSDSupported = false
        var softwareDimmingPreferred = Set<UInt32>()
        var extendedDimmingPreferred = Set<UInt32>()
        var routes: [UInt32: Route] = [:]
        var levelKnownAt: [UInt32: Date] = [:]
        var pendingLevels: [UInt32: PendingWrite] = [:]
        var systemWritesInFlight: [UInt32: Double] = [:]
        var displayPowerIsSuspended = false
        var backlights = BrightnessSupport.BacklightMemory()
        var lastApplied: [UInt32: Double] = [:]
        var drainScheduled = false
        var writeSequence: UInt64 = 0
        var recheckedWriteOnlyPaths = Set<String>()
        var ddcRepliedPaths = Set<String>()
        var ddcRetryAttempts: [String: Int] = [:]
        var serviceDiscoveryRetries = BrightnessSupport.ServiceDiscoveryRetries()
        var dimmedDisplays = Set<UInt32>()
        var gammaBaselines: [UInt32: GammaTable] = [:]
        static let rememberedGammaBaselines = 16
        var probes: [UInt32: DDCProbe] = [:]
        var extended = Set<String>()
        var writes: [String] = []
        var beforeWrite: (() -> Void)?
        var duringProbe: (() -> Void)?
        var onDiscovery: (() -> Void)?

        static func displayFingerprint(_ id: UInt32) -> String { online[id] ?? "0:0:0" }
        static func topology(online: Set<UInt32>) -> BrightnessSupport.DisplayTopology {
            .init(online: online, active: online.subtracting(inactive))
        }
        static func currentTopology() -> BrightnessSupport.DisplayTopology { topology(online: Set(online.keys)) }
        static func displayInfoDictionary(_ id: UInt32) -> NSDictionary? { nil }
        static func displayName(_ id: UInt32, info: NSDictionary?, screenNames: [UInt32: String]) -> String { "Dock" }
        static func displayIdentity(_ id: UInt32, info: NSDictionary?) -> BrightnessSupport.DisplayIdentity {
            .init(ioDisplayLocation: "port\(id)")
        }
        static func externalServices() -> [ExternalService] {
            online.keys.sorted().map { id in
                ExternalService(identity: .init(ioDisplayLocation: "port\(id)", ordinal: Int(id)),
                                service: "monitor\(id)" as CFString, chipAddress: BrightnessSupport.chipAddress)
            }
        }
        func ddcProbe(_ code: UInt8, for id: UInt32, service: CFTypeRef, chip: UInt32,
                      classifyingChannel: Bool = false, whileCurrent: () -> Bool = { true }) -> DDCProbe {
            guard whileCurrent() else { return .dead }
            duringProbe?()
            return probes[id] ?? .writeOnly
        }
        func ddcSend(to id: UInt32, service: CFTypeRef, chip: UInt32, packet: [UInt8],
                     whileCurrent: () -> Bool) -> Bool {
            beforeWrite?()
            guard whileCurrent() else { return false }
            writes.append("ddc:\(id):\(UInt16(packet[3]) << 8 | UInt16(packet[4]))")
            return true
        }
        static func writeSystemBrightness(_ value: Double, to id: UInt32, smooth: Bool) -> Bool {
            system[id] = Float(value)
            return true
        }
        func readGamma(_ id: UInt32, _ capacity: UInt32, _ red: inout [Float],
                                         _ green: inout [Float], _ blue: inout [Float],
                                         _ count: inout UInt32) -> CGError {
            if unreadableGamma.contains(id) { return .failure }
            if failGammaRead { failGammaRead = false; return .failure }
            count = 1
            red[0] = gamma[id] ?? 1
            return .success
        }
        func writeGamma(_ id: UInt32, _ count: UInt32,
                                         _ red: [Float], _ green: [Float], _ blue: [Float]) -> CGError {
            gamma[id] = red[0]
            writes.append("gamma:\(id):\(red[0])")
            return .success
        }
        func forcedSoftwarePaths() -> Set<String> { [] }
        func extendedDimmingPaths() -> Set<String> { extended }
        func writeOnlyDDCPaths() -> Set<String> { [] }
        func rememberWriteOnlyDDCPath(_ path: String?) { if let path { pathChanges.append("save " + path) } }
        func forgetWriteOnlyDDCPath(_ path: String?) { if let path { pathChanges.append("drop " + path) } }
        func refresh(force: Bool = false) { refreshes += 1 }
        func discardReplacedDisplay(_ id: UInt32) -> Bool { false }
        func syncKeyTap() {}
        func refreshKeyboardLight() {}
        func publishDisplayNames(_ rows: [BrightnessDisplay], keys: [UInt32: String]) {
            displays = rows
            onDiscovery?()
        }
        func acceptRebuildForPublication(generation: Int, online: Set<UInt32>, fingerprints: [UInt32: String],
                                          systemResponses: [UInt32: Bool], ddcRetryDelay: TimeInterval?) -> Bool {
            generation == rebuildGeneration
        }

        let wantsMonitorVolume = false
        var confirmedZeroUnmutes: [String: (entryID: UInt64, chip: UInt32)] = [:]
        var audioRoutes: [UInt32: AudioRoute] = [:]
        var audioDisplayNames: [(id: UInt32, name: String)] = []
        var speakerLevelRevisions: [String: UInt64] = [:]
        var pendingSpeakerUnmutes: [String: UInt64] = [:]
        var scannedAudio = false
        var audioScanQueued: Bool?
        static func speakerEndpointIsConnected(_ entryID: UInt64?) -> Bool { false }
        func invalidateSpeakerRoutes() {}
        func probeAudio(for id: UInt32, service: CFTypeRef, chip: UInt32, path: String, registryEntryID: UInt64?)
            -> (hasNativeMute: Bool, unmutesLeavingZero: Bool, muteVersion: UInt16?, state: BrightnessDisplay.Audio)? {
            fatalError("Audio should not be probed")
        }

        func level(_ id: UInt32) -> Double? { displays.first { $0.id == id }?.brightness }
    }

    static func run(_ suite: TestSuite) {
        let a = "1001:2002:3003", b = "1001:2002:4004"
        func scan(_ service: Service, _ monitors: [UInt32: String], _ probes: [UInt32: DDCProbe] = [:]) {
            online = monitors
            service.probes = probes
            service.rebuildGeneration += 1
            service.rebuild(generation: service.rebuildGeneration, previousDisplays: service.displays, screenNames: [:])
            DispatchQueue.main.drain()
        }
        func move(_ service: Service, _ id: UInt32, _ value: Double) {
            service.setBrightness(value, for: id)
            service.workQueue.drain()
            DispatchQueue.main.drain()
        }
        defer { online = [:]; system = [:]; asleep = []; NotchService.levels = [] }

        let inactiveDock = Service()
        inactive = [2]
        for identity in ["0:0:0", "1001:2002:0", a, b] {
            scan(inactiveDock, [2: identity])
            suite.expect(inactiveDock.displays.first?.isActive == false
                         && inactiveDock.displays.first?.restorationFingerprint == identity,
                         "an inactive row captures the raw connection seen at discovery (\(identity))")
        }
        inactive = []

        let dock = Service()
        scan(dock, [2: a, 3: b])
        move(dock, 2, 0.9)
        move(dock, 3, 0.4)
        scan(dock, [:])
        scan(dock, [3: a])
        suite.expect(dock.level(3) == 0.9, "a monitor returning first can take the other monitor's ID")
        scan(dock, [3: a, 2: b])
        suite.expect(dock.level(2) == 0.4 && dock.level(3) == 0.9, "a partial ID swap preserves both levels")
        scan(dock, [2: a, 3: b])
        suite.expect(dock.level(2) == 0.9 && dock.level(3) == 0.4, "a full ID swap follows the monitors")
        suite.expect(dock.writes == ["ddc:2:90", "ddc:3:40"], "rediscovery does not change the backlights")

        for key in ["1001:2002:0", "0:0:0", "0:2002:12", "1001:0:12", "1001:2002:bad", "1:2",
                    "1:2:4294967296", "1:2:\(UInt32.max)", "\(UInt32.max):2:3", "\(0x756E6B6E):2:3"] {
            let unknown = Service()
            scan(unknown, [2: key])
            move(unknown, 2, 0.8)
            scan(unknown, [2: key])
            suite.expect(unknown.level(2) == 0.8, "an uninterrupted slider still works for \(key)")
            scan(unknown, [:])
            scan(unknown, [2: key])
            suite.expect(unknown.level(2) == 0.5, "an unidentifiable replacement cannot reuse ID 2 for \(key)")
            move(unknown, 2, 0.7)
            scan(unknown, [5: key])
            suite.expect(unknown.level(5) == 0.5, "no transfer across IDs for \(key)")
        }
        let twins = Service()
        scan(twins, [2: a, 3: a])
        move(twins, 2, 0.9)
        move(twins, 3, 0.3)
        scan(twins, [2: a, 3: a])
        suite.expect(twins.level(2) == 0.9 && twins.level(3) == 0.3, "identical connected rows remain independent")
        scan(twins, [2: a])
        move(twins, 2, 0.7)
        scan(twins, [5: a])
        suite.expect(twins.level(5) == 0.5, "one remaining duplicate does not become unique")
        scan(twins, [:])
        scan(twins, [2: a])
        suite.expect(twins.level(2) == 0.5, "a reused ID does not disambiguate a repeated serial")

        let live = Service()
        scan(live, [2: a], [2: .replied(current: 180, maximum: 200)])
        scan(live, [3: a], [3: .replied(current: 70, maximum: 200)])
        suite.expect(live.level(3) == 0.35, "a real DDC reading wins over the last level")
        scan(live, [4: a], [4: .dead])
        suite.expect(live.level(4) == 1 && live.writes.isEmpty, "no backlight level becomes a gamma dim")
        scan(live, [5: a])
        suite.expect(live.level(5) == 0.35, "temporary software fallback cannot overwrite hardware memory")
        system = [5: 0.75]
        scan(live, [5: a])
        suite.expect(live.level(5) == 0.75, "an awake system reading wins")
        system = [5: 0]
        asleep = [5]
        scan(live, [5: a])
        suite.expect(live.level(5) == 0.75, "an asleep panel's zero cannot replace a real system reading")
        system = [:]
        asleep = []
        scan(live, [6: a])
        suite.expect(live.level(6) == 0.75, "the last awake hardware value survives a new ID")

        let extra = Service()
        extra.extended = [a + "|port2"]
        scan(extra, [2: a, 3: b], [2: .replied(current: 50, maximum: 100)])
        suite.expect(extra.level(2) == 0.625, "extended dimming uses the combined scale")
        move(extra, 3, 0.8)
        scan(extra, [3: a, 2: b])
        suite.expect(extra.level(3) == 0.5 && extra.level(2) == 0.8,
                     "a write-only route uses its own backlight component after a swap")

        let software = Service()
        scan(software, [2: a], [2: .dead])
        move(software, 2, 0.1)
        scan(software, [:])
        scan(software, [5: a])
        suite.expect(software.level(5) == 0.5, "a gamma scale never becomes a hardware setting")

        let queued = Service()
        scan(queued, [2: a])
        queued.setBrightness(0.7, for: 2)
        scan(queued, [2: a], [2: .replied(current: 20, maximum: 100)])
        suite.expect(queued.level(2) == 0.7, "a pending slider change wins on the same monitor")
        queued.workQueue.drain()
        suite.expect(queued.writes == ["ddc:2:70"], "a valid pending change is sent once")
        queued.setBrightness(0.1, for: 2)
        scan(queued, [2: b])
        queued.workQueue.drain()
        suite.expect(queued.level(2) == 0.5 && queued.writes == ["ddc:2:70"],
                     "a new monitor cannot inherit a pending write or its slider level")
        scan(queued, [5: a])
        suite.expect(queued.level(5) == 0.7, "a canceled write was never applied to the original monitor")

        let waiting = Service()
        scan(waiting, [2: a])
        waiting.beforeWrite = { online[2] = b }
        move(waiting, 2, 0.2)
        suite.expect(waiting.writes.isEmpty, "a replacement during DDC pacing cancels the physical send")

        let changing = Service()
        scan(changing, [2: a])
        move(changing, 2, 0.8)
        changing.duringProbe = { online[2] = b }
        scan(changing, [2: a], [2: .replied(current: 30, maximum: 100)])
        changing.duringProbe = nil
        scan(changing, [2: b])
        suite.expect(changing.level(2) == 0.5, "a late probe cannot be recorded for a replacement")
        scan(changing, [4: a])
        suite.expect(changing.level(4) == 0.8, "an incomplete scan does not destroy the last confirmed value")

        let incomplete = Service()
        scan(incomplete, [2: a])
        move(incomplete, 2, 0.65)
        scan(incomplete, [2: "0:0:0", 3: b])
        suite.expect(incomplete.level(2) == 0.5, "a missing identity cannot borrow a monitor's saved level")
        scan(incomplete, [2: b, 4: a])
        suite.expect(incomplete.level(2) == 0.5 && incomplete.level(4) == 0.65,
                     "an incomplete discovery cannot prune a monitor that has not returned yet")
        suite.expect(incomplete.backlights.level(for: 9, fingerprint: a) == nil
                     && incomplete.backlights.level(for: 2, fingerprint: a) == nil,
                     "a physical lookup requires an exact match in the current snapshot")
        incomplete.backlights.record(0.1, for: 9, fingerprint: a)
        scan(incomplete, [9: a])
        suite.expect(incomplete.level(9) == 0.65, "a stale recorder cannot replace the owner's value")

        let slider = Service()
        scan(slider, [2: a])
        let original = slider.displays.first?.brightnessTarget
        move(slider, 2, 0.75)
        online = [2: b]
        move(slider, 2, 0.4)
        slider.duringProbe = { DispatchQueue.main.drain() }
        var discoveryLevel: Double?
        slider.onDiscovery = { [weak slider] in
            if discoveryLevel == nil { discoveryLevel = slider?.level(2) }
        }
        scan(slider, [2: b])
        slider.setBrightness(0.3, for: 2, target: original)
        slider.workQueue.drain()
        suite.expect(original != nil && discoveryLevel == 0.5 && slider.level(2) == 0.5
                     && slider.writes == ["ddc:2:75"],
                     "neither the interim row nor an old slider action crosses a reused ID")

        let scales = Service()
        scan(scales, [2: a], [2: .replied(current: 80, maximum: 100)])
        scales.setBrightness(0.1, for: 2)
        scan(scales, [2: a], [2: .dead])
        scales.workQueue.drain()
        suite.expect(scales.level(2) == 1 && scales.writes.isEmpty,
                     "a pending backlight write never turns into a gamma dim")
        scan(scales, [2: a])
        suite.expect(scales.level(2) == 0.8, "a neutral gamma route preserves the prior hardware level")

        let dim = Service()
        dim.extended = [a + "|port2"]
        scan(dim, [2: a], [2: .replied(current: 0, maximum: 100)])
        move(dim, 2, 0.125)
        scan(dim, [2: a], [2: .replied(current: 0, maximum: 100)])
        suite.expect(dim.level(2) == 0.125 && dim.writes.last == "gamma:2:0.5",
                     "extra dimming preserves an applied picture factor on the same display")
        scan(dim, [2: a], [2: .dead])
        suite.expect(dim.level(2) == 0.5, "software fallback uses only the picture part of the combined slider")
        scan(dim, [2: b, 3: a], [2: .dead])
        suite.expect(dim.level(2) == 1 && dim.level(3) == 0 && !dim.dimmedDisplays.contains(2),
                     "a replacement cannot inherit gamma and the owner keeps its hardware minimum")

        // The built-in panel reports no serial, so its dim must outlive a
        // sleep and a closed lid without one.
        let panelKey = "1552:41040:0"
        let backlightFloor = Float(BrightnessSupport.builtInBacklightFloor)
        let quarter = BrightnessSupport.extendedDimmingRange
        func close(_ value: Double?, _ expected: Double) -> Bool { value.map { abs($0 - expected) < 1e-6 } ?? false }
        panels = [1]
        system = [1: 1]
        let panel = Service()
        scan(panel, [1: panelKey])
        suite.expect(panel.level(1) == 1 && panel.routes[1]?.extendedDimming == true
                     && panel.extendedDimmingPreferred == [1] && panel.writes.isEmpty,
                     "the built-in panel takes the extra dimming route without touching the picture")
        move(panel, 1, quarter / 2)
        suite.expect(system[1] == backlightFloor && close(panel.gamma[1].map(Double.init), 0.6),
                     "the lower slider holds the backlight at its minimum and dims the picture")
        suite.expect(close(panel.backlights.level(for: 1, fingerprint: panelKey), Double(backlightFloor)),
                     "backlight memory keeps the panel's own backlight, not the slider")
        scan(panel, [1: panelKey])
        suite.expect(close(panel.level(1), quarter / 2) && close(panel.gamma[1].map(Double.init), 0.6),
                     "a rescan keeps the built-in slider and its picture")
        suite.expect(close(panel.currentSystemBrightness(for: 1, fallback: nil), quarter / 2)
                     && panel.extendedDimmingOwnsStep(1, delta: 0.0625),
                     "a key press steps from the dimmed picture")
        panel.displaysWillSleep()
        panel.displayPowerIsSuspended = false
        panel.gamma[1] = 1
        system[1] = 0
        asleep = [1]
        scan(panel, [1: panelKey])
        suite.expect(close(panel.level(1), quarter / 2), "an asleep panel's zero cannot move the dimmed slider")
        system[1] = backlightFloor
        asleep = []
        scan(panel, [1: panelKey])
        suite.expect(close(panel.level(1), quarter / 2) && close(panel.gamma[1].map(Double.init), 0.6),
                     "waking puts the built-in dim back")
        scan(panel, [2: a])
        panel.gamma[1] = 1
        scan(panel, [1: panelKey, 2: a])
        suite.expect(close(panel.level(1), quarter / 2) && close(panel.gamma[1].map(Double.init), 0.6)
                     && panel.gammaBaselines[1]?.red == [1],
                     "opening the lid puts the built-in dim back over its own curve")
        system[1] = 0.5
        suite.expect(panel.extendedDimmingOwnsStep(1, delta: 0.0625),
                     "a picture left dimmed behind a raised backlight still takes the press")
        scan(panel, [1: panelKey])
        suite.expect((panel.level(1) ?? 0) > 0.6 && panel.gamma[1] == 1 && !panel.dimmedDisplays.contains(1),
                     "a backlight raised elsewhere restores the picture")
        suite.expect(!panel.extendedDimmingOwnsStep(1, delta: 0.0625),
                     "an undimmed panel leaves presses above the seam to the system")
        move(panel, 1, 0)
        suite.expect(system[1] == 0 && panel.backlights.level(for: 1, fingerprint: panelKey) == 0,
                     "the bottom stop turns the backlight off and is remembered as off")
        panels = []
        system = [:]

        let floor = Service()
        scan(floor, [2: a], [2: .dead])
        move(floor, 2, 0.05)
        scan(floor, [:])
        scan(floor, [2: a], [2: .dead])
        suite.expect(floor.level(2) == 0.25 && floor.writes.last == "gamma:2:0.25",
                     "a positively identified returning display keeps the visible recovery floor")

        for value in [0.05, 0.0] {
            let forgotten = Service()
            scan(forgotten, [2: "1:2:0"], [2: .dead])
            move(forgotten, 2, value)
            scan(forgotten, [:])
            forgotten.failGammaRead = true
            scan(forgotten, [2: "1:2:0"], [2: .dead])
            suite.expect(forgotten.writes.count == 1 && forgotten.gammaBaselines[2]?.red == [1],
                         "a failed verification does not replace the clean curve or touch the screen")
            scan(forgotten, [2: "1:2:0"], [2: .dead])
            suite.expect(forgotten.gamma[2] == 0.25, "a returning scaled curve recovers to a visible level")
            move(forgotten, 2, 1)
            suite.expect(forgotten.gamma[2] == 1, "full brightness restores the original physical output")
            move(forgotten, 2, value)
            scan(forgotten, [:])
            forgotten.gamma[2] = 0.8
            forgotten.writes = []
            scan(forgotten, [2: "1:2:0"], [2: .dead])
            suite.expect(forgotten.level(2) == 1 && forgotten.writes.isEmpty,
                         "a replacement with a different curve cannot inherit a dim")
            move(forgotten, 2, 1)
            suite.expect(forgotten.gamma[2] == 0.8, "the replacement retains its own original output")
        }

        let isolated = Service()
        let pair: [UInt32: String] = [2: "1:2:0", 3: b]
        scan(isolated, pair, [2: .dead])
        move(isolated, 2, 0.1)
        move(isolated, 3, 0.8)
        scan(isolated, [:])
        isolated.unreadableGamma = [2]
        isolated.writes = []
        for _ in 0..<5 { scan(isolated, pair, [2: .dead]) }
        suite.expect(isolated.routes[2] == nil && isolated.gammaBaselines[2]?.red == [1]
                     && isolated.gamma[2] == 0.1 && isolated.retries.count == 3,
                     "an unreadable gamma curve stays untouched after bounded retries")
        suite.expect(isolated.level(3) == 0.8 && isolated.backlights.online[3] == b,
                     "the healthy monitor finishes discovery even when a neighbor cannot verify gamma")
        move(isolated, 2, 1)
        move(isolated, 3, 0.65)
        suite.expect(isolated.writes == ["ddc:3:65"], "only the verified monitor accepts adjustments")
        isolated.unreadableGamma = []
        scan(isolated, pair, [2: .dead])
        suite.expect(isolated.gamma[2] == 0.25 && isolated.level(3) == 0.65,
                     "the first good verification still uses the recovery floor")
        move(isolated, 2, 1)
        suite.expect(isolated.gamma[2] == 1, "a delayed verification preserves the original full output")

        let notice = Service()
        scan(notice, [2: a])
        NotchService.levels = []
        online[2] = b
        move(notice, 2, 0.2)
        online[2] = a
        let target = notice.routes[2]?.target
        notice.routes[2]?.target = UUID()
        move(notice, 2, 0.3)
        suite.expect(NotchService.levels.isEmpty && notice.writes.isEmpty,
                     "a stale row cannot trigger a notch notice before its write is rejected")
        if let target { notice.routes[2]?.target = target }
        move(notice, 2, 0.7)
        suite.expect(NotchService.levels == [0.7], "the matching route still announces a live adjustment")

        let unstable = Service()
        unstable.duringProbe = { online[3] = b }
        for _ in 0..<6 { scan(unstable, [2: a]) }
        suite.expect(unstable.refreshes == 0 && !unstable.retries.isEmpty && unstable.retries.count <= 3,
                     "an unsettled topology can schedule only bounded, delayed retries")

        let swapped = Service()
        let replies: [UInt32: DDCProbe] = [2: .replied(current: 60, maximum: 100),
                                          3: .replied(current: 80, maximum: 100)]
        scan(swapped, [2: a, 3: b], replies)
        swapped.levelKnownAt = [:]
        swapped.step(2, method: .ddc, delta: 0.1, showOSD: false)
        scan(swapped, [2: b, 3: a], replies)
        swapped.levelKnownAt = [:]
        swapped.pathChanges = []
        swapped.step(2, method: .ddc, delta: -0.1, showOSD: false)
        swapped.workQueue.drain()
        DispatchQueue.main.drain()
        swapped.workQueue.drain()
        suite.expect(swapped.writes == ["ddc:2:50"] && swapped.pathChanges == ["drop " + b + "|port2"],
                     "a key on the new connection does not join a pending step for the old monitor")

        let unplugged = Service()
        scan(unplugged, [2: a])
        unplugged.setBrightness(0.1, for: 2)
        scan(unplugged, [:])
        scan(unplugged, [2: a])
        unplugged.workQueue.drain()
        suite.expect(unplugged.writes.isEmpty && unplugged.level(2) == 0.5,
                     "a connection gap cancels the old request even if the same display returns")

        let superseded = Service()
        scan(superseded, [2: a])
        move(superseded, 2, 0.6)
        superseded.duringProbe = { [weak superseded] in superseded?.rebuildGeneration += 1 }
        scan(superseded, [2: a], [2: .replied(current: 30, maximum: 100)])
        superseded.duringProbe = nil
        scan(superseded, [5: a])
        suite.expect(superseded.level(5) == 0.6, "a superseded scan cannot replace confirmed hardware memory")

        // The same displays are still connected after an ordinary sleep, with
        // or without a unique serial. A wake also resets the gamma curve.
        func sleep(_ service: Service) {
            service.displaysWillSleep()
            suite.expect(service.displayPowerIsSuspended, "sleep pauses brightness work")
            service.displayPowerIsSuspended = false
        }
        for monitors: [UInt32: String] in [[2: a], [2: "1:2:0"], [2: a, 3: a]] {
            let dead: [UInt32: DDCProbe] = [2: .dead, 3: .dead]
            for wakeCurve: Float? in [nil, 1] {
                let sleeping = Service()
                scan(sleeping, monitors, dead)
                move(sleeping, 2, 0.1)
                sleep(sleeping)
                if let wakeCurve { sleeping.gamma[2] = wakeCurve }
                scan(sleeping, monitors, dead)
                suite.expect(sleeping.level(2) == 0.1 && sleeping.gamma[2] == 0.1
                             && sleeping.gammaBaselines[2]?.red == [1],
                             "software dimming survives sleep at the level the person chose")
                move(sleeping, 2, 1)
                suite.expect(sleeping.gamma[2] == 1 && sleeping.gamma[3] == nil,
                             "a display can still return to full brightness after sleep")
                move(sleeping, 2, 0.1)
                sleep(sleeping)
                scan(sleeping, [2: b], dead)
                suite.expect(sleeping.level(2) == 1 && sleeping.gammaBaselines[2]?.fingerprint == b,
                             "another monitor found after sleep does not inherit the dim")
            }
            let writeOnly = Service()
            scan(writeOnly, monitors)
            move(writeOnly, 2, 0.9)
            sleep(writeOnly)
            scan(writeOnly, monitors)
            suite.expect(writeOnly.level(2) == 0.9, "a monitor that cannot be read keeps its level after sleep")
            let combined = Service()
            combined.extended = [monitors[2]! + "|port2"]
            let reply: [UInt32: DDCProbe] = [2: .replied(current: 0, maximum: 100)]
            scan(combined, monitors, reply)
            move(combined, 2, 0.1)
            sleep(combined)
            combined.gamma[2] = 1
            scan(combined, monitors, reply)
            suite.expect(combined.level(2) == 0.1, "extended dimming survives sleep")
        }
        // Keys work on macOS's own panels before the scan after a wake.
        let waking = Service()
        system = [2: 0.5]
        scan(waking, [2: a, 3: b])
        waking.writes = []
        waking.displaysWillSleep()
        move(waking, 2, 0.6)
        move(waking, 3, 0.6)
        suite.expect(waking.level(2) == 0.6 && system[2] == 0.6 && waking.level(3) == 0.5 && waking.writes.isEmpty,
                     "only a system display accepts a change before the scan after a wake")
        system = [:]

        let failed = Service()
        scan(failed, [2: a])
        failed.pathChanges = []
        failed.beforeWrite = { online[2] = b }
        move(failed, 2, 0.7)
        suite.expect(failed.pathChanges.isEmpty, "a canceled send cannot forget a write-only path")

        let osd = Service()
        scan(osd, [2: a])
        osd.setBrightness(0.6, for: 2, showOSD: true)
        osd.workQueue.drain()
        online[2] = b
        DispatchQueue.main.drain()
        suite.expect(BrightnessOSD.levels.isEmpty, "a delayed overlay cannot land on a replacement")
        scan(osd, [2: b])
        osd.setBrightness(0.8, for: 2, showOSD: true)
        osd.workQueue.drain()
        DispatchQueue.main.drain()
        suite.expect(BrightnessOSD.levels == [0.8], "the live connection still announces a successful write")
        BrightnessOSD.levels = []

        for reply: DDCProbe in [.writeOnly, .replied(current: 90, maximum: 100)] {
            let late = Service()
            scan(late, [2: a], [2: .replied(current: 60, maximum: 100)])
            late.levelKnownAt = [:]
            late.pathChanges = []
            late.probes = [2: reply]
            late.step(2, method: .ddc, delta: -0.1, showOSD: false)
            late.duringProbe = { online[2] = b }
            late.workQueue.drain()
            DispatchQueue.main.drain()
            suite.expect(late.pathChanges.isEmpty && late.pendingLevels.isEmpty && late.ddcPendingSteps.isEmpty,
                         "a late key reply cannot reclassify or step a replacement")
        }

        let race = Service()
        scan(race, [2: a], [2: .replied(current: 60, maximum: 100)])
        race.levelKnownAt = [:]
        race.step(2, method: .ddc, delta: 0.1, showOSD: false)
        race.workQueue.drain()
        race.ddcPendingSteps = [:]
        race.pathChanges = []
        race.step(2, method: .ddc, delta: -0.1, showOSD: false)
        DispatchQueue.main.drain()
        suite.expect(race.pathChanges.isEmpty && race.ddcPendingSteps[2] != nil,
                     "canceling a completed probe leaves the next request alone")
        race.workQueue.drain()
        DispatchQueue.main.drain()
        race.workQueue.drain()
        suite.expect(race.writes == ["ddc:2:50"], "only the replacement step reaches hardware")

        let stale = Service()
        scan(stale, [2: a, 3: b])
        stale.pathChanges = []
        stale.duringProbe = { online[3] = a }
        scan(stale, [2: a, 3: b], [2: .replied(current: 20, maximum: 100)])
        suite.expect(stale.pathChanges.isEmpty, "an incomplete scan cannot commit partial DDC classifications")

        let many = Service()
        for id in UInt32(1)...20 {
            scan(many, [id: "1:2:\(id)"], [id: .dead])
            move(many, id, 0.3)
        }
        suite.expect(many.gammaBaselines.count <= 16 && many.dimmedDisplays == Set(many.gammaBaselines.keys)
                     && Set(many.lastApplied.keys) == many.dimmedDisplays,
                     "evict gamma tables and their ownership together")
        scan(many, [1: a], [1: .dead])
        suite.expect(many.level(1) == 1, "an evicted curve cannot leave a dim for a reused ID")

        var memory = BrightnessSupport.BacklightMemory()
        for id in UInt32(1)...20 {
            let key = "1:2:\(id)"
            _ = memory.discover([id: key])
            memory.record(0.6, for: id, fingerprint: key)
        }
        _ = memory.discover([1: "1:2:1", 2: "1:2:20"])
        suite.expect(memory.level(for: 1, fingerprint: "1:2:1") == nil
                     && memory.level(for: 2, fingerprint: "1:2:20") == 0.6,
                     "only recent hardware levels follow a display across a gap")
        for id in UInt32(1)...20 {
            _ = memory.discover([1: "1:2:\(id)", 2: "1:2:\(id)"])
        }
        _ = memory.discover([3: "1:2:1"])
        memory.record(0.4, for: 3, fingerprint: "1:2:1")
        _ = memory.discover([4: "1:2:1"])
        suite.expect(memory.level(for: 4, fingerprint: "1:2:1") == nil,
                     "collision history cannot age a shared serial back into a trustworthy one")
    }
}
