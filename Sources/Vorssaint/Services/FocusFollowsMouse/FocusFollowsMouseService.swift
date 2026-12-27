// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import CoreGraphics

final class FocusFollowsMouseService {
    static let shared = FocusFollowsMouseService()

    private let queryQueue = DispatchQueue(label: "com.vorssaint.focus-follows-mouse")
    private var timer: Timer?
    private var mouseMonitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var state = FocusFollowsMouseState()
    private var delayMilliseconds = FocusFollowsMouseSupport.defaultDelayMilliseconds
    private var isRunning = false
    private var sessionGeneration: UInt64 = 0

    private struct DesktopContext: Equatable {
        let finder: NSRunningApplication
        let generation: UInt64
        let raise = UserDefaults.standard.bool(forKey: DefaultsKey.focusFollowsMouseRaise)
        let waitForStop = UserDefaults.standard.bool(forKey: DefaultsKey.focusFollowsMouseWaitForStop)
        let delay = FocusFollowsMouseService.savedDelay()
        let exclusions = MouseAppExceptions.shared.list(.focusFollowsMouse)
        // Count physical input only. The handoff sends focus records and,
        // on macOS 27, a press directly to the process.
        let input = [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown].map {
            CGEventSource.counterForEventType(.hidSystemState, eventType: $0)
        }

