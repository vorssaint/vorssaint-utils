// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum TrackpadGuardTests {
    private final class Lease: TrackpadGuardLeaseHandle {
        private let lock = NSLock()
        private var _alive = true
        private var _restores = true
        private var _stopCount = 0
        private var _beats = 0
        var onStop: (() -> Void)?

        var alive: Bool {
            get { lock.withLock { _alive } }
            set { lock.withLock { _alive = newValue } }
        }
        var restores: Bool {
            get { lock.withLock { _restores } }
            set { lock.withLock { _restores = newValue } }
        }
        var stopCount: Int { lock.withLock { _stopCount } }
        var beats: Int { lock.withLock { _beats } }

        func heartbeat() -> Bool {
            lock.withLock { _beats += 1; return _alive }
        }

        func stop() -> Bool {
            let (callback, result) = lock.withLock { () -> ((() -> Void)?, Bool) in
                _stopCount += 1
                return (onStop, _restores)
            }
            callback?()
            return result
        }
    }

    static func run(_ suite: TestSuite) {
        let native = "com.example.Editor"
        let java = "/Games/JDK/bin/java"
        let wine = "/private/tmp/winetemp-123/WorldOfTanks.exe"
        let apps = [native, java, wine]
        func matches(_ selected: String, bundleID: String?, path: String?) -> Bool {
            TrackpadGuardSupport.matches(apps: [selected], identities: MouseAppExceptionSupport.identities(
                bundleID: bundleID, executablePath: path, readsPath: selected.hasPrefix("/")),
                executablePath: path)
        }
        suite.expect(matches(native, bundleID: native, path: "/different/path"),
                     "a native app matches by bundle ID across install locations")
        suite.expect(!matches(native, bundleID: "com.example.Other", path: "/Apps/Editor"),
                     "a selected bundle cannot match an unrelated app by path")
        suite.expect(matches(java, bundleID: "org.lwjgl.glfw", path: java),
                     "an unbundled game runtime uses the same executable identity as the shared app picker")
        suite.expect(!matches(java, bundleID: nil, path: "/Other/JDK/bin/java"),
                     "selecting one Java runtime does not match another runtime")
        suite.expect(matches(wine, bundleID: nil, path: "/private/tmp/winetemp-999/worldoftanks.EXE"),
                     "a Wine game survives changing temporary executable directories and case")
        suite.expect(!matches(wine, bundleID: nil, path: "/tmp/WargamingErrorMonitor.exe"),
                     "a Wine game does not match its launcher or helpers")
        suite.expect(!TrackpadGuardSupport.matches(apps: apps, identities: [], executablePath: nil)
                     && !TrackpadGuardSupport.matches(apps: [], identities: [native], executablePath: wine),
                     "unknown apps and empty selections never disable input")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("trackpad-guard-identity-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let executable = folder.appendingPathComponent("java")
            let link = folder.appendingPathComponent("launcher-java")
            try Data().write(to: executable)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: executable)
            let selectedLink = MouseAppExceptionSupport.executablePathIdentity(link.path)!
            suite.expect(matches(selectedLink, bundleID: nil, path: executable.path),
                         "a launcher-picked symlink matches the real Java executable reported by macOS")
            suite.expect(matches(selectedLink, bundleID: nil, path: link.path),
                         "the same selection also matches a process reported through its symlink")
        } catch {
            suite.expect(false, "executable symlink fixture can be created: \(error)")
        }
        for enabled in [false, true] {
            for selected in [false, true] {
                for mouse in [false, true] {
                    for active in [false, true] {
                        for awake in [false, true] {
                            suite.expect(TrackpadGuardSupport.shouldIgnore(enabled: enabled,
                                selectedAppInFront: selected, mousePresent: mouse, sessionActive: active, awake: awake)
                                == (enabled && selected && mouse && active && awake),
                                "all five activation conditions are necessary")
                        }
                    }
                }
            }
        }
        for transport in ["USB", "Bluetooth", "Bluetooth Low Energy"] {
            suite.expect(TrackpadGuardSupport.isExternalMouse(conformsToMouse: true, builtIn: false,
                         accelerationType: "HIDMouseAcceleration", transport: transport),
                         "physical \(transport) mice can activate trackpad guard")
        }
        for (mouse, builtIn, type, transport) in [
            (true, true, "HIDMouseAcceleration", "USB"),
            (true, false, "HIDTrackpadAcceleration", "Bluetooth"),
            (true, false, "HIDMouseAcceleration", "Virtual"),
            (true, false, "HIDTrackpadAcceleration", "SPI"),
            (false, false, "HIDMouseAcceleration", "USB"),
        ] {
            suite.expect(!TrackpadGuardSupport.isExternalMouse(conformsToMouse: mouse, builtIn: builtIn,
                         accelerationType: type, transport: transport),
                         "trackpads, internal devices and virtual pointers do not disable the only trackpad")
        }
        suite.expect(TrackpadGuardSupport.restorationTarget(original: 0, current: 1,
                     savedAtCapture: 0, savedNow: 0) == 0,
                     "normal restoration returns the captured runtime value")
        suite.expect(TrackpadGuardSupport.restorationTarget(original: 1, current: 1,
                     savedAtCapture: 1, savedNow: 1) == 1,
                     "a pre-existing global ignore setting remains enabled")
        suite.expect(TrackpadGuardSupport.restorationTarget(original: 0, current: 1,
                     savedAtCapture: 0, savedNow: 1) == 1,
                     "a user enabling macOS's global ignore setting during a lease keeps that choice")
        suite.expect(TrackpadGuardSupport.restorationTarget(original: 1, current: 1,
                     savedAtCapture: 1, savedNow: 0) == 0,
                     "a user disabling the saved global setting takes precedence over the original value")
        suite.expect(TrackpadGuardSupport.restorationTarget(original: 1, current: 0,
                     savedAtCapture: 1, savedNow: 1) == nil,
                     "input already restored by another runtime change is never disabled again on release")
        let lease = Lease()
        let countLock = NSLock()
        var acquisitions = 0
        let notifyQueue = DispatchQueue(label: "test.trackpad-guard.notify")
        let workQueue = DispatchQueue(label: "test.trackpad-guard.work")
        let session = TrackpadGuardSession(workQueue: workQueue, notifyQueue: notifyQueue) { _ in
            countLock.withLock { acquisitions += 1 }
            return lease
        }
        session.update(shouldIgnore: false)
        session.waitForIdle()
        suite.expect(countLock.withLock { acquisitions } == 0 && !session.isIgnoring,
                     "idle notifications do not acquire a lease")
        session.update(shouldIgnore: true)
        session.update(shouldIgnore: true)
        session.waitForIdle()
        session.heartbeat()
        session.waitForIdle()
        suite.expect(countLock.withLock { acquisitions } == 1 && lease.beats == 1 && session.isIgnoring,
                     "repeated app/device events share one active lease and heartbeat")
        session.update(shouldIgnore: false)
        session.update(shouldIgnore: false)
        session.waitForIdle()
        suite.expect(lease.stopCount == 1 && !session.isIgnoring,
                     "leaving any activation condition restores once and tears down the lease")
        session.update(shouldIgnore: true)
        session.waitForIdle()
        lease.alive = false
        session.heartbeat()
        session.waitForIdle()
        session.update(shouldIgnore: true)
        session.waitForIdle()
        suite.expect(session.failed && !session.isIgnoring
                     && countLock.withLock { acquisitions } == 2 && lease.stopCount == 2,
                     "a watchdog failure restores and latches instead of immediately disabling input again")
        session.retry()
        lease.alive = true
        session.update(shouldIgnore: true)
        session.waitForIdle()
        suite.expect(!session.failed && session.isIgnoring && countLock.withLock { acquisitions } == 3,
                     "an explicit retry can acquire a fresh lease")
        lease.restores = false
        suite.expect(!session.stopAndWait() && session.failed && !session.isIgnoring,
                     "a failed restoration cannot be reported as a successful stop")
        let refused = TrackpadGuardSession(workQueue: DispatchQueue(label: "test.trackpad-guard.refused"),
                                           notifyQueue: notifyQueue) { _ in nil }
        refused.update(shouldIgnore: true)
        refused.waitForIdle()
        suite.expect(refused.failed && !refused.isIgnoring, "an unavailable or occupied backend stays hands off")
        suite.expect(refused.stopAndWait(), "a backend that never acquired input does not block app teardown")

        // Stale start discarded before readiness: main-thread caller does not block,
        // and the late lease is torn down off-main without ever activating.
        let started = DispatchSemaphore(value: 0)
        let releaseAcquire = DispatchSemaphore(value: 0)
        let staleLease = Lease()
        var sawIgnoringDuringStale = false
        var sawCancelledDuringStale = false
        var staleAcquireOnMain = true
        weak var staleSessionRef: TrackpadGuardSession?
        let staleSession = TrackpadGuardSession(
            workQueue: DispatchQueue(label: "test.trackpad-guard.stale"),
            notifyQueue: notifyQueue,
            onChange: {
                if staleSessionRef?.isIgnoring == true { sawIgnoringDuringStale = true }
            }
        ) { isCancelled in
            staleAcquireOnMain = Thread.isMainThread
            started.signal()
            _ = releaseAcquire.wait(timeout: .now() + 2)
            sawCancelledDuringStale = isCancelled()
            return staleLease
        }
        staleSessionRef = staleSession
        staleSession.update(shouldIgnore: true)
        suite.expect(started.wait(timeout: .now() + 2) == .success,
                     "lease startup runs asynchronously on the worker queue")
        suite.expect(!staleAcquireOnMain && !staleSession.isIgnoring,
                     "lease handshake stays off the main thread and is not active before readiness")
        // Frontmost app changes away before readiness.
        staleSession.update(shouldIgnore: false)
        releaseAcquire.signal()
        staleSession.waitForIdle()
        notifyQueue.sync {}
        suite.expect(!staleSession.isIgnoring && !staleSession.failed
                     && staleLease.stopCount == 1 && sawCancelledDuringStale && !sawIgnoringDuringStale,
                     "a stale start is cancelled and torn down without activating or latching failure")

        // Cancelled start returning nil does not latch failure.
        let cancelStarted = DispatchSemaphore(value: 0)
        let cancelRelease = DispatchSemaphore(value: 0)
        let cancelSession = TrackpadGuardSession(
            workQueue: DispatchQueue(label: "test.trackpad-guard.cancel"),
            notifyQueue: notifyQueue
        ) { isCancelled in
            cancelStarted.signal()
            _ = cancelRelease.wait(timeout: .now() + 2)
            return isCancelled() ? nil : Lease()
        }
        cancelSession.update(shouldIgnore: true)
        _ = cancelStarted.wait(timeout: .now() + 2)
        cancelSession.update(shouldIgnore: false)
        cancelRelease.signal()
        cancelSession.waitForIdle()
        suite.expect(!cancelSession.failed && !cancelSession.isIgnoring,
                     "aborting a stale handshake before readiness does not latch failure")

        // Rapid true -> false -> true while the first start is still in flight
        // discards the first lease and activates the fresh one.
        let firstStarted = DispatchSemaphore(value: 0)
        let firstRelease = DispatchSemaphore(value: 0)
        let firstLease = Lease()
        let secondLease = Lease()
        var rapidCalls = 0
        let rapidSession = TrackpadGuardSession(
            workQueue: DispatchQueue(label: "test.trackpad-guard.rapid"),
            notifyQueue: notifyQueue
        ) { _ in
            rapidCalls += 1
            if rapidCalls == 1 {
                firstStarted.signal()
                _ = firstRelease.wait(timeout: .now() + 2)
                return firstLease
            }
            return secondLease
        }
        rapidSession.update(shouldIgnore: true)
        _ = firstStarted.wait(timeout: .now() + 2)
        rapidSession.update(shouldIgnore: false)
        rapidSession.update(shouldIgnore: true)
        firstRelease.signal()
        rapidSession.waitForIdle()
        suite.expect(rapidSession.isIgnoring && !rapidSession.failed
                     && firstLease.stopCount == 1 && secondLease.stopCount == 0,
                     "leaving and re-entering before readiness discards the stale lease and activates a fresh one")
        suite.expect(rapidSession.stopAndWait() && secondLease.stopCount == 1 && !rapidSession.isIgnoring,
                     "synchronous teardown stops the active lease before returning")

        // Asynchronous teardown does not block the caller while stop() is slow.
        let stopEntered = DispatchSemaphore(value: 0)
        let stopRelease = DispatchSemaphore(value: 0)
        var stopOnMain = true
        let slowStopLease = Lease()
        slowStopLease.onStop = {
            stopOnMain = Thread.isMainThread
            stopEntered.signal()
            _ = stopRelease.wait(timeout: .now() + 2)
        }
        let slowStopSession = TrackpadGuardSession(
            workQueue: DispatchQueue(label: "test.trackpad-guard.slow-stop"),
            notifyQueue: notifyQueue
        ) { _ in slowStopLease }
        slowStopSession.update(shouldIgnore: true)
        slowStopSession.waitForIdle()
        slowStopSession.update(shouldIgnore: false)
        suite.expect(!slowStopSession.isIgnoring && stopEntered.wait(timeout: .now() + 2) == .success,
                     "normal teardown returns immediately and stops the lease on the worker queue")
        suite.expect(!stopOnMain, "normal lease teardown runs off the main thread")
        stopRelease.signal()
        slowStopSession.waitForIdle()

        // Failed teardown of a discarded stale lease latches failure and blocks a queued fresh start.
        let failedStaleStarted = DispatchSemaphore(value: 0)
        let failedStaleRelease = DispatchSemaphore(value: 0)
        let badStaleLease = Lease()
        badStaleLease.restores = false
        var failedStaleCalls = 0
        let failedStaleSession = TrackpadGuardSession(
            workQueue: DispatchQueue(label: "test.trackpad-guard.failed-stale"),
            notifyQueue: notifyQueue
        ) { _ in
            failedStaleCalls += 1
            if failedStaleCalls == 1 {
                failedStaleStarted.signal()
                _ = failedStaleRelease.wait(timeout: .now() + 2)
                return badStaleLease
            }
            return Lease()
        }
        failedStaleSession.update(shouldIgnore: true)
        _ = failedStaleStarted.wait(timeout: .now() + 2)
        failedStaleSession.update(shouldIgnore: false)
        failedStaleSession.update(shouldIgnore: true)
        failedStaleRelease.signal()
        failedStaleSession.waitForIdle()
        suite.expect(failedStaleSession.failed && !failedStaleSession.isIgnoring
                     && failedStaleCalls == 1 && badStaleLease.stopCount == 1
                     && !failedStaleSession.stopAndWait(),
                     "a failed stale-lease teardown latches failure and blocks a queued fresh start")

        // Failed recovery on the worker queue latches unavailable state even if followed by an idle stopAsync.
        let unrecovered = TrackpadGuardSession(
            workQueue: DispatchQueue(label: "test.trackpad-guard.recover"),
            notifyQueue: notifyQueue,
            recover: { false }
        ) { _ in Lease() }
        unrecovered.recoverPending()
        unrecovered.update(shouldIgnore: false)
        unrecovered.waitForIdle()
        suite.expect(unrecovered.failed && !unrecovered.isIgnoring,
                     "a failed background recovery check survives an idle stop and latches unavailable state")

        suite.expect(AppFeature.trackpadGuard.group == .mouseKeyboard
                     && !AppFeature.trackpadGuard.installedByDefault
                     && AppFeature.trackpadGuard.permissions.isEmpty,
                     "the feature is opt-in and asks for no unrelated permissions")
        suite.expect(AppFeature.trackpadGuard.enabledKeys == [DefaultsKey.trackpadGuardEnabled]
                     && AppFeature.trackpadGuard.settingsDestination == FeatureSettingsDestination(.mouse, sectionAnchor: .trackpadGuard),
                     "availability, enable state and Settings routing share the feature identity")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.trackpadGuardEnabled)
                     && SettingsBackupSupport.exportKeys().contains(DefaultsKey.trackpadGuardApps),
                     "the enable choice and portable app rules participate in backup")
        let payload = SettingsBackupSupport.payload(appVersion: "test") { key in
            key == DefaultsKey.trackpadGuardApps ? apps : nil
        }
        let settings = payload[SettingsBackupSupport.settingsKey] as? [String: Any] ?? [:]
        suite.expect((settings[DefaultsKey.trackpadGuardApps] as? [String]) == [native],
                     "backup exports bundle IDs and keeps executable paths on this Mac")
        let restored = SettingsBackupSupport.restoredExceptionList(
            restored: settings[DefaultsKey.trackpadGuardApps] as? [String] ?? [],
            carried: SettingsBackupSupport.pathIdentities(in: apps))
        suite.expect(restored == apps,
                     "restoring a backup preserves this Mac's local executable selections")
        let imported = SettingsBackupSupport.sanitizedSettings(from: [
            SettingsBackupSupport.formatVersionKey: 1,
            SettingsBackupSupport.settingsKey: [DefaultsKey.trackpadGuardApps: apps],
        ])
        suite.expect((imported?[DefaultsKey.trackpadGuardApps] as? [String]) == [native],
                     "a caller-supplied backup cannot inject executable paths from another Mac")
        for language in AppLanguage.allCases {
            let text = FeatureStrings.trackpadGuard(language)
            suite.expect(!text.title.isEmpty && !text.description.isEmpty && !text.unavailable.isEmpty,
                         "trackpad guard has visible and failure text in \(language.rawValue)")
        }
    }
}
