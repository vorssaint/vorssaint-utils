// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// The other sound sources the music page lists under its player. It reads
/// what the player, the Safari tab list and the mixer already publish and
/// starts none of them; with the option off it holds nothing and runs nothing.
@MainActor
final class NotchSoundSourcesService: ObservableObject {
    static let shared = NotchSoundSourcesService()
    private static let safariToken = "notchMusic"

    @Published private(set) var sources: [NotchSoundSource] = []

    private var observers: Set<AnyCancellable> = []
    private var pageVisible = false
    private var ticker: Timer?
    private var recomputeQueued = false
    /// Now Playing clients resolved to the app they belong to.
    private var owners: [Int32: (bundle: String, owner: Int32)] = [:]
    /// Safari's own Now Playing client, which a tab's row brings forward.
    private var safariSelection: NotchPlaybackSource.Selection?
    private var safariIsMain = false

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

    /// A Now Playing source becomes the player's; a tab brings Safari's
    /// player forward, or shows the tab; an app comes to the front.
    func activate(_ source: NotchSoundSource) {
        switch source.kind {
        case let .nowPlaying(pid, _):
            guard let selection = NotchMusicService.shared.sources.first(where: { $0.pid == pid })?.selection else { return }
            NotchMusicService.shared.selectSource(selection)
        case let .safariTab(id):
            if let safariSelection, !safariIsMain {
                NotchMusicService.shared.selectSource(safariSelection)
            } else {
                SafariTabAudioService.shared.reveal(id)
            }
        case let .audioOnly(pid):
            NSRunningApplication(processIdentifier: pid)?.activate()
        }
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
        safariSelection = nil
        safariIsMain = false
        if !sources.isEmpty { sources = [] }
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
        safariSelection = music.sources.first(where: {
            $0.bundleIdentifier == SafariTabAudioSupport.bundleIdentifier
                || (safariPID != nil && ownerMap[$0.pid] == safariPID)
        })?.selection
        safariIsMain = safariSelection != nil && safariSelection?.pid == mainPID
        let mixerRuns = AppFeature.mixer.isAvailable && AppVolumeMixer.isSupported
        let audioOnly: [NotchAudioOnlyApp]? = mixerRuns ? AppVolumeMixer.shared.apps.compactMap { app in
            guard !Self.isOtherAudio(app), app.ownerPid > 0 else { return nil }
            return NotchAudioOnlyApp(pid: app.ownerPid, name: app.name, isPlaying: app.isPlaying, isMuted: app.volume <= 0.001)
        } : nil
        let next = NotchSoundSourcesSupport.merge(
            mainPID: mainPID, mainTitle: playback?.track.title,
            mainBundleIdentifier: playback?.track.appBundleIdentifier,
            nowPlaying: music.sources, owners: ownerMap,
            safariTabs: safari.tabs,
            splitSafari: UserDefaults.standard.bool(forKey: DefaultsKey.mixerSplitSafariTabs),
            safariPID: safariPID, javaScriptAvailable: safari.javaScriptAvailable,
            audioOnly: audioOnly, ownPID: ProcessInfo.processInfo.processIdentifier,
            previous: sources, now: Date())
        if next != sources { sources = next }
        NotchService.shared.setMusicSourceRows(next.count)
        updateTicker()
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
