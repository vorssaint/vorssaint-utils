// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine

/// Each browser has its own serial reader so a slow AX reply cannot stall the other.
actor BrowserWindowIcons {
    private static let readerLock = NSLock()
    private static var readers: [FaviconBrowser: BrowserWindowIcons] = [:]
    // Retire synchronously on the writing thread, even for a quick off/on.
    private static let defaultsObserver = NotificationCenter.default.addObserver(
        forName: UserDefaults.didChangeNotification, object: nil, queue: nil
    ) { _ in
        guard !UserDefaults.standard.bool(forKey: DefaultsKey.browserFavicons) else { return }
        let retired = readerLock.withLock {
            defer { readers.removeAll() }
            return readers
        }
        for reader in retired.values { Task { await reader.close() } }
    }
    private let browser: FaviconBrowser
    private nonisolated let history = BrowserFaviconHistory()
    private var cache: (reader: BrowserFaviconCache, expires: ContinuousClock.Instant)?

    struct Placement: Equatable {
        let hidden: Bool
        let fullscreen: Bool

        init(_ window: SwitcherItem) {
            hidden = window.isOnHiddenSpace
            fullscreen = window.isFullscreen
        }

        var needsHiddenLookup: Bool { hidden || fullscreen }
    }

    private struct WarmWindow {
        let title: Int
        let time: ContinuousClock.Instant
        var element: AXUIElement?
        let placement: BrowserWindowIcons.Placement
        var nextLookup: ContinuousClock.Instant?
        var lastStatus: BrowserFaviconResult.Status?
        var retries = 0
    }
    private var lastWarm: [BrowserFaviconTarget: WarmWindow] = [:]
    private var lastHiddenLookup: [pid_t: ContinuousClock.Instant] = [:]

    private init(_ browser: FaviconBrowser) {
        self.browser = browser
    }

    private static func loader(for identifier: String?) -> BrowserWindowIcons? {
        guard let identifier, let browser = FaviconBrowser(rawValue: identifier) else { return nil }
        _ = defaultsObserver
        guard UserDefaults.standard.bool(forKey: DefaultsKey.browserFavicons) else { return nil }
        return readerLock.withLock {
            if let reader = readers[browser] { return reader }
            let reader = BrowserWindowIcons(browser)
            readers[browser] = reader
            return reader
        }
    }

    private func close() {
        cache = nil
        lastWarm.removeAll()
        lastHiddenLookup.removeAll()
    }

    @MainActor
    static func refresh(_ target: BrowserFaviconTarget, title: String, placement: Placement,
                        show: @escaping (BrowserFaviconResult) -> Void) async {
        guard let loader = loader(for: NSRunningApplication(processIdentifier: target.pid)?.bundleIdentifier)
        else { return }
        // Prefetch and other cards can finish while this card is waiting for AX.
        let subscription = loader.history.images(for: target, title: title)
            .receive(on: DispatchQueue.main)
            .sink { if loader.canRead { show($0) } }
        defer { subscription.cancel() }
        if let cached = loader.history.cached(target, title: title), loader.canRead { show(cached) }
        while let next = await loader.lookup(target, title: title, placement: placement) {
            do { try await Task.sleep(until: next, clock: .continuous) }
            catch { return }
        }
    }

    static func prefetch(_ items: [SwitcherItem], identifiers: [pid_t: String]) {
        guard UserDefaults.standard.bool(forKey: DefaultsKey.browserFavicons),
              Permissions.shared.accessibility else { return }
        for windows in Dictionary(grouping: items, by: \.windowOwnerPID).values {
            guard let app = windows.first, let loader = loader(for: identifiers[app.pid]) else { continue }
            Task(priority: .utility) {
                await loader.warm(windows)
            }
        }
    }

    // Keep the inner AX loops and SQLite progress handler free of permission queries.
    private nonisolated var isCurrent: Bool {
        !Task.isCancelled && Self.readerLock.withLock { Self.readers[browser] === self }
    }

    private nonisolated var canRead: Bool {
        isCurrent && UserDefaults.standard.bool(forKey: DefaultsKey.browserFavicons) && AXIsProcessTrusted()
    }

    private func warm(_ windows: [SwitcherItem]) async {
        guard canRead else { return }
        let now = ContinuousClock.now
        lastWarm = lastWarm.filter { $0.value.time + .seconds(30) > now }
        lastHiddenLookup = lastHiddenLookup.filter { $0.value + .seconds(1) > now }
        var parked: [(BrowserFaviconTarget, String)] = []
        var pending: [(BrowserFaviconTarget, String)] = []
        var cached: [(BrowserFaviconTarget, String)] = []
        for window in windows {
            guard let target = BrowserFaviconTarget(window) else { continue }
            let last = lastWarm[target]
            let placement = Placement(window)
            if let last, last.title == window.title.hashValue, last.placement == placement,
               last.time + .seconds(5) > now || (last.nextLookup ?? now) > now { continue }
            lastWarm[target] = WarmWindow(title: window.title.hashValue, time: now, element: last?.element, placement: placement)
            if last?.element == nil && placement.needsHiddenLookup {
                parked.append((target, window.title))
            } else if history.cached(target, title: window.title)?.image == nil {
                pending.append((target, window.title))
            } else {
                cached.append((target, window.title))
            }
        }
        for (target, title) in pending + cached + parked {
            guard let window = lastWarm[target], window.time == now else { continue }
            guard lookup(target, title: title, placement: window.placement, prefetch: true) != nil else { return }
            await Task.yield()
        }
    }

    // The first scan can run before the browser publishes its windows. Retry
    // as a batch while a card is open, without waiting for another inventory.
    private func resolveHiddenWindows(pid: pid_t, now: ContinuousClock.Instant = .now) {
        if let last = lastHiddenLookup[pid], last + .seconds(1) > now { return }
        lastHiddenLookup[pid] = now
        let targets = lastWarm.compactMap { key, window in
            key.owner == pid && window.placement.needsHiddenLookup && window.element == nil ? key : nil
        }
        let hidden = AXWindowResolver.elementsOnHiddenSpace(windowIDs: Set(targets.map(\.id)), pid: pid,
                                                            isCancelled: { !self.isCurrent })
        for target in targets { lastWarm[target]?.element = hidden[target.id] }
    }

    // Visible cards share one refresh deadline per window.
    private func lookup(_ target: BrowserFaviconTarget, title: String,
                        placement: BrowserWindowIcons.Placement, prefetch: Bool = false) -> ContinuousClock.Instant? {
        guard canRead else { return nil }
        let titleHash = title.hashValue
        if let window = lastWarm[target], window.title == titleHash, window.placement == placement {
            if let next = window.nextLookup, next > .now { return next }
        } else {
            // Dock previews can run without the switcher's inventory refreshes.
            let now = ContinuousClock.now
            lastWarm = lastWarm.filter { $0.value.time + .seconds(30) > now }
            lastWarm[target] = WarmWindow(title: titleHash, time: now, element: lastWarm[target]?.element,
                                          placement: placement)
        }
        if placement.needsHiddenLookup, lastWarm[target]?.element == nil {
            resolveHiddenWindows(pid: target.owner)
        }
        let page = pageURL(target)
        guard canRead else { return nil }
        var readCache = false
        let result = history.update(target, title: title, page: page, prefetch: prefetch) { page in
            readCache = true
            let loaded = cachedImage(for: page)
            return canRead ? loaded : nil
        }
        guard let result else { return nil }
        let now = ContinuousClock.now
        let previous = lastWarm[target]
        let unchanged = previous?.lastStatus == result.refreshStatus
        let retries = unchanged ? min(3, (previous?.retries ?? 0) + 1) : 0
        let next = now + result.refreshStatus.retryDelay(attempt: retries)
        // A background hit can reuse a stale image or miss. Let the first
        // visible card apply its stricter freshness policy immediately.
        let reused = prefetch && !readCache && page != nil
        lastWarm[target] = WarmWindow(title: titleHash, time: now, element: previous?.element,
                                      placement: placement, nextLookup: reused ? nil : next,
                                      lastStatus: result.refreshStatus, retries: retries)
        return next
    }

    private func cachedImage(for page: String) -> BrowserFaviconResult {
        guard FaviconBrowser.origin(of: page) != nil else { return BrowserFaviconResult(.noPage) }
        guard canRead else { return BrowserFaviconResult(.unavailable) }
        if let cache, cache.expires <= .now { self.cache = nil }
        let reader = cache?.reader ?? BrowserFaviconCache(browser, canRead: { self.canRead })
        guard canRead else { return BrowserFaviconResult(.unavailable) }
        let result = reader.lookup(page, isCurrent: { self.isCurrent }, canRead: { self.canRead })
        // SQLite can open a database before its schema is ready. Share failed
        // reads across windows without pushing back the first scheduled retry.
        let lifetime: Duration
        switch result.refreshStatus {
        case .unavailable, .unreadable, .timeout: lifetime = result.refreshStatus.retryDelay(attempt: 0)
        default: lifetime = .seconds(5)
        }
        let expires = ContinuousClock.now + lifetime
        if cache.map({ expires < $0.expires }) ?? true {
            cache = (reader, expires)
            // Release the snapshots even when no more cards appear.
            Task {
                try? await Task.sleep(until: expires, clock: .continuous)
                if cache?.expires == expires { cache = nil }
            }
        }
        return result
    }

    private func pageURL(_ target: BrowserFaviconTarget) -> String? {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.15
        let app = AXUIElementCreateApplication(target.owner)
        func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
            guard isCurrent, AXWindowResolver.prepareForRequest(element, deadline: deadline) else { return nil }
            var value: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(element, key as CFString, &value)
            // A leaf has no children. A failed request leaves the subtree unknown.
            if key == kAXChildrenAttribute, status == .attributeUnsupported || status == .noValue {
                return [] as CFArray
            }
            return status == .success ? value : nil
        }
        guard isCurrent, let window = windowElement(target, in: app, deadline: deadline) else { return nil }
        return browser.pageURL(document: { attribute(window, kAXDocumentAttribute) },
                               webArea: { webAreaURL(window, attribute: attribute) })
    }

    // AX timeouts belong to the exact reference. Never borrow the title observer's window.
    private func windowElement(_ target: BrowserFaviconTarget, in app: AXUIElement, deadline: TimeInterval) -> AXUIElement? {
        if let element = lastWarm[target]?.element,
           AXWindowResolver.prepareForRequest(element, deadline: deadline),
           AXWindowResolver.windowID(for: element) == target.id { return element }
        let window = AXWindowResolver.publishedElement(for: target.id, in: app, deadline: deadline,
                                                       isCancelled: { !self.isCurrent })
        lastWarm[target]?.element = window
        return window
    }

    private func webAreaURL(_ window: AXUIElement,
                            attribute: (AXUIElement, String) -> CFTypeRef?) -> String? {
        // Only inspect browser chrome. Descending into a web area could pick an iframe.
        var queue = [window]
        var index = 0
        var page: String?
        while index < queue.count {
            let node = queue[index]
            index += 1
            guard isCurrent else { return nil }
            guard let role = attribute(node, kAXRoleAttribute) as? String else { return nil }
            if role == "AXWebArea" {
                guard page == nil else { return nil }
                let value = attribute(node, kAXURLAttribute)
                guard let url = (value as? URL)?.absoluteString ?? (value as? String),
                      !url.isEmpty else { return nil }
                page = url
            } else if role != kAXToolbarRole && role != kAXMenuBarRole {
                guard let children = attribute(node, kAXChildrenAttribute) as? [AXUIElement],
                      queue.count + children.count <= 128 else { return nil }
                queue.append(contentsOf: children)
            }
        }
        return page
    }
}
