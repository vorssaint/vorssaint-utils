// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import Combine
import LocalAuthentication
import os

/// Away mode: while Keep Awake runs with the lid closed, opening the lid takes
/// a photo, records the screen and starts a Touch ID countdown. Touch ID in
/// time deletes what was captured; otherwise a final photo is taken and the
/// Mac locks. Captures stay in ~/Movies and never leave the Mac.
///
/// This type owns the side effects (camera, recording, prompt, lock, files).
/// `AwayModeController` decides when each one happens, and `KeepAwakeManager`
/// reports the closed-lid mode and the lid through its existing observer.
final class AwayModeService: ObservableObject {
    static let shared = AwayModeService()
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint",
                                    category: "away-mode")
    private static let unlockNotification = Notification.Name("com.apple.screenIsUnlocked")

    @Published private(set) var enabled: Bool
    @Published private(set) var touchIDAvailable: Bool

    private lazy var controller = AwayModeController(effects: self, graceSeconds: {
        Defaults.sanitizedAwayModeGraceSeconds(UserDefaults.standard.integer(forKey: DefaultsKey.awayModeGraceSeconds))
    })
    private var clamshellActive = false
    private var lidClosed: Bool?
    private var authContext: LAContext?
    private var recordingStart: Task<AwayModeRecording?, Never>?
    private var stillsTask: Task<Void, Never>?
    private var attemptingRecording: AwayModeRecording?
    private var episodeFolder: URL?
    private var recordingURL: URL?
    private var panel: AwayModePanel?
    private var unlockObserver: NSObjectProtocol?
    private var watchdog: WatchdogHandle?
    private var respawns = 0
    private static let maxRespawns = 3

    private var strings: AwayModeStrings { FeatureStrings.awayMode(L10n.shared.language) }

    private init() {
        enabled = UserDefaults.standard.bool(forKey: DefaultsKey.awayModeEnabled)
        touchIDAvailable = Self.touchIDUsable()
    }

    // MARK: - Preference

    /// What `KeepAwakeManager` asks to decide whether its lid observer must
    /// stay registered for Away mode.
    var wantsLidEvents: Bool { enabled && AppFeature.keepAwake.isAvailable }

    func refreshTouchID() {
        let usable = Self.touchIDUsable()
        if touchIDAvailable != usable { touchIDAvailable = usable }
    }

    /// Turning on needs Touch ID to exist and asks for camera access once.
    /// Turning off while armed or during an episode needs Touch ID first.
    func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        if on {
            guard Self.touchIDUsable() else { refreshTouchID(); return }
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                Permissions.shared.requestCamera()
            }
            // Asked now, never at trigger time: without it no recording is made.
            if !CGPreflightScreenCaptureAccess() { Permissions.shared.requestScreenRecording() }
            apply(true)
            return
        }
        // With no usable sensor there is nothing to confirm with. A locked-out
        // one still counts as usable, so a thief cannot skip the check by
        // exhausting it.
        guard Self.touchIDUsable() else { apply(false); return }
        authorize(reason: strings.turnOffReason) { [weak self] allowed in
            if allowed { self?.apply(false) }
        }
    }

    /// Runs `completion` with true straight away unless Away mode is armed or
    /// an episode is running, in which case Touch ID decides.
    func authorize(reason: String, completion: @escaping (Bool) -> Void) {
        controller.authorize(reason: reason, completion: completion)
    }

    /// The retention choice changed: older captures go now. No Touch ID needed.
    func retentionChanged() {
        if enabled, AppFeature.keepAwake.isAvailable { pruneOldEpisodes() }
    }

    private func apply(_ on: Bool) {
        enabled = on
        UserDefaults.standard.set(on, forKey: DefaultsKey.awayModeEnabled)
        // The lid observer decides whether it is still needed and reports the
        // state back through `keepAwakeStateChanged`.
        KeepAwakeManager.shared.awayModePreferenceChanged()
        push()
    }

    // MARK: - Inputs

    /// Called by `KeepAwakeManager` whenever the closed-lid mode or the lid
    /// changes, including the first reading when its observer registers.
    func keepAwakeStateChanged(clamshellActive: Bool, lidClosed: Bool?) {
        self.clamshellActive = clamshellActive
        self.lidClosed = lidClosed
        push()
    }

    /// Keep Awake leaving the hub: nothing stays armed, and an episode in
    /// progress goes straight to its lock.
    func syncWithFeatures() {
        enabled = UserDefaults.standard.bool(forKey: DefaultsKey.awayModeEnabled)
        push()
        // Runs at launch through the Keep Awake binding.
        if enabled, AppFeature.keepAwake.isAvailable { pruneOldEpisodes() }
        if !AppFeature.keepAwake.isAvailable { removeUnlockObserver() }
    }

    private func push() {
        controller.update(enabled: enabled, featureAvailable: AppFeature.keepAwake.isAvailable,
                          clamshellActive: clamshellActive, lidClosed: lidClosed)
    }

    /// True when a quit request must be cancelled because the countdown is
    /// running; the lock path has already started.
    func terminationRequested() -> Bool { controller.terminationRequested() }

    // MARK: - Touch ID

    private static func touchIDUsable() -> Bool {
        var error: NSError?
        if LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) { return true }
        return error.flatMap { LAError.Code(rawValue: $0.code) } == .biometryLockout
    }

    // MARK: - Captures

    private static func capturesRoot() -> URL? {
        FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(AwayModeSupport.capturesFolderName, isDirectory: true)
    }

    /// Only an episode folder inside the captures folder is ever opened.
    static func revealCaptures(atPath path: String) {
        guard let root = capturesRoot() else { return }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        guard url.deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Watchdog

    /// One running watchdog process, retired or not.
    private final class WatchdogHandle {
        let pid: pid_t
        /// The app's end of the private pipe; the watchdog's stdin.
        var pipe: Int32
        var retired = false
        var source: DispatchSourceProcess?
        init(pid: pid_t, pipe: Int32) { self.pid = pid; self.pipe = pipe }

        func closePipe() {
            guard pipe >= 0 else { return }
            close(pipe)
            pipe = -1
        }
    }

    /// The same executable this process runs from, so a Developer build starts
    /// its own copy and never the official app's. Its stdin is a private pipe:
    /// when this process dies, however it dies, the pipe closes and the
    /// watchdog locks. No signal retires it.
    private func spawnWatchdog() {
        guard watchdog == nil, let path = Bundle.main.executablePath else { return }
        let parent = getpid()
        guard let start = AwayModeWatchdogSupport.startTime(of: parent) else { return }
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { return }
        // Not inherited by any other child, and a write after the watchdog is
        // gone is an error instead of a signal.
        _ = fcntl(ends[1], F_SETFD, FD_CLOEXEC)
        _ = fcntl(ends[1], F_SETNOSIGPIPE, 1)
        let pid: pid_t
        do {
            pid = try DetachedProcess.spawn(path, [AwayModeWatchdogSupport.flag, String(parent), String(start)],
                                            stdin: ends[0])
        } catch {
            Self.log.error("away watchdog could not start: \(error.localizedDescription, privacy: .public)")
            close(ends[0]); close(ends[1])
            return
        }
        close(ends[0])
        note("watchdog started, pid \(pid)")
        let handle = WatchdogHandle(pid: pid, pipe: ends[1])
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { [weak self, handle] in
            waitpid(handle.pid, nil, WNOHANG)
            handle.source?.cancel()
            handle.source = nil
            handle.closePipe()
            if self?.watchdog === handle { self?.watchdog = nil }
            // A watchdog the app did not retire was stopped by someone else.
            if !handle.retired { self?.controller.watchdogExited(retired: false) }
        }
        handle.source = source
        source.resume()
        watchdog = handle
    }

    /// Retiring is a message over the private pipe, which nothing else can
    /// write to. The process source reaps the watchdog when it exits.
    private func retireWatchdog() {
        guard let handle = watchdog else { return }
        handle.retired = true
        watchdog = nil
        let line = Array("retire\n".utf8)
        _ = write(handle.pipe, line, line.count)
    }

    /// A clean quit while only armed retires the watchdog first, so a
    /// legitimate quit (an update's relaunch, a logout) never locks. Only a
    /// kill leaves the watchdog to lock. Waits for it to go, so its exit can
    /// never be seen before the retirement message.
    func retireWatchdogForTermination() {
        guard let handle = watchdog else { return }
        retireWatchdog()
        for _ in 0..<100 {
            if waitpid(handle.pid, nil, WNOHANG) != 0 { return }
            usleep(10_000)
        }
    }

    private func removeUnlockObserver() {
        guard let unlockObserver else { return }
        DistributedNotificationCenter.default().removeObserver(unlockObserver)
        self.unlockObserver = nil
    }
}

