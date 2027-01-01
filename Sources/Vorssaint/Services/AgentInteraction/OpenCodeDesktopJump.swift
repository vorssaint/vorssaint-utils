// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import os.log

/// v1.3.13 exposes the active Tauri route. In v2.5.1 the Electron shell
/// keeps its own URL and exposes native session routes on titlebar tab links
/// (packages/app/src/shell/titlebar/tab-nav.tsx and shell/routes/session.ts).
enum OpenCodeDesktopJump {
    static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint", category: "OpenCodeFocus")
    static let bundleID = "ai.opencode.desktop"
    private static let queue = DispatchQueue(label: "com.vorssaint.opencode-focus", qos: .userInitiated)

    static func validID(_ value: String) -> Bool {
        value.hasPrefix("ses_") && (5...256).contains(value.utf8.count) && value.utf8.dropFirst(4).allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        }
    }

    private static func isOrigin(_ url: URL, scheme: String, host: String) -> Bool {
        url.scheme == scheme && url.host == host && url.user == nil && url.password == nil && url.port == nil
    }

    private static func localDocument(_ url: URL) -> Bool { isOrigin(url, scheme: "tauri", host: "localhost") }

    static func isElectronShell(_ url: URL) -> Bool {
        guard isOrigin(url, scheme: "oc", host: "renderer"),
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        return parts.percentEncodedPath == "/index.html" && parts.query == nil && parts.fragment == nil
    }

    static func sessionID(_ url: URL?) -> String? {
        guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let parts = components.percentEncodedPath.components(separatedBy: "/")
        if isOrigin(url, scheme: "oc", host: "renderer") {
            // The local embedded server key ("sidecar") encoded by sessionHref.
            guard parts.count == 5, parts.prefix(4).elementsEqual(["", "server", "c2lkZWNhcg", "session"]),
                  components.query == nil, components.fragment == nil, validID(parts[4]) else { return nil }
            return parts[4]
        }
        guard localDocument(url), parts.count == 4, parts[0].isEmpty, !parts[1].isEmpty,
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
        var selected = true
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

    private struct Document {
        let area: AXUIElement
        let url: URL
        var tab: AXUIElement? = nil
        var selected = true
    }

    private static func children(_ node: AXUIElement) -> [AXUIElement] {
        attribute(node, "AXChildren") as? [AXUIElement] ?? []
    }

    /// The Electron shell puts open tabs in its application banner. Follow
    /// neutral wrappers to that landmark, leaving the chat and sidebar alone.
    static func electronTabLinks<Node>(_ area: Node, role: (Node) -> String?, subrole: (Node) -> String?,
                                      children: (Node) -> [Node], url: (Node) -> URL?, current: (Node) -> Bool,
                                      mayVisit: () -> Bool) -> [(node: Node, route: URL, selected: Bool)]? {
        var level = children(area)
        var banner: Node?
        for _ in 0..<4 {
            var next: [Node] = []
            for node in level {
                guard mayVisit() else { return nil }
                guard role(node) == "AXGroup" else { continue }
                switch subrole(node) {
                case "AXLandmarkBanner": banner = node
                case nil: next.append(contentsOf: children(node))
                default: continue
                }
                if banner != nil { break }
            }
            if banner != nil || next.isEmpty { break }
            level = next
        }
        guard let banner else { return nil }
        var tabs: [(Node, URL, Bool)] = []
        var pending = Array(children(banner).reversed())
        while let node = pending.popLast() {
            guard mayVisit() else { return nil }
            switch role(node) {
            case "AXLink":
                if let route = url(node), isOrigin(route, scheme: "oc", host: "renderer"), sessionID(route) != nil {
                    tabs.append((node, route, current(node)))
                } else {
                    pending.append(contentsOf: children(node).reversed())
                }
            case "AXGroup", "AXScrollArea", "AXTabGroup", "AXToolbar", "AXList":
                pending.append(contentsOf: children(node).reversed())
            default: continue
            }
        }
        return tabs
    }

    private static func documents(in window: AXUIElement, budget: inout Int, deadline: TimeInterval) -> [Document]? {
        let windowRoutes = ["AXDocument", "AXURL"].compactMap { url(window, $0) }
        var stack = [window]
        var result: [Document] = []
        var sawArea = false
        while let node = stack.popLast() {
            guard budget > 0, ProcessInfo.processInfo.systemUptime < deadline,
                  let role = attribute(node, "AXRole") as? String else { return nil }
            budget -= 1
            if role == "AXWebArea" {
                sawArea = true
                let areaRoutes = ["AXURL", "AXDocument"].compactMap { url(node, $0) }
                if let renderer = areaRoutes.first(where: isElectronShell) {
                    let tabs = electronTabLinks(node, role: { attribute($0, "AXRole") as? String },
                                                subrole: { attribute($0, "AXSubrole") as? String }, children: children,
                                                url: { url($0) }, current: { attribute($0, "AXARIACurrent") as? String == "page" }) {
                        budget -= 1
                        return budget >= 0 && ProcessInfo.processInfo.systemUptime < deadline
                    }
                    guard let tabs else { return nil }
                    // A loaded home screen has a valid shell even with zero tabs.
                    result.append(Document(area: node, url: renderer, selected: false))
                    result.append(contentsOf: tabs.map { Document(area: node, url: $0.route, tab: $0.node, selected: $0.selected) })
                } else if let route = documentRoute(area: areaRoutes, window: windowRoutes) {
                    result.append(Document(area: node, url: route))
                }
                continue
            }
            stack.append(contentsOf: children(node))
        }
        // A minimized WKWebView may withdraw its area while its native window
        // still identifies the session. This permits an exact window raise;
        // it supplies no sidebar link and is rechecked after activation.
        if !sawArea, let route = documentRoute(area: [], window: windowRoutes) { result.append(Document(area: window, url: route)) }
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
                for document in areas {
                    result.append((document.url, Target(app: app, window: window, webArea: document.area, link: document.tab, selected: document.selected)))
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
        let matched = scan.documents.filter { sessionID($0.route) == id }.map(\.target)
        let displayed = matched.filter(\.selected)
        log.info("Lookup: local documents and tabs \(scan.documents.count), matching routes \(matched.count), matching active documents \(displayed.count), enumeration complete \(scan.complete)")
        if !matched.isEmpty {
            return uniqueTarget(documents: displayed, links: matched)
        }
        guard scan.complete else { return nil }
        // Only search the sidebar if no open document already matches.
        var links: [Target] = [], budget = 1600
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        for (route, page) in scan.documents where localDocument(route) {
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
                    if visit.inNavigation, let linkURL = url(node), localDocument(linkURL), sessionID(linkURL) == id {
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
        func currentDocuments() -> [Document] {
            var budget = 384
            return documents(in: window, budget: &budget, deadline: ProcessInfo.processInfo.systemUptime + 1) ?? []
        }
        func displayed(_ rows: [Document]) -> Bool {
            Set(rows.filter(\.selected).compactMap { sessionID($0.url) }) == [id]
        }
        guard current() else { log.info("Selection expired before activation"); return false }
        if foreground(), focused(), displayed(currentDocuments()) { return true }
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
                let rows = currentDocuments()
                if displayed(rows) { return true }
                if let link = target.link, !pressed {
                    let actionLink: AXUIElement
                    if let route = url(link), isOrigin(route, scheme: "oc", host: "renderer") {
                        // Electron may replace the link between activation and AXPress.
                        // Match the exact tab again in the focused window's titlebar.
                        let matches = rows.filter { sessionID($0.url) == id }.compactMap(\.tab)
                        guard matches.count == 1, let tab = matches.first else { return false }
                        actionLink = tab
                    } else {
                        guard let route = url(link), localDocument(route), sessionID(route) == id,
                              attached(link, to: target.webArea) else { return false }
                        actionLink = link
                    }
                    let action = AXUIElementPerformAction(actionLink, kAXPressAction as CFString)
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
