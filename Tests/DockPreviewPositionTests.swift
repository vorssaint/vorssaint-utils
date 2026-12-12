// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// Production hover and placement methods against a panel double. No native
/// windows, Dock changes or synthetic input are used.
enum DockPreviewPositionTests {
    struct App { let processIdentifier: Int32 }
    struct DockHit {
        let app: App
        let iconFrame: CGRect
        let preferences: DockPreviewPreferences
    }
    enum Zone {
        case panel, openingPath, ownIcon, otherIcon(DockHit), outside
    }
    final class View { func layoutSubtreeIfNeeded() {} }
    final class Controller { let view = View() }
    final class Panel {
        var frame = CGRect.zero
        var isVisible = false
        var placements = 0
        var contentViewController: Controller? = Controller()
        func setFrame(_ frame: CGRect, display: Bool, animate: Bool) {
            self.frame = frame
            placements += 1
        }
        func orderFrontRegardless() { isVisible = true }
    }
    final class Service {
        typealias DockHit = DockPreviewPositionTests.DockHit
        typealias Zone = DockPreviewPositionTests.Zone
        let menuCenter = NotificationCenter()
        var menuObservers: [NSObjectProtocol] = []
        weak var trackingMenu: NSMenu?
        var pointerEventGeneration = 0
        var isRunning = true
        var pinnedPanelWindows: [UUID: Panel] = [:]
        var panel: Panel? = Panel()
        var eventWindow: Panel?
        var mouseLocation = CGPoint.zero
        func axPoint(fromAppKit point: CGPoint) -> CGPoint { point }
        var pendingMove = false
        func cancelPendingMove() { pendingMove = false }
        func endSession() { panel?.isVisible = false }
        var isVisible: Bool { panel?.isVisible == true }
        var isPinned = false
        var isDraggingWindow = false
        var hasEnteredPanel = false
        var activePanelFrame: CGRect?
        var activeCorridor: HoverCorridor?
        var activeIconFrame: CGRect?
        var activeDockPreferences: DockPreviewPreferences?
        var currentSessionPID: Int32? = 20
        var orientation: DockPreviewOrientation = .bottom
        var windows = [1, 2, 3]
        var pendingHover: DockHit?
        var pendingHide = false
        var lastAXMousePoint: CGPoint?
        var lastAppKitMousePoint: CGPoint?
        var screenVisibleFrame = CGRect.zero
        var visibilityWatchRequests = 0
        var revealedDockHit: DockHit?
        func ensurePanel() -> Panel { panel! }
        func visibleFrameForScreen(containing rect: CGRect) -> CGRect { screenVisibleFrame }
        func appKitPoint(fromAX point: CGPoint) -> CGPoint { point }
        func cancelPendingHide() { pendingHide = false }
        func cancelPendingHover() { pendingHover = nil }
        func scheduleHideIfStillOutside() { pendingHide = true }
        func scheduleHover(_ hit: DockHit, delay: TimeInterval? = nil) { pendingHover = hit }
        func isNearDock(_ point: CGPoint) -> Bool { true }
        func dockHit(at point: CGPoint) -> DockHit? {
            guard let hit = revealedDockHit, hit.iconFrame.contains(point) else { return nil }
            return hit
        }
        // A spy for the old hover dependency: entering the panel must no longer
        // request a watcher that moves it when the Dock disappears.
        func startDockVisibilityTimerIfNeeded() { visibilityWatchRequests += 1 }
    }

    private static func checkContextMenu(_ suite: TestSuite) {
        let service = Service()
        service.screenVisibleFrame = CGRect(x: 0, y: 80, width: 1440, height: 820)
        let icon = CGRect(x: 680, y: 0, width: 80, height: 80)
        let preferences = DockPreviewPreferences(orientation: .bottom, autohide: false,
                                                 tileSize: 80, magnification: false, magnifiedTileSize: 80)
        let hit = DockHit(app: App(processIdentifier: 20), iconFrame: icon, preferences: preferences)
        service.showPanel(for: hit, itemCount: 1)
        let frame = service.panel!.frame
        let inside = CGPoint(x: frame.midX, y: frame.minY + 15)
        let outside = CGPoint(x: frame.midX, y: frame.minY - 60)
        let menu = NSMenu()
        let other = NSMenu()
        service.handleOnMain(type: .mouseMoved, axPoint: inside)
        service.handleOnMain(type: .rightMouseDown, axPoint: inside)
        service.eventWindow = Panel()
        service.menuCenter.post(name: NSMenu.didBeginTrackingNotification, object: other)
        service.handleOnMain(type: .mouseMoved, axPoint: outside)
        suite.expect(service.pendingHide, "another window’s menu cannot keep a Dock preview alive")
        service.menuCenter.post(name: NSMenu.didEndTrackingNotification, object: other)

        service.eventWindow = service.panel
        service.pendingHover = hit
        service.menuCenter.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        suite.expect(!service.pendingHide && service.pendingHover == nil,
                     "opening the card menu cancels pending dismissal and switching")
        service.handleOnMain(type: .mouseMoved, axPoint: outside)
        suite.expect(!service.pendingHide, "moving down the card menu cannot dismiss its preview")
        service.revealedDockHit = DockHit(app: App(processIdentifier: 30), iconFrame: icon, preferences: preferences)
        service.menuCenter.post(name: NSMenu.didEndTrackingNotification, object: other)
        service.handleOnMain(type: .mouseMoved, axPoint: outside)
        suite.expect(service.pendingHover == nil, "a Dock icon behind the menu cannot switch the preview")
        service.handleOnMain(type: .leftMouseDown, axPoint: outside)
        suite.expect(service.isVisible && service.panelCovers(axPoint: outside),
                     "a menu click belongs to the preview even over the Dock")
        service.pendingMove = true
        let generation = service.pointerEventGeneration
        service.mouseLocation = inside
        service.menuCenter.post(name: NSMenu.didEndTrackingNotification, object: menu)
        suite.expect(!service.pendingHide && !service.panelCovers(axPoint: outside),
                     "closing over the panel keeps it open and releases Dock clicks")
        suite.expect(!service.pendingMove && service.pointerEventGeneration != generation,
                     "queued menu input cannot dismiss the preview after tracking ends")
        service.handleOnMain(type: .mouseMoved, axPoint: outside)
        suite.expect(service.pendingHover?.app.processIdentifier == 30, "switching resumes after menu dismissal")

        service.menuCenter.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        service.revealedDockHit = nil
        service.mouseLocation = outside
        service.menuCenter.post(name: NSMenu.didEndTrackingNotification, object: menu)
        suite.expect(service.pendingHide, "closing outside schedules dismissal without another mouse move")

        service.menuCenter.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        service.stopMenuObservation()
        service.menuCenter.post(name: NSMenu.didEndTrackingNotification, object: menu)
        suite.expect(!service.pendingHide && !service.panelCovers(axPoint: outside),
                     "ending a session during tracking releases clicks and ignores late menu dismissal")
    }

