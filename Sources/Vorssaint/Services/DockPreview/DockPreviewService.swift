// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import SwiftUI

@discardableResult
private func requestDockPreviewApplicationQuit(_ app: NSRunningApplication) -> Bool {
    guard !app.isTerminated else { return false }
    return app.terminate()
}

/// A SwiftUI context click can open its menu inside sendEvent even when
/// NSApp.currentEvent has no window. Only the hover panel owns this fallback.
private final class DockPreviewHoverPanel: OverlayPanel {
    private(set) var isDispatchingContextClick = false

    override func sendEvent(_ event: NSEvent) {
        let previous = isDispatchingContextClick
        isDispatchingContextClick = event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        defer { isDispatchingContextClick = previous }
        super.sendEvent(event)
    }
}

final class DockPreviewService: ObservableObject {
    static let shared = DockPreviewService()

    @Published private(set) var isRunning = false
    @Published private(set) var appFilter = DockPreviewAppFilter()
    @Published private(set) var blockedReason: DockPreviewBlockedReason?
    /// The user’s auto-hide preference, excluding our temporary session hold.
    @Published private(set) var dockAutohide = false
    @Published private(set) var windows: [SwitcherItem] = []
    @Published private(set) var previews: [CGWindowID: CGImage] = [:]
    @Published private(set) var layout = DockPreviewSupport.layout(
        itemCount: 0, screenVisibleFrame: .zero, isPinned: false)
    @Published private(set) var selectedWindowID: CGWindowID?
    @Published private(set) var currentAppName: String?
    @Published private(set) var isPinned = false
    /// Which edge the Dock is on, so the panel can run its cards along it.
    @Published private(set) var orientation: DockPreviewOrientation = .bottom
    private var isDraggingWindow = false
    private var menuObservers: [NSObjectProtocol] = []
    private weak var trackingMenu: NSMenu?

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var settingsTimer: Timer?
    private let dockAutohideHold = DockAutohideHold()
    private var dockFrameRestoration: DockPreviewFrameRestoration?
    private var dockFrameRestorationGeneration = 0
    private var dockHoldObservers: [NSObjectProtocol] = []
    private var dockHoldInputTap: CFMachPort?
    private var dockHoldInputSource: CFRunLoopSource?
    private var pendingHover: PendingHover?
    private var pendingHide: DispatchWorkItem?
    private var previewCaptureTask: Task<Void, Never>?
    private var lastMoveSampledAt: TimeInterval = 0
    private var pendingMove: DispatchWorkItem?
    private var pendingMovePoint: CGPoint?
    private var pointerEventGeneration = 0
    private var lastAXMousePoint: CGPoint?
    private var lastAppKitMousePoint: CGPoint?
    private var panel: DockPreviewHoverPanel?
    private var currentSession: DockPreviewTarget?
    private var sessionIsCurrent: Bool { currentSession?.isCurrent == true }
    /// True once the cursor has reached the panel. Before this, the icon and
    /// corridor keep the session alive so the icon→panel hop survives; after it,
    /// only the panel keeps it alive, so returning to the Dock closes or switches
    /// instead of pinning the panel open on the icon (or, with auto-hide, on the
    /// ghost icon region at the screen edge).
    private var hasEnteredPanel = false
    private var activePanelFrame: CGRect?
    private var activeCorridor: HoverCorridor?
    private var activeIconFrame: CGRect?
    private var activeDockPreferences: DockPreviewPreferences?
    private var pendingMinimizeConfirmations: [CGWindowID: UUID] = [:]
    private var pinnedPanels: [UUID: DockPreviewPinnedPanel] = [:]
    private var pinnedPanelWindows: [UUID: NSPanel] = [:]
    private var dockPIDCache: pid_t?
    private var cachedPreferences: DockPreviewPreferences?
    private var currentSpaceOnly = false
    private var maxRows = DockPreviewSupport.configuredMaxRows
    private var spaceChangeObserver: NSObjectProtocol?

    private init() {}

    var isVisible: Bool {
        panel?.isVisible == true
    }

    func syncWithPreferences() {
        let freshMaxRows = DockPreviewSupport.configuredMaxRows
        if freshMaxRows != maxRows {
            maxRows = freshMaxRows
            resizePanelForCurrentWindows()
            for pinned in pinnedPanels.values { pinned.resizePanel() }
        }
        if !UserDefaults.standard.bool(forKey: DefaultsKey.dockPreviewKeepDockVisible),
           dockAutohideHold.isHolding {
            endSession()
        }
        updateAppFilter(DockPreviewAppFilter())
        let freshScope = UserDefaults.standard.bool(forKey: DefaultsKey.dockPreviewCurrentSpaceOnly)
        if freshScope != currentSpaceOnly {
            currentSpaceOnly = freshScope
            endSession()
            // Pinned panels pick up the new scope on their existing refresh timer.
        }
        let enabled = AppFeature.dockPreview.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.dockPreviewEnabled)
        cachedPreferences = readDockPreferences()
        dockAutohide = cachedPreferences?.autohide ?? false

        if enabled {
            startSettingsTimer()
        } else {
            stopSettingsTimer()
        }

        let availability = DockPreviewSupport.availability(
            enabled: enabled,
            hasAccessibility: Permissions.shared.accessibility,
            hasScreenRecording: Permissions.shared.screenRecording,
            preferences: cachedPreferences
        )
        blockedReason = availability.blockedReason

        guard availability.canRun else {
            stopTap()
            endSession()
            closeAllPinnedPanels()
            isRunning = false
            return
        }

        if dockProcessID() == nil {
            blockedReason = .dockUnavailable
            stopTap()
            endSession()
            closeAllPinnedPanels()
            isRunning = false
            return
        }

