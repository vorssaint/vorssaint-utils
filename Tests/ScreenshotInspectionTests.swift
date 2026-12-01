// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import ImageIO

/// The screenshot editor's inspection rules, on synthetic pixels.
enum ScreenshotInspectionTests {
    typealias Inspection = ScreenshotInspectionSupport
    typealias Output = ScreenshotOutputSupport
    typealias RGBA = Inspection.RGBA

    static let white = RGBA(255, 255, 255)
    static let black = RGBA(0, 0, 0)

    /// An sRGB image whose pixel (x, y), top row first, is `color(x, y)`.
    static func image(width: Int, height: Int, color: (Int, Int) -> RGBA) -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let pixel = color(x, y)
                let alpha = Int(pixel.alpha)
                let offset = (y * width + x) * 4
                bytes[offset] = UInt8(Int(pixel.red) * alpha / 255)
                bytes[offset + 1] = UInt8(Int(pixel.green) * alpha / 255)
                bytes[offset + 2] = UInt8(Int(pixel.blue) * alpha / 255)
                bytes[offset + 3] = pixel.alpha
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    static func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> RGBA {
        Inspection.pixelGrid(of: image, region: CGRect(x: x, y: y, width: 1, height: 1))!.pixels[0]
    }

    /// Draws `annotations` over `base` the way the exporter does.
    static func rendered(_ base: CGImage, _ annotations: [ScreenshotSupport.Annotation]) -> CGImage {
        ScreenshotRenderer.renderExport(
            baseImage: base, annotations: annotations,
            blurSources: ScreenshotRenderer.BlurSources(image: base),
            scale: 1, annotationShadowsEnabled: false,
            watermark: ScreenshotSupport.WatermarkStyle(), watermarkImage: nil,
            style: ScreenshotSupport.BackdropStyle(kind: .none, cornerRadius: 0),
            fill: .none, downscaleTo1x: false)!.image
    }

    static func run(_ suite: TestSuite) {
        pixels(suite)
        measuring(suite)
        keys(suite)
        colors(suite)
        smartCrop(suite)
        colorKeys(suite)
        tools(suite)
        rendering(suite)
        resizing(suite)
        zooming(suite)
        comparison(suite)
        preferencesAndStrings(suite)
    }

    /// The editor's measuring keys, copied from the controller, over a real
    /// inspector.
    final class Keys {
        final class Model {
            let inspector = ScreenshotEditorInspector()
            var tool = ScreenshotSupport.Tool.arrow
            var cropDraft: CGRect?
            var fitted = 0
            func fitCropToContent() -> Bool {
                fitted += 1
                return true
            }
        }
        let model = Model()
        /// What the color keys copied; nil where the editor beeps instead.
        var copied: [RGBA?] = []
        func copyColor(_ color: RGBA?) { copied.append(color) }
    }

    static func keys(_ suite: TestSuite) {
        let keys = Keys()
        let inspector = keys.model.inspector
        // A dark card two levels of grey away from its window, softened over
        // a pixel, as macOS draws one.
        let row: [UInt8] = [42, 42, 42, 47, 48, 48, 48, 48, 49, 48, 48, 42, 42]
        inspector.setImage(image(width: row.count, height: 3) { x, _ in RGBA(row[x], row[x], row[x]) }, scale: 2)

        suite.expect(!keys.handleInspectionKey(kVK_RightArrow, shift: false, isRepeat: false)
                     && !keys.handleInspectionKey(kVK_UpArrow, shift: false, isRepeat: false)
                     && inspector.liveMode == nil,
                     "an arrow pressed with the pointer off the capture keeps its usual meaning")
        inspector.pointer = CGPoint(x: 6.3, y: 1.2)
        suite.expect(keys.handleInspectionKey(kVK_RightArrow, shift: false, isRepeat: false)
                     && inspector.liveMode == .distance(.horizontal)
                     && inspector.liveSpan == Inspection.Span(start: CGPoint(x: 3, y: 1.5),
                                                              end: CGPoint(x: 11, y: 1.5)),
                     "an arrow over the capture measures to the edges of a dark card")
        suite.expect(keys.handleInspectionKey(kVK_LeftArrow, shift: false, isRepeat: true)
                     && inspector.liveMode == .distance(.horizontal),
                     "a held arrow does not end the measurement it started")
        inspector.pointer = nil
        suite.expect(keys.handleInspectionKey(kVK_RightArrow, shift: false, isRepeat: false)
                     && inspector.liveMode == nil && inspector.liveSpan == nil,
                     "the same arrow ends a measurement even with the pointer off the capture")

        suite.expect(!keys.toggleLiveMode(.guide(.vertical), isRepeat: false)
                     && !keys.toggleLiveMode(.guide(.horizontal), isRepeat: false)
                     && inspector.liveMode == nil,
                     "a guide key pressed with the pointer off the capture keeps its usual meaning")
        suite.expect(!keys.handleInspectionKey(kVK_Escape, shift: false, isRepeat: false),
                     "escape without a measurement is left to the editor")
        inspector.pointer = CGPoint(x: 6.3, y: 1.2)
        suite.expect(keys.toggleLiveMode(.guide(.vertical), isRepeat: false)
                     && inspector.liveMode == .guide(.vertical) && inspector.liveSpan != nil,
                     "a guide key over the capture lays a guide through the pointer")
        inspector.pointer = nil
        suite.expect(keys.handleInspectionKey(kVK_Escape, shift: false, isRepeat: false)
                     && inspector.liveMode == nil && inspector.liveSpan == nil,
                     "escape cancels a running measurement with the pointer off the capture")
        inspector.pointer = CGPoint(x: 6.3, y: 1.2)
        suite.expect(inspector.liveMode == nil && inspector.liveSpan == nil,
                     "a canceled measurement does not come back when the pointer returns")

        typealias Tool = ScreenshotSupport.Tool
        func reserved(_ key: Int, _ modifiers: GlobalShortcutModifiers) -> Bool {
            Tool.isReservedEditorKey(GlobalShortcut(keyCode: Int64(key), modifiers: modifiers))
        }
        suite.expect(reserved(kVK_RightArrow, []) && reserved(kVK_UpArrow, [.shift])
                     && reserved(kVK_ANSI_S, [.option]) && reserved(kVK_ANSI_D, [.option])
                     && !reserved(kVK_ANSI_S, []) && !reserved(kVK_ANSI_D, [.option, .shift])
                     && !reserved(kVK_LeftArrow, [.control]),
                     "a tool cannot take the measuring keys, and keeps the keys around them")
    }

