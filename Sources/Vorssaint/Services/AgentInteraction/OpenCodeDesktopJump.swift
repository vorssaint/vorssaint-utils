// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import os.log

/// OpenCode Desktop 1.3.x exposes existing chats as sidebar links. Its public
/// opencode:// handler can open projects or create chats, but cannot resume one.
/// See packages/app/src/pages/layout.tsx and layout/sidebar-items.tsx in v1.3.13.
enum OpenCodeDesktopJump {
    static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint", category: "OpenCodeFocus")
    static let bundleID = "ai.opencode.desktop"
    private static let queue = DispatchQueue(label: "com.vorssaint.opencode-focus", qos: .userInitiated)

    static func validID(_ value: String) -> Bool {
        value.hasPrefix("ses_") && (5...256).contains(value.utf8.count) && value.utf8.dropFirst(4).allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        }
    }

    private static func localDocument(_ url: URL) -> Bool {
        url.scheme == "tauri" && url.host == "localhost" && url.user == nil && url.password == nil && url.port == nil
    }

    static func sessionID(_ url: URL?) -> String? {
        guard let url, localDocument(url), let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let parts = components.percentEncodedPath.components(separatedBy: "/")
        guard parts.count == 4, parts[0].isEmpty, !parts[1].isEmpty,
              parts[1].utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
              parts[2] == "session", validID(parts[3]) else { return nil }
        return parts[3]
    }

    static func uniqueTarget<T>(documents: [T], links: [T]) -> T? {
        let matches = documents.isEmpty ? links : documents
        return matches.count == 1 ? matches.first : nil
    }

    private struct Target {
        let app: NSRunningApplication
        let window: AXUIElement
        let webArea: AXUIElement
        let link: AXUIElement?
    }

    private static func attribute(_ node: AXUIElement, _ key: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else { return nil }
        return value
    }

    private static func url(_ node: AXUIElement, _ key: String = "AXURL") -> URL? {
        let value = attribute(node, key)
        return value as? URL ?? (value as? String).flatMap(URL.init(string:))
    }

    private static func attached(_ node: AXUIElement, to ancestor: AXUIElement) -> Bool {
        var element = node
        for _ in 0..<64 {
            if CFEqual(element, ancestor) { return true }
            guard let parent = attribute(element, "AXParent"), CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            element = parent as! AXUIElement
        }
        return false
    }

    // AXWindows may temporarily omit a window on another Space. Keep only
    // window handles; every lookup must read and confirm the current route.
    private static let cacheLock = NSLock()
    private static var seenWindows: [pid_t: [AXUIElement]] = [:]

    /// A window and its WebKit area can publish different attributes. A
    /// simultaneous switch between native sessions is temporarily ambiguous.
    static func documentRoute(area: [URL], window: [URL]) -> URL? {
        let routes = (area + window).filter(localDocument)
        let sessions = routes.compactMap { url -> (String, URL)? in sessionID(url).map { ($0, url) } }
        if let match = sessions.first {
            guard sessions.allSatisfy({ $0.0 == match.0 }) else { return nil }
            return match.1
        }
        return routes.first
    }

    private static func documents(in window: AXUIElement, budget: inout Int, deadline: TimeInterval) -> [(area: AXUIElement, url: URL)]? {
        let windowRoutes = ["AXDocument", "AXURL"].compactMap { url(window, $0) }
        var stack = [window]
        var result: [(AXUIElement, URL)] = []
        var sawArea = false
        while let node = stack.popLast() {
            guard budget > 0, ProcessInfo.processInfo.systemUptime < deadline,
                  let role = attribute(node, "AXRole") as? String else { return nil }
            budget -= 1
            if role == "AXWebArea" {
                sawArea = true
                let areaRoutes = ["AXURL", "AXDocument"].compactMap { url(node, $0) }
                if let route = documentRoute(area: areaRoutes, window: windowRoutes) { result.append((node, route)) }
                continue
            }
            let children = attribute(node, "AXChildren")
            stack.append(contentsOf: children as? [AXUIElement] ?? [])
        }
        // A minimized WKWebView may withdraw its area while its native window
        // still identifies the session. This permits an exact window raise;
        // it supplies no sidebar link and is rechecked after activation.
        if !sawArea, let route = documentRoute(area: [], window: windowRoutes) { result.append((window, route)) }
        return result
    }

    private static func scanDocuments() -> (documents: [(route: URL, target: Target)], complete: Bool) {
        var result: [(URL, Target)] = []
        var budget = 384, complete = true
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        let known = cacheLock.withLock { seenWindows }
        func listApps() -> [NSRunningApplication] {
            var apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == bundleID && !$0.isTerminated }
            for pid in known.keys where !apps.contains(where: { $0.processIdentifier == pid }) {
                if let live = NSRunningApplication(processIdentifier: pid), !live.isTerminated, live.bundleIdentifier == bundleID {
                    apps.append(live)
                }
            }
            return apps
        }
        let apps = Thread.isMainThread ? listApps() : DispatchQueue.main.sync(execute: listApps)
        let active = Set(apps.map(\.processIdentifier))
        cacheLock.withLock { seenWindows = seenWindows.filter { active.contains($0.key) } }
        for app in apps {
            let pid = app.processIdentifier
            let root = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root, 0.15)
            for key in ["AXManualAccessibility", "AXEnhancedUserInterface"] {
                var settable = DarwinBoolean(false)
                if AXUIElementIsAttributeSettable(root, key as CFString, &settable) == .success, settable.boolValue,
                   attribute(root, key) as? Bool != true {
                    AXUIElementSetAttributeValue(root, key as CFString, kCFBooleanTrue)
                }
            }
            let listed = attribute(root, "AXWindows")
            let children = attribute(root, "AXChildren")
            var windows = listed as? [AXUIElement] ?? []
            for key in ["AXFocusedWindow", "AXMainWindow"] {
                if let value = attribute(root, key), CFGetTypeID(value) == AXUIElementGetTypeID() {
                    let window = value as! AXUIElement
                    if !windows.contains(window) { windows.append(window) }
                }
            }
            for child in children as? [AXUIElement] ?? [] where !windows.contains(child) {
                if attribute(child, "AXRole") as? String == "AXWindow" { windows.append(child) }
            }
            for old in known[pid] ?? [] where !windows.contains(old) {
                var role: CFTypeRef?
                let status = AXUIElementCopyAttributeValue(old, kAXRoleAttribute as CFString, &role)
                if status == .invalidUIElement {
                    cacheLock.withLock { seenWindows[pid]?.removeAll { CFEqual($0, old) } }
                } else {
                    windows.append(old)
                }
            }
            if windows.isEmpty { complete = listed != nil && !app.isHidden && complete }
            for window in windows {
                guard let areas = documents(in: window, budget: &budget, deadline: deadline),
                      !areas.isEmpty else { complete = false; continue }
                if areas.allSatisfy({ CFEqual($0.area, window) }) { complete = false }
                cacheLock.withLock {
                    if !(seenWindows[pid] ?? []).contains(window), (seenWindows[pid]?.count ?? 0) < 32 {
                        seenWindows[pid, default: []].append(window)
                    }
                }
                for (area, route) in areas {
                    result.append((route, Target(app: app, window: window, webArea: area, link: nil)))
                }
            }
        }
        return (result, complete)
    }

    static func openedDocuments() -> (ids: Set<String>, complete: Bool) {
        guard AXIsProcessTrusted() else { return ([], true) }
        let scan = scanDocuments()
        return (Set(scan.documents.compactMap { sessionID($0.route) }), scan.complete)
    }

    private static func target(_ id: String, isCurrent: () -> Bool) -> Target? {
        var scan = scanDocuments()
        if !scan.documents.contains(where: { sessionID($0.route) == id }),
           scan.documents.isEmpty || !scan.complete {
            // A user selected a Desktop chat. A hidden app can defer publishing
            // WebKit's AX tree until activation. Address only its existing PID.
            let retry = DispatchQueue.main.sync {
                let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == bundleID && !$0.isTerminated }
                guard isCurrent(), apps.count == 1, let app = apps.first else { return false }
                if app.isHidden { _ = app.unhide() }
                if !app.isActive {
                    ActivationHandoff.yield(to: app)
                    if !app.activate(from: NSRunningApplication.current, options: []) { _ = app.activate(options: []) }
                }
                return true
            }
            if retry {
                log.info("Requested an existing Desktop process to expose its windows")
                for delay in [0.12, 0.3, 0.5] {
                    Thread.sleep(forTimeInterval: delay)
                    guard DispatchQueue.main.sync(execute: isCurrent) else { return nil }
                    scan = scanDocuments()
                    if scan.documents.contains(where: { sessionID($0.route) == id }) ||
                        (scan.complete && !scan.documents.isEmpty) { break }
                }
            }
        }
        let displayed = scan.documents.filter { sessionID($0.route) == id }.map(\.target)
        log.info("Lookup: local documents \(scan.documents.count), matching documents \(displayed.count), enumeration complete \(scan.complete)")
        if !displayed.isEmpty {
            return uniqueTarget(documents: displayed, links: [])
        }
        guard scan.complete else { return nil }
        // Only search the sidebar if no open document already matches.
        var links: [Target] = [], budget = 1600
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        for (_, page) in scan.documents {
            var stack = [(node: page.webArea, inNavigation: false)]
            while let visit = stack.popLast() {
                guard budget > 0, ProcessInfo.processInfo.systemUptime < deadline else {
                    log.info("Sidebar lookup reached its time or node limit")
                    return nil
                }
                budget -= 1
                let node = visit.node
                guard let role = attribute(node, "AXRole") as? String else { return nil }
                if role == "AXWebArea", !CFEqual(node, page.webArea) { continue }
                if role == "AXLink" {
                    if visit.inNavigation, sessionID(url(node)) == id {
                        links.append(Target(app: page.app, window: page.window, webArea: page.webArea, link: node))
                    }
                    continue
                }
                let landmark = role == "AXGroup" ? attribute(node, "AXSubrole") as? String : nil
                if landmark == "AXLandmarkMain" { continue }
                let inNav = visit.inNavigation || landmark == "AXLandmarkNavigation"
                for child in attribute(node, "AXChildren") as? [AXUIElement] ?? [] { stack.append((child, inNav)) }
            }
        }
        log.info("Sidebar lookup: matching links \(links.count)")
        return uniqueTarget(documents: [], links: links)
    }

    static func open(_ id: String, isCurrent: @escaping () -> Bool, completion: @escaping (Bool) -> Void) {
        queue.async {
            let opened = validID(id) && AXIsProcessTrusted() && target(id, isCurrent: isCurrent).map {
                focus($0, id: id, isCurrent: isCurrent)
            } == true
            log.info("Focus request finished: opened \(opened)")
            DispatchQueue.main.async { completion(opened) }
        }
    }

    private static func focus(_ target: Target, id: String, isCurrent: () -> Bool) -> Bool {
        let app = target.app, window = target.window
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.15)
        func current() -> Bool { !app.isTerminated && DispatchQueue.main.sync(execute: isCurrent) }
        func foreground() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier }
        func focused() -> Bool { attribute(root, "AXFocusedWindow").map { CFEqual($0, window) } == true }
        func displayed() -> Bool {
            var budget = 80
            let areas = documents(in: window, budget: &budget, deadline: ProcessInfo.processInfo.systemUptime + 0.35)
            return areas?.contains { sessionID($0.url) == id } == true
        }
        guard current() else { log.info("Selection expired before activation"); return false }
        if foreground(), focused(), displayed() { return true }
        if attribute(window, "AXMinimized") as? Bool == true {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        let requested = DispatchQueue.main.sync {
            guard isCurrent(), !app.isTerminated else { return false }
            if app.isHidden { _ = app.unhide() }
            if foreground() { return true }
            ActivationHandoff.yield(to: app)
            return app.activate(from: NSRunningApplication.current, options: []) || app.activate(options: [])
        }
        let raised = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        log.info("Activation requested \(requested), AXRaise result \(raised.rawValue), via sidebar \(target.link != nil)")
        let deadline = ProcessInfo.processInfo.systemUptime + 2.5
        var pressed = false
        repeat {
            guard current() else { log.info("Selection expired while confirming"); return false }
            if foreground(), focused() {
                // A WKWebView's AXParent chain may cross process boundaries.
                // Re-read the focused window's current document, including a
                // new web area allocated after a sidebar navigation.
                if displayed() { return true }
                if let link = target.link, !pressed {
                    guard attached(link, to: target.webArea), sessionID(url(link)) == id else {
                        log.info("Sidebar link changed before selection"); return false
                    }
                    let action = AXUIElementPerformAction(link, kAXPressAction as CFString)
                    guard action == .success else { log.info("AXPress failed with \(action.rawValue)"); return false }
                    pressed = true
                }
            }
            Thread.sleep(forTimeInterval: 0.06)
        } while ProcessInfo.processInfo.systemUptime < deadline
        log.info("Confirmation timed out: target app frontmost \(foreground()), target window focused \(focused()), sidebar pressed \(pressed)")
        return false
    }
}
