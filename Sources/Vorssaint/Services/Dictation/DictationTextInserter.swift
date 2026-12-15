// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Types a dictation into the frontmost app with the app's transient paste:
/// the text goes on the clipboard for a moment, ⌘V is posted, and the user's
/// clipboard comes back. The temporary item carries the transient marker and
/// Vorssaint's own clipboard history skips it, so a transcript never shows
/// up as something the user copied.
///
/// Inserts exactly the text it is given. Refuses while secure input is on
/// (a password field is focused) and without Accessibility, which the
/// synthesized ⌘V needs.
@MainActor
final class DictationTextInserter: DictationTextInserting {
    func insert(_ text: String) async throws {
        guard !text.isEmpty else { return }
        guard AXIsProcessTrusted() else { throw DictationError.accessibilityPermissionDenied }
        guard !IsSecureEventInputEnabled() else { throw DictationError.secureInputActive }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            var resumed = false
            let resume: (DictationError?) -> Void = { error in
                guard !resumed else { return }
                resumed = true
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
            let started = TransientPaste.shared.paste(
                text,
                marksTransient: true,
                didPostShortcut: { resume(nil) },
                didFail: {
                    // Secure input can switch on while the paste waits for
                    // the shortcut's modifiers to be let go.
                    resume(IsSecureEventInputEnabled() ? .secureInputActive : .insertionFailed)
                })
            if !started { resume(.insertionFailed) }
        }
    }

    /// Gives the user's clipboard back at once if a dictation's paste is
    /// still holding it. Used when the feature stops and on quit.
    func finishPendingRestore() {
        TransientPaste.shared.restorePendingClipboardNow()
    }
}
