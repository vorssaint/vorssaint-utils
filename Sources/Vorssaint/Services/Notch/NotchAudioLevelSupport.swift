// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The arithmetic behind the island's live music bars, kept free of Core
/// Audio so the tests can exercise it: which spectrum bins form each band,
/// how a band's energy becomes a bar height, and how heights move over time.
enum NotchAudioLevelSupport {
    static let bandCount = 7
    /// Band edges in hertz, roughly an octave apart from the bass
    /// up to the air, which is what a seven-bar meter usually shows.
    static let bandEdgesHz: [Double] = [50, 120, 250, 500, 1000, 2000, 4500, 12_000]
    /// Levels below this many decibels under full scale read as silence.
    static let floorDecibels = 60.0
    /// Updates per second, one for each frame of an ordinary display.
    static let updatesPerSecond = 60.0
    /// How long the analysis, the smoothing and the display take to show a
    /// sound once the tap has delivered it.
    static let displayLead = 0.085

    /// How far behind the newest sample the bars read, in seconds. A wireless
    /// output plays its sound well after the player made it, about a sixth of
    /// a second on AirPods. The tap hears it at once, so the bars wait for the
    /// moment the sound is heard, less the time they need to be drawn. A
    /// built-in speaker plays almost at once and leaves nothing to wait for.
    static func holdBack(outputLatency: TimeInterval) -> TimeInterval {
        guard outputLatency.isFinite else { return 0 }
        return max(0, outputLatency - displayLead)
    }
    /// How long a playing tap may stay silent before the bars go back to
    /// their synthetic motion for the rest of this play. Without the system
    /// audio recording permission a tap is created but only ever delivers
    /// silence, and there is no direct way to ask; the absence of sound is
    /// the answer. Long enough to outlast a permission prompt being read and
    /// a player that buffers before it sounds, and free to be: the bars keep
    /// their usual motion the whole time either way.
    static let silenceGrace = 8.0

    /// How long the player's own processes are left to settle before they
    /// are read again. One app launching stirs the whole list, and reading a
    /// process list is not free.
    static let processSettle = 0.25

    static func fallsBack(heard: Bool, elapsed: TimeInterval) -> Bool {
        !heard && elapsed >= silenceGrace
    }

    /// What a change in the player's audio processes asks of its tap.
    enum TapChange: Equatable {
        /// Nothing the tap was built from moved.
        case none
        /// Only new processes. The ones already heard are still playing, so
        /// the tap is built again around all of them and what has been heard
        /// is kept, which spares the bars a drop to their usual motion.
        case rebuild
        /// Something left, taking the tap's ears with it: no buffer arrives
        /// again and the ring would keep answering with the last samples it
        /// heard, freezing the bars on those levels. The player is read from
        /// scratch instead, waiting for sound anew.
        case restart
    }

    static func tapChange<Process: Hashable>(tapped: Set<Process>, current: Set<Process>) -> TapChange {
        if current == tapped { return .none }
        if !tapped.isSubset(of: current) { return .restart }
        return .rebuild
    }

    /// Remembers the single play a silent tap was given up on. A refused
    /// permission, a prompt still on screen and a player that buffers before
    /// it sounds are indistinguishable from here, so only that play keeps the
    /// synthetic motion: the next track, or the next time play is pressed,
    /// reads again rather than holding the player for the whole session.
    struct SilenceMemory: Equatable {
        private var givenUp: NotchMusicIdentity?

        func reads(_ identity: NotchMusicIdentity) -> Bool { identity != givenUp }
        mutating func giveUp(on identity: NotchMusicIdentity) { givenUp = identity }
        /// A pause, a stop or switching the feature off arms the next play.
        mutating func rearm() { givenUp = nil }
    }