        startTap()
        syncSpaceObservation()
    }

    private func updateAppFilter(_ filter: DockPreviewAppFilter) {
        guard filter != appFilter else { return }
        appFilter = filter
        pointerEventGeneration &+= 1
        cancelPendingMove()
        cancelPendingHover()
        for (id, pinned) in pinnedPanels where !filter.allows(pinned.target.app.bundleIdentifier)
            || !pinned.target.isCurrent {
            closePinnedPanel(id)
        }
        if let currentSession, !filter.allows(currentSession.app.bundleIdentifier) || !currentSession.isCurrent {
            endSession()
        }
    }

    private func syncSpaceObservation() {
        guard isRunning, currentSpaceOnly else {
            stopSpaceObservation()
            return
        }
        guard spaceChangeObserver == nil else { return }
        spaceChangeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.isRunning, self.currentSpaceOnly,
                  !self.isDraggingWindow else { return }
            // Invalidate both the open list and a hover prefetched on the old
            // desktop. Pinned panels keep their existing refresh cycle.
            self.endSession()
        }
    }

    private func stopSpaceObservation() {
        if let spaceChangeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceChangeObserver)
        }
        spaceChangeObserver = nil
    }

    func stop() {
        stopSettingsTimer()
        stopTap()
        endSession()
        closeAllPinnedPanels()
        isRunning = false
        blockedReason = nil
    }

    func preview(_ item: SwitcherItem) {
        guard isVisible, windows.contains(item) else { return }
        cancelPendingHide()
        selectedWindowID = item.windowID
    }

    /// Whether a preview panel (session or pinned) covers the given top-left-
    /// origin global point. DockClickService asks before treating a click near
    /// the Dock as an icon click: panels can dip into the Dock's edge band and
    /// their card clicks must stay theirs. Main-thread only, like all panel
    /// state here.
    func panelCovers(axPoint: CGPoint) -> Bool {
        // AppKit owns the click while tracking, even above a Dock icon.
        if trackingMenu != nil { return true }
        let point = appKitPoint(fromAX: axPoint)
        if isVisible, activePanelFrame?.contains(point) == true { return true }
        return pinnedPanelWindows.values.contains { $0.isVisible && $0.frame.contains(point) }
    }

    /// A Dock icon click was handled — and swallowed — by DockClickService, so
    /// the listen-only tap here never sees that mouseDown. Mirror what a native
    /// Dock click does to the session so the panel cannot stay open with stale
    /// window state.
    func dockClickWasHandled() {
        guard trackingMenu == nil else { return }
        cancelPendingHover()
        guard isVisible else { return }
        let decision = DockPreviewSupport.mouseDownDecision(isVisible: isVisible,
                                                            isPinned: isPinned,
                                                            isInsidePanel: false)
        if decision.shouldEndSession {
            endSession()
        } else {
            cancelPendingHide()
        }
    }

    func endPreview(_ item: SwitcherItem) {
        guard isVisible else { return }
        guard selectedWindowID == item.windowID else { return }
        selectedWindowID = nil
    }

    func commit(_ item: SwitcherItem) {
        guard sessionIsCurrent, windows.contains(item) else { return }
        let generation = dockFrameRestorationGeneration
        let restoreFrame = dockFrameRestoration?.restoration(for: item) { [weak self] in
            self?.isRunning == true && self?.dockFrameRestorationGeneration == generation
        }
        endSession()
        guard WindowEnumerator.dockPreviewMayActivate(item) else { return }
        // The app in front keeps the delayed focus handoff settling; it is
        // not a session source, so minimizing the window later leaves it be.
        WindowActivator.activate(
            item,
            handoffSourcePID: NSWorkspace.shared.frontmostApplication?.processIdentifier
        )
        restoreFrame?()
    }

    func closePreviewPanel() {
        guard isVisible else { return }
        endSession()
    }

    /// A menu or gesture can outlive its cards. A reused panel may already
    /// show a new instance with the same window identifiers.
    func sessionOwner() -> () -> DockPreviewService? {
        { [weak self, weak session = currentSession] in
            guard let self, let session, currentSession === session else { return nil }
            return self
        }
    }

    func closeWindow(_ item: SwitcherItem) {
        close(item, quitAppOnClose: false)
    }

    func close(_ item: SwitcherItem) {
        close(item, quitAppOnClose: UserDefaults.standard.bool(forKey: DefaultsKey.dockPreviewQuitAppOnClose))
    }

    private func close(_ item: SwitcherItem, quitAppOnClose: Bool) {
        guard isVisible, let session = currentSession, session.isCurrent,
              windows.contains(item),
              let windowID = item.windowID
        else { return }

        DockPreviewSupport.performCloseAction(
            quitAppOnClose: quitAppOnClose,
            requestQuit: { [weak self] in
                let accepted = requestDockPreviewApplicationQuit(session.app)
                guard self?.currentSession === session else { return accepted }
                if accepted { self?.endSession() }
                return accepted
            },
            closeWindow: {
                guard currentSession === session, session.isCurrent else { return }
                WindowActivator.closeWindowIncludingHiddenState(item) { [weak self] didClose in
                    guard didClose, let self, self.currentSession === session else { return }
                    if self.selectedWindowID == windowID {
                        self.selectedWindowID = nil
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                        guard let self, self.currentSession === session else { return }
                        self.finishClosing(item, windowID: windowID, attempt: 0)
                    }
                }
            }
        )
    }

    func toggleMinimized(_ item: SwitcherItem) {
        guard isVisible, sessionIsCurrent,
              windows.contains(item),
              let windowID = item.windowID,
              !item.isFullscreen
        else { return }

        let shouldMinimize = !item.isMinimized
        guard WindowActivator.setWindowMinimized(shouldMinimize,
                                                 windowID: windowID,
                                                 pid: item.windowOwnerPID) else { return }
        scheduleMinimizeConfirmation(windowID: windowID,
                                     pid: item.windowOwnerPID,
                                     minimized: shouldMinimize,
                                     attempt: 0)
    }

    // MARK: - Drag to place

    /// Lifts a preview card into a pointer-following stand-in. The real window
    /// is not touched until the drop, so an abandoned drag changes nothing.
    ///
    /// Minimized and fullscreen windows are refused: a minimized window has no
    /// on-screen position to aim at, and a fullscreen one owns its Space and
    /// ignores the position it is given.
    func beginWindowDrag(_ item: SwitcherItem) {
        guard isVisible, sessionIsCurrent, trackingMenu == nil,
              windows.contains(item),
              DockPreviewSupport.canDragToPlace(hasWindowID: item.windowID != nil,
                                                isFullscreen: item.isFullscreen),
              let image = item.previewWindowID.flatMap({ previews[$0] })
        else { return }

        isDraggingWindow = true
        releaseDockAutohideHold()
        cancelPendingHide()
        cancelPendingHover()
        DockPreviewDragGhost.shared.begin(image: image, at: NSEvent.mouseLocation)
    }

    func updateWindowDrag() {
        guard isDraggingWindow else { return }
        DockPreviewDragGhost.shared.move(to: NSEvent.mouseLocation)
    }

    /// Drops the window where the stand-in was: its top-left corner goes to the
    /// pointer and the window keeps the size the user gave it, restored and
    /// carried to this desktop if it was somewhere else. The session ends
    /// either way, so a drop that could not move the window still gets the user
    /// out of the panel instead of leaving it hanging over the desktop.
    func endWindowDrag(_ item: SwitcherItem) {
        guard isDraggingWindow else { return }
        isDraggingWindow = false
        DockPreviewDragGhost.shared.end()

        guard sessionIsCurrent, item.windowID != nil else {
            endSession()
            return
        }
        let pointer = NSEvent.mouseLocation
        let visibleFrame = (NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
            ?? NSScreen.withMouse)?.visibleFrame ?? .zero
        let origin = axPoint(fromAppKit: DockPreviewSupport.dragOrigin(
            pointer: pointer,
            windowSize: item.frame.size,
            visibleFrame: visibleFrame
        ))
        let moved = WindowActivator.place(item, origin: origin, pointer: pointer)
        endSession()
        if moved {
            WindowActivator.activate(
                item,
                handoffSourcePID: NSWorkspace.shared.frontmostApplication?.processIdentifier
            )
            WindowActivator.focusPlacedWindow(item)
        }
    }

    func togglePinned() {
        guard let session = currentSession, isVisible, let panel, !windows.isEmpty else { return }
        if session.isCurrent, appFilter.allows(session.app.bundleIdentifier) {
            createPinnedPanel(for: session, from: panel.frame)
        }
        if currentSession === session { endSession() }
    }

    func selectPreviousWindow() {
        selectAdjacentWindow(offset: -1)
    }

    func selectNextWindow() {
        selectAdjacentWindow(offset: 1)
    }

    private func selectAdjacentWindow(offset: Int) {
        guard isVisible, windows.count > 1 else { return }
        let ids = windows.compactMap(\.windowID)
        guard let nextWindowID = DockPreviewSupport.adjacentWindowID(selectedWindowID: selectedWindowID,
                                                                     windowIDs: ids,
                                                                     offset: offset),
              let next = windows.first(where: { $0.windowID == nextWindowID })
        else { return }
        preview(next)
    }

    // MARK: - Event tap

    private func startTap() {
        guard tap == nil else {
            isRunning = true
            return
        }

        let mask = CGEventMask(1 << CGEventType.mouseMoved.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.otherMouseDown.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let service = Unmanaged<DockPreviewService>.fromOpaque(userInfo).takeUnretainedValue()
                return service.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            isRunning = false
            blockedReason = .missingAccessibility
            return
        }

        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
    }

    private func stopTap() {
        stopSpaceObservation()
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        runLoopSource = nil
        cancelPendingHover()
        cancelPendingMove()
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        let point = event.location
        // The tap sees every mouse move on the whole screen, and nearly all of
        // them happen far from the Dock with nothing open — paying a closure
        // allocation and a main-queue hop for each one keeps the CPU warm all
        // day. The tap's run-loop source lives on the main run loop, so this
        // callback already runs on the main thread and may read panel state
        // and settle those moves synchronously for free.
        if type == .mouseMoved {
            if discardFarMouseMove(axPoint: point) {
                cancelPendingMove()
                return Unmanaged.passUnretained(event)
            }
            guard admitMouseMove(axPoint: point) else {
                return Unmanaged.passUnretained(event)
            }
        } else {
            cancelPendingMove()
        }
        let generation = pointerEventGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self, self.pointerEventGeneration == generation else { return }
            self.handleOnMain(type: type, axPoint: point)
        }
        return Unmanaged.passUnretained(event)
    }

    /// The synchronous twin of handleMouseMoved's cheapest path: no session on
    /// screen, no hover pending and the cursor outside the Dock's edge strip
    /// means the move only needs its position recorded (the deferred hide and
    /// switch re-confirmations read these) — everything else falls through to
    /// the full handler.
    private func discardFarMouseMove(axPoint: CGPoint) -> Bool {
        // Nothing checks whether the tap is running: the only caller is the tap
        // callback, which cannot run unless it is.
        guard !isVisible, pendingHover == nil else { return false }
        let point = appKitPoint(fromAX: axPoint)
        guard !isNearDock(point) else { return false }
        lastAXMousePoint = axPoint
        lastAppKitMousePoint = point
        return true
    }

    /// Lets one move per display frame reach the AX path and retains the
    /// newest dropped point, so a cursor that comes to rest still opens the
    /// intended preview.
    private func admitMouseMove(axPoint: CGPoint) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastMoveSampledAt < DockPreviewSupport.mouseMoveSampleInterval else {
            lastMoveSampledAt = now
            cancelPendingMove()
            return true
        }
        pendingMovePoint = axPoint
        guard pendingMove == nil else { return false }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingMove = nil
            self.lastMoveSampledAt = ProcessInfo.processInfo.systemUptime
            guard let point = self.pendingMovePoint else { return }
            self.pendingMovePoint = nil
            self.handleOnMain(type: .mouseMoved, axPoint: point)
        }
        pendingMove = work
        DispatchQueue.main.asyncAfter(deadline: .now() + DockPreviewSupport.mouseMoveSampleInterval,
                                      execute: work)
        return false
    }

    private func cancelPendingMove() {
        pendingMove?.cancel()
        pendingMove = nil
        pendingMovePoint = nil
    }

    private func handleOnMain(type: CGEventType, axPoint: CGPoint) {
        guard isRunning, trackingMenu == nil else { return }
        switch type {
        case .mouseMoved:
            handleMouseMoved(axPoint)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            handleMouseDown(axPoint)
        default:
            break
        }
    }

    private func handleMouseMoved(_ axPoint: CGPoint) {
        // A drag owns the pointer until it lifts. Without this the pointer
        // leaving the panel would arm the hide, and passing over another Dock
        // icon would swap the panel out from under the window being carried.
        guard !isDraggingWindow else { return }
        lastAXMousePoint = axPoint
        let point = appKitPoint(fromAX: axPoint)
        lastAppKitMousePoint = point

        if isVisible {
            if isPinned {
                switch currentZone(point: point, axPoint: axPoint) {
                case .panel:
                    hasEnteredPanel = true
                case .openingPath, .ownIcon, .otherIcon, .outside:
                    break
                }
                cancelPendingHide()
                cancelPendingHover()
                return
            }
            switch currentZone(point: point, axPoint: axPoint) {
            case .panel:
                hasEnteredPanel = true
                cancelPendingHide()
                cancelPendingHover()
            case .openingPath:
                // Crossing from the icon up to the panel — keep it alive.
                cancelPendingHide()
                cancelPendingHover()
            case .ownIcon:
                if hasEnteredPanel {
                    // Back on our own icon after using the panel: let it close so
                    // the Dock is free again. Moving to another icon still switches.
                    scheduleHideIfStillOutside()
                } else {
                    // Still resting on the icon that opened it, before reaching
                    // the panel — hold it open.
                    cancelPendingHide()
                    cancelPendingHover()
                }
            case .otherIcon(let hit):
                cancelPendingHide()
                scheduleHover(hit, delay: DockPreviewSupport.switchDelay)
            case .outside:
                // Don't cancel a half-armed switch here: a brief skip over dead
                // space on the way to another icon shouldn't starve it — it
                // re-confirms the cursor is on the icon before it fires anyway.
                scheduleHideIfStillOutside()
            }
            return
        }

        if let pendingHover,
           pendingHover.iconFrame.insetBy(dx: -6, dy: -6).contains(point),
           appFilter.scope == .all || pendingHover.iconFrame.contains(point) {
            return
        }

        // Only pay for an Accessibility hit-test when the cursor is in the Dock's
        // edge strip; running it on every move across the whole screen hammers AX.
        guard isNearDock(point) else {
            cancelPendingHover()
            return
        }

        guard let hit = dockHit(at: axPoint), appFilter.allows(hit.app.bundleIdentifier) else {
            cancelPendingHover()
            return
        }
        scheduleHover(hit)
    }

    /// Whether the cursor sits within the Dock's edge strip, so the expensive
    /// `dockHit` Accessibility call is worth making. Errs toward `true` when the
    /// Dock geometry is unknown so detection never silently stops working.
    private func isNearDock(_ point: CGPoint) -> Bool {
        guard let preferences = cachedPreferences else { return true }
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
        guard let frame = screen?.frame else { return true }
        let band = DockPreviewSupport.dockProximityBand(tileSize: preferences.hoverTileSize)
        switch preferences.orientation {
        case .bottom: return point.y <= frame.minY + band
        case .left: return point.x <= frame.minX + band
        case .right: return point.x >= frame.maxX - band
        }
    }

    /// Where the cursor stands relative to the live session. The corridor only
    /// counts before the cursor has reached the panel (`hasEnteredPanel`); after
    /// that, only the panel itself keeps the session alive.
    private func currentZone(point: CGPoint, axPoint: CGPoint) -> Zone {
        if activePanelFrame?.insetBy(dx: -DockPreviewSupport.panelStayMargin,
                                     dy: -DockPreviewSupport.panelStayMargin).contains(point) == true {
            return .panel
        }
        // Hit-test the Dock before the corridor so landing on a neighbouring icon
        // hands the session over even where the corridor's margin grazes its edge —
        // but only within the Dock's strip, to keep the AX hit-test off the hot path.
        if isNearDock(point), let hit = dockHit(at: axPoint) {
            guard appFilter.allows(hit.app.bundleIdentifier) else { return .outside }
            return hit.app.isEqual(currentSession?.app) ? .ownIcon : .otherIcon(hit)
        }
        if !hasEnteredPanel, activeCorridor?.contains(point) == true { return .openingPath }
        return .outside
    }

    private func handleMouseDown(_ axPoint: CGPoint) {
        guard isVisible else {
            cancelPendingHover()
            return
        }

        let point = appKitPoint(fromAX: axPoint)
        let isInsidePanel = activePanelFrame?.contains(point) == true
        let initialDecision = DockPreviewSupport.mouseDownDecision(isVisible: isVisible,
                                                                   isPinned: isPinned,
                                                                   isInsidePanel: isInsidePanel)
        if !initialDecision.shouldEndSession {
            cancelPendingHide()
            cancelPendingHover()
            return
        }
        endSession()
    }

    private func scheduleHideIfStillOutside() {
        guard !isPinned, !isDraggingWindow else { return }
        guard pendingHide == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingHide = nil
            guard let point = self.lastAppKitMousePoint,
                  let axPoint = self.lastAXMousePoint else {
                self.endSession()
                return
            }
            switch self.currentZone(point: point, axPoint: axPoint) {
            case .panel, .openingPath:
                return
            case .ownIcon:
                // Closes only once the panel was actually used; an unentered
                // panel keeps resting on its opener icon.
                if self.hasEnteredPanel { self.endSession() }
            case .otherIcon(let hit):
                self.scheduleHover(hit, delay: DockPreviewSupport.switchDelay)
            case .outside:
                self.endSession()
            }
        }
        pendingHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + DockPreviewSupport.hideDelay, execute: work)
    }

    // MARK: - Sessions

    private var openDelay: TimeInterval {
        DockPreviewSupport.openDelay(
            milliseconds: UserDefaults.standard.integer(forKey: DefaultsKey.dockPreviewOpenDelay))
    }

    private func scheduleHover(_ hit: DockHit, delay: TimeInterval? = nil) {
        // Same app already arming: let the existing timer run to completion rather
        // than restarting it on every move, so a resting cursor isn't starved by
        // a one-frame Dock hit-test miss.
        if let pendingHover,
           hit.app.isEqual(pendingHover.target.app),
           pendingHover.iconFrame.insetBy(dx: -6, dy: -6).intersects(hit.iconFrame) {
            return
        }

        cancelPendingHover()
        let delay = delay ?? openDelay
        let token = UUID()
        let work = DispatchWorkItem { [weak self] in
            self?.beginHoverIfStillValid(token: token, initialHit: hit)
        }
        pendingHover = PendingHover(token: token, target: DockPreviewTarget(hit.app),
                                    iconFrame: hit.iconFrame, workItem: work)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        schedulePrefetch(token: token, delay: delay)
    }

    /// Reads the app's window list part-way through the arming delay, so the
    /// panel the timer opens has one ready instead of reading it on the way up.
    ///
    /// Skipped while a panel is up: a switch runs on a delay as short as the
    /// reading's own head start, so the reading would land the moment the
    /// cursor does, and a reading under way cannot be called back.
    private func schedulePrefetch(token: UUID, delay: TimeInterval) {
        guard !isVisible else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pendingHover?.token == token,
                  let target = self.pendingHover?.target,
                  self.appFilter.allows(target.app.bundleIdentifier), target.isCurrent else { return }
            let list = Self.previewableWindows(for: target.pid)
            // The list took Accessibility round trips to read: the hover it was
            // taken for can have been cancelled or handed on in the meantime.
            guard self.pendingHover?.token == token, target.isCurrent else { return }
            self.pendingHover?.windows = list
        }
        pendingHover?.prefetchWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + DockPreviewSupport.prefetchDelay(openDelay: delay),
                                      execute: work)
    }

    private static func previewableWindows(for pid: pid_t) -> [SwitcherItem] {
        let windows = WindowEnumerator.listWindowsForDockPreview(for: pid, maximumCount: 12)
            .filter { $0.windowID != nil }
        let order = DockPreviewWindowOrder.fromDefaults(
            orderByCreation: UserDefaults.standard.bool(forKey: DefaultsKey.dockPreviewOrderByCreation))
        return DockPreviewSupport.orderedWindows(windows, order: order)
    }

    private func beginHoverIfStillValid(token: UUID, initialHit: DockHit) {
        guard pendingHover?.token == token else { return }
        let point = lastAXMousePoint ?? axPoint(fromAppKit: initialHit.iconFrame.center)
        let currentHit = dockHit(at: point)
        guard pendingHover?.token == token else { return }
        guard let hit = currentHit, hit.app.isEqual(initialHit.app),
              hit.app.processIdentifier == pendingHover?.target.pid,
              appFilter.allows(hit.app.bundleIdentifier)
        else {
            cancelPendingHover()
            return
        }
        beginSession(hit)
    }

    private func beginSession(_ hit: DockHit) {
        guard isRunning, !(isPinned && isVisible), appFilter.allows(hit.app.bundleIdentifier) else { return }
        // A prefetched list counts only for the app it was taken for: a hover
        // handed over to a neighbouring icon must not open on the previous
        // app's windows.
        let token = pendingHover?.token
        let hover = pendingHover.flatMap { hit.app.isEqual($0.target.app) ? $0 : nil }
        let target = hover?.target ?? DockPreviewTarget(hit.app)
        guard target.isCurrent else {
            cancelPendingHover()
            return
        }
        let list = hover?.windows ?? Self.previewableWindows(for: target.pid)
        // A nested run loop during enumeration can cancel or replace this hover.
        guard pendingHover?.token == token, isRunning else { return }
        cancelPendingHover()
        cancelPendingHide()
        guard appFilter.allows(target.app.bundleIdentifier), hover?.windows != nil || target.isCurrent else { return }
        // An app with no real windows shows nothing; if a panel is already up
        // (the user moved here from another app), close it cleanly.
        guard !list.isEmpty else {
            if isVisible { endSession() }
            return
        }

        // Switching apps keeps the panel on screen and re-points it at the app
        // under the cursor without changing the frontmost application.
        if isVisible {
            tearDownVisuals()
        }

        currentSession = target
        isPinned = false
        hasEnteredPanel = false
        currentAppName = hit.app.localizedName ?? hit.app.bundleIdentifier ?? ""
        windows = list
        previews = Dictionary(uniqueKeysWithValues: list.compactMap { item in
            item.previewWindowID.flatMap { id in
                WindowPreviewProvider.shared.cachedPreview(for: id).map { (id, $0) }
            }
        })
        selectedWindowID = nil

        previewCaptureTask?.cancel()
        guard currentSession === target else { return }
        let task = WindowPreviewProvider.shared.refreshPreviews(
            for: list, maxPixelSize: 420 * PreviewSizing.scale,
            excludedAppsKey: DefaultsKey.windowPreviewExcludedApps
        ) { [weak self] windowID, image in
            guard let self, self.currentSession === target, self.isVisible, target.isCurrent,
                  self.windows.contains(where: { $0.previewWindowID == windowID }) else { return }
            self.previews[windowID] = image
        }
        guard currentSession === target, target.isCurrent else {
            task?.cancel()
            if currentSession === target { endSession() }
            return
        }
        previewCaptureTask = task

        if hit.preferences.autohide,
           UserDefaults.standard.bool(forKey: DefaultsKey.dockPreviewKeepDockVisible) {
            beginDockAutohideHold()
        }
        showPanel(for: hit, itemCount: list.count)
    }

    /// Fully ends the session and tears down the panel.
    private func endSession() {
        isDraggingWindow = false
        DockPreviewDragGhost.shared.end()
        cancelPendingHover()
        cancelPendingHide()
        previewCaptureTask?.cancel()
        previewCaptureTask = nil
        // Remove the surface before publishing empty content. During a Space
        // transition, an animated dismissal can otherwise carry a blank panel.
        panel?.orderOut(nil)
        releaseDockAutohideHold()
        tearDownVisuals()
        isPinned = false
    }

    /// Clears all per-app panel state while leaving the panel window available
    /// so the same session can be re-pointed during a Dock switch.
    private func tearDownVisuals() {
        stopMenuObservation()
        cancelPendingMinimizeConfirmations()

        windows = []
        previews = [:]
        selectedWindowID = nil
        currentAppName = nil
        currentSession = nil
        isPinned = false
        activePanelFrame = nil
        activeCorridor = nil
        activeIconFrame = nil
        activeDockPreferences = nil
    }

    private func cancelPendingHover() {
        pendingHover?.workItem.cancel()
        pendingHover?.prefetchWorkItem?.cancel()
        pendingHover = nil
    }

    private func cancelPendingHide() {
        pendingHide?.cancel()
        pendingHide = nil
    }

    private func cancelPendingMinimizeConfirmations() {
        pendingMinimizeConfirmations.removeAll()
    }

    private func scheduleMinimizeConfirmation(windowID: CGWindowID,
                                              pid: pid_t,
                                              minimized: Bool,
                                              attempt: Int) {
        let token = pendingMinimizeConfirmations[windowID] ?? UUID()
        pendingMinimizeConfirmations[windowID] = token
        let delay = DockPreviewMinimizeConfirmation.delay(for: attempt)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.confirmMinimizedState(windowID: windowID,
                                        pid: pid,
                                        minimized: minimized,
                                        attempt: attempt,
                                        token: token)
        }
    }

    private func confirmMinimizedState(windowID: CGWindowID,
                                       pid: pid_t,
                                       minimized: Bool,
                                       attempt: Int,
                                       token: UUID) {
        guard isVisible, sessionIsCurrent,
              pendingMinimizeConfirmations[windowID] == token,
              windows.contains(where: { $0.windowID == windowID })
        else { return }

        let isMinimized = WindowActivator.windowIsMinimized(windowID: windowID, pid: pid)
        if isMinimized == minimized {
            pendingMinimizeConfirmations.removeValue(forKey: windowID)
            applyMinimizedState(windowID: windowID,
                                minimized: minimized)
            return
        }

        guard attempt + 1 < DockPreviewMinimizeConfirmation.delays.count else {
            pendingMinimizeConfirmations.removeValue(forKey: windowID)
            applyMinimizedState(windowID: windowID,
                                minimized: isMinimized)
            return
        }

        _ = WindowActivator.setWindowMinimized(minimized, windowID: windowID, pid: pid)
        scheduleMinimizeConfirmation(windowID: windowID,
                                     pid: pid,
                                     minimized: minimized,
                                     attempt: attempt + 1)
    }

    private func applyMinimizedState(windowID: CGWindowID,
                                     minimized: Bool) {
        windows = windows.map { candidate in
            candidate.windowID == windowID ? candidate.withMinimized(minimized) : candidate
        }

        if minimized {
            if selectedWindowID == windowID {
                selectedWindowID = nil
            }
        } else {
            selectedWindowID = windowID
        }
    }

    private func finishClosing(_ item: SwitcherItem, windowID: CGWindowID, attempt: Int) {
        guard isVisible, let session = currentSession, session.isCurrent,
              session.pid == item.pid,
              windows.contains(where: { $0.windowID == windowID })
        else { return }

        let refreshed = WindowEnumerator.listWindows(for: item.pid, maximumCount: 12)
        guard currentSession === session else { return }
        guard !refreshed.contains(where: { $0.windowID == windowID }) else {
            guard attempt < 2 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, self.currentSession === session else { return }
                self.finishClosing(item, windowID: windowID, attempt: attempt + 1)
            }
            return
        }

        applyClosedWindowRemoval(windowID)
    }

    private func applyClosedWindowRemoval(_ closedWindowID: CGWindowID) {
        let state = DockPreviewSupport.closeState(
            afterRemoving: closedWindowID,
            windowIDs: windows.compactMap(\.windowID),
            selectedWindowID: selectedWindowID
        )
        let remaining = Set(state.remainingWindowIDs)

        windows = windows.filter { item in
            guard let windowID = item.windowID else { return false }
            return remaining.contains(windowID)
        }
        previews = previews.filter { remaining.contains($0.key) }
        selectedWindowID = state.selectedWindowID

        if state.shouldEndSession {
            endSession()
        } else {
            resizePanelForCurrentWindows()
        }
    }

    // MARK: - Panel

    private func showPanel(for hit: DockHit, itemCount: Int) {
        let panel = ensurePanel()
        let screenVisibleFrame = visibleFrameForScreen(containing: hit.iconFrame)
        layout = DockPreviewSupport.layout(itemCount: itemCount,
                                           screenVisibleFrame: screenVisibleFrame,
                                           isPinned: false,
                                           orientation: hit.preferences.orientation)
        let gap = hit.preferences.autohide ? DockPreviewSupport.autohidePanelGap : DockPreviewSupport.panelGap
        let frame = DockPreviewSupport.panelFrame(anchor: hit.iconFrame,
                                                  panelSize: layout.panelSize,
                                                  screenVisibleFrame: screenVisibleFrame,
                                                  orientation: hit.preferences.orientation,
                                                  gap: gap)
        activePanelFrame = frame
        activeCorridor = DockPreviewSupport.hoverCorridor(
            iconFrame: hit.iconFrame,
            panelFrame: frame,
            orientation: hit.preferences.orientation
        )
        // Resizing keeps the opening anchor even after the Dock auto-hides.
        activeIconFrame = hit.iconFrame
        activeDockPreferences = hit.preferences
        orientation = hit.preferences.orientation

        panel.setFrame(frame, display: true, animate: false)
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        panel.orderFrontRegardless()
        observePanelMenu()
    }

    // The card’s SwiftUI context menu extends beyond the panel. Keep the
    // session intact until AppKit finishes tracking that specific menu.
    private func observePanelMenu() {
        guard menuObservers.isEmpty else { return }
        let center = NotificationCenter.default
        let begin = center.addObserver(forName: NSMenu.didBeginTrackingNotification,
                                       object: nil, queue: .main) { [weak self] note in
            guard let self, self.isRunning, let panel = self.panel, panel.isVisible,
                  !self.isDraggingWindow, self.trackingMenu == nil,
                  let menu = note.object as? NSMenu, menu.supermenu == nil else { return }
            if let window = NSApp.currentEvent?.window {
                guard window === panel else { return }
            } else {
                guard panel.isDispatchingContextClick || panel.menu === menu
                    || panel.contentView?.menu === menu else { return }
            }
            // currentEvent can still be the last click in the hover panel
            // when another window opens its own menu programmatically.
            guard menu !== NSApp.mainMenu, !NSApp.windows.contains(where: {
                $0 !== panel && ($0.menu === menu || $0.contentView?.menu === menu)
            }) else { return }
            self.trackingMenu = menu
            self.hasEnteredPanel = true
            self.cancelPendingHide()
            self.cancelPendingHover()
            self.cancelPendingMove()
        }
        let end = center.addObserver(forName: NSMenu.didEndTrackingNotification,
                                     object: nil, queue: .main) { [weak self, weak begin] note in
            guard let self, let begin, self.menuObservers.first === begin,
                  let menu = note.object as? NSMenu, menu === self.trackingMenu else { return }
            // Discard the queued selection click. AppKit can end tracking
            // before sending the action, so let that action use its session
            // before looking up the icon under the now stationary pointer.
            self.pointerEventGeneration &+= 1
            self.cancelPendingMove()
            self.trackingMenu = nil
            let generation = self.pointerEventGeneration
            RunLoop.main.perform(inModes: [.default]) { [weak self, weak begin] in
                guard let self, let begin, self.menuObservers.first === begin,
                      self.pointerEventGeneration == generation,
                      self.isRunning, self.isVisible, self.trackingMenu == nil else { return }
                self.handleMouseMoved(self.axPoint(fromAppKit: NSEvent.mouseLocation))
            }
        }
        menuObservers = [begin, end]
    }

    private func stopMenuObservation() {
        guard !menuObservers.isEmpty else { return }
        for observer in menuObservers { NotificationCenter.default.removeObserver(observer) }
        menuObservers.removeAll()
        if trackingMenu != nil {
            trackingMenu = nil
            pointerEventGeneration &+= 1
            cancelPendingMove()
        }
    }

    private func resizePanelForCurrentWindows() {
        guard let panel,
              panel.isVisible,
              let iconFrame = activeIconFrame,
              let preferences = activeDockPreferences
        else { return }

        let screenVisibleFrame = visibleFrameForScreen(containing: iconFrame)
        layout = DockPreviewSupport.layout(itemCount: windows.count,
                                           screenVisibleFrame: screenVisibleFrame,
                                           isPinned: false,
                                           orientation: preferences.orientation)
        let gap = preferences.autohide ? DockPreviewSupport.autohidePanelGap : DockPreviewSupport.panelGap
        var frame = DockPreviewSupport.panelFrame(anchor: iconFrame,
                                                  panelSize: layout.panelSize,
                                                  screenVisibleFrame: screenVisibleFrame,
                                                  orientation: preferences.orientation,
                                                  gap: gap)
        // The Dock's work area can expand after it hides. Keep the panel's
        // Dock-facing edge where it opened, while still fitting the screen.
        switch preferences.orientation {
        case .bottom: frame.origin.y = panel.frame.minY
        case .left: frame.origin.x = panel.frame.minX
        case .right: frame.origin.x = panel.frame.maxX - frame.width
        }
        frame = clampedPanelFrame(frame)
        activePanelFrame = frame
        activeCorridor = DockPreviewSupport.hoverCorridor(
            iconFrame: iconFrame,
            panelFrame: frame,
            orientation: preferences.orientation
        )
        panel.setFrame(frame, display: true, animate: true)
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
    }

    private func beginDockAutohideHold() {
        guard dockHoldObservers.isEmpty, startDockHoldInputTap() else { return }
        dockFrameRestorationGeneration &+= 1
        let frameRestoration = DockPreviewFrameRestoration()
        guard dockAutohideHold.begin() else {
            stopDockHoldInputTap()
            return
        }
        dockFrameRestoration = frameRestoration
        let workspace = NSWorkspace.shared.notificationCenter
        let events = [NSWorkspace.activeSpaceDidChangeNotification,
                      NSWorkspace.willSleepNotification,
                      NSWorkspace.sessionDidResignActiveNotification]
        dockHoldObservers = events.map { name in
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.endSession()
            }
        }
    }

    // An active tap returns the original key only AFTER restoring the Dock.
    // A passive monitor or an async dispatch can restore after a system shortcut
    // has already changed auto-hide, overwriting the user's new choice.
    private func startDockHoldInputTap() -> Bool {
        guard dockHoldInputTap == nil else { return true }
        guard let tap = MainHandledTap.create(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << CGEventType.keyDown.rawValue,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let service = Unmanaged<DockPreviewService>.fromOpaque(userInfo).takeUnretainedValue()
                service.handleDockHoldInput(type: type)
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        dockHoldInputTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        dockHoldInputSource = source
        MainHandledTap.serve(source)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func handleDockHoldInput(type: CGEventType) {
        guard dockAutohideHold.isHolding else { return }
        if type == .keyDown, trackingMenu != nil {
            // Restore before a possible system shortcut, but let the menu
            // handle navigation, cancellation and selection on its own.
            releaseDockAutohideHold()
            return
        }
        if type == .keyDown || type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Discard a sampled mouse move that predates the key, so it cannot
            // reopen the hover immediately after keyboard use ended it.
            pointerEventGeneration &+= 1
            cancelPendingMove()
            endSession()
        }
    }

    private func stopDockHoldInputTap() {
        if let tap = dockHoldInputTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        MainHandledTap.retire(dockHoldInputTap, source: dockHoldInputSource)
        dockHoldInputTap = nil
        dockHoldInputSource = nil
    }

    private func releaseDockAutohideHold() {
        // Restore before invalidating an active input callback: detaching the
        // tap must never let its key reach the system ahead of this write.
        dockAutohideHold.end()
        dockFrameRestoration = nil
        stopDockHoldInputTap()
        for observer in dockHoldObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        dockHoldObservers.removeAll()
    }

    private func clampedPanelFrame(_ frame: CGRect) -> CGRect {
        let visibleFrame = visibleFrameForScreen(containing: frame)
        let padding = DockPreviewSupport.edgePadding
        let minX = visibleFrame.minX + padding
        let maxX = visibleFrame.maxX - frame.width - padding
        let minY = visibleFrame.minY + padding
        let maxY = visibleFrame.maxY - frame.height - padding

        func clamped(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
            min(max(value, lower), max(lower, upper))
        }

        return CGRect(x: clamped(frame.minX, lower: minX, upper: maxX),
                      y: clamped(frame.minY, lower: minY, upper: maxY),
                      width: frame.width,
                      height: frame.height)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let panel = DockPreviewHoverPanel(contentRect: .zero,
                                          styleMask: [.borderless, .nonactivatingPanel],
                                          backing: .buffered,
                                          defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentViewController = NSHostingController(rootView: DockPreviewPanelView(service: self))
        self.panel = panel
        return panel
    }

    private func createPinnedPanel(for target: DockPreviewTarget, from sourceFrame: CGRect) {
        let pinned = DockPreviewPinnedPanel(
            target: target,
            windows: windows,
            previews: previews,
            selectedWindowID: selectedWindowID,
            currentAppName: currentAppName,
            onClose: { [weak self] id in
                self?.closePinnedPanel(id)
            }
        )
        let panel = makePinnedPanel(for: pinned)
        pinned.panel = panel
        let frame = clampedPanelFrame(sourceFrame)

        guard currentSession === target, target.isCurrent else {
            pinned.invalidate()
            return
        }
        pinnedPanels[pinned.id] = pinned
        pinnedPanelWindows[pinned.id] = panel

        panel.setFrame(frame, display: true, animate: false)
        pinned.resizePanel()
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        if pinnedPanels[pinned.id] === pinned { panel.orderFrontRegardless() }
    }

    private func makePinnedPanel(for pinned: DockPreviewPinnedPanel) -> NSPanel {
        let panel = OverlayPanel(contentRect: .zero,
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered,
                                 defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentViewController = NSHostingController(rootView: DockPreviewPinnedPanelView(panel: pinned))
        return panel
    }

    private func closePinnedPanel(_ id: UUID) {
        pinnedPanels.removeValue(forKey: id)?.invalidate()
        if let panel = pinnedPanelWindows.removeValue(forKey: id) {
            panel.orderOut(nil)
            panel.contentViewController = nil
        }
    }

    private func closeAllPinnedPanels() {
        for id in Array(pinnedPanelWindows.keys) {
            closePinnedPanel(id)
        }
    }

    private func visibleFrameForScreen(containing rect: CGRect) -> CGRect {
        let point = rect.center
        return (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.withMouse)?.visibleFrame
            ?? NSScreen.pointerVisibleFrame
    }

    // MARK: - Dock hit testing

    private func dockHit(at axPoint: CGPoint) -> DockHit? {
        guard let preferences = cachedPreferences ?? readDockPreferences(),
              let dockPID = dockProcessID()
        else { return nil }

        // Asked only when a pass-through overlay covers the Dock, since only
        // the system-wide element can tell whose it is. Its answer is reused
        // when it turns out to be the Dock's.
        var overlayHit: AXUIElement?
        func systemWideHitProcessID() -> pid_t? {
            guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(),
                                                   Float(axPoint.x), Float(axPoint.y),
                                                   &overlayHit) == .success else { return nil }
            return overlayHit.flatMap { pid(of: $0) }
        }

        guard DockClickSupport.dockOwnsPoint(
            axPoint,
            windows: WindowServerSupport.onScreenWindows(),
            dockProcessID: dockPID,
            dockLayer: Int(CGWindowLevelForKey(.dockWindow)),
            ownProcessID: getpid(),
            accessibilityHitProcessID: systemWideHitProcessID
        ), let element = overlayHit ?? dockElement(at: axPoint, dockPID: dockPID) else { return nil }

        // Resolving by bundle comes first, for the whole chain. Only a tile
        // names a process, while the labels below read the same across the
        // tiles of an app that runs as several processes: letting a label match
        // answer first would collapse those tiles onto one instance and, by
        // returning here, keep the tile itself from ever being asked. Taking
        // the frame from the element that resolved also pins the panel to the
        // icon rather than to whatever sat under the pointer inside it.
        let chain = elementAndParents(from: element).filter { pid(of: $0) == dockPID }
        for candidate in chain {
            switch DockTileResolver.resolution(forTile: candidate) {
            case .instance(let app):
                guard let frame = appKitFrame(of: candidate) else { continue }
                return DockHit(app: app, iconFrame: frame, preferences: preferences)
            case .unpaired:
                return nil
            case .unknown:
                continue
            }
        }
        for candidate in chain {
            guard let frame = appKitFrame(of: candidate),
                  let app = applicationByLabel(forDockElement: candidate)
            else { continue }
            return DockHit(app: app, iconFrame: frame, preferences: preferences)
        }
        return nil
    }

    /// The Dock element under the pointer, asked of the Dock alone. The
    /// system-wide element would ask whichever app owns the window there, and
    /// the Dock strip's ownership margin reaches over the windows beside it,
    /// so a hung app next to the Dock stalled the main thread on every move
    /// until Accessibility gave up on it (issue #3208).
    private func dockElement(at axPoint: CGPoint, dockPID: pid_t) -> AXUIElement? {
        let dock = AXUIElementCreateApplication(dockPID)
        AXUIElementSetMessagingTimeout(dock, DockPreviewSupport.dockHitTimeout)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(dock, Float(axPoint.x), Float(axPoint.y),
                                               &element) == .success else { return nil }
        return element
    }

    /// Last resort for a Dock element whose chain named no bundle at all, or
    /// named one no running app owns. Labels cannot tell two processes of one
    /// app apart, so this only ever runs where there is nothing to tell apart.
    private func applicationByLabel(forDockElement element: AXUIElement) -> NSRunningApplication? {
        let labels = labelCandidates(from: element)
        guard !labels.isEmpty else { return nil }
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }
        return running.first { app in
            let names = [
                app.localizedName,
                app.bundleURL?.deletingPathExtension().lastPathComponent,
                app.bundleURL?.lastPathComponent.replacingOccurrences(of: ".app", with: ""),
            ].compactMap { $0 }.map(normalizeLabel)
            return labels.contains { label in names.contains(normalizeLabel(label)) }
        }
    }

    private func labelCandidates(from element: AXUIElement) -> [String] {
        var result: [String] = []
        for candidate in elementAndParents(from: element) {
            for attribute in [kAXTitleAttribute as String,
                              kAXDescriptionAttribute as String,
                              kAXHelpAttribute as String,
                              kAXValueAttribute as String] {
                if let value = stringAttribute(candidate, attribute), !value.isEmpty {
                    result.append(value)
                }
            }
        }
        return result
    }

    private func elementAndParents(from element: AXUIElement) -> [AXUIElement] {
        var result = [element]
        var current = element
        for _ in 0..<8 {
            guard let parent = elementAttribute(current, kAXParentAttribute as String) else { break }
            result.append(parent)
            current = parent
        }
        return result
    }

    private func dockProcessID() -> pid_t? {
        if let dockPIDCache,
           NSRunningApplication(processIdentifier: dockPIDCache)?.isTerminated == false {
            return dockPIDCache
        }
        let pid = NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier == "com.apple.dock"
        }?.processIdentifier
        dockPIDCache = pid
        return pid
    }

    // MARK: - Dock preferences

    private func startSettingsTimer() {
        guard settingsTimer == nil else { return }
        // This only tracks the user editing the Dock itself (position, size,
        // autohide, magnification) — rare events with no notification API.
        // Each poll copies the whole com.apple.dock domain, so it runs on a
        // slow beat and the full (tap/session/pid) resync below only happens
        // when something actually changed.
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            guard let self else { return }
            let fresh = self.readDockPreferences()
            // Resync on a real change — or while blocked, so a Dock that was
            // restarting (or briefly unavailable) still brings the tap back.
            if fresh != self.cachedPreferences || !self.isRunning {
                self.syncWithPreferences()
            } else {
                self.updateAppFilter(DockPreviewAppFilter())
            }
        }
        timer.tolerance = 2.5
        RunLoop.main.add(timer, forMode: .common)
        settingsTimer = timer
    }

    private func stopSettingsTimer() {
        settingsTimer?.invalidate()
        settingsTimer = nil
    }

    private func readDockPreferences() -> DockPreviewPreferences? {
        let domain = UserDefaults.standard.persistentDomain(forName: "com.apple.dock")
            ?? UserDefaults(suiteName: "com.apple.dock")?.dictionaryRepresentation()
        guard let domain, !domain.isEmpty else {
            return nil
        }
        return DockPreviewPreferences.sanitized(
            orientation: domain["orientation"] as? String,
            autohide: dockAutohideHold.isHolding ? true : boolValue(domain["autohide"]),
            tileSize: doubleValue(domain["tilesize"]),
            magnification: boolValue(domain["magnification"]),
            magnifiedTileSize: doubleValue(domain["largesize"])
        )
    }

    private func boolValue(_ value: Any?) -> Bool? {
        if let value = value as? Bool { return value }
        if let value = value as? NSNumber { return value.boolValue }
        if let value = value as? String {
            switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "1", "true", "yes": return true
            case "0", "false", "no": return false
            default: return nil
            }
        }
        return nil
    }

    private func doubleValue(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? CGFloat { return Double(value) }
        if let value = value as? NSNumber { return value.doubleValue }
        if let value = value as? String { return Double(value) }
        return nil
    }

    // MARK: - AX helpers

    private func pid(of element: AXUIElement) -> pid_t? {
        var pid = pid_t()
        guard AXUIElementGetPid(element, &pid) == .success else { return nil }
        return pid
    }

    private func appKitFrame(of element: AXUIElement) -> CGRect? {
        guard let origin = pointAttribute(element, kAXPositionAttribute as String),
              let size = sizeAttribute(element, kAXSizeAttribute as String),
              size.width > 0,
              size.height > 0
        else { return nil }
        return appKitFrame(fromAX: CGRect(origin: origin, size: size))
    }

    private func pointAttribute(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cgPoint else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(axValue, .cgPoint, &point) else { return nil }
        return point
    }

    private func sizeAttribute(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cgSize else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(axValue, .cgSize, &size) else { return nil }
        return size
    }

    private func elementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    private func stringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value
        else { return nil }
        return value as? String
    }

    private func normalizeLabel(_ value: String) -> String {
        let firstLine = value.components(separatedBy: .newlines).first ?? value
        return firstLine
            .replacingOccurrences(of: ".app", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private func appKitPoint(fromAX point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: menuBarScreenTopY - point.y)
    }

    private func axPoint(fromAppKit point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: menuBarScreenTopY - point.y)
    }

    private func appKitFrame(fromAX rect: CGRect) -> CGRect {
        CGRect(x: rect.minX,
               y: menuBarScreenTopY - rect.maxY,
               width: rect.width,
               height: rect.height)
    }

    private var menuBarScreenTopY: CGFloat {
        let menuBarScreen = NSScreen.screens.first {
            abs($0.frame.minX) < 0.5 && abs($0.frame.minY) < 0.5
        }
        return (menuBarScreen ?? NSScreen.main ?? NSScreen.screens.first)?.frame.maxY ?? 0
    }
}

