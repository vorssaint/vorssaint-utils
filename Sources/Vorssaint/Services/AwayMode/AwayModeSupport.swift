// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Plain decisions behind Away mode, kept apart from the camera, the screen
/// recording, Touch ID and the lock so each can be tested without a lid.
enum AwayModeSupport {
    static let capturesFolderName = "Vorssaint Away Mode"
    /// The lock never waits longer than this for the final photo or for the
    /// recording to close: a camera or an encoder that hangs cannot keep the
    /// Mac unlocked.
    static let lockWatchdogSeconds: TimeInterval = 8

    /// Armed means a closed lid is being watched: the preference is on, Keep
    /// Awake is available, and the closed-lid mode is really in effect.
    static func isArmed(enabled: Bool, featureAvailable: Bool,
                        clamshellActive: Bool, lidClosed: Bool?) -> Bool {
        enabled && featureAvailable && clamshellActive && lidClosed == true
    }

    private static func folderFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter
    }

    static func folderName(for date: Date) -> String {
        folderFormatter().string(from: date)
    }

    /// Only folders named like an episode are ever considered, so anything else
    /// the person keeps in the captures folder is left alone.
    /// `retentionDays` 0 keeps everything.
    static func expiredFolderNames(_ names: [String], now: Date, retentionDays: Int) -> [String] {
        guard retentionDays > 0,
              let cutoff = Calendar.current.date(byAdding: .day, value: -retentionDays, to: now)
        else { return [] }
        let formatter = folderFormatter()
        return names.filter { name in
            guard let date = formatter.date(from: name), formatter.string(from: date) == name
            else { return false }
            return date < cutoff
        }
    }
}

/// How an attempt to start the screen recording ends, and what to do next.
enum AwayModeRecordingSupport {
    /// The display can still be coming back when the lid has only just opened.
    static let maxAttempts = 6
    static let retryDelay: TimeInterval = 0.5
    static let stillInterval: TimeInterval = 2

    enum StartFailure: String, Equatable {
        case permissionMissing = "Screen Recording is not allowed"
        case noDisplay = "no display is online yet"
        case writerFailed = "the video file could not be created"
        case noContent = "the display is not available to capture yet"
        case streamFailed = "the capture stream did not start"
    }

    enum NextStep: Equatable {
        case retry(after: TimeInterval)
        /// The stream cannot start: save a still of the screen every few seconds.
        case captureStills
        case giveUp
    }

    /// `attempt` counts from 1 and names the attempt that just failed. A missing
    /// permission never improves by waiting, and stills need it as much as video.
    static func nextStep(after failure: StartFailure, attempt: Int) -> NextStep {
        if failure == .permissionMissing { return .giveUp }
        return attempt < maxAttempts ? .retry(after: retryDelay) : .captureStills
    }

    static func stillName(index: Int) -> String { String(format: "screen-%02d.png", index) }
}

extension AwayModeSupport {
    static let episodeLogName = "episode.log"

    /// One line of an episode's plain-text log.
    static func logLine(_ message: String, at date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return "\(formatter.string(from: date))  \(message)\n"
    }
}

enum AwayModeAuthResult: Equatable {
    case success
    /// Cancelled, not recognized or interrupted; trying again can work.
    case failed
    /// No usable Touch ID right now (not available, not enrolled, locked out).
    case unavailable
}

/// Everything Away mode does to the outside world. The controller decides
/// when; the service behind this protocol does the actual capture, prompt,
/// lock and file work. All calls happen on the main thread, and every
/// completion is delivered on it.
protocol AwayModeEffects: AnyObject {
    /// Creates the episode's folder; nil when it cannot be created.
    func makeEpisodeFolder(at date: Date) -> URL?
    /// Completes whether or not a photo was written.
    func takePhoto(to url: URL, completion: @escaping () -> Void)
    /// A line for the episode's log file.
    func note(_ message: String)
    func startRecording(in folder: URL)
    /// Completes once the file is closed, or at once when nothing recorded.
    func stopRecording(completion: @escaping () -> Void)
    func authenticate(reason: String?, completion: @escaping (AwayModeAuthResult) -> Void)
    func cancelAuthentication()
    /// Returns the way to cancel the scheduled work.
    func schedule(after seconds: TimeInterval, _ work: @escaping () -> Void) -> () -> Void
    func showRetryPanel(remaining: Int)
    func hideRetryPanel()
    func lockScreen()
    func deleteFolder(_ url: URL)
    func notifyCaptured(in folder: URL)
    func pruneOldEpisodes()
    /// Away mode started or stopped guarding (armed or in an episode). The
    /// background watchdog that locks the Mac if the app is killed follows it.
    func guardingChanged(_ guarding: Bool)
    /// The watchdog vanished while armed; start another.
    func respawnWatchdog()
}

