// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// Real selection methods run with controlled capture replies and inert panels.
/// Images carry exclusion identities; no desktop pixels or input events are used.
enum ScreenshotSelectionRefreshContract {
    final class SurfaceOptions {
        var onCaptureControlsSurfaceChange: ((CGRect, CGFloat) -> Void)?
    }
    final class SurfaceController {
        var placements: [(CGRect, CGFloat)] = []
        func placeFullScreenControlBelowNotch(screenFrame: CGRect, surfaceHeight: CGFloat) {
            placements.append((screenFrame, surfaceHeight))
        }
    }
    final class SurfaceService {
        typealias ScreenCaptureSelectionOptions = SurfaceOptions
        typealias ScreenshotSelectionController = SurfaceController
        var options: SurfaceOptions?
        var selection: SurfaceController?
    }
    struct CGImage {
        let excluded: Set<CGWindowID>
        let width = 100
        let height = 100
        func cropping(to: CGRect) -> CGImage? { self }
    }
    enum DefaultsKey {
        static let screenshotFreeze = "freeze", screenshotIncludePointer = "pointer",
            screenshotHideVorssaintWindows = "hide"
    }
    struct ReviewDefaults {
        static var current = ReviewDefaults()
        var values: [String: Bool] = ["freeze": true, "pointer": false, "hide": false]
        func bool(forKey key: String) -> Bool { values[key] ?? false }
    }
    struct NSScreen {
        static let screens = [NSScreen()]
        let frame = CGRect(x: 0, y: 0, width: 100, height: 100)
    }
    @MainActor final class View {
        final class Host {
            var isHidden = false
            var frame = CGRect.zero
        }
        weak var controller: Chooser?
        weak var panel: ScreenshotOverlayPanel?
        var windows: [ScreenshotSupport.PickableWindow] = []
        var fullScreenHost = Host()
        var isCapturePending = false
        var isDragging = false
        var loupeImage: CGImage?
        var dragOrigin: CGPoint?
        var selection = CGRect.zero
        var hoverPoint = CGPoint.zero
        var pointerIsInside = false
        var hoveredWindow: ScreenshotSupport.PickableWindow?
        var highlightWindows = true
        var hasLockedRectangle = false
        var lockedRectangle: CGRect { selection }
        var previewWindowSource: ScreenshotRectangleDetection.WindowTarget?
        var previewWindowTarget: ScreenshotRectangleDetection.WindowTarget? { previewWindowSource }
        var lockedWindowSource: ScreenshotRectangleDetection.WindowTarget?
        func lockedWindowTarget(for rect: CGRect) -> ScreenshotRectangleDetection.WindowTarget? { lockedWindowSource }
        var previewRectangle: CGRect?
        var rectangleCandidates: [CGRect] = []
        var bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        var windowRectangles: [CGWindowID: ScreenshotRectangleDetection.WindowCandidates] = [:]
        func detectRectangles(in image: CGImage?) {}
        func detectRectangles(in window: ScreenshotSupport.PickableWindow) {}
        func resetRectangleDetection() { previewRectangle = nil }
        func clearLockedRectangle() { hasLockedRectangle = false }

