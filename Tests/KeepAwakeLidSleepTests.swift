// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Runs the production retry body without sleeping the computer. Native facts,
/// transport and time are controlled; the sleep policy itself is production.
enum KeepAwakeLidSleepContract {
    final class TestWiFiWatch {
        var canSleep = true
        var minutes: Int?
        func configure(minutes: Int?) { self.minutes = minutes }
    }

    typealias IOPMAssertionID = UInt32
    typealias IOPMAssertionLevel = UInt32
    static let kIOPMAssertionLevelOn = 255

    final class PowerAssertions {
        var refused: String?
        var requests: [String] = []
        var releases: [IOPMAssertionID] = []
    }

    struct Instant {
        static func now() -> Instant { Instant() }
        static func + (lhs: Instant, rhs: Double) -> Instant { lhs }
    }
    enum DispatchQueue {
        static let main = Queue()
        static let background = Queue()
        static let native = Queue()
        enum QoS { case utility, userInitiated }
        static func global(qos: QoS) -> Queue { background }
        final class Queue {
            var immediate: [() -> Void] = []
            var pending: [() -> Void] = []
            func async(execute: @escaping () -> Void) { immediate.append(execute) }
            func sync<T>(execute: () -> T) -> T { flush(); return execute() }
            func flush() {
                while !immediate.isEmpty {
                    let ready = immediate
                    immediate.removeAll()
                    ready.forEach { $0() }
                }
            }
            func asyncAfter(deadline: Instant, execute: @escaping () -> Void) { pending.append(execute) }
            func asyncAfter(deadline: Instant, execute work: DispatchWorkItem) {
                pending.append { work.perform() }
            }
            func advance() {
                let ready = pending
                pending.removeAll()
                ready.forEach { $0() }
            }
        }
    }
    final class PowerNotificationSource {
        let notify: () -> Void
        init(notify: @escaping () -> Void) { self.notify = notify }
    }
    enum RunLoopMode { case defaultMode, commonModes }
    static func IOPSNotificationCreateRunLoopSource(
        _ callback: @escaping @convention(c) (UnsafeMutableRawPointer?) -> Void, _ context: UnsafeMutableRawPointer?
    ) -> Unmanaged<PowerNotificationSource>? {
        .passRetained(PowerNotificationSource { callback(context) })
    }
    static func CFRunLoopGetMain() -> RunLoop { .main }
    static func CFRunLoopAddSource(_ loop: RunLoop, _ source: PowerNotificationSource, _ mode: RunLoopMode) {}
    static func CFRunLoopRemoveSource(_ loop: RunLoop, _ source: PowerNotificationSource, _ mode: RunLoopMode) {}

    enum BrightnessService {
        static var lid: Bool? = true
        static func lidClosed() -> Bool? { lid }
    }
    /// Only the built-in panel this fixture models; a value the production
    /// code would treat as "the panel already reads asleep" is `nil`, not 0.
    enum LidDisplayDimmer {
        static var reading: Double?
        static var written: [Double] = []
        /// True by default; set false to model the panel not being back in
        /// the online list yet, or the write itself failing.
        static var writeSucceeds = true
        static func currentBrightness() -> Double? { reading }
        @discardableResult
        static func setBrightness(_ value: Double) -> Bool {
            guard writeSucceeds else { return false }
            written.append(value)
            return true
        }
    }
    static let kIOMainPortDefault = 0
    static let kIOReturnSuccess = 0
    static let KERN_SUCCESS: Int32 = 0
    static let kIOGeneralInterest = "IOGeneralInterest"
    typealias IONotificationPortRef = Int
    typealias io_object_t = Int
    static var port = 1
    static var results = [0]
    static var calls = 0
    static var closes = 0
    static var policy: Bool? = true
    static var assertions: [[String: Any]]? = []
    static var externalDisplay: Bool? = false
    static var connectedToPower: Bool? = true
    static func IOPMFindPowerManagement(_ value: Int) -> Int { port }
    static func IOPMSleepSystem(_ value: Int) -> Int {
        calls += 1
        onSleep?()
        return results.count > 1 ? results.removeFirst() : results[0]
    }
    static func IOServiceClose(_ value: Int) { closes += 1 }
    /// The root-domain general-interest observer the dimming feature keeps.
    /// Registrations, releases and the queued callback are counted the same
    /// way `DisplayRestorationTests` models `BrightnessService`'s own use of
    /// this exact IOKit pattern.
    enum DimmingObserver {
        static var registrations = 0
        static var releasedObjects = 0
        static var destroyedPorts = 0
        static var callback: (() -> Void)?
    }
    static func IOServiceMatching(_ name: String) -> Int { 1 }
    static func IOServiceGetMatchingService(_ port: Int, _ matching: Int) -> Int { 2 }
    static func IOObjectRelease(_ object: Int) { DimmingObserver.releasedObjects += 1 }
    static func IONotificationPortCreate(_ port: Int) -> Int? { 3 }
    static func IONotificationPortDestroy(_ port: Int) {
        DimmingObserver.destroyedPorts += 1
        DimmingObserver.callback = nil
    }
    static func IONotificationPortSetDispatchQueue(_ port: Int, _ queue: DispatchQueue.Queue) {}
    static func IOServiceAddInterestNotification(
        _ port: Int, _ root: Int, _ interest: String,
        _ callback: @escaping (UnsafeMutableRawPointer?, Int, UInt32, UnsafeMutableRawPointer?) -> Void,
        _ context: UnsafeMutableRawPointer?, _ notification: inout Int
    ) -> Int32 {
        DimmingObserver.registrations += 1
        notification = 4
        DimmingObserver.callback = { callback(context, root, 0, nil) }
        return KERN_SUCCESS
    }
    static func reset() -> Service {
        port = 1; results = [0]; calls = 0; closes = 0
        policy = true; assertions = []; externalDisplay = false; connectedToPower = true; BrightnessService.lid = true
        LidDisplayDimmer.reading = nil; LidDisplayDimmer.written = []; LidDisplayDimmer.writeSucceeds = true
        DimmingObserver.registrations = 0; DimmingObserver.releasedObjects = 0
        DimmingObserver.destroyedPorts = 0; DimmingObserver.callback = nil
        for queue in [DispatchQueue.main, DispatchQueue.background, DispatchQueue.native] {
            queue.pending.removeAll(); queue.immediate.removeAll()
        }
        UserDefaults.standard.values.removeAll()
        AppFeature.keepAwake.isAvailable = true
        SystemInfo.battery = nil
        Sudoers.calls = []; Sudoers.results = [true]; Sudoers.disabled = false
        Sudoers.configured = true; Sudoers.installCompletions = []
        Sudoers.sleepStateProbeSuspensions = 0; Sudoers.probeWrites = []
        AdminShell.completions = []; AdminShell.prompts = 0; AdminShell.syncResult = false
        Shell.status = 0; Shell.output = nil
        Thread.waits = 0; Thread.onWait = nil; onSleep = nil
        return Service()
    }
}

