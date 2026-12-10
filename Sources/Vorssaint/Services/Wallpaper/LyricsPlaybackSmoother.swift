// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The song's position as a lyric view should read it. Playback is sampled a
/// few times a second and each new sample can be a little off the last, which
/// shows as a word jerking forward or back. This keeps its own clock running
/// at the song's rate and eases it toward each sample instead, and follows a
/// real jump, a seek or a new song, at once.
final class LyricsPlaybackSmoother {
    private var shown: Double?
    private var at: Date?

    func position(_ playback: NotchPlayback, at date: Date) -> Double {
        let raw = playback.position(at: date)
        guard playback.isPlaying, let shown, let at else {
            self.shown = raw
            self.at = date
            return raw
        }
        let elapsed = date.timeIntervalSince(at)
        guard elapsed > 0 else { return shown }
        let predicted = shown + elapsed * max(0, playback.rate)
        let error = raw - predicted
        let value = abs(error) > 0.6 ? raw : predicted + error * min(1, elapsed * 5)
        self.shown = value
        self.at = date
        return value
    }
}
