// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Covers libproc-first memory enumeration and `ps` fallback merging so
/// processes past line 120 (>2 GiB RSS or large Metal footprint with small RSS)
/// and other-user system daemons are both retained.
enum ProcessMemoryTests {
    static func run(_ suite: TestSuite) {
        // Build a synthetic ps output with 500 ordinary rows followed by a
        // >2 GiB RSS process and a low-RSS Metal process well past line 120.
        var lines = ["  PID    RSS COMM"]
        for i in 1...500 {
            lines.append("  \(1000 + i)  50000 HelperApp\(i)")
        }
        lines.append("  76719 3118688 splash")
        lines.append("  76708    3632 python3")
        lines.append("    402   71456 WindowServer")
        lines.append("    999       0 zero_rss")
        let psOutput = lines.joined(separator: "\n")

        let psRows = Sampler.parsePSMemoryRows(psOutput)
        suite.expect(psRows.count == 503, "all non-zero ps rows are parsed without a 120-row cutoff")
        suite.expect(psRows.contains { $0.pid == 76719 && $0.name == "splash" },
                     "process with >2 GiB RSS past row 120 is parsed")
        suite.expect(psRows.contains { $0.pid == 76708 && $0.name == "python3" },
                     "low-RSS process past row 120 is parsed")
        suite.expect(!psRows.contains { $0.pid == 999 },
                     "zero-RSS ps row is ignored")

        let splashFootprint: Double = 15_570_000_000
        let bridgeFootprint: Double = 315_000_000
        let merged = Sampler.mergeMemorySamples(
            footprints: [76719: splashFootprint, 76708: bridgeFootprint, 88888: 64_000_000],
            psRows: psRows
        )
        let byPid = Dictionary(uniqueKeysWithValues: merged.map { ($0.pid, $0) })

        suite.expect(byPid[76719]?.value == splashFootprint && byPid[76719]?.name == "splash",
                     "libproc footprint overrides RSS for >2 GiB process and preserves ps name")
        suite.expect(byPid[76708]?.value == bridgeFootprint && byPid[76708]?.name == "python3",
                     "low-RSS Metal process keeps its libproc footprint and ps name")
        suite.expect(byPid[402]?.value == 71_456 * 1024 && byPid[402]?.name == "WindowServer",
                     "other-user process missing from footprints falls back to ps RSS")
        suite.expect(byPid[88888]?.value == 64_000_000 && byPid[88888]?.name == "pid 88888",
                     "footprint-only process missing from ps is retained with pid fallback name")

        // If /bin/ps fails and returns no rows, footprints still populate the list.
        let footprintOnly = Sampler.mergeMemorySamples(
            footprints: [76719: splashFootprint],
            psRows: []
        )
        suite.expect(footprintOnly.count == 1
                     && footprintOnly[0].pid == 76719
                     && footprintOnly[0].value == splashFootprint,
                     "empty ps output still returns libproc footprints")

        // Zero or negative footprints must not suppress a valid ps fallback row.
        let ignoredZero = Sampler.mergeMemorySamples(
            footprints: [402: 0],
            psRows: [ProcessUsage(pid: 402, name: "WindowServer", value: 71_456 * 1024)]
        )
        suite.expect(ignoredZero.count == 1
                     && ignoredZero[0].pid == 402
                     && ignoredZero[0].value == 71_456 * 1024,
                     "non-positive footprint falls back to valid ps RSS row")

        // Live sanity check: our own process exposes a positive footprint via libproc.
        let selfPid = getpid()
        let live = Sampler.memoryFootprintsPerPid()
        suite.expect((live[selfPid] ?? 0) > 0,
                     "memoryFootprintsPerPid reports positive footprint for the current process")
    }
}
