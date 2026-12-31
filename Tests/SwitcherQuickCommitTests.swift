// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics

/// The production source prefetch runs beside window-server metadata. These
/// checks exercise the unchanged candidate rules, reusable capture and history
/// reconciliation while generations and window sets can change.
///
/// These checks look at what the walk produced: the windows it listed, the
/// app it named as the source, and what it did when the session was gone.
enum SwitcherQuickCommitTests {
    typealias Enumerator = SwitcherFullscreenScopeTests.Enumerator
    typealias Bridge = SwitcherFullscreenScopeTests.Bridge

    final class HistoryFixture {
        struct FrontToBack {
            let windows: [CGWindowID]
            let apps: [pid_t]
        }
        let stateLock = NSLock()
        var recording = true
        var windowHistory: [CGWindowID] = [1, 2]
        var appHistory: [pid_t] = [1]
        var focusHistory = WindowFocusHistory()
        var latestActivation: WindowActivation?
        var provisionalSelection: (request: WindowFocusHistory.Request, activation: WindowActivation)?
        var observedPID: pid_t?
        var observerNeedsRetry = false
        var focusRefreshPending = false
        var installations = 0
        var installSucceeds = true
        var watcherJobs: [() -> Void] = []
        var deferWatcher = false
        func performOnWatcher(_ work: @escaping () -> Void) {
            if deferWatcher { watcherJobs.append(work) } else { work() }
        }
        func drainWatcher() {
            while !watcherJobs.isEmpty { watcherJobs.removeFirst()() }
        }
        let lifecycleLock = NSLock()
        let shouldStopWatcher = false
        var pendingRetry: (() -> Void)?
        func AXIsProcessTrusted() -> Bool { true }
        func cancelRetry(reason: String) { pendingRetry = nil }
        func detachObserver(reason: String) { observedPID = nil }
        func scheduleRetry(after delay: TimeInterval, _ retry: @escaping () -> Void) { pendingRetry = retry }
        func installObserver(for pid: pid_t) -> Bool {
            installations += 1
            guard installSucceeds else { return false }
            observedPID = pid
            return true
        }
        var frontmostPID: pid_t?
        func scheduleConfirmation(deadline: SwitcherHoverSelectionTests.Instant, execute: @escaping () -> Void) {
            guard frontmostPID != nil else { return }
            SwitcherHoverSelectionTests.Queue.main.asyncAfter(deadline: deadline, execute: execute)
        }
        func finishTravel(visible: Bool, frontmost: pid_t? = nil, superseded: Bool = false) {
            guard let activation = focusHistory.travel,
                  let outcome = activation.finish(visible: visible, superseded: superseded) else {
                preconditionFailure("travel must have one live activation")
            }
            endSpaceHop(activation, outcome: outcome, frontmostPID: frontmost)
        }
        var readAXFocus: (pid_t) -> CGWindowID? = { _ in nil }
        var windows: [CGWindowID] { windowHistory }
        var apps: [pid_t] { appHistory }
    }

    private static let frame = CGRect(x: 0, y: 0, width: 900, height: 600)

    private static func surface(id: CGWindowID, owner: pid_t) -> [String: Any] {
        [kCGWindowNumber as String: NSNumber(value: id),
         kCGWindowOwnerPID as String: NSNumber(value: owner),
         kCGWindowLayer as String: NSNumber(value: 0),
         kCGWindowBounds as String: ["X": 0, "Y": 0, "Width": 900, "Height": 600],
         kCGWindowIsOnscreen as String: NSNumber(value: true),
         kCGWindowAlpha as String: NSNumber(value: 1),
         kCGWindowName as String: "Window \(id)"]
    }

    private static func described(_ ids: [CGWindowID]) -> Enumerator.AccessibilityWindowSnapshotList {
        var ordered: [(id: CGWindowID, snapshot: Enumerator.AccessibilityWindowSnapshot)] = []
        var byID: [CGWindowID: Enumerator.AccessibilityWindowSnapshot] = [:]
        for id in ids {
            let window = Enumerator.AccessibilityWindowSnapshot(
                title: "Window \(id)", frame: frame, isMinimized: false,
                isFullscreen: false, isNativeFullscreen: false)
            ordered.append((id, window))
            byID[id] = window
        }
        return .init(ordered: ordered, byID: byID)
    }

