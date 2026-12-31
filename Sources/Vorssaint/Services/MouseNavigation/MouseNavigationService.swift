// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import CoreGraphics
import UniformTypeIdentifiers

/// Turns the standard Back and Forward side buttons into the matching app
/// commands. File managers and browsers expose those commands as Command-[ and
/// Command-], or wherever the current keyboard puts them (see
/// `MouseNavigationKeys`); other apps keep working when they provide the same
/// menu command.
/// Apps that handle the side buttons themselves (some browsers, virtual
/// machines, remote screens) receive the untouched events instead, and an app
/// with neither command gets its click back. Nothing is installed
/// while the opt-in feature is off. Requires Accessibility for the modifying
/// event tap and menu action.
final class MouseNavigationService: ObservableObject {
    static let shared = MouseNavigationService()

    @Published private(set) var isRunning = false

    private let tapCreation: EventTap.Creation
    private let panelMonitor = MouseNavigationPanelMonitor()
    private var gestures = MouseNavigationSupport.Gestures()
    private var eventTap: EventTap? {
        didSet {
            if eventTap == nil {
                gestures = .init()
                panelMonitor.watch(nil)
            }
        }
    }
    /// Alive only while the tap is, like every other resource here.
    private var keyboardObserver: NSObjectProtocol?
    /// Registered web handlers that should keep their native side-button events.
    /// Resolved outside the tap callback so its hot path only reads memory.
    private var webURLHandlers: Set<String> = []
    private var webHandlerObservers: [NSObjectProtocol] = []
    private var webHandlerRefreshWork: DispatchWorkItem?
    private var webHandlerRefreshGeneration = 0

    private init(tapCreation: EventTap.Creation = .live) {
        self.tapCreation = tapCreation
        // A filter tap owned by a switched-away login session stalls input in
        // the session on screen. Hand it back on resign and rebuild it from
        // preferences when this session becomes active again.
        SessionActivity.shared.onChange { [weak self] _ in
            self?.syncWithPreferences()
        }
    }