    // MARK: - Pixels

    static func pixels(_ suite: TestSuite) {
        let picture = image(width: 4, height: 3) { x, y in RGBA(UInt8(x * 60), UInt8(y * 100), 7) }
        let grid = Inspection.pixelGrid(of: picture, region: CGRect(x: 1, y: 1, width: 2, height: 2))
        suite.expect(grid?.width == 2 && grid?.height == 2
                     && grid?[0, 0] == RGBA(60, 100, 7) && grid?[1, 1] == RGBA(120, 200, 7),
                     "a region reads top row first in image pixels")
        suite.expect(Inspection.pixelGrid(of: picture, region: CGRect(x: 3, y: 2, width: 9, height: 9))?.pixels
                     == [RGBA(180, 200, 7)],
                     "a region past the edge reads only what is on the image")
        suite.expect(Inspection.pixelGrid(of: picture, region: CGRect(x: 9, y: 9, width: 2, height: 2)) == nil,
                     "a region off the image reads nothing")
        let wide = image(width: 100, height: 2) { x, _ in x < 50 ? black : RGBA(250, 0, 0) }
        let sampled = Inspection.pixelGrid(of: wide, region: CGRect(x: 0, y: 0, width: 100, height: 2),
                                           maximumSide: 10)
        suite.expect(sampled?.width == 10 && sampled.map { Set($0.pixels) } == [black, RGBA(250, 0, 0)],
                     "sampling a large region keeps real colors instead of blending them")
        let translucent = image(width: 1, height: 1) { _, _ in RGBA(200, 100, 50, 128) }
        let read = pixel(translucent, 0, 0)
        suite.expect(read.alpha == 128 && abs(Int(read.red) - 200) <= 2 && abs(Int(read.green) - 100) <= 2,
                     "a translucent pixel reads its own color, not one darkened by its alpha")
    }

    // MARK: - Measuring

    static func measuring(_ suite: TestSuite) {
        let gap = [black] + Array(repeating: white, count: 10) + [black]
        suite.expect(Inspection.similarRun(in: gap, around: 5) == 1..<11,
                     "the run stops at the edge on each side")
        let horizontal = Inspection.measuredSpan(line: gap, axis: .horizontal, pointer: CGPoint(x: 5.4, y: 7.8))
        suite.expect(horizontal == Inspection.Span(start: CGPoint(x: 1, y: 7.5), end: CGPoint(x: 11, y: 7.5))
                     && horizontal?.length == 10,
                     "a ten pixel gap measures ten, drawn across the pointer's pixel row")
        let vertical = Inspection.measuredSpan(line: gap, axis: .vertical, pointer: CGPoint(x: 3.2, y: 2))
        suite.expect(vertical == Inspection.Span(start: CGPoint(x: 3.5, y: 1), end: CGPoint(x: 3.5, y: 11)),
                     "a vertical measurement runs down the pointer's column")
        let gradient = (0..<20).map { RGBA(UInt8(100 + $0 * 4), 100, 100) }
        suite.expect(Inspection.similarRun(in: gradient, around: 3) == 0..<20,
                     "a soft gradient is one surface, not a row of edges")
        let edge = Array(repeating: white, count: 4) + Array(repeating: RGBA(200, 200, 200), count: 4)
        suite.expect(Inspection.similarRun(in: edge, around: 1) == 0..<4,
                     "a step past the tolerance is an edge")
        suite.expect(Inspection.measuredSpan(line: gap, axis: .horizontal, pointer: CGPoint(x: 40, y: 0)) == nil,
                     "a pointer past the line measures nothing")
        suite.expect(Inspection.similarRun(in: [white, white], around: 0) == 0..<2,
                     "a gap reaching the edge of the capture ends there")

        let size = CGSize(width: 30, height: 20)
        suite.expect(Inspection.guideSpan(axis: .vertical, pointer: CGPoint(x: 7.6, y: 3), imageSize: size)
                     == Inspection.Span(start: CGPoint(x: 7.5, y: 0), end: CGPoint(x: 7.5, y: 20))
                     && Inspection.guideSpan(axis: .horizontal, pointer: CGPoint(x: 1, y: 99), imageSize: size)
                     == Inspection.Span(start: CGPoint(x: 0, y: 19.5), end: CGPoint(x: 30, y: 19.5)),
                     "a guide crosses the whole capture through the pointer's pixel, kept on it")

        let horizontalMode = Inspection.LiveMode.distance(.horizontal)
        suite.expect(Inspection.toggledMode(nil, pressing: horizontalMode) == horizontalMode
                     && Inspection.toggledMode(horizontalMode, pressing: horizontalMode) == nil
                     && Inspection.toggledMode(horizontalMode, pressing: .guide(.vertical)) == .guide(.vertical),
                     "the same key ends a measurement and another key switches to its own")

        suite.expect(Inspection.measureLabel(lengthPixels: 240, scale: 2, unit: .points) == "120 pt"
                     && Inspection.measureLabel(lengthPixels: 240, scale: 2, unit: .pixels) == "240 px"
                     && Inspection.measureLabel(lengthPixels: 121, scale: 2, unit: .points) == "60.5 pt"
                     && Inspection.measureLabel(lengthPixels: 120, scale: 1, unit: .points) == "120 px",
                     "Retina lengths read in points by default and a 1x capture reads in pixels")
        suite.expect(Inspection.MeasureUnit.sanitized(nil) == .points
                     && Inspection.MeasureUnit.sanitized("px") == .pixels
                     && Inspection.MeasureUnit.sanitized("cm") == .points
                     && Inspection.MeasureUnit.points.toggled == .pixels,
                     "the unit starts in points and P switches it")
        let start = CGPoint(x: 10, y: 10)
        suite.expect(Inspection.constrainedEnd(from: start, to: CGPoint(x: 40, y: 14), axisLocked: true)
                     == CGPoint(x: 40, y: 10)
                     && Inspection.constrainedEnd(from: start, to: CGPoint(x: 13, y: 50), axisLocked: true)
                     == CGPoint(x: 10, y: 50)
                     && Inspection.constrainedEnd(from: start, to: CGPoint(x: 13, y: 50), axisLocked: false)
                     == CGPoint(x: 13, y: 50),
                     "Shift keeps a hand-drawn ruler flat or upright")
    }

