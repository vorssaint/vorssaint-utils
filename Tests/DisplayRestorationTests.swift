// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation
import os

/// Production restoration and transaction bodies, with in-memory IOKit,
/// CoreGraphics, preferences and a manually drained main queue. No device writes.
enum DisplayRestorationTests {
    typealias CGDisplayConfigRef = Int
    typealias CGDisplayMode = Int32
    typealias IONotificationPortRef = Int
    typealias io_object_t = UInt32
    static let kIOMainPortDefault: UInt32 = 0
    static let kIOGeneralInterest = "IOGeneralInterest"
    static let KERN_SUCCESS: Int32 = 0

    final class Queue {
        var jobs: [() -> Void] = []
        func async(execute work: @escaping () -> Void) { jobs.append(work) }
        func asyncAfter(deadline: DispatchTime, execute work: DispatchWorkItem) {
            jobs.append { if !work.isCancelled { work.perform() } }
        }
        func drain() {
            var count = 0
            while !jobs.isEmpty {
                count += 1
                precondition(count < 20, "recovery must not loop on its own notifications")
                jobs.removeFirst()()
            }
        }
    }
    enum DispatchQueue { static var main = Queue() }
    enum Hardware {
        static var lid: Bool? = true
        static var session: [String: Any]? = [:]
        static var succeeds = true
        static var transactions = 0
        static var configurations: [(id: UInt32, enabled: Bool)] = []
        static var registrations = 0
        static var destroyedPorts = 0
        static var released: [UInt32] = []
        static var callback: (() -> Void)?
        static var onSubscribe: (() -> Void)?
        static var lidRead: (() -> Bool?)?
        static var fingerprints: [UInt32: String] = [:]
        static var online: Set<UInt32> = [1, 2]
        static var active: Set<UInt32> = [1, 2]
        static var virtual: Set<UInt32> = []
        static var mirrorSources: [UInt32: UInt32] = [:]
        static var configuredModes: [(displayID: UInt32, modeID: Int32, commit: DisplayModeConfirmation.Commit)] = []
        /// The mode each display shows, empty when macOS does not say.
        static var liveModes: [UInt32: Int32] = [:]
        /// Trials are saved for displays that have a name to save them under.
        static var namesDisplays = false
        static let trialDefaults = Foundation.UserDefaults(
            suiteName: "com.vorssaint.tests.display-restoration.\(ProcessInfo.processInfo.processIdentifier)")!
        static var modeConfigureSucceeds = true
    }
    enum DefaultsKey {
        static let displaysSwitchedOff = "off"
        static let displaysSwitchedOffFingerprints = "offFingerprints"
    }
    final class UserDefaults {
        static var standard = UserDefaults()
        var stored: [Int] = []
        var fingerprints: [String: String] = [:]
        func array(forKey: String) -> [Any]? { stored }
        func dictionary(forKey: String) -> [String: Any]? { fingerprints }
        func set(_ value: Any, forKey key: String) {
            if key == DefaultsKey.displaysSwitchedOff { stored = value as? [Int] ?? [] }
            if key == DefaultsKey.displaysSwitchedOffFingerprints {
                fingerprints = value as? [String: String] ?? [:]
            }
        }
        func removeObject(forKey key: String) {
            if key == DefaultsKey.displaysSwitchedOff { stored = [] }
            if key == DefaultsKey.displaysSwitchedOffFingerprints { fingerprints = [:] }
        }
    }
    struct BrightnessDisplay {
        let id: UInt32
        var name: String
        var method: Int?
        var isActive: Bool
        let isBuiltIn: Bool
        var brightness: Double
        let readable: Bool
        var restorationFingerprint: String?
        var modes: [BrightnessSupport.DisplayModeOption]
        var selectedModeID: Int32?

        init(id: UInt32, name: String = "Display", isBuiltIn: Bool? = nil,
             method: Int? = 1, isActive: Bool = false,
             brightness: Double = 1, readable: Bool = false,
             restorationFingerprint: String? = nil,
             modes: [BrightnessSupport.DisplayModeOption] = [],
             selectedModeID: Int32? = nil) {
            self.id = id
            self.name = name
            self.isBuiltIn = isBuiltIn ?? (id == 1)
            self.method = method
            self.isActive = isActive
            self.brightness = brightness
            self.readable = readable
            self.restorationFingerprint = restorationFingerprint
            self.modes = modes
            self.selectedModeID = selectedModeID
        }
    }
    enum DisplayConfigurationBridge {
        static var configureEnabled: ((Int, UInt32, Bool) -> Int32)? = { _, id, enabled in
            Hardware.configurations.append((id, enabled))
            return 0
        }
    }
    static func CGDisplayIsBuiltin(_ id: UInt32) -> UInt32 { id == 1 ? 1 : 0 }
    static func CGSessionCopyCurrentDictionary() -> CFDictionary? { Hardware.session as CFDictionary? }
    static func CGBeginDisplayConfiguration(_ reference: inout Int?) -> CGError {
        Hardware.transactions += 1
        reference = 1
        return .success
    }
    static func CGCancelDisplayConfiguration(_ reference: Int) {}
    static func CGCompleteDisplayConfiguration(_ reference: Int, _ option: CGConfigureOption) -> CGError {
        Hardware.callback?()
        return Hardware.succeeds ? .success : .failure
    }
    static func IOServiceMatching(_ name: String) -> Int { 1 }
    static func IOServiceGetMatchingService(_ port: UInt32, _ matching: Int) -> UInt32 { 2 }
    static func IOObjectRelease(_ object: UInt32) { Hardware.released.append(object) }
    static func IONotificationPortCreate(_ port: UInt32) -> Int? { 3 }
    static func IONotificationPortDestroy(_ port: Int) {
        Hardware.destroyedPorts += 1
        Hardware.callback = nil
    }
    static func IONotificationPortSetDispatchQueue(_ port: Int, _ queue: Queue) {}
    static func IOServiceAddInterestNotification(
        _ port: Int, _ root: UInt32, _ interest: String,
        _ callback: @escaping (UnsafeMutableRawPointer?, UInt32, UInt32, UnsafeMutableRawPointer?) -> Void,
        _ context: UnsafeMutableRawPointer?, _ notification: inout UInt32
    ) -> Int32 {
        Hardware.registrations += 1
        notification = 4
        Hardware.callback = { callback(context, root, 0, nil) }
        Hardware.onSubscribe?()
        return KERN_SUCCESS
    }

    class Fixture {
        static let log = Logger(subsystem: "vorssaint.tests", category: "restoration")
        var deferredRestoration = BrightnessSupport.DeferredDisplayRestoration()
        var lidNotificationPort: IONotificationPortRef?
        var lidNotification: io_object_t = 0
        let stateLock = NSLock()
        var managedDisabledIDs = Set<UInt32>()
        var managedDisabledDisplays: [UInt32: BrightnessDisplay] = [:]
        var pendingLevels: [UInt32: Double] = [:]
        var backlights = BrightnessSupport.BacklightMemory()
        var ddcPendingSteps: [UInt32: (request: UUID, target: UUID, delta: Double)] = [:]
        var knownTopology = Set<UInt32>()
        var knownActiveTopology = Set<UInt32>()
        var knownMirrorSources: [UInt32: UInt32] = [:]
        var rebuildDebounce: DispatchWorkItem?
        var knownDisplayFingerprints: [UInt32: String] = [:]
        var displayControlFailure: BrightnessService.DisplayControlFailure?
        var pendingDisplayIDs = Set<UInt32>()
        let modeConfirmation = DisplayModeConfirmation(apply: { id, mode, commit in
            guard Hardware.modeConfigureSucceeds else { return false }
            Hardware.configuredModes.append((id, mode, commit))
            if Hardware.liveModes[id] != nil { Hardware.liveModes[id] = mode }
            return true
        }, modes: { _ in (0..<200).map { .init(id: $0, shape: "\($0)") } },
           currentMode: { id in Hardware.liveModes[id].map { .init(id: $0, shape: "\($0)") } },
           identity: { Hardware.namesDisplays ? "display-\($0)" : nil },
           defaults: Hardware.trialDefaults, startsTimer: false)
        func readSelectedAudioOutput() {}
        func suspendSpeakerRoutes() {}
        func forgetWriteOnlyRechecks() {}
        var endingSpeakerReads = false
        var speakerReads: [UInt32: Int] = [:]
        let workQueue = Foundation.DispatchQueue(label: "vorssaint.tests.restoration")
        func restoreAllGamma() {}
        var displays: [BrightnessDisplay] = []
        var refreshes = 0
        var running = false
        var wakeObserversInstalled = false
        var wakeRebuild: DispatchWorkItem?
        var ddcRetry: DispatchWorkItem?
        var displayPowerIsSuspended = false
        var rebuildGeneration = 0
        var rebuildingTopology: BrightnessSupport.DisplayTopology?
        static let wakeSettleDelay: TimeInterval = 3
        static func lidClosed() -> Bool? { Hardware.lidRead?() ?? Hardware.lid }
        static func currentTopology() -> BrightnessSupport.DisplayTopology {
            BrightnessSupport.DisplayTopology(online: Hardware.online, active: Hardware.active,
                                              mirrorSources: Hardware.mirrorSources)
        }
        static func drawableDisplayIDs(online: Set<UInt32>, active: Set<UInt32>) -> Set<UInt32> {
            BrightnessSupport.drawableDisplayIDs(onlineDisplayIDs: online, activeDisplayIDs: active,
                                                 virtualDisplayIDs: Hardware.virtual)
        }
        static func displayInfoDictionary(_ id: UInt32) -> NSDictionary? { nil }
        static func displayFingerprint(_ id: UInt32) -> String {
            Hardware.fingerprints[id] ?? "0:0:0"
        }
        static func displayName(_ id: UInt32, info: NSDictionary?, screenNames: [UInt32: String]) -> String {
            "Display"
        }
        func isDisplayPending(_ id: UInt32) -> Bool {
            pendingDisplayIDs.contains(id)
        }
        func refresh(force: Bool = false) { refreshes += 1 }
        func installWakeObservers() { wakeObserversInstalled = true }
        func removeWakeObservers() {
            wakeObserversInstalled = false
            wakeRebuild?.cancel()
            wakeRebuild = nil
            displayPowerIsSuspended = false
        }

    }

