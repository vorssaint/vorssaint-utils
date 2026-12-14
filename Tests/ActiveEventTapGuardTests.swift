// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Verifies `ActiveEventTapGuard`'s reset latch, race rejection, re-arm refusal,
/// live WindowServer probing (bypassing stale `AXIsProcessTrusted` and
/// `CGPreflightPostEventAccess` caches), screen-lock deferral, burst detection,
/// settling, and `Permissions.startOver` ordering.
enum ActiveEventTapGuardTests {
    static func run(_ suite: TestSuite) {
        testResetLatchAndListenOnlyPassthrough(suite)
        testConcurrentCreationRaceDuringReset(suite)
        testEnableRefusedWhenRevokedOrResetting(suite)
        testProbeStrategyBypassesStaleCaches(suite)
        testLockedSessionDefersWithoutFalseRevoke(suite)
        testActivityDrivenRevocationAndTrailingBurst(suite)
        testRegrantClearsRevokedState(suite)
        testWaitForActiveTapsToSettleAndStragglerInvalidation(suite)
        PermissionsStartOverContract.run(suite)
    }

    private static func makePort() -> CFMachPort? {
        CFMachPortCreate(kCFAllocatorDefault, { _, _, _, _ in }, nil, nil)
    }

    private static let noopCallback: CGEventTapCallBack = { _, _, event, _ in
        Unmanaged.passUnretained(event)
    }

    private static func testResetLatchAndListenOnlyPassthrough(_ suite: TestSuite) {
        suite.run("active tap guard reset latch and listenOnly passthrough") {
            let queue = DispatchQueue(label: "test.active-tap-guard.latch")
            var createdPorts: [CFMachPort] = []
            let guardObj = ActiveEventTapGuard(
                probeQueue: queue,
                mainDelivery: { $0() },
                makePort: { _, _, _, _, _, _ in
                    guard let p = makePort() else { return nil }
                    createdPorts.append(p)
                    return p
                },
                setPortEnabled: { _, _ in },
                invalidatePort: { CFMachPortInvalidate($0) },
                isPortValid: { CFMachPortIsValid($0) },
                axIsProcessTrusted: { true },
                preflightPostEventAccess: { true },
                probeWindowServerTap: { true },
                sessionAllowsProbe: { true },
                settleOwners: {}
            )

            suite.expect(guardObj.allowsActiveTaps, "active taps are allowed initially")
            let activePort = guardObj.createTap(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: 0, callback: noopCallback, userInfo: nil)
            suite.expect(activePort != nil && guardObj.trackedActivePortCount == 1,
                         "a created defaultTap is tracked")

            let listenPort = guardObj.createTap(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                eventsOfInterest: 0, callback: noopCallback, userInfo: nil)
            suite.expect(listenPort != nil && guardObj.trackedActivePortCount == 1,
                         "listenOnly taps pass through without entering active port tracking")

            let first = guardObj.beginPermissionReset()
            let second = guardObj.beginPermissionReset()
            suite.expect(!guardObj.allowsActiveTaps, "reset latch immediately disallows active taps")

            let blocked = guardObj.createTap(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: 0, callback: noopCallback, userInfo: nil)
            suite.expect(blocked == nil, "defaultTap creation is refused while a reset token is held")

            let listenDuringReset = guardObj.createTap(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                eventsOfInterest: 0, callback: noopCallback, userInfo: nil)
            suite.expect(listenDuringReset != nil, "listenOnly creation is unaffected by active-tap reset latch")

            guardObj.endPermissionReset(first)
            guardObj.endPermissionReset(first) // idempotent double-end
            suite.expect(!guardObj.allowsActiveTaps,
                         "double-ending one token never unlocks while another reset token is held")

            guardObj.endPermissionReset(second)
            suite.expect(guardObj.allowsActiveTaps,
                         "releasing the final reset token restores active tap allowance")

            guardObj.unregisterActiveTap(activePort)
            suite.expect(guardObj.trackedActivePortCount == 0, "unregistering removes the tracked port")
            for p in createdPorts { CFMachPortInvalidate(p) }
        }
    }