/// The Away mode state machine: idle, armed (lid closed under the closed-lid
/// mode) and an episode (the lid opened while armed). Main thread only.
final class AwayModeController {
    enum Phase: Equatable { case idle, armed, episode }

    private final class Episode {
        let folder: URL?
        var remaining: Int
        var cancelTick: (() -> Void)?
        var cancelWatchdog: (() -> Void)?
        var photoPending = false
        var afterPhoto: [() -> Void] = []
        var authInFlight = false
        var panelShown = false
        var finishing = false
        var disarmedByOwner = false
        var locked = false

        init(folder: URL?, remaining: Int) {
            self.folder = folder
            self.remaining = remaining
        }
    }

    private(set) var phase: Phase = .idle {
        didSet {
            if (oldValue != .idle) != (phase != .idle) { effects?.guardingChanged(phase != .idle) }
        }
    }
    private weak var effects: AwayModeEffects?
    private let now: () -> Date
    private let graceSeconds: () -> Int

    private var enabled = false
    private var featureAvailable = false
    private var clamshellActive = false
    private var lidClosed: Bool?
    private var episode: Episode?
    private var folderToReveal: URL?

    init(effects: AwayModeEffects, now: @escaping () -> Date = Date.init,
         graceSeconds: @escaping () -> Int) {
        self.effects = effects
        self.now = now
        self.graceSeconds = graceSeconds
    }

    /// True while a closed lid is watched or an episode runs: turning Away
    /// mode off must then be confirmed.
    var isGuarding: Bool { phase != .idle }

    // MARK: - Inputs

    /// Called whenever the preference, the feature, the closed-lid mode or the
    /// lid changes. A lid that opens while armed starts exactly one episode;
    /// further reports of the same state change nothing.
    func update(enabled: Bool, featureAvailable: Bool, clamshellActive: Bool, lidClosed: Bool?) {
        let wasArmed = phase == .armed
        self.enabled = enabled
        self.featureAvailable = featureAvailable
        self.clamshellActive = clamshellActive
        self.lidClosed = lidClosed

        if !featureAvailable, episode != nil { expire("Keep Awake was removed") }

        let armedNow = AwayModeSupport.isArmed(enabled: enabled, featureAvailable: featureAvailable,
                                               clamshellActive: clamshellActive, lidClosed: lidClosed)
        switch phase {
        case .idle:
            if armedNow {
                phase = .armed
                effects?.pruneOldEpisodes()
            }
        case .armed:
            if armedNow { return }
            let lidOpened = wasArmed && lidClosed == false
            if lidOpened, enabled, featureAvailable, clamshellActive {
                beginEpisode()
            } else {
                phase = .idle
            }
        case .episode:
            break
        }
    }

    /// An app quit request. During an episode it runs the timeout path at
    /// once and reports that the quit must be cancelled, unless the owner
    /// already confirmed with Touch ID.
    func terminationRequested() -> Bool {
        guard let episode, !episode.disarmedByOwner else { return false }
        expire("quit requested")
        return true
    }

    /// Completes with true straight away when nothing is guarded; otherwise
    /// only after Touch ID. Confirming during an episode also ends the episode.
    func authorize(reason: String, completion: @escaping (Bool) -> Void) {
        guard isGuarding, let effects else { completion(true); return }
        if episode != nil {
            requestAuthentication()
            completion(false)
            return
        }
        effects.authenticate(reason: reason) { result in completion(result == .success) }
    }

