// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum NotchSpotifyTests {
    static func run(_ suite: TestSuite) {
        support(suite)
        queue(suite)
        listener(suite)
        settings(suite)
        appleMusicFavorite(suite)
    }


    private static func queue(_ suite: TestSuite) {
        typealias Spotify = NotchSpotifySupport
        let one = "4uLU6hMCjMI75M1A2tKUQC", two = "7ouMYWpwJ422jRcDASZB7P", show = "512ojhOuo1ktJprKbVcKyQ"
        func track(_ id: String, _ name: String, image: String = "https://i.scdn.co/image/small") -> String {
            #"{"uri":"spotify:track:\#(id)","name":"\#(name)","artists":[{"name":"A"},{"name":"B"}],"#
                + #""album":{"images":[{"url":"https://i.scdn.co/image/large","width":640},{"url":"\#(image)","width":64}]}}"#
        }
        let episode = #"{"uri":"spotify:episode:\#(show)","name":"Episode","show":{"name":"Show"},"images":[]}"#
        let body = #"{"currently_playing":\#(track(one, "Now")),"queue":[\#(track(two, "Next")),\#(episode),"#
            + #"{"uri":"spotify:local:a:b:c:1","name":"Local"},\#(track(two, "Next"))]}"#
        let read = Spotify.queue(from: Data(body.utf8))
        suite.expect(read?.current?.name == "Now" && read?.items.map(\.name) == ["Next", "Episode", "Next"],
                     "the queue keeps Spotify's order, repeats included, and leaves out what cannot be named safely")
        suite.expect(read?.items.first?.artist == "A, B" && read?.items[1].artist == "Show"
                     && read?.items.first?.imageURL?.absoluteString == "https://i.scdn.co/image/small" && read?.items[1].imageURL == nil,
                     "a song shows its artists and its smallest cover; an episode shows its show")
        suite.expect(Set(read?.items.map(\.id) ?? []).count == 3, "a song queued twice is still two rows")
        let foreign = track(two, "Next", image: "https://example.com/x.jpg")
            .replacingOccurrences(of: "https://i.scdn.co/image/large", with: "http://i.scdn.co/image/large")
        let elsewhere = Spotify.queue(from: Data(#"{"currently_playing":null,"queue":[\#(foreign)]}"#.utf8))
        suite.expect(elsewhere?.current == nil && elsewhere?.items.first?.imageURL == nil,
                     "covers load only over HTTPS from Spotify's image host")
        let long = "[" + Array(repeating: track(two, "Next"), count: 40).joined(separator: ",") + "]"
        suite.expect(Spotify.queue(from: Data(#"{"currently_playing":null,"queue":\#(long)}"#.utf8))?.items.count == Spotify.maximumQueueItems,
                     "the queue is capped like the system queue")
        suite.expect(Spotify.queue(from: Data("[]".utf8)) == nil && Spotify.queue(from: Data(#"{"queue":"x"}"#.utf8)) == nil,
                     "an answer that is not a queue is not shown as an empty one")
    }

    private static func support(_ suite: TestSuite) {
        typealias Spotify = NotchSpotifySupport
        let id = "4uLU6hMCjMI75M1A2tKUQC"
        suite.expect(Spotify.validClientID("0123456789abcdef0123456789abcdef") && !Spotify.validClientID("0123456789ABCDEF0123456789abcdef")
                     && !Spotify.validClientID("short") && !Spotify.validClientID(""), "only a well-formed client ID can start sign-in")
        // RFC 7636 appendix B.
        suite.expect(Spotify.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
                     "the PKCE challenge is the URL-safe SHA-256 of the verifier")
        let verifier = Spotify.randomToken()
        suite.expect(verifier.count >= 43 && verifier.count <= 128 && verifier != Spotify.randomToken()
                     && verifier.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }, "a verifier is fresh, long enough and URL-safe")
        let url = Spotify.authorizationURL(clientID: "0123456789abcdef0123456789abcdef", verifier: verifier, state: "s1")
        let items = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        func item(_ name: String) -> String? { items.first { $0.name == name }?.value }
        suite.expect(url?.host == "accounts.spotify.com" && item("redirect_uri") == "http://127.0.0.1:43827/callback"
                     && item("code_challenge_method") == "S256" && item("code_challenge") == Spotify.challenge(for: verifier)
                     && item("state") == "s1" && item("scope")?.contains("user-library-modify") == true,
                     "sign-in asks for the library scopes over PKCE with the loopback redirect")
        suite.expect(Spotify.callback(fromRequest: "GET /callback?code=abc&state=s1 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n", expectedState: "s1") == .code("abc"),
                     "the browser's callback hands over its code")
        suite.expect(Spotify.callback(fromRequest: "GET /callback?code=abc&state=other HTTP/1.1\r\n", expectedState: "s1") == .invalid
                     && Spotify.callback(fromRequest: "GET /favicon.ico HTTP/1.1\r\n", expectedState: "s1") == .invalid
                     && Spotify.callback(fromRequest: "POST /callback?code=abc&state=s1 HTTP/1.1\r\n", expectedState: "s1") == .invalid,
                     "a callback with another state, path or method is ignored")
        suite.expect(Spotify.callback(fromRequest: "GET /callback?error=access_denied&state=s1 HTTP/1.1\r\n", expectedState: "s1") == .denied,
                     "declining in the browser ends the sign-in")
        let now = Date(timeIntervalSince1970: 1_000)
        let first = Spotify.tokens(from: Data(#"{"access_token":"a","refresh_token":"r","expires_in":3600}"#.utf8), now: now)
        let renewed = Spotify.tokens(from: Data(#"{"access_token":"b","expires_in":3600}"#.utf8), previousRefreshToken: "r", now: now)
        suite.expect(first == .init(accessToken: "a", refreshToken: "r", expiresAt: now.addingTimeInterval(3600))
                     && renewed?.refreshToken == "r" && renewed?.accessToken == "b"
                     && Spotify.tokens(from: Data(#"{"access_token":"b"}"#.utf8)) == nil,
                     "a refresh without a new refresh token keeps the old one")
        suite.expect(first?.isFresh(at: now) == true && first?.isFresh(at: now.addingTimeInterval(3590)) == false,
                     "a token is renewed shortly before it expires")
        suite.expect(Spotify.currentItem(from: Data(#"{"item":{"uri":"spotify:track:\#(id)","name":"Song"}}"#.utf8)) == .init(uri: "spotify:track:\(id)", name: "Song")
                     && Spotify.currentItem(from: Data(#"{"item":{"uri":"spotify:local:a:b:c:1","name":"Local"}}"#.utf8)) == nil
                     && Spotify.currentItem(from: Data(#"{"item":null}"#.utf8)) == nil,
                     "only a catalog track or episode can be liked")
        suite.expect(Spotify.saved(from: Data("[true]".utf8)) == true && Spotify.saved(from: Data("[false]".utf8)) == false
                     && Spotify.saved(from: Data("[1]".utf8)) == nil && Spotify.saved(from: Data("[true,false]".utf8)) == nil,
                     "the saved answer is one Boolean for the one song asked about")
        suite.expect(Spotify.sameSong("Café  del Mar", "cafe del mar") && !Spotify.sameSong("Song", "Song (Live)")
                     && !Spotify.sameSong(nil, "Song") && !Spotify.sameSong("", ""),
                     "the heart only follows the song the island shows")
        suite.expect(Spotify.libraryURL("me/library/contains", uri: "spotify:track:\(id)")?.absoluteString
                     == "https://api.spotify.com/v1/me/library/contains?uris=spotify:track:\(id)",
                     "library calls name the song by its URI")
    }

    private static func listener(_ suite: TestSuite) {
        typealias Spotify = NotchSpotifySupport
        let page = String(decoding: Spotify.callbackResponse(page: "Signed in <now> & done"), as: UTF8.self)
        let body = page.components(separatedBy: "\r\n\r\n").last ?? ""
        suite.expect(page.hasPrefix("HTTP/1.1 200 OK\r\n") && page.contains("Content-Length: \(body.utf8.count)\r\n")
                     && body.contains("Signed in &lt;now> &amp; done"),
                     "the browser is told sign-in finished, with the text escaped and the length exact")
        suite.expect(String(decoding: Spotify.callbackResponse(page: nil), as: UTF8.self).hasPrefix("HTTP/1.1 404"),
                     "a stray request such as the favicon gets nothing")
        suite.expect(Spotify.refreshRevoked(status: 400) && !Spotify.refreshRevoked(status: 500) && !Spotify.refreshRevoked(status: 429),
                     "only a refused refresh signs out; a server error keeps the account")
    }

    private static func settings(_ suite: TestSuite) {
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchSpotifyClientID)
                     && SettingsBackupSupport.exportKeys().contains(AppFeature.notchSpotify.availabilityKey),
                     "the Client ID and the feature choice are accounted for by settings backup")
        suite.expect(!AppFeature.notchSpotify.installedByDefault && AppFeature.notchSpotify.permissions.isEmpty,
                     "Spotify likes are opt-in and ask for no system permission")
        for language in AppLanguage.allCases {
            let strings = Mirror(reflecting: FeatureStrings.notchSpotify(language)).children.compactMap { $0.value as? String }
            suite.expect(strings.count == 22 && strings.allSatisfy { !$0.isEmpty && !$0.contains("—") },
                         "Spotify strings are complete in \(language.rawValue)")
        }
        typealias Like = NotchAppleMusicLikeSupport
        suite.expect(Like.state(in: "true\n") == true && Like.state(in: " false ") == false
                     && Like.state(in: "unavailable") == nil && Like.state(in: "") == nil && Like.state(in: "missing value") == nil,
                     "only a plain true or false is an Apple Music favorite state")
        let someTrack = "0A1B2C3D4E5F6071"
        suite.expect(Like.readScript.contains("is running") && Like.writeScript(true, track: someTrack)?.contains("is running") == true
                     && Like.writeScript(false, track: someTrack)?.contains("favorited of theTrack to false") == true
                     && Like.writeScript(true, track: someTrack)?.contains(Like.bundleIdentifier) == true,
                     "the favorite scripts never open a closed Music and address it by bundle")
    }

    /// What the heart on the island shows and changes is one named track's favorite, and the page opening
    /// asks Music nothing unless the heart is there to show it.
    private static func appleMusicFavorite(_ suite: TestSuite) {
        typealias Like = NotchAppleMusicLikeSupport
        func song(_ title: String, pid: pid_t = 42) -> NotchMusicIdentity {
            NotchMusicIdentity(NotchPlayback(
                track: RadialNowPlayingSnapshot(title: title, artist: "Artist", album: "Album", artworkData: nil,
                                               appBundleIdentifier: Like.bundleIdentifier, appPID: pid),
                isPlaying: true, elapsed: 0, duration: 180, rate: 1, sampledAt: .now, canSeek: false))
        }
        let first = "0A1B2C3D4E5F6071", second = "FFEEDDCCBBAA9988"
        let one = song("First"), two = song("Second")

        // The read names the track it is about.
        suite.expect(Like.reading(in: "\(first) true\n") == Like.Reading(track: first, liked: true)
                     && Like.reading(in: " 0a1b2c3d false ") == Like.Reading(track: "0a1b2c3d", liked: false),
                     "the read names the track it is about, by the hexadecimal persistent ID Music gives it, and says whether it is a favorite")
        suite.expect(Like.reading(in: "true") == nil && Like.reading(in: "false") == nil && Like.reading(in: "") == nil
                     && Like.reading(in: "unavailable") == nil && Like.reading(in: "missing value") == nil
                     && Like.reading(in: first) == nil && Like.reading(in: "\(first) maybe") == nil
                     && Like.reading(in: "\(first) true extra") == nil && Like.reading(in: "not-hex true") == nil
                     && Like.reading(in: String(repeating: "A", count: 33) + " true") == nil,
                     "an answer that does not name a track and say true or false leaves the favorite unknown")

        suite.expect(Like.readScript.contains("(persistent ID of theTrack) & \" \" & ((favorited of theTrack) as text)")
                     && Like.readScript.components(separatedBy: "set theTrack to current track").count == 2,
                     "the read takes the track once and answers with its id and its state together")

        // The write is bound to that track inside the script, before anything is set.
        let script = Like.writeScript(true, track: first)
        suite.expect(script?.contains("(persistent ID of theTrack) is \"\(first)\"") == true
                     && script?.components(separatedBy: "set theTrack to current track").count == 2
                     && script?.contains("set favorited of theTrack to true") == true
                     && script?.contains("favorited of current track") == false
                     && script?.contains("return \"changed\"") == true,
                     "the write takes the track once, writes only if it is the one the state was read for, and says when it was not")
        suite.expect(Like.writeScript(true, track: "") == nil && Like.writeScript(false, track: String(repeating: "A", count: 33)) == nil
                     && Like.writeScript(true, track: "x\" & (do shell script \"id\") & \"") == nil
                     && Like.writeScript(true, track: "0A 1B") == nil,
                     "only a hexadecimal id is put into a script")
        suite.expect(Like.write(in: "true\n") == .liked(true) && Like.write(in: "false") == .liked(false)
                     && Like.write(in: " changed ") == .changed && Like.write(in: "unavailable") == .failed
                     && Like.write(in: "") == .failed && Like.write(in: "missing value") == .failed,
                     "a write ends as a new state, a track that was no longer the current one, or a failure")

        // What a press may do.
        var favorite = Like.Favorite()
        suite.expect(favorite.press(on: one) == .ask, "with nothing known the press asks for consent")
        favorite.begin(one)
        suite.expect(favorite.press(on: one) == .ask, "a read that has not answered is not a state to change")
        favorite.read(Like.Reading(track: first, liked: true))
        suite.expect(favorite.liked == true && favorite.press(on: one) == .write(track: first, liked: false),
                     "the press turns a favorite off for the track the state was read for")
        favorite.read(Like.Reading(track: first, liked: false))
        suite.expect(favorite.press(on: one) == .write(track: first, liked: true),
                     "and a song that is not a favorite on")
        suite.expect(favorite.press(on: two) == .reread && favorite.press(on: nil) == .reread,
                     "a press on a song other than the one the state was read for writes nothing: it is read again")
        favorite.begin(two)
        suite.expect(favorite.liked == nil && favorite.press(on: two) == .ask,
                     "the state read for the song before is dropped as soon as the next song's read begins, so it is neither shown nor changed")
        favorite.read(Like.Reading(track: second, liked: true))
        favorite.begin(two)
        suite.expect(favorite.liked == true && favorite.press(on: two) == .write(track: second, liked: false),
                     "a read again for the same song keeps what is shown while it runs")
        favorite.read(nil)
        suite.expect(favorite.liked == nil && favorite.press(on: two) == .ask, "a read that comes back empty leaves it unknown")
        favorite.begin(one)
        favorite.read(Like.Reading(track: first, liked: true))
        favorite.begin(nil)
        suite.expect(favorite.liked == nil && favorite.press(on: one) == .ask, "no song, no state")
        favorite.read(Like.Reading(track: first, liked: true))
        suite.expect(favorite.press(on: nil) == .reread, "a state that belongs to no song on the island is never written to")

        // What a write leaves.
        favorite.begin(one)
        favorite.read(Like.Reading(track: first, liked: true))
        favorite.wrote(.failed)
        suite.expect(favorite.liked == true, "a write that failed leaves the state as it was")
        favorite.wrote(.liked(false))
        suite.expect(favorite.liked == false && favorite.press(on: one) == .write(track: first, liked: true),
                     "a write that went through shows the new state")
        favorite.wrote(.changed)
        suite.expect(favorite.liked == nil && favorite.press(on: one) == .ask,
                     "a write that found another track playing leaves nothing to show for this one")

        // The heart is on the page only where it can be seen.
        suite.expect(NotchMusicSidePlace.like.showsHeart(offered: true, preview: false)
                     && !NotchMusicSidePlace.output.showsHeart(offered: true, preview: false)
                     && !NotchMusicSidePlace.like.showsHeart(offered: false, preview: false)
                     && !NotchMusicSidePlace.like.showsHeart(offered: true, preview: true),
                     "the heart is on the page only when Settings chose it, in the island itself and for a song that has one")

        // The service is not in the test binary, so the order of its steps is pinned at its source.
        func text(_ path: String) -> String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }
        let service = text("Sources/Vorssaint/Services/Notch/NotchAppleMusicLikeService.swift")
        func method(_ signature: String) -> String {
            guard let start = service.range(of: signature),
                  let end = service.range(of: "\n    }\n", range: start.upperBound..<service.endIndex)
            else { return "" }
            return String(service[start.lowerBound..<end.upperBound])
        }
        let refresh = method("func refresh(for playback: NotchPlayback?)")
        if let gate = refresh.range(of: "showsHeart("), let background = refresh.range(of: "queue.async"),
           let consent = refresh.range(of: "NotchMusicAutomation.access(to: target) == .granted"),
           let ask = refresh.range(of: "AppleScriptRunner.runDetailed(NotchAppleMusicLikeSupport.readScript)") {
            suite.expect(gate.lowerBound < background.lowerBound && consent.lowerBound < ask.lowerBound,
                         "Music is asked nothing while the heart is not on the page, and only once the consent already given has been checked without asking")
        } else {
            suite.expect(false, "a refresh checks that the heart is shown, then the consent, and only then asks Music")
        }
        suite.expect(!refresh.isEmpty && !refresh.contains("consentToAutomate")
                     && service.components(separatedBy: "consentToAutomate").count == 2
                     && method("private func requestAccess(").contains("consentToAutomate"),
                     "the one call that can raise the system's prompt is the one a press on the heart makes")
        suite.expect(refresh.contains("favorite.begin(NotchMusicIdentity(playback))") && refresh.contains("favorite.begin(nil)")
                     && refresh.contains("favorite.read(reading)") && method("func stop()").contains("favorite.begin(nil)"),
                     "a read starts for the song on the island, drops the state of the one before, and ends with what Music said")
        let toggle = method("func toggle(for playback: NotchPlayback?)")
        suite.expect(toggle.contains("favorite.press(on:") && toggle.contains("NotchAppleMusicLikeSupport.writeScript(liked, track: track)")
                     && toggle.contains("favorite.wrote(result)")
                     && toggle.contains("case .changed: self.refresh(for: NotchMusicService.shared.playback)")
                     && toggle.contains("case .failed: self.failed = true"),
                     "a press writes to the track the state was read for, and a write that found another track playing reads again instead of failing")
        let view = text("Sources/Vorssaint/UI/Notch/NotchMusicView.swift")
        suite.expect(view.contains(".showsHeart(offered: showsHeart, preview: preview)")
                     && view.contains(".onChange(of: sideButtonChoice)"),
                     "the page shows the heart by the same rule the service reads by, and reads again when Settings changes the choice")
    }
}
