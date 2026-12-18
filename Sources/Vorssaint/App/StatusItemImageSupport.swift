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

    static func rasterized(size: NSSize,
                           isTemplate: Bool,
                           scales: [Int] = StatusItemImageSupport.scales,
                           draw: @escaping (NSRect) -> Void) -> NSImage? {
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
            draw(NSRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        guard !image.representations.isEmpty else { return nil }
        image.isTemplate = isTemplate
        return image
    }
}