    private static func testConcurrentCreationRaceDuringReset(_ suite: TestSuite) {
        suite.run("active tap guard rejects port created mid-reset") {
            let queue = DispatchQueue(label: "test.active-tap-guard.race")
            var disabled: [CFMachPort] = []
            var invalidated: [CFMachPort] = []
            var token: ActiveEventTapGuard.ResetToken?
            var guardRef: ActiveEventTapGuard?
            let guardObj = ActiveEventTapGuard(
                probeQueue: queue,
                mainDelivery: { $0() },
                makePort: { _, _, _, _, _, _ in
                    guard let p = makePort() else { return nil }
                    // Simulate beginPermissionReset() racing while CGEvent.tapCreate was in flight.
                    token = guardRef?.beginPermissionReset()
                    return p
                },
                setPortEnabled: { port, enable in
                    if !enable { disabled.append(port) }
                },
                invalidatePort: { port in
                    invalidated.append(port)
                    CFMachPortInvalidate(port)
                },
                isPortValid: { CFMachPortIsValid($0) },
                axIsProcessTrusted: { true },
                preflightPostEventAccess: { true },
                probeWindowServerTap: { true },
                sessionAllowsProbe: { true },
                settleOwners: {}
            )
            guardRef = guardObj

            let port = guardObj.createTap(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: 0, callback: noopCallback, userInfo: nil)
            suite.expect(port == nil, "a port created concurrently with a permission reset is never returned")
            suite.expect(guardObj.trackedActivePortCount == 0, "the raced port is not retained in tracking")
            suite.expect(disabled.count == 1 && invalidated.count == 1,
                         "the raced port is immediately disabled and invalidated")
            if let token { guardObj.endPermissionReset(token) }
        }
    }

    private static func testEnableRefusedWhenRevokedOrResetting(_ suite: TestSuite) {
        suite.run("active tap guard refuses enable when disallowed") {
            let queue = DispatchQueue(label: "test.active-tap-guard.enable")
            var enableCalls: [Bool] = []
            let guardObj = ActiveEventTapGuard(
                probeQueue: queue,
                mainDelivery: { $0() },
                makePort: { _, _, _, _, _, _ in makePort() },
                setPortEnabled: { _, enable in enableCalls.append(enable) },
                invalidatePort: { CFMachPortInvalidate($0) },
                isPortValid: { CFMachPortIsValid($0) },
                axIsProcessTrusted: { true },
                preflightPostEventAccess: { true },
                probeWindowServerTap: { true },
                sessionAllowsProbe: { true },
                settleOwners: {}
            )
            guard let port = guardObj.createTap(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: 0, callback: noopCallback, userInfo: nil) else {
                suite.expect(false, "expected fixture port")
                return
            }

            guardObj.setEnabled(tap: port, enable: true)
            suite.expect(enableCalls == [true], "enable passes through when allowed")

            let token = guardObj.beginPermissionReset()
            guardObj.setEnabled(tap: port, enable: true)
            suite.expect(enableCalls == [true, false],
                         "an enable attempt during a permission reset actively disables the port instead")
            guardObj.endPermissionReset(token)
            guardObj.unregisterActiveTap(port)
            CFMachPortInvalidate(port)
        }
    }