    static func run(_ suite: TestSuite) {
        // A display mirroring another now has its own row and key route but
        // no screen of its own, so its overlay uses the mirror set's screen.
        let overlay = (try? String(contentsOfFile: "Sources/Vorssaint/Services/Display/BrightnessOSD.swift",
                                   encoding: .utf8)) ?? ""
        suite.expect(overlay.contains("let sharedScreenID = CGDisplayPrimaryDisplay(displayID)")
                && overlay.contains("let mirroredID = CGDisplayMirrorsDisplay(displayID)")
                && overlay.contains("return number == displayID || number == sharedScreenID || number == mirroredID"),
                     "a mirroring display's brightness overlay shows on the screen its mirror set shares")
        func make() -> BrightnessService {
            DispatchQueue.main = Queue()
            UserDefaults.standard = UserDefaults()
            Hardware.lid = true
            Hardware.session = [:]
            Hardware.succeeds = true
            Hardware.transactions = 0
            Hardware.configurations = []
            Hardware.registrations = 0
            Hardware.destroyedPorts = 0
            Hardware.released = []
            Hardware.callback = nil
            Hardware.onSubscribe = nil
            Hardware.lidRead = nil
            Hardware.fingerprints = [1: "1:1:1", 2: "2:2:2"]
            Hardware.online = [1, 2]
            Hardware.active = [1, 2]
            Hardware.virtual = []
            Hardware.mirrorSources = [:]
            Hardware.configuredModes = []
            Hardware.liveModes = [:]
            Hardware.namesDisplays = false
            Hardware.modeConfigureSucceeds = true
            return BrightnessService()
        }
        // Exercise the transaction/deferred primitive independently from
        // automatic sleep/lid/topology policy, including transaction-time
        // lid changes and restore-all requests that outlive the feature.
        func recoverHeadless(_ service: BrightnessService) {
            let candidates = BrightnessSupport.headlessRecoveryCandidates(
                drawableDisplayIDs: [], managedDisabledIDs: service.managedDisabledIDs,
                builtInDisabledIDs: Set(service.managedDisabledDisplays.values.filter(\.isBuiltIn).map(\.id)))
            service.pendingDisplayIDs.formUnion(candidates)
            DispatchQueue.main.async { service.performHeadlessDisplayRestoration(candidates: candidates) }
        }
        var service = make()
        // The worker has approved two displays. The second one disappears
        // while its transaction waits for the main thread.
        service.pendingDisplayIDs = [2]
        DispatchQueue.main.async { [weak service] in
            service?.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
        }
        Hardware.online = [2]
        Hardware.active = [2]
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 0 && service.displayControlFailure == .lastActive
                     && service.pendingDisplayIDs.isEmpty && UserDefaults.standard.stored.isEmpty,
                     "a disconnect before main-thread commit refuses to turn off the last drawable display")
        Hardware.online = [1, 2]
        Hardware.active = [1, 2]
        Hardware.virtual = [1]
        service.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
        suite.expect(Hardware.transactions == 0 && service.displayControlFailure == .lastActive,
                     "a virtual replacement cannot satisfy transaction-time last-display protection")
        Hardware.virtual = []
        service.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
        suite.expect(Hardware.transactions == 1 && service.displayControlFailure == nil
                     && UserDefaults.standard.stored == [2],
                     "a later explicit disable succeeds once another drawable monitor is present")

