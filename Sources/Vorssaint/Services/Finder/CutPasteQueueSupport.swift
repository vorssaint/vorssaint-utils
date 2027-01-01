// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure decisions behind the cut-and-paste card when more than one cut is in
/// play: a move that was already started, a newer cut waiting for its ⌘V, and
/// the pasteboard that decides which of them a ⌘V belongs to.
enum CutPasteQueueSupport {
    /// What a ⌘V means to the cut-and-paste feature.
    enum PasteAction: Equatable {
        /// Not ours: Finder handles the paste.
        case passThrough
        /// Consume the key and queue the ready cut for its move.
        case moveReadyCut
        /// Consume the key and do nothing: a move already owns this pasteboard.
        case ignoreInFlightMove
        /// Consume the key and paste the copied image as a file, optionally
        /// dropping a ready cut that the new clipboard superseded.
        case pasteImage(clearReadyCut: Bool)
        /// Leave the key to Finder as a normal paste; the clipboard superseded
        /// the ready cut, so its marks go away.
        case clearSupersededCut
    }

    /// What a ⌘V on this pasteboard means for the cut-and-paste feature.
    static func pasteAction(hasReadyCut: Bool, readyChangeCount: Int,
                            inFlightChangeCounts: [Int], pasteboardChangeCount: Int,
                            canPasteImage: Bool) -> PasteAction {
        guard hasReadyCut || !inFlightChangeCounts.isEmpty || canPasteImage else { return .passThrough }
        if hasReadyCut, readyChangeCount == pasteboardChangeCount { return .moveReadyCut }
        // Pressing ⌘V again while a move is queued or copying must not reach
        // Finder, which would copy files that are already being moved.
        if inFlightChangeCounts.contains(pasteboardChangeCount) { return .ignoreInFlightMove }
        if hasReadyCut {
            return canPasteImage ? .pasteImage(clearReadyCut: true) : .clearSupersededCut
        }
        return canPasteImage ? .pasteImage(clearReadyCut: false) : .passThrough
    }

    struct StillCutOutcome: Equatable {
        /// Put the leftovers back on the card as the ready cut.
        let restore: Bool
        /// Leftovers that stay counted as failed instead.
        let failed: Int
    }

    /// Finder canceled or only partly moved items that needed privileges. The
    /// leftovers can go back to the ready cut only while the pasteboard still
    /// holds this move's cut and no newer cut owns the card; otherwise they
    /// are reported as failed and the newer cut stays untouched.
    static func stillCutOutcome(stillCutCount: Int, matchedCount: Int,
                                pasteboardOwnedByJob: Bool,
                                hasNewerReadyCut: Bool) -> StillCutOutcome {
        guard stillCutCount > 0 else { return StillCutOutcome(restore: false, failed: 0) }
        let restore = matchedCount == stillCutCount && pasteboardOwnedByJob && !hasNewerReadyCut
        return StillCutOutcome(restore: restore, failed: restore ? 0 : stillCutCount)
    }
}