    func syncWithPreferences() {
        let wanted = AppFeature.mouseNavigation.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.mouseNavigationEnabled)
        if SessionActivitySupport.tapShouldRun(
            featureWanted: wanted,
            accessibilityGranted: AXIsProcessTrusted(),
            sessionIsActive: SessionActivity.shared.isActive
        ) {
            start()
        } else {
            stop()
        }
    }

    func suspend() { stop() }

    private func start() {
        if let current = eventTap {
            // A live tap means the feature is installed. A tap the window
            // server refused has ended its lifetime but is not handed back
            // until its deferred teardown runs, and the session coming back is
            // exactly what makes the re-arm refused: a resync that arrives in
            // that gap has to install a fresh tap instead of finding this one
            // and reporting the feature as running.
            guard !current.isActive else {
                isRunning = true
                return
            }
            stop()
        }
        webURLHandlers = Self.registeredWebURLHandlers()
        let mask = CGEventMask(1 << CGEventType.otherMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.otherMouseUp.rawValue)
            | CGEventMask(1 << CGEventType.otherMouseDragged.rawValue)
        let tap = EventTap(
            location: .cghidEventTap,
            mask: mask,
            creation: tapCreation,
            onRearmRefused: { [weak self] in self?.tapWasRefused($0) },
            handler: { [weak self] type, event in
                guard let self else { return Unmanaged.passUnretained(event) }
                return self.handle(type: type, event: event)
            },
            rearm: {
                let wanted = AppFeature.mouseNavigation.isAvailable
                    && UserDefaults.standard.bool(forKey: DefaultsKey.mouseNavigationEnabled)
                return SessionActivitySupport.tapShouldRun(
                    featureWanted: wanted,
                    accessibilityGranted: AXIsProcessTrusted(),
                    sessionIsActive: SessionActivity.shared.isActive
                )
            }
        )
        eventTap = tap
        guard tap.install() else {
            eventTap = nil
            webURLHandlers.removeAll()
            isRunning = false
            return
        }
        observeWebHandlerChanges()
        // Which keys carry Back and Forward depends on the keyboard in use.
        // The Go menu answers on every click; without it the answer is asked
        // for now and again on every keyboard change.
        MouseNavigationKeys.refresh()
        keyboardObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { _ in MouseNavigationKeys.refresh() }
        isRunning = true
    }

    private func stop() {
        eventTap?.stop()
        eventTap = nil
        if let keyboardObserver {
            DistributedNotificationCenter.default().removeObserver(keyboardObserver)
        }
        keyboardObserver = nil
        webHandlerRefreshGeneration += 1
        webHandlerRefreshWork?.cancel()
        webHandlerRefreshWork = nil
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for observer in webHandlerObservers { workspaceCenter.removeObserver(observer) }
        webHandlerObservers.removeAll()
        MouseNavigationKeys.reset()
        webURLHandlers.removeAll()
        isRunning = false
    }

    /// The shared tap refused to re-arm and tore itself down: release it before
    /// asking again. A resync that arrived in the gap may already have replaced
    /// it, and that tap is left alone.
    private func tapWasRefused(_ tap: EventTap) {
        guard eventTap === tap else { return }
        stop()
        syncWithPreferences()
    }

    private func watchFrontApp() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !MouseNavigationSupport.passThroughBundleIDs.contains(app.bundleIdentifier ?? "") else {
            panelMonitor.watch(nil)
            return
        }
        let excluded = Set(MouseAppExceptions.shared.list(.navigation))
        let identities = MouseAppExceptionSupport.identities(bundleID: app.bundleIdentifier,
            executablePath: app.executableURL?.path, readsPath: !excluded.isEmpty)
        panelMonitor.watch(MouseAppExceptionSupport.isExcepted(identities, exceptions: excluded)
                           ? nil : app.processIdentifier)
    }

    private func observeWebHandlerChanges() {
        watchFrontApp()
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
        ]
        webHandlerObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                if notification.name == NSWorkspace.didActivateApplicationNotification {
                    self?.watchFrontApp()
                }
                let activatedPID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication)?.processIdentifier
                guard MouseNavigationSupport.shouldRefreshWebHandlers(
                    isApplicationActivation: notification.name
                        == NSWorkspace.didActivateApplicationNotification,
                    activatedPID: activatedPID,
                    ownPID: ProcessInfo.processInfo.processIdentifier
                ) else { return }
                self?.scheduleWebHandlerRefresh()
            }
        }
    }

    private func scheduleWebHandlerRefresh() {
        webHandlerRefreshGeneration += 1
        let generation = webHandlerRefreshGeneration
        webHandlerRefreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.eventTap?.isInstalled == true,
                  self.webHandlerRefreshGeneration == generation else { return }
            self.webHandlerRefreshWork = nil
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let handlers = MouseNavigationService.registeredWebURLHandlers()
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.eventTap?.isInstalled == true,
                          self.webHandlerRefreshGeneration == generation else { return }
                    self.webURLHandlers = handlers
                }
            }
        }
        webHandlerRefreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let buttonNumber = event.getIntegerValueField(.mouseEventButtonNumber)
        guard type == .otherMouseDown || type == .otherMouseUp || type == .otherMouseDragged,
              let direction = MouseNavigationSupport.direction(forButtonNumber: buttonNumber) else {
            return Unmanaged.passUnretained(event)
        }

        if type != .otherMouseDown {
            return gestures.consumes(buttonNumber, released: type == .otherMouseUp)
                ? nil : Unmanaged.passUnretained(event)
        }

        // Claims, exceptions and the receiver belong to Down. A later change
        // cannot release half of a swallowed gesture into a different app.
        guard !RadialMenuSupport.claimsMouseButton(buttonNumber),
              !MouseButtonShortcutSupport.claimsButton(buttonNumber),
              !MouseButtonShortcutService.isCaptureActive,
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !MouseNavigationSupport.passThroughBundleIDs.contains(app.bundleIdentifier ?? "") else {
            gestures.begin(buttonNumber, route: .native)
            return Unmanaged.passUnretained(event)
        }
        let native = MouseNavigationSupport.shouldPassThrough(bundleIdentifier: app.bundleIdentifier,
                                                              webURLHandlers: webURLHandlers)
        let panel = panelMonitor.panel
        if native && panel == nil {
            panelMonitor.retryIfNeeded(app.processIdentifier)
            gestures.begin(buttonNumber, route: .native)
            return Unmanaged.passUnretained(event)
        }
        let receiver = FocusFollowsMouseService.receivingWindow(at: event.location)
        let excluded = MouseAppExceptions.shared.excludesActionTarget(.navigation, at: event.location)
        let route = MouseNavigationSupport.Route.press(
            native: native, excluded: excluded,
            frontPID: app.processIdentifier, panel: panel, receiver: receiver,
            owner: receiver.flatMap(WindowServerSupport.ownerProcessID(ofWindowID:)))
        guard route != .native, let receiver, let down = event.copy(), let tap = eventTap, tap.isActive else {
            if !excluded { panelMonitor.retryIfNeeded(app.processIdentifier) }
            gestures.begin(buttonNumber, route: .native)
            return Unmanaged.passUnretained(event)
        }
        gestures.begin(buttonNumber, route: route)
        let press = SwallowedPress(down: down, appPID: app.processIdentifier, windowID: receiver, route: route)
        // Never turn a browser click into a replay. Only a panel identified
        // at Down can receive a shortcut, after a fresh read off the tap.
        panelMonitor.verify(press.appPID) { [weak self, weak tap] focus in
            guard let self, let tap, self.eventTap === tap, tap.isActive else { return }
            self.perform(direction, press: press, focus: focus)
        }
        return nil
    }

    private static func registeredWebURLHandlers() -> Set<String> {
        guard let url = URL(string: "https://example.invalid") else { return [] }
        let urlHandlers = Set(NSWorkspace.shared.urlsForApplications(toOpen: url).compactMap {
            Bundle(url: $0)?.bundleIdentifier
        })
        let documentHandlers = Set(NSWorkspace.shared.urlsForApplications(toOpen: UTType.html).compactMap {
            Bundle(url: $0)?.bundleIdentifier
        })
        return MouseNavigationSupport.nativeWebHandlers(
            urlHandlers: urlHandlers, documentHandlers: documentHandlers)
    }

    private let menuQueue = DispatchQueue(label: "com.vorssaint.mouse-navigation.menu", qos: .userInitiated)

    private enum MenuLookup {
        case found(AXUIElement, fallback: MouseNavigationKeys.Shortcut?)
        case missed(MouseNavigationMenuMiss)
    }

    /// A side-button Down this tap swallowed, the app in front when the
    /// button went down, the one the click is for, and the window the press
    /// landed on.
    private struct SwallowedPress {
        let down: CGEvent
        let appPID: pid_t
        let windowID: CGWindowID
        let route: MouseNavigationSupport.Route
        let started = ProcessInfo.processInfo.systemUptime
        var deadline: TimeInterval { started + MouseNavigationSupport.Route.menuLifetime }
        /// How long the app in front took to answer for its menus.
        var searched: TimeInterval = 0

        var isCurrent: Bool {
            route.isCurrent(age: ProcessInfo.processInfo.systemUptime - started, searched: searched)
                && NSWorkspace.shared.frontmostApplication?.processIdentifier == appPID
        }
    }

    /// What one look through the menus has found so far, for every shortcut
    /// the command may sit on, most likely first.
    private struct MenuSearch {
        let shortcuts: [MouseNavigationKeys.Shortcut]
        let deadline: TimeInterval
        var visited = 0
        var matches: [MouseNavigationSupport.MenuMatches<AXUIElement>]
        /// False once a question timed out or the cap cut the search short.
        var answeredInFull = true

        init(shortcuts: [MouseNavigationKeys.Shortcut], deadline: TimeInterval) {
            self.shortcuts = shortcuts
            self.deadline = deadline
            matches = Array(repeating: .init(), count: shortcuts.count)
        }

        /// An enabled item under the most likely shortcut cannot be beaten.
        var isSettled: Bool {
            matches.isEmpty || matches[0].enabled != nil || ProcessInfo.processInfo.systemUptime >= deadline
        }
    }

    private func perform(_ direction: MouseNavigationDirection, press: SwallowedPress,
                         focus: MouseNavigationPanelMonitor.Focus?) {
        guard press.isCurrent, let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier == press.appPID,
              !MouseAppExceptions.shared.excludesActionTarget(.navigation, at: press.down.location) else { return }
        if case .panel = press.route {
            guard let pointer = CGEvent(source: nil)?.location,
                  let receiver = FocusFollowsMouseService.receivingWindow(at: pointer),
                  receiver == press.windowID,
                  press.route.stillTargets(focus?.panel, frontPID: app.processIdentifier, receiver: receiver,
                                           owner: WindowServerSupport.ownerProcessID(ofWindowID: receiver)),
                  !MouseAppExceptions.shared.excludesActionTarget(.navigation, at: pointer)
            else { return }
            postCommand(MouseNavigationKeys.shortcut(for: direction), for: press)
            return
        }
        // A dialog that appeared after a menu press must not inherit it.
        guard focus?.panel == nil else { return }
        let shortcuts = MouseNavigationKeys.candidates(for: direction)
        // Keep slow menu reads off the tap's run loop. Queue time still counts
        // against the original press, even when another lookup is in progress.
        menuQueue.async { [weak self, weak eventTap] in
            let start = ProcessInfo.processInfo.systemUptime
            guard press.route.isCurrent(age: start - press.started, searched: 0) else { return }
            let result = Self.lookupMenuItem(shortcuts: shortcuts, pid: press.appPID, deadline: press.deadline)
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            DispatchQueue.main.async { [weak self, weak eventTap] in
                guard let self, let eventTap, self.eventTap === eventTap, eventTap.isActive else { return }
                var checked = press
                checked.searched = elapsed
                guard checked.isCurrent else { return }
                self.finishMenuLookup(result, press: checked, focus: focus)
            }
        }
    }

    private func finishMenuLookup(_ result: MenuLookup, press: SwallowedPress,
                                  focus: MouseNavigationPanelMonitor.Focus?) {
        switch result {
        case let .found(item, fallback):
            guard let focus else { return }
            verifyMenuTarget(press, focus: focus) { [weak self] in
                guard let self, Self.prepare(item, deadline: press.deadline) else { return }
                let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
                // A timeout can mean the command already ran. Never send it twice.
                guard result != .success, result != .cannotComplete, let fallback, press.isCurrent else { return }
                self.verifyMenuTarget(press, focus: focus) { [weak self] in
                    guard let pointer = CGEvent(source: nil)?.location,
                          FocusFollowsMouseService.receivingWindow(at: pointer) == press.windowID,
                          !MouseAppExceptions.shared.excludesActionTarget(.navigation, at: pointer) else { return }
                    self?.postCommand(fallback, for: press)
                }
            }
        case .missed(let miss):
            // An app without either command may handle the raw button. Never
            // replay it onto another window, even one owned by the same app.
            guard miss == .absent else { return }
            verifyMenuTarget(press, focus: focus) { [weak self] in
                guard let pointer = CGEvent(source: nil)?.location,
                      MouseNavigationSupport.returnsClick(
                          miss: miss,
                          appStillInFront: press.isCurrent,
                          pressedOverApp: WindowServerSupport.ownerProcessID(ofWindowID: press.windowID) == press.appPID,
                          pointerOverApp: FocusFollowsMouseService.receivingWindow(at: pointer) == press.windowID),
                      !MouseAppExceptions.shared.excludesActionTarget(.navigation, at: pointer)
                else { return }
                self?.handBack(press, at: pointer)
            }
        }
    }

    /// Back or Forward for a trigger that carries no click of its own, such as
    /// a trackpad gesture. The app in front gets its menu command; one with
    /// neither command gets the side button a mouse would send, which is how
    /// browsers that keep both out of their menus navigate. Works whether or
    /// not the side buttons feature is on. Main thread.
    func navigate(_ direction: MouseNavigationDirection) {
        // Asked every time: the answer lands on the next turn of the run
        // loop, ahead of the search below, so no keyboard change is missed.
        MouseNavigationKeys.refresh()
        DispatchQueue.main.async { [weak self] in
            guard let self, let app = NSWorkspace.shared.frontmostApplication else { return }
            let pid = app.processIdentifier
            // Our Settings window navigates on the raw side buttons.
            guard pid != ProcessInfo.processInfo.processIdentifier else {
                self.sendSideButton(for: direction, miss: .absent, to: pid)
                return
            }
            self.panelMonitor.verify(pid) { [weak self] focus in
                guard let self, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                // An open or save dialog takes the shortcut, as it does from a click.
                guard focus?.panel == nil else {
                    self.postCommand(MouseNavigationKeys.shortcut(for: direction), to: pid)
                    return
                }
                self.navigateMenus(direction, pid: pid)
            }
        }
    }

    /// The menu search a click gets, with the same limits on its age.
    private func navigateMenus(_ direction: MouseNavigationDirection, pid: pid_t) {
        let shortcuts = MouseNavigationKeys.candidates(for: direction)
        let started = ProcessInfo.processInfo.systemUptime
        let route = MouseNavigationSupport.Route.menu
        let deadline = started + MouseNavigationSupport.Route.menuLifetime
        menuQueue.async { [weak self] in
            let start = ProcessInfo.processInfo.systemUptime
            guard route.isCurrent(age: start - started, searched: 0) else { return }
            let result = Self.lookupMenuItem(shortcuts: shortcuts, pid: pid, deadline: deadline)
            let now = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      route.isCurrent(age: ProcessInfo.processInfo.systemUptime - started, searched: now - start),
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                switch result {
                case let .found(item, fallback):
                    guard Self.prepare(item, deadline: deadline) else { return }
                    let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
                    // A timeout can mean the command already ran. Never send it twice.
                    guard result != .success, result != .cannotComplete, let fallback else { return }
                    self.postCommand(fallback, to: pid)
                case .missed(let miss):
                    self.sendSideButton(for: direction, miss: miss, to: pid)
                }
            }
        }
    }

    /// Posted past this service's own tap, like a click handed back.
    private func sendSideButton(for direction: MouseNavigationDirection, miss: MouseNavigationMenuMiss,
                                to pid: pid_t) {
        let button = MouseNavigationSupport.buttonNumber(for: direction)
        guard let pointer = CGEvent(source: nil)?.location,
              MouseNavigationSupport.sendsSideButton(
                  miss: miss,
                  pointerOverApp: FocusFollowsMouseService.receivingWindow(at: pointer)
                      .flatMap(WindowServerSupport.ownerProcessID(ofWindowID:)) == pid,
                  buttonClaimed: RadialMenuSupport.claimsMouseButton(button)
                      || MouseButtonShortcutSupport.claimsButton(button)),
              let down = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown,
                                 mouseCursorPosition: pointer, mouseButton: .center),
              let up = CGEvent(mouseEventSource: nil, mouseType: .otherMouseUp,
                               mouseCursorPosition: pointer, mouseButton: .center) else { return }
        down.setIntegerValueField(.mouseEventButtonNumber, value: button)
        up.setIntegerValueField(.mouseEventButtonNumber, value: button)
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
    }

    /// The app can still be in front with a different document or sheet focused.
    private func verifyMenuTarget(_ press: SwallowedPress, focus: MouseNavigationPanelMonitor.Focus?,
                                  then action: @escaping () -> Void) {
        panelMonitor.verify(press.appPID, asksAgain: false) { [weak self, weak eventTap] current in
            guard let self, let eventTap, eventTap === self.eventTap, eventTap.isActive,
                  WindowServerSupport.ownerProcessID(ofWindowID: press.windowID) == press.appPID,
                  !MouseAppExceptions.shared.excludesActionTarget(.navigation, at: press.down.location),
                  press.isCurrent else { return }
            // Only a raw click can reach this check without an initial focus.
            // Preserve it for apps that expose no focused window on either read.
            if let focus {
                guard focus.stillTargetsMenu(current, receiver: press.windowID) else { return }
            } else if current != nil { return }
            action()
        }
    }

    private static func lookupMenuItem(shortcuts: [MouseNavigationKeys.Shortcut],
                                       pid: pid_t, deadline: TimeInterval) -> MenuLookup {
        let application = AXUIElementCreateApplication(pid)
        var search = MenuSearch(shortcuts: shortcuts, deadline: deadline)
        if let menuBar: AXUIElement = attribute(kAXMenuBarAttribute, from: application, search: &search) {
            findMenuItems(in: menuBar, depth: 0, search: &search)
        }
        guard ProcessInfo.processInfo.systemUptime < deadline else { return .missed(.unanswered) }
        guard let target = MouseNavigationSupport.itemToPress(enabled: search.matches.map(\.enabled),
                                                              disabled: search.matches.map(\.unconfirmed),
                                                              searchedInFull: search.answeredInFull) else {
            return .missed(MouseNavigationSupport.miss(
                sawDisabledItem: search.matches.contains { !$0.unconfirmed.isEmpty },
                answeredInFull: search.answeredInFull))
        }
        return .found(target.item, fallback: target.readEnabled ? shortcuts[target.shortcut] : nil)
    }

    private static func findMenuItems(in element: AXUIElement, depth: Int, search: inout MenuSearch) {
        // Depth 3 is a direct item of a top level menu (bar, bar item, menu,
        // item). Back and Forward always live there (Go, History); the same
        // key equivalents inside submenus belong to editing commands and are
        // deliberately out of reach. This also keeps the traversal short.
        guard depth <= 3, !search.isSettled else { return }
        guard search.visited < 600 else {
            search.answeredInFull = false
            return
        }
        search.visited += 1

        let command: String? = attribute(kAXMenuItemCmdCharAttribute, from: element, search: &search)
        let modifiers: NSNumber? = attribute(kAXMenuItemCmdModifiersAttribute, from: element, search: &search)
        let enabled: NSNumber? = attribute(kAXEnabledAttribute, from: element, search: &search)
        for (index, shortcut) in search.shortcuts.enumerated()
        where MouseNavigationSupport.matchesCommand(menuCharacter: command,
                                                    menuModifiers: modifiers?.uint32Value,
                                                    character: shortcut.character,
                                                    modifiers: shortcut.menuModifiers) {
            search.matches[index].record(element, enabled: enabled?.boolValue)
        }

        // Items at the depth cap cannot host a match below them; skipping
        // the children copy saves one AX round trip per menu item.
        guard depth < 3 else { return }
        let children: [AXUIElement] = attribute(kAXChildrenAttribute, from: element, search: &search) ?? []
        for child in children {
            if search.isSettled { break }
            findMenuItems(in: child, depth: depth + 1, search: &search)
        }
    }

    private static func prepare(_ element: AXUIElement, deadline: TimeInterval) -> Bool {
        let timeout = Float(min(0.35, deadline - ProcessInfo.processInfo.systemUptime))
        return timeout > 0 && AXUIElementSetMessagingTimeout(element, timeout) == .success
    }

    private static func attribute<T>(_ name: String, from element: AXUIElement, search: inout MenuSearch) -> T? {
        guard prepare(element, deadline: search.deadline) else {
            search.answeredInFull = false
            return nil
        }
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        // Only a value, or a plain statement that there is none, answers the
        // question. A timeout, or an element the app replaced mid-search,
        // leaves it open, and the search no longer speaks for every item.
        switch error {
        case .success, .noValue, .attributeUnsupported: break
        default: search.answeredInFull = false
        }
        guard error == .success else { return nil }
        return value as? T
    }

    /// Puts a swallowed side click back for an app with no Back or Forward to
    /// press, so it gets the button it would get with this feature off. It
    /// goes back whole, the release right behind the press, and the real
    /// release that follows is swallowed with the rest of the gesture. A hold
    /// arrives as a plain click: once this tap has swallowed a press, neither
    /// the session's nor the HID system's button state reports the button as
    /// down, so a press still held cannot be told from one already over.
    /// Posted past this tap, at the current time and where the pointer was
    /// just read, so the pointer never jumps back to where the press began.
    private func handBack(_ press: SwallowedPress, at pointer: CGPoint) {
        let down = press.down
        down.location = pointer
        down.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        guard let up = down.copy() else { return }
        up.type = .otherMouseUp
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
    }

    private func postCommand(_ shortcut: MouseNavigationKeys.Shortcut, for press: SwallowedPress) {
        guard press.isCurrent else { return }
        postCommand(shortcut, to: press.appPID)
    }

    private func postCommand(_ shortcut: MouseNavigationKeys.Shortcut, to pid: pid_t) {
        // The key that carries the command is the one this keyboard would use,
        // which is not the bracket key on keyboards that cannot type brackets
        // without Option.
        guard let stroke = MouseNavigationKeys.commandStroke(for: shortcut) else { return }
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source,
                                 virtualKey: stroke.keyCode,
                                 keyDown: true),
              let up = CGEvent(keyboardEventSource: source,
                               virtualKey: stroke.keyCode,
                               keyDown: false) else { return }
        // No keyboardSetUnicodeString: a forced character string on a
        // shortcut event breaks menu key equivalent dispatch in the target
        // app, so the command would arrive and still do nothing. The virtual
        // key plus the modifier flags are all a shortcut needs.
        let flags: CGEventFlags = stroke.needsShift ? [.maskCommand, .maskShift] : .maskCommand
        down.flags = flags
        up.flags = flags
        down.postToPid(pid)
        up.postToPid(pid)
    }
}
