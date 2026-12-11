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

    private static func url(_ node: AXUIElement) -> URL? {
        let value = attribute(node, "AXURL")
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

    /// Stop at each top-level WebKit document. No transcript elements or values
    /// are needed to identify the chat already displayed in a window.
    private static func documents(in window: AXUIElement, budget: inout Int, deadline: TimeInterval)
        -> [(area: AXUIElement, url: URL)]? {
        var stack = [window]
        var result: [(AXUIElement, URL)] = []
        while let node = stack.popLast() {
            guard budget > 0, ProcessInfo.processInfo.systemUptime < deadline,
                  let role = attribute(node, "AXRole") as? String else { return nil }
            budget -= 1
            if role == "AXWebArea" {
                if let address = url(node) { result.append((node, address)) }
                continue
            }
            stack.append(contentsOf: attribute(node, "AXChildren") as? [AXUIElement] ?? [])
        }
        return result
    }

    private static func scanDocuments() -> (documents: [(route: URL, target: Target)], complete: Bool) {
        var result: [(URL, Target)] = []
        var budget = 256, complete = true
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) where !app.isTerminated {
            let root = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 0.12)
            guard let windows = attribute(root, "AXWindows") as? [AXUIElement] else { complete = false; continue }
            for window in windows {
                guard let areas = documents(in: window, budget: &budget, deadline: deadline),
                      !areas.isEmpty else { complete = false; continue }
                for (area, route) in areas where localDocument(route) {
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

    private static func target(_ id: String) -> Target? {
        let scan = scanDocuments()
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
            let opened = validID(id) && AXIsProcessTrusted() && target(id).map {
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
