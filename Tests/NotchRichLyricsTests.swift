// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum NotchRichLyricsTests {
    static func run(_ suite: TestSuite) {
        let track = RadialNowPlayingSnapshot(title: "A & B + C", artist: "Artist", album: "Album",
                                            artworkData: nil, appBundleIdentifier: "org.example.player", appPID: 42)
        let playback = NotchPlayback(track: track, isPlaying: true, elapsed: 0, duration: 30,
                                     rate: 1, sampledAt: .now, canSeek: false)
        let identity = NotchMusicIdentity(playback)
        let ttml = "<tt xmlns=\"http://www.w3.org/ns/ttml\"><body><div><p begin=\"1\" end=\"4\"><span begin=\"1\" end=\"2\">Local</span> <span begin=\"2\" end=\"4\">words</span></p></div></body></tt>"
        func data(_ value: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: value) }
        for provider in [NotchLyricsProvider.betterLyrics, .unison] {
            let url = NotchRichLyricsSupport.lookupURL(for: identity, provider: provider)!
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            suite.expect(url.scheme == "https" && query.count == 4
                         && query.contains { $0.value == "A & B + C" }
                         && query.contains { $0.value == "Album" }
                         && query.contains { $0.value == "30" },
                         "rich provider URLs encode recording metadata and duration without needing a particular player")
        }
        suite.expect(NotchRichLyricsSupport.lookupURL(for: identity, provider: .lrclib) == nil,
                     "the original LRCLIB lookup stays on its own path")
        let better = NotchRichLyricsSupport.decode(data(["ttml": ttml]), for: identity, provider: .betterLyrics)
        suite.expect(better?.lines.first?.syllables.count == 2 && better?.credits.first?.name == "Better Lyrics"
                     && better?.credits.first?.url.host == "betterlyrics.org",
                     "Better Lyrics TTML uses native timing and includes source attribution")
        suite.expect(NotchRichLyricsSupport.decode(data(["ttml": ttml, "score": 0.3]), for: identity, provider: .betterLyrics) == nil
                     && NotchRichLyricsSupport.decode(data(["error": "API key required"]), for: identity, provider: .betterLyrics) == nil,
                     "low-confidence and API-key error envelopes never become lyrics")
        let key = String(repeating: "a", count: 64)
        var entry: [String: Any] = ["song": identity.title, "artist": "Artist, Guest", "album": "Album",
                                  "duration": 30.0, "videoId": "abcdefghijk", "format": "ttml", "lyrics": ttml,
                                  "submitter": ["keyId": key, "displayName": "Contributor"]]
        func unison(_ entry: [String: Any]) -> NotchLyrics? {
            NotchRichLyricsSupport.decode(data(["success": true, "data": entry]), for: identity, provider: .unison)
        }
        let community = unison(entry)
        suite.expect(community?.lines.first?.syllables.count == 2 && community?.credits.map(\.name) == ["Unison", "Contributor"]
                     && community?.credits.first?.url.absoluteString == "https://unison.betterlyrics.org/song/abcdefghijk"
                     && community?.credits.last?.url.absoluteString == "https://unison.betterlyrics.org/curator/\(key)",
                     "Unison retains source and submitter links with its native TTML")
        for (field, wrong): (String, Any) in [("song", "Other"), ("artist", "Other Artist"), ("album", "Other Album"),
                                              ("duration", 40), ("videoId", "../bad-path"), ("hidden", true), ("format", "html"),
                                              ("submitter", ["keyId": key, "displayName": "bad\nname"]),
                                              ("submitter", ["keyId": "https://evil.example", "displayName": "Name"])] {
            var invalid = entry; invalid[field] = wrong
            suite.expect(unison(invalid) == nil, "wrong recordings and unsafe attribution metadata are rejected")
        }
        entry.removeValue(forKey: "submitter")
        suite.expect(unison(entry) == nil, "Unison lyrics are not shown without their required submitter credit")
        entry["submitter"] = ["keyId": key, "displayName": "Contributor"]
        entry["format"] = "lrc"; entry["lyrics"] = "[00:01]Verse"
        suite.expect(unison(entry)?.lines.first?.time == 1, "Unison LRC keeps line timing")
        entry["format"] = "plain"; entry["lyrics"] = "Untimed words"
        suite.expect(unison(entry)?.lines.isEmpty == true && unison(entry)?.plain == "Untimed words"
                     && unison(entry)?.credits.count == 2, "Unison plain text retains credits without invented timing")
        suite.expect(NotchRichLyricsSupport.decode(Data(repeating: 32, count: NotchRichLyricsSupport.maximumBytes + 1),
                     for: identity, provider: .betterLyrics) == nil, "rich response envelopes are bounded")
        let domain = "com.vorssaint.tests.rich-lyrics"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.removePersistentDomain(forName: domain)
        suite.expect(NotchLyricsProvider.selected(in: defaults) == .lrclib, "existing users retain LRCLIB by default")
        defaults.set("appleMusic", forKey: DefaultsKey.notchLyricsProvider)
        suite.expect(NotchLyricsProvider.selected(in: defaults) == .lrclib, "the removed Apple provider falls back to LRCLIB")
        defaults.set("unison", forKey: DefaultsKey.notchLyricsProvider)
        suite.expect(NotchLyricsProvider.selected(in: defaults) == .unison
                     && SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchLyricsProvider),
                     "the selected provider is a portable preference, not an account grant")
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.notchLyricsProviders(language)
            let values = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            suite.expect(values.count == 6 && values.allSatisfy { !$0.isEmpty }
                         && strings.source.components(separatedBy: "%@").count == 2
                         && strings.submittedBy.components(separatedBy: "%@").count == 2,
                         "every locale supplies provider disclosures, attribution labels and cache-miss help")
        }
        lifecycle(suite, playback: playback)
    }

    private static func lifecycle(_ suite: TestSuite, playback: NotchPlayback) {
        typealias Context = NotchLyricsContract
        Context.Preferences.enabled = true
        Context.Preferences.online = true
        Context.Preferences.provider = .betterLyrics
        Context.NotchLyricsDownload.requests = []
        defer {
            Context.Preferences.provider = .lrclib
            Context.Preferences.online = false
            Context.NotchLyricsDownload.requests = []
            Context.resetPresentation()
        }
        let service = Context.LookupService()
        service.update(playback: playback, visible: true)
        let betterRequest = Context.NotchLyricsDownload.requests.last!
        suite.expect(betterRequest.url.host == "api.betterlyrics.org", "the selected provider alone receives a request")
        Context.Preferences.provider = .unison
        service.update(playback: playback, visible: true)
        let unisonRequest = Context.NotchLyricsDownload.requests.last!
        betterRequest.completion(.payload(Data("{\"ttml\":\"obsolete\"}".utf8)))
        Context.DispatchQueue.main.drain()
        suite.expect(betterRequest.session.cancelled && service.lyrics == nil
                     && unisonRequest.url.host == "unison.betterlyrics.org",
                     "provider changes cancel the previous request and reject its late reply")
        service.hide()
        let count = Context.NotchLyricsDownload.requests.count
        unisonRequest.completion(.missing)
        Context.DispatchQueue.main.drain()
        suite.expect(service.lyrics == nil && Context.NotchLyricsDownload.requests.count == count,
                     "a hidden view cannot publish or start fallback requests")
        Context.Preferences.provider = .betterLyrics
        service.update(playback: playback, visible: true)
        Context.NotchLyricsDownload.requests.last!.completion(.accessRequired)
        Context.DispatchQueue.main.drain()
        suite.expect(service.state == .accessRequired, "a key-required response is distinguishable from missing lyrics")
        Context.Preferences.provider = .lrclib
        service.update(playback: playback, visible: true)
        suite.expect(Context.NotchLyricsDownload.requests.last?.url.host == "lrclib.net",
                     "switching back restores the original LRCLIB path")
    }
}
