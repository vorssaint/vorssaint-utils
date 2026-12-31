// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import CoreGraphics

/// Runs the production window walk against window-server and AX snapshots.
/// No real windows, preferences or desktop changes are needed.
enum SwitcherFullscreenScopeTests {
    enum Enumerator {
        typealias SpaceWindowBridge = SwitcherFullscreenScopeTests.Bridge
        typealias WindowUseTracker = SwitcherFullscreenScopeTests.Tracker
        typealias UserDefaults = SwitcherFullscreenScopeTests.Preferences
        typealias AXWindowResolver = SwitcherFullscreenScopeTests.Resolver
        typealias ProcessInfo = SwitcherFullscreenScopeTests.Clock
        static let minimumSize = CGSize(width: 80, height: 60)
        static let maximumCount = 48
        static let messagingTimeout: Float = 0.1
        static let accessibilityQueryQueue = OperationQueue()
        static var raw: [[String: Any]] = []
        static var answers: [pid_t: AccessibilityWindowSnapshotList] = [:]

        static func CGWindowListCopyWindowInfo(_ options: CGWindowListOption,
                                               _ relativeToWindow: CGWindowID) -> CFArray? {
            raw as CFArray
        }

        static func CGWindowListCreateDescriptionFromArray(_ ids: CFArray?) -> CFArray? {
            guard let ids else { return nil }
            let requested = Set((0..<CFArrayGetCount(ids)).map {
                CGWindowID(truncatingIfNeeded: UInt(bitPattern: CFArrayGetValueAtIndex(ids, $0)))
            })
            return raw.filter {
                ($0[kCGWindowNumber as String] as? NSNumber).map { requested.contains($0.uint32Value) } ?? false
            } as CFArray
        }

        static func accessibilityWindows(for pids: Set<pid_t>, bundleIdentifiers: [pid_t: String],
                                         undescribedSubrolePids: Set<pid_t>, accessibilityGranted: Bool,
                                         normalLevelWindowIDs: Set<CGWindowID>, screenFrames: [CGRect],
                                         isCancelled: @escaping () -> Bool,
                                         prefetch: WindowEnumeratorAccessibilityPrefetch<AXUIElement>? = nil) -> [pid_t: AccessibilityWindowSnapshotList] {
            guard accessibilityGranted, !isCancelled() else { return [:] }
            return answers.filter { pids.contains($0.key) }
        }

        /// The apps the window server may name that the running-apps
        /// snapshot does not know.
        final class RunningApplication {
            struct Info {
                var bundleIdentifier: String? = "com.example.hosted"
                var localizedName: String? = "Hosted"
                var activationPolicy: NSApplication.ActivationPolicy = .regular
                var isHidden = false
                var bundlePath: String? = "/Applications/Hosted.app"
                var executablePath: String? = "/Applications/Hosted.app/Contents/MacOS/Hosted"
                var isTerminated = false
            }
            static var apps: [pid_t: Info] = [:]
            let processIdentifier: pid_t
            private let info: Info
            init?(processIdentifier: pid_t) {
                guard let info = RunningApplication.apps[processIdentifier] else { return nil }
                self.processIdentifier = processIdentifier
                self.info = info
            }
            var bundleIdentifier: String? { info.bundleIdentifier }
            var localizedName: String? { info.localizedName }
            var activationPolicy: NSApplication.ActivationPolicy { info.activationPolicy }
            var isHidden: Bool { info.isHidden }
            var bundleURL: URL? { info.bundlePath.map { URL(fileURLWithPath: $0) } }
            var executableURL: URL? { info.executablePath.map { URL(fileURLWithPath: $0) } }
            var isTerminated: Bool { info.isTerminated }
        }
        typealias NSRunningApplication = RunningApplication

        /// Dock Preview takes its AppKit snapshot on main. The walk under
        /// test is handed this one instead.
        static var dockSnapshot: Snapshot?
        static func snapshot() -> Snapshot { dockSnapshot! }

        /// The production rule reads the element's own attributes, which
        /// SwitcherAccessibilitySnapshotTests covers. Here each window's
        /// verdict is scripted, and every read is recorded.
        static func isWatermarkOverlay(_ window: AXUIElement, id: CGWindowID, bundleIdentifier: String?,
                                       normalLevelWindowIDs: Set<CGWindowID>, screenFrames: [CGRect],
                                       isCancelled: () -> Bool) -> Bool {
            Resolver.overlayReads.append(id)
            return Resolver.overlays.contains(id)
        }

        /// Stand-in elements carry their window id as their pid.
        static func accessibilityTitle(for window: AXUIElement) -> String {
            var id: pid_t = 0
            AXUIElementGetPid(window, &id)
            Resolver.titleReads.append(CGWindowID(id))
            Clock.processInfo.systemUptime += Resolver.titleReadDuration
            return Resolver.titles[CGWindowID(id)] ?? ""
        }
    }

    final class Clock {
        static let processInfo = Clock()
        let processIdentifier = Foundation.ProcessInfo.processInfo.processIdentifier
        var systemUptime: TimeInterval = 0
    }

    /// Remote elements of windows on hidden Spaces, with each app's lookup
    /// recorded.
    enum Resolver {
        static let remoteLookupBudget: TimeInterval = 0.15
        static var titles: [CGWindowID: String] = [:]
        static var lookups: [pid_t] = []
        static var titleReads: [CGWindowID] = []
        static var titleReadDuration: TimeInterval = 0
        static var lookupDuration: TimeInterval = 0
        static var overlays: Set<CGWindowID> = []
        static var overlayReads: [CGWindowID] = []
        static var lookupBudgets: [TimeInterval] = []
        static func elementsOnHiddenSpace(windowIDs: Set<CGWindowID>, pid: pid_t,
                                          budget: TimeInterval, isCancelled: () -> Bool) -> [CGWindowID: AXUIElement] {
            guard budget > 0, !isCancelled() else { return [:] }
            lookups.append(pid)
            lookupBudgets.append(budget)
            Clock.processInfo.systemUptime += lookupDuration
            return Dictionary(uniqueKeysWithValues: windowIDs.filter { titles[$0] != nil }
                .map { ($0, AXUIElementCreateApplication(pid_t($0))) })
        }
        static func prepareForRequest(_ element: AXUIElement, deadline: TimeInterval) -> Bool {
            Clock.processInfo.systemUptime < deadline
        }
    }

