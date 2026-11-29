// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The AirDrop sends that keep the island open while AirDrop's window is up (#2563).
enum ShelfShareSendTests {
    /// The rest of the island state `airDropDidFinish` reads. The page's own
    /// properties (`expanded`, `selected`, `showingSections`, `showingCommandBar`,
    /// `showingAppPanel`, `selectedMetric`), `showsFilesPage` and the
    /// `keepsSurfaceOnClick` hold are the island's, observers included.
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
        // The island's Share button and its tiles' right-click menu both start island sends.
        do {
            let sends = ShelfShareSends()
            let button = ShelfShareSend(origin: .island)
            let menu = ShelfShareSend(origin: .island)
            suite.expect(sends.begin(button) && sends.holdsIsland,
                         "an AirDrop send from the island's Share button holds the island open")
            suite.expect(sends.begin(menu), "a send from a tile's right-click menu in the island is kept too")
            suite.expect(!sends.finish(button) && sends.holdsIsland,
                         "one of two sends ending leaves the island held for the other")
            suite.expect(sends.finish(menu) && !sends.holdsIsland,
                         "the last island send ending lets the island close")
            suite.expect(!sends.finish(menu), "a send that already reported does not close the island twice")
        }

        // The standalone shelf, the screenshot editor and the screenshot preview.
        do {
            let sends = ShelfShareSends()
            let outside = ShelfShareSend(origin: .elsewhere)
            suite.expect(!sends.begin(outside) && !sends.holdsIsland,
                         "a send started outside the island does not hold it open")
            suite.expect(!sends.finish(outside), "a send started outside the island never closes it")
            let island = ShelfShareSend(origin: .island)
            sends.begin(island)
            suite.expect(!sends.finish(outside) && sends.holdsIsland,
                         "a send from outside ending leaves an island send running")
        }

        // A late report after the island was closed and opened again.
        do {
            let sends = ShelfShareSends()
            let first = ShelfShareSend(origin: .island)
            sends.begin(first)
            sends.forgetAll()
            suite.expect(!sends.holdsIsland, "forgetting the island's sends leaves none holding it")
            let second = ShelfShareSend(origin: .island)
            sends.begin(second)
            suite.expect(!sends.finish(first) && sends.holdsIsland,
                         "a forgotten send reporting late leaves the newer send running")
            suite.expect(!sends.finish(first), "a forgotten send reporting late does not close the reopened island")
            suite.expect(sends.finish(second), "the newer send still closes the island when it ends")
        }

        // Only the list of sends is tested here: nothing else keeps a send
        // alive once its presenter has gone with a rebuilt tile, since the
        // sharing service holds the send's delegate only weakly.
        do {
            let sends = ShelfShareSends()
            weak var running: ShelfShareSend?
            do {
                let send = ShelfShareSend(origin: .island)
                running = send
                sends.begin(send)
            }
            suite.expect(running != nil,
                         "a kept send stays alive with nothing else holding it")
            if let running {
                suite.expect(sends.finish(running), "a send nothing else holds still closes the island when it ends")
            }
            suite.expect(running == nil, "a send is let go once it has reported")
        }

        do {
            let sends = ShelfShareSends()
            let send = ShelfShareSend(origin: .island)
            suite.expect(sends.begin(send) && !sends.begin(send) && sends.active.count == 1,
                         "the same send is kept once")
        }

        /// The island open on its Files page, as it is when a send starts there.
        func filesPage() -> Service {
            let service = Service()
            service.expanded = true
            service.selected = .files
            return service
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

        // A send belongs to the Files page that opened its picker. Only the
        // page's property changes run here; nothing calls the forgetting directly.
        let shared = ShelfShareSends.shared
        defer { shared.forgetAll() }
        func pageChanged(_ change: (Service) -> Void) -> Bool {
            shared.forgetAll()
            let service = filesPage()
            shared.begin(ShelfShareSend(origin: .island))
            change(service)
            return shared.holdsIsland
        }
        // The review's scenario end to end: a send left by a closed page reports
        // late, after the page was opened again and started a second send.
        do {
            shared.forgetAll()
            let island = filesPage()
            let first = ShelfShareSend(origin: .island)
            shared.begin(first)
            island.expanded = false
            island.expanded = true
            island.selected = .files
            let second = ShelfShareSend(origin: .island)
            shared.begin(second)
            if shared.finish(first) { island.airDropDidFinish() }
            suite.expect(shared.holdsIsland && island.collapses == 0,
                         "a send from before the island closed reports late without ending the reopened page's send or closing it")
            if shared.finish(second) { island.airDropDidFinish() }
            suite.expect(!shared.holdsIsland && island.collapses == 1,
                         "the reopened page's own send still closes it when it ends")
        }

        suite.expect(pageChanged { _ in }, "a send stays while the Files page that opened it is up")
        suite.expect(pageChanged { $0.expanded = true; $0.selected = .files },
                     "the Files page opened again over itself keeps its send")
        suite.expect(!pageChanged { $0.expanded = false },
                     "closing the island by any route forgets its send, so a later Files page is not held")
        suite.expect(!pageChanged { $0.selected = .calendar },
                     "moving to another page forgets the Files page's send")
        suite.expect(!pageChanged { $0.showingSections = true },
                     "opening the page gallery forgets the Files page's send")
        suite.expect(!pageChanged { $0.showingCommandBar = true },
                     "opening the command bar over Files forgets its send, so the bar is not held")
        suite.expect(!pageChanged { $0.showingAppPanel = true },
                     "opening an app panel over Files forgets its send")
        suite.expect(!pageChanged { $0.selectedMetric = .cpu },
                     "opening a metric over Files forgets its send")
    }
}
