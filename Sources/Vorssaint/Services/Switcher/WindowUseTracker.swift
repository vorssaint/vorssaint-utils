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
/// WindowServer focus hints land immediately. One settled AX read can undo
/// speculative sibling promotions from a burst of raised windows.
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
    private var focusBurst = WindowFocusBurst()

    // WindowServer hints and the settle timer run on main.
    private var settleWork: (() -> Void)?
    private lazy var settleTimer: Timer = {
        let timer = Timer(fire: .distantFuture, interval: 1, repeats: true) { [weak self] timer in
            timer.fireDate = .distantFuture
            let work = self?.settleWork
            self?.settleWork = nil
            work?()
        }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }()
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
    private var retryTimer: CFRunLoopTimer?
    private var keepAliveSource: CFRunLoopSource?

    private init() {}

    // MARK: - History

    /// Most recently used windows, most recent first.
    var windows: [CGWindowID] { stateLock.withLock { windowHistory } }

    /// Most recently used applications, most recent first.
    var apps: [pid_t] { stateLock.withLock { appHistory } }

    var historyRevision: UUID { stateLock.withLock { focusHistory.revision } }

    func frontAppFocus(for pid: pid_t, appPID: pid_t? = nil) -> WindowFocusHistory.FrontAppFocus {
        stateLock.withLock { focusHistory.frontAppFocus(for: pid, appPID: appPID) }
    }

    func recordWindowServerFocus(windowID: CGWindowID, pid: pid_t, spaces: Set<UInt64>?) {
        var burst: UUID?
        recordObservedFocus(windowID: windowID, pid: pid) {
            burst = focusBurst.hint(windowID, pid: pid, spaces: spaces, windows: windowHistory, focus: focusHistory)
        }
        guard let burst else { return }
        armFocusSettle { [weak self] in self?.submitFocusBurst(burst) }
    }

    private func armFocusSettle(_ work: @escaping () -> Void) {
        settleWork = work
        settleTimer.fireDate = Date(timeIntervalSinceNow: WindowFocusBurst.settleInterval)
    }

    func cancelFocusBurst() {
        stateLock.withLock { focusBurst.cancel() }
    }

    private func submitFocusBurst(_ id: UUID) {
        stateLock.withLock {
            guard focusBurst.submit(id) else { return }
            if !performOnWatcher({ [weak self] in self?.readFocusBurst(id) }) { focusBurst.discardRead() }
        }
    }

    private func readFocusBurst(_ id: UUID) {
        let context = stateLock.withLock { focusBurst.readerContext(id) }
        let pid = context.flatMap { $0 == focusBurstContext() ? $0.pid : nil }
        let ax = pid.flatMap { WindowActivator.focusedWindowID(for: $0) }
        let stack = pid != nil && ax == nil ? Self.frontToBack().windows : []
        let contextMatches = pid != nil && context == focusBurstContext()
        stateLock.withLock {
            focusBurst.finish(id, ax: ax, frontToBack: stack, contextMatches: contextMatches,
                              windows: &windowHistory, focus: &focusHistory)
        }
    }

    private func focusBurstContext() -> WindowFocusBurst.Context? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let spaces = SpaceWindowBridge.topology(displayIDsByUUID: [:])?.visibleSpaces else { return nil }
        return .init(pid: pid, spaces: spaces)
    }

    func recordObservedFocus(windowID: CGWindowID, pid: pid_t, beforePromotion: () -> Void = {}) {
        stateLock.withLock {
            guard recording, let request = focusHistory.current, request.focusPID == pid else { return }
            beforePromotion()
            focusHistory.focus(windowID, for: request)
            windowHistory = WindowUseOrder.promoting(windowID, in: windowHistory)
        }
    }

    func recordDestroyedWindow(_ windowID: CGWindowID) {
        stateLock.withLock {
            guard recording else { return }
            focusBurst.destroyed(windowID)
            if let index = windowHistory.firstIndex(of: windowID) { windowHistory.remove(at: index) }
            focusHistory.destroyed(windowID)
        }
    }

    /// Rank of an application; one never seen sorts after every known one.
    func rank(of pid: pid_t) -> Int {
        stateLock.withLock { appHistory.firstIndex(of: pid) ?? Int.max }
    }

    /// Records a switch the switcher itself performed. `previous` becomes the
    /// second-most-recent window, so a quick repeat toggles straight back.
    /// Applied immediately because the window server's order lags an
    /// activation by a frame or two, and a flick is faster than that.
    func recordSwitch(to windowID: CGWindowID?, pid: pid_t, from previous: CGWindowID?, focusPID: pid_t? = nil,
                      sourceRequest: WindowFocusHistory.Request? = nil) {
        stateLock.withLock {
            guard recording else { return }
            focusBurst.cancel()
            focusHistory.switched(to: windowID, pid: pid, previous: previous, focusPID: focusPID, sourceRequest: sourceRequest)
            windowHistory = WindowUseOrder.promoting(target: windowID,
                                                     previous: previous,
                                                     in: windowHistory)
        }
    }

    /// A grouped switch can commit before the source app's new window is listed.
    /// Resolve that use at its original position, behind any newer activations.
    func confirmSwitchSource(_ window: CGWindowID, replacing previous: CGWindowID, for request: WindowFocusHistory.Request) {
        stateLock.withLock {
            guard recording, window != previous, let anchor = windowHistory.firstIndex(of: previous),
                  focusHistory.focus(window, for: request) else { return }
            focusBurst.cancel()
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
                let reconciled = WindowUseOrder.reconciled(windowHistory,
                                                          existing: existingWindows,
                                                          frontToBack: frontToBack.windows)
                if reconciled != windowHistory { focusBurst.cancel() }
                windowHistory = reconciled
                appHistory = WindowUseOrder.reconciled(appHistory,
                                                       running: running,
                                                       frontToBack: frontToBack.apps)
            }
            focusHistory.reconcile(windows: existingWindows, revision: revision)
        }
    }

    func order(_ entries: [WindowUseOrder.Entry], frontToBack: [CGWindowID]) -> [Int] {
        stateLock.withLock {
            let baseline = WindowUseOrder.order(entries, windowHistory: windowHistory,
                                                appHistory: appHistory, frontToBack: frontToBack)
            return focusHistory.order(entries, baseline: baseline)
        }
    }

    private func promote(app pid: pid_t) {
        stateLock.withLock {
            guard recording else { return }
            appHistory = WindowUseOrder.promoting(pid, in: appHistory)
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
            promote(app: front.processIdentifier)
            stateLock.withLock { _ = focusHistory.activate(front.processIdentifier) }
        }
        startWatcher()
    }

    func stop() {
        guard started else { return }
        started = false
        stateLock.withLock {
            recording = false
            focusBurst.cancel()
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
        // The application half is exact and free, so it lands right away; the
        // window half needs Accessibility and happens on the watcher thread.
        let request = stateLock.withLock { () -> WindowFocusHistory.Request? in
            guard recording else { return nil }
            focusBurst.cancel()
            if !own { appHistory = WindowUseOrder.promoting(pid, in: appHistory) }
            return focusHistory.activate(pid, recording: !own)
        }
        performOnWatcher { [weak self] in self?.retargetObserver(request: request) }
    }

    @objc private func appTerminated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let pid = app.processIdentifier
        stateLock.withLock {
            focusBurst.cancel()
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
            detachObserver(reason: "watcher_shutdown")
            if let source = keepAliveSource {
                CFRunLoopRemoveSource(runLoop, source, .defaultMode)
                keepAliveSource = nil
            }

            let restart = stateLock.withLock {
                focusBurst.discardRead()
                return lifecycleLock.withLock {
                    watcherRunLoop = nil
                    watcherThread = nil
                    shouldStopWatcher = false
                    defer { pendingStartAfterStop = false }
                    return pendingStartAfterStop
                }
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
    ///
    /// Every step of the chain is measured on its own, so a late observation
    /// can be told apart into a late dispatch, a slow teardown of the old
    /// observer and a slow registration of the new one.
    private func retargetObserver(request: WindowFocusHistory.Request?, attempt: Int = 0) {
        // The same two guards as before, in the same order and with the same
        // number of lock round trips: the second one is not read at all when
        // the watcher is already stopping.
        let watcherStopping = lifecycleLock.withLock { shouldStopWatcher }
        let requestIsCurrent: Bool = watcherStopping ? false : stateLock.withLock { recording && focusHistory.current == request }
        guard !watcherStopping, requestIsCurrent else {
            return
        }
        cancelRetry(reason: "retarget")
        detachObserver(reason: "retarget")
        guard let request else {
            return
        }
        let trusted = AXIsProcessTrusted()
        guard trusted else {
            return
        }
        let pid = request.focusPID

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

        // Activation itself posts no focus change, so the window the app came
        // back to has to be asked for once. Any change that races this arrives
        // through the observer, which is already installed.
        let foundFocus = readFocusedWindow(for: request)
        if needsRetry || !foundFocus {
            scheduleRetry(request, attempt: attempt)
        }
    }

    private func cancelRetry(reason: String = "retarget") {
        if let retryTimer { CFRunLoopTimerInvalidate(retryTimer) }
        retryTimer = nil
    }

    private func scheduleRetry(_ request: WindowFocusHistory.Request, attempt: Int, reason: String = "") {
        // A launch may not yet serve AX. Three one-shot retries, no idle polling.
        // The request is not read at all once the attempts are used up.
        let withinLimit = attempt < 3
        let requestIsCurrent: Bool = withinLimit ? stateLock.withLock({ recording && focusHistory.current == request }) : false
        guard withinLimit, requestIsCurrent else {
            return
        }
        let deadline = CFAbsoluteTimeGetCurrent() + 0.2 * Double(attempt + 1)
        let timer = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, deadline, 0, 0, 0) { [weak self] _ in
            self?.retargetObserver(request: request, attempt: attempt + 1)
        }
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

    private func readFocusedWindow(for request: WindowFocusHistory.Request) -> Bool {
        guard stateLock.withLock({ recording && focusHistory.beginFocusRead(for: request) }) else { return false }
        let windowID = WindowActivator.focusedWindowID(for: request.focusPID)
        return stateLock.withLock {
            guard recording, focusHistory.finishFocusRead(windowID, for: request), let windowID else { return false }
            focusBurst.cancel()
            windowHistory = WindowUseOrder.promoting(windowID, in: windowHistory)
            return true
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
        _ = tracker.readFocusedWindow(for: request)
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