        var needsLayout = false, needsDisplay = false
        var guideVisibilityRefreshes = 0
        var notchCaptureControlsHeight: CGFloat?
        var fullScreenControlHovered = false
        var deferredNotchCaptureControlsHeight: CGFloat?
        var hasDeferredNotchCaptureControlsHeight = false
        func refreshGuideVisibility() { guideVisibilityRefreshes += 1 }
        func refreshCaptureGuide() {}
        func refreshPointerState() {}
        func updateLoupeImage(_ image: CGImage?) { loupeImage = image }
    }
    @MainActor final class ScreenshotOverlayPanel {
        let displayID: CGDirectDisplayID
        let screenFrame: CGRect
        let pixelScale: CGFloat = 1
        var frozenImage: CGImage?
        var windows: [ScreenshotSupport.PickableWindow]
        var overlayView = View()
        var pixelSize: CGSize { screenFrame.size }
        var frozenImageSize: CGSize? { frozenImage == nil ? nil : screenFrame.size }
        init(_ id: CGDirectDisplayID, _ excluded: Set<CGWindowID>) {
            displayID = id
            screenFrame = CGRect(x: CGFloat(id - 1) * 100, y: 0, width: 100, height: 100)
            frozenImage = CGImage(excluded: excluded)
            windows = excluded.contains(11) ? [] : [.init(windowID: 11, frame: screenFrame)]
        }
        func update(frozenImage: CGImage?, windows: [ScreenshotSupport.PickableWindow]) {
            self.frozenImage = frozenImage
            self.windows = windows
            overlayView.windows = windows
        }
    }
    enum RecorderSupport {
        struct Region {
            let windowID: CGWindowID?
            let viewRect: CGRect
        }
    }
    @MainActor enum ScreenshotCaptureEngine {
        struct Request {
            let excluded: Set<CGWindowID>
            let continuation: CheckedContinuation<[CGDirectDisplayID: CGImage], Never>
        }
        static var requests = [Request]()
        static func captureAllDisplays(
            includePointer: Bool, hideVorssaintWindows: Bool, protectedWindowIDs: Set<CGWindowID>
        ) async -> [CGDirectDisplayID: CGImage] {
            let excluded = ScreenshotCapturePolicy.excludedWindowIDs(
                hideVorssaintWindows: hideVorssaintWindows, ownWindowIDs: [11, 12, 13],
                protectedWindowIDs: protectedWindowIDs)
            return await withCheckedContinuation {
                requests.append(Request(excluded: excluded, continuation: $0))
            }
        }
        static func pickableWindows(hideVorssaintWindows: Bool, protectedWindowIDs: Set<CGWindowID>)
            -> [(id: CGWindowID, bounds: CGRect)]
        {
            ScreenshotCapturePolicy.canPickWindow(
                11, isOwnWindow: true, hideVorssaintWindows: hideVorssaintWindows,
                protectedWindowIDs: protectedWindowIDs)
                ? [(CGWindowID(11), CGRect(x: 0, y: 0, width: 50, height: 50))] : []
        }
        /// The scale a window capture reports, like a composite recaptured
        /// on a 2x display; `nil` echoes the scale asked for.
        static var windowCaptureScale: CGFloat?
        static var windowRequest: (id: CGWindowID, composited: Bool)?
        static func captureWindow(_ id: CGWindowID, scale: CGFloat, preferComposited: Bool = false, includePointer: Bool = false) async -> (image: CGImage, scale: CGFloat)? {
            windowRequest = (id, preferComposited)
            return (CGImage(excluded: []), windowCaptureScale ?? scale)
        }
        static func complete(_ index: Int, displays: [CGDirectDisplayID]) {
            let request = requests[index]
            request.continuation.resume(
                returning: Dictionary(
                    uniqueKeysWithValues: displays.map { ($0, CGImage(excluded: request.excluded)) }))
        }
    }
    @MainActor final class Chooser {
        typealias CGImage = ScreenshotSelectionRefreshContract.CGImage
        typealias ScreenshotCaptureEngine = ScreenshotSelectionRefreshContract.ScreenshotCaptureEngine
        typealias DefaultsKey = ScreenshotSelectionRefreshContract.DefaultsKey
        typealias ReviewDefaults = ScreenshotSelectionRefreshContract.ReviewDefaults
        typealias NSScreen = ScreenshotSelectionRefreshContract.NSScreen
        typealias ScreenshotOverlayPanel = ScreenshotSelectionRefreshContract.ScreenshotOverlayPanel
        typealias RecorderSupport = ScreenshotSelectionRefreshContract.RecorderSupport
        typealias QuickToolsSupport = ScreenshotSelectionRefreshContract.QuickToolsSupport
        enum Mode { case image, geometry, color }
        struct Capture {
            let image: CGImage
            let scale: CGFloat
            let anchorRect: CGRect
        }
        enum Outcome {
            case captured(Capture), region(RecorderSupport.Region), scrollingRegion(
                RecorderSupport.Region), color(NSColor), failed, cancelled
        }
        var activeTool: ScreenCaptureTool?
        let baseMode = Mode.image
        var isPickingColor: Bool { activeMode == .color }
        final class Options {
            var offersRepeatLastRegion = false
            var onSelectionProgressChange: ((Bool) -> Void)?
            var availableTools = ScreenCaptureTool.allCases
            var onSelect: ((ScreenCaptureTool) -> Void)?
            func select(_ tool: ScreenCaptureTool) { onSelect?(tool) }
        }
        let supportsScrollingCapture = true
        var screenCaptureOptions: Options? = Options()
        var capturePolicy: ScreenshotSupport.UnifiedCapturePolicy
        var freeze: Bool
        var includePointer: Bool
        var hideVorssaintWindows: Bool
        var sourceRefreshPending = false
        var sourceGeneration = 0, finished = false, scrollingCaptureEnabled = false,
            loupeEnabled = false, selectionInProgress = false
        var panels: [ScreenshotOverlayPanel]
        var outcome: Outcome?
        var currentPointerLocation: CGPoint? = CGPoint(x: 23, y: 61)
        var requiresDraggedRegion = false
        var offersRectangleSnapping = false
        func prepareRectangleSnapping() {}

