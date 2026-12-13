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
        queryQueue.async { [weak self] in
            guard let self else { return }
            let target = FocusFollowsMouseSupport.queryWindow(
                in: WindowServerSupport.onScreenWindowInfo(), at: evaluation.point,
                pointerWindowID: pointerWindowID,
                ownProcessID: ProcessInfo.processInfo.processIdentifier,
                clickThroughWindowIDs: clickThroughWindowIDs
            ) { self.target(at: evaluation.point, processID: $0) }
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
                let desktopWindowID = targetAppIsFrontmost && target.finderFocusIsOnDesktop
                    ? Self.finderDesktopWindow(at: evaluation.point, ownerPID: target.processID)
                    : nil
                guard FocusFollowsMouseSupport.shouldActivate(
                    targetWindowID: target.windowID,
                    focusedWindowID: target.focusedWindowID,
                    focusedWindowBlocksTarget: target.focusedWindowBlocksTarget,
                    focusedWindowSharesRoot: target.focusedWindowSharesRoot,
                    targetAppIsFrontmost: targetAppIsFrontmost,
                    focusIsOnDesktop: desktopWindowID != nil) else {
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
                guard UserDefaults.standard.bool(forKey: DefaultsKey.focusFollowsMouseRaise) else {
                    let activation = WindowActivator.supersedePendingActivations(for: target.processID)
                    SpaceWindowBridge.focusWithoutRaise(
                        target.windowID, ownerPID: target.processID,
                        replacing: targetAppIsFrontmost ? (target.focusedWindowID ?? desktopWindowID) : nil,
                        replacedWindowKeepsFocus: desktopWindowID == nil
                            ? nil : {
                                let focus = Self.focusedWindowRole(for: target.processID)
                                return FocusFollowsMouseSupport.desktopKeepsFocus(focus.result, role: focus.role)
                            },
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

    private static func finderDesktopWindow(at point: CGPoint, ownerPID: pid_t) -> CGWindowID? {
        guard let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
        for info in list where (info[kCGWindowOwnerPID as String] as? pid_t) == ownerPID
            && (info[kCGWindowLayer as String] as? Int) == desktopLevel {
            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.contains(point),
                  let number = info[kCGWindowNumber as String] as? CGWindowID
            else { continue }
            return number
        }
        return nil
    }

    private static func focusedWindowRole(for processID: pid_t) -> (result: AXError, role: String?) {
        let application = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(application, 0.35)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &value)
        var role: CFTypeRef?
        if let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
            let element = value as! AXUIElement
            AXUIElementSetMessagingTimeout(element, 0.35)
            AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        }
        return (result, role as? String)
    }

    private func target(at point: CGPoint, processID: pid_t) -> Target? {
        guard processID > 0, processID != ProcessInfo.processInfo.processIdentifier else { return nil }
        // An app-scoped hit test cannot enter our tree if window stacking
        // changes after the ownership lookup. Never fall back to a global query.
        let application = AXUIElementCreateApplication(processID)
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

        let focusedWindowID = WindowActivator.focusedWindowID(for: processID)
        let finderFocus = focusedWindowID == nil
            && NSRunningApplication(processIdentifier: processID)?.bundleIdentifier == Defaults.finderBundleIdentifier
            ? Self.focusedWindowRole(for: processID) : nil
        // Without a pid the resolver reads only what the app publishes and
        // never looks past it for a window the app left out.
        guard FocusFollowsMouseSupport.followsWindow(
            targetWindowID: windowID, focusedWindowID: focusedWindowID,
            appListsTarget: { AXWindowResolver.element(for: windowID, in: application) != nil })
        else { return nil }
        return Target(processID: processID,
                      windowID: windowID,
                      focusedWindowID: focusedWindowID,
                      finderFocusIsOnDesktop: finderFocus.map {
                          FocusFollowsMouseSupport.focusedWindowIsDesktop($0.result, role: $0.role)
                      } ?? false,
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
        let finderFocusIsOnDesktop: Bool
        let focusedWindowBlocksTarget: Bool
        let focusedWindowSharesRoot: Bool
    }
}