    private static func testProbeStrategyBypassesStaleCaches(_ suite: TestSuite) {
        suite.run("active tap guard switches to WindowServer probe after first tap attempt") {
            let queue = DispatchQueue(label: "test.active-tap-guard.probe")
            var axTrusted = true
            var preflightResult = true
            var wsResult = true
            var preflightCalls = 0
            var wsCalls = 0
            var shouldFailCreate = false

            let guardObj = ActiveEventTapGuard(
                probeQueue: queue,
                mainDelivery: { $0() },
                makePort: { _, _, _, _, _, _ in shouldFailCreate ? nil : makePort() },
                setPortEnabled: { _, _ in },
                invalidatePort: { CFMachPortInvalidate($0) },
                isPortValid: { CFMachPortIsValid($0) },
                axIsProcessTrusted: { axTrusted },
                preflightPostEventAccess: { preflightCalls += 1; return preflightResult },
                probeWindowServerTap: { wsCalls += 1; return wsResult },
                sessionAllowsProbe: { true },
                settleOwners: {}
            )

            // Before any defaultTap attempt: uses CGPreflightPostEventAccess (uncached, no prompt).
            suite.expect(guardObj.probeLiveAccessibility() == .granted && preflightCalls == 1 && wsCalls == 0,
                         "before the first active tap attempt, live check uses CGPreflightPostEventAccess")

            // If AXIsProcessTrusted is false: short-circuits to .revoked without touching SkyLight.
            axTrusted = false
            suite.expect(guardObj.probeLiveAccessibility() == .revoked && preflightCalls == 1 && wsCalls == 0,
                         "untrusted AX short-circuits immediately to revoked")
            axTrusted = true

            // Even a FAILED defaultTap creation marks hasAttemptedActiveTap so later grants are
            // not trapped behind SkyLight's permanently cached false preflight result.
            shouldFailCreate = true
            preflightResult = false // simulates permanently cached false after failed requestAccess
            wsResult = true         // simulates later System Settings grant succeeding in WindowServer
            _ = guardObj.createTap(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: 0, callback: noopCallback, userInfo: nil)
            queue.sync {}
            suite.expect(guardObj.probeLiveAccessibility() == .granted && wsCalls >= 1 && preflightCalls == 1,
                         "after a failed active tap attempt, probing switches to WindowServer and recovers on grant")

            // Simulate tccutil reset: BOTH AXIsProcessTrusted and CGPreflightPostEventAccess stay stale true,
            // while WindowServer rejects zero-mask tap creation.
            preflightResult = true
            wsResult = false
            suite.expect(guardObj.probeLiveAccessibility() == .revoked,
                         "WindowServer probe detects tccutil revocation despite stale true AX and preflight caches")
        }
    }

    private static func testLockedSessionDefersWithoutFalseRevoke(_ suite: TestSuite) {
        suite.run("active tap guard defers probe while session is locked or inactive") {
            let queue = DispatchQueue(label: "test.active-tap-guard.lock")
            var sessionAllows = false
            var wsCalls = 0
            var disabledCount = 0
            var revokedNotifications = 0
            var liveChangeNotifications = 0

            let guardObj = ActiveEventTapGuard(
                probeQueue: queue,
                mainDelivery: { $0() },
                makePort: { _, _, _, _, _, _ in makePort() },
                setPortEnabled: { _, enable in if !enable { disabledCount += 1 } },
                invalidatePort: { CFMachPortInvalidate($0) },
                isPortValid: { CFMachPortIsValid($0) },
                axIsProcessTrusted: { true },
                preflightPostEventAccess: { true },
                probeWindowServerTap: { wsCalls += 1; return false },
                sessionAllowsProbe: { sessionAllows },
                settleOwners: {}
            )
            guardObj.onAccessRevoked = { revokedNotifications += 1 }
            guardObj.onLiveAccessibilityChanged = { _ in liveChangeNotifications += 1 }

            let port = guardObj.createTap(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: 0, callback: noopCallback, userInfo: nil)
            suite.expect(port != nil, "created active port")

            var waiterAnswer: Bool?
            guardObj.verifyLiveAccess(force: true) { waiterAnswer = $0 }
            queue.sync {}
            suite.expect(wsCalls == 0 && guardObj.allowsActiveTaps && disabledCount == 0
                            && revokedNotifications == 0 && liveChangeNotifications == 0
                            && waiterAnswer == true,
                         "a locked or switched-away session defers probing without falsely revoking live taps")

            // Conversely, if an explicit in-app tccutil reset succeeded while locked (or with stale probes),
            // always mark revoked without waiting on caches.
            let grantedAfterReset = guardObj.verifyLiveAccessAfterReset(resetSucceeded: true)
            suite.expect(!grantedAfterReset && !guardObj.allowsActiveTaps && disabledCount == 1,
                         "a succeeded tccutil reset during a deferred session still marks access revoked")

            // Fresh ungranted launch with no active taps attempted never triggers spurious teardown callback.
            var spuriousTeardown = 0
            let freshGuard = ActiveEventTapGuard(
                probeQueue: queue,
                mainDelivery: { $0() },
                makePort: { _, _, _, _, _, _ in nil },
                setPortEnabled: { _, _ in },
                invalidatePort: { CFMachPortInvalidate($0) },
                isPortValid: { CFMachPortIsValid($0) },
                axIsProcessTrusted: { false },
                preflightPostEventAccess: { false },
                probeWindowServerTap: { false },
                sessionAllowsProbe: { true },
                settleOwners: {}
            )
            freshGuard.onAccessRevoked = { spuriousTeardown += 1 }
            freshGuard.verifyLiveAccess(force: true)
            queue.sync {}
            suite.expect(spuriousTeardown == 0 && !freshGuard.allowsActiveTaps,
                         "ungranted startup with no active taps does not run redundant tap teardown")

            sessionAllows = true
            guardObj.unregisterActiveTap(port)
            if let port { CFMachPortInvalidate(port) }
        }
    }

