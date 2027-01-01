// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CryptoKit
import Foundation

/// Owned by the monitor's serial sampling queue. Reuse real capacity readings:
/// never poll a disk or wake the monitor just to fill the graph.
struct DiskCapacityHistory {
    struct Point: Codable, Equatable {
        let date: Date
        let fraction: Double
        // Only set after a missed minute. Older caches omit this field.
        var gapBefore: Bool?
    }

    enum Period: Int, CaseIterable {
        case hour = 1, day = 24, week = 168, month = 720
        var duration: TimeInterval { TimeInterval(rawValue) * 3600 }
    }

    private let cache: URL?
    private var volumes: [String: [Point]] = [:]
    // Eviction can remove an in-memory series before the next cache write.
    private var checkpointKeys: Set<String> = []
    private var lastSaveAttempt: Date?
    private var saveFailed = false
    private var lastTrim: Date?
    private static let volumeLimit = 16

    init(cache: URL? = cacheURL) {
        self.cache = cache
    }

    /// A volume may be replaced at the same path while sampling is paused.
    mutating func didUnmount(at path: String) {
        for key in volumes.keys where key.hasPrefix("mount:") && key.hasSuffix(":" + path) {
            volumes[key] = nil
        }
    }

    /// Cloned volumes can share a UUID. Once a collision is observed there is
    /// no safe owner for the old series. Keep each mount separate and in memory
    /// until it disappears, even when the other clone disconnects first.
    private mutating func volumeKeys(for devices: [DiskDeviceReading]) -> [String] {
        let counts = Dictionary(grouping: devices.compactMap(\.volumeUUID), by: { $0 })
        return devices.map { disk in
            guard let uuid = disk.volumeUUID, !uuid.isEmpty else { return "mount:" + disk.id }
            let key = Data(SHA256.hash(data: Data(uuid.utf8))).base64EncodedString()
            let temporary = "mount:" + key + ":" + disk.id
            if counts[uuid]?.count != 1 {
                // Drop the ambiguous series from disk on this sample too. A
                // relaunch before the next scheduled save may see just one clone.
                volumes[key] = nil
                if checkpointKeys.contains(key) && !saveFailed { lastSaveAttempt = nil }
                return temporary
            }
            return volumes[temporary] == nil ? key : temporary
        }
    }

    mutating func record(_ reading: inout DiskReading, at now: Date) {
        if lastTrim == nil { restore() }
        let keys = volumeKeys(for: reading.devices)
        if lastTrim.map({ !Self.sameMinute($0, now) || now < $0 }) ?? true {
            volumes = volumes.compactMapValues { points in
                let kept = Self.retained(points, at: now)
                return kept.isEmpty ? nil : kept
            }
            lastTrim = now
        }
        for key in volumes.keys where key.hasPrefix("mount:") && !keys.contains(key) {
            volumes[key] = nil
        }

        for index in reading.devices.indices {
            let key = keys[index]
            var point = Point(date: now, fraction: reading.devices[index].usedFraction)
            if let last = volumes[key]?.last {
                if Self.sameMinute(last.date, now) {
                    point.gapBefore = last.gapBefore
                    volumes[key]?.removeLast()
                } else if !Self.sameMinute(last.date.addingTimeInterval(60), now) {
                    point.gapBefore = true
                }
            }
            volumes[key, default: []].append(point)
            reading.devices[index].capacityHistory = volumes[key] ?? []
        }
        // Keep recently attached disks across remounts, with a fixed upper
        // bound even if many different disk images were opened this month.
        if volumes.count > Self.volumeLimit {
            // All live readings have the same timestamp. Respect the sampler's
            // internal-first order rather than evicting a random active disk.
            let active = Set(keys.prefix(Self.volumeLimit))
            let oldest = volumes.keys.filter { !active.contains($0) }.sorted {
                let a = volumes[$0]?.last?.date ?? .distantPast
                let b = volumes[$1]?.last?.date ?? .distantPast
                return a == b ? $0 < $1 : a < b
            }
            for key in oldest.prefix(volumes.count - Self.volumeLimit) { volumes[key] = nil }
        }
        // Retry failed invalidations even if a clone disappears in the meantime.
        // Bound retries so an unavailable cache never causes a write on every tick.
        let interval: TimeInterval = saveFailed ? 60 : 900
        if let cache, lastSaveAttempt.map({ now.timeIntervalSince($0) >= interval || now < $0 }) ?? true {
            saveFailed = !save(to: cache)
            lastSaveAttempt = now
        }
    }

