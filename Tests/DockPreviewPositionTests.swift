// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// Production session, menu, pointer and timer handlers. The panels, Dock,
/// window inventory and actions are local doubles. No input is posted.
enum DockPreviewPositionTests {
    static var quitAppOnClose = false
    final class App: NSObject {
        static var running = [pid_t: App]()
        static var lookupCount = 0
        static func lookup(_ pid: pid_t) -> App? {
            lookupCount += 1
            return running[pid]
        }
        let processIdentifier: Int32
        var localizedName: String? { nil }
        var bundleIdentifier: String?
        var isTerminated = false
        var acceptsQuit = true
        var quitRequests = 0

        func terminate() -> Bool {
            quitRequests += 1
            return acceptsQuit
        }

        init(processIdentifier: pid_t, bundleIdentifier: String? = nil) {
            self.processIdentifier = processIdentifier
            self.bundleIdentifier = bundleIdentifier
            super.init()
            Self.running[processIdentifier] = self
        }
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
    typealias NSPanel = Panel
    struct NSScreen {
        static let screens = [NSScreen]()
        static let withMouse: NSScreen? = nil
        static let pointerVisibleFrame = CGRect(x: 0, y: 80, width: 1440, height: 820)
        let frame = pointerVisibleFrame
        let visibleFrame = pointerVisibleFrame
    }
    struct NSWorkspace {
        static let shared = NSWorkspace()
        let frontmostApplication: App? = nil
    }
    enum WindowActivator {
        static var closed: [SwitcherItem] = []
        static var placed: [SwitcherItem] = []
        static func place(_ item: SwitcherItem, origin: CGPoint, pointer: CGPoint) -> Bool {
            placed.append(item)
            return false
        }
        static func focusPlacedWindow(_ item: SwitcherItem) {}
        static func closeWindowIncludingHiddenState(_ item: SwitcherItem, completion: (Bool) -> Void) {
            closed.append(item)
            completion(true)
        }
        static func activate(_ item: SwitcherItem, handoffSourcePID: pid_t?) {}
        static func setWindowMinimized(_ value: Bool, windowID: CGWindowID, pid: pid_t) -> Bool { false }
        static func windowIsMinimized(windowID: CGWindowID, pid: pid_t) -> Bool { false }
    }
    enum WindowEnumerator {
        static var reads: [pid_t] = []
        static var helperPID: pid_t?
        static var onRead: (() -> Void)?
        static func dockPreviewMayActivate(_ item: SwitcherItem) -> Bool { true }
        static func listWindowsForDockPreview(for pid: pid_t, maximumCount: Int) -> [SwitcherItem] {
            reads.append(pid)
            onRead?()
            return [window(pid, id: CGWindowID(pid + 1))]
        }
        static func listWindows(for pid: pid_t, maximumCount: Int) -> [SwitcherItem] {
            reads.append(pid)
            return []
        }
    }
    static func window(_ pid: pid_t, id: CGWindowID) -> SwitcherItem {
        SwitcherItem(id: "w.\(id)", title: "Window", appName: "App", pid: pid,
                     windowOwnerPID: WindowEnumerator.helperPID ?? pid,
                     windowID: id, isOnScreen: true, isAppHidden: false, isMinimized: false,
                     isFullscreen: false, isOnHiddenSpace: false, frame: .zero)
    }
    final class WindowPreviewProvider {
        static let shared = WindowPreviewProvider()
        static var keys: [String] = []
        static var cacheReads: [CGWindowID] = []
        static var onCapture: (() -> Void)?
        static var completion: ((CGWindowID, CGImage) -> Void)?
        static var lastTask: Task<Void, Never>?
        func cachedPreview(for id: CGWindowID) -> CGImage? {
            Self.cacheReads.append(id)
            return nil
        }
        func refreshPreviews(for list: [SwitcherItem], maxPixelSize: CGFloat, excludedAppsKey: String,
                             completion: @escaping (CGWindowID, CGImage) -> Void) -> Task<Void, Never>? {
            Self.keys.append(excludedAppsKey)
            Self.completion = completion
            Self.onCapture?()
            let task = Task<Void, Never> { try? await Task.sleep(nanoseconds: 5_000_000_000) }
            Self.lastTask = task
            return task
        }
    }
    final class Service {
        typealias DockPreviewService = Service
        typealias DockHit = DockPreviewPositionTests.DockHit
        typealias Zone = DockPreviewPositionTests.Zone
        typealias PendingHover = DockPreviewPositionTests.PendingHover
        typealias DockPreviewTarget = DockPreviewPositionTests.DockPreviewTarget
        typealias DockPreviewPinnedPanel = DockPreviewPositionTests.DockPreviewPinnedPanel
        typealias WindowPreviewProvider = DockPreviewPositionTests.WindowPreviewProvider
        typealias WindowEnumerator = DockPreviewPositionTests.WindowEnumerator
        typealias WindowActivator = DockPreviewPositionTests.WindowActivator
        typealias NSScreen = DockPreviewPositionTests.NSScreen
        typealias NSWorkspace = DockPreviewPositionTests.NSWorkspace
        let menuCenter = NotificationCenter()
        var menuObservers: [NSObjectProtocol] = []
        weak var trackingMenu: NSMenu?
        var pointerEventGeneration = 0
        var isRunning = true
        var defaults = UserDefaults.standard
        var featureAvailable = true
        var permissions = (accessibility: true, screenRecording: true)
        var currentSpaceOnly = false
        var cachedPreferences: DockPreviewPreferences?
        var dockAutohide = false
        func readDockPreferences() -> DockPreviewPreferences? { revealedDockHit?.preferences }
        func dockProcessID() -> pid_t? { 1 }
        func startSettingsTimer() {}
        func startTap() { isRunning = true }
        func syncSpaceObservation() {}
        var appFilter = DockPreviewAppFilter()
        var pinnedPanels: [UUID: DockPreviewPinnedPanel] = [:]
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
        var currentSession: DockPreviewTarget?
        var sessionIsCurrent: Bool { currentSession?.isCurrent == true }
        var orientation: DockPreviewOrientation = .bottom
        var windows = (1...3).map { window(20, id: CGWindowID($0)) }
        var pendingHover: PendingHover?
        var pendingHide: DispatchWorkItem?
        var maxRows = DockPreviewSupport.configuredMaxRows
        var layout = DockPreviewSupport.layout(itemCount: 0, screenVisibleFrame: .zero, isPinned: false)
        var lastAXMousePoint: CGPoint?
        var lastAppKitMousePoint: CGPoint?
        var screenVisibleFrame = CGRect.zero
        var visibilityWatchRequests = 0
        var revealedDockHit: DockHit?
        var dockLookups = 0
        func ensurePanel() -> Panel { panel! }
        func visibleFrameForScreen(containing rect: CGRect) -> CGRect { screenVisibleFrame }
        func appKitPoint(fromAX point: CGPoint) -> CGPoint { point }
        var nearDock = true
        func isNearDock(_ point: CGPoint) -> Bool { nearDock }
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
        var closed: [SwitcherItem] = []
        var keepDockVisible = false
        var dockAutohideHold = Hold()
        struct Hold { var isHolding = false }
        func beginDockAutohideHold() { dockAutohideHold.isHolding = true }
        func releaseDockAutohideHold() { dockAutohideHold.isHolding = false }
        func stopSettingsTimer() {}
        func stopTap() { cancelPendingHover(); cancelPendingMove() }
        func makePinnedPanel(for pinned: DockPreviewPinnedPanel) -> Panel { Panel() }
        enum DockPreviewDragGhost {
            static let shared = Ghost()
            struct Ghost {
                func begin(image: CGImage, at point: CGPoint) {}
                func end() {}
            }
        }
        var closeCompletion: ((Bool) -> Void)?
        func closeWindowIncludingHiddenState(_ item: SwitcherItem, completion: @escaping (Bool) -> Void) {
            closed.append(item)
            closeCompletion = completion
        }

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
        suite.expect(service.pendingHover?.target.pid == 30, "switching resumes after menu dismissal")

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
        settle { service.currentSession?.pid == 30 }
        suite.expect(service.currentSession?.pid == 30 && service.menuObservers.count == 2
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
        suite.expect(service.pendingHide == nil && service.currentSession?.pid == 20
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
        suite.expect(service.pendingHover?.target.app.bundleIdentifier == selected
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
        let otherHit = hit(40, bundleIdentifier: other)
        service.beginSession(otherHit)
        service.togglePinned()
        let kept = service.pinnedPanels.values.first
        service.beginSession(selectedHit)
        service.togglePinned()
        service.handleMouseMoved(neighbor)
        defaults.set("allExceptSelected", forKey: DefaultsKey.dockPreviewAppScope)
        service.updateAppFilter(DockPreviewAppFilter(defaults: defaults))
        suite.expect(service.pendingHover == nil && service.pinnedPanels.count == 1
                     && service.pinnedPanels.values.first === kept && kept?.refreshTimer?.isValid == true,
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
        suite.expect(service.pendingHide == nil && service.pendingHover?.target.app.bundleIdentifier == other
                     && service.appFilter.allows(nil), "the thumbnail pause list does not prevent a Dock switch")
        service.stop()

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

        let apps = DefaultsKey.dockPreviewSelectedApps
        let mode = DefaultsKey.dockPreviewAppScope
        let invalid = [" /synthetic/program ", "/synthetic/app", "file:///synthetic", "com..example",
                       "bad name", "app\u{0}id", "example.🍎", "..", " \(selected) ", selected]
        defaults.set(invalid, forKey: apps)
        suite.expect(DockPreviewAppFilter(defaults: defaults).bundleIDs == [selected],
                     "the Dock app picker receives only distinct bundle identifiers")
        let exported = SettingsBackupSupport.payload(appVersion: "test") { defaults.object(forKey: $0) }
        let values = exported[SettingsBackupSupport.settingsKey] as? [String: Any]
        suite.expect(values?[apps] as? [String] == [selected], "Dock selection exports no paths or malformed IDs")
        func restore(_ settings: [String: Any]) {
            let payload: [String: Any] = [SettingsBackupSupport.formatVersionKey: 1,
                                          SettingsBackupSupport.settingsKey: settings]
            guard let clean = SettingsBackupSupport.sanitizedSettings(from: payload) else {
                suite.expect(false, "a malformed preference leaves the backup readable")
                return
            }
            SettingsFileTests.Backup.apply(settings: clean, in: defaults)
        }
        restore([mode: "future", apps: invalid, DefaultsKey.windowPreviewExcludedApps: [other]])
        suite.expect(defaults.stringArray(forKey: apps) == [selected]
                     && defaults.string(forKey: mode) != "future"
                     && DockPreviewAppFilter(defaults: defaults).scope == .all
                     && defaults.stringArray(forKey: DefaultsKey.switcherPreviewExcludedApps) == [other],
                     "restoring invalid rules keeps valid apps and migrates only the thumbnail pause list")
        restore([mode: "selectedOnly", apps: [selected, 1] as [Any]])
        suite.expect(!DockPreviewAppFilter(defaults: defaults).allows(selected),
                     "a malformed array cannot open previews under an empty allowlist")
        restore([mode: 42, apps: "/synthetic/app"])
        suite.expect(DockPreviewAppFilter(defaults: defaults).scope == .all
                     && DockPreviewAppFilter(defaults: defaults).bundleIDs.isEmpty,
                     "incorrect preference types restore the original defaults")

        let imageCapture = "com.apple.Image_Capture"
        let add = { DockPreviewAppFilter.setSelected(true, bundleID: imageCapture, defaults: defaults) }
        restore([mode: "selectedOnly", apps: [other]])
        add()
        DockPreviewAppFilter.setSelected(true, bundleID: "/synthetic/path", defaults: defaults)
        let snapshot = SettingsBackupSupport.payload(appVersion: "test") { defaults.object(forKey: $0) }
        let contents = snapshot[SettingsBackupSupport.settingsKey] as? [String: Any]
        suite.expect(contents?[apps] as? [String] == [imageCapture, other],
                     "a delayed picker result adds Image Capture to the latest selection without a path")
        restore(contents ?? [:])
        DockPreviewAppFilter.setSelected(false, bundleID: other, defaults: defaults)
        let imported = DockPreviewAppFilter(defaults: defaults)
        suite.expect(imported.scope == .selectedOnly && imported.allows(imageCapture) && !imported.allows(other)
                     && !imported.allows("com.apple.Image-Capture"),
                     "the restored selection matches the exact system bundle ID with an underscore")
        checkFilterLifecycle(suite, defaults: defaults)
        checkQuitOnClose(suite, defaults: defaults)
    }

    private static func checkQuitOnClose(_ suite: TestSuite, defaults: UserDefaults) {
        let helper = App(processIdentifier: 901)
        WindowEnumerator.helperPID = helper.processIdentifier
        quitAppOnClose = true
        defer {
            WindowEnumerator.helperPID = nil
            quitAppOnClose = false
        }
        enum Outcome: CaseIterable { case accepted, refused, middleClick, excluded, terminated, reused, reopened }
        for detached in [false, true] {
            for outcome in Outcome.allCases {
                let service = Service()
                defer { service.stop() }
                service.screenVisibleFrame = NSScreen.pointerVisibleFrame
                let source = hit(20, bundleIdentifier: "com.example.Host")
                service.beginSession(source)
                if detached { service.togglePinned() }
                let pinned = service.pinnedPanels.values.first
                guard let item = (pinned?.windows ?? service.windows).first,
                      item.windowOwnerPID == helper.processIdentifier, detached == (pinned != nil) else {
                    suite.expect(false, "the host preview includes a helper window")
                    return
                }
                let owner = service.sessionOwner()
                let action: (SwitcherItem) -> Void = outcome == .middleClick
                    ? (pinned?.closeWindow ?? { owner()?.closeWindow($0) })
                    : (pinned?.close ?? { owner()?.close($0) })
                var replacement: DockHit?
                switch outcome {
                case .accepted, .middleClick: break
                case .refused: source.app.acceptsQuit = false
                case .excluded:
                    defaults.set("selectedOnly", forKey: DefaultsKey.dockPreviewAppScope)
                    defaults.set([String](), forKey: DefaultsKey.dockPreviewSelectedApps)
                    service.updateAppFilter(DockPreviewAppFilter(defaults: defaults))
                case .terminated: source.app.isTerminated = true
                case .reused, .reopened:
                    let new = hit(20, bundleIdentifier: source.app.bundleIdentifier)
                    replacement = new
                    if outcome == .reopened { service.beginSession(new) }
                }
                WindowActivator.closed = []
                action(item)
                let requested = outcome == .accepted || outcome == .refused
                let closed = outcome == .refused || outcome == .middleClick
                suite.expect(source.app.quitRequests == (requested ? 1 : 0)
                             && helper.quitRequests == 0 && (replacement?.app.quitRequests ?? 0) == 0
                             && service.closed + WindowActivator.closed == (closed ? [item] : []),
                             "quit targets only the original host and falls back only on refusal, pinned \(detached), \(outcome)")
                if requested {
                    let open = detached ? !service.pinnedPanels.isEmpty : service.isVisible
                    suite.expect(open == (outcome == .refused), "only an accepted quit immediately removes the preview")
                }
            }
        }
    }

    private static func checkFilterLifecycle(_ suite: TestSuite, defaults: UserDefaults) {
        let service = Service()
        service.defaults = defaults
        service.screenVisibleFrame = NSScreen.pointerVisibleFrame
        let first = "com.example.First"
        let second = "com.example.Second"
        let source = hit(20, autohide: true, bundleIdentifier: first)
        let next = hit(30, autohide: true, bundleIdentifier: second)
        service.revealedDockHit = source
        service.keepDockVisible = true
        defaults.set(true, forKey: DefaultsKey.dockPreviewKeepDockVisible)
        defaults.set(true, forKey: DefaultsKey.dockPreviewEnabled)
        defaults.set("allExceptSelected", forKey: DefaultsKey.dockPreviewAppScope)
        func exclude(_ apps: [String]) {
            defaults.set(apps, forKey: DefaultsKey.dockPreviewSelectedApps)
            service.syncWithPreferences()
        }
        defer {
            service.stop()
            WindowEnumerator.onRead = nil
            WindowPreviewProvider.onCapture = nil
            WindowPreviewProvider.completion = nil
            WindowPreviewProvider.lastTask = nil
        }
        exclude([second])
        WindowEnumerator.reads = []
        WindowPreviewProvider.keys = []
        WindowPreviewProvider.cacheReads = []
        App.lookupCount = 0
        service.nearDock = false
        for _ in 0..<100 { service.handleMouseMoved(outside) }
        suite.expect(service.dockLookups == 0, "movement away from the Dock never resolves a tile")
        service.nearDock = true
        service.handleMouseMoved(ownIcon)
        let pending = service.pendingHover
        for _ in 0..<100 { service.handleMouseMoved(ownIcon) }
        suite.expect(service.dockLookups == 1 && App.lookupCount == 0 && pending?.token == service.pendingHover?.token,
                     "a filtered hover reuses its timer and hit inside the icon")
        service.revealedDockHit = next
        service.handleMouseMoved(CGPoint(x: 761, y: 40))
        service.beginSession(next)
        suite.expect(pending?.prefetchWorkItem?.isCancelled == true && service.pendingHover == nil
                     && WindowEnumerator.reads.isEmpty && WindowPreviewProvider.cacheReads.isEmpty
                     && WindowPreviewProvider.keys.isEmpty && !service.dockAutohideHold.isHolding,
                     "crossing the icon margin into an excluded tile cancels work before enumeration or capture")

        service.revealedDockHit = source
        service.handleMouseMoved(ownIcon)
        WindowEnumerator.onRead = { exclude([first]) }
        service.pendingHover?.prefetchWorkItem?.perform()
        WindowEnumerator.onRead = nil
        suite.expect(WindowEnumerator.reads == [20] && service.pendingHover == nil && !service.isVisible,
                     "changing the rule during prefetch discards its result")
        exclude([])
        service.handleMouseMoved(ownIcon)
        WindowEnumerator.onRead = { exclude([first]) }
        service.pendingHover?.workItem.perform()
        WindowEnumerator.onRead = nil
        suite.expect(WindowEnumerator.reads == [20, 20] && !service.isVisible && WindowPreviewProvider.keys.isEmpty
                     && WindowPreviewProvider.cacheReads.isEmpty && !service.dockAutohideHold.isHolding,
                     "a rule changed inside the opening window read prevents cache, capture and Dock hold")
        exclude([])
        WindowPreviewProvider.onCapture = { exclude([first]) }
        service.beginSession(source)
        WindowPreviewProvider.onCapture = nil
        suite.expect(!service.isVisible && service.windows.isEmpty && !service.dockAutohideHold.isHolding
                     && WindowPreviewProvider.lastTask?.isCancelled == true,
                     "a capture task returned after exclusion is cancelled without opening the panel")

        exclude([second])
        service.handleMouseMoved(ownIcon)
        service.pendingHover?.prefetchWorkItem?.perform()
        let reads = WindowEnumerator.reads
        service.pendingHover?.workItem.perform()
        let oldOwner = service.sessionOwner()
        let oldCapture = WindowPreviewProvider.completion
        let image = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            .makeImage()!
        oldCapture?(21, image)
        suite.expect(service.isVisible && service.dockAutohideHold.isHolding && WindowEnumerator.reads == reads
                     && WindowPreviewProvider.keys.last == DefaultsKey.windowPreviewExcludedApps,
                     "an allowed hover uses the prefetch and the independent thumbnail pause preference")
        guard let dragged = service.windows.first else {
            suite.expect(false, "an allowed preview provides a window for the drag")
            return
        }
        service.close(dragged, quitAppOnClose: false)
        service.beginWindowDrag(dragged)
        service.revealedDockHit = next
        service.handleMouseMoved(neighbor)
        exclude([])
        suite.expect(service.isDraggingWindow && service.currentSession?.pid == 20 && service.pendingHover == nil,
                     "permitting another icon cannot interrupt an allowed drag")
        exclude([first])
        service.endWindowDrag(dragged)
        suite.expect(!service.isDraggingWindow && !service.isVisible && !service.dockAutohideHold.isHolding
                     && WindowActivator.placed.isEmpty,
                     "excluding the drag source tears down the session and releases the hidden Dock")

        exclude([])
        service.beginSession(source)
        oldOwner()?.togglePinned()
        oldCapture?(21, image)
        service.selectedWindowID = 21
        service.closeCompletion?(true)
        suite.expect(oldOwner() == nil && service.isVisible && service.selectedWindowID == 21 && service.pinnedPanels.isEmpty
                     && service.previews.isEmpty,
                     "old close, pin and thumbnail callbacks cannot affect a reopened session with the same window ID")
        let menu = NSMenu()
        service.begin(menu, from: service.panel)
        let menuOwner = service.sessionOwner()
        exclude([first])
        service.end(menu, at: neighbor)
        service.beginSession(next)
        menuOwner()?.togglePinned()
        settle()
        suite.expect(service.currentSession?.pid == 30 && service.pinnedPanels.isEmpty
                     && service.trackingMenu == nil && service.pendingHover == nil,
                     "a late menu action cannot pin the new app after excluding the old one")
        service.togglePinned()
        guard let pinned = service.pinnedPanels.values.first, let timer = pinned.refreshTimer,
              let window = pinned.windows.first else {
            suite.expect(false, "an allowed menu action pins a real model and starts its timer")
            return
        }
        App.lookupCount = 0
        timer.fire()
        let task = WindowPreviewProvider.lastTask
        let completion = WindowPreviewProvider.completion
        suite.expect(timer.isValid && task?.isCancelled == false && WindowEnumerator.reads.last == 30
                     && App.lookupCount == 2
                     && WindowPreviewProvider.keys.last == DefaultsKey.windowPreviewExcludedApps,
                     "the pin timer checks identity around one read and uses the Dock pause list")
        WindowActivator.closed = []
        pinned.closeWindow(window)
        let readsBeforeClose = WindowEnumerator.reads
        exclude([second])
        pinned.closeWindow(window)
        pinned.refreshWindows()
        completion?(31, image)
        RunLoop.current.run(until: Date().addingTimeInterval(0.23))
        suite.expect(service.pinnedPanels.isEmpty && service.pinnedPanelWindows.isEmpty
                     && task?.isCancelled == true && !timer.isValid && pinned.previews.isEmpty,
                     "a retained excluded pin invalidates its timer and discards the late capture")
        suite.expect(WindowEnumerator.reads == readsBeforeClose && WindowActivator.closed == [window],
                     "a retained excluded pin ignores later refresh and close callbacks")

        exclude([])
        service.beginSession(source)
        service.togglePinned()
        let before = WindowPreviewProvider.keys.count
        WindowEnumerator.onRead = { exclude([first]) }
        service.pinnedPanels.values.first?.refreshTimer?.fire()
        WindowEnumerator.onRead = nil
        suite.expect(service.pinnedPanels.isEmpty && WindowPreviewProvider.keys.count == before,
                     "a rule changed in the pinned window read prevents a new capture")
        exclude([])
        service.beginSession(next)
        service.togglePinned()
        let readsBeforeReuse = WindowEnumerator.reads
        _ = hit(30, bundleIdentifier: second)
        service.pinnedPanels.values.first?.refreshTimer?.fire()
        suite.expect(service.pinnedPanels.isEmpty && WindowEnumerator.reads == readsBeforeReuse,
                     "even the same bundle reusing a PID cannot inherit an old pin")
        service.revealedDockHit = source
        service.handleMouseMoved(ownIcon)
        source.app.isTerminated = true
        service.pendingHover?.prefetchWorkItem?.perform()
        service.pendingHover?.workItem.perform()
        suite.expect(!service.isVisible && WindowEnumerator.reads == readsBeforeReuse,
                     "a terminated hover target cannot reach prefetch or opening")
        let replacement = hit(20, bundleIdentifier: first)
        service.revealedDockHit = replacement
        service.handleMouseMoved(ownIcon)
        service.revealedDockHit = hit(20, bundleIdentifier: second)
        service.pendingHover?.prefetchWorkItem?.perform()
        service.pendingHover?.workItem.perform()
        suite.expect(!service.isVisible && WindowEnumerator.reads == readsBeforeReuse,
                     "a different app reusing the PID cannot inherit a pending hover")
        service.beginSession(service.revealedDockHit!)
        service.togglePinned()
        service.permissions.screenRecording = false
        service.syncWithPreferences()
        suite.expect(!service.isRunning && service.pinnedPanels.isEmpty && service.blockedReason == .missingScreenRecording,
                     "app rules cannot bypass the existing thumbnail permission requirement")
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
        appFilterChecks(suite)
        checkContextMenu(suite)
        checkObservers(suite)
        checkOwnership(suite)
        checkSessions(suite)
        checkDismissal(suite)
        checkLifetime(suite)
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
