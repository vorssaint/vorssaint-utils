// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import CoreGraphics

/// One session's window list. Capture IDs before asking Accessibility, then
/// fetch their metadata beside the AX batch. Both answers can be read again.
final class WindowServerWindowList {
    private let lock = NSLock()
    private var windowInfo: [[String: Any]] = []
    private let identifiersCaptured = DispatchGroup()
    private let captured = DispatchGroup()
    /// Focus-history revision sampled before this capture's window-server query.
    /// Nil when the caller did not pair one; the walk then reads its own.
    let historyRevision: UUID?

    // Two in-flight calls allow a fresh session past one cancelled system
    // call. Queued cancelled sessions do no work; threads cannot grow unbounded.
    private static let captureQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.vorssaint.switcher.window-server-metadata"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 2
        return queue
    }()

    private init(historyRevision: UUID?) {
        self.historyRevision = historyRevision
        identifiersCaptured.enter()
        captured.enter()
    }

    static func begin(isCancelled: @escaping () -> Bool = { false },
                      historyRevision: UUID? = nil) -> WindowServerWindowList {
        let list = WindowServerWindowList(historyRevision: historyRevision)
        captureQueue.addOperation {
            defer { list.captured.leave() }
            guard !isCancelled() else {
                list.identifiersCaptured.leave()
                return
            }
            let identifiers = SpaceWindowBridge.windowIDList()
            let info: [[String: Any]]
            if let identifiers {
                // No AX list can precede the set of CG candidates it verifies.
                list.identifiersCaptured.leave()
                guard !isCancelled() else { return }
                info = CGWindowListCreateDescriptionFromArray(identifiers) as? [[String: Any]] ?? []
            } else {
                // Older systems keep the original CG-before-AX ordering.
                info = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
                list.identifiersCaptured.leave()
            }
            list.lock.withLock { list.windowInfo = info }
        }
        return list
    }

    func waitForWindowIDs(isCancelled: () -> Bool) -> Bool {
        wait(for: identifiersCaptured, isCancelled: isCancelled)
    }

    func take(isCancelled: () -> Bool = { false }) -> [[String: Any]]? {
        guard wait(for: captured, isCancelled: isCancelled) else { return nil }
        return lock.withLock { windowInfo }
    }

    private func wait(for group: DispatchGroup, isCancelled: () -> Bool) -> Bool {
        while !isCancelled() {
            if group.wait(timeout: .now() + .milliseconds(10)) == .success {
                return !isCancelled()
            }
        }
        return false
    }
}

/// Builds the list of switchable windows from the window server and
/// Accessibility.
///
/// `CGWindowListCopyWindowInfo` is queried with `.optionAll` so windows that
/// are minimized or parked on other Spaces are included when WindowServer
/// exposes them. Fullscreen windows on other Spaces can be missing from that
/// list, so Accessibility supplies a second pass for real app windows by id.
/// The result is then ordered by how recently each window was used (see
/// `WindowUseTracker`), so the switcher matches the system ⌘Tab toggle.
/// Window titles require Screen Recording on modern macOS; Vorssaint's own
/// titled windows use NSWindow metadata so Settings remains reachable even
/// though the app is a menu-bar accessory.
enum WindowEnumerator {
    struct DisplayScope: Sendable {
        let bounds: [CGRect]
        let targetIndex: Int
    }

    struct WindowList {
        var items: [SwitcherItem]
        /// Unfiltered source context keeps activation and panel placement tied
        /// to the foreground window even when it belongs to another display.
        let sourceItems: [SwitcherItem]
        var activationSnapshot: SwitcherWindowServerSnapshot? = nil
        var capturedVisibleSpaces: Set<UInt64>? = nil
        var bundleIdentifiers: [pid_t: String] = [:]
        var nativeFullscreenWindowIDs: Set<CGWindowID> = []
        var observedWindowIDs: Set<CGWindowID> = []
        var rejectedWindowIDs: Set<CGWindowID> = []
        var focusedWindowIDsByOwner: [pid_t: CGWindowID] = [:]
        var accessibilityElements: [CGWindowID: AXUIElement] = [:]
    }

    struct AppSnapshot: Sendable {
        let pid: pid_t
        let bundleIdentifier: String?
        let localizedName: String?
        let activationPolicy: NSApplication.ActivationPolicy
        let isHidden: Bool
        let bundlePath: String?
        let executablePath: String?

        var isRegular: Bool { activationPolicy == .regular }
    }

    struct Snapshot: Sendable {
        let accessibilityGranted: Bool
        var runningApps: [AppSnapshot]
        let ownWindowTitles: [CGWindowID: String]
        let screenFrames: [CGRect]
        let displayIDsByUUID: [String: CGDirectDisplayID]
    }

