// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SQLite3

enum BrowserFaviconCacheTests {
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
            let touch = cache.lookup("https://touch.example/path")
            suite.expect(touch.status == .touchIcon && touch.image != nil
                         && cache.lookup("https://touch.example:8443/path").image == nil
                         && cache.lookup("https://sub.touch.example/").image == nil,
                         "Safari falls back to a local Touch Icon only for the matching host and standard port")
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
            suite.expect(cache.lookup("https://touch.example/path").image == nil
                         && cache.lookup(safariPage).image != nil,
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
            let image = firefoxCache.lookup("https://test.example/target#section").image
            suite.expect(firefoxCache.lookup("https://malformed.example/").status == .missing,
                         "Firefox ignores image bytes stored as text with embedded NULs")
            suite.expect(image?.width == 2 * (image?.height ?? 0),
                         "Firefox prefers an exact page in a custom profile's WAL over another profile's root")
            let fallback = firefoxCache.lookup("https://test.example/missing").image
            suite.expect(fallback != nil && fallback?.width == fallback?.height,
                         "Firefox falls back to the registered relative profile's site icon")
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
