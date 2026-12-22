// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The capture surface: one borderless panel per screen, above everything,
/// where the user drags a region, clicks a window or confirms a full screen.
///
/// With freeze on (the default) every display is photographed first and the
/// panels show that still image while the area is chosen. With freeze off the
/// panels are transparent and pixels are captured at confirmation time.
///
/// More than one feature picks an area this way, so the surface says what the
/// area is for and only one session is ever on screen.
final class ScreenshotSelectionController {

    struct Capture {
        let image: CGImage
        /// Pixels per point of the source display, for 1x export math.
        let scale: CGFloat
        /// The captured area in Cocoa global coordinates.
        let anchorRect: CGRect
        var sourceFormat: MediaImageFormat = .png
    }

    /// What the caller wants out of the same gesture. The screenshot tool
    /// wants pixels; the recorder wants to know WHERE, and takes its own
    /// pixels afterwards, for as long as the person keeps recording.
    enum Mode {
        case image
        case geometry
        case color
    }

    enum Outcome {
        case captured(Capture)
        case confirmed(Capture)
        case region(RecorderSupport.Region)
        case scrollingRegion(RecorderSupport.Region)
        case color(NSColor)
        case cancelled
        case failed
    }

    private var panels: [ScreenshotOverlayPanel] = []

    var protectedWindowIDs: Set<CGWindowID> {
        Set(panels.compactMap { $0.windowNumber > 0 ? CGWindowID($0.windowNumber) : nil })
    }

    /// The overlays are part of the capture, so they stay excluded even when
    /// the session is not registered anywhere yet.
    private var captureExcludedWindowIDs: Set<CGWindowID> {
        otherProtectedWindowIDs().union(protectedWindowIDs)
    }
    private var keyMonitor: Any?
    private var globalKeyMonitor: Any?
    private var completion: ((Outcome) -> Void)?
    private var freeze: Bool
    private var includePointer: Bool
    private let showLastRegion: Bool
    private var hideVorssaintWindows: Bool
    private let otherProtectedWindowIDs: () -> Set<CGWindowID>
    private let baseMode: Mode
    private let supportsScrollingCapture: Bool
    private let screenCaptureOptions: ScreenCaptureSelectionOptions?
    private var capturePolicy: ScreenshotSupport.UnifiedCapturePolicy
    /// Bumped whenever the source is re-photographed, so a capture that a
    /// later tool change already replaced never reaches the panels.
    private var sourceGeneration = 0
    private var sourceRefreshPending = false
    /// Old pixels and window choices remain visible during refresh, but cannot
    /// be used by either pointer actions or keyboard confirmations.
    fileprivate var acceptsCaptureInput: Bool {
        !finished && !sourceRefreshPending
    }
    fileprivate let requiresDraggedRegion: Bool
    private var finished = false
    /// Read by the overlays so a late event finds a session that is over.
    fileprivate var isOver: Bool { finished }
    fileprivate var spaceIsDown = false
    fileprivate private(set) var selectionInProgress = false
    fileprivate func setSelectionInProgress(_ active: Bool) {
        let previous = selectionInProgress
        selectionInProgress = active
        panels.forEach {
            $0.overlayView.refreshGuideVisibility()
            $0.overlayView.refreshFullScreenControlVisibility()
        }
        if active != previous {
            screenCaptureOptions?.onSelectionProgressChange?(active)
        }
    }
    fileprivate var scrollingCaptureEnabled = false {
        didSet {
            panels.forEach {
                $0.overlayView.refreshCaptureGuide()
                $0.overlayView.refreshFullScreenControlVisibility()
                $0.overlayView.needsDisplay = true
            }
        }
    }
    fileprivate var offersScrollingCapture: Bool {
        supportsScrollingCapture && (activeTool == .screenshot || activeTool == .scrolling)
    }
    fileprivate var offersFullScreenCapture: Bool {
        acceptsCaptureInput && activeMode == .image
            && ScreenshotSupport.fullScreenCaptureControlIsAvailable(
                selectedTool: activeTool,
                standaloneScreenshot: screenCaptureOptions == nil,
                requiresDraggedRegion: requiresDraggedRegion,
                scrollingCaptureEnabled: scrollingCaptureEnabled)
    }
    fileprivate var acceptsWindowClick: Bool {
        acceptsCaptureInput && activeMode != .color && !requiresDraggedRegion
            && (!scrollingCaptureEnabled || activeTool == .scrolling)
    }
    fileprivate var isPickingColor: Bool { activeMode == .color }
    fileprivate var allowsSelectionConfirmation: Bool {
        activeTool == .screenshot && !scrollingCaptureEnabled
    }
    /// The panel `repeatLastRegion()` would act on, or nil when there is
    /// nothing to repeat: the guide hint and the action read the same
    /// property so the bar cannot promise a key that does nothing.
    private var repeatTargetPanel: ScreenshotOverlayPanel? {
        guard let last = Self.lastRegion else { return nil }
        return panels.first { $0.displayID == last.displayID }
    }
    fileprivate var offersRepeatLastRegion: Bool {
        ScreenshotSupport.offersRepeatLastRegion(
            isPickingColor: isPickingColor,
            storedRegionDisplayIsAvailable: repeatTargetPanel != nil)
    }
    fileprivate var loupeEnabled = false {
        didSet {
            panels.forEach {
                $0.overlayView.refreshCaptureGuide()
                $0.overlayView.refreshPointerState()
            }
        }
    }
    fileprivate var loupeZoom: CGFloat {
        didSet {
            UserDefaults.standard.set(Double(loupeZoom),
                                      forKey: DefaultsKey.screenshotLoupeLastZoom)
            panels.forEach { $0.overlayView.needsDisplay = true }
        }
    }
    fileprivate var currentPointerLocation: CGPoint?

    /// The last confirmed region, per display, so R repeats it instantly.
    private static var lastRegion: (displayID: CGDirectDisplayID, viewRect: CGRect)?

    /// True while a session owns the screen. Two surfaces at once would stack
    /// dim over dim and split the keyboard between them, so whichever feature
    /// asks second is turned away.
    private(set) static var isSessionOnScreen = false
    private static weak var activeSession: ScreenshotSelectionController?

    /// Step mode needs the physical wheel event immediately. Fast mode keeps
    /// the normal smooth-scroll packet train, which is what gives it its
    /// deliberately accelerated sweep through the zoom range.
    static func steppedLoupeNeedsRawWheel(optionPressed: Bool) -> Bool {
        guard activeSession?.loupeEnabled == true else { return false }
        return ScreenshotSupport.captureLoupeUsesSteppedZoom(
            steppedByDefault: UserDefaults.standard.bool(
                forKey: DefaultsKey.screenshotLoupeSteppedZoomByDefault),
            optionPressed: optionPressed)
    }

    static func isActiveLoupeWindow(_ windowNumber: Int) -> Bool {
        guard let session = activeSession, session.loupeEnabled else { return false }
        return session.panels.contains { $0.windowNumber == windowNumber }
    }

    private let strings = FeatureStrings.screenshot(L10n.shared.language)
    /// Named at the head of the hint bar so the surface never leaves the
    /// person guessing what the area they are about to pick is for.
    private let purpose: String?

    init(freeze: Bool,
         includePointer: Bool,
         showLastRegion: Bool,
         hideVorssaintWindows: Bool = true,
         protectedWindowIDs: @escaping () -> Set<CGWindowID> = { [] },
         purpose: String? = nil,
         mode: Mode = .image,
         supportsScrollingCapture: Bool = false,
         requiresDraggedRegion: Bool = false,
         screenCaptureOptions: ScreenCaptureSelectionOptions? = nil) {
        self.freeze = freeze
        self.includePointer = includePointer
        self.showLastRegion = showLastRegion
        self.hideVorssaintWindows = hideVorssaintWindows
        self.otherProtectedWindowIDs = protectedWindowIDs
        self.purpose = purpose
        self.baseMode = mode
        self.supportsScrollingCapture = supportsScrollingCapture
        self.requiresDraggedRegion = requiresDraggedRegion
        self.screenCaptureOptions = screenCaptureOptions
        self.scrollingCaptureEnabled = screenCaptureOptions?.selectedTool == .scrolling
        let defaults = UserDefaults.standard
        self.loupeZoom = ScreenshotSupport.captureLoupeInitialZoom(
            rememberLast: defaults.bool(forKey: DefaultsKey.screenshotLoupeRememberZoom),
            defaultZoom: CGFloat(defaults.double(forKey: DefaultsKey.screenshotLoupeDefaultZoom)),
            lastZoom: CGFloat(defaults.double(forKey: DefaultsKey.screenshotLoupeLastZoom)))
        self.capturePolicy = ScreenshotSupport.UnifiedCapturePolicy(
            freeze: freeze,
            includePointer: includePointer,
            hideVorssaintWindows: hideVorssaintWindows,
            keepsContentWindowsOut: hideVorssaintWindows
                || screenCaptureOptions?.selectedTool == .recording,
            usesGeometry: mode == .geometry)
        defaults.set(Double(loupeZoom), forKey: DefaultsKey.screenshotLoupeLastZoom)
    }

    private var activeTool: ScreenCaptureTool? { screenCaptureOptions?.selectedTool }

    fileprivate var activeMode: Mode {
        switch activeTool {
        case .recording, .scrolling: return .geometry
        case .color: return .color
        case .screenshot, .text, .qr: return .image
        case .none: return baseMode
        }
    }

