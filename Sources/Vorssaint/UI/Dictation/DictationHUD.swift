// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

@MainActor
final class DictationHUD {
    private static let bottomMargin: CGFloat = 28
    private static let fadeDuration: TimeInterval = 0.18

    private let model = DictationHUDModel()
    private var panel: OverlayPanel?
    private var hosting: NSHostingView<DictationHUDView>?
    private var screen: NSScreen?
    private var isVisible = false
    private var fadeGeneration = 0

    func show(_ phase: DictationPhase) {
        let strings = FeatureStrings.dictationControl(L10n.shared.language)
        guard let content = DictationHUDContent.make(for: phase, strings: strings) else { hide(); return }
        if case .recording = phase, model.content?.indicator != .level { model.levels.reset() }
        model.content = content
        let panel = ensurePanel()
        layout(panel)
        if case .failed = phase {
            NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                                 userInfo: [.announcement: content.title,
                                            .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
        guard !isVisible else { return }
        isVisible = true
        fadeGeneration += 1
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = Self.fadeDuration; panel.animator().alphaValue = 1 }
    }

    func showInputLevel(_ level: Float) {
        guard isVisible, model.content?.indicator == .level else { return }
        model.levels.append(level)
    }

    func hide() {
        guard isVisible, let panel else { return }
        isVisible = false; screen = nil; fadeGeneration += 1
        let gen = fadeGeneration
        NSAnimationContext.runAnimationGroup({ $0.duration = Self.fadeDuration; panel.animator().alphaValue = 0 }) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.fadeGeneration == gen else { return }
                panel.orderOut(nil); self.model.content = nil; self.model.levels.reset()
            }
        }
    }

    private func ensurePanel() -> OverlayPanel {
        if let panel { return panel }
        let panel = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false; panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let hosting = NSHostingView(rootView: DictationHUDView(model: model))
        hosting.sizingOptions = []
        panel.contentView = hosting
        self.panel = panel; self.hosting = hosting
        return panel
    }

    private func layout(_ panel: OverlayPanel) {
        guard let hosting else { return }
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        if screen == nil || !isVisible {
            screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
                ?? NSScreen.main ?? NSScreen.screens.first
        }
        guard let frame = screen?.visibleFrame else { return }
        panel.setFrame(CGRect(origin: CGPoint(x: (frame.midX - size.width / 2).rounded(),
                                              y: (frame.minY + Self.bottomMargin).rounded()),
                              size: size), display: true)
    }
}

@MainActor
private final class DictationHUDModel: ObservableObject {
    @Published var content: DictationHUDContent?
    @Published var levels = DictationLevelHistory()
}

private struct DictationHUDView: View {
    @ObservedObject var model: DictationHUDModel

    var body: some View {
        if let content = model.content {
            HStack(spacing: 10) {
                Image(systemName: content.symbolName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(content.tone == .recording ? .red : (content.tone == .failure ? .orange : .white))
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(content.title)
                        .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if let detail = content.detail {
                        Text(detail).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.68)).lineLimit(1)
                    }
                }
                .frame(maxWidth: 320, alignment: .leading)
                switch content.indicator {
                case .level:
                    HStack(alignment: .center, spacing: 2) {
                        ForEach(Array(model.levels.bars.enumerated()), id: \.offset) { _, level in
                            Capsule().fill(.white.opacity(0.85)).frame(width: 3, height: 3 + CGFloat(level) * 17)
                        }
                    }
                    .frame(height: 20).animation(.linear(duration: 0.08), value: model.levels.bars)
                    .accessibilityHidden(true)
                case .progress:
                    ProgressView().controlSize(.small).colorScheme(.dark).frame(width: 18, height: 18)
                case .none:
                    EmptyView()
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 9).frame(minHeight: 44)
            .background(
                Capsule(style: .continuous).fill(Color(white: 0.09).opacity(0.95))
                    .overlay(Capsule(style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
            )
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
    }
}
