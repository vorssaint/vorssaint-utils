// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

func requestDockPreviewApplicationQuit(_ item: DockPreviewPositionTests.Item) -> Bool { false }

/// Production session, menu, pointer and timer handlers. The panels, Dock,
/// window inventory and actions are local doubles. No input is posted.
enum DockPreviewPositionTests {
    struct App {
        let processIdentifier: Int32
        var localizedName: String? { nil }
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
    final class View {
        var menu: NSMenu?
        func layoutSubtreeIfNeeded() {}
    }
    final class Controller { let view = View() }
    typealias Panel = DockPreviewHoverPanel
    class OverlayPanel {
        var frame = CGRect.zero
        var isVisible = false
        var placements = 0
        var menu: NSMenu?
        var contentViewController: Controller? = Controller()
        var contentView: View? { contentViewController?.view }
        var onSendEvent: (() -> Void)?
        func sendEvent(_ event: NSEvent) { onSendEvent?() }
        func setFrame(_ frame: CGRect, display: Bool, animate: Bool) {
            self.frame = frame
            placements += 1
        }
        func orderFrontRegardless() { isVisible = true }
        func orderOut(_ sender: Any?) { isVisible = false }
    }
    struct Item: Equatable {
        let pid: pid_t
        let windowID: CGWindowID?
        var previewWindowID: CGWindowID? { windowID }
    }
    struct PendingHover {
        let token: UUID
        let app: App
        let iconFrame: CGRect
        let workItem: DispatchWorkItem
        var prefetchWorkItem: DispatchWorkItem?
        var windows: [Item]?
    }
    final class Service {
        typealias DockHit = DockPreviewPositionTests.DockHit
        typealias Zone = DockPreviewPositionTests.Zone
        typealias PendingHover = DockPreviewPositionTests.PendingHover
        typealias SwitcherItem = Item
        let menuCenter = NotificationCenter()
        var menuObservers: [NSObjectProtocol] = []
        weak var trackingMenu: NSMenu?
        var pointerEventGeneration = 0
        var isRunning = true
        var appFilter = DockPreviewAppFilter()
        var pinnedPanels: [UUID: App] = [:]
        var pinnedPanelWindows: [UUID: Panel] = [:]
        var panel: Panel? = Panel()
        var eventWindow: Panel?
        var mainMenu: NSMenu?
        var otherWindows: [Panel] = []
        var applicationWindows: [Panel] {
            [panel].compactMap { $0 } + pinnedPanelWindows.values + otherWindows
        }
        var mouseLocation = CGPoint.zero
        func axPoint(fromAppKit point: CGPoint) -> CGPoint { point }
        var tap: CFMachPort?
        var pendingMove: DispatchWorkItem?
        var pendingMovePoint: CGPoint?
        var lastMoveSampledAt: TimeInterval = 0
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
        var windows = (1...3).map { Item(pid: 20, windowID: CGWindowID($0)) }
        var pendingHover: PendingHover?
        var pendingHide: DispatchWorkItem?
        var lastAXMousePoint: CGPoint?
        var lastAppKitMousePoint: CGPoint?
        var screenVisibleFrame = CGRect.zero
        var visibilityWatchRequests = 0
        var revealedDockHit: DockHit?
        var dockLookups = 0
        func ensurePanel() -> Panel { panel! }
        func visibleFrameForScreen(containing rect: CGRect) -> CGRect { screenVisibleFrame }
        func appKitPoint(fromAX point: CGPoint) -> CGPoint { point }
        func isNearDock(_ point: CGPoint) -> Bool { true }
        func dockHit(at point: CGPoint) -> DockHit? {
            dockLookups += 1
            guard let hit = revealedDockHit, hit.iconFrame.contains(point) else { return nil }
            return hit
        }
        // Entering a panel must never launch the old Dock visibility watcher.
        func startDockVisibilityTimerIfNeeded() { visibilityWatchRequests += 1 }

