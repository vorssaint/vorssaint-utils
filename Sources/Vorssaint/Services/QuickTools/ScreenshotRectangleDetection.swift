// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Vision

/// Detect visible shapes in captured pixels, independent of Accessibility or
/// the window server. Rectangles are normalized in top-left view coordinates.
enum ScreenshotRectangleDetection {
    struct WindowTarget {
        let id: CGWindowID
        let frame: CGRect

        // Crop edges round out to whole pixels. Only the full buffer
        // preserves the window's original pixels-per-point ratio.
        func scale(pixelWidth: Int) -> CGFloat {
            CGFloat(pixelWidth) / frame.width
        }

        func crop(_ rect: CGRect, from image: CGImage) -> CGImage? {
            guard frame.contains(rect), ScreenshotRectangleDetection.matchesFrame(image, frame: frame) else { return nil }
            let local = rect.offsetBy(dx: -frame.minX, dy: -frame.minY)
            let pixels = ScreenshotSupport.imagePixelRect(
                fromView: local, viewSize: frame.size,
                imageSize: CGSize(width: image.width, height: image.height))
            return image.cropping(to: pixels)
        }
    }

    struct WindowCandidates {
        let rectangles: [CGRect]
        let source: WindowTarget?
    }

    static func candidates(in image: CGImage) -> [CGRect] {
        let request = VNDetectRectanglesRequest()
        request.minimumSize = 0.06
        request.minimumAspectRatio = 0.2
        request.minimumConfidence = 0.55
        request.quadratureTolerance = 10
        request.maximumObservations = 32
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return [] }
        return (request.results ?? []).compactMap { observation in
            let detected = observation.boundingBox
            // Reject skewed quadrilaterals and full-frame borders. A crop
            // preview must describe the enclosed box, not a perspective shape.
            let tolerance: CGFloat = 0.018
            guard abs(observation.topLeft.y - observation.topRight.y) < tolerance,
                  abs(observation.bottomLeft.y - observation.bottomRight.y) < tolerance,
                  abs(observation.topLeft.x - observation.bottomLeft.x) < tolerance,
                  abs(observation.topRight.x - observation.bottomRight.x) < tolerance,
                  detected.width * detected.height < 0.92 else { return nil }
            return CGRect(x: detected.minX, y: 1 - detected.maxY,
                          width: detected.width, height: detected.height)
        }
    }

    static func candidates(in image: CGImage, within region: CGRect) -> [CGRect] {
        let pixelBounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let pixelRect = CGRect(x: region.minX * pixelBounds.width, y: region.minY * pixelBounds.height,
                               width: region.width * pixelBounds.width, height: region.height * pixelBounds.height)
            .integral.intersection(pixelBounds)
        guard !pixelRect.isEmpty, let cropped = image.cropping(to: pixelRect) else { return [] }
        return candidates(in: cropped).map { rect in
            CGRect(x: (pixelRect.minX + rect.minX * pixelRect.width) / pixelBounds.width,
                   y: (pixelRect.minY + rect.minY * pixelRect.height) / pixelBounds.height,
                   width: rect.width * pixelRect.width / pixelBounds.width,
                   height: rect.height * pixelRect.height / pixelBounds.height)
        }
    }

    static func matchesFrame(_ image: CGImage, frame: CGRect) -> Bool {
        guard frame.width > 0, frame.height > 0, image.height > 0 else { return false }
        let relativeAspect = CGFloat(image.width) / CGFloat(image.height) / (frame.width / frame.height)
        return abs(relativeAspect - 1) < 0.015
    }

    static func project(_ rectangles: [CGRect], into region: CGRect) -> [CGRect] {
        rectangles.map { rect in
            CGRect(x: region.minX + rect.minX * region.width,
                   y: region.minY + rect.minY * region.height,
                   width: rect.width * region.width, height: rect.height * region.height)
        }
    }

    static func preview(at point: CGPoint, in bounds: CGRect, window: [CGRect]?, display: [CGRect])
        -> (rect: CGRect?, fromWindow: Bool) {
        if let window, let hit = target(at: point, in: bounds, candidates: window) {
            return (hit, true)
        }
        return (target(at: point, in: bounds, candidates: display), false)
    }

    static func target(at point: CGPoint, in bounds: CGRect, candidates: [CGRect]) -> CGRect? {
        guard bounds.width > 0, bounds.height > 0, bounds.contains(point) else { return nil }
        let normalized = CGPoint(x: (point.x - bounds.minX) / bounds.width,
                                 y: (point.y - bounds.minY) / bounds.height)
        guard let target = candidates.filter({ $0.contains(normalized) }).min(by: {
            $0.width * $0.height < $1.width * $1.height
        }) else { return nil }
        return CGRect(x: bounds.minX + target.minX * bounds.width,
                      y: bounds.minY + target.minY * bounds.height,
                      width: target.width * bounds.width,
                      height: target.height * bounds.height).intersection(bounds)
    }
}

extension ScreenshotRectangleDetection {
    // Space moves the drag origin with the pointer, even over long distances.
    static func isSelectionClick(from origin: CGPoint, to end: CGPoint, didPan: Bool) -> Bool {
        !didPan && ScreenshotSupport.isClick(from: origin, to: end)
    }

    static func panned(_ rect: CGRect, from start: CGPoint, to end: CGPoint, within bounds: CGRect) -> CGRect {
        ScreenshotSupport.movedRect(rect, by: CGPoint(x: end.x - start.x, y: end.y - start.y), within: bounds)
    }

    static func completesResize(from origin: CGPoint, to end: CGPoint, didDrag: Bool) -> Bool {
        didDrag || origin != end
    }

    static func resizeEdges(at point: CGPoint, of rect: CGRect) -> (horizontal: CGFloat, vertical: CGFloat) {
        let inset: CGFloat = 8
        guard rect.insetBy(dx: -inset, dy: -inset).contains(point) else { return (0, 0) }
        func edge(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
            let left = abs(value - lower)
            let right = abs(value - upper)
            guard min(left, right) <= inset else { return 0 }
            return left <= right ? -1 : 1
        }
        return (edge(point.x, rect.minX, rect.maxX), edge(point.y, rect.minY, rect.maxY))
    }

    static func resized(_ rect: CGRect, from origin: CGPoint, to point: CGPoint,
                        edges: (horizontal: CGFloat, vertical: CGFloat), within bounds: CGRect) -> CGRect {
        let edgeX = edges.horizontal < 0 ? rect.minX : rect.maxX
        let edgeY = edges.vertical < 0 ? rect.minY : rect.maxY
        let adjustedPoint = CGPoint(x: edgeX + (point.x - origin.x),
                                    y: edgeY + (point.y - origin.y))
        return resized(rect, toward: adjustedPoint, edges: edges, within: bounds)
    }

    static func resized(_ rect: CGRect, toward point: CGPoint,
                        edges: (horizontal: CGFloat, vertical: CGFloat), within bounds: CGRect) -> CGRect {
        let minX = edges.horizontal < 0 ? max(bounds.minX, min(point.x, rect.maxX - 2)) : rect.minX
        let maxX = edges.horizontal > 0 ? min(bounds.maxX, max(point.x, rect.minX + 2)) : rect.maxX
        let minY = edges.vertical < 0 ? max(bounds.minY, min(point.y, rect.maxY - 2)) : rect.minY
        let maxY = edges.vertical > 0 ? min(bounds.maxY, max(point.y, rect.minY + 2)) : rect.maxY
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
