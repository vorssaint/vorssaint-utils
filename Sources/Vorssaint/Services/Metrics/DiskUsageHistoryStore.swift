// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// A 30-day disk-usage-percentage history, persisted across launches.
///
/// This is deliberately not another `MetricHistory` ring buffer: those hold a
/// few minutes of samples in memory only, which is right for CPU/GPU/memory/
/// network (they move fast enough that a short rolling window shows a real
/// shape) but wrong for disk usage — it moves so slowly that a short window
/// is indistinguishable from a flat line. iStat Menus' own disk history goes
/// out to 30 days for the same reason. So this stores far fewer, far more
/// widely spaced samples (one per hour, ~720 over 30 days) in a small JSON
/// file that survives app relaunches, rather than a fast in-memory buffer
/// that doesn't need to.
final class DiskUsageHistoryStore {
    struct Sample: Codable {
        let timestamp: Date
        let fraction: Double
    }

    private static let sampleInterval: TimeInterval = 3600 // 1 hour
    private static let retentionInterval: TimeInterval = 30 * 24 * 3600 // 30 days
    /// The least time the graph spans, so a new history grows in from the
    /// right instead of stretching its first hour across the whole plot.
    private static let minimumSpan: TimeInterval = 24 * 3600
    private static let fileName = "disk-usage-history.json"

    /// Oldest → newest. May briefly hold samples dated after the current
    /// time, if the clock was set back after they were recorded.
    private(set) var samples: [Sample]
    private let fileURL: URL?

    static var defaultFileURL: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent(fileName)
    }

    init(fileURL url: URL? = defaultFileURL) {
        fileURL = url
        if let url, let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([Sample].self, from: data) {
            samples = decoded.sorted { $0.timestamp < $1.timestamp }
        } else {
            samples = []
        }
    }

    /// Records `fraction` unless a sample already exists within an hour of
    /// `now`, then prunes anything older than 30 days and persists. Safe to
    /// call on every regular monitor tick — most calls are no-ops until the
    /// hour is up.
    ///
    /// The distance is measured in both directions: with the clock set back,
    /// the newest sample is in the future, and waiting for the time to catch
    /// up with it would stop recording. Those later samples are kept, because
    /// it may be the earlier time that is wrong.
    func record(fraction: Double, now: Date = Date()) {
        guard !samples.contains(where: { abs(now.timeIntervalSince($0.timestamp)) < Self.sampleInterval }) else {
            return
        }
        let index = samples.firstIndex { $0.timestamp > now } ?? samples.endIndex
        samples.insert(Sample(timestamp: now, fraction: fraction), at: index)
        let cutoff = now.addingTimeInterval(-Self.retentionInterval)
        samples.removeAll { $0.timestamp < cutoff }
        save()
    }

    /// The history as unbroken runs of points in a unit square: x is the
    /// sample's place in time (1 is the newest), y the used fraction. Hours
    /// without a sample (asleep, shut down, app not running) separate runs,
    /// so they show as blank space rather than as a steady level.
    ///
    /// A run too short to see is widened to `minimumWidth`, which also makes
    /// the very first sample visible right away.
    func plotRuns(now: Date = Date(), minimumWidth: CGFloat = 0.08) -> [[CGPoint]] {
        // An hour's tolerance keeps small clock corrections from hiding the
        // newest sample; anything later belongs to a clock since set back.
        let latest = now.addingTimeInterval(Self.sampleInterval)
        let visible = samples.filter { $0.timestamp < latest }
        guard let first = visible.first, let last = visible.last else { return [] }
        let span = max(Self.minimumSpan, last.timestamp.timeIntervalSince(first.timestamp))

        var runs: [[CGPoint]] = []
        var previous: Date?
        for sample in visible {
            let point = CGPoint(x: 1 + CGFloat(sample.timestamp.timeIntervalSince(last.timestamp) / span),
                                y: CGFloat(min(1, max(0, sample.fraction))))
            // Samples land a little over an hour apart, so only a missed one
            // counts as a gap.
            if let previous, sample.timestamp.timeIntervalSince(previous) <= Self.sampleInterval * 2 {
                runs[runs.count - 1].append(point)
            } else {
                runs.append([point])
            }
            previous = sample.timestamp
        }
        return runs.map { run in
            guard let start = run.first, let end = run.last, end.x - start.x < minimumWidth else { return run }
            let left = max(0, end.x - minimumWidth)
            return [CGPoint(x: left, y: start.y)] + run.filter { $0.x > left }
                + (end.x < minimumWidth ? [CGPoint(x: minimumWidth, y: end.y)] : [])
        }
    }

    private func save() {
        guard let fileURL else { return }
        let container = fileURL.deletingLastPathComponent()
        guard let data = try? JSONEncoder().encode(samples) else { return }
        PrivateFileStore.createDirectory(at: container, container: container)
        PrivateFileStore.write(data, to: fileURL)
    }
}