    func begin(completion: @escaping (Outcome) -> Void) {
        Self.isSessionOnScreen = true
        Self.activeSession = self
        self.completion = completion
        screenCaptureOptions?.onSelectionChange = { [weak self] in
            self?.screenCaptureToolDidChange()
        }
        if freeze {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let images = await ScreenshotCaptureEngine.captureAllDisplays(
                    includePointer: self.includePointer,
                    hideVorssaintWindows: self.hideVorssaintWindows,
                    protectedWindowIDs: self.captureExcludedWindowIDs)
                guard !images.isEmpty else {
                    self.finish(.failed)
                    return
                }
                self.present(frozenImages: images)
            }
        } else {
            present(frozenImages: [:])
        }
    }

    private func present(frozenImages: [CGDirectDisplayID: CGImage]) {
        guard !finished else { return }
        let pickable = ScreenshotCaptureEngine.pickableWindows(
            hideVorssaintWindows: hideVorssaintWindows,
            protectedWindowIDs: captureExcludedWindowIDs)
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0

        for screen in NSScreen.screens {
            let displayID = screen.displayID
            if freeze, frozenImages[displayID] == nil { continue }
            let windows = Self.pickableWindows(pickable,
                                               on: screen.frame,
                                               mainScreenHeight: mainHeight)

            let panel = ScreenshotOverlayPanel(screen: screen,
                                               frozenImage: frozenImages[displayID],
                                               windows: windows,
                                               controller: self,
                                               strings: strings,
                                               purpose: purpose,
                                               screenCaptureOptions: screenCaptureOptions)
            if showLastRegion, let last = Self.lastRegion, last.displayID == displayID {
                panel.overlayView.ghostRect = last.viewRect
            }
            // Populate the retained backing store before a full-screen
            // opaque panel can expose its black background for one frame.
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.display()
            panels.append(panel)
        }
        guard !panels.isEmpty else {
            finish(.failed)
            return
        }
        // Each guide was built inside its panel's initializer, before that
        // panel joined `panels`, so the repeat hint could not see the display
        // holding the stored region yet.
        panels.forEach { $0.overlayView.refreshCaptureGuide() }
        screenCaptureOptions?.offersRepeatLastRegion = offersRepeatLastRegion
        installKeyMonitor()
        // Give key ownership to only one destination. Opening and immediately
        // resigning a full-screen key panel can flash the surrounding chrome.
        screenCaptureOptions?.onPresentationReady?()
        guard !finished else { return }
        panels.forEach { $0.orderFrontRegardless() }
        if screenCaptureOptions?.controlsInNotch != true { keyPanelUnderMouse()?.makeKey() }
        if isPickingColor
            || UserDefaults.standard.bool(forKey: DefaultsKey.screenshotLoupeStartsOn) {
            // Opt-in: the session opens with the magnifier already up,
            // instead of waiting for the Z toggle.
            toggleLoupe()
        }
        BackgroundCursor.setAllowed(true)
        NSCursor.crosshair.set()
    }

    private func screenCaptureToolDidChange() {
        if let activeTool {
            let defaults = UserDefaults.standard
            let nextPolicy = ScreenshotSupport.unifiedCapturePolicy(
                for: activeTool,
                screenshotFreeze: defaults.bool(forKey: DefaultsKey.screenshotFreeze),
                screenshotIncludePointer: defaults.bool(forKey: DefaultsKey.screenshotIncludePointer),
                screenshotHideVorssaintWindows: defaults.bool(
                    forKey: DefaultsKey.screenshotHideVorssaintWindows))
            if !nextPolicy.sharesSource(with: capturePolicy) {
                adoptCapturePolicy(nextPolicy)
            }
        }
        scrollingCaptureEnabled = activeTool == .scrolling
        loupeEnabled = isPickingColor
        screenCaptureOptions?.offersRepeatLastRegion = offersRepeatLastRegion
        if isPickingColor, !freeze { loadLiveLoupeImages() }
        panels.forEach { $0.overlayView.captureToolDidChange() }
        if selectionInProgress { setSelectionInProgress(false) }
    }

    /// The chooser stays on screen while the tool changes, so a tool that
    /// needs other pixels gets them behind the panels instead of taking the
    /// surface down and putting an identical one back up.
    private func adoptCapturePolicy(_ policy: ScreenshotSupport.UnifiedCapturePolicy) {
        capturePolicy = policy
        freeze = policy.freeze
        includePointer = policy.includePointer
        hideVorssaintWindows = policy.hideVorssaintWindows
        sourceRefreshPending = true
        sourceGeneration += 1
        let generation = sourceGeneration
        guard policy.freeze else {
            applySource(frozenImages: [:])
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let images = await ScreenshotCaptureEngine.captureAllDisplays(
                includePointer: policy.includePointer,
                hideVorssaintWindows: policy.hideVorssaintWindows,
                protectedWindowIDs: self.captureExcludedWindowIDs)
            guard !self.finished, self.sourceGeneration == generation else { return }
            self.applySource(frozenImages: images)
        }
    }

    /// All visible displays must belong to the current tool before selection
    /// resumes. A missing frame cannot safely fall back to the previous tool.
    private func applySource(frozenImages: [CGDirectDisplayID: CGImage]) {
        guard !freeze || panels.allSatisfy({ frozenImages[$0.displayID] != nil }) else {
            finish(.failed)
            return
        }
        let pickable = ScreenshotCaptureEngine.pickableWindows(
            hideVorssaintWindows: hideVorssaintWindows,
            protectedWindowIDs: captureExcludedWindowIDs)
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        for panel in panels {
            let image = freeze ? frozenImages[panel.displayID] : nil
            panel.update(frozenImage: image,
                         windows: Self.pickableWindows(pickable,
                                                       on: panel.screenFrame,
                                                       mainScreenHeight: mainHeight))
        }
        sourceRefreshPending = false
        panels.forEach {
            $0.overlayView.refreshPointerState()
            $0.overlayView.refreshFullScreenControlVisibility()
        }
    }

    func placeFullScreenControlBelowNotch(screenFrame: CGRect, surfaceHeight: CGFloat) {
        for panel in panels {
            panel.overlayView.setNotchCaptureControlsHeight(
                panel.screenFrame == screenFrame ? surfaceHeight : nil)
        }
    }

    private static func pickableWindows(_ entries: [(id: CGWindowID, bounds: CGRect)],
                                        on screenFrame: CGRect,
                                        mainScreenHeight: CGFloat)
        -> [ScreenshotSupport.PickableWindow] {
        entries.map { entry -> ScreenshotSupport.PickableWindow in
            let cocoa = ScreenshotSupport.cocoaRect(fromWindowServer: entry.bounds,
                                                    mainScreenHeight: mainScreenHeight)
            let viewRect = ScreenshotSupport.flippedViewRect(fromCocoa: cocoa,
                                                             screenFrame: screenFrame)
            return ScreenshotSupport.PickableWindow(windowID: entry.id, frame: viewRect)
        }.filter { $0.frame.intersects(CGRect(origin: .zero, size: screenFrame.size)) }
    }

    /// Live selection stays transparent, but the loupe still needs source
    /// pixels. Capture them once after the overlays exist; ScreenCaptureKit
    /// excludes this app's own panels, so the screen itself remains live.
    private func loadLiveLoupeImages() {
        let generation = sourceGeneration
        let hideWindows = hideVorssaintWindows
        let excludedIDs = captureExcludedWindowIDs
        Task { @MainActor [weak self] in
            let images = await ScreenshotCaptureEngine.captureAllDisplays(
                includePointer: false,
                hideVorssaintWindows: hideWindows,
                protectedWindowIDs: excludedIDs)
            guard let self, !self.finished, self.sourceGeneration == generation else { return }
            for panel in self.panels {
                panel.overlayView.updateLoupeImage(images[panel.displayID])
            }
        }
    }

    // MARK: - Keyboard

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            let inNotch = self.screenCaptureOptions?.controlsInNotch == true
                && event.window === NotchService.shared.presentationWindow
            guard event.window is ScreenshotOverlayPanel || inNotch else { return event }
            if inNotch {
                guard event.window?.attachedSheet == nil, !(event.window?.firstResponder is NSText),
                      !ShortcutCapture.isCapturing else { return event }
                let movesSelection = event.keyCode == UInt16(kVK_Space)
                    && (self.spaceIsDown || self.panelUnderMouse()?.overlayView.isDragging == true)
                if self.screenCaptureOptions?.hasFocusedControl == true,
                   event.keyCode != UInt16(kVK_Escape), !movesSelection { return event }
            }
            if event.type == .keyUp {
                guard event.keyCode == UInt16(kVK_Space), self.spaceIsDown else { return event }
                self.spaceIsDown = false
                return nil
            }
            // Confirm text field is up: digits / Z / S / tool bindings must type
            // into the field (WeChat / CleanShot). Only Esc and Return are ours.
            // The shared field editor is often not a descendant of NSTextField,
            // so gate on the field's presence, not firstResponder ancestry.
            if self.isEditingInlineConfirmText {
                switch Int(event.keyCode) {
                case kVK_Escape, kVK_Return, kVK_ANSI_KeypadEnter:
                    _ = self.commitInlineTextEditingIfNeeded()
                    return nil
                default:
                    return event
                }
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            switch Int(event.keyCode) {
            case kVK_Escape:
                if self.commitInlineTextEditingIfNeeded() { break }
                self.finish(.cancelled)
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if self.commitInlineTextEditingIfNeeded() { break }
                self.confirmSelectionWithKeyboard()
            case kVK_ANSI_Z where flags.contains(.command)
                  && !flags.contains(.option) && !flags.contains(.control):
                // Annotation undo/redo while confirming (Flameshot / CleanShot).
                // Leave the event alone when the text field is editing so macOS
                // can undo typing inside the field.
                if self.handleInlineAnnotateUndoRedo(redo: flags.contains(.shift)) {
                    break
                }
                return event
            case kVK_ANSI_C where flags.contains(.command)
                  && !flags.contains(.option) && !flags.contains(.control) && !flags.contains(.shift):
                if self.copyInlineOCRSelectionIfNeeded() { break }
                return event
            case kVK_Delete, kVK_ForwardDelete:
                // Delete the selected mark without walking the undo stack
                // (editor Delete). Ignored while typing in the text field.
                if self.handleInlineDeleteSelected() { break }
                return event
            case kVK_Space:
                if let panel = self.panelUnderMouse(), panel.overlayView.isDragging {
                    // Holding Space moves the in-progress selection.
                    self.spaceIsDown = true
                } else { return event }
            case _ where Self.isRepeatRegionKey(event):
                self.repeatLastRegion()
            case _ where self.selectInlineAnnotateTool(for: event):
                break
            case _ where self.selectCaptureTool(for: event):
                break
            case _ where Self.isScrollingCaptureKey(event):
                self.toggleScrollingCapture()
            case _ where Self.isLoupeKey(event):
                self.toggleLoupe()
            case _ where Self.isCopyColorKey(event):
                guard self.loupeAcceptsKeyboardActions else { return event }
                self.copyLoupeColor()
            case _ where Self.isNudgeKey(event):
                guard self.loupeAcceptsKeyboardActions else { return event }
                self.nudgePointer(keyCode: Int(event.keyCode),
                                  fast: event.modifierFlags.contains(.shift))
            default:
                return event
            }
            return nil
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == UInt16(kVK_Escape) else { return }
            guard let self, !self.isEditingInlineConfirmText else { return }
            self.finish(.cancelled)
        }
    }

    private func selectCaptureTool(for event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              let tool = ScreenCaptureTool.matchingShortcut(event.charactersIgnoringModifiers),
              let screenCaptureOptions,
              screenCaptureOptions.availableTools.contains(tool)
        else { return false }
        screenCaptureOptions.select(tool)
        return true
    }

    /// While the confirm overlay is adjusting, digit / custom bindings select
    /// editor annotate tools — the same mapping the screenshot editor uses —
    /// instead of switching capture modes (1–4).
    private func selectInlineAnnotateTool(for event: NSEvent) -> Bool {
        guard let panel = panels.first(where: { $0.overlayView.isAdjustingSelection })
        else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let enabled = UserDefaults.standard.bool(forKey: DefaultsKey.screenshotToolShortcutsEnabled)
        let number = event.characters?.first.flatMap { Int(String($0)) }
        // Digits follow the slim confirm strip (pen/arrow/rect/ellipse/mosaic/text),
        // not the full editor rail order.
        if enabled, let number, (1...ScreenshotSupport.Tool.confirmAnnotateTools.count).contains(number) {
            let tool = ScreenshotSupport.Tool.confirmAnnotateTools[number - 1]
            return panel.overlayView.applyInlineAnnotateTool(tool)
        }
        let orderRaw = UserDefaults.standard.string(forKey: DefaultsKey.screenshotToolOrder)
        let bindingsRaw = UserDefaults.standard.string(forKey: DefaultsKey.screenshotToolShortcuts)
        guard let tool = ScreenshotSupport.Tool.shortcutTool(
            keyCode: Int64(event.keyCode),
            modifiers: GlobalShortcutModifiers(eventFlags: flags),
            number: nil,
            orderRaw: orderRaw,
            bindingsRaw: bindingsRaw,
            enabled: enabled,
            capsLockOn: flags.contains(.capsLock)),
              ScreenshotSupport.Tool.confirmAnnotateTools.contains(tool)
        else { return false }
        return panel.overlayView.applyInlineAnnotateTool(tool)
    }

    /// Commits in-progress confirm-overlay text editing, if any.
    private func commitInlineTextEditingIfNeeded() -> Bool {
        panels.contains { $0.overlayView.commitInlineTextEditingIfNeeded() }
    }

    /// True while any confirm overlay hosts its text field (typing session).
    private var isEditingInlineConfirmText: Bool {
        panels.contains { $0.overlayView.isEditingConfirmText }
    }

    /// Cmd+Z / Cmd+Shift+Z while the confirm overlay owns the session.
    private func handleInlineAnnotateUndoRedo(redo: Bool) -> Bool {
        guard let panel = panels.first(where: { $0.overlayView.isAdjustingSelection })
        else { return false }
        if panel.overlayView.isEditingConfirmText { return false }
        return panel.overlayView.performInlineUndoRedo(redo: redo)
    }

    /// Delete / ForwardDelete removes the selected annotation on the confirm
    /// surface (same as the editor), so one mark can go without undoing others.
    private func handleInlineDeleteSelected() -> Bool {
        guard let panel = panels.first(where: { $0.overlayView.isAdjustingSelection })
        else { return false }
        if panel.overlayView.isEditingConfirmText { return false }
        return panel.overlayView.performInlineDeleteSelected()
    }

    /// Cmd+C copies a narrowed OCR word selection on the confirm surface.
    private func copyInlineOCRSelectionIfNeeded() -> Bool {
        panels.contains { $0.overlayView.copyInlineOCRSelectionIfNeeded() }
    }

    /// The loupe toggle follows the typed character, with the physical slot
    /// as a fallback: the Z key sits elsewhere on some keyboard layouts and
    /// the localized hints promise the letter itself.
    private static func isLoupeKey(_ event: NSEvent) -> Bool {
        matchesShortcutKey(event, character: "z", physicalKeyCode: kVK_ANSI_Z)
    }

    private static func isScrollingCaptureKey(_ event: NSEvent) -> Bool {
        matchesShortcutKey(event, character: "s", physicalKeyCode: kVK_ANSI_S)
    }

    private static func isRepeatRegionKey(_ event: NSEvent) -> Bool {
        matchesShortcutKey(event, character: "r", physicalKeyCode: kVK_ANSI_R)
    }

    private func toggleScrollingCapture() {
        guard offersScrollingCapture else { return }
        if let screenCaptureOptions, screenCaptureOptions.availableTools.contains(.scrolling) {
            screenCaptureOptions.select(scrollingCaptureEnabled ? .screenshot : .scrolling)
        } else {
            // A screenshot shortcut used over a recording has a single-tool
            // chooser. S still toggles its original region-only capture.
            scrollingCaptureEnabled.toggle()
        }
        panels.forEach { $0.overlayView.refreshPointerState() }
    }

    private func toggleLoupe() {
        loupeEnabled.toggle()
        // Live mode has no frozen shot to sample. Pixels are fetched only
        // when the loupe actually turns on, and fresh each time, so it
        // magnifies what is on screen now instead of the session's opening
        // frame and idle sessions never pay for a capture.
        if loupeEnabled, !freeze {
            loadLiveLoupeImages()
        }
    }

    fileprivate func adjustLoupeZoom(by scrollDelta: CGFloat,
                                     stepped: Bool,
                                     isContinuous: Bool) {
        loupeZoom = stepped
            ? ScreenshotSupport.captureLoupeSteppedZoom(loupeZoom, adjustedBy: scrollDelta)
            : ScreenshotSupport.captureLoupeFastZoom(loupeZoom, adjustedBy: scrollDelta,
                                                     isContinuous: isContinuous)
    }

    /// C copies the color under the pointer in the configured picker format
    /// without ending the session, so a whole palette can be read off one
    /// frozen screen. Only meaningful while the loupe shows which pixel.
    private static func isCopyColorKey(_ event: NSEvent) -> Bool {
        matchesShortcutKey(event, character: "c", physicalKeyCode: kVK_ANSI_C)
    }

    /// Accept either the character promised by the shortcut hint or its
    /// physical ANSI key. The latter keeps shortcuts reachable on layouts
    /// whose printable character is non-Latin.
    private static func matchesShortcutKey(_ event: NSEvent,
                                           character: String,
                                           physicalKeyCode: Int) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty
        else { return false }
        return event.charactersIgnoringModifiers?.lowercased() == character
            || Int(event.keyCode) == physicalKeyCode
    }

    private static func isNudgeKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty
        else { return false }
        return [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow]
            .contains(Int(event.keyCode))
    }

    private var loupeAcceptsKeyboardActions: Bool {
        acceptsCaptureInput && loupeEnabled && !panels.contains(where: { $0.overlayView.isDragging })
    }

    private func copyLoupeColor() {
        guard loupeAcceptsKeyboardActions else { return }
        // The readout, ring and copy all sample the same loupe image. In live
        // selection that image is the snapshot loaded when the loupe opens;
        // toggling Z refreshes it without letting C copy a different frame
        // from the one currently drawn.
        panelUnderMouse()?.overlayView.copyLoupeColorUnderPointer()
    }

    /// Arrow keys nudge the pointer by exactly one device pixel (ten with
    /// Shift) while the loupe is up and no drag is in flight; nudging under
    /// a held button would resize the selection behind the person's back.
    /// The pointer may cross onto a neighbouring display; only when no
    /// display contains the target does it stop at the current edge.
    /// Warping generates no mouse event, so the overlays are refreshed by
    /// hand with the position just warped to.
    private func nudgePointer(keyCode: Int, fast: Bool) {
        guard loupeAcceptsKeyboardActions else { return }
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        switch keyCode {
        case kVK_LeftArrow: dx = -1
        case kVK_RightArrow: dx = 1
        case kVK_UpArrow: dy = 1
        case kVK_DownArrow: dy = -1
        default: return
        }
        let location = currentPointerLocation ?? NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(location, $0.frame, false) })
            ?? NSScreen.withMouse else { return }
        let delta = ScreenshotSupport.captureLoupeNudge(dx: dx,
                                                        dy: dy,
                                                        fast: fast,
                                                        scale: screen.backingScaleFactor)
        var target = CGPoint(x: location.x + delta.x, y: location.y + delta.y)
        if !NSScreen.screens.contains(where: { NSMouseInRect(target, $0.frame, false) }) {
            // The pointer spans [minX, maxX) x (minY, maxY], as NSMouseInRect counts it.
            let frame = screen.frame
            let pixel = 1 / max(screen.backingScaleFactor, 1)
            target = CGPoint(
                x: min(max(target.x, frame.minX), frame.maxX - pixel),
                y: min(max(target.y, frame.minY + pixel), frame.maxY))
        }
        currentPointerLocation = target
        let mainHeight = NSScreen.withMenuBar?.frame.height ?? 0
        CGWarpMouseCursorPosition(CGPoint(x: target.x, y: mainHeight - target.y))
        panels.forEach { $0.overlayView.refreshPointerState(mouseLocation: target) }
    }

    private func panelUnderMouse() -> ScreenshotOverlayPanel? {
        let location = currentPointerLocation ?? NSEvent.mouseLocation
        return panels.first { NSMouseInRect(location, $0.screenFrame, false) } ?? panels.first
    }

    private func keyPanelUnderMouse() -> ScreenshotOverlayPanel? {
        panelUnderMouse()
    }

    // MARK: - Confirmations (called by the views)

    private func confirmSelectionWithKeyboard() {
        if isPickingColor {
            guard acceptsCaptureInput, !panels.contains(where: { $0.overlayView.isDragging }),
                  let panel = panelUnderMouse() else { return }
            let location = currentPointerLocation ?? NSEvent.mouseLocation
            let point = CGPoint(x: location.x - panel.screenFrame.minX,
                                y: panel.screenFrame.maxY - location.y)
            confirmColor(at: point, on: panel)
        } else if let panel = panelUnderMouse(),
                  panel.overlayView.confirmAdjustingSelectionIfNeeded() {
            return
        } else if acceptsWindowClick {
            captureFullDisplayUnderMouse()
        }
    }

    /// The surfaces stop answering the pointer the instant a picture starts
    /// being taken. They are either about to leave the screen or already gone,
    /// and the rest of the gesture must not begin a second capture.
    private func markCapturePending() {
        panels.forEach { $0.overlayView.isCapturePending = true }
    }

    /// The picked area as the recorder needs it: whole even pixels of the
    /// source display, plus the same area in Cocoa points so a panel can be
    /// anchored to it. The point rectangle is derived from the SNAPPED pixels,
    /// so what gets recorded and what the person was shown never disagree.
    private func region(fromView viewRect: CGRect,
                        on panel: ScreenshotOverlayPanel,
                        windowID: CGWindowID?) -> RecorderSupport.Region {
        let displayPixels = CGRect(origin: .zero, size: panel.pixelSize)
        let raw = ScreenshotSupport.imagePixelRect(fromView: viewRect,
                                                   viewSize: panel.screenFrame.size,
                                                   imageSize: panel.pixelSize)
        let snapped = RecorderSupport.snappedPixelRect(raw, in: displayPixels)
        let scale = panel.pixelScale > 0 ? panel.pixelScale : 1
        let snappedView = CGRect(x: snapped.origin.x / scale,
                                 y: snapped.origin.y / scale,
                                 width: snapped.width / scale,
                                 height: snapped.height / scale)
        return RecorderSupport.Region(
            displayID: panel.displayID,
            windowID: windowID,
            pixelRect: snapped,
            anchorRect: ScreenshotSupport.cocoaRect(fromFlippedView: snappedView,
                                                    screenFrame: panel.screenFrame),
            scale: scale)
    }

    fileprivate func confirmRegion(_ viewRect: CGRect,
                                   on panel: ScreenshotOverlayPanel,
                                   annotatedImage: CGImage? = nil,
                                   completesSelection: Bool = false) {
        guard acceptsCaptureInput, activeMode != .color,
              viewRect.width >= 1, viewRect.height >= 1 else { return }
        markCapturePending()
        Self.lastRegion = (panel.displayID, viewRect)
        if scrollingCaptureEnabled {
            finish(.scrollingRegion(region(fromView: viewRect, on: panel, windowID: nil)))
            return
        }
        if activeMode == .geometry {
            finish(.region(region(fromView: viewRect, on: panel, windowID: nil)))
            return
        }
        let anchor = ScreenshotSupport.cocoaRect(fromFlippedView: viewRect,
                                                 screenFrame: panel.screenFrame)
        if let annotatedImage {
            finish(.confirmed(Capture(image: annotatedImage, scale: panel.pixelScale,
                                      anchorRect: anchor)))
        } else if panel.frozenImage != nil {
            finishFrozenCrop(at: viewRect, on: panel, completesSelection: completesSelection)
        } else {
            captureLive(displayID: panel.displayID,
                        pixelRect: ScreenshotSupport.imagePixelRect(
                            fromView: viewRect,
                            viewSize: panel.screenFrame.size,
                            imageSize: panel.pixelSize),
                        scale: panel.pixelScale,
                        anchorRect: anchor,
                        completesSelection: completesSelection)
        }
    }

    /// A dragged rectangle selects everything visible in that part of the still.
    private func finishFrozenCrop(at viewRect: CGRect, on panel: ScreenshotOverlayPanel,
                                  completesSelection: Bool) {
        guard let frozen = panel.frozenImage,
              let cropped = frozen.cropping(to: ScreenshotSupport.imagePixelRect(
                  fromView: viewRect,
                  viewSize: panel.screenFrame.size,
                  imageSize: panel.frozenImageSize ?? panel.pixelSize)) else {
            finish(.failed)
            return
        }
        let capture = Capture(image: cropped, scale: panel.pixelScale,
                              anchorRect: ScreenshotSupport.cocoaRect(
                                  fromFlippedView: viewRect, screenFrame: panel.screenFrame))
        finish(completesSelection ? .confirmed(capture) : .captured(capture))
    }

    fileprivate func confirmWindow(_ windowID: CGWindowID,
                                   frame: CGRect,
                                   on panel: ScreenshotOverlayPanel) {
        guard acceptsCaptureInput, activeMode != .color else { return }
        markCapturePending()
        if scrollingCaptureEnabled {
            finish(.scrollingRegion(region(fromView: frame, on: panel, windowID: windowID)))
            return
        }
        if activeMode == .geometry {
            finish(.region(region(fromView: frame, on: panel, windowID: windowID)))
            return
        }
        // The desktop still may contain another app over the target or only
        // one display's slice. Retire the opaque chooser so a video producer
        // can resume drawing, then capture only the selected window(s).
        let wasFrozen = panel.frozenImage != nil
        if wasFrozen { retirePanels() }
        Task { @MainActor [weak self] in
            guard let self else { return }
            // A composite with an attached dialog may be captured at another
            // display's scale than this panel's; record the one it has.
            guard let capture = await ScreenshotCaptureEngine.captureWindow(
                windowID, scale: panel.pixelScale, preferComposited: wasFrozen) else {
                self.finish(.failed)
                return
            }
            self.finish(.captured(Capture(
                image: capture.image,
                scale: capture.scale,
                anchorRect: ScreenshotSupport.cocoaRect(
                    fromFlippedView: frame,
                    screenFrame: panel.screenFrame))))
        }
    }

    private func captureFullDisplayUnderMouse() {
        guard acceptsCaptureInput, activeMode != .color else { return }
        guard let panel = panelUnderMouse() else { return }
        captureFullDisplay(on: panel)
    }

    fileprivate func captureFullScreenFromControl(on panel: ScreenshotOverlayPanel) {
        guard offersFullScreenCapture else { return }
        captureFullDisplay(on: panel)
    }

    private func captureFullDisplay(on panel: ScreenshotOverlayPanel) {
        markCapturePending()
        if activeMode == .geometry {
            let whole = CGRect(origin: .zero, size: panel.screenFrame.size)
            let selected = region(fromView: whole, on: panel, windowID: nil)
            finish(scrollingCaptureEnabled ? .scrollingRegion(selected) : .region(selected))
            return
        }
        if let frozen = panel.frozenImage {
            finish(.captured(Capture(image: frozen,
                                     scale: panel.pixelScale,
                                     anchorRect: panel.screenFrame)))
        } else {
            captureLive(displayID: panel.displayID,
                        pixelRect: nil,
                        scale: panel.pixelScale,
                        anchorRect: panel.screenFrame)
        }
    }

    private func repeatLastRegion() {
        guard offersRepeatLastRegion,
              let last = Self.lastRegion,
              let panel = repeatTargetPanel
        else { return }
        confirmRegion(last.viewRect, on: panel)
    }

    fileprivate func confirmColor(at viewPoint: CGPoint, on panel: ScreenshotOverlayPanel) {
        guard acceptsCaptureInput, activeMode == .color,
              let image = panel.frozenImage ?? panel.overlayView.loupeImage else { return }
        let point = ScreenshotSupport.imagePixelPoint(
            fromView: viewPoint,
            viewSize: panel.screenFrame.size,
            imageSize: CGSize(width: image.width, height: image.height))
        let x = min(max(Int(point.x.rounded(.down)), 0), image.width - 1)
        let y = min(max(Int(point.y.rounded(.down)), 0), image.height - 1)
        guard let color = QuickToolsSupport.sampledColor(in: image, x: x, y: y)
        else {
            finish(.failed)
            return
        }
        markCapturePending()
        finish(.color(color))
    }

    /// Live-mode confirmation: the panels leave the screen, the display is
    /// photographed, and only then does the session end. The brief hide is
    /// what the capture must not contain.
    private func captureLive(displayID: CGDirectDisplayID,
                             pixelRect: CGRect?,
                             scale: CGFloat,
                             anchorRect: CGRect,
                             completesSelection: Bool = false) {
        retirePanels()
        Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard var image = await ScreenshotCaptureEngine.captureDisplay(
                displayID,
                includePointer: self.includePointer,
                hideVorssaintWindows: self.hideVorssaintWindows,
                protectedWindowIDs: self.captureExcludedWindowIDs)
            else {
                self.finish(.failed)
                return
            }
            if let pixelRect {
                let clamped = ScreenshotSupport.clamp(
                    pixelRect,
                    to: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                guard let cropped = image.cropping(to: clamped) else {
                    self.finish(.failed)
                    return
                }
                image = cropped
            }
            let capture = Capture(image: image,
                                  scale: scale,
                                  anchorRect: anchorRect)
            self.finish(completesSelection ? .confirmed(capture) : .captured(capture))
        }
    }

    func cancel() {
        finish(.cancelled)
    }

    /// A panel takes every press until its window is really gone, and AppKit
    /// fades it out after `orderOut`, so a quick click or the first scroll
    /// after a capture landed on the leaving panel. A session never shows its
    /// panels again, so they let go of the mouse first. Set alone, the flag
    /// reaches the window server only with the next commit, too late for a
    /// panel already fading, so the flush sends it before the panels leave.
    private func retirePanels() {
        panels.forEach { $0.ignoresMouseEvents = true }
        CATransaction.flush()
        panels.forEach { $0.orderOut(nil) }
    }

    deinit {
        // A session that goes away without ending would otherwise leave the
        // screen marked as taken and every capture feature dead until the app
        // is restarted. The wrong flag is always the one that lets a capture
        // start, never the one that blocks it.
        if !finished {
            Self.isSessionOnScreen = false
            if Self.activeSession === self { Self.activeSession = nil }
        }
    }

    private func finish(_ outcome: Outcome) {
        guard !finished else { return }
        finished = true
        Self.isSessionOnScreen = false
        if Self.activeSession === self { Self.activeSession = nil }
        screenCaptureOptions?.onSelectionChange = nil
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }
        // A gesture can still have events on the way, so the surfaces are made
        // inert before they leave the screen: whatever arrives after this
        // point finds nothing left to act on.
        markCapturePending()
        retirePanels()
        panels.removeAll()
        NSCursor.arrow.set()
        BackgroundCursor.setAllowed(false)
        let completion = completion
        self.completion = nil
        completion?(outcome)
    }
}