private struct DockHit {
    let app: NSRunningApplication
    let iconFrame: CGRect
    let preferences: DockPreviewPreferences
}

private enum Zone {
    case panel
    case openingPath
    case ownIcon
    case otherIcon(DockHit)
    case outside
}

/// Keep the instance that owned the icon, including across the pin's timer.
/// A later process can have both the same PID and the same bundle identifier.
fileprivate final class DockPreviewTarget {
    let app: NSRunningApplication
    let pid: pid_t

    init(_ app: NSRunningApplication) {
        self.app = app
        pid = app.processIdentifier
    }

    var isCurrent: Bool {
        guard pid > 0, !app.isTerminated, let current = NSRunningApplication(processIdentifier: pid)
        else { return false }
        return !current.isTerminated && app.isEqual(current)
    }
}

private struct PendingHover {
    let token: UUID
    let target: DockPreviewTarget
    let iconFrame: CGRect
    let workItem: DispatchWorkItem
    /// The reading armed by `schedulePrefetch`. Nil until it lands, and dropped
    /// with the hover it belongs to.
    var prefetchWorkItem: DispatchWorkItem?
    var windows: [SwitcherItem]?
}

private enum DockPreviewMinimizeConfirmation {
    static let delays: [TimeInterval] = [0.04, 0.12, 0.28, 0.55]

