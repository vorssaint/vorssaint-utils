// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The scripts behind the Apple Music heart. Music's scripting dictionary has a
/// `favorited` property on every track, the same one its own heart sets. Each
/// script asks first whether Music is running, since addressing a closed app
/// would open it.
enum NotchAppleMusicLikeSupport {
    static let bundleIdentifier = "com.apple.Music"

    private static func guarded(_ body: String) -> String {
        """
        if application id "\(bundleIdentifier)" is running then
            tell application id "\(bundleIdentifier)"
                \(body)
            end tell
        else
            return "unavailable"
        end if
        """
    }

    /// Music's id for a track: the hexadecimal `persistent ID` of its
    /// dictionary. It is put into a script, so nothing else may pass.
    static func isTrackID(_ text: String) -> Bool {
        (1...32).contains(text.utf8.count)
            && text.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 70) || ($0 >= 97 && $0 <= 102) }
    }

    /// The track playing and whether it is a favorite, in one answer, so the
    /// state that is shown always belongs to a named track.
    static let readScript = guarded(
        "set theTrack to current track\n                return (persistent ID of theTrack) & \" \" & ((favorited of theTrack) as text)")

    /// Writes the favorite of the track `id` and of no other. The track is
    /// taken once and checked before anything is set, so a song that began
    /// after the press is not changed with the state of the one before it.
    static func writeScript(_ liked: Bool, track id: String) -> String? {
        guard isTrackID(id) else { return nil }
        return guarded("set theTrack to current track\n"
            + "                if (persistent ID of theTrack) is \"\(id)\" then\n"
            + "                    set favorited of theTrack to \(liked)\n"
            + "                    return (favorited of theTrack) as text\n"
            + "                else\n"
            + "                    return \"changed\"\n"
            + "                end if")
    }

    /// Only a plain true or false is a state; a closed app, a stream without a
    /// library track or anything else leaves it unknown.
    static func state(in output: String) -> Bool? {
        switch output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }

    struct Reading: Equatable {
        let track: String
        let liked: Bool
    }

    /// `<id> <true|false>`. An answer that names no track, or none of the two
    /// states, leaves the favorite unknown.
    static func reading(in output: String) -> Reading? {
        let parts = output.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard parts.count == 2, isTrackID(parts[0]), let liked = state(in: parts[1]) else { return nil }
        return Reading(track: parts[0], liked: liked)
    }

    enum Write: Equatable {
        case liked(Bool)
        /// Another track was playing by the time the script ran: nothing was written.
        case changed
        case failed
    }

    static func write(in output: String) -> Write {
        let text = output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text == "changed" { return .changed }
        return state(in: text).map(Write.liked) ?? .failed
    }

    /// The favorite the island shows, with what it was read for: Music's id for
    /// the track and the song on the island at that moment. A press changes only
    /// what that names.
    struct Favorite: Equatable {
        private(set) var liked: Bool?
        private(set) var track: String?
        private(set) var song: NotchMusicIdentity?

        enum Press: Equatable {
            /// Nothing is known yet: the press asks for consent, or waits for a read that has not answered.
            case ask
            /// The state belongs to another song than the one pressed on. Nothing is written; it is read again.
            case reread
            case write(track: String, liked: Bool)
        }

        /// A read begins for the song on the island. What was read for another
        /// song goes at once: it must neither show nor be changed. The same song
        /// keeps what it shows while it is read again.
        mutating func begin(_ song: NotchMusicIdentity?) {
            if self.song != song { liked = nil; track = nil }
            self.song = song
        }

        /// The answer to that read. Nothing readable leaves it unknown.
        mutating func read(_ reading: Reading?) {
            liked = reading?.liked
            track = reading?.track
        }

        func press(on song: NotchMusicIdentity?) -> Press {
            guard let liked, let track else { return .ask }
            guard song != nil, song == self.song else { return .reread }
            return .write(track: track, liked: !liked)
        }

        /// What the write came to. A failed one changes nothing; one that found
        /// another track playing leaves nothing to show for this one.
        mutating func wrote(_ result: Write) {
            switch result {
            case .liked(let state): liked = state
            case .changed: liked = nil; track = nil
            case .failed: break
            }
        }
    }
}

/// Which button takes the place after the transport on the music page: the
/// audio output, or the heart for the song playing. The heart shows only where
/// there is one to offer, and the output button stays otherwise.
enum NotchMusicSidePlace: String, CaseIterable {
    case output, like

    static func sanitized(_ rawValue: String?) -> NotchMusicSidePlace {
        rawValue.flatMap(NotchMusicSidePlace.init(rawValue:)) ?? .output
    }

    /// Whether the heart is on the page: Settings chose it, this is the island
    /// and not Settings' preview of it, and the song has one to offer.
    func showsHeart(offered: Bool, preview: Bool) -> Bool {
        self == .like && !preview && offered
    }
}
