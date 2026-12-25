// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The existing mixer controls in a transient panel on the pointer's display.
final class RadialVolumeMixerPanel: NSObject, NSWindowDelegate {
    static let shared = RadialVolumeMixerPanel()

    private var panel: MixerPanel?
    private var outsideClickMonitor: Any?

    private override init() {}

    func show() {
        dismiss()

        let frame = RadialMenuGeometry.mixerPanelFrame(near: NSEvent.mouseLocation,
                                                      in: NSScreen.pointerVisibleFrame)

        let content = ScrollView {
            MixerSection(collapsible: false)
                .padding(14)
        }
        .frame(width: frame.width, height: frame.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))

        let panel = MixerPanel(contentRect: frame,
                               styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        panel.title = L10n.shared.s.mixerSection
        panel.contentViewController = NSHostingController(rootView: content)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.delegate = self
        self.panel = panel
        panel.orderFrontRegardless()
        panel.makeKey()

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self, weak panel] event in
            guard let self, let panel, self.panel === panel,
                  event.windowNumber != panel.windowNumber else { return }
            self.dismiss()
        }
    }

    func dismiss() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        let panel = self.panel
        self.panel = nil
        panel?.delegate = nil
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let panel, notification.object as? NSWindow === panel else { return }
        dismiss()
    }

    private final class MixerPanel: OverlayPanel {
        override var canBecomeKey: Bool { true }

        override func cancelOperation(_ sender: Any?) {
            RadialVolumeMixerPanel.shared.dismiss()
        }
    }
}
