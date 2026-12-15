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
        guard route != .native, let down = event.copy(), let tap = eventTap, tap.isActive else {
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

    private enum MenuPressOutcome {
        case pressed
        case pressFailed(MouseNavigationKeys.Shortcut)
        case missed(MouseNavigationMenuMiss)
    }

    /// A side-button Down this tap swallowed, the app in front when the
    /// button went down, the one the click is for, and the window the press
    /// landed on.
    private struct SwallowedPress {
        let down: CGEvent
        let appPID: pid_t
        let windowID: CGWindowID?
        let route: MouseNavigationSupport.Route
        let started = ProcessInfo.processInfo.systemUptime

        var isCurrent: Bool {
            let age = ProcessInfo.processInfo.systemUptime - started
            // Allow for the existing menu traversal, but never replay a
            // queued click after the app has been stalled.
            return age < (route == .menu ? 0.75 : 0.25)
                && NSWorkspace.shared.frontmostApplication?.processIdentifier == appPID
        }
    }

    /// What one look through the menus has found so far, for every shortcut
    /// the command may sit on, most likely first.
    private struct MenuSearch {
        let shortcuts: [MouseNavigationKeys.Shortcut]
        var visited = 0
        /// Per shortcut, the first item carrying it that read enabled.
        var enabledMatches: [AXUIElement?]
        /// Per shortcut, every item carrying it that read disabled.
        var disabledMatches: [[AXUIElement]]
        /// False once a question timed out or the cap cut the search short.
        var answeredInFull = true

        init(shortcuts: [MouseNavigationKeys.Shortcut]) {
            self.shortcuts = shortcuts
            enabledMatches = Array(repeating: nil, count: shortcuts.count)
            disabledMatches = Array(repeating: [], count: shortcuts.count)
        }

        /// An enabled item under the most likely shortcut cannot be beaten.
        var isSettled: Bool { enabledMatches.isEmpty || enabledMatches[0] != nil }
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
        switch pressMenuItem(shortcuts: MouseNavigationKeys.candidates(for: direction), in: app, press: press) {
        case .pressed:
            return
        case .pressFailed(let shortcut):
            guard let focus, let windowID = press.windowID, focus.windowID == windowID else { return }
            panelMonitor.verify(press.appPID) { [weak self, weak eventTap] current in
                guard let self, let eventTap, eventTap === self.eventTap, eventTap.isActive,
                      press.isCurrent, let current, current.panel == nil, current.windowID == windowID,
                      CFEqual(focus.element, current.element),
                      let pointer = CGEvent(source: nil)?.location,
                      FocusFollowsMouseService.receivingWindow(at: pointer) == windowID,
                      WindowServerSupport.ownerProcessID(ofWindowID: windowID) == press.appPID,
                      !MouseAppExceptions.shared.excludesActionTarget(.navigation, at: pointer) else { return }
                self.postCommand(shortcut, for: press)
            }
        case .missed(let miss):
            // No verified Back or Forward in this app. Posting the shortcut
            // blindly is not an option: the same keys deeper in other menus are
            // editing commands (shift code left, rearrange layers) and a stray
            // side click must never touch the document.
            // One reading of the pointer serves both the check and the click, so
            // the click lands where the check looked.
            guard let pointer = CGEvent(source: nil)?.location,
                  MouseNavigationSupport.returnsClick(
                      miss: miss,
                      appStillInFront: press.isCurrent,
                      pressedOverApp: press.windowID.flatMap(WindowServerSupport.ownerProcessID(ofWindowID:))
                          == app.processIdentifier,
                      pointerOverApp: Self.receivingProcess(at: pointer) == app.processIdentifier)
            else { return }
            handBack(press, at: pointer)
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
            // Our Settings window navigates on the raw side buttons.
            let outcome = app.processIdentifier == ProcessInfo.processInfo.processIdentifier
                ? MenuPressOutcome.missed(.absent)
                : self.pressMenuItem(shortcuts: MouseNavigationKeys.candidates(for: direction), in: app, press: nil)
            switch outcome {
            case .pressed:
                return
            case .pressFailed(let shortcut):
                self.postCommand(shortcut, for: nil)
            case .missed(let miss):
                let button = MouseNavigationSupport.buttonNumber(for: direction)
                guard let pointer = CGEvent(source: nil)?.location,
                      MouseNavigationSupport.sendsSideButton(
                          miss: miss,
                          pointerOverApp: Self.receivingProcess(at: pointer) == app.processIdentifier,
                          buttonClaimed: RadialMenuSupport.claimsMouseButton(button)
                              || MouseButtonShortcutSupport.claimsButton(button))
                else { return }
                self.postSideButton(button, at: pointer)
            }
        }
    }

    /// Posted past this service's own tap, like a click handed back.
    private func postSideButton(_ button: Int64, at pointer: CGPoint) {
        guard let down = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown,
                                 mouseCursorPosition: pointer, mouseButton: .center),
              let up = CGEvent(mouseEventSource: nil, mouseType: .otherMouseUp,
                               mouseCursorPosition: pointer, mouseButton: .center) else { return }
        down.setIntegerValueField(.mouseEventButtonNumber, value: button)
        up.setIntegerValueField(.mouseEventButtonNumber, value: button)
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
    }

    /// Prefer the app's actual menu item. This preserves app-specific
    /// behavior, and the shortcuts looked for are the ones this keyboard
    /// carries. One look through the menus serves all of them. The synthetic
    /// shortcut below is only a fallback when an item that read enabled
    /// refuses AXPress. `press` is nil for a trigger without a click, such
    /// as a trackpad gesture.
    private func pressMenuItem(shortcuts: [MouseNavigationKeys.Shortcut],
                               in app: NSRunningApplication, press: SwallowedPress?) -> MenuPressOutcome {
        let application = AXUIElementCreateApplication(app.processIdentifier)
        // A busy target must not hold Vorssaint's main thread for AX's
        // multi-second default timeout. Child menu elements get the same
        // bound as they are traversed below.
        AXUIElementSetMessagingTimeout(application, 0.35)
        var search = MenuSearch(shortcuts: shortcuts)
        if let menuBar: AXUIElement = attribute(kAXMenuBarAttribute, from: application, search: &search) {
            findMenuItems(in: menuBar, depth: 0, search: &search)
        }
        guard let target = MouseNavigationSupport.itemToPress(enabled: search.enabledMatches,
                                                              disabled: search.disabledMatches,
                                                              searchedInFull: search.answeredInFull) else {
            return .missed(MouseNavigationSupport.miss(
                sawDisabledItem: search.disabledMatches.contains { !$0.isEmpty },
                answeredInFull: search.answeredInFull))
        }
        guard press?.isCurrent ?? true else { return .missed(.unanswered) }
        guard AXUIElementPerformAction(target.item, kAXPressAction as CFString) == .success else {
            // Only an item that read enabled falls back to its shortcut. One
            // that read disabled may really be off.
            return target.readEnabled ? .pressFailed(shortcuts[target.shortcut]) : .missed(.disabled)
        }
        return .pressed
    }

    private func findMenuItems(in element: AXUIElement, depth: Int, search: inout MenuSearch) {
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
        AXUIElementSetMessagingTimeout(element, 0.35)

        let command: String? = attribute(kAXMenuItemCmdCharAttribute, from: element, search: &search)
        let modifiers: NSNumber? = attribute(kAXMenuItemCmdModifiersAttribute, from: element, search: &search)
        let enabled: NSNumber? = attribute(kAXEnabledAttribute, from: element, search: &search)
        for (index, shortcut) in search.shortcuts.enumerated()
        where MouseNavigationSupport.matchesCommand(menuCharacter: command,
                                                    menuModifiers: modifiers?.uint32Value,
                                                    character: shortcut.character,
                                                    modifiers: shortcut.menuModifiers) {
            if enabled?.boolValue != false {
                if search.enabledMatches[index] == nil { search.enabledMatches[index] = element }
            } else {
                search.disabledMatches[index].append(element)
            }
        }

        // Items at the depth cap cannot host a match below them; skipping
        // the children copy saves one AX round trip per menu item.
        guard depth < 3 else { return }
        let children: [AXUIElement] = attribute(kAXChildrenAttribute, from: element, search: &search) ?? []
        for child in children {
            findMenuItems(in: child, depth: depth + 1, search: &search)
        }
    }

    private func attribute<T>(_ name: String, from element: AXUIElement, search: inout MenuSearch) -> T? {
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

    /// The process whose window a click at `point` would reach, found the
    /// way AppKit routes clicks, so a panel above the app counts as the panel.
    private static func receivingProcess(at point: CGPoint) -> pid_t? {
        FocusFollowsMouseService.receivingWindow(at: point)
            .flatMap(WindowServerSupport.ownerProcessID(ofWindowID:))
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

    /// Without a press, the command goes to whichever app is in front.
    private func postCommand(_ shortcut: MouseNavigationKeys.Shortcut, for press: SwallowedPress?) {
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
        guard let press else {
            down.post(tap: .cgSessionEventTap)
            up.post(tap: .cgSessionEventTap)
            return
        }
        guard press.isCurrent else { return }
        down.postToPid(press.appPID)
        up.postToPid(press.appPID)
    }
}
