// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import SwiftUI
import Vision

/// Everything the annotation editor can do to one capture: the mutable
/// document (image, annotations, undo history) and the export paths. The
/// SwiftUI editor view observes this model; geometry is in image pixels.
final class ScreenshotEditorModel: ObservableObject, BackdropEditing {
    @Published private(set) var baseImage: CGImage {
        didSet { inspector.setImage(baseImage, scale: scale) }
    }
    @Published var annotations: [ScreenshotSupport.Annotation] = []
    /// Pointer, live measurement and selection readings. Its own object, so a
    /// moving pointer redraws the readouts and never the whole canvas.
    let inspector = ScreenshotEditorInspector()
    /// A request for the view to fit an area of the capture, in image pixels.
    @Published private(set) var zoomRequest: ZoomRequest?

    struct ZoomRequest: Equatable {
        let id = UUID()
        let rect: CGRect
    }
    /// How dark a spotlight turns everything outside its regions,
    /// remembered between captures like the blur strength.
    @Published var spotlightDimStrength: CGFloat {
        didSet {
            UserDefaults.standard.set(Double(spotlightDimStrength),
                                      forKey: DefaultsKey.screenshotSpotlightDim)
            refreshDirtyState()
        }
    }
    @Published var expansionFill = ScreenshotCanvasSupport.Fill.white
    @Published private(set) var expansionDraft: CGRect?
    @Published private(set) var expansionRejected = false
    private var expansionHandle: ScreenshotSupport.Handle?
    private var expansionStartPoint: CGPoint?

