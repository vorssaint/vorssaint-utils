// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

final class AwayModePanelModel: ObservableObject {
    @Published var remaining = 0
}

/// The small floating card shown when the Touch ID prompt was dismissed during
/// an Away mode countdown: the seconds left and a button to try again. It
/// exists only while an episode needs it.
final class AwayModePanel {
    private let model = AwayModePanelModel()
    private var panel: NSPanel?

    func show(remaining: Int, onRetry: @escaping () -> Void) {
        model.remaining = remaining
        guard panel == nil else { return }
        let host = NSHostingView(rootView: AwayModePanelView(model: model, onRetry: onRetry))
        let size = host.fittingSize
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let frame = NSRect(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 24,
                           width: size.width, height: size.height)
        let panel = OverlayPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = host
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct AwayModePanelView: View {
    @ObservedObject var model: AwayModePanelModel
    let onRetry: () -> Void
    @ObservedObject private var l10n = L10n.shared

    private var strings: AwayModeStrings { FeatureStrings.awayMode(l10n.language) }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "eye.trianglebadge.exclamationmark")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(strings.title)
                    .font(.system(size: 12, weight: .semibold))
                Text(String(format: strings.panelCountdownFormat, model.remaining))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Button(strings.panelButton, action: onRetry)
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .fixedSize()
    }
}