    private static func checkObserverReconciliation(_ suite: TestSuite) {
        let interrupted = HistoryFixture()
        let source = interrupted.focusHistory.activate(10)!
        interrupted.observedPID = 10
        interrupted.readAXFocus = { [weak interrupted] _ in
            let selection = WindowActivation()
            interrupted?.recordSwitch(to: nil, pid: 20, from: 1, activation: selection)
            interrupted?.beginActivation(selection)
            selection.stopWrites()
            return 2
        }
        interrupted.retargetObserver(request: source)
        suite.expect(interrupted.windows == [1, 2] && interrupted.pendingRetry != nil,
                     "an app-only cancellation during a notification rejects the stale focus reply")
        interrupted.readAXFocus = { _ in 3 }
        interrupted.pendingRetry?()
        suite.expect(interrupted.windows == [3, 1, 2] && interrupted.installations == 0,
                     "the source recovers actual focus without another notification or observer teardown")

        for failedInstall in [false, true] {
            let tracker = HistoryFixture()
            tracker.deferWatcher = true
            let old = tracker.focusHistory.activate(10)!
            if failedInstall {
                tracker.installSucceeds = false
                tracker.retargetObserver(request: old)
                suite.expect(tracker.pendingRetry != nil, "failed registration schedules a retry")
                tracker.installSucceeds = true
            } else {
                tracker.performOnWatcher { tracker.retargetObserver(request: old) }
            }
            var earlyReads = 0
            tracker.readAXFocus = { _ in earlyReads += 1; return 1 }
            let replacement = WindowActivation()
            tracker.recordSwitch(to: 2, pid: 10, from: 1, activation: replacement)
            tracker.beginActivation(replacement)
            tracker.frontmostPID = 10
            tracker.drainWatcher()
            if failedInstall { suite.expect(tracker.pendingRetry != nil, "the replacement inherits the retry") }
            tracker.pendingRetry?()
            suite.expect(tracker.observedPID == 10 && tracker.windows.first == 2 && earlyReads == 0
                         && tracker.pendingRetry == nil
                         && tracker.focusHistory.needsConfirmation(tracker.focusHistory.current!),
                         "a same-app switch takes over pending observer installation without reading pre-raise focus")
            tracker.readAXFocus = { _ in 3 }
            _ = replacement.beginWrite()
            tracker.finishActivation(replacement)
            tracker.drainWatcher()
            if !failedInstall { tracker.retargetObserver(request: tracker.focusHistory.current) }
            suite.expect(tracker.windows.first == 3 && tracker.installations == (failedInstall ? 2 : 1),
                         "the replacement request receives subsequent focus through the healthy binding")
        }

        for replace in [false, true] {
            let cancelled = HistoryFixture()
            cancelled.deferWatcher = true
            cancelled.windowHistory = [1, 3, 2]
            let original = cancelled.recordActivation(10)!
            cancelled.recordObservedFocus(windowID: 1, pid: 10)
            cancelled.observedPID = 10
            let unwritten = WindowActivation()
            cancelled.recordSwitch(to: 2, pid: 10, from: 1, visible: false, activation: unwritten)
            cancelled.beginActivation(unwritten)
            cancelled.frontmostPID = 10
            cancelled.drainWatcher()
            var reads = 0
            cancelled.readAXFocus = { _ in reads += 1; return 3 }
            cancelled.retargetObserver(request: cancelled.focusHistory.current)
            cancelled.retargetObserver(request: cancelled.focusHistory.current)
            suite.expect(reads == 0, "notifications during preparation cannot confirm the old key window")
            let beforeWrite = unwritten.stopWrites()
            cancelled.drainWatcher()
            cancelled.retargetObserver(request: cancelled.focusHistory.current)
            suite.expect(reads == 0, "a watcher running between cancellation and rollback cannot confirm the target")
            cancelled.endNavigation(cancelledBeforeWrite: beforeWrite)
            suite.expect(cancelled.focusHistory.current == original && cancelled.windows == [1, 3, 2],
                         "rollback restores the source and the unvisited target's rank before watcher delivery")
            if replace {
                let next = WindowActivation()
                cancelled.recordSwitch(to: 4, pid: 10, from: 1, visible: false, activation: next)
                cancelled.beginActivation(next)
                cancelled.drainWatcher()
                suite.expect(reads == 0, "a pending refresh waits for the replacement selection")
                _ = next.beginWrite()
            }
            cancelled.drainWatcher()
            suite.expect(reads == 1 && cancelled.installations == 0 && cancelled.windows.first == 3
                         && cancelled.focusHistory.frontAppFocus(for: 10).windowID == 3,
                         "the foreground request recovers focus without another notification or observer install")
        }

        let missing = HistoryFixture()
        missing.windowHistory = [1, 3, 2]
        missing.frontmostPID = 10
        let sourceRequest = missing.recordActivation(10)!
        missing.recordObservedFocus(windowID: 1, pid: 10)
        let vanished = WindowActivation()
        missing.recordSwitch(to: 2, pid: 20, from: 1, visible: false, activation: vanished)
        missing.beginActivation(vanished)
        missing.finishActivation(vanished)
        suite.expect(!vanished.beginWrite() && missing.focusHistory.current == sourceRequest
                     && missing.windows == [1, 3, 2] && missing.observedPID == 10,
                     "a vanished destination restores source focus and rank without another input event")
        let superseded = WindowActivation()
        missing.recordSwitch(to: 2, pid: 20, from: 1, visible: false, activation: superseded)
        missing.beginActivation(superseded)
        let newer = WindowActivation()
        missing.recordSwitch(to: 3, pid: 30, from: 1, visible: false, activation: newer)
        missing.beginActivation(newer)
        missing.finishActivation(superseded)
        suite.expect(missing.focusHistory.current?.pid == 30 && missing.windows.first == 3
                     && missing.provisionalSelection?.activation === newer,
                     "late cleanup cannot roll back a newer provisional selection")

        let rollback = HistoryFixture()
        rollback.frontmostPID = 10
        let original = rollback.recordActivation(10)!
        rollback.recordObservedFocus(windowID: 1, pid: 10)
        rollback.recordSwitch(to: 2, pid: 20, from: 1, visible: false)
        rollback.endNavigation(cancelledBeforeWrite: true)
        suite.expect(rollback.focusHistory.current == original && rollback.observedPID == 10
                     && rollback.installations == 1,
                     "an unwritten cross-app switch binds only the restored foreground request")

        let dock = HistoryFixture()
        dock.deferWatcher = true
        _ = dock.focusHistory.activate(10)
        dock.observedPID = 10
        let trip = WindowActivation()
        dock.beginActivation(trip)
        dock.beginSpaceHop(to: 2, pid: 20, known: [2], activation: trip)
        dock.readAXFocus = { $0 == 30 ? 5 : nil }
        dock.endSpaceHop(trip, outcome: .rolledBack, frontmostPID: 30)
        dock.beginActivation(WindowActivation())
        dock.drainWatcher()
        suite.expect(dock.observedPID == 30 && dock.windows.first == 5,
                     "a replacement in the same app still binds the observer on the desktop where travel stopped")

        for arrived in [false, true] {
            let preview = HistoryFixture()
            _ = preview.recordActivation(20)
            preview.recordObservedFocus(windowID: 1, pid: 20)
            let selection = WindowActivation()
            preview.beginActivation(selection)
            preview.beginSpaceHop(to: 2, pid: 20, known: [1, 2], activation: selection)
            preview.recordObservedFocus(windowID: 2, pid: 20)
            suite.expect(preview.windows.first == 1, "early Dock target focus waits for Space arrival")
            preview.finishTravel(visible: arrived, frontmost: 20)
            let expected: CGWindowID = arrived ? 2 : 1
            suite.expect(preview.windows.first == expected && preview.focusHistory.lastFocus?.windowID == expected,
                         "Dock focus follows the final Space outcome (arrived: \(arrived))")
        }

        let closed = HistoryFixture()
        _ = closed.recordActivation(20)
        closed.recordObservedFocus(windowID: 1, pid: 20)
        let tripToClosedWindow = WindowActivation()
        closed.beginActivation(tripToClosedWindow)
        closed.beginSpaceHop(to: 2, pid: 20, known: [1, 2], activation: tripToClosedWindow)
        closed.recordObservedFocus(windowID: 2, pid: 20)
        tripToClosedWindow.recordArrival()
        closed.recordDestroyedWindow(2)
        closed.finishTravel(visible: false, frontmost: 20)
        suite.expect(closed.windows == [1] && closed.focusHistory.lastFocus?.windowID == 1
                     && closed.focusHistory.frontAppFocus(for: 20).observedWindows == [1],
                     "arrival cannot restore a Dock target destroyed after its early focus report")

        for changeRequest in [false, true] {
            let retry = HistoryFixture()
            let selection = WindowActivation()
            retry.beginActivation(selection)
            retry.beginSpaceHop(to: 2, pid: 20, known: [2], activation: selection)
            retry.readAXFocus = { [weak retry] _ in
                retry?.beginActivation(WindowActivation())
                return 6
            }
            retry.endSpaceHop(selection, outcome: .rolledBack, frontmostPID: 10)
            retry.drainWatcher()
            suite.expect(retry.observedPID == 10 && retry.pendingRetry != nil && retry.windows.first == 1,
                         "a replaced activation drops its AX reply but leaves the request eligible for retry")
            retry.readAXFocus = { _ in 7 }
            if changeRequest { _ = retry.focusHistory.activate(30) }
            retry.pendingRetry?()
            suite.expect(retry.windows.first == (changeRequest ? 1 : 7),
                         "a retry reads the latest selection only while its focus request is current")
        }

        for replace in [false, true] {
            let tracker = HistoryFixture()
            tracker.deferWatcher = true
            let request = tracker.focusHistory.activate(20)!
            tracker.observedPID = 20
            let selection = WindowActivation()
            tracker.beginActivation(selection)
            tracker.beginSpaceHop(to: 2, pid: 20, known: [2], activation: selection)
            var reads = 0
            tracker.readAXFocus = { _ in
                reads += 1
                if reads == 1 {
                    _ = tracker.focusHistory.interruptTravel()
                    return 3
                }
                return 4
            }
            suite.expect(!tracker.readFocusedWindow(for: request), "interruption rejects the in-flight reply")
            tracker.endSpaceHop(selection, outcome: .committed, frontmostPID: 20)
            if replace { tracker.beginActivation(WindowActivation()) }
            tracker.drainWatcher()
            suite.expect(reads == 2 && tracker.windows.first == 4,
                         "the current request refreshes lost focus even after a new selection in the same app")
        }
    }

