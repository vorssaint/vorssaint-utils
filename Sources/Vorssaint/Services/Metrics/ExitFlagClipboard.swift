// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

enum ExitFlagClipboard {
    /// Keep this copy on the Mac and out of clipboard history. Publish the
    /// privacy mark and the address together, so a poll can never see just text.
    static func copy(_ address: String, to pasteboard: @escaping () -> NSPasteboard = { .general },
                     completion: @escaping (Bool) -> Void) {
        GeneralPasteboardAccess.shared.async(timeout: 5, { expired -> Bool? in
            let item = NSPasteboardItem()
            let concealed = NSPasteboard.PasteboardType(ClipboardHistorySensitiveText.concealedPasteboardType)
            guard !address.isEmpty, item.setData(Data(), forType: concealed),
                  item.setString(address, forType: .string) else { return false }
            if let source = Bundle.main.bundleIdentifier, !item.setString(source, forType: .source) { return false }
            let board = pasteboard()
            guard !expired() else { return nil }
            let owned = board.prepareForNewContents(with: .currentHostOnly)
            guard board.changeCount == owned, !expired() else { return nil }
            return board.writeObjects([item]) && board.changeCount == owned
        }, then: { completion($0 == true) })
    }
}
