// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Runs the production volume reader, sampler and alert selector with scripted
/// Foundation resource values. No disks are mounted and no notifications are sent.
enum DiskCapacityTests {
    struct ResourceValues {
        var volumeName: String? = "External"
        var volumeLocalizedName: String?
        var volumeTotalCapacity: Int? = 1_000_000_000_000
        var volumeAvailableCapacity: Int? = 900_000_000_000
        var volumeAvailableCapacityForImportantUsage: Int64?
        var volumeIsInternal: Bool? = false
        var volumeIsReadOnly: Bool? = false
        var volumeIsRemovable: Bool? = true
        var volumeIsEjectable: Bool? = true
        var volumeIsLocal: Bool? = true
        var volumeUUIDString: String? = "external-volume"
    }

    struct URL {
        var path = "/Volumes/External"
        var values = ResourceValues()
        var lastPathComponent: String { (path as NSString).lastPathComponent }

        func resourceValues(forKeys keys: Set<URLResourceKey>) throws -> ResourceValues {
            if keys.contains(.volumeAvailableCapacityForImportantUsageKey) {
                Fixture.importantReads.append(path)
            }
            return values
        }
    }

    struct FileManager {
        static let `default` = FileManager()
        func mountedVolumeURLs(includingResourceValuesForKeys keys: [URLResourceKey],
                               options: Foundation.FileManager.VolumeEnumerationOptions) -> [URL]? {
            Fixture.volumes
        }
    }

    class Fixture {
        static var volumes: [URL] = []
        static var importantReads: [String] = []
        static var metadataReads = 0
        static let metadataRefreshInterval: TimeInterval = 30
        static let backgroundMetadataRefreshInterval: TimeInterval = 3600
        var metadataCache: [String: (metadata: Sampler.DiskMetadata, updatedAt: TimeInterval, isFull: Bool)] = [:]

        static func diskutilInfo(for path: String) -> Sampler.DiskMetadata {
            metadataReads += 1
            return Sampler.DiskMetadata()
        }
        static func statfsIdentity(for path: String) -> (bsdName: String?, fileSystemType: String?) {
            ("disk4s1", path == "/" ? "apfs" : "exfat")
        }
        static func readCounters() -> [String: DiskIOCounters] { [:] }
        func ratesAndTotals(for diskID: String, counters: DiskIOCounters, now: TimeInterval)
            -> (readBytesPerSec: Double?, writeBytesPerSec: Double?, totalRead: UInt64?, totalWritten: UInt64?) {
            (nil, nil, nil, nil)
        }
    }

    final class Delivery {
        var diskAlertGate = DiskAlertGate()
        static var now = Date(timeIntervalSince1970: 0)
        enum Notifier {
            static var requests: [(body: String, completion: (Bool) -> Void)] = []
            static func post(title: String, body: String, completion: @escaping (Bool) -> Void) {
                requests.append((body, completion))
            }
        }
    }

