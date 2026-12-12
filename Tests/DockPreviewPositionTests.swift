// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Production hover and placement methods against a panel double. No native
/// windows, Dock changes or synthetic input are used.
enum DockPreviewPositionTests {
    struct App {
        let processIdentifier: Int32
        var bundleIdentifier: String?
    }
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
        var appFilter = DockPreviewAppFilter()
        var pinnedPanels: [UUID: App] = [:]
        func closePinnedPanel(_ id: UUID) { pinnedPanels.removeValue(forKey: id) }
        func endSession() {
            cancelPendingHover()
            cancelPendingHide()
            panel?.isVisible = false
        }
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

    private static func appFilterChecks(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.dockPreviewApps.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: domain) else {
            suite.expect(false, "Dock Preview app rules have isolated preferences")
            return
        }
        defer { defaults.removePersistentDomain(forName: domain) }
        suite.expect(Defaults.registeredDefaults[DefaultsKey.dockPreviewAppScope] as? String == "all"
                     && Defaults.registeredDefaults[DefaultsKey.dockPreviewSelectedApps] as? [String] == [],
                     "Dock Preview starts with unrestricted app rules")
        let selected = "com.example.Selected"
        let other = "com.example.Other"
        let service = Service()
        let icon = CGRect(x: 100, y: 0, width: 64, height: 64)
        let point = CGPoint(x: icon.midX, y: icon.midY)
        let hit = DockHit(app: App(processIdentifier: 30, bundleIdentifier: selected), iconFrame: icon,
                          preferences: DockPreviewPreferences(orientation: .bottom, autohide: false,
                                                             tileSize: 64, magnification: false, magnifiedTileSize: 128))
        service.revealedDockHit = hit
        service.appFilter = DockPreviewAppFilter(defaults: defaults)
        suite.expect(service.appFilter.scope == .all && service.appFilter.bundleIDs.isEmpty
                     && service.appFilter.allows(nil), "new and upgraded installations allow every Dock tile")
        defaults.set("selectedOnly", forKey: DefaultsKey.dockPreviewAppScope)
        service.appFilter = DockPreviewAppFilter(defaults: defaults)
        service.handleMouseMoved(point)
        suite.expect(service.pendingHover == nil, "an empty allowlist never arms a hover or prefetch")
        defaults.set([" \(selected) ", selected, ""], forKey: DefaultsKey.dockPreviewSelectedApps)
        defaults.set([other], forKey: DefaultsKey.windowPreviewExcludedApps)
        service.appFilter = DockPreviewAppFilter(defaults: defaults)
        service.handleMouseMoved(point)
        suite.expect(service.pendingHover?.app.bundleIdentifier == selected
                     && service.appFilter.bundleIDs == [selected] && !service.appFilter.allows(nil)
                     && !service.appFilter.allows(other), "only an exact selected tile can start a preview")

        defaults.set([selected], forKey: DefaultsKey.dockPreviewSelectedApps)
        defaults.set("all", forKey: DefaultsKey.dockPreviewAppScope)
        service.updateAppFilter(DockPreviewAppFilter(defaults: defaults))
        suite.expect(service.appFilter.allows(other) && service.appFilter.bundleIDs == [selected],
                     "all apps ignores the selection without losing it")
        service.handleMouseMoved(point)
        service.updateAppFilter(DockPreviewAppFilter(defaults: defaults))
        suite.expect(service.pendingHover != nil, "an unrelated preference change leaves a pending hover intact")
        let kept = UUID()
        let otherApp = App(processIdentifier: 40, bundleIdentifier: other)
        service.pinnedPanels = [UUID(): hit.app, kept: otherApp]
        defaults.set("allExceptSelected", forKey: DefaultsKey.dockPreviewAppScope)
        service.updateAppFilter(DockPreviewAppFilter(defaults: defaults))
        suite.expect(service.pendingHover == nil && service.pinnedPanels.count == 1 && service.pinnedPanels[kept] != nil,
                     "changing rules cancels pending work and closes only newly excluded pins")

        service.panel?.isVisible = true
        service.handleMouseMoved(point)
        suite.expect(service.pendingHide && service.pendingHover == nil,
                     "crossing to an excluded icon dismisses the old preview without switching to it")
        service.revealedDockHit = DockHit(app: otherApp,
                                          iconFrame: icon, preferences: hit.preferences)
        service.handleMouseMoved(point)
        suite.expect(!service.pendingHide && service.pendingHover?.app.bundleIdentifier == other
                     && service.appFilter.allows(nil), "the thumbnail pause list does not prevent a Dock switch")

        let backup = SettingsBackupSupport.payload(appVersion: "test") { defaults.object(forKey: $0) }
        let restored = SettingsBackupSupport.sanitizedSettings(from: backup)
        suite.expect(restored?[DefaultsKey.dockPreviewAppScope] as? String == "allExceptSelected"
                     && restored?[DefaultsKey.dockPreviewSelectedApps] as? [String] == [selected]
                     && restored?[DefaultsKey.windowPreviewExcludedApps] as? [String] == [other],
                     "backup keeps the Dock app rules and thumbnail pause list separate")
        defaults.set("futureMode", forKey: DefaultsKey.dockPreviewAppScope)
        suite.expect(DockPreviewAppFilter(defaults: defaults).allows(selected),
                     "an unknown mode falls back to all apps")
        defaults.set("allExceptSelected", forKey: DefaultsKey.dockPreviewAppScope)
        defaults.removeObject(forKey: DefaultsKey.dockPreviewSelectedApps)
        suite.expect(DockPreviewAppFilter(defaults: defaults).allows(selected),
                     "an empty exclusion list allows every app")
    }

    static func run(_ suite: TestSuite) {
        appFilterChecks(suite)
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