// MARK: - Effects

extension AwayModeService: AwayModeEffects {
    func makeEpisodeFolder(at date: Date) -> URL? {
        guard let root = Self.capturesRoot() else { return nil }
        let folder = root.appendingPathComponent(AwayModeSupport.folderName(for: date), isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            episodeFolder = folder
            return folder
        } catch {
            episodeFolder = nil
            Self.log.error("away folder could not be created: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func takePhoto(to url: URL, completion: @escaping () -> Void) {
        AwayModePhotoCapture.capture(to: url) { [weak self] result in
            self?.note("\(url.lastPathComponent): \(result)")
            completion()
        }
    }

    /// The video is written by AVAssetWriter with the default mode; photos and
    /// the log are owner-only, so it is too.
    private static func makePrivate(_ url: URL) {
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// A plain-text line in the episode folder, for an owner who cannot read
    /// the system log. Never creates the folder, so a deleted episode stays gone.
    func note(_ message: String) {
        Self.log.notice("away: \(message, privacy: .public)")
        guard let folder = episodeFolder else { return }
        let url = folder.appendingPathComponent(AwayModeSupport.episodeLogName)
        let data = Data(AwayModeSupport.logLine(message, at: Date()).utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else if FileManager.default.createFile(atPath: url.path, contents: data,
                                                 attributes: [.posixPermissions: 0o600]) == false {
            return
        }
    }

    func startRecording(in folder: URL) {
        // Never prompts at trigger time: a missing grant just means no recording.
        guard CGPreflightScreenCaptureAccess() else {
            note("recording skipped: \(AwayModeRecordingSupport.StartFailure.permissionMissing.rawValue)")
            return
        }
        let url = folder.appendingPathComponent("screen.mov")
        recordingURL = url
        recordingStart = Task { @MainActor [weak self] in
            var attempt = 1
            while let self, !Task.isCancelled {
                let (recording, prepareFailure) = await AwayModeRecording.prepare(url: url)
                var failure = prepareFailure
                if let recording {
                    self.attemptingRecording = recording
                    failure = await recording.start()
                    self.attemptingRecording = nil
                    if failure == nil {
                        Self.makePrivate(url)
                        self.note("recording started on attempt \(attempt)")
                        return recording
                    }
                    await recording.stop()
                }
                guard let failure, !Task.isCancelled else { return nil }
                self.note("recording attempt \(attempt) failed: \(failure.rawValue)")
                switch AwayModeRecordingSupport.nextStep(after: failure, attempt: attempt) {
                case .retry(let delay):
                    attempt += 1
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                case .captureStills:
                    self.note("falling back to a screenshot every \(Int(AwayModeRecordingSupport.stillInterval)) s")
                    self.stillsTask = Task { @MainActor [weak self] in
                        await AwayModeScreenshots.capture(into: folder) { self?.note($0) }
                    }
                    return nil
                case .giveUp:
                    return nil
                }
            }
            return nil
        }
    }

    func stopRecording(completion: @escaping () -> Void) {
        let start = recordingStart
        recordingStart = nil
        start?.cancel()
        attemptingRecording?.cancel()
        guard start != nil || stillsTask != nil else { completion(); return }
        Task { @MainActor [weak self] in
            if let recording = await start?.value {
                let written = await recording.stop()
                if let url = self?.recordingURL { Self.makePrivate(url) }
                self?.note(written ? "recording stopped, screen.mov written" : "recording stopped, no playable file")
            }
            // Started by the retry loop above, so it exists only after that ended.
            if let stills = self?.stillsTask {
                self?.stillsTask = nil
                stills.cancel()
                await stills.value
                self?.note("screenshots stopped")
            }
            completion()
        }
    }

    func authenticate(reason: String?, completion: @escaping (AwayModeAuthResult) -> Void) {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            completion(.unavailable)
            return
        }
        authContext?.invalidate()
        authContext = context
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                               localizedReason: reason ?? strings.episodeReason) { success, error in
            DispatchQueue.main.async { [weak self] in
                if self?.authContext === context { self?.authContext = nil }
                if success {
                    completion(.success)
                    return
                }
                switch (error as NSError?).flatMap({ LAError.Code(rawValue: $0.code) }) {
                case .biometryLockout, .biometryNotAvailable, .biometryNotEnrolled:
                    completion(.unavailable)
                default:
                    completion(.failed)
                }
            }
        }
    }

    func cancelAuthentication() {
        authContext?.invalidate()
        authContext = nil
    }

    func schedule(after seconds: TimeInterval, _ work: @escaping () -> Void) -> () -> Void {
        let item = DispatchWorkItem(block: work)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
        return { item.cancel() }
    }

    func showRetryPanel(remaining: Int) {
        let panel = panel ?? AwayModePanel()
        self.panel = panel
        panel.show(remaining: remaining) { [weak self] in self?.controller.retryAuthentication() }
    }

    func hideRetryPanel() {
        panel?.hide()
        panel = nil
    }

    func lockScreen() {
        note("locking the screen")
        // Registered first, so the unlock that follows cannot be missed.
        removeUnlockObserver()
        unlockObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.unlockNotification, object: nil, queue: .main) { [weak self] _ in
                self?.removeUnlockObserver()
                self?.controller.screenUnlocked()
            }
        ScreenLock.lock()
    }

    func deleteFolder(_ url: URL) {
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func notifyCaptured(in folder: URL) {
        let strings = strings
        Notifier.postAwayModeCapture(title: strings.notificationTitle, body: strings.notificationBody,
                                     folder: folder)
    }

    func guardingChanged(_ guarding: Bool) {
        if guarding {
            spawnWatchdog()
        } else {
            respawns = 0
            retireWatchdog()
            episodeFolder = nil
        }
    }

    func respawnWatchdog() {
        // A watchdog that cannot stay up must not turn into a spawn loop.
        guard respawns < Self.maxRespawns else {
            Self.log.error("away watchdog keeps stopping; not restarting it")
            return
        }
        respawns += 1
        spawnWatchdog()
    }

    func pruneOldEpisodes() {
        guard let root = Self.capturesRoot() else { return }
        let days = Defaults.sanitizedAwayModeRetentionDays(
            UserDefaults.standard.integer(forKey: DefaultsKey.awayModeRetentionDays))
        guard days > 0 else { return }
        DispatchQueue.global(qos: .utility).async {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
            for name in AwayModeSupport.expiredFolderNames(names, now: Date(), retentionDays: days) {
                let url = root.appendingPathComponent(name, isDirectory: true)
                // A link is never followed out of the captures folder.
                let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
                guard values?.isSymbolicLink != true else { continue }
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
