// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The shipped close paths of the hover panel and a pinned panel, run against
/// doubles whose all-desktop lookup answers only when the test says so: a
/// lookup started in one preview session must never act in a later one.
enum DockPreviewCloseSessionTests {
    struct SwitcherItem: Equatable {
        let windowID: CGWindowID?
        let pid: pid_t
    }

    /// Records each close the shipped path asks for, decided as it ships.
    final class Recorder {
        var actions: [DockPreviewCloseAction] = []
        var pending: [([CGWindowID]) -> Void] = []

        func perform(windowID: CGWindowID, quitAppOnClose: Bool,
                     quitOnLastWindowOnly: Bool, appWindowIDs: [CGWindowID]) {
            actions.append(DockPreviewSupport.closeAction(quitAppOnClose: quitAppOnClose,
                                                          quitOnLastWindowOnly: quitOnLastWindowOnly,
                                                          selectedWindowID: windowID,
                                                          appWindowIDs: appWindowIDs))
        }

        func answerLookups(_ ids: [CGWindowID]) {
            let lookups = pending
            pending = []
            lookups.forEach { $0(ids) }
        }
    }

    final class Service {
        typealias SwitcherItem = DockPreviewCloseSessionTests.SwitcherItem
        let recorder = Recorder()
        var lastWindowMode = true
        var isVisible = true
        var windows: [SwitcherItem] = []
        var appWindowIDs: [CGWindowID] = []
        var previewSessionGeneration = 0

        /// What beginSession and tearDownVisuals do to the session marker.
        func dismissAndReopen(showing items: [SwitcherItem]) {
            isVisible = false
            windows = []
            previewSessionGeneration &+= 1
            isVisible = true
            windows = items
            previewSessionGeneration &+= 1
        }

        func dockPreviewQuitsOnLastWindowOnly() -> Bool { lastWindowMode }

        func lookUpDockPreviewAppWindowIDs(for pid: pid_t,
                                           completion: @escaping ([CGWindowID]) -> Void) {
            recorder.pending.append(completion)
        }

        func performClose(_ item: SwitcherItem, windowID: CGWindowID, quitAppOnClose: Bool,
                          quitOnLastWindowOnly: Bool, appWindowIDs: [CGWindowID]) {
            recorder.perform(windowID: windowID, quitAppOnClose: quitAppOnClose,
                             quitOnLastWindowOnly: quitOnLastWindowOnly, appWindowIDs: appWindowIDs)
        }
    }

    final class PinnedPanel {
        typealias SwitcherItem = DockPreviewCloseSessionTests.SwitcherItem
        let recorder = Recorder()
        let id = UUID()
        var windows: [SwitcherItem] = []
        var appWindowIDs: [CGWindowID] = []
        var previewSessionGeneration = 0
        var refreshTimer: Timer?
        var pendingMinimizeConfirmations: [CGWindowID: UUID] = [:]
        var previewCaptureTask: Task<Void, Never>?
        var closedPanels: [UUID] = []
        lazy var onClose: (UUID) -> Void = { [unowned self] in self.closedPanels.append($0) }

        func dockPreviewQuitsOnLastWindowOnly() -> Bool { true }

        func lookUpDockPreviewAppWindowIDs(for pid: pid_t,
                                           completion: @escaping ([CGWindowID]) -> Void) {
            recorder.pending.append(completion)
        }

        func performClose(_ item: SwitcherItem, windowID: CGWindowID, quitAppOnClose: Bool,
                          quitOnLastWindowOnly: Bool, appWindowIDs: [CGWindowID]) {
            recorder.perform(windowID: windowID, quitAppOnClose: quitAppOnClose,
                             quitOnLastWindowOnly: quitOnLastWindowOnly, appWindowIDs: appWindowIDs)
        }
    }

    static func run(_ suite: TestSuite) {
        let last = SwitcherItem(windowID: 1, pid: 42)

        let service = Service()
        service.windows = [last]
        service.close(last, quitAppOnClose: true)
        suite.expect(service.recorder.actions.isEmpty && service.recorder.pending.count == 1,
               "last-window mode waits for the all-desktop lookup before closing")
        service.recorder.answerLookups([1])
        suite.expect(service.recorder.actions == [.quitApp] && service.appWindowIDs == [1],
               "the session that asked quits when its window is the last one")

        service.recorder.actions = []
        service.close(last, quitAppOnClose: true)
        service.dismissAndReopen(showing: [last])
        service.recorder.answerLookups([1])
        suite.expect(service.recorder.actions.isEmpty,
               "a lookup from a dismissed preview cannot quit the app after it reopens for the same app")

        service.close(last, quitAppOnClose: true)
        service.isVisible = false
        service.recorder.answerLookups([1])
        suite.expect(service.recorder.actions.isEmpty,
               "a lookup that lands after the preview closed does nothing")

        service.isVisible = true
        service.lastWindowMode = false
        service.close(last, quitAppOnClose: true)
        suite.expect(service.recorder.actions == [.quitApp] && service.recorder.pending.isEmpty,
               "without last-window mode × quits at once, with no lookup")

        let pinned = PinnedPanel()
        pinned.windows = [last]
        pinned.close(last, quitAppOnClose: true)
        pinned.recorder.answerLookups([1])
        suite.expect(pinned.recorder.actions == [.quitApp],
               "a pinned panel quits when its lookup finds only the selected window")

        pinned.recorder.actions = []
        pinned.close(last, quitAppOnClose: true)
        pinned.closePreviewPanel()
        pinned.recorder.answerLookups([1])
        suite.expect(pinned.recorder.actions.isEmpty && pinned.closedPanels == [pinned.id],
               "a lookup from a closed pinned panel cannot quit the app")
    }
}