    // MARK: - Colors

    static func colors(_ suite: TestSuite) {
        suite.expectClose(Inspection.contrastRatio(black, white), 21, "black on white", tol: 0.001)
        suite.expectClose(Inspection.contrastRatio(RGBA(0x77, 0x77, 0x77), white), 4.478, "#777 on white", tol: 0.01)
        suite.expectClose(Inspection.contrastRatio(white, RGBA(0x77, 0x77, 0x77)), 4.478,
                          "the ratio reads the same either way", tol: 0.01)
        suite.expect(Inspection.ContrastLevel(ratio: 7) == .aaa && Inspection.ContrastLevel(ratio: 4.5) == .aa
                     && Inspection.ContrastLevel(ratio: 4.49) == .aaLarge && Inspection.ContrastLevel(ratio: 2.9) == .fail,
                     "the WCAG levels start at 7, 4.5 and 3")
        suite.expectClose(Inspection.apcaContrast(text: black, background: white), 106.04, "APCA black on white", tol: 0.01)
        suite.expectClose(Inspection.apcaContrast(text: white, background: black), -107.88, "APCA white on black", tol: 0.01)
        suite.expectClose(Inspection.apcaContrast(text: RGBA(0x88, 0x88, 0x88), background: white), 63.06,
                          "APCA #888 on white", tol: 0.01)
        suite.expect(Inspection.apcaContrast(text: white, background: white) == 0,
                     "APCA reads no contrast between equal colors")
        suite.expect(RGBA(10, 171, 255).hex == "#0AABFF", "a color reads as upper case hex")

        let text = Inspection.PixelGrid(width: 3, height: 1, pixels: [white, RGBA(120, 120, 130), RGBA(20, 20, 40)])
        suite.expect(Inspection.darkest(in: text) == RGBA(20, 20, 40), "the text color is the darkest pixel")
        let mixed = Inspection.PixelGrid(width: 2, height: 1, pixels: [RGBA(0, 100, 200), RGBA(100, 0, 50)])
        suite.expect(Inspection.average(of: mixed) == RGBA(50, 50, 125), "the average is the mean color")
        let clear = Inspection.PixelGrid(width: 2, height: 1, pixels: [RGBA(0, 0, 0, 0), RGBA(90, 90, 90)])
        suite.expect(Inspection.average(of: clear) == RGBA(90, 90, 90) && Inspection.darkest(in: clear) == RGBA(90, 90, 90),
                     "transparent pixels hold no color")

        // A word on a page: mostly background, some ink, a few smoothed pixels.
        var page = Array(repeating: RGBA(250, 250, 250), count: 900)
        for index in 0..<60 { page[index * 7] = RGBA(30, 30, 30) }
        page[1] = RGBA(140, 140, 140)
        page[2] = RGBA(200, 60, 60)
        let pair = Inspection.dominantPair(in: Inspection.PixelGrid(width: 30, height: 30, pixels: page))
        suite.expect(pair?.background == RGBA(250, 250, 250) && pair?.foreground == RGBA(30, 30, 30),
                     "the pair is the page and its ink, never a stray smoothed pixel")
        let plain = Inspection.PixelGrid(width: 4, height: 4, pixels: Array(repeating: white, count: 16))
        suite.expect(Inspection.dominantPair(in: plain) == nil, "a single color has no contrast to rate")
        suite.expect(Inspection.sizeLabel(CGSize(width: 240, height: 96), scale: 2, unit: .points) == "120 × 48 pt"
                     && Inspection.sizeLabel(CGSize(width: 240, height: 96), scale: 2, unit: .pixels) == "240 × 96 px",
                     "a selection's size reads with one unit")
    }

    // MARK: - Smart crop