        let openDelay = 0.2
        var currentAppName: String?
        var selectedWindowID: CGWindowID?
        var previews: [CGWindowID: CGImage] = [:]
        var previewCaptureTask: Task<Void, Never>?
        var pendingMinimizeConfirmations: [CGWindowID: UUID] = [:]
        var blockedReason: DockPreviewBlockedReason?
        var closed: [Item] = []
        var keepDockVisible = false
        var dockAutohideHold = Hold()
        struct Hold { var isHolding = false }
        func beginDockAutohideHold() { dockAutohideHold.isHolding = true }
        func releaseDockAutohideHold() { dockAutohideHold.isHolding = false }
        func stopSettingsTimer() {}
        func stopTap() { cancelPendingHover(); cancelPendingMove() }
        func closePinnedPanel(_ id: UUID) {
            pinnedPanels.removeValue(forKey: id)
            pinnedPanelWindows.removeValue(forKey: id)
        }
        func closeAllPinnedPanels() {
            pinnedPanels.removeAll()
            pinnedPanelWindows.removeAll()
        }
        func createPinnedPanel(from frame: CGRect) {
            let pinned = Panel()
            pinned.frame = frame
            pinned.isVisible = true
            pinnedPanelWindows[UUID()] = pinned
        }
        static func previewableWindows(for pid: pid_t) -> [Item] {
            [Item(pid: pid, windowID: CGWindowID(pid + 1))]
        }
        enum DockPreviewDragGhost {
            static let shared = Ghost()
            struct Ghost { func end() {} }
        }
        enum WindowPreviewProvider {
            static let shared = Provider()
            struct Provider {
                func cachedPreview(for id: CGWindowID) -> CGImage? { nil }
                func refreshPreviews(for list: [Item], maxPixelSize: CGFloat, excludedAppsKey: String,
                                     completion: (CGWindowID, CGImage) -> Void) -> Task<Void, Never>? { nil }
            }
        }
        func closeWindowIncludingHiddenState(_ item: Item, completion: (Bool) -> Void) {
            closed.append(item)
            completion(false)
        }
        func finishClosing(_ item: Item, windowID: CGWindowID, attempt: Int) {}

        func begin(_ menu: NSMenu, from window: Panel?) {
            eventWindow = window
            menuCenter.post(name: NSMenu.didBeginTrackingNotification, object: menu)
            eventWindow = nil
        }
        func end(_ menu: NSMenu, at point: CGPoint) {
            mouseLocation = point
            menuCenter.post(name: NSMenu.didEndTrackingNotification, object: menu)
        }
        func queueClick(at point: CGPoint) {
            let event = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                mouseCursorPosition: point, mouseButton: .left)!
            _ = handle(type: .leftMouseDown, event: event)
        }
    }

    private static func hit(_ pid: pid_t, autohide: Bool = false, bundleIdentifier: String? = nil) -> DockHit {
        DockHit(app: App(processIdentifier: pid, bundleIdentifier: bundleIdentifier),
                iconFrame: CGRect(x: pid == 20 ? 680 : 760, y: 0, width: 80, height: 80),
                preferences: DockPreviewPreferences(orientation: .bottom, autohide: autohide,
                                                     tileSize: 80, magnification: false, magnifiedTileSize: 80))
    }
    private static let inside = CGPoint(x: 720, y: 120)
    private static let outside = CGPoint(x: 500, y: 50)
    private static let neighbor = CGPoint(x: 800, y: 40)
    private static let ownIcon = CGPoint(x: 720, y: 40)

    private static func showingPreview(autohide: Bool = false, keepDockVisible: Bool = false) -> Service {
        let service = Service()
        service.keepDockVisible = keepDockVisible
        service.screenVisibleFrame = CGRect(x: 0, y: 80, width: 1440, height: 820)
        service.beginSession(hit(20, autohide: autohide))
        return service
    }

    private static func settle(until condition: () -> Bool = { true }) {
        let deadline = Date().addingTimeInterval(1)
        repeat {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        } while !condition() && Date() < deadline
    }