extension KeepAwakeLidSleepContract.Service {
    var assertionsHeld: Bool { hasSystemAssertion }
    var assertionReleases: Int { powerAssertions.releases.count }

    func readPowerSample() -> KeepAwakeLidSleepContract.BatteryInfo? {
        powerReads += 1
        if !powerSamples.isEmpty { return powerSamples.removeFirst() }
        if let battery = KeepAwakeLidSleepContract.SystemInfo.battery {
            return .init(percent: battery.percent, isCharging: false,
                         isOnBattery: battery.isOnBattery, isOnExternalPower: !battery.isOnBattery)
        }
        guard let powerSample else { return nil }
        return .init(percent: 80, isCharging: false, isOnBattery: powerSample.isOnBattery,
                     isOnExternalPower: powerSample.isOnExternalPower)
    }

    func IOPMAssertionCreateWithName(_ type: CFString, _ level: UInt32, _ reason: CFString,
                                     _ id: inout UInt32) -> Int {
        let type = type as String
        powerAssertions.requests.append(type)
        guard type != powerAssertions.refused else { return 1 }
        id = UInt32(powerAssertions.requests.count)
        return 0
    }

    func IOPMAssertionRelease(_ id: UInt32) {
        powerAssertions.releases.append(id)
    }
}

enum KeepAwakeLidSleepTests {
    private typealias C = KeepAwakeLidSleepContract