// MARK: - Cursor

/// The window server ignores cursor changes from an app in the background,
/// and the capture panels keep the app there, so the crosshair the surface
/// asked for never appeared (measured on macOS 27). The connection property
/// lifts that only while a session is up. Resolved at runtime, so a macOS
/// that drops it degrades to the arrow pointer as before.
private enum BackgroundCursor {
    private typealias ConnectionID = UInt32
    private typealias SetPropertyFunction =
        @convention(c) (ConnectionID, ConnectionID, CFString, CFTypeRef) -> CGError

    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2) /* RTLD_DEFAULT */, name)
    }

    private static let connection: ConnectionID = {
        typealias Function = @convention(c) () -> ConnectionID
        guard let symbol = symbol("CGSMainConnectionID") else { return 0 }
        return unsafeBitCast(symbol, to: Function.self)()
    }()

    private static let setProperty: SetPropertyFunction? = {
        guard let symbol = symbol("CGSSetConnectionProperty") else { return nil }
        return unsafeBitCast(symbol, to: SetPropertyFunction.self)
    }()

    static func setAllowed(_ allowed: Bool) {
        guard connection != 0, let setProperty else { return }
        _ = setProperty(connection, connection, "SetsCursorInBackground" as CFString,
                        allowed ? kCFBooleanTrue : kCFBooleanFalse)
    }
}

