// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import QuickLookUI

final class ClipboardQuickLookItem: NSObject, QLPreviewItem {
    let url: URL
    let title: String?

    init(url: URL, title: String?) {
        self.url = url
        self.title = title
    }

    var previewItemURL: URL? { url }
    var previewItemTitle: String? { title }
}

/// The system Quick Look panel, showing the image chosen in the history
/// window. The panel is ordered in without taking the keys, so the arrow
/// keys keep walking the history beneath it.
final class ClipboardQuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private var item: ClipboardQuickLookItem?
    /// The shared panel's own level, put back when the history lets go of it.
    private var restoredLevel: NSWindow.Level?

    private var visiblePanel: QLPreviewPanel? {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(),
              panel.isVisible, panel.dataSource === self
        else { return nil }
        return panel
    }

    /// Read from the panel itself: its own close button and Esc close it
    /// without telling anyone.
    var isOpen: Bool { visiblePanel != nil }

    func owns(_ window: NSWindow?) -> Bool {
        guard let window, let panel = visiblePanel else { return false }
        return window === panel
    }

    func show(_ item: ClipboardQuickLookItem, above parent: NSWindow) {
        if let panel = visiblePanel {
            guard item.url != self.item?.url else { return }
            self.item = item
            panel.reloadData()
            return
        }
        guard let panel = QLPreviewPanel.shared() else { return }
        self.item = item
        if restoredLevel == nil { restoredLevel = panel.level }
        panel.dataSource = self
        panel.delegate = self
        // The history floats over other apps without activating this one.
        // A panel that hides on deactivation, or sits at its usual level,
        // would never come into view above it.
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: parent.level.rawValue + 1)
        panel.reloadData()
        panel.orderFrontRegardless()
    }

    func close() {
        item = nil
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(),
              panel.dataSource === self
        else { return }
        panel.orderOut(nil)
        panel.dataSource = nil
        panel.delegate = nil
        if let restoredLevel {
            panel.level = restoredLevel
            self.restoredLevel = nil
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        item == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        item
    }
}