    /// The watchdog process ended. One the app retired itself is expected and
    /// changes nothing. Any other end is tampering: an episode goes straight to
    /// its lock, and an armed Mac gets a new watchdog.
    func watchdogExited(retired: Bool) {
        guard !retired else { return }
        if episode != nil {
            effects?.note("watchdog stopped unexpectedly")
            expire("watchdog stopped")
        } else if phase == .armed {
            effects?.respawnWatchdog()
        }
    }

    /// The retry button of the floating panel.
    func retryAuthentication() { requestAuthentication() }

    /// The screen was unlocked: reveal that an episode captured something.
    func screenUnlocked() {
        guard let folder = folderToReveal else { return }
        folderToReveal = nil
        effects?.notifyCaptured(in: folder)
    }

    // MARK: - Episode

    private func beginEpisode() {
        guard let effects else { return }
        phase = .episode
        let folder = effects.makeEpisodeFolder(at: now())
        let episode = Episode(folder: folder, remaining: graceSeconds())
        self.episode = episode
        effects.note("episode started, \(episode.remaining) s to confirm with Touch ID")
        if let folder {
            episode.photoPending = true
            effects.takePhoto(to: folder.appendingPathComponent("photo-1.jpg")) { [weak self, weak episode] in
                guard let self, let episode else { return }
                self.photoFinished(episode)
            }
            effects.startRecording(in: folder)
        }
        scheduleTick(episode)
        requestAuthentication()
    }

    private func photoFinished(_ episode: Episode) {
        episode.photoPending = false
        let waiting = episode.afterPhoto
        episode.afterPhoto = []
        waiting.forEach { $0() }
    }

    private func whenPhotoIdle(_ episode: Episode, _ work: @escaping () -> Void) {
        if episode.photoPending { episode.afterPhoto.append(work) } else { work() }
    }

    private func scheduleTick(_ episode: Episode) {
        episode.cancelTick = effects?.schedule(after: 1) { [weak self, weak episode] in
            guard let self, let episode else { return }
            self.tick(episode)
        }
    }

    private func tick(_ episode: Episode) {
        guard self.episode === episode, !episode.finishing else { return }
        episode.remaining -= 1
        if episode.remaining <= 0 {
            expire("countdown ended without Touch ID")
            return
        }
        if episode.panelShown { effects?.showRetryPanel(remaining: episode.remaining) }
        scheduleTick(episode)
    }

    private func requestAuthentication() {
        guard let episode, !episode.finishing, !episode.authInFlight, let effects else { return }
        episode.authInFlight = true
        effects.authenticate(reason: nil) { [weak self, weak episode] result in
            guard let self, let episode else { return }
            episode.authInFlight = false
            guard self.episode === episode, !episode.finishing else { return }
            switch result {
            case .success:
                self.ownerConfirmed(episode)
            case .failed:
                episode.panelShown = true
                self.effects?.showRetryPanel(remaining: episode.remaining)
            case .unavailable:
                // A locked-out sensor lets the countdown run out and lock.
                break
            }
        }
    }

    /// The owner is back: stop the recording, delete what this episode saved
    /// and leave Away mode on for the next closed lid. No lock.
    private func ownerConfirmed(_ episode: Episode) {
        episode.finishing = true
        episode.disarmedByOwner = true
        effects?.note("owner confirmed with Touch ID, captures deleted")
        stopTimers(episode)
        effects?.hideRetryPanel()
        effects?.stopRecording { [weak self, weak episode] in
            guard let self, let episode else { return }
            self.whenPhotoIdle(episode) {
                if let folder = episode.folder { self.effects?.deleteFolder(folder) }
                self.finish(episode)
            }
        }
    }