    static func delay(for attempt: Int) -> TimeInterval {
        delays[min(max(0, attempt), delays.count - 1)]
    }
}

private extension CGRect {
    var center: CGPoint {
        CGPoint(x: midX, y: midY)
    }
}

final class DockPreviewPinnedPanel: ObservableObject, Identifiable {
    private static let refreshInterval: TimeInterval = 0.75
    private static let maximumWindowCount = 12

    let id = UUID()
    @Published private(set) var windows: [SwitcherItem]
    @Published private(set) var previews: [CGWindowID: CGImage]
    @Published private(set) var layout = DockPreviewSupport.layout(
        itemCount: 0, screenVisibleFrame: .zero, isPinned: false)
    @Published private(set) var selectedWindowID: CGWindowID?
    let currentAppName: String?

    weak var panel: NSPanel?

    fileprivate let target: DockPreviewTarget
    private var invalidated = false
    private let onClose: (UUID) -> Void
    private let previewProvider = WindowPreviewProvider()
    private var previewCaptureTask: Task<Void, Never>?
    private var refreshTimer: Timer?
    private var pendingMinimizeConfirmations: [CGWindowID: UUID] = [:]

    fileprivate init(target: DockPreviewTarget,
                     windows: [SwitcherItem],
                     previews: [CGWindowID: CGImage],
                     selectedWindowID: CGWindowID?,
                     currentAppName: String?,
                     onClose: @escaping (UUID) -> Void) {
        self.target = target
        self.windows = windows
        self.previews = previews
        self.selectedWindowID = selectedWindowID
        self.currentAppName = currentAppName
        self.onClose = onClose
        startRefreshTimer()
    }