    static func run(_ suite: TestSuite) {
        defer {
            Fixture.volumes = []
            Fixture.importantReads = []
            Fixture.metadataReads = 0
        }
        let sampler = Sampler()
        var external = URL()
        var now: TimeInterval = 0

        func sample(_ volumes: [URL]) -> DiskReading {
            Fixture.volumes = volumes
            now += 1
            return sampler.sample(now: now, refreshMetadata: false)
        }
        func lowDisk(_ reading: DiskReading?) -> String? {
            var gate = DiskAlertGate()
            return gate.next(from: reading, threshold: 10, now: Date(timeIntervalSince1970: 0))?.name
        }

        // The purge estimate must not replace a larger, current free count.
        let importantValues: [Int64?] = [1_000_000_000, 0, nil]
        for important in importantValues {
            external.values.volumeAvailableCapacityForImportantUsage = important
            let reading = sample([external])
            suite.expect(reading.devices.first?.freeBytes == 900_000_000_000,
                         "an external volume keeps its 900 GB free when the important-use value is smaller or absent")
            suite.expect(reading.devices.first?.usedBytes == 100_000_000_000,
                         "the external volume reports physical used space consistently")
            suite.expect(lowDisk(reading) == nil,
                         "a nearly empty exFAT reading does not trigger the low-space alert")
        }
        suite.expect(Fixture.metadataReads == 1,
                     "repeated samples reuse identity metadata while reading capacity again")

        external.values.volumeAvailableCapacity = 0
        external.values.volumeAvailableCapacityForImportantUsage = 0
        let full = sample([external])
        suite.expect(full.devices.first?.freeBytes == 0 && lowDisk(full) == "External",
                     "a fresh zero remains full and alerts even with metadata cached from an earlier empty-disk sample")
        external.values.volumeAvailableCapacity = 1_000_000_000_000
        let empty = sample([external])
        suite.expect(empty.devices.first?.usedBytes == 0 && lowDisk(empty) == nil,
                     "a fresh zero used count stays empty instead of falling back to cached usage")

        external.values.volumeAvailableCapacity = 100_000_000_000
        external.values.volumeAvailableCapacityForImportantUsage = nil
        suite.expect(lowDisk(sample([external])) == nil, "exactly 10 percent free does not alert")
        external.values.volumeAvailableCapacity = 99_999_999_999
        suite.expect(lowDisk(sample([external])) == "External", "an external volume below 10 percent still alerts")

        var internalVolume = URL(path: "/")
        internalVolume.values.volumeName = "Internal"
        internalVolume.values.volumeUUIDString = "internal-volume"
        internalVolume.values.volumeIsInternal = true
        internalVolume.values.volumeIsRemovable = false
        internalVolume.values.volumeAvailableCapacity = 20_000_000_000
        internalVolume.values.volumeAvailableCapacityForImportantUsage = 200_000_000_000
        let purgeable = sample([internalVolume])
        suite.expect(purgeable.devices.first?.freeBytes == 200_000_000_000
                     && purgeable.devices.first?.usedBytes == 980_000_000_000
                     && purgeable.devices.first?.purgeableBytes == 180_000_000_000,
                     "APFS retains reclaimable space without subtracting it from physical usage")
        suite.expect(lowDisk(purgeable) == nil, "reclaimable space still prevents a premature APFS alert")

        let mixed = sample([external, internalVolume])
        suite.expect(mixed.devices.first?.name == "Internal" && lowDisk(mixed) == "External",
                     "the alert finds the low external volume even when the panel defaults to the healthy internal one")

        suite.expect(lowDisk(sample([internalVolume])) == nil,
                     "disconnecting the external volume removes it from the next sample despite cached metadata")
        suite.expect(sample([]).isEmpty, "no mounted volumes produces no cached devices")
        suite.expect(lowDisk(nil) == nil, "a missing disk snapshot does not alert")

        external.values.volumeAvailableCapacity = nil
        external.values.volumeAvailableCapacityForImportantUsage = nil
        let unknown = sample([external])
        suite.expect(unknown.isEmpty && lowDisk(unknown) == nil,
                     "unavailable free-space readings are skipped instead of becoming full or reusing stale capacity")
        external.values.volumeAvailableCapacity = -1
        external.values.volumeAvailableCapacityForImportantUsage = -1
        suite.expect(sample([external]).isEmpty, "invalid negative capacities remain unavailable")
        external.values.volumeAvailableCapacity = nil
        external.values.volumeAvailableCapacityForImportantUsage = 50_000_000_000
        suite.expect(lowDisk(sample([external])) == "External",
                     "an important-use reading can still detect low space when the raw reading is unavailable")

        external.values.volumeAvailableCapacity = 900_000_000_000
        external.values.volumeAvailableCapacityForImportantUsage = Int64.max
        let clamped = sample([external]).devices.first
        suite.expect(clamped?.freeBytes == 1_000_000_000_000 && clamped?.purgeableBytes == 100_000_000_000,
                     "free and reclaimable space stay within the volume capacity")
        external.values.volumeIsReadOnly = true
        Fixture.importantReads = []
        let readOnly = sample([external])
        suite.expect(Fixture.importantReads.isEmpty && readOnly.devices.first?.freeBytes == 900_000_000_000,
                     "read-only volumes retain raw capacity without querying the purge service")

        external.values.volumeIsReadOnly = false
        external.values.volumeAvailableCapacity = 0
        external.values.volumeAvailableCapacityForImportantUsage = nil
        external.values.volumeTotalCapacity = 9_999_999_999
        suite.expect(lowDisk(sample([external])) == nil, "the existing 10 GB minimum volume size is preserved")
        external.values.volumeTotalCapacity = 0
        suite.expect(sample([external]).isEmpty, "a zero total is not a measurable volume")

        capacityHistory(suite, sample: sample)
        historyGaps(suite, sample: sample)
        historyVolumes(suite, sample: sample)
        alertTiming(suite, sample: sample)
        alertVolumes(suite, sample: sample)
        alertDelivery(suite, sample: sample)
    }

