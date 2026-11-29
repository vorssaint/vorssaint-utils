// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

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
        let complete = InstalledApps.usage(of: makeBundle("Complete"), cancel: CleanerSupport.ScanCancellation()) {
            visits += 1
        }
        let everyFile = visits
        suite.expect((complete?.size ?? 0) >= Int64(fileCount * fileSize) && everyFile >= fileCount,
                     "an uncancelled walk visits every file in the bundle and reports its size")

        let stopped = CleanerSupport.ScanCancellation()
        stopped.cancel()
        visits = 0
        let refused = InstalledApps.usage(of: makeBundle("Refused"), cancel: stopped) { visits += 1 }
        suite.expect(refused == nil && visits == 0,
                     "a picker closed before a bundle is reached does not start walking it")

        let interruptedBundle = makeBundle("Interrupted")
        let closing = CleanerSupport.ScanCancellation()
        visits = 0
        let interrupted = InstalledApps.usage(of: interruptedBundle, cancel: closing) {
            visits += 1
            if visits == 3 { closing.cancel() }
        }
        suite.expect(visits == 3 && everyFile > 3,
                     "closing the picker stops the walk at the next file instead of reading the whole bundle")
        suite.expect(interrupted == nil,
                     "a walk stopped part way returns no size, so a partial total is never published")

        visits = 0
        let reopened = InstalledApps.usage(of: interruptedBundle, cancel: CleanerSupport.ScanCancellation()) {
            visits += 1
        }
        suite.expect(reopened?.size == complete?.size && visits == everyFile,
                     "reopening the picker measures a bundle whose walk was stopped in full, never from the partial count")
    }
}