    final class Preferences {
        static let standard = Preferences()
        var values: [String: Any] = [:]
        func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
        func string(forKey key: String) -> String? { values[key] as? String }
        func object(forKey key: String) -> Any? { values[key] }
        func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    }

    /// The production cycle-flag reader runs against this window query. The
    /// hidden-with-app reader stays a stand-in, because its macOS 26 gate
    /// would make the result depend on the Mac running the tests.
    enum Bridge {
        static var idListAvailable = true
        static func windowIDList() -> CFArray? {
            guard idListAvailable else { return nil }
            let ids = CFArrayCreateMutable(nil, 0, nil)!
            for row in Enumerator.raw {
                guard let id = (row[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                      id != kCGNullWindowID else { continue }
                CFArrayAppendValue(ids, UnsafeRawPointer(bitPattern: UInt(id)))
            }
            return ids
        }
        struct Topology {
            let visibleSpaces: Set<UInt64>
            let fullscreenSpaces: Set<UInt64>
        }
        final class Answer {
            let windows: [(id: CGWindowID, tags: UInt64)]
            var index = -1
            init(_ windows: [(id: CGWindowID, tags: UInt64)]) { self.windows = windows }
        }
        struct WindowQuery {
            let query: (UInt32, CFArray, UInt64) -> Unmanaged<CFTypeRef>?
            let windows: (CFTypeRef) -> Unmanaged<CFTypeRef>?
            let advance: (CFTypeRef) -> Bool
            let windowID: (CFTypeRef) -> UInt32
            let tags: (CFTypeRef) -> UInt64
        }
        /// Like macOS 27.2, the query answers for every app's windows and
        /// skips windows that no longer exist.
        static let windowServer = WindowQuery(
            query: { _, ids, _ in
                let asked = (ids as? [NSNumber] ?? []).map(\.uint32Value)
                return Unmanaged.passRetained(Answer(asked.compactMap { id in
                    windowServerTags[id].map { (id, $0) }
                }) as AnyObject)
            },
            windows: { Unmanaged.passRetained($0) },
            advance: { answer in
                let answer = answer as! Answer
                answer.index += 1
                return answer.index < answer.windows.count
            },
            windowID: { answer in
                let answer = answer as! Answer
                return answer.windows[answer.index].id
            },
            tags: { answer in
                let answer = answer as! Answer
                return answer.windows[answer.index].tags
            })
        static let connection: UInt32 = 1
        static var windowQuery: WindowQuery? = windowServer
        /// The per-window read, which answers for every app before macOS 27.
        static var getWindowTags: ((UInt32, CGWindowID, UnsafeMutablePointer<UInt32>, Int) -> CGError)?
        static var windowServerTags: [CGWindowID: UInt64] = [:]
        static var memberships: [CGWindowID: [UInt64]] = [:]
        static var orderedOut: Set<CGWindowID> = []
        static var hiddenWithApp: Set<CGWindowID>?
        static var parents: [CGWindowID: CGWindowID] = [:]
        static func parentWindowID(of id: CGWindowID) -> CGWindowID? { parents[id] }
        static var minimized: Set<CGWindowID>? = []
        static func minimizedState(of id: CGWindowID) -> Bool? { minimized.map { $0.contains(id) } }
        static let canResolveSpaces = true
        static func topology(displayIDsByUUID: [String: CGDirectDisplayID]) -> Topology? {
            Topology(visibleSpaces: [1], fullscreenSpaces: [3])
        }
        static func spaces(of id: CGWindowID) -> [UInt64] { memberships[id] ?? [] }
        static func isWindowOrderedIn(_ id: CGWindowID) -> Bool? { !orderedOut.contains(id) }
        static func windowsHiddenWithApp(among windowIDs: [CGWindowID]) -> Set<CGWindowID>? {
            hiddenWithApp.map { $0.intersection(windowIDs) }
        }
    }

    final class Tracker {
        struct FrontToBack {
            let windows: [CGWindowID]
            let apps: [pid_t]
        }
        static let shared = Tracker()
        let historyRevision = UUID()
        var history: [CGWindowID] = []
        static func frontToBack() -> FrontToBack { FrontToBack(windows: [], apps: []) }
        func reconcile(
            existingWindows: Set<CGWindowID>,
            frontToBack: FrontToBack,
            running: Set<pid_t>,
            revision: UUID
        ) {}
        func order(_ entries: [WindowUseOrder.Entry], frontToBack: [CGWindowID]) -> [Int] {
            WindowUseOrder.order(entries, windowHistory: history, appHistory: [], frontToBack: frontToBack)
        }
        func rank(of pid: pid_t) -> Int { Int(pid) }
    }

    static func run(_ suite: TestSuite) {
        defer {
            Enumerator.raw = []
            Enumerator.answers = [:]
            Bridge.idListAvailable = true
            Bridge.memberships = [:]
            Bridge.windowServerTags = [:]
            Bridge.windowQuery = Bridge.windowServer
            Bridge.getWindowTags = nil
            Bridge.orderedOut = []
            Bridge.hiddenWithApp = nil
            Bridge.parents = [:]
            Bridge.minimized = []
            Resolver.titles = [:]
            Resolver.lookups = []
            Resolver.titleReads = []
            Resolver.titleReadDuration = 0
            Resolver.lookupDuration = 0
            Resolver.overlays = []
            Resolver.overlayReads = []
            Resolver.lookupBudgets = []
            Enumerator.dockSnapshot = nil
            Clock.processInfo.systemUptime = 0
            Preferences.standard.values = [:]
        }
        let frame = CGRect(x: 0, y: 0, width: 900, height: 600)
        let apps = (1...6).map { id in
            Enumerator.AppSnapshot(pid: pid_t(id), bundleIdentifier: "test.app.\(id)",
                                   localizedName: "App \(id)", activationPolicy: .regular, isHidden: false,
                                   bundlePath: nil, executablePath: nil)
        }
        let snapshot = Enumerator.Snapshot(accessibilityGranted: true, runningApps: apps,
                                            ownWindowTitles: [:], screenFrames: [frame], displayIDsByUUID: [:])
        // Current desktop, another ordinary desktop, and a native fullscreen
        // Space. The ordinary sibling deliberately fills the screen too.
        Bridge.memberships = [1: [1], 2: [2], 3: [3], 4: [3], 5: [2], 6: [2]]
        Enumerator.raw = (1...3).map { id -> [String: Any] in
            let bounds = ["X": 0, "Y": 0, "Width": id == 1 ? 600 : 900, "Height": id == 1 ? 400 : 600]
            return [kCGWindowNumber as String: NSNumber(value: id),
             kCGWindowOwnerPID as String: NSNumber(value: id),
             kCGWindowLayer as String: NSNumber(value: 0),
             kCGWindowBounds as String: bounds,
             kCGWindowIsOnscreen as String: NSNumber(value: id == 1),
             kCGWindowAlpha as String: NSNumber(value: 1),
             kCGWindowName as String: "Window \(id)"]
        }
        // AX-only fullscreen and ordinary siblings exercise the second pass.
        // App 6 has an AX fullscreen flag while topology still says desktop.
        for id: CGWindowID in [1, 2, 4, 5, 6] {
            let window = Enumerator.AccessibilityWindowSnapshot(
                title: "Window \(id)", frame: id == 1 ? CGRect(x: 0, y: 0, width: 600, height: 400) : frame,
                isMinimized: id == 5, isFullscreen: id != 1, isNativeFullscreen: id == 4 || id == 6)
            Enumerator.answers[pid_t(id)] = .init(ordered: [(id, window)], byID: [id: window])
        }
        // The browser's hidden fullscreen window can be missing from AX.
        Enumerator.answers[3] = .init(ordered: [], byID: [:])

        func enumerate(currentSpaceOnly: Bool, showFullscreen: Bool = true, groupByApp: Bool = false,
                       appRules: [String: SwitcherAppRule] = [:],
                       windowlessApps: String = "off") -> Enumerator.WindowList {
            Preferences.standard.values = [DefaultsKey.switcherCurrentSpaceOnly: currentSpaceOnly,
                                            DefaultsKey.switcherShowFullscreenWindows: showFullscreen,
                                            DefaultsKey.switcherWindowlessApps: windowlessApps,
                                            DefaultsKey.switcherAppRules: SwitcherAppRule.storedValue(appRules)]
            return Enumerator.enumerateSwitcherWindows(groupByApp: groupByApp,
                                                        preservingGroupedWindows: false, snapshot: snapshot)
        }
        let scoped = enumerate(currentSpaceOnly: true)
        suite.expect(Set(scoped.items.compactMap(\.windowID)) == [1, 3, 4, 6],
                     "current-desktop mode retains native fullscreen windows from both enumeration passes")
        let fullscreenTargets = scoped.items.filter { [3, 4, 6].contains($0.windowID) }
        suite.expect(fullscreenTargets.count == 3 && fullscreenTargets.allSatisfy(\.isOnHiddenSpace)
                        && scoped.items.contains { $0.windowID == 3 && $0.isFullscreen },
                     "fullscreen targets keep their desktop-travel metadata even when AX omits them")
        suite.expect(!scoped.items.contains { $0.windowID == 2 || $0.windowID == 5 },
                     "a screen-sized ordinary window on another desktop does not bypass desktop scope")
        suite.expect(enumerate(currentSpaceOnly: true, showFullscreen: false).items.compactMap(\.windowID) == [1],
                     "hiding fullscreen windows retains the current-desktop ordinary window")
        let hiddenApps = enumerate(currentSpaceOnly: true, appRules: ["test.app.3": .hidden, "test.app.4": .hidden])
        suite.expect(Set(hiddenApps.items.compactMap(\.windowID)) == [1, 6],
                     "fullscreen scope does not override app exclusions in either enumeration pass")
        suite.expect(Set(enumerate(currentSpaceOnly: false).items.compactMap(\.windowID)) == [1, 2, 3, 4, 5, 6],
                     "all-desktop enumeration retains ordinary and fullscreen windows")
        suite.expect(Set(enumerate(currentSpaceOnly: true, groupByApp: true).items.compactMap(\.windowID)) == [1, 3, 4, 6],
                     "one entry per app keeps a fullscreen window for an app with no window on this desktop")
        let dock = Enumerator.listWindows(filterPID: 3, maximumCount: 12, windowlessApps: .off,
                                          appRules: [:], groupByApp: false, minimizedPlacement: .normal,
                                          treatHiddenAppsLikeMinimized: false, showFullscreenWindows: true,
                                          preservingGroupedWindows: false, currentSpaceOnly: true,
                                          marksHiddenSpaces: false, snapshot: snapshot)
        suite.expect(dock.items.isEmpty,
                     "Dock Preview keeps its independent strict current-desktop scope")
        Preferences.standard.values[DefaultsKey.switcherCurrentSpaceOnly] = true
        suite.expect(Enumerator.listWindowsForCommandBar(snapshot: snapshot).compactMap(\.windowID) == [1],
                     "Command Bar keeps its existing current-desktop scope")
        // Without Screen Recording the window server titles no window, and
        // Accessibility leaves the browser's window on another desktop out of
        // its list, so the window showed only its app's name. Its remote
        // element supplies the title, looked up once for the app; a window
        // the app's list describes keeps that title without a lookup.
        let screenRecordingTitles = Enumerator.raw
        Enumerator.raw = Enumerator.raw.map { $0.filter { $0.key != kCGWindowName as String } }
        Resolver.titles = [3: "Pull requests"]
        let untitled = enumerate(currentSpaceOnly: false).items
        suite.expect(untitled.first { $0.windowID == 3 }?.title == "Pull requests" && Resolver.lookups == [3],
                     "a window on another desktop takes its title from its remote element, found \(Resolver.lookups)")
        suite.expect(untitled.first { $0.windowID == 2 }?.title == "Window 2",
                     "a window on another desktop that Accessibility describes keeps that title")
        let untitledRaw = Enumerator.raw
        var sibling = Enumerator.raw.first { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == 3 }!
        sibling[kCGWindowNumber as String] = NSNumber(value: 7)
        Enumerator.raw.append(sibling)
        Bridge.memberships[7] = [3]
        Resolver.titles[7] = "Second tab"
        Resolver.lookups = []
        suite.expect(enumerate(currentSpaceOnly: false).items.first { $0.windowID == 7 }?.title == "Second tab"
                     && Resolver.lookups == [3], "hidden siblings share one remote lookup per app")
        var otherAppWindow = sibling
        otherAppWindow[kCGWindowNumber as String] = NSNumber(value: 8)
        otherAppWindow[kCGWindowOwnerPID as String] = NSNumber(value: 2)
        Enumerator.raw.append(otherAppWindow)
        Bridge.memberships[8] = [3]
        Resolver.titles[8] = "Another app"
        Resolver.lookups = []
        Resolver.titleReads = []
        Resolver.lookupDuration = Resolver.remoteLookupBudget
        _ = enumerate(currentSpaceOnly: false)
        suite.expect(Resolver.titleReads.isEmpty && Resolver.lookups == [3],
                     "an exhausted remote budget skips title reads and the next app's lookup")
        Resolver.lookupDuration = 0
        Resolver.titleReadDuration = Resolver.remoteLookupBudget
        Resolver.titleReads = []
        Resolver.lookups = []
        _ = enumerate(currentSpaceOnly: false)
        suite.expect(Resolver.titleReads.count == 1 && Resolver.lookups == [3],
                     "a slow title read consumes the shared budget before the next title or app")
        Resolver.titleReadDuration = 0
        Enumerator.raw = untitledRaw
        Bridge.memberships.removeValue(forKey: 7)
        Bridge.memberships.removeValue(forKey: 8)
        Resolver.titles = [:]
        Resolver.lookups = []
        suite.expect(enumerate(currentSpaceOnly: false).items.first { $0.windowID == 3 }?.title == "",
                     "a window whose element cannot be found stays untitled, so it shows its app's name as before")
        Enumerator.raw = screenRecordingTitles
        Resolver.lookups = []
        _ = enumerate(currentSpaceOnly: false)
        suite.expect(Resolver.lookups.isEmpty, "with Screen Recording titles nothing is looked up")

        Bridge.windowServerTags = [3: 1 << 18]
        suite.expect(!enumerate(currentSpaceOnly: true).items.contains { $0.windowID == 3 },
                     "an unmatched cycle-excluded fullscreen helper stays out")

        // App 1 also plays a fullscreen video on another desktop. With one
        // entry per app, its window here must stay the entry to pick.
        Bridge.windowServerTags = [:]
        Bridge.memberships = [7: [1], 8: [3]]
        func browser(_ order: [CGWindowID], minimized: Bool = false) {
            Enumerator.raw = order.map { id -> [String: Any] in
                let bounds = ["X": 0, "Y": 0, "Width": id == 7 ? 600 : 900, "Height": id == 7 ? 400 : 600]
                return [kCGWindowNumber as String: NSNumber(value: id),
                 kCGWindowOwnerPID as String: NSNumber(value: 1),
                 kCGWindowLayer as String: NSNumber(value: 0),
                 kCGWindowBounds as String: bounds,
                 kCGWindowIsOnscreen as String: NSNumber(value: id == 7 && !minimized),
                 kCGWindowAlpha as String: NSNumber(value: 1),
                 kCGWindowName as String: "Window \(id)"]
            }
            let local = Enumerator.AccessibilityWindowSnapshot(
                title: "Window 7", frame: CGRect(x: 0, y: 0, width: 600, height: 400),
                isMinimized: minimized, isFullscreen: false, isNativeFullscreen: false)
            let video = Enumerator.AccessibilityWindowSnapshot(
                title: "Window 8", frame: frame, isMinimized: false, isFullscreen: true, isNativeFullscreen: true)
            Enumerator.answers = [1: .init(ordered: [(id: CGWindowID(7), snapshot: local),
                                                    (id: CGWindowID(8), snapshot: video)],
                                           byID: [7: local, 8: video])]
        }
        func representative(currentSpaceOnly: Bool) -> [CGWindowID] {
            enumerate(currentSpaceOnly: currentSpaceOnly, groupByApp: true).items.compactMap(\.windowID)
        }
        browser([7, 8])
        suite.expect(representative(currentSpaceOnly: true) == [7],
                     "one entry per app keeps the window here over a later fullscreen window on another desktop")
        suite.expect(representative(currentSpaceOnly: false) == [8],
                     "all-desktop grouping still prefers the app's fullscreen window")
        browser([8, 7], minimized: true)
        suite.expect(representative(currentSpaceOnly: true) == [7],
                     "a minimized window here replaces a fullscreen window from another desktop as the app's entry")
        suite.expect(enumerate(currentSpaceOnly: true).items.compactMap(\.windowID) == [8, 7],
                     "without grouping both windows of the app stay listed")

        // MARK: Windows a hidden app had closed (issues #512 and #2628)

        // A hidden app's windows here (30) and on another desktop (33), beside
        // a window it closed before hiding (31), an untitled helper it keeps
        // off screen (32) and a window it closed on the other desktop (34).
        // Each keeps its desktop and is ordered out. Accessibility lists only
        // the window here; the window server tags the two it hid.
        let hiddenApp = Enumerator.AppSnapshot(pid: 9, bundleIdentifier: "test.app.9",
                                               localizedName: "App 9", activationPolicy: .regular, isHidden: true,
                                               bundlePath: nil, executablePath: nil)
        let hiddenSnapshot = Enumerator.Snapshot(accessibilityGranted: true, runningApps: [hiddenApp],
                                                 ownWindowTitles: [:], screenFrames: [frame], displayIDsByUUID: [:])
        let windowFrame = CGRect(x: 0, y: 0, width: 600, height: 400)
        Bridge.memberships = [30: [1], 31: [1], 32: [1], 33: [2], 34: [2]]
        Bridge.orderedOut = [30, 31, 32, 33, 34]
        Enumerator.raw = (30...34).map { id -> [String: Any] in
            var info: [String: Any] = [kCGWindowNumber as String: NSNumber(value: id),
                                       kCGWindowOwnerPID as String: NSNumber(value: 9),
                                       kCGWindowLayer as String: NSNumber(value: 0),
                                       kCGWindowBounds as String: ["X": 0, "Y": 0, "Width": 600, "Height": 400],
                                       kCGWindowIsOnscreen as String: NSNumber(value: false),
                                       kCGWindowAlpha as String: NSNumber(value: 1)]
            if id != 32 { info[kCGWindowName as String] = "Window \(id)" }
            return info
        }
        let hiddenHere = Enumerator.AccessibilityWindowSnapshot(
            title: "Window 30", frame: windowFrame, isMinimized: false, isFullscreen: false, isNativeFullscreen: false)
        Enumerator.answers = [9: .init(ordered: [(id: CGWindowID(30), snapshot: hiddenHere)], byID: [30: hiddenHere])]
        func hiddenAppItems() -> [SwitcherItem] {
            Preferences.standard.values = [DefaultsKey.switcherWindowlessApps: "off"]
            return Enumerator.enumerateSwitcherWindows(groupByApp: false, preservingGroupedWindows: false,
                                                       snapshot: hiddenSnapshot).items
        }
        Bridge.hiddenWithApp = [30, 33]
        let hiddenItems = hiddenAppItems()
        suite.expect(Set(hiddenItems.compactMap(\.windowID)) == [30, 33] && hiddenItems.allSatisfy(\.isAppHidden),
                     "a hidden app lists the windows it hid, here and on another desktop, but none it had closed")
        Bridge.hiddenWithApp = nil
        suite.expect(Set(hiddenAppItems().compactMap(\.windowID)) == [30, 31, 32, 33, 34],
                     "without the window server's answer a hidden app keeps every surface on a desktop, as before")

        // MARK: Another app's surface kept out of window cycling

        // A browser window here (40) and its untitled auxiliary surface (41),
        // parked on another desktop and still ordered in. Accessibility does
        // not describe the surface, and the window server tags it like
        // Safari's 517×132 surface on macOS 27.2.
        func windowTags(_ bits: [UInt64]) -> UInt64 { bits.reduce(0) { $0 | 1 << $1 } }
        let browserWindow = Enumerator.AccessibilityWindowSnapshot(
            title: "Window 40", frame: windowFrame, isMinimized: false, isFullscreen: false, isNativeFullscreen: false)
        func surfaceBeside(_ windowIDs: [CGWindowID], described: [CGWindowID], unanswered: Set<CGWindowID> = []) {
            Enumerator.raw = windowIDs.map { id -> [String: Any] in
                var info: [String: Any] = [kCGWindowNumber as String: NSNumber(value: id),
                                           kCGWindowOwnerPID as String: NSNumber(value: 1),
                                           kCGWindowLayer as String: NSNumber(value: 0),
                                           kCGWindowBounds as String: id == 40
                                               ? ["X": 0, "Y": 0, "Width": 600, "Height": 400]
                                               : ["X": 0, "Y": 0, "Width": 517, "Height": 132],
                                           kCGWindowIsOnscreen as String: NSNumber(value: id == 40),
                                           kCGWindowAlpha as String: NSNumber(value: 1)]
                if id == 40 { info[kCGWindowName as String] = "Window 40" }
                return info
            }
            let windows = described.map { (id: $0, snapshot: browserWindow) }
            Enumerator.answers = [1: .init(ordered: windows,
                                           byID: Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0.snapshot) }),
                                           unansweredIDs: unanswered)]
        }
        func listed(windowlessApps: String = "off") -> [SwitcherItem] {
            enumerate(currentSpaceOnly: false, windowlessApps: windowlessApps).items
        }
        Bridge.memberships = [40: [1], 41: [2]]
        Bridge.windowServerTags = [40: windowTags([0, 9, 13, 19, 22, 32, 45]), 41: windowTags([0, 18, 19, 30, 32])]
        surfaceBeside([40, 41], described: [40])
        suite.expect(listed().compactMap(\.windowID) == [40],
                     "another app's surface kept out of window cycling stays out of the switcher")
        surfaceBeside([40, 41], described: [40], unanswered: [41])
        suite.expect(listed().compactMap(\.windowID) == [40],
                     "the surface stays out when its Accessibility read times out")
        surfaceBeside([41], described: [], unanswered: [41])
        let busy = listed(windowlessApps: "all")
        suite.expect(busy.count == 1 && busy[0].windowID == nil && busy[0].pid == 1,
                     "a busy app whose only timed-out window is that surface keeps its app entry")
        surfaceBeside([40, 41], described: [40])
        Bridge.windowServerTags[41] = windowTags([0, 19, 30, 32])
        suite.expect(listed().compactMap(\.windowID) == [40, 41],
                     "the same surface without the flag is listed as a window on another desktop")
        // AX identified one watermark and omitted another window on that desktop.
        // Neither surface has a cycling exclusion from the window server.
        Bridge.memberships[42] = [2]
        surfaceBeside([40, 41, 42], described: [40])
        Enumerator.answers[1]?.rejectedWindowIDs = [41]
        Enumerator.answers[1]?.overlayWindowIDs = [41]
        for unresolvedTimeout in [false, true] {
            Enumerator.answers[1]?.everyWindowUnanswered = unresolvedTimeout
            suite.expect(Set(listed().compactMap(\.windowID)) == [40, 42],
                         "the switcher retains another desktop's window and vetoes its confirmed watermark, even after a timeout")
        }
        // Finder answered with an empty window list while both of its windows
        // were on screen on this desktop. Only the focused one resolved.
        Bridge.memberships[41] = [1]
        surfaceBeside([40, 41], described: [40])
        Enumerator.raw = Enumerator.raw.map {
            $0.merging([kCGWindowIsOnscreen as String: NSNumber(value: true)]) { _, new in new }
        }
        suite.expect(listed().compactMap(\.windowID) == [40],
                     "a list that names a window still vetoes an unmatched surface on this desktop")
        Enumerator.answers[1]?.listIsEmpty = true
        suite.expect(Set(listed().compactMap(\.windowID)) == [40, 41],
                     "an empty list beside a real focused window keeps the app's other visible window")
        Enumerator.answers[1]?.rejectedWindowIDs = [41]
        suite.expect(listed().compactMap(\.windowID) == [40],
                     "a window the app described as ineligible stays out beside an empty list")
        Enumerator.answers[1]?.rejectedWindowIDs = []
        Bridge.parents = [41: 40]
        suite.expect(listed().compactMap(\.windowID) == [40],
                     "a popover attached to the focused window stays out beside an empty list")
        Bridge.parents = [:]
        // Off screen, only the window server's minimized tag tells a window
        // in the Dock from one that was closed.
        surfaceBeside([40, 41], described: [40])
        Bridge.orderedOut = [41]
        Bridge.minimized = [41]
        suite.expect(listed().compactMap(\.windowID) == [40],
                     "a list that names a window still vetoes an unmatched minimized surface")
        Enumerator.answers[1]?.listIsEmpty = true
        let minimized = listed()
        suite.expect(Set(minimized.compactMap(\.windowID)) == [40, 41]
                        && minimized.first { $0.windowID == 41 }?.isMinimized == true
                        && minimized.first { $0.windowID == 40 }?.isMinimized == false,
                     "an empty list keeps the app's untitled minimized window and marks it minimized")
        Preferences.standard.values[DefaultsKey.switcherMinimizedPlacement] = "hidden"
        let withoutMinimized = Enumerator.enumerateSwitcherWindows(groupByApp: false, preservingGroupedWindows: false,
                                                                   snapshot: snapshot)
        suite.expect(withoutMinimized.items.compactMap(\.windowID) == [40],
                     "hiding minimized windows also hides one the empty list left out")
        Preferences.standard.values[DefaultsKey.switcherMinimizedPlacement] = nil
        for state in [Set<CGWindowID>(), nil] {
            Bridge.minimized = state
            suite.expect(listed().compactMap(\.windowID) == [40],
                         "an empty list does not bring back a closed window, nor one with an unknown state")
        }
        // With every window in the Dock the app has no main or focused window.
        surfaceBeside([41], described: [])
        Enumerator.answers[1]?.listIsEmpty = true
        Bridge.minimized = [41]
        suite.expect(listed().map(\.windowID) == [41] && listed().allSatisfy(\.isMinimized),
                     "an empty list keeps the only window of an app when it is minimized")
        Bridge.minimized = []
        suite.expect(listed().isEmpty, "an empty list still vetoes the closed window of a windowless app")
        Enumerator.raw = Enumerator.raw.map {
            $0.merging([kCGWindowIsOnscreen as String: NSNumber(value: true)]) { _, new in new }
        }
        suite.expect(listed().isEmpty,
                     "an empty list without a main or focused window still vetoes a visible surface")
        Bridge.orderedOut = []
        Bridge.memberships[41] = [2]
        surfaceBeside([40, 41], described: [40])
        Bridge.windowServerTags[41] = windowTags([0, 18, 19, 30, 32])
        Bridge.windowQuery = nil
        suite.expect(listed().compactMap(\.windowID) == [40, 41],
                     "without the window query the surface is not hidden on a guess")
        // Where the batched query gives no answer, as it may before
        // macOS 27, the per-window read still keeps the surface out.
        Bridge.getWindowTags = { _, id, tags, _ in
            let value = Bridge.windowServerTags[id] ?? 0
            tags[0] = UInt32(truncatingIfNeeded: value)
            tags[1] = UInt32(truncatingIfNeeded: value >> 32)
            return .success
        }
        suite.expect(listed().compactMap(\.windowID) == [40],
                     "without the window query the per-window read keeps the surface out of the switcher")
        Bridge.windowQuery = Bridge.WindowQuery(
            query: { _, _, _ in Unmanaged.passRetained(Bridge.Answer([]) as AnyObject) },
            windows: Bridge.windowServer.windows, advance: Bridge.windowServer.advance,
            windowID: Bridge.windowServer.windowID, tags: Bridge.windowServer.tags)
        suite.expect(listed().compactMap(\.windowID) == [40],
                     "a window query that leaves the surface out of its answer falls back to the per-window read")
        Bridge.getWindowTags = { _, _, _, _ in .success }
        suite.expect(listed().compactMap(\.windowID) == [40, 41],
                     "a per-window read of zeros, as macOS 27 gives for other apps, hides nothing")
        watermarkOverlayChecks(suite)
        windowlessCapChecks(suite)
    }

    /// A messaging client lays a click-through watermark over its windows
    /// (issues #4428 and #4959): a workspace (50) and a recorder (52), each
    /// under an overlay of its own (51 and 53). All four sit at the normal
    /// level and the overlays are named WatermarkWidget.
    private static func watermarkOverlayChecks(_ suite: TestSuite) {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        func use(hidden: Bool = false) {
            let apps = [(pid_t(20), "com.electron.lark"), (pid_t(21), "com.example.player")].map { pid, bundle in
                Enumerator.AppSnapshot(pid: pid, bundleIdentifier: bundle, localizedName: "App \(pid)",
                                       activationPolicy: .regular, isHidden: hidden, bundlePath: nil, executablePath: nil)
            }
            Enumerator.dockSnapshot = Enumerator.Snapshot(accessibilityGranted: true, runningApps: apps,
                                                         ownWindowTitles: [:], screenFrames: [screen],
                                                         displayIDsByUUID: [:])
        }
        func rows(_ ids: [CGWindowID] = [50, 51, 52, 53], owner: pid_t = 20, onScreen: Bool = false,
                  titles: [CGWindowID: String]? = nil) -> [[String: Any]] {
            ids.map { id in
                var info: [String: Any] = [
                    kCGWindowNumber as String: NSNumber(value: id),
                    kCGWindowOwnerPID as String: NSNumber(value: owner),
                    kCGWindowLayer as String: NSNumber(value: 0),
                    kCGWindowBounds as String: id < 52 ? ["X": 0, "Y": 30, "Width": 1920, "Height": 1050]
                                                       : ["X": 200, "Y": 200, "Width": 480, "Height": 320],
                    kCGWindowIsOnscreen as String: NSNumber(value: onScreen),
                    kCGWindowAlpha as String: NSNumber(value: 1)]
                if let title = titles?[id] { info[kCGWindowName as String] = title }
                return info
            }
        }
        let named: [CGWindowID: String] = [50: "Window 50", 51: "WatermarkWidget",
                                           52: "Window 52", 53: "WatermarkWidget"]
        func described(_ ids: [CGWindowID]) -> Enumerator.AccessibilityWindowSnapshotList {
            let windows = ids.map { id in
                (id: id, snapshot: Enumerator.AccessibilityWindowSnapshot(
                    title: "Window \(id)", frame: CGRect(x: 0, y: 30, width: 1920, height: 1050),
                    isMinimized: false, isFullscreen: false, isNativeFullscreen: false))
            }
            return .init(ordered: windows, byID: Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0.snapshot) }))
        }
        func dock(_ pid: pid_t = 20) -> [CGWindowID] {
            Resolver.lookups = []
            Resolver.overlayReads = []
            Resolver.lookupBudgets = []
            return Enumerator.listWindowsForDockPreview(for: pid).compactMap(\.windowID).sorted()
        }
        func switcher() -> [CGWindowID] {
            Preferences.standard.values = [DefaultsKey.switcherWindowlessApps: "off"]
            defer { Preferences.standard.values = [:] }
            return Enumerator.enumerateSwitcherWindows(groupByApp: false, preservingGroupedWindows: false,
                                                       snapshot: Enumerator.dockSnapshot!)
                .items.compactMap(\.windowID).sorted()
        }
        func park(on space: UInt64) {
            Bridge.memberships = [50: [space], 51: [space], 52: [space], 53: [space]]
        }
        Preferences.standard.values = [:]
        Bridge.windowServerTags = [:]
        Bridge.windowQuery = Bridge.windowServer
        Bridge.getWindowTags = nil
        Bridge.orderedOut = []
        Bridge.hiddenWithApp = nil
        use()

        // On the desktop in view the app lists all four, and its own answer
        // names the overlays.
        park(on: 1)
        Enumerator.raw = rows(onScreen: true, titles: named)
        Enumerator.answers = [20: described([50, 52])]
        Enumerator.answers[20]?.rejectedWindowIDs = [51, 53]
        Enumerator.answers[20]?.overlayWindowIDs = [51, 53]
        suite.expect(dock() == [50, 52] && Resolver.lookups.isEmpty && Resolver.overlayReads.isEmpty,
                     "Dock Preview leaves out the overlays the app's own list names, with no lookup")

        // Parked on another desktop, the app lists none of the four. Each
        // overlay's own element still reads as one.
        park(on: 2)
        Enumerator.raw = rows(titles: named)
        Enumerator.answers = [20: described([])]
        Resolver.titles = named
        Resolver.overlays = [51, 53]
        suite.expect(dock() == [50, 52] && Resolver.lookups == [20] && Resolver.overlayReads == [51, 53],
                     "Dock Preview leaves out the watermark of windows parked on another desktop")
        suite.expect(switcher() == [50, 52], "the switcher leaves out the same parked watermark")
        park(on: 3)
        suite.expect(dock() == [50, 52], "the watermark over a full-screen window on its own Space leaves too")
        park(on: 2)

        // Without Screen Recording the title comes from the same element, so
        // the app is still looked up once.
        Enumerator.raw = rows()
        suite.expect(dock() == [50, 52] && Resolver.lookups == [20],
                     "a watermark titled through its element is read without a second lookup")
        Enumerator.raw = rows(titles: named)

        // A hidden app lists its windows here. An overlay it leaves out still
        // counts as hidden with the app.
        use(hidden: true)
        park(on: 1)
        Bridge.orderedOut = [50, 51, 52, 53]
        Bridge.hiddenWithApp = [50, 51, 52, 53]
        Enumerator.answers = [20: described([50, 52])]
        suite.expect(dock() == [50, 52], "a hidden app's unlisted watermark stays out of its preview")
        use()
        park(on: 2)
        Bridge.orderedOut = []
        Bridge.hiddenWithApp = nil
        Enumerator.answers = [20: described([])]

        // Real windows stay, whatever they are called.
        Resolver.overlays = []
        suite.expect(dock() == [50, 51, 52, 53] && Resolver.overlayReads == [51, 53],
                     "a window with the overlay's title whose own element reads as a real window stays")
        Resolver.overlays = [51, 53]
        Enumerator.raw = rows(titles: [50: "Window 50", 52: "Window 52", 53: "Player"])
        Resolver.titles = [50: "Window 50", 52: "Window 52", 53: "Player"]
        suite.expect(dock() == [50, 51, 52, 53] && Resolver.overlayReads.isEmpty,
                     "an untitled window and a window with another title are never read as overlays")
        Enumerator.raw = rows(titles: named)
        Resolver.titles = named
        Enumerator.raw = rows([51, 53], titles: named)
        suite.expect(dock() == [51, 53], "a surface stays selectable when its app offers no other window")
        Enumerator.raw = rows(titles: named)
        Enumerator.answers[20]?.appNamedWindowIDs = [51]
        suite.expect(dock() == [50, 51, 52] && Resolver.overlayReads == [53],
                     "the window the app names as its main or focused window is never read as an overlay")
        Enumerator.answers[20]?.appNamedWindowIDs = []

        // Only a surface the app answered about and left out is read. A
        // window its list describes keeps that verdict, and neither a window
        // whose read timed out nor an app that gave no answer is asked again.
        Enumerator.answers = [20: described([51])]
        suite.expect(dock() == [50, 51, 52] && Resolver.overlayReads == [53],
                     "a window the app's own list describes is not read a second time")
        Enumerator.answers = [20: described([])]
        Enumerator.answers[20]?.unansweredIDs = [51, 53]
        suite.expect(dock() == [50, 51, 52, 53] && Resolver.lookups.isEmpty && Resolver.overlayReads.isEmpty,
                     "a window whose read timed out in the app's list is not judged by a second read")
        Enumerator.answers = [:]
        suite.expect(dock() == [50, 51, 52, 53] && Resolver.lookups.isEmpty && Resolver.overlayReads.isEmpty,
                     "an app that gave no Accessibility answer is not asked again")
        Enumerator.answers = [20: described([])]

        Resolver.titles[51] = nil
        suite.expect(dock() == [50, 51, 52], "a surface whose element cannot be found stays listed")
        Resolver.titles = named
        Resolver.lookupDuration = Resolver.remoteLookupBudget
        suite.expect(dock() == [50, 51, 52, 53] && Resolver.overlayReads.isEmpty,
                     "an exhausted lookup budget hides nothing")
        Resolver.lookupDuration = Resolver.remoteLookupBudget * 2 / 3
        suite.expect(dock() == [50, 52],
                     "a lookup that ran to its own limit leaves time to read what it found")
        suite.expect(Resolver.lookupBudgets.count == 1
                        && abs(Resolver.lookupBudgets[0] - Resolver.remoteLookupBudget * 2 / 3) < 1e-9,
                     "the overlay lookup is handed two thirds of the budget, and the reads keep the rest")
        Resolver.lookupDuration = 0
        Enumerator.raw = rows(owner: 21, titles: named)
        Enumerator.answers = [21: described([])]
        suite.expect(dock(21) == [50, 51, 52, 53] && Resolver.lookups.isEmpty && Resolver.overlayReads.isEmpty,
                     "another app's window with the same title is listed without any lookup")
    }

    private static func windowlessCapChecks(_ suite: TestSuite) {
        let frame = CGRect(x: 0, y: 0, width: 600, height: 400)
        let apps = (1...40).map { id in
            Enumerator.AppSnapshot(pid: pid_t(id), bundleIdentifier: "test.app.\(id)",
                                   localizedName: "App \(id)", activationPolicy: .regular, isHidden: false,
                                   bundlePath: nil, executablePath: nil)
        }
        let snapshot = Enumerator.Snapshot(accessibilityGranted: true, runningApps: apps,
                                            ownWindowTitles: [:], screenFrames: [frame], displayIDsByUUID: [:])
        Bridge.memberships = [:]
        Bridge.orderedOut = []
        Bridge.windowServerTags = [:]
        Bridge.windowQuery = Bridge.windowServer
        Bridge.getWindowTags = nil
        Enumerator.raw = (1...40).map { id in
            [kCGWindowNumber as String: NSNumber(value: id),
             kCGWindowOwnerPID as String: NSNumber(value: 1),
             kCGWindowLayer as String: NSNumber(value: 0),
             kCGWindowBounds as String: ["X": 0, "Y": 0, "Width": 600, "Height": 400],
             kCGWindowIsOnscreen as String: NSNumber(value: true),
             kCGWindowAlpha as String: NSNumber(value: 1),
             kCGWindowName as String: "Window \(id)"] as [String: Any]
        }
        let windows = (1...40).map { id in
            (id: CGWindowID(id), snapshot: Enumerator.AccessibilityWindowSnapshot(
                title: "Window \(id)", frame: frame, isMinimized: false,
                isFullscreen: false, isNativeFullscreen: false))
        }
        Enumerator.answers = Dictionary(uniqueKeysWithValues: apps.map {
            ($0.pid, Enumerator.AccessibilityWindowSnapshotList(ordered: [], byID: [:]))
        })
        Enumerator.answers[1] = .init(ordered: windows,
                                      byID: Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0.snapshot) }))
        Preferences.standard.values = [DefaultsKey.switcherWindowlessApps: "all"]
        let regular = Enumerator.enumerateSwitcherWindows(groupByApp: false,
                                                           preservingGroupedWindows: false, snapshot: snapshot)
        suite.expect(regular.items.count == 48 && regular.items.contains(where: \.isAppEntry),
                     "the existing shortcut still reserves slots for eligible windowless apps")
        let allWindows = Enumerator.enumerateSwitcherWindows(groupByApp: false,
                                                              preservingGroupedWindows: false,
                                                              snapshot: snapshot, windowsOnly: true)
        suite.expect(allWindows.items.compactMap(\.windowID) == (1...40).map(CGWindowID.init),
                     "all windows excludes windowless apps before capping so they cannot displace real windows")
        suite.expect(allWindows.sourceItems.allSatisfy { !$0.isAppEntry },
                     "an all-windows session resolves its source from real windows too")
    }
}
