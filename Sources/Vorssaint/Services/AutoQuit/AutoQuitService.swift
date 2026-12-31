// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine

/// Quits an app when its last window closes. Each regular app gets an
/// Accessibility observer that
/// watches windows being created and destroyed; when an app that had at least
/// one window drops to zero standard windows and shows nothing else on screen,
/// it's asked to quit (a normal terminate, so unsaved-changes dialogs still
/// appear).
///
/// Predictable by design: apps that launch window-less are never touched, and
/// any app can be kept running through the exception list. Requires
/// Accessibility.
final class AutoQuitService: ObservableObject {
    static let shared = AutoQuitService()

    /// Bundle ids never auto-quit; mirrors the persisted list for the UI.
    @Published private(set) var exceptions: [String] = []
    /// Menu bar apps explicitly allowed to quit while they are in the Dock.
    @Published private(set) var dockApps: [String] = []

    private static let appNotifications = [
        kAXWindowCreatedNotification,
        kAXMainWindowChangedNotification,
        kAXFocusedWindowChangedNotification,
        kAXApplicationActivatedNotification,
        kAXApplicationDeactivatedNotification,
        kAXApplicationHiddenNotification,
        kAXApplicationShownNotification
    ]
    private static let windowNotifications = [
        kAXUIElementDestroyedNotification,
        kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification
    ]
    private static let windowRefreshNotifications = Set([
        kAXWindowCreatedNotification as String,
        kAXWindowDeminiaturizedNotification as String,
        kAXApplicationShownNotification as String,
        kAXApplicationActivatedNotification as String,
        kAXMainWindowChangedNotification as String,
        kAXFocusedWindowChangedNotification as String
    ])

    private var running = false
    private var observers: [pid_t: AXObserver] = [:]
    /// Apps that have shown at least one window since we started watching them.
    /// Only these are eligible to quit, so window-less agents stay put.
    private var hadWindows: [pid_t: Bool] = [:]
    private var launchToken: NSObjectProtocol?
    private var terminateToken: NSObjectProtocol?
    private var activateToken: NSObjectProtocol?
    private var spaceChangeToken: NSObjectProtocol?
    private var closeRequestTap: CFMachPort?
    private var closeRequestRunLoopSource: CFRunLoopSource?
    private var recentCloseButtonRequests: [pid_t: Date] = [:]
    private var lastScheduledChecks: [pid_t: Date] = [:]
    private var pendingQuitChecks: [pid_t: DispatchWorkItem] = [:]
    /// Apps whose attach is waiting on a retry, so a second round never starts.
    private var retryingApps = Set<pid_t>()
    private var minimizedWindows: [pid_t: AutoQuitSupport.MinimizedWindows<AXUIElement>] = [:]
    /// Apps with a refresh already waiting for the next run loop turn.
    private var pendingRefreshes = Set<pid_t>()
    private struct WindowWatchRetryState {
        let origin: DispatchTime
        var attemptsScheduled: Int
        var pendingTimerID: UUID?
    }
    /// Refreshes that found the app eligible but had no window to watch.
    private var windowWatchRetries: [pid_t: WindowWatchRetryState] = [:]

    private let closeRequestGrace: TimeInterval = 5

    private init() {
        reloadExceptions()
        reloadDockApps()
    }

    var isRunning: Bool { running }

    // MARK: - Lifecycle

