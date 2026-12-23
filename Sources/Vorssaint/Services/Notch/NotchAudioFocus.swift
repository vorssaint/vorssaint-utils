// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Tracks active Now Playing media clients and decides which background players
/// to pause when another media source starts playing, and which player to
/// resume once playback stays idle past `resumeGracePeriod`.
///
/// Only clients with a reported track (`hasTrack`) are considered, so system
/// sounds, alerts, and notifications never interrupt media playback.
struct NotchAudioFocusTracker {
    /// How long all media clients must remain stopped before resuming the
    /// player that focus paused, avoiding churn during seeks or track gaps.
    static let resumeGracePeriod: TimeInterval = 1.0

    enum Action: Equatable {
        case pause(NotchPlaybackSource.Selection)
        case resume(NotchPlaybackSource.Selection)
    }

    struct Update: Equatable {
        let actions: [Action]
        let focused: NotchPlaybackSource.Selection?
        let scheduleResumeAfter: TimeInterval?

        init(
            actions: [Action],
            focused: NotchPlaybackSource.Selection? = nil,
            scheduleResumeAfter: TimeInterval?
        ) {
            self.actions = actions
            self.focused = focused
            self.scheduleResumeAfter = scheduleResumeAfter
        }
    }

    private struct PausedEntry: Equatable {
        let selection: NotchPlaybackSource.Selection
        let isMusicApp: Bool
    }

    private var initialized = false
    private var lastPlaying = Set<NotchPlaybackSource.Selection>()
    private var lastTrackKeys: [NotchPlaybackSource.Selection: String] = [:]
    private var currentFocus: NotchPlaybackSource.Selection?
    private var pausedByFocus: [PausedEntry] = []
    private var awaitingResumeEcho: NotchPlaybackSource.Selection?

    mutating func reset() {
        initialized = false
        lastPlaying.removeAll()
        lastTrackKeys.removeAll()
        currentFocus = nil
        pausedByFocus.removeAll()
        awaitingResumeEcho = nil
    }

    mutating func update(
        sources: [NotchPlaybackSource],
        enabled: Bool,
        resumeWhenStopped: Bool,
        ignoringMuted: Set<NotchPlaybackSource.Selection> = [],
        frontmostPID: Int32? = nil
    ) -> Update {
        guard enabled else {
            reset()
            return Update(actions: [], scheduleResumeAfter: nil)
        }

        let active = sources.filter { $0.pid > 0 && $0.hasTrack }
        let activeSelections = Set(active.map(\.selection))
        let playingSources = active.filter(\.isPlaying)
        let playingSelections = Set(playingSources.map(\.selection))

        if !initialized {
            initialized = true
            lastPlaying = playingSelections
            lastTrackKeys = Dictionary(uniqueKeysWithValues: active.compactMap { source in
                source.trackKey.map { (source.selection, $0) }
            })
            currentFocus = playingSources.last(where: \.isMusicApp)?.selection ?? playingSources.last?.selection
            return Update(actions: [], scheduleResumeAfter: nil)
        }

        pausedByFocus.removeAll { !activeSelections.contains($0.selection) }
        lastTrackKeys = lastTrackKeys.filter { activeSelections.contains($0.key) }
        if let current = currentFocus, !activeSelections.contains(current) {
            currentFocus = nil
        }

        var newlyPlaying = playingSources.filter { !lastPlaying.contains($0.selection) }
        // A muted unpausable app stays isPlaying == true; if the user brings it
        // forward and picks a new track, treat that as taking focus back while
        // ignoring background playlist auto-advance.
        if let frontmostPID {
            for source in playingSources where source.pid == frontmostPID && ignoringMuted.contains(source.selection) {
                guard let trackKey = source.trackKey,
                      let previousKey = lastTrackKeys[source.selection],
                      previousKey != trackKey,
                      !newlyPlaying.contains(where: { $0.selection == source.selection }) else { continue }
                newlyPlaying.append(source)
            }
        }
        if let echo = awaitingResumeEcho, playingSelections.contains(echo) {
            newlyPlaying.removeAll { $0.selection == echo }
            awaitingResumeEcho = nil
            currentFocus = echo
        }

        defer {
            lastPlaying = playingSelections
            for source in active {
                if let trackKey = source.trackKey {
                    lastTrackKeys[source.selection] = trackKey
                }
            }
        }

        if !newlyPlaying.isEmpty {
            awaitingResumeEcho = nil
            // If multiple players start on the same snapshot, prefer a music app;
            // otherwise keep deterministic PID order (sources arrive sorted by pid).
            let winner = newlyPlaying.last(where: \.isMusicApp) ?? newlyPlaying.last!
            let previousFocus = currentFocus
            currentFocus = winner.selection
            pausedByFocus.removeAll { $0.selection == winner.selection }

            // Order paused entries so the player that actually held focus most
            // recently sits at the end of the stack (never buried behind an
            // already-muted player with a higher PID).
            let toPause = playingSources.filter { $0.selection != winner.selection }
            let ordered = toPause.filter { $0.selection != previousFocus }
                + toPause.filter { $0.selection == previousFocus }
            for source in ordered {
                pausedByFocus.removeAll { $0.selection == source.selection }
                pausedByFocus.append(PausedEntry(selection: source.selection, isMusicApp: source.isMusicApp))
            }
            return Update(
                actions: toPause.map { .pause($0.selection) },
                focused: winner.selection,
                scheduleResumeAfter: nil
            )
        }

        pausedByFocus.removeAll { playingSelections.contains($0.selection) && !ignoringMuted.contains($0.selection) }
        if let current = currentFocus, !playingSelections.contains(current) {
            currentFocus = nil
        }

        if playingSources.filter({ !ignoringMuted.contains($0.selection) }).isEmpty,
           resumeWhenStopped, !pausedByFocus.isEmpty {
            return Update(actions: [], scheduleResumeAfter: Self.resumeGracePeriod)
        }
        return Update(actions: [], scheduleResumeAfter: nil)
    }

    /// Called after `resumeGracePeriod` elapses with no active unmuted playback.
    /// Resumes or unmutes at most one player: the most recently active one.
    mutating func resumeIfIdle(
        sources: [NotchPlaybackSource],
        enabled: Bool,
        resumeWhenStopped: Bool,
        ignoringMuted: Set<NotchPlaybackSource.Selection> = []
    ) -> Action? {
        guard enabled, resumeWhenStopped else {
            reset()
            return nil
        }

        let active = sources.filter { $0.pid > 0 && $0.hasTrack }
        guard !active.contains(where: { $0.isPlaying && !ignoringMuted.contains($0.selection) }) else {
            return nil
        }

        let activeSelections = Set(active.map(\.selection))
        pausedByFocus.removeAll { !activeSelections.contains($0.selection) }

        guard let target = pausedByFocus.popLast() else {
            return nil
        }
        currentFocus = target.selection
        awaitingResumeEcho = target.selection
        return .resume(target.selection)
    }
}
