// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Runs the editor's production press, hover, selection, dirty-state,
/// remembered dim, dim slider and style-bar rules for spotlight regions
/// against plain state. No window is created.
enum ScreenshotSpotlightEditingTests {
    /// Stands in for the app defaults, so the remembered dim is read back
    /// without writing the test process's own.
    enum UserDefaults {
        final class Store {
            private(set) var doubles: [String: Double] = [:]
            func set(_ value: Double, forKey key: String) { doubles[key] = value }
        }
        static let standard = Store()
    }

    /// Records the cursor the hover rule picks.
    final class NSCursor {
        static let openHand = NSCursor()
        static let crosshair = NSCursor()
        static let iBeam = NSCursor()
        static let arrow = NSCursor()
        static let resizeLeftRight = NSCursor()
        static let resizeUpDown = NSCursor()
        static let dragCopy = NSCursor()
        enum FrameResizePosition { case topLeft, topRight, bottomLeft, bottomRight }
        struct FrameResizeDirections { static let all = FrameResizeDirections() }
        static let diagonalResize = NSCursor()
        static func frameResize(position: FrameResizePosition, directions: FrameResizeDirections) -> NSCursor {
            diagonalResize
        }
        static var current: NSCursor?
        func set() { NSCursor.current = self }
    }

    class State {
        var tool: ScreenshotSupport.Tool = .spotlight
        var annotations: [ScreenshotSupport.Annotation] = []
        var selectedID: UUID?
        var draftID: UUID?
        let scale: CGFloat = 1
        let imageSize = CGSize(width: 200, height: 100)
        var dragStart: CGPoint = .zero
        var dragRegistered = false
        var duplicatesOnDrag = false
        var editingSelectedAnnotation = false
        var cropDraft: CGRect?
        var cropLoupePoint: CGPoint?
        var activeHandle: ScreenshotSupport.Handle?
        var cropResizeOrigin: CGRect?
        var cropMoveOrigin: CGRect?
        var cropSelectionOrigin: CGRect?
        var expansionDraft: CGRect?
        var expansionHandle: ScreenshotSupport.Handle?
        var expansionStartPoint: CGPoint?
        var expansionRejected = false
        let currentDisplayZoom: CGFloat = 1
        var color: ScreenshotSupport.ColorID = .red
        var stroke: ScreenshotSupport.StrokeID = .medium
        var arrowStyle: ScreenshotSupport.ArrowStyleID = .filled
        var blurLevel = ScreenshotSupport.BlurStrength.defaultLevel
        var blurStyle: ScreenshotSupport.BlurStyleID = .pixelate
        var blurTextOnly = false
        var selectDrags: [CGPoint] = []

        let baseImage: CGImage
        var cleanImage: CGImage?
        var cleanAnnotations: [ScreenshotSupport.SavedAnnotation] = []
        var backdropStyle = ScreenshotSupport.BackdropStyle()
        var cleanBackdropStyle = ScreenshotSupport.BackdropStyle().sanitized()
        var watermarkStyle = ScreenshotSupport.WatermarkStyle()
        var cleanWatermarkStyle = ScreenshotSupport.WatermarkStyle().sanitized()
        var annotationShadowsEnabled = false
        var cleanAnnotationShadowsEnabled = false
        var spotlightDimStrength: CGFloat = 0.5
        var cleanSpotlightDimStrength: CGFloat = 0.5
        var isDirty = false

        init(image: CGImage) {
            baseImage = image
            cleanImage = image
        }

        var registeredUndo = 0
        func registerUndo() { registeredUndo += 1 }
        func wordIndex(at point: CGPoint) -> Int? { nil }
        func beginSelectDrag(at point: CGPoint) { selectDrags.append(point) }
        @discardableResult
        func ensureBlurSample(_ style: ScreenshotSupport.BlurStyleID, level: Int) -> Bool { true }
    }