    static func run(_ suite: TestSuite) {
        checkContextMenu(suite)
        let screen = CGRect(x: -1440, y: 120, width: 1440, height: 900)
        let icons: [(DockPreviewOrientation, CGRect)] = [
            (.bottom, CGRect(x: -780, y: 120, width: 80, height: 80)),
            (.left, CGRect(x: -1440, y: 500, width: 80, height: 80)),
            (.right, CGRect(x: -80, y: 500, width: 80, height: 80)),
        ]
        let configurations: [(Bool, CGFloat)] = [(true, 72), (true, 96), (false, 72), (false, 96)]
        for (orientation, icon) in icons {
            for (autohide, dockThickness) in configurations {
                let service = Service()
                service.screenVisibleFrame = screen
                // Model a visible Dock's work area, then let it expand when
                // auto-hide removes the Dock while the pointer is on the panel.
                switch orientation {
                case .bottom:
                    service.screenVisibleFrame.origin.y += dockThickness
                    service.screenVisibleFrame.size.height -= dockThickness
                case .left:
                    service.screenVisibleFrame.origin.x += dockThickness
                    service.screenVisibleFrame.size.width -= dockThickness
                case .right:
                    service.screenVisibleFrame.size.width -= dockThickness
                }
                let hit = DockHit(app: App(processIdentifier: 20), iconFrame: icon,
                                  preferences: DockPreviewPreferences(
                                    orientation: orientation, autohide: autohide,
                                    tileSize: 80, magnification: false, magnifiedTileSize: 128))
                service.showPanel(for: hit, itemCount: service.windows.count)
                service.revealedDockHit = hit
                let openingFrame = service.panel!.frame
                let point = CGPoint(x: openingFrame.midX, y: openingFrame.midY)
                service.pendingHide = true
                service.pendingHover = hit
                service.handleMouseMoved(point)
                if autohide {
                    service.revealedDockHit = nil
                    service.screenVisibleFrame = screen
                }
                service.handleMouseMoved(CGPoint(x: point.x + 30, y: point.y + 30))
                suite.expect(service.hasEnteredPanel && !service.pendingHide && service.pendingHover == nil,
                             "entering and moving within the preview cancels dismissal and app switching")
                suite.expect(service.visibilityWatchRequests == 0,
                             "a hovered \(orientation) preview never follows the Dock when it hides")
                suite.expect(service.panel!.frame == openingFrame && service.panel!.placements == 1,
                             "hovering keeps the \(orientation) preview at its opening position")

                service.windows = [1]
                service.resizePanelForCurrentWindows()
                let resizedFrame = service.panel!.frame
                let keepsDockFacingEdge: Bool
                switch orientation {
                case .bottom: keepsDockFacingEdge = resizedFrame.minY == openingFrame.minY
                case .left: keepsDockFacingEdge = resizedFrame.minX == openingFrame.minX
                case .right: keepsDockFacingEdge = resizedFrame.maxX == openingFrame.maxX
                }
                suite.expect(resizedFrame.size != openingFrame.size && keepsDockFacingEdge
                             && service.activePanelFrame == resizedFrame,
                             "closing a window resizes the \(orientation) preview at its opening anchor")

                service.handleMouseMoved(CGPoint(x: screen.midX, y: screen.maxY))
                suite.expect(service.pendingHide,
                             "leaving a stationary preview still schedules its dismissal")
                service.handleMouseMoved(CGPoint(x: resizedFrame.midX, y: resizedFrame.midY))
                suite.expect(!service.pendingHide,
                             "returning to a stationary preview cancels dismissal")
            }
        }
    }
}