        var captureExcludedWindowIDs: Set<CGWindowID> {
            ScreenshotCapturePolicy.protectedWindowIDs(
                workflowWindowIDs: [12], contentWindowIDs: [11, 13],
                honoursVisibilityPreference: activeTool != nil && activeTool != .recording)
        }
        init(_ tool: ScreenCaptureTool) {
            activeTool = tool
            scrollingCaptureEnabled = tool == .scrolling
            let d = ReviewDefaults.current
            let p = ScreenshotSupport.unifiedCapturePolicy(
                for: tool, screenshotFreeze: d.bool(forKey: "freeze"),
                screenshotIncludePointer: d.bool(forKey: "pointer"),
                screenshotHideVorssaintWindows: d.bool(forKey: "hide"))
            capturePolicy = p
            freeze = p.freeze
            includePointer = p.includePointer
            hideVorssaintWindows = p.hideVorssaintWindows
            let ids: Set<CGWindowID> = p.keepsContentWindowsOut ? [11, 12, 13] : [12]
            panels = [ScreenshotOverlayPanel(1, ids), ScreenshotOverlayPanel(2, ids)]
            for panel in panels {
                panel.overlayView.controller = self
                panel.overlayView.panel = panel
                panel.overlayView.windows = panel.windows
            }
            screenCaptureOptions?.onSelect = { [weak self] tool in self?.select(tool) }
        }
        func select(_ tool: ScreenCaptureTool) {
            activeTool = tool
            screenCaptureToolDidChange()
        }
        static var lastRegion: (displayID: CGDirectDisplayID, viewRect: CGRect)?
        func panelUnderMouse() -> ScreenshotOverlayPanel? { panels.first }
        static func pickableWindows(
            _ entries: [(id: CGWindowID, bounds: CGRect)], on screenFrame: CGRect,
            mainScreenHeight: CGFloat
        ) -> [ScreenshotSupport.PickableWindow] {
            entries.map { .init(windowID: $0.id, frame: $0.bounds) }
        }
        func region(fromView: CGRect, on: ScreenshotOverlayPanel, windowID: CGWindowID?)
            -> RecorderSupport.Region
        { .init(windowID: windowID, viewRect: fromView) }
        var panelsRetired = false
        func retirePanels() { panelsRetired = true }
        func finish(_ outcome: Outcome) {
            self.outcome = outcome
            finished = true
        }
        func captureLive(
            displayID: CGDirectDisplayID, pixelRect: CGRect?, scale: CGFloat, anchorRect: CGRect
        ) { finish(.captured(Capture(image: CGImage(excluded: []), scale: scale, anchorRect: anchorRect))) }
    }

