// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation
import ImageIO

/// The shared thumbnail pipeline: a cache hit must never decode again, the
/// byte budget must actually bound what is retained, and the off-main load
/// must count a decode exactly once per miss.
enum ThumbnailCacheTests {
    private final class Box {}

    static func run(_ suite: TestSuite) {
        hitsDoNotDecode(suite)
        byteBudgetEvictsLeastRecentlyUsed(suite)
        callerDrivenEvictionLeavesTheChoiceToTheOwner(suite)
        memoryPressureReturnsMemoryAndTheCacheRecovers(suite)
        asyncMissDecodesOnceAndThenHits(suite)
        queuedRequestsShareOneDecode(suite)
        svgDownsamplerDecodesVectorFiles(suite)
        benchmark(suite)
    }

    private static func svgDownsamplerDecodesVectorFiles(_ suite: TestSuite) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-svg-thumb-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let svgURL = directory.appendingPathComponent("shape.svg")
            let svg = Data("""
            <svg xmlns="http://www.w3.org/2000/svg" width="120" height="80" viewBox="0 0 120 80">
              <rect width="120" height="80" fill="#ff0000"/>
            </svg>
            """.utf8)
            try svg.write(to: svgURL)
            let thumbnail = Downsampler.thumbnail(at: svgURL, maxPixelSize: 480)
            suite.expect(thumbnail != nil, "Downsampler decodes stored and copied SVG files")
            suite.expect(thumbnail?.cgImage.width == 480 && thumbnail?.cgImage.height == 320,
                         "SVG thumbnail preserves aspect ratio within maxPixelSize")
            let invalidSVGURL = directory.appendingPathComponent("broken.svg")
            try Data("not an svg".utf8).write(to: invalidSVGURL)
            suite.expect(Downsampler.thumbnail(at: invalidSVGURL, maxPixelSize: 480) == nil,
                         "Downsampler rejects corrupt SVG files")
        } catch {
            suite.expect(false, "SVG thumbnail fixture failed: \(error)")
        }
    }

    private static func hitsDoNotDecode(_ suite: TestSuite) {
        let cache = ThumbnailCache<String, Box>(byteBudget: 1024 * 1024)
        var decodes = 0
        func decode() -> Box {
            decodes += 1
            return Box()
        }
        let first = decode()
        cache.insert(first, cost: 100, for: "key")
        for _ in 0..<10 {
            suite.expect(cache.value(for: "key") === first, "a hit returns the cached instance")
        }
        suite.expect(decodes == 1, "one decode built the image; ten lookups reused it")
        suite.expect(cache.cost == 100, "lookups do not change the accounted cost")
    }

    private static func byteBudgetEvictsLeastRecentlyUsed(_ suite: TestSuite) {
        let cache = ThumbnailCache<String, Box>(byteBudget: 300)
        let a = Box(), b = Box(), c = Box()
        cache.insert(a, cost: 100, for: "a")
        cache.insert(b, cost: 100, for: "b")
        cache.insert(c, cost: 100, for: "c")
        suite.expect(cache.cost == 300, "the cache may hold exactly its budget")
        _ = cache.value(for: "a") // touch: "b" becomes the least recent
        let d = Box()
        cache.insert(d, cost: 100, for: "d")
        suite.expect(cache.cost <= 300, "the budget is enforced after an insert")
        suite.expect(cache.value(for: "b") == nil, "the least recently used entry was evicted")
        suite.expect(cache.value(for: "a") === a && cache.value(for: "c") === c,
                     "recently used entries survive")
        suite.expect(cache.value(for: "d") === d, "the newest entry is retained")
        cache.removeAll()
        suite.expect(cache.cost == 0 && cache.count == 0, "removeAll clears the accounting")
    }

    private static func callerDrivenEvictionLeavesTheChoiceToTheOwner(_ suite: TestSuite) {
        let cache = ThumbnailCache<String, Box>(byteBudget: 100, eviction: .callerDriven)
        cache.insert(Box(), cost: 80, for: "a")
        cache.insert(Box(), cost: 80, for: "b")
        suite.expect(cache.count == 2 && cache.cost == 160,
                     "a caller-driven cache reports over-budget cost instead of choosing victims")
        suite.expect(cache.costs == ["a": 80, "b": 80], "costs are exposed for the owner's policy")
        cache.removeValue(for: "a")
        suite.expect(cache.cost == 80, "removing an entry releases its bytes")
    }

    private static func memoryPressureReturnsMemoryAndTheCacheRecovers(_ suite: TestSuite) {
        let cache = ThumbnailCache<String, Box>(byteBudget: 1000)
        var boxes: [Box] = []
        for index in 0..<10 {
            let box = Box()
            boxes.append(box)
            cache.insert(box, cost: 100, for: "key-\(index)")
        }
        suite.expect(cache.cost == 1000 && cache.count == 10, "the fixture fills the budget")

        cache.handleMemoryPressure(.warning)
        suite.expect(cache.cost <= 500, "warning leaves at most half of the byte budget")
        suite.expect(cache.count == 5, "warning drops the least recently used half")
        suite.expect(cache.value(for: "key-0") == nil, "the oldest entry was returned to the system")
        suite.expect(cache.value(for: "key-9") === boxes[9], "the newest entry survives the trim")

        cache.handleMemoryPressure(.critical)
        suite.expect(cache.cost == 0 && cache.count == 0, "critical returns everything")
        let fresh = Box()
        cache.insert(fresh, cost: 200, for: "fresh")
        suite.expect(cache.value(for: "fresh") === fresh && cache.cost == 200,
                     "the cache keeps working and fills again after pressure")

        // The caller-driven cache follows its own eviction policy in steady
        // state but still trims by recency when the system asks for memory.
        let manual = ThumbnailCache<String, Box>(byteBudget: 1000, eviction: .callerDriven)
        for key in ["a", "b", "c", "d"] { manual.insert(Box(), cost: 100, for: key) }
        _ = manual.value(for: "a") // touch: the least recently used are now b, c, d
        manual.trim(toFraction: 0.2)
        suite.expect(manual.cost <= 200, "trim(toFraction:) enforces an arbitrary target")
        suite.expect(manual.value(for: "b") == nil && manual.value(for: "c") == nil,
                     "the caller-driven cache trims the least recently used entries first")
        suite.expect(manual.contains("a") && manual.contains("d"), "recent entries stay")
    }

    private static func asyncMissDecodesOnceAndThenHits(_ suite: TestSuite) {
        let cache = ThumbnailCache<String, Box>(byteBudget: 1024 * 1024)
        let decodes = LockedCounter()
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            let miss = await cache.value(for: "key") {
                decodes.increment()
                let box = Box()
                return (value: box, cost: 64)
            }
            let hit = await cache.value(for: "key") {
                decodes.increment()
                return (value: Box(), cost: 64)
            }
            suite.expect(miss != nil && hit === miss,
                         "the async path returns the cached instance on a hit")
            semaphore.signal()
        }
        suite.expect(semaphore.wait(timeout: .now() + 5) == .success, "the async load completes")
        suite.expect(decodes.value == 1, "a miss decodes once and the hit decodes nothing")
        suite.expect(cache.cost == 64, "the async miss accounts the loader's cost once")
    }

    /// A burst of rows for one key while the decode lane is full. Only the
    /// first queued request may read the file; the rest must reuse what it
    /// stored, or join the decode already running, and get that same instance.
    private static func queuedRequestsShareOneDecode(_ suite: TestSuite) {
        let cache = ThumbnailCache<String, Box>(byteBudget: 1024 * 1024)
        let decodes = LockedCounter()
        let laneBusy = AsyncSignal()
        let releaseLane = DispatchSemaphore(value: 0)
        let done = DispatchSemaphore(value: 0)
        let results = LockedBoxes()

        Task.detached {
            // Two loads hold both decode slots, so the requests below wait in
            // the queue instead of running alongside the first of them.
            let blockers = (0..<2).map { index in
                Task.detached {
                    await cache.value(for: "blocker-\(index)") {
                        laneBusy.signal()
                        releaseLane.wait()
                        return (value: Box(), cost: 32)
                    }
                }
            }
            for _ in 0..<2 { await laneBusy.wait() }

            let requests = (0..<8).map { _ in
                Task.detached { () -> Box? in
                    await cache.value(for: "key") {
                        decodes.increment()
                        return (value: Box(), cost: 64)
                    }
                }
            }
            // Let every request miss the still-empty cache and queue, then open
            // both slots together: they all start against a cache with a
            // decode in flight or an image already stored.
            try? await Task.sleep(for: .milliseconds(100))
            releaseLane.signal()
            releaseLane.signal()
            for blocker in blockers { _ = await blocker.value }
            for request in requests { results.append(await request.value) }

            let boxes = results.value.compactMap { $0 }
            suite.expect(decodes.value == 1,
                         "queued requests for one key decode the image once, got \(decodes.value)")
            suite.expect(boxes.count == 8, "every queued request returns an image")
            suite.expect(boxes.allSatisfy { $0 === boxes.first },
                         "queued requests all return the one stored instance")
            suite.expect(cache.cost(for: "key") == 64, "the shared decode is accounted once")
            done.signal()
        }
        suite.expect(done.wait(timeout: .now() + 10) == .success, "the queued loads complete")
    }

    private static func benchmark(_ suite: TestSuite) {
        guard let directory = makeImages(count: 100, width: 800, height: 600) else {
            suite.expect(false, "the benchmark fixture writes its images")
            return
        }
        defer { try? FileManager.default.removeItem(at: directory) }

        let urls = (0..<100).map { directory.appendingPathComponent("image-\($0).png") }
        let budget = 32 * 1024 * 1024
        let cache = ThumbnailCache<String, NSImage>(byteBudget: budget)
        var decodes = 0

        let coldStart = ProcessInfo.processInfo.systemUptime
        for url in urls {
            let key = url.lastPathComponent
            guard let thumbnail = Downsampler.thumbnail(at: url, maxPixelSize: 480) else { continue }
            decodes += 1
            cache.insert(thumbnail.image, cost: thumbnail.cost, for: key)
        }
        let cold = ProcessInfo.processInfo.systemUptime - coldStart

        let warmStart = ProcessInfo.processInfo.systemUptime
        var hits = 0
        for url in urls where cache.value(for: url.lastPathComponent) != nil {
            hits += 1
        }
        let warm = ProcessInfo.processInfo.systemUptime - warmStart

        suite.expect(decodes == 100, "a cold pass decodes each image once")
        suite.expect(hits == cache.count, "every retained entry answers from the cache")
        suite.expect(hits > 0, "the cold pass retained thumbnails to hit")
        suite.expect(warm < cold, "cache hits are faster than decoding")
        suite.expect(cache.cost <= budget, "the retained bytes stay inside the budget")
        print(String(format: "thumbnail benchmark: cold %.3fs (%d decodes), warm %.4fs (%d hits), "
                        + "%d bytes accounted, %d entries",
                     cold, decodes, warm, hits, cache.cost, cache.count))
    }

    private static func makeImages(count: Int, width: Int, height: Int) -> URL? {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-thumbnail-tests-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true))
        != nil else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        for index in 0..<count {
            context.setFillColor(CGColor(red: CGFloat(index % 7) / 7,
                                         green: CGFloat(index % 5) / 5,
                                         blue: CGFloat(index % 3) / 3,
                                         alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            for step in 0..<20 {
                context.fill(CGRect(x: step * 37, y: step * 23, width: 120, height: 80))
            }
            guard let image = context.makeImage() else { return nil }
            let url = directory.appendingPathComponent("image-\(index).png")
            guard let destination = CGImageDestinationCreateWithURL(
                url as CFURL, "public.png" as CFString, 1, nil
            ) else { return nil }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { return nil }
        }
        return directory
    }

    private final class LockedCounter {
        private let lock = NSLock()
        private var count = 0

        var value: Int { lock.withLock { count } }
        func increment() { lock.withLock { count += 1 } }
    }

    private final class LockedBoxes {
        private let lock = NSLock()
        private var boxes: [Box?] = []

        var value: [Box?] { lock.withLock { boxes } }
        func append(_ box: Box?) { lock.withLock { boxes.append(box) } }
    }

    /// A semaphore the test can await: the decode loaders are synchronous, but
    /// the test body waits without blocking a cooperative thread.
    private final class AsyncSignal {
        private let lock = NSLock()
        private var waiters: [CheckedContinuation<Void, Never>] = []
        private var pending = 0

        func signal() {
            lock.withLock {
                if waiters.isEmpty {
                    pending += 1
                } else {
                    waiters.removeFirst().resume()
                }
            }
        }

        func wait() async {
            await withCheckedContinuation { continuation in
                lock.withLock {
                    if pending > 0 {
                        pending -= 1
                        continuation.resume()
                    } else {
                        waiters.append(continuation)
                    }
                }
            }
        }
    }
}