    @Published var selectedID: UUID?
    @Published var editingTextID: UUID? {
        didSet {
            guard editingTextID != oldValue else { return }
            editingText = editingTextID.flatMap { id in
                annotations.first { $0.id == id }?.text
            } ?? ""
        }
    }
    @Published var editingText = ""
    @Published var tool: ScreenshotSupport.Tool {
        didSet {
            UserDefaults.standard.set(tool.rawValue, forKey: DefaultsKey.screenshotLastTool)
            if oldValue == .expandCanvas, tool != .expandCanvas { cancelCanvasExpansion() }
            if tool != .select { clearTextSelection() }
            if tool != oldValue, tool != .select {
                selectedID = nil
                editingTextID = nil
            }
            // Picking a tool means drawing with it, not measuring.
            if tool != oldValue { inspector.liveMode = nil }
            if tool == .crop, oldValue != .crop {
                selectedID = nil
                cropDraft = CGRect(origin: .zero, size: imageSize)
            } else if oldValue == .crop {
                cropDraft = nil
                cropLoupePoint = nil
            }
        }
    }
    /// Words recognized in the capture and selectable with the select tool.
    @Published private(set) var textWords: [ScreenshotSupport.RecognizedWord] = []
    /// The recognized words joined into the runs text only blur areas cover,
    /// or nil until recognition has read all of the current capture.
    @Published private(set) var textRuns: [CGRect]?
    /// Runs a crop carried over to the capture it made. Recognition misses a
    /// line the crop cut through, so the cropped capture's runs keep these
    /// once it is read, and after an undo or redo back to it.
    private var carriedRuns: [ObjectIdentifier: [CGRect]] = [:]
    @Published private(set) var selectedWordIndexes: [Int] = []
    private var textSelectionAnchor: CGPoint?
    /// A QR code found in the capture, offered as a copy or open action.
    @Published private(set) var qrReading: BarcodeDetector.Reading?
    @Published var color: ScreenshotSupport.ColorID {
        didSet {
            UserDefaults.standard.set(color.rawValue, forKey: DefaultsKey.screenshotLastColor)
            applyStyleToSelection()
        }
    }
    @Published var stroke: ScreenshotSupport.StrokeID {
        didSet {
            UserDefaults.standard.set(stroke.rawValue, forKey: DefaultsKey.screenshotLastStroke)
            applyStyleToSelection()
        }
    }
    @Published var textSize: Int {
        didSet {
            UserDefaults.standard.set(textSize, forKey: DefaultsKey.screenshotLastTextSize)
            applyStyleToSelection()
        }
    }
    @Published var blurLevel: Int {
        didSet {
            UserDefaults.standard.set(blurLevel, forKey: DefaultsKey.screenshotLastBlurLevel)
            applyBlurToSelection()
        }
    }
    @Published var blurStyle: ScreenshotSupport.BlurStyleID {
        didSet {
            UserDefaults.standard.set(blurStyle.rawValue, forKey: DefaultsKey.screenshotLastBlurStyle)
            applyBlurToSelection()
        }
    }
    @Published var blurTextOnly: Bool {
        didSet {
            UserDefaults.standard.set(blurTextOnly, forKey: DefaultsKey.screenshotLastBlurTextOnly)
            applyBlurToSelection()
        }
    }
    @Published var arrowStyle: ScreenshotSupport.ArrowStyleID {
        didSet {
            UserDefaults.standard.set(arrowStyle.rawValue,
                                      forKey: DefaultsKey.screenshotLastArrowStyle)
            applyStyleToSelection()
        }
    }
    @Published var sticker: ScreenshotSupport.StickerID {
        didSet {
            UserDefaults.standard.set(sticker.rawValue,
                                      forKey: DefaultsKey.screenshotLastSticker)
            applyStickerToSelection()
        }
    }
    /// How many times a new magnifier enlarges, remembered between captures.
    @Published var magnification: Int {
        didSet {
            UserDefaults.standard.set(magnification, forKey: DefaultsKey.screenshotLastMagnification)
            applyMagnificationToSelection()
        }
    }
    @Published var annotationShadowsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(annotationShadowsEnabled,
                                      forKey: DefaultsKey.screenshotAnnotationShadows)
            refreshDirtyState()
        }
    }
    /// The full backdrop configuration (kind, colors or image, margin and
    /// corner sliders), persisted as JSON and applied live on the canvas.
    @Published var backdropStyle: ScreenshotSupport.BackdropStyle {
        didSet {
            UserDefaults.standard.set(backdropStyle.encoded(),
                                      forKey: DefaultsKey.screenshotBackdropStyle)
            reloadBackdropImageIfNeeded()
            refreshDirtyState()
        }
    }
    /// Custom backdrops the user chose to keep.
    @Published private(set) var backdropPresets: [ScreenshotSupport.BackdropStyle] {
        didSet {
            UserDefaults.standard.set(
                ScreenshotSupport.encodedBackdropPresets(backdropPresets),
                forKey: DefaultsKey.screenshotBackdropPresets)
        }
    }
    /// Loaded image for an image-kind backdrop; nil when missing on disk,
    /// which quietly renders as no backdrop.
    @Published private(set) var backdropImage: CGImage?
    /// A mark of your own over the capture, persisted as JSON like the
    /// backdrop and applied live on the canvas.
    @Published var watermarkStyle: ScreenshotSupport.WatermarkStyle {
        didSet {
            UserDefaults.standard.set(watermarkStyle.encoded(),
                                      forKey: DefaultsKey.screenshotWatermarkStyle)
            reloadWatermarkImageIfNeeded()
            refreshDirtyState()
        }
    }
    /// Loaded picture for an image-kind watermark; nil when missing on disk,
    /// which quietly draws nothing.
    @Published private(set) var watermarkImage: CGImage?
    /// Watermarks the user chose to keep.
    @Published private(set) var watermarkPresets: [ScreenshotSupport.WatermarkStyle] {
        didSet {
            UserDefaults.standard.set(
                ScreenshotSupport.encodedWatermarkPresets(watermarkPresets),
                forKey: DefaultsKey.screenshotWatermarkPresets)
        }
    }
    @Published var cropDraft: CGRect? {
        didSet {
            if cropDraft != oldValue { inspector.readSelection(cropDraft) }
        }
    }
    /// Exact image pixel under a crop resize grip. Nil while moving the
    /// whole crop so the loupe appears only when it adds precision.
    @Published private(set) var cropLoupePoint: CGPoint?
    /// Continuous zoom (view points per image pixel); nil fits the window.
    @Published var zoomOverride: CGFloat?
    /// What the view actually laid out last, so pinch and scroll zoom start
    /// from the visible scale even in fit mode. Plain var on purpose: the
    /// view writes it during layout.
    var currentDisplayZoom: CGFloat = 0.5
    // The toolbar commits the active caption before stepping through history.
    var canUndo: Bool {
        !undoStack.isEmpty || hasPendingTextChanges
    }

    var canRedo: Bool {
        !redoStack.isEmpty && !hasPendingTextChanges
    }
    /// True while there is work that never left the app: closing then asks.
    @Published private(set) var isDirty = false

    let scale: CGFloat
    /// Sampled mosaics of the base image, one per blur level in use.
    private(set) var pixelated: [Int: CGImage] = [:]
    /// Small soft blurs of the base image, one per blur level in use.
    private(set) var softBlurred: [Int: CGImage] = [:]
    private let eraseCache = ScreenshotRenderer.EraseCache()
    private let imageLayerCache = ScreenshotRenderer.ImageLayerCache()

    /// What blur areas paint from, shared by the canvas and the exporter.
    var blurSources: ScreenshotRenderer.BlurSources {
        ScreenshotRenderer.BlurSources(mosaics: pixelated,
                                       softBlurs: softBlurred,
                                       image: baseImage,
                                       eraseCache: eraseCache,
                                       textRuns: textRuns,
                                       imageLayerCache: imageLayerCache)
    }

    private var undoStack: [(image: CGImage, annotations: [ScreenshotSupport.Annotation])] = []
    private var redoStack: [(image: CGImage, annotations: [ScreenshotSupport.Annotation])] = []
    private static let undoLimit = 60
    /// Undo also stops by memory, so a few full captures on a 5K or 6K
    /// display cannot pile up into gigabytes of history.
    private static let undoByteBudget = 256 << 20
    /// A mark costs far less than a frame, but a long session adds up and
    /// should not be free. An estimate, not a measurement.
    private static let undoAnnotationBytes = 512
    private weak var cleanImage: CGImage?
    private var cleanAnnotations: [ScreenshotSupport.SavedAnnotation] = []
    private var cleanBackdropStyle = ScreenshotSupport.BackdropStyle()
    private var cleanWatermarkStyle = ScreenshotSupport.WatermarkStyle()
    private var cleanAnnotationShadowsEnabled = false
    private var cleanSpotlightDimStrength: CGFloat = 0.5

    // Gesture state, in image pixels.
    private var dragStart: CGPoint = .zero
    /// The shape a drag is drawing, until it lands.
    @Published private(set) var draftID: UUID?
    private var moveOrigin: CGRect = .zero
    private var movePoints: [CGPoint] = []
    private var activeHandle: ScreenshotSupport.Handle?
    private var cropResizeOrigin: CGRect?
    private var cropMoveOrigin: CGRect?
    private var cropSelectionOrigin: CGRect?
    private var dragRegistered = false
    private var editingSelectedAnnotation = false
    private var newTextID: UUID?
    /// System uptime of the last press, drag or release in the editor window.
    /// Nothing on screen reads it, so it is not published.
    private(set) var lastPointerActivityUptime: TimeInterval = -.infinity

    func notePointerActivity() {
        lastPointerActivityUptime = ProcessInfo.processInfo.systemUptime
    }

    var imageSize: CGSize {
        CGSize(width: baseImage.width, height: baseImage.height)
    }

    /// Natural on-screen size in points (pixels over capture scale).
    var pointSize: CGSize {
        CGSize(width: CGFloat(baseImage.width) / scale, height: CGFloat(baseImage.height) / scale)
    }

    init(image: CGImage, scale: CGFloat) {
        baseImage = image
        self.scale = scale
        let defaults = UserDefaults.standard
        tool = ScreenshotSupport.Tool.startingTool(
            remembered: defaults.string(forKey: DefaultsKey.screenshotLastTool))
        color = ScreenshotSupport.ColorID.sanitized(
            defaults.string(forKey: DefaultsKey.screenshotLastColor))
        stroke = ScreenshotSupport.StrokeID.sanitized(
            defaults.string(forKey: DefaultsKey.screenshotLastStroke))
        textSize = ScreenshotSupport.sanitizedTextSize(
            defaults.integer(forKey: DefaultsKey.screenshotLastTextSize))
        blurLevel = ScreenshotSupport.BlurStrength.startingLevel(
            remembered: defaults.integer(forKey: DefaultsKey.screenshotLastBlurLevel))
        blurStyle = ScreenshotSupport.BlurStyleID.sanitized(
            defaults.string(forKey: DefaultsKey.screenshotLastBlurStyle))
        blurTextOnly = defaults.bool(forKey: DefaultsKey.screenshotLastBlurTextOnly)
        spotlightDimStrength = ScreenshotSupport.sanitizedSpotlightDim(
            CGFloat(defaults.double(forKey: DefaultsKey.screenshotSpotlightDim)))
        arrowStyle = ScreenshotSupport.ArrowStyleID.sanitized(
            defaults.string(forKey: DefaultsKey.screenshotLastArrowStyle))
        sticker = ScreenshotSupport.StickerID.sanitized(
            defaults.string(forKey: DefaultsKey.screenshotLastSticker))
        magnification = ScreenshotSupport.sanitizedMagnification(
            defaults.integer(forKey: DefaultsKey.screenshotLastMagnification))
        annotationShadowsEnabled = defaults.bool(
            forKey: DefaultsKey.screenshotAnnotationShadows)
        let rawStyle = defaults.string(forKey: DefaultsKey.screenshotBackdropStyle) ?? ""
        backdropStyle = ScreenshotSupport.BackdropStyle.decoded(rawStyle)
        backdropPresets = ScreenshotSupport.decodedBackdropPresets(
            defaults.string(forKey: DefaultsKey.screenshotBackdropPresets))
        watermarkStyle = ScreenshotSupport.WatermarkStyle.decoded(
            defaults.string(forKey: DefaultsKey.screenshotWatermarkStyle))
        watermarkPresets = ScreenshotSupport.decodedWatermarkPresets(
            defaults.string(forKey: DefaultsKey.screenshotWatermarkPresets))
        pixelated = [:]
        inspector.setImage(image, scale: scale)
        reloadBackdropImageIfNeeded()
        reloadWatermarkImageIfNeeded()
        recordCleanState()
    }

    /// Backdrop margin in image pixels for the current settings; zero while
    /// the backdrop is off. The live canvas and the exporter share this.
    var backdropPaddingPixels: CGFloat {
        showsBackdrop
            ? ScreenshotSupport.backdropPadding(for: imageSize,
                                                factor: CGFloat(backdropStyle.padding))
            : 0
    }

    /// Corner rounding of the capture card in image pixels.
    var cardCornerPixels: CGFloat {
        ScreenshotSupport.cardCornerRadius(for: imageSize,
                                           factor: CGFloat(backdropStyle.cornerRadius))
    }

    /// The card's outline, which its shadow follows: a window's own rounded
    /// corners when they are rounder than the user's, as the exporter draws.
    var cardOutlineCornerPixels: CGFloat {
        max(cardCornerPixels, baseImageCornerPixels)
    }

    /// Read once per picture: a crop or a canvas change makes a new one.
    private var measuredBaseImageCorner: (image: CGImage, radius: CGFloat)?

    private var baseImageCornerPixels: CGFloat {
        if let measured = measuredBaseImageCorner, measured.image === baseImage { return measured.radius }
        let radius = ScreenshotSupport.transparentCornerRadius(of: baseImage)
        measuredBaseImageCorner = (baseImage, radius)
        return radius
    }

    /// True when something actually paints behind the capture (an image
    /// backdrop whose file vanished counts as nothing).
    var showsBackdrop: Bool {
        if case .none = backdropFill { return false }
        return true
    }

    /// The style resolved into what the renderer paints, shared by the live
    /// canvas and the exporter.
    var backdropFill: ScreenshotRenderer.BackdropFill {
        let style = backdropStyle.sanitized()
        switch style.kind {
        case .none:
            return .none
        case .preset:
            guard let id = style.presetID,
                  let preset = ScreenshotSupport.BackdropID(rawValue: id)
            else { return .none }
            return .colors(preset.stops)
        case .solid, .gradient:
            let colors = (style.colors ?? []).map {
                (red: $0[0], green: $0[1], blue: $0[2])
            }
            return colors.isEmpty ? .none : .colors(colors)
        case .image:
            guard let backdropImage else { return .none }
            return .image(backdropImage)
        }
    }

    private func reloadBackdropImageIfNeeded() {
        guard backdropStyle.kind == .image, let path = backdropStyle.imagePath else {
            backdropImage = nil
            return
        }
        if backdropImage != nil, loadedBackdropPath == path { return }
        loadedBackdropPath = path
        backdropImage = Self.loadImageFile(path)
    }

    private var loadedBackdropPath: String?

    /// True when a mark actually draws: text with something typed, or a
    /// picture that loaded.
    var showsWatermark: Bool {
        switch watermarkStyle.sanitized().kind {
        case .none: return false
        case .text: return true
        case .image: return watermarkImage != nil
        }
    }

    private func reloadWatermarkImageIfNeeded() {
        guard watermarkStyle.kind == .image, let path = watermarkStyle.imagePath else {
            watermarkImage = nil
            return
        }
        if watermarkImage != nil, loadedWatermarkPath == path { return }
        loadedWatermarkPath = path
        watermarkImage = Self.loadImageFile(path)
    }

    private var loadedWatermarkPath: String?

    /// Loads and caps a backdrop or watermark picture; wallpapers can be 6K
    /// and neither needs more than the export canvas.
    private static func loadImageFile(_ path: String) -> CGImage? {
        let url = URL(fileURLWithPath: path)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // MARK: - Backdrop presets

    /// Keeps the current custom backdrop (colors or image) in the presets
    /// row; duplicates are ignored.
    func saveCurrentBackdropAsPreset() {
        let style = backdropStyle.sanitized()
        guard style.kind != .none, style.kind != .preset else { return }
        var snapshot = style
        // A preset is the look, not this capture's sliders.
        snapshot.padding = 0.5
        snapshot.cornerRadius = 0.1
        snapshot.blur = 0
        guard !backdropPresets.contains(where: {
            var candidate = $0
            candidate.padding = 0.5
            candidate.cornerRadius = 0.1
            candidate.blur = 0
            return candidate == snapshot
        }) else { return }
        backdropPresets = Array((backdropPresets + [snapshot])
            .suffix(ScreenshotSupport.backdropPresetLimit))
    }

    func removeBackdropPreset(at index: Int) {
        guard backdropPresets.indices.contains(index) else { return }
        backdropPresets.remove(at: index)
    }

    // MARK: - Watermark presets

    /// Keeps the current mark, placement and all, in the presets row;
    /// duplicates are ignored.
    func saveCurrentWatermarkAsPreset() {
        let style = watermarkStyle.sanitized()
        guard style.kind != .none, !watermarkPresets.contains(style) else { return }
        watermarkPresets = Array((watermarkPresets + [style])
            .suffix(ScreenshotSupport.backdropPresetLimit))
    }

    func removeWatermarkPreset(at index: Int) {
        guard watermarkPresets.indices.contains(index) else { return }
        watermarkPresets.remove(at: index)
    }

    // MARK: - Selectable text on the canvas

    var selectedText: String {
        ScreenshotSupport.joinedWords(textWords, selected: selectedWordIndexes)
    }

    func clearTextSelection() {
        textSelectionAnchor = nil
        if !selectedWordIndexes.isEmpty { selectedWordIndexes = [] }
    }

    func wordIndex(at point: CGPoint) -> Int? {
        textWords.firstIndex { $0.rect.insetBy(dx: -2 * scale, dy: -2 * scale).contains(point) }
    }

    /// Word-level recognition of the base capture, off the main thread; the
    /// boxes land in image pixels with their line index.
    func recognizeText() {
        let image = baseImage
        let width = CGFloat(image.width)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let tiles = ScreenshotSupport.recognitionTiles(width: image.width, height: image.height)
            // One read per band, nil for a band recognition failed on. A band
            // left out or failed keeps text only areas covering all of
            // themselves, because its text is unknown.
            var reads: [[ScreenshotSupport.BandWord]?] = []
            var lineOffset = 0
            for band in tiles {
                guard let current = self, image === current.baseImage else { return }
                let tileY = band.rect.minY
                let currentHeight = band.rect.height
                guard let tile = image.cropping(to: band.rect) else { break }
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.automaticallyDetectsLanguage = true
                let handler = VNImageRequestHandler(cgImage: tile, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    reads.append(nil)
                    continue
                }
                func imageRect(_ box: CGRect) -> CGRect {
                    CGRect(x: box.minX * width,
                           y: tileY + (1 - box.maxY) * currentHeight,
                           width: box.width * width,
                           height: box.height * currentHeight)
                }
                let observations = request.results ?? []
                var read: [ScreenshotSupport.BandWord] = []
                for (line, observation) in observations.enumerated() {
                    let lineBox = imageRect(observation.boundingBox)
                    // A line read without any text is still text to cover.
                    guard let candidate = observation.topCandidates(1).first else {
                        read.append(ScreenshotSupport.BandWord(text: "", rect: nil, lineBox: lineBox,
                                                               line: lineOffset + line))
                        continue
                    }
                    let text = candidate.string
                    var searchStart = text.startIndex
                    for raw in text.split(separator: " ") {
                        let word = String(raw)
                        guard let range = text.range(of: word,
                                                   range: searchStart..<text.endIndex)
                        else { continue }
                        searchStart = range.upperBound
                        let box = try? candidate.boundingBox(for: range)?.boundingBox
                        read.append(ScreenshotSupport.BandWord(
                            text: word,
                            rect: box.map(imageRect),
                            lineBox: lineBox,
                            line: lineOffset + line))
                    }
                }
                reads.append(read)
                lineOffset += observations.count
            }
            let merged = ScreenshotSupport.mergedRecognition(reads, tiles: tiles)
            DispatchQueue.main.async { [weak self] in
                guard let self, image === self.baseImage else { return }
                self.textWords = merged.words
                self.textRuns = merged.runs.map { $0 + (self.carriedRuns[ObjectIdentifier(image)] ?? []) }
            }
        }
    }

    /// Scans the capture for a QR code off the main thread; the result drives
    /// the copy or open action in the toolbar. Re-run whenever the base image
    /// changes (crop, undo) so a cropped out code stops being offered.
    func recognizeQRCodes() {
        let image = baseImage
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let current = self, image === current.baseImage else { return }
            let reading = BarcodeDetector.read(image)
            DispatchQueue.main.async { [weak self] in
                guard let self, image === self.baseImage else { return }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    self.qrReading = reading
                }
            }
        }
    }

    // MARK: - Zoom

    static let zoomRange: ClosedRange<CGFloat> = 0.05...3

    /// Multiplies the current zoom (pinch, ⌃ scroll, ⌘ plus and minus).
    func adjustZoom(by factor: CGFloat) {
        let current = zoomOverride ?? currentDisplayZoom
        zoomOverride = min(max(current * factor, Self.zoomRange.lowerBound),
                           Self.zoomRange.upperBound)
    }

    /// Absolute zoom for pinch gestures anchored at the gesture's start.
    func setZoom(_ zoom: CGFloat) {
        zoomOverride = min(max(zoom, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
    }

    func pasteImage(_ image: CGImage) -> Bool {
        guard ScreenshotCanvasSupport.validSize(CGSize(width: image.width, height: image.height))
        else { return false }
        let annotation = ScreenshotSupport.Annotation(
            tool: .image,
            rect: ScreenshotCanvasSupport.fittedImageRect(image, canvas: imageSize),
            imageAsset: ScreenshotSupport.ImageAsset(image: image))
        registerUndo()
        clearTextSelection()
        tool = .select
        annotations.append(annotation)
        selectedID = annotation.id
        return true
    }

    func commitCanvasExpansion(to rect: CGRect) -> Bool {
        let oldSize = CGSize(width: baseImage.width, height: baseImage.height)
        guard rect != CGRect(origin: .zero, size: oldSize),
              let expanded = ScreenshotCanvasSupport.expandedImage(baseImage, to: rect, fill: expansionFill)
        else { return false }
        registerUndo()
        let oldBounds = CGRect(origin: .zero, size: oldSize)
        annotations = annotations.compactMap { annotation in
            var moved = annotation
            // A spotlight region lights only its part on the image. Past the
            // old edge it would land in the new margin and light it, or start
            // dimming the canvas while lighting nothing of the content.
            if moved.tool == .spotlight {
                let lit = moved.rect.standardized.intersection(oldBounds)
                guard !lit.isEmpty else { return nil }
                moved.rect = lit
            }
            moved.rect = moved.rect.offsetBy(dx: -rect.minX, dy: -rect.minY)
            moved.points = moved.points.map { CGPoint(x: $0.x - rect.minX, y: $0.y - rect.minY) }
            if moved.tool == .counter || moved.tool == .pixelate {
                moved.renderReferenceSize = moved.renderReferenceSize ?? oldSize
            }
            return moved
        }
        let previousRuns = textRuns
        baseImage = expanded
        if let previousRuns {
            carriedRuns[ObjectIdentifier(expanded)] =
                previousRuns.map { $0.offsetBy(dx: -rect.minX, dy: -rect.minY) }
        }
        pixelated = [:]
        softBlurred = [:]
        textRuns = nil
        textWords = []
        clearTextSelection()
        selectedID = nil
        editingTextID = nil
        cropDraft = nil
        pruneCarriedRuns()
        ensureBlurSamplesForAnnotations()
        recognizeText()
        recognizeQRCodes()
        return true
    }

    // MARK: - Undo

    private func registerUndo(excluding draftID: UUID? = nil) {
        let previous = draftID.map { id in annotations.filter { $0.id != id } } ?? annotations
        undoStack.append((baseImage, previous))
        redoStack.removeAll()
        trimHistory(afterUndo: false)
        isDirty = true
    }

    /// Both directions share one budget. Drop the most distant step first,
    /// preserving the immediate reverse operation even for an oversized image.
    private func trimHistory(afterUndo: Bool) {
        var references = [ObjectIdentifier: Int]()
        var bytes = 0
        func count(_ image: CGImage, by delta: Int) {
            let id = ObjectIdentifier(image)
            let previous = references[id, default: 0]
            let next = previous + delta
            references[id] = next
            if previous == 0 { bytes += image.bytesPerRow * image.height }
            if next == 0 { bytes -= image.bytesPerRow * image.height }
        }
        func count(_ state: (image: CGImage, annotations: [ScreenshotSupport.Annotation]), by delta: Int) {
            count(state.image, by: delta)
            bytes += delta * state.annotations.count * Self.undoAnnotationBytes
            for annotation in state.annotations {
                if let image = annotation.imageAsset?.image { count(image, by: delta) }
            }
        }
        for state in undoStack { count(state, by: 1) }
        for state in redoStack { count(state, by: 1) }
        while undoStack.count + redoStack.count > 1,
              undoStack.count + redoStack.count > Self.undoLimit || bytes > Self.undoByteBudget {
            if undoStack.count > redoStack.count || (undoStack.count == redoStack.count && afterUndo) {
                count(undoStack.removeFirst(), by: -1)
            } else {
                count(redoStack.removeFirst(), by: -1)
            }
        }
    }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        redoStack.append((baseImage, annotations))
        trimHistory(afterUndo: true)
        restore(last)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append((baseImage, annotations))
        trimHistory(afterUndo: false)
        restore(next)
    }

    /// Keeps carried runs only for captures the editor can still show.
    private func pruneCarriedRuns() {
        let live = Set([ObjectIdentifier(baseImage)] + (undoStack + redoStack).map { ObjectIdentifier($0.image) })
        carriedRuns = carriedRuns.filter { live.contains($0.key) }
    }

    private func restore(_ state: (image: CGImage, annotations: [ScreenshotSupport.Annotation])) {
        cancelCanvasExpansion()
        if state.image !== baseImage {
            baseImage = state.image
            pixelated = [:]
            softBlurred = [:]
            // The runs belong to the other image. Text only areas cover all
            // of themselves until this one is read.
            textRuns = nil
            clearTextSelection()
            recognizeText()
            recognizeQRCodes()
        }
        annotations = state.annotations
        ensureBlurSamplesForAnnotations()
        selectedID = nil
        editingTextID = nil
        newTextID = nil
        cropDraft = nil
        refreshDirtyState()
    }

    func markExported() {
        recordCleanState()
    }

    private func recordCleanState() {
        cleanImage = baseImage
        cleanAnnotations = annotations.map(ScreenshotSupport.SavedAnnotation.init)
        cleanBackdropStyle = backdropStyle.sanitized()
        cleanWatermarkStyle = watermarkStyle.sanitized()
        cleanAnnotationShadowsEnabled = annotationShadowsEnabled
        cleanSpotlightDimStrength = spotlightDimStrength
        isDirty = false
    }

    private func refreshDirtyState() {
        isDirty = baseImage !== cleanImage
            || annotations.map(ScreenshotSupport.SavedAnnotation.init) != cleanAnnotations
            || backdropStyle.sanitized() != cleanBackdropStyle
            || watermarkStyle.sanitized() != cleanWatermarkStyle
            || annotationShadowsEnabled != cleanAnnotationShadowsEnabled
            // Without a region the dim changes nothing in the output.
            || (spotlightDimStrength != cleanSpotlightDimStrength
                && annotations.contains { $0.tool == .spotlight })
    }

    // MARK: - Selection styling

    /// Applies color, thickness, text size, or arrow style changes to the
    /// selected annotation.
    private func applyStyleToSelection() {
        guard let selectedID,
              let index = annotations.firstIndex(where: { $0.id == selectedID })
        else { return }
        guard annotations[index].tool != .image else { return }
        let arrowStyleChanged = annotations[index].tool == .arrow
            && annotations[index].arrowStyle != arrowStyle
        let textSizeChanged = annotations[index].tool == .text
            && annotations[index].textSize != textSize
        // Marks without a thickness control keep theirs, so picking one never
        // records an edit nobody made.
        let usesStroke = ScreenshotSupport.selectionStyle(for: annotations[index]).stroke != nil
        let strokeChanged = usesStroke && annotations[index].stroke != stroke
        guard annotations[index].color != color
                || strokeChanged
                || arrowStyleChanged
                || textSizeChanged
        else { return }
        if selectedID != newTextID { registerUndo() }
        annotations[index].color = color
        if usesStroke { annotations[index].stroke = stroke }
        if annotations[index].tool == .arrow {
            if arrowStyleChanged, arrowStyle == .scribbly {
                annotations[index].scribbleSeed = ScreenshotSupport.randomScribbleSeed()
            }
            annotations[index].arrowStyle = arrowStyle
        }
        if annotations[index].tool == .text {
            annotations[index].textSize = textSize
            annotations[index].rect = ScreenshotRenderer.textBounds(
                annotations[index].text,
                at: annotations[index].rect.origin,
                textSize: textSize,
                scale: scale)
        }
    }

    private func applyBlurToSelection() {
        guard let selectedID,
              let index = annotations.firstIndex(where: { $0.id == selectedID }),
              annotations[index].tool == .pixelate
        else { return }
        let mark = annotations[index]
        guard mark.blurLevel != blurLevel
                || mark.blurStyle != blurStyle
                || mark.blurTextOnly != blurTextOnly
        else { return }
        // The sample must exist before the mark points at it, or the redraw
        // would show the area uncovered. Without one the area keeps its look.
        guard ensureBlurSample(blurStyle, level: blurLevel) else {
            self.selectedID = nil
            syncControls(to: mark)
            self.selectedID = selectedID
            return
        }
        registerUndo()
        annotations[index].blurLevel = blurLevel
        annotations[index].blurStyle = blurStyle
        annotations[index].blurTextOnly = blurTextOnly
        ensureBlurSamplesForAnnotations()
    }

    private func applyStickerToSelection() {
        guard let selectedID,
              let index = annotations.firstIndex(where: { $0.id == selectedID }),
              annotations[index].tool == .sticker,
              annotations[index].text != sticker.rawValue
        else { return }
        registerUndo()
        annotations[index].text = sticker.rawValue
    }

    /// Copies only the controls that have meaning for the picked annotation.
    /// Unused values remain available as defaults for the next new mark.
    private func syncControls(to annotation: ScreenshotSupport.Annotation) {
        let style = ScreenshotSupport.selectionStyle(for: annotation)
        if let color = style.color { self.color = color }
        if let stroke = style.stroke { self.stroke = stroke }
        if let textSize = style.textSize { self.textSize = textSize }
        if let blurLevel = style.blurLevel { self.blurLevel = blurLevel }
        if let blurStyle = style.blurStyle { self.blurStyle = blurStyle }
        if let blurTextOnly = style.blurTextOnly { self.blurTextOnly = blurTextOnly }
        if let arrowStyle = style.arrowStyle { self.arrowStyle = arrowStyle }
        if annotation.tool == .sticker {
            sticker = ScreenshotSupport.StickerID.sanitized(annotation.text)
        }
        if annotation.tool == .magnifier {
            magnification = ScreenshotSupport.sanitizedMagnification(annotation.magnification)
        }
    }

    private func applyMagnificationToSelection() {
        guard let selectedID,
              let index = annotations.firstIndex(where: { $0.id == selectedID }),
              annotations[index].tool == .magnifier,
              annotations[index].magnification != magnification
        else { return }
        registerUndo()
        annotations[index].magnification = magnification
    }

    // MARK: - Gestures (image-pixel coordinates)

    func beginDrag(at point: CGPoint) {
        dragStart = point
        dragRegistered = false
        editingSelectedAnnotation = false
        // A spotlight region claims only its handles and edge, so a drag
        // inside the one just drawn lights another region.
        if tool != .select, tool != .crop, tool != .expandCanvas,
           selectedAnnotationOwns(point, includingInterior: tool != .spotlight) {
            editingSelectedAnnotation = true
            beginSelectDrag(at: point)
            return
        }
        if tool != .select, tool != .crop, tool != .expandCanvas {
            selectedID = nil
        }
        switch tool {
        case .select:
            beginSelectDrag(at: point)
        case .crop:
            let bounds = CGRect(origin: .zero, size: imageSize)
            if let draft = cropDraft,
               let handle = ScreenshotSupport.handle(at: point, rect: draft,
                                                     tolerance: 14 * scale) {
                activeHandle = handle
                cropResizeOrigin = draft
                cropLoupePoint = handle.position(in: draft)
            } else if let draft = cropDraft,
                      ScreenshotSupport.startsNewCropSelection(
                        at: point, draft: draft, within: bounds) {
                cropSelectionOrigin = draft
            } else if let draft = cropDraft, draft.contains(point) {
                cropMoveOrigin = draft
            }
        case .arrow, .line, .ruler:
            // A ruler keeps its unit, and its length follows its ends.
            let annotation = ScreenshotSupport.Annotation(
                tool: tool, points: [point, point], text: tool == .ruler ? inspector.unit.rawValue : "",
                color: color, stroke: stroke, arrowStyle: arrowStyle)
            annotations.append(annotation)
            draftID = annotation.id
        case .freehand:
            let annotation = ScreenshotSupport.Annotation(
                tool: tool, points: [point], color: color, stroke: stroke)
            annotations.append(annotation)
            draftID = annotation.id
        case .rect, .ellipse, .highlight, .pixelate, .redact, .spotlight, .magnifier:
            if tool == .pixelate { ensureBlurSample(blurStyle, level: blurLevel) }
            var annotation = ScreenshotSupport.Annotation(
                tool: tool, rect: CGRect(origin: point, size: .zero),
                color: color, stroke: stroke, blurLevel: blurLevel,
                blurStyle: blurStyle, blurTextOnly: blurTextOnly)
            annotation.magnification = magnification
            annotations.append(annotation)
            draftID = annotation.id
        case .expandCanvas:
            expansionRejected = false
            expansionDraft = CGRect(origin: .zero, size: imageSize)
            expansionHandle = ScreenshotCanvasSupport.expansionHandle(at: point,
                rect: CGRect(origin: .zero, size: imageSize),
                tolerance: ScreenshotCanvasSupport.expansionGripReach / max(currentDisplayZoom, 0.001))
            expansionStartPoint = expansionHandle == nil ? nil : point
        case .text, .sticker, .counter, .image, .guide:
            break
        }
    }

    private func beginSelectDrag(at point: CGPoint) {
        if let selectedID,
           let selected = annotations.first(where: { $0.id == selectedID }) {
            let tolerance = 12 * scale
            if selected.tool.resizesWithHandles,
               let handle = selected.tool == .image
                    ? ScreenshotCanvasSupport.imageHandle(at: point, rect: selected.rect, tolerance: tolerance)
                    : ScreenshotSupport.handle(at: point, rect: selected.rect, tolerance: tolerance) {
                activeHandle = handle
                moveOrigin = selected.rect
                return
            }
            if selected.points.count >= 2 {
                if hypot(point.x - selected.points[0].x, point.y - selected.points[0].y) < tolerance {
                    activeHandle = .topLeft
                    movePoints = selected.points
                    return
                }
                if hypot(point.x - selected.points[1].x, point.y - selected.points[1].y) < tolerance {
                    activeHandle = .bottomRight
                    movePoints = selected.points
                    return
                }
            }
        }
        let hitID = hitTest(point)
        self.selectedID = nil
        if let hitID, let hit = annotations.first(where: { $0.id == hitID }) {
            syncControls(to: hit)
            self.selectedID = hitID
            moveOrigin = hit.rect
            movePoints = hit.points
            clearTextSelection()
        } else if let word = wordIndex(at: point) {
            // A drag over recognized text selects intersecting words.
            textSelectionAnchor = point
            selectedWordIndexes = [word]
        }
    }

    func continueDrag(to point: CGPoint) {
        if editingSelectedAnnotation {
            continueSelectDrag(to: point)
            return
        }
        switch tool {
        case .select:
            continueSelectDrag(to: point)
        case .crop:
            let bounds = CGRect(origin: .zero, size: imageSize)
            if let handle = activeHandle, let origin = cropResizeOrigin {
                let rect = ScreenshotSupport.resizedRect(origin, dragging: handle, to: point)
                let snapped = ScreenshotSupport.pixelSnappedCropRect(rect, within: bounds)
                cropDraft = snapped
                cropLoupePoint = handle.position(in: snapped)
            } else if cropSelectionOrigin != nil {
                cropDraft = ScreenshotSupport.pixelSnappedCropRect(
                    ScreenshotSupport.selectionRect(from: dragStart, to: point),
                    within: bounds)
            } else if let origin = cropMoveOrigin {
                let delta = CGPoint(x: point.x - dragStart.x, y: point.y - dragStart.y)
                cropDraft = ScreenshotSupport.pixelSnappedCropRect(
                    ScreenshotSupport.movedRect(origin, by: delta, within: bounds),
                    within: bounds)
            }
        case .arrow, .line:
            updateDraft { $0.points = [dragStart, point] }
        case .ruler:
            let end = ScreenshotInspectionSupport.constrainedEnd(
                from: dragStart, to: point, axisLocked: NSEvent.modifierFlags.contains(.shift))
            updateDraft { $0.points = [dragStart, end] }
        case .freehand:
            updateDraft { $0.points.append(point) }
        case .rect, .ellipse, .highlight, .pixelate, .redact, .spotlight, .magnifier:
            updateDraft { $0.rect = ScreenshotSupport.selectionRect(from: dragStart, to: point) }
        case .expandCanvas:
            if let handle = expansionHandle, let start = expansionStartPoint {
                let anchor = handle.position(in: CGRect(origin: .zero, size: imageSize))
                let target = CGPoint(x: anchor.x + point.x - start.x, y: anchor.y + point.y - start.y)
                expansionDraft = ScreenshotCanvasSupport.expandedRect(size: imageSize, handle: handle, point: target)
                expansionRejected = expansionDraft == nil
            }
        case .text, .sticker, .counter, .image, .guide:
            break
        }
    }

    private func continueSelectDrag(to point: CGPoint) {
        if let anchor = textSelectionAnchor {
            selectedWordIndexes = ScreenshotSupport.wordSelection(
                anchor: anchor, current: point, boxes: textWords.map(\.rect))
            return
        }
        guard let selectedID,
              let index = annotations.firstIndex(where: { $0.id == selectedID })
        else { return }
        if !dragRegistered {
            registerUndo()
            dragRegistered = true
        }
        if let handle = activeHandle {
            if annotations[index].points.count >= 2 {
                var points = movePoints
                if handle == .topLeft { points[0] = point } else { points[1] = point }
                annotations[index].points = points
            } else {
                annotations[index].rect = annotations[index].tool == .image
                    ? ScreenshotCanvasSupport.resizedImageRect(moveOrigin, handle: handle, point: point)
                    : ScreenshotSupport.resizedRect(moveOrigin, dragging: handle, to: point)
            }
            return
        }
        let delta = CGPoint(x: point.x - dragStart.x, y: point.y - dragStart.y)
        if annotations[index].tool == .image {
            // Whole pixels, so the moved layer still exports pixel for pixel.
            annotations[index].rect = CGRect(origin: CGPoint(x: (moveOrigin.minX + delta.x).rounded(),
                                                             y: (moveOrigin.minY + delta.y).rounded()),
                                             size: moveOrigin.size)
        } else if annotations[index].points.isEmpty {
            annotations[index].rect = moveOrigin.offsetBy(dx: delta.x, dy: delta.y)
        } else {
            annotations[index].points = movePoints.map {
                CGPoint(x: $0.x + delta.x, y: $0.y + delta.y)
            }
        }
    }

    /// `isTap` is decided by the view in screen points, so a click stays a
    /// click at any zoom level; deciding it here in image pixels made taps
    /// on zoomed-out Retina captures read as drags (the text tool bug).
    func endDrag(at point: CGPoint, isTap: Bool) {
        defer {
            draftID = nil
            activeHandle = nil
            cropResizeOrigin = nil
            cropMoveOrigin = nil
            cropSelectionOrigin = nil
            cropLoupePoint = nil
            dragRegistered = false
            editingSelectedAnnotation = false
        }
        if editingSelectedAnnotation {
            finishSelectDrag(at: point, isTap: isTap)
            return
        }
        switch tool {
        case .text:
            guard isTap else { return }
            if selectExistingAnnotation(at: point) { return }
            var annotation = ScreenshotSupport.Annotation(
                tool: .text, color: color, stroke: stroke, textSize: textSize)
            annotation.rect = ScreenshotRenderer.textBounds("", at: point, textSize: textSize,
                                                            scale: scale)
            annotations.append(annotation)
            newTextID = annotation.id
            selectedID = annotation.id
            editingTextID = annotation.id
        case .sticker:
            guard isTap else { return }
            if selectExistingAnnotation(at: point) { return }
            registerUndo()
            let bounds = CGRect(origin: .zero, size: imageSize)
            let side = ScreenshotSupport.stickerSide(for: imageSize, scale: scale)
            let annotation = ScreenshotSupport.Annotation(
                tool: .sticker,
                rect: ScreenshotSupport.stickerRect(centeredAt: point,
                                                     side: side,
                                                     within: bounds),
                text: sticker.rawValue,
                color: color,
                stroke: stroke)
            annotations.append(annotation)
            selectedID = annotation.id
        case .counter:
            guard isTap else { return }
            if selectExistingAnnotation(at: point) { return }
            registerUndo()
            let annotation = ScreenshotSupport.Annotation(
                tool: .counter,
                rect: CGRect(x: point.x, y: point.y, width: 0, height: 0),
                color: color, stroke: stroke, number: 1)
            annotations.append(annotation)
            annotations = ScreenshotSupport.renumberingCounters(annotations)
            selectedID = annotation.id
        case .arrow, .line, .rect, .ellipse, .highlight, .pixelate, .redact, .spotlight, .freehand,
             .ruler, .magnifier:
            if let draftID { finishDrawing(draftID, isTap: isTap) }
            if isTap { _ = selectExistingAnnotation(at: point) }
        case .expandCanvas:
            if expansionRejected {
                NSSound.beep()
            } else if let draft = expansionDraft, draft.size != imageSize {
                if !commitCanvasExpansion(to: draft) { NSSound.beep() }
            }
            cancelCanvasExpansion()
        case .image, .guide:
            break
        case .select:
            finishSelectDrag(at: point, isTap: isTap)
        case .crop:
            if isTap, let origin = cropSelectionOrigin {
                cropDraft = origin
            }
        }
    }

    /// A click only selects. It must leave both directions of history intact.
    private func finishDrawing(_ id: UUID, isTap: Bool) {
        if isTap {
            annotations.removeAll { $0.id == id }
        } else {
            registerUndo(excluding: id)
            selectedID = id
        }
    }

    /// The visible selection remains directly editable after creation. A new
    /// tool or a gesture outside it ends that priority and creates normally.
    /// Without the interior, an area mark answers only at its handles and edge.
    func selectedAnnotationOwns(_ point: CGPoint, includingInterior: Bool = true) -> Bool {
        guard let selectedID,
              let selected = annotations.first(where: { $0.id == selectedID })
        else { return false }
        let tolerance = 12 * scale
        if selected.tool.resizesWithHandles,
           (selected.tool == .image
                ? ScreenshotCanvasSupport.imageHandle(at: point, rect: selected.rect, tolerance: tolerance)
                : ScreenshotSupport.handle(at: point, rect: selected.rect, tolerance: tolerance)) != nil {
            return true
        }
        if selected.points.prefix(2).contains(where: {
            hypot(point.x - $0.x, point.y - $0.y) < tolerance
        }) {
            return true
        }
        return hitTest(point, includeShapeInteriors: includingInterior) == selectedID
    }

    private func finishSelectDrag(at point: CGPoint, isTap: Bool) {
        textSelectionAnchor = nil
        guard isTap, !dragRegistered else { return }
        let hitID = hitTest(point)
        self.selectedID = nil
        if let hitID, let hit = annotations.first(where: { $0.id == hitID }) {
            syncControls(to: hit)
            self.selectedID = hitID
            editingTextID = hit.tool == .text ? hitID : nil
            clearTextSelection()
        } else if let word = wordIndex(at: point) {
            selectedWordIndexes = [word]
        } else {
            clearTextSelection()
        }
    }

    /// A click on an existing mark always means "edit this", even while a
    /// creation tool is active. Real drags still create with the active tool.
    /// Sticker selection updates the style picker without mutating the mark;
    /// text enters its inline editor immediately.
    @discardableResult
    private func selectExistingAnnotation(at point: CGPoint) -> Bool {
        guard let hitID = hitTest(point, includeShapeInteriors: false),
              let hit = annotations.first(where: { $0.id == hitID })
        else {
            selectedID = nil
            return false
        }
        self.selectedID = nil
        syncControls(to: hit)
        selectedID = hitID
        editingTextID = hit.tool == .text ? hitID : nil
        clearTextSelection()
        tool = .select
        return true
    }

    private func updateDraft(_ mutate: (inout ScreenshotSupport.Annotation) -> Void) {
        guard let draftID,
              let index = annotations.firstIndex(where: { $0.id == draftID })
        else { return }
        mutate(&annotations[index])
    }

    /// `includeShapeInteriors: false` is the creation-tap variant: area
    /// shapes (boxes, ellipses, highlights, censors) only answer near their
    /// edge, so their inside stays free for placing a new text, sticker or
    /// counter — the tap that used to create one there must keep doing so.
    func hitTest(_ point: CGPoint, includeShapeInteriors: Bool = true) -> UUID? {
        let tolerance = 10 * scale
        for annotation in annotations.reversed() {
            switch annotation.tool {
            case .arrow, .line, .ruler, .guide:
                guard annotation.points.count >= 2 else { continue }
                if ScreenshotSupport.distance(from: point,
                                              toSegment: annotation.points[0],
                                              annotation.points[1])
                    <= tolerance + annotation.stroke.width * scale / 2 {
                    return annotation.id
                }
            case .freehand:
                for pathPoint in annotation.points
                where hypot(point.x - pathPoint.x, point.y - pathPoint.y) <= tolerance {
                    return annotation.id
                }
            case .counter:
                let radius = ScreenshotSupport.counterDiameter(for: annotation.renderReferenceSize ?? imageSize, scale: 1) / 2
                if hypot(point.x - annotation.rect.midX, point.y - annotation.rect.midY)
                    <= radius + 4 * scale {
                    return annotation.id
                }
        case .rect, .ellipse, .highlight, .pixelate, .redact, .spotlight, .magnifier:
                let outer = annotation.rect.insetBy(dx: -tolerance / 2, dy: -tolerance / 2)
                guard outer.contains(point) else { continue }
                if includeShapeInteriors {
                    return annotation.id
                }
                // Edge ring only: a shape too small to have a meaningful
                // interior stays fully tappable.
                let inner = annotation.rect.insetBy(dx: tolerance, dy: tolerance)
                if inner.isEmpty || inner.width <= 0 || inner.height <= 0
                    || !inner.contains(point) {
                    return annotation.id
                }
            case .image:
                if includeShapeInteriors,
                   annotation.rect.insetBy(dx: -tolerance / 2, dy: -tolerance / 2).contains(point) {
                    return annotation.id
                }
            case .text, .sticker:
                if annotation.rect.insetBy(dx: -tolerance / 2, dy: -tolerance / 2)
                    .contains(point) {
                    return annotation.id
                }
            case .select, .crop, .expandCanvas:
                continue
            }
        }
        return nil
    }

    func cancelCanvasExpansion() {
        expansionDraft = nil
        expansionHandle = nil
        expansionStartPoint = nil
        expansionRejected = false
    }

    /// Escape backs out of Expand canvas the way it backs out of crop: a drag
    /// in progress is dropped first, then the tool itself is left, so the
    /// editor only closes once there is nothing left to leave.
    func leaveCanvasExpansion() {
        if expansionDraft != nil || expansionRejected {
            cancelCanvasExpansion()
        } else {
            tool = .select
        }
    }

    // MARK: - Edits

    func deleteSelected() {
        guard let selectedID else { return }
        guard annotations.contains(where: { $0.id == selectedID }) else { return }
        registerUndo()
        annotations.removeAll { $0.id == selectedID }
        annotations = ScreenshotSupport.renumberingCounters(annotations)
        self.selectedID = nil
        editingTextID = nil
        if newTextID == selectedID { newTextID = nil }
    }

    /// Moves the selected annotation one step through the drawing order, so a
    /// box drawn last can sit behind text written first. Counters are numbered
    /// by their place in the array, so moving one past another renumbers both,
    /// the same way deleting one already does.
    func moveSelected(_ move: ScreenshotSupport.LayerMove) {
        guard let selectedID else { return }
        let reordered = ScreenshotSupport.reordering(annotations, moving: selectedID, move)
        guard reordered.map(\.id) != annotations.map(\.id) else { return }
        registerUndo()
        annotations = ScreenshotSupport.renumberingCounters(reordered)
    }

    private var trimmedEditingText: String {
        editingText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasPendingTextChanges: Bool {
        guard let editingTextID,
              let annotation = annotations.first(where: { $0.id == editingTextID }) else { return false }
        return trimmedEditingText != annotation.text
    }

    func commitText(_ id: UUID) {
        guard editingTextID == id,
              let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = trimmedEditingText
        editingTextID = nil
        let isNew = newTextID == id
        if isNew, trimmed.isEmpty {
            annotations.remove(at: index)
            if selectedID == id { selectedID = nil }
            newTextID = nil
            refreshDirtyState()
            return
        }
        guard annotations[index].text != trimmed else {
            newTextID = nil
            return
        }
        registerUndo(excluding: isNew ? id : nil)
        guard !trimmed.isEmpty else {
            annotations.remove(at: index)
            if selectedID == id { selectedID = nil }
            return
        }
        annotations[index].text = trimmed
        annotations[index].rect = ScreenshotRenderer.textBounds(
            trimmed,
            at: annotations[index].rect.origin,
            textSize: annotations[index].textSize,
            scale: scale)
        newTextID = nil
    }

    func applyCrop() {
        guard let draft = cropDraft else {
            tool = .select
            return
        }
        let cropRect = ScreenshotSupport.pixelSnappedCropRect(
            draft,
            within: CGRect(origin: .zero, size: imageSize))
        guard cropRect != CGRect(origin: .zero, size: imageSize),
              cropRect.width >= 8, cropRect.height >= 8,
              let crop = baseImage.cropping(to: cropRect)
        else {
            tool = .select
            return
        }
        // The crop keeps its own pixels, so the frame it came from can go.
        let cropped = ScreenshotSupport.independentImage(crop) ?? crop
        registerUndo()
        let previousImage = baseImage
        baseImage = cropped
        pixelated = [:]
        softBlurred = [:]
        clearTextSelection()
        let croppedBounds = CGRect(origin: .zero, size: CGSize(width: cropped.width,
                                                               height: cropped.height))
        textWords = textWords.compactMap { word in
            let moved = word.rect.offsetBy(dx: -cropRect.minX, dy: -cropRect.minY)
            guard moved.intersects(croppedBounds) else { return nil }
            return ScreenshotSupport.RecognizedWord(text: word.text, rect: moved, line: word.line)
        }
        // Moved runs still cover the cropped capture's text, including what
        // the words alone miss, and stay once it is read again. If the old
        // one was never read, text only areas keep waiting for recognition.
        let previousCarried = carriedRuns[ObjectIdentifier(previousImage)]
        textRuns = ScreenshotSupport.croppedRuns(textRuns, by: cropRect)
        if let carried = textRuns ?? ScreenshotSupport.croppedRuns(previousCarried, by: cropRect), !carried.isEmpty {
            carriedRuns[ObjectIdentifier(cropped)] = carried
        }
        pruneCarriedRuns()
        annotations = annotations.map { annotation in
            var moved = annotation
            moved.rect = annotation.rect.offsetBy(dx: -cropRect.minX, dy: -cropRect.minY)
            moved.points = annotation.points.map {
                CGPoint(x: $0.x - cropRect.minX, y: $0.y - cropRect.minY)
            }
            return moved
        }
        ensureBlurSamplesForAnnotations()
        cropDraft = nil
        selectedID = nil
        tool = .select
        recognizeText()
        recognizeQRCodes()
    }

    // MARK: - Output

    func exportImage(withBackdrop: Bool = true,
                     annotations marks: [ScreenshotSupport.Annotation]? = nil) -> ScreenshotRenderer.Export? {
        ensureBlurSamplesForAnnotations()
        let downscale = UserDefaults.standard.bool(forKey: DefaultsKey.screenshotDownscale)
        return ScreenshotRenderer.renderExport(
            baseImage: baseImage,
            annotations: marks ?? annotations,
            blurSources: blurSources,
            scale: scale,
            annotationShadowsEnabled: annotationShadowsEnabled,
            watermark: watermarkStyle,
            watermarkImage: watermarkImage,
            style: backdropStyle.sanitized(),
            fill: withBackdrop ? backdropFill : .none,
            downscaleTo1x: downscale,
            spotlightDimStrength: spotlightDimStrength)
    }

    /// Makes the sample a blur area of this style and level paints from, and
    /// says whether it is there. Erasing reads the capture and needs none.
    @discardableResult
    private func ensureBlurSample(_ style: ScreenshotSupport.BlurStyleID, level: Int) -> Bool {
        switch style {
        case .pixelate:
            if pixelated[level] == nil {
                pixelated[level] = ScreenshotRenderer.pixelatedImage(from: baseImage, level: level)
            }
            return pixelated[level] != nil
        case .blur:
            if softBlurred[level] == nil {
                softBlurred[level] = ScreenshotRenderer.softBlurredImage(from: baseImage, level: level)
            }
            return softBlurred[level] != nil
        case .erase:
            return true
        }
    }

    /// Keeps a sample for each style and level in use and drops the rest.
    private func ensureBlurSamplesForAnnotations() {
        let mosaicLevels = ScreenshotSupport.mosaicLevels(for: annotations)
        let softBlurLevels = ScreenshotSupport.softBlurLevels(for: annotations)
        pixelated = pixelated.filter { mosaicLevels.contains($0.key) }
        softBlurred = softBlurred.filter { softBlurLevels.contains($0.key) }
        for level in mosaicLevels { ensureBlurSample(.pixelate, level: level) }
        for level in softBlurLevels { ensureBlurSample(.blur, level: level) }
    }
}

// MARK: - Inspection

extension ScreenshotEditorModel {
    /// Marks what the live measurement shows: a ruler with its length, or a
    /// guide across the capture. False when there is nothing to mark.
    @discardableResult
    func imprintLiveMeasurement() -> Bool {
        guard let mode = inspector.liveMode, let span = inspector.liveSpan, span.length > 0 else { return false }
        registerUndo()
        let annotation: ScreenshotSupport.Annotation
        switch mode {
        case .guide:
            annotation = ScreenshotSupport.Annotation(tool: .guide, points: [span.start, span.end],
                                                      color: color, stroke: stroke)
        case .distance:
            annotation = ScreenshotSupport.Annotation(tool: .ruler, points: [span.start, span.end],
                                                      text: inspector.unit.rawValue,
                                                      color: color, stroke: stroke)
        }
        annotations.append(annotation)
        return true
    }

    /// Narrows the crop selection to what it holds, dropping plain border.
    /// The marks count as content: the capture is read with them drawn in,
    /// so a pasted image or a label over a plain margin stays in the crop.
    @discardableResult
    func fitCropToContent() -> Bool {
        guard tool == .crop, let draft = cropDraft else { return false }
        ensureBlurSamplesForAnnotations()
        guard let marked = ScreenshotRenderer.renderMarked(
                baseImage: baseImage, annotations: annotations, blurSources: blurSources,
                scale: scale, annotationShadowsEnabled: annotationShadowsEnabled,
                spotlightDimStrength: spotlightDimStrength),
              let content = ScreenshotInspectionSupport.contentRect(of: marked, in: draft),
              content != draft.integral
        else { return false }
        cropDraft = ScreenshotSupport.pixelSnappedCropRect(content,
                                                           within: CGRect(origin: .zero, size: imageSize))
        return true
    }

    /// Resamples the capture to `size`. The marks are merged into it first,
    /// so they keep their place and weight; undo brings them back as marks.
    @discardableResult
    func resizeImage(to size: CGSize) -> Bool {
        guard size != imageSize else { return false }
        ensureBlurSamplesForAnnotations()
        guard let flattened = ScreenshotRenderer.renderExport(
                baseImage: baseImage,
                annotations: annotations,
                blurSources: blurSources,
                scale: scale,
                annotationShadowsEnabled: annotationShadowsEnabled,
                watermark: ScreenshotSupport.WatermarkStyle(),
                watermarkImage: nil,
                style: ScreenshotSupport.BackdropStyle(kind: .none, cornerRadius: 0),
                fill: .none,
                downscaleTo1x: false,
                spotlightDimStrength: spotlightDimStrength)?.image,
              let resized = ScreenshotRenderer.resized(flattened, to: size)
        else { return false }
        registerUndo()
        baseImage = resized
        annotations = []
        pixelated = [:]
        softBlurred = [:]
        textRuns = nil
        textWords = []
        clearTextSelection()
        selectedID = nil
        editingTextID = nil
        cropDraft = nil
        if tool == .crop || tool == .expandCanvas { tool = .select }
        pruneCarriedRuns()
        recognizeText()
        recognizeQRCodes()
        return true
    }

    /// The picked pasted image's see-through, which the footer controls.
    var selectedImageOpacity: CGFloat? {
        guard let selectedID,
              let selected = annotations.first(where: { $0.id == selectedID }),
              selected.tool == .image
        else { return nil }
        return selected.opacity
    }

    /// One undo step for a whole slider drag.
    func beginImageOpacityChange() {
        guard selectedImageOpacity != nil else { return }
        registerUndo()
    }

    func setSelectedImageOpacity(_ opacity: CGFloat) {
        guard let selectedID,
              let index = annotations.firstIndex(where: { $0.id == selectedID }),
              annotations[index].tool == .image
        else { return }
        annotations[index].opacity = min(max(opacity, 0.1), 1)
        refreshDirtyState()
    }

    /// What Command-2 fits in the window: the picked mark, otherwise the crop
    /// selection, otherwise the selected words.
    var zoomTarget: CGRect? {
        if let selectedID, let selected = annotations.first(where: { $0.id == selectedID }) {
            if selected.tool == .counter {
                let diameter = ScreenshotSupport.counterDiameter(
                    for: selected.renderReferenceSize ?? imageSize, scale: 1)
                return CGRect(x: selected.rect.midX - diameter / 2, y: selected.rect.midY - diameter / 2,
                              width: diameter, height: diameter)
            }
            if !selected.points.isEmpty, selected.tool != .text {
                let xs = selected.points.map(\.x)
                let ys = selected.points.map(\.y)
                if let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() {
                    return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                        .insetBy(dx: -8 * scale, dy: -8 * scale)
                }
            }
            return selected.rect.standardized
        }
        if tool == .crop, let cropDraft { return cropDraft }
        let words = selectedWordIndexes.filter { textWords.indices.contains($0) }.map { textWords[$0].rect }
        return words.dropFirst().reduce(words.first) { $0?.union($1) }
    }

    @discardableResult
    func requestZoomToSelection() -> Bool {
        guard let rect = zoomTarget, rect.width > 0, rect.height > 0 else { return false }
        zoomRequest = ZoomRequest(rect: rect)
        return true
    }

    /// The capture without its pasted images, then with them, as a looping GIF.
    func comparisonGIFData() -> Data? {
        guard let frames = ScreenshotOutputSupport.comparisonFrames(annotations) else { return nil }
        let images = [frames.before, frames.after].compactMap { exportImage(annotations: $0)?.image }
        guard images.count == 2 else { return nil }
        return ScreenshotOutputSupport.gifData(frames: images)
    }
}

// MARK: - Window controller

/// Hosts one editor window per capture and owns everything with a side
/// effect: clipboard, files, pins, text recognition and the close-confirm.
final class ScreenshotEditorController: NSObject, NSWindowDelegate {
    let model: ScreenshotEditorModel
    let sourceFormat: MediaImageFormat
    private var window: NSWindow?
    private var keyMonitor: Any?
    private var keyUpMonitor: Any?
    private var scrollMonitor: Any?
    private var pointerMonitor: Any?
    private var panMonitor: Any?
    private var canvasPan = ScreenshotOutputSupport.CanvasPan()

    var protectedWindowIDs: Set<CGWindowID> {
        guard let window, window.isVisible, window.windowNumber > 0 else { return [] }
        return [CGWindowID(window.windowNumber)]
    }
    private var strings: ScreenshotFeatureStrings {
        FeatureStrings.screenshot(L10n.shared.language)
    }

    init(capture: ScreenshotSelectionController.Capture) {
        model = ScreenshotEditorModel(image: capture.image, scale: capture.scale)
        sourceFormat = capture.sourceFormat
        super.init()
    }

    func show() {
        let screen = NSScreen.pointerVisibleFrame
        let minimumSize = ScreenshotSupport.editorMinimumContentSize(visibleSize: screen.size)
        // The hosting view rewrites the window's size limits on its first
        // layout pass, so a contentMinSize set on the window is silently
        // lost. Declare the minimum on the hosted view and track just that:
        // the hosting controller then maintains contentMinSize itself.
        let content = ScreenshotEditorView(model: model, controller: self)
            .frame(minWidth: minimumSize.width, minHeight: minimumSize.height)
        let host = NSHostingController(rootView: content)
        host.sizingOptions = [.minSize]
        let window = NSWindow(contentViewController: host)
        // One continuous surface: the canvas fills the window and the
        // controls float over it, so the editor reads as a single object.
        window.title = strings.editorTitle
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // Keep the editor dark so canvas contrast and popovers stay consistent.
        window.appearance = NSAppearance(named: .darkAqua)
        // Content drags edit annotations. Only the title strip moves the window.
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]

        // Chrome must equal the view's designed margins exactly (rail 64 +
        // sides, action band above, style band below), so a fresh window
        // opens with zero leftover stage around the capture.
        let contentSize = ScreenshotSupport.editorContentSize(
            imagePointSize: model.pointSize,
            visibleSize: screen.size)
        window.setContentSize(contentSize)
        window.center()

        self.window = window
        installKeyMonitor()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // Let the window appear before starting competing Vision workloads.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window?.isVisible == true else { return }
            self.model.recognizeText()
            self.model.recognizeQRCodes()
        }
    }

    func close() {
        window?.close()
    }

    /// Closes without the discard confirmation used by the titlebar button.
    func discardAndClose() {
        window?.close()
    }

    // MARK: Keyboard

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window,
                  ScreenshotSupport.editorOwnsKeyEvent(
                    eventWindowNumber: event.windowNumber,
                    editorWindowNumber: window.windowNumber,
                    editorIsKey: window.isKeyWindow)
            else { return event }
            // The recorder owns every key, including editor commands.
            if ShortcutCapture.isCapturing { return event }
            // While a text field edits, every key belongs to it.
            if window.firstResponder is NSText || self.model.editingTextID != nil {
                if self.model.inspector.keyboardOnCanvas { self.model.inspector.keyboardOnCanvas = false }
                return event
            }
            return self.handleKey(event) ? nil : event
        }
        // A stroke, a slider or the drag-out handle can draw a select-to-copy
        // utility's posted ⌘C; see `ScreenshotSupport.editorIgnoresPostedCopy`.
        pointerMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            if let self, let window = self.window, event.windowNumber == window.windowNumber {
                self.model.notePointerActivity()
                // Wherever the press lands may take the focus from the canvas.
                if event.type == .leftMouseDown { self.model.inspector.pressBegan() }
            }
            return event
        }
        // Releasing Space ends panning, wherever the key goes up.
        keyUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] event in
            if let self, event.keyCode == UInt16(kVK_Space), self.model.inspector.panning {
                self.model.inspector.panning = false
            }
            return event
        }
        // A drag with Space held, or with the right button, moves the canvas
        // when it starts on the canvas, until its button goes up.
        panMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp,
                       .rightMouseDown, .rightMouseDragged, .rightMouseUp]) { [weak self] event in
            guard let self, let window = self.window, event.windowNumber == window.windowNumber
            else { return event }
            return self.handlePanEvent(event, in: window) ? nil : event
        }
        // Control-scroll adjusts canvas zoom.
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let window = self.window,
                  ScreenshotSupport.editorOwnsKeyEvent(
                    eventWindowNumber: event.windowNumber,
                    editorWindowNumber: window.windowNumber,
                    editorIsKey: window.isKeyWindow),
                  event.modifierFlags.contains(.control)
            else { return event }
            let delta = event.scrollingDeltaY
            guard delta != 0 else { return nil }
            let clamped = max(-24, min(24, delta))
            self.model.adjustZoom(by: 1 + clamped * 0.014)
            return nil
        }
    }

    /// Reads and decodes the clipboard image on the shared pasteboard lane,
    /// as opening the clipboard image in the editor does: the read can race
    /// with the clipboard history poll, data another app only promised can
    /// keep it waiting, and a large photo copied in Finder takes a while to
    /// decode. The paste lands only while this editor is still open.
    private func pasteImageFromClipboard() {
        GeneralPasteboardAccess.shared.async({
            autoreleasepool {
                ScreenshotService.clipboardImage(from: .general)
                    .flatMap { ScreenshotService.imageCapture(from: $0) }
            }
        }) { [weak self] capture in
            guard let self, self.window != nil else { return }
            guard let capture, self.model.pasteImage(capture.image) else {
                NSSound.beep()
                return
            }
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = Int(event.keyCode)
        if ScreenshotSupport.editorIgnoresRepeatedOutputKey(
            keyCode: key, command: flags.contains(.command), isRepeat: event.isARepeat) {
            return true
        }

        let orderRaw = UserDefaults.standard.string(forKey: DefaultsKey.screenshotToolOrder)
        let bindingsRaw = UserDefaults.standard.string(forKey: DefaultsKey.screenshotToolShortcuts)
        let enabled = UserDefaults.standard.bool(forKey: DefaultsKey.screenshotToolShortcutsEnabled)
        let number = event.characters?.first.flatMap { Int(String($0)) }
        if let tool = ScreenshotSupport.Tool.shortcutTool(
            keyCode: Int64(key), modifiers: GlobalShortcutModifiers(eventFlags: flags),
            number: number, orderRaw: orderRaw, bindingsRaw: bindingsRaw, enabled: enabled,
            capsLockOn: flags.contains(.capsLock)) {
            model.tool = tool
            return true
        }

        // Option-S and Option-D lay a guide through the pointer.
        if flags.intersection([.command, .control, .option, .shift]) == .option,
           key == kVK_ANSI_S || key == kVK_ANSI_D,
           toggleLiveMode(.guide(key == kVK_ANSI_S ? .vertical : .horizontal), isRepeat: event.isARepeat) {
            return true
        }

        if flags.contains(.command) {
            switch key {
            case kVK_ANSI_C:
                // Text selected on the canvas copies as text and keeps the
                // editor open; otherwise the capture leaves as an image.
                if !model.selectedWordIndexes.isEmpty {
                    copySelectedText()
                } else if !ScreenshotSupport.editorIgnoresPostedCopy(
                    sourceProcessID: event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) ?? 0,
                    ownProcessID: Int64(getpid()),
                    now: ProcessInfo.processInfo.systemUptime,
                    lastPointerActivity: model.lastPointerActivityUptime) {
                    copyToClipboard()
                }
                return true
            case kVK_ANSI_V: pasteImageFromClipboard(); return true
            case kVK_ANSI_S:
                if flags.contains(.shift) { saveAs() } else { save() }
                return true
            case kVK_ANSI_Z:
                if flags.contains(.shift) { model.redo() } else { model.undo() }
                return true
            case kVK_ANSI_P:
                if flags.contains(.shift) { printImage() } else { pin() }
                return true
            case kVK_ANSI_2:
                if !model.requestZoomToSelection() { NSSound.beep() }
                return true
            case kVK_Delete, kVK_ForwardDelete:
                discardAndClose()
                return true
            case kVK_ANSI_0: model.zoomOverride = nil; return true
            case kVK_ANSI_1: model.zoomOverride = 1 / model.scale; return true
            case kVK_ANSI_Equal: model.adjustZoom(by: 1.25); return true
            case kVK_ANSI_Minus: model.adjustZoom(by: 0.8); return true
            default:
                return false
            }
        }
        guard flags.isDisjoint(with: [.command, .control, .option]) else { return false }
        if handleInspectionKey(key, shift: flags.contains(.shift), isRepeat: event.isARepeat) {
            return true
        }

        switch key {
        case kVK_Delete, kVK_ForwardDelete:
            model.deleteSelected()
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if model.tool == .crop, model.cropDraft != nil {
                model.applyCrop()
            } else {
                copyToClipboard()
            }
            return true
        case kVK_Escape:
            if model.tool == .expandCanvas {
                model.leaveCanvasExpansion()
            } else if model.tool == .crop, model.cropDraft != nil {
                model.tool = .select
            } else if !model.selectedWordIndexes.isEmpty {
                model.clearTextSelection()
            } else if model.selectedID != nil {
                model.selectedID = nil
            } else {
                window?.performClose(nil)
            }
            return true
        default:
            return false
        }
    }

    // MARK: Inspection keys

    /// The measuring, color and panning keys. Each answers only where it
    /// means something, so Tab still moves focus unless the canvas holds the
    /// keyboard with the pointer over the capture, and C or A type nothing
    /// while no area is selected.
    private func handleInspectionKey(_ key: Int, shift: Bool, isRepeat: Bool) -> Bool {
        let inspector = model.inspector
        switch key {
        case kVK_LeftArrow, kVK_RightArrow:
            return toggleLiveMode(.distance(.horizontal), isRepeat: isRepeat)
        case kVK_UpArrow, kVK_DownArrow:
            return toggleLiveMode(.distance(.vertical), isRepeat: isRepeat)
        case kVK_Tab:
            guard inspector.keyboardOnCanvas, inspector.pointer != nil else {
                // Tab moves focus on, away from the canvas.
                inspector.keyboardOnCanvas = false
                return false
            }
            copyColor(shift ? inspector.textColorNearPointer() : inspector.pointerColor)
            return true
        case kVK_ANSI_C where !shift:
            guard model.tool == .crop, model.cropDraft != nil else { return false }
            // Only a reading of the crop as it is now: while it is still
            // being read, the shown colors belong to an earlier one.
            copyColor(inspector.currentSelection?.average)
            return true
        case kVK_ANSI_A where !shift:
            guard model.tool == .crop, model.cropDraft != nil else { return false }
            if !model.fitCropToContent() { NSSound.beep() }
            return true
        case kVK_Space:
            if !isRepeat { inspector.panning = true }
            return true
        case kVK_ANSI_P where !shift:
            guard inspector.liveMode != nil || model.tool == .ruler || model.tool == .crop else { return false }
            inspector.unit = inspector.unit.toggled
            return true
        case kVK_Escape:
            // Escape ends a running measurement before anything else it does.
            guard inspector.liveMode != nil else { return false }
            inspector.liveMode = nil
            return true
        default:
            return false
        }
    }

    /// Copies a color in the format the color picker uses, with its swatch.
    private func copyColor(_ color: ScreenshotInspectionSupport.RGBA?) {
        guard let color else {
            NSSound.beep()
            return
        }
        let swatch = ScreenshotEditorInspector.nsColor(color)
        guard let value = ColorSamplerService.shared.copyQuietly(swatch) else { return }
        QuickToolHUD.show(icon: "eyedropper", message: value, swatch: swatch)
    }

    /// A key starts a measurement only with the pointer over the capture, so
    /// elsewhere it keeps its usual meaning; a running one still answers, to
    /// end or switch. A held key toggles once.
    private func toggleLiveMode(_ mode: ScreenshotInspectionSupport.LiveMode, isRepeat: Bool) -> Bool {
        let inspector = model.inspector
        guard inspector.liveMode != nil || inspector.pointer != nil else { return false }
        if !isRepeat {
            inspector.liveMode = ScreenshotInspectionSupport.toggledMode(inspector.liveMode, pressing: mode)
        }
        return true
    }

    // MARK: Export actions

    /// Uploads the rendered editor result without copying the URL or closing
    /// the editor. The view presents the owner controls after it succeeds.
    func share(duration: ScreenshotShareDuration,
               completion: @escaping (ScreenshotShareRecord?) -> Void) {
        guard let export = model.exportImage() else {
            QuickToolHUD.show(icon: "link", message: strings.shareFailedHUD)
            completion(nil)
            return
        }
        Task { @MainActor [weak self] in
            guard let self else {
                completion(nil)
                return
            }
            let data = await Task.detached(priority: .userInitiated) {
                ScreenshotRenderer.pngData(from: export.image, scale: export.scale)
            }.value
            guard let data else {
                QuickToolHUD.show(icon: "link", message: self.strings.shareFailedHUD)
                completion(nil)
                return
            }
            // Rendering may outlive the editor or the feature. Recheck before
            // transmitting the capture, not only when the server answers.
            guard self.window != nil,
                  AppFeature.screenshot.isAvailable,
                  UserDefaults.standard.bool(forKey: DefaultsKey.screenshotSharingEnabled) else {
                completion(nil)
                return
            }
            do {
                let record = try await ScreenshotShareService.shared.createLink(
                    pngData: data, duration: duration)
                guard self.window != nil,
                      AppFeature.screenshot.isAvailable,
                      UserDefaults.standard.bool(forKey: DefaultsKey.screenshotSharingEnabled) else {
                    try? await ScreenshotShareService.shared.delete(record)
                    completion(nil)
                    return
                }
                self.model.markExported()
                completion(record)
            } catch {
                QuickToolHUD.show(icon: "link", message: self.strings.shareFailedHUD)
                NSSound.beep()
                completion(nil)
            }
        }
    }

    /// The edited image as it would be saved, in a temporary file for the
    /// system share sheet.
    func shareFile() -> URL? {
        guard let export = model.exportImage() else { return nil }
        return ScreenshotService.temporaryExportFile(image: export.image, scale: export.scale,
                                                     strings: strings, preferredFormat: sourceFormat)
    }

    /// Every final output closes the editor: the capture leaves the app
    /// and the window's job is done, so nothing lingers to tidy up.
    func copyToClipboard() {
        guard let export = model.exportImage() else { return }
        guard Self.copyImage(export, fileNamePrefix: strings.fileNamePrefix) else {
            NSSound.beep()
            return
        }
        model.markExported()
        QuickToolHUD.show(icon: "camera.viewfinder", message: strings.copiedHUD)
        window?.close()
    }

    @discardableResult
    static func copyImage(_ export: ScreenshotRenderer.Export, fileNamePrefix: String,
                          savedFile: URL? = nil) -> Bool {
        guard let data = ScreenshotRenderer.pngData(from: export.image, scale: export.scale)
        else { return false }
        let payload = clipboardPayload(from: export, png: data)
        if UserDefaults.standard.bool(forKey: DefaultsKey.screenshotCopyImageOnly) {
            return copyClipboardPayload(payload)
        }
        // A preview can reuse the original saved file. If it moved or was
        // replaced, all pasteboard representations must still match the capture.
        if let savedFile,
           (try? savedFile.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
           (try? Data(contentsOf: savedFile, options: .mappedIfSafe)) == data {
            return copyFile(savedFile, payload: payload, imageOnly: false)
        }
        guard let folder = ScreenshotSupport.copiedFilesDirectory() else { return false }
        let name = ScreenshotSupport.fileName(prefix: fileNamePrefix, date: Date())
        guard let url = try? ScreenshotSupport.copiedFile(data: data, name: name,
                                                         directory: folder) else {
            return false
        }
        guard copyFile(url, payload: payload, imageOnly: false) else {
            try? FileManager.default.removeItem(at: url)
            return false
        }
        ScreenshotSupport.pruneCopiedFiles(in: folder, preserving: url)
        return true
    }

    @discardableResult
    static func copyFile(_ url: URL?, payload: ClipboardPayload,
                         imageOnly: Bool = UserDefaults.standard.bool(
                            forKey: DefaultsKey.screenshotCopyImageOnly)) -> Bool {
        // Chromium treats a file URL as a file even when the same item has
        // PNG/TIFF data. Keep the file representation for apps that need it,
        // and let image-only copies reach image paste targets instead.
        if imageOnly { return copyClipboardPayload(payload) }
        guard let url else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        guard item.setString(url.absoluteString, forType: .fileURL) else { return false }
        if let png = payload.png {
            item.setData(png, forType: .png)
        }
        if let tiff = payload.tiff {
            item.setData(tiff, forType: .tiff)
        }
        guard pasteboard.writeObjects([item]) else { return false }
        pasteboard.declareVorssaintSource()
        return true
    }

    struct ClipboardPayload: Sendable {
        let png: Data?
        let tiff: Data?
    }

    static func clipboardPayload(from export: ScreenshotRenderer.Export) -> ClipboardPayload {
        clipboardPayload(from: export,
                         png: ScreenshotRenderer.pngData(from: export.image, scale: export.scale))
    }

    static func clipboardPayload(from export: ScreenshotRenderer.Export,
                                 png: Data?) -> ClipboardPayload {
        ClipboardPayload(png: png,
                         tiff: ScreenshotRenderer.tiffData(from: export.image, scale: export.scale))
    }

    @discardableResult
    static func copyClipboardPayload(_ payload: ClipboardPayload) -> Bool {
        guard payload.png != nil || payload.tiff != nil else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        if let png = payload.png {
            item.setData(png, forType: .png)
        }
        if let tiff = payload.tiff {
            item.setData(tiff, forType: .tiff)
        }
        guard pasteboard.writeObjects([item]) else { return false }
        pasteboard.declareVorssaintSource()
        return true
    }

    func save() {
        guard let export = model.exportImage(),
              let file = ScreenshotImageFile.encode(export, preferredFormat: sourceFormat)
        else { return }
        let (url, consumedNumber) = ScreenshotService.saveDestination(
            strings: strings, fileExtension: file.format.fileExtension)
        do {
            try file.data.write(to: url, options: .atomic)
            ScreenshotSupport.markAsScreenCapture(url)
            model.markExported()
            QuickToolHUD.show(icon: "camera.viewfinder",
                              message: String(format: strings.savedHUDFormat,
                                              url.deletingLastPathComponent().lastPathComponent))
            window?.close()
        } catch {
            if let consumedNumber {
                ScreenshotService.rewindNumberSequence(toReuse: consumedNumber)
            }
            NSSound.beep()
        }
    }

    func saveAs() {
        guard let window, let export = model.exportImage(),
              let file = ScreenshotImageFile.encode(export, preferredFormat: sourceFormat) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [file.format.contentType]
        panel.nameFieldStringValue = ScreenshotSupport.fileName(
            prefix: strings.fileNamePrefix, date: Date(), fileExtension: file.format.fileExtension)
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do {
                try file.data.write(to: url, options: .atomic)
                self.model.markExported()
                self.window?.close()
            } catch {
                NSSound.beep()
            }
        }
    }

    /// The edited image goes to the shelf as a file named like a saved
    /// capture, and the editor closes as it does after Save.
    func addToShelf() {
        guard let export = model.exportImage(),
              let file = ScreenshotImageFile.encode(export, preferredFormat: sourceFormat)
        else { return }
        let name = ScreenshotSupport.fileName(prefix: strings.fileNamePrefix, date: Date(),
                                             fileExtension: file.format.fileExtension)
        guard ShelfService.shared.shelveGeneratedFile(file.data, named: name) != nil else {
            NSSound.beep()
            return
        }
        model.markExported()
        QuickToolHUD.show(icon: "tray.full", message: L10n.shared.s.shelfName)
        window?.close()
    }

    /// Prints the finished picture, fitted to the page and turned with it.
    /// The editor stays open, as it does after pinning.
    func printImage() {
        guard let window, let export = model.exportImage() else { return }
        let size = NSSize(width: CGFloat(export.image.width) / export.scale,
                          height: CGFloat(export.image.height) / export.scale)
        let view = NSImageView(frame: NSRect(origin: .zero, size: size))
        view.image = NSImage(cgImage: export.image, size: size)
        view.imageScaling = .scaleProportionallyUpOrDown
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.orientation = ScreenshotOutputSupport.printsLandscape(size) ? .landscape : .portrait
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.jobTitle = strings.editorTitle
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    /// Saves the capture without and then with its pasted images as a
    /// looping GIF beside the screenshots, and keeps the editor open.
    func saveComparisonGIF() {
        guard let data = model.comparisonGIFData() else {
            NSSound.beep()
            return
        }
        let (url, consumedNumber) = ScreenshotService.saveDestination(strings: strings, fileExtension: "gif")
        do {
            try data.write(to: url, options: .atomic)
            QuickToolHUD.show(icon: "photo.stack",
                              message: String(format: strings.savedHUDFormat,
                                              url.deletingLastPathComponent().lastPathComponent))
        } catch {
            if let consumedNumber {
                ScreenshotService.rewindNumberSequence(toReuse: consumedNumber)
            }
            NSSound.beep()
        }
    }

    /// Pinning snapshots the current export and leaves the editor open.
    func pin() {
        guard let export = model.exportImage(withBackdrop: false) else { return }
        ScreenshotPinController.shared.pin(image: export.image, scale: export.scale)
        model.markExported()
    }

    /// Copies the words selected on the canvas as plain text.
    func copySelectedText() {
        let text = model.selectedText
        guard !text.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareVorssaintSource()
        pasteboard.setString(text, forType: .string)
        QuickToolHUD.show(icon: "text.viewfinder", message: L10n.shared.s.ocrCopied)
    }

    /// Shows the detected code's content in the shared result panel; the
    /// editor stays open behind it so the capture can still be worked on.
    func showQRResult() {
        guard let reading = model.qrReading else { return }
        QRResultController.shared.show(reading: reading)
    }

    // MARK: Panning

    /// Follows a pan from its press to its release. True when the event is
    /// the pan's alone: a right drag moving the canvas. A left drag with
    /// Space held goes on to the canvas too, which leaves it to the pan.
    private func handlePanEvent(_ event: NSEvent, in window: NSWindow) -> Bool {
        typealias Button = ScreenshotOutputSupport.CanvasPan.Button
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            let frame = window.contentView?.superview ?? window.contentView
            let hit = frame?.hitTest(event.locationInWindow)
            canvasPan.press(event.type == .rightMouseDown ? .right : .left,
                            onCanvas: ScreenshotEditorInspector.isCanvas(hit, in: model.inspector.scrollView),
                            spaceHeld: model.inspector.panning)
            return false
        case .leftMouseDragged, .rightMouseDragged:
            let button: Button = event.type == .rightMouseDragged ? .right : .left
            guard canvasPan.pans(button) else { return false }
            model.inspector.pan(by: CGSize(width: event.deltaX, height: event.deltaY))
            return button == .right
        case .leftMouseUp, .rightMouseUp:
            canvasPan.release(event.type == .rightMouseUp ? .right : .left)
            return false
        default:
            return false
        }
    }

    // MARK: NSWindowDelegate

    /// Space can go up in another window, where this one never hears it.
    func windowDidResignKey(_ notification: Notification) {
        model.inspector.panning = false
        canvasPan = ScreenshotOutputSupport.CanvasPan()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model.isDirty || model.hasPendingTextChanges else { return true }
        let alert = NSAlert()
        alert.messageText = strings.discardTitle
        alert.informativeText = strings.discardMessage
        alert.addButton(withTitle: strings.discardConfirm)
        alert.addButton(withTitle: strings.cancel)
        alert.alertStyle = .warning
        return alert.runModal() == .alertFirstButtonReturn
    }

    func windowWillClose(_ notification: Notification) {
        if let pointerMonitor {
            NSEvent.removeMonitor(pointerMonitor)
            self.pointerMonitor = nil
        }
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let keyUpMonitor {
            NSEvent.removeMonitor(keyUpMonitor)
            self.keyUpMonitor = nil
        }
        if let panMonitor {
            NSEvent.removeMonitor(panMonitor)
            self.panMonitor = nil
        }
        window?.delegate = nil
        window = nil
        ScreenshotService.shared.editorDidClose(self)
    }
}
