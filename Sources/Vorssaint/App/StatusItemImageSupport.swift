// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Builds status-item images with one bitmap representation per display scale.
///
/// A drawing-handler image has no fixed pixels; when the menu bar renders it
/// for an inactive display or another screen, AppKit can rasterize that
/// handler once at a different scale than the destination. Template glyphs
/// then look soft or grainy. Explicit 1x and 2x bitmaps let AppKit choose the
/// pixels that match the display, the same way the bundled glyph does.
enum StatusItemImageSupport {
    static let scales = [1, 2]

    /// Rasterizes `draw` into one bitmap representation per display scale.
    ///
    /// `draw` receives the canvas rect in points and the destination backing
    /// scale. The current graphics context is already scaled for `scale`, so
    /// drawing in points maps to whole device pixels in that representation.
    static func rasterized(size: NSSize,
                           isTemplate: Bool,
                           scales: [Int] = StatusItemImageSupport.scales,
                           draw: @escaping (NSRect, Int) -> Void) -> NSImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let image = NSImage(size: size)
        for scale in scales where scale > 0 {
            let wide = Int(ceil(size.width * CGFloat(scale)))
            let high = Int(ceil(size.height * CGFloat(scale)))
            guard wide > 0, high > 0,
                  let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                             pixelsWide: wide,
                                             pixelsHigh: high,
                                             bitsPerSample: 8,
                                             samplesPerPixel: 4,
                                             hasAlpha: true,
                                             isPlanar: false,
                                             colorSpaceName: .deviceRGB,
                                             bytesPerRow: 0,
                                             bitsPerPixel: 0)
            else { continue }
            rep.size = size
            guard let context = NSGraphicsContext(bitmapImageRep: rep) else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            draw(NSRect(origin: .zero, size: size), scale)
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        guard !image.representations.isEmpty else { return nil }
        image.isTemplate = isTemplate
        return image
    }

    /// A symbol configured at a native point size, with the ink bounds
    /// measured from its actual rendered bitmaps at each display scale.
    struct SymbolLayout {
        let symbol: NSImage
        /// Visible ink bounds in the symbol's bottom-up point space, measured
        /// from rendered 1x and 2x bitmaps.
        let inkByScale: [Int: NSRect]
        let drop: CGFloat

        /// The symbol's native-size draw rect in `canvas`, centered by the ink
        /// measured at `scale` (shifted down by `drop`) with its origin snapped
        /// to whole device pixels. The extent stays at the symbol's native point
        /// size so fractional sizes keep the same draw scale and aspect at 1x
        /// and 2x instead of being stretched by independent extent rounding.
        func targetRect(in canvas: NSRect, scale: Int) -> NSRect {
            let fallback = NSRect(x: 0, y: 0,
                                  width: symbol.size.width, height: symbol.size.height)
            let ink = inkByScale[scale]
                ?? inkByScale[StatusItemImageSupport.scales[0]]
                ?? fallback
            let raw = NSRect(x: canvas.midX - ink.midX,
                             y: canvas.midY - ink.midY - drop,
                             width: symbol.size.width,
                             height: symbol.size.height)
            return StatusItemImageSupport.pixelAlignedOrigin(raw, scale: scale)
        }
    }

    /// Picks a native symbol point size whose rendered ink at every display
    /// scale lands close to `inkHeight` without exceeding the canvas margins.
    ///
    /// Candidates are scored from the ink actually rendered into 1x and 2x
    /// bitmaps, because SF Symbol reps do not rasterize identically at both
    /// scales. A tie prefers the larger point size so the choice never leans
    /// undersized. Layouts are cached by symbol name, canvas, target height and
    /// weight; `drop` only affects placement and is not part of the key.
    static func symbolLayout(named name: String,
                             canvas: NSSize,
                             inkHeight: CGFloat,
                             weight: NSFont.Weight = .semibold,
                             drop: CGFloat = 0) -> SymbolLayout? {
        guard !name.isEmpty, canvas.width > 0, canvas.height > 0, inkHeight > 0 else {
            return nil
        }
        let key = LayoutKey(name: name,
                            canvasWidth: canvas.width,
                            canvasHeight: canvas.height,
                            inkHeight: inkHeight,
                            weight: weight.rawValue)
        if let cached = cachedLayout(for: key) {
            return SymbolLayout(symbol: cached.symbol,
                                inkByScale: cached.inkByScale,
                                drop: drop)
        }
        guard let choice = computeLayout(named: name, canvas: canvas,
                                         inkHeight: inkHeight, weight: weight) else {
            return nil
        }
        storeLayout(choice, for: key)
        return SymbolLayout(symbol: choice.symbol, inkByScale: choice.inkByScale, drop: drop)
    }

    /// Rasterizes a configured system symbol at its native point size into
    /// explicit 1x and 2x bitmaps. The symbol is chosen by `symbolLayout`; each
    /// representation draws it at its native size with a pixel-aligned origin
    /// so Core Graphics does not resample the glyph.
    static func rasterizedSymbol(named name: String,
                                 canvas: NSSize,
                                 inkHeight: CGFloat,
                                 weight: NSFont.Weight = .semibold,
                                 drop: CGFloat = 0,
                                 isTemplate: Bool = true) -> NSImage? {
        guard let layout = symbolLayout(named: name, canvas: canvas, inkHeight: inkHeight,
                                        weight: weight, drop: drop) else { return nil }
        return rasterized(size: canvas, isTemplate: isTemplate) { rect, scale in
            layout.symbol.draw(in: layout.targetRect(in: rect, scale: scale),
                               from: .zero, operation: .sourceOver, fraction: 1)
        }
    }

    /// Snaps the rect's origin to whole device pixels at `scale`, leaving the
    /// extent untouched so fractional symbol sizes keep the same draw scale
    /// and aspect in every representation.
    static func pixelAlignedOrigin(_ rect: NSRect, scale: Int) -> NSRect {
        guard scale > 0 else { return rect }
        func aligned(_ value: CGFloat) -> CGFloat {
            (value * CGFloat(scale)).rounded() / CGFloat(scale)
        }
        return NSRect(x: aligned(rect.origin.x),
                      y: aligned(rect.origin.y),
                      width: rect.width,
                      height: rect.height)
    }

    private struct LayoutKey: Hashable {
        let name: String
        let canvasWidth: CGFloat
        let canvasHeight: CGFloat
        let inkHeight: CGFloat
        let weight: CGFloat
    }

    private struct LayoutChoice {
        let symbol: NSImage
        let inkByScale: [Int: NSRect]
    }

    private static let layoutLock = NSLock()
    private static var layoutCache: [LayoutKey: LayoutChoice] = [:]

    private static func cachedLayout(for key: LayoutKey) -> LayoutChoice? {
        layoutLock.lock()
        defer { layoutLock.unlock() }
        return layoutCache[key]
    }

    private static func storeLayout(_ choice: LayoutChoice, for key: LayoutKey) {
        layoutLock.lock()
        layoutCache[key] = choice
        layoutLock.unlock()
    }

    private static func computeLayout(named name: String,
                                      canvas: NSSize,
                                      inkHeight: CGFloat,
                                      weight: NSFont.Weight) -> LayoutChoice? {
        let basePointSize: CGFloat = 15
        guard let base = configuredSymbol(named: name, pointSize: basePointSize, weight: weight),
              let baseInks = inkByScale(of: base) else { return nil }
        let baseHeights = scales.compactMap { baseInks[$0]?.height }
        let baseWidths = scales.compactMap { baseInks[$0]?.width }
        guard !baseHeights.isEmpty, !baseWidths.isEmpty else { return nil }
        let baseHeight = baseHeights.reduce(0, +) / CGFloat(baseHeights.count)
        let baseWidth = baseWidths.max() ?? 0
        guard baseHeight > 0, baseWidth > 0 else { return nil }

        let maxWidth = max(1, canvas.width - 2)
        let maxHeight = max(1, canvas.height - 2)
        let ideal = basePointSize * min(inkHeight / baseHeight, maxWidth / baseWidth)
        let center = (ideal * 2).rounded() / 2
        var best: (choice: LayoutChoice, score: CGFloat, pointSize: CGFloat)?
        for offset in [0, -0.5, 0.5, -1, 1, -1.5, 1.5] as [CGFloat] {
            let pointSize = center + offset
            guard pointSize > 0,
                  let symbol = configuredSymbol(named: name, pointSize: pointSize, weight: weight),
                  let inks = inkByScale(of: symbol),
                  scales.allSatisfy({ scale in
                      guard let ink = inks[scale] else { return false }
                      return ink.width > 0 && ink.height > 0
                          && ink.width <= maxWidth && ink.height <= maxHeight
                  }) else { continue }
            // Score both rendered scales: maximum deviation dominates, average
            // deviation refines it, overshooting the target is penalized, and a
            // small spread term prefers matching 1x/2x heights without letting
            // a uniformly undersized symbol win over one closer to the target.
            let heights = scales.compactMap { inks[$0]?.height }
            let mean = heights.reduce(0, +) / CGFloat(heights.count)
            let spread = (heights.max() ?? 0) - (heights.min() ?? 0)
            let maxError = heights.map { abs($0 - inkHeight) }.max() ?? 0
            let meanError = heights.map { abs($0 - inkHeight) }.reduce(0, +)
                / CGFloat(heights.count)
            let overflow = max(0, mean - inkHeight)
            let score = maxError * 2 + meanError + overflow + spread * 0.25
            let choice = LayoutChoice(symbol: symbol, inkByScale: inks)
            if let current = best {
                if score < current.score
                    || (score == current.score && pointSize > current.pointSize) {
                    best = (choice, score, pointSize)
                }
            } else {
                best = (choice, score, pointSize)
            }
            if score == 0 { break }
        }
        return best?.choice
    }

    private static func configuredSymbol(named name: String,
                                         pointSize: CGFloat,
                                         weight: NSFont.Weight) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: weight)),
              symbol.size.width > 0, symbol.size.height > 0 else { return nil }
        return symbol
    }

    /// Visible ink bounds of `image` when drawn natively at `scale`, in its
    /// bottom-up point space. Draws through the same point-sized bitmap context
    /// that `rasterized` uses because SF Symbol reps can render different
    /// optical geometry at 1x and 2x; measuring in a single context would pick
    /// point sizes that are wrong in the other representation.
    private static func inkBounds(of image: NSImage, scale: Int) -> NSRect? {
        let points = image.size
        let wide = Int(ceil(points.width * CGFloat(scale)))
        let high = Int(ceil(points.height * CGFloat(scale)))
        guard scale > 0, wide > 0, high > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: wide, pixelsHigh: high,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        rep.size = points
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(origin: .zero, size: points),
                   from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        guard let data = rep.bitmapData else { return nil }
        let rowBytes = rep.bytesPerRow
        let alphaOffset = rep.bitmapFormat.contains(.alphaFirst) ? 0 : rep.samplesPerPixel - 1
        var minX = wide, minY = high, maxX = -1, maxY = -1
        for y in 0..<high {
            let row = data + y * rowBytes
            for x in 0..<wide
            where Double(row[x * 4 + alphaOffset]) / 255.0 > 0.05 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        let unit = CGFloat(scale)
        // Bitmap rows run top-down; NSImage coordinates run bottom-up.
        return NSRect(x: CGFloat(minX) / unit,
                      y: CGFloat(high - 1 - maxY) / unit,
                      width: CGFloat(maxX - minX + 1) / unit,
                      height: CGFloat(maxY - minY + 1) / unit)
    }

    private static func inkByScale(of image: NSImage) -> [Int: NSRect]? {
        var inks: [Int: NSRect] = [:]
        for scale in scales where scale > 0 {
            guard let ink = inkBounds(of: image, scale: scale) else { return nil }
            inks[scale] = ink
        }
        return inks.isEmpty ? nil : inks
    }
}
