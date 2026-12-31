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
                                height: NotchSoundSourcesSupport.rowHeight, iconSize: 24,
                                cover: source.tabID.flatMap { service.covers[$0] })
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: NotchSoundSourcesSupport.idleListHeight, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text.alsoPlaying)
    }
}

/// Every sound source in place of the player, one row each: the first few
/// in view and the rest a scroll away.
struct NotchMusicAllSourcesList<Main: View>: View {
    let sources: [NotchSoundSource]
    /// The list's own height.
    let height: CGFloat
    /// The player's own row, first, when it is not one of the sources.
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
                                        iconSize: NotchSoundSourcesSupport.listRowHeight,
                                        cover: source.tabID.flatMap { service.covers[$0] },
                                        pinned: service.pinnedTab?.id == source.tabID ? service.pinnedTab : nil)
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

/// A source's own buttons, at the end of its row. They stand in the row's
/// stack, so its spacing holds between them.
struct NotchSoundSourceControls: View {
    let source: NotchSoundSource
    let text: SafariTabAudioStrings
    let service: NotchSoundSourcesService
    /// Only the mute button, beside a transport that has the rest.
    var muteOnly = false
    /// Set on the row that carries the player's previous and next. Its row
    /// opens the tab, so it has no button for that.
    var pinned: NotchPinnedTab? = nil
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        if let pinned, !pinned.lacksPrevious {
            NotchPinnedSkipButton(pinned: pinned, command: .previous, symbol: "backward.fill",
                                  title: FeatureStrings.radialMenu(l10n.language).mediaPrevious, service: service)
        }
        if source.canPlayPause, !muteOnly {
            NotchIconButton(symbol: source.isPlaying ? "pause.fill" : "play.fill", title: source.playTitle(text)) {
                service.togglePlayPause(source)
            }
            .accessibilityLabel(source.playTitle(text))
        }
        if let pinned, !pinned.lacksNext {
            NotchPinnedSkipButton(pinned: pinned, command: .next, symbol: "forward.fill",
                                  title: FeatureStrings.radialMenu(l10n.language).mediaNext, service: service)
        }
        if source.canMute {
            NotchIconButton(symbol: source.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                            title: source.muteTitle(text), selected: source.isMuted) {
                service.toggleMute(source)
            }
            .accessibilityLabel(source.muteTitle(text))
        }
        if source.isTab, !muteOnly, pinned == nil {
            NotchIconButton(symbol: "arrow.up.forward.app", title: text.goToTab) { service.reveal(source) }
                .accessibilityLabel(text.goToTab)
        }
    }
}

/// Previous or next beside the pinned tab. It stays in place, disabled, while
/// the player shows another tab, so nothing moves under the pointer.
private struct NotchPinnedSkipButton: View {
    let pinned: NotchPinnedTab
    let command: NotchMusicService.Command
    let symbol: String
    let title: String
    let service: NotchSoundSourcesService
    @ObservedObject private var music = NotchMusicService.shared

    var body: some View {
        NotchIconButton(symbol: symbol, title: title) { service.skip(command, tab: pinned.id) }
            .disabled(!NotchSoundSourcesSupport.canSkip(tab: pinned.id, pinned: pinned,
                                                        shown: pinned.isShown ? pinned.id : nil,
                                                        performable: music.canPerform(command)))
    }
}

extension NotchSoundSource {
    var tabID: String? {
        if case let .safariTab(id) = kind { return id }
        return nil
    }

    var isTab: Bool { tabID != nil }

    fileprivate func muteTitle(_ text: SafariTabAudioStrings) -> String {
        isTab ? (isMuted ? text.unmuteTab : text.muteTab) : (isMuted ? text.unmute : text.mute)
    }

    fileprivate func playTitle(_ text: SafariTabAudioStrings) -> String { isPlaying ? text.pause : text.play }
}

private struct NotchSoundSourceRow: View {
    let source: NotchSoundSource
    let text: SafariTabAudioStrings
    let service: NotchSoundSourcesService
    let height: CGFloat
    let iconSize: CGFloat
    var cover: NSImage? = nil
    var pinned: NotchPinnedTab? = nil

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
            NotchSoundSourceControls(source: source, text: text, service: service, pinned: pinned)
        }
        .frame(height: height)
        .contextMenu {
            if source.canPlayPause { Button(source.playTitle(text)) { service.togglePlayPause(source) } }
            if source.canMute { Button(source.muteTitle(text)) { service.toggleMute(source) } }
            if source.isTab { Button(text.goToTab) { service.reveal(source) } }
        }
    }

    @ViewBuilder private var icon: some View {
        if let cover {
            NotchArtwork(image: cover, size: iconSize)
        } else if let pid = source.iconPID, pid > 0 {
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
