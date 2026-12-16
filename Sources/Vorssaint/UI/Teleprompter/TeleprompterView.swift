// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The teleprompter panel: the page, a small row of controls, and the
/// countdown or a notice over them when there is one.
struct TeleprompterView: View {
    @ObservedObject private var service = TeleprompterService.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.teleprompterPlacement) private var placement = TeleprompterPlacement.notch.rawValue
    @AppStorage(DefaultsKey.teleprompterOpacity) private var opacity = TeleprompterSupport.defaultOpacity
    @AppStorage(DefaultsKey.teleprompterTextSize) private var textSize = TeleprompterSupport.defaultTextSize
    @AppStorage(DefaultsKey.teleprompterSpeed) private var speed = TeleprompterSupport.defaultSpeed
    @AppStorage(DefaultsKey.teleprompterMirror) private var mirror = false

    private var strings: TeleprompterStrings { FeatureStrings.teleprompter(l10n.language) }
    private var underCamera: Bool { TeleprompterPlacement.sanitized(placement) == .notch }

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: underCamera ? 0 : 16, bottomLeadingRadius: 16,
                                           bottomTrailingRadius: 16, topTrailingRadius: underCamera ? 0 : 16,
                                           style: .continuous)
        VStack(spacing: 4) {
            ZStack {
                if service.pages.isEmpty {
                    Text(strings.emptyScript)
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                } else {
                    TeleprompterTextView(
                        page: service.pages[service.pageIndex], words: service.words,
                        trackedWord: service.activeMode == .tracking ? service.trackedWord : nil,
                        textSize: TeleprompterSupport.clamped(textSize, to: TeleprompterSupport.textSizeRange,
                                                              fallback: TeleprompterSupport.defaultTextSize),
                        speed: speed, rewind: service.rewind,
                        moving: service.isPlaying && (service.activeMode == .classic
                                                      || (service.activeMode == .voice && service.isSpeaking)))
                    .scaleEffect(x: mirror ? -1 : 1, y: 1)
                }
                if let countdown = service.countdown {
                    Text("\(countdown)")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black.opacity(0.55))
                        .accessibilityLabel(strings.countdownLabel)
                        .accessibilityValue("\(countdown)")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let notice = service.notice {
                Text(notice)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
            }
            controls
        }
        .padding(.top, underCamera ? 4 : 10)
        .padding(.bottom, 6)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(.black.opacity(TeleprompterSupport.clamped(
            opacity, to: TeleprompterSupport.opacityRange, fallback: TeleprompterSupport.defaultOpacity))))
        .clipShape(shape)
        .environment(\.colorScheme, .dark)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            button(strings.restart, "backward.end.fill") { service.restart() }
            if service.pages.count > 1 {
                button(strings.previousPage, "chevron.left") { service.previousPage() }
                    .disabled(service.pageIndex == 0)
            }
            let playing = service.isPlaying || service.countdown != nil
            button(playing ? l10n.s.actionPause : l10n.s.actionPlay, playing ? "pause.fill" : "play.fill") {
                service.togglePlay()
            }
            .disabled(service.pages.isEmpty)
            if service.pages.count > 1 {
                button(strings.nextPage, "chevron.right") { service.nextPage() }
                    .disabled(service.pageIndex >= service.pages.count - 1)
                Text("\(service.pageIndex + 1)/\(service.pages.count)")
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.6))
            }
            if service.isPlaying, service.activeMode.needsMicrophone {
                Image(systemName: service.isSpeaking ? "waveform" : "mic")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(service.isSpeaking ? Color.green : Color.white.opacity(0.5))
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            button(l10n.s.menuClose, "xmark") { service.hide() }
        }
        .padding(.horizontal, 6)
        .frame(height: 18)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.85))
        .help(title)
        .accessibilityLabel(title)
    }
}

