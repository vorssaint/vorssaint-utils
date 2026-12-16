// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The mark left where autoscroll started. It takes no clicks and never
/// becomes key, so the app underneath keeps everything it had.
final class MiddleClickAutoscrollPanel {
    private static let size: CGFloat = 30
    private var panel: NSPanel?

    /// `point` is in the window server's coordinates, origin top-left.
    func show(at point: CGPoint) {
        guard let primary = NSScreen.screens.first else { return }
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.setFrameOrigin(NSPoint(x: (point.x - Self.size / 2).rounded(),
                                     y: (primary.frame.maxY - point.y - Self.size / 2).rounded()))
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    private func makePanel() -> NSPanel {
        let panel = OverlayPanel(contentRect: NSRect(x: 0, y: 0, width: Self.size, height: Self.size),
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [
            .canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications,
            .transient, .ignoresCycle,
        ]
        panel.contentView = NSHostingView(rootView: MiddleClickAutoscrollAnchor(size: Self.size))
        return panel
    }
}

private struct MiddleClickAutoscrollAnchor: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: AppFeature.middleClickAutoscroll.symbolName)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: size - 2, height: size - 2)
            .background(.regularMaterial, in: Circle())
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.35), lineWidth: 1))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