// MARK: - Panel

/// Full-screen borderless panel for one display. Never activates the app;
/// becomes key only so Esc and friends arrive.
private final class ScreenshotOverlayPanel: OverlayPanel {
    let screenFrame: CGRect
    let displayID: CGDirectDisplayID
    /// Height reserved by macOS chrome at the top of this display. The
    /// full-screen action stays below it even when there is no notch surface.
    let topChromeHeight: CGFloat
    private(set) var frozenImage: CGImage?
    let pixelScale: CGFloat
    private(set) var overlayViewStorage: ScreenshotOverlayView!
    private var backdropView: NSImageView!

    var overlayView: ScreenshotOverlayView { overlayViewStorage }

    var frozenImageSize: CGSize? {
        frozenImage.map { CGSize(width: $0.width, height: $0.height) }
    }

    /// Display size in pixels, for live-mode crop math.
    var pixelSize: CGSize {
        CGSize(width: screenFrame.width * pixelScale, height: screenFrame.height * pixelScale)
    }

    init(screen: NSScreen,
         frozenImage: CGImage?,
         windows: [ScreenshotSupport.PickableWindow],
         controller: ScreenshotSelectionController,
         strings: ScreenshotFeatureStrings,
         purpose: String?,
         screenCaptureOptions: ScreenCaptureSelectionOptions?) {
        screenFrame = screen.frame
        displayID = screen.displayID
        topChromeHeight = max(screen.safeAreaInsets.top,
                              screen.frame.maxY - screen.visibleFrame.maxY)
        self.frozenImage = frozenImage
        pixelScale = screen.backingScaleFactor
        super.init(contentRect: screen.frame,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isReleasedWhenClosed = false
        isOpaque = frozenImage != nil
        backgroundColor = frozenImage == nil ? .clear : .black
        hasShadow = false
        // A frame change on this visible shielding window is scaled by the
        // window server around the window's centre. The dim, and the still
        // under it, then sit inside the display for a fraction of a second
        // instead of covering its width and height.
        animationBehavior = .none
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        // Live, the panel is clear, and with the controls in Dynamic Island it
        // draws nothing over the desktop until a drag starts. Left at its
        // default, a window hands a press on a fully transparent pixel to
        // whatever is under it, so the desktop took the drag instead of the
        // selection (#3005). Set explicitly, the panel takes every press.
        ignoresMouseEvents = false

        // The frozen still sits in its own view UNDER the chrome: a backing
        // layer configured before the view joins a window can lose its
        // contents, and the chrome's dim must paint over the image anyway.
        let container = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        let imageView = NSImageView(frame: container.bounds)
        imageView.image = frozenImage.map { NSImage(cgImage: $0, size: screen.frame.size) }
        imageView.imageScaling = .scaleAxesIndependently
        imageView.autoresizingMask = [.width, .height]
        container.addSubview(imageView)
        backdropView = imageView
        let view = ScreenshotOverlayView(frame: CGRect(origin: .zero, size: screen.frame.size),
                                         frozenImage: frozenImage,
                                         loupeImage: frozenImage,
                                         windows: windows,
                                         controller: controller,
                                         panel: self,
                                         strings: strings,
                                         purpose: purpose,
                                         screenCaptureOptions: screenCaptureOptions)
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
        overlayViewStorage = view
        container.autoresizingMask = [.width, .height]
        contentView = container
    }

    /// Tool chrome lives in hosting views whose ideal size is a small bar.
    /// Accepting that size pulls this window in from every edge.
    override func setFrame(_ frameRect: NSRect, display displayFlag: Bool) {
        super.setFrame(Self.frameCoveringScreen(screenFrame, insteadOf: frameRect), display: displayFlag)
    }

    private static func frameCoveringScreen(_ screen: NSRect, insteadOf requested: NSRect) -> NSRect {
        guard !screen.isEmpty else { return requested }
        let drifted = abs(requested.width - screen.width) > 1
            || abs(requested.height - screen.height) > 1
            || abs(requested.minX - screen.minX) > 1
            || abs(requested.minY - screen.minY) > 1
        return drifted ? screen : requested
    }

    /// New pixels for a tool that needs its own photograph, without the
    /// panel ever leaving the screen.
    func update(frozenImage: CGImage?, windows: [ScreenshotSupport.PickableWindow]) {
        self.frozenImage = frozenImage
        isOpaque = frozenImage != nil
        backgroundColor = frozenImage == nil ? .clear : .black
        backdropView.image = frozenImage.map { NSImage(cgImage: $0, size: screenFrame.size) }
        overlayView.update(frozenImage: frozenImage, windows: windows)
    }

    override var canBecomeKey: Bool { true }
}

// MARK: - View

/// Draws the frozen background, the dim, the selection, window highlights
/// and the magnifier; owns all mouse interaction. Flipped so
/// geometry matches image pixels (top-left origin) with no sign juggling.
private final class ScreenshotOverlayView: NSView {
    private var pointerHasMoved = false
    private var frozenImage: CGImage?
    fileprivate var loupeImage: CGImage?
    private var windows: [ScreenshotSupport.PickableWindow]
    /// Both are held weakly on purpose. The session hands its result over
    /// after the panels leave the screen, so the controller is already gone
    /// while the window server still delivers the tail of a gesture here.
    private weak var controller: ScreenshotSelectionController?
    private weak var panel: ScreenshotOverlayPanel?
    private let strings: ScreenshotFeatureStrings
    private let purpose: String?
    private let screenCaptureOptions: ScreenCaptureSelectionOptions?
    private let guideHost: PassThroughHostingView<CaptureGuideView>
    private let fullScreenHost: PassThroughHostingView<FullScreenCaptureButton>
    private var notchCaptureControlsHeight: CGFloat?
    private var fullScreenControlHovered = false
    private var deferredNotchCaptureControlsHeight: CGFloat?
    private var hasDeferredNotchCaptureControlsHeight = false

    private var dragOrigin: CGPoint?
    private var lastDragPoint: CGPoint = .zero
    private var selection: CGRect = .zero
    /// Preference-gated pause after a region drag: handles + toolbar stay until confirm.
    private var isAdjusting = false
    /// Shared editor model hosted on the selection surface (WeChat-style annotate).
    private var inlineSession: ScreenshotConfirmInlineSession?
    private var toolbarHost: PassThroughHostingView<ScreenshotConfirmToolbar>?
    /// AppKit field so Return/commit reads `stringValue` synchronously (SwiftUI
    /// bindings lagged behind the local key monitor and dropped the draft).
    private var confirmTextField: NSTextField?
    private var editingTextAnnotationID: UUID?
    /// After the first mark, crop handles stay locked until the person unlocks
    /// (Shottr / CleanShot). Cleared when annotations go empty.
    private var selectionUnlocked = false
    /// True while a drawing tool owns the drag inside the selection.
    private var annotationDragActive = false
    /// Which grip is being dragged while adjusting; nil means moving the whole rect.
    private var activeHandle: ScreenshotSupport.Handle?
    private var adjustBaseRect: CGRect = .zero
    private var adjustPointerAnchor: CGPoint = .zero
    private var hoverPoint: CGPoint = .zero
    private var pointerIsInside = false
    private var hoveredWindow: ScreenshotSupport.PickableWindow?
    private let highlightWindows = UserDefaults.standard.bool(forKey: DefaultsKey.screenshotHighlightWindows)
    /// The value just copied with C, shown briefly in the loupe's info bar
    /// because the regular HUD sits under these shielding-level panels.
    private var copiedValue: String?
    private var copiedValueReset: DispatchWorkItem?
    /// In-overlay toast for OCR (QuickToolHUD sits under shielding panels).
    private var confirmFeedback: String?
    private var confirmFeedbackReset: DispatchWorkItem?
    var ghostRect: CGRect?
    var isCapturePending = false {
        didSet {
            refreshGuideVisibility()
            refreshFullScreenControlVisibility()
            needsDisplay = true
        }
    }

    var isDragging: Bool { dragOrigin != nil }

    fileprivate var isAdjustingSelection: Bool { isAdjusting }

    /// Digit / custom bindings while handles + toolbar are showing.
    fileprivate func applyInlineAnnotateTool(_ tool: ScreenshotSupport.Tool) -> Bool {
        guard isAdjusting, let session = inlineSession,
              ScreenshotSupport.Tool.confirmAnnotateTools.contains(tool)
        else { return false }
        session.model.tool = tool
        layoutConfirmToolbar()
        layoutConfirmTextEditor()
        needsDisplay = true
        return true
    }

    /// Returns true when an inline text draft was committed (caller should not
    /// treat Esc/Return as cancel/complete).
    fileprivate func commitInlineTextEditingIfNeeded() -> Bool {
        guard let session = inlineSession, let id = session.model.editingTextID else {
            return false
        }
        if let confirmTextField {
            session.model.editingText = confirmTextField.stringValue
        }
        session.model.commitText(id)
        removeConfirmTextEditor()
        layoutConfirmToolbar()
        needsDisplay = true
        return true
    }

    /// The confirm text field exists only while a label is being typed. Do not
    /// require firstResponder ancestry: AppKit's shared field editor often
    /// sits on the window, not as a descendant of the NSTextField, which made
    /// shortcut gating miss and digits switch tools mid-typing.
    fileprivate var isEditingConfirmText: Bool {
        confirmTextField != nil
    }

    /// Crop grips are locked once annotations exist, unless unlocked.
    private var isSelectionAdjustLocked: Bool {
        guard let session = inlineSession else { return false }
        return session.hasLockableAnnotations && !selectionUnlocked
    }

    private var showsSelectionLockControl: Bool {
        inlineSession?.hasLockableAnnotations == true
    }

    fileprivate func performInlineUndoRedo(redo: Bool) -> Bool {
        guard isAdjusting, let session = inlineSession else { return false }
        if redo {
            guard session.model.canRedo else { return true }
            session.model.redo()
        } else {
            guard session.model.canUndo else { return true }
            session.model.undo()
        }
        layoutConfirmToolbar()
        needsDisplay = true
        return true
    }

    /// Deletes the currently selected annotation, if any. Returns true when
    /// the confirm overlay handled the key (even if nothing was selected).
    fileprivate func performInlineDeleteSelected() -> Bool {
        guard isAdjusting, let session = inlineSession else { return false }
        if session.model.selectedID != nil {
            session.model.deleteSelected()
            layoutConfirmToolbar()
            layoutConfirmTextEditor()
            needsDisplay = true
        }
        return true
    }

    fileprivate func copyInlineOCRSelectionIfNeeded() -> Bool {
        guard isAdjusting, let session = inlineSession else { return false }
        return session.copyOCRSelectionIfAny()
    }

    /// A surface whose session is over answers nothing, so the rest of a
    /// gesture can neither reach a controller that is gone nor start a second
    /// capture behind the one already running.
    private var acceptsPointerInput: Bool {
        controller?.acceptsCaptureInput == true && ScreenshotSupport.selectionAcceptsPointerInput(
            sessionIsOver: controller?.isOver ?? true,
            capturePending: isCapturePending)
    }

    func update(frozenImage: CGImage?, windows: [ScreenshotSupport.PickableWindow]) {
        self.frozenImage = frozenImage
        self.loupeImage = frozenImage
        self.windows = windows
        refreshCaptureGuide()
        refreshPointerState()
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    /// With the controls in Dynamic Island, the island's panel holds key
    /// focus for its shortcuts and this surface never becomes key on its own.
    /// AppKit would then spend the first click making the window key and
    /// swallow it, so the first drag drew nothing. Claim it instead.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(frame: CGRect,
         frozenImage: CGImage?,
         loupeImage: CGImage?,
         windows: [ScreenshotSupport.PickableWindow],
         controller: ScreenshotSelectionController,
         panel: ScreenshotOverlayPanel,
         strings: ScreenshotFeatureStrings,
         purpose: String?,
         screenCaptureOptions: ScreenCaptureSelectionOptions?) {
        self.frozenImage = frozenImage
        self.loupeImage = loupeImage
        self.windows = windows
        self.controller = controller
        self.panel = panel
        self.strings = strings
        self.purpose = purpose
        self.screenCaptureOptions = screenCaptureOptions
        let host = PassThroughHostingView(fixedFrameRootView: CaptureGuideView(
            strings: strings,
            purpose: purpose,
            isFrozen: frozenImage != nil,
            offersScrollingCapture: controller.offersScrollingCapture,
            offersRepeatLastRegion: controller.offersRepeatLastRegion,
            requiresDraggedRegion: controller.requiresDraggedRegion,
            scrollingCaptureEnabled: controller.scrollingCaptureEnabled,
            loupeEnabled: controller.loupeEnabled,
            screenCaptureOptions: screenCaptureOptions))
        host.passesThrough = screenCaptureOptions == nil
        guideHost = host
        let hoverRelay = FullScreenControlHoverRelay()
        let fullScreen = PassThroughHostingView(interactiveRootView: FullScreenCaptureButton(
            action: { [weak controller, weak panel] in
                guard let controller, let panel else { return }
                controller.captureFullScreenFromControl(on: panel)
            },
            hoverChanged: { hoverRelay.update($0) }))
        fullScreenHost = fullScreen
        super.init(frame: frame)
        hoverRelay.changed = { [weak self] in self?.fullScreenControlHoverChanged($0) }
        let tracking = NSTrackingArea(rect: .zero,
                                      options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited,
                                                .inVisibleRect],
                                      owner: self)
        addTrackingArea(tracking)
        addSubview(guideHost)
        addSubview(fullScreenHost)
        refreshGuideVisibility()
        refreshFullScreenControlVisibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    /// The panels never activate the app, and AppKit only reads cursor rects
    /// for the active app, so the pointer is set on every pointer event: the
    /// crosshair over the area to pick, the arrow over the clickable controls.
    private func refreshCursor(at point: CGPoint) {
        if isAdjusting, showsSelectionLockControl,
           confirmSelectionLockButtonRect.contains(point) {
            toolTip = strings.confirmSelectionLockTooltip
        } else if toolTip != nil {
            toolTip = nil
        }
        let overControl = pointerIsOverFullScreenControl(point)
            || (!guideHost.isHidden && !guideHost.passesThrough && guideHost.frame.contains(point))
            || (isAdjusting && isOverConfirmChrome(at: point))
        if overControl {
            NSCursor.arrow.set()
        } else if isAdjusting, selection.contains(point)
                    || ScreenshotSupport.handle(
                        at: point,
                        rect: selection,
                        tolerance: ScreenshotSupport.confirmSelectionHandleTolerance) != nil {
            NSCursor.arrow.set()
        } else {
            NSCursor.crosshair.set()
        }
    }

