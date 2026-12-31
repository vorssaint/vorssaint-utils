// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

protocol ClipboardHistoryPasteboard {
    func clearContents() -> Int
    var changeCount: Int { get }
    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool
    func setData(_ data: Data?, forType type: NSPasteboard.PasteboardType) -> Bool
    func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool
}

extension NSPasteboard: ClipboardHistoryPasteboard {}

struct ClipboardHistoryWriteResult {
    let succeeded: Bool
    let changeCount: Int
}

enum ClipboardHistoryWrite {
    case text(String)
    case image(png: Data, tiff: Data?)
    case svg(svg: Data, png: Data?, tiff: Data?)
    case files([NSURL])
    case rich(NSAttributedString, plain: String)

    /// The Command Bar copies a single item before sending a shortcut. Publish
    /// all its formats together and only authorize the count we claimed. A
    /// later count belongs to a new copy, even when the write reported success.
    func writeForPaste(to board: any ClipboardHistoryPasteboard, expected: Int,
                       isCurrent: () -> Bool, isCancelled: () -> Bool) -> ClipboardHistoryWriteResult? {
        let objects: [NSPasteboardWriting]
        switch self {
        case let .text(text):
            objects = [text as NSString]
        case let .image(png, tiff):
            let item = NSPasteboardItem()
            guard item.setData(png, forType: .png) else { return nil }
            if let tiff { item.setData(tiff, forType: .tiff) }
            objects = [item]
        case let .svg(svg, png, tiff):
            let item = NSPasteboardItem()
            guard item.setData(svg, forType: .svgImage) else { return nil }
            item.setData(svg, forType: .svgXML)
            if let png { item.setData(png, forType: .png) }
            if let tiff { item.setData(tiff, forType: .tiff) }
            objects = [item]
        case let .files(urls):
            objects = urls
        case .rich:
            return nil // Only multi-selection uses rich text.
        }
        guard !isCancelled(), board.changeCount == expected, isCurrent(),
              board.changeCount == expected, !isCancelled() else { return nil }
        let owned = board.clearContents()
        guard board.changeCount == owned else { return nil }
        // Even a cancellation during clear has already replaced the clipboard.
        let wrote = !isCancelled() && board.writeObjects(objects)
        guard board.changeCount == owned else { return nil }
        return ClipboardHistoryWriteResult(succeeded: wrote && !isCancelled(), changeCount: owned)
    }

    /// Expiry stops subsequent writes. Once cleared, always read the final
    /// change count so history can exclude our mutation, even after timeout.
    /// A call in progress cannot be cancelled or a partial write undone.
    func write(to pasteboard: any ClipboardHistoryPasteboard,
               isExpired: () -> Bool) -> ClipboardHistoryWriteResult? {
        guard !isExpired() else { return nil }
        _ = pasteboard.clearContents()

        var succeeded = false
        if !isExpired() {
            switch self {
            case let .text(text):
                succeeded = pasteboard.setString(text, forType: .string)
            case let .image(png, tiff):
                succeeded = pasteboard.setData(png, forType: .png)
                if succeeded, let tiff, !isExpired() {
                    _ = pasteboard.setData(tiff, forType: .tiff)
                }
            case let .svg(svg, png, tiff):
                succeeded = pasteboard.setData(svg, forType: .svgImage)
                if succeeded, !isExpired() {
                    _ = pasteboard.setData(svg, forType: .svgXML)
                }
                if succeeded, let png, !isExpired() {
                    _ = pasteboard.setData(png, forType: .png)
                }
                if succeeded, let tiff, !isExpired() {
                    _ = pasteboard.setData(tiff, forType: .tiff)
                }
            case let .files(urls):
                succeeded = pasteboard.writeObjects(urls)
            case let .rich(rich, plain):
                succeeded = pasteboard.writeObjects([rich])
                if succeeded, !plain.isEmpty, !isExpired() {
                    _ = pasteboard.setString(plain, forType: .string)
                }
            }
        }

        let changeCount = pasteboard.changeCount
        return ClipboardHistoryWriteResult(succeeded: !isExpired() && succeeded,
                                           changeCount: changeCount)
    }
}
