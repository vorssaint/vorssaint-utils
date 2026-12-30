// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import CoreGraphics

/// Remembers which windows and applications the user actually used, most
/// recent first. The switcher's order is exactly as good as this history.
///
/// Application activation alone cannot answer the question. The system posts
/// nothing when focus moves between two windows of the *same* app, so a
/// history built only from activation is blind to a large part of what the
/// user does, and a history built only from the switcher's own commits knows
/// nothing about the mouse. Focus is therefore observed directly through
/// Accessibility on whichever application is in front, which is the one place
/// a window can take focus without an activation being posted.
///
/// The window server's front-to-back order seeds the history at startup and
/// files windows that were never focused since, so the very first press is
/// already ordered by use instead of by the arbitrary order the window server
/// hands out.
///
/// Accessibility calls block for as long as the target application takes to
/// answer; an app with a hung main thread was measured holding a bare observer
/// install for 1.5 seconds. All of them run on this object's own thread, never
/// on the main run loop, and carry a messaging timeout on top — a stalled main
/// thread here would freeze typing system wide (issues #189 and #275).
final class WindowUseTracker {
    static let shared = WindowUseTracker()

    /// Ceiling for a single Accessibility round trip to an app that may not be
    /// servicing its run loop.
    private static let messagingTimeout: Float = 0.35

    private let stateLock = NSLock()
    private var windowHistory: [CGWindowID] = []
    private var appHistory: [pid_t] = []
    private var focusHistory = WindowFocusHistory()
    private var latestActivation: WindowActivation?
    private var provisionalSelection: (request: WindowFocusHistory.Request, activation: WindowActivation)?
    /// False from the moment the feature is switched off. The watcher thread is
    /// stopped from the outside and never joined, so without this a callback
    /// already in flight could write a window back into a history that was
    /// just cleared.
    private var recording = false

    private let lifecycleLock = NSLock()
    private var started = false
    private var watcherThread: Thread?
    private var watcherRunLoop: CFRunLoop?
    private var shouldStopWatcher = false
    private var pendingStartAfterStop = false
    /// Applications running when the feature came on, handed to the watcher.
    private var seedRunningPIDs: Set<pid_t> = []

    // Watcher-thread state; never touched from anywhere else.
    private var observer: AXObserver?
    private var observedPID: pid_t?
    private var observerNeedsRetry = false
    private var focusRefreshPending = false
    private var retryTimer: CFRunLoopTimer?
    private var keepAliveSource: CFRunLoopSource?

    private init() {}

    // MARK: - History

    /// Most recently used windows, most recent first.
    var windows: [CGWindowID] { stateLock.withLock { windowHistory } }

    /// Most recently used applications, most recent first.
    var apps: [pid_t] { stateLock.withLock { appHistory } }

    var historyRevision: UUID { stateLock.withLock { focusHistory.revision } }

    func beginActivation(_ activation: WindowActivation) {
        stateLock.withLock {
            guard recording else { return }
            latestActivation = activation
        }
    }

    /// The first write releases the provisional selection. A Space hop
    /// takes over settlement until its final visibility sample.
    func finishActivation(_ activation: WindowActivation) {
        let restored = stateLock.withLock {
            guard let selection = provisionalSelection, selection.activation === activation,
                  focusHistory.travel !== activation, activation.abandonBeforeWrite() else { return false }
            guard selection.request == focusHistory.current else {
                provisionalSelection = nil
                return false
            }
            cancelUnwrittenSelectionLocked()
            return true
        }
        if restored { observeSelection() }
    }

    func beginSpaceHop(to target: CGWindowID, pid: pid_t, known: Set<CGWindowID>, activation: WindowActivation) {
        stateLock.withLock {
            guard recording, latestActivation === activation else { return }
            focusHistory.beginSpaceHop(to: target, pid: pid, known: known, activation: activation)
        }
    }

