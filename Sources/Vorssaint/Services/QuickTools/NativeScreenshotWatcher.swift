// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// Follows the folder macOS saves its own screenshots to (⇧⌘3, ⇧⌘4, ⇧⌘5), so
/// they reach the clipboard history like the app's own captures, and the
/// clipboard when "copy to clipboard" is on. A file counts as a screenshot
/// when macOS marked it as one, so renamed folders and languages do not matter.
/// Only files made after the watcher started are taken.
final class NativeScreenshotWatcher {
    static let shared = NativeScreenshotWatcher()

    private var timer: Timer?
    private var seen = Set<String>()
    private var folder: URL?
    /// When the folder last changed, so an unchanged folder is not listed again.
    private var listedModification: Date?
    private var waitingForWrite = false
    private let queue = DispatchQueue(label: "com.vorssaint.native-screenshots", qos: .utility)
    private static let marker = "com.apple.metadata:kMDItemIsScreenCapture"
    private static let imageTypes: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "tif", "gif", "pdf"]

    private init() {}

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        folder = nil
        queue.async { [weak self] in
            guard let self else { return }
            // What is already there is old news.
            self.seen = Set(Self.files(in: Self.screenshotFolder()).map(\.lastPathComponent))
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Where macOS saves screenshots: its own setting, or the Desktop.
    static func screenshotFolder() -> URL {
        if let value = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String,
           !value.isEmpty {
            return URL(fileURLWithPath: (value as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Desktop", isDirectory: true)
    }

    private static func files(in folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles])) ?? []
    }

    private func tick() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: DefaultsKey.screenshotAddToClipboardHistory) else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let directory = Self.screenshotFolder()
            let modified = (try? directory.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            // A new file changes the folder's date. A file still being written is looked at again.
            if let modified, modified == self.listedModification, !self.waitingForWrite { return }
            self.listedModification = modified
            self.waitingForWrite = false
            let new = Self.files(in: directory).filter { !self.seen.contains($0.lastPathComponent) }
            for url in new {
                let ext = url.pathExtension.lowercased()
                guard Self.imageTypes.contains(ext) else { self.seen.insert(url.lastPathComponent); continue }
                // Still being written: look again next time.
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                if let modified, Date().timeIntervalSince(modified) < 0.8 { self.waitingForWrite = true; continue }
                self.seen.insert(url.lastPathComponent)
                guard getxattr(url.path, Self.marker, nil, 0, 0, 0) >= 0,
                      let data = try? Data(contentsOf: url), data.count <= 64 * 1024 * 1024,
                      let rep = NSBitmapImageRep(data: data), rep.pixelsWide > 0,
                      let png = rep.representation(using: .png, properties: [:]) else { continue }
                DispatchQueue.main.async { Self.deliver(png) }
            }
            if self.seen.count > 5_000 { self.seen = Set(Self.files(in: Self.screenshotFolder()).map(\.lastPathComponent)) }
        }
    }

    /// The history first, then the clipboard when asked, with the same PNG
    /// bytes so the clipboard watcher sees one picture, not two.
    private static func deliver(_ png: Data) {
        ClipboardHistoryService.shared.addImage(png, source: "com.apple.screencaptureui")
        if UserDefaults.standard.bool(forKey: DefaultsKey.screenshotCopyToClipboard) {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setData(png, forType: .png)
        }
    }
}