    static func run(expect: (Bool, String) -> Void) {
        let lifecycle = C.reset()
        lifecycle.isActive = true
        C.UserDefaults.standard.set(true, forKey: C.DefaultsKey.sleepWithoutWiFi)
        C.UserDefaults.standard.set(999, forKey: C.DefaultsKey.wifiLossMinutes)
        lifecycle.syncWiFi()
        expect(lifecycle.wifiWatch.minutes == 5, "invalid restored Wi-Fi delay falls back to five minutes")
        lifecycle.sessionPausedForScreenLock = true
        lifecycle.syncWiFi()
        expect(lifecycle.wifiWatch.minutes == nil, "pausing stops Wi-Fi observation")
        lifecycle.sessionPausedForScreenLock = false
        lifecycle.syncWiFi()
        lifecycle.deactivate(reason: .manual)
        expect(lifecycle.wifiWatch.minutes == nil, "manual stop cancels Wi-Fi observation")
        var wifi = WiFiLossGrace()
        expect(wifi.update(connected: false, now: 0, minutes: 5) == nil, "offline start remains awake")
        _ = wifi.update(connected: true, now: 10, minutes: 5)
        expect(wifi.update(connected: false, now: 15, minutes: 5) == 300, "loss starts five minutes")
        expect(wifi.update(connected: false, now: 25, minutes: 5) == 290, "duplicate loss keeps deadline")
        expect(wifi.update(connected: false, now: 25, minutes: 1) == 50, "edited grace honors elapsed time")
        expect(wifi.update(connected: true, now: 30, minutes: 1) == nil, "reconnection cancels sleep")
        _ = wifi.update(connected: false, now: 40, minutes: 1)
        expect(wifi.update(connected: false, now: 100, minutes: 1) == 0, "fresh loss expires independently")
        for clamshell in [false, true] {
            let session = C.reset()
            session.isActive = true
            session.clamshellActive = clamshell
            C.BrightnessService.lid = false
            C.UserDefaults.standard.set(true, forKey: C.DefaultsKey.sleepWithoutWiFi)
            session.wifiExpired()
            if clamshell { expect(C.calls == 0, "wait for restoration before requesting sleep") }
            C.drain()
            expect(!session.isActive && C.calls == 1, "Wi-Fi expiry sleeps with lid open")
        }
        for restoring in [true, false] {
            let removed = C.reset()
            removed.isActive = true
            removed.clamshellActive = restoring
            C.BrightnessService.lid = false
            C.UserDefaults.standard.set(true, forKey: C.DefaultsKey.sleepWithoutWiFi)
            removed.syncWiFi()
            if !restoring { C.results = [1, 0] }
            removed.wifiExpired()
            let attempts = restoring ? 0 : 1
            expect(!removed.isActive && removed.wifiSleepPending && C.calls == attempts,
                   "Wi-Fi expiry leaves an inactive session waiting for restoration or retry")
            C.AppFeature.keepAwake.isAvailable = false
            removed.syncWithFeatures()
            expect(!removed.wifiSleepPending && removed.wifiWatch.minutes == nil,
                   "removing Keep Awake cancels pending Wi-Fi sleep and observation")
            C.drain()
            C.DispatchQueue.main.advance()
            expect(C.calls == attempts && !removed.clamshellRestorePending,
                   "feature removal lets restoration finish without sleeping an open Mac")
        }
        let queued = C.reset()
        queued.isActive = true
        C.BrightnessService.lid = false
        C.UserDefaults.standard.set(true, forKey: C.DefaultsKey.sleepWithoutWiFi)
        C.results = [1, 0]
        queued.wifiExpired()
        C.AppFeature.keepAwake.isAvailable = false
        // The retry may run before the hub delivers syncWithFeatures().
        C.DispatchQueue.main.advance()
        expect(C.calls == 1 && !queued.wifiSleepPending,
               "a retry rechecks feature availability before requesting sleep")
        let reconnect = C.reset()
        reconnect.isActive = true
        reconnect.clamshellActive = true
        C.BrightnessService.lid = false
        C.UserDefaults.standard.set(true, forKey: C.DefaultsKey.sleepWithoutWiFi)
        reconnect.wifiExpired()
        reconnect.wifiWatch.canSleep = false
        C.drain()
        expect(C.calls == 0 && !reconnect.wifiSleepPending, "returning Wi-Fi cancels a pending sleep")
        let failed = C.reset()
        failed.isActive = true
        failed.clamshellActive = true
        C.BrightnessService.lid = false
        C.UserDefaults.standard.set(true, forKey: C.DefaultsKey.sleepWithoutWiFi)
        C.Sudoers.results = [false]
        failed.wifiExpired()
        C.drain()
        expect(!failed.wifiSleepPending && C.calls == 0, "authorization cannot retain an old Wi-Fi request")
        failed.deactivate(reason: .quit)
        expect(C.calls == 0, "quit never replays a stale Wi-Fi sleep")

        func allowed(_ policy: Bool?, _ assertions: [[String: Any]]?,
                     external: Bool? = false, power: Bool? = true) -> Bool {
            KeepAwakeAutomationSupport.lidSleepIsAllowed(systemAllowsSleep: policy,
                                                         externalDisplayConnected: external,
                                                         connectedToPower: power,
                                                         assertions: assertions)
        }
        let connection: [String: Any] = ["AssertType": "PreventSystemSleep", "AssertLevel": 1,
                                          "ProcessingHotPlug": true]
        expect(!allowed(true, [connection]),
               "a live monitor transition overrides a stale allowed lid policy")
        expect(!allowed(true, [], external: true),
               "closed-display mode with an external monitor is never forced to sleep")
        expect(!allowed(true, [], external: nil),
               "on external power an unreadable display list never authorizes forced sleep")
        expect(!allowed(true, [connection], external: nil, power: false)
               && !allowed(true, nil, external: nil, power: false),
               "the battery cutoff still checks live lid protections when the display list is unreadable")
        expect(allowed(true, [], external: true, power: false),
               "a monitor on battery is not closed-display mode, so the battery cutoff still sleeps")
        expect(!allowed(true, [], external: true, power: nil),
               "an unreadable power source with a monitor never authorizes forced sleep")
        expect(allowed(true, [], external: false, power: false) && allowed(true, [], external: false, power: nil),
               "without a monitor the power source does not matter")
        expect(!allowed(false, []) && !allowed(nil, []) && !allowed(true, nil),
               "closed-display mode and unavailable system facts never authorize forced sleep")
        expect(allowed(true, []) && allowed(true, [["AssertType": "PreventUserIdleSystemSleep", "AssertLevel": 1]]),
               "media idle assertions do not defeat the closed-lid battery cutoff")
        for type in ["UserIsActive", "DisplayWake", "PreventSystemSleep"] {
            for key in ["AppliesOnLidClose", "ProcessingHotPlug"] {
                expect(!allowed(true, [["AssertType": type, "AssertLevel": 1, key: true]]),
                       "active lid protection is preserved for \(type)")
                expect(allowed(true, [["AssertType": type, "AssertLevel": 0, key: true]]),
                       "released lid protection does not keep a finished session awake")
                expect(allowed(true, [["AssertType": type, "AssertLevel": 1, key: false]]),
                       "an assertion that does not apply to the lid does not block lid sleep")
            }
        }
        expect(!allowed(true, [["ProcessingHotPlug": true]]),
               "incomplete marked protection is not mistaken for an inactive assertion")
        expect(allowed(true, [["AssertType": "PreventUserIdleSystemSleep", "AssertLevel": 1,
                               "AppliesOnLidClose": true]]),
               "lid flags on unrelated assertion types do not change the system's policy")

        for lid in [true, false, nil] as [Bool?] {
            for policy in [true, false, nil] as [Bool?] {
                let service = C.reset()
                C.BrightnessService.lid = lid; C.policy = policy
                service.sleepIfLidAlreadyClosed()
                expect(C.calls == (lid == true && policy == true ? 1 : 0),
                       "only a closed lid with an affirmative current policy can request sleep")
                expect(C.closes == C.calls && C.DispatchQueue.main.pending.isEmpty,
                       "ports close and successful or inapplicable requests do not poll")
            }
        }
        let docked = C.reset(); C.externalDisplay = true
        docked.sleepIfLidAlreadyClosed()
        expect(C.calls == 0, "ending a session docked to a monitor does not blank it with a sleep")
        let unplugged = C.reset(); C.externalDisplay = true; C.connectedToPower = false
        unplugged.sleepIfLidAlreadyClosed()
        expect(C.calls == 1, "the battery cutoff still sleeps a closed lid with a monitor on battery")
        let blocked = C.reset(); C.assertions = [connection]
        blocked.sleepIfLidAlreadyClosed()
        expect(C.calls == 0, "the production request respects an in-progress monitor connection")
        C.assertions = []
        blocked.sleepIfLidAlreadyClosed()
        expect(C.calls == 1, "sleep is allowed again once the temporary protection is released")

        let retry = C.reset(); C.results = [1, 1, 0]
        retry.sleepIfLidAlreadyClosed()
        for _ in 0..<12 { C.DispatchQueue.main.advance() }
        expect(C.calls == 3 && C.closes == 3,
               "a refused lid sleep retries until the system accepts it")
        let refused = C.reset(); C.results = [1]
        refused.sleepIfLidAlreadyClosed()
        for _ in 0..<15 { C.DispatchQueue.main.advance() }
        expect(C.calls == 10 && C.DispatchQueue.main.pending.isEmpty,
               "refused sleep is bounded to ten attempts with no permanent timer")

        for change in 0..<6 {
            let service = C.reset(); C.results = [1]
            service.sleepIfLidAlreadyClosed()
            switch change {
            case 0: service.isActive = true
            case 1: C.BrightnessService.lid = false
            case 2: C.policy = false
            case 3: service.clamshellActive = true
            case 4: C.assertions = [connection]
            default: C.assertions = nil
            }
            C.DispatchQueue.main.advance()
            expect(C.calls == 1 && C.DispatchQueue.main.pending.isEmpty,
                   "each retry rechecks the session, lid and current system protection")
            service.isActive = false; service.clamshellActive = false
            C.BrightnessService.lid = true; C.policy = true; C.assertions = []
            C.DispatchQueue.main.advance()
            expect(C.calls == 1, "a canceled retry cannot resume after a later context change")
        }
        let paused = C.reset(); paused.isActive = true; paused.sessionPausedForScreenLock = true
        paused.sleepIfLidAlreadyClosed()
        expect(C.calls == 1, "a session paused for screen lock no longer asks to stay awake")
        let missing = C.reset(); C.port = 0
        missing.sleepIfLidAlreadyClosed()
        expect(C.calls == 0 && C.closes == 0, "an unavailable sleep service is not called or closed")
        assertionFailures(expect: expect)
        expiredSessionAtUnlock(expect: expect)
        KeepAwakeClamshellTests.run(expect: expect)
        KeepAwakeDimmingTests.run(expect: expect)
        powerNotifications(expect: expect)
        powerSnapshots(expect: expect)
        powerAtUnlock(expect: expect)
        powerDisconnectDelay(expect: expect)
        openEndedSessionFollowsPowerRule(expect: expect)
        powerRuleSessionNeighbors(expect: expect)
    }

