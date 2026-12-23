// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// One sound source the music page lists: a Now Playing app besides its
/// player, a Safari tab or an app that only plays sound. Ids stay the same
/// while the source lasts, so rows keep their place.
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

/// The one tab row that carries the player's previous and next buttons.
struct NotchPinnedTab: Equatable {
    let id: String
    /// The system player shows this tab now, so a skip reaches it.
    var isShown: Bool
    /// What the player lacked when it last showed this tab.
    var lacksPrevious: Bool
    var lacksNext: Bool
}

/// The cover the player sent while it showed a tab's song.
struct NotchTabCover<Image>: Equatable {
    let title: String
    let data: Data
    let image: Image

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.title == rhs.title && lhs.data == rhs.data }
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
/// lists them all instead, in rows of one height: the player's own row
/// first, unless the player is Safari and its tabs are the rows.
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

    /// Whether the player is already among the listed rows: it is Safari and
    /// Safari's tabs are listed, so it takes no row of its own.
    static func mainIsListed(hasPlayback: Bool, mainPID: Int32?, mainBundleIdentifier: String? = nil,
                             owners: [Int32: Int32] = [:], safariTabs: [SafariAudioTab], splitSafari: Bool,
                             safariPID: Int32?) -> Bool {
        guard hasPlayback, splitSafari, !safariTabs.isEmpty else { return false }
        return mainBundleIdentifier == SafariTabAudioSupport.bundleIdentifier
            || mainPID.map { isSafari(pid: $0, bundle: nil, owners: owners, safariPID: safariPID) } == true
    }

    /// The listed rows that are not the player's own source.
    static func otherSources(rows count: Int, mainIsListed: Bool) -> Int {
        max(0, count - (mainIsListed ? 1 : 0))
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
    static func merge(mainPID: Int32?, mainBundleIdentifier: String? = nil,
                      nowPlaying: [NotchPlaybackSource], owners: [Int32: Int32] = [:],
                      safariTabs: [SafariAudioTab], splitSafari: Bool, safariPID: Int32?,
                      javaScriptAvailable: Bool, audioOnly: [NotchAudioOnlyApp]?,
                      ownPID: Int32, previous: [NotchSoundSource], now: Date) -> [NotchSoundSource] {
        func owner(_ pid: Int32) -> Int32 { owners[pid] ?? pid }
        func isSafari(pid: Int32, bundle: String?) -> Bool {
            Self.isSafari(pid: pid, bundle: bundle, owners: owners, safariPID: safariPID)
        }
        let previousByID = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let showsTabs = splitSafari && !safariTabs.isEmpty
        let clientOwners = Set(nowPlaying.map { owner($0.pid) } + nowPlaying.map(\.pid))
        let mainOwner = mainPID.map(owner)

        func allowed(_ kind: NotchSoundSource.Kind) -> Bool {
            switch kind {
            case let .nowPlaying(pid, bundle):
                return pid != mainPID && !(showsTabs && isSafari(pid: pid, bundle: bundle))
            case .safariTab:
                // Every tab, the one the player shows too: macOS can move
                // between tabs on its own, and rows must not move with it.
                return showsTabs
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
        // to the rules above: it never comes back as the main source. A Safari
        // tab does not, as a closed one would leave a row with dead buttons.
        let freshIDs = Set(fresh.map(\.id))
        let kept = previous.filter { source in
            if case .safariTab = source.kind { return false }
            return !freshIDs.contains(source.id) && allowed(source.kind)
        }.map { source -> NotchSoundSource in
            var source = source
            source.isPlaying = false
            return source
        }

        // The Safari tab service decides how long a tab stays listed, so a tab
        // it still reports is exempt from the retention below.
        let freshSafariIDs = Set(fresh.filter { if case .safariTab = $0.kind { return true } else { return false } }.map(\.id))
        // Rows already shown keep their order, so a click never lands on a
        // row that moved; new rows follow.
        let order = Dictionary(previous.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        return (fresh + kept)
            .filter { $0.isPlaying || freshSafariIDs.contains($0.id) || now.timeIntervalSince($0.lastPlayingAt) < retention }
            .sorted { lhs, rhs in
                let left = order[lhs.id], right = order[rhs.id]
                if let left, let right { return left < right }
                if left != nil { return true }
                if right != nil { return false }
                if lhs.isPlaying != rhs.isPlaying { return lhs.isPlaying }
                if lhs.lastPlayingAt != rhs.lastPlayingAt { return lhs.lastPlayingAt > rhs.lastPlayingAt }
                return lhs.id < rhs.id
            }
    }

    /// The player's app as the mixer hears it, for the controls of its row
    /// where the player takes no command. Its time stays fixed, so an
    /// unchanged source is not published again.
    static func mainSource(mainPID: Int32?, mainBundleIdentifier: String? = nil, owners: [Int32: Int32] = [:],
                           splitSafari: Bool, safariPID: Int32?, audioOnly: [NotchAudioOnlyApp]?,
                           ownPID: Int32) -> NotchSoundSource? {
        guard let mainPID else { return nil }
        // Split Safari is muted tab by tab, never as a whole.
        if splitSafari, isSafari(pid: mainPID, bundle: mainBundleIdentifier, owners: owners, safariPID: safariPID) {
            return nil
        }
        let mainOwner = owners[mainPID] ?? mainPID
        guard let app = audioOnly?.first(where: {
            $0.pid > 0 && $0.pid != ownPID && ($0.pid == mainPID || $0.pid == mainOwner)
        }) else { return nil }
        return NotchSoundSource(id: "audio-\(app.pid)", kind: .audioOnly(ownerPID: app.pid), title: app.name,
                                subtitle: "", iconPID: app.pid, isPlaying: app.isPlaying,
                                canPlayPause: false, canMute: true, isMuted: app.isMuted,
                                lastPlayingAt: .distantPast)
    }

    /// Whether the player's row swaps its transport for buttons that work: the
    /// player takes no direct command and automation offers no way either.
    /// Access still to ask for or refused keeps the transport's own prompts.
    static func replacesTransport(canSendCommandsDirectly: Bool, access: NotchMusicAutomation.Access?) -> Bool {
        !canSendCommandsDirectly && (access == nil || access == .unavailable)
    }

    /// The listed tab the system player shows now, or nil when the player is
    /// another app, Safari is not split or no tab matches.
    static func shownTabID(title: String?, bundleIdentifier: String?, pid: Int32?, owners: [Int32: Int32] = [:],
                           safariPID: Int32?, splitSafari: Bool, tabs: [SafariAudioTab]) -> String? {
        guard mainIsListed(hasPlayback: true, mainPID: pid, mainBundleIdentifier: bundleIdentifier, owners: owners,
                           safariTabs: tabs, splitSafari: splitSafari, safariPID: safariPID) else { return nil }
        return mainTabID(mainTitle: title, tabs: tabs)
    }

    /// The tab the player shows, by its title, or else the only one playing.
    static func mainTabID(mainTitle: String?, tabs: [SafariAudioTab]) -> String? {
        if let id = titleTabID(mainTitle, tabs: tabs) { return id }
        let playing = tabs.filter(isPlaying)
        return playing.count == 1 ? playing[0].id : nil
    }

    static func titleTabID(_ mainTitle: String?, tabs: [SafariAudioTab]) -> String? {
        let title = normalized(mainTitle)
        guard !title.isEmpty else { return nil }
        if let tab = tabs.first(where: { normalized($0.mediaTitle) == title })
            ?? tabs.first(where: { normalized($0.title) == title }) { return tab.id }
        // Without page scripts a tab is titled "Song - Site" while the player has "Song".
        guard title.count >= 3 else { return nil }
        return tabs.first(where: { normalized($0.title).hasPrefix(title) })?.id
    }

    /// The row that carries previous and next. It stays while it plays, so it
    /// does not move as the player goes from one tab to another; a paused or
    /// closed one gives way to the tab the player shows.
    static func pinnedTab(previous: NotchPinnedTab?, shown: String?, tabs: [SafariAudioTab],
                          lacksPrevious: Bool, lacksNext: Bool) -> NotchPinnedTab? {
        let kept = previous.flatMap { pinned in tabs.first { $0.id == pinned.id } }
        let listedShown = shown.flatMap { id in tabs.first { $0.id == id } }
        let next = kept.flatMap { isPlaying($0) ? $0 : nil } ?? listedShown ?? kept
        guard let id = next?.id else { return nil }
        if id == shown {
            return NotchPinnedTab(id: id, isShown: true, lacksPrevious: lacksPrevious, lacksNext: lacksNext)
        }
        // Only the kept tab can be pinned without being shown.
        return NotchPinnedTab(id: id, isShown: false, lacksPrevious: previous?.lacksPrevious ?? false,
                              lacksNext: previous?.lacksNext ?? false)
    }

    /// A skip is offered only while it would reach the pinned tab itself.
    static func canSkip(tab id: String, pinned: NotchPinnedTab?, shown: String?, performable: Bool) -> Bool {
        performable && pinned?.id == id && shown == id
    }

    /// The covers to keep: one goes when its tab leaves or changes title, and
    /// the tab the player shows by title takes the player's.
    static func tabCovers<Image>(previous: [String: NotchTabCover<Image>], tabs: [SafariAudioTab],
                                 titled: String?, data: Data?, image: Image?) -> [String: NotchTabCover<Image>] {
        let titles = Dictionary(tabs.map { ($0.id, title(of: $0)) }, uniquingKeysWith: { first, _ in first })
        var covers = previous.filter { titles[$0.key] == $0.value.title }
        // The player can name the next song while it still sends the last
        // cover: one another tab already has is not taken.
        if let titled, let title = titles[titled], let data, let image,
           !previous.contains(where: { $0.key != titled && $0.value.data == data }) {
            covers[titled] = NotchTabCover(title: title, data: data, image: image)
        }
        return covers
    }

    private static func isSafari(pid: Int32, bundle: String?, owners: [Int32: Int32], safariPID: Int32?) -> Bool {
        bundle == SafariTabAudioSupport.bundleIdentifier
            || (safariPID != nil && (owners[pid] ?? pid) == safariPID)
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