    func endSpaceHop(_ activation: WindowActivation, outcome: WindowActivation.Outcome, frontmostPID: pid_t?) {
        let observation: (WindowFocusHistory.Request, Bool)? = stateLock.withLock {
            guard recording, latestActivation === activation, focusHistory.travel === activation else { return nil }
            let refresh = focusHistory.finishTravel()
            focusHistory.settlePromotion(outcome: outcome, frontmostPID: frontmostPID, history: &windowHistory)
            if provisionalSelection?.activation === activation { provisionalSelection = nil }
            guard let pid = frontmostPID else { return nil }
            if let current = focusHistory.current, current.involves(pid) { return (current, refresh) }
            appHistory = WindowUseOrder.promoting(pid, in: appHistory)
            return focusHistory.activate(pid).map { ($0, true) }
        }
        guard let (request, refresh) = observation else { return }
        performOnWatcher { [weak self] in
            guard let self else { return }
            self.retargetObserver(request: request, refresh: refresh || self.observedPID != request.focusPID)
        }
    }

    func frontAppFocus(for pid: pid_t, appPID: pid_t? = nil) -> WindowFocusHistory.FrontAppFocus {
        stateLock.withLock { focusHistory.frontAppFocus(for: pid, appPID: appPID) }
    }

    func resolvingFocus(_ confirmed: CGWindowID?, in snapshot: WindowFocusHistory.FrontAppFocus)
        -> WindowFocusHistory.FrontAppFocus {
        guard let confirmed, let pair = snapshot.navigation, let key = pair.keyFocus,
              key.windowID != confirmed else { return snapshot }
        // A shortcut can beat the observer. Keep the same source through commit,
        // but only a window outside the pair can interrupt a pending raise.
        return stateLock.withLock {
            guard recording, let request = focusHistory.current,
                  focusHistory.lastFocus?.confirmation == snapshot.latest?.confirmation,
                  focusHistory.navigation?.keyFocus?.confirmation == key.confirmation,
                  !pair.contains(confirmed) || !focusHistory.needsConfirmation(request) else { return snapshot }
            guard recordFocus(confirmed, restoreRaise: true, accept: {
                focusHistory.focus(confirmed, for: request)
            }) else { return snapshot }
            return focusHistory.frontAppFocus(for: request.focusPID)
        }
    }

    func endNavigation(cancelledBeforeWrite: Bool = false) {
        let restored = stateLock.withLock {
            if focusHistory.interruptTravel() { return false }
            let previous = focusHistory.current
            if cancelledBeforeWrite {
                cancelUnwrittenSelectionLocked()
            } else {
                endNavigationLocked(keepConfirmation: true)
            }
            return cancelledBeforeWrite || previous != focusHistory.current
        }
        if restored { observeSelection() }
    }

    private func cancelUnwrittenSelectionLocked() {
        focusHistory.cancelUnwrittenSwitch(history: &windowHistory)
        provisionalSelection = nil
        endNavigationLocked()
    }

    private func endNavigationLocked(keepConfirmation: Bool = false) {
        windowHistory = focusHistory.restoringNavigation(in: windowHistory)
        focusHistory.endNavigation(keepConfirmation: keepConfirmation)
    }

    /// Records focus observed elsewhere. `observedByAccessibility` is false
    /// when a focus burst had to fall back to the window server's order, so the
    /// guess is not offered to the next burst as Accessibility evidence.
    func recordObservedFocus(windowID: CGWindowID, pid: pid_t, observedByAccessibility: Bool = true) {
        stateLock.withLock {
            guard recording, let request = focusHistory.current, request.focusPID == pid else { return }
            let restore = observedByAccessibility || focusHistory.leavesNavigation(windowID)
            _ = recordFocus(windowID, restoreRaise: restore) {
                focusHistory.focus(windowID, for: request, observedByAccessibility: observedByAccessibility)
            }
        }
    }

