// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The cover's own main colour, for a halo and the music bars. Artwork with no
/// real colour, as black and white covers have, returns nothing.
struct NotchArtworkTint: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    private static let hues = 24

    /// Reads RGBA pixels. Averaging them all would mix two colours into a third
    /// the cover does not have, and would lift the faint cast of a grey cover
    /// into a loud one, so only clearly coloured pixels count, by their hue.
    static func dominant(rgba pixels: [UInt8]) -> NotchArtworkTint? {
        var weight = [Double](repeating: 0, count: hues)
        var sums = [(red: Double, green: Double, blue: Double)](repeating: (0, 0, 0), count: hues)
        var coloured = 0
        for start in stride(from: 0, to: pixels.count - 3, by: 4) {
            let red = Double(pixels[start]) / 255, green = Double(pixels[start + 1]) / 255
            let blue = Double(pixels[start + 2]) / 255
            let highest = max(red, green, blue), range = highest - min(red, green, blue)
            guard highest >= 0.2, range / highest >= 0.25 else { continue }
            let bucket = Int(hue(red: red, green: green, blue: blue) * Double(hues)) % hues
            // Vivid and bright pixels say more about a cover than muddy ones.
            let value = range / highest * range
            weight[bucket] += value
            sums[bucket].red += red * value
            sums[bucket].green += green * value
            sums[bucket].blue += blue * value
            coloured += 1
        }
        // A small logo or sticker does not colour an otherwise grey cover.
        guard coloured > 0, coloured * 25 >= pixels.count / 4 else { return nil }
        func around(_ index: Int) -> [Int] { [(index + hues - 1) % hues, index, (index + 1) % hues] }
        func score(_ index: Int) -> Double { around(index).map { weight[$0] }.reduce(weight[index], +) }
        guard let best = (0..<hues).max(by: { score($0) < score($1) }) else { return nil }
        let total = around(best).map { weight[$0] }.reduce(0, +)
        guard total > 0 else { return nil }
        return shown(red: around(best).map { sums[$0].red }.reduce(0, +) / total,
                     green: around(best).map { sums[$0].green }.reduce(0, +) / total,
                     blue: around(best).map { sums[$0].blue }.reduce(0, +) / total)
    }

    private static func hue(red: Double, green: Double, blue: Double) -> Double {
        let highest = max(red, green, blue), range = highest - min(red, green, blue)
        guard range > 0 else { return 0 }
        let sector: Double
        if highest == red { sector = (green - blue) / range }
        else if highest == green { sector = (blue - red) / range + 2 }
        else { sector = (red - green) / range + 4 }
        return (sector / 6 + 1).truncatingRemainder(dividingBy: 1)
    }

    /// Keeps the hue, and how strong it is within what reads over black.
    private static func shown(red: Double, green: Double, blue: Double) -> NotchArtworkTint? {
        let highest = max(red, green, blue), lowest = min(red, green, blue)
        guard highest > 0, highest > lowest else { return nil }
        let saturation = min(0.85, max(0.45, (highest - lowest) / highest))
        let brightness = 0.95
        let channels = [red, green, blue].map {
            brightness * (1 - saturation * (highest - $0) / (highest - lowest))
        }
        return NotchArtworkTint(red: channels[0], green: channels[1], blue: channels[2])
    }
}

struct NotchPlayback: Equatable {
    /// How long a song stays shown after a reading finds nothing playing,
    /// which a player moving on to its next song can report for a moment.
    static let gapGracePeriod: TimeInterval = 1.5

    let track: RadialNowPlayingSnapshot
    let isPlaying: Bool
    let elapsed: TimeInterval
    let duration: TimeInterval
    let rate: Double
    let sampledAt: Date
    let canSeek: Bool
    var hasPosition: Bool = true
    var itemIdentifier: String? = nil
    var commandContext: NotchPlaybackContext? = nil
    var canSendCommandsDirectly = false
    /// Nil when the player's commands could not be read.
    var canSkipNext: Bool? = nil
    var canSkipPrevious: Bool? = nil