    private static func capacityHistory(_ suite: TestSuite, sample: ([URL]) -> DiskReading) {
        typealias History = DiskCapacityHistory
        suite.expect(Defaults.registeredDefaults[DefaultsKey.monitorGraphDiskUsage] as? Bool == false,
                     "persisting volume history requires the disk usage graph to be enabled")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.monitorGraphDiskUsage),
                     "the graph preference travels with settings")

        let folder = Foundation.FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? Foundation.FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("test.plist")
        var history = History(cache: cache)
        func record(_ disks: [URL], at seconds: Int) -> [History.Point] {
            var reading = sample(disks)
            history.record(&reading, at: Date(timeIntervalSinceReferenceDate: Double(seconds)))
            return reading.devices.first?.capacityHistory ?? []
        }

        var disk = URL()
        disk.values.volumeAvailableCapacityForImportantUsage = 990_000_000_000
        let start = record([disk], at: 0)
        suite.expect(start.map(\.fraction) == [0.1], "only the real physical sample appears at first launch")
        disk.values.volumeAvailableCapacity = 0
        suite.expect(record([disk], at: 40).map(\.fraction) == [1], "keep the latest reading in a minute")
        disk.path = "/Volumes/New name"
        disk.values.volumeAvailableCapacity = 1_000_000_000_000
        let renamed = record([disk], at: 60)
        suite.expect(renamed.map(\.fraction) == [1, 0], "renaming a volume preserves its history")
        let restored = record([disk], at: 900)
        suite.expect(History.segments(restored, period: .hour).map(\.count) == [2, 1],
                     "no line is drawn over a gap in sampled minutes")
        history = History(cache: cache)
        let afterRestart = record([disk], at: 960)
        suite.expect(afterRestart.dropLast() == restored[...], "recent samples survive a restart")
        let bytes = (try? Data(contentsOf: cache)) ?? Data()
        suite.expect(!bytes.isEmpty && bytes.range(of: Data(disk.path.utf8)) == nil
                     && bytes.range(of: Data("external-volume".utf8)) == nil,
                     "the private cache stores neither a mount path nor a raw volume UUID")
        disk.values.volumeUUIDString = "other"
        suite.expect(record([disk], at: 1020).count == 1, "a new volume at the same path starts fresh")
        disk.values.volumeUUIDString = nil
        _ = record([disk], at: 1080)
        suite.expect(record([disk], at: 1140).count == 2, "an unidentified volume has an in-memory history")
        _ = record([], at: 1200)
        suite.expect(record([disk], at: 1260).count == 1, "an unmount forgets a temporary mount identity")
        history.didUnmount(at: disk.path)
        suite.expect(record([disk], at: 1320).count == 1,
                     "reusing the same path during a sampling pause starts fresh without an empty sample")
        disk.values.volumeUUIDString = "external-volume"
        suite.expect(record([disk], at: 60).map(\.fraction) == [1, 0], "rolling the clock back drops future points")
        try? Data("truncated".utf8).write(to: cache)
        history = History(cache: cache)
        suite.expect(record([disk], at: 1800).count == 1, "a corrupt cache never prevents new readings")

        let all = (0...44_000).map { minute in
            History.Point(date: Date(timeIntervalSinceReferenceDate: Double(minute * 60)), fraction: 0.5)
        }
        let end = all.last!.date
        let kept = History.retained(all, at: end)
        suite.expect(kept.count < 920 && (kept.first?.date ?? end) >= end.addingTimeInterval(-30 * 86400),
                     "a full month stays bounded and expires older readings")
        for period in History.Period.allCases {
            let sections = History.segments(kept, period: period)
            suite.expect(sections.count == 1 && sections.first?.last == all.last,
                         "continuous samples stay connected across resolution changes")
            let span = end.timeIntervalSince(sections.first?.first?.date ?? end)
            suite.expect(span <= period.duration && span >= 0.99 * period.duration,
                         "the selected period shows only its own samples")
            let plot = History.Plot(width: 300, end: end, period: period)
            let middle = History.Point(date: end.addingTimeInterval(-period.duration / 2), fraction: 0.25)
            let first = sections[0][0]
            suite.expect(plot.sample(at: 297, in: sections) == all.last
                         && plot.sample(at: plot.x(first), in: sections) == first,
                         "the first and last plotted positions select their actual samples")
            suite.expect(plot.sample(at: 151, in: [[middle]]) == middle
                         && plot.sample(at: 153, in: [[middle]]) == nil,
                         "only a visible dot can snap to the pointer outside its time span")
            suite.expect(plot.sample(at: 294, in: [[middle], [all.last!]]) == nil,
                         "hovering inside a gap does not select a distant point")
        }
    }

    private static func historyGaps(_ suite: TestSuite, sample: ([URL]) -> DiskReading) {
        typealias History = DiskCapacityHistory
        let folder = Foundation.FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? Foundation.FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("test.plist")
        var history = History(cache: cache)
        var reading = sample([URL()])
        func record(_ seconds: Int) -> [Int] {
            history.record(&reading, at: Date(timeIntervalSinceReferenceDate: Double(seconds)))
            return History.segments(reading.devices[0].capacityHistory, period: .month).map(\.count)
        }

        // Both sides of each gap land in adjacent buckets at lower resolution.
        _ = record(0)
        _ = record(1_080)
        _ = record(1_090)
        _ = record(1_140)
        suite.expect(record(4_800) == [1, 1, 1], "coalescing a ten-minute bucket preserves a gap")
        _ = record(4_860)
        _ = record(5_700)
        history = History(cache: cache)
        suite.expect(record(94_000) == [1, 1, 1], "hourly samples preserve breaks through a cache reload")

        let legacy = ["date": Date(timeIntervalSinceReferenceDate: 0), "fraction": 0.5] as [String: Any]
        let data = try? PropertyListSerialization.data(fromPropertyList: legacy, format: .binary, options: 0)
        let point = data.flatMap { try? PropertyListDecoder().decode(History.Point.self, from: $0) }
        suite.expect(point?.fraction == 0.5, "records written before gap markers still load")
    }

    private static func historyVolumes(_ suite: TestSuite, sample: ([URL]) -> DiskReading) {
        let folder = Foundation.FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? Foundation.FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("test.plist")
        var history = DiskCapacityHistory(cache: cache)
        func record(_ disks: [URL], at minute: Int) -> [DiskDeviceReading] {
            var reading = sample(disks)
            history.record(&reading, at: Date(timeIntervalSinceReferenceDate: Double(minute * 60)))
            return reading.devices
        }
        let first = URL(path: "/Volumes/First")
        var clone = URL(path: "/Volumes/Clone")
        clone.values.volumeAvailableCapacity = 0
        var other = URL(path: "/Volumes/Other")
        other.values.volumeUUIDString = "other"
        _ = record([first, other], at: 0)
        _ = record([first, clone, other], at: 1)
        let checkpoint = try? Data(contentsOf: cache)
        let both = record([clone, first, other], at: 2).filter { $0.id != other.path }
        suite.expect(both.allSatisfy { $0.capacityHistory.map(\.fraction) == [$0.usedFraction, $0.usedFraction] },
                     "simultaneous mounts with a shared UUID never mix capacity series")
        suite.expect(record([clone], at: 3).first?.capacityHistory.map(\.fraction) == [1, 1, 1],
                     "the remaining clone keeps only its own readings")

        suite.expect(checkpoint != nil && (try? Data(contentsOf: cache)) == checkpoint,
                     "continued sampling after a collision still observes the normal cache interval")

        history = DiskCapacityHistory(cache: cache)
        let reloaded = record([clone, other], at: 4)
        suite.expect(reloaded.first { $0.id == clone.path }?.capacityHistory.map(\.fraction) == [1],
                     "a quick restart cannot give the surviving clone the original disk's cached readings")
        suite.expect(reloaded.first { $0.id == other.path }?.capacityHistory.count == 3,
                     "discarding an ambiguous UUID keeps the history for unrelated volumes")

        var disks = (1...18).map { index in
            var disk = URL(path: "/Volumes/Disk \(index)")
            disk.values.volumeName = "Disk \(index)"
            disk.values.volumeUUIDString = "uuid-\(index)"
            return disk
        }
        disks[17].values.volumeIsInternal = true
        for minute in 5...9 { _ = record(disks, at: minute) }
        let live = record(disks, at: 10)
        suite.expect(live.first?.isInternal == true && live.prefix(16).allSatisfy { $0.capacityHistory.count == 6 }
                     && live.suffix(2).allSatisfy { $0.capacityHistory.count == 1 },
                     "the same 16 volumes retain history and overflow volumes still show current usage")

        // The minute-four checkpoint still contains the clone's UUID even though
        // the 16-volume limit has since evicted its series from memory.
        _ = record([first, clone], at: 11)
        history = DiskCapacityHistory(cache: cache)
        let restarted = record([first], at: 12)
        suite.expect(restarted.first?.capacityHistory.map(\.fraction) == [0.1],
                     "a collision after eviction invalidates the older checkpoint before a quick restart")

        // Make only the next atomic write fail, then put the previous cache back.
        let manager = Foundation.FileManager.default
        let previous = folder.appendingPathComponent("previous.plist")
        do {
            try manager.moveItem(at: cache, to: previous)
            try manager.createDirectory(at: cache, withIntermediateDirectories: false)
            _ = record([first, clone], at: 13)
            try manager.removeItem(at: cache)
            try manager.moveItem(at: previous, to: cache)
        } catch {
            suite.expect(false, "the temporary disk history cache can simulate a failed write")
            return
        }
        _ = record([clone], at: 14)
        history = DiskCapacityHistory(cache: cache)
        suite.expect(record([clone], at: 15).first?.capacityHistory.map(\.fraction) == [1],
                     "a failed cache invalidation retries even after the other clone disappears")
    }

    private static func alertTiming(_ suite: TestSuite, sample: ([URL]) -> DiskReading) {
        var disk = URL()
        let healthy = sample([disk])
        disk.values.volumeAvailableCapacity = 90_000_000_000
        let low = sample([disk])
        disk.values.volumeAvailableCapacity = 50_000_000_000
        let half = sample([disk])
        disk.values.volumeAvailableCapacity = 49_000_000_000
        let critical = sample([disk])
        var gate = DiskAlertGate()
        func date(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }
        func next(_ reading: DiskReading?, at seconds: TimeInterval) -> DiskAlertGate.Alert? {
            gate.next(from: reading, threshold: 10, now: date(seconds))
        }

        suite.expect(next(healthy, at: 0) == nil, "a healthy volume does not spend the first alert")
        let first = next(low, at: 1)
        suite.expect(first?.name == "External" && first?.isCritical == false, "the first low reading alerts immediately")
        if let first { gate.finish(first, accepted: true, now: date(2)) }
        let sixHours: TimeInterval = 6 * 60 * 60
        suite.expect(next(low, at: sixHours + 1) == nil, "an unchanged low disk stays quiet until six hours after acceptance")
        let reminder = next(low, at: sixHours + 2)
        suite.expect(reminder?.name == "External", "the unchanged disk gets its reminder at the six-hour boundary")
        if let reminder { gate.finish(reminder, accepted: true, now: date(sixHours + 2)) }
        suite.expect(next(half, at: sixHours + 3) == nil, "exactly half the threshold does not escalate")
        let escalation = next(critical, at: sixHours + 4)
        suite.expect(escalation?.isCritical == true, "crossing below half the threshold escalates early")
        if let escalation { gate.finish(escalation, accepted: true, now: date(sixHours + 4)) }
        suite.expect(next(nil, at: sixHours + 5) == nil && next(healthy, at: sixHours + 6) == nil
                     && next(critical, at: sixHours + 7) == nil, "temporary absence or recovery does not rearm escalation")

        var oddLimit = DiskAlertGate()
        disk.values.volumeAvailableCapacity = 25_000_000_000
        let atHalf = oddLimit.next(from: sample([disk]), threshold: 5, now: date(0))
        suite.expect(atHalf?.limitPercent == 5, "exactly 2.5 percent remains an ordinary alert with a 5 percent limit")
        if let atHalf { oddLimit.finish(atHalf, accepted: true, now: date(0)) }
        disk.values.volumeAvailableCapacity = 24_000_000_000
        let belowHalf = oddLimit.next(from: sample([disk]), threshold: 5, now: date(1))
        suite.expect(belowHalf?.isCritical == true && belowHalf?.limitPercent == 2.5,
                     "crossing half of an odd limit retains the fraction in the critical notification")
    }

    private static func alertVolumes(_ suite: TestSuite, sample: ([URL]) -> DiskReading) {
        var low = URL(path: "/")
        low.values.volumeUUIDString = "internal-volume"
        low.values.volumeName = "Internal"
        low.values.volumeIsInternal = true
        low.values.volumeAvailableCapacity = 90_000_000_000
        var first = URL()
        first.values.volumeAvailableCapacity = 40_000_000_000
        var second = first
        second.path = "/Volumes/Other"
        second.values.volumeName = "Other"
        second.values.volumeUUIDString = "other-volume"
        let all = sample([low, first, second])
        var gate = DiskAlertGate()
        let now = Date(timeIntervalSince1970: 0)
        func next(_ reading: DiskReading) -> DiskAlertGate.Alert? {
            gate.next(from: reading, threshold: 10, now: now)
        }

        let critical = next(all)
        suite.expect(critical?.isCritical == true, "an eligible critical disk has priority over an earlier low disk")
        let otherCritical = next(all)
        suite.expect(otherCritical?.isCritical == true && otherCritical?.name != critical?.name,
                     "another critical volume can alert while the first request is pending")
        if let critical { gate.finish(critical, accepted: true, now: now) }
        if let otherCritical { gate.finish(otherCritical, accepted: true, now: now) }
        suite.expect(next(all)?.name == "Internal", "cooling critical volumes do not hide another low disk")

        first.path = "/Volumes/Renamed"
        first.values.volumeName = "Renamed"
        suite.expect(next(sample([first])) == nil, "the same UUID retains its cooldown across a rename and remount")
        first.values.volumeUUIDString = "replacement-volume"
        suite.expect(next(sample([first]))?.name == "Renamed", "a new UUID at the same mount path gets its own alert")

        first.values.volumeUUIDString = ""
        first.path = "/Volumes/First"
        second.values.volumeUUIDString = ""
        second.values.volumeName = first.values.volumeName
        let withoutUUIDs = sample([first, second])
        let byPath = next(withoutUUIDs)
        if let byPath { gate.finish(byPath, accepted: true, now: now) }
        suite.expect(byPath != nil && next(withoutUUIDs) != nil && next(withoutUUIDs) == nil,
                     "volumes without UUIDs use distinct mount paths even when their names match")
        first.values.volumeUUIDString = nil
        suite.expect(next(sample([first])) == nil, "a missing UUID uses the same path fallback as an empty UUID")
    }

    private static func alertDelivery(_ suite: TestSuite, sample: ([URL]) -> DiskReading) {
        let domain = "com.vorssaint.tests.disk-capacity"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.set(10, forKey: DefaultsKey.monitorAlertDiskFreePercent)
        let previousLocale = MetricFormat.locale
        MetricFormat.locale = Locale(identifier: "en_US")
        defer {
            defaults.removePersistentDomain(forName: domain)
            Delivery.Notifier.requests = []
            MetricFormat.locale = previousLocale
        }
        let service = Delivery()
        var disk = URL()
        disk.values.volumeAvailableCapacity = 90_000_000_000
        let low = sample([disk])
        var other = disk
        other.path = "/Volumes/Other"
        other.values.volumeUUIDString = "other-volume"
        other.values.volumeName = "Other"
        let both = sample([disk, other])
        disk.values.volumeAvailableCapacity = 40_000_000_000
        let critical = sample([disk])
        func evaluate(_ reading: DiskReading, at seconds: TimeInterval) {
            Delivery.now = Date(timeIntervalSince1970: seconds)
            service.evaluateDisk(reading, defaults: defaults, strings: .enUS)
        }

        evaluate(low, at: 0)
        evaluate(both, at: 1)
        evaluate(both, at: 2)
        let pending = Delivery.Notifier.requests
        suite.expect(pending.map { $0.body } == ["External has less than 10% free.", "Other has less than 10% free."],
                     "two volumes can post concurrently without duplicating either pending notification")
        pending.last?.completion(true)
        pending.first?.completion(false)
        evaluate(low, at: 61)
        suite.expect(Delivery.Notifier.requests.count == 2, "a refusal does not immediately post another notification")
        evaluate(low, at: 62)
        suite.expect(Delivery.Notifier.requests.count == 3, "the refused notification is retried a minute later")
        Delivery.Notifier.requests.last?.completion(true)
        evaluate(critical, at: 63)
        suite.expect(Delivery.Notifier.requests.count == 4
                     && Delivery.Notifier.requests.last?.body == "External has less than 5% free.",
                     "an escalation names the same volume and reports the lower threshold")
        Delivery.Notifier.requests.last?.completion(false)
        evaluate(low, at: 123)
        suite.expect(Delivery.Notifier.requests.count == 4, "a refused escalation preserves the accepted low alert")
        evaluate(critical, at: 123)
        suite.expect(Delivery.Notifier.requests.count == 5, "an escalation can retry after a refusal")
        Delivery.Notifier.requests.last?.completion(true)
        evaluate(critical, at: 123 + 6 * 3_600 - 1)
        suite.expect(Delivery.Notifier.requests.count == 5, "an accepted critical notification suppresses repeats")
        evaluate(critical, at: 123 + 6 * 3_600)
        suite.expect(Delivery.Notifier.requests.count == 6, "persistent critical space repeats after six hours")
    }
}