    private func recordFocus(_ windowID: CGWindowID?, restoreRaise: Bool, accept: () -> Bool) -> Bool {
        var history = windowHistory
        if restoreRaise, let windowID { history = focusHistory.restoringRaise(before: windowID, in: history) }
        guard accept(), let windowID else { return false }
        windowHistory = WindowUseOrder.promoting(windowID, in: history)
        return true
    }

    func recordDestroyedWindow(_ windowID: CGWindowID) {
        stateLock.withLock {
            guard recording else { return }
            if focusHistory.raisePair?.contains(windowID) == true {
                windowHistory = focusHistory.restoringNavigation(in: windowHistory, removing: true)
            } else {
                focusHistory.adjustBaseline(in: windowHistory) { $0 == windowID }
            }
            let index = windowHistory.firstIndex(of: windowID)
            if let index { windowHistory.remove(at: index) }
            focusHistory.destroyed(windowID, wasRanked: index != nil)
        }
    }

    /// Rank of an application; one never seen sorts after every known one.
    func rank(of pid: pid_t) -> Int {
        stateLock.withLock { appHistory.firstIndex(of: pid) ?? Int.max }
    }

    /// Records a switch the switcher itself performed. `previous` becomes the
    /// second-most-recent window, so a quick repeat toggles straight back.
    /// Window toggles need an immediate rank. An app-only selection has no
    /// provisional window to undo, so leave the source intact until the write.
    func recordSwitch(to windowID: CGWindowID?, pid: pid_t, from previous: CGWindowID?, focusPID: pid_t? = nil,
                      sourceRequest: WindowFocusHistory.Request? = nil, visible: Bool = true,
                      activation: WindowActivation? = nil) {
        if windowID == nil, let activation {
            activation.onFirstWrite { [weak self] in
                self?.applySwitch(to: nil, pid: pid, from: previous, focusPID: focusPID, sourceRequest: sourceRequest)
            }
        } else {
            applySwitch(to: windowID, pid: pid, from: previous, focusPID: focusPID,
                        sourceRequest: sourceRequest, visible: visible, activation: activation)
        }
    }

    private func applySwitch(to windowID: CGWindowID?, pid: pid_t, from previous: CGWindowID?, focusPID: pid_t?,
                             sourceRequest: WindowFocusHistory.Request?, visible: Bool = false,
                             activation: WindowActivation? = nil) {
        let request = stateLock.withLock { () -> WindowFocusHistory.Request? in
            guard recording else { return nil }
            var source = previous
            // Leaving the pair can beat AX confirmation of another provisional raise.
            if let pair = focusHistory.navigation, pair.cursor == previous, windowID != pair.sibling,
               let key = pair.keyFocus {
                source = key.windowID
                endNavigationLocked()
            }
            focusHistory.switched(
                to: windowID, pid: pid, previous: source, focusPID: focusPID,
                sourceRequest: sourceRequest, windowHistory: windowHistory,
                visible: visible, activation: activation)
            windowHistory = WindowUseOrder.promoting(target: windowID,
                                                     previous: focusHistory.navigation == nil ? source : nil,
                                                     in: windowHistory)
            if let activation, let current = focusHistory.current {
                provisionalSelection = (current, activation)
            } else {
                provisionalSelection = nil
            }
            return focusHistory.current
        }
        guard let request else { return }
        observeSelection()
        activation?.onFirstWrite { [weak self] in
            guard let self else { return }
            self.stateLock.withLock {
                if self.provisionalSelection?.request == request { self.provisionalSelection = nil }
            }
            self.observeSelection()
        }
        if visible, windowID != nil { confirmRaise(request) }
    }

    // A selection, its rollback and the next selection can all precede
    // watcher delivery. Resolve the foreground request here, never at enqueue.
    private func observeSelection() {
        performOnWatcher { [weak self] in
            guard let self, let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                  let request = self.stateLock.withLock({ self.focusHistory.current }),
                  request.involves(pid) else { return }
            self.retargetObserver(request: request, refresh: false)
        }
    }