    /// The same recording from the same player. Readings without a name
    /// share no recording, so only their player tells them apart.
    static func sameRecording(_ first: NotchPlayback?, _ second: NotchPlayback?) -> Bool {
        first?.commandContext == second?.commandContext && first?.track.appPID == second?.track.appPID
    }

    func position(at date: Date) -> TimeInterval {
        min(duration, max(0, elapsed + (isPlaying ? max(0, date.timeIntervalSince(sampledAt)) * rate : 0)))
    }

    func seekPosition(_ proposed: Double, allowed: Bool? = nil) -> Double? {
        guard allowed ?? canSeek, duration > 0, proposed.isFinite else { return nil }
        return min(duration, max(0, proposed))
    }

    static func decode(_ data: Data, now: Date = Date(), previousArtwork: Data? = nil,
                       commandContext: NotchPlaybackContext? = nil,
                       canSendCommandsDirectly: Bool = false) -> NotchPlayback? {
        guard let reply = RadialNowPlayingSupport.adapterReply(from: data) else { return nil }
        var info = reply.info
        if info["artworkUnchanged"] as? Bool == true {
            info[RadialNowPlayingSupport.artworkDataKey] = previousArtwork
        }
        guard let track = RadialNowPlayingSupport.snapshot(
                info: info, isPlaying: true,
                appBundleIdentifier: reply.displayID, appPID: reply.pid) else { return nil }
        func seconds(_ key: String) -> Double {
            guard let value = (reply.info[key] as? NSNumber)?.doubleValue,
                  value.isFinite, value >= 0 else { return 0 }
            return min(value, 7 * 24 * 60 * 60)
        }
        let rawRate = (reply.info[RadialNowPlayingSupport.playbackRateKey] as? NSNumber)?.doubleValue
        let rate: Double
        if let rawRate, rawRate.isFinite { rate = min(16, max(0, rawRate)) }
        else { rate = 1 }
        return NotchPlayback(track: track,
                             isPlaying: RadialNowPlayingSupport.playbackIsActive(
                                remoteIsPlaying: reply.isPlaying, info: reply.info),
                             elapsed: seconds("kMRMediaRemoteNowPlayingInfoElapsedTime"),
                             duration: seconds("kMRMediaRemoteNowPlayingInfoDuration"),
                             rate: rate, sampledAt: now,
                             canSeek: reply.info["canSeek"] as? Bool == true,
                             hasPosition: (reply.info["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? NSNumber)
                                .map { $0.doubleValue.isFinite && $0.doubleValue >= 0 } == true,
                             itemIdentifier: reply.info["itemIdentifier"] as? String,
                             commandContext: commandContext?.pid == track.appPID ? commandContext : nil,
                             canSendCommandsDirectly: canSendCommandsDirectly,
                             canSkipNext: reply.info["canSkipNext"] as? Bool,
                             canSkipPrevious: reply.info["canSkipPrevious"] as? Bool)
    }
}

/// Keeps one decoded cover in memory. Metadata-only updates of the same song
/// retain it; a new song gets a short grace period while its artwork arrives.
/// The deadline never moves with repeated missing-artwork replies.
/// A player can report a new song before replacing the old cover. The same
/// bytes on a new song stay visible, but become its own cover only if no
/// missing-artwork reply follows within that song's grace period.
struct NotchArtworkCache<Artwork> {
    static var transitionDuration: TimeInterval { 1.5 }
    private struct Identity: Equatable {
        let pid: Int32?
        let bundle: String?
        let item: String?
        let title: String?
        let artist: String?
        let album: String?

        init(_ playback: NotchPlayback) {
            pid = playback.track.appPID
            bundle = playback.track.appBundleIdentifier
            item = playback.itemIdentifier
            title = playback.track.title
            artist = playback.track.artist
            album = playback.track.album
        }
    }

    private var identity: Identity?
    private var artworkData: Data?
    private var inheritedUntil: Date?
    private(set) var artwork: Artwork?
    private(set) var expiresAt: Date?

    mutating func update(_ incoming: Artwork?, for playback: NotchPlayback?, now: Date = Date()) {
        guard let playback else { self = Self(); return }
        let next = Identity(playback)
        if identity?.pid != next.pid || identity?.bundle != next.bundle { self = Self() }
        if identity != next || inheritedUntil.map({ now >= $0 }) == true { inheritedUntil = nil }
        if let incoming {
            if artworkData == nil || playback.track.artworkData != artworkData {
                inheritedUntil = nil
            } else if identity != next {
                inheritedUntil = now.addingTimeInterval(Self.transitionDuration)
            }
            artwork = incoming
            identity = next
            artworkData = playback.track.artworkData
            expiresAt = nil
        } else if identity == next, inheritedUntil == nil {
            expiresAt = nil
        } else if artwork != nil {
            if expiresAt == nil { expiresAt = inheritedUntil ?? now.addingTimeInterval(Self.transitionDuration) }
            expire(at: now)
        }
    }

    mutating func expire(at now: Date = Date()) {
        guard let expiresAt, now >= expiresAt else { return }
        self = Self()
    }
}

/// Tells a new song from the updates a playing one keeps sending. A player
/// reports its song again for every pause, seek and cover, can fill in the
/// artist a moment after the title, and a reader that starts or changes source
/// first reports what was already on; none of that is a new song. Each player
/// keeps its own song, so another one standing in between tracks changes
/// nothing, and a song counts once it plays: some players report the next one
/// paused for a moment before it starts.
struct NotchTrackChange {
    private struct Song {
        let title: String
        let artist: String?

        /// A reading without the artist still names the same song.
        func matches(_ other: Song) -> Bool {
            title == other.title && (artist == nil || other.artist == nil || artist == other.artist)
        }
    }

    private var songs: [String: Song] = [:]

    /// Whether `playback` is a player moving on to another song. `first` marks
    /// the first reading since the reader started or changed source, which
    /// only sets where each player is.
    mutating func isNewSong(_ playback: NotchPlayback?, first: Bool) -> Bool {
        guard let playback, let player = Self.player(of: playback), let song = Self.song(of: playback) else { return false }
        guard !first else { songs[player] = song; return false }
        guard playback.isPlaying else { return false }
        guard let previous = songs.updateValue(song, forKey: player) else { return false }
        return !previous.matches(song)
    }

    /// Whether `next`, read after `current`, can be a player between songs:
    /// nothing playing, or a song that is not playing and is not the one that
    /// played, such as another player's paused song standing in or the next
    /// song reported before it starts. The same song paused is a pause. So is
    /// another player's song while the player that played still lists a song
    /// in `sources`, since that player was paused and automatic playback moved
    /// to the other.
    static func isBetweenSongs(_ next: NotchPlayback?, after current: NotchPlayback,
                               sources: [NotchPlaybackSource] = []) -> Bool {
        guard let next else { return true }
        guard current.isPlaying, !next.isPlaying else { return false }
        guard let player = Self.player(of: next), player == Self.player(of: current) else {
            return !sources.contains { $0.pid == current.track.appPID && $0.hasTrack }
        }
        guard let song = Self.song(of: next), let played = Self.song(of: current) else { return true }
        return !song.matches(played)
    }

    mutating func reset() { songs = [:] }

    private static func player(of playback: NotchPlayback) -> String? {
        playback.track.appBundleIdentifier ?? playback.track.appPID.map(String.init)
    }

    private static func song(of playback: NotchPlayback) -> Song? {
        cleaned(playback.track.title).map { Song(title: $0, artist: cleaned(playback.track.artist)) }
    }

    private static func cleaned(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}
