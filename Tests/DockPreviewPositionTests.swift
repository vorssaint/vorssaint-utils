// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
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
        var panel: Panel? = Panel()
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
        var layout = DockPreviewSupport.layout(itemCount: 0, screenVisibleFrame: .zero, isPinned: false)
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

    private static func checkWrapping(_ suite: TestSuite) {
        let screen = CGRect(x: -1200, y: 100, width: 1200, height: 900)
        func layout(_ count: Int, _ maxRows: Int, _ orientation: DockPreviewOrientation = .bottom,
                    pinned: Bool = false, screen: CGRect = screen) -> DockPreviewSupport.Layout {
            DockPreviewSupport.layout(itemCount: count, screenVisibleFrame: screen, isPinned: pinned,
                                      orientation: orientation, maxRows: maxRows,
                                      cardWidth: 300, cardHeight: 220)
        }
        let single = layout(6, 1)
        let wrapped = layout(6, 2)
        suite.expect(single.rows == 1 && single.visibleCardCount == 3,
                     "default Dock preview keeps its single scrolling row")
        suite.expect(wrapped.rows == 2 && wrapped.columns == 3 && wrapped.visibleCardCount == 6,
                     "six large previews wrap into two rows of three without scrolling")
        suite.expect(wrapped.panelSize.width == single.panelSize.width
                     && wrapped.panelSize.height > single.panelSize.height,
                     "wrapping expands panel height while staying within the screen width")
        suite.expect(layout(2, 4).rows == 1,
                     "cards that fit do not create unnecessary rows")
        suite.expect(layout(12, 2).visibleCardCount == 6,
                     "overflow beyond the row limit retains scrolling")
        for orientation: DockPreviewOrientation in [.left, .right] {
            let side = layout(6, 2, orientation)
            suite.expect(side.rows == 3 && side.columns == 2 && side.visibleCardCount == 6,
                         "side Docks wrap into extra columns")
        }
        let pinned = layout(6, 2, .right, pinned: true)
        suite.expect(pinned.rows == 2 && pinned.columns == 3
                     && pinned.panelSize.height == wrapped.panelSize.height + DockPreviewSupport.panelHeaderHeight,
                     "pinned panels use horizontal wrapping and include their header")
        let short = layout(6, 4, screen: CGRect(x: 0, y: 0, width: 1200, height: 320))
        suite.expect(short.rows == 1 && short.visibleCardCount == 3,
                     "a short display limits wrapping to rows that actually fit")
        suite.expect(layout(0, 2).rows == 1 && layout(0, 2).columns == 1,
                     "empty transient panels keep a valid grid")
        suite.expect(DockPreviewSupport.sanitizedMaxRows(-1) == 1
                     && DockPreviewSupport.sanitizedMaxRows(99) == 4,
                     "invalid saved row limits are clamped")
        let tiny = layout(6, 4, screen: CGRect(x: 0, y: 0, width: 200, height: 150))
        suite.expect(tiny.panelSize.width <= 180 && tiny.panelSize.height <= 135,
                     "even a display smaller than one card keeps the panel within bounds")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.dockPreviewMaxRows),
                     "the Dock preview row limit participates in settings backup")
        let backup = SettingsBackupSupport.payload(appVersion: "test") { key in
            key == DefaultsKey.dockPreviewMaxRows ? 2 : nil
        }
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: backup)?[DefaultsKey.dockPreviewMaxRows] as? Int == 2,
                     "settings backup preserves the selected row limit")
    }

    static func run(_ suite: TestSuite) {
        checkWrapping(suite)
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
