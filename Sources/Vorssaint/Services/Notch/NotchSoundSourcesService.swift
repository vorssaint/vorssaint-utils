// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import os

/// The other sound sources the music page lists under its player. It reads
/// what the player, the Safari tab list and the mixer already publish and
/// starts none of them; with the option off it holds nothing and runs nothing.
@MainActor
final class NotchSoundSourcesService: ObservableObject {
    static let shared = NotchSoundSourcesService()
    private static let safariToken = "notchMusic"

    @Published private(set) var sources: [NotchSoundSource] = []
    /// The player's app, for the buttons of the player's own row.
    @Published private(set) var mainSource: NotchSoundSource?
    /// The player is one of the rows above, a Safari tab, and has no row of its own.
    @Published private(set) var mainIsListed = false
    @Published private(set) var pinnedTab: NotchPinnedTab?
    /// Song covers for tab rows, by tab id.
    @Published private(set) var covers: [String: NSImage] = [:]
    private var tabCovers: [String: NotchTabCover<NSImage>] = [:]

    private var observers: Set<AnyCancellable> = []
    private var pageVisible = false
    private var ticker: Timer?
    private var recomputeQueued = false
    /// Now Playing clients resolved to the app they belong to.
    private var owners: [Int32: (bundle: String, owner: Int32)] = [:]

    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint", category: "NotchSources")

    private init() {}

    /// The music page appeared or went away, or the option changed.
    func setPageVisible(_ visible: Bool) {
        guard NotchSoundSourcesSupport.isEnabled() else { stop(); return }
        startObserving()
        let wasVisible = pageVisible
        pageVisible = visible
        if wasVisible != visible {
            SafariTabAudioService.shared.setViewVisible(visible, token: Self.safariToken)
        }
        recompute()
    }

    // MARK: - Actions

    /// A Now Playing source becomes the player's; a tab is shown in Safari;
    /// an app comes to the front.
    func activate(_ source: NotchSoundSource) {
        switch source.kind {
        case let .nowPlaying(pid, _):
            guard let selection = NotchMusicService.shared.sources.first(where: { $0.pid == pid })?.selection else { return }
            NotchMusicService.shared.selectSource(selection)
        case let .safariTab(id):
            SafariTabAudioService.shared.reveal(id)
        case let .audioOnly(pid):
            NSRunningApplication(processIdentifier: pid)?.activate()
        }
    }

    /// Brings the player forward: where it is Safari, on the tab it shows.
    /// Reads the tab list itself, so it works with the sources not listed.
    func openPlayer(_ playback: NotchPlayback) {
        if let id = shownTabID(playback) {
            SafariTabAudioService.shared.reveal(id)
        } else {
            RadialNowPlayingApplication.open(playback.track)
        }
    }

    /// Previous or next for the pinned tab's row. Checked again against the
    /// player as it is now, so a skip never reaches another tab.
    func skip(_ command: NotchMusicService.Command, tab id: String) {
        let music = NotchMusicService.shared
        guard let playback = music.playback,
              NotchSoundSourcesSupport.canSkip(tab: id, pinned: pinnedTab, shown: shownTabID(playback),
                                               performable: music.canPerform(command)) else { return }
        music.send(command, context: playback.commandContext)
    }

    private func shownTabID(_ playback: NotchPlayback) -> String? {
        let safari = SafariTabAudioService.shared
        let bundle = playback.track.appBundleIdentifier
        var owner: [Int32: Int32] = [:]
        if let pid = playback.track.appPID {
            owner[pid] = owners[pid]?.owner
                ?? RadialNowPlayingApplication.playerApplication(bundleIdentifier: bundle, pid: pid)?.processIdentifier
        }
        return NotchSoundSourcesSupport.shownTabID(
            title: playback.track.title, bundleIdentifier: bundle, pid: playback.track.appPID, owners: owner,
            safariPID: safari.safariPID,
            splitSafari: UserDefaults.standard.bool(forKey: DefaultsKey.mixerSplitSafariTabs), tabs: safari.tabs)
    }

    func togglePlayPause(_ source: NotchSoundSource) {
        guard source.canPlayPause, case let .safariTab(id) = source.kind else { return }
        SafariTabAudioService.shared.togglePlayPause(id)
    }