    private static func assertionFailures(expect: (Bool, String) -> Void) {
        let system = "PreventUserIdleSystemSleep"
        let display = "PreventUserIdleDisplaySleep"
        let prefs = C.UserDefaults.standard
        for refused in [system, display] {
            let service = C.reset()
            service.powerAssertions.refused = refused
            service.activate(minutes: 15)
            expect(!service.isActive && service.sessionTrigger == nil && service.endTimer == nil
                   && prefs.object(forKey: C.DefaultsKey.keepAwakeSessionEnd) == nil && C.Sudoers.calls.isEmpty,
                   "refusing \(refused) leaves no active or saved manual session")
            expect(service.powerAssertions.requests == (refused == system ? [system] : [system, display])
                   && service.powerAssertions.releases == (refused == system ? [] : [1]),
                   "refusing \(refused) releases exactly the acquired protections")
        }

        let running = C.reset()
        running.clamshellPreferred = false
        running.powerAssertions.refused = display
        prefs.set(true, forKey: C.DefaultsKey.keepAwakeAllowDisplaySleep)
        running.activate(minutes: 15)
        expect(running.isActive && running.powerAssertions.requests == [system],
               "allowing display sleep requires only the system assertion")
        prefs.set(false, forKey: C.DefaultsKey.keepAwakeAllowDisplaySleep)
        running.syncWithPreferences()
        expect(!running.isActive && running.powerAssertions.releases == [1] && running.endTimer == nil
               && prefs.object(forKey: C.DefaultsKey.keepAwakeSessionEnd) == nil,
               "a failed change to display protection ends the existing session")

        let automatic = C.reset()
        automatic.clamshellPreferred = false
        automatic.recoveryCompleted = true
        automatic.matchingConditions = [.power]
        automatic.powerAssertions.refused = display
        automatic.powerSamples = [C.BatteryInfo(percent: 80, isCharging: false,
                                                isOnBattery: false, isOnExternalPower: true), nil]
        automatic.evaluateAutomation()
        expect(automatic.powerReads == 1 && automatic.automationSuppressedUntilConditionsClear,
               "refusing an automatic activation uses the original power match for suppression")
        automatic.evaluateAutomation()
        automatic.evaluateAutomation()
        expect(!automatic.isActive && automatic.activeAutomationConditions.isEmpty
               && automatic.powerAssertions.requests == [system, display],
               "failed automation waits for a new match before retrying")
        automatic.matchingConditions = []
        automatic.evaluateAutomation()
        automatic.powerAssertions.refused = nil
        automatic.matchingConditions = [.power]
        automatic.evaluateAutomation()
        expect(automatic.isActive && automatic.sessionTrigger == .automation,
               "a fresh automation match can acquire the protections after a failure")

        prefs.set(true, forKey: C.DefaultsKey.keepAwakePauseWhenLocked)
        automatic.screenLockStateDidChange(locked: true)
        automatic.powerAssertions.refused = display
        automatic.screenLockStateDidChange(locked: false)
        expect(!automatic.isActive && !automatic.hasSystemAssertion && !automatic.hasDisplayAssertion
               && automatic.powerAssertions.requests == [system, display, system, display, system, display],
               "a failed unlock releases partial protection and skips an immediate automatic restart")
    }

    private static func expiredSessionAtUnlock(expect: (Bool, String) -> Void) {
        for refuseDisplay in [true, false] {
            let service = C.reset()
            service.clamshellPreferred = false
            service.recoveryCompleted = true
            service.matchingConditions = [.power]
            C.UserDefaults.standard.set(true, forKey: C.DefaultsKey.keepAwakePauseWhenLocked)
            var endReasons: [C.EndReason] = []
            service.onSessionEnded = { endReasons.append($0) }
            service.activate(minutes: 15)
            service.screenLockStateDidChange(locked: true)
            service.endDate = .distantPast
            if refuseDisplay { service.powerAssertions.refused = "PreventUserIdleDisplaySleep" }
            service.screenLockStateDidChange(locked: false)
            if refuseDisplay {
                expect(!service.isActive && endReasons == [.timer],
                       "a refused handoff at unlock delivers the expired timer notification once")
            } else {
                expect(service.isActive && service.sessionTrigger == .automation && endReasons.isEmpty,
                       "a successful handoff at unlock continues without a timer notification")
            }
        }
    }

    private static func powerNotifications(expect: (Bool, String) -> Void) {
        let service = C.reset()
        service.clamshellPreferred = false
        service.recoveryCompleted = true
        service.setPowerMonitoringEnabled(true)
        guard let source = service.powerSourceRunLoopSource else {
            expect(false, "Keep Awake registers its power callback")
            return
        }
        defer {
            service.setPowerMonitoringEnabled(false)
            service.deactivate(reason: .manual)
        }

        // With the default zero delay, a brief source change is still coalesced.
        service.matchingConditions = [.power]
        source.notify()
        expect(!service.isActive, "zero delay preserves the existing power notification debounce")
        C.DispatchQueue.main.advance()
        expect(service.isActive, "the debounced power evaluation starts the automatic session")
        service.matchingConditions = []
        source.notify()
        expect(service.isActive && service.assertionsHeld,
               "a brief unplug retains the session until the default debounce runs")
        service.matchingConditions = [.power]
        source.notify()
        C.DispatchQueue.main.advance()
        expect(service.isActive && service.assertionsHeld && service.assertionReleases == 0
                && service.powerDisconnectEvaluation == nil,
               "a reconnect inside the default debounce leaves the powered session active")

        C.UserDefaults.standard.set(15, forKey: C.DefaultsKey.keepAwakePowerDisconnectDelay)
        service.matchingConditions = []
        source.notify()
        guard let first = service.powerDisconnectEvaluation?.deadline else {
            expect(false, "a reported disconnect sets a deadline in the power callback")
            return
        }
        service.powerSample = (isOnBattery: false, isOnExternalPower: false)
        source.notify()
        expect(service.powerDisconnectEvaluation?.deadline == first,
               "a source description with no power state preserves the original deadline")
        service.matchingConditions = []
        source.notify()
        expect(service.powerDisconnectEvaluation?.deadline == first,
               "a subsequent battery reading does not restart the delay")

        // Deliver both edges before another main-queue evaluation can run.
        service.matchingConditions = [.power]
        source.notify()
        expect(service.isActive && service.assertionsHeld && service.assertionReleases == 0
                && service.powerDisconnectEvaluation == nil,
               "the confirmed reconnect clears the first deadline synchronously")
        service.matchingConditions = []
        source.notify()
        expect(service.powerDisconnectEvaluation.map { $0.deadline > first } == true,
               "a second reported dropout gets a new deadline even before the debounce would fire")
    }

