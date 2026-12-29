// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SQLite3

enum BrowserFaviconCacheTests {
    static let center = NotificationCenter()
    static var enabled = false {
        didSet { center.post(name: UserDefaults.didChangeNotification, object: nil) }
    }

    final class CacheFixture {
        let library: URL
        let snapshots: URL
        var cache: (reader: BrowserFaviconCache, expires: ContinuousClock.Instant)?
        var canRead = true
        var isCurrent: Bool { canRead }
        var cancelDuringOpen = true
        var databaseAvailable = true

        init(library: URL, snapshots: URL) {
            self.library = library
            self.snapshots = snapshots
        }

        func checkVolume(_ file: URL) -> Bool? {
            if cancelDuringOpen && file.lastPathComponent == "Custom Profile" { canRead = false }
            if file.lastPathComponent == "favicons.sqlite" { return databaseAvailable }
            return true
        }
    }

    final class IconsFixture {
        enum AXWindowResolver {
            static var calls: [(pid_t, Set<CGWindowID>)] = []
            static var results: [CGWindowID: AXUIElement] = [:]
            static var published: [CGWindowID: AXUIElement] = [:]
            static var prepared: [AXUIElement] = []
            static func prepareForRequest(_ element: AXUIElement, deadline: TimeInterval) -> Bool {
                prepared.append(element)
                return true
            }
            static func windowID(for element: AXUIElement) -> CGWindowID? {
                published.first { $0.value === element }?.key
            }
            static func publishedElement(for id: CGWindowID, in app: AXUIElement, deadline: TimeInterval,
                                         isCancelled: () -> Bool) -> AXUIElement? {
                published[id]
            }
            static func elementsOnHiddenSpace(windowIDs: Set<CGWindowID>, pid: pid_t,
                                              isCancelled: () -> Bool) -> [CGWindowID: AXUIElement] {
                calls.append((pid, windowIDs))
                return results
            }
        }
        let history = BrowserFaviconHistory()
        var canRead = true
        var isCurrent: Bool { canRead }
        var lastWarm: [BrowserFaviconTarget: WarmWindow] = [:]
        var lastHiddenLookup: [pid_t: ContinuousClock.Instant] = [:]
        var pageLookups = 0
        var reader: CacheFixture?
        var page = "https://test.example/"
        var disableDuringLookup = false
        func pageURL(_ target: BrowserFaviconTarget) -> String? {
            pageLookups += 1
            if disableDuringLookup { canRead = false }
            return page
        }
        var status = BrowserFaviconResult.Status.missing
        var cacheReads = 0
        var disableDuringRead = false
        func cachedImage(for page: String) -> BrowserFaviconResult {
            cacheReads += 1
            if disableDuringRead { canRead = false }
            if let reader { return reader.cachedImage(for: page) }
            return BrowserFaviconResult(status)
        }
    }