    enum QuickToolsSupport {
        static var sampledPoint: CGPoint?
        static func sampledColor(in image: CGImage, x: Int, y: Int) -> NSColor? {
            sampledPoint = CGPoint(x: x, y: y)
            return image.excluded.contains(11) ? .red : .green
        }
    }
    static func run(_ suite: TestSuite) {
        var completed = false
        Task { @MainActor in
            await checks(suite)
            completed = true
        }
        let deadline = Date().addingTimeInterval(10)
        while !completed && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        suite.expect(completed, "capture selection refresh contracts finish without UI")
    }
    @MainActor static func drain() async { for _ in 0..<20 { await Task.yield() } }
    @MainActor static func checks(_ suite: TestSuite) async {
        func expect(_ condition: Bool, _ message: String) { suite.expect(condition, message) }
        ReviewDefaults.current = ReviewDefaults()
        ScreenshotCaptureEngine.requests = []
        let previousRegion = Chooser.lastRegion
        defer { Chooser.lastRegion = previousRegion }
        let scrollTool = Chooser(.scrolling)
        expect(scrollTool.activeMode == .geometry && !scrollTool.freeze
               && scrollTool.scrollingCaptureEnabled && scrollTool.acceptsWindowClick,
               "the fifth tool accepts the existing live window and region selection paths")
        let scrollRect = CGRect(x: 5, y: 10, width: 60, height: 70)
        scrollTool.confirmRegion(scrollRect, on: scrollTool.panels[0])
        if case .scrollingRegion(let region) = scrollTool.outcome {
            expect(region.viewRect == scrollRect && region.windowID == nil,
                   "scrolling geometry reaches the stitcher with the selected area")
        } else { expect(false, "scrolling selection routes to stitching rather than recording") }
        let clicked = Chooser(.scrolling)
        clicked.confirmWindow(31, frame: scrollRect, on: clicked.panels[0])
        if case .scrollingRegion(let region) = clicked.outcome {
            expect(region.windowID == 31 && region.viewRect == scrollRect,
                   "clicking a window keeps its identity for automatic scrolling")
        } else { expect(false, "a scrolling window click reaches the stitcher") }
        let whole = Chooser(.scrolling)
        whole.confirmSelectionWithKeyboard()
        if case .scrollingRegion(let region) = whole.outcome {
            expect(region.windowID == nil && region.viewRect.size == whole.panels[0].screenFrame.size,
                   "Enter selects a scrolling region covering the display")
        } else { expect(false, "Enter in the fifth tool reaches the stitcher") }
        let restricted = Chooser(.screenshot)
        restricted.screenCaptureOptions?.availableTools = [.screenshot]
        restricted.toggleScrollingCapture()
        expect(restricted.scrollingCaptureEnabled && restricted.activeTool == .screenshot
               && !restricted.acceptsWindowClick, "S still enables region scrolling over a recording")
        restricted.toggleScrollingCapture()
        expect(!restricted.scrollingCaptureEnabled && restricted.acceptsWindowClick,
               "S restores the ordinary screenshot while the recording continues")
        let changing = Chooser(.screenshot)
        changing.toggleScrollingCapture()
        expect(changing.scrollingCaptureEnabled && !changing.freeze,
               "switching to scrolling clears the frozen screenshot source")
        changing.toggleScrollingCapture()
        await drain()
        // Finish the screenshot source refresh before leaving this fixture.
        for index in ScreenshotCaptureEngine.requests.indices {
            ScreenshotCaptureEngine.complete(index, displays: [1, 2])
        }
        await drain()
        ScreenshotCaptureEngine.requests = []
        expect(!changing.scrollingCaptureEnabled && changing.freeze,
               "switching back restores ordinary screenshot selection")
        let color = Chooser(.color)
        color.confirmSelectionWithKeyboard()
        if case .color(let picked) = color.outcome {
            expect(picked == .green, "keyboard confirmation returns the displayed color")
        } else {
            expect(false, "keyboard confirmation produces a color result")
        }
        expect(color.finished, "keyboard color confirmation ends the picker session")
        expect(QuickToolsSupport.sampledPoint == CGPoint(x: 23, y: 39),
               "keyboard confirmation samples the nudged pointer in flipped display coordinates")
        let dragging = Chooser(.screenshot)
        dragging.panels[0].overlayView.previewRectangle = CGRect(x: 5, y: 5, width: 40, height: 40)
        dragging.panels[0].overlayView.isDragging = true
        dragging.confirmSelectionWithKeyboard()
        expect(dragging.outcome == nil && !dragging.finished, "Return ignores a stale preview during a drag")
        for blocked in ["refresh", "drag", "finished", "missing image"] {
            let c = Chooser(.color)
            switch blocked {
            case "refresh": c.sourceRefreshPending = true
            case "drag": c.panels[0].overlayView.isDragging = true
            case "finished": c.finished = true
            default: c.panels[0].frozenImage = nil
            }
            c.confirmSelectionWithKeyboard()
            expect(c.outcome == nil, "keyboard color confirmation is ignored during \(blocked)")
        }
        for tool in [ScreenCaptureTool.screenshot, .text, .recording] {
            let c = Chooser(tool)
            c.confirmSelectionWithKeyboard()
            switch c.outcome {
            case .captured(let capture):
                expect(tool != .recording && capture.anchorRect == c.panels[0].screenFrame
                       && capture.scale == c.panels[0].pixelScale,
                       "screenshot and text confirmation capture the full display")
            case .region(let region):
                expect(tool == .recording && region.windowID == nil
                       && region.viewRect == CGRect(origin: .zero, size: c.panels[0].screenFrame.size),
                       "recording confirmation selects a full-display region without a window target")
            default:
                expect(false, "keyboard confirmation returns the existing capture result for \(tool)")
            }
        }
        for restricted in ["dragged region", "scrolling"] {
            let c = Chooser(.screenshot)
            c.requiresDraggedRegion = restricted == "dragged region"
            c.scrollingCaptureEnabled = restricted == "scrolling"
            c.confirmSelectionWithKeyboard()
            expect(c.outcome == nil, "keyboard confirmation preserves the \(restricted) restriction")
        }
        for tool in ScreenCaptureTool.allCases {
            for display in [nil, 1, 2, 3] as [CGDirectDisplayID?] {
                let c = Chooser(tool)
                Chooser.lastRegion = display.map { ($0, CGRect(x: 0, y: 0, width: 20, height: 20)) }
                let available = display == 1 || display == 2
                expect(c.offersRepeatLastRegion == (available && tool != .color),
                       "repeat is offered only for a stored display and a tool that accepts regions")
                expect(c.repeatTargetPanel?.displayID == (available ? display : nil),
                       "repeat targets its stored display even when the pointer is on another display")
                c.repeatLastRegion()
                expect((c.outcome != nil) == (available && tool != .color),
                       "the repeat hint agrees with the production confirmation path")
            }
        }
        let fullScreenScreenshot = Chooser(.screenshot)
        fullScreenScreenshot.captureFullScreenFromControl(on: fullScreenScreenshot.panels[0])
        if case .captured? = fullScreenScreenshot.outcome {
            expect(true, "the full-screen control runs the screenshot capture path")
        } else {
            expect(false, "the full-screen control runs the screenshot capture path")
        }
        for tool in [ScreenCaptureTool.recording, .text, .color] {
            let other = Chooser(tool)
            other.captureFullScreenFromControl(on: other.panels[0])
            expect(other.outcome == nil,
                   "the full-screen control stays unavailable outside screenshot mode")
        }
        let scrolling = Chooser(.screenshot)
        scrolling.scrollingCaptureEnabled = true
        scrolling.captureFullScreenFromControl(on: scrolling.panels[0])
        expect(scrolling.outcome == nil,
               "scrolling capture keeps its region workflow instead of taking a full-screen capture")
        let placement = Chooser(.screenshot)
        placement.placeFullScreenControlBelowNotch(
            screenFrame: placement.panels[1].screenFrame,
            surfaceHeight: 72)
        expect(placement.panels[0].overlayView.notchCaptureControlsHeight == nil
                && placement.panels[1].overlayView.notchCaptureControlsHeight == 72,
               "the island surface height applies only to the display that owns the notch")
        placement.placeFullScreenControlBelowNotch(
            screenFrame: placement.panels[0].screenFrame,
            surfaceHeight: 40)
        expect(placement.panels[0].overlayView.notchCaptureControlsHeight == 40
                && placement.panels[1].overlayView.notchCaptureControlsHeight == nil,
               "moving capture controls to another display clears the old pill offset")
        let surfaceService = SurfaceService()
        let surfaceOptions = SurfaceOptions()
        let surfaceController = SurfaceController()
        surfaceService.options = surfaceOptions
        surfaceService.selection = surfaceController
        surfaceService.connectCaptureControlsSurface(surfaceOptions, controller: surfaceController)
        let surfaceFrame = CGRect(x: 40, y: 50, width: 60, height: 70)
        surfaceOptions.onCaptureControlsSurfaceChange?(surfaceFrame, 88)
        expect(surfaceController.placements.count == 1
                && surfaceController.placements[0].0 == surfaceFrame
                && surfaceController.placements[0].1 == 88,
               "the capture service forwards live island geometry to its active selection")
        surfaceService.selection = SurfaceController()
        surfaceOptions.onCaptureControlsSurfaceChange?(.zero, 12)
        expect(surfaceController.placements.count == 1,
               "a stale island geometry callback cannot move a replacement selection")
        let visibility = Chooser(.screenshot)
        visibility.currentPointerLocation = CGPoint(x: 50, y: 50)
        var progressChanges: [Bool] = []
        visibility.screenCaptureOptions?.onSelectionProgressChange = { progressChanges.append($0) }
        visibility.setSelectionInProgress(true)
        visibility.setSelectionInProgress(false)
        expect(visibility.panels.allSatisfy { $0.overlayView.guideVisibilityRefreshes == 2 }
                && !visibility.panels[0].overlayView.fullScreenHost.isHidden
                && visibility.panels[1].overlayView.fullScreenHost.isHidden
                && progressChanges == [true, false],
               "selection progress refreshes both chooser surfaces and notifies the island")
        let hover = Chooser(.screenshot)
        hover.currentPointerLocation = CGPoint(x: 50, y: 50)
        let hoverView = hover.panels[0].overlayView
        hoverView.fullScreenHost.frame = CGRect(x: 40, y: 40, width: 20, height: 20)
        hoverView.refreshFullScreenControlVisibility()
        hoverView.updatePointerHover(CGPoint(x: 50, y: 50))
        expect(hoverView.hoveredWindow == nil,
               "hovering the full-screen action suppresses the window capture highlight")
        hoverView.updatePointerHover(CGPoint(x: 20, y: 20))
        expect(hoverView.hoveredWindow?.windowID == 11,
               "window highlighting resumes immediately outside the full-screen action")
        hoverView.highlightWindows = false
        hoverView.updatePointerHover(CGPoint(x: 25, y: 25))
        expect(hoverView.hoveredWindow == nil,
               "disabling window highlights clears the previous hover target")
        expect(hoverView.pointerIsInside && hoverView.hoverPoint == CGPoint(x: 25, y: 25),
               "disabling window highlights keeps pointer tracking for the magnifier")
        expect(hover.acceptsWindowClick
                && ScreenshotSupport.window(at: CGPoint(x: 25, y: 25), in: hoverView.windows)?.windowID == 11,
               "window capture remains available when its hover highlight is hidden")
        hoverView.highlightWindows = true
        hoverView.updatePointerHover(CGPoint(x: 25, y: 25))
        expect(hoverView.hoveredWindow?.windowID == 11,
               "enabling window highlights restores the hover target")
        hoverView.setNotchCaptureControlsHeight(180)
        hoverView.needsLayout = false
        hoverView.fullScreenControlHoverChanged(true)
        hoverView.setNotchCaptureControlsHeight(40)
        expect(hoverView.notchCaptureControlsHeight == 180 && !hoverView.needsLayout,
               "an island collapse cannot move the full-screen action while it is hovered")
        hoverView.fullScreenControlHoverChanged(false)
        expect(hoverView.notchCaptureControlsHeight == 40 && hoverView.needsLayout,
               "the latest island geometry is applied as soon as the pointer leaves the action")
        let hiddenHover = Chooser(.screenshot)
        hiddenHover.currentPointerLocation = CGPoint(x: 50, y: 50)
        let hiddenHoverView = hiddenHover.panels[0].overlayView
        hiddenHoverView.refreshFullScreenControlVisibility()
        hiddenHoverView.fullScreenControlHoverChanged(true)
        hiddenHoverView.setNotchCaptureControlsHeight(180)
        hiddenHover.activeTool = .recording
        hiddenHoverView.refreshFullScreenControlVisibility()
        expect(hiddenHoverView.fullScreenHost.isHidden
                && !hiddenHoverView.fullScreenControlHovered
                && hiddenHoverView.notchCaptureControlsHeight == 180
                && !hiddenHoverView.hasDeferredNotchCaptureControlsHeight,
               "hiding a hovered full-screen action clears hover and applies deferred island geometry")
        for other in [ScreenCaptureTool.screenshot, .text, .color] {
            for (from, to) in [
                (ScreenCaptureTool.recording, other), (other, ScreenCaptureTool.recording),
            ] {
                let c = Chooser(from)
                c.currentPointerLocation = CGPoint(x: 50, y: 50)
                let request = ScreenshotCaptureEngine.requests.count
                c.select(to)
                expect(c.panels.allSatisfy { $0.overlayView.fullScreenHost.isHidden },
                       "changing capture tool hides the full-screen action until the refreshed source is ready")
                expect(c.screenCaptureOptions?.offersRepeatLastRegion == c.offersRepeatLastRegion,
                       "changing capture tool updates the island hint from the same decision as the overlay")
                expect(
                    !c.acceptsCaptureInput, "changing tool blocks capture before the refresh task starts")
                c.confirmRegion(CGRect(x: 0, y: 0, width: 20, height: 20), on: c.panels[0])
                c.confirmWindow(11, frame: .zero, on: c.panels[0])
                c.captureFullDisplayUnderMouse()
                c.captureFullScreenFromControl(on: c.panels[0])
                Chooser.lastRegion = (1, CGRect(x: 0, y: 0, width: 20, height: 20))
                c.repeatLastRegion()
                c.confirmColor(at: .zero, on: c.panels[0])
                expect(
                    c.outcome == nil,
                    "pending refresh rejects region, window, full-screen, repeat and color confirmations")
                await drain()
                expect(
                    ScreenshotCaptureEngine.requests.count == request + 1,
                    "each changed visibility requests one fresh source")
                ScreenshotCaptureEngine.complete(request, displays: [1, 2])
                await drain()
                expect(c.acceptsCaptureInput, "successful refresh restores capture input")
                expect(c.panels[0].overlayView.fullScreenHost.isHidden == (to != .screenshot)
                        && c.panels[1].overlayView.fullScreenHost.isHidden,
                       "a ready source restores the full-screen action only for screenshots on the pointer display")
                expect(
                    c.panels.allSatisfy { $0.frozenImage!.excluded.contains(11) == (to == .recording) },
                    "both displays use the selected tool visibility")
                expect(
                    c.panels.allSatisfy { $0.windows.isEmpty == (to == .recording) },
                    "selectable windows follow the refreshed pixels")
                if to == .color {
                    c.confirmColor(at: .zero, on: c.panels[0])
                } else {
                    c.captureFullDisplayUnderMouse()
                }
                expect(c.outcome != nil, "a ready source can be confirmed normally")
            }
        }
        for available: [CGDirectDisplayID] in [[], [1]] {
            let failed = Chooser(.recording)
            let r = ScreenshotCaptureEngine.requests.count
            failed.select(.screenshot)
            await drain()
            ScreenshotCaptureEngine.complete(r, displays: available)
            await drain()
            if case .failed? = failed.outcome {
                expect(true, "missing refreshed display closes selection safely")
            } else {
                expect(false, "missing refreshed display closes selection safely")
            }
            expect(!failed.acceptsCaptureInput, "a failed refresh never resumes capture on old pixels")
            failed.captureFullDisplayUnderMouse()
            failed.captureFullScreenFromControl(on: failed.panels[0])
            if case .failed? = failed.outcome {
                expect(true, "failed selection cannot subsequently save a stale screenshot")
            } else {
                expect(false, "failed selection cannot subsequently save a stale screenshot")
            }
        }
        // A 1x panel whose window came back as a 2x composite records 2x, so
        // the editor, pinned image and 1x export size it by its own pixels.
        for reported: CGFloat? in [nil, 2] {
            ScreenshotCaptureEngine.windowCaptureScale = reported
            let window = Chooser(.screenshot)
            // Without freeze there is no still, so the window is captured live.
            window.panels[0].frozenImage = nil
            window.confirmWindow(11, frame: CGRect(x: 0, y: 0, width: 50, height: 50), on: window.panels[0])
            await drain()
            if case .captured(let capture)? = window.outcome {
                expect(capture.scale == (reported ?? window.panels[0].pixelScale),
                       "a window capture records the scale the engine captured it at")
            } else {
                expect(false, "a window capture records the scale the engine captured it at")
            }
        }
        ScreenshotCaptureEngine.windowCaptureScale = nil
        // A frozen desktop can include a third-party window and cannot hold
        // both halves of a spanning window. Neither should become the source.
        for tool in [ScreenCaptureTool.screenshot, .text] {
            for windowFrame in [CGRect(x: 0, y: 0, width: 50, height: 50),
                                CGRect(x: 75, y: 0, width: 70, height: 50)] {
                let chooser = Chooser(tool)
                let panel = chooser.panels[0]
                ScreenshotCaptureEngine.windowRequest = nil
                chooser.confirmWindow(11, frame: windowFrame, on: panel)
                await drain()
                if case .captured(let capture)? = chooser.outcome {
                    expect(chooser.panelsRetired
                           && ScreenshotCaptureEngine.windowRequest?.id == 11
                           && ScreenshotCaptureEngine.windowRequest?.composited == true
                           && capture.image.excluded.isEmpty
                           && capture.anchorRect == ScreenshotSupport.cocoaRect(
                               fromFlippedView: windowFrame, screenFrame: panel.screenFrame),
                           "a frozen window click requests the complete isolated composited window")
                } else {
                    expect(false, "a frozen window click returns a scoped capture")
                }
            }
        }
        let rapid = Chooser(.recording)
        let r3 = ScreenshotCaptureEngine.requests.count
        rapid.select(.screenshot)
        await drain()
        rapid.select(.recording)
        await drain()
        ScreenshotCaptureEngine.complete(r3, displays: [])
        await drain()
        expect(
            !rapid.finished && !rapid.acceptsCaptureInput,
            "outdated failure cannot close or unlock the current refresh")
        ScreenshotCaptureEngine.complete(r3 + 1, displays: [1, 2])
        await drain()
        expect(
            rapid.acceptsCaptureInput
                && rapid.panels.allSatisfy { $0.frozenImage!.excluded.contains(11) && $0.windows.isEmpty },
            "latest source restores input with current visibility")
        let reverse = Chooser(.recording)
        let rr = ScreenshotCaptureEngine.requests.count
        reverse.select(.screenshot)
        await drain()
        reverse.select(.recording)
        await drain()
        ScreenshotCaptureEngine.complete(rr + 1, displays: [1, 2])
        await drain()
        ScreenshotCaptureEngine.complete(rr, displays: [1, 2])
        await drain()
        expect(
            reverse.panels.allSatisfy { $0.frozenImage!.excluded.contains(11) },
            "old success arriving last cannot overwrite current pixels")
        let cancelled = Chooser(.recording)
        let r4 = ScreenshotCaptureEngine.requests.count
        cancelled.select(.screenshot)
        await drain()
        cancelled.finish(.cancelled)
        ScreenshotCaptureEngine.complete(r4, displays: [1, 2])
        await drain()
        expect(
            !cancelled.acceptsCaptureInput && cancelled.panels[0].frozenImage!.excluded.contains(11),
            "cancelled selection ignores delayed refresh")
        let same = Chooser(.screenshot)
        let count = ScreenshotCaptureEngine.requests.count
        same.select(.text)
        same.select(.color)
        await drain()
        expect(
            ScreenshotCaptureEngine.requests.count == count && same.acceptsCaptureInput,
            "equal source tools reuse pixels without pausing capture")
        let follow = Chooser(.screenshot)
        let rf = ScreenshotCaptureEngine.requests.count
        follow.select(.recording)
        await drain()
        ReviewDefaults.current.values["hide"] = true
        follow.select(.text)
        await drain()
        ScreenshotCaptureEngine.complete(rf + 1, displays: [1, 2])
        await drain()
        ScreenshotCaptureEngine.complete(rf, displays: [1, 2])
        await drain()
        expect(
            follow.panels.allSatisfy { $0.frozenImage!.excluded.contains(11) && $0.windows.isEmpty },
            "later preference choice wins over old completion")
        ReviewDefaults.current.values["hide"] = false
        let rshow = ScreenshotCaptureEngine.requests.count
        follow.select(.screenshot)
        await drain()
        ScreenshotCaptureEngine.complete(rshow, displays: [1, 2])
        await drain()
        expect(
            follow.panels.allSatisfy { !$0.frozenImage!.excluded.contains(11) && !$0.windows.isEmpty },
            "showing windows again restores editor visibility")
        let live = Chooser(.recording)
        let rl = ScreenshotCaptureEngine.requests.count
        live.select(.text)
        await drain()
        ReviewDefaults.current.values["freeze"] = false
        live.select(.screenshot)
        expect(
            live.acceptsCaptureInput
                && live.panels.allSatisfy { $0.frozenImage == nil && !$0.windows.isEmpty },
            "switching to live capture resumes with current selectable windows")
        ScreenshotCaptureEngine.complete(rl, displays: [1, 2])
        await drain()
        expect(
            live.panels.allSatisfy { $0.frozenImage == nil },
            "an old frozen result cannot replace live capture")
        let loupe = Chooser(.screenshot)
        let loupeRequest = ScreenshotCaptureEngine.requests.count
        loupe.loadLiveLoupeImages()
        await drain()
        loupe.select(.recording)
        await drain()
        ScreenshotCaptureEngine.complete(loupeRequest + 1, displays: [1, 2])
        await drain()
        ScreenshotCaptureEngine.complete(loupeRequest, displays: [1, 2])
        await drain()
        expect(
            loupe.panels.allSatisfy { $0.overlayView.loupeImage == nil },
            "a previous tool's delayed live loupe cannot replace the current source")

    }
}

extension ScreenshotRectangleDetection.WindowTarget {
    func crop(_ rect: CGRect, from image: ScreenshotSelectionRefreshContract.CGImage)
        -> ScreenshotSelectionRefreshContract.CGImage? {
        frame.contains(rect) ? image : nil
    }
}
