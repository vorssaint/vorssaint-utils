// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// What the editor reads off the capture as the pointer moves: the color
/// under it, the live measurement, and the colors and size of the crop
/// selection. An object of its own, so a moving pointer redraws only these
/// readouts and never the whole canvas.
final class ScreenshotEditorInspector: ObservableObject {
    typealias Support = ScreenshotInspectionSupport

    /// The image pixel under the pointer, or nil while it is off the capture.
    @Published var pointer: CGPoint? {
        didSet { refreshPointerReadings() }
    }
    @Published private(set) var pointerColor: Support.RGBA?
    @Published var liveMode: Support.LiveMode? {
        didSet { refreshLiveSpan() }
    }
    @Published private(set) var liveSpan: Support.Span?
    @Published var unit: Support.MeasureUnit {
        didSet { UserDefaults.standard.set(unit.rawValue, forKey: DefaultsKey.screenshotMeasureUnit) }
    }
    /// True while Space is held, when a drag moves the canvas instead of drawing.
    @Published var panning = false
    /// Whether keys go to the canvas. A press on the capture gives it the
    /// keyboard; a press anywhere else, Tab moving focus on to a control, or
    /// typing into a field takes it away. Tab copies colors only while the
    /// canvas holds it, so keyboard navigation keeps Tab wherever the
    /// pointer rests.
    @Published var keyboardOnCanvas = false

    /// The crop selection's size and colors, read in the background.
    struct SelectionReading: Equatable {
        /// The crop these were read from.
        let rect: CGRect
        let size: CGSize
        let average: Support.RGBA?
        let pair: Support.ColorPair?
    }
    /// The latest reading to land, shown while a newer crop is still read.
    @Published private(set) var selection: SelectionReading?
    /// The crop the editor last asked about.
    private(set) var selectionRect: CGRect?

    private(set) var image: CGImage?
    private(set) var scale: CGFloat = 1
    private var line: (key: LineKey, pixels: [Support.RGBA])?
    private var selectionReads = Support.LatestReadQueue<CGRect>()
    private static let selectionQueue = DispatchQueue(label: "Vorssaint.ScreenshotSelectionReading",
                                                      qos: .userInitiated)

    private struct LineKey: Equatable {
        let image: ObjectIdentifier
        let axis: Support.Axis
        let index: Int
    }

    init() {
        unit = Support.MeasureUnit.sanitized(
            UserDefaults.standard.string(forKey: DefaultsKey.screenshotMeasureUnit))
    }

    var imageSize: CGSize {
        image.map { CGSize(width: $0.width, height: $0.height) } ?? .zero
    }

    /// The editor hands over every new capture state: a crop, an expansion
    /// or an undo all change what the pixels are.
    func setImage(_ image: CGImage, scale: CGFloat) {
        guard image !== self.image || scale != self.scale else { return }
        let pixelsChanged = image !== self.image
        self.image = image
        self.scale = scale
        line = nil
        refreshPointerReadings()
        // What the crop holds changed with the pixels.
        if pixelsChanged, let selectionRect {
            selection = nil
            submitSelectionRead(selectionRect)
        }
    }

    /// Any press in the editor window, before a view sees it. A toolbar
    /// button or a field it lands on may take the focus, so the canvas
    /// gives up the keyboard; a press on the capture takes it back right
    /// after, in `canvasPressed`.
    func pressBegan() {
        if keyboardOnCanvas { keyboardOnCanvas = false }
    }

    /// A press on the capture gives the canvas the keyboard.
    func canvasPressed() {
        if !keyboardOnCanvas { keyboardOnCanvas = true }
    }

    // MARK: Pointer

    private func refreshPointerReadings() {
        if let pointer, let image {
            let pixel = CGRect(x: pointer.x.rounded(.down), y: pointer.y.rounded(.down), width: 1, height: 1)
            pointerColor = Support.pixelGrid(of: image, region: pixel)?.pixels.first
        } else {
            pointerColor = nil
        }
        refreshLiveSpan()
    }

    private func refreshLiveSpan() {
        guard let mode = liveMode, let pointer, image != nil else {
            liveSpan = nil
            return
        }
        switch mode {
        case .guide(let axis):
            liveSpan = Support.guideSpan(axis: axis, pointer: pointer, imageSize: imageSize)
        case .distance(let axis):
            guard let pixels = linePixels(axis: axis, through: pointer) else {
                liveSpan = nil
                return
            }
            liveSpan = Support.measuredSpan(line: pixels, axis: axis, pointer: pointer)
        }
    }

    /// The row or column under the pointer. Moving along it reads nothing new.
    private func linePixels(axis: Support.Axis, through pointer: CGPoint) -> [Support.RGBA]? {
        guard let image else { return nil }
        let index = Int((axis == .horizontal ? pointer.y : pointer.x).rounded(.down))
        let key = LineKey(image: ObjectIdentifier(image), axis: axis, index: index)
        if let line, line.key == key { return line.pixels }
        let region = axis == .horizontal
            ? CGRect(x: 0, y: index, width: image.width, height: 1)
            : CGRect(x: index, y: 0, width: 1, height: image.height)
        guard let grid = Support.pixelGrid(of: image, region: region) else { return nil }
        line = (key, grid.pixels)
        return grid.pixels
    }

    /// The darkest color around the pointer, which over text is its ink.
    func textColorNearPointer() -> Support.RGBA? {
        guard let pointer, let image else { return nil }
        let side = max(20, 10 * scale)
        let region = CGRect(x: pointer.x - side / 2, y: pointer.y - side / 2, width: side, height: side)
        return Support.pixelGrid(of: image, region: region).flatMap(Support.darkest)
    }

    // MARK: Selection