    private static func powerSnapshots(expect: (Bool, String) -> Void) {
        let ac = C.BatteryInfo(percent: 80, isCharging: false, isOnBattery: false, isOnExternalPower: true)
        let missing = C.BatteryInfo(percent: 80, isCharging: false, isOnBattery: false, isOnExternalPower: false)
        let low = C.BatteryInfo(percent: 10, isCharging: false, isOnBattery: true, isOnExternalPower: false)
        func service(delay: Int = 0) -> C.Service {
            let service = C.reset()
            service.clamshellPreferred = false
            service.recoveryCompleted = true
            service.matchingConditions = [.power]
            C.UserDefaults.standard.set(delay, forKey: C.DefaultsKey.keepAwakePowerDisconnectDelay)
            return service
        }

        for automatic in [false, true] {
            let session = service()
            C.UserDefaults.standard.set(10, forKey: C.DefaultsKey.batteryLimit)
            session.powerSamples = [ac, nil, ac, nil, missing, ac]
            if automatic { session.evaluateAutomation() } else { session.activate(minutes: 0) }
            let trigger: C.SessionTrigger = automatic ? .automation : .manual
            for read in 1...6 {
                if read > 1 { session.evaluateAutomation() }
                expect(session.powerReads == read && session.isActive && session.sessionTrigger == trigger
                       && session.assertionReleases == 0 && session.powerDisconnectEvaluation == nil,
                       "\(trigger) uses one source per evaluation and keeps AC through unknown reading \(read)")
            }
            session.matchingConditions = []
            session.evaluateAutomation()
            expect(!session.isActive, "confirmed battery still ends the \(trigger) session without a delay")
        }

        for restore in [false, true] {
            let first = service(delay: 20)
            if restore {
                C.UserDefaults.standard.set(["end": 0.0], forKey: C.DefaultsKey.keepAwakeSessionEnd)
                first.activateOnLaunchIfNeeded()
            } else {
                first.activate(minutes: 0)
            }
            first.matchingConditions = []
            first.evaluateAutomation()
            let deadline = first.powerDisconnectEvaluation?.deadline
            expect(first.isActive && first.sessionTrigger == .manual && first.waitingForPower
                   && deadline != nil && first.assertionReleases == 0,
                   "the first unplug gets a delay even without an intervening AC evaluation (restore \(restore))")
            first.powerSamples = [nil, missing]
            for _ in 0..<3 { first.evaluateAutomation() }
            expect(first.waitingForPower && first.powerDisconnectEvaluation?.deadline == deadline,
                   "unknown and repeated battery readings do not extend the first delay")
            first.matchingConditions = [.power]
            first.evaluateAutomation()
            expect(first.isActive && !first.waitingForPower && first.powerDisconnectEvaluation == nil,
                   "reconnecting clears the manual waiting status and deadline")
            first.deactivate(reason: .manual)
        }

        let stopped = service()
        stopped.evaluateAutomation()
        stopped.toggle()
        stopped.powerSamples = [nil, missing, ac]
        for _ in 0..<3 { stopped.evaluateAutomation() }
        expect(stopped.automationSuppressedUntilConditionsClear && !stopped.isActive,
               "unknown power cannot undo a manual stop while still connected")
        stopped.matchingConditions = []
        stopped.evaluateAutomation()
        stopped.matchingConditions = [.power]
        stopped.evaluateAutomation()
        expect(stopped.isActive, "a confirmed unplug and reconnect release suppression")
        stopped.deactivate(reason: .manual)
        stopped.powerSamples = [nil]
        stopped.evaluateAutomation()
        expect(!stopped.isActive, "the previous session cannot start a new one on an unknown source")

        let cutoff = service(delay: 20)
        cutoff.activate(minutes: 0)
        C.UserDefaults.standard.set(10, forKey: C.DefaultsKey.batteryLimit)
        cutoff.powerSamples = [low, ac]
        var ended: [C.EndReason] = []
        cutoff.onSessionEnded = { ended.append($0) }
        cutoff.evaluateAutomation()
        expect(!cutoff.isActive && ended == [.battery] && cutoff.powerSamples.count == 1,
               "protection checks the same reading that starts the delay")
    }

    private static func powerAtUnlock(expect: (Bool, String) -> Void) {
        let ac = C.BatteryInfo(percent: 80, isCharging: false, isOnBattery: false, isOnExternalPower: true)
        let battery = C.BatteryInfo(percent: 11, isCharging: false, isOnBattery: true, isOnExternalPower: false)
        let low = C.BatteryInfo(percent: 10, isCharging: false, isOnBattery: true, isOnExternalPower: false)
        func paused(automatic: Bool, delay: Int = 5, minutes: Int = 0) -> C.Service {
            let service = C.reset()
            C.BrightnessService.lid = false
            C.UserDefaults.standard.set(true, forKey: C.DefaultsKey.keepAwakePauseWhenLocked)
            C.UserDefaults.standard.set(delay, forKey: C.DefaultsKey.keepAwakePowerDisconnectDelay)
            C.UserDefaults.standard.set(10, forKey: C.DefaultsKey.batteryLimit)
            service.recoveryCompleted = true
            service.matchingConditions = [.power]
            if automatic { service.evaluateAutomation() } else { service.activate(minutes: minutes) }
            C.drain()
            service.screenLockStateDidChange(locked: true)
            C.drain()
            return service
        }

        for automatic in [false, true] {
            let delayed = paused(automatic: automatic)
            delayed.powerSamples = [battery, ac]
            delayed.screenLockStateDidChange(locked: false)
            expect(delayed.waitingForPower && delayed.assertionsHeld && delayed.powerSamples.count == 1
                   && delayed.powerDisconnectEvaluation != nil && delayed.batteryTimer != nil,
                   "an unplug at unlock starts the delay from one reading (automatic \(automatic))")
            delayed.evaluateAutomation()
            expect(delayed.isActive && !delayed.waitingForPower && delayed.powerDisconnectEvaluation == nil,
                   "only a later evaluation can confirm the reconnect")
            delayed.deactivate(reason: .manual)
            C.drain()

            let cutoff = paused(automatic: automatic)
            var reasons = [C.EndReason]()
            cutoff.onSessionEnded = { reasons.append($0) }
            cutoff.powerSamples = [low, ac]
            cutoff.screenLockStateDidChange(locked: false)
            C.drain()
            expect(!cutoff.isActive && reasons == [.battery] && cutoff.powerSamples.count == 1
                   && cutoff.powerAssertions.requests.count == 2 && C.Sudoers.calls == [true, false],
                   "battery protection wins before any unlock reactivation (automatic \(automatic))")

            let immediate = paused(automatic: automatic, delay: 0)
            immediate.matchingConditions = []
            immediate.screenLockStateDidChange(locked: false)
            C.drain()
            expect(!immediate.isActive && immediate.powerAssertions.requests.count == 2
                   && C.Sudoers.calls == [true, false] && immediate.batteryTimer == nil,
                   "unlock without a delay never briefly enables closed-lid mode (automatic \(automatic))")
        }

        let expired = paused(automatic: false, minutes: 15)
        expired.endDate = .distantPast
        expired.powerSamples = [low, ac]
        expired.screenLockStateDidChange(locked: false)
        C.drain()
        expect(!expired.isActive && expired.powerSamples.count == 1 && expired.powerAssertions.requests.count == 2,
               "a rejected timer handoff at unlock cannot start over from a second reading")
    }