    private static func checkAppOnlySelection(_ suite: TestSuite) {
        for cancelled in [false, true] {
            let tracker = HistoryFixture()
            let source = tracker.focusHistory.activate(10)!
            tracker.recordObservedFocus(windowID: 1, pid: 10)
            let selection = WindowActivation()
            tracker.recordSwitch(to: nil, pid: 20, from: 2, activation: selection)
            tracker.beginActivation(selection)
            suite.expect(tracker.focusHistory.current == source && tracker.windows == [1, 2],
                         "a pending app-only selection leaves the source request and ranks intact")
            if cancelled {
                selection.stopWrites()
                tracker.endNavigation()
                tracker.recordObservedFocus(windowID: 3, pid: 10)
                suite.expect(!selection.beginWrite() && tracker.focusHistory.current == source
                             && tracker.windows == [3, 1, 2] && tracker.focusHistory.frontAppFocus(for: 10).windowID == 3,
                             "the source still accepts focus without reactivation after app-only cancellation")
            } else {
                suite.expect(selection.beginWrite() && tracker.focusHistory.current?.pid == 20
                             && tracker.windows == [2, 1], "the first app write keeps the source window next")
                tracker.recordObservedFocus(windowID: 4, pid: 20)
                suite.expect(selection.beginWrite() && tracker.windows == [4, 2, 1]
                             && tracker.focusHistory.frontAppFocus(for: 20).windowID == 4,
                             "a retry cannot replay the app switch over confirmed destination focus")
            }
        }
    }

    private static func checkRaiseConfirmation(_ suite: TestSuite) {
        typealias Clock = SwitcherHoverSelectionTests.Queue
        let saved = (Clock.time, Clock.jobs)
        defer { (Clock.time, Clock.jobs) = saved }
        Clock.jobs = []
        var reads: [pid_t] = []
        func raise(history: [CGWindowID] = [1, 3, 2]) -> HistoryFixture {
            let tracker = HistoryFixture()
            tracker.readAXFocus = { pid in reads.append(pid); return 1 }
            tracker.windowHistory = history
            tracker.frontmostPID = 10
            _ = tracker.focusHistory.activate(10)
            tracker.recordObservedFocus(windowID: 1, pid: 10)
            tracker.recordSwitch(to: 2, pid: 10, from: 1)
            return tracker
        }
        let deadline = Clock.time + WindowFocusHistory.switchConfirmationInterval
        let background = raise()
        background.frontmostPID = 99
        let cancelled = raise()
        cancelled.recordObservedFocus(windowID: 1, pid: 10, observedByAccessibility: false)
        cancelled.endNavigation()
        let unwritten = raise()
        unwritten.endNavigation(cancelledBeforeWrite: true)
        suite.expect(unwritten.windows == [1, 3, 2]
                     && unwritten.focusHistory.frontAppFocus(for: 10).observedWindows == [1],
                     "a click before the first focus write restores both histories without another notification")
        for hidden in [false, true] {
            let crossApp = HistoryFixture()
            crossApp.windowHistory = [1, 3, 2]
            let origin = crossApp.recordActivation(10)!
            crossApp.recordObservedFocus(windowID: 1, pid: 10)
            let selection = WindowActivation()
            crossApp.recordSwitch(to: 2, pid: 20, from: 1, visible: !hidden, activation: selection)
            crossApp.beginActivation(selection)
            if hidden { crossApp.beginSpaceHop(to: 2, pid: 20, known: [2], activation: selection) }
            let destination = crossApp.focusHistory.current!
            crossApp.focusHistory.beginFocusRead(for: destination)
            crossApp.endNavigation(cancelledBeforeWrite: true)
            if hidden { crossApp.finishTravel(visible: false, frontmost: 10) }
            crossApp.recordObservedFocus(windowID: 3, pid: 10)
            suite.expect(crossApp.focusHistory.current?.focusPID == origin.focusPID
                         && !crossApp.focusHistory.finishFocusRead(2, for: destination)
                         && crossApp.windows == [3, 1, 2]
                         && crossApp.focusHistory.frontAppFocus(for: 10).observedWindows == [3, 1],
                         "unwritten cross-app switch keeps tracking source focus (hidden: \(hidden))")
        }
        let active = raise()
        Clock.advance(to: deadline - 0.001)
        suite.expect(reads.isEmpty, "raise confirmation waits for the switch handoff")
        Clock.advance(to: deadline)
        suite.expect(reads == [10, 10] && active.windows == [1, 3, 2] && background.windows.first == 2,
                     "only foreground raises read AX and restore a dialog when its parent stays key")
        suite.expect(cancelled.windows == [1, 3, 2] && cancelled.focusHistory.navigation == nil
                     && cancelled.focusHistory.frontAppFocus(for: 10).windowID == 1,
                     "input after a raise allows confirmation without resuming navigation")

        let delayed = HistoryFixture()
        _ = delayed.focusHistory.activate(10)
        for id: CGWindowID in [1, 2, 3] { delayed.recordObservedFocus(windowID: id, pid: 10) }
        delayed.recordSwitch(to: 2, pid: 10, from: 1)
        delayed.recordObservedFocus(windowID: 1, pid: 10)
        suite.expect(delayed.windows == [1, 3, 2]
                     && delayed.focusHistory.frontAppFocus(for: 10).observedWindows == delayed.windows,
                     "a parent identified before its focus notification precedes the restored dialog rank")

        let reversed = raise()
        let preceding = reversed.focusHistory.current
        reversed.recordSwitch(to: 1, pid: 10, from: 2)
        reversed.endNavigation(cancelledBeforeWrite: true)
        suite.expect(reversed.windows == [2, 1, 3] && reversed.focusHistory.current == preceding
                     && reversed.focusHistory.frontAppFocus(for: 10).observedWindows == [2, 1],
                     "an unwritten rapid reversal preserves the preceding selection before AX confirmation")
        let rapid = raise()
        rapid.recordSwitch(to: 1, pid: 10, from: 2)
        Clock.advance(to: Clock.time + WindowFocusHistory.switchConfirmationInterval)
        let returned = rapid.focusHistory.frontAppFocus(for: 10)
        suite.expect(reads == [10, 10, 10] && returned.windowID == 1 && returned.observedWindows == [1]
                     && rapid.windows == [1, 3, 2],
                     "returning before the first AX confirmation restores both histories on the latest reply")

        let echoed = raise()
        for id: CGWindowID in [2, 1] {
            echoed.recordObservedFocus(windowID: id, pid: 10, observedByAccessibility: false)
        }
        Clock.advance(to: Clock.time + WindowFocusHistory.switchConfirmationInterval)
        let afterEcho = echoed.focusHistory.frontAppFocus(for: 10)
        suite.expect(afterEcho.windowID == 1 && afterEcho.navigation?.cursor == 2
                     && afterEcho.observedWindows == [1] && echoed.windows == [1, 3, 2],
                     "dialog and parent WindowServer echoes cannot cancel the first AX confirmation")

        for repeats in [2, 3, 4] {
            let pair = raise()
            pair.recordObservedFocus(windowID: 1, pid: 10)
            var cursor: CGWindowID = 2
            for _ in 0..<repeats {
                let next: CGWindowID = cursor == 2 ? 1 : 2
                pair.recordSwitch(to: next, pid: 10, from: cursor)
                cursor = next
            }
            Clock.advance(to: Clock.time + WindowFocusHistory.switchConfirmationInterval)
            let focus = pair.focusHistory.frontAppFocus(for: 10)
            suite.expect(focus.windowID == 1 && focus.observedWindows == [1] && pair.windows == [1, 3, 2]
                         && focus.navigation?.cursor == cursor,
                         "\(repeats) rapid switches in a confirmed pair preserve both histories and alternation")
        }

        let spontaneous = raise()
        spontaneous.recordObservedFocus(windowID: 1, pid: 10)
        spontaneous.recordSwitch(to: 1, pid: 10, from: 2)
        spontaneous.recordObservedFocus(windowID: 1, pid: 10)
        spontaneous.recordObservedFocus(windowID: 1, pid: 10)
        suite.expect(spontaneous.focusHistory.frontAppFocus(for: 10).navigation?.cursor == 1,
                     "repeated confirmation of the same key window preserves dialog alternation")
        spontaneous.recordObservedFocus(windowID: 2, pid: 10)
        let moved = spontaneous.focusHistory.frontAppFocus(for: 10)
        suite.expect(moved.navigation == nil && moved.windowID == 2 && moved.observedWindows == [2, 1]
                     && spontaneous.windows == [2, 1, 3],
                     "app-driven focus on the dialog retires the cursor and leaves the parent next")

        let leaving = raise()
        leaving.recordObservedFocus(windowID: 1, pid: 10)
        leaving.recordSwitch(to: 3, pid: 11, from: 2)
        suite.expect(leaving.windows == [3, 1, 2]
                     && leaving.focusHistory.frontAppFocus(for: 11).observedWindows == [3, 1],
                     "leaving a non-key dialog puts its key parent next for a quick return")

        func repeatRaise() -> HistoryFixture {
            let tracker = raise(history: [1, 3, 4, 2])
            tracker.recordObservedFocus(windowID: 1, pid: 10)
            tracker.recordSwitch(to: 1, pid: 10, from: 2)
            tracker.recordSwitch(to: 2, pid: 10, from: 1)
            return tracker
        }
        let interrupted = repeatRaise()
        interrupted.recordSwitch(to: 3, pid: 11, from: 2)
        suite.expect(interrupted.windows == [3, 1, 4, 2]
                     && interrupted.focusHistory.frontAppFocus(for: 11).observedWindows == [3, 1],
                     "leaving during a repeated raise restores the dialog behind intervening windows")

        func closeParent(_ closing: HistoryFixture, scan: Bool) {
            if scan {
                closing.reconcile(existingWindows: [2, 3, 4], frontToBack: .init(windows: [2, 3, 4], apps: [10]),
                                  running: [10], revision: closing.focusHistory.revision)
            } else {
                closing.recordDestroyedWindow(1)
            }
            suite.expect(!closing.focusHistory.needsConfirmation(closing.focusHistory.current!)
                         && closing.windows == [3, 4, 2], "losing the parent cancels the raise (scan: \(scan))")
            closing.recordObservedFocus(windowID: 3, pid: 10)
            let focus = closing.focusHistory.frontAppFocus(for: 10)
            suite.expect(focus.navigation == nil && focus.observedWindows == [3] && closing.windows == [3, 4, 2],
                         "a surviving document cannot become the closed parent's replacement (scan: \(scan))")
        }
        for scan in [false, true] {
            closeParent(raise(history: [1, 3, 4, 2]), scan: scan)
            closeParent(repeatRaise(), scan: scan)

            let removal = HistoryFixture()
            _ = removal.focusHistory.activate(10)
            for id: CGWindowID in [4, 2, 3, 1] { removal.recordObservedFocus(windowID: id, pid: 10) }
            removal.recordSwitch(to: 2, pid: 10, from: 1)
            if scan {
                removal.reconcile(existingWindows: [1, 2, 4], frontToBack: .init(windows: [2, 1, 4], apps: [10]),
                                  running: [10], revision: removal.focusHistory.revision)
            } else {
                removal.recordDestroyedWindow(3)
            }
            removal.recordObservedFocus(windowID: 1, pid: 10)
            suite.expect(removal.windows == [1, 2, 4]
                         && removal.focusHistory.frontAppFocus(for: 10).observedWindows == [1, 2, 4],
                         "closing an intervening window preserves the dialog's relative rank (scan: \(scan))")
        }

        let early = repeatRaise()
        let snapshot = early.focusHistory.frontAppFocus(for: 10)
        let selected = early.resolvingFocus(4, in: snapshot)
        early.recordSwitch(to: 3, pid: 11, from: selected.windowID)
        suite.expect(early.windows == [3, 4, 1, 2] && early.focusHistory.frontAppFocus(for: 11).observedWindows == [3, 4, 1],
                     "third-window AX selection restores the dialog before commit even without an observer callback")

        for windowServerFirst in [false, true] {
            let sibling = repeatRaise()
            if windowServerFirst {
                sibling.recordObservedFocus(windowID: 4, pid: 10, observedByAccessibility: false)
                let provisional = sibling.focusHistory.frontAppFocus(for: 10)
                suite.expect(sibling.windows == [4, 1, 3, 2] && provisional.observedWindows == [4, 1]
                             && provisional.latest?.observedByAccessibility == false,
                             "WindowServer focus outside the pair restores both ranks without claiming AX confirmation")
            }
            sibling.recordObservedFocus(windowID: 4, pid: 10)
            let focused = sibling.focusHistory.frontAppFocus(for: 10)
            suite.expect(sibling.windows == [4, 1, 3, 2] && focused.observedWindows == [4, 1]
                         && focused.windowID == 4 && focused.navigation == nil && focused.latest?.observedByAccessibility == true,
                         "third-window AX confirmation preserves the dialog rank with WindowServer first: \(windowServerFirst)")
        }

        for handoff in [false, true] {
            let destination = HistoryFixture()
            destination.windowHistory = [1, 2, 3]
            _ = destination.recordActivation(10)
            destination.recordObservedFocus(windowID: 1, pid: 10)
            destination.recordSwitch(to: 3, pid: 20, from: 1)
            let request = destination.focusHistory.current
            if handoff { _ = destination.recordActivation(99, handoff: true) }
            let activated = destination.recordActivation(20)
            destination.recordObservedFocus(windowID: 2, pid: 20)
            let focus = destination.focusHistory.frontAppFocus(for: 20)
            suite.expect(request == activated && destination.apps.first == 20 && destination.windows == [2, 1, 3]
                         && focus.observedWindows == [2, 1] && focus.navigation?.cursor == 3,
                         "destination activation preserves cross-app dialog confirmation (handoff: \(handoff))")
        }

        let external = repeatRaise()
        _ = external.recordActivation(11)
        external.recordObservedFocus(windowID: 3, pid: 11)
        suite.expect(external.windows == [3, 1, 4, 2]
                     && external.focusHistory.frontAppFocus(for: 11).observedWindows == [3, 1],
                     "an external activation without input restores the provisional dialog rank")

        let input = repeatRaise()
        input.endNavigation()
        let restored = input.focusHistory.frontAppFocus(for: 10)
        suite.expect(input.windows == [1, 3, 4, 2] && restored.observedWindows == [1]
                     && restored.windowID == 1 && restored.navigation == nil,
                     "unrelated input rolls back a repeated dialog raise before confirmation")
        input.recordObservedFocus(windowID: 2, pid: 10)
        suite.expect(input.windows.first == 2, "real dialog focus after interruption is still recorded")

        let confirmed = raise()
        confirmed.recordObservedFocus(windowID: 2, pid: 10)
        confirmed.recordSwitch(to: 1, pid: 10, from: 2)
        confirmed.recordObservedFocus(windowID: 1, pid: 10)
        suite.expect(confirmed.focusHistory.frontAppFocus(for: 10).observedWindows == [1, 2]
                     && confirmed.windows == [1, 2, 3],
                     "returning after confirmed focus keeps the visited window next in both histories")
    }

