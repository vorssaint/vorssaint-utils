// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Runs the production disk usage history against a file of its own.
enum DiskUsageHistoryTests {
    private static let hour: TimeInterval = 3600
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    static func run(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("disk-usage-history-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var files = 0
        func newFile() -> URL {
            files += 1
            return folder.appendingPathComponent("\(files).json")
        }
        func at(_ hours: Double) -> Date { start.addingTimeInterval(hours * hour) }

        // MARK: First hour
        let fresh = DiskUsageHistoryStore(fileURL: newFile())
        suite.expect(fresh.plotRuns(now: start).isEmpty, "a history without samples plots nothing")
        fresh.record(fraction: 0.6, now: start)
        let first = fresh.plotRuns(now: start)
        suite.expect(first.count == 1 && first[0].count == 2, "the first sample is visible at once")
        suite.expectClose(Double(first[0][0].x), 0.92, "the first sample is a narrow column")
        suite.expectClose(Double(first[0][1].x), 1, "the first sample sits at the newest edge")
        suite.expect(first[0].allSatisfy { abs($0.y - 0.6) < 0.0001 }, "the first sample keeps its level")
        fresh.record(fraction: 0.9, now: at(0.5))
        suite.expect(fresh.samples.count == 1, "a second reading within the hour is not recorded")
        for index in 1...6 { fresh.record(fraction: 0.6, now: at(Double(index))) }
        suite.expectClose(Double(fresh.plotRuns(now: at(6))[0][0].x), 0.75,
                          "six hours fill a quarter of the first day's span")

        // MARK: Gaps
        let gapFile = newFile()
        let gapped = DiskUsageHistoryStore(fileURL: gapFile)
        for index in 0...100 { gapped.record(fraction: 0.5, now: at(Double(index))) }
        for index in 300...400 { gapped.record(fraction: 0.8, now: at(Double(index))) }
        let runs = gapped.plotRuns(now: at(400))
        suite.expect(runs.count == 2, "hours without samples split the graph")
        suite.expectClose(Double(runs[0].last?.x ?? -1), 0.25, "the earlier run ends where its time does")
        suite.expectClose(Double(runs.last?.first?.x ?? -1), 0.75, "the later run starts after the whole gap")
        suite.expectClose(Double(runs[0][0].x), 0, "the oldest sample is at the left edge")
        let late = DiskUsageHistoryStore(fileURL: newFile())
        for index in 0...30 { late.record(fraction: 0.5, now: at(Double(index) * 1.05)) }
        suite.expect(late.plotRuns(now: at(31.5)).count == 1, "samples a few minutes late are not gaps")
        let isolated = DiskUsageHistoryStore(fileURL: newFile())
        for index in [0.0, 50, 100] { isolated.record(fraction: 0.5, now: at(index)) }
        let columns = isolated.plotRuns(now: at(100))
        suite.expect(columns.count == 3 && columns.allSatisfy {
            let width = ($0.last?.x ?? 0) - ($0.first?.x ?? 0)
            return abs(width - 0.08) < 0.0001 && $0.allSatisfy { (0...1).contains($0.x) }
        }, "an isolated sample is a visible column inside the plot, at either edge too")

        // MARK: Clock changes
        let clock = DiskUsageHistoryStore(fileURL: newFile())
        for index in 0...5 { clock.record(fraction: 0.5, now: at(100 + Double(index))) }
        clock.record(fraction: 0.7, now: at(50))
        clock.record(fraction: 0.7, now: at(51))
        suite.expect(clock.samples.count == 8, "recording goes on after the clock is set back")
        suite.expect(clock.samples.map(\.timestamp) == clock.samples.map(\.timestamp).sorted(),
                     "samples stay in time order after the clock is set back")
        suite.expect(clock.plotRuns(now: at(51)).joined().allSatisfy { abs($0.y - 0.7) < 0.0001 },
                     "samples dated after the current time are not drawn")
        suite.expect(clock.plotRuns(now: at(105)).count == 2, "they are drawn again once the clock is right")
        suite.expect(clock.plotRuns(now: at(104.9)).last?.last.map { $0.y == 0.5 } == true,
                     "a small clock correction does not hide the newest sample")

        // MARK: Storage
        suite.expect(DiskUsageHistoryStore(fileURL: gapFile).plotRuns(now: at(400)) == runs,
                     "a saved history, gaps included, survives a relaunch")
        let mode = (try? FileManager.default.attributesOfItem(atPath: gapFile.path))?[.posixPermissions] as? Int
        suite.expect(mode == 0o600, "the history file is readable only by its owner")
        gapped.record(fraction: 0.8, now: at(31 * 24))
        suite.expect(gapped.samples.first.map { $0.timestamp >= at(24) } == true,
                     "samples older than 30 days are dropped")
    }
}