    deinit { invalidate() }

    /// The hosting view or its menu may retain a detached model after removal.
    fileprivate func invalidate() {
        guard !invalidated else { return }
        invalidated = true
        refreshTimer?.invalidate()
        refreshTimer = nil
        pendingMinimizeConfirmations.removeAll()
        previewCaptureTask?.cancel()
        previewCaptureTask = nil
    }

    private func canUseTarget() -> Bool {
        guard !invalidated else { return false }
        guard target.isCurrent else {
            closePreviewPanel()
            return false
        }
        return true
    }

    func preview(_ item: SwitcherItem) {
        guard windows.contains(item) else { return }
        selectedWindowID = item.windowID
    }

    func endPreview(_ item: SwitcherItem) {
        guard selectedWindowID == item.windowID else { return }
    }

    func commit(_ item: SwitcherItem) {
        guard canUseTarget(), windows.contains(item) else { return }
        guard WindowEnumerator.dockPreviewMayActivate(item) else {
            refreshWindows()
            return
        }
        selectedWindowID = item.windowID
        WindowActivator.activate(
            item,
            handoffSourcePID: NSWorkspace.shared.frontmostApplication?.processIdentifier
        )
    }

    func closeWindow(_ item: SwitcherItem) {
        close(item, quitAppOnClose: false)
    }