    /// The countdown ended, a quit was requested or Keep Awake went away: the
    /// final photo first (the camera may be unavailable once locked), then the
    /// recording is closed, and only then the screen locks.
    private func expire(_ reason: String) {
        guard let episode, !episode.finishing else { return }
        episode.finishing = true
        effects?.note("locking: \(reason)")
        stopTimers(episode)
        effects?.hideRetryPanel()
        effects?.cancelAuthentication()
        episode.cancelWatchdog = effects?.schedule(after: AwayModeSupport.lockWatchdogSeconds) { [weak self, weak episode] in
            guard let self, let episode else { return }
            self.lock(episode)
        }
        let closeRecording = { [weak self, weak episode] in
            guard let self, let episode else { return }
            self.effects?.stopRecording { [weak self, weak episode] in
                guard let self, let episode else { return }
                self.lock(episode)
            }
        }
        guard let folder = episode.folder else { closeRecording(); return }
        whenPhotoIdle(episode) { [weak self] in
            self?.effects?.takePhoto(to: folder.appendingPathComponent("photo-final.jpg"), completion: closeRecording)
        }
    }

    private func lock(_ episode: Episode) {
        guard !episode.locked else { return }
        episode.locked = true
        episode.cancelWatchdog?()
        effects?.lockScreen()
        folderToReveal = episode.folder
        finish(episode)
    }

    private func stopTimers(_ episode: Episode) {
        episode.cancelTick?()
        episode.cancelTick = nil
    }

    private func finish(_ episode: Episode) {
        guard self.episode === episode else { return }
        self.episode = nil
        phase = .idle
        // The lid is usually open by now; a closed one arms again.
        update(enabled: enabled, featureAvailable: featureAvailable,
               clamshellActive: clamshellActive, lidClosed: lidClosed)
    }
}

/// The decisions of the background watchdog: a second copy of this executable,
/// started as `--away-watchdog <parent pid> <parent start time>`, that locks the
/// Mac when its parent dies without having retired it over its stdin pipe.
enum AwayModeWatchdogSupport {
    static let flag = "--away-watchdog"

    struct Target: Equatable {
        let pid: pid_t
        /// Microseconds since 1970 at which the parent started; nil when not given.
        let startTime: UInt64?
    }

    enum Command: Equatable {
        case notRequested
        /// The flag without a usable pid: exit without locking.
        case invalid
        case watch(Target)
    }

    enum ParentState: Equatable { case alive, gone, reused }

    static func command(in arguments: [String]) -> Command {
        guard let index = arguments.firstIndex(of: flag) else { return .notRequested }
        let rest = arguments.dropFirst(index + 1)
        guard let raw = rest.first, let pid = pid_t(raw), pid > 1 else { return .invalid }
        guard let rawStart = rest.dropFirst().first else { return .watch(Target(pid: pid, startTime: nil)) }
        guard let start = UInt64(rawStart) else { return .invalid }
        return .watch(Target(pid: pid, startTime: start))
    }

    /// A pid alone cannot tell the parent from a later process that was given
    /// the same number, so the start time recorded at spawn is compared too.
    /// A reused pid means the parent is gone, and the watchdog treats it so.
    static func state(currentStart: UInt64?, expected: UInt64?) -> ParentState {
        guard let currentStart else { return .gone }
        if let expected, expected != currentStart { return .reused }
        return .alive
    }

    enum PipeEvent: Equatable { case retire, endOfInput }

    /// The watchdog's private pipe from the app. Only the line `retire` ends the
    /// watchdog without a lock; the pipe closing means the app died. `bytes` is
    /// nil at end of input. Anything else is dropped.
    static func consume(_ buffer: inout Data, bytes: Data?) -> PipeEvent? {
        guard let bytes else { return .endOfInput }
        buffer.append(bytes)
        var event: PipeEvent?
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            if line.elementsEqual(Data("retire".utf8)) { event = .retire }
        }
        if buffer.count > 4096 { buffer.removeAll() }
        return event
    }

    /// When the process started, nil if it does not exist or has already exited.
    static func startTime(of pid: pid_t) -> UInt64? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_pid == pid,
              info.kp_proc.p_stat != SZOMB else { return nil }
        let started = info.kp_proc.p_starttime
        return UInt64(started.tv_sec) * 1_000_000 + UInt64(started.tv_usec)
    }
}
