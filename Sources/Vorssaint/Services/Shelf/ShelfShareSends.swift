// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

extension Notification.Name {
    /// The island's last running AirDrop send has reported back: sent,
    /// cancelled or failed.
    static let shelfAirDropDidFinish = Notification.Name("VorssaintShelfAirDropDidFinish")
}

/// Where a share menu was opened from. Only the island's Files page, its
/// Share button and its tiles' right-click menu, keeps the island open for
/// a send. The standalone shelf, the screenshot editor and the screenshot
/// preview share through the same presenter and leave the island alone.
enum ShelfShareOrigin {
    case island
    case elsewhere
}

/// The island's AirDrop sends that have not reported back. AirDrop's window
/// belongs to macOS rather than to the app, so the island reads this to
/// treat a click in it, such as choosing the device, as part of the send
/// instead of a click away.
final class ShelfShareSends {
    static let shared = ShelfShareSends()

    private(set) var active: [ShelfAirDropSend] = []

    /// The island's Files page is on screen. The island sets this whenever the
    /// page appears or goes away. Once it is gone, by any close or by anything
    /// taking its place, its unfinished sends are forgotten: one that never
    /// reports back cannot hold a later page, and one that reports late
    /// cannot close it.
    var filesPageShowing = false {
        didSet { if !filesPageShowing { active.removeAll() } }
    }

    /// An island send is running, so a click outside the island is part of it.
    var holdsIsland: Bool { !active.isEmpty }

    /// Keeps a send started on the Files page until it reports back or the
    /// page goes away. A send from anywhere else, or one chosen once the page
    /// is already gone, does not concern the island and is not kept. Returns
    /// whether the send was kept.
    @discardableResult
    func begin(_ send: ShelfAirDropSend) -> Bool {
        guard send.origin == .island, filesPageShowing, !active.contains(where: { $0 === send }) else { return false }
        active.append(send)
        return true
    }

    /// Ends one send. Only that send is removed, so a late report from an
    /// older send leaves a newer one running. Returns whether the island
    /// should close now: the send was still kept and was the last one.
    @discardableResult
    func finish(_ send: ShelfAirDropSend) -> Bool {
        guard let index = active.firstIndex(where: { $0 === send }) else { return false }
        active.remove(at: index)
        return active.isEmpty
    }
}

/// One AirDrop send and its delegate, from the moment AirDrop is chosen until
/// it reports sent, cancelled or failed. AirDrop reports through a different
/// service instance than the menu chose, so the report is matched to this
/// send rather than to the service. The service holds its delegate weakly,
/// so `ShelfShareSends` keeps the send alive rather than the presenter or
/// tile that started it, which can go away while the send is open.
final class ShelfAirDropSend: NSObject, NSSharingServiceDelegate {
    let origin: ShelfShareOrigin

    init(origin: ShelfShareOrigin) {
        self.origin = origin
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        finish()
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        finish()
    }

    /// Tells the island only when this send was still kept and was the last
    /// one. A send already forgotten, because the Files page that opened it
    /// went away, ends without closing a later page.
    private func finish() {
        guard ShelfShareSends.shared.finish(self) else { return }
        NotificationCenter.default.post(name: .shelfAirDropDidFinish, object: nil)
    }
}