    func close(_ item: SwitcherItem) {
        close(item, quitAppOnClose: UserDefaults.standard.bool(forKey: DefaultsKey.dockPreviewQuitAppOnClose))
    }

    private func close(_ item: SwitcherItem, quitAppOnClose: Bool) {
        guard canUseTarget(), windows.contains(item),
              let windowID = item.windowID
        else { return }

        DockPreviewSupport.performCloseAction(
            quitAppOnClose: quitAppOnClose,
            requestQuit: { [weak self, target] in
                let accepted = requestDockPreviewApplicationQuit(target.app)
                if accepted { self?.closePreviewPanel() }
                return accepted
            },
            closeWindow: {
                guard canUseTarget() else { return }
                WindowActivator.closeWindowIncludingHiddenState(item) { [weak self] didClose in
                    guard didClose else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                        self?.finishClosing(item, windowID: windowID, attempt: 0)
                    }
                }
            }
        )
    }

    func toggleMinimized(_ item: SwitcherItem) {
        guard canUseTarget(), windows.contains(item),
              let windowID = item.windowID,
              !item.isFullscreen
        else { return }

        let shouldMinimize = !item.isMinimized
        guard WindowActivator.setWindowMinimized(shouldMinimize,
                                                 windowID: windowID,
                                                 pid: item.windowOwnerPID) else { return }
        scheduleMinimizeConfirmation(windowID: windowID,
                                     pid: item.windowOwnerPID,
                                     minimized: shouldMinimize,
                                     attempt: 0)
    }

    func closePreviewPanel() {
        guard !invalidated else { return }
        invalidate()
        onClose(id)
    }

    func selectPreviousWindow() {
        selectAdjacentWindow(offset: -1)
    }

    func selectNextWindow() {
        selectAdjacentWindow(offset: 1)
    }

    private func selectAdjacentWindow(offset: Int) {
        let ids = windows.compactMap(\.windowID)
        guard let nextWindowID = DockPreviewSupport.adjacentWindowID(selectedWindowID: selectedWindowID,
                                                                     windowIDs: ids,
                                                                     offset: offset)
        else { return }
        selectedWindowID = nextWindowID
    }

    private func scheduleMinimizeConfirmation(windowID: CGWindowID,
                                              pid: pid_t,
                                              minimized: Bool,
                                              attempt: Int) {
        let token = pendingMinimizeConfirmations[windowID] ?? UUID()
        pendingMinimizeConfirmations[windowID] = token
        let delay = DockPreviewMinimizeConfirmation.delay(for: attempt)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.confirmMinimizedState(windowID: windowID,
                                        pid: pid,
                                        minimized: minimized,
                                        attempt: attempt,
                                        token: token)
        }
    }

    private func confirmMinimizedState(windowID: CGWindowID,
                                       pid: pid_t,
                                       minimized: Bool,
                                       attempt: Int,
                                       token: UUID) {
        guard canUseTarget(), pendingMinimizeConfirmations[windowID] == token,
              windows.contains(where: { $0.windowID == windowID })
        else { return }

        let isMinimized = WindowActivator.windowIsMinimized(windowID: windowID, pid: pid)
        if isMinimized == minimized {
            pendingMinimizeConfirmations.removeValue(forKey: windowID)
            applyMinimizedState(windowID: windowID, minimized: minimized)
            return
        }

        guard attempt + 1 < DockPreviewMinimizeConfirmation.delays.count else {
            pendingMinimizeConfirmations.removeValue(forKey: windowID)
            applyMinimizedState(windowID: windowID, minimized: isMinimized)
            return
        }

        _ = WindowActivator.setWindowMinimized(minimized, windowID: windowID, pid: pid)
        scheduleMinimizeConfirmation(windowID: windowID,
                                     pid: pid,
                                     minimized: minimized,
                                     attempt: attempt + 1)
    }

    private func applyMinimizedState(windowID: CGWindowID, minimized: Bool) {
        windows = windows.map { candidate in
            candidate.windowID == windowID ? candidate.withMinimized(minimized) : candidate
        }
        selectedWindowID = minimized ? nil : windowID
    }

    private func startRefreshTimer() {
        let timer = Timer(timeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            self?.refreshWindows()
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func refreshWindows() {
        guard canUseTarget() else { return }
        let previousIDs = windows.compactMap(\.windowID)
        let refreshed = DockPreviewSupport.orderedWindows(
            WindowEnumerator.listWindowsForDockPreview(for: target.pid, maximumCount: Self.maximumWindowCount)
                .filter { $0.windowID != nil },
            order: DockPreviewWindowOrder.fromDefaults(
                orderByCreation: UserDefaults.standard.bool(
                    forKey: DefaultsKey.dockPreviewOrderByCreation)))
        guard canUseTarget() else { return }
        guard !refreshed.isEmpty else {
            closePreviewPanel()
            return
        }

        let refreshedIDs = refreshed.compactMap(\.windowID)
        let windowIDsChanged = refreshedIDs != previousIDs
        let windowsChanged = refreshed != windows
        let missingPreview = refreshed.contains { item in
            guard let windowID = item.previewWindowID else { return false }
            return previews[windowID] == nil
        }
        guard windowIDsChanged || windowsChanged || missingPreview else { return }

        windows = refreshed
        previews = previews.filter { refreshedIDs.contains($0.key) }
        for item in refreshed {
            guard let windowID = item.previewWindowID,
                  previews[windowID] == nil,
                  let cached = WindowPreviewProvider.shared.cachedPreview(for: windowID)
            else { continue }
            previews[windowID] = cached
        }

        if let selectedWindowID, !refreshedIDs.contains(selectedWindowID) {
            self.selectedWindowID = refreshedIDs.first
        } else if selectedWindowID == nil {
            selectedWindowID = refreshedIDs.first
        }

        if windowIDsChanged {
            resizePanel()
        }
        refreshMissingPreviews(for: refreshed,
                               windowIDsChanged: windowIDsChanged,
                               missingPreview: missingPreview)
    }

    private func refreshMissingPreviews(for items: [SwitcherItem],
                                        windowIDsChanged: Bool,
                                        missingPreview: Bool) {
        guard !invalidated, windowIDsChanged || missingPreview else { return }

        previewCaptureTask?.cancel()
        let task = previewProvider.refreshPreviews(
            for: items, maxPixelSize: 420 * PreviewSizing.scale,
            excludedAppsKey: DefaultsKey.windowPreviewExcludedApps
        ) { [weak self] windowID, image in
            guard let self, self.canUseTarget(),
                  self.windows.contains(where: { $0.previewWindowID == windowID }) else { return }
            self.previews[windowID] = image
        }
        if invalidated { task?.cancel() } else { previewCaptureTask = task }
    }

    private func finishClosing(_ item: SwitcherItem, windowID: CGWindowID, attempt: Int) {
        guard canUseTarget(), windows.contains(where: { $0.windowID == windowID }) else { return }

        let refreshed = WindowEnumerator.listWindows(for: item.pid, maximumCount: 12)
        guard !invalidated else { return }
        guard !refreshed.contains(where: { $0.windowID == windowID }) else {
            guard attempt < 2 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.finishClosing(item, windowID: windowID, attempt: attempt + 1)
            }
            return
        }

        windows.removeAll { $0.windowID == windowID }
        previews.removeValue(forKey: windowID)
        if selectedWindowID == windowID {
            selectedWindowID = windows.first?.windowID
        }
        if windows.isEmpty {
            closePreviewPanel()
        } else {
            resizePanel()
        }
    }

    func resizePanel() {
        guard let panel else { return }
        layout = DockPreviewSupport.layout(itemCount: windows.count,
                                           screenVisibleFrame: visibleFrameForScreen(containing: panel.frame),
                                           isPinned: true)
        var frame = panel.frame
        frame.size = layout.panelSize
        panel.setFrame(clampedPanelFrame(frame), display: true, animate: true)
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
    }

    private func clampedPanelFrame(_ frame: CGRect) -> CGRect {
        let visibleFrame = visibleFrameForScreen(containing: frame)
        let padding = DockPreviewSupport.edgePadding
        let minX = visibleFrame.minX + padding
        let maxX = visibleFrame.maxX - frame.width - padding
        let minY = visibleFrame.minY + padding
        let maxY = visibleFrame.maxY - frame.height - padding

        func clamped(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
            min(max(value, lower), max(lower, upper))
        }

        return CGRect(x: clamped(frame.minX, lower: minX, upper: maxX),
                      y: clamped(frame.minY, lower: minY, upper: maxY),
                      width: frame.width,
                      height: frame.height)
    }

    private func visibleFrameForScreen(containing rect: CGRect) -> CGRect {
        let point = rect.center
        return (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.withMouse)?.visibleFrame
            ?? NSScreen.pointerVisibleFrame
    }
}
