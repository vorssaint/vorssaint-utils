// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The production coordinator is extracted into Service. These doubles stand in
/// for the clock, the mixer and Apple Events; no test touches a real player.
enum NotchAudioFocusContract {
    typealias Selection = NotchPlaybackSource.Selection

    /// Runs jobs in due order on a clock that only moves when told to.
    final class Scheduler {
        private var jobs: [(due: TimeInterval, order: Int, run: () -> Void)] = []
        private var order = 0
        private var now: TimeInterval = 0
        private let origin = DispatchTime.now()
        func async(execute run: @escaping () -> Void) { add(0, run) }
        func asyncAfter(deadline: DispatchTime, execute work: DispatchWorkItem) {
            add(delay(deadline)) { if !work.isCancelled { work.perform() } }
        }
        func asyncAfter(deadline: DispatchTime, execute run: @escaping () -> Void) { add(delay(deadline), run) }
        /// Deadlines are taken from the real clock, a few milliseconds late at most.
        private func delay(_ deadline: DispatchTime) -> TimeInterval {
            let real = Double(deadline.uptimeNanoseconds) - Double(DispatchTime.now().uptimeNanoseconds)
            return (real / 1e7).rounded(.up) / 100
        }
        private func add(_ delay: TimeInterval, _ run: @escaping () -> Void) {
            order += 1
            jobs.append((now + delay, order, run))
        }
        func advance(_ seconds: TimeInterval) {
            let end = now + seconds
            while let next = jobs.indices.filter({ jobs[$0].due <= end })
                .min(by: { (jobs[$0].due, jobs[$0].order) < (jobs[$1].due, jobs[$1].order) }) {
                let job = jobs.remove(at: next)
                now = max(now, job.due)
                job.run()
            }
            now = end
        }
    }
    enum DispatchQueue { static var main = Scheduler() }
    enum AppFeature {
        case audioFocus
        static var installed = true
        var isAvailable: Bool { Self.installed }
    }
    enum UserDefaults {
        static let standard = Preferences()
        final class Preferences {
            var off: Set<String> = []
            func bool(forKey key: String) -> Bool { !off.contains(key) }
        }
    }
    enum AppVolumeMixer {
        static var shared = Mixer()
        final class Mixer {
            var available = true
            var gains: [Selection: Float] = [:]
            func currentFocusGain(for selection: Selection) -> Float { gains[selection] ?? 1 }
            func setFocusGain(_ gain: Float, for selection: Selection) -> Bool {
                guard available else { return false }
                gains[selection] = gain >= 0.999 ? nil : gain
                return true
            }
            func clearFocusGain(for selection: Selection) { gains[selection] = nil }
            func clearAllFocusGains() { gains = [:] }
        }
    }
    enum NotchMusicAutomation {
        static var result = VorssaintTests.NotchMusicAutomation.FocusAutomationResult.succeeded
        static var sent: [String] = []
        static func sendFocus(pause: Bool, to selection: Selection) -> VorssaintTests.NotchMusicAutomation.FocusAutomationResult {
            sent.append((pause ? "pause " : "play ") + selection.bundleIdentifier)
            return result
        }
        static func scriptableBrowserBundleID(for selection: Selection) -> String? {
            VorssaintTests.NotchMusicAutomation.scriptableBrowserBundleID(for: selection)
        }
        static func sharesBrowser(_ first: Selection, _ second: Selection) -> Bool {
            VorssaintTests.NotchMusicAutomation.sharesBrowser(first, second)
        }
    }
    static func reset() {
        DispatchQueue.main = Scheduler()
        AppVolumeMixer.shared = .init()
        AppFeature.installed = true
        UserDefaults.standard.off = []
        NotchMusicAutomation.result = .succeeded
        NotchMusicAutomation.sent = []
    }
}

