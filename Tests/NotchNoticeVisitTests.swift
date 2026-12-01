// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// A notice taking the island from a full-screen display to another one,
/// through the production move, pointer-follow and accessory queue bodies.
/// Displays, the clock and the pointer are controlled; no window moves.
extension NotchScreenRefreshContract {
    static func runNoticeVisits(_ suite: TestSuite) {
        DispatchQueue.main = Scheduler()
        NSEvent.reset()
        defer { NSEvent.reset(); NSScreen.screens = []; NSEvent.mouseLocation = .zero }
        let fullScreen = NSScreen(1, CGRect(x: 0, y: 0, width: 1470, height: 956))
        let other = NSScreen(2, CGRect(x: 1470, y: 0, width: 1920, height: 1080))
        NSScreen.screens = [fullScreen, other]
        let onFullScreen = CGPoint(x: 700, y: 500), onOther = CGPoint(x: 2000, y: 500)

        /// The island hidden by a full-screen app on display 1, with its copy
        /// showing on display 2, and the pointer on the full-screen app.
        func island() -> Service {
            let service = Service()
            service.geometry = NotchGeometry(screen: fullScreen.frame, safeAreaTop: 32, cameraWidth: 179)
            service.displayID = 1
            service.hiddenInFullscreen = true
            service.followsPointer = true
            service.mirrors = [1: .init(model: .init(shown: false)), 2: .init(model: .init(shown: true))]
            NSEvent.mouseLocation = onFullScreen
            return service
        }
        let connected = NotchNotice(event: .accessory, title: "Connected", detail: "WH-1000XM4", symbol: "headphones")

        // A file dragged from another app over the full-screen display.
        let dragging = island()
        dragging.dragPlaceholder = true
        dragging.moveForNotice(.clipboard)
        suite.expect(dragging.displayID == 1 && dragging.noticeVisitOrigin == nil,
                     "during an external file drag a notice leaves the drop target on the display under the pointer")

        let queue = AccessoryQueue(notch: dragging)
        queue.enqueue(connected, device: "WH-1000XM4")
        suite.expect(dragging.displayID == 1 && dragging.shownNotices.isEmpty && queue.pending.count == 1,
                     "a connect notice covered by the drag is not shown, and stays queued")
        DispatchQueue.main.advance(0.6)
        suite.expect(queue.pending.count == 1 && dragging.displayID == 1,
                     "the queue keeps the notice for as long as the drag lasts")

        dragging.dragPlaceholder = false
        DispatchQueue.main.advance(0.6)
        suite.expect(dragging.shownNotices == [.accessory] && queue.pending.isEmpty && dragging.displayID == 2
                     && dragging.noticeVisitOrigin == 1,
                     "once the file is dropped the queued notice is shown, on the display whose copy is visible")

        // The visit ends when the person comes to the island, or it follows them back.
        dragging.notice = nil
        NSEvent.mouseLocation = onOther
        dragging.schedulePointerFollow()
        suite.expect(dragging.noticeVisitOrigin == nil && dragging.displayID == 2,
                     "the pointer arriving on the visited display ends the visit there")

        let returning = island()
        returning.moveForNotice(.download)
        suite.expect(returning.displayID == 2 && returning.noticeVisitOrigin == 1,
                     "a notice takes the island to the other display and remembers the full-screen one")
        NSEvent.mouseLocation = onFullScreen
        returning.followPointer()
        suite.expect(returning.displayID == 1 && returning.noticeVisitOrigin == nil,
                     "following the pointer back to the full-screen display ends the visit")

        let keys = island()
        for event in [NotchEvent.volume, .brightness, .keyboardLight, .microphone, .inputSource] {
            keys.moveForNotice(event)
        }
        suite.expect(keys.displayID == 1 && keys.noticeVisitOrigin == nil,
                     "key feedback never takes the island away from the full-screen display")
    }
}
