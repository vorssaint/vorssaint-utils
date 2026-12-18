// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The stacked network and disk activity readings, drawn through the production
/// image path with isolated preferences. No status item is opened.
enum MenuBarRateBlockTests {
    enum ReviewDefaults { static var current: UserDefaults! }
    enum Renderer {
        typealias MenuBarBlockStyle = MenuBarRateBlockTests.MenuBarBlockStyle
        typealias ReviewDefaults = MenuBarRateBlockTests.ReviewDefaults
        static let blockImageCache = NSCache<NSString, NSImage>()
    }

    static func run(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.menu-bar-rate-block"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        ReviewDefaults.current = defaults
        defer {
            defaults.removePersistentDomain(forName: domain)
            ReviewDefaults.current = nil
            Renderer.blockImageCache.removeAllObjects()
        }
        networkContracts(suite, defaults: defaults)
        diskActivityContracts(suite)
    }

    /// Readings of every width the compact formats produce, on either line.
    private static let readings: [(String, String)] = [
        ("13M", "710K"), ("8888M", "1B"), ("1B", "8888M"), ("0B", "0B"), ("999Kb", "12Mb"),
    ]

    private static func networkContracts(_ suite: TestSuite, defaults: UserDefaults) {
        for style in [MenuBarBlockStyle.readable, .dense] {
            for uploadFirst in [false, true] {
                defaults.set(uploadFirst, forKey: DefaultsKey.menuBarNetworkUploadFirst)
                Renderer.blockImageCache.removeAllObjects()
                let images = readings.map { Renderer.networkBlockImage(down: $0.0, up: $0.1, style: style) }
                let context = "network, \(style), upload first: \(uploadFirst)"
                expectFixedColumns(suite, images: images, style: style, context: context)
            }
        }
    }

    private static func diskActivityContracts(_ suite: TestSuite) {
        for style in [MenuBarBlockStyle.readable, .dense] {
            Renderer.blockImageCache.removeAllObjects()
            let images = readings.map { Renderer.diskActivityBlockImage(read: $0.0, write: $0.1, style: style) }
            expectFixedColumns(suite, images: images, style: style, context: "disk activity, \(style)")
        }
    }

    private static func expectFixedColumns(_ suite: TestSuite, images: [NSImage], style: MenuBarBlockStyle,
                                           context: String) {
        let width = Renderer.rateBlockWidth(style: style)
        suite.expect(images.allSatisfy { $0.size.width == width },
                     "\(context): the block keeps its reserved width whatever the readings")
        let extents = images.map(inkExtent)
        suite.expect(extents.allSatisfy { $0 != nil }, "\(context): every reading draws")
        let lefts = Set(extents.compactMap { $0?.left })
        let rights = Set(extents.compactMap { $0?.right })
        suite.expect(lefts.count == 1,
                     "\(context): the arrows or letters keep one column whatever the readings (left ink edges \(lefts.sorted()))")
        // A value's last glyph sets where its ink ends: "K" and "B" differ by
        // a pixel at 2x. Right-aligned values stay within a point of each other.
        suite.expect((rights.max() ?? 0) - (rights.min() ?? 0) <= 2,
                     "\(context): the values stay right-aligned (right ink edges \(rights.sorted()))")
    }

    /// The first and last pixel columns holding ink, drawn at 2x in the
    /// light appearance.
    private static func inkExtent(_ image: NSImage) -> (left: Int, right: Int)? {
        var extent: (left: Int, right: Int)?
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
                                          pixelsWide: Int(ceil(image.size.width * 2)), pixelsHigh: Int(ceil(image.size.height * 2)),
                                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            bitmap.size = image.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            image.draw(in: NSRect(origin: .zero, size: image.size), from: .zero, operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
            for x in 0..<bitmap.pixelsWide {
                for y in 0..<bitmap.pixelsHigh {
                    guard let alpha = bitmap.colorAt(x: x, y: y)?.alphaComponent, alpha > 0.5 else { continue }
                    extent = (left: min(extent?.left ?? x, x), right: max(extent?.right ?? x, x))
                    break
                }
            }
        }
        return extent
    }
}