enum NotchAudioFocusTests {
    private static func source(
        pid: Int32,
        bundle: String,
        music: Bool,
        playing: Bool,
        hasTrack: Bool = true
    ) -> NotchPlaybackSource {
        NotchPlaybackSource(
            pid: pid,
            bundleIdentifier: bundle,
            isMusicApp: music,
            isPlaying: playing,
            hasTrack: hasTrack
        )
    }

    static func run(_ suite: TestSuite) {
        let spotify = source(pid: 100, bundle: "com.spotify.client", music: true, playing: true)
        let spotifyPaused = source(pid: 100, bundle: "com.spotify.client", music: true, playing: false)
        let browser = source(pid: 200, bundle: "com.google.Chrome", music: false, playing: true)
        let browserPaused = source(pid: 200, bundle: "com.google.Chrome", music: false, playing: false)
        let ping = source(pid: 300, bundle: "com.tinyspeck.slackmacgap", music: false, playing: true, hasTrack: false)

        // Initial snapshot never interrupts already-playing sources.
        var tracker = NotchAudioFocusTracker()
        suite.expect(
            tracker.update(sources: [spotify, browser], resumeWhenStopped: true)
                == .init(),
            "initial snapshot leaves already-playing sources alone"
        )

        // Starting a browser video pauses background Spotify.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotify], resumeWhenStopped: true)
        let interrupted = tracker.update(sources: [spotify, browser], resumeWhenStopped: true)
        suite.expect(
            interrupted == .init(pause: [spotify.selection], focused: browser.selection),
            "starting another media source pauses the currently playing background source"
        )

        // Non-media / trackless clients never interrupt playback.
        suite.expect(
            tracker.update(sources: [spotifyPaused, browser, ping], resumeWhenStopped: true)
                == .init(),
            "trackless notifications never trigger audio focus switches"
        )

        // Stopping the interrupting source schedules resume after the grace period.
        let waiting = tracker.update(sources: [spotifyPaused, browserPaused], resumeWhenStopped: true)
        suite.expect(
            waiting.pause.isEmpty && waiting.awaitsResume,
            "stopping the interrupting source schedules a delayed resume"
        )

        // If the interrupting source restarts before the grace fires, resume does nothing.
        suite.expect(
            tracker.resumeIfIdle(sources: [spotifyPaused, browser], resumeWhenStopped: true) == nil,
            "resume is cancelled when media is playing again"
        )

        // Once idle past the grace period, Spotify resumes and its own echo does not pause anything.
        suite.expect(
            tracker.resumeIfIdle(sources: [spotifyPaused, browserPaused], resumeWhenStopped: true)
                == spotify.selection,
            "resumes the focus-paused music app once all sources remain stopped"
        )
        suite.expect(
            tracker.update(sources: [spotify, browserPaused], resumeWhenStopped: true)
                == .init(),
            "resuming the paused source suppresses any echo transition"
        )
        suite.expect(
            tracker.resumeIfIdle(sources: [spotifyPaused, browserPaused], resumeWhenStopped: true) == nil,
            "a source is never resumed twice after already being restored"
        )

        // Manual pause before any interruption is never auto-resumed.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotifyPaused], resumeWhenStopped: true)
        _ = tracker.update(sources: [spotifyPaused, browser], resumeWhenStopped: true)
        let afterManualPause = tracker.update(sources: [spotifyPaused, browserPaused], resumeWhenStopped: true)
        suite.expect(
            afterManualPause == .init()
                && tracker.resumeIfIdle(sources: [spotifyPaused, browserPaused], resumeWhenStopped: true) == nil,
            "a player the user had already paused is never auto-resumed"
        )

        // Manual resume of Spotify while browser plays flips focus and pauses the browser.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotify], resumeWhenStopped: true)
        _ = tracker.update(sources: [spotify, browser], resumeWhenStopped: true)
        _ = tracker.update(sources: [spotifyPaused, browser], resumeWhenStopped: true)
        let flipped = tracker.update(sources: [spotify, browser], resumeWhenStopped: true)
        suite.expect(
            flipped == .init(pause: [browser.selection], focused: spotify.selection),
            "resuming the background player switches focus and pauses the other player"
        )

        // Quitting the interrupting app still allows resuming Spotify.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotify], resumeWhenStopped: true)
        _ = tracker.update(sources: [spotify, browser], resumeWhenStopped: true)
        let afterQuit = tracker.update(sources: [spotifyPaused], resumeWhenStopped: true)
        suite.expect(
            afterQuit.awaitsResume
                && tracker.resumeIfIdle(sources: [spotifyPaused], resumeWhenStopped: true)
                    == spotify.selection,
            "closing the interrupting app lets focus resume the paused player"
        )

        // Resume disabled leaves background music paused.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotify], resumeWhenStopped: false)
        let pausedNoResume = tracker.update(sources: [spotify, browser], resumeWhenStopped: false)
        suite.expect(
            pausedNoResume == .init(pause: [spotify.selection], focused: browser.selection)
                && tracker.update(sources: [spotifyPaused, browserPaused], resumeWhenStopped: false)
                    == .init(),
            "disabling auto-resume keeps the paused background player paused"
        )

        // Quitting the paused app drops it from resume candidates.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotify], resumeWhenStopped: true)
        _ = tracker.update(sources: [spotify, browser], resumeWhenStopped: true)
        suite.expect(
            tracker.update(sources: [browserPaused], resumeWhenStopped: true).awaitsResume == false,
            "a paused player that exited is dropped from resume candidates"
        )

        // 5-app stack: Quaver -> Brave -> Safari -> Apple Music -> Spotify.
        // Switching forward always pauses/mutes every other playing source;
        // stopping the top app resumes ONLY the single most recently active one.
        let quaver = source(pid: 150, bundle: "com.quaver.app", music: true, playing: true)
        let quaverPaused = source(pid: 150, bundle: "com.quaver.app", music: true, playing: false)
        let safari = source(pid: 400, bundle: "com.apple.Safari", music: false, playing: true)
        let safariPaused = source(pid: 400, bundle: "com.apple.Safari", music: false, playing: false)
        let music = source(pid: 500, bundle: "com.apple.Music", music: true, playing: true)
        let musicPaused = source(pid: 500, bundle: "com.apple.Music", music: true, playing: false)
        let bravePWA = source(pid: 600, bundle: "com.brave.Browser.app.agimnkijcaahngcdmfeangaknmldooml", music: false, playing: true)
        let bravePWAPaused = source(pid: 600, bundle: "com.brave.Browser.app.agimnkijcaahngcdmfeangaknmldooml", music: false, playing: false)
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [quaver], resumeWhenStopped: true)
        _ = tracker.update(sources: [quaver, bravePWA], resumeWhenStopped: true)
        _ = tracker.update(sources: [quaver, bravePWA, safari], resumeWhenStopped: true)
        _ = tracker.update(sources: [quaver, bravePWA, safari, music], resumeWhenStopped: true)
        let fiveWay = tracker.update(sources: [quaver, bravePWA, safari, music, spotify], resumeWhenStopped: true)
        suite.expect(
            fiveWay.pause.count == 4 && fiveWay.focused == spotify.selection,
            "starting a 5th app pauses/mutes all four other active sources"
        )
        // Even if Quaver & Brave (higher PID, muted) still report playing, stopping Spotify resumes Apple Music ONLY.
        let r1 = tracker.resumeIfIdle(
            sources: [quaver, bravePWA, safariPaused, musicPaused, spotifyPaused],
            resumeWhenStopped: true, ignoringYielded: [quaver.selection, bravePWA.selection]
        )
        _ = tracker.update(sources: [quaver, bravePWA, safariPaused, music, spotifyPaused], resumeWhenStopped: true, ignoringYielded: [quaver.selection, bravePWA.selection])
        let r2 = tracker.resumeIfIdle(
            sources: [quaver, bravePWA, safariPaused, musicPaused, spotifyPaused],
            resumeWhenStopped: true, ignoringYielded: [quaver.selection, bravePWA.selection]
        )
        _ = tracker.update(sources: [quaver, bravePWA, safari, musicPaused, spotifyPaused], resumeWhenStopped: true, ignoringYielded: [quaver.selection, bravePWA.selection])
        let r3 = tracker.resumeIfIdle(
            sources: [quaver, bravePWAPaused, safariPaused, musicPaused, spotifyPaused],
            resumeWhenStopped: true, ignoringYielded: [quaver.selection]
        )
        let r4 = tracker.resumeIfIdle(
            sources: [quaverPaused, bravePWAPaused, safariPaused, musicPaused, spotifyPaused],
            resumeWhenStopped: true
        )
        suite.expect(
            r1 == music.selection
                && r2 == safari.selection
                && r3 == bravePWA.selection
                && r4 == quaver.selection,
            "stopping players across 5 apps unwinds strictly one at a time in reverse focus order"
        )
        suite.expect(
            tracker.resumeIfIdle(
                sources: [quaverPaused, bravePWAPaused, safariPaused, musicPaused, spotifyPaused],
                resumeWhenStopped: true
            ) == nil,
            "no stale app resumes after the 5-app stack drains"
        )