    override func layout() {
        super.layout()
        layoutConfirmToolbar()
        let width = min(screenCaptureOptions == nil ? 680 : 620,
                        max(280, bounds.width - 32))
        let height: CGFloat = screenCaptureOptions != nil
            ? (screenCaptureOptions?.showsCaptureMenu == false ? 82 : 146)
            : 72
        guideHost.frame = CGRect(x: bounds.midX - width / 2,
                                 y: bounds.maxY - height - 32,
                                 width: width,
                                 height: height)
        let availableWidth = max(1, bounds.width - 32)
        let fitting = fullScreenHost.fittingSize
        let fullScreenWidth = min(max(fitting.width, 1), availableWidth)
        let fullScreenHeight = max(fitting.height, 32)
        let topInset = ScreenshotSupport.fullScreenCaptureControlTopInset(
            screenChromeHeight: panel?.topChromeHeight ?? 0,
            notchControlsHeight: notchCaptureControlsHeight)
        fullScreenHost.frame = CGRect(x: bounds.midX - fullScreenWidth / 2,
                                      y: topInset,
                                      width: fullScreenWidth,
                                      height: fullScreenHeight)
    }

    /// An explicit location covers pointer warps, whose new position may not
    /// be visible through NSEvent.mouseLocation yet when this runs.
    func refreshPointerState(mouseLocation: CGPoint? = nil) {
        guard let panel else { return }
        let global = mouseLocation ?? controller?.currentPointerLocation ?? NSEvent.mouseLocation
        let point = CGPoint(x: global.x - panel.screenFrame.minX,
                            y: panel.screenFrame.maxY - global.y)
        pointerIsInside = bounds.contains(point)
        if pointerIsInside {
            updatePointerHover(point)
        } else {
            hoveredWindow = nil
        }
        refreshFullScreenControlVisibility()
        if pointerIsInside { refreshCursor(at: point) }
        needsDisplay = true
    }

    func updateLoupeImage(_ image: CGImage?) {
        loupeImage = image
        needsDisplay = true
    }

