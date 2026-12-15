// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

extension WhisperModelStore {
    /// The app's store, in its own Application Support folder. Kept apart
    /// from `WhisperModelStore` itself so the store compiles in tests without
    /// the controller.
    static let shared = WhisperModelStore(
        directory: WhisperModelFiles.defaultDirectory(),
        onSelectionChange: { DictationController.shared.syncWithPreferences() })

    /// Stops every model download from a caller that is not isolated to the
    /// main actor, such as the controller's teardown when Dictation is
    /// switched off or the app quits. Runs at once on the main thread and is
    /// queued there from any other.
    nonisolated static func cancelAllDownloadsFromAnyThread() {
        if Thread.isMainThread {
            MainActor.assumeIsolated { shared.cancelAllDownloads() }
        } else {
            Task { @MainActor in shared.cancelAllDownloads() }
        }
    }
}