        // Switching back to Quaver after Brave stops still reports focused = quaver
        // so any residual mute/fade state is always cleared even when toPause is empty.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [quaver, bravePWAPaused], resumeWhenStopped: true)
        _ = tracker.update(sources: [quaver, bravePWA], resumeWhenStopped: true)
        _ = tracker.update(sources: [quaverPaused, bravePWAPaused], resumeWhenStopped: true)
        let restartedAlone = tracker.update(sources: [quaver, bravePWAPaused], resumeWhenStopped: true)
        suite.expect(
            restartedAlone == .init(focused: quaver.selection),
            "restarting a muted/paused player alone still reports it as focused so gain is restored"
        )

        // Muted unpausable app (still isPlaying == true): changing tracks while
        // in the background does NOT steal focus; changing tracks while frontmost DOES.
        let qTrack1 = NotchPlaybackSource(pid: 150, bundleIdentifier: "com.quaver.app", isMusicApp: true, isPlaying: true, hasTrack: true, trackKey: "Song A")
        let qTrack2 = NotchPlaybackSource(pid: 150, bundleIdentifier: "com.quaver.app", isMusicApp: true, isPlaying: true, hasTrack: true, trackKey: "Song B")
        let qTrack3 = NotchPlaybackSource(pid: 150, bundleIdentifier: "com.quaver.app", isMusicApp: true, isPlaying: true, hasTrack: true, trackKey: "Song C")
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [qTrack1, bravePWAPaused], resumeWhenStopped: true)
        _ = tracker.update(sources: [qTrack1, bravePWA], resumeWhenStopped: true, frontmostPID: bravePWA.pid)
        let bgAdvance = tracker.update(
            sources: [qTrack2, bravePWA],
            resumeWhenStopped: true,
            ignoringYielded: [qTrack2.selection], frontmostPID: bravePWA.pid
        )
        let fgSwitch = tracker.update(
            sources: [qTrack3, bravePWA],
            resumeWhenStopped: true,
            ignoringYielded: [qTrack3.selection], frontmostPID: qTrack3.pid
        )
        suite.expect(
            bgAdvance == .init()
                && fgSwitch == .init(pause: [bravePWA.selection], focused: qTrack3.selection),
            "track change in a muted player steals focus only when that player is frontmost"
        )

        // trackKey round-trips through NotchPlaybackSource.decode and drops oversized values.
        let oversized = NotchPlaybackSource(pid: 150, bundleIdentifier: "com.quaver.app", isMusicApp: true, isPlaying: true, hasTrack: true, trackKey: String(repeating: "a", count: 300))
        suite.expect(
            NotchPlaybackSource.decode([qTrack1.reply]).first?.trackKey == "Song A"
                && NotchPlaybackSource.decode([oversized.reply]).first?.trackKey == nil,
            "trackKey decodes cleanly and enforces the 256-byte limit"
        )

        // Focus commands round-trip through the bounded pipe protocol without requiring playback context.
        let pauseCmd = NotchPlaybackCommand.focusPause(spotify.selection)
        let resumeCmd = NotchPlaybackCommand.focusResume(browser.selection)
        suite.expect(
            !pauseCmd.requiresPlaybackContext
                && !resumeCmd.requiresPlaybackContext
                && pauseCmd.message.flatMap(NotchPlaybackRequest.init(message:))?.command == pauseCmd
                && resumeCmd.message.flatMap(NotchPlaybackRequest.init(message:))?.command == resumeCmd,
            "focus pause and resume commands round-trip cleanly through NotchPlaybackRequest"
        )

        // Chromium PWA bundle IDs map back to their parent browser; unrelated apps stay nil.
        suite.expect(
            NotchMusicAutomation.parentChromiumBrowserBundleID(
                for: "com.brave.Browser.app.agimnkijcaahngcdmfeangaknmldooml"
            ) == "com.brave.Browser"
                && NotchMusicAutomation.parentChromiumBrowserBundleID(
                    for: "com.google.Chrome.app.abcdefgh"
                ) == "com.google.Chrome"
                && NotchMusicAutomation.parentChromiumBrowserBundleID(for: "com.apple.Safari") == nil
                && NotchMusicAutomation.parentChromiumBrowserBundleID(for: "com.spotify.client.app.foo") == nil,
            "only Chromium PWA bundle IDs resolve to their parent browser"
        )

        // Browser JS AppleScript errors distinguish disabled JS settings (8, 12, message) from other failures.
        suite.expect(
            NotchMusicAutomation.browserJSFocusResult(
                errorNumber: 12, errorMessage: "Blocked", bundleID: "com.brave.Browser", name: "Brave"
            ) == .browserJSDisabled(bundleID: "com.brave.Browser", name: "Brave")
                && NotchMusicAutomation.browserJSFocusResult(
                    errorNumber: 8, errorMessage: "Denied", bundleID: "com.apple.Safari", name: "Safari"
                ) == .browserJSDisabled(bundleID: "com.apple.Safari", name: "Safari")
                && NotchMusicAutomation.browserJSFocusResult(
                    errorNumber: -1, errorMessage: "Executing javascript is disabled", bundleID: "com.google.Chrome", name: "Chrome"
                ) == .browserJSDisabled(bundleID: "com.google.Chrome", name: "Chrome")
                && NotchMusicAutomation.browserJSFocusResult(
                    errorNumber: -1728, errorMessage: "Can't get window 1", bundleID: "com.apple.Safari", name: "Safari"
                ) == .failed,
            "browser JS error classification distinguishes disabled JS from ordinary scripting failures"
        )

        // Readings keep arriving while a player fades out or is about to pause.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotify], resumeWhenStopped: true)
        _ = tracker.update(sources: [spotify, browser], resumeWhenStopped: true)
        _ = tracker.update(sources: [spotify, browser], resumeWhenStopped: true,
                           ignoringYielded: [spotify.selection])
        _ = tracker.update(sources: [spotifyPaused, browser], resumeWhenStopped: true)
        suite.expect(
            tracker.update(sources: [spotifyPaused, browserPaused], resumeWhenStopped: true)
                .awaitsResume,
            "a reading during the fade does not forget the player to resume"
        )

        // With resuming off, idle playback must not make the tracker start over.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotifyPaused, browserPaused], resumeWhenStopped: false)
        _ = tracker.resumeIfIdle(sources: [spotifyPaused, browserPaused], resumeWhenStopped: false)
        _ = tracker.update(sources: [spotify, browserPaused], resumeWhenStopped: false)
        suite.expect(
            tracker.update(sources: [spotify, browser], resumeWhenStopped: false).pause
                == [spotify.selection]
                && tracker.currentFocus == browser.selection,
            "idle playback with resuming off keeps following the players"
        )

        suite.expect(
            NotchMusicAutomation.sharesBrowser(
                .init(pid: 1, bundleIdentifier: "com.google.Chrome.app.abc"),
                .init(pid: 2, bundleIdentifier: "com.google.Chrome"))
                && !NotchMusicAutomation.sharesBrowser(
                    .init(pid: 1, bundleIdentifier: "com.google.Chrome"),
                    .init(pid: 2, bundleIdentifier: "com.brave.Browser")),
            "a browser and its own web apps count as one, different browsers do not"
        )

        coordinator(suite, spotify: spotify, spotifyPaused: spotifyPaused, browser: browser, browserPaused: browserPaused)
    }

    private static func coordinator(_ suite: TestSuite, spotify: NotchPlaybackSource, spotifyPaused: NotchPlaybackSource,
                                    browser: NotchPlaybackSource, browserPaused: NotchPlaybackSource) {
        typealias Contract = NotchAudioFocusContract
        var mixer: Contract.AppVolumeMixer.Mixer { Contract.AppVolumeMixer.shared }
        func advance(_ seconds: TimeInterval) { Contract.DispatchQueue.main.advance(seconds) }
        /// Spotify plays, then the browser takes focus.
        func interrupted(mixerAvailable: Bool = true) -> Contract.Service {
            Contract.reset()
            mixer.available = mixerAvailable
            let service = Contract.Service()
            service.syncAudioFocus()
            service.processAudioFocus(sources: [spotify])
            service.processAudioFocus(sources: [spotify, browser])
            return service
        }
        func answer(_ service: Contract.Service) { service.focusQueue.advance(0); advance(0) }
        defer { Contract.reset() }

        // Off: a reading costs nothing and publishes nothing.
        Contract.reset()
        Contract.UserDefaults.standard.off = [DefaultsKey.audioFocusEnabled]
        var service = Contract.Service()
        service.syncAudioFocus()
        for _ in 0..<50 { service.processAudioFocus(sources: [spotify, browser]) }
        suite.expect(service.publications == 0 && service.launches == 0 && mixer.gains.isEmpty
                     && Contract.NotchMusicAutomation.sent.isEmpty,
                     "audio focus that is off launches, publishes and sends nothing")
        Contract.reset()
        Contract.AppFeature.installed = false
        service = Contract.Service()
        service.syncAudioFocus()
        suite.expect(!service.wantsAudioFocus && service.launches == 0,
                     "audio focus stays off while it is not installed")

        // Fade, pause, extra readings, then resume.
        service = interrupted()
        advance(0.4)
        let midFade = mixer.currentFocusGain(for: spotify.selection)
        service.processAudioFocus(sources: [spotify, browser])
        suite.expect(midFade > 0 && midFade < 1 && Contract.NotchMusicAutomation.sent.isEmpty,
                     "the player fades before it is asked to pause")
        advance(0.6)
        answer(service)
        service.processAudioFocus(sources: [spotify, browser])
        suite.expect(Contract.NotchMusicAutomation.sent == ["pause com.spotify.client"]
                     && mixer.currentFocusGain(for: spotify.selection) == 0
                     && service.mutedByFocus == [spotify.selection],
                     "a player asked to pause stays silent and on record until a reading shows it paused")
        service.processAudioFocus(sources: [spotifyPaused, browser])
        suite.expect(mixer.gains[spotify.selection] == nil && service.yieldedToFocus.isEmpty,
                     "a paused player gets its level back")
        service.processAudioFocus(sources: [spotifyPaused, browserPaused])
        advance(1.2)
        answer(service)
        suite.expect(Contract.NotchMusicAutomation.sent.last == "play com.spotify.client",
                     "the paused player resumes once the other one stops")
        service.processAudioFocus(sources: [spotify, browserPaused])
        advance(1)
        suite.expect(mixer.gains.isEmpty, "a resumed player ends at full level")

        // Without the mixer there is no fade, and the readings still arrive.
        service = interrupted(mixerAvailable: false)
        answer(service)
        service.processAudioFocus(sources: [spotify, browser])
        service.processAudioFocus(sources: [spotifyPaused, browser])
        service.processAudioFocus(sources: [spotifyPaused, browserPaused])
        advance(1.2)
        answer(service)
        suite.expect(Contract.NotchMusicAutomation.sent == ["pause com.spotify.client", "play com.spotify.client"],
                     "pausing and resuming work without the mixer")

        // A player nothing can pause is held silent, then given back.
        service = interrupted()
        Contract.NotchMusicAutomation.result = .failed
        advance(1)
        answer(service)
        advance(3)
        service.processAudioFocus(sources: [spotify, browser])
        suite.expect(service.commands == [.focusPause(spotify.selection)]
                     && mixer.currentFocusGain(for: spotify.selection) == 0,
                     "an unpausable player falls back to the adapter and stays silent")
        service.processAudioFocus(sources: [spotify, browserPaused])
        advance(2)
        suite.expect(mixer.gains.isEmpty && service.mutedByFocus.isEmpty
                     && Contract.NotchMusicAutomation.sent.count == 1,
                     "an unpausable player is heard again, without a play command")

        // The mixer row can leave while its player fades back in.
        service = interrupted()
        advance(1)
        service.processAudioFocus(sources: [spotifyPaused, browser])
        service.processAudioFocus(sources: [spotifyPaused, browserPaused])
        advance(1.4)
        let fadingIn = mixer.currentFocusGain(for: spotify.selection)
        mixer.available = false
        advance(1)
        suite.expect(fadingIn > 0 && fadingIn < 1 && mixer.gains.isEmpty,
                     "a row that leaves mid-fade does not come back quiet")

        // A muted player that quits leaves nothing behind.
        service = interrupted()
        advance(1)
        service.processAudioFocus(sources: [browser])
        suite.expect(mixer.gains.isEmpty && service.yieldedToFocus.isEmpty,
                     "a silenced player that quits does not come back silent")

        // Coming back to a player while its app is still answering.
        service = interrupted()
        Contract.NotchMusicAutomation.result = .failed
        advance(1)
        service.processAudioFocus(sources: [spotifyPaused, browser])
        service.processAudioFocus(sources: [spotify, browser])
        answer(service)
        suite.expect(!service.commands.contains(.focusPause(spotify.selection)),
                     "a late answer never pauses the player that took focus back")

        // Two players of one browser.
        Contract.reset()
        service = Contract.Service()
        service.syncAudioFocus()
        let webApp = source(pid: 210, bundle: "com.google.Chrome.app.abc", music: false, playing: true)
        service.processAudioFocus(sources: [webApp])
        service.processAudioFocus(sources: [webApp, browser])
        advance(2)
        answer(service)
        suite.expect(Contract.NotchMusicAutomation.sent.isEmpty && mixer.gains.isEmpty,
                     "a browser is never silenced by one of its own web apps")

        // Turning it off mid-fade restores everything at once.
        service = interrupted()
        advance(0.4)
        Contract.UserDefaults.standard.off = [DefaultsKey.audioFocusEnabled]
        service.syncAudioFocus()
        advance(3)
        answer(service)
        suite.expect(mixer.gains.isEmpty && service.process == nil && Contract.NotchMusicAutomation.sent.isEmpty,
                     "turning audio focus off mid-fade restores the level and lets the adapter go")
    }
}
