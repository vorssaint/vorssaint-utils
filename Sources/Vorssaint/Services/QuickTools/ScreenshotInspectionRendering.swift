// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Rulers, guides and magnifiers. Like every mark, they draw in image pixels
/// with a top-left origin, and the canvas, the live measurement and the
/// exporter share this code.
extension ScreenshotRenderer {
    /// The ruler's own line is thinner than a shape's at the same setting:
    /// it marks a distance, and a heavy stroke would cover the edges it
    /// measures between.
    static func rulerLineWidth(_ stroke: ScreenshotSupport.StrokeID, scale: CGFloat) -> CGFloat {
        max(1, stroke.width / 2) * scale
    }

    /// A line with a short tick at each end and its length on a tag beside
    /// the middle. The tag moves to the other side when it would leave the
    /// capture, so a measurement along an edge still reads.
    static func drawRuler(_ annotation: ScreenshotSupport.Annotation,
                          in context: CGContext,
                          imageSize: CGSize,
                          scale: CGFloat,
                          shadowsEnabled: Bool) {
        guard annotation.points.count >= 2 else { return }
        let start = annotation.points[0]
        let end = annotation.points[1]
        let length = hypot(end.x - start.x, end.y - start.y)
        guard length > 0 else { return }
        let normal = CGPoint(x: -(end.y - start.y) / length, y: (end.x - start.x) / length)
        let tick = 5 * scale
        let ink = color(annotation.color)

        context.saveGState()
        applyShadow(context, scale: scale, enabled: shadowsEnabled)
        context.setStrokeColor(ink)
        context.setLineWidth(rulerLineWidth(annotation.stroke, scale: scale))
        context.setLineCap(.butt)
        context.beginPath()
        context.move(to: start)
        context.addLine(to: end)
        for point in [start, end] {
            context.move(to: CGPoint(x: point.x - normal.x * tick, y: point.y - normal.y * tick))
            context.addLine(to: CGPoint(x: point.x + normal.x * tick, y: point.y + normal.y * tick))
        }
        context.strokePath()
        context.restoreGState()

        // The text holds the unit; the length always follows the ends.
        let label = ScreenshotInspectionSupport.measureLabel(
            lengthPixels: length, scale: scale,
            unit: ScreenshotInspectionSupport.MeasureUnit.sanitized(annotation.text))
        drawMeasureTag(label, color: annotation.color,
                       middle: CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2),
                       normal: normal, imageSize: imageSize, scale: scale, in: context)
    }

    /// The tag that names a length, shared with the live measurement.
    static func drawMeasureTag(_ text: String,
                               color colorID: ScreenshotSupport.ColorID,
                               middle: CGPoint,
                               normal: CGPoint,
                               imageSize: CGSize,
                               scale: CGFloat,
                               in context: CGContext) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11 * scale, weight: .semibold)
        let light = colorID == .white || colorID == .yellow
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: light ? NSColor(srgbRed: 0.09, green: 0.09, blue: 0.11, alpha: 1) : NSColor.white,
        ]
        let textSize = text.size(withAttributes: attributes)
        let size = CGSize(width: ceil(textSize.width) + 10 * scale, height: ceil(textSize.height) + 4 * scale)
        let gap = 5 * scale
        // Above a flat line and to the right of an upright one, read the way
        // the editor's other labels sit.
        var direction = normal
        if direction.y > 0 || (abs(direction.y) < 0.001 && direction.x < 0) {
            direction = CGPoint(x: -direction.x, y: -direction.y)
        }
        func tagRect(_ direction: CGPoint) -> CGRect {
            let reach = abs(direction.x) * size.width / 2 + abs(direction.y) * size.height / 2 + gap
            let center = CGPoint(x: middle.x + direction.x * reach, y: middle.y + direction.y * reach)
            return CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                          width: size.width, height: size.height)
        }
        var rect = tagRect(direction)
        let bounds = CGRect(origin: .zero, size: imageSize)
        if !bounds.contains(rect) {
            let flipped = tagRect(CGPoint(x: -direction.x, y: -direction.y))
            if bounds.contains(flipped) { rect = flipped }
        }
        context.saveGState()
        context.setFillColor(color(colorID, alpha: 0.95))
        context.addPath(CGPath(roundedRect: rect, cornerWidth: size.height / 2,
                               cornerHeight: size.height / 2, transform: nil))
        context.fillPath()
        context.restoreGState()
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        text.draw(at: CGPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2),
                  withAttributes: attributes)
        NSGraphicsContext.current = previous
    }

    /// A thin dashed line across the capture, for checking that things line up.
    static func drawGuide(_ annotation: ScreenshotSupport.Annotation,
                          in context: CGContext,
                          scale: CGFloat) {
        guard annotation.points.count >= 2 else { return }
        context.saveGState()
        context.setStrokeColor(color(annotation.color))
        context.setLineWidth(max(1, scale))
        context.setLineDash(phase: 0, lengths: [6 * scale, 4 * scale])
        context.beginPath()
        context.move(to: annotation.points[0])
        context.addLine(to: annotation.points[1])
        context.strokePath()
        context.restoreGState()
    }

    /// What the magnifiers of one drawing pass show. Each lens is composed
    /// once, over its own area: the capture and the marks below it, enlarged.
    /// A lens drawn again under a higher one reuses that view instead of
    /// composing its own lower layers anew, so a pass composes every lens
    /// once however the lenses overlap, where each lens repeating everything
    /// below it would double the work with every lens added.
    final class LensViews {
        private var views: [UUID: CGImage?] = [:]
        /// How many lenses this pass composed.
        private(set) var composedCount = 0

        /// The lens's view, composed on first use.
        func view(for id: UUID, compose: () -> CGImage?) -> CGImage? {
            if let view = views[id] { return view }
            let view = compose()
            composedCount += 1
            views[id] = .some(view)
            return view
        }
    }

    /// A lens bigger than this many pixels across is composed at a lower
    /// resolution and enlarged, so its view stays a small bitmap.
    static let largestLensViewSide: CGFloat = 2048

    /// A round lens over its own area, showing what is below it enlarged:
    /// the capture and every mark under the lens, so a blurred or erased
    /// area stays hidden inside it too. Pixels stay square at any zoom.
    static func drawMagnifier(_ annotation: ScreenshotSupport.Annotation,
                              below: [ScreenshotSupport.Annotation],
                              in context: CGContext,
                              blurSources: BlurSources,
                              imageSize: CGSize,
                              scale: CGFloat,
                              annotationShadowsEnabled: Bool,
                              skippingText editingID: UUID?,
                              spotlightDimStrength: CGFloat,
                              lenses: LensViews) {
        let rect = annotation.rect.standardized
        guard rect.width >= 2, rect.height >= 2 else { return }
        let width = annotation.stroke.width * scale
        let view = lenses.view(for: annotation.id) {
            composeLensView(annotation, rect: rect, below: below, blurSources: blurSources,
                            imageSize: imageSize, scale: scale,
                            annotationShadowsEnabled: annotationShadowsEnabled,
                            skippingText: editingID, spotlightDimStrength: spotlightDimStrength,
                            lenses: lenses)
        }

        if let view {
            context.saveGState()
            context.addPath(CGPath(ellipseIn: rect, transform: nil))
            context.clip()
            context.interpolationQuality = .none
            // The view is a bitmap, upright; the marks' space runs downward.
            context.translateBy(x: 0, y: rect.minY + rect.maxY)
            context.scaleBy(x: 1, y: -1)
            context.draw(view, in: rect)
            context.restoreGState()
        }

        context.saveGState()
        applyShadow(context, scale: scale, enabled: annotationShadowsEnabled)
        context.setStrokeColor(color(annotation.color))
        context.setLineWidth(width)
        context.addPath(CGPath(ellipseIn: rect.insetBy(dx: width / 2, dy: width / 2), transform: nil))
        context.strokePath()
        context.restoreGState()
    }

    /// The lens's area as it shows it: the capture and the marks below,
    /// enlarged about the lens's centre, one bitmap pixel per image pixel.
    /// A lens below it draws from its own view, already composed this pass.
    private static func composeLensView(_ annotation: ScreenshotSupport.Annotation,
                                        rect: CGRect,
                                        below: [ScreenshotSupport.Annotation],
                                        blurSources: BlurSources,
                                        imageSize: CGSize,
                                        scale: CGFloat,
                                        annotationShadowsEnabled: Bool,
                                        skippingText editingID: UUID?,
                                        spotlightDimStrength: CGFloat,
                                        lenses: LensViews) -> CGImage? {
        let resolution = min(1, largestLensViewSide / max(rect.width, rect.height))
        let width = max(1, Int((rect.width * resolution).rounded(.up)))
        let height = max(1, Int((rect.height * resolution).rounded(.up)))
        let space = blurSources.image?.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // The marks' top-left space over the lens's area, enlarged about its centre.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: resolution, y: -resolution)
        context.translateBy(x: -rect.minX, y: -rect.minY)
        let magnification = CGFloat(ScreenshotSupport.sanitizedMagnification(annotation.magnification))
        context.translateBy(x: rect.midX, y: rect.midY)
        context.scaleBy(x: magnification, y: magnification)
        context.translateBy(x: -rect.midX, y: -rect.midY)
        context.interpolationQuality = .none
        if let image = blurSources.image {
            let origin = blurSources.imageOrigin
            let target = CGRect(x: origin.x, y: origin.y, width: CGFloat(image.width),
                                height: CGFloat(image.height))
            context.saveGState()
            context.translateBy(x: 0, y: target.minY + target.maxY)
            context.scaleBy(x: 1, y: -1)
            context.draw(image, in: target)
            context.restoreGState()
        }
        drawAnnotationLayers(below, in: context, blurSources: blurSources, imageSize: imageSize,
                             scale: scale, annotationShadowsEnabled: annotationShadowsEnabled,
                             skippingText: editingID, spotlightDimStrength: spotlightDimStrength,
                             lenses: lenses)
        return context.makeImage()
    }
}