    private static func checkContextMenu(_ suite: TestSuite) {
        let service = showingPreview()
        defer { service.stop() }
        let menu = NSMenu()
        let other = NSMenu()
        service.handleOnMain(type: .mouseMoved, axPoint: inside)
        service.handleOnMain(type: .rightMouseDown, axPoint: inside)
        service.begin(other, from: Panel())
        service.handleOnMain(type: .mouseMoved, axPoint: outside)
        suite.expect(service.pendingHide != nil, "another window’s menu cannot keep a Dock preview alive")
        service.end(other, at: inside)

        let hide = service.pendingHide
        service.scheduleHover(hit(30))
        let hover = service.pendingHover
        service.begin(menu, from: service.panel)
        suite.expect(service.pendingHide == nil && service.pendingHover == nil
                     && hide?.isCancelled == true && hover?.workItem.isCancelled == true,
                     "opening the card menu cancels pending dismissal and switching")
        service.handleOnMain(type: .mouseMoved, axPoint: outside)
        suite.expect(service.pendingHide == nil, "moving down the card menu cannot dismiss its preview")
        service.revealedDockHit = hit(30)
        service.end(other, at: outside)
        service.handleOnMain(type: .mouseMoved, axPoint: neighbor)
        suite.expect(service.pendingHover == nil, "a Dock icon behind the menu cannot switch the preview")
        service.handleOnMain(type: .leftMouseDown, axPoint: neighbor)
        suite.expect(service.isVisible && service.panelCovers(axPoint: neighbor),
                     "a menu click belongs to the preview even over the Dock")
        service.queueClick(at: neighbor)
        service.lastMoveSampledAt = ProcessInfo.processInfo.systemUptime
        _ = service.admitMouseMove(axPoint: outside)
        let generation = service.pointerEventGeneration
        service.end(menu, at: inside)
        suite.expect(service.pendingMove == nil && service.pointerEventGeneration != generation,
                     "queued menu input cannot dismiss the preview after tracking ends")
        settle()
        suite.expect(service.isVisible && service.pendingHide == nil && !service.panelCovers(axPoint: neighbor),
                     "closing over the panel keeps it open and releases Dock clicks")
        service.handleOnMain(type: .mouseMoved, axPoint: neighbor)
        suite.expect(service.pendingHover?.app.processIdentifier == 30, "switching resumes after menu dismissal")

        service.begin(menu, from: service.panel)
        service.revealedDockHit = nil
        service.end(menu, at: outside)
        settle()
        suite.expect(service.pendingHide != nil, "closing outside schedules dismissal without another mouse move")
        service.begin(menu, from: service.panel)
        service.endSession()
        service.end(menu, at: outside)
        settle()
        suite.expect(service.pendingHide == nil && !service.panelCovers(axPoint: outside),
                     "ending a session during tracking releases clicks and ignores late menu dismissal")
    }

    private static func checkObservers(_ suite: TestSuite) {
        let service = showingPreview()
        let menu = NSMenu()
        let tokens = service.menuObservers
        service.showPanel(for: hit(20), itemCount: 1)
        suite.expect(tokens.count == 2 && service.menuObservers.count == 2
                     && zip(tokens, service.menuObservers).allSatisfy { $0 === $1 },
                     "showing a session twice keeps the original observer tokens")
        service.stopMenuObservation()
        service.begin(menu, from: service.panel)
        suite.expect(service.menuObservers.isEmpty && service.trackingMenu == nil,
                     "removing both tokens after repeated show leaves no observers")
        service.stop()
    }

