// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

private typealias PanelRecoveryPolicy = StatusItemAnchorSupport

/// Current production close, show and geometry methods against controlled windows.
/// Native event objects are data only; nothing is posted and no window is created.
enum MenuPanelRecoveryTests {
    final class Queue {
        var jobs: [() -> Void] = []
        var delayedJobs: [() -> Void] = []
        func async(execute work: @escaping () -> Void) { jobs.append(work) }
        func asyncAfter(deadline: DispatchTime, execute work: @escaping () -> Void) { delayedJobs.append(work) }
        func drain() { while !jobs.isEmpty { jobs.removeFirst()() } }
        func drainDelayed() { let pending = delayedJobs; delayedJobs = []; pending.forEach { $0() } }
    }
    enum DispatchQueue { static var main = Queue() }
    final class NSScreen {
        static var screens = [NSScreen()]
        static var withMenuBar: NSScreen? { screens.first }
        static var pointerVisibleFrame: CGRect { screens.first?.visibleFrame ?? .zero }
        var frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        var visibleFrame = CGRect(x: 0, y: 0, width: 1920, height: 1050)
        var isStillAttached = true
        var displayID = 1
    }
    final class NSWindow {
        static let didMoveNotification = Notification.Name("move")
        static let didResizeNotification = Notification.Name("resize")
        static let didUpdateNotification = Notification.Name("update")
        var frame: CGRect
        var screen: NSScreen? = NSScreen.screens.first
        var windowNumber = 71
        var alphaValue = 1.0
        var ignoresMouseEvents = false
        var contentView: View? = View()
        init(_ frame: CGRect) { self.frame = frame }
        func convertToScreen(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: frame.minX, dy: frame.minY) }
        func frameRect(forContentRect rect: CGRect) -> CGRect {
            CGRect(origin: rect.origin, size: CGSize(width: rect.width, height: rect.height + 28))
        }
        func setFrame(_ rect: CGRect, display: Bool) {
            frame = rect
            screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) }
            NotificationCenter.default.post(name: Self.didMoveNotification, window: self)
        }
        func animator() -> NSWindow { self }
        func makeKey() {}
        func close() {}
    }
    typealias NSPanel = NSWindow
    /// Applies the change at once and holds the completion until the test ends the fade.
    final class NSAnimationContext {
        static var completions: [() -> Void] = []
        var duration = 0.0
        static func runAnimationGroup(_ changes: (NSAnimationContext) -> Void,
                                      completionHandler: (() -> Void)? = nil) {
            changes(NSAnimationContext())
            if let completionHandler { completions.append(completionHandler) }
        }
        static func finish() { let pending = completions; completions = []; pending.forEach { $0() } }
    }
    final class View {
        var window: NSWindow?
        func layoutSubtreeIfNeeded() {}
    }
    final class Controller { let view = View() }
    final class NSStatusBarButton {
        var window: NSWindow? = NSWindow(CGRect(x: 682, y: 1050, width: 36, height: 30))
        var bounds = CGRect(x: 0, y: 0, width: 36, height: 30)
        func convert(_ rect: CGRect, to: Any?) -> CGRect { rect }
    }
    final class Popover {
        var animates = true
        var isShown = false
        var contentViewController: Controller? = Controller()
        var fails = false
        var attempts = 0
        var measuredScreen: NSScreen?
        // The animated close keeps the panel on screen until it finishes.
        func performClose(_ sender: Any?) {}
        /// AppKit sends willClose and didClose inside a close without animation.
        var closeNotifies: (() -> Void)?
        var showNotifies: (() -> Void)?
        func close() { isShown = false; closeNotifies?() }
        func show(relativeTo: CGRect, of button: NSStatusBarButton, preferredEdge: NSRectEdge) {
            attempts += 1
            measuredScreen = PanelInteractionState.shared.anchorScreen
            showNotifies?()
            guard !fails, let window = button.window else { return }
            contentViewController?.view.window = NSWindow(CGRect(x: window.frame.midX - 166, y: 530, width: 332, height: 500))
            isShown = true
        }
    }
    final class Center {
        var observers: [(token: NSObject, name: Notification.Name, object: Any?, body: (Notification) -> Void)] = []
        var additions = 0
        func addObserver(forName: Notification.Name, object: Any?, queue: OperationQueue?,
                         using body: @escaping (Notification) -> Void) -> NSObjectProtocol {
            additions += 1
            let token = NSObject(); observers.append((token, forName, object, body)); return token
        }
        func removeObserver(_ token: NSObjectProtocol) { observers.removeAll { $0.0 === token } }
        func post(name: Notification.Name, window: NSWindow) {
            for (_, observedName, object, body) in observers
                where observedName == name && object as? NSWindow === window {
                body(Notification(name: name, object: window))
            }
        }
    }
    enum NotificationCenter { static var `default` = Center() }
    final class Application {
        var currentEvent: NSEvent?
        var keyWindow: NSWindow?
        var modalWindow: NSWindow?
        func activate(ignoringOtherApps: Bool) { NSWorkspace.shared.frontmostApplication = NSRunningApplication.current }
    }
    final class NSRunningApplication {
        static let current = NSRunningApplication(pid: 100)
        let processIdentifier: pid_t
        var isTerminated = false
        var activations = 0
        init(pid: pid_t) { processIdentifier = pid }
        func activate(from: NSRunningApplication, options: [Int]) -> Bool {
            activations += 1
            NSWorkspace.shared.frontmostApplication = self
            return true
        }
        @discardableResult
        func activate(options: [Int]) -> Bool { activate(from: .current, options: options) }
    }
    final class NSWorkspace {
        static var shared = NSWorkspace()
        static let activeSpaceDidChangeNotification = Notification.Name("activeSpaceChanged")
        static let didActivateApplicationNotification = Notification.Name("appActivated")
        static let applicationUserInfoKey = "application"
        let notificationCenter = Center()
        var frontmostApplication: NSRunningApplication?
    }
    enum ActivationHandoff { static func yield(to source: NSRunningApplication) {} }
    static var NSApp = Application()
    final class StatusController {
        var held = false
        let button: NSStatusBarButton? = NSStatusBarButton()
        var drawnPoint: CGPoint?
        func localPoint(_ point: CGPoint, on screen: NSScreen, in button: NSStatusBarButton) -> CGPoint? { drawnPoint }
        func mainItemAnchorRect() -> NSRect? { button?.bounds }
        func setMicBadgeHeld(_ value: Bool) { held = value }
    }
    typealias MetricDetailKind = String
    struct MenuBarMetric: Equatable { let detailKind: String }
    enum Module { case system }
    enum NotchSupport {
        static func routesAppPanel() -> Bool { false }
        static func modules() -> [Module] { [] }
    }
    final class NotchService {
        static let shared = NotchService()
        var acceptsSystemFeedback = false
        func openAppPanel(toggle: Bool) {}
        func showMetric(_ metric: String, fromMenuBar reading: MenuBarMetric) {}
    }
    final class MenuPanelFocus {
        static var shared = MenuPanelFocus()
        var activeMetric: String? = "network"
        var request: String?
        func focus(_ metric: String) { activeMetric = metric; request = metric }
        func showNormalPanel() { activeMetric = nil; request = nil }
        var switching = false
        var popoverIsVisible = false
        func setSwitchingMetricAnchor(_ value: Bool) { switching = value }
        func setPopoverVisible(_ value: Bool) { popoverIsVisible = value }
        func clearMetricFocus() { activeMetric = nil }
    }
    enum Needs { case none, network }
    final class SystemMonitor {
        static var shared = SystemMonitor()
        var needs: Needs = .network
        func setMenuPanelNeeds(_ value: Needs) { needs = value }
    }
    final class ProcessUsageService {
        static var shared = ProcessUsageService()
        var releases = 0
        func stopNetworkMonitoring() { releases += 1 }
        func clearCachedRows() {}
    }
    enum ResponsibleProcess { static func clearIconCache() {} }
    final class PanelInteractionState {
        static var shared = PanelInteractionState()
        var viewKeepsPopoverOpen = false
        var isPresentingPopoverModal = false
        var anchorScreen: NSScreen?
        var preventsPopoverDismissal: Bool {
            viewKeepsPopoverOpen || isPresentingPopoverModal
        }
    }
    enum StatusItemAnchorSupport {
        static func panelActivationSource<App>(after change: PanelActivationChange<App>, current: App?,
                                               isOwnApp: (App) -> Bool) -> App? {
            PanelRecoveryPolicy.panelActivationSource(after: change, current: current, isOwnApp: isOwnApp)
        }
        static func shouldReturnActivation(to sourcePID: pid_t?, ownPID: pid_t, frontmostPID: pid_t?,
                                           ownWindowIsKey: Bool, closeReason: PanelCloseReason?) -> Bool {
            PanelRecoveryPolicy.shouldReturnActivation(to: sourcePID, ownPID: ownPID, frontmostPID: frontmostPID,
                                                       ownWindowIsKey: ownWindowIsKey, closeReason: closeReason)
        }
        static func anchorDriftX(clickX: Double, reportedMidX: Double, buttonWidth: Double) -> Double? {
            PanelRecoveryPolicy.anchorDriftX(clickX: clickX, reportedMidX: reportedMidX, buttonWidth: buttonWidth)
        }
        static func isTrustworthyStatusFrame(_ frame: CGRect,
                                             screenFrames: [CGRect] = NSScreen.screens.map(\.frame)) -> Bool {
            PanelRecoveryPolicy.isTrustworthyStatusFrame(frame, screenFrames: screenFrames)
        }
        static func pinnedPanelFrame(size: CGSize, anchorMidX: CGFloat, anchorTop: CGFloat, visibleFrame: CGRect) -> CGRect {
            PanelRecoveryPolicy.pinnedPanelFrame(size: size, anchorMidX: anchorMidX, anchorTop: anchorTop, visibleFrame: visibleFrame)
        }
        static func shouldReopenPanel(closedByApp: Bool, lastFrame: CGRect?, panelWindowNumber: Int?,
                                      event: NSEvent?, secondsSinceLastReopen: TimeInterval) -> Bool {
            PanelRecoveryPolicy.shouldReopenPanel(closedByApp: closedByApp, lastFrame: lastFrame,
                panelWindowNumber: panelWindowNumber, event: event, secondsSinceLastReopen: secondsSinceLastReopen)
        }
    }
    final class Transition {
        let motionEnabled = true
        var linked = false
        func lift(_ status: StatusController) {}
        func present(_ window: NSWindow, status: StatusController,
                     main: Bool, animated: Bool, tipX: CGFloat) { linked = main }
        func reopen(_ window: NSWindow) -> Bool {
            if linked { window.alphaValue = 1 }
            return linked
        }
        func switchAnchor(main: Bool) { linked = main }
        func dismiss(_ window: NSWindow, tipX: CGFloat, completion: @escaping () -> Void) {
            NSAnimationContext.runAnimationGroup({ _ in window.alphaValue = 0 }, completionHandler: completion)
        }
        func reset() { linked = false }
    }
    class Fixture {
        let panelTransition = Transition()
        let popover = Popover()
        let statusController: StatusController! = StatusController()
        var popoverIsClosing = false
        var popoverCloseFadeSerial = 0
        var popoverIsFadingOut = false
        weak var fadingPopoverWindow: NSWindow?
        var popoverIsReopening = false
        var metricAnchorSwitchSerial = 0
        private var storedMetricReading: MenuBarMetric?
        var activeMetricReading: MenuBarMetric? {
            get {
                guard MenuPanelFocus.shared.activeMetric != nil else { return nil }
                return storedMetricReading
            }
            set { storedMetricReading = newValue }
        }
        var scheduledReanchors = 0
        func scheduleMetricAnchorSwitch(to metric: String, anchoredTo button: NSStatusBarButton,
                                        anchorRect: NSRect) {
            scheduledReanchors += 1
        }
        var popoverCloseIsAppRequested = false
        var popoverIsSwitchingAnchor = false
        var settingsWindow: NSWindow?
        var isTerminating = false
        var popoverLastFrame: CGRect?
        var popoverLastWindowNumber: Int?
        var popoverForeignReopenAt = Date.distantPast
        var lastStatusClick: (point: NSPoint, at: Date)?
        static let statusClickFreshness: TimeInterval = 0.5
        static let statusClickEventTypes: Set<NSEvent.EventType> = [
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
        ]
        var popoverPositioningPanel: NSPanel?
        var popoverDriftObservers: [NSObjectProtocol] = []
        var monitors = false
        func removePopoverDismissMonitor() { monitors = false }
        func installPopoverDismissMonitor() { monitors = true }
        var popoverCloseReason: PanelCloseReason?
        var popoverCloseCompletions: [() -> Void] = []
        var panelActivationSource: NSRunningApplication?
        var panelActivationObservers: [NSObjectProtocol] = []
        var activationTracking: Bool { !panelActivationObservers.isEmpty }
        var activationTrackingStarts: Int { NSWorkspace.shared.notificationCenter.additions / 2 }
        var switchesDesktop = false
        func handbackWouldSwitchDesktop(to pid: pid_t) -> Bool { switchesDesktop }
        var onFullScreenSpace = false
        func isOnFullScreenSpace(_ screen: NSScreen?) -> Bool { onFullScreenSpace }
        func closePopover() { popover.isShown = false }
        enum menuBarLog {
            static var messages: [String] = []
            static func log(_ message: String) { messages.append(message) }
        }
        let presentationLogStart = menuBarLog.messages.count
        var presentationLogs: [String] {
            menuBarLog.messages.dropFirst(presentationLogStart).filter { $0.hasPrefix("panel open show=") }
        }
        var presentationLogFlushes: Int { presentationLogs.count }
        func configurePopoverWindow(_ window: NSWindow) {}
        func animatePopoverOpen(_ window: NSWindow) {}
        @discardableResult func useStablePopoverPositioningViewIfNeeded(_ window: NSWindow) -> Bool { false }
    }

    static func event(_ type: NSEvent.EventType = .leftMouseDown, window: Int = 71,
                      location: CGPoint = CGPoint(x: 100, y: 100), age: TimeInterval = 0) -> NSEvent? {
        let timestamp = ProcessInfo.processInfo.systemUptime - age
        if type == .keyDown || type == .keyUp || type == .flagsChanged {
            return NSEvent.keyEvent(with: type, location: location, modifierFlags: [], timestamp: timestamp,
                windowNumber: window, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)
        }
        return NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: timestamp,
            windowNumber: window, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
    }

    static func run(_ expect: (Bool, String) -> Void) {
        let start = CGRect(x: 900, y: 1080, width: 26, height: 20)
        let end = CGRect(x: 750, y: 984, width: 48, height: 28)
        let open = MenuPanelPose.open
        let closed = MenuPanelPose.closed
        expect(closed.scale == 0.001, "closed pose starts from the 0.001 anchored scale")
        expect(closed.iconFrame(from: start, to: end) == start && open.iconFrame(from: start, to: end) == end,
               "the mark follows an off-center slot to the actual header")
        let earlyOpen = closed.sample(opening: true, time: 0.05)
        expect(earlyOpen.flight > 0 && earlyOpen.opacity > 0 && earlyOpen.scale > closed.scale,
               "both the mark and card bloom immediately in unison")
        let earlyClose = open.sample(opening: false, time: 0.2)
        expect(earlyClose.opacity == 1 && earlyClose.scale < 1,
               "the card stays solid during the initial suck-in before fading")
        let halfClose = open.sample(opening: false, time: 0.5)
        expect(halfClose.opacity > 0.2 && halfClose.scale > closed.scale && halfClose.scale < 1
               && abs(halfClose.flight - (halfClose.scale - closed.scale) / (1 - closed.scale)) < 0.001,
               "the card and mark stay synchronized while retracting back into the slot")
        for i in 0...100 {
            let t = CGFloat(i) / 100
            let grow = closed.sample(opening: true, time: t)
            let previous = closed.sample(opening: true, time: t - 0.01)
            expect(grow.stretch == 0
                   && grow.flight >= previous.flight && grow.flight <= 1
                   && grow.scale >= previous.scale && grow.scale <= 1
                   && grow.opacity >= previous.opacity && grow.opacity <= 1,
                   "opening approaches the header and the full card without stretch or bounce")
            let pull = open.sample(opening: false, time: t)
            let prevPull = open.sample(opening: false, time: t - 0.01)
            let reversed = pull.sample(opening: true, time: 0)
            expect(reversed.iconFrame(from: start, to: end) == pull.iconFrame(from: start, to: end)
                   && reversed.opacity == pull.opacity && reversed.scale == pull.scale, "reversal preserves both surfaces")
            expect(pull.stretch == 0
                   && pull.flight >= 0 && pull.flight <= 1 && pull.flight <= prevPull.flight
                   && pull.scale >= closed.scale && pull.scale <= 1 && pull.scale <= prevPull.scale
                   && pull.opacity >= 0 && pull.opacity <= 1 && pull.opacity <= prevPull.opacity,
                   "closing retracts monotonically without stretch or bounce")
        }
        let bounds = CGRect(x: 0, y: 0, width: 332, height: 420)
        let safe = bounds.insetBy(dx: 13, dy: 13)
        expect(MenuPanelGeometry.cardContentRect(bounds: bounds, safeArea: .zero, fullSize: false) == bounds,
               "an inset popover keeps the complete content while its safe area is pending")
        expect(MenuPanelGeometry.cardContentRect(bounds: bounds, safeArea: .zero, fullSize: true) == nil,
               "a full-size popover reserves its arrow gap until layout settles")
        for fullSize in [false, true] {
            expect(MenuPanelGeometry.cardContentRect(bounds: bounds, safeArea: safe, fullSize: fullSize) == safe,
                   "the card tracks the published safe area in both popover layouts")
            let stale = CGRect(x: 0, y: 0, width: 332, height: 480)
            expect(MenuPanelGeometry.cardContentRect(bounds: bounds, safeArea: stale, fullSize: fullSize) == bounds,
                   "a stale safe area cannot extend the backdrop past the controls during resize")
        }
        // The hosting view can change preferred height during the first frame.
        // A combined status item can put the icon well off the panel center.
        for height: CGFloat in [456, 426] {
            let frame = CGRect(x: 685, y: 1082 - height, width: 358, height: height)
            for flipped in [false, true] {
                for anchor in [CGPoint.zero, CGPoint(x: 0.5, y: 0.5)] {
                    let t = MenuPanelGeometry.transform(scale: 0.38, tipX: 934, frame: frame,
                                                        anchor: anchor, flipped: flipped)
                    let x = 249 - frame.width * anchor.x
                    let y = ((flipped ? 0 : 1) - anchor.y) * height
                    expect(abs(x * t.m11 + t.m41 - x) < 0.001 && abs(y * t.m22 + t.m42 - y) < 0.001,
                           "the clicked tip stays fixed while the panel settles at height \(height)")
                }
            }
        }
        func setup(corrected: Bool = false, present: Bool = true) -> Host {
            DispatchQueue.main = Queue(); NotificationCenter.default = Center(); NSAnimationContext.completions = []
            NSScreen.screens = [NSScreen()]; NSApp = Application(); NSWorkspace.shared = NSWorkspace()
            MenuPanelFocus.shared = MenuPanelFocus(); SystemMonitor.shared = SystemMonitor()
            ProcessUsageService.shared = ProcessUsageService(); PanelInteractionState.shared = PanelInteractionState()
            let host = Host()
            if corrected {
                host.statusController.button!.window!.frame.origin.x = 1482
                host.lastStatusClick = (CGPoint(x: 700, y: 1065), Date())
            }
            if present { host.showPopover(animate: false, activate: false) }
            expect(MenuPanelFocus.shared.popoverIsVisible == host.popover.isShown,
                   "panel presentation follows the actual show result")
            NSApp.currentEvent = event()
            return host
        }
        do {
            let host = setup()
            expect(host.panelTransition.linked, "the main button owns the header avatar")
            host.showMetricPanel(for: MenuBarMetric(detailKind: "cpu"),
                                 anchoredTo: host.statusController.button!,
                                 anchorRect: host.statusController.button!.bounds)
            expect(!host.panelTransition.linked && host.popover.isShown && host.popover.attempts == 1,
                   "a metric restores the main icon without replaying the opening")
        }
        do {
            let host = setup()
            expect(host.panelTransition.linked, "the main button owns the header avatar")
            host.reanchorMetricPopover(to: "cpu",
                                       anchoredTo: host.statusController.button!,
                                       anchorRect: host.statusController.button!.bounds)
            close(host)
            expect(host.panelTransition.linked, "finishPopoverClose defers reset while switching anchor")
            DispatchQueue.main.drainDelayed()
            expect(!host.panelTransition.linked && !host.statusController.held,
                   "closing during the anchor-switch window still resets the panel transition")
        }
        func close(_ host: Host) {
            host.popover.isShown = false
            host.popoverWillClose(Notification(name: Notification.Name("willClose")))
            host.popoverDidClose(Notification(name: Notification.Name("closed")))
        }
        // A close Vorssaint asks for itself, which marks it app requested.
        func requestClose(_ host: Host, _ reason: PanelCloseReason) {
            host.closePopoverNow(animated: false, reason: reason, completion: nil)
            host.popoverWillClose(Notification(name: Notification.Name("willClose")))
            host.popoverDidClose(Notification(name: Notification.Name("closed")))
        }
        func trackingSetup() -> (Host, NSRunningApplication) {
            let host = setup(present: false)
            let source = NSRunningApplication(pid: 777)
            NSWorkspace.shared.frontmostApplication = source
            host.showPopover(animate: false)
            return (host, source)
        }
        func notifyCloses(_ host: Host) {
            host.popover.closeNotifies = { [unowned host] in
                host.popoverWillClose(Notification(name: Notification.Name("willClose")))
                host.popoverDidClose(Notification(name: Notification.Name("closed")))
            }
        }
        for corrected in [false, true] {
            let host = setup(corrected: corrected)
            expect(host.popoverLastFrame?.midX == 700, "recovery remembers the final visible position, including initial correction")
            host.lastStatusClick = (CGPoint(x: 700, y: 1065), Date().addingTimeInterval(-5))
            close(host)
            expect(host.popover.isShown && host.popoverLastFrame?.midX == 700,
                   "fresh panel click recovers at its existing anchor even after the opening click expires")
            expect(MenuPanelFocus.shared.popoverIsVisible,
                   "panel content stays active after a successful anchor recovery")
            expect(MenuPanelFocus.shared.activeMetric == "network" && SystemMonitor.shared.needs == .network,
                   "recovery preserves metric focus and sampling")
            DispatchQueue.main.drain()
            expect(!host.popoverIsSwitchingAnchor && host.monitors, "recovery ends switching and keeps dismissal monitors")
            close(host); DispatchQueue.main.drain()
            expect(!host.popover.isShown && SystemMonitor.shared.needs == .none && !host.statusController.held,
                   "immediate second close stays closed and releases resources")
            expect(!MenuPanelFocus.shared.popoverIsVisible,
                   "closed panel content stops observing live section updates")
        }
        for origin in [CGPoint.zero, CGPoint(x: 1920, y: 0), CGPoint(x: -1366, y: 0),
                       CGPoint(x: 0, y: 1080), CGPoint(x: 0, y: -1024)] {
            let host = setup(present: false)
            let clickedScreen = NSScreen()
            clickedScreen.displayID = 2
            clickedScreen.frame = CGRect(origin: origin, size: CGSize(width: 1366, height: 1024))
            clickedScreen.visibleFrame = CGRect(origin: origin, size: CGSize(width: 1366, height: 1000))
            if origin == .zero {
                // Sidecar is the primary display, with the Mac to its right.
                NSScreen.screens[0].frame.origin.x = 1366
                NSScreen.screens[0].visibleFrame.origin.x = 1366
                host.statusController.button!.window!.frame.origin.x += 1366
                NSScreen.screens.insert(clickedScreen, at: 0)
            } else {
                NSScreen.screens.append(clickedScreen)
            }
            // The reported status frame stays on the Mac. The click is on the
            // iPad's top row, including the shared boundary in a vertical layout.
            let point = CGPoint(x: origin.x + 700, y: clickedScreen.frame.maxY)
            host.lastStatusClick = (point, Date())
            host.showPopover(animate: false, activate: false)
            expect(host.popover.measuredScreen === clickedScreen,
                   "panel height uses the clicked display before presentation at \(origin)")
            expect(host.popoverAnchor?.screen === clickedScreen
                   && host.popoverAnchor?.overridesSoundFrame == true,
                   "click overrides a valid status frame on another display at \(origin)")
            let frame = host.popover.contentViewController!.view.window!.frame
            expect(clickedScreen.visibleFrame.contains(frame) && frame.midX == point.x
                   && frame.maxY == clickedScreen.visibleFrame.maxY,
                   "panel opens below the clicked menu bar at \(origin)")

            host.lastStatusClick = (point, Date().addingTimeInterval(-5))
            close(host)
            expect(host.popover.measuredScreen === clickedScreen
                   && host.popoverLastFrame == frame,
                   "recovery retains the clicked display after the opening click expires at \(origin)")
            DispatchQueue.main.drain()
        }
        do {
            let host = setup(present: false)
            let other = NSScreen()
            other.displayID = 2
            other.frame.origin.x = 1920
            NSScreen.screens.append(other)
            host.lastStatusClick = (CGPoint(x: 2600, y: 1065), Date().addingTimeInterval(-1))
            host.showPopover(animate: false, activate: false)
            expect(host.popoverAnchor?.screen === NSScreen.screens[0]
                   && host.popoverAnchor?.overridesSoundFrame == false,
                   "an expired click cannot move a later presentation to another display")
        }
        do {
            let host = setup()
            host.popover.isShown = false
            host.endPopoverDriftCorrection()
            host.statusController.button!.window!.frame.origin.y = 1100
            host.lastStatusClick = (CGPoint(x: 1100, y: 1065), Date())
            host.showPopover(animate: false, activate: false)
            expect(host.popoverLastFrame?.midX == 1100,
                   "a new physical click takes priority over a remembered anchor")
        }
        do {
            let host = setup(present: false)
            let screen = NSScreen()
            screen.displayID = 2
            screen.frame.origin.x = 1920
            screen.visibleFrame.origin.x = 1920
            NSScreen.screens.append(screen)
            host.statusController.button!.window!.frame.origin.x += 1920
            host.showPopover(animate: false, activate: false)
            let panel = host.popover.contentViewController!.view.window!
            panel.setFrame(CGRect(x: 3200, y: 530, width: 332, height: 500), display: false)
            let settings = NSWindow(CGRect(x: 100, y: 100, width: 800, height: 700))
            host.positionSettingsWindow(settings, force: false)
            expect(screen.visibleFrame.contains(settings.frame) && !settings.frame.intersects(panel.frame),
                   "reopened Settings moves from the Mac to the panel's display")
            let placed = settings.frame
            host.positionSettingsWindow(settings, force: false)
            expect(settings.frame == placed, "Settings keeps its position on the requested display")
            host.popover.isShown = false
            let freshSettings = NSWindow(CGRect(x: 100, y: 100, width: 800, height: 700))
            host.positionSettingsWindow(freshSettings, force: true, on: screen)
            expect(screen.visibleFrame.contains(freshSettings.frame),
                   "new Settings uses the invocation display even without an open panel")
            screen.isStillAttached = false
            NSScreen.screens.removeLast()
            freshSettings.screen = NSScreen.screens.first
            host.positionSettingsWindow(freshSettings, force: false, on: screen)
            expect(NSScreen.screens[0].visibleFrame.contains(freshSettings.frame),
                   "Settings stays reachable if the requested display disconnects before placement")
        }
        do {
            let host = setup(present: false)
            let button = host.statusController.button!
            button.bounds.size.width = 120
            host.statusController.drawnPoint = CGPoint(x: 80, y: 15)
            host.lastStatusClick = (CGPoint(x: 744, y: 1065), Date())
            let reading = CGRect(x: 60, y: 0, width: 30, height: 30)
            host.showPopover(anchor: button, anchorRect: reading, animate: false, activate: false)
            expect(host.popoverAnchor?.tipX == 739 && host.popoverAnchor?.overridesSoundFrame == true,
                   "a click overlapping a stale wide window anchors under the drawn reading's center")
        }
        for invalidEvent in [nil, event(.keyDown), event(age: 1), event(age: -1)] {
            let host = setup(present: false)
            host.lastStatusClick = (CGPoint(x: 1100, y: 1065), Date())
            NSApp.currentEvent = invalidEvent
            host.captureStatusClick()
            expect(host.lastStatusClick == nil,
                   "keyboard, accessibility and stale events clear the previous status click")
        }
        for kind in ["requested", "missing event", "other window", "old click", "future click", "outside",
                     "movement", "escape", "key release", "modifier", "no frame", "no window number",
                     "missing button", "missing window", "screen detached", "terminating", "switching"] {
            let host = setup()
            switch kind {
            case "requested": host.popoverCloseIsAppRequested = true
            case "missing event": NSApp.currentEvent = nil
            case "other window": NSApp.currentEvent = event(window: 72)
            case "old click": NSApp.currentEvent = event(age: 1)
            case "future click": NSApp.currentEvent = event(age: -1)
            case "outside": NSApp.currentEvent = event(location: CGPoint(x: -1, y: 10))
            case "movement": NSApp.currentEvent = event(.mouseMoved)
            case "escape": NSApp.currentEvent = event(.keyDown)
            case "key release": NSApp.currentEvent = event(.keyUp)
            case "modifier": NSApp.currentEvent = event(.flagsChanged)
            case "no frame": host.popoverLastFrame = nil
            case "no window number": host.popoverLastWindowNumber = nil
            case "missing button": host.popoverAnchor = nil
            case "missing window": host.statusController.button!.window = nil
            case "screen detached": NSScreen.screens[0].isStillAttached = false
            case "terminating": host.isTerminating = true
            default: host.popoverIsSwitchingAnchor = true
            }
            close(host); DispatchQueue.main.drain()
            expect(!host.popover.isShown && host.popover.attempts == 1, "no automatic reopen for \(kind)")
        }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp] {
            let host = setup(); NSApp.currentEvent = event(type); close(host)
            expect(host.popover.isShown, "fresh click phase \(type.rawValue) targets the panel")
            DispatchQueue.main.drain()
        }
        do {
            let host = setup(); host.popover.fails = true; close(host); DispatchQueue.main.drain()
            expect(!host.popover.isShown && !host.monitors && SystemMonitor.shared.needs == .none
                   && !host.statusController.held && host.popoverDriftObservers.isEmpty,
                   "failed presentation releases observers, sampling and held status badge")
            expect(!MenuPanelFocus.shared.popoverIsVisible,
                   "failed presentation leaves panel content inactive")
        }
        do {
            let host = setup(); close(host); close(host); DispatchQueue.main.drain()
            expect(host.popover.attempts == 2 && !host.popover.isShown && SystemMonitor.shared.needs == .none,
                   "a close before recovery completion releases resources without recursion")
        }
        do {
            let host = setup()
            let window = host.popover.contentViewController!.view.window!
            window.setFrame(CGRect(x: 600, y: 400, width: 332, height: 650), display: false)
            expect(host.popoverLastFrame == window.frame, "later movement refreshes the recovery frame")
            host.popoverCloseIsAppRequested = true; close(host)
            expect(NotificationCenter.default.observers.isEmpty, "normal close leaves no geometry observer")
            expect(host.presentationLogFlushes == 1, "close flushes presentation diagnostics without waiting for the timer")
        }
        do {
            let host = setup(present: false)
            host.popoverIsClosing = true
            host.showPopover(animate: false, activate: false)
            expect(host.popover.isShown && !host.popoverIsClosing
                   && host.popover.attempts == 1,
                   "a close that never finished does not swallow the next open")
        }
        do {
            let (host, source) = trackingSetup()
            var completions = 0
            var completedBeforeReopen = false
            PanelInteractionState.shared.viewKeepsPopoverOpen = true
            PanelInteractionState.shared.isPresentingPopoverModal = true
            host.closePopoverNow(animated: false, reason: .action, completion: {
                completions += 1
                completedBeforeReopen = !host.popover.isShown && host.popover.attempts == 1
            })
            host.showMetricPanel(for: MenuBarMetric(detailKind: "cpu"),
                                     anchoredTo: host.statusController.button!,
                                     anchorRect: host.statusController.button!.bounds)
            expect(completions == 1 && completedBeforeReopen && host.popoverCloseCompletions.isEmpty,
                   "a missing close callback completes the old action once before the next presentation")
            expect(host.popover.isShown && !host.popoverIsClosing && !host.popoverCloseIsAppRequested
                   && host.popoverCloseReason == nil && host.popover.attempts == 2,
                   "missing-close recovery opens once and clears the old close state")
            expect(MenuPanelFocus.shared.activeMetric == "cpu" && SystemMonitor.shared.needs == .network
                   && ProcessUsageService.shared.releases == 0 && host.panelActivationSource === source
                   && host.activationTrackingStarts == 1,
                   "missing-close recovery keeps the requested metric, sampling and activation source")
            expect(!PanelInteractionState.shared.preventsPopoverDismissal,
                   "missing-close recovery clears interaction holds from the closed panel")
            let anchor = host.popoverAnchor?.midX
            let observerCount = NotificationCenter.default.observers.count
            let flushes = host.presentationLogFlushes
            PanelInteractionState.shared.viewKeepsPopoverOpen = true
            host.popoverDidClose(Notification(name: Notification.Name("lateDidClose")))
            expect(host.monitors && host.popoverAnchor?.midX == anchor
                   && NotificationCenter.default.observers.count == observerCount
                   && host.presentationLogFlushes == flushes && host.activationTracking
                   && PanelInteractionState.shared.viewKeepsPopoverOpen
                   && MenuPanelFocus.shared.activeMetric == "cpu" && ProcessUsageService.shared.releases == 0,
                   "a late didClose leaves the reopened panel, diagnostics and interaction state intact")
            notifyCloses(host)
            host.closePopoverNow(animated: true, reason: .statusItem, completion: nil)
            host.popoverDidClose(Notification(name: Notification.Name("lateDidCloseDuringFade")))
            expect(host.popoverIsClosing && host.monitors && ProcessUsageService.shared.releases == 0,
                   "an old didClose cannot finish a new close while its panel is still fading")
            NSAnimationContext.finish()
            host.popoverDidClose(Notification(name: Notification.Name("duplicateDidClose")))
            DispatchQueue.main.drain()
            expect(completions == 1 && ProcessUsageService.shared.releases == 1
                   && !host.monitors && !host.activationTracking && source.activations == 1,
                   "the next real close releases resources and returns activation without replaying the old action")
        }
        do {
            let (host, source) = trackingSetup()
            var completions = 0
            host.closePopoverNow(animated: false, reason: .action, completion: {
                completions += 1
                host.showPopover(animate: false)
            })
            host.showPopover(animate: false)
            expect(host.popover.isShown && host.popover.attempts == 2 && completions == 1
                   && !host.popoverIsReopening && host.monitors && host.activationTracking
                   && host.panelActivationSource === source && host.activationTrackingStarts == 1,
                   "a close action can reopen reentrantly without losing the new panel or its activation source")
            notifyCloses(host)
            host.closePopoverNow(animated: false, reason: .escape, completion: nil)
            DispatchQueue.main.drain()
            expect(source.activations == 1 && completions == 1,
                   "a reentrant reopen still permits a later normal dismissal")
        }
        for reentrant in [false, true] {
            let (host, source) = trackingSetup()
            var completions = 0
            host.closePopoverNow(animated: false, reason: .escape, completion: {
                completions += 1
                if reentrant { host.showPopover(animate: false) }
            })
            host.popover.fails = true
            host.showPopover(animate: false)
            host.popoverDidClose(Notification(name: Notification.Name("lateDidCloseAfterFailure")))
            DispatchQueue.main.drain()
            expect(!host.popover.isShown && !host.monitors && !host.statusController.held
                   && host.popoverDriftObservers.isEmpty && !host.activationTracking
                   && !PanelInteractionState.shared.preventsPopoverDismissal
                   && MenuPanelFocus.shared.activeMetric == nil && ProcessUsageService.shared.releases == 1,
                   "failed missing-close recovery releases the old panel once with a late callback and reentry \(reentrant)")
            expect(completions == 1 && host.presentationLogFlushes == 1 && source.activations == 1,
                   "failed missing-close recovery completes its action, report and activation handback once")
        }
        for switchingAnchor in [false, true] {
            let (host, source) = trackingSetup()
            let window = host.popover.contentViewController!.view.window!
            host.popoverIsSwitchingAnchor = switchingAnchor
            host.closePopoverNow(animated: !switchingAnchor, reason: .statusItem, completion: nil)
            host.showPopover(animate: false, activate: !switchingAnchor)
            NSAnimationContext.finish()
            expect(host.popover.isShown && host.popover.attempts == 2 && host.monitors
                   && !host.popoverIsClosing && !host.popoverIsFadingOut
                   && window.alphaValue == 1 && !window.ignoresMouseEvents
                   && MenuPanelFocus.shared.activeMetric == "network"
                   && host.panelActivationSource === source && ProcessUsageService.shared.releases == 0,
                   "missing-close recovery preserves an interrupted fade or anchor switch \(switchingAnchor)")
        }
        for fading in [false, true] {
            let (host, source) = trackingSetup()
            MenuPanelFocus.shared.focus("cpu")
            host.metricAnchorSwitchSerial = 1
            if fading { host.closePopoverNow(animated: true, reason: .escape, completion: nil) }
            host.popover.showNotifies = { [unowned host] in
                host.popoverWillClose(Notification(name: Notification.Name("oldAnchorWillClose")))
            }
            host.reanchorMetricPopover(to: "cpu", anchoredTo: host.statusController.button!, anchorRect: host.statusController.button!.bounds)
            host.activeMetricReading = MenuBarMetric(detailKind: "cpu")
            host.popover.showNotifies = nil
            host.popoverDidClose(Notification(name: Notification.Name("oldAnchorDidClose")))
            expect(host.popover.isShown && host.monitors && host.popoverIsClosing == fading
                   && host.popoverCloseIsAppRequested == fading
                   && host.panelActivationSource === source && MenuPanelFocus.shared.activeMetric == "cpu",
                   "direct reanchoring clears an old close without canceling an active fade \(fading)")
            DispatchQueue.main.drainDelayed()
            notifyCloses(host)
            if !fading {
                host.showMetricPanel(for: MenuBarMetric(detailKind: "cpu"),
                                     anchoredTo: host.statusController.button!,
                                     anchorRect: host.statusController.button!.bounds)
            }
            NSAnimationContext.finish()
            expect(!host.popover.isShown && !host.monitors && !host.popoverIsClosing,
                   "a reanchored metric still closes on its second click or pending fade \(fading)")
        }
        for reopening in [false, true] {
            let host = setup(present: reopening)
            if reopening { host.closePopoverNow(animated: false, reason: .escape, completion: nil) }
            host.popover.fails = true
            host.popover.showNotifies = { [unowned host] in
                host.popoverWillClose(Notification(name: Notification.Name("failedShowWillClose")))
            }
            host.showPopover(animate: false)
            host.popoverDidClose(Notification(name: Notification.Name("failedShowDidClose")))
            expect(!host.popover.isShown && !host.popoverIsClosing && !host.monitors
                   && !host.activationTracking && ProcessUsageService.shared.releases == 1
                   && MenuPanelFocus.shared.activeMetric == nil,
                   "a failed show that begins another close is finalized once with reopening \(reopening)")
        }
        do {
            let host = setup()
            host.popoverWillClose(Notification(name: Notification.Name("willClose")))
            expect(host.popoverIsClosing && !host.popoverCloseIsAppRequested,
                   "popoverWillClose marks closing in progress without marking app requested")
            host.popover.isShown = false
            host.popoverDidClose(Notification(name: Notification.Name("didClose")))
            expect(host.popover.isShown && !host.popoverIsClosing && !host.popoverCloseIsAppRequested,
                   "system willClose followed by didClose allows panel recovery and clears closing flags")
        }
        do {
            let host = setup()
            host.popoverCloseIsAppRequested = true
            host.popoverWillClose(Notification(name: Notification.Name("willClose")))
            expect(host.popoverIsClosing && host.popoverCloseIsAppRequested,
                   "app-requested close preserves app-requested flag through willClose")
            host.popover.isShown = false
            host.popoverDidClose(Notification(name: Notification.Name("didClose")))
            expect(!host.popover.isShown && !host.popoverIsClosing && !host.popoverCloseIsAppRequested,
                   "app-requested willClose followed by didClose stays closed without recovery")
        }
        do {
            let host = setup()
            let sideSettings = NSWindow(CGRect(x: 50, y: 100, width: 400, height: 400))
            sideSettings.windowNumber = 88
            host.settingsWindow = sideSettings
            let sideEvent = event(window: 88)!
            expect(!host.shouldDismissPopover(forLocalEvent: sideEvent),
                   "side-by-side Settings window does not dismiss the live preview panel")

            let overlappingSettings = NSWindow(CGRect(x: 500, y: 500, width: 400, height: 400))
            overlappingSettings.windowNumber = 89
            host.settingsWindow = overlappingSettings
            let overlapEvent = event(window: 89)!
            expect(host.shouldDismissPopover(forLocalEvent: overlapEvent),
                   "overlapping Settings window dismisses the panel")

            PanelInteractionState.shared.viewKeepsPopoverOpen = true
            expect(!host.shouldDismissPopover(forLocalEvent: overlapEvent),
                   "dismissal protection keeps panel open even when Settings window overlaps")
            PanelInteractionState.shared.viewKeepsPopoverOpen = false

            PanelInteractionState.shared.isPresentingPopoverModal = true
            expect(!host.shouldDismissPopover(forLocalEvent: overlapEvent),
                   "modal presentation keeps panel open even when Settings window overlaps")
            PanelInteractionState.shared.isPresentingPopoverModal = false

            let popoverEvent = event(window: 71)!
            expect(!host.shouldDismissPopover(forLocalEvent: popoverEvent),
                   "interaction with the panel itself does not dismiss the popover")

            let unrelatedEvent = event(window: 99)!
            expect(!host.shouldDismissPopover(forLocalEvent: unrelatedEvent),
                   "interaction with unrelated window does not dismiss the popover")
        }
        for reason in [PanelCloseReason.escape, .statusItem, .outsideClick, .action] {
            let (host, source) = trackingSetup()
            requestClose(host, reason)
            DispatchQueue.main.drain()
            expect(!host.popover.isShown && !host.activationTracking
                       && source.activations == (reason.dismissesWithoutTakeover ? 1 : 0),
                   "a \(reason) close ends activation tracking and respects its handback policy")
        }
        do {
            let (host, source) = trackingSetup()
            host.closePopoverNow(animated: true, reason: .escape, completion: nil)
            host.closePopoverNow(animated: true, reason: .action, completion: nil)
            host.closePopoverNow(animated: true, reason: .statusItem, completion: nil)
            close(host)
            DispatchQueue.main.drain()
            expect(source.activations == 0 && !host.activationTracking,
                   "an action joining a dismissal keeps activation where it goes")
        }
        do {
            let host = setup()
            notifyCloses(host)
            let window = host.popover.contentViewController!.view.window!
            host.closePopoverNow(animated: true, reason: .statusItem, completion: nil)
            expect(host.popover.isShown && host.popoverIsClosing && window.alphaValue == 0 && window.ignoresMouseEvents,
                   "an animated close fades the panel out and stops it taking clicks")
            NSAnimationContext.finish()
            expect(!host.popover.isShown && !host.popoverIsClosing && SystemMonitor.shared.needs == .none,
                   "the panel closes and releases sampling as soon as its fade ends")
            expect(window.alphaValue == 1 && !window.ignoresMouseEvents,
                   "the closed panel's window is ready to be shown again")
            host.showPopover(animate: false, activate: false)
            expect(host.popover.isShown && host.popover.attempts == 2,
                   "a click right after the panel closed opens it again")
        }
        do {
            let host = setup()
            notifyCloses(host)
            let window = host.popover.contentViewController!.view.window!
            host.closePopoverNow(animated: true, reason: .statusItem, completion: nil)
            host.showPopover(animate: false, activate: false)
            expect(host.popover.isShown && host.popover.attempts == 2 && !host.popoverIsClosing,
                   "a click while the panel fades out opens it again")
            expect(ProcessUsageService.shared.releases == 0 && window.alphaValue == 1 && !window.ignoresMouseEvents,
                   "an interrupted close restores its window without releasing the presentation's resources")
            NSAnimationContext.finish()
            expect(host.popover.isShown && host.popover.attempts == 2 && ProcessUsageService.shared.releases == 0,
                   "the interrupted fade never closes the reopened panel")
        }
        do {
            let host = setup()
            notifyCloses(host)
            let window = host.popover.contentViewController!.view.window!
            host.closePopoverNow(animated: true, reason: .statusItem, completion: nil)
            host.showPopover()
            NSAnimationContext.finish()
            expect(host.popover.attempts == 1 && host.popover.isShown && !host.popoverIsClosing
                   && !host.popoverIsFadingOut && !window.ignoresMouseEvents && host.panelTransition.linked,
                   "a second click reverses the flight and defuses the stale close callback")
        }
        for interruptFade in [false, true] {
            let host = setup(present: interruptFade)
            notifyCloses(host)
            if interruptFade {
                host.closePopoverNow(animated: true, reason: .statusItem, completion: nil)
            }
            host.showMetricPanel(for: MenuBarMetric(detailKind: "cpu"),
                                     anchoredTo: host.statusController.button!,
                                     anchorRect: host.statusController.button!.bounds)
            expect(MenuPanelFocus.shared.request == "cpu" && MenuPanelFocus.shared.activeMetric == "cpu",
                   "opening a metric keeps its view request and toggle identity with interrupted fade \(interruptFade)")
            host.showMetricPanel(for: MenuBarMetric(detailKind: "cpu"),
                                     anchoredTo: host.statusController.button!,
                                     anchorRect: host.statusController.button!.bounds)
            expect(!host.panelTransition.linked && host.popoverIsFadingOut,
                   "a second metric click collapses only the panel")
            NSAnimationContext.finish()
            expect(!host.popover.isShown && host.scheduledReanchors == 0,
                   "the next click on the same metric closes it with interrupted fade \(interruptFade)")
            NSAnimationContext.finish()
            expect(!host.popover.isShown && MenuPanelFocus.shared.activeMetric == nil,
                   "the metric stays closed when the old fade finishes")
        }
        do {
            let host = setup(present: false)
            let reading = MenuBarMetric(detailKind: "cpu")
            host.showMetricPanel(for: reading, anchoredTo: host.statusController.button!,
                                 anchorRect: host.statusController.button!.bounds)
            expect(host.popover.isShown && MenuPanelFocus.shared.activeMetric == "cpu" && host.popover.attempts == 1,
                   "clicking a reading opens its detail")
            MenuPanelFocus.shared.clearMetricFocus()
            host.showMetricPanel(for: reading, anchoredTo: host.statusController.button!,
                                 anchorRect: host.statusController.button!.bounds)
            expect(host.popover.isShown && MenuPanelFocus.shared.activeMetric == "cpu"
                   && host.scheduledReanchors == 1,
                   "going back and clicking the same reading reopens its detail instead of closing the panel")
        }
        for usedBack in [true, false] {
            let host = setup(present: false)
            let button = host.statusController.button!
            host.showMetricPanel(for: MenuBarMetric(detailKind: "cpu"), anchoredTo: button,
                                 anchorRect: button.bounds)
            if usedBack {
                MenuPanelFocus.shared.clearMetricFocus()
                host.panelTransition.switchAnchor(main: true) // AppDelegate's focus observer
            } else {
                host.toggleMainPopover()
                expect(host.popover.isShown && !host.popoverIsClosing && host.panelTransition.linked
                       && MenuPanelFocus.shared.activeMetric == nil,
                       "clicking the icon from an active detail switches to the main header")
            }
            host.toggleMainPopover()
            expect(host.popoverIsFadingOut && host.panelTransition.linked,
                   "the first main icon click starts the linked close after Back: \(usedBack)")
            NSAnimationContext.finish()
            expect(!host.popover.isShown && !host.panelTransition.linked,
                   "the animated close restores the icon without another click after Back: \(usedBack)")
        }
        for interruptFade in [false, true] {
            let (host, source) = trackingSetup()
            notifyCloses(host)
            var completions = 0
            host.closePopoverNow(animated: true, reason: .statusItem, completion: { completions += 1 })
            if interruptFade {
                host.showPopover(animate: false)
                expect(host.panelActivationSource === source && host.activationTrackingStarts == 1,
                       "reopening during the fade preserves the existing activation source and observers")
                DispatchQueue.main.drain()
                expect(source.activations == 0, "an interrupted close does not hand activation away from the reopened panel")
                host.closePopoverNow(animated: false, reason: .statusItem, completion: nil)
            }
            NSAnimationContext.finish()
            DispatchQueue.main.drain()
            expect(completions == 1 && source.activations == 1 && !host.activationTracking,
                   "the final dismissal completes once and returns activation with interrupted fade \(interruptFade)")
        }
        do {
            let (host, source) = trackingSetup()
            notifyCloses(host)
            host.closePopoverNow(animated: true, reason: .statusItem, completion: nil)
            let nextSource = NSRunningApplication(pid: 888)
            NSWorkspace.shared.frontmostApplication = nextSource
            host.updatePanelActivationSource(.appActivated(nextSource))
            host.showPopover(animate: false)
            expect(host.panelActivationSource === nextSource, "reopening keeps an app change observed during the fade")
            host.closePopoverNow(animated: false, reason: .escape, completion: nil)
            DispatchQueue.main.drain()
            expect(source.activations == 0 && nextSource.activations == 1,
                   "the final close returns to the newly observed app, not the original one")
        }
        do {
            let (host, source) = trackingSetup()
            notifyCloses(host)
            host.closePopoverNow(animated: true, reason: .statusItem, completion: nil)
            host.updatePanelActivationSource(.activeSpaceChanged)
            host.showPopover(animate: false)
            expect(host.panelActivationSource == nil, "reopening does not restore a source cleared by a Space change")
            host.closePopoverNow(animated: false, reason: .escape, completion: nil)
            DispatchQueue.main.drain()
            expect(source.activations == 0, "the final close leaves activation alone after a Space change")
        }
        do {
            let host = setup()
            notifyCloses(host)
            let source = NSRunningApplication(pid: 777)
            NSWorkspace.shared.frontmostApplication = source
            host.closePopoverNow(animated: true, reason: .statusItem, completion: nil)
            host.showPopover(animate: false)
            expect(host.activationTrackingStarts == 1 && host.panelActivationSource === source,
                   "a reopen that activates a previously inactive panel starts activation tracking")
        }
        do {
            let (host, source) = trackingSetup()
            notifyCloses(host)
            host.closePopoverNow(animated: true, reason: .statusItem, completion: nil)
            host.popover.fails = true
            host.showPopover(animate: false)
            NSAnimationContext.finish()
            DispatchQueue.main.drain()
            expect(!host.popover.isShown && !host.popoverIsReopening && !host.activationTracking
                       && !host.monitors && !host.statusController.held
                       && MenuPanelFocus.shared.activeMetric == nil && ProcessUsageService.shared.releases == 1,
                   "a failed fade reopen releases resources, metric focus, monitors and activation observers")
            expect(source.activations == 1, "a failed fade reopen finishes the original dismissal's handback")
        }
        for blocked in ["terminated", "own window", "other app", "other desktop"] {
            let (host, source) = trackingSetup()
            notifyCloses(host)
            host.closePopoverNow(animated: true, reason: .statusItem, completion: nil)
            host.showPopover(animate: false)
            host.closePopoverNow(animated: false, reason: .escape, completion: nil)
            switch blocked {
            case "terminated": source.isTerminated = true
            case "own window": NSApp.keyWindow = NSWindow(.zero)
            case "other app": NSWorkspace.shared.frontmostApplication = NSRunningApplication(pid: 888)
            default: host.switchesDesktop = true
            }
            DispatchQueue.main.drain()
            expect(source.activations == 0, "an interrupted reopen still respects the \(blocked) handback guard")
        }
        do {
            let (host, source) = trackingSetup()
            NSApp.currentEvent = event(age: 1)
            close(host)
            DispatchQueue.main.drain()
            expect(!host.popover.isShown && source.activations == 0,
                   "a close Vorssaint did not ask for does not hand activation back")
        }
        do {
            let host = setup()
            expect(host.activationTrackingStarts == 0, "a panel shown without activating remembers no app")
            requestClose(host, .escape)
            host.showPopover(animate: false)
            expect(host.activationTrackingStarts == 1 && host.activationTracking,
                   "a click that activates the panel starts following the app in front")
            requestClose(host, .escape)
            expect(!host.activationTracking, "closing the panel stops following activation")
        }
        do {
            let (host, source) = trackingSetup()
            close(host)
            expect(host.popover.isShown && source.activations == 0 && host.activationTracking,
                   "a panel reopened in place after a foreign close keeps activation and its tracking")
            DispatchQueue.main.drain()
            requestClose(host, .escape); DispatchQueue.main.drain()
            expect(source.activations == 1 && !host.activationTracking,
                   "the close after a recovery still hands activation back")
        }
        do {
            let (host, _) = trackingSetup()
            host.popover.fails = true
            close(host); DispatchQueue.main.drain()
            expect(!host.popover.isShown && !host.activationTracking,
                   "a recovery that fails to reopen stops following activation")
        }
        do {
            let (host, source) = trackingSetup()
            host.popoverIsSwitchingAnchor = true; requestClose(host, .statusItem)
            DispatchQueue.main.drain()
            expect(source.activations == 0 && host.activationTracking,
                   "moving the panel between metric anchors keeps activation and its tracking")
        }
        do {
            let host = setup(present: false)
            let source = NSRunningApplication(pid: 777)
            NSWorkspace.shared.frontmostApplication = source
            host.onFullScreenSpace = true
            host.showPopover(animate: false)
            expect(host.popover.isShown && NSWorkspace.shared.frontmostApplication === source,
                   "opening the panel on a full-screen Space leaves the app in front, so macOS does not switch Spaces")
            expect(host.activationTrackingStarts == 1 && host.panelActivationSource === source,
                   "the panel still follows the app in front when it opens on a full-screen Space")
        }
        do {
            let host = setup(present: false)
            NSWorkspace.shared.frontmostApplication = NSRunningApplication(pid: 777)
            host.showPopover(animate: false)
            expect(NSWorkspace.shared.frontmostApplication === NSRunningApplication.current,
                   "on a desktop Space the panel still activates Vorssaint")
        }
        runPresentationDiagnostics(expect)
    }

    static func runPresentationDiagnostics(_ expect: (Bool, String) -> Void) {
        func setup() -> Host {
            DispatchQueue.main = Queue(); NotificationCenter.default = Center(); NSAnimationContext.completions = []
            NSScreen.screens = [NSScreen()]; NSApp = Application(); NSWorkspace.shared = NSWorkspace()
            MenuPanelFocus.shared = MenuPanelFocus(); SystemMonitor.shared = SystemMonitor()
            ProcessUsageService.shared = ProcessUsageService(); PanelInteractionState.shared = PanelInteractionState()
            let host = Host()
            host.showPopover(animate: false, activate: false)
            return host
        }
        do {
            let host = setup()
            let window = host.popover.contentViewController!.view.window!
            NotificationCenter.default.post(name: NSWindow.didUpdateNotification, window: window)
            let firstUpdate = host.panelPresentation?.firstUpdate
            NotificationCenter.default.post(name: NSWindow.didUpdateNotification, window: window)
            expect(firstUpdate != nil && host.panelPresentation?.firstUpdate == firstUpdate,
                   "presentation diagnostics retain the first observed update")
            window.frame.size.height = 620
            NotificationCenter.default.post(name: NSWindow.didResizeNotification, window: window)
            NotificationCenter.default.post(name: NSWindow.didMoveNotification, window: window)
            NotificationCenter.default.post(name: NSWindow.didResizeNotification, window: NSWindow(.zero))
            expect(host.panelPresentation?.openingHeight == 500 && host.panelPresentation?.finalHeight == 620
                       && host.panelPresentation?.resizes == 1,
                   "presentation diagnostics count only resizes from the watched window")
            let timer = DispatchQueue.main.delayedJobs.removeFirst()
            timer(); timer()
            expect(host.presentationLogFlushes == 1
                       && host.presentationLogs[0].contains("postShowHeight=500->620 postShowResizes=1"),
                   "the presentation timer reports the observed geometry once")
            expect(host.panelPresentation == nil && host.panelPresentationObservers.isEmpty,
                   "logging a presentation removes its observation state")
        }
        do {
            let host = setup()
            let window = host.popover.contentViewController!.view.window!
            let oldTimer = DispatchQueue.main.delayedJobs[0]
            let oldCallbacks = NotificationCenter.default.observers.filter { observation in
                host.panelPresentationObservers.contains { $0 === observation.token }
            }.map { $0.body }
            host.beginPanelPresentationWatch(window: window, startedAt: ProcessInfo.processInfo.systemUptime,
                                             showDuration: 0.0123)
            let serial = host.panelPresentation?.serial
            expect(host.presentationLogFlushes == 1 && host.panelPresentationObservers.count == 2,
                   "replacing a presentation flushes its pending report and replaces its observers")
            oldTimer()
            oldCallbacks.forEach { $0(Notification(name: NSWindow.didResizeNotification, object: window)) }
            expect(host.presentationLogFlushes == 1 && host.panelPresentation?.serial == serial
                       && host.panelPresentation?.resizes == 0 && host.panelPresentation?.firstUpdate == nil,
                   "old timers and callbacks cannot alter a replacement watching the same window")
            window.frame.size.height = 700
            NotificationCenter.default.post(name: NSWindow.didResizeNotification, window: window)
            host.popoverCloseIsAppRequested = true
            host.popover.isShown = false
            host.popoverWillClose(Notification(name: Notification.Name("willClose")))
            host.popoverDidClose(Notification(name: Notification.Name("didClose")))
            DispatchQueue.main.drainDelayed()
            expect(host.presentationLogFlushes == 2
                       && host.presentationLogs[1].contains("show=12.3ms firstUpdate=none")
                       && host.presentationLogs[1].contains("postShowHeight=500->700 postShowResizes=1"),
                   "close flushes the current presentation once even without a window update")
            expect(NotificationCenter.default.observers.isEmpty && host.panelPresentation == nil,
                   "closing the panel removes geometry and presentation observers")
        }
    }
}