    private static func checkIconsScheduling(_ suite: TestSuite) {
        enabled = true
        let identifier = FaviconBrowser.firefox.rawValue
        let old = BrowserWindowIcons.loader(for: identifier)
        enabled = false
        enabled = true
        let current = BrowserWindowIcons.loader(for: identifier)
        suite.expect(old?.isCurrent == false && current?.isCurrent == true,
                     "re-enabling favicons cannot revive a retired reader's queued work")
        enabled = false

        let icons = IconsFixture()
        IconsFixture.AXWindowResolver.calls = []
        IconsFixture.AXWindowResolver.results = [:]
        let window = SwitcherItem.window(id: 7, title: "Tab", appName: "Safari", pid: 42,
                                         isOnScreen: false, isMinimized: false, isFullscreen: false, frame: .zero)
        let target = BrowserFaviconTarget(window)!
        let visible = BrowserWindowIcons.Placement(window)
        let hidden = BrowserWindowIcons.Placement(window.withHiddenSpaceState(true))
        _ = icons.lookup(target, title: window.title, placement: hidden)
        suite.expect(IconsFixture.AXWindowResolver.calls.first?.1 == [target.id],
                     "a cold Dock card resolves an unpublished window without switcher prefetch")
        let now = icons.lastHiddenLookup[42] ?? .now
        icons.resolveHiddenWindows(pid: 42, now: now + .milliseconds(500))
        suite.expect(IconsFixture.AXWindowResolver.calls.count == 1,
                     "hidden-Space lookups are throttled within one second")
        icons.resolveHiddenWindows(pid: 42, now: now + .seconds(1))
        suite.expect(IconsFixture.AXWindowResolver.calls.count == 2,
                     "hidden-Space lookups resume after one second")
        _ = icons.lookup(target, title: window.title, placement: visible)
        suite.expect(icons.pageLookups == 2 && icons.lastWarm[target]?.placement == visible,
                     "a same-title Space change invalidates the card's lookup deadline")
        let fullscreen = SwitcherItem.window(id: 7, title: window.title, appName: "Safari", pid: 42,
                                             isOnScreen: true, isFullscreen: true, frame: .zero)
        let hiddenFullscreen = BrowserWindowIcons.Placement(fullscreen.withHiddenSpaceState(true))
        _ = icons.lookup(target, title: window.title, placement: hidden)
        _ = icons.lookup(target, title: window.title, placement: hiddenFullscreen)
        suite.expect(icons.pageLookups == 4, "entering fullscreen while hidden refreshes the same-title card")
        _ = icons.lookup(target, title: window.title, placement: .init(fullscreen))
        _ = icons.lookup(target, title: window.title, placement: .init(fullscreen))
        suite.expect(icons.pageLookups == 5, "revealing a fullscreen window refreshes once despite an unchanged title")

        let disabled = IconsFixture()
        disabled.disableDuringLookup = true
        suite.expect(disabled.lookup(target, title: "Tab", placement: visible) == nil && disabled.pageLookups == 1
                     && disabled.cacheReads == 0 && disabled.history.cached(target, title: "Tab") == nil,
                     "turning icons off during AX resolution prevents database access and publication")
        let interrupted = IconsFixture()
        interrupted.disableDuringRead = true
        var published = false
        let subscription = interrupted.history.images(for: target, title: "Tab").sink { _ in published = true }
        suite.expect(interrupted.lookup(target, title: "Tab", placement: visible) == nil && interrupted.cacheReads == 1
                     && interrupted.history.cached(target, title: "Tab") == nil && !published,
                     "turning icons off during a database read discards the result without notifying cards")
        subscription.cancel()

        let cold = IconsFixture()
        let first = cold.lookup(target, title: "Cold", placement: visible)
        let second = cold.lookup(target, title: "Cold", placement: visible)
        suite.expect(first != nil && first == second && cold.pageLookups == 1,
                     "un-warmed cards share the lookup deadline for the same window")
        let warm = IconsFixture()
        _ = warm.lookup(target, title: "Tab", placement: visible, prefetch: true)
        warm.lastWarm[target]?.nextLookup = nil
        _ = warm.lookup(target, title: "Tab", placement: visible, prefetch: true)
        suite.expect(warm.cacheReads == 1, "background polls reuse a recent miss")
        _ = warm.lookup(target, title: "Tab", placement: visible)
        _ = warm.lookup(target, title: "Tab", placement: visible)
        suite.expect(warm.cacheReads == 2, "visible cards share one immediate retry after a background cache hit")
        let app = AXUIElementCreateApplication(target.owner)
        let owned = AXUIElementCreateApplication(target.owner)
        let replacement = AXUIElementCreateApplication(target.owner)
        func traverse(failing key: String?) -> String? {
            cold.webAreaURL(app) { node, attribute in
                if node === replacement && attribute == key { return nil }
                switch attribute {
                case kAXRoleAttribute: return (node === owned ? "AXWebArea" : "AXGroup") as CFString
                case kAXChildrenAttribute: return (node === app ? [owned, replacement] : []) as CFArray
                case kAXURLAttribute: return "https://test.example/" as CFString
                default: return nil
                }
            }
        }
        suite.expect(traverse(failing: nil) == "https://test.example/"
                     && traverse(failing: kAXRoleAttribute) == nil && traverse(failing: kAXChildrenAttribute) == nil,
                     "a partial AX traversal cannot confirm a unique page after a role or child read fails")
        typealias Resolver = IconsFixture.AXWindowResolver
        Resolver.published = [target.id: owned]
        Resolver.prepared = []
        let initial = cold.windowElement(target, in: app, deadline: 1)
        let reused = cold.windowElement(target, in: app, deadline: 2)
        suite.expect(initial === owned && reused === owned && Resolver.prepared.first === owned,
                     "favicon lookups acquire and reuse a reader-owned AX reference")
        Resolver.published = [target.id: replacement]
        let refreshed = cold.windowElement(target, in: app, deadline: 3)
        suite.expect(refreshed === replacement && cold.lastWarm[target]?.element === replacement,
                     "a stale favicon reference is replaced from the browser's published windows")
        Resolver.published = [:]
        Resolver.prepared = []
        _ = cold.lookup(target, title: "Other tab", placement: visible)
        _ = cold.lookup(target, title: "Other tab", placement: visible)
        _ = cold.lookup(target, title: "Cold", placement: visible)
        suite.expect(cold.pageLookups == 3, "each tab change replaces the previous title's deadline")
        cold.status = .timeout
        func delay(_ title: String) -> Duration? {
            cold.lastWarm[target]?.nextLookup = nil
            guard let next = cold.lookup(target, title: title, placement: visible),
                  let window = cold.lastWarm[target] else { return nil }
            return window.time.duration(to: next)
        }
        suite.expect(delay("Busy") == .milliseconds(500) && delay("Busy") == .seconds(1)
                     && delay("Different") == .milliseconds(500) && delay("Different") == .seconds(1),
                     "timeouts retry sooner than cache misses, back off and reset on a new tab")

        let stale = SwitcherItem.window(id: 8, title: "Closed", appName: "Safari", pid: 42,
                                        isOnScreen: false, isMinimized: false, isFullscreen: false, frame: .zero)
        let closed = BrowserFaviconTarget(stale)!
        icons.lastWarm[closed] = .init(title: 0, time: now - .seconds(31), element: nil, placement: visible)
        _ = icons.lookup(target, title: "New tab", placement: hidden)
        suite.expect(icons.lastWarm[closed] == nil && icons.lastWarm[target]?.placement == hidden,
                     "Dock-only lookups retire stale windows without losing hidden-Space state")
    }

