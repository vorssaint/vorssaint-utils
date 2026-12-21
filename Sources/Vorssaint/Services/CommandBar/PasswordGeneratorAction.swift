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

    /// `announces` shows the HUD; a surface that confirms in place skips it
    /// and learns the outcome from `done`, on the main thread, so it shows a
    /// confirmation only for a copy that happened.
    static func copy(_ password: String, announces: Bool = true, done: ((Bool) -> Void)? = nil) {
        let confirmation = FeatureStrings.commandBarPasswords(L10n.shared.language).copied
        GeneralPasteboardAccess.shared.async({
            ClipboardHistorySensitiveText.writeConcealed(password, to: NSPasteboard.general)
        }, then: { copied in
            done?(copied)
            guard announces || !copied else { return }
            QuickToolHUD.show(icon: copied ? "key.horizontal" : "exclamationmark.circle",
                              message: copied ? confirmation : FeatureStrings.commandBar(L10n.shared.language).copyFailed)
        })
    }
}
