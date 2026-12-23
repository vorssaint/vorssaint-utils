// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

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
            tracker.update(sources: [spotify, browser], enabled: true, resumeWhenStopped: true)
                == .init(actions: [], scheduleResumeAfter: nil),
            "initial snapshot leaves already-playing sources alone"
        )

        // Starting a browser video pauses background Spotify.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotify], enabled: true, resumeWhenStopped: true)
        let interrupted = tracker.update(sources: [spotify, browser], enabled: true, resumeWhenStopped: true)
        suite.expect(
            interrupted == .init(actions: [.pause(spotify.selection)], focused: browser.selection, scheduleResumeAfter: nil),
            "starting another media source pauses the currently playing background source"
        )

        // Non-media / trackless clients never interrupt playback.
        suite.expect(
            tracker.update(sources: [spotifyPaused, browser, ping], enabled: true, resumeWhenStopped: true)
                == .init(actions: [], scheduleResumeAfter: nil),
            "trackless notifications never trigger audio focus switches"
        )

        // Stopping the interrupting source schedules resume after the grace period.
        let waiting = tracker.update(sources: [spotifyPaused, browserPaused], enabled: true, resumeWhenStopped: true)
        suite.expect(
            waiting.actions.isEmpty && waiting.scheduleResumeAfter == NotchAudioFocusTracker.resumeGracePeriod,
            "stopping the interrupting source schedules a delayed resume"
        )

        // If the interrupting source restarts before the grace fires, resume does nothing.
        suite.expect(
            tracker.resumeIfIdle(sources: [spotifyPaused, browser], enabled: true, resumeWhenStopped: true) == nil,
            "resume is cancelled when media is playing again"
        )

        // Once idle past the grace period, Spotify resumes and its own echo does not pause anything.
        suite.expect(
            tracker.resumeIfIdle(sources: [spotifyPaused, browserPaused], enabled: true, resumeWhenStopped: true)
                == .resume(spotify.selection),
            "resumes the focus-paused music app once all sources remain stopped"
        )
        suite.expect(
            tracker.update(sources: [spotify, browserPaused], enabled: true, resumeWhenStopped: true)
                == .init(actions: [], scheduleResumeAfter: nil),
            "resuming the paused source suppresses any echo transition"
        )
        suite.expect(
            tracker.resumeIfIdle(sources: [spotifyPaused, browserPaused], enabled: true, resumeWhenStopped: true) == nil,
            "a source is never resumed twice after already being restored"
        )

        // Manual pause before any interruption is never auto-resumed.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotifyPaused], enabled: true, resumeWhenStopped: true)
        _ = tracker.update(sources: [spotifyPaused, browser], enabled: true, resumeWhenStopped: true)
        let afterManualPause = tracker.update(sources: [spotifyPaused, browserPaused], enabled: true, resumeWhenStopped: true)
        suite.expect(
            afterManualPause == .init(actions: [], scheduleResumeAfter: nil)
                && tracker.resumeIfIdle(sources: [spotifyPaused, browserPaused], enabled: true, resumeWhenStopped: true) == nil,
            "a player the user had already paused is never auto-resumed"
        )

        // Manual resume of Spotify while browser plays flips focus and pauses the browser.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotify], enabled: true, resumeWhenStopped: true)
        _ = tracker.update(sources: [spotify, browser], enabled: true, resumeWhenStopped: true)
        _ = tracker.update(sources: [spotifyPaused, browser], enabled: true, resumeWhenStopped: true)
        let flipped = tracker.update(sources: [spotify, browser], enabled: true, resumeWhenStopped: true)
        suite.expect(
            flipped == .init(actions: [.pause(browser.selection)], focused: spotify.selection, scheduleResumeAfter: nil),
            "resuming the background player switches focus and pauses the other player"
        )

        // Quitting the interrupting app still allows resuming Spotify.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotify], enabled: true, resumeWhenStopped: true)
        _ = tracker.update(sources: [spotify, browser], enabled: true, resumeWhenStopped: true)
        let afterQuit = tracker.update(sources: [spotifyPaused], enabled: true, resumeWhenStopped: true)
        suite.expect(
            afterQuit.scheduleResumeAfter == NotchAudioFocusTracker.resumeGracePeriod
                && tracker.resumeIfIdle(sources: [spotifyPaused], enabled: true, resumeWhenStopped: true)
                    == .resume(spotify.selection),
            "closing the interrupting app lets focus resume the paused player"
        )

        // Resume disabled leaves background music paused.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotify], enabled: true, resumeWhenStopped: false)
        let pausedNoResume = tracker.update(sources: [spotify, browser], enabled: true, resumeWhenStopped: false)
        suite.expect(
            pausedNoResume == .init(actions: [.pause(spotify.selection)], focused: browser.selection, scheduleResumeAfter: nil)
                && tracker.update(sources: [spotifyPaused, browserPaused], enabled: true, resumeWhenStopped: false)
                    == .init(actions: [], scheduleResumeAfter: nil),
            "disabling auto-resume keeps the paused background player paused"
        )

        // Disabling audio focus clears tracked state and emits nothing.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotify], enabled: true, resumeWhenStopped: true)
        _ = tracker.update(sources: [spotify, browser], enabled: true, resumeWhenStopped: true)
        suite.expect(
            tracker.update(sources: [spotifyPaused, browserPaused], enabled: false, resumeWhenStopped: true)
                == .init(actions: [], scheduleResumeAfter: nil)
                && tracker.resumeIfIdle(sources: [spotifyPaused, browserPaused], enabled: false, resumeWhenStopped: true) == nil,
            "turning audio focus off resets pending state without emitting commands"
        )

        // Quitting the paused app drops it from resume candidates.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [spotify], enabled: true, resumeWhenStopped: true)
        _ = tracker.update(sources: [spotify, browser], enabled: true, resumeWhenStopped: true)
        suite.expect(
            tracker.update(sources: [browserPaused], enabled: true, resumeWhenStopped: true).scheduleResumeAfter == nil,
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
        _ = tracker.update(sources: [quaver], enabled: true, resumeWhenStopped: true)
        _ = tracker.update(sources: [quaver, bravePWA], enabled: true, resumeWhenStopped: true)
        _ = tracker.update(sources: [quaver, bravePWA, safari], enabled: true, resumeWhenStopped: true)
        _ = tracker.update(sources: [quaver, bravePWA, safari, music], enabled: true, resumeWhenStopped: true)
        let fiveWay = tracker.update(sources: [quaver, bravePWA, safari, music, spotify], enabled: true, resumeWhenStopped: true)
        suite.expect(
            fiveWay.actions.count == 4 && fiveWay.focused == spotify.selection,
            "starting a 5th app pauses/mutes all four other active sources"
        )
        // Even if Quaver & Brave (higher PID, muted) still report playing, stopping Spotify resumes Apple Music ONLY.
        let r1 = tracker.resumeIfIdle(
            sources: [quaver, bravePWA, safariPaused, musicPaused, spotifyPaused],
            enabled: true, resumeWhenStopped: true, ignoringMuted: [quaver.selection, bravePWA.selection]
        )
        _ = tracker.update(sources: [quaver, bravePWA, safariPaused, music, spotifyPaused], enabled: true, resumeWhenStopped: true, ignoringMuted: [quaver.selection, bravePWA.selection])
        let r2 = tracker.resumeIfIdle(
            sources: [quaver, bravePWA, safariPaused, musicPaused, spotifyPaused],
            enabled: true, resumeWhenStopped: true, ignoringMuted: [quaver.selection, bravePWA.selection]
        )
        _ = tracker.update(sources: [quaver, bravePWA, safari, musicPaused, spotifyPaused], enabled: true, resumeWhenStopped: true, ignoringMuted: [quaver.selection, bravePWA.selection])
        let r3 = tracker.resumeIfIdle(
            sources: [quaver, bravePWAPaused, safariPaused, musicPaused, spotifyPaused],
            enabled: true, resumeWhenStopped: true, ignoringMuted: [quaver.selection]
        )
        let r4 = tracker.resumeIfIdle(
            sources: [quaverPaused, bravePWAPaused, safariPaused, musicPaused, spotifyPaused],
            enabled: true, resumeWhenStopped: true
        )
        suite.expect(
            r1 == .resume(music.selection)
                && r2 == .resume(safari.selection)
                && r3 == .resume(bravePWA.selection)
                && r4 == .resume(quaver.selection),
            "stopping players across 5 apps unwinds strictly one at a time in reverse focus order"
        )
        suite.expect(
            tracker.resumeIfIdle(
                sources: [quaverPaused, bravePWAPaused, safariPaused, musicPaused, spotifyPaused],
                enabled: true, resumeWhenStopped: true
            ) == nil,
            "no stale app resumes after the 5-app stack drains"
        )

        // Switching back to Quaver after Brave stops still reports focused = quaver
        // so any residual mute/fade state is always cleared even when toPause is empty.
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [quaver, bravePWAPaused], enabled: true, resumeWhenStopped: true)
        _ = tracker.update(sources: [quaver, bravePWA], enabled: true, resumeWhenStopped: true)
        _ = tracker.update(sources: [quaverPaused, bravePWAPaused], enabled: true, resumeWhenStopped: true)
        let restartedAlone = tracker.update(sources: [quaver, bravePWAPaused], enabled: true, resumeWhenStopped: true)
        suite.expect(
            restartedAlone == .init(actions: [], focused: quaver.selection, scheduleResumeAfter: nil),
            "restarting a muted/paused player alone still reports it as focused so gain is restored"
        )

        // Muted unpausable app (still isPlaying == true): changing tracks while
        // in the background does NOT steal focus; changing tracks while frontmost DOES.
        let qTrack1 = NotchPlaybackSource(pid: 150, bundleIdentifier: "com.quaver.app", isMusicApp: true, isPlaying: true, hasTrack: true, trackKey: "Song A")
        let qTrack2 = NotchPlaybackSource(pid: 150, bundleIdentifier: "com.quaver.app", isMusicApp: true, isPlaying: true, hasTrack: true, trackKey: "Song B")
        let qTrack3 = NotchPlaybackSource(pid: 150, bundleIdentifier: "com.quaver.app", isMusicApp: true, isPlaying: true, hasTrack: true, trackKey: "Song C")
        tracker = NotchAudioFocusTracker()
        _ = tracker.update(sources: [qTrack1, bravePWAPaused], enabled: true, resumeWhenStopped: true)
        _ = tracker.update(sources: [qTrack1, bravePWA], enabled: true, resumeWhenStopped: true, frontmostPID: bravePWA.pid)
        let bgAdvance = tracker.update(
            sources: [qTrack2, bravePWA],
            enabled: true, resumeWhenStopped: true,
            ignoringMuted: [qTrack2.selection], frontmostPID: bravePWA.pid
        )
        let fgSwitch = tracker.update(
            sources: [qTrack3, bravePWA],
            enabled: true, resumeWhenStopped: true,
            ignoringMuted: [qTrack3.selection], frontmostPID: qTrack3.pid
        )
        suite.expect(
            bgAdvance == .init(actions: [], scheduleResumeAfter: nil)
                && fgSwitch == .init(actions: [.pause(bravePWA.selection)], focused: qTrack3.selection, scheduleResumeAfter: nil),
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
    }
}
