// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// The uninstaller's per-app size walk runs on real temporary bundles. Closing
/// the picker must stop the walk inside the bundle being measured, and a walk
/// stopped part way never reports, or leaves behind, the size it had counted.
enum AppUsageMeasurementTests {
    static func run(_ suite: TestSuite) {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("vorssaint-usage-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let fileCount = 12
        let fileSize = 64 * 1024
        // Each check gets its own bundle, so nothing one walk measured can
        // answer for another.
        func makeBundle(_ name: String) -> URL {
            let bundle = root.appendingPathComponent("\(name).app", isDirectory: true)
            let resources = bundle.appendingPathComponent("Contents/Resources", isDirectory: true)
            try? fm.createDirectory(at: resources, withIntermediateDirectories: true)
            for index in 0..<fileCount {
                try? Data(repeating: UInt8(index), count: fileSize)
                    .write(to: resources.appendingPathComponent("part-\(index).bin"))
            }
            return bundle
        }

        var visits = 0
        let complete = InstalledApps.usage(of: makeBundle("Complete"), cancel: CleanerSupport.ScanCancellation(),
                                           visited: { visits += 1 })
        let everyFile = visits
        suite.expect((complete?.size ?? 0) >= Int64(fileCount * fileSize) && everyFile >= fileCount,
                     "an uncancelled walk visits every file in the bundle and reports its size")

        let stopped = CleanerSupport.ScanCancellation()
        stopped.cancel()
        visits = 0
        let refused = InstalledApps.usage(of: makeBundle("Refused"), cancel: stopped, visited: { visits += 1 })
        suite.expect(refused == nil && visits == 0,
                     "a picker closed before a bundle is reached does not start walking it")

        let interruptedBundle = makeBundle("Interrupted")
        let closing = CleanerSupport.ScanCancellation()
        visits = 0
        let interrupted = InstalledApps.usage(of: interruptedBundle, cancel: closing, visited: {
            visits += 1
            if visits == 3 { closing.cancel() }
        })
        suite.expect(visits == 3 && everyFile > 3,
                     "closing the picker stops the walk at the next file instead of reading the whole bundle")
        suite.expect(interrupted == nil,
                     "a walk stopped part way returns no size, so a partial total is never published")

        visits = 0
        let reopened = InstalledApps.usage(of: interruptedBundle, cancel: CleanerSupport.ScanCancellation(),
                                           visited: { visits += 1 })
        suite.expect(reopened?.size == complete?.size && visits == everyFile,
                     "reopening the picker measures a bundle whose walk was stopped in full, never from the partial count")

        let missing = root.appendingPathComponent("Missing.app", isDirectory: true)
        let knownDate = Date(timeIntervalSince1970: 1_700_000_000)
        let unavailable = InstalledApps.usage(of: missing, cancel: CleanerSupport.ScanCancellation(),
                                              lastUsedDate: { _ in knownDate })
        suite.expect(unavailable != nil && unavailable?.size == nil && unavailable?.lastUsed == knownDate,
                     "a missing app finishes with no size and retains its independent last-used date")

        let moved = makeBundle("Moved")
        var movedDuringScan = false
        let partial = InstalledApps.usage(of: moved, cancel: CleanerSupport.ScanCancellation(),
                                         lastUsedDate: { _ in knownDate }, visited: {
            if !movedDuringScan {
                movedDuringScan = (try? fm.moveItem(at: moved, to: root.appendingPathComponent("New.app"))) != nil
            }
        })
        suite.expect(movedDuringScan && partial != nil && partial?.size == nil && partial?.lastUsed == knownDate,
                     "an error after a scan started discards the partial byte total without discarding the date")

        let linked = root.appendingPathComponent("Linked.app", isDirectory: true)
        let original = linked.appendingPathComponent("asset")
        do {
            try fm.createDirectory(at: linked, withIntermediateDirectories: true)
            try Data(repeating: 7, count: fileSize).write(to: original)
            try fm.linkItem(at: original, to: linked.appendingPathComponent("hard-link"))
            try fm.createSymbolicLink(at: linked.appendingPathComponent("outside"),
                                      withDestinationURL: interruptedBundle)
            var directory = stat(), file = stat()
            let linkedSize = InstalledApps.usage(of: linked, cancel: CleanerSupport.ScanCancellation())?.size
            suite.expect(lstat(linked.path, &directory) == 0 && lstat(original.path, &file) == 0
                         && linkedSize == (directory.st_blocks + file.st_blocks) * Int64(S_BLKSIZE),
                         "hard links share one allocation and symbolic links never charge their target to the app")
        } catch {
            suite.expect(false, "hard-link fixture could not be created: \(error)")
        }

        // Framework bundles expose symlinks beside the real Versions directory.
        let framework = root.appendingPathComponent("Browser.app/Contents/Frameworks/Browser.framework")
        let resources = framework.appendingPathComponent("Versions/A/Resources")
        do {
            try fm.createDirectory(at: resources, withIntermediateDirectories: true)
            try fm.createSymbolicLink(atPath: framework.appendingPathComponent("Resources").path,
                                      withDestinationPath: "Versions/A/Resources")
            let payload = resources.appendingPathComponent("asset")
            try Data(repeating: 9, count: fileSize).write(to: payload)
            var info = stat()
            let size = InstalledApps.usage(of: framework, cancel: CleanerSupport.ScanCancellation())?.size
            suite.expect(lstat(payload.path, &info) == 0 && info.st_blocks > 0
                         && (size ?? 0) >= info.st_blocks * Int64(S_BLKSIZE),
                         "a framework symlink leaves the files under its sibling Versions directory measurable")
        } catch {
            suite.expect(false, "framework size fixture could not be created: \(error)")
        }

        func app(_ url: URL, usage: InstalledApps.Usage? = nil) -> InstalledApps.InstalledApp {
            InstalledApps.InstalledApp(id: url.path, name: url.lastPathComponent,
                                       bundleID: nil, url: url, isSystem: false, usage: usage)
        }
        var results: [String: InstalledApps.Usage] = [:]
        InstalledApps.measureUsage(of: [app(missing), app(interruptedBundle)], cancel: CleanerSupport.ScanCancellation()) {
            results.merge($0) { _, latest in latest }
        }
        suite.expect(results[missing.path] != nil && results[missing.path]?.size == nil
                     && results[interruptedBundle.path]?.size == reopened?.size,
                     "an unavailable app completes without preventing measurement of the next app")
        let pending = app(root.appendingPathComponent("A.app"))
        let unknownSize = app(missing, usage: unavailable)
        let knownSize = app(linked, usage: .init(size: 10, lastUsed: knownDate.addingTimeInterval(10)))
        let rows = [pending, unknownSize, knownSize]
        suite.expect(AppListSort.sorted(rows, by: .lastUsed).map(\.id) == [unknownSize.id, knownSize.id, pending.id]
                     && AppListSort.sorted(rows, by: .size).map(\.id) == [knownSize.id, unknownSize.id, pending.id],
                     "last-used ordering honors a known date even without size and pending rows remain last")
    }
}
