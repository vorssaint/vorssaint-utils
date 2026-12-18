// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Status-item glyph images must carry their own pixels for every display
/// scale instead of leaving AppKit a drawing handler to rasterize later.
enum StatusItemImageSupportTests {
    static func run(_ suite: TestSuite) {
        let size = NSSize(width: 26, height: 20)
        let rendered = StatusItemImageSupport.rasterized(size: size, isTemplate: true) { _ in
            NSColor.white.setFill()
            // One-point band at y = 4: one pixel row at 1x, two at 2x.
            NSRect(x: 0, y: 4, width: size.width, height: 1).fill()
        }
        guard let image = rendered else {
            suite.expect(false, "a valid glyph size produces an image")
            return
        }

        suite.expect(image.size == size && image.isTemplate,
                     "the glyph keeps its point canvas and template flag")
        let bitmaps = image.representations.compactMap { $0 as? NSBitmapImageRep }
        suite.expect(bitmaps.count == 2,
                     "the glyph carries separate bitmap representations per scale")
        let byWidth = Dictionary(uniqueKeysWithValues: bitmaps.map { ($0.pixelsWide, $0) })
        suite.expect(byWidth[26]?.pixelsHigh == 20 && byWidth[52]?.pixelsHigh == 40,
                     "1x and 2x representations use pixels matching their scale")
        suite.expect(bitmaps.allSatisfy { $0.size == size },
                     "every representation reports the same point size as the glyph")

        // A wrong-scale rasterization puts only one point-sized band in the
        // 2x bitmap; a native 2x render fills two full-width pixel rows.
        func alphaRows(_ rep: NSBitmapImageRep) -> [Int: Int] {
            var rows: [Int: Int] = [:]
            for y in 0..<rep.pixelsHigh {
                var covered = 0
                for x in 0..<rep.pixelsWide where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.99 {
                    covered += 1
                }
                if covered > 0 { rows[y] = covered }
            }
            return rows
        }
        suite.expect(alphaRows(byWidth[26]!) == [15: 26],
                     "the 1x representation draws the band at 1x resolution")
        suite.expect(alphaRows(byWidth[52]!) == [30: 52, 31: 52],
                     "the 2x representation draws the band at 2x resolution, not upscaled from 1x")

        let colored = StatusItemImageSupport.rasterized(size: size, isTemplate: false) { rect in
            NSColor.systemRed.setFill()
            rect.fill()
        }
        suite.expect(colored?.isTemplate == false && colored?.representations.count == 2,
                     "a colored status image also carries both scale representations")
        suite.expect(StatusItemImageSupport.rasterized(size: .zero, isTemplate: true) { _ in } == nil,
                     "an empty canvas produces no image")
    }
}