    // Raising a non-key dialog may not generate a focus notification.
    private func confirmRaise(_ request: WindowFocusHistory.Request) {
        DispatchQueue.main.asyncAfter(deadline: .now() + WindowFocusHistory.switchConfirmationInterval) { [weak self] in
            guard let self, NSWorkspace.shared.frontmostApplication?.processIdentifier == request.focusPID else { return }
            self.performOnWatcher { [weak self] in
                guard let self, self.stateLock.withLock({ self.focusHistory.needsConfirmation(request) }) else { return }
                self.retargetObserver(request: request)
            }
        }
    }

    /// A grouped switch can commit before the source app's new window is listed.
    /// Resolve that use at its original position, behind any newer activations.
    func confirmSwitchSource(_ window: CGWindowID, replacing previous: CGWindowID, for request: WindowFocusHistory.Request) {
        stateLock.withLock {
            guard recording, window != previous, let anchor = windowHistory.firstIndex(of: previous),
                  focusHistory.focus(window, for: request) else { return }
            if let position = windowHistory.firstIndex(of: window) {
                guard position > anchor else { return }
                windowHistory.remove(at: position)
            }
            windowHistory.insert(window, at: anchor)
            if windowHistory.count > WindowUseOrder.limit { windowHistory.removeLast() }
        }
    }

    /// Drops what no longer exists and files windows that were never focused,
    /// using the window server's front-to-back order. Called by the enumerator,
    /// which already has both lists in hand.
    func reconcile(existingWindows: Set<CGWindowID>, frontToBack: FrontToBack,
                   running: Set<pid_t>, revision: UUID) {
        stateLock.withLock {
            guard recording else { return }
            // The window set belongs to the query that captured `revision`.
            // Focus recorded while that query ran bumps the revision, and
            // must not lose the window MRU that recording promoted. A matching
            // revision is the only proof the set is still current.
            if focusHistory.revision == revision {
                if focusHistory.raisePair?.isIntact(in: existingWindows) == false {
                    windowHistory = focusHistory.restoringNavigation(in: windowHistory, removing: true)
                } else {
                    focusHistory.adjustBaseline(in: windowHistory) { !existingWindows.contains($0) }
                }
                windowHistory = WindowUseOrder.reconciled(windowHistory,
                                                          existing: existingWindows,
                                                          frontToBack: frontToBack.windows)
                appHistory = WindowUseOrder.reconciled(appHistory,
                                                       running: running,
                                                       frontToBack: frontToBack.apps)
            }
            focusHistory.reconcile(windows: existingWindows, revision: revision)
        }
    }

    func recordInventory(_ windows: [SwitcherItem], filterPID: pid_t?, revision: UUID) {
        let entries = windows.map {
            WindowUseOrder.Entry(windowID: $0.windowID, pid: $0.pid, visible: $0.isOnScreen && !$0.isMinimized)
        }
        stateLock.withLock {
            if recording { focusHistory.inventory(entries, filterPID: filterPID, revision: revision) }
        }
    }

    func order(_ entries: [WindowUseOrder.Entry], frontToBack: [CGWindowID]) -> [Int] {
        stateLock.withLock {
            let baseline = WindowUseOrder.order(entries, windowHistory: windowHistory,
                                                appHistory: appHistory, frontToBack: frontToBack)
            return focusHistory.order(entries, baseline: baseline)
        }
    }

    private func recordActivation(_ pid: pid_t, handoff: Bool = false, initial: Bool = false) -> WindowFocusHistory.Request? {
        stateLock.withLock {
            guard recording else { return nil }
            if !handoff { appHistory = WindowUseOrder.promoting(pid, in: appHistory) }
            // The switch already installed the destination request. Keep it
            // through our temporary activation and the destination's notification.
            if let request = focusHistory.current, focusHistory.needsConfirmation(request),
               handoff || request.involves(pid) {
                return handoff ? nil : request
            }
            if focusHistory.navigation != nil { endNavigationLocked() }
            return focusHistory.activate(pid, recording: !handoff, initial: initial)
        }
    }

