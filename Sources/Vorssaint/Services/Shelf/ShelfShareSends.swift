// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Where a share menu was opened from. Only the island's Files page, its
/// Share button and its tiles' right-click menu, keeps the island open for
/// a send. The standalone shelf, the screenshot editor and the screenshot
/// preview share through the same presenter and leave the island alone.
enum ShelfShareOrigin {
    case island
    case elsewhere
}

/// One AirDrop send, from the moment it is chosen until the service reports
/// it sent or cancelled. The sharing service holds its delegate weakly, so
/// the send is kept alive by `ShelfShareSends` rather than by the presenter
/// or tile that started it, which can be rebuilt while the send is open.
class ShelfShareSend: NSObject {
    let origin: ShelfShareOrigin

    init(origin: ShelfShareOrigin) {
        self.origin = origin
    }
}

/// The island's AirDrop sends that have not reported back. AirDrop's window
/// belongs to macOS rather than to the app, so the island reads this to
/// treat a click in it, such as choosing the device, as part of the send
/// instead of a click away.
final class ShelfShareSends {
    static let shared = ShelfShareSends()

    private(set) var active: [ShelfShareSend] = []

    /// An island send is running, so a click outside the island is part of it.
    var holdsIsland: Bool { !active.isEmpty }

    /// Keeps an island send until it reports back or the island closes. A
    /// send from anywhere else does not concern the island and is not kept.
    /// Returns whether the send was kept.
    @discardableResult
    func begin(_ send: ShelfShareSend) -> Bool {
        guard send.origin == .island, !active.contains(where: { $0 === send }) else { return false }
        active.append(send)
        return true
    }

    /// Ends one send. Only that send is removed, so a late report from an
    /// older send leaves a newer one running. Returns whether the island
    /// should close now: the send was still kept and was the last one.
    @discardableResult
    func finish(_ send: ShelfShareSend) -> Bool {
        guard let index = active.firstIndex(where: { $0 === send }) else { return false }
        active.remove(at: index)
        return active.isEmpty
    }

    /// The Files page that opened the sends went away: the island closed, by
    /// any route, or moved to another page or the page gallery. A send that
    /// has not reported back must not hold a later Files page, and its late
    /// report must not close it.
    func forgetAll() {
        active.removeAll()
    }
}
