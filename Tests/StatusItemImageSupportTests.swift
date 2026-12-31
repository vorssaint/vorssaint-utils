// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Status-item glyph images must carry their own pixels for every display
/// scale instead of leaving AppKit a drawing handler to rasterize later.
enum StatusItemImageSupportTests {
    static func run(_ suite: TestSuite) {
        let size = NSSize(width: 26, height: 20)
        let rendered = StatusItemImageSupport.rasterized(size: size, isTemplate: true) { _, _ in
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

        var seenScales: [Int] = []
        let onePixel = StatusItemImageSupport.rasterized(size: size, isTemplate: true) { rect, scale in
            seenScales.append(scale)
            NSColor.white.setFill()
            // One device pixel tall at either scale.
            NSRect(x: 0, y: 0, width: rect.width, height: 1 / CGFloat(scale)).fill()
        }
        suite.expect(seenScales == StatusItemImageSupport.scales,
                     "the drawing closure knows which scale it is rasterizing for")
        if let onePixel, let wide = onePixel.representations.compactMap({ $0 as? NSBitmapImageRep })
            .first(where: { $0.pixelsWide == 52 }) {
            suite.expect(alphaRows(wide) == [39: 52],
                         "a one-pixel drawing stays one device pixel at 2x")
        }

        let colored = StatusItemImageSupport.rasterized(size: size, isTemplate: false) { rect, _ in
            NSColor.systemRed.setFill()
            rect.fill()
        }
        suite.expect(colored?.isTemplate == false && colored?.representations.count == 2,
                     "a colored status image also carries both scale representations")
        suite.expect(StatusItemImageSupport.rasterized(size: .zero, isTemplate: true) { _, _ in } == nil,
                     "an empty canvas produces no image")

        // Pixel snapping must align the draw origin without changing a
        // fractional symbol's extent, which would draw 1x and 2x at different
        // scales or aspects.
        let fractional = NSRect(x: 1.2, y: 2.7, width: 17.3, height: 11.6)
        let snapped = StatusItemImageSupport.pixelAlignedOrigin(fractional, scale: 2)
        suite.expect(isWholePixel(snapped.origin.x * 2) && isWholePixel(snapped.origin.y * 2),
                     "pixel snapping aligns the origin to whole device pixels")
        suite.expect(snapped.width == fractional.width && snapped.height == fractional.height,
                     "pixel snapping leaves fractional draw extents untouched")

        // Symbols whose scaled target landed on fractional points were the
        // soft cases. Pick a native point size measured from real 1x/2x
        // renders, and snap only the draw origin to whole device pixels.
        let canvas = NSRect(origin: .zero, size: size)
        let names = ["command", "snowflake", "pawprint.fill", "mountain.2.fill"]
        for name in names {
            guard let layout = StatusItemImageSupport.symbolLayout(named: name, canvas: size,
                                                                   inkHeight: 16) else {
                suite.expect(false, "\(name) produces a symbol layout")
                continue
            }
            for scale in [1, 2] {
                guard let ink = layout.inkByScale[scale] else {
                    suite.expect(false, "\(name) measures ink at \(scale)x")
                    continue
                }
                suite.expect(ink.width <= size.width - 2 && ink.height <= size.height - 2,
                             "\(name) measured \(scale)x ink fits the canvas margins")
                let target = layout.targetRect(in: canvas, scale: scale)
                suite.expect(isWholePixel(target.origin.x * CGFloat(scale))
                                && isWholePixel(target.origin.y * CGFloat(scale)),
                             "\(name) draw origin is whole device pixels at \(scale)x")
                suite.expect(abs(target.width - layout.symbol.size.width) < 0.0001
                                && abs(target.height - layout.symbol.size.height) < 0.0001,
                             "\(name) keeps its native draw extent at \(scale)x")
            }
            guard let symbol = StatusItemImageSupport.rasterizedSymbol(named: name, canvas: size,
                                                                       inkHeight: 16) else {
                suite.expect(false, "\(name) rasterizes at both scales")
                continue
            }
            let reps = symbol.representations.compactMap { $0 as? NSBitmapImageRep }
            suite.expect(symbol.size == size && symbol.isTemplate && reps.count == 2,
                         "\(name) keeps the canvas and both scale representations")
            var renderedHeights: [Int: CGFloat] = [:]
            for rep in reps {
                let scale = Int((CGFloat(rep.pixelsWide) / size.width).rounded())
                guard let actual = renderedInk(of: rep, scale: scale),
                      let expected = layout.inkByScale[scale] else {
                    suite.expect(false, "\(name) \(scale)x renders measurable ink")
                    continue
                }
                renderedHeights[scale] = actual.height
                suite.expect(abs(actual.width - expected.width) < 0.001
                                && abs(actual.height - expected.height) < 0.001,
                             "\(name) measured \(scale)x ink matches the rendered bitmap")
                suite.expect(actual.minX > 0 && actual.maxX < size.width
                                && actual.minY > 0 && actual.maxY < size.height,
                             "\(name) \(scale)x ink stays off the canvas edges")
                let centerTolerance = 0.5 / CGFloat(scale) + 0.05
                suite.expect(abs(actual.midX - canvas.midX) <= centerTolerance
                                && abs(actual.midY - canvas.midY) <= centerTolerance,
                             "\(name) \(scale)x rendered ink is centered on the canvas")
                if name != "mountain.2.fill" {
                    suite.expect(abs(actual.height - 16) <= 1.0001,
                                 "\(name) \(scale)x rendered ink height is close to the target")
                }
            }
            if name == "command" || name == "snowflake" {
                if let one = renderedHeights[1], let two = renderedHeights[2] {
                    suite.expect(abs(one - two) <= 1.0001,
                                 "\(name) rendered 1x and 2x ink heights agree")
                } else {
                    suite.expect(false, "\(name) rendered ink heights at both scales")
                }
            }
            if name == "pawprint.fill", let two = renderedHeights[2] {
                suite.expect(two >= 15.0,
                             "pawprint.fill does not pick an undersized symbol on a score tie")
            }
        }

        // The menu bar drop must shift the rendered ink without leaking into
        // the cached layout shared by calls with no drop.
        if let plain = StatusItemImageSupport.symbolLayout(named: "command", canvas: size,
                                                           inkHeight: 16, drop: 0),
           let dropped = StatusItemImageSupport.symbolLayout(named: "command", canvas: size,
                                                             inkHeight: 16, drop: 1),
           let symbol = StatusItemImageSupport.rasterizedSymbol(named: "command", canvas: size,
                                                                inkHeight: 16, drop: 1),
           let wide = symbol.representations.compactMap({ $0 as? NSBitmapImageRep })
               .first(where: { $0.pixelsWide == 52 }),
           let ink = renderedInk(of: wide, scale: 2) {
            suite.expect(abs(ink.midY - (canvas.midY - 1)) <= 0.3,
                         "menu bar drop moves the rendered ink down by one point")
            let plainTarget = plain.targetRect(in: canvas, scale: 2)
            let droppedTarget = dropped.targetRect(in: canvas, scale: 2)
            suite.expect(plainTarget.origin.x == droppedTarget.origin.x,
                         "layout cache keeps the same horizontal placement across drop values")
            let verticalShift = plainTarget.origin.y - droppedTarget.origin.y
            suite.expect(verticalShift >= 0.5 && verticalShift <= 1.5,
                         "layout cache is independent of the drop value")
        } else {
            suite.expect(false, "dropped command symbol rasterizes")
        }
    }

    private static func isWholePixel(_ value: CGFloat) -> Bool {
        abs(value - value.rounded()) < 0.0001
    }

    /// Bounding box of a bitmap representation's visible pixels in points.
    private static func renderedInk(of rep: NSBitmapImageRep, scale: Int) -> NSRect? {
        var minX = rep.pixelsWide, maxX = -1, minY = rep.pixelsHigh, maxY = -1
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide
            where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        let unit = CGFloat(scale)
        return NSRect(x: CGFloat(minX) / unit,
                      y: CGFloat(rep.pixelsHigh - 1 - maxY) / unit,
                      width: CGFloat(maxX - minX + 1) / unit,
                      height: CGFloat(maxY - minY + 1) / unit)
    }
}