    func copyLoupeColorUnderPointer() {
        guard let loupeImage else { return }
        let point = isDragging ? lastDragPoint : hoverPoint
        let pixelPoint = ScreenshotSupport.imagePixelPoint(
            fromView: point,
            viewSize: bounds.size,
            imageSize: CGSize(width: loupeImage.width, height: loupeImage.height))
        let sample = loupePixelColor(in: loupeImage, at: pixelPoint)
        guard let color = sample.color,
              let value = ColorSamplerService.shared.copyQuietly(color)
        else { return }
        copiedValue = value
        copiedValueReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in
            self?.copiedValue = nil
            self?.needsDisplay = true
        }
        copiedValueReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: reset)
        needsDisplay = true
    }

    private func showConfirmFeedback(_ message: String) {
        confirmFeedback = message
        confirmFeedbackReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in
            self?.confirmFeedback = nil
            self?.needsDisplay = true
        }
        confirmFeedbackReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: reset)
        needsDisplay = true
    }

    /// AppKit screen rect for the current selection (bottom-left origin).
    private func selectionScreenFrame() -> CGRect? {
        guard let panel, selection.width >= 2, selection.height >= 2 else { return nil }
        return CGRect(
            x: panel.screenFrame.minX + selection.minX,
            y: panel.screenFrame.maxY - selection.maxY,
            width: selection.width,
            height: selection.height)
    }

    private func pinAdjustingSelection() {
        guard let session = inlineSession,
              let screenFrame = selectionScreenFrame() else { return }
        session.pin(screenFrame: screenFrame)
        // WeChat-style: floating pin replaces the capture UI.
        endInlineEditingSession()
        isAdjusting = false
        activeHandle = nil
        annotationDragActive = false
        dragOrigin = nil
        controller?.cancel()
    }

    /// Explicit restart from the toolbar — not from clicking the dimmed mask.
    private func retakeConfirmSelection() {
        _ = commitInlineTextEditingIfNeeded()
        endInlineEditingSession()
        isAdjusting = false
        activeHandle = nil
        annotationDragActive = false
        dragOrigin = nil
        selection = .zero
        controller?.setSelectionInProgress(false)
        needsDisplay = true
    }

    func refreshCaptureGuide() {
        guideHost.rootView = CaptureGuideView(
            strings: strings,
            purpose: purpose,
            isFrozen: frozenImage != nil,
            offersScrollingCapture: controller?.offersScrollingCapture ?? false,
            offersRepeatLastRegion: controller?.offersRepeatLastRegion ?? false,
            requiresDraggedRegion: controller?.requiresDraggedRegion ?? false,
            scrollingCaptureEnabled: controller?.scrollingCaptureEnabled ?? false,
            loupeEnabled: controller?.loupeEnabled ?? false,
            screenCaptureOptions: screenCaptureOptions)
    }

    func captureToolDidChange() {
        dragOrigin = nil
        selection = .zero
        endInlineEditingSession()
        isAdjusting = false
        activeHandle = nil
        hoveredWindow = nil
        refreshGuideVisibility()
        refreshCaptureGuide()
        refreshFullScreenControlVisibility()
        needsLayout = true
        needsDisplay = true
        refreshPointerState()
    }

    // MARK: Mouse

    override func mouseMoved(with event: NSEvent) {
        pointerHasMoved = true
        controller?.currentPointerLocation = nil
        let point = convert(event.locationInWindow, from: nil)
        updatePointerHover(point)
        refreshFullScreenControlVisibility()
        refreshCursor(at: point)
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) {
        refreshPointerState()
        refreshGuideVisibility()
        refreshFullScreenControlVisibility()
    }

    // System chrome can take pointer ownership without the pointer leaving
    // this display. Re-evaluate the real location so the chooser does not
    // disappear over the Dock, menu bar or its own interactive controls.
    override func mouseExited(with event: NSEvent) {
        refreshPointerState()
        refreshGuideVisibility()
        refreshFullScreenControlVisibility()
    }

    override func scrollWheel(with event: NSEvent) {
        guard acceptsPointerInput, let controller, controller.loupeEnabled else {
            super.scrollWheel(with: event)
            return
        }
        let steppedByDefault = UserDefaults.standard.bool(
            forKey: DefaultsKey.screenshotLoupeSteppedZoomByDefault)
        let stepped = ScreenshotSupport.captureLoupeUsesSteppedZoom(
            steppedByDefault: steppedByDefault,
            optionPressed: event.modifierFlags.contains(.option))
        let wheelDelta: CGFloat
        if let cgEvent = event.cgEvent {
            wheelDelta = ScreenshotSupport.captureLoupeWheelDelta(
                scrollingDelta: event.scrollingDeltaY,
                lineDelta: cgEvent.getIntegerValueField(.scrollWheelEventDeltaAxis1),
                fixedPointDelta: cgEvent.getDoubleValueField(
                    .scrollWheelEventFixedPtDeltaAxis1))
        } else {
            wheelDelta = event.scrollingDeltaY
        }
        controller.adjustLoupeZoom(
            by: wheelDelta,
            stepped: stepped,
            isContinuous: event.hasPreciseScrollingDeltas)
    }

    override func mouseDown(with event: NSEvent) {
        guard acceptsPointerInput else { return }
        controller?.currentPointerLocation = nil
        let point = convert(event.locationInWindow, from: nil)
        pointerIsInside = true
        hoverPoint = point

        if isAdjusting {
            if confirmTextField != nil,
               let field = confirmTextField, !field.frame.contains(point) {
                _ = commitInlineTextEditingIfNeeded()
            }
            if showsSelectionLockControl, confirmSelectionLockButtonRect.contains(point) {
                toggleConfirmSelectionLock()
                return
            }
            if isOverConfirmChrome(at: point) {
                if inlineSession == nil,
                   ScreenshotSupport.confirmSelectionDoneButtonRect(
                    for: selection, in: bounds).contains(point) {
                    _ = confirmAdjustingSelectionIfNeeded()
                }
                // Toolbar hits are handled by the hosted SwiftUI controls.
                return
            }
            if !isSelectionAdjustLocked,
               let handle = ScreenshotSupport.handle(
                at: point,
                rect: selection,
                tolerance: ScreenshotSupport.confirmSelectionHandleTolerance) {
                activeHandle = handle
                annotationDragActive = false
                adjustBaseRect = selection
                adjustPointerAnchor = point
                dragOrigin = point
                lastDragPoint = point
                needsDisplay = true
                return
            }
            if selection.contains(point) {
                if let session = inlineSession, session.usesSelectionInteriorForTools {
                    annotationDragActive = true
                    activeHandle = nil
                    dragOrigin = point
                    lastDragPoint = point
                    session.beginAnnotation(at: point, selection: selection)
                    needsDisplay = true
                    return
                }
                // Move the whole crop only while unlocked / still unmarked.
                guard !isSelectionAdjustLocked else { return }
                activeHandle = nil
                annotationDragActive = false
                adjustBaseRect = selection
                adjustPointerAnchor = point
                dragOrigin = point
                lastDragPoint = point
                needsDisplay = true
                return
            }
            // Dimmed area outside the crop: ignore. Restarting the capture is
            // Esc / Cancel, or the toolbar Retake control — not an easy mis-tap.
            return
        }

        dragOrigin = point
        controller?.setSelectionInProgress(true)
        lastDragPoint = point
        selection = .zero
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard acceptsPointerInput, let controller, let origin = dragOrigin else { return }
        controller.currentPointerLocation = nil
        let point = convert(event.locationInWindow, from: nil)
        pointerIsInside = true
        hoverPoint = point
        if controller.isPickingColor {
            lastDragPoint = point
            needsDisplay = true
            return
        }
        if isAdjusting {
            if annotationDragActive, let session = inlineSession {
                session.continueAnnotation(to: point, selection: selection)
                lastDragPoint = point
                needsDisplay = true
                return
            }
            if let handle = activeHandle {
                selection = ScreenshotSupport.clamp(
                    ScreenshotSupport.resizedRect(adjustBaseRect, dragging: handle, to: point),
                    to: bounds)
            } else {
                let delta = CGPoint(x: point.x - adjustPointerAnchor.x,
                                    y: point.y - adjustPointerAnchor.y)
                selection = ScreenshotSupport.movedRect(adjustBaseRect,
                                                        by: delta,
                                                        within: bounds)
            }
            lastDragPoint = point
            needsDisplay = true
            return
        }
        if controller.spaceIsDown, selection.width > 0 {
            // Space pans the selection instead of resizing it.
            let delta = CGPoint(x: point.x - lastDragPoint.x, y: point.y - lastDragPoint.y)
            selection.origin.x += delta.x
            selection.origin.y += delta.y
            dragOrigin = CGPoint(x: origin.x + delta.x, y: origin.y + delta.y)
        } else {
            selection = ScreenshotSupport.selectionRect(
                from: origin,
                to: point,
                square: event.modifierFlags.contains(.shift),
                fromCenter: event.modifierFlags.contains(.option))
        }
        selection = ScreenshotSupport.clamp(selection, to: bounds)
        lastDragPoint = point
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard acceptsPointerInput, let controller, let panel else { return }
        let point = convert(event.locationInWindow, from: nil)

        if isAdjusting {
            guard dragOrigin != nil else { return }
            if annotationDragActive, let session = inlineSession {
                session.endAnnotation(at: point, selection: selection)
                annotationDragActive = false
                dragOrigin = nil
                activeHandle = nil
                controller.spaceIsDown = false
                layoutConfirmToolbar()
                layoutConfirmTextEditor()
                needsDisplay = true
                return
            }
            dragOrigin = nil
            activeHandle = nil
            annotationDragActive = false
            controller.spaceIsDown = false
            inlineSession?.syncSelection(selection, viewSize: bounds.size)
            layoutConfirmToolbar()
            needsDisplay = true
            return
        }

        guard let origin = dragOrigin else { return }
        dragOrigin = nil
        controller.spaceIsDown = false

        if controller.isPickingColor {
            selection = .zero
            controller.confirmColor(at: point, on: panel)
            return
        }

        let clicked = ScreenshotSupport.isClick(from: origin, to: point)
        let confirmPreference = controller.allowsSelectionConfirmation
            && UserDefaults.standard.bool(forKey: DefaultsKey.screenshotConfirmSelection)
        if clicked {
            if controller.acceptsWindowClick,
               let target = ScreenshotSupport.window(at: point, in: windows) {
                let confirmBefore = ScreenshotSupport.confirmsRegionBeforeCapture(
                    preferenceEnabled: confirmPreference,
                    isColorPick: false,
                    isWindowClick: true)
                if confirmBefore {
                    // Same adjustable confirm surface as a dragged region: the
                    // window frame is the starting selection, not an immediate capture.
                    selection = target.frame
                    isAdjusting = true
                    beginInlineEditingSession()
                    layoutConfirmToolbar()
                    needsDisplay = true
                    controller.setSelectionInProgress(false)
                    return
                }
                controller.confirmWindow(target.windowID, frame: target.frame, on: panel)
            }
            selection = .zero
            needsDisplay = true
            controller.setSelectionInProgress(false)
            return
        }
        guard selection.width >= 2, selection.height >= 2 else {
            selection = .zero
            controller.setSelectionInProgress(false)
            needsDisplay = true
            return
        }
        let confirmBefore = ScreenshotSupport.confirmsRegionBeforeCapture(
            preferenceEnabled: confirmPreference,
            isColorPick: false,
            isWindowClick: false)
        if confirmBefore {
            isAdjusting = true
            beginInlineEditingSession()
            layoutConfirmToolbar()
            needsDisplay = true
            return
        }
        controller.confirmRegion(selection, on: panel)
    }

    /// Inline annotate is only for screenshot pixels, not scrolling/geometry picks.
    private var offersInlineEditor: Bool {
        guard let controller else { return false }
        return controller.activeMode == .image && !controller.scrollingCaptureEnabled
    }

    private func isOverConfirmChrome(at point: CGPoint) -> Bool {
        guard isAdjusting else { return false }
        if let host = toolbarHost, !host.isHidden, host.frame.contains(point) {
            return true
        }
        if let field = confirmTextField, !field.isHidden, field.frame.contains(point) {
            return true
        }
        if showsSelectionLockControl, confirmSelectionLockButtonRect.contains(point) {
            return true
        }
        if inlineSession == nil {
            return ScreenshotSupport.confirmSelectionDoneButtonRect(
                for: selection, in: bounds).contains(point)
        }
        return false
    }

    fileprivate func confirmAdjustingSelectionIfNeeded() -> Bool {
        guard isAdjusting, let controller, let panel,
              selection.width >= 2, selection.height >= 2 else { return false }
        _ = commitInlineTextEditingIfNeeded()
        var annotated: CGImage?
        if let inlineSession {
            guard let export = inlineSession.exportImage() else {
                NSSound.beep()
                return true
            }
            annotated = export.image
        }
        endInlineEditingSession()
        isAdjusting = false
        activeHandle = nil
        annotationDragActive = false
        dragOrigin = nil
        controller.confirmRegion(selection,
                                 on: panel,
                                 annotatedImage: annotated,
                                 completesSelection: true)
        return true
    }

    private func beginInlineEditingSession() {
        endInlineEditingSession()
        guard offersInlineEditor, let panel, let frozen = panel.frozenImage ?? frozenImage else {
            return
        }
        guard let session = ScreenshotConfirmInlineSession.start(
            sourceImage: frozen,
            scale: panel.pixelScale,
            selectionViewRect: selection,
            viewSize: bounds.size)
        else { return }
        session.onChange = { [weak self] in
            guard let self else { return }
            // Undo that clears every mark unlocks the crop again.
            if self.inlineSession?.hasLockableAnnotations != true {
                self.selectionUnlocked = false
            }
            self.needsDisplay = true
            self.refreshConfirmToolbarContent()
            self.layoutConfirmTextEditor()
        }
        session.onOCRFeedback = { [weak self] message in
            self?.showConfirmFeedback(message)
        }
        inlineSession = session
        installConfirmToolbar(session: session)
    }

    private func endInlineEditingSession() {
        toolbarHost?.removeFromSuperview()
        toolbarHost = nil
        removeConfirmTextEditor()
        inlineSession = nil
        annotationDragActive = false
        selectionUnlocked = false
        editingTextAnnotationID = nil
    }

    private func installConfirmToolbar(session: ScreenshotConfirmInlineSession) {
        let host = PassThroughHostingView(interactiveRootView: makeConfirmToolbar(session: session))
        addSubview(host)
        toolbarHost = host
        layoutConfirmToolbar()
        layoutConfirmTextEditor()
    }

    private func refreshConfirmToolbarContent() {
        guard let session = inlineSession, let host = toolbarHost else { return }
        host.rootView = makeConfirmToolbar(session: session)
        layoutConfirmToolbar()
    }

    private func makeConfirmToolbar(session: ScreenshotConfirmInlineSession) -> ScreenshotConfirmToolbar {
        let maxWidth = max(200, bounds.width - 16)
        return ScreenshotConfirmToolbar(
            model: session.model,
            strings: strings,
            availableWidth: maxWidth,
            onComplete: { [weak self] in
                _ = self?.confirmAdjustingSelectionIfNeeded()
            },
            onCancel: { [weak self] in
                self?.controller?.cancel()
            },
            onRetake: { [weak self] in
                self?.retakeConfirmSelection()
            },
            onPin: { [weak self] in
                self?.pinAdjustingSelection()
            },
            onOCR: { [weak self] in
                self?.inlineSession?.copyOCRSelectionOrAll()
                self?.needsDisplay = true
            },
            onUndo: { [weak self] in
                self?.inlineSession?.model.undo()
                self?.needsDisplay = true
            },
            onRedo: { [weak self] in
                self?.inlineSession?.model.redo()
                self?.needsDisplay = true
            })
    }

    private var confirmSelectionLockButtonRect: CGRect {
        ScreenshotSupport.confirmSelectionLockButtonRect(for: selection, in: bounds)
    }

    private func toggleConfirmSelectionLock() {
        guard showsSelectionLockControl else { return }
        selectionUnlocked.toggle()
        refreshConfirmToolbarContent()
        needsDisplay = true
        refreshCursor(at: hoverPoint)
    }

    private func layoutConfirmToolbar() {
        guard isAdjusting, let host = toolbarHost, let session = inlineSession else { return }
        let maxWidth = max(200, bounds.width - 16)
        // Rebuild with the current width budget so ViewThatFits can wrap before
        // we measure — otherwise a full-screen bar stays wide and clips.
        host.rootView = makeConfirmToolbar(session: session)
        let fitting = host.fittingSize
        let preferred = min(ScreenshotSupport.confirmSelectionToolbarMinWidth, maxWidth)
        let width = min(max(fitting.width, preferred), maxWidth)
        let size = CGSize(
            width: width,
            height: max(fitting.height, 40))
        let topInset = panel?.topChromeHeight ?? 0
        // Keep clear of the Dock when the selection fills the display.
        let bottomInset: CGFloat = 12
        host.frame = ScreenshotSupport.confirmSelectionToolbarFrame(
            for: selection,
            in: bounds,
            size: size,
            topInset: topInset,
            bottomInset: bottomInset)
    }

    private func removeConfirmTextEditor() {
        confirmTextField?.removeFromSuperview()
        confirmTextField = nil
        editingTextAnnotationID = nil
    }

    private func layoutConfirmTextEditor() {
        guard isAdjusting, let session = inlineSession,
              let editingID = session.model.editingTextID,
              let annotation = session.model.annotations.first(where: { $0.id == editingID })
        else {
            removeConfirmTextEditor()
            return
        }
        let zoomX = selection.width / max(session.model.imageSize.width, 1)
        let zoomY = selection.height / max(session.model.imageSize.height, 1)
        let fontSize = max(11, ScreenshotRenderer.fontSize(for: annotation.textSize,
                                                           scale: session.model.scale) * min(zoomX, zoomY))
        // Re-open on a different label must rebuild the field with that text.
        if confirmTextField == nil || editingTextAnnotationID != editingID {
            removeConfirmTextEditor()
            let field = NSTextField(frame: .zero)
            field.placeholderString = strings.textPlaceholder
            field.stringValue = annotation.text
            field.isBordered = false
            field.isBezeled = false
            field.drawsBackground = true
            field.backgroundColor = NSColor.black.withAlphaComponent(0.4)
            field.textColor = ScreenshotRenderer.nsColor(annotation.color)
            field.font = .systemFont(ofSize: fontSize, weight: .semibold)
            field.focusRingType = .none
            field.cell?.wraps = false
            field.cell?.isScrollable = true
            field.target = self
            field.action = #selector(confirmTextFieldAction(_:))
            addSubview(field)
            confirmTextField = field
            editingTextAnnotationID = editingID
            window?.makeFirstResponder(field)
        }
        guard let field = confirmTextField else { return }
        field.font = .systemFont(ofSize: fontSize, weight: .semibold)
        field.textColor = ScreenshotRenderer.nsColor(annotation.color)
        let origin = CGPoint(
            x: selection.minX + annotation.rect.minX * zoomX - 6,
            y: selection.minY + annotation.rect.minY * zoomY - 3)
        // Grow with typed content so longer labels stay visible while editing.
        let textWidth = max(130, (field.stringValue as NSString)
            .size(withAttributes: [.font: field.font as Any]).width + 16)
        field.frame = CGRect(origin: origin,
                             size: CGSize(width: min(textWidth, max(130, selection.maxX - origin.x)),
                                          height: max(fontSize + 14, 28)))
    }

    @objc private func confirmTextFieldAction(_ sender: NSTextField) {
        _ = commitInlineTextEditingIfNeeded()
    }

    func refreshGuideVisibility() {
        guard screenCaptureOptions?.controlsInNotch != true, let panel else {
            guideHost.isHidden = true
            return
        }
        let global = controller?.currentPointerLocation ?? NSEvent.mouseLocation
        guideHost.isHidden = !ScreenshotSupport.captureGuideIsVisible(
            pointerOnDisplay: NSMouseInRect(global, panel.screenFrame, false),
            selectionInProgress: controller?.selectionInProgress ?? true,
            capturePending: isCapturePending)
    }

    func setNotchCaptureControlsHeight(_ height: CGFloat?) {
        // The island collapses on its own timer. Do not move the action out
        // from under a pointer that is already aiming at it; apply the latest
        // surface geometry as soon as the pointer leaves instead.
        if fullScreenControlHovered {
            deferredNotchCaptureControlsHeight = height
            hasDeferredNotchCaptureControlsHeight = true
            return
        }
        notchCaptureControlsHeight = height
        needsLayout = true
    }

    func refreshFullScreenControlVisibility() {
        guard let panel else {
            fullScreenHost.isHidden = true
            resetFullScreenControlHover()
            return
        }
        let global = controller?.currentPointerLocation ?? NSEvent.mouseLocation
        let hidden = !ScreenshotSupport.fullScreenCaptureControlIsVisible(
            isAvailable: controller?.offersFullScreenCapture ?? false,
            pointerOnDisplay: NSMouseInRect(global, panel.screenFrame, false),
            selectionInProgress: controller?.selectionInProgress ?? true,
            capturePending: isCapturePending)
        fullScreenHost.isHidden = hidden
        if hidden { resetFullScreenControlHover() }
    }

    private func pointerIsOverFullScreenControl(_ point: CGPoint) -> Bool {
        !fullScreenHost.isHidden && fullScreenHost.frame.contains(point)
    }

    private func updatePointerHover(_ point: CGPoint) {
        pointerIsInside = true
        hoverPoint = point
        hoveredWindow = highlightWindows && controller?.acceptsWindowClick == true
                && !pointerIsOverFullScreenControl(point)
            ? ScreenshotSupport.window(at: point, in: windows)
            : nil
    }

    private func fullScreenControlHoverChanged(_ hovered: Bool) {
        fullScreenControlHovered = hovered
        if !hovered { applyDeferredNotchCaptureControlsHeight() }
        // SwiftUI owns the pill's hover tracking, while AppKit owns the
        // window highlight. Re-evaluate the latter on the same transition.
        refreshPointerState()
    }

    private func resetFullScreenControlHover() {
        guard fullScreenControlHovered else { return }
        fullScreenControlHovered = false
        applyDeferredNotchCaptureControlsHeight()
    }

    private func applyDeferredNotchCaptureControlsHeight() {
        if hasDeferredNotchCaptureControlsHeight {
            notchCaptureControlsHeight = deferredNotchCaptureControlsHeight
            deferredNotchCaptureControlsHeight = nil
            hasDeferredNotchCaptureControlsHeight = false
            needsLayout = true
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext,
              let controller,
              let panel
        else { return }
        // Opening controls in the notch should not darken the whole desktop.
        // Keep selection feedback, without the initial full-screen dim/tint.
        let notchChooser = screenCaptureOptions?.controlsInNotch == true
        var dimAlpha = ScreenshotSupport.selectionDimAlpha(notchControls: notchChooser,
                                                           isFrozen: frozenImage != nil,
                                                           isDragging: isDragging || isAdjusting)
        if isAdjusting, !notchChooser {
            dimAlpha = max(dimAlpha, 0.48)
        }
        context.setFillColor(CGColor(gray: 0, alpha: dimAlpha))
        if selection.width > 0, selection.height > 0 {
            context.beginPath()
            context.addRect(bounds)
            context.addPath(CGPath(roundedRect: selection,
                                   cornerWidth: 8,
                                   cornerHeight: 8,
                                   transform: nil))
            context.fillPath(using: .evenOdd)
            inlineSession?.drawAnnotations(in: context, selection: selection)
            drawSelectionChrome(context, pixelScale: panel.pixelScale)
        } else if dragOrigin == nil, hoveredWindow != nil {
            if let hovered = hoveredWindow {
                context.beginPath()
                context.addRect(bounds)
                context.addRect(hovered.frame)
                context.fillPath(using: .evenOdd)
                if !notchChooser || pointerHasMoved { drawWindowHighlight(context, rect: hovered.frame) }
            } else {
                context.fill(bounds)
            }
        } else {
            context.fill(bounds)
        }

        if controller.loupeEnabled, !controller.spaceIsDown, !isAdjusting,
           pointerIsInside, let loupeImage {
            let point = isDragging ? lastDragPoint : hoverPoint
            drawCaptureLoupe(context,
                             image: loupeImage,
                             near: point,
                             zoom: controller.loupeZoom)
        }

        if let ghostRect, dragOrigin == nil, selection == .zero {
            drawGhost(context, rect: ghostRect)
        }
    }

    private func drawSelectionChrome(_ context: CGContext, pixelScale: CGFloat) {
        let outer = CGPath(roundedRect: selection.insetBy(dx: -1.5, dy: -1.5),
                           cornerWidth: 9,
                           cornerHeight: 9,
                           transform: nil)
        let inner = CGPath(roundedRect: selection.insetBy(dx: -0.5, dy: -0.5),
                           cornerWidth: 8,
                           cornerHeight: 8,
                           transform: nil)
        context.saveGState()
        context.setShadow(offset: .zero,
                          blur: 9,
                          color: CGColor(srgbRed: 0.18, green: 0.55, blue: 1, alpha: 0.55))
        context.addPath(outer)
        context.setStrokeColor(CGColor(srgbRed: 0.18, green: 0.55, blue: 1, alpha: 0.98))
        context.setLineWidth(3)
        context.strokePath()
        context.restoreGState()
        context.addPath(inner)
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
        context.setLineWidth(1)
        context.strokePath()

        let pixelWidth = Int((selection.width * pixelScale).rounded())
        let pixelHeight = Int((selection.height * pixelScale).rounded())
        drawBadge("\(pixelWidth) × \(pixelHeight)",
                  near: CGPoint(x: selection.midX, y: selection.maxY + 10))

        guard isAdjusting else { return }
        if !isSelectionAdjustLocked {
            for handle in ScreenshotSupport.Handle.allCases {
                let position = handle.position(in: selection)
                let radius: CGFloat = 4.5
                let dot = CGRect(x: position.x - radius, y: position.y - radius,
                                 width: radius * 2, height: radius * 2)
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fillEllipse(in: dot)
                context.setStrokeColor(CGColor(srgbRed: 0.18, green: 0.55, blue: 1, alpha: 0.95))
                context.setLineWidth(1.25)
                context.strokeEllipse(in: dot)
            }
        }
        if showsSelectionLockControl {
            drawConfirmSelectionLockButton(context, in: confirmSelectionLockButtonRect)
        }
        if inlineSession == nil {
            // Freeze-off fallback: lone Complete until pixels exist for tools.
            drawConfirmCompleteButton(
                context,
                in: ScreenshotSupport.confirmSelectionDoneButtonRect(for: selection, in: bounds))
        }
        if let confirmFeedback {
            drawBadge(confirmFeedback,
                      near: CGPoint(x: selection.midX,
                                    y: max(selection.minY - 18, 24)))
        }
    }

    private func drawConfirmButtonChrome(_ context: CGContext,
                                         in rect: CGRect,
                                         fill: CGColor) {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 1),
                          blur: 4,
                          color: CGColor(gray: 0, alpha: 0.35))
        context.setFillColor(fill)
        context.fillEllipse(in: rect)
        context.restoreGState()
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.9))
        context.setLineWidth(1)
        context.strokeEllipse(in: rect)
    }

    private func drawConfirmCompleteButton(_ context: CGContext, in rect: CGRect) {
        drawConfirmButtonChrome(
            context,
            in: rect,
            fill: CGColor(srgbRed: 0.15, green: 0.78, blue: 0.35, alpha: 1))
        let inset = rect.insetBy(dx: rect.width * 0.28, dy: rect.height * 0.28)
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        context.setLineWidth(max(2.2, rect.width * 0.1))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.beginPath()
        context.move(to: CGPoint(x: inset.minX, y: inset.midY))
        context.addLine(to: CGPoint(x: inset.minX + inset.width * 0.32, y: inset.maxY))
        context.addLine(to: CGPoint(x: inset.maxX, y: inset.minY))
        context.strokePath()
    }

    /// Persistent corner lock once marks exist — easier to find than a toolbar chip.
    private func drawConfirmSelectionLockButton(_ context: CGContext, in rect: CGRect) {
        let locked = isSelectionAdjustLocked
        let fill = locked
            ? CGColor(srgbRed: 0.18, green: 0.55, blue: 1, alpha: 0.95)
            : CGColor(gray: 0.18, alpha: 0.82)
        drawConfirmButtonChrome(context, in: rect, fill: fill)
        let symbolName = locked ? "lock.fill" : "lock.open"
        let pointSize = max(11, rect.width * 0.44)
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        guard let symbol = NSImage(systemSymbolName: symbolName,
                                   accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        symbol.isTemplate = true
        let tinted = NSImage(size: symbol.size, flipped: false) { bounds in
            NSColor.white.set()
            symbol.draw(in: bounds)
            return true
        }
        let iconSize = tinted.size
        let iconRect = CGRect(x: rect.midX - iconSize.width / 2,
                              y: rect.midY - iconSize.height / 2,
                              width: iconSize.width,
                              height: iconSize.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        tinted.draw(in: iconRect)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawWindowHighlight(_ context: CGContext, rect: CGRect) {
        let path = CGPath(roundedRect: rect.insetBy(dx: 1.25, dy: 1.25),
                          cornerWidth: 9,
                          cornerHeight: 9,
                          transform: nil)
        context.addPath(path)
        context.setFillColor(CGColor(srgbRed: 0.35, green: 0.62, blue: 1, alpha: 0.14))
        context.fillPath()
        context.addPath(path)
        context.setStrokeColor(CGColor(srgbRed: 0.35, green: 0.62, blue: 1, alpha: 0.95))
        context.setLineWidth(2.5)
        context.strokePath()
    }

    private func drawGhost(_ context: CGContext, rect: CGRect) {
        context.saveGState()
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.65))
        context.setLineWidth(1)
        context.setLineDash(phase: 0, lengths: [5, 4])
        context.stroke(rect)
        context.restoreGState()
    }

    // MARK: Pixel loupe

    private func drawCaptureLoupe(_ context: CGContext,
                                  image: CGImage,
                                  near point: CGPoint,
                                  zoom: CGFloat) {
        let imageSize = CGSize(width: image.width, height: image.height)
        let pixelPoint = ScreenshotSupport.imagePixelPoint(
            fromView: point,
            viewSize: bounds.size,
            imageSize: imageSize)
        let sampleSide = ScreenshotSupport.captureLoupeSampleSide(zoom: zoom)
        let source = ScreenshotSupport.cropLoupeSampleRect(
            around: pixelPoint,
            imageSize: imageSize,
            sideLength: sampleSide)
        guard let sample = image.cropping(to: source) else { return }

        let side = ScreenshotSupport.captureLoupeFrameSide
        let infoHeight: CGFloat = 24
        let infoGap: CGFloat = 6
        let block = captureLoupeFrame(
            near: point,
            size: CGSize(width: side, height: side + infoGap + infoHeight))
        let frame = CGRect(x: block.minX, y: block.minY, width: side, height: side)
        let path = CGPath(roundedRect: frame,
                          cornerWidth: 9,
                          cornerHeight: 9,
                          transform: nil)
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.interpolationQuality = .none
        // CGImage draws bottom-up inside the flipped overlay, so mirror only
        // this destination to keep the magnified pixels upright.
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        let flippedFrame = CGRect(x: frame.minX,
                                  y: bounds.height - frame.maxY,
                                  width: frame.width,
                                  height: frame.height)
        context.draw(sample, in: flippedFrame)
        context.restoreGState()

        // A ring around the target pixel rather than lines through it: the
        // ring sits just outside the pixel so the sample keeps its own color
        // (issue #755), and the pixel grid underneath makes each
        // magnified cell read as the single screen pixel it is.
        let target = ScreenshotSupport.captureLoupeTargetPixelRect(
            around: pixelPoint,
            source: source,
            frame: frame)
        let ring = target.insetBy(dx: -1, dy: -1)
        let reticle = CGMutablePath()
        reticle.addRect(ring)
        // Arms still carry the eye in from the frame edges, which is what the
        // selection tools aim with, and stop before they reach the pixel.
        let arms = [
            (CGPoint(x: ring.midX, y: frame.minY), CGPoint(x: ring.midX, y: ring.minY)),
            (CGPoint(x: ring.midX, y: ring.maxY), CGPoint(x: ring.midX, y: frame.maxY)),
            (CGPoint(x: frame.minX, y: ring.midY), CGPoint(x: ring.minX, y: ring.midY)),
            (CGPoint(x: ring.maxX, y: ring.midY), CGPoint(x: frame.maxX, y: ring.midY)),
        ]
        for (start, end) in arms where end.x > start.x || end.y > start.y {
            reticle.move(to: start)
            reticle.addLine(to: end)
        }

        context.saveGState()
        context.addPath(path)
        context.clip()
        if ScreenshotSupport.captureLoupeGridVisible(
            frameSide: side, sampleSide: max(source.width, source.height)) {
            drawLoupeGrid(context, frame: frame, source: source)
        }
        context.addPath(reticle)
        context.setStrokeColor(CGColor(gray: 0, alpha: 0.76))
        context.setLineWidth(3)
        context.strokePath()
        context.addPath(reticle)
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.92))
        context.setLineWidth(1)
        context.strokePath()
        context.restoreGState()

        context.saveGState()
        context.addPath(path)
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
        context.setLineWidth(1.5)
        context.strokePath()
        context.restoreGState()

        drawLoupeInfo(context,
                      in: CGRect(x: frame.minX,
                                 y: frame.maxY + infoGap,
                                 width: frame.width,
                                 height: infoHeight),
                      image: image,
                      pixelPoint: pixelPoint)
    }

    /// Pixel grid: a faint line between every pair of sampled
    /// pixels, so each cell reads as the single screen pixel it magnifies.
    private func drawLoupeGrid(_ context: CGContext, frame: CGRect, source: CGRect) {
        let columns = Int(source.width)
        let rows = Int(source.height)
        guard columns > 1, rows > 1 else { return }
        context.saveGState()
        context.setStrokeColor(CGColor(gray: 0, alpha: 0.28))
        context.setLineWidth(1)
        for column in 1..<columns {
            let x = frame.minX + CGFloat(column) * frame.width / CGFloat(columns)
            context.move(to: CGPoint(x: x, y: frame.minY))
            context.addLine(to: CGPoint(x: x, y: frame.maxY))
        }
        for row in 1..<rows {
            let y = frame.minY + CGFloat(row) * frame.height / CGFloat(rows)
            context.move(to: CGPoint(x: frame.minX, y: y))
            context.addLine(to: CGPoint(x: frame.maxX, y: y))
        }
        context.strokePath()
        context.restoreGState()
    }

    private func loupePixelColor(in image: CGImage,
                                 at pixelPoint: CGPoint) -> (color: NSColor?, point: CGPoint) {
        let x = min(max(Int(pixelPoint.x.rounded(.down)), 0), image.width - 1)
        let y = min(max(Int(pixelPoint.y.rounded(.down)), 0), image.height - 1)
        let point = CGPoint(x: x, y: y)
        return (QuickToolsSupport.sampledColor(in: image, x: x, y: y), point)
    }

    /// Readout bar under the magnifier: a swatch of the pixel under the
    /// pointer, its value in the same format C would copy, and its position
    /// in display pixels.
    private func drawLoupeInfo(_ context: CGContext,
                               in rect: CGRect,
                               image: CGImage,
                               pixelPoint: CGPoint) {
        let sample = loupePixelColor(in: image, at: pixelPoint)
        let x = Int(sample.point.x)
        let y = Int(sample.point.y)
        var swatch: NSColor?
        var value = ""
        if let color = sample.color,
           let srgb = color.usingColorSpace(.sRGB) {
            swatch = srgb
            value = ColorSamplerService.shared.formattedValue(color) ?? ""
        }
        let text: String
        if let copiedValue {
            text = "✓ \(copiedValue)"
        } else {
            text = value.isEmpty ? "\(x), \(y)" : "\(value)   \(x), \(y)"
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let textSize = text.size(withAttributes: attributes)
        let swatchSide: CGFloat = swatch == nil ? 0 : 12
        let swatchGap: CGFloat = swatch == nil ? 0 : 7
        let contentWidth = swatchSide + swatchGap + textSize.width
        let barWidth = min(max(contentWidth + 20, rect.width), bounds.width - 12)
        var bar = CGRect(x: rect.midX - barWidth / 2,
                         y: rect.minY,
                         width: barWidth,
                         height: rect.height)
        bar.origin.x = min(max(bar.origin.x, bounds.minX + 6),
                           bounds.maxX - bar.width - 6)
        let path = CGPath(roundedRect: bar, cornerWidth: 7, cornerHeight: 7,
                          transform: nil)
        context.saveGState()
        context.addPath(path)
        context.setFillColor(CGColor(gray: 0, alpha: 0.72))
        context.fillPath()
        context.restoreGState()

        var cursor = bar.minX + (bar.width - contentWidth) / 2
        if let swatch {
            let swatchRect = CGRect(x: cursor,
                                    y: bar.midY - swatchSide / 2,
                                    width: swatchSide,
                                    height: swatchSide)
            context.saveGState()
            context.setFillColor(swatch.cgColor)
            context.fill(swatchRect)
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.85))
            context.setLineWidth(1)
            context.stroke(swatchRect)
            context.restoreGState()
            cursor += swatchSide + swatchGap
        }
        text.draw(at: CGPoint(x: cursor, y: bar.midY - textSize.height / 2),
                  withAttributes: attributes)
    }

    private func captureLoupeFrame(near point: CGPoint, size: CGSize) -> CGRect {
        let gap: CGFloat = 16
        let inset: CGFloat = 8
        var origin = CGPoint(x: point.x + gap,
                             y: point.y - size.height - gap)
        if origin.x + size.width > bounds.maxX - inset {
            origin.x = point.x - size.width - gap
        }
        if origin.y < bounds.minY + inset {
            origin.y = point.y + gap
        }
        origin.x = min(max(origin.x, bounds.minX + inset),
                       bounds.maxX - size.width - inset)
        origin.y = min(max(origin.y, bounds.minY + inset),
                       bounds.maxY - size.height - inset)
        return CGRect(origin: origin, size: size)
    }

    // MARK: Text chrome

    private func drawBadge(_ text: String, near point: CGPoint) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attributes)
        var rect = CGRect(x: point.x - size.width / 2 - 7,
                          y: point.y - 3,
                          width: size.width + 14,
                          height: size.height + 6)
        rect.origin.x = max(6, min(rect.origin.x, bounds.maxX - rect.width - 6))
        rect.origin.y = max(6, min(rect.origin.y, bounds.maxY - rect.height - 6))
        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        NSColor(white: 0, alpha: 0.72).setFill()
        path.fill()
        text.draw(at: CGPoint(x: rect.minX + 7, y: rect.minY + 3), withAttributes: attributes)
    }

}