/// The page in an AppKit text view, which can say exactly where a word
/// sits and scrolls smoothly under a timer. The reader can always scroll
/// it by hand; the steady modes carry on from wherever it was left.
private struct TeleprompterTextView: NSViewRepresentable {
    let page: String
    let words: [TeleprompterWord]
    /// The next word to read while following speech, nil otherwise.
    let trackedWord: Int?
    let textSize: Double
    let speed: Double
    let rewind: Int
    let moving: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.verticalScrollElasticity = .none
        let textView = scrollView.documentView as? NSTextView ?? NSTextView()
        textView.isEditable = false
        textView.isSelectable = false
        textView.drawsBackground = false
        textView.textContainer?.lineFragmentPadding = 0
        context.coordinator.scrollView = scrollView
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.pointsPerSecond = TeleprompterSupport.pointsPerSecond(speed: speed, textSize: textSize)
        coordinator.onEnd = { TeleprompterService.shared.reachedEnd() }
        let content = Coordinator.Content(page: page, textSize: textSize, trackedWord: trackedWord)
        if content != coordinator.content {
            coordinator.content = content
            coordinator.render(page: page, words: words, textSize: textSize, trackedWord: trackedWord)
        }
        coordinator.fitInset()
        if rewind != coordinator.rewind {
            coordinator.rewind = rewind
            coordinator.scroll(to: 0, animated: false)
        }
        if let trackedWord { coordinator.reveal(word: trackedWord, in: words) }
        coordinator.setMoving(moving)
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.setMoving(false)
    }

    final class Coordinator {
        struct Content: Equatable {
            let page: String
            let textSize: Double
            let trackedWord: Int?
        }

        weak var scrollView: NSScrollView?
        weak var textView: NSTextView?
        var content: Content?
        var rewind = -1
        var pointsPerSecond = 0.0
        var onEnd: (() -> Void)?
        private var timer: Timer?
        private var lastTick: TimeInterval?
        private var revealed: Int?

        func render(page: String, words: [TeleprompterWord], textSize: Double, trackedWord: Int?) {
            guard let textView else { return }
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineHeightMultiple = TeleprompterSupport.lineSpacing
            let text = NSMutableAttributedString(string: page, attributes: [
                .font: NSFont.systemFont(ofSize: textSize, weight: .semibold),
                .foregroundColor: NSColor.white,
                .paragraphStyle: paragraph,
            ])
            // Read words fade back and the next one stands out.
            if let trackedWord {
                for word in words.prefix(trackedWord) {
                    text.addAttribute(.foregroundColor, value: NSColor.white.withAlphaComponent(0.35), range: word.range)
                }
                if words.indices.contains(trackedWord) {
                    text.addAttribute(.foregroundColor, value: NSColor.systemYellow, range: words[trackedWord].range)
                }
            }
            textView.textStorage?.setAttributedString(text)
            fitInset()
        }

        /// Room above the first line and below the last lets every line
        /// pass the reading position. Follows the panel's height.
        func fitInset() {
            guard let textView, let scrollView else { return }
            let visible = scrollView.contentView.bounds.height
            let inset = NSSize(width: 0, height: (max(0, visible) * (1 - TeleprompterSupport.readingLine) / 2).rounded())
            if textView.textContainerInset != inset { textView.textContainerInset = inset }
        }

        func reveal(word index: Int, in words: [TeleprompterWord]) {
            guard index != revealed, let textView, let layout = textView.layoutManager,
                  let container = textView.textContainer, let scrollView else { return }
            revealed = index
            guard words.indices.contains(index) else { return }
            let glyphs = layout.glyphRange(forCharacterRange: words[index].range, actualCharacterRange: nil)
            let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
            let top = rect.minY + textView.textContainerOrigin.y
            scroll(to: TeleprompterSupport.scrollOffset(revealing: top, visibleHeight: scrollView.contentView.bounds.height),
                   animated: true)
        }

        func scroll(to offset: Double, animated: Bool) {
            guard let scrollView, let textView else { return }
            if !animated { revealed = nil }
            let maximum = max(0, textView.frame.height - scrollView.contentView.bounds.height)
            let point = NSPoint(x: 0, y: min(max(0, offset), maximum))
            if animated {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.35
                    scrollView.contentView.animator().setBoundsOrigin(point)
                }
            } else {
                scrollView.contentView.setBoundsOrigin(point)
            }
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }

        /// The timer lives only while the text moves on its own.
        func setMoving(_ moving: Bool) {
            guard moving != (timer != nil) else { return }
            timer?.invalidate()
            timer = nil
            lastTick = nil
            guard moving else { return }
            if atEnd { scroll(to: 0, animated: false) }
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        private var atEnd: Bool {
            guard let scrollView, let textView else { return false }
            return scrollView.contentView.bounds.minY >= textView.frame.height - scrollView.contentView.bounds.height - 0.5
        }

        private func tick() {
            let now = ProcessInfo.processInfo.systemUptime
            defer { lastTick = now }
            guard let lastTick, let scrollView else { return }
            // A stall (sleep, a dragged window) must not jump the page.
            let elapsed = min(now - lastTick, 0.1)
            if atEnd {
                setMoving(false)
                onEnd?()
                return
            }
            scroll(to: scrollView.contentView.bounds.minY + pointsPerSecond * elapsed, animated: false)
        }
    }
}