    private static func checkSpaceHop(_ suite: TestSuite) {
        func startTravel() -> HistoryFixture {
            let travel = HistoryFixture()
            travel.windowHistory = [1, 2, 3]
            _ = travel.focusHistory.activate(10)
            travel.recordObservedFocus(windowID: 1, pid: 10)
            let selection = WindowActivation()
            travel.recordSwitch(to: 3, pid: 20, from: 1, visible: false, activation: selection)
            travel.beginActivation(selection)
            travel.beginSpaceHop(to: 3, pid: 20, known: [2, 3], activation: selection)
            travel.finishActivation(selection)
            return travel
        }
        for arrived in [false, true] {
            let replacement = startTravel()
            let stale = replacement.focusHistory.travel!
            replacement.finishTravel(visible: arrived, superseded: true)
            replacement.recordSwitch(to: 4, pid: 30, from: replacement.windows.first)
            replacement.endSpaceHop(stale, outcome: .rolledBack, frontmostPID: 10)
            suite.expect(replacement.windows == (arrived ? [4, 3, 1, 2] : [4, 1, 2, 3])
                         && replacement.focusHistory.current?.pid == 30 && replacement.observedPID == nil
                         && replacement.focusHistory.frontAppFocus(for: 30).observedWindows == (arrived ? [4, 3, 1] : [4, 1]),
                         "a replacement switch only uses a reached window as its source (arrived: \(arrived))")
            let external = startTravel()
            if arrived { external.focusHistory.travel?.recordArrival() }
            external.finishTravel(visible: false, frontmost: 30)
            _ = external.recordActivation(30)
            external.recordObservedFocus(windowID: 4, pid: 30)
            suite.expect(external.windows == (arrived ? [4, 3, 1, 2] : [4, 1, 2, 3])
                         && external.focusHistory.frontAppFocus(for: 30).observedWindows == (arrived ? [4, 3, 1] : [4, 1]),
                         "an unrelated activation retains only a reached Space (arrived: \(arrived))")
        }
        let intermediate = startTravel()
        _ = intermediate.recordActivation(20)
        intermediate.recordObservedFocus(windowID: 2, pid: 20)
        intermediate.endNavigation()
        intermediate.finishTravel(visible: false, frontmost: 30)
        intermediate.recordObservedFocus(windowID: 5, pid: 30)
        intermediate.recordObservedFocus(windowID: 6, pid: 30)
        suite.expect(intermediate.observedPID == 30 && intermediate.apps.first == 30
                     && intermediate.windows == [6, 5, 1, 2, 3],
                     "stopping on an intermediate desktop tracks its front app without another activation")
        let handoff = startTravel()
        _ = handoff.recordActivation(99, handoff: true)
        handoff.finishTravel(visible: false)
        suite.expect(handoff.windows == [1, 2, 3] && handoff.focusHistory.current == nil
                     && handoff.focusHistory.frontAppFocus(for: 20).observedWindows == [1],
                     "a stalled hop during self-activation rolls back without inventing destination focus")
        let betweenPolls = startTravel()
        _ = betweenPolls.recordActivation(20)
        betweenPolls.endNavigation()
        betweenPolls.finishTravel(visible: true)
        suite.expect(betweenPolls.windows == [3, 1, 2]
                     && betweenPolls.focusHistory.frontAppFocus(for: 20).observedWindows == [3, 1],
                     "input after arrival but before the next poll preserves the reached Space")
        func desktopSibling() -> HistoryFixture {
            let travel = startTravel()
            _ = travel.recordActivation(20)
            travel.recordObservedFocus(windowID: 2, pid: 20, observedByAccessibility: false)
            travel.recordObservedFocus(windowID: 2, pid: 20)
            return travel
        }
        for input in [false, true] {
            let unchanged = HistoryFixture()
            unchanged.windowHistory = [1, 2, 3]
            _ = unchanged.focusHistory.activate(20)
            unchanged.recordObservedFocus(windowID: 1, pid: 20)
            let activation = WindowActivation()
            unchanged.recordSwitch(to: 3, pid: 20, from: 1, visible: false, activation: activation)
            unchanged.beginActivation(activation)
            unchanged.beginSpaceHop(to: 3, pid: 20, known: [1, 2, 3], activation: activation)
            if input { unchanged.endNavigation() }
            suite.expect(activation.isActive != input, "user input immediately cancels live Space writes (input: \(input))")
            unchanged.finishTravel(visible: false)
            let fallback = unchanged.focusHistory.frontAppFocus(for: 20)
            suite.expect(unchanged.windows == [1, 2, 3] && fallback.windowID == 1
                         && fallback.latest?.observedByAccessibility == false && fallback.observedWindows == [1],
                         "unchanged same-app focus needs no callback on a stalled hop (user input: \(input))")
            let stalled = desktopSibling()
            let browser = stalled.focusHistory.current!
            stalled.focusHistory.beginFocusRead(for: browser)
            if input { stalled.endNavigation() }
            stalled.finishTravel(visible: false)
            let actual = stalled.focusHistory.frontAppFocus(for: 20)
            suite.expect(stalled.windows == [2, 1, 3] && actual.windowID == 2 && actual.observedWindows == [2, 1],
                         "a stalled hop accepts the sibling without another callback (user input: \(input))")
            suite.expect(!stalled.focusHistory.finishFocusRead(3, for: browser)
                         && stalled.focusHistory.beginFocusRead(for: browser)
                         && stalled.focusHistory.finishFocusRead(2, for: browser),
                         "rollback rejects the outstanding AX reply but accepts fresh focus (input: \(input))")
        }
        for arrived in [false, true] {
            let opened = startTravel()
            let activation = opened.focusHistory.travel!
            opened.recordObservedFocus(windowID: 2, pid: 20)
            suite.expect(activation.isActive, "a known desktop sibling does not stop live travel")
            let pending = opened.focusHistory.current!
            opened.focusHistory.beginFocusRead(for: pending)
            opened.recordObservedFocus(windowID: 4, pid: 20, observedByAccessibility: false)
            suite.expect(!activation.isActive, "new-window focus stops writes before the final visibility sample")
            opened.finishTravel(visible: arrived, frontmost: 20)
            suite.expect(opened.windows == (arrived ? [4, 3, 1, 2] : [4, 1, 2, 3])
                         && opened.focusHistory.frontAppFocus(for: 20).observedWindows == (arrived ? [4, 3, 1] : [4, 1]),
                         "new-window focus cancels pending writes and keeps only a reached Space (arrived: \(arrived))")
            suite.expect(!opened.focusHistory.finishFocusRead(3, for: pending)
                         && opened.focusHistory.beginFocusRead(for: pending)
                         && opened.focusHistory.finishFocusRead(4, for: pending),
                         "new-window interruption rejects only the pre-interruption AX reply")
        }
        let premature = desktopSibling()
        premature.recordObservedFocus(windowID: 3, pid: 20)
        premature.finishTravel(visible: false)
        suite.expect(premature.windows == [2, 1, 3]
                     && premature.focusHistory.frontAppFocus(for: 20).observedWindows == [2, 1],
                     "early AX target focus does not commit a visit to a Space that never arrived")
        let arrived = desktopSibling()
        arrived.recordObservedFocus(windowID: 3, pid: 20)
        let browser = arrived.focusHistory.current!
        arrived.focusHistory.beginFocusRead(for: browser)
        arrived.focusHistory.travel?.recordArrival()
        arrived.endNavigation()
        arrived.finishTravel(visible: false)
        suite.expect(!arrived.focusHistory.finishFocusRead(2, for: browser)
                     && arrived.focusHistory.beginFocusRead(for: browser)
                     && arrived.focusHistory.finishFocusRead(3, for: browser),
                     "input after arrival rejects a departing sibling's outstanding AX reply")
        suite.expect(arrived.windows == [3, 1, 2] && arrived.focusHistory.frontAppFocus(for: 20).windowID == 3,
                     "input during the arrival pulses keeps a visibly reached target first")
        let travel = desktopSibling()
        travel.finishTravel(visible: true)
        suite.expect(travel.windows == [3, 1, 2] && travel.focusHistory.frontAppFocus(for: 20).observedWindows == [3, 1],
                     "a desktop browser window focused en route to fullscreen does not displace the source app")
        travel.recordObservedFocus(windowID: 2, pid: 20)
        suite.expect(travel.windows == [2, 3, 1], "a real sibling switch after Space travel still counts")
    }