    private static func checkOwnership(_ suite: TestSuite) {
        let service = showingPreview()
        let menu = NSMenu()
        let child = NSMenu()
        menu.addItem(withTitle: "More", action: nil, keyEquivalent: "").submenu = child
        service.begin(menu, from: nil)
        suite.expect(!service.panelCovers(axPoint: outside), "a missing event alone cannot claim a menu")
        let other = Panel()
        other.contentView?.menu = NSMenu()
        service.otherWindows = [other]
        service.mainMenu = NSMenu()
        service.begin(other.contentView!.menu!, from: service.panel)
        service.begin(service.mainMenu!, from: service.panel)
        suite.expect(service.trackingMenu == nil, "a stale click cannot claim the main menu or another view's menu")
        service.panel?.menu = menu
        service.begin(menu, from: nil)
        suite.expect(service.trackingMenu === menu, "a menu attached to this panel can open without a current event")
        service.end(menu, at: inside)
        service.panel?.menu = nil
        // Deliver the begin notification inside the panel's real sendEvent
        // scope, without putting an event on NSApplication's queue.
        for (type, flags, expected): (NSEvent.EventType, NSEvent.ModifierFlags, Bool) in [
            (.leftMouseDown, [], false), (.rightMouseDown, [], true), (.leftMouseDown, .control, true)
        ] {
            let event = NSEvent.mouseEvent(with: type, location: inside, modifierFlags: flags, timestamp: 0,
                                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            service.panel?.onSendEvent = { [weak service] in service?.begin(menu, from: nil) }
            service.panel?.sendEvent(event)
            service.panel?.onSendEvent = nil
            suite.expect((service.trackingMenu === menu) == expected,
                         "only a dispatched context click can identify an unbound menu without a current event")
            service.end(menu, at: inside)
        }
        service.begin(menu, from: nil)
        suite.expect(service.trackingMenu == nil, "a completed context click cannot claim a later app menu")
        service.begin(child, from: service.panel)
        suite.expect(service.trackingMenu == nil, "a submenu cannot start a session on its own")
        service.begin(menu, from: service.panel)
        service.begin(child, from: service.panel)
        service.end(child, at: outside)
        service.begin(NSMenu(), from: Panel())
        settle()
        suite.expect(service.trackingMenu === menu && service.pendingHide == nil,
                     "submenus and unrelated notifications cannot end root tracking")
        service.dockClickWasHandled()
        suite.expect(service.isVisible, "a delayed Dock callback cannot close an active menu")
        service.end(menu, at: inside)
        settle()
        service.stop()
    }

    private static func checkSessions(_ suite: TestSuite) {
        let service = showingPreview(autohide: true, keepDockVisible: true)
        let menu = NSMenu()
        guard let original = service.windows.first else {
            suite.expect(false, "the first session has a window")
            return
        }
        service.revealedDockHit = hit(30, autohide: true)
        service.begin(menu, from: service.panel)
        let before = service.dockLookups
        service.end(menu, at: neighbor)
        suite.expect(service.dockLookups == before && service.pendingHover == nil,
                     "tracking end does not hit-test the Dock before the card action")
        service.close(original, quitAppOnClose: false)
        suite.expect(service.closed == [original], "the menu action closes the original window exactly once")
        settle { service.currentSessionPID == 30 }
        suite.expect(service.currentSessionPID == 30 && service.menuObservers.count == 2
                     && service.dockAutohideHold.isHolding,
                     "a stationary pointer switches apps after tracking and replaces the session")
        service.close(original, quitAppOnClose: false)
        service.end(menu, at: outside)
        suite.expect(service.closed == [original] && service.pendingHide == nil,
                     "late actions and menu ends cannot affect the new app")

        service.begin(menu, from: service.panel)
        service.end(menu, at: outside)
        service.togglePinned()
        service.beginSession(hit(20))
        settle()
        suite.expect(service.pendingHide == nil && service.currentSessionPID == 20
                     && !service.dockAutohideHold.isHolding,
                     "pinning in the action invalidates the old pointer recheck")
        guard let pinned = service.pinnedPanelWindows.values.first else {
            suite.expect(false, "pinning creates a detached panel")
            return
        }
        let pinnedMenu = NSMenu()
        pinned.menu = pinnedMenu
        service.begin(pinnedMenu, from: pinned)
        suite.expect(service.trackingMenu == nil && !service.panelCovers(axPoint: neighbor),
                     "a pinned window's menu never claims the new hover session")
        service.begin(pinnedMenu, from: nil)
        service.begin(pinnedMenu, from: service.panel)
        suite.expect(service.trackingMenu == nil,
                     "a missing or stale event cannot assign a pinned panel's menu to the hover panel")
        service.handleOnMain(type: .mouseMoved, axPoint: outside)
        service.end(pinnedMenu, at: inside)
        suite.expect(service.pendingHide != nil, "closing a pinned menu cannot cancel a different panel's hide")
        service.handleOnMain(type: .mouseMoved, axPoint: inside)
        service.begin(menu, from: service.panel)
        service.queueClick(at: outside)
        service.stop()
        service.isRunning = true
        service.beginSession(hit(20))
        service.end(menu, at: outside)
        settle()
        suite.expect(service.isVisible && service.trackingMenu == nil && service.pendingHide == nil,
                     "stopping during tracking discards its queued click even after restarting")
        service.stop()
        suite.expect(service.menuObservers.isEmpty && service.pinnedPanelWindows.isEmpty && !service.isRunning,
                     "stop removes menu observers and pinned panels")
    }

    private static func checkDismissal(_ suite: TestSuite) {
        let service = showingPreview(autohide: true)
        let menu = NSMenu()
        let frame = service.panel?.frame
        service.begin(menu, from: service.panel)
        service.screenVisibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        service.handleOnMain(type: .mouseMoved, axPoint: ownIcon)
        service.end(menu, at: ownIcon)
        settle()
        suite.expect(service.hasEnteredPanel && service.pendingHide != nil && !service.dockAutohideHold.isHolding,
                     "opening a menu before the sampled entry counts as using the panel even with a hidden Dock")
        let oldHide = service.pendingHide
        service.handleOnMain(type: .mouseMoved, axPoint: inside)
        suite.expect(service.pendingHide == nil && oldHide?.isCancelled == true
                     && service.visibilityWatchRequests == 0 && service.panel?.frame == frame,
                     "re-entry cancels the hide without following the Dock")
        service.handleOnMain(type: .mouseMoved, axPoint: outside)
        service.begin(menu, from: service.panel)
        RunLoop.current.run(until: Date().addingTimeInterval(DockPreviewSupport.hideDelay + 0.05))
        suite.expect(service.isVisible && service.trackingMenu === menu, "the old hide deadline cannot end tracking")
        service.end(menu, at: outside)
        settle { !service.isVisible }
        suite.expect(!service.isVisible && service.menuObservers.isEmpty, "a stationary exit tears down the session")

        service.beginSession(hit(20))
        service.isPinned = true
        service.begin(menu, from: service.panel)
        service.end(menu, at: outside)
        settle()
        service.handleOnMain(type: .leftMouseDown, axPoint: outside)
        suite.expect(service.isVisible && service.pendingHide == nil, "a pinned session survives the outside click")
        service.isPinned = false
        service.isDraggingWindow = true
        service.revealedDockHit = hit(30)
        service.begin(menu, from: service.panel)
        service.handleOnMain(type: .mouseMoved, axPoint: neighbor)
        suite.expect(service.pendingHover == nil && !service.panelCovers(axPoint: neighbor),
                     "without a menu, dragging leaves Dock routing and the current session intact")
        service.isDraggingWindow = false
        service.dockClickWasHandled()
        suite.expect(!service.isVisible, "a handled Dock click still ends an unpinned preview")
        service.stop()
    }

    private static func checkLifetime(_ suite: TestSuite) {
        var service: Service? = showingPreview()
        weak var owner: Service?
        owner = service
        weak var tracked: NSMenu?
        let center = service!.menuCenter
        autoreleasepool {
            let menu = NSMenu()
            tracked = menu
            service?.begin(menu, from: service?.panel)
            service?.end(menu, at: outside)
        }
        service?.stop()
        service = nil
        settle()
        withExtendedLifetime(center) {
            suite.expect(owner == nil && tracked == nil, "observers and deferred work do not retain the service or menu")
        }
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
        defer { service.stop() }
        service.screenVisibleFrame = CGRect(x: 0, y: 80, width: 1440, height: 820)
        let selectedHit = hit(30, bundleIdentifier: selected)
        service.revealedDockHit = selectedHit
        service.appFilter = DockPreviewAppFilter(defaults: defaults)
        suite.expect(service.appFilter.scope == .all && service.appFilter.bundleIDs.isEmpty
                     && service.appFilter.allows(nil), "new and upgraded installations allow every Dock tile")
        defaults.set("selectedOnly", forKey: DefaultsKey.dockPreviewAppScope)
        service.appFilter = DockPreviewAppFilter(defaults: defaults)
        service.handleMouseMoved(neighbor)
        suite.expect(service.pendingHover == nil, "an empty allowlist never arms a hover or prefetch")
        defaults.set([" \(selected) ", selected, ""], forKey: DefaultsKey.dockPreviewSelectedApps)
        defaults.set([other], forKey: DefaultsKey.windowPreviewExcludedApps)
        service.appFilter = DockPreviewAppFilter(defaults: defaults)
        service.handleMouseMoved(neighbor)
        suite.expect(service.pendingHover?.app.bundleIdentifier == selected
                     && service.appFilter.bundleIDs == [selected] && !service.appFilter.allows(nil)
                     && !service.appFilter.allows(other), "only an exact selected tile can start a preview")

        defaults.set([selected], forKey: DefaultsKey.dockPreviewSelectedApps)
        defaults.set("all", forKey: DefaultsKey.dockPreviewAppScope)
        service.updateAppFilter(DockPreviewAppFilter(defaults: defaults))
        suite.expect(service.appFilter.allows(other) && service.appFilter.bundleIDs == [selected],
                     "all apps ignores the selection without losing it")
        service.handleMouseMoved(neighbor)
        service.updateAppFilter(DockPreviewAppFilter(defaults: defaults))
        suite.expect(service.pendingHover != nil, "an unrelated preference change leaves a pending hover intact")
        let kept = UUID()
        let otherHit = hit(40, bundleIdentifier: other)
        service.pinnedPanels = [UUID(): selectedHit.app, kept: otherHit.app]
        defaults.set("allExceptSelected", forKey: DefaultsKey.dockPreviewAppScope)
        service.updateAppFilter(DockPreviewAppFilter(defaults: defaults))
        suite.expect(service.pendingHover == nil && service.pinnedPanels.count == 1 && service.pinnedPanels[kept] != nil,
                     "changing rules cancels pending work and closes only newly excluded pins")

        service.beginSession(hit(20))
        let menu = NSMenu()
        service.begin(menu, from: service.panel)
        service.handleOnMain(type: .mouseMoved, axPoint: neighbor)
        suite.expect(service.trackingMenu === menu && service.pendingHide == nil && service.pendingHover == nil,
                     "a menu keeps the preview open even over an excluded tile")
        service.end(menu, at: neighbor)
        settle()
        suite.expect(service.pendingHide != nil && service.pendingHover == nil,
                     "closing over an excluded icon dismisses the old preview without switching to it")
        service.revealedDockHit = otherHit
        service.handleMouseMoved(neighbor)
        suite.expect(service.pendingHide == nil && service.pendingHover?.app.bundleIdentifier == other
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
        checkContextMenu(suite)
        checkObservers(suite)
        checkOwnership(suite)
        checkSessions(suite)
        checkDismissal(suite)
        checkLifetime(suite)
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
                defer { service.stop() }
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
                service.scheduleHideIfStillOutside()
                service.scheduleHover(hit)
                service.handleMouseMoved(point)
                if autohide {
                    service.revealedDockHit = nil
                    service.screenVisibleFrame = screen
                }
                service.handleMouseMoved(CGPoint(x: point.x + 30, y: point.y + 30))
                suite.expect(service.hasEnteredPanel && service.pendingHide == nil && service.pendingHover == nil,
                             "entering and moving within the preview cancels dismissal and app switching")
                suite.expect(service.visibilityWatchRequests == 0,
                             "a hovered \(orientation) preview never follows the Dock when it hides")
                suite.expect(service.panel!.frame == openingFrame && service.panel!.placements == 1,
                             "hovering keeps the \(orientation) preview at its opening position")

                service.windows = Array(service.windows.prefix(1))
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
                suite.expect(service.pendingHide != nil,
                             "leaving a stationary preview still schedules its dismissal")
                service.handleMouseMoved(CGPoint(x: resizedFrame.midX, y: resizedFrame.midY))
                suite.expect(service.pendingHide == nil,
                             "returning to a stationary preview cancels dismissal")
            }
        }
    }
}