    private static func sameMinute(_ a: Date, _ b: Date) -> Bool {
        floor(a.timeIntervalSinceReferenceDate / 60) == floor(b.timeIntervalSinceReferenceDate / 60)
    }

    /// Minute samples for an hour, ten-minute samples for a day, then hourly.
    /// Keep an actual reading and its original date, never a synthetic average.
    private static func resolution(age: TimeInterval) -> TimeInterval {
        if age <= Period.hour.duration { return 60 }
        if age <= Period.day.duration { return 600 }
        return 3600
    }

    static func retained(_ points: [Point], at now: Date) -> [Point] {
        var kept: [Point] = []
        for point in points.reversed() {
            let age = now.timeIntervalSince(point.date)
            guard (0...Period.month.duration).contains(age), (0...1).contains(point.fraction) else { continue }
            let step = resolution(age: age)
            if let next = kept.last,
               floor(point.date.timeIntervalSinceReferenceDate / step) >= floor(next.date.timeIntervalSinceReferenceDate / step) {
                // The last sample in a bucket inherits all breaks in that bucket.
                if point.gapBefore == true { kept[kept.count - 1].gapBefore = true }
                continue
            }
            kept.append(point)
        }
        return kept.reversed()
    }

    /// An interval without a reading (e.g. sleep or unmount) must not look
    /// like a steady usage level or a drop to zero.
    static func segments(_ points: [Point], period: Period) -> [[Point]] {
        guard let end = points.last?.date else { return [] }
        var segments: [[Point]] = []
        for point in points where end.timeIntervalSince(point.date) <= period.duration {
            if point.gapBefore != true, let previous = segments.last?.last {
                let step = resolution(age: end.timeIntervalSince(previous.date))
                let delta = floor(point.date.timeIntervalSinceReferenceDate / step)
                    - floor(previous.date.timeIntervalSinceReferenceDate / step)
                if delta <= 1 {
                    segments[segments.count - 1].append(point)
                    continue
                }
            }
            segments.append([point])
        }
        return segments
    }

    /// Hit test in the exact same coordinates as the rendered line. Only a
    /// short run's visible dot extends its hit area past the sample dates.
    struct Plot {
        let width: CGFloat
        let end: Date
        let period: Period
        static let dotRadius: CGFloat = 2
        private let inset: CGFloat = 3
        private var span: CGFloat { max(0, width - 2 * inset) }

        func x(_ point: Point) -> CGFloat {
            inset + CGFloat(1 + point.date.timeIntervalSince(end) / period.duration) * span
        }

        func sample(at position: CGFloat, in segments: [[Point]]) -> Point? {
            guard span > 0 else { return nil }
            let target = min(max(position, inset), inset + span)
            var nearest: Point?
            var distance = CGFloat.infinity
            for segment in segments {
                guard let first = segment.first, let last = segment.last else { continue }
                let left = x(first), right = x(last)
                let onDot = right - left < Self.dotRadius && abs(target - right) <= Self.dotRadius
                guard onDot || (left...right).contains(target) else { continue }
                for point in segment {
                    let delta = abs(target - x(point))
                    if delta < distance {
                        distance = delta
                        nearest = point
                    }
                }
            }
            return nearest
        }
    }

    private static var cacheURL: URL? {
        guard let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
              let bundleID = Bundle.main.bundleIdentifier else { return nil }
        return root.appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("DiskCapacity", isDirectory: true)
            .appendingPathComponent("history.plist")
    }

    private mutating func restore() {
        guard let cache, let size = try? cache.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size < 2_000_000, let data = try? Data(contentsOf: cache),
              let saved = try? PropertyListDecoder().decode([String: [Point]].self, from: data),
              saved.count <= Self.volumeLimit else { return }
        volumes = saved.filter { Data(base64Encoded: $0.key)?.count == 32 }
        checkpointKeys = Set(volumes.keys)
    }

    private mutating func save(to cache: URL) -> Bool {
        let folder = cache.deletingLastPathComponent()
        let saved = volumes.filter { !$0.key.hasPrefix("mount:") }
        guard let data = try? PropertyListEncoder().encode(saved),
              PrivateFileStore.createDirectory(at: folder, container: folder),
              PrivateFileStore.write(data, to: cache) else { return false }
        checkpointKeys = Set(saved.keys)
        return true
    }
}