    // MARK: - Lifecycle

    /// The history feeds the switcher and Window Layout's "every app" actions;
    /// with both features off in the hub, nothing observes anything.
    func syncWithFeatures() {
        if AppFeature.switcher.isAvailable || AppFeature.windowLayout.isAvailable {
            start()
        } else {
            stop()
        }
    }

    func start() {
        guard !started else { return }
        started = true
        stateLock.withLock { recording = true }
        // Read on the main thread and handed over, so the watcher never has to
        // ask AppKit for the application list from its own thread.
        lifecycleLock.withLock {
            seedRunningPIDs = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(appActivated(_:)),
                           name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(appTerminated(_:)),
                           name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        if let front = NSWorkspace.shared.frontmostApplication {
            _ = recordActivation(front.processIdentifier, initial: true)
        }
        startWatcher()
    }

    func stop() {
        guard started else { return }
        started = false
        stateLock.withLock {
            recording = false
            latestActivation = nil
            provisionalSelection = nil
            windowHistory.removeAll()
            appHistory.removeAll()
            focusHistory = WindowFocusHistory()
        }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        stopWatcher()
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func appActivated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let pid = app.processIdentifier
        // Our own activation during a handoff is `ActivationHandoff`
        // self-activating on the way out; ranking it would put Vorssaint ahead
        // of the app the user left. Every other activation of Vorssaint, the
        // Dock icon and its own windows included, is a real use and is kept.
        let own = pid == ProcessInfo.processInfo.processIdentifier && ActivationHandoff.isHandingOff
        if !own, SpaceHop.isIntermediateActivation(pid) { return }
        // The application half is exact and free, so it lands right away; the
        // window half needs Accessibility and happens on the watcher thread.
        let request = recordActivation(pid, handoff: own)
        performOnWatcher { [weak self] in self?.retargetObserver(request: request) }
    }

    @objc private func appTerminated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let pid = app.processIdentifier
        stateLock.withLock {
            appHistory.removeAll { $0 == pid }
            focusHistory.terminated(pid)
        }
    }

    // MARK: - Watcher thread

    private func startWatcher() {
        let thread = lifecycleLock.withLock { () -> Thread? in
            if watcherThread != nil {
                if shouldStopWatcher { pendingStartAfterStop = true }
                return nil
            }
            shouldStopWatcher = false
            pendingStartAfterStop = false
            let thread = Thread { [weak self] in self?.runWatcher() }
            thread.name = "Vorssaint Window Focus"
            thread.qualityOfService = .userInitiated
            watcherThread = thread
            return thread
        }
        thread?.start()
    }

    private func stopWatcher() {
        let snapshot = lifecycleLock.withLock { () -> (runLoop: CFRunLoop?, threadExists: Bool) in
            shouldStopWatcher = true
            pendingStartAfterStop = false
            return (watcherRunLoop, watcherThread != nil)
        }
        if let runLoop = snapshot.runLoop {
            // Never join: the run loop is stopped from the outside, exactly as
            // the switcher's tap thread is, so a teardown can never deadlock
            // against work the thread is running on the main thread.
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { CFRunLoopStop(runLoop) }
            CFRunLoopWakeUp(runLoop)
        } else if !snapshot.threadExists {
            lifecycleLock.withLock {
                shouldStopWatcher = false
                watcherThread = nil
            }
        }
    }

