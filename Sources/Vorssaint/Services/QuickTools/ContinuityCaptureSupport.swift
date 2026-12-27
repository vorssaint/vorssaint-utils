// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct ContinuityCaptureTarget: Equatable {
    let processIdentifier: pid_t
    let isTerminated: Bool
}

/// Decisions for the Continuity Camera handoff. Kept free of AppKit and
/// pasteboard singletons so the failure paths can be exercised in isolation.
enum ContinuityCapturePolicy {
    static func isEligibleTarget(_ target: ContinuityCaptureTarget?,
                                 ownProcessIdentifier: pid_t) -> Bool {
        guard let target else { return false }
        return target.processIdentifier > 0
            && target.processIdentifier != ownProcessIdentifier
            && !target.isTerminated
    }

    static func canAutoPaste(expectedChangeCount: Int,
                             currentChangeCount: Int,
                             target: ContinuityCaptureTarget,
                             frontmostProcessIdentifier: pid_t?) -> Bool {
        !target.isTerminated
            && expectedChangeCount == currentChangeCount
            && target.processIdentifier > 0
            && target.processIdentifier == frontmostProcessIdentifier
    }
}

enum ContinuityCaptureClipboardWriter {
    /// Writes the captured image and returns the pasteboard generation that
    /// belongs to this capture. A failed write never marks the clipboard as a
    /// Vorssaint result and never yields a generation for auto-paste.
    static func store(clear: () -> Void,
                      write: () -> Bool,
                      markSource: () -> Void,
                      changeCount: () -> Int) -> Int? {
        clear()
        guard write() else { return nil }
        markSource()
        return changeCount()
    }
}