        static func current(generation: UInt64) -> DesktopContext? {
            guard let app = NSWorkspace.shared.frontmostApplication,
                  app.bundleIdentifier == Defaults.finderBundleIdentifier,
                  app.bundleURL?.path == "/System/Library/CoreServices/Finder.app" else { return nil }
            return DesktopContext(finder: app, generation: generation)
        }
    }

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in
            self?.syncWithPreferences()
        }
    }

    func syncWithPreferences() {
        let wanted = AppFeature.focusFollowsMouse.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.focusFollowsMouseEnabled)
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

    func preferencesDidChange() {
        delayMilliseconds = Self.savedDelay()
    }

    func stop() {
        resetMovement()
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        isRunning = false
    }

    private func start() {
        guard !isRunning else {
            preferencesDidChange()
            return
        }
        delayMilliseconds = Self.savedDelay()
        guard let mouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged],
            handler: { [weak self] event in
                guard let point = event.cgEvent?.location else { return }
                self?.recordMovement(to: point)
            }
        ) else { return }
        self.mouseMonitor = mouseMonitor

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        observers.append(workspaceCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                      object: nil, queue: .main) { [weak self] _ in
            self?.resetMovement()
        })
        observers.append(workspaceCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                      object: nil, queue: .main) { [weak self] _ in
            self?.resetMovement()
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in self?.resetMovement() })
        isRunning = true
    }

    private func recordMovement(to point: CGPoint) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.recordMovement(to: point)
            }
            return
        }
        guard isRunning else { return }
        // Raising always waits for the pointer to stop, so windows passed on
        // the way are not reshuffled. Without a raise, the user may instead
        // have the delay count time over a window while the pointer moves.
        let waitsForStop = UserDefaults.standard.bool(forKey: DefaultsKey.focusFollowsMouseRaise)
            || UserDefaults.standard.bool(forKey: DefaultsKey.focusFollowsMouseWaitForStop)
        state.recordMovement(to: point, at: ProcessInfo.processInfo.systemUptime,
                             windowID: waitsForStop ? nil : Self.receivingWindow(at: point))
        startEvaluationTimerIfNeeded()
    }

    private func startEvaluationTimerIfNeeded() {
        guard isRunning, timer == nil, state.hasPendingEvaluation else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.evaluateIfSettled() }
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func finishEvaluation(_ evaluation: FocusFollowsMouseEvaluation, succeeded: Bool) {
        state.finishEvaluation(evaluation, succeeded: succeeded)
        startEvaluationTimerIfNeeded()
    }

    private func resetMovement() {
        sessionGeneration &+= 1
        state.reset()
        timer?.invalidate()
        timer = nil
    }

    /// Nothing held down: no mouse button pressed and no modifier. Asked
    /// again when the window query answers, because the query takes long
    /// enough for a click or a shortcut to begin while it runs, and a pointer
    /// that never moved keeps the answer looking current.
    private var nothingIsHeldDown: Bool {
        NSEvent.pressedMouseButtons == 0
            && NSEvent.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
    }

    private func evaluateIfSettled() {
        defer {
            if !state.hasPendingEvaluation {
                timer?.invalidate()
                timer = nil
            }
        }
        guard AXIsProcessTrusted(),
              nothingIsHeldDown,
              let evaluation = state.nextEvaluation(
                  at: ProcessInfo.processInfo.systemUptime,
                  delayMilliseconds: delayMilliseconds)
        else { return }
        if MouseAppExceptions.shared.excludesPointerTarget(
            .focusFollowsMouse, at: evaluation.point) {
            finishEvaluation(evaluation, succeeded: true)
            return
        }
        guard let pointerWindowID = Self.receivingWindow(at: evaluation.point) else {
            finishEvaluation(evaluation, succeeded: false)
            return
        }

        // WindowServer cannot report ignoresMouseEvents. Read our windows on
        // main so full-screen brightness overlays do not block focus everywhere.
        let clickThroughWindowIDs = Set(NSApp.windows.filter(\.ignoresMouseEvents).compactMap {
            CGWindowID(exactly: $0.windowNumber)
        })
        let context = DesktopContext.current(generation: sessionGeneration)
        let finderPID = context?.finder.processIdentifier
        queryQueue.async { [weak self] in
            guard let self else { return }
            let target = FocusFollowsMouseSupport.queryWindow(
                in: WindowServerSupport.onScreenWindowInfo(), at: evaluation.point,
                pointerWindowID: pointerWindowID,
                ownProcessID: ProcessInfo.processInfo.processIdentifier,
                clickThroughWindowIDs: clickThroughWindowIDs
            ) { self.target(at: evaluation.point, processID: $0, frontmostFinder: $0 == finderPID) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard let target else {
                    self.finishEvaluation(evaluation, succeeded: false)
                    return
                }
                let targetAppIsFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
                    == target.processID
                let isCurrent = { [weak self] in
                    guard let self else { return false }
                    return self.isRunning && self.nothingIsHeldDown
                        && self.state.isCurrent(evaluation)
                        && Self.receivingWindow(at: evaluation.point) == pointerWindowID
                }
                guard isCurrent(),
                      let app = NSRunningApplication(processIdentifier: target.processID),
                      app.activationPolicy == .regular, !app.isTerminated
                else {
                    self.finishEvaluation(evaluation, succeeded: false)
                    return
                }
                guard FocusFollowsMouseSupport.shouldActivate(
                    targetWindowID: target.windowID,
                    focusedWindowID: target.focusedWindowID,
                    focusedWindowBlocksTarget: target.focusedWindowBlocksTarget,
                    focusedWindowSharesRoot: target.focusedWindowSharesRoot,
                    targetAppIsFrontmost: targetAppIsFrontmost,
                    focusIsOnDesktop: target.desktop != nil) else {
                    self.finishEvaluation(evaluation, succeeded: true)
                    return
                }
                // The window server reports a desktop switch only once
                // its animation ends, so a target it still parks on a
                // hidden Space is a switch in flight: the activator would
                // travel there and macOS replays the slide. Hover never
                // travels between desktops.
                guard !SpaceWindowBridge.isParkedOnHiddenSpace(target.windowID) else {
                    self.finishEvaluation(evaluation, succeeded: false)
                    return
                }
                if let desktop = target.desktop {
                    guard let context, target.windowID == pointerWindowID, context.finder == app,
                          SpaceWindowBridge.isWindowOrderedIn(target.windowID) != false,
                          !SpaceWindowBridge.isParkedOnHiddenSpace(desktop.id) else {
                        self.finishEvaluation(evaluation, succeeded: false)
                        return
                    }
                    self.focusFromDesktop(desktop, target: target, context: context,
                                          evaluation: evaluation, isCurrent: isCurrent)
                    return
                }
                guard UserDefaults.standard.bool(forKey: DefaultsKey.focusFollowsMouseRaise) else {
                    let activation = WindowActivator.supersedePendingActivations(for: target.processID)
                    SpaceWindowBridge.focusWithoutRaise(
                        target.windowID, ownerPID: target.processID,
                        replacing: targetAppIsFrontmost ? target.focusedWindowID : nil,
                        while: { isCurrent() && WindowActivator.isCurrentActivation(activation) },
                        canFocus: { [weak self] windowID in
                            guard let self, self.isRunning, self.nothingIsHeldDown,
                                  WindowActivator.isCurrentActivation(activation),
                                  !app.isTerminated, !app.isHidden, AXIsProcessTrusted(),
                                  UserDefaults.standard.bool(forKey: DefaultsKey.focusFollowsMouseEnabled),
                                  !UserDefaults.standard.bool(forKey: DefaultsKey.focusFollowsMouseRaise)
                            else { return false }
                            return SpaceWindowBridge.isWindowOrderedIn(windowID) != false
                                && !SpaceWindowBridge.isParkedOnHiddenSpace(windowID)
                        },
                        completion: { [weak self] succeeded in
                            self?.finishEvaluation(evaluation, succeeded: succeeded)
                        })
                    return
                }
                WindowActivator.activate(pid: target.processID,
                                         windowID: target.windowID,
                                         appName: app.localizedName ?? "",
                                         retry: false)
                self.finishEvaluation(evaluation, succeeded: true)
            }
        }
    }

    /// AppKit resolves the window that would receive a click, skipping
    /// input-transparent overlays. Keep this on the main thread; the worker
    /// receives just the ID and never needs a system-wide Accessibility query.
    static func receivingWindow(at axPoint: CGPoint) -> CGWindowID? {
        WindowServerSupport.receivingWindow(at: axPoint)
    }

    private func focusFromDesktop(_ desktop: DesktopFocus, target: Target, context: DesktopContext,
                                  evaluation: FocusFollowsMouseEvaluation, isCurrent: @escaping () -> Bool) {
        func allowed() -> Bool {
            isRunning && nothingIsHeldDown && !context.finder.isTerminated && !context.finder.isHidden
                && SessionActivity.shared.isActive && AppFeature.focusFollowsMouse.isAvailable
                && UserDefaults.standard.bool(forKey: DefaultsKey.focusFollowsMouseEnabled)
                && AXIsProcessTrusted() && DesktopContext.current(generation: sessionGeneration) == context
        }
        guard allowed() else {
            finishEvaluation(evaluation, succeeded: false)
            return
        }
        let activation = WindowActivator.supersedePendingActivations(for: target.processID)
        func canFocus(_ id: CGWindowID) -> Bool {
            // The desktop is verified by its visible surface on the worker.
            // Ordering after a focus loss is not proof that it is still there.
            allowed() && WindowActivator.isCurrentActivation(activation)
                && (id == desktop.id || SpaceWindowBridge.isWindowOrderedIn(id) != false)
                && !SpaceWindowBridge.isParkedOnHiddenSpace(id)
        }
        if context.raise {
            // The switcher can search remote Spaces and restore minimized
            // windows. Raise only this still-published window of the active Finder.
            queryQueue.async {
                let verified = desktop.verify(afterLoss: false)
                let ready = verified.focused && verified.listed && DispatchQueue.main.sync {
                    isCurrent() && canFocus(target.windowID)
                }
                let raised = ready && AXUIElementPerformAction(desktop.target, kAXRaiseAction as CFString) == .success
                DispatchQueue.main.async { self.finishEvaluation(evaluation, succeeded: raised) }
            }
            return
        }
        SpaceWindowBridge.focusWithoutRaise(
            target.windowID, ownerPID: target.processID, replacing: desktop.id,
            readDesktopFocus: desktop.readAfterLoss, while: isCurrent, canFocus: canFocus,
            completion: { [weak self] succeeded in self?.finishEvaluation(evaluation, succeeded: succeeded) })
    }

    /// Finder exposes its desktop as a scroll area without a window ID.
    /// Keep both focused elements for this handoff only. All AX reads and
    /// on-screen list copies run on the query queue.
    private struct DesktopFocus {
        let id: CGWindowID
        let pid: pid_t
        let point: CGPoint
        let app: AXUIElement
        let target: AXUIElement
        let scrollArea: AXUIElement
        let group: AXUIElement
        let initialWindows: NSSet
        let queue: DispatchQueue

        static func windowID(at point: CGPoint, ownerPID: pid_t) -> CGWindowID? {
            guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
                as? [[String: Any]] else { return nil }
            return FocusFollowsMouseSupport.desktopWindow(in: windows, at: point, ownerPID: ownerPID)
        }

        static func windows(in app: AXUIElement) -> [AXUIElement]? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success
            else { return nil }
            return value as? [AXUIElement]
        }

        func readAfterLoss(_ reply: @escaping (Bool, Bool) -> Void) {
            queue.async {
                let verified = verify(afterLoss: true)
                DispatchQueue.main.async { reply(verified.focused, verified.listed) }
            }
        }

        func verify(afterLoss: Bool) -> (focused: Bool, listed: Bool) {
            guard AXIsProcessTrusted(), Self.windowID(at: point, ownerPID: pid) == id else { return (false, false) }
            var focused: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &focused)
            var role: CFTypeRef?
            if result == .success {
                guard let focused, CFEqual(focused, scrollArea),
                      AXUIElementCopyAttributeValue(scrollArea, kAXRoleAttribute as CFString, &role) == .success
                else { return (false, false) }
            } else if !afterLoss || result != .noValue {
                return (false, false)
            }
            var element: CFTypeRef?
            let sameGroup = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &element) == .success
                && element.map { CFEqual($0, group) } == true
            // A newly opened window can appear in AXWindows before it is key.
            // A closed one can still answer a hit test or AXMainWindow.
            guard FocusFollowsMouseSupport.desktopKeepsFocus(result, role: role as? String, sameGroup: sameGroup),
                  let windows = Self.windows(in: app),
                  windows.allSatisfy({ initialWindows.contains($0) }) else { return (false, false) }
            return (true, windows.contains { CFEqual($0, target) })
        }
    }

    private func target(at point: CGPoint, processID: pid_t, frontmostFinder: Bool) -> Target? {
        guard processID > 0, processID != ProcessInfo.processInfo.processIdentifier else { return nil }
        // An app-scoped hit test cannot enter our tree if window stacking
        // changes after the ownership lookup. Never fall back to a global query.
        let application = AXUIElementCreateApplication(processID)
        if frontmostFinder, AXUIElementSetMessagingTimeout(application, 0.25) != .success { return nil }
        var rawElement: AXUIElement?
        guard AXUIElementCopyElementAtPosition(application, Float(point.x), Float(point.y), &rawElement) == .success,
              let rawElement
        else { return nil }
        AXUIElementSetMessagingTimeout(rawElement, 0.25)
        guard let window = topLevelWindow(from: rawElement) else { return nil }
        AXUIElementSetMessagingTimeout(window, 0.25)
        var windowProcessID: pid_t = 0
        guard AXUIElementGetPid(window, &windowProcessID) == .success,
              windowProcessID == processID,
              stringAttribute(window, kAXRoleAttribute as String) == (kAXWindowRole as String),
              let windowID = AXWindowResolver.windowID(for: window)
        else { return nil }

        let focusedWindowID: CGWindowID?
        if frontmostFinder {
            // Resolve the ID and role from the same successful AXFocusedWindow
            // read. A second read could belong to a different window.
            var owner: pid_t = 0
            guard let focused = elementAttribute(application, kAXFocusedWindowAttribute as String),
                  AXUIElementGetPid(focused, &owner) == .success, owner == processID,
                  AXUIElementSetMessagingTimeout(focused, 0.25) == .success else { return nil }
            focusedWindowID = AXWindowResolver.windowID(for: focused)
            if focusedWindowID == nil {
                guard FocusFollowsMouseSupport.focusedWindowIsDesktop(
                        .success, role: stringAttribute(focused, kAXRoleAttribute as String)),
                      stringAttribute(window, kAXSubroleAttribute as String) == kAXStandardWindowSubrole as String,
                      let group = elementAttribute(application, kAXFocusedUIElementAttribute as String),
                      AXUIElementGetPid(group, &owner) == .success, owner == processID,
                      AXUIElementSetMessagingTimeout(group, 0.25) == .success,
                      stringAttribute(group, kAXRoleAttribute as String) == kAXGroupRole as String,
                      let windows = DesktopFocus.windows(in: application),
                      windows.contains(where: { CFEqual($0, window) }),
                      let id = DesktopFocus.windowID(at: point, ownerPID: processID), id != windowID
                else { return nil }
                let desktop = DesktopFocus(id: id, pid: processID, point: point, app: application,
                                           target: window, scrollArea: focused, group: group,
                                           initialWindows: NSSet(array: windows), queue: queryQueue)
                let verified = desktop.verify(afterLoss: false)
                guard verified.focused, verified.listed else { return nil }
                return Target(processID: processID, windowID: windowID, focusedWindowID: nil,
                              desktop: desktop, focusedWindowBlocksTarget: false, focusedWindowSharesRoot: false)
            }
        } else {
            focusedWindowID = WindowActivator.focusedWindowID(for: processID)
        }
        // Without a pid the resolver reads only what the app publishes and
        // never looks past it for a window the app left out.
        guard FocusFollowsMouseSupport.followsWindow(
            targetWindowID: windowID, focusedWindowID: focusedWindowID,
            appListsTarget: { AXWindowResolver.element(for: windowID, in: application) != nil })
        else { return nil }
        return Target(processID: processID,
                      windowID: windowID,
                      focusedWindowID: focusedWindowID,
                      desktop: nil,
                      focusedWindowBlocksTarget: focusedWindowID != nil && focusedWindowID != windowID
                          && focusedWindowBlocks(windowID, in: application),
                      focusedWindowSharesRoot: focusedWindowID.map {
                          $0 != windowID && Self.rootWindowID(of: $0) == Self.rootWindowID(of: windowID)
                      } ?? false)
    }

    /// Accessibility reports a child window as a window of its own, so the
    /// window server names the window it is attached to.
    private static func rootWindowID(of windowID: CGWindowID) -> CGWindowID {
        FocusFollowsMouseSupport.rootWindowID(of: windowID,
                                              parentWindowID: SpaceWindowBridge.parentWindowID(of:))
    }

    /// A sheet holds focus for the window it is attached to, and an app-modal
    /// window for every window of its app. Accessibility hit tests land on
    /// the window behind the sheet, so the two look like different windows.
    private func focusedWindowBlocks(_ windowID: CGWindowID, in application: AXUIElement) -> Bool {
        guard var element = elementAttribute(application, kAXFocusedWindowAttribute as String) else { return false }
        AXUIElementSetMessagingTimeout(element, 0.25)
        // A confirmation can sit on top of a sheet, so walk up to the window.
        for _ in 0..<4 {
            guard stringAttribute(element, kAXRoleAttribute as String) == (kAXSheetRole as String) else { break }
            guard let parent = elementAttribute(element, kAXParentAttribute as String) else { return false }
            AXUIElementSetMessagingTimeout(parent, 0.25)
            if AXWindowResolver.windowID(for: parent) == windowID { return true }
            element = parent
        }
        // Sheets have no AXModal. The window they hang from does, so a sheet
        // on an app-modal dialog still blocks every other window of the app.
        var modal: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXModalAttribute as CFString, &modal) == .success
            && modal as? Bool == true
    }

    private func topLevelWindow(from element: AXUIElement) -> AXUIElement? {
        if stringAttribute(element, kAXRoleAttribute as String) == (kAXWindowRole as String) {
            return element
        }
        return elementAttribute(element, kAXWindowAttribute as String)
    }

    private func elementAttribute(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    private func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func savedDelay() -> Int {
        FocusFollowsMouseSupport.sanitizedDelay(
            UserDefaults.standard.integer(forKey: DefaultsKey.focusFollowsMouseDelay))
    }

    private struct Target {
        let processID: pid_t
        let windowID: CGWindowID
        let focusedWindowID: CGWindowID?
        let desktop: DesktopFocus?
        let focusedWindowBlocksTarget: Bool
        let focusedWindowSharesRoot: Bool
    }
}
