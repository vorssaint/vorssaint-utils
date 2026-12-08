// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum LyricsSmootherTests {
    private static let origin = Date(timeIntervalSinceReferenceDate: 1_000)

    private static func playback(elapsed: Double, sampledAt: Date, playing: Bool = true) -> NotchPlayback {
        let track = RadialNowPlayingSnapshot(title: "Song", artist: "Artist", album: "Album", artworkData: nil,
                                             appBundleIdentifier: "org.example.player", appPID: 1)
        return NotchPlayback(track: track, isPlaying: playing, elapsed: elapsed, duration: 240, rate: 1,
                             sampledAt: sampledAt, canSeek: true)
    }

    static func run(_ suite: TestSuite) {
        let smoother = LyricsPlaybackSmoother()
        let first = playback(elapsed: 10, sampledAt: origin)
        suite.expect(smoother.position(first, at: origin) == 10, "the first reading is taken as it is")

        // A fresh sample a little ahead of the running clock pulls it forward gradually, never in one step.
        let ahead = playback(elapsed: 10.5, sampledAt: origin.addingTimeInterval(0.5))
        let afterHalf = smoother.position(ahead, at: origin.addingTimeInterval(0.5))
        suite.expect(afterHalf > 10.5 - 0.001 && afterHalf <= 10.5 + 0.001, "a reading that agrees leaves the clock alone")
        _ = smoother.position(ahead, at: origin.addingTimeInterval(1.0 - 1.0 / 60))
        let late = playback(elapsed: 11.2, sampledAt: origin.addingTimeInterval(1.0))
        let eased = smoother.position(late, at: origin.addingTimeInterval(1.0))
        suite.expect(eased > 11.0 && eased < 11.2, "a small disagreement is eased in, not jumped to (\(eased))")

        // The clock keeps moving between samples.
        let later = smoother.position(late, at: origin.addingTimeInterval(1.016))
        suite.expect(later > eased, "the position advances on every frame")

        // A seek or a new song is followed at once.
        let seek = playback(elapsed: 120, sampledAt: origin.addingTimeInterval(2))
        suite.expect(smoother.position(seek, at: origin.addingTimeInterval(2)) == 120, "a seek is followed at once")

        // Paused, it reads the paused position exactly.
        let paused = playback(elapsed: 33, sampledAt: origin.addingTimeInterval(3), playing: false)
        suite.expect(smoother.position(paused, at: origin.addingTimeInterval(9)) == 33, "a paused song stands still")
    }
}
