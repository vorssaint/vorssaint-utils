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
        mainSourceNeverListed(suite)
        unsplitSafari(suite)
        ordering(suite)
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

    private static func merge(mainPID: Int32?, mainTitle: String? = nil, mainBundle: String? = nil,
                              nowPlaying: [NotchPlaybackSource], tabs: [SafariAudioTab] = [],
                              split: Bool = true, audioOnly: [NotchAudioOnlyApp]? = [],
                              previous: [NotchSoundSource] = [], now: Date = start) -> [NotchSoundSource] {
        NotchSoundSourcesSupport.merge(mainPID: mainPID, mainTitle: mainTitle, mainBundleIdentifier: mainBundle,
                                       nowPlaying: nowPlaying, safariTabs: tabs, splitSafari: split,
                                       safariPID: safariPID, javaScriptAvailable: true, audioOnly: audioOnly,
                                       ownPID: ownPID, previous: previous, now: now)
    }

    // MARK: - Merge rules

    private static func safariTabsBesideAnotherPlayer(_ suite: TestSuite) {
        let rows = merge(mainPID: musicPID, mainTitle: "Song", mainBundle: "com.apple.Music",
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
        let tabs = [tab("a", title: "Page A", media: "Clip A"), tab("b", title: "Page B", media: "Clip B")]
        let byMedia = merge(mainPID: safariPID, mainTitle: "Clip A", mainBundle: SafariTabAudioSupport.bundleIdentifier,
                            nowPlaying: [safari()], tabs: tabs)
        suite.expect(byMedia.map(\.id) == ["safari-b"], "with Safari playing tab A, only tab B is listed: \(byMedia.map(\.id))")
        suite.expect(byMedia.first?.title == "Clip B", "a tab row shows the media title first")

        let byTitle = merge(mainPID: safariPID, mainTitle: "  page b ", mainBundle: SafariTabAudioSupport.bundleIdentifier,
                            nowPlaying: [safari()], tabs: tabs)
        suite.expect(byTitle.map(\.id) == ["safari-a"], "the main tab is also found by its page title, case and spaces aside")

        let onePlaying = [tab("a", title: "Page A"), tab("b", title: "Page B", playing: false, lastAudible: start - 2)]
        let unmatched = merge(mainPID: safariPID, mainTitle: "Something else",
                              mainBundle: SafariTabAudioSupport.bundleIdentifier, nowPlaying: [safari()], tabs: onePlaying)
        suite.expect(unmatched.map(\.id) == ["safari-b"],
                     "without a title match the only playing tab is taken as the main one: \(unmatched.map(\.id))")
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

        let owned = NotchSoundSourcesSupport.merge(mainPID: musicPID, mainTitle: nil, nowPlaying: [music(), chrome],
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
        suite.expect(third.map(\.id) == ["audio-803", "audio-802", "audio-801"],
                     "playing sources come first, then the most recently heard: \(third.map(\.id))")
        let stable = merge(mainPID: musicPID, nowPlaying: [music()], audioOnly: [
            NotchAudioOnlyApp(pid: 803, name: "Live", isPlaying: true, isMuted: false),
            NotchAudioOnlyApp(pid: 802, name: "Recent", isPlaying: true, isMuted: false),
            NotchAudioOnlyApp(pid: 801, name: "Old", isPlaying: true, isMuted: false)], previous: first, now: start + 6)
        suite.expect(stable.map(\.id) == first.map(\.id),
                     "sources playing together keep their places: \(stable.map(\.id)) vs \(first.map(\.id))")
    }

    // MARK: - Geometry

    private static func heights(_ suite: TestSuite) {
        typealias S = NotchSoundSourcesSupport
        suite.expect(S.listHeight(rows: 0) == 0 && S.pageHeight(rows: 0) == 0 && S.listHeight(rows: -2) == 0,
                     "an empty list takes no room")
        suite.expect(S.listHeight(rows: 1) == 56 && S.pageHeight(rows: 1) == 56 + NotchLayout.rowSpacing,
                     "one row is a header and a row: \(S.listHeight(rows: 1))")
        suite.expect(S.listHeight(rows: 3) == 132 && S.pageHeight(rows: 3) == 132 + NotchLayout.rowSpacing,
                     "three rows: \(S.listHeight(rows: 3))")
        suite.expect(S.listHeight(rows: 5) == S.listHeight(rows: 3) && S.pageHeight(rows: 5) == S.pageHeight(rows: 3),
                     "past three rows the list scrolls instead of growing")
        suite.expect(S.pageShare(height: 300, resting: 100, rows: 2) == S.pageHeight(rows: 2)
                     && S.pageShare(height: 100 + S.minimumListHeight, resting: 100, rows: 3) == 0
                     && S.pageShare(height: 100 + S.pageHeight(rows: 1), resting: 100, rows: 3) == S.pageHeight(rows: 1),
                     "a short page keeps one legible row or none")

        let name = "vorss.tests.notch-sound-sources"
        if let defaults = UserDefaults(suiteName: name) {
            defaults.removePersistentDomain(forName: name)
            suite.expect(S.isEnabled(in: defaults), "listing every source is on by default")
            defaults.set(false, forKey: DefaultsKey.notchMusicShowAllSources)
            let height = S.isEnabled(in: defaults) ? S.pageHeight(rows: 3) : 0
            suite.expect(!S.isEnabled(in: defaults) && height == 0, "with the setting off the list adds no height")
            defaults.removePersistentDomain(forName: name)
        } else {
            suite.expect(false, "a test defaults suite can be made")
        }
    }

    private static func islandLimits(_ suite: TestSuite) {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let sources = NotchSoundSourcesSupport.pageHeight(rows: 3)
        for notched in [false, true] {
            for layout: NotchSize in [.compact, .spacious] {
                var geometry = NotchGeometry(screen: screen, safeAreaTop: notched ? 32 : 0,
                                             cameraWidth: notched ? 210 : 0, layout: layout, silhouette: .capsule)
                geometry.pageTop = NotchModule.music.pageTop
                let rest = geometry.expandedSize(module: .music)
                let grown = geometry.expandedSize(module: .music, musicSourcesHeight: sources)
                let both = geometry.expandedSize(module: .music, musicExtraHeight: geometry.musicExtrasHeight,
                                                 musicSourcesHeight: sources)
                suite.expect(grown.height == min(rest.height + sources, screen.height - 48)
                             && grown.width == rest.width,
                             "the island grows by the list: \(layout), notched \(notched)")
                suite.expect(both.height <= screen.height - 48, "the island never passes the screen's limit: \(layout)")

                geometry.quickAccessBottomInset = 700
                let capped = geometry.expandedSize(module: .music, musicExtraHeight: geometry.musicExtrasHeight,
                                                   musicSourcesHeight: sources)
                suite.expect(capped.height <= screen.height - 48 - 700,
                             "the list never pushes the island under the quick access bar: \(capped.height)")
            }
        }
        for height in [NotchSize.heightRange.lowerBound, 320, NotchSize.defaultHeight] {
            var geometry = NotchGeometry(screen: screen, safeAreaTop: 32, cameraWidth: 210, layout: .custom,
                                         customWidth: NotchSize.defaultWidth, customHeight: Double(height),
                                         silhouette: .capsule)
            geometry.pageTop = NotchModule.music.pageTop
            let size = geometry.expandedSize(module: .music, musicExtraHeight: geometry.musicExtrasHeight,
                                             musicSourcesHeight: sources)
            suite.expect(size.height <= geometry.customHeight && geometry.customHeight == CGFloat(height),
                         "a custom island at \(height) pt keeps its height with the list: \(size.height)")
        }
    }
}
