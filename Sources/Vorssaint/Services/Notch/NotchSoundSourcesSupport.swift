// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// One sound source the music page lists besides its player: another Now
/// Playing app, a Safari tab or an app that only plays sound. Ids stay the
/// same while the source lasts, so rows keep their place.
struct NotchSoundSource: Identifiable, Equatable {
    enum Kind: Equatable {
        case nowPlaying(pid: Int32, bundleIdentifier: String?)
        case safariTab(id: String)
        case audioOnly(ownerPID: Int32)
    }

    let id: String
    let kind: Kind
    var title: String
    var subtitle: String
    var iconPID: Int32?
    var isPlaying: Bool
    var canPlayPause: Bool
    var canMute: Bool
    var isMuted: Bool
    var lastPlayingAt: Date
}

/// An app the mixer hears that is not a Now Playing client.
struct NotchAudioOnlyApp: Equatable, Sendable {
    let pid: Int32
    let name: String
    let isPlaying: Bool
    let isMuted: Bool
}

/// Pure decisions for the music page's sound sources: no process,
/// Accessibility or audio calls here, so all of it can be tested.
///
/// With one source the page keeps its big player. With two or more it
/// lists them all instead, the player's own source first, in rows of one
/// height.
enum NotchSoundSourcesSupport {
    /// How long a source that stopped stays listed.
    static let retention: TimeInterval = 10

    // The idle page lists its one other source below itself, under a header.
    static let headerHeight: CGFloat = 16
    static let headerSpacing: CGFloat = 4
    static let rowHeight: CGFloat = 36

