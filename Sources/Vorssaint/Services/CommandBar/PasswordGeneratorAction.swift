// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Copies a generated password the way every surface does: marked as
/// concealed, so no clipboard history keeps it, and confirmed without
/// showing it.
enum PasswordGeneratorAction {
    /// The Tools tile: a fresh password with the chosen options, straight
    /// to the clipboard.
    static func generateAndCopy() {
        copy(CommandBarPasswords.generate(CommandBarPasswords.options()))
    }

    /// `announces` shows the HUD; a surface that confirms in place skips it.
    static func copy(_ password: String, announces: Bool = true) {
        let confirmation = FeatureStrings.commandBarPasswords(L10n.shared.language).copied
        GeneralPasteboardAccess.shared.async({
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.declareVorssaintSource()
            pasteboard.setString("", forType: NSPasteboard.PasteboardType(ClipboardHistorySensitiveText.concealedPasteboardType))
            return pasteboard.setString(password, forType: .string)
        }, then: { copied in
            guard announces || !copied else { return }
            QuickToolHUD.show(icon: copied ? "key.horizontal" : "exclamationmark.circle",
                              message: copied ? confirmation : FeatureStrings.commandBar(L10n.shared.language).copyFailed)
        })
    }
}