        service = make()
        UserDefaults.standard.stored = [0, -1, Int.max, 2]
        Hardware.succeeds = false
        service.restoreDisplaysLeftOff()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.map { $0.id } == [2] && service.deferredRestoration.ids == [2],
                     "a mixed saved list attempts recovery and keeps wake retries only for the valid display")

        service = make()
        UserDefaults.standard.stored = [1]
        service.restoreDisplaysLeftOff()
        service.restoreDisplaysLeftOff()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 0 && Hardware.registrations == 1
                     && UserDefaults.standard.stored == [1],
                     "closed startup retains its record and owns only one observer without starting the feature")
        Hardware.lid = false
        Hardware.callback?()
        suite.expect(Hardware.transactions == 0, "IOKit callback never configures displays inline")
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && UserDefaults.standard.stored.isEmpty
                     && Hardware.destroyedPorts == 1 && Hardware.released.contains(4),
                     "lid-open notification alone restores startup intent and releases observation")

        service = make()
        UserDefaults.standard.stored = [1]
        service.managedDisabledIDs = [1]
        service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
        service.restoreManagedDisplays()
        Hardware.lid = false
        Hardware.succeeds = false
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.managedDisabledIDs == [1]
                     && UserDefaults.standard.stored == [1] && Hardware.destroyedPorts == 0,
                     "feature-stop recovery retains failed intent without looping on transaction notifications")
        Hardware.lid = true
        Hardware.callback?()
        DispatchQueue.main.drain()
        Hardware.lid = false
        Hardware.succeeds = true
        Hardware.callback?()
        DispatchQueue.main.drain()
        suite.expect(service.managedDisabledIDs.isEmpty && service.managedDisabledDisplays.isEmpty
                     && UserDefaults.standard.stored.isEmpty && Hardware.destroyedPorts == 1,
                     "later opening clears managed snapshots and persisted recovery after success")

        service = make()
        UserDefaults.standard.stored = [1]
        Hardware.onSubscribe = { Hardware.lid = false }
        service.restoreDisplaysLeftOff()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && UserDefaults.standard.stored.isEmpty,
                     "subscribe-then-recheck catches an opening during observer registration")

        service = make()
        service.managedDisabledIDs = [1]
        Hardware.lid = false
        service.restoreDeferredDisplays()
        suite.expect(Hardware.transactions == 0,
                     "an intentionally disabled display without deferred intent remains disabled")
        DispatchQueue.main.async { [weak service] in
            service?.commitDisplayToggle(BrightnessDisplay(id: 1), enabled: true)
        }
        Hardware.lid = true
        DispatchQueue.main.drain()
        suite.expect(service.displayControlFailure == .closedLid && Hardware.transactions == 0
                     && service.deferredRestoration.ids == [1] && Hardware.registrations == 1,
                     "a tap denied by the closed lid says so and is remembered for the lid opening")
        Hardware.lid = false
        Hardware.callback?()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.displayControlFailure == nil
                     && service.deferredRestoration.ids.isEmpty && service.managedDisabledIDs.isEmpty
                     && Hardware.destroyedPorts == 1,
                     "opening the lid finishes the remembered tap and clears its message")
        Hardware.succeeds = false
        service.commitDisplayToggle(BrightnessDisplay(id: 1), enabled: true)
        DispatchQueue.main.drain()
        suite.expect(service.displayControlFailure == .failed && service.deferredRestoration.ids == [1],
                     "an open-lid transaction failure remains generic and stays owed like a closed-lid denial")

        // Issue #4425: macOS refuses to switch the built-in panel back on
        // while the monitor stays connected. The tap is the person's latest
        // word, so the off choice it replaces must not be enforced again.
        func builtInSwitchedOff() -> BrightnessService {
            let service = make()
            Hardware.lid = false
            service.running = true
            service.commitDisplayToggle(BrightnessDisplay(id: 1, isActive: true), enabled: false)
            Hardware.online = [2]
            Hardware.active = [2]
            service.recordDiscoveredTopology(online: [2], active: [2], mirrorSources: [:])
            return service
        }
        service = builtInSwitchedOff()
        Hardware.succeeds = false
        service.commitDisplayToggle(BrightnessDisplay(id: 1), enabled: true)
        DispatchQueue.main.drain()
        suite.expect(service.displayControlFailure == .failed && service.managedDisabledIDs == [1]
                     && UserDefaults.standard.stored == [1] && service.deferredRestoration.ids == [1],
                     "a refused power-on keeps its row and its recovery record, and stays owed")
        // Replugging the monitor brings the panel back without this app.
        Hardware.succeeds = true
        Hardware.configurations = []
        Hardware.online = [1, 2]
        Hardware.active = [1, 2]
        service.screensChanged()
        DispatchQueue.main.drain()
        suite.expect(!Hardware.configurations.contains { $0.id == 1 && !$0.enabled },
                     "a panel macOS returns after a refused power-on is not switched off again")
        service.displaysWillSleep()
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(!Hardware.configurations.contains { !$0.enabled }
                     && Hardware.configurations.contains { $0.id == 1 && $0.enabled }
                     && service.managedDisabledIDs.isEmpty && service.managedDisabledDisplays.isEmpty
                     && service.deferredRestoration.ids.isEmpty && UserDefaults.standard.stored.isEmpty
                     && service.displayControlFailure == nil,
                     "the next wake finishes a refused power-on and retires the saved off choice")

        service = builtInSwitchedOff()
        Hardware.succeeds = false
        service.commitDisplayToggle(BrightnessDisplay(id: 1), enabled: true)
        DispatchQueue.main.drain()
        let attemptsAfterRefusal = Hardware.transactions
        Hardware.callback?()
        service.screensChanged()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == attemptsAfterRefusal,
                     "ordinary power and screen notifications do not loop a refused power-on")
        Hardware.succeeds = true
        service.commitDisplayToggle(BrightnessDisplay(id: 1), enabled: true)
        DispatchQueue.main.drain()
        suite.expect(service.displayControlFailure == nil && service.managedDisabledIDs.isEmpty
                     && service.deferredRestoration.ids.isEmpty && UserDefaults.standard.stored.isEmpty,
                     "a second tap that succeeds clears the refusal and the owed request")

        // This row came from an inactive online monitor, not from the
        // journal of displays switched off here.
        func refusedExternal(lid: Bool? = nil, fingerprint: String = "2:2:2",
                             onSubscribe: (() -> Void)? = nil) -> BrightnessService {
            let service = make()
            service.running = true
            Hardware.lid = lid
            Hardware.active = [1]
            Hardware.fingerprints[2] = fingerprint
            Hardware.onSubscribe = onSubscribe
            service.recordDiscoveredTopology(online: Hardware.online, active: Hardware.active,
                                             mirrorSources: [:], fingerprints: Hardware.fingerprints)
            let row = BrightnessDisplay(id: 2, method: nil, restorationFingerprint: fingerprint)
            service.displays = [row]
            Hardware.succeeds = false
            service.commitDisplayToggle(row, enabled: true)
            Hardware.succeeds = true
            return service
        }

        service = refusedExternal(lid: false) { Hardware.fingerprints[2] = "2:2:3" }
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.deferredRestoration.ids.isEmpty
                     && Hardware.callback == nil,
                     "the immediate open-lid recheck cannot enable another monitor with the same number")

        for replacement in [false, true] {
            service = refusedExternal()
            DispatchQueue.main.drain()
            service.restoreManagedDisplays()
            suite.expect(Hardware.transactions == 1 && service.deferredRestoration.ids == [2]
                         && service.managedDisabledIDs.isEmpty && service.managedDisabledDisplays.isEmpty
                         && UserDefaults.standard.stored.isEmpty && UserDefaults.standard.fingerprints.isEmpty,
                         "a refused external enable does not give stop or quit ownership of the display")
            service.displaysWillSleep()
            service.recordDiscoveredTopology(online: [1], active: [1], mirrorSources: [:])
            if replacement { Hardware.fingerprints[2] = "2:2:3" }
            service.recordDiscoveredTopology(online: Hardware.online, active: Hardware.active,
                                             mirrorSources: [:], fingerprints: Hardware.fingerprints)
            service.displaysWokeUp()
            DispatchQueue.main.drain()
            suite.expect(Hardware.transactions == (replacement ? 1 : 2)
                         && service.deferredRestoration.ids.isEmpty && Hardware.callback == nil,
                         "wake retries the requested monitor alone across a topology gap (replacement \(replacement))")
        }

        service = refusedExternal()
        DispatchQueue.main.drain()
        var wakeLidReads = 0
        Hardware.lidRead = {
            wakeLidReads += 1
            if wakeLidReads == 2 { Hardware.fingerprints[2] = "2:2:3" }
            return nil
        }
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1,
                     "a replacement during the final lid check cannot receive the old wake request")

        service = refusedExternal()
        DispatchQueue.main.drain()
        Hardware.fingerprints[2] = "0:0:0"
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.deferredRestoration.ids == [2],
                     "a transiently unidentified connection must wait for a positive match")
        Hardware.fingerprints[2] = "2:2:2"
        Hardware.succeeds = false
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        Hardware.succeeds = true
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 3 && service.deferredRestoration.ids.isEmpty,
                     "the same identifiable monitor can recover after another refusal")

        service = refusedExternal(fingerprint: "2:2:0")
        DispatchQueue.main.drain()
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.deferredRestoration.ids.isEmpty,
                     "a serial-less monitor accepts the explicit tap only")

        for previouslyManaged in [false, true] {
            service = make()
            Hardware.lid = nil
            Hardware.fingerprints[2] = "0:0:0"
            if previouslyManaged {
                service.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
            }
            Hardware.active = [1]
            let row = service.managedDisabledDisplays[2] ?? BrightnessDisplay(id: 2, method: nil)
            service.displays = [row]
            // The tap waits on the work queue while recovery finishes and
            // the number is assigned to a newly identified connection.
            service.restoreManagedDisplays()
            let before = Hardware.transactions
            Hardware.fingerprints[2] = "2:2:3"
            Hardware.succeeds = false
            service.commitDisplayToggle(row, enabled: true)
            Hardware.succeeds = true
            service.displaysWokeUp()
            DispatchQueue.main.drain()
            suite.expect(Hardware.transactions == before && service.deferredRestoration.ids.isEmpty
                         && service.managedDisabledIDs.isEmpty && UserDefaults.standard.stored.isEmpty,
                         "an unidentified row cannot adopt a new monitor while queued (managed \(previouslyManaged))")
        }

        for returning in ["2:2:2", "2:2:3"] {
            service = refusedExternal()
            DispatchQueue.main.drain()
            Hardware.fingerprints[2] = "2:2:0"
            service.recordDiscoveredTopology(online: Hardware.online, active: Hardware.active,
                                             mirrorSources: [:], fingerprints: Hardware.fingerprints)
            service.displaysWokeUp()
            DispatchQueue.main.drain()
            suite.expect(Hardware.transactions == 1 && service.deferredRestoration.ids == [2],
                         "a missing serial alone cannot authorize or retire an identified request")
            Hardware.fingerprints[2] = returning
            service.displaysWokeUp()
            DispatchQueue.main.drain()
            suite.expect(Hardware.transactions == (returning == "2:2:2" ? 2 : 1)
                         && service.deferredRestoration.ids.isEmpty && Hardware.callback == nil,
                         "a serial returning before the next discovery must match the request (\(returning))")
        }

        for duplicateAtTap in [false, true] {
            service = make()
            service.running = true
            Hardware.lid = nil
            Hardware.active = [1]
            let row = BrightnessDisplay(id: 2, method: nil, restorationFingerprint: "2:2:2")
            service.displays = [row]
            if duplicateAtTap {
                Hardware.online.insert(3)
                Hardware.fingerprints[3] = "2:2:2"
            }
            Hardware.succeeds = false
            service.commitDisplayToggle(row, enabled: true)
            DispatchQueue.main.drain()
            if !duplicateAtTap {
                // This discovery is superseded before its brightness probes finish.
                service.recordDiscoveredTopology(online: [1, 2, 3], active: [1], mirrorSources: [:],
                                                 fingerprints: [2: "2:2:2", 3: "2:2:2"])
            }
            service.recordDiscoveredTopology(online: [1, 2], active: [1], mirrorSources: [:],
                                             fingerprints: [2: "2:2:2"])
            Hardware.online.remove(3)
            Hardware.fingerprints[3] = nil
            Hardware.succeeds = true
            service.displaysWokeUp()
            DispatchQueue.main.drain()
            suite.expect(Hardware.transactions == 1 && service.deferredRestoration.ids.isEmpty,
                         "a duplicate seen only during the tap or discovery cancels retries (tap \(duplicateAtTap))")
            service.commitDisplayToggle(row, enabled: true)
            suite.expect(Hardware.transactions == 2 && service.displayControlFailure == nil,
                         "a fresh explicit tap can still enable the remaining monitor")
        }

        service = refusedExternal()
        DispatchQueue.main.drain()
        Hardware.online.insert(3)
        Hardware.fingerprints[3] = "2:2:2"
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        Hardware.online.remove(3)
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.deferredRestoration.ids.isEmpty,
                     "a shared serial cannot authorize a retry even after one monitor leaves")

        service = refusedExternal()
        DispatchQueue.main.drain()
        service.recordDiscoveredTopology(online: [1, 2], active: [1], mirrorSources: [:],
                                         fingerprints: [2: "2:2:3"])
        Hardware.fingerprints[2] = "0:0:0"
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.deferredRestoration.ids.isEmpty,
                     "a discovered replacement retires the request even if its connection goes quiet")

        service = refusedExternal()
        DispatchQueue.main.drain()
        _ = service.backlights.discover([2: "2:2:2", 3: "2:2:2"])
        _ = service.backlights.discover([2: "2:2:2"])
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.deferredRestoration.ids.isEmpty,
                     "a previously observed serial collision still blocks an automatic enable")

        service = refusedExternal()
        DispatchQueue.main.drain()
        Hardware.active.insert(2)
        Hardware.fingerprints[2] = "2:2:3"
        service.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
        Hardware.active.remove(2)
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 2 && Hardware.configurations.last?.enabled == false
                     && service.deferredRestoration.ids.isEmpty && UserDefaults.standard.stored == [2]
                     && UserDefaults.standard.fingerprints["2"] == "2:2:3",
                     "a new explicit disable supersedes the previous monitor's retry")

        service = make()
        service.managedDisabledIDs = [1, 2]
        service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
        service.managedDisabledDisplays[2] = BrightnessDisplay(id: 2, restorationFingerprint: "2:2:2")
        service.commitDisplayToggle(BrightnessDisplay(id: 1), enabled: true)
        DispatchQueue.main.drain()
        recoverHeadless(service)
        DispatchQueue.main.drain()
        suite.expect(service.deferredRestoration.ids == [1] && service.managedDisabledIDs == [1]
                     && Hardware.transactions == 1 && Hardware.destroyedPorts == 0,
                     "a remembered tap outlives a headless recovery that brought another display back")
        Hardware.lid = false
        service.restoreDeferredDisplays()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 2 && service.deferredRestoration.ids.isEmpty
                     && service.managedDisabledIDs.isEmpty,
                     "opening the lid then finishes the tap as well")

        service = make()
        UserDefaults.standard.stored = [1]
        service.restoreDisplaysLeftOff()
        Hardware.lid = false
        service.commitDisplayToggle(BrightnessDisplay(id: 1, isActive: true), enabled: false)
        DispatchQueue.main.drain()
        suite.expect(service.deferredRestoration.ids.isEmpty && Hardware.transactions == 1
                     && Hardware.destroyedPorts == 1 && service.managedDisabledIDs == [1],
                     "new explicit disable cancels older deferred recovery before queued recheck")

        for initialFailure in [BrightnessService.DisplayControlFailure.failed, .closedLid] {
            service = make()
            UserDefaults.standard.stored = [1]
            service.managedDisabledIDs = [1]
            service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
            service.restoreDisplaysLeftOff()
            DispatchQueue.main.drain()
            Hardware.lid = initialFailure == .closedLid
            Hardware.succeeds = false
            service.commitDisplayToggle(BrightnessDisplay(id: 1), enabled: true)
            DispatchQueue.main.drain()
            suite.expect(service.displayControlFailure == initialFailure,
                         "production manual completion publishes the actual failure")
            Hardware.lid = true
            service.restoreDeferredDisplays()
            Hardware.lid = false
            service.restoreDeferredDisplays()
            DispatchQueue.main.drain()
            suite.expect(service.displayControlFailure == initialFailure
                         && UserDefaults.standard.stored == [1],
                         "failed deferred restoration preserves the existing error and recovery intent")
            Hardware.lid = true
            service.restoreDeferredDisplays()
            Hardware.lid = false
            Hardware.succeeds = true
            service.restoreDeferredDisplays()
            DispatchQueue.main.drain()
            suite.expect(service.displayControlFailure == nil && UserDefaults.standard.stored.isEmpty,
                         "successful deferred restoration clears generic and closed-lid errors")
        }

        service = make()
        service.managedDisabledIDs = [1]
        service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
        recoverHeadless(service)
        DispatchQueue.main.drain()
        suite.expect(service.displayControlFailure == .closedLid,
                     "headless restoration preserves the closed-lid denial reason")
        Hardware.lid = false
        Hardware.callback?()
        DispatchQueue.main.drain()
        suite.expect(service.displayControlFailure == nil,
                     "successful headless deferred recovery removes its panel error")

        service = make()
        service.managedDisabledIDs = [1, 2]
        service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
        service.managedDisabledDisplays[2] = BrightnessDisplay(id: 2, restorationFingerprint: "2:2:2")
        recoverHeadless(service)
        DispatchQueue.main.drain()
        suite.expect(service.deferredRestoration.ids.isEmpty && service.managedDisabledIDs == [1]
                     && Hardware.destroyedPorts == 1,
                     "headless success cancels only the newly queued closed-lid candidate")
        Hardware.lid = false
        service.restoreDeferredDisplays()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.deferredRestoration.ids.isEmpty,
                     "superseded headless intent does not restore another display after lid opening")

        service = make()
        UserDefaults.standard.stored = [1]
        service.managedDisabledIDs = [1, 2]
        service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
        service.managedDisabledDisplays[2] = BrightnessDisplay(id: 2, restorationFingerprint: "2:2:2")
        service.restoreDisplaysLeftOff()
        DispatchQueue.main.drain()
        recoverHeadless(service)
        DispatchQueue.main.drain()
        suite.expect(service.deferredRestoration.ids == [1],
                     "headless success preserves an independently owed restoration")
        Hardware.lid = false
        service.restoreDeferredDisplays()
        DispatchQueue.main.drain()
        suite.expect(service.deferredRestoration.ids.isEmpty && Hardware.transactions == 2,
                     "independent deferred restoration still completes after headless success")

        service = make()
        service.managedDisabledIDs = [1, 2]
        service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
        service.managedDisabledDisplays[2] = BrightnessDisplay(id: 2, restorationFingerprint: "2:2:2")
        Hardware.succeeds = false
        recoverHeadless(service)
        DispatchQueue.main.drain()
        Hardware.succeeds = true
        recoverHeadless(service)
        DispatchQueue.main.drain()
        suite.expect(service.deferredRestoration.ids.isEmpty,
                     "repeated headless attempts retain ownership until a later external success")

        service = make()
        service.managedDisabledIDs = [1, 2]
        service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
        service.managedDisabledDisplays[2] = BrightnessDisplay(id: 2, restorationFingerprint: "2:2:2")
        Hardware.succeeds = false
        recoverHeadless(service)
        DispatchQueue.main.drain()
        Hardware.lid = false
        service.restoreManagedDisplays()
        DispatchQueue.main.drain()
        Hardware.lid = true
        Hardware.succeeds = true
        recoverHeadless(service)
        DispatchQueue.main.drain()
        suite.expect(service.deferredRestoration.ids == [1],
                     "a failed restore-all request promotes prior headless intent")

        service = make()
        UserDefaults.standard.stored = [1, 2]
        service.managedDisabledIDs = [1, 2]
        service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
        service.managedDisabledDisplays[2] = BrightnessDisplay(id: 2, restorationFingerprint: "2:2:2")
        Hardware.succeeds = false
        recoverHeadless(service)
        DispatchQueue.main.drain()
        suite.expect(service.deferredRestoration.ids == [1],
                     "failed headless round keeps the closed internal request queued")
        var retryReads = [false, true]
        Hardware.lidRead = { retryReads.isEmpty ? true : retryReads.removeFirst() }
        service.restoreDeferredDisplays()
        Hardware.lidRead = nil
        Hardware.lid = true
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.deferredRestoration.ids == [1],
                     "a deferred retry that closes at the transaction keeps headless ownership")
        Hardware.lid = true
        Hardware.succeeds = true
        recoverHeadless(service)
        DispatchQueue.main.drain()
        suite.expect(service.deferredRestoration.ids.isEmpty && service.managedDisabledIDs == [1]
                     && UserDefaults.standard.stored == [1] && Hardware.destroyedPorts == 1,
                     "later external headless success cancels only the internal headless request: ids=\(service.deferredRestoration.ids) managed=\(service.managedDisabledIDs) stored=\(UserDefaults.standard.stored) destroyed=\(Hardware.destroyedPorts)")
        Hardware.lid = false
        service.restoreDeferredDisplays()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 2 && UserDefaults.standard.stored == [1],
                     "opening after cancellation does not enable the internal display: transactions=\(Hardware.transactions) stored=\(UserDefaults.standard.stored)")

        service = make()
        service.managedDisabledIDs = [1, 2]
        service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
        service.managedDisabledDisplays[2] = BrightnessDisplay(id: 2, restorationFingerprint: "2:2:2")
        var lidReads = [true, false, true]
        Hardware.lidRead = { lidReads.isEmpty ? true : lidReads.removeFirst() }
        recoverHeadless(service)
        DispatchQueue.main.drain()
        suite.expect(service.deferredRestoration.ids.isEmpty,
                     "headless candidate retry uses the shared transaction-time lid result")
        Hardware.lid = false
        service.restoreDeferredDisplays()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1,
                     "opening after a successful external headless recovery does not enable the internal display")

        service = make()
        UserDefaults.standard.stored = [1]
        service.restoreDisplaysLeftOff()
        service.commitDisplayToggle(BrightnessDisplay(id: 1), enabled: true)
        Hardware.lid = false
        DispatchQueue.main.drain()
        suite.expect(service.displayControlFailure == nil && Hardware.transactions == 1,
                     "queued manual completion cannot republish denial after earlier queued recovery succeeds")

        for startup in [true, false] {
            service = make()
            service.commitDisplayToggle(BrightnessDisplay(id: 1), enabled: true)
            UserDefaults.standard.stored = [1]
            service.managedDisabledIDs = [1]
            service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
            Hardware.lid = false
            if startup { service.restoreDisplaysLeftOff() } else { service.restoreManagedDisplays() }
            DispatchQueue.main.drain()
            suite.expect(service.displayControlFailure == nil && UserDefaults.standard.stored.isEmpty,
                         "startup and feature-stop success share restoration error cleanup")
        }

        service = make()
        service.managedDisabledIDs = [1, 2]
        service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
        service.managedDisabledDisplays[2] = BrightnessDisplay(id: 2, restorationFingerprint: "2:2:2")
        Hardware.succeeds = false
        recoverHeadless(service)
        DispatchQueue.main.drain()
        suite.expect(service.displayControlFailure == .failed,
                     "a genuine headless transaction failure is not mislabeled as a closed-lid denial")

        service = make()
        Hardware.lid = false
        service.running = true
        service.displays = [BrightnessDisplay(id: 1, isActive: true),
                            BrightnessDisplay(id: 2, isActive: true)]
        Hardware.callback = {
            suite.expect(UserDefaults.standard.fingerprints["2"] == "2:2:2"
                         && UserDefaults.standard.stored == [2],
                         "the original display identity reaches preferences before the disable transaction")
            Hardware.fingerprints[2] = "0:0:0"
        }
        service.commitDisplayToggle(service.displays[1], enabled: false)
        Hardware.callback = nil
        suite.expect(service.managedDisabledDisplays[2]?.restorationFingerprint == "2:2:2",
                     "the disabled monitor's identity is captured before its connection disappears")
        service.recordDiscoveredTopology(online: [1], active: [1, 2], mirrorSources: [:])
        Hardware.fingerprints[2] = "2:2:2"
        service.recordDiscoveredTopology(online: [1, 2], active: [1, 2], mirrorSources: [:],
                                        fingerprints: [2: "2:2:2"])
        service.recordDiscoveredTopology(online: [1], active: [1], mirrorSources: [:])
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(service.managedDisabledIDs == [2]
                     && service.managedDisabledDisplays[2]?.isActive == false
                     && UserDefaults.standard.stored == [2] && Hardware.transactions == 2
                     && Hardware.configurations.last?.enabled == false,
                     "waking reapplies an intentionally disabled monitor's state and preserves its recovery row")
        service.commitDisplayToggle(service.displays[1], enabled: true)
        DispatchQueue.main.drain()
        suite.expect(service.managedDisabledIDs.isEmpty && service.managedDisabledDisplays.isEmpty
                     && UserDefaults.standard.stored.isEmpty && Hardware.transactions == 3,
                     "an explicit successful enable retires the preserved monitor row")

        service = make()
        Hardware.lid = false
        Hardware.succeeds = false
        UserDefaults.standard.stored = [2]
        UserDefaults.standard.fingerprints = ["2": "2:2:2"]
        service.restoreDisplaysLeftOff()
        DispatchQueue.main.drain()
        suite.expect(service.managedDisabledIDs == [2]
                     && service.managedDisabledDisplays[2]?.isActive == false
                     && service.managedDisabledDisplays[2]?.method == nil
                     && service.deferredRestoration.ids == [2] && service.wakeObserversInstalled,
                     "failed startup recreates the external monitor row and keeps wake recovery with display control off")
        let attemptsAfterStartup = Hardware.transactions
        Hardware.callback?()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == attemptsAfterStartup,
                     "ordinary IOKit callbacks do not loop a failed external restoration")
        service.displaysWokeUp()
        service.displaysWokeUp()
        suite.expect(Hardware.transactions == attemptsAfterStartup,
                     "wake restoration waits for connections to settle")
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == attemptsAfterStartup + 1
                     && service.deferredRestoration.ids == [2]
                     && UserDefaults.standard.stored == [2] && service.wakeObserversInstalled,
                     "paired wake notifications make one retry and a failure retains recovery")
        Hardware.succeeds = true
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == attemptsAfterStartup + 2
                     && service.managedDisabledIDs.isEmpty && service.managedDisabledDisplays.isEmpty
                     && service.deferredRestoration.ids.isEmpty && UserDefaults.standard.stored.isEmpty
                     && !service.wakeObserversInstalled && Hardware.destroyedPorts == 1,
                     "a later wake restores the monitor and releases observers while display control stays off")

        service = make()
        UserDefaults.standard.stored = [1]
        service.restoreDisplaysLeftOff()
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 0 && service.deferredRestoration.ids == [1]
                     && service.managedDisabledDisplays[1]?.isActive == false,
                     "wake recovery never enables the built-in panel behind a closed lid")
        Hardware.lid = false
        Hardware.callback?()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.managedDisabledIDs.isEmpty
                     && service.managedDisabledDisplays.isEmpty && !service.wakeObserversInstalled,
                     "opening the lid restores the recreated startup row and releases wake observation")

        service = make()
        Hardware.lid = false
        Hardware.succeeds = false
        UserDefaults.standard.stored = [2]
        UserDefaults.standard.fingerprints = ["2": "2:2:2"]
        service.restoreDisplaysLeftOff()
        DispatchQueue.main.drain()
        service.displaysWokeUp()
        let attemptsBeforeDisable = Hardware.transactions
        Hardware.succeeds = true
        service.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == attemptsBeforeDisable + 1
                     && service.deferredRestoration.ids.isEmpty
                     && service.managedDisabledIDs == [2] && UserDefaults.standard.stored == [2],
                     "an explicit disable cancels a pending wake enable and keeps the monitor off")

        service = make()
        Hardware.lid = false
        service.displays = [BrightnessDisplay(id: 2, isActive: true)]
        service.commitDisplayToggle(service.displays[0], enabled: false)
        Hardware.fingerprints[2] = "3:3:3"
        service.recordDiscoveredTopology(online: [1, 2], active: [1, 2], mirrorSources: [:],
                                        fingerprints: [2: "3:3:3"])
        // The replacement is turned off elsewhere before queued cleanup runs,
        // so live identity reads no longer identify it.
        Hardware.fingerprints[2] = "0:0:0"
        service.restoreManagedDisplays()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.managedDisabledIDs.isEmpty
                     && service.managedDisabledDisplays.isEmpty && UserDefaults.standard.stored.isEmpty
                     && service.deferredRestoration.ids.isEmpty,
                     "a replacement monitor is never enabled when it inherits a disabled display id, even across a connection gap")

        service = make()
        Hardware.lid = false
        service.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
        Hardware.fingerprints[2] = "3:3:3"
        service.recordDiscoveredTopology(online: [1, 2], active: [1, 2], mirrorSources: [:],
                                        fingerprints: [2: "3:3:3"])
        service.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
        DispatchQueue.main.drain()
        suite.expect(service.managedDisabledIDs == [2] && UserDefaults.standard.stored == [2]
                     && service.managedDisabledDisplays[2]?.restorationFingerprint == "3:3:3",
                     "queued replacement cleanup preserves a newer explicit disable of the new monitor")
        service.restoreManagedDisplays()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 3 && service.managedDisabledIDs.isEmpty,
                     "the new monitor can be restored when this app explicitly disabled it")

        service = make()
        Hardware.lid = false
        service.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
        Hardware.fingerprints[2] = "3:3:3"
        recoverHeadless(service)
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 1 && service.managedDisabledIDs.isEmpty
                     && UserDefaults.standard.stored.isEmpty,
                     "headless recovery rechecks physical identity before enabling a display")

        service = make()
        Hardware.lid = false
        Hardware.succeeds = false
        UserDefaults.standard.stored = [2]
        UserDefaults.standard.fingerprints = ["2": "2:2:2"]
        service.restoreDisplaysLeftOff()
        DispatchQueue.main.drain()
        let attemptsBeforeReplacement = Hardware.transactions
        Hardware.fingerprints[2] = "3:3:3"
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == attemptsBeforeReplacement
                     && service.managedDisabledIDs.isEmpty && service.managedDisabledDisplays.isEmpty
                     && service.deferredRestoration.ids.isEmpty && UserDefaults.standard.stored.isEmpty
                     && !service.wakeObserversInstalled,
                     "wake recovery discards replaced startup intent without configuring the new monitor")

        service = make()
        BrightnessService.rememberDisplaySwitchedOff(1, fingerprint: "1:1:1")
        BrightnessService.rememberDisplaySwitchedOff(2, fingerprint: "2:2:2")
        BrightnessService.rememberDisplaySwitchedOff(2, fingerprint: "3:3:3")
        suite.expect(UserDefaults.standard.stored == [1, 2]
                     && UserDefaults.standard.fingerprints == ["1": "1:1:1", "2": "3:3:3"],
                     "the legacy id list stays readable and a newer explicit disable updates its saved identity")
        BrightnessService.forgetDisplaySwitchedOff(2)
        suite.expect(UserDefaults.standard.stored == [1]
                     && UserDefaults.standard.fingerprints == ["1": "1:1:1"],
                     "forgetting one recovery preserves another monitor's record and identity")
        BrightnessService.forgetDisplaySwitchedOff(1)
        suite.expect(UserDefaults.standard.stored.isEmpty && UserDefaults.standard.fingerprints.isEmpty,
                     "successful recovery clears both machine repair records")

        for returningFingerprint in ["2:2:2", "3:3:3"] {
            service = make()
            Hardware.lid = false
            service.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
            let savedDefaults = UserDefaults.standard
            service = make()
            UserDefaults.standard = savedDefaults
            Hardware.lid = false
            // An empty connection names no monitor and cannot be switched on.
            Hardware.fingerprints[2] = "0:0:0"
            Hardware.succeeds = false
            service.restoreDisplaysLeftOff()
            DispatchQueue.main.drain()
            suite.expect(service.managedDisabledDisplays[2]?.restorationFingerprint == "2:2:2"
                         && service.deferredRestoration.ids == [2] && UserDefaults.standard.stored == [2],
                         "relaunch with an absent monitor keeps its saved identity and recovery when switching it on fails")
            let attemptsWhileAbsent = Hardware.transactions
            Hardware.fingerprints[2] = returningFingerprint
            Hardware.succeeds = true
            service.displaysWokeUp()
            DispatchQueue.main.drain()
            suite.expect(Hardware.transactions == attemptsWhileAbsent + (returningFingerprint == "2:2:2" ? 1 : 0)
                         && service.managedDisabledIDs.isEmpty && service.managedDisabledDisplays.isEmpty
                         && service.deferredRestoration.ids.isEmpty && UserDefaults.standard.stored.isEmpty
                         && UserDefaults.standard.fingerprints.isEmpty && !service.wakeObserversInstalled,
                         "wake restores only the original monitor and retires a replacement without enabling it")
        }

        service = make()
        Hardware.lid = false
        Hardware.succeeds = false
        UserDefaults.standard.stored = [2]
        Hardware.fingerprints[2] = "0:0:0"
        service.restoreDisplaysLeftOff()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions > 0 && UserDefaults.standard.stored == [2]
                     && service.deferredRestoration.ids == [2]
                     && service.managedDisabledDisplays[2]?.restorationFingerprint == nil,
                     "a legacy record without an identity is still switched on by number and kept when that fails")
        let attemptsBeforeManual = Hardware.transactions
        Hardware.succeeds = true
        service.displays = [service.managedDisabledDisplays[2] ?? BrightnessDisplay(id: 2)]
        service.commitDisplayToggle(service.displays[0], enabled: true)
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == attemptsBeforeManual + 1 && service.managedDisabledIDs.isEmpty
                     && UserDefaults.standard.stored.isEmpty && UserDefaults.standard.fingerprints.isEmpty,
                     "a legacy external record still offers explicit power-on recovery")

        for headless in [false, true] {
            service = make()
            Hardware.lid = false
            service.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
            // A monitor that is off can read like an empty connection.
            Hardware.fingerprints[2] = "0:0:0"
            if headless {
                recoverHeadless(service)
            } else {
                service.restoreManagedDisplays()
            }
            DispatchQueue.main.drain()
            suite.expect(Hardware.transactions == 2 && service.managedDisabledIDs.isEmpty
                         && UserDefaults.standard.stored.isEmpty,
                         "a disabled monitor that reports no identity still comes back when display control stops, the app quits or no screen is left")
        }

        // CoreGraphics answers all ones for a number no display uses, such as
        // while a monitor's connection is down, and the unknown vendor for a
        // monitor IOKit cannot identify. Neither names another monitor.
        for unknown in ["4294967295:4294967295:4294967295", "1970170734:0:0"] {
            service = make()
            Hardware.lid = false
            service.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
            Hardware.fingerprints[2] = unknown
            Hardware.succeeds = false
            recoverHeadless(service)
            DispatchQueue.main.drain()
            service.commitDisplayToggle(service.managedDisabledDisplays[2] ?? BrightnessDisplay(id: 2), enabled: true)
            DispatchQueue.main.drain()
            suite.expect(service.managedDisabledIDs == [2] && UserDefaults.standard.stored == [2]
                         && UserDefaults.standard.fingerprints == ["2": "2:2:2"],
                         "a display number that reads \(unknown) never retires the saved row and recovery")
        }

        // The built-in's number never passes to another monitor, so an odd
        // reading while it is off cannot retire its row or its recovery.
        service = make()
        Hardware.lid = false
        service.commitDisplayToggle(BrightnessDisplay(id: 1, isActive: true), enabled: false)
        Hardware.fingerprints[1] = "9:9:9"
        service.restoreManagedDisplays()
        DispatchQueue.main.drain()
        suite.expect(Hardware.transactions == 2 && service.managedDisabledIDs.isEmpty
                     && UserDefaults.standard.stored.isEmpty && UserDefaults.standard.fingerprints.isEmpty,
                     "the built-in display comes back even when it reads as another monitor while off")

        func externalSwitchedOff() -> BrightnessService {
            let service = make()
            Hardware.lid = false
            service.running = true
            service.commitDisplayToggle(BrightnessDisplay(id: 2, isActive: true), enabled: false)
            Hardware.online = [1]
            Hardware.active = [1]
            service.recordDiscoveredTopology(online: [1], active: [1], mirrorSources: [:])
            Hardware.configurations = []
            return service
        }

        for headless in [false, true] {
            service = externalSwitchedOff()
            Hardware.lid = nil
            if !headless {
                Hardware.succeeds = false
                service.commitDisplayToggle(service.managedDisabledDisplays[2] ?? BrightnessDisplay(id: 2), enabled: true)
                DispatchQueue.main.drain()
                Hardware.succeeds = true
                Hardware.configurations = []
            }
            var reads = 0
            Hardware.lidRead = {
                reads += 1
                if reads == (headless ? 1 : 2) { Hardware.fingerprints[2] = "2:2:3" }
                return nil
            }
            if headless { recoverHeadless(service) } else { service.displaysWokeUp() }
            DispatchQueue.main.drain()
            suite.expect(Hardware.configurations.isEmpty && service.managedDisabledIDs.isEmpty
                         && service.deferredRestoration.ids.isEmpty && UserDefaults.standard.stored.isEmpty,
                         "the final lid read cannot transfer managed recovery to another monitor (headless \(headless))")
        }

        // Closing the lid may report an empty topology before the workspace
        // sleep notification arrives. It must not steal the monitor's input.
        service = externalSwitchedOff()
        Hardware.lid = true
        Hardware.online = []
        Hardware.active = []
        service.screensChanged()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.isEmpty && service.managedDisabledIDs == [2]
                     && UserDefaults.standard.stored == [2],
                     "closing the lid with no drawable screens keeps the external monitor disabled")

        service = externalSwitchedOff()
        Hardware.online = []
        Hardware.active = []
        service.screensChanged()
        service.displaysWillSleep()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.isEmpty && service.rebuildDebounce == nil
                     && service.displayPowerIsSuspended && service.managedDisabledIDs == [2],
                     "sleep cancels a queued topology recovery before it enables a monitor")
        suite.expect(!service.restoreManagedDisplayIfHeadless(drawableDisplayIDs: []),
                     "headless recovery is refused while displays are sleeping")

        service = externalSwitchedOff()
        Hardware.online = []
        Hardware.active = []
        _ = service.restoreManagedDisplayIfHeadless(drawableDisplayIDs: [])
        suite.expect(service.pendingDisplayIDs == [2], "headless recovery is queued before the sleep race")
        service.displaysWillSleep()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.isEmpty && service.pendingDisplayIDs.isEmpty
                     && UserDefaults.standard.stored == [2],
                     "sleep also cancels a headless enable already queued for the main thread")

        for closingLid in [false, true] {
            service = externalSwitchedOff()
            Hardware.online = []
            Hardware.active = []
            _ = service.restoreManagedDisplayIfHeadless(drawableDisplayIDs: [])
            if closingLid {
                Hardware.lid = true
            } else {
                Hardware.online = [1]
                Hardware.active = [1]
            }
            DispatchQueue.main.drain()
            suite.expect(Hardware.configurations.isEmpty && service.pendingDisplayIDs.isEmpty
                         && UserDefaults.standard.stored == [2],
                         "queued headless recovery rechecks the lid and returning displays before enabling: \(closingLid)")
        }

        service = externalSwitchedOff()
        Hardware.online = []
        Hardware.active = []
        _ = service.restoreManagedDisplayIfHeadless(drawableDisplayIDs: [])
        service.commitDisplayToggle(BrightnessDisplay(id: 2), enabled: true)
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.count == 1 && service.displayControlFailure == nil
                     && service.pendingDisplayIDs.isEmpty && service.managedDisabledIDs.isEmpty,
                     "a queued headless request cannot re-enable a monitor after explicit enable retired its ownership")

        service = externalSwitchedOff()
        service.displaysWillSleep()
        Hardware.session = ["CGSSessionScreenIsLocked": true]
        Hardware.online = [1, 2]
        Hardware.active = [1, 2]
        let beforeWake = service.refreshes
        service.displaysWokeUp()
        service.displaysWokeUp()
        service.screensChanged()
        suite.expect(Hardware.configurations.isEmpty && service.displayPowerIsSuspended,
                     "paired wake and screen notifications wait for the connection settle window")
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.count == 1
                     && Hardware.configurations.first?.id == 2
                     && Hardware.configurations.first?.enabled == false
                     && service.refreshes == beforeWake + 1
                     && !service.displayPowerIsSuspended && service.wakeRebuild == nil
                     && service.managedDisabledIDs == [2] && UserDefaults.standard.stored == [2],
                     "one settled wake disables the returned external monitor once even while locked")

        service = externalSwitchedOff()
        service.displaysWokeUp()
        service.displaysWillSleep()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.isEmpty && service.displayPowerIsSuspended,
                     "another sleep cancels a pending wake pass")

        service = externalSwitchedOff()
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        Hardware.online = [1, 2]
        Hardware.active = [1, 2]
        service.screensChanged()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.count == 1 && Hardware.configurations.first?.enabled == false,
                     "a disabled monitor returning after the wake settle window is switched off on discovery")

        service = externalSwitchedOff()
        Hardware.online = [1, 2]
        Hardware.active = [1, 2]
        service.recordDiscoveredTopology(online: [1, 2], active: [1, 2], mirrorSources: [:])
        service.screensChanged()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.count == 1 && Hardware.configurations.first?.enabled == false,
                     "an already cached active topology does not hide a monitor that should remain off")

        service = externalSwitchedOff()
        service.screensChanged()
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(service.rebuildDebounce == nil, "wake releases any pending screen debounce")
        Hardware.online = [1, 2]
        Hardware.active = [1, 2]
        service.screensChanged()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.count == 1,
                     "a screen change after a wake/debounce race still enforces the saved off choice")

        service = make()
        service.running = true
        Hardware.lid = false
        service.commitDisplayToggle(BrightnessDisplay(id: 1, isActive: true), enabled: false)
        Hardware.configurations = []
        let unlockCenter = NotificationCenter()
        let unlockObserver = service.observeScreenUnlock(in: unlockCenter)
        let unlock = Notification.Name("com.apple.screenIsUnlocked")
        Hardware.session = ["CGSSessionScreenIsLocked": true]
        service.displaysWillSleep()
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.isEmpty && service.managedDisabledIDs == [1]
                     && UserDefaults.standard.stored == [1],
                     "a locked wake with both displays active keeps the built-in panel up and its off choice saved")
        service.recordDiscoveredTopology(online: [1, 2], active: [1, 2], mirrorSources: [:])
        service.screensChanged()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.isEmpty, "later screen notifications also leave the lock screen up")

        Hardware.session = [:]
        unlockCenter.post(name: unlock, object: nil)
        Hardware.online = [1]
        Hardware.active = [1]
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.isEmpty, "unplugging HDMI before the unlock retry keeps the last panel up")

        Hardware.online = [1, 2]
        Hardware.active = [1, 2]
        Hardware.session = nil
        service.screensChanged()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.isEmpty, "an unreadable session cannot authorize an automatic panel disable")
        Hardware.session = [:]
        unlockCenter.post(name: unlock, object: nil)
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.count == 1 && Hardware.configurations.first?.id == 1
                     && Hardware.configurations.first?.enabled == false && UserDefaults.standard.stored == [1],
                     "unlock alone reapplies the built-in off choice with another drawable display")
        unlockCenter.removeObserver(unlockObserver)

        Hardware.configurations = []
        Hardware.session = ["CGSSessionScreenIsLocked": true]
        service.displaysWillSleep()
        Hardware.online = []
        Hardware.active = []
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.count == 1 && Hardware.configurations.first?.id == 1
                     && Hardware.configurations.first?.enabled == true
                     && service.managedDisabledIDs.isEmpty && UserDefaults.standard.stored.isEmpty,
                     "a locked wake restores the disabled built-in panel if its external monitor was unplugged during sleep")

        service = externalSwitchedOff()
        Hardware.online = [2]
        Hardware.active = [2]
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.isEmpty && UserDefaults.standard.stored == [2],
                     "reapplying an off choice never disables the last drawable display")

        for fingerprint in ["0:0:0", "3:3:3"] {
            service = externalSwitchedOff()
            Hardware.online = [1, 2]
            Hardware.active = [1, 2]
            Hardware.fingerprints[2] = fingerprint
            service.displaysWokeUp()
            DispatchQueue.main.drain()
            suite.expect(Hardware.configurations.isEmpty,
                         "wake never disables a monitor with an unknown or replaced identity: \(fingerprint)")
        }

        service = externalSwitchedOff()
        service.displaysWokeUp()
        service.commitDisplayToggle(BrightnessDisplay(id: 2), enabled: true)
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.count == 1 && Hardware.configurations.first?.enabled == true
                     && service.managedDisabledIDs.isEmpty && UserDefaults.standard.stored.isEmpty,
                     "an explicit enable during wake cancels the saved off choice")

        service = externalSwitchedOff()
        Hardware.online = [1, 2]
        Hardware.active = [1, 2]
        Hardware.succeeds = false
        service.displaysWokeUp()
        DispatchQueue.main.drain()
        suite.expect(service.managedDisabledIDs == [2] && UserDefaults.standard.stored == [2],
                     "a failed wake disable keeps its journal for a later retry")
        Hardware.succeeds = true
        service.screensChanged()
        DispatchQueue.main.drain()
        suite.expect(Hardware.configurations.count == 2 && Hardware.configurations.last?.enabled == false,
                     "a later topology notification retries a failed wake disable")

        service = externalSwitchedOff()
        service.managedDisabledIDs.insert(1)
        service.managedDisabledDisplays[1] = BrightnessDisplay(id: 1)
        Hardware.online = [1, 2]
        Hardware.active = [1, 2]
        Hardware.callback = { Hardware.active = [2] }
        _ = service.reapplyManagedDisplayDisables()
        Hardware.callback = nil
        suite.expect(Hardware.configurations.count == 1 && Hardware.configurations.first?.id == 1,
                     "each automatic disable rechecks the remaining displays before the next transaction")

        // Measured with a MacBook panel (1) mirroring a monitor (2): the
        // participating set is the same extended or mirrored, and only the
        // mirror map tells the two apart. Each switch resets gamma, so a
        // software dim is lost unless the switch triggers a rebuild.
        service = make()
        service.running = true
        service.recordDiscoveredTopology(online: [1, 2, 3], active: [1, 2, 3], mirrorSources: [:])
        Hardware.online = [1, 2, 3]
        Hardware.active = [1, 2, 3]
        Hardware.mirrorSources = [1: 2]
        service.screensChanged()
        DispatchQueue.main.drain()
        suite.expect(service.refreshes == 1, "starting to mirror a display rebuilds its routes")
        service.recordDiscoveredTopology(online: [1, 2, 3], active: [1, 2, 3], mirrorSources: [1: 2])
        Hardware.mirrorSources = [:]
        service.screensChanged()
        DispatchQueue.main.drain()
        suite.expect(service.refreshes == 2, "stopping a mirror rebuilds its routes")
        service.recordDiscoveredTopology(online: [1, 2, 3], active: [1, 2, 3], mirrorSources: [:])
        service.screensChanged()
        DispatchQueue.main.drain()
        suite.expect(service.refreshes == 2, "a notification with an unchanged layout does not rebuild")

        let rawModes: [BrightnessSupport.DisplayModeOption] = [
            BrightnessSupport.DisplayModeOption(
                id: 10, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080,
                refreshRate: 60.0, isNative: false),
            BrightnessSupport.DisplayModeOption(
                id: 11, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160,
                refreshRate: 59.94, isNative: false),
            BrightnessSupport.DisplayModeOption(
                id: 12, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160,
                refreshRate: 60.0, isNative: true),
            BrightnessSupport.DisplayModeOption(
                id: 13, width: 2560, height: 1440, pixelWidth: 5120, pixelHeight: 2880,
                refreshRate: 120.0, isNative: false),
            BrightnessSupport.DisplayModeOption(
                id: 14, width: 2560, height: 1440, pixelWidth: 5120, pixelHeight: 2880,
                refreshRate: 60.0, isNative: false),
            BrightnessSupport.DisplayModeOption(
                id: 15, width: 1280, height: 720, pixelWidth: 1280, pixelHeight: 720,
                refreshRate: 60.0, isNative: false, isInterlaced: true),
            BrightnessSupport.DisplayModeOption(
                id: 16, width: 1024, height: 768, pixelWidth: 1024, pixelHeight: 768,
                refreshRate: 60.0, isNative: false, isStretched: true),
            BrightnessSupport.DisplayModeOption(
                id: 17, width: 800, height: 600, pixelWidth: 800, pixelHeight: 600,
                refreshRate: 60.0, isNative: false, isDesktopUsable: false),
            BrightnessSupport.DisplayModeOption(
                id: 18, width: 2560, height: 1440, pixelWidth: 2560, pixelHeight: 1440,
                refreshRate: 120.0, isNative: false),
        ]
        let filteredModes = BrightnessSupport.availableDisplayModes(from: rawModes, currentModeID: 11)
        suite.expect(filteredModes.map(\.id) == [13, 14, 18, 12, 11, 10],
                     "display modes filter non-desktop/interlaced/stretched entries and sort by resolution, HiDPI, and refresh rate")
        suite.expect(filteredModes.contains { $0.id == 11 } && filteredModes.contains { $0.id == 12 },
                     "59.94 Hz and 60 Hz at the same size and density stay two choices")
        let duplicates = [
            BrightnessSupport.DisplayModeOption(id: 20, width: 1920, height: 1080, pixelWidth: 3840,
                                                pixelHeight: 2160, refreshRate: 60.0, isNative: false),
            BrightnessSupport.DisplayModeOption(id: 21, width: 1920, height: 1080, pixelWidth: 3840,
                                                pixelHeight: 2160, refreshRate: 60.0, isNative: true),
        ]
        suite.expect(BrightnessSupport.availableDisplayModes(from: duplicates, currentModeID: nil).map(\.id) == [21]
                     && BrightnessSupport.availableDisplayModes(from: duplicates, currentModeID: 20).map(\.id) == [20],
                     "true duplicates collapse to the native-flagged mode unless the other one is active")
        let keepCurrentStretched = BrightnessSupport.availableDisplayModes(from: rawModes, currentModeID: 16)
        suite.expect(keepCurrentStretched.contains(where: { $0.id == 16 })
                     && BrightnessSupport.resolvedSelectedModeID(currentModeID: 16, availableModes: keepCurrentStretched) == 16,
                     "the currently active display mode stays selectable even if flagged stretched")
        let unsafe = [
            BrightnessSupport.DisplayModeOption(id: 30, width: 2560, height: 1440, pixelWidth: 2560,
                                                pixelHeight: 1440, refreshRate: 144.0, isNative: true),
            BrightnessSupport.DisplayModeOption(id: 31, width: 1280, height: 720, pixelWidth: 2560,
                                                pixelHeight: 1440, refreshRate: 144.0, isNative: false),
            BrightnessSupport.DisplayModeOption(id: 32, width: 2560, height: 1440, pixelWidth: 5120,
                                                pixelHeight: 2880, refreshRate: 240.0, isNative: false),
            BrightnessSupport.DisplayModeOption(id: 33, width: 1920, height: 1080, pixelWidth: 3840,
                                                pixelHeight: 2160, refreshRate: 144.0, isNative: false,
                                                isMirrorOnly: true),
            BrightnessSupport.DisplayModeOption(id: 34, width: 1600, height: 900, pixelWidth: 3200,
                                                pixelHeight: 1800, refreshRate: 144.0, isNative: false,
                                                isHidden: true),
        ]
        suite.expect(BrightnessSupport.availableDisplayModes(from: unsafe, currentModeID: 30).map(\.id) == [30, 31],
                     "hidden, mirror-only and faster-than-the-link HiDPI modes are not offered (#1773 traced a cropped picture to one)")
        suite.expect(BrightnessSupport.availableDisplayModes(from: unsafe, currentModeID: 33).contains { $0.id == 33 },
                     "a display already running such a mode still lists it, so the menu shows where it is")
        // A monitor that takes 240 Hz only at 1080p. macOS lists its HiDPI
        // sizes at 240 Hz too, more pixels than the link carries that fast.
        let dualRate: [BrightnessSupport.DisplayModeOption] = [
            .init(id: 40, width: 2560, height: 1440, pixelWidth: 2560, pixelHeight: 1440, refreshRate: 144, isNative: true),
            .init(id: 41, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 240, isNative: false),
            .init(id: 42, width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, refreshRate: 240, isNative: false),
            .init(id: 43, width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, refreshRate: 144, isNative: false),
            .init(id: 44, width: 960, height: 540, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 240, isNative: false),
            .init(id: 45, width: 2304, height: 1296, pixelWidth: 4608, pixelHeight: 2592, refreshRate: 240, isNative: false),
            .init(id: 46, width: 2304, height: 1296, pixelWidth: 4608, pixelHeight: 2592, refreshRate: 144, isNative: false),
        ]
        suite.expect(Set(BrightnessSupport.availableDisplayModes(from: dualRate, currentModeID: 40).map(\.id))
                        == [40, 41, 43, 44, 46],
                     "a HiDPI size is offered at the rates the link carries that many pixels, not at the fastest rate of any size")
        // macOS lists a fixed and a variable refresh mode of the same size, and
        // only fixed ones at the lower rates.
        let twins: [BrightnessSupport.DisplayModeOption] = [
            .init(id: 50, width: 3840, height: 2160, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 144, isNative: true),
            .init(id: 51, width: 3840, height: 2160, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 144, isNative: true, minimumRefreshRate: 55),
            .init(id: 52, width: 2560, height: 1440, pixelWidth: 5120, pixelHeight: 2880, refreshRate: 144, isNative: false),
            .init(id: 53, width: 2560, height: 1440, pixelWidth: 5120, pixelHeight: 2880, refreshRate: 144, isNative: false, minimumRefreshRate: 55),
            .init(id: 54, width: 3840, height: 2160, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 60, isNative: true),
        ]
        for current: Int32 in [50, 51, 54] {
            suite.expect(BrightnessSupport.availableDisplayModes(from: twins, currentModeID: current).map(\.id)
                            == [50, 51, 54, 52, 53],
                         "every rate is listed with both kinds of refresh, whatever the display uses now (\(current))")
        }
        suite.expect(twins.prefix(2).map {
                         BrightnessSupport.formattedDisplayMode($0, hiDPILabel: "HiDPI", hertzUnit: "Hz")
                     } == ["3840 × 2160 · 144 Hz", "3840 × 2160 · 55–144 Hz"],
                     "a variable refresh mode shows its range, so the two kinds can be told apart")
        for (current, expected) in [(51, [51, 53]), (50, [50, 52]), (53, [51, 53])] as [(Int32, [Int32])] {
            suite.expect(BrightnessSupport.curatedDisplayModes(from: twins, currentModeID: current, showAll: false)
                            .map(\.id) == expected
                         && BrightnessSupport.curatedDisplayModes(from: twins.reversed(), currentModeID: current,
                                                                  showAll: false).map(\.id) == expected,
                         "the short list keeps variable refresh on, or off, as the display has it (\(current))")
        }
        // A 4K TV that also takes cinema 4K, wider than its panel.
        let cinema: [BrightnessSupport.DisplayModeOption] = [
            .init(id: 70, width: 4096, height: 2160, pixelWidth: 4096, pixelHeight: 2160, refreshRate: 60, isNative: false),
            .init(id: 71, width: 3840, height: 2160, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 60, isNative: true),
            .init(id: 72, width: 2048, height: 1152, pixelWidth: 4096, pixelHeight: 2304, refreshRate: 60, isNative: false),
            .init(id: 73, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 60, isNative: false),
        ]
        suite.expect(BrightnessSupport.curatedDisplayModes(from: cinema, currentModeID: 71, showAll: false)
                        .map(\.id) == [71, 73]
                     && BrightnessSupport.displayModeScalePercent(cinema[1], in: cinema) == 100
                     && BrightnessSupport.displayModeScalePercent(cinema[3], in: cinema) == 50,
                     "the panel's own size is the 100% step, not a wider mode the panel has to crop or scale")
        suite.expect(BrightnessSupport.curatedDisplayModes(from: cinema, currentModeID: 70, showAll: false)
                        .map(\.id) == [70, 71, 73],
                     "a wider mode that is active is listed, next to the panel's own size")
        suite.expect(BrightnessSupport.formattedDisplayMode(
                         filteredModes[0], hiDPILabel: "HiDPI", hertzUnit: "Hz") == "2560 × 1440 (HiDPI) · 120 Hz"
                     && BrightnessSupport.formattedDisplayMode(
                         rawModes[1], hiDPILabel: "HiDPI", hertzUnit: "Hz") == "1920 × 1080 (HiDPI) · 59.94 Hz"
                     && BrightnessSupport.formattedDisplayMode(
                         rawModes[0], hiDPILabel: "HiDPI", hertzUnit: "Hz", includeRefreshRate: false) == "1920 × 1080",
                     "display mode labels show the HiDPI badge and the refresh rate, with its decimals when it has them")

        service = make()
        service.displays = [
            BrightnessDisplay(id: 2, isActive: true, modes: filteredModes, selectedModeID: 11)
        ]
        service.setDisplayMode(11, for: 2)
        suite.expect(Hardware.configuredModes.isEmpty && service.refreshes == 0,
                     "selecting the already-active display mode is a no-op")
        service.setDisplayMode(999, for: 2)
        suite.expect(Hardware.configuredModes.isEmpty && service.refreshes == 0,
                     "selecting an unlisted display mode is ignored")
        service.pendingDisplayIDs = [2]
        service.setDisplayMode(13, for: 2)
        suite.expect(Hardware.configuredModes.isEmpty && service.refreshes == 0,
                     "a display with a pending transaction ignores mode changes")
        service.pendingDisplayIDs = []
        service.setDisplayMode(13, for: 2)
        suite.expect(Hardware.configuredModes.count == 1
                     && Hardware.configuredModes.first?.displayID == 2
                     && Hardware.configuredModes.first?.modeID == 13
                     && Hardware.configuredModes.first?.commit == .trial
                     && service.modeConfirmation.pending
                        == DisplayModeConfirmation.Change(displayID: 2, previous: .init(id: 11, shape: "11"),
                                 mode: .init(id: 13, shape: "13"))
                     && service.displays[0].selectedModeID == 13
                     && service.displayControlFailure == nil
                     && service.refreshes == 1,
                     "a new display mode goes on trial, remembering the mode to return to")
        service.setDisplayMode(14, for: 2)
        suite.expect(Hardware.configuredModes.count == 1 && service.displays[0].selectedModeID == 13,
                     "a second change waits until the first is kept or reverted")
        service.modeConfirmation.revert()
        suite.expect(Hardware.configuredModes.last.map { $0.modeID == 11 && $0.commit == .revert } == true
                     && !service.modeConfirmation.isPending,
                     "reverting puts the previous mode back")
        service.displays[0].selectedModeID = 11
        Hardware.modeConfigureSucceeds = false
        service.setDisplayMode(14, for: 2)
        suite.expect(service.displayControlFailure == .failed
                     && service.displays[0].selectedModeID == 11
                     && !service.modeConfirmation.isPending
                     && service.refreshes == 1,
                     "a refused display mode reports a failure, keeps the previous selection and starts no trial")

        // System Settings can change the mode between two scans.
        service = make()
        service.displays = [
            BrightnessDisplay(id: 2, isActive: true, modes: filteredModes, selectedModeID: 11)
        ]
        Hardware.liveModes = [2: 12]
        service.setDisplayMode(13, for: 2)
        suite.expect(service.modeConfirmation.pending?.previous.id == 12,
                     "a trial returns to the mode on screen, not to the one the last scan saw")
        service.modeConfirmation.revert()
        suite.expect(Hardware.configuredModes.map(\.modeID) == [13, 12],
                     "reverting restores a mode picked in System Settings")

        // A display switched off during its trial comes back when quitting
        // switches it on, with no later screen notification to undo the trial.
        service = make()
        Hardware.namesDisplays = true
        Hardware.liveModes = [2: 11]
        service.displays = [
            BrightnessDisplay(id: 2, isActive: true, modes: filteredModes, selectedModeID: 11)
        ]
        service.setDisplayMode(13, for: 2)
        service.modeConfirmation.displaysChanged(online: [1])
        service.restoreDisplaysBeforeTermination()
        suite.expect(Hardware.configuredModes.map(\.modeID) == [13, 11]
                     && Hardware.configuredModes.last?.commit == .revert,
                     "quitting undoes the trial of a display it switches back on")
        Hardware.trialDefaults.removePersistentDomain(
            forName: "com.vorssaint.tests.display-restoration.\(ProcessInfo.processInfo.processIdentifier)")

        func settledRefreshes(selected: Int32, live: Int32?) -> Int {
            let service = make()
            service.running = true
            service.knownTopology = [1, 2]
            service.knownActiveTopology = [1, 2]
            service.displays = [
                BrightnessDisplay(id: 2, isActive: true, modes: filteredModes, selectedModeID: selected)
            ]
            if let live { Hardware.liveModes = [2: live] }
            service.screensChanged()
            DispatchQueue.main.drain()
            return service.refreshes
        }
        suite.expect(settledRefreshes(selected: 11, live: 12) == 1,
                     "a mode picked in System Settings refreshes the published selection")
        suite.expect(settledRefreshes(selected: 11, live: 11) == 0
                     && settledRefreshes(selected: 11, live: nil) == 0,
                     "a screen notification that changed no mode does not scan the displays again")

        DisplayModeConfirmationContract.run(suite)

        let ultrawideModes: [BrightnessSupport.DisplayModeOption] = [
            BrightnessSupport.DisplayModeOption(
                id: 100, width: 3440, height: 1440, pixelWidth: 3440, pixelHeight: 1440,
                refreshRate: 60.0, isNative: true),
            BrightnessSupport.DisplayModeOption(
                id: 101, width: 2821, height: 1181, pixelWidth: 5642, pixelHeight: 2362,
                refreshRate: 60.0, isNative: false),
            BrightnessSupport.DisplayModeOption(
                id: 102, width: 2786, height: 1166, pixelWidth: 5572, pixelHeight: 2332,
                refreshRate: 60.0, isNative: false),
            BrightnessSupport.DisplayModeOption(
                id: 103, width: 2752, height: 1152, pixelWidth: 5504, pixelHeight: 2304,
                refreshRate: 60.0, isNative: false),
            BrightnessSupport.DisplayModeOption(
                id: 104, width: 2752, height: 1152, pixelWidth: 5504, pixelHeight: 2304,
                refreshRate: 30.0, isNative: false),
            BrightnessSupport.DisplayModeOption(
                id: 105, width: 2752, height: 1152, pixelWidth: 2752, pixelHeight: 1152,
                refreshRate: 60.0, isNative: false),
            BrightnessSupport.DisplayModeOption(
                id: 106, width: 2718, height: 1138, pixelWidth: 5436, pixelHeight: 2276,
                refreshRate: 60.0, isNative: false),
            BrightnessSupport.DisplayModeOption(
                id: 107, width: 2408, height: 1008, pixelWidth: 4816, pixelHeight: 2016,
                refreshRate: 60.0, isNative: false),
            BrightnessSupport.DisplayModeOption(
                id: 108, width: 1720, height: 720, pixelWidth: 3440, pixelHeight: 1440,
                refreshRate: 60.0, isNative: false),
        ]
        let curated80 = BrightnessSupport.curatedDisplayModes(
            from: ultrawideModes, currentModeID: 103, showAll: false)
        suite.expect(curated80.map(\.id) == [100, 103, 107, 108],
                     "10% curation collapses 1% ultrawide steps (2821/2786/2752/2718) and secondary refresh rates into exact 10% HiDPI representatives")
        // With an override installed, a HiDPI size just under native exists.
        let withOverride: [BrightnessSupport.DisplayModeOption] = [
            .init(id: 1, width: 5120, height: 1440, pixelWidth: 5120, pixelHeight: 1440, refreshRate: 240, isNative: true),
            .init(id: 2, width: 5069, height: 1426, pixelWidth: 10138, pixelHeight: 2852, refreshRate: 240, isNative: false),
            .init(id: 3, width: 3840, height: 1080, pixelWidth: 7680, pixelHeight: 2160, refreshRate: 240, isNative: false),
        ]
        suite.expect(BrightnessSupport.curatedDisplayModes(from: withOverride, currentModeID: 3, showAll: false)
                        .contains { $0.id == 1 },
                     "the short list keeps the native resolution when a HiDPI size sits just below it")
        suite.expect(BrightnessSupport.curatedDisplayModes(from: withOverride, currentModeID: 2, showAll: false)
                        .map(\.id) == [1, 2, 3],
                     "the native resolution stays reachable while the size just below it is active")
        // The same video rate, picked at one size, follows to the others.
        let videoRates: [BrightnessSupport.DisplayModeOption] = [
            .init(id: 60, width: 3840, height: 2160, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 60, isNative: true),
            .init(id: 61, width: 3840, height: 2160, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 59.94, isNative: true),
            .init(id: 62, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 60, isNative: false),
            .init(id: 63, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 59.94, isNative: false),
        ]
        suite.expect(BrightnessSupport.curatedDisplayModes(from: videoRates, currentModeID: 61, showAll: false)
                        .map(\.id) == [61, 63]
                     && BrightnessSupport.curatedDisplayModes(from: videoRates, currentModeID: 62, showAll: false)
                        .map(\.id) == [60, 62],
                     "a display at 59.94 Hz is offered 59.94 Hz at every size, and one at 60 Hz stays at 60 Hz")
        let curatedCustomActive = BrightnessSupport.curatedDisplayModes(
            from: ultrawideModes, currentModeID: 102, showAll: false)
        suite.expect(curatedCustomActive.map(\.id) == [100, 102, 107, 108],
                     "10% curation preserves a non-multiple active mode ID inside its 10% bucket")
        let showAllModes = BrightnessSupport.curatedDisplayModes(
            from: ultrawideModes, currentModeID: 103, showAll: true)
        suite.expect(showAllModes.count == ultrawideModes.count,
                     "showAll returns the full desktop-usable mode list without 10% bucketing")
        let sliderSteps = BrightnessSupport.sliderDisplayModes(
            from: ultrawideModes, currentModeID: 103)
        suite.expect(sliderSteps.map(\.id) == [108, 107, 103, 100]
                     && BrightnessSupport.sliderMode(for: 0.0, in: sliderSteps)?.id == 108
                     && BrightnessSupport.sliderMode(for: 1.0, in: sliderSteps)?.id == 100
                     && abs(BrightnessSupport.sliderFraction(for: 103, in: sliderSteps) - (2.0 / 3.0)) < 0.001,
                     "display resolution slider orders curated steps from smallest to largest width and maps fractions round-trip")
    }
}

