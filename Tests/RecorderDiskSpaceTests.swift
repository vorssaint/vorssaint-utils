// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum RecorderDiskSpaceTests {
    static func run(_ suite: TestSuite) {
        for estimate: Int64? in [nil, -1, 0] {
            func space(_ raw: Int?) -> Int64 {
                RecorderTakeStore.availableBytes(important: estimate, raw: raw)
            }
            let label = "important-use estimate \(String(describing: estimate))"
            suite.expect(space(nil) == 0 && space(-1) == 0 && space(0) == 0,
                         "\(label) never turns unknown or exhausted space into available bytes")
            suite.expect(RecorderSupport.canStart(freeBytes: space(2_000_000_000))
                         && !RecorderSupport.canStart(freeBytes: space(1_999_999_999)),
                         "\(label) preserves the two GB startup threshold")
            suite.expect(!RecorderSupport.shouldStopForDisk(freeBytes: space(500_000_000))
                         && RecorderSupport.shouldStopForDisk(freeBytes: space(499_999_999)),
                         "\(label) still stops a recording when physical space runs low")
            suite.expect(RecorderTakeStore.canImport(fileSize: 100, availableBytes: space(500_000_100))
                         && !RecorderTakeStore.canImport(fileSize: 100, availableBytes: space(500_000_099)),
                         "\(label) reserves 500 MB after the entire file fits")
        }
        suite.expect(RecorderTakeStore.availableBytes(important: 2_000_000_000, raw: 10) == 2_000_000_000,
                     "reclaimable space still counts when macOS provides an estimate")
        suite.expect(RecorderTakeStore.availableBytes(important: 1, raw: 3_000_000_000) == 1,
                     "an explicit low positive estimate still prevents a copy")

        let manager = FileManager.default
        let parent = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let root = parent.appendingPathComponent("Recordings", isDirectory: true)
        defer { try? manager.removeItem(at: parent) }
        let store = RecorderTakeStore(root: root)
        suite.expect(store.freeBytes() > 0 && !manager.fileExists(atPath: parent.path),
                     "checking a new destination finds its volume without creating the recording folder")
        do {
            try Data([1]).write(to: URL(fileURLWithPath: parent.path, isDirectory: false))
            suite.expect(store.freeBytes() == 0,
                         "a blocked recording path cannot borrow the home volume's space")
        } catch {
            suite.expect(false, "failed to create the blocked recording path: \(error)")
        }
    }

    /// Capture both system readings on failure without changing the copy decision.
    static func readings(at directory: URL) -> String {
        var probe = directory
        probe.removeAllCachedResourceValues()
        let important = try? probe.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        let raw = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        return "important \(String(describing: important)), raw \(String(describing: raw))"
    }
}