    private static func testActivityDrivenRevocationAndTrailingBurst(_ suite: TestSuite) {
        suite.run("active tap guard detects revocation from input activity and trailing burst") {
            let queue = DispatchQueue(label: "test.active-tap-guard.activity")
            var now: TimeInterval = 100
            var wsGranted = true
            var wsCalls = 0
            var disabledOnBackground = false
            var mainBlocks: [() -> Void] = []
            var revokedEvents = 0
            var liveChanges: [Bool] = []

            let guardObj = ActiveEventTapGuard(
                probeQueue: queue,
                mainDelivery: { mainBlocks.append($0) },
                makePort: { _, _, _, _, _, _ in makePort() },
                setPortEnabled: { _, enable in
                    if !enable { disabledOnBackground = true }
                },
                invalidatePort: { CFMachPortInvalidate($0) },
                isPortValid: { CFMachPortIsValid($0) },
                axIsProcessTrusted: { true },
                preflightPostEventAccess: { true },
                probeWindowServerTap: { wsCalls += 1; return wsGranted },
                sessionAllowsProbe: { true },
                settleOwners: {},
                clock: { now },
                verificationInterval: 1.0,
                trailingVerificationDelay: 0.05
            )
            guardObj.onAccessRevoked = { revokedEvents += 1 }
            guardObj.onLiveAccessibilityChanged = { liveChanges.append($0) }

            // No active ports tracked: activity returns true and spawns zero probes.
            suite.expect(guardObj.noteActiveTapActivity() && wsCalls == 0,
                         "activity with no tracked ports performs zero OS probes")

            guard let port = guardObj.createTap(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: 0, callback: noopCallback, userInfo: nil) else {
                suite.expect(false, "expected port")
                return
            }

            // First click triggers immediate probe (granted).
            suite.expect(guardObj.noteActiveTapActivity(), "initial click is allowed")
            queue.sync {}
            suite.expect(wsCalls == 1 && !disabledOnBackground, "first click runs immediate probe")
            for block in mainBlocks { block() }
            mainBlocks.removeAll()

            // Revoke externally 0.1s later (within verificationInterval) and click once:
            // trailing check must still catch the revocation and disable the port on background queue.
            now += 0.1
            wsGranted = false
            suite.expect(guardObj.noteActiveTapActivity(), "burst click schedules trailing verification")
            let deadline = Date(timeIntervalSinceNow: 1.0)
            while !disabledOnBackground && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.01)
            }
            queue.sync {}
            suite.expect(disabledOnBackground && !guardObj.allowsActiveTaps,
                         "trailing verification disables active ports immediately off-thread before main runs")
            suite.expect(!guardObj.noteActiveTapActivity(),
                         "subsequent tap activity fails open immediately once revoked")
            suite.expect(revokedEvents == 0, "revocation teardown waits for main delivery")
            for block in mainBlocks { block() }
            mainBlocks.removeAll()
            suite.expect(revokedEvents == 1 && liveChanges == [true, false],
                         "main delivery tears down features and publishes false accessibility")