    /// Hands work to the watcher's run loop. The result says whether the work
    /// was handed over at all: a watcher that is not running drops it.
    @discardableResult
    private func performOnWatcher(_ work: @escaping () -> Void) -> Bool {
        guard let runLoop = lifecycleLock.withLock({ watcherRunLoop }) else { return false }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue, work)
        CFRunLoopWakeUp(runLoop)
        return true
    }

    private func runWatcher() {
        autoreleasepool {
            let runLoop = CFRunLoopGetCurrent()
            lifecycleLock.withLock { watcherRunLoop = runLoop }

            // A source that is never signalled, so the run loop stays alive
            // between front-application changes without a timer waking the
            // machine up for nothing.
            var context = CFRunLoopSourceContext()
            context.perform = { _ in }
            if let source = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &context) {
                CFRunLoopAddSource(runLoop, source, .defaultMode)
                keepAliveSource = source
            }

            seedFromWindowServer()
            retargetObserver(request: stateLock.withLock { focusHistory.current })

            while !lifecycleLock.withLock({ shouldStopWatcher }) {
                CFRunLoopRun()
            }

            cancelRetry(reason: "watcher_shutdown")
            focusRefreshPending = false
            detachObserver(reason: "watcher_shutdown")
            if let source = keepAliveSource {
                CFRunLoopRemoveSource(runLoop, source, .defaultMode)
                keepAliveSource = nil
            }

            let restart = lifecycleLock.withLock { () -> Bool in
                watcherRunLoop = nil
                watcherThread = nil
                shouldStopWatcher = false
                defer { pendingStartAfterStop = false }
                return pendingStartAfterStop
            }
            if restart { startWatcher() }
        }
    }

    /// First history of the session: the window server's front-to-back order is
    /// the only account of what was used before the app was even running.
    private func seedFromWindowServer() {
        let revision = historyRevision
        reconcile(existingWindows: Set(Self.allWindows()),
                  frontToBack: Self.frontToBack(),
                  running: lifecycleLock.withLock { seedRunningPIDs }, revision: revision)
    }

    // MARK: - Accessibility observation (watcher thread only)

    /// Watches the front application only. A window can take focus without an
    /// activation being posted solely inside the application that already has
    /// the keyboard, so one observer at a time covers every case the
    /// activation notifications miss — for the cost of a single one.
    private func retargetObserver(request: WindowFocusHistory.Request?, refresh: Bool = true, attempt: Int = 0) {
        guard !lifecycleLock.withLock({ shouldStopWatcher }),
              stateLock.withLock({ recording && focusHistory.current == request }) else { return }
        let bound = observedPID == request?.focusPID && !observerNeedsRetry
        if bound && !refresh && !focusRefreshPending && retryTimer == nil { return }
        let pendingRead = retryTimer != nil
        cancelRetry(reason: "retarget")
        if !bound {
            detachObserver(reason: "retarget")
            guard let request, AXIsProcessTrusted() else { return }
            observerNeedsRetry = !installObserver(for: request.focusPID)
        }
        guard let request else { return }
        let needsRead = refresh || focusRefreshPending ? !refreshFocus(for: request) : pendingRead
        guard observerNeedsRetry || needsRead, attempt < 3,
              stateLock.withLock({ recording && focusHistory.current == request }) else { return }
        scheduleRetry(after: 0.2 * Double(attempt + 1)) { [weak self] in
            self?.retargetObserver(request: request, attempt: attempt + 1)
        }
    }

    private func installObserver(for pid: pid_t) -> Bool {
        var created: AXObserver?
        let application = AXUIElementCreateApplication(pid)
        // Without this, an unresponsive application holds the install for its
        // full default timeout, on this thread, once per switch.
        AXUIElementSetMessagingTimeout(application, Self.messagingTimeout)
        var needsRetry = false
        let createResult = AXObserverCreate(pid, Self.focusCallback, &created)
        if createResult == .success, let created {
            let refcon = Unmanaged.passUnretained(self).toOpaque()
            for notification in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification] {
                let result = AXObserverAddNotification(created, application, notification as CFString, refcon)
                if result != .success && result != .notificationUnsupported {
                    needsRetry = true
                }
            }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(created), .defaultMode)
            observer = created
            observedPID = pid
        } else {
            needsRetry = true
        }

        return !needsRetry
    }

    private func cancelRetry(reason: String = "retarget") {
        if let retryTimer { CFRunLoopTimerInvalidate(retryTimer) }
        retryTimer = nil
    }

    private func scheduleRetry(after delay: TimeInterval, _ retry: @escaping () -> Void) {
        let deadline = CFAbsoluteTimeGetCurrent() + delay
        let timer = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, deadline, 0, 0, 0) { _ in retry() }
        retryTimer = timer
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .defaultMode)
    }

    private func detachObserver(reason: String = "retarget") {
        guard let observer else {
            return
        }
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
        // This observer is being destroyed, not kept with fewer subscriptions.
        // Drop it only after detaching its source on this watcher runloop;
        // per-notification Remove would add synchronous remote AX round trips.
        self.observer = nil
        observedPID = nil
    }

    private func refreshFocus(for request: WindowFocusHistory.Request) -> Bool {
        // Stopping writes is not rollback. The tracker releases an unwritten
        // selection only after navigation or Space travel has settled.
        if stateLock.withLock({ provisionalSelection?.request == request }) {
            focusRefreshPending = true
            return true
        }
        let accepted = readFocusedWindow(for: request)
        if accepted { focusRefreshPending = false }
        return accepted
    }

    private func readFocusedWindow(for request: WindowFocusHistory.Request) -> Bool {
        // A request can outlive several selections. Only the individual AX
        // reply belongs to the activation that was current when the read began.
        let (started, activation) = stateLock.withLock {
            (recording && focusHistory.beginFocusRead(for: request), latestActivation)
        }
        guard started else { return false }
        let windowID = WindowActivator.focusedWindowID(for: request.focusPID)
        return stateLock.withLock {
            if latestActivation !== activation {
                return focusHistory.finishFocusRead(nil, for: request)
            }
            return recording && recordFocus(windowID, restoreRaise: request == focusHistory.current) {
                focusHistory.finishFocusRead(windowID, for: request)
            }
        }
    }

    /// C callback: no captures, so the tracker travels in the refcon.
    private static let focusCallback: AXObserverCallback = { observer, _, notification, refcon in
        guard let refcon else { return }
        let tracker = Unmanaged<WindowUseTracker>.fromOpaque(refcon).takeUnretainedValue()
        // The same guards as before, in the same order: the history is not
        // read at all unless the observer that fired is the live one.
        let active = tracker.observer
        let observerMatches = active.map { CFEqual($0, observer) } ?? false
        let current = (active != nil && observerMatches)
            ? tracker.stateLock.withLock({ tracker.focusHistory.current })
            : nil
        let pidMatches = current.map { $0.focusPID == tracker.observedPID } ?? false
        guard let request = current, pidMatches else {
            return
        }
        // Main-window notifications may name a window that does not have focus.
        // Read actual focus and reject replies from an older activation.
        tracker.retargetObserver(request: request)
    }

    // MARK: - Window server

    /// What is on screen, front to back.
    struct FrontToBack {
        let windows: [CGWindowID]
        let apps: [pid_t]
    }

    /// On-screen windows and their applications, front to back. This is real
    /// z-order, and for anything never seen taking focus it is the only
    /// evidence of how recently it was used.
    static func frontToBack() -> FrontToBack {
        let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                             kCGNullWindowID) as? [[String: Any]] ?? []
        var windows: [CGWindowID] = []
        var apps: [pid_t] = []
        var seenApps = Set<pid_t>()
        for entry in raw where (entry[kCGWindowLayer as String] as? Int) == 0 {
            guard let windowID = entry[kCGWindowNumber as String] as? CGWindowID else { continue }
            windows.append(windowID)
            if let pid = entry[kCGWindowOwnerPID as String] as? pid_t, seenApps.insert(pid).inserted {
                apps.append(pid)
            }
        }
        return FrontToBack(windows: windows, apps: apps)
    }

    private static func allWindows() -> [CGWindowID] {
        let raw = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        return raw.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
    }
}