    static func run(_ suite: TestSuite) {
        checkAppOnlySelection(suite)
        checkObserverReconciliation(suite)
        checkRaiseConfirmation(suite)
        checkSpaceHop(suite)
        defer {
            Enumerator.raw = []
            Enumerator.answers = [:]
            Enumerator.RunningApplication.apps = [:]
            Bridge.idListAvailable = true
            Bridge.memberships = [:]
            Bridge.windowServerTags = [:]
            Bridge.hiddenWithApp = nil
            Bridge.orderedOut = []
            SwitcherFullscreenScopeTests.Preferences.standard.values = [:]
        }
        // App 1 owns two windows, so the session's source has to be measured
        // against its focused window rather than against the first window the
        // list happens to hold. App 2 owns one, and app 12 is a process the
        // window server names that the running-apps snapshot cannot see.
        let apps = (1...2).map { id in
            Enumerator.AppSnapshot(pid: pid_t(id), bundleIdentifier: "test.app.\(id)",
                                   localizedName: "App \(id)", activationPolicy: .regular, isHidden: false,
                                   bundlePath: nil, executablePath: nil)
        }
        let snapshot = Enumerator.Snapshot(accessibilityGranted: true, runningApps: apps,
                                            ownWindowTitles: [:], screenFrames: [frame],
                                            displayIDsByUUID: [:])
        SwitcherFullscreenScopeTests.Preferences.standard.values = [
            DefaultsKey.switcherCurrentSpaceOnly: false,
            DefaultsKey.switcherShowFullscreenWindows: true,
            DefaultsKey.switcherWindowlessApps: "off"
        ]
        Bridge.memberships = [1: [1], 2: [1], 3: [1], 12: [1]]
        Enumerator.raw = [surface(id: 1, owner: 1), surface(id: 2, owner: 2),
                          surface(id: 3, owner: 1)]
        Enumerator.answers[1] = described([1, 3])
        Enumerator.answers[2] = described([2])

        // The window server can name a process that owns a window without
        // being a registered application. The running-apps snapshot cannot see
        // it, so the walk has to learn about it from the window server's own
        // list and still ask that app about its windows.
        Enumerator.RunningApplication.apps[12] = .init()
        Enumerator.raw.append(surface(id: 12, owner: 12))
        Enumerator.answers[12] = described([12])
        let withHosted = Enumerator.enumerateSwitcherWindows(groupByApp: false,
                                                             preservingGroupedWindows: false,
                                                             snapshot: snapshot)
        suite.expect(Set(withHosted.items.compactMap(\.windowID)) == [1, 2, 3, 12],
                     "an app the window server names is asked about its windows and listed")
        suite.expect(withHosted.items.contains { $0.windowID == 12 && $0.pid == 12 },
                     "the hosted window keeps the process the window server named")

        // A failed AX query does not erase a valid CG surface or its siblings.
        Enumerator.answers.removeValue(forKey: 2)
        let slowApp = Enumerator.enumerateSwitcherWindows(groupByApp: false,
                                                         preservingGroupedWindows: false,
                                                         snapshot: snapshot)
        suite.expect(Set(slowApp.items.compactMap(\.windowID)) == [1, 2, 3, 12],
                     "an unanswered app retains its CG window without erasing other apps")

        // The source of a session is the window the user is looking at. An
        // app with more than one window is measured against its focused
        // window, not against the first window the list happens to hold.
        var sourceItem: SwitcherItem?
        let sourceSnapshot = Enumerator.Snapshot(
            accessibilityGranted: false, runningApps: apps, ownWindowTitles: [:],
            screenFrames: [frame], displayIDsByUUID: [:])
        _ = Enumerator.enumerateSwitcherWindows(
            groupByApp: false,
            preservingGroupedWindows: false,
            snapshot: sourceSnapshot,
            sourcePID: 1,
            resolveSource: { items in
                let focused = SwitcherSupport.sessionSourceItem(frontmostPID: 1,
                                                                 focusedWindowID: 3,
                                                                 items: items)
                sourceItem = focused
                return focused
            })
        suite.expect(sourceItem?.windowID == 3,
                     "the focused window of a source with several windows is the session's source")

        // A session that is gone must not produce a list and must not ask
        // for a source.
        var askedForSource = false
        let cancelled = Enumerator.enumerateSwitcherWindows(
            groupByApp: false,
            preservingGroupedWindows: false,
            snapshot: snapshot,
            sourcePID: 1,
            resolveSource: { _ in
                askedForSource = true
                return nil
            },
            isCancelled: { true })
        suite.expect(cancelled.items.isEmpty && cancelled.sourceItems.isEmpty && !askedForSource,
                     "a session that was cancelled lists nothing and asks for no source")

        // The window server's own list is captured once and read by every
        // walk that shares it.
        let capture = Enumerator.WindowServerWindowList.begin()
        let first = Enumerator.enumerateSwitcherWindows(groupByApp: false,
                                                        preservingGroupedWindows: false,
                                                        snapshot: snapshot,
                                                        windowServerCapture: capture)
        let second = Enumerator.enumerateSwitcherWindows(groupByApp: false,
                                                         preservingGroupedWindows: false,
                                                         snapshot: snapshot,
                                                         windowServerCapture: capture)
        let expected: Set<CGWindowID> = [1, 2, 3, 12]
        suite.expect(Set(first.items.compactMap(\.windowID)) == expected
                        && Set(second.items.compactMap(\.windowID)) == expected,
                     "multiple consumers retain the complete captured fixture without hanging")

        Bridge.idListAvailable = false
        let legacy = Enumerator.enumerateSwitcherWindows(
            groupByApp: false, preservingGroupedWindows: false, snapshot: snapshot)
        suite.expect(Set(legacy.items.compactMap(\.windowID)) == expected,
                     "an unavailable ID-only query preserves the original full-window fallback")
        Bridge.idListAvailable = true

        let history = HistoryFixture()
        let beforeCapture = history.focusHistory.revision
        history.focusHistory.switched(to: 3, pid: 11, previous: 1)
        history.windowHistory = [3, 1, 2]
        history.appHistory = [11, 1]
        history.reconcile(existingWindows: [1, 2],
                          frontToBack: .init(windows: [2, 1], apps: [1]),
                          running: [1], revision: beforeCapture)
        suite.expect(history.windows == [3, 1, 2] && history.apps == [11, 1],
                     "a stale capture cannot forget a window or app focused after capture began")

        history.reconcile(existingWindows: [3, 4],
                          frontToBack: .init(windows: [4, 3], apps: [11]),
                          running: [11], revision: history.focusHistory.revision)
        suite.expect(history.windows == [3, 4] && history.apps == [11],
                     "a current capture still removes closed windows and terminated apps")

        let dialog = HistoryFixture()
        dialog.windowHistory = [1, 3, 2]
        _ = dialog.focusHistory.activate(10)
        dialog.recordObservedFocus(windowID: 1, pid: 10)
        for (source, target) in [(1, 2), (2, 1), (1, 2)] {
            dialog.recordSwitch(to: CGWindowID(target), pid: 10, from: CGWindowID(source))
            if target == 1 {
                dialog.recordObservedFocus(windowID: 2, pid: 10, observedByAccessibility: false)
                let returning = dialog.focusHistory.frontAppFocus(for: 10)
                suite.expect(dialog.focusHistory.needsConfirmation(dialog.focusHistory.current!)
                             && returning.observedWindows == [1] && dialog.windows == [1, 3, 2],
                             "a delayed dialog echo preserves both histories while the parent awaits confirmation")
            }
            dialog.recordObservedFocus(windowID: 1, pid: 10)
            let focus = dialog.focusHistory.frontAppFocus(for: 10)
            suite.expect(focus.navigation?.cursor == CGWindowID(target) && focus.navigation?.sibling == CGWindowID(source),
                         "consecutive gestures alternate a raised dialog and its key parent")
            suite.expect(focus.windowID == 1 && focus.observedWindows == [1] && dialog.windows == [1, 3, 2],
                         "raising a non-key dialog does not displace another app in either focus history")
            dialog.recordObservedFocus(windowID: 2, pid: 10, observedByAccessibility: false)
            let echoed = dialog.focusHistory.frontAppFocus(for: 10)
            suite.expect(echoed.windowID == 1 && echoed.observedWindows == [1] && dialog.windows == [1, 3, 2],
                         "a late WindowServer echo cannot undo the confirmed parent in either history")
        }
        dialog.focusHistory.endNavigation()
        suite.expect(dialog.focusHistory.frontAppFocus(for: 10).navigation == nil,
                     "other input ends dialog navigation")
        dialog.recordObservedFocus(windowID: 2, pid: 10, observedByAccessibility: false)
        suite.expect(dialog.windows.first == 2, "WindowServer focus counts again after navigation ends")

        let handoff = HistoryFixture()
        let source = WindowFocusHistory.Request(pid: 10)
        handoff.recordSwitch(to: 4, pid: 11, from: 2, sourceRequest: source)
        _ = handoff.focusHistory.activate(10)
        handoff.recordObservedFocus(windowID: 1, pid: 10)
        handoff.confirmSwitchSource(3, replacing: 2, for: source)
        suite.expect(handoff.windows == [1, 4, 2] && handoff.focusHistory.frontAppFocus(for: 10).observedWindows == [1, 4, 2],
                     "reactivating the source app before its inventory reply protects the newer focus in both histories")

        embeddedHelperQueries(suite)
        newEmbeddedOwner(suite)
        frontAppSources(suite, snapshot: snapshot)
    }