            guardObj.unregisterActiveTap(port)
            CFMachPortInvalidate(port)
        }
    }

    private static func testRegrantClearsRevokedState(_ suite: TestSuite) {
        suite.run("active tap guard recovers when Accessibility is re-granted") {
            let queue = DispatchQueue(label: "test.active-tap-guard.regrant")
            var wsGranted = false
            var liveChanges: [Bool] = []
            let guardObj = ActiveEventTapGuard(
                probeQueue: queue,
                mainDelivery: { $0() },
                makePort: { _, _, _, _, _, _ in makePort() },
                setPortEnabled: { _, _ in },
                invalidatePort: { CFMachPortInvalidate($0) },
                isPortValid: { CFMachPortIsValid($0) },
                axIsProcessTrusted: { true },
                preflightPostEventAccess: { true },
                probeWindowServerTap: { wsGranted },
                sessionAllowsProbe: { true },
                settleOwners: {}
            )
            guardObj.onLiveAccessibilityChanged = { liveChanges.append($0) }

            let port = guardObj.createTap(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: 0, callback: noopCallback, userInfo: nil)
            guardObj.verifyLiveAccess(force: true)
            queue.sync {}
            suite.expect(!guardObj.allowsActiveTaps && guardObj.isRevoked,
                         "revoked probe marks guard revoked")

            wsGranted = true
            guardObj.verifyLiveAccess(force: true)
            queue.sync {}
            suite.expect(guardObj.allowsActiveTaps && !guardObj.isRevoked && liveChanges == [false, true],
                         "re-granting clears revoked state and notifies permission observers")

            guardObj.unregisterActiveTap(port)
            if let port { CFMachPortInvalidate(port) }
        }
    }

    private static func testWaitForActiveTapsToSettleAndStragglerInvalidation(_ suite: TestSuite) {
        suite.run("active tap guard settles shared loops and invalidates straggler ports") {
            let queue = DispatchQueue(label: "test.active-tap-guard.settle")
            var now: TimeInterval = 50
            var settledOwners = 0
            var disabledPorts: [CFMachPort] = []
            var invalidatedPorts: [CFMachPort] = []

            let guardObj = ActiveEventTapGuard(
                probeQueue: queue,
                mainDelivery: { $0() },
                makePort: { _, _, _, _, _, _ in makePort() },
                setPortEnabled: { port, enable in if !enable { disabledPorts.append(port) } },
                invalidatePort: { port in
                    invalidatedPorts.append(port)
                    CFMachPortInvalidate(port)
                },
                isPortValid: { CFMachPortIsValid($0) },
                axIsProcessTrusted: { true },
                preflightPostEventAccess: { true },
                probeWindowServerTap: { true },
                sessionAllowsProbe: { true },
                settleOwners: { settledOwners += 1 },
                clock: { now },
                sleepSlice: { now += $0 }
            )

            // Case 1: owner invalidates port during settleOwners() — returns cleanly without timeout invalidation.
            guard let cleanPort = guardObj.createTap(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: 0, callback: noopCallback, userInfo: nil) else {
                suite.expect(false, "expected clean port")
                return
            }
            CFMachPortInvalidate(cleanPort)
            guardObj.waitForActiveTapsToSettle(timeout: 0.05)
            suite.expect(settledOwners == 1 && invalidatedPorts.isEmpty && guardObj.trackedActivePortCount == 0,
                         "already-invalidated ports clear cleanly on settle")

            // Case 2: straggler port stays valid past timeout — guard force-disables and invalidates it.
            guard let straggler = guardObj.createTap(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: 0, callback: noopCallback, userInfo: nil) else {
                suite.expect(false, "expected straggler port")
                return
            }
            guardObj.waitForActiveTapsToSettle(timeout: 0.03)
            suite.expect(settledOwners == 2 && !CFMachPortIsValid(straggler)
                            && invalidatedPorts.count == 1 && guardObj.trackedActivePortCount == 0
                            && disabledPorts.contains(where: { $0 === straggler }),
                         "a straggler port still valid after timeout is force-disabled and invalidated")

            // Shared run-loop settlers stay safe whether or not the thread has started.
            PointerTapRunLoop.settleIfStarted(timeout: 0.05)
            MainHandledTap.settleIfStarted(timeout: 0.05)
        }
    }
}

/// Runs the production `Permissions.startOver` body against doubles to verify
/// that Accessibility resets latch, suspend, disable, and settle all active
/// taps before invoking `tccutil`, while Screen Recording leaves taps alone.
enum PermissionsStartOverContract {
    enum PermissionKind { case accessibility, screenRecording }
    static var events: [String] = []
    static var tccStatus: Int32 = 0
    static var liveAfterReset = false
    static var activeResetTokens = 0