    static func run(_ suite: TestSuite) {
        guard let image = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8,
                                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        else {
            suite.expect(false, "the spotlight editing fixture has a capture")
            return
        }
        let rect = CGRect(x: 40, y: 20, width: 120, height: 60)
        func model(tool: ScreenshotSupport.Tool, selected: ScreenshotSupport.Tool) -> Model {
            let model = Model(image: image)
            model.tool = tool
            let mark = ScreenshotSupport.Annotation(tool: selected, rect: rect)
            model.annotations = [mark]
            model.selectedID = mark.id
            return model
        }

        let corner = model(tool: .spotlight, selected: .spotlight)
        corner.beginDrag(at: CGPoint(x: rect.minX, y: rect.minY), duplicating: false)
        let edge = model(tool: .spotlight, selected: .spotlight)
        edge.beginDrag(at: CGPoint(x: rect.minX, y: rect.minY + 15), duplicating: false)
        suite.expect(corner.editingSelectedAnnotation && corner.annotations.count == 1
                && corner.selectDrags.count == 1
                && edge.editingSelectedAnnotation && edge.annotations.count == 1,
               "the spotlight tool resizes a fresh region from its handles and moves it by its edge")

        let inside = model(tool: .spotlight, selected: .spotlight)
        inside.beginDrag(at: CGPoint(x: rect.midX, y: rect.midY), duplicating: false)
        suite.expect(!inside.editingSelectedAnnotation && inside.selectDrags.isEmpty
                && inside.annotations.count == 2 && inside.selectedID == nil
                && inside.registeredUndo == 0
                && inside.annotations.last?.tool == .spotlight
                && inside.draftID == inside.annotations.last?.id,
               "a drag inside a fresh spotlight region starts another region")

        let box = model(tool: .rect, selected: .rect)
        box.beginDrag(at: CGPoint(x: rect.midX, y: rect.midY), duplicating: false)
        suite.expect(box.editingSelectedAnnotation && box.annotations.count == 1,
               "other rectangle tools still move a fresh mark from inside it")

        let expanding = model(tool: .expandCanvas, selected: .rect)
        expanding.beginDrag(at: CGPoint(x: rect.midX, y: rect.midY), duplicating: false)
        Bar(model: expanding).updateHoverCursor(at: CGPoint(x: rect.midX, y: rect.midY), optionHeld: false)
        suite.expect(!expanding.editingSelectedAnnotation && expanding.selectDrags.isEmpty
                && expanding.annotations.count == 1
                && expanding.expansionDraft == CGRect(origin: .zero, size: expanding.imageSize)
                && NSCursor.current === NSCursor.crosshair,
               "expanding the canvas never moves a picked mark, and the hover never offers to")

        let hovered = model(tool: .spotlight, selected: .spotlight)
        Bar(model: hovered).updateHoverCursor(at: CGPoint(x: rect.midX, y: rect.midY), optionHeld: false)
        let insideCursor = NSCursor.current
        Bar(model: hovered).updateHoverCursor(at: CGPoint(x: rect.minX, y: rect.minY), optionHeld: false)
        let cornerCursor = NSCursor.current
        Bar(model: hovered).updateHoverCursor(at: CGPoint(x: rect.minX, y: rect.minY + 15), optionHeld: false)
        let edgeCursor = NSCursor.current
        Bar(model: model(tool: .rect, selected: .rect))
            .updateHoverCursor(at: CGPoint(x: rect.midX, y: rect.midY), optionHeld: false)
        let boxCursor = NSCursor.current
        suite.expect(insideCursor === NSCursor.crosshair && cornerCursor === NSCursor.openHand
                && edgeCursor === NSCursor.openHand && boxCursor === NSCursor.openHand,
               "the spotlight hover offers a fresh region's handles and edge, and draws inside it")

        // Text grips and Option offer what a press there would do.
        let text = model(tool: .select, selected: .text)
        func cursor(_ point: CGPoint, optionHeld: Bool = false) -> NSCursor? {
            Bar(model: text).updateHoverCursor(at: point, optionHeld: optionHeld)
            return NSCursor.current
        }
        let unpicked = model(tool: .select, selected: .text)
        unpicked.selectedID = nil
        Bar(model: unpicked).updateHoverCursor(at: CGPoint(x: rect.maxX, y: rect.midY), optionHeld: false)
        let unpickedSide = NSCursor.current
        suite.expect(cursor(CGPoint(x: rect.maxX, y: rect.midY)) === NSCursor.resizeLeftRight
                && cursor(CGPoint(x: rect.minX - 4, y: rect.midY)) === NSCursor.resizeLeftRight
                && cursor(CGPoint(x: rect.maxX, y: rect.maxY)) === NSCursor.diagonalResize
                && cursor(CGPoint(x: rect.minX, y: rect.minY)) === NSCursor.diagonalResize
                && cursor(CGPoint(x: rect.midX, y: rect.midY)) === NSCursor.arrow
                && unpickedSide === NSCursor.arrow,
               "selected text offers its sides for wrapping and its corners for scaling, and nothing else does")
        suite.expect(cursor(CGPoint(x: rect.midX, y: rect.midY), optionHeld: true) === NSCursor.dragCopy
                && cursor(CGPoint(x: rect.maxX + 40, y: rect.midY), optionHeld: true) === NSCursor.arrow,
               "holding Option over a mark offers a copy, and only over a mark")

        // Selected text draws grips at its corners and sides, and none on top or bottom.
        func grips(_ selected: ScreenshotSupport.Tool) -> [ScreenshotSupport.Handle: Bool] {
            let picked = model(tool: .select, selected: selected)
            let size = picked.imageSize
            guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                          bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return [:] }
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            Bar(model: picked).drawSelectionChrome(context)
            guard let image = context.makeImage() else { return [:] }
            var drawn: [ScreenshotSupport.Handle: Bool] = [:]
            for handle in ScreenshotSupport.Handle.allCases {
                let point = handle.position(in: rect)
                drawn[handle] = ScreenshotCanvasSupportTests.pixel(image, x: Int(point.x), y: Int(point.y))
                    == [255, 255, 255, 255]
            }
            return drawn
        }
        let textGrips = grips(.text)
        suite.expect(textGrips[.topLeft] == true && textGrips[.topRight] == true
                && textGrips[.bottomLeft] == true && textGrips[.bottomRight] == true
                && textGrips[.left] == true && textGrips[.right] == true
                && textGrips[.top] == false && textGrips[.bottom] == false,
               "selected text shows grips at its corners and sides: \(textGrips)")