private final class FullScreenControlHoverRelay {
    var changed: ((Bool) -> Void)?
    func update(_ hovered: Bool) { changed?(hovered) }
}

private final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
    var passesThrough = true
    var acceptsFirstClick = false
    /// The guide gets its frame from the overlay's layout. Its changing
    /// ideal size must not resize the shielding window. Other hosts keep
    /// intrinsic sizing, including the full-screen button measured by layout.
    convenience init(fixedFrameRootView rootView: Content) {
        self.init(rootView: rootView)
        sizingOptions = []
        safeAreaRegions = []
        translatesAutoresizingMaskIntoConstraints = true
    }
    /// Capture actions remain clickable while the Dynamic Island panel owns
    /// key focus. Keep both parts of that policy on the interactive host.
    convenience init(interactiveRootView rootView: Content) {
        self.init(rootView: rootView)
        passesThrough = false
        acceptsFirstClick = true
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        acceptsFirstClick || super.acceptsFirstMouse(for: event)
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        passesThrough ? nil : super.hitTest(point)
    }
}

private struct FullScreenCaptureButton: View {
    let action: () -> Void
    let hoverChanged: (Bool) -> Void
    @ObservedObject private var l10n = L10n.shared
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Label(FeatureStrings.screenshot(l10n.language).fullScreenCaptureButton,
                  systemImage: "rectangle.inset.filled")
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 14)
                .frame(minHeight: 32)
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .background(CaptureChromeBackdrop(
            material: .regularMaterial,
            shape: Capsule(style: .continuous)))
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(isHovered ? 0.34 : 0.12),
                              lineWidth: isHovered ? 1.5 : 1)
        }
        .scaleEffect(isHovered ? 1.02 : 1)
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .onHover {
            isHovered = $0
            hoverChanged($0)
        }
        .shadow(color: .black.opacity(0.20), radius: 12, y: 5)
        .help(FeatureStrings.screenshot(l10n.language).fullScreenShortcutTitle)
        .accessibilityLabel(FeatureStrings.screenshot(l10n.language).fullScreenCaptureButton)
    }
}