    private static func frontAppSources(_ suite: TestSuite, snapshot: Enumerator.Snapshot) {
        typealias Opening = SwitcherRememberedSelectionTests.SessionOpening
        typealias Reader = Opening.WindowEnumerator
        let tracker = SwitcherFullscreenScopeTests.Tracker.shared
        let items = Reader.items, reads = Reader.reads, focus = Opening.WindowActivator.focusedWindow
        let history = tracker.history
        let physicalOrder = Opening.WindowUseTracker.physicalOrder, hint = Opening.WindowUseTracker.confirmedFocus
        defer {
            Reader.items = items
            Reader.reads = reads
            Opening.WindowActivator.focusedWindow = focus
            Opening.WindowUseTracker.physicalOrder = physicalOrder
            Opening.WindowUseTracker.confirmedFocus = hint
            tracker.history = history
        }
        let host: pid_t = 1
        let minimized = SwitcherItem.window(id: 41, title: "Minimized", appName: "Editor", pid: host,
                                            isOnScreen: false, isMinimized: true, frame: frame)
        let parked = SwitcherItem.window(id: 42, title: "Other Space", appName: "Editor", pid: host,
                                         isOnScreen: false, frame: frame).withHiddenSpaceState(true)
        Reader.items = [minimized, parked]
        tracker.history = [41, 42]
        Opening.WindowUseTracker.physicalOrder = []
        Opening.WindowUseTracker.confirmedFocus = nil
        Opening.WindowActivator.focusedWindow = nil
        let parkedResult = Reader.readFrontAppSelection(snapshot: snapshot, frontmostPID: host, displayScope: nil,
                                                        knownWindowIDs: [41, 42], isCancelled: { false })
        suite.expect(parkedResult.focusedWindowID == nil && parkedResult.list.sourceItems.isEmpty
                     && parkedResult.list.items.map(\.id) == [minimized.id, parked.id] && parkedResult.focusStillCurrent(),
                     "minimized and parked windows remain destinations when the front app has no visible source")

        let source = SwitcherItem.window(id: 43, title: "Renderer", appName: "Editor", pid: host,
                                         windowOwnerPID: 21, isOnScreen: true, frame: frame)
        let destination = SwitcherItem.window(id: 44, title: "Document", appName: "Editor", pid: host,
                                              isOnScreen: true, frame: frame.offsetBy(dx: 900, dy: 0))
        Reader.items = [source, destination]
        tracker.history = [43, 44]
        Opening.WindowUseTracker.confirmedFocus = 43
        let display = Reader.DisplayScope(bounds: [frame, destination.frame], targetIndex: 1)
        let scoped = Reader.readFrontAppSelection(snapshot: snapshot, frontmostPID: host, displayScope: display,
                                                  knownWindowIDs: [44], isCancelled: { false })
        suite.expect(scoped.list.items.map(\.id) == [destination.id] && scoped.focusedWindowID == 43
                     && scoped.list.sourceItems.first(where: { $0.windowID == 43 })?.windowOwnerPID == 21,
                     "a confirmed renderer focus remains the source without AX or z-order and outside the destination display")
        Opening.WindowUseTracker.confirmedFocus = nil
        let unconfirmed = Reader.readFrontAppSelection(snapshot: snapshot, frontmostPID: host, displayScope: nil,
                                                       knownWindowIDs: [43, 44], isCancelled: { false })
        suite.expect(unconfirmed.list.items.isEmpty && !unconfirmed.focusStillCurrent(),
                     "an MRU entry alone cannot confirm the source when neither AX nor z-order answers")
        Opening.WindowUseTracker.physicalOrder = [43, 44]
        Opening.WindowUseTracker.confirmedFocus = 44
        let inventories: [Set<CGWindowID>] = [[43, 44], [44]]
        for known in inventories {
            let ambiguous = Reader.readFrontAppSelection(snapshot: snapshot, frontmostPID: host, displayScope: nil,
                                                         knownWindowIDs: known, isCancelled: { false })
            suite.expect(ambiguous.list.items.isEmpty && !ambiguous.focusStillCurrent(),
                         "an ordered-front window cannot displace confirmed focus without an AX answer")
        }
        let raised = SwitcherItem.window(id: 45, title: "Raised without focus", appName: "Editor", pid: host,
                                         isOnScreen: true, frame: frame)
        Reader.items = [source, raised, destination]
        tracker.history = [44]
        Opening.WindowUseTracker.physicalOrder = nil
        Opening.WindowUseTracker.confirmedFocus = 44
        Opening.WindowActivator.focusedWindow = 43
        let reordered = Reader.readFrontAppSelection(snapshot: snapshot, frontmostPID: host, displayScope: nil,
                                                     knownWindowIDs: [44, 45], isCancelled: { false })
        suite.expect(reordered.list.items.map(\.id) == [source.id, destination.id, raised.id],
                     "raising an already known window without focusing it preserves the observed previous window")

        Reader.items = [raised, destination, source]
        let inventory = Opening.SwitcherWindowInventory()
        inventory.start()
        defer { inventory.stop() }
        Opening.DispatchQueue.scans.drain()
        Opening.DispatchQueue.main.deliveries.drain()
        Opening.WindowUseTracker.confirmedFocus = nil
        Opening.WindowUseTracker.confirmedFocus = 44
        let live = Opening.WindowUseTracker.shared
        live.recordSwitch(to: 45, pid: host, from: 44)
        live.recordObservedFocus(windowID: 44, pid: host)
        live.recordSwitch(to: 44, pid: host, from: 45)
        Opening.WindowActivator.focusedWindow = 45
        func checkSource(_ expected: CGWindowID, _ message: String) {
            let front = Reader.readFrontAppSelection(snapshot: snapshot, frontmostPID: host, displayScope: nil,
                                                     knownWindowIDs: [44, 45], isCancelled: { false })
            let remembered = inventory.selection(for: 1, scope: .allApps, frontmostPID: host,
                                                 displayScope: nil, source: .accessibility(45))
            suite.expect(front.focusedWindowID == expected && front.list.items.first?.windowID == expected,
                         "front-app selection \(message)")
            suite.expect(remembered?.focusedWindowID == expected && remembered?.list.items.first?.windowID == expected,
                         "remembered selection \(message)")
        }
        checkSource(44, "preserves the cursor while a raise is pending")
        live.recordObservedFocus(windowID: 44, pid: host)
        checkSource(45, "honors a fresh focus change before the observer catches up")

        for frontApp in [true, false] {
            Opening.WindowUseTracker.confirmedFocus = nil
            Opening.WindowUseTracker.confirmedFocus = 44
            tracker.history = [44, 45]
            live.recordSwitch(to: 45, pid: host, from: 44)
            live.recordObservedFocus(windowID: 44, pid: host)
            let selected: CGWindowID?
            if frontApp {
                selected = Reader.readFrontAppSelection(snapshot: snapshot, frontmostPID: host, displayScope: nil,
                                                        knownWindowIDs: [44, 45], isCancelled: { false }).focusedWindowID
            } else {
                selected = inventory.selection(for: 2, scope: .allApps, frontmostPID: host,
                                               displayScope: nil, source: .accessibility(45))?.focusedWindowID
            }
            live.recordSwitch(to: 46, pid: 2, from: selected)
            suite.expect(selected == 45 && tracker.history == [46, 45, 44]
                         && live.frontAppFocus(for: 2).observedWindows == [46, 45, 44],
                         "commit keeps the freshly focused dialog next for quick return (front app: \(frontApp))")
        }

        Opening.WindowUseTracker.confirmedFocus = nil
        Opening.WindowUseTracker.confirmedFocus = 44
        tracker.history = [44, 43, 45]
        live.recordSwitch(to: 45, pid: host, from: 44)
        live.recordObservedFocus(windowID: 44, pid: host)
        live.recordSwitch(to: 44, pid: host, from: 45)
        live.recordSwitch(to: 45, pid: host, from: 44)
        let third = inventory.selection(for: 3, scope: .allWindows, frontmostPID: host,
                                        displayScope: nil, source: .accessibility(43))
        suite.expect(third?.list.items.compactMap(\.windowID) == [43, 44, 45],
                     "a third window taking focus before confirmation puts the parent next on this shortcut")
    }