        let pickedRegion = model(tool: .select, selected: .spotlight)
        let pickedBox = model(tool: .select, selected: .rect)
        let nothingPicked = Model(image: image)
        nothingPicked.tool = .select
        suite.expect(!Bar(model: pickedRegion).showsColorControls
                && Bar(model: pickedRegion).showsSpotlightControls
                && Bar(model: pickedBox).showsColorControls
                && !Bar(model: pickedBox).showsSpotlightControls
                && Bar(model: corner).showsSpotlightControls
                && !Bar(model: corner).showsColorControls
                && !Bar(model: nothingPicked).showsSpotlightControls,
               "a picked spotlight region shows the dim control instead of color and thickness")

        let saved = Model(image: image)
        var mark = ScreenshotSupport.Annotation(tool: .image, imageAsset: .init(image: image))
        weak var originalAsset = mark.imageAsset
        saved.annotations = [mark]
        saved.cleanAnnotations = saved.annotations.map(ScreenshotSupport.SavedAnnotation.init)
        saved.refreshDirtyState()
        let startsClean = !saved.isDirty
        mark.imageAsset = .init(image: image)
        saved.annotations = [mark]
        saved.refreshDirtyState()
        suite.expect(startsClean && saved.isDirty && originalAsset == nil,
                     "replacing an image in the same annotation is dirty without retaining the saved pixels")

        let empty = Model(image: image)
        empty.spotlightDimStrength = 0.8
        empty.refreshDirtyState()
        let lit = Model(image: image)
        lit.annotations = [ScreenshotSupport.Annotation(tool: .spotlight, rect: rect)]
        lit.cleanAnnotations = lit.annotations.map(ScreenshotSupport.SavedAnnotation.init)
        lit.refreshDirtyState()
        let litClean = !lit.isDirty
        lit.spotlightDimStrength = 0.8
        lit.refreshDirtyState()
        suite.expect(!empty.isDirty && litClean && lit.isDirty,
               "moving the dim marks the edit changed only when a spotlight region exists")

        let remembering = Model(image: image)
        remembering.spotlightDimStrength = 0.35
        suite.expect(UserDefaults.standard.doubles[DefaultsKey.screenshotSpotlightDim] == 0.35,
               "moving the dim remembers it for the next capture")

        let dimming = Model(image: image)
        let dim = Bar(model: dimming).spotlightDimValue
        dim.wrappedValue = 0.52
        let roundedDown = dimming.spotlightDimStrength
        dim.wrappedValue = 0.68
        let roundedUp = dimming.spotlightDimStrength
        dim.wrappedValue = 1.3
        suite.expect(roundedDown == 0.5 && roundedUp == 0.7 && dimming.spotlightDimStrength == 1
                && ScreenshotSupport.steppedSpotlightDim(-0.2) == 0
                && ScreenshotSupport.steppedSpotlightDim(0.35) == 0.35,
               "the continuous dim slider settles on the nearest 5% step")
    }
}
