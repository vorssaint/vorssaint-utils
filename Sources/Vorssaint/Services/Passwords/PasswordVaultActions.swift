// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// What the page and the bar do with a saved login: copy its password after
/// unlocking, marked so no clipboard history keeps it, or copy its user name.
enum PasswordVaultActions {
    static func copyPassword(of entry: PasswordVaultEntry, text: PasswordVaultStrings,
                             announces: Bool = true, done: ((Bool) -> Void)? = nil) {
        PasswordVaultLock.shared.unlock(reason: text.unlockReason) { ok in
            guard ok else { done?(false); return }
            guard let password = PasswordVault.shared.password(for: entry.id) else { NSSound.beep(); done?(false); return }
            copy(password, secret: true, confirmation: text.copied, announces: announces, done: done)
        }
    }

    static func copyCode(of entry: PasswordVaultEntry, text: PasswordVaultStrings,
                         announces: Bool = true, done: ((Bool) -> Void)? = nil) {
        PasswordVaultLock.shared.unlock(reason: text.unlockReason) { ok in
            guard ok else { done?(false); return }
            guard let code = PasswordVault.shared.oneTimeCode(for: entry.id) else { NSSound.beep(); done?(false); return }
            copy(code.code(), secret: true, confirmation: text.codeCopied, announces: announces, done: done)
        }
    }

    /// `announces` shows the HUD; a surface that confirms in place skips it.
    static func copy(_ value: String, secret: Bool, confirmation: String,
                     announces: Bool = true, done: ((Bool) -> Void)? = nil) {
        GeneralPasteboardAccess.shared.async({
            let pasteboard = NSPasteboard.general
            // A password and its secret mark go out as one item in one write.
            if secret { return ClipboardHistorySensitiveText.writeConcealed(value, to: pasteboard) }
            pasteboard.clearContents()
            pasteboard.declareVorssaintSource()
            return pasteboard.setString(value, forType: .string)
        }, then: { copied in
            done?(copied)
            guard announces || !copied else { return }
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