    private static func embeddedHelperQueries(_ suite: TestSuite) {
        // Identical helper bundles can have different policies even before any window appears.
        let host = "/Applications/Editor.app"
        let path = host + "/Contents/Helpers/Renderer.app"
        func app(_ pid: pid_t, _ policy: NSApplication.ActivationPolicy, _ path: String?,
                 executable: String? = nil) -> Enumerator.AppSnapshot {
            .init(pid: pid, bundleIdentifier: nil, localizedName: "App", activationPolicy: policy,
                  isHidden: false, bundlePath: path, executablePath: executable)
        }
        let apps = [app(20, .regular, host), app(21, .accessory, path), app(23, .prohibited, path)]
        func walk(_ filter: pid_t?, adding extra: [Enumerator.AppSnapshot] = []) -> Enumerator.WalkApps {
            Enumerator.walkApps(runningApps: apps + extra, ownPID: 99, filterPID: filter)
        }
        for filter: pid_t? in [nil, 20] {
            let result = walk(filter)
            suite.expect(result.accessibilityPIDs == [20, 21] && result.embeddedHostPIDs == [21: 20, 23: 20],
                         "only the accessory helper needs an AX query, but both helpers keep their host")
        }
        suite.expect(walk(23).accessibilityPIDs.isEmpty && walk(98).accessibilityPIDs == [98]
                     && walk(24, adding: [app(24, .prohibited, nil)]).accessibilityPIDs == [24],
                     "a direct lookup skips only a known prohibited helper, preserving unknown or unmapped PIDs")
        let conflicts = [app(21, .prohibited, path), app(23, .accessory, path)]
        suite.expect(walk(20, adding: conflicts).accessibilityPIDs == [20, 21, 23],
                     "a conflicting policy on a repeated PID preserves the query in either order")
        let loaders = [app(25, .prohibited, nil, executable: "/bin/wine64-preloader"),
                       app(26, .prohibited, path, executable: "/bin/wine64-preloader")]
        suite.expect(walk(nil, adding: loaders).accessibilityPIDs == [20, 21, 25, 26]
                     && walk(25, adding: loaders).accessibilityPIDs == [25],
                     "compatibility-layer owners keep their AX queries even inside a host bundle")
    }

