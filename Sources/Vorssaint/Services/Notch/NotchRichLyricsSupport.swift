// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum NotchLyricsProvider: String, CaseIterable {
    case lrclib, betterLyrics, unison
    static func selected(in defaults: UserDefaults = .standard) -> Self {
        Self(rawValue: defaults.string(forKey: DefaultsKey.notchLyricsProvider) ?? "") ?? .lrclib
    }
    var name: String {
        switch self { case .lrclib: return "LRCLIB"; case .betterLyrics: return "Better Lyrics"; case .unison: return "Unison" }
    }
}

struct NotchLyricCredit: Equatable {
    enum Role: Equatable { case source, submitter }
    let name: String
    let url: URL
    let role: Role
}

enum NotchRichLyricsSupport {
    // The envelope includes escaped XML plus attribution, with an independently
    // bounded lyric document passed to the TTML/LRC parser.
    static let maximumBytes = 512 * 1024

    static func lookupURL(for track: NotchMusicIdentity, provider: NotchLyricsProvider) -> URL? {
        guard provider != .lrclib,
              [track.title, track.artist].allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf8.count <= 1024 }),
              track.album.utf8.count <= 1024, track.duration.isFinite, (1...3600).contains(track.duration) else { return nil }
        let better = provider == .betterLyrics
        var url = URLComponents(string: better ? "https://api.betterlyrics.org/getLyrics" : "https://unison.betterlyrics.org/lyrics")!
        url.queryItems = [
            .init(name: better ? "s" : "song", value: track.title),
            .init(name: better ? "a" : "artist", value: track.artist),
            .init(name: better ? "al" : "album", value: track.album),
            .init(name: better ? "d" : "duration", value: String(Int(track.duration.rounded())))
        ]
        return url.url
    }

    static func decode(_ data: Data, for track: NotchMusicIdentity, provider: NotchLyricsProvider) -> NotchLyrics? {
        guard provider != .lrclib, data.count <= maximumBytes,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if provider == .betterLyrics {
            guard let ttml = object["ttml"] as? String, ttml.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<"),
                  var lyrics = NotchTTMLSupport.decode(ttml, duration: track.duration) else { return nil }
            if let score = object["score"] as? Double, !score.isFinite || score < 0.8 { return nil }
            lyrics.credits = [.init(name: "Better Lyrics", url: URL(string: "https://betterlyrics.org/")!, role: .source)]
            return lyrics
        }
        guard object["success"] as? Bool == true, let item = object["data"] as? [String: Any],
              item["hidden"] as? Bool != true,
              equal(item["song"] as? String, track.title),
              artistMatches(item["artist"] as? String, track.artist),
              let format = item["format"] as? String, ["ttml", "lrc", "plain"].contains(format),
              let source = item["lyrics"] as? String, !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              source.utf8.count <= NotchLyricsSupport.maximumBytes,
              let video = item["videoId"] as? String, video.utf8.count == 11,
              video.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
              let submitter = item["submitter"] as? [String: Any],
              let name = submitter["displayName"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.utf8.count <= 256, name.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }),
              let key = submitter["keyId"] as? String, key.utf8.count == 64,
              key.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        if !track.album.isEmpty, let album = item["album"] as? String, !album.isEmpty,
           !equal(NotchLyricsSupport.catalogAlbum(album), NotchLyricsSupport.catalogAlbum(track.album)) { return nil }
        if let duration = item["duration"] as? Double, !duration.isFinite || abs(duration - track.duration) > 2 { return nil }
        var lyrics: NotchLyrics?
        switch format {
        case "plain": lyrics = .init(lines: [], plain: source, instrumental: false)
        case "lrc":
            let lines = NotchLyricsSupport.parse(source, duration: track.duration)
            if !lines.isEmpty { lyrics = .init(lines: lines, plain: "", instrumental: false) }
        default:
            if source.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") {
                lyrics = NotchTTMLSupport.decode(source, duration: track.duration)
            }
        }
        lyrics?.credits = [
            .init(name: "Unison", url: URL(string: "https://unison.betterlyrics.org/song/\(video)")!, role: .source),
            .init(name: name, url: URL(string: "https://unison.betterlyrics.org/curator/\(key)")!, role: .submitter)
        ]
        return lyrics
    }

    private static func equal(_ value: String?, _ expected: String) -> Bool {
        guard let value else { return false }
        return value.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCompatibilityMapping
            .compare(expected.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCompatibilityMapping,
                     options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    private static func artistMatches(_ value: String?, _ expected: String) -> Bool {
        if equal(value, expected) { return true }
        guard let value else { return false }
        // Unison documents matching a shared credited artist. Compare complete
        // credit tokens, not substrings that could select a different artist.
        let separators = CharacterSet(charactersIn: ",;&")
        let returned = value.components(separatedBy: separators)
        let wanted = expected.components(separatedBy: separators)
        return wanted.contains { name in
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && returned.contains { equal($0, name) }
        }
    }
}
