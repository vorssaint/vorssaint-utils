// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Quartz

/// Feeds the shared Quick Look panel with the Shelf's files. The source is set
/// on the panel directly rather than through the responder chain: the Shelf
/// is a non-activating panel, so the app often has no key window for Quick
/// Look to find a controller in, and the preview would open empty. The files
/// are fixed when Space is pressed, so the preview does not change under the
/// user while the shelf redraws.
final class ShelfQuickLookSource: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = ShelfQuickLookSource()

    private var urls: [URL] = []
    private var pendingRequest: UUID?
    private var pendingCheck: DispatchWorkItem?
    private var pendingResignObserver: NSObjectProtocol?

    var isPreviewing: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    /// Opens the preview on the Shelf's selection, or on everything when
    /// nothing is selected, or closes a preview that is already up. Notes and
    /// links have no file to preview, so they are left out of it.
    func toggle(from window: NSWindow) {
        if isPreviewing {
            QLPreviewPanel.shared().orderOut(nil)
            return
        }
        // A second Space while the files are still being checked calls the
        // preview off, as it would close one that had already opened.
        if pendingRequest != nil {
            cancelPending()
            return
        }
        // Files that are gone already say so through the Shelf's own notice,
        // so only a shelf without files beeps.
        guard ShelfService.shared.hasFilesForActions else {
            NSSound.beep()
            return
        }
        let request = UUID()
        pendingRequest = request
        // Closing the shelf or clicking away while a slow volume answers
        // calls the preview off, so it cannot pop up later over a shelf that
        // was reopened since.
        pendingResignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in self?.cancelPending() }
        pendingCheck = ShelfService.shared.prepareQuickLook(
            isCurrent: { [weak self] in self?.pendingRequest == request }
        ) { [weak self] urls, index in
            guard let self, self.pendingRequest == request else { return }
            self.cancelPending()
            guard !urls.isEmpty else { return }
            self.open(urls, at: index)
        }
    }

    private func cancelPending() {
        pendingCheck?.cancel()
        pendingCheck = nil
        pendingRequest = nil
        if let pendingResignObserver {
            NotificationCenter.default.removeObserver(pendingResignObserver)
        }
        pendingResignObserver = nil
    }

    private func open(_ urls: [URL], at index: Int) {
        self.urls = urls
        // Vorssaint is rarely the active app while its Shelf is up; without
        // activating it, the preview would open behind the app in front and
        // its arrow keys would go to that app.
        NSApp.activate(ignoringOtherApps: true)
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = index
        panel.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        urls.indices.contains(index) ? urls[index] as NSURL : nil
    }

    /// Space closes the preview again from inside it, as in Finder.
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        guard ShelfQuickLookSupport.isToggleShortcut(keyCode: event.keyCode,
                                                     hasModifiers: !modifiers.isEmpty,
                                                     isRepeat: event.isARepeat) else { return false }
        panel.orderOut(nil)
        return true
    }
}