    enum Bundle {
        static let main = MainBundle()
        struct MainBundle { let bundleIdentifier: String? = "com.vorssaint.tests" }
    }
    enum DispatchQueue {
        static let main = Queue()
        enum QoS { case userInitiated }
        static func global(qos: QoS) -> Queue { main }
        final class Queue {
            var pending: [() -> Void] = []
            func async(execute: @escaping () -> Void) { pending.append(execute) }
            func flush() {
                while !pending.isEmpty { pending.removeFirst()() }
            }
        }
    }
    enum Shell {
        static func run(_ path: String, _ args: [String]) -> (status: Int32, output: String) {
            let service = args.count > 1 ? args[1] : ""
            events.append("tccutil \(service)")
            return (tccStatus, "")
        }
    }
    enum SelfUninstall {
        static func suspendActiveEventTapsForAccessibilityReset() {
            events.append("suspend active taps")
        }
        static func resumeAvailableAccessibilityFeatures() {
            events.append("resume accessibility features")
        }
    }
    final class ActiveEventTapGuard {
        static let shared = ActiveEventTapGuard()
        struct Token {}
        func beginPermissionReset() -> Token {
            activeResetTokens += 1
            events.append("begin reset")
            return Token()
        }
        func endPermissionReset(_ token: Token) {
            activeResetTokens -= 1
            events.append("end reset")
        }
        func emergencyDisableAllActiveTaps() {
            events.append("emergency disable")
        }
        func waitForActiveTapsToSettle(timeout: TimeInterval) {
            events.append("settle taps")
        }
        func verifyLiveAccessAfterReset(resetSucceeded: Bool) -> Bool {
            events.append("verify after reset(\(resetSucceeded))")
            return liveAfterReset
        }
    }
    class HostBase {
        var accessibility = true
        func refreshActivePermissions() { events.append("refresh active") }
        func scheduleActivePermissionPolling() { events.append("schedule polling") }
        func requestAccessibility() { events.append("request accessibility") }
        func requestScreenRecording() { events.append("request screen recording") }
    }

    static func run(_ suite: TestSuite) {
        suite.run("permissions startOver active tap safety contract") {
            func reset(status: Int32, liveGranted: Bool) -> Host {
                events = []
                tccStatus = status
                liveAfterReset = liveGranted
                activeResetTokens = 0
                return Host()
            }

            let revokedHost = reset(status: 0, liveGranted: false)
            revokedHost.startOver(.accessibility)
            DispatchQueue.main.flush()
            suite.expect(
                activeResetTokens == 0
                    && !revokedHost.accessibility
                    && events == [
                        "begin reset",
                        "suspend active taps",
                        "emergency disable",
                        "settle taps",
                        "tccutil Accessibility",
                        "verify after reset(true)",
                        "end reset",
                        "schedule polling",
                        "request accessibility",
                    ],
                "accessibility startOver latches, suspends and settles taps before tccutil and requests afresh, found \(events)"
            )

            let failedResetHost = reset(status: 1, liveGranted: true)
            failedResetHost.startOver(.accessibility)
            DispatchQueue.main.flush()
            suite.expect(
                activeResetTokens == 0
                    && failedResetHost.accessibility
                    && events == [
                        "begin reset",
                        "suspend active taps",
                        "emergency disable",
                        "settle taps",
                        "tccutil Accessibility",
                        "verify after reset(false)",
                        "end reset",
                        "schedule polling",
                        "resume accessibility features",
                    ],
                "failed accessibility startOver releases the latch and restores features when access remains granted, found \(events)"
            )

            let srHost = reset(status: 0, liveGranted: true)
            srHost.startOver(.screenRecording)
            DispatchQueue.main.flush()
            suite.expect(
                activeResetTokens == 0
                    && events == [
                        "tccutil ScreenCapture",
                        "refresh active",
                        "request screen recording",
                    ],
                "screenRecording startOver runs without suspending active input taps, found \(events)"
            )
        }
    }
}
