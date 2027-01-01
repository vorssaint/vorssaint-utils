// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The AirDrop sends that keep the island open while AirDrop's window is up (#2563).
enum ShelfShareSendTests {
    /// The rest of the island state `airDropDidFinish` reads. The page's own
    /// properties (`expanded`, `selected`, `showingSections`, `showingCommandBar`,
    /// `showingAppPanel`, `selectedMetric`) with their observers, `showsFilesPage`,
    /// `syncShareSendsWithFilesPage` and the `keepsSurfaceOnClick` hold are the island's.
    class State {
        var pinned = false, trackingMenu = false, fileInteractionActive = false
        var panel: Panel? = Panel()
        var collapses = 0
        func collapse() { collapses += 1 }
    }
    final class Panel { var attachedSheet: AnyObject? }
    /// A metric's detail, which takes the page's place.
    enum MetricDetailKind { case cpu }
    /// A file dialog: the app's modal window.
    enum NSApp { static var modalWindow: AnyObject? }
    // The other surfaces the hold reads, all idle here.
    enum MediaWorkspaceView { static var panelModalActive = false }
    final class NotchLyricsService { static let shared = NotchLyricsService(); var isImporting = false }
    final class NotchDownloadService { static let shared = NotchDownloadService(); var isChoosingFolder = false }
    final class ScratchpadService { static let shared = ScratchpadService(); var modalInteractionActive = false }
    final class WallpaperService { static let shared = WallpaperService(); var isChoosingSource = false }
    final class Permissions { static let shared = Permissions(); var keepsCalendarPrompt = false }
    final class CameraPreviewService { static let shared = CameraPreviewService(); var keepsNotchPermissionPrompt = false }
    final class QuickLauncherService {
        static let shared = QuickLauncherService()
        var activeUtility: Int?
        var isEditing = false
    }

