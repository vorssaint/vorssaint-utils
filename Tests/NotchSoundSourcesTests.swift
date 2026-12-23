// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum NotchSoundSourcesTests {
    static func run(_ suite: TestSuite) {
        safariTabsBesideAnotherPlayer(suite)
        safariAsMainSource(suite)
        audioOnlyApps(suite)
        retention(suite)
        pausedSafariTabs(suite)
        closedSafariTabs(suite)
        mainSourceNeverListed(suite)
        playersOwnSource(suite)
        listedPlayer(suite)
        rowCount(suite)
        pinnedRow(suite)
        tabToOpen(suite)
        tabCovers(suite)
        transportReplacement(suite)
        unsplitSafari(suite)
        ordering(suite)
        listMode(suite)
        heights(suite)
        islandLimits(suite)
    }

    // MARK: - Fixtures

    private static let musicPID: Int32 = 500
    private static let safariPID: Int32 = 600
    private static let ownPID: Int32 = 42
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private static func music(playing: Bool = true) -> NotchPlaybackSource {
        NotchPlaybackSource(pid: musicPID, bundleIdentifier: "com.apple.Music", isMusicApp: true,
                            isPlaying: playing, hasTrack: true, displayName: "Music")
    }

    private static func safari(playing: Bool = true) -> NotchPlaybackSource {
        NotchPlaybackSource(pid: safariPID, bundleIdentifier: SafariTabAudioSupport.bundleIdentifier, isMusicApp: false,
                            isPlaying: playing, hasTrack: true, displayName: "Safari")
    }

    private static func tab(_ id: String, title: String, media: String? = nil, playing: Bool = true,
                            lastAudible: Date = start) -> SafariAudioTab {
        SafariAudioTab(id: id, title: title, webContentPID: nil, windowIndex: 1, tabIndex: 1,
                       isSingleTabWindow: false, isActive: false, isAudible: playing, isMuted: false,
                       volume: nil, isPaused: playing ? false : true, mediaTitle: media, mediaArtist: nil,
                       lastAudibleAt: lastAudible)
    }

    private static func merge(mainPID: Int32?, mainBundle: String? = nil,
                              nowPlaying: [NotchPlaybackSource], tabs: [SafariAudioTab] = [],
                              split: Bool = true, audioOnly: [NotchAudioOnlyApp]? = [],
                              previous: [NotchSoundSource] = [], now: Date = start) -> [NotchSoundSource] {
        NotchSoundSourcesSupport.merge(mainPID: mainPID, mainBundleIdentifier: mainBundle,
                                       nowPlaying: nowPlaying, safariTabs: tabs, splitSafari: split,
                                       safariPID: safariPID, javaScriptAvailable: true, audioOnly: audioOnly,
                                       ownPID: ownPID, previous: previous, now: now)
    }

    // MARK: - Merge rules

    private static func safariTabsBesideAnotherPlayer(_ suite: TestSuite) {
        let rows = merge(mainPID: musicPID, mainBundle: "com.apple.Music",
                         nowPlaying: [music(), safari()],
                         tabs: [tab("a", title: "Video A"), tab("b", title: "Video B")])
        suite.expect(rows.map(\.id).sorted() == ["safari-a", "safari-b"],
                     "two playing Safari tabs beside Music give two tab rows: \(rows.map(\.id))")
        suite.expect(!rows.contains { if case .nowPlaying = $0.kind { return true }; return false },
                     "Safari's own Now Playing row is replaced by its tabs")
        suite.expect(rows.allSatisfy { $0.subtitle == "Safari" && $0.iconPID == safariPID && $0.canMute && $0.canPlayPause },
                     "tab rows read Safari, show its icon and offer mute and play/pause")
    }

    private static func safariAsMainSource(_ suite: TestSuite) {
        let bundle = SafariTabAudioSupport.bundleIdentifier
        let tabs = [tab("a", title: "Page A", media: "Clip A"), tab("b", title: "Page B", media: "Clip B")]
        let first = merge(mainPID: safariPID, mainBundle: bundle, nowPlaying: [safari()], tabs: tabs)
        suite.expect(first.map(\.id) == ["safari-a", "safari-b"],
                     "with Safari as the player both playing tabs are listed: \(first.map(\.id))")
        suite.expect(first.first?.title == "Clip A", "a tab row shows the media title first")

        // The player moves between the tabs: the rows stay where they are.
        var rows = first
        for step in 1...3 {
            let client = NotchPlaybackSource(pid: safariPID, bundleIdentifier: bundle, isMusicApp: false,
                                             isPlaying: true, hasTrack: true,
                                             displayName: step % 2 == 0 ? "Clip A" : "Clip B")
            rows = merge(mainPID: safariPID, mainBundle: bundle, nowPlaying: [client],
                         tabs: step % 2 == 0 ? tabs : tabs.reversed(), previous: rows,
                         now: start + Double(step) * 5)
            suite.expect(rows.map(\.id) == first.map(\.id),
                         "whichever tab the player shows, both rows keep their order: \(rows.map(\.id))")
        }
    }

    private static func audioOnlyApps(_ suite: TestSuite) {
        let chrome = NotchPlaybackSource(pid: 700, bundleIdentifier: "com.google.Chrome", isMusicApp: false,
                                         isPlaying: true, hasTrack: true, displayName: "Chrome")
        let apps = [NotchAudioOnlyApp(pid: 700, name: "Chrome", isPlaying: true, isMuted: false),
                    NotchAudioOnlyApp(pid: 800, name: "Zoom", isPlaying: true, isMuted: true),
                    NotchAudioOnlyApp(pid: ownPID, name: "Vorssaint", isPlaying: true, isMuted: false),
                    NotchAudioOnlyApp(pid: musicPID, name: "Music", isPlaying: true, isMuted: false)]
        let rows = merge(mainPID: musicPID, nowPlaying: [music(), chrome], audioOnly: apps)
        suite.expect(rows.map(\.id).sorted() == ["audio-800", "now-playing-700"],
                     "an app that is also a Now Playing client is listed once; the main app and this app never: \(rows.map(\.id))")
        let zoom = rows.first { $0.id == "audio-800" }
        suite.expect(zoom?.isMuted == true && zoom?.canMute == true && zoom?.canPlayPause == false,
                     "an audio-only row can be muted and shows its muted state")

        let owned = NotchSoundSourcesSupport.merge(mainPID: musicPID, nowPlaying: [music(), chrome],
                                                   owners: [700: 900], safariTabs: [], splitSafari: true,
                                                   safariPID: safariPID, javaScriptAvailable: true,
                                                   audioOnly: [NotchAudioOnlyApp(pid: 900, name: "Chrome", isPlaying: true, isMuted: false)],
                                                   ownPID: ownPID, previous: [], now: start)
        suite.expect(owned.map(\.id) == ["now-playing-700"],
                     "a client's owning app is not listed again as an audio-only row: \(owned.map(\.id))")

        let off = merge(mainPID: musicPID, nowPlaying: [music()], audioOnly: nil)
        suite.expect(off.isEmpty, "without the mixer no audio-only row is listed")
    }

    private static func retention(_ suite: TestSuite) {
        let playing = merge(mainPID: musicPID, nowPlaying: [music(), safari()], split: false)
        suite.expect(playing.map(\.id) == ["now-playing-\(safariPID)"], "a second player is listed while it plays")

        let paused = merge(mainPID: musicPID, nowPlaying: [music(), safari(playing: false)], split: false,
                           previous: playing, now: start + 9)
        suite.expect(paused.map(\.id) == ["now-playing-\(safariPID)"] && paused.first?.isPlaying == false,
                     "a paused source is still listed 9 s after it stopped")

        let later = merge(mainPID: musicPID, nowPlaying: [music(), safari(playing: false)], split: false,
                          previous: paused, now: start + 11)
        suite.expect(later.isEmpty, "a paused source is gone 11 s after it stopped")

        let vanished = merge(mainPID: musicPID, nowPlaying: [music()], split: false, previous: playing, now: start + 5)
        suite.expect(vanished.map(\.id) == ["now-playing-\(safariPID)"] && vanished.first?.isPlaying == false,
                     "a source that stopped reporting stays, stopped, for its moment")
    }

    private static func pausedSafariTabs(_ suite: TestSuite) {
        let old = tab("a", title: "Page A", playing: false, lastAudible: start - 60)
        let listed = merge(mainPID: musicPID, nowPlaying: [music()], tabs: [old])
        suite.expect(listed.map(\.id) == ["safari-a"],
                     "a paused tab the service still lists is shown past the retention: \(listed.map(\.id))")
        let gone = merge(mainPID: musicPID, nowPlaying: [music()], tabs: [tab("b", title: "Page B")], previous: listed)
        suite.expect(!gone.contains { $0.id == "safari-a" },
                     "once the service drops it, an old tab leaves: \(gone.map(\.id))")
        let main = merge(mainPID: safariPID, mainBundle: SafariTabAudioSupport.bundleIdentifier,
                         nowPlaying: [safari()], tabs: [old, tab("b", title: "Page B")])
        suite.expect(main.map(\.id).sorted() == ["safari-a", "safari-b"],
                     "a paused tab is listed with Safari as the player too: \(main.map(\.id))")
    }

    private static func closedSafariTabs(_ suite: TestSuite) {
        let zoom = NotchAudioOnlyApp(pid: 800, name: "Zoom", isPlaying: true, isMuted: false)
        let both = [tab("a", title: "Page A"), tab("b", title: "Page B")]
        let before = merge(mainPID: musicPID, nowPlaying: [music(), safari()], tabs: both, audioOnly: [zoom])
        let closed = merge(mainPID: musicPID, nowPlaying: [music()], tabs: [both[1]], previous: before, now: start + 1)
        suite.expect(closed.map(\.id).sorted() == ["audio-800", "safari-b"],
                     "a tab the service no longer reports leaves at once: \(closed.map(\.id))")
        let stopped = closed.first { $0.id == "audio-800" }
        suite.expect(stopped?.isPlaying == false,
                     "an audio-only source that stopped is still kept within the retention")
        let player = merge(mainPID: musicPID, nowPlaying: [music(), safari()], split: false)
        let quit = merge(mainPID: musicPID, nowPlaying: [music()], tabs: [both[1]], split: false,
                         previous: player, now: start + 1)
        suite.expect(quit.map(\.id) == ["now-playing-\(safariPID)"] && quit.first?.isPlaying == false,
                     "a Now Playing source that stopped is still kept within the retention: \(quit.map(\.id))")
    }

    private static func mainSourceNeverListed(_ suite: TestSuite) {
        let first = merge(mainPID: safariPID, nowPlaying: [music(), safari()], split: false)
        let swapped = merge(mainPID: musicPID, nowPlaying: [music(), safari()], split: false, previous: first, now: start + 1)
        suite.expect(first.map(\.id) == ["now-playing-\(musicPID)"]
                     && swapped.map(\.id) == ["now-playing-\(safariPID)"],
                     "the main source is never listed, even right after it was a row: \(first.map(\.id)) \(swapped.map(\.id))")
        let alone = merge(mainPID: musicPID, nowPlaying: [music()], audioOnly: [
            NotchAudioOnlyApp(pid: musicPID, name: "Music", isPlaying: true, isMuted: false)])
        suite.expect(alone.isEmpty, "the main app alone leaves the list empty")
    }

    private static func playersOwnSource(_ suite: TestSuite) {
        func main(_ pid: Int32?, bundle: String? = nil, owners: [Int32: Int32] = [:], split: Bool = true,
                  audioOnly: [NotchAudioOnlyApp]? = []) -> NotchSoundSource? {
            NotchSoundSourcesSupport.mainSource(mainPID: pid, mainBundleIdentifier: bundle, owners: owners,
                                                splitSafari: split, safariPID: safariPID,
                                                audioOnly: audioOnly, ownPID: ownPID)
        }
        let deezer = NotchAudioOnlyApp(pid: 900, name: "Deezer", isPlaying: true, isMuted: false)
        let byPID = main(900, audioOnly: [deezer])
        suite.expect(byPID?.kind == .audioOnly(ownerPID: 900) && byPID?.canMute == true
                     && byPID?.canPlayPause == false && byPID?.isMuted == false,
                     "the player's app heard by the mixer can be muted")
        suite.expect(main(901, owners: [901: 900], audioOnly: [deezer])?.kind == .audioOnly(ownerPID: 900),
                     "a player's process is found through the app it belongs to")
        let muted = main(900, audioOnly: [NotchAudioOnlyApp(pid: 900, name: "Deezer", isPlaying: false, isMuted: true)])
        suite.expect(muted?.isMuted == true && muted?.isPlaying == false, "a muted player's app says so")
        suite.expect(main(900, audioOnly: [deezer]) == byPID, "an unchanged source compares equal")
        suite.expect(main(900, audioOnly: nil) == nil, "without the mixer an app has no source")
        suite.expect(main(901, audioOnly: [deezer]) == nil, "an app the mixer does not hear has no source")
        suite.expect(main(nil, audioOnly: [deezer]) == nil, "without a player there is no source")
        suite.expect(main(ownPID, audioOnly: [NotchAudioOnlyApp(pid: ownPID, name: "Vorssaint", isPlaying: true,
                                                                isMuted: false)]) == nil,
                     "this app is never the player's source")

        let bundle = SafariTabAudioSupport.bundleIdentifier
        let safariApp = NotchAudioOnlyApp(pid: safariPID, name: "Safari", isPlaying: true, isMuted: false)
        suite.expect(main(safariPID, bundle: bundle, audioOnly: [safariApp]) == nil,
                     "with tabs split, all of Safari is never muted")
        suite.expect(main(601, owners: [601: safariPID], audioOnly: [safariApp]) == nil,
                     "with tabs split, a Safari process is never muted as a whole either")
        suite.expect(main(safariPID, bundle: bundle, split: false, audioOnly: [safariApp])?.kind
                     == .audioOnly(ownerPID: safariPID),
                     "with tabs not split Safari is muted as one app")
    }

    private static func listedPlayer(_ suite: TestSuite) {
        let bundle = SafariTabAudioSupport.bundleIdentifier
        let tabs = [tab("a", title: "Page A")]
        func listed(_ pid: Int32?, bundle: String? = nil, owners: [Int32: Int32] = [:],
                    tabs: [SafariAudioTab], split: Bool = true, playback: Bool = true) -> Bool {
            NotchSoundSourcesSupport.mainIsListed(hasPlayback: playback, mainPID: pid, mainBundleIdentifier: bundle,
                                                  owners: owners, safariTabs: tabs, splitSafari: split,
                                                  safariPID: safariPID)
        }
        suite.expect(listed(safariPID, bundle: bundle, tabs: tabs), "Safari with listed tabs is among the rows")
        suite.expect(listed(601, owners: [601: safariPID], tabs: tabs), "Safari is also known by the app it belongs to")
        suite.expect(!listed(safariPID, bundle: bundle, tabs: []), "without tabs Safari keeps its own row")
        suite.expect(!listed(safariPID, bundle: bundle, tabs: tabs, split: false),
                     "with tabs not split Safari keeps its own row")
        suite.expect(!listed(musicPID, bundle: "com.apple.Music", tabs: tabs), "another player keeps its own row")
        suite.expect(!listed(safariPID, bundle: bundle, tabs: tabs, playback: false),
                     "with nothing playing back there is no player to find among the rows")
    }

    private static func rowCount(_ suite: TestSuite) {
        typealias S = NotchSoundSourcesSupport
        suite.expect(S.otherSources(rows: 2, mainIsListed: true) == 1
                     && S.otherSources(rows: 2, mainIsListed: false) == 2
                     && S.otherSources(rows: 0, mainIsListed: true) == 0,
                     "a listed player is one of the rows, and the count never goes below zero")
        func usesList(_ rows: Int) -> Bool {
            S.usesList(hasMainPlayer: true, otherSources: S.otherSources(rows: rows, mainIsListed: true),
                       showAllSources: true)
        }
        func total(_ rows: Int, listed: Bool) -> Int {
            S.sourceCount(hasMainPlayer: true, otherSources: S.otherSources(rows: rows, mainIsListed: listed))
        }
        suite.expect(!usesList(1), "one Safari tab alone keeps the big player")
        suite.expect(usesList(2) && total(2, listed: true) == 2, "two tabs are a list of exactly two rows")
        suite.expect(total(3, listed: true) == 3, "two tabs and another app are three rows")
        suite.expect(total(2, listed: false) == 3, "another player and two tabs are three rows")
    }

    private static func pinnedRow(_ suite: TestSuite) {
        typealias S = NotchSoundSourcesSupport
        let both = [tab("a", title: "Page A"), tab("b", title: "Page B")]
        func pin(_ previous: NotchPinnedTab?, shown: String?, tabs: [SafariAudioTab],
                 lacks: Bool = false) -> NotchPinnedTab? {
            S.pinnedTab(previous: previous, shown: shown, tabs: tabs, lacksPrevious: lacks, lacksNext: lacks)
        }
        let first = pin(nil, shown: "a", tabs: both, lacks: true)
        suite.expect(first?.id == "a" && first?.isShown == true, "the shown tab is pinned first")
        suite.expect(pin(nil, shown: nil, tabs: both) == nil, "with no tab matched nothing is pinned")
        let away = pin(first, shown: "b", tabs: both)
        suite.expect(away?.id == "a" && away?.isShown == false, "the pin stays while the player shows the other tab")
        suite.expect(away?.lacksPrevious == true && away?.lacksNext == true,
                     "what the pinned tab lacked is kept while another is shown")
        let back = pin(away, shown: "a", tabs: both)
        suite.expect(back?.id == "a" && back?.isShown == true && back?.lacksPrevious == false,
                     "back on the pinned tab, the player's word is read again")
        let paused = [tab("a", title: "Page A", playing: false), both[1]]
        suite.expect(pin(first, shown: "b", tabs: paused)?.id == "b",
                     "a paused pinned tab gives way to the tab the player shows")
        suite.expect(pin(first, shown: nil, tabs: paused)?.id == "a",
                     "a paused pinned tab stays while the player shows none")
        suite.expect(pin(first, shown: "b", tabs: [both[1]])?.id == "b", "a closed pinned tab gives way")
        suite.expect(pin(first, shown: nil, tabs: [both[1]]) == nil, "a closed pinned tab leaves no pin behind")
        suite.expect(S.shownTabID(title: "Page A", bundleIdentifier: "com.apple.Music", pid: musicPID,
                                  safariPID: safariPID, splitSafari: true, tabs: both) == nil,
                     "once Safari is not the player no tab is shown, so nothing is pinned")

        suite.expect(S.canSkip(tab: "a", pinned: first, shown: "a", performable: true),
                     "a skip is offered on the pinned tab while it is shown")
        suite.expect(!S.canSkip(tab: "a", pinned: first, shown: "b", performable: true)
                     && !S.canSkip(tab: "a", pinned: first, shown: nil, performable: true),
                     "a skip never reaches the other tab")
        suite.expect(!S.canSkip(tab: "b", pinned: first, shown: "b", performable: true)
                     && !S.canSkip(tab: "a", pinned: nil, shown: "a", performable: true)
                     && !S.canSkip(tab: "a", pinned: first, shown: "a", performable: false),
                     "no skip off the pinned row, or when the player cannot")
    }

    private static func tabToOpen(_ suite: TestSuite) {
        let bundle = SafariTabAudioSupport.bundleIdentifier
        let tabs = [tab("a", title: "Page A", media: "Clip A"), tab("b", title: "Page B", media: "Clip B")]
        func open(_ title: String?, bundle: String? = bundle, pid: Int32? = safariPID, owners: [Int32: Int32] = [:],
                  tabs: [SafariAudioTab], split: Bool = true) -> String? {
            NotchSoundSourcesSupport.shownTabID(title: title, bundleIdentifier: bundle, pid: pid, owners: owners,
                                                safariPID: safariPID, splitSafari: split, tabs: tabs)
        }
        suite.expect(open("Clip B", tabs: tabs) == "b", "the tab is found by its media title")
        suite.expect(open("Clip B", bundle: nil, pid: 601, owners: [601: safariPID], tabs: tabs) == "b",
                     "Safari is also known by the app it belongs to")
        suite.expect(open("Other", tabs: [tab("a", title: "Page A"), tab("b", title: "Page B", playing: false)]) == "a",
                     "the only tab making sound is opened whatever the title")
        suite.expect(open("Page A", tabs: [tab("a", title: "Page A", playing: false)]) == "a",
                     "a paused tab still listed is found by its title")
        suite.expect(open("Other", tabs: tabs) == nil, "with two playing and no match Safari is just brought forward")
        suite.expect(open("Clip A", bundle: "com.apple.Music", pid: musicPID, tabs: tabs) == nil,
                     "another player is never a Safari tab")
        suite.expect(open("Clip A", tabs: tabs, split: false) == nil && open("Clip A", tabs: []) == nil,
                     "with no tabs to choose from there is none to open")
    }

    private static func tabCovers(_ suite: TestSuite) {
        let tabs = [tab("a", title: "Page A", media: "Clip A"), tab("b", title: "Page B", media: "Clip B")]
        func covers(_ previous: [String: NotchTabCover<Int>], tabs: [SafariAudioTab], titled: String?,
                    data: UInt8?) -> [String: NotchTabCover<Int>] {
            NotchSoundSourcesSupport.tabCovers(previous: previous, tabs: tabs, titled: titled,
                                               data: data.map { Data([$0]) }, image: data.map(Int.init))
        }
        let one = covers([:], tabs: tabs, titled: "a", data: 1)
        suite.expect(one.mapValues(\.image) == ["a": 1], "the shown tab takes the player's cover")
        suite.expect(covers([:], tabs: tabs, titled: nil, data: 1).isEmpty
                     && covers([:], tabs: tabs, titled: "a", data: nil).isEmpty,
                     "without a titled tab or a cover none is kept")
        let two = covers(one, tabs: tabs, titled: "b", data: 2)
        suite.expect(two.mapValues(\.image) == ["a": 1, "b": 2], "each tab keeps its own cover")
        suite.expect(covers(one, tabs: tabs, titled: "b", data: 1)["b"] == nil,
                     "a cover another tab has is not taken")
        let renamed = [tab("a", title: "Page A", media: "Next"), tabs[1]]
        suite.expect(covers(two, tabs: renamed, titled: nil, data: nil).mapValues(\.image) == ["b": 2],
                     "a cover goes when its tab changes song")
        suite.expect(covers(two, tabs: [tabs[0]], titled: nil, data: nil).mapValues(\.image) == ["a": 1],
                     "a cover goes when its tab leaves")
    }

    private static func transportReplacement(_ suite: TestSuite) {
        typealias S = NotchSoundSourcesSupport
        for access: NotchMusicAutomation.Access? in [nil, .unavailable] {
            suite.expect(S.replacesTransport(canSendCommandsDirectly: false, access: access),
                         "a player out of reach gets its source's buttons: \(String(describing: access))")
        }
        for access: NotchMusicAutomation.Access? in [.granted, .consent, .denied] {
            suite.expect(!S.replacesTransport(canSendCommandsDirectly: false, access: access),
                         "automation keeps the transport and its prompts: \(String(describing: access))")
        }
        for access: NotchMusicAutomation.Access? in [nil, .unavailable, .granted] {
            suite.expect(!S.replacesTransport(canSendCommandsDirectly: true, access: access),
                         "a player taking direct commands keeps the transport: \(String(describing: access))")
        }
    }

    private static func unsplitSafari(_ suite: TestSuite) {
        let tabs = [tab("a", title: "Video A"), tab("b", title: "Video B")]
        let rows = merge(mainPID: musicPID, nowPlaying: [music(), safari()], tabs: tabs, split: false,
                         audioOnly: [NotchAudioOnlyApp(pid: safariPID, name: "Safari", isPlaying: true, isMuted: false)])
        suite.expect(rows.map(\.id) == ["now-playing-\(safariPID)"],
                     "with tabs not split, Safari is a single row: \(rows.map(\.id))")
    }

    private static func ordering(_ suite: TestSuite) {
        let first = merge(mainPID: musicPID, nowPlaying: [music()], audioOnly: [
            NotchAudioOnlyApp(pid: 801, name: "Old", isPlaying: true, isMuted: false),
            NotchAudioOnlyApp(pid: 802, name: "Recent", isPlaying: true, isMuted: false),
            NotchAudioOnlyApp(pid: 803, name: "Live", isPlaying: true, isMuted: false)])
        let second = merge(mainPID: musicPID, nowPlaying: [music()], audioOnly: [
            NotchAudioOnlyApp(pid: 801, name: "Old", isPlaying: false, isMuted: false),
            NotchAudioOnlyApp(pid: 802, name: "Recent", isPlaying: true, isMuted: false),
            NotchAudioOnlyApp(pid: 803, name: "Live", isPlaying: true, isMuted: false)], previous: first, now: start + 2)
        let third = merge(mainPID: musicPID, nowPlaying: [music()], audioOnly: [
            NotchAudioOnlyApp(pid: 801, name: "Old", isPlaying: false, isMuted: false),
            NotchAudioOnlyApp(pid: 802, name: "Recent", isPlaying: false, isMuted: false),
            NotchAudioOnlyApp(pid: 803, name: "Live", isPlaying: true, isMuted: false)], previous: second, now: start + 4)
        suite.expect(third.map(\.id) == ["audio-801", "audio-802", "audio-803"],
                     "rows already shown keep their places when they pause: \(third.map(\.id))")
        let stable = merge(mainPID: musicPID, nowPlaying: [music()], audioOnly: [
            NotchAudioOnlyApp(pid: 803, name: "Live", isPlaying: true, isMuted: false),
            NotchAudioOnlyApp(pid: 802, name: "Recent", isPlaying: true, isMuted: false),
            NotchAudioOnlyApp(pid: 801, name: "Old", isPlaying: true, isMuted: false)], previous: first, now: start + 6)
        suite.expect(stable.map(\.id) == first.map(\.id),
                     "sources playing together keep their places: \(stable.map(\.id)) vs \(first.map(\.id))")

        // Pausing the first row from the island must not move it under the cursor.
        let pair = merge(mainPID: musicPID, nowPlaying: [music()], audioOnly: [
            NotchAudioOnlyApp(pid: 801, name: "A", isPlaying: true, isMuted: false),
            NotchAudioOnlyApp(pid: 802, name: "B", isPlaying: true, isMuted: false)])
        let paused = merge(mainPID: musicPID, nowPlaying: [music()], audioOnly: [
            NotchAudioOnlyApp(pid: 801, name: "A", isPlaying: false, isMuted: false),
            NotchAudioOnlyApp(pid: 802, name: "B", isPlaying: true, isMuted: false)], previous: pair, now: start + 1)
        suite.expect(paused.map(\.id) == ["audio-801", "audio-802"],
                     "a paused first row stays first: \(paused.map(\.id))")
        let added = merge(mainPID: musicPID, nowPlaying: [music()], audioOnly: [
            NotchAudioOnlyApp(pid: 801, name: "A", isPlaying: false, isMuted: false),
            NotchAudioOnlyApp(pid: 802, name: "B", isPlaying: false, isMuted: false),
            NotchAudioOnlyApp(pid: 803, name: "C", isPlaying: true, isMuted: false)], previous: paused, now: start + 2)
        suite.expect(added.map(\.id) == ["audio-801", "audio-802", "audio-803"],
                     "a new playing row comes after the rows already shown: \(added.map(\.id))")
    }

    // MARK: - Geometry

    private static func listMode(_ suite: TestSuite) {
        typealias S = NotchSoundSourcesSupport
        suite.expect(!S.usesList(hasMainPlayer: true, otherSources: 0, showAllSources: true),
                     "the player alone keeps its page")
        suite.expect(!S.usesList(hasMainPlayer: false, otherSources: 1, showAllSources: true),
                     "one other source alone keeps the idle page and its row")
        suite.expect(!S.usesList(hasMainPlayer: false, otherSources: 0, showAllSources: true)
                     && !S.usesList(hasMainPlayer: false, otherSources: -3, showAllSources: true),
                     "nothing playing keeps the idle page")
        suite.expect(S.usesList(hasMainPlayer: true, otherSources: 1, showAllSources: true),
                     "the player and one other source are listed")
        suite.expect(S.usesList(hasMainPlayer: false, otherSources: 2, showAllSources: true),
                     "two other sources are listed without a player")
        for main in [false, true] {
            for others in 0...6 {
                suite.expect(!S.usesList(hasMainPlayer: main, otherSources: others, showAllSources: false),
                             "with the setting off the page never lists: main \(main), \(others) others")
            }
        }
        suite.expect(S.sourceCount(hasMainPlayer: true, otherSources: 3) == 4
                     && S.sourceCount(hasMainPlayer: false, otherSources: 3) == 3
                     && S.sourceCount(hasMainPlayer: false, otherSources: -1) == 0,
                     "the player counts as one source")
    }

    private static func heights(_ suite: TestSuite) {
        typealias S = NotchSoundSourcesSupport
        suite.expect(S.listRowHeight == 40 && S.listMaxVisibleRows == 4, "rows are 40 pt, four in view")
        suite.expect(S.listHeight(rows: 0) == 0 && S.listHeight(rows: -2) == 0, "an empty list takes no room")
        let expected: [CGFloat] = [40, 82, 124, 166, 166, 166]
        for rows in 1...6 {
            suite.expect(S.listHeight(rows: rows) == expected[rows - 1],
                         "\(rows) rows take \(expected[rows - 1]) pt: \(S.listHeight(rows: rows))")
        }
        suite.expect(S.listHeight(rows: 9) == S.listHeight(rows: S.listMaxVisibleRows),
                     "past four rows the list scrolls instead of growing")
        for band: CGFloat in [0, 32, 38] {
            let top = band > 0 ? band + NotchLayout.spacing : S.listTopRowHeight + NotchLayout.rowSpacing
            suite.expect(S.listTopRoom(band: band) == top, "the room above the list: band \(band)")
            for rows in 1...6 {
                suite.expect(S.listPageHeight(rows: rows, band: band)
                             == top + S.listHeight(rows: rows) + NotchLayout.musicBottomRoom,
                             "the list's page is its rows and the room around them: band \(band), \(rows) rows")
            }
        }

        suite.expect(S.idleListHeight == 56 && S.idlePageHeight == 56 + NotchLayout.rowSpacing,
                     "the idle page's one row is a header and a row: \(S.idleListHeight)")
        suite.expect(S.idleShare(height: 300, resting: 100) == S.idlePageHeight
                     && S.idleShare(height: 100 + S.idlePageHeight, resting: 100) == S.idlePageHeight
                     && S.idleShare(height: 100 + S.idlePageHeight - 1, resting: 100) == 0,
                     "a short idle page keeps its row whole or leaves it out")

        let name = "vorss.tests.notch-sound-sources"
        if let defaults = UserDefaults(suiteName: name) {
            defaults.removePersistentDomain(forName: name)
            suite.expect(S.isEnabled(in: defaults), "listing every source is on by default")
            defaults.set(false, forKey: DefaultsKey.notchMusicShowAllSources)
            suite.expect(!S.isEnabled(in: defaults)
                         && !S.usesList(hasMainPlayer: true, otherSources: 3, showAllSources: S.isEnabled(in: defaults)),
                         "with the setting off the player keeps its page")
            defaults.removePersistentDomain(forName: name)
        } else {
            suite.expect(false, "a test defaults suite can be made")
        }
    }

    private static func islandLimits(_ suite: TestSuite) {
        typealias S = NotchSoundSourcesSupport
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        for notched in [false, true] {
            for layout: NotchSize in [.compact, .spacious] {
                var geometry = NotchGeometry(screen: screen, safeAreaTop: notched ? 32 : 0,
                                             cameraWidth: notched ? 210 : 0, layout: layout, silhouette: .capsule)
                geometry.pageTop = NotchModule.music.pageTop
                let band = geometry.musicBandHeight
                let limit = screen.height - 48
                let content = { (size: CGSize) in geometry.contentSize(for: size).height }

                // One source: the island is exactly as tall as before.
                let rest = geometry.expandedSize(module: .music)
                suite.expect(geometry.expandedSize(module: .music, musicOtherSources: 0) == rest,
                             "the player alone keeps its island: \(layout), notched \(notched)")
                let idle = geometry.expandedSize(module: .music, musicHasContent: false)
                let idleWithSource = geometry.expandedSize(module: .music, musicHasContent: false, musicOtherSources: 1)
                suite.expect(idleWithSource.height == min(idle.height + S.idlePageHeight, limit)
                             && idleWithSource.width == idle.width,
                             "the idle page grows by its one row: \(layout), notched \(notched)")

                // Two sources or more: as tall as the rows in view.
                for (main, others) in [(true, 1), (false, 2), (true, 2), (true, 3), (false, 5), (true, 5)] {
                    let rows = S.sourceCount(hasMainPlayer: main, otherSources: others)
                    let size = geometry.expandedSize(module: .music, musicHasContent: main, musicOtherSources: others)
                    suite.expect(content(size) == S.listPageHeight(rows: rows, band: band) && size.width == rest.width,
                                 "the island fits \(min(rows, 4)) rows: main \(main), \(others) others, \(layout), notched \(notched): \(content(size))")
                }
                let four = geometry.expandedSize(module: .music, musicHasContent: true, musicOtherSources: 3)
                let six = geometry.expandedSize(module: .music, musicHasContent: true, musicOtherSources: 5)
                suite.expect(four == six, "past four rows the island stops growing: \(layout)")
                let volume = geometry.expandedSize(module: .music, musicShowsVolume: true, musicOtherSources: 1)
                suite.expect(volume == geometry.expandedSize(module: .music, musicOtherSources: 1),
                             "the list has no volume row to grow for: \(layout)")

                let extras = geometry.musicExtrasHeight
                let both = geometry.expandedSize(module: .music, musicExtraHeight: extras, musicOtherSources: 5)
                suite.expect(both.height == min(six.height + extras, limit),
                             "an open extra grows the island below the list: \(layout), notched \(notched)")
                suite.expect(both.height <= limit, "the island never passes the screen's limit: \(layout)")

                geometry.quickAccessBottomInset = 700
                let capped = geometry.expandedSize(module: .music, musicExtraHeight: extras, musicOtherSources: 5)
                suite.expect(capped.height <= limit - 700,
                             "the list never pushes the island under the quick access bar: \(capped.height)")
            }
        }
        for height in [NotchSize.heightRange.lowerBound, 320, NotchSize.defaultHeight] {
            var geometry = NotchGeometry(screen: screen, safeAreaTop: 32, cameraWidth: 210, layout: .custom,
                                         customWidth: NotchSize.defaultWidth, customHeight: Double(height),
                                         silhouette: .capsule)
            geometry.pageTop = NotchModule.music.pageTop
            for others in [1, 5] {
                let size = geometry.expandedSize(module: .music, musicExtraHeight: geometry.musicExtrasHeight,
                                                 musicOtherSources: others)
                suite.expect(size.height <= geometry.customHeight && geometry.customHeight == CGFloat(height),
                             "a custom island at \(height) pt keeps its height with \(others + 1) sources: \(size.height)")
            }
            let idle = geometry.expandedSize(module: .music, musicHasContent: false, musicOtherSources: 1)
            suite.expect(idle.height <= geometry.customHeight,
                         "a custom island at \(height) pt keeps its height with the idle row: \(idle.height)")
        }
    }
}