    func toggleMute(_ source: NotchSoundSource) {
        guard source.canMute else { return }
        switch source.kind {
        case let .safariTab(id):
            SafariTabAudioService.shared.toggleMute(id)
        case let .audioOnly(pid):
            let mixer = AppVolumeMixer.shared
            guard let app = mixer.apps.first(where: { $0.ownerPid == pid && !Self.isOtherAudio($0) }) else { return }
            mixer.toggleMute(app)
        case .nowPlaying:
            break
        }
    }

    func reveal(_ source: NotchSoundSource) {
        guard case let .safariTab(id) = source.kind else { return }
        SafariTabAudioService.shared.reveal(id)
    }

    // MARK: - Updates

    private func startObserving() {
        guard observers.isEmpty else { return }
        let music = NotchMusicService.shared
        let safari = SafariTabAudioService.shared
        music.$playback.sink { [weak self] _ in self?.scheduleRecompute() }.store(in: &observers)
        music.$sources.sink { [weak self] _ in self?.scheduleRecompute() }.store(in: &observers)
        music.$artwork.sink { [weak self] _ in self?.scheduleRecompute() }.store(in: &observers)
        music.$selectedSourcePID.sink { [weak self] _ in self?.scheduleRecompute() }.store(in: &observers)
        safari.$tabs.sink { [weak self] _ in self?.scheduleRecompute() }.store(in: &observers)
        safari.$safariPID.sink { [weak self] _ in self?.scheduleRecompute() }.store(in: &observers)
        safari.$javaScriptAvailable.sink { [weak self] _ in self?.scheduleRecompute() }.store(in: &observers)
        AppVolumeMixer.shared.$apps.sink { [weak self] _ in self?.scheduleRecompute() }.store(in: &observers)
    }

    private func stop() {
        observers.removeAll()
        ticker?.invalidate(); ticker = nil
        if pageVisible {
            pageVisible = false
            SafariTabAudioService.shared.setViewVisible(false, token: Self.safariToken)
        }
        owners.removeAll()
        if !sources.isEmpty { sources = [] }
        if mainSource != nil { mainSource = nil }
        if mainIsListed { mainIsListed = false }
        if pinnedTab != nil { pinnedTab = nil }
        tabCovers = [:]
        if !covers.isEmpty { covers = [:] }
        NotchService.shared.setMusicSourceRows(0)
    }