    private static func checkRefreshes(_ suite: TestSuite, image: CGImage) {
        var window = SwitcherItem.window(id: 42, title: "Loading", appName: "Browser", pid: 11,
                                         isOnScreen: true, isMinimized: false, isFullscreen: false, frame: .zero)
        let target = BrowserFaviconTarget(window)!
        window.title = "Document"
        let refreshed = BrowserFaviconTarget(window.withMinimized(true))!
        suite.expect(target == refreshed, "title and minimize events preserve the favicon cache key")

        let history = BrowserFaviconHistory()
        let now = ContinuousClock.now
        let page = "https://test.example/document"
        func missing(_ address: String?, after seconds: Int) -> CGImage? {
            history.update(refreshed, title: window.title, page: address, now: now + .seconds(seconds)) { _ in
                BrowserFaviconResult(.missing)
            }?.image
        }
        var delivered: [CGImage?] = []
        let subscription = history.images(for: refreshed, title: window.title).map(\.image)
            .removeDuplicates(by: { $0 === $1 }).sink { delivered.append($0) }
        let hit = BrowserFaviconResult(.favicon, image)
        _ = history.update(target, title: window.title, page: page, now: now) { _ in hit }
        suite.expect(delivered.count == 1 && delivered[0] === image,
                     "a background lookup delivers the icon to an already open card")
        suite.expect(history.cached(refreshed, title: window.title)?.image === image
                     && history.cached(refreshed, title: "Another tab") == nil,
                     "a warm card can draw before Accessibility replies, but not for a changed title")
        var reads = 0
        let warm = history.update(target, title: window.title, page: page, now: now + .seconds(2)) { _ in
            reads += 1
            return BrowserFaviconResult(.missing)
        }
        suite.expect(warm?.image === image && reads == 0, "a freshly prefetched icon does not require a second decode")
        let idle = BrowserFaviconHistory()
        var acquisitions = 0
        func poll(_ address: String, at seconds: Int, prefetch: Bool = true) {
            _ = idle.update(target, title: window.title, page: address, prefetch: prefetch,
                            now: now + .seconds(seconds)) { url in
                acquisitions += 1
                return url == page ? hit : BrowserFaviconResult(.missing)
            }
        }
        for seconds in stride(from: 0, through: 3600, by: 6) { poll(page, at: seconds) }
        suite.expect(acquisitions == 1, "an hour of unchanged inventory polls needs only one snapshot acquisition")
        poll(page, at: 3601, prefetch: false)
        suite.expect(acquisitions == 2, "opening a card refreshes a stale icon")
        let unknown = "https://test.example/no-icon"
        poll(unknown, at: 3602)
        poll(unknown, at: 3608)
        suite.expect(acquisitions == 3, "same-title navigation loads a new page once and backs off on a miss")
        poll(unknown, at: 3614, prefetch: false)
        suite.expect(acquisitions == 4, "background misses do not prevent a visible card from retrying")
        let provisional = BrowserFaviconResult(.favicon, image, refreshStatus: .missing)
        _ = idle.update(target, title: window.title, page: unknown, now: now + .seconds(3620)) { _ in provisional }
        poll(unknown, at: 3626, prefetch: false)
        poll(unknown, at: 3650, prefetch: false)
        suite.expect(acquisitions == 5, "a visible site fallback retries sooner than an exact icon without polling every turn")
        let changed = history.update(target, title: "Another tab", page: nil, now: now + .seconds(3)) { _ in hit }
        suite.expect(changed?.status == .noPage && changed?.image == nil && delivered.count == 1,
                     "a missing URL after a title change neither reuses the old icon nor updates the old card")
        suite.expect(missing(page, after: 4) === image, "returning to a confirmed page restores its icon")
        suite.expect(missing(nil, after: 6) === image && missing("", after: 7) === image && missing(page, after: 8) === image,
                     "a missing AX URL or database miss after snapshot expiry retains the last icon")
        let other = SwitcherItem.window(id: 42, title: "Document", appName: "Browser", pid: 12,
                                        isOnScreen: true, isMinimized: false, isFullscreen: false, frame: .zero)
        suite.expect(history.cached(BrowserFaviconTarget(other)!, title: other.title) == nil,
                     "another process reusing the window ID never inherits the icon")
        let shared = BrowserFaviconHistory()
        let second = BrowserFaviconTarget(other)!
        var firstUpdates: [BrowserFaviconResult.Status] = []
        var secondUpdates: [BrowserFaviconResult.Status] = []
        let firstCard = shared.images(for: target, title: window.title).sink { firstUpdates.append($0.status) }
        let secondCard = shared.images(for: second, title: other.title).sink { secondUpdates.append($0.status) }
        defer { firstCard.cancel(); secondCard.cancel() }
        _ = shared.update(target, title: window.title, page: page) { _ in BrowserFaviconResult(.missing) }
        _ = shared.update(second, title: other.title, page: page) { _ in hit }
        let recovered = shared.cached(target, title: window.title)
        suite.expect(recovered?.image === image && recovered?.status == .favicon,
                     "a shared page refresh replaces both the missed image and its diagnostic")
        suite.expect(firstUpdates == [.missing, .favicon] && secondUpdates == [.favicon],
                     "both live cards receive a shared page recovery immediately")
        _ = shared.update(target, title: window.title, page: nil) { _ in hit }
        suite.expect(shared.cached(target, title: window.title)?.status == .noPage,
                     "an unavailable AX URL remains a window-specific diagnostic")
        let reused = history.update(BrowserFaviconTarget(other)!, title: other.title, page: page,
                                    now: now + .seconds(300)) { _ in BrowserFaviconResult(.timeout) }
        suite.expect(reused?.image === image && reused?.status == .timeout,
                     "a new window can retain a confirmed page icon and report the refresh failure")
        suite.expect(delivered.count == 1, "unchanged lookups and another process do not redraw the card")
        suite.expect(missing("https://test.example/new", after: 10) == nil && missing(nil, after: 11) == nil,
                     "confirmed navigation clears the old icon even when the new page has no icon")
        suite.expect(delivered.count == 2 && delivered[1] == nil, "navigation clears the open card exactly once")
        subscription.cancel()
        _ = history.update(target, title: window.title, page: page, now: now) { _ in hit }
        suite.expect(delivered.count == 2, "closed cards no longer receive icon updates")
        suite.expect(missing(nil, after: 61) === image && missing(page, after: 3600) === image,
                     "an unavailable URL or a later cache miss does not expire the same page's icon")
        suite.expect(missing("https://test.example/other", after: 3601) == nil,
                     "a different page never inherits the retained icon")
    }

