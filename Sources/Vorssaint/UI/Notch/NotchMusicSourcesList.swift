// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The one other sound source below the idle page, under a header.
struct NotchMusicSourcesList: View {
    let source: NotchSoundSource
    @ObservedObject private var service = NotchSoundSourcesService.shared
    @ObservedObject private var l10n = L10n.shared

    private var text: SafariTabAudioStrings { SafariTabAudioStrings.localized(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: NotchSoundSourcesSupport.headerSpacing) {
            Text(text.alsoPlaying)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(height: NotchSoundSourcesSupport.headerHeight)
                .accessibilityAddTraits(.isHeader)
            NotchSoundSourceRow(source: source, text: text, service: service,
                                height: NotchSoundSourcesSupport.rowHeight, iconSize: 24)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: NotchSoundSourcesSupport.idleListHeight, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text.alsoPlaying)
    }
}

/// Every sound source in place of the player, one row each: the player's
/// own first, the first few in view and the rest a scroll away.
struct NotchMusicAllSourcesList<Main: View>: View {
    let sources: [NotchSoundSource]
    /// The list's own height.
    let height: CGFloat
    /// The player's own row, when there is one.
    @ViewBuilder let main: () -> Main
    @ObservedObject private var service = NotchSoundSourcesService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var text: SafariTabAudioStrings { SafariTabAudioStrings.localized(l10n.language) }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: NotchSoundSourcesSupport.listRowSpacing) {
                main()
                ForEach(sources) { source in
                    NotchSoundSourceRow(source: source, text: text, service: service,
                                        height: NotchSoundSourcesSupport.listRowHeight,
                                        iconSize: NotchSoundSourcesSupport.listRowHeight)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: sources.map(\.id))
        }
        .scrollIndicators(.automatic)
        .notchScrollEdgeFade()
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: max(0, height), alignment: .top)
        .clipped()
        .accessibilityElement(children: .contain)
    }
}

private struct NotchSoundSourceRow: View {
    let source: NotchSoundSource
    let text: SafariTabAudioStrings
    let service: NotchSoundSourcesService
    let height: CGFloat
    let iconSize: CGFloat

    private var isTab: Bool {
        if case .safariTab = source.kind { return true }
        return false
    }

    private var muteTitle: String {
        isTab ? (source.isMuted ? text.unmuteTab : text.muteTab) : (source.isMuted ? text.unmute : text.mute)
    }

    private var playTitle: String { source.isPlaying ? text.pause : text.play }

    private var rowLabel: String {
        source.subtitle.isEmpty || source.subtitle == source.title ? source.title : "\(source.title), \(source.subtitle)"
    }

    var body: some View {
        HStack(spacing: 6) {
            Button { service.activate(source) } label: {
                HStack(spacing: 10) {
                    icon
                    VStack(alignment: .leading, spacing: 1) {
                        Text(source.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        if !source.subtitle.isEmpty, source.subtitle != source.title {
                            Text(source.subtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // A source that stopped stays a while, dimmed.
                .opacity(source.isPlaying ? 1 : 0.6)
                .padding(.horizontal, 4)
                .frame(height: height)
                .contentShape(Rectangle())
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 8, lifts: false))
            .help(rowLabel)
            .accessibilityLabel(rowLabel)
            if source.canPlayPause {
                NotchIconButton(symbol: source.isPlaying ? "pause.fill" : "play.fill", title: playTitle) {
                    service.togglePlayPause(source)
                }
                .accessibilityLabel(playTitle)
            }
            if source.canMute {
                NotchIconButton(symbol: source.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                title: muteTitle, selected: source.isMuted) {
                    service.toggleMute(source)
                }
                .accessibilityLabel(muteTitle)
            }
            if isTab {
                NotchIconButton(symbol: "arrow.up.forward.app", title: text.goToTab) { service.reveal(source) }
                    .accessibilityLabel(text.goToTab)
            }
        }
        .frame(height: height)
        .contextMenu {
            if source.canPlayPause { Button(playTitle) { service.togglePlayPause(source) } }
            if source.canMute { Button(muteTitle) { service.toggleMute(source) } }
            if isTab { Button(text.goToTab) { service.reveal(source) } }
        }
    }

    @ViewBuilder private var icon: some View {
        if let pid = source.iconPID, pid > 0 {
            Image(nsImage: ResponsibleProcess.icon(for: pid, pointSize: iconSize))
                .resizable()
                .interpolation(.high)
                .frame(width: iconSize, height: iconSize)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "speaker.wave.2")
                .font(.system(size: iconSize >= 40 ? 16 : 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: iconSize, height: iconSize)
                .accessibilityHidden(true)
        }
    }
}