    /// Published values change after their sinks run, and often several at
    /// once: read them all on the next turn of the main queue.
    private func scheduleRecompute() {
        guard !recomputeQueued else { return }
        recomputeQueued = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.recomputeQueued = false
                self.recompute()
            }
        }
    }

    private func recompute() {
        guard !observers.isEmpty else { return }
        let music = NotchMusicService.shared
        let safari = SafariTabAudioService.shared
        let playback = music.playback
        let mainPID = playback?.track.appPID ?? music.selectedSourcePID
        let ownerMap = resolveOwners(music.sources)
        let safariPID = safari.safariPID
        let mixerRuns = AppFeature.mixer.isAvailable && AppVolumeMixer.isSupported
        let audioOnly: [NotchAudioOnlyApp]? = mixerRuns ? AppVolumeMixer.shared.apps.compactMap { app in
            guard !Self.isOtherAudio(app), app.ownerPid > 0 else { return nil }
            return NotchAudioOnlyApp(pid: app.ownerPid, name: app.name, isPlaying: app.isPlaying, isMuted: app.volume <= 0.001)
        } : nil
        let splitSafari = UserDefaults.standard.bool(forKey: DefaultsKey.mixerSplitSafariTabs)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let main = NotchSoundSourcesSupport.mainSource(
            mainPID: mainPID, mainBundleIdentifier: playback?.track.appBundleIdentifier, owners: ownerMap,
            splitSafari: splitSafari, safariPID: safariPID, audioOnly: audioOnly, ownPID: ownPID)
        if main != mainSource { mainSource = main }
        let next = NotchSoundSourcesSupport.merge(
            mainPID: mainPID, mainBundleIdentifier: playback?.track.appBundleIdentifier,
            nowPlaying: music.sources, owners: ownerMap,
            safariTabs: safari.tabs,
            splitSafari: splitSafari,
            safariPID: safariPID, javaScriptAvailable: safari.javaScriptAvailable,
            audioOnly: audioOnly, ownPID: ownPID,
            previous: sources, now: Date())
        let listed = NotchSoundSourcesSupport.mainIsListed(
            hasPlayback: playback != nil, mainPID: mainPID,
            mainBundleIdentifier: playback?.track.appBundleIdentifier, owners: ownerMap,
            safariTabs: safari.tabs, splitSafari: splitSafari, safariPID: safariPID)
        let changed = !Self.sameListing(next, sources) || listed != mainIsListed
        if next != sources { sources = next }
        if listed != mainIsListed { mainIsListed = listed }
        let shown = listed ? playback.flatMap(shownTabID) : nil
        let pinned = listed ? NotchSoundSourcesSupport.pinnedTab(
            previous: pinnedTab, shown: shown, tabs: safari.tabs,
            lacksPrevious: music.lacksTrackSkipping(.previous), lacksNext: music.lacksTrackSkipping(.next)) : nil
        if pinned != pinnedTab { pinnedTab = pinned }
        let nextCovers = NotchSoundSourcesSupport.tabCovers(
            previous: tabCovers, tabs: safari.tabs,
            titled: listed ? NotchSoundSourcesSupport.titleTabID(playback?.track.title, tabs: safari.tabs) : nil,
            data: playback?.track.artworkData, image: music.artwork)
        if nextCovers != tabCovers {
            tabCovers = nextCovers
            covers = nextCovers.mapValues(\.image)
        }
        NotchService.shared.setMusicSourceRows(
            NotchSoundSourcesSupport.otherSources(rows: next.count, mainIsListed: listed))
        if changed { logSources(next, mainBundle: playback?.track.appBundleIdentifier) }
        updateTicker()
    }

    /// Whether two lists show the same rows, titles and times aside.
    private static func sameListing(_ a: [NotchSoundSource], _ b: [NotchSoundSource]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { $0.id == $1.id && $0.isPlaying == $1.isPlaying && $0.isMuted == $1.isMuted }
    }

    private func logSources(_ rows: [NotchSoundSource], mainBundle: String?) {
        let usesList = NotchService.shared.musicUsesList
        log.info("Sources main \(mainBundle ?? "-", privacy: .public) listed \(self.mainIsListed, privacy: .public) list \(usesList, privacy: .public) rows \(rows.count, privacy: .public)")
        for row in rows {
            let kind: String
            switch row.kind {
            case .nowPlaying: kind = "nowPlaying"
            case .safariTab: kind = "safariTab"
            case .audioOnly: kind = "audioOnly"
            }
            log.info("Source \(kind, privacy: .public) \(row.id, privacy: .public) playing \(row.isPlaying, privacy: .public) muted \(row.isMuted, privacy: .public) \(row.title, privacy: .private)")
        }
    }

    /// Ticks only while the page shows a list, so a stopped source leaves on time.
    private func updateTicker() {
        let wanted = pageVisible && !sources.isEmpty
        if wanted, ticker == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.recompute() }
            }
            timer.tolerance = 0.25
            RunLoop.main.add(timer, forMode: .common)
            ticker = timer
        } else if !wanted, let timer = ticker {
            timer.invalidate()
            ticker = nil
        }
    }

    /// A browser's player can be a web content process: the row shows, and
    /// is grouped with, the app it belongs to.
    private func resolveOwners(_ clients: [NotchPlaybackSource]) -> [Int32: Int32] {
        var resolved: [Int32: (bundle: String, owner: Int32)] = [:]
        for client in clients {
            if let known = owners[client.pid], known.bundle == client.bundleIdentifier {
                resolved[client.pid] = known
            } else {
                let app = RadialNowPlayingApplication.playerApplication(bundleIdentifier: client.bundleIdentifier, pid: client.pid)
                resolved[client.pid] = (client.bundleIdentifier, app?.processIdentifier ?? client.pid)
            }
        }
        owners = resolved
        return resolved.mapValues(\.owner)
    }

    private static func isOtherAudio(_ app: MixerApp) -> Bool {
        app.id == MixerRoutingSupport.otherAudioPersistenceID
            || app.persistenceID == MixerRoutingSupport.otherAudioPersistenceID
    }
}
