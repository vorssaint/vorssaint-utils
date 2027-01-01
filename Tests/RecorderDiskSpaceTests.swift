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

        // Another process can fill the disk faster than macOS gives purgeable
        // files up: 135 MB of real room was measured beside a 3 GB estimate.
        suite.expect(RecorderSupport.shouldStopForDisk(freeBytes: 3_000_000_000, physicalBytes: 135_000_000)
                     && RecorderSupport.shouldStopForDisk(freeBytes: 3_000_000_000, physicalBytes: 249_999_999)
                     && RecorderSupport.shouldStopForDisk(freeBytes: 3_000_000_000, physicalBytes: 0),
                     "reclaimable space cannot keep a recording running on a disk without real room")
        suite.expect(!RecorderSupport.shouldStopForDisk(freeBytes: 3_000_000_000, physicalBytes: 250_000_000)
                     && !RecorderSupport.shouldStopForDisk(freeBytes: 3_000_000_000, physicalBytes: nil),
                     "enough real room, or a volume that does not report it, never stops a recording")
        suite.expect(!RecorderSupport.canStart(freeBytes: 3_000_000_000, physicalBytes: 499_999_999)
                     && RecorderSupport.canStart(freeBytes: 3_000_000_000, physicalBytes: 500_000_000)
                     && RecorderSupport.canStart(freeBytes: 3_000_000_000, physicalBytes: nil)
                     && !RecorderSupport.canStart(freeBytes: 1_999_999_999, physicalBytes: 3_000_000_000),
                     "a recording that would be stopped at once is refused before it starts")
        suite.expect(RecorderSupport.shouldStopForDisk(freeBytes: 499_999_999, physicalBytes: 3_000_000_000),
                     "a low estimate still stops a recording")

        let manager = FileManager.default
        let parent = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let root = parent.appendingPathComponent("Recordings", isDirectory: true)
        defer { try? manager.removeItem(at: parent) }
        let store = RecorderTakeStore(root: root)
        suite.expect(store.freeBytes() > 0 && (store.physicalBytes() ?? 0) > 0 && !manager.fileExists(atPath: parent.path),
                     "checking a new destination finds its volume without creating the recording folder")
        do {
            try Data([1]).write(to: URL(fileURLWithPath: parent.path, isDirectory: false))
            suite.expect(store.freeBytes() == 0 && store.physicalBytes() == nil,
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