    static func run(_ suite: TestSuite) {
        /// A list of sends on its own, with its Files page up.
        func sends() -> ShelfShareSends {
            let sends = ShelfShareSends()
            sends.filesPageShowing = true
            return sends
        }

        // The list of sends on its own.
        do {
            let list = sends()
            let first = ShelfAirDropSend(origin: .island)
            let second = ShelfAirDropSend(origin: .island)
            suite.expect(list.begin(first) && list.holdsIsland, "an island send is kept and holds the island")
            suite.expect(list.begin(second), "a second island send is kept too")
            suite.expect(!list.begin(second) && list.active.count == 2, "the same send is kept once")
            suite.expect(!list.finish(first) && list.holdsIsland,
                         "one of two sends ending leaves the island held for the other")
            suite.expect(list.finish(second) && !list.holdsIsland,
                         "the last island send ending lets the island close")
            suite.expect(!list.finish(second), "a send that already reported does not close the island twice")
        }
        do {
            let list = sends()
            let outside = ShelfAirDropSend(origin: .elsewhere)
            suite.expect(!list.begin(outside) && !list.holdsIsland,
                         "a send from outside the island is not kept and does not hold it")
            suite.expect(!list.finish(outside), "a send from outside the island never closes it")
        }
        do {
            let list = sends()
            let first = ShelfAirDropSend(origin: .island)
            list.begin(first)
            list.filesPageShowing = false
            suite.expect(!list.holdsIsland, "the Files page going away forgets its sends")
            suite.expect(!list.begin(ShelfAirDropSend(origin: .island)),
                         "AirDrop chosen once the Files page is gone is not kept, so it can't hold a later page")
            list.filesPageShowing = true
            let second = ShelfAirDropSend(origin: .island)
            list.begin(second)
            suite.expect(!list.finish(first) && list.holdsIsland,
                         "a forgotten send reporting late leaves the newer send running")
            suite.expect(list.finish(second), "the newer send still reports as the last one when it ends")
        }
        do {
            let list = sends()
            weak var running: ShelfAirDropSend?
            do {
                let send = ShelfAirDropSend(origin: .island)
                running = send
                list.begin(send)
            }
            suite.expect(running != nil, "a kept send stays alive with nothing else holding it")
            if let running {
                suite.expect(list.finish(running), "a send nothing else holds still reports as the last one when it ends")
            }
            suite.expect(running == nil, "a send is let go once it has reported")
        }

        // The island, with its real page properties, observers and click hold.
        let shared = ShelfShareSends.shared
        defer { shared.filesPageShowing = false }
        /// The island open on its Files page, with no send running.
        func filesPage() -> Service {
            shared.filesPageShowing = false
            let service = Service()
            service.expanded = true
            service.selected = .files
            return service
        }

        // The hold itself: a click outside while a send runs.
        do {
            let island = filesPage()
            suite.expect(!island.keepsSurfaceOnClick, "a Files page with no send running closes on a click away")
            shared.begin(ShelfAirDropSend(origin: .island))
            suite.expect(island.keepsSurfaceOnClick,
                         "a click outside the Files page while its AirDrop send runs does not close the island")
            island.showingCommandBar = true
            suite.expect(!island.keepsSurfaceOnClick && !shared.holdsIsland,
                         "the command bar opened over Files forgets the send and is not held by it")
        }

        // The presenter's own choice of delegate, from the real share services.
        do {
            _ = filesPage()
            let picker = NSSharingServicePicker(items: [URL(fileURLWithPath: NSTemporaryDirectory())])
            if let airDrop = NSSharingService(named: .sendViaAirDrop), let mail = NSSharingService(named: .composeEmail) {
                var presenter: ShelfSharePresenter? = ShelfSharePresenter(origin: .island)
                suite.expect(presenter?.sharingServicePicker(picker, delegateFor: mail) == nil && !shared.holdsIsland,
                             "Mail chosen in the island gets no delegate and does not hold it")
                suite.expect(ShelfSharePresenter().sharingServicePicker(picker, delegateFor: airDrop) == nil
                             && !shared.holdsIsland,
                             "AirDrop chosen outside the island gets no delegate and does not hold it")
                weak var send = presenter?.sharingServicePicker(picker, delegateFor: airDrop) as? ShelfAirDropSend
                suite.expect(send != nil && shared.holdsIsland, "AirDrop chosen on the island's Files page holds it")
                presenter = nil
                suite.expect(send != nil && shared.holdsIsland,
                             "the send outlives its presenter, as when its tile is replaced mid-send")
                send?.sharingService(airDrop, didShareItems: [])
                suite.expect(!shared.holdsIsland && send == nil, "the send ends and is let go once it has reported")
            } else {
                suite.expect(false, "macOS provides the AirDrop and Mail share services")
            }
        }

        // The island when a send has reported back.
        func finished(_ change: (Service) -> Void = { _ in }) -> Service {
            let service = filesPage()
            change(service)
            service.airDropDidFinish()
            return service
        }
        suite.expect(finished().collapses == 1, "an unpinned Files page closes once its send has finished")
        suite.expect(finished { $0.pinned = true }.collapses == 0,
                     "a pinned Files page stays open when its send finishes")
        NSApp.modalWindow = NSObject()
        suite.expect(finished().collapses == 0, "a Files page with a file dialog open stays when its send finishes")
        NSApp.modalWindow = nil
        suite.expect(finished { $0.panel?.attachedSheet = NSObject() }.collapses == 0,
                     "a Files page with a sheet attached stays when its send finishes")
        suite.expect(finished { $0.fileInteractionActive = true }.collapses == 0,
                     "a Files page in the middle of a file action stays when its send finishes")
        suite.expect(finished { $0.trackingMenu = true }.collapses == 0,
                     "a Files page with a menu open stays when its send finishes")
        suite.expect(finished { $0.selected = .calendar }.collapses == 0,
                     "a finished send does not close another page")
        suite.expect(finished { $0.showingSections = true }.collapses == 0,
                     "a finished send does not close the page gallery")
        suite.expect(finished { $0.showingCommandBar = true }.collapses == 0,
                     "a finished send does not close the command bar opened over Files")
        suite.expect(finished { $0.showingAppPanel = true }.collapses == 0,
                     "a finished send does not close an app panel opened over Files")
        suite.expect(finished { $0.selectedMetric = .cpu }.collapses == 0,
                     "a finished send does not close a metric opened over Files")
        suite.expect(finished { $0.expanded = false }.collapses == 0,
                     "a finished send does nothing to a closed island")

        // Through the sends' own delegate callbacks: a send left by a closed page
        // reports late, after the page was opened again and started a second
        // send. The island hears only the notification the real delegate posts.
        do {
            let island = filesPage()
            let observer = NotificationCenter.default.addObserver(
                forName: .shelfAirDropDidFinish, object: nil, queue: nil) { _ in island.airDropDidFinish() }
            defer { NotificationCenter.default.removeObserver(observer) }
            let service = NSSharingService(title: "AirDrop", image: NSImage(), alternateImage: nil) {}
            func reopen() {
                island.expanded = false
                island.expanded = true
                island.selected = .files
            }
            let first = ShelfAirDropSend(origin: .island)
            shared.begin(first)
            reopen()
            let second = ShelfAirDropSend(origin: .island)
            shared.begin(second)
            first.sharingService(service, didShareItems: [])
            suite.expect(shared.holdsIsland && island.collapses == 0,
                         "a send from before the island closed reports late without ending the reopened page's send or closing it")
            second.sharingService(service, didFailToShareItems: [], error: CocoaError(.userCancelled))
            suite.expect(!shared.holdsIsland && island.collapses == 1,
                         "the reopened page's own send closes it when it is cancelled")
            second.sharingService(service, didShareItems: [])
            suite.expect(island.collapses == 1, "a send that already reported does not close the island again")

            let third = ShelfAirDropSend(origin: .island)
            shared.begin(third)
            third.sharingService(service, didShareItems: [])
            suite.expect(!shared.holdsIsland && island.collapses == 2, "a send closes its Files page when it is sent")

            // Nothing of its own running: a late report must not close the reopened page.
            let stale = ShelfAirDropSend(origin: .island)
            shared.begin(stale)
            reopen()
            stale.sharingService(service, didShareItems: [])
            suite.expect(island.collapses == 2,
                         "a send from before the island closed does not close the reopened Files page when it reports")
        }

        // A send belongs to the Files page that opened its picker. Only the
        // page's property changes run here; nothing tells the sends directly.
        func pageChanged(_ change: (Service) -> Void) -> Bool {
            let service = filesPage()
            shared.begin(ShelfAirDropSend(origin: .island))
            change(service)
            return shared.holdsIsland
        }
        suite.expect(pageChanged { _ in }, "a send stays while the Files page that opened it is up")
        suite.expect(pageChanged { $0.expanded = true; $0.selected = .files },
                     "the Files page opened again over itself keeps its send")
        suite.expect(!pageChanged { $0.expanded = false },
                     "closing the island, which clears `expanded` on every route, forgets its send")
        suite.expect(!pageChanged { $0.selected = .calendar },
                     "moving to another page forgets the Files page's send")
        suite.expect(!pageChanged { $0.showingSections = true },
                     "opening the page gallery forgets the Files page's send")
        suite.expect(!pageChanged { $0.showingCommandBar = true },
                     "opening the command bar over Files forgets its send")
        suite.expect(!pageChanged { $0.showingAppPanel = true },
                     "opening an app panel over Files forgets its send")
        suite.expect(!pageChanged { $0.selectedMetric = .cpu },
                     "opening a metric over Files forgets its send")
    }
}
