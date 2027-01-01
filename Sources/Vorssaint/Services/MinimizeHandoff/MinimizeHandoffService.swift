// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics

/// Minimizing the focused window with its yellow button or ⌘M hands focus to
/// the window right behind it first, so macOS has no reason to bring another
/// window of the same app forward. Every other click and key passes untouched.
final class MinimizeHandoffService {
    static let shared = MinimizeHandoffService()

    /// On unless switched off by hand:
    /// `defaults write com.vorssaint.utils minimizeHandoffEnabled -bool false`
    private static let enabledKey = "minimizeHandoffEnabled"
    /// How long the app may take to notice it lost focus before the minimize
    /// goes ahead anyway.
    private static let releaseTimeout: TimeInterval = 0.25

    private struct PendingClick {
        let windowID: CGWindowID
        let pid: pid_t
        let buttonFrame: CGRect
    }

    private var mouseTap: CFMachPort?
    private var mouseSource: CFRunLoopSource?
    private var pendingClick: PendingClick?

    private var keyTap: CFMachPort?
    private var keySource: CFRunLoopSource?
    private var activationObserver: NSObjectProtocol?

    /// Apps whose ⌘M is known to be Minimize. Written from the menu walk and
    /// read from the key tap's thread.
    private let menuLock = NSLock()
    private var minimizeItems: [pid_t: AXUIElement] = [:]
    private let workQueue = DispatchQueue(label: "com.vorssaint.minimize-handoff", qos: .userInteractive)

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
    }

    func syncWithPreferences() {
        let enabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        if SessionActivitySupport.tapShouldRun(featureWanted: enabled,
                                               accessibilityGranted: AXIsProcessTrusted(),
                                               sessionIsActive: SessionActivity.shared.isActive) {
            start()
        } else {
            stop()
        }
    }

    func stop() {
        if let mouseTap { CGEvent.tapEnable(tap: mouseTap, enable: false) }
        MainHandledTap.retire(mouseTap, source: mouseSource)
        mouseTap = nil
        mouseSource = nil
        pendingClick = nil

        if let keyTap { CGEvent.tapEnable(tap: keyTap, enable: false) }
        if let keySource { PointerTapRunLoop.remove(keySource, invalidating: keyTap) }
        keyTap = nil
        keySource = nil

        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
        activationObserver = nil
        menuLock.withLock { minimizeItems = [:] }
    }

    private func start() {
        startMouseTap()
        startKeyTap()
    }

    // MARK: - Yellow button

    private func startMouseTap() {
        guard mouseTap == nil,
              let tap = MainHandledTap.create(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
                    | CGEventMask(1 << CGEventType.leftMouseUp.rawValue),
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let service = Unmanaged<MinimizeHandoffService>.fromOpaque(userInfo).takeUnretainedValue()
                    return service.handleMouse(type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        mouseTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        mouseSource = source
        MainHandledTap.serve(source)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handleMouse(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // The next release may belong to a click that passed through during the gap.
            pendingClick = nil
            if SessionActivity.shared.isActive, AXIsProcessTrusted(), let mouseTap {
                CGEvent.tapEnable(tap: mouseTap, enable: true)
            } else {
                DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() }
            }
            return Unmanaged.passUnretained(event)
        case .leftMouseDown:
            pendingClick = pendingClick(for: event)
            return pendingClick == nil ? Unmanaged.passUnretained(event) : nil
        case .leftMouseUp:
            guard let pending = pendingClick else { return Unmanaged.passUnretained(event) }
            pendingClick = nil
            // Letting go away from the button cancels, as it does natively.
            if pending.buttonFrame.contains(event.location) {
                minimize(windowID: pending.windowID, pid: pending.pid)
            }
            return nil
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    /// Decided from the window server first. Accessibility is asked only for a
    /// press near the buttons of a focused window that needs a handoff.
    private func pendingClick(for event: CGEvent) -> PendingClick? {
        guard event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty
        else { return nil }
        let info = WindowServerSupport.onScreenWindowInfo()
        guard let candidate = WindowServerSupport.trafficLightCandidate(
                in: info, at: event.location, button: .minimize,
                ownProcessID: getpid(), pidIsEligible: { _ in true }),
              candidate.pid == NSWorkspace.shared.frontmostApplication?.processIdentifier,
              successor(minimizing: candidate.windowID, pid: candidate.pid, info: info) != nil,
              AXIsProcessTrusted() else { return nil }

        let app = AXUIElementCreateApplication(candidate.pid)
        guard let window = AXWindowResolver.publishedElement(
                for: candidate.windowID, in: app,
                deadline: ProcessInfo.processInfo.systemUptime + 0.25),
              let button = Self.element(window, kAXMinimizeButtonAttribute),
              Self.value(button, kAXEnabledAttribute) as? Bool != false,
              let frame = Self.frame(of: button)?.insetBy(dx: -3, dy: -3),
              frame.contains(event.location) else { return nil }
        return PendingClick(windowID: candidate.windowID, pid: candidate.pid, buttonFrame: frame)
    }

    // MARK: - ⌘M

    private func startKeyTap() {
        guard keyTap == nil,
              let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let service = Unmanaged<MinimizeHandoffService>.fromOpaque(userInfo).takeUnretainedValue()
                    return service.handleKey(type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else { return }
        keyTap = tap
        keySource = source
        // Every keystroke passes here, so it must not wait for the main thread.
        PointerTapRunLoop.add(source)
        CGEvent.tapEnable(tap: tap, enable: true)

        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }
            self?.learnMinimizeItem(of: app)
        }
        if let app = NSWorkspace.shared.frontmostApplication { learnMinimizeItem(of: app) }
    }

    /// Runs on the pointer thread.
    private func handleKey(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if SessionActivity.shared.isActive, AXIsProcessTrusted(), let keyTap = self.keyTap {
                    CGEvent.tapEnable(tap: keyTap, enable: true)
                } else {
                    self.syncWithPreferences()
                }
            }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown,
              event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_ANSI_M),
              event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]) == .maskCommand,
              event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let item = menuLock.withLock({ minimizeItems[pid] }) else {
            return Unmanaged.passUnretained(event)
        }
        let windows = MinimizeHandoffSupport.windows(from: WindowServerSupport.onScreenWindowInfo(),
                                                     ownProcessID: getpid())
        guard windows.filter({ $0.pid == pid }).count > 1 else { return Unmanaged.passUnretained(event) }
        workQueue.async { [weak self] in
            guard let self else { return }
            if let windowID = WindowActivator.focusedWindowID(for: pid) {
                DispatchQueue.main.async { self.minimize(windowID: windowID, pid: pid) }
            } else {
                AXUIElementPerformAction(item, kAXPressAction as CFString)
            }
        }
        return nil
    }

    /// Looks up the app's ⌘M item once, off the main thread. Until it is
    /// known, and for apps that use ⌘M for something else, the key is native.
    private func learnMinimizeItem(of app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard app.activationPolicy == .regular, pid != getpid(),
              menuLock.withLock({ minimizeItems[pid] }) == nil else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard AXIsProcessTrusted(), let item = Self.minimizeItem(pid: pid), let self else { return }
            self.menuLock.withLock {
                self.minimizeItems = self.minimizeItems.filter {
                    NSRunningApplication(processIdentifier: $0.key) != nil
                }
                self.minimizeItems[pid] = item
            }
        }
    }

    private static func minimizeItem(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1.0)
        guard let menuBar = element(app, kAXMenuBarAttribute),
              let titles = value(menuBar, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        var found: AXUIElement?
        var visited = 0
        for title in titles.reversed() {
            for menu in value(title, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                for item in value(menu, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                    visited += 1
                    guard visited <= 600 else { return found }
                    guard let character = value(item, "AXMenuItemCmdChar") as? String,
                          character.uppercased() == "M" else { continue }
                    if MinimizeHandoffSupport.isMinimizeItem(
                        commandCharacter: character,
                        modifiers: (value(item, "AXMenuItemCmdModifiers") as? NSNumber)?.intValue,
                        identifier: value(item, kAXIdentifierAttribute) as? String,
                        title: value(item, kAXTitleAttribute) as? String) {
                        found = item
                        return found
                    }
                }
            }
        }
        return found
    }

    // MARK: - Handoff

    private func successor(minimizing windowID: CGWindowID, pid: pid_t,
                           info: [[String: Any]]) -> MinimizeHandoffSupport.Window? {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetActiveDisplayList(UInt32(displays.count), &displays, &count)
        return MinimizeHandoffSupport.successor(
            minimizing: windowID, pid: pid,
            windows: MinimizeHandoffSupport.windows(from: info, ownProcessID: getpid()),
            displays: displays.prefix(Int(count)).map(CGDisplayBounds))
    }

    /// Main thread. The successor goes in front first; the window is minimized
    /// once its app has noticed that it no longer holds the focus.
    private func minimize(windowID: CGWindowID, pid: pid_t) {
        let next = successor(minimizing: windowID, pid: pid, info: WindowServerSupport.onScreenWindowInfo())
        if let next {
            // Also drops the App Switcher's own return to the window it came
            // from, which would override this choice.
            _ = WindowActivator.supersedePendingActivations(for: next.pid)
            SpaceWindowBridge.frontWindow(next.id, ownerPID: next.pid)
        }
        workQueue.async {
            if let next {
                let app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app, 0.1)
                let deadline = ProcessInfo.processInfo.systemUptime + Self.releaseTimeout
                while ProcessInfo.processInfo.systemUptime < deadline {
                    let released = next.pid == pid
                        ? WindowActivator.focusedWindowID(for: pid) == next.id
                        : Self.value(app, kAXFrontmostAttribute) as? Bool == false
                    if released { break }
                    usleep(3000)
                }
            }
            WindowActivator.setWindowMinimized(true, windowID: windowID, pid: pid)
        }
    }

    // MARK: - Accessibility

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
        else { return nil }
        return value
    }

    private static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = value(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = value(element, kAXPositionAttribute),
              let size = value(element, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(),
              CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &frame.size) else { return nil }
        return frame
    }
}