    static func smartCrop(_ suite: TestSuite) {
        var pixels = Array(repeating: white, count: 100)
        for y in 5..<7 { for x in 4..<7 { pixels[y * 10 + x] = black } }
        let grid = Inspection.PixelGrid(width: 10, height: 10, pixels: pixels)
        suite.expect(Inspection.contentRect(in: grid) == CGRect(x: 4, y: 5, width: 3, height: 2),
                     "fitting trims every plain border row and column")
        suite.expect(Inspection.contentRect(in: Inspection.PixelGrid(width: 3, height: 3,
                                                                    pixels: Array(repeating: white, count: 9))) == nil,
                     "a selection with nothing in it keeps its size")
        var noisy = Array(repeating: white, count: 25)
        noisy[0] = RGBA(252, 252, 252)
        noisy[12] = black
        suite.expect(Inspection.contentRect(in: Inspection.PixelGrid(width: 5, height: 5, pixels: noisy))
                     == CGRect(x: 2, y: 2, width: 1, height: 1),
                     "a near match of the border color is still border")
        var card = Array(repeating: RGBA(42, 42, 42), count: 25)
        card[12] = RGBA(48, 48, 48)
        suite.expect(Inspection.contentRect(in: Inspection.PixelGrid(width: 5, height: 5, pixels: card))
                     == CGRect(x: 2, y: 2, width: 1, height: 1),
                     "a dark card six levels off its window is content")
        var framed = Array(repeating: white, count: 36)
        for index in 0..<6 { framed[index] = black }
        suite.expect(Inspection.contentRect(in: Inspection.PixelGrid(width: 6, height: 6, pixels: framed))
                     == CGRect(x: 0, y: 0, width: 6, height: 1),
                     "content reaching a corner is kept, and the border is the color around it")

        // An element on a plain page, with marks left on the margin around it.
        let element = CGRect(x: 10, y: 10, width: 10, height: 10)
        let page = image(width: 60, height: 40) { x, y in
            element.contains(CGPoint(x: x, y: y)) ? black : white
        }
        let whole = CGRect(x: 0, y: 0, width: 60, height: 40)
        func marked(_ annotations: [ScreenshotSupport.Annotation]) -> CGImage {
            ScreenshotRenderer.renderMarked(baseImage: page, annotations: annotations,
                                            blurSources: ScreenshotRenderer.BlurSources(image: page),
                                            scale: 1, annotationShadowsEnabled: false,
                                            spotlightDimStrength: 0.5)!
        }
        suite.expect(Inspection.contentRect(of: marked([]), in: whole) == element,
                     "with no marks the crop fits the captured element")
        let sticker = CGRect(x: 44, y: 28, width: 6, height: 5)
        let pasted = ScreenshotSupport.Annotation(
            tool: .image, rect: sticker,
            imageAsset: ScreenshotSupport.ImageAsset(image: image(width: 6, height: 5) { _, _ in RGBA(30, 140, 60) }))
        let withImage = Inspection.contentRect(of: marked([pasted]), in: whole)
        suite.expect(withImage.map { $0.contains(element) && $0.contains(sticker) } == true,
                     "a pasted image on the plain margin stays inside the fitted crop")
        let label = ScreenshotSupport.Annotation(tool: .text, rect: CGRect(x: 30, y: 2, width: 24, height: 14),
                                                 text: "Hi", color: .red, textSize: 12)
        let withLabel = Inspection.contentRect(of: marked([label]), in: whole)
        suite.expect(withLabel.map { $0.contains(element) && $0.maxX > 30 && $0.minY < 10 } == true,
                     "a text label on the plain margin stays inside the fitted crop")
    }

    /// Spins the main run loop until `condition` holds or a second passes.
    static func wait(until condition: () -> Bool) {
        let end = Date().addingTimeInterval(1)
        while !condition() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    }

    static func colorKeys(_ suite: TestSuite) {
        typealias Queue = Inspection.LatestReadQueue<Int>
        var queue = Queue()
        var started = [queue.submit(1)]
        for rect in 2...50 { started.append(queue.submit(rect)) }
        started.append(queue.finish())
        started.append(queue.finish())
        suite.expect(started.compactMap { $0 } == [1, 50],
                     "a drag through fifty crops reads the first and the last, never those between")
        var dropped = Queue()
        _ = dropped.submit(1)
        _ = dropped.submit(2)
        dropped.dropWaiting()
        suite.expect(dropped.finish() == nil && dropped.running == nil,
                     "a crop that ends drops the read still waiting")

        let keys = Keys()
        let inspector = keys.model.inspector
        let left = RGBA(200, 40, 40), right = RGBA(40, 40, 200)
        inspector.setImage(image(width: 20, height: 10) { x, _ in x < 10 ? left : right }, scale: 1)

        // Tab belongs to keyboard navigation until a press on the capture.
        inspector.pointer = CGPoint(x: 3, y: 3)
        suite.expect(!keys.handleInspectionKey(kVK_Tab, shift: false, isRepeat: false)
                     && !keys.handleInspectionKey(kVK_Tab, shift: true, isRepeat: false)
                     && keys.copied.isEmpty,
                     "Tab and Shift-Tab move focus while the canvas does not hold the keyboard")
        inspector.keyboardOnCanvas = true
        suite.expect(keys.handleInspectionKey(kVK_Tab, shift: false, isRepeat: false)
                     && keys.copied.last == .some(left),
                     "Tab copies the color under the pointer once the canvas holds the keyboard")
        inspector.pointer = nil
        suite.expect(!keys.handleInspectionKey(kVK_Tab, shift: false, isRepeat: false)
                     && !inspector.keyboardOnCanvas,
                     "Tab off the capture moves focus on and takes the keyboard from the canvas")
        inspector.pointer = CGPoint(x: 3, y: 3)
        suite.expect(!keys.handleInspectionKey(kVK_Tab, shift: false, isRepeat: false) && keys.copied.count == 1,
                     "after focus moved on, Tab over the capture keeps moving it")

        // A click on the capture, then on a toolbar button, which may take
        // the focus, then the pointer back over the capture.
        inspector.pressBegan()
        inspector.canvasPressed()
        suite.expect(keys.handleInspectionKey(kVK_Tab, shift: false, isRepeat: false) && keys.copied.count == 2,
                     "a click on the capture gives the canvas the keyboard")
        inspector.pointer = nil
        inspector.pressBegan()
        inspector.pointer = CGPoint(x: 3, y: 3)
        suite.expect(!inspector.keyboardOnCanvas
                     && !keys.handleInspectionKey(kVK_Tab, shift: false, isRepeat: false)
                     && !keys.handleInspectionKey(kVK_Tab, shift: true, isRepeat: false)
                     && keys.copied.count == 2,
                     "after a click on a toolbar button, Tab over the capture is the button's, not a color copy")
        let controller = (try? String(contentsOfFile: "Sources/Vorssaint/Services/QuickTools/ScreenshotEditorController.swift",
                                      encoding: .utf8)) ?? ""
        let view = (try? String(contentsOfFile: "Sources/Vorssaint/UI/Screenshot/ScreenshotEditorView.swift",
                                encoding: .utf8)) ?? ""
        suite.expect(controller.contains("if event.type == .leftMouseDown { self.model.inspector.pressBegan() }")
                     && view.contains("model.inspector.canvasPressed()"),
                     "every press in the editor reaches the inspector, and the canvas's own press follows it")

        // C copies only the reading of the crop as it is now.
        keys.model.tool = .crop
        let first = CGRect(x: 0, y: 0, width: 10, height: 10)
        let second = CGRect(x: 10, y: 0, width: 10, height: 10)
        keys.model.cropDraft = first
        inspector.readSelection(first)
        wait { inspector.currentSelection != nil }
        suite.expect(inspector.currentSelection?.average == left
                     && keys.handleInspectionKey(kVK_ANSI_C, shift: false, isRepeat: false)
                     && keys.copied.last == .some(left),
                     "C copies the average color of the crop once it is read")
        keys.model.cropDraft = second
        inspector.readSelection(second)
        suite.expect(inspector.selection?.rect == first && inspector.currentSelection == nil
                     && keys.handleInspectionKey(kVK_ANSI_C, shift: false, isRepeat: false)
                     && keys.copied.last == .some(nil),
                     "C never copies the reading of an earlier crop while the new one is read")
        wait { inspector.currentSelection != nil }
        suite.expect(inspector.currentSelection?.rect == second && inspector.currentSelection?.average == right,
                     "the new crop's reading lands")

        for x in 0...10 {
            inspector.readSelection(CGRect(x: CGFloat(x), y: 0, width: 10, height: 10))
        }
        wait { inspector.currentSelection != nil }
        suite.expect(inspector.currentSelection?.rect == CGRect(x: 10, y: 0, width: 10, height: 10)
                     && inspector.currentSelection?.average == right,
                     "after a quick drag the reading is of the crop it ended on")
        inspector.readSelection(nil)
        suite.expect(inspector.selection == nil && inspector.currentSelection == nil,
                     "leaving the crop clears its reading")
    }