    func syncWithPreferences() {
        let enabled = AppFeature.autoQuit.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.autoQuitEnabled)
        if enabled, Permissions.shared.accessibility {
            start()
        } else {
            stop()
        }
    }

    private func start() {
        guard !running else { return }
        running = true

        let center = NSWorkspace.shared.notificationCenter
        launchToken = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification,
                                         object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.attach(app)
        }
        terminateToken = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                            object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.detach(pid: app.processIdentifier)
        }
        // Some apps start as background helpers and only take a Dock icon later,
        // when they finally show a window. They are not "regular" at launch, so
        // the notification above skips them for good and closing their window
        // does nothing. Coming to the front is the moment they are certainly a
        // normal app, and attaching again costs a dictionary lookup.
        activateToken = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                           object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.handleAppActivated(app)
        }
        // AX cannot describe a window parked on another Space. Keep such apps
        // dormant after the bounded retry round, then try them again when the
        // visible Space changes instead of polling them for their lifetime.
        spaceChangeToken = center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                              object: nil, queue: .main) { [weak self] _ in
            self?.rearmWindowWatchRetries()
        }

        for app in NSWorkspace.shared.runningApplications {
            attach(app)
        }
        startCloseRequestMonitor()
    }

    /// Force-stops all observers and the close-request tap regardless of the
    /// preference. Used before the app resets its own permissions, so a revoked
    /// Accessibility grant can never leave a live tap behind.
    func suspend() { stop() }

    private func stop() {
        guard running else { return }
        running = false
        let center = NSWorkspace.shared.notificationCenter
        if let launchToken { center.removeObserver(launchToken) }
        if let terminateToken { center.removeObserver(terminateToken) }
        if let activateToken { center.removeObserver(activateToken) }
        if let spaceChangeToken { center.removeObserver(spaceChangeToken) }
        launchToken = nil
        terminateToken = nil
        activateToken = nil
        spaceChangeToken = nil
        stopCloseRequestMonitor()
        // Snapshot the keys — detach(pid:) mutates the dictionary.
        for pid in Array(observers.keys) { detach(pid: pid) }
        observers.removeAll()
        hadWindows.removeAll()
        recentCloseButtonRequests.removeAll()
        lastScheduledChecks.removeAll()
        retryingApps.removeAll()
        minimizedWindows.removeAll()
        pendingRefreshes.removeAll()
        windowWatchRetries.removeAll()
    }

    // MARK: - Per-app observers

    private func handleAppActivated(_ app: NSRunningApplication) {
        guard running, app.activationPolicy == .regular else { return }
        let pid = app.processIdentifier
        guard pid != getpid() else { return }
        if observers[pid] != nil {
            scheduleRefresh(pid: pid)
        } else {
            retryingApps.remove(pid)
            attach(app)
        }
    }

    private func attach(_ app: NSRunningApplication) {
        attach(app, attempt: 0)
    }

    private func attach(_ app: NSRunningApplication, attempt: Int) {
        guard running, app.activationPolicy == .regular else { return }
        let pid = app.processIdentifier
        guard pid != getpid(), observers[pid] == nil else { return }
        // An app that never answers is retried on a growing delay below. Since
        // switching to an app also brings us here, a fresh round would start
        // every time the user came back to it; one round at a time is enough.
        if attempt == 0, retryingApps.contains(pid) { return }

        let appElement = AXUIElementCreateApplication(pid)
        // A launching app that is busy (say, blocked on a Keychain prompt)
        // would hold every synchronous AX call below for the default
        // timeout apiece, freezing the main thread and every event tap with
        // it: typing dies system wide (issue #189). Give up fast and retry
        // with growing spacing until the app services its run loop again.
        AXUIElementSetMessagingTimeout(appElement, 0.35)
        // The probe asks for windows rather than the application's role. A
        // Chromium app (Electron, and the browsers) answers a role query on its
        // application element by switching its renderers into full
        // accessibility mode, and from then on it rebuilds and ships an
        // accessibility tree on every DOM change for the life of the process —
        // a few percent of a core, forever, in an app this feature only ever
        // needed a window count from (issue #953). Windows are the same
        // liveness signal, are what the refresh below reads anyway, and leave
        // that mode alone; WindowEnumerator probes the same way.
        var windows: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windows) == .cannotComplete {
            guard attempt < 6 else { retryingApps.remove(pid); return }
            retryingApps.insert(pid)
            let delays = [0.15, 0.4, 1.0, 2.5, 5.0, 10.0]
            let delay = attempt < delays.count ? delays[attempt] : 5.0 * pow(2.0, Double(attempt))
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.running, !app.isTerminated else { return }
                self.attach(app, attempt: attempt + 1)
            }
            return
        }
        retryingApps.remove(pid)

        var observerRef: AXObserver?
        guard AXObserverCreate(pid, autoQuitAXCallback, &observerRef) == .success,
              let observer = observerRef else { return }

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for notification in Self.appNotifications {
            AXObserverAddNotification(observer, appElement, notification as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer

        // Watch the windows that already exist and seed the "had windows" flag.
        refreshWindows(pid: pid, observer: observer)
    }

    private func detach(pid: pid_t) {
        if let observer = observers[pid] {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observers[pid] = nil
        hadWindows[pid] = nil
        recentCloseButtonRequests[pid] = nil
        lastScheduledChecks[pid] = nil
        cancelPendingQuit(pid: pid)
        retryingApps.remove(pid)
        minimizedWindows[pid] = nil
        pendingRefreshes.remove(pid)
        windowWatchRetries[pid] = nil
    }

    /// Called from the C observer callback (on the main run loop).
    func handleAX(observer: AXObserver, element: AXUIElement, notification: String) {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        if pid == 0, let observerPID = pidForObserver(observer) {
            pid = observerPID
        }
        guard pid != 0 else { return }

        if notification == (kAXWindowMiniaturizedNotification as String) {
            markMinimizedWindow(pid: pid, element: element)
            cancelPendingQuit(pid: pid)
            return
        }
        if notification == (kAXWindowDeminiaturizedNotification as String) {
            clearMinimizedWindow(pid: pid, element: element)
        }
        if notification == (kAXUIElementDestroyedNotification as String) {
            clearMinimizedWindow(pid: pid, element: element)
        }

        if Self.windowRefreshNotifications.contains(notification), observers[pid] != nil {
            scheduleRefresh(pid: pid)
        }
        let event = Self.autoQuitEvent(for: notification)
        if event == .windowCreated, pendingQuitChecks[pid] != nil,
           Self.isStandardWindow(element, minimized: nil, pid: pid,
                                 deadline: ProcessInfo.processInfo.systemUptime + Self.windowScanBudget,
                                 bundleIdentifier: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier) == true {
            // A window can open and close again before the coalesced refresh.
            cancelPendingQuit(pid: pid)
        }
        if AutoQuitSupport.shouldScheduleWindowCheck(for: event,
                                                     hasRecentCloseRequest: hasRecentCloseButtonRequest(pid: pid)) {
            scheduleWindowChecks(pid: pid)
        }
    }

    private static func autoQuitEvent(for notification: String) -> AutoQuitWindowEvent {
        if notification == (kAXUIElementDestroyedNotification as String) {
            return .windowDestroyed
        }
        if notification == (kAXApplicationHiddenNotification as String) {
            return .appHidden
        }
        if notification == (kAXApplicationDeactivatedNotification as String) {
            return .appDeactivated
        }
        if notification == (kAXApplicationActivatedNotification as String) {
            return .appActivated
        }
        if notification == (kAXMainWindowChangedNotification as String) {
            return .mainWindowChanged
        }
        if notification == (kAXFocusedWindowChangedNotification as String) {
            return .focusedWindowChanged
        }
        if notification == (kAXWindowCreatedNotification as String) {
            return .windowCreated
        }
        if notification == (kAXWindowDeminiaturizedNotification as String) {
            return .windowDeminiaturized
        }
        if notification == (kAXApplicationShownNotification as String) {
            return .appShown
        }
        return .other
    }

    /// When to look at an app after something closed. A window that just went
    /// away is still on screen while it fades out (measured on macOS 27: about
    /// a quarter of a second), and a look that finds a window simply stops
    /// there. A single look was a coin flip against that fade, and losing it
    /// meant the app was never asked to quit at all. Two more looks settle it,
    /// with room for slower machines.
    private static let closeCheckOffsets: [TimeInterval] = [0.35, 1.0, 2.2]
    /// Share one AX budget across the whole pass, including both reads
    /// before termination. A slow window must not get a timeout per attribute.
    private static let windowScanBudget: TimeInterval = 0.35

    /// Accessibility can list no windows for an app the window server still
    /// shows one for: it answers late for an app that is busy, and it cannot
    /// describe a window parked on a Space that is not visible at all. Either
    /// way the app is marked eligible with nothing to watch, so the close that
    /// should quit it destroys a window nobody registered for and no check is
    /// ever scheduled (issue #1008). Look again a few times: Accessibility
    /// usually catches up within the first, and when it never does the retries
    /// stop rather than polling for the life of the app. These are offsets from
    /// the start of one retry round, not delays chained from each retry.
    private static let windowWatchRetryOffsets: [TimeInterval] = [0.5, 1.5, 4.0]

    private func scheduleWindowChecks(pid: pid_t) {
        guard let observer = observers[pid] else { return }
        // Closing several windows at once (or a click plus the window going
        // away right after it) would otherwise pile up a round of checks per
        // window. One round covers them all.
        let now = Date()
        if let last = lastScheduledChecks[pid], now.timeIntervalSince(last) < 0.25 { return }
        lastScheduledChecks[pid] = now
        let origin = DispatchTime.now()
        for offset in Self.closeCheckOffsets {
            DispatchQueue.main.asyncAfter(deadline: origin + offset) { [weak self] in
                guard let self, let currentObserver = self.observers[pid],
                      CFEqual(currentObserver, observer) else { return }
                self.checkWindows(pid: pid)
            }
        }
    }

    private func checkWindows(pid: pid_t) {
        guard pendingQuitChecks[pid] == nil, quitCandidate(pid: pid) != nil else { return }
        let windowlessSince = DispatchTime.now()

        // Full-screen transitions can briefly leave an app without a window.
        // Wait for that transition to settle before counting this as a close.
        scheduleQuitCheck(pid: pid, deadline: windowlessSince + 1.2) { service in
            service.confirmClose(pid: pid, windowlessSince: windowlessSince)
        }
    }

    private func confirmClose(pid: pid_t, windowlessSince: DispatchTime) {
        let delay = AutoQuitSupport.validatedDelaySeconds(
            UserDefaults.standard.integer(forKey: DefaultsKey.autoQuitDelaySeconds))
        guard let app = quitCandidate(pid: pid, recheckBeforeQuit: delay == 0) else { return }
        guard delay > 0 else {
            quit(app, pid: pid)
            return
        }

        // A close button can hide the app. Carry forward that confirmed close
        // even after the short grace period for detecting close requests ends.
        let closedWhileHidden = app.isHidden
        scheduleQuitCheck(pid: pid, deadline: windowlessSince + .seconds(delay)) { service in
            guard let app = service.quitCandidate(pid: pid, closedWhileHidden: closedWhileHidden,
                                                  recheckBeforeQuit: true) else { return }
            service.quit(app, pid: pid)
        }
    }

    private func scheduleQuitCheck(pid: pid_t, deadline: DispatchTime,
                                   action: @escaping (AutoQuitService) -> Void) {
        let check = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingQuitChecks[pid] = nil
            action(self)
        }
        pendingQuitChecks[pid] = check
        DispatchQueue.main.asyncAfter(deadline: deadline, execute: check)
    }

    private func cancelPendingQuit(pid: pid_t) {
        pendingQuitChecks.removeValue(forKey: pid)?.cancel()
    }

    private func quitCandidate(pid: pid_t, closedWhileHidden: Bool = false,
                               recheckBeforeQuit: Bool = false) -> NSRunningApplication? {
        guard running, Permissions.shared.accessibility, hadWindows[pid] == true,
              let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else { return nil }
        let appIsExcepted = AutoQuitSupport.isQuitExempt(bundleIdentifier: app.bundleIdentifier,
                                                        bundleURL: app.bundleURL,
                                                        isInDock: app.activationPolicy == .regular,
                                                        exceptions: exceptions,
                                                        dockApps: dockApps)
        // Cheap early-outs before any synchronous AX IPC: excepted apps and
        // hidden apps without close intent can never quit below.
        guard !appIsExcepted else { return nil }
        if app.isHidden && !closedWhileHidden && !hasRecentCloseButtonRequest(pid: pid) { return nil }

        let appElement = AXUIElementCreateApplication(pid)
        let deadline = ProcessInfo.processInfo.systemUptime + Self.windowScanBudget

        func canQuit() -> Bool {
            let evidence = standardWindows(of: appElement, pid: pid, deadline: deadline, beforeQuit: true).evidence
            let knownMinimized = minimizedWindows[pid]?.entries.isEmpty == false
            let hasWindow = knownMinimized || evidence.keepsAppAlive { requireMinimizedTag in
                hasWindowServerUserWindow(pid: pid, countsEverythingShown: true, requireMinimizedTag: requireMinimizedTag)
            }
            let hidden = app.isHidden
            return AutoQuitSupport.shouldQuitAfterWindowCheck(
                hadWindows: hadWindows[pid] == true,
                appIsTerminated: app.isTerminated,
                appIsExcepted: appIsExcepted,
                appIsHidden: hidden,
                hiddenByCloseRequest: hidden && (closedWhileHidden || hasRecentCloseButtonRequest(pid: pid)),
                hasKnownMinimizedWindow: knownMinimized,
                hasUserFacingWindow: hasWindow)
                && !hasRunningDependentApplication(hostBundleIdentifier: app.bundleIdentifier, excluding: pid)
                && ProcessInfo.processInfo.systemUptime < deadline
        }
        guard canQuit() else { return nil }
        // Recheck immediately before termination under the same AX budget.
        if recheckBeforeQuit && !canQuit() { return nil }
        return app
    }

    private func quit(_ app: NSRunningApplication, pid: pid_t) {
        hadWindows[pid] = false
        recentCloseButtonRequests[pid] = nil
        minimizedWindows[pid] = nil
        app.terminate()
    }

    private func hasRunningDependentApplication(hostBundleIdentifier: String?,
                                                excluding hostPID: pid_t) -> Bool {
        let bundleURLs = NSWorkspace.shared.runningApplications.compactMap { app -> URL? in
            guard app.processIdentifier != hostPID,
                  !app.isTerminated,
                  app.activationPolicy == .regular else { return nil }
            return app.bundleURL
        }
        return AutoQuitSupport.hasDependentApplication(
            hostBundleIdentifier: hostBundleIdentifier,
            applicationBundleURLs: bundleURLs)
    }

    /// Switching to an app fires activated, main window changed and focused
    /// window changed one after the other, and each of them wants the same
    /// refresh, which reads every window of the app synchronously. One per run
    /// loop turn covers the burst. It has to stay that short: the refresh is
    /// what marks an app as having had a window, and the close that quits it
    /// can follow immediately.
    private func scheduleRefresh(pid: pid_t) {
        guard pendingRefreshes.insert(pid).inserted else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.pendingRefreshes.remove(pid) != nil, self.running,
                  let observer = self.observers[pid] else { return }
            self.refreshWindows(pid: pid, observer: observer)
        }
    }

    private func refreshWindows(pid: pid_t, observer: AXObserver) {
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let appElement = AXUIElementCreateApplication(pid)
        let deadline = ProcessInfo.processInfo.systemUptime + Self.windowScanBudget
        var watchedWindows = 0
        let windows = standardWindows(of: appElement, pid: pid, deadline: deadline) { window in
            if watch(window: window, observer: observer, refcon: refcon, deadline: deadline) { watchedWindows += 1 }
        }.windows
        // The window-server scan is only needed when Accessibility handed us
        // nothing.
        let serverWindow = windows.isEmpty ? hasWindowServerUserWindow(pid: pid) : nil
        let foundUserWindow = !windows.isEmpty || serverWindow == true
        if foundUserWindow {
            hadWindows[pid] = true
            cancelPendingQuit(pid: pid)
        }
        // Every user window needs a destroy notification. Accessibility can
        // list none despite the window server seeing one, or an individual
        // registration can fail after the list succeeds. An app that has never
        // yet shown any window also retries during its initial watch window so
        // apps creating windows asynchronously on launch are caught.
        if ProcessInfo.processInfo.systemUptime >= deadline
            || AutoQuitSupport.needsWindowWatchRetry(registeredWindows: watchedWindows,
                                                     listedWindows: windows.count,
                                                     foundUserWindow: foundUserWindow,
                                                     hadPriorWindows: hadWindows[pid] == true) {
            scheduleWindowWatchRetry(pid: pid)
        } else {
            windowWatchRetries[pid] = nil
        }
    }

    private func scheduleWindowWatchRetry(pid: pid_t) {
        var retry = windowWatchRetries[pid]
            ?? WindowWatchRetryState(origin: .now(), attemptsScheduled: 0, pendingTimerID: nil)
        guard retry.pendingTimerID == nil,
              retry.attemptsScheduled < Self.windowWatchRetryOffsets.count else { return }
        let attempt = retry.attemptsScheduled
        let timerID = UUID()
        retry.attemptsScheduled += 1
        retry.pendingTimerID = timerID
        windowWatchRetries[pid] = retry
        DispatchQueue.main.asyncAfter(
            deadline: retry.origin + Self.windowWatchRetryOffsets[attempt]
        ) { [weak self] in
            guard let self, self.running,
                  var retry = self.windowWatchRetries[pid],
                  retry.pendingTimerID == timerID,
                  let observer = self.observers[pid] else { return }
            retry.pendingTimerID = nil
            self.windowWatchRetries[pid] = retry
            self.refreshWindows(pid: pid, observer: observer)
        }
    }

    private func rearmWindowWatchRetries() {
        // A new Space starts a new bounded round. Removing the state also makes
        // any timer from the previous round stale before the immediate refresh.
        for pid in Array(windowWatchRetries.keys) {
            guard let observer = observers[pid] else {
                windowWatchRetries[pid] = nil
                continue
            }
            windowWatchRetries[pid] = nil
            refreshWindows(pid: pid, observer: observer)
        }
    }

    /// Reports whether the window ended up watched for the one notification the
    /// close path depends on. Only the destroyed one schedules a check, so it
    /// alone decides: a window that refused the miniaturize notifications is
    /// still a window auto-quit can act on.
    private func watch(window: AXUIElement, observer: AXObserver, refcon: UnsafeMutableRawPointer,
                       deadline: TimeInterval) -> Bool {
        var watched = false
        for notification in Self.windowNotifications {
            guard AXWindowResolver.prepareForRequest(window, deadline: deadline) else { break }
            let result = AXObserverAddNotification(observer, window, notification as CFString, refcon)
            if result == .cannotComplete { break }
            if notification == kAXUIElementDestroyedNotification {
                watched = AutoQuitSupport.isWindowNotificationRegistered(result)
            }
        }
        return watched
    }

    private func pidForObserver(_ observer: AXObserver) -> pid_t? {
        observers.first { entry in CFEqual(entry.value, observer) }?.key
    }

    private func standardWindows(of appElement: AXUIElement, pid: pid_t, deadline: TimeInterval,
                                 beforeQuit: Bool = false, onWindow: (AXUIElement) -> Void = { _ in })
        -> (windows: [AXUIElement], evidence: AutoQuitSupport.WindowEvidence) {
        guard AXWindowResolver.prepareForRequest(appElement, deadline: deadline) else { return ([], .uncertain) }
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value)
        let listed = status == .success ? value as? [AXUIElement] : nil
        lazy var bundleIdentifier = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        lazy var onScreen = WindowServerSupport.onScreenWindowInfo()
        var visited: [AXUIElement] = []
        var result: [AXUIElement] = []
        let evidence = AutoQuitSupport.WindowEvidence.scan(status: status, listed: listed, fallback: { attribute, failed in
            guard AXWindowResolver.prepareForRequest(appElement, deadline: deadline) else {
                failed()
                return nil
            }
            return Self.windowAttribute(appElement, attribute, onFailure: failed)
        }) { window, evidence in
            guard ProcessInfo.processInfo.systemUptime < deadline else {
                evidence = .uncertain
                return
            }
            guard !visited.contains(where: { CFEqual($0, window) }) else { return }
            visited.append(window)
            if beforeQuit, minimizedWindows[pid]?.contains(window) == true { return }
            guard AXWindowResolver.prepareForRequest(window, deadline: deadline) else {
                evidence = .uncertain
                return
            }
            let minimized = Self.boolAttribute(window, kAXMinimizedAttribute as String)
            // After a veto only the remaining minimized windows matter for
            // later checks. Skip the role and fullscreen reads for the rest.
            if beforeQuit, minimized != true {
                if minimized == nil { evidence = .uncertain }
                if evidence == .present || evidence == .uncertain || minimizedWindows[pid]?.entries.isEmpty == false {
                    return
                }
            }
            // A restored media project can already have reverted to a dialog
            // subrole. Reconcile it before filtering out nonstandard windows.
            if !beforeQuit, minimized == false,
               let tracked = minimizedWindows[pid]?.entries.first(where: { CFEqual($0.element, window) }),
               listed?.contains(where: { CFEqual($0, window) }) == true,
               Self.ownerPID(of: window) == pid, AXWindowResolver.prepareForRequest(window, deadline: deadline),
               let id = AXWindowResolver.windowID(for: window),
               tracked.id == nil || tracked.id == id,
               AutoQuitSupport.confirmsRestore(windowID: id, pid: pid, windows: onScreen,
                                               minimized: Self.minimizedTagForRestore(id)) {
                clearMinimizedWindow(pid: pid, element: window)
            }
            guard let standard = Self.isStandardWindow(window, minimized: minimized, pid: pid, deadline: deadline,
                                                       bundleIdentifier: bundleIdentifier) else {
                evidence = .uncertain
                return
            }
            guard standard else { return }
            evidence = .present
            result.append(window)
            onWindow(window)
            if minimized == true {
                // A project may first be recognizable once minimized. If a
                // close check discovers it, watch for the restore or close
                // that will clear its entry just as a normal refresh would.
                let id = AXWindowResolver.prepareForRequest(window, deadline: deadline)
                    ? AXWindowResolver.windowID(for: window) : nil
                let added = minimizedWindows[pid, default: .init()].record(window, id: id)
                if beforeQuit, added, let observer = observers[pid] {
                    _ = watch(window: window, observer: observer, refcon: Unmanaged.passUnretained(self).toOpaque(),
                              deadline: deadline)
                }
            }
        }
        return (result, evidence)
    }

    private static func minimizedTagForRestore(_ id: CGWindowID) -> Bool? {
        // Older systems have no tag. There the exact AX match and the
        // window server showing that same window are both required.
        guard #available(macOS 26.0, *) else { return false }
        return SpaceWindowBridge.minimizedState(of: id)
    }

    /// A real, user-facing window — not a sheet, palette or system dialog, which
    /// never makes an app eligible or gets watched.
    private static func isStandardWindow(_ window: AXUIElement, minimized: Bool?, pid: pid_t, deadline: TimeInterval? = nil,
                                         bundleIdentifier: @autoclosure () -> String?) -> Bool? {
        func prepare() -> Bool {
            guard let deadline else { return true }
            return AXWindowResolver.prepareForRequest(window, deadline: deadline)
        }
        if minimized != true, prepare(), boolAttribute(window, "AXFullScreen") == true { return true }
        return AutoQuitSupport.isStandardWindow(
            minimized: minimized,
            role: prepare() ? role(of: window) : nil,
            subrole: prepare() ? role(of: window, attribute: kAXSubroleAttribute as String) : nil,
            ownerPID: ownerPID(of: window),
            appPID: pid,
            bundleIdentifier: bundleIdentifier())
    }

    private static func ownerPID(of window: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        AXUIElementGetPid(window, &pid)
        return pid > 0 ? pid : nil
    }

    private static func windowAttribute(_ appElement: AXUIElement, _ attribute: String,
                                        onFailure: () -> Void = {}) -> AXUIElement? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(appElement, attribute as CFString, &value)
        if status == .noValue || status == .attributeUnsupported || status == .notImplemented { return nil }
        guard status == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            onFailure()
            return nil
        }
        return (value as! AXUIElement)
    }

    private static func boolAttribute(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value else { return nil }
        guard CFGetTypeID(value) == CFBooleanGetTypeID() else {
            return value as? Bool
        }
        return CFBooleanGetValue((value as! CFBoolean))
    }

    /// Whether the window server still knows a window of this app that the user
    /// has. Apps that keep running with nothing to show are the whole point of
    /// the feature, and plenty of them do not destroy their window on close:
    /// they hide it, which leaves the app with no windows for Accessibility but
    /// a window record here. Those do not count. A window sitting on another
    /// Space does, and so does a minimized one. The check before a quit also
    /// counts whatever else the app shows on screen (`countsEverythingShown`);
    /// see `AutoQuitSupport.windowServerWindowRole`. The decision itself is
    /// `AutoQuitSupport.windowListHasUserWindow`.
    private func hasWindowServerUserWindow(pid: pid_t, countsEverythingShown: Bool = false,
                                           requireMinimizedTag: Bool = false) -> Bool? {
        guard let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return nil }
        return AutoQuitSupport.windowListHasUserWindow(
            info,
            pid: pid,
            countsEverythingShown: countsEverythingShown,
            processDrawsForApp: { Self.process($0, drawsFor: pid) },
            windowIsMinimized: { requireMinimizedTag ? SpaceWindowBridge.minimizedState(of: $0)
                                                      : SpaceWindowBridge.isMinimized($0) },
            visibleSpaces: { SpaceWindowBridge.topology()?.visibleSpaces },
            windowSpaces: { SpaceWindowBridge.resolvedSpaces(of: $0) })
    }

    /// Whether another process's window is this app's own interface drawn
    /// elsewhere. Since macOS 10.15 every Open and Save panel is drawn in a
    /// service the system starts for the app that asked, and AutoFill and
    /// Quick Look work the same way; the system records that app as
    /// responsible for the service. A regular app never counts, even one this
    /// app started: a simulator opened from its IDE or a program run from a
    /// terminal is an app of its own.
    private static func process(_ processID: pid_t, drawsFor appPID: pid_t) -> Bool {
        guard ResponsibleProcess.owner(of: processID) == appPID else { return false }
        return NSRunningApplication(processIdentifier: processID)?.activationPolicy != .regular
    }

    // MARK: - Close-request monitor

    private func startCloseRequestMonitor() {
        guard closeRequestTap == nil else { return }
        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let service = Unmanaged<AutoQuitService>.fromOpaque(userInfo).takeUnretainedValue()
                return service.handleCloseRequestEvent(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }

        closeRequestTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        closeRequestRunLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stopCloseRequestMonitor() {
        if let closeRequestTap {
            CGEvent.tapEnable(tap: closeRequestTap, enable: false)
        }
        if let closeRequestRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), closeRequestRunLoopSource, .commonModes)
        }
        if let closeRequestTap { CFMachPortInvalidate(closeRequestTap) }
        closeRequestTap = nil
        closeRequestRunLoopSource = nil
    }

    private func handleCloseRequestEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let closeRequestTap { CGEvent.tapEnable(tap: closeRequestTap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown {
            handleCloseRequestKeyDown(event: event)
            return Unmanaged.passUnretained(event)
        }

        // Accessibility gone (e.g. reset): the AX hit-test below would hang
        // inside the tap and freeze clicks, so let the click through untouched.
        // Cached for the every-click fast path; the live check runs right
        // before the AX hit-test, only for clicks that landed on an eligible
        // window's close-button area.
        guard Permissions.shared.accessibility else { return Unmanaged.passUnretained(event) }

        guard type == .leftMouseDown,
              event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty,
              let candidate = WindowServerTrafficLightHitTest.candidate(
                at: event.location,
                button: .close,
                pidIsEligible: { [weak self] pid in
                    guard let self else { return false }
                    if self.observers[pid] != nil { return true }
                    if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
                        self.retryingApps.remove(pid)
                        self.attach(app)
                        return self.observers[pid] != nil
                    }
                    return false
                }
              ),
              AXIsProcessTrusted(),
              let pid = closeButtonPID(at: event.location, candidate: candidate) else {
            return Unmanaged.passUnretained(event)
        }
        if let observer = observers[pid] {
            refreshWindows(pid: pid, observer: observer)
        }
        markCloseButtonRequest(pid: pid)
        return Unmanaged.passUnretained(event)
    }

    private func handleCloseRequestKeyDown(event: CGEvent) {
        let flags = event.flags
        guard flags.contains(.maskCommand), !flags.contains(.maskControl) else { return }
        // Match the character the key actually types under the current layout
        // (virtual key codes are positional: 13 types "z" on AZERTY). Fall back
        // to the QWERTY key code when no character is available.
        let isCloseShortcut: Bool
        if let character = Self.typedCharacter(of: event) {
            isCloseShortcut = character == "w"
        } else {
            isCloseShortcut = AutoQuitSupport.isCommandW(
                keyCode: event.getIntegerValueField(.keyboardEventKeycode),
                command: true, control: false)
        }
        guard isCloseShortcut,
              let app = NSWorkspace.shared.frontmostApplication,
              app.activationPolicy == .regular else { return }
        let pid = app.processIdentifier
        if observers[pid] == nil {
            retryingApps.remove(pid)
            attach(app)
        }
        guard let observer = observers[pid] else { return }
        // Cmd+W may close only a tab, so it is a weak signal: re-check windows
        // shortly (a genuinely closed last window fails the check and quits),
        // but never unlock the hidden-app quit path — otherwise closing a tab
        // and hiding the app would terminate an app whose window (with all its
        // tabs) still exists.
        refreshWindows(pid: pid, observer: observer)
        scheduleWindowChecks(pid: pid)
    }

    private static func typedCharacter(of event: CGEvent) -> String? {
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: characters.count,
                                       actualStringLength: &length,
                                       unicodeString: &characters)
        guard length > 0 else { return nil }
        return String(utf16CodeUnits: characters, count: length).lowercased()
    }

    private func markCloseButtonRequest(pid: pid_t) {
        recentCloseButtonRequests[pid] = Date()
        // The click landed on the close button of a real window of this app,
        // which is exactly the proof of "this app had a window" the quit path
        // asks for. Without it an app whose window we never heard about
        // through Accessibility could never be quit.
        hadWindows[pid] = true
        scheduleWindowChecks(pid: pid)
    }

    func recordProgrammaticCloseRequest(pid: pid_t) {
        guard running, observers[pid] != nil else { return }
        markCloseButtonRequest(pid: pid)
    }

    private func hasRecentCloseButtonRequest(pid: pid_t) -> Bool {
        guard let date = recentCloseButtonRequests[pid] else { return false }
        if Date().timeIntervalSince(date) <= closeRequestGrace {
            return true
        }
        recentCloseButtonRequests[pid] = nil
        return false
    }

    private func markMinimizedWindow(pid: pid_t, element: AXUIElement) {
        minimizedWindows[pid, default: .init()].record(element, id: AXWindowResolver.windowID(for: element))
    }

    private func clearMinimizedWindow(pid: pid_t, element: AXUIElement) {
        minimizedWindows[pid]?.remove(element)
        if minimizedWindows[pid]?.entries.isEmpty == true { minimizedWindows[pid] = nil }
    }

    private func closeButtonPID(at point: CGPoint, candidate: TrafficLightCandidate) -> pid_t? {
        guard candidate.pid != getpid(), observers[candidate.pid] != nil else { return nil }
        let element = elementAt(point: point)
        // When Accessibility cannot confirm the close button, only the click's
        // place can, and the area that sent it here also covers the minimize
        // button (issue #3249). An element Accessibility does name as another
        // window button settles it the other way.
        func unconfirmedClose() -> pid_t? {
            guard WindowServerSupport.contains(point, inCloseButtonOf: candidate.frame) else { return nil }
            if let element, Self.isOtherWindowButton(element) { return nil }
            return candidate.pid
        }
        guard let element, let window = Self.topLevelWindow(from: element) else { return unconfirmedClose() }

        var pid: pid_t = 0
        AXUIElementGetPid(window, &pid)
        if pid == 0 { return unconfirmedClose() }
        guard pid == candidate.pid else { return nil }

        guard Self.isStandardWindow(window, minimized: Self.boolAttribute(window, kAXMinimizedAttribute as String),
                                    pid: pid,
                                    bundleIdentifier: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier) == true,
              let closeButton = Self.windowAttribute(window, kAXCloseButtonAttribute as String),
              Self.boolAttribute(closeButton, kAXEnabledAttribute as String) != false,
              let buttonFrame = Self.frame(of: closeButton)
        else { return unconfirmedClose() }

        return buttonFrame.insetBy(dx: -4, dy: -4).contains(point) ? pid : nil
    }

    private static func isOtherWindowButton(_ element: AXUIElement) -> Bool {
        guard !isApplicationElement(element) else { return false }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &value) == .success
        else { return false }
        return AutoQuitSupport.isWindowButtonOtherThanClose(subrole: value as? String)
    }

    private func elementAt(point: CGPoint) -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        // No cap here: on the system-wide element a timeout is the default for
        // every question this process asks, whoever asks it (#938).
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element) == .success
        else { return nil }
        if let element { AXUIElementSetMessagingTimeout(element, 0.15) }
        return element
    }


    /// An application element answers a role query by switching a Chromium app's
    /// renderers into full accessibility mode for the rest of the process's life
    /// (issue #953), so it must never be asked for one. Its own pid names it:
    /// the element built from that pid is the same element, since Accessibility
    /// compares by value rather than by identity. Asking each element for its
    /// own pid also keeps this right where a parent chain crosses processes,
    /// which a sentinel built once from the starting element would miss.
    private static func isApplicationElement(_ element: AXUIElement) -> Bool {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        guard pid != 0 else { return false }
        return CFEqual(element, AXUIElementCreateApplication(pid))
    }

    private static func topLevelWindow(from element: AXUIElement) -> AXUIElement? {
        guard !isApplicationElement(element) else { return nil }
        if role(of: element) == (kAXWindowRole as String) { return element }
        if let window = windowAttribute(element, kAXWindowAttribute as String),
           role(of: window) == (kAXWindowRole as String) {
            return window
        }
        if let window = windowAttribute(element, kAXTopLevelUIElementAttribute as String),
           role(of: window) == (kAXWindowRole as String) {
            return window
        }

        // The chain above a window is the application element itself, so an
        // element that never yields a window — a menu bar item, a detached
        // palette — walks onto it. Asking that element for a role is what puts
        // a Chromium app's renderers into full accessibility mode for the rest
        // of the process's life (issue #953), so stop there instead: the walk
        // already ends with no window in that case.
        var current = element
        for _ in 0..<8 {
            guard let parent = windowAttribute(current, kAXParentAttribute as String) else { return nil }
            if isApplicationElement(parent) { return nil }
            if role(of: parent) == (kAXWindowRole as String) { return parent }
            current = parent
        }
        return nil
    }

    private static func frame(of element: AXUIElement) -> AutoQuitAXFrame? {
        guard let origin = pointAttribute(element, kAXPositionAttribute as String),
              let size = sizeAttribute(element, kAXSizeAttribute as String),
              size.width > 0,
              size.height > 0 else { return nil }
        return AutoQuitAXFrame(origin: origin, size: size)
    }

    private static func pointAttribute(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cgPoint else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(axValue, .cgPoint, &point) else { return nil }
        return point
    }

    private static func sizeAttribute(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cgSize else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(axValue, .cgSize, &size) else { return nil }
        return size
    }

    private static func role(of element: AXUIElement, attribute: String = kAXRoleAttribute as String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }

    // MARK: - Exceptions

    func reloadExceptions() {
        let raw = UserDefaults.standard.stringArray(forKey: DefaultsKey.autoQuitExceptions) ?? []
        let sanitized = Defaults.sanitizedAutoQuitExceptions(raw)
        if raw != sanitized {
            UserDefaults.standard.set(sanitized, forKey: DefaultsKey.autoQuitExceptions)
        }
        exceptions = sanitized
    }

    func addException(_ bundleID: String) {
        let bundleID = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleID.isEmpty, !exceptions.contains(bundleID) else { return }
        var list = Defaults.sanitizedAutoQuitExceptions(exceptions)
        list.append(bundleID)
        UserDefaults.standard.set(list, forKey: DefaultsKey.autoQuitExceptions)
        reloadExceptions()
    }

    func removeException(_ bundleID: String) {
        guard !isMandatoryException(bundleID) else { return }
        let list = Defaults.sanitizedAutoQuitExceptions(exceptions.filter { $0 != bundleID })
        UserDefaults.standard.set(list, forKey: DefaultsKey.autoQuitExceptions)
        reloadExceptions()
    }

    func isMandatoryException(_ bundleID: String) -> Bool {
        Defaults.mandatoryAutoQuitExceptionBundleIDs.contains(bundleID)
    }

    // MARK: - Explicit menu bar app choices

    private func reloadDockApps() {
        let raw = UserDefaults.standard.stringArray(forKey: DefaultsKey.autoQuitDockApps) ?? []
        let sanitized = Defaults.sanitizedAutoQuitDockApps(raw)
        if raw != sanitized {
            UserDefaults.standard.set(sanitized, forKey: DefaultsKey.autoQuitDockApps)
        }
        dockApps = sanitized
    }

    func addDockApp(_ bundleID: String) {
        let list = Defaults.sanitizedAutoQuitDockApps(dockApps + [bundleID])
        guard list != dockApps else { return }
        UserDefaults.standard.set(list, forKey: DefaultsKey.autoQuitDockApps)
        reloadDockApps()
    }

    func removeDockApp(_ bundleID: String) {
        let list = Defaults.sanitizedAutoQuitDockApps(dockApps.filter { $0 != bundleID })
        UserDefaults.standard.set(list, forKey: DefaultsKey.autoQuitDockApps)
        reloadDockApps()
    }
}

/// C trampoline for AXObserver — no captures, so it bridges to a C function
/// pointer; the service is recovered from the refcon.
private func autoQuitAXCallback(_ observer: AXObserver,
                                _ element: AXUIElement,
                                _ notification: CFString,
                                _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let service = Unmanaged<AutoQuitService>.fromOpaque(refcon).takeUnretainedValue()
    service.handleAX(observer: observer, element: element, notification: notification as String)
}

private struct AutoQuitAXFrame {
    var origin: CGPoint
    var size: CGSize

    var minX: CGFloat { origin.x }
    var minY: CGFloat { origin.y }
    var maxX: CGFloat { origin.x + size.width }
    var maxY: CGFloat { origin.y + size.height }

    func contains(_ point: CGPoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    func insetBy(dx: CGFloat, dy: CGFloat) -> AutoQuitAXFrame {
        AutoQuitAXFrame(origin: CGPoint(x: origin.x + dx, y: origin.y + dy),
                        size: CGSize(width: size.width - dx * 2, height: size.height - dy * 2))
    }
}
