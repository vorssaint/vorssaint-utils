// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import SwiftUI
import VMStatisticsCompat
import os

enum ClipboardFeatureTests {
    /// Runs the production placement and geometry observers on panels that
    /// are never shown, with simulated visibility, screens and user events.
    final class PanelPlacementHost {
        struct Screen {
            static let pointerVisibleFrame = CGRect(x: 0, y: 25, width: 1512, height: 920)
            static var screens = [Screen(visibleFrame: pointerVisibleFrame)]
            let visibleFrame: CGRect
        }
        final class Panel: NSPanel {
            var shown = false
            override var isVisible: Bool { shown }
            override var screen: AppKit.NSScreen? { nil }
            override func constrainFrameRect(_ frameRect: NSRect, to screen: AppKit.NSScreen?) -> NSRect {
                frameRect
            }
        }
        typealias NSScreen = Screen
        enum UserDefaults {
            static let name = "com.vorssaint.tests.clipboard-panel"
            static let standard = Foundation.UserDefaults(suiteName: name)!
        }
        var quickLayout = ClipboardHistoryLayout.cards
        var quickShelfEdge = ClipboardShelfEdge.bottom
        var quickShelfClick = ClipboardShelfClick.select
        var quickPreviewPresented = false
        var adjustingPanelFrame = false
        var panelResizeObserver: NSObjectProtocol?
        var panelMoveObserver: NSObjectProtocol?

        deinit {
            if let panelResizeObserver { NotificationCenter.default.removeObserver(panelResizeObserver) }
            if let panelMoveObserver { NotificationCenter.default.removeObserver(panelMoveObserver) }
        }
    }

    /// Runs the production `pasteIntoPreviousApp` with a target app, the
    /// Accessibility grant, the beep and the paste all recorded as events.
    final class QuickPasteHost {
        final class App {
            let isTerminated: Bool
            let bundleIdentifier: String?
            let processIdentifier: Int32
            init(isTerminated: Bool, bundleIdentifier: String? = "com.example.writer",
                 processIdentifier: Int32 = 501) {
                self.isTerminated = isTerminated
                self.bundleIdentifier = bundleIdentifier
                self.processIdentifier = processIdentifier
            }
            var isActive: Bool { host?.frontmost?.processIdentifier == processIdentifier }
            func activate(options: [Int]) {
                host?.events.append("activate")
                host?.frontmost = self
            }
        }
        typealias NSRunningApplication = App
        final class Workspace {
            static let shared = Workspace()
            var frontmostApplication: App? { host?.frontmost }
        }
        typealias NSWorkspace = Workspace
        final class Panel {
            var isVisible = false
            var isKeyWindow = false
        }
        var NSApp: QuickPasteHost { self }
        var keyWindow: Panel?
        enum Sound {
            static func beep() { host?.events.append("beep") }
        }
        typealias NSSound = Sound
        final class Access {
            static let shared = Access()
            func requestAccessibility() { host?.events.append("prompt") }
        }
        typealias Permissions = Access
        final class Queue {
            static let main = Queue()
            func asyncAfter(deadline: DispatchTime, execute work: @escaping () -> Void) {
                if host?.holdsDelayedWork == true { host?.delayedWork.append(work) } else { work() }
            }
        }
        typealias DispatchQueue = Queue
        static var host: QuickPasteHost?
        var events: [String] = []
        var trusted = true
        var promptedForAccessibility = false
        var quickLayout = ClipboardHistoryLayout.list
        var shelfIsClosing = false
        var shelfCloseCompletion: (() -> Void)?
        let shelfPasteSession = OSAllocatedUnfairLock(initialState: UUID())
        let pasteStack = OSAllocatedUnfairLock(initialState: ClipboardPasteStack())
        var quickWindowPresentationID: UUID {
            get { shelfPasteSession.withLock { $0 } }
            set { shelfPasteSession.withLock { $0 = newValue } }
        }
        var quickSelectionID: UUID?
        var quickSelectionIsVisible = false
        var quickBatchEntryIDs: Set<UUID> = []
        var filteredQuickEntries: [ClipboardHistoryEntry] = []
        var pasteTargetApp: App?
        var copiedCardIDs: [UUID] = []
        var copyInFlight = false
        var lastChangeCount = 0
        var latestPasteboardEntry: ClipboardHistoryEntry?

        func hideHistoryWindow(afterClosing completion: (() -> Void)? = nil) {
            if quickLayout == .cards, panel?.isVisible == true {
                shelfIsClosing = true
                shelfCloseCompletion = completion
            } else {
                panel?.isVisible = false
                completion?()
            }
        }

        func finishClosingShelf() {
            panel?.isVisible = false
            shelfIsClosing = false
            let completion = shelfCloseCompletion
            shelfCloseCompletion = nil
            completion?()
        }

        func clearQuickBatchSelection() { quickBatchEntryIDs = [] }
        func touch(_ ids: [UUID]) { copiedCardIDs.append(contentsOf: ids) }
        static func plannedWrite(for entries: [ClipboardHistoryEntry]) -> ClipboardHistoryWrite? {
            entries.first.map { .text($0.text) }
        }

        struct UserDefaults {
            static let standard = UserDefaults()
            func bool(forKey key: String) -> Bool { false }
        }

        final class Pasteboard: ClipboardHistoryPasteboard {
            static var general: Pasteboard { host!.pasteboard }
            private(set) var changeCount = 0
            private(set) var text: String?

            func clearContents() -> Int {
                changeCount += 1
                text = nil
                return changeCount
            }

            func setString(_ string: String, forType type: AppKit.NSPasteboard.PasteboardType) -> Bool {
                text = string
                return true
            }

            func setData(_ data: Data?, forType type: AppKit.NSPasteboard.PasteboardType) -> Bool { false }
            func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool { false }
        }
        typealias NSPasteboard = Pasteboard

        final class PasteboardLane {
            static let shared = PasteboardLane()

            func async<T>(timeout: TimeInterval, _ work: @escaping (() -> Bool) -> T?,
                          then completion: @escaping (T?) -> Void,
                          didFinish: @escaping (T?) -> Void = { _ in }) {
                let run = {
                    let result = work { false }
                    didFinish(result)
                    completion(result)
                }
                if host?.holdsPasteboardWork == true {
                    host?.pasteboardWork.append(run)
                } else {
                    run()
                }
            }
        }
        typealias GeneralPasteboardAccess = PasteboardLane
        static let pasteboardTimeout: TimeInterval = 5
        let pasteboard = Pasteboard()
        var holdsPasteboardWork = false
        var pasteboardWork: [() -> Void] = []

        func runPasteboardWork() {
            let work = pasteboardWork
            pasteboardWork = []
            work.forEach { $0() }
        }

        func setClipboard(_ text: String) {
            _ = pasteboard.clearContents()
            _ = pasteboard.setString(text, forType: .string)
        }

        var panel: Panel? = Panel()
        var frontmost: App?
        /// Holds the 120 ms wait before Command-V, so a test can act inside it.
        var holdsDelayedWork = false
        var delayedWork: [() -> Void] = []
        func runDelayedWork() {
            let work = delayedWork
            delayedWork = []
            work.forEach { $0() }
        }
        init() {
            Self.host = self
            lastChangeCount = pasteboard.changeCount
        }

        func paste(_ app: App?) {
            frontmost = app
            pasteIntoPreviousApp(app, presentation: quickWindowPresentationID, changeCount: pasteboard.changeCount)
        }

        func AXIsProcessTrusted() -> Bool { trusted }
        func finishPasteStackRequest(_ request: ClipboardPasteStack.Request?) {
            if request != nil { events.append("stack request ended") }
        }
        var pasteTargetPIDs: [pid_t] = []
        @discardableResult
        static func postPasteShortcut(to pid: pid_t) -> Bool {
            host?.pasteTargetPIDs.append(pid)
            host?.events.append("paste")
            return true
        }
    }

    /// Runs the production source check against the apps that came to the
    /// front since the last look.
    final class SourceHost {
        var historyIsRunning = true
        var candidates: Set<String> = []
        var lookup: Set<String> = []
        var historyPanelWasKey = false
        let ownBundleID: String? = "com.vorssaint.utils"
        static var front: String?
        static func frontmostBundleID() -> String? { front }
    }

    /// Runs the production link cleaning poll against a private pasteboard
    /// standing in for the general one.
    enum URLCleanerHost {
        enum NSPasteboard { static let general = AppKit.NSPasteboard.withUniqueName() }
        final class PollToken { let isCancelled = false }
        struct PollResult {
            let changeCount: Int
            let cleaned: URLCleaning.Result?
        }
        static let urlType = AppKit.NSPasteboard.PasteboardType("public.url")
        static let rules = URLCleaning.Rules.none
    }

