// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct NotchQueueView: View {
    let playback: NotchPlayback
    @ObservedObject private var service = NotchMusicService.shared
    @ObservedObject private var l10n = L10n.shared
    private var text: NotchMusicExtrasStrings { FeatureStrings.notchMusicExtras(l10n.language) }

    @ObservedObject private var spotify = NotchSpotifyService.shared

    /// Spotify shares its queue only through the account sign-in.
    private var unavailableMessage: String {
        playback.track.appBundleIdentifier == NotchSpotifySupport.bundleIdentifier && spotify.connection != .connected
            ? "Connect Spotify in Settings → Dynamic Island → Music to see the queue."
            : text.queueUnavailable
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(text.queue).font(.callout.weight(.semibold))
                Spacer()
                if service.queueLoading || service.queueActionPending { ProgressView().controlSize(.mini) }
                Button { service.refreshQueue() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).disabled(service.queueLoading || service.queueActionPending)
                    .help(text.refresh).accessibilityLabel(text.refresh)
            }
            if service.queueActionFailed {
                Text(text.actionFailed).font(.caption).foregroundStyle(.orange)
            }
            if let queue = service.upcoming, !service.upcomingRows.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(service.upcomingRows) { item in
                            HStack(spacing: 10) {
                                NotchArtwork(image: service.upcomingArtwork[item.id], size: 34)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title).font(.callout.weight(.medium)).lineLimit(1)
                                    if !item.artist.isEmpty { Text(item.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                if queue.canPlay {
                                    Button { service.playQueued(item) } label: {
                                        Image(systemName: "play.fill").font(.system(size: 11))
                                            .frame(width: 28, height: 28).contentShape(Circle())
                                    }
                                    .buttonStyle(NotchButtonStyle(cornerRadius: 14))
                                    .disabled(service.queueActionPending || service.upcomingIsHeld)
                                    .help(text.playNow).accessibilityLabel("\(text.playNow): \(item.title)")
                                }
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if queue.canPlay, !service.queueActionPending, !service.upcomingIsHeld {
                                    service.playQueued(item)
                                }
                            }
                        }
                    }
                }
                .notchScrollEdgeFade()
            } else if !service.queueLoading {
                NotchEmptyView(symbol: "list.bullet", message: service.upcoming == nil ? unavailableMessage : text.queueEmpty) {
                    NotchPillButton(title: text.openPlayer, prominent: true) { RadialNowPlayingApplication.open(playback.track) }
                }
            }
        }
        // The title sits as far below the player as the first verse would.
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
