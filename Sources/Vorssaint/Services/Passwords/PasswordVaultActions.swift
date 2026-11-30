// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// What the page and the bar do with a saved login: copy its password after
/// unlocking, marked so no clipboard history keeps it, or copy its user name.
enum PasswordVaultActions {
    static func copyPassword(of entry: PasswordVaultEntry, text: PasswordVaultStrings) {
        PasswordVaultLock.shared.unlock(reason: text.unlockReason) { ok in
            guard ok else { return }
            guard let password = PasswordVault.shared.password(for: entry.id) else { NSSound.beep(); return }
            copy(password, secret: true, confirmation: text.copied)
        }
    }

    static func copy(_ value: String, secret: Bool, confirmation: String) {
        GeneralPasteboardAccess.shared.async({
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.declareVorssaintSource()
            if secret {
                pasteboard.setString("", forType: NSPasteboard.PasteboardType(ClipboardHistorySensitiveText.concealedPasteboardType))
            }
            return pasteboard.setString(value, forType: .string)
        }, then: { copied in
            QuickToolHUD.show(icon: copied ? (secret ? "key.horizontal" : "person.crop.circle") : "exclamationmark.circle",
                              message: copied ? confirmation : FeatureStrings.commandBar(L10n.shared.language).copyFailed)
        })
    }

    /// The same title keeps the same color on every launch.
    static func hue(for title: String) -> Double {
        let sum = title.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 3_600 }
        return Double(sum % 360) / 360
    }
}