    // The list that takes the player's place.
    /// A row is as tall as its cover or icon.
    static let listRowHeight: CGFloat = 40
    static let listRowSpacing: CGFloat = 2
    /// Rows shown before the list scrolls.
    static let listMaxVisibleRows = 4
    /// The toggles' own row above the list, where no camera's row holds them.
    static let listTopRowHeight: CGFloat = 28

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: DefaultsKey.notchMusicShowAllSources) as? Bool ?? true
    }

    /// Every source the page knows: the player's own, then the others.
    static func sourceCount(hasMainPlayer: Bool, otherSources: Int) -> Int {
        (hasMainPlayer ? 1 : 0) + max(0, otherSources)
    }

    /// Two sources or more are listed in place of the player.
    static func usesList(hasMainPlayer: Bool, otherSources: Int, showAllSources: Bool) -> Bool {
        showAllSources && sourceCount(hasMainPlayer: hasMainPlayer, otherSources: otherSources) >= 2
    }

    /// The rows that show without scrolling.
    static func listHeight(rows count: Int) -> CGFloat {
        let rows = min(max(0, count), listMaxVisibleRows)
        guard rows > 0 else { return 0 }
        return CGFloat(rows) * listRowHeight + CGFloat(rows - 1) * listRowSpacing
    }

    /// What sits above the list and its gap: the camera's row `band` high,
    /// or the toggles' own row where there is none.
    static func listTopRoom(band: CGFloat) -> CGFloat {
        band > 0 ? band + NotchLayout.spacing : listTopRowHeight + NotchLayout.rowSpacing
    }

    /// The whole page in list mode: the room above, the rows in view and
    /// the room the player keeps below.
    static func listPageHeight(rows count: Int, band: CGFloat) -> CGFloat {
        listTopRoom(band: band) + listHeight(rows: count) + NotchLayout.musicBottomRoom
    }

    /// The header and the one row below the idle page.
    static var idleListHeight: CGFloat { headerHeight + headerSpacing + rowHeight }

    /// What that row adds to the idle page: the list and the gap above it.
    static var idlePageHeight: CGFloat { idleListHeight + NotchLayout.rowSpacing }

    /// The row's share of an idle page `height` tall whose player rests at
    /// `resting`: all it asks for where the island grew for it, and nothing
    /// where a custom size holds it short.
    static func idleShare(height: CGFloat, resting: CGFloat) -> CGFloat {
        height - resting >= idlePageHeight ? idlePageHeight : 0
    }

    /// Every other source playing now, or that stopped less than
    /// `retention` ago. `owners` maps a Now Playing client, such as a
    /// browser's web content process, to the app it belongs to. A nil
    /// `audioOnly` means the mixer is not running, and no such row is listed.
    static func merge(mainPID: Int32?, mainTitle: String?, mainBundleIdentifier: String? = nil,
                      nowPlaying: [NotchPlaybackSource], owners: [Int32: Int32] = [:],
                      safariTabs: [SafariAudioTab], splitSafari: Bool, safariPID: Int32?,
                      javaScriptAvailable: Bool, audioOnly: [NotchAudioOnlyApp]?,
                      ownPID: Int32, previous: [NotchSoundSource], now: Date) -> [NotchSoundSource] {
        let safariBundle = SafariTabAudioSupport.bundleIdentifier
        func owner(_ pid: Int32) -> Int32 { owners[pid] ?? pid }
        func isSafari(pid: Int32, bundle: String?) -> Bool {
            bundle == safariBundle || (safariPID != nil && owner(pid) == safariPID)
        }
        let previousByID = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let showsTabs = splitSafari && !safariTabs.isEmpty
        let mainIsSafari = mainPID.map { isSafari(pid: $0, bundle: mainBundleIdentifier) } ?? false

        // The tab the player already shows.
        var mainTabID: String?
        if showsTabs, mainIsSafari {
            let title = mainTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !title.isEmpty {
                mainTabID = safariTabs.first(where: { normalized($0.mediaTitle) == normalized(title) })?.id
                    ?? safariTabs.first(where: { normalized($0.title) == normalized(title) })?.id
            }
            if mainTabID == nil {
                let playing = safariTabs.filter(isPlaying)
                if playing.count == 1 { mainTabID = playing[0].id }
            }
        }

        let clientOwners = Set(nowPlaying.map { owner($0.pid) } + nowPlaying.map(\.pid))
        let mainOwner = mainPID.map(owner)

        func allowed(_ kind: NotchSoundSource.Kind) -> Bool {
            switch kind {
            case let .nowPlaying(pid, bundle):
                return pid != mainPID && !(showsTabs && isSafari(pid: pid, bundle: bundle))
            case let .safariTab(id):
                return showsTabs && id != mainTabID
            case let .audioOnly(pid):
                return audioOnly != nil && pid != ownPID && pid != mainPID && pid != mainOwner
                    && !clientOwners.contains(pid) && !(showsTabs && pid == safariPID)
            }
        }

        func lastPlaying(_ id: String, playing: Bool, fallback: Date = .distantPast) -> Date {
            if playing { return now }
            return max(previousByID[id]?.lastPlayingAt ?? .distantPast, fallback)
        }

        var fresh: [NotchSoundSource] = []
        for client in nowPlaying {
            let kind = NotchSoundSource.Kind.nowPlaying(pid: client.pid, bundleIdentifier: client.bundleIdentifier)
            guard allowed(kind) else { continue }
            let id = "now-playing-\(client.pid)"
            fresh.append(NotchSoundSource(id: id, kind: kind, title: name(of: client), subtitle: "",
                                          iconPID: owner(client.pid), isPlaying: client.isPlaying,
                                          canPlayPause: false, canMute: false, isMuted: false,
                                          lastPlayingAt: lastPlaying(id, playing: client.isPlaying)))
        }
        for tab in safariTabs {
            let kind = NotchSoundSource.Kind.safariTab(id: tab.id)
            guard allowed(kind) else { continue }
            let id = "safari-\(tab.id)"
            let playing = isPlaying(tab)
            fresh.append(NotchSoundSource(id: id, kind: kind, title: title(of: tab), subtitle: "Safari",
                                          iconPID: safariPID, isPlaying: playing,
                                          canPlayPause: javaScriptAvailable, canMute: true, isMuted: tab.isMuted,
                                          lastPlayingAt: lastPlaying(id, playing: playing, fallback: tab.lastAudibleAt)))
        }
        for app in audioOnly ?? [] {
            let kind = NotchSoundSource.Kind.audioOnly(ownerPID: app.pid)
            guard app.pid > 0, allowed(kind) else { continue }
            let id = "audio-\(app.pid)"
            let name = app.name.trimmingCharacters(in: .whitespacesAndNewlines)
            fresh.append(NotchSoundSource(id: id, kind: kind, title: name.isEmpty ? "\(app.pid)" : name, subtitle: "",
                                          iconPID: app.pid, isPlaying: app.isPlaying,
                                          canPlayPause: false, canMute: true, isMuted: app.isMuted,
                                          lastPlayingAt: lastPlaying(id, playing: app.isPlaying)))
        }

        // A source that stopped reporting stays for its moment, still subject
        // to the rules above: it never comes back as the main source.
        let freshIDs = Set(fresh.map(\.id))
        let kept = previous.filter { !freshIDs.contains($0.id) && allowed($0.kind) }.map { source -> NotchSoundSource in
            var source = source
            source.isPlaying = false
            return source
        }

        let order = Dictionary(previous.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        return (fresh + kept)
            .filter { $0.isPlaying || now.timeIntervalSince($0.lastPlayingAt) < retention }
            .sorted { lhs, rhs in
                if lhs.isPlaying != rhs.isPlaying { return lhs.isPlaying }
                if lhs.lastPlayingAt != rhs.lastPlayingAt { return lhs.lastPlayingAt > rhs.lastPlayingAt }
                let left = order[lhs.id] ?? Int.max, right = order[rhs.id] ?? Int.max
                if left != right { return left < right }
                return lhs.id < rhs.id
            }
    }

    static func isPlaying(_ tab: SafariAudioTab) -> Bool {
        tab.isPaused.map { !$0 } ?? tab.isAudible
    }

    private static func title(of tab: SafariAudioTab) -> String {
        for candidate in [tab.mediaTitle, tab.title] {
            if let value = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty { return value }
        }
        return SafariTabAudioStrings.tabFallbackName(pid: tab.webContentPID)
    }

    private static func name(of client: NotchPlaybackSource) -> String {
        if let name = client.displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        return client.bundleIdentifier.split(separator: ".").last.map(String.init) ?? client.bundleIdentifier
    }

    private static func normalized(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