/// The trial a resolution change goes through. The apply step is a stand-in,
/// so no display changes while this runs.
enum DisplayModeConfirmationContract {
    typealias Commit = DisplayModeConfirmation.Commit

    static func run(_ suite: TestSuite) {
        var applied: [(id: CGDirectDisplayID, mode: Int32, commit: Commit)] = []
        var succeeds = true
        var finished = 0
        var onScreen: [CGDirectDisplayID: Int32] = [:]
        var duringApply: (() -> Void)?
        // Mode number to what it shows. A reconnect can number them again.
        let numbering: [Int32: String] = [1: "small", 2: "large", 127: "2560", 130: "2560 slow", 136: "3008"]
        var numbers = numbering
        func modes() -> [DisplayModeConfirmation.Mode] {
            numbers.sorted { $0.key < $1.key }.map { .init(id: $0.key, shape: $0.value) }
        }
        let suiteName = "com.vorssaint.tests.display-mode-trial.\(ProcessInfo.processInfo.processIdentifier)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            suite.expect(false, "the trial tests need their own settings")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }
        func make(keepingRecord: Bool = false) -> DisplayModeConfirmation {
            if !keepingRecord { defaults.removePersistentDomain(forName: suiteName) }
            applied = []
            succeeds = true
            finished = 0
            if !keepingRecord { numbers = numbering; onScreen = [:] }
            let confirmation = DisplayModeConfirmation(apply: { id, mode, commit in
                guard succeeds else { return false }
                applied.append((id, mode, commit))
                onScreen[id] = mode
                duringApply?()
                return true
            }, modes: { _ in modes() },
               currentMode: { id in modes().first { $0.id == onScreen[id] } }, identity: { "display-\($0 % 100)" },
               defaults: defaults, startsTimer: false)
            confirmation.onFinish = { finished += 1 }
            return confirmation
        }
        func ticks(_ confirmation: DisplayModeConfirmation, _ count: Int) {
            for _ in 0..<count { confirmation.tick() }
        }

        var confirmation = make()
        suite.expect(confirmation.begin(displayID: 5, from: 127, to: 130)
                        && applied.map(\.commit) == [.trial] && confirmation.remainingSeconds == 15,
                     "a change starts a 15 second trial")
        ticks(confirmation, 14)
        suite.expect(confirmation.isPending && applied.count == 1 && confirmation.remainingSeconds == 1,
                     "the trial waits for an answer while the countdown runs")
        confirmation.tick()
        suite.expect(!confirmation.isPending && applied.last.map { $0.mode == 127 && $0.commit == .revert } == true
                        && finished == 1,
                     "with no answer, the previous mode comes back when the countdown ends")

        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 130)
        confirmation.keep()
        suite.expect(!confirmation.isPending && applied.map(\.commit) == [.trial, .keep]
                        && applied.last?.mode == 130 && finished == 1,
                     "Keep saves the new mode and ends the trial")
        ticks(confirmation, 20)
        suite.expect(applied.count == 2, "a kept mode is not reverted later")

        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 130)
        suite.expect(!confirmation.begin(displayID: 6, from: 1, to: 2) && applied.count == 1
                        && confirmation.pending?.displayID == 5,
                     "a second trial is refused, so Revert still knows the first display's mode")

        confirmation = make()
        succeeds = false
        suite.expect(!confirmation.begin(displayID: 5, from: 127, to: 130) && !confirmation.isPending,
                     "a mode macOS refuses starts no trial")

        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 130)
        succeeds = false
        confirmation.revert()
        suite.expect(confirmation.isPending && confirmation.revertFailed && confirmation.remainingSeconds == 0
                        && finished == 0,
                     "a failed revert keeps the prompt open and says so, instead of ending as if it worked")
        ticks(confirmation, 20)
        suite.expect(confirmation.isPending && confirmation.revertFailed,
                     "after a failed revert the countdown does not run again")
        succeeds = true
        confirmation.revert()
        suite.expect(!confirmation.isPending && !confirmation.revertFailed && applied.last?.mode == 127,
                     "trying again can still put the previous mode back")

        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 130)
        confirmation.displaysChanged(online: [5, 6])
        suite.expect(confirmation.isPending, "another display coming or going leaves the trial open")
        confirmation.displaysChanged(online: [6])
        suite.expect(!confirmation.isPending && applied.count == 1 && finished == 1,
                     "a display that goes away ends its trial without writing to it")

        // System Settings stays usable during a trial and between scans.
        confirmation = make()
        onScreen[5] = 2
        confirmation.begin(displayID: 5, from: 127, to: 136)
        confirmation.revert()
        suite.expect(applied.map(\.mode) == [136, 2],
                     "revert returns to the size on screen before the trial, whatever the caller believed")
        onScreen[5] = 136
        suite.expect(!confirmation.begin(displayID: 5, from: 127, to: 136) && applied.count == 2,
                     "a size already on screen starts no trial")
        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 136)
        onScreen[5] = 2
        confirmation.displaysChanged(online: [5])
        suite.expect(!confirmation.isPending && applied.count == 1 && finished == 1,
                     "a size picked in System Settings during a trial ends it and stays")
        confirmation = make(keepingRecord: true)
        onScreen[5] = 136
        confirmation.recover(online: [5])
        suite.expect(applied.isEmpty, "a trial ended that way leaves nothing to undo at the next launch")

        // Two displays can each have an unfinished trial.
        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 136)
        confirmation.displaysChanged(online: [6])
        confirmation.begin(displayID: 6, from: 1, to: 2)
        confirmation = make(keepingRecord: true)
        confirmation.recover(online: [5, 6])
        suite.expect(applied.map(\.id) == [5, 6] && applied.map(\.mode) == [127, 1]
                        && onScreen[5] == 127 && onScreen[6] == 1,
                     "a second display's trial does not replace what is known about the first one's")

        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 130)
        confirmation.revertForShutdown()
        suite.expect(!confirmation.isPending && applied.last.map { $0.mode == 127 && $0.commit == .revert } == true,
                     "turning display control off reverts a trial nobody kept")
        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 130)
        succeeds = false
        confirmation.revertForShutdown()
        suite.expect(!confirmation.isPending,
                     "turning display control off never leaves a prompt nobody can answer")
        confirmation = make(keepingRecord: true)
        confirmation.recover(online: [5])
        suite.expect(applied.map(\.mode) == [127] && applied.first?.commit == .revert,
                     "a revert that failed while quitting is tried again at the next launch")

        // Installing a display override reconnects the display, and macOS
        // numbers its modes again: here 127 now names the smallest size.
        let renumbered: [Int32: String] = [127: "small", 519: "2560", 878: "3008"]
        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 136)
        numbers = renumbered
        confirmation.revert()
        suite.expect(applied.last.map { $0.mode == 519 && $0.commit == .revert } == true && !confirmation.isPending,
                     "revert finds the previous size after macOS numbered the modes again")
        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 136)
        numbers = renumbered
        confirmation.keep()
        suite.expect(applied.last.map { $0.mode == 878 && $0.commit == .keep } == true,
                     "Keep saves the size on trial after macOS numbered the modes again")
        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 136)
        numbers = renumbered
        onScreen[5] = 878
        confirmation = make(keepingRecord: true)
        confirmation.recover(online: [5])
        suite.expect(applied.map(\.mode) == [519],
                     "recovery after a crash finds both sizes after macOS numbered the modes again")
        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 136)
        numbers = [127: "small", 136: "3008"]
        confirmation.revert()
        suite.expect(confirmation.revertFailed && applied.count == 1,
                     "a previous size that no longer exists is reported, never replaced by another one")

        // CoreGraphics runs the screen callbacks inside the transaction.
        confirmation = make()
        duringApply = { [unowned confirmation] in confirmation.displaysChanged(online: [5]) }
        confirmation.begin(displayID: 5, from: 127, to: 136)
        suite.expect(confirmation.isPending && applied.map(\.commit) == [.trial] && onScreen[5] == 136,
                     "the screen change a trial causes does not undo that trial")
        confirmation.revert()
        suite.expect(!confirmation.isPending && applied.map(\.commit) == [.trial, .revert] && finished == 1,
                     "the screen change a revert causes does not end the trial twice")
        duringApply = nil

        // Ending without an answer: the session keeps the trial mode.
        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 136)
        confirmation = make(keepingRecord: true)
        confirmation.recover(online: [6])
        suite.expect(applied.isEmpty, "a crashed trial waits while its display is not connected")
        onScreen[105] = 130
        confirmation.displaysChanged(online: [6, 105])
        suite.expect(applied.isEmpty, "a returning display already back at another mode is left alone")
        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 136)
        confirmation = make(keepingRecord: true)
        onScreen[105] = 136
        confirmation.recover(online: [6, 105])
        suite.expect(applied.count == 1 && applied.first.map { $0.id == 105 && $0.mode == 127 && $0.commit == .revert } == true
                        && finished == 1,
                     "a crashed trial is undone at the next launch, on the same display under a new ID")
        onScreen[105] = 136
        confirmation.recover(online: [105])
        suite.expect(applied.count == 1, "an undone trial is not undone twice")

        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 136)
        confirmation.displaysChanged(online: [6])
        confirmation.displaysChanged(online: [5, 6])
        suite.expect(applied.last.map { $0.mode == 127 && $0.commit == .revert } == true,
                     "a display unplugged during a trial gets its previous mode when it returns")

        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 136)
        confirmation = make(keepingRecord: true)
        onScreen[5] = 130
        confirmation.recover(online: [5])
        onScreen[5] = 136
        confirmation.recover(online: [5])
        suite.expect(applied.isEmpty, "a mode chosen elsewhere since the crash stays, and settles the trial")

        confirmation = make()
        confirmation.begin(displayID: 5, from: 127, to: 136)
        confirmation.keep()
        confirmation = make(keepingRecord: true)
        confirmation.recover(online: [5])
        suite.expect(applied.isEmpty, "a kept mode is not undone at the next launch")
    }
}