    /// Reads the crop selection off the main thread, one rectangle at a
    /// time. Dragging a grip asks about every rectangle it passes; while a
    /// read runs, each newer one replaces the one waiting, so the drag costs
    /// a read for the rectangle it is on when the last read ends, not one for
    /// every rectangle in between.
    func readSelection(_ rect: CGRect?) {
        guard let rect, image != nil, rect.width >= 1, rect.height >= 1 else {
            selectionRect = nil
            selection = nil
            selectionReads.dropWaiting()
            return
        }
        selectionRect = rect
        submitSelectionRead(rect)
    }

    /// The reading of the crop as it is now. Nil while that crop is still
    /// being read, so copying never hands out the colors of an older one.
    var currentSelection: SelectionReading? {
        guard let selection, selection.rect == selectionRect else { return nil }
        return selection
    }

    private func submitSelectionRead(_ rect: CGRect) {
        if let next = selectionReads.submit(rect) { startSelectionRead(next) }
    }

    private func startSelectionRead(_ rect: CGRect) {
        guard let image else {
            if let next = selectionReads.finish() { startSelectionRead(next) }
            return
        }
        Self.selectionQueue.async { [weak self] in
            let grid = Support.pixelGrid(of: image, region: rect, maximumSide: 640)
            let reading = SelectionReading(rect: rect, size: rect.integral.size,
                                           average: grid.flatMap(Support.average),
                                           pair: grid.flatMap(Support.dominantPair))
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                // A reading of other pixels, or after the crop ended, is none.
                if self.image === image, self.selectionRect != nil {
                    self.selection = reading
                }
                if let next = self.selectionReads.finish() { self.startSelectionRead(next) }
            }
        }
    }

    // MARK: Scrolling

    /// The scroll view the canvas sits in, found by the canvas itself.
    weak var scrollView: NSScrollView? {
        didSet {
            guard scrollView !== oldValue else { return }
            observeCanvasLayout()
        }
    }
    /// Where Command-2 centers once the canvas is laid out at its zoom.
    private var pendingCenter: ScreenshotOutputSupport.PendingCenter?
    private var layoutObserver: NSObjectProtocol?

    deinit {
        if let layoutObserver { NotificationCenter.default.removeObserver(layoutObserver) }
    }

    /// Whether a press that lands on `hit` is a press on the canvas: inside
    /// the canvas's scroll view and not on a field or control laid over it.
    static func isCanvas(_ hit: NSView?, in scrollView: NSScrollView?) -> Bool {
        guard let hit, let scrollView, hit.isDescendant(of: scrollView) else { return false }
        return !(hit is NSText) && !(hit is NSControl)
    }

    /// Moves the canvas with the pointer, the way a hand tool does.
    func pan(by delta: CGSize) {
        guard let scrollView, let document = scrollView.documentView else { return }
        let clip = scrollView.contentView
        var origin = clip.bounds.origin
        origin.x -= delta.width
        origin.y += document.isFlipped ? -delta.height : delta.height
        scroll(scrollView, to: origin)
    }

    /// Brings `target` to the middle once the canvas has laid out at the
    /// zoom it was worked out for, which gives the canvas `size`. A newer
    /// request replaces one still waiting.
    func center(on target: CGRect, zoom: CGFloat, once size: CGSize) {
        pendingCenter = ScreenshotOutputSupport.PendingCenter(target: target, zoom: zoom, canvasSize: size)
        centerIfLaidOut()
    }

    /// Drops a centering still waiting when the zoom it was worked out for
    /// is no longer the one asked for, or when the canvas region changed.
    func dropPendingCenter(unlessZoom zoom: CGFloat? = nil) {
        guard let pendingCenter else { return }
        if let zoom, zoom == pendingCenter.zoom { return }
        self.pendingCenter = nil
    }

    var hasPendingCenter: Bool { pendingCenter != nil }

    private func observeCanvasLayout() {
        if let layoutObserver { NotificationCenter.default.removeObserver(layoutObserver) }
        layoutObserver = nil
        guard let document = scrollView?.documentView else { return }
        document.postsFrameChangedNotifications = true
        layoutObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: document, queue: nil) { [weak self] _ in
            // After the layout that resized the canvas has finished.
            DispatchQueue.main.async { self?.centerIfLaidOut() }
        }
        centerIfLaidOut()
    }

    private func centerIfLaidOut() {
        guard let pending = pendingCenter, let document = scrollView?.documentView,
              pending.matches(document.frame.size)
        else { return }
        pendingCenter = nil
        center(on: pending.target)
    }

    /// Brings `target`, in canvas points from the top left, to the middle.
    func center(on target: CGRect) {
        guard let scrollView, let document = scrollView.documentView else { return }
        let viewport = scrollView.contentView.bounds.size
        var origin = ScreenshotOutputSupport.scrollOrigin(centering: target, viewport: viewport,
                                                          content: document.frame.size)
        if !document.isFlipped {
            origin.y = document.frame.height - viewport.height - origin.y
        }
        scroll(scrollView, to: origin)
    }

    private func scroll(_ scrollView: NSScrollView, to origin: CGPoint) {
        guard let document = scrollView.documentView else { return }
        let clip = scrollView.contentView
        let limit = CGPoint(x: max(document.frame.width - clip.bounds.width, 0),
                            y: max(document.frame.height - clip.bounds.height, 0))
        clip.scroll(to: CGPoint(x: min(max(origin.x, 0), limit.x), y: min(max(origin.y, 0), limit.y)))
        scrollView.reflectScrolledClipView(clip)
    }

    // MARK: Colors

    static func nsColor(_ color: Support.RGBA) -> NSColor {
        NSColor(srgbRed: CGFloat(color.red) / 255, green: CGFloat(color.green) / 255,
                blue: CGFloat(color.blue) / 255, alpha: 1)
    }
}