/// The backing plate the capture chrome draws behind its text.
///
/// The shared `HUDBackdrop` cannot serve here: its material blends with what
/// sits behind the window, and this chrome lives inside the overlay window,
/// which is opaque while it shows the frozen still. Blending there would read
/// the live desktop instead of the still the person is aiming at. The plate is
/// the part that fixes contrast anyway, so keep the material these panels
/// already draw and add only the plate over it.
private struct CaptureChromeBackdrop<S: Shape>: View {
    let material: Material
    let shape: S

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Reduced transparency already gives an opaque material, so the plate
    /// steps aside; otherwise it carries the same calibration the shared
    /// backdrop documents.
    private var plateOpacity: Double {
        guard !reduceTransparency else { return 0 }
        return HUDBackdrop.plateOpacity(dark: colorScheme == .dark)
    }

    var body: some View {
        shape.fill(material)
            .overlay(shape.fill(colorScheme == .dark ? Color.black : Color.white)
                        .opacity(plateOpacity))
    }
}

private struct CaptureGuideView: View {
    let strings: ScreenshotFeatureStrings
    let purpose: String?
    let isFrozen: Bool
    let offersScrollingCapture: Bool
    let offersRepeatLastRegion: Bool
    let requiresDraggedRegion: Bool
    let scrollingCaptureEnabled: Bool
    let loupeEnabled: Bool
    let screenCaptureOptions: ScreenCaptureSelectionOptions?

    var body: some View {
        if let screenCaptureOptions {
            UnifiedCaptureGuideContent(strings: strings,
                                       isFrozen: isFrozen,
                                       options: screenCaptureOptions,
                                       offersScrollingCapture: offersScrollingCapture,
                                       offersRepeatLastRegion: offersRepeatLastRegion,
                                       scrollingCaptureEnabled: scrollingCaptureEnabled,
                                       loupeEnabled: loupeEnabled)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(true)
        } else {
            standardGuide
        }
    }

    private var standardGuide: some View {
        HStack(spacing: 12) {
            Image(systemName: "viewfinder")
                .font(.system(size: 17, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 8)
            HStack(spacing: 7) {
                if !requiresDraggedRegion && !scrollingCaptureEnabled {
                    CaptureKeyHint(key: "↩", icon: "rectangle.inset.filled")
                }
                if offersScrollingCapture {
                    CaptureKeyHint(key: scrollingCaptureEnabled ? "S on" : "S",
                                   icon: "rectangle.stack")
                }
                CaptureKeyHint(key: loupeEnabled ? "Z on" : "Z",
                               icon: "plus.magnifyingglass")
                if loupeEnabled {
                    CaptureKeyHint(key: "C", icon: "doc.on.doc")
                }
                if offersRepeatLastRegion {
                    CaptureKeyHint(key: "R", icon: "rectangle.dashed")
                }
                CaptureKeyHint(key: "esc", icon: "xmark")
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CaptureChromeBackdrop(
            material: .regularMaterial,
            shape: RoundedRectangle(cornerRadius: 16, style: .continuous)))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.22), radius: 18, y: 7)
        .allowsHitTesting(false)
    }

    private var title: String {
        guard let purpose, !purpose.isEmpty else { return strings.hintDrag }
        return purpose
    }

    private var subtitle: String {
        let base = requiresDraggedRegion || scrollingCaptureEnabled
            ? strings.scrollingCaptureSelectionHint
            : isFrozen ? strings.frozenSelectionHint
            : purpose?.isEmpty == false
            ? strings.hintDrag + "  ·  " + strings.hintClick
            : strings.hintClick
        guard offersScrollingCapture else { return base }
        let scrolling = scrollingCaptureEnabled
            ? strings.scrollingCaptureHintOn
            : strings.scrollingCaptureHintOff
        return base + "  ·  " + scrolling
    }

}

private struct UnifiedCaptureGuideContent: View {
    let strings: ScreenshotFeatureStrings
    let isFrozen: Bool
    @ObservedObject var options: ScreenCaptureSelectionOptions
    @ObservedObject private var l10n = L10n.shared
    let offersScrollingCapture: Bool
    let offersRepeatLastRegion: Bool
    let scrollingCaptureEnabled: Bool
    let loupeEnabled: Bool
    @State private var hoveredTool: ScreenCaptureTool?

    var body: some View {
        VStack(spacing: 8) {
            if options.showsCaptureMenu {
                HStack(spacing: 8) {
                    captureModePalette
                    escapeHint
                }
            }
            HStack(spacing: 8) {
                contextualGuide
                if !options.showsCaptureMenu {
                    escapeHint
                }
            }
            RecorderSelectionAudioControls(options: options.recorderAudio)
                .opacity(options.selectedTool == .recording ? 1 : 0)
                .allowsHitTesting(options.selectedTool == .recording)
                .accessibilityHidden(options.selectedTool != .recording)
        }
    }

    private var contextualGuide: some View {
        HStack(spacing: 7) {
            Text(subtitle)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .help(options.selectedTool == .text ? l10n.s.ocrCaption
                      : options.selectedTool == .qr ? l10n.s.qrScanCaption
                      : subtitle)
            if options.showsCaptureMenu, options.availableTools.count > 1 {
                CaptureKeyHint(key: options.availableTools.map(\.shortcutKey).joined(separator: " "), icon: "keyboard")
            }
            if options.selectedTool != .color {
                if !scrollingCaptureEnabled || options.selectedTool == .scrolling {
                    CaptureKeyHint(key: "↩", icon: "rectangle.inset.filled")
                }
                if offersScrollingCapture {
                    CaptureKeyHint(key: scrollingCaptureEnabled ? "S on" : "S",
                                   icon: "rectangle.stack")
                }
                CaptureKeyHint(key: loupeEnabled ? "Z on" : "Z",
                               icon: "plus.magnifyingglass")
                if loupeEnabled {
                    CaptureKeyHint(key: "C", icon: "doc.on.doc")
                }
                if offersRepeatLastRegion {
                    CaptureKeyHint(key: "R", icon: "rectangle.dashed")
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(CaptureChromeBackdrop(material: .ultraThinMaterial,
                                          shape: Capsule(style: .continuous)))
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
    }

    private var escapeHint: some View {
        HStack(spacing: 5) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
            Text("esc")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(height: options.showsCaptureMenu ? 56 : 30)
        .background(CaptureChromeBackdrop(
            material: .regularMaterial,
            shape: RoundedRectangle(cornerRadius: 14, style: .continuous)))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
    }

    private var captureModePalette: some View {
        HStack(spacing: 2) {
            ForEach(options.availableTools, id: \.self) { tool in
                captureModeButton(tool)
            }
        }
        .padding(4)
        .background(CaptureChromeBackdrop(
            material: .regularMaterial,
            shape: RoundedRectangle(cornerRadius: 14, style: .continuous)))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
    }

    private func captureModeButton(_ tool: ScreenCaptureTool) -> some View {
        let selected = options.selectedTool == tool
        let hovered = hoveredTool == tool
        let title = tool.settingsTitle(l10n.s, language: l10n.language)
        return Button {
            // Animating this publishes the new tool through the hosting view
            // that fills the display. That view then asks the window to adopt
            // the bar's size, and the window server scales the request.
            options.select(tool)
        } label: {
            VStack(spacing: 3) {
                HStack(spacing: 6) {
                    Text(tool.shortcutKey)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .frame(width: 19, height: 19)
                        .background(selected ? Color.accentColor : Color.primary.opacity(0.11),
                                    in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    Image(systemName: tool.systemImageName)
                        .font(.system(size: 13, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                }
                Text(title)
                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .foregroundStyle(selected ? Color.primary : Color.primary.opacity(0.78))
            .frame(width: 116, height: 48)
            .background(selected ? Color.accentColor.opacity(0.16)
                        : Color.primary.opacity(hovered ? 0.08 : 0.035),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(selected ? 0.48 : 0), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                hoveredTool = hovering ? tool : nil
            }
        }
        .help("\(title) (\(tool.shortcutKey))")
        .accessibilityLabel(title)
        .accessibilityValue(tool.shortcutKey)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var subtitle: String {
        switch options.selectedTool {
        case .screenshot:
            if scrollingCaptureEnabled { return strings.scrollingCaptureSelectionHint }
            let base = isFrozen ? strings.frozenSelectionHint : strings.hintDrag + "  ·  " + strings.hintClick
            guard offersScrollingCapture else { return base }
            return base + "  ·  " + strings.scrollingCaptureHintOff
        case .scrolling:
            return strings.scrollingCaptureSelectionHint + "  ·  " + strings.hintClick
        case .recording:
            return FeatureStrings.recorder(l10n.language).selectionPurpose
                + "  ·  " + strings.hintDrag + "  ·  " + strings.hintClick
        case .text:
            return isFrozen ? l10n.s.ocrName + "  ·  " + strings.frozenSelectionHint : l10n.s.ocrCaption
        case .qr:
            return isFrozen ? l10n.s.qrScanName + "  ·  " + strings.frozenSelectionHint : l10n.s.qrScanCaption
        case .color:
            return l10n.s.colorPickerCaption
        }
    }
}

private struct CaptureKeyHint: View {
    let key: String
    let icon: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
            Text(key)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(Color.primary.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

private struct RecorderSelectionAudioControls: View {
    @ObservedObject var options: RecorderSelectionAudioOptions
    @ObservedObject private var l10n = L10n.shared

    private var strings: RecorderFeatureStrings { FeatureStrings.recorder(l10n.language) }

    var body: some View {
        HStack(spacing: 8) {
            Toggle(isOn: $options.systemAudio) {
                Label(strings.systemAudioTrackLabel, systemImage: "speaker.wave.2.fill")
            }
            Toggle(isOn: $options.microphone) {
                Label(strings.microphoneTrackLabel, systemImage: "mic.fill")
            }
        }
        .toggleStyle(.button)
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(4)
        .background(CaptureChromeBackdrop(material: .regularMaterial,
                                          shape: Capsule(style: .continuous)))
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
    }
}