    private static func panelGeometryPersistence(_ suite: TestSuite) {
        let defaults = PanelPlacementHost.UserDefaults.standard
        let screen = PanelPlacementHost.Screen.pointerVisibleFrame
        let screens = PanelPlacementHost.Screen.screens
        defaults.removePersistentDomain(forName: PanelPlacementHost.UserDefaults.name)
        defer {
            defaults.removePersistentDomain(forName: PanelPlacementHost.UserDefaults.name)
            PanelPlacementHost.Screen.screens = screens
        }
        let host = PanelPlacementHost()
        let panel = PanelPlacementHost.Panel(contentRect: .zero,
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        defer {
            panel.shown = false
            panel.close()
        }
        host.quickLayout = .list
        host.observePanelGeometry(panel)

        func notify(_ name: Notification.Name) {
            NotificationCenter.default.post(name: name, object: panel)
        }
        func savedFrame() -> NSRect {
            NSRect(x: defaults.double(forKey: DefaultsKey.clipboardHistoryWindowX),
                   y: defaults.double(forKey: DefaultsKey.clipboardHistoryWindowY),
                   width: defaults.double(forKey: DefaultsKey.clipboardHistoryWindowWidth),
                   height: defaults.double(forKey: DefaultsKey.clipboardHistoryWindowHeight))
        }
        func reopen() {
            panel.shown = false
            host.position(panel)
            panel.shown = true
        }
        func finishResize(to frame: NSRect) {
            // Stage the final frame without a move callback. Only the real
            // live-resize observer may persist it, as on a left/bottom resize.
            panel.shown = false
            panel.setFrame(frame, display: false)
            panel.shown = true
            notify(NSWindow.didEndLiveResizeNotification)
        }

        finishResize(to: NSRect(x: 300, y: 300, width: 700, height: 500))
        panel.setFrameOrigin(NSPoint(x: 350, y: 300))
        notify(NSWindow.didMoveNotification)
        reopen()
        suite.expect(panel.frame == NSRect(x: 350, y: 300, width: 700, height: 500),
                     "a user move is saved by the production observer and restored on reopening")
        for (edge, frame) in [
            ("left", NSRect(x: 300, y: 300, width: 750, height: 500)),
            ("bottom", NSRect(x: 300, y: 250, width: 750, height: 550)),
            ("bottom left", NSRect(x: 250, y: 200, width: 800, height: 600)),
        ] {
            finishResize(to: frame)
            suite.expect(savedFrame() == frame,
                         "finishing a \(edge) resize saves the new origin along with its size")
            reopen()
            suite.expect(panel.frame == frame,
                         "closing and reopening after a \(edge) resize preserves the whole frame")
        }

        let compact = savedFrame()
        host.adjustingPanelFrame = true
        panel.setFrame(NSRect(x: 100, y: 150, width: 900, height: 650), display: false)
        notify(NSWindow.didMoveNotification)
        notify(NSWindow.didEndLiveResizeNotification)
        host.adjustingPanelFrame = false
        suite.expect(savedFrame() == compact,
                     "automatic frame changes cannot overwrite either chosen position or size")
        host.position(panel)
        suite.expect(savedFrame() == compact && !host.adjustingPanelFrame,
                     "automatic placement retains the saved frame and releases its guard")

        host.quickPreviewPresented = true
        host.resize(panel, to: host.preferredPanelSize(visibleFrame: screen),
                    around: panel.frame, animated: false)
        suite.expect(savedFrame() == compact && !host.adjustingPanelFrame,
                     "opening the preview does not save its automatic enlargement or movement")
        let previewFrame = NSRect(x: 80, y: 140, width: 1100, height: 700)
        finishResize(to: previewFrame)
        suite.expect(savedFrame() == NSRect(x: 80, y: 140, width: 820, height: 620),
                     "a user resize with preview saves its actual origin and compact dimensions")
        reopen()
        suite.expect(panel.frame == previewFrame,
                     "reopening with preview restores the final user resize without adding its size twice")
        let chosen = savedFrame()
        host.quickPreviewPresented = false
        host.resize(panel, to: host.preferredPanelSize(visibleFrame: screen),
                    around: panel.frame, animated: false)
        suite.expect(savedFrame() == chosen,
                     "closing the preview does not replace the chosen geometry")
        host.quickLayout = .cards
        host.position(panel)
        panel.setFrameOrigin(NSPoint(x: 25, y: 50))
        notify(NSWindow.didMoveNotification)
        notify(NSWindow.didEndLiveResizeNotification)
        suite.expect(savedFrame() == chosen,
                     "card placement, movement and resize notifications leave the list geometry intact")
        host.quickLayout = .list
        reopen()
        suite.expect(panel.frame == chosen, "returning from the cards restores the list's chosen frame")

        panel.shown = false
        panel.setFrame(NSRect(x: 150, y: 150, width: 900, height: 700), display: false)
        notify(NSWindow.didMoveNotification)
        notify(NSWindow.didEndLiveResizeNotification)
        suite.expect(savedFrame() == chosen, "hidden panel callbacks cannot replace the chosen geometry")
        reopen()
        suite.expect(panel.frame == chosen, "reopening ignores movements of the hidden panel")

        let otherScreen = NSRect(x: -1440, y: 0, width: 1440, height: 900)
        PanelPlacementHost.Screen.screens.append(.init(visibleFrame: otherScreen))
        panel.setFrameOrigin(NSPoint(x: -1100, y: 180))
        notify(NSWindow.didMoveNotification)
        let otherFrame = savedFrame()
        reopen()
        suite.expect(panel.frame == otherFrame && otherScreen.contains(panel.frame),
                     "a saved move restores on the other display while the pointer stays on the first")
        PanelPlacementHost.Screen.screens = screens
        reopen()
        let fallback = panel.frame
        suite.expect(screen.contains(fallback) && abs(fallback.midX - screen.midX) < 1
                     && savedFrame() == otherFrame,
                     "disconnecting the saved display falls back without replacing the user's position")
        for invalid in [Double.infinity, -Double.infinity, Double.nan] {
            defaults.set(invalid, forKey: DefaultsKey.clipboardHistoryWindowX)
            reopen()
            suite.expect(panel.frame == fallback, "a non-finite saved origin uses the default placement")
        }
        defaults.set(200.0, forKey: DefaultsKey.clipboardHistoryWindowX)
        defaults.removeObject(forKey: DefaultsKey.clipboardHistoryWindowY)
        reopen()
        suite.expect(panel.frame == fallback, "a partially saved origin uses the default placement")
    }

    private static func cardClicks(_ suite: TestSuite) {
        let host = QuickPasteHost()
        host.quickLayout = .cards
        host.panel?.isVisible = true
        let target = QuickPasteHost.App(isTerminated: false)
        host.frontmost = target
        host.pasteTargetApp = target
        let selected = ClipboardHistoryEntry(text: "Selected")
        let clicked = ClipboardHistoryEntry(text: "Clicked")
        host.filteredQuickEntries = [selected, clicked]
        host.activateQuickCard(selected, selectingOnly: true)
        suite.expect(host.quickSelectionID == selected.id && host.quickSelectionIsVisible
                     && host.copiedCardIDs.isEmpty && !host.shelfIsClosing,
                     "a modified card click highlights the item and keeps the history open")

        host.activateQuickCard(clicked, selectingOnly: false)
        suite.expect(host.copiedCardIDs == [clicked.id] && host.shelfIsClosing && host.pasteTargetPIDs.isEmpty,
                     "one plain click copies the clicked card and waits for the shelf to close before pasting")
        host.activateQuickCard(selected, selectingOnly: false)
        host.finishClosingShelf()
        host.finishClosingShelf()
        suite.expect(host.copiedCardIDs == [clicked.id] && host.pasteTargetPIDs == [target.processIdentifier],
                     "another click during dismissal cannot replace the pending paste or paste twice")

        host.quickWindowPresentationID = UUID()
        host.panel?.isVisible = true
        host.pasteTargetApp = target
        host.activateQuickCard(selected, selectingOnly: false)
        host.finishClosingShelf()
        suite.expect(host.copiedCardIDs == [clicked.id, selected.id]
                     && host.pasteTargetPIDs == [target.processIdentifier, target.processIdentifier],
                     "a new presentation accepts a fresh single-click paste")
    }

    private static func queuedCardWrite(_ suite: TestSuite) {
        for newCopy in [nil, "New copy while the shelf closes"] as [String?] {
            let host = QuickPasteHost()
            host.quickLayout = .cards
            host.panel?.isVisible = true
            let target = QuickPasteHost.App(isTerminated: false)
            host.frontmost = target
            host.pasteTargetApp = target
            host.setClipboard("Copy seen before the pick")
            host.lastChangeCount = host.pasteboard.changeCount
            host.holdsPasteboardWork = true
            let card = ClipboardHistoryEntry(text: "Saved card")
            host.filteredQuickEntries = [card]

            host.activateQuickCard(card, selectingOnly: false)
            suite.expect(host.pasteboardWork.count == 1 && host.shelfIsClosing && host.pasteTargetPIDs.isEmpty,
                         "a shelf pick queues its clipboard write while the shelf is closing")
            if let newCopy { host.setClipboard(newCopy) }
            let generationBeforeWrite = host.pasteboard.changeCount
            host.finishClosingShelf()
            host.holdsPasteboardWork = false
            host.runPasteboardWork()

            if let newCopy {
                suite.expect(host.pasteboard.changeCount == generationBeforeWrite
                             && host.pasteboard.text == newCopy,
                             "a queued card write leaves a newer copy and its generation intact")
                suite.expect(host.pasteTargetPIDs.isEmpty, "a queued card write superseded by a copy sends no paste")
            } else {
                suite.expect(host.pasteboard.text == card.text
                             && host.pasteTargetPIDs == [target.processIdentifier],
                             "a queued card write with no intervening copy pastes the selected card once")
            }
        }
    }

    private static func pasteStack(_ suite: TestSuite) {
        let first = UUID()
        let removed = UUID()
        let last = UUID()
        var stack = ClipboardPasteStack()
        stack.append([first, removed])
        stack.append([removed, last])
        guard let failing = stack.beginPaste() else {
            suite.expect(false, "a stack with items can start a paste")
            return
        }
        suite.expect(failing.entryID == first && stack.count == 3 && stack.beginPaste() == nil,
                     "a stack keeps queue order and accepts one request at a time")
        suite.expect(stack.status.hasPendingPaste, "Paste Next remains unavailable until the pending request finishes")
        suite.expect(!stack.post(failing) { false }, "a failed shortcut cannot consume a clip")
        stack.finishPaste(failing)
        suite.expect(!stack.status.hasPendingPaste && stack.status.count == 3,
                     "completing a failed request restores availability without advancing the stack")
        guard let retry = stack.beginPaste() else {
            suite.expect(false, "a failed paste can be retried")
            return
        }
        suite.expect(retry.entryID == first && stack.post(retry) { true } && stack.count == 2,
                     "retry pastes the original first clip and advances once")
        guard let deleted = stack.beginPaste() else {
            suite.expect(false, "successful paste leaves the rest of the stack ready")
            return
        }
        stack.prune(keeping: [last])
        suite.expect(deleted.entryID == removed && !stack.post(deleted) { true } && stack.count == 1,
                     "deleting a clip removes it from the queue and cancels its pending paste")

        let previous = stack.beginPaste()
        stack.clear()
        stack.append([last])
        guard let previous, let current = stack.beginPaste() else {
            suite.expect(false, "clearing the stack allows the same clip in a new stack")
            return
        }
        stack.finishPaste(previous)
        suite.expect(current.entryID == last && !stack.post(previous) { true }
                     && stack.post(current) { true } && stack.count == 0,
                     "a cleared request cannot post or interrupt a new request for the same clip")
    }

    static func run(_ suite: TestSuite) {
        pasteStack(suite)
        ClipboardSensitiveTextPreferenceTests.run(suite)
        cardClicks(suite)
        queuedCardWrite(suite)
        ClipboardPreviewContract.run(suite)
        ClipboardCaptureRestoreTests.run(suite)
        let source = SourceHost()
        func sourceCheck(declared: String? = nil, remote: Bool = false,
                         panelIsKey: Bool = false, panelClosing: Bool = false)
            -> (excluded: Bool, bundleID: String?, fromHistoryPanel: Bool) {
            source.sourceSinceLastCheck(declared: declared, remote: remote,
                                        historyPanelIsKey: panelIsKey, historyPanelClosing: panelClosing)
        }
        source.candidates = ["com.apple.Safari"]
        let single = sourceCheck()
        suite.expect(single.bundleID == "com.apple.Safari" && !single.excluded,
                     "a copy made while one app held the front records that app")
        source.candidates = ["com.apple.Safari", "com.apple.Notes"]
        suite.expect(sourceCheck().bundleID == nil,
                     "a copy made while two apps took turns in front records no app rather than a guess")
        SourceHost.front = "com.apple.Notes"
        source.candidates = []
        _ = sourceCheck()
        suite.expect(sourceCheck().bundleID == "com.apple.Notes",
                     "the next check starts from the app in front")
        source.lookup = ["com.example.skipped"]
        source.candidates = ["com.example.skipped"]
        suite.expect(sourceCheck().excluded, "a copy from a skipped app is still left out")
        source.candidates = ["com.example.front"]
        let declaredSkipped = sourceCheck(declared: "com.example.skipped")
        suite.expect(declaredSkipped.excluded,
                     "a copy whose pasteboard names a skipped app is left out even when that app never held the front")
        source.candidates = ["com.example.front"]
        let declaredOther = sourceCheck(declared: "com.example.writer")
        suite.expect(!declaredOther.excluded && declaredOther.bundleID == "com.example.writer",
                     "a copy naming an app that is not skipped is still recorded under that app")
        source.lookup = []
        source.candidates = ["com.apple.Safari"]
        suite.expect(sourceCheck(declared: "com.vorssaint.utils").bundleID == nil,
                     "text Vorssaint copies itself, such as recognized text, is not credited to the app in front")
        source.candidates = ["com.apple.Safari"]
        suite.expect(sourceCheck(declared: "com.apple.Notes").bundleID == "com.apple.Notes",
                     "an app that names itself on the pasteboard is believed over the app in front")
        source.candidates = ["com.example.front"]
        let emptyMark = sourceCheck(declared: "")
        source.candidates = ["com.example.front"]
        let blankMark = sourceCheck(declared: " \n")
        source.candidates = ["com.example.front"]
        let oversizedMark = sourceCheck(declared: String(repeating: "a", count: 256))
        suite.expect(emptyMark.bundleID == "com.example.front" && blankMark.bundleID == "com.example.front"
                     && oversizedMark.bundleID == "com.example.front",
                     "an empty or oversized source mark names no app and leaves the guess to the app in front")
        source.candidates = ["com.example.front"]
        let remoteCopy = sourceCheck(remote: true)
        source.candidates = ["com.example.front"]
        let remoteNamed = sourceCheck(declared: "com.example.writer", remote: true)
        suite.expect(remoteCopy.bundleID == nil && !remoteCopy.excluded && remoteNamed.bundleID == nil,
                     "a copy that came from another device is recorded without naming an app on this Mac")
        source.candidates = ["com.example.front"]
        let panelCopy = sourceCheck(panelIsKey: true)
        suite.expect(panelCopy.bundleID == nil && panelCopy.fromHistoryPanel && !panelCopy.excluded,
                     "a copy made in the history's own panel is not credited to the app behind it")
        source.candidates = ["com.example.front"]
        let closingPanelCopy = sourceCheck(panelIsKey: true, panelClosing: true)
        suite.expect(closingPanelCopy.bundleID == nil && closingPanelCopy.fromHistoryPanel,
                     "a copy made in the panel just before it closed still counts as the panel's")
        source.candidates = ["com.example.front"]
        let afterClosing = sourceCheck()
        suite.expect(afterClosing.bundleID == "com.example.front" && !afterClosing.fromHistoryPanel,
                     "a copy made in the app behind right after the panel closed is credited to that app")
        source.candidates = ["com.example.front"]
        _ = sourceCheck(panelIsKey: true)
        source.candidates = ["com.example.front"]
        let missedClosing = sourceCheck()
        suite.expect(missedClosing.bundleID == nil && missedClosing.fromHistoryPanel,
                     "when the panel closed without its own check, the first check after still counts as the panel's")
        source.candidates = ["com.example.front"]
        let afterPanel = sourceCheck()
        suite.expect(afterPanel.bundleID == "com.example.front" && !afterPanel.fromHistoryPanel,
                     "once the panel is gone the app in front is credited again")
        source.candidates = ["com.example.front"]
        let namedInPanel = sourceCheck(declared: "com.example.writer", panelIsKey: true)
        suite.expect(namedInPanel.bundleID == "com.example.writer" && !namedInPanel.fromHistoryPanel,
                     "an app that names itself is believed even while the panel holds the keys")
        source.historyIsRunning = false
        source.candidates = ["com.apple.Safari"]
        suite.expect(sourceCheck() == (false, nil, false), "nothing is named while the history is off")
        // The link cleaner rewrites a copy in place; the app it named stays.
        let cleanerBoard = URLCleanerHost.NSPasteboard.general
        cleanerBoard.clearContents()
        cleanerBoard.setString("com.example.reader", forType: .source)
        cleanerBoard.setString("https://example.com/path?utm_source=news&id=42", forType: .string)
        let signedRewrite = URLCleanerHost.pollPasteboard(sinceChangeCount: -1, token: URLCleanerHost.PollToken())
        suite.expect(signedRewrite?.cleaned?.url == "https://example.com/path?id=42"
                     && cleanerBoard.string(forType: .string) == "https://example.com/path?id=42"
                     && cleanerBoard.string(forType: .source) == "com.example.reader",
                     "the link cleaner's rewrite keeps the app the copy named as its source")
        cleanerBoard.clearContents()
        cleanerBoard.setString("https://example.com/path?utm_source=news&id=42", forType: .string)
        let unsignedRewrite = URLCleanerHost.pollPasteboard(sinceChangeCount: -1, token: URLCleanerHost.PollToken())
        suite.expect(unsignedRewrite?.cleaned != nil
                     && cleanerBoard.string(forType: .string) == "https://example.com/path?id=42"
                     && cleanerBoard.string(forType: .source) == nil,
                     "a rewritten copy that named no app gains no mark, so the app that copied it is still credited")
        URLCleanerMetadataTests.run(suite)
        cleanerBoard.releaseGlobally()
        func expectEqual(_ actual: String, _ expected: String, _ label: String,
                         file: StaticString = #filePath, line: UInt = #line) {
            suite.expect(actual == expected, "\(label): got \(actual), expected \(expected)",
                         file: file, line: line)
        }
        func expectFormat(_ format: String, _ expected: [String], _ label: String,
                          file: StaticString = #filePath, line: UInt = #line) {
            let actual = TestFormat.parse(format)?.conversions ?? ["invalid format"]
            suite.expect(actual == expected, "\(label): got \(actual), expected \(expected)",
                         file: file, line: line)
        }
        // MARK: Clipboard history search

        let clipboardCandidates = [
            ClipboardHistorySearchCandidate(index: 0, text: "Deploy checklist final", isPinned: false),
            ClipboardHistorySearchCandidate(index: 1, text: "Token cleanup note", isPinned: true),
            ClipboardHistorySearchCandidate(index: 2, text: "Final database deploy plan", isPinned: false),
            ClipboardHistorySearchCandidate(index: 3, text: "Reunião com João", isPinned: false),
        ]
        suite.expect(ClipboardHistorySearch.matches("Reunião com João", query: "reuniao joao"),
               "clipboard search ignores case and accents")
        suite.expect(ClipboardHistorySearch.rankedIndexes(candidates: clipboardCandidates,
                                                    matching: "deploy final") == [0, 2],
               "clipboard search matches multiple words in any order and ranks prefix matches first")
        suite.expect(ClipboardHistorySearch.rankedIndexes(candidates: clipboardCandidates,
                                                    matching: "cleanup token") == [1],
               "clipboard search matches pinned entries with reordered query terms")
        suite.expect(ClipboardHistorySearch.rankedIndexes(candidates: clipboardCandidates,
                                                    matching: "missing") == [],
               "clipboard search returns no results for unmatched terms")

        // MARK: Clipboard JSON preview

        let copiedJSON = #"{"b":1.50,"a":[1e3,{},[ ]],"s":"x, {y}: \"z\"","n":null}"#
        let laidOut = #"""
        {
          "b": 1.50,
          "a": [
            1e3,
            {},
            []
          ],
          "s": "x, {y}: \"z\"",
          "n": null
        }
        """#
        expectEqual(ClipboardJSONFormat.pretty(copiedJSON) ?? "nil", laidOut,
                    "copied JSON is laid out with its key order, numbers and strings untouched")
        expectEqual(ClipboardJSONFormat.pretty(laidOut) ?? "nil", laidOut,
                    "laying out JSON twice changes nothing")
        suite.expect(ClipboardJSONFormat.pretty(#"{"a": }"#) == nil
                     && ClipboardJSONFormat.pretty("[1] is the first note") == nil
                     && ClipboardJSONFormat.pretty("42") == nil,
                     "text that is not a JSON object or array keeps its own layout")

        let escapedJSON = #"{"path":"C:\\","name":"café 日本","quote":["\\\"",1]}"#
        let escapedLaidOut = #"""
        {
          "path": "C:\\",
          "name": "café 日本",
          "quote": [
            "\\\"",
            1
          ]
        }
        """#
        expectEqual(ClipboardJSONFormat.pretty(escapedJSON) ?? "nil", escapedLaidOut,
                    "a backslash escaped right before a closing quote ends its string, non-ASCII text intact")

        // Where JSONSerialization takes a trailing comma, the layout keeps it
        // with no empty line before the bracket, whatever the input's breaks.
        let trailingComma = "{\r\n\t\"a\": 1,\r\n\t\"b\": [\r\n\t\t2,\t\r\n\t],\r\n}"
        let takesTrailingComma = (try? JSONSerialization.jsonObject(with: Data(trailingComma.utf8))) != nil
        expectEqual(ClipboardJSONFormat.pretty(trailingComma) ?? "nil",
                    takesTrailingComma ? "{\n  \"a\": 1,\n  \"b\": [\n    2,\n  ],\n}" : "nil",
                    "CRLF and tab layout with a trailing comma keeps the comma and leaves no empty line")

        // The limit counts bytes: two-byte letters just past it are too large
        // even though they are far fewer characters.
        let letters = (ClipboardJSONFormat.maxBytes - 4) / 2
        let atByteLimit = "[\"" + String(repeating: "\u{E9}", count: letters) + "\"]"
        let pastByteLimit = "[\"" + String(repeating: "\u{E9}", count: letters + 1) + "\"]"
        suite.expect(atByteLimit.utf8.count == ClipboardJSONFormat.maxBytes
                     && pastByteLimit.count < ClipboardJSONFormat.maxBytes,
                     "the byte limit fixtures sit at the limit in bytes and far under it in characters")
        suite.expect(ClipboardJSONFormat.pretty(atByteLimit) != nil,
                     "JSON right at the byte limit is still laid out")
        suite.expect(ClipboardJSONFormat.pretty(pastByteLimit) == nil,
                     "JSON past the byte limit keeps its own layout, however few characters it has")

        // Deep nesting indents every line again, so a small input can lay out
        // to many times its size.
        func nestedJSON(_ count: Int) -> String {
            String(repeating: "[", count: 64) + String(repeating: "1,", count: count) + "1"
                + String(repeating: "]", count: 64)
        }
        suite.expect(ClipboardJSONFormat.pretty(nestedJSON(4_000)) != nil,
                     "deeply nested JSON whose layout stays under the output bound is laid out")
        suite.expect(ClipboardJSONFormat.pretty(nestedJSON(12_000)) == nil,
                     "deeply nested JSON whose layout passes the output bound keeps its own layout")

        // MARK: Clipboard image text recognition

        suite.expect(ClipboardImageRecognition.decodeMaxPixelSize(width: 6_016, height: 3_384) == 6_016,
                     "a 6K screenshot is read at full size, as Screen OCR reads its capture")
        let scrollingSide = ClipboardImageRecognition.decodeMaxPixelSize(width: 3_024, height: 20_000)
        let scrollingPixels = Double(scrollingSide) * Double(scrollingSide) * 3_024 / 20_000
        suite.expect(scrollingPixels <= Double(ClipboardImageRecognition.maxPixels),
                     "a picture past the area bound is scaled down to it")
        suite.expect(scrollingPixels > 0.99 * Double(ClipboardImageRecognition.maxPixels),
                     "a picture past the area bound keeps nearly all of that area")
        suite.expect(ClipboardImageRecognition.scaledSize(width: 6_016, height: 3_384) == nil,
                     "a 6K capture in a screenshot preview is read whole")
        let longCaptureHeight = ScreenshotSupport.scrollingCaptureMaximumPixels / 3_000
        let longCapture = ClipboardImageRecognition.scaledSize(width: 3_000, height: longCaptureHeight)
        let longCapturePixels = (longCapture?.width ?? 0) * (longCapture?.height ?? 0)
        suite.expect(longCapture?.height == ClipboardImageRecognition.decodeMaxPixelSize(
                        width: 3_000, height: longCaptureHeight)
                     && longCapturePixels <= ClipboardImageRecognition.maxPixels
                     && Double(longCapturePixels) > 0.99 * Double(ClipboardImageRecognition.maxPixels),
                     "the largest scrolling capture in a preview is scaled to the area bound before recognition")

        // MARK: Clipboard history search tokens and highlight ranges

        suite.expect(ClipboardHistorySearch.searchTokens(for: "  deploy   final  ") == ["deploy", "final"],
                     "search tokens split query words and trim whitespace")
        suite.expect(ClipboardHistorySearch.searchTokens(for: "   ").isEmpty,
                     "search tokens for whitespace query is empty")
        suite.expect(ClipboardHistorySearch.searchTokens(for: "").isEmpty,
                     "search tokens for empty query is empty")

        // Exact substring match (e.g. searching "BC" inside "ABCD")
        let abcdRanges = ClipboardHistorySearch.highlightRanges(in: "ABCD", tokens: ["BC"])
        suite.expect(abcdRanges.count == 1 && "ABCD"[abcdRanges[0]] == "BC",
                     "highlight ranges finds exact substring")

        // Multi-token matches
        let deployRanges = ClipboardHistorySearch.highlightRanges(in: "Deploy checklist final", tokens: ["deploy", "final"])
        suite.expect(deployRanges.count == 2
                     && "Deploy checklist final"[deployRanges[0]] == "Deploy"
                     && "Deploy checklist final"[deployRanges[1]] == "final",
                     "highlight ranges finds multiple tokens in any order")

        // Case and accent folding (precomposed and decomposed)
        let accentRanges = ClipboardHistorySearch.highlightRanges(in: "Reunião com João", tokens: ["reuniao", "joao"])
        suite.expect(accentRanges.count == 2
                     && "Reunião com João"[accentRanges[0]] == "Reunião"
                     && "Reunião com João"[accentRanges[1]] == "João",
                     "highlight ranges folds accents and case")
        let decomposedText = "Reunia\u{0303}o"
        let decomposedRanges = ClipboardHistorySearch.highlightRanges(in: decomposedText, tokens: ["reuniao"])
        suite.expect(decomposedRanges.count == 1 && decomposedText[decomposedRanges[0]] == "Reunia\u{0303}o",
                     "highlight ranges folds decomposed accents")

        // German ß / ss matching
        let eszettRanges = ClipboardHistorySearch.highlightRanges(in: "Straße", tokens: ["strasse"])
        suite.expect(eszettRanges.count == 1 && "Straße"[eszettRanges[0]] == "Straße",
                     "highlight ranges matches German eszett with ss")

        // Emoji / grapheme clusters
        let emojiRanges = ClipboardHistorySearch.highlightRanges(in: "🚀 Launch satellite", tokens: ["launch"])
        suite.expect(emojiRanges.count == 1 && "🚀 Launch satellite"[emojiRanges[0]] == "Launch",
                     "highlight ranges handles emojis and grapheme clusters")

        // Overlapping tokens
        let overlapRanges = ClipboardHistorySearch.highlightRanges(in: "abc", tokens: ["ab", "bc"])
        suite.expect(overlapRanges.count == 2
                     && "abc"[overlapRanges[0]] == "ab"
                     && "abc"[overlapRanges[1]] == "bc",
                     "highlight ranges supports overlapping tokens")

        // Edge cases: token longer than text, empty text, empty token, non-matching
        suite.expect(ClipboardHistorySearch.highlightRanges(in: "hi", tokens: ["longerthanhi"]).isEmpty,
                     "highlight ranges returns empty for token longer than text")
        suite.expect(ClipboardHistorySearch.highlightRanges(in: "", tokens: ["test"]).isEmpty,
                     "highlight ranges returns empty for empty text")
        suite.expect(ClipboardHistorySearch.highlightRanges(in: "test", tokens: []).isEmpty,
                     "highlight ranges returns empty for empty tokens")
        suite.expect(ClipboardHistorySearch.highlightRanges(in: "test", tokens: ["", "  "]).isEmpty,
                     "highlight ranges ignores empty/whitespace tokens")
        suite.expect(ClipboardHistorySearch.highlightRanges(in: "test", tokens: ["nomatch"]).isEmpty,
                     "highlight ranges returns empty when no tokens match")

        // Only the matches change style, so the rest of a row keeps the font
        // and color modifiers of its text.
        typealias HighlightColor = AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute
        typealias HighlightFont = AttributeScopes.SwiftUIAttributes.FontAttribute
        let styled = SearchHighlightText.highlighted("Reunião com João", tokens: ["joao"], fontSize: 12)
        let styledRuns = styled.runs.map { (String(styled[$0.range].characters), $0[HighlightColor.self], $0[HighlightFont.self]) }
        suite.expect(styledRuns.count == 2
                     && styledRuns[0].0 == "Reunião com " && styledRuns[0].1 == nil && styledRuns[0].2 == nil
                     && styledRuns[1].0 == "João" && styledRuns[1].1 == Color.accentColor && styledRuns[1].2 != nil,
                     "a highlighted row styles only its matches and leaves the rest to its text's modifiers")
        let weightOnly = SearchHighlightText.highlighted("Reunião com João", tokens: ["joao"], fontSize: 12,
                                                         highlightColor: nil)
        suite.expect(weightOnly.runs.allSatisfy { $0[HighlightColor.self] == nil }
                     && weightOnly.runs.filter { $0[HighlightFont.self] != nil }.count == 1,
                     "without a highlight color a match keeps the text's color and changes only its weight")
        let longPreview = String(repeating: "release notes ", count: 100)
        let longStyled = SearchHighlightText.highlighted(longPreview, tokens: ["release"], fontSize: 12)
        suite.expect(SearchHighlightText.excerpt(longPreview).count == SearchHighlightText.visibleCharacters + 1
                     && SearchHighlightText.excerpt(longPreview).hasSuffix("…")
                     && SearchHighlightText.excerpt("short") == "short"
                     && longStyled.characters.count == SearchHighlightText.visibleCharacters + 1
                     && longStyled.runs.filter { $0[HighlightFont.self] != nil }.count == 36,
                     "a long preview is searched and styled only as far as a row can show")
        // MARK: Clipboard history search cache & ranking parity

        let sampleTexts = [
            "Deploy checklist final",
            "Token cleanup note",
            "Final database deploy plan",
            "Reunião com João",
            "Серверная конфигурация nginx",
            "İstanbul boğazı turu",
            "Lorem ipsum dolor sit amet",
            "Multi\nline\ttext\rwith  extra   whitespace",
            "Exact Match Only",
            "prefix matching candidate",
        ]
        var testEntries = sampleTexts.enumerated().map { index, text in
            ClipboardHistoryEntry(text: text, pinnedAt: index == 1 ? Date() : nil)
        }

        var searchCache = ClipboardHistorySearchCache()
        let initialCandidates = searchCache.candidates(for: testEntries, stamp: 1, imageLabel: "Image")
        suite.expect(searchCache.candidateCount == testEntries.count, "candidates populated")
        suite.expect(searchCache.cachedEntryCount == testEntries.count, "folded entries cached")
        let initialFoldCount = searchCache.foldCount
        suite.expect(initialFoldCount == testEntries.count, "first search folds every entry exactly once")

        // Golden: a text inside the index limit folds into exactly the
        // candidate a fresh fold produces, so the rankings compared below are
        // the naive ones rather than merely similar.
        let naiveInitialCandidates = testEntries.enumerated().map { index, entry in
            ClipboardHistorySearchCandidate(index: index,
                                            text: entry.searchableText(imageLabel: "Image"),
                                            isPinned: entry.isPinned)
        }
        suite.expect(initialCandidates == naiveInitialCandidates,
                     "a short corpus produces the same candidates as a fresh fold")
        suite.expect(initialCandidates.allSatisfy { !$0.isIndexTruncated && $0.words != nil },
                     "every text within the index limit keeps its whole word set")

        let testQueries = ["deploy", "dep", "clean", "joao", "сервер", "istanbul", "exact", "missing", ""]
        for q in testQueries {
            let nextCandidates = searchCache.candidates(for: testEntries, stamp: 1, imageLabel: "Image")
            suite.expect(nextCandidates == initialCandidates, "candidates reused across keystrokes without recreation")
            let ranked = ClipboardHistorySearch.rankedIndexes(candidates: nextCandidates, matching: q)
            let naiveCandidates = testEntries.enumerated().map { index, entry in
                ClipboardHistorySearchCandidate(index: index,
                                                text: entry.searchableText(imageLabel: "Image"),
                                                isPinned: entry.isPinned)
            }
            let naiveRanked = ClipboardHistorySearch.rankedIndexes(candidates: naiveCandidates, matching: q)
            suite.expect(ranked == naiveRanked, "ranking for '\(q)' is identical before and after caching")
        }
        suite.expect(searchCache.foldCount == initialFoldCount,
                     "keystrokes reuse folded entries without refolding a single one")

        // A card shows a link only for an entry that is one web address.
        suite.expect(ClipboardHistoryEntry(text: "  https://example.com/home  ").linkURL?.host == "example.com"
                && ClipboardHistoryEntry(text: "http://example.com/a?b=c").linkURL != nil,
               "a copied web address reads as a link")
        suite.expect(ClipboardHistoryEntry(text: "see https://example.com").linkURL == nil
                && ClipboardHistoryEntry(text: "file:///Users/me/notes.txt").linkURL == nil
                && ClipboardHistoryEntry(text: "mailto:me@example.com").linkURL == nil
                && ClipboardHistoryEntry(text: "https://").linkURL == nil
                && ClipboardHistoryEntry(text: "https://example.com", kind: .files,
                                         filePaths: ["/tmp/a"]).linkURL == nil,
               "text around an address, other schemes and non-text entries are not links")
        // The header takes an icon's vivid color, never its gray or white,
        // and stays dark enough for white text.
        func pixels(_ rgba: [(UInt8, UInt8, UInt8, UInt8)]) -> [UInt8] {
            rgba.flatMap { [$0.0, $0.1, $0.2, $0.3] }
        }
        let greenIcon = pixels(Array(repeating: (40, 200, 70, 255), count: 30)
                               + Array(repeating: (250, 250, 250, 255), count: 30)
                               + Array(repeating: (0, 0, 0, 0), count: 40))
        if let tint = ClipboardCardTint.headerColor(rgba: greenIcon) {
            suite.expect(tint.green > tint.red && tint.green > tint.blue,
                   "an icon's vivid color wins over its white")
        } else {
            suite.expect(false, "an icon with a vivid color yields a header color")
        }
        let grayIcon = pixels(Array(repeating: (128, 128, 128, 255), count: 100))
        suite.expect(ClipboardCardTint.headerColor(rgba: grayIcon) == nil,
               "a gray icon has no color, so the card falls back to its kind's")
        for color in [NSColor.green, .systemOrange, .systemPink, .systemBlue, .systemTeal] {
            guard let rgb = color.usingColorSpace(.sRGB) else { continue }
            let tint = ClipboardCardTint.readable(.init(red: Double(rgb.redComponent), green: Double(rgb.greenComponent),
                                                       blue: Double(rgb.blueComponent)))
            func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            let luminance = 0.2126 * linear(tint.red) + 0.7152 * linear(tint.green) + 0.0722 * linear(tint.blue)
            suite.expect(1.05 / (luminance + 0.05) >= 4.4999, "green and fallback headers contrast with white")
        }
        var longCard = ClipboardHistoryEntry(text: String(repeating: "界", count: 100_000))
        suite.expect(longCard.characterCount == 100_000 && longCard.linkURL == nil, "a long card keeps its count")
        longCard.text = "🧑🏽‍💻"
        suite.expect(longCard.characterCount == 1, "a text edit refreshes the cached grapheme count")
        let duplicate = ClipboardHistoryEntry(id: longCard.id, text: "another note")
        if let data = try? JSONEncoder().encode([longCard, duplicate]),
           let saved = try? JSONDecoder().decode([ClipboardHistoryEntry].self, from: data) {
            let recovered = ClipboardHistoryEntry.restoringUniqueIDs(saved)
            suite.expect(recovered.map(\.text) == [longCard.text, duplicate.text]
                         && recovered.first?.id == longCard.id && Set(recovered.map(\.id)).count == 2
                         && recovered.first?.characterCount == 1,
                         "loading repeated ids preserves both notes and gives each card its own shortcut")
        } else {
            suite.expect(false, "the repeated-id fixture survives a history round trip")
        }
        let yellow = ClipboardCardTint.readable(ClipboardCardTint.RGB(red: 1, green: 0.85, blue: 0.1))
        suite.expect(0.2126 * yellow.red + 0.7152 * yellow.green + 0.0722 * yellow.blue <= 0.6201
                && yellow.red > yellow.green && yellow.green > yellow.blue,
               "a light color darkens for white text and keeps its hue")
        let newEntry = ClipboardHistoryEntry(text: "Brand new clipboard item")
        testEntries.append(newEntry)
        let updatedCandidates = searchCache.candidates(for: testEntries, stamp: 2, imageLabel: "Image")
        suite.expect(searchCache.cachedEntryCount == testEntries.count, "cache contains new entry along with existing")
        suite.expect(updatedCandidates.count == testEntries.count, "candidates updated after stamp bump")
        let foldsAfterAppend = searchCache.foldCount
        suite.expect(foldsAfterAppend == initialFoldCount + 1, "appending one entry folds only that entry")

        let removedID = testEntries[0].id
        testEntries.remove(at: 0)
        searchCache.prune(keeping: testEntries)
        suite.expect(!searchCache.isCached(id: removedID), "removed entry evicted immediately from cache without search")
        suite.expect(searchCache.cachedEntryCount == testEntries.count, "cache pruned deleted entry without search")
        suite.expect(searchCache.candidateCount == 0, "candidate count is 0 before next search")
        let prunedCandidates = searchCache.candidates(for: testEntries, stamp: 3, imageLabel: "Image")
        suite.expect(searchCache.cachedEntryCount == testEntries.count, "cache pruned deleted entry")
        suite.expect(prunedCandidates.count == testEntries.count, "candidates match remaining count")
        suite.expect(searchCache.foldCount == foldsAfterAppend, "prune and rebuild add no folds")

        let editedID = testEntries[0].id
        testEntries[0].text = "Refactored token cleanup procedure"
        searchCache.prune(keeping: testEntries)
        suite.expect(!searchCache.isCached(id: editedID), "replaced entry text evicted immediately from cache without search")
        suite.expect(searchCache.cachedEntryCount == testEntries.count - 1, "stale folded entry purged without search")
        suite.expect(searchCache.candidateCount == 0, "candidate count is 0 after text edit before next search")
        let editedCandidates = searchCache.candidates(for: testEntries, stamp: 4, imageLabel: "Image")
        suite.expect(searchCache.isCached(id: editedID), "edited entry re-folded during next search")
        suite.expect(searchCache.foldCount == foldsAfterAppend + 1, "only the edited entry refolds")
        suite.expect(editedCandidates[0].normalizedText.contains("refactored"), "candidate normalizedText updated after text edit")
        suite.expect(editedCandidates[0].words?.contains("refactored") == true,
                     "candidate words set updated after text edit")
        let editedRanked = ClipboardHistorySearch.rankedIndexes(candidates: editedCandidates, matching: "refactored")
        suite.expect(editedRanked == [0], "search finds edited text")

        suite.expect(!testEntries[1].isPinned, "target entry is unpinned before toggle")
        testEntries[1].pinnedAt = Date()
        let pinToggledCandidates = searchCache.candidates(for: testEntries, stamp: 5, imageLabel: "Image")
        suite.expect(pinToggledCandidates[1].isPinned, "candidate reflects updated pinned status")
        let pinRanked = ClipboardHistorySearch.rankedIndexes(candidates: pinToggledCandidates, matching: "deploy")
        suite.expect(pinRanked.first == 1, "pinned entry gets priority boost in search")

        let testImageEntry = ClipboardHistoryEntry(text: "", kind: .image, imageWidth: 1024, imageHeight: 768)
        testEntries.append(testImageEntry)
        let imageCandidatesEN = searchCache.candidates(for: testEntries, stamp: 6, imageLabel: "Image")
        let imageRankedEN = ClipboardHistorySearch.rankedIndexes(candidates: imageCandidatesEN, matching: "image")
        suite.expect(imageRankedEN.contains(testEntries.count - 1), "finds image with English label")

        let imageCandidatesPT = searchCache.candidates(for: testEntries, stamp: 6, imageLabel: "Imagem")
        let imageRankedPT = ClipboardHistorySearch.rankedIndexes(candidates: imageCandidatesPT, matching: "imagem")
        suite.expect(imageRankedPT.contains(testEntries.count - 1), "finds image with Portuguese label after localization switch")

        let emptyCandidates = searchCache.candidates(for: [], stamp: 7, imageLabel: "Image")
        suite.expect(emptyCandidates.isEmpty, "empty entries return empty candidates")
        suite.expect(searchCache.cachedEntryCount == 0, "cache is cleared when entries is empty")
        suite.expect(searchCache.candidateCount == 0, "candidate count is 0 for empty history")

        _ = searchCache.candidates(for: testEntries, stamp: 8, imageLabel: "Image")
        suite.expect(searchCache.cachedEntryCount > 0, "cache populated")

        var clearEntries = testEntries
        var clearCache = ClipboardHistorySearchCache()
        _ = clearCache.candidates(for: clearEntries, stamp: 1, imageLabel: "Image")
        suite.expect(clearCache.cachedEntryCount > 0 && clearCache.candidateCount > 0, "cache populated before clearing history")
        clearEntries.removeAll()
        clearCache.prune(keeping: clearEntries)
        suite.expect(clearCache.cachedEntryCount == 0, "clearing history immediately evicts all cached entries without search")
        suite.expect(clearCache.candidateCount == 0, "candidate count is 0 after clearing history without search")

        var recentAndPinned = [
            ClipboardHistoryEntry(text: "Pinned Item", pinnedAt: Date()),
            ClipboardHistoryEntry(text: "Unpinned Recent Item")
        ]
        var recentCache = ClipboardHistorySearchCache()
        _ = recentCache.candidates(for: recentAndPinned, stamp: 1, imageLabel: "Image")
        suite.expect(recentCache.cachedEntryCount == 2 && recentCache.candidateCount == 2, "cache populated with pinned and unpinned")
        let unpinnedID = recentAndPinned[1].id
        let pinnedID = recentAndPinned[0].id
        recentAndPinned.removeAll { !$0.isPinned }
        recentCache.prune(keeping: recentAndPinned)
        suite.expect(!recentCache.isCached(id: unpinnedID), "clearing recent history immediately evicts unpinned item")
        suite.expect(recentCache.isCached(id: pinnedID), "clearing recent history preserves pinned item")
        suite.expect(recentCache.cachedEntryCount == 1, "only pinned item remains cached")
        suite.expect(recentCache.candidateCount == 0, "candidate count is 0 after clearing recent history")

        var imageAndText = [
            ClipboardHistoryEntry(text: "Text Alpha"),
            ClipboardHistoryEntry(text: "", kind: .image, imageWidth: 800, imageHeight: 600)
        ]
        var imagePruneCache = ClipboardHistorySearchCache()
        _ = imagePruneCache.candidates(for: imageAndText, stamp: 1, imageLabel: "Image")
        suite.expect(imagePruneCache.cachedEntryCount == 2, "cache holds text and image entries")
        let removedImageID = imageAndText[1].id
        imageAndText.remove(at: 1)
        imagePruneCache.prune(keeping: imageAndText, imageLabel: "Image")
        suite.expect(!imagePruneCache.isCached(id: removedImageID), "image entry evicted on deletion without search")
        suite.expect(imagePruneCache.cachedEntryCount == 1, "text entry retained after image entry removal")

        let foldsBeforeSwap = searchCache.foldCount
        testEntries.swapAt(0, 1)
        let swappedCandidates = searchCache.candidates(for: testEntries, stamp: 9, imageLabel: "Image")
        suite.expect(swappedCandidates[0].index == 0 && swappedCandidates[1].index == 1,
                     "candidate 0 reflects swapped entry")
        suite.expect(swappedCandidates[0].normalizedText
                     == ClipboardHistorySearch.normalized(testEntries[0].text)
                     && swappedCandidates[1].normalizedText
                     == ClipboardHistorySearch.normalized(testEntries[1].text),
                     "candidate 1 reflects swapped entry")
        suite.expect(searchCache.cachedEntryCount == testEntries.count, "folded texts reused during swap")
        suite.expect(searchCache.foldCount == foldsBeforeSwap, "reordering entries refolds nothing")

        testEntries[0].copiedAt = Date()
        let touchedCandidates = searchCache.candidates(for: testEntries, stamp: 10, imageLabel: "Image")
        suite.expect(touchedCandidates.count == testEntries.count, "candidates rebuilt after metadata stamp bump")
        suite.expect(searchCache.cachedEntryCount == testEntries.count, "folded texts preserved after metadata stamp bump")
        suite.expect(searchCache.foldCount == foldsBeforeSwap, "metadata-only change refolds nothing")

        for spaceQuery in ["  deploy   plan  ", "   ", "deploy\tplan", "deploy\nplan"] {
            let spaceRanked = ClipboardHistorySearch.rankedIndexes(candidates: touchedCandidates, matching: spaceQuery)
            let naiveCandidates = testEntries.enumerated().map { index, entry in
                ClipboardHistorySearchCandidate(index: index,
                                                text: entry.searchableText(imageLabel: "Image"),
                                                isPinned: entry.isPinned)
            }
            let naiveRanked = ClipboardHistorySearch.rankedIndexes(candidates: naiveCandidates, matching: spaceQuery)
            suite.expect(spaceRanked == naiveRanked, "ranking for whitespace query '\(spaceQuery)' matches naive search")
        }

        searchCache.clear()
        suite.expect(searchCache.cachedEntryCount == 0 && searchCache.candidateCount == 0, "clear resets cache completely")
        _ = searchCache.candidates(for: testEntries, stamp: 11, imageLabel: "Image")
        suite.expect(searchCache.foldCount == foldsBeforeSwap + testEntries.count,
                     "search after clear refolds every entry from scratch")

        var largeEntries: [ClipboardHistoryEntry] = []
        for i in 0..<100 {
            let longText = String(repeating: "Текст для проверки производительности буфера обмена номер \(i). Многострочные логи и документы.\n", count: 50)
            largeEntries.append(ClipboardHistoryEntry(text: longText))
        }
        var largeCache = ClipboardHistorySearchCache()
        let largeCand1 = largeCache.candidates(for: largeEntries, stamp: 1, imageLabel: "Image")
        _ = ClipboardHistorySearch.rankedIndexes(candidates: largeCand1, matching: "производительности")

        for keystroke in ["произ", "произв", "производ", "номер 42"] {
            let largeCandN = largeCache.candidates(for: largeEntries, stamp: 1, imageLabel: "Image")
            let matches = ClipboardHistorySearch.rankedIndexes(candidates: largeCandN, matching: keystroke)
            if keystroke == "номер 42" {
                suite.expect(matches.first == 42, "finds target entry among 100 long entries")
            }
        }

        // A saved document is indexed only as far as `indexCharacters`, so the
        // cache stays small however long the entry is. The rest of the text is
        // left to the deferred pass.
        let longChunk = "Серверная конфигурация nginx и логи приложения. "
        let deepMarker = "уникальныймаркервглубинедокумента"
        var longText = String(repeating: longChunk, count: 3_600)
        let deepOffset = longText.count
        longText += deepMarker
        longText += String(repeating: longChunk, count: 3_600)
        suite.expect(longText.utf8.count > 300_000 && deepOffset > 100_000,
                     "the long fixture is a 300 KB document whose marker sits far past the index limit")
        let longEntry = ClipboardHistoryEntry(text: longText)
        var longCache = ClipboardHistorySearchCache()
        let longCandidates = longCache.candidates(for: [longEntry], stamp: 1, imageLabel: "Image")
        suite.expect(longCache.cachedEntryCount == 1 && longCandidates.count == 1,
                     "a long entry is cached like any other")
        suite.expect(longCandidates[0].isIndexTruncated && longCandidates[0].words == nil,
                     "a long entry is marked truncated and keeps no word set")
        suite.expect(longCandidates[0].normalizedText.count <= ClipboardHistoryEntry.indexCharacters,
                     "the folded index text stops at the index limit")
        suite.expect(ClipboardHistorySearch.rankedIndexes(candidates: longCandidates,
                                                          matching: "nginx") == [0],
                     "a match in the indexed opening of a long entry is found at once")
        suite.expect(ClipboardHistorySearch.rankedIndexes(candidates: longCandidates,
                                                          matching: deepMarker) == [],
                     "a match past the index limit is left to the deferred pass")
        suite.expect(ClipboardHistorySearch.matches(longText, query: deepMarker),
                     "the deferred pass reads the same deep match in the full text")
        _ = longCache.candidates(for: [longEntry], stamp: 2, imageLabel: "Image")
        suite.expect(longCache.foldCount == 1 && longCache.cachedEntryCount == 1,
                     "a repeat request reuses the long entry's single fold")

        // The limit counts grapheme clusters: a cut inside a decomposed or
        // composed Character would break the text it indexes.
        let multilingual = String(repeating: "あ", count: 1500) + " term"
        let multilingualCandidate = ClipboardHistorySearchCandidate(index: 0, text: multilingual, isPinned: false)
        suite.expect(!multilingualCandidate.isIndexTruncated && multilingualCandidate.words?.contains("term") == true,
                     "short multibyte text keeps its word boundaries after passing 4096 bytes")
        let cut = ClipboardHistorySearchCandidate(index: 0, text: "term      remainder", isPinned: false, limit: 10)
        let exact = ClipboardHistorySearchCandidate(index: 1, text: "term", isPinned: false)
        suite.expect(ClipboardHistorySearch.rankedIndexes(candidates: [cut, exact], matching: "term") == [1, 0],
                     "a trimmed prefix does not take the exact match bonus from a complete entry")
        let padding = String(repeating: "z", count: 4200)
        let rankCases: [(texts: [String], pinned: Int?, query: String, order: [Int])] = [
            ([padding + " xneedlez", "a xneedlez"], 0, "needle", [0, 1]),
            (["a xneedlez", "a needle " + padding], nil, "needle", [1, 0]),
            ([padding + " alpha zz beta", padding + " alpha beta"], nil, "alpha beta", [1, 0])
        ]
        for example in rankCases {
            let candidates = example.texts.enumerated().map {
                ClipboardHistorySearchCandidate(index: $0.offset, text: $0.element, isPinned: $0.offset == example.pinned)
            }
            let complete = ClipboardHistorySearch.rankedIndexes(candidates: candidates, matching: example.query,
                                                                completeText: { example.texts[$0] })
            suite.expect(complete == example.order, "deep results preserve pin, word and contiguous phrase ranking")
        }
        let clusterText = String(repeating: "a👨‍👩‍👧‍👦", count: 3_000)
        let clusterIndex = ClipboardHistoryEntry.indexedText(clusterText).text
        suite.expect(clusterIndex.count == ClipboardHistoryEntry.indexCharacters
                     && clusterIndex.unicodeScalars.count > ClipboardHistoryEntry.indexCharacters
                     && clusterText.hasPrefix(clusterIndex),
                     "the index cut keeps every Character whole")

        // MARK: Clipboard history color swatches

        func expectColor(_ text: String, _ expected: ColorValue?, _ label: String,
                         file: StaticString = #filePath, line: UInt = #line) {
            let actual = ColorValue(text: text)
            let matches: Bool
            if let actual, let expected {
                matches = [(actual.red, expected.red), (actual.green, expected.green),
                           (actual.blue, expected.blue), (actual.alpha, expected.alpha)]
                    .allSatisfy { abs($0 - $1) < 0.002 }
            } else {
                matches = actual == nil && expected == nil
            }
            suite.expect(matches, "\(label): got \(String(describing: actual)), expected \(String(describing: expected))",
                         file: file, line: line)
        }
        expectColor("#00BC7D", ColorValue(red: 0, green: 188 / 255, blue: 125 / 255),
                    "six digit hex from the request reads as its color")
        expectColor("  #ffffff\n", ColorValue(red: 1, green: 1, blue: 1),
                    "surrounding whitespace and lowercase digits still read as a color")
        expectColor("#f80", ColorValue(red: 1, green: 136 / 255, blue: 0),
                    "three digit hex expands each digit")
        expectColor("#00000080", ColorValue(red: 0, green: 0, blue: 0, alpha: 128 / 255),
                    "eight digit hex carries alpha in the last pair")
        expectColor("#f008", ColorValue(red: 1, green: 0, blue: 0, alpha: 136 / 255),
                    "four digit hex carries alpha in the last digit")
        expectColor("rgb(0, 188, 125)", ColorValue(red: 0, green: 188 / 255, blue: 125 / 255),
                    "the color picker's rgb format reads as a color")
        expectColor("rgba(255 0 0 / 50%)", ColorValue(red: 1, green: 0, blue: 0, alpha: 0.5),
                    "space separated rgba with a slash alpha reads as a color")
        expectColor("hsl(120, 100%, 25%)", ColorValue(red: 0, green: 0.5, blue: 0),
                    "the color picker's hsl format converts to rgb")
        expectColor("hsl(-120deg 100% 50%)", ColorValue(red: 0, green: 0, blue: 1),
                    "negative hue in degrees wraps around the circle")
        expectColor(ColorValue.string(red: 0.2, green: 0.4, blue: 0.6, format: .hsl),
                    ColorValue(red: 0.2, green: 0.4, blue: 0.6),
                    "hsl written by the color picker reads back close to its source")
        expectColor(ColorValue.string(red: 0.2, green: 0.4, blue: 0.6, format: .swiftui),
                    ColorValue(red: 0.2, green: 0.4, blue: 0.6),
                    "SwiftUI code written by the color picker reads back as its color")
        expectColor("Color(red:0.2,green:0.4,blue:0.6)",
                    ColorValue(red: 0.2, green: 0.4, blue: 0.6),
                    "compact SwiftUI code without spaces reads as a color")
        expectColor("Color(red:1, green:0,blue: 0,opacity:0.5)",
                    ColorValue(red: 1, green: 0, blue: 0, alpha: 0.5),
                    "SwiftUI labels read with any spacing after the colon")
        expectColor("Color(red: 1, green: 0, blue: 0, opacity: 0.5)",
                    ColorValue(red: 1, green: 0, blue: 0, alpha: 0.5),
                    "SwiftUI opacity reads as alpha")
        expectColor("Color(red: 0.2509803922, green: 0.5019607843, blue: 0.7529411765, opacity: 0.5)",
                    ColorValue(red: 0.251, green: 0.502, blue: 0.753, alpha: 0.5),
                    "full precision SwiftUI code from Xcode reads as a color")
        for text in ["Color(red: 1, green: 0)", "Color(green: 0, red: 1, blue: 0)",
                     "Color(red: 2, green: 0, blue: 0)", "Color(.red)", "Color(red:1,green:0,blue:0,)",
                     "Color(red 1, green 0, blue 0)", "00BC7D", "#12345", "#GGGGGG", "#00BC7D is the brand green", "color: #00BC7D",
                     "rgb(256, 0, 0)", "rgb(0, 0)", "rgb(0, 0, 0, 2)", "hsl(0, 50, 50%)",
                     "rgb(nan, 0, 0)", "#", "", String(repeating: " ", count: 100) + "#fff"] {
            expectColor(text, nil, "\(text.debugDescription) is not a lone color value")
        }
        suite.expect(ClipboardHistoryEntry(text: "#fff", kind: .files, filePaths: ["/tmp/#fff"]).color == nil
                     && ClipboardHistoryEntry(text: "#fff").color != nil,
                     "only text entries show a color swatch")

        // MARK: Clipboard auto clear preferences

        suite.expect(Defaults.sanitizedClipboardAutoClearDelay(20) == 20,
               "auto clear delay in range passes through")
        suite.expect(Defaults.sanitizedClipboardAutoClearDelay(4) == 5,
               "auto clear delay below the floor clamps up, so a typed 4 does not jump to the default")
        suite.expect(Defaults.sanitizedClipboardAutoClearDelay(0) == 5,
               "auto clear delay of zero clamps up instead of clearing instantly")
        suite.expect(Defaults.sanitizedClipboardAutoClearDelay(99_999) == 3_600,
               "auto clear delay above the ceiling clamps down")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.clipboardAutoClearOnDelay] as? Bool == false,
               "auto clear is off until asked for")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.clipboardAutoClearOnSleep] as? Bool == false,
               "clear on computer sleep is off until asked for")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.clipboardAutoClearOnDisplaySleep] as? Bool == false,
               "clear on display sleep is off until asked for")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.clipboardAutoClearOnScreenLock] as? Bool == false,
               "clear on screen lock is off until asked for")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.clipboardAutoClearDelay] as? Int == 20,
               "auto clear starts at twenty seconds")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.clipboardHistoryQuickPreview] as? Bool == false,
               "clipboard history quick preview is closed by default")

        suite.expect(Defaults.registeredDefaults[DefaultsKey.clipboardHistoryShowSourceAppIcons] as? Bool == false,
                     "source app icons are opt-in, preserving the existing list by default")

        // MARK: Clipboard history layout

        suite.expect(Defaults.registeredDefaults[DefaultsKey.clipboardHistoryLayout] as? String
                        == ClipboardHistoryLayout.list.rawValue,
               "the clipboard history opens as the list until the cards are chosen")
        let layoutDefaults = UserDefaults(suiteName: "com.vorssaint.tests.clipboard-layout")!
        layoutDefaults.removePersistentDomain(forName: "com.vorssaint.tests.clipboard-layout")
        suite.expect(ClipboardHistoryLayout.current(in: layoutDefaults) == .list,
               "an unset clipboard history layout reads as the list")
        layoutDefaults.set(ClipboardHistoryLayout.cards.rawValue, forKey: DefaultsKey.clipboardHistoryLayout)
        suite.expect(ClipboardHistoryLayout.current(in: layoutDefaults) == .cards,
               "a chosen cards layout reads back as the cards")
        layoutDefaults.set("grid", forKey: DefaultsKey.clipboardHistoryLayout)
        suite.expect(ClipboardHistoryLayout.current(in: layoutDefaults) == .list,
               "a layout this version does not know reads as the list")
        layoutDefaults.removePersistentDomain(forName: "com.vorssaint.tests.clipboard-layout")
        suite.expect(ClipboardHistoryLayout.cards.sideArrowsMoveSelection
                        && !ClipboardHistoryLayout.list.sideArrowsMoveSelection,
               "side arrows walk the cards, while the list leaves them to the search field")

        // MARK: Clipboard quick window sizing

        let desktop = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let compactSize = ClipboardHistoryWindowSizing.contentSize(
            preview: false, savedWidth: 0, savedHeight: 0, visibleFrame: desktop)
        let previewSize = ClipboardHistoryWindowSizing.contentSize(
            preview: true, savedWidth: 0, savedHeight: 0, visibleFrame: desktop)
        suite.expect(compactSize == NSSize(width: 560, height: 420)
                && previewSize == NSSize(width: 840, height: 500),
               "clipboard quick window retains its original compact and preview sizes by default")
        suite.expect(ClipboardHistoryWindowSizing.minimumSize(preview: false)
                == NSSize(width: 560, height: 300)
                && ClipboardHistoryWindowSizing.minimumSize(preview: true)
                    == NSSize(width: 840, height: 380),
               "the narrowest clipboard window leaves room for batch actions in both layouts")
        let taller = ClipboardHistoryWindowSizing.contentSize(
            preview: true, savedWidth: 700, savedHeight: 640, visibleFrame: desktop)
        suite.expect(taller == NSSize(width: 980, height: 720)
                && ClipboardHistoryWindowSizing.savedCompactSize(from: taller, preview: true)
                    == NSSize(width: 700, height: 640),
               "a resized preview returns to the same chosen list size")
        let shortScreen = NSRect(x: 0, y: 0, width: 1050, height: 700)
        suite.expect(ClipboardHistoryWindowSizing.contentSize(
            preview: true, savedWidth: 1000, savedHeight: 900, visibleFrame: shortScreen)
                == NSSize(width: 1018, height: 668),
               "a saved size is limited to the visible display")
        suite.expect(ClipboardHistoryWindowSizing.contentSize(
            preview: false, savedWidth: .infinity, savedHeight: -1, visibleFrame: desktop)
                == compactSize,
               "invalid saved dimensions fall back to the original size")
        let smallScreen = NSRect(x: -800, y: 0, width: 800, height: 600)
        suite.expect(ClipboardHistoryWindowSizing.contentSize(
            preview: true, savedWidth: 0, savedHeight: 0, visibleFrame: smallScreen)
                == NSSize(width: 768, height: 500),
               "the preview fits a display narrower than its preferred minimum")
        let tinyScreen = NSRect(x: 0, y: 0, width: 540, height: 320)
        suite.expect(ClipboardHistoryWindowSizing.contentSize(
            preview: true, savedWidth: 1000, savedHeight: 900, visibleFrame: tinyScreen)
                == NSSize(width: 508, height: 288),
               "neither minimum dimension can push the window outside the visible display")

        // MARK: Clipboard history window placement

        _ = NSApplication.shared
        let placement = PanelPlacementHost()
        let placementDefaults = PanelPlacementHost.UserDefaults.standard
        placementDefaults.removePersistentDomain(forName: PanelPlacementHost.UserDefaults.name)
        let placementPanel = NSPanel(contentRect: .zero,
                                     styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                                     backing: .buffered, defer: true)
        let placementScreen = PanelPlacementHost.Screen.pointerVisibleFrame
        let expectedShelfFrames: [ClipboardShelfEdge: NSRect] = [
            .bottom: NSRect(x: 0, y: 25, width: 1512, height: 324),
            .top: NSRect(x: 0, y: 621, width: 1512, height: 324),
            .left: NSRect(x: 0, y: 25, width: 280, height: 920),
            .right: NSRect(x: 1232, y: 25, width: 280, height: 920),
        ]
        for edge in ClipboardShelfEdge.allCases {
            placement.quickShelfEdge = edge
            placement.position(placementPanel)
            suite.expect(!placementPanel.styleMask.contains(.resizable) && !placementPanel.isMovable
                         && placementPanel.level == .statusBar && placementScreen.contains(placementPanel.frame)
                         && placementPanel.frame == expectedShelfFrames[edge],
                         "the \(edge) shelf stays within the pointer display: \(placementPanel.frame)")
        }
        let negativeOrigin = CGRect(x: -1280, y: -160, width: 1280, height: 768)
        suite.expect(ClipboardShelfEdge.right.frame(in: negativeOrigin).maxX == 0,
                     "a right shelf on a display left of the primary one stays on that display")
        placement.quickLayout = .list
        placement.position(placementPanel)
        suite.expect(placementPanel.styleMask.contains(.resizable)
                     && placementPanel.frame.size == NSSize(width: 560, height: 420)
                     && abs(placementPanel.frame.midX - placementScreen.midX) < 1,
               "the list opens as a resizable window at its original size, centered: \(placementPanel.frame)")
        placementPanel.setFrame(NSRect(origin: placementPanel.frame.origin, size: NSSize(width: 700, height: 500)),
                                display: false)
        placement.savePanelSize(placementPanel)
        placement.position(placementPanel)
        suite.expect(placementPanel.frame.size == NSSize(width: 700, height: 500),
               "the list reopens at the size the user gave it")
        placementDefaults.set(100.0, forKey: DefaultsKey.clipboardHistoryWindowX)
        placementDefaults.set(200.0, forKey: DefaultsKey.clipboardHistoryWindowY)
        placement.position(placementPanel)
        suite.expect(placementPanel.frame == NSRect(x: 100, y: 200, width: 700, height: 500),
               "reopening the list reads its saved coordinates and restores its frame")
        placement.quickLayout = .cards
        placement.quickShelfEdge = .bottom
        placement.position(placementPanel)
        suite.expect(placementPanel.frame.minX == placementScreen.minX
                     && placementPanel.frame.minY == placementScreen.minY,
               "saved list coordinates do not move the card shelf")
        placement.quickLayout = .list
        placementDefaults.removeObject(forKey: DefaultsKey.clipboardHistoryWindowX)
        placementDefaults.removeObject(forKey: DefaultsKey.clipboardHistoryWindowY)
        let otherDisplay = NSRect(x: -1440, y: 0, width: 1440, height: 900)
        let savedOrigin = NSPoint(x: -1100, y: 180)
        let restored = ClipboardHistoryWindowPlacement.restoredFrame(
            origin: savedOrigin, visibleFrames: [placementScreen, otherDisplay],
            size: { ClipboardHistoryWindowSizing.contentSize(preview: false,
                        savedWidth: 700, savedHeight: 500, visibleFrame: $0) })
        suite.expect(restored == NSRect(origin: savedOrigin, size: NSSize(width: 700, height: 500)),
               "a list reopens on its chosen display even when the pointer is elsewhere")
        suite.expect(ClipboardHistoryWindowPlacement.restoredFrame(
            origin: placementScreen.origin, visibleFrames: [placementScreen],
            size: { _ in compactSize }) == NSRect(origin: placementScreen.origin, size: compactSize),
               "a chosen position against the display edges is retained")
        suite.expect(ClipboardHistoryWindowPlacement.restoredFrame(
            origin: NSPoint(x: -20, y: 180), visibleFrames: [placementScreen],
            size: { _ in compactSize }) == NSRect(x: 0, y: 180, width: 560, height: 420),
               "a partly offscreen window stays on its display with its frame brought into view")
        suite.expect(ClipboardHistoryWindowPlacement.restoredFrame(
            origin: savedOrigin, visibleFrames: [placementScreen], size: { _ in compactSize }) == nil
            && ClipboardHistoryWindowPlacement.restoredFrame(
                origin: NSPoint(x: CGFloat.infinity, y: 100), visibleFrames: [placementScreen],
                size: { _ in compactSize }) == nil,
               "a disconnected display or invalid position uses the default placement")
        suite.expect(ClipboardHistoryWindowPlacement.restoredFrame(
            origin: NSPoint(x: 600, y: 180), visibleFrames: [placementScreen],
            size: { ClipboardHistoryWindowSizing.contentSize(preview: true,
                        savedWidth: 700, savedHeight: 500, visibleFrame: $0) })
                == NSRect(x: 532, y: 180, width: 980, height: 580),
               "preview expansion keeps the chosen display and brings the larger window into view")
        placement.quickPreviewPresented = true
        placement.position(placementPanel)
        suite.expect(placementPanel.frame.size == NSSize(width: 980, height: 580),
               "the preview widens the list's chosen size")
        placement.quickPreviewPresented = false
        placement.quickLayout = .cards
        placement.position(placementPanel)
        suite.expect(!placementPanel.styleMask.contains(.resizable),
               "back to the cards after the list, the shelf stops resizing")
        placement.savePanelSize(placementPanel)
        placement.quickLayout = .list
        placement.position(placementPanel)
        suite.expect(placementPanel.frame.size == NSSize(width: 700, height: 500),
               "the shelf leaves the list's chosen size alone")
        var resizeScreen = placementScreen
        let sizeLimit = ClipboardPanelSizeLimit(minimumContentSize: { placement.panelMinimumContentSize() },
                                               visibleFrame: { _ in resizeScreen })
        suite.expect(sizeLimit.windowWillResize(placementPanel, to: NSSize(width: 300, height: 200))
                        == NSSize(width: 560, height: 300),
               "resizing the list stops at its minimum")
        placement.quickPreviewPresented = true
        suite.expect(sizeLimit.windowWillResize(placementPanel, to: NSSize(width: 300, height: 200))
                        == NSSize(width: 840, height: 380),
               "with the preview open, resizing the list stops where the preview still fits")
        resizeScreen = smallScreen
        suite.expect(sizeLimit.windowWillResize(placementPanel, to: NSSize(width: 300, height: 200))
                        == NSSize(width: 768, height: 380)
                        && sizeLimit.windowWillResize(placementPanel, to: NSSize(width: 1000, height: 900))
                            == NSSize(width: 768, height: 568),
               "dragging cannot restore an offscreen minimum or enlarge the list beyond the display")
        placement.quickLayout = .cards
        suite.expect(sizeLimit.windowWillResize(placementPanel, to: NSSize(width: 300, height: 200))
                        == NSSize(width: 300, height: 200),
               "the shelf sets no minimum")
        placement.quickPreviewPresented = false

        // Each opening reads the layout again, so a choice made in Settings
        // applies the next time the window opens.
        placementDefaults.removeObject(forKey: DefaultsKey.clipboardHistoryLayout)
        placement.refreshQuickLayout()
        suite.expect(placement.quickLayout == .list, "an opening with no choice shows the list")
        placementDefaults.set(ClipboardHistoryLayout.cards.rawValue, forKey: DefaultsKey.clipboardHistoryLayout)
        placement.refreshQuickLayout()
        suite.expect(placement.quickLayout == .cards, "an opening after choosing the cards shows the cards")
        placementDefaults.removePersistentDomain(forName: PanelPlacementHost.UserDefaults.name)
        panelGeometryPersistence(suite)

        // MARK: Clipboard history arrow keys

        func step(_ layout: ClipboardHistoryLayout, _ keyCode: Int,
                  _ modifiers: NSEvent.ModifierFlags = [], key: String? = nil) -> Int? {
            ClipboardHistoryNavigation.step(keyCode: UInt16(keyCode), modifiers: modifiers, key: key, layout: layout)
        }
        for layout in ClipboardHistoryLayout.allCases {
            suite.expect(step(layout, kVK_DownArrow) == 1 && step(layout, kVK_UpArrow) == -1
                         && step(layout, kVK_ANSI_N, [.control], key: "n") == 1
                         && step(layout, kVK_ANSI_P, [.control], key: "p") == -1,
                   "down, up, Control-N and Control-P move the highlight in the \(layout.rawValue) layout")
            suite.expect(step(layout, kVK_RightArrow, [.shift]) == nil && step(layout, kVK_LeftArrow, [.option]) == nil
                         && step(layout, kVK_ANSI_N, key: "n") == nil,
                   "a side arrow with a modifier, or a plain letter, stays with the search field "
                       + "in the \(layout.rawValue) layout")
        }
        suite.expect(step(.cards, kVK_RightArrow) == 1 && step(.cards, kVK_LeftArrow) == -1,
               "plain side arrows walk the cards")
        suite.expect(step(.list, kVK_RightArrow) == nil && step(.list, kVK_LeftArrow) == nil,
               "the list leaves plain side arrows to the search field's caret")

        let navigationBoard = ClipboardPinboard(id: UUID(), name: "Studio")
        let boardTab = ClipboardShelfCollection.pinboard(navigationBoard.id)
        let nextBoard = UInt16(kVK_RightArrow), previousBoard = UInt16(kVK_LeftArrow)
        suite.expect(ClipboardShelfCollection.history.adjacent(for: nextBoard, boards: [navigationBoard]) == .pinned
                     && ClipboardShelfCollection.pinned.adjacent(for: nextBoard, boards: [navigationBoard]) == boardTab
                     && boardTab.adjacent(for: nextBoard, boards: [navigationBoard]) == .history
                     && ClipboardShelfCollection.history.adjacent(for: previousBoard, boards: [navigationBoard]) == boardTab,
                     "board navigation follows the toolbar and wraps in either direction")
        suite.expect(ClipboardShelfCollection.history.adjacent(for: previousBoard, boards: []) == .pinned
                     && boardTab.adjacent(for: UInt16(kVK_DownArrow), boards: []) == nil,
                     "with no named boards navigation cycles through History and Pinned, ignoring other keys")

        // MARK: Clipboard menu bar preview

        suite.expect(Defaults.registeredDefaults[DefaultsKey.clipboardHistoryMenuBarPreview] as? Bool == false,
               "the menu bar clipboard preview is off until asked for")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.clipboardHistoryMenuBarPreviewLength] as? Int == 20,
               "the menu bar clipboard preview starts at twenty characters")
        suite.expect(Defaults.sanitizedClipboardMenuBarPreviewLength(20) == 20,
               "menu bar preview length in range passes through")
        suite.expect(Defaults.sanitizedClipboardMenuBarPreviewLength(1) == 5,
               "menu bar preview length below the floor clamps up, so a typed 1 does not jump to the default")
        suite.expect(Defaults.sanitizedClipboardMenuBarPreviewLength(999) == 50,
               "menu bar preview length above the ceiling clamps down")
        let shortMenuBarPreview = ClipboardHistoryEntry(text: "hi").menuBarText(maxCharacters: 20)
        suite.expect(shortMenuBarPreview == "hi",
               "a copy shorter than the limit shows in full, with no ellipsis")
        let longMenuBarPreview = ClipboardHistoryEntry(text: String(repeating: "a", count: 200))
            .menuBarText(maxCharacters: 20)
        suite.expect(longMenuBarPreview.count == 21 && longMenuBarPreview.hasSuffix("…"),
               "a copy longer than the limit is cut to the limit plus an ellipsis")
        let returnsMenuBarPreview = ClipboardHistoryEntry(text: "one\r\ntwo\rthree\u{2028}four")
            .menuBarText(maxCharacters: 50)
        suite.expect(returnsMenuBarPreview.rangeOfCharacter(from: .newlines) == nil
                && returnsMenuBarPreview.hasSuffix("four"),
               "carriage returns and Unicode line breaks fold into the single menu bar line instead of ending it")
        L10n.shared.language = .enUS
        let imageMenuBarPreview = ClipboardHistoryEntry(text: "", kind: .image,
                                                        imageWidth: 400, imageHeight: 300)
            .menuBarText(maxCharacters: 20)
        suite.expect(imageMenuBarPreview == "Image · 400×300",
               "an image copy is labeled the same way every other image row is, not left as bare dimensions")

        // MARK: Clipboard auto clear timing

        let autoClearCopiedAt = Date(timeIntervalSince1970: 1_000_000)
        suite.expect(ClipboardAutoClearSupport.decide(changeCount: 8,
                                                lastChangeCount: 7,
                                                lastClearedChangeCount: 0,
                                                lastChangeDate: autoClearCopiedAt,
                                                now: autoClearCopiedAt.addingTimeInterval(600),
                                                delay: 20) == .noteChange,
               "a new change count restarts the clock however long the old content sat there")
        suite.expect(ClipboardAutoClearSupport.decide(changeCount: 7,
                                                lastChangeCount: 7,
                                                lastClearedChangeCount: 0,
                                                lastChangeDate: autoClearCopiedAt,
                                                now: autoClearCopiedAt.addingTimeInterval(19),
                                                delay: 20) == .wait,
               "unchanged content waits until the delay is up")
        suite.expect(ClipboardAutoClearSupport.decide(changeCount: 7,
                                                lastChangeCount: 7,
                                                lastClearedChangeCount: 0,
                                                lastChangeDate: autoClearCopiedAt,
                                                now: autoClearCopiedAt.addingTimeInterval(20),
                                                delay: 20) == .clear,
               "unchanged content clears once the delay is exactly up")
        suite.expect(ClipboardAutoClearSupport.decide(changeCount: 7,
                                                lastChangeCount: 7,
                                                lastClearedChangeCount: 0,
                                                lastChangeDate: autoClearCopiedAt,
                                                now: autoClearCopiedAt.addingTimeInterval(8 * 3_600),
                                                delay: 20) == .clear,
               "waking after hours of sleep clears at once instead of waiting out another delay")
        suite.expect(ClipboardAutoClearSupport.decide(changeCount: 7,
                                                lastChangeCount: 7,
                                                lastClearedChangeCount: 7,
                                                lastChangeDate: autoClearCopiedAt,
                                                now: autoClearCopiedAt.addingTimeInterval(600),
                                                delay: 20) == .wait,
               "the count our own clear produced never clears again, so clearing cannot loop")
        suite.expect(ClipboardAutoClearSupport.clearIsAuthorized(enqueuedGeneration: 3,
                                                           currentGeneration: 3,
                                                           featureIsAvailable: true,
                                                           triggerIsEnabled: true)
               && !ClipboardAutoClearSupport.clearIsAuthorized(enqueuedGeneration: 3,
                                                                currentGeneration: 4,
                                                                featureIsAvailable: true,
                                                                triggerIsEnabled: true)
               && !ClipboardAutoClearSupport.clearIsAuthorized(enqueuedGeneration: 3,
                                                                currentGeneration: 3,
                                                                featureIsAvailable: true,
                                                                triggerIsEnabled: false),
               "a queued clear is invalidated when its setting changes before pasteboard access")

        let featureTitles: [(AppLanguage, String, String, String, String)] = [
            (.enUS, "Clipboard", "Window layout", "Utilities", "Alerts"),
            (.ptBR, "Clipboard", "Layout de janelas", "Utilitários", "Alertas"),
            (.tr, "Pano", "Pencere yerleşimi", "Araçlar", "Uyarılar"),
            (.es, "Portapapeles", "Diseño de ventanas", "Utilidades", "Alertas"),
            (.de, "Zwischenablage", "Fensterlayout", "Dienstprogramme", "Warnungen"),
            (.fr, "Presse-papiers", "Disposition des fenêtres", "Utilitaires", "Alertes"),
            (.it, "Appunti", "Layout finestre", "Utilità", "Avvisi"),
            (.ja, "クリップボード", "ウインドウ配置", "ユーティリティ", "アラート"),
            (.ko, "클립보드", "윈도우 정렬", "유틸리티", "알림"),
            (.ru, "Буфер обмена", "Раскладка окон", "Утилиты", "Оповещения"),
            (.zhHans, "剪贴板", "窗口布局", "实用工具", "提醒"),
            (.zhTW, "剪貼簿", "視窗排列", "工具程式", "提醒"),
            (.zhHK, "剪貼簿", "視窗排列", "工具", "提示"),
        ]
        for (language, clipboardTitle, windowTitle, utilitiesTitle, alertsTitle) in featureTitles {
            suite.expect(FeatureStrings.clipboard(language).title == clipboardTitle,
                   "\(language.rawValue) clipboard title is localized")
            suite.expect(FeatureStrings.windowLayout(language).title == windowTitle,
                   "\(language.rawValue) window layout title is localized")
            suite.expect(FeatureStrings.settingsCategories(language).utilities == utilitiesTitle,
                   "\(language.rawValue) settings category title is localized")
            suite.expect(FeatureStrings.monitorAlerts(language).section == alertsTitle,
                   "\(language.rawValue) monitor alert section is localized")
        }
        for language in AppLanguage.allCases {
            let clipboardStrings = FeatureStrings.clipboard(language)
            expectFormat(clipboardStrings.pasteSelectedFormat, ["d"],
                         "\(language.rawValue) paste-selected button format")
            expectFormat(clipboardStrings.copySelectedFormat, ["d"],
                         "\(language.rawValue) copy-selected button format")
            expectFormat(clipboardStrings.clearRecentConfirmFormat, ["d"],
                         "\(language.rawValue) clear-unpinned confirmation format")
            expectFormat(FeatureStrings.clipboardRetention(language).daysFormat, ["d"],
                         "\(language.rawValue) clipboard retention day format")
            suite.expect(!clipboardStrings.autoClearEnable.isEmpty
                   && !clipboardStrings.autoClearSecondsSuffix.isEmpty
                   && !clipboardStrings.autoClearOnSleep.isEmpty
                   && !clipboardStrings.autoClearOnDisplaySleep.isEmpty
                   && !clipboardStrings.autoClearOnScreenLock.isEmpty
                   && !clipboardStrings.autoClearCaption.isEmpty,
                   "\(language.rawValue) clipboard auto clear labels are localized")
            suite.expect(!clipboardStrings.historyLayout.isEmpty
                   && !clipboardStrings.historyLayoutCards.isEmpty
                   && !clipboardStrings.historyLayoutList.isEmpty
                   && clipboardStrings.historyLayoutCards != clipboardStrings.historyLayoutList,
                   "\(language.rawValue) clipboard history layout choice is localized")
            suite.expect([clipboardStrings.cardKindText, clipboardStrings.cardKindLink,
                          clipboardStrings.cardKindColor, clipboardStrings.cardKindFile]
                            .allSatisfy { !$0.isEmpty }
                   && String(format: clipboardStrings.cardCharacterCountFormat, 42).contains("42"),
                   "\(language.rawValue) clipboard card kinds and character count are localized")
            suite.expect(!clipboardStrings.showSourceAppIconsInList.isEmpty
                         && (language == .enUS || clipboardStrings.showSourceAppIconsInList
                             != FeatureStrings.clipboard(.enUS).showSourceAppIconsInList),
                         "\(language.rawValue) source app icons setting is localized")
            let layoutStrings = FeatureStrings.windowLayout(language)
            suite.expect(!layoutStrings.sixths.isEmpty
                   && !layoutStrings.topLeftSixth.isEmpty
                   && !layoutStrings.topCenterSixth.isEmpty
                   && !layoutStrings.topRightSixth.isEmpty
                   && !layoutStrings.bottomLeftSixth.isEmpty
                   && !layoutStrings.bottomCenterSixth.isEmpty
                   && !layoutStrings.bottomRightSixth.isEmpty,
                   "\(language.rawValue) window sixth layout labels are localized")
            suite.expect(!layoutStrings.gestureSection.isEmpty
                   && !layoutStrings.gestureEnable.isEmpty
                   && !layoutStrings.gestureCaption.isEmpty
                   && !layoutStrings.gestureModifiers.isEmpty
                   && !layoutStrings.gestureMove.isEmpty
                   && !layoutStrings.gestureResize.isEmpty
                   && !layoutStrings.gestureResizeHint.isEmpty
                   && !layoutStrings.gestureRaiseWindow.isEmpty,
                   "\(language.rawValue) window gesture controls are localized")
            suite.expect(!layoutStrings.edgeSnapEnable.isEmpty
                   && !layoutStrings.edgeSnapCaption.isEmpty
                   && !layoutStrings.edgeSnapSystemConflict.isEmpty
                   && !layoutStrings.edgeSnapOpenSystemSettings.isEmpty
                   && !layoutStrings.edgeSnapWaitingForSystem.isEmpty
                   && !layoutStrings.edgeSnapEnable.contains("—")
                   && !layoutStrings.edgeSnapCaption.contains("—")
                   && !layoutStrings.edgeSnapSystemConflict.contains("—")
                   && !layoutStrings.edgeSnapOpenSystemSettings.contains("—")
                   && !layoutStrings.edgeSnapWaitingForSystem.contains("—"),
                   "\(language.rawValue) window edge snap controls are localized")
            let alertStrings = FeatureStrings.monitorAlerts(language)
            suite.expect(alertStrings.caption.contains("12"),
                   "\(language.rawValue) monitor alert caption explains the sustained alert window")
            expectFormat(alertStrings.cpuBodyFormat, ["d"], "\(language.rawValue) CPU alert format")
            expectFormat(alertStrings.cpuTemperatureBodyFormat, ["@"],
                         "\(language.rawValue) CPU temperature alert format")
            expectFormat(alertStrings.diskBodyFormat, ["@", "@"], "\(language.rawValue) disk alert format")
            expectFormat(alertStrings.batteryBodyFormat, ["d"], "\(language.rawValue) battery alert format")
            expectFormat(alertStrings.batteryTemperatureBodyFormat, ["@"],
                         "\(language.rawValue) battery temperature alert format")
        }
        suite.expect(FeatureStrings.monitorAlerts(.enUS).cooldown == "Repeat the same alert after",
               "English monitor repeat control is explicit")
        suite.expect(FeatureStrings.monitorAlerts(.ptBR).cooldown == "Repetir o mesmo alerta depois de",
               "Portuguese monitor repeat control is explicit")

        // MARK: Settings search navigation

        suite.expect(SettingsSearchSupport.moveSelection(index: 0, delta: -1, count: 3) == 2,
               "Settings search Up wraps from first to last")
        suite.expect(SettingsSearchSupport.moveSelection(index: 2, delta: 1, count: 3) == 0,
               "Settings search Down wraps from last to first")
        suite.expect(SettingsSearchSupport.moveSelection(index: nil, delta: 1, count: 3) == 0,
               "Settings search Down starts a nil selection at the first result")
        suite.expect(SettingsSearchSupport.moveSelection(index: nil, delta: -1, count: 3) == 2,
               "Settings search Up starts a nil selection at the last result")
        suite.expect(SettingsSearchSupport.moveSelection(index: 0, delta: 1, count: 0) == nil,
               "Settings search navigation leaves an empty result set unselected")
        suite.expect(SettingsSearchSupport.moveSelection(index: 0, delta: 10, count: 3) == 1,
               "Settings search navigation wraps large positive deltas")
        suite.expect(SettingsSearchSupport.moveSelection(index: 0, delta: -10, count: 3) == 2,
               "Settings search navigation wraps large negative deltas")
        suite.expect(SettingsSearchSupport.clampedSelection(index: 4, count: 2) == 1,
               "Settings search selection clamps after results shrink")
        suite.expect(SettingsSearchSupport.reconciledSelection(index: 2,
                                                         previousIDs: ["a", "b", "c"],
                                                         resultIDs: ["a", "b"]) == 1,
               "Settings search reconciliation clamps after results shrink")
        suite.expect(SettingsSearchSupport.reconciledSelection(index: nil,
                                                         previousIDs: [String](),
                                                         resultIDs: ["new"]) == 0,
               "Settings search selects the first newly available result")
        suite.expect(SettingsSearchSupport.clampedSelection(index: 0, count: 0) == nil,
               "Settings search clamping clears an empty result set")
        suite.expect(SettingsSearchSupport.reconciledSelection(index: 1,
                                                         previousIDs: ["a", "b", "c"],
                                                         resultIDs: ["b", "a"]) == 0,
               "Settings search selection follows the same result after reranking")

        suite.expect(!ClipboardHistoryPreview.handlesSpace(selectionIsVisible: false, hasModifiers: false),
               "clipboard preview leaves spaces typed into search alone")
        suite.expect(ClipboardHistoryPreview.handlesSpace(selectionIsVisible: true, hasModifiers: false),
               "clipboard preview uses Space after keyboard navigation")
        suite.expect(!ClipboardHistoryPreview.handlesSpace(selectionIsVisible: true, hasModifiers: true),
               "clipboard preview never steals modified Space shortcuts")
        suite.expect(ClipboardHistoryEscape.action(batchCount: 0) == .hideWindow,
               "Esc closes the panel when nothing is selected")
        suite.expect(ClipboardHistoryEscape.action(batchCount: 2) == .clearBatchSelection,
               "Esc clears a batch selection before it closes the panel")
        suite.expect(ClipboardHistoryFocus.textViewOwnsKeys(isComposing: true,
                                                      isFieldEditor: true,
                                                      isEditable: true),
               "a composing search field keeps Return, the arrows and Esc")
        suite.expect(!ClipboardHistoryFocus.textViewOwnsKeys(isComposing: false,
                                                       isFieldEditor: true,
                                                       isEditable: true),
               "the list keeps its shortcuts over a search field that is not composing")
        suite.expect(ClipboardHistoryFocus.textViewOwnsKeys(isComposing: false,
                                                      isFieldEditor: false,
                                                      isEditable: true),
               "the multiline editor owns its editing keys")
        suite.expect(!ClipboardHistoryFocus.textViewOwnsKeys(isComposing: false,
                                                       isFieldEditor: false,
                                                       isEditable: false),
               "the read-only preview leaves the list's shortcuts intact")
        suite.expect(ClipboardHistoryEditing.canSave(original: "First draft", draft: "Second draft"),
               "clipboard text can save a real edit")
        suite.expect(!ClipboardHistoryEditing.canSave(original: "Same", draft: "Same"),
               "clipboard text does not save an unchanged draft")
        suite.expect(ClipboardHistoryEditing.storableText("  keep spacing  ") == "  keep spacing  ",
               "clipboard editing preserves intentional outer spacing")
        suite.expect(ClipboardHistoryEditing.storableText(" \n\t ") == nil,
               "clipboard editing rejects an empty text item")
        let largeClipboardText = String(repeating: "long copied text ", count: 10_000)
        suite.expect(ClipboardHistoryEditing.storableText(largeClipboardText) == largeClipboardText,
               "clipboard history keeps copied documents larger than the old short-text bound")
        suite.expect(ClipboardHistoryEditing.storableText(
            String(repeating: "a", count: ClipboardHistoryEditing.maxCharacters + 1)) == nil,
               "clipboard editing keeps the history text size bound")
        let budgetPinned = ClipboardHistoryEntry(text: "123456", pinnedAt: Date())
        let budgetRecentA = ClipboardHistoryEntry(text: "abcd")
        let budgetRecentB = ClipboardHistoryEntry(text: "efgh")
        let budgetedHistory = ClipboardHistoryEditing.retainedEntries(
            [budgetPinned, budgetRecentA, budgetRecentB],
            recentLimit: 10,
            textByteLimit: 10)
        suite.expect(budgetedHistory.map(\.id) == [budgetPinned.id, budgetRecentA.id],
               "clipboard history keeps pinned and newest entries inside one aggregate text budget")
        let protectedPinned = ClipboardHistoryEntry(text: "1234", pinnedAt: Date())
        var enlargedPinned = budgetPinned
        enlargedPinned.text = "12345678"
        let trimmedPinned = ClipboardHistoryEditing.retainedEntries(
            [enlargedPinned, protectedPinned],
            recentLimit: 10,
            textByteLimit: 10)
        suite.expect(!ClipboardHistoryEditing.preservesPinnedEntries(
            from: [budgetPinned, protectedPinned],
            in: trimmedPinned),
               "an edit that would evict another pinned clipboard item is rejected")
        suite.expect(ClipboardHistoryEditing.canLoadEncodedHistory(
            byteCount: ClipboardHistoryEditing.maxEncodedHistoryBytes)
                && !ClipboardHistoryEditing.canLoadEncodedHistory(
                    byteCount: ClipboardHistoryEditing.maxEncodedHistoryBytes + 1)
                && !ClipboardHistoryEditing.canLoadEncodedHistory(byteCount: nil),
               "clipboard history size is checked before its store file is loaded")
        let escapingHistory = (0..<8).map { index in
            ClipboardHistoryEntry(
                id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index + 1))!,
                text: String(repeating: "\\", count: 1_000),
                copiedAt: Date(timeIntervalSince1970: Double(index))
            )
        }
        let encodedHistoryLimit = 5_000
        if let encodedHistory = ClipboardHistoryEditing.encodedHistory(
            escapingHistory, byteLimit: encodedHistoryLimit) {
            suite.expect(encodedHistory.data.count <= encodedHistoryLimit
                    && (try? JSONDecoder().decode([ClipboardHistoryEntry].self,
                                                 from: encodedHistory.data)) == encodedHistory.entries
                    && encodedHistory.entries.count < escapingHistory.count,
                   "clipboard persistence trims against actual escaped JSON before writing")
        } else {
            suite.expect(false, "clipboard persistence encodes a bounded escaped history")
        }
        let oversizedPinnedHistory = escapingHistory.map { entry -> ClipboardHistoryEntry in
            var pinned = entry
            pinned.pinnedAt = Date()
            return pinned
        }
        suite.expect(!ClipboardHistoryEditing.pinnedEntriesFit(oversizedPinnedHistory, byteLimit: encodedHistoryLimit)
                && ClipboardHistoryEditing.pinnedEntriesFit(Array(oversizedPinnedHistory.prefix(2)),
                                                            byteLimit: encodedHistoryLimit)
                && ClipboardHistoryEditing.pinnedEntriesFit(escapingHistory, byteLimit: encodedHistoryLimit),
               "pinned entries are measured as escaped JSON against the saved file, unpinned ones do not count")
        let largeClipboardPreview = ClipboardHistoryEntry(text: largeClipboardText).preview
        suite.expect(largeClipboardPreview.hasSuffix("…")
                && largeClipboardPreview.count <= ClipboardHistoryEditing.previewCharacters + 1,
               "clipboard rows keep very large text previews bounded")
        let snippet = ClipboardHistoryEntry(text: "func run() {\n\treturn\n}")
        expectEqual(snippet.cardPreview, "func run() {\n return\n}",
                    "a card keeps a snippet's line breaks and turns its tabs into spaces")
        expectEqual(snippet.preview, "func run() {  return }",
                    "the one-line preview other lists show still folds line breaks")
        let largeCardPreview = ClipboardHistoryEntry(text: largeClipboardText).cardPreview
        suite.expect(largeCardPreview.hasSuffix("…")
                && largeCardPreview.count <= ClipboardHistoryEditing.previewCharacters + 1,
               "a card keeps very large text previews bounded too")
        suite.expect(Defaults.allowedClipboardHistoryLimits == [20, 50, 100, 250, 500, 1_000, 10_000, 0],
               "clipboard history limits include 10k and unlimited options")
        suite.expect(Defaults.sanitizedClipboardHistoryLimit(10_000) == 10_000
                && Defaults.sanitizedClipboardHistoryLimit(0) == 0
                && Defaults.sanitizedClipboardHistoryLimit(50) == 50
                && Defaults.sanitizedClipboardHistoryLimit(-99) == 50,
               "sanitized clipboard history limits accept 10k and 0 (unlimited)")
        let unlimitedHistory = ClipboardHistoryEditing.retainedEntries(
            [budgetRecentA, budgetRecentB],
            recentLimit: 0,
            textByteLimit: 1_000)
        suite.expect(unlimitedHistory.count == 2,
               "clipboard history retainedEntries preserves all entries when recentLimit is 0 (unlimited)")
        let tenThousandHistory = ClipboardHistoryEditing.retainedEntries(
            [budgetRecentA, budgetRecentB],
            recentLimit: 10_000,
            textByteLimit: 1_000)
        suite.expect(tenThousandHistory.count == 2,
               "clipboard history retainedEntries preserves entries with 10_000 limit")
        let retentionNow = Date(timeIntervalSince1970: 1_000_000_000)
        let freshRecent = ClipboardHistoryEntry(text: "fresh",
                                                copiedAt: retentionNow.addingTimeInterval(-86_400))
        let staleRecent = ClipboardHistoryEntry(text: "stale",
                                                copiedAt: retentionNow.addingTimeInterval(-8 * 86_400))
        let stalePinned = ClipboardHistoryEntry(text: "old pin",
                                                copiedAt: retentionNow.addingTimeInterval(-400 * 86_400),
                                                pinnedAt: retentionNow.addingTimeInterval(-400 * 86_400))
        let weekHistory = ClipboardHistoryEditing.retainedEntries(
            [stalePinned, freshRecent, staleRecent],
            recentLimit: 0,
            retentionDays: 7,
            now: retentionNow)
        suite.expect(weekHistory.map(\.id) == [stalePinned.id, freshRecent.id],
               "clipboard history drops recent entries older than the retention days but keeps pinned ones")
        let foreverHistory = ClipboardHistoryEditing.retainedEntries(
            [freshRecent, staleRecent],
            recentLimit: 0,
            retentionDays: 0,
            now: retentionNow)
        suite.expect(foreverHistory.count == 2,
               "clipboard history keeps entries of any age when retention is 0 (forever)")
        let limitAndRetention = ClipboardHistoryEditing.retainedEntries(
            [freshRecent, staleRecent],
            recentLimit: 20,
            retentionDays: 30,
            now: retentionNow)
        suite.expect(limitAndRetention.count == 2,
               "clipboard history keeps entries that are inside both the limit and the retention window")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.clipboardHistoryRetentionDays] as? Int == 0
                && Defaults.sanitizedClipboardHistoryRetentionDays(30) == 30
                && Defaults.sanitizedClipboardHistoryRetentionDays(0) == 0
                && Defaults.sanitizedClipboardHistoryRetentionDays(12) == 0,
               "clipboard history retention defaults to forever and only accepts the offered day counts")
        let retentionLabels = FeatureStrings.clipboardRetention(.enUS)
        suite.expect(retentionLabels.label(days: 0) == "Forever"
                && retentionLabels.label(days: 1) == "1 day"
                && retentionLabels.label(days: 30) == "30 days",
               "clipboard history retention labels name forever, one day and several days")
        let unpinnedOld = ClipboardHistoryEditing.unpinned(stalePinned, now: retentionNow)
        let afterUnpin = ClipboardHistoryEditing.retainedEntries(
            [freshRecent, unpinnedOld, staleRecent],
            recentLimit: 0,
            retentionDays: 7,
            now: retentionNow)
        suite.expect(!unpinnedOld.isPinned
                && afterUnpin.contains { $0.id == stalePinned.id }
                && !afterUnpin.contains { $0.id == staleRecent.id },
               "unpinning an item older than the retention window keeps it as a just-used recent entry")
        let duringEdit = ClipboardHistoryEditing.retainedEntries(
            [freshRecent, staleRecent],
            recentLimit: 0,
            retentionDays: 7,
            ageExemptIDs: [staleRecent.id],
            now: retentionNow)
        suite.expect(duringEdit.map(\.id) == [freshRecent.id, staleRecent.id],
               "an entry open in the editor does not expire while its draft is unsaved")
        let afterEdit = ClipboardHistoryEditing.retainedEntries(
            duringEdit,
            recentLimit: 0,
            retentionDays: 7,
            now: retentionNow)
        suite.expect(afterEdit.map(\.id) == [freshRecent.id],
               "an expired entry is dropped on the first trim after the editor lets it go")
        let previewID = UUID(uuidString: "00000000-0000-0000-0000-000000000101")!
        let nextPreviewID = UUID(uuidString: "00000000-0000-0000-0000-000000000102")!
        let updatedPreview = ClipboardHistoryEntry(id: previewID, text: "updated")
        let nextPreview = ClipboardHistoryEntry(id: nextPreviewID, text: "next")
        suite.expect(ClipboardHistorySelection.previewEntry(preferredID: previewID,
                                                      visibleEntries: [updatedPreview, nextPreview],
                                                      selectedEntry: nextPreview)?.text == "updated",
               "clipboard preview resolves the current payload for its UUID")
        suite.expect(ClipboardHistorySelection.previewEntry(preferredID: previewID,
                                                      visibleEntries: [nextPreview],
                                                      selectedEntry: nextPreview)?.id == nextPreviewID,
               "clipboard search falls back to the selected visible entry")
        suite.expect(ClipboardHistorySelection.previewEntry(preferredID: previewID,
                                                      visibleEntries: [],
                                                      selectedEntry: nil) == nil,
               "clipboard preview clears after removing the final visible entry")
        expectEqual(ClipboardHistoryBatch.combinedText(["First", "Second", "Third"]),
                    "First\nSecond\nThird",
                    "clipboard batch joins selected entries as a single paste")
        suite.expect(ClipboardHistoryBatch.orderedSelectedIndexes(allIDs: ["a", "b", "c", "d"],
                                                           selectedIDs: Set(["d", "b"])) == [1, 3],
               "clipboard batch preserves the visible history order")
        suite.expect(ClipboardHistoryBatch.rangeSelectionIDs(allIDs: ["a", "b", "c", "d"],
                                                       anchor: 3, target: 1) == ["b", "c", "d"],
               "shift-click selects the whole range in either direction")
        suite.expect(ClipboardHistoryBatch.rangeSelectionIDs(allIDs: ["a"], anchor: 9, target: -2) == ["a"],
               "shift-click range clamps out-of-bounds anchors")
        let batchTextA = ClipboardHistoryEntry(text: "alpha")
        let batchTextB = ClipboardHistoryEntry(text: "beta")
        let batchFiles = ClipboardHistoryEntry(text: "", kind: .files,
                                               filePaths: ["/tmp/a.txt", "/tmp/b.txt"])
        let batchImage = ClipboardHistoryEntry(text: "", kind: .image, imageFile: "x.png")
        suite.expect(ClipboardHistoryBatch.pasteMode(for: [batchFiles, batchFiles])
                   == .files(["/tmp/a.txt", "/tmp/b.txt", "/tmp/a.txt", "/tmp/b.txt"]),
               "an all-files selection pastes as the files themselves")
        suite.expect(ClipboardHistoryBatch.pasteMode(for: [batchTextA, batchTextB])
                   == .text("alpha\nbeta"),
               "an all-text selection combines as lines")
        suite.expect(ClipboardHistoryBatch.pasteMode(for: [batchTextA, batchFiles])
                   == .text("alpha\n/tmp/a.txt\n/tmp/b.txt"),
               "a mixed selection combines as text with file paths inlined")
        suite.expect(ClipboardHistoryBatch.pasteMode(for: [batchTextA, batchImage])
                   == .rich([.text("alpha"), .image("x.png")]),
               "a selection with an image pastes as rich text with the image embedded")
        suite.expect(ClipboardHistoryBatch.pasteMode(for: [batchImage, batchFiles])
                   == .rich([.image("x.png"), .text("/tmp/a.txt\n/tmp/b.txt")]),
               "files in a rich selection contribute their paths as text")
        suite.expect(ClipboardHistoryBatch.richPlainText([.text("alpha"), .image("x.png"), .text("beta")])
                   == "alpha\nbeta",
               "the plain-text fallback of a rich batch keeps only the text parts")

        let legacyClipboardJSON = Data("""
        [{"text":"hello","copiedAt":700000000}]
        """.utf8)
        if let legacy = try? JSONDecoder().decode([ClipboardHistoryEntry].self, from: legacyClipboardJSON) {
            suite.expect(legacy.count == 1 && legacy[0].kind == .text && legacy[0].text == "hello"
                   && legacy[0].sourceBundleID == nil,
                   "clipboard histories saved before images, files and source apps decode as text")
        } else {
            suite.expect(false, "clipboard legacy history decodes")
        }
        // The search index is derived at runtime: an entry saves no index of
        // its own, so an older build reads the file exactly as it wrote it.
        let longSavedText = String(repeating: "строка документации\n", count: 400)
        if let encoded = try? JSONEncoder().encode([ClipboardHistoryEntry(text: longSavedText)]),
           let rows = try? JSONSerialization.jsonObject(with: encoded) as? [[String: Any]] {
            suite.expect(rows.count == 1
                         && Set(rows[0].keys) == ["id", "text", "copiedAt", "kind", "filePaths"],
                         "a saved history entry carries no search index key")
        } else {
            suite.expect(false, "clipboard entry encodes to JSON")
        }
        if let encoded = try? JSONEncoder().encode([ClipboardHistoryEntry(text: longSavedText)]),
           let decoded = try? JSONDecoder().decode([ClipboardHistoryEntry].self, from: encoded) {
            suite.expect(decoded.first?.text == longSavedText,
                         "the whole text of a long entry survives a save and load")
        } else {
            suite.expect(false, "a long clipboard entry round-trips")
        }
        var editedTextEntry = ClipboardHistoryEntry(text: "before", pinnedAt: Date(timeIntervalSince1970: 42))
        editedTextEntry.sourceBundleID = "com.apple.TextEdit"
        editedTextEntry.text = ClipboardHistoryEditing.storableText("after") ?? editedTextEntry.text
        if let encoded = try? JSONEncoder().encode([editedTextEntry]),
           let decoded = try? JSONDecoder().decode([ClipboardHistoryEntry].self, from: encoded) {
            suite.expect(decoded.first?.id == editedTextEntry.id
                   && decoded.first?.text == "after"
                   && decoded.first?.pinnedAt == editedTextEntry.pinnedAt
                   && decoded.first?.sourceBundleID == "com.apple.TextEdit",
                   "clipboard text edits persist without losing item identity, pinning or source app")
        } else {
            suite.expect(false, "clipboard text edit round-trips")
        }
        let imageEntry = ClipboardHistoryEntry(text: "",
                                               kind: .image,
                                               imageFile: "a.png",
                                               imageHash: "h1",
                                               imageWidth: 1470,
                                               imageHeight: 956)
        if let encoded = try? JSONEncoder().encode([imageEntry]),
           let decoded = try? JSONDecoder().decode([ClipboardHistoryEntry].self, from: encoded) {
            suite.expect(decoded.first?.kind == .image
                       && decoded.first?.imageFile == "a.png"
                       && decoded.first?.imageWidth == 1470,
                   "clipboard image entries round-trip through storage")
        } else {
            suite.expect(false, "clipboard image entry round-trips")
        }
        expectEqual(imageEntry.preview, "1470×956",
                    "clipboard image preview shows the dimensions")
        suite.expect(imageEntry.searchableText(imageLabel: "Imagem").contains("Imagem"),
               "clipboard image entries match the localized image word in search")
        suite.expect(imageEntry.matchesContent(of: ClipboardHistoryEntry(text: "",
                                                                   kind: .image,
                                                                   imageFile: "b.png",
                                                                   imageHash: "h1")),
               "clipboard image dedupe matches by content hash, not by file")
        suite.expect(!imageEntry.matchesContent(of: ClipboardHistoryEntry(text: "",
                                                                    kind: .image,
                                                                    imageFile: "c.png",
                                                                    imageHash: "h2")),
               "clipboard image dedupe rejects different content")
        suite.expect(!ClipboardHistoryEntry(text: "", kind: .image).matchesContent(
                   of: ClipboardHistoryEntry(text: "", kind: .image)),
               "clipboard image dedupe never matches entries without a hash")
        let filesEntry = ClipboardHistoryEntry(text: "",
                                               kind: .files,
                                               filePaths: ["/Users/a/Documents/Report.pdf",
                                                           "/Users/a/Pictures/Photo.png"])
        expectEqual(filesEntry.preview, "Report.pdf, Photo.png",
                    "clipboard files preview lists the file names")
        suite.expect(filesEntry.plainTextForPaste == filesEntry.filePaths.joined(separator: "\n")
                     && imageEntry.plainTextForPaste == nil,
                     "plain paste writes full file paths in order and excludes images")
        suite.expect(filesEntry.searchableText(imageLabel: "Image").contains("Report.pdf"),
               "clipboard files entries are searchable by file name")
        suite.expect(filesEntry.searchableText(imageLabel: "Image").contains("Image"),
               "clipboard files with images include the localized image label in search")
        suite.expect(ClipboardHistoryImageSupport.isImageFileName("screenshot.PNG"),
               "clipboard image file support recognizes png case-insensitively")
        suite.expect(ClipboardHistoryImageSupport.isImageFileName("photo.jpeg")
               && ClipboardHistoryImageSupport.isImageFileName("picture.heic")
               && ClipboardHistoryImageSupport.isImageFileName("art.webp"),
               "clipboard image file support recognizes standard image extensions")
        suite.expect(!ClipboardHistoryImageSupport.isImageFileName("document.pdf")
               && !ClipboardHistoryImageSupport.isImageFileName("archive.zip"),
               "clipboard image file support rejects non-image extensions")
        suite.expect(filesEntry.matchesContent(of: ClipboardHistoryEntry(text: "",
                                                                   kind: .files,
                                                                   filePaths: filesEntry.filePaths)),
               "clipboard files dedupe matches the same path set")
        suite.expect(!filesEntry.matchesContent(of: ClipboardHistoryEntry(text: "Report.pdf, Photo.png",
                                                                    kind: .text)),
               "clipboard dedupe never crosses kinds")
        expectEqual(ClipboardHistoryPasteboardText.preferredText(webURLString: "http://localhost:3000/page",
                                                                 plainText: "//localhost:3000/page") ?? "",
                    "http://localhost:3000/page",
                    "clipboard history preserves the scheme for scheme-relative browser URLs")
        expectEqual(ClipboardHistoryPasteboardText.preferredText(webURLString: "https://example.com/docs",
                                                                 plainText: "example.com/docs") ?? "",
                    "https://example.com/docs",
                    "clipboard history restores the scheme for scheme-stripped browser URLs")
        expectEqual(ClipboardHistoryPasteboardText.preferredText(webURLString: "https://example.com/docs",
                                                                 plainText: "Open docs") ?? "",
                    "Open docs",
                    "clipboard history keeps ordinary link text when it is not a URL")
        expectEqual(ClipboardHistoryPasteboardText.preferredText(webURLString: "file:///tmp/example.txt",
                                                                 plainText: "/tmp/example.txt") ?? "",
                    "/tmp/example.txt",
                    "clipboard history ignores non-web URL pasteboard types")
        suite.expect(ClipboardHistoryPasteboardText.containsHTMLCells(
                        "<TABLE class='sheet'><TR><TH>total</TH></TR></TABLE>"),
                     "cell markup may include attributes and a single header cell")
        for html in ["<p>chart</p>", "<table></table>",
                     "<table-view><tr><td>chart</td></tr></table-view>",
                     "<table><tr><td><img src='chart.png'></td></tr></table>"] {
            suite.expect(!ClipboardHistoryPasteboardText.containsHTMLCells(html),
                         "rich content and pictures in layout tables keep their image")
        }
        suite.expect(!ClipboardHistorySensitiveText.looksSensitive("http://localhost:3000/page"),
               "clipboard history does not treat normal web URLs as secrets")
        suite.expect(ClipboardHistorySensitiveText.looksSensitive("https://example.com/callback?token=abc"),
               "clipboard history still skips URLs containing a credential value")
        for text in [
            "echo password",
            "security find-generic-password -h",
            "grep -R token Sources",
            "Error: unexpected token near ')'",
            "Authorization failed. Please sign in again.",
            "This command prints the secret name, not its value.",
            "let tokenCount = 42\nprint(tokenCount)",
            "password",
            "tokenizer",
            "/etc/passwd",
            "https://example.com/docs/token-authentication",
            "https://example.com/password/reset",
            "TOKEN=",
            "TOKEN=\"\"",
            "{\"password\": \"\"}",
            "TOKEN=\nordinary output on the next line",
            "command --token",
            "command --password ''",
            "max_tokens = 4096",
            "token_count: 5",
            "tokens_used: 1234",
            "password_reset_url: https://example.com",
            "passwordless: true",
            "command --token-count 5"
        ] {
            suite.expect(!ClipboardHistorySensitiveText.looksSensitive(text),
                         "clipboard history keeps ordinary terminal text: \(text)")
        }
        for text in [
            "password=hunter2",
            "PASSWORD = hunter2",
            "export GITHUB_TOKEN=exampleCredential",
            "client_secret: exampleCredential",
            "api_key=exampleCredential",
            "apiKey: exampleCredential",
            "sessionToken=exampleCredential",
            "command --password hunter2",
            "command --access-token 'example credential'",
            "command --api-key exampleCredential",
            "{\"password\": \"example credential\"}",
            "Authorization: Bearer exampleCredential",
            "curl -H 'Authorization: Bearer exampleCredential' https://example.com",
            "ordinary output\nexport ACCESS_TOKEN=exampleCredential\nmore output",
            "🔐 export ACCESS_TOKEN=exampleCredential",
            "https://example.com/callback?access_token=exampleCredential",
            "aws_secret_access_key = exampleCredential/Value",
            "SECRET_KEY = 'example-credential'",
            "{\"secretKey\": \"exampleCredential\"}",
            "STRIPE_SECRET_KEY=exampleCredential",
            "JWT_SECRET_KEY: exampleCredential",
            "password_confirmation: hunter2",
            "PASSWORD2 = hunter2",
            "PASSWORD_2: hunter2",
            "SECRET_KEY_BASE=exampleCredential",
            "private_key = exampleCredential",
            "command --secret-key exampleCredential"
        ] {
            suite.expect(ClipboardHistorySensitiveText.looksSensitive(text),
                         "clipboard history still excludes credential assignments and headers: \(text)")
        }
        suite.expect(ClipboardHistorySensitiveText.looksSensitive("abc1234567890-xyz-abc"),
               "clipboard history still skips compact secret-looking text")
        // Issue #423: an identifier code is ordinary content to copy around,
        // and losing it is what stopped people from leaving the skip on.
        suite.expect(!ClipboardHistorySensitiveText.looksSensitive("3f2504e0-4f89-11d3-9a0c-0305e82c3301"),
               "clipboard history keeps a plain identifier code")
        suite.expect(!ClipboardHistorySensitiveText.looksSensitive("3F2504E0-4F89-11D3-9A0C-0305E82C3301"),
               "clipboard history keeps an identifier code written in capitals")
        suite.expect(!ClipboardHistorySensitiveText.looksSensitive("{3f2504e0-4f89-11d3-9a0c-0305e82c3301}"),
               "clipboard history keeps an identifier code wrapped in braces")
        suite.expect(ClipboardHistorySensitiveText.looksSensitive("3f2504e0-4f89-11d3-9a0c-0305e82c33x1"),
               "a string that only resembles an identifier code is still treated as a secret")
        suite.expect(ClipboardHistorySensitiveText.looksSensitive("3f2504e04f8911d39a0c0305e82c3301!x"),
               "dropping the dashes does not turn a secret into an identifier code")
        // The mark an app puts on the pasteboard when it hands over a secret.
        // It travels with every item, so one read of the pasteboard types
        // answers for a mark written on its own item too (measured).
        suite.expect(ClipboardHistorySensitiveText.isConcealed(["public.utf8-plain-text",
                                                          ClipboardHistorySensitiveText
                                                              .concealedPasteboardType]),
               "clipboard history leaves out content an app marked as a secret")
        suite.expect(!ClipboardHistorySensitiveText.isConcealed(["public.utf8-plain-text",
                                                            "NSStringPboardType"]),
               "ordinary copied text carries no secret mark")
        expectEqual(ClipboardHistorySensitiveText.concealedPasteboardType,
                    "org.nspasteboard.ConcealedType",
                    "the secret mark keeps the exact name the apps that write it use")
        // A dictation app marks the text it pastes and then takes back.
        suite.expect(ClipboardHistorySensitiveText.isTransient(["public.utf8-plain-text",
                                                          "org.nspasteboard.TransientType"]),
               "clipboard history leaves out content its app is about to take back")
        suite.expect(ClipboardHistorySensitiveText.isTransient(["org.nspasteboard.AutoGeneratedType"]),
               "clipboard history leaves out content an app made up rather than copied")
        suite.expect(!ClipboardHistorySensitiveText.isTransient(["public.utf8-plain-text",
                                                           "NSStringPboardType"]),
               "ordinary copied text is not a paste about to be taken back")

        // MARK: Separated link copies

        // Issue #2411: links copied together arrive as one block, not one
        // link — a line break from several selected tabs, a tab between the
        // cells of a spreadsheet row — and reading that as a single URL
        // merges and re-encodes it.
        let multiLineLinks = "https://a.example/x?q=1\nhttps://b.example/y?q=2"
        expectEqual(ClipboardHistoryPasteboardText.preferredText(webURLString: nil,
                                                                 plainText: multiLineLinks) ?? "",
                    multiLineLinks,
                    "clipboard history keeps a multi-line copy of tab links multi-line instead of collapsing it into one percent-encoded URL")
        expectEqual(ClipboardHistoryPasteboardText.preferredText(webURLString: nil,
                                                                 plainText: "\nhttps://a.example/path\n") ?? "",
                    "https://a.example/path",
                    "clipboard history still trims a single URL wrapped in surrounding newlines")
        // A spreadsheet row arrives tab-separated rather than one URL per
        // line, and `url` escapes a tab the same way it escapes a break.
        let tabSeparatedLinks = "https://a.example/x?q=1\thttps://b.example/y?q=2"
        expectEqual(ClipboardHistoryPasteboardText.preferredText(webURLString: nil,
                                                                plainText: tabSeparatedLinks) ?? "",
                    tabSeparatedLinks,
                    "clipboard history keeps a tab-separated copy of links as copied instead of collapsing it into one percent-encoded URL")
        expectEqual(ClipboardHistoryPasteboardText.preferredText(webURLString: "https://a.example/x?q=1",
                                                                plainText: multiLineLinks) ?? "",
                    multiLineLinks,
                    "clipboard history keeps every link in a multi-line copy when the first link also arrives as the web URL type instead of replacing the text with just that one link")
        expectEqual(ClipboardHistoryPasteboardText.preferredText(webURLString: nil,
                                                                plainText: "  https://a.example/path  ") ?? "",
                    "https://a.example/path",
                    "clipboard history still accepts a single URL surrounded by blank spaces")

        for copied in [
            "//a.example/x\n//b.example/y",
            "//a.example/x\r\n//b.example/y",
            "//a.example/x\t//b.example/y",
            "//a.example/x additional text",
            "//a.example/x\u{00A0}//b.example/y",
        ] {
            expectEqual(ClipboardHistoryPasteboardText.preferredText(webURLString: "https://a.example/x",
                                                                    plainText: copied) ?? "",
                        copied,
                        "a structured URL cannot replace separated scheme-less text with only its first link")
        }
        for path in ["a%20b", "a%0Ab"] {
            let url = "https://a.example/\(path)"
            expectEqual(ClipboardHistoryPasteboardText.preferredText(webURLString: url,
                                                                    plainText: "//a.example/\(path)") ?? "",
                        url,
                        "a single scheme-less URL with encoded whitespace still restores its scheme")
        }

        ClipboardHistoryWriteTests.run(suite)
        ClipboardHistoryImageEditorTests.run(suite)
        ClipboardHistoryAccessTests.run(suite)

        let pasteboardAccess = GeneralPasteboardAccess(label: "Vorssaint.Tests.PasteboardAccess")
        let pasteboardGroup = DispatchGroup()
        let pasteboardStateLock = NSLock()
        var activePasteboardOperations = 0
        var maximumPasteboardOperations = 0
        for _ in 0..<16 {
            pasteboardGroup.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                pasteboardAccess.async {
                    pasteboardStateLock.lock()
                    activePasteboardOperations += 1
                    maximumPasteboardOperations = max(maximumPasteboardOperations,
                                                       activePasteboardOperations)
                    pasteboardStateLock.unlock()
                    usleep(1_000)
                    pasteboardStateLock.lock()
                    activePasteboardOperations -= 1
                    pasteboardStateLock.unlock()
                    pasteboardGroup.leave()
                }
            }
        }
        suite.expect(pasteboardGroup.wait(timeout: .now() + 5) == .success,
               "pasteboard access operations finish without deadlock")
        suite.expect(maximumPasteboardOperations == 1,
               "pasteboard access serializes concurrent service work")

        // The freeze this lane exists to prevent (issue #887): a read stuck
        // behind an app that promised pasteboard content and stopped answering
        // holds the lane, and any caller that waited for it would be frozen
        // with it. Wedge the lane, then ask for work from the main thread: the
        // ask must return at once and the answer must arrive later, on main.
        let wedgeReleased = DispatchSemaphore(value: 0)
        pasteboardAccess.async { wedgeReleased.wait() }
        // Released on its own, so a caller that waited for the lane comes out
        // measurably late instead of hanging the whole test run.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.3) {
            wedgeReleased.signal()
        }
        var laneAnswer: Int?
        var laneAnsweredOnMain = false
        let askedAt = Date()
        pasteboardAccess.async({ 887 }, then: { value in
            laneAnswer = value
            laneAnsweredOnMain = Thread.isMainThread
        })
        let askDuration = Date().timeIntervalSince(askedAt)
        suite.expect(askDuration < 0.1,
               "asking the wedged pasteboard lane for work returns without waiting "
                   + "(took \(askDuration)s)")
        suite.expect(laneAnswer == nil, "the wedged lane has not answered yet")
        let laneDeadline = Date().addingTimeInterval(5)
        while laneAnswer == nil, Date() < laneDeadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        suite.expect(laneAnswer == 887, "the queued work runs once the lane comes free")
        suite.expect(laneAnsweredOnMain, "the pasteboard lane answers on the main queue")
        let pastePlainSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/QuickTools/PastePlainService.swift",
            encoding: .utf8)) ?? ""
        suite.expect(pastePlainSource.contains("GeneralPasteboardAccess.shared.async"),
               "paste as plain text reads the clipboard on the lane, not on the main thread")
        // Ordering out keeps a sheet attached, so a Clear unpinned question
        // left open would come back with its old count on the next opening.
        let historySource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/Clipboard/ClipboardHistoryService.swift",
            encoding: .utf8)) ?? ""
        let hideBody = historySource.components(separatedBy: "    func hideHistoryWindow(").dropFirst().first?
            .components(separatedBy: "    func rememberPasteTarget").first ?? ""
        suite.expect(hideBody.contains("panel.endSheet(sheet)")
                     && (hideBody.range(of: "endSheet")?.lowerBound ?? hideBody.endIndex)
                        < (hideBody.range(of: "orderOut")?.lowerBound ?? hideBody.startIndex)
                     && historySource.contains("event.window === panel, panel.attachedSheet == nil"),
               "the history window ends an open confirmation before hiding and leaves its keys to it")
        suite.expect((hideBody.range(of: "captureIfChanged(historyPanelClosing: true)")?.lowerBound ?? hideBody.endIndex)
                        < (hideBody.range(of: "orderOut")?.lowerBound ?? hideBody.startIndex),
               "the history window reads a copy made in it as its own before it leaves the screen")
        let panelClipboardSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/MenuPanel/PanelClipboardView.swift",
            encoding: .utf8)) ?? ""
        suite.expect(panelClipboardSource.contains("if inNotch { confirmClearAboveIsland(ids) } else { clearingIDs = ids }")
                     && panelClipboardSource.contains("NSAlert.confirmAboveIsland("),
               "inside the island the clipboard panel asks above it instead of hanging a sheet from it")
        for (terminated, trusted, expected) in [
            (true, true, ["beep"]),
            (false, false, ["activate", "prompt", "activate", "beep"]),
            (false, true, ["activate", "paste"]),
        ] {
            let host = QuickPasteHost()
            host.trusted = trusted
            let app = QuickPasteHost.App(isTerminated: terminated)
            host.paste(app)
            if !trusted { host.paste(app) }
            suite.expect(host.events == expected,
                   "quick paste beeps or asks for Accessibility when it cannot paste, found \(host.events)")
        }
        func heldPaste(_ change: (QuickPasteHost) -> Void) -> [String] {
            let host = QuickPasteHost()
            host.holdsDelayedWork = true
            host.paste(QuickPasteHost.App(isTerminated: false))
            change(host)
            host.runDelayedWork()
            return host.events
        }
        let undisturbed = heldPaste { _ in }
        suite.expect(undisturbed == ["activate", "paste"],
               "a delayed list paste goes out when nothing changed, found \(undisturbed)")
        let keyPanel = QuickPasteHost.Panel()
        keyPanel.isVisible = true
        keyPanel.isKeyWindow = true
        suite.expect(heldPaste { $0.keyWindow = keyPanel } == ["activate"],
                     "opening a nonactivating window during the delay cancels paste despite the same frontmost app")
        let overlay = QuickPasteHost()
        overlay.keyWindow = keyPanel
        overlay.paste(QuickPasteHost.App(isTerminated: false))
        suite.expect(overlay.events.isEmpty, "a late write leaves an already focused nonactivating window alone")
        keyPanel.isKeyWindow = false
        overlay.paste(QuickPasteHost.App(isTerminated: false, processIdentifier: 811))
        suite.expect(overlay.pasteTargetPIDs == [811], "a resigned panel lets paste reach the captured process")
        let noPID = QuickPasteHost()
        noPID.paste(QuickPasteHost.App(isTerminated: false, processIdentifier: -1))
        suite.expect(noPID.events.isEmpty, "an unavailable process id cannot receive a paste")
        let changedCopy = heldPaste { $0.setClipboard("New copy before Paste") }
        suite.expect(changedCopy == ["activate"], "replacing the clipboard during the delay prevents a paste")
        let reopened = heldPaste { host in
            host.quickWindowPresentationID = UUID()
            host.panel?.isVisible = true
        }
        suite.expect(reopened == ["activate"],
               "reopening the list drops its waiting paste, found \(reopened)")
        let reopenedOffscreen = heldPaste { host in host.quickWindowPresentationID = UUID() }
        suite.expect(reopenedOffscreen == ["activate"],
               "a newer presentation drops the waiting paste before its window is up, found \(reopenedOffscreen)")
        let stillUp = heldPaste { host in host.panel?.isVisible = true }
        suite.expect(stillUp == ["activate"],
               "a history window still on screen gets no paste, found \(stillUp)")
        let switched = heldPaste { host in
            host.frontmost = QuickPasteHost.App(isTerminated: false, bundleIdentifier: "com.example.other",
                                                processIdentifier: 502)
        }
        suite.expect(switched == ["activate"],
               "switching to another app before the paste goes out sends nothing, found \(switched)")
        let backToSameApp = heldPaste { host in
            host.frontmost = QuickPasteHost.App(isTerminated: false, processIdentifier: 501)
        }
        suite.expect(backToSameApp == ["activate", "paste"],
               "the app is matched by its process, not its object, found \(backToSameApp)")
        let quit = heldPaste { host in host.frontmost = nil }
        suite.expect(quit == ["activate"],
               "with no app in front the paste is dropped, found \(quit)")
        let latePick = QuickPasteHost()
        let pickedIn = latePick.quickWindowPresentationID
        latePick.quickWindowPresentationID = UUID()
        latePick.pasteIntoPreviousApp(QuickPasteHost.App(isTerminated: false), presentation: pickedIn,
                                     changeCount: latePick.pasteboard.changeCount)
        suite.expect(latePick.events.isEmpty,
               "a list copy that lands after the list reopened pastes nothing, found \(latePick.events)")
        let lateWrite = QuickPasteHost()
        let lateTarget = QuickPasteHost.App(isTerminated: false, processIdentifier: 501)
        let currentApp = QuickPasteHost.App(isTerminated: false, processIdentifier: 502)
        lateWrite.frontmost = lateTarget
        lateWrite.pasteTargetApp = lateTarget
        lateWrite.panel?.isVisible = true
        lateWrite.holdsPasteboardWork = true
        lateWrite.copyQuickEntry(ClipboardHistoryEntry(text: "Saved list entry"))
        lateWrite.frontmost = currentApp
        lateWrite.holdsPasteboardWork = false
        lateWrite.runPasteboardWork()
        suite.expect(lateWrite.events.isEmpty && lateWrite.frontmost === currentApp
                     && lateWrite.pasteboard.text == "Saved list entry",
                     "switching apps before the list write completes preserves the new focus and copies without pasting")
        let shelfPaste = QuickPasteHost()
        shelfPaste.quickLayout = .cards
        let target = QuickPasteHost.App(isTerminated: false)
        let presentation = shelfPaste.quickWindowPresentationID
        let shelfCount = shelfPaste.pasteboard.changeCount
        shelfPaste.pasteIntoShelfTarget(target, presentation: presentation, changeCount: shelfCount, stackRequest: nil)
        suite.expect(shelfPaste.events.isEmpty, "a closed shelf does not reactivate an app the user left")
        shelfPaste.frontmost = target
        shelfPaste.pasteIntoShelfTarget(target, presentation: presentation, changeCount: shelfCount, stackRequest: nil)
        suite.expect(shelfPaste.events == ["paste"] && shelfPaste.pasteTargetPIDs == [target.processIdentifier],
                     "a shelf paste goes to the verified process")
        shelfPaste.setClipboard("New copy after shelf wrote")
        shelfPaste.pasteIntoShelfTarget(target, presentation: presentation, changeCount: shelfCount, stackRequest: nil)
        suite.expect(shelfPaste.events == ["paste"], "an intervening copy cancels paste from a closed shelf")

        shelfPaste.quickWindowPresentationID = UUID()
        shelfPaste.events.removeAll()
        let stackRequest = ClipboardPasteStack.Request(entryID: UUID())
        shelfPaste.pasteIntoShelfTarget(target, presentation: presentation,
                                        changeCount: shelfPaste.pasteboard.changeCount, stackRequest: stackRequest)
        suite.expect(shelfPaste.events == ["stack request ended"],
                     "losing the shelf presentation releases a stack request for retry")
        for bundleID in ["com.microsoft.rdc.macos", "com.microsoft.rdc.mac"] {
            let host = QuickPasteHost()
            host.paste(QuickPasteHost.App(isTerminated: false, bundleIdentifier: bundleID))
            suite.expect(host.events == ["activate"],
                   "quick paste into a remote desktop session leaves the pick on the clipboard, found \(host.events)")
        }
        let unnamed = QuickPasteHost()
        unnamed.paste(QuickPasteHost.App(isTerminated: false, bundleIdentifier: nil))
        suite.expect(unnamed.events == ["activate", "paste"],
               "quick paste still pastes into an app without a bundle identifier, found \(unnamed.events)")
        for trusted in [true, false] {
            let host = QuickPasteHost()
            host.trusted = trusted
            host.paste(nil)
            suite.expect(host.events.isEmpty,
                   "quick paste with no target app stays a silent copy, found \(host.events)")
        }

    }
}

/// History mutations run their production observer without touching the system
/// pasteboard. A saved-text edit must not claim that the clipboard changed.
enum ClipboardPreviewContract {
    class CommandSearchFixture {
        typealias ClipboardHistoryService = Service
        weak var searchedClipboardHistory: Service?
        var clipboardHistoryChanges: AnyCancellable?
        enum Mode { case search }
        enum Source { case clipboard }
        let mode = Mode.search
        let activeCategory: Source? = nil
        var isVisible = true
        var enabled = true
        func isEnabled(_ source: Source) -> Bool { enabled }
        var render: () -> Void = {}
        func refreshResults() { render() }
    }

    class Fixture {
        func pruneQuickBatchSelection() {}
        let pasteStack = OSAllocatedUnfairLock(initialState: ClipboardPasteStack())
        let shelfPasteSession = OSAllocatedUnfairLock(initialState: UUID())
        var pasteStackStatus = ClipboardPasteStack.Status()
        var pasteStackCount: Int { pasteStackStatus.count }
        var isRunning = true
        var latestPasteboardEntry: ClipboardHistoryEntry?
        var entriesStamp = 0
        var searchCache = ClipboardHistorySearchCache()
        var filterCache: [ClipboardHistorySearchSurface: ClipboardHistorySearchResults] = [:]
        var deferredSearchWork: [ClipboardHistorySearchSurface: Task<Void, Never>] = [:]
        let objectWillChange = PassthroughSubject<Void, Never>()
        var pendingWrite: ((Bool) -> Void)?
        func writeToPasteboard(_ list: [ClipboardHistoryEntry], plainText: String?,
                               expectedChangeCount: Int?, canStartWrite: (() -> Bool)?, completion: @escaping (Int?) -> Void) {
            pendingWrite = { copied in completion(copied ? 1 : nil) }
        }
        var encodedHistoryByteLimit = ClipboardHistoryEditing.maxEncodedHistoryBytes
        var editingEntryID: UUID?
        func save() {}
        var quickLayout = ClipboardHistoryLayout.list
        var quickSourcePickerPresented = false
        var quickTypePickerPresented = false
        var quickFilter = ClipboardShelfFilter()
        var pinboards: [ClipboardPinboard] = []
        var quickSelectionID: UUID?
        var quickSelectionIsVisible = false
        var quickBatchEntryIDs: Set<UUID> = []
        var keyboardSelectionPointer: NSPoint?
        enum NSSound { static func beep() {} }
        enum NSCursor { static func setHiddenUntilMouseMoves(_ hidden: Bool) {} }
        enum NSEvent { static let mouseLocation = NSPoint.zero }
        enum UserDefaults {
            struct Preferences {
                var skipSensitive = Defaults.registeredDefaults[
                    DefaultsKey.clipboardHistoryFilterSensitiveText] as? Bool ?? true
                var includeImages = false
                var ignoreTransient = true
                func set(_ value: Data, forKey key: String) {}
                func integer(forKey key: String) -> Int { Defaults.registeredDefaults[key] as? Int ?? 0 }
                func bool(forKey key: String) -> Bool {
                    if key == DefaultsKey.clipboardHistoryIgnoreTransient { return ignoreTransient }
                    if key == DefaultsKey.clipboardHistoryFilterSensitiveText { return skipSensitive }
                    if key == DefaultsKey.clipboardHistoryIncludeImagesFiles { return includeImages }
                    return false
                }
            }
            static var standard = Preferences()
        }
        let capturedEntry = PassthroughSubject<ClipboardHistoryEntry, Never>()
        func looksSensitive(_ text: String) -> Bool {
            ClipboardHistorySensitiveText.looksSensitive(text)
        }
    }

    private static func stackSurvivesHistoryChanges(_ suite: TestSuite) {
        let recent = ClipboardHistoryEntry(text: "First queued clip")
        let pinned = ClipboardHistoryEntry(text: "Second queued clip", pinnedAt: Date())
        let service = Service()
        service.quickLayout = .cards
        service.setEntries([pinned, recent, ClipboardHistoryEntry(text: "Unqueued clip")])
        service.addToPasteStack(recent)
        service.addToPasteStack(pinned)

        service.promote(recent.text, source: "com.example.editor", keepsSource: false)
        suite.expect(service.pasteStackCount == 2 && service.latestPasteboardEntry?.id == recent.id,
                     "recopying a queued clip preserves its identity and keeps it queued")
        service.togglePin(pinned)
        suite.expect(service.pasteStackCount == 2 && service.entries.first?.id == pinned.id
                     && service.entries.first?.isPinned == false,
                     "unpinning changes history order and keeps the clip queued")

        let queued = service.pasteStack.withLock { stack -> [UUID] in
            guard let first = stack.beginPaste(), stack.post(first, shortcut: { true }),
                  let second = stack.beginPaste() else { return [] }
            return [first.entryID, second.entryID]
        }
        suite.expect(queued == [recent.id, pinned.id],
                     "recopying and unpinning preserve the original stack order")
    }

    static func run(_ suite: TestSuite) {
        stackSurvivesHistoryChanges(suite)
        let current = ClipboardHistoryEntry(text: "Actual clipboard text")
        let other = ClipboardHistoryEntry(text: "Another saved copy")
        let service = Service()
        service.setEntries([current, other])
        service.latestPasteboardEntry = current
        suite.expect(service.updateText(other, to: "Edited unrelated item")
                     && service.latestPasteboardEntry == current,
                     "editing another history item preserves the actual latest copy")
        suite.expect(service.updateText(current, to: current.text)
                     && service.latestPasteboardEntry == current,
                     "accepting an unchanged history item preserves its clipboard preview")
        var pinned = current
        pinned.pinnedAt = Date()
        service.setEntries([pinned, other])
        suite.expect(service.latestPasteboardEntry == pinned,
                     "changing pin metadata retains the preview of identical copied content")
        suite.expect(service.updateText(pinned, to: "Edited but never copied")
                     && service.entries.first?.text == "Edited but never copied"
                     && service.latestPasteboardEntry == nil,
                     "editing the current saved item cannot advertise text that was never copied")
        service.setEntries([current, other])
        service.latestPasteboardEntry = current
        service.setEntries([other])
        suite.expect(service.latestPasteboardEntry == nil,
                     "removing the current entry still clears its menu-bar preview")
        service.setEntries([current, other])
        service.latestPasteboardEntry = current
        service.togglePin(current)
        suite.expect(service.latestPasteboardEntry?.text == current.text
                     && service.latestPasteboardEntry?.isPinned == true,
                     "the production pin move restores unchanged clipboard content")
        service.togglePin(service.entries.first { $0.id == current.id }!)
        suite.expect(service.latestPasteboardEntry?.text == current.text
                     && service.latestPasteboardEntry?.isPinned == false,
                     "the production unpin move retains unchanged clipboard content")
        service.latestPasteboardEntry = nil
        service.copy(current) { _ in }
        suite.expect(service.updateText(current, to: "Edited while copy was pending"),
                     "history can be edited while a pasteboard write awaits completion")
        service.pendingWrite?(true)
        service.pendingWrite = nil
        suite.expect(service.latestPasteboardEntry?.text == current.text
                     && service.entries.first { $0.id == current.id }?.text == "Edited while copy was pending",
                     "copy completion advertises exactly the older payload actually written")
        service.togglePin(service.entries.first { $0.id == current.id }!)
        suite.expect(service.latestPasteboardEntry == nil,
                     "pinning after a delayed copy cannot replace its preview with an uncopied edit")
        let a = ClipboardHistoryEntry(text: "A"), b = ClipboardHistoryEntry(text: "B")
        let c = ClipboardHistoryEntry(text: "C"), d = ClipboardHistoryEntry(text: "D")
        var orderSeenByCompletion: [String] = []
        func reuse(_ entries: [ClipboardHistoryEntry], copied: Bool) {
            let done: (Bool) -> Void = { _ in orderSeenByCompletion = service.entries.map(\.text) }
            if entries.count == 1 { service.copy(entries[0], completion: done) } else { service.copy(entries, completion: done) }
            service.pendingWrite?(copied)
            service.pendingWrite = nil
        }
        service.setEntries([a, b, c, d])
        reuse([c], copied: true)
        suite.expect(service.entries.map(\.text) == ["C", "A", "B", "D"],
                     "an entry pasted from the history moves to the top, as copying it again elsewhere does")
        suite.expect(orderSeenByCompletion == ["C", "A", "B", "D"],
                     "the copy's completion already sees the new order, so an open list can scroll to the entry")
        service.setEntries([a, b, c, d])
        reuse([c], copied: false)
        suite.expect(service.entries.map(\.text) == ["A", "B", "C", "D"], "a write that failed leaves the order alone")
        service.setEntries([a, b, c, d])
        let stampBeforeBatch = service.entriesStamp
        reuse([d, b], copied: true)
        suite.expect(service.entries.map(\.text) == ["D", "B", "A", "C"],
                     "a pasted selection moves to the top in the order it was pasted")
        suite.expect(service.entriesStamp == stampBeforeBatch + 1,
                     "a pasted selection reorders the history in one update")
        var p = ClipboardHistoryEntry(text: "P")
        p.pinnedAt = Date()
        service.setEntries([p, a, b])
        reuse([b], copied: true)
        suite.expect(service.entries.map(\.text) == ["P", "B", "A"],
                     "a pasted recent entry tops the recent ones and stays below the pinned")
        let q = ClipboardHistoryEntry(text: "Q", copiedAt: Date(timeIntervalSinceNow: -60), pinnedAt: Date())
        let r = ClipboardHistoryEntry(text: "R", pinnedAt: Date())
        service.setEntries([p, q, r, a, b])
        reuse([q, b], copied: true)
        suite.expect(service.entries.map(\.text) == ["P", "Q", "R", "B", "A"]
                     && service.entries[1].copiedAt > Date(timeIntervalSinceNow: -30),
                     "a pasted pinned entry keeps its place and its shortcut, and only its time changes")
        let image = ClipboardHistoryEntry(text: "", kind: .image, imageFile: "saved.png")
        service.setEntries([image])
        service.latestPasteboardEntry = image
        var pinnedImage = image
        pinnedImage.pinnedAt = Date()
        service.setEntries([pinnedImage])
        suite.expect(service.latestPasteboardEntry == pinnedImage,
                     "immutable image content keeps its preview even when a legacy entry lacks a hash")

        // Escaped backslashes double in the saved file: two of these pinned
        // entries fit in 5,000 bytes and three do not.
        var heavy = (0..<3).map { ClipboardHistoryEntry(text: String(repeating: "\\", count: 1_000 + $0)) }
        heavy[0].pinnedAt = Date()
        heavy[1].pinnedAt = Date()
        service.setEntries(heavy)
        service.encodedHistoryByteLimit = 5_000
        service.togglePin(heavy[2])
        suite.expect(service.entries == heavy,
                     "a pin the saved file cannot hold beside the other pinned items is refused")
        suite.expect(!service.updateText(heavy[0], to: String(repeating: "\\", count: 1_500))
                     && service.entries == heavy,
                     "an edit that makes the pinned items too large for the saved file is refused")
        suite.expect(service.updateText(heavy[2], to: String(repeating: "\\", count: 1_500)),
                     "an unpinned item can still grow, since saving trims it instead")
        service.togglePin(heavy[0])
        suite.expect(service.entries.first { $0.id == heavy[0].id }?.isPinned == false,
                     "unpinning is never refused by the size of the saved file")

        let counted = ClipboardHistoryEntry(text: "Counted by the confirmation")
        let copiedLater = ClipboardHistoryEntry(text: "Copied while the confirmation was open")
        var pinnedLater = ClipboardHistoryEntry(text: "Pinned while the confirmation was open")
        pinnedLater.pinnedAt = Date()
        service.setEntries([pinnedLater, copiedLater, counted])
        service.clearRecent([counted.id: counted.copiedAt, pinnedLater.id: pinnedLater.copiedAt])
        suite.expect(service.entries.map(\.id) == [pinnedLater.id, copiedLater.id],
                     "clearing deletes only the unpinned items the confirmation counted")
        let recopied = ClipboardHistoryEntry(text: "Counted, then copied again while the confirmation was open",
                                             copiedAt: Date(timeIntervalSinceNow: -60))
        let stillCounted = ClipboardHistoryEntry(text: "Counted and left alone")
        service.setEntries([recopied, stillCounted])
        let confirmed = service.recentEntriesSnapshot
        var copiedAgain = recopied
        copiedAgain.copiedAt = Date()
        service.setEntries([copiedAgain, stillCounted])
        service.clearRecent(confirmed)
        suite.expect(confirmed.count == 2 && service.entries.map(\.id) == [recopied.id],
                     "an entry copied again while the confirmation is open survives the clear")

        var pinnedItem = ClipboardHistoryEntry(text: "Candidate Alpha")
        pinnedItem.pinnedAt = Date()
        let recentItem = ClipboardHistoryEntry(text: "Candidate Beta")
        service.setEntries([pinnedItem, recentItem])
        let zeroCandidates = service.searchCache.candidates(for: service.entries, stamp: service.entriesStamp, imageLabel: "Image")
        let zeroMatches = ClipboardHistorySearch.rankedIndexes(candidates: zeroCandidates, matching: "nomatch")
        suite.expect(zeroMatches.isEmpty, "search finds no matches")
        suite.expect(service.searchCache.cachedEntryCount == 2 && service.searchCache.candidateCount == 2,
                     "search cache retains folded entries and candidates even with no matches")

        service.setEntries(service.entries.filter(\.isPinned))
        suite.expect(!service.searchCache.isCached(id: recentItem.id),
                     "clearing recent history immediately evicts unpinned item without a search")
        suite.expect(service.searchCache.isCached(id: pinnedItem.id),
                     "clearing recent history preserves pinned folded entry in search cache")
        suite.expect(service.searchCache.cachedEntryCount == 1,
                     "search cache retains exactly remaining pinned entry count without search")
        suite.expect(service.searchCache.candidateCount == 0,
                     "service search candidate list cleared on clearing recent history")
        service.filterCache[.quick] = ("recent", service.entriesStamp, "Image", [recentItem])
        service.setEntries([pinnedItem])
        suite.expect(service.filterCache.isEmpty,
                     "history mutation drops the retained filtered result texts without a search")

        suite.expect(service.updateText(pinnedItem, to: "Modified Alpha content"),
                     "service text edit succeeds")
        suite.expect(!service.searchCache.isCached(id: pinnedItem.id),
                     "service text edit evicts replaced text from search cache without a search")
        suite.expect(service.searchCache.cachedEntryCount == 0,
                     "search cache has no stale folded entries after edit")

        let repopulatedA = ClipboardHistoryEntry(text: "Candidate Gamma")
        let repopulatedB = ClipboardHistoryEntry(text: "Candidate Delta")
        service.setEntries([repopulatedA, repopulatedB])
        _ = service.searchCache.candidates(for: service.entries, stamp: service.entriesStamp, imageLabel: "Image")
        suite.expect(service.searchCache.cachedEntryCount == 2, "search cache repopulated")
        service.setEntries([])
        suite.expect(service.searchCache.cachedEntryCount == 0 && service.searchCache.candidateCount == 0,
                     "clearing service entries immediately purges search cache without performing another search")

        var pinnedNote = ClipboardHistoryEntry(text: "Beta pinned notes")
        pinnedNote.pinnedAt = Date()
        let routerEntry = ClipboardHistoryEntry(text: "Alpha router config")
        let blendEntry = ClipboardHistoryEntry(text: "Gamma alpha blend")
        service.setEntries([pinnedNote, routerEntry, blendEntry])
        let foldsAtStart = service.searchCache.foldCount
        let firstPass = service.filteredEntries(matching: "alpha")
        suite.expect(firstPass.map(\.text) == ["Alpha router config", "Gamma alpha blend"],
                     "production search ranks the prefix match first")
        suite.expect(service.searchCache.foldCount == foldsAtStart + 3, "production search folds each entry exactly once")
        suite.expect(service.searchCache.candidateCount == 3, "production search populates the candidate cache")
        suite.expect(service.filterCache[.quick]?.query == "alpha", "production search caches its result")
        let keystrokePass = service.filteredEntries(matching: "alph")
        suite.expect(keystrokePass.map(\.text) == firstPass.map(\.text),
                     "keystroke search returns the same ranking")
        suite.expect(service.searchCache.foldCount == foldsAtStart + 3,
                     "keystroke search reuses folded entries without refolding")
        let whitespacePass = service.filteredEntries(matching: "   ")
        suite.expect(whitespacePass.count == 3, "whitespace query returns every entry")
        suite.expect(service.searchCache.foldCount == foldsAtStart + 3, "whitespace query performs no folds")
        suite.expect(service.filterCache[.quick]?.result.count == 3, "whitespace query caches the full list")
        let nonePass = service.filteredEntries(matching: "nomatch")
        suite.expect(nonePass.isEmpty, "unmatched query returns nothing")
        suite.expect(service.searchCache.cachedEntryCount == 3 && service.searchCache.candidateCount == 3,
                     "unmatched query still holds the folded cache, as the review comment describes")
        service.setEntries([pinnedNote])
        suite.expect(!service.searchCache.isCached(id: routerEntry.id) && !service.searchCache.isCached(id: blendEntry.id),
                     "clearing through the production path evicts deleted text without another search")
        suite.expect(service.searchCache.foldCount == foldsAtStart + 3, "eviction itself performs no folds")
        let pinnedPass = service.filteredEntries(matching: "beta")
        suite.expect(pinnedPass.map(\.text) == ["Beta pinned notes"], "next search finds the surviving entry")
        suite.expect(service.searchCache.foldCount == foldsAtStart + 3, "the survivor's fold is reused by the next search")
        suite.expect(service.updateText(pinnedNote, to: "Beta edited notes"), "edit succeeds")
        let editedPass = service.filteredEntries(matching: "edited")
        suite.expect(editedPass.map(\.text) == ["Beta edited notes"], "search sees the edited text")
        suite.expect(service.searchCache.foldCount == foldsAtStart + 4, "only the edited entry refolds")
        overlappingSearches(suite)
        searchFolding(suite)
        if ProcessInfo.processInfo.environment["VORSSAINT_CLIPBOARD_SEARCH_SMOKE"] == "1" {
            measureSearch(suite)
        }
        quickSelection(suite)
        sourceAppSearch(suite)
        shelfSearchScope(suite)
        pinboardLifecycle(suite)
        textSearchBatch(suite)
        shelfPreviewAndEmoji(suite)
        shelfCardSizing(suite)
        visibleLinkThumbnails(suite)
        promotedSource(suite)
        sensitiveText(suite)
    }

    private static func shelfSearchScope(_ suite: TestSuite) {
        let service = Service()
        service.quickLayout = .cards
        let work = UUID()
        let browser = "example.browser"
        var note = ClipboardHistoryEntry(text: "Needle notes", pinnedAt: Date(), pinboardID: work)
        var savedLink = ClipboardHistoryEntry(text: "https://example.com/needle",
                                               pinnedAt: Date(), pinboardID: UUID())
        let pinned = ClipboardHistoryEntry(text: "https://example.net/needle", pinnedAt: Date())
        var recentLink = ClipboardHistoryEntry(text: "https://example.org/other")
        let recentNote = ClipboardHistoryEntry(text: "Needle checklist")
        note.sourceBundleID = browser
        savedLink.sourceBundleID = browser
        recentLink.sourceBundleID = browser
        let entries = [note, savedLink, pinned, recentLink, recentNote]
        service.setEntries(entries)
        service.setQuickCollection(.pinboard(work))
        suite.expect(service.filteredQuickEntries == [note], "Cards browse the selected pinboard")

        service.beginQuickShelfSearch()
        suite.expect(service.filteredQuickEntries == entries, "Cards open search across all collections")
        service.quickQuery = "needle"
        let matches = service.filteredQuickEntries.map(\.id)
        suite.expect(matches.count == 4 && Set(matches) == Set([note.id, savedLink.id, pinned.id, recentNote.id]),
                     "content search returns matches from other boards, Pinned and history exactly once")

        service.setQuickSourceApp(browser)
        service.setQuickContentType(.link)
        suite.expect(service.filteredQuickEntries == [savedLink],
                     "content and type search intersect with the selected source across boards")
        service.quickQuery = ""
        suite.expect(service.filteredQuickEntries == [savedLink, recentLink],
                     "source and type filters search across collections without a text query")

        service.quickBatchEntryIDs = [recentLink.id]
        service.quickSelectionID = recentLink.id
        service.clearQuickShelfSearch()
        suite.expect(service.quickFilter.collection == .pinboard(work)
                     && service.filteredQuickEntries == [note] && service.quickBatchEntryIDs.isEmpty
                     && service.selectedQuickEntry == note,
                     "closing search restores the original pinboard and drops the search selection")

        service.quickLayout = .list
        service.quickQuery = "needle"
        suite.expect(service.filteredQuickEntries == [note], "List search keeps its existing collection scope")
    }

    private static func sourceAppSearch(_ suite: TestSuite) {
        let browserID = "example.browser"
        let editorID = "example.editor"
        var browserNote = ClipboardHistoryEntry(text: "Release notes")
        browserNote.sourceBundleID = browserID
        var browserLink = ClipboardHistoryEntry(text: "https://example.com")
        browserLink.sourceBundleID = browserID
        var editorNote = ClipboardHistoryEntry(text: "Release checklist")
        editorNote.sourceBundleID = editorID
        let unknown = ClipboardHistoryEntry(text: "Release date")

        let service = Service()
        service.setEntries([editorNote, browserNote, browserLink, unknown])
        let apps = ClipboardHistorySourceApp.fromEntries(service.entries) { id in
            ClipboardHistorySourceApp(id: id, name: id == browserID ? "Bráve Browser" : "Text Editor")
        }
        let suggested = ClipboardHistorySourceApp.suggestions(in: apps, for: " BR ")
        suite.expect(apps.map(\.id) == [browserID, editorID] && suggested.map(\.id) == [browserID],
                     "source suggestions deduplicate apps and match a typed name without case or accents")
        let noteApps = [
            ClipboardHistorySourceApp(id: "example.goodnotes", name: "Goodnotes"),
            ClipboardHistorySourceApp(id: "example.notes", name: "Notes"),
            ClipboardHistorySourceApp(id: "example.notesplus", name: "Notes Plus"),
        ]
        let noteSuggestions = ClipboardHistorySourceApp.suggestions(in: noteApps, for: "notes")
        suite.expect(noteSuggestions.map(\.id) == ["example.notes", "example.notesplus", "example.goodnotes"],
                     "Tab's first suggestion favors the exact name, then a prefix over a substring")

        service.quickQuery = " br "
        service.quickSourcePickerPresented = true
        service.quickBatchEntryIDs = [editorNote.id]
        service.quickSelectionID = editorNote.id
        service.setQuickSourceApp(suggested.first?.id, completingQuery: true)
        suite.expect(!service.quickSourcePickerPresented && service.quickQuery.isEmpty
                     && service.filteredQuickEntries.map(\.id) == [browserNote.id, browserLink.id],
                     "completing an app search activates its source filter and clears the typed app name")
        suite.expect(service.quickEntriesForPrimaryAction().map(\.id) == [browserNote.id],
                     "Return targets the visible app result instead of the earlier selection")

        service.quickQuery = "release"
        suite.expect(service.filteredQuickEntries.map(\.id) == [browserNote.id],
                     "content search narrows results within the selected source")
        service.setQuickSourceApp(nil)
        suite.expect(service.quickQuery == "release" && Set(service.filteredQuickEntries.map(\.id)) ==
                     Set([browserNote.id, editorNote.id, unknown.id]),
                     "clearing the source filter preserves the text query and finds entries with no source")
    }

    private static func pinboardLifecycle(_ suite: TestSuite) {
        let service = Service()
        let clip = ClipboardHistoryEntry(text: "https://example.org/release",
                                         copiedAt: Date.distantPast)
        let other = ClipboardHistoryEntry(text: "release notes")
        service.setEntries([other, clip])
        guard let work = service.createPinboard(named: "  Work ", assigningEntryID: clip.id),
              let reference = service.createPinboard(named: "Reference") else {
            suite.expect(false, "both named pinboards were created")
            return
        }
        suite.expect(service.entries.first?.id == clip.id
                     && service.entries.first?.pinboardID == work.id
                     && service.entries.last == other,
                     "creating a pinboard pins the card that opened the menu")
        suite.expect(service.createPinboard(named: "Vanished", assigningEntryID: UUID()) == nil
                     && service.pinboards == [work, reference],
                     "creating from a removed card leaves the pinboards unchanged")
        service.setQuickCollection(.pinboard(work.id))
        service.quickQuery = "release"
        service.setQuickContentType(.link)
        suite.expect(work.name == "Work" && service.filteredQuickEntries.map(\.id) == [clip.id],
                     "pinboard membership, content type and text search intersect")
        suite.expect(ClipboardHistoryEditing.retainedEntries(service.entries, recentLimit: 1, retentionDays: 1)
            .contains(where: { $0.id == clip.id }), "a saved pinboard clip survives history expiry")

        service.assignPinboard(reference.id, to: clip)
        suite.expect(service.filteredQuickEntries.isEmpty && service.entries.first?.pinboardID == reference.id,
                     "moving a clip removes it from its earlier pinboard")
        guard let moved = service.entries.first else { return }
        service.assignPinboard(nil, to: moved)
        service.setQuickCollection(.pinned)
        suite.expect(service.filteredQuickEntries.map(\.id) == [clip.id],
                     "removing a clip from its board keeps it in Pinned")

        service.assignPinboard(reference.id, to: clip)
        service.setQuickCollection(.pinboard(reference.id))
        service.deletePinboard(reference.id)
        suite.expect(service.quickFilter.collection == .pinned
                     && service.filteredQuickEntries.map(\.id) == [clip.id]
                     && service.pinboards.map(\.id) == [work.id],
                     "deleting a pinboard preserves its clip and opens Pinned")
        let stored = try? JSONEncoder().encode(service.entries)
        let restored = stored.flatMap { try? JSONDecoder().decode([ClipboardHistoryEntry].self, from: $0) }
        suite.expect(restored?.first?.isPinned == true && restored?.first?.pinboardID == nil,
                     "saved history persists a pin without pinboard membership")

        service.assignPinboard(work.id, to: clip)
        service.setQuickCollection(.pinboard(work.id))
        service.quickBatchEntryIDs = [clip.id]
        service.togglePin(clip)
        service.removeSelectedQuickEntries()
        suite.expect(service.filteredQuickEntries.isEmpty && service.entries.contains(where: { $0.id == clip.id }),
                     "a batch delete cannot delete a clip that left the current pinboard")
        let swiftColor = ClipboardHistoryEntry(text: "Color(red: 0.200, green: 0.400, blue: 0.600)")
        suite.expect(swiftColor.shelfContentType == .color, "color filters include the app's Swift color format")
    }

    private static func visibleLinkThumbnails(_ suite: TestSuite) {
        let urls = (0..<30).map { URL(string: "https://example.test/clip/\($0)")! }
        let visible = Array(urls.dropLast())
        var cache = ClipboardShelfThumbnails<Int>()
        cache.setVisible(urls)
        for (index, url) in urls.enumerated() {
            suite.expect(cache.nextURL == url, "the next visible link is attempted in display order")
            cache.finish(url, snapshot: index < visible.count ? index : nil)
        }
        suite.expect(cache.nextURL == nil && visible.allSatisfy { cache.snapshots[$0] != nil },
                     "all visible thumbnails stay pinned even above the reuse budget")
        cache.setVisible([])
        suite.expect(cache.snapshots.count == 24, "offscreen snapshots return to budget")
        cache.setVisible(urls)
        suite.expect(cache.nextURL == nil, "eviction or a failed thumbnail cannot restart a fetch in this presentation")
        cache.reset()
        suite.expect(cache.nextURL == urls.first && cache.snapshots.isEmpty,
                     "reopening the shelf permits a fresh attempt")
    }

    private static func shelfCardSizing(_ suite: TestSuite) {
        let layouts: [(viewport: CGSize, vertical: Bool, side: CGFloat)] = [
            (CGSize(width: 1200, height: 280), false, 232),
            (CGSize(width: 280, height: 840), true, 232),
        ]
        for (viewport, vertical, side) in layouts {
            let square = CGSize(width: side, height: side)
            let one = ClipboardShelfCardLayout.cardSize(in: viewport, entryCount: 1, vertical: vertical,
                                                       legacyScrollerWidth: 15)
            let many = ClipboardShelfCardLayout.cardSize(in: viewport, entryCount: 40, vertical: vertical)
            let scrolled = ClipboardShelfCardLayout.cardSize(in: viewport, entryCount: 40, vertical: vertical,
                                                            legacyScrollerWidth: 15)
            suite.expect(one == square && many == square,
                         "cards fill the shelf depth as squares regardless of the result count")
            suite.expect(scrolled == CGSize(width: side - 15, height: side - 15),
                         "cards stay square when the legacy scrollbar needs room")
        }

        let tight = ClipboardShelfCardLayout.cardSize(in: CGSize(width: 1040, height: 280), entryCount: 4,
                                                     vertical: false, legacyScrollerWidth: 15)
        suite.expect(tight == CGSize(width: 230, height: 230),
                     "slightly smaller squares fit the whole row when that avoids a legacy scrollbar")
    }

    private static func shelfPreviewAndEmoji(_ suite: TestSuite) {
        for address in ["file:///tmp/local.html", "custom://app/resource", "https://user:secret@example.org"] {
            suite.expect(ClipboardHistoryEntry(text: address).shelfLink == nil,
                         "the shelf never offers to load file URLs, custom schemes or URL credentials")
        }
        suite.expect(ClipboardHistoryEntry(text: "https://example.org/path").shelfLink != nil,
                     "a plain HTTPS clip can open a web preview")

        let screen = CGRect(x: -1920, y: 45, width: 1920, height: 1050)
        let innerCorners: [ClipboardShelfEdge: RectangleCornerRadii] = [
            .bottom: RectangleCornerRadii(topLeading: 22, topTrailing: 22),
            .top: RectangleCornerRadii(bottomLeading: 22, bottomTrailing: 22),
            .left: RectangleCornerRadii(bottomTrailing: 22, topTrailing: 22),
            .right: RectangleCornerRadii(topLeading: 22, bottomLeading: 22),
        ]
        for edge in ClipboardShelfEdge.allCases {
            let shelf = edge.frame(in: screen)
            let preview = edge.previewFrame(beside: shelf, within: screen)
            let gap: CGFloat
            switch edge {
            case .top: gap = shelf.minY - preview.maxY
            case .bottom: gap = preview.minY - shelf.maxY
            case .left: gap = preview.minX - shelf.maxX
            case .right: gap = shelf.minX - preview.maxX
            }
            let availableWidth = screen.width - (edge.isVertical ? shelf.width : 0)
            let availableHeight = screen.height - (edge.isVertical ? 0 : shelf.height)
            suite.expect(screen.contains(preview) && gap >= 0 && gap <= 12
                         && preview.width >= availableWidth * 0.9 && preview.height >= availableHeight * 0.9,
                         "the \(edge.rawValue) preview fills the display area next to the shelf")
            let card = CGRect(x: shelf.minX + 24, y: shelf.minY + 24, width: 80, height: 80)
            let anchored = edge.previewFrame(beside: shelf, within: screen, alignedTo: card)
            let movesTowardCard = edge.isVertical ? anchored.midY < preview.midY : anchored.midX < preview.midX
            let cardGap: CGFloat
            switch edge {
            case .top: cardGap = card.minY - anchored.maxY
            case .bottom: cardGap = anchored.minY - card.maxY
            case .left: cardGap = anchored.minX - card.maxX
            case .right: cardGap = card.minX - anchored.maxX
            }
            suite.expect(movesTowardCard && screen.contains(anchored) && (0...3).contains(cardGap),
                         "the \(edge.rawValue) preview moves toward the card along the shelf")
            suite.expect(edge.cornerRadii(22) == innerCorners[edge],
                         "only the \(edge.rawValue) shelf corners that face the desktop are rounded")
        }

        let service = Service()
        guard let work = service.createPinboard(named: "Work", emoji: "👩🏽‍💻") else {
            suite.expect(false, "pinboard with emoji was created")
            return
        }
        let encoded = try? JSONEncoder().encode(service.pinboards)
        suite.expect(ClipboardPinboard.decode(encoded).first?.label == "👩🏽‍💻 Work",
                     "a composed Unicode emoji survives pinboard storage")
        service.renamePinboard(work.id, to: work.name, emoji: "📁")
        suite.expect(service.pinboards.first?.emoji == "📁", "editing a board updates its emoji")
        suite.expect(ClipboardPinboard.emoji(from: "1") == nil && ClipboardPinboard.emoji(from: "🚀📁") == nil,
                     "the icon field accepts one emoji grapheme")
    }

    private static func textSearchBatch(_ suite: TestSuite) {
        let service = Service()
        let visible = ClipboardHistoryEntry(text: "Aurora release")
        let hidden = ClipboardHistoryEntry(text: "Team lunch")
        service.setEntries([hidden, visible])
        service.quickBatchEntryIDs = [hidden.id, visible.id]
        service.quickQuery = "aurora"
        suite.expect(service.quickEntriesForPrimaryAction().map(\.id) == [visible.id],
                     "a text search restricts a batch to the visible results")
        service.removeSelectedQuickEntries()
        suite.expect(service.entries.map(\.id) == [hidden.id],
                     "a batch delete under text search retains the hidden entry")
    }

    private static func sensitiveText(_ suite: TestSuite) {
        let defaultService = Service()
        for text in [
            "export GITHUB_TOKEN=exampleCredential",
            "/Users/example/project2026/package.json",
            "abc1234567890-xyz-abc",
            "Error: unexpected token near ')'"
        ] {
            defaultService.promote(text, source: "com.mitchellh.ghostty", keepsSource: false)
            suite.expect(defaultService.entries.first?.text == text,
                         "production history records unmarked terminal text by default: \(text)")
        }
        Fixture.UserDefaults.standard.skipSensitive = true
        defer { Fixture.UserDefaults.standard.skipSensitive = false }
        let service = Service()
        let terminalText = "Error: unexpected token near ')'"
        let terminalApp = "com.mitchellh.ghostty"
        service.promote(terminalText, source: terminalApp, keepsSource: false)
        suite.expect(service.entries.map(\.text) == [terminalText]
                     && service.latestPasteboardEntry?.sourceBundleID == terminalApp,
                     "production history saves ordinary terminal output with the sensitive filter enabled")
        let credential = "export GITHUB_TOKEN=exampleCredential"
        service.promote(credential, source: terminalApp, keepsSource: false)
        suite.expect(service.entries.map(\.text) == [terminalText],
                     "production history still excludes a terminal credential with the filter enabled")
        Fixture.UserDefaults.standard.skipSensitive = false
        service.promote(credential, source: terminalApp, keepsSource: false)
        suite.expect(service.entries.map(\.text) == [credential, terminalText],
                     "disabling the sensitive text heuristic still permits unmarked credential text")
    }

    /// A copy taken out of the history's own panel is of an entry already
    /// there, so it must not take away the app that entry shows.
    private static func promotedSource(_ suite: TestSuite) {
        let service = Service()
        var fromEditor = ClipboardHistoryEntry(text: "Copied in an editor")
        fromEditor.sourceBundleID = "com.example.editor"
        let other = ClipboardHistoryEntry(text: "Another copy")
        service.setEntries([other, fromEditor])
        func rename(_ title: String, whileChecking: () -> Void = {}) -> Bool? {
            var saved: Bool?
            service.renameEntry(fromEditor.id, to: title) { saved = $0 }
            whileChecking()
            let deadline = Date().addingTimeInterval(5)
            while saved == nil && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            return saved
        }

        let originalLimit = service.encodedHistoryByteLimit
        let originalEntries = service.entries
        service.encodedHistoryByteLimit = (try? JSONEncoder().encode(originalEntries).count) ?? 1
        suite.expect(rename(String(repeating: "x", count: 100)) == false && service.entries == originalEntries,
                     "renaming near the encoded limit cannot evict another clipboard entry")
        service.encodedHistoryByteLimit = originalLimit
        let newer = ClipboardHistoryEntry(text: "Copied while renaming")
        suite.expect(rename("Stale title", whileChecking: { service.setEntries([newer, fromEditor]) }) == false
                     && service.entries == [newer, fromEditor],
                     "a finished rename cannot overwrite newer history")
        service.setEntries(originalEntries)
        suite.expect(rename("  Release snippet  ") == true, "rename accepts a trimmed title")
        service.promote("Copied in an editor", source: nil, keepsSource: true)
        let encoded = try? JSONEncoder().encode(service.entries)
        let restored = encoded.flatMap { try? JSONDecoder().decode([ClipboardHistoryEntry].self, from: $0) }
        suite.expect(restored?.first?.customTitle == "Release snippet"
                     && restored?.first?.text == fromEditor.text
                     && service.filteredEntries(matching: "release snippet").map(\.id) == [fromEditor.id],
                     "the title survives a repeat copy and reload and is searchable without changing paste content")
        suite.expect(service.entries.map(\.id) == [fromEditor.id, other.id]
                     && service.entries.first?.sourceBundleID == "com.example.editor",
                     "an entry copied again out of the history panel moves up and keeps the app it came from")
        service.promote("Copied in an editor", source: "com.example.browser", keepsSource: false)
        suite.expect(service.entries.first?.id == fromEditor.id
                     && service.entries.first?.sourceBundleID == "com.example.browser",
                     "an entry copied again in another app takes the app that copied it this time")
        service.promote("Part of an entry", source: nil, keepsSource: true)
        suite.expect(service.entries.first?.text == "Part of an entry"
                     && service.entries.first?.sourceBundleID == nil,
                     "new text copied out of the history panel names no app")
    }

    /// The window's highlight is what Return pastes, so it has to stay on the
    /// entry the arrow keys chose while the history changes under it.
    private static func quickSelection(_ suite: TestSuite) {
        let service = Service()
        let a = ClipboardHistoryEntry(text: "A"), b = ClipboardHistoryEntry(text: "B")
        let c = ClipboardHistoryEntry(text: "C"), fresh = ClipboardHistoryEntry(text: "Copied while open")
        service.setEntries([a, b, c])
        suite.expect(service.selectedQuickEntry == a, "before any arrow key, Return pastes the newest entry")
        service.moveQuickSelection(1)
        service.moveQuickSelection(1)
        suite.expect(service.selectedQuickEntry == b, "the second arrow press highlights the second entry")
        service.setEntries([fresh, a, b, c])
        suite.expect(service.selectedQuickEntry == b,
                     "a copy arriving above the highlight leaves it on the entry Return will paste")
        service.moveQuickSelection(1)
        suite.expect(service.selectedQuickEntry == c, "the next arrow press moves on from where the highlight is")
        service.moveQuickSelection(-1)
        service.removeSelectedQuickEntries()
        suite.expect(service.entries == [fresh, a, c] && service.selectedQuickEntry == c,
                     "deleting the highlighted entry highlights the one that took its place")
    }

    private static func overlappingSearches(_ suite: TestSuite) {
        let service = Service()
        let command = CommandSearch()
        let firstPanel = ClipboardHistorySearchSurface.view(UUID())
        let secondPanel = ClipboardHistorySearchSurface.view(UUID())
        let prefix = String(repeating: "x", count: ClipboardHistoryEntry.indexCharacters) + " "
        let old = ClipboardHistoryEntry(text: prefix + "find old")
        let newest = ClipboardHistoryEntry(text: prefix + "find new")
        service.setEntries([old])
        var commandRows: [UUID] = []
        command.observeClipboardSearch(service)
        command.render = { [weak command] in
            commandRows = service.filteredEntries(matching: "find", surface: .commandBar,
                onDeferredResults: { [weak command] in command?.refreshClipboardSearch() }).map(\.id)
        }
        command.refreshClipboardSearch()
        service.setEntries([newest]) // cancels the original tail scan before it can notify the bar
        var abandoned = 0, surviving = 0
        _ = service.filteredEntries(matching: "find", surface: firstPanel) { abandoned += 1 }
        _ = service.filteredEntries(matching: "new", surface: secondPanel) { surviving += 1 }
        service.cancelSearch(on: firstPanel)
        let deadline = Date().addingTimeInterval(3)
        while (commandRows != [newest.id] || surviving == 0) && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        suite.expect(commandRows == [newest.id] && abandoned == 0 && surviving == 1,
                     "a mutation restarts the visible command bar's cancelled search while closing one panel leaves the other alive")
        service.setEntries([])
        let clearedBy = Date().addingTimeInterval(1)
        while !commandRows.isEmpty && Date() < clearedBy { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        suite.expect(commandRows.isEmpty, "clearing history removes previously searchable command rows without another keystroke")
        command.stopClipboardSearch()
        command.isVisible = false
        var hiddenRefreshes = 0
        command.render = { hiddenRefreshes += 1 }
        service.setEntries([old])
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        suite.expect(hiddenRefreshes == 0 && command.clipboardHistoryChanges == nil,
                     "a closed command bar releases its search and ignores later copies")
    }

    private static func measureSearch(_ suite: TestSuite) {
        let service = Service()
        let panelSurface = ClipboardHistorySearchSurface.view(UUID()), islandSurface = ClipboardHistorySearchSurface.view(UUID())
        let prefix = String(repeating: "alpha ", count: 2048)
        var documents = (0..<256).map { ClipboardHistoryEntry(text: prefix + "deep target-\($0)!") }
        service.setEntries(documents)
        let start = ProcessInfo.processInfo.systemUptime
        let first = service.filteredEntries(matching: "alpha")
        let indexed = ProcessInfo.processInfo.systemUptime
        documents[17].text += " unique edit"
        service.setEntries(documents)
        let edited = ProcessInfo.processInfo.systemUptime
        var command = false, panel = false
        _ = service.filteredEntries(matching: "unique edit", surface: .commandBar, onDeferredResults: { command = true })
        _ = service.filteredEntries(matching: "target-93!", surface: panelSurface, onDeferredResults: { panel = true })
        for step in 0..<32 { _ = service.filteredEntries(matching: "superseded-\(step)", surface: islandSurface) }
        let deadline = Date().addingTimeInterval(6)
        while (!command || !panel) && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        let completed = ProcessInfo.processInfo.systemUptime
        suite.expect(first.count == documents.count && service.searchCache.foldCount == documents.count + 1,
                     "the 256-document history refolds exactly one edit")
        suite.expect(command && panel && service.filterCache[.commandBar]?.result.map(\.id) == [documents[17].id]
                        && service.filterCache[panelSurface]?.result.map(\.id) == [documents[93].id],
                     "parallel clipboard consumers find their own deep matches under rapid typing")
        var deliveredAfterClear = false
        _ = service.filteredEntries(matching: "target-10!", surface: islandSurface, onDeferredResults: { deliveredAfterClear = true })
        service.setEntries([])
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        suite.expect(!deliveredAfterClear && service.filterCache.isEmpty && service.deferredSearchWork.isEmpty
                         && service.searchCache.cachedEntryCount == 0,
                     "clearing cancels all jobs and drops the saved documents and result caches")
        print(String(format: "256 synthetic documents, initial index %.1f ms, edit %.1f ms, concurrent tail results %.1f ms",
                     (indexed-start)*1000, (edited-indexed)*1000, (completed-edited)*1000))
    }

    /// #1885: typing searches the history once per keystroke, so the folded
    /// text has to be reused between keystrokes and still rank exactly as a
    /// fresh fold would.
    private static func searchFolding(_ suite: TestSuite) {
        var pinned = ClipboardHistoryEntry(text: "Token CLEANUP\tnote")
        pinned.pinnedAt = Date()
        let texts = ["Deploy checklist final", "Final database\ndeploy plan", "Reunião com João"]
        let entries = [pinned] + texts.map { ClipboardHistoryEntry(text: $0) }
        let service = Service()
        service.setEntries(entries)
        let unfolded = entries.enumerated().map { index, entry in
            ClipboardHistorySearchCandidate(index: index, text: entry.text, isPinned: entry.isPinned)
        }
        for query in ["deploy final", "cleanup token", "reuniao JOAO", "plan deploy", "missing", "", "  "] {
            let expected = ClipboardHistorySearch.rankedIndexes(candidates: unfolded, matching: query)
                .map { entries[$0].id }
            suite.expect(service.filteredEntries(matching: query).map(\.id) == expected,
                         "searching folded history text ranks \"\(query)\" like a fresh fold")
        }

        service.searchCache.clear()
        _ = service.filteredEntries(matching: "")
        suite.expect(service.searchCache.cachedEntryCount == 0,
                     "an empty search lists the history without folding it")

        let foldsBeforeSearch = service.searchCache.foldCount
        _ = service.filteredEntries(matching: "d")
        suite.expect(service.searchCache.foldCount == foldsBeforeSearch + entries.count,
                     "a search folds the history once for the next keystroke")
        _ = service.filteredEntries(matching: "de")
        suite.expect(service.searchCache.foldCount == foldsBeforeSearch + entries.count,
                     "the next keystroke reuses the folded history instead of folding it again")

        let added = ClipboardHistoryEntry(text: "Sentinel copied later")
        service.setEntries(entries + [added])
        suite.expect(service.filteredEntries(matching: "sentinel").map(\.id) == [added.id],
                     "a history change folds the new text and drops the old fold")
        suite.expect(service.searchCache.foldCount == foldsBeforeSearch + entries.count + 1,
                     "only the new entry refolds after a history change")

        // A document runs past the index, so the opening is searched at once
        // and the rest arrives from the deferred pass over the full text.
        var document = String(repeating: "Серверная конфигурация nginx и логи приложения. ", count: 3_600)
        let deepMarker = "уникальныймаркервглубинедокумента"
        document += deepMarker
        document += String(repeating: " хвост документа", count: 3_600)
        let documentEntry = ClipboardHistoryEntry(text: document)
        let shortNote = ClipboardHistoryEntry(text: "Short note about nginx")
        let deepService = Service()
        deepService.setEntries([shortNote, documentEntry])
        suite.expect(deepService.filteredEntries(matching: deepMarker).isEmpty,
                     "the indexed pass alone cannot see a match deep inside a long entry")
        let islandSurface = ClipboardHistorySearchSurface.view(UUID())
        let panelSurface = ClipboardHistorySearchSurface.view(UUID())
        var refreshedCommandBar = false
        _ = deepService.filteredEntries(matching: " хвост", surface: .commandBar,
                                        onDeferredResults: { refreshedCommandBar = true })
        _ = deepService.filteredEntries(matching: "", surface: islandSurface)
        var deepMatches = deepService.filteredEntries(matching: deepMarker)
        let deepDeadline = Date().addingTimeInterval(5)
        while deepMatches.isEmpty && Date() < deepDeadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
            deepMatches = deepService.filteredEntries(matching: deepMarker)
        }
        suite.expect(deepMatches.map(\.id) == [documentEntry.id],
                     "the deferred pass appends the deep match once the typing settles")
        while !refreshedCommandBar && Date() < deepDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        suite.expect(refreshedCommandBar && deepService.filteredEntries(matching: " хвост", surface: .commandBar)
                        .map(\.id) == [documentEntry.id],
                     "the command bar and quick window both receive their deep results while the island browses")
        let rankedService = Service()
        let filler = String(repeating: ".", count: ClipboardHistoryEntry.indexCharacters)
        let partials = (0..<4).map { ClipboardHistoryEntry(text: "a tool-needle-\($0)") }
        let pinnedDeep = ClipboardHistoryEntry(text: filler + " needle", pinnedAt: Date())
        let improved = ClipboardHistoryEntry(text: "partial-needle " + filler + " needle")
        let tied = ClipboardHistoryEntry(text: filler + " needle")
        let corpus = partials + [pinnedDeep, improved, tied]
        rankedService.setEntries(corpus)
        var completedSurfaces = Set<ClipboardHistorySearchSurface>()
        for surface in [panelSurface, .commandBar] {
            let instant = rankedService.filteredEntries(matching: "needle", surface: surface) {
                completedSurfaces.insert(surface)
            }
            suite.expect(!instant.contains(pinnedDeep) && instant.contains(improved),
                         "a search returns prefix matches immediately before ranking the full documents")
        }
        let rankedDeadline = Date().addingTimeInterval(3)
        while completedSurfaces.count < 2 && Date() < rankedDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        let whole = corpus.enumerated().map { ClipboardHistorySearchCandidate(index: $0.offset, text: $0.element.text,
                                                                              isPinned: $0.element.isPinned, limit: .max) }
        let expected = ClipboardHistorySearch.rankedIndexes(candidates: whole, matching: "needle").map { corpus[$0].id }
        for surface in [panelSurface, .commandBar] {
            let final = rankedService.filteredEntries(matching: "needle", surface: surface).map(\.id)
            suite.expect(completedSurfaces.contains(surface) && final == expected
                            && Array(final.prefix(3)) == [pinnedDeep.id, improved.id, tied.id],
                         "final ranking promotes deep whole words and pins before the command bar limit and breaks ties in history order")
        }
        var boundary = ClipboardHistoryEntry(text: String(repeating: "x", count: ClipboardHistoryEntry.indexCharacters))
        deepService.setEntries([boundary])
        _ = deepService.filteredEntries(matching: "boundary")
        boundary.text += " boundary"
        deepService.setEntries([boundary])
        var boundaryIDs = deepService.filteredEntries(matching: "boundary").map(\.id)
        let boundaryDeadline = Date().addingTimeInterval(3)
        while boundaryIDs.isEmpty && Date() < boundaryDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            boundaryIDs = deepService.filteredEntries(matching: "boundary").map(\.id)
        }
        suite.expect(boundaryIDs == [boundary.id], "appending to an exact-length index makes its suffix searchable")
        _ = deepService.filteredEntries(matching: "absent")
        deepService.setEntries([])
        suite.expect(deepService.deferredSearchWork.isEmpty && deepService.filterCache.isEmpty,
                     "clearing history cancels pending readers and releases every cached search")
        deepService.setEntries([shortNote, documentEntry])
        suite.expect(deepService.filteredEntries(matching: "nginx").map(\.id) == [shortNote.id, documentEntry.id],
                     "an indexed match keeps its place above the deferred one")
    }
}