    private static func newEmbeddedOwner(_ suite: TestSuite) {
        let host = Enumerator.AppSnapshot(pid: 20, bundleIdentifier: "test.editor", localizedName: "Editor",
                                          activationPolicy: .regular, isHidden: false, bundlePath: "/Applications/Editor.app",
                                          executablePath: nil)
        let helper: pid_t = 21
        let agent: pid_t = 22
        let prohibited: pid_t = 23
        let path = "/Applications/Editor.app/Contents/Helpers/Renderer.app"
        Enumerator.RunningApplication.apps[helper] = .init(activationPolicy: .accessory, bundlePath: path)
        Enumerator.RunningApplication.apps[prohibited] = .init(activationPolicy: .prohibited, bundlePath: path)
        Enumerator.RunningApplication.apps[agent] = .init(activationPolicy: .accessory,
                                                        bundlePath: "/Applications/Editor.app2/Agent.app")
        let hostPID = Enumerator.appPID(forWindowOwner: helper, runningApps: [host])
        suite.expect(hostPID == host.pid && Enumerator.appPID(forWindowOwner: agent, runningApps: [host]) == nil,
                     "a new embedded owner maps to its running host while an unrelated agent has no host")
        guard let hostPID else { return }

        let snapshot = Enumerator.Snapshot(accessibilityGranted: true, runningApps: [host],
                                           ownWindowTitles: [:], screenFrames: [frame], displayIDsByUUID: [:])
        Enumerator.raw = [surface(id: 31, owner: host.pid), surface(id: 32, owner: helper), surface(id: 34, owner: agent)]
        Enumerator.answers = [host.pid: described([31]), helper: described([32, 33]), agent: described([34])]
        let warm = Enumerator.rememberSwitcherWindows(snapshot: snapshot, filterPID: hostPID, isCancelled: { false })
        suite.expect(warm.items.compactMap(\.windowID) == [31],
                     "an ordinary host refresh keeps the existing policy for owners missing from the workspace")
        let windows = Enumerator.rememberSwitcherWindows(snapshot: snapshot, filterPID: hostPID,
                                                        forFrontAppSession: true, isCancelled: { false }).items
        suite.expect(Set(windows.compactMap(\.windowID)) == [31, 32, 33]
                     && windows.allSatisfy { $0.pid == hostPID }
                     && Set(windows.filter { $0.windowOwnerPID == helper }.compactMap(\.windowID)) == [32, 33],
                     "a host refresh includes both CG and AX-only windows of a helper missing from the workspace snapshot")

        // A late owner can still have a WindowServer surface. Neither the AX batch
        // nor title recovery on a hidden Space should contact the prohibited PID.
        typealias Resolver = SwitcherFullscreenScopeTests.Resolver
        defer {
            Resolver.lookups = []
            Resolver.lookupBudgets = []
        }
        for (id, owner) in [(CGWindowID(35), prohibited), (CGWindowID(37), helper)] {
            var parked = surface(id: id, owner: owner)
            parked[kCGWindowName as String] = ""
            parked[kCGWindowIsOnscreen as String] = false
            Bridge.memberships[id] = [2]
            Enumerator.raw.append(parked)
        }
        Enumerator.answers[prohibited] = described([36])
        let refreshed = Enumerator.rememberSwitcherWindows(snapshot: snapshot, filterPID: hostPID,
                                                            forFrontAppSession: true, isCancelled: { false })
        suite.expect(refreshed.items.contains { $0.windowID == 35 && $0.pid == hostPID && $0.windowOwnerPID == prohibited }
                     && !refreshed.items.contains { $0.windowID == 36 }
                     && Resolver.lookups == [helper],
                     "a late prohibited helper keeps its CG window while only its accessory sibling gets a title lookup")
    }
}