    static func run(_ suite: TestSuite) {
        checkIconsScheduling(suite)
        let inbox = "https://mail.google.com/mail/u/0/#inbox"
        var traversed = false
        for document: Any in [inbox, URL(string: inbox)!] {
            let page = FaviconBrowser.safari.pageURL(document: { document }, webArea: {
                traversed = true
                return nil
            })
            suite.expect(page == inbox && !traversed,
                         "Safari uses the active document without waiting for the web area")
        }
        for document in [nil, "Inbox", "file:///document", "about:blank"] {
            suite.expect(FaviconBrowser.safari.pageURL(document: { document }, webArea: { inbox }) == inbox,
                         "without an HTTP document Safari uses the web area")
        }
        suite.expect(FaviconBrowser.firefox.pageURL(document: { inbox }, webArea: { "https://test.example/" })
                     == "https://test.example/", "Firefox keeps using its web area")
        let fm = FileManager.default
        let library = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: library) }
        func png(width: Int) -> Data {
            NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 16,
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                .representation(using: .png, properties: [:])!
        }
        func database(_ file: URL, _ sql: String) throws -> OpaquePointer {
            var db: OpaquePointer?
            guard sqlite3_open(file.path, &db) == SQLITE_OK, let db,
                  sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
                sqlite3_close(db)
                throw CocoaError(.fileWriteUnknown)
            }
            return db
        }
        do {
            let safari = library.appendingPathComponent("Safari/Favicon Cache")
            try fm.createDirectory(at: safari.appendingPathComponent("favicons"), withIntermediateDirectories: true)
            try png(width: 16).write(to: safari.appendingPathComponent("favicons/60BEF2842050918E9BDD2B1127F00C07"))
            sqlite3_close(try database(safari.appendingPathComponent("favicons.db"), """
                CREATE TABLE page_url(url TEXT, uuid TEXT);
                INSERT INTO page_url VALUES ('https://test.example:8443/start', 'test-icon');
                INSERT INTO page_url VALUES ('https://touch.example/path', 'test-icon');
                """))
            let cache = BrowserFaviconCache(.safari, library: library)
            if let icon = cache.lookup("https://test.example:8443/other").image {
                checkRefreshes(suite, image: icon)
            } else {
                suite.expect(false, "Safari resolves the hashed file for a same-origin cached page")
            }
            for url in ["https://test.example/", "http://test.example:8443/", "file:///start", "about:blank"] {
                suite.expect(cache.lookup(url).image == nil, "no Safari fallback for \(url)")
            }
            let icons = library.appendingPathComponent("Safari/Touch Icons Cache/Images")
            try fm.createDirectory(at: icons, withIntermediateDirectories: true)
            try png(width: 32).write(to: icons.appendingPathComponent("F28B4C72C12F7AA68C262A4F75FDFEE7.png"))
            let exactFile = safari.appendingPathComponent("favicons/60BEF2842050918E9BDD2B1127F00C07")
            try fm.removeItem(at: exactFile)
            let touch = cache.lookup("https://touch.example/path")
            suite.expect(touch.status == .touchIcon && touch.image != nil
                         && cache.lookup("https://touch.example:8443/path").image == nil
                         && cache.lookup("https://sub.touch.example/").image == nil,
                         "Safari falls back to a local Touch Icon only for the matching host and standard port")
            try png(width: 16).write(to: exactFile)
            let restored = cache.lookup("https://touch.example/path")
            suite.expect(touch.refreshStatus == .unreadable && restored.status == .favicon
                         && restored.refreshStatus == .favicon, "Safari retries an unreadable exact icon behind a Touch Icon")
            sqlite3_close(try database(safari.appendingPathComponent("favicons.db"),
                                       "DELETE FROM page_url WHERE url = 'https://touch.example/path';"))
            suite.expect(cache.lookup("https://test.example:8443/start", deadline: .now).status == .timeout
                         && cache.lookup("https://test.example:8443/start").status == .favicon,
                         "a query deadline stops the lookup without disabling subsequent queries")
            var allowed = true
            let cancelled = cache.lookup("https://test.example:8443/start", isCurrent: {
                defer { allowed = false }
                return allowed
            })
            suite.expect(cancelled.status == .timeout && cache.lookup("https://touch.example/path",
                         canRead: { false }).image == nil, "revocation stops database and Touch Icon searches")

            for page in ["https://test.example:8443/start", "https://touch.example/path"] {
                var trusted = true
                let reader = BrowserFaviconCache(.safari, library: library, volumeIsLocal: { file in
                    if file.lastPathComponent == "60BEF2842050918E9BDD2B1127F00C07" || file.pathExtension == "png" {
                        trusted = false
                    }
                    return true
                })
                let result = reader.lookup(page, isCurrent: { true }, canRead: { trusted })
                suite.expect(!trusted && result.image == nil,
                             "revoking Accessibility during icon validation stops a still-current Safari reader")
            }

            let redirected = library.appendingPathComponent("redirected.png")
            let touchFile = icons.appendingPathComponent("F28B4C72C12F7AA68C262A4F75FDFEE7.png")
            try fm.moveItem(at: touchFile, to: redirected)
            try fm.createSymbolicLink(at: touchFile, withDestinationURL: redirected)
            // Foundation abbreviates /private/var back to /var, unlike the kernel mount table.
            let physical = try BrowserFaviconCache.LocalPaths(remoteMounts: []).resolve(library)
            for (path, address) in [
                ("Safari/Favicon Cache", "https://test.example:8443/start"),
                ("Safari/Favicon Cache/favicons", "https://test.example:8443/start"),
                ("redirected.png", "https://touch.example/path")
            ] {
                let blocked = physical.appendingPathComponent(path, isDirectory: false).path.lowercased()
                let paths = BrowserFaviconCache.LocalPaths(remoteMounts: [blocked])
                var probed = false
                let restricted = BrowserFaviconCache(.safari, library: library, paths: paths, volumeIsLocal: { file in
                    let candidate = file.path.lowercased()
                    if candidate == blocked || candidate.hasPrefix(blocked + "/") { probed = true }
                    return true
                })
                suite.expect(restricted.lookup(address).image == nil && !probed,
                             "Safari rejects \(path) before probing its volume")
            }
            for locality: Bool? in [false, nil] {
                func restricted(_ name: String) -> BrowserFaviconCache {
                    BrowserFaviconCache(.safari, library: library, volumeIsLocal: {
                        $0.lastPathComponent == name ? locality : true
                    })
                }
                let page = "https://test.example:8443/start"
                suite.expect(restricted("favicons.db").lookup(page).status == .unavailable,
                             "Safari skips databases on remote or unverified volumes")
                suite.expect(restricted("60BEF2842050918E9BDD2B1127F00C07").lookup(page).image == nil,
                             "Safari skips favicon files on remote or unverified volumes")
                suite.expect(restricted("redirected.png").lookup("https://touch.example/path").image == nil,
                             "Safari checks the resolved Touch Icon volume before reading")
            }

            let safariPage = "https://test.example:8443/start"
            for suffix in ["-journal", "-wal", "-shm"] {
                let sidecar = safari.appendingPathComponent("favicons.db" + suffix)
                try fm.createSymbolicLink(at: sidecar, withDestinationURL: redirected)
                defer { try? fm.removeItem(at: sidecar) }
                let isolated = BrowserFaviconCache(.safari, library: library)
                let expected: BrowserFaviconResult.Status = suffix == "-shm" ? .favicon : .unavailable
                suite.expect(isolated.lookup(safariPage).status == expected,
                             "Safari rejects redirected journals and WALs and never needs the original SHM: \(suffix)")
            }
            do {
                let writer = try database(safari.appendingPathComponent("favicons.db"), """
                    PRAGMA journal_mode=WAL;
                    PRAGMA wal_autocheckpoint=0;
                    INSERT INTO page_url VALUES ('https://wal.example/', 'test-icon');
                    """)
                defer { sqlite3_close(writer) }
                let live = BrowserFaviconCache(.safari, library: library)
                suite.expect(live.lookup("https://wal.example/").status == .favicon,
                             "Safari reads a committed icon still in the live WAL")
                let denied = BrowserFaviconCache(.safari, library: library, volumeIsLocal: {
                    $0.lastPathComponent != "favicons.db-wal"
                })
                suite.expect(denied.lookup(safariPage).status == .unavailable,
                             "Safari rejects a nonlocal WAL rather than opening a stale database")
                var checkpointed = false
                let raced = BrowserFaviconCache(.safari, library: library, volumeIsLocal: { file in
                    if file.lastPathComponent == "favicons.db-wal" {
                        checkpointed = sqlite3_wal_checkpoint_v2(writer, nil, SQLITE_CHECKPOINT_TRUNCATE,
                                                                nil, nil) == SQLITE_OK
                    }
                    return true
                })
                suite.expect(checkpointed && raced.lookup(safariPage).status == .unavailable,
                             "a checkpoint between the database and WAL copies discards the mixed snapshot")
                let settled = BrowserFaviconCache(.safari, library: library)
                suite.expect(settled.lookup("https://wal.example/").status == .favicon,
                             "the next stable snapshot includes the checkpointed transaction")
            }

            try fm.removeItem(at: touchFile)
            guard mkfifo(touchFile.path, 0o600) == 0 else { throw CocoaError(.fileWriteUnknown) }
            let fifoReader = BrowserFaviconCache(.safari, library: library)
            suite.expect(fifoReader.lookup("https://touch.example/path").image == nil
                         && fifoReader.lookup(safariPage).image != nil,
                         "a Touch Icon FIFO without a writer cannot stall subsequent Safari lookups")

            let firefox = library.appendingPathComponent("Application Support/Firefox")
            let custom = library.appendingPathComponent("Custom Profile")
            let standard = firefox.appendingPathComponent("Profiles/default")
            for folder in [standard, custom] {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            try """
                [Profile0]
                IsRelative=1
                Path=Profiles/default
                [Profile1]
                IsRelative=0
                Path=\(standard.path)
                [Profile2]
                IsRelative=0
                Path=\(custom.path)
                """.write(to: firefox.appendingPathComponent("profiles.ini"), atomically: true, encoding: .utf8)
            func profile(_ folder: URL, page: String, width: Int) throws -> OpaquePointer {
                let hex = png(width: width).map { String(format: "%02x", $0) }.joined()
                return try database(folder.appendingPathComponent("favicons.sqlite"), """
                    PRAGMA journal_mode=WAL;
                    CREATE TABLE moz_pages_w_icons(id INTEGER, page_url TEXT);
                    CREATE TABLE moz_icons_to_pages(page_id INTEGER, icon_id INTEGER);
                    CREATE TABLE moz_icons(id INTEGER, width INTEGER, data BLOB, root INTEGER, icon_url TEXT);
                    INSERT INTO moz_pages_w_icons VALUES (1, 'https://test.example/\(page)');
                    INSERT INTO moz_icons_to_pages VALUES (1, 1);
                    INSERT INTO moz_icons VALUES (1, \(width), X'\(hex)', 0, '');
                    INSERT INTO moz_pages_w_icons VALUES (2, 'https://malformed.example/');
                    INSERT INTO moz_icons_to_pages VALUES (2, 2);
                    INSERT INTO moz_icons VALUES (2, \(width), CAST(X'\(hex)' AS TEXT), 0, '');
                    """)
            }
            sqlite3_close(try profile(standard, page: "", width: 16))
            let live = try profile(custom, page: "target", width: 32)
            defer { sqlite3_close(live) }
            let snapshots = library.appendingPathComponent("Snapshots")
            let destination = library.appendingPathComponent("Temporary storage", isDirectory: true)
            try fm.createDirectory(at: destination, withIntermediateDirectories: false)
            let denied = destination.appendingPathComponent("Snapshots", isDirectory: true)
            for locality: Bool? in [false, nil] {
                let restricted = BrowserFaviconCache(.firefox, library: library, snapshotRoot: denied,
                                                     volumeIsLocal: { file in
                    file.lastPathComponent == "Temporary storage" ? locality : true
                })
                suite.expect(restricted.lookup("https://test.example/target").status == .unavailable
                             && !fm.fileExists(atPath: denied.path),
                             "Firefox requires a local destination before creating a workspace")
            }
            let orphan = snapshots.appendingPathComponent(UUID().uuidString)
            try fm.createDirectory(at: orphan, withIntermediateDirectories: true)
            try Data().write(to: orphan.appendingPathComponent(".lease"))
            try Data("interrupted".utf8).write(to: orphan.appendingPathComponent("favicons.sqlite"))
            let firefoxCache = BrowserFaviconCache(.firefox, library: library, snapshotRoot: snapshots)
            PrivateTemporaryWorkspace.sweep(root: snapshots)
            let folders = try fm.contentsOfDirectory(atPath: snapshots.path).filter { UUID(uuidString: $0) != nil }
            suite.expect(!fm.fileExists(atPath: orphan.path) && folders.count == 1,
                         "Firefox removes abandoned snapshots without sweeping the live cache")
            let fragment = firefoxCache.lookup("https://test.example/target#section")
            let image = fragment.image
            let stripped = firefoxCache.lookup("https://test.example/target/")
            suite.expect(stripped.image?.width == image?.width && stripped.refreshStatus == .missing
                         && fragment.refreshStatus == .missing
                         && firefoxCache.lookup("https://test.example").refreshStatus == .favicon,
                         "only the origin root can normalize a slash without making the icon provisional")
            suite.expect(firefoxCache.lookup("https://malformed.example/").status == .missing,
                         "Firefox ignores image bytes stored as text with embedded NULs")
            suite.expect(image?.width == 2 * (image?.height ?? 0),
                         "Firefox prefers an exact page in a custom profile's WAL over another profile's root")
            let siteIcon = firefoxCache.lookup("https://test.example/missing")
            let fallback = siteIcon.image
            suite.expect(siteIcon.refreshStatus == .missing, "a site icon remains provisional until an exact match appears")
            suite.expect(fallback != nil && fallback?.width == fallback?.height,
                         "Firefox falls back to the registered relative profile's site icon")
            let reader = CacheFixture(library: library, snapshots: snapshots)
            let page = "https://test.example/target"
            suite.expect(reader.cachedImage(for: page).status == .unavailable && !reader.canRead && reader.cache == nil,
                         "cancelling while opening a second profile discards the partial snapshot")
            reader.cancelDuringOpen = false
            reader.canRead = true
            reader.databaseAvailable = false
            let failedAt = ContinuousClock.now
            suite.expect(reader.cachedImage(for: page).status == .unavailable,
                         "an unsuccessful acquisition reports the unavailable database")
            reader.databaseAvailable = true
            let retry = BrowserFaviconResult.Status.unavailable.retryDelay(attempt: 0)
            suite.expect(reader.cachedImage(for: "https://test.example/another").status == .unavailable
                         && (reader.cache?.expires ?? failedAt) <= ContinuousClock.now + retry,
                         "other windows share the failure only until the earliest retry")
            reader.cache?.expires = .now
            suite.expect(reader.cachedImage(for: page).image?.width == image?.width,
                         "the first retry reopens all profiles")

            let mount = physical.appendingPathComponent("Remote", isDirectory: true)
            let alias = library.appendingPathComponent("Alias", isDirectory: true)
            try fm.createSymbolicLink(at: alias, withDestinationURL: mount)
            let paths = BrowserFaviconCache.LocalPaths(remoteMounts: [mount.path.lowercased()])
            for directory in [mount, alias] {
                do {
                    _ = try paths.resolve(directory.appendingPathComponent("favicons.sqlite-wal", isDirectory: false))
                    suite.expect(false, "remote paths must be rejected")
                } catch {
                    suite.expect((error as? CocoaError)?.code == .fileReadNoPermission,
                                 "mount rejection precedes even a missing-file probe through a profile link")
                }
            }
            let localOnly = BrowserFaviconCache(.firefox, library: library, snapshotRoot: snapshots,
                                               volumeIsLocal: { $0.lastPathComponent != "Custom Profile" })
            let localIcon = localOnly.lookup("https://test.example/target").image
            suite.expect(localIcon != nil && localIcon?.width == localIcon?.height,
                         "a nonlocal custom profile is skipped without losing a local site icon")
            let unknown = BrowserFaviconCache(.firefox, library: library, snapshotRoot: snapshots,
                                             volumeIsLocal: { $0.lastPathComponent == "favicons.sqlite" ? nil : true })
            suite.expect(unknown.lookup("https://test.example/target").status == .unavailable,
                         "an unknown database volume is not treated as local")
            let remoteWAL = BrowserFaviconCache(.firefox, library: library, snapshotRoot: snapshots,
                                               volumeIsLocal: { $0.lastPathComponent != "favicons.sqlite-wal" })
            suite.expect(remoteWAL.lookup("https://test.example/target").image?.width != image?.width,
                         "a nonlocal WAL excludes its profile")
            let cancelledRoot = library.appendingPathComponent("Cancelled snapshots")
            var revoked = false
            var copied = false
            _ = BrowserFaviconCache(.firefox, library: library, snapshotRoot: cancelledRoot, volumeIsLocal: { file in
                if file.lastPathComponent == "favicons.sqlite" { revoked = true }
                return true
            }, canRead: {
                if revoked {
                    let files = fm.enumerator(atPath: cancelledRoot.path)?.allObjects as? [String] ?? []
                    copied = copied || files.contains { $0.hasSuffix("favicons.sqlite") }
                }
                return !revoked
            })
            suite.expect(revoked && !copied, "revocation during metadata lookup stops the copy before it starts")
            let wal = physical.appendingPathComponent("growing-wal")
            let size = 3 * 1024 * 1024
            for cancel in [true, false] {
                try Data(count: size).write(to: wal)
                let destination = physical.appendingPathComponent(UUID().uuidString)
                let writer = try FileHandle(forWritingTo: wal)
                defer { try? writer.close() }
                try writer.seekToEnd()
                var remaining = size
                var interrupted = false
                do {
                    try BrowserFaviconCache.copySnapshot(wal, to: destination, remaining: &remaining) {
                        var progress = stat()
                        if !interrupted, lstat(destination.path, &progress) == 0,
                           progress.st_size > 0 && progress.st_size < size {
                            interrupted = true
                            if !cancel { try? writer.write(contentsOf: Data([1])) }
                        }
                        return !cancel || !interrupted
                    }
                    suite.expect(false, "a cancelled or growing WAL must not be accepted")
                } catch {
                    let bytes = try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize
                    suite.expect(interrupted && bytes == size - remaining && bytes != 0
                                 && (cancel ? error is CancellationError && remaining > 0 : remaining == 0),
                                 "partial copies count against the budget and never follow WAL growth")
                }
            }
            func databaseBytes(_ profile: URL) throws -> Int {
                try ["favicons.sqlite", "favicons.sqlite-wal"].reduce(0) { total, name in
                    let file = profile.appendingPathComponent(name)
                    guard fm.fileExists(atPath: file.path) else { return total }
                    return total + (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize!)
                }
            }
            let total = try databaseBytes(standard) + databaseBytes(custom)
            let limited = BrowserFaviconCache(.firefox, library: library, snapshotRoot: snapshots,
                                               snapshotBudget: total - 1)
            let limitedIcon = limited.lookup("https://test.example/target").image
            suite.expect(limitedIcon != nil && limitedIcon?.width == limitedIcon?.height,
                         "the shared budget excludes a profile whose WAL would exceed the remaining bytes")
            let exact = BrowserFaviconCache(.firefox, library: library, snapshotRoot: snapshots,
                                             snapshotBudget: total)
            let exactIcon = exact.lookup("https://test.example/target").image
            suite.expect(exactIcon?.width == 2 * (exactIcon?.height ?? 0),
                         "duplicate profile paths do not consume the budget for an exact match")
            let expired = BrowserFaviconCache(.firefox, library: library, snapshotRoot: snapshots,
                                              snapshotDeadline: .now)
            suite.expect(expired.lookup("https://test.example/target").status == .unavailable,
                         "an expired acquisition deadline prevents Firefox snapshots")

            let registry = firefox.appendingPathComponent("profiles.ini")
            let valid = "[Profile0]\nIsRelative=1\nPath=Profiles/default\n[General]\n"
            try ("[Profile1]\nIsRelative=0\nPath=\(custom.path)\n" + valid)
                .write(to: registry, atomically: true, encoding: .utf8)
            let smaller = BrowserFaviconCache(.firefox, library: library, snapshotRoot: snapshots,
                                              snapshotBudget: try databaseBytes(standard))
            suite.expect(smaller.lookup("https://test.example/").image != nil,
                         "an oversized database and WAL pair leaves the budget for the next profile")
            let starting = firefox.appendingPathComponent("Profiles/starting")
            let bothProfiles = "[Profile1]\nIsRelative=1\nPath=Profiles/starting\n" + valid
            try bothProfiles.write(to: registry, atomically: true, encoding: .utf8)
            let registered = CacheFixture(library: library, snapshots: snapshots)
            let known = registered.cachedImage(for: "https://test.example/")
            suite.expect(known.refreshStatus == .favicon && known.image != nil,
                         "a missing profile does not force retries for exact matches from another profile")
            let early = registered.cachedImage(for: page)
            suite.expect(early.image?.width == fallback?.width && early.refreshStatus == .unavailable,
                         "a registered profile awaiting its directory keeps the fallback provisional")
            try fm.createDirectory(at: starting, withIntermediateDirectories: true)
            let pending = CacheFixture(library: library, snapshots: snapshots)
            let provisional = pending.cachedImage(for: page)
            suite.expect(provisional.image?.width == fallback?.width && provisional.refreshStatus == .unavailable,
                         "a registered local profile awaiting its database keeps a fallback provisional")
            sqlite3_close(try database(starting.appendingPathComponent("favicons.sqlite"), "CREATE TABLE initializing(id);"))
            try valid.replacingOccurrences(of: "Profiles/default", with: "Profiles/starting")
                .write(to: registry, atomically: true, encoding: .utf8)
            let initializing = CacheFixture(library: library, snapshots: snapshots)
            suite.expect(initializing.cachedImage(for: page).status == .unavailable
                         && initializing.cache?.reader.hasDatabases == true
                         && initializing.cache.map { $0.expires <= ContinuousClock.now + retry } == true,
                         "an open database without the favicon schema gets the short retry deadline")
            try bothProfiles.write(to: registry, atomically: true, encoding: .utf8)
            let partial = CacheFixture(library: library, snapshots: snapshots)
            let card = IconsFixture()
            card.reader = partial
            card.page = page
            let tab = SwitcherItem.window(id: 44, title: "Tab", appName: "Firefox", pid: 5,
                                          isOnScreen: true, frame: .zero)
            let target = BrowserFaviconTarget(tab)!
            func refresh() -> CGImage? {
                _ = card.lookup(target, title: tab.title, placement: .init(tab))
                return card.history.cached(target, title: tab.title)?.image
            }
            suite.expect(refresh()?.width == fallback?.width
                         && card.lastWarm[target].map { $0.nextLookup == $0.time + retry } == true
                         && partial.cache.map { $0.expires <= ContinuousClock.now + retry } == true,
                         "another profile's fallback icon cannot hide a failed query from the retry scheduler")
            sqlite3_close(try profile(starting, page: "target", width: 32))
            registered.cache?.expires = .now
            suite.expect(registered.cachedImage(for: page).image?.width == image?.width,
                         "the next acquisition includes the newly created profile")
            pending.cache?.expires = .now
            suite.expect(pending.cachedImage(for: page).image?.width == image?.width,
                         "the next acquisition includes the newly created database")
            let journal = starting.appendingPathComponent("favicons.sqlite-journal")
            try Data().write(to: journal)
            let busy = CacheFixture(library: library, snapshots: snapshots)
            let temporary = busy.cachedImage(for: page)
            try fm.removeItem(at: journal)
            busy.cache?.expires = .now
            suite.expect(temporary.image?.width == fallback?.width && temporary.refreshStatus == .unavailable
                         && busy.cachedImage(for: page).image?.width == image?.width,
                         "a profile skipped during a transaction is retried despite another profile's fallback")
            partial.cache?.expires = .now
            card.lastWarm[target]?.nextLookup = .now
            suite.expect(refresh()?.width == image?.width && card.cacheReads == 2,
                         "the same visible card upgrades its fallback when the exact page becomes queryable")
            initializing.cache?.expires = .now
            suite.expect(initializing.cachedImage(for: page).image?.width == image?.width,
                         "the first retry sees a newly initialized favicon schema")
            sqlite3_close(try database(standard.appendingPathComponent("favicons.sqlite"),
                                       "INSERT INTO moz_pages_w_icons VALUES (1, 'https://test.example/target/');"))
            let updated = BrowserFaviconCache(.firefox, library: library, snapshotRoot: snapshots)
                .lookup("https://test.example/target/")
            suite.expect(updated.image?.width == fallback?.width && updated.refreshStatus == .favicon,
                         "a newly available exact path replaces the slash-stripped fallback")
            try (valid + String(repeating: "#", count: 256 * 1024)).write(to: registry, atomically: true, encoding: .utf8)
            let oversized = BrowserFaviconCache(.firefox, library: library, snapshotRoot: snapshots)
            suite.expect(oversized.lookup("https://test.example/").status == .unavailable,
                         "an oversized registry is rejected even with a valid first profile")

            try (valid + String(repeating: "# comment\n", count: 100)).write(to: registry, atomically: true, encoding: .utf8)
            var parsing = false
            var checks = 0
            var visitedProfile = false
            _ = BrowserFaviconCache(.firefox, library: library, snapshotRoot: snapshots, volumeIsLocal: { file in
                if file.lastPathComponent == "profiles.ini" { parsing = true }
                if file.lastPathComponent == "default" { visitedProfile = true }
                return true
            }, canRead: {
                if parsing { checks += 1 }
                return checks < 10
            })
            suite.expect(checks >= 10 && !visitedProfile, "cancellation during parsing discards earlier profile entries")

            // An empty registry has no profile loop that could mask a missed check.
            try Data().write(to: registry)
            var registryChecked = false
            var stoppedBeforeRead = false
            _ = BrowserFaviconCache(.firefox, library: library, snapshotRoot: snapshots, volumeIsLocal: { file in
                registryChecked = file.lastPathComponent == "profiles.ini"
                return true
            }, canRead: {
                if registryChecked { stoppedBeforeRead = true }
                return !registryChecked
            })
            suite.expect(stoppedBeforeRead, "opt-out during volume validation stops the Firefox registry read")
        } catch {
            suite.expect(false, "Creating browser favicon fixtures: \(error)")
        }
    }
}