    // MARK: - Tools

    static func tools(_ suite: TestSuite) {
        typealias Tool = ScreenshotSupport.Tool
        suite.expect(Tool.editorTools.contains(.ruler) && Tool.editorTools.contains(.magnifier)
                     && !Tool.editorTools.contains(.guide) && !Tool.editorTools.contains(.image),
                     "the ruler and the magnifier are in the rail; guides and images are content only")
        let saved = "select,arrow,pixelate,crop,text,sticker,rect,highlight,freehand,line,ellipse,counter,redact,spotlight,expandCanvas"
        let ordered = Tool.ordered(from: saved)
        suite.expect(Array(ordered.prefix(15).map(\.rawValue)) == saved.split(separator: ",").map(String.init)
                     && Array(ordered.suffix(2)) == [.ruler, .magnifier],
                     "an order saved before the new tools keeps its keys and gains them at the end")
        suite.expect(Tool.ordered(from: "guide,ruler").first == .ruler
                     && Tool.startingTool(remembered: "guide") == .arrow
                     && Tool.startingTool(remembered: "ruler") == .ruler
                     && Tool.bindings(from: "guide=:1").isEmpty,
                     "a guide is never a rail tool, a starting tool or a binding")
        suite.expect(!Tool.ruler.dragsRect && !Tool.ruler.resizesWithHandles
                     && Tool.magnifier.dragsRect && Tool.magnifier.resizesWithHandles,
                     "a ruler is dragged as a line and a magnifier as an area")
        suite.expect(ScreenshotSupport.Annotation(tool: .magnifier).magnification == 2
                     && ScreenshotSupport.sanitizedMagnification(3) == 3
                     && ScreenshotSupport.sanitizedMagnification(0) == 2
                     && ScreenshotSupport.sanitizedMagnification(9) == 2,
                     "a magnifier starts at twice the size and an unknown magnification falls back to it")
        let ruler = ScreenshotSupport.Annotation(tool: .ruler, color: .blue, stroke: .large)
        suite.expect(ScreenshotSupport.selectionStyle(for: ruler)
                     == ScreenshotSupport.SelectionStyle(color: .blue, stroke: .large, arrowStyle: nil),
                     "a picked ruler shows its color and thickness")
    }

    // MARK: - Rendering

