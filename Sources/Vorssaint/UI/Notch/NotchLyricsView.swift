// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct NotchLyricsView: View {
    let playback: NotchPlayback
    @ObservedObject private var service = NotchLyricsService.shared
    @ObservedObject private var translationService = NotchLyricsTranslationService.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchLyricsOnline) private var online = false
    @AppStorage(DefaultsKey.notchLyricsPinned) private var pinned = false
    @AppStorage(DefaultsKey.notchLyricsLinesAbove) private var linesAbove = 0
    @AppStorage(DefaultsKey.notchLyricsLinesBelow) private var linesBelow = 0
    @AppStorage(DefaultsKey.notchLyricsSwipeUpAction) private var swipeUpAction = NotchCompactLyricsSwipeAction.unpin.rawValue
    @AppStorage(DefaultsKey.notchLyricsTranslate) private var translate = false
    @AppStorage(DefaultsKey.notchLyricsTranslateLanguage) private var translateLanguage = NotchLyricsTranslationLanguage.system
    @State private var showingPinOptions = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var text: NotchMusicExtrasStrings { FeatureStrings.notchMusicExtras(l10n.language) }

    // The verses sit on the island itself, as a player's own lyrics do, and
    // a song without them says so like the island's other empty pages.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let lyrics = service.lyrics {
                if lyrics.instrumental {
                    NotchEmptyView(symbol: "music.note", message: text.instrumental) {
                        NotchPillButton(title: text.importLyrics, action: service.importLyrics)
                    }
                } else if !lyrics.lines.isEmpty, playback.hasPosition {
                    synced(lyrics)
                    if translate, translationService.state == .downloadNeeded {
                        downloadPackRow
                    }
                    // Importing is a one-off; it shares the timing row as an
                    // icon instead of a row of its own under the verses.
                    HStack(spacing: 10) {
                        importButton
                        pinButton
                        if NotchLyricsTranslationLanguage.isPlatformSupported {
                            translateButton
                        }
                        pinOptionsButton
                        Text(text.offset).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        // Hit the whole timing row height, not just the thin symbol.
                        Button { service.adjustOffset(by: -0.25) } label: {
                            Image(systemName: "minus")
                                .frame(width: 24, height: 18)
                                .contentShape(Rectangle())
                        }
                            .help(text.earlier).accessibilityLabel(text.earlier)
                        Button { service.resetOffset() } label: {
                            Text(service.offset, format: .number.sign(strategy: .always()).precision(.fractionLength(2)))
                                .monospacedDigit().frame(minWidth: 44)
                        }.help(text.reset).accessibilityLabel(text.reset)
                        Button { service.adjustOffset(by: 0.25) } label: {
                            Image(systemName: "plus")
                                .frame(width: 24, height: 18)
                                .contentShape(Rectangle())
                        }
                            .help(text.later).accessibilityLabel(text.later)
                    }
                    .font(.caption).buttonStyle(.borderless)
                } else {
                    if !playback.hasPosition { Text(text.noPosition).font(.caption).foregroundStyle(.secondary) }
                    ScrollView {
                        plainLyricsBody(lyrics)
                    }
                    .notchScrollEdgeFade()
                    if translate, translationService.state == .downloadNeeded {
                        downloadPackRow
                    }
                    HStack(spacing: 10) {
                        Button { service.importLyrics() } label: { Label(text.importLyrics, systemImage: "doc.badge.plus") }
                        if NotchLyricsTranslationLanguage.isPlatformSupported {
                            translateButton
                        }
                        if pinned || NotchLyricsTranslationLanguage.isPlatformSupported {
                            if pinned { pinButton }
                            pinOptionsButton
                        }
                    }
                        .buttonStyle(.borderless).font(.caption).foregroundStyle(.secondary)
                }
            } else if service.state == .loading {
                // A slow lookup leaves importing within reach while it waits.
                VStack(spacing: 12) {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(text.loading) }
                        .font(.callout).foregroundStyle(.secondary)
                    NotchPillButton(title: text.importLyrics, action: service.importLyrics)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                NotchEmptyView(symbol: service.state == .failed ? "exclamationmark.triangle" : "quote.bubble",
                               message: emptyMessage) {
                    // A short island keeps importing as a glyph beside the
                    // next step rather than cutting either name short.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            nextStep
                            NotchPillButton(title: text.importLyrics, action: service.importLyrics)
                        }
                        HStack(spacing: 8) {
                            nextStep
                            NotchIconButton(symbol: "doc.badge.plus", title: text.importLyrics, action: service.importLyrics)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: online) { update() }
    }

    private func update() { service.update(playback: playback, visible: true) }

    /// An import that read no timed lines fails even with online lookup off,
    /// so the failure stays above the disclosure the next step needs.
    private var emptyMessage: String {
        let reason: String? = service.state == .failed ? text.failed : online ? text.unavailable : nil
        return [reason, online ? nil : text.onlineHint].compactMap { $0 }.joined(separator: "\n")
    }

    @ViewBuilder private var nextStep: some View {
        if online {
            NotchPillButton(title: text.retry, prominent: true, action: service.retry)
        } else {
            NotchPillButton(title: text.online, prominent: true) { online = true }
        }
    }

    private var importButton: some View {
        // A file being added, not the usual download arrow, which reads as saving.
        Button { service.importLyrics() } label: { Image(systemName: "doc.badge.plus") }
            .buttonStyle(.borderless)
            .help(text.importLyrics)
            .accessibilityLabel(text.importLyrics)
    }

    private var pinButton: some View {
        Button {
            pinned.toggle()
            NotchService.shared.syncLyricsPinPreference()
        } label: {
            Image(systemName: pinned ? "pin.fill" : "pin")
                .foregroundStyle(pinned ? .white : .secondary)
                .frame(width: 24, height: 18)
                .background(.white.opacity(pinned ? 0.16 : 0), in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(pinned ? text.unpinLyrics : text.pinLyrics)
        .accessibilityLabel(pinned ? text.unpinLyrics : text.pinLyrics)
        .accessibilityAddTraits(pinned ? .isSelected : [])
    }

    private var translateButton: some View {
        Button {
            translate.toggle()
            translationService.syncWithPreferences(allowDownloadPrompt: translate)
            NotchService.shared.syncLyricsPinPreference()
        } label: {
            Group {
                if translate, translationService.state == .translating {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "translate")
                }
            }
            .foregroundStyle(translate ? .white : .secondary)
            .frame(width: 24, height: 18)
            .background(.white.opacity(translate ? 0.16 : 0), in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(text.translateLyrics)
        .accessibilityLabel(text.translateLyrics)
        .accessibilityAddTraits(translate ? .isSelected : [])
    }

    private var downloadPackRow: some View {
        Button { translationService.requestLanguagePackDownload() } label: {
            Label(text.translateDownloadPack, systemImage: "arrow.down.circle")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var pinOptionsButton: some View {
        Button { showingPinOptions.toggle() } label: {
            Image(systemName: "slider.horizontal.3")
                .foregroundStyle(showingPinOptions ? .white : .secondary)
                .frame(width: 24, height: 18)
                .background(.white.opacity(showingPinOptions ? 0.16 : 0), in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(text.pinLyricsOptions)
        .accessibilityLabel(text.pinLyricsOptions)
        .popover(isPresented: $showingPinOptions, arrowEdge: .bottom) {
            pinOptionsPopover
        }
    }

    private var pinOptionsPopover: some View {
        let range = NotchLyricsSupport.compactContextLineRange
        let currentSwipe = NotchCompactLyricsSwipeAction(rawValue: swipeUpAction) ?? .unpin
        return VStack(alignment: .leading, spacing: 10) {
            Text(text.pinLyricsOptions)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            lineCounterRow(title: text.linesAbove, value: Binding(
                get: { NotchLyricsSupport.clampedCompactLineCount(linesAbove) },
                set: {
                    linesAbove = NotchLyricsSupport.clampedCompactLineCount($0)
                    NotchService.shared.syncLyricsPinPreference()
                }), range: range)
            lineCounterRow(title: text.linesBelow, value: Binding(
                get: { NotchLyricsSupport.clampedCompactLineCount(linesBelow) },
                set: {
                    linesBelow = NotchLyricsSupport.clampedCompactLineCount($0)
                    NotchService.shared.syncLyricsPinPreference()
                }), range: range)
            Divider()
            HStack(spacing: 8) {
                Text(text.swipeUpAction)
                    .font(.caption)
                Spacer(minLength: 8)
                Picker(text.swipeUpAction, selection: Binding(
                    get: { currentSwipe },
                    set: {
                        swipeUpAction = $0.rawValue
                        NotchService.shared.syncLyricsPinPreference()
                    })) {
                    Text(text.swipeUpUnpin).tag(NotchCompactLyricsSwipeAction.unpin)
                    Text(text.swipeUpHideTrack).tag(NotchCompactLyricsSwipeAction.hideTrack)
                }
                .labelsHidden()
                .controlSize(.small)
            }
            if NotchLyricsTranslationLanguage.isPlatformSupported {
                Divider()
                HStack(spacing: 8) {
                    Text(text.translateLanguage)
                        .font(.caption)
                    Spacer(minLength: 8)
                    Picker(text.translateLanguage, selection: Binding(
                        get: { NotchLyricsTranslationLanguage.stored() },
                        set: {
                            translateLanguage = $0
                            if translate {
                                translationService.syncWithPreferences(allowDownloadPrompt: true)
                            }
                            NotchService.shared.syncLyricsPinPreference()
                        })) {
                        Text(text.translateSystemLanguage).tag(NotchLyricsTranslationLanguage.system)
                        ForEach(NotchLyricsTranslationLanguage.choices, id: \.self) { code in
                            Text(NotchLyricsTranslationLanguage.displayName(for: code, in: l10n.language)).tag(code)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .frame(width: 272)
    }

    private func lineCounterRow(title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.caption)
            Spacer(minLength: 8)
            Button { value.wrappedValue = max(range.lowerBound, value.wrappedValue - 1) } label: {
                Image(systemName: "minus")
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(value.wrappedValue <= range.lowerBound)
            Text("\(value.wrappedValue)")
                .font(.caption.monospacedDigit().weight(.semibold))
                .frame(minWidth: 18)
            Button { value.wrappedValue = min(range.upperBound, value.wrappedValue + 1) } label: {
                Image(systemName: "plus")
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(value.wrappedValue >= range.upperBound)
        }
    }

    @ViewBuilder
    private func plainLyricsBody(_ lyrics: NotchLyrics) -> some View {
        let rawText = lyrics.plain.isEmpty ? lyrics.lines.map(\.text).joined(separator: "\n") : lyrics.plain
        if translate, !translationService.translations.isEmpty {
            let plainLines = rawText.components(separatedBy: .newlines)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(plainLines.enumerated()), id: \.offset) { _, line in
                    VStack(alignment: .leading, spacing: 2) {
                        if let translated = translationService.translation(for: line) {
                            Text("(\(translated))")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Text(line.isEmpty ? " " : line)
                            .font(.system(size: 15, weight: .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .textSelection(.enabled)
        } else {
            Text(rawText)
                .font(.system(size: 15, weight: .medium)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func synced(_ lyrics: NotchLyrics) -> some View {
        TimelineView(.explicit(lyrics.changeDates(for: playback, offset: service.offset, from: .now))) { context in
            let active = lyrics.activeIndex(at: playback.position(at: context.date), offset: service.offset)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if active == nil {
                            Text(text.waiting).font(.caption).foregroundStyle(.secondary).id("start")
                        }
                        // Every verse keeps one size, so the lines never
                        // rewrap as the song moves. The sung one lights up.
                        ForEach(Array(lyrics.lines.enumerated()), id: \.element.id) { index, line in
                            VStack(alignment: .leading, spacing: 2) {
                                if translate, let translated = translationService.translation(for: line.text) {
                                    Text("(\(translated))")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.white.opacity(index == active ? 0.68 : 0.25))
                                        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: index == active)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Text(line.text.isEmpty ? "♪" : line.text)
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(.white.opacity(index == active ? 1 : 0.35))
                                    .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: index == active)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .id(index)
                        }
                    }.padding(.vertical, 6)
                }
                .notchScrollEdgeFade(length: 24)
                .onChange(of: active, initial: true) { _, index in
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
                        if let index { proxy.scrollTo(index, anchor: .center) }
                        else { proxy.scrollTo("start", anchor: .top) }
                    }
                }
            }
        }
    }
}