    private static func powerDisconnectDelay(expect: (Bool, String) -> Void) {
        func evaluate(_ service: C.Service, matching conditions: Set<KeepAwakeAutomationCondition>) {
            service.matchingConditions = conditions
            service.evaluateAutomation()
        }

        func poweredSession(delay: Int, conditions: Set<KeepAwakeAutomationCondition> = [.power],
                            requireAll: Bool = false) -> C.Service {
            let service = C.reset()
            service.clamshellPreferred = false
            service.recoveryCompleted = true
            C.UserDefaults.standard.set(delay, forKey: C.DefaultsKey.keepAwakePowerDisconnectDelay)
            service.enabledConditions = conditions
            service.requireAll = requireAll
            evaluate(service, matching: conditions)
            return service
        }

        let immediate = poweredSession(delay: 0)
        evaluate(immediate, matching: [])
        expect(!immediate.isActive && !immediate.assertionsHeld,
               "a zero power disconnect delay ends the automatic session immediately")

        let stopped = poweredSession(delay: 20)
        evaluate(stopped, matching: [])
        stopped.toggle()
        expect(!stopped.isActive && !stopped.assertionsHeld && stopped.powerDisconnectEvaluation == nil,
               "switching off during the delay releases assertions and cancels the deadline")
        evaluate(stopped, matching: [.power])
        expect(stopped.isActive && stopped.sessionTrigger == .automation,
               "a new connection starts automation after a stop on battery without an intervening evaluation")
        stopped.deactivate(reason: .manual)

        let stoppedWithApp = poweredSession(delay: 20, conditions: [.power, .runningApps])
        evaluate(stoppedWithApp, matching: [.runningApps])
        stoppedWithApp.toggle()
        evaluate(stoppedWithApp, matching: [.power, .runningApps])
        expect(!stoppedWithApp.isActive && !stoppedWithApp.assertionsHeld
                && stoppedWithApp.powerDisconnectEvaluation == nil,
               "stopping with an Any app still running suppresses automation through reconnection")
        evaluate(stoppedWithApp, matching: [])
        evaluate(stoppedWithApp, matching: [.runningApps])
        expect(stoppedWithApp.isActive, "a new Any match can start a session after all conditions clear")
        stoppedWithApp.deactivate(reason: .manual)

        let all = poweredSession(delay: 20, conditions: [.externalDisplay, .power], requireAll: true)
        evaluate(all, matching: [.externalDisplay])
        expect(all.isActive && all.waitingForPower,
               "All waits for power when the other required condition still matches")
        evaluate(all, matching: [])
        expect(!all.isActive && !all.assertionsHeld && all.powerDisconnectEvaluation == nil,
               "All ends immediately if the external display condition is lost during the delay")

        // Exercise all five-second deadlines in the same pass through the main run loop.
        let manual = poweredSession(delay: 5)
        let infinite = poweredSession(delay: 5)
        infinite.activate(minutes: 0)
        evaluate(infinite, matching: [])
        infinite.powerSample = nil
        expect(infinite.waitingForPower && infinite.powerDisconnectEvaluation != nil,
               "the first unplug of an Infinite replacement starts the manual delay")
        let any = poweredSession(delay: 5, conditions: [.power, .runningApps])
        let allWithDisplay = poweredSession(delay: 5, conditions: [.power, .externalDisplay], requireAll: true)
        let locked = poweredSession(delay: 5)
        let pausedManual = poweredSession(delay: 5)
        pausedManual.activate(minutes: 0)
        let delayed = poweredSession(delay: 5)
        C.UserDefaults.standard.set(true, forKey: C.DefaultsKey.keepAwakePauseWhenLocked)

        evaluate(manual, matching: [])
        manual.activate(minutes: 15)
        let manualEnd = manual.endDate
        expect(manual.isActive && manual.sessionTrigger == .manual && manual.powerDisconnectEvaluation == nil,
               "a manual replacement clears the automatic session's pending stop")

        evaluate(any, matching: [])
        evaluate(any, matching: [.runningApps])
        expect(any.isActive && any.assertionsHeld && !any.waitingForPower,
               "a selected app can take over while an Any session is waiting for power")
        evaluate(allWithDisplay, matching: [.externalDisplay])

        pausedManual.screenLockStateDidChange(locked: true)
        evaluate(pausedManual, matching: [])
        pausedManual.powerSample = nil
        locked.screenLockStateDidChange(locked: true)
        evaluate(locked, matching: [])
        expect(locked.sessionPausedForScreenLock && !locked.assertionsHeld && !locked.waitingForPower,
               "disconnecting power while locked leaves assertions paused")
        locked.screenLockStateDidChange(locked: false)
        expect(locked.isActive && locked.assertionsHeld && locked.waitingForPower,
               "unlocking before the deadline resumes the automatic session on battery")
        locked.screenLockStateDidChange(locked: true)

        evaluate(delayed, matching: [])
        let firstDeadline = delayed.powerDisconnectEvaluation?.deadline
        expect(delayed.isActive && delayed.assertionsHeld && delayed.waitingForPower && firstDeadline != nil,
               "disconnecting power retains the automatic session and its assertions")
        delayed.evaluateAutomation()
        expect(delayed.powerDisconnectEvaluation?.deadline == firstDeadline,
               "repeated evaluations do not extend a disconnect delay")
        evaluate(delayed, matching: [.power])
        expect(delayed.isActive && delayed.assertionsHeld && !delayed.waitingForPower
                && delayed.powerDisconnectEvaluation == nil,
               "reconnecting power cancels the pending stop without releasing assertions")
        evaluate(delayed, matching: [])
        let timeout = Date().addingTimeInterval(7)
        while (delayed.isActive || infinite.isActive || allWithDisplay.isActive || any.powerDisconnectEvaluation != nil),
              Date() < timeout {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        expect(!infinite.isActive && !infinite.assertionsHeld && !infinite.waitingForPower
               && infinite.powerDisconnectEvaluation == nil,
               "a missing reading at expiry cannot renew a confirmed manual disconnect")
        expect(!delayed.isActive && !delayed.assertionsHeld && delayed.powerDisconnectEvaluation == nil,
               "a later disconnect expires on its own and releases assertions")
        delayed.evaluateAutomation()
        expect(!delayed.isActive, "a Mac already on battery cannot start a session through the delay")
        expect(any.isActive && any.assertionsHeld && any.assertionReleases == 0 && any.powerDisconnectEvaluation == nil,
               "a matching Any app keeps the session and assertions past the power deadline")
        evaluate(any, matching: [])
        expect(!any.isActive && !any.assertionsHeld,
               "losing the last Any match after the deadline ends the session immediately")
        expect(!allWithDisplay.isActive && !allWithDisplay.assertionsHeld,
               "reaching the deadline ends an All session with only the display still matching")
        locked.screenLockStateDidChange(locked: false)
        expect(!locked.isActive && !locked.assertionsHeld && locked.powerDisconnectEvaluation == nil,
               "unlocking after the deadline on battery leaves the automatic session stopped")
        pausedManual.screenLockStateDidChange(locked: false)
        expect(!pausedManual.isActive && pausedManual.powerAssertions.requests.count == 2
               && pausedManual.powerDisconnectEvaluation == nil,
               "an expired manual delay with no new reading never reacquires assertions at unlock")
        expect(manual.isActive && manual.assertionsHeld && manualEnd != nil && manual.endDate == manualEnd,
               "the old power deadline leaves the replacement session and its chosen end time intact")
        manual.deactivate(reason: .manual)

        let lowBattery = poweredSession(delay: 20)
        C.UserDefaults.standard.set(10, forKey: C.DefaultsKey.batteryLimit)
        C.SystemInfo.battery = (isOnBattery: true, percent: 11)
        evaluate(lowBattery, matching: [])
        var endReasons: [C.EndReason] = []
        lowBattery.onSessionEnded = { endReasons.append($0) }
        C.SystemInfo.battery = (isOnBattery: true, percent: 10)
        lowBattery.evaluateAutomation()
        expect(endReasons == [.battery] && !lowBattery.isActive && !lowBattery.assertionsHeld
                && lowBattery.powerDisconnectEvaluation == nil,
               "reaching the battery cutoff during the delay ends the session and cancels its deadline")

        let lowBatteryWithApp = poweredSession(delay: 20, conditions: [.power, .runningApps])
        C.UserDefaults.standard.set(10, forKey: C.DefaultsKey.batteryLimit)
        C.SystemInfo.battery = (isOnBattery: true, percent: 5)
        evaluate(lowBatteryWithApp, matching: [.runningApps])
        expect(!lowBatteryWithApp.isActive && !lowBatteryWithApp.assertionsHeld
                && lowBatteryWithApp.powerDisconnectEvaluation == nil,
               "battery protection wins on unplug even if another Any condition still matches")
    }

    /// Issue #4501: a manual session is restored on relaunch, and an Infinite
    /// one has no end time, so only the Power rule can still end it.
    private static func openEndedSessionFollowsPowerRule(expect: (Bool, String) -> Void) {
        let key = C.DefaultsKey.keepAwakeSessionEnd
        func service(delay: Int = 0, conditions: Set<KeepAwakeAutomationCondition> = [.power],
                     requireAll: Bool = false, onPower: Bool = true) -> C.Service {
            let service = C.reset()
            service.clamshellPreferred = false
            service.recoveryCompleted = true
            C.UserDefaults.standard.set(delay, forKey: C.DefaultsKey.keepAwakePowerDisconnectDelay)
            service.enabledConditions = conditions
            service.requireAll = requireAll
            service.matchingConditions = onPower ? [.power] : []
            return service
        }
        func evaluate(_ service: C.Service, matching conditions: Set<KeepAwakeAutomationCondition>) {
            service.matchingConditions = conditions
            service.evaluateAutomation()
        }

        let infinite = service()
        infinite.activate(minutes: 0)
        infinite.evaluateAutomation()
        expect(infinite.isActive && infinite.sessionTrigger == .manual && infinite.endDate == nil,
               "an Infinite manual session stays manual while the Mac is on power")
        evaluate(infinite, matching: [])
        expect(!infinite.isActive && !infinite.assertionsHeld && C.UserDefaults.standard.object(forKey: key) == nil,
               "unplugging ends an Infinite manual session when the Power rule is on, and forgets it")
        evaluate(infinite, matching: [.power])
        expect(infinite.isActive && infinite.sessionTrigger == .automation,
               "plugging back in starts the automatic session again")
        infinite.deactivate(reason: .manual)

        let restored = service(onPower: false)
        C.UserDefaults.standard.set(["end": 0.0], forKey: key)
        restored.activateOnLaunchIfNeeded()
        restored.evaluateAutomation()
        expect(restored.isActive && restored.sessionTrigger == .manual,
               "an Infinite session restored on relaunch while on battery stays on until it has seen power")
        evaluate(restored, matching: [.power])
        evaluate(restored, matching: [])
        expect(!restored.isActive && !restored.assertionsHeld && C.UserDefaults.standard.object(forKey: key) == nil,
               "once plugged in, unplugging ends the restored Infinite session")

        let onBattery = service(onPower: false)
        onBattery.activate(minutes: 0)
        onBattery.evaluateAutomation()
        evaluate(onBattery, matching: [])
        expect(onBattery.isActive && onBattery.sessionTrigger == .manual,
               "an Infinite session started by hand on battery is not ended by the Power rule")
        onBattery.deactivate(reason: .manual)
        let restoredOnPower = service()
        C.UserDefaults.standard.set(["end": 0.0], forKey: key)
        restoredOnPower.activateOnLaunchIfNeeded()
        restoredOnPower.evaluateAutomation()
        expect(restoredOnPower.isActive && restoredOnPower.sessionTrigger == .manual,
               "an Infinite session restored on relaunch while on power keeps running")
        evaluate(restoredOnPower, matching: [])
        expect(!restoredOnPower.isActive, "and it ends when the power goes away later")

        let timed = service()
        timed.activate(minutes: 15)
        let timedEnd = timed.endDate
        evaluate(timed, matching: [])
        expect(timed.isActive && timed.assertionsHeld && timed.endDate == timedEnd,
               "a timed manual session keeps its own end when power is lost")
        timed.deactivate(reason: .manual)

        let ruleOff = service(conditions: [.runningApps], onPower: false)
        ruleOff.activate(minutes: 0)
        ruleOff.evaluateAutomation()
        expect(ruleOff.isActive && ruleOff.sessionTrigger == .manual,
               "an Infinite session is left alone when the Power rule is not enabled")
        ruleOff.deactivate(reason: .manual)

        let desktop = service(onPower: false)
        desktop.powerSample = nil
        desktop.activate(minutes: 0)
        desktop.evaluateAutomation()
        expect(desktop.isActive, "a Mac with no readable battery never loses an Infinite session to the Power rule")
        desktop.deactivate(reason: .manual)

        let anyMode = service(conditions: [.power, .externalDisplay])
        anyMode.activate(minutes: 0)
        evaluate(anyMode, matching: [.externalDisplay])
        expect(anyMode.isActive, "another matching Any condition keeps an Infinite session when power is lost")
        evaluate(anyMode, matching: [])
        expect(!anyMode.isActive, "and losing the last match ends it")

        let anyDelayed = service(delay: 20, conditions: [.power, .runningApps])
        anyDelayed.activate(minutes: 0)
        evaluate(anyDelayed, matching: [.runningApps])
        let deadline = anyDelayed.powerDisconnectEvaluation?.deadline
        expect(anyDelayed.isActive && !anyDelayed.waitingForPower && deadline != nil,
               "another Any match hides the manual wait without cancelling the deadline")
        evaluate(anyDelayed, matching: [])
        expect(anyDelayed.waitingForPower && anyDelayed.powerDisconnectEvaluation?.deadline == deadline,
               "losing the other match reveals only the remaining wait")
        anyDelayed.deactivate(reason: .quit)
        expect(!anyDelayed.waitingForPower && anyDelayed.powerDisconnectEvaluation == nil,
               "quitting cancels the manual wait")

        let allMode = service(conditions: [.power, .externalDisplay], requireAll: true)
        allMode.activate(minutes: 0)
        evaluate(allMode, matching: [.power])
        expect(allMode.isActive, "under All a missing display alone does not end an Infinite session while on power")
        evaluate(allMode, matching: [.externalDisplay])
        expect(!allMode.isActive, "under All losing power ends it even with the display connected")

        let delayed = service(delay: 20)
        delayed.activate(minutes: 0)
        delayed.evaluateAutomation()
        evaluate(delayed, matching: [])
        expect(delayed.isActive && delayed.assertionsHeld && delayed.powerDisconnectEvaluation != nil,
               "the unplug delay applies to an Infinite manual session as well")
        evaluate(delayed, matching: [.power])
        expect(delayed.isActive && delayed.powerDisconnectEvaluation == nil,
               "reconnecting inside the delay keeps the Infinite session")
        delayed.deactivate(reason: .manual)
    }
    /// The cases around issue #4501 that share the same path: the other way a
    /// session starts without the automation, the rule changing under a
    /// running session, the screen lock pause and the closed lid.
    private static func powerRuleSessionNeighbors(expect: (Bool, String) -> Void) {
        func service(delay: Int = 0, conditions: Set<KeepAwakeAutomationCondition> = [.power]) -> C.Service {
            let service = C.reset()
            service.clamshellPreferred = false
            service.recoveryCompleted = true
            C.UserDefaults.standard.set(delay, forKey: C.DefaultsKey.keepAwakePowerDisconnectDelay)
            service.enabledConditions = conditions
            service.matchingConditions = [.power]
            return service
        }
        func evaluate(_ service: C.Service, matching conditions: Set<KeepAwakeAutomationCondition>) {
            service.matchingConditions = conditions
            service.evaluateAutomation()
        }

        let launched = service()
        C.UserDefaults.standard.set(true, forKey: C.DefaultsKey.keepAwakeAutoStart)
        launched.activateOnLaunchIfNeeded()
        launched.evaluateAutomation()
        expect(launched.isActive && launched.sessionTrigger == .launch && launched.endDate == nil,
               "start at launch opens an Infinite session that the automation does not own")
        evaluate(launched, matching: [])
        expect(!launched.isActive && !launched.assertionsHeld,
               "an Infinite session started at launch on power ends when unplugged, like a manual one")

        let ruleAddedLater = service(conditions: [.runningApps])
        ruleAddedLater.activate(minutes: 0)
        ruleAddedLater.evaluateAutomation()
        ruleAddedLater.enabledConditions = [.power]
        ruleAddedLater.evaluateAutomation()
        expect(ruleAddedLater.isActive && ruleAddedLater.sessionTrigger == .manual,
               "switching the Power rule on while plugged in keeps the running Infinite session")
        evaluate(ruleAddedLater, matching: [])
        expect(!ruleAddedLater.isActive, "and the next unplug ends it")

        let ruleRemoved = service(delay: 20)
        ruleRemoved.activate(minutes: 0)
        ruleRemoved.evaluateAutomation()
        evaluate(ruleRemoved, matching: [])
        ruleRemoved.enabledConditions = []
        ruleRemoved.evaluateAutomation()
        expect(ruleRemoved.isActive && ruleRemoved.assertionsHeld && ruleRemoved.sessionTrigger == .manual
               && !ruleRemoved.waitingForPower && ruleRemoved.powerDisconnectEvaluation == nil,
               "switching the Power rule off during the unplug delay leaves the Infinite session to the person")
        ruleRemoved.deactivate(reason: .manual)

        let startedAgain = service()
        startedAgain.activate(minutes: 0)
        startedAgain.evaluateAutomation()
        evaluate(startedAgain, matching: [])
        startedAgain.activate(minutes: 0)
        startedAgain.evaluateAutomation()
        expect(startedAgain.isActive && startedAgain.sessionTrigger == .manual && startedAgain.assertionsHeld
                && C.UserDefaults.standard.object(forKey: C.DefaultsKey.keepAwakeSessionEnd) != nil,
               "turning Keep Awake on again on battery after the rule ended it keeps it on")
        startedAgain.deactivate(reason: .manual)

        let locked = service()
        C.UserDefaults.standard.set(true, forKey: C.DefaultsKey.keepAwakePauseWhenLocked)
        locked.activate(minutes: 0)
        locked.evaluateAutomation()
        locked.screenLockStateDidChange(locked: true)
        evaluate(locked, matching: [])
        expect(locked.isActive && locked.sessionPausedForScreenLock && !locked.assertionsHeld,
               "unplugging while the session is paused for the screen lock waits for the unlock")
        locked.screenLockStateDidChange(locked: false)
        expect(!locked.isActive && !locked.assertionsHeld,
               "unlocking on battery ends the Infinite session instead of resuming it")

        // The fixture starts with the closed-lid preference on and its rule installed.
        let lid = C.reset()
        lid.recoveryCompleted = true
        lid.matchingConditions = [.power]
        lid.activate(minutes: 0)
        C.drain()
        lid.evaluateAutomation()
        expect(lid.isActive && lid.clamshellActive && C.Sudoers.disabled,
               "an Infinite manual session on power holds closed-lid mode")
        C.connectedToPower = false
        evaluate(lid, matching: [])
        C.drain()
        expect(!lid.isActive && !lid.clamshellActive && !C.Sudoers.disabled && C.calls == 1,
               "unplugging with the lid closed ends it, restores lid sleep and asks the Mac to sleep")
    }
}