    /// Draws `annotations` over `base` in one pass that keeps its lens views
    /// in `lenses`, the way the exporter flattens a capture.
    static func rendered(_ base: CGImage, _ annotations: [ScreenshotSupport.Annotation],
                         lenses: ScreenshotRenderer.LensViews) -> CGImage {
        let context = CGContext(data: nil, width: base.width, height: base.height, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
        context.translateBy(x: 0, y: CGFloat(base.height))
        context.scaleBy(x: 1, y: -1)
        ScreenshotRenderer.drawAnnotations(annotations, in: context,
                                           blurSources: ScreenshotRenderer.BlurSources(image: base),
                                           imageSize: CGSize(width: base.width, height: base.height),
                                           scale: 1, annotationShadowsEnabled: false, lenses: lenses)
        return context.makeImage()!
    }

    static func magnifiers(_ suite: TestSuite) {
        func lens(_ rect: CGRect) -> ScreenshotSupport.Annotation {
            var lens = ScreenshotSupport.Annotation(tool: .magnifier, rect: rect, color: .red, stroke: .small)
            lens.magnification = 2
            return lens
        }
        // Black columns at x = 20 and x = 60 on white.
        let base = image(width: 80, height: 40) { x, _ in x == 20 || x == 60 ? black : white }
        let left = lens(CGRect(x: 10, y: 10, width: 20, height: 20))
        let right = lens(CGRect(x: 50, y: 10, width: 20, height: 20))
        let disjoint = ScreenshotRenderer.LensViews()
        let apart = rendered(base, [left, right], lenses: disjoint)
        suite.expect(pixel(apart, 21, 20) == black && pixel(apart, 61, 20) == black
                     && pixel(apart, 22, 20) == white && pixel(apart, 62, 20) == white
                     && disjoint.composedCount == 2,
                     "two lenses apart each enlarge what is under them, composed once each")

        // A lens over a lens enlarges what the lower one shows.
        let upper = lens(CGRect(x: 10, y: 10, width: 20, height: 20))
        let stacked = ScreenshotRenderer.LensViews()
        let overlapping = rendered(base, [left, upper], lenses: stacked)
        suite.expect(pixel(overlapping, 23, 20) == black && pixel(overlapping, 24, 20) == white
                     && pixel(apart, 23, 20) == white && stacked.composedCount == 2,
                     "a lens over a lens enlarges the lower lens's view, composed once each")
        // Columns at 40 and 47 under one lens, and at 64 beside it.
        let wide = image(width: 120, height: 60) { x, _ in [40, 47, 64].contains(x) ? black : white }
        let under = lens(CGRect(x: 20, y: 10, width: 40, height: 40))
        let half = lens(CGRect(x: 40, y: 10, width: 40, height: 40))
        let partly = rendered(wide, [under, half], lenses: ScreenshotRenderer.LensViews())
        suite.expect(pixel(partly, 49, 30) == black && pixel(partly, 68, 30) == black
                     && pixel(partly, 46, 30) == white && pixel(partly, 71, 30) == white,
                     "a lens that half covers another enlarges both the lower lens and the capture beside it")

        let secret = image(width: 80, height: 40) { x, y in
            (16..<24).contains(x) && (16..<24).contains(y) ? RGBA(250, 30, 30) : white
        }
        let redaction = ScreenshotSupport.Annotation(tool: .redact, rect: CGRect(x: 14, y: 14, width: 12, height: 12),
                                                     color: .blue)
        let covered = rendered(secret, [redaction, left, upper, right], lenses: ScreenshotRenderer.LensViews())
        let inside = [pixel(covered, 20, 20), pixel(covered, 23, 17), pixel(covered, 17, 23)]
        suite.expect(inside.allSatisfy { $0.blue > 200 && $0.red < 60 },
                     "stacked lenses over a redaction show the cover, never what it hides")

        // Twenty lenses each compose once, whether they overlap or not.
        let pile = (0..<20).map { _ in lens(CGRect(x: 10, y: 10, width: 20, height: 20)) }
        let piled = ScreenshotRenderer.LensViews()
        let deep = rendered(base, pile, lenses: piled)
        suite.expect(piled.composedCount == 20 && pixel(deep, 26, 20) == black && pixel(deep, 15, 20) == white,
                     "twenty stacked lenses compose twenty views and still enlarge through every one")
        let row = (0..<20).map { lens(CGRect(x: CGFloat($0 * 4), y: 0, width: 4, height: 4)) }
        let spread = ScreenshotRenderer.LensViews()
        _ = rendered(base, row, lenses: spread)
        suite.expect(spread.composedCount == 20, "twenty lenses apart compose twenty views")
    }

    static func rendering(_ suite: TestSuite) {
        // One black column at x = 20 on white.
        let base = image(width: 40, height: 40) { x, _ in x == 20 ? black : white }
        var lens = ScreenshotSupport.Annotation(tool: .magnifier, rect: CGRect(x: 10, y: 10, width: 20, height: 20),
                                                color: .red, stroke: .small)
        lens.magnification = 2
        let magnified = rendered(base, [lens])
        suite.expect(pixel(base, 21, 20) == white && pixel(magnified, 21, 20) == black
                     && pixel(magnified, 2, 2) == white,
                     "a magnifier shows what is under its centre twice as large, and only inside itself")
        let redaction = ScreenshotSupport.Annotation(tool: .redact, rect: CGRect(x: 16, y: 16, width: 8, height: 8),
                                                     color: .blue)
        let hidden = rendered(base, [redaction, lens])
        let inside = pixel(hidden, 21, 20)
        suite.expect(inside.blue > 200 && inside.red < 60,
                     "a magnifier over a covered area enlarges the cover, never what it hides")
        let above = rendered(base, [lens, redaction])
        suite.expect(pixel(above, 21, 20).blue > 200,
                     "a mark above the magnifier still draws over it")
        magnifiers(suite)

        let ruler = ScreenshotSupport.Annotation(tool: .ruler, points: [CGPoint(x: 2, y: 30), CGPoint(x: 38, y: 30)],
                                                 color: .red, stroke: .large)
        let measured = rendered(image(width: 40, height: 40) { _, _ in white }, [ruler])
        let line = pixel(measured, 10, 30)
        suite.expect(line.red > 200 && line.green < 120, "a ruler draws its line in its color")
        let tag = (0..<40).contains { y in
            (0..<40).contains { x in
                let value = pixel(measured, x, y)
                return y < 26 && value.red > 200 && value.green < 120
            }
        }
        suite.expect(tag, "a flat ruler puts its length on a tag above the line")

        let guide = ScreenshotSupport.Annotation(tool: .guide, points: [CGPoint(x: 5.5, y: 0), CGPoint(x: 5.5, y: 40)],
                                                 color: .blue)
        let guided = rendered(image(width: 40, height: 40) { _, _ in white }, [guide])
        suite.expect(pixel(guided, 5, 1).blue > 200 && pixel(guided, 20, 20) == white,
                     "a guide draws a thin line across the capture and nothing else")
    }

    // MARK: - Resize

    static func resizing(_ suite: TestSuite) {
        let original = CGSize(width: 1000, height: 500)
        suite.expect(Output.resizedSize(original: original, width: 400) == CGSize(width: 400, height: 200)
                     && Output.resizedSize(original: original, height: 100) == CGSize(width: 200, height: 100)
                     && Output.resizedSize(original: original, percent: 150) == CGSize(width: 1500, height: 750),
                     "resizing keeps the proportions from a width, a height or a percentage")
        suite.expect(Output.resizedSize(original: original, width: 1000) == nil
                     && Output.resizedSize(original: original, width: 10) == nil
                     && Output.resizedSize(original: original, percent: 2000) == nil
                     && Output.resizedSize(original: original) == nil
                     && Output.resizedSize(original: original, width: -4) == nil,
                     "no change, a side outside the limits or nothing typed resizes nothing")
        suite.expect(Output.proportionalSide(400, of: 1000, other: 500) == 200
                     && Output.proportionalSide(3, of: 1000, other: 500) == 2,
                     "the other field follows in proportion")

        // A tall capture, where a rounded width no longer gives back the
        // height that was typed.
        var portrait = Output.ResizeFields(original: CGSize(width: 100, height: 1000))
        suite.expect(portrait.width == "100" && portrait.height == "1000" && portrait.target == nil,
                     "the fields open on the capture's size, which resizes nothing")
        portrait.typeHeight("145")
        suite.expect(portrait.width == "15" && portrait.target == CGSize(width: 15, height: 145),
                     "a typed height applies as typed, with the width its field shows")
        portrait.typeHeight("")
        suite.expect(portrait.width == "15" && portrait.target == nil,
                     "clearing the height leaves nothing to apply, whatever the width still shows")
        portrait.typeWidth("30")
        suite.expect(portrait.height == "300" && portrait.target == CGSize(width: 30, height: 300),
                     "a typed width decides again once it is the field typed last")
        portrait.typeWidth("3x")
        suite.expect(portrait.width == "3" && portrait.target == nil,
                     "only digits stay, and a side below the limit resizes nothing")
        portrait.typeWidth("")
        suite.expect(portrait.target == nil, "clearing the width leaves nothing to apply")
        // 7.5 rounds up to 8, and 8 wide would mean 1,600 high.
        var odd = Output.ResizeFields(original: CGSize(width: 5, height: 1000))
        odd.choosePercent(150)
        suite.expect(odd.width == "8" && odd.height == "1500" && odd.target == CGSize(width: 8, height: 1500),
                     "a percentage applies the sizes it fills in")
        var wide = Output.ResizeFields(original: CGSize(width: 1000, height: 100))
        wide.typeWidth("145")
        suite.expect(wide.height == "15" && wide.target == CGSize(width: 145, height: 15),
                     "a typed width on a wide capture applies as typed too")
        let base = image(width: 40, height: 20) { x, _ in x < 20 ? black : white }
        let smaller = ScreenshotRenderer.resized(base, to: CGSize(width: 20, height: 10))
        suite.expect(smaller?.width == 20 && smaller?.height == 10
                     && smaller.map { pixel($0, 2, 5).red < 40 && pixel($0, 17, 5).red > 215 } == true,
                     "resampling keeps what is where")
    }

    // MARK: - Zoom

    static func zooming(_ suite: TestSuite) {
        suite.expectClose(Double(Output.zoomToFit(CGRect(x: 0, y: 0, width: 100, height: 50),
                                                  viewport: CGSize(width: 440, height: 440), margin: 20,
                                                  range: 0.05...3) ?? 0), 3, "a small area fits up to the zoom limit")
        suite.expectClose(Double(Output.zoomToFit(CGRect(x: 0, y: 0, width: 800, height: 200),
                                                  viewport: CGSize(width: 440, height: 440), margin: 20,
                                                  range: 0.05...3) ?? 0), 0.5, "a wide area fits its width")
        suite.expect(Output.zoomToFit(.zero, viewport: CGSize(width: 10, height: 10), margin: 0, range: 0.1...2) == nil,
                     "an empty area has no zoom")
        suite.expect(Output.scrollOrigin(centering: CGRect(x: 500, y: 500, width: 100, height: 100),
                                         viewport: CGSize(width: 200, height: 200),
                                         content: CGSize(width: 1000, height: 1000)) == CGPoint(x: 450, y: 450)
                     && Output.scrollOrigin(centering: CGRect(x: 0, y: 980, width: 10, height: 10),
                                            viewport: CGSize(width: 200, height: 200),
                                            content: CGSize(width: 1000, height: 1000)) == CGPoint(x: 0, y: 800),
                     "the area lands in the middle, within the scrollable range")
        suite.expect(ScreenshotSupport.Tool.isReservedEditorKey(GlobalShortcut(keyCode: Int64(kVK_ANSI_2),
                                                                                modifiers: .command)),
                     "Command-2 belongs to zoom to selection")
        panning(suite)
        centering(suite)
    }

    static func panning(_ suite: TestSuite) {
        var pan = Output.CanvasPan()
        suite.expect(!pan.press(.right, onCanvas: false, spaceHeld: false) && !pan.pans(.right),
                     "a right drag that starts on a field, the inspector or the toolbar stays theirs")
        suite.expect(pan.press(.right, onCanvas: true, spaceHeld: false) && pan.pans(.right) && !pan.pans(.left),
                     "a right drag that starts on the canvas pans")
        suite.expect(!pan.press(.left, onCanvas: true, spaceHeld: true) && pan.pans(.right),
                     "a left press during a right pan leaves that pan alone")
        pan.release(.left)
        suite.expect(pan.pans(.right), "the pan follows its own button, wherever the pointer goes")
        pan.release(.right)
        suite.expect(!pan.pans(.right), "the pan ends when its button goes up")
        suite.expect(!pan.press(.left, onCanvas: true, spaceHeld: false)
                     && pan.press(.left, onCanvas: true, spaceHeld: true) && pan.pans(.left),
                     "a left drag pans only with Space held")
        suite.expect(!pan.press(.left, onCanvas: false, spaceHeld: true) && !pan.pans(.left),
                     "a new press off the canvas pans nothing, Space or not")

        let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        scroll.hasVerticalScroller = true
        let document = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        scroll.documentView = document
        let overlay = NSView(frame: CGRect(x: 10, y: 10, width: 40, height: 40))
        let field = NSTextField(frame: CGRect(x: 60, y: 60, width: 40, height: 20))
        document.addSubview(overlay)
        document.addSubview(field)
        let toolbar = NSView(frame: CGRect(x: 0, y: 0, width: 100, height: 30))
        typealias Inspector = ScreenshotEditorInspector
        suite.expect(Inspector.isCanvas(document, in: scroll) && Inspector.isCanvas(overlay, in: scroll),
                     "a press on the canvas or a view drawn over it starts on the canvas")
        suite.expect(!Inspector.isCanvas(field, in: scroll) && !Inspector.isCanvas(scroll.verticalScroller, in: scroll)
                     && !Inspector.isCanvas(toolbar, in: scroll) && !Inspector.isCanvas(nil, in: scroll)
                     && !Inspector.isCanvas(overlay, in: nil),
                     "a press on a field, a scroller or the toolbar does not")
    }

    static func centering(_ suite: TestSuite) {
        let inspector = ScreenshotEditorInspector()
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let document = NSView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        scroll.documentView = document
        inspector.scrollView = scroll
        let clip = scroll.contentView
        // Where the visible area starts, from the top left, as the editor's flipped canvas has it.
        func topLeftOrigin() -> CGPoint {
            CGPoint(x: clip.bounds.minX, y: document.frame.height - clip.bounds.height - clip.bounds.minY)
        }

        inspector.center(on: CGRect(x: 280, y: 280, width: 20, height: 20), zoom: 2,
                         once: CGSize(width: 400, height: 400))
        suite.expect(inspector.hasPendingCenter && topLeftOrigin() == .zero,
                     "centering waits while the canvas still has its old size")
        document.setFrameSize(CGSize(width: 400, height: 400))
        wait { !inspector.hasPendingCenter }
        suite.expect(!inspector.hasPendingCenter && topLeftOrigin() == CGPoint(x: 240, y: 240),
                     "once laid out at the new zoom the area lands in the middle")

        inspector.center(on: CGRect(x: 0, y: 0, width: 10, height: 10), zoom: 3,
                         once: CGSize(width: 600, height: 600))
        inspector.center(on: CGRect(x: 500, y: 100, width: 20, height: 20), zoom: 4,
                         once: CGSize(width: 800, height: 800))
        document.setFrameSize(CGSize(width: 600, height: 600))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        suite.expect(inspector.hasPendingCenter && topLeftOrigin().x != 0,
                     "a newer zoom replaces the one waiting, whose layout then centers nothing")
        document.setFrameSize(CGSize(width: 800, height: 800))
        wait { !inspector.hasPendingCenter }
        suite.expect(topLeftOrigin() == CGPoint(x: 460, y: 60), "the newer zoom centers on its own layout")

        inspector.center(on: CGRect(x: 0, y: 0, width: 10, height: 10), zoom: 5,
                         once: CGSize(width: 1000, height: 1000))
        inspector.dropPendingCenter(unlessZoom: 5)
        suite.expect(inspector.hasPendingCenter, "the zoom a centering asked for keeps it waiting")
        inspector.dropPendingCenter(unlessZoom: 1.5)
        document.setFrameSize(CGSize(width: 1000, height: 1000))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        suite.expect(!inspector.hasPendingCenter && topLeftOrigin() != .zero,
                     "another zoom or a resize drops a centering still waiting")
        inspector.scrollView = nil
    }

    // MARK: - Comparison

    static func comparison(_ suite: TestSuite) {
        let overlay = image(width: 10, height: 10) { _, _ in black }
        var pasted = ScreenshotSupport.Annotation(tool: .image, rect: CGRect(x: 0, y: 0, width: 10, height: 10),
                                                  imageAsset: ScreenshotSupport.ImageAsset(image: overlay))
        suite.expect(pasted.opacity == 1, "a pasted image starts opaque")
        pasted.opacity = 0.5
        let blended = pixel(rendered(image(width: 10, height: 10) { _, _ in white }, [pasted]), 5, 5)
        suite.expect((110...145).contains(Int(blended.red)),
                     "a half see-through pasted image shows the capture through it")

        let arrow = ScreenshotSupport.Annotation(tool: .arrow, points: [.zero, CGPoint(x: 9, y: 9)])
        suite.expect(Output.comparisonFrames([arrow]) == nil, "there is nothing to compare without a pasted image")
        pasted.opacity = 0.4
        let frames = Output.comparisonFrames([arrow, pasted])
        suite.expect(frames?.before == [arrow] && frames?.after.count == 2
                     && frames?.after.last?.opacity == 1 && frames?.after.first == arrow,
                     "before leaves the pasted image out and after shows it at full strength")

        let first = image(width: 6, height: 4) { _, _ in white }
        let second = image(width: 6, height: 4) { _, _ in black }
        guard let data = Output.gifData(frames: [first, second]),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            suite.expect(false, "the comparison encodes as a GIF")
            return
        }
        let container = CGImageSourceCopyProperties(source, nil) as? [CFString: Any]
        let loop = (container?[kCGImagePropertyGIFDictionary] as? [CFString: Any])?[kCGImagePropertyGIFLoopCount]
        let frame = CGImageSourceCopyPropertiesAtIndex(source, 1, nil) as? [CFString: Any]
        let delay = (frame?[kCGImagePropertyGIFDictionary] as? [CFString: Any])?[kCGImagePropertyGIFDelayTime]
        suite.expect(CGImageSourceGetCount(source) == 2 && (loop as? NSNumber)?.intValue == 0
                     && abs(((delay as? NSNumber)?.doubleValue ?? 0) - Output.comparisonFrameDelay) < 0.01,
                     "the comparison GIF has both frames, loops and holds each one")
        suite.expect(Output.gifData(frames: []) == nil, "no frames make no GIF")
        suite.expect(Output.printsLandscape(CGSize(width: 300, height: 200))
                     && !Output.printsLandscape(CGSize(width: 200, height: 300))
                     && !Output.printsLandscape(CGSize(width: 200, height: 200)),
                     "a wide capture prints across a landscape page")
    }