    /// Window surfaces larger than this are considered real, switchable windows.
    private static let minimumSize = CGSize(width: 80, height: 60)
    /// Hard cap to keep the switcher readable and captures cheap. Sized to the
    /// thumbnail cache in `WindowPreviewProvider`, which already budgets for
    /// this many previews. `visibleSelectionIndices` spends the budget so every
    /// app keeps an entry before any app gets a second one.
    private static let maximumCount = 48
    /// AX calls normally return in a few milliseconds. A process that cannot
    /// answer within this ceiling must not hold the switcher behind it.
    private static let messagingTimeout: Float = 0.1
    /// Aggregate worker cap across every concurrent Dock, preview, Command Bar,
    /// and Switcher Accessibility batch.
    private static let maximumConcurrentQueries = 24
    private static let accessibilityQueryQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInteractive
        queue.maxConcurrentOperationCount = maximumConcurrentQueries
        return queue
    }()
    /// Ceiling on the whole batch. The Switcher waits on its serial session
    /// queue, which must stay bounded for later shortcuts. The five synchronous
    /// `listWindows(for:)` Dock and switcher callers still run on main, so this
    /// bound also prevents their walks from stalling main and the event taps
    /// (issues #971 and #189).
    private static let accessibilityBatchBudget: TimeInterval = 5.0

    /// The apps one walk works with, after window-server owners have been
    /// merged into the running-apps snapshot. Accessibility is asked once,
    /// for this set, and a source prefetch never adds a process to it.
    private struct WalkApps {
        let runningApps: [AppSnapshot]
        let regularApps: [pid_t: String]
        let compatibilityLayerPids: Set<pid_t>
        let bundleIdentifiers: [pid_t: String]
        let embeddedHostPIDs: [pid_t: pid_t]
        let prohibitedHelperPIDs: Set<pid_t>
        let accessibilityPIDs: Set<pid_t>
    }

    private static func regularBundlePaths(in apps: [AppSnapshot]) -> [pid_t: String] {
        var paths: [pid_t: String] = [:]
        for app in apps where app.isRegular && app.pid > 0 {
            if let path = app.bundlePath { paths[app.pid] = path }
        }
        return paths
    }

    /// The first window of an embedded process has no remembered item identifying its host yet.
    static func appPID(forWindowOwner owner: pid_t, runningApps: [AppSnapshot]) -> pid_t? {
        let known = runningApps.first { $0.pid == owner }
        let live = known == nil ? NSRunningApplication(processIdentifier: owner) : nil
        guard live?.isTerminated != true else { return nil }
        if known?.isRegular == true || live?.activationPolicy == .regular { return owner }
        guard let path = known?.bundlePath ?? live?.bundleURL?.path else { return nil }
        return SwitcherSupport.embeddedHostPID(helperBundlePath: path,
                                              regularBundlePaths: regularBundlePaths(in: runningApps))
    }

    /// The apps of one walk, and the ones it asks through Accessibility.
    ///
    /// The regular process owns the app identity, but an embedded accessory
    /// process can own its real windows. Keep all WindowServer mappings even
    /// when a helper's activation policy rules out an Accessibility query.
    private static func walkApps(runningApps: [AppSnapshot],
                                 ownPID: pid_t,
                                 filterPID: pid_t?) -> WalkApps {
        var regularApps: [pid_t: String] = [:]
        for app in runningApps where app.isRegular {
            regularApps[app.pid] = app.localizedName ?? ""
        }
        regularApps[pid_t(ownPID)] = AppInfo.name
        // Programs hosted by a compatibility layer (bottles) run in bare
        // loader processes: no bundle, sometimes not even a regular
        // activation policy, and Accessibility describes their windows with no
        // standard subrole. Track those pids so the guards below treat their
        // real windows as switchable instead of hiding the app (issue #274).
        var compatibilityLayerPids: Set<pid_t> = []
        for app in runningApps where SwitcherSupport.isCompatibilityLayerApp(
            bundleIdentifier: app.bundleIdentifier,
            executablePath: app.executablePath,
            localizedName: app.localizedName) {
            compatibilityLayerPids.insert(app.pid)
            if regularApps[app.pid] == nil {
                regularApps[app.pid] = app.localizedName ?? ""
            }
        }
        let hostPaths = regularBundlePaths(in: runningApps)
        let embeddedHostPairs: [(pid_t, pid_t)] = runningApps.compactMap { app in
            guard !app.isRegular,
                  let helperPath = app.bundlePath,
                  let hostPID = SwitcherSupport.embeddedHostPID(helperBundlePath: helperPath,
                                                               regularBundlePaths: hostPaths)
            else { return nil }
            return (app.pid, hostPID)
        }
        let embeddedHostPIDs = SwitcherSupport.firstValuesByPID(embeddedHostPairs)
        // Only skip a confirmed helper. A repeated PID can have conflicting
        // policies, and compatibility-layer owners count as apps (issue #274).
        var seenHelpers = Set<pid_t>()
        var prohibitedHelperPIDs = Set<pid_t>()
        for app in runningApps where embeddedHostPIDs[app.pid] != nil && regularApps[app.pid] == nil {
            if !seenHelpers.insert(app.pid).inserted {
                prohibitedHelperPIDs.remove(app.pid)
            } else if app.activationPolicy == .prohibited {
                prohibitedHelperPIDs.insert(app.pid)
            }
        }
        let bundleIdentifiers = SwitcherSupport.firstValuesByPID(runningApps.compactMap { app in
            app.bundleIdentifier.map { (app.pid, $0) }
        })
        return WalkApps(runningApps: runningApps,
                        regularApps: regularApps,
                        compatibilityLayerPids: compatibilityLayerPids,
                        bundleIdentifiers: bundleIdentifiers,
                        embeddedHostPIDs: embeddedHostPIDs,
                        prohibitedHelperPIDs: prohibitedHelperPIDs,
                        accessibilityPIDs: SwitcherSupport.accessibilityPIDs(
                            regularAppPIDs: Set(regularApps.keys),
                            embeddedHostPIDs: embeddedHostPIDs,
                            ownPID: pid_t(ownPID),
                            filterPID: filterPID).subtracting(prohibitedHelperPIDs))
    }

    /// Starts the window server's own window list on a queue of its own.
    ///
    /// The list is the longest wait of a session, and the Accessibility batch
    /// does not need it, so a session starts the capture before it takes the
    /// AppKit snapshot and the walk takes the capture when it arrives.
    static func beginWindowServerCapture(isCancelled: @escaping () -> Bool) -> WindowServerWindowList {
        // Sample before the query is queued. A window focused while the query
        // runs then changes this revision, and reconcile keeps that focus.
        let historyRevision = WindowUseTracker.shared.historyRevision
        return WindowServerWindowList.begin(isCancelled: isCancelled,
                                            historyRevision: historyRevision)
    }

    /// Queues the source app's Accessibility window list on the shared worker
    /// cap. The worker waits for this capture's window ids before the read, so
    /// the caller does not block and the list cannot precede the CG candidates
    /// it will be checked against. Nil when this source would not have been
    /// asked: no permission, not a regular app, this process, or a walk that
    /// is already gone.
    static func beginSourcePrefetch(for pid: pid_t,
                                    isRegular: Bool,
                                    accessibilityGranted: Bool,
                                    windowServerCapture: WindowServerWindowList,
                                    isCancelled: @escaping () -> Bool) -> WindowEnumeratorAccessibilityPrefetch<AXUIElement>? {
        guard accessibilityGranted,
              isRegular,
              pid > 0,
              pid != ProcessInfo.processInfo.processIdentifier,
              !isCancelled() else { return nil }
        return WindowEnumeratorAccessibilityPrefetch.start(
            for: pid,
            timeout: messagingTimeout,
            queue: accessibilityQueryQueue,
            isCancelled: isCancelled,
            beforeRead: { windowServerCapture.waitForWindowIDs(isCancelled: isCancelled) })
    }

    static func runningApplications() -> [AppSnapshot] {
        NSWorkspace.shared.runningApplications.compactMap { app -> AppSnapshot? in
            guard !app.isTerminated else { return nil }
            return AppSnapshot(pid: app.processIdentifier,
                               bundleIdentifier: app.bundleIdentifier,
                               localizedName: app.localizedName,
                               activationPolicy: app.activationPolicy,
                               isHidden: app.isHidden,
                               bundlePath: app.bundleURL?.path,
                               executablePath: app.executableURL?.path)
        }
    }

    static func ownWindowID(for window: NSWindow) -> CGWindowID? {
        guard window.styleMask.contains(.titled), window.canBecomeKey,
              window.isVisible || window.isMiniaturized else { return nil }
        let number = window.windowNumber
        return number > 0 ? CGWindowID(exactly: number) : nil
    }

    /// Copies all AppKit-owned enumeration inputs into values that can safely
    /// cross to the serial enumeration queue.
    static func snapshot(includingRunningApps: Bool = true) -> Snapshot {
        dispatchPrecondition(condition: .onQueue(.main))
        var ownWindowTitles: [CGWindowID: String] = [:]
        for window in NSApp.windows {
            guard let windowID = ownWindowID(for: window), ownWindowTitles[windowID] == nil else { continue }
            ownWindowTitles[windowID] = window.title.isEmpty ? AppInfo.name : window.title
        }
        return Snapshot(accessibilityGranted: Permissions.shared.accessibility,
                        runningApps: includingRunningApps ? runningApplications() : [],
                        ownWindowTitles: ownWindowTitles,
                        screenFrames: NSScreen.screens.map(\.frame),
                        displayIDsByUUID: SpaceWindowBridge.displayIDsByUUID())
    }

    /// `scopedToFrontmostPID` is set for a session that shows only the front
    /// app's windows; the cap then spends its slots on that app alone.
    ///
    /// `sourcePID` names the session source. `sourcePrefetch` is that app's
    /// window list when the caller already queued it; otherwise a qualifying
    /// source is read after the window-server metadata, on the same worker
    /// cap. The read never adds an app to the candidate set.
    ///
    /// `windowServerCapture` is a window server list the caller already
    /// started. The source read may overlap its metadata fetch. A walk without
    /// one starts its own.
    static func enumerateSwitcherWindows(groupByApp: Bool,
                                         preservingGroupedWindows: Bool,
                                         snapshot: Snapshot,
                                         windowsOnly: Bool = false,
                                         displayScope: DisplayScope? = nil,
                                         scopedToFrontmostPID: pid_t? = nil,
                                         sourcePID: pid_t? = nil,
                                         sourcePrefetch: WindowEnumeratorAccessibilityPrefetch<AXUIElement>? = nil,
                                         windowServerCapture: WindowServerWindowList? = nil,
                                         resolveSource: (([SwitcherItem]) -> SwitcherItem?)? = nil,
                                         isCancelled: @escaping () -> Bool = { false }) -> WindowList {
        let appRules = SwitcherAppRule.rules(
            storedValue: UserDefaults.standard.dictionary(forKey: DefaultsKey.switcherAppRules))
        let result = listWindows(
            appRules: appRules,
            groupByApp: groupByApp,
            preservingGroupedWindows: preservingGroupedWindows,
            marksHiddenSpaces: true,
            includesFullscreenAcrossSpaces: true,
            currentSpaceFirst: UserDefaults.standard.bool(forKey: DefaultsKey.switcherCurrentSpaceFirst),
            snapshot: snapshot,
            windowsOnly: windowsOnly,
            displayScope: displayScope,
            scopedToFrontmostPID: scopedToFrontmostPID,
            sourcePID: sourcePID,
            sourcePrefetch: sourcePrefetch,
            windowServerCapture: windowServerCapture,
            resolveSource: resolveSource,
            isCancelled: isCancelled
        )
        return result
    }

    static func rememberSwitcherWindows(
        snapshot: Snapshot,
        filterPID: pid_t? = nil,
        forFrontAppSession: Bool = false,
        isCancelled: @escaping () -> Bool
    ) -> WindowList {
        listWindows(filterPID: filterPID,
                    maximumCount: .max,
                    windowlessApps: .all,
                    appRules: [:],
                    groupByApp: false,
                    minimizedPlacement: .normal,
                    treatHiddenAppsLikeMinimized: false,
                    showFullscreenWindows: true,
                    preservingGroupedWindows: false,
                    currentSpaceOnly: false,
                    includesFullscreenAcrossSpaces: true,
                    marksHiddenSpaces: true,
                    snapshot: snapshot,
                    remembersWindows: true,
                    forFrontAppSession: forFrontAppSession,
                    isCancelled: isCancelled)
    }

    /// A front-app shortcut reads its own candidates and z-order. Background discovery can
    /// still be catching up with windows the user just opened.
    static func readFrontAppSelection(
        snapshot: Snapshot, frontmostPID: pid_t, displayScope: DisplayScope?, knownWindowIDs: Set<CGWindowID>,
        isRetry: Bool = false, confirmsFocusBehindFront: (CGWindowID, CGWindowID) -> Bool = { _, _ in false },
        isCancelled: @escaping () -> Bool
    ) -> (list: WindowList, focusedWindowID: CGWindowID?, focusStillCurrent: () -> Bool) {
        let empty = (WindowList(items: [], sourceItems: []), nil as CGWindowID?, { false })
        guard !isCancelled() else { return empty }
        let appPID = Self.appPID(forWindowOwner: frontmostPID, runningApps: snapshot.runningApps) ?? frontmostPID
        let tracker = WindowUseTracker.shared
        let observed = tracker.frontAppFocus(for: frontmostPID, appPID: appPID)
        let captured = rememberSwitcherWindows(snapshot: snapshot, filterPID: appPID, forFrontAppSession: true,
                                               isCancelled: isCancelled)
        guard !isCancelled() else { return empty }
        let windows = captured.items.filter { $0.pid == appPID && $0.windowID != nil }
        let capturedIDs = Set(windows.compactMap(\.windowID))
        let rejectedIDs = captured.rejectedWindowIDs.subtracting(capturedIDs)
        func nonRejectedID(_ id: CGWindowID?) -> CGWindowID? {
            id.flatMap { rejectedIDs.contains($0) ? nil : $0 }
        }
        let visible = windows.filter { $0.isOnScreen && !$0.isMinimized }
        let visibleIDs = Set(visible.compactMap(\.windowID))
        let stack = frontAppWindowStack(appPID: appPID, snapshot: snapshot, captured: captured)
        let top = stack.first
        // The candidate capture can predate the new window while AX still names its predecessor.
        if let top, !visibleIDs.contains(top) { return empty }
        let axFocus = snapshot.accessibilityGranted ? WindowActivator.focusedWindowID(for: frontmostPID) : nil
        let ax = nonRejectedID(axFocus)
        let inspectorFocused = axFocus != nil && ax == nil
        let hint = nonRejectedID(observed.windowID)
        let observedDocument = nonRejectedID(observed.latest?.windowID)
        // On an immediate repeat, AX and z-order can be at different stages of our own switch.
        let laggingSwitch = observed.recentSwitch.flatMap { last in
            let reports = [ax, top].compactMap { $0 }
            let matches = visibleIDs.contains(last.windowID) && visibleIDs.contains(last.previousWindowID)
                && reports.contains(last.previousWindowID)
                && reports.allSatisfy { $0 == last.windowID || $0 == last.previousWindowID }
            return matches ? last : nil
        }
        if laggingSwitch == nil, let top, let ax, ax != top {
            // A hover can focus a document without raising it. Both readings must agree
            // before using that order; a newly appearing window may still be taking focus.
            guard visibleIDs.contains(ax), knownWindowIDs.contains(ax), knownWindowIDs.contains(top),
                  hint == nil || hint == ax, confirmsFocusBehindFront(ax, top) else { return empty }
        }
        // Even matching old history and z-order can describe an inventory that missed a new AX window.
        if let reported = ax ?? observedDocument, !capturedIDs.contains(reported) { return empty }
        if let hint, !visibleIDs.contains(hint), stack.contains(hint) { return empty }
        // A window can be ordered to the front without taking keyboard focus.
        if laggingSwitch == nil, axFocus == nil, let hint, visibleIDs.contains(hint), let top, top != hint {
            return empty
        }
        // An inspector can hold keyboard focus above the document the user is looking at.
        let reportedSource = laggingSwitch?.windowID ?? ax ?? top ?? (inspectorFocused ? visible.first?.windowID : hint)
        let source = reportedSource.flatMap { id in visible.first { $0.windowID == id } }
        // A background scan can prune the latest observation before this shortcut starts.
        // Wait for that source to be accounted for instead of trusting an older visible window.
        if observed.windowID == nil, let last = observedDocument, last != reportedSource,
           !((inspectorFocused || visible.isEmpty) && capturedIDs.contains(last)) { return empty }
        guard !isCancelled(), source != nil || visible.isEmpty else { return empty }
        let sourceID = source?.windowID
        var list = SwitcherWindowSelection.select(remembered: captured, scope: .frontmostApp, frontmostPID: appPID,
                                                  focusedWindowID: sourceID, displayScope: displayScope)
        if source == nil || !list.sourceItems.contains(where: { $0.windowID == sourceID }) {
            // A parked or minimized window can remain a destination without becoming an invented source.
            list = WindowList(items: list.items, sourceItems: source.map { [$0] + list.sourceItems } ?? [],
                              activationSnapshot: captured.activationSnapshot)
        }
        let previousCandidates: Set<CGWindowID>
        let predecessor: CGWindowID?
        if let source, let sourceID, !list.items.isEmpty {
            let onDisplay = displayScope.map {
                SwitcherSupport.itemsOnDisplay(list.sourceItems, displayBounds: $0.bounds, targetIndex: $0.targetIndex)
            } ?? list.sourceItems
            let destinations = onDisplay.filter { $0.windowID != nil && $0.windowID != sourceID }
            let defaults = UserDefaults.standard
            let defersMinimized = defaults.string(forKey: DefaultsKey.switcherMinimizedPlacement)
                == WindowSwitchMinimizedPlacement.end.rawValue
            let hiddenAsMinimized = defaults.bool(forKey: DefaultsKey.switcherTreatHiddenAppsLikeMinimized)
            let primary = defersMinimized ? destinations.filter {
                !$0.isMinimizedForPlacement(treatHiddenAppsLikeMinimized: hiddenAsMinimized)
            } : []
            let eligible = primary.isEmpty ? destinations : primary
            previousCandidates = Set(eligible.compactMap(\.windowID))
            predecessor = observed.latest.flatMap { last in
                last.windowID == sourceID || (inspectorFocused && last.windowID == axFocus)
                    ? nonRejectedID(last.previousWindowID) : nil
            }
            // A missing predecessor may appear on the second read. A listed but ineligible one is already ruled out.
            var previousID = predecessor.flatMap { id in
                previousCandidates.contains(id) || !capturedIDs.contains(id) ? id : nil
            } ?? observed.observedWindows.first(where: previousCandidates.contains)
            if previousID == nil, top == sourceID,
               let next = stack.dropFirst().first(where: { !visibleIDs.contains($0) || previousCandidates.contains($0) }) {
                previousID = next
                if knownWindowIDs.contains(sourceID), !knownWindowIDs.contains(next) {
                    // A new background window need not displace the already known previous window.
                    previousID = tracker.windows.first {
                        knownWindowIDs.contains($0) && previousCandidates.contains($0)
                    } ?? next
                }
            }
            if let previousID, let previous = eligible.first(where: { $0.windowID == previousID }) {
                // The ordinary MRU cap may have omitted this previously unknown window.
                if !list.items.contains(where: { $0.id == previous.id }) {
                    list.items.removeLast()
                    list.items.append(previous)
                }
                if defaults.bool(forKey: DefaultsKey.switcherCurrentSpaceFirst), previous.isOnHiddenSpace {
                    // With the current desktop first, a previous window elsewhere
                    // leads the other desktops' windows, never those here.
                    var items = list.items.filter { $0.id != previous.id }
                    let elsewhere = items.firstIndex { $0.id != source.id && ($0.isOnHiddenSpace
                        || (!primary.isEmpty && $0.isMinimizedForPlacement(treatHiddenAppsLikeMinimized: hiddenAsMinimized))) }
                    items.insert(previous, at: elsewhere ?? items.endIndex)
                    list.items = items
                } else {
                    list.items = SwitcherSupport.orderedForSession(list.items, currentID: previous.id)
                }
                list.items = SwitcherSupport.orderedForSession(list.items, currentID: source.id)
            } else if previousID != nil {
                // With the source confirmed, keep the ordinary session order among surviving destinations.
                guard isRetry, !eligible.isEmpty else { return empty }
            }
        } else {
            previousCandidates = []
            predecessor = nil
        }
        let expectedPrevious = list.items.first { $0.windowID != sourceID }?.windowID
        list.capturedVisibleSpaces = captured.capturedVisibleSpaces
        let focusStillCurrent = {
            // A different app taking focus clears this app's hint (#4393).
            let latest = tracker.frontAppFocus(for: frontmostPID, appPID: appPID)
            guard let change = latest.latest, change.confirmation != observed.latest?.confirmation else { return true }
            let focus = nonRejectedID(change.windowID)
            if let focus, focus != sourceID { return false }
            if let previous = nonRejectedID(change.previousWindowID) {
                if !capturedIDs.contains(previous) {
                    return isRetry && previous == predecessor && change.windowID == observed.latest?.windowID
                }
                if focus == nil {
                    // A different document can take focus before the inspector.
                    guard previous == sourceID else { return false }
                } else if previousCandidates.contains(previous) { return previous == expectedPrevious }
            }
            let latestPrevious = latest.observedWindows.first(where: previousCandidates.contains)
            return latestPrevious == nil || latestPrevious == expectedPrevious
        }
        return (list, sourceID, focusStillCurrent)
    }

    /// Keep the real app's on-screen stack, including a plausible new surface absent from the
    /// candidate capture. A foreign owner's window or an overlay cannot invalidate this request.
    private static func frontAppWindowStack(appPID: pid_t, snapshot: Snapshot, captured: WindowList) -> [CGWindowID] {
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let appItems = captured.items.filter { $0.pid == appPID }
        let candidateIDs = Set(appItems.compactMap(\.windowID))
        var owners = [appPID: true]
        for item in appItems { owners[item.windowOwnerPID] = true }
        return rows.compactMap { row in
            guard (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  (row[kCGWindowAlpha as String] as? NSNumber)?.doubleValue != 0,
                  let owner = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let id = (row[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { return nil }
            let isCandidate = candidateIDs.contains(id)
            // AX can omit a new CG window while still describing its siblings.
            if !isCandidate, captured.rejectedWindowIDs.contains(id) { return nil }
            if owners[owner] == nil {
                owners[owner] = Self.appPID(forWindowOwner: owner, runningApps: snapshot.runningApps) == appPID
            }
            guard owners[owner] == true else { return nil }
            if isCandidate { return id }
            guard let bounds = row[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary), frameIsSwitchable(frame),
                  !SpaceWindowBridge.isExcludedFromWindowCycle(id) else { return nil }
            return id
        }
    }

    /// The Command Bar shares the window walk, not the Switcher's visibility
    /// preferences. An app hidden from ⌘Tab must remain searchable there.
    static func listWindowsForCommandBar(snapshot: Snapshot) -> [SwitcherItem] {
        listWindows(appRules: [:], groupByApp: false,
                    preservingGroupedWindows: false, marksHiddenSpaces: false,
                    snapshot: snapshot).items
    }

    private static func listWindows(appRules: [String: SwitcherAppRule],
                                    groupByApp: Bool,
                                    preservingGroupedWindows: Bool,
                                    marksHiddenSpaces: Bool,
                                    includesFullscreenAcrossSpaces: Bool = false,
                                    currentSpaceFirst: Bool = false,
                                    snapshot: Snapshot,
                                    windowsOnly: Bool = false,
                                    displayScope: DisplayScope? = nil,
                                    scopedToFrontmostPID: pid_t? = nil,
                                    sourcePID: pid_t? = nil,
                                    sourcePrefetch: WindowEnumeratorAccessibilityPrefetch<AXUIElement>? = nil,
                                    windowServerCapture: WindowServerWindowList? = nil,
                                    resolveSource: (([SwitcherItem]) -> SwitcherItem?)? = nil,
                                    isCancelled: @escaping () -> Bool = { false }) -> WindowList {
        let windowlessApps = SwitcherWindowlessApps.mode(
            storedValue: UserDefaults.standard.string(forKey: DefaultsKey.switcherWindowlessApps),
            takeOverSystemShortcuts: UserDefaults.standard.bool(
                forKey: DefaultsKey.switcherTakeOverSystemShortcuts))
        let currentSpaceOnly = UserDefaults.standard.bool(forKey: DefaultsKey.switcherCurrentSpaceOnly)
        let minimizedPlacement = WindowSwitchMinimizedPlacement(
            rawValue: UserDefaults.standard.string(forKey: DefaultsKey.switcherMinimizedPlacement) ?? ""
        ) ?? .normal
        let treatHiddenAppsLikeMinimized = UserDefaults.standard.bool(
            forKey: DefaultsKey.switcherTreatHiddenAppsLikeMinimized)
        let showFullscreenWindows = UserDefaults.standard.object(forKey: DefaultsKey.switcherShowFullscreenWindows) as? Bool ?? true
        let result = listWindows(filterPID: nil,
                                 maximumCount: maximumCount,
                                 windowlessApps: windowlessApps,
                                 appRules: appRules,
                                 groupByApp: groupByApp,
                                 minimizedPlacement: minimizedPlacement,
                                 treatHiddenAppsLikeMinimized: treatHiddenAppsLikeMinimized,
                                 showFullscreenWindows: showFullscreenWindows,
                                 preservingGroupedWindows: preservingGroupedWindows,
                                 currentSpaceOnly: currentSpaceOnly,
                                 currentSpaceFirst: currentSpaceFirst,
                                 includesFullscreenAcrossSpaces: includesFullscreenAcrossSpaces && showFullscreenWindows,
                                 marksHiddenSpaces: marksHiddenSpaces,
                                 snapshot: snapshot,
                                 windowsOnly: windowsOnly,
                                 scopedToFrontmostPID: scopedToFrontmostPID,
                                 displayScope: displayScope,
                                 sourcePID: sourcePID,
                                 sourcePrefetch: sourcePrefetch,
                                 windowServerCapture: windowServerCapture,
                                 resolveSource: resolveSource,
                                 isCancelled: isCancelled)
        return result
    }

    /// Dock Preview has its own scope; Dock click actions keep the default
    /// all-desktop list and never inherit either preview or switcher settings.
    static func listWindowsForDockPreview(for pid: pid_t, maximumCount: Int = 12) -> [SwitcherItem] {
        listWindows(for: pid, maximumCount: maximumCount,
                    currentSpaceOnly: UserDefaults.standard.bool(forKey: DefaultsKey.dockPreviewCurrentSpaceOnly),
                    marksHiddenSpaces: true)
    }

    /// A desktop can change after enumeration, including between pinned refreshes.
    static func dockPreviewMayActivate(_ item: SwitcherItem) -> Bool {
        guard UserDefaults.standard.bool(forKey: DefaultsKey.dockPreviewCurrentSpaceOnly),
              let windowID = item.windowID else { return true }
        return !SpaceWindowBridge.isParkedOnHiddenSpace(windowID)
    }

    static func listWindows(for pid: pid_t, maximumCount: Int = 12,
                            currentSpaceOnly: Bool = false,
                            marksHiddenSpaces: Bool = false) -> [SwitcherItem] {
        listWindows(for: pid, maximumCount: maximumCount,
                    currentSpaceOnly: currentSpaceOnly,
                    marksHiddenSpaces: marksHiddenSpaces,
                    snapshot: snapshot())
    }

    /// The snapshot must be taken on main before a caller moves this walk off-main.
    static func listWindows(for pid: pid_t, maximumCount: Int = 12,
                            currentSpaceOnly: Bool = false,
                            marksHiddenSpaces: Bool = false,
                            snapshot: Snapshot) -> [SwitcherItem] {
        // An entry for the app itself belongs to the switcher alone. A
        // Dock preview is opened by pointing at one app's icon,
        // so a card naming that app says nothing the pointer did not, and
        // picking it would only repeat the Dock click.
        listWindows(filterPID: pid,
                    maximumCount: maximumCount,
                    windowlessApps: .off,
                    appRules: [:],
                    groupByApp: false,
                    minimizedPlacement: .normal,
                    treatHiddenAppsLikeMinimized: false,
                    showFullscreenWindows: true,
                    preservingGroupedWindows: false,
                    currentSpaceOnly: currentSpaceOnly,
                    marksHiddenSpaces: marksHiddenSpaces && !currentSpaceOnly,
                    snapshot: snapshot).items
    }

    private static func listWindows(filterPID: pid_t?,
                                    maximumCount: Int,
                                    windowlessApps: SwitcherWindowlessApps,
                                    appRules: [String: SwitcherAppRule],
                                    groupByApp: Bool,
                                    minimizedPlacement: WindowSwitchMinimizedPlacement,
                                    treatHiddenAppsLikeMinimized: Bool,
                                    showFullscreenWindows: Bool,
                                    preservingGroupedWindows: Bool,
                                    currentSpaceOnly: Bool,
                                    currentSpaceFirst: Bool = false,
                                    includesFullscreenAcrossSpaces: Bool = false,
                                    marksHiddenSpaces: Bool,
                                    snapshot: Snapshot,
                                    windowsOnly: Bool = false,
                                    scopedToFrontmostPID: pid_t? = nil,
                                    displayScope: DisplayScope? = nil,
                                    sourcePID: pid_t? = nil,
                                    sourcePrefetch: WindowEnumeratorAccessibilityPrefetch<AXUIElement>? = nil,
                                    windowServerCapture: WindowServerWindowList? = nil,
                                    resolveSource: (([SwitcherItem]) -> SwitcherItem?)? = nil,
                                    remembersWindows: Bool = false,
                                    forFrontAppSession: Bool = false,
                                    isCancelled: @escaping () -> Bool = { false }) -> WindowList {
        guard !isCancelled() else {
            return WindowList(items: [], sourceItems: [])
        }
        // A capture started before this walk already fixed its window ids.
        // Use the revision sampled then, so reconcile does not treat that
        // older set as the world at walk time. A walk that starts its own
        // capture still samples immediately before the query.
        let capture: WindowServerWindowList
        let historyRevision: UUID
        if let windowServerCapture {
            capture = windowServerCapture
            historyRevision = windowServerCapture.historyRevision
                ?? WindowUseTracker.shared.historyRevision
        } else {
            historyRevision = WindowUseTracker.shared.historyRevision
            capture = WindowServerWindowList.begin(
                isCancelled: isCancelled,
                historyRevision: historyRevision)
        }
        let ownPid = ProcessInfo.processInfo.processIdentifier
        // The source read, when one was queued, waits for window ids inside
        // its own worker and overlaps this metadata fetch. The batch below
        // still starts only after the metadata and the full candidate set.
        var prefetch = sourcePrefetch
        defer { prefetch?.abandon() }
        guard let raw = capture.take(isCancelled: isCancelled) else {
            return WindowList(items: [], sourceItems: [])
        }
        let windowServerSnapshot = SwitcherWindowServerSnapshot(
            windowInfo: raw, capturesActivationBaseline: sourcePID != nil || remembersWindows)
        let normalLevelWindowIDs = windowServerSnapshot.normalLevelWindowIDs
        let windowOwnerPIDs = windowServerSnapshot.normalLevelOwnerPIDs
        // A front-app confirmation can precede workspace registration of that app's new helper.
        lazy var hostPaths = regularBundlePaths(in: snapshot.runningApps)
        let mergedApps = SwitcherSupport.usableApps(
            snapshot.runningApps,
            windowOwnerPIDs: windowOwnerPIDs,
            pid: \.pid,
            isRegular: \.isRegular,
            isEmbeddedHelper: { app in
                guard forFrontAppSession, let filterPID, let path = app.bundlePath else { return false }
                return SwitcherSupport.embeddedHostPID(helperBundlePath: path, regularBundlePaths: hostPaths) == filterPID
            },
            // Runs off main; NSRunningApplication(processIdentifier:) is thread-safe.
            resolve: { pid in
                guard let app = NSRunningApplication(processIdentifier: pid),
                      !app.isTerminated else { return nil }
                return AppSnapshot(pid: pid,
                                   bundleIdentifier: app.bundleIdentifier,
                                   localizedName: app.localizedName,
                                   activationPolicy: app.activationPolicy,
                                   isHidden: app.isHidden,
                                   bundlePath: app.bundleURL?.path,
                                   executablePath: app.executableURL?.path)
            })
        let apps = walkApps(runningApps: mergedApps,
                             ownPID: ownPid,
                             filterPID: filterPID)
        let runningApps = apps.runningApps
        let regularApps = apps.regularApps
        let embeddedHostPIDs = apps.embeddedHostPIDs
        let compatibilityLayerPids = apps.compatibilityLayerPids
        let hiddenAppPIDs = Set(runningApps.lazy
            .filter { $0.isHidden }
            .map(\.pid))
        let bundleIdentifiers = apps.bundleIdentifiers
        if let earlyRead = prefetch, !apps.accessibilityPIDs.contains(earlyRead.pid) {
            earlyRead.abandon()
            prefetch = nil
        }
        if prefetch == nil,
           let sourcePID,
           apps.accessibilityPIDs.contains(sourcePID),
           snapshot.runningApps.contains(where: { $0.pid == sourcePID && $0.isRegular }) {
            prefetch = beginSourcePrefetch(for: sourcePID,
                                           isRegular: true,
                                           accessibilityGranted: snapshot.accessibilityGranted,
                                           windowServerCapture: capture,
                                           isCancelled: isCancelled)
        }
        // Bring the use history up to date before ordering by it: windows that
        // are gone leave, and any window that appeared without ever taking
        // focus is filed by the window server's front-to-back order.
        let frontToBack: WindowUseTracker.FrontToBack
        if forFrontAppSession {
            // This request samples its live z-order after all the candidates are available.
            frontToBack = .init(windows: [], apps: [])
        } else {
            frontToBack = WindowUseTracker.frontToBack()
            WindowUseTracker.shared.reconcile(
                existingWindows: windowServerSnapshot.windowIDs,
                frontToBack: frontToBack,
                running: Set(runningApps.map(\.pid)), revision: historyRevision)
        }
        guard !isCancelled() else { return WindowList(items: [], sourceItems: []) }
        let accessibilityWindows = accessibilityWindows(
            for: apps.accessibilityPIDs,
            bundleIdentifiers: bundleIdentifiers,
            undescribedSubrolePids: compatibilityLayerPids,
            accessibilityGranted: snapshot.accessibilityGranted,
            normalLevelWindowIDs: normalLevelWindowIDs,
            screenFrames: snapshot.screenFrames,
            isCancelled: isCancelled,
            prefetch: prefetch)
        guard !isCancelled() else { return WindowList(items: [], sourceItems: []) }

        var seen = Set<CGWindowID>()
        var windows: [SwitcherItem] = []
        // Apps whose windows exist but were left out on purpose. They must
        // never look windowless afterwards: handing them an entry of their own
        // would put back exactly what the user asked to hide, and picking it
        // would carry them to the desktop they chose to stay away from.
        var withheldPIDs = Set<pid_t>()

        // Accessibility cannot describe windows parked on a Space that is not
        // visible, so the ghost veto below needs the window server as a second
        // witness. A partial Accessibility list cannot veto a sibling, but a
        // dismissed surface can retain its desktop assignment. Check whether
        // an unmatched window is still ordered in as well as cycle-eligible.
        // Resolved lazily and cached, so fully Accessibility-confirmed lists
        // pay nothing.
        var topologyResolved = false
        var topology: SpaceWindowBridge.Topology?
        var windowSpaces: [CGWindowID: [UInt64]] = [:]
        var hiddenSpaceVerdicts: [CGWindowID: Bool] = [:]
        var fullscreenSpaceVerdicts: [CGWindowID: Bool] = [:]
        func resolvedTopology() -> SpaceWindowBridge.Topology? {
            if !topologyResolved {
                topology = SpaceWindowBridge.topology(displayIDsByUUID: snapshot.displayIDsByUUID)
                topologyResolved = true
            }
            return topology
        }
        func spaces(of windowID: CGWindowID) -> [UInt64] {
            if let cached = windowSpaces[windowID] { return cached }
            let resolved = SpaceWindowBridge.spaces(of: windowID)
            windowSpaces[windowID] = resolved
            return resolved
        }
        // The window cycle questions the window server is asked per surface.
        // They are wrapped here so each one can be counted on its own.
        func isExcludedFromWindowCycle(_ windowID: CGWindowID) -> Bool {
            let excluded = SpaceWindowBridge.isExcludedFromWindowCycle(windowID)
            return excluded
        }
        func isWindowOrderedIn(_ windowID: CGWindowID) -> Bool? {
            let orderedIn = SpaceWindowBridge.isWindowOrderedIn(windowID)
            return orderedIn
        }
        func isOnHiddenSpace(_ windowID: CGWindowID) -> Bool {
            if let verdict = hiddenSpaceVerdicts[windowID] { return verdict }
            guard let visible = resolvedTopology()?.visibleSpaces, !visible.isEmpty else { return false }
            let verdict = SpaceHopSupport.isParkedOnHiddenSpace(
                windowSpaces: spaces(of: windowID),
                visibleSpaces: visible
            )
            hiddenSpaceVerdicts[windowID] = verdict
            return verdict
        }
        func isOnFullscreenSpace(_ windowID: CGWindowID) -> Bool {
            if let verdict = fullscreenSpaceVerdicts[windowID] { return verdict }
            guard let fullscreen = resolvedTopology()?.fullscreenSpaces, !fullscreen.isEmpty else {
                return false
            }
            let verdict = SpaceHopSupport.isOnFullscreenSpace(
                windowSpaces: spaces(of: windowID),
                fullscreenSpaces: fullscreen
            )
            fullscreenSpaceVerdicts[windowID] = verdict
            return verdict
        }
        // Asked once, and only when a hidden app's surface needs it.
        var hiddenWithAppResolved = false
        var hiddenWithAppWindowIDs: Set<CGWindowID>?
        func isHiddenWithApp(_ windowID: CGWindowID) -> Bool? {
            if !hiddenWithAppResolved {
                hiddenWithAppWindowIDs = SpaceWindowBridge.windowsHiddenWithApp(among: Array(normalLevelWindowIDs))
                hiddenWithAppResolved = true
            }
            return hiddenWithAppWindowIDs.map { $0.contains(windowID) }
        }
        // Accessibility leaves windows on a hidden Space out of the app's list,
        // so without Screen Recording they have no title and show only the
        // app's name. Their elements are still reachable by remote token,
        // looked up once per app on first need. Token lookups and title reads
        // share one deadline across all apps.
        var hiddenSpaceTitles: [pid_t: [CGWindowID: String]] = [:]
        var hiddenSpaceElements: [pid_t: [CGWindowID: AXUIElement]] = [:]
        let hiddenSpaceTitleDeadline = ProcessInfo.processInfo.systemUptime + AXWindowResolver.remoteLookupBudget
        func hiddenSpaceTitle(of windowID: CGWindowID, ownerPID: pid_t) -> String {
            if hiddenSpaceTitles[ownerPID] == nil {
                hiddenSpaceTitles[ownerPID] = [:]
                guard !isCancelled(), ProcessInfo.processInfo.systemUptime < hiddenSpaceTitleDeadline else { return "" }
                let parked = Set(raw.compactMap { info -> CGWindowID? in
                    guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == ownerPID,
                          (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                          let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                          isOnHiddenSpace(CGWindowID(id)) else { return nil }
                    return CGWindowID(id)
                })
                let elements = AXWindowResolver
                    .elementsOnHiddenSpace(windowIDs: parked, pid: ownerPID,
                                           budget: hiddenSpaceTitleDeadline - ProcessInfo.processInfo.systemUptime,
                                           isCancelled: isCancelled)
                hiddenSpaceElements[ownerPID] = elements
                var titles: [CGWindowID: String] = [:]
                for (id, element) in elements {
                    guard !isCancelled(), ProcessInfo.processInfo.systemUptime < hiddenSpaceTitleDeadline else { break }
                    guard AXWindowResolver.prepareForRequest(element, deadline: hiddenSpaceTitleDeadline) else { continue }
                    titles[id] = accessibilityTitle(for: element)
                }
                hiddenSpaceTitles[ownerPID] = titles
            }
            return hiddenSpaceTitles[ownerPID]?[windowID] ?? ""
        }
        // The overlay verdict comes from the app's Accessibility list, and that
        // list leaves out the windows on a hidden Space. A watermark parked
        // there passed the hidden-window fallbacks as one more window of the
        // app (issue #4959). Only a surface carrying the overlay's title is
        // looked up, once per app, and its own element is read with the same
        // rule.
        var overlayElements: [pid_t: [CGWindowID: AXUIElement]] = [:]
        var overlayDeadline: TimeInterval?
        var undescribedOverlayIDs = Set<CGWindowID>()
        func isUndescribedOverlay(_ windowID: CGWindowID, ownerPID: pid_t,
                                  appNamedWindowIDs: Set<CGWindowID>) -> Bool {
            // The app's main or focused window is a real window whatever it reads as.
            guard !appNamedWindowIDs.contains(windowID) else { return false }
            let deadline = overlayDeadline
                ?? ProcessInfo.processInfo.systemUptime + AXWindowResolver.remoteLookupBudget
            overlayDeadline = deadline
            var element = hiddenSpaceElements[ownerPID]?[windowID]
            if element == nil {
                if overlayElements[ownerPID] == nil {
                    overlayElements[ownerPID] = [:]
                    // A third of the budget stays with the reads, so a lookup
                    // that ran to its limit can still be acted on.
                    let lookupBudget = deadline - ProcessInfo.processInfo.systemUptime
                        - AXWindowResolver.remoteLookupBudget / 3
                    guard !isCancelled(), lookupBudget > 0 else { return false }
                    let named = Set(raw.compactMap { info -> CGWindowID? in
                        guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == ownerPID,
                              (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                              info[kCGWindowName as String] as? String == SwitcherSupport.watermarkOverlayTitle,
                              let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value
                        else { return nil }
                        return CGWindowID(id)
                    })
                    guard !named.isEmpty else { return false }
                    overlayElements[ownerPID] = AXWindowResolver
                        .elementsOnHiddenSpace(windowIDs: named, pid: ownerPID,
                                               budget: lookupBudget,
                                               isCancelled: isCancelled)
                }
                element = overlayElements[ownerPID]?[windowID]
            }
            guard let element, !isCancelled(),
                  AXWindowResolver.prepareForRequest(element, deadline: deadline) else { return false }
            return isWatermarkOverlay(element,
                                      id: windowID,
                                      bundleIdentifier: bundleIdentifiers[ownerPID],
                                      normalLevelWindowIDs: normalLevelWindowIDs,
                                      screenFrames: snapshot.screenFrames,
                                      isCancelled: isCancelled)
        }
        func excludeForSpaceScope(_ windowID: CGWindowID, appPID: pid_t,
                                  isNativeFullscreen: Bool) -> Bool {
            guard currentSpaceOnly, isOnHiddenSpace(windowID) else { return false }
            // Native fullscreen creates a separate Space. The switcher's
            // fullscreen choice keeps those windows reachable across desktops;
            // Dock Preview retains its own strict current-desktop scope.
            if includesFullscreenAcrossSpaces,
               isNativeFullscreen || isOnFullscreenSpace(windowID) { return false }
            withheldPIDs.insert(appPID)
            return true
        }

        // No cap during enumeration: the raw window-server order is not
        // "visible first" (windows parked on other Spaces can come before the
        // frontmost app), so truncating here silently drops whole apps on
        // busy Macs (issue #172). Everything is collected, ordered by the
        // activation MRU, and only then trimmed, so the cap always cuts the
        // least recently used tail.
        for info in raw {
            guard let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0,
                  let windowID = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  !seen.contains(windowID),
                  let windowOwnerPID = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any]
            else { continue }
            let appPID = regularApps[windowOwnerPID] != nil
                ? windowOwnerPID
                : embeddedHostPIDs[windowOwnerPID]
            guard let appPID else { continue }
            if let filterPID, appPID != filterPID { continue }
            if SwitcherSupport.hidesApp(bundleIdentifier: bundleIdentifiers[appPID],
                                        appRules: appRules) { continue }
            let axSnapshot = accessibilityWindows[windowOwnerPID]
            let axWindow = axSnapshot?.byID[CGWindowID(windowID)]
            // A screen-sized ordinary window must not bypass desktop scope.
            // Only AX fullscreen state or a native fullscreen Space qualifies.
            if excludeForSpaceScope(windowID, appPID: appPID,
                                    isNativeFullscreen: axWindow?.isNativeFullscreen ?? false) { continue }
            let isAppHidden = hiddenAppPIDs.contains(appPID)
            let isOnScreen = (info[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue
                ?? (info[kCGWindowIsOnscreen as String] as? Bool)
                ?? false
            let isConfirmedHiddenAppWindow = isAppHidden
                && SwitcherSupport.isConfirmedHiddenAppWindow(
                    appIsHidden: isAppHidden,
                    windowSpaces: spaces(of: CGWindowID(windowID)),
                    isHiddenWithApp: isHiddenWithApp(CGWindowID(windowID)))
            // Accessibility may list only the owner's visible-Space windows.
            // A sibling in that list says nothing about this window's existence.
            let hiddenSpaceSurfaceIsWitnessed = isOnHiddenSpace(CGWindowID(windowID))
            let witness = axSnapshot?.witness(for: CGWindowID(windowID))
            // With no Accessibility witness, the owner was too busy to answer
            // or is shutting down. That used to wave every one of its surfaces
            // through, closed windows included (issue #807), so the window
            // server's own leftover signature decides instead.
            guard SwitcherSupport.keepsSurface(
                witness: witness,
                keepsUnmatched: {
                    SwitcherSupport.keepsUnmatchedWindow(
                        isOnHiddenSpace: hiddenSpaceSurfaceIsWitnessed,
                        isConfirmedHiddenAppWindow: isConfirmedHiddenAppWindow,
                        isExcludedFromWindowCycle: isExcludedFromWindowCycle(CGWindowID(windowID)),
                        isOrderedIn: hiddenSpaceSurfaceIsWitnessed && !isConfirmedHiddenAppWindow
                            ? isWindowOrderedIn(CGWindowID(windowID)) : nil,
                        allowsUnverifiedHiddenSpace: axSnapshot?.ordered.isEmpty == true
                            || isOnFullscreenSpace(CGWindowID(windowID)))
                },
                isExcludedFromWindowCycle: {
                    isExcludedFromWindowCycle(CGWindowID(windowID))
                },
                isLeftover: {
                    SwitcherSupport.unwitnessedSurfaceIsLeftover(
                        isOnScreen: isOnScreen,
                        canResolveSpaces: SpaceWindowBridge.canResolveSpaces,
                        windowSpacesCount: spaces(of: CGWindowID(windowID)).count)
                }) else { continue }
            let cgFrame = CGRect(x: (boundsDict["X"] as? NSNumber)?.doubleValue ?? 0,
                                 y: (boundsDict["Y"] as? NSNumber)?.doubleValue ?? 0,
                                 width: (boundsDict["Width"] as? NSNumber)?.doubleValue ?? 0,
                                 height: (boundsDict["Height"] as? NSNumber)?.doubleValue ?? 0)
            let isMinimized = axWindow?.isMinimized ?? false
            let isFullscreen = (axWindow?.isFullscreen ?? false)
                || (axWindow == nil && isOnFullscreenSpace(CGWindowID(windowID)))
                || frameLooksFullscreen(cgFrame, screenFrames: snapshot.screenFrames)
            guard let frame = switchableFrame(cgFrame, fallback: axWindow?.frame, isMinimized: isMinimized) else {
                continue
            }

            if let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue,
               alpha == 0, !isMinimized, !isConfirmedHiddenAppWindow {
                continue
            }

            let title = info[kCGWindowName as String] as? String ?? ""

            let appName: String
            let displayTitle: String
            if windowOwnerPID == ownPid {
                guard let title = snapshot.ownWindowTitles[windowID] else { continue }
                appName = AppInfo.name
                displayTitle = title
            } else {
                guard let name = regularApps[appPID] else { continue }
                appName = name
                if SwitcherSupport.looksUpHiddenSpaceTitle(windowServerTitle: title,
                                                           isDescribedByAccessibility: axWindow != nil,
                                                           accessibilityGranted: snapshot.accessibilityGranted,
                                                           isOnHiddenSpace: hiddenSpaceSurfaceIsWitnessed),
                   !apps.prohibitedHelperPIDs.contains(windowOwnerPID) {
                    displayTitle = hiddenSpaceTitle(of: CGWindowID(windowID), ownerPID: windowOwnerPID)
                } else {
                    displayTitle = title.isEmpty ? (axWindow?.title ?? "") : title
                }
            }

            // Off-screen *and* untitled windows are usually invisible helpers
            // (web pickers, framework shells), not something to switch to. But
            // fullscreen windows on another Space can be reported off-screen
            // and untitled by WindowServer; if Accessibility confirms the same
            // window id, keep it switchable and fall back to the app name.
            // Windows the window server places on a hidden Space are equally
            // real even when untitled (their titles need Screen Recording).
            if !isOnScreen && displayTitle.isEmpty && axWindow == nil
                && !hiddenSpaceSurfaceIsWitnessed && !isConfirmedHiddenAppWindow { continue }

            // The app answered without describing this surface, so no overlay
            // verdict covers it. Whether it leaves is decided after the walk,
            // once the app's other windows are known.
            if witness == .rejected, displayTitle == SwitcherSupport.watermarkOverlayTitle,
               SwitcherSupport.isFeishuOrLark(bundleIdentifiers[windowOwnerPID]),
               isUndescribedOverlay(CGWindowID(windowID), ownerPID: windowOwnerPID,
                                    appNamedWindowIDs: axSnapshot?.appNamedWindowIDs ?? []) {
                undescribedOverlayIDs.insert(CGWindowID(windowID))
            }

            seen.insert(windowID)
            windows.append(.window(id: windowID,
                                   title: displayTitle,
                                   appName: appName,
                                   pid: appPID,
                                   windowOwnerPID: windowOwnerPID,
                                   isOnScreen: isOnScreen,
                                   isAppHidden: isAppHidden,
                                   isMinimized: isMinimized,
                                   isFullscreen: isFullscreen,
                                   frame: frame))
        }
        appendAccessibilityOnlyWindows(to: &windows,
                                       snapshots: accessibilityWindows,
                                       regularApps: regularApps,
                                       embeddedHostPIDs: embeddedHostPIDs,
                                       hiddenAppPIDs: hiddenAppPIDs,
                                       seen: &seen,
                                       filterPID: filterPID,
                                       excludeWindow: { windowID, appPID, isNativeFullscreen in
                                           if SwitcherSupport.hidesApp(
                                               bundleIdentifier: bundleIdentifiers[appPID],
                                               appRules: appRules) { return true }
                                           return excludeForSpaceScope(windowID, appPID: appPID,
                                                                       isNativeFullscreen: isNativeFullscreen)
                                       })
        // As in the Accessibility list, an overlay leaves only when its app
        // keeps another window: a lone surface stays selectable.
        if !undescribedOverlayIDs.isEmpty {
            let appsWithAnotherWindow = Set(windows.compactMap { item -> pid_t? in
                guard let id = item.windowID, !undescribedOverlayIDs.contains(id) else { return nil }
                return item.pid
            })
            windows.removeAll { item in
                guard let id = item.windowID, undescribedOverlayIDs.contains(id) else { return false }
                return appsWithAnotherWindow.contains(item.pid)
            }
        }
        appendWindowlessApps(to: &windows,
                             mode: windowlessApps,
                             runningApps: runningApps,
                             regularApps: regularApps,
                             accessibilityWindows: accessibilityWindows,
                             ownPID: pid_t(ownPid),
                             withheldPIDs: withheldPIDs,
                             appRules: appRules)
        var list = selectWindows(
            windows,
            maximumCount: maximumCount,
            windowlessApps: windowlessApps,
            groupByApp: groupByApp,
            minimizedPlacement: minimizedPlacement,
            treatHiddenAppsLikeMinimized: treatHiddenAppsLikeMinimized,
            showFullscreenWindows: showFullscreenWindows,
            preservingGroupedWindows: preservingGroupedWindows,
            currentSpaceOnly: currentSpaceOnly,
            currentSpaceFirst: currentSpaceFirst,
            windowsOnly: windowsOnly,
            scopedToFrontmostPID: scopedToFrontmostPID,
            displayScope: displayScope,
            frontToBack: frontToBack,
            isOnHiddenSpace: isOnHiddenSpace,
            resolveSource: resolveSource,
            isCancelled: isCancelled)
        // Space lookups are comparatively expensive. Resolve badges only for
        // the entries whose apps survived grouping and the visible cap.
        if marksHiddenSpaces {
            list.items = list.items.map { window in
                guard let windowID = window.windowID else { return window }
                return window.withHiddenSpaceState(isOnHiddenSpace(windowID))
            }
        }
        list.activationSnapshot = sourcePID != nil || remembersWindows ? windowServerSnapshot : nil
        if forFrontAppSession {
            for answer in accessibilityWindows.values { list.rejectedWindowIDs.formUnion(answer.rejectedWindowIDs) }
        }
        if remembersWindows {
            list.bundleIdentifiers = bundleIdentifiers
            list.observedWindowIDs = normalLevelWindowIDs
            for item in list.items {
                guard let id = item.windowID, let answer = accessibilityWindows[item.windowOwnerPID] else { continue }
                if id == answer.focusedWindowID {
                    list.focusedWindowIDsByOwner[item.windowOwnerPID] = id
                }
                if let element = answer.byID[id]?.element {
                    list.accessibilityElements[id] = element
                }
            }
            list.nativeFullscreenWindowIDs = Set(list.items.compactMap { item in
                guard let id = item.windowID,
                      accessibilityWindows[item.windowOwnerPID]?.byID[id]?.isNativeFullscreen == true
                        || isOnFullscreenSpace(id) else { return nil }
                return id
            })
        }
        if forFrontAppSession { list.capturedVisibleSpaces = topology?.visibleSpaces }
        return list
    }

    static func selectWindows(
        _ windows: [SwitcherItem],
        maximumCount: Int,
        windowlessApps: SwitcherWindowlessApps,
        groupByApp: Bool,
        minimizedPlacement: WindowSwitchMinimizedPlacement,
        treatHiddenAppsLikeMinimized: Bool,
        showFullscreenWindows: Bool,
        preservingGroupedWindows: Bool,
        currentSpaceOnly: Bool,
        currentSpaceFirst: Bool = false,
        windowsOnly: Bool,
        scopedToFrontmostPID: pid_t?,
        displayScope: DisplayScope?,
        frontToBack: WindowUseTracker.FrontToBack,
        isOnHiddenSpace: (CGWindowID) -> Bool,
        resolveSource: (([SwitcherItem]) -> SwitcherItem?)?,
        isCancelled: () -> Bool = { false }
    ) -> WindowList {
        let affectedByMinimizedPlacement = { (item: SwitcherItem) in
            item.isMinimizedForPlacement(treatHiddenAppsLikeMinimized: treatHiddenAppsLikeMinimized)
        }
        let filtered = windows.filter { item in
            // Remove app-only entries before the visible cap: otherwise they
            // reserve slots that an all-windows session can never display.
            if windowsOnly, item.isAppEntry { return false }
            if !showFullscreenWindows, item.isFullscreen { return false }
            if minimizedPlacement == .hidden, affectedByMinimizedPlacement(item) { return false }
            return true
        }
        let sourceItems = displayScope.map { _ in orderByUse(filtered, frontToBack: frontToBack) }
        let scoped = displayScope.map {
            SwitcherSupport.itemsOnDisplay(filtered, displayBounds: $0.bounds, targetIndex: $0.targetIndex)
        } ?? filtered
        let groupedBackingWindows = groupByApp && preservingGroupedWindows ? scoped : []
        // Current-desktop mode keeps fullscreen windows from other desktops,
        // and current-desktop-first lists every desktop. A window elsewhere
        // stands in for its app only when the app has no window here, so
        // picking the app never moves the user to another desktop.
        func groupedByApp(_ items: [SwitcherItem]) -> [SwitcherItem] {
            SwitcherSupport.groupWindowsByApp(items, isOnHiddenSpace: { item in
                guard currentSpaceOnly || currentSpaceFirst, let windowID = item.windowID else { return false }
                return isOnHiddenSpace(windowID)
            })
        }
        // Recent use orders the list; with the current desktop first, it
        // orders the windows here and those elsewhere each on their own.
        func byUse(_ items: [SwitcherItem]) -> [SwitcherItem] {
            let used = orderByUse(items, frontToBack: frontToBack)
            guard currentSpaceFirst else { return used }
            return SwitcherSupport.currentDesktopFirst(used, isOnHiddenSpace: { item in
                item.windowID.map(isOnHiddenSpace) ?? false
            })
        }
        var ordered: [SwitcherItem]
        if minimizedPlacement == .end {
            let primary = scoped.filter { !affectedByMinimizedPlacement($0) }
            let deferred = scoped.filter { affectedByMinimizedPlacement($0) }
            let orderedPrimary = byUse(primary)
            let orderedDeferred = byUse(deferred)
            let groupedPrimary = groupByApp ? groupedByApp(orderedPrimary) : orderedPrimary
            let groupedDeferred = groupByApp ? groupedByApp(orderedDeferred) : orderedDeferred
            ordered = groupedPrimary + groupedDeferred
        } else {
            let orderedRaw = byUse(scoped)
            ordered = groupByApp ? groupedByApp(orderedRaw) : orderedRaw
        }
        let backingOrdered: [SwitcherItem]
        if groupByApp, preservingGroupedWindows {
            if minimizedPlacement == .end {
                let primary = groupedBackingWindows.filter { !affectedByMinimizedPlacement($0) }
                let deferred = groupedBackingWindows.filter { affectedByMinimizedPlacement($0) }
                backingOrdered = byUse(primary) + byUse(deferred)
            } else {
                backingOrdered = byUse(groupedBackingWindows)
            }
        } else {
            backingOrdered = []
        }
        // Focus observation runs independently of the use history. Resolve the
        // current window before discarding candidates, so a fresh focus reading
        // can still correct a history that has not caught up.
        let sourceCandidates = sourceItems ?? (backingOrdered.isEmpty ? ordered
            : SwitcherSupport.expandGroupedWindows(orderedWindows: backingOrdered, representatives: ordered))
        guard !isCancelled() else { return WindowList(items: [], sourceItems: []) }
        let source = ordered.isEmpty ? nil : resolveSource?(sourceCandidates)
        guard !isCancelled() else { return WindowList(items: [], sourceItems: []) }
        ordered = SwitcherSupport.orderedForSession(ordered, currentID: source?.id)
        var result = ordered
        if ordered.count > maximumCount {
            // One entry per app first, then the remaining slots: an app with
            // many windows must never push another app off the list entirely
            // (issue #172). A session scoped to the front app caps that app's
            // own windows instead.
            result = SwitcherSupport
                .visibleSelectionIndices(items: ordered, limit: maximumCount,
                                         frontmostPID: scopedToFrontmostPID)
                .map { ordered[$0] }
            // Asking for the desktop app alone names one entry, so that entry must
            // not vanish just because the list happens to be full. Asking for every
            // windowless app is a bulk choice instead, and there the cap keeps
            // cutting the least recently used tail exactly as it does for windows.
            if windowlessApps == .finder,
               !result.contains(where: { $0.windowID == nil }),
               let desktopEntry = ordered.first(where: { $0.windowID == nil }) {
                result.append(desktopEntry)
            }
        }
        if groupByApp, preservingGroupedWindows {
            result = SwitcherSupport.expandGroupedWindows(
                orderedWindows: backingOrdered,
                representatives: result)
        }
        return WindowList(items: result, sourceItems: sourceCandidates)
    }

    /// WindowServer can keep stale, titled surfaces around after some apps close
    /// tabs or windows. Cross-checking against Accessibility removes those ghosts
    /// while preserving minimized windows and windows on other Spaces. When the
    /// owner cannot answer Accessibility at all (busy or terminating), surfaces
    /// that are off screen and belong to no Space are leftovers by the same
    /// definition instead of trusted blindly (issue #807).
    private struct AccessibilityWindowSnapshot {
        let title: String
        let frame: CGRect?
        let isMinimized: Bool
        let isFullscreen: Bool
        /// Desktop scope needs native fullscreen state, not the frame heuristic.
        let isNativeFullscreen: Bool
        var element: AXUIElement? = nil
    }

    private struct AccessibilityWindowSnapshotList {
        let ordered: [(id: CGWindowID, snapshot: AccessibilityWindowSnapshot)]
        let byID: [CGWindowID: AccessibilityWindowSnapshot]
        var focusedWindowID: CGWindowID? = nil
        /// Nonstandard windows whose AX role, subrole and WindowServer ID
        /// were available when they were classified as ineligible.
        var rejectedWindowIDs: Set<CGWindowID> = []
        var overlayWindowIDs: Set<CGWindowID> = []
        /// The app's main and focused window, read only for the apps that
        /// have a watermark overlay. Neither window is ever that overlay.
        var appNamedWindowIDs: Set<CGWindowID> = []
        /// Windows the app listed but never described because their reads
        /// timed out. The app's answer cannot vouch for these either way.
        var unansweredIDs: Set<CGWindowID> = []
        /// Set when a timed-out window has no window server id, so every
        /// surface of the app counts as timed out.
        var everyWindowUnanswered = false

        func witness(for id: CGWindowID) -> SwitcherSupport.AccessibilityWitness {
            SwitcherSupport.accessibilityWitness(isDescribed: byID[id] != nil,
                                                isUnanswered: everyWindowUnanswered || unansweredIDs.contains(id),
                                                isOverlay: overlayWindowIDs.contains(id))
        }
    }

    /// One remote read supplies both the visibility decision and the snapshot.
    /// Reading these separately cost ten attribute round trips per ordinary
    /// window, and repeated timeouts kept the panel behind busy apps (#2348).
    private struct AccessibilityWindowAttributes {
        enum Attribute: Int, CaseIterable {
            case role, subrole, fullscreen, minimized, position, size, title
            case main, closeButton, minimizeButton, zoomButton

            var name: String {
                switch self {
                case .role: return kAXRoleAttribute as String
                case .subrole: return kAXSubroleAttribute as String
                case .fullscreen: return "AXFullScreen"
                case .minimized: return kAXMinimizedAttribute as String
                case .position: return kAXPositionAttribute as String
                case .size: return kAXSizeAttribute as String
                case .title: return kAXTitleAttribute as String
                case .main: return kAXMainAttribute as String
                case .closeButton: return kAXCloseButtonAttribute as String
                case .minimizeButton: return kAXMinimizeButtonAttribute as String
                case .zoomButton: return kAXZoomButtonAttribute as String
                }
            }
        }

        let values: [Any]
        let result: AXError

        let readsWatermarkControls: Bool

        init(_ window: AXUIElement, readsWatermarkControls: Bool) {
            self.readsWatermarkControls = readsWatermarkControls
            let fields = Attribute.allCases
            let requested = readsWatermarkControls ? fields[...] : fields[..<Attribute.main.rawValue]
            var values: CFArray?
            // Keep supported values even when an optional attribute (commonly
            // AXFullScreen) is absent. StopOnError would discard those values.
            result = AXUIElementCopyMultipleAttributeValues(
                window, requested.map(\.name) as CFArray, [], &values)
            self.values = values as? [Any] ?? []
        }

        func error(for attribute: Attribute) -> AXError {
            guard result == .success else { return result }
            guard values.indices.contains(attribute.rawValue) else { return .noValue }
            let value = values[attribute.rawValue] as CFTypeRef
            if CFGetTypeID(value) == CFNullGetTypeID() { return .noValue }
            if CFGetTypeID(value) == AXValueGetTypeID() {
                let axValue = value as! AXValue
                if AXValueGetType(axValue) == .axError {
                    var error = AXError.failure
                    AXValueGetValue(axValue, .axError, &error)
                    return error
                }
            }
            return .success
        }

        func value(_ attribute: Attribute) -> Any? {
            guard error(for: attribute) == .success else { return nil }
            return values[attribute.rawValue]
        }

        func string(_ attribute: Attribute) -> String? {
            value(attribute) as? String
        }

        func bool(_ attribute: Attribute) -> Bool {
            value(attribute) as? Bool ?? false
        }

        var frame: CGRect? {
            guard let positionValue = value(.position), let sizeValue = value(.size),
                  CFGetTypeID(positionValue as CFTypeRef) == AXValueGetTypeID(),
                  CFGetTypeID(sizeValue as CFTypeRef) == AXValueGetTypeID()
            else { return nil }
            var position = CGPoint.zero
            var size = CGSize.zero
            guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
                  AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
            else { return nil }
            return CGRect(origin: position, size: size)
        }

        var isNativeFullscreen: Bool {
            bool(.fullscreen) || string(.subrole) == "AXFullScreenWindow"
        }

        /// Feishu names its watermark even when it covers only the work area.
        /// A title or control that timed out cannot confirm an overlay.
        func watermarkReading(for id: CGWindowID) -> WindowReading {
            let titleTimedOut = SwitcherSupport.isUnansweredAccessibilityRead(error(for: .title))
            guard titleTimedOut || string(.title) == SwitcherSupport.watermarkOverlayTitle else { return .userFacing }
            let controls = [Attribute.closeButton, .minimizeButton, .zoomButton].map { error(for: $0) }
            if bool(.main) || controls.contains(.success) { return .userFacing }
            if titleTimedOut || SwitcherSupport.isUnansweredAccessibilityRead(error(for: .main))
                || controls.contains(where: SwitcherSupport.isUnansweredAccessibilityRead) { return .unanswered }
            guard value(.main) as? Bool == false,
                  controls.allSatisfy({ $0 == .noValue || $0 == .attributeUnsupported })
            else { return .userFacing }
            return .overlayCandidate(id)
        }
    }

    /// How Accessibility judged one window of an app.
    private enum WindowReading: Equatable {
        case userFacing
        /// The sibling, main and focused window checks still have to confirm it.
        case overlayCandidate(CGWindowID)
        case notUserFacing
        case unanswered
    }

    private static func accessibilityWindows(for pids: Set<pid_t>,
                                             bundleIdentifiers: [pid_t: String] = [:],
                                             undescribedSubrolePids: Set<pid_t> = [],
                                             accessibilityGranted: Bool,
                                             normalLevelWindowIDs: Set<CGWindowID>,
                                             screenFrames: [CGRect],
                                             isCancelled: @escaping () -> Bool = { false },
                                             /// The early read one app brought to this batch. Only
                                             /// the app it belongs to uses it; every other
                                             /// app is asked as it always was.
                                             prefetch: WindowEnumeratorAccessibilityPrefetch<AXUIElement>? = nil) -> [pid_t: AccessibilityWindowSnapshotList] {
        defer { prefetch?.abandon() }
        guard accessibilityGranted else {
            return [:]
        }
        guard !isCancelled() else {
            return [:]
        }

        let orderedPIDs = pids.sorted()
        guard !orderedPIDs.isEmpty else {
            return [:]
        }
        var result: [pid_t: AccessibilityWindowSnapshotList] = [:]
        var pendingQueries = orderedPIDs.count
        let resultLock = NSCondition()
        // A remote app can consume its whole messaging timeout. The shared
        // worker cap bounds aggregate concurrency across simultaneous callers.
        var operations: [BlockOperation] = []
        for pid in orderedPIDs {
            let operation = BlockOperation()
            operation.addExecutionBlock { [weak operation] in
                guard let operation, !operation.isCancelled else { return }
                defer {
                    resultLock.lock()
                    pendingQueries -= 1
                    if pendingQueries == 0 { resultLock.broadcast() }
                    resultLock.unlock()
                }
                // The early read answers the application level question for
                // the app it belongs to, so that app is not asked twice. The
                // wait happens here, beside the other workers, so a read that
                // is still in flight does not hold the whole batch.
                let prefetchedQuery: WindowEnumeratorAccessibilityPrefetch<AXUIElement>.Query?
                if let read = prefetch, read.pid == pid {
                    prefetchedQuery = read.answer()
                } else {
                    prefetchedQuery = nil
                }
                let windows = accessibilityWindows(
                    for: pid,
                    bundleIdentifier: bundleIdentifiers[pid],
                    acceptsUndescribedSubroles: undescribedSubrolePids.contains(pid),
                    normalLevelWindowIDs: normalLevelWindowIDs,
                    screenFrames: screenFrames,
                    isCancelled: { operation.isCancelled || isCancelled() },
                    prefetchedQuery: prefetchedQuery
                )
                resultLock.lock()
                if let windows { result[pid] = windows }
                resultLock.unlock()
            }
            operations.append(operation)
            accessibilityQueryQueue.addOperation(operation)
        }
        // The early read is this walk's Accessibility work too: when the batch
        // gives up, the read is cancelled with the rest of it. A read that is
        // already in flight cannot be taken back, but it is never carried
        // into the next walk.
        if let prefetchOperation = prefetch?.operation {
            operations.append(prefetchOperation)
        }
        // On timeout or Switcher cancellation, cancel only this batch's
        // retained handles. A running PID query stops after its current
        // bounded AX call, while the answers already in hand are returned. An
        // app missing from that map reads downstream like an app that could
        // not answer Accessibility, which every caller already handles.
        // The budget starts here, after metadata and the full candidate set,
        // and covers this one batch.
        let deadline = Date(timeIntervalSinceNow: accessibilityBatchBudget)
        resultLock.lock()
        while pendingQueries > 0, !isCancelled() {
            let nextCancellationCheck = min(deadline, Date(timeIntervalSinceNow: 0.01))
            guard resultLock.wait(until: nextCancellationCheck) else {
                if nextCancellationCheck >= deadline { break }
                continue
            }
        }
        let incompleteBatch = pendingQueries > 0
        let collected = result
        resultLock.unlock()
        if incompleteBatch {
            for operation in operations { operation.cancel() }
        }
        return collected
    }

    private static func accessibilityWindows(for pid: pid_t,
                                             bundleIdentifier: String? = nil,
                                             acceptsUndescribedSubroles: Bool = false,
                                             normalLevelWindowIDs: Set<CGWindowID>,
                                             screenFrames: [CGRect],
                                             isCancelled: () -> Bool,
                                             /// The early read's answer for this app, when one
                                             /// was made before the batch. The app is not asked
                                             /// again then, and the per window reading below
                                             /// runs exactly as it always did, with the window
                                             /// server's own answers.
                                             prefetchedQuery: WindowEnumeratorAccessibilityPrefetch<AXUIElement>.Query? = nil) -> AccessibilityWindowSnapshotList? {
        guard !isCancelled() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        // An app that is not servicing its run loop would hold every AX call
        // for the default timeout. The Switcher's serial session queue
        // must stay available for later shortcuts. The five synchronous
        // listWindows(for:) Dock and switcher callers run on main, where a long
        // wait also stalls the event taps (issue #189).
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var axWindows: [AXUIElement] = []
        let windowsResult: AXError
        let axWindowList: [AXUIElement]?
        if let prefetchedQuery {
            // The early read already asked this app, and its answer is used
            // as it came. The per window reading below still runs with the
            // window server's own answers, so nothing about which windows
            // count changes.
            windowsResult = prefetchedQuery.error
            axWindowList = prefetchedQuery.windows
        } else {
            var value: CFTypeRef?
            windowsResult = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
            axWindowList = windowsResult == .success ? value as? [AXUIElement] : nil
        }
        guard !isCancelled() else { return nil }
        // Not responding: skip the remaining calls, each would block again.
        guard windowsResult != .cannotComplete else { return nil }
        var unansweredWindows: [AXUIElement] = []
        var readWindows: [AXUIElement] = []
        var byID: [CGWindowID: AccessibilityWindowSnapshot] = [:]
        var ordered: [(id: CGWindowID, snapshot: AccessibilityWindowSnapshot)] = []
        var rejectedWindowIDs = Set<CGWindowID>()
        let readsWatermarkControls = SwitcherSupport.isFeishuOrLark(bundleIdentifier)
        var overlayCandidates: [(window: AXUIElement,
                                 id: CGWindowID,
                                 attributes: AccessibilityWindowAttributes)] = []
        func record(_ window: AXUIElement,
                    _ attributes: AccessibilityWindowAttributes,
                    id: CGWindowID) {
            let frame = attributes.frame
            let isNativeFullscreen = attributes.isNativeFullscreen
            var snapshot = AccessibilityWindowSnapshot(
                title: attributes.string(.title) ?? "",
                frame: frame,
                isMinimized: attributes.bool(.minimized),
                isFullscreen: isNativeFullscreen || frameLooksFullscreen(frame, screenFrames: screenFrames),
                isNativeFullscreen: isNativeFullscreen)
            snapshot.element = window
            byID[id] = snapshot
            ordered.append((id, snapshot))
        }
        func read(_ window: AXUIElement) -> WindowReading {
            guard !contains(window, in: readWindows) else { return .notUserFacing }
            readWindows.append(window)
            AXUIElementSetMessagingTimeout(window, 0.35)
            let attributes = AccessibilityWindowAttributes(window, readsWatermarkControls: readsWatermarkControls)
            let reading = userFacingReading(of: window,
                                            attributes: attributes,
                                            bundleIdentifier: bundleIdentifier,
                                            acceptsUndescribedSubroles: acceptsUndescribedSubroles,
                                            normalLevelWindowIDs: normalLevelWindowIDs,
                                            screenFrames: screenFrames,
                                            rejectedWindowIDs: &rejectedWindowIDs,
                                            isCancelled: isCancelled)
            if case .unanswered = reading { appendUnique(window, to: &unansweredWindows) }
            if case .overlayCandidate(let id) = reading {
                overlayCandidates.append((window, id, attributes))
            }
            if case .userFacing = reading, !isCancelled(), let id = AXWindowResolver.windowID(for: window) {
                record(window, attributes, id: id)
            }
            return reading
        }
        if windowsResult == .success, let windows = axWindowList {
            for window in windows {
                guard !isCancelled() else { return nil }
                if case .userFacing = read(window) {
                    appendUnique(window, to: &axWindows)
                }
            }
        }
        var focusedWindow: AXUIElement?
        var appNamedWindows: [AXUIElement] = []
        for attribute in [kAXMainWindowAttribute, kAXFocusedWindowAttribute] {
            guard !isCancelled() else { return nil }
            let mainFocusedWindow = accessibilityWindowAttribute(app, attribute as String)
            if let window = mainFocusedWindow {
                guard !isCancelled() else { return nil }
                // The main and focused window are almost always ones the
                // window list already described, and usually the same window
                // as each other. CFEqual answers that locally, while
                // the attribute read contacts the other process to reach a
                // window we would then drop. Rejected and timed-out windows
                // must not be read again either.
                appendUnique(window, to: &appNamedWindows)
                if attribute as String == kAXFocusedWindowAttribute as String {
                    focusedWindow = window
                }
                if case .userFacing = read(window) {
                    axWindows.append(window)
                }
            }
        }

        // Keep a window identified as the app's main or focused surface, or
        // the only window with a switchable ID.
        let hasSwitchableSibling = !ordered.isEmpty
        var overlayWindowIDs = Set<CGWindowID>()
        for candidate in overlayCandidates {
            guard !isCancelled() else { return nil }
            if hasSwitchableSibling && !contains(candidate.window, in: appNamedWindows) {
                overlayWindowIDs.insert(candidate.id)
            } else {
                record(candidate.window, candidate.attributes, id: candidate.id)
                appendUnique(candidate.window, to: &axWindows)
            }
        }

        guard !isCancelled() else { return nil }
        // The overlay resolution above can record a candidate, so the focus
        // lookup runs after it. A restored lone player keeps its focused id.
        var focusedWindowID: CGWindowID?
        if let focusedWindow {
            focusedWindowID = ordered.first { entry in
                entry.snapshot.element.map { CFEqual($0, focusedWindow) } == true
            }?.id
        }
        let unansweredIDs = Set(unansweredWindows.compactMap(AXWindowResolver.windowID(for:)))
        var answer = AccessibilityWindowSnapshotList(ordered: ordered, byID: byID,
                                                     focusedWindowID: focusedWindowID,
                                                     rejectedWindowIDs: rejectedWindowIDs.union(overlayWindowIDs),
                                                     overlayWindowIDs: overlayWindowIDs,
                                                     unansweredIDs: unansweredIDs)
        // The walk judges the overlay of a window this list left out, and it
        // needs the same exception for the app's main and focused window.
        if readsWatermarkControls {
            answer.appNamedWindowIDs = Set(appNamedWindows.compactMap(AXWindowResolver.windowID(for:)))
        }
        // An app that answers with zero user-facing windows normally vetoes
        // its CG surfaces as stale ghosts. Windows that timed out escape that
        // veto one by one, and the rest keep it.
        if axWindows.isEmpty {
            switch SwitcherSupport.emptyAccessibilityAnswer(
                acceptsUndescribedSubroles: acceptsUndescribedSubroles,
                unansweredWindowCount: unansweredWindows.count,
                resolvedUnansweredIDCount: unansweredIDs.count) {
            case .perWindow:
                return answer
            case .everyWindowUnanswered:
                answer.everyWindowUnanswered = true
                return answer
            case .noAnswer:
                return nil
            }
        }
        // If an app reports AX windows but none resolve to WindowServer ids,
        // keep the old behavior instead of hiding a real window for that app.
        if !ordered.isEmpty {
            // A described sibling cannot identify a different window whose
            // timed-out read also failed to resolve its WindowServer id.
            answer.everyWindowUnanswered = unansweredIDs.count != unansweredWindows.count
            return answer
        }
        return nil
    }

    private static func appendAccessibilityOnlyWindows(to windows: inout [SwitcherItem],
                                                       snapshots: [pid_t: AccessibilityWindowSnapshotList],
                                                       regularApps: [pid_t: String],
                                                       embeddedHostPIDs: [pid_t: pid_t],
                                                       hiddenAppPIDs: Set<pid_t>,
                                                       seen: inout Set<CGWindowID>,
                                                       filterPID: pid_t?,
                                                       excludeWindow: (CGWindowID, pid_t, Bool) -> Bool = { _, _, _ in false }) {
        let tracker = WindowUseTracker.shared
        let pids = snapshots.keys
            .filter { windowOwnerPID in
                guard windowOwnerPID != ProcessInfo.processInfo.processIdentifier else { return false }
                let appPID = regularApps[windowOwnerPID] != nil
                    ? windowOwnerPID
                    : embeddedHostPIDs[windowOwnerPID]
                guard let appPID, regularApps[appPID] != nil else { return false }
                return filterPID == nil || appPID == filterPID
            }
            .sorted { lhs, rhs in
                let rankL = tracker.rank(of: embeddedHostPIDs[lhs] ?? lhs)
                let rankR = tracker.rank(of: embeddedHostPIDs[rhs] ?? rhs)
                return rankL != rankR ? rankL < rankR : lhs < rhs
            }

        for windowOwnerPID in pids {
            let appPID = embeddedHostPIDs[windowOwnerPID] ?? windowOwnerPID
            guard let appName = regularApps[appPID],
                  let list = snapshots[windowOwnerPID] else { continue }
            for entry in list.ordered {
                guard !seen.contains(entry.id),
                      !excludeWindow(entry.id, appPID, entry.snapshot.isNativeFullscreen),
                      let frame = switchableFrame(entry.snapshot.frame,
                                                  fallback: nil,
                                                  isMinimized: entry.snapshot.isMinimized) else { continue }
                seen.insert(entry.id)
                windows.append(.window(id: entry.id,
                                       title: entry.snapshot.title,
                                       appName: appName,
                                       pid: appPID,
                                       windowOwnerPID: windowOwnerPID,
                                       isOnScreen: false,
                                       isAppHidden: hiddenAppPIDs.contains(appPID),
                                       isMinimized: entry.snapshot.isMinimized,
                                       isFullscreen: entry.snapshot.isFullscreen,
                                       frame: frame))
            }
        }
    }

    /// Hidden-Space title recovery needs only this attribute. The regular
    /// enumeration keeps its batched AccessibilityWindowAttributes snapshot.
    private static func accessibilityTitle(for window: AXUIElement) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &value) == .success else {
            return ""
        }
        return value as? String ?? ""
    }

    private static func frameIsSwitchable(_ frame: CGRect) -> Bool {
        frame.width >= minimumSize.width && frame.height >= minimumSize.height
    }

    private static func switchableFrame(_ frame: CGRect?,
                                        fallback: CGRect?,
                                        isMinimized: Bool) -> CGRect? {
        if let frame, frameIsSwitchable(frame) { return frame }
        if let fallback, frameIsSwitchable(fallback) { return fallback }
        guard isMinimized else { return nil }
        return CGRect(origin: .zero, size: minimumSize)
    }

    private static func frameLooksFullscreen(_ frame: CGRect?,
                                             screenFrames: [CGRect]) -> Bool {
        guard let frame else { return false }
        return screenFrames.contains { screenFrame in
            abs(frame.width - screenFrame.width) <= 2
                && abs(frame.height - screenFrame.height) <= 2
        }
    }

    private static func userFacingReading(of window: AXUIElement,
                                          attributes: AccessibilityWindowAttributes,
                                          bundleIdentifier: String? = nil,
                                          acceptsUndescribedSubroles: Bool = false,
                                          normalLevelWindowIDs: Set<CGWindowID>,
                                          screenFrames: [CGRect],
                                          rejectedWindowIDs: inout Set<CGWindowID>,
                                          isCancelled: () -> Bool) -> WindowReading {
        guard !isCancelled() else { return .notUserFacing }
        if attributes.isNativeFullscreen { return .userFacing }
        let describesWindow = SwitcherSupport.describesWindow(role: attributes.string(.role),
                                                              bundleIdentifier: bundleIdentifier)
        if attributes.bool(.minimized), describesWindow {
            return .userFacing
        }
        guard !SwitcherSupport.isUnansweredAccessibilityRead(attributes.error(for: .subrole)) else {
            return .unanswered
        }
        if let subrole = attributes.string(.subrole) {
            if subrole == "AXStandardWindow" || subrole == "AXFullScreenWindow" { return .userFacing }
            if SwitcherSupport.isSupportedMediaFloatingWindow(bundleIdentifier: bundleIdentifier,
                                                              subrole: subrole) { return .userFacing }
            guard !SwitcherSupport.isUnansweredAccessibilityRead(attributes.error(for: .role)) else {
                return .unanswered
            }
            let role = describesWindow ? kAXWindowRole as String : attributes.string(.role)
            let canBePlaybackSurface = subrole == "AXUnknown" || subrole == "AXFloatingWindow"
            let fillsScreen = canBePlaybackSurface
                && frameLooksFullscreen(attributes.frame, screenFrames: screenFrames)
            // Apps that draw their own window chrome — game clients, DAWs,
            // compatibility layers — ship borderless windows, which
            // Accessibility reports as an undescribed AXWindow. Only the
            // window server can say whether such a surface is one of those
            // real windows or an overlay floating above them.
            let windowID = role == (kAXWindowRole as String)
                ? AXWindowResolver.windowID(for: window)
                : nil
            let hasNormalWindowLevel = (subrole == "AXUnknown" || subrole == "AXDialog")
                && (windowID.map { normalLevelWindowIDs.contains($0) } ?? false)
            // A surface the app asked the window server to keep out of cycling
            // stays out however it describes itself, including the overlay
            // deferral below.
            let isExcludedFromWindowCycle = windowID
                .map(SpaceWindowBridge.isExcludedFromWindowCycle) ?? false
            // A hidden app's ordinary windows read as dialogs too (issue
            // #2279). Only a normal-level dialog pays for the button read.
            let canMinimize = subrole == "AXDialog" && hasNormalWindowLevel
                && !isCancelled()
                && hasWorkingMinimizeButton(window)
            if attributes.readsWatermarkControls, subrole == "AXUnknown", hasNormalWindowLevel,
               !isExcludedFromWindowCycle, !acceptsUndescribedSubroles, let windowID {
                return attributes.watermarkReading(for: windowID)
            }
            if SwitcherSupport.isSwitchableNonstandardWindow(
                role: role,
                subrole: subrole,
                fillsScreen: fillsScreen,
                hasNormalWindowLevel: hasNormalWindowLevel,
                acceptsUndescribedSubroles: acceptsUndescribedSubroles,
                canMinimize: canMinimize,
                isExcludedFromWindowCycle: isExcludedFromWindowCycle) { return .userFacing }
            if let windowID { rejectedWindowIDs.insert(windowID) }
            return .notUserFacing
        }
        guard !SwitcherSupport.isUnansweredAccessibilityRead(attributes.error(for: .role)) else {
            return .unanswered
        }
        return describesWindow ? .userFacing : .notUserFacing
    }

    /// Whether a window the app's list left out is its watermark overlay.
    /// An app lists only the windows on a visible desktop, so the overlay of a
    /// window parked on another one never reaches the verdict in that list.
    /// The window's own element answers the same attributes, and the same
    /// rule reads them. A read that timed out confirms nothing (issue #4959).
    private static func isWatermarkOverlay(_ window: AXUIElement,
                                           id: CGWindowID,
                                           bundleIdentifier: String?,
                                           normalLevelWindowIDs: Set<CGWindowID>,
                                           screenFrames: [CGRect],
                                           isCancelled: () -> Bool) -> Bool {
        guard SwitcherSupport.isFeishuOrLark(bundleIdentifier) else { return false }
        let attributes = AccessibilityWindowAttributes(window, readsWatermarkControls: true)
        var rejectedWindowIDs = Set<CGWindowID>()
        let reading = userFacingReading(of: window,
                                        attributes: attributes,
                                        bundleIdentifier: bundleIdentifier,
                                        normalLevelWindowIDs: normalLevelWindowIDs,
                                        screenFrames: screenFrames,
                                        rejectedWindowIDs: &rejectedWindowIDs,
                                        isCancelled: isCancelled)
        return reading == .overlayCandidate(id)
    }

    private static func hasWorkingMinimizeButton(_ window: AXUIElement) -> Bool {
        guard let button = accessibilityWindowAttribute(window, kAXMinimizeButtonAttribute as String) else {
            return false
        }
        AXUIElementSetMessagingTimeout(button, 0.35)
        return boolAttribute(button, kAXEnabledAttribute as String)
    }

    private static func appendUnique(_ window: AXUIElement, to windows: inout [AXUIElement]) {
        guard !contains(window, in: windows) else { return }
        windows.append(window)
    }

    private static func contains(_ window: AXUIElement, in windows: [AXUIElement]) -> Bool {
        windows.contains { CFEqual($0, window) }
    }

    private static func accessibilityWindowAttribute(_ app: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    private static func boolAttribute(_ element: AXUIElement, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value else { return false }
        guard CFGetTypeID(value) == CFBooleanGetTypeID() else {
            return (value as? Bool) ?? false
        }
        return CFBooleanGetValue((value as! CFBoolean))
    }

    /// Adds the apps that are running with no window to switch to, so the list
    /// can offer what the system switcher offers.
    ///
    /// Missing from the window list is not proof on its own. Accessibility is
    /// blind to windows parked on a desktop that is not visible, and an app
    /// busy enough not to answer reports nothing either; both would be handed
    /// an entry saying they have no window when they do. Only an app that
    /// answered and described zero user-facing windows qualifies, which is
    /// also what keeps menu bar agents, embedded helpers and programs running
    /// through a compatibility layer out of the list.
    private static func appendWindowlessApps(to windows: inout [SwitcherItem],
                                             mode: SwitcherWindowlessApps,
                                             runningApps: [AppSnapshot],
                                             regularApps: [pid_t: String],
                                             accessibilityWindows: [pid_t: AccessibilityWindowSnapshotList],
                                             ownPID: pid_t,
                                             withheldPIDs: Set<pid_t>,
                                             appRules: [String: SwitcherAppRule]) {
        // The window server order is stable across calls, so apps that were
        // never brought to the front keep a settled place instead of shuffling
        // between one press and the next.
        let candidates = runningApps.compactMap { app -> SwitcherAppCandidate? in
            let pid = app.pid
            guard app.isRegular,
                  pid != ownPID,
                  regularApps[pid]?.isEmpty == false,
                  let answer = accessibilityWindows[pid],
                  SwitcherSupport.accessibilityAnswerShowsNoWindow(
                      describedWindowCount: answer.ordered.count,
                      unansweredIDs: answer.unansweredIDs,
                      everyWindowUnanswered: answer.everyWindowUnanswered,
                      isExcludedFromWindowCycle: SpaceWindowBridge.isExcludedFromWindowCycle)
            else { return nil }
            return SwitcherAppCandidate(pid: pid, bundleIdentifier: app.bundleIdentifier)
        }
        let chosen = SwitcherSupport.windowlessAppPIDs(
            mode: mode,
            candidates: candidates,
            pidsWithWindows: Set(windows.map(\.pid)),
            pidsWithWithheldWindows: withheldPIDs,
            desktopAppBundleIdentifier: Defaults.finderBundleIdentifier,
            appRules: appRules)
        for pid in chosen {
            guard let name = regularApps[pid] else { continue }
            let isAppHidden = runningApps.first { $0.pid == pid }?.isHidden ?? false
            windows.append(.appOnly(appName: name, pid: pid, isAppHidden: isAppHidden))
        }
    }

    /// Orders windows by how recently the user used them, so the entry next to
    /// the current one is the window they came from — another app's window, or
    /// another window of the same app, whichever was really used last.
    private static func orderByUse(_ windows: [SwitcherItem],
                                   frontToBack: WindowUseTracker.FrontToBack) -> [SwitcherItem] {
        let tracker = WindowUseTracker.shared
        let entries = windows.map { WindowUseOrder.Entry(windowID: $0.windowID, pid: $0.pid) }
        return tracker.order(entries, frontToBack: frontToBack.windows)
            .map { windows[$0] }
    }

}
