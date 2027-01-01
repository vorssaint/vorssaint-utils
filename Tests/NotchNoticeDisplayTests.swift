// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Where a notice goes when a full-screen app hides the island on its own
/// display while copies show on the others. No window is created or moved.
enum NotchNoticeDisplayTests {
    static func run(_ suite: TestSuite) {
        let monitor: CGDirectDisplayID = 1, laptop: CGDirectDisplayID = 2, side: CGDirectDisplayID = 3
        func target(_ event: NotchEvent = .clipboard, island: CGDirectDisplayID? = monitor, hidden: Bool = true,
                    displays: [CGDirectDisplayID] = [monitor, laptop], copies: Set<CGDirectDisplayID> = [laptop])
            -> CGDirectDisplayID? {
            NotchSupport.noticeDisplay(for: event, islandDisplay: island, hiddenInFullscreen: hidden,
                                       displays: displays, visibleCopies: copies)
        }

        suite.expect(target() == laptop,
                     "a notice moves the island to the display whose copy is showing when full screen hides it")
        suite.expect(target(hidden: false) == nil,
                     "a visible island keeps its notices on its own display")
        suite.expect(target(copies: []) == nil,
                     "with every display hidden there is nowhere to show the notice, so the island stays")
        suite.expect(target(displays: [monitor, side, laptop], copies: [laptop]) == laptop,
                     "a display whose copy is hidden too, by its own full-screen app, is skipped")
        suite.expect(target(displays: [monitor, side, laptop], copies: [side, laptop]) == side,
                     "with several displays showing copies, the first in screen order takes the notice")
        suite.expect(target(copies: [monitor, laptop]) == laptop,
                     "the island's own display is never the destination")
        suite.expect(target(island: nil) == laptop,
                     "an island without a known display still finds a visible one")

        let keyFeedback: [NotchEvent] = [.volume, .brightness, .keyboardLight, .microphone, .inputSource]
        suite.expect(keyFeedback.allSatisfy { target($0) == nil },
                     "key feedback stays put: macOS shows its own indicator while the island hides")
        suite.expect(NotchEvent.allCases.filter { !keyFeedback.contains($0) }.allSatisfy { target($0) == laptop },
                     "every other notice, such as notifications, downloads and clipboard copies, moves")
        suite.expect(NotchSupport.noticeDisplay(for: .accessory, islandDisplay: monitor, hiddenInFullscreen: true,
                                                displays: [monitor, laptop], visibleCopies: [laptop],
                                                fileDragActive: true) == nil,
                     "a file being dragged keeps the island, its drop target, under the pointer")

        suite.expect(keyFeedback.allSatisfy { NotchSupport.keepsKeyFeedbackNative($0, visitingFrom: monitor) },
                     "while the island visits another display, every key's feedback stays with macOS")
        suite.expect(!keyFeedback.contains { NotchSupport.keepsKeyFeedbackNative($0, visitingFrom: nil) }
                     && !NotchSupport.keepsKeyFeedbackNative(.clipboard, visitingFrom: monitor),
                     "keys show on the island when it is not visiting, and other notices are never held back")

        let reads = NotchSupport.readsMusicWhileHidden
        suite.expect(reads(true, false, true),
                     "with the music strip off, a copy that can take a New track notice keeps the music reader")
        suite.expect(reads(true, true, false), "a copy showing the song playing keeps the music reader")
        suite.expect(!reads(false, true, true), "with no copy showing, nothing could present the song, so it stops")
        suite.expect(!reads(true, false, false), "with neither the strip nor track notices, the reader stops")
    }
}