    // MARK: - Preferences and strings

    static func preferencesAndStrings(_ suite: TestSuite) {
        suite.expect(Defaults.registeredDefaults[DefaultsKey.screenshotMeasureUnit] as? String == ""
                     && SettingsBackupSupport.exportKeys().contains(DefaultsKey.screenshotMeasureUnit),
                     "the ruler starts in points and its unit travels in backups")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.screenshotLastMagnification] as? Int == 2
                     && SettingsBackupSupport.exportKeys().contains(DefaultsKey.screenshotLastMagnification),
                     "the magnifier starts at 2× and its choice travels in backups")
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.screenshotInspector(language)
            let values = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            suite.expect(!values.isEmpty && values.allSatisfy { !$0.isEmpty },
                         "every inspector string is translated (\(language.rawValue))")
            suite.expect(values.allSatisfy { !$0.contains("\u{2014}") && !$0.contains("\u{2013}") && !$0.contains("'") },
                         "inspector strings use no long dashes or straight apostrophes (\(language.rawValue))")
            suite.expect(strings.measureHint.contains("⌥S") && strings.measureHint.contains("⌥D")
                         && strings.pointerColorHint.contains("⇧Tab") && strings.printButton.hasSuffix("…"),
                         "the hints name their keys and Print ends with an ellipsis (\(language.rawValue))")
        }
    }
}