    static var isSupported: Bool {
        if #available(macOS 14.4, *) { return true }
        return false
    }

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: DefaultsKey.notchLiveEqualizer)
    }

    /// The bins of a real spectrum with `size / 2` usable bins that belong to
    /// each band. Every band keeps at least one bin, and bin 0, the DC
    /// offset, belongs to none.
    static func bandRanges(sampleRate: Double, size: Int) -> [Range<Int>] {
        let usable = max(2, size / 2)
        let binWidth = sampleRate > 0 && size > 0 ? sampleRate / Double(size) : 1
        var ranges: [Range<Int>] = []
        for band in 0..<bandCount {
            var lower = Int((bandEdgesHz[band] / binWidth).rounded(.down))
            var upper = Int((bandEdgesHz[band + 1] / binWidth).rounded(.down))
            lower = min(max(lower, 1), usable - 1)
            upper = min(max(upper, lower + 1), usable)
            ranges.append(lower..<upper)
        }
        return ranges
    }

    /// Each band's energy on a decibel scale with a floor, as a value from 0
    /// to 1. Magnitudes are relative to full scale.
    ///
    /// The energy of every bin in the band is added up rather than averaged.
    /// Music loses level per bin as it rises in pitch, but each band here
    /// spans about an octave and holds more bins the higher it sits, so the
    /// sum comes out level across the bands. The mean left the bass bars high
    /// and the treble bars barely moving on every song.
    static func bandLevels(magnitudes: [Float], bands: [Range<Int>]) -> [Double] {
        bands.map { band in
            let clipped = band.clamped(to: 0..<magnitudes.count)
            guard !clipped.isEmpty else { return 0 }
            var energy: Double = 0
            for bin in clipped { energy += Double(magnitudes[bin]) * Double(magnitudes[bin]) }
            guard energy > 0 else { return 0 }
            let decibels = 10 * log10(energy)
            return min(1, max(0, (decibels + floorDecibels) / floorDecibels))
        }
    }

    /// Which band a bar reads when there are fewer bars than bands: the bars
    /// sample the bands evenly rather than all crowding into the bass.
    static func barIndex(_ bar: Int, of bars: Int, bands: Int) -> Int {
        guard bars > 0, bands > 0 else { return 0 }
        let position = (Double(bar) + 0.5) / Double(bars) * Double(bands)
        return min(bands - 1, max(0, Int(position.rounded(.down))))
    }

    /// Bars rise fast and fall slowly. Each bar rests a little under half
    /// height at its band's usual level and moves with how far the band is
    /// from that level right now, measured against how much the band usually
    /// moves. A beat lifts its bar and a gap lowers it, whatever the band's
    /// loudness, so a quiet album still fills the meter and every bar swings
    /// with its own part of the music instead of sharing the bass's scale.
    /// Heavily mastered music, which stays near its loudest, still moves
    /// rather than holding every bar at the top.
    struct Smoother {
        static let attack = 0.45
        static let decay = 0.11
        /// How fast a band's usual level and usual movement follow the music,
        /// per update: under a second to settle on a new passage.
        static let follow = 0.025
        /// How many times its usual movement a band must move to reach the
        /// top or the bottom of the bar from its resting height.
        static let reach = 2.0
        /// The least movement a band is measured against, about two and a
        /// half decibels, so a steady tone is not blown up into motion.
        static let minimumSpread = 0.04
        static let restingHeight = 0.35
        static let swing = 0.5
        /// A band more than about eighteen decibels under the loudest band
        /// fades out, gone at thirty-six. A band with nothing in it stays low
        /// rather than dancing to its own faint noise.
        static let maximumLift = 0.3
        /// Raw levels at which a band falls silent and is fully heard again:
        /// about fifty-four and forty-five decibels under full scale.
        static let silentLevel = 0.1
        static let audibleLevel = 0.25
        static let peakTarget = 1.0
        private var levels: [Double] = []
        private var usual: [Double] = []
        private var movement: [Double] = []

        init() {}

        mutating func next(_ raw: [Double]) -> [Double] {
            if levels.count != raw.count {
                levels = Array(repeating: 0, count: raw.count)
                usual = levels
                movement = levels
            }
            for index in raw.indices {
                usual[index] += (raw[index] - usual[index]) * Self.follow
                movement[index] += (abs(raw[index] - usual[index]) - movement[index]) * Self.follow
            }
            let loudest = usual.max() ?? 0
            for index in raw.indices {
                let spread = max(movement[index] * Self.reach, Self.minimumSpread)
                let offset = (raw[index] - usual[index]) / spread
                let position = min(1, max(0, Self.restingHeight + Self.swing * offset))
                let present = (usual[index] - (loudest - 2 * Self.maximumLift)) / Self.maximumLift
                let audible = (raw[index] - Self.silentLevel) / (Self.audibleLevel - Self.silentLevel)
                let presence = min(1, max(0, min(present, audible)))
                let target = position * presence * Self.peakTarget
                let rate = target > levels[index] ? Self.attack : Self.decay
                levels[index] += (target - levels[index]) * rate
            }
            return levels
        }
    }
}
